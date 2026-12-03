"""The self-test's checks of a compile's record (sweep_deps.py), on part_identity's off_def state
(its keep and table runs, `env['off_def']`): the toolchain's lines (the launcher, its interpreter
and entry modules among them); a module beside the test or in a package beside it changed while
the test did not, the compiler's package, driver, launcher, interpreter, an entry module or version
moved, a compile with no record, a record of an earlier format (the legacy step's, format 2's), one
at `toolchain -`, a built compile's with no source copy and an IR file not the bytes recorded,
each refused by keep and the table (`compile it again`); no compile table, an order.tsv with no
`# read` line, a kept row whose source has no built row and one whose digest is no IR file's,
refused; the control. Then the compile step with a fake mojoc.sh (`compiles`): an alternate
launcher in the venv's bin directory, a relative `$MOJO`, the venv's launcher changed after a
compile, a launcher script that imports no module of the `mojo` package, a wrapper that leaves no
source copy, a record of format 2 reproduced, inputs changed during the compile (the test tree's,
the copy mojoc.sh compiled), a write into the read-only copy, no toolchain (`$MOJO` unset,
mojoc.sh with or without a default), a `MODULAR_` variable, a helper changed after the compile,
and a record of an earlier format compiled again with its reproduction. Parts as
safe_sweep_test.py's docstring says."""
import os
import py_compile
import shutil
import sys
import zipfile

from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)

TESTS = ('off1.mojo', 'off2.mojo', 'off3.mojo')


LAUNCHER = b'from mojo._entrypoints import exec_mojo\nexec_mojo()\n'
# the running interpreter's version directory (`fake_venv`'s base interpreter is a copy of it) and
# the fake venv's pyvenv.cfg, which, as the real venv's, includes no system site-packages
PYV = f'python{sys.version_info[0]}.{sys.version_info[1]}'
CFG = b'home = base\ninclude-system-site-packages = false\n'


