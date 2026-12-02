"""The self-test's checks of the table and attempt steps (scripts/safe_sweep_test.py's
`self_test` runs them, in its order, with the other modules'): `universe_rows`, `fn_path`,
`table`, `supplied`, `ran_at`, the counts, `merge_attempts` and `unattempted`; the table's rows by
reason, `built` and `compiled_counts`; the attempt step with a fake worker in the self-test's
temporary directory (its shards, locks, signals and reuse); and `corpus_pick`."""
from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)


def unline(l: str) -> list[str]:
    """A sweep.tsv row (its text `l`) without its `line` column: the checks of its other
    columns."""
    return l.split('\t')[:2] + l.split('\t')[3:]


def ided(fs: list[tuple[str, str]]) -> list[tuple[str, str, int]]:
    """Functions (path, name) of one definition each, at line 1, as `universe_rows` gives them."""
    return [(p, n, 1) for p, n in fs]


def part_rows(env: dict) -> dict:
    """Checks `universe_rows`, `fn_path`, `table`, `supplied`, `ran_at`, the counts line,
    `merge_attempts` and `unattempted` (a part of `self_test`: see safe_sweep_test.py)."""
    check, names = env['check'], env['names']
    orows = [dict(rank='0', path='d.mojo', bytes='1', arch='sm_80', launches='k'),
             dict(rank='1', path='b.mojo', bytes='2', arch='sm_80', launches='k'),
             dict(rank='2', path='e.mojo', bytes='3', arch='-', launches='vector_addition')]
    orows.append(dict(rank='3', path='f.mojo', bytes='4', arch='sm_80', launches='k'))
    comp = [dict(path='d.mojo', arch='sm_80', exit='0', built='host', kernels='d_k_1.nvptx.ll'),
            dict(path='b.mojo', arch='sm_80', exit='1', built='host', kernels='-'),
            dict(path='f.mojo', arch='sm_80', exit='0', built='host', kernels='f_other_1.nvptx.ll')]
    kept = [dict(file='d_k_1.nvptx.ll', source='d.mojo', function='k', kernel='k_1', sha256='aa',
                 arch='sm_80', path='g.mojo', line='1'),
            dict(file='d_k_2.nvptx.ll', source='d.mojo', function='k', kernel='k_2', sha256='bb',
                 arch='sm_80', path='g.mojo', line='1'),
            dict(file='d_k_3.nvptx.ll', source='d.mojo', function='k', kernel='k_3', sha256='cc',
                 arch='sm_80', path='g.mojo', line='1')]
    # the attempt at k_1 is at the current revision `r1`; k_2's at an older one; the row at k_3's
    # file name is of another digest: neither is reused
    att = [dict(file='d_k_1.nvptx.ll', sha256='aa', kernel='k_1', revision='r1',
                outcome='automation failure', reason='a loop at block %3'),
           dict(file='d_k_2.nvptx.ll', sha256='bb', kernel='k_2', revision='r0', outcome='proved',
                reason='-'),
           dict(file='d_k_3.nvptx.ll', sha256='dd', kernel='k_3', revision='r1', outcome='proved',
                reason='-')]
    fns = [('g.mojo', n, 1) for n in names]
    lib = 'max/kernels/src/nn/attention/gpu/'
    fns += [(lib + 'mha.mojo', '_bmm0_bs', 6273), (lib + 'mha_cross.mojo', '_bmm0_bs', 47)]
    # each definition a row (path, name, line): two of one name in one file are two
    # (`universe_rows`), one name (`universe_keys`), two lines (`def_lines`)
    urs = universe_rows(
        'name\tarea\tpath\tline\tlaunch_sites\n# c\n'
        f'_bmm0_bs\tnn\t{lib}mha.mojo\t6273\t1\n_bmm0_bs\tnn\t{lib}mha_cross.mojo\t47\t1\n'
        'run\tlinalg\tm.mojo\t697\t1\nrun\tlinalg\tm.mojo\t1045\t1\n')
    check('universe_rows: two definitions of one name in one file are two rows', (
        urs, universe_keys(urs), def_lines(urs)[('m.mojo', 'run')]),
          ([(lib + 'mha.mojo', '_bmm0_bs', 6273), (lib + 'mha_cross.mojo', '_bmm0_bs', 47),
            ('m.mojo', 'run', 697), ('m.mojo', 'run', 1045)],
           [(lib + 'mha.mojo', '_bmm0_bs'), (lib + 'mha_cross.mojo', '_bmm0_bs'),
            ('m.mojo', 'run')],
           [697, 1045]))
    bmm = 'from nn.attention.gpu.mha import (\n    _bmm0_bs,\n    _bmm1_bs as b1,\n)\n'
    two = [lib + 'mha.mojo', lib + 'mha_cross.mojo']
    check('fn_path by import', fn_path('_bmm0_bs', bmm, two), lib + 'mha.mojo')
    check('fn_path renamed', fn_path('_bmm1_bs', bmm, two), lib + 'mha.mojo')
    check('fn_path whole module', fn_path('_bmm0_bs', 'import nn.attention.gpu.mha_cross\n', two),
          lib + 'mha_cross.mojo')
    check('fn_path unsaid', fn_path('_bmm0_bs', '# from nn.attention.gpu.mha import _bmm0_bs\n',
                                    two), None)
    orows.append(dict(rank='4', path='h.mojo', bytes='5', arch='-', launches='_bmm0_bs'))
    texts = {'h.mojo': bmm}
    paths = collections.defaultdict(list)
    for fp, n in universe_keys(fns):
        paths[n].append(fp)
    at = {k['file']: k['sha256'] for k in kept}
    got = table(fns, lambda n, t: fn_path(n, texts.get(t, ''), paths[n]), orows, comp, kept, att,
                'r1', {'b.mojo': 'mojo: error: no such module\n'}, '# h', at.get)
    # the header splits the `no test launches it` rows by reason (`unlaunched`)
    SPLIT = ('; `no test launches it` by reason: no listed file reaches it 2, the files that '
             'launch its name launch another function of that name, or do not say which 1, the '
             'files that reach it built and emitted a specialization keep credits to no '
             'function 0, the files that reach it built and emitted kernels credited to no '
             'function 0, the files that reach it built and emitted no specialization of it 0, '
             'the files that reach it did not build 0, the files that reach it failed at an '
             'older target than their constraint names 0, the files that reach it were not '
             'compiled 0.')
    # the header counts the rows whose reason gives ambiguous.tsv's whys, by why: none here
    AMB0 = (' Rows of a file or files that emitted a specialization keep credits to no function '
            '(their reason gives ambiguous.tsv\'s why after `, why:`; a row once per why it '
            'gives), by why: the file neither reaches nor imports the one function of its name '
            '0, two or more functions match its name alike 0, a function of the compiled file '
            'matches its name as well 0, the compiled file defines a function of its name too, '
            'and reaches no one library one 0, the compiled file launches its own function of '
            'its name too, and nothing in its name tells which it specializes 0, the imports name '
            'one path and the reaches others 0, neither the imports nor the reaches decide among '
            'the paths 0, two or more definitions of its function\'s name in one file, and '
            'nothing tells which of them it specializes 0, the file reaches a function of its '
            'name at the path that is no universe definition, and nothing in its name tells '
            'which it specializes 0, the @__name template that matches its name best is that of a '
            'definition of its function\'s name at the path that is no universe definition 0. 0 '
            'rows of a launch that does not tell which definition of '
            'its name at the path it is (their reason ends `a row for each)`).')
    # the header's counts: 10 rows, 3 of kept files (k_1 attempted at r1, k_2 and k_3 not), 7 of
    # no kept file; no tree recorded, no theorem
    want = ('# h Proved: 0 rows, 0 kept files, 0 functions (none). '
            '10 rows, of 6 definitions (function, path, line). 3 rows of kept files (a '
            'digest and a kernel each): 1 attempted at checker revision r1 (the attempt step at '
            'a tree runs.tsv does not record), by '
            'outcome proved 0, importer refusal 0, automation failure 1, counterexample 0; 2 not '
            'attempted at that revision (automation failure, reason `not attempted at revision '
            'r1`). 7 rows of no kept file, by outcome not compiled 3, no test launches it 3, the '
            'file does not build 1' + SPLIT + AMB0 + ' The theorem column annotates 0 of the '
            'kept files\' rows (none), each counted at its outcome above: a supplied theorem is '
            'not an outcome.\n'
            'function\tpath\tline\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n'
            f'_bmm0_bs\t{lib}mha.mojo\t6273\th.mojo\t-\t-\tnot compiled\tan AMD or Apple test\t-\n'
            f'_bmm0_bs\t{lib}mha_cross.mojo\t47\t-\t-\t-\tno test launches it\tthe files that '
            'launch its name launch another function of that name, or do not say which\t-\n'
            'gemv_kernel\tg.mojo\t1\t-\t-\t-\tno test launches it\tno listed file reaches it\t-\n'
            'gemv_kernel_vector\tg.mojo\t1\t-\t-\t-\tno test launches it\tno listed file '
            'reaches it\t-\n'
            'k\tg.mojo\t1\tb.mojo\t-\t-\tthe file does not build\tno such module\t-\n'
            'k\tg.mojo\t1\td.mojo\tk_1\taa\tautomation failure\ta loop at block %3\t-\n'
            'k\tg.mojo\t1\td.mojo\tk_2\tbb\tautomation failure\tnot attempted at revision r1\t-\n'
            'k\tg.mojo\t1\td.mojo\tk_3\tcc\tautomation failure\tnot attempted at revision r1\t-\n'
            'k\tg.mojo\t1\tf.mojo\t-\t-\tnot compiled\t'
            'the file built at sm_80 and emitted no specialization of it\t-\n'
            'vector_addition\tg.mojo\t1\te.mojo\t-\t-\tnot compiled\tan AMD or Apple test\t-\n')
    check('table', got, want)
    # supplied theorems from the elaborated environment's tables: a safe theorem with a witness at
    # a sweep file whose bytes have the row's digest; not one with no witness, of another kind, at
    # a file outside tests/sweep/, at a file whose bytes changed since the build, or whose only
    # witness has no address check (T.f: check `-`)
    progs = ('theorem\tmodule\tprogram\tfile\tsha256\tentry\n'
             'T.a.safe_at\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\tka\n'
             'T.b.safe_at\tT\tT.b.prog\ttests/sweep/c/b.ll\tee\tkb\n'
             'T.a.sound_of\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\tka\n'
             'T.d.safe_at\tT\tT.d.prog\ttests/corpus/d.ll\tcc\tka\n'
             'T.e.safe_at\tT\tT.e.prog\ttests/sweep/c/e.ll\tff\tke\n'
             'T.f.safe_at\tT\tT.f.prog\ttests/sweep/c/f.ll\thh\tkf\n')
    kinds = ('theorem\tprogram\tentry\tkind\twitness\nT.a.safe_at\tT.a.prog\tka\tsafe\tT.a.obs\n'
             'T.b.safe_at\tT.b.prog\tkb\tsafe\t-\nT.a.sound_of\tT.a.prog\tka\tsummary\tT.a.obs\n'
             'T.d.safe_at\tT.d.prog\tka\tsafe\tT.d.obs\nT.e.safe_at\tT.e.prog\tke\tsafe\tT.e.obs\n'
             'T.f.safe_at\tT.f.prog\tkf\tsafe\tT.f.obs\n')
    wits = ('theorem\twitness\tcheck\tprogram\tfunction\tentry\n'
            'T.a.safe_at\tT.a.obs\tapart\tT.a.prog\tT.a.fn\tka\nT.b.safe_at\t-\t-\t-\t-\t-\n'
            'T.a.sound_of\tT.a.obs\tapart\tT.a.prog\tT.a.fn\tka\n'
            'T.d.safe_at\tT.d.obs\tapart\tT.d.prog\tT.d.fn\tka\n'
            'T.e.safe_at\tT.e.obs\tapart\tT.e.prog\tT.e.fn\tke\n'
            'T.f.safe_at\tT.f.obs\t-\tT.f.prog\tT.f.fn\tkf\n')
    now = {'tests/sweep/c/a.ll': 'cc', 'tests/sweep/c/b.ll': 'ee', 'tests/corpus/d.ll': 'cc',
           'tests/sweep/c/e.ll': 'gg', 'tests/sweep/c/f.ll': 'hh'}
    sup = supplied(progs, kinds, wits, now.get)
    check('supplied', sup, {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)']})
    # a module whose only `mojo_safe` is in a block comment adds no declaration: the tables the
    # build writes have no row for it, and nothing is supplied whatever the module's text says
    check('supplied: a block-comment mojo_safe', supplied(
        'theorem\tmodule\tprogram\tfile\tsha256\tentry\n',
        'theorem\tprogram\tentry\tkind\twitness\n',
        'theorem\twitness\tcheck\tprogram\tfunction\tentry\n', now.get), {})
    # the older formats (programs.tsv and witnesses.tsv with no entry column) are read as no row
    check('supplied: the five-column format', supplied(
        'theorem\tmodule\tprogram\tfile\tsha256\n'
        'T.a.safe_at\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\n', kinds,
        'theorem\twitness\tcheck\tprogram\tfunction\n'
        'T.a.safe_at\tT.a.obs\tapart\tT.a.prog\tT.a.fn\n', now.get), {})
    # kinds.tsv's three-column format (no entry) and four-column format (no witness) are read as
    # no row: nothing is safe
    check('supplied: the three-column kinds', supplied(
        progs, 'theorem\tprogram\tkind\nT.a.safe_at\tT.a.prog\tsafe\n', wits, now.get), {})
    check('supplied: the four-column kinds', supplied(
        progs, 'theorem\tprogram\tentry\tkind\nT.a.safe_at\tT.a.prog\tka\tsafe\n', wits,
        now.get), {})
    # a `safe` row whose witness column is `-` (no inhabitant of the theorem's premises and
    # admission) supplies nothing, though witnesses.tsv names a witness with the check
    check('supplied: a safe row with no witness', supplied(
        progs, kinds.replace('ka\tsafe\tT.a.obs', 'ka\tsafe\t-'), wits, now.get), {})
    # a safe theorem about two sweep programs (T.g.prog at gg2, T.h.prog at hh2) whose one
    # witness observes a run of T.g.prog only: T.g.prog's digest gets it, T.h.prog's nothing
    two = supplied(progs + 'T.gh.safe_at\tT\tT.g.prog\ttests/sweep/c/g.ll\tgg2\tkg\n'
                   'T.gh.safe_at\tT\tT.h.prog\ttests/sweep/c/h.ll\thh2\tkh\n',
                   kinds + 'T.gh.safe_at\tT.g.prog\tkg\tsafe\tT.gh.obs\n'
                   'T.gh.safe_at\tT.h.prog\tkh\tsafe\tT.gh.obs\n',
                   wits + 'T.gh.safe_at\tT.gh.obs\tapart\tT.g.prog\tT.g.fn\tkg\n',
                   {**now, 'tests/sweep/c/g.ll': 'gg2', 'tests/sweep/c/h.ll': 'hh2'}.get)
    check('supplied: a witness of one program of two', two,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('gg2', 'kg'): ['T.gh.safe_at (witness T.gh.obs)']})
    # a safe theorem about both kernels `e1` and `e2` of one file `w.ll` (one program) whose one
    # witness observes a run of the second only: (ww, e2) gets it, (ww, e1) nothing, and the
    # table's row of the file at kernel e1 has no theorem (and no attempt: the attempt at e2 is
    # not the attempt at e1)
    ent = supplied(progs + 'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te1\n'
                   'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te2\n',
                   kinds + 'T.w.safe_at\tT.w.prog\te1\tsafe\tT.w.obs\n'
                   'T.w.safe_at\tT.w.prog\te2\tsafe\tT.w.obs\n',
                   wits + 'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_1\te2\n',
                   {**now, 'tests/sweep/c/w.ll': 'ww'}.get)
    # the kinds join: a theorem with a `safe` term at kernel e2 and a `correct` one at e1 of one
    # file, witnessed with the check at both: (ww, e2) gets it, (ww, e1) nothing (its kind there
    # is no `safe`)
    kj = supplied(progs + 'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te1\n'
                  'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te2\n',
                  kinds + 'T.w.safe_at\tT.w.prog\te1\tcorrect\tT.w.obs\n'
                  'T.w.safe_at\tT.w.prog\te2\tsafe\tT.w.obs\n',
                  wits + 'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_0\te1\n'
                  'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_1\te2\n',
                  {**now, 'tests/sweep/c/w.ll': 'ww'}.get)
    check('supplied: the kinds join on the entry', kj,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('ww', 'e2'): ['T.w.safe_at (witness T.w.obs)']})
    check('supplied: a witness of one entry of two', ent,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('ww', 'e2'): ['T.w.safe_at (witness T.w.obs)']})
    wk = [dict(file='w.ll', source='d.mojo', function='k', kernel=e, sha256='ww', arch='sm_80',
               path='g.mojo', line='1') for e in ('e1', 'e2')]
    wa = [dict(file='w.ll', sha256='ww', kernel='e2', revision='r1', outcome='automation failure',
               reason='the mode applies')]
    check('table: the entry join', [l.split('\t')[4:] for l in table(
        fns, lambda n, t: None, orows, comp, wk, wa, 'r1', {}, '# h', {'w.ll': 'ww'}.get, ent
    ).split('\n') if '\tww\t' in l],
          [['e1', 'ww', 'automation failure', 'not attempted at revision r1', '-'],
           ['e2', 'ww', 'automation failure', 'the mode applies', 'T.w.safe_at (witness T.w.obs)']])
    # a stale keep through the table: kept.tsv records x.ll at aa, attempts.tsv has its attempt
    # at aa and an attempt at the bytes' new digest zz (written by a step that rehashed and went
    # on), and x.ll's bytes now have digest zz: the table names x.ll and gives no row
    xk = [dict(file='x.ll', source='d.mojo', function='k', kernel='k_9', sha256='aa',
               arch='sm_80', path='g.mojo', line='1')]
    xa = [dict(file='x.ll', sha256='aa', kernel='k_9', revision='r1',
               outcome='automation failure', reason='the mode applies'),
          dict(file='x.ll', sha256='zz', kernel='k_9', revision='r1', outcome='importer refusal',
               reason='e')]
    try:
        stale = table(fns, lambda n, t: None, orows, comp, xk, xa, 'r1', {}, '# h',
                      {'x.ll': 'zz'}.get)
    except ValueError as e:
        stale = str(e)
    check('table: a stale keep', stale.split(';')[0], 'x.ll: bytes at digest zz, kept.tsv '
          'records aa')
    check('table: a fresh keep', [l.split('\t')[5:8] for l in table(
        fns, lambda n, t: None, orows, comp, xk, xa, 'r1', {}, '# h', {'x.ll': 'aa'}.get
    ).split('\n') if '\tk_9\t' in l], [['aa', 'automation failure', 'the mode applies']])
    # a failed attempt with a supplied theorem is reported as both, neither overriding the other
    got = table(fns, lambda n, t: fn_path(n, texts.get(t, ''), paths[n]), orows, comp, kept, att,
                'r1', {'b.mojo': 'mojo: error: no such module\n'}, '# h', at.get,
                {('aa', 'k_1'): ['T.a.safe_at (witness T.a.obs)']})
    check('table: an attempt and a theorem', [l.split('\t')[6:] for l in got.split('\n')
                                              if '\taa\t' in l],
          [['automation failure', 'a loop at block %3', 'T.a.safe_at (witness T.a.obs)']])
    # a kept row's path is the one keep recorded (kept.tsv's `path`, of the function keep
    # matched), never read back from the name: h.mojo imports `_bmm0_bs` from mha.mojo and its
    # kept file specializes mha_cross.mojo's (keep matched that module's, by its template, say):
    # the kept row is at mha_cross.mojo, and mha.mojo's function keeps h.mojo's launch row (not
    # compiled); a kept row with no path (`-`, or none: a kept.tsv before the column) is refused,
    # named, and gives no table
    hk = [dict(file='h_b.ll', source='h.mojo', function='_bmm0_bs', kernel='_bmm0_bs_1',
               sha256='hh', arch='sm_80', path=lib + 'mha_cross.mojo', line='47')]
    by_name = lambda n, t: fn_path(n, texts.get(t, ''), paths[n])

    def refused(rows: list[dict]) -> str:
        # any other exception is this check's failure, named, not the self-test's end
        try:
            return table(fns, by_name, orows, comp, rows, [], 'r1', {}, '# h', {'h_b.ll': 'hh'}.get)
        except ValueError as e:
            return str(e)
        except Exception as e:  # noqa: BLE001
            return f'{type(e).__name__}: {e}'
    # (and the line keep recorded, kept.tsv's `line`: a row with none, a kept.tsv before the
    # column, is refused the same way)
    check('table: a kept row at the path and line keep recorded; a row with no path or no line '
          'refused',
          ([l.split('\t')[:4] + l.split('\t')[6:7] for l in table(
              fns, by_name, orows, comp, hk, [], 'r1', {}, '# h', {'h_b.ll': 'hh'}.get
          ).split('\n')[2:] if l.startswith('_bmm0_bs\t')],
           refused([dict(hk[0], path='-')]), refused([{c: v for c, v in hk[0].items()
                                                      if c != 'path'}] * 4),
           refused([{c: v for c, v in hk[0].items() if c != 'line'}])),
          ([['_bmm0_bs', lib + 'mha.mojo', '6273', 'h.mojo', 'not compiled'],
            ['_bmm0_bs', lib + 'mha_cross.mojo', '47', 'h.mojo', 'automation failure']],
           '1 kept rows record no path of their function (h_b.ll); kept.tsv is of a keep step '
           'before kept.tsv recorded it; run `safe_sweep.py keep` again',
           '4 kept rows record no path of their function (h_b.ll, h_b.ll, h_b.ll, ...); kept.tsv '
           'is of a keep step before kept.tsv recorded it; run `safe_sweep.py keep` again',
           '1 kept rows record no line of their function\'s definition (h_b.ll); kept.tsv is of a '
           'keep step before kept.tsv recorded it; run `safe_sweep.py keep` again'))
    # the theorem is an annotation of k_1's row, counted at its outcome: still 1 attempt, 1
    # automation failure, and the attempt step's trees from runs.tsv
    runs = ('revision\ttree\tattempts\tworkers\tseconds\nr1\tt0\t0\t6\t1\nr0\tt1\t5\t6\t9\n'
            'r1\tt2\t3\t6\t9\nr1\tt3 (uncommitted changes)\t1\t6\t9\nr1\tt2\t2\t6\t9\n')
    check('ran_at', ran_at(runs, 'r1'), ['t2', 't3 (uncommitted changes)'])
    check('ran_at: no runs.tsv', ran_at('', 'r1'), [])
    rows = [tuple(l.split('\t')) for l in got.split('\n')[2:] if l]
    check('counts: a theorem and two trees', counts(
        rows, collections.Counter({'automation failure': 1}), 'r1', ran_at(runs, 'r1')),
        'Proved: 0 rows, 0 kept files, 0 functions (none). '
        '10 rows, of 6 definitions (function, path, line). 3 rows of kept files (a digest and a '
        'kernel each): 1 attempted at checker '
        'revision r1 (the attempt step at trees t2, t3 (uncommitted changes)), by outcome proved '
        '0, importer refusal 0, automation failure 1, counterexample 0; 2 not attempted at that '
        'revision (automation failure, reason `not attempted at revision r1`). 7 rows of no kept '
        'file, by outcome not compiled 3, no test launches it 3, the file does not build 1' +
        SPLIT + AMB0 + ' The theorem column annotates 1 of the kept files\' rows (automation '
        'failure 1), each counted at its outcome above: a supplied theorem is not an outcome.')
    k = next(r for r in rows if r[5] != '-')
    check('counts: the proved rows, kept files and functions first', counts(
        [r[:6] + ('proved',) + r[7:] if r is k else r for r in rows],
        collections.Counter({'proved': 1}), 'r1', []).split('. ')[0],
        f'Proved: 1 rows, 1 kept files, 1 functions ({k[0]})')
    check('table: the counts line', got.split('\n')[0], '# h ' + counts(
        rows, collections.Counter({'automation failure': 1}), 'r1', []))
    head = 'file\tsha256\tkernel\trevision\toutcome\treason\n'
    # a new row replaces the old row at its digest, kernel and revision only (y's at kernel k2
    # stays beside y2's at k); a five-column row (no kernel) is dropped
    check('merge_attempts', merge_attempts(
        head + 'x\taa\tk\tr1\to\t-\ny\tbb\tk\tr0\to\t-\ny\tbb\tk2\tr0\to\t-\n'
        'v\tdd\tr1\to\t-\n',
        [head + 'y2\tbb\tk\tr0\tp\t-\n', head + 'z\tcc\tk\tr1\tq\t-\n']),
        head + 'x\taa\tk\tr1\to\t-\ny\tbb\tk2\tr0\to\t-\ny2\tbb\tk\tr0\tp\t-\n'
        'z\tcc\tk\tr1\tq\t-\n')
    # a shard's last line with no line break, of six columns (a worker ended inside its write):
    # dropped, the complete row before it merged
    check('merge_attempts: a shard\'s cut last row dropped', merge_attempts(
        head, [head + 'a\taa\tk\tr1\to\t-\nb\tbb\tk\tr1\to\tcu']), head + 'a\taa\tk\tr1\to\t-\n')
    # the rows a run attempts: x's digest and kernel have a row at r1 (reused); y's has one at
    # r0 only, z's digest one at another kernel only; the `#` line and the header skipped
    kh = 'file\tsource\tfunction\tkernel\tsha256\tarch\tpath\n# generation g\n'
    check('unattempted: a row at the digest, kernel and revision reused; at another revision or '
          'kernel attempted', unattempted(
              kh + 'x\ts\tf\tk\taa\tsm_80\tp\ny\ts\tf\tk\tbb\tsm_80\tp\n'
              'z\ts\tf\tk2\taa\tsm_80\tp\n',
              head + 'x0\taa\tk\tr1\to\t-\nw\tbb\tk\tr0\to\t-\n', 'r1'),
          ['y\ts\tf\tk\tbb\tsm_80\tp', 'z\ts\tf\tk2\taa\tsm_80\tp'])
    with tempfile.TemporaryDirectory() as d:
        r = pathlib.Path(d)
        (r / 'scripts').mkdir()
        (r / 'A').mkdir()
        (r / 'scripts' / 'SafeSweep.lean').write_text('import A.B\nimport Lean\n')
        (r / 'A' / 'B.lean').write_text('import A.C\n')
        (r / 'A' / 'C.lean').write_text('def c := 1\n')
        (r / 'A' / 'D.lean').write_text('def d := 1\n')
        r0 = revision(r)
        (r / 'A' / 'D.lean').write_text('def d := 2\n')
        check('revision: a file not imported', revision(r), r0)
        (r / 'A' / 'C.lean').write_text('def c := 2\n')
        check('revision: an imported file changed', revision(r) != r0, True)
    return {}


