"""The self-test's checks of how a call completes (sweep_complete.py: `completion`, the one rule
the call graph's sure spans, `halts` and the witness reader's chain and condition read): a call
that returns, one that never returns, a pinned call (the span goes on under the condition that it
returns, recorded as the row's condition) and a call of unknown completion (the edges after it are
may-edges); and the order a statement's calls run in, its arguments' before its call (`items`).
Parts as safe_sweep_test.py's docstring says."""
import pathlib
import tempfile

import sweep_complete
import sweep_graph
import sweep_implicit
import sweep_scope
import sweep_test_bind as B
import sweep_test_edges as E
import sweep_test_witness as T
import sweep_witness as W

# main's lines (t.mojo, after `E.HD`'s two lines and a case's definitions): the context, a buffer,
# a case's statement, the launch of k at grid 1
MAIN = '\ndef main() raises:\n    var ctx = DeviceContext()\n' + E.BUF + '    {}\n' + E.GO
SURE = ['k@a.mojo:1<-', '-', E.OK]


def may(why: str) -> list[str]:
    """A source candidate's row whose first may-edge is `why`."""
    return ['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1', why=[why])]


def condition_of(tree: dict[str, str], launch: list | None = None) -> tuple[str, list]:
    """`witness_row`'s witness of a.mojo's `k` for the test t.mojo of `tree` (written to a
    temporary directory, its `reaches` and `own` cells as the order step writes them) and the
    row's condition (`cond`); with `launch` (a list), its enqueue calls in it (`launch`)."""
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        for p, t in tree.items():
            (o / p).parent.mkdir(parents=True, exist_ok=True)
            (o / p).write_text(t)
        g = sweep_graph.Graph(o, None)
        cell = ','.join(sweep_graph.reached(g, 't.mojo', {('a.mojo', 'k')}, {('a.mojo', 'k'): {1}}))
        own = ','.join(e for e in g.own_launches('t.mojo') if e.split(':', 1)[0] == 'k') or '-'
        cond: list = []
        w, _ = W.witness_row(o, None, 'max/kernels/src',
                             {'source': 't.mojo', 'function': 'k', 'path': 'a.mojo', 'line': '1'},
                             {p: W.sha(t) for p, t in tree.items()},
                             W.wrappers(cell, 'k', 'a.mojo', '1'), cell or '-', own, None, cond,
                             launch)
        return w, cond


