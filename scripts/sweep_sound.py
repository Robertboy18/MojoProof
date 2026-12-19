#!/usr/bin/env python3
"""The sweep's Sound step: for every row of a searched table proved Safe at every launch, the
kernel's op family, a generated `Kernel.Sound` theorem at a value spec, and its check.

  sweep_sound.py <every.tsv> <kept-dir> <theorems-dir> <out-dir> [--workers N] [--only SHA]
                 [--table NAME] [--carry]

reads <every.tsv> (the columns of searched.tsv: file, sha256, kernel, revision, outcome, reason,
theorem, ...), takes its rows whose outcome is `proved`, and for each:

* classifies the kernel's family (`family`): `add` for the IR of tests/corpus/vadd (by its
  digest), by the kernel's name `copy` (the FCRS to KRSC filter
  transpose, `cudnn_filter_fcrs_to_krsc` at every vector width, and conv3d's
  `conv3d_transpose_qrscf_to_nk`, the same transpose at the static channels and taps of its
  IR's index arithmetic, `qrscf`, and conv3d's `pack_conv3d_filter_qrscf`, the `[M, K]` to
  `[K, M]` transpose through a shared tile and a barrier, `pk_tile`, checked in the run mode at
  `PK_DIMS` by one block of `max(M, K)` squared threads),
  `gather` (`repeat_interleave`'s emit kernel), `fill`
  (`set_buf`, `cumsum_row_chain_clear`), and by its IR `elem` (`elem_op`: no `phi`, no call but
  intrinsics, one binary `fadd`, `fsub`, `fmul` or `fdiv` of a float type, two loads and one
  store of it; `naive_reduce`'s in-place `a[i] += b[i]`, `inplace`, with its grid-stride loop), and by its name `sum`
  (`cumsum_serial_total` at `float32`, `float64`, `int32`, `int64`, `bfloat16`, `float16`, `int8`
  and `uint16` without reversal, `False`: one thread adds the source's cells in index order into
  the destination's cell 0, a narrow source's cells each widened first, `fpext` to `float`,
  `sext` or `zext` to `i32`) and `sumrev` (the same with
  reversal, `True`: the cells in reverse order, step `k` reading cell `n - 1 - k`), and by its
  name `scan` (`cumsum_serial` at the eight types above and `uint32`, flags `False_False_False`:
  one thread adds the source's cells in index order and stores each prefix's sum, narrowed back
  for a narrow type, `fptrunc`, `trunc`), `scanrev` (`False_True_False`: from the last cell down),
  `scanexcl` (`True_False_False`: each cell stored before its add) and `scanexclrev`
  (`True_True_False`: both); the chunked scans (last flag `True`) `cscan`, `cscanrev`, `cscanexcl`
  and `cscanexclrev` (thread `(b D + d) nc + c` scans chunk `c` of the chunk length, an `i32`
  argument, from the offsets tensor's cell `(b D + d) stride + c`, in the accumulator's type); by its name
  `matmul` (`matmul_kernel_naive` at `float32`, `bfloat16`, `float16` destinations and sources,
  `True` or `False`: thread `(x, y)` folds row `x` of the source A against column `y` of B, or row
  `y` of B for `True`, each factor widened to `float`, into `C[x * ldc + y]`, narrowed back;
  `mm_witness`, `mm_forms` read the row strides from the IR's index arithmetic, runtime or
  static), and its `compute_fn` lambda form where the lambda is a chain of casts and of adds or
  products by a constant (or the float argument, given 2.0) after the fold, one of whose operands
  may be a fourth buffer's element at the destination's index (a bias or residual, at its stride
  or a row broadcast at stride 0) or `sitofp` of index arithmetic (a factor of the destination's
  coordinates, evaluated per thread by `mm_ival`; a captured i64 or struct of i64 given `mm_six`'s
  values) (`mm_tail`), and its `epilogue_fn` form whose captured struct is one [M, P] layout, the
  destination (`mm_six_layout`; C unread); the other lambda kernels are `none` with `mm_none`'s
  reason); by its name `gemv` (`gemv_kernel` at `float32`, `bfloat16`, `float16`, `True` or
  `False`: one warp a row, lane `l` folding the columns `32 j + l`, then five `shfl.sync.bfly`
  rounds, lane 0 storing; checked at one warp, `launch2 1 1 32 1`, by `Kernel.admitsRun` and
  `Kernel.safe_of_runs` (`gv_witness`, `gv_safe`), and its `compute_fn` form whose lambda is a
  chain of casts and of adds or products by a constant after the warp's sum (`gv_tail`), in
  the scalar and the vector variant (`gemv_kernel_vector_compute_fn`; a third operand's row
  is the index of the store into `%0`, or the row kept in a captured `i64` alloca when the store
  is into `%0`'s struct's pointer at that row, `gv_slot`); the vector variant's other forms and
  the other lambdas are `none` with
  `gv_none`'s reason); any other
  kernel is `none` and its row `failed` with that reason (unary
  elementwise kernels and casts have the family spec `Spec.map` and `Kernel.Sound.unary` in
  MojoProof/Kernels/SpecElem.lean, but no Safe row is one, so none is generated);
* reads the arguments of its sweep theorem (<theorems-dir>/<sha256>/<theorem>.lean, the
  `mojo_safe` command the witness search wrote: the `byval` structs' text is kept, the integer
  scalars are replaced) and the cell width of its stores from its IR (<kept-dir>/<file>; a
  vector store `<N x T>` stores cells of `T`'s width);
* writes <out-dir>/<sha256>.lean: the file's `mojo_import` (at the sweep theorem's
  `mojo_import.root`, a directory with the file and its MANIFEST.tsv), the digest pin,
  `mojo_safe safe_<kernel>` at the family's launch, scalars and memory (`witness`: source cells
  holding their own positions, so a permuted copy is told from the identity; channels 2V for a
  copy of V cells per thread, so each thread's V cells stay in one tap; destination cells 7 for
  a fill; for `elem` 4 threads, the sources the bits 0 to 3 and 1 to 4 as blocks 1 and 2, the
  destination block 3, for the in-place kernel block 1 and the count 4; for `sum` and `sumrev`
  one thread,
  the destination block 1 (one zero cell), the source block 2 `SUM_CELLS` (for a float 2^p and
  three 1.0s, whose sum tells index order from reverse and pairwise order; for an `i32` or
  `i64` the largest signed value and 1 to 3, whose sum wraps; for a narrow source, `half`,
  `bfloat`, `i8`, `i16`, cells each widened before the add, `SUM_CELLS`), the layout structs
  of the sweep theorem's arguments (the count 4, shape `[1, 4, 1]`); for the scans the same
  one thread over the same `SUM_CELLS`, the output block 1 four zero cells, the source block 2,
  a third block of one cell, at `SCAN_ARGS`; for `matmul` (`mm_witness`) M x P threads of one
  block, M, P 2 or 1 (the first of 2 x 2, 2 x 1, 1 x 2, 1 x 1 whose buffers take at most
  `MM_BUDGET` bytes at the IR's static strides), K = 4, the destination block 1, A block 2, B
  block 3 at their strides (a runtime stride one more than its row's width), the cells `MM_A`,
  `MM_B` (entry (0, 0) sums 2^24, 1, 1, -2^24: 0 in index order, 2 reversed, 1 pairwise, exact
  after a narrowing), the layout structs' runtime fields the shapes and strides; and the mode
  `contract walk 16`, the 4 iterations' 13 blocks (`sum_fuel`: more for `i8`'s 10 blocks); else
  the sweep theorem's
  mode, such as `contract walk N` for a loop, is kept), and `sound_<kernel>`, `Kernel.Sound` at that launch, arguments, memory and the
  one choice and oracle of `safe_at`, for the relation the family's spec gives the blocks
  (MojoProof/Kernels/SpecFam.lean: `Spec.pull` at `Spec.krsc` and `Spec.select`, the source
  and index cells read in the launch's memory's blocks and the destination in the blocks the run
  ends with, `Spec.fill`; MojoProof/Kernels/SpecElem.lean: `Spec.map2` at FloatLib's operation of the
  words, `Spec.lift2 (Val.float? T) (Val.ofFloat T)`, the sources read in the launch's memory's
  blocks and the destination in the blocks the run ends with; MojoProof/Kernels/SpecFold.lean:
  `Spec.fold`, for `sumrev` `Spec.foldRev`, at FloatLib's `+` from 0 of the words, or at an
  integer the `+` of `BitVec N` (`Spec.lift2 (Val.bits? N) (Val.bits N)`), for a narrow source
  the accumulator's `+` of each cell widened as the IR widens it (`Spec.liftAcc`, `widen`:
  FloatLib's `Model.cast`, `BitVec.signExtend`, `BitVec.setWidth`), the source read in the
  launch's memory's blocks), by `Kernel.sound_at_runSpec` (the run's spec decided by `decide +kernel`), and
  `torch_<kernel>`, `Kernel.Sound` at the same launch for the TorchLean relation the spec gives
  (MojoProof/Kernels/SpecTorch.lean, `torch`): the blocks read as TorchLean tensors of the
  element type of the IR's stores (`element`: FloatLib's `Model` of `half`, `bfloat`, `float`,
  `double` by `Val.ofFloat`, `BitVec N` of `iN` by `Val.bits`), the destination holds
  `Tensor.permute` (axes 1 and 2) of the tensor the source holds at the launch's memory for the
  transpose, TorchLean's index selection along axis 1 of the source's tensor at the index
  block's indices, both at the launch's memory, for the gather, `Tensor.full` of the zero bytes' value for the fill, TorchLean's
  `x + y`, `x - y`, `Tensor.zipWith (· * ·)`, `Tensor.zipWith (· / ·)` of the tensors the two
  sources hold at the launch's memory for `elem`, the destination's cell 0 holding TorchLean's
  `Tensor.sum` (the left fold in row-major order) of the source's tensor at the launch's memory
  for `sum`, `Tensor.sum (Tensor.flip x [0])` of its reversal for `sumrev` (for a narrow source
  TorchLean's `Tensor.foldl (fun s a => s + widen a) 0` of the source's tensor at its own type, of
  its reversal for `sumrev`, by `Kernel.Sound.foldl`, `Kernel.Sound.foldlRev`), for the scans
  (MojoProof/Kernels/SpecScan.lean, `Spec.scanAt`) the destination holding TorchLean's
  `Tensor.cumsum` of the source's tensor (`scan`; for a narrow type
  `Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)`, `u` the IR's widening and `h` its
  narrowing), `Tensor.flip` of the `Tensor.cumsum` of its `Tensor.flip` (`scanrev`), and for
  `scanexcl` cell 0 reading `h 0` and cell `i + 1` entry `i` of the `Tensor.cumsum`, for
  `scanexclrev` cell `n - 1` reading `h 0` and cell `i` entry `i + 1` of the `scanrev` form, by
  `Kernel.Sound.cumsum`, `Kernel.Sound.cumsumMap`, `Kernel.Sound.cumsumMapRev`,
  `Kernel.Sound.cumsumMapExcl`, `Kernel.Sound.cumsumMapExclRev` (`u = h = id` at one type), for
  the chunked scans (MojoProof/Kernels/SpecChunkScan.lean, `Spec.chunkScanAt`) the same four forms
  for every offsets tensor held at the launch's memory whose entries are the sums of the widened
  entries before each chunk (`Spec.PrefixOffsets`), by `Kernel.Sound.imp` at
  `Spec.holds_chunkCumsumMap`, `holds_chunkCumsumMapRev`, `holds_chunkCumsumMapExcl`,
  `holds_chunkCumsumMapExclRev` (with `--carry`, at an integer accumulator, `BitVec N`, the
  offsets' premise is instead the sums of the chunk totals before each chunk, the order of
  Mojo's carries, `Spec.CarryOffsets`, carried to `Spec.PrefixOffsets` by
  `Spec.prefixOffsets_of_carry_bits`; a float accumulator's premise stays `Spec.PrefixOffsets`); for
  `matmul` (MojoProof/Kernels/SpecGemm.lean, `Spec.gemm` at `Spec.liftDot` of FloatLib's
  `s + u p * u q` in `float` and the final map `Spec.lift` of `mm_tail`'s FloatLib term, or `some`) the
  destination holding at its stride (`Spec.Mat`) TorchLean's
  `Tensor.map h (Tensor.matmul (Tensor.map u x) (Tensor.map u y))` of the `[M, K]` and `[K, P]`
  tensors A and B hold at theirs, for `True` B's `[P, K]` tensor transposed
  (`Tensor.permute _ (Shape.adjacentSwap [P, K] 0)`), by `Kernel.Sound.imp` at `Spec.holds_gemm`,
  `Spec.holds_gemmT` (`u` the IR's `fpext` or `id` at `float`, `h` its tail: `fptrunc`, for a
  `compute_fn` its constant's add or product, or `id`), for a tail reading a third operand `r`
  (`Spec.gemmAt` at `Spec.zipCell` of block 4, or `Spec.lift` of a per-coordinate table)
  `Tensor.zipWith g` of that matmul and the bias's `[M, P]` tensor R held at its stride, or
  `Tensor.ofCoordFn` of the table, by `Spec.holds_gemmZip` (`Spec.zipCell_enc`, `Spec.lift_coord`;
  `Spec.mat_transpose` for `True`), an `epilogue_fn`'s destination block 4 (a captured struct's
  layout: its pointer's block, the struct's pointers blocks 4, 5, ... in order, `mm_cap`); by
  `Kernel.Sound.transpose`, `Kernel.Sound.select`, `Kernel.Sound.full`,
  `Kernel.Sound.zipWith`, `Kernel.Sound.sum`, `Kernel.Sound.sumRev`; for `pad` (a padded copy
  whose input shape is given at run time, `pad_parts`; MojoProof/Kernels/SpecPad.lean,
  `Spec.padAt` at `pad_witness`'s source `[1, .., 1, 2, 5]` and high padding) the destination
  holding TorchLean's `Tensor.pad x 0 high 0 v` of the source's tensor `x` when it held
  `Tensor.full` of `v` before the run, by `Kernel.Sound.pad`; for `partials` (a partial-sum
  reduction of a `float32` source of `K` partials, `pr_parts`; MojoProof/Kernels/SpecPartialsAt.lean,
  `Spec.partialsAt` at `pr_witness`'s `[2, S]` source and 8 threads) the destination's first 8
  cells holding TorchLean's `Tensor.map h (Tensor.reduceOuterAxis Tensor.sum x)` of the source's
  tensor `x` (`h` the narrowing to the stored type, `id` at `float32`), by
  `Kernel.Sound.partialsMap`; both with their axioms pinned by `#guard_msgs`; and `input_<kernel>`,
  the non-vacuity of `torch_<kernel>`'s premises at the row's memory: the cells it reads (the
  source, the index block, both sources; for a fill the destination's, the output side) decode,
  so some tensors are held there (`Spec.holds_exists`, `Spec.indices_exists`, `Spec.mat_exists`,
  MojoProof/Kernels/SpecTorch.lean, the cells decided by the kernel). A row whose element type has no TorchLean reading is `failed`. The `add` row's IR is `Kernels.vadd`'s
  (tests/corpus/vadd/, MojoProof/Kernels/Vadd.lean): its file proves the imported program
  equal to `Kernels.vadd.prog` by `rfl`, so `vadd.correct`, Sound
  at every valid launch against TorchLean's add, is its theorem;
* checks the file with `lake env lean` from the current directory (the tree), at most N workers
  (default 5, at most 8), each with a timeout of 600 s (`--row-timeout`);
* writes <out-dir>/<table> (`--table`, default sound.tsv): file, sha256, kernel, revision
  (`safe_sweep.py revision` of the tree), outcome (`proved` when lean exits 0 and prints the
  file's completion line, the `input_<kernel>` theorem's, the last, else `failed`), family,
  theorem (the file's theorems), reason (the spec and its TorchLean op, or the first error line).

What a `proved` row says: `Kernel.Sound` at one launch, arguments, memory, choice and oracle for
the family's spec and for its TorchLean op (every schedule, by determinacy), not at every
launch, and that its premises hold of some tensors at the row's memory (before the run; that a
read-only source is unchanged by the run is not part of `Kernel.Sound`); the `add` row's is at
every valid launch. Run it as a data job (flock, scope, taskset, nice), not inside a build.
"""
import argparse
import concurrent.futures as cf
import itertools
import os
import math
import re
import subprocess
import sys

WIDTH = {'i8': 1, 'i16': 2, 'half': 2, 'bfloat': 2, 'i32': 4, 'float': 4, 'i64': 8,
         'double': 8}
FLOATS = ('half', 'bfloat', 'float', 'double')
CHOICE = '(fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0)'
AXIOMS = '[propext, Classical.choice, Quot.sound]'


VADD_SHA = '8e4779ad54f40f0a4a38467397efdf29deaa0a4c39c35825e5c4eeb13b458b0c'   # tests/corpus/vadd
BINOPS = {'fadd': ('+', '(x + y)', 'x + y'), 'fsub': ('-', '(x - y)', 'x - y'),
          'fmul': ('*', '(Tensor.zipWith (· * ·) x y)', 'Tensor.zipWith (· * ·)'),
          'fdiv': ('/', '(Tensor.zipWith (· / ·) x y)', 'Tensor.zipWith (· / ·)')}


# cumsum_serial_total's arguments at a [1, 4, 1] input of strides (4, 1), one chunk of 4: the one
# thread folds input cells 0 to 3 into output cell 0
# The input cells: 2^p (p = 24 for float32, 53 for float64, the precision) and three 1.0s. In index
# order each 1.0 is lost to rounding (2^p + 1 ties to 2^p), so the sum is 2^p; added in reverse
# order it is 2^p + 4 (3 + 2^p ties to 2^p + 4), pairwise 2^p + 2: a kernel adding in another
# order than the spec's fails its check (the True kernels read cell n - 1 - k at step k: Spec.foldRev).
# The integers (i32, i64) add in every order to one sum: the cells 2^(N-1) - 1 (the largest signed
# value) and 1 to 3, whose sum overflows: the IR's `add` has no `nsw`, so it wraps, as BitVec N's +.
# The narrow sources are each widened before the add, in the accumulator's type (`liftAcc`):
# `half` 2^15 and three 2^-10 (in `float` each 2^-10 added to 2^15 is a quarter of its spacing
# 2^-8 and lost; in reverse order 3 * 2^-10 rounds up to 2^15 + 2^-8), `bfloat` 2^24 and three
# 1.0s (as `float`), `i8` 1, 2, 3, -1 (0xff, `sext`: the sum 5, not 260) and `i16` 1, 2, 3, 0xffff
# (`zext`: the sum 65541, not 5).
SUM_CELLS = {'float': [1266679808] + [1065353216] * 3,
             'double': [4845873199050653696] + [4607182418800017408] * 3,
             'i32': [2 ** 31 - 1, 1, 2, 3], 'i64': [2 ** 63 - 1, 1, 2, 3],
             'half': [30720] + [5120] * 3, 'bfloat': [19328] + [16256] * 3,
             'i8': [1, 2, 3, 255], 'i16': [1, 2, 3, 65535]}
SUM_ARGS = ['.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, .agg []]]]',
            '.agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 4, Witness.int 64 1], '
            '.agg [Witness.int 64 4, Witness.int 64 1, .agg []]]]',
            'Witness.int 32 4']


# cumsum_serial's arguments at a [1, 4, 1] input and output of strides (4, 1), the third buffer
# (read only by the chunked kernels, the last flag True) one cell, and the length 4: the one thread
# scans input cells 0 to 3 into output cells 0 to 3
SCAN_ARGS = ['.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 1, Witness.int 64 4, Witness.int 64 1], '
             '.agg [Witness.int 64 4, Witness.int 64 1, .agg []]]]',
             '.agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 4, Witness.int 64 1], '
             '.agg [Witness.int 64 4, Witness.int 64 1, .agg []]]]',
             '.agg [Witness.ptr 3, .agg [.agg [Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, .agg []]]]',
             'Witness.int 32 4']

# the chunked cumsum_serial's arguments (the last flag True) at a [1, 4, 1] input and output of
# strides (4, 1), the offsets a [1, 2] buffer of row stride 2 (row b * D + d, column the chunk) and
# the chunk length 2: the thread of chunk c (two threads) scans input cells 2 c, 2 c + 1 into
# output cells 2 c, 2 c + 1 from offset cell c
CSCAN_ARGS = SCAN_ARGS[:2] + [
    '.agg [Witness.ptr 3, .agg [.agg [Witness.int 64 1, Witness.int 64 2], .agg [Witness.int 64 2, .agg []]]]',
    'Witness.int 32 2']


def sum_fuel(ir):
    """The walk fuel of a `sum` or `sumrev` check: 16, the 4 iterations' 13 blocks, for a kernel
    of at most 7 blocks (the entry and 6 labels: `float32` to `int64`, `half`, `bfloat`, `i16`);
    else 8 more for each further one, each of the 4 iterations walking it at most twice (`i8`'s
    10 blocks: an inner loop of one step in each iteration; fuel 28 is refused, 40 admits)."""
    n = 1 + len(re.findall(r'^[\w.]+:', ir, re.M))
    return 16 + 8 * max(0, n - 7)


def norm_ints(items):
    """The argument items with every integer value replaced by `N`."""
    return [re.sub(r'Witness\.int (\d+) \d+', r'Witness.int \1 N', it) for it in items]


def inplace(kernel):
    """Whether a kernel is `naive_reduce` (not its lambda form): `a[i] += b[i]` in a grid-stride
    loop, the destination its first buffer."""
    return re.fullmatch(r'naive_reduce_(bfloat16|float16|float32|float64)_[0-9a-f]+', kernel) is not None


def elem_op(ir, loop=False):
    """The binary float operation and element type of an elementwise kernel's IR, or None: the
    defined functions have no `phi` (unless `loop`, for a grid-stride loop) and no call but
    intrinsics, one `fadd`, `fsub`, `fmul` or `fdiv` (any fast-math flags) of a float type `T`,
    two loads and one store of `T`."""
    body = '\n'.join(ln for ln in ir.split('\n') if ln.startswith('  '))
    if (not loop and re.search(r'\bphi\b', body)) or re.search(r'\bcall \S+ @(?!llvm\.)', body):
        return None
    ops = re.findall(r'= (fadd|fsub|fmul|fdiv|fneg|frem)\b(?: \w+)* (half|bfloat|float|double) ', body)
    if len(ops) != 1 or ops[0][0] not in BINOPS:
        return None
    t = ops[0][1]
    if (len(re.findall(rf'= load {t}, ', body)) != 2
            or len(re.findall(r'^\s+store ', body, re.M)) != 1
            or not re.search(rf'^\s+store {t} ', body, re.M)):
        return None
    return ops[0]


SCANS = ('scan', 'scanrev', 'scanexcl', 'scanexclrev')   # the serial scans' families
CSCANS = ('cscan', 'cscanrev', 'cscanexcl', 'cscanexclrev')   # the chunked serial scans' families
CARRY = False   # --carry: an integer chunked scan's offsets in the carries' order (Spec.CarryOffsets)


def family(kernel, sha='', ir=''):
    """The op family of a kernel: `add` for the IR of tests/corpus/vadd (by its digest), by its
    name for the copy, gather and fill kernels, `elem` for an elementwise IR (`elem_op`)."""
    if sha == VADD_SHA:
        return 'add'
    if 'fcrs_to_krsc' in kernel or 'qrscf_to_nk' in kernel:
        return 'copy'
    if re.fullmatch(r'pack_conv3d_filter_qrscf_(float32|bfloat16|float16)_[0-9a-f]+', kernel) and pk_tile(ir):
        return 'copy'
    if 'repeat_interleave_emit' in kernel:
        return 'gather'
    if 'set_buf' in kernel or 'cumsum_row_chain_clear' in kernel:
        return 'fill'
    g = re.fullmatch(r'cumsum_serial_total_(float32|float64|int32|int64|bfloat16|float16|int8|uint16)'
                     r'_(True|False)_[0-9a-f]+',
                     kernel)
    if g:
        return 'sumrev' if g.group(2) == 'True' else 'sum'
    g = re.fullmatch(r'cumsum_serial_(float32|float64|int32|int64|uint32|bfloat16|float16|int8|uint16)'
                     r'_(True|False)_(True|False)_False_[0-9a-f]+', kernel)
    if g:
        return {'False': {'False': 'scan', 'True': 'scanrev'},
                'True': {'False': 'scanexcl', 'True': 'scanexclrev'}}[g.group(2)][g.group(3)]
    g = re.fullmatch(r'cumsum_serial_(float32|float64|int32|int64|bfloat16|float16|int8|uint16)'
                     r'_(True|False)_(True|False)_True_[0-9a-f]+', kernel)
    if g:   # chunked: each thread one chunk of the axis, from the chunk's offset cell
        return {'False': {'False': 'cscan', 'True': 'cscanrev'},
                'True': {'False': 'cscanexcl', 'True': 'cscanexclrev'}}[g.group(2)][g.group(3)]
    if re.fullmatch(r'matmul_kernel_naive_(float32|bfloat16|float16)_(float32|bfloat16|float16)'
                    r'_(float32|bfloat16|float16)_(True|False)_\d+_[0-9a-f]+', kernel):
        return 'matmul'
    if re.fullmatch(r'matmul_kernel_naive_(?:compute|epilogue)_fn_(float32|bfloat16|float16)_(float32|bfloat16|float16)'
                    r'_(float32|bfloat16|float16)_(True|False)_\d+_[0-9a-f]+', kernel) and (
                        mm_six_layout(ir) or mm_cap(ir) if 'epilogue_fn' in kernel else
                        mm_six_layout(ir) or not mm_six_struct(ir)) and (
                        mm_tail(ir, MM_SCALAR) or mm_tail(ir, None, [])):
        return 'matmul'
    if re.fullmatch(r'gemv_kernel_(?:compute_fn_|vector_(?:compute_fn_)?)?(float32|bfloat16|float16)_(float32|bfloat16|float16)'
                    r'_(float32|bfloat16|float16)_(True|False)(?:_\d+)?_[0-9a-f]+', kernel):
        return 'gemv'
    if re.fullmatch(r'gemv_kernel_(?:vector_)?epilogue_fn_(float32|bfloat16|float16)_(float32|bfloat16|float16)'
                    r'_(float32|bfloat16|float16)_(True|False)(?:_\d+)?_[0-9a-f]+', kernel) and gv_cap(ir, 1) and (
                        gv_tail(ir) is not None or gv_tail(ir, []) is not None):
        return 'gemv'
    if re.match(r'(?:mha_bmm[01]|naive_grouped_matmul_kernel)_', kernel) and bm_witness(kernel, ir, 'ir'):
        return 'bmm'
    if re.fullmatch(r'padded_copy_(float32|bfloat16|float16)_w4_[0-9a-f]+', kernel) and pad_parts(ir):
        return 'pad'
    if re.fullmatch(r'conv2d_transpose_filter_to_nk_(float32|bfloat16|float16)_(True|False)_[0-9a-f]+', kernel) and nk_parts(kernel, ir):
        return 'nk'
    if re.fullmatch(r'blockwise_scaled_fp8_nvidia_partials_reduce_(float32|bfloat16)_[0-9a-f]+', kernel) and pr_parts(ir):
        return 'partials'
    if re.match(r'conv2d_gpu_naive_nhwc_rscf_(float32|bfloat16|float16)_', kernel) and cv_parts(ir):
        return 'conv'
    if elem_op(ir, inplace(kernel)):
        return 'elem'
    return 'none'


def store_type(ir):
    """The element type of the first `store` of the IR text: `T` for a `store T` and for a vector
    store `store <N x T>`."""
    m = re.search(r'^\s+store (?:<\d+ x (\w+)>|(\w+)) ', ir, re.M)
    return (m.group(1) or m.group(2)) if m else None


