"""The self-test's checks of the reader's `Int` expressions: a comparison's left operand by Mojo's
precedence (sweep_implicit.py: `PREC`, `COMPARE`, `forms`' `left_of`), the type of a binding of an
`Int` expression (sweep_scope.py: `Src.type_of`; sweep_implicit.py: `int_kind`) and a compile-time
`Int` (sweep_complete.py: `operand_kinds`' `cint`), each case in the shape of a line of a test of
modular 483e1348 that the witness step's run on the 96 rows stopped at or reads, written by hand.
Parts as safe_sweep_test.py's docstring says."""
import sweep_complete
import sweep_implicit
import sweep_scope
import sweep_test_complete as C
import sweep_test_edges as E
import sweep_test_host as H
import sweep_test_witness as T
import sweep_witness as W

# a host buffer the enqueue call returns (the binding `Src.type_of` reads by `CREATES`)
HOST = H.HOST
# each case's statements in main (`C.MAIN`), and the form a candidate names with its line (`None`:
# the row is proved)
COMPARE = {
    # max/kernels/test/gpu/nn/test_cumsum_gpu.mojo :52 (`if num_chunks * chunk < length`), a
    # comparison after a sum and after a product of `Int` values: the left operand the run
    # before it (`(x + 1).__lt__`, `(a * b).__lt__`), each an `Int` expression
    'sum': ('var x: Int = 4\n    _ = x + 1 < 2', None, None),
    'product': ('var a: Int = 4\n    var b: Int = 2\n    if a * b < 9:\n        pass', None,
                None),
    # a chain (test_cumsum_gpu.mojo :186 `0 < length <= n`'s shape, its operands `Int` values):
    # `x < y` and `y <= 9`, each of two `Int` values
    'chain': ('var x: Int = 4\n    var y: Int = 2\n    _ = x < y <= 9', None, None),
    # a host buffer's product compared (no comparison of its product's result read): the left
    # operand `hb * 2`, of no type read (as the atom `2` read it, `2 < 3` returned)
    'pinned product': (HOST + '_ = hb * 2 < 3', '(hb * 2).__lt__', 8),
}
# the statements of `run[cin: Int, cout: Int](ctx, batch, h, stride)`, which main calls before
# the launch in it (the shape of test_conv2d_sm100_column.mojo's `run_problem`, :218-257), and the
# form a candidate names with its line
TYPED = {
    # test_conv2d_sm100_column.mojo :253, :257: a binding of an `Int` expression, then a product of
    # it with `Int` values and a compile-time `Int` parameter
    'column': ('var out_h = (h + 2 - 3) // stride + 1\n    _ = batch * out_h * cout', None, None),
    # test_conv2d_sm100_column.mojo :255: `Int` values times a compile-time `Int` parameter
    'parameter': ('_ = batch * h * cin', None, None),
    # test_conv2d_sm100_k1x5.mojo :164, :167 (its `S` a `comptime` integer literal): an `Int`
    # less a group of literals, bound, then multiplied
    'k1x5': ('var ow = h - (S - 1)\n    _ = batch * ow', None, None, 'comptime S = 5\n'),
    # test_conv_gpu_residual_fallback.mojo :79, :82, :89-90: a binding of an `Int` product, the
    # end of a range a host buffer is stored over
    'residual': ('var n_act = h * batch\n    var hb = ctx.enqueue_create_host_buffer'
                 '[DType.float32](n_act)\n    for i in range(n_act):\n        hb[i] = 1.0', None,
                 None),
    # test_conv_sm100_flux.mojo :56, :60: a `comptime` product of compile-time `Int` parameters,
    # then an `Int` value times it
    'comptime': ('comptime size = cin * cout\n    _ = batch * size', None, None),
    # the limits, each a candidate: a binding of an `Int` under `/` (`__truediv__` declares no
    # `-> Self`: its result no `Int` read), a `comptime` product of literals (an `IntLiteral`, no
    # `Int`: int_literal.mojo :183), each used as an `Int`
    'truediv': ('var n = h / 2\n    _ = n + 1', 'n.__add__', 6),
    'literals': ('comptime n = 4 * 2\n    _ = h + n', 'h.__add__', 6),
}
# statements of `run` as `TYPED`'s (its module lines the fourth item on): a `for` over the range of
# an `Int` expression, the pinned `ceildiv` and an integer literal on the left of an `Int`
RANGES = {
    # test_conv_dgrad_fp32.mojo :102, test_conv_gpu.mojo :843: the range of a product of `Int`
    # values, its target used as an `Int`
    'product': ('for i in range(batch * h):\n        _ = i + 1', None, None),
    # test_cumsum_gpu.mojo :78, `range(n, n + _GUARD)` (its `_GUARD` a `comptime` literal)
    'sum': ('for i in range(h, h + S):\n        _ = i * 2', None, None, 'comptime S = 5\n'),
    # test_conv_sm100_flux.mojo :84-85: the range of a compile-time `Int` parameter, its target
    # times another
    'parameter': ('for r in range(cin):\n        _ = r * cout', None, None),
    # test_mla_prefill_plan_chunk_overflow.mojo :52, :56, :69-70: the pinned `ceildiv` of an `Int`
    # expression and a `comptime` literal, then a `comptime` literal times it (`n.__rmul__`)
    'ceildiv': ('comptime b = 2\n    var n = ceildiv(h + stride, P)\n    _ = b * n', None, None,
                'from std.math import ceildiv\n', 'comptime P = 128\n'),
    # the limits, each a candidate naming its form: a range under `/` (`__truediv__`, no
    # `-> Self`), `ceildiv` of a float literal, a literal compared on the left of an `Int` (no
    # reflected comparison read)
    'truediv': ('for i in range(h / 2):\n        _ = i + 1', 'i.__add__', 6),
    'float': ('var n = ceildiv(h, 4.0)\n    _ = n + 1', 'n.__add__', 7,
              'from std.math import ceildiv\n'),
    'compared': ('_ = 2 < h', '2.__lt__', 5),
}
# main's statements (`C.MAIN`): a value of a pinned float cast under an operator
FLOATS = {
    # max/examples/gpu-intro/vector_addition.mojo :66-68: a host buffer stored at a target over
    # the pinned range, the value a cast of a product of a cast and a float literal
    'cast': (HOST + 'for i in range(4):\n        hb[i] = Float32(Float64(i) * 0.5)', None, None),
    # a cast times an integer literal, two casts compared
    'literal': ('var x: Int = 4\n    _ = Float64(x) * 2\n    _ = Float32(x) < Float32(1.5)', None,
                None),
    # the limits, each a candidate naming its form: a cast times an `Int` (no implicit
    # constructor of the cast's type from an `Int` read), a product of a product of a cast (an
    # operation's result of no type read)
    'int': ('var x: Int = 4\n    _ = Float64(x) * x', 'Float64(x).__mul__', 8),
    'product': ('var x: Int = 4\n    _ = Float64(x) * 0.5 * 2.0', '(Float64(x) * 0.5).__mul__', 8),
}
# t.mojo's `run`, launching a.mojo's `k` after a case's statements, and main calling it
RUN = ('\ndef run[cin: Int, cout: Int](ctx: DeviceContext, batch: Int, h: Int, stride: Int) '
       'raises:\n    {}\n' + E.BUF + E.GO +
       '\ndef main() raises:\n    var ctx = DeviceContext()\n    run[2, 4](ctx, 3, 4, 1)\n')


