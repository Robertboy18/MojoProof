"""The self-test's checks of what makes an edge of the witness step's call graph and a call its
reader binds (sweep_graph.py, sweep_scope.py, sweep_witness.py): an edge is an invocation, the
callee's argument list after its optional `[...]` in the logical statements' view, by the one
rule every scan follows (`invocation`: `Graph.out`, `call_args`, `Src.called`, `Src.sites`,
`Src.calls`), and a name with none after it is an escaped value, a may-edge in the graph and a
use the reader refuses. Parts as safe_sweep_test.py's docstring says."""
import pathlib
import tempfile

import sweep_graph
import sweep_scope
import sweep_test_bind as B
import sweep_test_witness as T
import sweep_witness as W

K = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
HD = 'from max.gpu.host import DeviceContext\nfrom a import k\n'
BUF = '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
OK = 'grid 1 1 1; block 4 1 1; buf 4 8'


def entries(cases: dict[str, str], more: dict[str, str] | None = None) -> dict[str, list]:
    """`B.entry_row` of each case (the test t.mojo's text, beside a.mojo's `k` and the files
    `more`): the `reaches` and `own` cells and the witness or the reason."""
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        return {n: B.entry_row(pathlib.Path(d) / n.replace(' ', '_'),
                               {'a.mojo': K, **(more or {}), 't.mojo': t})[1:]
                for n, t in cases.items()}


def part_invoked(env: dict) -> dict:
    """An edge is an invocation (`invocation`, `Graph.out`): `comptime saved = launch_fixed[1]`
    in main, `launch_fixed` launching k at a constant grid 1 (so the reader asks for no
    caller), is an escaped value, a may-edge: a source candidate, never grid 1; the same then a
    call through it, `saved(ctx)` (a local the graph does not resolve): a source candidate; the
    control, `launch_fixed[1](ctx)`: a sure edge, grid 1. The rule's forms: `f[1](x)`, `f (x)`
    and `f[1] (x)` are invocations, `f[1]`, `f` then `(x)` on the next statement and `f[1` (not
    closed) are not; `Src.calls` reads only the call of the next statement's form that is one."""
    check = env['check']
    fixed = ('\ndef launch_fixed[n: Int](ctx: DeviceContext) raises:\n' + BUF +
             '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
             '\ndef main() raises:\n    var ctx = DeviceContext()\n')
    got = entries({'alias': HD + fixed + '    comptime saved = launch_fixed[1]\n',
                   'then call': HD + fixed + '    comptime saved = launch_fixed[1]\n'
                                             '    saved(ctx)\n',
                   'call': HD + fixed + '    launch_fixed[1](ctx)\n'})
    may = ['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1', why=[
        'a function named with no call of it (an escaped value) at t.mojo:10'])]
    check('invoked: comptime saved = launch_fixed[1] in main, and the same then saved(ctx): a '
          'source candidate; the control, launch_fixed[1](ctx): 1',
          [got[n] for n in ('alias', 'then call', 'call')],
          [may, may, ['k@a.mojo:1<-', '-', OK]])
    forms = ['f[1](x)', 'f (x)', 'f[1] (x)', 'f[1]', 'f\n(x)', 'f[1\n']
    check('invoked: the rule on f[1](x), f (x), f[1] (x), f[1], f then (x) on the next line, '
          'f[1 unclosed',
          [sweep_graph.invocation(sweep_graph.logical(t), 1) for t in forms],
          [(1, 4, 7), (None, 2, 5), (1, 5, 8), (1, None, 4), (None, None, 1), (1, None, -1)])
    s = sweep_scope.Src('def g():\n    comptime cb = f\n    (1).h()\n    f(2)\n', 't.mojo')
    check('invoked: Src.calls of f beside comptime cb = f then (1).h(): the call f(2) only',
          [(s.t[o:o + 1], ca, a) for o, ca, a in s.calls('f')], [('f', [], ['2'])])
    return {}


