"""The self-test's checks of how the witness step reads a test's statements, scopes and calls
(sweep_scope.py, sweep_graph.py, sweep_witness.py): a callee and its argument list paired in the
logical statements' view (`statement_view`, `Src.called`, `Graph.out`); an import's scope by code
offsets (`Graph.span`, `Graph.held`); a launcher's arguments bound over every call of it in the
row's whole file set (`witness_row`, `witness_in`); the test's own kernel credited only on a
sure edge to its one definition (`Graph.own_launches`, `own_sure`, `chain_files`); the import
closure followed into every module but a pinned file (`import_closure`, `pinned_files`); a
chain credited only on sure edges (`Graph.sure_spans`, `may_only`); a handle's launch read from
the one list of launching forms (`launch_sites`); a `*` import counted against a name only in the
scopes that hold its use (`stars_at`). Parts as safe_sweep_test.py's docstring says."""
import pathlib
import tempfile

import sweep_flow
import sweep_graph
import sweep_proofs as P
import sweep_scope
import sweep_test_bind as B
import sweep_test_witness as T
import sweep_witness as W

K = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
HD = 'from max.gpu.host import DeviceContext\nfrom a import k\n'


def rows(cases: dict[str, tuple[dict, str]], path: str = 'a.mojo') -> dict[str, list]:
    """`B.bound_row` of each case (more files, the test t.mojo's text) beside a.mojo's `k`."""
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        return {n: B.bound_row(pathlib.Path(d) / n.replace(' ', '_'),
                               {'a.mojo': K, **more, 't.mojo': t}, 't.mojo', path=path)
                for n, (more, t) in cases.items()}


