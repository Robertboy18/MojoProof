"""The self-test's checks of the words a refusal names its cause with: a source candidate's
may-edges past the ones it names, counted by kind (sweep_witness.py's `candidate`, `more_kinds`);
the pin check's, the file an import reaches and the name it does not define (sweep_scope.py's
`pin_check`). Parts as safe_sweep_test.py's docstring says."""
import pathlib
import tempfile

import sweep_test_bind as B
import sweep_test_complete as C
import sweep_test_edges as E
import sweep_test_witness as T
import sweep_witness as W


def part_more(env: dict) -> dict:
    """A source candidate with more first may-edges than its refusal names (`MAY_NAMED`, 4): the
    test's `main` calls the launcher of a.mojo's `k` under four `if`s, a `for` and a `while` (of a
    `comptime` `n`: each condition's comparison returns, `sweep_implicit`), the four `if`s named by
    site, then `and 2 more: 1 under `for`, 1 under `while``; `more_kinds`
    alone: a kind's names dropped (a call of unknown completion, after a call that never
    returns), the most frequent first, a tie by its words. Every first site, each occurrence read
    apart (`Graph.must_at`): `main` calling the launcher under an `if` and at its top level, the
    launcher launching k under an `if` only: both `if`s named (the call under main's `if` too,
    though main's other call reaches the launcher by must-edges); the controls, the top-level
    call alone (the launcher's `if`), and two calls each under an `if` (both, the launcher's own
    `if` on no chain of must-edges)."""
    check = env['check']
    launch = '\ndef launch(ctx: DeviceContext) raises:\n' + E.BUF + E.GO
    under = ['if n > 0', 'if n > 1', 'if n > 2', 'if n > 3', 'for _ in range(n)', 'while n > 5']
    main = '\ndef main() raises:\n    var ctx = DeviceContext()\n    comptime n = 1\n' + ''.join(
        f'    {u}:\n        launch(ctx)\n' for u in under)
    text = E.HD + launch + main
    at = [C.line_in(text, f'    {u}:') + 1 for u in under]
    got = list(E.pinned_entries({'six': text}).values())
    named = [f'under `if` at t.mojo:{a}' for a in at[:4]]
    named[-1] += '; and 2 more: 1 under `for`, 1 under `while`'
    check('more: six first may-edges, four named by site, the other two counted by kind',
          got, [['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1', why=named)]])
    check('more: the kinds of the edges not named, their names dropped, the most first',
          W.more_kinds([('a call of unknown completion (f)', 't.mojo', 3),
                        ('after a call of g, which never returns', 't.mojo', 4),
                        ('a call of unknown completion (h, h2)', 't.mojo', 5),
                        ('under `if`', 't.mojo', 6)]),
          '2 a call of unknown completion, 1 after a call that never returns, 1 under `if`')
    launch = ('\ndef launch(ctx: DeviceContext) raises:\n' + E.BUF + '    comptime m = 1\n'
              '    if m > 0:\n    ' + E.GO)
    mains = ['    if n > 0:\n        launch(ctx)\n    launch(ctx)\n', '    launch(ctx)\n',
             '    if n > 0:\n        launch(ctx)\n    if n > 1:\n        launch(ctx)\n']
    texts = {str(i): E.HD + launch + '\ndef main() raises:\n    var ctx = DeviceContext()\n'
             '    comptime n = 1\n' + m for i, m in enumerate(mains)}
    got = [list(E.pinned_entries({n: t}).values()) for n, t in texts.items()]
    own = C.line_in(texts['0'], '    if m > 0:') + 1
    ifs = [[C.line_in(t, f'    if n > {x}:') + 1 for x in (0, 1) if f'if n > {x}:' in t]
           for t in texts.values()]
    sites = [[own, ifs[0][0]], [own], ifs[2]]
    check('more: every first may-edge site, a may call of a callee other chains reach by '
          'must-edges named; the controls, the top-level call alone, two calls under ifs', got,
          [[['k@a.mojo:1?<-', '-', T.candidate('k', 'a.mojo', '1',
                                                why=[f'under `if` at t.mojo:{a}' for a in w])]]
           for w in sites])
    return {}


def part_reached(env: dict) -> dict:
    """The pin check's refusal of a receiver whose `DeviceContext` import reaches a file of the
    test's tree that defines none (`pin_check`, `Graph.origin`'s `other`): a local
    max/gpu/host.mojo defining only `Dim`, and a local max/gpu/host/__init__.mojo re-exporting a
    local `Dim` only: the launch refused, the message naming the import's module, the file it
    reaches and the name that file does not define."""
    check = env['check']
    main = ('from max.gpu.host import DeviceContext\nfrom a import k\n\ndef main() raises:\n'
            '    with DeviceContext() as ctx:\n' + E.BUF.replace('    ', '        ', 1) +
            '        ctx.enqueue_function[k](buf, grid_dim=2, block_dim=4)\n')
    trees = {'max/gpu/host.mojo': {'max/gpu/host.mojo': 'struct Dim:\n    pass\n'},
             'max/gpu/host/__init__.mojo': {'max/gpu/host/__init__.mojo': 'from .dim import Dim\n',
                                            'max/gpu/host/dim.mojo': 'struct Dim:\n    pass\n'}}
    W.use_pinned(T.fixture_table())
    with tempfile.TemporaryDirectory() as d:
        got = [B.bound_row(pathlib.Path(d) / str(i), {'a.mojo': E.K, **more, 't.mojo': main},
                           't.mojo')[0] for i, more in enumerate(trees.values())]
    # the pinned file (its digest, the table's the parts before read, not compared)
    pin = 'max/mojo/max/_driver/max_license/device_context_dispatch/device_context.mojo'
    want = [f'unresolved: the launch of k at t.mojo:7 is a call of ctx.enqueue_function whose '
            f'receiver is not the pinned DeviceContext (the import in t.mojo binds DeviceContext, '
            f'which neither the file it reaches nor an import in that file defines (from '
            f'max.gpu.host, the file {f}), not the pinned {pin} at' for f in trees]
    check('reached: a DeviceContext import reaching a local file that defines none: refused, the '
          'module, the file and the name named', [g[:g.rindex(' ')] for g in got], want)
    return {}