def part_complete(env: dict) -> dict:
    """The four completions (`sweep_complete.completion`), for the row of a.mojo's `k` launched
    by t.mojo's `main` at grid 1 after a case's statement: `_ = f()`, `f`'s body `return stop()`
    and `stop`'s a `raise` (never returns: the `return` is not reached): a source candidate
    naming `f`; `fail(0)`, `fail` raising under `if n > 0` (the reader decides no branch of a
    callee, the caller's arguments not read into it: of unknown completion): a candidate naming
    `fail`; the controls, a resolved function with no `raise` (returns): 1, and vector_addition's
    chain (the pinned `DeviceContext()`, `ctx.enqueue_create_buffer`, `buf.enqueue_fill`, each a
    pinned call): 1; a method of a value of no pinned type (`s.go()`, `s` an `Int`, a call the
    graph does not resolve): a candidate naming it. The row's condition
    (`witness_row`'s `cond`, `condition_text`): the pinned calls on the chain before the enqueue
    call, by name and line (the enqueue call itself not among them), the condition of the test
    reaching that call with its arguments; a chain of no pinned call before it: the empty
    condition said so; the enqueue call's claim (`launch`, `launch_text`): the call by name and
    line and the line of the overload it resolves to that declares it raises (the kernel in its
    brackets: device_context.mojo :2703, `raises` :2726, documented :2772; a handle
    `compile_function` gives: :2544, :2557, :2592), the request alone, its submission and
    completion not observed; an enqueue, a call of unknown completion and the same enqueue
    after it: the first alone claimed, under the pinned calls before it (each site and the
    condition's last edge read by `Graph.must_at`, as `Graph.must` reads them); the summary's
    count of each (`summary`)."""
    check = env['check']
    stop = ('\ndef stop() raises -> Int:\n    raise Error("no")\n'
            '\ndef f() raises -> Int:\n    return stop()\n')
    failn = '\ndef fail(n: Int) raises:\n    if n > 0:\n        raise Error("no")\n'
    fill = '\ndef fine(n: Int):\n    pass\n'
    cases = {'return stop()': E.HD + stop + MAIN.format('_ = f()'),
             'fail(0)': E.HD + failn + MAIN.format('fail(0)'),
             'no raise': E.HD + fill + MAIN.format('fine(1)'),
             'vector_addition': E.HD + MAIN.format('buf.enqueue_fill(0)'),
             'no pinned type': E.HD + MAIN.format('var s: Int = 1\n    s.go()')}
    check('complete: return stop() never returns: a candidate; fail(0): a candidate, of unknown '
          'completion; the controls: a function with no raise, vector_addition\'s pinned calls: '
          '1 each; a method of a value of no pinned type: a candidate',
          list(E.pinned_entries(cases).values()),
          [may('after a call of f, which never returns at t.mojo:14'),
           may('a call of unknown completion (fail) at t.mojo:11'), SURE, SURE,
           may('a call of unknown completion (s.go) at t.mojo:8')])
    # the row's condition: vector_addition's chain names its three pinned calls (main's lines 5
    # to 7), not the launch (line 8); the empty condition: a launch of the test's own `main`
    # whose context is a parameter (no pinned call before it), read by `condition` directly
    launch: list = []
    w, cond = condition_of({'a.mojo': E.K, 't.mojo': cases['vector_addition']}, launch)
    handle: list = []
    hw, _ = condition_of({'a.mojo': E.K, 't.mojo': E.HD + MAIN.format(
        'var h = ctx.compile_function[k]()').replace(
            'enqueue_function[k](buf', 'enqueue_function(h, buf')}, handle)
    g = sweep_graph.Graph(pathlib.Path('/nonexistent'), files={
        'a.mojo': E.K, 't.mojo': E.HD + '\ndef go(ctx: DeviceContext) raises:\n' + E.GO +
        '\ndef main() raises:\n    go(ctx)\n'})
    empty = sweep_complete.condition(g, 't.mojo', lambda x: x == ('a.mojo', 'k'))
    check('complete: the row\'s condition: vector_addition\'s three pinned calls, by line, not the '
          'enqueue call; a chain of no pinned call: the empty condition, said so',
          [w, sweep_complete.condition_text(cond), empty, sweep_complete.condition_text(empty)],
          [E.OK, 'the test reaches this enqueue call with these arguments if these pinned calls '
           'return normally: DeviceContext at t.mojo:5, ctx.enqueue_create_buffer at t.mojo:6, '
           'buf.enqueue_fill at t.mojo:7', [], 'the test reaches this enqueue call with these '
           'arguments on a chain that passes no pinned call (an empty condition)'])
    dc = 'max/mojo/max/_driver/max_license/device_context_dispatch/device_context.mojo'
    check('complete: the enqueue call\'s claim: vector_addition\'s, of the kernel in its brackets '
          '(the overload of :2703, which raises, :2726, :2772); a handle compile_function gives '
          '(:2544, :2557, :2592); the request alone, its submission not observed',
          [launch, sweep_complete.launch_text(launch), hw, handle,
           sweep_complete.launch_text(handle), sweep_complete.launch_text([])],
          [[('ctx.enqueue_function', 't.mojo', 8, '[')],
           f'ctx.enqueue_function at t.mojo:8, the overload at {dc}:2703 at modular 483e1348 '
           '(declared raises at :2726, its raising documented at :2772): '
           'the test makes this enqueue request at this grid and block; the witness observes neither '
           'the kernel\'s submission nor its completion, and the call can raise after submitting '
           'it', E.OK,
           [('ctx.enqueue_function', 't.mojo', 8, '(')],
           f'ctx.enqueue_function at t.mojo:8, the overload at {dc}:2544 at modular 483e1348 '
           '(declared raises at :2557, its raising documented at :2592): '
           'the test makes this enqueue request at this grid and block; the witness observes neither '
           'the kernel\'s submission nor its completion, and the call can raise after submitting '
           'it', ''])
    # an enqueue, a call of unknown completion (`fail(0)`), the same enqueue after it: the second
    # is no must-edge (`Graph.must_at`), so neither its claim nor the first's return is read
    twice: list = []
    _, tc = condition_of({'a.mojo': E.K, 't.mojo': E.HD + failn + MAIN.format(
        E.GO.strip() + '\n    fail(0)')}, twice)
    check('complete: an enqueue, a call of unknown completion, the same enqueue after it: the '
          'first alone is claimed, under the pinned calls before it',
          [twice, tc], [[('ctx.enqueue_function', 't.mojo', 11, '[')],
                        [('DeviceContext', 't.mojo', 9),
                         ('ctx.enqueue_create_buffer', 't.mojo', 10)]])
    cols = W.PROOF_COLS

    def line(o: str, why: str) -> str:
        return '\t'.join({'outcome': o, 'reason': why}.get(c, '-') for c in cols)
    lines = ['\t'.join(cols), line('proved', sweep_complete.condition_text(cond) + '; ' +
                                    sweep_complete.launch_text(launch)),
             line('proved', 'x; ' + sweep_complete.condition_text([]))]
    check('complete: the summary counts the proved rows under pinned calls and of an empty '
          'condition, and those that name their enqueue request',
          W.summary(lines, 2, 'r'),
          'witness: 2 rows of the mode at revision r: proved 2; conditions: 1 proved rows reach '
          'their enqueue call under pinned calls, 1 with an empty condition; 1 name their enqueue '
          'request, its submission not observed')
    return {}


