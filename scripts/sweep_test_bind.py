"""The self-test's checks of what the witness step binds a launch to and what a cached row rests
on (sweep_witness.py, sweep_graph.py): a statement after a `;` or a compound header's colon read
as one of its own (`statement_view`), a may-edge to another known definition line set apart
(`selected`), a cached row refused as a fresh read refuses it (`moved`), the reader's
revision over every file the snapshot holds and runs (`manifest`, `reader`) and each wrapper a
test reaches a kernel through read with its own path's certainty (`reached`, `witness_row`,
`format_refused`) and each launch bound to a definition through the imports and re-exports
(`denotes`, `Checked`), and the names the reader recognizes read only where they are the
pinned ones (`shadowed`, `pinned_name`), and a check's compiled closure and its snapshot
(sweep_closure.py's `built`, `snapshot_check`). Parts as safe_sweep_test.py's docstring says."""
import hashlib
import pathlib
import re
import shutil
import subprocess
import tempfile

import sweep_closure
import sweep_credit
import sweep_graph
import sweep_proofs as P
import sweep_scope
import sweep_test_witness as T
import sweep_witness as W

H = 'from max.gpu.host import DeviceContext, DeviceBuffer\n'
# a launch at block `n`, `n` bound at 4 before the lines a case puts between
MAIN = H + 'def main():\n    with DeviceContext() as ctx:\n        var n = 4\n'
LAUNCH = ('        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)\n')


def res(text: str, fn: str = 'k', callers: tuple = (), names: tuple = T.LAYOUT) -> str:
    """`witness_of` of `text` as t.mojo, the layout names `names` imported from their pinned
    stand-ins (`T.laid`), or its `Unresolved` reason."""
    return T.laid(text, fn, 't.mojo', callers, names)


