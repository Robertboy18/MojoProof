#!/usr/bin/env python3
"""The sweep's Sound step: for every row of a searched table proved Safe at every launch, the
kernel's op family, a generated `Kernel.Sound` theorem at a value spec, and its check.

  sweep_sound.py <every.tsv> <kept-dir> <theorems-dir> <out-dir> [--workers N] [--only SHA]
                 [--table NAME]

reads <every.tsv> (the columns of searched.tsv: file, sha256, kernel, revision, outcome, reason,
theorem, ...), takes its rows whose outcome is `proved`, and for each:

* classifies the kernel's family (`family`): `add` for the IR of tests/corpus/vadd (by its
  digest), by the kernel's name `copy` (the FCRS to KRSC filter
  transpose, `cudnn_filter_fcrs_to_krsc` at every vector width, and conv3d's
  `conv3d_transpose_qrscf_to_nk`, the same transpose at the static channels and taps of its
  IR's index arithmetic, `qrscf`),
  `gather` (`repeat_interleave`'s emit kernel), `fill`
  (`set_buf`, `cumsum_row_chain_clear`), and by its IR `elem` (`elem_op`: no `phi`, no call but
  intrinsics, one binary `fadd`, `fsub`, `fmul` or `fdiv` of a float type, two loads and one
  store of it; `naive_reduce`'s in-place `a[i] += b[i]`, `inplace`, with its grid-stride loop), and by its name `sum`
  (`cumsum_serial_total` at `float32`, `float64`, `int32`, `int64`, `bfloat16`, `float16`, `int8`
  and `uint16` without reversal, `False`: one thread adds the source's cells in index order into
  the destination's cell 0, a narrow source's cells each widened first, `fpext` to `float`,
  `sext` or `zext` to `i32`) and `sumrev` (the same with
  reversal, `True`: the cells in reverse order, step `k` reading cell `n - 1 - k`); any other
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
  of the sweep theorem's arguments (the count 4, shape `[1, 4, 1]`) and the mode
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
  its reversal for `sumrev`, by `Kernel.Sound.foldl`, `Kernel.Sound.foldlRev`), by
  `Kernel.Sound.transpose`, `Kernel.Sound.select`, `Kernel.Sound.full`,
  `Kernel.Sound.zipWith`, `Kernel.Sound.sum`, `Kernel.Sound.sumRev`; both with their axioms pinned by `#guard_msgs`; and `input_<kernel>`,
  the non-vacuity of `torch_<kernel>`'s premises at the row's memory: the cells it reads (the
  source, the index block, both sources; for a fill the destination's, the output side) decode,
  so some tensors are held there (`Spec.holds_exists`, `Spec.indices_exists`,
  MojoProof/Kernels/SpecTorch.lean, the cells decided by the kernel). A row whose element type has no TorchLean reading is `failed`. The `add` row's IR is `Kernels.vadd`'s
  (tests/corpus/vadd/, MojoProof/Kernels/Vadd.lean): its file proves the imported program
  equal to `Kernels.vadd.prog` by `rfl`, so `vadd.correct`, Sound
  at every valid launch against TorchLean's add, is its theorem;
* checks the file with `lake env lean` from the current directory (the tree), at most N workers
  (default 5, at most 8), each with a timeout of 600 s;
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
import os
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


def family(kernel, sha='', ir=''):
    """The op family of a kernel: `add` for the IR of tests/corpus/vadd (by its digest), by its
    name for the copy, gather and fill kernels, `elem` for an elementwise IR (`elem_op`)."""
    if sha == VADD_SHA:
        return 'add'
    if 'fcrs_to_krsc' in kernel or 'qrscf_to_nk' in kernel:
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
    if sty in FLOATS and ty in FLOATS and re.search(rf'= fpext {sty} %\d+ to {ty}\b', ir):
        return f'Model.cast FloatTy.{sty}.fmt FloatTy.{ty}.fmt a'
    m = re.search(rf'= (sext|zext) {sty} %\d+ to {ty}\b', ir)
    if m and ty.startswith('i'):
        return f'a.{"signExtend" if m.group(1) == "sext" else "setWidth"} {ty[1:]}'
    return None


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


def qrscf(ir):
    """The channels `C` and taps `RS` of a conv3d `qrscf_to_nk` kernel's IR: thread `i` below its
    guard `icmp sge i64 %i, N` reads input cell `i % C * RS + i / C`, `C` its first
    `udiv i64 %i, C` and `RS = N / C`; None when the IR has not that shape."""
    g = re.search(r'icmp sge i64 %\d+, (\d+)', ir)
    c = re.search(r'udiv i64 %\d+, (\d+)', ir)
    if not g or not c or int(g.group(1)) % int(c.group(1)):
        return None
    return int(c.group(1)), int(g.group(1)) // int(c.group(1))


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
    head = ('import MojoProof.Kernels.SafeCmd\nimport MojoProof.Kernels.Witness\n'
            'import MojoProof.Kernels.SpecTorch\n'
            + ('import MojoProof.Kernels.SpecElem\n' if fam in ('elem', 'sum', 'sumrev') else '')
            + ('import MojoProof.Kernels.SpecFold\n' if fam in ('sum', 'sumrev') else '')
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
    if fam == 'none':
        return None, None, 'no family: the kernel is none of copy, gather, fill, add, elem, sum, sumrev', None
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
    p = parse_safe(thm_text)
    if p is None:
        return None, None, 'the sweep theorem has no mojo_safe command read', None
    _, i, items, ro, mode = p
    wt = witness(fam, row['kernel'], w, ir, a)
    if wt is None:
        return None, None, "no witness: the IR has not the family's index shape", None
    L, scal, bufs, spec = wt
    if fam in ('sum', 'sumrev'):   # the whole argument list, at the sweep theorem's shape
        if norm_ints(items) != norm_ints(scal):
            return None, None, 'the arguments have not the shape of cumsum_serial_total\'s', None
        args, mode = scal, re.sub(r'walk \d+', f'walk {sum_fuel(ir)}', mode)
    else:
        args = with_scalars(items, scal)
    if args is None:
        return None, None, f'the kernel has not {len(scal)} integer scalars', None
    argT = ',\n     '.join(args)
    mem = (f'(Witness.mem {a}.prog.layout\n      [' + ',\n       '.join(bufs) + ']'
           + (f'\n      {ro}' if ro else '') + ')')
    el = element(store_type(ir))
    tr = torch(fam, spec, el, a, mem) if el else None
    short, spec = spec.replace(' MEM0', ' m₀'), spec.replace('MEM0', f'{mem}.blocks')
    if tr is None:
        return None, None, f'no TorchLean relation for the {fam} spec at {store_type(ir)}', None
    safe, name, tname, iname = f'safe_{k}', f'sound_{k}', f'torch_{k}', f'input_{k}'
    at = f'{a}.prog {a}.fn_{i} {L}\n    [{argT}]\n    {mem}'
    body = (f'mojo_safe {safe} :=\n    {a}.prog {a}.fn_{i}{mode}\n  at {L}\n    [{argT}]\n    {mem}\n'
            f'    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)\n\n'
            f'set_option maxHeartbeats 0 in\n'
            f'/-- `@{row["kernel"]}` is sound at this launch, arguments, memory, choice and oracle\n'
            f'for the {fam} spec `{short}` of its blocks (`Kernel.sound_at_runSpec`; m₀ the\n'
            f'launch\'s memory\'s blocks). -/\n'
            f'theorem {name} :\n    Kernel.Sound {at}\n    {CHOICE} (fun m => some m.blocks)\n'
            f'    (fun bs => {spec} bs = true) :=\n'
            f'  Kernel.sound_at_runSpec {safe}.safe_at 512 4 _ (by decide +kernel)\n\n'
            f'/-- info: \'{name}\' depends on axioms: {AXIOMS} -/\n'
            f'#guard_msgs (whitespace := lax) in\n#print axioms {name}\n\n'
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


def check(path, name):
    """`lake env lean` of a file: (outcome, reason)."""
    try:
        r = subprocess.run(['lake', 'env', 'lean', path], capture_output=True, text=True,
                           timeout=600)
    except subprocess.TimeoutExpired:
        return 'failed', 'timeout 600 s'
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
    o = ap.parse_args()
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
        fut = {ex.submit(check, p, mk): j for j, (r, n, s, p, mk) in enumerate(jobs) if p}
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
