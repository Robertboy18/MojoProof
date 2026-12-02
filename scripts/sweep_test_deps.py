"""The self-test's checks of a compile's record (sweep_deps.py), on part_identity's off_def state
(its keep and table runs, `env['off_def']`): the toolchain's lines; a module beside the test or in a
package beside it changed while the test did not, the compiler's package, driver or version moved,
a compile with no record, a record of an earlier format (the legacy step's), one at `toolchain -`
and an IR file not the bytes recorded, each refused by keep and the table (`compile it again`); no
compile table, an order.tsv with no `# read` line, a kept row whose source has no built row and one
whose digest is no IR file's, refused; the control. Then the compile step with a fake mojoc.sh
(`compiles`): inputs changed during the compile (the test tree's, the copy mojoc.sh compiled), a
write into the read-only copy, no toolchain (`$MOJO` unset, mojoc.sh with or without a default),
a `MODULAR_` variable, a helper changed after the compile, and a record of an earlier format
compiled again with its reproduction. Parts as
safe_sweep_test.py's docstring says."""
import os
import shutil

from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)

TESTS = ('off1.mojo', 'off2.mojo', 'off3.mojo')


def fake_venv(root: pathlib.Path) -> pathlib.Path:
    """A fake toolchain under `root` for the self-test's compiles: a venv whose `bin/mojo` is a
    launcher, whose site-packages has the compiler's distribution, a `mojo` package, the driver
    `modular/bin/mojo`, a shared library and one package (`std.mojoc`); returns the launcher's
    path (the value of MOJO that names it, `toolchain`)."""
    site = root / 'lib' / 'python3.12' / 'site-packages'
    for f, b in (('modular/lib/mojo/std.mojoc', b'std 1'), ('modular/bin/mojo', b'driver 1'),
                 ('modular/lib/libM.so', b'lib 1'), ('mojo/__init__.py', b''),
                 ('mojo_compiler-1.0.dist-info/METADATA', b'Name: mojo-compiler\n')):
        (site / f).parent.mkdir(parents=True, exist_ok=True)
        (site / f).write_bytes(b)
    (root / 'bin').mkdir(parents=True, exist_ok=True)
    (root / 'bin' / 'mojo').write_bytes(b'#!/bin/sh\n')
    return root / 'bin' / 'mojo'


def evident(src: pathlib.Path, state: pathlib.Path) -> None:
    """Gives a hand-written state the evidence keep and the table require (`compiles_changed`,
    `deps_changed`), for the checks of other things: order.tsv's `# read` lines (`READ_LINE`) for
    the paths of its rows whose files are under `src`, when it has none, and for each built row
    of compile.tsv whose file is there and whose compile `unverified` does not credit or records
    no `compile.sha256`, those and a record (`record`) of its inputs now at the toolchain MOJO
    names (`fake_venv`) and its IR files; a state of an earlier layout or columns is left as it
    is (the steps refuse it first)."""
    order, log = state / 'order.tsv', state / 'compile.tsv'
    if order.is_file() and READ_LINE not in order.read_text():
        text = order.read_text()
        order.write_text(text + ''.join(
            f'{READ_LINE}{r["path"]}\t{file_digest(src / r["path"])}\t{src / r["path"]}\n'
            for r in read_tsv_text(text) if 'path' in r and (src / r['path']).is_file()))
    if not log.is_file() or log.read_text().split('\n', 1)[0].split('\t') != COMPILE_COLS:
        return
    tools = toolchain_lines(toolchain())
    for c in read_tsv(log):
        d = out_dir(state, c)
        if (built(c) and d.is_dir() and (src / c['path']).is_file() and (
                unverified(src, {c['path']: d}) or not (d / 'compile.sha256').is_file())):
            (d / 'compile.sha256').write_text(file_digest(src / c['path']) + '\n')
            (d / SNAPSHOT).write_text(record(inputs(src / c['path'], tools), ir_digests(d)))