def typed_text(c: tuple) -> str:
    """t.mojo of a `TYPED` case: `E.HD`, the case's module lines, then `RUN` with its
    statements."""
    return E.HD + ''.join(c[3:]) + RUN.format(c[0])


def typed_rows(cases: dict[str, tuple]) -> list:
    """`E.pinned_entries`' row of each `TYPED` case."""
    return list(E.pinned_entries({n: typed_text(c) for n, c in cases.items()}).values())


def conditions(texts: dict[str, str]) -> dict[str, str]:
    """The condition of each proved case's row (t.mojo's text), as its witness reads it."""
    return {n: sweep_complete.condition_text(C.condition_of({'a.mojo': E.K, 't.mojo': t})[1])
            for n, t in texts.items()}


def part_compare(env: dict) -> dict:
    """A comparison's left operand by Mojo's precedence (`PREC`, its manual's table at modular
    483e1348) on the shapes of the 96 rows' tests (`COMPARE`): `x + 1 < 2` and `a * b < 9` of
    `Int` values, the first read as `(x + 1).__lt__` (no more `1 < 2` of two literals), the second
    in an `if` header; a chain, `x < y <= 9`, read as its two comparisons; each row proved, its
    condition naming each by line; the limit, a host buffer's product compared (`hb * 2 < 3`): a
    candidate naming `(hb * 2).__lt__`. The mutants: the old precedence (no comparison and no `**`
    in `PREC`): `hb * 2 < 3` proved (as `2 < 3`), the conditions naming the comparisons on the
    atom before them (`x + 1 < 2` naming only `x.__add__`, `1 < 2` returning; `a * b < 9`
    naming `b.__lt__`); the comparisons not chained (`COMPARE`
    another level, so a comparison takes the one before it: `(x < y) <= 9`): the chain a candidate
    naming `(x < y).__le__`. Then `forms` on statements by hand: `**` grouping from the right and
    binding tighter than a unary operator (`-a ** b * c`), a unary operator's operand in a
    product's run (`x * -a + c`), `not in` and `is not` after a sum, `not` looser than a
    comparison."""
    check = env['check']
    check('ints: x + 1 < 2, if a * b < 9, x < y <= 9 of Int values: proved; hb * 2 < 3: a '
          'candidate naming (hb * 2).__lt__', H.rows(COMPARE), H.want(COMPARE))
    texts = {n: E.HD + C.MAIN.format(COMPARE[n][0]) for n in ('sum', 'product', 'chain')}
    base = ('the test reaches this enqueue call with these arguments if these pinned calls return '
            'normally: DeviceContext at t.mojo:5, ctx.enqueue_create_buffer at t.mojo:6')
    want = {'sum': base + ', (x + 1).__lt__ at t.mojo:8, x.__add__ at t.mojo:8',
            'product': base + ', (a * b).__lt__ at t.mojo:9, a.__mul__ at t.mojo:9',
            'chain': base + ', x.__lt__ at t.mojo:9, y.__le__ at t.mojo:9'}
    check('ints: the conditions name each comparison by its left operand\'s run', conditions(texts),
          want)
    prec, cmp = sweep_implicit.PREC, sweep_implicit.COMPARE
    got = []
    try:
        sweep_implicit.PREC = {k: v for k, v in prec.items() if 0 <= v < prec['**']}
        got.append([H.rows(COMPARE), conditions(texts)])
        sweep_implicit.PREC, sweep_implicit.COMPARE = prec, None
        got.append(H.rows(COMPARE))
    finally:
        sweep_implicit.PREC, sweep_implicit.COMPARE = prec, cmp
    sure = C.SURE
    check('ints: the mutants: the old precedence: hb * 2 < 3 proved, x + 1 < 2 naming only '
          'x.__add__ (1 < 2 returning) and a * b < 9 naming b.__lt__; the comparisons not chained: '
          'x < y <= 9 a candidate naming (x < y).__le__',
          got, [[[sure] * 4, {'sum': base + ', x.__add__ at t.mojo:8',
                              'product': base + ', a.__mul__ at t.mojo:9, b.__lt__ at t.mojo:9',
                              'chain': want['chain']}],
                [sure, sure, C.may('a call of unknown completion ((x < y).__le__) at t.mojo:9'),
                 C.may('a call of unknown completion ((hb * 2).__lt__) at t.mojo:8')]])
    kinds = {n: 'int' for n in ('a', 'b', 'c', 'x', 'y')}
    got = [[lab for _, _, lab, _ in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'value'), lambda t: True)] for s in
        ('_ = -a ** b * c', '_ = a ** b ** c', '_ = x * -a + c', '_ = x + 1 not in c',
         '_ = x + 1 is not c', '_ = not a + b < c')]
    check('ints: forms by precedence: ** from the right and tighter than unary -, a unary '
          'operand in a product\'s run, not in and is not after a sum, not looser than <',
          got, [['(a ** b).__neg__', 'a.__pow__', '(-a ** b).__mul__'], ['a.__pow__', 'b.__pow__'],
                ['a.__neg__', 'x.__mul__', '(x * -a).__add__'],
                ['x.__add__', 'c.__contains__'], ['x.__add__', '(x + 1).__isnot__'],
                ['a.__add__', '(a + b).__lt__']])
    return {}