def part_counts(env: dict) -> dict:
    """Checks the table's rows by reason, `built` and `compiled_counts` (a part of `self_test`: see
    safe_sweep_test.py)."""
    check, note, real, ufs, utils = env['check'], env['note'], env['real'], env['ufs'], env['utils']
    # the table's `no test launches it` split: fa is reached by x1 (built, no specialization) and
    # x2 (not compiled); fb by x3 (did not build); fc by x2 only; fd by no file; fe has a kept
    # file of x1, at the path keep recorded (from x1's reaches: the test's imports do not say
    # which); m/lib.mojo's fe, which no file reaches, has x1's resolved launch of l/lib.mojo's fe
    # beside it (a launch of its name, of another function)
    lp = 'l/lib.mojo'
    rr = [dict(rank='0', path='x1', bytes='1', arch='sm_80', launches='-',
               reaches=f'fa@{lp}<{lp}:wa,fe@{lp}<-'),
          dict(rank='1', path='x2', bytes='2', arch='sm_80', launches='-',
               reaches=f'fa@{lp}<{lp}:wb,fc@{lp}<{lp}:wc'),
          dict(rank='2', path='x3', bytes='3', arch='sm_80', launches='-',
               reaches=f'fb@{lp}<{lp}:wa'),
          dict(rank='3', path='x4', bytes='4', arch='sm_80', launches='fh',
               reaches=f'fg@{lp}<{lp}:wa'),
          dict(rank='4', path='x5', bytes='5', arch='sm_80', launches='fi',
               reaches=f'fj@{lp}<{lp}:wa,fb@{lp}<{lp}:wb')]
    rc = [dict(path='x1', arch='sm_80', exit='0', built='host', kernels='x1_fe.nvptx.ll'),
          dict(path='x3', arch='sm_80', exit='1', built='host', kernels='-'),
          dict(path='x4', arch='sm_80', exit='1', built='host', kernels='-'),
          dict(path='x5', arch='sm_80', exit='1', built='host', kernels='-')]
    rk = [dict(file='x1_fe.nvptx.ll', source='x1', function='fe', kernel='fe_1', sha256='ee',
               arch='sm_80', path=lp, line='1')]
    # x4 failed at sm_80 and its log's constraint names SM90: fg, which only x4 reaches, and fh,
    # which x4 launches by name, are pending at that target, each with its own reason; x5 failed
    # at sm_80 on a constraint that names AMD only: fi, which it launches, is not compiled by its
    # log, and fj, which only x5 reaches, too, while fb, which x3 and x5 reach, did not build
    split = table(ided([(lp, f) for f in ('fa', 'fb', 'fc', 'fd', 'fe', 'ff', 'fg', 'fh', 'fi',
                                          'fj')] + [('m/lib.mojo', 'fe')]),
                  lambda n, t: None, rr, rc, rk, [], 'r1',
                  {'x4': note + 'requires SM90+\n',
                   'x5': note + 'from_expcnt is only supported on AMD CDNA GPUs\n'}, '# h',
                  {'x1_fe.nvptx.ll': 'ee'}.get)
    check('table: the no-launch split', [unline(l)[:2] + unline(l)[5:7]
                                          for l in split.split('\n')[2:] if l], [
        ['fa', lp, 'no test launches it', 'the files that reach it built and emitted no '
         f'specialization of it (1 of the 2 files that reach it: x1 through wa ({lp}))'],
        ['fb', lp, 'no test launches it', 'the files that reach it did not build (1 of the 2 '
         f'files that reach it: x3 through wa ({lp}))'],
        ['fc', lp, 'no test launches it', 'the files that reach it were not compiled (1 of the 1 '
         f'files that reach it: x2 through wc ({lp}))'],
        ['fd', lp, 'no test launches it', 'no listed file reaches it'],
        ['fe', lp, 'automation failure', 'not attempted at revision r1'],
        ['fe', 'm/lib.mojo', 'no test launches it', NAMED_WHY],
        ['ff', lp, 'no test launches it', 'no listed file reaches it'],
        ['fg', lp, 'no test launches it', 'the files that reach it failed at an older target than '
         f'their constraint names (1 of the 1 files that reach it: x4 through wa ({lp}))'],
        ['fh', '-', 'not compiled', 'the file failed at sm_80, an older target than its '
         'constraint names (sm_90a): its compile there is pending'],
        ['fh', lp, 'no test launches it', NAMED_WHY],
        ['fi', '-', 'not compiled', 'an AMD or Apple test by its compile log: from_expcnt is only '
         'supported on AMD CDNA GPUs'],
        ['fi', lp, 'no test launches it', NAMED_WHY],
        ['fj', lp, 'no test launches it', 'the files that reach it were not compiled (1 of the 1 '
         f'files that reach it: x5 through wa ({lp}))']])
    check('table: the split in the header', split.split('\n')[0].split('by reason: ')[1].split(
        '.')[0], 'no listed file reaches it 2, the files that launch its name launch another '
        'function of that name, or do not say which 3, the files that reach it built and emitted '
        'a specialization keep credits to no function 0, the files that reach it built '
        'and emitted kernels credited to no function 0, the files that reach it built and emitted '
        'no specialization of it 1, the files that reach it did not build 1, the files that reach '
        'it failed at an older target than their constraint names 1, the files that reach it were '
        'not compiled 2')
    # a test whose build emitted kernels keep credits to no function (ambiguous.tsv's rows with
    # function `-`, as for the gumbel test's two kernels before adjacent strings were read): the
    # function it launches by name and the one it reaches say so, with the count, never "no
    # specialization"; the control, a test that emitted none such: "no specialization of it"
    ur = [dict(rank='0', path='u1', bytes='1', arch='sm_80', launches='ga',
               reaches=f'gb@{lp}<{lp}:wa'),
          dict(rank='1', path='u2', bytes='2', arch='sm_80', launches='gc',
               reaches=f'gd@{lp}<{lp}:wa')]
    uc = [dict(path='u1', arch='sm_80', exit='0', built='host',
               kernels='u1_x.nvptx.ll,u1_y.nvptx.ll'),
          dict(path='u2', arch='sm_80', exit='0', built='host', kernels='u2_z.nvptx.ll')]
    ua = [dict(file=f'u1_{x}.nvptx.ll', source='u1', function='-', path='-',
               kernel=f'{x}_0123abcd', line='-') for x in 'xy']
    nw = table(ided([(lp, f) for f in ('ga', 'gb', 'gc', 'gd')]), lambda n, t: lp, ur, uc, [],
               [], 'r1', {}, '# h', {}.get, amb=ua)
    check('table: a test that emitted kernels credited to no function says so; the control',
          [unline(l)[:3] + unline(l)[5:7] for l in nw.split('\n')[2:] if l], [
              ['ga', lp, 'u1', 'not compiled', 'the file built at sm_80 and emitted 2 kernels '
               'credited to no function'],
              ['gb', lp, '-', 'no test launches it', 'the files that reach it built and emitted '
               f'kernels credited to no function (1 of the 1 files that reach it: u1 through wa '
               f'({lp}))'],
              ['gc', lp, 'u2', 'not compiled', 'the file built at sm_80 and emitted no '
               'specialization of it'],
              ['gd', lp, '-', 'no test launches it', 'the files that reach it built and emitted '
               f'no specialization of it (1 of the 1 files that reach it: u2 through wa ({lp}))']])
    # the ambiguous reason from the real names (round 7's kept files, ambiguous.tsv's rows as
    # keep writes them): test_init_vector_gpu.mojo (sm_80) and
    # test_grouped_matmul_nvfp4_pdl_order.mojo (sm_100a) built and reach
    # internal_utils/_utils.mojo's launched functions through their host wrappers; their kernels
    # of those functions are uncredited (`ambiguous`, why a tie), so the two functions' rows say
    # so, with the why and the count of such files; the controls: other_gpu, reached by the
    # second and with no row of ambiguous.tsv (no specialization), and k2, launched by name by
    # n.mojo (an ambiguous row, why unreached) and m.mojo (none); without ambiguous.tsv's rows
    # every reason is the old one
    tg = 'max/kernels/test/gpu/'
    iv = tg + 'basics/test_init_vector_gpu.mojo'
    gm = tg + 'linalg/test_grouped_matmul_nvfp4_pdl_order.mojo'
    ar = [dict(rank='0', path=iv, bytes='1', arch='sm_80', launches='-',
               reaches=f'init_vector_gpu@{utils}<{utils}:init_vector_launch'),
          dict(rank='1', path=gm, bytes='2', arch='sm_100a', launches='-',
               reaches=f'_init_block_scaled_scales_gpu@{utils}<{utils}:'
               f'_init_block_scaled_scales_launch,init_vector_gpu@{utils}<{utils}:'
               f'init_vector_launch,other_gpu@{utils}<{utils}:other_launch'),
          dict(rank='2', path='n.mojo', bytes='3', arch='sm_80', launches='k2', reaches='-'),
          dict(rank='3', path='m.mojo', bytes='4', arch='sm_80', launches='k2', reaches='-')]
    ac = [dict(path=q, arch=a, exit='0', built='yes', kernels=f'{i}.nvptx.ll')
          for i, (q, a) in enumerate(((iv, 'sm_80'), (gm, 'sm_100a'), ('n.mojo', 'sm_80'),
                                      ('m.mojo', 'sm_80')))]
    tie = 'two or more functions match its name alike'
    unreached = 'the file neither reaches nor imports the one function of its name'
    am = [dict(file=f, source=q, function=n, path=fp, kernel=k, why=w, line='1')
          for f, q, n, fp, k, w in (
              ('0.nvptx.ll', iv, 'init_vector_gpu', utils,
               'internal_utils__utils_init_vec6A6A6A6A_38b6c321feaef3d3', tie),
              ('1.nvptx.ll', gm, '_init_block_scaled_scales_gpu', utils, real[0], tie),
              ('1.nvptx.ll', gm, 'init_vector_gpu', utils, real[1], tie),
              ('2.nvptx.ll', 'n.mojo', 'k2', 'l/lib.mojo', 'l_k26A6A_0123456789abcdef',
               unreached))]
    afns = ufs + [(utils, 'other_gpu'), ('l/lib.mojo', 'k2')]

    def amb_table(rows: list[dict] | None) -> str:
        return table(ided(afns), lambda n, t: 'l/lib.mojo' if n == 'k2' else None, ar, ac, [],
                     [], 'r1', {}, '# h', {}.get, None, None, rows)
    via = 'files that reach it: '
    no_spec = 'the files that reach it built and emitted no specialization of it'
    amb_why = REACH_WHY[0]
    nowhere = REACH_WHY[1]
    check('table: an emitted specialization whose name is ambiguous, the controls',
          [[unline(l)[:3] + unline(l)[5:7]
            for l in amb_table(r).split('\n')[2:] if l] for r in (am, None)], [[
              ['_init_block_scaled_scales_gpu', utils, '-', 'no test launches it',
               f'{amb_why}, why: {tie} (1 of the 1 {via}{gm} through '
               f'_init_block_scaled_scales_launch ({utils}))'],
              ['init_vector_gpu', utils, '-', 'no test launches it',
               f'{amb_why}, why: {tie} (2 of the 2 {via}{iv} through init_vector_launch '
               f'({utils}); {gm} through init_vector_launch ({utils}))'],
              ['k2', 'l/lib.mojo', 'm.mojo', 'not compiled',
               'the file built at sm_80 and emitted no specialization of it'],
              ['k2', 'l/lib.mojo', 'n.mojo', 'not compiled', 'the file built at sm_80 and '
               f'emitted a specialization keep credits to no function, why: {unreached}'],
              ['other_gpu', utils, '-', 'no test launches it',
               f'{no_spec} (1 of the 1 {via}{gm} through other_launch ({utils}))']], [
              ['_init_block_scaled_scales_gpu', utils, '-', 'no test launches it',
               f'{no_spec} (1 of the 1 {via}{gm} through _init_block_scaled_scales_launch '
               f'({utils}))'],
              ['init_vector_gpu', utils, '-', 'no test launches it',
               f'{no_spec} (2 of the 2 {via}{iv} through init_vector_launch ({utils}); {gm} '
               f'through init_vector_launch ({utils}))'],
              ['k2', 'l/lib.mojo', 'm.mojo', 'not compiled',
               'the file built at sm_80 and emitted no specialization of it'],
              ['k2', 'l/lib.mojo', 'n.mojo', 'not compiled',
               'the file built at sm_80 and emitted no specialization of it'],
              ['other_gpu', utils, '-', 'no test launches it',
               f'{no_spec} (1 of the 1 {via}{gm} through other_launch ({utils}))']]])
    check('table: the ambiguous reason in the header', [amb_table(r).split('\n')[0].split(
        'by reason: ')[1].split('.')[0] for r in (am, None)], [
        'no listed file reaches it 0, the files that launch its name launch another function of '
        f'that name, or do not say which 0, {amb_why} 2, {nowhere} 0, {no_spec} 1, the files that '
        'reach it did not build 0, the files that reach it failed at an older target than '
        'their constraint names 0, the files that reach it were not compiled 0',
        'no listed file reaches it 0, the files that launch its name launch another function of '
        f'that name, or do not say which 0, {amb_why} 0, {nowhere} 0, {no_spec} 3, the files that '
        'reach it did not build 0, the files that reach it failed at an older target than '
        'their constraint names 0, the files that reach it were not compiled 0'])
    # each why of ambiguous.tsv in the reason: a file that launches f<i> by name and emitted a
    # kernel keep credits to no function, why W[i], says `why: W[i]` (an unreached row as
    # unreached, a tie as a tie, ...); a file that reaches g<i> through a wrapper and emitted
    # such a kernel, the same in g<i>'s `no test launches it` row; h's two files with two whys
    # give both, in keep's order of them; e's row, of a keep step before the column, gives none
    # recorded; the header counts the rows by why, a row once per why it gives; the controls: c,
    # launched by a file with no row of ambiguous.tsv, and a table without ambiguous.tsv
    W = ['the file neither reaches nor imports the one function of its name',
         'two or more functions match its name alike',
         'a function of the compiled file matches its name as well',
         'the compiled file defines a function of its name too, and reaches no one library one',
         'the imports name one path and the reaches others',
         'neither the imports nor the reaches decide among the paths']
    wp = 'l/w.mojo'
    wr = ([dict(rank=str(i), path=f'f{i}.mojo', bytes='1', arch='sm_80', launches=f'f{i}',
                reaches='-') for i in range(6)] +
          [dict(rank=str(6 + i), path=f'g{i}.mojo', bytes='1', arch='sm_80', launches='-',
                reaches=f'g{i}@{wp}<{wp}:w{i}') for i in range(6)] +
          [dict(rank=str(12 + i), path=f'h{i}.mojo', bytes='1', arch='sm_80', launches='-',
                reaches=f'h@{wp}<{wp}:wh') for i in range(2)] +
          [dict(rank=str(14 + i), path=f'{n}.mojo', bytes='1', arch='sm_80', launches=n,
                reaches='-') for i, n in enumerate('ec')])
    wc = [dict(path=r['path'], arch='sm_80', exit='0', built='yes',
               kernels=r['path'][:-5] + '.nvptx.ll') for r in wr]
    wa = ([dict(file=f'{x}{i}.nvptx.ll', source=f'{x}{i}.mojo', function=f'{x}{i}', path=wp,
                kernel=f'{x}{i}_0123abcd', why=W[i], line='1') for x in 'fg' for i in range(6)] +
          [dict(file=f'h{i}.nvptx.ll', source=f'h{i}.mojo', function='h', path=wp,
                kernel='h_0123abcd', why=W[w], line='1') for i, w in ((0, 4), (1, 1))] +
          [dict(file='e.nvptx.ll', source='e.mojo', function='e', path=wp, kernel='e_0123abcd',
                line='1')])
    wfs = [(wp, f'{x}{i}') for x in 'fg' for i in range(6)] + [(wp, n) for n in 'hec']

    def why_table(rows: list[dict] | None) -> str:
        return table(ided(wfs), lambda n, t: wp, wr, wc, [], [], 'r1', {}, '# h', {}.get,
                     amb=rows)
    amb = 'emitted a specialization keep credits to no function, why: '
    check('table: ambiguous.tsv\'s why in the reason, each why, in a launching file\'s row and '
          'in the row of a function the files reach; two whys; a row with none; the header by '
          'why; the controls', [
              [unline(l)[:3] + unline(l)[5:7] for l in why_table(wa).split('\n')[2:] if l],
              why_table(wa).split('\n')[0].split('by why: ')[1].split('. The theorem')[0],
              [unline(l)[6] for l in why_table(None).split('\n')[2:] if l]], [
              [['c', wp, 'c.mojo', 'not compiled',
                'the file built at sm_80 and emitted no specialization of it'],
               ['e', wp, 'e.mojo', 'not compiled', f'the file built at sm_80 and {amb}no why '
                'recorded (a keep step before the column)']] +
              [[f'f{i}', wp, f'f{i}.mojo', 'not compiled', f'the file built at sm_80 and {amb}'
                f'{W[i]}'] for i in range(6)] +
              [[f'g{i}', wp, '-', 'no test launches it', f'the files that reach it built and '
                f'{amb}{W[i]} (1 of the 1 files that reach it: g{i}.mojo through w{i} ({wp}))']
               for i in range(6)] +
              [['h', wp, '-', 'no test launches it', f'the files that reach it built and {amb}'
                f'{W[1]}; {W[4]} (2 of the 2 files that reach it: h0.mojo through wh ({wp}); '
                f'h1.mojo through wh ({wp}))']],
              f'{W[0]} 2, {W[1]} 3, {W[2]} 2, {W[3]} 2, {OWN_TOO} 0, {W[4]} 3, {W[5]} 2, '
              f'{SAME_NAME_DEF} 0, {OFF_DEF} 0, {OFF_NAMED} 0, no why recorded (a keep step before '
              'the column) 1. '
              '0 rows of a launch that does not tell which definition of its name at the path it '
              'is (their reason ends `a row for each)`)',
              ['the file built at sm_80 and emitted no specialization of it'] * 2 +
              ['the file built at sm_80 and emitted no specialization of it'] * 6 +
              [f'the files that reach it built and emitted no specialization of it (1 of the 1 '
               f'files that reach it: g{i}.mojo through w{i} ({wp}))' for i in range(6)] +
              [f'the files that reach it built and emitted no specialization of it (2 of the 2 '
               f'files that reach it: h0.mojo through wh ({wp}); h1.mojo through wh ({wp}))']])
    # mojo's status: 124 and 137 are their own reasons and no status line its own (`not
    # compiled`), 134 does not build, nor does a status 0 whose files are not there; `built`
    es = ['-', '0', '124', '134', '137']
    own = table([('g.mojo', 'k', 1)], lambda n, t: 'g.mojo',
                [dict(rank=str(i), path=f'e{e}.mojo', bytes='1', arch='sm_80', launches='k')
                 for i, e in enumerate(es)],
                [dict(path=f'e{e}.mojo', arch='sm_80', exit=e, kernels='-', built='no')
                 for e in es], [], [], 'r1', {'e134.mojo': 'x.mojo:1:1: error: crashed\n'}, '# h',
                {}.get)
    check('table: mojo\'s status', [unline(l)[2:3] + unline(l)[5:7]
                                     for l in own.split('\n')[2:] if l], [
        ['e-.mojo', 'not compiled', OWN_EXIT['-']],
        ['e0.mojo', 'the file does not build', 'mojo exited 0 but its host file or a per-kernel '
         'file is missing'], ['e124.mojo', 'not compiled', OWN_EXIT['124']],
        ['e134.mojo', 'the file does not build', 'crashed'],
        ['e137.mojo', 'not compiled', OWN_EXIT['137']]])
    # a launch by definition (`launching`, order.tsv's `reaches` entries through no wrapper):
    # m.mojo's two `run`s (lines 2 and 6, as int8_matmul.mojo's `A.run` and `B.run`); a1.mojo's
    # own function launches the one at 2 only: a row of it, none of the one at 6 (its `no test
    # launches it` row); a2.mojo launches both: a row each; a3.mojo's launch tells neither (no
    # entry): a row each, its reason saying so (`LAUNCH_ALIKE`, counted in the header), and with
    # one definition, a row of it alone; a4.mojo launches a `run` of m.mojo that is no universe
    # definition (`:-`): a row of neither
    mp, two = 'l/m.mojo', [('l/m.mojo', 'run', 2), ('l/m.mojo', 'run', 6)]
    ls = {'a1': f'run@{mp}:2<-', 'a2': f'run@{mp}:2<-,run@{mp}:6<-', 'a3': '-',
          'a4': f'run@{mp}:-<-'}

    def launch_rows(fns: list, t: str) -> tuple:
        out = table(fns, lambda n, f: mp, [dict(rank='0', path=f'{t}.mojo', bytes='1',
                                                 arch='sm_80', launches='run', reaches=ls[t])],
                    [dict(path=f'{t}.mojo', arch='sm_80', exit='0', built='yes', kernels='-')],
                    [], [], 'r1', {}, '# h', {}.get, amb=[]).split('\n')
        return ([l.split('\t')[2:4] + l.split('\t')[6:8] for l in out[2:] if l],
                int(out[0].split('. ')[-2].split(' rows of a launch')[0]))
    none_of = 'the file built at sm_80 and emitted no specialization of it'
    other = ('-', 'no test launches it', 'the files that launch its name launch another function '
             'of that name, or do not say which')
    alike = none_of + LAUNCH_ALIKE
    check('table: a launch of one of two definitions, of both, of neither told, of one that is '
          'no universe definition; one definition, its launch told by none',
          [launch_rows(two, t) for t in ls] + [launch_rows(two[:1], 'a3')],
          [([['2', 'a1.mojo', 'not compiled', none_of], ['6', *other]], 0),
           ([['2', 'a2.mojo', 'not compiled', none_of], ['6', 'a2.mojo', 'not compiled', none_of]],
            0),
           ([['2', 'a3.mojo', 'not compiled', alike], ['6', 'a3.mojo', 'not compiled', alike]], 2),
           ([['2', *other], ['6', *other]], 0),
           ([['2', 'a3.mojo', 'not compiled', none_of]], 0)])
    # a resolved direct launch is a direct row: a test whose own function launches `m.f` of l/m.mojo
    # (its `reaches` entry through no wrapper) and that defines an `f` itself, so order.tsv's
    # `launches` has no `f` (written so before `own_launch`): l/m.mojo's `f` has the test's row,
    # not `no test launches it`; the same with `f` in `launches` (the control); a test that
    # launches only its own `f` (no entry, no name): no row of the test, `no test launches it`
    def direct_rows(launches: str, reaches: str) -> list:
        out = table([('l/m.mojo', 'f', 2)], lambda n, f: 'l/x.mojo',
                    [dict(rank='0', path='t.mojo', bytes='1', arch='sm_80', launches=launches,
                          reaches=reaches)],
                    [dict(path='t.mojo', arch='sm_80', exit='0', built='yes', kernels='-')],
                    [], [], 'r1', {}, '# h', {}.get, amb=[]).split('\n')
        return [l.split('\t')[2:4] + l.split('\t')[6:7] for l in out[2:] if l]
    check('table: a resolved direct launch of l/m.mojo\'s f by a test with its own f is its row; '
          'with the name in launches (the control); a test launching only its own f',
          [direct_rows('-', 'f@l/m.mojo:2<-'), direct_rows('f', 'f@l/m.mojo:2<-'),
           direct_rows('-', '-')],
          [[['2', 't.mojo', 'not compiled']], [['2', 't.mojo', 'not compiled']],
           [['2', '-', 'no test launches it']]])
    check('built',[built(dict(exit=e, built=b)) for e, b in (
        ('0', 'yes'), ('0', 'no'), ('1', 'no'), ('0', 'host'), ('1', 'host'))],
          [True, False, False, True, False])
    runs = 'start\tend\tcompiled\tagain\texit\n' + ''.join(
        f'2026-11-30T0{h}:00:00Z\t2026-11-30T0{h}:30:00Z\t{n}\t0\t0\n' for h, n in ((4, 2), (5, 1)))
    check('compiled_counts: the total and the last run\'s, or none recorded',
          [compiled_counts(rc, runs), compiled_counts(rc, '')],
          ["4 files compiled in all (compile.tsv's paths), 1 of them by the last compile run "
           '(2026-11-30T05:00:00Z to 2026-11-30T05:30:00Z, compile_runs.tsv)',
           "4 files compiled in all (compile.tsv's paths), the last compile run not recorded"])
    return {}