def line_in(text: str, s: str) -> int:
    """The line (from 1) of the first `s` in `text`."""
    return text[:text.index(s)].count('\n') + 1


def part_order(env: dict) -> dict:
    """A statement's calls run in evaluation order (`sweep_complete.items`, `before`,
    `Graph.ends`): its arguments' calls, then its call. In main, `publish(die())`, `die` always
    raising (never returns) and `publish` launching k at grid 1: `publish` never runs, a source
    candidate naming `die`; so is `stuck(die())`, `stuck` raising after its launch (read in source
    order, `stuck` would run first and its launch be sure); `publish(maybe(1))`, `maybe` raising
    under an `if` (of unknown completion): a candidate naming `maybe`; `f(g(), h())`, `g` never
    returning, `h` and `f` each launching k: neither runs, a candidate naming `g` (each chain's
    first may-edge); the controls: `publish(ok())`, `ok` with no `raise`: 1;
    `pair(publish(1), maybe(1))`: `publish` runs before `maybe`, so its launch is sure: 1 (a cut at
    the statement, not at the call, refuses it). A `raise` statement's calls are items too:
    `raise rpub(die())` (`rpub` launching k, then returning an `Error`): `rpub` never runs, a
    candidate naming `die`; `raise rpub(maybe(1))`: a candidate naming `maybe`; the control,
    `raise rpub(ok())`: 1 (the statement leaves main after `rpub` returns). A call in a suite a
    decided `comptime if` does not compile is no item: the gpu-intro shape's row (its dropped
    `print`) has the condition of its compiled suite's two pinned calls only."""
    check = env['check']
    launch = '    var ctx = DeviceContext()\n' + E.BUF + E.GO
    defs = ('\ndef die() raises -> Int:\n    raise Error("no")\n'
            '\ndef maybe(n: Int) raises -> Int:\n    if n > 0:\n        raise Error("no")\n'
            '    return n\n\ndef ok() -> Int:\n    return 1\n'
            '\ndef pair(a: Int, b: Int):\n    pass\n'
            '\ndef publish(n: Int) raises -> Int:\n' + launch + '    return n\n'
            '\ndef h() raises -> Int:\n' + launch + '    return 1\n'
            '\ndef f(a: Int, b: Int) raises:\n' + launch +
            '\ndef stuck(n: Int) raises:\n' + launch + '    raise Error("no")\n'
            '\ndef rpub(n: Int) raises -> Error:\n' + launch + '    return Error("p")\n')
    stmts = ['publish(die())', 'publish(maybe(1))', 'publish(ok())', 'f(die(), h())',
             'pair(publish(1), maybe(1))', 'stuck(die())', 'raise rpub(die())',
             'raise rpub(maybe(1))', 'raise rpub(ok())']
    cases = {s: E.HD + defs + '\ndef main() raises:\n    ' + s + '\n' for s in stmts}
    at = {s: line_in(cases[s], '    ' + s) for s in stmts}
    check('order: publish(die()), f(die(), h()), stuck(die()) and raise rpub(die()): no credit, a '
          'candidate naming die; publish(maybe(1)) and raise rpub(maybe(1)): a candidate naming '
          'maybe; the controls: publish(ok()), pair(publish(1), maybe(1)) and raise rpub(ok()): 1',
          list(E.pinned_entries(cases).values()),
          [may(f'after a call of die, which never returns at t.mojo:{at[stmts[0]]}'),
           may(f'a call of unknown completion (maybe) at t.mojo:{at[stmts[1]]}'), SURE,
           may(f'after a call of die, which never returns at t.mojo:{at[stmts[3]]}'), SURE,
           may(f'after a call of die, which never returns at t.mojo:{at[stmts[5]]}'),
           may(f'after a call of die, which never returns at t.mojo:{at[stmts[6]]}'),
           may(f'a call of unknown completion (maybe) at t.mojo:{at[stmts[7]]}'), SURE])
    pins = dict(sweep_graph.PINNED_CALLS)
    sweep_graph.PINNED_CALLS.update({'has_accelerator': (pins['has_accelerator'][0],
                                                         W.sha(E.INFO))})
    try:
        w, cond = condition_of({'a.mojo': E.K, **E.STD, 't.mojo': E.HD + 'from std.sys import '
                                'has_accelerator\n' + E.INTRO.format('', '')})
    finally:
        sweep_graph.PINNED_CALLS.update(pins)
    check('order: the gpu-intro shape\'s condition: its compiled suite\'s pinned calls, not the '
          'dropped suite\'s print',
          [w, sweep_complete.condition_text(cond)],
          [E.OK, 'the test reaches this enqueue call with these arguments if these pinned calls '
           'return normally: DeviceContext at t.mojo:9, ctx.enqueue_create_buffer at t.mojo:10'])
    return {}