def part_typed(env: dict) -> dict:
    """The type of a binding of an `Int` expression (`Src.type_of`, `int_kind`) and a compile-time
    `Int` (`operand_kinds`' `cint`), on the shapes of the 96 rows' tests (`TYPED`, in `run[cin: Int,
    cout: Int]`): `var out_h = (h + 2 - 3) // stride + 1` then `batch * out_h * cout`; `batch * h *
    cin`; `var ow = h - (S - 1)` (`S` a `comptime` literal) then `batch * ow`; a host buffer stored
    over the range of `var n_act = h * batch`; `comptime size = cin * cout` then `batch * size`:
    each row proved, its condition naming the forms by line; the limits, each a candidate naming its
    form: a binding under `/` used as an `Int` (`n + 1`), a `comptime` product of literals (an
    `IntLiteral`) added to an `Int` (`h + n`). The mutants: a declaration typed `Int` only for one
    integer literal (the old rule: `int_kind` in sweep_scope reading one literal alone): the column,
    k1x5, residual and comptime rows candidates naming the first form that uses the binding
    (`batch.__mul__`, `hb.__setitem__`); no compile-time `Int` read as `Int` (`INT_KINDS` without
    `cint`): the column, parameter and comptime rows candidates naming the product with the
    parameter or the `comptime` name; the others proved."""
    check = env['check']
    check('ints: bindings of Int expressions and compile-time Int parameters as Int: proved; '
          'n = h / 2 then n + 1, comptime n = 4 * 2 then h + n: a candidate naming the form',
          typed_rows(TYPED), H.want(TYPED))
    pre = 'the test reaches this enqueue call with these arguments if these pinned calls return ' \
        'normally: '

    def post(d: int) -> str:
        return f', ctx.enqueue_create_buffer at t.mojo:{7 + d}, DeviceContext at t.mojo:{11 + d}'
    check('ints: the conditions name the forms on the bindings by line (run\'s, then main\'s)',
          conditions({n: typed_text(TYPED[n]) for n in ('column', 'k1x5', 'residual', 'comptime')}),
          {'column': pre + '((h + 2 - 3) // stride).__add__ at t.mojo:5, (h + 2 - 3).__floordiv__ '
           'at t.mojo:5, (h + 2).__sub__ at t.mojo:5, h.__add__ at t.mojo:5, (batch * '
           'out_h).__mul__ at t.mojo:6, batch.__mul__ at t.mojo:6' + post(0),
           'k1x5': pre + 'h.__sub__ at t.mojo:6, batch.__mul__ at t.mojo:7' + post(1),
           'residual': pre + 'h.__mul__ at t.mojo:5, ctx.enqueue_create_host_buffer at t.mojo:6, '
           'range at t.mojo:7, hb.__setitem__ at t.mojo:8' + post(2),
           'comptime': pre + 'batch.__mul__ at t.mojo:6' + post(0)})
    regress = {n: TYPED[n] for n in ('column', 'parameter', 'k1x5', 'residual', 'comptime')}
    kinds, lit_kind = sweep_implicit.INT_KINDS, sweep_scope.int_kind
    got = []
    try:
        sweep_scope.int_kind = lambda ts, kind_of, call_of=None: 'lit' if len(ts) == 1 and \
            ts[0].kind == 'num' and sweep_implicit.INT_LITERAL.fullmatch(ts[0].text) else None
        got.append(typed_rows(regress))
        sweep_scope.int_kind = lit_kind
        sweep_implicit.INT_KINDS = ('int', 'lit')
        got.append(typed_rows(regress))
    finally:
        sweep_implicit.INT_KINDS, sweep_scope.int_kind = kinds, lit_kind
    sure, m = C.SURE, lambda f, ln: C.may(f'a call of unknown completion ({f}) at t.mojo:{ln}')
    check('ints: the mutants: a declaration typed Int only for one literal: the column, k1x5, '
          'residual and comptime rows candidates; no compile-time Int: the column, parameter and '
          'comptime rows candidates; the others proved',
          got, [[m('batch.__mul__', 6), sure, m('batch.__mul__', 7),
                 m('hb.__setitem__', 8), m('batch.__mul__', 6)],
                [m('(batch * out_h).__mul__', 6), m('(batch * h).__mul__', 5), sure, sure,
                 m('batch.__mul__', 6)]])
    return {}


