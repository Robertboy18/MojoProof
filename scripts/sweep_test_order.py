"""The self-test's checks of the order step and the call graph (scripts/safe_sweep_test.py's
`self_test` runs them, in its order, with the other modules'): `launch_sites`, `file_defs`,
`bound_names`, `file_launches` and `order`; the graph's reach (`Graph`, `reached`, `def_scopes`,
`reach_entries`, `parse_reached`, `kept_path`); the order's keyed output layout (`publish`,
`migrated`), `linked_out` and `compile_cmd`; and the order step's code revision over the rows'
decisions (`producer`, sweep_order.py)."""
import sweep_graph
from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)


def part_launches(env: dict) -> dict:
    """Checks `launch_sites`, `file_defs`, `bound_names`, `file_launches` and `order` on small texts
    (a part of `self_test`: see safe_sweep_test.py)."""
    check, names = env['check'], env['names']
    # one launch scanner: `launch_sites` gives kernel_universe's launches on its own cases
    sites = []
    for text, found, _ in kernel_universe.LAUNCH_CASES:
        code = kernel_universe.mojo_code(text)
        sites.append([(code.count('\n', 0, o) + 1, n) for o, n in launch_sites(code)] == found)
    check('launch_sites: kernel_universe.LAUNCH_CASES', sites, [True] * len(sites))
    # an invocation only (`invocation` on the logical view): no launch of a value, of a `(` on
    # the next statement's line or of brackets that do not close; a handle by its last binding
    # (`last_binding`: an assignment, a tuple's target, a `with`'s `as`, a `for` target before
    # its `in`, of a `comptime for` and an `@parameter for` too); the controls, a call across
    # lines inside brackets, a keyword argument `h=` and a name after a `for`'s `in` (`for x in
    # h:`, `range(h)`) no binding
    cases = {'saved = ctx.enqueue_function[k]\n': [],
             'saved = ctx.enqueue_function[k]\n(buf, grid_dim=2)\n': [],
             'ctx.enqueue_function[k\n': [],
             'h = ctx.compile_function[k]()\nh = other\nctx.enqueue_function(h, x)\n': [],
             'var h = ctx.compile_function[k]()\na, h = t\nctx.enqueue_function(h, x)\n': [],
             'var h = ctx.compile_function[k]()\nwith g() as h:\n    ctx.enqueue_function(h)\n': [],
             'var h = ctx.compile_function[k]()\nfor h in hs:\n    ctx.enqueue_function(h)\n': [],
             'var h = ctx.compile_function[k]()\nfor i, h in hs:\n    ctx.enqueue_function(h)\n':
                 [],
             'var h = ctx.compile_function[k]()\ncomptime for h in hs:\n'
             '    ctx.enqueue_function(h)\n': [],
             'var h = ctx.compile_function[k]()\n@parameter for h in hs:\n'
             '    ctx.enqueue_function(h)\n': [],
             'f(ctx.enqueue_function\n[k](x))\n': [(1, 'k')],
             'h = o\nvar h: F = ctx.compile_function[k]()\nctx.enqueue_function(h, x)\n':
                 [(3, 'k')],
             'var h = ctx.compile_function[k]()\nf(h=1)\nctx.enqueue_function(h, x)\n': [(3, 'k')],
             'var h = ctx.compile_function[k]()\nfor x in h:\n    ctx.enqueue_function(h)\n':
                 [(3, 'k')],
             'var h = ctx.compile_function[k]()\nfor i in range(h):\n    ctx.enqueue_function(h)\n':
                 [(3, 'k')]}
    check('launch_sites: an invocation only, a handle by its last binding; the controls',
          [[(c.count('\n', 0, o) + 1, n) for o, n in launch_sites(c)] for c in cases],
          list(cases.values()))
    # the mutant: a `for` loop's target anywhere on its line (the name after `in` a binding)
    target = sweep_graph.FOR_TARGET
    try:
        sweep_graph.FOR_TARGET = r'(?m)^[ \t]*for[ \t]+(?:[^\n]*?[^\w.])?(?P<h>{n})\b'
        mutant = [[(c.count('\n', 0, o) + 1, n) for o, n in launch_sites(c)]
                  for c in list(cases)[-2:]]
    finally:
        sweep_graph.FOR_TARGET = target
    check('launch_sites: the mutant reading a for line\'s every name as its target: the handle '
          'after `in` launches no kernel', mutant, [[], []])
    sig = ('def f[T: AnyType, //, n: Int = 4](mut self, x: T, *args: Int, ref [o] y: Int, '
           'owned z: Int) -> Int:\n')
    body = ('    var a, b = g(1), 2\n    comptime C = 3\n    for i, j in zip(p, q):\n'
            '        pass\n    with open(p) as fh:\n        pass\n    fn inner(\n'
            '        w: Int,\n    ):\n        pass\n    if (m := g()):\n        e = 1\n'
            '    h(\n        kw=1,\n    )\n    return T(a)\n')
    bl = kernel_universe.mojo_code(sig + body).split('\n')
    check('file_defs: the def line, the signature\'s last line, the end',
          file_defs(sig + body)[0], ('f', 0, 0, len(bl)))
    # the nested function `inner` (lines 7 to 10) binds `w` on its own lines only
    outer = set('T n x args y z a b C i j fh inner m e'.split())
    check('bound_names: parameters, locals, targets, a nested function and its scope',
          bound_names(bl, 0, 0, len(bl)), [outer] * 7 + [outer | {'w'}] * 4 + [outer] * 7)
    cf = kernel_universe.mojo_code(
        'def g():\n    comptime for q, r in zip(a, b):\n        comptime if q:\n'
        '            pass\n    comptime match q:\n        pass\n    comptime assert q\n'
        '    comptime N = 2\n').split('\n')
    check('bound_names: a comptime for target, comptime if, match and assert bind nothing',
          bound_names(cf, 0, 0, len(cf))[0], {'q', 'r', 'N'})
    own = 'def k():\n    pass\nctx.enqueue_function[k, k]()\n'
    alias = 'comptime kk = mod.gemv_kernel\nctx.enqueue_function[kk, kk]()\n'
    check('file_launches: on a line of no function, read at the file\'s level',
          [file_launches(own), file_launches(alias)],
          [[(2, 'k', 'k')], [(1, 'kk', 'mod.gemv_kernel')]])
    # sm90/matmul.mojo's chain: `kernel` is `matmul_kernel_swapAB.run[...]`, that alias is
    # `matmul_kernel[...]`, and `matmul_kernel` a parametric alias of HopperMatmulSM90Kernel, its
    # parameter list on lines of its own
    para = ('def f(ctx):\n    comptime mk[\n        a: Int,\n        e: E = D[w=1],\n'
            '    ] = mod.Hopper[\n        a,\n    ]\n    comptime swap = mk[2, 1]\n'
            '    comptime kernel = swap.run[\n        3,\n    ]\n'
            '    ctx.enqueue_function[kernel](x)\n    comptime one[n: Int] = mod.k_one[n]\n'
            '    ctx.enqueue_function[one[4]](x)\n    comptime tup[n: Int] = (n, n)\n'
            '    ctx.enqueue_function[tup](x)\n    comptime reg[n: Int = 1] = mod.Hopper[n]\n'
            '    comptime k3 = reg[].run_persistent[\n        1,\n    ]\n'
            '    ctx.enqueue_function[k3](x)\n    comptime k4 = reg[\n        2,\n    ].run[3]\n'
            '    ctx.enqueue_function[k4](x)\n    comptime k5 = reg[2]\n'
            '    ctx.enqueue_function[k5](x)\n')
    check('file_launches: an alias through a parametric alias (comptime name[...] =), as '
          'sm90/matmul.mojo\'s, and through S[...].run; the controls: one on one line, one '
          'bound to no name, one with no method',
          [t for _, _, t in file_launches(para)],
          ['mod.Hopper.run', 'mod.k_one', None, 'mod.Hopper.run_persistent', 'mod.Hopper.run',
           'mod.Hopper'])
    # an alias whose target is one of its own parameters (`comptime K[T: SomeTrait] = T.run`)
    # is not followed: a launch of `K[Impl]` is not the module's own `T.run` (a struct `T` with
    # a method `run`), on one line or over three, and the graph counts it (`formal`); the
    # controls: an alias of the module's `T.run` with a parameter it does not use, and sm90's
    # chain above (a parametric alias whose target is no parameter of it)
    fa = ('struct T:\n    def run(self):\n        pass\n\n'
          'comptime K[T: SomeTrait] = T.run\ncomptime K3[\n    T: SomeTrait,\n] = T.run[1]\n'
          'comptime KT[U: SomeTrait] = T.run\n\n'
          'def f(ctx):\n    ctx.enqueue_function[K[Impl]](x)\n'
          '    ctx.enqueue_function[K3[Impl]](x)\n    ctx.enqueue_function[KT[Impl]](x)\n')
    gf = Graph(pathlib.Path('/nonexistent'), files={'fa.mojo': fa})
    check('file_launches and the graph: an alias whose target is its own parameter not followed',
          ([t for _, _, t in file_launches(fa)], sorted(gf.out(('fa.mojo', 'f'))[1]),
           dict(gf.unfollowed)),
          ([None, None, 'T.run'], [('fa.mojo', 'T.run')], {'formal': 2}))
    # an alias's value read only when it is a whole name (`alias_at`): a conditional, the
    # conditional of a parenthesized name and a parenthesized name (parentheses are not read)
    # bind the alias with an unread value, so a call through it is `alias` (unresolved) and a
    # launch through it is not followed (`unread`), never a definite edge to `a.launch`; the
    # controls: the whole name, its parameter list and a member after one
    sides = ['a.launch if flag else b.launch', '(a.launch) if flag else b.launch', '(a.launch)',
             'a.launch', 'a.launch[1]', 'a.S[1].launch']
    two = 'def launch():\n    pass\n\nstruct S:\n    def launch(self):\n        pass\n'
    got = []
    for side in sides:
        top = f'import a\nimport b\ncomptime flag = True\ncomptime choose = {side}\n\n'
        ga = Graph(pathlib.Path('/nonexistent'), files={
            'a.mojo': two, 'b.mojo': two, 'c.mojo': top + 'def run():\n    choose()\n',
            'd.mojo': top + 'def run(ctx):\n    ctx.enqueue_function[choose](x)\n'})
        got.append((alias_at(top.split('\n'), 3)[1], sorted(ga.out(('c.mojo', 'run'))[0]),
                    sorted(ga.out(('d.mojo', 'run'))[1]), ga.unresolved['alias'],
                    ga.unfollowed['unread']))
    check('alias_at and the graph: an alias of a conditional, of a parenthesized name\'s '
          'conditional and of a parenthesized name bound with an unread value (no edge; the call '
          '`alias`, the launch `unread`); the controls, a whole name, with a parameter list, and a '
          'member after one',
          got, [(None, [], [], 1, 1)] * 3 + [('a.launch', [('a.mojo', 'launch')],
                                                [('a.mojo', 'launch')], 0, 0)] * 2 +
          [('a.S.launch', [('a.mojo', 'S.launch')], [('a.mojo', 'S.launch')], 0, 0)])
    check('order: a file\'s own kernel not a launch by name; an alias\'s target',
          {r[0]: r[2] for r in order({'own.mojo': own, 'alias.mojo': alias}, names)},
          {'own.mojo': [], 'alias.mojo': ['gemv_kernel']})
    # a test that defines `f` and launches `m.f`, a module's (kept in `launches`); its own `f`
    # launched unqualified, as `Self.f` in its struct, or as `S.f` of its own struct `S` (not a
    # launch by name); the control, `m.f` with no `f` of its own
    qf = ('from lib import m\n\ndef f():\n    pass\n\ndef go(ctx):\n'
          '    ctx.enqueue_function[m.f]()\n')
    of = ('struct S:\n    def f(self):\n        pass\n\n    def go(self, ctx):\n'
          '        ctx.enqueue_function[Self.f]()\n        ctx.enqueue_function[S.f]()\n\n'
          'def f():\n    pass\n\ndef h(ctx):\n    ctx.enqueue_function[f]()\n')
    check('order: a qualified launch of a module\'s f beside the file\'s own f kept; the own f '
          'unqualified, through Self and its own struct not; the control',
          {r[0]: r[2] for r in order({'q.mojo': qf, 'o.mojo': of,
                                      'c.mojo': 'from lib import m\n\ndef go(ctx):\n'
                                                '    ctx.enqueue_function[m.f]()\n'}, ['f'])},
          {'q.mojo': ['f'], 'o.mojo': [], 'c.mojo': ['f']})
    files = {'b.mojo': 'x' * 50 + '\nctx.enqueue_function[k, k]()\n', 'a.mojo': 'x' * 10,
             'c.mojo': '# ctx.enqueue_function[k, k]()\n',
             'd.mojo': 'ctx.enqueue_function[k, k]()\n'}
    check('order', [p for p, *_ in order(files, names)], ['d.mojo', 'b.mojo', 'a.mojo', 'c.mojo'])
    return {}