def part_sites(env: dict) -> dict:
    """A launcher's calls bound in the logical statements' view (`Src.sites`, `invocation`):
    `launcher(1)` in main, then `comptime cb = launcher` and an independent `(1).method()` on
    the next statement (and `cb(3)` after, which launches at grid 3), is unresolved, the escaped
    value named, never `launcher(1)` twice (grid 1); the same with a comment line between; the
    controls, a call continued inside brackets over two lines, `launcher(` then `1)` and
    `(launcher` then `(1))`: grid 1."""
    check = env['check']
    launcher = ('\ndef launcher(n: Int) raises:\n    var ctx = DeviceContext()\n' + BUF +
                '    ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n'
                '\ndef main() raises:\n    launcher(1)\n')
    got = entries({'next': HD + launcher + '    comptime cb = launcher\n    (1).method()\n'
                                           '    cb(3)\n',
                   'comment': HD + launcher + '    comptime cb = launcher\n    # a comment\n'
                                              '    (1).method()\n    cb(3)\n',
                   'brackets': HD + launcher + '    launcher(\n        1)\n',
                   'parens': HD + launcher + '    var x = (launcher\n        (1))\n'})
    why = ('unresolved: n (a parameter of launcher in t.mojo: the argument of the call that '
           'reaches the launch; at t.mojo:11: launcher used as a value (a call through it the '
           'step does not follow))')
    check('sites: comptime cb = launcher then (1).method() on the next statement, and with a '
          'comment line between: unresolved, the value named; the controls, a call over two '
          'lines in brackets (two forms): 1',
          [got[n] for n in ('next', 'comment', 'brackets', 'parens')],
          [['k@a.mojo:1<-', '-', why]] * 2 + [['k@a.mojo:1<-', '-', OK]] * 2)
    return {}