def part_ranges(env: dict) -> dict:
    """A `for` target over the range of an `Int` expression, the pinned `ceildiv` of `Int`
    expressions (`Src.type_of`, `int_kind`'s `call_of`) and an integer literal on the left of an
    `Int`, read as the `Int`'s reflected method (`forms`, `INT_REFLECTED`), on the shapes of the
    96 rows' tests (`RANGES`): `range(batch * h)`, `range(h, h + S)`, `range(cin)` (a
    compile-time parameter), `var n = ceildiv(h + stride, P)` then `b * n` (`b` a `comptime`
    literal): each row proved, its condition naming the forms by line (`n.__rmul__`); the limits
    each a candidate naming its form (`range(h / 2)`, `ceildiv(h, 4.0)`, `2 < h`). The mutants: a
    `for`'s range read only for one literal or name (the old rule: `int_kind` reading one token
    alone): the product and sum rows candidates naming the target's form, the ceildiv row naming
    `b.__mul__`; no call read in an `Int` expression (`int_kind` with no `call_of`) and no
    reflected method (`INT_REFLECTED` empty): the ceildiv row a candidate naming `b.__mul__`, the
    others proved. Then `int_table` on the stand-in of the pinned simd.mojo with `__rmul__`
    declaring another result: refused, naming the file and line."""
    check = env['check']
    check('ints: ranges of Int expressions, ceildiv and a literal times an Int: proved; '
          'range(h / 2), ceildiv(h, 4.0), 2 < h: a candidate naming the form',
          typed_rows(RANGES), H.want(RANGES))
    pre = 'the test reaches this enqueue call with these arguments if these pinned calls return ' \
        'normally: '

    def post(d: int) -> str:
        return f', ctx.enqueue_create_buffer at t.mojo:{7 + d}, DeviceContext at t.mojo:{11 + d}'
    check('ints: the conditions name the ranges\' forms, ceildiv and n.__rmul__ by line',
          conditions({n: typed_text(RANGES[n]) for n in ('product', 'ceildiv')}),
          {'product': pre + 'batch.__mul__ at t.mojo:5, range at t.mojo:5, i.__add__ at '
           't.mojo:6' + post(0),
           'ceildiv': pre + 'ceildiv at t.mojo:8, h.__add__ at t.mojo:8, n.__rmul__ at t.mojo:9' +
           post(3)})
    regress = {n: RANGES[n] for n in ('product', 'sum', 'parameter', 'ceildiv')}
    kind, refl = sweep_scope.int_kind, sweep_scope.INT_REFLECTED
    got = []
    try:
        sweep_scope.int_kind = lambda ts, kind_of, call_of=None: kind(ts, kind_of, call_of) \
            if len(ts) == 1 else None
        got.append(typed_rows(regress))
        sweep_scope.int_kind = lambda ts, kind_of, call_of=None: kind(ts, kind_of)
        got.append(typed_rows(regress))
        sweep_scope.int_kind = kind
        sweep_scope.INT_REFLECTED = ()
        got.append(typed_rows(regress))
    finally:
        sweep_scope.int_kind, sweep_scope.INT_REFLECTED = kind, refl
    sure, m = C.SURE, lambda f, ln: C.may(f'a call of unknown completion ({f}) at t.mojo:{ln}')
    check('ints: the mutants: a range read for one token: the product and sum rows candidates; '
          'no call in an Int expression, no reflected method: the ceildiv row a candidate naming '
          'b.__mul__; the others proved',
          got, [[m('i.__add__', 6), m('i.__mul__', 7), sure, m('b.__mul__', 9)],
                [sure, sure, sure, m('b.__mul__', 9)], [sure, sure, sure, m('b.__mul__', 9)]])
    lib = env['o'] / 'ilib-rmul'
    pin = T.pinned_lib(lib, lambda k, x: x.replace('__rmul__(self, rhs) -> Self:',
                                                   '__rmul__(self, rhs) -> R:')
                       if k == 'std.simd' else x)
    try:
        got = ['derived', W.int_table(lib, pin)]
    except W.Unpinned as e:
        got = ['refused', str(e).replace(str(lib) + '/', '')]
    check('ints: SIMD.__rmul__ declaring another result than `-> Self` (`INT_REFLECTED`): '
          'refused, naming the file and line', got,
          ['refused', f'{W.PINNED_INT["std.simd"][0]}:2004: SIMD.__rmul__ does not declare '
           '`-> Self` on its line (an Int operation\'s result type)'])
    return {}


