"""The self-test's checks of the witness step (sweep_witness.py): the launch read from a Mojo
source (`witness_of`, `witness_row`), a value it cannot evaluate unresolved with the expression
named, the outcome of a theorem file's check (`outcome`), and proofs.tsv read back (`proofs`) and
applied to the attempt's rows (`applied`). Parts as safe_sweep_test.py's docstring says."""
import re
import pathlib
import shutil
import subprocess
import tempfile

import sweep_graph
import sweep_complete
import sweep_witness as W

# the import of the pinned standard library's `ceildiv` (`W.std_name`), after a fixture's code:
# its lines keep their numbers
STD_MATH = 'from std.math import ceildiv\n'
# the example's own launch, as max/examples/gpu-functions/vector_addition.mojo writes it (its
# import of ceildiv after the code)
VADD = '''from max.gpu.host import DeviceContext
comptime float_dtype = DType.float32
comptime VECTOR_WIDTH = 10
comptime BLOCK_SIZE = 5
comptime layout = row_major[VECTOR_WIDTH]()

def main(ctx: DeviceContext):
    var lhs_buffer = ctx.enqueue_create_buffer[float_dtype](VECTOR_WIDTH)
    var rhs_buffer = ctx.enqueue_create_buffer[float_dtype](VECTOR_WIDTH)
    var out_buffer = ctx.enqueue_create_buffer[float_dtype](VECTOR_WIDTH)
    var lhs_tensor = TileTensor(lhs_buffer, layout)
    var rhs_tensor = TileTensor(rhs_buffer, layout)
    var out_tensor = TileTensor(out_buffer, layout)
    var grid_dim = ceildiv(VECTOR_WIDTH, BLOCK_SIZE)  # two blocks
    ctx.enqueue_function[vector_addition](
        lhs_tensor,
        rhs_tensor,
        out_tensor,
        VECTOR_WIDTH,
        grid_dim=grid_dim,
        block_dim=BLOCK_SIZE,
    )
''' + STD_MATH

# a launcher that binds `kernel` in two branches, a runtime row-major tensor, a cast
ALIAS = '''from max.gpu.host import DeviceContext, Dim
def run(ctx: DeviceContext):
    comptime n = 64
    if flag:
        comptime kernel = other_kernel
        ctx.enqueue_function[kernel](x, grid_dim=1, block_dim=1)
    comptime kernel = step[DType.int64]
    var buf = ctx.enqueue_create_buffer[DType.int64](n * 2)
    var t = TileTensor(buf, row_major(n * 2))
    ctx.enqueue_function[kernel](t, Int32(n // 2), grid_dim=(n // 32, 2), block_dim=Dim(32))
'''

# a TileTensor's reshape view: the allocation's 24 cells under a runtime row-major layout
RESHAPE = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    var b = ctx.enqueue_create_buffer[DType.float32](24)
    var t = TileTensor(b, row_major(24))
    var v = t.reshape(row_major((Int(2), Int(3), Int(4))))
    ctx.enqueue_function[k](v, grid_dim=1, block_dim=24)
'''

# a launcher's parameter and another function's local of its name (`n = 5` in `other`, the call's
# `32`): the launch is at the call's 32
SCOPE = '''from max.gpu.host import DeviceContext
def other():
    var n = 5
    print(n)

def launch(ctx: DeviceContext, n: Int):
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)

def main(ctx: DeviceContext):
    launch(ctx, 32)
'''

# a launch spelled only inside a docstring
STR = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    """An example:

        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=1024)
    """
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
'''

# a cast to Int32 in intermediate arithmetic whose value is outside Int32's range
NARROW = '''from max.gpu.host import DeviceContext
comptime n = 65536
def main(ctx: DeviceContext):
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    var m = Int32(n * n) // 65536
    ctx.enqueue_function[k](buf, m, grid_dim=1, block_dim=Int(Int32(n * n) // 16777216))
'''

# views of one allocation at offset 0 (an origin cast of a pointer, a tensor's pointer by a
# `_raw` helper the self-test pins as the view helper's definition, `RAW_DEF`)
RAW_DEF = '''from max.gpu.host import DeviceContext
def _raw[dtype: DType](t: TileTensor[dtype, ...]) -> UnsafePointer[Scalar[dtype]]:
    return t.ptr
'''
VIEWS = RAW_DEF + '''
def main(ctx: DeviceContext):
    var a = ctx.enqueue_create_buffer[DType.int32](16)
    var b = ctx.enqueue_create_buffer[DType.int32](16)
    var ta = TileTensor(a, row_major(16))
    ctx.enqueue_function[k](_raw(ta).as_imm().as_unsafe_any_origin(), b.unsafe_ptr().as_imm(),
                            grid_dim=1, block_dim=16)
'''
# a write after the binding (`<<=`, a `mut` parameter) and a recursive launcher (its launch at
# the inner call's 16 not followed)
SHIFT = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    var n: Int = 4
    n <<= 1
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
MUT = '''from max.gpu.host import DeviceContext
def grow(mut n: Int):
    n *= 2

def main(ctx: DeviceContext):
    var n = 16
    grow(n)
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
REC = '''from max.gpu.host import DeviceContext
def launch(ctx: DeviceContext, n: Int):
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
    if n > 16:
        launch(ctx, n // 2)

def main(ctx: DeviceContext):
    launch(ctx, 32)
'''
# a view in another dtype: four UInt64 cells (32 bytes) viewed as a uint8 sub-buffer of 4
WIDE = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    var b = ctx.enqueue_create_buffer[DType.uint64](4)
    var v = b.create_sub_buffer[DType.uint8](0, 4)
    ctx.enqueue_function[k](v, grid_dim=1, block_dim=4)
'''

# a library launcher whose parameters the test's call binds
LIB = '''from max.gpu.host import DeviceContext
def launcher(x: TileTensor, n: Int, ctx: DeviceContext):
    ctx.enqueue_function[k](x.as_imm(), Int32(n), grid_dim=ceildiv(n, 4), block_dim=4)
''' + STD_MATH
# stand-ins for the pinned files of the names the layout reading recognizes (`W.PINNED_NAMES`)
# and for the layout package that re-exports them, which a fixture's import of them
# (`LAYOUT_IMPORT`, after its code) reaches; `pinned_names` pins the names to them
LAYOUT_FILES = (
    ('from .layout import row_major\nfrom .tile_tensor import TileTensor\nfrom .coord import Idx\n',
     'max/kernels/src/layout/__init__.mojo'),
    ('def row_major(n: Int) -> Int:\n    return n\n', 'max/kernels/src/layout/layout.mojo'),
    ('struct TileTensor:\n    pass\n', 'max/kernels/src/layout/tile_tensor.mojo'),
    ('struct Idx:\n    pass\n', 'max/kernels/src/layout/coord.mojo'))
LAYOUT = ('TileTensor', 'row_major', 'Idx')
LAYOUT_IMPORT = f'\nfrom layout import {", ".join(LAYOUT)}\n'
# the test's import of LIB's launcher (a.mojo; `l` where the library file is l.mojo): each call
# of a launcher is followed only where it binds to it (`Src.sites`)
LAUNCHER_IMPORT = 'from a import launcher\n'

TEST = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    var buf = ctx.enqueue_create_buffer[DType.float32](12)
    launcher(TileTensor(buf, row_major(12)), 12, ctx)
''' + LAYOUT_IMPORT + LAUNCHER_IMPORT

# the kernels' definitions a row's witness is read from (its path and line): `vector_addition`
# after VADD's launcher, `k` after LIB's
VSRC = VADD + '\ndef vector_addition():\n    pass\n' + LAYOUT_IMPORT
VLINE = str(VSRC.split('\n').index('def vector_addition():') + 1)
# order.tsv's row of t.mojo, its `own` cell: main launches the test's own vector_addition (a chain
# from the test's entry, `chain_files`), on a sure edge, its definition's line and offset in VSRC
OWN_ROW = (f'0\tt.mojo\tvector_addition:{VLINE}:{VSRC.index("def vector_addition():")}\n')
LSRC = LIB + '\ndef k():\n    pass\n'
LLINE = str(LSRC.split('\n').index('def k():') + 1)

# two names swapped by a tuple assignment after their declarations: `block_dim=n` is not n's 4
SWAP = '''from max.gpu.host import DeviceContext
def main(ctx: DeviceContext):
    var n: Int = 4
    var m: Int = 8
    n, m = m, n
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
# a user object's method of a pinned method's name that takes its argument `mut`
USER = '''from max.gpu.host import DeviceContext
struct Other:
    def enqueue_copy(self, mut n: Int):
        n = 1024

def main(ctx: DeviceContext):
    var other = Other()
    var n: Int = 4
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    other.enqueue_copy(n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
# a dtype name that shadows its builtin spelling
DTYPE = '''from max.gpu.host import DeviceContext
comptime float64 = DType.uint8
def main(ctx: DeviceContext):
    var fake = Fake()
    var buf = ctx.enqueue_create_buffer[float64](4)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)