def part_submodule(env: dict) -> dict:
    """What a `from`-imported name reaches, by the one rule the resolver and the import closure
    read (`Graph.from_files`, `member`, `import_closure`): `from pkg import extra`, a submodule
    (pkg/extra.mojo, or pkg/extra/__init__.mojo), its `extra.run` launching k at grid 3 passed
    as a value (`var f = extra.run; f(ctx)`, a call the graph does not resolve, so the closure
    is read), main launching k at grid 1: the submodule is read, two launches disagree,
    unresolved, never grid 1; the controls, `from pkg import go` of a function of
    pkg/__init__.mojo called (grid 1) and passed as a value at grid 3 (unresolved, as before).
    The resolver's half: main calling `extra.run(ctx, 2)` (run launching k at grid `n`): the
    `reaches` cell's chain through the submodule's run (module and package), as through
    pkg/__init__.mojo's `go(ctx, 2)` (grid 2), never no chain. The submodule only where the
    package's file is sure not to bind the name (`Graph.absent`): `from pkg import tools`, its
    pkg/__init__.mojo importing `tools` from a module of no file, declaring a struct `tools` with
    no method, or `*`-importing a module of no file: not the submodule pkg/tools.mojo (outside,
    the struct, other), `tools.run` not its run; the controls, pkg/__init__.mojo binding no
    `tools`, or `*`-importing a module of a file that binds none: the submodule; `*`-importing a
    file that `*`-imports a module of no file (a bridge, `Graph.stars_read`): not the submodule
    (other)."""
    check = env['check']
    dc = 'from max.gpu.host import DeviceContext\n'
    run = (dc + 'from a import k\n\ndef {}(ctx: DeviceContext) raises:\n' + BUF +
           '    ctx.enqueue_function[k](buf, grid_dim={}, block_dim=4)\n')
    main = (dc + 'from a import k\nfrom pkg import {}\n\ndef main() raises:\n'
            '    var ctx = DeviceContext()\n' + BUF +
            '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n{}')
    cb = '    var f = {}\n    f(ctx)\n'
    lib = 'max/kernels/src/a.mojo'
    trees = {'module': {'pkg/__init__.mojo': '', 'pkg/extra.mojo': run.format('run', 3),
                        't.mojo': main.format('extra', cb.format('extra.run'))},
             'package': {'pkg/__init__.mojo': '', 'pkg/extra/__init__.mojo': run.format('run', 3),
                         't.mojo': main.format('extra', cb.format('extra.run'))},
             'init': {'pkg/__init__.mojo': run.format('go', 1),
                      't.mojo': main.format('go', '    go(ctx)\n')},
             'init value': {'pkg/__init__.mojo': run.format('go', 3),
                            't.mojo': main.format('go', cb.format('go'))}}
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        got = [B.entry_row(pathlib.Path(d) / n.replace(' ', '_'), {lib: K, **t}, path=lib)[3]
               for n, t in trees.items()]

    def two(p: str) -> str:
        return (f'unresolved: the launch of k in t.mojo gives `{OK}` and the one in {p} gives '
                '`grid 3 1 1; block 4 1 1; buf 4 8`: the step credits one launch only when every '
                'file read that launches it agrees')
    check('submodule: from pkg import extra, extra.run (grid 3) passed as a value, main at grid '
          '1, extra a module or a package: unresolved; the controls, from pkg import go of '
          'pkg/__init__.mojo called: 1, and passed as a value at grid 3: unresolved',
          got, [two('pkg/extra.mojo'), two('pkg/extra/__init__.mojo'), OK,
                two('pkg/__init__.mojo')])
    run = (dc + 'from a import k\n\ndef {}(ctx: DeviceContext, n: Int) raises:\n' + BUF +
           '    ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    main = (dc + 'from pkg import {}\n\ndef main() raises:\n    var ctx = DeviceContext()\n'
            '    {}(ctx, 2)\n')
    trees = {'module': {'pkg/__init__.mojo': '', 'pkg/extra.mojo': run.format('run'),
                        't.mojo': main.format('extra', 'extra.run')},
             'package': {'pkg/__init__.mojo': '', 'pkg/extra/__init__.mojo': run.format('run'),
                         't.mojo': main.format('extra', 'extra.run')},
             'init': {'pkg/__init__.mojo': run.format('go'), 't.mojo': main.format('go', 'go')}}
    with tempfile.TemporaryDirectory() as d:
        got = [B.entry_row(pathlib.Path(d) / n, {lib: K, **t}, path=lib)[1]
               for n, t in trees.items()]
    check('submodule: main calling extra.run(ctx, 2), extra a module or a package, and the '
          'control go(ctx, 2) of pkg/__init__.mojo: the chain through each one\'s launcher',
          got, [f'k@{lib}:1<pkg/extra.mojo:run:4', f'k@{lib}:1<pkg/extra/__init__.mojo:run:4',
                f'k@{lib}:1<pkg/__init__.mojo:go:4'])
    inits = ('from dep import tools\n', 'struct tools:\n    pass\n', 'from dep import *\n',
             'comptime x = 1\n', 'from .other import *\n', 'from .bridge import *\n')
    got = []
    for i in inits:
        g = sweep_graph.Graph(pathlib.Path('/nonexistent'), files={
            'd/t.mojo': 'from pkg import tools\n\ndef main():\n    tools.run()\n',
            'd/pkg/__init__.mojo': i, 'd/pkg/tools.mojo': 'def run():\n    pass\n',
            'd/pkg/other.mojo': 'def go():\n    pass\n',
            'd/pkg/bridge.mojo': 'from dep import *\n'})
        got.append((g.member('d/t.mojo', 'tools'), g.origin('d/t.mojo', 'tools'),
                    g.resolve('d/t.mojo', 'main', 'tools.run')))
    init, sub = ('d/pkg/__init__.mojo', 'tools'), ('module', 'd/pkg/tools.mojo')
    check('submodule: from pkg import tools, pkg/__init__.mojo importing tools from a module of '
          'no file, declaring a struct tools with no method, *-importing a module of no file: '
          'not the submodule; the controls, binding none, *-importing a file binding none: the '
          'submodule; *-importing a file *-importing a module of no file: not the submodule', got,
          [(('outside', None), init, ('outside', None)), (('struct', init), init, ('method', None)),
           (('other', None), 'other', ('method', None)),
           (sub, 'module', ('fn', ('d/pkg/tools.mojo', 'run'))),
           (sub, 'module', ('fn', ('d/pkg/tools.mojo', 'run'))),
           (('other', None), 'other', ('method', None))])
    return {}


# a fixture's pinned functions (`sweep_flow.PINNED_CALLS` set to these files' digests for the
# checks that read them): the standard library's `abort` and `has_accelerator`, each re-exported
# by its package as the pinned library's are
INFO = 'def has_accelerator() -> Bool:\n    return True\n'
OS = 'def abort() -> Never:\n    pass\n'
STD = {'Mojo/stdlib/std/sys/__init__.mojo': 'from .info import has_accelerator\n',
       'Mojo/stdlib/std/sys/info.mojo': INFO,
       'Mojo/stdlib/std/os/__init__.mojo': 'from .os import abort\n',
       'Mojo/stdlib/std/os/os.mojo': OS}
GO = '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
# main launching k at grid 1 in the `else` suite of `comptime if not has_accelerator()` (the
# gpu-intro example's shape), `{0}` before it and `{1}` each line's indent more
INTRO = ('\ndef main() raises:\n{0}{1}    comptime if not has_accelerator():\n'
         '{1}        print("none")\n{1}    else:\n{1}        var ctx = DeviceContext()\n'
         '{1}        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
         '{1}        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')