def load_type(ir):
    """The element type of the first scalar `load` of the IR text (`load T, ptr`, T a word)."""
    m = re.search(r'^\s+%\S+ = load (\w+), ptr', ir, re.M)
    return m.group(1) if m else None


def val_codec(ty):
    """The LLVM type, reading and writing of a scalar element type's values: `Val.float?` and
    `Val.ofFloat` for a float, `Val.bits?` and `Val.bits` for `iN`."""
    if ty in FLOATS:
        return f'(.fp .{ty})', f'(Val.float? .{ty})', f'(Val.ofFloat .{ty})'
    return f'(.int {ty[1:]})', f'(Val.bits? {ty[1:]})', f'(Val.bits {ty[1:]})'


def widen(sty, ty, ir):
    """The widening of a source element `a` of type `sty` to the accumulator's `ty`, as the IR
    does it before the add: FloatLib's `Model.cast` for `fpext`, `BitVec.signExtend` for `sext`,
    `BitVec.setWidth` for `zext`; None for any other."""
    if sty in FLOATS and ty in FLOATS and re.search(
            rf'= fpext (?:{sty}|<(\d+) x {sty}>) %\d+ to (?:{ty}\b|<\1 x {ty}>)', ir):
        return f'Model.cast FloatTy.{sty}.fmt FloatTy.{ty}.fmt a'
    m = re.search(rf'= (sext|zext) {sty} %\d+ to {ty}\b', ir)
    if m and ty.startswith('i'):
        return f'a.{"signExtend" if m.group(1) == "sext" else "setWidth"} {ty[1:]}'
    return None


def narrow(ta, ty, ir):
    """The narrowing of an accumulator `s` of type `ta` to the stored `ty`, as the IR does it
    before the store: FloatLib's `Model.cast` for `fptrunc`, `BitVec.setWidth` for `trunc`; None
    for any other."""
    if ta in FLOATS and ty in FLOATS and re.search(rf'= fptrunc {ta} %\d+ to {ty}\b', ir):
        return f'Model.cast FloatTy.{ta}.fmt FloatTy.{ty}.fmt s'
    if ta.startswith('i') and re.search(rf'= trunc {ta} %\d+ to {ty}\b', ir):
        return f's.setWidth {ty[1:]}'
    return None


def acc_type(sty, ir):
    """The accumulator type of a scan or fold of `sty` cells: the type the IR widens a narrow cell
    (`half`, `bfloat`, `i8`, `i16`) to (`fpext`, `sext`, `zext`), else `sty`."""
    if sty in ('half', 'bfloat', 'i8', 'i16'):
        m = re.search(rf'= (?:fpext|sext|zext) {sty} %\d+ to (\w+)', ir)
        if m:
            return m.group(1)
    return sty


def store_width(ir):
    """The byte width of the elements of the first `store` of the IR text."""
    return WIDTH.get(store_type(ir))


def element(ty):
    """The TorchLean element type, LLVM type and value map of an IR element type: FloatLib's
    `Model` of the format and `Val.ofFloat` for `half`, `bfloat`, `float`, `double`; `BitVec N`
    and `Val.bits N` for `iN`; with the value of the zero bytes. None for any other type."""
    if ty in FLOATS:
        return (f'Model FloatTy.{ty}.fmt', f'(.fp .{ty})', f'(Val.ofFloat .{ty})',
                f'(Model.ofNatBits 0 : Model FloatTy.{ty}.fmt)')
    m = re.fullmatch(r'i(\d+)', ty or '')
    if m:
        return (f'BitVec {m.group(1)}', f'(.int {m.group(1)})', f'(Val.bits {m.group(1)})',
                f'(0 : BitVec {m.group(1)})')
    return None