def keep_ev(src: pathlib.Path, state: pathlib.Path, *a):
    """`cmd_keep` on a state given its evidence first (`evident`)."""
    evident(src, state)
    return cmd_keep(src, state, *a)


def table_ev(src: pathlib.Path, state: pathlib.Path, *a):
    """`cmd_table` on a state given its evidence first (`evident`)."""
    evident(src, state)
    return cmd_table(src, state, *a)


def part_deps(env: dict) -> dict:
    """The cases of the module docstring, the off_def state's files restored after each, at the
    toolchain MOJO names (`fake_venv`, set by `self_test`)."""
    check, od = env['check'], env['off_def']
    ss, src, steps, order, sweep = od['ss'], od['src'], od['steps'], od['order'], od['sweep']
    sha = lambda b: hashlib.sha256(b).hexdigest()
    site = toolchain()
    tools = toolchain_lines(site)
    check('toolchain: the site-packages MOJO names, its distributions, its packages\' and its '
          'compiler\'s files by digest',
          tools, [f'toolchain {site}', 'dist mojo_compiler-1.0.dist-info',
                  f'lib std.mojoc {sha(b"std 1")}',
                  f'compiler bin/mojo {sha(b"#!/bin/sh" + bytes([10]))}',
                  f'compiler lib/python3.12/site-packages/modular/bin/mojo {sha(b"driver 1")}',
                  f'compiler lib/python3.12/site-packages/modular/lib/libM.so {sha(b"lib 1")}',
                  f'compiler lib/python3.12/site-packages/mojo/__init__.py {sha(b"")}'])
    helper, pkg = src / 'off_helper.mojo', src / 'offpkg'
    pkg.mkdir()
    (pkg / '__init__.mojo').write_text('')
    (pkg / 'm.mojo').write_text('def m() -> Int:\n    return 1\n')
    helper.write_text('def helper() -> Int:\n    return 1\n')
    deps = {t: ss / 'out' / out_key(t) / '0' / SNAPSHOT for t in TESTS}

    def again() -> None:
        # each test's record of its inputs now (a module and a package beside the tests added)
        for t, f in deps.items():
            f.write_text(record(inputs(src / t, tools), ir_digests(f.parent)))

    def both() -> list:
        sweep.unlink(missing_ok=True)
        return [(g, out.split('\n')[0], w) for g, out, w, _ in steps(order)]

    def no(why: str) -> list:
        return [(1, f'table: {why}; {sweep} not written', False),
                (1, f'keep: {why}; nothing kept', False)]
    again()
    check('deps: the control, each compile\'s record its inputs now (a module and a package '
          'beside the tests, the toolchain): refused by neither',
          [(g, out.startswith(('table: ', 'keep: ')), w) for g, out, w in both()],
          [(0, False, True), (0, False, True)])
    seen = []
    for f, new in ((helper, b'def helper() -> Int:\n    return 2\n'),
                   (pkg / 'm.mojo', b'def m() -> Int:\n    return 2\n')):
        old = f.read_bytes()
        f.write_bytes(new)
        seen.append(both())
        f.write_bytes(old)
    rel = lambda f: f.relative_to(src)
    moved = lambda f, a, b: (f'off1.mojo: compiled at other inputs (recorded `import {rel(f)} '
                             f'{sha(a)}`; now `import {rel(f)} {sha(b)}`) (and 2 more files): '
                             'compile it again')
    check('deps: a module beside the test changed, the test not; a module of a package beside it',
          seen, [no(moved(helper, b'def helper() -> Int:\n    return 1\n',
                          b'def helper() -> Int:\n    return 2\n')),
                 no(moved(pkg / 'm.mojo', b'def m() -> Int:\n    return 1\n',
                          b'def m() -> Int:\n    return 2\n'))])
    seen = []
    for f, new in ((site / 'modular' / 'lib' / 'mojo' / 'std.mojoc', b'std 2'),
                   (site / 'modular' / 'bin' / 'mojo', b'driver 2')):
        old = f.read_bytes()
        f.write_bytes(new)
        seen.append(both())
        f.write_bytes(old)
    dist = site / 'mojo_compiler-1.0.dist-info'
    dist.rename(site / 'mojo_compiler-1.1.dist-info')
    seen.append(both())
    (site / 'mojo_compiler-1.1.dist-info').rename(dist)
    drv = 'compiler lib/python3.12/site-packages/modular/bin/mojo'
    check('deps: the compiler\'s package changed; its driver; its version', seen,
          [no(f'off1.mojo: compiled at other inputs (recorded `lib std.mojoc {sha(b"std 1")}`; '
              f'now `lib std.mojoc {sha(b"std 2")}`) (and 2 more files): compile it again'),
           no(f'off1.mojo: compiled at other inputs (recorded `{drv} {sha(b"driver 1")}`; now '
              f'`{drv} {sha(b"driver 2")}`) (and 2 more files): compile it again'),
           no('off1.mojo: compiled at other inputs (recorded `dist mojo_compiler-1.0.dist-info`; '
              'now `dist mojo_compiler-1.1.dist-info`) (and 2 more files): compile it again')])
    # on the off_def state: a compile with no record, one of an earlier format (the
    # legacy step's, before this one: no compiler or IR digests), one at `toolchain -`, an IR
    # file not the bytes recorded; no compile table, an order.tsv with no `# read` line, a kept
    # row whose source has no built row (the table) and one whose digest is no IR file's
    o2, k2 = deps['off2.mojo'], ss / 'out' / out_key('off2.mojo') / '0'
    good = o2.read_text()
    legacy = (f'# compile snapshot {"0" * 64}\n# legacy 483e1348: the test tree and the library '
              'source matched\n' + ''.join(l + '\n' for l in inputs(src / 'off2.mojo', tools)
                                           if not l.startswith('compiler ')))
    seen = []
    for text in (None, legacy, record(inputs(src / 'off2.mojo', toolchain_lines(None)),
                                      ir_digests(k2))):
        o2.unlink() if text is None else o2.write_text(text)
        seen.append(both())
        o2.write_text(good)
    kern = sorted(k2.glob('*.nvptx.ll'))[0]
    kb = kern.read_bytes()
    kern.write_bytes(kb + b'; x\n')
    seen.append(both())
    kern.write_bytes(kb)
    check('deps: a compile with no record; a record of an earlier format (the legacy step\'s); one '
          'at `toolchain -`; an IR file not the bytes recorded: each refused', seen,
          [no(f'off2.mojo: its compile has no record ({o2}): unverified: compile it again'),
           no(f'off2.mojo: its record ({o2}) is of an earlier format, with no compiler or IR '
              'digests (a compile before them, or the legacy step\'s): unverified: compile it '
              'again'),
           no(f'off2.mojo: its record ({o2}): it names no toolchain (`toolchain -`: $MOJO is '
              'unset or names no mojo with a site-packages): compile it again'),
           no(f'off2.mojo: its IR files are not the bytes its compile emitted (recorded `ir '
              f'{kern.name} {sha(kb)}`; now `ir {kern.name} {sha(kb + b"; x" + bytes([10]))}`): '
              'compile it again')])
    log, kept = ss / 'compile.tsv', ss / 'kept.tsv'
    ct, kt = log.read_text(), kept.read_text()
    log.unlink()
    seen = [both()]
    log.write_text(ct)
    seen.append([(g, out.split('\n')[0], w) for g, out, w, _ in steps(
        ''.join(l + '\n' for l in order.split('\n') if l and not l.startswith(READ_LINE)))])
    sweep.unlink(missing_ok=True)
    log.write_text(''.join(l + '\n' for l in ct.split('\n') if l and not l.startswith('off2.')))
    k_off2 = [k for k in read_tsv(kept) if k['source'] == 'off2.mojo']
    more = f' (and {len(k_off2) - 1} more rows)' if len(k_off2) > 1 else ''
    seen.append(both()[0])
    log.write_text(ct)
    sweep.unlink(missing_ok=True)
    zeros = [kt.replace(k_off2[0]['sha256'], '0' * 64), (ss / 'ambiguous.tsv').read_text()]
    seen.append([(g, out.split('\n')[0], w) for g, out, w, _ in steps(order, kept=zeros)][0])
    kept.write_text(kt)
    check('deps: no compile table; an order.tsv with no `# read` line (keep and the table); a '
          'kept row whose source has no built row; one whose digest is no IR file\'s (the table)',
          seen,
          [no(f'no compile table ({log}): compile the files'),
           no('order.tsv has no `# read` line (no digest of the files order read): run order '
              'again'),
           (1, f'table: kept.tsv\'s {k_off2[0]["file"]}: its source off2.mojo has no built row in '
            f'compile.tsv{more}: run keep again; {sweep} not written', False),
           (1, f'table: kept.tsv\'s {k_off2[0]["file"]}: its digest {"0" * 64} is no IR file\'s '
            f'of its source\'s compile ({o2}): run keep again; {sweep} not written', False)])
    shutil.rmtree(pkg)
    helper.unlink()
    again()
    compiles(env, tools)
    return {}