def part_graph(env: dict) -> dict:
    """Checks the call graph's reach (`Graph`, `reached` with its lines and may-edges,
    `def_scopes`, `file_defs`, `reach_entries`, `parse_reached`) and `kept_path` (a part of
    `self_test`: see safe_sweep_test.py)."""
    check = env['check']
    # the call graph (`Graph`, `reached`): a test file `t1` calls `run_one` (a wrapper one call
    # deep: it launches k_one), `run_two` (two calls deep: it calls `outer_call` of another module,
    # `.deep`, which launches k_two through a `comptime` alias of a module-qualified name), `ping`
    # (a cycle with `pong`; `ping` launches k_three), `over` (two overloads that bind `over(1)`,
    # the argument's type not read: each followed, the first's launch of k_four reached), a method
    # of a value and a name from a package outside the trees (unresolved), and launches its own
    # `k_five` (not the universe's k_five); `t2` reaches k_one through a module beside it
    # (`helper`, the directory `-I` adds)
    kl = 'max/kernels/src/linalg/'
    tree = {
        kl + 'kern.mojo': ''.join(f'fn k_{w}(x: Int):\n    pass\n\n'
                                  for w in ('one', 'two', 'three', 'four', 'five')),
        kl + 'wrap.mojo': (
            'from linalg.kern import k_one, k_three, k_four\nfrom .deep import outer_call\n\n'
            'def run_one(ctx: DeviceContext):\n'
            '    ctx.enqueue_function[k_one, k_one](grid_dim=1)\n\n'
            'def run_two(\n    ctx: DeviceContext,\n):\n    outer_call(ctx)\n\n'
            'def ping(n: Int):\n    if n > 0:\n        pong(n - 1)\n'
            '    ctx.enqueue_function[k_three, k_three]()\n\n'
            'def pong(n: Int):\n    ping(n)\n\n'
            'def over(n: Int):\n    ctx.enqueue_function[k_four, k_four]()\n\n'
            'def over(n: Float32):\n    pass\n'),
        kl + 'deep.mojo': ('import linalg.kern as kern\n\ndef outer_call(ctx: DeviceContext):\n'
                           '    comptime kk = kern.k_two\n    ctx.enqueue_function[kk, kk]()\n'),
        'max/kernels/test/gpu/a/t1.mojo': (
            'from linalg.wrap import run_one, run_two, ping, over\nfrom gpu.host import '
            'DeviceContext\n\nfn k_five(x: Int):\n    pass\n\ndef main():\n'
            '    var ctx = DeviceContext()\n    run_one(ctx)\n    run_two(ctx)\n    ping(3)\n'
            '    over(1)\n    ctx.enqueue_function[k_five, k_five]()\n    ctx.synchronize()\n'),
        'max/kernels/test/gpu/a/helper.mojo': ('from linalg.wrap import run_one\n\n'
                                               'def go(ctx: DeviceContext):\n    run_one(ctx)\n'),
        'max/kernels/test/gpu/a/t2.mojo': 'from helper import go\n\ndef main():\n    go(ctx)\n'}
    ufns = {(kl + 'kern.mojo', 'k_' + w) for w in ('one', 'two', 'three', 'four', 'five')}
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    # (a launch reached only through a call two or more overloads bind is marked `?`: the call
    # may be of the other one, a may-edge, `Graph.walk`; and so is each after `t1`'s
    # `DeviceContext()`, imported from `gpu.host`, no pinned module: a call of unknown completion,
    # `sweep_complete.completion`; the cycle's launch after `pong(n - 1)` too, a recursion not
    # shown to return)
    check('reached: one deep, two deep, a cycle; two overloads that bind the call, each, `?`; not '
          'its own', reached(g, 'max/kernels/test/gpu/a/t1.mojo', ufns),
          [f'k_four@{kl}kern.mojo?<{kl}wrap.mojo:over:20',
           f'k_one@{kl}kern.mojo?<{kl}wrap.mojo:run_one:4',
           f'k_three@{kl}kern.mojo?<{kl}wrap.mojo:ping:12',
           f'k_two@{kl}kern.mojo?<{kl}wrap.mojo:run_two:7>{kl}deep.mojo'])
    check('reached: a module beside the test', reached(g, 'max/kernels/test/gpu/a/t2.mojo', ufns),
          [f'k_one@{kl}kern.mojo<max/kernels/test/gpu/a/helper.mojo:go:3>{kl}wrap.mojo'])
    check('graph: unresolved calls by kind; the calls followed to two or more overloads',
          (dict(g.unresolved), g.alike), ({'outside': 1, 'method': 1}, 1))
    # a wrapper whose launch's name is on the line after its `enqueue_function[` (reached from
    # t3); the names a function binds: a parameter and a local alias that shadow the imported
    # wrapper `run_one` and a parameter that shadows the imported kernel `k_three` are calls and
    # a launch of no node (t4 reaches nothing); the control, the unshadowed call of `run_one`,
    # is followed (t5)
    tree[kl + 'wrap2.mojo'] = (
        'from linalg.kern import k_two, k_three\nfrom linalg.wrap import run_one\n\n'
        'def run_split(ctx: DeviceContext):\n    ctx.enqueue_function[\n'
        '        k_two, k_two\n    ](grid_dim=1)\n\n'
        'def by_param(run_one: OpaquePointer, ctx: DeviceContext):\n    run_one(ctx)\n\n'
        'def by_alias(ctx: DeviceContext):\n    comptime run_one = Int\n    run_one(ctx)\n\n'
        'def by_launch_param[k_three: AnyType](ctx: DeviceContext):\n'
        '    ctx.enqueue_function[k_three, k_three]()\n\n'
        'def plain(ctx: DeviceContext):\n    run_one(ctx)\n')
    for t, calls in (('t3', 'run_split'), ('t4', 'by_param, by_alias, by_launch_param'),
                     ('t5', 'plain')):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap2 import {calls}\n\ndef main():\n'
            + ''.join(f'    {c}(1)\n' for c in calls.split(', ')))
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a launch over two lines, shadowed names, the control',
          [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns) for t in ('t3', 't4', 't5')],
          [[f'k_two@{kl}kern.mojo<{kl}wrap2.mojo:run_split:4'], [],
           [f'k_one@{kl}kern.mojo<{kl}wrap2.mojo:plain:19>{kl}wrap.mojo']])
    check('graph: the calls of bound names', dict(g.unresolved), {'local': 2})
    # a `comptime for` target that shadows the imported wrapper `run_one`, and a nested
    # function's parameter that shadows it inside the nested function: calls of no node (t6
    # reaches nothing); a nested function's parameter or local of that name leaves the outer
    # function's call of `run_one` followed (t7, t8)
    tree[kl + 'wrap3.mojo'] = (
        'from linalg.wrap import run_one\n\n'
        'def by_comptime_for(ctx: DeviceContext):\n    comptime for run_one in range(2):\n'
        '        run_one(ctx)\n\n'
        'def nested_own(ctx: DeviceContext):\n    def helper(run_one: Int):\n'
        '        run_one(ctx)\n    helper(1)\n\n'
        'def nested_param(ctx: DeviceContext):\n    def helper(run_one: Int):\n'
        '        pass\n    run_one(ctx)\n\n'
        'def nested_local(ctx: DeviceContext):\n    def helper():\n'
        '        var run_one = 1\n    run_one(ctx)\n')
    for t, calls in (('t6', 'by_comptime_for, nested_own'), ('t7', 'nested_param'),
                     ('t8', 'nested_local')):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap3 import {calls}\n\ndef main():\n'
            + ''.join(f'    {c}(1)\n' for c in calls.split(', ')))
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a comptime for target, a nested function\'s parameter and local',
          [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns) for t in ('t6', 't7', 't8')],
          [[], [f'k_one@{kl}kern.mojo<{kl}wrap3.mojo:nested_param:12>{kl}wrap.mojo'],
           [f'k_one@{kl}kern.mojo<{kl}wrap3.mojo:nested_local:17>{kl}wrap.mojo']])
    # an alias's owning scope: an outer alias, then a nested function's alias of that name, then
    # the outer launch resolves to the outer alias (t9); a file-level alias, then another
    # function's local alias of that name, then a launch resolves to the file-level one (t12);
    # the controls: an alias in the nested function holding the launch (t10), one in the
    # enclosing function of the nested function holding the launch (t11), and both in a function
    # whose signature's last line is at its `def`'s indent, its nested functions in its body
    # (t13, as in test_wmma.mojo; its `helper2(1)` after `helper`'s launch on a `ctx` of no
    # pinned type, a call of unknown completion: a may-edge, `?`)
    tree[kl + 'wrap4.mojo'] = (
        'from linalg.kern import k_one, k_two, k_three, k_four, k_five\n\n'
        'comptime KF = k_four\n\ndef other():\n    comptime KF = k_five\n    pass\n\n'
        'def nested_exited(ctx: DeviceContext):\n    comptime K = k_one\n    def helper():\n'
        '        comptime K = k_two\n        pass\n    ctx.enqueue_function[K, K]()\n\n'
        'def same_scope(ctx: DeviceContext):\n    comptime K = k_one\n    def helper():\n'
        '        comptime K = k_two\n        ctx.enqueue_function[K, K]()\n    helper()\n\n'
        'def enclosing(ctx: DeviceContext):\n    comptime K = k_three\n    def helper():\n'
        '        ctx.enqueue_function[K, K]()\n    helper()\n\n'
        'def file_level(ctx: DeviceContext):\n    ctx.enqueue_function[KF, KF]()\n')
    tree['max/kernels/test/gpu/b/t13.mojo'] = (
        'from linalg.kern import k_one, k_two\n\ndef run_outer(\n    n: Int,\n):\n'
        '    comptime K = k_one\n    def helper(ctx: DeviceContext):\n'
        '        ctx.enqueue_function[K, K]()\n    def helper2(ctx: DeviceContext):\n'
        '        comptime K = k_two\n        ctx.enqueue_function[K, K]()\n'
        '    helper(1)\n    helper2(1)\n\ndef main():\n    run_outer(1)\n')
    fours = ('nested_exited', 'same_scope', 'enclosing', 'file_level')
    for t, f in zip(('t9', 't10', 't11', 't12'), fours):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap4 import {f}\n\ndef main():\n    {f}(1)\n')
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: an alias in its owning scope, not an exited nested function\'s or another '
          'function\'s', [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns)
                           for t in ('t9', 't10', 't11', 't12', 't13')],
          [[f'{k}@{kl}kern.mojo<{kl}wrap4.mojo:{f}:{n}'] for k, f, n in
           zip(('k_one', 'k_two', 'k_three', 'k_four'), fours, (9, 16, 23, 29))]
          + [[f'k_one@{kl}kern.mojo<-', f'k_two@{kl}kern.mojo?<-']])
    check('file_defs: a signature\'s last line at its def\'s indent',
          file_defs(tree['max/kernels/test/gpu/b/t13.mojo']),
          [('run_outer', 2, 4, 14), ('main', 14, 14, 17)])
    # a launch of a function nested directly in the scope that binds its name is followed, to
    # the node `<function>/<name>`: a launch of it by name, through a local alias, and from a
    # function nested one deeper (the kernel nested in that one); the controls, a parameter of
    # that name, two nested functions of one name, and a parameter of the name of a function
    # nested one deeper than the launch's scope, are not followed (each call of `main` after
    # `by_name(1)`, whose launch is on a `ctx` of no pinned type, of unknown completion, is a
    # may-edge: `?`)
    w5 = kl + 'wrap5.mojo'
    tree[w5] = (
        'def by_name(ctx: DeviceContext):\n    def k_nest():\n        pass\n'
        '    ctx.enqueue_function[k_nest, k_nest]()\n\n'
        'def by_alias(ctx: DeviceContext):\n    def k_nest2():\n        pass\n'
        '    comptime K = k_nest2\n    ctx.enqueue_function[K, K]()\n\n'
        'def deeper(ctx: DeviceContext):\n    def mid():\n        def k_deep():\n'
        '            pass\n        ctx.enqueue_function[k_deep, k_deep]()\n    mid()\n\n'
        'def by_param[k_nest: AnyType](ctx: DeviceContext):\n'
        '    ctx.enqueue_function[k_nest, k_nest]()\n\n'
        'def twice(ctx: DeviceContext):\n    def k_two_defs():\n        pass\n'
        '    def k_two_defs(n: Int):\n        pass\n'
        '    ctx.enqueue_function[k_two_defs, k_two_defs]()\n\n'
        'def shadow[k_inner: AnyType](ctx: DeviceContext):\n    def mid():\n'
        '        def k_inner():\n            pass\n    ctx.enqueue_function[k_inner, k_inner]()\n')
    nests = ('by_name', 'by_alias', 'deeper', 'by_param', 'twice', 'shadow')
    tree['max/kernels/test/gpu/b/t20.mojo'] = (
        f'from linalg.wrap5 import {", ".join(nests)}\n\ndef main():\n'
        + ''.join(f'    {f}(1)\n' for f in nests))
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    nfns = ufns | {(w5, k) for k in ('k_nest', 'k_nest2', 'k_deep', 'k_two_defs', 'k_inner')}
    check('reached: a launch of a nested function, by name, through an alias, one deeper; not a '
          'parameter, not two of one name, not one nested deeper',
          ([t for _, _, t in file_launches(tree[w5])], g.out((w5, 'deeper')),
           g.out((w5, 'deeper/mid')), reached(g, 'max/kernels/test/gpu/b/t20.mojo', nfns)),
          (['/k_nest', '/k_nest2', '/mid/k_deep', None, None, None], ({(w5, 'deeper/mid')}, set()),
           (set(), {(w5, 'deeper/mid/k_deep')}),
           sorted(f'{k}@{w5}{q}<{w5}:{f}' for k, q, f in
                  (('k_deep', '?', 'deeper:12'), ('k_nest', '', 'by_name:1'),
                   ('k_nest2', '?', 'by_alias:6')))))
    # a nested function's body is its own node's, reached only through a call or a launch of it:
    # the launch in `mid` of `deeper` with no call of `mid` is not reached (`deeper/mid/k_deep`);
    # the control, a nested function called from its sibling, is (`sibling/a/k_deep`)
    w6 = kl + 'wrap6.mojo'
    tree[w6] = (
        'def deeper(ctx: DeviceContext):\n    def mid():\n        def k_deep():\n'
        '            pass\n        ctx.enqueue_function[k_deep, k_deep]()\n\n'
        'def sibling(ctx: DeviceContext):\n    def a():\n        def k_deep():\n'
        '            pass\n        ctx.enqueue_function[k_deep, k_deep]()\n'
        '    def b():\n        a()\n    b()\n')
    tree['max/kernels/test/gpu/b/t29.mojo'] = (
        'from linalg.wrap6 import deeper, sibling\n\ndef main():\n    deeper(1)\n    sibling(1)\n')
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a nested function\'s launch only through a call of it (not `deeper/mid`, '
          'never called; a sibling\'s call, `sibling/a`)',
          ([n for n, _ in g.reaches('max/kernels/test/gpu/b/t29.mojo')],
           reached(g, 'max/kernels/test/gpu/b/t29.mojo', {(w6, 'k_deep')})),
          ([(w6, 'sibling/a/k_deep')],
           [f'k_deep@{w6}<{w6}:sibling:7']))
    # a nested function named where it is not called, passed as a value (`ctx.execution_time(f,
    # n)`) or as an argument (`unswitch(c, f)`), is reached as through a call of it, by a may-edge
    # (`?`: the callee may not call it); the control, a nested function never named, is not
    # (`unmentioned/mid/k_none`)
    w7 = kl + 'wrap7.mojo'
    tree[w7] = (
        'def by_value(ctx: DeviceContext):\n    def run_func(ctx: DeviceContext):\n'
        '        def k_val():\n            pass\n        ctx.enqueue_function[k_val, k_val]()\n'
        '    ctx.execution_time(run_func, 3)\n\n'
        'def by_param(ctx: DeviceContext):\n    def dispatch[flag: Bool]():\n'
        '        def k_par():\n            pass\n        ctx.enqueue_function[k_par, k_par]()\n'
        '    unswitch(True, dispatch)\n\n'
        'def unmentioned(ctx: DeviceContext):\n    def mid():\n        def k_none():\n'
        '            pass\n        ctx.enqueue_function[k_none, k_none]()\n')
    tree['max/kernels/test/gpu/b/t30.mojo'] = (
        'from linalg.wrap7 import by_value, by_param, unmentioned\n\ndef main():\n'
        '    by_value(1)\n    by_param(1)\n    unmentioned(1)\n')
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a nested function named where it is not called (a value, an argument), as '
          'through a call of it, a may-edge; the control, one never named',
          (sorted(n for n, _ in g.reaches('max/kernels/test/gpu/b/t30.mojo')),
           reached(g, 'max/kernels/test/gpu/b/t30.mojo',
                   {(w7, 'k_val'), (w7, 'k_par'), (w7, 'k_none')})),
          ([(w7, 'by_param/dispatch/k_par'), (w7, 'by_value/run_func/k_val')],
           [f'k_par@{w7}?<{w7}:by_param:8', f'k_val@{w7}?<{w7}:by_value:1']))
    # an overload chosen by the call's arguments (`Graph.choose`): by count (u1: `run#0`, k_one),
    # after a parameter list, a trailing comma (u2: `run#1`, k_two), a required keyword-only
    # argument (u3: `run#2`, k_three), a keyword that names one overload's argument only, its
    # other argument's default (u4: `pick#1`, k_five, a may-edge: its argument `f(1, 2)`, a call
    # the graph does not resolve, of unknown completion, runs first), a method call `self.go`
    # without its `self` (u5: `S.go#0`, k_one); two that fit (u6: `pick(1)`), each followed
    # (k_four and k_five); the controls: none that fits (u7), an unpacked argument (u8), neither
    # followed
    tu = 'max/kernels/test/gpu/b/'
    w7 = kl + 'over.mojo'
    tree[w7] = (
        'from linalg.kern import k_one, k_two, k_three, k_four, k_five\n\n'
        'def run(a: Int):\n    ctx.enqueue_function[k_one, k_one]()\n\n'
        'def run[T: AnyType](\n    a: Int,\n    ctx: DeviceContext,\n):\n'
        '    ctx.enqueue_function[k_two, k_two]()\n\n'
        'def run(a: Int, *, flag: Bool):\n    ctx.enqueue_function[k_three, k_three]()\n\n'
        'def pick(a: Int):\n    ctx.enqueue_function[k_four, k_four]()\n\n'
        'def pick(b: Float32, scale: Float32 = 1.0):\n'
        '    ctx.enqueue_function[k_five, k_five]()\n\n'
        'struct S:\n    def go(self, x: Int):\n        ctx.enqueue_function[k_one, k_one]()\n\n'
        '    def go(self, x: Int, y: Int):\n        ctx.enqueue_function[k_two, k_two]()\n\n'
        '    def start(self):\n        self.go(1)\n')
    calls7 = {'u1': 'run(1)', 'u2': 'run[Int](\n        1, c,\n    )', 'u3': 'run(1, flag=True)',
              'u4': 'pick(b=f(1, 2))', 'u5': 'S.start(s)', 'u6': 'pick(1)', 'u7': 'run(1, 2, 3, 4)',
              'u8': 'run(*xs)'}
    for t, c in calls7.items():
        tree[f'{tu}{t}.mojo'] = f'from linalg.over import run, pick, S\n\ndef main():\n    {c}\n'
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: an overload chosen by the call\'s arguments: by count, a default, a '
          'keyword-only argument, a keyword, `self.go`; two that fit, each, `?`; not none, not '
          'an unpacked argument', [reached(g, f'{tu}{t}.mojo', ufns) for t in calls7],
          [[f'k_one@{kl}kern.mojo<{w7}:run:3'], [f'k_two@{kl}kern.mojo<{w7}:run:6'],
           [f'k_three@{kl}kern.mojo<{w7}:run:12'], [f'k_five@{kl}kern.mojo?<{w7}:pick:18'],
           [f'k_one@{kl}kern.mojo<{w7}:S.start:28'],
           [f'k_five@{kl}kern.mojo?<{w7}:pick:18', f'k_four@{kl}kern.mojo?<{w7}:pick:15'], [], []])
    # a keyword that `**kwargs` absorbs binds no named argument: `f(x=v)` of `def f(x, /,
    # **kwargs)` leaves the positional-only `x` unbound, and `f(v, x=w)` puts `x=w` in `kwargs`;
    # the controls, `f(v)`, and `f(x=v)` of `def f(x, **kwargs)`; a signature with spaces or a
    # line break between the name, the parameters and the arguments is read (the control, none)
    kwsig = [def_args([f'def f(x: Int, {sep}**kwargs):'], 0, 0) for sep in ('/, ', '')]
    check('fits: a keyword `**kwargs` absorbs binds no positional-only argument; the controls',
          [fits(kwsig[k], call_args(c, 1)) for k, c in ((0, 'f(x=v)'), (0, 'f(v, x=w)'),
                                                         (0, 'f(v)'), (1, 'f(x=v)'))],
          [False, True, True, True])
    check('def_args: spaces or a line break after the name and after the parameters; the control',
          [def_args(c, 0, len(c) - 1) for c in (['def f (x: Int):'], ['def f[T] (x: T):'],
                                                ['def f[T]', '    (x: T):'], ['def f(x: Int):'])],
          [[('x', 'pos', False)]] * 4)
    # an overload whose signature is not read (a bracket never closed) is unknown: it may bind
    # the call, so `h(1)` follows neither (u12, `overloaded`); the control, the second
    # signature read (u13: `h#0`, k_one)
    for t, sig in (('u12', 'b: Int = g(1'), ('u13', 'b: Int')):
        tree[f'{kl}{t}.mojo'] = (
            'from linalg.kern import k_one, k_two\n\ndef h(a: Int):\n'
            f'    ctx.enqueue_function[k_one, k_one]()\n\ndef h(a: Int, {sig}):\n'
            '    ctx.enqueue_function[k_two, k_two]()\n')
        tree[f'{tu}{t}.mojo'] = f'from linalg.{t} import h\n\ndef main():\n    h(1)\n'
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: an overload whose signature is not read follows no definition; the control',
          [reached(g, f'{tu}{t}.mojo', ufns) for t in ('u12', 'u13')],
          [[], [f'k_one@{kl}kern.mojo<{kl}u13.mojo:h:3']])
    # a dispatcher with three overloads that each bind eight positional arguments (as the
    # library's attention entry point does: a dense mask tensor, a cache type with a valid
    # length, a mask functor; their parameters' types tell them apart, the graph reads none):
    # a test calling it with eight reaches the launch in each (u16: k_one, k_two, k_three,
    # through the dispatcher's own callee for the third); with a keyword only the second has
    # (u17: k_two); the control, eight and a keyword only the third binds (u18: k_three)
    tree[kl + 'attend.mojo'] = (
        'from linalg.kern import k_one, k_two, k_three\n\n'
        'def attend[d: DType](o: T, q: T, k: T, v: T, mask: T, scale: Float32, ctx: C,\n'
        '        n: Optional[Int] = None):\n    ctx.enqueue_function[k_one, k_one]()\n\n'
        'def attend[c: K, m: M](o: T, q: T, k: c, v: c, mask: m, valid_length: T, scale: Float32,\n'
        '        ctx: C, q_max: Optional[Int] = None):\n'
        '    ctx.enqueue_function[k_two, k_two]()\n\n'
        'def attend[m: M](\n    o: T,\n    q: T,\n    k: T,\n    v: T,\n    mask: m,\n'
        '    scale: Float32,\n    ctx: C,\n    n: Optional[Int] = None,\n'
        '    valid_length: Optional[T] = None,\n) raises:\n    dispatch(ctx)\n\n'
        'def dispatch(ctx: C):\n    ctx.enqueue_function[k_three, k_three]()\n')
    att = {'u16': 'attend[sink=True](o, q, k, v, mask, scale, ctx, n)',
           'u17': 'attend(o, q, k, v, mask, lens, scale, ctx, q_max=4)',
           'u18': 'attend(o, q, k, v, mask, scale, ctx, n, valid_length=lens)'}
    for t, c in att.items():
        tree[f'{tu}{t}.mojo'] = f'from linalg.attend import attend\n\ndef main():\n    {c}\n'
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    aw = f'<{kl}attend.mojo:attend:{{}}'
    check('reached: three overloads that bind a call\'s eight arguments, each followed, `?`; a '
          'keyword one of them has; the control, a keyword one of them binds after eight',
          ([reached(g, f'{tu}{t}.mojo', ufns) for t in att], g.alike),
          ([[f'k_one@{kl}kern.mojo?{aw.format(3)}',
             f'k_three@{kl}kern.mojo?{aw.format(11)}',
             f'k_two@{kl}kern.mojo?{aw.format(7)}'], [f'k_two@{kl}kern.mojo{aw.format(7)}'],
            [f'k_three@{kl}kern.mojo{aw.format(11)}']], 1))
    # a call `S[...].f(...)` read as `S.f` (a method of a parameterized struct, as in
    # test_mxfp4_preshuffle_layouts.mojo), also of a struct imported under another name
    # (`from linalg.shuf import Shuffler as T`, `T[1].pre`: `Shuffler.pre`) or re-exported under
    # one by a module imported whole (`re.Sh[1].pre`); a module of max/kernels/src/
    # graph_compiler's packages imported by its package's name (`builtin_kernels`); the
    # control: a package of neither root
    tree[kl + 'shuf.mojo'] = (
        'from linalg.kern import k_one\n\nstruct Shuffler[n: Int]:\n    @staticmethod\n'
        '    def pre[N: Int](x: Int, ctx: DeviceContext):\n'
        '        ctx.enqueue_function[k_one, k_one]()\n')
    gc = 'max/kernels/src/graph_compiler/builtin_kernels/gs/__init__.mojo'
    tree[gc] = ('fn k_sq(x: Int):\n    pass\n\ndef squeeze_gpu(ctx: DeviceContext):\n'
                '    ctx.enqueue_function[k_sq, k_sq]()\n')
    tree['max/kernels/src/elsewhere/gs.mojo'] = tree[gc]
    roots = {'u9': 'from linalg.shuf import Shuffler\n\ndef main():\n'
                   '    Shuffler[1].pre[N=2](x, ctx)\n',
             'u10': 'from builtin_kernels.gs import squeeze_gpu\n\ndef main():\n'
                    '    squeeze_gpu(1)\n',
             'u11': 'from gs import squeeze_gpu\n\ndef main():\n    squeeze_gpu(1)\n',
             'u14': 'from linalg.shuf import Shuffler as T\n\ndef main():\n'
                    '    T[1].pre[N=2](x, ctx)\n',
             'u15': 'import linalg.re as re\n\ndef main():\n    re.Sh[1].pre(x, ctx)\n'}
    tree[kl + 're.mojo'] = 'from linalg.shuf import Shuffler as Sh\n'
    for t, body in roots.items():
        tree[f'{tu}{t}.mojo'] = body
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    pre = [f'k_one@{kl}kern.mojo<{kl}shuf.mojo:Shuffler.pre:5']
    check('reached: `S[...].f(...)` as `S.f`, `S` imported or re-exported under another name; '
          'a graph_compiler package by its name; the control, a package of no root',
          [reached(g, f'{tu}{t}.mojo', ufns | {(gc, 'k_sq')}) for t in roots],
          [pre, [f'k_sq@{gc}<{gc}:squeeze_gpu:4'], [], pre, pre])
    # a call through the file's `comptime` of a parametric struct (`comptime T = S[1]`, then
    # `T.f[...](...)`, the test of max/kernels/test/gpu/nn's `MLATests[Vendor]`) is a call of
    # `S.f`, through an alias of an alias too (`U = Sh`, `T = U[2]`); the controls: `T` a
    # parameter of the calling function (bound: not followed), no alias of `T`
    calls = {'v1': 'from linalg.shuf import Shuffler\n\ncomptime T = Shuffler[1]\n\ndef main():\n'
                   '    T.pre[N=2](x, ctx)\n',
             'v2': 'from linalg.shuf import Shuffler as Sh\n\ncomptime U = Sh\n'
                   'comptime T = U[2]\n\ndef main():\n    T.pre(x, ctx)\n',
             'v3': 'from linalg.shuf import Shuffler\n\ncomptime T = Shuffler[1]\n\n'
                   'def main(T: Int):\n    T.pre[N=2](x, ctx)\n',
             'v4': 'from linalg.shuf import Shuffler\n\ndef main():\n    T.pre[N=2](x, ctx)\n'}
    for t, body in calls.items():
        tree[f'{tu}{t}.mojo'] = body
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a call through the file\'s alias of a parametric struct, of an alias of it; '
          'the controls, a parameter of that name and no alias',
          [reached(g, f'{tu}{t}.mojo', ufns) for t in calls], [pre, pre, [], []])
    # the nearest binding: an outer alias of K and a nested function binding K by a parameter
    # (t14) or by a local assignment (t15), its launch of K left unresolved; a nested function's
    # own alias of K after a multiline expression whose closing `)` is at the nested `def`'s
    # indent, which does not end the nested function (t16: k_three, not the outer k_two); the
    # control: an outer alias of K with the nested function binding another name (t17)
    tree[kl + 'wrap5.mojo'] = (
        'from linalg.kern import k_one, k_two, k_three\n\n'
        'def shadow_param(ctx: DeviceContext):\n    comptime K = k_one\n'
        '    def helper[K: AnyType](ctx: DeviceContext):\n'
        '        ctx.enqueue_function[K, K]()\n    helper[Int](ctx)\n\n'
        'def shadow_local(ctx: DeviceContext):\n    comptime K = k_one\n'
        '    def helper(ctx: DeviceContext):\n        K = 2\n'
        '        ctx.enqueue_function[K, K]()\n    helper(ctx)\n\n'
        'def dedent(ctx: DeviceContext):\n    comptime K = k_two\n'
        '    def helper(ctx: DeviceContext):\n        comptime K = k_three\n'
        '        var x = f(\n            1,\n    )\n        ctx.enqueue_function[K, K]()\n'
        '    helper(ctx)\n\n'
        'def enclosing_other(ctx: DeviceContext):\n    comptime K = k_one\n'
        '    def helper[J: AnyType](ctx: DeviceContext):\n'
        '        ctx.enqueue_function[K, K]()\n    helper[Int](ctx)\n')
    fives = ('shadow_param', 'shadow_local', 'dedent', 'enclosing_other')
    for t, f in zip(('t14', 't15', 't16', 't17'), fives):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap5 import {f}\n\ndef main():\n    {f}(1)\n')
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: the nearest binding, not an enclosing alias a parameter or local shadows; a '
          'dedented closing bracket in a nested function; the control',
          [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns)
           for t in ('t14', 't15', 't16', 't17')],
          [[], [], [f'k_three@{kl}kern.mojo?<{kl}wrap5.mojo:dedent:16'],
           [f'k_one@{kl}kern.mojo<{kl}wrap5.mojo:enclosing_other:26']])
    # one reading of a launched name for the call graph and order's launches by name
    # (`launch_target`), in a test file: an outer alias K of k_one and a nested function binding K
    # by a parameter (t18: followed by neither); the nested function binding k_one by a parameter
    # instead, the alias's target read in the alias's scope (t19: k_one); an alias K of A, A a
    # file-level alias of k_two, the nested function binding A (t20: k_two); the controls: the
    # alias in the launch's own function (t21), an enclosing alias with no nearer binding (t22)
    tb = 'max/kernels/test/gpu/b/'
    nest = ('def main():\n    comptime K = {a}\n'
            '    def helper[{p}: AnyType](ctx: DeviceContext):\n'
            '        ctx.enqueue_function[K, K]()\n    helper[Int](ctx)\n')
    ones = {'t18': nest.format(a='k_one', p='K'), 't19': nest.format(a='k_one', p='k_one'),
            't20': 'comptime A = k_two\n\n' + nest.format(a='A', p='A'),
            't21': 'def main(ctx: DeviceContext):\n    comptime K = k_one\n'
                   '    ctx.enqueue_function[K, K]()\n',
            't22': nest.format(a='k_one', p='J')}
    for t, body in ones.items():
        tree[f'{tb}{t}.mojo'] = 'from linalg.kern import k_one, k_two\n\n' + body
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    named = {r[0]: r[2] for r in order({f'{tb}{t}.mojo': tree[f'{tb}{t}.mojo'] for t in ones},
                                       sorted({n for _, n in ufns}))}
    want = [[], ['k_one'], ['k_two'], ['k_one'], ['k_one']]
    check('one reading of a launched name, the call graph\'s and order\'s: an alias a parameter '
          'shadows, its target read in its own scope, an alias of an alias, the controls',
          ([reached(g, f'{tb}{t}.mojo', ufns) for t in ones],
           [named[f'{tb}{t}.mojo'] for t in ones]),
          ([[f'{k}@{kl}kern.mojo<-' for k in w] for w in want], want))
    # a binding in a type's body is a member, read only through its type (`launch_target`,
    # `file_types`), by the call graph and order alike: a free function's launch of the imported
    # `kernel` after a struct (t23) or a trait (t24) with a member `kernel` of k_member; the
    # controls (each test's entry its `main`, which calls the method where the launch is in one
    # on its parameter `o`, not on `Other()`, a constructor of unknown completion that would run
    # before the method's call): a module-level alias K of k_member above a struct with a member K of k_other
    # (t25: k_member), `Self.kernel` in the struct's method (t26: the member's k_member),
    # `Other.kernel` in a free function (t27: k_member); a bare `kernel` in the struct's method
    # (t28: not followed, neither the member nor the import)
    km = kl + 'members.mojo'
    tree[km] = ''.join(f'fn {n}(x: Int):\n    pass\n\n' for n in ('kernel', 'k_member', 'k_other'))
    mfns = {(km, n) for n in ('kernel', 'k_member', 'k_other')}
    other = ('{k} Other:\n    comptime {m} = {v}\n\n'
             '    def run(self, ctx: DeviceContext):\n        {b}\n\n'
             'def main(ctx: DeviceContext, o: Other):\n    {f}\n')
    launch = 'ctx.enqueue_function[{0}, {0}]()'.format
    typed = {'t23': other.format(k='struct', m='kernel', v='k_member', b='pass',
                                 f=launch('kernel')),
             't24': other.format(k='trait', m='kernel', v='k_member', b='...', f=launch('kernel')),
             't25': 'comptime K = k_member\n\n' + other.format(
                 k='struct', m='K', v='k_other', b='pass', f=launch('K')),
             't26': other.format(k='struct', m='kernel', v='k_member', b=launch('Self.kernel'),
                                 f='Other.run(o, ctx)'),
             't27': other.format(k='struct', m='kernel', v='k_member', b='pass',
                                 f=launch('Other.kernel')),
             't28': other.format(k='struct', m='kernel', v='k_member', b=launch('kernel'),
                                 f='Other.run(o, ctx)')}
    for t, body in typed.items():
        tree[f'{tb}{t}.mojo'] = 'from linalg.members import kernel, k_member, k_other\n\n' + body
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    named = {r[0]: r[2] for r in order({f'{tb}{t}.mojo': tree[f'{tb}{t}.mojo'] for t in typed},
                                       sorted({n for _, n in mfns}))}
    want = [['kernel'], ['kernel'], ['k_member'], ['k_member'], ['k_member'], []]
    check('a type\'s member read only through its type, by the call graph and order: a struct\'s '
          'and a trait\'s member do not shadow an import; the controls: a module alias, '
          'Self.kernel, Other.kernel; a bare member name in a method not followed',
          ([reached(g, f'{tb}{t}.mojo', mfns) for t in typed],
           [named[f'{tb}{t}.mojo'] for t in typed]),
          ([[f'{k}@{km}<-' for k in w] for w in want], want))
    w5 = tree[kl + 'wrap5.mojo']
    c5 = kernel_universe.mojo_code(w5).split('\n')
    _, d5, j5, k5 = next(n for n in file_defs(w5) if n[0] == 'dedent')
    # the nested `helper` of `dedent` (lines 17 to 22) ends at `helper(ctx)`, not at the `)`,
    # as file_defs ends it read alone
    check('def_scopes: a nested function ends where file_defs would end it',
          (def_scopes(c5, d5, j5, k5, line_indents(w5)), def_scopes(c5, d5, j5, k5)[1],
           [n[1:] for n in file_defs('\n'.join(l[4:] for l in c5[d5 + 2:k5]))]),
          ([(15, 15, 25), (17, 17, 23)], (17, 17, 23), [(0, 0, 6)]))
    # a struct header's last line at the struct's indent, a string's last line at column 0 in a
    # call, after an MLIR attribute whose `#` mojo_code reads as a comment (as in amd_tile_io.mojo
    # and test_fast_div.mojo)
    check('file_defs: lines inside brackets opened on an earlier line',
          file_defs('comptime A = __mlir_attr.`[#llvm.x<id= "a">]`\nstruct S[\n    n: Int,\n'
                    '](Copyable):\n    def f(self):\n        g(\n"""x\n""",\n        )\n'
                    '    def h(self):\n        pass\ndef k():\n    pass\n'),
          [('S.f', 4, 4, 9), ('S.h', 9, 9, 11), ('k', 11, 11, 14)])
    check('parse_reached', parse_reached(f'k_one@{kl}kern.mojo<{kl}wrap.mojo:run_one,k@p<-'),
          [('k_one', kl + 'kern.mojo', kl + 'wrap.mojo:run_one'), ('k', 'p', '-')])
    check('parse_reached: an old order.tsv', parse_reached(None), [])
    # reach_entries reads an entry's definition line (`:<line>`) and its `?` (reached through a
    # may-edge only) back; parse_reached drops both
    km, kw, tg = kl + 'm.mojo', kl + 'w.mojo', 'max/kernels/test/gpu/d/'
    ent = f'run@{km}:6<{kw}:go,run@{km}:2?<-,k@p?<-,k@q<-,run@{km}:-?<-'
    check('reach_entries: a line; a line and `?`; `?` alone; neither; no universe definition '
          '(`:-`); parse_reached of them',
          (reach_entries(ent), parse_reached(ent)),
          ([('run', km, 6, True, kw + ':go'), ('run', km, 2, False, '-'),
            ('k', 'p', None, False, '-'), ('k', 'q', None, True, '-'),
            ('run', km, NO_DEF, False, '-')],
           [('run', km, kw + ':go'), ('run', km, '-'), ('k', 'p', '-'), ('k', 'q', '-'),
            ('run', km, '-')]))
    # the definition a file reaches (`reached`'s `:<line>`, `Graph.node_lines`): m.mojo's two
    # `run`s, methods of `A` (line 2) and of `B` (line 6); t1 reaches `B.run` through a wrapper,
    # t2 both (an entry each), t3 `A.run` through a call two overloads bind (`?`); the controls:
    # no lines given (no `:<line>`); lines the universe lists that are not `A.run`'s: `:-` for
    # it (a function of the name that is no universe definition, never one of the universe's);
    # `go_both`'s second launch, after its first on a `ctx` of no pinned type (a call of unknown
    # completion), through a may-edge (`?`)
    gm = {km: 'struct A:\n    fn run(x: Int):\n        pass\n\nstruct B:\n    fn run(x: Int):\n'
              '        pass\n',
          kw: ('from linalg.m import A, B\n\ndef go_b(ctx: DeviceContext):\n'
               '    ctx.enqueue_function[B.run, B.run]()\n\ndef go_both(ctx: DeviceContext):\n'
               '    ctx.enqueue_function[A.run, A.run]()\n'
               '    ctx.enqueue_function[B.run, B.run]()\n\n'
               'def over(n: Int):\n    ctx.enqueue_function[A.run, A.run]()\n\n'
               'def over(n: Float32):\n    pass\n'),
          tg + 't1.mojo': 'from linalg.w import go_b\n\ndef main():\n    go_b(1)\n',
          tg + 't2.mojo': 'from linalg.w import go_both\n\ndef main():\n    go_both(1)\n',
          tg + 't3.mojo': 'from linalg.w import over\n\ndef main():\n    over(1)\n'}
    gl = Graph(pathlib.Path('/nonexistent'), files=gm)
    check('reached: the line of the definition reached, of each of two, through a may-edge (`?`); '
          'the controls: no lines, another line',
          [[reached(gl, f'{tg}{t}.mojo', {(km, 'run')}, ls) for t in ('t1', 't2', 't3')]
           for ls in ({(km, 'run'): {2, 6}}, None, {(km, 'run'): {6, 9}})],
          [[[f'run@{km}:6<{kw}:go_b:3'], [f'run@{km}:2<{kw}:go_both:6', f'run@{km}:6?<{kw}:go_both:6'],
            [f'run@{km}:2?<{kw}:over:10']],
           [[f'run@{km}<{kw}:go_b:3'], [f'run@{km}<{kw}:go_both:6', f'run@{km}?<{kw}:go_both:6'],
            [f'run@{km}?<{kw}:over:10']],
           [[f'run@{km}:6<{kw}:go_b:3'], [f'run@{km}:-<{kw}:go_both:6', f'run@{km}:6?<{kw}:go_both:6'],
            [f'run@{km}:-?<{kw}:over:10']]])
    # the imports' one path against the reaches (`kept_path`): a test with an unused `import a`
    # that calls a wrapper launching `b.run`, both modules defining `run`, is credited to
    # neither (conflicting evidence: an ambiguous row per function); the controls: the import
    # with no reach of `run`, with a reach of both, and the reach with no import
    ka, kb = kl + 'a.mojo', kl + 'b.mojo'
    gt = {ka: 'fn run(x: Int):\n    pass\n', kb: 'fn run(x: Int):\n    pass\n',
          kl + 'w.mojo': 'from linalg.b import run\n\ndef wrapper(ctx: DeviceContext):\n'
                         '    ctx.enqueue_function[run, run]()\n',
          'max/kernels/test/gpu/c/t1.mojo': 'import linalg.a\nfrom linalg.w import wrapper\n\n'
                                            'def main():\n    wrapper(1)\n',
          'max/kernels/test/gpu/c/t2.mojo': 'from linalg.w import wrapper\n\ndef main():\n'
                                            '    wrapper(1)\n'}
    gr = Graph(pathlib.Path('/nonexistent'), files=gt)
    seen = {t: {p for _, p, _ in parse_reached(','.join(reached(
        gr, f'max/kernels/test/gpu/c/{t}.mojo', {(ka, 'run'), (kb, 'run')})))}
        for t in ('t1', 't2')}
    two = [(ka, 'run'), (kb, 'run')]
    check('kept_path: an unused whole import against a reach of the other path is no path '
          '(`CONFLICT`); the import alone, the import and a reach of both, the reach alone',
          ([kept_path(two, gt['max/kernels/test/gpu/c/t1.mojo'], r)
            for r in (seen['t1'], set(), {ka, kb})]
           + [kept_path(two, gt['max/kernels/test/gpu/c/t2.mojo'], seen['t2'])]),
          [(None, CONFLICT), (ka, ''), (ka, ''), (kb, '')])
    # the file's own kernels (order.tsv's `own`, `Graph.own_launches`: each with its definition's
    # line and offset): o1.mojo launches its own `gate` and, through go, the library's (`reached`
    # lists that one only); o2.mojo launches its struct's `S.gate`; the controls: o3.mojo
    # defines a `gate` it does not launch, and o4.mojo launches the library's only (o1's `go(1)`
    # after its launch on a `ctx` it binds to no pinned type, of unknown completion: `?`)
    kg, kgw, oi = kl + 'g.mojo', kl + 'gw.mojo', 'from linalg.gw import go\n\n'
    go = 'def main():\n    go(1)\n'
    go_own = 'def main():\n    ctx.enqueue_function[gate, gate]()\n    go(1)\n'
    gg = {kg: 'fn gate(x: Int):\n    pass\n',
          kgw: 'from linalg.g import gate\n\ndef go(ctx: DeviceContext):\n'
               '    ctx.enqueue_function[gate, gate]()\n',
          tg + 'o1.mojo': oi + 'fn gate(x: Int):\n    pass\n\n' + go_own,
          tg + 'o2.mojo': oi + 'struct S:\n    fn gate(x: Int):\n        pass\n\n'
                          'def main():\n    ctx.enqueue_function[S.gate, S.gate]()\n',
          tg + 'o3.mojo': oi + 'fn gate(x: Int):\n    pass\n\n' + go,
          tg + 'o4.mojo': oi + go}
    go_g = Graph(pathlib.Path('/nonexistent'), files=gg)
    check('own_launches: the file\'s own function launched beside the library\'s, a struct\'s; '
          'the controls: one defined only, the library\'s only',
          [(go_g.own_launches(f'{tg}o{i}.mojo'), reached(go_g, f'{tg}o{i}.mojo', {(kg, 'gate')}))
           for i in range(1, 5)],
          [(['gate:3:26'], [f'gate@{kg}?<{kgw}:go:3']), (['gate:4:40'], []),
           ([], [f'gate@{kg}<{kgw}:go:3']), ([], [f'gate@{kg}<{kgw}:go:3'])])
    # order.tsv's format line (`order_line`, `order_refused`) read back with the universe.tsv at
    # its commit and the running code's producer revision; refused, each saying what to run: no
    # file, an order.tsv written before the line, format 5 (no producer revision recorded), a
    # format-6 line with no revision, another producer revision, an entry's chain no `# chain`
    # line gives, another universe.tsv's commit
    u1, u2 = 'a' * 40, 'b' * 40
    ok = f'rank\tpath\n# reaches: x\n{order_line(u1)}\n0\ta.mojo\n'
    five = (f'# format 5: `reaches` lists each wrapper ...; universe.tsv at '
            f'modular/modular@{u1}.')
    bare = order_line(u1).rsplit('; the order step', 1)[0] + '.'
    lost = (f'rank\tpath\treaches\n# reaches: x\n{order_line(u1)}\n'
            '0\ta.mojo\tk@l.mojo:1<w.mojo:f:2>#3\n')
    check('order_refused: the format line at its universe.tsv and producer revision; no file, no '
          'line, format 5, a format-6 line with no revision, another revision, a lost chain, '
          'another universe.tsv',
          [order_refused(t, u1) for t in (ok, None, 'rank\tpath\n# reaches: x\n0\ta.mojo\n',
                                          ok.replace(order_line(u1), five),
                                          ok.replace(order_line(u1), bare),
                                          ok.replace(order_line(u1), order_line(u1, 'f' * 16)),
                                          lost)]
          + [order_refused(ok, u2)],
          [None, f'there is no order.tsv: {RUN_ORDER}',
           f'order.tsv has no format line: {RUN_ORDER}',
           'order.tsv is of format 5, not 6 (format 6 records the revision of the code that '
           f'wrote its graph, no earlier one does): {RUN_ORDER}',
           f'order.tsv\'s format line is not format 6\'s: {RUN_ORDER}',
           f'order.tsv\'s graph was written by the order step\'s code at {"f" * 16}, the running '
           f'code is at {producer()}: {RUN_ORDER}',
           f'order.tsv names the chain #3, which no `# chain` line gives: {RUN_ORDER}',
           f'order.tsv read the universe.tsv at modular/modular@{u1}, universe.tsv is at {u2}: '
           f'{RUN_ORDER}'])
    # each chain written once (`order_cells`): two entries of one chain through two wrappers, an
    # entry of another file's row with another chain, an entry with none; read back whole
    # (`reach_cells`), the rows' cells as `reached` gave them
    xy = '>x.mojo>y.mojo'
    reach = {'t1.mojo': [f'k@l.mojo:1<w.mojo:f:2{xy}', f'k@l.mojo:1<v.mojo:g:3{xy}', 'k@l.mojo:1<-'],
             't2.mojo': ['j@l.mojo:5<w.mojo:f:2>z.mojo']}
    cells, chains = order_cells(reach)
    text = (f'rank\tpath\treaches\n# reaches: x\n{order_line(u1)}\n'
            + ''.join(f'{i}\t{p}\t{",".join(c)}\n' for i, (p, c) in enumerate(cells.items()))
            + '\n'.join(chains) + '\n')
    check('order_cells: each chain once, referenced by `>#k`; read back whole (`reach_cells`); '
          'accepted (`order_refused`)',
          [cells, chains, reach_cells(text), order_refused(text, u1)],
          [{'t1.mojo': ['k@l.mojo:1<w.mojo:f:2>#0', 'k@l.mojo:1<v.mojo:g:3>#0', 'k@l.mojo:1<-'],
            't2.mojo': ['j@l.mojo:5<w.mojo:f:2>#1']},
           [f'{CHAIN_LINE}0\tx.mojo>y.mojo', f'{CHAIN_LINE}1\tz.mojo'],
           {p: ','.join(es) for p, es in reach.items()}, None])
    return {}