def part_floats(env: dict) -> dict:
    """A value of a pinned float cast (`forms`' `float`, `sweep_scope.FLOATS`) under the pinned
    SIMD's operators, its other operand such a value or a literal (`FLOAT_KINDS`), on the shape of
    gpu-intro's vector_addition.mojo :66-68 (`FLOATS`): `hb[i] = Float32(Float64(i) * 0.5)` over
    the pinned range, `Float64(x) * 2` and `Float32(x) < Float32(1.5)`: each row proved, the first
    one's condition naming `Float64(i).__mul__` by line; the limits, each a candidate naming its
    form: a cast times an `Int` (`Float64(x) * x`), a product of a product of a cast. Then `forms`
    on statements by hand: a cast's negation pinned, a cast whose name is not the pinned one
    (`pinned_name` false) of unknown completion. The mutants: no cast read (`FLOATS` empty): the
    cast and literal rows candidates naming `Float64(i).__mul__` and `Float64(x).__mul__`; no
    literal taken (`FLOAT_KINDS` the float values only): the same two candidates."""
    check = env['check']
    check('ints: a pinned float cast under an operator with a float value or a literal: proved; '
          'times an Int, a product of a product: a candidate naming the form',
          H.rows(FLOATS), H.want(FLOATS))
    base = ('the test reaches this enqueue call with these arguments if these pinned calls return '
            'normally: DeviceContext at t.mojo:5, ctx.enqueue_create_buffer at t.mojo:6, ')
    check('ints: the condition names Float64(i).__mul__ by line',
          conditions({'cast': E.HD + C.MAIN.format(FLOATS['cast'][0])}),
          {'cast': base + 'ctx.enqueue_create_host_buffer at t.mojo:7, range at t.mojo:8, '
           'Float32 at t.mojo:9, Float64 at t.mojo:9, Float64(i).__mul__ at t.mojo:9, '
           'hb.__setitem__ at t.mojo:9'})
    kinds = {'a': 'int', 'F': 'type'}
    got = [[(lab, v) for _, _, lab, v in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'type'), lambda t: ok)] for s, ok in
        (('_ = -Float64(a)', True), ('_ = Float64(a) * 0.5', False))]
    check('ints: forms of a cast: its negation pinned; a cast not the pinned one: unknown',
          got, [[('Float64(a).__neg__', sweep_implicit.PINNED)],
                [('Float64(a).__mul__', sweep_implicit.UNKNOWN)]])
    regress = {n: FLOATS[n] for n in ('cast', 'literal')}
    floats, fk = sweep_scope.FLOATS, sweep_implicit.FLOAT_KINDS
    got = []
    try:
        sweep_scope.FLOATS = ()
        got.append(H.rows(regress))
        sweep_scope.FLOATS, sweep_implicit.FLOAT_KINDS = floats, ('float',)
        got.append(H.rows(regress))
    finally:
        sweep_scope.FLOATS, sweep_implicit.FLOAT_KINDS = floats, fk
    m = lambda f, ln: C.may(f'a call of unknown completion ({f}) at t.mojo:{ln}')
    check('ints: the mutants: no cast read, no literal taken: the cast and literal rows '
          'candidates naming the cast\'s product', got,
          [[m('Float64(i).__mul__', 9), m('Float64(x).__mul__', 8)]] * 2)
    return {}