def part_attempt(env: dict) -> dict:
    """Checks the attempt step with a fake worker (its shards, its lock, SIGTERM at each point), in
    `env['o']` (a part of `self_test`: see safe_sweep_test.py)."""
    S, check, o, result = env['S'], env['check'], env['o'], env['result']
    # an attempt run owns its shards (a fake worker, `ATTEMPT`, its mode read from files of
    # the directory $FAKE_ATTEMPT): a run whose parent is killed (SIGKILL: no handler runs, the
    # lock freed by its death) leaves its worker running; a new run takes the lock and its
    # worker writes its shard, then lets the old worker write its own (`go`) and waits for it
    # (`done`); the new run's merge reads its own run's directory only, so attempts.tsv has the
    # new row alone, and the old shard stays in the old run's directory
    worker = """import os, pathlib, subprocess, sys, time
run, files, rev, shard = sys.argv[1:5]
ctl = pathlib.Path(os.environ['FAKE_ATTEMPT'])
def wait(name):
    for _ in range(400):
        if (ctl / name).exists():
            return
        time.sleep(0.05)
def row(f, tail=''):
    # a row named f at the digest and kernel of the shard's first kept row (so the step counts
    # it attempted)
    i = int(shard.split('/')[0])
    r = [l.split('\\t') for l in (pathlib.Path(run) / 'kept.tsv').read_text().split('\\n')[1:]
         if l and not l.startswith('#')][i]
    (pathlib.Path(run) / ('attempts.' + str(i) + '.tsv')).write_text(
        'file\\tsha256\\tkernel\\trevision\\toutcome\\treason\\n'
        + f + '\\t' + r[4] + '\\t' + r[3] + '\\t' + rev + '\\tautomation failure\\tfake\\n' + tail)
if (ctl / 'kept').exists():
    i, k = map(int, shard.split('/'))
    rows = [l.split('\\t') for l in (pathlib.Path(run) / 'kept.tsv').read_text().split('\\n')[1:]
            if l and not l.startswith('#')]
    with open(pathlib.Path(run) / ('attempts.' + str(i) + '.tsv'), 'w') as f:
        f.write('file\\tsha256\\tkernel\\trevision\\toutcome\\treason\\n')
        for j, r in enumerate(rows):
            if j % k == i:
                f.write('\\t'.join([r[0], r[4], r[3], rev, 'automation failure', 'fake']) + '\\n')
elif (ctl / 'sleep').exists():
    g = subprocess.Popen(['sleep', '60'])
    (ctl / 'pids').write_text(str(os.getpid()) + ' ' + str(g.pid))
    time.sleep(60)
elif (ctl / 'new').exists():
    row('new.ll')
    (ctl / 'go').touch()
    wait('done')
elif (ctl / 'term').exists():
    cut = (ctl / 'cut').exists()
    row('term.ll', 'cut.ll\\tcut-sha\\tk\\t' + rev + '\\tautomation failure\\tfa' if cut else '')
    if (ctl / 'term').read_text():
        os.kill(int((ctl / 'term').read_text()), 15)
        time.sleep(30 if cut else 0.3)
elif (ctl / 'stale').exists():
    if shard.startswith('0/'):
        row('stale.ll')
        (ctl / 'pid0').write_text(str(os.getppid()))
        (ctl / 'failed').touch()
        sys.exit('k1.ll: bytes at digest d, kept.tsv records s\\nkept.tsv is stale')
    wait('failed')
    gone = '/proc/' + (ctl / 'pid0').read_text() + '/stat'
    for _ in range(400):
        try:
            if open(gone).read().rsplit(') ', 1)[1][0] == 'Z':
                break
        except OSError:
            break
        time.sleep(0.05)
    row('live.ll')
    if (ctl / 'stale').read_text():
        os.kill(int((ctl / 'stale').read_text()), 15)
        time.sleep(30)
elif (ctl / 'noshard').exists():
    if shard.startswith('0/'):
        row('term.ll')
        if (ctl / 'noshard').read_text():
            os.kill(int((ctl / 'noshard').read_text()), 15)
            time.sleep(0.3)
elif (ctl / 'utf8').exists():
    row('term.ll')
    with open(pathlib.Path(run) / 'attempts.0.tsv', 'ab') as f:
        f.write(b'cut\\xc3\\xa9.ll\\tcut-sha\\tk\\t' + rev.encode()
                + b'\\tautomation failure\\tfa\\xc3')
else:
    (ctl / 'started').touch()
    wait('go')
    row('old.ll')
    (ctl / 'done').touch()
"""
    real_attempt, real_popen = S.ATTEMPT, subprocess.Popen

    def attempt_state(name: str, n: int = 2) -> pathlib.Path:
        # n kept files (k1.ll, then k2.ll) at their digests, none with an attempt at the revision
        # (so a run starts one worker or two)
        a = o / name
        (a / 'kept').mkdir(parents=True)
        (a / 'ctl').mkdir()
        rows = ''
        for f, b in (('k1.ll', b'one'), ('k2.ll', b'two'))[:n]:
            (a / 'kept' / f).write_bytes(b)
            rows += f'{f}\ts.mojo\tf\tk\t{hashlib.sha256(b).hexdigest()}\tsm_80\tp.mojo\n'
        (a / 'kept.tsv').write_text('file\tsource\tfunction\tkernel\tsha256\tarch\tpath\n'
                                    '# generation g\n' + rows)
        (a / 'attempts.tsv').write_text('file\tsha256\tkernel\trevision\toutcome\treason\n'
                                        'was.ll\tw\tk\tr0\tautomation failure\tbefore\n')
        os.environ['FAKE_ATTEMPT'] = str(a / 'ctl')
        return a

    def waited(f: pathlib.Path) -> bool:
        for _ in range(400):
            if f.exists():
                return True
            time.sleep(0.05)
        return False

    def ended(sid: int) -> list:
        # the processes left of a worker's session, zombies not counted, then killed (a
        # failing case leaves none)
        def running(q: int) -> bool:
            try:
                return pathlib.Path('/proc', str(q), 'stat').read_text().rsplit(') ', 1)[1][0] \
                    != 'Z'
            except OSError:
                return False
        left = [(q, g) for q, g in session(sid) if running(q)]
        for g in {g for _, g in left}:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(g, signal.SIGKILL)
        return left
    a = attempt_state('attempt_handoff', 1)
    S.ATTEMPT = [sys.executable, '-c', worker]
    try:
        pid = os.fork()
        if pid == 0:
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    cmd_attempt(a, a / 'kept', 1)
            finally:
                os._exit(0)
        started = waited(a / 'ctl' / 'started')
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        (a / 'ctl' / 'new').touch()
        with contextlib.redirect_stdout(io.StringIO()):
            got = result(cmd_attempt, a, a / 'kept', 1)
        done = waited(a / 'ctl' / 'done')
    finally:
        S.ATTEMPT = real_attempt
    runs = sorted((a / 'attempt_runs').iterdir()) if (a / 'attempt_runs').is_dir() else []
    check('attempt: a killed run\'s worker writes its shard after a new run took the lock; '
          'the new run does not merge it',
          (started, done, got, [(r['file'], r['reason']) for r in read_tsv(a / 'attempts.tsv')],
           len(runs), sorted(read_tsv(r / 'attempts.0.tsv')[0]['file'] for r in runs
                             if (r / 'attempts.0.tsv').exists()),
           sorted(f.name for f in a.iterdir() if f.name.startswith('attempts.'))),
          (True, True, 0, [('was.ll', 'before'), ('new.ll', 'fake')], 2, ['new.ll', 'old.ll'],
           ['attempts.tsv']))
    # a SIGTERM to the step while its worker runs (sent once the worker has started a process
    # of its own, a `sleep`, in its group), and an exception in the step (the second worker's
    # start fails): the step returns 143 within 15 s, or raises, having ended the started
    # worker's session (no process of it left) before it returns, attempts.tsv with no new row
    # (the worker completed none), the lock free after it (a further step takes it)
    for how in ('SIGTERM', 'exception'):
        a = attempt_state('attempt_' + how)
        (a / 'ctl' / 'sleep').touch()
        sids = []

        class Started(real_popen):
            # a worker's start (not `tree`'s git)
            def __init__(self, *args, **kw):
                if args[0][:1] != ['/usr/bin/time']:
                    super().__init__(*args, **kw)
                    return
                if sids and how == 'exception':
                    raise OSError('the second worker does not start')
                super().__init__(*args, **kw)
                sids.append(self.pid)
                if how == 'SIGTERM' and waited(a / 'ctl' / 'pids'):
                    os.kill(os.getpid(), signal.SIGTERM)
        S.ATTEMPT = [sys.executable, '-c', worker]
        subprocess.Popen = Started
        t0 = time.time()
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = result(cmd_attempt, a, a / 'kept', 2 if how == 'exception' else 1)
        finally:
            S.ATTEMPT, subprocess.Popen = real_attempt, real_popen
        soon = time.time() - t0 < 15
        left = [ended(s) for s in sids]
        fd = hold(a, 'attempt')
        if fd is not None:
            os.close(fd)
        check(f'attempt: {"an" if how == "exception" else "a"} {how} ends its workers\' '
              'sessions before the lock is released',
              (got, soon, len(sids), left, [r['file'] for r in read_tsv(a / 'attempts.tsv')],
               fd is not None),
              (143 if how == 'SIGTERM' else
               'raised OSError: the second worker does not start', True, 1, [[]], ['was.ll'],
               True))
    # a SIGTERM sent by the worker as it ends (its row written; mode `term`, the file holding
    # the step's pid), during the merge (a fake `merge_attempts` that signals the step, then
    # merges), or by a worker that then writes on (`cut`: its shard ends in a part of a row with
    # no line break, and it runs until the step ends its session): the step exits 143 with the
    # rows its worker completed merged (so the next run attempts only the rest), the cut row
    # not, no attempts.tsv.new, the run recorded; the control, the same worker and no signal:
    # its row merged, exit 0
    real_merge, terms = S.merge_attempts, []

    def merge_term(*args):
        os.kill(os.getpid(), signal.SIGTERM)
        return real_merge(*args)
    for how in ('worker', 'merge', 'cut', 'none'):
        a = attempt_state('attempt_term_' + how, 1)
        (a / 'ctl' / 'term').write_text(str(os.getpid()) if how in ('worker', 'cut') else '')
        if how == 'cut':
            (a / 'ctl' / 'cut').touch()
        S.ATTEMPT = [sys.executable, '-c', worker]
        if how == 'merge':
            S.merge_attempts = merge_term
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = result(cmd_attempt, a, a / 'kept', 1)
        finally:
            S.ATTEMPT, S.merge_attempts = real_attempt, real_merge
        terms.append((got, [r['file'] for r in read_tsv(a / 'attempts.tsv')],
                      (a / 'attempts.tsv.new').exists(), (a / 'runs.tsv').exists()))
    check('attempt: a SIGTERM (the worker\'s as it ends, the merge\'s, one before a cut row): 143, '
          'the completed rows merged; the control merged', terms,
          [(143, ['was.ll', 'term.ll'], False, True)] * 3 + [(0, ['was.ll', 'term.ll'], False,
                                                               True)])
    # the merge takes, on a SIGTERM as on a normal end, only the shards of workers the step did
    # not last see ended by a failure of their own: worker 0 writes a row (stale.ll), reports a
    # stale input and exits 1, then worker 1, once worker 0 has ended, writes its row (live.ll)
    # and sends the step a SIGTERM (mode `stale`, the file holding the step's pid), killed as
    # the step ends its session: exit 143, live.ll merged, stale.ll not, a line for worker 0 and
    # one counting its kept row with no attempt; the control, no SIGTERM: exit 1 (a worker
    # failed), attempts.tsv unchanged; a shard whose last line ends inside a two-byte character
    # (mode `utf8`, a lone first byte of `é` after a complete `é`, its one kept row): its complete
    # row merged, the cut line not, exit 0
    rev = revision(S.ROOT)

    def attempt_lines(out: str) -> list[str]:
        # the step's lines on a worker's shard: skipped, not merged, or rows with no attempt
        return [x.replace(rev, 'REV') for x in out.splitlines() if x.startswith('worker ')
                and ('skipped' in x or 'not merged' in x or 'no attempt at revision' in x)]

    def attempt_cases(cases) -> list:
        # each case (name, mode, the mode file's text, workers, kept rows) run: its exit, the
        # files of attempts.tsv, `attempt_lines`
        merged = []
        for how, mode, ctl, n, rows in cases:
            a = attempt_state('attempt_merge_' + how.replace(', ', '_').replace(' ', '_'), rows)
            (a / 'ctl' / mode).write_text(ctl)
            S.ATTEMPT = [sys.executable, '-c', worker]
            try:
                with contextlib.redirect_stdout(io.StringIO()) as out:
                    got = result(cmd_attempt, a, a / 'kept', n)
            finally:
                S.ATTEMPT = real_attempt
            merged.append((how, got, [r['file'] for r in read_tsv(a / 'attempts.tsv')],
                           attempt_lines(out.getvalue())))
        return merged
    check('attempt: a SIGTERM after a worker reported a stale input: its rows not merged, the '
          'killed worker\'s merged; the control without it; a shard cut inside a two-byte '
          'character',
          attempt_cases((('stale, a SIGTERM', 'stale', str(os.getpid()), 2, 2),
                         ('stale', 'stale', '', 2, 2),
                         ('a cut two-byte character', 'utf8', '', 1, 1))),
          [('stale, a SIGTERM', 143, ['was.ll', 'live.ll'],
            ['worker 0/2: had exited 1 by itself; its 1 complete rows not merged',
             'worker 0/2: 1 of its 1 kept rows have no attempt at revision REV: k1.ll']),
           ('stale', 1, ['was.ll'], []),
           ('a cut two-byte character', 0, ['was.ll', 'term.ll'], [])])
    # a normal end that leaves a kept row it attempted with no attempt at the revision: a worker
    # that writes no shard (mode `noshard`, worker 1 of 2), and one worker whose shard has a row
    # for the first of its two kept rows only (mode `term`, no signal): the complete rows merged,
    # a line counting each worker's missing rows, exit 3 (`INCOMPLETE`); the control, every
    # shard with a row per kept row (mode `kept`, 2 workers): exit 0, no such line; a SIGTERM
    # (worker 0 sends it after its row, worker 1 writes no shard): 143, worker 0's row merged
    check('attempt: a missing shard or a shard short of a row on a normal end: the complete rows '
          'merged, the missing ones named, exit INCOMPLETE; every shard complete: 0; a SIGTERM '
          'with a shard missing: 143, the complete rows merged',
          attempt_cases((('no shard', 'noshard', '', 2, 2), ('a short shard', 'term', '', 1, 2),
                         ('every shard', 'kept', '', 2, 2),
                         ('no shard, a SIGTERM', 'noshard', str(os.getpid()), 2, 2))),
          [('no shard', 3, ['was.ll', 'term.ll'],
            ['worker 1/2: no attempts.1.tsv; skipped',
             'worker 1/2: 1 of its 1 kept rows have no attempt at revision REV: k2.ll']),
           ('a short shard', 3, ['was.ll', 'term.ll'],
            ['worker 0/1: 1 of its 2 kept rows have no attempt at revision REV: k2.ll']),
           ('every shard', 0, ['was.ll', 'k1.ll', 'k2.ll'], []),
           ('no shard, a SIGTERM', 143, ['was.ll', 'term.ll'],
            ['worker 1/2: no attempts.1.tsv; skipped',
             'worker 1/2: 1 of its 1 kept rows have no attempt at revision REV: k2.ll'])])
    # a SIGTERM between the two publications (a fake `os.replace` that replaces attempts.tsv,
    # then signals the step) is the step's, recorded by its handler: the step writes runs.tsv's
    # row and exits 143, and the caller's handler (one that notes what the two files hold) is
    # not run; after it attempts.tsv has the run's row and runs.tsv the run
    a = attempt_state('attempt_term_publish', 1)
    (a / 'ctl' / 'term').write_text('')
    real_replace, at_term = os.replace, []

    def replace_term(x, y):
        real_replace(x, y)
        if pathlib.Path(y).name == 'attempts.tsv':
            os.kill(os.getpid(), signal.SIGTERM)
    prev = signal.signal(signal.SIGTERM, lambda *_: at_term.append(
        ([r['file'] for r in read_tsv(a / 'attempts.tsv')],
         len(read_tsv(a / 'runs.tsv')) if (a / 'runs.tsv').exists() else 0)))
    S.ATTEMPT, os.replace = [sys.executable, '-c', worker], replace_term
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            got = result(cmd_attempt, a, a / 'kept', 1)
    finally:
        S.ATTEMPT, os.replace = real_attempt, real_replace
        signal.signal(signal.SIGTERM, prev)
    check('attempt: a SIGTERM between attempts.tsv\'s replace and runs.tsv\'s record is the '
          'step\'s, both written', (got, at_term, [r['file'] for r in read_tsv(a / 'attempts.tsv')],
                                    len(read_tsv(a / 'runs.tsv'))),
          (143, [], ['was.ll', 'term.ll'], 1))
    # the step restores the signal mask it found (`masked`, the compile step's case): entered
    # with SIGTERM blocked, the SIGTERM its worker sends as it ends (mode `term`) is the
    # caller's, none of the step's (exit 0, the run's row merged), still pending and still
    # blocked after it; the controls, entered unblocked, with no signal (exit 0) and with that
    # SIGTERM (exit 143, the run's row merged): unblocked after it, none pending
    masks = []
    for how in ('blocked', 'unblocked', 'unblocked, a SIGTERM'):
        a = attempt_state('attempt_mask_' + how.replace(', ', '_').replace(' ', '_'), 1)
        (a / 'ctl' / 'term').write_text('' if how == 'unblocked' else str(os.getpid()))
        S.ATTEMPT = [sys.executable, '-c', worker]
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = env['masked'](how, lambda: result(cmd_attempt, a, a / 'kept', 1))
        finally:
            S.ATTEMPT = real_attempt
        masks.append(got + ([r['file'] for r in read_tsv(a / 'attempts.tsv')],))
    check('attempt: entered with SIGTERM blocked, it leaves it blocked and a SIGTERM pending; '
          'entered unblocked, unblocked', masks,
          [(0, True, True, ['was.ll', 'term.ll']), (0, False, False, ['was.ll', 'term.ll']),
           (143, False, False, ['was.ll', 'term.ll'])])
    # the kept files are hashed before any worker starts: one changed (k1.ll), one gone (k2.ll):
    # the step names both and exits 1, having started no worker (`mark`, which would note its
    # start), made no run directory and left attempts.tsv unchanged
    mark = [sys.executable, '-c',
            'import os, pathlib; pathlib.Path(os.environ["FAKE_ATTEMPT"], "ran").touch()']
    a = attempt_state('attempt_stale')
    (a / 'kept' / 'k1.ll').write_bytes(b'changed')
    (a / 'kept' / 'k2.ll').unlink()
    S.ATTEMPT = mark
    try:
        with contextlib.redirect_stdout(io.StringIO()) as out:
            got = result(cmd_attempt, a, a / 'kept', 2)
    finally:
        S.ATTEMPT = real_attempt
    check('attempt: a changed and a missing kept file refused before any worker starts',
          (got, [l.split(':')[0] for l in out.getvalue().split('\n') if ': bytes at digest' in l],
           (a / 'ctl' / 'ran').exists(), (a / 'attempt_runs').exists(),
           [r['file'] for r in read_tsv(a / 'attempts.tsv')]),
          (1, ['k1.ll', 'k2.ll'], False, False, ['was.ll']))
    # the rows a run attempts (`unattempted`): k1.ll's digest and kernel have a row at the revision
    # (reused), k2.ll's one at an older revision only, k3.ll (k1.ll's bytes) one at another
    # kernel only; of 8 workers asked, 2 start, each attempting its shard of the run's kept.tsv
    # (mode `kept`: a row per kept row of its shard); then a rerun, every row reused, starts no
    # worker (`mark`): exit 0, a run of 0 attempts and 0 workers recorded, attempts.tsv the same
    a = attempt_state('attempt_pending')
    rev = revision(S.ROOT)
    sha = {f: hashlib.sha256((a / 'kept' / f).read_bytes()).hexdigest() for f in ('k1.ll', 'k2.ll')}
    shutil.copyfile(a / 'kept' / 'k1.ll', a / 'kept' / 'k3.ll')
    with open(a / 'kept.tsv', 'a') as f:
        f.write(f'k3.ll\ts.mojo\tf\tk3\t{sha["k1.ll"]}\tsm_80\tp.mojo\n')
    (a / 'attempts.tsv').write_text(
        'file\tsha256\tkernel\trevision\toutcome\treason\n'
        f'k1.ll\t{sha["k1.ll"]}\tk\t{rev}\tautomation failure\tbefore\n'
        f'k2.ll\t{sha["k2.ll"]}\tk\tr0\tautomation failure\tbefore\n')
    (a / 'ctl' / 'kept').touch()
    reruns = []
    for cmd, k in (([sys.executable, '-c', worker], 8), (mark, 8)):
        S.ATTEMPT = cmd
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = result(cmd_attempt, a, a / 'kept', k)
        finally:
            S.ATTEMPT = real_attempt
        run = sorted((a / 'attempt_runs').iterdir())[-1]
        reruns.append((got, [r['file'] for r in read_tsv(run / 'kept.tsv')],
                       sorted(f.name for f in run.glob('attempt.*.log')),
                       [(r['file'], r['kernel'], r['revision'] == rev, r['reason'])
                        for r in read_tsv(a / 'attempts.tsv')],
                       [(r['attempts'], r['workers']) for r in read_tsv(a / 'runs.tsv')]))
    check('attempt: the run\'s kept.tsv holds the rows with no attempt at their digest, kernel '
          'and revision, in min(workers, rows) workers', reruns[0],
          (0, ['k2.ll', 'k3.ll'], ['attempt.0.log', 'attempt.1.log'],
           [('k1.ll', 'k', True, 'before'), ('k2.ll', 'k', False, 'before'),
            ('k2.ll', 'k', True, 'fake'), ('k3.ll', 'k3', True, 'fake')], [('2', '2')]))
    check('attempt: a rerun with every kept row reused starts no worker',
          (reruns[1], (a / 'ctl' / 'ran').exists()),
          ((0, [], [], reruns[0][3], [('2', '2'), ('0', '0')]), False))
    # a worker that writes its row and exits 1, with no SIGTERM: exit 1, attempts.tsv unchanged
    # (its row not merged), no run recorded
    a = attempt_state('attempt_fail', 1)
    (a / 'ctl' / 'term').write_text('')
    S.ATTEMPT = [sys.executable, '-c', worker + 'sys.exit(1)\n']
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            got = result(cmd_attempt, a, a / 'kept', 1)
    finally:
        S.ATTEMPT = real_attempt
    check('attempt: a worker\'s failure publishes none of its rows',
          (got, [r['file'] for r in read_tsv(a / 'attempts.tsv')], (a / 'runs.tsv').exists()),
          (1, ['was.ll'], False))
    os.environ.pop('FAKE_ATTEMPT', None)
    return {}


def part_picks(env: dict) -> dict:
    """Checks `corpus_pick` (a part of `self_test`: see safe_sweep_test.py)."""
    check = env['check']
    picks = corpus_pick([dict(file='x1', function='f', source='s', path='a.mojo'),
                         dict(file='x2', function='f', source='s', path='a.mojo'),
                         dict(file='x3', function='f', source='t', path='a.mojo')],
                        {'x1': 9, 'x2': 4, 'x3': 7})
    check('corpus_pick', [k['file'] for k in picks], ['x2', 'x3'])
    # two functions of one name in two modules, emitted by one test: one representative each
    picks = corpus_pick([dict(file='y1', function='f', source='s', path='a.mojo'),
                         dict(file='y2', function='f', source='s', path='b.mojo'),
                         dict(file='y3', function='f', source='s', path='b.mojo')],
                        {'y1': 9, 'y2': 4, 'y3': 7})
    check('corpus_pick: one name at two library paths emitted by one test, a row of each path',
          [k['file'] for k in picks], ['y1', 'y2'])
    return {}