def fake_venv(root: pathlib.Path) -> pathlib.Path:
    """A fake toolchain under `root` for the self-test's compiles: a venv whose `bin/mojo` is a
    launcher script as the real one is (its first line naming `bin/python3`, a link to an
    interpreter outside the venv, `<root>-base/<PYV>`, a copy of the running one; `LAUNCHER`),
    with a `pyvenv.cfg` (`CFG`),
    whose site-packages has the compiler's distribution, a `mojo` package (an `__init__.py`, the
    entry module `_entrypoints.py`, the modules it imports, `_package_root.py` and `run.py`, and
    one it does not, `paths.py`), the driver `modular/bin/mojo`, a shared library and one package
    (`std.mojoc`); returns the launcher's path (the value of MOJO that names it, `toolchain`)."""
    site = root / 'lib' / PYV / 'site-packages'
    for f, b in (('modular/lib/mojo/std.mojoc', b'std 1'), ('modular/bin/mojo', b'driver 1'),
                 ('modular/lib/libM.so', b'lib 1'), ('mojo/__init__.py', b''),
                 ('mojo/_entrypoints.py',
                  b'from ._package_root import root\nfrom .run import env\n'),
                 ('mojo/_package_root.py', b'import os\n'),
                 ('mojo/run.py', b'from . import _package_root\n'), ('mojo/paths.py', b'# p\n'),
                 ('mojo_compiler-1.0.dist-info/METADATA', b'Name: mojo-compiler\n')):
        (site / f).parent.mkdir(parents=True, exist_ok=True)
        (site / f).write_bytes(b)
    base = root.parent / f'{root.name}-base'
    base.mkdir(parents=True, exist_ok=True)
    shutil.copy2(os.path.realpath(sys.executable), base / PYV)
    (root / 'bin').mkdir(parents=True, exist_ok=True)
    (root / 'bin' / 'python3').symlink_to(base / PYV)
    (root / 'pyvenv.cfg').write_bytes(CFG)
    (root / 'bin' / 'mojo').write_bytes(b'#!' + str(root / 'bin' / 'python3').encode() + b'\n' +
                                        LAUNCHER)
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
    venv, nl = site.parents[2], bytes([10])
    sp = f'lib/{PYV}/site-packages'
    interp = pathlib.Path(os.path.realpath(venv.parent / (venv.name + '-base') / PYV))
    ib = interp.read_bytes()
    rd = lambda f: (venv / f).read_bytes()
    check('toolchain: the site-packages MOJO names, its distributions, its packages\' files, the '
          'launcher, its interpreter (resolved, outside the venv) and the entry modules it imports '
          '(read from the files: not paths.py), then the compiler\'s other files, by digest',
          tools, [f'toolchain {site}', 'dist mojo_compiler-1.0.dist-info',
                  f'lib std.mojoc {sha(b"std 1")}',
                  f'launcher bin/mojo {sha(rd("bin/mojo"))}',
                  f'interpreter {interp} {sha(ib)}',
                  f'entry {sp}/mojo/_entrypoints.py {sha(rd(sp + "/mojo/_entrypoints.py"))}',
                  f'entry {sp}/mojo/__init__.py {sha(b"")}',
                  f'entry {sp}/mojo/_package_root.py {sha(b"import os" + nl)}',
                  f'entry {sp}/mojo/run.py {sha(b"from . import _package_root" + nl)}',
                  f'compiler {sp}/modular/bin/mojo {sha(b"driver 1")}',
                  f'compiler {sp}/modular/lib/libM.so {sha(b"lib 1")}',
                  f'compiler {sp}/mojo/paths.py {sha(b"# p" + nl)}',
                  f'compiler pyvenv.cfg {sha(CFG)}'])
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
                   (site / 'modular' / 'bin' / 'mojo', b'driver 2'),
                   (venv / 'bin' / 'mojo', rd('bin/mojo') + b'# 2\n'), (interp, ib + b'2'),
                   (site / 'mojo' / 'run.py', b'# r2\n')):
        old = f.read_bytes()
        f.write_bytes(new)
        seen.append(both())
        f.write_bytes(old)
    dist = site / 'mojo_compiler-1.0.dist-info'
    dist.rename(site / 'mojo_compiler-1.1.dist-info')
    seen.append(both())
    (site / 'mojo_compiler-1.1.dist-info').rename(dist)
    drv = f'compiler {sp}/modular/bin/mojo'
    at = lambda a, b: no(f'off1.mojo: compiled at other inputs (recorded `{a}`; now `{b}`) (and 2 '
                         'more files): compile it again')
    run = f'entry {sp}/mojo/run.py'
    check('deps: the compiler\'s package changed; its driver; the launcher; its interpreter; an '
          'entry module; its version', seen,
          [no(f'off1.mojo: compiled at other inputs (recorded `lib std.mojoc {sha(b"std 1")}`; '
              f'now `lib std.mojoc {sha(b"std 2")}`) (and 2 more files): compile it again'),
           no(f'off1.mojo: compiled at other inputs (recorded `{drv} {sha(b"driver 1")}`; now '
              f'`{drv} {sha(b"driver 2")}`) (and 2 more files): compile it again'),
           at(f'launcher bin/mojo {sha(rd("bin/mojo"))}',
              f'launcher bin/mojo {sha(rd("bin/mojo") + b"# 2" + nl)}'),
           at(f'interpreter {interp} {sha(ib)}', f'interpreter {interp} {sha(ib + b"2")}'),
           at(f'{run} {sha(b"from . import _package_root" + nl)}', f'{run} {sha(b"# r2" + nl)}'),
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
    # a record of format 2, the one before this (no launcher, interpreter, entry or source lines)
    two = ('# compile snapshot ' + '0' * 64 + '\n# format 2: the inputs hashed before and after '
           'the compile, which read a read-only copy of the test tree; the compiler\'s files and '
           'the emitted IR files with their digests\n' + ''.join(
               l + '\n' for l in good.split('\n')[2:] if l and not l.startswith(
                   ('launcher ', 'interpreter ', 'entry ', 'source '))))
    for text in (None, legacy, two, record(inputs(src / 'off2.mojo', toolchain_lines(None)),
                                           ir_digests(k2)),
                 record(inputs(src / 'off2.mojo', tools), ir_digests(k2), source='-')):
        o2.unlink() if text is None else o2.write_text(text)
        seen.append(both())
        o2.write_text(good)
    kern = sorted(k2.glob('*.nvptx.ll'))[0]
    kb = kern.read_bytes()
    kern.write_bytes(kb + b'; x\n')
    seen.append(both())
    kern.write_bytes(kb)
    early = no(f'off2.mojo: its record ({o2}) is of an earlier format, with no launcher or source '
               'copy digests (format 2 or before; the legacy step\'s): unverified: compile it '
               'again')
    check('deps: a compile with no record; a record of an earlier format (the legacy step\'s); one '
          'of format 2 (unverified until reproduced); one at `toolchain -`; a built compile\'s '
          'record with no source copy (`source -`); an IR file not the bytes recorded: each '
          'refused', seen,
          [no(f'off2.mojo: its compile has no record ({o2}): unverified: compile it again'),
           early, early,
           no(f'off2.mojo: its record ({o2}): it names no toolchain (`toolchain -`: $MOJO is '
              'unset or names no mojo with a site-packages): compile it again'),
           no(f'off2.mojo: its record ({o2}) names no source copy (`source -`, its test at '
              f'`{inputs(src / "off2.mojo", tools)[0]}`): unverified: compile it again'),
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
    copied_venv(env)
    site_venvs(env)
    modes(env | {'tools': tools})
    compiles(env, tools)
    return {}


def copied_venv(env: dict) -> None:
    """The launcher's interpreter (`shebang_lines`, `toolchain_refused`): venv B a copy of the
    toolchain MOJO names (venv A, `fake_venv`), its `bin/mojo`'s first line still naming A's
    `bin/python3`: B's lines end with a `shebang` line, which `toolchain_refused` refuses; a record
    of B's lines without it (a compile before the rule) is refused by keep's check (`unverified`,
    the line it lacks named); A's lines have none (the control), and so does B's with its first
    line its own `bin/python3`, accepted; a venv with no `pyvenv.cfg`, refused; a `pyvenv.cfg` in
    a venv's `bin` directory (which the interpreter reads instead of the venv's), a `compiler`
    line."""
    check, o = env['check'], env['o']
    sha = lambda b: hashlib.sha256(b).hexdigest()
    site_a = toolchain()
    a, b = site_a.parents[2], o / 'copied'
    subprocess.run(['cp', '-a', str(a), str(b)], check=True)
    site_b = b / site_a.relative_to(a)
    lines_b = toolchain_lines(site_b)
    src, d = o / 'copied-src', o / 'copied-out'
    src.mkdir()
    d.mkdir()
    (src / 'h.mojo').write_bytes(b'def main():\n    pass\n')
    (d / SNAPSHOT).write_text(record(inputs(src / 'h.mojo', [l for l in lines_b
                                                            if not l.startswith(SHEBANG)]), {}))
    written = f'{a}/bin/python3'
    seen = [lines_b[-1], toolchain_refused(lines_b), unverified(src, {'h.mojo': d}),
            [l for l in toolchain_lines(site_a) if l.startswith(SHEBANG)],
            toolchain_refused(toolchain_lines(site_a))]
    mojo_b = b / 'bin' / 'mojo'
    launcher = mojo_b.read_bytes()
    mojo_b.write_bytes(launcher.replace(written.encode(), f'{b}/bin/python3'.encode(), 1))
    own = toolchain_lines(site_b)
    seen += [[l for l in own if l.startswith(SHEBANG)], toolchain_refused(own)]
    (b / 'pyvenv.cfg').rename(b / 'pyvenv.cfg.off')
    seen.append(toolchain_refused(toolchain_lines(site_b)))
    (b / 'pyvenv.cfg.off').rename(b / 'pyvenv.cfg')
    (b / 'bin' / 'pyvenv.cfg').write_bytes(b'home = other\n')
    seen.append([l for l in toolchain_lines(site_b) if 'pyvenv.cfg' in l])
    check('deps: a venv copied from MOJO\'s, its launcher naming the other venv\'s interpreter: '
          'a shebang line, refused, and a record without it refused by keep\'s check; the '
          'control, and the copy with its own interpreter: none, accepted; no pyvenv.cfg: '
          'refused; a pyvenv.cfg in bin: a compiler line', seen,
          [f'{SHEBANG}{written}',
           f'its launcher\'s first line names the interpreter {written}, not a file of its '
           f'venv\'s bin directory ({b}/bin): that interpreter imports the site-packages of the '
           'venv it is named in, not the modules recorded',
           {'h.mojo': f'compiled at other inputs (now `{SHEBANG}{written}`)'}, [], None, [], None,
           f'its venv has no pyvenv.cfg ({b}/pyvenv.cfg): its launcher\'s interpreter would import '
           'its base\'s site-packages, not the modules recorded',
           [f'compiler bin/pyvenv.cfg {sha(b"home = other" + bytes([10]))}',
            f'compiler pyvenv.cfg {sha(CFG)}']])
    shutil.rmtree(b)


def site_venvs(env: dict) -> None:
    """Where the launcher's interpreter imports from (`toolchain`, `site_lines`, `compile_env`):
    venv C a copy of the toolchain MOJO names with its launcher's first line its own `bin/python3`
    and the real venv's layout (`lib64` a link to `lib`, `mojo` a namespace package, no
    `__init__.py`): its one site-packages, no `site` line, accepted (the control); C with the
    tree of an earlier Python version beside its own (`lib/python3.<minor - 1>`, sorted first):
    MOJO's site-packages is the one the interpreter imports from, its own version's, no `site`
    line, while the lines of the earlier tree have one, refused; `PYTHONPATH` naming a directory
    with a regular `mojo` package: the same lines as the control, and the compile's environment
    has no `PYTHONPATH` and only the two variables it sets; a `.pth` file in C's site-packages
    naming that directory (whose regular package the interpreter imports over the namespace
    package): a `site` line, refused."""
    check, o = env['check'], env['o']
    site_a = toolchain()
    a, c = site_a.parents[2], o / 'sites'
    subprocess.run(['cp', '-a', str(a), str(c)], check=True)
    site_c = c / site_a.relative_to(a)
    mojo_c = c / 'bin' / 'mojo'
    mojo_c.write_bytes(mojo_c.read_bytes().replace(f'{a}/bin/python3'.encode(),
                                                   f'{c}/bin/python3'.encode(), 1))
    (site_c / 'mojo' / '__init__.py').unlink()
    (c / 'lib64').symlink_to('lib')
    evil = o / 'sites-evil'
    (evil / 'mojo').mkdir(parents=True)
    (evil / 'mojo' / '__init__.py').write_bytes(b'')
    (evil / 'mojo' / '_entrypoints.py').write_bytes(b'# not the recorded module\n')
    old = os.environ['MOJO']
    seen = []

    def at() -> list:
        os.environ['MOJO'] = str(mojo_c)
        try:
            got = toolchain()
        finally:
            os.environ['MOJO'] = old
        lines = toolchain_lines(got)
        return [got, [l for l in lines if l.startswith(SITE)], toolchain_refused(lines)]
    control = at()
    seen.append(control)
    earlier = c / 'lib' / f'python{sys.version_info[0]}.{sys.version_info[1] - 1}' / 'site-packages'
    shutil.copytree(site_c, earlier, symlinks=True)
    lines_e = toolchain_lines(earlier)
    seen += [at(), [l for l in lines_e if l.startswith(SITE)], toolchain_refused(lines_e)]
    shutil.rmtree(earlier.parent)
    os.environ['PYTHONPATH'] = str(evil)
    try:
        lines_p = toolchain_lines(site_c)
        cenv = compile_env()
    finally:
        del os.environ['PYTHONPATH']
    seen += [lines_p == toolchain_lines(site_c),
             sorted((k, v) for k, v in cenv.items() if k.startswith('PYTHON'))]
    (site_c / 'x.pth').write_text(f'{evil}\n')
    seen.append(at())
    ev = f'mojo._entrypoints {evil}/mojo/_entrypoints.py'
    check('deps: the launcher\'s interpreter\'s imports: the real layout, accepted; a venv with an '
          'earlier version\'s tree: its own version\'s site-packages, and the earlier one\'s lines '
          'refused; PYTHONPATH: no effect, cleared for the compile; a .pth naming a regular mojo '
          'package: a site line, refused', seen,
          [[site_c, [], None], [site_c, [], None],
           [f'{SITE}mojo._entrypoints {site_c}/mojo/_entrypoints.py'],
           f'its launcher\'s interpreter imports mojo._entrypoints from {site_c}/mojo/'
           f'_entrypoints.py, not from {earlier}, whose file the record hashes (its effective '
           'import path is not the recorded site-packages)', True,
           [('PYTHONDONTWRITEBYTECODE', '1'), ('PYTHONPYCACHEPREFIX', os.devnull)],
           [site_c, [f'{SITE}{ev}'],
            f'its launcher\'s interpreter imports mojo._entrypoints from {evil}/mojo/'
            f'_entrypoints.py, not from {site_c}, whose file the record hashes (its effective '
            'import path is not the recorded site-packages)']])
    shutil.rmtree(c)
    shutil.rmtree(evil)


def modes(env: dict) -> None:
    """The interpreter's mode and loader (`shebang_lines`, `site_lines`, `MODE`, `QUERY`): venv M
    a copy of the toolchain MOJO names, its launcher's first line its own `bin/python3`, `mojo` a
    namespace package as in the real venv (the control: no `shebang`, `mode`, `site` or `loader` line, accepted, and MOJO's lines as the part
    took them first, the record as before); that line with `-E`, `-I` or `-P` (a whole-line
    `shebang` line, refused); a `.pth` import line setting `sys.pycache_prefix` and a
    `sitecustomize` module (a `mode` line, refused); a `.pth` import line installing a finder that
    loads the recorded entry module by `SourcelessFileLoader` (a `loader` line, refused), and
    `.pth` lines naming a zip archive and a directory with a sourceless `.pyc` of a regular `mojo`
    package (a `site` line each, refused); a script reached through a linked directory and
    through a linked file: the `sys.path[0]` the interpreter gives it is the one the question
    sets; and a `.pth` finder loading the entry module by a class of its own named
    `SourceFileLoader` (a subclass of the source loader: the question compares the class by
    identity, a `loader` line, refused), then the `.pth` removed (the control: accepted)."""
    check, o, tools = env['check'], env['o'], env['tools']
    site_a = toolchain()
    a, m = site_a.parents[2], o / 'modes'
    subprocess.run(['cp', '-a', str(a), str(m)], check=True)
    site_m = m / site_a.relative_to(a)
    mojo_m = m / 'bin' / 'mojo'
    py = f'{m}/bin/python3'
    first, body = mojo_m.read_bytes().split(bytes([10]), 1)
    mojo_m.write_bytes(first.replace(f'{a}/bin/python3'.encode(), py.encode()) + bytes([10]) + body)
    (site_m / 'mojo' / '__init__.py').unlink()
    ep = site_m / 'mojo' / '_entrypoints.py'
    said = lambda lines: [[l for l in lines if l.startswith((SHEBANG, MODE_LINE, SITE, LOADER))],
                          toolchain_refused(lines)]
    seen = [said(toolchain_lines(site_m)), toolchain_lines(site_a) == tools]
    launcher = mojo_m.read_bytes()
    for opt in ('-E', '-I', '-P'):
        mojo_m.write_bytes(launcher.replace(py.encode(), f'{py} {opt}'.encode(), 1))
        seen.append(said(toolchain_lines(site_m)))
    mojo_m.write_bytes(launcher)
    pth = site_m / 'm.pth'
    pth.write_text(f'import sys; sys.pycache_prefix = {str(o / "modes-cache")!r}' + chr(10))
    seen.append(said(toolchain_lines(site_m)))
    pth.unlink()
    (site_m / 'sitecustomize.py').write_text('# run at the start' + chr(10))
    seen.append(said(toolchain_lines(site_m)))
    (site_m / 'sitecustomize.py').unlink()
    # (`site` runs the line with `exec` in a function: the finder names its modules by
    # `__import__`, not by the line's own names)
    pth.write_text("import sys; sys.meta_path.insert(0, type('F', (), {'find_spec': staticmethod("
                   "lambda n, p=None, t=None: __import__('importlib.util').util."
                   f"spec_from_file_location(n, {str(ep)!r}, loader=__import__('importlib."
                   f"machinery').machinery.SourcelessFileLoader(n, {str(ep)!r})) if n == "
                   "'mojo._entrypoints' else None)}))" + chr(10))
    seen.append(said(toolchain_lines(site_m)))
    zp, pyc = o / 'modes.zip', o / 'modes-pyc'
    with zipfile.ZipFile(zp, 'w') as z:
        z.writestr('mojo/__init__.py', '')
        z.writestr('mojo/_entrypoints.py', '# not the recorded module' + chr(10))
    pth.write_text(f'{zp}' + chr(10))
    seen.append(said(toolchain_lines(site_m)))
    (pyc / 'mojo').mkdir(parents=True)
    (pyc / 'mojo' / '__init__.py').write_bytes(b'')
    py_compile.compile(str(ep), cfile=str(pyc / 'mojo' / '_entrypoints.pyc'), doraise=True)
    pth.write_text(f'{pyc}' + chr(10))
    seen.append(said(toolchain_lines(site_m)))
    pth.unlink()
    real, linked = o / 'modes-real', o / 'modes-link'
    real.mkdir()
    (real / 's.py').write_text(f'#!{py}' + chr(10) + 'import json, sys; print(json.dumps(sys.path[0]))'
                               + chr(10))
    linked.symlink_to(real)
    (o / 'modes-s.py').symlink_to(real / 's.py')
    for f in (linked / 's.py', o / 'modes-s.py'):
        run = subprocess.run([py, str(f)], capture_output=True, text=True, env=compile_env(),
                             timeout=30)
        seen.append([json.loads(run.stdout), site_answer(f, [])[0][0]])
    rp = os.path.realpath(real)
    refused = lambda opt: (f'its launcher\'s first line passes its interpreter an argument (`#!{py} '
                           f'{opt}`): an option changes where the interpreter imports from or '
                           'whether it reads a bytecode cache, so the modules it runs need not be '
                           'the files recorded')
    moded = lambda said: (f'its launcher\'s interpreter runs in another mode than the compile\'s own '
                          f'({said}): the files it imports, or whether it reads a bytecode cache, '
                          'are not the ones the record establishes')
    other = lambda f: (f'its launcher\'s interpreter imports mojo._entrypoints from {f}, not from '
                       f'{site_m}, whose file the record hashes (its effective import path is not '
                       'the recorded site-packages)')
    pfx = json.dumps(str(o / 'modes-cache'))
    check('deps: the interpreter\'s mode: the control, accepted, its record as before; -E, -I, -P '
          'on the launcher\'s first line: refused; a .pth setting the bytecode cache prefix, a '
          'sitecustomize: refused; a finder loading the entry module sourceless: refused; a zip and '
          'a sourceless package: refused; a script through a linked directory and a linked file: '
          'the sys.path[0] the question sets', seen,
          [[[], None], True] +
          [[[f'{SHEBANG}{py} {opt}'], refused(opt)] for opt in ('-E', '-I', '-P')] +
          [[[f'{MODE_LINE}pycache_prefix={pfx}'], moded(f'pycache_prefix={pfx}')],
           [[f'{MODE_LINE}customize=["sitecustomize"]'], moded('customize=["sitecustomize"]')],
           [[f'{LOADER}mojo._entrypoints _frozen_importlib_external.SourcelessFileLoader {ep}'],
            f'its launcher\'s interpreter loads mojo._entrypoints from {ep} by '
            '_frozen_importlib_external.SourcelessFileLoader, not by '
            'importlib.machinery.SourceFileLoader itself (what that loader runs is not the '
            'file\'s source)'],
           [[f'{SITE}mojo._entrypoints {zp}/mojo/_entrypoints.py'],
            other(f'{zp}/mojo/_entrypoints.py')],
           [[f'{SITE}mojo._entrypoints {pyc}/mojo/_entrypoints.pyc'],
            other(f'{pyc}/mojo/_entrypoints.pyc')],
           [rp, rp], [rp, rp]])
    # (a class `type` makes in the finder is the `site` module's: the line runs in its globals)
    pth.write_text("import sys; sys.meta_path.insert(0, type('F', (), {'find_spec': staticmethod("
                   "lambda n, p=None, t=None: __import__('importlib.util').util."
                   f"spec_from_file_location(n, {str(ep)!r}, loader=type('SourceFileLoader', "
                   "(__import__('importlib.machinery').machinery.SourceFileLoader,), {})(n, "
                   f"{str(ep)!r})) if n == 'mojo._entrypoints' else None" + ")}))" + chr(10))
    seen = [said(toolchain_lines(site_m))]
    pth.unlink()
    seen.append(said(toolchain_lines(site_m)))
    check('deps: a finder loading the entry module by its own class named SourceFileLoader (a '
          'subclass of the source loader): refused, the class compared by identity; the .pth '
          'removed: accepted (the control)', seen,
          [[[f'{LOADER}mojo._entrypoints site.SourceFileLoader {ep}'],
            f'its launcher\'s interpreter loads mojo._entrypoints from {ep} by '
            'site.SourceFileLoader, not by importlib.machinery.SourceFileLoader itself (what that '
            'loader runs is not the file\'s source)'], [[], None]])
    shutil.rmtree(m)
    for f in (zp, linked, o / 'modes-s.py'):
        f.unlink()
    shutil.rmtree(pyc)
    shutil.rmtree(real)


def compiles(env: dict, tools: list[str]) -> None:
    """The compile step's cases, with a fake mojoc.sh whose IR records the bytes of the
    helper module beside the test as it read them (its `-I` directory's): the control (a record
    of the inputs, the toolchain, the source copy, the IR files); an alternate launcher in the
    venv's bin directory and a relative `$MOJO`, refused; the venv's launcher changed after a
    compile, refused by keep's check; a launcher script that imports no module of the `mojo`
    package, refused; a wrapper that builds and leaves no source copy, refused; a source root
    without the test, refused, an earlier row kept; a record of format 2, compiled again, every IR
    file byte-identical; a helper changed in the test tree during the compile, refused; the copy
    of the test that mojoc.sh compiled changed, refused; a write into the compile's `-I`
    directory, which fails (the read-only copy), the test tree unchanged; no
    toolchain (`$MOJO` unset, with a mojoc.sh whose default names one too) and a `MODULAR_`
    variable, refused; a helper changed after the compile, the test not: refused by keep's check,
    then compiled again by the step, which the check credits; a record of an earlier format over IR
    of other bytes (the legacy step's case): compiled again, its record the reproduction's evidence
    (the two compiles' IR digests)."""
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
                    'if [ -n "$DEPS_NOCOPY" ]; then rm -f "$1/${stem}.mojo"; fi\n'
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
    check('compile: the control: a record of the inputs, the toolchain (the launcher, its '
          'interpreter and entry modules among its lines), the source copy and the IR files, '
          'credited',
          (got, rows, text.split('\n')[1], body_of(text), source_of(text), ir_of(text),
           why(src, st)),
          (0, [('h.mojo', 'yes', '0')], FORMAT,
           [f'test h.mojo {sha(b"from helper import helper" + bytes([10]))}',
            f'import helper.mojo {sha(A)}'] + tools,
           sha(b"from helper import helper" + bytes([10])),
           {'h.ll': sha(b'; host\n'), 'h_k.nvptx.ll': sha(k.read_bytes())}, None))
    refused = lambda why: (1, [f'0 h.mojo: {why}; no row written',
                               'compile: 1 compiles refused (no row written): exit 1',
                               'compiled 0 files (0 of them again at a newer target)'], [])
    mojo = pathlib.Path(os.environ['MOJO'])
    launcher = mojo.read_bytes()
    real = os.path.realpath
    # the reviewer's alternate launcher in the venv's bin directory, and a relative $MOJO: each
    # refused; the venv's launcher changed between two compiles: the record changes (keep's check
    # refuses the first compile); a launcher script that imports no module of the mojo package
    alt = mojo.parent / 'mojo2'
    alt.write_bytes(launcher)
    alt.chmod(0o755)
    seen = [state('alt', MOJO=str(alt))[2:], state('rel', MOJO='toolchain/bin/mojo')[2:]]
    src, st, got, said, rows = state('launch')
    mojo.write_bytes(launcher + b'# 2\n')
    seen.append((got, rows, why(src, st)))
    mojo.write_bytes(b'#!/bin/sh\nexec "$0.real" "$@"\n')
    seen.append(state('sh')[2:])
    mojo.write_bytes(launcher)
    alt.unlink()
    check('compile: an alternate launcher in the venv\'s bin directory, a relative $MOJO: refused; '
          'the venv\'s launcher changed after a compile: its record refused by keep\'s check; a '
          'launcher script that imports no module of the mojo package: refused', seen,
          [refused(f'compile refused: $MOJO ({alt}, resolved {real(alt)}) is not its venv\'s '
                   f'bin/mojo ({mojo}, resolved {real(mojo)}): another launcher, whose program is '
                   'not read'),
           refused('compile refused: $MOJO (toolchain/bin/mojo) is a relative path (mojoc.sh runs '
                   'it from the output directory, so it names another file there)'),
           (0, [('h.mojo', 'yes', '0')],
            f'h.mojo: compiled at other inputs (recorded `launcher bin/mojo {sha(launcher)}`; now '
            f'`launcher bin/mojo {sha(launcher + b"# 2" + bytes([10]))}`): compile it again'),
           refused('compile refused: its launcher is a script that imports no module of the mojo '
                   'package (what it runs is not read)')])
    # a wrapper that builds and leaves no copy of the test in its output directory: refused
    check('compile: a wrapper that builds and leaves no source copy: refused, no row',
          state('nocopy', DEPS_NOCOPY='1')[2:],
          refused('no source copy (mojoc.sh left no copy of the test in its output directory, its '
                  '`cp "$SRC" "$OUT/"`: the bytes it compiled are not known)'))
    # a source root without the file order.tsv lists: refused, no row, in a new state and in one
    # whose earlier built row stays
    gone = []
    for tag, run in (('gone', False), ('gone2', True)):
        src, st = state(tag, run=run)[:2]
        (src / 'h.mojo').unlink()
        got, said, rows = compile_(src, st)
        gone.append(((got, [l for l in said if l.startswith('0 ')], rows), src / 'h.mojo'))
    check('compile: a source root without the file order.tsv lists: refused, no row; an earlier '
          'built row kept', [g for g, _ in gone],
          [(1, [f'0 h.mojo: compile refused: {f} is not a file of the source root (a source root '
             'without the file order.tsv lists); no row written'], r)
           for (_, f), r in zip(gone, ([], [('h.mojo', 'yes', '0')]))])
    # a record of format 2 (no launcher, interpreter, entry or source lines) over the same IR:
    # unverified until reproduced, then credited, every IR file byte-identical
    src, st, got, said, rows = state('two')
    d = out0(st)
    t2 = (d / SNAPSHOT).read_text().split('\n')
    (d / SNAPSHOT).write_text(
        t2[0] + '\n# format 2: the inputs hashed before and after the compile, which read a '
        'read-only copy of the test tree; the compiler\'s files and the emitted IR files with '
        'their digests\n' + ''.join(l + '\n' for l in t2[2:] if l and not l.startswith(
            ('launcher ', 'interpreter ', 'entry ', 'source '))))
    before = why(src, st)
    got, said, rows = compile_(src, st)
    new = st / 'out' / out_key('h.mojo') / '1'
    check('compile: a record of format 2: unverified, compiled again, its new record the '
          'reproduction (every IR file byte-identical), credited',
          (before, got, rows, [l for l in (new / SNAPSHOT).read_text().split('\n')
                               if l.startswith('# re')] if (new / SNAPSHOT).is_file() else [],
           why(src, st)),
          (f'h.mojo: its record ({d / SNAPSHOT}) is of an earlier format, with no launcher or '
           'source copy digests (format 2 or before; the legacy step\'s): unverified: compile it '
           'again', 0, [('h.mojo', 'yes', '1')],
           [f'# reproduces {out_key("h.mojo")}/0: 2 of 2 IR files byte-identical'], None))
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