def part_with(env: dict) -> dict:
    """A `with` statement's suite (`sweep_complete.entered`, `sure_spans`' `entered`, the
    `__enter__` item of `items`): a launch of k at grid 1 in the suite of main's `with
    DeviceContext() as ctx:`, the pinned type's constructor (a pinned call) and its `__enter__`
    (pinned, `ENTER`): 1, the row's condition naming both; the controls, each a source candidate:
    a struct `DeviceContext` of the test's own (its constructor, a call the graph does not
    resolve, of unknown completion), a function `DeviceContext` of its own that returns (its
    value's `__enter__` of unknown completion), another context manager (`ctx.push_context()`,
    no one call: its `__enter__` of unknown completion), the `with` under an `if` (its suite
    under it) and a `return` before the launch (after it)."""
    check = env['check']
    body = '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n    ' + E.GO
    pinned = '\ndef main() raises:\n    with DeviceContext() as ctx:\n' + body
    cases = {
        'pinned': E.HD + pinned,
        'own struct': 'from a import k\n\nstruct DeviceContext:\n    def __init__(out self):\n'
                      '        pass\n' + pinned,
        'own function': 'from a import k\n\ndef DeviceContext() -> Int:\n    return 1\n' + pinned,
        'push_context': E.HD + '\ndef main() raises:\n    var c = DeviceContext()\n'
                        '    with c.push_context() as ctx:\n' + body,
        'under if': E.HD + '\ndef main() raises:\n    comptime n = 1\n    if n > 0:\n'
                    '        with DeviceContext()'
                    ' as ctx:\n    ' + body.replace('\n    ', '\n        ').replace(
                        '        var', '            var', 1),
        'return': E.HD + pinned.replace('as ctx:\n', 'as ctx:\n        return\n')}
    at = {c: line_in(t, 'with ') for c, t in cases.items()}
    go = {c: line_in(t, 'enqueue_function') for c, t in cases.items()}
    check('with: a launch in the suite of `with DeviceContext() as ctx:`: 1; the controls, each a '
          'candidate: a struct and a function DeviceContext of the test\'s own, another context '
          'manager, the with under an if, a return before the launch',
          list(E.pinned_entries(cases).values()),
          [SURE, may(f'a call of unknown completion (DeviceContext) at t.mojo:{at["own struct"]}'),
           may('a call of unknown completion (DeviceContext().__enter__) at '
               f't.mojo:{at["own function"]}'),
           may('a call of unknown completion (the __enter__ of `with c.push_context() as ctx`) '
               f'at t.mojo:{at["push_context"]}'),
           may(f'under `if` at t.mojo:{go["under if"]}'),
           may(f'after `return` at t.mojo:{go["return"]}')])
    w, cond = condition_of({'a.mojo': E.K, 't.mojo': cases['pinned']})
    check('with: the condition names the pinned constructor and its __enter__',
          [w, sweep_complete.condition_text(cond)],
          [E.OK, 'the test reaches this enqueue call with these arguments if these pinned calls '
           'return normally: DeviceContext at t.mojo:5, DeviceContext().__enter__ at t.mojo:5, '
           'ctx.enqueue_create_buffer at t.mojo:6'])
    return {}