def part_statements(env: dict) -> dict:
    """`witness_of` on statements after a `;` and after a compound header's colon (a reference,
    a write, a binding, a rebinding; a header after `comptime`, one across lines, a case
    pattern), each against its control on lines of their own or of an unrelated name;
    `selected` on a may-edge to another known line of the name and to an unknown one."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    ok = 'grid 1 1 1; block 4 1 1; buf 4 8'
    ref = ('unresolved: n (written after the binding that reaches its use, at t.mojo:{}: a '
           'reference to it (`ref r = n`, an alias the step does not follow): the step does not '
           'follow writes)')
    check('statements: `var unused = 0; ref r = n` then `r += 4` (a reference after a `;`); the '
          'controls, the reference on its own line, a reference to an unrelated name after a `;`',
          [res(MAIN + '        var unused = 0; ref r = n\n        r += 4\n' + LAUNCH),
           res(MAIN + '        var unused = 0\n        ref r = n\n        r += 4\n' + LAUNCH),
           res(MAIN + '        var m = 1; ref r = m\n        r += 4\n' + LAUNCH)],
          [ref.format(5), ref.format(6), ok])
    check('statements: `if True: ref r = n` (a reference after a compound header\'s colon); '
          '`var unused = 0; n += 4` (a write after a `;`); the control, a `;` inside a string '
          'and brackets',
          [res(MAIN + '        if True: ref r = n\n        r += 4\n' + LAUNCH),
           res(MAIN + '        var unused = 0; n += 4\n' + LAUNCH),
           res(MAIN + '        print("a; ref r = n", (1, 2))\n' + LAUNCH)],
          [ref.format(5),
           'unresolved: n (written after the binding that reaches its use, at t.mojo:5: n += 4: '
           'the step does not follow writes)', ok])
    check('statements: `var unused = 0; var n = 8` (a second binding after a `;`); `var u = 0; '
          'n = 8` (an assignment after a `;`, a second binding of `n`); the control, `var unused '
          '= 0; var m = 8`',
          [res(MAIN + '        var unused = 0; var n = 8\n' + LAUNCH),
           res(MAIN + '        var u = 0; n = 8\n' + LAUNCH),
           res(MAIN + '        var unused = 0; var m = 8\n' + LAUNCH)],
          ['unresolved: n (bound 2 times in the scopes that reach its use in t.mojo)'] * 2 +
          [ok])
    check('statements: `comptime if True: ref r = n; r += 4` (a reference after a prefixed '
          'header\'s colon); `if (True and\\n True): ref r = n` then `r += 4` (after the colon of '
          'a header across lines); a write in the suite of such a header, `case .Some(n):` (a '
          'name a case pattern binds); the controls, the same headers with no statement after '
          'the colon and an unrelated name in the suite',
          [res(MAIN + '        comptime if True: ref r = n; r += 4\n' + LAUNCH),
           res(MAIN + '        if (True and\n                True): ref r = n\n        r += 4\n'
               + LAUNCH),
           res(MAIN + '        comptime if (True and\n                True):\n'
               '            n += 4\n' + LAUNCH),
           res(MAIN + '        match o:\n            case .Some(n):\n                pass\n'
               + LAUNCH),
           res(MAIN + '        comptime if True:\n            var m = 1; ref r = m\n' + LAUNCH),
           res(MAIN + '        if (True and\n                True):\n            var m = 1\n'
               '            m += 4\n' + LAUNCH)],
          [ref.format(5), ref.format(6),
           'unresolved: n (written after the binding that reaches its use, at t.mojo:7: n += 4: '
           'the step does not follow writes)',
           'unresolved: n (written after the binding that reaches its use, at t.mojo:6: a name '
           'a case pattern binds (`case .Some(n):`, a binding the step does not read): the step '
           'does not follow writes)', ok, ok])
    two = 'k@lib/k.mojo:10<lib/w.mojo:run,k@lib/k.mojo:{}?<lib/v.mojo:other'
    check('selected: a may-edge to k at line 20 beside a must-edge to k at line 10 (the row at '
          '10: resolved, the may-edge reaches another definition); the unknown line `:-` and '
          'the row\'s own line through the may-edge (refused)',
          [W.selected(two.format(20), 'k', 'lib/k.mojo', '10'),
           W.selected(two.format('-'), 'k', 'lib/k.mojo', '10'),
           W.selected(two.format(10), 'k', 'lib/k.mojo', '10')],
          [(['lib/w.mojo:run'], None),
           (['lib/w.mojo:run'], 'order.tsv\'s entry k@lib/k.mojo:-?<lib/v.mojo:other may reach '
            'the definition of k at lib/k.mojo:10 (through a may-edge): the step does not read '
            'which it reaches'),
           (['lib/w.mojo:run'], 'order.tsv\'s entry k@lib/k.mojo:10?<lib/v.mojo:other may reach '
            'the definition of k at lib/k.mojo:10 (through a may-edge): the step does not read '
            'which it reaches')])
    return {}


def part_cached(env: dict) -> dict:
    """`moved` on a cached proved row after a may-edge is added to its `reaches` cell with the
    wrapper files unchanged (refused, as a fresh read refuses it); the control, the cell as
    checked. `moved` on a row that read a module candidate as no file (`pkg.mojo=-`, order.tsv
    recording none of it): kept while there is still no file where it would be (`located`), moved
    once there is one, or order.tsv records a digest of it, or where it would be is not known.
    `reader` over the manifest: a change to sweep_run.py alone (the process's program), to
    sweep_deps.py alone, to sweep_files.py alone, to sweep_graph.py, sweep_credit.py and
    sweep_proofs.py alone and to a module one of them imports moves it; a file outside the manifest
    does not."""
    check, o = env['check'], env['o'] / 'bind'
    (o / 'theorems').mkdir(parents=True)
    th = b'theorem'
    dth = W.hashlib.sha256(th).hexdigest()
    (o / 'theorems' / f'{dth}.lean').write_bytes(th)
    kept = {('s1', 'k1'): {'source': 't.mojo', 'function': 'k', 'path': 'lib/k.mojo',
                           'line': '10'}}
    reads = {'t.mojo': 'a' * 64, 'lib/w.mojo': 'b' * 64, 'lib/k.mojo': 'c' * 64}
    row = dict(zip(W.PROOF_COLS, [
        'a.ll', 's1', 'k1', 'r1', 'R', 't.mojo;k;lib/k.mojo;10',
        ','.join(f'{p}={d}' for p, d in reads.items()), 'lib/w.mojo',
        f'lib/w.mojo={"b" * 64},t.mojo={"a" * 64}', W.sha('w'), 'c', 'o',
        'proved', '', dth, '1', '1', '1', 'k']))
    was = P.closure, P.oleans, P.checker
    P.closure, P.oleans, P.checker = ((lambda r, t: 'c'), (lambda r, t, run=None: 'o'),
                                      (lambda r, run: 'k'))
    try:
        c0 = 'k@lib/k.mojo:10<lib/w.mojo:run'
        got = [[W.via_of({'t.mojo': c}, kept[('s1', 'k1')]),
                W.moved(o, o, row, reads, {('s1', 'k1'): 'w'}, kept, 'R', {'t.mojo': c})]
               for c in (c0 + ',k@lib/k.mojo:10?<lib/w.mojo:other', c0)]
        absent, at = dict(row, reads=row['reads'] + ',pkg.mojo=-'), o / 'src'
        where = W.located(f'# read\tmax/kernels/src/x.mojo\t-\t{o}/lib/max/kernels/src/x.mojo\n',
                          at)

        def replay(rs=reads, w=where):
            return W.moved(o, o, absent, rs, {('s1', 'k1'): 'w'}, kept, 'R', {'t.mojo': c0},
                           None, w)
        gone = [replay(), replay({**reads, 'pkg.mojo': '-'}), replay({**reads, 'pkg.mojo': 'd'}),
                replay(w=None), [where('max/kernels/src/y.mojo'), where('pkg.mojo')]]
        at.mkdir()
        (at / 'pkg.mojo').write_text('x')
        gone += [replay(), replay({**reads, 'pkg.mojo': '-'})]
        # two orders whose cells differ only in whether the definition's file holds a function on
        # the chain (`>lib/k.mojo`): the same wrappers (`via`), another set of files whose
        # launches the witness reads (`launch_set`)
        c1 = c0 + '>lib/k.mojo'
        rows = {c: dict(row, selected=W.selected_cell({'t.mojo': c}, kept[('s1', 'k1')], reads))
                for c in (c0, c1)}
        on = [[W.via_of({'t.mojo': c}, kept[('s1', 'k1')]), rows[c]['selected']] for c in rows]
        swap = [W.moved(o, o, rows[a], reads, {('s1', 'k1'): 'w'}, kept, 'R', {'t.mojo': b})
                for a, b in ((c0, c1), (c1, c0), (c0, c0), (c1, c1))]
    finally:
        P.closure, P.oleans, P.checker = was
    sel = 'order.tsv selects the files {} for the launches of the row now (the `reaches` cell of ' \
        't.mojo and the `# read` records), the witness read those of {}'
    s0, s1 = f'lib/w.mojo={"b" * 64},t.mojo={"a" * 64}', \
        f'lib/k.mojo={"c" * 64},lib/w.mojo={"b" * 64},t.mojo={"a" * 64}'
    check('moved: a row read under one of two orders.tsv cells that differ only in whether the '
          'definition\'s file is among the files whose launches are read (the same wrappers), '
          'replayed under the other: refused, the two sets named; the controls, each replayed '
          'under its own cell',
          [on, swap], [[['lib/w.mojo', s0], ['lib/w.mojo', s1]],
                       [sel.format(s1, s0), sel.format(s0, s1), None, None]])
    check('moved: a may-edge to the row\'s definition added to the cached row\'s `reaches` cell, '
          'its wrapper file the one read (the wrapper files unchanged): refused, as a fresh read '
          'refuses it; the control, the cell as checked',
          got, [['lib/w.mojo', 'order.tsv\'s `reaches` cell of t.mojo now leaves the row '
                 'unresolved (order.tsv\'s entry k@lib/k.mojo:10?<lib/w.mojo:other may reach the '
                 'definition of k at lib/k.mojo:10 (through a may-edge): the step does not read '
                 'which it reaches)'], ['lib/w.mojo', None]])
    check('moved: a module candidate the witness read as no file (`pkg.mojo=-`) that order.tsv '
          'records nothing of, and one it records as no file: kept while there is still no file '
          'there; order.tsv recording a digest of it, the step not knowing where it would be, a '
          'file there now (order.tsv recording nothing of it, or no file): moved; `located` over '
          'order.tsv\'s library and the source tree',
          gone, [None, None, 'pkg.mojo: order.tsv records d, the witness read no file there',
                 'pkg.mojo: the witness read no file there, and the step does not know where it '
                 'would be', [o / 'lib' / 'max/kernels/src/y.mojo', at / 'pkg.mojo'],
                 'pkg.mojo: the witness read no file there, and there is one now',
                 'pkg.mojo: the witness read no file there, and there is one now'])
    root = o / 'root'
    files = {f: f'# {f}\n' for f in ('scripts/sweep_run.py', *W.READER_FILES)}
    files['scripts/sweep_graph.py'] += 'from kernel_universe import x\n'
    files.update({'scripts/kernel_universe.py': '# imported\n', 'scripts/other.py': '# not\n',
                  'scripts/SafeSweep.lean': '-- gen\n', 'lean-toolchain': 'v\n',
                  'lake-manifest.json': '{}\n'})
    for f, t in files.items():
        (root / f).parent.mkdir(parents=True, exist_ok=True)
        (root / f).write_text(t)
    r0, got = W.reader(root), []
    for f in ('scripts/sweep_run.py', 'scripts/sweep_deps.py', 'scripts/sweep_files.py',
              'scripts/sweep_graph.py', 'scripts/sweep_credit.py', 'scripts/sweep_proofs.py',
              'scripts/kernel_universe.py', 'scripts/other.py'):
        (root / f).write_text(files[f] + '# changed\n')
        got.append(W.reader(root) != r0)
        (root / f).write_text(files[f])
    snap = o / 'snap'
    snap.mkdir()
    check('reader: a change to sweep_run.py alone (the process\'s program, which picks the '
          'compile evidence\'s check), sweep_deps.py alone, sweep_files.py alone, sweep_graph.py, '
          'sweep_credit.py, sweep_proofs.py, a module one imports moves the revision; the control, '
          'a file outside the manifest; the manifest the snapshot holds, its revision the same',
          [got, W.manifest(root, snap), W.reader(snap) == r0, W.reader(root) == r0],
          [[True, True, True, True, True, True, True, False],
           sorted({'lake-manifest.json', 'lean-toolchain', 'scripts/SafeSweep.lean',
                   'scripts/kernel_universe.py', 'scripts/sweep_run.py', *W.READER_FILES}),
           True, True])
    return {}


KL, TG = 'max/kernels/src/lin/', 'max/kernels/test/gpu/x/'
KERN = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
# a wrapper `f` of lin/kern.mojo's `k`, launching it at block `b`
WRAP = ('from max.gpu.host import DeviceContext\nfrom lin.kern import k\n\n'
        'def {f}(ctx: DeviceContext):\n'
        '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
        '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim={b})\n')


def wrapped(o: pathlib.Path, tree: dict[str, str]) -> list:
    """`reached` of the test t.mojo of `tree` (written under `o`) for lin/kern.mojo's `k` at line
    1, then `witness_row` of its row through the wrappers that cell selects."""
    g = sweep_graph.Graph(pathlib.Path('/nonexistent'), files=tree)
    cell = ','.join(sweep_graph.reached(g, TG + 't.mojo', {(KL + 'kern.mojo', 'k')},
                                          {(KL + 'kern.mojo', 'k'): {1}}))
    for p, t in tree.items():
        (o / p).parent.mkdir(parents=True, exist_ok=True)
        (o / p).write_text(t)
    row = {'source': TG + 't.mojo', 'function': 'k', 'path': KL + 'kern.mojo', 'line': '1'}
    return [cell, W.witness_row(o, None, 'max/kernels/src', row,
                                {p: W.sha(t) for p, t in tree.items()},
                                W.wrappers(cell, 'k', KL + 'kern.mojo', '1'), cell)[0]]


def part_wrappers(env: dict) -> dict:
    """`reached` and `witness_row` through each wrapper a test reaches a kernel through: two
    wrappers in two files at blocks 4 and 8 (each its own entry, the launches disagreeing:
    unresolved, both named); one wrapper and two at one block (the controls); a shorter may-path
    through one wrapper beside a must-path through another (no entry inherits the other's must:
    unresolved); every function of another file on a chain through a wrapper to a launch read
    (`Graph.walk`, `reached`'s `>` after the wrapper, `selected`): a wrapper launching k at 4 that
    calls another file's function launching it at 8 (unresolved, both named), a chain three deep
    whose innermost function alone launches (its witness), a function on a may-chain beside a
    must-chain through one wrapper (`?` after it; read, agreeing), the controls, a nested launch
    agreeing and an uncalled file's launch (not read); a launch and a call of a launcher in the
    definition's file on no chain from the test (read: a call the graph does not follow may reach
    them), and the test passing that file's launcher to a function of no file read (unresolved;
    the control, vector_addition's shape); each call of a launcher's name resolved
    where it is written (`Src.sites`: a struct method of that name beside the call, the method
    called on a receiver of the struct, one of a type not read); an alias's target resolved in
    the alias's scope (`alias_chain`); an import after a `;` binding in its function
    (`Graph.imports_of`); `format_refused` refusing the order.tsv of an older resolver (another
    producer revision, format 5, none), before any cell is read. Every test here calls
    `DeviceContext()`, a call the graph does not resolve, so the launches of each file of its
    import closure are read too (`import_closure`): where the test imports the other launcher, the
    cell is the resolution checked and the row is unresolved (the launches differing)."""
    check, o = env['check'], env['o'] / 'wrappers'
    W.use_pinned(T.fixture_table())
    test = ('from max.gpu.host import DeviceContext\nfrom lin.wa import run_a\n'
            'from lin.wb import run_b\n\ndef main():\n    var ctx = DeviceContext()\n'
            '    run_a(ctx)\n    run_b(ctx)\n')
    tree = {KL + 'kern.mojo': KERN, KL + 'wa.mojo': WRAP.format(f='run_a', b=4),
            KL + 'wb.mojo': WRAP.format(f='run_b', b=8), TG + 't.mojo': test}
    one = {**tree, TG + 't.mojo': test.replace('from lin.wb import run_b\n', '').replace(
        '    run_b(ctx)\n', '')}
    same = {**tree, KL + 'wb.mojo': WRAP.format(f='run_b', b=4)}
    e = f'k@{KL}kern.mojo:1<{KL}w{{}}.mojo:run_{{}}:4'
    check('wrappers: two wrappers in two files launching k at 4 and 8 (each its own entry: '
          'unresolved, both named); the controls, one wrapper, two at one block',
          [wrapped(o / 'two', tree), wrapped(o / 'one', one), wrapped(o / 'same', same)],
          [[e.format('a', 'a') + ',' + e.format('b', 'b'),
            f'unresolved: the launch of k in {KL}wa.mojo gives `grid 1 1 1; block 4 1 1; buf 4 '
            f'8` and the one in {KL}wb.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the step '
            'credits one launch only when every file read that launches it agrees'],
           [e.format('a', 'a'), 'grid 1 1 1; block 4 1 1; buf 4 8'],
           [e.format('a', 'a') + ',' + e.format('b', 'b'), 'grid 1 1 1; block 4 1 1; buf 4 8']])
    # a call of an alias whose value is a conditional of the two wrappers (`alias_at`'s None):
    # no definite edge to run_a, so no entry, the row unresolved; parentheses are not read, a
    # parenthesized name the same; the control, the alias of run_a alone (its entry, block 4;
    # wb.mojo, imported and launching k at 8 off the chain, read all the same since main's
    # `DeviceContext()` is a call the graph does not resolve: `import_closure`, the launches
    # differing)
    pick = ('from max.gpu.host import DeviceContext\nfrom lin.wa import run_a\n'
            'from lin.wb import run_b\ncomptime flag = True\ncomptime choose = {}\n\n'
            'def main():\n    var ctx = DeviceContext()\n    choose(ctx)\n')
    # no entry of the cell: no chain from main reaches a launch of k (`chain_files`)
    none = (f'unresolved: no chain of calls from the entry of {TG}t.mojo (main) reaches a launch '
            f'of k at {KL}kern.mojo:1 (order.tsv\'s `reaches` and `own` cells): no launch read is '
            'its witness')
    check('wrappers: a call through an alias of a conditional of two wrappers, of a parenthesized '
          'name\'s conditional, of a parenthesized name (no entry: unresolved); the control, its '
          'entry wa\'s alone (the imported wb read: the launches differing)',
          [wrapped(o / f'pick{i}', {**tree, TG + 't.mojo': pick.format(x)}) for i, x in enumerate(
              ('run_a if flag else run_b', '(run_a) if flag else run_b', '(run_a)', 'run_a'))],
          [['', none]] * 3 + [[e.format('a', 'a'), (
              f'unresolved: the launch of k in {KL}wa.mojo gives `grid 1 1 1; block 4 1 1; buf 4 '
              f'8` and the one in {KL}wb.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the step '
              'credits one launch only when every file read that launches it agrees')]])
    may = {**tree, KL + 'wa.mojo': WRAP.format(f='over', b=4).replace(
        'ctx: DeviceContext', 'n: Int') + '\ndef over(n: Float32):\n    pass\n',
        KL + 'wb.mojo': WRAP.format(f='mid', b=4) + '\ndef run_b(ctx: DeviceContext):\n'
        '    mid(ctx)\n',
        TG + 't.mojo': test.replace('run_a', 'over').replace('over(ctx)', 'over(1)')}
    check('wrappers: a shorter may-path through wa.over (two overloads bind `over(1)`) beside a '
          'must-path through wb.run_b: the may-path\'s entry keeps its `?` (unresolved), the '
          'must-path\'s has none',
          wrapped(o / 'may', may),
          [f'k@{KL}kern.mojo:1<{KL}wb.mojo:run_b:8,k@{KL}kern.mojo:1?<{KL}wa.mojo:over:4',
           f'unresolved: order.tsv\'s entry k@{KL}kern.mojo:1?<{KL}wa.mojo:over:4 may reach the '
           f'definition of k at {KL}kern.mojo:1 (through a may-edge): the step does not read '
           'which it reaches'])
    entry = ('from max.gpu.host import DeviceContext\nfrom lin.wa import entry\n\n'
             'def main():\n    var ctx = DeviceContext()\n    entry(ctx)\n')
    nest = WRAP.format(f='entry', b=4).replace(
        'from lin.kern import k\n', 'from lin.kern import k\nfrom lin.wb import inner\n') + \
        '    inner(ctx)\n'
    nested = {KL + 'kern.mojo': KERN, KL + 'wa.mojo': nest, TG + 't.mojo': entry,
              KL + 'wb.mojo': WRAP.format(f='inner', b=8)}
    deep = {**nested, KL + 'wa.mojo': 'from max.gpu.host import DeviceContext\nfrom lin.wm '
            'import mid\n\ndef entry(ctx: DeviceContext):\n    mid(ctx)\n',
            KL + 'wm.mojo': 'from max.gpu.host import DeviceContext\nfrom lin.wb import inner\n'
            '\ndef mid(ctx: DeviceContext):\n    inner(ctx)\n'}
    may = {**deep, KL + 'wa.mojo': 'from max.gpu.host import DeviceContext\nfrom lin.wm import '
           'mid\nfrom lin.wo import over\n\ndef entry(ctx: DeviceContext):\n    mid(ctx)\n'
           '    over(ctx)\n', KL + 'wo.mojo': WRAP.format(f='over', b=8) +
           '\ndef over(n: DeviceContext):\n    pass\n'}
    side = {**deep, KL + 'wx.mojo': WRAP.format(f='other', b=4)}
    wa, wb, wm = f'{KL}wa.mojo:entry:', f'{KL}wb.mojo', f'{KL}wm.mojo'
    check('wrappers: every function of another file on a chain to a launch read: wa.entry '
          'launching k at 4 and calling wb.inner, which launches it at 8 (unresolved, both '
          'named); entry -> wm.mid -> wb.inner, the innermost alone launching (its witness); '
          'wo.over on a may-chain (two overloads bind `over(ctx)`) beside that must-chain (its '
          'file named, read: agreeing); the controls, wb.inner at 4, an uncalled wx.other at 4; '
          'each chain names the files only',
          [wrapped(o / 'nested', nested), wrapped(o / 'deep', deep), wrapped(o / 'maychain', may),
           wrapped(o / 'agree', {**nested, KL + 'wb.mojo': WRAP.format(f='inner', b=4)}),
           wrapped(o / 'side', side)],
          [[f'k@{KL}kern.mojo:1<{wa}5>{wb}',
            f'unresolved: the launch of k in {KL}wa.mojo gives `grid 1 1 1; block 4 1 1; buf 4 '
            f'8` and the one in {KL}wb.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the step '
            'credits one launch only when every file read that launches it agrees'],
           [f'k@{KL}kern.mojo:1<{wa}4>{wb}>{wm}', ok8 := 'grid 1 1 1; block 8 1 1; buf 4 8'],
           [f'k@{KL}kern.mojo:1<{wa}5>{wb}>{wm}>{KL}wo.mojo', ok8],
           [f'k@{KL}kern.mojo:1<{wa}5>{wb}', 'grid 1 1 1; block 4 1 1; buf 4 8'],
           [f'k@{KL}kern.mojo:1<{wa}4>{wb}>{wm}', ok8]])
    # a launch, or a call of a launcher, in a file read that is on no chain from the test (the
    # definition's file, whose bench the test does not call): read all the same, since a call
    # the graph does not follow may reach it (the launches differing: unresolved); the controls,
    # the test calling bench too
    bench = KERN + ('from max.gpu.host import DeviceContext\n\ndef bench(ctx: DeviceContext):\n'
                    '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
                    '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=8)\n')
    lone = {KL + 'kern.mojo': bench, KL + 'wa.mojo': WRAP.format(f='run_a', b=4),
            TG + 't.mojo': one[TG + 't.mojo']}
    both = one[TG + 't.mojo'].replace('run_a\n\n', 'run_a\nfrom lin.kern import bench\n\n') + \
        '    bench(ctx)\n'
    per = {KL + 'kern.mojo': KERN + 'from max.gpu.host import DeviceContext\nfrom lin.wa import '
           'run_a\n\ndef bench(ctx: DeviceContext):\n    run_a(ctx, 8)\n',
           KL + 'wa.mojo': WRAP.format(f='run_a', b='n').replace(
               'ctx: DeviceContext)', 'ctx: DeviceContext, n: Int)'),
           TG + 't.mojo': one[TG + 't.mojo'].replace('run_a(ctx)', 'run_a(ctx, 4)')}
    ka, kb = f'k@{KL}kern.mojo:1<{KL}wa.mojo:run_a:4', f'k@{KL}kern.mojo:1<{KL}kern.mojo:bench:'
    differ = (f'unresolved: the launch of k in {KL}wa.mojo gives `grid 1 1 1; block 4 1 1; buf 4 '
              f'8` and the one in {KL}kern.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the '
              'step credits one launch only when every file read that launches it agrees')
    two = (f'unresolved: no enqueue_function of k in {TG}t.mojo; 2 different launches of k in '
           f'{KL}wa.mojo and its calls (the launch at line 6)')
    check('wrappers: the definition\'s file, on no chain from the test, launching k at 8 in an '
          'uncalled bench beside the test\'s wa.run_a at 4: its launch read (unresolved, the '
          'launches differing); bench calling run_a(ctx, 8), the test run_a(ctx, 4): that call '
          'read (unresolved, two launches); the controls, the test calling bench too (the same)',
          [wrapped(o / 'offchain', lone), wrapped(o / 'offcall', per),
           wrapped(o / 'onchain', {**lone, TG + 't.mojo': both}),
           wrapped(o / 'oncall', {**per, TG + 't.mojo': both.replace('run_a(ctx)',
                                                                      'run_a(ctx, 4)')})],
          [[ka, differ], [ka, two], [kb + '5,' + ka, differ], [kb + f'6>{KL}wa.mojo,' + ka, two]])
    # the test launching k at grid 1 itself and passing the definition's file's launcher, which
    # launches it at grid 2, to `apply` of a module of no file (a call the graph does not follow:
    # the cell's entry is the test's own launch alone): unresolved, with the launcher taking the
    # buffer (its parameter bound at no call) and making its own (the launches differing); the
    # control, vector_addition's shape, the definition's file holding the kernel alone
    cb = ('from max.gpu.host import DeviceContext\nfrom lin.kern import k, launcher\n'
          'from other import apply\n\ndef main():\n    var ctx = DeviceContext()\n'
          '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
          '    apply(launcher, ctx, buf)\n')
    lb = KERN + ('from max.gpu.host import DeviceContext\n\n'
                 'def launcher(ctx: DeviceContext, buf: DeviceBuffer[DType.float32]):\n'
                 '    ctx.enqueue_function[k](buf, grid_dim=2, block_dim=4)\n')
    own = lb.replace('def launcher(ctx: DeviceContext, buf: DeviceBuffer[DType.float32]):\n',
                     'def launcher(ctx: DeviceContext):\n'
                     '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n')
    kt, g1 = f'k@{KL}kern.mojo:1<-', 'grid 1 1 1; block 4 1 1; buf 4 8'
    check('wrappers: the test launching k at grid 1 and passing the definition\'s file\'s '
          'launcher (grid 2) to a function of no file read: unresolved, the launcher taking the '
          'buffer (its parameter bound at no call) or making its own (the launches differing); '
          'the control, the definition\'s file holding k alone (the test\'s witness)',
          [wrapped(o / f'cb{i}', {KL + 'kern.mojo': x, TG + 't.mojo': cb})
           for i, x in enumerate((lb, own))] +
          [wrapped(o / 'cb2', {KL + 'kern.mojo': KERN, TG + 't.mojo': cb.replace(
              'k, launcher', 'k').replace('    apply(launcher, ctx, buf)\n', '').replace(
              'from other import apply\n', '')})],
          [[kt, f'unresolved: buf (a parameter of launcher in {KL}kern.mojo: the argument of the '
            f'call that reaches the launch; at {TG}t.mojo:9: launcher used as a value (a call '
            'through it the step does not follow))'],
           [kt, f'unresolved: the launch of k in {TG}t.mojo gives `{g1}` and the one in '
            f'{KL}kern.mojo gives `grid 2 1 1; block 4 1 1; buf 4 8`: the step credits one '
            'launch only when every file read that launches it agrees'],
           [kt, g1]])
    # each call site of a launcher's name resolved where it is written: the test calls the
    # imported launch(ctx, 4) and wraps' wrap calls it at 8, beside a struct of its own with a
    # method `launch` (that file read, its call followed: different launches); the method called
    # on a receiver of that struct (`var o = Other()`, `self` in its own method: another
    # definition, skipped); on a parameter of a type the step does not read (unresolved, named);
    # the controls, the file without the struct, and wrap calling launch(ctx, 4) alone
    wl = ('from max.gpu.host import DeviceContext\nfrom lin.kern import k\n\n'
          'def launch(ctx: DeviceContext, n: Int):\n'
          '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)\n')
    st = ('struct Other:\n    def __init__(out self):\n        pass\n\n    def launch(self):\n'
          '        pass\n\n    def run(self):\n        self.launch()\n\n')
    head = 'from max.gpu.host import DeviceContext\nfrom lin.wl import launch\n\n'
    tw = {KL + 'kern.mojo': KERN, KL + 'wl.mojo': wl,
          TG + 't.mojo': head + 'from lin.ww import wrap\n\ndef main():\n    var ctx = '
          'DeviceContext()\n    launch(ctx, 4)\n    wrap(ctx)\n'}
    cases = [head + st + 'def wrap(ctx: DeviceContext):\n    launch(ctx, 8)\n',
             head + st + 'def wrap(ctx: DeviceContext):\n    var o = Other()\n    o.launch()\n'
             '    launch(ctx, 4)\n',
             head + st + 'def wrap(ctx: DeviceContext, o: Thing):\n    launch(ctx, 4)\n'
             '    o.launch()\n',
             head + 'def wrap(ctx: DeviceContext):\n    launch(ctx, 8)\n',
             head + st + 'def wrap(ctx: DeviceContext):\n    launch(ctx, 4)\n']
    ew = f'k@{KL}kern.mojo:1<{KL}wl.mojo:launch:4,k@{KL}kern.mojo:1<{KL}ww.mojo:wrap:{{}}>' \
        f'{KL}wl.mojo'
    two = (f'unresolved: no enqueue_function of k in {TG}t.mojo; 2 different launches of k in '
           f'{KL}wl.mojo and its calls (the launch at line 6)')
    ok4 = 'grid 1 1 1; block 4 1 1; buf 4 8'
    check('wrappers: each call of a launcher\'s name resolved at its site: a struct method '
          '`launch` beside the imported launch(ctx, 8) in the wrapper\'s file, the test calling '
          'launch(ctx, 4) (the file read: different launches, never 4); the method called on a '
          '`var o = Other()` and on `self` (another definition, skipped: 4); on a parameter of a '
          'type the step does not read (unresolved, the site named); the controls, no struct, '
          'and launch(ctx, 4) alone',
          [wrapped(o / f'site{i}', {**tw, KL + 'ww.mojo': c}) for i, c in enumerate(cases)],
          [[ew.format(14), two], [ew.format(14), ok4],
           [ew.format(14), 'unresolved: no enqueue_function of k in ' + TG + 't.mojo; n (a '
            f'parameter of launch in {KL}wl.mojo: the argument of the call that reaches the '
            f'launch; at {KL}ww.mojo:16: a qualified reference o.launch (a call the step does '
            'not resolve to a definition))'],
           [ew.format(4), two], [ew.format(14), ok4]])
    # an alias resolved where it is written (`alias_chain`): the module's `from lin.a import
    # launch` and `comptime chosen = launch`, main's own `from lin.b import launch` and its call
    # `chosen(ctx)` (the cell's entry a.launch, at 4; never b.launch at 8); the alias's right side
    # bound nowhere at the module (unresolved); a chain of two aliases (a.launch); the control,
    # no local import (a.launch's witness). Where main imports lin.b, b.mojo is of the test's
    # import closure, read since `DeviceContext()` is a call the graph does not resolve
    # (`import_closure`): its launch at 8 differs, so the row is unresolved, the cell the check
    ab = {KL + 'kern.mojo': KERN, KL + 'a.mojo': WRAP.format(f='launch', b=4),
          KL + 'b.mojo': WRAP.format(f='launch', b=8)}
    hd, mn = ('from max.gpu.host import DeviceContext\n', '\ndef main():\n    from lin.b import '
              'launch\n    var ctx = DeviceContext()\n    chosen(ctx)\n')
    ea = f'k@{KL}kern.mojo:1<{KL}a.mojo:launch:4'
    check('wrappers: an alias\'s target resolved in the alias\'s scope: `comptime chosen = '
          'launch` beside the module\'s import of lin.a.launch, main importing lin.b.launch and '
          'calling chosen (lin.a\'s, at 4); the target bound nowhere at the module (unresolved); a '
          'chain of two aliases; where main imports lin.b, b.mojo read as of the import closure '
          '(the launches differing); the control, no local import',
          [wrapped(o / f'alias{i}', {**ab, TG + 't.mojo': hd + x}) for i, x in enumerate((
              'from lin.a import launch\ncomptime chosen = launch\n' + mn,
              'comptime chosen = launch\n' + mn,
              'from lin.a import launch\ncomptime other = launch\ncomptime chosen = other\n' + mn,
              'from lin.a import launch\ncomptime chosen = launch\n' +
              mn.replace('    from lin.b import launch\n', '')))],
          [[ea, dab := (f'unresolved: the launch of k in {KL}a.mojo gives `{ok4}` and the one in '
                        f'{KL}b.mojo gives `grid 1 1 1; block 8 1 1; buf 4 8`: the step credits '
                        'one launch only when every file read that launches it agrees')],
           ['', none], [ea, dab], [ea, ok4]])
    # the order step's imports on logical statements (`Graph.imports_of`): main's `var ctx =
    # DeviceContext(); from lin.b import launch` beside the module's `from lin.a import launch`
    # calls b.launch (the cell's entry, at 8; never a's at 4); the control, the import on a line
    # of its own. a.mojo, of the import closure, is read too (`DeviceContext()` is not resolved):
    # its launch at 4 differs, so both rows are unresolved, the cell the check
    semi = hd + 'from lin.a import launch\n\ndef main():\n    var ctx = DeviceContext(); ' \
        'from lin.b import launch\n    launch(ctx)\n'
    eb = f'k@{KL}kern.mojo:1<{KL}b.mojo:launch:4'
    check('wrappers: an import after a `;` binds in its function: main\'s `var ctx = '
          'DeviceContext(); from lin.b import launch` beside the module\'s import of '
          'lin.a.launch (the cell\'s entry b\'s launch; a.mojo read as of the import closure, the '
          'launches differing); the control, the import on a line of its own',
          [wrapped(o / f'semi{i}', {**ab, TG + 't.mojo': x}) for i, x in enumerate((
              semi, semi.replace('; from', '\n    from')))],
          [[eb, f'unresolved: the launch of k in {KL}b.mojo gives `grid 1 1 1; block 8 1 1; buf 4 '
            f'8` and the one in {KL}a.mojo gives `{ok4}`: the step credits one launch only when '
            'every file read that launches it agrees']] * 2)
    # the reviewer's case of an order.tsv an older resolver wrote: its graph omits wb's entry (the
    # launch at 8), so its cell selects wa alone (block 4, the witness the stale state credited);
    # the witness step refuses it before reading a cell, its header naming another producer
    # revision, or of format 5 (none recorded), or with no format line; the control, the
    # order.tsv the running code writes, read (both wrappers selected: unresolved, above)
    fresh = wrapped(o / 'stale', tree)[0]
    stale = ','.join(x for x in fresh.split(',') if 'wb.mojo' not in x)
    five = f'# format 5: `reaches` lists ...; universe.tsv at modular/modular@{"0" * 40}.'

    def order_at(line: str, cell: str) -> str:
        return f'rank\tpath\treaches\n# reaches: x\n{line}\n0\t{TG}t.mojo\t{cell}\n'
    now = order_at(sweep_graph.order_line('0' * 40), fresh)
    check('format_refused: the reviewer\'s stale order.tsv (wb\'s entry missing) of another '
          'producer revision, of format 5, with no format line; the control, the running code\'s '
          '(both wrappers read)',
          [W.format_refused(order_at(sweep_graph.order_line('0' * 40, 'feedface' * 2), stale)),
           W.format_refused(order_at(five, stale)), W.format_refused('rank\tpath\n'),
           W.format_refused(now),
           W.wrappers(W.reach_cells(now)[TG + 't.mojo'], 'k', KL + 'kern.mojo', '1')],
          ['order.tsv\'s graph was written by the order step\'s code at feedfacefeedface, the '
           f'running code is at {W.producer()}: {sweep_graph.RUN_ORDER}',
           'order.tsv is of format 5, not 6 (format 6 records the revision of the code that '
           f'wrote its graph, no earlier one does): {sweep_graph.RUN_ORDER}',
           f'order.tsv has no format line: {sweep_graph.RUN_ORDER}', None,
           [KL + 'wa.mojo', KL + 'wb.mojo']])
    return {}


def bound_row(o: pathlib.Path, tree: dict[str, str], test: str, extra: tuple = (),
              path: str = 'a.mojo') -> list:
    """`witness_row` of the row of `path`'s `k` (line 1; a.mojo's by default) and the test `test`
    of `tree` (written under `o`, each file's digest recorded but those in `extra`'s, present and
    unrecorded): the witness or the reason, then the files read that are neither the test nor
    a.mojo."""
    for p, t in tree.items():
        (o / p).parent.mkdir(parents=True, exist_ok=True)
        (o / p).write_text(t)
    reads = {p: W.sha(t) for p, t in tree.items() if p not in extra}
    w, read = W.witness_row(o, None, 'max/kernels/src', {'source': test, 'function': 'k',
                                                         'path': path, 'line': '1'}, reads)
    return [w, [r for r in read if r.split('=')[0] not in (test, 'a.mojo')]]


def part_bindings(env: dict) -> dict:
    """`witness_row` binding each launch to a definition through the file's imports and
    re-exports (`denotes`, `Graph.resolve` over the files read, `Checked`), for the row of
    `a.mojo`'s `k`: `from b import k` launched (another definition, not counted); a direct `k` at
    4 beside `exports.other` at 8, exports.mojo re-exporting `k as other` (both count:
    unresolved); the controls, `from a import k`, `import exports` then `exports.other` alone,
    `import a` then `a.k`, a package's `__init__.mojo`, a `*` import; an import of a module of no
    file read, and a module file there that order.tsv did not read (unresolved, named);
    exports.mojo's `other` a top-level value alias of a.k (`Graph.member`), launched dotted and
    imported bare beside the direct k (both count), an alias the step does not read to one name
    and an attribute of no binding (unresolved, named); the controls, an alias of b.k and one of a
    specialization of a.k; each import bound in its own scope (`Graph.binds`): sibling functions
    importing `chosen` from a and from b, in either order, a function's import shadowing the
    module's, a nested launch bound by its enclosing function's import (each a.k's launch at 4
    only), a nested function's import not its outer one's (b.k's launch: not counted); two imports
    of `chosen` in one scope of different targets, at the top level in either order and in a
    function, and `import a` beside `from b import a` (unresolved, named); the controls, one target
    imported twice, a top-level and a function's import alone; an import after a `;` bound in its
    scope (`Graph.imports_of` on logical statements: a function's beside the module's, two at
    the top level), and a scope's binding of a name hiding each outer path through it
    (`Graph.binds`: `import other as a`, `from other import b as a`, `def a()` beside the
    module's `import a.b`, then `a.b.k`: unresolved); the controls; a name declared with a
    value the step does not read (`declared`: exported and imported, the test's own at the top
    level and in a function) and a bare name nothing binds (unresolved, named, never another
    function); the controls; an explicit import beside a `*` import, in its scope or one inside
    it, of a module that may bind the name (`Graph.star_beside`: a module defining it, before or
    after, one of no file read; the kernel's unresolved naming both, a launcher's unreached),
    and the controls (a star module binding no such name, a star in an outer scope); a `*` import
    of the pinned library's `max.gpu` beside the launcher's import, its file under `MAX_ROOT`
    read (binding no run_a: run_a's reach; binding it: none), none there (none), and that file
    read from the library tree (`Graph.root`, `in_lib`, `source`); `file_binds` of a file's `*`
    import under one resolver, another whose module defines the name, then the first again: each
    the resolver's own (none, the `*` import, none)."""
    check, o = env['check'], env['o'] / 'bindings'
    W.use_pinned(T.fixture_table())
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    body = ('\ndef main():\n    with DeviceContext() as ctx:\n'
            '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n')
    run = '        ctx.enqueue_function[{}](buf, grid_dim=1, block_dim={})\n'
    tree = {'a.mojo': k, 'b.mojo': k, 'exports.mojo': 'from a import k as other\n',
            'pkg/__init__.mojo': 'from ..a import k\n', 'star.mojo': 'from a import *\n',
            't1.mojo': H + 'from b import k\n' + body + run.format('k', 4),
            't2.mojo': H + 'from a import k\nimport exports\n' + body + run.format('k', 4) +
            run.format('exports.other', 8),
            't3.mojo': H + 'from a import k\n' + body + run.format('k', 4),
            't4.mojo': H + 'import exports\n' + body + run.format('exports.other', 8),
            't5.mojo': H + 'import a\n' + body + run.format('a.k', 4),
            't6.mojo': H + 'from pkg import k\n' + body + run.format('k', 4),
            't7.mojo': H + 'from star import *\n' + body + run.format('k', 4),
            't8.mojo': H + 'from gone import k\n' + body + run.format('k', 4)}
    ok = 'grid 1 1 1; block {} 1 1; buf 4 8'
    # the pinned module's file looked for in the test's directory and each root, absent
    hp = T.probed('max.gpu.host', '', *T.ROOTS)
    # and DeviceContext looked for as a module of it, by the walk of main's calls
    # (`Graph.blind_calls`: `DeviceContext()` is a call the graph does not resolve)
    hc = T.probed('max.gpu.host.DeviceContext', '', *T.ROOTS)
    check('bindings: `from b import k` launched for the row a.k (b.mojo\'s, not counted); a '
          'direct k at 4 beside exports.other at 8, exports.mojo re-exporting `k as other` (both '
          'a.k: unresolved); the controls, `from a import k`, `import exports` and '
          '`exports.other`, `import a` and `a.k`, a package\'s __init__.mojo, a `*` import',
          [bound_row(o / 'all', tree, f't{i}.mojo') for i in range(1, 8)],
          [['unresolved: no enqueue_function of k in t1.mojo; no enqueue_function of k in '
            'a.mojo', [f'b.mojo={W.sha(k)}'] + hp + hc],
           ['unresolved: 2 different launches of k in t2.mojo (the launches at lines 8, 9)',
            [f'exports.mojo={W.sha(tree["exports.mojo"])}'] + hp + hc],
           [ok.format(4), hp + hc],
           [ok.format(8), [f'exports.mojo={W.sha(tree["exports.mojo"])}'] + hp + hc],
           [ok.format(4), hp + hc],
           # and k looked for as pkg's submodule too (`Graph.from_files`), absent
           [ok.format(4), ['pkg.mojo=-', f'pkg/__init__.mojo={W.sha(tree["pkg/__init__.mojo"])}']
            + hp + hc + ['pkg/k.mojo=-', 'pkg/k/__init__.mojo=-']],
           [ok.format(4), [f'star.mojo={W.sha(tree["star.mojo"])}'] + hp + hc]])
    check('bindings: an import of a module of no file (`from gone import k`), and a module file '
          'there that order.tsv records no read of (b.mojo): unresolved, named',
          [bound_row(o / 'all', tree, 't8.mojo')[0],
           bound_row(o / 'unread', tree, 't1.mojo', ('b.mojo',))[0]],
          ['unresolved: the launch at t8.mojo:7 names its kernel `k`, which the step binds to no '
           'definition (an import of a module of which no file is read), so it may be k',
           'unresolved: b.mojo: a module file binding a launched name reads, of which order.tsv '
           'records no read: order again (the import closure of t1.mojo, read for its launches)'])
    t2, t4 = tree['t2.mojo'], tree['t4.mojo']
    bare = H + 'from a import k\nfrom exports import other\n' + body + run.format('k', 4) + \
        run.format('other', 8)
    variants = [('from a import k\ncomptime other = k\n', t2),
                ('import a\nalias other = a.k\n', t2),
                ('from a import k\ncomptime other = k\n', bare),
                ('from a import k\ncomptime other = make()\n', t2),
                ('from a import k\ncomptime other = k\ncomptime other = k\n', t2),
                ('from a import k\nfrom b import other\ncomptime other = k\n', t2),
                ('comptime other = other\n', t2), ('from a import k\n', t2),
                ('from a import k\ncomptime other = make()\n', bare),
                ('from b import k\ncomptime other = k\n', t2),
                ('from a import k\ncomptime other = k[1]\n', t4)]
    alias = ('unresolved: the launch at t.mojo:{} names its kernel `{}`, which the step binds to '
             'no definition (a top-level `comptime`, `alias` or `var` of it the step does not '
             'read to one name: bound with an unread value (a call, an expression, `(k)`, '
             'none), bound twice, beside an import, or in a cycle), so it may be k')
    check('bindings: exports.mojo binding `other` by a top-level value alias of a.k (`from a '
          'import k` then `comptime other = k`, `import a` then `alias other = a.k`), launched '
          'as exports.other at 8 and as an imported `other` beside the direct k at 4: both count '
          '(unresolved); `other` bound to a call, twice, beside an import of it, in a cycle, not '
          'at all (an attribute of no binding), and imported bare from a call\'s alias: '
          'unresolved, the launch named; the controls, the alias of b.k (another definition, not '
          'counted), exports.other alone through `comptime other = k[1]` (a specialization)',
          [bound_row(o / f'alias{i}', {**tree, 'exports.mojo': ex, 't.mojo': t}, 't.mojo')[0]
           for i, (ex, t) in enumerate(variants)],
          ['unresolved: 2 different launches of k in t.mojo (the launches at lines 8, 9)'] * 3 +
          [alias.format(9, 'exports.other')] * 4 +
          ['unresolved: the launch at t.mojo:9 names its kernel `exports.other`, which the step '
           'binds to no definition (no definition, declaration or import of it the step reads (a '
           'name of the prelude, which it does not read), or a `*` import of a module it reads no '
           'file of), so it may be k', alias.format(9, 'other'),
           ok.format(4), ok.format(8)])
    a_k, b_k = 'from a import k as chosen', 'from b import k as chosen'

    def fn(name: str, imp: str, n: int, launched: str = 'chosen') -> str:
        return (f'\ndef {name}():\n' + (f'    {imp}\n' if imp else '') +
                '    with DeviceContext() as ctx:\n'
                '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
                f'        ctx.enqueue_function[{launched}](buf, grid_dim=1, block_dim={n})\n')
    nested = (H + b_k + '\n\ndef one():\n    ' + a_k + '\n\n    def inner():\n'
              '        with DeviceContext() as ctx:\n'
              '            var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
              '            ctx.enqueue_function[chosen](buf, grid_dim=1, block_dim=4)\n'
              '    inner()\n')
    scoped = [H + fn('one', a_k, 4) + fn('two', b_k, 8), H + fn('two', b_k, 8) + fn('one', a_k, 4),
              H + a_k + '\n' + fn('one', b_k, 8) + fn('two', '', 4), nested,
              H + b_k + '\n' + fn('one', '', 8).replace(
                  'def one():\n', 'def one():\n    def inner():\n        ' + a_k +
                  '\n        pass\n'),
              H + a_k + '\n' + b_k + '\n' + fn('one', '', 4),
              H + b_k + '\n' + a_k + '\n' + fn('one', '', 4),
              H + fn('one', b_k + '\n    ' + a_k, 4), H + 'import a\nfrom b import a\n' +
              fn('one', '', 4, 'a.k'), H + a_k + '\n' + a_k + '\n' + fn('one', '', 4),
              H + a_k + '\n' + fn('one', '', 4), H + fn('one', a_k, 4)]
    twice = ('unresolved: the launch at t.mojo:8 names its kernel `{}`, which the step binds to '
             f'no definition ({sweep_scope.NO_BINDING["twice"]}), so it may be k')
    check('bindings: each import bound in its own scope: siblings importing `chosen` from a and '
          'b (either order), a function\'s import shadowing the module\'s, a nested launch bound '
          'by its enclosing function\'s import, a nested function\'s import not the outer one\'s; '
          'two imports of a name in one scope of different targets (top level, either order; a '
          'function; `import a` beside `from b import a`): unresolved, named; the controls, one '
          'target imported twice, a top-level import, a function\'s import',
          [bound_row(o / f'scope{i}', {**tree, 't.mojo': t}, 't.mojo')[0]
           for i, t in enumerate(scoped)],
          [ok.format(4)] * 4 +
          ['unresolved: no enqueue_function of k in t.mojo; no enqueue_function of k in a.mojo'] +
          [twice.format('chosen')] * 3 + [twice.format('a.k')] + [ok.format(4)] * 3)
    # imports read on logical statements (`Graph.imports_of`): main's `var unused = 0; from b
    # import k` beside the module's `from a import k` binds b.k in main (the row of b.k: its
    # witness; of a.k: not counted); the module's `var x = 0; from b import k` beside `from a
    # import k` (two imports of k in one scope); a scope's binding of a name hides each outer
    # path through it (`Graph.binds`): the module's `import a.b`, main's `import other as a`,
    # `from other import b as a` or `def a()`, then `a.b.k` (unresolved, never a/b.mojo's k);
    # the controls, main's import on a line of its own, `import other as c`, no inner binding
    pre = {**tree, 'a/b.mojo': k, 'other.mojo': 'def j():\n    pass\n'}
    semi = H + 'from a import k\n' + fn('main', 'var unused = 0; from b import k', 4, 'k')
    ab = [fn('main', x, 4, 'a.b.k') for x in ('import other as a', 'from other import b as a',
                                              'def a():\n        pass', 'import other as c', '')]
    rows = [(semi, 'a.mojo'), (semi, 'b.mojo'),
            (H + 'from a import k\nvar x = 0; from b import k\n' + fn('main', '', 4, 'k'),
             'a.mojo')] + [(H + 'import a.b\n' + x, 'a/b.mojo') for x in ab] + \
        [(semi.replace('; from', '\n    from'), p) for p in ('a.mojo', 'b.mojo')]
    member = ('unresolved: the launch at t.mojo:{} names its kernel `a.b.k`, which the step binds '
              'to no definition (a member of a value or of no module or struct the step reads), '
              'so it may be k')
    check('bindings: an import after a `;` binds in its scope (main\'s `var unused = 0; from b '
          'import k` beside the module\'s `from a import k`: b.k\'s launch, not a.k\'s; the '
          'module\'s `var x = 0; from b import k` beside `from a import k`: two imports of k); a '
          'scope\'s `import other as a`, `from other import b as a` or `def a()` hides the '
          'module\'s `import a.b` for `a.b.k` (unresolved); the controls, the import on a line '
          'of its own, `import other as c`, no inner binding',
          [bound_row(o / f'stmt{i}', {**pre, 't.mojo': t}, 't.mojo', (), p)[0]
           for i, (t, p) in enumerate(rows)],
          ['unresolved: no enqueue_function of k in t.mojo; no enqueue_function of k in a.mojo',
           ok.format(4), twice.format('k'), member.format(8), member.format(8), member.format(9),
           ok.format(4), ok.format(4),
           'unresolved: no enqueue_function of k in t.mojo; no enqueue_function of k in a.mojo',
           ok.format(4)])
    # every declared name in the index (`declared`), whatever its value: exports.mojo's `picked`
    # declared with a value the step does not read (`comptime picked = (k)`, `var picked: T`,
    # `var picked, x = k, 1`, after a `;`), imported and launched at 8 beside the direct k at 4
    # (unresolved, named: bound with an unread value, never another function); the test's own
    # `comptime picked: T` at the top level and in main (`Graph.declared_at`), and a bare name
    # nothing binds (unresolved, named); the controls, `comptime picked = k` of b.k (another
    # definition) and of a.k (two launches of it), the direct k alone
    duo = H + 'from a import k\n{}' + body + '{}' + run.format('k', 4) + run.format('picked', 8)
    imp = duo.format('from exports import picked\n', '')
    cases = [(f'from a import k\n{x}\n', imp) for x in (
        'comptime picked = (k)', 'var picked: AnyType', 'var picked, x = k, 1',
        'var x = 0; comptime picked = (k)')] + [
        ('', duo.format('comptime picked: AnyType\n', '')),
        ('', duo.format('', '        comptime picked: AnyType\n')), ('', duo.format('', '')),
        ('from b import k\ncomptime picked = k\n', imp),
        ('from a import k\ncomptime picked = k\n', imp),
        ('', H + 'from a import k\n' + body + run.format('k', 4))]
    unread = ('unresolved: the launch at t.mojo:9 names its kernel `picked`, which a `comptime`, '
              '`alias` or `var` at t.mojo:{} declares with a value the step does not read to a '
              'definition (bound with an unread value), so it may be k')
    check('bindings: a name declared with a value the step does not read (exports.mojo\'s '
          '`comptime picked = (k)`, `var picked: AnyType`, `var picked, x = k, 1`, `var x = 0; '
          'comptime picked = (k)`), imported and launched at 8 beside the direct k at 4: '
          'unresolved, named; the test\'s own `comptime picked: AnyType` (top level, main) and a '
          'bare name nothing binds: unresolved, named; the controls, `comptime picked = k` of b.k '
          'and of a.k, the direct k alone',
          [bound_row(o / f'decl{i}', {**tree, 'exports.mojo': ex or tree['exports.mojo'],
                                      't.mojo': t}, 't.mojo')[0]
           for i, (ex, t) in enumerate(cases)],
          [alias.format(9, 'picked')] * 4 + [unread.format(3), unread.format(7),
           'unresolved: the launch at t.mojo:8 names its kernel `picked`, which the step binds '
           'to no definition (no definition, declaration or import of it the step reads (a name '
           'of the prelude, which it does not read), or a `*` import of a module it reads no file '
           'of), so it may be k', ok.format(4),
           'unresolved: 2 different launches of k in t.mojo (the launches at lines 8, 9)',
           ok.format(4)])
    # the nearest binding, whatever its kind (`Graph.binds`, `import_level`, `kernel_at`): a
    # branch's `from b import k` beside the module's `from a import k`, the launch after the
    # branch (unresolved for both rows: a binding that may or may not have happened); the
    # module's `comptime chosen = a.k` and main's `from b import k as chosen` (b.k's launch,
    # never a.k's); the launch inside the branch (b.k's); the controls, the module's import
    # alone, and the same through the graph's calls and launches (`Graph.out`)
    after = H + 'from a import k\n\ndef main():\n    var flag = True\n    if flag:\n' \
        '        from b import k\n        pass\n' + body[len('\ndef main():\n'):] + run.format('k', 4)
    near = H + 'import a\ncomptime chosen = a.k\n\ndef main():\n    from b import k as chosen\n' + \
        body[len('\ndef main():\n'):] + run.format('chosen', 4)
    inside = H + 'from a import k\n\ndef main():\n    var flag = True\n    if flag:\n' \
        '        from b import k\n' + ''.join('    ' + x + '\n' for x in (
            body[len('\ndef main():\n'):] + run.format('k', 4)).splitlines())
    alone = H + 'from a import k\n' + body + run.format('k', 4)
    branch = ('unresolved: the launch at t.mojo:11 names its kernel `k`, which the step binds to '
              'no definition (an import in a branch suite (`if`, `else`, `for`, `while`, `with`, '
              '`try` and the like) read outside the suite: a binding that may or may not have '
              'happened), so it may be k')
    none = 'unresolved: no enqueue_function of k in t.mojo; no enqueue_function of k in {}'
    check('bindings: the nearest binding, whatever its kind: a branch\'s `from b import k` beside '
          'the module\'s `from a import k`, the launch after the branch (unresolved for a.k and '
          'b.k); the module\'s `comptime chosen = a.k` and main\'s `from b import k as chosen` '
          '(b.k, never a.k); the launch inside the branch (b.k); the control, the module\'s import',
          [bound_row(o / f'near{i}', {**tree, 't.mojo': t}, 't.mojo', (), p)[0]
           for i, (t, p) in enumerate([(after, 'a.mojo'), (after, 'b.mojo'), (near, 'a.mojo'),
                                       (near, 'b.mojo'), (inside, 'a.mojo'),
                                       (inside, 'b.mojo'), (alone, 'a.mojo')])],
          [branch, branch, none.format('a.mojo'), ok.format(4), none.format('a.mojo'),
           ok.format(4), ok.format(4)])
    fk = 'def k():\n    pass\n'
    calls = {'w1.mojo': 'from a import k\n\ndef run(flag: Bool):\n    if flag:\n'
                        '        from b import k\n    k()\n',
             'w2.mojo': 'import a\ncomptime chosen = a.k\n\ndef run():\n'
                        '    from b import k as chosen\n    chosen()\n',
             'w3.mojo': 'from a import k\n\ndef run(flag: Bool):\n    if flag:\n'
                        '        from b import k\n        k()\n',
             'w4.mojo': 'from a import k\n\ndef run():\n    k()\n',
             'w5.mojo': 'import a\ncomptime chosen = a.k\n\ndef run(ctx: DeviceContext):\n'
                        '    from b import k as chosen\n'
                        '    ctx.enqueue_function[chosen](grid_dim=1, block_dim=1)\n',
             'w6.mojo': 'from a import k\n\ndef run(ctx: DeviceContext, flag: Bool):\n'
                        '    if flag:\n        from b import k\n'
                        '    ctx.enqueue_function[k](grid_dim=1, block_dim=1)\n'}
    g = sweep_graph.Graph(pathlib.Path('/nonexistent'), files={'a.mojo': fk, 'b.mojo': fk, **calls})
    check('bindings: the nearest binding in the graph (`Graph.out`): a call and a launch of `k` '
          'after a branch\'s import (no edge, `branch` counted for the call); a call and a launch '
          'of `chosen`, main\'s import nearer than the module\'s alias (b.k); a call inside the '
          'branch (b.k); the control (a.k)',
          [sorted(g.out((w, 'run'))[i]) for w, i in (('w1.mojo', 0), ('w2.mojo', 0), ('w3.mojo', 0),
                                                    ('w4.mojo', 0), ('w5.mojo', 1),
                                                    ('w6.mojo', 1))] + [g.unresolved['branch']],
          [[], [('b.mojo', 'k')], [('b.mojo', 'k')], [('a.mojo', 'k')], [('b.mojo', 'k')], [], 1])
    # an explicit import beside a `*` import, in its scope or one inside it, of a module that may
    # bind the name: two bindings (`Graph.star_beside`), the kernel's named, the launcher's
    # unreached; the controls: a star module that binds no such name, a star in an outer scope
    lb = ('    with DeviceContext() as ctx:\n'
          '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
          '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')
    hd = 'from max.gpu.host import DeviceContext\n'
    lt = ('from max.gpu.host import DeviceContext\nfrom lin.wa import run_a\n{}\ndef main():\n'
          '    var ctx = DeviceContext()\n    run_a(ctx)\n')
    wo = 'from max.gpu.host import DeviceContext\n\ndef run_a(ctx: DeviceContext):\n    pass\n'
    ok = 'grid 1 1 1; block 4 1 1; buf 4 8'

    def star(name: str, extra: dict, t: str) -> str:
        w = bound_row(o / name, {'a.mojo': k, **extra, 't.mojo': t}, 't.mojo')[0]
        both = re.search(r'`(from \w+ import k)` and `(from \w+ import \*)`', w)
        return ' and '.join(both.groups()) if w.startswith('unresolved') and both else w

    def wrap(name: str, mod: str, line: str) -> list:
        return wrapped(o / name, {KL + 'kern.mojo': KERN, KL + 'wa.mojo':
                                  WRAP.format(f='run_a', b=4), KL + 'wo.mojo': mod,
                                  TG + 't.mojo': lt.format(line)})
    check('bindings: an explicit import beside a `*` import that may bind the name: b.k (the '
          'star after, then before), a module of no file, the star in the function beside the '
          'top level\'s, a launcher\'s (no reach); the controls: the star binding no k, the star '
          'at the top level beside the function\'s, the launcher\'s star binding no run_a',
          [star('st1', {'b.mojo': k}, hd + 'from a import k\nfrom b import *\n\ndef main():\n'
                + lb),
           star('st2', {'b.mojo': k}, hd + 'from b import *\nfrom a import k\n\ndef main():\n'
                + lb),
           star('st3', {}, hd + 'from a import k\nfrom nowhere import *\n\ndef main():\n' + lb),
           star('st4', {'b.mojo': k}, hd + 'from a import k\n\ndef main():\n'
                '    from b import *\n' + lb),
           wrap('st5', wo, 'from lin.wo import *\n')[0],
           star('st6', {'b.mojo': 'def other():\n    pass\n'},
                hd + 'from a import k\nfrom b import *\n\ndef main():\n' + lb),
           star('st7', {'b.mojo': k}, hd + 'from b import *\n\ndef main():\n'
                '    from a import k\n' + lb),
           wrap('st8', 'def other():\n    pass\n', 'from lin.wo import *\n')],
          ['from a import k and from b import *', 'from a import k and from b import *',
           'from a import k and from nowhere import *', 'from a import k and from b import *', '',
           ok, ok, [f'k@{KL}kern.mojo:1<{KL}wa.mojo:run_a:4', ok]])
    # `from max.gpu import *` beside the test's `from lin.wa import run_a`: the module's file
    # under the pinned library's package root (`MAX_ROOT`) is read, so the `*` import is decided
    # by its text: binding no run_a (run_a's reach), binding it by a re-export (two bindings: no
    # reach); no file there (it may bind run_a: no reach); that file read from the library tree,
    # not the export (`Graph.root`, `in_lib`, `source`), a test's from the export
    gp = sweep_graph.MAX_ROOT + '/max/gpu/__init__.mojo'
    gw = sweep_graph.MAX_ROOT + '/max/gpu/globals.mojo'
    gpu = [wrap(f'gpu{i}', wo, 'from max.gpu import *\n') if x is None else
           wrapped(o / f'gpu{i}', {KL + 'kern.mojo': KERN, KL + 'wa.mojo': WRAP.format(
               f='run_a', b=4), gp: x, gw: 'alias WARP_SIZE = 32\n',
              TG + 't.mojo': lt.format('from max.gpu import *\n')})
           for i, x in enumerate(('from .globals import WARP_SIZE\n',
                                  'from .sync import barrier, run_a\n', None))]
    (o / 'lib' / gp).parent.mkdir(parents=True)
    (o / 'lib' / gp).write_text(gt := 'from .globals import WARP_SIZE\n')
    g, lib = sweep_graph.Graph(o / 'src', o / 'lib'), sweep_graph.LIB
    check('bindings: `from max.gpu import *` beside the launcher\'s import, max.gpu\'s file read '
          'under the pinned library\'s package root: binding no run_a (run_a\'s reach), binding '
          'it (none); no file there (none); the file read from the library tree, a test\'s from '
          'the export',
          [[c[0] for c in gpu], gpu[0][1], [g.root(gp), g.root(TG + 't.mojo')],
           [W.in_lib(o / 'lib', lib, gp), W.in_lib(None, lib, gp),
            W.in_lib(o / 'lib', lib, TG + 't.mojo')],
           W.source(o / 'src', o / 'lib', lib, gp, {gp: W.sha(gt)})],
          [[f'k@{KL}kern.mojo:1<{KL}wa.mojo:run_a:4', '', ''], ok, [o / 'lib', o / 'src'],
           [True, False, False], gt])
    # `file_binds` remembers a file's reasons for the resolver it has, and only for that one
    st = 'from lin.m import *\n\ndef f():\n    var x = DType.float32\n'
    s, got = sweep_scope.Src(st, KL + 't.mojo'), []
    s.peers = [s]
    for m in ('def other():\n    pass\n', 'struct DType:\n    pass\n', 'def other():\n    pass\n'):
        s.graph = sweep_graph.Graph(o / 'nowhere', files={KL + 't.mojo': st, KL + 'm.mojo': m})
        got.append(sweep_scope.file_binds(s, 'DType'))
    check('file_binds: a `*` import of a module binding no DType, then of one defining it, then '
          'the first again, each under its own resolver: none, the `*` import, none',
          got, [None, f'{KL}t.mojo:1 has a `*` import, which may bind DType', None])
    return {}


def part_names(env: dict) -> dict:
    """The names the reader recognizes read only where they are the pinned ones: `DType` after
    `from widths import *` (and the import after a `;`), a local `row_major` with the extents
    reversed in a reshape and one in a tensor, `row_major` imported from a file that is not the
    pinned one and from a stand-in of the pinned file one byte off (`pinned_name`,
    `PINNED_NAMES`); `ceildiv`, a cast and the receiver's DeviceContext whose binding at the use
    is another module's, the file's own, a sibling function's, or competes with a `*` import
    (`std_name`, `Src.pins`), a `var` passed to a `range` the file binds (`READ_CALLS`), and a
    launch's `Dim(...)` whose `Dim` is an `as` alias of another module's function, the file's own,
    a function's alias, imported nowhere, in a sibling function only or in a branch suite
    (`dim_pinned`), and an argument of a call before the launch whose resolved definition takes
    it `mut` (`from effects import bump as TileTensor`, a callee beside another file's definition
    of the name by read, one of the same base name, a callee of no file read) or of the pinned
    TileTensor other than a DeviceBuffer first (`Src.callee_defs`, `unread_call`); the controls,
    the callee's read convention beside another file's `mut`, the prelude's range, no `*`
    import, the reshape with no binding of `row_major`, the import that reaches the stand-in at
    the pinned digest, `ceildiv` from std.math, the prelude's Int32, DeviceContext imported at the top or in the function, the
    pinned max.gpu.host's Dim imported at the top or in the function."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    star = H + ('from widths import *\n\ndef main():\n    with DeviceContext() as ctx:\n'
                '        var buf = ctx.enqueue_create_buffer[DType.float64](4)\n'
                '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')
    no = ('unresolved: `DType.float64` (DType is not the builtin there: t.mojo:2 has a `*` '
          'import, which may bind DType; the step reads the widths of the builtin DType only)')
    recv = ('unresolved: the launch of k at t.mojo:7 is a call of ctx.enqueue_function whose '
            'receiver is not the pinned DeviceContext')
    check('names: `from widths import *` (no file of widths read, so it may bind DeviceContext '
          'too: the receiver unresolved first), the import after a `;`, widths.mojo read and '
          'binding DType (`comptime`, through its own `*` import): DType.float64 unresolved; the '
          'controls, no `*` import, widths.mojo read and binding no DType',
          [res(star), res(star.replace('from widths', 'comptime z = 0; from widths')),
           res(star, callers=(('comptime DType = Int\n', 'widths.mojo'),)),
           res(star, callers=(('from more import *\n', 'widths.mojo'),
                              ('struct DType:\n    pass\n', 'more.mojo'))),
           res(star.replace('from widths import *\n', '')),
           res(star, callers=(('comptime other = Int\n', 'widths.mojo'),))],
          [recv, recv, no, no, 'grid 1 1 1; block 4 1 1; buf 8 4',
           'grid 1 1 1; block 4 1 1; buf 8 4'])
    bare = star.replace('[DType.float64]', '[float64]')
    two = 'comptime marker = Int; comptime {} = {}\n'
    check('names: a `*` import of a file that binds a name after a `;` (`comptime marker = Int; '
          'comptime float64 = DType.uint8`, then `float64` alone; `comptime DType = Int`, then '
          'DType.float64): unresolved (the `*` import named), never the builtin\'s 8 bytes; the '
          'controls, the file binding another name after the `;`, `DType.float64` with no `*` '
          'import',
          [res(bare, callers=((two.format('float64', 'DType.uint8'), 'widths.mojo'),)),
           res(star, callers=((two.format('DType', 'Int'), 'widths.mojo'),)),
           res(star, callers=((two.format('other', 'Int'), 'widths.mojo'),)),
           res(star.replace('from widths import *\n', ''))],
          ['unresolved: float64 (bound at its use in t.mojo by the import `from widths import *` '
           'at the top level (widths.mojo defines, declares or imports it): which the step does '
           'not read to one value)', no, 'grid 1 1 1; block 4 1 1; buf 8 4',
           'grid 1 1 1; block 4 1 1; buf 8 4'])
    W.use_pinned(T.fixture_table(), {})
    check('names: no builtin widths read (`BUILTIN` empty): DType.float64 unresolved, named',
          res(star.replace('from widths import *\n', '')),
          'unresolved: `DType.float64` (the builtin DType\'s widths are not read: no pinned '
          'prelude and dtype.mojo read)')
    W.use_pinned(T.fixture_table())
    check('names: a TileTensor and a row_major no import binds (the reshape fixture with none of '
          'the layout names imported), a TileTensor imported without row_major: unresolved, the '
          'name named; the control, both imported',
          [res(T.RESHAPE, names=()), res(T.RESHAPE, names=('TileTensor',)), res(T.RESHAPE)],
          ['unresolved: `TileTensor` (no import of it in t.mojo: the step sees no binding of it, '
           'so it does not read it as the pinned library\'s)',
           'unresolved: `row_major` (no import of it in t.mojo: the step sees no binding of it, '
           'so it does not read it as the pinned library\'s)',
           'grid 1 1 1; block 24 1 1; buf 4 24 2 3 4 12 4'])
    va, at = T.VADD, 'comptime layout = row_major[VECTOR_WIDTH]()'
    check('names: the example\'s tensors at a layout of another form (`mine[VECTOR_WIDTH]()`, '
          '`row_major(VECTOR_WIDTH).transpose()`), at a local row_major[...]() and with row_major '
          'not imported: unresolved, never a layout of no runtime dimension; the control, the '
          'example',
          [res(va.replace(at, 'comptime layout = mine[VECTOR_WIDTH]()'), 'vector_addition'),
           res(va.replace(at, 'comptime layout = row_major(VECTOR_WIDTH).transpose()'),
               'vector_addition'),
           res(va.replace('def main', 'def row_major[n: Int]() -> Int:\n    return n\n\ndef '
                          'main'), 'vector_addition'),
           res(va, 'vector_addition', names=('TileTensor',)), res(va, 'vector_addition')],
          ['unresolved: `mine[VECTOR_WIDTH]()` (a tensor\'s layout other than row_major(...) and '
           'row_major[...](), whose runtime dimensions the step does not read)',
           'unresolved: `row_major(VECTOR_WIDTH).transpose()` (a tensor\'s layout other than '
           'row_major(...) and row_major[...](), whose runtime dimensions the step does not read)',
           'unresolved: `row_major` (not the pinned library\'s there: t.mojo:7 defines or binds '
           'row_major)',
           'unresolved: `row_major` (no import of it in t.mojo: the step sees no binding of it, '
           'so it does not read it as the pinned library\'s)',
           'grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10'])
    local = ('def row_major(a: Int, b: Int, c: Int) -> Layout:\n'
             '    return Layout.row_major(c, b, a)\n\n')
    tensor = T.LIB + T.TEST.split('\n', 1)[1].replace(T.LAUNCHER_IMPORT, '')
    check('names: a local row_major (the extents reversed) in a reshape, one in TileTensor(buf, '
          'row_major(12)); the controls, the reshape and the tensor with no binding of row_major',
          [res(T.RESHAPE.replace('def main', local + 'def main')),
           res(tensor.replace('def main', local.replace('a: Int, b: Int, c: Int', 'n: Int')
                              .replace('c, b, a', '2 * n') + 'def main')),
           res(T.RESHAPE), res(tensor)],
          ['unresolved: `row_major` (not the pinned library\'s there: t.mojo:2 defines or binds '
           'row_major)', 'unresolved: `row_major` (not the pinned library\'s there: t.mojo:'
           f'{tensor[:tensor.index("def main")].count(chr(10)) + 1} defines or binds row_major)',
           'grid 1 1 1; block 24 1 1; buf 4 24 2 3 4 12 4',
           'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    lay = 'def row_major(n: Int) -> Int:\n    return n\n'
    imp = T.RESHAPE.replace('def main', 'from layout import row_major\ndef main')
    ini = T.LAYOUT_FILES[0][::-1]
    was = dict(W.PINNED_NAMES)
    W.PINNED_NAMES['row_major'] = ('max/kernels/src/layout/layout.mojo', W.sha(lay))
    try:
        # the fixture imports row_major itself; TileTensor from its pinned stand-in
        tt, at = ('TileTensor',), 'max/kernels/src/layout/layout.mojo'
        got = [res(imp.replace('from layout', 'from mine'), callers=((lay, 'mine.mojo'),),
                   names=tt),
               res(imp, callers=(ini[::-1], (lay + ' ', at)), names=tt),
               res(imp, callers=(ini[::-1], (lay, at)), names=tt)]
    finally:
        W.PINNED_NAMES.clear()
        W.PINNED_NAMES.update(was)
    check('names: row_major imported from a file that is not the pinned one, from a stand-in of '
          'the pinned file one byte off; the control, the import reaching the stand-in at the '
          'pinned digest',
          got, [f'unresolved: `row_major` (the import in t.mojo binds mine.mojo:row_major at '
                f'digest {W.sha(lay)[:16]}, not the pinned max/kernels/src/layout/layout.mojo at '
                f'{W.sha(lay)[:16]})',
                'unresolved: `row_major` (the import in t.mojo binds max/kernels/src/layout/'
                f'layout.mojo:row_major at digest {W.sha(lay + " ")[:16]}, not the pinned '
                f'max/kernels/src/layout/layout.mojo at {W.sha(lay)[:16]})',
                'grid 1 1 1; block 24 1 1; buf 4 24 2 3 4 12 4'])
    # ceildiv, the casts and the receiver's DeviceContext read only through the binding the
    # scope rule resolves at their use (`std_name`, `Src.pins`)
    hd, sd = 'from max.gpu.host import DeviceContext\n', T.STD_MATH
    body = ('\ndef main():\n    with DeviceContext() as ctx:\n'
            '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
            '        ctx.enqueue_function[k](buf, grid_dim={}, block_dim={})\n')
    three = ('def ceildiv(a: Int, b: Int) -> Int:\n    return 3\n', 'mine.mojo')
    dbl = ('def Int32(x: Int) -> Int:\n    return 2 * x\n', 'mine.mojo')
    cd, i32 = body.format('ceildiv(10, 5)', 4), body.format(1, 'Int32(4)')
    why = 'unresolved: `{}` (a call of {}, not the pinned standard library\'s there: {})'
    use = 'the import that binds ceildiv at its use in t.mojo is {}, not `from std.math import ceildiv`'
    check('names: ceildiv imported from another module (its definition returns 3 for (10, 5)), '
          'defined in the file, imported from std.math only in a sibling function, imported from '
          'std.math beside `from mine import *` (mine.mojo defining ceildiv), imported nowhere: '
          'unresolved, never 2; the control, `from std.math import ceildiv`',
          [res(hd + 'from mine import ceildiv\n' + cd, callers=(three,)),
           res(hd + three[0] + cd), res(hd + 'def other():\n    ' + sd + cd),
           res(hd + sd + 'from mine import *\n' + cd, callers=(three,)), res(hd + cd),
           res(hd + sd + cd)],
          [why.format('ceildiv(10, 5)', 'ceildiv', use.format('`from mine import ceildiv`')),
           why.format('ceildiv(10, 5)', 'ceildiv', 't.mojo:2 defines or binds ceildiv'),
           why.format('ceildiv(10, 5)', 'ceildiv', use.format(
               'none (no import of it in a scope that holds the use)')),
           why.format('ceildiv(10, 5)', 'ceildiv', 't.mojo:3 has a `*` import, which may bind '
                      'ceildiv'),
           why.format('ceildiv(10, 5)', 'ceildiv', use.format(
               'none (no import of it in a scope that holds the use)')),
           'grid 2 1 1; block 4 1 1; buf 4 8'])
    reach = 'a binding or an import of Int32 reaches its use in {}'
    lib = T.LIB.replace('n: Int,', 'n: Int32,').replace('Int32(n)', 'n')

    def param(text):
        return T.laid(text, 'k', 'a.mojo', ((T.TEST, 't.mojo'),))
    check('names: a cast whose name the file rebinds (a `def Int32` doubling its argument, a '
          '`comptime Int32 = UInt8` then Int32(300)), imports from another module, or may bind '
          'by a `*` import (mine.mojo defining it), and a launcher\'s parameter declared Int32 in '
          'a file that rebinds Int32: unresolved; the controls, the prelude\'s Int32, the '
          'parameter in a file that does not rebind it',
          [res(hd + dbl[0] + i32), res(hd + 'comptime Int32 = UInt8\n' + body.format(1, 'Int32(300)')),
           res(hd + 'from mine import Int32\n' + i32, callers=(dbl,)),
           res(hd + 'from mine import *\n' + i32, callers=(dbl,)),
           param(lib.replace('def launcher', 'comptime Int32 = UInt8\ndef launcher')),
           res(hd + i32), param(lib)],
          [why.format('Int32(4)', 'Int32', 't.mojo:2 defines or binds Int32'),
           why.format('Int32(300)', 'Int32', reach.format('t.mojo')),
           why.format('Int32(4)', 'Int32', reach.format('t.mojo')),
           why.format('Int32(4)', 'Int32', 't.mojo:2 has a `*` import, which may bind Int32'),
           'unresolved: n (a parameter of launcher declared Int32, not the pinned standard '
           'library\'s there: ' + reach.format('a.mojo') + ')',
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    # the cast to a parameter's declared type at its call is the declaration's (`CAST`), not the
    # caller's binding of the type's name
    caller = T.TEST.replace('def main', 'comptime Int32 = UInt8\ndef main')

    def called(text, test):
        return T.laid(text, 'k', 'a.mojo', ((test, 't.mojo'),))
    check('names: a launcher\'s parameter declared Int32 in a file that does not rebind it, called '
          'from a file whose `comptime Int32 = UInt8` rebinds it, positionally and by keyword: the '
          'argument read as the declaration\'s Int32; the caller\'s own cast `Int32(12)` there: '
          'unresolved, naming the declaration\'s cast of it; 300 to a parameter declared Int8: '
          'unresolved, naming the cast without its mark; the control, neither file rebinding it',
          [called(lib, caller), called(lib, caller.replace(', 12, ctx)', ', n=12, ctx=ctx)')),
           called(lib, caller.replace(', 12, ctx)', ', Int32(12), ctx)')),
           called(lib.replace('n: Int32,', 'n: Int8,'),
                  T.TEST.replace(', 12, ctx)', ', 300, ctx)')),
           called(lib, T.TEST)],
          ['grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12',
           why.format('Int32(Int32(12))', 'Int32', reach.format('t.mojo')),
           'unresolved: `Int8(300)` (300 is outside the range of Int8, -128 to 127: the step does '
           'not wrap it)', 'grid 3 1 1; block 4 1 1; buf 4 12 12; int 12'])
    recv = ('unresolved: the launch of k at t.mojo:{} is a call of ctx.enqueue_function whose '
            'receiver is not the pinned DeviceContext')
    ctxs = ('struct DeviceContext:\n    pass\n', 'mine.mojo')
    inner = body.replace('    with', '    from mine import DeviceContext\n    with')
    check('names: the receiver\'s DeviceContext imported only in a sibling function, imported '
          'beside `from mine import *` (mine.mojo not read; read and defining DeviceContext), '
          'imported at the top and from another module inside the function: unresolved; the '
          'controls, the import at the top, the import inside the function',
          [res('def other():\n    ' + hd + body.format(1, 4)),
           res(hd + 'from mine import *\n' + body.format(1, 4)),
           res(hd + 'from mine import *\n' + body.format(1, 4), callers=(ctxs,)),
           res(hd + inner.format(1, 4), callers=(ctxs,)), res(hd + body.format(1, 4)),
           res(body.replace('    with', '    ' + hd + '    with').format(1, 4))],
          [recv.format(7), recv.format(7), recv.format(7), recv.format(7),
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8'])
    # a `var` passed to `range` (a `for` over it) before the launch reads it: a read only where
    # the binding at the call is the prelude's range (`READ_CALLS`, `std_name`)
    loop = MAIN + '        for i in range(n):\n            pass\n' + LAUNCH
    mutr = ('def range(mut end: Int):\n    pass\n', 'mine.mojo')
    form = (H + 'def main():\n    with DeviceContext() as ctx:\n        comptime COUT = 2\n'
            '        var n_filt = COUT * 3\n'
            '        var host = ctx.enqueue_create_host_buffer[DType.float32](n_filt)\n'
            '        for i in range(n_filt):\n            host[i] = 1\n'
            '        var buf = ctx.enqueue_create_buffer[DType.float32](n_filt)\n'
            '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n_filt)\n')
    wr = ('unresolved: n (written after the binding that reaches its use, at t.mojo:{}: an '
          'argument of range{}: the step does not follow writes)')
    unk = (', which the files read do not define (its parameter\'s convention unknown; not the '
           'pinned standard library\'s there: a binding or an import of range reaches its use in '
           't.mojo)')
    check('names: a `var` passed to range before the launch, range defined in the file taking it '
          '`mut`, imported from mine.mojo (not read; read, taking it `mut`), beside `from mine '
          'import *` (mine.mojo defining it), imported in the function: unresolved, named; '
          'imported in a sibling function only (which binds nothing at the use, `shadowed`), the '
          'controls, the prelude\'s range, the form `var n_filt = ...; for i in range(n_filt)` '
          'then the buffer and the block of n_filt: the prelude\'s',
          [res(mutr[0] + loop), res('from mine import range\n' + loop),
           res('from mine import range\n' + loop, callers=(mutr,)),
           res('from mine import *\n' + loop, callers=(mutr,)),
           res(loop.replace('        var n = 4\n', '        from mine import range\n'
                                                   '        var n = 4\n')),
           res('def other():\n    from mine import range\n' + loop), res(loop), res(form)],
          [wr.format(7, ' under its `mut end` parameter'), wr.format(6, unk),
           wr.format(6, ' under its `mut end` parameter'),
           wr.format(6, ' under its `mut end` parameter'), wr.format(6, unk),
           'grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8',
           'grid 1 1 1; block 6 1 1; buf 4 6'])
    # a prelude name and DType imported only in a sibling function: the import binds nothing at
    # the use (`shadowed`, the scope rule), the prelude's; the same imports in the function hold
    sib = 'def other():\n    from mine import {}\n'
    i32w = 'unresolved: `Int32(4)` (a call of Int32, not the pinned standard library\'s there: {})'
    dtw = ('unresolved: `DType.float32` (DType is not the builtin there: a binding or an import of '
           'DType reaches its use in t.mojo; the step reads the widths of the builtin DType only)')
    check('names: the cast Int32 and DType each imported only in a sibling function: the '
          'prelude\'s (block 4, a 4-byte float32); each imported in the launching function: '
          'unresolved, named',
          [res(hd + sib.format('Int32') + i32, callers=(dbl,)),
           res(hd + sib.format('DType') + i32),
           res(hd + i32.replace('    with', '    from mine import Int32\n    with'),
               callers=(dbl,)),
           res(hd + i32.replace('    with', '    from mine import DType\n    with'))],
          ['grid 1 1 1; block 4 1 1; buf 4 8', 'grid 1 1 1; block 4 1 1; buf 4 8',
           i32w.format(reach.format('t.mojo')), dtw])
    # a launch's `Dim(...)` read as dimensions only where the import that binds `Dim` at the use is
    # the pinned max.gpu.host's (`dim_pinned`): x.mojo's make_dim returns n + 1 (a part before
    # the test's directory: its own)
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    run = ('\ndef main():\n    with DeviceContext() as ctx:\n'
           '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '        ctx.enqueue_function[k](buf, grid_dim={}, block_dim={})\n')
    hdr = 'from max.gpu.host import DeviceContext{}\nfrom a import k\n'
    dims = {'as': hdr.format('') + 'from x import make_dim as Dim\n' + run.format(1, 'Dim(4)'),
            'def': hdr.format('') + '\ndef Dim(n: Int) -> Int:\n    return n + 1\n' +
            run.format(1, 'Dim(4)'),
            'local': hdr.format(', Dim') + 'from x import make_dim\n' + run.format(1, 'Dim(4)')
            .replace('def main():\n', 'def main():\n    comptime Dim = make_dim\n'),
            'none': hdr.format('') + run.format(1, 'Dim(4)'),
            'sibling': hdr.format('') + '\ndef other():\n    from max.gpu.host import Dim\n' +
            run.format(1, 'Dim(4)'),
            'branch': hdr.format('') + run.format(1, 'Dim(4)').replace(
                '        var buf', '        if True:\n            from max.gpu.host import Dim\n'
                '        var buf'),
            'pinned': hdr.format(', Dim') + run.format('Dim(2, 3)', 'Dim(4)'),
            'inner': hdr.format('') + run.format('Dim(2, 3)', 'Dim(4)').replace(
                'def main():\n', 'def main():\n    from max.gpu.host import Dim\n'),
            'bare': hdr.format('') + run.format('(2, 3)', 4)}
    with tempfile.TemporaryDirectory() as d:
        got = [bound_row(pathlib.Path(d) / n, {'a.mojo': k, 't.mojo': t, 'x.mojo': (
            'def make_dim(n: Int) -> Int:\n    return n + 1\n')}, 't.mojo')[0]
            for n, t in dims.items()]
    dim = ('unresolved: `Dim(4)` (a call of Dim, not the pinned library\'s there: {})')
    at = 'the import that binds Dim at its use in t.mojo is {}, not `from max.gpu.host import Dim`'
    check('names: a launch\'s `Dim(4)` whose Dim is `from x import make_dim as Dim` (n + 1), the '
          'file\'s own `def Dim`, a function\'s `comptime Dim = make_dim` beside the pinned '
          'import, no import, an import in a sibling function only, a branch suite\'s import: '
          'unresolved, naming Dim, never 4; the controls, the pinned max.gpu.host\'s Dim imported '
          'at the top and in the function, a tuple and a bare block', got,
          [dim.format(at.format('`from x import make_dim`')),
           dim.format('t.mojo:4 defines or binds Dim'),
           dim.format('a binding or an import of Dim reaches its use in t.mojo'),
           dim.format(at.format('none (no import of it in a scope that holds the use)')),
           dim.format(at.format('none (no import of it in a scope that holds the use)')),
           dim.format(at.format('a branch suite\'s, read outside the suite')),
           'grid 2 3 1; block 4 1 1; buf 4 8', 'grid 2 3 1; block 4 1 1; buf 4 8',
           'grid 2 3 1; block 4 1 1; buf 4 8'])
    # a call taking `n` before `grid_dim=n` leaves it unchanged only where each definition the call
    # resolves to takes it by read (`Src.callee_defs`, `READ_ONLY`): `mut` adds 1 to it
    rd, mt = 'def f(n: Int):\n    pass\n', 'def f(mut n: Int):\n    n += 1\n'
    run = ('\ndef main():\n    with DeviceContext() as ctx:\n        var n = 1\n        {}\n'
           '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '        ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    calls = {'as': ({'effects.mojo': 'def bump(mut n: Int):\n    n += 1\n'}, hdr.format('') +
                    'from effects import bump as TileTensor\n' + run.format('TileTensor(n)')),
             'peer': ({'a.mojo': k + mt, 'b.mojo': rd},
                      hdr.format('') + 'from b import f\n' + run.format('f(n)')),
             'converse': ({'a.mojo': k + rd, 'b.mojo': mt},
                          hdr.format('') + 'from b import f\n' + run.format('f(n)')),
             'base': ({'a.mojo': k + rd, 'sub/a.mojo': mt},
                      hdr.format('') + 'from sub.a import f\n' + run.format('f(n)')),
             'unread': ({'a.mojo': k + rd}, hdr.format('') + 'from gone import f\n' +
                        run.format('f(n)')),
             'alone': ({'b.mojo': rd}, hdr.format('') + 'from b import f\n' + run.format('f(n)'))}
    with tempfile.TemporaryDirectory() as d:
        got = [bound_row(pathlib.Path(d) / n, {'a.mojo': k, **more, 't.mojo': t}, 't.mojo')[0]
               for n, (more, t) in calls.items()]
    wr = ('unresolved: n (written after the binding that reaches its use, at t.mojo:8: an argument '
          'of {}: the step does not follow writes)')
    check('names: `from effects import bump as TileTensor` (bump takes `mut n`) then '
          '`TileTensor(n)` before `grid_dim=n`; `from b import f`, b.f taking n `mut` beside the '
          'row\'s file a.mojo defining f by read; `from sub.a import f`, sub/a.mojo\'s f `mut` '
          'beside a.mojo\'s read (one base name); an import of a module of no file: unresolved, '
          'never grid 1; the controls, b.f by read beside a.mojo\'s f `mut` (b.f\'s convention, '
          'not the other file\'s), b.f alone', got,
          [wr.format('TileTensor under its `mut n` parameter'), 'grid 1 1 1; block 4 1 1; buf 4 8',
           wr.format('f under its `mut n` parameter'), wr.format('f under its `mut n` parameter'),
           wr.format('f, which the files read do not define (its parameter\'s convention '
                     'unknown)'), 'grid 1 1 1; block 4 1 1; buf 4 8'])
    # the argument written in any form: grouped, by keyword, an expression that names it as a
    # whole name, one whose brackets do not balance (`Src.written`, `arg_use`)
    eff = {'effects.mojo': 'def bump(mut n: Int):\n    n += 1\n\ndef show(n: Int):\n    pass\n\n'
                           'def g(n: Int) -> Int:\n    return n\n'}
    forms = ['(n)', 'n=(n)', 'n.x', 'n[0]', 'g(n)', 'n if True else 2', 'n])']
    with tempfile.TemporaryDirectory() as d:
        got = {(c, f): bound_row(pathlib.Path(d) / f'{c}{i}', {'a.mojo': k, **eff, 't.mojo': (
            hdr.format('') + 'from effects import bump, show, g\n' + run.format(f'{c}({f})'))},
            't.mojo')[0] for c in ('bump', 'show') for i, f in enumerate(forms)}
    named = 'bump naming it (`{}`) under its `mut n` parameter'
    bad = '{} the step does not parse (`n]`, its brackets do not balance)'
    check('names: bump (`mut n`) of `(n)`, `n=(n)` (the variable grouped, by position and by '
          'keyword), `n.x`, `n[0]`, `g(n)`, `n if True else 2` (an expression naming it), `n])` '
          '(its brackets do not balance) before `grid_dim=n`: unresolved, the argument named, '
          'never grid 1; the controls, show (`n` by read) of each but the unbalanced one: grid 1',
          [got[c, f] for c in ('bump', 'show') for f in forms],
          [wr.format('bump under its `mut n` parameter')] * 2 +
          [wr.format(named.format(f)) for f in forms[2:6]] + [wr.format(bad.format('bump'))] +
          ['grid 1 1 1; block 4 1 1; buf 4 8'] * 6 + [wr.format(bad.format('show'))])
    tile = (H + 'def main():\n    with DeviceContext() as ctx:\n        var n = 4\n'
            '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
            '        var t = TileTensor(buf, row_major(8))\n{}'
            '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=n)\n')
    other = ('unresolved: {} (written after the binding that reaches its use, at t.mojo:7: an '
             'argument of the pinned TileTensor other than a DeviceBuffer passed first, which '
             'its constructor of a DeviceBuffer takes by read (max/kernels/src/layout/'
             'tile_tensor.mojo:1018, `ref[Self.origin] device_buffer`): the step does not follow '
             'writes)')
    check('names: the pinned TileTensor\'s argument read only as its constructor of a '
          'DeviceBuffer takes it (tile_tensor.mojo:1018): an Int first (`TileTensor(n)`), the '
          'buffer by keyword, the buffer second: unresolved; the control, the buffer first',
          [res(tile.format('        var u = TileTensor(n)\n')),
           res(tile.format('        var u = TileTensor(layout=buf)\n')),
           res(tile.format('        var u = TileTensor(t, buf)\n')), res(tile.format(''))],
          [other.format('n'), other.format('buf'), other.format('buf'),
           'grid 1 1 1; block 4 1 1; buf 4 8'])
    return {}


def part_closure(env: dict) -> dict:
    """The check's compiled closure and its snapshot on a Lake project in the temporary directory
    (`M.A`, `M.B` and `M.W`, which imports both; this repository's `lean-toolchain`; built by
    `lake build M.W`): the snapshot check (`snapshot_check`) of a theorem importing M.W, Lean run
    on the snapshot with `LEAN_PATH` its directories: checked (exit 0), the snapshot removed (the
    control); through a wrapper that, during the check, reads the snapshot's M/W.olean (its
    digest, whether it is writable) and appends to the tree's: not credited (`DURING`), the
    snapshot's bytes the built ones and read-only, the snapshot removed; the tree's put back
    before the check ends: credited, the check having read the snapshot; then M/W.lean rewritten
    without its `import M.B` (not rebuilt): the closure read with Lean from the .olean files
    (`built`) holds M.B, which no source imports now, and M/B.olean is hashed (`oleans`); M/B.lean
    removed, M.B still read from its .olean. The snapshot's counts (`run['snap']`): the files
    copied and hashed, the toolchain's of them, and the ones compared with Lake's record (the
    repository's three .olean files), apart; with an .olean.server, an .olean.private and an .ir
    that no build wrote beside M/W.olean (none of them read): those three copied and hashed, not
    compared. Lake's record of the built modules and the snapshot hashed again after the check:
    `records`; the closure's package sources: `packages`; the headers as Lean's header parser
    reads them: `headers`; one package for a module's source and built files: `owners`; a
    `.hash` file Lake's parser refuses: `hash_files`; the `lean` binary and its libraries hashed
    around the check: `tools`; a file's build directory found by its path's text: `prefixes`."""
    check, cl = env['check'], env['o'] / 'cl'
    (cl / 'M').mkdir(parents=True)
    (cl / 'lakefile.toml').write_text('name = "t"\n\n[[lean_lib]]\nname = "M"\n')
    shutil.copy(pathlib.Path(__file__).resolve().parent.parent / 'lean-toolchain', cl)
    (cl / 'M' / 'A.lean').write_text('def a := 1\n')
    (cl / 'M' / 'B.lean').write_text('def b := 2\n')
    (cl / 'M' / 'W.lean').write_text('import M.A\nimport M.B\ndef w := a\n')
    b = subprocess.run(['timeout', '600', 'lake', 'build', 'M.W'], cwd=cl, capture_output=True,
                       text=True).returncode
    th, snaps = cl / 'th.lean', env['o'] / 'cl-snaps'
    th.write_bytes(b'import M.W\n\nexample : w = 1 := rfl\n')
    snaps.mkdir()
    dth, run = hashlib.sha256(th.read_bytes()).hexdigest(), {}
    res, _, _ = sweep_closure.snapshot_check(cl, th, dth, 120, None, 'c0', snaps, run)
    got = [b, res.get('code'), res.get('refused'), sorted(snaps.iterdir()),
           run.get('snap', {}).get('count')]
    olean = cl / W.OLEAN / 'M' / 'W.olean'
    n = len(sweep_closure.loader_files(cl, th, {}))
    counts = [[r.get('snap', {}).get(c) for c in ('files', 'toolchain', 'compared', 'unread')]
              for r in (run, {})]
    for x in ('.olean.server', '.olean.private', '.ir'):
        (olean.parent / f'W{x}').write_bytes(b's')
    run3 = {}
    try:
        sweep_closure.snapshot_check(cl, th, dth, 120, None, 'c3', snaps, run3)
    finally:
        for x in ('.olean.server', '.olean.private', '.ir'):
            (olean.parent / f'W{x}').unlink()
    counts[1] = [run3.get('snap', {}).get(c) for c in ('files', 'toolchain', 'compared',
                                                       'unread')]
    check('snapshot: the files copied and hashed, the toolchain\'s of them, and the ones compared '
          'with Lake\'s record (M/A.olean, M/B.olean and M/W.olean) counted apart; with three '
          'files beside M/W.olean that no build wrote and the loader does not read: copied and '
          'hashed, not compared',
          counts, [[n, n - 3, 3, 0], [n + 3, n - 3, 3, 3]])
    keep, rec = olean.read_bytes(), env['o'] / 'cl-rec'
    (env['o'] / 'cl-keep.olean').write_bytes(keep)

    def during(name: str, back: bool) -> list:
        # the wrapper appends to the tree's M/W.olean, then records the snapshot's (its digest,
        # whether it is writable), puts the tree's bytes back with `back`, then runs the check
        s = env['o'] / f'cl-{name}.sh'
        s.write_text('#!/bin/sh\nlog=$1\nshift\nfor a in "$@"; do case "$a" in LEAN_PATH=*) '
                     f'lp=${{a#LEAN_PATH=}};; esac; done\nprintf x >> {olean}\n'
                     f'{{ sha256sum "${{lp%%:*}}/M/W.olean" | cut -c1-64; test -w '
                     f'"${{lp%%:*}}/M/W.olean" && echo writable || echo read-only; }} > {rec}\n'
                     + (f'cat {env["o"]}/cl-keep.olean > {olean}\n' if back else '') +
                     '"$@" > "$log" 2>&1\necho $? > "$log.exit"\n')
        s.chmod(0o755)
        rec.unlink(missing_ok=True)
        try:
            res, _, _ = sweep_closure.snapshot_check(cl, th, dth, 120,
                                                     f'{s} {env["o"]}/cl-{{n}}.log', name, snaps,
                                                     run)
        finally:
            olean.write_bytes(keep)
        return [res.get('refused'), res.get('code'),
                rec.read_text().split() if rec.is_file() else None, sorted(snaps.iterdir())]
    got.append(during('c1', False))
    built = [hashlib.sha256(keep).hexdigest(), 'read-only']
    check('snapshot_check: the theorem checked by Lean on the snapshot: exit 0, the snapshot '
          'removed (the control); M/W.olean appended to during the check: not credited, the '
          'check having read the snapshot\'s bytes (the built ones, read-only), the snapshot '
          'removed', got, [0, 0, None, [], 1, [sweep_closure.DURING, None, built, []]])
    check('snapshot_check: M/W.olean appended to during the check and put back before it ends: '
          'checked and credited (the check read the snapshot\'s bytes, the built ones, of the '
          'digest recorded), the snapshot removed',
          during('c2', True), [None, 0, built, []])
    records(env, cl, th, dth, snaps)
    packages(env, snaps)
    headers(env, snaps)
    owners(env, snaps)
    hash_files(env, cl, th, dth, snaps)
    tools(env, cl, th, dth, snaps)
    prefixes(env)
    (cl / 'M' / 'W.lean').write_text('import M.A\ndef w := a\n')
    run = {}
    mods = sorted(W.built(cl, th, run))
    ol = W.oleans(cl, th, run)
    got = [W.header((cl / 'M' / 'W.lean').read_text())[0], [m for m in mods if m[:2] == 'M.'],
           str(cl / W.OLEAN / 'M' / 'B.olean') in run['files'], 'Init' in mods, len(ol)]
    (cl / 'M' / 'B.lean').unlink()
    got.append(env['result'](lambda: sorted(m for m in W.built(cl, th, {}) if m[:2] == 'M.')))
    check('built: M/W.lean without the `import M.B` its .olean has: the closure read from the '
          '.olean files holds M.B, its .olean hashed (and the toolchain\'s Init); M/B.lean '
          'removed: M.B still read from its .olean',
          got, [['M.A'], ['M.A', 'M.B', 'M.W'], True, True, 64, ['M.A', 'M.B', 'M.W']])
    return {}


def project(o: pathlib.Path, name: str, lakefile: str, files: dict[str, str],
            git: bool = False) -> pathlib.Path:
    """The Lake project `o/name` for `headers` and `owners`: its lakefile.toml `lakefile`, this
    repository's lean-toolchain and `files` (path: text); with `git`, a git repository of one
    commit on `main` (a package a lakefile requires by `git`)."""
    d = o / name
    for f, text in files.items():
        (d / f).parent.mkdir(parents=True, exist_ok=True)
        (d / f).write_text(text)
    (d / 'lakefile.toml').write_text(lakefile)
    shutil.copy(pathlib.Path(__file__).resolve().parent.parent / 'lean-toolchain', d)
    if git:
        for a in (['init', '-q', '-b', 'main'], ['add', '.'],
                  ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'p']):
            subprocess.run(['timeout', '60', 'git', *a], cwd=d, capture_output=True)
    return d


def lake_build(d: pathlib.Path, *targets: str) -> int:
    """`lake build targets` at `d`: its exit."""
    return subprocess.run(['timeout', '600', 'lake', 'build', *targets], cwd=d,
                          capture_output=True).returncode


def proved(st: pathlib.Path, cp: pathlib.Path, text: bytes, result) -> tuple:
    """A proved row of the theorem `text` (theorems/<digest>.lean in the state `st`), its
    closure's and loader files' digests and its checker's identity those of the project `cp` now,
    and the function that replays it (`P.moved`) at `cp`: its reason, or None (kept)."""
    (st / 'theorems').mkdir(parents=True, exist_ok=True)
    d = hashlib.sha256(text).hexdigest()
    t = st / 'theorems' / f'{d}.lean'
    t.write_bytes(text)
    k = {'source': 't.mojo', 'function': 'f', 'path': 't.mojo', 'line': '1'}
    row = {'reader': 'r', 'sha256': 's', 'kernel': 'k', 'kept': P.kept_key(k),
           'via': P.via_of({}, k), 'reads': 't.mojo=D', 'theorem': d, 'witness': P.sha('w'),
           'selected': P.selected_cell({}, k, {'t.mojo': 'D'}),
           'closure': result(sweep_closure.closure, cp, t), 'olean': result(W.oleans, cp, t),
           'checker': result(sweep_closure.checker, cp, {})}
    return t, lambda: result(P.moved, st, cp, row, {'t.mojo': 'D'}, {('s', 'k'): 'w'},
                             {('s', 'k'): k}, 'r', {}, {})


def headers(env: dict, snaps: pathlib.Path) -> None:
    """`part_closure`'s checks of the headers of the closure's files as Lean's own header parser
    reads them (`sweep_closure.Headers`, cross-checked by `header`; `snaps` unused): a Lake
    project requiring a git package `R` whose R/A.lean starts `module-- comment` then `public
    import R.B` (Lean reads `module`, a line comment, then the import), its M.W importing R.A,
    built: R/B.lean in the closure; a proved row of a theorem importing M.W, replayed by
    `P.moved`: kept as built (the control); R/B.lean edited, not rebuilt: check again; put back:
    kept. Then files read by `Headers` (the project's toolchain) and by `header`: `prelude`, two
    nested comments and an escaped name; `module`, a comment, `public meta import all` and a
    line comment; `module--`, an import, then a doc comment, which ends the header (the import
    after it not read); and refused, named: `import all` without `module` and an unterminated
    comment (by Lean's parser), a line comment ended by a carriage return alone (Lean's parser
    reads it as going on to the line break, the cross-check reads the text with the return made
    a line break: the two readings apart)."""
    check, result, o = env['check'], env['result'], env['o']
    pr = project(o, 'cl-hrepo', 'name = "R"\n\n[[lean_lib]]\nname = "R"\n',
                 {'R/A.lean': 'module-- comment\npublic import R.B\npublic def ra := rb\n',
                  'R/B.lean': 'module\npublic def rb := 1\n'}, git=True)
    cp = project(o, 'cl-h', f'name = "t"\n\n[[require]]\nname = "R"\ngit = "{pr}"\nrev = "main"\n\n'
                 '[[lean_lib]]\nname = "M"\n', {'M/W.lean': 'import R.A\ndef w := ra\n'})
    b = lake_build(cp, 'M.W')
    t, moved = proved(o / 'cl-hstate', cp, b'import M.W\n\nexample : w = w := rfl\n', result)
    rb = cp / W.PACKAGES / 'R' / 'R' / 'B.lean'
    got = [b, result(lambda: sorted(sweep_closure.imports(cp, t))), moved()]
    rb.write_text('module\npublic def rb := 2\n')
    got.append(moved())
    rb.write_text('module\npublic def rb := 1\n')
    got.append(moved())
    again = 'a module the theorem imports, or a pin, changed (its import closure\'s digest)'
    check('headers: a package\'s R/A.lean starting `module-- comment` then `public import R.B` '
          '(Lean\'s parser reads the import): R/B.lean in the closure; a proved row of a theorem '
          'importing it through M.W: kept (the control); R/B.lean edited, not rebuilt: check '
          'again; put back: kept', got,
          [0, ['.lake/packages/R/R/A.lean', '.lake/packages/R/R/B.lean', 'M/W.lean'], None, again,
           None])
    hd = o / 'cl-hdr'
    hd.mkdir()
    cases = [b'prelude\nimport Init.Core /- a /- b -/ c -/ import \xc2\xabM\xc2\xbb.A\n',
             b'module\n/- x -/ public meta import all M.A -- c\nimport M.B\n',
             b'module-- c\nimport M.A\n/-- doc -/\nimport M.B\n',
             b'import all M.A\n', b'/- x\nimport M.A\n', b'-- c\rimport M.A\n']
    got, lp = [], sweep_closure.lake_path(cp)
    for i, c in enumerate(cases):
        f = hd / f'{i}.lean'
        f.write_bytes(c)
        with sweep_closure.Headers.at(lp) as h:
            got.append([result(h.read, f, f.read_text(errors='replace')),
                        W.header(f.read_text(errors='replace'))])
    why = 'raised Unbuilt: the header of {0}: Lean\'s header parser refuses it ({0}:{1})'
    check('headers: `prelude` with nested comments and an escaped name; `module` with `public '
          'meta import all` and comments; `module--`, then a doc comment ending the header; '
          'refused: `import all` without `module`, an unterminated comment (Lean\'s parser), a '
          'line comment ended by a carriage return alone (the cross-check reading the text '
          'apart)', got,
          [[['Init.Core', 'M.A'], (['Init.Core', 'M.A'], True)],
           [['Init', 'M.A', 'M.B'], (['M.A', 'M.B'], False)],
           [['Init', 'M.A'], (['M.A'], False)],
           [why.format(hd / '3.lean', '1:0: cannot use \'public\', \'meta\', or \'all\' without '
                       '\'module\''), ([], False)],
           [why.format(hd / '4.lean', '3:0: unterminated comment'), ([], False)],
           [f'raised Unbuilt: the header of {hd / "5.lean"}: Lean\'s header parser reads the '
            'imports Init, the cross-check (`header`) M.A Init', (['M.A'], False)]])


def owners(env: dict, snaps: pathlib.Path) -> None:
    """`part_closure`'s checks that a module's source and the files the loader reads for it are
    one package's, the build directories those of `lake env`'s `LEAN_PATH` (`lean_dirs`): a Lake
    project requiring a `path` package `../dep` (D.X, `def dx := 1`), its M.W importing D.X,
    built; a directory `.lake/packages/old` the manifest does not list, holding D.X too (`def dx
    := 2`, built there): no place of `lean_dirs` under it; `built` takes dep's D/X.olean; the
    snapshot check (`snaps` its snapshots' directory) of `w = 2` (true of old's D.X, false of
    dep's, the one `lake env lean` loads): Lean's check exits 1; of `w = 1`: exit 0, credited (the
    control; dep's files, outside the root, compared with Lake's record); a second listed
    package `../dep2` holding D.X too (built there, the manifest naming it): `built` refused, both
    named; dep's source directory D moved into the repository (D/X.lean there, dep's built module
    left): refused, its source and its built module not one package's."""
    import json
    check, result, o = env['check'], env['result'], env['o']
    h3 = o / 'cl-h3'
    lib = 'name = "D"\n\n[[lean_lib]]\nname = "D"\n'
    dep = project(h3, 'dep', lib, {'D/X.lean': 'def dx := 1\n'})
    lf = ('name = "t"\n\n[[require]]\nname = "D"\npath = "../dep"\n\n[[lean_lib]]\n'
          'name = "M"\n')
    cq = project(h3, 'proj', lf, {'M/W.lean': 'import D.X\ndef w := dx\n'})
    b = [lake_build(cq, 'M.W')]
    old = project(cq / W.PACKAGES, 'old', lib, {'D/X.lean': 'def dx := 2\n'})
    b.append(lake_build(old, 'D.X'))
    th, run = h3 / 'th.lean', {}
    th.write_text('import M.W\n\nexample : w = 2 := rfl\n')
    places = [x.resolve() for _, x in sweep_closure.lean_dirs(cq, run)]
    mods = result(W.built, cq, th, run)

    def snap(text: str) -> list:
        th.write_text(text)
        r = sweep_closure.snapshot_check(cq, th, hashlib.sha256(th.read_bytes()).hexdigest(), 120,
                                         None, 'o', snaps, {})[0]
        return [r.get('code'), r.get('refused'), sorted(snaps.iterdir())]
    got = [b, [str(x) for x in places if x.is_relative_to(old.resolve())], len(places),
           mods.get('D.X') if isinstance(mods, dict) else mods,
           snap('import M.W\n\nexample : w = 2 := rfl\n'),
           snap('import M.W\n\nexample : w = 1 := rfl\n')]
    dep = dep.resolve()
    dx = dep / W.OLEAN / 'D' / 'X.olean'
    check('owners: a listed `path` package ../dep and an unlisted .lake/packages/old holding the '
          'same module D.X: no place under old, three places (dep\'s, the repository\'s, the '
          'toolchain\'s); built takes dep\'s D/X.olean; the snapshot check of `w = 2` (old\'s '
          'D.X): Lean\'s check exits 1; of `w = 1`: exit 0, credited; each snapshot removed', got,
          [[0, 0], [], 3, dx, [1, None, []], [0, None, []]])
    dep2 = project(h3, 'dep2', lib, {'D/X.lean': 'def dx := 3\n'})
    lf2 = lf.replace('\n[[lean_lib]]', '\n[[require]]\nname = "D2"\npath = "../dep2"\n\n'
                     '[[lean_lib]]', 1)
    (dep2 / 'lakefile.toml').write_text(lib.replace('name = "D"\n\n', 'name = "D2"\n\n', 1))
    got, man = [lake_build(dep2, 'D.X')], cq / 'lake-manifest.json'
    keep = man.read_text()
    m = json.loads(keep)
    m['packages'].append(dict(m['packages'][0], name='D2', dir='../dep2'))
    (cq / 'lakefile.toml').write_text(lf2)
    man.write_text(json.dumps(m))
    got.append(result(W.built, cq, th, {}))
    (cq / 'lakefile.toml').write_text(lf)
    man.write_text(keep)
    shutil.move(dep / 'D', cq / 'D')
    got.append(result(W.built, cq, th, {}))
    shutil.move(cq / 'D', dep / 'D')
    two = (f'raised Unbuilt: the module D.X: 2 build directories hold D ({dep / W.OLEAN}, '
           f'{dep2.resolve() / W.OLEAN})')
    check('owners: a second listed package ../dep2 holding D.X too: built refused, both named; '
          'dep\'s source D/X.lean moved into the repository, dep\'s built module left: refused '
          '(not one package\'s)', got,
          [0, two, f'raised Unbuilt: the module D.X: its built module is the package at {dep}\'s '
           f'({dx}), its source the repository\'s: not one package\'s '
           f'({sweep_closure.LAYOUT})'])


def hash_files(env: dict, cl: pathlib.Path, th: pathlib.Path, dth: str,
               snaps: pathlib.Path) -> None:
    """`part_closure`'s checks of a module's `.hash` file as Lake reads it (`recorded`,
    SweepImports.lean's `cachedHash`), on its built project `cl` and theorem `th` (digest `dth`,
    importing M.W), M/A.olean and its .trace as built: M/A.olean.hash rewritten as its hash and a
    line break (17 bytes, which Lake's parser refuses: Lake's `Hash.load?` gives none, as for a
    missing file): refused, the file and the parser's refusal named; M/A.olean.hash removed (the
    trace naming the .olean's hash): checked and credited, as before the change; put back:
    credited (the control). Each snapshot removed; the `.hash` file after each check the one Lake
    writes (the snapshot is taken first; `unbuilt`'s `lake build --no-build` then writes a missing
    or refused `.hash` again, `Lake.fetchFileHash`, Lake/Build/Common.lean:414)."""
    check, hf = env['check'], cl / W.OLEAN / 'M' / 'A.olean.hash'
    keep = hf.read_bytes()

    def snap() -> list:
        res = sweep_closure.snapshot_check(cl, th, dth, 120, None, 'h', snaps, {})[0]
        return [res.get('refused'), res.get('code'), sorted(snaps.iterdir()),
                hf.read_bytes() if hf.is_file() else None]
    try:
        hf.write_bytes(keep + b'\n')
        got = [snap()]
        hf.unlink(missing_ok=True)
        got.append(snap())
    finally:
        hf.write_bytes(keep)
    got.append(snap())
    check('snapshot_check: M/A.olean.hash as its hash and a line break (Lake\'s parser refuses '
          'it; Hash.load? reads it as missing): refused, named; removed: checked and credited; '
          'put back: credited (the control); each snapshot removed; the .hash Lake\'s own after '
          'each check (`lake build --no-build` writes it again)', got,
          [[f'the witness: the built module {W.OLEAN}/M/A.olean is not the output Lake recorded '
            'at its build (its `.hash` file is not one Lake reads: Lake\'s parser refuses its 17 '
            'bytes (not 16 hexadecimal digits)): not checked, not credited', None, [], keep],
           [None, 0, [], keep], [None, 0, [], keep]])


def tools(env: dict, cl: pathlib.Path, th: pathlib.Path, dth: str, snaps: pathlib.Path) -> None:
    """`part_closure`'s checks of the `lean` binary and the libraries it loads (`lean_bins`), on
    its built project `cl` and theorem `th` (digest `dth`): the check's result names the binary
    (resolved, its SHA-256 from its bytes) first, then the libraries `ldd` gives (libleanshared.so
    and libc.so.6 among them), each in the run's `tools` (the control); with the toolchain's
    `bin/lean` copied to another prefix beside links to the entries of the toolchain's `lib/lean`
    (its libraries and modules; `run['prefix']` that copy, the run's places kept): the copy named
    first, each library by the file the link resolves to (the same lines as the toolchain's),
    checked; a byte appended to the copy during the check (a wrapper that writes it, then runs the
    check): refused, named; the link to libleanshared.so removed: `lean_bins` refuses the line
    `ldd` gives for it."""
    check, run = env['check'], {}
    res = sweep_closure.snapshot_check(cl, th, dth, 120, None, 'l0', snaps, run)[0]
    real = pathlib.Path(run['prefix']) / 'bin' / 'lean'
    lines = res.get('lean', ())
    names = [pathlib.Path(x.split('\t')[0]).name for x in lines]
    first = f'{real.resolve()}\t{hashlib.sha256(real.read_bytes()).hexdigest()}'
    got = [[res.get('code'), lines[:1] == (first,), 'libleanshared.so' in names,
            'libc.so.6' in names, run.get('tools') == set(lines)]]
    fp = env['o'] / 'lean-copy'
    (fp / 'bin').mkdir(parents=True)
    (fp / 'lib' / 'lean').mkdir(parents=True)
    fb = fp / 'bin' / 'lean'
    shutil.copy(real, fb)
    for f in sorted((real.parent.parent / 'lib' / 'lean').iterdir()):
        # each entry of the toolchain's lib/lean: its libraries, and the modules `lean --run` loads
        (fp / 'lib' / 'lean' / f.name).symlink_to(f)
    run['prefix'] = str(fp)

    def wrapped(name: str, append: bool) -> list:
        # the wrapper appends a byte to the copy with `append`, then runs the check
        w = env['o'] / f'lean-{name}.sh'
        w.write_text('#!/bin/sh\nlog=$1\nshift\n' + (f'printf x >> {fb}\n' if append else '')
                     + '"$@" > "$log" 2>&1\necho $? > "$log.exit"\n')
        w.chmod(0o755)
        r = sweep_closure.snapshot_check(cl, th, dth, 120, f'{w} {env["o"]}/lean-{{n}}.log', name,
                                         snaps, run)[0]
        return [r.get('refused'), r.get('code'), (r.get('lean') or ())[:1], (r.get('lean') or
                ())[1:] == lines[1:], sorted(snaps.iterdir())]
    sha = hashlib.sha256(fb.read_bytes()).hexdigest()
    got.append(wrapped('l1', False))
    got.append(wrapped('l2', True))
    (fp / 'lib' / 'lean' / 'libleanshared.so').unlink()
    got.append(env['result'](sweep_closure.lean_bins, {'prefix': str(fp)}))
    check('snapshot_check: the lean binary (resolved, its SHA-256) first in the result, then its '
          'libraries (libleanshared.so, libc.so.6), all in the run\'s tools (the control); a '
          'copy of the binary beside links to the libraries: the copy named, the libraries by '
          'the files the links resolve to, checked; a byte appended to the copy during the check: '
          'refused, named; the link to libleanshared.so removed: refused, ldd\'s line named',
          got, [[0, True, True, True, True], [None, 0, (f'{fb.resolve()}\t{sha}',), True, []],
                ['the witness: the `lean` binary or a library it loads changed during the check '
                 '(hashed again after it): not credited', None, (), False, []],
                f'raised Unbuilt: the libraries of {fb}: `ldd` gives '
                "'libleanshared.so => not found'"])


def prefixes(env: dict) -> None:
    """`part_closure`'s check of `dir_prefix`, by which `snapshot` finds a file's build directory
    and its path under it: for each file and directory below, `str(f).startswith(dir_prefix(b))`
    is `f.is_relative_to(b)` and the rest of `str(f)` is `str(f.relative_to(b))`; among them a
    directory whose path is the beginning of another's text (`/a/b`, `/a/bc`), the root, and
    relative paths beside absolute ones."""
    pairs = [('/a/b/x.olean', '/a/b'), ('/a/bc/x.olean', '/a/b'), ('/a/b/c/d.ir', '/a/b'),
             ('/x.olean', '/'), ('/a/b.olean', '/a/b'), ('a/b/x.olean', 'a/b'),
             ('/a/b/x.olean', 'a/b'), ('a/b/x.olean', '/a/b'), ('a/bc/x.olean', 'a/b')]
    got, want = [], []
    for f, b in pairs:
        fp, bp, u = pathlib.Path(f), pathlib.Path(b), sweep_closure.dir_prefix(pathlib.Path(b))
        got.append([str(fp).startswith(u), str(fp)[len(u):] if str(fp).startswith(u) else None])
        want.append([fp.is_relative_to(bp), str(fp.relative_to(bp)) if fp.is_relative_to(bp)
                     else None])
    env['check']('snapshot: a file\'s build directory found by its path\'s text (`dir_prefix`): '
                 'the same as pathlib\'s `is_relative_to` and `relative_to` for nine files and '
                 'directories, /a/bc/x.olean not under /a/b, every file under the root',
                 got, want)


def packages(env: dict, snaps: pathlib.Path) -> None:
    """`part_closure`'s checks of the closure's package sources (`snaps` its snapshots'
    directory), on a second Lake project in the temporary directory that requires a package `P`
    (a git repository there, its module `P.A`; Lake clones it into `.lake/packages/P` and lists
    it in lake-manifest.json) and whose `M.W` imports `P.A`, built by `lake build M.W`; a proved
    row of a theorem importing M.W (its closure's and loader files' digests those of the tree as
    built), replayed by `P.moved`: the tree as built keeps it (the control); P/A.lean edited in
    the package's checkout, its object and the manifest untouched: check again (the closure's
    digest holds the package's sources); the edit put back: kept; the repository's M/W.lean
    edited: check again (the control, as before). A module whose source is in no package the
    manifest lists, `Q.X` in `.lake/packages/Q`, imported by the repository's M/U.lean: with no
    lakefile naming the directory (no directory of Lake's source path holds it), the closure of
    a theorem importing M.U refused and its snapshot check refused, unrun, no snapshot left; with
    the repository's lakefile giving it as a library's source directory (on Lake's path, in no
    listed package): the closure refused."""
    check, result, o = env['check'], env['result'], env['o']
    pr, cp, st = o / 'cl-prepo', o / 'cl-pk', o / 'cl-state'
    tc = pathlib.Path(__file__).resolve().parent.parent / 'lean-toolchain'
    (pr / 'P').mkdir(parents=True)
    (pr / 'lakefile.toml').write_text('name = "P"\n\n[[lean_lib]]\nname = "P"\n')
    shutil.copy(tc, pr)
    (pr / 'P' / 'A.lean').write_text('def pa := 1\n')
    for a in (['init', '-q', '-b', 'main'], ['add', '.'],
              ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'p']):
        subprocess.run(['timeout', '60', 'git', *a], cwd=pr, capture_output=True)
    (cp / 'M').mkdir(parents=True)
    lf = (f'name = "t"\n\n[[require]]\nname = "P"\ngit = "{pr}"\nrev = "main"\n\n'
          '[[lean_lib]]\nname = "M"\n')
    (cp / 'lakefile.toml').write_text(lf)
    shutil.copy(tc, cp)
    w = cp / 'M' / 'W.lean'
    w.write_text('import P.A\ndef w := pa\n')
    b = subprocess.run(['timeout', '600', 'lake', 'build', 'M.W'], cwd=cp,
                       capture_output=True).returncode
    (st / 'theorems').mkdir(parents=True)
    text = b'import M.W\n\nexample : w = 1 := rfl\n'
    d = hashlib.sha256(text).hexdigest()
    t = st / 'theorems' / f'{d}.lean'
    t.write_bytes(text)
    k = {'source': 't.mojo', 'function': 'f', 'path': 't.mojo', 'line': '1'}
    row = {'reader': 'r', 'sha256': 's', 'kernel': 'k', 'kept': P.kept_key(k),
           'via': P.via_of({}, k), 'reads': 't.mojo=D', 'theorem': d, 'witness': P.sha('w'),
           'selected': P.selected_cell({}, k, {'t.mojo': 'D'}),
           'closure': result(sweep_closure.closure, cp, t), 'olean': result(W.oleans, cp, t),
           'checker': result(sweep_closure.checker, cp, {})}

    def moved():
        return result(P.moved, st, cp, row, {'t.mojo': 'D'}, {('s', 'k'): 'w'}, {('s', 'k'): k},
                      'r', {}, {})
    src = cp / W.PACKAGES / 'P' / 'P' / 'A.lean'
    keep = {f: f.read_bytes() for f in (cp / 'lake-manifest.json',
                                        cp / W.PACKAGES / 'P' / W.OLEAN / 'P' / 'A.olean')}
    got = [b, moved()]
    src.write_text('def pa := 2\n')
    got += [moved(), all(f.read_bytes() == v for f, v in keep.items())]
    src.write_text('def pa := 1\n')
    got.append(moved())
    w.write_text('import P.A\ndef w := pa\n-- edited\n')
    got.append(moved())
    w.write_text('import P.A\ndef w := pa\n')
    again = 'a module the theorem imports, or a pin, changed (its import closure\'s digest)'
    check('closure: a proved row of a theorem importing a package\'s module through M.W: kept '
          '(the control); the package\'s source P/A.lean edited, its object and the manifest '
          'untouched: check again; put back: kept; the repository\'s M/W.lean edited: check '
          'again (the control)', got, [0, None, again, True, None, again])
    (cp / W.PACKAGES / 'Q' / 'Q').mkdir(parents=True)
    (cp / W.PACKAGES / 'Q' / 'Q' / 'X.lean').write_text('def qx := 1\n')
    (cp / 'M' / 'U.lean').write_text('import Q.X\ndef u := qx\n')
    tu = st / 'theorems' / 'u.lean'
    tu.write_text('import M.U\n\nexample : u = 1 := rfl\n')
    du = hashlib.sha256(tu.read_bytes()).hexdigest()
    got = [result(sweep_closure.closure, cp, tu),
           sweep_closure.snapshot_check(cp, tu, du, 120, None, 'u', snaps, {})[0],
           sorted(snaps.iterdir())]
    (cp / 'lakefile.toml').write_text(lf + '\n[[lean_lib]]\nname = "Q"\n'
                                      'srcDir = ".lake/packages/Q"\n')
    try:
        got.append(result(sweep_closure.closure, cp, tu))
    finally:
        (cp / 'lakefile.toml').write_text(lf)
    no = ('the module Q.X: no source directory Lake gives (the repository\'s, or a package\'s '
          'that lake-manifest.json lists) holds Q')
    check('closure: a module whose source is in no package lake-manifest.json lists (Q.X in '
          '.lake/packages/Q, imported by M/U.lean): no lakefile naming it, the closure refused, '
          'the snapshot check refused, unrun, no snapshot left; the repository\'s lakefile giving '
          'its directory as a library\'s source directory: the closure refused', got,
          [f'raised Unbuilt: {no}', {'refused': f'the witness: {no}: not checked, not credited'},
           [], 'raised Unbuilt: the module Q.X: its source directory .lake/packages/Q is in no '
           'package lake-manifest.json lists'])


def records(env: dict, cl: pathlib.Path, th: pathlib.Path, dth: str, snaps: pathlib.Path) -> None:
    """`part_closure`'s checks of Lake's record of the built modules and of the snapshot hashed
    again, on its built project `cl` and theorem `th` (digest `dth`, importing M.W): a second
    project like it (M/A.lean and M/W.lean with one more definition each), built; its M/A.olean
    put over the first's, M/A.trace and M/A.olean.hash as built: `lake build --no-build`
    accepts it (`unbuilt` None), the snapshot check refuses it (its hash by Lake's function is
    not the one its trace records); its M/W.olean and M/W.olean.hash put over the first's (the
    top module's own hash is in no trace `unbuilt` compares): refused; the built files put back:
    checked and credited (the control). Files of the loader's suffixes beside M/W.olean that no
    build wrote, none of which the loader reads: credited; with an .ir.sig among them, or an
    .ir.hash Lake's parser refuses beside the unread .ir: refused.
    Then through a wrapper that, before the check, makes the snapshot's M/A.olean writable,
    writes the other build's M/A.olean into it and makes it read-only again: Lean's check exits 0
    and the row is refused (the snapshot hashed again after the check); the same wrapper writing
    the file's own bytes: credited (the control). Each snapshot removed."""
    check, o = env['check'], env['o']
    cl2, ob = o / 'cl2', cl / W.OLEAN / 'M'
    ob2 = cl2 / W.OLEAN / 'M'
    (cl2 / 'M').mkdir(parents=True)
    for f in ('lakefile.toml', 'lean-toolchain', 'M/B.lean'):
        shutil.copy(cl / f, cl2 / f)
    (cl2 / 'M' / 'A.lean').write_text('def a := 1\ndef extra := 3\n')
    (cl2 / 'M' / 'W.lean').write_text('import M.A\nimport M.B\ndef w := a\ndef w2 := 2\n')
    b = subprocess.run(['timeout', '600', 'lake', 'build', 'M.W'], cwd=cl2, capture_output=True,
                       text=True).returncode
    keep = {f: (ob / f).read_bytes() for f in ('A.olean', 'A.olean.hash', 'W.olean',
                                               'W.olean.hash')}

    def swapped(*fs: str) -> list:
        for f in fs:
            shutil.copyfile(ob2 / f, ob / f)
        try:
            res = sweep_closure.snapshot_check(cl, th, dth, 120, None, 'r', snaps, {})[0]
            return [sweep_closure.unbuilt(cl, th), res.get('refused'), res.get('code'),
                    sorted(snaps.iterdir())]
        finally:
            for f, v in keep.items():
                (ob / f).write_bytes(v)

    def lake(d: pathlib.Path, m: str) -> str:
        return (d / f'{m}.olean.hash').read_text().strip()

    def other(m: str, d: pathlib.Path) -> str:
        return (f'the witness: the built module {W.OLEAN}/M/{m}.olean is not the output Lake '
                f'recorded at its build (its hash {lake(ob2, m)}, the one recorded {lake(d, m)}): '
                'not checked, not credited')
    got = [b, swapped('A.olean'), swapped('W.olean', 'W.olean.hash'), swapped()]
    check('snapshot_check: an .olean of another build of its module put over the built one, its '
          'trace and .hash as built: accepted by `lake build --no-build`, refused (its hash not '
          'the one its trace records); the top module\'s .olean and .hash both of another build: '
          'refused; the built files put back: checked and credited (the control); each snapshot '
          'removed', got,
          [0, [None, other('A', ob), None, []], [None, other('W', ob), None, []],
           [None, None, 0, []]])

    def sides(*xs: str) -> list:
        # files of the loader's suffixes beside M/W.olean that no build wrote
        for x in xs:
            (ob / f'W{x}').write_bytes(b's')
        try:
            res = sweep_closure.snapshot_check(cl, th, dth, 120, None, 'r', snaps, {})[0]
            return [res.get('refused'), res.get('code'), sorted(snaps.iterdir())]
        finally:
            for x in xs:
                (ob / f'W{x}').unlink()
    check('snapshot_check: an .olean.server, an .olean.private and an .ir beside M/W.olean that '
          'no build wrote (M.W no `module`, no .ir.sig: the loader reads none): checked and '
          'credited; with an .ir.sig beside them (the loader reads it and the .ir): refused, Lake '
          'having no record of the .ir; an .ir with no .ir.sig and an .ir.hash Lake\'s parser '
          'refuses: refused, the .hash named; each snapshot removed',
          [sides('.olean.server', '.olean.private', '.ir'),
           sides('.olean.server', '.olean.private', '.ir', '.ir.sig'), sides('.ir', '.ir.hash')],
          [[None, 0, []], [f'the witness: the built module {W.OLEAN}/M/W.ir is not the output '
                           'Lake recorded at its build (Lake has no record of it (no `.trace`, '
                           'or no such output in it)): not checked, not credited', None, []],
           [f'the witness: the built module {W.OLEAN}/M/W.ir is not the output Lake recorded at '
            'its build (its `.hash` file is not one Lake reads: Lake\'s parser refuses its 1 '
            'bytes (not 16 hexadecimal digits)): not checked, not credited', None, []]])

    def rewrite(name: str, src: pathlib.Path) -> list:
        # the wrapper writes `src`'s bytes into the snapshot's M/A.olean (the first directory of
        # the check's LEAN_PATH, the repository's), its mode put back, then runs the check
        s = o / f'cl-{name}.sh'
        s.write_text('#!/bin/sh\nlog=$1\nshift\nfor a in "$@"; do case "$a" in LEAN_PATH=*) '
                     'lp=${a#LEAN_PATH=};; esac; done\nf="${lp%%:*}/M/A.olean"\n'
                     f'chmod u+w "$f"\ncat {src} > "$f"\nchmod a-w "$f"\n'
                     '"$@" > "$log" 2>&1\necho $? > "$log.exit"\n')
        s.chmod(0o755)
        res = sweep_closure.snapshot_check(cl, th, dth, 120, f'{s} {o}/cl-{{n}}.log', name, snaps,
                                           {})[0]
        ex = o / f'cl-{name}.log.exit'
        return [res.get('refused'), ex.read_text().strip() if ex.is_file() else None,
                sorted(snaps.iterdir())]
    check('snapshot_check: the snapshot\'s M/A.olean made writable during the check, another '
          'build\'s bytes written into it and its mode put back: Lean\'s check exits 0, refused '
          '(the snapshot hashed again after the check); its own bytes written so: credited (the '
          'control); each snapshot removed',
          [rewrite('r1', ob2 / 'A.olean'), rewrite('r2', ob / 'A.olean')],
          [['the witness: the snapshot\'s file 0/M/A.olean changed during the check (hashed '
            'again after it): not credited', '0', []], [None, '0', []]])


def part_nearest(env: dict) -> dict:
    """Each resolver reads a name by its nearest binding at the use (`nearest_binding`), for
    the row of a.mojo's `k` and the test t.mojo: a module's `comptime N = 1` (`= 8` for a
    buffer's size) beside a function's `from sizes import N`, of no file read and of a file that
    binds N, read as the launch's grid (`one`), as a buffer's size (the argument reader); a
    module's `comptime K = k` beside a function's `from b import k as K`, launched
    (`kernel_at`); the module's `def f(n: Int)` beside a function's `from effects import bump as
    f`, bump taking `mut n`, called before `grid_dim=n` (the write check, `callee_defs`); a
    function's `from widths import DType` (`bound`, `shadowed`); a module's `var ctx =
    DeviceContext()` beside a function's `from other import ctx`, the allocation's receiver
    (`type_of`): each unresolved, the import named, never the module's binding; the same names
    as a launcher's compile-time parameter, called with another value: N at 2 and at 4 (the
    instantiation at the followed call), K with b's k, f with bump, DType and ctx (unresolved,
    the parameter named), never the module's binding; the controls, each without the import or
    with the parameter of another name (the module's binding)."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    hd = 'from max.gpu.host import DeviceContext\nfrom a import k\n'
    main = ('\ndef main():\n{imp}    with DeviceContext() as ctx:\n        var n = 1\n{pre}'
            '        var buf = ctx.enqueue_create_buffer[DType.float32]({size})\n'
            '        ctx.enqueue_function[{kern}](buf, grid_dim={grid}, block_dim=4)\n')
    wrap = ('\ndef launch[{par}]({ctx}):\n    var n = 1\n{pre}'
            '    var buf = ctx.enqueue_create_buffer[DType.float32]({size})\n'
            '    ctx.enqueue_function[{kern}](buf, grid_dim={grid}, block_dim=4)\n\n'
            'def main():\n    with DeviceContext() as ctx:\n        launch[{arg}](ctx)\n')
    bare = ('\ndef main():\n{imp}    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
            '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n')

    def m(imp: str = '', **kw) -> str:
        return main.format(**{'imp': imp, 'pre': '', 'size': '8', 'kern': 'k', 'grid': '1',
                              **kw})

    def w(par: str, arg: str, **kw) -> str:
        return wrap.format(**{'par': par, 'arg': arg, 'ctx': 'ctx: DeviceContext', 'pre': '',
                              'size': '8', 'kern': 'k', 'grid': '1', **kw})
    eff = {'effects.mojo': 'def bump(mut n: Int):\n    n += 1\n'}
    f = 'def f(n: Int):\n    pass\n'
    one, eight, kk = hd + 'comptime N = 1\n', hd + 'comptime N = 8\n', hd + 'comptime K = k\n'
    other = hd + 'from b import k as other\ncomptime K = k\n'
    ctx = hd + 'var ctx = DeviceContext()\n'
    cases = {
        'one': ({}, one + m('    from sizes import N\n', grid='N')),
        'one, read': ({'sizes.mojo': 'comptime N = 2\n'},
                      one + m('    from sizes import N\n', grid='N')),
        'buffer': ({}, eight + m('    from sizes import N\n', size='N')),
        'kernel': ({}, kk + m('    from b import k as K\n', kern='K')),
        'write': (eff, hd + f + m('    from effects import bump as f\n', pre='        f(n)\n',
                                  grid='n')),
        'builtin': ({}, hd + m('    from widths import DType\n')),
        'receiver': ({}, ctx + bare.format(imp='    from other import ctx\n')),
        'p one': ({}, one + w('N: Int', '2', grid='N')),
        'p buffer': ({}, eight + w('N: Int', '4', size='N')),
        'p kernel': ({}, other + w('K: AnyType', 'other', kern='K')),
        'p write': (eff, hd + 'from effects import bump\n' + f + w('f: AnyType', 'bump',
                                                                     pre='    f(n)\n', grid='n')),
        'p builtin': ({}, hd + w('DType: AnyType', 'Int')),
        'p receiver': ({}, hd + w('ctx: AnyType', 'Int', ctx='')),
        'c one': ({}, one + m(grid='N')), 'c buffer': ({}, eight + m(size='N')),
        'c kernel': ({}, kk + m(kern='K')),
        'c write': (eff, hd + f + m(pre='        f(n)\n', grid='n')),
        'c builtin': ({}, hd + m()), 'c receiver': ({}, ctx + bare.format(imp='')),
        'c p one': ({}, one + w('M: Int', '2', grid='N')),
        'c p buffer': ({}, eight + w('M: Int', '4', size='N')),
        'c p kernel': ({}, other + w('T: AnyType', 'other', kern='K')),
        'c p write': (eff, hd + 'from effects import bump\n' + f + w('T: AnyType', 'bump',
                                                                       pre='    f(n)\n',
                                                                       grid='n')),
        'c p builtin': ({}, hd + w('T: AnyType', 'Int')),
        'c p receiver': ({}, hd + 'var ctx = DeviceContext()\n' + w('T: AnyType', 'Int',
                                                                      ctx=''))}
    with tempfile.TemporaryDirectory() as d:
        got = {n: bound_row(pathlib.Path(d) / n.replace(' ', '_').replace(',', ''),
                            {'a.mojo': k, 'b.mojo': k, **more, 't.mojo': t}, 't.mojo')[0]
               for n, (more, t) in cases.items()}
    ok = 'grid {} 1 1; block 4 1 1; buf 4 {}'
    imp = ('unresolved: {} (bound at its use in t.mojo by the import `from {} import {}` in the '
           'scope at t.mojo:{}: {})')
    nofile = 'a module of which no file is read'
    wr = ('unresolved: n (written after the binding that reaches its use, at t.mojo:{}: an '
          'argument of f{}: the step does not follow writes)')
    dt = ('unresolved: `DType.float32` (DType is not the builtin there: a binding or an import of '
          'DType reaches its use in t.mojo; the step reads the widths of the builtin DType only)')
    check('nearest: a function\'s import nearer the use than the module\'s binding, read by each '
          'resolver (the grid, a buffer\'s size, the kernel, a callee\'s convention, the builtin '
          'DType, the receiver\'s type): unresolved, the import named, never the module\'s '
          'binding; the controls, no import: the module\'s binding',
          [got[n] for n in ('one', 'one, read', 'buffer', 'kernel', 'write', 'builtin',
                            'receiver', 'c one', 'c buffer', 'c kernel', 'c write', 'c builtin',
                            'c receiver')],
          [imp.format('N', 'sizes', 'N', 5, nofile),
           imp.format('N', 'sizes', 'N', 5, 'a value of sizes.mojo, another file, which the '
                      'step does not follow'), imp.format('N', 'sizes', 'N', 5, nofile),
           'unresolved: no enqueue_function of k in t.mojo; no enqueue_function of k in a.mojo',
           wr.format(10, ' under its `mut n` parameter'), dt, got['receiver'],
           ok.format(1, 8), ok.format(1, 8), ok.format(1, 8), ok.format(1, 8), ok.format(1, 8),
           ok.format(1, 8)])
    check('nearest: the receiver whose nearest binding is a function\'s import (not the '
          'module\'s DeviceContext): unresolved', got['receiver'].startswith('unresolved: '),
          True)
    check('nearest: a launcher\'s compile-time parameter of the name, nearer the use than the '
          'module\'s binding: N at the call\'s 2 and 4 (the grid, a buffer\'s size), K called '
          'with b\'s k, f with bump, DType, ctx (unresolved, the parameter named), never the '
          'module\'s binding; the controls, a parameter of another name: the module\'s binding',
          [got[n] for n in ('p one', 'p buffer', 'p kernel', 'p write', 'p builtin', 'c p one',
                            'c p buffer', 'c p kernel', 'c p write', 'c p builtin',
                            'c p receiver')],
          [ok.format(2, 8), ok.format(1, 4),
           'unresolved: the launch at t.mojo:9 names its kernel `K`, a parameter of launch '
           '(t.mojo:6) the step does not follow, so it may be k',
           wr.format(9, ', which the files read do not define (its parameter\'s convention '
                     'unknown)'), dt, ok.format(1, 8), ok.format(1, 8), ok.format(1, 8),
           ok.format(1, 8), ok.format(1, 8), ok.format(1, 8)])
    check('nearest: the launcher\'s parameter `ctx: AnyType` as the allocation\'s receiver: '
          'unresolved', got['p receiver'].startswith('unresolved: '), True)
    return {}


def part_forms(env: dict) -> dict:
    """The parser's scopes by offsets, every argument list a call, every launching form of the
    pinned DeviceContext and every pinned name by the file its binding reaches, for the row of
    a.mojo's `k` and the test t.mojo (beside a module's `comptime N = 1`). Scopes: a one-line `def
    forward(...): launch(ctx, N)` called with 2, a one-line `if` suite and a one-line `with` suite
    holding that call: the launch's grid 2 (the parameter), never the module's 1; a `var N = 2` in a
    one-line `if` or `with` suite, the launch after the suite: 1 (the module's: the suite's binding
    ends with it), its use inside the suite 2; the control, the multi-line `def`: 2. Calls:
    `(bump)(n)`, `get_mutator()(n)` and `fs[0](n)` before `grid_dim=n` (bump takes `mut n`):
    unresolved, the callee expression named; the control `(show)(n)` (show takes `n` by read):
    unresolved too (a parenthesized callee is not resolved), `show(n)`: grid 1. Launching forms: a
    handle `compile_function[k]()` launched by `enqueue_function(f, ...)` at grid 2 beside a
    bracketed launch at grid 1: unresolved (two launches); the handle alone, and inline: grid 2; a
    handle bound twice, an `enqueue_closure` beside the bracket, a launch of a handle the step does
    not read (`cfg`): unresolved; a launch at grid 3 in exports.mojo, the module the test imports
    `k` from, beside the test's at 1: unresolved (the two witnesses named), the file read; the
    control, the bracket alone: grid 1. Pins: a local max/gpu/host.mojo beside the test defining its
    own `Dim` or `DeviceContext`, a local max/gpu/host/__init__.mojo re-exporting a local `Dim`, a
    local `Dim` imported from dim.mojo, a local std/math.mojo with its own `ceildiv`: unresolved,
    the file named; the controls, `Dim` from max.gpu.host and `ceildiv` from std.math of no file in
    the trees: grid 2."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    hd = 'from max.gpu.host import DeviceContext\nfrom a import k\n'
    one = hd + 'comptime N = 1\n'
    launch = ('\ndef launch(ctx: DeviceContext, N: Int) raises:\n'
              '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
              '    ctx.enqueue_function[k](buf, grid_dim=N, block_dim=4)\n')
    fwd = '\ndef main() raises:\n    with DeviceContext() as ctx:\n        forward(ctx, 2)\n'
    late = '\ndef main() raises:\n    with DeviceContext() as ctx:\n'
    eff = {'effects.mojo': 'def bump(mut n: Int):\n    n += 1\n\ndef show(n: Int):\n    pass\n'
                           '\ndef get_mutator() -> AnyType:\n    return bump\n'}
    run = (hd + 'from effects import bump, show, get_mutator\n\ndef main():\n    with '
           'DeviceContext() as ctx:\n        var n = 1\n        {}\n'
           '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
           '        ctx.enqueue_function[k](buf, grid_dim=n, block_dim=4)\n')
    buf = '        var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
    br = '        ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
    hl = ('        var f = ctx.compile_function[k]()\n'
          '        ctx.enqueue_function(f, buf, grid_dim=2, block_dim=4)\n')
    main = late + buf
    dim = '        ctx.enqueue_function[k](buf, grid_dim=Dim(2), block_dim=4)\n'
    cdiv = '        ctx.enqueue_function[k](buf, grid_dim=ceildiv(8, 4), block_dim=4)\n'
    hdim = 'from max.gpu.host import DeviceContext, Dim\nfrom a import k\n'
    hstd = hd + 'from std.math import ceildiv\n'
    cases = {
        's def': ({}, one + launch + '\ndef forward(ctx: DeviceContext, N: Int) raises: '
                  'launch(ctx, N)\n' + fwd),
        's if': ({}, one + launch + '\ndef forward(ctx: DeviceContext, N: Int) raises:\n'
                 '    if True: launch(ctx, N)\n' + fwd),
        's with': ({}, one + launch + '\ndef forward(c: DeviceContext, N: Int) raises:\n'
                   '    with DeviceContext() as ctx: launch(ctx, N)\n' + fwd),
        's if decl': ({}, one + launch + late + '        if True: var N = 2\n'
                      '        launch(ctx, N)\n'),
        's if use': ({}, one + launch + late + '        if True: var M = 2; launch(ctx, M)\n'),
        's with decl': ({}, one + launch + late + '    with DeviceContext() as ctx: var N = 2\n'
                        '    with DeviceContext() as ctx:\n        launch(ctx, N)\n'),
        'c s def': ({}, one + launch + '\ndef forward(ctx: DeviceContext, N: Int) raises:\n'
                    '    launch(ctx, N)\n' + fwd),
        'w paren': (eff, run.format('(bump)(n)')),
        'w result': (eff, run.format('get_mutator()(n)')),
        'w item': (eff, run.format('var fs = [bump]\n        fs[0](n)')),
        'c w paren': (eff, run.format('(show)(n)')), 'c w show': (eff, run.format('show(n)')),
        'l beside': ({}, hd + main + br + hl), 'l alone': ({}, hd + main + hl),
        'l inline': ({}, hd + main + '        ctx.enqueue_function(ctx.compile_function[k](), '
                     'buf, grid_dim=2, block_dim=4)\n'),
        'l rebound': ({}, hd + main + '        var f = ctx.compile_function[k]()\n'
                      '        f = ctx.compile_function[k]()\n'
                      '        ctx.enqueue_function(f, buf, grid_dim=2, block_dim=4)\n' + br),
        'l closure': ({}, hd + main + br + '        ctx.enqueue_closure[k](grid_dim=2, '
                      'block_dim=4)\n'),
        'l config': ({}, hd + main + br + '        ctx.enqueue_function(cfg, f, buf)\n'),
        'l exports': ({'exports.mojo': 'from a import k\nfrom max.gpu.host import DeviceContext'
                       '\n\ndef run(ctx: DeviceContext) raises:\n    var buf = '
                       'ctx.enqueue_create_buffer[DType.float32](8)\n    '
                       'ctx.enqueue_function[k](buf, grid_dim=3, block_dim=4)\n'},
                      'from max.gpu.host import DeviceContext\nfrom exports import k\n' + main +
                      br),
        'c l bracket': ({}, hd + main + br),
        'p host dim': ({'max/gpu/host.mojo': 'struct Dim:\n    def __init__(out self, x: Int):\n'
                        '        pass\n'}, hdim + main + dim),
        'p host init': ({'max/gpu/host/__init__.mojo': 'from .dim import Dim\n',
                         'max/gpu/host/dim.mojo': 'struct Dim:\n    pass\n'}, hdim + main + dim),
        'p dim': ({'dim.mojo': 'struct Dim:\n    pass\n'},
                  hd + 'from dim import Dim\n' + main + dim),
        'p host ctx': ({'max/gpu/host.mojo': 'struct DeviceContext:\n    pass\n'},
                       hd + main + br),
        'p std': ({'std/math.mojo': 'def ceildiv(a: Int, b: Int) -> Int:\n    return 1\n'},
                  hstd + main + cdiv),
        'c p dim': ({}, hdim + main + dim), 'c p std': ({}, hstd + main + cdiv)}
    with tempfile.TemporaryDirectory() as d:
        got = {n: bound_row(pathlib.Path(d) / n.replace(' ', '_'),
                            {'a.mojo': k, **more, 't.mojo': t}, 't.mojo')
               for n, (more, t) in cases.items()}
    ok = 'grid {} 1 1; block 4 1 1; buf 4 8'
    check('forms: a one-line def, if suite and with suite calling the launcher with the '
          'parameter N at 2, beside a module\'s N = 1: 2; a var N = 2 in a one-line if or with '
          'suite read after it: the module\'s 1, inside it 2; the control, a multi-line def: 2',
          [got[n][0] for n in ('s def', 's if', 's with', 's if decl', 's if use',
                               's with decl', 'c s def')],
          [ok.format(2), ok.format(2), ok.format(2), ok.format(1), ok.format(2), ok.format(1),
           ok.format(2)])
    expr = ('unresolved: n (written after the binding that reaches its use, at t.mojo:{}: an '
            'argument of `{}`, a call of an expression the step does not resolve to one '
            'definition (its parameter\'s convention unknown): the step does not follow writes)')
    check('forms: (bump)(n), get_mutator()(n), fs[0](n) before grid_dim=n: unresolved, the '
          'callee named; the controls (show)(n): unresolved (a parenthesized callee not '
          'resolved), show(n): 1',
          [got[n][0] for n in ('w paren', 'w result', 'w item', 'c w paren', 'c w show')],
          [expr.format(8, '(bump)'), expr.format(8, 'get_mutator()'),
           'unresolved: n (written after the binding that reaches its use, at t.mojo:9: an '
           'argument of fs, which the files read do not define (its parameter\'s convention '
           'unknown): the step does not follow writes)', expr.format(8, '(show)'), ok.format(1)])
    two = 'unresolved: 2 different launches of k in t.mojo'
    check('forms: a compile_function handle launched at grid 2 beside a bracketed launch at 1: '
          'unresolved (two launches); the handle alone and inline: 2; the control, the bracket '
          'alone: 1',
          [got[n][0][:len(two)] if n == 'l beside' else got[n][0]
           for n in ('l beside', 'l alone', 'l inline', 'c l bracket')],
          [two, ok.format(2), ok.format(2), ok.format(1)])
    check('forms: a handle bound twice, an enqueue_closure beside the bracket, a launch of a '
          'handle the step does not read: unresolved, the use named',
          [got[n][0].startswith('unresolved: ') and ('enqueue_closure' in got[n][0]
                                                     if n == 'l closure' else True)
           for n in ('l rebound', 'l closure', 'l config')], [True, True, True])
    check('forms: a launch at grid 3 in exports.mojo, the module the test imports k from: '
          'unresolved (two launches), exports.mojo read',
          [got['l exports'][0].startswith('unresolved: the launch of k in t.mojo gives `grid 1 '
                                          '1 1; block 4 1 1; buf 4 8` and the one in '
                                          'exports.mojo gives `grid 3 1 1'),
           any(r.startswith('exports.mojo=') for r in got['l exports'][1])], [True, True])
    check('forms: a local max/gpu/host.mojo defining Dim or DeviceContext, a local '
          'max/gpu/host/__init__.mojo re-exporting a local Dim, a local Dim of dim.mojo, a local '
          'std/math.mojo defining ceildiv: unresolved, the file named; the controls, Dim and '
          'ceildiv of modules of no file in the trees: 2',
          [got[n][0].startswith('unresolved: ') and w in got[n][0] if w else got[n][0]
           for n, w in (('p host dim', '(from max.gpu.host, the file max/gpu/host.mojo)'),
                        ('p host init',
                         '(from max.gpu.host, the file max/gpu/host/__init__.mojo)'),
                        ('p dim', '`from dim import Dim`'),
                        ('p host ctx', 'max/gpu/host.mojo:DeviceContext'),
                        ('p std', 'std/math.mojo:ceildiv'), ('c p dim', ''), ('c p std', ''))],
          [True] * 5 + [ok.format(2), ok.format(2)])
    ctx = T.pinned_text('DeviceContext').split('\n')

    def reader(edit=None):
        lines = list(ctx)
        if edit:
            edit(lines)
        try:
            return sweep_scope.launching('\n'.join(lines), 'dc.mojo')
        except sweep_scope.Unpinned as e:
            return str(e)

    def put(at, h):
        return lambda ls: ls.__setitem__(at - 1, h)
    check('forms: the DeviceContext\'s launching and compiling methods at the lines the reader '
          'reads (the stand-in): read; one more launching method, one more compile_ method, '
          'load_function missing or moved, an enqueue_closure moved: refused, the method named',
          [reader(), reader(put(2900, '    def enqueue_function_v2(self, f):')),
           reader(put(2900, '    def compile_kernel(self, f):')),
           reader(put(2393, '')), reader(lambda ls: (put(2393, '')(ls),
                                                     put(2394, ctx[2392])(ls))),
           reader(lambda ls: (put(3279, '')(ls), put(3290, ctx[3278])(ls)))],
          [None] + ['dc.mojo: the DeviceContext\'s launching methods are not the reader\'s '
                    f'list ({w})' for w in ('enqueue_function_v2 at [2900]',
                                            'compile_kernel at [2900]', 'load_function at []',
                                            'load_function at [2394]',
                                            'enqueue_closure at [2963, 3009, 3148, 3290]')])
    return {}


def part_roots(env: dict) -> dict:
    """The library tree's roots by one rule (`sweep_graph.tree_of` over `LIB_ROOTS`): a file at a
    path under each root (the kernels' library, its graph_compiler, max/mojo), a test path and two
    paths of a root's name with a suffix, each in the source tree and the library tree (of other
    bytes): the order step's graph (`Graph.root`), the witness (`in_lib`, `source`), keep's and
    table's check of order.tsv's records (`order_where`), the replay (`located`) and the credit's
    module reader (`module_defs`) all read a root's path from the library tree and the others from
    the source tree. A module under max/mojo that only the library tree holds: the graph finds it
    there (`Graph.module`), the witness reads it; the file changed in the library tree after
    order read it: keep's check refuses (order again) and the replay of a proved row that read it
    refuses the row, the file named; the control, the file as read. A format line that records no
    roots, or others: refused."""
    check, o = env['check'], env['o'] / 'roots'
    src, lib = o / 'src', o / 'lib'
    paths = ('max/kernels/src/a.mojo', 'max/kernels/src/graph_compiler/b.mojo',
             'max/mojo/max/c.mojo', 'max/kernels/test/t.mojo', 'max/mojox/d.mojo',
             'max/kernels/srcx/e.mojo')
    for p in paths:
        for tree in (src, lib):
            (tree / p).parent.mkdir(parents=True, exist_ok=True)
            (tree / p).write_text(f'def {tree.name}():\n    pass\n')

    def side(f):
        f = str(f)
        return 'lib' if f.startswith(f'{lib}/') else 'src' if f.startswith(f'{src}/') else f
    order = ''.join(f'# read\t{p}\t{sweep_graph.file_digest(lib / p)}\t{lib / p}\n'
                    for p in paths[:3])
    reads = {p: sweep_graph.file_digest((lib if i < 3 else src) / p)
             for i, p in enumerate(paths)}
    g = sweep_graph.Graph(src, lib)
    keep, table = sweep_graph.order_where(src, lib), sweep_graph.order_where(src)
    at = P.located(order, src)
    defs = sweep_credit.module_defs(src, lib, set(paths), read=lambda t: t)

    def text(p):
        try:
            return W.source(src, lib, sweep_graph.LIB, p, reads)
        except W.Unresolved as e:
            return str(e)
    got = [[side(g.root(p) / p), 'lib' if W.in_lib(lib, sweep_graph.LIB, p) else 'src',
            'lib' if 'lib()' in (x := text(p)) else 'src' if 'src()' in x else x,
            side(keep(p, lib / p)),
            side(table(p, lib / p)), side(at(p)), 'lib' if 'lib()' in defs[p] else 'src']
           for p in paths]
    check('roots: a path under each root of the library tree read from it, a test path and two '
          'of a root\'s name with a suffix from the source tree, by every step (the graph, the '
          'witness\'s choice and its read, keep\'s and table\'s check, the replay, the credit)',
          got, [['lib'] * 7] * 3 + [['src'] * 7] * 3)
    only = 'max/mojo/max/only.mojo'
    (lib / only).write_text('def only():\n    pass\n')
    g2 = sweep_graph.Graph(src, lib)
    found = g2.module('max.only', 'max/kernels/test/t.mojo')
    rec = order + f'# read\t{only}\t{sweep_graph.file_digest(lib / only)}\t{lib / only}\n'
    th = b'theorem'
    dth = W.hashlib.sha256(th).hexdigest()
    (o / 'theorems').mkdir()
    (o / 'theorems' / f'{dth}.lean').write_bytes(th)
    kept = {('s1', 'k1'): {'source': 't.mojo', 'function': 'k', 'path': only, 'line': '1'}}
    rd = {'t.mojo': 'a' * 64, 'lib/w.mojo': 'b' * 64, only: sweep_graph.file_digest(lib / only)}
    cell = {'t.mojo': f'k@{only}:1<lib/w.mojo:run'}
    row = dict(zip(W.PROOF_COLS, [
        'a.ll', 's1', 'k1', 'r1', 'R', f't.mojo;k;{only};1',
        ','.join(f'{p}={d}' for p, d in rd.items()), 'lib/w.mojo',
        W.selected_cell(cell, kept[('s1', 'k1')], rd), W.sha('w'), 'c', 'o', 'proved', '', dth,
        '1', '1', '1', 'k']))
    was = P.closure, P.oleans, P.checker
    P.closure, P.oleans, P.checker = ((lambda r, t: 'c'), (lambda r, t, run=None: 'o'),
                                      (lambda r, run: 'k'))
    try:
        def replay():
            return W.moved(o, o, row, rd, {('s1', 'k1'): 'w'}, kept, 'R', cell, None,
                           P.located(rec, src))
        before = [found, W.source(src, lib, sweep_graph.LIB, only, {only: rd[only]}),
                  sweep_graph.sources_changed(rec, keep), replay()]
        (lib / only).write_text('def changed():\n    pass\n')
        now = sweep_graph.file_digest(lib / only)
        after = [sweep_graph.sources_changed(rec, keep), replay()]
    finally:
        P.closure, P.oleans, P.checker = was
    check('roots: a max/mojo module only the library tree holds: found there by the graph, read '
          'by the witness, keep\'s check and the replay of a proved row that read it pass; the '
          'file changed in the library tree: keep\'s check refuses (order again) and the replay '
          'refuses the row, the file named',
          [before, after],
          [[only, 'def only():\n    pass\n', None, None],
           [f'{only}: its bytes at {lib / only} are at digest {now}, order.tsv records '
            f'{rd[only]}: run order again',
            f'{only}: its bytes at {lib / only} are at digest {now}, the witness read {rd[only]}']])
    line = sweep_graph.order_line('0' * 40)
    bare = line.replace(sweep_graph.ROOTS_WORDS + '; ', '')
    other = line.replace(sweep_graph.ROOTS_WORDS, sweep_graph.ROOTS_WORDS.replace(
        ', max/mojo', ''))
    more = line.replace(sweep_graph.ROOTS_WORDS, sweep_graph.ROOTS_WORDS + ', max/extra')
    refused = ('order.tsv\'s format line records library roots other than the running code\'s '
               f'({", ".join(sweep_graph.LIB_ROOTS)}): {sweep_graph.RUN_ORDER}')
    check('roots: order.tsv\'s format line records the roots; one that records none, or others '
          '(max/mojo left out, or one more): refused, saying to order again; the control, the '
          'line as written',
          [bare != line, sweep_graph.format_refused(f'rank\tpath\n{bare}\n'),
           sweep_graph.format_refused(f'rank\tpath\n{other}\n'),
           sweep_graph.format_refused(f'rank\tpath\n{more}\n'),
           sweep_graph.format_refused(f'rank\tpath\n{line}\n')],
          [True, refused, refused, refused, None])
    return {}


# a fixture's pinned test runner: the standard library's testing package re-exporting a
# `TestSuite` from its suite file, pinned by the check that reads it (`sweep_scope.PINNED_SUITE`
# set to this file's digest for the check)
SUITE_AT = 'Mojo/stdlib/std/testing/suite.mojo'
SUITE_SRC = 'struct TestSuite:\n    pass\n'


def suite_files() -> dict[str, str]:
    """The files of a fixture's pinned test runner (`SUITE_AT`), by path."""
    return {'Mojo/stdlib/std/testing/__init__.mojo': 'from .suite import TestSuite\n',
            SUITE_AT: SUITE_SRC}


def entry_row(o: pathlib.Path, tree: dict[str, str], fn: str = 'k', path: str = 'a.mojo',
              line: str = '1', cell: str | None = None) -> list:
    """The row of `fn`'s definition at `path`, line `line`, and the test t.mojo of `tree`
    (written under `o`, each file's digest recorded), read with order.tsv's cells of t.mojo as the
    order step writes them (`reached`, `Graph.own_launches`; `cell` in place of the `reaches`
    cell): t.mojo's entries (`Graph.entries`), the `reaches` and `own` cells, and `witness_row`'s
    witness or reason."""
    for p, t in tree.items():
        (o / p).parent.mkdir(parents=True, exist_ok=True)
        (o / p).write_text(t)
    reads = {p: W.sha(t) for p, t in tree.items()}
    g = sweep_graph.Graph(o, None)
    if cell is None:
        cell = ','.join(sweep_graph.reached(g, 't.mojo', {(path, fn)},
                                            {(path, fn): {int(line)}})) or '-'
    own = ','.join(e for e in g.own_launches('t.mojo') if e.split(':', 1)[0] == fn) or '-'
    w, _ = W.witness_row(o, None, 'max/kernels/src', {'source': 't.mojo', 'function': fn,
                                                      'path': path, 'line': line}, reads,
                         W.wrappers(cell, fn, path, line), cell, own)
    return [g.entries('t.mojo'), cell, own, w]


def part_entry(env: dict) -> dict:
    """A row resolved only on a chain of calls from its test's entry (`Graph.entries`: the
    top-level `main`, and the `test_` functions the pinned test runner's discovery selects when
    `main` runs it), for the row of a.mojo's `k` and the test t.mojo: a dormant benchmark (a
    top-level `bench` launching k at grid 2 that `main` never calls, `main` only compiling k):
    unresolved, no chain; a `main` calling a function that launches nothing, beside an imported
    module's launcher of k at grid 3: unresolved, no chain; no `main` (a file of `bench` alone):
    a source candidate; a discovered `test_launch` launching k: grid 2, `main` and `test_launch`
    its entries; the discovery with a `test_` function taking a parameter (the runner raises, no
    test runs): only `main`, unresolved; a `test_` function without the discovery: only `main`,
    unresolved; a `reaches` cell whose only chain goes through a wrapper file whose launch the
    step does not read (the launch read in t.mojo, on no chain the cell names): unresolved; the
    control, vector_addition's shape (`main` launching the test's own kernel defined after it,
    the `own` cell): grid 2. `moved` on a proved row whose `reaches` cell no longer has a chain to
    its definition, and on the test's own kernel with an `own` cell that no longer names it:
    refused; the controls, each with its cell as read."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    k = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    hd = 'from max.gpu.host import DeviceContext\nfrom a import k\n'
    # each launch at its function's top level, after `var ctx = DeviceContext()` (a must-edge)
    ctx, pins = '    var ctx = DeviceContext()\n', suite_files()
    buf = '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
    go = '    ctx.enqueue_function[k](buf, grid_dim=2, block_dim=4)\n'
    bench = '\ndef bench() raises:\n' + ctx + buf + go
    suite = ('\ndef main() raises:\n'
             '    TestSuite.discover_tests[__functions_in_module()]().run()\n')
    tl = '\ndef test_launch() raises:\n' + ctx + buf + go
    va = ('from max.gpu.host import DeviceContext\n\ndef main() raises:\n' + ctx + buf +
          '    ctx.enqueue_function[vector_addition](buf, grid_dim=2, block_dim=4)\n'
          '\ndef vector_addition(x: UnsafePointer[Float32]):\n    pass\n')
    ts = 'from std.testing import TestSuite\n'
    cases = {
        'dormant': ({}, hd + bench + '\ndef main() raises:\n' + ctx +
                    '    var f = ctx.compile_function[k]()\n'),
        'nothing': ({'exports.mojo': 'from a import k\nfrom max.gpu.host import DeviceContext'
                     '\n\ndef run(ctx: DeviceContext) raises:\n' + buf +
                     '    ctx.enqueue_function[k](buf, grid_dim=3, block_dim=4)\n'},
                    'from max.gpu.host import DeviceContext\nfrom exports import k, run\n'
                    '\ndef idle():\n    pass\n\ndef main() raises:\n    idle()\n'),
        'no main': ({}, hd + bench),
        'suite': (pins, hd + ts + tl + suite),
        'suite param': (pins, hd + ts + tl + '\ndef test_other(n: Int) raises:\n    pass\n' +
                        suite),
        'no suite': (pins, hd + tl + '\ndef main() raises:\n    pass\n'),
        'off chain': ({'w.mojo': 'def run():\n    pass\n'}, hd + '\ndef main() raises:\n' +
                      ctx + buf + go)}
    was = sweep_scope.PINNED_SUITE['TestSuite']
    sweep_scope.PINNED_SUITE['TestSuite'] = (SUITE_AT, W.sha(SUITE_SRC))
    try:
        with tempfile.TemporaryDirectory() as d:
            got = {n: entry_row(pathlib.Path(d) / n.replace(' ', '_'), {'a.mojo': k, **more,
                                                                        't.mojo': t},
                                cell='k@a.mojo:1<w.mojo:run:1' if n == 'off chain' else None)
                   for n, (more, t) in cases.items()}
            got['va'] = entry_row(pathlib.Path(d) / 'va', {'t.mojo': va}, 'vector_addition',
                                  't.mojo', '8')
    finally:
        sweep_scope.PINNED_SUITE['TestSuite'] = was
    ok = 'grid 2 1 1; block 4 1 1; buf 4 8'
    none = ('unresolved: no chain of calls from the entry of t.mojo (main) reaches a launch of k '
            'at a.mojo:1 (order.tsv\'s `reaches` and `own` cells): no launch read is its witness')
    check('entry: a dormant benchmark launching k that main never calls (main compiles k only), '
          'a main calling a function that launches nothing beside an imported launcher of k: '
          'unresolved, no chain from main; no main: a source candidate',
          [got[n] for n in ('dormant', 'nothing', 'no main')],
          [[['main'], '-', '-', none], [['main'], '-', '-', none],
           [[], '-', '-', 'unresolved: source candidate: t.mojo has no entry the reader finds (a '
            'top-level `main`): no launch in it or another file is run from it']])
    check('entry: a test_ function launching k that main\'s TestSuite discovery selects: grid 2; '
          'the discovery beside a test_ function of a parameter (the runner raises) and a test_ '
          'function with no discovery: main only, unresolved',
          [got[n] for n in ('suite', 'suite param', 'no suite')],
          [[['main', 'test_launch'], 'k@a.mojo:1<-', '-', ok],
           [['main'], '-', '-', none], [['main'], '-', '-', none]])
    check('entry: a reaches cell whose only chain is through w.mojo, the launch read in t.mojo: '
          'unresolved, the files named; the control, vector_addition\'s shape (main launching the '
          'test\'s own kernel defined after it): grid 2, its own cell',
          [got['off chain'][3], got['va']],
          ['unresolved: the launches of k read are in t.mojo, none of the files order.tsv puts a '
           'launch of it on a chain from the entry of t.mojo in (w.mojo)',
           [['main'], '-', f'vector_addition:8:{va.index("def vector_addition")}', ok]])
    o = env['o'] / 'entry'
    (o / 'theorems').mkdir(parents=True)
    dth = W.hashlib.sha256(b'theorem').hexdigest()
    (o / 'theorems' / f'{dth}.lean').write_bytes(b'theorem')
    kept = {('s1', 'k1'): {'source': 't.mojo', 'function': 'k', 'path': 'lib/k.mojo',
                           'line': '10'},
            ('s2', 'k2'): {'source': 't.mojo', 'function': 'k', 'path': 't.mojo', 'line': '10'}}
    reads = {'t.mojo': 'a' * 64, 'lib/w.mojo': 'b' * 64, 'lib/k.mojo': 'c' * 64}
    c0 = 'k@lib/k.mojo:10<lib/w.mojo:run'

    def row(s, kn, path, via, cell):
        r = dict(zip(W.PROOF_COLS, [
            'a.ll', s, kn, 'r1', 'R', f't.mojo;k;{path};10',
            ','.join(f'{p}={d}' for p, d in reads.items()), via, '', W.sha('w'), 'c', 'o',
            'proved', '', dth, '1', '1', '1', 'k']))
        r['selected'] = W.selected_cell({'t.mojo': cell}, kept[(s, kn)], reads)
        return r
    r1, r2 = row('s1', 'k1', 'lib/k.mojo', 'lib/w.mojo', c0), row('s2', 'k2', 't.mojo', '-', '-')
    # the row of a launch of lib/k.mojo's k in the test itself (wrapper `-`)
    r3 = row('s1', 'k1', 'lib/k.mojo', '-', c3 := 'k@lib/k.mojo:10<-')
    wit = {('s1', 'k1'): 'w', ('s2', 'k2'): 'w'}
    was = P.closure, P.oleans, P.checker
    P.closure, P.oleans, P.checker = ((lambda r, t: 'c'), (lambda r, t, run=None: 'o'),
                                      (lambda r, run: 'k'))
    try:
        rep = [W.moved(o, o, r1, reads, wit, kept, 'R', {'t.mojo': c}, None, None, {})
               for c in ('k@lib/o.mojo:3<lib/w.mojo:run', c0)]
        rep += [W.moved(o, o, r3, reads, wit, kept, 'R', {'t.mojo': c}, None, None, {})
                for c in ('k@lib/o.mojo:3<-', c3)]
        rep += [W.moved(o, o, r2, reads, wit, kept, 'R', {'t.mojo': '-'}, None, None,
                        {'t.mojo': n}) for n in ('-', 'other', 'other,k', 'other,k:10:0?',
                                                 'other,k:10:0')]
    finally:
        P.closure, P.oleans, P.checker = was
    gone = ('order.tsv\'s `reaches` and `own` cells of t.mojo now put no launch of the row\'s '
            'definition on a chain from the test\'s entry')
    check('entry: moved on a proved row whose reaches cell has no chain to its definition now '
          '(through a wrapper: its wrappers differ; launched by the test: no chain), and on the '
          'test\'s own kernel whose own cell names it no longer, names it bare (no identity) or '
          'through a may-edge: refused; the controls, the cells as read',
          rep, ['order.tsv\'s `reaches` cell of t.mojo selects the wrappers -, the witness read '
                'through lib/w.mojo', None, gone, None, gone, gone, gone, gone, None])
    return {}


def part_imports(env: dict) -> dict:
    """The test's import closure (`import_closure`) read for its launches when a call on a chain
    from the test's entry is not resolved (`Graph.blind_calls`), for the row of a.mojo's `k` and
    the test t.mojo: t.mojo launching k at grid 1 and passing c.mojo's `go`, which launches k at
    grid 3, to `apply` of no file (a callback the graph does not follow): unresolved, the two
    launches named; c.mojo's launch one the step does not evaluate: unresolved, the closure file
    and the calls not resolved named; the controls: t.mojo without c.mojo: grid 1; u.mojo's
    `unused` launching k at grid 3, imported and never called, every call on every chain from
    `main` resolved: grid 2, u.mojo not read."""
    check = env['check']
    W.use_pinned(T.fixture_table())
    a = 'def k(x: UnsafePointer[Float32]):\n    pass\n'
    hd = 'from max.gpu.host import DeviceContext\nfrom a import k\n'
    c = (hd + '\ndef go(ctx: DeviceContext):\n'
         '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
         '    ctx.enqueue_function[k](buf, grid_dim={}, block_dim=4)\n')
    t = (hd + 'from c import go\nfrom other import apply\n\n'
         'def main():\n    var ctx = DeviceContext()\n'
         '    var buf = ctx.enqueue_create_buffer[DType.float32](8)\n'
         '    ctx.enqueue_function[k](buf, grid_dim=1, block_dim=4)\n'
         '    apply(go, ctx)\n')
    bare = t.replace('from c import go\nfrom other import apply\n', '').replace(
        '    apply(go, ctx)\n', '')
    ai = 'def k(n: Int):\n    pass\n'
    u = (hd + '\ndef unused(ctx: DeviceContext):\n'
         '    ctx.enqueue_function[k](8, grid_dim=3, block_dim=4)\n')
    tu = (hd + 'from u import unused\n\ndef main(ctx: DeviceContext) raises:\n    go(ctx)\n'
          '\ndef go(ctx: DeviceContext) raises:\n'
          '    ctx.enqueue_function[k](8, grid_dim=2, block_dim=4)\n')
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        got = [entry_row(o / 'callback', {'a.mojo': a, 'c.mojo': c.format(3), 't.mojo': t})[3],
               entry_row(o / 'unread', {'a.mojo': a, 'c.mojo': c.format('pick()'),
                                        't.mojo': t})[3],
               entry_row(o / 'bare', {'a.mojo': a, 't.mojo': bare})[3],
               entry_row(o / 'uncalled', {'a.mojo': ai, 'u.mojo': u, 't.mojo': tu})[3]]
        g = sweep_graph.Graph(o / 'uncalled', None)
        got.append([dict(g.blind_calls('t.mojo')), sweep_graph.import_closure(g, 't.mojo')])
        g = sweep_graph.Graph(o / 'callback', None)
        got.append(sorted(g.blind_calls('t.mojo').items()))
    check('imports: a launch of k at grid 3 in c.mojo, whose go the test passes to a function of '
          'no file: unresolved, the two launches named; the launch there one the step does not '
          'evaluate: unresolved, the closure file named',
          [got[0], got[1][:len('unresolved: ')], 'a file of the import closure of t.mojo, read '
           'since a call on a chain from its entry is not resolved: method 1, outside 2)'
           in got[1], got[5]],
          ['unresolved: the launch of k in t.mojo gives `grid 1 1 1; block 4 1 1; buf 4 8` and '
           'the one in c.mojo gives `grid 3 1 1; block 4 1 1; buf 4 8`: the step credits one '
           'launch only when every file read that launches it agrees', 'unresolved: ', True,
           [('method', 1), ('outside', 2)]])
    check('imports: the controls, the test without c.mojo: grid 1; an imported launcher of k at '
          'grid 3 never called, every call on every chain from main resolved: grid 2',
          got[2:5], ['grid 1 1 1; block 4 1 1; buf 4 8', 'grid 2 1 1; block 4 1 1; int 8',
                     [{}, ['t.mojo', 'u.mojo', 'a.mojo']]])
    return {}
