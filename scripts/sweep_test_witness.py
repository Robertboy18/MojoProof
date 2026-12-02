"""The self-test's checks of the witness step (sweep_witness.py): the launch read from a Mojo
source (`witness_of`, `witness_row`), a value it cannot evaluate unresolved with the expression
named, the outcome of a theorem file's check (`outcome`), and proofs.tsv read back (`proofs`) and
applied to the attempt's rows (`applied`). Parts as safe_sweep_test.py's docstring says."""
import pathlib
import shutil
import subprocess

import sweep_witness as W

# the example's own launch, as max/examples/gpu-functions/vector_addition.mojo writes it
VADD = '''
comptime float_dtype = DType.float32
comptime VECTOR_WIDTH = 10
comptime BLOCK_SIZE = 5
comptime layout = row_major[VECTOR_WIDTH]()

def main():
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
'''

# a launcher that binds `kernel` in two branches, a runtime row-major tensor, a cast
ALIAS = '''
def run(ctx):
    comptime n = 64
    if flag:
        comptime kernel = other_kernel
        ctx.enqueue_function[kernel](x, grid_dim=1, block_dim=1)
    comptime kernel = step[DType.int64]
    var buf = ctx.enqueue_create_buffer[DType.int64](n * 2)
    var t = TileTensor(buf, row_major(n * 2))
    ctx.enqueue_function[kernel](t, Int32(n // 2), grid_dim=(n // 32, 2), block_dim=Dim(32))
'''

# a launcher's parameter and another function's local of its name (`n = 5` in `other`, the call's
# `32`): the launch is at the call's 32
SCOPE = '''
def other():
    var n = 5
    print(n)

def launch(ctx: DeviceContext, n: Int):
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)

def main():
    launch(ctx, 32)
'''

# a launch spelled only inside a docstring
STR = '''
def main():
    """An example:

        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=1024)
    """
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
'''

# a cast to Int32 in intermediate arithmetic whose value is outside Int32's range
NARROW = '''
comptime n = 65536
def main():
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    var m = Int32(n * n) // 65536
    ctx.enqueue_function[k](buf, m, grid_dim=1, block_dim=Int(Int32(n * n) // 16777216))
'''

# views of one allocation at offset 0 (an origin cast of a pointer, a tensor's pointer by a
# `_raw` helper the self-test pins as the view helper's definition, `RAW_DEF`)
RAW_DEF = '''
def _raw[dtype: DType](t: TileTensor[dtype, ...]) -> UnsafePointer[Scalar[dtype]]:
    return t.ptr
'''
VIEWS = RAW_DEF + '''
def main():
    var a = ctx.enqueue_create_buffer[DType.int32](16)
    var b = ctx.enqueue_create_buffer[DType.int32](16)
    var ta = TileTensor(a, row_major(16))
    ctx.enqueue_function[k](_raw(ta).as_imm().as_unsafe_any_origin(), b.unsafe_ptr().as_imm(),
                            grid_dim=1, block_dim=16)
'''
# a write after the binding (`<<=`, a `mut` parameter) and a recursive launcher (its launch at
# the inner call's 16 not followed)
SHIFT = '''
def main():
    var n: Int = 4
    n <<= 1
    var buf = ctx.enqueue_create_buffer[DType.float32](8)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
MUT = '''
def grow(mut n: Int):
    n *= 2