def part_implicit(env: dict) -> dict:
    """The implicit calls of a statement (`sweep_implicit.forms`, `items`' kind `implicit`), each
    an item of completion, for the row of a.mojo's `k` launched by t.mojo's `main` at grid 1 after
    a case's statements: a function named `before_enqueue_function` that never returns (a call,
    though its name holds a launching method's: the call scan skips a launch site's word only):
    a candidate naming it; `get`, whose body is `return d[k]` of a `Dict` (`Dict.__getitem__`
    raises on a missing key, dict.mojo :891 at modular 483e1348): a candidate naming `get`, of
    unknown completion; a value's `n + 1` and `if n > 0:` (`n` bound to a float literal),
    `xs[0] = 2`, `for x in xs:` and `not b` (a `List`, a `Bool`: no pinned type), and an `Int`'s
    `n += 1` (`__iadd__`, no method of `INT_METHODS`), each a candidate naming the form
    (`n.__add__`, `n.__gt__`, `xs.__setitem__`, `n.__iadd__`, `xs.__iter__`, `b.__bool__`); a
    subscript by a run-time index of an imported `var` (`table[i]`, m.mojo re-exporting n.mojo's,
    by name and by `from n import *`), of an imported `comptime` name (`tab[i]`) and of a name
    of a module of no file (`from q import tab`), each a candidate naming its `__getitem__`; the
    controls, 1 each: `for i in range(n):` (the pinned `range`), literal operands (`1 + 2 * 3`),
    a `comptime` name's (`N * 2 + N`), a pinned type's operator (`ctx == ctx`, DeviceContext's
    `__eq__`, device_context.mojo :1523), an imported struct's parameter list (`var s: S[1]`), the
    row's condition naming the pinned operator; the forms read as no call: a type's parameter list
    (`List[Int]`), a method's (`S[1].f[N=2](x)`), a transfer (`x^`); the order of a form after
    the call its operand ends with (`f(x) + g()`: `g` first); a setter keyed after its statement's
    end, its value an operand (a pinned buffer's `hb[0] = Float32(x)` and `hb[0] = 1.5` pinned,
    `hb[0] = g(x)` and `hb[0] += 1` not, the update's getter first); a `for` loop's two forms,
    `__iter__` then `__next__`."""
    check = env['check']
    defs = {'launch word': '\ndef before_enqueue_function() raises:\n    raise Error("no")\n',
            'dict': '\ndef get(d: Dict[Int, Int], k: Int) raises -> Int:\n    return d[k]\n'}
    # (each case's statements, the start of the line its first may-edge is named at: a cut of
    # unknown completion at its own, a call that never returns at the launch after it)
    cases = {'launch word': ('before_enqueue_function()', 'ctx.enqueue_function',
                             'after a call of before_enqueue_function, which never returns'),
             'dict': ('var d: Dict[Int, Int] = {}\n    _ = get(d, 1)', '_ = get',
                      'a call of unknown completion (get)'),
             'add': ('var n = 1.5\n    _ = n + 1', '_ = n',
                     'a call of unknown completion (n.__add__)'),
             'if': ('var n = 1.5\n    if n > 0:\n        pass', 'if n',
                    'a call of unknown completion (n.__gt__)'),
             'setitem': ('var xs: List[Int] = [1]\n    xs[0] = 2', 'xs[0]',
                         'a call of unknown completion (xs.__setitem__)'),
             'augmented': ('var n = 1\n    n += 1', 'n +=', 'a call of unknown completion '
                           '(n.__iadd__)'),
             'iter': ('var xs: List[Int] = [1]\n    for x in xs:\n        pass', 'for x',
                      'a call of unknown completion (xs.__iter__)'),
             'not': ('var b = True\n    _ = not b', '_ = not', 'a call of unknown completion '
                     '(b.__bool__)'),
             'range': ('var n = 3\n    for i in range(n):\n        pass', None, None),
             'literal': ('_ = 1 + 2 * 3', None, None),
             'comptime': ('comptime N = 4\n    _ = N * 2 + N', None, None),
             'pinned': ('_ = ctx == ctx', None, None),
             'imported var': ('var i = 0\n    _ = table[i]', '_ = table',
                              'a call of unknown completion (table.__getitem__)'),
             'imported comptime': ('var i = 0\n    _ = tab[i]', '_ = tab',
                                   'a call of unknown completion (tab.__getitem__)'),
             'star re-export': ('var i = 0\n    _ = table[i]', '_ = table',
                                'a call of unknown completion (table.__getitem__)'),
             'unread module': ('var i = 0\n    _ = tab[i]', '_ = tab',
                               'a call of unknown completion (tab.__getitem__)'),
             'imported type': ('var s: S[1]', None, None)}
    defs.update({'imported var': 'from m import table\n',
                 'star re-export': 'from m import table\n',
                 'imported comptime': 'from m import tab\n',
                 'imported type': 'from m import S\n',
                 'unread module': 'from q import tab\n'})
    more = {'imported var': {'m.mojo': 'from n import table\n',
                             'n.mojo': 'var table = List[Int]()\n'},
            'star re-export': {'m.mojo': 'from n import *\n',
                               'n.mojo': 'var table = List[Int]()\n'},
            'imported comptime': {'m.mojo': 'comptime tab = (1, 2)\n'},
            'imported type': {'m.mojo': 'struct S[n: Int]:\n    pass\n'}}
    tree = {c: E.HD + defs.get(c, '') + MAIN.format(s) for c, (s, _, _) in cases.items()}
    check('implicit: a function named before_enqueue_function that never returns, a Dict\'s '
          'd[k] in a callee, a value\'s n + 1, if n > 0, xs[0] = 2, n += 1, for x in xs, not b, '
          'an imported var\'s table[i] (through a re-export, named and by *), an imported '
          'comptime name\'s tab[i], an unread module\'s tab[i]: each a candidate naming it; the '
          'controls, the pinned range, literal operands, a comptime name\'s, a pinned type\'s ==, '
          'an imported type\'s var s: S[1]: 1 each',
          list(E.pinned_entries(tree, more).values()),
          [may(f'{why} at t.mojo:{line_in(tree[c], "    " + at)}') if at else SURE
           for c, (_, at, why) in cases.items()])
    w, cond = condition_of({'a.mojo': E.K, 't.mojo': tree['pinned']})
    check('implicit: the condition names the pinned type\'s operator',
          [w, sweep_complete.condition_text(cond)],
          [E.OK, 'the test reaches this enqueue call with these arguments if these pinned calls '
           'return normally: DeviceContext at t.mojo:5, ctx.enqueue_create_buffer at t.mojo:6, '
           'ctx.__eq__ at t.mojo:7'])
    kinds = {'xs': 'value', 'x': 'value', 'f': 'type', 'g': 'type', 'S': 'type', 'List': 'type',
             'Int': 'type', 'N': 'const'}
    got = [[(lab, v) for _, _, lab, v in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'value'), lambda t: True)] for s in
        ('var xs = List[Int]()', 'S[1].f[N=2](x)', 'g(x^)', 'var y = f(x) + g()',
         'var z = xs[N]')]
    check('implicit: a type\'s or a method\'s parameter list and a transfer are no form; a form '
          'after the call its operand ends with; a value\'s subscript',
          [got, sorted(sweep_implicit.forms('_ = f(x) + g()', 0, 14, lambda t: 'type',
                                            lambda t: True))[0][:2]],
          [[[], [], [], [('f(x).__add__', sweep_implicit.UNKNOWN)],
            [('xs.__getitem__', sweep_implicit.UNKNOWN)]], (14, 13)])
    kinds.update({'hb': 'pinned', 'Float32': 'type'})
    sets = ('xs[0] = f(x)', 'hb[0] = Float32(x)', 'hb[0] = g(x)', 'hb[0] += 1', 'hb[0] = 1.5')
    got = [[(k, lab, v) for k, _, lab, v in sweep_implicit.forms(s, 0, len(s), lambda t: kinds.get(
        t.text, 'value'), lambda t: True)] for s in sets + ('for x in xs:', 'for i in range(3):')]
    u, p, r = sweep_implicit.UNKNOWN, sweep_implicit.PINNED, sweep_implicit.RETURNS
    check('implicit: a setter keyed after its statement\'s end (after the right side\'s calls), '
          'its value an operand: a pinned buffer\'s of a float cast and of a literal pinned, of a '
          'call\'s result and of an update unknown, an update\'s getter first; a for loop\'s '
          '__iter__ then __next__, both '
          'returning over the pinned range',
          got, [[(13, 'xs.__setitem__', u)], [(19, 'hb.__setitem__', p)],
                [(13, 'hb.__setitem__', u)], [(5, 'hb.__getitem__', p), (10, 'hb[0].__iadd__', u),
                 (11, 'hb.__setitem__', u)],
                [(12, 'hb.__setitem__', p)],
                [(11, 'xs.__iter__', u), (11, 'xs.__iter__().__next__', u)],
                [(17, 'range(...).__iter__', r), (17, 'range(...).__iter__().__next__', r)]])
    return {}