def part_views(env: dict) -> dict:
    """A callee and its argument list on two lines, paired as one call in the logical
    statements' view (`statement_view`): `var ignored = ((bump)` then `(n))`, the same across a
    backslash continuation, with a comment between, and `(bump` then `(n))` (bump takes `mut n`),
    each before `grid_dim=n`: unresolved, the callee named (a write of `n` the step does not
    follow); the controls, `(bump)(n)` on one line (unresolved, as before) and `(show` then
    `(n))` (show takes `n` by read): grid 1. The graph pairs them too: `launch \\` then
    `(ctx, 3)` in main is an edge to launch, and so is `(launch` then `(ctx))`; the control, a
    name on a line of its own, not called: no edge."""
    check = env['check']
    eff = {'effects.mojo': 'def bump(mut n: Int):\n    n += 1\n\ndef show(n: Int):\n    pass\n'}
    run = (HD + 'from effects import bump, show\n\ndef main():\n    with '
           'DeviceContext() as ctx:\n        var n = 1\n        {}\n'
           '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '        ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    got = rows({'two lines': (eff, run.format('var ignored = ((bump)\n            (n))')),
                'backslash': (eff, run.format('var ignored = (bump) \\\n            (n)')),
                'comment': (eff, run.format('var ignored = ((bump)  # c\n            (n))')),
                'name': (eff, run.format('var ignored = (bump\n            (n))')),
                'c one line': (eff, run.format('(bump)(n)')),
                'c read': (eff, run.format('var ignored = (show\n            (n))'))})
    expr = ('unresolved: n (written after the binding that reaches its use, at t.mojo:8: an '
            'argument of `(bump)`, a call of an expression the step does not resolve to one '
            'definition (its parameter\'s convention unknown): the step does not follow writes)')
    check('views: ((bump) then (n)), (bump) \\ then (n), a comment between, (bump then (n)) '
          'before grid_dim=n: unresolved, the callee named; the controls (bump)(n) on one line: '
          'unresolved, (show then (n)): 1',
          [got[n][0] for n in ('two lines', 'backslash', 'comment', 'name', 'c one line',
                               'c read')],
          [expr, expr, expr, 'unresolved: n (written after the binding that reaches its use, at '
           't.mojo:8: an argument of bump under its `mut n` parameter: the step does not follow '
           'writes)', expr, 'grid 1 1 1; block 4 1 1; buf 4 8'])
    lt = ('def launch(ctx: DeviceContext, n: Int = 1) raises:\n    pass\n\n'
          'def main() raises:\n    with DeviceContext() as ctx:\n        {}\n')
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        edges = []
        for i, call in enumerate(('launch \\\n            (ctx, 3)',
                                  'var x = (launch\n            (ctx))', 'launch\n        (ctx)')):
            (o / f't{i}.mojo').write_text(HD +
                                          lt.format(call))
            g = sweep_graph.Graph(o, None)
            edges.append(sorted(n for _, n in g.out((f't{i}.mojo', 'main'))[0]))
    check('views: launch \\ then (ctx, 3), and (launch then (ctx)), in main: an edge to launch; '
          'the control, a bare name on a line of its own: none',
          edges, [['launch'], ['launch'], []])
    return {}


def part_scopes(env: dict) -> dict:
    """An import's scope by code offsets: `def run(...): from a import k; ...;
    ctx.enqueue_function[k](..., grid_dim=3, ...)` on one line, beside the test's own `k` and
    main's launch of `a.k` at grid 1, launches `a.k` (the import's scope is the one-line body):
    two launches of it, unresolved; the controls, the same body on lines of their own
    (unresolved, as before) and the one-line body without the import (its launch the test's own
    `k`: grid 1)."""
    check = env['check']
    head = ('from max.gpu.host import DeviceContext\nimport a\n\n'
            'def k(x: UnsafePointer[Float32]):\n    pass\n\n')
    buf = 'var buf = ctx.enqueue_create_buffer[DType.float32](8)'
    lk = 'ctx.enqueue_function[k](buf, grid_dim=3, block_dim=4)'
    main = ('\ndef main() raises:\n    with DeviceContext() as ctx:\n        ' + buf +
            '\n        ctx.enqueue_function[a.k](buf, grid_dim=1, block_dim=4)\n        run(ctx)\n')
    sig = 'def run(ctx: DeviceContext) raises:'
    got = rows({'one line': ({}, head + f'{sig} from a import k; {buf}; {lk}\n' + main),
                'c lines': ({}, head + f'{sig}\n    from a import k\n    {buf}\n    {lk}\n' + main),
                'c own': ({}, head + f'{sig} {buf}; {lk}\n' + main)})
    two = 'unresolved: 2 different launches of k in t.mojo (the launches at lines {}, {})'
    check('scopes: a one-line def\'s `from a import k` then its launch of k at grid 3, main\'s '
          'of a.k at grid 1: unresolved; the controls, the body on lines (unresolved) and the '
          'one-line body without the import (the test\'s own k): 1',
          [got[n][0] for n in ('one line', 'c lines', 'c own')],
          [two.format(7, 12), two.format(10, 15), 'grid 1 1 1; block 4 1 1; buf 4 8'])
    return {}


def part_callers(env: dict) -> dict:
    """A launcher's parameter bound over every call of it in the row's file set, complete before
    any launch is evaluated (`witness_row`): `launch_k(ctx, 1)` in main and `launch_k(ctx, 3)` in
    a callback file the test reaches only through an unresolved call (`var f = cb; f(ctx)`: the
    import closure), or in a re-export file the resolver opens to bind `launch_k`: two
    witnesses, unresolved, never grid 1; the control, the launcher called once from main: grid
    1."""
    check = env['check']
    dc = 'from max.gpu.host import DeviceContext\n'
    lnch = (dc + 'from a import k\n\ndef launch_k(ctx: DeviceContext, n: Int) raises:\n'
            '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
            '    ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    three = (dc + 'from l import launch_k\n\ndef {}(ctx: DeviceContext) raises:\n'
             '    launch_k(ctx, 3)\n')
    main = ('\ndef main() raises:\n    with DeviceContext() as ctx:\n        launch_k(ctx, 1)\n'
            '{}')
    cb = main.format('        var f = cb\n        f(ctx)\n')
    trees = {'callback': ({'cbs.mojo': three.format('cb')},
                          dc + 'from l import launch_k\nfrom cbs import cb\n' + cb),
             'reexport': ({'r.mojo': three.format('go')}, dc + 'from r import launch_k\n' +
                          main.format('')),
             'once': ({}, dc + 'from l import launch_k\n' + main.format(''))}
    W.use_pinned(T.fixture_table())
    got = []
    with tempfile.TemporaryDirectory() as d:
        for n, (more, t) in trees.items():
            tree = {'a.mojo': K, 'l.mojo': lnch, **more, 't.mojo': t}
            for p, x in tree.items():
                (pathlib.Path(d) / n / p).parent.mkdir(parents=True, exist_ok=True)
                (pathlib.Path(d) / n / p).write_text(x)
            got.append(W.witness_row(pathlib.Path(d) / n, None, 'max/kernels/src',
                                     {'source': 't.mojo', 'function': 'k', 'path': 'a.mojo',
                                      'line': '1'}, {p: W.sha(x) for p, x in tree.items()},
                                     ['l.mojo'])[0])
    two = ('unresolved: no enqueue_function of k in t.mojo; 2 different launches of k in l.mojo '
           'and its calls (the launch at line 6)')
    check('callers: launch_k(ctx, 1) in main, launch_k(ctx, 3) in a callback file reached by an '
          'unresolved call, or in the re-export file of launch_k: unresolved; the control, one '
          'call from main: 1', got, [two, two, 'grid 1 1 1; block 4 1 1; buf 4 8'])
    return {}


def part_own(env: dict) -> dict:
    """The test's own kernel credited only through a sure edge to the one definition the row
    names (order.tsv's `own` cell: `Graph.own_launches`, `own_sure`, `chain_files`): two
    same-arity overloads of `run`, the unselected one (`n: Float32`) launching the test's own k
    and the other not, main calling `run(ctx, 1)` and compiling k apart: unresolved (a may-edge,
    no chain from the entry), never grid 1; the control, one `run` launching k: grid 1, its
    cell `k:3:<offset>`. The cell's forms: a bare name, a may-edge `?`, two definitions `-:-`
    and another line give no file; the line on a sure edge, the test; a cell whose offset holds
    no `def k`: unresolved, order again."""
    check = env['check']
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n\n'
    lk = ('    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')
    main = ('\ndef main() raises:\n    var ctx = DeviceContext()\n    run(ctx, 1)\n'
            '    var c = ctx.compile_function[k]()\n')
    dc = 'from max.gpu.host import DeviceContext\n\n'
    two = (dc + k + 'def run(ctx: DeviceContext, n: Int) raises:\n    pass\n\n'
           'def run(ctx: DeviceContext, n: Float32) raises:\n' + lk + main)
    one = dc + k + 'def run(ctx: DeviceContext, n: Int) raises:\n' + lk + main
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        got = [B.entry_row(pathlib.Path(d) / n, {'t.mojo': t}, 'k', 't.mojo', '3')[2:]
               for n, t in (('two', two), ('one', one))]
        o = pathlib.Path(d) / 'moved'
        (o / 't.mojo').parent.mkdir(parents=True)
        (o / 't.mojo').write_text(one)
        moved = W.witness_row(o, None, 'max/kernels/src', {
            'source': 't.mojo', 'function': 'k', 'path': 't.mojo', 'line': '3'},
            {'t.mojo': W.sha(one)}, [], '-', 'k:3:1')[0]
    at = one.index('def k(')
    check('own: two same-arity overloads of run, the unselected one launching the test\'s own k, '
          'main compiling k apart: unresolved; the control, one run launching k: 1; a cell whose '
          'offset holds no def k: order again',
          [*got, moved],
          [[f'k:3:{at}?', T.candidate('k', 't.mojo', '3',
                                      why=['a call two or more overloads bind at t.mojo:15'])],
           [f'k:3:{at}', 'grid 1 1 1; block 4 1 1; buf 4 8'],
           'unresolved: order.tsv\'s `own` cell puts the definition of k at t.mojo:3 at the offset '
           '1, where the test has no `def` of it: order again'])
    check('own: chain_files of the cell forms k, k:3:40?, k:-:-, k:5:80, k:3:40',
          [sweep_graph.chain_files('-', c, 't.mojo', 'k', 't.mojo', '3')
           for c in ('k', 'k:3:40?', 'k:-:-', 'k:5:80', 'k:3:40')],
          [set(), set(), set(), set(), {'t.mojo'}])
    return {}


def part_boundary(env: dict) -> dict:
    """The import closure stops only at a file of the pin list (`import_closure`,
    `sweep_scope.pinned_files`, path and digest): main launches a.k at grid 1 and calls a
    callback it reaches through a value (`var f = cb; f(ctx)`, unresolved), imported from an
    unpinned module under max/mojo whose helper launches a.k at grid 3: the helper is read, two
    launches, unresolved, never grid 1; the controls, the helper pinned by its path and digest (a
    pin added for the check): read, its launches not (grid 1); and, the helper pinned, a module
    of no file in the closure: unresolved, named (the credit grid 1 would have, taken away)."""
    check = env['check']
    dc = 'from max.gpu.host import DeviceContext\n'
    buf = '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
    help_ = (dc + 'from a import k\n\ndef cb(ctx: DeviceContext) raises:\n' + buf +
             '    ctx.enqueue_function[k](buf, grid_dim=3, block_dim=4)\n')
    main = (dc + 'from a import k\nfrom max.util import cb\n{}\ndef main() raises:\n'
            '    with DeviceContext() as ctx:\n    ' + buf +
            '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
            '        var f = cb\n        f(ctx)\n')
    hp = sweep_graph.MAX_ROOT + '/max/util/helper.mojo'
    tree = {'max/kernels/src/a.mojo': K, sweep_graph.MAX_ROOT + '/max/util/__init__.mojo':
            'from .helper import cb\n', hp: help_}
    W.use_pinned(T.fixture_table())
    got = []
    with tempfile.TemporaryDirectory() as d:
        for n, t in (('unpinned', main.format('')), ('pinned', main.format('')),
                     ('gap', main.format('from max.nothing import x\n'))):
            tr, o = {**tree, 't.mojo': t}, pathlib.Path(d) / n
            for p, x in tr.items():
                (o / p).parent.mkdir(parents=True, exist_ok=True)
                (o / p).write_text(x)
            if n in ('pinned', 'gap'):
                sweep_scope.PINNED_STD['check'] = (hp, W.sha(help_))
            try:
                got.append(W.witness_row(o, None, 'max/kernels/src', {
                    'source': 't.mojo', 'function': 'k', 'path': 'max/kernels/src/a.mojo',
                    'line': '1'}, {p: W.sha(x) for p, x in tr.items()})[0])
            finally:
                sweep_scope.PINNED_STD.pop('check', None)
    check('boundary: a callback from an unpinned max/mojo module whose helper launches k at grid '
          '3, main at grid 1: unresolved; the controls, the helper pinned: 1, and beside a '
          'module of no file: unresolved, named', got,
          ['unresolved: the launch of k in t.mojo gives `grid 1 1 1; block 4 1 1; buf 4 8` and '
           f'the one in {hp} gives `grid 3 1 1; block 4 1 1; buf 4 8`: the step credits one '
           'launch only when every file read that launches it agrees',
           'grid 1 1 1; block 4 1 1; buf 4 8',
           'unresolved: the import closure of t.mojo (read for its launches: a call on a chain '
           'from its entry the graph does not resolve) imports 1 module(s) of no file under the '
           'trees\' roots, max.nothing (imported by t.mojo): the step cannot read what they '
           'import, so the closure is incomplete'])
    return {}


def part_sure(env: dict) -> dict:
    """A chain credits a row only through edges sure to run (`sure_spans`, `Graph.out`,
    `Graph.entry_sets`, `may_only`), for the row of a.mojo's `k` and the test t.mojo whose `main`
    compiles k at its top level: the launcher `launch` (k at grid 3) called only under `if
    False` (and its one-line form), under `for _ in range(0)`, after a `return`, in the one-line
    suite of a `with` (never opened) or under a `try`, in a short-circuit operand, under `while
    False`, after a `raise` (whose statement's call `Error("no")`, a constructor of no pinned
    type, is of unknown completion, the first may-edge named) or in a comparison chain's operand
    after its first comparison (`2 < 1 < launch(ctx, 3)`, `(2 < 1) and (1 < launch(ctx, 3))`,
    `sweep_flow.chained`): a source candidate, never grid 3,
    its refusal naming the first may-edge's kind and line (`may_kind`, `Graph.may_edges`,
    `sweep_witness.candidate`); the
    controls, the call at `main`'s top level, after an `if` and a `with` suite, in the suite
    of `with DeviceContext() as c2:` (a with of one pinned call, `sweep_complete.entered`), and
    before a chain's second comparison (`launch(ctx, 3) < 1 < 2`, `2 < launch(ctx, 3) < 1`: the
    part of the statement that always runs, `chained`'s offset): grid 3. A `test_k`
    calling it, of a file whose `main` runs the pinned runner's discovery
    (`TestSuite.discover_tests[__functions_in_module()]().run()`, the suite pinned for the
    check): grid 3; the same discovery then `suite.skip[test_k]()` and `suite^.run()`, never
    run, `run(skip_all=True)`, run under an `if`, or a `TestSuite` of another digest: a source
    candidate, naming test_k, a `test_` function the runner may not run. The mutant: no chain
    read (`chained` None): the chain's launch grid 3. Then `chained` on statements by hand: two
    comparisons in one run of operands (`!=` twice, `in` twice, `is not` then `is`, `>=` then
    `>`), each at its second comparison's offset, and none (a group compared, a call's
    arguments, a shift, an arrow, a string's text, a comprehension's `in`, two statements of one
    line)."""
    check = env['check']
    launch = ('\ndef launch(ctx: DeviceContext, n: Int) raises:\n'
              '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
              '    ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    main = ('\ndef main() raises:\n    var ctx = DeviceContext()\n'
            '    var f = ctx.compile_function[k]()\n')
    go = '    launch(ctx, 3)\n'
    bodies = {'if False': '    if False:\n    ' + go,
              'one-line if': '    if False: launch(ctx, 3)\n',
              'range 0': '    for _ in range(0):\n    ' + go, 'after return': '    return\n' + go,
              'with': '    with DeviceContext() as c2: launch(c2, 3)\n',
              'try': '    try:\n    ' + go + '    except:\n        pass\n',
              'and': '    var c = False and launch(ctx, 3)\n',
              'while': '    while False:\n    ' + go, 'after raise': '    raise Error("no")\n' + go,
              'chain': '    var ok = 2 < 1 < launch(ctx, 3)\n',
              'top': go,
              'after if': '    if False:\n        pass\n' + go,
              'after with': '    with DeviceContext() as c2:\n        pass\n' + go,
              'in with': '    with DeviceContext() as c2:\n        launch(c2, 3)\n',
              'chain first': '    var ok = launch(ctx, 3) < 1 < 2\n',
              'chain middle': '    var ok = 2 < launch(ctx, 3) < 1\n'}
    disc = 'TestSuite.discover_tests[__functions_in_module()]()'
    suites = {'suite': f'    {disc}.run()\n',
              'skip': f'    var suite = {disc}\n    suite.skip[test_k]()\n    suite^.run()\n',
              'no run': f'    var suite = {disc}\n',
              'skip_all': f'    {disc}.run(skip_all=True)\n',
              'under if': f'    if True:\n        {disc}.run()\n',
              'unpinned': f'    {disc}.run()\n'}
    tk = '\ndef test_k() raises:\n    var ctx = DeviceContext()\n' + go
    ts = 'from std.testing import TestSuite\n'
    pins = B.suite_files()
    was = sweep_scope.PINNED_SUITE['TestSuite']
    sweep_scope.PINNED_SUITE['TestSuite'] = (B.SUITE_AT, W.sha(B.SUITE_SRC))
    W.use_pinned(T.fixture_table())
    try:
        with tempfile.TemporaryDirectory() as d:
            got = {n: B.entry_row(pathlib.Path(d) / n.replace(' ', '_'),
                                  {'a.mojo': K, 't.mojo': HD + launch + main + b})[1:]
                   for n, b in bodies.items()}
            for n, b in suites.items():
                more = {**pins, B.SUITE_AT: B.SUITE_SRC + '\n'} if n == 'unpinned' else pins
                got[n] = B.entry_row(pathlib.Path(d) / n.replace(' ', '_'), {
                    'a.mojo': K, **more, 't.mojo': HD + ts + launch + tk +
                    '\ndef main() raises:\n' + b})
    finally:
        sweep_scope.PINNED_SUITE['TestSuite'] = was
    def may(*why: str) -> list[str]:
        return ['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1', why=list(why))]
    ok = 'grid 3 1 1; block 4 1 1; buf 4 8'
    kinds = ['under `if` at t.mojo:12', 'under `if` at t.mojo:11', 'under `for` at t.mojo:12',
             'after `return` at t.mojo:12', 'under `with` at t.mojo:11',
             'under `try` at t.mojo:12',
             'in a short-circuit operand or a conditional expression at t.mojo:11',
             'under `while` at t.mojo:12', 'a call of unknown completion (Error) at t.mojo:11',
             'in a short-circuit operand or a conditional expression at t.mojo:11']
    check('sure: the launcher called only under if False (two forms), for _ in range(0), after a '
          'return, in a with\'s one-line suite or under a try, in a short-circuit operand, under a '
          'while, after a raise (its statement\'s call Error first, of unknown completion), in '
          'a comparison chain after its first comparison: a '
          'source candidate, each naming its first may-edge\'s kind and line; '
          'the controls, at main\'s top level, after an if and a with suite, in the suite of '
          'a with of the pinned DeviceContext(), before a chain\'s second comparison: grid 3',
          [got[n] for n in bodies],
          [may(w) for w in kinds] + [['k@a.mojo:1<-', '-', ok]] * 6)
    check('sure: a test_ function the pinned runner\'s discovery runs: grid 3; the discovery then '
          'skip[test_k], never run, run(skip_all=True), run under an if, a TestSuite of another '
          'digest: a source candidate',
          [got[n] for n in suites],
          [[['main', 'test_k'], 'k@a.mojo:1<-', '-', ok]] +
          [[['main', 'test_k'], *may('test_k, a `test_` function the runner may not run at '
                                     't.mojo:9')]] * 5)
    was = sweep_flow.chained
    sweep_flow.chained = lambda s: None
    W.use_pinned(T.fixture_table())
    try:
        with tempfile.TemporaryDirectory() as d:
            got = B.entry_row(pathlib.Path(d) / 'chain', {
                'a.mojo': K, 't.mojo': HD + launch + main + bodies['chain']})[1:]
    finally:
        sweep_flow.chained = was
    check('sure: the mutant: no comparison chain read: the chain\'s launch grid 3', got,
          ['k@a.mojo:1<-', '-', ok])
    check('sure: chained on statements by hand: two comparisons in one run, at the second\'s '
          'offset; none in a group compared, a call\'s arguments, a shift, an arrow, a string, a '
          'comprehension, two statements',
          [sweep_flow.chained(s) for s in (
              'x = a != b != c', 'y = a in b in c', 'y = a is not b is c', 'x = a >= b >> c > d',
              'x = (a < b) < c', 'f(a < b, c < d)', 'x = a << b < c', 'x <<= 1 < 2',
              'def f() -> Bool: return a < b', 's = "a < b < c"', 'x = [i < j for i in r]',
              'x = a < b; y = c < d')], [11, 11, 15, 16] + [None] * 8)
    return {}