def pinned_entries(cases: dict[str, str], more: dict[str, dict[str, str]] | None = None
                   ) -> dict[str, list]:
    """`entries` of each case beside the fixture's standard library (`STD`, and a case's own
    files of `more`), its `abort` and `has_accelerator` pinned at their digests for the run."""
    pins = dict(sweep_graph.PINNED_CALLS)
    sweep_graph.PINNED_CALLS.update(
        {'abort': (pins['abort'][0], W.sha(OS)),
         'has_accelerator': (pins['has_accelerator'][0], W.sha(INFO))})
    try:
        return {n: entries({n: t}, {**STD, **(more or {}).get(n, {})})[n]
                for n, t in cases.items()}
    finally:
        sweep_graph.PINNED_CALLS.update(pins)


def part_noreturn(env: dict) -> dict:
    """A call that never returns ends its caller's sure span (`halts`, `Graph.noreturn`,
    `Graph.cut`, `Graph.must`): main calling `fail()`, whose body always raises, then launching
    k at grid 1: a source candidate; `fail(1)` raising only under an `if`: a candidate (a call
    of unknown completion, `sweep_complete.completion`: the reader decides no branch of the
    callee); the pinned `abort()` called by `fail()`: a candidate, and the same `abort` at
    another digest (its body `pass`, so it returns): 1; a `while True` with no `break`: a
    candidate, with one: a candidate too (a body with a `while` is not shown to return); a
    `raise` in both branches of an `if`/`else`: a candidate; `f()` calling itself only: a
    candidate (the greatest fixed point); `fail()` then the gpu-intro shape: a candidate;
    `fail(1)` with a `return` under an `if`, in a `while True` or in a `for`, then a `raise`: a
    candidate each (a path returns, so the body does not halt, but it may raise: of unknown
    completion); with its `return` only in a nested `def`, or after a `break`: a candidate (it
    never returns). Each refusal names its first may-edge and its kind (`after a call of fail,
    which never returns`, `a call of unknown completion (fail)`, `Graph.may_edges`); two rows of
    one test refused so give the same refusals and reads with the witness step's shared graph as
    without, and the step's summary counts them apart as source candidates (`summary`)."""
    check = env['check']
    main = '\ndef main() raises:\n    var ctx = DeviceContext()\n' + BUF + '    {}\n' + GO
    fail = '\ndef fail() raises:\n    {}\n'
    loop = '\ndef spin():\n    while True:\n        {}\n'
    sure = ['k@a.mojo:1<-', '-', OK]

    def may(why: str) -> list[str]:
        return ['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1', why=[why])]
    got = pinned_entries({
        'raises': HD + fail.format('raise Error("no")') + main.format('fail()'),
        'raises under if': HD + '\ndef fail(n: Int) raises:\n    if n > 0:\n'
                                '        raise Error("no")\n' + main.format('fail(1)'),
        'abort': HD + 'from std.os import abort\n' + fail.format('abort()') + main.format('fail()'),
        'abort unpinned': HD + 'from std.os import abort\n' + fail.format('abort()') +
                          main.format('fail()'),
        'forever': HD + loop.format('pass') + main.format('spin()'),
        'forever break': HD + loop.format('break') + main.format('spin()'),
        'both': HD + '\ndef fail(n: Int) raises:\n    if n > 0:\n        raise Error("a")\n'
                     '    else:\n        raise Error("b")\n' + main.format('fail(1)'),
        'recursion': HD + '\ndef f():\n    f()\n' + main.format('f()'),
        'intro after fail': HD + 'from std.sys import has_accelerator\n' +
                            fail.format('raise Error("no")') + INTRO.format('    fail()\n', '')},
        {'abort unpinned': {'Mojo/stdlib/std/os/os.mojo': OS + '# another digest\n'}})
    check('noreturn: fail() always raising, then the launch: a source candidate; fail(1) raising '
          'under an if: a candidate, of unknown completion; the pinned abort(): a candidate, at '
          'another digest: 1; while True without and with a break: a candidate each; a raise in '
          'both branches: a candidate; f() calling itself: a candidate; fail() before the '
          'gpu-intro shape: a candidate',
          list(got.values()),
          [may('after a call of fail, which never returns at t.mojo:11'),
           may('a call of unknown completion (fail) at t.mojo:11'),
           may('after a call of fail, which never returns at t.mojo:12'), sure,
           may('after a call of spin, which never returns at t.mojo:12'),
           may('a call of unknown completion (spin) at t.mojo:11'),
           may('after a call of fail, which never returns at t.mojo:14'),
           may('after a call of f, which never returns at t.mojo:11'),
           may('after a call of fail, which never returns at t.mojo:15')])
    # a `return` below the body's top level, then a `raise`: a path of the body returns, so it
    # does not halt, but it may raise, so the launch after its call is a may-edge (a call of
    # unknown completion); a nested definition's `return` and one after a `break` are on no path
    # of the body (it never returns)
    ret = '\ndef fail(n: Int) raises:\n    {}\n    raise Error("no")\n'
    got = pinned_entries({
        'return under if': HD + ret.format('if n > 0:\n        return') + main.format('fail(1)'),
        'return in while True': HD + ret.format('while True:\n        if n > 0:\n'
                                                '            return') + main.format('fail(1)'),
        'return in for': HD + ret.format('for i in range(n):\n        return') +
                         main.format('fail(1)'),
        'return in a nested def': HD + ret.format('def g():\n        return') +
                                  main.format('fail(1)'),
        'return after a break': HD + ret.format('for i in range(n):\n        break\n'
                                                '        return') + main.format('fail(1)')})
    check('noreturn: a return under an if, in a while True and in a for, then a raise: a '
          'candidate each, of unknown completion; a return only in a nested def, or after a '
          'break: a candidate, after a call that never returns',
          list(got.values()),
          [may('a call of unknown completion (fail) at t.mojo:12'),
           may('a call of unknown completion (fail) at t.mojo:13'),
           may('a call of unknown completion (fail) at t.mojo:12'),
           may('after a call of fail, which never returns at t.mojo:13'),
           may('after a call of fail, which never returns at t.mojo:14')])
    # two rows of one test, k and k2 each launched after fail(): their refusals with the witness
    # step's shared graph (`candidate`'s `graphs`) as without, one graph built, the same reads
    tree = {'a.mojo': K + 'def k2(x: UnsafePointer[Float32]):\n    pass\n',
            't.mojo': HD.replace('import k', 'import k, k2') + fail.format('raise Error("no")') +
            main.format('fail()') + GO.replace('[k]', '[k2]')}
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        for f, x in tree.items():
            (o / f).write_text(x)
        reads, g = {f: W.sha(x) for f, x in tree.items()}, sweep_graph.Graph(o, None)
        rows = [{'source': 't.mojo', 'function': f, 'path': 'a.mojo', 'line': n}
                for f, n in (('k', '1'), ('k2', '3'))]
        cell = ','.join(sweep_graph.reached(g, 't.mojo', {('a.mojo', 'k'), ('a.mojo', 'k2')},
                                            {('a.mojo', 'k'): {1}, ('a.mojo', 'k2'): {3}}))
        graphs: dict = {}
        got = [[W.witness_row(o, None, 'max/kernels/src', r, reads, [], cell, '-', s)
                for r in rows] for s in (None, graphs)]
    check('noreturn: two rows of one test after fail(), with the step\'s shared graph and without: '
          'the same refusals and reads, one graph built',
          [got[0] == got[1], len(graphs), ['fail, which never returns' in w for w, _ in got[1]]],
          [True, 1, [True, True]])
    # the step's last line (`summary`): the source candidates counted apart, of proofs.tsv's
    # lines of the two refusals, one other automation failure and a proved row
    cols = W.PROOF_COLS

    def line(o: str, why: str) -> str:
        return '\t'.join({'outcome': o, 'reason': why}.get(c, '-') for c in cols)
    lines = ['\t'.join(cols)] + [line('automation failure', f'the witness: {w}') for w, _ in got[0]]
    check('noreturn: the step\'s summary of the two refusals, another automation failure and a '
          'proved row: the source candidates counted apart; with none of them: no count',
          [W.summary(lines + [line('automation failure', 'the witness: unresolved: no chain'),
                              line('proved', '-')], 4, 'r'), W.summary(lines[:1], 0, 'r')],
          ['witness: 4 rows of the mode at revision r: automation failure 3 (source candidate 2), '
           'proved 1', 'witness: 0 rows of the mode at revision r: '])
    return {}