'''


# the lines of the methods of `W.INT_METHODS` in the pinned simd.mojo, in its order
INT_LINES = (1229, 1245, 1261, 1277, 1293, 1321, 1475, 1485, 1507, 1529, 1551, 1569, 1608, 1623,
             1636, 1652, 1668, 1684, 1978, 1991, 2004, 2017, 2047, 2073, 2091, 2109, 2127, 2143,
             2199)
# a synthetic stand-in for the pinned library's two structs, written by hand in the grammar the
# reader reads (`W.overloads`), not copied from the pinned files: each method the step reads, at the
# line of its `def` there, with the facts the table records as those definitions give them (its
# parameters' names, their conventions, a `*` before a variadic one, the ones after it keyword
# only, an `out` one), its types neutral letters or none, no trait list, no body or docstring;
# some types and compile-time lists with brackets, `=`, commas and a nested `def(...)` and one
# header across lines, as the parser meets them; after each struct, another top-level struct with a
# method of a read name (not the pinned type's). The derivation at the pinned files themselves is
# checked at each run by their digests (`W.PINNED_SRC`), and its table was compared once with the
# hand table `TABLE` (s95b-derive-tip: equal). `pinned_text` writes a file of it
PINNED_DEFS = {
    'DeviceContext': (
        (449, 'struct DeviceContext:'),
        (995, '    def synchronize(self):'),
        (1581, '    def enqueue_create_buffer(self, size) -> R:'),
        (1633, '    def enqueue_create_host_buffer(self, size) -> R:'),
        (1728, '    def enqueue_copy[T](self, dst_ptr: P[m=1, A], src_ptr: P[m=0, A], size):'),
        (1755, '    def enqueue_copy[T](self, dst_buf, src_ptr):'),
        (1785, '    def enqueue_copy[T](self, dst_buf, src_ptr):'),
        (1815, '    def enqueue_copy[T](self, dst_ptr, src_buf):'),
        (1844, '    def enqueue_copy[T](self, dst_buf, src_buf):'),
        (1877, '    def enqueue_copy[T](self, dst_buf, src_buf):'),
        (1906, '    def enqueue_copy[T](self, dst_buf, src_buf):'),
        (1937, '    def enqueue_copy[T](self, dst_buf, src_buf):'),
        (1966, '    def enqueue_copy[T](self, dst_ptr, src_buf):'),
        (1995, '    def enqueue_copy[T](self, dst_buf, src: S[m=0, A]):'),
        (2024, '    def enqueue_copy[T](self, dst_buf, src: S[m=0, A]):'),
        (2051, '    def enqueue_copy[T](self, dst: S[m=1, A], src_buf):'),
        (2081, '    def enqueue_copy[T](self, dst: S[m=1, A], src_buf):'),
        (2138, '    def enqueue_memset[T](self, dst, val):'),
        (2164, '    def enqueue_memset[T](self, dst, val):'),
        (2190, '    def enqueue_cpu_range[F](self, n):'),
        (2240, '    def enqueue_cpu_function[F](self):'),
        (2265, '    def compile_function[F, //, f: F](self) -> R:'),
        (2360, '    def compile_closure[F](self, f) -> R:'),
        (2393, '    def load_function[F](self, name) -> R:'),
        (2443, '    def enqueue_function[*Ts](self, f, *args: *Ts, grid_dim, block_dim, cluster_dim'
               ' = None, shared_mem_bytes = None, var attributes = [], var constant_memory = [],'
               ' location = None):'),
        (2544, '    def enqueue_function[*Ts](self, f: F[t=1, A], *args: *Ts, grid_dim, block_dim,'
               ' cluster_dim = None, shared_mem_bytes = None, var attributes: L[A] = [], var'
               ' constant_memory: L[A] = [], location = None):'),
        (2644, '    def enqueue_function[C, //, *Ts](self, execution_config: C, f, *args: *Ts,'
               ' location = None):'),
        (2703, '    def enqueue_function[\n'
               '        A, H, //, g: def(*a: *A) -> None, *Es, s: S = "", d: D = False\n'
               '    ](\n'
               '        self,\n'
               '        *encoded_args: *Es,\n'
               '        host_args: T[*H] = (),\n'
               '        grid_dim,\n'
               '        block_dim,\n'
               '        cluster_dim = None,\n'
               '        shared_mem_bytes = None,\n'
               '        var attributes = [],\n'
               '        var constant_memory = [],\n'
               '        func_attribute = None,\n'
               '        location = None,\n'
               '    ):'),
        (2839, '    def enqueue_function[A, C, H, //, g: def(*a: *A) -> None, *Es](self,'
               ' *encoded_args: *Es, execution_config: C, host_args = (), location = None):'),
        (2963, '    def enqueue_closure[F](self, f, grid_dim, block_dim):'),
        (3009, '    def enqueue_closure[F](self, f, grid_dim, block_dim, location = None):'),
        (3148, '    def enqueue_closure[F](self, f, execution_config, location = None):'),
        (3248, '    def _enqueue_closure_hal[F](self, f, grid_dim, block_dim):'),
        (3279, '    def enqueue_closure[F](self, f, *args, grid_dim, block_dim):'),
        (3401, 'struct _Other:'),
        (3402, '    def synchronize(mut self):'),
    ),
    'DeviceBuffer': (
        (118, 'struct DeviceBuffer[T]:'),
        (370, '    def __len__(self):'),
        (391, '    def create_sub_buffer[V](self, offset, size) -> R:'),
        (439, '    def unsafe_ptr[o](ref[o] self) -> R:'),
        (507, '    def context(self) -> R:'),
        (522, '    def take_ptr(var self) -> R:'),
        (548, '    def enqueue_copy_to(self, dst):'),
        (564, '    def enqueue_copy_to(self, dst):'),
        (580, '    def enqueue_copy_to(self, dst_ptr: P[m=1, A]):'),
        (593, '    def enqueue_copy_from(self, src):'),
        (609, '    def enqueue_copy_from(self, src):'),
        (624, '    def enqueue_copy_from(self, src_ptr: P[m=0, A]):'),
        (641, '    def enqueue_copy_from(self, src: S[m=0, A]):'),
        (654, '    def enqueue_copy_to(self, dst: S[m=1, A]):'),
        (667, '    def enqueue_fill(self, val):'),
        (725, '    def take_handle(deinit self) -> R:'),
        (854, '    def map_to_host(self, out mapped_buffer: M):'),
        (901, 'struct _Other:'),
        (902, '    def take_ptr(self):'),
    ),
    'HostBuffer': (
        (73, 'struct HostBuffer[T](\n    A,\n):'),
        (211, '    def __getitem__(self, idx) -> R:'),
        (229, '    def __setitem__(self, idx, val):'),
        (245, '    def __len__(self) -> R:'),
        (265, '    def unsafe_ptr(self) -> R:'),
        (281, '    def as_span[o](ref[o] self) -> R:'),
        (520, 'struct _Other:'),
        (521, '    def as_span(self):'),
    ),
    # the files of `W.PINNED_INT` (`W.int_table`): `Scalar` across lines with its MLIR attribute in
    # backquotes (a `#` inside), `Int`, and `struct SIMD` with its header across lines, each method
    # of `W.INT_METHODS` at its line, then another struct's; `IntLiteral` under its decorator
    'std.simd': (
        (105, 'comptime Scalar = SIMD[\n    _, length=__mlir_attr[`#lit.struct<{_mlir_value = 1}>'
              ' : `, SIMDLength]\n]'),
        (110, 'comptime Int = Scalar[DType.int]'),
        (548, 'struct SIMD[T, L](\n    A,\n    B,\n):'),
        *((ln, f'    def {m}(self{", rhs" if m not in ("__neg__", "__bool__") else ""}) -> '
               f'{"Self" if m in W.INT_SELF + W.INT_REFLECTED else "R"}:')
          for ln, m in zip(INT_LINES, W.INT_METHODS)),
        (4400, 'struct _Other:'),
        (4401, '    def __add__(mut self, rhs):'),
    ),
    'std.builtin.int_literal': (
        (18, '@__nonmaterializable(Int)'),
        (19, 'struct IntLiteral[v: `!pop.int_literal`](\n    A,\n):'),
        (22, '    def __add__(self, rhs) -> R:'),
    ),
}

# the reader's table at the pinned files (`W.PINNED`), as the step read them by hand before it
# derived it (each overload's line and its parameters)
TABLE = {
    'DeviceContext': {
        'enqueue_create_buffer': ('1581 self size',),
        'enqueue_create_host_buffer': ('1633 self size',),
        'enqueue_copy': ('1728 self dst_ptr src_ptr size', '1755 self dst_buf src_ptr',
                         '1785 self dst_buf src_ptr', '1815 self dst_ptr src_buf',
                         '1844 self dst_buf src_buf', '1877 self dst_buf src_buf',
                         '1906 self dst_buf src_buf', '1937 self dst_buf src_buf',
                         '1966 self dst_ptr src_buf', '1995 self dst_buf src',
                         '2024 self dst_buf src', '2051 self dst src_buf', '2081 self dst src_buf'),
        'enqueue_memset': ('2138 self dst val', '2164 self dst val'),
        'enqueue_function': tuple(
            f'{ln} self {h} *args grid_dim= block_dim= cluster_dim= shared_mem_bytes= '
            'var attributes= var constant_memory= location=' for ln, h in ((2443, 'f'),
                                                                           (2544, 'f'))) + (
            '2644 self execution_config f *args location=',
            '2703 self *encoded_args host_args= grid_dim= block_dim= cluster_dim= '
            'shared_mem_bytes= var attributes= var constant_memory= func_attribute= location=',
            '2839 self *encoded_args execution_config= host_args= location='),
        'synchronize': ('995 self',),
    },
    'HostBuffer': {
        '__getitem__': ('211 self idx',), '__setitem__': ('229 self idx val',),
        '__len__': ('245 self',), 'unsafe_ptr': ('265 self',), 'as_span': ('281 ref self',),
    },
    'Int': {m: (f'{ln} self{" rhs" if m not in ("__neg__", "__bool__") else ""}',)
            for ln, m in zip(INT_LINES, W.INT_METHODS)},
    'DeviceBuffer': {
        '__len__': ('370 self',),
        'create_sub_buffer': ('391 self offset size',),
        'unsafe_ptr': ('439 ref self',),
        'context': ('507 self',),
        'take_ptr': ('522 var self',),
        'enqueue_copy_to': ('548 self dst', '564 self dst', '580 self dst_ptr', '654 self dst'),
        'enqueue_copy_from': ('593 self src', '609 self src', '624 self src_ptr', '641 self src'),
        'enqueue_fill': ('667 self val',),
        'take_handle': ('725 deinit self',),
        'map_to_host': ('854 self',),
    },
}


def pinned_text(ty: str) -> str:
    """The file of `PINNED_DEFS[ty]`: each entry at its line, a body after each definition."""
    lines: list[str] = []
    for ln, h in PINNED_DEFS[ty]:
        assert len(lines) < ln, (ty, ln)
        lines += [''] * (ln - 1 - len(lines)) + h.split('\n') + (
            ['        pass'] if 'def ' in h else [])
    return '\n'.join(lines) + '\n'


def reexport_text(mod: str) -> str:
    """A stand-in for the pinned module `mod` (`W.PINNED_FROM`), written by hand in the form of
    the pinned ones: an import of another name, then each type imported from its file's module by
    a parenthesized list across lines (after `@__doc_inline` in the second module), then a
    function."""
    deco = '@__doc_inline\n' if mod.endswith('device_context') else ''
    return 'from .info import default_accelerator\n\n' + ''.join(
        f'{deco}from {W.module_of(W.PINNED_SRC[ty][0])} import (\n    {ty},\n)\n\n'
        for ty in ('DeviceContext', 'DeviceBuffer', 'HostBuffer')) + '\ndef other():\n    pass\n'


# the attribute of each member of `W.WIDTH` in the pinned dtype.mojo (`dtype_text`)
DTYPE_CONSTANT = {'bool': 'bool', 'int8': 'si8', 'uint8': 'ui8', 'int16': 'si16', 'uint16': 'ui16',
                  'float16': 'f16', 'bfloat16': 'bf16', 'int32': 'si32', 'uint32': 'ui32',
                  'float32': 'f32', 'int64': 'si64', 'uint64': 'ui64', 'float64': 'f64',
                  'int': 'index', 'uint': 'uindex'}


def dtype_text(key: str) -> str:
    """A stand-in of the pinned file of `W.PINNED_DTYPE`'s `key`: the prelude's import of DType,
    or dtype.mojo's `struct DType` (its header across lines) with a member of each name of
    `DTYPE_CONSTANT` in the pinned file's form, then one of a width the step does not read."""
    if key == 'std.prelude':
        return ('# the prelude\nfrom std.builtin.dtype import DType\n'
                'from std.builtin.int import Indexer, Intable\nfrom std.io.io import input, print\n'
                'from std.builtin.range import range\n'
                'from std.simd import (\n    SIMD,\n' +
                ''.join(f'    {n},\n' for n, m in W.STD_PRELUDE.items() if m == 'std.simd') + ')\n')
    return ('struct DType(\n    Equatable,\n):\n    var _mlir_value: Int\n\n' + ''.join(
        f'    comptime {n} = DType(\n        mlir_value=__mlir_attr.`#kgen.dtype.constant<{c}> : '
        '!kgen.dtype`\n    )\n' for n, c in {**DTYPE_CONSTANT, 'uint4': 'ui4'}.items()) +
        '\n    fn is_integral(self) -> Bool:\n        return True\n')


def std_text(key: str) -> str:
    """A stand-in of the pinned file of `W.PINNED_STD`'s `key`, in the pinned one's form:
    std.math's __init__.mojo (imports of other names, then `ceildiv` in a parenthesized list
    from `.math`), math.mojo (an import, then the two top-level definitions of ceildiv),
    range.mojo (imports, then two top-level definitions of range, the second's header across
    lines), std.random's __init__.mojo (`rand` and `seed` in a list from `.random`) or
    random.mojo (an import in its docstring, then the definitions of seed and of rand)."""
    if key == 'std.random':
        return ('from .random import (\n    rand,\n    randint,\n    seed,\n)\n'
                'from .philox import Random\n')
    if key == 'std.random.random':
        return ('"""from std.random import seed"""\nfrom std.time import perf_counter_ns\n\n\n'
                'def seed():\n    seed(perf_counter_ns())\n\n\ndef seed(a: Int):\n    pass\n'
                '\n\ndef rand[\n    dtype: DType\n](span: MutSpan[Scalar[dtype], _], /, *, min: '
                'Float64 = 0.0):\n    pass\n')
    if key == 'std.math':
        return ('from std.utils.numerics import inf, nan\n\nfrom .constants import e, pi\n\n'
                'from .math import (\n    align_down,\n    ceildiv,\n    floor,\n)\n')
    if key == 'std.builtin.range':
        return ('from std.math import ceil, ceildiv, fma\nfrom std.sys.info import size_of\n\n\n'
                '@inline(.always)\ndef range[T: Indexer, //](end: T) -> _ZeroStartingRange[.int]:\n'
                '    return _ZeroStartingRange(end)\n\n\n@inline(.always)\ndef range[\n'
                '    dtype: DType, //\n](\n    start: Scalar[dtype], end: Scalar[dtype], step: '
                'Scalar[dtype]\n) -> _StridedRange[dtype]:\n    return _StridedRange(start, end, '
                'step)\n')
    return ('from std.sys import bit_width_of\n\n\n@inline(.always)\n'
            'def ceildiv[T: CeilDivable, //](numerator: T, denominator: T) -> T:\n'
            '    return numerator.__ceildiv__(denominator)\n\n\n@always_inline("builtin")\n'
            'def ceildiv(\n    numerator: IntLiteral, denominator: IntLiteral\n'
            ') -> type_of(numerator.__ceildiv__(denominator)):\n    return {}\n')


# a stand-in for the pinned file that defines `Dim` (`W.PINNED_DIM`), which the table checks by
# its digest only
DIM_TEXT = 'struct Dim:\n    pass\n'


def pinned_lib(root: pathlib.Path, edit=None) -> dict[str, tuple[str, str]]:
    """The files of `pinned_text` under library `root` at `W.PINNED_SRC`'s and `W.PINNED_INT`'s
    paths, the two modules of `reexport_text` at `W.PINNED_FROM`'s, `DIM_TEXT` at `W.PINNED_DIM`'s,
    the two of `dtype_text` at `W.PINNED_DTYPE`'s and the two of `std_text` at `W.PINNED_STD`'s
    (`edit(key, text)` changing one first), and their pins: each type's and module's path and the
    SHA-256 of its file."""
    pins = {}
    for ty, (rel, _) in {**W.PINNED_SRC, **W.PINNED_INT, **W.PINNED_FROM, **W.PINNED_DIM,
                         **W.PINNED_DTYPE, **W.PINNED_STD}.items():
        b = (edit or (lambda _, x: x))(
            ty, pinned_text(ty) if ty in W.PINNED_SRC or ty in W.PINNED_INT else
            DIM_TEXT if ty in W.PINNED_DIM else
            dtype_text(ty) if ty in W.PINNED_DTYPE else std_text(ty) if ty in W.PINNED_STD else
            reexport_text(ty)).encode()
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_bytes(b)
        pins[ty] = (rel, W.hashlib.sha256(b).hexdigest())
    return pins


def pinned_reads(lib: pathlib.Path, pins: dict[str, tuple[str, str]]) -> str:
    """order.tsv's `# read` lines of the files of `pinned_lib` under the library tree's roots
    (`lib`, `pins`), as the order step records them (its graph reads `from max.gpu.host import
    ...` through them): the witness reads each one it opens to bind a pinned name only by
    order.tsv's record of it."""
    return ''.join(f'# read\t{rel}\t{d}\t{lib}/{rel}\n' for rel, d in pins.values()
                   if sweep_graph.in_roots(rel))


def fixture_table() -> dict[str, dict[str, tuple[str, ...]]]:
    """The table `W.overloads` derives from `pinned_text`: each type of `W.PINNED_SRC`'s, and
    `Int`'s from the stand-in of the pinned SIMD (`W.int_table`)."""
    return {**{ty: W.overloads(pinned_text(ty), ty, W.PINNED_METHODS[ty], rel)
               for ty, (rel, _) in W.PINNED_SRC.items()},
            'Int': W.overloads(pinned_text('std.simd'), 'SIMD', W.INT_METHODS,
                               W.PINNED_INT['std.simd'][0])}


def layout_lib(lib: pathlib.Path) -> str:
    """The stand-ins of `LAYOUT_FILES` written under the library root `lib` (at the paths
    `pinned_names` pins); order.tsv's `# read` lines of them."""
    for t, rel in LAYOUT_FILES:
        (lib / rel).parent.mkdir(parents=True, exist_ok=True)
        (lib / rel).write_text(t)
    return ''.join(f'# read\t{rel}\t{W.sha(t)}\t-\n' for t, rel in LAYOUT_FILES)


def layout_read(*names: str) -> list[str]:
    """What a witness's list of the files it read records for the import of the layout names
    `names` (`LAYOUT_IMPORT`) it resolves, in that order: the module's file probed in the test's
    directory and then under the library's prefix (absent, `-`), the package's `__init__.mojo`,
    then each name's stand-in (`layout_lib`)."""
    at = {re.match(r'\w+ (\w+)', t).group(1): (rel, W.sha(t)) for t, rel in LAYOUT_FILES[1:]}
    return (['layout.mojo=-', 'layout/__init__.mojo=-', 'max/kernels/src/layout.mojo=-',
             f'{LAYOUT_FILES[0][1]}={W.sha(LAYOUT_FILES[0][0])}'] +
            [f'{at[n][0]}={at[n][1]}' for n in names])


# the library tree's roots, where a module of no file beside its importer is looked for
ROOTS = ('max/kernels/src', 'max/kernels/src/graph_compiler', 'max/mojo', 'Mojo/stdlib')


def closure_read(test_dir: bool = True) -> list[str]:
    """What a witness's list of the files it read records last, for the import closure of a test
    of `LAYOUT_IMPORT` and std.math's ceildiv (`import_closure`, read since the test's calls of
    DeviceContext's methods are calls the graph does not resolve, `Graph.blind_calls`): the names
    its files import looked for as modules where a `from` import's name reaches one
    (`Graph.from_files`: layout's TileTensor, row_major and Idx as submodules of the package
    layout, in its directory; ceildiv of std.math, a module of no file, under each root, in the
    test's directory too with `test_dir`), absent, then the one file of the closure the chain did
    not read, coord.mojo (layout/__init__.mojo's `from .coord import Idx`)."""
    return (probed('layout.TileTensor', 'max/kernels/src') +
            probed('layout.row_major', 'max/kernels/src') +
            probed('layout.Idx', 'max/kernels/src') +
            probed('std.math.ceildiv', *(('',) if test_dir else ()), *ROOTS) +
            [f'{LAYOUT_FILES[3][1]}={W.sha(LAYOUT_FILES[3][0])}'])


def unordered(r: tuple[str, list[str]]) -> tuple[str, list[str]]:
    """A `witness_row` result with its list of reads sorted: their order follows how the row's
    file set is built (the test's files, its import closure, then each file the resolver opens),
    and every reader of the list takes it as a set (`sweep_proofs`)."""
    return r[0], sorted(r[1])


def candidate(fn: str, path: str, line: str, test: str = 't.mojo',
              why: list[str] | None = None) -> str:
    """`witness_row`'s reason for a row of the test `test` whose only chains to a launch of `fn`
    at `path`, line `line` have a may-edge (`may_only`), naming the first may-edge of each chain
    (`why`, each `<kind> at <path>:<line>`, `sweep_witness.candidate`) or, with none found, the
    kinds there are."""
    return ('unresolved: source candidate: every chain of calls order.tsv puts from the entry of '
            f'{test} to a launch of {fn} at {path}:{line} has a may-edge (a `?` in its `reaches` '
            'or `own` cell' + (f'; the first of each chain: {"; ".join(why)}' if why else
                               ': a call or launch under a branch, a loop, a `with` or a `try`, '
                               'in a short-circuit operand or after a `return`, a call two or '
                               'more overloads bind, or a `test_` function the runner may not '
                               'run') + '): no launch read is sure to run')


def probed(mod: str, *dirs: str) -> list[str]:
    """What a witness's list of the files it read records for the module `mod` looked for and
    absent (`-`) in each directory of `dirs` in turn: its file, then its package's
    `__init__.mojo` (the import of a pinned module, `from max.gpu.host import ...` or
    `from std.math import ...`, checked against its pin where no tree holds it)."""
    p = mod.replace('.', '/')
    return [f'{d}{"/" if d else ""}{p}{e}=-' for d in dirs for e in ('.mojo', '/__init__.mojo')]


def pinned_names(names=LAYOUT) -> dict:
    """`W.PINNED_NAMES` of the names `names` pinned to their stand-ins of `LAYOUT_FILES` at their
    digests; returns the table it held (to restore)."""
    was = dict(W.PINNED_NAMES)
    W.PINNED_NAMES.update({n: (p, W.sha(t)) for t, p in LAYOUT_FILES[1:]
                           if (n := re.match(r'\w+ (\w+)', t).group(1)) in names})
    return was


def laid(text: str, fn: str, where: str, callers=(), names=LAYOUT) -> str:
    """`W.witness_of` of `text` with the layout names `names` imported (after its code: its
    lines keep their numbers) from their stand-ins (`LAYOUT_FILES`, pinned by `pinned_names`,
    read by the resolver only, not as files of calls; a file of `callers` at a stand-in's path
    replaces it), or its `Unresolved` reason."""
    was = pinned_names(names)
    text += f'\nfrom layout import {", ".join(names)}\n' if names else ''
    g = W.Graph(pathlib.Path('/nonexistent'), files={
        w: t for t, w in LAYOUT_FILES + tuple(callers) + ((text, where),)})
    try:
        return W.witness_of(text, fn, where, callers, graph=g)
    except W.Unresolved as e:
        return 'unresolved: ' + str(e)
    finally:
        W.PINNED_NAMES.clear()
        W.PINNED_NAMES.update(was)


def part_witness(env: dict) -> dict:
    """The reader's table derived from the synthetic stand-in for the pinned structs
    (`overloads`), a definition it does not read whole refused, no receiver of a pinned type with
    no table; `witness_of`, `witness_row`, `outcome`: the cases above, the unresolved ones, the
    outcome of each check."""
    check = env['check']

    def res(text, fn, callers=()):
        return laid(text, fn, 'a.mojo', callers)

    def derive(ty, old, new, tail=''):
        text = pinned_text(ty)
        if text.count(old) != 1:
            return f'not one {old!r}'
        try:
            W.overloads(text.replace(old, new) + tail, ty, W.PINNED_METHODS[ty], 'p.mojo')
            return 'derived'
        except W.Unpinned as e:
            return 'refused: ' + str(e)
    check('pinned: the table derived from the three structs and SIMD\'s methods of Int '
          '(`overloads`, of the stand-ins) is the one the step read by hand at the pinned files, '
          'another struct\'s methods after them not theirs; the pins are whole SHA-256 digests',
          [fixture_table(), [(len(d), d[:16]) for _, d in W.PINNED_SRC.values()]],
          [TABLE, [(64, '33f64f79d18d3ccc'), (64, '3a21cd43912457d9'),
                   (64, 'a193748dd464b7f7')]])
    sync = '    def synchronize(self):\n        pass\n'
    check('pinned: a definition the step does not read whole is refused (a parameter not '
          '`[convention] [*]name[: type]`, a first parameter not `self`, a definition of a read '
          'name inside a method, the struct defined twice, a read method not defined); the '
          'control, the stand-in',
          [derive('DeviceContext', sync, sync.replace('(self)', '(self, 2: Int)')),
           derive('DeviceContext', sync, sync.replace('(self)', '(ctx)')),
           derive('DeviceBuffer', '    def enqueue_fill(self, val):\n        pass\n',
                  '    def enqueue_fill(self, val):\n        def take_ptr(mut self):\n'
                  '            pass\n'),
           derive('DeviceContext', sync, sync, 'struct DeviceContext:\n' + sync),
           derive('DeviceBuffer', '    def map_to_host(', '    def map_to_hast('),
           derive('DeviceContext', sync, sync)],
          ['refused: p.mojo:995: DeviceContext.synchronize: the parameter `2: Int` is not read',
           'refused: p.mojo:995: DeviceContext.synchronize: its first parameter is not `self`',
           'refused: p.mojo:668: DeviceBuffer.take_ptr is not at the struct\'s member indentation',
           'refused: p.mojo defines struct DeviceContext 2 times at the top level',
           'refused: p.mojo: struct DeviceBuffer defines no map_to_host', 'derived'])

    def ctx_type():
        s = W.Src(VADD, 'a.mojo')
        return s.type_of('ctx', s.t.index('ctx.enqueue_function'))
    W.use_pinned({})
    check('pinned: with no table (as before the step derives it) the launch\'s receiver is of no '
          'pinned type; the control, the table',
          [ctx_type(), W.use_pinned(fixture_table()), ctx_type()], [None, None, 'DeviceContext'])
    check('witness: the example\'s own launch (a keyword argument `grid_dim=grid_dim` binds '
          'nothing, ceildiv, a compile-time layout no runtime dimension)',
          res(VADD, 'vector_addition'),
          'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10')
    check('witness: the kernel alias bound nearest before its launch, a runtime row-major '
          'dimension, a cast, a tuple grid and Dim(...)', res(ALIAS, 'step'),
          'grid 2 2 1; block 32 1 1; buf 8 128 128; int 32')
    check('witness: the other branch\'s launch, the control', res(ALIAS, 'other_kernel'),
          'unresolved: x (bound nowhere in the scopes that reach its use in a.mojo: a value of '
          'another file)')
    twice = VADD.replace('    var grid_dim', '    grid_dim = 3\n    var grid_dim')
    check('witness: a name bound twice', res(twice, 'vector_addition'),
          'unresolved: grid_dim (bound 2 times in the scopes that reach its use in a.mojo)')
    check('witness: a launcher\'s parameter is its call\'s argument, not another function\'s '
          'local of its name; two calls of other values, two of the same, none (the controls)',
          [res(SCOPE, 'k'), res(SCOPE.replace('launch(ctx, 32)', 'launch(ctx, 32)\n    '
                                              'launch(ctx, 16)'), 'k'),
           res(SCOPE.replace('launch(ctx, 32)', 'launch(ctx, 32)\n    launch(ctx, n=32)'), 'k'),
           res(SCOPE.replace('    launch(ctx, 32)', '    pass'), 'k')],
          ['grid 1 1 1; block 32 1 1; buf 4 32',
           'unresolved: 2 different launches of k in a.mojo and its calls (the launch at line 8)',
           'grid 1 1 1; block 32 1 1; buf 4 32',
           'unresolved: n (a parameter of launch in a.mojo: the argument of the call that reaches '
           'the launch; no call of launch in a.mojo)'])
    check('witness: a launch spelled inside a docstring is no launch; the control, a launch after '
          'it', [res(STR, 'k'), res(STR + '    ctx.enqueue_function[k](buf, grid_dim=1, '
                                    'block_dim=8)\n', 'k')],
          ['unresolved: no enqueue_function of k in a.mojo', 'grid 1 1 1; block 8 1 1; buf 4 8'])
    check('witness: a cast to Int32 in intermediate arithmetic out of its range is unresolved, '
          'not wrapped; the control, in range',
          [res(NARROW, 'k'), res(NARROW.replace('n = 65536', 'n = 4096'), 'k')],
          ['unresolved: `Int32(n * n) // 65536` (4294967296 is outside the range of Int32, '
           '-2147483648 to 2147483647: the step does not wrap it)',
           'grid 1 1 1; block 1 1 1; buf 4 8; int 256'])
    pinned = W.HELPERS['_raw']
    W.HELPERS['_raw'] = ('a.mojo', W.Src(RAW_DEF, 'a.mojo').def_digest(
        W.Src(RAW_DEF, 'a.mojo').fns[0]))
    try:
        check('witness: an origin cast of a pointer and a tensor\'s pointer (`_raw`, its '
              'definition the pinned one) are views of their allocation at offset 0; two views of '
              'one allocation alias it (the control)',
              [res(VIEWS, 'k'), res(VIEWS.replace('b.unsafe_ptr()', 'a.unsafe_ptr()'), 'k')],
              ['grid 1 1 1; block 16 1 1; buf 4 16; buf 4 16',
               'unresolved: arguments 1 and 2 (_raw(ta).as_imm().as_unsafe_any_origin() and '
               'a.unsafe_ptr().as_imm()) alias one allocation (a): the witness\'s memory gives '
               'each argument its own block'])
        plus = VIEWS.replace('return t.ptr', 'return t.ptr + 1')
        check('witness: a `_raw` whose definition is not the pinned one (it returns the pointer '
              'one element in) is unresolved, not a view at offset 0; one defined in another file '
              'than the pinned one\'s; an origin cast of a DeviceBuffer, which defines none',
              [res(plus, 'k'), res(VIEWS.replace('def _raw', 'def _rax'), 'k'),
               res(VIEWS.replace('b.unsafe_ptr().as_imm()', 'b.as_imm()'), 'k')],
              ['unresolved: `_raw(ta)` (_raw resolves to no pinned definition: the pinned one is '
               f'in a.mojo, at definition digest {W.HELPERS["_raw"][1][:16]}; a.mojo defines it 1 '
               f'times, at {W.Src(plus, "a.mojo").def_digest(W.Src(plus, "a.mojo").fns[0])[:16]})',
               'unresolved: `_raw(ta)` (_raw resolves to no pinned definition: the pinned one is '
               f'in a.mojo, at definition digest {W.HELPERS["_raw"][1][:16]}; a.mojo defines it 0 '
               'times)',
               'unresolved: `b.as_imm()` (a as_imm of a buffer, which defines none the step '
               'reads)'])
        rebound = ('unresolved: `_raw(ta)` (_raw at its use in a.mojo is not the file\'s pinned '
                   'definition: a binding, an import or a nested definition of the name reaches '
                   'the use)')
        check('witness: the pinned `_raw` in the file but another binding of the name reaching '
              'the use (a `comptime _raw = other` in main, a parameter `_raw`, an import in '
              'main): unresolved, never a view at offset 0',
              [res(VIEWS.replace('    var a = ctx', '    comptime _raw = other\n    var a = ctx'),
                   'k'),
               res(VIEWS.replace('main(ctx: DeviceContext)', 'main(ctx: DeviceContext, _raw: Int)'),
                   'k'),
               res(VIEWS.replace('    var a = ctx', '    from mine import _raw\n    var a = ctx'),
                   'k')], [rebound] * 3)
    finally:
        W.HELPERS['_raw'] = pinned
    check('witness: the pinned `_raw` is the definition in max/kernels/src/nn/'
          'indexer_candidates.mojo (a test file\'s `_raw` of the same text is not it)',
          res(VIEWS, 'k').split(' (')[0], 'unresolved: `_raw(ta)`')
    check('witness: a write after the binding that reaches the use (`n <<= 1`; `n` passed to a '
          '`mut` parameter) is unresolved, with the write; the controls, no write and a `read` '
          'parameter',
          [res(SHIFT, 'k'), res(MUT, 'k'), res(SHIFT.replace('    n <<= 1\n', ''), 'k'),
           res(MUT.replace('mut n: Int', 'n: Int').replace('    n *= 2', '    print(n)'), 'k')],
          ['unresolved: n (written after the binding that reaches its use, at a.mojo:4: n <<= 1: '
           'the step does not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:7: an '
           'argument of grow under its `mut n` parameter: the step does not follow writes)',
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 16 1 1; buf 4 16'])
    many = MUT.replace('def grow(mut n: Int):', 'def grow(x: Int, mut *ns: Int):').replace(
        '    n *= 2', '    for i in range(len(ns)):\n        ns[i] *= 2').replace('grow(n)',
                                                                          'grow(1, n)')
    check('witness: an argument past a function\'s positional parameters is its variadic one\'s, a '
          '`mut *ns` a write of it; the controls, a read variadic and the argument at the read '
          'positional parameter',
          [res(many, 'k'), res(many.replace('mut *ns', '*ns'), 'k'),
           res(many.replace('grow(1, n)', 'grow(n)'), 'k')],
          ['unresolved: n (written after the binding that reaches its use, at a.mojo:8: an '
           'argument of grow under its `mut ns` parameter: the step does not follow writes)',
           'grid 1 1 1; block 16 1 1; buf 4 16', 'grid 1 1 1; block 16 1 1; buf 4 16'])
    after = SCOPE.replace('def launch(ctx: DeviceContext, n: Int):',
                          'def launch(ctx: DeviceContext, *xs: Int, n: Int = 4):')
    check('witness: a parameter after a variadic one is keyword only: a positional argument is '
          'the variadic one\'s, the parameter its default; the controls, the keyword and no '
          'variadic',
          [res(after, 'k'), res(after.replace('launch(ctx, 32)', 'launch(ctx, 32, n=8)'), 'k'),
           res(after.replace('*xs: Int, ', ''), 'k')],
          ['grid 1 1 1; block 4 1 1; buf 4 4', 'grid 1 1 1; block 8 1 1; buf 4 8',
           'grid 1 1 1; block 32 1 1; buf 4 32'])
    loop = VADD.replace('    ctx.enqueue_function', '    for i in range(2):\n        '
                        'ctx.enqueue_function').replace('        block_dim=BLOCK_SIZE,\n    )',
                                                        '        block_dim=BLOCK_SIZE,\n    )\n'
                                                        '        grid_dim += 1')
    check('witness: other writes (a method call on an integer, a transfer, a for target, an `as` '
          'target, a write in a loop after the launch it repeats, an argument of a call the files '
          'read do not define); the controls, the pinned DeviceBuffer\'s read methods '
          '(`enqueue_fill`) and the example',
          [res(VADD.replace('  # two blocks', '\n    grid_dim.scale(2)'), 'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    var moved = grid_dim^'), 'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    for grid_dim, j in pairs:\n        pass'),
               'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    with open(f) as grid_dim:\n        pass'),
               'vector_addition'),
           res(loop, 'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    fill(grid_dim)'), 'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    lhs_buffer.enqueue_fill(1.25)'),
               'vector_addition'),
           res(VADD.replace('(VECTOR_WIDTH)\n    var lhs_tensor', '(VECTOR_WIDTH)\n    '
                            'lhs_buffer.take_ptr()\n    var lhs_tensor'), 'vector_addition')],
          ['unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: a '
           'call of its method scale (no method of the pinned Int the step reads): the step does '
           'not follow writes)',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: a '
           'transfer (`grid_dim^`): the step does not follow writes)',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: a '
           'for target (for grid_dim, j in): the step does not follow writes)',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: an '
           '`as` target (`as grid_dim`): the step does not follow writes)',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:24: '
           'grid_dim += 1: the step does not follow writes)',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: an '
           'argument of fill, which the files read do not define (its parameter\'s convention '
           'unknown): the step does not follow writes)',
           'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           'unresolved: lhs_buffer (written after the binding that reaches its use, at a.mojo:11: '
           'a call of its method take_ptr (the pinned DeviceBuffer.take_ptr takes var self '
           '(:522)): the step does not follow writes)'])
    copy = VADD.replace('(VECTOR_WIDTH)\n    var lhs_tensor', '(VECTOR_WIDTH)\n    '
                        'ctx.enqueue_copy(dst_buf=lhs_buffer, src_buf=host)\n    '
                        'ctx.enqueue_copy(rhs_buffer, host.unsafe_ptr())\n    var lhs_tensor')
    host = VADD.replace('  # two blocks', '\n    var host = ctx.enqueue_create_host_buffer['
                        'float_dtype](grid_dim)')
    check('witness: the pinned DeviceContext\'s `enqueue_copy` (each argument by read, keyword or '
          'not) is no write of the buffers it copies into, nor `enqueue_create_host_buffer` of '
          'its size; the controls, an unknown copy, keyword or not, and an unknown allocation',
          [res(copy, 'vector_addition'), res(copy.replace('ctx.enqueue_copy(rhs', 'copy(rhs'),
                                             'vector_addition'),
           res(copy.replace('ctx.enqueue_copy(dst', 'copy(dst'), 'vector_addition'),
           res(host, 'vector_addition'),
           res(host.replace('ctx.enqueue_create_host_buffer', 'make_host'), 'vector_addition')],
          ['grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           'unresolved: rhs_buffer (written after the binding that reaches its use, at a.mojo:12: '
           'an argument of copy, which the files read do not define (its parameter\'s convention '
           'unknown): the step does not follow writes)',
           'unresolved: lhs_buffer (written after the binding that reaches its use, at a.mojo:11: '
           'an argument of copy, which the files read do not define (its parameter\'s convention '
           'unknown): the step does not follow writes)',
           'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           'unresolved: grid_dim (written after the binding that reaches its use, at a.mojo:15: '
           'an argument of make_host, which the files read do not define (its parameter\'s '
           'convention unknown): the step does not follow writes)'])
    check('witness: a recursive launcher (its launch at the inner call\'s value not followed), a '
          'launcher used as a value, a call whose brackets do not close: unresolved; the controls, '
          'the launcher called once, and so with the name in an import\'s list across lines',
          [res(REC, 'k'), res(REC.replace('    launch(ctx, 32)', '    launch(ctx, 32)\n    '
                                          'run(launch)').replace('    if n > 16:\n        '
                                                                 'launch(ctx, n // 2)\n', ''),
                              'k'),
           res(REC.replace('    if n > 16:\n        launch(ctx, n // 2)\n', ''), 'k'),
           res('from lib import (\n    other,\n    launch,\n)\nimport lib2 as launch2\n' +
               REC.replace('    if n > 16:\n        launch(ctx, n // 2)\n', ''), 'k')],
          ['unresolved: n (a parameter of launch in a.mojo: at a.mojo:6: launch calls itself with '
           'another value of it (a recursion the step follows only for a parameter passed on by '
           'its own name))',
           'unresolved: n (a parameter of launch in a.mojo: the argument of the call that reaches '
           'the launch; at a.mojo:8: launch used as a value (a call through it the step does not '
           'follow))',
           'grid 1 1 1; block 32 1 1; buf 4 32', 'grid 1 1 1; block 32 1 1; buf 4 32'])
    # a launcher calling itself: each parameter its call of itself passes on by its own name is the
    # outer call's value; any other is unresolved where the launch reads it
    two = REC.replace('ctx: DeviceContext, n: Int)', 'ctx: DeviceContext, n: Int, m: Int)').replace(
        'launch(ctx, n // 2)', 'launch(ctx, n, m * 2)').replace('launch(ctx, 32)',
                                                                'launch(ctx, 32, 3)')
    rec = ('unresolved: {0} (a parameter of launch in a.mojo: at a.mojo:{1}: launch calls itself '
           'with another value of it (a recursion the step follows only for a parameter passed on '
           'by its own name))')
    ok = 'grid 1 1 1; block 32 1 1; buf 4 32'
    check('witness: a launcher\'s call of itself passing on by name each parameter the launch '
          'reads (positionally, as `n=n`, the compile-time list too) is followed at the outer '
          'call\'s values; one the launch reads that the call passes another value of, leaves to '
          'its default, writes before the call, shadows, or passes to a `mut` parameter, is '
          'unresolved with the call named; an overloaded launcher (another definition of its name '
          'calling it) is unresolved at the first call, which the step does not tell which '
          'overload is',
          [res(REC.replace('launch(ctx, n // 2)', 'launch(ctx, n)'), 'k'),
           res(two, 'k'), res(two.replace('launch(ctx, n, m * 2)', 'launch(m=m + 1, n=n, ctx=ctx)'),
                              'k'),
           res(two.replace('grid_dim=1', 'grid_dim=m'), 'k'),
           res(REC.replace('n: Int)', 'n: Int = 32)').replace('launch(ctx, n // 2)', 'launch(ctx)'),
               'k'),
           res(REC.replace('launch(ctx, n // 2)', 'n += 1\n        launch(ctx, n)'), 'k'),
           res(REC.replace('launch(ctx, n // 2)', 'var n = 4\n        launch(ctx, n)'), 'k'),
           res(REC.replace('n: Int)', 'mut n: Int)').replace('launch(ctx, n // 2)',
                                                              'launch(ctx, n)'), 'k'),
           res(REC.replace('def launch(', 'def launch[w: Int](').replace(
               'launch(ctx, n // 2)', 'launch[w](ctx, n)').replace('grid_dim=1', 'grid_dim=w')
               .replace('launch(ctx, 32)', 'launch[2](ctx, 32)'), 'k'),
           res(REC.replace('def launch(', 'def launch[w: Int](').replace(
               'launch(ctx, n // 2)', 'launch[w + 1](ctx, n)').replace('grid_dim=1', 'grid_dim=w')
               .replace('launch(ctx, 32)', 'launch[2](ctx, 32)'), 'k'),
           res(REC.replace('    if n > 16:\n        launch(ctx, n // 2)\n', '') +
               '\ndef launch(ctx: DeviceContext):\n    launch(ctx, 8)\n', 'k')],
          [ok, ok, ok, rec.format('m', 6), rec.format('n', 6), rec.format('n', 7),
           rec.format('n', 7), rec.format('n', 6), 'grid 2 1 1; block 32 1 1; buf 4 32',
           rec.format('w', 6),
           'unresolved: n (a parameter of launch in a.mojo: the argument of the call that reaches '
           'the launch; at a.mojo:7: a use of launch the step binds to no one definition (the '
           'call of launch at a.mojo:7 names one of 2 definitions of launch in a.mojo (lines 2, '
           '9): the step does not tell which an overloaded name denotes))'])
    check('witness: a launch keyword other than grid_dim and block_dim (shared_mem_bytes) is '
          'unresolved, the keyword named; the control is the first case',
          res(VADD.replace('        block_dim=BLOCK_SIZE,', '        block_dim=BLOCK_SIZE,\n'
                           '        shared_mem_bytes=4096,'), 'vector_addition'),
          'unresolved: the launch of vector_addition in a.mojo passes `shared_mem_bytes=` (only '
          'grid_dim and block_dim are read: the theorem\'s launch has no dynamic shared memory, '
          'cluster or other launch option)')
    attr = LIB.replace('block_dim=4)', 'block_dim=4,\n        '
                       'attributes=pdl_launch_attributes(PDLLevel.ON))')
    kw = ('unresolved: the launch of k in a.mojo passes `attributes=` (only grid_dim and block_dim '
          'are read: the theorem\'s launch has no dynamic shared memory, cluster or other launch '
          'option)')
    check('witness: a launch keyword other than grid_dim and block_dim is unresolved before any '
          'argument is read (`attributes=` at a launcher no read file calls, and at one the test '
          'calls); the controls, the launcher without it',
          [res(attr, 'k'), res(attr, 'k', [(TEST, 't.mojo')]), res(LIB, 'k'),
           res(LIB, 'k', [(TEST, 't.mojo')])],
          [kw, kw, 'unresolved: x (a parameter of launcher in a.mojo: the argument of the call '
           'that reaches the launch; no call of launcher in a.mojo)',
           'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    check('witness: a dtype written as its member alone (`[.float32]`, the parameter\'s type '
          'DType) is that DType; the control, a member of no known width',
          [res(VADD.replace('comptime float_dtype = DType.float32', 'comptime float_dtype = '
                            '.float32'), 'vector_addition'),
           res(VADD.replace('comptime float_dtype = DType.float32', 'comptime float_dtype = '
                            '.float31'), 'vector_addition')],
          ['grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           'unresolved: .float31 (a dtype of no known width)'])
    narrow = WIDE.replace('DType.uint64](4)', 'DType.uint8](32)').replace('uint8](0, 4)',
                                                                         'uint64](0, 4)')
    check('witness: a sub-buffer\'s extent in bytes of its own dtype (four UInt64 cells viewed '
          'as 4 uint8: a 4-byte view, not 32; as 32 uint8, all 32 bytes), a view past its '
          'parent\'s bytes (40 uint8 of 32 bytes; 8 UInt64 of 32 uint8, 64 bytes, though 8 cells '
          'of 32), one of no dtype; the control, 4 UInt64 of 32 uint8',
          [res(WIDE, 'k'), res(WIDE.replace('uint8](0, 4)', 'uint8](0, 32)'), 'k'),
           res(WIDE.replace('uint8](0, 4)', 'uint8](0, 40)'), 'k'),
           res(narrow.replace('uint64](0, 4)', 'uint64](0, 8)'), 'k'),
           res(WIDE.replace('[DType.uint8](0, 4)', '(0, 4)'), 'k'), res(narrow, 'k')],
          ['grid 1 1 1; block 4 1 1; buf 1 4', 'grid 1 1 1; block 4 1 1; buf 1 32',
           'unresolved: `b.create_sub_buffer[DType.uint8](0, 40)` (bytes 0 to 40 of a 32-byte '
           'buffer)',
           'unresolved: `b.create_sub_buffer[DType.uint64](0, 8)` (bytes 0 to 64 of a 32-byte '
           'buffer)',
           'unresolved: `b.create_sub_buffer(0, 4)` (a sub-buffer of no dtype, offset and count)',
           'grid 1 1 1; block 4 1 1; buf 8 4'])
    check('witness: a library launcher\'s parameters bound by the test\'s call (a tensor, an '
          'integer); the control, a test that defines a function of the launcher\'s name',
          [res(LIB, 'k', ((TEST, 't.mojo'),)),
           res(LIB, 'k', ((TEST.replace(LAUNCHER_IMPORT, '') + 'def launcher(x: Int):\n    pass\n',
                           't.mojo'),))],
          ['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           'unresolved: x (a parameter of launcher in a.mojo: the argument of the call that '
           'reaches the launch; no call of launcher in a.mojo or t.mojo)'])
    check('witness: a call it does not evaluate, with an argument and with none; a name of a tuple '
          'declaration',
          [res(VADD.replace('ceildiv(VECTOR_WIDTH, BLOCK_SIZE)', e), 'vector_addition')
           for e in ('size(VECTOR_WIDTH)', 'size()')] +
          [res(VADD.replace('ceildiv(VECTOR_WIDTH, BLOCK_SIZE)', 'nb').replace(
              'def main(ctx: DeviceContext):', 'def main(ctx: DeviceContext):\n    var nb, m = '
              'shape(x)'), 'vector_addition')],
          ['unresolved: `size(VECTOR_WIDTH)` (a call of size, which the step does not evaluate)',
           'unresolved: `size()` (a call of size, which the step does not evaluate)',
           'unresolved: nb (one of the names a tuple declaration binds in a.mojo, line 8, which '
           'the step does not evaluate)'])
    check('witness: two different launches of one kernel',
          res(VADD.replace(STD_MATH, '    ctx.enqueue_function[vector_addition](lhs_tensor, '
                           'rhs_tensor, out_tensor, VECTOR_WIDTH, grid_dim=grid_dim, '
                           'block_dim=2)\n' + STD_MATH), 'vector_addition'),
          'unresolved: 2 different launches of vector_addition in a.mojo (the launches at '
          'lines 15, 23)')
    check('witness: no launch of the function', res(VADD, 'f'),
          'unresolved: no enqueue_function of f in a.mojo')
    check('witness: one tensor passed twice is unresolved (two arguments of one allocation; the '
          'control, three distinct buffers, is the first case)',
          res(VADD.replace('        rhs_tensor,\n', '        lhs_tensor,\n'), 'vector_addition'),
          'unresolved: arguments 1 and 2 (lhs_tensor and lhs_tensor) alias one allocation '
          '(lhs_buffer): the witness\'s memory gives each argument its own block')
    check('witness: two views of one allocation (a tensor and its buffer\'s pointer)',
          res(VADD.replace('        out_tensor,\n', '        lhs_ptr,\n').replace(
              '    var grid_dim', '    var lhs_ptr = lhs_buffer.unsafe_ptr()\n    var grid_dim'),
              'vector_addition'),
          'unresolved: arguments 1 and 3 (lhs_tensor and lhs_ptr) alias one allocation '
          '(lhs_buffer): the witness\'s memory gives each argument its own block')
    sub = VADD.replace('    var out_buffer = ctx.enqueue_create_buffer[float_dtype](VECTOR_WIDTH)',
                       '    var big = ctx.enqueue_create_buffer[float_dtype](VECTOR_WIDTH + 4)\n'
                       '    var out_buffer = big.create_sub_buffer[float_dtype](4, VECTOR_WIDTH)')
    check('witness: a sub-view at an offset is unresolved, at offset 0 a buffer of its count',
          [res(sub, 'vector_addition'),
           res(sub.replace('(4, VECTOR_WIDTH)', '(0, VECTOR_WIDTH)'), 'vector_addition')],
          ['unresolved: argument 3 (out_tensor) is a view at byte 16 of the allocation big: the '
           'witness\'s memory gives each argument its own block at offset 0',
           'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10'])
    swap = SWAP
    w = 'unresolved: n (written after the binding that reaches its use, at a.mojo:5: an ' \
        'assignment the step does not parse (`{}`): the step does not follow writes)'
    check('witness: an assignment the step does not parse whole writes each name of its targets '
          '(a tuple target `n, m = m, n`, a chained one, a target of nested brackets, a tuple '
          'target bound by a call `v0, i0 = f[t](a, b)`); one after a compound statement\'s colon '
          'is a statement of its own (an assignment of `n`, its second binding); the control, no '
          'such statement, reads n\'s 4',
          [res(swap, 'k'), res(swap.replace('n, m = m, n', 'm = n = 8'), 'k'),
           res(swap.replace('n, m = m, n', 't[a[n]] = m'), 'k'),
           res(swap.replace('n, m = m, n', 'if m > 4: n = m'), 'k'),
           res(swap.replace('n, m = m, n', 'n, m = _select_lane_after_xor[tiebreak](a, b)'), 'k'),
           res(swap.replace('    n, m = m, n\n', ''), 'k')],
          [w.format('n, m = m, n'), w.format('m = n = 8'), w.format('t[a[n]] = m'),
           'unresolved: n (bound 2 times in the scopes that reach its use in a.mojo)',
           w.format('n, m = _select_lane_after_xor[tiebreak](a, b)'),
           'grid 1 1 1; block 4 1 1; buf 4 8'])
    other = USER.replace('    other.enqueue_copy(n)\n', '')
    check('witness: a method call with a bound name is no write only when its receiver is of the '
          'pinned type and the pinned definition takes the argument by read there: a user '
          '`other.enqueue_copy(n)` whose method takes `mut n`, a pinned DeviceContext imported '
          'from another module, the pinned launch\'s `var attributes`; the controls, no call, '
          'and the pinned `enqueue_copy` of a buffer',
          [res(USER, 'k'),
           res(other.replace('    ctx.enqueue_function', '    ctx.enqueue_memset(n, 0)\n'
                             '    ctx.enqueue_function').replace('from max.gpu.host import '
                                                              'DeviceContext',
                                                              'from mine import DeviceContext'),
               'k'),
           res(other.replace('    ctx.enqueue_function', '    ctx.enqueue_function[j](grid_dim=1,'
                             ' block_dim=1, attributes=n)\n    ctx.enqueue_function', 1), 'k'),
           res(other, 'k'),
           res(other.replace('    ctx.enqueue_function', '    var b = '
                             'ctx.enqueue_create_buffer[DType.int64](n)\n    ctx.enqueue_copy(b, '
                             'buf)\n    ctx.enqueue_function'), 'k')],
          ['unresolved: n (written after the binding that reaches its use, at a.mojo:10: an '
           'argument of other.enqueue_copy, whose receiver other is of no pinned type (its '
           'parameter\'s convention unknown): the step does not follow writes)',
           'unresolved: the launch of k at a.mojo:11 is a call of ctx.enqueue_function whose '
           'receiver is not the pinned DeviceContext',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:10: an '
           'argument of ctx.enqueue_function, whose pinned definition takes it as `var attributes '
           '(:2443)`: the step does not follow writes)',
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8'])
    check('witness: a dtype name bound in scope shadows its builtin spelling (`comptime float64 = '
          'DType.uint8`: 1 byte, not 8), an imported one (the import named) and one bound nowhere '
          '(no binding the step sees: `float64` is no builtin name) are unresolved; the control, '
          'the member DType.float64',
          [res(DTYPE, 'k'), res('from mine import float64\n' + DTYPE.replace(
              'comptime float64 = DType.uint8', ''), 'k'),
           res(DTYPE.replace('comptime float64 = DType.uint8', ''), 'k'),
           res(DTYPE.replace('[float64]', '[DType.float64]'), 'k')],
          ['grid 1 1 1; block 4 1 1; buf 1 4',
           'unresolved: float64 (bound at its use in a.mojo by the import `from mine import '
           'float64` at the top level: a module of which no file is read)', 'unresolved: '
           'float64 (bound nowhere in the scopes that reach its use in a.mojo: a value of another '
           'file)', 'grid 1 1 1; block 4 1 1; buf 8 4'])
    alloc = DTYPE.replace('[float64]', '[DType.int16]')
    check('witness: an allocation is `enqueue_create_buffer` only on the pinned DeviceContext (a '
          'user object\'s method of that name, a receiver a parameter of another type); the '
          'control, the pinned one',
          [res(alloc.replace('ctx.enqueue_create_buffer', 'fake.enqueue_create_buffer'), 'k'),
           res(alloc.replace('def main(ctx: DeviceContext):', 'def main(ctx: DeviceContext, fake: '
                             'Fake):').replace('ctx.enqueue_create_buffer',
                                               'fake.enqueue_create_buffer'), 'k'),
           res(alloc, 'k')],
          ['unresolved: `fake.enqueue_create_buffer[DType.int16](4)` (an allocation whose '
           'receiver fake is not the pinned DeviceContext in a.mojo, line 5)',
           'unresolved: `fake.enqueue_create_buffer[DType.int16](4)` (an allocation whose '
           'receiver fake is not the pinned DeviceContext in a.mojo, line 5)',
           'grid 1 1 1; block 4 1 1; buf 2 4'])
    qual = TEST.replace('    launcher(', '    wrappers.launcher(TileTensor(buf, row_major(12)), 8, '
                        'ctx)\n    launcher(')
    check('witness: every call of the launcher is read: a qualified call `wrappers.launcher(...)` '
          'beside `launcher(...)`, an import of it under another name; the control, the bare call '
          'alone',
          [res(LIB, 'k', ((qual, 't.mojo'),)),
           res(LIB, 'k', (('from lib import launcher as go\n' + TEST, 't.mojo'),)),
           res(LIB, 'k', ((TEST, 't.mojo'),))],
          ['unresolved: x (a parameter of launcher in a.mojo: the argument of the call that '
           'reaches the launch; at t.mojo:4: a qualified reference wrappers.launcher (a call the '
           'step does not resolve to a definition))',
           'unresolved: x (a parameter of launcher in a.mojo: the argument of the call that '
           'reaches the launch; at t.mojo:1: launcher imported as go (a call through the alias '
           'the step does not follow))',
           'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    refh = ('from max.gpu.host import DeviceContext\ndef main(ctx: DeviceContext):\n'
            '    var n = 4\n    var m = 2\n')
    reflaunch = ('    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
                 '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)\n')
    check('witness: a reference to a bound name is a write of it where it is bound: `ref other = '
          'n` then `other += 4`, `var ref`, `ref[origin]`, `for ref x in n`, a pointer to `n` '
          'written through (an argument of a call the files read do not define); the controls, a '
          '`ref` to another name, no reference',
          [res(refh + '    ref other = n\n    other += 4\n' + reflaunch, 'k'),
           res(refh + '    var ref other = n\n' + reflaunch, 'k'),
           res(refh + '    ref[origin_of(m)] other = n\n' + reflaunch, 'k'),
           res(refh + '    for ref x in n:\n        x += 1\n' + reflaunch, 'k'),
           res(refh + '    var p = UnsafePointer(to=n)\n    p[] = 8\n' + reflaunch, 'k'),
           res(refh + '    ref other = m\n    other += 4\n' + reflaunch, 'k'),
           res(refh + reflaunch, 'k')],
          ['unresolved: n (written after the binding that reaches its use, at a.mojo:5: a '
           'reference to it (`ref other = n`, an alias the step does not follow): the step does '
           'not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:5: a '
           'reference to it (`var ref other = n`, an alias the step does not follow): the step '
           'does not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:5: a '
           'reference to it (`ref[origin_of(m)] other = n`, an alias the step does not follow): '
           'the step does not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:5: a '
           'reference to it (`for ref x in n:`, an alias the step does not follow): the step does '
           'not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at a.mojo:5: an '
           'argument of UnsafePointer, which the files read do not define (its parameter\'s '
           'convention unknown): the step does not follow writes)',
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8'])
    two = ('from max.gpu.host import DeviceContext\nimport ops\nfrom lib import j\n'
           'def main(ctx: DeviceContext):\n'
           '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
           '    ctx.enqueue_function[ops.k](buf, grid_dim=1, block_dim=8)\n')
    check('witness: a launch whose kernel the step does not resolve to a definition and that may '
          'be the function is unresolved, named: `ops.k` beside `k`, an import `k as kk`, a '
          'launcher\'s parameter, a call; the controls, a qualified launch of another name '
          '(`ops.j`), a name imported by itself (`j`)',
          [res(two, 'k'),
           res(two.replace('import ops\n', 'from ops import k as kk\n').replace('ops.k', 'kk'),
               'k'),
           res('from max.gpu.host import DeviceContext\ndef go[kern: AnyType](ctx: '
               'DeviceContext):\n    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
               '    ctx.enqueue_function[kern](buf, grid_dim=1, block_dim=8)\n', 'k'),
           res(two.replace('ops.k', 'pick()'), 'k'),
           res(two.replace('ops.k', 'ops.j'), 'k'),
           res(two.replace('ops.k', 'j'), 'k')],
          ['unresolved: the launch at a.mojo:7 names its kernel `ops.k`, which the step does not '
           'resolve to a definition and which may be k',
           'unresolved: the launch at a.mojo:7 names its kernel `kk`, an alias `from ops import k '
           'as kk` binds (a.mojo:2) the step does not follow, so it may be k',
           'unresolved: the launch at a.mojo:4 names its kernel `kern`, a parameter of go '
           '(a.mojo:2) the step does not follow, so it may be k',
           'unresolved: the launch at a.mojo:7 names its kernel `pick()`, which the step does not '
           'resolve to a definition and which may be k',
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8'])
    ren = ('from max.gpu.host import DeviceContext\nfrom widths import Widths as DType\n'
           'def main(ctx: DeviceContext):\n'
           '    var buf = ctx.enqueue_create_buffer[DType.float64](4)\n'
           '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')
    check('witness: a dtype is read as the builtin only where DType is the builtin: an import '
          '`Widths as DType`, `comptime DType = ...`, a struct DType, a parameter `DType:`; the '
          'control, the builtin',
          [res(ren, 'k'), res(ren.replace('from widths import Widths as DType\n',
                                          'comptime DType = Widths\n'), 'k'),
           res(ren.replace('from widths import Widths as DType\n', 'struct DType:\n    pass\n'),
               'k'),
           res(ren.replace('def main(ctx: DeviceContext)', 'def main[DType: AnyType](ctx: '
                           'DeviceContext)').replace('from widths import Widths as DType\n', ''),
               'k'),
           res(ren.replace('from widths import Widths as DType\n', ''), 'k')],
          ['unresolved: `DType.float64` (DType is not the builtin there: a binding or an import of '
           'DType reaches its use in a.mojo; the step reads the widths of the builtin DType only)',
           'unresolved: `DType.float64` (DType is not the builtin there: a binding or an import of '
           'DType reaches its use in a.mojo; the step reads the widths of the builtin DType only)',
           'unresolved: `DType.float64` (DType is not the builtin there: a.mojo:2 defines or binds '
           'DType; the step reads the widths of the builtin DType only)',
           'unresolved: `DType.float64` (DType is not the builtin there: a binding or an import of '
           'DType reaches its use in a.mojo; the step reads the widths of the builtin DType only)',
           'grid 1 1 1; block 4 1 1; buf 8 4'])
    row = {'source': 't.mojo', 'path': 'max/kernels/src/k.mojo', 'function': 'vector_addition',
           'line': '1'}
    check('witness_row: no file at the source or the definition',
          W.witness_row(pathlib.Path('/nonexistent'), None, 'max/kernels/src', row, {}),
          ('unresolved: t.mojo: no file', []))
    rec = 'witness check complete: safe_k ' + '0' * 64
    check('outcome: exit 0, no error, the completion record: proved',
          W.outcome(0, f'ok\n{rec}\n', 600, 'grid 1 1 1', '3.0', 0, rec), ('proved', ''))
    check('outcome: exit 0, no error, no completion record (a check stopped before its last '
          'command, or the log of another theorem\'s check): not credited',
          [W.outcome(0, 'ok\n', 600, '-', '3.0', 0, rec),
           W.outcome(0, f'{rec.replace("safe_k", "safe_j")}\n', 600, '-', '3.0', 0, rec),
           W.outcome(0, f'{rec}\n', 600, '-', '3.0', 0, None)[0]],
          [('automation failure', f'the witness: the check exited 0 with no completion record '
            f'`{rec}`: not credited'),
           ('automation failure', f'the witness: the check exited 0 with no completion record '
            f'`{rec}`: not credited'), 'automation failure'])
    check('outcome: the wrapper\'s own exit not 0, with a log of a success: not credited',
          W.outcome(0, f'{rec}\n', 600, 'grid 1 1 1', '3.0', 3, rec),
          ('automation failure', 'the witness (grid 1 1 1): the check\'s wrapper exited 3: not '
           'credited (no log of this check is read)'))
    check('outcome: the time limit (exit 124), with the sizes and the seconds',
          W.outcome(124, '', 600, 'grid 4 1 1; block 256 1 1', '600.20'),
          ('automation failure', 'the witness (grid 4 1 1; block 256 1 1): the check did not end '
           'within 600 s (600.20 s)'))
    check('outcome: a signal (the memory cap\'s kill, exit 143) with no error, with the sizes '
          'and the seconds', W.outcome(143, '', 600, 'grid 1 1 1; block 256 1 1', '412.00'),
          ('automation failure', 'the witness (grid 1 1 1; block 256 1 1): the check was ended '
           'by a signal (exit 143) after 412.00 s, with no error: the memory cap\'s out-of-memory '
           'kill or a stop'))
    check('outcome: the admission false, with mojo_safe\'s first obligation',
          W.outcome(1, 'f.lean:3:0: error: mojo_safe: the admission does not hold at launch2 1 1 '
                    '4 1:\nthread 0: load out of bounds (k)\nf.lean:9:0: error: x', 600, '-', '1'),
          ('automation failure', 'the witness: mojo_safe: the admission does not hold at launch2 '
           '1 1 4 1: thread 0: load out of bounds (k)'))
    lay, mix = 'row_major((Int(2), Int(3), Int(4)))', 'row_major((Idx[2], Int(3), Int(4)))'
    check('reshape: a TileTensor\'s reshape view is its allocation with the layout\'s runtime '
          'shape and strides but the last (a tuple, the variadic form, a named layout, a view of '
          'the reshape); the layout\'s dimensions all known at compile time none; a mix of the '
          'two, a LayoutTensor\'s reshape (no import of LayoutTensor: no binding the step sees), a '
          'layout other than row_major and the parameter form unresolved',
          [res(RESHAPE, 'k'),
           res(RESHAPE.replace(lay, 'row_major(Int(2), Int(3), Int(4))'), 'k'),
           res(RESHAPE.replace(f'    var v = t.reshape({lay})',
                               f'    var l = {lay}\n    var v = t.reshape(l)'), 'k'),
           res(RESHAPE.replace('](v,', '](v.as_imm(),'), 'k'),
           res(RESHAPE.replace(lay, 'row_major((Idx[2], Idx[3], Idx[4]))'), 'k'),
           res(RESHAPE.replace(lay, mix), 'k').split(' (')[0],
           res(RESHAPE.replace('TileTensor(b, row_major(24))', 'LayoutTensor[DType.float32](b)'),
               'k').split(' (')[0],
           res(RESHAPE.replace(lay, 'col_major((Int(2), Int(3), Int(4)))'), 'k').split(' (')[0],
           res(RESHAPE.replace(f'reshape({lay})', 'reshape[2, 3, 4]()'), 'k')[:10]],
          ['grid 1 1 1; block 24 1 1; buf 4 24 2 3 4 12 4'] * 4 +
          ['grid 1 1 1; block 24 1 1; buf 4 24', f'unresolved: `{mix}`',
           'unresolved: `LayoutTensor`', 'unresolved: `col_major((Int(2), Int(3), Int(4)))`',
           'unresolved'])
    # a TileTensor constructor's layout: a name followed through each binding to a call of the
    # pinned row_major, its runtime dimensions `layout_dims`' (each argument's value)
    call = 'launcher(TileTensor(buf, row_major(12)), 12, ctx)'

    def built(lay, pre=''):
        return laid(LIB, 'k', 'a.mojo', ((TEST.replace(
            call, pre + f'launcher(TileTensor(buf, {lay}), 12, ctx)'), 't.mojo'),))
    other = ('unresolved: `{}` (a tensor\'s layout other than row_major(...) and row_major[...](), '
             'whose runtime dimensions the step does not read)')
    check('layout: a TileTensor\'s layout through two bindings (`var l2 = row_major(12)`, `var l '
          '= l2`), `row_major(3, 4)` and `row_major((3, 4))` (the shape, then the stride but the '
          'last), `row_major(Idx[12])` (none at run time); `rm(12)` after `comptime rm = '
          'row_major`, `col_major(12)` and a binding to it: unresolved, named; the control, '
          '`row_major(12)`',
          [built('l', 'var l2 = row_major(12)\n    var l = l2\n    '), built('row_major(3, 4)'),
           built('row_major((3, 4))'), built('row_major(Idx[12])'),
           built('rm(12)', 'comptime rm = row_major\n    '), built('col_major(12)'),
           built('l', 'var l = col_major(12)\n    '),
           built('row_major(12)')],
          ['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           'grid 3 1 1; block 4 1 1; buf 4 12 3 4 4; int 12',
           'grid 3 1 1; block 4 1 1; buf 4 12 3 4 4; int 12',
           'grid 3 1 1; block 4 1 1; buf 4 12; int 12',
           other.format('rm(12)'), other.format('col_major(12)'), other.format('col_major(12)'),
           'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    # a tensor is read only as one whole call (`tensor_call`): a conditional of two calls with
    # parameter lists is no TileTensor of the second's buffer (nor of the first's), and so is its
    # reshape; the controls, the call alone with and without a parameter list, and a reshape of
    # it (the allocation of 16)
    one = ('from max.gpu.host import DeviceContext\ndef main(ctx: DeviceContext, flag: Bool):\n'
           '    var a = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '    var b = ctx.enqueue_create_buffer[DType.float32](16)\n    var t = {}\n'
           '    ctx.enqueue_function[k](t, grid_dim=1, block_dim=1)\n')
    cond = ('TileTensor[DType.float32](a, row_major(8)) if flag else '
            'TileTensor[DType.float32](b, row_major(16))')
    check('reshape: a tensor only as one whole call: a conditional of two TileTensor[...] calls '
          'and its reshape unresolved (never the second\'s buffer); the controls',
          [res(one.format(x), 'k') for x in (
              cond, f'({cond}).reshape(row_major(8))', 'TileTensor[DType.float32](b, row_major(16))',
              'TileTensor(b, row_major(16))', 'TileTensor(b, row_major(16)).reshape(row_major(16))')],
          [f'unresolved: `{cond}` (an operation the step does not evaluate)',
           f'unresolved: `({cond})` (no buffer the step reads)'] +
          ['grid 1 1 1; block 1 1 1; buf 4 16 16'] * 3)
    def stds(edit=None, drop=None, pin=None):
        with tempfile.TemporaryDirectory() as d:
            lib = pathlib.Path(d)
            got = pinned_lib(lib, edit)
            if drop:
                (lib / W.PINNED_STD[drop][0]).unlink()
            try:
                return ['derived', W.std_names(lib, got if pin is None else pin) == W.STD_READ]
            except W.Unpinned as e:
                return ['refused', str(e).replace(str(lib) + '/', '')]

    def of(key, f):
        return lambda k, x: f(x) if k == key else x
    pre, ini, mm, rg = W.PINNED_DTYPE['std.prelude'][0], *(
        W.PINNED_STD[k][0] for k in ('std.math', 'std.math.math', 'std.builtin.range'))
    nl = dtype_text('std.prelude').count('\n') + 1
    check('pinned: the standard library\'s names derived from the prelude and std.math '
          '(`std_names`): the stand-ins against the step\'s pins, a prelude whose std.simd import '
          'lists no Int32, one binding print by an `as` alias, one with a `*` import, std.math '
          're-exporting ceildiv from another module, with a `*` import, math.mojo defining no '
          'ceildiv, math.mojo missing, no library: refused, named; the control, the stand-ins',
          [stds(pin={}), stds(of('std.prelude', lambda x: x.replace('    Int32,\n', ''))),
           stds(of('std.prelude', lambda x: x.replace('input, print', 'input as print'))),
           stds(of('std.prelude', lambda x: x + 'from std.other import *\n')),
           stds(of('std.math', lambda x: x.replace('from .math', 'from .other'))),
           stds(of('std.math', lambda x: x + 'from .more import *\n')),
           stds(of('std.math.math', lambda x: x.replace('def ceildiv', 'def floordiv'))),
           stds(drop='std.math.math'), env['result'](W.std_names, None), stds()],
          [['refused', f'{pre} has sha256 {W.sha(dtype_text("std.prelude"))[:16]}, not the pinned '
            f'{W.PINNED_DTYPE["std.prelude"][1][:16]} (the pinned module std.prelude)'],
           ['refused', f'{pre} does not re-export Int32 by one `from std.simd import Int32` (no '
            'import of it; the pinned module\'s link to the pinned type)'],
           ['refused', f'{pre} does not re-export print by one `from std.io.io import print` ('
            'line 4; the pinned module\'s link to the pinned type)'],
           ['refused', f'{pre}:{nl} has a `*` import, which may bind '
            f'{", ".join(W.STD_PRELUDE)} again'],
           ['refused', f'{ini} does not re-export ceildiv by one `from .math import ceildiv` (line '
            '5; the pinned module\'s link to the pinned type)'],
           ['refused', f'{ini}:{std_text("std.math").count(chr(10)) + 1} has a `*` import, which '
            'may bind ceildiv again'],
           ['refused', f'{mm} does not define ceildiv at the top level, or imports it (the pinned '
            'module\'s definition of it)'],
           ['refused', f'{mm} is missing (the pinned module std.math.math)'],
           'raised Unpinned: no library (--lib) to read the pinned standard library\'s names from',
           ['derived', True]])
    r2 = std_text('std.builtin.range').split('\n').index('def range[') + 1
    check('pinned: range read from the pinned range.mojo (`std_names`, `std_reads`): an overload '
          'taking a parameter `mut`, one taking it `out`, a range.mojo defining no range, one '
          'importing range, one with a `*` import, a prelude with no import of range, range.mojo '
          'missing: refused, named; the control, the stand-ins',
          [stds(of('std.builtin.range', lambda x: x.replace('    start: Scalar', '    mut start: Scalar'))),
           stds(of('std.builtin.range', lambda x: x.replace('(end: T)', '(out end: T)'))),
           stds(of('std.builtin.range', lambda x: x.replace('def range', 'def arange'))),
           stds(of('std.builtin.range', lambda x: 'from .more import range\n' + x)),
           stds(of('std.builtin.range', lambda x: x + 'from .more import *\n')),
           stds(of('std.prelude', lambda x: x.replace('from std.builtin.range import range\n', ''))),
           stds(drop='std.builtin.range'), stds()],
          [['refused', f'{rg}:{r2}: range: the parameter `mut start: Scalar[dtype]` is not read '
            '(the pinned definition\'s convention)'],
           ['refused', f'{rg}:{r2 - 5}: range: the parameter `out end: T` is not read (the pinned '
            'definition\'s convention)'],
           ['refused', f'{rg} does not define range at the top level, or imports it (the pinned '
            'module\'s definition of it)'],
           ['refused', f'{rg} does not define range at the top level, or imports it (the pinned '
            'module\'s definition of it)'],
           ['refused', f'{rg}:{std_text("std.builtin.range").count(chr(10)) + 1} has a `*` '
            'import, which may bind range again'],
           ['refused', f'{pre} does not re-export range by one `from std.builtin.range import '
            'range` (no import of it; the pinned module\'s link to the pinned type)'],
           ['refused', f'{rg} is missing (the pinned module std.builtin.range)'], ['derived', True]])
    def chain(k):
        # a launch whose block is f0's parameter, passed down from main through f(k-1) ... f1
        return ('from max.gpu.host import DeviceContext\ndef f0(n: Int):\n'
                '    with DeviceContext() as ctx:\n'
                '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
                '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)\n' +
                ''.join(f'def f{i}(n: Int):\n    f{i - 1}(n)\n' for i in range(1, k)) +
                f'def main():\n    f{k - 1}(4)\n')
    check('calls: a launch\'s parameter passed down a chain of 5 functions from main (DEPTH, the '
          'deepest chain the kept rows reach): read; of 6: unresolved, the function and the depth '
          'named',
          [W.DEPTH, laid(chain(5), 'k', 't.mojo'), laid(chain(6), 'k', 't.mojo')],
          [5, 'grid 1 1 1; block 4 1 1; buf 4 8',
           'unresolved: n (a parameter of f5 in t.mojo: the argument of the call that reaches the '
           'launch; more than 5 calls from the launch)'])
    check('outcome: another error, and an exit 0 with an error line',
          [W.outcome(1, 'f.lean:1:0: error: unknown constant', 600, '-', '1'),
           W.outcome(0, 'f.lean:1:0: error: x', 600, '-', '1')[0]],
          [('automation failure', 'the witness: the check failed: error: unknown constant'),
           'automation failure'])
    return {}


def theorem_file(name: str, body: str) -> bytes:
    """A theorem file as SafeSweep.lean's `--theorems` writes one: `body`, then its completion
    record (`completion`, whose text SafeSweep.lean's self-test pins, `completionCase`) naming
    `name` and the digest of `body`."""
    d = W.sha(body)
    return (body + '\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n  if (← Lean.getEnv)'
            f'.contains `{name}.safe_at &&\n      (← Lean.collectAxioms `{name}.safe_at).all'
            '\n      '
            '(#[``propext, ``Classical.choice, ``Quot.sound].contains ·) then\n    IO.println '
            f'"witness check complete: {name} {d}"\n').encode()


def part_check(env: dict) -> dict:
    """`check` and `record` through fake wrappers (shell scripts in the temporary directory that
    write a log and its `.exit` as tools/mbuild.sh does, and never run Lean): the control, a
    stale success at a log path that is there before the check, a wrapper that copies another
    theorem's successful log, a wrapper that fails, a theorem file whose record names another
    digest."""
    check, o = env['check'], env['o'] / 'check'
    o.mkdir()
    f, body = o / 'a.lean', 'import M.A\n\nmojo_safe safe_k := x\n'
    f.write_bytes(theorem_file('safe_k', body))
    g = o / 'b.lean'
    g.write_bytes(theorem_file('safe_k', 'import M.A\n\nmojo_safe safe_k := y\n'))
    want, other = W.record(f.read_bytes()), W.record(g.read_bytes())
    check('record: the completion record of a theorem file, of the bytes before it',
          [want, other != want and other is not None],
          [f'witness check complete: safe_k {W.sha(body)}', True])
    bad = f.read_bytes().replace(b':= x', b':= z')
    check('record: a file whose bytes before the record are not at its digest has none',
          W.record(bad), None)

    def wrapper(name: str, body: str) -> str:
        s = o / f'{name}.sh'
        s.write_text('#!/bin/sh\nlog=$1\n' + body)
        s.chmod(0o755)
        return f'{s} {o}/{name}-{{n}}.log'

    def run(wrap: str, tag: str, file: pathlib.Path = f):
        r = W.check(file, 600, wrap, tag, o)
        if 'refused' in r:
            return 'refused: ' + r['refused']
        return W.outcome(r['code'], r['text'], 600, 'grid 1 1 1', r['secs'], r['wrapper'],
                         W.record(file.read_bytes()))
    ok = wrapper('ok', f'printf "%s\\n" "{want}" "{W.PEAK}2097152" > "$log"\n'
                       'echo 0 > "$log.exit"\n')
    r = W.check(f, 600, ok.split()[0] + ' ' + str(o / 'ok-{n}.log'), 'x1', o)
    check('check: the control, a wrapper that runs the check and writes its log and exit: proved, '
          'the scope\'s memory peak in kB', [run(ok, 'x0'), r['peak'], r['wrapper']],
          [('proved', ''), '2048', 0])
    (o / 'stale-0.log').write_text(want + '\n')
    (o / 'stale-0.log.exit').write_text('0\n')
    stale = wrapper('stale', 'exit 0\n')
    check('check: a successful log of this theorem at the path before the check (a wrapper that '
          'stopped before it replaced it): refused, not run',
          run(stale.replace('{n}', '0'), 'x0'),
          f'refused: the witness: the check\'s log {o}/stale-0.log is there before the check: not '
          'run, not credited')
    copy = wrapper('copy', f'printf "%s\\n" "{other}" > "$log"\necho 0 > "$log.exit"\n')
    check('check: a log of another theorem\'s successful check (another digest): not credited',
          run(copy, 'x2'), ('automation failure', f'the witness: the check exited 0 with no '
                                                  f'completion record `{want}`: not credited'))
    fail = wrapper('fail', f'printf "%s\\n" "{want}" > "$log"\necho 0 > "$log.exit"\nexit 3\n')
    check('check: a wrapper that exits 3 (before or around the check), whatever its log says: not '
          'credited', run(fail, 'x3'),
          ('automation failure', 'the witness (grid 1 1 1): the check\'s wrapper exited 3: not '
           'credited (no log of this check is read)'))
    none = wrapper('none', 'exit 0\n')
    got = run(none, 'x4')
    check('check: a wrapper that exits 0 and writes no log and no exit: not credited',
          (got[0], got[1].split(' s (')[0]),
          ('automation failure', 'the witness (grid 1 1 1): the check did not end within 600'))
    return {}


def text_imports(places: list, mods: list[str], run: dict) -> dict:
    """A stand-in for `W.lean_imports` over part_proofs' fixtures, whose `.olean` files are no
    Lean's: each module's imports read from the header of its source (in the first of its source
    directories that has it; `Init` with one that is no `prelude`), the `.olean` in the first
    build directory holding the module's first component, as Lean's `findOLean` takes it; `-` for
    a module no build directory holds or whose `.olean` is not there, as SweepImports.lean prints
    it. `W.Unbuilt` for a fixture module with no source (a fixture's error)."""
    out, todo = {}, list(mods)
    while todo:
        m = todo.pop()
        if m in out:
            continue
        top, rel = m.split('.')[0], m.replace('.', '/')
        at = next(((s, b) for s, b in places
                   if (b / top).is_dir() or (b / f'{top}.olean').is_file()), None)
        if at is None or not (at[1] / f'{rel}.olean').is_file():
            out[m] = ('-', [])
            continue
        src = next((d / f'{rel}.lean' for d in at[0] if (d / f'{rel}.lean').is_file()), None)
        if src is None:
            raise W.Unbuilt(f'the fixture module {m} has no source {rel}.lean')
        imps, pre = W.header(src.read_text(errors='replace'))
        out[m] = (at[1] / f'{rel}.olean', imps + ([] if pre else ['Init']))
        todo += out[m][1]
    return out


def part_proofs(env: dict) -> dict:
    """`proofs` and `applied` on a state in the temporary directory, each proved row checked
    against what it rests on (`moved`): the control; the same row after a host-only change of the
    test (block 5 to 32, the IR unchanged) and order again; after witness.tsv's witness changed;
    after a module the theorem imports changed (the revision moves too, its import named only in
    the theorem header's string); the kept row now of another source (the IR digest unchanged), or
    a row whose witness read no file of its kept source; the witness reader or a module it imports
    changed (the revision not); a built module (.olean) changed; a package's built module changed
    in place or missing, the toolchain's `Init` changed; a module two build directories hold
    (refused); the modules a check loads, each hashed; kept.tsv's row
    now of another definition of the name in the file; order.tsv's `reaches` cell now selecting
    another wrapper; a theorem file changed; a source changed since order (refused before it is
    read); a row of the earlier format (skipped); and
    `witness_row` of a launch in a library file whose launcher the test calls."""
    import safe_sweep
    check, o = env['check'], env['o'] / 'witness'
    W.use_pinned(fixture_table())
    was_names = pinned_names()
    root = env['o'] / 'root'
    (root / 'M').mkdir(parents=True)
    (root / 'scripts').mkdir()
    (root / 'M' / 'A.lean').write_text('import P\ndef a := 1\n')
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 1\n')
    # a package's module P (its source and .olean under .lake/packages) and a toolchain with
    # `Init`, each module's implicit import
    pkg = root / W.PACKAGES / 'pkg'
    (pkg / W.OLEAN).mkdir(parents=True)
    (pkg / 'P.lean').write_text('def p := 1\n')
    (pkg / W.OLEAN / 'P.olean').write_bytes(b'p')
    tcd = env['o'] / 'lean-prefix'
    (tcd / 'src' / 'lean').mkdir(parents=True)
    (tcd / 'lib' / 'lean').mkdir(parents=True)
    (tcd / 'src' / 'lean' / 'Init.lean').write_text('prelude\n')
    (tcd / 'lib' / 'lean' / 'Init.olean').write_bytes(b'init')
    # its `bin/lean` an executable `ldd` reads (`true`'s bytes): the checker `proofs` hashes
    (tcd / 'bin').mkdir()
    shutil.copy(shutil.which('true') or '/bin/true', tcd / 'bin' / 'lean')

    def tc() -> dict:
        return {'prefix': str(tcd), 'imports': text_imports}
    (root / 'scripts' / 'SafeSweep.lean').write_text(
        'import M.A\n\ndef theoremHeader : String :=\n  "import M.A\\nimport M.W\\n\\n"\n')
    (root / 'scripts' / 'sweep_witness.py').write_text('import helper\nimport os\n')
    (root / 'scripts' / 'helper.py').write_text('# a helper\n')
    built = root / W.OLEAN / 'M'
    built.mkdir(parents=True)
    (built / 'A.olean').write_bytes(b'a')
    (built / 'W.olean').write_bytes(b'w')
    (o / 'theorems').mkdir(parents=True)
    (o / 'src').mkdir()
    (o / 'src' / 't.mojo').write_text(VSRC)
    row = {'source': 't.mojo', 'path': 't.mojo', 'function': 'vector_addition', 'line': VLINE}
    kc = 'file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'

    def keep(source: str):
        (o / 'kept.tsv').write_text(kc + f'a.ll\t{source}\tvector_addition\tk1\ts1\tsm_90\tt.mojo\t'
                                    f'{VLINE}\nb.ll\tt.mojo\tvector_addition\tk2\ts2\tsm_90\t'
                                    f't.mojo\t{VLINE}\n')
    keep('t.mojo')

    laid_reads = layout_lib(o / 'lib')

    def order(text: str):
        d = W.sha(text)
        (o / 'order.tsv').write_text(f'rank\tpath\town\n# read\tt.mojo\t{d}\t{o}/src/t.mojo\n'
                                     + laid_reads + OWN_ROW)
        return d
    d0 = order(VSRC)
    lr2 = layout_read('TileTensor', 'row_major')
    w0, rd0 = W.witness_row(o / 'src', o / 'lib', 'max/kernels/src', row, W.order_reads(o))
    check('witness_row: the source at order.tsv\'s digest is read, and recorded (as a set)',
          unordered((w0, rd0)), unordered((
              'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
              [f't.mojo={d0}'] + probed('max.gpu.host', '', *ROOTS) + lr2[:-1] +
              probed('std.math', '', *ROOTS) + lr2[-1:] + closure_read())))
    check('witness_row: a source order.tsv records no digest of (no `# read` line) is refused',
          W.witness_row(o / 'src', o / 'lib', 'max/kernels/src', row, {}),
          ('unresolved: t.mojo: order.tsv records no digest of it (its `# read` lines): order '
           'again', []))
    lr = env['o'] / 'witness-row'
    (lr / 'lib' / 'max' / 'kernels' / 'src').mkdir(parents=True)
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'l.mojo').write_text(LSRC)
    ltest = TEST.replace(LAUNCHER_IMPORT, 'from l import launcher\n')
    (lr / 't.mojo').write_text(ltest)
    layout_lib(lr / 'lib')
    lr_reads = {rel: W.sha(t) for t, rel in LAYOUT_FILES}
    lrow = {'source': 't.mojo', 'path': 'max/kernels/src/l.mojo', 'function': 'k', 'line': LLINE}
    lreads = {'t.mojo': W.sha(ltest), 'max/kernels/src/l.mojo': W.sha(LSRC), **lr_reads}
    check('witness_row: a launch in the library file, its launcher\'s parameters bound by the '
          'test\'s call (the test read first, then the library file with the test as its caller)',
          unordered(W.witness_row(lr, lr / 'lib', 'max/kernels/src', lrow, lreads)),
          unordered(('grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
                     [f't.mojo={lreads["t.mojo"]}', f'max/kernels/src/l.mojo={W.sha(LSRC)}'] +
                     probed('max.gpu.host', *ROOTS) + ['l.mojo=-', 'l/__init__.mojo=-'] +
                     lr2[:-1] + probed('max.gpu.host', '') + lr2[-1:] +
                     probed('std.math', *ROOTS) + closure_read(False))))
    wrap = ('from l import launcher\ndef wrap(x: TileTensor, m: Int, ctx: DeviceContext):\n'
            '    launcher(x, m, ctx)\n')
    test2 = TEST.replace('launcher(', 'wrap(').replace(LAUNCHER_IMPORT, 'from w import wrap\n')
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'w.mojo').write_text(wrap)
    (lr / 't2.mojo').write_text(test2)
    wrow = {'source': 't2.mojo', 'path': 'max/kernels/src/l.mojo', 'function': 'k',
            'line': LLINE}
    wreads = {**lreads, 't2.mojo': W.sha(test2), 'max/kernels/src/w.mojo': W.sha(wrap)}
    via = W.wrappers(f'k@max/kernels/src/l.mojo:{LLINE}<max/kernels/src/w.mojo:wrap,'
                     f'k@max/kernels/src/m.mojo:{LLINE}<max/kernels/src/v.mojo:wrap,'
                     'k@max/kernels/src/l.mojo:2<max/kernels/src/x.mojo:wrap,'
                     'j@max/kernels/src/l.mojo:5<max/kernels/src/u.mojo:other,'
                     f'k@max/kernels/src/l.mojo:{LLINE}<-', 'k', 'max/kernels/src/l.mojo', LLINE)
    check('witness_row: a launch in a library file whose launcher a third file\'s function calls '
          '(order.tsv\'s wrapper of the row\'s function at its path, `wrappers`: not another '
          'function\'s, not another path\'s, not the path itself), the wrapper\'s parameters '
          'bound by the test\'s call (reads as sets); the controls, no wrapper file named (the '
          'test\'s import closure, read since its calls of DeviceContext\'s methods are not '
          'resolved, holds w.mojo: its call of the launcher is read, the same witness), and one '
          'order.tsv records no digest of',
          [via, unordered(W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow, wreads, via)),
           unordered(W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow, wreads)),
           W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow,
                         {k: v for k, v in wreads.items() if not k.endswith('w.mojo')}, via)],
          [['max/kernels/src/w.mojo'],
           unordered(wrapped := (
               'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
               [f't2.mojo={W.sha(test2)}', f'max/kernels/src/w.mojo={W.sha(wrap)}',
                f'max/kernels/src/l.mojo={W.sha(LSRC)}'] + probed('max.gpu.host', *ROOTS) +
               ['w.mojo=-', 'w/__init__.mojo=-'] + lr2[:-1] + probed('max.gpu.host', '') +
               lr2[-1:] + probed('std.math', *ROOTS) + closure_read(False))),
           unordered(wrapped),
           ('unresolved: max/kernels/src/w.mojo: order.tsv records no digest of it (its `# read` '
            'lines): order again',
            [f't2.mojo={W.sha(test2)}'])])
    direct = ('from max.gpu.host import DeviceContext\nfrom w3 import go\nfrom k2 import k2\n'
              'def main(ctx: DeviceContext):\n'
              '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
              '    ctx.enqueue_function[k2](buf, grid_dim=1, block_dim=4)\n    go(ctx)\n')
    w3 = ('from max.gpu.host import DeviceContext\nfrom k2 import k2\n'
          'def go(ctx: DeviceContext):\n'
          '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '    ctx.enqueue_function[k2](buf, grid_dim=1, block_dim=8)\n')
    k2 = 'def k2(p: UnsafePointer[Float32]):\n    pass\n'
    (lr / 't3.mojo').write_text(direct)
    # the controls' test imports the agreeing w4's go, not w3's: a file the test imports is of
    # its import closure, read for its launches since the calls of DeviceContext's methods are
    # calls the graph does not resolve (`import_closure`)
    agree = direct.replace('from w3 import go', 'from w4 import go')
    (lr / 't5.mojo').write_text(agree)
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'w3.mojo').write_text(w3)
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'w4.mojo').write_text(w3.replace('=8)', '=4)'))
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'k2.mojo').write_text(k2)
    drow = {'source': 't3.mojo', 'path': 'max/kernels/src/k2.mojo', 'function': 'k2',
            'line': '1'}
    dreads = {'t3.mojo': W.sha(direct), 'max/kernels/src/w3.mojo': W.sha(w3),
              'max/kernels/src/w4.mojo': W.sha(w3.replace('=8)', '=4)')),
              'max/kernels/src/k2.mojo': W.sha(k2)}
    arow, areads = dict(drow, source='t5.mojo'), {**dreads, 't5.mojo': W.sha(agree)}
    check('witness_row: the test\'s direct launch and a wrapper\'s launch of the same kernel at '
          'another block are unresolved, both named; the control, a test of a wrapper whose '
          'launch agrees (credited, every file read recorded, as a set)',
          [W.witness_row(lr, lr / 'lib', 'max/kernels/src', drow, dreads,
                         ['max/kernels/src/w3.mojo'])[0],
           unordered(W.witness_row(lr, lr / 'lib', 'max/kernels/src', arow, areads,
                                   ['max/kernels/src/w4.mojo']))],
          ['unresolved: the launch of k2 in t3.mojo gives `grid 1 1 1; block 4 1 1; buf 4 8` and '
           'the one in max/kernels/src/w3.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the step '
           'credits one launch only when every file read that launches it agrees',
           unordered(('grid 1 1 1; block 4 1 1; buf 4 8',
                      [f'{p}={areads[p]}' for p in ('t5.mojo', 'max/kernels/src/w4.mojo',
                                                    'max/kernels/src/k2.mojo')] +
                      ['k2.mojo=-', 'k2/__init__.mojo=-'] + probed('max.gpu.host', '', *ROOTS) +
                      probed('w4', '')))])
    src4 = lr / 'lib' / 'max' / 'kernels' / 'src'
    two = ('from max.gpu.host import DeviceContext, DeviceBuffer\n\n'
           'def launch_a(ctx: DeviceContext, buf: DeviceBuffer[DType.float32]):\n'
           '    def k(x: Int):\n        pass\n'
           '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n\n'
           'def launch_b():\n    def k(x: Int):\n        pass\n'
           '    with DeviceContext() as ctx:\n'
           '        var b = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '        ctx.enqueue_function[k](b, grid_dim=1, block_dim=8)\n')
    ov = ('from max.gpu.host import DeviceContext\ndef k(x: Int):\n    pass\n'
          'def k(x: Float32):\n    pass\ndef main(ctx: DeviceContext):\n'
          '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')
    t4 = ('from max.gpu.host import DeviceContext\nfrom two import launch_a\n'
          'def main(ctx: DeviceContext):\n'
          '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n    launch_a(ctx, buf)\n')
    (src4 / 'two.mojo').write_text(two)
    (src4 / 'ov.mojo').write_text(ov)
    (lr / 't4.mojo').write_text(t4)
    ka, kb = [str(i + 1) for i, x in enumerate(two.split('\n')) if x == '    def k(x: Int):']
    treads = {'t4.mojo': W.sha(t4), 'max/kernels/src/two.mojo': W.sha(two),
              'max/kernels/src/ov.mojo': W.sha(ov)}
    trow = {'source': 't4.mojo', 'path': 'max/kernels/src/two.mojo', 'function': 'k', 'line': ka}
    cell = f'k@max/kernels/src/two.mojo:{ka}{{}}<max/kernels/src/two.mojo:launch_a'

    def wr(r, reads=treads, via=(), reaches=None):
        return W.witness_row(lr, lr / 'lib', 'max/kernels/src', r, reads, via, reaches)[0]
    check('witness_row: the witness is read from the definition at the kept row\'s line: two '
          f'definitions of k in one file (lines {ka} and {kb}, nested in two launchers), one '
          'launched at 4 and one at 8, each row its own; two top-level definitions of k, the row '
          'one of them (unresolved: an overloaded name); a row with no line; order.tsv\'s entry '
          'of the definition through a may-edge `?` (a source candidate) or of no universe '
          'definition `:-` (unresolved); the control, the entry through must-edges at the line',
          [wr(trow), wr(dict(trow, line=kb)),
           wr(dict(trow, path='max/kernels/src/ov.mojo', source='max/kernels/src/ov.mojo',
                   line='2')),
           wr(dict(trow, line='-')),
           wr(trow, reaches=cell.format('?')),
           wr(trow, reaches=cell.format('').replace(f':{ka}<', ':-<')),
           wr(trow, reaches=cell.format(''))],
          ['grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 8 1 1; buf 4 8',
           'unresolved: the launch of k at max/kernels/src/ov.mojo:8 names one of 2 definitions '
           'of k in max/kernels/src/ov.mojo (lines 2, 4): the step does not tell which an '
           'overloaded name denotes',
           'unresolved: the kept row names no definition of k (its path and line): the step '
           'reads the launches of the definition at the row\'s line',
           candidate('k', 'max/kernels/src/two.mojo', ka, 't4.mojo'),
           'unresolved: order.tsv\'s entry k@max/kernels/src/two.mojo:-<max/kernels/src/'
           f'two.mojo:launch_a may reach the definition of k at max/kernels/src/two.mojo:{ka} (a '
           'definition that is no universe definition): the step does not read which it reaches',
           'grid 1 1 1; block 4 1 1; buf 4 8'])
    check('witness_row: the definition\'s file missing, the test launching the kernel '
          '(unresolved, named); the control, the file there (the test of w4, agreeing)',
          [W.witness_row(lr, lr / 'lib', 'max/kernels/src',
                         dict(drow, path='max/kernels/src/gone.mojo'),
                         {**dreads, 'max/kernels/src/gone.mojo': W.sha(k2)}),
           W.witness_row(lr, lr / 'lib', 'max/kernels/src', arow, areads)[0]],
          [('unresolved: max/kernels/src/gone.mojo: no file', [f't3.mojo={dreads["t3.mojo"]}']),
           'grid 1 1 1; block 4 1 1; buf 4 8'])
    (o / 'witness.tsv').write_text(f'file\tsha256\tkernel\twitness\na.ll\ts1\tk1\t{w0}\n')
    body = 'import M.A\nimport M.W\n\nmojo_safe safe_k := x\n'
    text = theorem_file('safe_k', body)
    d = W.hashlib.sha256(text).hexdigest()
    (o / 'theorems' / f'{d}.lean').write_bytes(text)
    cl = W.closure(root, o / 'theorems' / f'{d}.lean')
    rev0 = safe_sweep.revision(root)

    def write(*rows):
        (o / 'proofs.tsv').write_text('\t'.join(W.PROOF_COLS) + '\n' + '\n'.join(
            '\t'.join(r) for r in rows) + '\n')
    rdr, ol = W.reader(root), W.oleans(root, o / 'theorems' / f'{d}.lean', tc())
    proved = ['a.ll', 's1', 'k1', 'r1', rdr, f't.mojo;vector_addition;t.mojo;{VLINE}',
              f't.mojo={d0}', '-', f't.mojo={d0}',
              W.sha(w0), cl, ol, 'proved', '', d, '3.0', '100', '90', ck := W.checker(root, tc())]
    fail = ['b.ll', 's2', 'k2', 'r1', rdr, f't.mojo;vector_addition;t.mojo;{VLINE}', '-', '-',
            '-', '-', '-', '-',
            'automation failure', 'the witness: unresolved: n', '-', '-', '-', '-', '-']
    write(proved, fail)
    pr = W.proofs(o, root, tc())
    check('proofs: the control, a proved row with its theorem file, sources, witness, import '
          'closure and checker as checked; a failure',
          pr, {('s1', 'k1', 'r1'): ('proved', ''),
               ('s2', 'k2', 'r1'): ('automation failure', 'the witness: unresolved: n')})
    # the checker's `lean` binary changed since the check (a byte appended), then put back
    lean = tcd / 'bin' / 'lean'
    b0 = lean.read_bytes()
    lean.write_bytes(b0 + b'x')
    got = [W.proofs(o, root, tc())[('s1', 'k1', 'r1')], ck1 := W.checker(root, tc())]
    lean.write_bytes(b0)
    got.append(W.proofs(o, root, tc())[('s1', 'k1', 'r1')])
    check('proofs: the checker\'s `lean` binary changed since the check: check again, both digests '
          'named; the control, its bytes put back: proved',
          got, [('automation failure', 'the witness: check again (the checker (the `lean` binary '
                 f'and the libraries it loads) is at digest {ck1[:16]} now, the row was checked '
                 f'by {ck[:16]})'), ck1, ('proved', '')])
    mode = 'the mode applies (x): coversEntry holds' + W.NO_LAUNCH
    att = [{'sha256': 's1', 'kernel': 'k1', 'revision': 'r1', 'outcome': 'automation failure',
            'reason': mode},
           {'sha256': 's2', 'kernel': 'k2', 'revision': 'r1', 'outcome': 'automation failure',
            'reason': mode},
           {'sha256': 's1', 'kernel': 'k1', 'revision': 'r0', 'outcome': 'automation failure',
            'reason': mode}]
    check('applied: proved, the witness\'s reason in place of no admitted launch, another '
          'revision unchanged', [(a['outcome'], a['reason']) for a in W.applied(att, pr)],
          [('proved', 'the mode applies (x): coversEntry holds; the witness\'s theorem checked '
            'by Lean at the test\'s geometry and sizes, zero-filled memory (proofs.tsv, '
            'theorems/)'),
           ('automation failure', 'the mode applies (x): coversEntry holds; the witness: '
            'unresolved: n'),
           ('automation failure', mode)])
    # a host-only change: the launch's block 5 to 32, the kernel's IR (digest s1) unchanged
    host = VSRC.replace('BLOCK_SIZE = 5', 'BLOCK_SIZE = 32')
    (o / 'src' / 't.mojo').write_text(host)
    check('witness_row: a source changed since order is refused before it is read',
          W.witness_row(o / 'src', o / 'lib', 'max/kernels/src', row, W.order_reads(o)),
          (f'unresolved: t.mojo: its bytes are at digest {W.sha(host)}, order.tsv records {d0}: '
           'order again', []))
    d1 = order(host)
    w1, _ = W.witness_row(o / 'src', o / 'lib', 'max/kernels/src', row, W.order_reads(o))
    check('proofs: after a host-only change (block 5 to 32, the IR unchanged) and order again: '
          'check again, not proved', [w1, W.proofs(o, root, tc())[('s1', 'k1', 'r1')]],
          ['grid 1 1 1; block 32 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           ('automation failure', f'the witness: check again (t.mojo: order.tsv records {d1}, the '
            f'witness read {d0})')])
    order(VSRC)
    (o / 'src' / 't.mojo').write_text(VSRC)
    (o / 'witness.tsv').write_text(f'file\tsha256\tkernel\twitness\na.ll\ts1\tk1\t{w1}\n')
    check('proofs: witness.tsv\'s witness of the row changed (its sources not): check again',
          W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          ('automation failure', 'the witness: check again (witness.tsv\'s witness of the row is '
           'not the one checked)'))
    (o / 'witness.tsv').write_text(f'file\tsha256\tkernel\twitness\na.ll\ts1\tk1\t{w0}\n')
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 2\n')
    check('a module the theorem header imports changed (imported only inside the header\'s '
          'string): the revision moves, and the proved row is to check again',
          [safe_sweep.revision(root) != rev0, W.proofs(o, root, tc())[('s1', 'k1', 'r1')]],
          [True, ('automation failure', 'the witness: check again (a module the theorem imports, '
                  'or a pin, changed (its import closure\'s digest))')])
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 1\n')
    check('proofs: everything back as checked: proved again (the control)',
          W.proofs(o, root, tc())[('s1', 'k1', 'r1')], ('proved', ''))
    again = ('automation failure', 'the witness: check again ({})')
    # the kept row of the digest and kernel now reads another source, u.mojo at block 32 (the
    # IR digest unchanged): the theorem checked at t.mojo's launch is not credited to it
    (o / 'src' / 'u.mojo').write_text(host)
    (o / 'order.tsv').write_text(f'rank\tpath\town\n# read\tt.mojo\t{d0}\t{o}/src/t.mojo\n'
                                 f'# read\tu.mojo\t{d1}\t{o}/src/u.mojo\n' + laid_reads + OWN_ROW)
    keep('u.mojo')
    check('proofs: the kept row of the digest and kernel now reads another source (u.mojo, block '
          '32, the IR digest unchanged), every file the witness read unchanged: check again',
          W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          (again[0], again[1].format('kept.tsv\'s row of the digest and kernel reads '
                                     f'u.mojo;vector_addition;t.mojo;{VLINE}, the witness '
                                     f'read t.mojo;vector_addition;t.mojo;{VLINE}')))
    write(proved[:5] + [f'u.mojo;vector_addition;t.mojo;{VLINE}'] + proved[6:], fail)
    check('proofs: a row whose kept key is the kept row\'s (u.mojo) but whose witness read only '
          't.mojo: check again', W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          (again[0], again[1].format('the witness read no file of the kept row\'s source '
                                     'u.mojo')))
    keep('t.mojo')
    (o / 'kept.tsv').write_text((o / 'kept.tsv').read_text().replace(
        f'\tt.mojo\t{VLINE}\n', f'\td.mojo\t{VLINE}\n', 1))
    write(proved[:5] + [f't.mojo;vector_addition;d.mojo;{VLINE}'] + proved[6:], fail)
    check('proofs: a row whose kept key names the definition\'s file d.mojo, whose witness read '
          'only t.mojo: check again', W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          (again[0], again[1].format('the witness read no file of the kept row\'s definition '
                                     'd.mojo')))
    write(proved, fail)
    keep('t.mojo')
    order(VSRC)
    # the witness reader moved (the revision, SafeSweep.lean's import closure, not)
    for f, changed in (('helper.py', '# a helper, changed\n'),
                    ('sweep_witness.py', 'import helper\nimport os\n# changed\n')):
        was = (root / 'scripts' / f).read_text()
        (root / 'scripts' / f).write_text(changed)
        check(f'proofs: scripts/{f} changed (the witness reader, or a module it imports; the '
              'revision unchanged): check again',
              [safe_sweep.revision(root) == rev0, W.proofs(o, root, tc())[('s1', 'k1', 'r1')]],
              [True, (again[0], again[1].format(f'the witness reader is at {W.reader(root)}, the '
                                                f'row was read by {rdr}'))])
        (root / 'scripts' / f).write_text(was)
    (built / 'W.olean').write_bytes(b'w, rebuilt')
    check('proofs: a built module the theorem imports changed (M/W.olean; the sources and the '
          'closure not): check again', W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          (again[0], again[1].format('a built module the theorem imports changed (the digest of '
                                     'the files the loader reads for them)')))
    (built / 'W.olean').write_bytes(b'w')
    check('proofs: the reader, kept row and built modules back as checked: proved (the control)',
          W.proofs(o, root, tc())[('s1', 'k1', 'r1')], ('proved', ''))
    # the package's built module changed in place, then missing; the toolchain's Init changed
    po, got = pkg / W.OLEAN / 'P.olean', []
    for f, b in ((po, b'p, rebuilt'), (po, None), (tcd / 'lib' / 'lean' / 'Init.olean', b'i2')):
        was = f.read_bytes()
        f.unlink() if b is None else f.write_bytes(b)
        got.append(W.proofs(o, root, tc())[('s1', 'k1', 'r1')])
        f.write_bytes(was)
    changed = again[1].format('a built module the theorem imports changed (the digest of the '
                              'files the loader reads for them)')
    check('proofs: a package\'s built module the theorem imports (P, through M.A) changed in '
          'place, then missing; the toolchain\'s Init.olean changed: check again each',
          got, [(again[0], changed),
                (again[0], again[1].format('a built module the theorem imports is not there (the '
                                           'module P: no build directory holds P)')),
                (again[0], changed)])
    two = root / W.PACKAGES / 'two' / W.OLEAN
    two.mkdir(parents=True)
    (two / 'P.olean').write_bytes(b'p')

    def why():
        try:
            return W.built(root, o / 'theorems' / f'{d}.lean', tc())
        except W.Unbuilt as e:
            return str(e)
    refused = [why()]
    shutil.rmtree(root / W.PACKAGES / 'two')
    check('built: a module whose first component two build directories hold: refused', refused,
          ['the module P: 2 build directories hold P (.lake/packages/pkg/.lake/build/lib/lean, '
           '.lake/packages/two/.lake/build/lib/lean)'])
    r = tc()
    mods, same = sorted(W.built(root, o / 'theorems' / f'{d}.lean', r)), \
        W.oleans(root, o / 'theorems' / f'{d}.lean', r) == ol
    check('oleans: the modules the theorem\'s check loads, the package\'s and the toolchain\'s '
          'too, their digests the same at a second call (the control)',
          [mods, same, W.oleans(root, o / 'theorems' / f'{d}.lean', r) == ol,
           W.proofs(o, root, tc())[('s1', 'k1', 'r1')]],
          [['Init', 'M.A', 'M.W', 'P'], True, True, ('proved', '')])
    # a module that gains an import between two rows, one run's counts kept across them: the
    # package's P (outside the repository's import closure) now imports Q (its .olean there); then
    # back
    (pkg / 'Q.lean').write_text('def q := 1\n')
    (pkg / W.OLEAN / 'Q.olean').write_bytes(b'q')
    r, th = tc(), o / 'theorems' / f'{d}.lean'
    first = [sorted(W.built(root, th, r)), W.oleans(root, th, r) == ol]
    (pkg / 'P.lean').write_text('import Q\ndef p := 1\n')
    second = [sorted(W.built(root, th, r)), W.oleans(root, th, r) == ol,
              W.proofs(o, root, r)[('s1', 'k1', 'r1')]]
    (pkg / 'P.lean').write_text('def p := 1\n')
    (pkg / 'Q.lean').unlink()
    (pkg / W.OLEAN / 'Q.olean').unlink()
    check('built: a package\'s module (P) that gains an import (Q) between two rows of one run: '
          'the second row\'s modules and digests include it (its imports read again), so the '
          'proved row is to check again; the control, before',
          [first, second],
          [[['Init', 'M.A', 'M.W', 'P'], True],
           [['Init', 'M.A', 'M.W', 'P', 'Q'], False,
            (again[0], again[1].format('a built module the theorem imports changed (the digest '
                                       'of the files the loader reads for them)'))]])
    # two definitions of one name in one file: kept.tsv's row now of the one at line 7
    (o / 'kept.tsv').write_text((o / 'kept.tsv').read_text().replace(f'\tt.mojo\t{VLINE}\n',
                                                                 '\tt.mojo\t7\n', 1))
    got = [W.proofs(o, root, tc())[('s1', 'k1', 'r1')]]
    keep('t.mojo')
    # order.tsv's `reaches` cell of t.mojo selects wrapper w1.mojo, then w2.mojo; a row read
    # through w1.mojo
    for w in ('w1', 'w2'):
        (o / 'src' / f'{w}.mojo').write_text(f'# {w}\n')
    reach = (f'rank\tpath\treaches\n# read\tt.mojo\t{d0}\t-\n'
             f'# read\tw1.mojo\t{W.sha("# w1" + chr(10))}\t-\n'
             f'# read\tw2.mojo\t{W.sha("# w2" + chr(10))}\t-\n'
             f'0\tt.mojo\tvector_addition@t.mojo:{VLINE}<{{}}.mojo:wrap\n')
    write(proved[:6] + [f'{proved[6]},w1.mojo={W.sha("# w1" + chr(10))}', 'w1.mojo',
                        f'{proved[8]},w1.mojo={W.sha("# w1" + chr(10))}'] + proved[9:], fail)
    for w in ('w1', 'w2'):
        (o / 'order.tsv').write_text(reach.format(w))
        got.append(W.proofs(o, root, tc())[('s1', 'k1', 'r1')])
    check('proofs: kept.tsv\'s row now of the other definition of the name in the file (line 7, '
          'not 1); order.tsv\'s `reaches` cell changed to select another wrapper (w2.mojo, the '
          'witness read through w1.mojo): check again each; the control, the cell as read',
          [got[0], got[2], got[1]],
          [(again[0], again[1].format('kept.tsv\'s row of the digest and kernel reads '
                                      't.mojo;vector_addition;t.mojo;7, the witness read '
                                      f't.mojo;vector_addition;t.mojo;{VLINE}')),
           (again[0], again[1].format('order.tsv\'s `reaches` cell of t.mojo selects the '
                                      'wrappers w2.mojo, the witness read through w1.mojo')),
           ('proved', '')])
    write(proved, fail)
    order(VSRC)
    (o / 'theorems' / f'{d}.lean').write_bytes(text + b'-- changed\n')
    check('proofs: a proved row whose theorem file changed is to check again',
          W.proofs(o, root, tc())[('s1', 'k1', 'r1')],
          ('automation failure', f'the witness: check again (theorems/{d}.lean is missing or '
           'changed)'))
    (o / 'proofs.tsv').write_text('file\tsha256\tkernel\trevision\toutcome\treason\ttheorem\t'
                                  f'seconds\trss_kb\na.ll\ts1\tk1\tr1\tproved\t\t{d}\t3.0\t100\n')
    check('proofs: a row of the earlier format (no sources, witness or closure) is skipped',
          W.proofs(o, root, tc()), {})
    W.PINNED_NAMES.clear()
    W.PINNED_NAMES.update(was_names)
    return {}


def part_run(env: dict) -> dict:
    """`unbuilt` and `cmd_witness` on a Lake project in the temporary directory (one module `M.A`
    and `M.W`, which imports it; this repository's `lean-toolchain`; built by `lake build M.W`),
    the theorems step and the check through a fake wrapper (a shell script that copies a prepared
    theorems.tsv and theorem file, or writes the check's log, and never runs Lean): `unbuilt` of
    the built project (None) and after M/A.lean changed without a rebuild (Lake's `--no-build`
    exits 3); the step refused when the compile evidence is (`deps`) or order.tsv is missing,
    nothing written; the pinned files (`pinned_lib`) of another digest, missing or no library,
    the file that defines Dim among them: refused, nothing written, no table; a pinned overload whose parameter gains `mut` makes the
    call a write; the control, proved, its row with the reader, kept row and the .olean
    digest; a source changed without a rebuild, refused before the check; a launcher's caller in
    a third file, read through order.tsv's wrapper, which its row records; the witness reader
    changed while the sources are read or the theorems generated (refused, nothing written or the
    files put back) and the control; an .olean missing (refused unchecked); an .olean changed
    during the check (of the same size, inode and times too) or moved away, not credited; an
    unresolved witness longer than theorems.tsv's reason, whole in proofs.tsv."""
    was_names = pinned_names()
    import contextlib
    import io
    import os
    import sys
    check, lk = env['check'], env['o'] / 'lk'
    (lk / 'M').mkdir(parents=True)
    (lk / 'lakefile.toml').write_text('name = "t"\n\n[[lean_lib]]\nname = "M"\n')
    shutil.copy(pathlib.Path(__file__).resolve().parent.parent / 'lean-toolchain', lk)
    (lk / 'M' / 'A.lean').write_text('def a := 1\n')
    (lk / 'M' / 'W.lean').write_text('import M.A\ndef w := a\n')
    (lk / 'scripts').mkdir()
    (lk / 'scripts' / 'sweep_witness.py').write_text('# the reader\n')

    def build():
        return subprocess.run(['timeout', '600', 'lake', 'build', 'M.W'], cwd=lk,
                              capture_output=True, text=True).returncode
    b = build()
    th = lk / 'th.lean'
    th.write_text('import M.W\n\nexample : w = 1 := rfl\n')
    ok = W.unbuilt(lk, th, 120)
    (lk / 'M' / 'A.lean').write_text('def a := 2\n')
    stale = ('the modules the theorem imports (M.W) are not built from their sources now (`lake '
             'build --no-build` exited 3: error: target is out-of-date and needs to be rebuilt; '
             'M.A): not checked, not credited')
    check('unbuilt: the built project: None; M/A.lean changed without a rebuild (M.W imports it): '
          'refused, Lake\'s exit 3 and the module to rebuild named',
          [b, ok, W.unbuilt(lk, th, 120)], [0, None, stale])
    st = env['o'] / 'run'
    (st / 'src').mkdir(parents=True)
    (st / 'theorems').mkdir()
    (st / 'src' / 't.mojo').write_text(VSRC)
    (st / 'kept.tsv').write_text('file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'
                                 f'a.ll\tt.mojo\tvector_addition\tk1\ts1\tsm_90\tt.mojo\t{VLINE}\n')
    (st / 'attempts.tsv').write_text('sha256\tkernel\trevision\toutcome\treason\n'
                                     's1\tk1\tr1\tautomation failure\tthe mode applies (x)\n')
    text = theorem_file('safe_k', 'import M.W\n\nmojo_safe safe_k := x\n')
    d = W.hashlib.sha256(text).hexdigest()
    prep = env['o'] / 'prep'
    prep.mkdir()
    (prep / f'{d}.lean').write_bytes(text)
    (prep / 'theorems.tsv').write_text(f'file\tsha256\tkernel\ttheorem\treason\na.ll\ts1\tk1\t{d}\t'
                                       '\n')
    want = W.record(text)

    def wrapper(name: str, during: str = '', gen: str = '', to: pathlib.Path = st) -> str:
        s = env['o'] / f'{name}.sh'
        s.write_text('#!/bin/sh\nlog=$1\ncase " $* " in\n*" --theorems "*)\n'
                     f'  cp {prep}/theorems.tsv {to}/\n  cp {prep}/{d}.lean {to}/theorems/\n'
                     f'  {gen}exit 0;;\nesac\n{during}printf "%s\\n" "{want}" > "$log"\n'
                     'echo 0 > "$log.exit"\n')
        s.chmod(0o755)
        return f'{s} {env["o"]}/{name}-{{n}}.log'

    plib = env['o'] / 'plib'
    pins, plaid = pinned_lib(plib), layout_lib(plib)
    plaid += pinned_reads(plib, pins)

    def run(wrap: str, deps=None, lib=plib, pin=pins):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            e = W.cmd_witness(st, st / 'src', lib, 'max/kernels/src', 'r1', lk, 60, wrap, None,
                              deps, pin)
        f = st / 'proofs.tsv'
        rows = W.rows_of(f.read_text()) if f.is_file() else []
        return e, out.getvalue(), rows
    e, out, _ = run(wrapper('ok'))
    check('cmd_witness: no order.tsv: refused, nothing checked or written',
          [e, out.strip(), (st / 'witness.tsv').is_file()],
          [1, f'witness: {st}/order.tsv is missing: order and keep first; nothing checked', False])
    # an order.tsv another revision of the order step's code wrote, and one of format 5: refused
    # before the compile evidence or any source is read, saying what to run
    other = []
    for line in (sweep_graph.order_line('0' * 40, 'feedface' * 2),
                 f'# format 5: `reaches` lists ...; universe.tsv at modular/modular@{"0" * 40}.'):
        (st / 'order.tsv').write_text(f'rank\tpath\n{line}\n# read\tt.mojo\t{W.sha(VSRC)}\t-\n'
                                     + plaid)
        e, out, _ = run(wrapper('ok'), lambda *a: other.append(a))
        other.append([e, out.strip(), (st / 'witness.tsv').is_file()])
    check('cmd_witness: an order.tsv of another producer revision, of format 5: refused, nothing '
          'checked or written, the compile evidence not read',
          other,
          [[1, 'witness: order.tsv\'s graph was written by the order step\'s code at '
            f'feedfacefeedface, the running code is at {W.producer()}: {sweep_graph.RUN_ORDER}; '
            'nothing checked', False],
           [1, 'witness: order.tsv is of format 5, not 6 (format 6 records the revision of the '
            f'code that wrote its graph, no earlier one does): {sweep_graph.RUN_ORDER}; nothing '
            'checked', False]])
    (st / 'order.tsv').write_text(f'rank\tpath\town\n{sweep_graph.order_line("0" * 40)}\n'
                                 f'# read\tt.mojo\t{W.sha(VSRC)}\t-\n' + plaid + OWN_ROW)
    seen = []

    def refuse(*a):
        seen.append(a)
        return 't.mojo: its compile records no dependency snapshot: compile it again'
    e, out, _ = run(wrapper('ok'), refuse)
    check('cmd_witness: the compile evidence refused (`deps`, called once with the state, the '
          'sources and order.tsv\'s text): refused, nothing checked or written',
          [e, out.strip(), (st / 'witness.tsv').is_file(), seen],
          [1, 'witness: t.mojo: its compile records no dependency snapshot: compile it again; '
           'nothing checked', False, [(st, st / 'src', (st / 'order.tsv').read_text())]])
    blib, gone = env['o'] / 'plib-byte', env['o'] / 'plib-gone'
    bpins = pinned_lib(blib, lambda ty, x: x.replace('(self, val)', '(self, val )')
                       if ty == 'DeviceBuffer' else x)
    pinned_lib(gone)
    (gone / W.PINNED_SRC['DeviceBuffer'][0]).unlink()
    ctx = plib / W.PINNED_SRC['DeviceContext'][0]

    def unpinned(lib, pin):
        W.use_pinned(fixture_table())
        e, out, rows = run(wrapper('ok'), lambda *a: None, lib, pin)
        return [e, out.strip(), (st / 'witness.tsv').is_file(), rows, dict(W.PINNED)]
    check('cmd_witness: the pinned files of another digest (the stand-in against the step\'s '
          'pins; a byte of the stand-in\'s DeviceBuffer changed against its own), one missing or '
          'no library: refused, nothing checked or written, no table',
          [unpinned(plib, None), unpinned(blib, pins), unpinned(gone, pins), unpinned(None, pins)],
          [[1, f'witness: {ctx} has sha256 {pins["DeviceContext"][1][:16]}, not the pinned '
            '33f64f79d18d3ccc (the pinned DeviceContext); nothing checked', False, [], {}],
           [1, f'witness: {blib / W.PINNED_SRC["DeviceBuffer"][0]} has sha256 '
            f'{bpins["DeviceBuffer"][1][:16]}, not the pinned {pins["DeviceBuffer"][1][:16]} (the '
            'pinned DeviceBuffer); nothing checked', False, [], {}],
           [1, f'witness: {gone / W.PINNED_SRC["DeviceBuffer"][0]} is missing (the pinned '
            'DeviceBuffer); nothing checked', False, [], {}],
           [1, 'witness: no library (--lib) to read the pinned DeviceContext and DeviceBuffer '
            'from; nothing checked', False, [], {}]])
    host, hctx = W.PINNED_FROM
    hrel, crel = W.PINNED_FROM[host][0], W.PINNED_FROM[hctx][0]
    ctxmod = W.module_of(W.PINNED_SRC['DeviceContext'][0])

    def table(lib, pin):
        try:
            return ['derived', {**W.pinned_table(lib, pin), **W.int_table(lib, pin)} ==
                    fixture_table()]
        except W.Unpinned as e:
            return ['refused', str(e).replace(str(lib) + '/', '')]

    def reexported(name, edit=None, drop=None):
        lib = env['o'] / f'plib-{name}'
        pin = pinned_lib(lib, edit)
        if drop:
            (lib / drop).unlink()
        return table(lib, pin)
    tys = {ty: p for ty, p in pins.items() if ty in W.PINNED_SRC}
    check('pinned: the two re-export modules: of another digest than the step\'s pins (the '
          'stand-in\'s, its types\' files pinned by theirs), re-exporting DeviceContext from '
          'another module, by an `as` alias, binding DeviceBuffer again after its import, or '
          'missing: refused, naming the module; the control, the table derived',
          [table(plib, tys),
           reexported('rb', lambda k, x: x.replace(f'from {ctxmod} import', 'from max.other import')
                      if k == host else x),
           reexported('rc', lambda k, x: x.replace('    DeviceContext,\n', '    DeviceContext as '
                                                   'Context,\n') if k == hctx else x),
           reexported('rd', lambda k, x: x + 'comptime DeviceBuffer = Int\n' if k == host else x),
           reexported('re', None, crel), reexported('rf')],
          [['refused', f'{hrel} has sha256 {pins[host][1][:16]}, not the pinned 7a72ec1d57f7ef13 '
            '(the pinned module max.gpu.host)'],
           ['refused', f'{hrel} does not re-export DeviceContext by one `from {ctxmod} import '
            'DeviceContext` (line 3; the pinned module\'s link to the pinned type)'],
           ['refused', f'{crel} does not re-export DeviceContext by one `from {ctxmod} import '
            'DeviceContext` (line 4; the pinned module\'s link to the pinned type)'],
           ['refused', f'{hrel}:18 binds DeviceBuffer again (the pinned module\'s link to the '
            'pinned type)'],
           ['refused', f'{crel} is missing (the pinned module max.gpu.host.device_context)'],
           ['derived', True]])
    drel = W.PINNED_DIM['Dim'][0]
    check('pinned: the file that defines Dim (`PINNED_DIM`) of another digest than the step\'s '
          'pin (the stand-in\'s, every other file pinned by its own), or missing: refused, '
          'naming it; the control, the table derived',
          [table(plib, {k: v for k, v in pins.items() if k != 'Dim'}),
           reexported('dm', None, drel), reexported('dk')],
          [['refused', f'{drel} has sha256 {pins["Dim"][1][:16]}, not the pinned e904e0122662edbb '
            '(the pinned Dim)'], ['refused', f'{drel} is missing (the pinned Dim)'],
           ['derived', True]])
    mlib = env['o'] / 'plib-mut'
    mpins = pinned_lib(mlib, lambda ty, x: x.replace('(self, dst_buf, src_ptr)',
                                                     '(self, mut dst_buf, src_ptr)', 1))
    copy = VADD.replace('(VECTOR_WIDTH)\n    var lhs_tensor', '(VECTOR_WIDTH)\n    '
                        'ctx.enqueue_copy(rhs_buffer, host.unsafe_ptr())\n    var lhs_tensor')

    def copied(lib, pin):
        W.load_pinned(lib, pin)
        return [W.PINNED['DeviceContext']['enqueue_copy'][1],
                laid(copy, 'vector_addition', 'a.mojo')]
    check('pinned: the pinned file\'s overload whose parameter gains `mut` (enqueue_copy at :1755, '
          'its dst_buf) changes the derived convention: the copy into a buffer is a write of it; '
          'the control, the copy\'s read',
          [copied(mlib, mpins), copied(plib, pins)],
          [['1755 self mut dst_buf src_ptr', 'unresolved: rhs_buffer (written after the binding '
            'that reaches its use, at a.mojo:11: an argument of ctx.enqueue_copy, whose pinned '
            'definition takes it as `mut dst_buf (:1755)`: the step does not follow writes)'],
           ['1755 self dst_buf src_ptr',
            'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10']])

    def widths(name, edit=None, drop=None, pin=None):
        lib = env['o'] / f'plib-dt-{name}'
        got = pinned_lib(lib, edit)
        if drop:
            (lib / W.PINNED_DTYPE[drop][0]).unlink()
        try:
            return ['derived', W.builtin_widths(lib, got if pin is None else pin) == W.WIDTH]
        except W.Unpinned as e:
            return ['refused', str(e).replace(str(lib) + '/', '')]
    pre, dt = (W.PINNED_DTYPE[k][0] for k in W.PINNED_DTYPE)
    member = '    comptime float64 = DType('

    def of(key, f):
        return lambda k, x: f(x) if k == key else x
    check('pinned: the builtin DType\'s widths derived from the prelude and dtype.mojo '
          '(`builtin_widths`): the stand-ins against the step\'s pins, a prelude with no import '
          'of DType, one with a `*` import, dtype.mojo with float64\'s constant f32, float64 '
          'defined twice, struct DType defined twice, dtype.mojo missing, no library: refused, '
          'named; the control, the stand-ins\' widths those of WIDTH (ui4, a width the step does '
          'not read, left out)',
          [widths('a', pin={}),
           widths('b', of('std.prelude', lambda x: x.replace('from std.builtin.dtype import '
                                                             'DType\n', ''))),
           widths('c', of('std.prelude', lambda x: x + 'from std.builtin.simd import *\n')),
           widths('d', of('std.builtin.dtype', lambda x: x.replace('constant<f64>',
                                                                   'constant<f32>'))),
           widths('e', of('std.builtin.dtype', lambda x: x.replace(
               member, x[x.index(member):x.index(')', x.index(member) + len(member)) + 2] +
               member))),
           widths('f', of('std.builtin.dtype', lambda x: x + 'struct DType:\n    pass\n')),
           widths('g', drop='std.builtin.dtype'), env['result'](W.builtin_widths, None),
           widths('h')],
          [['refused', f'{pre} has sha256 {W.sha(dtype_text("std.prelude"))[:16]}, not the pinned '
            f'{W.PINNED_DTYPE["std.prelude"][1][:16]} (the pinned module std.prelude)'],
           ['refused', f'{pre} does not re-export DType by one `from std.builtin.dtype import '
            'DType` (no import of it; the pinned module\'s link to the pinned type)'],
           ['refused', f'{pre}:{dtype_text("std.prelude").count(chr(10)) + 1} has a `*` import, '
            'which may bind DType again'],
           ['refused', f'{dt}: struct DType\'s members float64 (4, not 8) are not of the widths '
            'the step read by hand at the pinned file'],
           ['refused', f'{dt}: struct DType defines float64 twice'],
           ['refused', f'{dt} defines struct DType 2 times at the top level'],
           ['refused', f'{dt} is missing (the pinned module std.builtin.dtype)'],
           'raised Unpinned: no library (--lib) to read the builtin DType from',
           ['derived', True]])
    e, out, rows = run(wrapper('stale'), lambda *a: None)
    check('cmd_witness: an imported source changed without a rebuild: refused before the check',
          [e, [(r['outcome'], r['reason'], r['seconds']) for r in rows],
           (env['o'] / 'stale-x').exists()],
          [0, [('automation failure', 'the witness: ' + stale, '-')], False])
    (lk / 'M' / 'A.lean').write_text('def a := 1\n')
    b = build()
    e, out, rows = run(wrapper('ok'), lambda *a: None)
    th = st / 'theorems' / f'{d}.lean'
    check('cmd_witness: the control, the closure built: proved, the row with the reader, the kept '
          'row, the .olean digest and the checker\'s (the `lean` that ran the check and its '
          'libraries: `checker` now)',
          [b, e, [(r['outcome'], r['reader'], r['kept'], r['olean'], r['checker']) for r in rows]],
          [0, 0, [('proved', W.reader(lk), f't.mojo;vector_addition;t.mojo;{VLINE}',
                   W.oleans(lk, th), W.checker(lk, {}))]])
    marks = [l.split('\t') for l in (st / 'witness.tsv').read_text().split('\n')
             if l.startswith('#')]
    go = f't.mojo:{VSRC.split(chr(10)).index("    ctx.enqueue_function[vector_addition](") + 1}'
    claim = (f'ctx.enqueue_function at {go}, the overload at {sweep_complete.DEVICE_CONTEXT}:'
             '2703 at modular 483e1348 (declared raises at :2726, its raising documented at '
             ':2772): ' + sweep_complete.LAUNCHED)
    check('cmd_witness: the control\'s `# condition` line, then its `# launch` line (the enqueue '
          'call and the line of its overload that declares it raises: the request alone, its '
          'submission not observed); the proved row\'s reason: both',
          [[m[0] for m in marks], marks[1][3] if len(marks) > 1 else None,
           rows[0]['reason']],
          [['# condition', '# launch'], claim, f'{marks[0][3]}; {claim}' if marks else None])
    # the launcher's caller in a third file: order.tsv's cell as the order step writes it, the
    # chain through w.wrap naming l.mojo, which holds the launcher (on the chain, read)
    s2 = env['o'] / 'run2'
    lib = s2 / 'lib' / 'max' / 'kernels' / 'src'
    lib.mkdir(parents=True)
    (s2 / 'src').mkdir()
    (s2 / 'theorems').mkdir()
    wrap = ('from l import launcher\ndef wrap(x: TileTensor, m: Int, ctx: DeviceContext):\n'
            '    launcher(x, m, ctx)\n')
    test2 = TEST.replace('launcher(', 'wrap(').replace(LAUNCHER_IMPORT, 'from w import wrap\n')
    (lib / 'l.mojo').write_text(LSRC)
    (lib / 'w.mojo').write_text(wrap)
    (s2 / 'src' / 't2.mojo').write_text(test2)
    (s2 / 'kept.tsv').write_text('file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'
                                 'a.ll\tt2.mojo\tk\tk1\ts1\tsm_90\tmax/kernels/src/l.mojo\t'
                                 f'{LLINE}\n')
    (s2 / 'attempts.tsv').write_text((st / 'attempts.tsv').read_text())
    p2 = pinned_lib(s2 / 'lib')
    (s2 / 'order.tsv').write_text(
        f'rank\tpath\treaches\n{sweep_graph.order_line("0" * 40)}\n'
        f'# read\tt2.mojo\t{W.sha(test2)}\t-\n# read\tmax/kernels/src/l.mojo\t{W.sha(LSRC)}\t-\n'
        f'# read\tmax/kernels/src/w.mojo\t{W.sha(wrap)}\t-\n' + layout_lib(s2 / 'lib') +
        pinned_reads(s2 / 'lib', p2) +
        f'0\tt2.mojo\tk@max/kernels/src/l.mojo:{LLINE}<max/kernels/src/w.mojo:wrap:2>max/kernels/'
        'src/l.mojo\n')
    with contextlib.redirect_stdout(io.StringIO()):
        W.cmd_witness(s2, s2 / 'src', s2 / 'lib', 'max/kernels/src', 'r1', lk, 60,
                      wrapper('ok2', to=s2), None, lambda *a: None, p2)
    check('cmd_witness: the launcher\'s caller in a third file, read through the order row\'s '
          'wrapper (order.tsv\'s `reaches`, `wrappers`), the wrapper recorded (`via`)',
          [[r['witness'] for r in W.rows_of((s2 / 'witness.tsv').read_text())],
           [r['via'] for r in W.rows_of((s2 / 'proofs.tsv').read_text())]],
          [['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'], ['max/kernels/src/w.mojo']])
    olean = lk / W.OLEAN / 'M' / 'W.olean'
    # the witness reader changed during the run: while the sources are read (a hook in
    # witness_row), or while the theorems are generated (a hook in the wrapper's theorems step)
    rf = lk / 'scripts' / 'sweep_witness.py'
    was, r0, row = rf.read_text(), W.reader(lk), W.witness_row
    states = []

    def files():
        return [(st / n).read_bytes() if (st / n).is_file() else None
                for n in ('witness.tsv', 'theorems.tsv', 'proofs.tsv')]

    def hooked(*a):
        rf.write_text(was + '# changed\n')
        return row(*a)
    for hook in ('read', 'theorems'):
        for n in ('witness.tsv', 'theorems.tsv', 'proofs.tsv'):
            (st / n).write_text(f'# {n} of an earlier run\n')
        before = files()
        W.witness_row = hooked if hook == 'read' else row
        try:
            e, out, _ = run(wrapper(f'reader-{hook}', '', f'printf "# changed\\n" >> {rf}\n'
                                    if hook == 'theorems' else ''), lambda *a: None)
        finally:
            W.witness_row = row
        states.append([e, out.strip().split('\n')[-1], files() == before])
        rf.write_text(was)
    rf.write_text(was + '# changed\n')
    r1 = W.reader(lk)
    rf.write_text(was)
    e, out, rows = run(wrapper('reader-none'), lambda *a: None)
    states.append([e, [r['outcome'] for r in rows]])
    why = f'witness: the reader changed during the run (at {r0} when the step began, at {r1} now)'
    check('cmd_witness: the witness reader changed while the sources were read, or while the '
          'theorems were generated: refused, witness.tsv, theorems.tsv and proofs.tsv as they '
          'were; the control, no change: the row written',
          states, [[1, why + '; nothing written', True],
                   [1, why + '; witness.tsv and theorems.tsv put back, proofs.tsv not written',
                    True], [0, ['proved']]])
    away = olean.with_suffix('.away')
    olean.rename(away)
    try:
        e, out, rows = run(wrapper('gone'), lambda *a: None)
    finally:
        away.rename(olean)
    check('cmd_witness: a module the theorem imports whose .olean is missing: refused, not '
          'checked (no check log)',
          [e, [(r['outcome'], r['reason']) for r in rows],
           sorted(p.name for p in env['o'].glob('gone-*'))],
          [0, [('automation failure', 'the witness: the module M.W: its built module '
                '.lake/build/lib/lean/M/W.olean is missing: not checked, not credited')], []])
    # an .olean rewritten in place during the check, its size kept, its access and modification
    # times put back (`os.utime`): its change time cannot be set from user space, and the kernel
    # keeps it to a clock tick, so a write in the tick of the file's last change leaves its inode,
    # size and times as they were; the file's stat in this process stands for that (the one it
    # had first); and the .olean moved away during the check
    flip = env['o'] / 'flip.py'
    flip.write_text('import os, sys\nf = sys.argv[1]\ns = os.stat(f)\nb = bytearray(open(f, "rb")'
                    '.read())\nb[-1] ^= 1\nwith open(f, "r+b") as h:\n    h.write(b)\nos.utime(f, '
                    'ns=(s.st_atime_ns, s.st_mtime_ns))\n')
    keep, st0, real, first = olean.read_bytes(), olean.stat(), pathlib.Path.stat, {}

    def stat(self, *a, **k):
        s = real(self, *a, **k)
        return first.setdefault(self, s) if self == olean else s
    pathlib.Path.stat = stat
    try:
        e, out, rows = run(wrapper('same', f'{sys.executable} {flip} {olean}\n'), lambda *a: None)
        flipped = [olean.read_bytes() != keep, len(olean.read_bytes()) == len(keep),
                   real(olean).st_mtime_ns == st0.st_mtime_ns, real(olean).st_ino == st0.st_ino]
    finally:
        pathlib.Path.stat = real
        olean.write_bytes(keep)
        os.utime(olean, ns=(st0.st_atime_ns, st0.st_mtime_ns))
    during = ('automation failure', 'the witness: a module the theorem imports, or a file the '
              'loader reads for one, changed during the check: not credited')
    check('cmd_witness: an .olean the theorem imports rewritten in place during the check, of the '
          'same size, inode and times (each built module hashed from its bytes after the check): '
          'not credited', [e, [(r['outcome'], r['reason']) for r in rows], flipped],
          [0, [during], [True, True, True, True]])
    try:
        e, out, rows = run(wrapper('away', f'mv {olean} {away}\n'), lambda *a: None)
    except OSError as x:
        e, rows = type(x).__name__, []
    finally:
        away.rename(olean)
    check('cmd_witness: an .olean the theorem imports moved away during the check: not credited '
          '(the step goes on)', [e, [(r['outcome'], r['reason']) for r in rows]], [0, [during]])
    try:
        e, out, rows = run(wrapper('during', f'printf x >> {olean}\n'), lambda *a: None)
    finally:
        olean.write_bytes(keep)
        os.utime(olean, ns=(st0.st_atime_ns, st0.st_mtime_ns))
    check('cmd_witness: an .olean the theorem imports changed during the check: not credited',
          [e, [(r['outcome'], r['reason']) for r in rows]],
          [0, [during]])
    # the loader's other files beside M/W.olean (`W.LOADER_FILES`): an .olean.server and an .ir
    # there before the check, each changed during it; an .olean.private that appears during it
    side = {x: olean.with_name('W' + x) for x in W.LOADER_FILES[1:]}
    for x in ('.olean.server', '.ir'):
        side[x].write_bytes(b's')
    got = []
    for name, hook in (('server', f'printf x >> {side[".olean.server"]}\n'),
                       ('ir', f'printf x >> {side[".ir"]}\n'),
                       ('private', f'printf p > {side[".olean.private"]}\n')):
        e, out, rows = run(wrapper(name, hook), lambda *a: None)
        got.append([e, [(r['outcome'], r['reason']) for r in rows]])
        for x in ('.olean.server', '.ir'):
            side[x].write_bytes(b's')
        side['.olean.private'].unlink(missing_ok=True)
    e, out, rows = run(wrapper('ok'), lambda *a: None)
    got.append([e, [r['outcome'] for r in rows], 'distinct files of theirs (.olean, .olean.server, '
                '.olean.private, .ir.sig, .ir)' in out])
    for x in ('.olean.server', '.ir'):
        side[x].unlink()
    check('cmd_witness: the loader\'s other files of a module the theorem imports (M.W): its '
          '.olean.server, then its .ir, changed during the check, its .olean.private appearing '
          'during it: not credited; the control, proved, the counts printed',
          got, [[0, [during]], [0, [during]], [0, [during]], [0, ['proved'], True]])
    # the witness command's entry (`safe_sweep.witness_entry`) on a copy of this repository's
    # scripts: a hook in the entry, between its start and the snapshot (its checker revision),
    # adds to the reader a line that prints when it is imported; the state has no order.tsv, so
    # the step stops after its reader is imported; and the snapshot itself
    import safe_sweep
    here = pathlib.Path(__file__).resolve().parent.parent
    m2, nost = env['o'] / 'm2', env['o'] / 'm2-state'
    (m2 / 'scripts').mkdir(parents=True)
    nost.mkdir()
    for f in here.glob('scripts/*.py'):
        shutil.copy(f, m2 / 'scripts')
    for f in (*W.READER_LEAN, *W.PINS):
        shutil.copy(here / f, m2 / f)
    rv, rd = safe_sweep.revision, m2 / 'scripts' / 'sweep_witness.py'
    mark = "\nprint('witness: the reader of the hook\\'s bytes runs')\n"

    def entry(edit):
        def hooked(root, *a):
            if edit:
                rd.write_text(rd.read_text() + mark)
            return 'r1'
        safe_sweep.revision = hooked
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                e = safe_sweep.witness_entry(nost, nost, None, 60, None, None, m2)
        finally:
            safe_sweep.revision = rv
        return [e, out.getvalue().split('\n')]
    r0 = W.reader(m2)
    got = [entry(False), entry(True)]
    r1 = W.reader(m2)
    snap = safe_sweep.reader_snapshot(m2, env['o'] / 'm2-snap')
    files = sorted(str(f.relative_to(snap)) for f in snap.rglob('*') if f.is_file())
    modes = {oct(f.stat().st_mode & 0o777) for f in [snap] + list(snap.rglob('*'))}
    rd.write_text(rd.read_text() + '# later\n')
    got.append([files, sorted(modes), W.reader(snap) == r1, W.reader(m2) != r1])
    for f in [snap] + list(snap.rglob('*')):
        f.chmod(0o755)
    stop = f'witness: {nost}/order.tsv is missing: order and keep first; nothing checked'
    check('witness_entry: the step run in a new process from a read-only snapshot of its code: the '
          'reader edited by a hook between the entry and the snapshot, the run prints the '
          'snapshot\'s revision, that of the edited bytes, and runs their code; the control; the '
          'snapshot\'s files (the reader, the compile evidence\'s check, the call graph\'s, '
          'the crediting rules\' and the order step\'s modules, their imports, the generator, '
          'the pins), read-only, its revision kept when the repository\'s moves',
          [got, r0 != r1],
          [[[1, [f'witness: the reader at {r0}, run from a read-only snapshot of its files', stop,
                 '']],
            [1, ["witness: the reader of the hook's bytes runs",
                 f'witness: the reader at {r1}, run from a read-only snapshot of its files', stop,
                 '']],
            [['lake-manifest.json', 'lean-toolchain', 'scripts/SafeSweep.lean',
              'scripts/SweepImports.lean', 'scripts/cited.py', 'scripts/kernel_universe.py',
              'scripts/sweep_cells.py', 'scripts/sweep_closure.py', 'scripts/sweep_complete.py',
              'scripts/sweep_credit.py',
              'scripts/sweep_deps.py', 'scripts/sweep_entries.py', 'scripts/sweep_files.py',
              'scripts/sweep_flow.py', 'scripts/sweep_graph.py', 'scripts/sweep_implicit.py',
              'scripts/sweep_order.py', 'scripts/sweep_proc.py', 'scripts/sweep_proofs.py',
              'scripts/sweep_run.py', 'scripts/sweep_scope.py', 'scripts/sweep_witness.py'],
             ['0o444', '0o555'], True, True]], True])
    # a start-up that imports a module of the reader's name from elsewhere: a virtual environment
    # (made as `python3 -m venv --without-pip` makes it) whose site-packages holds a .pth file
    # that imports a marked copy of the reader from another directory, before the runner inserts
    # the snapshot's path; with the runner's flags (`WITNESS_FLAGS`, `-S`: no site
    # initialization) the copy is never imported and the run is the control's; with the flags
    # before (`-I -B`) the copy is imported and the runner's origin check (`foreign`) refuses
    # the step, nothing checked; the control, this interpreter
    import venv
    shutil.copy(here / 'scripts' / 'sweep_witness.py', rd)
    ve, other = env['o'] / 'm2-venv', env['o'] / 'm2-else'
    venv.EnvBuilder(with_pip=False, symlinks=True).create(ve)
    other.mkdir()
    for f in here.glob('scripts/*.py'):
        shutil.copy(f, other)
    (other / 'sweep_witness.py').write_text((other / 'sweep_witness.py').read_text() +
                                            "\nprint('witness: the copy elsewhere runs')\n")
    sp = ve / 'lib' / f'python{sys.version_info[0]}.{sys.version_info[1]}' / 'site-packages'
    (sp / 'preload.pth').write_text(f'import sys; sys.path.insert(0, {str(other)!r}); '
                                    f'import sweep_witness; sys.path.remove({str(other)!r})\n')

    def started(flags, python):
        fl, out = safe_sweep.WITNESS_FLAGS, io.StringIO()
        safe_sweep.WITNESS_FLAGS = flags
        try:
            with contextlib.redirect_stdout(out):
                e = safe_sweep.witness_entry(nost, nost, None, 60, None, None, m2, python)
        finally:
            safe_sweep.WITNESS_FLAGS = fl
        return [e, out.getvalue().split('\n')]
    r3, py = W.reader(m2), str(ve / 'bin' / 'python3')
    ran = [started(safe_sweep.WITNESS_FLAGS, py), started(('-I', '-B'), py),
           started(safe_sweep.WITNESS_FLAGS, None)]
    m = re.fullmatch(r"witness: the reader's module (\w+) was loaded from (\S+), not from "
                     r"(\S+)/scripts/(\w+)\.py, the snapshot the step runs from; nothing checked",
                     ran[1][1][1]) if len(ran[1][1]) == 3 else None
    ok = [1, [f'witness: the reader at {r3}, run from a read-only snapshot of its files', stop, '']]
    check('witness_entry: an interpreter whose start-up imports a copy of the reader from '
          'elsewhere (a virtual environment\'s .pth file): with the runner\'s flags (-I -B -S) the '
          'copy never runs, the run as the control\'s; with -I -B the copy runs and the runner '
          'refuses it by the module\'s origin, nothing checked; the control',
          [ran[0], [ran[1][0], ran[1][1][0], ran[1][1][2:]], m is not None and
           [m[2] == str((other / (m[1] + '.py')).resolve()), m[1] == m[4], pathlib.Path(m[3]) != m2,
            f'scripts/{m[1]}.py' in W.manifest(m2)], ran[2]],
          [ok, [1, 'witness: the copy elsewhere runs', ['']], [True, True, True, True], ok])
    long = 'unresolved: ' + 'n' * 300 + ' (bound nowhere in t.mojo)'
    (prep / 'theorems.tsv').write_text('file\tsha256\tkernel\ttheorem\treason\na.ll\ts1\tk1\t-\t'
                                       f'{("the witness: " + long)[:240]}\n')
    row = W.witness_row
    W.witness_row = lambda *a: (long, [])
    try:
        e, out, rows = run(wrapper('long'), lambda *a: None)
    finally:
        W.witness_row = row
    check('cmd_witness: an unresolved witness longer than theorems.tsv\'s 240 characters: '
          'proofs.tsv\'s reason the whole sentence (`reason_of`); another reason as theorems.tsv '
          'gives it',
          [e, [(r['outcome'], r['reason']) for r in rows],
           W.reason_of('importer refusal: x', long)],
          [0, [('automation failure', 'the witness: ' + long)], 'importer refusal: x'])
    W.PINNED_NAMES.clear()
    W.PINNED_NAMES.update(was_names)
    return {}