def part_states(env: dict) -> dict:
    """Checks `order` with a reach, the keyed output layout (`publish`, `migrated`), `linked_out`
    and `compile_cmd` (a part of `self_test`: see safe_sweep_test.py)."""
    check, names = env['check'], env['names']
    check('order: a file that reaches one first', [p for p, *_ in order(
        {'a.mojo': 'x', 'b.mojo': 'xx' * 9}, names, {'b.mojo': ['k@g.mojo<-']})],
        ['b.mojo', 'a.mojo'])
    # the output directories keyed by source: a state of the rank layout (a.mojo at 0, b.mojo at
    # 1, c/d.mojo at 2) that a new order (a and b swapped) migrates, uninterrupted, stopped after
    # its first move, and stopped after its moves before order.tsv is written: each rerun ends in
    # the uninterrupted run's state; a later reorder moves nothing; a rank directory of no rank of
    # order.tsv, or beside its source's key, moves nothing and writes no order.tsv
    old_tsv = 'rank\tpath\n0\ta.mojo\n1\tb.mojo\n2\tc/d.mojo\n'
    new_tsv = 'rank\tpath\n0\tb.mojo\n1\ta.mojo\n2\tc/d.mojo\n'

    def rank_state(st: pathlib.Path) -> None:
        for r, w in (('0', 'a.mojo'), ('1', 'b.mojo'), ('2', 'c/d.mojo')):
            (st / 'out' / r).mkdir(parents=True)
            (st / 'out' / r / 'compile.log').write_text(w)
        (st / 'order.tsv').write_text(old_tsv)

    def layout(st: pathlib.Path) -> dict[str, str]:
        return {str(f.relative_to(st)): f.read_text() for f in sorted(st.rglob('*'))
                if f.is_file()}
    with tempfile.TemporaryDirectory() as d:
        ends = []
        for stop in ('none', 'first', 'write'):
            st = pathlib.Path(d) / stop
            rank_state(st)
            if stop == 'first':
                (st / 'out' / '0').rename(st / 'out' / out_key('a.mojo'))
            elif stop == 'write':
                migrate(st / 'out', {'a.mojo': '0', 'b.mojo': '1', 'c/d.mojo': '2'})
            check(f'publish: stopped at {stop}', publish(st, new_tsv), {'none': 3, 'first': 2,
                                                                         'write': 0}[stop])
            ends.append(layout(st))
        check('publish: the keyed state', ends[0], {
            'order.tsv': new_tsv, 'out/a.mojo/compile.log': 'a.mojo',
            'out/b.mojo/compile.log': 'b.mojo', 'out/c%2Fd.mojo/compile.log': 'c/d.mojo'})
        check('publish: a stopped migration rerun', ends[1:], [ends[0], ends[0]])
        st = pathlib.Path(d) / 'none'
        check('publish: a reorder moves nothing', (publish(st, old_tsv), layout(st)),
              (0, dict(ends[0], **{'order.tsv': old_tsv})))
        check('migrated: keep and table read the keyed layout only',
              (migrated(st, 'keep'), migrated(pathlib.Path(d) / 'x', 'table'),
               migrated(pathlib.Path(d) / 'first', 'keep') is None), (None, None, True))
        for name, w in (('stray', '7'), ('beside', '0')):
            st = pathlib.Path(d) / name
            rank_state(st)
            (st / 'out' / ('7' if name == 'stray' else out_key('a.mojo'))).mkdir()
            before = layout(st)
            check(f'publish: refused, {name}', (publish(st, new_tsv), layout(st),
                                                 migrated(st, 'keep') is not None),
                  (None, before, True))
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        # a state whose `out` links another state's: order and compile refuse it, writing nothing
        st = o / 'copy'
        st.mkdir()
        (st / 'out').symlink_to(o)
        check('linked_out', linked_out(st) is not None and linked_out(o) is None, True)
        check('compile: a linked out', cmd_compile(o, st, 'm.sh', 9, '0'), 1)
        check('order: a linked out', (cmd_order(o, st), (st / 'order.tsv').exists()), (1, False))
        # order.tsv's `# read` lines (`READ_LINE`, `read_entries`): each file order read with the
        # SHA-256 of its bytes and its absolute name, the test file, the library module its import
        # reaches (from `lib`), a module path the import looked for and found absent (`-`), and a
        # universe module file (keep reads those: absent here); the format line read back
        t, lb = o / 'tree', o / 'lib'
        a, m = 'max/kernels/test/gpu/a.mojo', 'max/kernels/src/nn/m.mojo'
        for root, path, text in (
                (t, a, 'from nn.m import f, S\n\ndef main():\n    f()\n    var s = S()\n'),
                (lb, m, 'def f():\n    pass\n\nstruct S:\n    def __init__(out self):\n'
                 '        pass\n')):
            (root / path).parent.mkdir(parents=True)
            (root / path).write_text(text)
        with contextlib.redirect_stdout(io.StringIO()) as said:
            code = cmd_order(t, o / 'rd', lb)
        # the summary names each unresolved kind, a struct's constructor call its own (`struct`)
        check('order: the summary\'s unresolved calls by each kind',
              re.search(r'unresolved \(([^)]*)\)', said.getvalue()).group(1),
              'method 0, outside 0, overloaded 0, local 0, alias 0, twice 0, branch 0, struct 1, '
              'module 0, other 0')
        text = (o / 'rd' / 'order.tsv').read_text()
        got = {p: (d, f) for p, d, f in read_entries(text)}
        u = universe_rows(UNIVERSE.read_text())[0][0]
        check('order: the files it read, with their digests', (
            code, got.get(a), got.get(m), got.get('max/kernels/test/gpu/nn/m.mojo'),
            got.get(u, ('', ''))[0], order_refused(text, universe_commit(UNIVERSE.read_text()))),
            (0, (file_digest(t / a), str(t / a)), (file_digest(lb / m), str(lb / m)),
             ('-', str(t / 'max/kernels/test/gpu/nn/m.mojo')), '-', None))
    # the compile step's command line passes the test's own directory to `mojo build -I`
    check('compile_cmd', compile_cmd('m.sh', pathlib.Path('/s/out/3'),
                                     pathlib.Path('/e/max/kernels/test/gpu/a/t2.mojo'), 'sm_80',
                                     '48-55'),
          ['taskset', '-c', '48-55', '/usr/bin/time', '-v', 'm.sh', '/s/out/3',
           '/e/max/kernels/test/gpu/a/t2.mojo', 'sm_80', '-I', '/e/max/kernels/test/gpu/a'])
    return {}