def part_runner(env: dict) -> dict:
    """A `test_` function the pinned runner discovers is reached through `main`
    (`sweep_complete.condition`, `runner_path`, `sweep_entries.test_order`): the row of a.mojo's
    `k`, launched at grid 1 by t.mojo's `test_k`, `main` running the suite
    (`TestSuite.discover_tests[__functions_in_module()]().run()`) after the pinned
    `DeviceContext()`: its condition names `test_k`'s pinned calls, `main`'s `DeviceContext` and
    the discovery (`TestSuite.discover_tests`, not the run's return, which follows the test),
    then `test_k`'s selection (the runner's command-line filters skip it not, suite.mojo :651,
    :657), then the tests declared before `test_k`, which the runner runs first (suite.mojo :656
    at modular 483e1348, a raise caught at :663-665 but not a test that never ends): `test_a`,
    whose body never ends, named, `test_z` declared after it not; the controls: `test_k`
    declared first (no earlier test named); two definitions of `test_a` (the order not read):
    every other selected test named, `test_z` among them; the summary's count of the rows
    reached only if earlier tests terminate (`summary`)."""
    check = env['check']
    tk = '\ndef test_k() raises:\n    var ctx = DeviceContext()\n' + E.BUF + E.GO
    ta = '\ndef test_a() raises:\n    while True:\n        pass\n'
    tz = '\ndef test_z() raises:\n    pass\n'
    run = ('\ndef main() raises:\n    var c0 = DeviceContext()\n'
           '    TestSuite.discover_tests[__functions_in_module()]().run()\n')
    head = E.HD + 'from std.testing import TestSuite\n'
    cases = {'earlier': head + ta + tk + tz + run, 'first': head + tk + ta + tz + run,
             'two': head + ta + tk + ta + tz + run}
    was = sweep_scope.PINNED_SUITE['TestSuite']
    sweep_scope.PINNED_SUITE['TestSuite'] = (B.SUITE_AT, W.sha(B.SUITE_SRC))
    try:
        got = [condition_of({'a.mojo': E.K, **B.suite_files(), 't.mojo': t})
               for t in cases.values()]
    finally:
        sweep_scope.PINNED_SUITE['TestSuite'] = was

    def want(t: str, earlier: list[str]) -> str:
        at = {s: line_in(t, s) for s in ('var ctx', 'var buf', 'var c0', 'TestSuite.discover',
                                         'def test_k')}
        return (f'the test reaches this enqueue call with these arguments if these pinned calls '
                f'return normally: DeviceContext at t.mojo:{at["var ctx"]}, '
                f'ctx.enqueue_create_buffer at t.mojo:{at["var buf"]}, DeviceContext at '
                f't.mojo:{at["var c0"]}, TestSuite.discover_tests at '
                f't.mojo:{at["TestSuite.discover"]}; the runner runs these tests, its '
                f'command-line filters (suite.mojo :651, :657 at modular 483e1348) skipping '
                f'none: test_k at t.mojo:{at["def test_k"]}' +
                ('; these earlier tests terminate: ' + ', '.join(earlier) if earlier else ''))
    two = cases['two']
    a2 = two.index('def test_a', two.index('def test_k'))
    check('runner: a discovered test\'s condition: main\'s pinned call and the discovery, the '
          'test\'s selection, then the earlier tests (test_a, never ending, named; test_z after '
          'it not); the controls: test_k first, none named; two definitions of test_a: every '
          'other selected test named',
          [[w, sweep_complete.condition_text(c)] for w, c in got],
          [[E.OK, want(cases['earlier'],
                       [f'test_a at t.mojo:{line_in(cases["earlier"], "def test_a")}'])],
           [E.OK, want(cases['first'], [])],
           [E.OK, want(two, [f'test_a at t.mojo:{line_in(two, "def test_a")}',
                             f'test_a at t.mojo:{two[:a2].count(chr(10)) + 1}',
                             f'test_z at t.mojo:{line_in(two, "def test_z")}'])]])
    cols = W.PROOF_COLS
    why = sweep_complete.condition_text(got[0][1])
    lines = ['\t'.join(cols),
             '\t'.join({'outcome': 'proved', 'reason': why}.get(c, '-') for c in cols)]
    check('runner: the summary counts the rows reached only if earlier tests terminate',
          W.summary(lines, 1, 'r'),
          'witness: 1 rows of the mode at revision r: proved 1; conditions: 1 proved rows reach '
          'their enqueue call under pinned calls, 0 with an empty condition; 0 name their enqueue '
          'request, its submission not observed; 1 reach it only if the tests run before theirs '
          'terminate')
    return {}