def part_handle(env: dict) -> dict:
    """A launch of a compiled handle in the graph (`launch_sites`, the pinned DeviceContext's
    launching forms of the one list, `LAUNCHING`): a test whose only launch of a.mojo's `k` is
    `var f = ctx.compile_function[k, k]()` then `ctx.enqueue_function(f, ...)`, and one of the
    handle compiled in the call: order.tsv's `reaches` cell names the chain, the witness is read
    (grid 2), and the replay of its proved row keeps it (`moved`); the controls, a handle bound to
    no `compile_function` (no chain: unresolved, and the replay refuses) and the bracket form."""
    check = env['check']
    main = (HD + '\ndef main() raises:\n    var ctx = DeviceContext()\n'
            '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n')
    forms = {'handle': main + '    var f = ctx.compile_function[k, k]()\n'
                              '    ctx.enqueue_function(f, buf, grid_dim=2, block_dim=4)\n',
             'inline': main + '    ctx.enqueue_function(ctx.compile_function[k, k](), buf, '
                              'grid_dim=2, block_dim=4)\n',
             'unbound': main + '    var f = make(ctx)\n'
                               '    ctx.enqueue_function(f, buf, grid_dim=2, block_dim=4)\n',
             'bracket': main + '    ctx.enqueue_function[k](buf, grid_dim=2, block_dim=4)\n'}
    W.use_pinned(T.fixture_table())
    o = env['o'] / 'handle'
    (o / 'theorems').mkdir(parents=True)
    dth = W.hashlib.sha256(b'theorem').hexdigest()
    (o / 'theorems' / f'{dth}.lean').write_bytes(b'theorem')
    kept = {('s1', 'k1'): {'source': 't.mojo', 'function': 'k', 'path': 'a.mojo', 'line': '1'}}
    got, rep = {}, []
    was = P.closure, P.oleans, P.checker
    P.closure, P.oleans, P.checker = ((lambda r, t: 'c'), (lambda r, t, run=None: 'o'),
                                      (lambda r, run: 'k'))
    try:
        for n, t in forms.items():
            got[n] = B.entry_row(o / n, {'a.mojo': K, 't.mojo': t})[1:]
            reads = {'t.mojo': W.sha(t), 'a.mojo': W.sha(K)}
            r = dict(zip(W.PROOF_COLS, [
                'a.ll', 's1', 'k1', 'r1', 'R', 't.mojo;k;a.mojo;1',
                ','.join(f'{p}={d}' for p, d in reads.items()), '-', '', W.sha('w'), 'c', 'o',
                'proved', '', dth, '1', '1', '1', 'k']))
            r['selected'] = W.selected_cell({'t.mojo': 'k@a.mojo:1<-'}, kept[('s1', 'k1')],
                                            reads)
            rep.append(W.moved(o, o, r, reads, {('s1', 'k1'): 'w'}, kept, 'R',
                               {'t.mojo': got[n][0]}, None, None, {'t.mojo': got[n][1]}))
    finally:
        P.closure, P.oleans, P.checker = was
    ok = 'grid 2 1 1; block 4 1 1; buf 4 8'
    gone = ('order.tsv\'s `reaches` and `own` cells of t.mojo now put no launch of the row\'s '
            'definition on a chain from the test\'s entry')
    check('handle: a compiled handle launched (bound, then in the call): the chain, the witness, '
          'the replay kept; the controls, a handle of no compile_function (no chain, refused) and '
          'the bracket form',
          [got[n] + [rep[i]] for i, n in enumerate(forms)],
          [['k@a.mojo:1<-', '-', ok, None]] * 2 +
          [['-', '-', 'unresolved: no chain of calls from the entry of t.mojo (main) reaches a '
            'launch of k at a.mojo:1 (order.tsv\'s `reaches` and `own` cells): no launch read '
            'is its witness', gone], ['k@a.mojo:1<-', '-', ok, None]])
    # a launching method's name read as every scan reads an invocation (`invocation` on the
    # logical view): a value `saved = ctx.enqueue_function[k]` launches nothing, nor does it
    # with a `(...)` on the next statement's line (read before as its argument list: a launch at
    # grid 2); a handle bound again after its `compile_function` launches no kernel read (its
    # last binding, `last_binding`); the control, the brackets and the arguments across lines
    # inside them
    none = ['-', '-', 'unresolved: no chain of calls from the entry of t.mojo (main) reaches a '
            'launch of k at a.mojo:1 (order.tsv\'s `reaches` and `own` cells): no launch read '
            'is its witness']
    inv = {'value': main + '    saved = ctx.enqueue_function[k]\n',
           'next line': main + '    saved = ctx.enqueue_function[k]\n'
                               '    (buf, grid_dim=2, block_dim=4)\n',
           'bound again': main + '    var f = ctx.compile_function[k, k]()\n    f = make(ctx)\n'
                                 '    ctx.enqueue_function(f, buf, grid_dim=2, block_dim=4)\n',
           'across lines': main + '    ctx.enqueue_function[\n        k\n    ](\n'
                                  '        buf, grid_dim=2, block_dim=4)\n'}
    got = [B.entry_row(o / ('inv-' + n.replace(' ', '-')), {'a.mojo': K, 't.mojo': t})[1:]
           for n, t in inv.items()]
    try:
        sweep_scope.launches(sweep_scope.Src(inv['next line'], 't.mojo'), 'k')
        said = None
    except sweep_scope.Unresolved as e:
        said = str(e)
    check('handle: a launch only where its method is invoked in its statement, a handle by its '
          'last binding (the call graph and the witness reader); the controls',
          got + [said], [none] * 3 + [['k@a.mojo:1<-', '-', ok]] + [
              'the use of enqueue_function at t.mojo:7 is no launch the step reads (its kernel '
              'bracket or its argument list does not close, or no argument list follows it in '
              'its statement)'])
    return {}