# statements of `run` as `TYPED`'s: a right operand by precedence, two casts' dtypes, the empty
# tuple bound
OPERANDS = {
    # an integer literal compared with a product of a literal and an `Int` (`1 < (2 * h)`, the
    # literal on the left of an `Int` compared: no reflected comparison read), and the control,
    # an `Int` compared with a sum of `Int` values
    'product': ('_ = 1 < 2 * h', '1.__lt__', 5),
    'sum': ('_ = h < h + 1', None, None),
    # two casts' values multiplied: of two dtypes (no implicit constructor of one from the
    # other), and the control, of one
    'dtypes': ('_ = Float32(h) * Float64(h)', 'Float32(h).__mul__', 5),
    'dtype': ('_ = Float64(h) * Float64(h)', None, None),
    # test_tuple.mojo :234's `var t = ()` (a tuple), then used as an `Int`, and the control, a
    # group of an integer literal
    'tuple': ('var t = ()\n    _ = t + 1', 't.__add__', 6),
    'group': ('var t = (4)\n    _ = t + 1', None, None),
}


def part_operands(env: dict) -> dict:
    """A binary operator's right operand by Mojo's precedence (`Statement.right_of`, `PREC`), two
    pinned float casts' dtypes (`FLOAT_DTYPES`) and a binding's `Int` type only where an integer
    operand is seen (`int_kind`), on statements of `run` (`OPERANDS`): `1 < 2 * h` a candidate
    naming `1.__lt__` (an integer literal compared on the left of an `Int` expression), `h < h +
    1` proved; `Float32(h) * Float64(h)` a candidate naming `Float32(h).__mul__`, `Float64(h) *
    Float64(h)` proved; `var t = ()` then `t + 1` a candidate naming `t.__add__`, `var t = (4)`
    then `t + 1` proved. Then `forms` on statements by hand: the right operand's run by
    precedence (`a + b * c`, `a - b + c`, `a ** b ** c`, `x not in a + b`, `1 < 2 * h`), and an
    operand of brackets alone (`()`, the empty tuple) a value, not a literal: `() * h` and `() +
    ()` unknown, `(2) * h` the `Int`'s reflected method. The mutants: the right operand one
    operand (the old rule, `right_end`): `1 < 2 * h` proved (as `1 < 2`); every cast one dtype:
    `Float32(h) * Float64(h)` proved; a nonempty group of no operand an integer literal (the old
    rule): `var t = ()` then `t + 1` proved."""
    check = env['check']
    check('ints: 1 < 2 * h, Float32(h) * Float64(h), var t = () then t + 1: a candidate naming '
          'the form; h < h + 1, Float64(h) * Float64(h), var t = (4) then t + 1: proved',
          typed_rows(OPERANDS), H.want(OPERANDS))
    kinds = {n: 'int' for n in ('a', 'b', 'c', 'h')}
    got = [[(lab, v) for _, _, lab, v in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'value'), lambda t: True)] for s in
        ('_ = a + b * c', '_ = a - b + c', '_ = a ** b ** c', '_ = x not in a + b',
         '_ = 1 < 2 * h')]
    p, u = sweep_implicit.PINNED, sweep_implicit.UNKNOWN
    check('ints: forms\' right operands by precedence: a + (b * c), (a - b) + c, a ** (b ** c), '
          'x not in (a + b), 1 < (2 * h)', got,
          [[('a.__add__', p), ('b.__mul__', p)], [('a.__sub__', p), ('(a - b).__add__', p)],
           [('a.__pow__', u), ('b.__pow__', u)], [('(a + b).__contains__', u), ('a.__add__', p)],
           [('1.__lt__', u), ('h.__rmul__', p)]])
    got = [[(lab, v) for _, _, lab, v in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'value'), lambda t: True)] for s in ('_ = () * h', '_ = () + ()', '_ = (2) * h')]
    check('ints: forms\' operand of brackets alone (the empty tuple) a value: () * h and () + () '
          'unknown; (2) * h the Int\'s reflected method', got,
          [[('().__mul__', u)], [('().__add__', u)], [('h.__rmul__', p)]])
    regress = {n: OPERANDS[n] for n in ('product', 'dtypes', 'tuple')}
    right, dtypes, kind = sweep_implicit.Statement.right_of, sweep_implicit.FLOAT_DTYPES, \
        sweep_scope.int_kind
    got = []
    try:
        sweep_implicit.Statement.right_of = lambda self, r, p, end: self.right_end(r)
        got.append(typed_rows(regress)[0])
        sweep_implicit.Statement.right_of = right
        sweep_implicit.FLOAT_DTYPES = dict.fromkeys(sweep_scope.FLOATS, 'float')
        got.append(typed_rows(regress)[1])
        sweep_implicit.FLOAT_DTYPES = dtypes
        sweep_scope.int_kind = lambda ts, kind_of, call_of=None: kind(ts, kind_of, call_of) \
            if any(t.text not in ('(', ')') for t in ts) else 'lit' if ts else None
        got.append(typed_rows(regress)[2])
    finally:
        sweep_implicit.Statement.right_of, sweep_implicit.FLOAT_DTYPES = right, dtypes
        sweep_scope.int_kind = kind
    check('ints: the mutants: the right operand one operand, every cast one dtype, a group of no '
          'operand a literal: each row proved', got, [C.SURE] * 3)
    return {}