def part_target(env: dict) -> dict:
    """A branch of a `comptime if` on the pinned target predicate is sure only with both kinds of
    evidence (`TARGET_IF`, `sure_spans`'s `decided`, `Graph.out`, `Graph.pinned`): the
    gpu-intro shape, main launching k at grid 1 in the `else` suite of `comptime if not
    has_accelerator()` imported from std.sys: 1; the same with `comptime if has_accelerator()`
    and the launch in the `if` suite: 1; the predicate a local `has_accelerator`, or the pinned
    file at another digest: a source candidate; the `comptime if` under an `if` (control not
    on a sure span): a candidate, named under that `if`; an `elif` before the `else`: a
    candidate; in the compiled `else` suite, the launch in a short-circuit operand or after a
    `return`: a candidate, the may-edge named by its kind (`may_kind`'s `decided`,
    `Graph.decides`), not ``under `else` ``. A suite the `comptime if` does not compile is read by
    no scan (`sweep_flow.dropped`): a `return` in the gpu-intro shape's dropped `if` suite
    (`sure_spans`' `LEAVES`): 1; a call of unknown completion there, `fail(1)` (`items`, the cut):
    1; `stop()`, whose body's compiled `else` suite calls the pinned `abort()` and whose dropped
    `if` suite is `pass` (`halts`), then the launch: a candidate, after a call that never
    returns."""
    check = env['check']
    imp = HD + 'from std.sys import has_accelerator\n'
    got = pinned_entries({
        'intro': imp + INTRO.format('', ''),
        'if suite': imp + '\ndef main() raises:\n    comptime if has_accelerator():\n'
                          '        var ctx = DeviceContext()\n' +
                          BUF.replace('    ', '        ', 1) + GO.replace('    ', '        ', 1) +
                          '    else:\n        print("none")\n',
        'local': HD + '\ndef has_accelerator() -> Bool:\n    return True\n' +
                 INTRO.format('', ''),
        'digest': imp + INTRO.format('', ''),
        'under if': imp + INTRO.format('    comptime n = 1\n    if n > 0:\n', '    '),
        'elif': imp + INTRO.format('', '').replace('    else:\n', '    elif True:\n'
                                                   '        pass\n    else:\n'),
        'operand': imp + INTRO.format('', '').replace('        ctx.enqueue_function',
                                                      '        _ = True and ctx.enqueue_function'),
        'return': imp + INTRO.format('', '').replace(
            '        ctx.enqueue_function', '        return\n        ctx.enqueue_function'),
        'dropped return': imp + INTRO.format('', '').replace('print("none")', 'return'),
        'dropped fail': imp + '\ndef fail(n: Int) raises:\n    if n > 0:\n'
                        '        raise Error("no")\n' +
                        INTRO.format('', '').replace('print("none")', 'fail(1)'),
        'dropped halts': imp + 'from std.os import abort\n\ndef stop():\n'
                         '    comptime if not has_accelerator():\n        pass\n    else:\n'
                         '        abort()\n\ndef main() raises:\n    stop()\n'
                         '    var ctx = DeviceContext()\n' + BUF + GO},
        {'digest': {'Mojo/stdlib/std/sys/info.mojo': INFO + '# another digest\n'}})
    sure = ['k@a.mojo:1<-', '-', OK]

    def may(at: int, kind: str = 'under `else`') -> list[str]:
        return ['k@a.mojo:1?<-', '-',
                T.candidate('k', 'a.mojo', '1', why=[f'{kind} at t.mojo:{at}'])]
    # the may-edge of a decided suite's own statement is named by its kind or by the statement
    # outside the `comptime if` (`may_kind`'s `decided`), never `under else`, the compiled suite
    check('target: the gpu-intro shape: 1; comptime if has_accelerator() with the launch in its '
          'if suite: 1; a local has_accelerator, the pinned file at another digest, the comptime '
          'if under an if (named under the if), an elif before the else; in the compiled else '
          'suite, the launch in a short-circuit operand or after a return (named by its kind): a '
          'source candidate; a return or a call of unknown completion in the dropped if suite: '
          '1 each; stop() halting in its compiled else suite: a candidate',
          list(got.values()),
          [sure, sure, may(13), may(11), may(13, 'under `if`'), may(13),
           may(11, 'in a short-circuit operand or a conditional expression'),
           may(12, 'after `return`')] + [sure] * 2 + [
           may(16, 'after a call of stop, which never returns')])
    return {}
