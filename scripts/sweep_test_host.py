"""The self-test's checks of the reader's pinned `HostBuffer`, `Int` and std.random's `seed` and
`rand` (sweep_scope.py: `CREATES`, `PINNED_SRC`'s `HostBuffer`, `int_table`, `Src.type_of`,
`lit_decl`, `STD_IMPORTED`'s and `STD_DEFINED`'s std.random, `std_names`; sweep_implicit.py: a
form's verdict on a pinned type's or an `Int` receiver, an integer literal's operand, `lit`;
sweep_complete.py: `operand_kinds`), each case in the shape of a line of a test of modular
483e1348 that the witness step's run on the 96 rows stopped at, written by hand. Parts as
safe_sweep_test.py's docstring says."""
import sweep_complete
import sweep_implicit
import sweep_scope
import sweep_test_complete as C
import sweep_test_edges as E
import sweep_test_witness as T
import sweep_witness as W

# a host buffer the enqueue call returns (the binding `Src.type_of` reads by `CREATES`)
HOST = 'var hb = ctx.enqueue_create_host_buffer[DType.float32](8)\n    '
# each case's statements in main (`C.MAIN`), after the context and a device buffer (t.mojo:5, :6),
# and the form a candidate names with its line (`None`: the row is proved): the shape of the line it
# is from
CASES = {
    # max/examples/gpu-intro/vector_addition.mojo :67: a host buffer stored at a `for` target
    # over the pinned range of a literal
    'setitem': (HOST + 'for i in range(8):\n        hb[i] = 1.0', None, None),
    # vector_addition.mojo :25, :66-67: the range of a name the file binds by `comptime` to an
    # integer literal (after t.mojo's imports: the case's fourth item, the lines after it one on)
    'comptime range': (HOST + 'for i in range(N):\n        hb[i] = 1.0', None, None,
                       'comptime N = 8\n'),
    # max/kernels/test/gpu/nn/test_conv_sm100_flux.mojo :76, test_cudnn_conv.mojo :92: a host
    # buffer's span and pointer (methods of the pinned file, `as_span` taking `ref self`)
    'as_span': (HOST + 'var s = hb.as_span()', None, None),
    'unsafe_ptr': (HOST + 'var p = hb.unsafe_ptr()', None, None),
    # test_conv_gpu_residual_fallback.mojo :79, test_conv2d_sm100_k1x5.mojo :164: products of
    # `Int` values and a `comptime` integer literal, an `Int` less a group of literals
    'int': ('var h: Int = 4\n    var w = 2\n    comptime S = 5\n    var n = h * w * S\n'
            '    var ow = w - (S - 1)', None, None),
    # test_mla_prefill_plan_chunk_overflow.mojo :60: two bindings of integer literals added
    'literals': ('var seq_len = 9\n    var cache_length = 500\n'
                 '    var num_keys = cache_length + seq_len', None, None),
    # test_conv2d_sm100_column.mojo :253, test_conv2d_sm100_patch.mojo :228 (its FILTER a
    # `comptime` integer literal, :57): a group of `Int` values and literals under `//`, an `Int`
    # expression (the pinned SIMD's operators declare `-> Self`)
    'group': ('var h: Int = 4\n    var stride = 2\n    _ = (h + 2 - 3) // stride', None, None),
    'comptime group': ('var size: Int = 16\n    var stride = 2\n    _ = (size - FILTER) // stride',
                       None, None, 'comptime FILTER = 14\n'),
    # test_conv_gpu_residual_fallback.mojo :80, test_conv2d_sm100_k1x5.mojo :166: a product's
    # left operand by precedence, `(cout * 9) * cin`
    'chain': ('var cout: Int = 4\n    var cin = 2\n    comptime S = 5\n    _ = cout * 9 * cin\n'
              '    _ = cout * S * cin', None, None),
    # max/kernels/test/gpu/nn/test_cumsum_gpu.mojo :165 (its import :15), test_conv_sm100_flux.mojo
    # :76 (:27): std.random's seed of a literal and rand of a host buffer's span, each imported
    'seed': ('seed(0)', None, None, 'from std.random import seed\n'),
    'rand': (HOST + 'rand(hb.as_span())', None, None, 'from std.random import rand\n'),
    # a binding of an `Int` expression (`Src.type_of`: an `Int`), its use as a range's end (the
    # `for` target an `Int`)
    'expression': ('var h: Int = 4\n    var n = h * 2\n    _ = n + 1', None, None),
    'range of an expression': (HOST + 'var n = 4 * 2\n    for i in range(n):\n        hb[i] = 1.0',
                               None, None),
    # the rule's limits, each a candidate: a range of a `comptime` expression of literals (an
    # `IntLiteral` the reader does not bind), a constant of no integer literal, a group under `/`
    # (no IntLiteral `/` of an IntLiteral: int_literal.mojo :295 takes a FloatLiteral)
    'range of a comptime expression': (
        HOST + 'comptime n = 4 * 2\n    for i in range(n):\n        hb[i] = 1.0', 'hb.__setitem__',
        10),
    'float constant': ('comptime F = 1.5\n    var h: Int = 4\n    _ = h * F', 'h.__mul__', 9),
    'truediv group': ('var w = 2\n    _ = w - (3 / 2)', 'w.__sub__', 8),
    # an `Int` group under `/` (no `-> Self` read for `__truediv__`), a chain whose left operand is
    # a host buffer's product (no more two literals' product, as the atom `2` read it)
    'truediv int group': ('var h: Int = 4\n    _ = (h / 2) // h', '(h / 2).__floordiv__', 8),
    'chain of a pinned value': (HOST + '_ = hb * 2 * 3', '(hb * 2).__mul__', 8),
    # a name of std.random the reader does not read (test_cumsum_gpu.mojo :46's), rand under an
    # `as` alias, rand of another module (its file not in the tree)
    'random_float64': ('_ = random_float64()', 'random_float64', 8,
                       'from std.random import random_float64\n'),
    'rand as': (HOST + 'r(hb.as_span())', 'r', 9, 'from std.random import rand as r\n'),
    'rand of another module': (HOST + 'rand(hb.as_span())', 'rand', 9, 'from mine import rand\n'),
}