def compiles(env: dict, tools: list[str]) -> None:
    """The compile step's cases, with a fake mojoc.sh whose IR records the bytes of the
    helper module beside the test as it read them (its `-I` directory's): the control (a record
    of the inputs, the toolchain, the IR files); a helper changed in the test tree during the
    compile, refused; the copy of the test that mojoc.sh compiled changed, refused; a write into
    the compile's `-I` directory, which fails (the read-only copy), the test tree unchanged; no
    toolchain (`$MOJO` unset, with a mojoc.sh whose default names one too) and a `MODULAR_`
    variable, refused; a helper changed after the compile, the test
    not: refused by keep's check, then compiled again by the step, which the check credits;
    a record of an earlier format over IR of other bytes (the legacy step's case): compiled
    again, its record the reproduction's evidence (the two compiles' IR digests)."""
    check, o = env['check'], env['o']
    sha = lambda b: hashlib.sha256(b).hexdigest()
    fake = o / 'deps-fake.sh'
    fake.write_text('#!/bin/sh\ncp "$2" "$1/"\nstem=$(basename "$2" .mojo)\nd=$(dirname "$2")\n'
                    'h=$(cat "$d/helper.mojo")\nprintf "; host\\n" > "$1/$stem.ll"\n'
                    'printf "define ptx_kernel void @k() {\\n}\\n; %s\\n" "$h" '
                    '> "$1/${stem}_k.nvptx.ll"\n'
                    'if [ -n "$DEPS_LIVE" ]; then printf "changed" > "$DEPS_LIVE"; fi\n'
                    'if [ -n "$DEPS_COPY" ]; then printf "changed" > "$d/helper.mojo"; fi\n'
                    'if [ -n "$DEPS_OUT" ]; then rm -f "$1/${stem}.mojo"; '
                    'printf "changed" > "$1/${stem}.mojo"; fi\n'
                    'echo "mojoc.sh: mojo exit 0"\n')
    fake.chmod(0o755)
    # the same with a default toolchain, `MOJO=${MOJO:-<the fake venv>}`, as tools/mojoc.sh has
    default = o / 'deps-default.sh'
    default.write_text(fake.read_text().replace('#!/bin/sh\n', '#!/bin/sh\nMOJO=${MOJO:-'
                                                + os.environ['MOJO'] + '}\n', 1))
    default.chmod(0o755)
    A, B = b'return 1\n', b'return 2\n'
    cores = ','.join(map(str, sorted(os.sched_getaffinity(0))))
    idle = (lambda: (MIN_AVAIL_GB, 0.0))

    def state(tag: str, run: bool = True, mojoc: pathlib.Path = fake, **env_: str) -> tuple:
        s = o / f'deps_{tag}'
        (s / 'src').mkdir(parents=True)
        (s / 'src' / 'h.mojo').write_bytes(b'from helper import helper\n')
        (s / 'src' / 'helper.mojo').write_bytes(A)
        (s / 'state').mkdir()
        (s / 'state' / 'order.tsv').write_text(
            'rank\tpath\tbytes\tarch\n0\th.mojo\t1\tsm_80\n' +
            f'{READ_LINE}h.mojo\t{file_digest(s / "src" / "h.mojo")}\t{s / "src" / "h.mojo"}\n')
        return (s / 'src', s / 'state') + (compile_(s / 'src', s / 'state', mojoc, **env_)
                                          if run else ())

    def compile_(src: pathlib.Path, st: pathlib.Path, mojoc: pathlib.Path = fake,
                 **env_: str) -> tuple:
        saved = {k: os.environ.get(k) for k in env_}
        os.environ.update({k: v for k, v in env_.items() if v is not None})
        for k, v in env_.items():
            if v is None:
                os.environ.pop(k, None)
        try:
            with contextlib.redirect_stdout(io.StringIO()) as buf:
                got = cmd_compile(src, st, str(mojoc), 60, cores, idle)
        finally:
            for k, v in saved.items():
                os.environ.pop(k, None) if v is None else os.environ.update({k: v})
        rows = [(c['path'], c['built'], c['dir']) for c in read_tsv(st / 'compile.tsv')]
        return got, [l.split(' in ')[0] if l.startswith('compiled ') else l
                     for l in buf.getvalue().split('\n') if l.startswith(('0 ', 'compile'))], rows

    def why(src: pathlib.Path, st: pathlib.Path) -> str | None:
        return compiles_changed(st, src, (st / 'order.tsv').read_text())
    out0 = lambda st: st / 'out' / out_key('h.mojo') / '0'
    src, st, got, said, rows = state('control')
    text = (out0(st) / SNAPSHOT).read_text()
    k = out0(st) / 'h_k.nvptx.ll'
    check('compile: the control: a record of the inputs, the toolchain and the IR files, credited',
          (got, rows, text.split('\n')[1], body_of(text), ir_of(text), why(src, st)),
          (0, [('h.mojo', 'yes', '0')], FORMAT,
           [f'test h.mojo {sha(b"from helper import helper" + bytes([10]))}',
            f'import helper.mojo {sha(A)}'] + tools,
           {'h.ll': sha(b'; host\n'), 'h_k.nvptx.ll': sha(k.read_bytes())}, None))
    # the helper changed in the test tree during the compile: refused, no row
    src, st = state('live', run=False)
    got, said, rows = compile_(src, st, DEPS_LIVE=str(src / 'helper.mojo'))
    check('compile: a helper changed in the test tree during the compile: refused, no row',
          (got, rows, said[0], sorted(p.name for p in st.iterdir())),
          (1, [], f'0 h.mojo: inputs changed during the compile (the test tree: recorded `import '
           f'helper.mojo {sha(A)}`; now `import helper.mojo {sha(b"changed")}`); no row written',
           ['compile.tsv', 'compile_runs.tsv', 'order.tsv', 'out', 'writer.lock']))
    # the copy of the test that mojoc.sh compiled (in the output directory) changed: refused
    src, st, got, said, rows = state('out', DEPS_OUT='1')
    check('compile: the copy of the test mojoc.sh compiled is not the bytes hashed: refused, no '
          'row', (got, rows, said[0]),
          (1, [], '0 h.mojo: inputs changed during the compile (the copy mojoc.sh compiled is at '
           f'digest {sha(b"changed")}, the inputs record `test h.mojo '
           f'{sha(b"from helper import helper" + bytes([10]))}`); no row written'))
    # the compile's `-I` directory is the read-only copy: a write there fails, the tree unchanged
    src, st, got, said, rows = state('copy', DEPS_COPY='1')
    k = out0(st) / 'h_k.nvptx.ll'
    check('compile: a write into the compile\'s `-I` directory fails (a read-only copy), the test '
          'tree unchanged, the IR of the bytes hashed',
          (got, rows, (src / 'helper.mojo').read_bytes(),
           b'return 1' in (k.read_bytes() if k.is_file() else b''), why(src, st)),
          (0, [('h.mojo', 'yes', '0')], A, True, None))
    # no toolchain (no MOJO, a mojoc.sh with no default; no MOJO, a mojoc.sh whose default names
    # a toolchain, which the step does not read); a `MODULAR_` variable
    seen = [state('none', MOJO=None)[2:], state('default', mojoc=default, MOJO=None)[2:],
            state('env', MODULAR_HOME='/x')[2:]]
    unset = (1, ['0 h.mojo: compile refused: it names no toolchain (`toolchain -`: $MOJO is unset '
                 'or names no mojo with a site-packages); no row written',
                 'compile: 1 compiles refused (no row written): exit 1',
                 'compiled 0 files (0 of them again at a newer target)'], [])
    check('compile: no toolchain (`toolchain -`), with mojoc.sh\'s default or without one; a '
          'MODULAR_ variable: refused, no row', seen,
          [unset, unset,
           (1, ['0 h.mojo: compile refused: the environment sets MODULAR_HOME (the driver\'s '
                'paths); no row written', 'compile: 1 compiles refused (no row written): exit 1',
                'compiled 0 files (0 of them again at a newer target)'], [])])
    # the helper changed after the compile, the test not: refused, then compiled again
    src, st, got, said, rows = state('m2')
    (src / 'helper.mojo').write_bytes(B)
    before = why(src, st)
    got, said, rows = compile_(src, st)
    check('compile: a helper changed after the compile, the test not: refused, then compiled '
          'again by the step and credited', (before, got, rows, said[0], why(src, st)),
          (f'h.mojo: compiled at other inputs (recorded `import helper.mojo {sha(A)}`; now '
           f'`import helper.mojo {sha(B)}`): compile it again', 0, [('h.mojo', 'yes', '1')],
           f'compile: h.mojo: compiled at other inputs (recorded `import helper.mojo {sha(A)}`; '
           f'now `import helper.mojo {sha(B)}`); compiled again as a file with no rows, its rows '
           'replaced when its new rows are committed', None))
    # a record of an earlier format (the legacy step's) over IR of a helper that was B
    # during that compile, A now: compiled again, the record the reproduction's evidence
    src, st, got, said, rows = state('legacy')
    d = out0(st)
    (d / SNAPSHOT).write_text(f'# compile snapshot {"0" * 64}\n# legacy HEAD\n' +
                              ''.join(l + '\n' for l in body_of((d / SNAPSHOT).read_text())
                                      if not l.startswith('compiler ')))
    (d / 'h_k.nvptx.ll').write_bytes((d / 'h_k.nvptx.ll').read_bytes().replace(b'return 1',
                                                                               b'return 2'))
    old = ir_digests(d)
    before = why(src, st)
    got, said, rows = compile_(src, st)
    new = st / 'out' / out_key('h.mojo') / '1'
    now = ir_digests(new)
    check('compile: a record of an earlier format over IR of other bytes: refused, compiled '
          'again, its new record the reproduction',
          (str(before).split(': ', 1)[-1].split(' (')[0], got, rows,
           [l for l in ((new / SNAPSHOT).read_text() if (new / SNAPSHOT).is_file() else '').split(
               '\n') if l.startswith(('# re', 'repr'))],
           why(src, st)),
          ('its record', 0, [('h.mojo', 'yes', '1')],
           [f'# reproduces {out_key("h.mojo")}/0: 1 of 2 IR files byte-identical',
            f'reproduced h.ll {old["h.ll"]} {now.get("h.ll", "-")}',
            f'reproduced h_k.nvptx.ll {old["h_k.nvptx.ll"]} {now.get("h_k.nvptx.ll", "-")}'],
           None))