def part_producer(env: dict) -> dict:
    """The order step's code revision (`producer`) covers the rows' decisions (sweep_order.py),
    in copies of the producer's files and safe_sweep.py: a test directory dropped from `DIRS`, or
    each file's `reaches` entries reordered, moves it, and an order.tsv the code before either
    change wrote is refused by the code after it (`format_refused`, as the witness step's process
    takes it), and an edit of a compile target's rule (`ARCH_RULES`) moves it; the controls: a
    message of safe_sweep.py's `cmd_order` changed moves nothing, an
    unchanged copy is at the running revision and its order.tsv accepted; the witness step's
    snapshot holds the producer's files (`sweep_witness.manifest`), at the running revision."""
    check, o = env['check'], env['o'] / 'producer'
    files = {**producer_files(CODE), **{f: (CODE / f).read_bytes() for f in (
        'scripts/sweep_order.py', 'scripts/safe_sweep.py', 'scripts/sweep_proc.py')}}

    def copy(name: str, path: str | None = None, old: str = '', new: str = '') -> tuple:
        root = o / name
        for f, b in files.items():
            (root / f).parent.mkdir(parents=True, exist_ok=True)
            (root / f).write_bytes(b)
        if path is None:
            return root, 0
        t = (root / path).read_text()
        (root / path).write_text(t.replace(old, new))
        return root, t.count(old)
    base, _ = copy('base')
    changed = [copy('dirs', 'scripts/sweep_order.py',
                    "DIRS = ['max/kernels/test/gpu', 'max/examples']",
                    "DIRS = ['max/kernels/test/gpu']"),
               copy('reach', 'scripts/sweep_order.py',
                    'order_cells({p: reached(g, p, fns, lines) for p in files})',
                    'order_cells({p: reached(g, p, fns, lines)[::-1] for p in files})'),
               copy('message', 'scripts/safe_sweep.py', "; order.tsv not written')",
                    "; nothing written')"),
               copy('arch', 'scripts/sweep_proc.py', "rtx5090', re.I), 'sm_100a')",
                    "rtx5090|h200', re.I), 'sm_100a')")]
    check('producer: a directory dropped from DIRS, the reaches reordered, a rule of the compile '
          'target (sweep_proc.py\'s ARCH_RULES, the arch column): moved; a message of cmd_order: '
          'not moved; an unchanged copy at the running revision',
          [[n for _, n in changed], [producer(r) != producer() for r, _ in changed],
           producer(base) == producer()],
          [[1, 1, 2, 1], [True, True, False, True], True])
    u = 'a' * 40

    def text(rev: str) -> str:
        return f'rank\tpath\n# reaches: x\n{order_line(u, rev)}\n0\ta.mojo\n'
    old = [producer(r) for r, _ in changed[:2]]
    check('format_refused: the order.tsv of the code before the change, at the code after it '
          '(the dropped directory, the reordered reaches): refused; the control, the unchanged '
          'copy\'s: accepted',
          [format_refused(text(r)) for r in old] + [format_refused(text(producer(base)))],
          [f'order.tsv\'s graph was written by the order step\'s code at {r}, the running code '
           f'is at {producer()}: {RUN_ORDER}' for r in old] + [None])
    snap = o / 'snap'
    snap.mkdir()
    held = sweep_witness.manifest(CODE, snap)
    check('manifest: the witness step\'s snapshot holds the producer\'s files, at the running '
          'revision',
          [sorted(set(producer_files(CODE)) - set(held)), producer(snap) == producer()],
          [[], True])
    return {}