def main():
    var n = 16
    grow(n)
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
'''
REC = '''
def launch(ctx: DeviceContext, n: Int):
    var buf = ctx.enqueue_create_buffer[DType.float32](n)
    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)
    if n > 16:
        launch(ctx, n // 2)

def main():
    launch(ctx, 32)
'''
# a view in another dtype: four UInt64 cells (32 bytes) viewed as a uint8 sub-buffer of 4
WIDE = '''
def main():
    var b = ctx.enqueue_create_buffer[DType.uint64](4)
    var v = b.create_sub_buffer[DType.uint8](0, 4)
    ctx.enqueue_function[k](v, grid_dim=1, block_dim=4)
'''

# a library launcher whose parameters the test's call binds
LIB = '''
def launcher(x: TileTensor, n: Int, ctx: DeviceContext):
    ctx.enqueue_function[k](x.as_imm(), Int32(n), grid_dim=ceildiv(n, 4), block_dim=4)
'''
TEST = '''
def main():
    var buf = ctx.enqueue_create_buffer[DType.float32](12)
    launcher(TileTensor(buf, row_major(12)), 12, ctx)
'''


def part_witness(env: dict) -> dict:
    """`witness_of`, `witness_row`, `outcome`: the cases above, the unresolved ones, the
    outcome of each check."""
    check = env['check']

    def res(text, fn, callers=()):
        try:
            return W.witness_of(text, fn, 'a.mojo', callers)
        except W.Unresolved as e:
            return 'unresolved: ' + str(e)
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
           'unresolved: 2 different launches of k in a.mojo and its calls',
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
    loop = VADD.replace('    ctx.enqueue_function', '    for i in range(2):\n        '
                        'ctx.enqueue_function').replace('        block_dim=BLOCK_SIZE,\n    )',
                                                        '        block_dim=BLOCK_SIZE,\n    )\n'
                                                        '        grid_dim += 1')
    check('witness: other writes (a method call on an integer, a transfer, a for target, an `as` '
          'target, a write in a loop after the launch it repeats, an argument of a call the files '
          'read do not define); the controls, the pinned DeviceBuffer\'s read methods '
          '(`enqueue_fill`) and the example',
          [res(VADD.replace('  # two blocks', '\n    grid_dim.scale(2)'), 'vector_addition'),
           res(VADD.replace('  # two blocks', '\n    consume(grid_dim^)'), 'vector_addition'),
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
           'call of its method scale: the step does not follow writes)',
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
           'a call of its method take_ptr: the step does not follow writes)'])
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
          ['unresolved: n (a parameter of launch in a.mojo: the argument of the call that reaches '
           'the launch; at a.mojo:6: launch calls itself (a recursion the step does not follow))',
           'unresolved: n (a parameter of launch in a.mojo: the argument of the call that reaches '
           'the launch; at a.mojo:8: launch used as a value (a call through it the step does not '
           'follow))',
           'grid 1 1 1; block 32 1 1; buf 4 32', 'grid 1 1 1; block 32 1 1; buf 4 32'])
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
           res(LIB, 'k', ((TEST + 'def launcher(x: Int):\n    pass\n', 't.mojo'),))],
          ['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           'unresolved: x (a parameter of launcher in a.mojo: the argument of the call that '
           'reaches the launch; no call of launcher in a.mojo or t.mojo)'])
    check('witness: a call it does not evaluate, with an argument and with none; a name of a tuple '
          'declaration',
          [res(VADD.replace('ceildiv(VECTOR_WIDTH, BLOCK_SIZE)', e), 'vector_addition')
           for e in ('size(VECTOR_WIDTH)', 'size()')] +
          [res(VADD.replace('ceildiv(VECTOR_WIDTH, BLOCK_SIZE)', 'nb').replace(
              'def main():', 'def main():\n    var nb, m = shape(x)'), 'vector_addition')],
          ['unresolved: `size(VECTOR_WIDTH)` (a call of size, which the step does not evaluate)',
           'unresolved: `size()` (a call of size, which the step does not evaluate)',
           'unresolved: nb (one of the names a tuple declaration binds in a.mojo, line 8, which '
           'the step does not evaluate)'])
    check('witness: two different launches of one kernel',
          res(VADD + '    ctx.enqueue_function[vector_addition](lhs_tensor, rhs_tensor, '
              'out_tensor, VECTOR_WIDTH, grid_dim=grid_dim, block_dim=2)\n', 'vector_addition'),
          'unresolved: 2 different launches of vector_addition in a.mojo')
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
    row = {'source': 't.mojo', 'path': 'max/kernels/src/k.mojo', 'function': 'vector_addition'}
    check('witness_row: no file at the source or the definition',
          W.witness_row(pathlib.Path('/nonexistent'), None, 'max/kernels/src', row, {}),
          ('unresolved: t.mojo: no file; max/kernels/src/k.mojo: no file', []))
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


def part_proofs(env: dict) -> dict:
    """`proofs` and `applied` on a state in the temporary directory, each proved row checked
    against what it rests on (`moved`): the control; the same row after a host-only change of the
    test (block 5 to 32, the IR unchanged) and order again; after witness.tsv's witness changed;
    after a module the theorem imports changed (the revision moves too, its import named only in
    the theorem header's string); the kept row now of another source (the IR digest unchanged), or
    a row whose witness read no file of its kept source; the witness reader or a module it imports
    changed (the revision not); a built module (.olean) changed; a theorem file changed; a source
    changed since order (refused before it is read); a row of the earlier format (skipped); and
    `witness_row` of a launch in a library file whose launcher the test calls."""
    import safe_sweep
    check, o = env['check'], env['o'] / 'witness'
    root = env['o'] / 'root'
    (root / 'M').mkdir(parents=True)
    (root / 'scripts').mkdir()
    (root / 'M' / 'A.lean').write_text('def a := 1\n')
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 1\n')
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
    (o / 'src' / 't.mojo').write_text(VADD)
    row = {'source': 't.mojo', 'path': '-', 'function': 'vector_addition'}
    kc = 'file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'

    def keep(source: str):
        (o / 'kept.tsv').write_text(kc + f'a.ll\t{source}\tvector_addition\tk1\ts1\tsm_90\t-\t1\n'
                                    'b.ll\tt.mojo\tvector_addition\tk2\ts2\tsm_90\t-\t1\n')
    keep('t.mojo')

    def order(text: str):
        d = W.sha(text)
        (o / 'order.tsv').write_text(f'rank\tpath\n# read\tt.mojo\t{d}\t{o}/src/t.mojo\n')
        return d
    d0 = order(VADD)
    w0, rd0 = W.witness_row(o / 'src', None, 'max/kernels/src', row, W.order_reads(o))
    check('witness_row: the source at order.tsv\'s digest is read, and recorded',
          (w0, rd0), ('grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
                      [f't.mojo={d0}']))
    check('witness_row: a source order.tsv records no digest of (no `# read` line) is refused',
          W.witness_row(o / 'src', None, 'max/kernels/src', row, {}),
          ('unresolved: t.mojo: order.tsv records no digest of it (its `# read` lines): order '
           'again', []))
    lr = env['o'] / 'witness-row'
    (lr / 'lib' / 'max' / 'kernels' / 'src').mkdir(parents=True)
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'l.mojo').write_text(LIB)
    (lr / 't.mojo').write_text(TEST)
    lrow = {'source': 't.mojo', 'path': 'max/kernels/src/l.mojo', 'function': 'k'}
    lreads = {'t.mojo': W.sha(TEST), 'max/kernels/src/l.mojo': W.sha(LIB)}
    check('witness_row: a launch in the library file, its launcher\'s parameters bound by the '
          'test\'s call (the test read first, then the library file with the test as its caller)',
          W.witness_row(lr, lr / 'lib', 'max/kernels/src', lrow, lreads),
          ('grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           [f't.mojo={lreads["t.mojo"]}', f'max/kernels/src/l.mojo={W.sha(LIB)}']))
    wrap = 'def wrap(x: TileTensor, m: Int, ctx: DeviceContext):\n    launcher(x, m, ctx)\n'
    test2 = TEST.replace('launcher(', 'wrap(')
    (lr / 'lib' / 'max' / 'kernels' / 'src' / 'w.mojo').write_text(wrap)
    (lr / 't2.mojo').write_text(test2)
    wrow = {'source': 't2.mojo', 'path': 'max/kernels/src/l.mojo', 'function': 'k'}
    wreads = {**lreads, 't2.mojo': W.sha(test2), 'max/kernels/src/w.mojo': W.sha(wrap)}
    via = W.wrappers('k@max/kernels/src/l.mojo:2<max/kernels/src/w.mojo:wrap,'
                     'k@max/kernels/src/m.mojo:2<max/kernels/src/v.mojo:wrap,'
                     'k@max/kernels/src/l.mojo:2?<max/kernels/src/l.mojo:inner,'
                     'j@max/kernels/src/l.mojo:5<max/kernels/src/u.mojo:other,'
                     'k@max/kernels/src/l.mojo:2<-', 'k', 'max/kernels/src/l.mojo')
    check('witness_row: a launch in a library file whose launcher a third file\'s function calls '
          '(order.tsv\'s wrapper of the row\'s function at its path, `wrappers`: not another '
          'function\'s, not another path\'s, not the path itself), the wrapper\'s parameters '
          'bound by the test\'s call; the controls, no wrapper file, and one order.tsv records no '
          'digest of',
          [via, W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow, wreads, via),
           W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow, wreads),
           W.witness_row(lr, lr / 'lib', 'max/kernels/src', wrow,
                         {k: v for k, v in wreads.items() if not k.endswith('w.mojo')}, via)],
          [['max/kernels/src/w.mojo'],
           ('grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
            [f't2.mojo={W.sha(test2)}', f'max/kernels/src/w.mojo={W.sha(wrap)}',
             f'max/kernels/src/l.mojo={W.sha(LIB)}']),
           ('unresolved: no enqueue_function of k in t2.mojo; x (a parameter of launcher in '
            'max/kernels/src/l.mojo: the argument of the call that reaches the launch; no call of '
            'launcher in max/kernels/src/l.mojo or t2.mojo)',
            [f't2.mojo={W.sha(test2)}', f'max/kernels/src/l.mojo={W.sha(LIB)}']),
           ('unresolved: no enqueue_function of k in t2.mojo; max/kernels/src/w.mojo: order.tsv '
            'records no digest of it (its `# read` lines): order again',
            [f't2.mojo={W.sha(test2)}'])])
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
    rdr, ol = W.reader(root), W.oleans(root, o / 'theorems' / f'{d}.lean')
    proved = ['a.ll', 's1', 'k1', 'r1', rdr, 't.mojo;vector_addition;-', f't.mojo={d0}', W.sha(w0),
              cl, ol, 'proved', '', d, '3.0', '100', '90']
    fail = ['b.ll', 's2', 'k2', 'r1', rdr, 't.mojo;vector_addition;-', '-', '-', '-', '-',
            'automation failure', 'the witness: unresolved: n', '-', '-', '-', '-']
    write(proved, fail)
    pr = W.proofs(o, root)
    check('proofs: the control, a proved row with its theorem file, sources, witness and import '
          'closure as checked; a failure',
          pr, {('s1', 'k1', 'r1'): ('proved', ''),
               ('s2', 'k2', 'r1'): ('automation failure', 'the witness: unresolved: n')})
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
    host = VADD.replace('BLOCK_SIZE = 5', 'BLOCK_SIZE = 32')
    (o / 'src' / 't.mojo').write_text(host)
    check('witness_row: a source changed since order is refused before it is read',
          W.witness_row(o / 'src', None, 'max/kernels/src', row, W.order_reads(o)),
          (f'unresolved: t.mojo: its bytes are at digest {W.sha(host)}, order.tsv records {d0}: '
           'order again', []))
    d1 = order(host)
    w1, _ = W.witness_row(o / 'src', None, 'max/kernels/src', row, W.order_reads(o))
    check('proofs: after a host-only change (block 5 to 32, the IR unchanged) and order again: '
          'check again, not proved', [w1, W.proofs(o, root)[('s1', 'k1', 'r1')]],
          ['grid 1 1 1; block 32 1 1; buf 4 10; buf 4 10; buf 4 10; int 10',
           ('automation failure', f'the witness: check again (t.mojo: order.tsv records {d1}, the '
            f'witness read {d0})')])
    order(VADD)
    (o / 'src' / 't.mojo').write_text(VADD)
    (o / 'witness.tsv').write_text(f'file\tsha256\tkernel\twitness\na.ll\ts1\tk1\t{w1}\n')
    check('proofs: witness.tsv\'s witness of the row changed (its sources not): check again',
          W.proofs(o, root)[('s1', 'k1', 'r1')],
          ('automation failure', 'the witness: check again (witness.tsv\'s witness of the row is '
           'not the one checked)'))
    (o / 'witness.tsv').write_text(f'file\tsha256\tkernel\twitness\na.ll\ts1\tk1\t{w0}\n')
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 2\n')
    check('a module the theorem header imports changed (imported only inside the header\'s '
          'string): the revision moves, and the proved row is to check again',
          [safe_sweep.revision(root) != rev0, W.proofs(o, root)[('s1', 'k1', 'r1')]],
          [True, ('automation failure', 'the witness: check again (a module the theorem imports, '
                  'or a pin, changed (its import closure\'s digest))')])
    (root / 'M' / 'W.lean').write_text('import M.A\ndef w := 1\n')
    check('proofs: everything back as checked: proved again (the control)',
          W.proofs(o, root)[('s1', 'k1', 'r1')], ('proved', ''))
    again = ('automation failure', 'the witness: check again ({})')
    # the kept row of the digest and kernel now reads another source, u.mojo at block 32 (the
    # IR digest unchanged): the theorem checked at t.mojo's launch is not credited to it
    (o / 'src' / 'u.mojo').write_text(host)
    (o / 'order.tsv').write_text(f'rank\tpath\n# read\tt.mojo\t{d0}\t{o}/src/t.mojo\n'
                                 f'# read\tu.mojo\t{d1}\t{o}/src/u.mojo\n')
    keep('u.mojo')
    check('proofs: the kept row of the digest and kernel now reads another source (u.mojo, block '
          '32, the IR digest unchanged), every file the witness read unchanged: check again',
          W.proofs(o, root)[('s1', 'k1', 'r1')],
          (again[0], again[1].format('kept.tsv\'s row of the digest and kernel reads '
                                     'u.mojo;vector_addition;-, the witness read '
                                     't.mojo;vector_addition;-')))
    write(proved[:5] + ['u.mojo;vector_addition;-'] + proved[6:], fail)
    check('proofs: a row whose kept key is the kept row\'s (u.mojo) but whose witness read only '
          't.mojo: check again', W.proofs(o, root)[('s1', 'k1', 'r1')],
          (again[0], again[1].format('the witness read no file of the kept row\'s source '
                                     'u.mojo')))
    write(proved, fail)
    keep('t.mojo')
    order(VADD)
    # the witness reader moved (the revision, SafeSweep.lean's import closure, not)
    for f, changed in (('helper.py', '# a helper, changed\n'),
                    ('sweep_witness.py', 'import helper\nimport os\n# changed\n')):
        was = (root / 'scripts' / f).read_text()
        (root / 'scripts' / f).write_text(changed)
        check(f'proofs: scripts/{f} changed (the witness reader, or a module it imports; the '
              'revision unchanged): check again',
              [safe_sweep.revision(root) == rev0, W.proofs(o, root)[('s1', 'k1', 'r1')]],
              [True, (again[0], again[1].format(f'the witness reader is at {W.reader(root)}, the '
                                                f'row was read by {rdr}'))])
        (root / 'scripts' / f).write_text(was)
    (built / 'W.olean').write_bytes(b'w, rebuilt')
    check('proofs: a built module the theorem imports changed (M/W.olean; the sources and the '
          'closure not): check again', W.proofs(o, root)[('s1', 'k1', 'r1')],
          (again[0], again[1].format('a built module the theorem imports changed (its .olean '
                                     'files\' digest)')))
    (built / 'W.olean').write_bytes(b'w')
    check('proofs: the reader, kept row and built modules back as checked: proved (the control)',
          W.proofs(o, root)[('s1', 'k1', 'r1')], ('proved', ''))
    (o / 'theorems' / f'{d}.lean').write_bytes(text + b'-- changed\n')
    check('proofs: a proved row whose theorem file changed is to check again',
          W.proofs(o, root)[('s1', 'k1', 'r1')],
          ('automation failure', f'the witness: check again (theorems/{d}.lean is missing or '
           'changed)'))
    (o / 'proofs.tsv').write_text('file\tsha256\tkernel\trevision\toutcome\treason\ttheorem\t'
                                  f'seconds\trss_kb\na.ll\ts1\tk1\tr1\tproved\t\t{d}\t3.0\t100\n')
    check('proofs: a row of the earlier format (no sources, witness or closure) is skipped',
          W.proofs(o, root), {})
    return {}


def part_run(env: dict) -> dict:
    """`unbuilt` and `cmd_witness` on a Lake project in the temporary directory (one module `M.A`
    and `M.W`, which imports it; this repository's `lean-toolchain`; built by `lake build M.W`),
    the theorems step and the check through a fake wrapper (a shell script that copies a prepared
    theorems.tsv and theorem file, or writes the check's log, and never runs Lean): `unbuilt` of
    the built project (None) and after M/A.lean changed without a rebuild (Lake's `--no-build`
    exits 3); the step refused when the compile evidence is (`deps`) or order.tsv is missing,
    nothing written; the control, proved, its row with the reader, kept row and the .olean
    digest; a source changed without a rebuild, refused before the check; a launcher's caller in
    a third file, read through order.tsv's wrapper; an .olean changed during the check, not
    credited; an unresolved witness longer than theorems.tsv's reason, whole in proofs.tsv."""
    import contextlib
    import io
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
    (st / 'src' / 't.mojo').write_text(VADD)
    (st / 'kept.tsv').write_text('file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'
                                 'a.ll\tt.mojo\tvector_addition\tk1\ts1\tsm_90\t-\t1\n')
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

    def wrapper(name: str, during: str = '') -> str:
        s = env['o'] / f'{name}.sh'
        s.write_text('#!/bin/sh\nlog=$1\ncase " $* " in\n*" --theorems "*)\n'
                     f'  cp {prep}/theorems.tsv {st}/\n  cp {prep}/{d}.lean {st}/theorems/\n'
                     f'  exit 0;;\nesac\n{during}printf "%s\\n" "{want}" > "$log"\n'
                     'echo 0 > "$log.exit"\n')
        s.chmod(0o755)
        return f'{s} {env["o"]}/{name}-{{n}}.log'

    def run(wrap: str, deps=None):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            e = W.cmd_witness(st, st / 'src', None, 'max/kernels/src', 'r1', lk, 60, wrap, None,
                              deps)
        f = st / 'proofs.tsv'
        rows = W.rows_of(f.read_text()) if f.is_file() else []
        return e, out.getvalue(), rows
    e, out, _ = run(wrapper('ok'))
    check('cmd_witness: no order.tsv: refused, nothing checked or written',
          [e, out.strip(), (st / 'witness.tsv').is_file()],
          [1, f'witness: {st}/order.tsv is missing: order and keep first; nothing checked', False])
    (st / 'order.tsv').write_text(f'rank\tpath\n# read\tt.mojo\t{W.sha(VADD)}\t-\n')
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
          'row and the .olean digest',
          [b, e, [(r['outcome'], r['reader'], r['kept'], r['olean']) for r in rows]],
          [0, 0, [('proved', W.reader(lk), 't.mojo;vector_addition;-', W.oleans(lk, th))]])
    s2 = env['o'] / 'run2'
    lib = s2 / 'lib' / 'max' / 'kernels' / 'src'
    lib.mkdir(parents=True)
    (s2 / 'src').mkdir()
    wrap = 'def wrap(x: TileTensor, m: Int, ctx: DeviceContext):\n    launcher(x, m, ctx)\n'
    test2 = TEST.replace('launcher(', 'wrap(')
    (lib / 'l.mojo').write_text(LIB)
    (lib / 'w.mojo').write_text(wrap)
    (s2 / 'src' / 't2.mojo').write_text(test2)
    (s2 / 'kept.tsv').write_text('file\tsource\tfunction\tkernel\tsha256\tarch\tpath\tline\n'
                                 'a.ll\tt2.mojo\tk\tk1\ts1\tsm_90\tmax/kernels/src/l.mojo\t1\n')
    (s2 / 'attempts.tsv').write_text((st / 'attempts.tsv').read_text())
    (s2 / 'order.tsv').write_text(
        'rank\tpath\treaches\n'
        f'# read\tt2.mojo\t{W.sha(test2)}\t-\n# read\tmax/kernels/src/l.mojo\t{W.sha(LIB)}\t-\n'
        f'# read\tmax/kernels/src/w.mojo\t{W.sha(wrap)}\t-\n'
        '0\tt2.mojo\tk@max/kernels/src/l.mojo:2<max/kernels/src/w.mojo:wrap\n')
    with contextlib.redirect_stdout(io.StringIO()):
        W.cmd_witness(s2, s2 / 'src', s2 / 'lib', 'max/kernels/src', 'r1', lk, 60,
                      wrapper('ok'), None, lambda *a: None)
    check('cmd_witness: the launcher\'s caller in a third file, read through the order row\'s '
          'wrapper (order.tsv\'s `reaches`, `wrappers`)',
          [r['witness'] for r in W.rows_of((s2 / 'witness.tsv').read_text())],
          ['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    olean = lk / W.OLEAN / 'M' / 'W.olean'
    e, out, rows = run(wrapper('during', f'printf x >> {olean}\n'), lambda *a: None)
    check('cmd_witness: an .olean the theorem imports changed during the check: not credited',
          [e, [(r['outcome'], r['reason']) for r in rows]],
          [0, [('automation failure', 'the witness: a module the theorem imports, or its .olean, '
                'changed during the check: not credited')]])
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
    return {}