def part_star(env: dict) -> dict:
    """A `*` import counts against a name only in the scopes that hold its use (`shadowed`,
    `file_binds`, `stars_at`): a sibling function's `from lin.m import *`, lin.m defining a `Dim`,
    leaves the use of the imported `Dim` in main the pinned one; the same import in main's own
    body, or at the top level, may bind it there (the file's line named); the control, the
    sibling's import of a module of no `Dim`: none. One set of enclosing scopes for both readers
    (`Graph.walls`): a type's `from b import k` and `from c import *` bind nothing at main (the
    named import's `k` and the `*` import's `go` read as no binding there, as `stars_at` reads
    the `*` import), and bind both in the type's method; the control, a top-level import: bound
    at both."""
    check, kl = env['check'], B.KL

    def why(t: str, m: str = 'struct Dim:\n    pass\n') -> str | None:
        s = sweep_scope.Src(t, kl + 't.mojo')
        s.peers = [s]
        s.graph = sweep_graph.Graph(pathlib.Path('/nonexistent'),
                                    files={kl + 't.mojo': t, kl + 'm.mojo': m})
        return sweep_scope.shadowed(sweep_scope.Env(s, t.index('Dim(4)'), {}), 'Dim', True)
    hd, use = 'from max.gpu.host import Dim\n', '    var d = Dim(4)\n'
    sib = hd + '\ndef other():\n    from lin.m import *\n    pass\n\ndef main():\n' + use
    check('stars_at: a sibling function\'s `*` import binds nothing at main\'s Dim; main\'s own '
          'and the top level\'s may; the control, a sibling\'s of a module of no Dim',
          [why(sib), why(hd + '\ndef main():\n    from lin.m import *\n' + use),
           why(hd + 'from lin.m import *\n\ndef main():\n' + use),
           why(sib, 'def other():\n    pass\n')],
          [None, f'{kl}t.mojo:4 has a `*` import, which may bind Dim',
           f'{kl}t.mojo:2 has a `*` import, which may bind Dim', None])
    t = ('from d import top\n\nstruct S:\n    from b import k\n    from c import *\n\n'
         '    def f(self):\n        k()\n        go()\n        top()\n\ndef main():\n    k()\n'
         '    go()\n    top()\n')
    s = sweep_scope.Src(t, 't.mojo')
    s.graph = g = sweep_graph.Graph(pathlib.Path('/nonexistent'), files={
        't.mojo': t, 'b.mojo': 'def k():\n    pass\n', 'c.mojo': 'def go():\n    pass\n',
        'd.mojo': 'def top():\n    pass\n'})
    got = []
    for at in (t.index('        k()') + 8, t.rindex('    k()') + 4):
        got.append(([g.member('t.mojo', n, at=at) for n in ('k', 'go', 'top')],
                    [x.group().strip() for x in sweep_scope.stars_at(s, at)]))
    fn = [('fn', ('b.mojo', 'k')), ('fn', ('c.mojo', 'go')), ('fn', ('d.mojo', 'top'))]
    check('walls: a type\'s named and `*` imports bind nothing at main, by both readers, and '
          'bind in its method; the control, a top-level import bound at both', got,
          [(fn, ['from c import *']), ([('other', None), ('other', None), fn[2]], [])])
    return {}