def rows(cases: dict[str, tuple]) -> list:
    """`E.pinned_entries`' row of each case (t.mojo: `E.HD`, the case's module lines if any,
    then main as `C.MAIN` with the case's statements)."""
    return list(E.pinned_entries({n: E.HD + ''.join(c[3:]) + C.MAIN.format(c[0])
                                  for n, c in cases.items()}).values())


def want(cases: dict[str, tuple]) -> list:
    """The row each case's form gives: proved (`C.SURE`), or a candidate naming the form at its
    line."""
    return [C.SURE if c[1] is None else
            C.may(f'a call of unknown completion ({c[1]}) at t.mojo:{c[2]}')
            for c in cases.values()]


def part_host(env: dict) -> dict:
    """The reader's pinned `HostBuffer`, `Int` and std.random on the 96 rows' first stops
    (`CASES`, each in the shape of the test line it cites): a host buffer the enqueue call
    returns, stored at a `for` target over the pinned range of a literal or of a name bound by
    `comptime` to one (`__setitem__`, host_buffer.mojo :229 of the pinned dispatch directory), its
    `as_span` (:281) and `unsafe_ptr` (:265); `Int` values' products and differences with a
    `comptime` integer literal and a group of them, two integer literals' bindings added (SIMD's
    `__mul__`, `__sub__`, `__add__`, simd.mojo :1261, :1245, :1229), a group of `Int` values and
    literals under `//` and a product's left operand by precedence (`(cout * 9) * cin`: each
    operator declared `-> Self`, an `Int` expression); std.random's `seed` of a
    literal and `rand` of a host buffer's span, each imported from std.random: each row proved,
    its condition naming each such call by line; an `Int` expression's binding (`n + 1`) and a
    `for` target over the range of one: proved; the limits, each a candidate naming its form: a
    `for` target over the range of a `comptime` expression of literals, a constant of a float
    literal, a group under `/` (of literals, of an `Int`), a host buffer's
    product times a literal (`(hb * 2) * 3`), a name of std.random not read
    (`random_float64`), `rand` imported under an `as` alias or from another module. The mutants,
    each the smallest edit that breaks the rule: no `Int` method read (`INT_METHODS` empty), no
    `HostBuffer` in the table, `CREATES` without `enqueue_create_host_buffer`, no operator giving
    a literal (`LIT_OPS` empty), no `comptime` integer literal read (`lit_decl` false), `seed`
    and `rand` not in `STD_READ`, `INT_SELF` empty, `PREC` empty (`(hb * 2) * 3` proved, as the
    atom `2` read it, and `cout * 9 * cin` read as `9 * cin`, `cin.__rmul__` in its condition):
    each the rows its rule reads a candidate again (no `HostBuffer`
    in the table: only the store, a written method of a pinned type being read by its type), the
    others proved. Then `code` on a backquoted name: blanked on one line, a `#` in one across
    lines a comment. Then `int_table` on the stand-ins of the pinned simd.mojo and int_literal.mojo:
    derived; `Int` another `Scalar` or defined again, `Scalar` of another length, the MLIR
    attribute out of its backquotes (its `#` then a comment), `IntLiteral` not nonmaterializable
    as `Int`: refused, naming the file (`Int` or `Scalar` not defined once); no library:
    refused; `SIMD.__mul__` declaring another result than `-> Self`: refused, naming its line.
    Then `std_names` on the stand-ins of std.random's two files: its __init__.mojo binding `seed`
    from another module or with a `*` import, random.mojo taking `seed`'s parameter `mut`,
    defining no `rand`, importing `seed`, missing: refused, naming the file. Then a host
    buffer's allocator call called again (`(8)(2)`, the call not the whole initializer,
    `sweep_scope.one_call`): no `HostBuffer`, its store a candidate; the mutant reading the call
    to its `[` only: proved; and `one_call` on calls by hand: one call (white space after it, a
    space before its arguments) true; an index, a method, a sum or a second call after it, no
    arguments, an unclosed call false. Then `Src.type_of` of a declaration by a constructor's call
    (`var b = Int(i)`, also with a space before its arguments): `Int`; of a comparison or a sum
    after it (`Int(i) < Int(j)`, `Int(i) + 1`), a second call after it, an unclosed call: none;
    the mutant reading the constructor to its `(` only (`one_call` true): each `Int`."""
    check = env['check']
    check('host: a host buffer\'s store at a for target over range(8) and range(N) (N a '
          'comptime 8), as_span, unsafe_ptr; Int products and differences with a comptime '
          'literal, two literals\' bindings added, a group of Int values and literals under //, '
          '`cout * 9 * cin`, seed(0), rand of a span, an Int expression\'s binding, a range of '
          'one: proved; a range of a comptime expression of literals, a float constant, a group '
          'under /, an Int group under /, `hb * 2 * 3`, random_float64, rand as r, rand from '
          'mine: a candidate naming the form',
          rows(CASES), want(CASES))
    conds = {}
    for n in ('setitem', 'as_span', 'int', 'group', 'chain', 'literals', 'seed', 'rand'):
        c = CASES[n]
        _, cond = C.condition_of({'a.mojo': E.K,
                                  't.mojo': E.HD + ''.join(c[3:]) + C.MAIN.format(c[0])})
        conds[n] = sweep_complete.condition_text(cond)

    def pre(d):
        return ('the test reaches this enqueue call with these arguments if these pinned calls '
                f'return normally: DeviceContext at t.mojo:{5 + d}, ctx.enqueue_create_buffer at '
                f't.mojo:{6 + d}')
    check('host: the conditions name the host buffer\'s calls, the Int operators and std.random\'s '
          'calls by line',
          conds, {'setitem': pre(0) + ', ctx.enqueue_create_host_buffer at t.mojo:7, range at '
                  't.mojo:8, hb.__setitem__ at t.mojo:9',
                  'as_span': pre(0) + ', ctx.enqueue_create_host_buffer at t.mojo:7, hb.as_span at '
                  't.mojo:8',
                  'int': pre(0) + ', (h * w).__mul__ at t.mojo:10, h.__mul__ at t.mojo:10, '
                  'w.__sub__ at t.mojo:11',
                  'group': pre(0) + ', (h + 2 - 3).__floordiv__ at t.mojo:9, (h + 2).__sub__ at '
                  't.mojo:9, h.__add__ at t.mojo:9',
                  'chain': pre(0) + ', (cout * 9).__mul__ at t.mojo:10, cout.__mul__ at t.mojo:10, '
                  '(cout * S).__mul__ at t.mojo:11, cout.__mul__ at t.mojo:11',
                  'literals': pre(0) + ', cache_length.__add__ at t.mojo:9',
                  'seed': pre(1) + ', seed at t.mojo:8',
                  'rand': pre(1) + ', ctx.enqueue_create_host_buffer at t.mojo:8, hb.as_span at '
                  't.mojo:9, rand at t.mojo:9'})
    regress = {n: CASES[n] for n in ('setitem', 'as_span', 'unsafe_ptr', 'int', 'literals',
                                     'comptime range', 'seed', 'rand', 'group', 'comptime group',
                                     'chain', 'chain of a pinned value')}
    std, selfs, prec = dict(sweep_scope.STD_READ), sweep_scope.INT_SELF, sweep_implicit.PREC
    methods, creates, ops, fixture, lit = (sweep_scope.INT_METHODS, dict(sweep_scope.CREATES),
                                           sweep_implicit.LIT_OPS, T.fixture_table,
                                           sweep_scope.lit_decl)
    got = []
    try:
        sweep_scope.INT_METHODS = ()
        got.append(rows(regress))
        sweep_scope.INT_METHODS = methods
        T.fixture_table = lambda: {k: v for k, v in fixture().items() if k != 'HostBuffer'}
        got.append(rows(regress))
        T.fixture_table = fixture
        del sweep_scope.CREATES['enqueue_create_host_buffer']
        got.append(rows(regress))
        sweep_scope.CREATES.update(creates)
        sweep_implicit.LIT_OPS = ()
        got.append(rows(regress))
        sweep_implicit.LIT_OPS = ops
        sweep_scope.lit_decl = lambda b: False
        got.append(rows(regress))
        sweep_scope.lit_decl = lit
        for n in ('seed', 'rand'):
            sweep_scope.STD_READ.pop(n, None)
        got.append(rows(regress))
        sweep_scope.STD_READ.update(std)
        sweep_scope.INT_SELF = ()
        got.append(rows(regress))
        sweep_scope.INT_SELF = selfs
        sweep_implicit.PREC = {}
        got.append(rows(regress))
        got.append(sweep_complete.condition_text(C.condition_of({
            'a.mojo': E.K, 't.mojo': E.HD + C.MAIN.format(CASES['chain'][0])})[1]))
    finally:
        sweep_scope.INT_SELF, sweep_implicit.PREC = selfs, prec
        sweep_scope.INT_METHODS, sweep_implicit.LIT_OPS, T.fixture_table = methods, ops, fixture
        sweep_scope.lit_decl = lit
        sweep_scope.CREATES.update(creates)
        sweep_scope.STD_READ.update(std)
    sure, m = C.SURE, lambda f, ln: C.may(f'a call of unknown completion ({f}) at t.mojo:{ln}')
    hw, hb2 = m('(h * w).__mul__', 10), m('(hb * 2).__mul__', 8)
    no_self = [m('(h + 2).__sub__', 9), m('(size - FILTER).__floordiv__', 10),
               m('(cout * 9).__mul__', 10), hb2]
    check('host: the mutants: no Int method read: the Int products, sums and differences '
          'candidates; no HostBuffer in the table: the store and hb * 2 candidates (a written '
          'method of a pinned type is read by its type, not the table); CREATES without the host '
          'buffer: the store, as_span, unsafe_ptr and hb * 2 candidates; no operator giving a '
          'literal: each Int expression\'s operation a candidate; no comptime integer literal '
          'read: `(h * w) * S`, `size - FILTER`, `cout * S` and the store over range(N) '
          'candidates; seed and rand not read from std.random: their calls candidates; the other '
          'rows proved (`(hb * 2) * 3` a candidate under each)',
          got[:6], [[sure, sure, sure, m('h.__mul__', 10), m('cache_length.__add__', 9), sure, sure,
                 sure, m('h.__add__', 9), m('size.__sub__', 10), m('cout.__mul__', 10), hb2],
                [m('hb.__setitem__', 9), sure, sure, sure, sure, m('hb.__setitem__', 10), sure,
                 sure, sure, sure, sure, m('hb.__mul__', 8)],
                [m('hb.__setitem__', 9), m('hb.as_span', 8), m('hb.unsafe_ptr', 8), sure, sure,
                 m('hb.__setitem__', 10), sure, m('hb.as_span', 9), sure, sure, sure,
                 m('hb.__mul__', 8)],
                [sure, sure, sure, hw] + [sure] * 4 + no_self,
                [sure, sure, sure, hw, sure, m('hb.__setitem__', 10), sure, sure, sure,
                 m('size.__sub__', 10), m('cout.__mul__', 11), hb2],
                [sure] * 6 + [m('seed', 8), m('rand', 9)] + [sure] * 3 + [hb2]])
    check('host: the result type\'s mutants: no SIMD operator read as `-> Self` (`INT_SELF` '
          'empty): each Int expression\'s operation a candidate (`(h * w) * S`, `(h + 2) - 3`, '
          '`(size - FILTER) // stride`, `(cout * 9) * cin`); no precedence (`PREC` empty): '
          '`(hb * 2) * 3` proved as `2 * 3` (the atom\'s reading), `cout * 9 * cin` read as '
          '`9 * cin` (`cin.__rmul__`, its condition naming no `(cout * 9).__mul__`); the other '
          'rows proved',
          got[6:], [[sure, sure, sure, hw] + [sure] * 4 + no_self, [sure] * 12,
                    pre(0) + ', cin.__rmul__ at t.mojo:10, cout.__mul__ at t.mojo:10, '
                    'cin.__rmul__ at t.mojo:11, cout.__mul__ at t.mojo:11'])
    check('host: a backquoted name on one line blanked (a `#` or a bracket in it no comment or '
          'bracket), one across lines not (its `#` a comment)',
          [sweep_scope.code('x = `#a[` + y  # c\n'), sweep_scope.code('x = `a\n#b`\n')],
          ['x = `   ` + y     \n', 'x = `a\n   \n'])

    def table(name, edit=None):
        lib = env['o'] / f'hlib-{name}'
        pin = T.pinned_lib(lib, edit)
        try:
            return ['derived', W.int_table(lib, pin) == {'Int': fixture()['Int']}]
        except W.Unpinned as e:
            return ['refused', str(e).replace(str(lib) + '/', '')]

    def simd(old, new):
        return lambda k, x: x.replace(old, new) if k == 'std.simd' else x
    srel, lrel = W.PINNED_INT['std.simd'][0], W.PINNED_INT['std.builtin.int_literal'][0]
    link = 'as the reader read it at the pinned file (the pinned Int\'s link to SIMD)'
    try:
        none = ['derived', W.int_table(None)]
    except W.Unpinned as e:
        none = ['refused', str(e)]
    check('host: Int\'s table from the stand-ins of simd.mojo and int_literal.mojo: derived; Int '
          'another Scalar, defined again, Scalar of another length, its attribute out of '
          'backquotes, IntLiteral not nonmaterializable as Int, no library: refused, naming the '
          'file',
          [table('ok'), table('i64', simd('Scalar[DType.int]', 'Scalar[DType.int64]')),
           table('again', lambda k, x: x + 'comptime Int = Scalar[DType.int]\n'
                 if k == 'std.simd' else x),
           table('len2', simd('_mlir_value = 1', '_mlir_value = 2')),
           table('ticks', simd('`#lit.struct<{_mlir_value = 1}> : `',
                               '#lit.struct<{_mlir_value = 1}> : ')),
           table('lit', lambda k, x: x.replace('(Int)', '(Int32)')
                 if k == 'std.builtin.int_literal' else x),
           none],
          [['derived', True], ['refused', f'{srel} does not define Int once, {link}'],
           ['refused', f'{srel} does not define Int once, {link}'],
           ['refused', f'{srel} does not define Scalar once, {link}'],
           ['refused', f'{srel} does not define Scalar once, {link}'],
           ['refused', f'{lrel} does not declare struct IntLiteral once, nonmaterializable as Int '
            '(an integer literal\'s declaration of type Int)'],

           ['refused', 'no library (--lib) to read the pinned Int from']])
    check('host: SIMD.__mul__ declaring another result than `-> Self` (an Int operation\'s '
          'result type, `INT_SELF`): refused, naming the file and line',
          table('result', simd('__mul__(self, rhs) -> Self:', '__mul__(self, rhs) -> R:')),
          ['refused', f'{srel}:1261: SIMD.__mul__ does not declare `-> Self` on its line (an Int '
           'operation\'s result type)'])

    def stds(name, edit=None, drop=None):
        lib = env['o'] / f'slib-{name}'
        pin = T.pinned_lib(lib, edit)
        if drop:
            (lib / W.PINNED_STD[drop][0]).unlink()
        try:
            return ['derived', W.std_names(lib, pin) == W.STD_READ]
        except W.Unpinned as e:
            return ['refused', str(e).replace(str(lib) + '/', '')]

    def of(key, f):
        return lambda k, x: f(x) if k == key else x
    ri, rr = (W.PINNED_STD[k][0] for k in ('std.random', 'std.random.random'))
    defs = 'module\'s definition of it)'
    check('host: seed and rand read from the pinned std.random (`std_names`): its __init__.mojo '
          'binding them from another module, or with a `*` import; random.mojo taking seed\'s '
          'parameter `mut`, defining no rand, importing seed, missing: refused, named (the '
          'stand-ins derived: the check of `pinned: the standard library\'s names`)',
          [stds('other', of('std.random', lambda x: x.replace('from .random', 'from .philox'))),
           stds('star', of('std.random', lambda x: x + 'from .more import *\n')),
           stds('mut', of('std.random.random', lambda x: x.replace('(a: Int)', '(mut a: Int)'))),
           stds('norand', of('std.random.random', lambda x: x.replace('def rand', 'def randn'))),
           stds('import', of('std.random.random', lambda x: 'from .more import seed\n' + x)),
           stds('missing', drop='std.random.random')],
          [['refused', f'{ri} does not re-export seed by one `from .random import seed` (line 1; '
            'the pinned module\'s link to the pinned type)'],
           ['refused', f'{ri}:{T.std_text("std.random").count(chr(10)) + 1} has a `*` import, '
            'which may bind seed, rand again'],
           ['refused', f'{rr}:9: seed: the parameter `mut a: Int` is not read (the pinned '
            'definition\'s convention)'],
           ['refused', f'{rr} does not define rand at the top level, or imports it (the pinned '
            + defs],
           ['refused', f'{rr} does not define seed at the top level, or imports it (the pinned '
            + defs],
           ['refused', f'{rr} is missing (the pinned module std.random.random)']])
    # the allocator's call the whole initializer (`sweep_scope.one_call`): the host buffer it
    # returns called again is no `HostBuffer`, so the store is of unknown completion; the mutant
    # that reads the call to its `[` only (`one_call` true) proves the row
    again = {'called again': (HOST.replace('(8)', '(8)(2)') + 'for i in range(8):\n'
                              '        hb[i] = 1.0', 'hb.__setitem__', 9)}
    one = sweep_scope.one_call
    try:
        sweep_scope.one_call = lambda text, i: True
        mutant = rows(again)
    finally:
        sweep_scope.one_call = one
    check('host: an allocator call called again (`(8)(2)`): no HostBuffer, the store a candidate; '
          'the mutant reading the call to its `[` only: proved',
          [rows(again), mutant], [want(again), [C.SURE]])
    calls = ['ctx.m[D](8)', 'ctx.m[D[2]](f(8))  ', 'ctx.m[D] (8)', 'ctx.m[D](8)[0]',
             'ctx.m[D](8).as_span()', 'ctx.m[D](8) + 1', 'ctx.m[D](8)(2)', 'ctx.m[D]', 'ctx.m[D](8']
    check('host: one_call: one call with balanced brackets and nothing after it (white space '
          'aside); not an index, a method, a sum or a second call after it, no arguments, an '
          'unclosed call', [sweep_scope.one_call(t, t.index('[')) for t in calls],
          [True] * 3 + [False] * 6)
    inits = ['Int(i)', 'Int (i)  ', 'Int(i) < Int(j)', 'Int(i) + 1', 'Int(i)(2)', 'Int(i']

    def typed() -> list:
        out = []
        for x in inits:
            t = f'def f(i: Int, j: Int):\n    var b = {x}\n    _ = b\n'
            out.append(sweep_scope.Src(t, 't.mojo').type_of('b', t.index('_ = b')))
        return out
    was = dict(sweep_scope.PINNED), dict(sweep_scope.BUILTIN), dict(sweep_scope.STD)
    try:
        W.use_pinned(T.fixture_table())
        got = [typed()]
        sweep_scope.one_call = lambda text, i: True
        got.append(typed())
    finally:
        sweep_scope.one_call = one
        W.use_pinned(*was)
    check('host: type_of: a constructor\'s call the whole initializer (Int(i), Int (i)): Int; a '
          'comparison or a sum after it, a second call, an unclosed call: none; the mutant '
          'reading the constructor to its ( only: each Int', got,
          [['Int', 'Int', None, None, None, None], ['Int'] * 6])
    return {}