def cs_torch(fam, spec, el, a, mem='MEM'):
    """The TorchLean relation of a chunked scan's spec (`Spec.chunkScanAt`) and its proof from the
    spec's `Kernel.Sound` (MojoProof/Kernels/SpecChunkScan.lean), with the input statement and
    proof, or None: for every source `x : Tensor ty [n]` and offsets `O : Tensor tyA [nc]` held at
    the launch's memory, each offset the sum from 0 of the widened entries before its chunk (of
    the reversal for the reversed scans; `Spec.PrefixOffsets`), the destination holds the serial
    scan's TorchLean form (`Kernel.Sound.imp` at `Spec.holds_chunkCumsumMap`,
    `holds_chunkCumsumMapRev`, `holds_chunkCumsumMapExcl`, `holds_chunkCumsumMapExclRev`; the
    forms of `torch`'s scans)."""
    ty, t, enc, _ = el
    T = r'(\(\.fp \.\w+\)|\(\.int \d+\))'
    g = re.fullmatch(rf'Spec\.chunkScanAt \S+ {T} {T} \1 (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) '
                     r'(id|\(fun k => \d+ - 1 - k\)) (\d+) (\d+) ([01]) (.*) MEM0', spec)
    if g is None:
        return None
    _, tA, src, ob, dst, w, wa, _, _, n, C, _, rest = g.groups()
    nc = -(-int(n) // int(C))
    elA = element(re.sub(r'\(\.fp \.(\w+)\)|\(\.int (\d+)\)', lambda m: m.group(1) or f'i{m.group(2)}', tA))
    if elA is None:
        return None
    tyA, _, encA, _ = elA
    hold, holdA = f'Spec.Holds {a}.prog.layout {t} {enc}', f'Spec.Holds {a}.prog.layout {tA} {encA}'
    rt = 'Val.float?_ofFloat' if t.startswith('(.fp') else 'Val.bits?_bits'
    at = f'\n        {mem}.blocks'
    cs, ax = '⟨0, Nat.zero_lt_one⟩', '[⟨0, Nat.zero_lt_one⟩]'
    gw = re.fullmatch(r'\(Spec\.liftAcc (\S+ \S+) \S+ \S+ \S+ \S+ \(fun s a => s \+ ([^()]*)\)\) '
                      r'\(Spec\.lift \S+ \S+ \S+ \S+ \(fun s => ([^()]*)\)\)', rest)
    if gw:   # a narrow cell widened, scanned in the accumulator, narrowed back
        dec, u, h = gw.groups()
        art = 'Val.float?_ofFloat' if dec.startswith('(Val.float?') else 'Val.bits?_bits'
        hyps = f'(Spec.liftAcc_enc ({art} _) ({rt} _))\n    (Spec.lift_enc ({art} _))'
        u, h = f'(fun a => {u})', f'(fun s => {h})'
        zb = re.fullmatch(r'\(Val\.bits\? (\d+)\)', dec)
        zero = f'(0 : BitVec {zb.group(1)})' if zb else '0'
        # a float widening's maps given (inferred, the forward scan times out at `isDefEq`)
        uh = '_ _' if zb else f'{u} {h}'
    elif tA == t:   # one type: the identity widening and narrowing
        u, h, hyps, zero, uh = 'id', 'id', f'(Spec.lift2_enc ({rt} _)) (fun _ => rfl)', '0', 'id id'
    else:
        return None
    rev = fam in ('cscanrev', 'cscanexclrev')
    entry = f'(Tensor.flip x {ax}) (r, PUnit.unit)' if rev else 'x (r, PUnit.unit)'
    carry = CARRY and tyA.startswith('BitVec')   # the carries' order, at a wrapping sum
    pre = (f'∀ (x : Tensor ({ty}) [{n}]) (O : Tensor ({tyA}) [{nc}]),\n'
           f'      {hold} {src} {w} (Shape.size [{n}]) x{at} →\n'
           f'      {holdA} {ob} {wa} (Shape.size [{nc}]) O{at} →\n'
           f'      Spec.{"CarryOffsets" if carry else "PrefixOffsets"} {C} {u} (fun r => {entry}) O →\n')
    dec = f'({a}.prog.layout.decode {t})'
    if fam == 'cscan':
        rel = (pre + f'      {hold} {dst} {w} {n}\n        (Tensor.map {h}\n'
               f'          (Tensor.cumsum (Tensor.map {u} x) {cs})) bs')
        name, op = 'chunkCumsumMap', 'Tensor.map h ∘ Tensor.cumsum ∘ Tensor.map u (chunked)'
    elif fam == 'cscanrev':
        rel = (pre + f'      {hold} {dst} {w} {n}\n        (Tensor.flip (Tensor.map {h}\n'
               f'          (Tensor.cumsum (Tensor.map {u} (Tensor.flip x {ax})) {cs})) {ax}) bs')
        name, op = 'chunkCumsumMapRev', 'Tensor.flip [0] ∘ Tensor.map h ∘ Tensor.cumsum ∘ Tensor.map u ∘ Tensor.flip [0] (chunked)'
    elif fam == 'cscanexcl':
        rel = (pre + f'      (0 < {n} → (Spec.cell bs {dst} {w} 0).bind {dec} = some ({enc} ({h} {zero}))) ∧\n'
               f'        ∀ i : Fin {n}, (i : Nat) + 1 < {n} → (Spec.cell bs {dst} {w} (i + 1)).bind {dec} =\n'
               f'          some ({enc} (Tensor.map {h} (Tensor.cumsum (Tensor.map {u} x) {cs})\n'
               f'            (i, PUnit.unit)))')
        name, op = 'chunkCumsumMapExcl', 'Tensor.cumsum one cell on (exclusive, chunked)'
    else:
        rel = (pre + f'      (0 < {n} → (Spec.cell bs {dst} {w} ({n} - 1)).bind {dec} = some ({enc} ({h} {zero}))) ∧\n'
               f'        ∀ i (hi : i + 1 < {n}), (Spec.cell bs {dst} {w} i).bind {dec} =\n'
               f'          some ({enc} (Tensor.flip (Tensor.map {h} (Tensor.cumsum (Tensor.map {u}\n'
               f'            (Tensor.flip x {ax})) {cs})) {ax} (⟨i + 1, hi⟩, PUnit.unit)))')
        name, op = 'chunkCumsumMapExclRev', 'reversed Tensor.cumsum one cell on (exclusive, chunked)'
    onto = lambda tt: 'Layout.onto_float _ _' if tt.startswith('(.fp') else 'Layout.onto_int _ _'
    inp = (f'(∃ x : Tensor ({ty}) [{n}], {hold} {src} {w} (Shape.size [{n}]) x{at}) ∧\n'
           f'    ∃ O : Tensor ({tyA}) [{nc}], {holdA} {ob} {wa} (Shape.size [{nc}]) O{at}')
    ex = (f'⟨Spec.holds_exists ({onto(t)}) (by decide +kernel),\n'
          f'    Spec.holds_exists ({onto(tA)}) (by decide +kernel)⟩')
    us = '' if uh == '_ _' else '(u := {}) (h := {}) '.format(*(('id', 'id') if uh == 'id id' else (u, h)))
    hP = '(Spec.prefixOffsets_of_carry_bits hP)' if carry else 'hP'
    return (rel, f'.imp fun _ hb _ _ hx hO hP => Spec.holds_{name} {us}{hyps}\n    (by decide) hb hx hO {hP}',
            op, inp, ex)


def torch(fam, spec, el, a, mem='MEM'):
    """The TorchLean relation of a family spec's blocks and the term proving it from the spec's
    `Kernel.Sound` (MojoProof/Kernels/SpecTorch.lean), or None: the transpose's is
    `Tensor.permute` of axes 1 and 2 of an `[F, C, RS]` source holding its first `m` cells at
    the launch's memory, the gather's TorchLean's index selection along axis 1 of an
    `[O, D, I]` source at the index block's `J` indices, both at the launch's memory, the fill's `Tensor.full [n]` of the zero bytes' value, the
    elementwise kernel's TorchLean pointwise op of two `[4]` sources (`x + y`, `x - y`,
    `Tensor.zipWith` of `*`, `/`; MojoProof/Kernels/SpecElem.lean). With them, the input
    corollary's statement and proof: at the row's memory `mem` the premises are met (the source,
    the index block, the elementwise kernel's two sources; the fill's destination, the output
    side), by `Spec.holds_exists` and `Spec.indices_exists` with the cells decoded by the kernel.
    Returned as (relation, proof, op, input statement, input proof)."""
    ty, t, enc, zero = el
    hold = f'Spec.Holds {a}.prog.layout {t} {enc}'
    onto = 'Layout.onto_float _ _' if t.startswith('(.fp') else 'Layout.onto_int _ _'
    ex = f'Spec.holds_exists ({onto}) (by decide +kernel)'
    at = f'\n        {mem}.blocks'
    g = re.fullmatch(r'Spec\.map2 \S+ \(\.fp \.\w+\) (\d+) (\d+) (\d+) (\d+) 4 '
                     r'\(Spec\.lift2 .* \(· (\S) ·\)\) MEM0', spec)
    if fam == 'elem' and g:
        sa, sb, dst, w, sym = g.groups()
        op = next(v for v in BINOPS.values() if v[0] == sym)
        rel = (f'∀ x y : Tensor ({ty}) [4],\n      {hold} {sa} {w} 4 x{at} →\n'
               f'      {hold} {sb} {w} 4 y{at} →\n      {hold} {dst} {w} 4 {op[1]} bs')
        inp = (f'(∃ x : Tensor ({ty}) [4], {hold} {sa} {w} 4 x{at}) ∧\n'
               f'    ∃ y : Tensor ({ty}) [4], {hold} {sb} {w} 4 y{at}')
        return (rel, '.zipWith _ _ _ _ (Val.float?_ofFloat _)', op[2], inp, f'⟨{ex}, {ex}⟩')
    sel = lambda o, d, i, j: (f'(Tensor.gather x (Shape.selectDims [{o}, {d}, {i}] ⟨1, by simp [Shape.rank]⟩)\n'
                              f'          (Shape.selectBatch [{o}, {d}, {i}] ⟨1, by simp [Shape.rank]⟩ {j})\n'
                              f'          (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind) ([{o}, {d}, {i}].set 1 {j})\n'
                              f'          (.select [{o}, {d}, {i}] ⟨1, by simp [Shape.rank]⟩ {j}) (by tensor_shape))')
    g = re.fullmatch(r'Spec\.fold(?:Rev)? \S+ (\(\.fp \.\w+\)|\(\.int \d+\)) \1 (\d+) (\d+) (\d+) \d+ (\d+) '
                     r'.* MEM0', spec)
    gw = re.fullmatch(r'Spec\.fold(?:Rev)? \S+ (\(\.fp \.\w+\)|\(\.int \d+\)) (\(\.fp \.\w+\)|\(\.int \d+\)) '
                      r'(\d+) (\d+) (\d+) (\d+) (\d+) \(Spec\.liftAcc \(.*?\) \(.*?\) \(.*?\) '
                      r'\((fun s a => [^()]*)\)\) .* MEM0', spec)
    if fam in ('sum', 'sumrev') and gw:   # a widening sum: the source at its own type
        st, _, src, dst, ws, wd, n, fn = gw.groups()
        sel = element(re.sub(r'\(\.fp \.(\w+)\)|\(\.int (\d+)\)',
                             lambda m: m.group(1) or f'i{m.group(2)}', st))
        sty, _, senc, _ = sel
        shold = f'Spec.Holds {a}.prog.layout {st} {senc}'
        srt = 'Val.float?_ofFloat' if st.startswith('(.fp') else 'Val.bits?_bits'
        rt = 'Val.float?_ofFloat' if t.startswith('(.fp') else 'Val.bits?_bits'
        sonto = 'Layout.onto_float _ _' if st.startswith('(.fp') else 'Layout.onto_int _ _'
        arg, name = (('(Tensor.flip x [⟨0, Nat.zero_lt_one⟩])', 'foldlRev') if fam == 'sumrev'
                     else ('x', 'foldl'))
        rel = (f'∀ x : Tensor ({sty}) [{n}],\n      {shold} {src} {ws} (Shape.size [{n}]) x{at} →\n'
               f'      (Spec.cell bs {dst} {wd} 0).bind ({a}.prog.layout.decode {t}) =\n'
               f'        some ({enc} (Tensor.foldl ({fn}) 0 {arg}))')
        inp = f'∃ x : Tensor ({sty}) [{n}], {shold} {src} {ws} (Shape.size [{n}]) x{at}'
        return (rel, f'.{name} _ _ _ _ _ 0 (Spec.liftAcc_enc ({rt} _) ({srt} _))',
                f'Tensor.foldl ({fn}) 0' + ('' if fam == 'sum' else ' ∘ Tensor.flip [0]'), inp,
                f'Spec.holds_exists ({sonto}) (by decide +kernel)')
    if fam in ('sum', 'sumrev') and g:
        _, src, dst, w, n = g.groups()
        rt = 'Val.float?_ofFloat' if t.startswith('(.fp') else 'Val.bits?_bits'
        arg, name = (('(Tensor.flip x [⟨0, Nat.zero_lt_one⟩])', 'sumRev') if fam == 'sumrev'
                     else ('x', 'sum'))
        rel = (f'∀ x : Tensor ({ty}) [{n}],\n      {hold} {src} {w} (Shape.size [{n}]) x{at} →\n'
               f'      (Spec.cell bs {dst} {w} 0).bind ({a}.prog.layout.decode {t}) =\n'
               f'        some ({enc} (Tensor.sum {arg}))')
        inp = f'∃ x : Tensor ({ty}) [{n}], {hold} {src} {w} (Shape.size [{n}]) x{at}'
        return (rel, f'.{name} _ _ _ _ _ (Spec.lift2_enc ({rt} _))',
                'Tensor.sum' if fam == 'sum' else 'Tensor.sum (Tensor.flip x [0])', inp, ex)
    g = re.fullmatch(r'Spec\.scanAt \S+ (\(\.fp \.\w+\)|\(\.int \d+\)) \1 (\d+) (\d+) (\d+) (\d+) '
                     r'(id|\(fun k => \d+ - 1 - k\)) (\d+) ([01]) (.*) MEM0', spec)
    if fam in SCANS and g:   # TorchLean's cumsum (of the reversal, reversed)
        _, src, dst, w, _, _, n, _, rest = g.groups()
        rt = 'Val.float?_ofFloat' if t.startswith('(.fp') else 'Val.bits?_bits'
        inp = f'∃ x : Tensor ({ty}) [{n}], {hold} {src} {w} (Shape.size [{n}]) x{at}'
        cs, ax = '⟨0, Nat.zero_lt_one⟩', '[⟨0, Nat.zero_lt_one⟩]'
        gw = re.fullmatch(r'\(Spec\.liftAcc (\S+ \S+) \S+ \S+ \S+ \S+ \(fun s a => s \+ ([^()]*)\)\) '
                          r'\(Spec\.lift \S+ \S+ \S+ \S+ \(fun s => ([^()]*)\)\) .*', rest)
        if gw:                # a narrow cell widened, scanned in the accumulator, narrowed back
            dec, u, h = gw.groups()
            art = 'Val.float?_ofFloat' if dec.startswith('(Val.float?') else 'Val.bits?_bits'
            hyps = f'(Spec.liftAcc_enc ({art} _) ({rt} _))\n    (Spec.lift_enc ({art} _))'
            u, h = f'(fun a => {u})', f'(fun s => {h})'   # in the relation; the proof infers them
            zb = re.fullmatch(r'\(Val\.bits\? (\d+)\)', dec)   # `h 0`: the accumulator's zero
            zero = f'(0 : BitVec {zb.group(1)})' if zb else '0'
            # the proof's maps: inferred (given, a bit narrowing's `fin` is left open), but given for
            # a float exclusive scan (inferred, its `h 0` times out at `isDefEq`)
            uh = f'{u} {h}' if fam in ('scanexcl', 'scanexclrev') and not zb else '_ _'
        elif fam == 'scan':
            rel = (f'∀ x : Tensor ({ty}) [{n}],\n      {hold} {src} {w} (Shape.size [{n}]) x{at} →\n'
                   f'      {hold} {dst} {w} {n} (Tensor.cumsum x {cs}) bs')
            return rel, f'.cumsum _ _ _ _ _ (Spec.lift2_enc ({rt} _))', 'Tensor.cumsum', inp, ex
        else:                 # one type: the identity widening and narrowing
            u, h, hyps, zero, uh = 'id', 'id', f'(Spec.lift2_enc ({rt} _)) (fun _ => rfl)', '0', 'id id'
        pre = f'∀ x : Tensor ({ty}) [{n}],\n      {hold} {src} {w} (Shape.size [{n}]) x{at} →\n'
        if fam == 'scan':
            rel = (pre + f'      {hold} {dst} {w} {n}\n        (Tensor.map {h}\n'
                   f'          (Tensor.cumsum (Tensor.map {u} x) {cs})) bs')
            name, op = 'cumsumMap', 'Tensor.map h ∘ Tensor.cumsum ∘ Tensor.map u'
        elif fam == 'scanrev':
            rel = (pre + f'      {hold} {dst} {w} {n}\n        (Tensor.flip (Tensor.map {h}\n'
                   f'          (Tensor.cumsum (Tensor.map {u} (Tensor.flip x {ax})) {cs})) {ax}) bs')
            name, op = 'cumsumMapRev', 'Tensor.flip [0] ∘ Tensor.map h ∘ Tensor.cumsum ∘ Tensor.map u ∘ Tensor.flip [0]'
        elif fam == 'scanexcl':
            dec = f'({a}.prog.layout.decode {t})'
            rel = (pre + f'      (0 < {n} → (Spec.cell bs {dst} {w} 0).bind {dec} = some ({enc} ({h} {zero}))) ∧\n'
                   f'        ∀ i : Fin {n}, (i : Nat) + 1 < {n} → (Spec.cell bs {dst} {w} (i + 1)).bind {dec} =\n'
                   f'          some ({enc} (Tensor.map {h} (Tensor.cumsum (Tensor.map {u} x) {cs})\n'
                   f'            (i, PUnit.unit)))')
            name, op = 'cumsumMapExcl', 'Tensor.cumsum one cell on (exclusive)'
        else:
            dec = f'({a}.prog.layout.decode {t})'
            rel = (pre + f'      (0 < {n} → (Spec.cell bs {dst} {w} ({n} - 1)).bind {dec} = some ({enc} ({h} {zero}))) ∧\n'
                   f'        ∀ i (hi : i + 1 < {n}), (Spec.cell bs {dst} {w} i).bind {dec} =\n'
                   f'          some ({enc} (Tensor.flip (Tensor.map {h} (Tensor.cumsum (Tensor.map {u}\n'
                   f'            (Tensor.flip x {ax})) {cs})) {ax} (⟨i + 1, hi⟩, PUnit.unit)))')
            name, op = 'cumsumMapExclRev', 'reversed Tensor.cumsum one cell on (exclusive)'
        return rel, f'.{name} _ _ _ _ _ _ {uh} {hyps}', op, inp, ex
    g = re.match(r'Spec\.gemmAt \S+ \(\.fp \.(\w+)\) \(\.fp \.\w+\) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) '
                 r'(\d+) (\d+) (\d+) (true|false) \(Spec\.liftDot \S+ \S+ \S+ \S+ \S+ \S+ '
                 r'\(fun s p q => s \+ (Model\.cast \S+ \S+ )?p \* ', spec)
    if fam == 'gemv' and spec in GV:   # the warp's order, bit-exact (Spec.holds_gemv)
        sty, dty, ta, u, h, M, N, v, extra, c, rblk, lda, ldc = GV[spec]
        ety, st, senc, _ = element(sty)
        uf, hf = f'(fun a => {u})', f'(fun _ s => {h})'
        hfin = ('(fun _ => Spec.lift_enc (Val.float?_ofFloat _))' if h != 's' else '(fun _ _ => rfl)')
        val = f'(Spec.warpMatvec 5 {v} {uf} x y i)'
        out = f'{hf} i {val}'
        rx, hs, us, rin, rex = '', 'hx hy', '_ _', '', ''
        mex = 'Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel)'
        if extra:   # a third operand: the row's bias or residual R, or a tensor of its coordinates
            kind, rty, ldr, G, F = extra
            rety, rt, renc, _ = element(rty)
            R = 'R' if kind == 'bias' else f'(Tensor.ofCoordFn (s := [{M}, 1]) fun c => {F} c.1 c.2.1)'
            hf = f'(fun i s => {G} s (Tensor.get2 {R} i 0))'
            out = f'{G} {val} (Tensor.get2 {R} i 0)'
            if kind == 'bias':
                rhold = f'Spec.Mat {a}.prog.layout {rt} {renc} {rblk} {WIDTH[rty]} {ldr}'
                rx, rin = f' (R : Tensor ({rety}) [{M}, 1])', f'      {rhold} R{at} →\n'
                hs, us = 'hx hy hR', '_ _ R'   # R named: h reads it
                rex = f',\n    {mex}'
                # by intro/exact: a term `fun` here elaborates against the stride's literal and overflows
                # maxRecDepth at a stride of 3072 (B8843); the tactic form unifies at the stated type
                hfin = '(by intro i s; exact Spec.zipCell_enc hR (Val.float?_ofFloat _) (Val.float?_ofFloat _) i 0 s)'
            else:
                hfin = f'(fun i s => Spec.lift_coord (Val.float?_ofFloat _) {G} {F} i 0 s)'
        rel = (f'∀ (x : Tensor ({ety}) [{M}, {N}]) (y : Tensor ({ety}) [{N}]){rx},\n'
               f'      Spec.Mat {a}.prog.layout {st} {senc} 2 {WIDTH[sty]} {lda} x{at} →\n'
               f'      Spec.Holds {a}.prog.layout {st} {senc} 3 {WIDTH[sty]} (Shape.size [{N}]) y{at} →\n'
               + rin +
               f'      ∀ i : Fin {M}, (Spec.cell bs {c} {WIDTH[dty]} (i.val * {ldc})).bind ({a}.prog.layout.decode {t}) =\n'
               f'        some ({enc} ({out}))')
        inp = (f'(∃ x : Tensor ({ety}) [{M}, {N}], Spec.Mat {a}.prog.layout {st} {senc} 2 {WIDTH[sty]} {lda} x{at}) ∧\n'
               f'    ' + ('(' if extra and extra[0] == 'bias' else '')
               + f'∃ y : Tensor ({ety}) [{N}], Spec.Holds {a}.prog.layout {st} {senc} 3 {WIDTH[sty]} (Shape.size [{N}]) y{at}'
               + (f') ∧\n    ∃ R : Tensor ({rety}) [{M}, 1], {rhold} R{at}' if extra and extra[0] == 'bias' else ''))
        op = (f'Spec.warpMatvec 5 {v} u x y, the warp\'s order (the reals\' Tensor.contract .matvec entry by '
              f'Spec.warpMatvec_matvec)')
        if extra:
            op = (f'g of {op} and ' + ('R (a bias or residual) at the row' if extra[0] == 'bias'
                                       else 'a tensor of the row\'s coordinate'))
        return (rel, f'.imp fun _ hb {us} {hs} => Spec.holds_gemv (u := {uf}) (h := {hf})\n'
                     f'    (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))\n'
                     f'    (Spec.lift2_enc (Val.float?_ofFloat _)) {hfin} hb hx hy',
                op, inp, f'⟨{mex},\n    {ex}{rex}⟩')
    if fam == 'matmul' and g and spec in MM_THIRD:   # TorchLean's zipWith of the matmul and a third tensor
        sty, sa, sb, dst, ws, wd, M, K, P, lda, ldb, ldc, tb, u = g.groups()
        kind, rty, ldr, gt, F, rblk = MM_THIRD[spec]
        ety, st, senc, _ = element(sty)
        rety, rt, renc, _ = element(rty)
        shold = f'Spec.Mat {a}.prog.layout {st} {senc}'
        dhold = f'Spec.Mat {a}.prog.layout {t} {enc}'
        uf = f'(fun a => {u}a)' if u else 'id'
        yv = f'(Tensor.permute y (Shape.adjacentSwap [{P}, {K}] 0) [{K}, {P}])' if tb == 'true' else 'y'
        yt = f'[{P}, {K}]' if tb == 'true' else f'[{K}, {P}]'
        hy = '(Spec.mat_transpose hy)' if tb == 'true' else 'hy'
        R = 'R' if kind == 'bias' else f'(Tensor.ofCoordFn (s := [{M}, {P}]) fun c => {F} c.1 c.2.1)'
        prod = (f'(Tensor.zipWith {gt} (Tensor.matmul (Tensor.map {uf} x)\n          (Tensor.map {uf} {yv}))\n'
                f'          {R})')
        rhold = f'Spec.Mat {a}.prog.layout {rt} {renc} {rblk} {WIDTH[rty]} {ldr}'
        rel = (f'∀ (x : Tensor ({ety}) [{M}, {K}]) (y : Tensor ({ety}) {yt})'
               + (f' (R : Tensor ({rety}) [{M}, {P}])' if kind == 'bias' else '') + ',\n'
               f'      {shold} {sa} {ws} {lda} x{at} →\n      {shold} {sb} {ws} {ldb} y{at} →\n'
               + (f'      {rhold} R{at} →\n' if kind == 'bias' else '')
               + f'      {dhold} {dst} {wd} {ldc}\n        {prod} bs')
        inp = (f'(∃ x : Tensor ({ety}) [{M}, {K}], {shold} {sa} {ws} {lda} x{at}) ∧\n'
               f'    (∃ y : Tensor ({ety}) {yt}, {shold} {sb} {ws} {ldb} y{at})'
               + (f' ∧\n    ∃ R : Tensor ({rety}) [{M}, {P}], {rhold} R{at}' if kind == 'bias' else ''))
        mex = 'Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel)'
        hfin = ('(Spec.zipCell_enc hR (Val.float?_ofFloat _) (Val.float?_ofFloat _))' if kind == 'bias'
                else f'(Spec.lift_coord (Val.float?_ofFloat _) {gt} {F})')
        hs = 'hx hy hR' if kind == 'bias' else 'hx hy'
        us = '_ _ _' if kind == 'bias' else '_ _'
        return (rel, f'.imp fun _ hb {us} {hs} => Spec.holds_gemmZip (u := {uf}) (g := {gt})\n    (Spec.liftDot_enc (Val.float?_ofFloat _) '
                     f'(Val.float?_ofFloat _)) {hfin} hb hx {hy}',
                'Tensor.zipWith g (Tensor.matmul (Tensor.map u x) (Tensor.map u ' + ('yᵀ' if tb == 'true' else 'y')
                + ')) ' + ('R (a bias or residual)' if kind == 'bias' else '(a tensor of the coordinates)'),
                inp, f'⟨{mex},\n    {mex}' + (f',\n    {mex}⟩' if kind == 'bias' else '⟩'))
    g = re.fullmatch(r'Spec\.gemm \S+ \(\.fp \.(\w+)\) \(\.fp \.\w+\) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) '
                     r'(\d+) (\d+) (\d+) (true|false) \(Spec\.liftDot \S+ \S+ \S+ \S+ \S+ \S+ '
                     r'\(fun s p q => s \+ (Model\.cast \S+ \S+ )?p \* .*?\)\) (some|\(Spec\.lift \S+ \S+ \S+ \S+ '
                     r'\(fun s => (.*)\)\)) \(Val\.ofFloat \.float 0\) MEM0', spec)
    if fam == 'matmul' and g:   # TorchLean's matmul of the widened factors, narrowed
        sty, sa, sb, dst, ws, wd, M, K, P, lda, ldb, ldc, tb, u, fin, h = g.groups()
        ety, st, senc, _ = element(sty)
        shold = f'Spec.Mat {a}.prog.layout {st} {senc}'
        dhold = f'Spec.Mat {a}.prog.layout {t} {enc}'
        uf = f'(fun a => {u}a)' if u else 'id'
        hf = f'(fun s => {h})' if h else 'id'
        yv = f'(Tensor.permute y (Shape.adjacentSwap [{P}, {K}] 0) [{K}, {P}])' if tb == 'true' else 'y'
        yt = f'[{P}, {K}]' if tb == 'true' else f'[{K}, {P}]'
        prod = f'(Tensor.map {hf} (Tensor.matmul (Tensor.map {uf} x)\n          (Tensor.map {uf} {yv})))'
        rel = (f'∀ (x : Tensor ({ety}) [{M}, {K}]) (y : Tensor ({ety}) {yt}),\n'
               f'      {shold} {sa} {ws} {lda} x{at} →\n      {shold} {sb} {ws} {ldb} y{at} →\n'
               f'      {dhold} {dst} {wd} {ldc}\n        {prod} bs')
        inp = (f'(∃ x : Tensor ({ety}) [{M}, {K}], {shold} {sa} {ws} {lda} x{at}) ∧\n'
               f'    ∃ y : Tensor ({ety}) {yt}, {shold} {sb} {ws} {ldb} y{at}')
        mex = 'Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel)'
        hfin = '(Spec.lift_enc (Val.float?_ofFloat _))' if h else '(fun _ => rfl)'
        name = 'holds_gemmT' if tb == 'true' else 'holds_gemm'
        return (rel, f'.imp fun _ hb _ _ hx hy => Spec.{name} (u := {uf}) (h := {hf})\n    (Spec.liftDot_enc (Val.float?_ofFloat _) '
                     f'(Val.float?_ofFloat _)) {hfin} hb hx hy',
                'Tensor.map h ∘ Tensor.matmul (Tensor.map u x) (Tensor.map u ' + ('yᵀ' if tb == 'true' else 'y') + ')',
                inp, f'⟨{mex},\n    {mex}⟩')
    g = re.fullmatch(r'Spec\.pull (\d+) (\d+) (\d+) (\d+) \(Spec\.krsc (\d+) (\d+)\) MEM0', spec)
    if fam == 'copy' and g:
        src, dst, w, n, c, rs = map(int, g.groups())
        m, f = (3 * rs + 1, 1) if n == 4 and n % (c * rs) else (n, n // (c * rs))
        rel = (f'∀ x : Tensor ({ty}) [{f}, {c}, {rs}],\n      {hold} {src} {w} {m} x{at} →\n'
               f'      {hold} {dst} {w} {n}\n        (Tensor.permute x (Equiv.swap '
               f'(⟨1, by simp [Shape.rank]⟩ : Fin (Shape.rank [{f}, {c}, {rs}]))\n'
               f'          ⟨2, by simp [Shape.rank]⟩) [{f}, {rs}, {c}] (by tensor_shape)) bs')
        inp = f'∃ x : Tensor ({ty}) [{f}, {c}, {rs}], {hold} {src} {w} {m} x{at}'
        return rel, '.transpose _ _ _ (by decide +kernel)', 'Tensor.permute (1 2)', inp, ex
    g = re.fullmatch(r'Spec\.select (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) MEM0', spec)
    if fam == 'gather' and g:
        src, dst, ib, d, j, i, n = map(int, g.groups())
        o = n // (j * i)
        rel = (f'∀ (x : Tensor ({ty}) [{o}, {d}, {i}]) (ind : Tensor (Fin {d}) [{j}]),\n'
               f'      {hold} {src} 4 (Shape.size [{o}, {d}, {i}]) x{at} →\n'
               f'      Spec.Indices {ib} ind{at} →\n'
               f'      {hold} {dst} 4 {n}\n        {sel(o, d, i, j)} bs')
        inp = (f'(∃ x : Tensor ({ty}) [{o}, {d}, {i}],\n      {hold} {src} 4 (Shape.size [{o}, {d}, {i}]) x{at}) ∧\n'
               f'    ∃ ind : Tensor (Fin {d}) [{j}], Spec.Indices {ib} ind{at}')
        return (rel, '.select _ _ _', 'Tensor.gather (selectIndices 1)', inp,
                f'⟨{ex}, Spec.indices_exists (by decide +kernel)⟩')
    g = re.fullmatch(r'Spec\.padAt (\d+) (\d+) (\d+) (\d+) (\[[\d, ]+\]) (.*) MEM0', spec)
    if fam == 'pad' and g and t.startswith('(.fp'):
        src, dst, w, n, S, pads = g.groups()
        v, P = f'(Model.ofNatBits 7 : {ty})', f'(Shape.pad {S} {pads})'
        rel = (f'∀ (x : Tensor ({ty}) {S}) (v : {ty}),\n      {hold} {src} {w} (Shape.size {S}) x{at} →\n'
               f'      {hold} {dst} {w} {n} (Tensor.full {P} v){at} →\n'
               f'      {hold} {dst} {w} {n}\n        (Tensor.pad x {pads} v) bs')
        inp = (f'(∃ x : Tensor ({ty}) {S}, {hold} {src} {w} (Shape.size {S}) x{at}) ∧\n'
               f'    {hold} {dst} {w} {n} (Tensor.full {P} {v}){at}')
        return (rel, '.pad _ _ _', 'Tensor.pad', inp,
                f'⟨{ex},\n    Spec.holds_fill (v := {leb(w, 7)}) (by decide +kernel) (by decide +kernel)⟩')
    g = re.fullmatch(r'Spec\.partialsAt \S+ \(\.fp \.float\) \(\.fp \.(\w+)\) (\d+) (\d+) 4 (\d+) (\d+) (\d+) (\d+) '
                     r'\(Spec\.lift2 .*\) (some|\(Spec\.lift \S+ \S+ \S+ \S+ \(fun s => (.*)\)\)) '
                     r'\(Val\.ofFloat \.float 0\) MEM0', spec)
    if fam == 'partials' and g:
        dty, src, dst, wd, K, S, N, _, h = g.groups()
        sty, st, senc, _ = element('float')
        shold = f'Spec.Holds {a}.prog.layout {st} {senc}'
        hf = f'(fun s => {h})' if h else 'id'
        rel = (f'∀ x : Tensor ({sty}) [{K}, {S}],\n      {shold} {src} 4 (Shape.size [{K}, {S}]) x{at} →\n'
               f'      {hold} {dst} {wd} {N}\n        (Tensor.map {hf} (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x)) bs')
        inp = f'∃ x : Tensor ({sty}) [{K}, {S}], {shold} {src} 4 (Shape.size [{K}, {S}]) x{at}'
        hfin = '(Spec.lift_enc (Val.float?_ofFloat _))' if h else '(fun _ => rfl)'
        return (rel, f'.partialsMap _ _ _ _ _ _ {hf}\n    (Spec.lift2_enc (Val.float?_ofFloat _)) {hfin}',
                'Tensor.map h ∘ Tensor.reduceOuterAxis Tensor.sum', inp,
                'Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)')
    g = re.fullmatch(r'Spec\.pullOr (\d+) (\d+) (\d+) (\d+) \(Spec\.padRows (\d+) (\d+) \(Spec\.permAt '
                     r'(\[[\d, ]+\]) (\[[\d, ]+\]) (\[[\d, ]+\])\)\) \(leBytes \d+ 0\) MEM0', spec)
    if fam == 'nk' and g and t.startswith('(.fp'):
        src, dst, w, n, K, Kp = map(int, g.groups()[:6])
        S, O, I = g.groups()[6:]
        s, out, inv = (list(map(int, re.findall(r'\d+', v))) for v in (S, O, I))
        m = 1 + max(r for r in (nk_read(s, inv, out, K, Kp, j) for j in range(n)) if r is not None)
        fin = lambda i: f'⟨{i}, of_decide_eq_true rfl⟩'   # term proofs: no tactic left for `(by decide)` below
        sw = ' *\n            '.join(f'Equiv.swap{" (α := Fin (Shape.rank " + S + "))" if k == 0 else ""} {fin(i)} {fin(j)}'
                                     for k, (i, j) in enumerate([(2, 3), (1, 2), (0, 1)] if inv == [1, 2, 3, 0]
                                                                else [(1, 2), (2, 3)]))
        sg = f'({sw})'
        rel = (f'∀ x : Tensor ({ty}) {S},\n      {hold} {src} {w} {m} x{at} →\n'
               f'      {hold} {dst} {w} {n}\n        (Tensor.pad (Tensor.reshape (Tensor.permute x\n'
               f'          {sg} {O} (by decide)) [{out[0]}, {K}] (by decide))\n'
               f'          (fun _ => 0) (Spec.padCols {K} {Kp}) (fun _ => 0) {zero}) bs')
        inp = f'∃ x : Tensor ({ty}) {S}, {hold} {src} {w} {m} x{at}'
        return (rel, '.permutePad _ _ _ _ (by decide) _ (by decide) (by decide +kernel)\n'
                     '    (by decide +kernel)', 'Tensor.pad ∘ Tensor.reshape ∘ Tensor.permute', inp, ex)
    g = re.fullmatch(r'Spec\.fill (\d+) (\d+) (\d+) \(leBytes \d+ 0\)', spec)
    if fam == 'fill' and g:
        dst, w, n = map(int, g.groups())
        rel = f'{hold} {dst} {w} {n} (Tensor.full [{n}] {zero}) bs'
        inp = f'∃ y : Tensor ({ty}) [{n}], {hold} {dst} {w} {n} y{at}'
        return rel, f'.full _ _ _ _ [{n}] (by decide +kernel)', 'Tensor.full', inp, ex
    return None


def vec(kernel):
    """The vector width `V` of an FCRS to KRSC kernel's name (`..._fcrs_to_krsc_<type>_<V>_<hash>`):
    each thread copies `V` consecutive output cells; 1 when the name has none."""
    m = re.search(r'fcrs_to_krsc_\w+?_(\d+)_[0-9a-f]+$', kernel)
    return int(m.group(1)) if m else 1


def split_top(s):
    """The comma-separated items of `s` at bracket depth 0."""
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch in '[(':
            depth += 1
        elif ch in '])':
            depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def parse_safe(text):
    """The alias, kernel index, argument items, read-only flags and mode (the text between the
    kernel and `at`, such as `contract walk 12` for a loop) of a sweep theorem's `mojo_safe`
    command."""
    m = re.search(r'^mojo_safe \S+ :=\s+(ir_\w+)\.prog \1\.fn_(\d+)((?:[ \t]+\w+)*)\s+at \(launch2[^)]*\)\s+'
                  r'\[(.*?)\]\s+\(Witness\.mem \1\.prog\.layout\s+\[(.*?)\]\s*(\[[^\]]*\])?\)',
                  text, re.S | re.M)
    if not m:
        return None
    return m.group(1), int(m.group(2)), split_top(m.group(4)), m.group(6), m.group(3)


def gv_safe(text):
    """The alias, kernel index and argument items of a run-mode sweep theorem (`Kernel.admitsRun`,
    the gemv rows' searched witnesses), with no read-only flags or mode."""
    m = re.search(r'Kernel\.admitsRun (ir_\w+)\.prog \1\.fn_(\d+) \(launch2[^)]*\)\s+\[(.*?)\]\s+\(Witness\.mem',
                  text, re.S)
    if not m:
        return None
    return m.group(1), int(m.group(2)), split_top(m.group(3)), None, None


def with_scalars(items, vals):
    """The argument items with their top-level `Witness.int w _` scalars given `vals`, in order."""
    out, k = [], 0
    for it in items:
        sm = re.fullmatch(r'Witness\.int (\d+) \d+', it)
        if sm:
            if k >= len(vals):
                return None
            out.append(f'Witness.int {sm.group(1)} {vals[k]}')
            k += 1
        else:
            out.append(it)
    return out if k == len(vals) else None


def leb(w, v):
    return f'(leBytes {w} {v})'


PK_DIMS = (2, 3)   # a pack_conv3d_filter_qrscf check's [M, K] source (M rows of K cells), its [K, M] destination


def pk_tile(ir):
    """The tile of a `pack_conv3d_filter_qrscf` kernel's IR, the transpose of an `[M, K]` source
    (the struct argument's pointer) into a `[K, M]` destination (the pointer argument) through a
    shared tile: the signature (a byval struct, a pointer, the i32 scalars `M`, `K`), the tile
    `T` (`mul i64 %ctaid, T`), the shared row pitch (`mul i32 %tid, T + 1`), the row steps
    (`add i64 %tid.y, s` for the steps `s` of `T`), one barrier between four shared stores of
    global loads and four global stores of shared loads: (T, step), or None when the IR has not
    that shape."""
    sig = re.search(r'ptx_kernel void @\w+\(ptr noundef nonnull readonly byval\(\{ ptr, [^)]*\) %0, '
                    r'ptr noundef %1, i32 noundef %2, i32 noundef %3\)', ir)
    t = set(re.findall(r'mul i64 %\d+, (\d+)\n', ir + '\n'))
    pitch = set(re.findall(r'mul i32 %\d+, (\d+)', ir))
    ty = re.search(r'(%\d+) = zext i32 %\d+ to i64\n\s+(%\d+) = add i64 \1, (\d+)', ir)
    if not sig or len(t) != 1 or pitch != {str(int(min(t)) + 1)} or ty is None:
        return None
    T = int(min(t))
    steps = sorted(int(x) for x in re.findall(r'add i64 ' + ty.group(1) + r', (\d+)', ir))
    st = steps[0] if steps else 0
    if not st or steps != list(range(st, T, st)):
        return None
    if (len(re.findall(r'call void @llvm\.nvvm\.barrier', ir)) != 1
            or len(re.findall(r'^\s+store \w+ %\d+, ptr addrspace\(3\)', ir, re.M)) != T // st
            or len(re.findall(r'^\s+%\d+ = load \w+, ptr addrspace\(3\)', ir, re.M)) != T // st
            or len(re.findall(r'^\s+store \w+ %\d+, ptr %\d+', ir, re.M)) != T // st):
        return None
    return T, st


def qrscf(ir):
    """The channels `C` and taps `RS` of a conv3d `qrscf_to_nk` kernel's IR: thread `i` below its
    guard `icmp sge i64 %i, N` reads input cell `i % C * RS + i / C`, `C` its first
    `udiv i64 %i, C` and `RS = N / C`; None when the IR has not that shape."""
    g = re.search(r'icmp sge i64 %\d+, (\d+)', ir)
    c = re.search(r'udiv i64 %\d+, (\d+)', ir)
    if not g or not c or int(g.group(1)) % int(c.group(1)):
        return None
    return int(c.group(1)), int(g.group(1)) // int(c.group(1))


# matmul_kernel_naive's check: M x P threads of one block (`mm_witness`: 2 x 2 where the buffers stay
# small), thread (x, y) folding row x of the M x K source A (block 2) against column y of the K x P
# source B (block 3; read transposed, B[y * ldb + k], for the `True` kernels) into C[x * ldc + y]
# (block 1; an epilogue_fn's captured layout, block 4), K = 4, the scalars M, P, K (then a
# compute_fn's bias layout, block 4: `MM_R` at its stride). A runtime row stride is given one more than its row's width
# (lda = K + 1, ldb = P + 1 or K + 1, ldc = P + 1), so a kernel indexing by the width instead of the
# stride fails; a static stride is the IR's. The values (`MM_A`, `MM_B`): entry (0, 0)'s products are
# 2^24, 1, 1, -2^24, whose float sum in index order is 0 (each 1 is lost to rounding at 2^24), in
# reverse order 2, pairwise 1, all exact at bfloat16 and half after the narrowing; the other entries
# tell rows from columns (3, 8197, 10 in index order).
MM_DIMS = (2, 4, 2)                                    # M, K, P
MM_R = [[1, 2], [3, 5]]                                # the bias or residual, M x P
MM_THIRD = {}   # a Spec.gemmAt text: (kind, its third operand's type, the bias's stride, g, F, its block)
MM_A = [[4096, 1, 1, -4096], [1, 2, 3, 1]]             # M x K
MM_B = [[4096, 1], [1, 1], [1, 2], [4096, 1]]          # K x P


def fbits(ty, v):
    """The bits of the float `v` (exact in the format) at a float type of the IR."""
    import struct
    if ty == 'half':
        return struct.unpack('<H', struct.pack('<e', v))[0]
    b = struct.unpack('<I', struct.pack('<f', v))[0]
    return b >> 16 if ty == 'bfloat' else b


def mm_forms(ir):
    """The index forms of a naive matmul kernel's IR: for each GEP into a buffer, (buffer argument,
    index polynomial), the polynomial a dict from monomials (sorted tuples of symbols) to integer
    coefficients over `x` (global id x), `y` (global id y), `k` (the loop's i64 phi), the struct
    fields read (`f<arg>_<path>`) and the i32 scalars (`a<arg>`); a block's id 0 (one block of
    threads); with the guard and loop bound checks: (forms, ok)."""
    val, base, gep, ok = {}, {}, [], {'gx': False, 'gy': False, 'kb': False}

    def mul(p, q):
        r = {}
        for m1, c1 in p.items():
            for m2, c2 in q.items():
                m = tuple(sorted(m1 + m2))
                r[m] = r.get(m, 0) + c1 * c2
        return {m: c for m, c in r.items() if c}

    def add(p, q, s=1):
        r = dict(p)
        for m, c in q.items():
            r[m] = r.get(m, 0) + s * c
        return {m: c for m, c in r.items() if c}

    def op(x):
        if re.fullmatch(r'-?\d+', x):
            return {(): int(x)} if int(x) else {}
        return val.get(x)

    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    if not m:
        return None, ok
    arg = {}
    for j, p in enumerate(re.findall(r'(?:ptr|i32|i64)[^%]*(%\d+)', m.group(1))):
        val[p], arg[p] = {(f'a{j}',): 1}, j
    loads = {}
    phi = []
    for ln in ir.split('\n'):
        g = re.match(r'\s+(%\d+) = (.*)$', ln)
        if not g:
            continue
        d, e = g.groups()
        if (h := re.match(r'load \{.*\}, ptr (%\d+)', e)) and h.group(1) in arg:
            loads[d] = arg[h.group(1)]
        elif (h := re.match(r'extractvalue \{.*\} (%\d+), ([\d, ]+)$', e)) and h.group(1) in loads:
            path = h.group(2).replace(' ', '').replace(',', '')
            if path == '0':
                base[d] = loads[h.group(1)]
            else:
                val[d] = {(f'f{loads[h.group(1)]}_{path}',): 1}
        elif (h := re.match(r'(?:sext|zext|trunc) i\d+ (%\d+) to i\d+$', e)) and h.group(1) in val:
            val[d] = val[h.group(1)]
        elif (h := re.match(r'(mul|add|sub|shl)(?: nsw| nuw)* i\d+ (\S+), (\S+)$', e)):
            p, q = op(h.group(2)), op(h.group(3))
            if p is None or q is None:
                continue
            if h.group(1) == 'mul':
                val[d] = mul(p, q)
            elif h.group(1) == 'shl' and set(q) <= {()}:
                val[d] = mul(p, {(): 2 ** q.get((), 0)})
            elif h.group(1) in ('add', 'sub'):
                val[d] = add(p, q, 1 if h.group(1) == 'add' else -1)
        elif (h := re.match(r'call i32 @llvm\.nvvm\.read\.ptx\.sreg\.(tid|ctaid|ntid)\.([xy])\(\)', e)):
            val[d] = {(h.group(2),): 1} if h.group(1) == 'tid' else ({} if h.group(1) == 'ctaid' else {(): 2})
        elif (h := re.match(r'call i64 @llvm\.smax\.i64\(i64 (%\d+), i64 0\)', e)):
            ok['kb'] = val.get(h.group(1)) == {('a5',): 1}
            val[d] = {('kbound',): 1}
        elif (h := re.match(r'phi i64 \[ 0, ', e)):
            phi.append(d)
            val[d] = {('k',): 1}
        elif (h := re.match(r'icmp sge i64 (%\d+), (%\d+)$', e)):
            p, q = val.get(h.group(1)), val.get(h.group(2))
            ok['gx'] |= p == {('x',): 1} and q == {('a3',): 1}
            ok['gy'] |= p == {('y',): 1} and q == {('a4',): 1}
        elif (h := re.match(r'getelementptr inbounds (\w+), ptr (%\d+), i64 (%\d+)$', e)):
            if h.group(2) in base and h.group(3) in val:
                gep.append((base[h.group(2)], h.group(1), val[h.group(3)]))
    ok['phi'] = len(phi) == 1
    return gep, ok


def mm_struct(ty):
    """The fields of a matmul buffer's `byval` struct type `{ ptr, { { F, F }, { F, F } } }` (F
    `i64` or `{}`): the four flags shape 0, shape 1, stride 0, stride 1 (True for a runtime i64),
    or None."""
    m = re.fullmatch(r'\{ ptr, \{ \{ (i64|\{\}), (i64|\{\}) \}, \{ (i64|\{\}), (i64|\{\}) \} \} \}', ty)
    return [f == 'i64' for f in m.groups()] if m else None


MM_FOPS = {'fadd': '+', 'fmul': '*'}   # the tail's float operations by a constant (`mm_tail`)
MM_SCALAR = 2.0   # the value of a compute_fn's float scalar argument %6 (`mm_try`)


def mm_tail(ir, scalar=None, third=None, base=None):
    """The final map of a naive matmul kernel's IR, from the float accumulator `s` (the loop's
    float phi, read at the loop's exit) to the stored value, as a FloatLib term in `s`, or None:
    the stored value is `s` or a chain of `fptrunc`, `fpext` (`Model.cast`) and `fadd`, `fmul`
    (any fast-math flags) of the chain and a float constant (`Model.ofNatBits` of its bits at the
    operation's type, in the IR's operand order; the float argument `%6` read as the constant
    `scalar` when given), as `matmul_kernel_naive` (one `fptrunc` or none) and the `compute_fn`
    kernels whose lambda adds or scales by a constant or a float argument; one store. Any other
    instruction in the chain (a load: a bias or residual read; an index-dependent factor:
    `sitofp` of the coordinates) gives None, unless `third` is a list: then one operand of the
    chain may be a load of the fourth buffer's element (a bias or residual) or a `sitofp` of index
    arithmetic (a factor of the coordinates), the term's variable `r`, and `third` gets
    (kind 'bias' or 'coord', the element type, the converted integer's name). With `base`, the
    chain starts at that value instead of the loop's phi (a gemv's last shuffle round)."""
    if len(re.findall(r'^\s+store ', ir, re.M)) != 1:
        return None
    acc = [base] if base else re.findall(r'^\s+(%\d+) = phi float \[ 0\.0', ir, re.M)
    st = re.search(r'^\s+store (half|bfloat|float) (%\d+), ptr', ir, re.M)
    if len(acc) != 1 or not st:
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))

    def const(c, ty):
        if re.fullmatch(r'-?\d+\.\d+e[+-]\d+', c):
            v = float(c)
            if ty == 'float':
                import struct
                if struct.unpack('<f', struct.pack('<f', v))[0] != v:
                    return None
            b = fbits(ty, v)
            if ty == 'half':
                import struct
                return b if struct.unpack('<e', struct.pack('<H', b))[0] == v else None
            return b if ty != 'bfloat' or (b << 16) == fbits('float', v) else None
        g = re.fullmatch(r'0x([RH])([0-9A-F]{4})', c)
        return int(g.group(2), 16) if g and g.group(1) == {'bfloat': 'R', 'half': 'H'}.get(ty) else None

    def ex(v, depth=0):
        if v == acc[0]:
            return 's'
        e = defs.get(v)
        if e is None or depth > 8:
            return None
        g = re.fullmatch(r'load (half|bfloat|float), ptr (%\d+), align \d+(?:, !invariant\.load !\d+)?', e)
        if g and third is not None and not third and mm_base(defs, g.group(2)) == '%6':
            third.append(('bias', g.group(1), None))
            return 'r'
        if g and third is not None and not third and mm_ptr6(defs, g.group(2)):   # a layout in %6
            third.append(('bias', g.group(1), g.group(2)))
            return 'r'
        g = re.fullmatch(r'sitofp i64 (%\d+) to (half|bfloat|float)', e)
        if g and third is not None and not third:
            third.append(('coord', g.group(2), g.group(1)))
            return 'r'
        g = re.fullmatch(r'(fptrunc|fpext) (half|bfloat|float) (%\d+) to (half|bfloat|float)', e)
        if g:
            x = ex(g.group(3), depth + 1)
            return None if x is None else (
                f'Model.cast FloatTy.{g.group(2)}.fmt FloatTy.{g.group(4)}.fmt '
                + (x if x == 's' else f'({x})'))
        g = re.fullmatch(r'(fadd|fmul)(?: \w+)* (half|bfloat|float) (\S+), (\S+)', e)
        if g:
            op, ty, p, q = g.groups()
            if scalar is not None and ty == 'float':
                p, q = (f'{scalar:.6e}' if o == '%6' else o for o in (p, q))
            sides = []
            for o in (p, q):
                if o.startswith('%'):
                    sides.append(ex(o, depth + 1))
                else:
                    b = const(o, ty)
                    sides.append(None if b is None else f'(Model.ofNatBits {b} : Model FloatTy.{ty}.fmt)')
            names = [o.startswith('%') for o in (p, q)].count(True)
            if None in sides or not (names == 1 or names == 2 and
                                     [bool(re.search(r'\br\b', x)) for x in sides].count(True) == 1):
                return None
            return f'{sides[0]} {MM_FOPS[op]} {sides[1]}'
        return None
    return ex(st.group(2))


def mm_base(defs, p):
    """The argument a pointer of the IR is into: through `getelementptr` and `extractvalue` of a
    `load` of an argument struct, that argument's name (`%6`), else None."""
    for _ in range(8):
        e = defs.get(p, '')
        g = (re.fullmatch(r'getelementptr inbounds \w+, ptr (%\d+), i64 \S+', e)
             or re.fullmatch(r'extractvalue \{.*\} (%\d+), 0', e)
             or re.fullmatch(r'load \{.*\}, ptr (%\d+), align \d+', e))
        if not g:
            return None
        p = g.group(1)
        if p not in defs:
            return p
    return None


def mm_six(ty):
    """The values `mm_try` passes for a compute_fn's captured i64 argument `%6` (`ty` `i64`: 3)
    or for the i64 fields of its captured struct (field n: n + 2), as `mm_ival` environment
    entries (`%6`, `v6_<n>`); empty for any other type."""
    if ty == 'i64':
        return {'%6': 3}
    if ty and ty.startswith('{'):
        return {f'v6_{n}': n + 2 for n in range(ty.count('i64'))}
    return {}


MM_ICMP = {'eq': lambda a, b: a == b, 'ne': lambda a, b: a != b, 'slt': lambda a, b: a < b,
           'sle': lambda a, b: a <= b, 'sgt': lambda a, b: a > b, 'sge': lambda a, b: a >= b}


def mm_ival(ir, v, env):
    """The integer value of the IR's name `v` at a thread: `env` maps the coordinates `x`, `y`,
    the sizes `ntid.x`, `ntid.y`, the integer arguments `%n`, the captured `%6` and its
    fields `v6_<n>` (`mm_six`), the struct fields `f<arg>_<path>` (`mm_try`'s `fv`) and the cells
    of i32 buffers `buf<arg>_<path>` (a list; `bm_root`'s argument and path); the instructions
    read are casts, integer arithmetic (`add`, `sub`, `mul`, `sdiv`, `srem`, `shl`, `ashr`,
    `lshr`, `and`, `or`, `xor`, `udiv`, `urem`), `icmp`, `select`, `smax`, `smin`, the fields
    `v<arg>_<path>` of a struct argument other than `%6`, loads of those buffers' cells
    and the special registers (`tid` and `ctaid` of `x`, `y`, `z` from the entries `x`, `y`, `z` and
    `ctaid.x`, `ctaid.y`, `ctaid.z`, 0 where absent); None for any other."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    loads = {d: a for d, a in re.findall(r'^\s+(%\d+) = load \{.*\}, ptr (%\d+)', ir, re.M)}

    def wrap(x, n):
        n = int(n)
        if n == 1:
            return x & 1
        x &= (1 << n) - 1
        return x - (1 << n) if x >> (n - 1) else x

    def go(o, depth=0):
        if re.fullmatch(r'-?\d+', o):
            return int(o)
        if o in ('true', 'false'):
            return int(o == 'true')
        if o in env:
            return env[o]
        e = defs.get(o)
        if e is None or depth > 40:
            return None
        g = re.fullmatch(r'(sext|zext|trunc) i(\d+) (\S+) to i(\d+)', e)
        if g:
            x = go(g.group(3), depth + 1)
            if x is None:
                return None
            if g.group(1) == 'zext':
                x &= (1 << int(g.group(2))) - 1
            return wrap(x, g.group(4))
        g = re.fullmatch(r'(add|sub|mul|sdiv|srem|udiv|urem|shl|ashr|lshr|and|or|xor)(?: nsw| nuw| exact)* i(\d+) (\S+), (\S+)', e)
        if g:
            a, b = go(g.group(3), depth + 1), go(g.group(4), depth + 1)
            if a is None or b is None or (g.group(1) in ('sdiv', 'srem', 'udiv', 'urem') and b == 0):
                return None
            q = abs(a) // abs(b) * (1 if (a >= 0) == (b >= 0) else -1) if b else 0
            ua, ub = a & ((1 << int(g.group(2))) - 1), b & ((1 << int(g.group(2))) - 1)
            if g.group(1) in ('shl', 'ashr', 'lshr') and b < 0:   # a negative shift count: unread
                return None
            r = {'udiv': lambda: ua // ub if ub else 0, 'urem': lambda: ua % ub if ub else 0,
                 'add': lambda: a + b, 'sub': lambda: a - b, 'mul': lambda: a * b, 'sdiv': lambda: q,
                 'srem': lambda: a - q * b if b else 0, 'shl': lambda: a << b, 'ashr': lambda: a >> b,
                 'lshr': lambda: (a & ((1 << int(g.group(2))) - 1)) >> b,
                 'and': lambda: a & b, 'or': lambda: a | b, 'xor': lambda: a ^ b}[g.group(1)]()
            return wrap(r, g.group(2))
        g = re.fullmatch(r'icmp (\w+) i\d+ (\S+), (\S+)', e)
        if g and g.group(1) in MM_ICMP:
            a, b = go(g.group(2), depth + 1), go(g.group(3), depth + 1)
            return None if a is None or b is None else int(MM_ICMP[g.group(1)](a, b))
        g = re.fullmatch(r'select i1 (\S+), i\d+ (\S+), i\d+ (\S+)', e)
        if g:
            c = go(g.group(1), depth + 1)
            return None if c is None else go(g.group(2) if c else g.group(3), depth + 1)
        g = re.fullmatch(r'call i(\d+) @llvm\.(smax|smin)\.i\d+\(i\d+ (\S+), i\d+ (\S+)\)', e)
        if g:   # a signed maximum or minimum (`conv_parts`' loop bounds)
            a, b = go(g.group(3), depth + 1), go(g.group(4), depth + 1)
            return None if a is None or b is None else (max if g.group(2) == 'smax' else min)(a, b)
        if e == 'call i32 @llvm.nvvm.read.ptx.sreg.laneid()':   # one block along x (`pr_parts`)
            return env.get('x', 0) % 32
        g = re.fullmatch(r'call i32 @llvm\.nvvm\.read\.ptx\.sreg\.(tid|ctaid|ntid)\.([xyz])\(\)', e)
        if g:
            return {'tid': env.get(g.group(2), 0), 'ctaid': env.get('ctaid.' + g.group(2), 0),
                    'ntid': env.get('ntid.' + g.group(2))}[g.group(1)]
        g = re.fullmatch(r'load i64, ptr (%\d+), align \d+', e)
        if g and (q := mm_gep6(defs, g.group(1))) is not None:   # a field of the captured struct %6
            return env.get(f'g6_{q}')
        g = re.fullmatch(r'load i32, ptr (%\d+), align \d+(?:, !invariant\.load !\d+)?', e)
        h = g and re.fullmatch(r'getelementptr inbounds i32, ptr (%\d+), i64 (\S+)', defs.get(g.group(1), ''))
        r = h and bm_root(defs, h.group(1))
        if r and (c := env.get(f'buf{r[0][1:]}_' + r[1].replace('.', ''))) is not None:
            n = go(h.group(2), depth + 1)   # a cell of an i32 buffer (`bm_witness`'s `buf<arg>_<path>`)
            return None if n is None or not 0 <= n < len(c) else wrap(c[n], 32)
        g = re.fullmatch(r'extractvalue \{.*\} (%\d+), ([\d, ]+)', e)
        h = g and re.fullmatch(r'load \{.*\}, ptr (%\d+), align \d+', defs.get(g.group(1), ''))
        if h and (q := mm_gep6(defs, h.group(1))) is not None:   # a field of a layout in %6
            return env.get(f'g6_{q}.' + g.group(2).replace(' ', '').replace(',', '.'))
        if g and g.group(1) == '%6':   # a field of the captured struct value
            return env.get('v6_' + g.group(2).replace(' ', '').replace(',', ''))
        if g and g.group(1) in loads:
            arg = loads[g.group(1)]
            return env.get(f'f{int(arg[1:])}_' + g.group(2).replace(' ', '').replace(',', ''))
        if g and re.fullmatch(r'%\d+', g.group(1)) and g.group(1) not in defs:   # a struct argument's field
            return env.get(f'v{g.group(1)[1:]}_' + g.group(2).replace(' ', '').replace(',', ''))
        return None
    return go(v)


def mm_gep6(defs, p):
    """The field path (`3`, `0.1`: the indices joined by `.`) of a pointer of the IR that is a
    constant `getelementptr` into the captured `byval` struct `%6`, else None."""
    g = re.fullmatch(r'getelementptr (?:inbounds )?\{.*\}, ptr (%\d+), i32 0((?:, i32 \d+)+)', defs.get(p, ''))
    if not g:
        return None
    q = '.'.join(re.findall(r'i32 (\d+)', g.group(2)))
    b = '' if g.group(1) == '%6' else mm_gep6(defs, g.group(1))
    return None if b is None else f'{b}.{q}' if b else q


def mm_ptr6(defs, p):
    """(field path of the pointer leaf, element type, index name) of a pointer of the IR that is
    `getelementptr inbounds T, ptr P, i64 I` with P the pointer field (`extractvalue .., 0`) of a
    layout loaded from a constant `getelementptr` into the captured struct `%6` (`mm_gep6`), else
    None."""
    h = re.fullmatch(r'getelementptr inbounds (half|bfloat|float), ptr (%\d+), i64 (%\d+)', defs.get(p, ''))
    e = h and re.fullmatch(r'extractvalue \{.*\} (%\d+), 0', defs.get(h.group(2), ''))
    ld = e and re.fullmatch(r'load \{.*\}, ptr (%\d+), align \d+', defs.get(e.group(1), ''))
    q = ld and mm_gep6(defs, ld.group(1))
    return None if q is None else (f'{q}.0', h.group(1), h.group(3))


def mm_leaves(tree, path=''):
    """The leaves of a type tree (`ty_tree`) in order, as (field path, type): `ptr`, `i64` or
    `{}` (the empty list); None for any other leaf."""
    if tree == []:
        return [(path, '{}')]
    if isinstance(tree, list):
        out = []
        for n, f in enumerate(tree):
            sub = mm_leaves(f, f'{path}.{n}' if path else str(n))
            if sub is None:
                return None
            out += sub
        return out
    return [(path, tree)] if tree in ('ptr', 'i64') else None


def mm_cap(ir):
    """An epilogue_fn's destination through a captured `byval` struct `%6` of scalars and layouts
    that is not one layout (a convolution's or KV cache's output and its shape): (the struct's type
    tree, its leaves (`mm_leaves`), the destination's field path, the stored type, the index's
    name), when the IR has one store, at `getelementptr inbounds T, ptr P, i64 I` with P the
    pointer field (`extractvalue .., 0`) of a layout loaded from a constant `getelementptr` into
    `%6`; else None. `mm_try` evaluates I at each thread (`mm_ival`, the struct's i64 fields
    `g6_<path>`)."""
    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    g = m and re.search(r'%5, ptr noundef nonnull readonly byval\((\{.*\})\) %6$', m.group(1))
    if not g or mm_struct(g.group(1)):
        return None
    tree = ty_tree(g.group(1))
    leaves = mm_leaves(tree) if isinstance(tree, list) else None
    sts = re.findall(r'^\s+store (half|bfloat|float) %\d+, ptr (%\d+)', ir, re.M)
    if not leaves or len(re.findall(r'^\s+store ', ir, re.M)) != 1 or len(sts) != 1:
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    d = mm_ptr6(defs, sts[0][1])
    if d is None or (d[0], 'ptr') not in leaves or d[1] != sts[0][0]:
        return None
    return (tree, leaves) + d


def mm_six_struct(ir):
    """The `byval` struct type of a naive matmul kernel's fourth pointer argument `%6`, or None."""
    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    g = m and re.search(r'%5, ptr noundef nonnull readonly byval\((\{.*\})\) %6$', m.group(1))
    return g.group(1) if g else None


def mm_six_layout(ir):
    """The `byval` struct type of a naive matmul kernel's fourth pointer argument `%6` (a
    compute_fn's bias or an epilogue_fn's captured destination) when it is one matmul layout
    (`mm_struct`), else None."""
    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    g = m and re.search(r'%5, ptr noundef nonnull readonly byval\((\{.*\})\) %6$', m.group(1))
    return g.group(1) if g and mm_struct(g.group(1)) else None


def mm_none(kernel, ir):
    """Why a `matmul_kernel_naive` lambda variant is not in the `matmul` family, or None for any
    other kernel. An `epilogue_fn` whose captured struct is not one [M, P] layout (`mm_six_layout`)
    stores through a struct of several buffers or of a convolution's or KV cache's rank-3-to-5
    layout (its index divides the coordinates), or stores more than the fold. A `compute_fn`
    reading a fourth buffer through inline assembly gates by a sigmoid (`ex2.approx`, `fdiv`), not
    a FloatLib term; one whose bias layout is a field of a captured struct (`getelementptr` on
    `%6`) is not read by `mm_try`. Any other tail is not a chain `mm_tail` reads."""
    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    six = re.search(r'%5, ptr noundef nonnull readonly byval\((\{.*\})\) %6$', m.group(1)) if m else None
    if re.match(r'matmul_kernel_naive_epilogue_fn_', kernel):
        stores = len(re.findall(r'^\s+store ', ir, re.M))
        if six and not mm_six_layout(ir) and stores > 1:
            return (f'matmul epilogue_fn: the lambda stores {stores} values through its captured struct '
                    '(a KV cache\'s keys and values, or the fold and its coordinates), not one [M, P] destination')
        if six and not mm_six_layout(ir) and len(re.findall(r'= load (?:half|bfloat|float), ptr', ir)) > 2:
            return ('matmul epilogue_fn: the lambda reads a buffer of its captured struct (a bias or '
                    'residual through getelementptr on %6), not a chain mm_tail reads')
        if six and not mm_six_layout(ir) and not mm_cap(ir):
            n = six.group(1).count('ptr')
            return (f'matmul epilogue_fn: the lambda captures a struct of {n} buffer'
                    f'{"s" if n > 1 else ""} and scalars, not one [M, P] layout: the fold is stored '
                    'through a multi-dimensional (convolution or KV cache) or several captured layouts')
        if len(re.findall(r'^\s+store ', ir, re.M)) != 1:
            return 'matmul epilogue_fn: the lambda stores more than the fold (its coordinates too)'
        return 'matmul epilogue_fn: the lambda is not a chain of casts and of adds or products by a constant'
    if not re.match(r'matmul_kernel_naive_compute_fn_', kernel):
        return None
    if re.search(r'call float asm "ex2\.approx', ir):
        return ('matmul compute_fn: the lambda gates by a sigmoid of a fourth buffer\'s element '
                '(inline asm ex2.approx.ftz.f32 and fdiv), not a FloatLib term')
    if six and not mm_six_layout(ir):
        return ('matmul compute_fn: the lambda reads a bias whose layout is a field of a captured '
                'struct (getelementptr on %6), which mm_try does not follow')
    return 'matmul compute_fn: the lambda is not a chain of casts and of adds or products by a constant'


MM_BUDGET = 8192   # the bytes of a matmul check's buffers, at most, where some M, P has it


def mm_witness(kernel, ir, a):
    """The launch, arguments, buffers and spec of a naive matmul kernel's check (`mm_try`) at the
    first of M x P = 2 x 2, 2 x 1, 1 x 2, 1 x 1 threads (K = 4) whose buffers take at most
    `MM_BUDGET` bytes (static row strides such as 4096 make a row that long; the block of threads'
    `byval` copies are at generic address 32768, which the buffers must stay below), else at the
    smallest; None when the IR has not the shape."""
    best = None
    for M, P in ((2, 2), (2, 1), (1, 2), (1, 1)):
        t = mm_try(kernel, ir, a, M, P)
        if t and t[0] <= MM_BUDGET:
            return t[1]
        if t and (best is None or t[0] < best[0]):
            best = t
    return best[1] if best else None


def mm_try(kernel, ir, a, M, P):
    """(buffer bytes, (launch, arguments, buffers, spec)) of a naive matmul kernel's check at M x P
    threads (`MM_DIMS`'s K, `MM_A`, `MM_B`), or None when its IR has not the shape at them: three
    `byval` layout structs (C, A, B) and the i32 scalars M, P, K in that order (the guards x >= M,
    y >= P, the loop k < max K 0), A read at x * lda + k, B at k * ldb + y (or y * ldb + k: `tb`),
    C stored at x * ldc + y, each stride at least its row's width, one float accumulator, the
    factors widened (`fpext`) to it and the sum narrowed (`fptrunc`) back. An epilogue_fn storing
    through a layout inside its captured struct (`mm_cap`: a convolution's output of rank 3 to 5,
    the coordinates divided by the struct's scalars) is checked where the struct's i64 fields are
    1 but for at most one 0 and one P + 1, the first such choice at which the stored index
    (`mm_ival`) is x * ldc + y at every thread."""
    _, K, _ = MM_DIMS
    m = re.search(r'^define [^(]*\((.*)\) #\d+ \{', ir, re.M)
    sts = re.findall(r'byval\((\{.*?\} \} \})\)', m.group(1)) if m else []
    flags = [mm_struct(s) for s in sts]
    ex6 = re.search(r', i32 noundef %3, i32 noundef %4, i32 noundef %5'
                    r'(?:, (\{ (?:i64, )+\{\} \}|float|i64|ptr noundef nonnull readonly byval\(\{.*\} \} \}\)) noundef %6'
                    r'|, ptr noundef nonnull readonly byval\(\{.*\} \} \}\) %6)?$', m.group(1)) if m else None
    third = []
    epi = 'epilogue_fn' in kernel   # the destination is the captured fourth layout, C is unread
    cap = mm_cap(ir) if epi and len(flags) == 4 and flags[3] is None else None
    if cap:            # the destination a layout inside the captured struct (`mm_cap`)
        flags = flags[:3]
    if not ex6 or len(flags) != 3 + (ex6.group(0).endswith(') %6') and not cap) or None in flags:
        return None
    body = ir[m.end():]
    read6 = bool(ex6.group(1) and ex6.group(1) != 'float' and re.search(r'%6\b', body))
    if len(flags) == 4 and not re.search(r'load \{.*\}, ptr %6\b', body):
        return None     # a fourth layout, unread
    gep, ok = mm_forms(ir)
    if gep is None or not all(ok.values()):
        return None
    tb = 'True' in re.search(r'_(True|False)_\d+_[0-9a-f]+$', kernel).group(1)
    runtime = {0: P + 1, 1: K + 1, 2: (K if tb else P) + 1, 3: P + 1}   # ldc, lda, ldb, the bias's
    shape = {0: (M, P), 1: (M, K), 2: (P, K) if tb else (K, P), 3: (M, P)}
    fv = {}
    for j, fl in enumerate(flags):
        for path, v, f in zip(('100', '101', '110', '111'), shape[j] + (runtime[j], 1), fl):
            fv[f'f{6 if j == 3 else j}_{path}'] = v

    def ev(p):          # the field and scalar values substituted: a polynomial over x, y, k
        r = {}
        for mono, c in p.items():
            rest = []
            for s in mono:
                if s in fv:
                    c *= fv[s]
                elif s in ('x', 'y', 'k'):
                    rest.append(s)
                else:
                    return None
            r[tuple(rest)] = r.get(tuple(rest), 0) + c
        return {mm: c for mm, c in r.items() if c}
    forms = {}
    for b, ty, p in gep:
        e = ev(p)
        if e is None or forms.setdefault(b, (ty, e)) != (ty, e):
            return None
    g6 = {}
    if cap:            # the index at each thread, the struct's i64 fields 1 but at most one 0 (an
        if 6 in forms:  # offset) and one P + 1 (the row stride), the first pair giving x * ldc + y
            return None
        i64s = [q for q, t in cap[1] if t == 'i64']
        env = dict(fv, **{'%3': M, '%4': P, '%5': K, 'ntid.x': M, 'ntid.y': P})
        for zero, one in [(z, o) for z in [None] + i64s for o in [None] + i64s if z is None or z != o]:
            g6 = {f'g6_{q}': P + 1 if q == one else 0 if q == zero else 1 for q in i64s}
            idx = [[mm_ival(ir, cap[4], dict(env, **g6, x=i, y=j)) for j in range(P)] for i in range(M)]
            ldc = idx[1][0] - idx[0][0] if M > 1 and None not in idx[1] + idx[0] else P + 1
            if ldc >= P and all(idx[i][j] == i * ldc + j for j in range(P) for i in range(M)):
                break
        else:
            return None
        forms[6] = (cap[3], {('x',): ldc, ('y',): 1})
    if set(forms) != ({1, 2, 6} if epi else {0, 1, 2} | ({6} if len(flags) == 4 else set())):
        return None
    (tc, fc), (ta, fa), (tbt, fb) = forms[6 if epi else 0], forms[1], forms[2]
    if ta != tbt or ta not in FLOATS or tc not in FLOATS:
        return None
    ldc, lda = fc.get(('x',), 0), fa.get(('x',), 0)
    if fc != {('x',): ldc, ('y',): 1} or fa != {('x',): lda, ('k',): 1} or ldc < P or lda < K:
        return None
    ldb = fb.get(('y',) if tb else ('k',), 0)
    if fb != ({('y',): ldb, ('k',): 1} if tb else {('k',): ldb, ('y',): 1}) or ldb < (K if tb else P):
        return None
    acc = re.findall(r'= phi (\w+) \[ 0\.0', ir)
    if acc != ['float'] or store_type(ir) != tc or load_type(ir) != ta:
        return None
    if ta != 'float' and not re.search(rf'= fpext {ta} %\d+ to float\b', ir):
        return None
    hb = mm_tail(ir, MM_SCALAR if ex6.group(1) == 'float' else None)
    if hb is None:
        hb = mm_tail(ir, None, third)
    if hb is None or bool(third and third[0][0] == 'bias') != (
            6 in forms and not epi or bool(cap and third and third[0][0] == 'bias' and third[0][2])):
        return None     # a bias: the fourth layout's (compute_fn) or one in the captured struct's
    if not cap and third and third[0][0] == 'bias' and third[0][2]:
        return None
    if read6 and not (third and third[0][0] == 'coord'):
        return None     # the compute_fn's captured scalars, read but not as a coordinate factor
    ldr = None
    if 6 in forms and not epi:     # the bias or residual: read at x * ldr + y, its type the tail's operand's
        tr_, fr = forms[6]
        ldr = fr.get(('x',), 0)
        if tr_ != third[0][1] or fr != ({('x',): ldr, ('y',): 1} if ldr else {('y',): 1}):
            return None
    rblk = 4
    if cap and third and third[0][0] == 'bias':   # read at x * ldr + y (ldr 0: one row), its block
        defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
        rq, rt6, rix = mm_ptr6(defs, third[0][2])
        ptrs = [q for q, t in cap[1] if t == 'ptr']
        if rq not in ptrs or rq == cap[2] or rt6 != third[0][1]:
            return None
        rblk = 4 + ptrs.index(rq)
        env = dict(fv, **{'%3': M, '%4': P, '%5': K, 'ntid.x': M, 'ntid.y': P}, **g6)
        idx = [[mm_ival(ir, rix, dict(env, x=i, y=j)) for j in range(P)] for i in range(M)]
        ldr = 0 if all(idx[i][j] == j for j in range(P) for i in range(M)) else (
            idx[1][0] - idx[0][0] if M > 1 and None not in idx[0] + idx[1] else None)
        if ldr is None or ldr and (ldr < P or any(idx[i][j] != i * ldr + j for j in range(P) for i in range(M))):
            return None
    fac = None
    if third and third[0][0] == 'coord':   # the factor's values at each thread (x, y)
        env = dict(fv, **{'%3': M, '%4': P, '%5': K, 'ntid.x': M, 'ntid.y': P}, **mm_six(ex6.group(1)), **g6)
        fac = [[mm_ival(ir, third[0][2], dict(env, x=i, y=j)) for j in range(P)] for i in range(M)]
        if any(v is None or abs(v) > 256 for row in fac for v in row):
            return None
    w, wc = WIDTH[ta], WIDTH[tc]

    def cells(n, ld, at, ty):   # the strided cells, zeros between rows
        rows = [', '.join(str(fbits(ty, float(at(r, c)))) for c in range(n[1])) for r in range(n[0])]
        out = []
        for r, row in enumerate(rows):
            out.append(f'[{row}]')
            if r + 1 < len(rows) and ld > n[1]:
                out.append(f'List.replicate {ld - n[1]} 0')
        return ' ++ '.join(out)
    rty = third[0][1] if third else None
    bufs = [f'({wc}, List.replicate {(M - 1) * ldc + P} 0)',
            f'({w}, {cells((M, K), lda, lambda i, k: MM_A[i][k], ta)})',
            f'({w}, ' + (cells((P, K), ldb, lambda j, k: MM_B[k][j], ta) if tb
                         else cells((K, P), ldb, lambda k, j: MM_B[k][j], ta)) + ')']
    ptrs = [q for q, t in cap[1] if t == 'ptr'] if cap else []
    if epi:            # the destination; C (block 1) unread, at the runtime stride P + 1; the
        bufs[0] = f'({wc}, List.replicate {M * (P + 1)} 0)'   # struct's other buffers one cell
        bufs += [f'({wc}, List.replicate {(M - 1) * ldc + P} 0)' if q == cap[2] else
                 f'({WIDTH[rty]}, ' + cells((M if ldr else 1, P), ldr, lambda i, j: MM_R[i][j], rty) + ')'
                 if 4 + n == rblk and third and third[0][0] == 'bias' else f'({wc}, [0])'
                 for n, q in enumerate(ptrs)] if cap else [f'({wc}, List.replicate {(M - 1) * ldc + P} 0)']
    elif 6 in forms:   # the bias: 1, 2 / 3, 5 at stride ldr (one row 1, 2 at stride 0)
        bufs.append(f'({WIDTH[rty]}, ' + cells((M if ldr else 1, P), ldr, lambda i, j: MM_R[i][j], rty) + ')')
    args = []
    for j, fl in enumerate(flags):
        fs = [f'Witness.int 64 {v}' if f else '.agg []'
              for v, f in zip(shape[j] + (runtime[j], 1), fl)]
        args.append(f'.agg [Witness.ptr {j + 1}, .agg [.agg [{fs[0]}, {fs[1]}], .agg [{fs[2]}, {fs[3]}]]]')
    bias = args.pop() if len(flags) == 4 else None
    args += [f'Witness.int 32 {M}', f'Witness.int 32 {P}', f'Witness.int 32 {K}']
    if bias:
        args.append(bias)
    if cap:            # the captured struct: its i64 fields `g6`, its buffers blocks 4, 5, ...
        blk = {q: 4 + n for n, q in enumerate(ptrs)}

        def agg(t, path=''):
            if isinstance(t, list):
                return '.agg [' + ', '.join(agg(f, f'{path}.{n}' if path else str(n)) for n, f in enumerate(t)) + ']'
            return f'Witness.ptr {blk[path]}' if t == 'ptr' else f'Witness.int 64 {g6[f"g6_{path}"]}'
        args.append(agg(cap[0]))
    if ex6.group(1) == 'float':
        args.append(f'Witness.int 32 {fbits("float", MM_SCALAR)}')   # the sweep theorem's form of a float
    elif ex6.group(1) == 'i64':
        args.append(f'Witness.int 64 {mm_six("i64")["%6"]}')
    elif ex6.group(1):
        six = mm_six(ex6.group(1)) if read6 else {}
        args.append('.agg [' + ''.join(f'Witness.int 64 {six.get(f"v6_{n}", 0)}, '
                                       for n in range(ex6.group(1).count('i64'))) + '.agg []]')
    _, dec, _ = val_codec(ta)
    t, tt = val_codec(ta)[0], val_codec(tc)[0]
    u = '' if ta == 'float' else f'Model.cast FloatTy.{ta}.fmt FloatTy.float.fmt '
    step = (f'(Spec.liftDot (Val.float? .float) {dec} (Val.ofFloat .float) '
            f'(fun s p q => s + {u}p * {u}q))')
    fin = ('some' if hb == 's' else
           f'(Spec.lift (Val.float? .float) (Val.ofFloat .{tc}) (fun s => {hb}))')
    dst = (4 + ptrs.index(cap[2]) if cap else 4) if epi else 1
    spec = (f'Spec.gemm {a}.prog.layout {t} {tt} 2 3 {dst} {w} {wc} {M} {K} {P} {lda} {ldb} {ldc} '
            f'{"true" if tb else "false"} {step} {fin} (Val.ofFloat .float 0) MEM0')
    if third:          # the final map at each coordinate: a third tensor's entry `r` (Spec.gemmAt)
        g = f'(fun s r => {hb})'
        if fac is None:
            _, rdec, _ = val_codec(rty)
            fin = (f'(fun i j => Spec.zipCell {a}.prog.layout {val_codec(rty)[0]} {rblk} {WIDTH[rty]} {ldr} MEM0 '
                   f'(Val.float? .float) {rdec} (Val.ofFloat .{tc}) {g} i j)')
        else:
            tab = '[' + ', '.join('[' + ', '.join(str(fbits(rty, float(v))) for v in row) + ']' for row in fac) + ']'
            F = f'(fun i j => (Model.ofNatBits (({tab} : List (List Nat)).getD i [] |>.getD j 0) : Model FloatTy.{rty}.fmt))'
            fin = f'(fun i j => Spec.lift (Val.float? .float) (Val.ofFloat .{tc}) (fun s => {g} s ({F} i j)))'
        spec = (f'Spec.gemmAt {a}.prog.layout {t} {tt} 2 3 {dst} {w} {wc} {M} {K} {P} {lda} {ldb} {ldc} '
                f'{"true" if tb else "false"} {step} {fin} (Val.ofFloat .float 0) MEM0')
        MM_THIRD[spec] = (third[0][0], rty, ldr, g, F if fac else None, rblk)
    size = (((M - 1) * ldc + P) * wc + ((M - 1) * lda + K) * w
            + (((P - 1) * ldb + K) if tb else ((K - 1) * ldb + P)) * w)
    return size, (f'(launch2 1 1 {M} {P})', args, bufs, spec)


BM = {}         # spec text -> the batched check's shape (`bm_witness`), read by `torch`
BM_Z = 2        # a batched check's batches (the grid's z side)
BM_BYTES = 30000   # a batched check's buffer bytes, at most (the block of threads' `byval` copies
                   # are at generic address 32768)
BM_K = 64       # a batched check's inner length, at most: at the IR's literal K = 512 a check of
                # 2K + 16 steps a thread passes 24 GB (8528fac3: OOM killer after 19 min)


def bm_parts(defs, p):
    """(root, element type, index names) of a pointer of the IR that is a chain of
    `getelementptr inbounds T, ptr Q, i64 I` (one T), the root the first Q that is not one; None
    for no such chain."""
    names, ty = [], None
    while (h := re.fullmatch(r'getelementptr inbounds (\w+), ptr (%\d+), i64 (\S+)', defs.get(p, ''))):
        if ty not in (None, h.group(1)):
            return None
        ty, p = h.group(1), h.group(2)
        names.append(h.group(3))
    return (p, ty, names) if names else None


def bm_root(defs, r):
    """The argument of a root pointer (`bm_parts`): (`%n`, '') for a pointer parameter, (`%n`,
    path) for the pointer field `extractvalue {..} L, path` of `L = load {..}, ptr %n` (a `byval`
    layout, the path's indices joined by `.`), else None."""
    if re.fullmatch(r'%\d+', r) and r not in defs:
        return r, ''
    g = re.fullmatch(r'extractvalue \{.*\} (%\d+), ([\d, ]+)', defs.get(r, ''))
    h = g and re.fullmatch(r'load \{.*\}, ptr (%\d+), align \d+', defs.get(g.group(1), ''))
    return (h.group(1), g.group(2).replace(' ', '').replace(',', '.')) if h else None


def bm_factor(defs, v):
    """(element type, pointer) of a product's factor: a `load` of `half`, `bfloat` or `float`,
    the `fpext` of one to `float`; None for any other."""
    e = defs.get(v, '')
    h = re.fullmatch(r'fpext (half|bfloat) (%\d+) to float', e)
    if h:
        e = defs.get(h.group(2), '')
    h = re.fullmatch(r'load (half|bfloat|float), ptr (%\d+), align \d+(?:, !invariant\.load !\d+)?', e)
    return (h.group(1), h.group(2)) if h else None


def bm_none(kernel, ir):
    """Why a batched matmul kernel (`mha_bmm0`, `mha_bmm1`, `naive_grouped_matmul_kernel`) has
    no `bm_witness`, or None (any other kernel)."""
    if not re.match(r'(?:mha_bmm[01]|naive_grouped_matmul_kernel)_', kernel):
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    if re.search(r'= phi <\d+ x float>|= fadd(?: \w+)* <\d+ x float>', ir):
        return ('bmm: the inner product runs vector accumulators, a tree over their lanes and a '
                'scalar remainder, not the fold in index order Spec.bmmAt states')
    sts = re.findall(r'^\s+store (?:half|bfloat|float) (%\d+), ptr', ir, re.M)
    if len(sts) > 1 and len(set(sts)) == 1:
        return (f'bmm: the IR stores the sum at {len(sts)} pointers (one destination per store); '
                'Spec.bmmAt states one destination')
    if len(sts) == 1 and re.search(r'= sitofp ', ir) and re.fullmatch(r'fadd(?: \w+)* float .*', defs.get(sts[0], '')):
        return ('bmm: the stored value adds a float of the thread\'s index arithmetic (sitofp) to the '
                'sum; the final map bm_witness writes is a narrowing only')
    ks = [int(k) for k in re.findall(r'= icmp slt i64 %\d+, (\d+)$', ir, re.M)]
    if ks and max(ks) > BM_K:
        return (f'bmm: the inner loop\'s bound is the IR\'s literal K = {max(ks)}, over the {BM_K} a '
                'check runs in one scope (2K + 16 steps a thread)')
    return 'bmm: the IR has not the batched shape bm_witness reads'


def bm_agg(tree, blk, val):
    """A parameter's argument text from its type tree (`ty_tree`), its pointer leaves' blocks
    `blk` (by field path): `Witness.ptr` at a `ptr`, `Witness.int` of `val(path)` at an integer,
    `.agg` of the fields at a struct and of `n` copies at an array `[n x T]`."""
    def go(t, path):
        if isinstance(t, list):
            return '.agg [' + ', '.join(go(f, f'{path}.{n}' if path else str(n)) for n, f in enumerate(t)) + ']'
        g = re.fullmatch(r'\[(\d+) x (\w+)\]', t)
        if g:
            return '.agg [' + ', '.join([go(g.group(2), path)] * int(g.group(1))) + ']'
        return f'Witness.ptr {blk[path]}' if t == 'ptr' else f'Witness.int {t[1:]} {val(path)}'
    return go(tree, '')


def bm_cells(n, vals):
    """`n` cells as list text: `vals` (cell -> word) and zeros, each run of more than 8 zeros
    `List.replicate`."""
    out, cur, c = [], [], 0
    while c < n:
        r = next((d for d in range(c, n) if vals.get(d, 0)), n) - c
        if r > 8:
            out += ['[' + ', '.join(cur) + ']'] if cur else []
            out.append(f'List.replicate {r} 0')
            cur, c = [], c + r
        else:
            cur += ['0'] * r + ([str(vals[c + r])] if c + r < n else [])
            c += r + 1
    return ' ++ '.join(out + (['[' + ', '.join(cur) + ']'] if cur or not out else []))


def words(xs):
    """A list of words as list text, each run of more than 8 zeros `List.replicate` (`bm_cells`;
    a literal of thousands of entries, a row stride of 3072, passes Lean's recursion depth)."""
    return bm_cells(len(xs), {i: int(x) for i, x in enumerate(xs) if int(x)})


def bm_witness(kernel, ir, a):
    """The launch, arguments, buffers and spec of a batched matmul kernel's check (`mha_bmm1`,
    `naive_grouped_matmul_kernel`), all read from its signature and IR, or None when the IR has
    not the shape: one store, of a sum over a loop (one `phi i64` from 0, one `float`
    accumulator from 0 adding the `fmul` of two loaded factors, each `fpext`'d to `float` or a
    `float`, of one element type or two), stored as it is, through a `phi` with 0 (an absent group's
    branch) or narrowed by `fptrunc`; each factor and the destination a chain of `getelementptr`s
    from a pointer parameter or a `byval` layout's pointer (blocks 1, 2, .. in parameter order).
    At `BM_Z` batches (the grid's z side) of one block of P x M threads (P = 2, M = 2, else 1):
    the i32 scalars compared (`icmp sge`) with the x and y coordinates are P and M, the loop's
    bound (`smax`) K (4, else 2; a constant bound is K, at most `BM_K`), the others 1, the layouts' i64 fields
    2; an i32 buffer read by a load (a group's first rows, an expert's index) holds 0, M, 2M, ..
    or zeros; the first M, K and choice at which no thread takes the entry's skip branch and the
    buffers fit `BM_BYTES` (at M = 1 the row strides are unread, taken K and P; at K = 1 `tb` is
    whether B's column stride is not 1). Each operand's index (`mm_ival` at every batch, row,
    column and k) must be its batch's offset plus i * lda + k (A), k * ldb + j or j * ldb + k (B,
    `tb`) and i * ldc + j (C), each stride at least its row's width, the destination's cells
    apart across batches. The spec: `Spec.bmmAt` at those offsets (in bytes), the factors' cells
    `MM_A` and `MM_B` repeated (entry 1 of each row of 4 one more at batch 1), the step
    `s + u p * u q` and the narrowing; at two factor types (B not read transposed)
    `Spec.bmm2At`, each factor at its own type and width, and the step `s + u p * v q`."""
    ps = gv_params(ir)
    m = re.search(r'^define dso_local ptx_kernel void @[\w.]+\((.*)\) #\d+ \{$', ir, re.M)
    if ps is None or not m:
        return None
    body = ir[m.end():]
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    sts = re.findall(r'^\s+store (half|bfloat|float) (%\d+), ptr (%\d+)', ir, re.M)
    kph = re.findall(r'^\s+(%\d+) = phi i64 \[ 0, ', ir, re.M)
    acc = [(s, n) for s, n in re.findall(r'^\s+(%\d+) = phi float \[ 0\.000000e\+00, %\d+ \], '
                                         r'\[ (%\d+), %\d+ \]', ir, re.M)
           if re.fullmatch(rf'fadd(?: \w+)* float {s}, %\d+', defs.get(n, ''))]
    if len(sts) != 1 or len(re.findall(r'^\s+store ', ir, re.M)) != 1 or len(kph) != 1 or len(acc) != 1:
        return None
    g = re.fullmatch(r'fadd(?: \w+)* float %\d+, (%\d+)', defs[acc[0][1]])
    g = re.fullmatch(r'fmul(?: \w+)* float (%\d+), (%\d+)', defs.get(g.group(1), ''))
    fa, fb = (bm_factor(defs, g.group(1)), bm_factor(defs, g.group(2))) if g else (None, None)
    if not fa or not fb:
        return None
    ta, tB, tc, v = fa[0], fb[0], sts[0][0], sts[0][1]
    h = re.fullmatch(r'fptrunc float (%\d+) to (half|bfloat)', defs.get(v, ''))
    v = h.group(1) if h else v
    h2 = re.fullmatch(r'phi float \[ 0\.000000e\+00, %\d+ \], \[ (%\d+), %\d+ \]', defs.get(v, ''))
    v = h2.group(1) if h2 and h2.group(1) == acc[0][0] else v
    if v != acc[0][0] or bool(h) != (tc != 'float') or any((e != 'float') != bool(
            re.search(rf'= fpext {e} ', ir)) for e in {ta, tB}):
        return None
    chains = [bm_parts(defs, p) for p in (fa[1], fb[1], sts[0][2])]
    roots = [bm_root(defs, c[0]) if c else None for c in chains]
    if None in roots or len(set(roots)) != 3:
        return None
    blk, n, i64s = {}, 1, []
    for j, (kind, tree) in enumerate(ps):
        if kind == 'ptr':
            blk[(f'%{j}', '')], n = n, n + 1
        elif kind == 'byval':
            lv = mm_leaves(tree)
            if lv is None:
                return None
            for q, t in lv:
                if t == 'ptr':
                    blk[(f'%{j}', q)], n = n, n + 1
                elif t == 'i64':
                    i64s.append(f'f{j}_' + q.replace('.', ''))
        elif kind == 'val' and re.search(rf'%{j}\b', body):
            return None      # a struct value, read
    i32r = []
    for p in re.findall(r'= load i32, ptr (%\d+), align', body):
        c = bm_parts(defs, p)
        r = c and c[1] == 'i32' and bm_root(defs, c[0])
        if not r or r not in blk:
            return None
        i32r += [r] if r not in i32r else []
    if any(r not in blk for r in roots):
        return None
    bound = re.findall(rf'icmp slt i64 {kph[0]}, (\S+)', body)
    if len(bound) != 1:
        return None
    kp = None
    if not re.fullmatch(r'\d+', bound[0]):
        g = re.fullmatch(r'call i64 @llvm\.smax\.i64\(i64 (%\d+), i64 0\)', defs.get(bound[0], ''))
        g = g and re.fullmatch(r'sext i32 (%\d+) to i64', defs.get(g.group(1), ''))
        if not g:
            return None
        kp = g.group(1)
    elif int(bound[0]) > BM_K:
        return None
    M, P, Z = 2, 2, BM_Z
    base = {'ntid.x': P, 'ntid.y': M, 'ntid.z': 1}
    xp = yp = None
    for u, w in re.findall(r'= icmp sge i64 (%\d+), (%\d+)$', body, re.M):
        g = re.fullmatch(r'sext i32 (%\d+) to i64', defs.get(w, ''))
        if g and mm_ival(ir, u, dict(base, x=1)) == 1 and mm_ival(ir, u, dict(base, y=1)) == 0:
            xp = g.group(1)
        elif g and mm_ival(ir, u, dict(base, y=1)) == 1 and mm_ival(ir, u, dict(base, x=1)) == 0:
            yp = g.group(1)
    entry = re.search(r'^\s+br i1 (%\d+), label', body, re.M)
    i32s = [f'%{j}' for j, (kind, _) in enumerate(ps) if kind == 'i32']
    wid = {r: WIDTH[c[1]] for r, c in zip(roots, chains)}
    found = None
    for M, K in [(m, k) for m in (2, 1) for k in ([4, 2] if kp else [int(bound[0])])]:
        base = {'ntid.x': P, 'ntid.y': M, 'ntid.z': 1}
        sv = {p: K if p == kp else P if p == xp else M if p == yp else 1 for p in i32s}
        for pick in itertools.product([list(range(0, M * (Z + 1), M)), [0] * (Z + 1)], repeat=len(i32r)):
            env = dict(base, **sv, **{f: 2 for f in i64s},
                       **{f'buf{r[0][1:]}_{r[1].replace(".", "")}': c for r, c in zip(i32r, pick)})
            if entry and any(mm_ival(ir, entry.group(1), dict(env, x=j, y=i, **{'ctaid.z': z})) != 0
                             for z in range(Z) for i in range(M) for j in range(P)):
                continue
            ix = [[[[[None if None in (vs := [mm_ival(ir, x, dict(env, x=j, y=i, **{'ctaid.z': z, kph[0]: k}))
                                              for x in c[2]]) else sum(vs)
                      for k in range(K)] for j in range(P)] for i in range(M)] for z in range(Z)]
                  for c in chains]
            if any(x is None for t in ix for zz in t for r in zz for c in r for x in c):
                continue
            A, B, C = ix
            off = [[t[z][0][0][0] for z in range(Z)] for t in ix]
            lda = A[0][1][0][0] - off[0][0] if M > 1 else K     # one row: its stride unread
            ldc = C[0][1][0][0] - off[2][0] if M > 1 else P
            sj, sk = B[0][0][1][0] - off[1][0], B[0][0][0][1] - off[1][0] if K > 1 else None
            tb = sk == 1 if K > 1 else sj != 1                     # one k: B's column stride says
            ldb = sj if tb else sk if K > 1 else P
            cs = [{off[2][z] + i * ldc + j for i in range(M) for j in range(P)} for z in range(Z)]
            if (min(sum(off, [])) < 0 or lda < K or ldc < P or ldb < (K if tb else P) or
                    sum(map(len, cs)) != len(set().union(*cs)) or
                    not all(A[z][i][j][k] == off[0][z] + i * lda + k and
                            C[z][i][j][k] == off[2][z] + i * ldc + j and
                            B[z][i][j][k] == off[1][z] + (j * ldb + k if tb else k * ldb + j)
                            for z in range(Z) for i in range(M) for j in range(P) for k in range(K))):
                continue
            size = [max(off[0]) + (M - 1) * lda + K,
                    max(off[1]) + ((P - 1) * ldb + K if tb else (K - 1) * ldb + P),
                    max(off[2]) + (M - 1) * ldc + P]
            if sum(s * wid[r] for s, r in zip(size, roots)) + 4 * (Z + 1) * len(i32r) <= BM_BYTES:
                found = (M, K, sv, dict(zip(i32r, pick)), off, lda, ldb, ldc, tb, size)
                break
        if found:
            break
    if not found or (tb and ta != tB):
        return None
    M, K, sv, pick, off, lda, ldb, ldc, tb, size = found
    va = {off[0][z] + i * lda + k: fbits(ta, float(MM_A[i % 2][k % 4] + (z if k % 4 == 1 else 0)))
          for z in range(Z) for i in range(M) for k in range(K)}
    vb = {off[1][z] + (j * ldb + k if tb else k * ldb + j): fbits(tB, float(MM_B[k % 4][j % 2] + (z if k % 4 == 1 else 0)))
          for z in range(Z) for k in range(K) for j in range(P)}
    ba, bb, bc = (blk[r] for r in roots)
    bk = {ba: (WIDTH[ta], bm_cells(size[0], va)), bb: (WIDTH[tB], bm_cells(size[1], vb)),
          bc: (WIDTH[tc], f'List.replicate {size[2]} 0')}
    bk.update({blk[r]: (4, '[' + ', '.join(map(str, c)) + ']') for r, c in pick.items()})
    bufs = [f'({bk[b][0]}, {bk[b][1]})' if b in bk else '(4, [0])' for b in range(1, n)]
    args = []
    for j, (kind, tree) in enumerate(ps):
        if kind == 'ptr':
            args.append(f'Witness.ptr {blk[(f"%{j}", "")]}')
        elif kind in ('byval', 'val'):
            args.append(bm_agg(tree, {q: b for (p, q), b in blk.items() if p == f'%{j}'},
                               lambda q: 2 if kind == 'byval' else 1))
        else:
            args.append(f'Witness.int {kind[1:]} {sv.get(f"%{j}", 1)}')
    w, wb, wc = WIDTH[ta], WIDTH[tB], WIDTH[tc]
    tab = '[' + ', '.join('[' + ', '.join(str(
        off[0][z] * w if b == ba else off[1][z] * wb if b == bb else off[2][z] * wc if b == bc else 0)
        for b in range(n)) + ']' for z in range(Z)) + ']'
    offT = f'(fun z n => (({tab} : List (List Nat)).getD z []).getD n 0)'
    _, dec, _ = val_codec(ta)
    t, tt = val_codec(ta)[0], val_codec(tc)[0]
    u = '' if ta == 'float' else f'Model.cast FloatTy.{ta}.fmt FloatTy.float.fmt '
    v = '' if tB == 'float' else f'Model.cast FloatTy.{tB}.fmt FloatTy.float.fmt '
    hb = None if tc == 'float' else f'Model.cast FloatTy.float.fmt FloatTy.{tc}.fmt s'
    fin = 'some' if hb is None else f'(Spec.lift (Val.float? .float) (Val.ofFloat .{tc}) (fun s => {hb}))'
    if ta == tB:
        step = (f'(Spec.liftDot (Val.float? .float) {dec} (Val.ofFloat .float) '
                f'(fun s p q => s + {u}p * {u}q))')
        spec = (f'Spec.bmmAt {a}.prog.layout {t} {tt} {ba} {bb} {bc} {w} {wc} {M} {K} {P} {lda} {ldb} {ldc} '
                f'{"true" if tb else "false"} {step} (fun _ _ _ => {fin}) (Val.ofFloat .float 0) {Z} '
                f'{offT} MEM0')
    else:     # two factor types: Spec.bmm2At, each factor at its own type and width
        step = (f'(Spec.liftDot2 (Val.float? .float) {dec} {val_codec(tB)[1]} (Val.ofFloat .float) '
                f'(fun s p q => s + {u or "id "}p * {v}q))')
        spec = (f'Spec.bmm2At {a}.prog.layout {t} {val_codec(tB)[0]} {tt} {ba} {bb} {bc} {w} {wb} {wc} '
                f'{M} {K} {P} {lda} {ldb} {ldc} false {step} (fun _ _ _ => {fin}) '
                f'(Val.ofFloat .float 0) {Z} {offT} MEM0')
    BM[spec] = dict(Z=Z, M=M, K=K, P=P, ta=ta, tB=tB, tb=tb, ba=ba, bb=bb, bc=bc, w=w, wb=wb, wc=wc,
                    lda=lda, ldb=ldb, ldc=ldc, off=offT, u=u, v=v, h=hb)
    L = f'({{ grid := fun | .z => {Z} | _ => 1, block := fun | .x => {P} | .y => {M} | .z => 1 }} : Launch)'
    return L, args, bufs, spec


def bm_torch(spec, el, a, mem):
    """The TorchLean relation of a `bm_witness` spec (`BM`), its proof from the spec's
    `Kernel.Sound`, the op, the input statement and its proof, as `torch` returns them: for every
    `X : Tensor α [Z, M, K]` and `Y : Tensor α [Z, K, P]` (`[Z, P, K]` at `tb`) whose slices the
    views `Spec.shift m₀ (off z)` hold, the destination's view at every batch holds slice `z` of
    `Tensor.map h (Tensor.matmulCommonBatch (batch := [Z]) (Tensor.map u X) (Tensor.map u Y))`
    (`Spec.holds_bmm`; at `tb` the product of the slices with TorchLean's transpose of `Y`'s,
    `Spec.holds_bmmT`; at two factor types `Y : Tensor δ [Z, K, P]` and `Tensor.map v Y`,
    `Spec.holds_bmm2`); the input: at every batch the views hold some slices (`Spec.mat_exists`,
    the cells decided by the kernel)."""
    s = BM[spec]
    ety, st, senc, _ = element(s['ta'])
    etyB, stB, sencB, _ = element(s['tB'])
    _, t, enc, _ = el
    Z, M, K, P = s['Z'], s['M'], s['K'], s['P']
    sh = f'(Spec.shift {mem}.blocks\n        ({s["off"]} z))'
    shb = f'(Spec.shift bs\n        ({s["off"]} z))'
    hold = f'Spec.Mat {a}.prog.layout {st} {senc}'
    holdB = f'Spec.Mat {a}.prog.layout {stB} {sencB}'
    uf = f'(fun a => {s["u"]}a)' if s['u'] else 'id'
    vf = f'(fun a => {s["v"]}a)' if s['v'] else 'id'
    hf = f'(fun s => {s["h"]})' if s['h'] else 'id'
    yt = f'[{Z}, {P}, {K}]' if s['tb'] else f'[{Z}, {K}, {P}]'
    if s['tb']:
        prod = (f'(Tensor.map {hf} (Tensor.matmul (Tensor.map {uf} (Tensor.unstack X z))\n'
                f'          (Tensor.map {uf} (Tensor.permute (Tensor.unstack Y z) (Shape.adjacentSwap [{P}, {K}] 0)\n'
                f'            [{K}, {P}]))))')
    else:
        prod = (f'(Tensor.unstack (Tensor.map {hf} (Tensor.matmulCommonBatch (batch := [{Z}])\n'
                f'          (Tensor.map {uf} X) (Tensor.map {vf} Y))) z)')
    rel = (f'∀ (X : Tensor ({ety}) [{Z}, {M}, {K}]) (Y : Tensor ({etyB}) {yt}),\n'
           f'      (∀ z : Fin {Z}, {hold} {s["ba"]} {s["w"]} {s["lda"]} (Tensor.unstack X z)\n        {sh}) →\n'
           f'      (∀ z : Fin {Z}, {holdB} {s["bb"]} {s["wb"]} {s["ldb"]} (Tensor.unstack Y z)\n        {sh}) →\n'
           f'      ∀ z : Fin {Z}, Spec.Mat {a}.prog.layout {t} {enc} {s["bc"]} {s["wc"]} {s["ldc"]}\n'
           f'        {prod}\n        {shb}')
    hfin = '(Spec.lift_enc (Val.float?_ofFloat _))' if s['h'] else '(fun _ => rfl)'
    if s['ta'] == s['tB']:
        name = 'holds_bmmT' if s['tb'] else 'holds_bmm'
        prf = (f'.imp fun _ hb _ _ hx hy z => Spec.{name} (u := {uf}) (h := {hf})\n'
               f'    (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _)) {hfin} hb hx hy z')
    else:
        prf = (f'.imp fun _ hb _ _ hx hy z => Spec.holds_bmm2 (u := {uf}) (v := {vf}) (h := {hf})\n'
               f'    (Spec.liftDot2_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _) (Val.float?_ofFloat _))\n'
               f'    {hfin} hb hx hy z')
    yd = f'{P} {K}' if s['tb'] else f'{K} {P}'
    inp = (f'∀ z : Fin {Z},\n    (∃ x : Tensor ({ety}) [{M}, {K}], {hold} {s["ba"]} {s["w"]} {s["lda"]} x\n      {sh}) ∧\n'
           f'    ∃ y : Tensor ({etyB}) [{yd.replace(" ", ", ")}], {holdB} {s["bb"]} {s["wb"]} {s["ldb"]} y\n      {sh}')
    dm = f'Spec.decodesMat {a}.prog.layout {st}'
    dmB = f'Spec.decodesMat {a}.prog.layout {stB}'
    iprf = (f'by\n    have hd : ∀ z : Fin {Z},\n'
            f'        {dm} {s["ba"]} {s["w"]} {s["lda"]} {M} {K}\n          {sh} = true ∧\n'
            f'        {dmB} {s["bb"]} {s["wb"]} {s["ldb"]} {yd}\n          {sh} = true := by\n'
            f'      decide +kernel\n'
            f'    exact fun z => ⟨Spec.mat_exists (Layout.onto_float _ _) (hd z).1,\n'
            f'      Spec.mat_exists (Layout.onto_float _ _) (hd z).2⟩')
    op = ('Tensor.map h ∘ Tensor.matmul (Tensor.map u x) (Tensor.map u yᵀ) at each batch' if s['tb'] else
          'Tensor.map h ∘ Tensor.matmulCommonBatch (Tensor.map u X) (Tensor.map u Y)' if s['ta'] == s['tB'] else
          'Tensor.map h ∘ Tensor.matmulCommonBatch (Tensor.map u X) (Tensor.map v Y)')
    return rel, prf, op, inp, iprf


GV_N = 64   # a scalar gemv check's columns: two per lane of the warp (a vector one's: `2 ^ (v + 1)`,
            # two vectors, lanes 0 and 1: the other lanes' guard is false)
GV = {}     # spec text -> (source type, destination type, accumulator type, widening, final map, M, N, v,
            # the third operand: None, or (kind, type, the bias's row stride, g, F) as MM_THIRD's)


def gv_tail(ir, third=None):
    """The final map of a gemv kernel's IR from the warp's sum `s` (the `fadd` of the last
    shuffle round, at offset 1) to the stored value (`mm_tail` from there, over the IR without its
    stores of non-float values: the row index's spills): the `fptrunc` of gemv_kernel, or the
    chain of casts and of adds or products by a constant of gemv_kernel_compute_fn's lambda; with
    `third` a list, one operand of the chain may also be a bias or residual read through the
    captured struct `%6` or `sitofp` of index arithmetic (`mm_tail`'s `third`); None for any
    other."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    r1 = [v for v, e in defs.items()
          if re.fullmatch(r'call i32 @llvm\.nvvm\.shfl\.sync\.bfly\.i32\(i32 -1, i32 %\d+, i32 1, i32 31\)', e)]
    b1 = [v for v, e in defs.items() if r1 and e == f'bitcast i32 {r1[0]} to float']
    s = [v for v, e in defs.items() if b1 and re.fullmatch(rf'fadd(?: \w+)* float %\d+, {b1[0]}', e)]
    if len(r1) != 1 or len(b1) != 1 or len(s) != 1:
        return None
    return mm_tail(re.sub(r'^\s+store (?!half |bfloat |float ).*\n', '', ir, flags=re.M), third=third,
                   base=s[0])


def gv_none(kernel, ir):
    """Why a gemv kernel is not in the `gemv` family, or None (any other kernel, or a gemv whose
    tail `gv_tail` reads, with or without a third operand). A gemv_kernel_compute_fn lambda that
    gates by a sigmoid of a buffer read through a captured struct (`ex2.approx` in inline
    assembly, `fdiv`) is not a FloatLib term; any other tail is not a chain `gv_tail` reads. A
    gemv epilogue_fn (scalar or vector) is not when it stores more than one float, when `gv_cap`
    does not read its destination (an index kept in an `alloca`'d loop counter, or one `mm_ival`
    does not evaluate) or when its tail is not a chain `gv_tail` reads. A gevm_kernel (and its
    lambdas) reduces through a `[1024 x float]` shared array that only a block of 1024 threads
    fills, beyond a check's memory."""
    if re.match(r'gevm_kernel_', kernel) and re.search(r'addrspace\(3\) global \[1 x \{ \[1024 x float\] \}\]', ir):
        return ('gevm: one block of 1024 threads reduces 32 columns through a [1024 x float] shared array '
                '(each warp stores its partial sums at lane * 32 + warp and reads them back transposed after '
                'the barrier), so a smaller block reads undefined shared cells; a check at 1024 threads is '
                'beyond a 24 GB scope (a 64-thread gemv row takes 25 GB)')
    if re.match(r'gemv_kernel_(?:vector_)?epilogue_fn_', kernel):
        cap = gv_cap(ir, 1)
        if cap is not None and (gv_tail(ir) is not None or gv_tail(ir, [])):
            return None
        n = len(re.findall(r'^\s+store (?:half|bfloat|float|double) ', ir, re.M))
        if n > 1:
            return (f'gemv epilogue_fn: the epilogue stores {n} floats (a key and a value cache row), '
                    'Spec.gemvAt states one destination')
        if cap is None and re.search(r'= alloca i64', ir):
            return ("gemv epilogue_fn: the destination's index is a loop counter kept in an alloca, "
                    'which mm_ival does not read')
        if cap is None:
            return ("gemv epilogue_fn: the destination's index is not one mm_ival reads from the "
                    "captured struct's i64 fields at the row")
        return ('gemv epilogue_fn: the epilogue is not a chain of casts and of adds or products by a '
                'constant or by one bias, residual or coordinate value')
    if not re.match(r'gemv_kernel_compute_fn_', kernel) or gv_tail(ir) is not None or gv_tail(ir, []):
        return None
    if re.search(r'asm "ex2\.approx', ir) and re.search(r'= load \{ ptr, ', ir):
        return ('gemv compute_fn: the lambda gates by a sigmoid (ex2.approx, fdiv) of a buffer read through '
                'a captured struct, not a FloatLib term')
    return ('gemv compute_fn: the lambda is not a chain of casts and of adds or products by a constant '
            'or by one bias, residual or coordinate value')


def ty_tree(t):
    """An LLVM type text read as a tree: a struct `{ ... }` a list of its fields' trees (`{}` the
    empty list), any other type its name (`ptr`, `i64`); None for an unbalanced text."""
    t = t.strip()
    if not t.startswith('{'):
        return t
    if not t.endswith('}'):
        return None
    out, depth, cur = [], 0, ''
    for ch in t[1:-1]:
        depth += (ch == '{') - (ch == '}')
        if ch == ',' and depth == 0:
            out.append(cur)
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    fs = [ty_tree(f) for f in out]
    return None if None in fs else fs


def gv_params(ir):
    """The kernel's parameters from the IR's `define` line, in order: `('ptr', None)` for a plain
    pointer, `('byval', tree)` for a `byval` struct (`ty_tree` of its type), `(T, None)` for a
    scalar of type `T` (a captured struct value `('val', tree)`); None when the line is not read."""
    m = re.search(r'^define dso_local ptx_kernel void @[\w.]+\((.*)\) #\d+ \{$', ir, re.M)
    if not m:
        return None
    out, depth, cur = [], 0, ''
    for ch in m.group(1):
        depth += (ch in '({') - (ch in ')}')
        if ch == ',' and depth == 0:
            out.append(cur.strip())
            cur = ''
        else:
            cur += ch
    out.append(cur.strip())
    ps = []
    for p in out:
        b = re.fullmatch(r'ptr [\w ]*byval\((\{.*\})\) %\d+', p)
        if b:
            ps.append(('byval', ty_tree(b.group(1))))
        elif re.fullmatch(r'ptr [\w ]*%\d+', p):
            ps.append(('ptr', None))
        elif re.fullmatch(r'\{.*\} [\w ]*%\d+', p):
            ps.append(('val', ty_tree(p[:p.rindex('}') + 1])))
        else:
            sm = re.fullmatch(r'(i\d+) [\w ]*%\d+', p)
            if not sm:
                return None
            ps.append((sm.group(1), None))
    return None if any(k in ('byval', 'val') and t is None for k, t in ps) else ps


def layout_arg(tree, blk, dims):
    """The argument text of a `byval` tensor struct `{ ptr, { shape, strides } }` (the IR's
    `LayoutTensor`: each shape and stride field an `i64`, given at run time, or `{}`, static) for
    block `blk` holding a row-major tensor of shape `dims`: the pointer `Witness.ptr blk`, the
    runtime shape fields the dims and the runtime stride fields the row-major strides, each at its
    position; None for any other struct."""
    if not (isinstance(tree, list) and len(tree) == 2 and tree[0] == 'ptr' and isinstance(tree[1], list)
            and len(tree[1]) == 2 and all(isinstance(x, list) and len(x) == len(dims) for x in tree[1])):
        return None
    strides = [1] * len(dims)
    for d in range(len(dims) - 2, -1, -1):
        strides[d] = strides[d + 1] * dims[d + 1]

    def fields(fs, vals):
        if any(f not in ('i64', []) for f in fs):
            return None
        return '.agg [' + ', '.join(f'Witness.int 64 {v}' if f == 'i64' else '.agg []'
                                    for f, v in zip(fs, vals)) + ']'
    sh, st = fields(tree[1][0], dims), fields(tree[1][1], strides)
    return None if sh is None or st is None else f'.agg [Witness.ptr {blk}, .agg [{sh}, {st}]]'


def gv_cells(N, k, v):
    """The matrix row and vector cells (as floats) of a gemv check of `N` columns at `2 ^ k` lanes
    of `2 ^ v` accumulators: the products `2^24` at column 0, `1` at columns `f` and `d`, `-2^24`
    at `f + d` (`2^12 * 2^12`, `1 * 1`, `-2^12 * 2^12`), 0 elsewhere, where `d = 2 ^ v` is the
    last round's offset (lane 1's first accumulator) and `f` is virtual lane 0's first
    combination: its second column `2 ^ (k + v)` when `N` has two columns a virtual lane, else
    the first round's partner (`gemvOffsets k v`'s first). Virtual lane 0 holds `2^24 + 1 = 2^24`
    before the last round and lane `d` holds `1 - 2^24`, so the warp's order stores 1 where the
    column order gives 0. None when those four columns are not distinct and below `N`."""
    d = 2 ** v
    f = 2 ** (k + v) if 2 ** (k + v + 1) <= N else 2 ** (v - 1 if v > 0 else k - 1)
    if len({0, f, d, f + d}) != 4 or f + d >= N:
        return None
    av, xv = [0.0] * N, [0.0] * N
    av[0], xv[0], av[f], xv[f], av[d], xv[d], av[f + d], xv[f + d] = 4096.0, 4096.0, 1.0, 1.0, 1.0, 1.0, -4096.0, 4096.0
    return av, xv


GV_N2 = 32          # the columns of a third operand's gemv check that is not of whole tiles
GV_R = 1.0          # the bias or residual at row 0
# Every gemv check is of one row at one warp (`launch2 1 1 32 1`, B9005): the kernel's evaluation of
# the grid's run grows faster than the threads (each load passes the stores before it, `Mem.blocks`
# a chain of `if`s that `Mem.compact` leaves as it is in the kernel), and at two warps the run alone
# passed 24 GB in 2.5 min and the whole check stopped with "(kernel) deep recursion" at 50 GB.


def gv_ldr(ir, row, M):
    """The row stride of a gemv lambda's bias read: the one load through the captured struct `%6`
    at `row * ldr` (`row` the destination's index; `ldr` 1, a constant or a runtime stride field,
    the struct given the shape `[M, 1]`, read by `mm_ival` at rows 0 and 1), or at the struct's
    pointer itself (`ldr = 0`: one value at every row); None for any other."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    ps = [q for q in re.findall(r'= load (?:half|bfloat|float|double), ptr (%\d+)', ir) if mm_base(defs, q) == '%6']
    if len(ps) != 1:
        return None
    if re.fullmatch(r'extractvalue \{.*\} %\d+, 0', defs.get(ps[0], '')):
        return 0
    g = re.fullmatch(r'getelementptr inbounds \w+, ptr %\d+, i64 (%\d+)', defs.get(ps[0], ''))
    if g is None:
        return None
    env = {'f6_100': M, 'f6_101': 1, 'f6_110': 1, 'f6_111': 1}
    v0, v1 = (mm_ival(ir, g.group(1), dict(env, **{row: r})) for r in (0, 1))
    return v1 if v0 == 0 and v1 is not None and v1 > 0 else None


def gv_slot(ir, i):
    """The row and row stride of a gemv lambda's store into the destination struct's pointer at
    index `i`: (the load `l` of an `i64` alloca stored once, the row kept in a slot the lambda
    captures; `ldc`) with `i` valued `0`, `ldc` and `2 ldc` by `mm_ival` at `l` given `0`, `1`
    and `2`, `ldc > 0` (the index is the row times a static stride, 1 or such as 2048); None for
    any other index."""
    slots = {q for q in re.findall(r'^\s+(%\d+) = alloca i64, i64 1, align \d+$', ir, re.M)
             if len(re.findall(rf'store i64 %\d+, ptr {q},', ir)) == 1}
    ls = [l for l, q in re.findall(r'^\s+(%\d+) = load i64, ptr (%\d+), align \d+$', ir, re.M) if q in slots]
    for l in ls:
        x = [mm_ival(ir, i, {l: r}) for r in (0, 1, 2)]
        if x[0] == 0 and x[1] is not None and x[1] > 0 and x[2] == 2 * x[1]:
            return l, x[1]
    return None


def gv_alloca(ir, defs, p):
    """The alloca a pointer of the IR denotes: `p` itself when it is an `i64` alloca, or the
    `load ptr` of element `k` of a `[n x ptr]` alloca (a constant `getelementptr` of it, or one
    `ptr` past such) stored once, whose stored `insertvalue` chain puts that alloca at `k`; else
    None."""
    for _ in range(4):
        e = defs.get(p, '')
        if re.fullmatch(r'alloca i64, i64 1, align \d+', e):
            return p
        g = re.fullmatch(r'load ptr, ptr (%\d+), align \d+', e)
        q = g and defs.get(g.group(1), '')
        h = q and re.fullmatch(r'getelementptr inbounds ptr, ptr (%\d+), i32 (\d+)', q)
        k = int(h.group(2)) if h else 0
        a = q and re.fullmatch(r'getelementptr inbounds \[\d+ x ptr\], ptr (%\d+), i32 0, i32 (\d+)',
                               defs.get(h.group(1), '') if h else q)
        if not a:
            return None
        k += int(a.group(2))
        sts = re.findall(rf'store \[\d+ x ptr\] (%\d+), ptr {a.group(1)},', ir)
        if len(sts) != 1:
            return None
        v, p = sts[0], None
        for _ in range(16):
            iv = re.fullmatch(r'insertvalue \[\d+ x ptr\] (\S+), ptr (%\d+), (\d+)', defs.get(v, ''))
            if not iv:
                return None
            if int(iv.group(3)) == k:
                p = iv.group(2)
                break
            v = iv.group(1)
        if p is None:
            return None
    return None


def gv_env(ir, slot, row, r, M, N):
    """The `mm_ival` environment of lane 0 of warp `r` of a gemv check of `M` rows and `N`
    columns at its first loop round: the thread `x = 32 r`, the sizes, every `i64` load of the
    alloca `slot` (through `gv_alloca`) and the row's name `row` valued `r`, every other alloca's
    `i64` load and every `i64` `phi` valued 0 (the round's counter and the slots stored 0)."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    env = {'x': 32 * r, 'ntid.x': 32 * M, 'ntid.y': 1, '%3': M, '%4': 1, '%5': N}
    for d, p in re.findall(r'^\s+(%\d+) = load i64, ptr (%\d+), align \d+$', ir, re.M):
        a = gv_alloca(ir, defs, p)
        if a is not None:
            env[d] = r if a == slot else 0
    for d in re.findall(r'^\s+(%\d+) = phi i64 ', ir, re.M):
        env[d] = 0
    if row:
        env[row] = r
    return env


def gv_lda(ir, sty, envs, N):
    """The row stride `lda` of a gemv's matrix (argument `%1`) read from its IR: the sum of the
    `getelementptr` indices (of `sty` elements) of every matrix load's pointer, by `mm_ival` at
    lane 0 of rows 0, 1 and 2 (`envs`, `gv_env`), all loads agreeing on `0`, `lda` and `2 lda`
    with `lda >= N` (static, such as 1024 or 7168, or the columns); None for any other."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))

    def idx(p, env):
        s = 0
        for _ in range(8):
            g = re.fullmatch(r'getelementptr inbounds (\w+), ptr (%\d+), i64 (\S+)', defs.get(p, ''))
            if not g:
                return s
            x = mm_ival(ir, g.group(3), env) if g.group(1) == sty else None
            if x is None:
                return None
            s, p = s + x, g.group(2)
        return None
    qs = [q for q in re.findall(rf'= load (?:<\d+ x )?{sty}>?, ptr (%\d+), align \d+, !invariant', ir)
          if mm_base(defs, q) == '%1']
    vals = {tuple(idx(q, e) for e in envs) for q in qs}
    if len(vals) != 1:
        return None
    a = vals.pop()
    return a[1] if a[0] == 0 and a[1] is not None and a[1] >= N and a[2] == 2 * a[1] else None


def gv_row(ir):
    """The row index of a gemv kernel's IR: the name `r` of its guard `icmp sge i64 r, m` (`m` the
    `sext` of the row count `%3`), else None."""
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    rs = [r for r, m in re.findall(r'= icmp sge i64 (%\d+), (%\d+)', ir)
          if defs.get(m) == 'sext i32 %3 to i64']
    return rs[0] if len(set(rs)) == 1 else None


def gv_leaf(defs, p):
    """(field path of the pointer leaf, element type, index name, the environment key prefix of
    its layout's i64 fields) of a pointer of a gemv epilogue_fn's IR that is
    `getelementptr inbounds T, ptr P, i64 I` with P the pointer field of a layout loaded from the
    captured struct `%6` itself (path `0`, the fields `f6_<n..>` of `mm_ival`) or from a constant
    `getelementptr` into it (`mm_ptr6`, the fields `g6_<path>`), else None."""
    h = re.fullmatch(r'getelementptr inbounds (half|bfloat|float), ptr (%\d+), i64 (%\d+)', defs.get(p, ''))
    e = h and re.fullmatch(r'extractvalue \{.*\} (%\d+), 0', defs.get(h.group(2), ''))
    ld = e and re.fullmatch(r'load \{.*\}, ptr (%\d+), align \d+', defs.get(e.group(1), ''))
    if ld and ld.group(1) == '%6':
        return '0', h.group(1), h.group(3)
    d = mm_ptr6(defs, p)
    return d


def gv_key(path, direct):
    """The `mm_ival` environment key of the captured struct's i64 leaf at `path`: `f6_<digits>`
    for a struct that is one layout (`direct`), `g6_<path>` for any other."""
    return 'f6_' + path.replace('.', '') if direct else f'g6_{path}'


def gv_cap(ir, M):
    """A gemv epilogue_fn's destination through its captured `byval` struct `%6`, as `mm_cap`
    reads a matmul epilogue's: (the struct's type tree, its leaves (`mm_leaves`), the
    destination's leaf path, the stored type, the i64 leaves' values, the third operand's leaf
    path or None) when the IR has one float store, at a pointer `gv_leaf` reads, and the i64
    leaves have values (each 1 but for at most one 0, the first such choice) at which the stored
    index (`mm_ival`) at each row `r < M` is `r`; else None. The IR's other stores (the row's
    spills to `alloca`s, an index's or a flag's through the struct's other buffers) are not read
    by the spec."""
    m = re.search(r'^define dso_local ptx_kernel [^(]*\((.*)\) #\d+ \{', ir, re.M)
    g = m and re.search(r'%5, ptr noundef nonnull readonly byval\((\{.*\})\) %6$', m.group(1))
    tree = g and ty_tree(g.group(1))
    leaves = mm_leaves(tree) if isinstance(tree, list) else None
    sts = re.findall(r'^\s+store (half|bfloat|float|double) %\d+, ptr (%\d+)', ir, re.M)
    row = gv_row(ir)
    if not leaves or len(sts) != 1 or row is None:
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    d = gv_leaf(defs, sts[0][1])
    if d is None or (d[0], 'ptr') not in leaves or d[1] != sts[0][0]:
        return None
    direct = d[0] == '0' and re.search(r'= load \{.*\}, ptr %6,', ir) is not None
    i64s = [q for q, t in leaves if t == 'i64']
    env = {'%3': M, '%4': 1, 'x': 0, 'y': 0, 'ntid.x': 32 * M, 'ntid.y': 1}
    for zero in [None] + i64s:
        vals = {gv_key(q, direct): 0 if q == zero else 1 for q in i64s}
        if all(mm_ival(ir, d[2], dict(env, **vals, **{row: r})) == r for r in range(M)):
            return tree, leaves, d[0], d[1], vals, direct
    return None


def gv_witness(kernel, ir, a):
    """The launch, arguments, buffers and spec of a gemv_kernel check (and of its vector variant
    and its compute_fn lambdas): the arguments `y`, `A`, `x` (blocks 1, 2, 3; plain pointers, or
    `byval` tensor structs whose runtime fields `layout_arg` sets from the shapes `[M, 1]`,
    `[M, N]`, `[1, N]`, read from the kernel's signature by `gv_params`), `M`, the unread `%4` and
    `N`, the matrix and vector of `gv_cells` (row 0), the spec `Spec.gemvAt` at 32 lanes (`k = 5`)
    of `2 ^ v` accumulators (`v = 0` for a scalar `phi`, `v = log2 V` for a `<V x float>` one), row
    stride `N`, the step `s + u p * u q` (`u` the IR's `fpext` to the accumulator's type, or none),
    `+` for the rounds and the IR's final map (`gv_tail`) at the end. A final map of the warp's sum
    alone is checked at one warp (`launch2 1 1 32 1`), `M = 1`, `N = GV_N` (`2 ^ (v + 1)` for
    `v > 0`: the run's memory grows with the lanes in the loop, 22 GB at 16 lanes; `2 ^ (5 + v)`, one
    tile of the warp, where the loop's trip count is `udiv` of `N` by the tile: no remainder loop,
    so a smaller `N` runs no iteration). A lambda whose chain
    reads a third operand `r` is checked at one warp too, `M = 1` (B9005), `N = GV_N2` or one
    tile `2 ^ (5 + v)` when the loop runs whole tiles, the row the index of the store into `%0`, or for a store into
    `%0`'s struct's pointer (`mm_base`) the load of the alloca the row is kept in (`gv_slot`): a bias or residual (block 4, through the captured `byval`
    layout `%6`, `GV_R` at row 0 (its row stride `gv_ldr`); the final map
    `Spec.zipCell` of it at the row) or `sitofp` of index arithmetic of the row (its values at
    row 0 by `mm_ival`, the captured `i64` or struct of `i64` given `mm_six`'s values; the
    final map `Spec.lift` of the chain at that row's value). None when the IR has not the
    kernel's parameters (three buffers, three `i32`, and for a third operand the captured `%6`),
    its five shuffle rounds at 16, 8, 4, 2, 1 or one float load type."""
    ps = gv_params(ir)
    if ps is None or len(ps) not in (6, 7) or [k for k, _ in ps[3:6]] != ['i32'] * 3:
        return None
    epi = 'epilogue_fn' in kernel   # the destination a layout of the captured struct (`gv_cap`)
    cap = gv_cap(ir, 1) if epi and len(ps) == 7 and ps[6][0] == 'byval' else None
    if epi and cap is None:
        return None
    offs = re.findall(r'shfl\.sync\.bfly\.i32\(i32 -1, i32 %\d+, i32 (\d+), i32 31\)', ir)
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    loads = {(n or '', t) for n, t, q in
             re.findall(r'= load (?:<(\d+) x )?(\w+)>?, ptr (%\d+), align \d+, !invariant', ir)
             if mm_base(defs, q) != '%6'}   # the factors' loads (not a bias's)
    acc = re.search(r'= phi (?:<(\d+) x )?(\w+)>? \[ (?:0\.000000e\+00|zeroinitializer)', ir)
    fst = set(re.findall(r'store (half|bfloat|float|double) %\d+, ptr %\d+', ir))
    third = []
    h = gv_tail(ir)
    if h is None:
        h = gv_tail(ir, third)
    sty, dty = (next(iter(loads))[1] if len(loads) == 1 else None), (next(iter(fst)) if len(fst) == 1 else None)
    if offs != ['16', '8', '4', '2', '1'] or acc is None or not {sty, dty, acc.group(2)} <= set(FLOATS):
        return None
    V = int(acc.group(1) or 1)
    if (next(iter(loads))[0] or '1') != str(V) or V & (V - 1):
        return None
    ta, v = acc.group(2), V.bit_length() - 1
    tile = v > 0 and re.search(rf'= udiv i64 %\d+, {2 ** (5 + v)}\n', ir) is not None   # whole tiles only
    ri, slot, ldc = None, None, 1   # a third operand's row, the alloca it is kept in, the store's row stride
    if third and not epi:
        sp = re.search(r'store (?:half|bfloat|float|double) %\d+, ptr (%\d+)', ir).group(1)
        rg = re.search(rf'^\s+{sp} = getelementptr inbounds \w+, ptr (%\d+), i64 (%\d+)$', ir, re.M)
        if rg and rg.group(1) == '%0':
            ri = rg.group(2)
        elif rg and mm_base(defs, rg.group(1)) == '%0' and (sl := gv_slot(ir, rg.group(2))):
            (ri, ldc), slot = sl, re.search(rf'^\s+{sl[0]} = load i64, ptr (%\d+),', ir, re.M).group(1)
        if not ri:
            return None
    M, N = 1, ((2 ** (5 + v) if tile else GV_N2) if third and not epi else
               GV_N if v == 0 else 2 ** (5 + v) if tile else 2 ** (v + 1))
    lda = (gv_lda(ir, sty, [gv_env(ir, slot, ri, r, M, N) for r in (0, 1, 2)], N) if third and not epi else None) or N
    u = widen(sty, ta, ir) if sty != ta else 'a'
    cells = gv_cells(N, 5, v)
    if u is None or h is None or ta != 'float' or h == 's' and dty != ta or cells is None:
        return None
    if not epi and (len(ps) == 7) != bool(third) and not (third and third[0][0] == 'coord' and len(ps) == 6):
        return None
    bargs = []
    for (kind, tree), blk, dims in zip(ps[:3], (1, 2, 3), ([M, 1], [M, N], [1, N])):
        bargs.append(f'Witness.ptr {blk}' if kind == 'ptr' else
                     layout_arg(tree, blk, dims) if kind == 'byval' else None)
    if None in bargs:
        return None
    ws, wd = WIDTH[sty], WIDTH[dty]
    av, xv = cells
    mat = av   # the one row
    bufs = [f'({wd}, List.replicate {(M - 1) * ldc + 1} 0)',
            f'({ws}, {words([fbits(sty, x) for x in mat])})',
            f'({ws}, {words([fbits(sty, x) for x in xv])})']
    args = bargs + [f'Witness.int 32 {M}', 'Witness.int 32 1', f'Witness.int 32 {N}']
    up, uq = re.sub(r'\ba$', 'p', u), re.sub(r'\ba$', 'q', u)
    step = (f'(Spec.liftDot (Val.float? .{ta}) (Val.float? .{sty}) (Val.ofFloat .{ta}) '
            f'(fun s p q => s + {up} * {uq}))')
    comb = f'(Spec.lift2 (Val.float? .{ta}) (Val.ofFloat .{ta}) (· + ·))'
    fin = (f'(fun _ => Spec.lift (Val.float? .{ta}) (Val.ofFloat .{dty}) (fun s => {h}))'
           if h != 's' else '(fun _ => some)')
    extra, c, rblk = None, 1, 4
    if epi:            # block 1 unread; the struct's buffers blocks 4, 5, ... in order, one cell of
        tree, leaves, dst, _, vals, direct = cap   # 8 bytes but the destination's and a bias's
        ptrs = [q for q, t in leaves if t == 'ptr']
        c = 4 + ptrs.index(dst)
        defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
        row = gv_row(ir)
        env = dict(vals, **{'%3': M, '%4': 1, '%5': N, 'x': 0, 'y': 0, 'ntid.x': 32 * M, 'ntid.y': 1, row: 0})
        rbuf = None
        if third and third[0][0] == 'bias':   # read through another layout of the struct, at index 0
            rd = third[0][2] and gv_leaf(defs, third[0][2])
            if not rd or rd[0] not in ptrs or rd[0] == dst or rd[1] != third[0][1] or mm_ival(ir, rd[2], env) != 0:
                return None
            rblk, rbuf = 4 + ptrs.index(rd[0]), f'({WIDTH[rd[1]]}, [{fbits(rd[1], GV_R)}])'
        bufs[0] = f'({wd}, List.replicate {M} 0)'
        bufs += [f'({wd}, List.replicate {M} 0)' if q == dst else rbuf if 4 + n == rblk and rbuf else '(8, [0])'
                 for n, q in enumerate(ptrs)]

        def agg(t, path=''):
            if isinstance(t, list):
                return '.agg [' + ', '.join(agg(f, f'{path}.{n}' if path else str(n)) for n, f in enumerate(t)) + ']'
            return f'Witness.ptr {4 + ptrs.index(path)}' if t == 'ptr' else f'Witness.int 64 {vals[gv_key(path, direct)]}'
        args.append(agg(tree))
    if third:
        kind, rty, conv = third[0]
        if rty not in FLOATS:
            return None
        G = f'(fun s r => {h})'
        if kind == 'bias' and epi:
            _, rdec, _ = val_codec(rty)
            fin = (f'(fun i => Spec.zipCell {a}.prog.layout {val_codec(rty)[0]} {rblk} {WIDTH[rty]} 1 MEM0 '
                   f'(Val.float? .{ta}) {rdec} (Val.ofFloat .{dty}) {G} i 0)')
            extra = ('bias', rty, 1, G, None)
        elif kind == 'bias':
            ldr = gv_ldr(ir, ri, M) if ps[6][0] == 'byval' else None
            barg = ldr is not None and layout_arg(ps[6][1], 4, [M, 1])
            if not barg:
                return None
            args.append(barg)
            bc = [str(fbits(rty, GV_R))]   # row 0's
            bufs.append(f'({WIDTH[rty]}, {words(bc)})')
            _, rdec, _ = val_codec(rty)
            fin = (f'(fun i => Spec.zipCell {a}.prog.layout {val_codec(rty)[0]} 4 {WIDTH[rty]} {ldr} MEM0 '
                   f'(Val.float? .{ta}) {rdec} (Val.ofFloat .{dty}) {G} i 0)')
            extra = ('bias', rty, ldr, G, None)
        else:
            if len(ps) == 7 and ps[6][0] not in ('i64', 'val') and not epi:
                return None
            six = (env if epi else mm_six('i64') if len(ps) == 7 and ps[6][0] == 'i64' else
                   mm_six('{' + ', '.join('i64' if f == 'i64' else '{}' for f in ps[6][1]) + '}')
                   if len(ps) == 7 else {})
            if len(ps) == 7 and ps[6][0] == 'val':
                if any(f not in ('i64', []) for f in ps[6][1]):
                    return None
                if any(f == 'i64' and f'v6_{n}' not in six for n, f in enumerate(ps[6][1])):
                    return None
                args.append('.agg [' + ', '.join(f'Witness.int 64 {six[f"v6_{n}"]}' if f == 'i64' else '.agg []'
                                                 for n, f in enumerate(ps[6][1])) + ']')
            elif len(ps) == 7 and not epi:
                args.append(f'Witness.int 64 {six["%6"]}')
            env = dict(six, **{'%3': M, '%4': 1, '%5': N})
            fac = [mm_ival(ir, conv, dict(env, **{(gv_row(ir) if epi else ri): r})) for r in range(M)]
            if any(x is None or abs(x) > 2 ** 24 or (rty == 'bfloat' and fbits('float', float(x)) & 0xFFFF)
                   or (rty == 'half' and abs(x) > 2048) for x in fac):   # sitofp exact at the row's values
                return None
            tab = '[' + ', '.join(str(fbits(rty, float(x))) for x in fac) + ']'
            F = f'(fun i _ => (Model.ofNatBits (({tab} : List Nat).getD i 0) : Model FloatTy.{rty}.fmt))'
            fin = (f'(fun i => Spec.lift (Val.float? .{ta}) (Val.ofFloat .{dty}) '
                   f'(fun s => {G} s ({F} i 0)))')
            extra = ('coord', rty, None, G, F)
    spec = (f'Spec.gemvAt {a}.prog.layout (.fp .{sty}) (.fp .{dty}) 2 3 {c} {ws} {wd} {M} {N} {lda} {ldc} 5 {v} '
            f'{step} {comb} {fin} (Val.ofFloat .{ta} 0) MEM0')
    GV[spec] = (sty, dty, ta, u, h, M, N, v, extra, c, rblk, lda, ldc)
    return f'(launch2 1 1 {32 * M} 1)', args, bufs, spec


NK_N = 48   # an NK transpose check's most threads: K + 2 cells (the padding cell and row 1's first) when K + 2 <= NK_N, else 8


def nk_parts(kernel, ir):
    """The source shape, inverse permutation and NK matrix of a `conv2d_transpose_filter_to_nk`
    kernel (Mojo's `_transpose_filter_to_nk`, max/kernels/src/nn/conv/gpu/im2col_matmul_2d.mojo):
    `(s, inv, out, K)` with `s` the static filter shape, `inv` the inverse of the permutation into
    `out = [F, R, S, C]` and `K = R * S * C`, or None. The IR reads the filter at three static
    strides, the `mul i32 %x, CONST` of the load's offset in order: an RSCF filter (`_False_`)
    `r * sR + s * sS + c * sC + f`, so `F = sC`, `C = sS / sC`, `S = sR / sS` and `R = 1` (free);
    an FCRS filter (`_True_`) `f * sF + c * sC + r * sR + s`, so `S = sR`, `R = sC / sR`,
    `C = sF / sC` and `F = 2` (free, two rows). The two stores (the padding's zero, the copied
    cell) and the five i32 scalars `R, S, C, F, Kp` are required too."""
    fc = re.search(r'_(True|False)_[0-9a-f]+$', kernel)
    m = [int(c) for c in re.findall(r'= mul i32 %\d+, (\d+)$', ir, re.M)]
    df = next((ln for ln in ir.splitlines() if ln.startswith('define ')), '')
    if (fc is None or len(m) != 3 or min(m) <= 0 or len(re.findall(r'^\s+store ', ir, re.M)) != 2
            or len(re.findall(r'i32 noundef %\d+', df)) != 5):
        return None
    a, b, c = m
    if a % b or b % c:
        return None
    if fc.group(1) == 'False':
        R, S, C, F = 1, a // b, b // c, c
        s, inv = [R, S, C, F], [1, 2, 3, 0]
    else:
        F, C, R, S = 2, a // b, b // c, c
        s, inv = [F, C, R, S], [0, 3, 1, 2]
    return s, inv, [F, R, S, C], R * S * C


def nk_digit(P, j, k):
    """`Spec.digit`: index `k` of row-major position `j` of shape `P`."""
    for d in range(k):
        j %= math.prod(P[d + 1:])
    return j // math.prod(P[k + 1:]) if k < len(P) else 0


def nk_read(s, inv, out, K, Kp, j):
    """`Spec.padRows K Kp (Spec.permAt s out inv) j`: the source position cell `j` reads, or None."""
    if j % Kp >= K:
        return None
    p = j // Kp * K + j % Kp
    return sum(nk_digit(out, p, inv[i]) * math.prod(s[i + 1:]) for i in range(len(s)))


def pad_parts(ir):
    """The input and output struct trees of a padded copy's parameters `(input, output, i32 rows
    per block, i32 rows, i32 row width)` (`gv_params`), each `{ ptr, { shape, strides } }` of one
    rank, the input's shape fields and the output's stride fields given at run time (`i64`); None
    for any other signature (a static input shape: its cells are fixed by the IR)."""
    ps = gv_params(ir)
    if not ps or [k for k, _ in ps] != ['byval', 'byval', 'i32', 'i32', 'i32']:
        return None
    ti, to = ps[0][1], ps[1][1]
    ok = all(isinstance(x, list) and len(x) == 2 and x[0] == 'ptr' and isinstance(x[1], list)
             and len(x[1]) == 2 and all(isinstance(f, list) for f in x[1]) for x in (ti, to))
    if not ok or not ti[1][0] or len({len(ti[1][0]), len(ti[1][1]), len(to[1][0]), len(to[1][1])}) != 1:
        return None
    if any(f != 'i64' for f in ti[1][0]) or any(f != 'i64' for f in to[1][1]):
        return None
    return ti, to


def pad_none(kernel, ir):
    """Why a padded copy has no pad witness, or None."""
    if re.fullmatch(r'padded_copy_(float32|bfloat16|float16)_w4_[0-9a-f]+', kernel) and not pad_parts(ir):
        return ('the padded copy\'s input shape is static (its cells are fixed by the IR, at least '
                'a whole static tensor per check)')
    return None


def pad_witness(ir, w):
    """The pad check of a padded copy of rank `r`: the row-major source `[1, .., 1, 2, 5]` (`[5]`
    at rank 1), the cells `0, 1, ..`, padded after by `1` along every axis but the last and `2`
    along the last into the row-major destination `[2, .., 2, 3, 7]` (`[7]`), all cells `7`;
    rows per block and rows the source's rows, row width 5; one thread. The spec reads no low or
    interior padding: the kernel copies row `r` (cells `5 r` to `5 r + 4` of the source) to the
    destination's offset of its indices (the output's strides)."""
    pp = pad_parts(ir)
    if pp is None:
        return None
    ti, to = pp
    r = len(ti[1][0])
    S, H = ([1] * (r - 2) + [2, 5], [1] * (r - 2) + [1, 2]) if r >= 2 else ([5], [2])
    P = [s + h for s, h in zip(S, H)]
    m, n = math.prod(S), math.prod(P)
    src, dst = layout_arg(ti, 1, S), layout_arg(to, 2, P)
    if src is None or dst is None:
        return None
    rows = m // 5
    hi = ', '.join(map(str, H))
    return ('(launch2 1 1 1 1)', [src, dst, f'Witness.int 32 {rows}', f'Witness.int 32 {rows}', 'Witness.int 32 5'],
            [f'({w}, List.range {m})', f'({w}, List.replicate {n} 7)'],
            f'Spec.padAt 1 2 {w} {n} [{", ".join(map(str, S))}] (fun _ => 0) '
            f'(fun d => ([{hi}] : List Nat).getD d.val 0) (fun _ => 0) MEM0')


PR_N = 8    # a partials check's threads: destination cells 0 to 7 of row 0


def pr_parts(ir):
    """The check of a partial-sum reduction (blockwise_scaled_fp8's partials_reduce) read from
    its IR: parameters `(output, partials, i32 K)` (`gv_params`), both `{ ptr, { shape, strides }
    }` of rank 2; one `i64` loop counter from 0 (the partial `k`) whose body loads a `float` cell
    of the partials and adds it (`fadd`) to a `float` accumulator from `0.0`, stored after the loop
    as `float` or narrowed (`fptrunc`) to `bfloat`. At `PR_N` threads of block 0 (row 0), `K = 2`,
    the output's runtime fields `1` (rows) and `PR_N` (columns, row stride) and the partials' row
    stride `s`, the load's index (valued by `mm_ival`) must be `k * S + x` and the store's `x` at
    every thread `x < PR_N` and `k < 2`, where `S = M * s` and `M` the index's step in `k` at
    `s = 1`; `s` is the least with `S >= PR_N`. Returns a dict (`to`, `tp`, `K`, `M`, `s`, `S`,
    `dty`) or None."""
    ps = gv_params(ir)
    if not ps or [k for k, _ in ps] != ['byval', 'byval', 'i32']:
        return None
    to, tp = ps[0][1], ps[1][1]
    dty = store_type(ir)
    if dty not in ('float', 'bfloat') or (dty == 'bfloat' and not narrow('float', 'bfloat', ir)):
        return None
    if not (re.search(r'= phi float \[ 0\.000000e\+00, %\d+ \]', ir)
            and re.search(r'= fadd (?:contract )?float %\d+, %\d+', ir)):
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    ld = re.findall(r'= load float, ptr (%\d+)', ir)
    st = re.findall(rf'^\s+store {dty} %\d+, ptr (%\d+)', ir, re.M)
    ph = re.findall(r'^\s+(%\d+) = phi i64 \[ 0, %\d+ \], \[ %\d+, %\d+ \]', ir, re.M)
    if len(ld) != 1 or len(st) != 1 or len(ph) != 1:
        return None
    gl = re.fullmatch(r'getelementptr inbounds float, ptr %\d+, i64 (%\d+)', defs.get(ld[0], ''))
    gs = re.fullmatch(rf'getelementptr inbounds {dty}, ptr %\d+, i64 (%\d+)', defs.get(st[0], ''))
    if not gl or not gs:
        return None
    K = 2

    def env(x, k, s, M):
        e = {'x': x, 'y': 0, '%2': K, ph[0]: k}
        for arg, dims in ((0, [1, PR_N]), (1, [K * M, s])):
            e.update({f'f{arg}_10{d}': v for d, v in enumerate(dims)})
            e.update({f'f{arg}_11{d}': v for d, v in enumerate([dims[1], 1])})
        return e
    i0, i1 = (mm_ival(ir, gl.group(1), env(0, k, 1, 1)) for k in (0, 1))
    if i0 is None or i1 is None or i1 - i0 < 1:
        return None
    M = i1 - i0
    s = -(-PR_N // M)
    S = M * s
    for x in range(PR_N):
        for k in range(K):
            if (mm_ival(ir, gl.group(1), env(x, k, s, M)) != k * S + x
                    or mm_ival(ir, gs.group(1), env(x, k, s, M)) != x):
                return None
    return {'to': to, 'tp': tp, 'K': K, 'M': M, 's': s, 'S': S, 'dty': dty}


def pr_witness(ir, a):
    """The partials check (`pr_parts`): `PR_N` threads (`launch2 1 1 PR_N 1`); the output
    `[1, PR_N]` in block 1 (its cells `0`), the partials `[K * M, s]` in block 2 (the cells `0,
    1, ..` as `float` words); `Spec.partialsAt` at stride `S`, count `PR_N`, FloatLib's `float`
    `+` from `0` and the final map `some` or the narrowing to `bfloat`."""
    q = pr_parts(ir)
    if q is None:
        return None
    K, M, s, S, dty = q['K'], q['M'], q['s'], q['S'], q['dty']
    dst, src = layout_arg(q['to'], 1, [1, PR_N]), layout_arg(q['tp'], 2, [K * M, s])
    if dst is None or src is None:
        return None
    wd = WIDTH[dty]
    fin = 'some' if dty == 'float' else f'(Spec.lift (Val.float? .float) (Val.ofFloat .{dty}) (fun s => {narrow("float", dty, ir)}))'
    return (f'(launch2 1 1 {PR_N} 1)', [dst, src, f'Witness.int 32 {K}'],
            [f'({wd}, List.replicate {PR_N} 0)', f'(4, List.range {K * S})'],
            f'Spec.partialsAt {a}.prog.layout (.fp .float) (.fp .{dty}) 2 1 4 {wd} {K} {S} {PR_N} '
            f'(Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) {fin} (Val.ofFloat .float 0) MEM0')


CV = {}     # spec text -> the conv check's geometry and types (`cv_witness`, read by `cv_torch`)
CV_STEPS = 320    # a conv check's most multiply-adds (threads x channels x taps): 256 took 5 min, 25 GB
CV_CELLS = 4096   # a conv check's most input or filter cells (a static tensor is held whole)


def cv_root(ir, defs, loads, p):
    """The parameter (`%0`, `%1`, `%2`) whose `byval` layout's pointer the `getelementptr` `p` of
    the IR offsets, with its index operand: (parameter, index), or None."""
    g = re.fullmatch(r'getelementptr inbounds \w+, ptr (%\d+), i64 (%\d+)', defs.get(p, ''))
    if not g:
        return None
    b = re.fullmatch(r'extractvalue \{.*\} (%\d+), 0', defs.get(g.group(1), ''))
    return (loads[b.group(1)], g.group(2)) if b and b.group(1) in loads else None


def cv_parts(ir):
    """The check of a naive NHWC convolution (conv2d_gpu_naive_nhwc_rscf) read from its
    signature and IR: parameters `(input, filter, output, { i64, i64 } stride, dilation, padding,
    i32 groups)` (`gv_params`), each tensor `{ ptr, { shape, strides } }` of rank 4, each field an
    `i64` given at run time or `{}`, static; four `i64` loop counters from 0 (the output channel
    `f`, the filter row `r`, column `s`, channel `c`), two loads of one element type (`float`,
    `bfloat`, `half`; the input's and the filter's), each `fpext`'d to `float` unless `float`,
    multiplied and added (`fmul`, `fadd`) to a `float` accumulator from `0.0`, one store of it
    (`fptrunc`'d to the loads' type unless `float`) into the output. The geometry: stride,
    dilation and padding 1 along both axes; the runtime extents `N = 1`, `H = W = 2`, `R = S =
    2`, `C = 2`, `F = 2`, `P = 2`, `Q = 3` (taps off both column edges), the static ones as the IR's bounds read them (`mm_ival` of
    the loop bounds, the thread guard and the input bounds); `G = I / C` at a static input, else
    `2` (`1` at an odd `F`), `I = G * C`; the layouts' runtime strides row-major. The launch:
    one block of `Q` x `P` threads at a runtime output, else of `min(Q, 4)` threads of output row
    0 (the spec's `P = 1`; the output's static strides are row-major over `[1, 1, Q', F]`). At
    every thread, channel and tap on the input (`ConvGeo.ok`), the input load's index must be
    `ConvGeo.inPos`, the filter's `k * F + f` and the store's the output's row-major position
    (`mm_ival`). At most `CV_STEPS` multiply-adds (fewer threads of row 0 at a static output) and
    `CV_CELLS` input and filter cells. Returns a dict or None."""
    ps = gv_params(ir)
    if not ps or [k for k, _ in ps] != ['byval'] * 3 + ['val'] * 3 + ['i32'] or any(
            t != ['i64', 'i64'] for _, t in ps[3:6]):
        return None
    trees = [t for _, t in ps[:3]]
    if not all(isinstance(x, list) and len(x) == 2 and x[0] == 'ptr' and isinstance(x[1], list) and
               len(x[1]) == 2 and all(isinstance(f, list) and len(f) == 4 and
                                      all(e in ('i64', []) for e in f) for f in x[1]) for x in trees):
        return None
    defs = dict(re.findall(r'^\s+(%\d+) = (.*)$', ir, re.M))
    loads = {d: a for d, a in re.findall(r'^\s+(%\d+) = load \{.*\}, ptr (%\d+)', ir, re.M)}
    phis = re.findall(r'^\s+(%\d+) = phi i64 \[ 0, %\d+ \], \[ %\d+, %\d+ \]', ir, re.M)
    ld = re.findall(r'^\s+(%\d+) = load (float|bfloat|half), ptr (%\d+)', ir, re.M)
    st = re.findall(r'^\s+store (float|bfloat|half) (%\d+), ptr (%\d+)', ir, re.M)
    if len(phis) != 4 or len(ld) != 2 or len(st) != 1 or ld[0][1] != ld[1][1]:
        return None
    ta, tc = ld[0][1], st[0][0]
    if not re.search(r'= phi float \[ 0\.000000e\+00, %\d+ \]', ir) or not re.search(
            r'= fadd (?:contract )?float %\d+, %\d+', ir) or not re.search(r'= fmul (?:contract )?float %\d+, %\d+', ir):
        return None
    if ta == 'float':
        if tc != 'float':
            return None
    elif tc != ta or not widen(ta, 'float', ir) or not narrow('float', tc, ir):
        return None
    ri, rw, ro = cv_root(ir, defs, loads, ld[0][2]), cv_root(ir, defs, loads, ld[1][2]), cv_root(ir, defs, loads, st[0][2])
    if not ri or not rw or not ro or (ri[0], rw[0], ro[0]) != ('%0', '%1', '%2'):
        return None
    bound = []
    for p in phis:
        b = re.search(rf'= icmp slt i64 {p}, (\S+)', ir)
        if not b:
            return None
        bound.append(b.group(1))
    guard = re.findall(r'= icmp sge i64 %\d+, (\S+)', ir)
    edge = [b for x, b in re.findall(r'= icmp slt i64 (%\d+), (\S+)', ir) if x not in phis]
    if len(guard) != 2 or len(edge) != 2:
        return None

    def iv(v, e):   # `mm_ival`, None where it cannot evaluate (a negative shift)
        try:
            return mm_ival(ir, v, e)
        except (ValueError, OverflowError):
            return None

    def env(g, P, Q, x=0, y=0, ph=(0, 0, 0, 0)):
        e = {'x': x, 'y': y, 'ntid.x': Q, 'ntid.y': P, '%6': g['G']}
        for arg, dims in ((0, [g['N'], g['H'], g['W'], g['I']]), (1, [g['R'], g['S'], g['C'], g['F']]),
                          (2, [g['N'], g['P'], g['Q'], g['F']])):
            strides = [dims[1] * dims[2] * dims[3], dims[2] * dims[3], dims[3], 1]
            e.update({f'f{arg}_10{d}': v for d, v in enumerate(dims)})
            e.update({f'f{arg}_11{d}': v for d, v in enumerate(strides)})
        for arg, v in ((3, 1), (4, 1), (5, 1)):
            e.update({f'v{arg}_0': v, f'v{arg}_1': v})
        e.update(dict(zip(phis, ph)))
        return e
    g = dict(N=1, H=2, W=2, I=4, R=2, S=2, C=2, F=2, P=2, Q=3, G=2)
    e0 = env(g, 1, 1)
    vals = [iv(b, e0) for b in bound + guard + edge]
    if None in vals:
        return None
    g.update(dict(zip(['F', 'R', 'S', 'C', 'P', 'Q', 'H', 'W'], vals)))
    if trees[0][1][0][3] == []:     # a static input: its channel stride from the IR
        e1 = env(g, 1, 1, x=1)
        i0, i1 = iv(ri[1], e0), iv(ri[1], e1)
        if i0 is None or i1 is None or g['C'] == 0:
            return None
        g['I'] = i1 - i0
        g['G'] = g['I'] // g['C']
    else:
        g['G'] = 2 if g['F'] % 2 == 0 else 1
        g['I'] = g['G'] * g['C']
    if min(g.values()) < 1 or g['F'] % g['G'] or g['I'] != g['G'] * g['C']:
        return None
    if trees[2][1][1][0] == 'i64':   # a runtime output: every cell, one block of Q x P threads
        Ps, Qs = g['P'], g['Q']
    else:
        Ps, Qs = 1, min(g['Q'], 4)
    taps = g['R'] * g['S'] * g['C']
    while Ps == 1 and Qs > 1 and Qs * g['F'] * taps > CV_STEPS:
        Qs //= 2
    if (Ps * Qs * g['F'] * taps > CV_STEPS or g['N'] * g['H'] * g['W'] * g['I'] > CV_CELLS or
            taps * g['F'] > CV_CELLS):
        return None
    if iv(bound[0], env(g, Ps, Qs)) != g['F']:
        return None
    R, S, C, F = g['R'], g['S'], g['C'], g['F']
    for y in range(Ps):
        for x in range(Qs):
            for f in range(F):
                for k in range(R * S * C):
                    r, s, c = k // (S * C), k // C % S, k % C
                    row, col = y + r - 1, x + s - 1
                    if not (0 <= row < g['H'] and 0 <= col < g['W']):
                        continue
                    e = env(g, Ps, Qs, x, y, (f, r, s, c))
                    pos = (row * g['W'] + col) * g['I'] + f // (F // g['G']) * C + c
                    if (iv(ri[1], e) != pos or iv(rw[1], e) != k * F + f or
                            iv(ro[1], e) != (y * Qs + x) * F + f):
                        return None
    return dict(g=g, Ps=Ps, Qs=Qs, ta=ta, tc=tc, trees=trees)


def cv_none(kernel, ir):
    """Why a naive NHWC convolution has no conv check, or None."""
    if re.match(r'conv2d_gpu_naive_nhwc_rscf_', kernel) and not cv_parts(ir):
        return ('the convolution is not a plain kernel-order fold of cv_parts within its bounds (an '
                'epilogue reads a further tensor, static extents over CV_CELLS cells or CV_STEPS '
                'steps, or the IR has not its loads, loops or indices)')
    return None


CV_LIT = 288   # longest cell literal of a conv buffer (288 checked); longer ones written by their period


def cv_cells(n, ty, mod, off):
    """`n` cells of type `ty` as list text: cell `p` the float `(p % mod) - off`. Over `CV_LIT`
    cells, the period's `List.replicate` flattened and the rest: a literal of 512 or 1,024 cells
    overflowed maxRecDepth in the torch theorem's elaboration (e2b3d357, b28f619d at :65:0)."""
    cells = [str(fbits(ty, float(p % mod - off))) for p in range(n)]
    if n <= CV_LIT:
        return '[' + ', '.join(cells) + ']'
    k, r = divmod(n, mod)
    return (f'(List.replicate {k} [' + ', '.join(cells[:mod]) + ']).flatten'
            + (' ++ [' + ', '.join(cells[k * mod:]) + ']' if r else ''))


def cv_witness(ir, a):
    """The conv check (`cv_parts`): its launch; the input `[1, H, W, I]` in block 1 (cell `p` the
    float `p % 5 - 2`), the filter `[R, S, C, F]` in block 2 (`p % 3 - 1`), the output in block 3
    (zeros); the arguments; `Spec.convAt` at the geometry, FloatLib's `float` step
    `s + u p * u q` (`u` the widening to `float`, none at `float`) from `+0.0` and the final map
    `some` or the narrowing."""
    q = cv_parts(ir)
    if q is None:
        return None
    g, Ps, Qs, ta, tc, trees = q['g'], q['Ps'], q['Qs'], q['ta'], q['tc'], q['trees']
    dims = ([g['N'], g['H'], g['W'], g['I']], [g['R'], g['S'], g['C'], g['F']], [1, g['P'], g['Q'], g['F']])
    args = [layout_arg(t, b + 1, d) for b, (t, d) in enumerate(zip(trees, dims))]
    if None in args:
        return None
    args += ['.agg [Witness.int 64 1, Witness.int 64 1]'] * 3 + [f'Witness.int 32 {g["G"]}']
    w, wc = WIDTH[ta], WIDTH[tc]
    ni, nw, no = math.prod(dims[0]), math.prod(dims[1]), Ps * Qs * g['F']
    bufs = [f'({w}, {cv_cells(ni, ta, 5, 2)})', f'({w}, {cv_cells(nw, ta, 3, 1)})', f'({wc}, List.replicate {no} 0)']
    geo = (f'({{ N := 1, H := {g["H"]}, W := {g["W"]}, I := {g["I"]}, R := {g["R"]}, S := {g["S"]}, '
           f'C := {g["C"]}, F := {g["F"]}, P := {Ps}, Q := {Qs}, sh := 1, sw := 1, dh := 1, dw := 1, '
           f'ph := 1, pw := 1, G := {g["G"]} }} : Spec.ConvGeo)')
    t, dec, _ = val_codec(ta)
    u = '' if ta == 'float' else f'Model.cast FloatTy.{ta}.fmt FloatTy.float.fmt '
    hb = None if tc == 'float' else f'Model.cast FloatTy.float.fmt FloatTy.{tc}.fmt s'
    fin = 'some' if hb is None else f'(Spec.lift (Val.float? .float) (Val.ofFloat .{tc}) (fun s => {hb}))'
    step = (f'(Spec.liftDot2 (Val.float? .float) {dec} {dec} (Val.ofFloat .float) '
            f'(fun s p q => s + {u}p * {u}q))')
    spec = (f'Spec.convAt {a}.prog.layout {t} {t} {val_codec(tc)[0]} 1 2 3 {w} {w} {wc}\n      {geo}\n      '
            f'{step}\n      {fin} (Val.ofFloat .float 0) MEM0')
    CV[spec] = dict(g=g, Ps=Ps, Qs=Qs, ta=ta, tc=tc, u=u, h=hb, w=w, wc=wc, geo=geo)
    return f'(launch2 1 1 {Qs} {Ps})', args, bufs, spec


def cv_fuel(spec, ir):
    """The walk fuel of a conv check: twice the block visits of a thread (`2 + F (4 + R (4 + S
    (6 + 2 C)))`, each loop's header and exit), at least four per block of the IR."""
    g = CV[spec]['g']
    nb = 1 + len(re.findall(r'^[\w.]+:', ir, re.M))
    return max(4 * nb, 2 * (2 + g['F'] * (4 + g['R'] * (4 + g['S'] * (6 + 2 * g['C'])))))


def cv_torch(spec, el, a, mem):
    """The TorchLean relation of a `cv_witness` spec (`CV`), its proof from the spec's
    `Kernel.Sound` (`Kernel.Sound.conv`), the op, the input statement and its proof, as `torch`
    returns them: for every input `X : Tensor α [1, H, W, I]` and filter
    `Wt : Tensor α [R, S, C, F]` blocks 1 and 2 hold at the launch's memory, block 3 holds
    `Tensor.map h (Spec.convK g (fun s p q => s + u p * u q) 0 z z X Wt)` (the kernel-order
    convolution, MojoProof/Kernels/SpecConv.lean; over the reals it is TorchLean's `Tensor.conv`,
    MojoProof/Kernels/SpecConvTorch.lean); the input: some tensors are held there
    (`Spec.holds_exists`)."""
    c = CV[spec]
    g = c['g']
    ety, st, senc, z = element(c['ta'])
    _, t, enc, _ = el
    hold = f'Spec.Holds {a}.prog.layout {st} {senc}'
    xs, ws = f'[1, {g["H"]}, {g["W"]}, {g["I"]}]', f'[{g["R"]}, {g["S"]}, {g["C"]}, {g["F"]}]'
    os_ = f'[1, {c["Ps"]}, {c["Qs"]}, {g["F"]}]'
    uf = f'(fun s p q => s + {c["u"]}p * {c["u"]}q)'
    hf = f'(fun s => {c["h"]})' if c['h'] else 'id'
    at = f'\n        {mem}.blocks'
    rel = (f'∀ (X : Tensor ({ety}) {xs}) (Wt : Tensor ({ety}) {ws}),\n'
           f'      {hold} 1 {c["w"]} (Shape.size {xs}) X{at} →\n'
           f'      {hold} 2 {c["w"]} (Shape.size {ws}) Wt{at} →\n'
           f'      Spec.Holds {a}.prog.layout {t} {enc} 3 {c["wc"]} (Shape.size {os_})\n'
           f'        (Tensor.map {hf} (Spec.convK {c["geo"]}\n          {uf} 0 {z} {z} X Wt)) bs')
    hfin = '(Spec.lift_enc (Val.float?_ofFloat _))' if c['h'] else '(fun _ => rfl)'
    prf = (f'.conv _ _ _ _ _ _ _ _ _ _ _ (by decide)\n'
           f'    (Spec.liftDot2_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _) (Val.float?_ofFloat _))\n'
           f'    {hfin}')
    onto = 'Layout.onto_float _ _'
    ex = f'Spec.holds_exists ({onto}) (by decide +kernel)'
    inp = (f'(∃ X : Tensor ({ety}) {xs}, {hold} 1 {c["w"]} (Shape.size {xs}) X{at}) ∧\n'
           f'    ∃ Wt : Tensor ({ety}) {ws}, {hold} 2 {c["w"]} (Shape.size {ws}) Wt{at}')
    return rel, prf, 'Tensor.map h ∘ Spec.convK, the kernel-order Tensor.conv', inp, f'⟨{ex}, {ex}⟩'


def witness(fam, kernel, w, ir='', a='ir'):
    """The launch, scalars, buffers and spec of a family's check: (launch, scalars, buffers,
    spec), the buffers as `(width, cells)` texts in the order of the kernel's buffers."""
    if fam == 'copy' and 'qrscf_to_nk' in kernel:   # static [1, C, RS] to [1, RS, C]
        cr = qrscf(ir)
        if cr is None:
            return None
        c, rs = cr                                  # 4 threads read cells 0, RS, 2 RS, 3 RS
        return ('(launch2 1 1 4 1)', [],
                [f'({w}, List.range {3 * rs + 1})', f'({w}, List.replicate 4 0)'],
                f'Spec.pull 1 2 {w} 4 (Spec.krsc {c} {rs}) MEM0')
    if fam == 'copy' and 'pack_conv3d_filter_qrscf' in kernel:   # [M, K] to [K, M], one block
        m, k = PK_DIMS     # of max(M, K) x max(M, K) threads, every cell in one tile at one step
        n, b = m * k, max(m, k)
        if pk_tile(ir) is None or b > pk_tile(ir)[1]:
            return None
        return (f'(launch2 1 1 {b} {b})', [m, k],
                [f'({w}, List.range {n})', f'({w}, List.replicate {n} 0)'],
                f'Spec.pull 1 2 {w} {n} (Spec.krsc {m} {k}) MEM0')
    if fam == 'copy':      # 12 threads of V cells: channels 2V, taps 3, a [2, 2V, 3] filter
        v = vec(kernel)    # to [2, 3, 2V] (V = 1: channels 2, count 12)
        n = 12 * v
        return ('(launch2 1 1 12 1)', [2 * v, 3, 12],
                [f'({w}, List.range {n})', f'({w}, List.replicate {n} 0)'],
                f'Spec.pull 1 2 {w} {n} (Spec.krsc {2 * v} 3) MEM0')
    if fam == 'gather':    # source [2, 2, 2], indices [1, 0, 1], output [2, 3, 2]
        return ('(launch2 1 1 12 1)', [2, 3, 2, 2],
                [f'({w}, List.range 8)', f'({w}, List.replicate 12 0)', '(4, [1, 0, 1])'],
                'Spec.select 1 2 3 2 3 2 12 MEM0')
    if fam in ('sum', 'sumrev'):   # one thread, the fold of + from 0 over SUM_CELLS
        ty, sty = store_type(ir), load_type(ir)
        t, dec, enc = val_codec(ty)
        rv = "Rev" if fam == "sumrev" else ""
        if sty == ty:
            return ('(launch2 1 1 1 1)', SUM_ARGS, [f'({w}, [0])', f'({w}, {SUM_CELLS[ty]})'],
                    f'Spec.fold{rv} {a}.prog.layout {t} {t} 2 1 {w} {w} 4 '
                    f'(Spec.lift2 {dec} {enc} (· + ·)) ({enc} 0) MEM0')
        ext, ws = widen(sty, ty, ir), WIDTH.get(sty)
        if ext is None or ws is None or sty not in SUM_CELLS:
            return None
        st, sdec, _ = val_codec(sty)   # each source cell widened, then added in the accumulator
        return ('(launch2 1 1 1 1)', SUM_ARGS, [f'({w}, [0])', f'({ws}, {SUM_CELLS[sty]})'],
                f'Spec.fold{rv} {a}.prog.layout {st} {t} 2 1 {ws} {w} 4 '
                f'(Spec.liftAcc {dec} {sdec} {enc} (fun s a => s + {ext})) ({enc} 0) MEM0')
    if fam in SCANS:   # one thread, a scan of + from 0 over SUM_CELLS
        ty, sty = store_type(ir), load_type(ir)
        ta = acc_type(sty, ir)
        if sty != ty or sty not in SUM_CELLS:
            return None
        t, dec, enc = val_codec(ty)
        cells = [f'({w}, [0, 0, 0, 0])', f'({w}, {SUM_CELLS[ty]})', f'({w}, [0])']
        pos = {'scan': 'id 4 1', 'scanrev': '(fun k => 4 - 1 - k) 4 1', 'scanexcl': 'id 4 0',
               'scanexclrev': '(fun k => 4 - 1 - k) 4 0'}[fam]
        if ta == ty:
            return ('(launch2 1 1 1 1)', SCAN_ARGS, cells,
                    f'Spec.scanAt {a}.prog.layout {t} {t} 2 1 {w} {w} {pos} '
                    f'(Spec.lift2 {dec} {enc} (· + ·)) some ({enc} 0) MEM0')
        ext, nar = widen(sty, ta, ir), narrow(ta, ty, ir)
        if ext is None or nar is None:
            return None
        _, adec, aenc = val_codec(ta)   # each cell widened, added in the accumulator, narrowed
        return ('(launch2 1 1 1 1)', SCAN_ARGS, cells,
                f'Spec.scanAt {a}.prog.layout {t} {t} 2 1 {w} {w} {pos} '
                f'(Spec.liftAcc {adec} {dec} {aenc} (fun s a => s + {ext})) '
                f'(Spec.lift {adec} {enc} (fun s => {nar})) ({aenc} 0) MEM0')
    if fam in CSCANS:   # two threads, chunks of 2 of SUM_CELLS, each from its offset cell
        ty, ta = store_type(ir), load_type(ir)   # the first scalar load: the chunk's offset
        if ty not in SUM_CELLS or ta not in SUM_CELLS or acc_type(ty, ir) != ta:
            return None
        t, dec, enc = val_codec(ty)
        wa = WIDTH.get(ta)
        cells = [f'({w}, [0, 0, 0, 0])', f'({w}, {SUM_CELLS[ty]})', f'({wa}, {SUM_CELLS[ta][:2]})']
        pos = {'cscan': 'id 4 2 1', 'cscanrev': '(fun k => 4 - 1 - k) 4 2 1', 'cscanexcl': 'id 4 2 0',
               'cscanexclrev': '(fun k => 4 - 1 - k) 4 2 0'}[fam]
        if ta == ty:
            return ('(launch2 1 1 2 1)', CSCAN_ARGS, cells,
                    f'Spec.chunkScanAt {a}.prog.layout {t} {t} {t} 2 3 1 {w} {wa} {w} {pos} '
                    f'(Spec.lift2 {dec} {enc} (· + ·)) some MEM0')
        ext, nar = widen(ty, ta, ir), narrow(ta, ty, ir)
        if ext is None or nar is None:
            return None
        tA, adec, aenc = val_codec(ta)   # each cell widened, added in the accumulator, narrowed
        return ('(launch2 1 1 2 1)', CSCAN_ARGS, cells,
                f'Spec.chunkScanAt {a}.prog.layout {t} {tA} {t} 2 3 1 {w} {wa} {w} {pos} '
                f'(Spec.liftAcc {adec} {dec} {aenc} (fun s a => s + {ext})) '
                f'(Spec.lift {adec} {enc} (fun s => {nar})) MEM0')
    if fam == 'matmul':
        return mm_witness(kernel, ir, a)
    if fam == 'gemv':
        return gv_witness(kernel, ir, a)
    if fam == 'bmm':
        return bm_witness(kernel, ir, a)
    if fam == 'nk':        # one block of n threads, Kp = K + 1: the first n cells of the [F, Kp] matrix
        s, inv, out, K = nk_parts(kernel, ir)
        Kp = K + 1
        n = K + 2 if K + 2 <= NK_N else 8
        m = 1 + max(r for r in (nk_read(s, inv, out, K, Kp, j) for j in range(n)) if r is not None)
        R, S, C, F = out[1], out[2], out[3], out[0]
        return (f'(launch2 1 1 {n} 1)', [R, S, C, F, Kp],
                [f'({w}, List.range {m})', f'({w}, List.replicate {n} 7)'],
                f'Spec.pullOr 1 2 {w} {n} (Spec.padRows {K} {Kp} (Spec.permAt {s} {out} {inv})) {leb(w, 0)} MEM0')
    if fam == 'pad':
        return pad_witness(ir, w)
    if fam == 'partials':
        return pr_witness(ir, a)
    if fam == 'conv':
        return cv_witness(ir, a)
    if fam == 'fill' and 'cumsum' in kernel:   # 8 threads, count 5
        return ('(launch2 1 1 8 1)', [5], [f'({w}, List.replicate 8 7)'],
                f'Spec.fill 1 {w} 5 {leb(w, 0)}')
    if fam == 'elem':      # 4 threads, sources the bits 0 to 3 and 1 to 4, output zeros
        op, ty = elem_op(ir, inplace(kernel))
        lift = (f'(Spec.lift2 (Val.float? .{ty}) (Val.ofFloat .{ty}) (· {BINOPS[op][0]} ·)) MEM0')
        if inplace(kernel):   # a[i] += b[i] over count 4, a grid-stride loop of one step
            return ('(launch2 1 1 4 1)', [4], [f'({w}, List.range 4)', f'({w}, [1, 2, 3, 4])'],
                    f'Spec.map2 {a}.prog.layout (.fp .{ty}) 1 2 1 {w} 4 {lift}')
        return ('(launch2 1 1 4 1)', [],
                [f'({w}, List.range 4)', f'({w}, [1, 2, 3, 4])', f'({w}, List.replicate 4 0)'],
                f'Spec.map2 {a}.prog.layout (.fp .{ty}) 1 2 3 {w} 4 {lift}')
    if fam == 'fill':      # one thread sets cell 0
        return ('(launch2 1 1 1 1)', [], [f'({w}, List.replicate 64 7)'],
                f'Spec.fill 1 {w} 1 {leb(w, 0)}')
    return None


def theorem_text(row, kept, thm_text, ir):
    """(theorem, completion name, spec text, file text) of a row, or (None, None, reason,
    None)."""
    fam = family(row['kernel'], row['sha256'], ir)
    sha, k = row['sha256'], re.sub(r'\W', '_', row['kernel'])
    run = fam == 'gemv' or (fam == 'copy' and 'pack_conv3d_filter_qrscf' in row['kernel'])   # the run mode
    head = ('import MojoProof.Kernels.SafeCmd\nimport MojoProof.Kernels.Witness\n'
            'import MojoProof.Kernels.SpecTorch\n'
            + ('import MojoProof.Kernels.SpecElem\n' if fam in ('elem', 'sum', 'sumrev') + SCANS else '')
            + ('import MojoProof.Kernels.SpecFold\n' if fam in ('sum', 'sumrev') else '')
            + ('import MojoProof.Kernels.SpecScan\n' if fam.startswith('scan') else '')
            + ('import MojoProof.Kernels.SpecElem\nimport MojoProof.Kernels.SpecChunkScan\n' if fam in CSCANS else '')
            + ('import MojoProof.Kernels.SpecGemm\n' if fam == 'matmul' else '')
            + ('import MojoProof.Kernels.SpecBmm\n' if fam == 'bmm' else '')
            + ('import MojoProof.Kernels.SpecPad\n' if fam == 'pad' else '')
            + ('import MojoProof.Kernels.SpecFilterNK\n' if fam == 'nk' else '')
            + ('import MojoProof.Kernels.SpecElem\nimport MojoProof.Kernels.SpecConv\n' if fam == 'conv' else '')
            + ('import MojoProof.Kernels.SpecElem\nimport MojoProof.Kernels.SpecPartialsAt\n' if fam == 'partials' else '')
            + ('import MojoProof.Kernels.SafeRun\n' if run else '')
            + ('import MojoProof.Kernels.SpecGemv\n' if fam == 'gemv' else '')
            + ('import MojoProof.Kernels.Vadd\n' if fam == 'add' else '')
            + '\nopen MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym TorchLean\n'
            '  FloatLib.Floats.Formats.BinaryInterchange\n\n')
    a = f'ir_{sha[:12]}'
    rm = re.search(r'mojo_import\.root "([^"]*)"', thm_text)
    if rm is None:
        return None, None, 'the sweep theorem names no mojo_import.root', None
    imp = (f'set_option mojo_import.root "{rm.group(1)}" in\nmojo_import "{row["file"]}" as {a}\n\n'
           f'example : {a}.prog.sha256 = "{sha}" := rfl\n\n')
    done = (f'\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n'
            f'  if (← Lean.getEnv).contains `NAME then\n'
            f'    IO.println "sound check complete: NAME"\n')
    if fam in ('none', 'gemv') and gv_none(row['kernel'], ir):
        return None, None, 'no family: ' + gv_none(row['kernel'], ir), None
    if fam == 'none' and mm_none(row['kernel'], ir):
        return None, None, 'no family: ' + mm_none(row['kernel'], ir), None
    if fam == 'none' and bm_none(row['kernel'], ir):
        return None, None, 'no family: ' + bm_none(row['kernel'], ir), None
    if fam == 'none' and pad_none(row['kernel'], ir):
        return None, None, 'no family: ' + pad_none(row['kernel'], ir), None
    if fam == 'none' and cv_none(row['kernel'], ir):
        return None, None, 'no family: ' + cv_none(row['kernel'], ir), None
    if fam == 'none':
        return None, None, 'no family: the kernel is none of copy, gather, fill, add, elem, sum, sumrev, scan, scanrev, scanexcl, scanexclrev, matmul', None
    if fam == 'add':
        name = f'sound_{k}.prog_eq'
        body = (f'/-- The imported program is `Kernels.vadd`\'s, so `Kernels.vadd.correct` (Sound at\n'
                f'every valid launch for TorchLean\'s add) is this file\'s theorem. -/\n'
                f'theorem {name} : {a}.prog = Kernels.vadd.prog := rfl\n\n'
                f'/-- info: \'{name}\' does not depend on any axioms -/\n'
                f'#guard_msgs (whitespace := lax) in\n#print axioms {name}\n\n'
                f'/-- info: \'MojoProof.Kernels.vadd.correct\' depends on axioms: {AXIOMS} -/\n'
                f'#guard_msgs (whitespace := lax) in\n#print axioms Kernels.vadd.correct\n')
        return ('MojoProof.Kernels.vadd.correct', name, 'Kernels.vadd.correct; TorchLean add (every '
                'valid launch)', head + imp + body + done.replace('NAME', name))
    w = store_width(ir)
    if w is None:
        return None, None, 'no store width read from the IR', None
    p = parse_safe(thm_text) or (gv_safe(thm_text) if run else None)
    if p is None:
        return None, None, 'the sweep theorem has no mojo_safe command read', None
    _, i, items, ro, mode = p
    wt = witness(fam, row['kernel'], w, ir, a)
    if wt is None:
        return None, None, "no witness: the IR has not the family's index shape", None
    L, scal, bufs, spec = wt
    if fam in ('sum', 'sumrev', 'matmul', 'gemv', 'bmm') + SCANS + CSCANS:   # the whole argument list, at the sweep theorem's shape
        if norm_ints(items) != norm_ints(scal):
            return None, None, f'the arguments have not the shape of the {fam} kernel\'s', None
        wf = max(sum_fuel(ir), 2 * BM[spec]['K'] + 16) if fam == 'bmm' else sum_fuel(ir)   # a loop of K steps
        args, mode = scal, re.sub(r'walk \d+', f'walk {wf}', mode or '')
    elif fam == 'partials':   # the whole argument list; a walk of the K = 2 steps' loop
        args = scal if len(items) == len(scal) else None
        nb = 1 + len(re.findall(r'^[\w.]+:', ir, re.M))
        mode = re.sub(r'walk (\d+)', lambda m: f'walk {max(int(m.group(1)), 4 * nb)}', mode or '')
    elif fam == 'conv':   # the whole argument list (the structs' shapes and strides too); a walk of
        args = scal if len(items) == len(scal) else None   # every block a thread visits, twice
        mode = re.sub(r'walk (\d+)', lambda m: f'walk {max(int(m.group(1)), cv_fuel(spec, ir))}', mode or '')
    elif fam == 'pad':   # the whole argument list (the structs' shapes and strides too); a walk of
        args = scal if len(items) == len(scal) else None   # each of the 2 rows' 2 loops over the blocks
        nb = 1 + len(re.findall(r'^[\w.]+:', ir, re.M))
        mode = re.sub(r'walk (\d+)', lambda m: f'walk {max(int(m.group(1)), 4 * nb)}', mode or '')
    else:
        args = with_scalars(items, scal)
    if args is None:
        return None, None, f'the kernel has not {len(scal)} integer scalars', None
    argT = ',\n     '.join(args)
    mem = (f'(Witness.mem {a}.prog.layout\n      [' + ',\n       '.join(bufs) + ']'
           + (f'\n      {ro}' if ro else '') + ')')
    el = element(GV[spec][1] if fam == 'gemv' and spec in GV else store_type(ir))
    tr = (bm_torch(spec, el, a, mem) if fam == 'bmm' else cv_torch(spec, el, a, mem) if fam == 'conv'
          else cs_torch(fam, spec, el, a, mem) if fam in CSCANS
          else torch(fam, spec, el, a, mem)) if el else None
    spec0, short, spec = spec, spec.replace(' MEM0', ' m₀'), spec.replace('MEM0', f'{mem}.blocks')
    if tr is None:
        return None, None, f'no TorchLean relation for the {fam} spec at {store_type(ir)}', None
    safe, name, tname, iname = f'safe_{k}', f'sound_{k}', f'torch_{k}', f'input_{k}'
    at = f'{a}.prog {a}.fn_{i} {L}\n    [{argT}]\n    {mem}'
    if run:   # the run mode (a gemv's shuffles, a pack's barrier: the grid's collective calls), as the sweep theorem
        sh = (f'set_option maxHeartbeats 0 in\n'
              f'/-- The grid\'s run at this launch passes the run mode\'s admission. -/\n'
              f'theorem {safe}.runs :\n    Kernel.admitsRun {at}\n    100000 10000\n'
              f'    Kernel.SepChoice (fun _ _ => 0) = true := by\n  decide +kernel\n\n'
              f'/-- The kernel is safe at this launch, for the admission of the one choice and oracle\n'
              f'`{safe}.runs` is decided at: `Kernel.safe_of_runs`, narrowed. -/\n'
              f'theorem {safe}.safe_at :\n    Kernel.Safe {at}\n    {CHOICE} (fun m => some m.blocks) :=\n'
              f'  Kernel.Safe.narrow\n    (Kernel.safe_of_runs (prog := {a}.prog) (fn := {a}.fn_{i}) 100000 10000 {L}\n'
              f'      [{argT}]\n      {mem}\n      (Witness.mem_bytesIn _ _))\n'
              f'    (by rintro _ _ ⟨rfl, rfl⟩; exact {safe}.runs)\n\n')
    else:
        sh = (f'mojo_safe {safe} :=\n    {a}.prog {a}.fn_{i}{mode}\n  at {L}\n    [{argT}]\n    {mem}\n'
              f'    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)\n\n')
    fuel = '100000 10000' if run else '100000 4' if fam in ('bmm', 'conv') else '512 4'
    body = (sh +
            f'set_option maxHeartbeats 0 in\n'
            f'/-- `@{row["kernel"]}` is sound at this launch, arguments, memory, choice and oracle\n'
            f'for the {fam} spec `{short}` of its blocks (`Kernel.sound_at_runSpec`; m₀ the\n'
            f'launch\'s memory\'s blocks). -/\n'
            f'theorem {name} :\n    Kernel.Sound {at}\n    {CHOICE} (fun m => some m.blocks)\n'
            f'    (fun bs => {spec} bs = true) :=\n'
            f'  Kernel.sound_at_runSpec {safe}.safe_at {fuel} _ (by decide +kernel)\n\n'
            f'/-- info: \'{name}\' depends on axioms: {AXIOMS} -/\n'
            f'#guard_msgs (whitespace := lax) in\n#print axioms {name}\n\n'
            + ('set_option maxHeartbeats 0 in\n' if fam == 'gemv' and GV.get(spec0, (None,) * 9)[8] else '') +
            f'/-- `@{row["kernel"]}` is sound at this launch, arguments, memory, choice and oracle\n'
            f'for TorchLean\'s `{tr[2]}` at `{el[0]}`: the blocks it ends with satisfy\n'
            f'`{short}`, so its destination holds the op of what its source holds\n'
            f'(MojoProof/Kernels/SpecTorch.lean). -/\n'
            f'theorem {tname} :\n    Kernel.Sound {at}\n    {CHOICE} (fun m => some m.blocks)\n'
            f'    (fun bs => {tr[0]}) :=\n'
            f'  {name}{tr[1]}\n\n'
            f'/-- info: \'{tname}\' depends on axioms: {AXIOMS} -/\n'
            f'#guard_msgs (whitespace := lax) in\n#print axioms {tname}\n\n'
            f'/-- The premises of `{tname}` are met at its memory (the output side for a fill: the\n'
            f'destination\'s cells): the cells it reads decode, so some tensors are held there\n'
            f'(`Spec.holds_exists`, `Spec.indices_exists`, MojoProof/Kernels/SpecTorch.lean). -/\n'
            f'theorem {iname} :\n    {tr[3]} :=\n  {tr[4]}\n')
    return f'{name} {tname} {iname}', iname, f'{short}; {tr[2]}', head + imp + body + done.replace('NAME', iname)


def check(path, name, limit=600):
    """`lake env lean` of a file within `limit` seconds: (outcome, reason)."""
    try:
        r = subprocess.run(['lake', 'env', 'lean', path], capture_output=True, text=True,
                           timeout=limit)
    except subprocess.TimeoutExpired:
        return 'failed', f'timeout {limit} s'
    out = r.stdout + r.stderr
    if r.returncode == 0 and f'sound check complete: {name}' in out:
        return 'proved', ''
    err = next((ln for ln in out.splitlines() if 'error' in ln), out.strip()[:200])
    return 'failed', err.replace('\t', ' ')[:300]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('every')
    ap.add_argument('kept')
    ap.add_argument('theorems')
    ap.add_argument('out')
    ap.add_argument('--workers', type=int, default=5)
    ap.add_argument('--only')
    ap.add_argument('--table', default='sound.tsv')
    ap.add_argument('--row-timeout', type=int, default=600)
    ap.add_argument('--carry', action='store_true')
    o = ap.parse_args()
    global CARRY
    CARRY = o.carry
    workers = max(1, min(o.workers, 8))
    os.makedirs(o.out, exist_ok=True)
    kept = os.path.abspath(o.kept)
    rev = subprocess.run([sys.executable, 'scripts/safe_sweep.py', 'revision'],
                         capture_output=True, text=True).stdout.strip().split()[-1:] or ['?']
    lines = open(o.every).read().splitlines()
    cols = lines[0].split('\t')
    rows = [dict(zip(cols, ln.split('\t'))) for ln in lines[1:] if ln.strip()]
    rows = [r for r in rows if r['outcome'] == 'proved' and (not o.only or r['sha256'] == o.only)]
    jobs, fams = [], {}
    for r in rows:
        ir = open(os.path.join(kept, r['file'])).read()
        tp = os.path.join(o.theorems, r['sha256'], r['theorem'] + '.lean')
        tt = open(tp).read() if os.path.exists(tp) else ''
        name, mark, spec, text = theorem_text(r, kept, tt, ir)
        path = os.path.join(os.path.abspath(o.out), r['sha256'] + '.lean')
        if text is not None:
            open(path, 'w').write(text)
        jobs.append((r, name, spec, path if text is not None else None, mark))
        fams[r['sha256']] = family(r['kernel'], r['sha256'], ir)
    res = {}
    with cf.ThreadPoolExecutor(workers) as ex:
        fut = {ex.submit(check, p, mk, o.row_timeout): j for j, (r, n, s, p, mk) in enumerate(jobs) if p}
        for f in cf.as_completed(fut):
            res[fut[f]] = f.result()
            r = jobs[fut[f]][0]
            print(f'{res[fut[f]][0]}\t{r["kernel"]}', flush=True)
    with open(os.path.join(o.out, o.table), 'w') as f:
        f.write('file\tsha256\tkernel\trevision\toutcome\tfamily\ttheorem\treason\n')
        for j, (r, n, s, p, _) in enumerate(jobs):
            out, why = res.get(j, ('failed', s))
            reason = why if out == 'failed' else s
            f.write('\t'.join([r['file'], r['sha256'], r['kernel'], rev[0], out,
                               fams[r['sha256']], n or '', reason]) + '\n')
    fam = {}
    for j, (r, n, s, p, _) in enumerate(jobs):
        key = (fams[r['sha256']], res.get(j, ('failed',))[0])
        fam[key] = fam.get(key, 0) + 1
    for (fm, out), c in sorted(fam.items()):
        print(f'{fm}\t{out}\t{c}')


if __name__ == '__main__':
    main()
