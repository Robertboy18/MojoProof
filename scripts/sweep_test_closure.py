"""The self-test's checks of a check's compiled closure and its snapshot (sweep_closure.py's
`built`, `snapshot_check`, `lean_bins`), on Lake projects built in the temporary directory:
the closure read from the built .olean files, the snapshot's files copied, hashed and
compared with Lake's record, a check refused when a file it reads changes during it, and the
project helpers (`project`, `lake_build`) sweep_test_layout.py uses too. Parts as
safe_sweep_test.py's docstring says."""
import hashlib
import os
import pathlib
import shutil
import subprocess

import sweep_closure
import sweep_proofs as P
import sweep_witness as W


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
    `ldd` gives for it. One loader environment (`lean_bins` in the check's directory): an
    `LD_LIBRARY_PATH` entry relative to the directory a process runs in (`lib`, an empty one, or
    `.` after a `;`, which the loader also splits at) refused, named, as the checker's identity
    (`checker`); the control, an absolute entry: the lines of the run without it."""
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
    tc, was, got = {'prefix': str(real.parent.parent)}, os.environ.get('LD_LIBRARY_PATH'), []
    try:
        for lp in ('lib', '/nonexistent/lib::/nonexistent/b', '/nonexistent/lib;.', str(env['o'])):
            os.environ['LD_LIBRARY_PATH'] = lp
            got.append(env['result'](sweep_closure.lean_bins, dict(tc), cl))
        os.environ['LD_LIBRARY_PATH'] = 'lib'
        got.append(env['result'](sweep_closure.checker, cl, dict(tc)))
    finally:
        if was is None:
            os.environ.pop('LD_LIBRARY_PATH', None)
        else:
            os.environ['LD_LIBRARY_PATH'] = was
    bad = (f'raised Unbuilt: the libraries of {real}: LD_LIBRARY_PATH holds {{!r}}, a path the '
           'loader reads from the directory a process runs in: the libraries a check loads would '
           'depend on it; not checked')
    check('lean_bins: an LD_LIBRARY_PATH entry relative to the directory a process runs in '
          '(lib, an empty one, . after a ;): refused, named, as the checker\'s identity; the '
          'control, an absolute entry: the lines of the run without it', got,
          [bad.format('lib'), bad.format(''), bad.format('.'), lines, bad.format('lib')])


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
