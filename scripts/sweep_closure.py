"""The witness step's check of a theorem file and what it reads (sweep_witness.py runs it): the
digest of the sources of the modules the theorem imports, the repository's and the listed
packages' as Lake finds them (`imports`, `lake_path`, `source`), each header read by Lean's own
header parser (`Headers`, SweepImports.lean's `--headers`; `header` its cross-check), and the
pins (`closure`), the compiled import closure of its check, read with Lean from each module's
`.olean` on the search path `lake env` gives (`built`, `lean_dirs`, `lean_imports`,
SweepImports.lean), each module's source and built files one package's (`owner`), the files
Lean's loader may read for each module (`LOADER_FILES`) and their digest (`oleans`), the check
whether its modules are the build of their sources (`unbuilt`), and
the check itself (`check`) against a read-only snapshot of those files (`snapshot_check`: each
copied by reflink into a new directory, made read-only, hashed there, the repository's and the
packages' compared with Lake's record of their build (`recorded`), `lean` run with `LEAN_PATH`
set to it, every file of it hashed again after the check (`again`), the directory removed
after the check; the `lean` binary and the shared libraries it loads hashed before the check
and after it, `lean_bins`; their digest, the checker's identity, `tools_digest`, `checker`)."""
import fcntl
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import time


def rss_time(log: str) -> tuple[str, str]:
    """The peak RSS (kB) and the elapsed seconds that `/usr/bin/time -v` wrote to `log`."""
    r = re.search(r'Maximum resident set size \(kbytes\): (\d+)', log)
    t = re.search(r'Elapsed \(wall clock\) time \(h:mm:ss or m:ss\): ([\d:.]+)', log)
    secs = '-'
    if t:
        v = 0.0
        for x in t.group(1).split(':'):
            v = v * 60 + float(x)
        secs = f'{v:.2f}'
    return (r.group(1) if r else '-'), secs


PEAK = 'witness scope memory.peak: '
# the check's command inside the wrapper: the check, then the memory peak of the control group
# it ran in (cgroup v2's `memory.peak`, bytes: on the box mbuild.sh's scope, whose cap the check
# runs under; `/usr/bin/time -v`'s figure is one process's resident set, file pages another group
# was charged for included), then the check's exit
PEAK_SH = ('"$@"; s=$?; c=$(sed -n "s/^0:://p" /proc/self/cgroup); '
           f'echo "{PEAK}$(cat "/sys/fs/cgroup$c/memory.peak" 2>/dev/null || echo -)"; exit $s')


def peak_of(log: str) -> str:
    """The memory peak in kB of the scope a wrapped check ran in (`PEAK_SH`'s line), or `-`."""
    m = re.findall(r'^' + re.escape(PEAK) + r'(\d+)$', log, re.M)
    return str(int(m[-1]) // 1024) if m else '-'


def check(file: pathlib.Path, limit: float, wrap: str | None, tag: str,
          cwd: pathlib.Path, lean_path: str | None = None, run: dict | None = None) -> dict:
    """Check theorem file `file` under `timeout limit`: with `lean_path`, the toolchain's `lean`
    (`run['prefix']`, `lean_dirs`) run directly with `LEAN_PATH` set to it (a snapshot's
    directories, `snapshot_check`; no `lake env`, which may build), else by `lake env lean`;
    through the `wrap` command (its `{n}` replaced by `tag`, the theorem's digest and a nonce: a
    new log path for each check, which the wrapper writes; a path that is there already, or its
    `.exit` or `.wait`, is refused unrun), the check followed by its scope's memory peak
    (`PEAK_SH`), else directly: the check's exit code (the wrapper's `.exit`), the wrapper's own
    exit, the output, the seconds and the peak RSS of `/usr/bin/time -v` (the wrapper's own
    seconds when `time` wrote none), the scope's memory peak in kB (`peak_of`), and the log;
    `refused` the reason a check was not run."""
    cmd = ['timeout', str(int(limit)), 'lake', 'env', 'lean', str(file)] if lean_path is None \
        else ['env', f'LEAN_PATH={lean_path}', 'timeout', str(int(limit)),
              str(pathlib.Path((run or {}).get('prefix', '')) / 'bin' / 'lean'), str(file)]
    t0 = time.monotonic()
    if wrap:
        w = wrap.replace('{n}', tag).split()
        log = pathlib.Path(w[-1])
        there = [f for f in (log, pathlib.Path(f'{log}.exit'), pathlib.Path(f'{log}.wait'))
                 if f.exists()]
        if there:
            return {'refused': f'the witness: the check\'s log {there[0]} is there before the '
                               'check: not run, not credited'}
        p = subprocess.run(w + ['sh', '-c', PEAK_SH, 'check'] + cmd, cwd=cwd,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        text = log.read_text(errors='replace') if log.is_file() else ''
        ex = pathlib.Path(f'{log}.exit')
        e = ex.read_text().strip() if ex.is_file() else ''
        rss, secs = rss_time(text)
        return {'code': int(e) if re.fullmatch(r'-?\d+', e) else None, 'wrapper': p.returncode,
                'text': text, 'secs': secs if secs != '-' else f'{time.monotonic() - t0:.2f}',
                'rss': rss, 'peak': peak_of(text), 'log': str(log)}
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return {'code': p.returncode, 'wrapper': 0, 'text': p.stdout + p.stderr,
            'secs': f'{time.monotonic() - t0:.2f}', 'rss': '-', 'peak': '-', 'log': '-'}


# `import A.B` at a line's start, or inside a string literal after its `"` or a `\n` (the text
# of a file a script writes, as SafeSweep.lean's theorem header)
IMPORT = re.compile(r'(?:^|"|\\n)import\s+([\w.]+)', re.M)
# the Lean release (and so the toolchain's modules, whose sources `closure` does not hash) and
# the dependencies' commits
PINS = ('lean-toolchain', 'lake-manifest.json')
LAKEFILES = ('lakefile.lean', 'lakefile.toml')
# Lake's answer of `lake_path`, by the resolved root and the contents of the files it is read from
LAKE_PATHS: dict[tuple[pathlib.Path, str], tuple] = {}


def lake_path(root: pathlib.Path) -> tuple[list[pathlib.Path], pathlib.Path,
                                           list[pathlib.Path], pathlib.Path,
                                           list[pathlib.Path]] | None:
    """Where Lake finds the source and the built files of a module at `root`, each directory
    resolved, or None at a root with none of `LAKEFILES` (no Lake workspace, so no package:
    `source` then takes a module's file under `root`): its source
    path (`lake env printenv LEAN_SYSROOT LEAN_SRC_PATH LEAN_PATH` at `root`, `LEAN_SRC_PATH` and
    `LEAN_PATH` taken out of the environment first, so the paths are the workspace's own: each
    `lean_lib`'s package directory and source directory as the package's lakefile gives them,
    `Lake.Workspace.leanSrcPath`, then Lake's own sources), then the toolchain's `src/lean`
    (which Lean adds, `Lean.initSrcSearchPath`); the toolchain's directory (`LEAN_SYSROOT`); the
    directory of each package lake-manifest.json lists (`packagesDir/<name>[/<subDir>]` of a
    `git` package, its `dir` of a `path` one; none with no manifest), and the manifest's
    `packagesDir` (`PACKAGES` by default); and the search path `lake env lean` checks with, in
    its order (`LEAN_PATH`, set by `Lake.Workspace.augmentedEnvVars`,
    Lake/Config/Workspace.lean:422, to `augmentedLeanPath`, :391: the build directory of each
    package of the workspace, `Workspace.leanPath`, :356, each package's `leanLibDir`, then the
    toolchain's `lib/lean`, `Lake.Env.leanPath`, Lake/Config/Env.lean:254, with no `LEAN_PATH`
    of the caller's after it). Asked once for each
    content of the files Lake reads it from (lean-toolchain, the manifest, and `LAKEFILES` of the
    repository and of each listed package: a lakefile that computes a source directory from the
    environment is read as the process's environment gives it). `Unbuilt` when the manifest
    cannot be read or `lake env` fails."""
    r = root.resolve()
    if not any((r / n).is_file() for n in LAKEFILES):
        return None
    m = r / 'lake-manifest.json'
    try:
        man = json.loads(m.read_text()) if m.is_file() else {'packages': []}
        pk = r / man.get('packagesDir', PACKAGES)
        listed = [(r / e['dir'] if e['type'] == 'path' else
                   pk / e['name'].strip('«»') / (e.get('subDir') or '.')).resolve()
                  for e in man['packages']]
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        raise Unbuilt(f'lake-manifest.json at {root} cannot be read ({e})') from None
    key = hashlib.sha256(''.join(
        f'{f}\t{hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else "-"}\n'
        for f in [r / p for p in PINS] + [d / n for d in [r] + listed for n in LAKEFILES]
    ).encode()).hexdigest()
    if (r, key) not in LAKE_PATHS:
        env = {k: v for k, v in os.environ.items() if k not in ('LEAN_SRC_PATH', 'LEAN_PATH')}
        p = subprocess.run(['timeout', '300', 'lake', 'env', 'printenv', 'LEAN_SYSROOT',
                            'LEAN_SRC_PATH', 'LEAN_PATH'], cwd=r, env=env, capture_output=True,
                           text=True)
        out = p.stdout.splitlines()
        if p.returncode != 0 or len(out) != 3 or not out[0]:
            raise Unbuilt(f'Lake\'s source path at {root}: `lake env` exited {p.returncode}: '
                          f'{" ".join((p.stderr + p.stdout).split())[:300]}')
        sysroot = pathlib.Path(out[0]).resolve()
        path = [pathlib.Path(d).resolve() for d in out[1].split(':') if d]
        path = list(dict.fromkeys(path + [sysroot / 'src' / 'lean']))
        lean = list(dict.fromkeys(pathlib.Path(d).resolve() for d in out[2].split(':') if d))
        LAKE_PATHS[(r, key)] = (path, sysroot, listed, pk.resolve(), lean)
    return LAKE_PATHS[(r, key)]


def holder(root: pathlib.Path, top: str, lp: tuple) -> tuple[pathlib.Path, bool] | None:
    """The source directory of the modules of first component `top` at `root` and whether it is
    the repository's (else a listed package's), or None for the toolchain's: the one directory of
    Lake's source path (`lake_path`'s `lp`) that has a directory or `.lean` file of `top` (as Lean
    searches its path, `SearchPath.findWithExt`). A name the toolchain's directories alone hold is
    the toolchain's. `Unbuilt` for a name no directory of the path holds (one of a package
    lake-manifest.json does not list among them: Lake gives no source directory of it), one more
    than one holds, or one whose directory is neither the repository's (under `root`, outside the
    manifest's `packagesDir`) nor under a listed package's."""
    path, sysroot, listed, pk, _ = lp
    r = root.resolve()
    at = [d for d in path if (d / top).is_dir() or (d / f'{top}.lean').is_file()]
    if at and all(d.is_relative_to(sysroot) for d in at):
        return None
    if len(at) != 1:
        raise Unbuilt(f'the module {top}: ' + (
            f'{len(at)} source directories hold {top} ({", ".join(place(r, d) for d in at)})'
            if at else f'no source directory Lake gives (the repository\'s, or a package\'s '
            f'that lake-manifest.json lists) holds {top}'))
    pkg = any(at[0].is_relative_to(d) for d in listed)
    if not pkg and (not at[0].is_relative_to(r) or at[0].is_relative_to(pk)):
        raise Unbuilt(f'the module {top}: its source directory {place(r, at[0])} is in no '
                      'package lake-manifest.json lists')
    return at[0], not pkg


# the layout `owner` reads a build directory's package from: Lake puts a package's built modules
# under its `leanLibDir`, its `buildDir` then `lib/lean` (Lake/Config/Package.lean:364), and its
# `buildDir` is the package's directory joined with the configured one (:228, `.lake/build` by
# default); one configured outside the package's directory (`../shared-build/P`, a shared build
# tree) is not mapped to its package: its modules are refused, never credited
LAYOUT = ('the reader takes a package\'s build directory to be under the package\'s own '
          'directory, as Lake\'s default `buildDir` (.lake/build) is; one configured outside it '
          'is not mapped to its package')


def owner(root: pathlib.Path, d: pathlib.Path, lp: tuple) -> pathlib.Path | None:
    """The package whose directory holds the directory `d` (resolved) at the workspace `root`
    (`lake_path`'s `lp`): the deepest directory of a package lake-manifest.json lists that `d` is
    under, else the repository's (`root`, resolved) when `d` is under it outside the manifest's
    `packagesDir`; None for one under neither (no package Lake's manifest gives holds it). A build
    directory is taken to be its package's by this rule alone (`LAYOUT`): a package whose
    configured `buildDir` is outside its own directory has its build directory read as another
    package's or none, and `built` and `lean_dirs` refuse its modules, naming the rule."""
    _, _, listed, pk, _ = lp
    r = root.resolve()
    under = [x for x in listed if d.is_relative_to(x)]
    if under:
        return max(under, key=lambda x: len(x.parts))
    return r if d.is_relative_to(r) and not d.is_relative_to(pk) else None


def source(root: pathlib.Path, m: str, lp: tuple | None,
           held: dict | None = None) -> tuple[pathlib.Path, bool] | None:
    """The source file Lake builds module `m` from at `root` and whether it is the repository's
    (else a listed package's), or None for a toolchain's module: its file under the directory of
    its first component (`holder`; `held` keeps each first component's answer within one walk).
    `Unbuilt` when `holder` refuses, the module's name in it, or the file is not there. At a root
    that is no Lake workspace (`lp` None) the file `A/B.lean` of `A.B` under `root` when it is
    there, the repository's, else None."""
    if lp is None:
        f = root.resolve() / (m.replace('.', '/') + '.lean')
        return (f, True) if f.is_file() else None
    top, held = m.split('.')[0], {} if held is None else held
    if top not in held:
        try:
            held[top] = holder(root, top, lp)
        except Unbuilt as e:
            held[top] = e
    h = held[top]
    if isinstance(h, Unbuilt):
        raise Unbuilt(str(h).replace(f'the module {top}:', f'the module {m}:', 1))
    if h is None:
        return None
    f = h[0] / (m.replace('.', '/') + '.lean')
    if not f.is_file():
        raise Unbuilt(f'the module {m}: its source {place(root.resolve(), f)} is not there')
    return f, h[1]


def imports(root: pathlib.Path, first: pathlib.Path) -> set[str]:
    """The source files of the modules `first` imports, transitively, in the repository and in
    the packages lake-manifest.json lists, as paths under `root` (resolved; a package directory
    outside it whole): each module's file as Lake builds it (`source`; Lake's source path read
    first, `lake_path`, and each first component's directory once, `holder`), its imports those
    of its header as Lean's own header parser reads it (`Headers`: one process for the whole
    closure, the file refused when the parser refuses it or `header`'s reading differs), and
    for `first` and the repository's files also each `IMPORT` line (a theorem header a script
    writes) that names a module of such a file (one that names none is skipped). The toolchain's
    modules are not followed: their sources are the toolchain's that lean-toolchain names, which
    `PINS` holds. `Unbuilt` for a header's module `source` refuses, or a header `Headers`
    refuses. At a root that is no Lake workspace (no lakefile), the files `A/B.lean` under `root`
    alone, a module of none skipped, the headers read by the parser of the reader's toolchain
    (`Headers.at`)."""
    r, res, held, out = root.resolve(), {}, {}, set()
    lp, under = lake_path(root), f'{r}/'
    with Headers.at(lp) as hp:

        def named(f: pathlib.Path, repo: bool) -> list[tuple[str, bool]]:
            text = f.read_text(errors='replace')
            mods = hp.read(f, text)
            return [(m, True) for m in mods] + [(x.group(1), False) for x in IMPORT.finditer(text)
                                                if repo and x.group(1) not in mods]
        todo = named(root / first, True)
        while todo:
            m, sure = todo.pop()
            if m not in res:
                try:
                    res[m] = source(root, m, lp, held)
                except Unbuilt as e:
                    res[m] = e
            s = res[m]
            if isinstance(s, Unbuilt):
                if sure:
                    raise s
                continue
            if s is None:
                continue
            f = str(s[0])
            f = f[len(under):] if f.startswith(under) else f
            if f not in out:
                out.add(f)
                todo += named(s[0], s[1])
    return out


def digest_files(root: pathlib.Path, files: set[str]) -> str:
    """The SHA-256 of the lines `path<TAB>sha256(file)` of `files` under `root` and of `PINS`
    there (the Lean release and the dependencies' commits), sorted by path, each ending in a line
    break."""
    fs = files | {f for f in PINS if (root / f).is_file()}
    return hashlib.sha256(''.join(f'{f}\t{hashlib.sha256((root / f).read_bytes()).hexdigest()}\n'
                                  for f in sorted(fs)).encode()).hexdigest()


def closure(root: pathlib.Path, theorem: pathlib.Path) -> str:
    """The digest of a theorem file's import closure at `root` (`digest_files` of `imports`):
    the source of every module of the repository and of the listed packages its check reads, and
    the pins (the toolchain's modules by lean-toolchain). `Unbuilt` when `imports` refuses."""
    return digest_files(root, imports(root, theorem))


OLEAN = '.lake/build/lib/lean'
# the files Lean v4.36.0's loader may read for a module `M` of a check's imports, by their suffix
# after `M` (src/lean/Lean/Environment.lean): `readModuleDataPartsOfMod` (:2443) reads `.olean`,
# and `.olean.server` and `.olean.private` when the `.olean` is a `module`'s (:2449-2456);
# `readIRPartsOfMod` (:2458) reads `.ir.sig` when it is there, then `.ir` (:2462-2470). It reads
# no `.ilean`, `.hash` or `.trace`
LOADER_FILES = ('.olean', '.olean.server', '.olean.private', '.ir.sig', '.ir')
PACKAGES = '.lake/packages'
# a nested comment's opening and closing, the first of either from a place on (`header`)
COMMENT = re.compile(r'/-|-/')


class Unbuilt(Exception):
    """A module of a theorem's imports that no build directory holds, or whose `.olean` or source
    is not there, or whose `.olean` cannot be read."""


def letter_like(c: str) -> bool:
    """Lean's `isLetterLike` (Init/Meta/Defs.lean:101 at v4.36.0): the Greek, Coptic and
    letter-like ranges and the Latin-1 and Latin Extended-A letters an identifier may hold."""
    v = ord(c)
    return (0x3b1 <= v <= 0x3c9 and v != 0x3bb) \
        or (0x391 <= v <= 0x3a9 and v not in (0x3a0, 0x3a3)) or 0x3ca <= v <= 0x3fb \
        or 0x1f00 <= v <= 0x1ffe or 0x2100 <= v <= 0x214f \
        or 0x1d49c <= v <= 0x1d59f or (0xc0 <= v <= 0xff and v not in (0xd7, 0xf7)) \
        or 0x100 <= v <= 0x17f


def id_first(c: str) -> bool:
    """Lean's `isIdFirst` (Init/Meta/Defs.lean:120): an ASCII letter, `_` or a letter-like one."""
    return ('a' <= c <= 'z') or ('A' <= c <= 'Z') or c == '_' or letter_like(c)


def id_rest(c: str) -> bool:
    """`isIdRestFast` of Lean's header parser (Lean/Elab/ParseImportsFast.lean:155): an ASCII
    letter or digit, or (not `.`, a line break or a space) `_`, `'`, `!`, `?`, a letter-like one
    or a subscript letter or digit (`isSubScriptAlnum`, Init/Meta/Defs.lean:114)."""
    v = ord(c)
    return ('a' <= c <= 'z') or ('A' <= c <= 'Z') or ('0' <= c <= '9') or c in "_'!?" \
        or letter_like(c) or 0x2080 <= v <= 0x2089 or 0x2090 <= v <= 0x209c \
        or 0x1d62 <= v <= 0x1d6a or v == 0x2c7c


def header(text: str) -> tuple[list[str], bool]:
    """The modules a Lean file's header imports and whether it says `prelude` (else Lean imports
    `Init` too), as Lean's own header parser reads them (`Lean.parseImports'`,
    Lean/Elab/ParseImportsFast.lean at v4.36.0, ported: the cross-check of `Headers`, which reads
    each header with Lean's parser itself and refuses a file where the two differ). Its grammar:
    `module`, then `prelude`, each optional, then each `[public] [meta] import [all] M`, each
    keyword matched as a prefix of the text there (`keywordCore`, :132: `module--` is `module`
    then a comment), the header ending where no `import` follows (`atomic`, `manyImports`,
    :199-:216); whitespace between (`whitespace`, :108: spaces and line breaks, `--` line comments
    and nested `/-` comments, but not `/--` and `/-!` doc comments, which end the header); `M` a
    dotted identifier (`moduleIdent`, :170, `«»` escapes taken as their text). Where Lean's parser
    refuses the file (a tab, an unterminated comment or escape, `public`, `meta` or `all`
    without `module`, no identifier after `import`) the modules up to there."""
    n = len(text)

    def ws(i: int) -> tuple[int, bool]:
        # Lean's `whitespace` from `i`: where it ends, and whether it is an error there
        while i < n:
            if text[i] == '\t':
                return i, True
            if text[i] in ' \r\n':
                i += 1
            elif text.startswith('--', i):
                j = text.find('\n', i)
                i = n if j < 0 else j
            elif text.startswith('/-', i) and text[i + 2:i + 3] not in ('-', '!'):
                depth, i = 1, i + 3   # the parser steps over the comment's third character
                while depth:
                    if not (c := COMMENT.search(text, i)):
                        return n, True
                    depth, i = depth + (1 if c.group(0) == '/-' else -1), c.end()
            else:
                break
        return i, False

    def word(k: str, i: int) -> tuple[int, bool] | None:
        # `keywordCore k` at `i`: None when the text there does not start with `k`
        return ws(i + len(k)) if text.startswith(k, i) else None

    def ident(i: int) -> tuple[str, int] | None:
        # `moduleIdent` at `i`: the module and where it ends, or None (refused)
        parts = []
        while True:
            if i >= n:
                return None
            if text[i] == '«':
                if (j := text.find('»', i + 1)) < 0:
                    return None
                parts.append(text[i + 1:j])
                i = j + 1
            elif id_first(text[i]):
                j = i + 1
                while j < n and id_rest(text[j]):
                    j += 1
                parts.append(text[i:j])
                i = j
            else:
                return None
            if not (text[i:i + 1] == '.' and i + 1 < n and (id_first(text[i + 1])
                                                             or text[i + 1] == '«')):
                return '.'.join(parts), i
            i += 1
    mods, (i, bad) = [], ws(0)
    if bad:
        return mods, False
    mod = (w := word('module', i)) is not None
    if mod:
        if w[1]:
            return mods, False
        i = w[0]
    pre = (w := word('prelude', i)) is not None
    if pre:
        if w[1]:
            return mods, pre
        i = w[0]
    while True:
        j, mark = i, False
        for k in ('public', 'meta'):
            if (w := word(k, j)) is not None:
                if w[1]:
                    return mods, pre
                j, mark = w[0], True
        if (w := word('import', j)) is None or w[1]:
            return mods, pre
        j = w[0]
        if (w := word('all', j)) is not None:
            if w[1]:
                return mods, pre
            j, mark = w[0], True
        if mark and not mod or (got := ident(j)) is None:
            return mods, pre
        mods.append(got[0])
        i, bad = ws(got[1])
        if bad:
            return mods, pre


def lean_dirs(root: pathlib.Path, run: dict) -> list[tuple[tuple[pathlib.Path, ...],
                                                           pathlib.Path]]:
    """The source directories and the build directory of each place `lake env lean` at `root`
    finds modules in, in the order it searches them: at a Lake workspace, the directories of
    `lake env`'s `LEAN_PATH` (`lake_path`), each with the directory of the package it is under
    (`owner`: the repository's, `root`, or one lake-manifest.json lists, a `path` dependency's
    outside `root` too), or the toolchain's (`src/lean` and, for Lake's modules, `src/lean/lake`,
    then the build directory, `lib/lean`, of `LEAN_SYSROOT`): a directory under `PACKAGES` the
    manifest does not list is on no place; at a root that is no Lake workspace (no lakefile: the
    self-test's fixtures; the snapshot check refuses such a root, `unbuilt`), the repository's
    (`root`, its `OLEAN`), each directory's under `PACKAGES` (its directory, its own `OLEAN`) and
    the toolchain's of `lean --print-prefix` at `root` (none when that fails). Once per run
    (`run['dirs']`; `run['lake']` the build directories of the places that are not the
    toolchain's, whose files Lake built and records). `Unbuilt` when Lake's path cannot be read,
    a directory of it is in no package the manifest gives, or the toolchain Lake gives is not
    `lean --print-prefix`'s (the one the check runs)."""
    if 'dirs' not in run:
        lp = lake_path(root)
        if 'prefix' not in run:
            p = subprocess.run(['timeout', '60', 'lean', '--print-prefix'], cwd=root,
                               capture_output=True, text=True)
            run['prefix'] = p.stdout.strip() if p.returncode == 0 else ''
        if lp is None:
            ds = [((root,), root / OLEAN)]
            pk = root / PACKAGES
            ds += [((d,), d / OLEAN) for d in sorted(pk.iterdir()) if d.is_dir()] \
                if pk.is_dir() else []
            lake = [b for _, b in ds]
            if run['prefix']:
                t = pathlib.Path(run['prefix'])
                ds.append(((t / 'src' / 'lean', t / 'src' / 'lean' / 'lake'), t / 'lib' / 'lean'))
        else:
            sysroot, ds, lake, r = lp[1], [], [], root.resolve()
            if not run['prefix'] or pathlib.Path(run['prefix']).resolve() != sysroot:
                raise Unbuilt(f'the toolchain Lake gives at {root}, {sysroot}, is not the one '
                              f'the check runs ({run["prefix"] or "none"})')

            def at_root(d: pathlib.Path) -> pathlib.Path:
                # a directory under the root as a path under `root` as given (as `OLEAN` is)
                return root / d.relative_to(r) if d.is_relative_to(r) else d
            for b in lp[4]:
                if b.is_relative_to(sysroot):
                    ds.append(((sysroot / 'src' / 'lean', sysroot / 'src' / 'lean' / 'lake'), b))
                elif (o := owner(root, b, lp)) is None:
                    raise Unbuilt(f'the directory {b} of Lake\'s search path at {root} is in no '
                                  f'package lake-manifest.json lists ({LAYOUT})')
                else:
                    ds.append(((at_root(o),), at_root(b)))
                    lake.append(at_root(b))
        run['dirs'], run['lake'] = ds, lake
    return run['dirs']


def place(root: pathlib.Path, p: pathlib.Path) -> str:
    """`p` relative to `root` when it is under it, else whole."""
    return str(p.relative_to(root)) if p.is_relative_to(root) else str(p)


# the program that reads a check's compiled import closure with Lean (`lean_imports`): beside
# this file, so the snapshot's when the step runs from one (a file of the reader's manifest)
IMPORTS_LEAN = pathlib.Path(__file__).resolve().parent / 'SweepImports.lean'
# the reader's own toolchain (`Headers.at` at a root that is no Lake workspace), asked once
READER_PREFIX: list[pathlib.Path] = []


class Headers:
    """Lean's own header parser over the files of one closure, in one process: `IMPORTS_LEAN
    --headers` run by the toolchain's `lean --run` (`prefix`), each path written to it and its
    line read back (`read`) before the next; with the process's start, its seconds counted from
    it (`secs`) and the files read (`files`). A context manager: the process ends (its input
    closed, then killed when it has not ended within 60 seconds) at the block's end."""

    def __init__(self, prefix: pathlib.Path):
        self.files, self.t0 = 0, time.monotonic()
        self.p = subprocess.Popen(['timeout', '3600', str(prefix / 'bin' / 'lean'), '--run',
                                   str(IMPORTS_LEAN), '--headers'], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    @staticmethod
    def at(lp: tuple | None) -> 'Headers':
        """The parser of the toolchain Lake gives at a workspace (`lake_path`'s `lp`: its
        `LEAN_SYSROOT`, the release lean-toolchain names, whose Lake reads the modules' headers
        with it), else the reader's own (`lean --print-prefix` beside `IMPORTS_LEAN`'s
        directory, the repository the reader is from; `Unbuilt` when that fails)."""
        if lp is not None:
            return Headers(lp[1])
        if not READER_PREFIX:
            q = subprocess.run(['timeout', '60', 'lean', '--print-prefix'],
                               cwd=IMPORTS_LEAN.parent.parent, capture_output=True, text=True)
            if q.returncode != 0 or not q.stdout.strip():
                raise Unbuilt('no toolchain of the reader\'s (`lean --print-prefix` failed): the '
                              'headers unread')
            READER_PREFIX.append(pathlib.Path(q.stdout.strip()))
        return Headers(READER_PREFIX[0])

    def __enter__(self) -> 'Headers':
        return self

    def __exit__(self, *_) -> None:
        self.close()

    def close(self) -> None:
        """The process's input closed, so it ends; killed (its own pid) after 60 seconds."""
        try:
            self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.wait(60)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait()
        self.p.stdout.close()

    def secs(self) -> float:
        """The seconds since the process started."""
        return time.monotonic() - self.t0

    def read(self, f: pathlib.Path, text: str) -> list[str]:
        """The modules the header of the file `f` (its text `text`) imports, in their order,
        each once, as Lean's header parser reads them (`headerLine` of SweepImports.lean:
        `Lean.parseImports'`, the function Lake reads a module's imports with,
        `Module.recFetchInput`, Lake/Build/Module.lean:55; `Init` among them for a file that is
        no `prelude`). `Unbuilt`, the file named, when the parser refuses the header, when
        `header`'s reading of `text` names other modules (the cross-check: a file the two read
        apart is refused, not taken by either), or when the process gives no line for it."""
        line = ''
        if '\n' not in str(f) and '\t' not in str(f):
            try:
                self.p.stdin.write(f'{f}\n')
                self.p.stdin.flush()
                line = self.p.stdout.readline()
            except OSError:
                line = ''
        got = line.rstrip('\n').split('\t')
        if len(got) != 3 or got[0] != str(f) or got[1] not in ('ok', '!'):
            try:
                self.p.stdin.close()
                rest = self.p.stdout.read()
            except (OSError, ValueError):
                rest = ''
            raise Unbuilt(f'the header of {f}: Lean\'s header parser gave no line for it: '
                          f'{" ".join((line + rest).split())[:300]}')
        if got[1] == '!':
            raise Unbuilt(f'the header of {f}: Lean\'s header parser refuses it ({got[2]})')
        self.files += 1
        mods = list(dict.fromkeys(got[2].split()))
        py, pre = header(text)
        if set(mods) != set(py + ([] if pre else ['Init'])):
            raise Unbuilt(f'the header of {f}: Lean\'s header parser reads the imports '
                          f'{" ".join(mods) or "none"}, the cross-check (`header`) '
                          f'{" ".join(py + ([] if pre else ["Init"])) or "none"}')
        return mods


def lean_imports(places: list, mods: list[str],
                 run: dict) -> dict[str, tuple[pathlib.Path | str, list[str]]]:
    """The compiled import closure of the modules `mods`, read with Lean: `IMPORTS_LEAN` run by
    the toolchain's `lean --run` (`run['prefix']`) with the build directories of `places`
    (`lean_dirs`) as its search path; it finds each module's `.olean` as the loader does
    (`findOLean`) and follows the `imports` of its `ModuleData` (`readModuleData`), not its
    source's. Each module with its `.olean` and its imports; `-` for a module whose `.olean` it
    does not find, `!` and the error for one it cannot read (no imports). `Unbuilt` when Lean
    exits nonzero."""
    if not run.get('prefix'):
        raise Unbuilt('no toolchain (`lean --print-prefix` failed): the compiled closure unread')
    p = subprocess.run(['timeout', '600', str(pathlib.Path(run['prefix']) / 'bin' / 'lean'),
                        '--run', str(IMPORTS_LEAN), *[str(b) for _, b in places], '--', *mods],
                       capture_output=True, text=True)
    if p.returncode != 0:
        raise Unbuilt(f'the compiled closure: Lean exited {p.returncode} reading it: '
                      f'{" ".join((p.stderr + p.stdout).split())[:300]}')
    out = {}
    for line in p.stdout.splitlines():
        m, f, imps = line.split('\t', 2)
        out[m] = (f if f in ('-', '!') else pathlib.Path(f),
                  [imps] if f == '!' else imps.split())
    return out


def built(root: pathlib.Path, theorem: pathlib.Path, run: dict) -> dict[str, pathlib.Path]:
    """Every module a theorem file's check loads, transitively, with its built module: the
    compiled closure (`run['imports']`, else `lean_imports`: each module's imports read with Lean
    from its `.olean`, not from its source) of the file's header's imports (`Headers`: as Lean's
    header parser reads them, `Init` among them for a file that is no `prelude`); each module in
    the one directory of `lean_dirs` whose build directory has a directory or `.olean` of the
    module's first component (as Lean searches its path), its `.olean` there, the one Lean read;
    at a Lake workspace, its source directory (`holder`, of its first component) under the
    package its build directory is under (`owner`: a module's source and the files the loader
    reads for it are one package's), or both the toolchain's. Read again at each call (no cache
    across calls or rows); `run['mods']` collects the modules' names (a count). `Unbuilt` for a
    module no directory or more than one holds, whose `.olean` is missing, that Lean cannot read,
    or whose source is another package's than its build directory (or none Lake gives: `owner`
    reads a build directory's package from where it is, `LAYOUT`, so a package whose `buildDir`
    is configured outside its directory is refused, the rule named), or for a header `Headers`
    refuses."""
    places = lean_dirs(root, run)
    lp = lake_path(root)
    with Headers.at(lp) as hp:
        first = hp.read(theorem, theorem.read_text(errors='replace'))
    out, held, of, r = {}, {}, {}, root.resolve()

    def who(x: pathlib.Path | None) -> str:
        return ('the toolchain' if x is None else 'the repository' if x == r else
                f'the package at {place(r, x)}')
    for m, (o, imps) in (run.get('imports') or lean_imports)(places, first, run).items():
        top, rel = m.split('.')[0], m.replace('.', '/')
        at = [b for _, b in places if (b / top).is_dir() or (b / f'{top}.olean').is_file()]
        if len(at) != 1:
            raise Unbuilt(f'the module {m}: ' + (f'{len(at)} build directories hold {top} '
                                                 f'({", ".join(place(root, b) for b in at)})'
                                                 if at else f'no build directory holds {top}'))
        if not (at[0] / f'{rel}.olean').is_file():
            raise Unbuilt(f'the module {m}: its built module {place(root, at[0] / rel)}.olean is '
                          'missing')
        if o == '!' or o != at[0] / f'{rel}.olean':
            raise Unbuilt(f'the module {m}: Lean ' + (f'cannot read its built module ({imps[0]})'
                                                      if o == '!' else f'reads {o}'))
        if lp is not None:
            if top not in held:
                try:
                    held[top] = holder(root, top, lp)
                except Unbuilt as e:
                    held[top] = e
            if isinstance(h := held[top], Unbuilt):
                raise Unbuilt(str(h).replace(f'the module {top}:', f'the module {m}:', 1))
            if at[0] not in of:
                of[at[0]] = None if at[0] not in run['lake'] else owner(root, at[0].resolve(), lp)
            if (so := None if h is None else owner(root, h[0], lp)) != of[at[0]]:
                raise Unbuilt(f'the module {m}: its built module is {who(of[at[0]])}\'s '
                              f'({place(root, at[0] / rel)}.olean), its source {who(so)}\'s: not '
                              f'one package\'s ({LAYOUT})')
        out[m] = o
    run.setdefault('mods', set()).update(out)
    return out


def file_sha(f: pathlib.Path, run: dict) -> str:
    """The SHA-256 of file `f`'s bytes, read at each call: no digest is reused while the file's
    inode, size and times stay (a write in the clock tick of the file's last change keeps them,
    and user space can put the others back). `run['hashed']` counts the files hashed,
    `run['files']` collects their paths and `run['secs']` the seconds. `Unbuilt` when the file
    cannot be read (gone during a check)."""
    t0, h = time.monotonic(), hashlib.sha256()
    try:
        with open(f, 'rb') as fh:
            while (b := fh.read(1 << 22)):
                h.update(b)
    except OSError as e:
        raise Unbuilt(f'the built module {f} cannot be read ({e.strerror})') from None
    run['hashed'] = run.get('hashed', 0) + 1
    run.setdefault('files', set()).add(str(f))
    run['secs'] = run.get('secs', 0.0) + time.monotonic() - t0
    return h.hexdigest()


# a line of `ldd`: `name => path (address)`, `path (address)`, or `name => not found`
LDD = re.compile(r'\s*(?:(\S+) => )?(\S+)(?: \(0x[0-9a-f]+\))?\s*')


def lean_bins(run: dict, cwd: pathlib.Path | None = None) -> tuple[str, ...]:
    """The `lean` binary a snapshot's check runs (`run['prefix']`'s `bin/lean`, as `check` runs
    it) and each shared library the dynamic loader maps for it as it starts (`ldd` of the binary:
    the dynamic loader's own list, each library found as the binary's start finds it; the vDSO,
    which is no file, left out), each path resolved, with the SHA-256 of its bytes read at this
    call (`file_sha`): the lines `path<TAB>sha256`, the binary's first, then the libraries' in
    `ldd`'s order. A library `lean` opens later (`dlopen`: a `--load-dynlib` plugin, which the
    check's command passes none of) is not among them. `run['tools']` adds the lines (each
    distinct one of a run). `ldd` runs in the directory a check runs in (`cwd`, the project
    root: `check`'s) with the environment it runs with (this process's), so the loader reads one
    search path for both; a search path that depends on the directory a process runs in (an
    entry of `LD_LIBRARY_PATH` that is empty or not absolute, its entries split at `:` and at
    `;` as the loader splits them) is refused (`Unbuilt`), as is
    `ldd` failing, not finding a library, or giving a line it does not read, or a file that
    cannot be read."""
    b = pathlib.Path(run.get('prefix', '')) / 'bin' / 'lean'
    if (lp := os.environ.get('LD_LIBRARY_PATH')) and \
            (rel := [x for x in re.split('[:;]', lp) if not x.startswith('/')]):
        raise Unbuilt(f'the libraries of {b}: LD_LIBRARY_PATH holds {rel[0]!r}, a path the '
                      'loader reads from the directory a process runs in: the libraries a check '
                      'loads would depend on it; not checked')
    p = subprocess.run(['timeout', '60', 'ldd', str(b)], cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        raise Unbuilt(f'the libraries of {b}: `ldd` exited {p.returncode}: '
                      f'{" ".join((p.stderr + p.stdout).split())[:300]}')
    files = [b.resolve()]
    for line in p.stdout.splitlines():
        if not (m := LDD.fullmatch(line)):
            raise Unbuilt(f'the libraries of {b}: `ldd` gives {" ".join(line.split())!r}')
        if m.group(2).startswith('/'):
            files.append(pathlib.Path(m.group(2)).resolve())
        elif not m.group(2).startswith('linux-vdso.so'):
            raise Unbuilt(f'the libraries of {b}: `ldd` gives {" ".join(line.split())!r}')
    out = tuple(f'{f}\t{file_sha(f, {})}' for f in dict.fromkeys(files))
    run.setdefault('tools', set()).update(out)
    return out


def tools_digest(lines) -> str:
    """The checker's identity proofs.tsv's `checker` records: the SHA-256 of the lines of
    `lean_bins` (`lines`: the `lean` binary and each library the loader maps for it, each with the
    SHA-256 of its bytes), each ending in a line break."""
    return hashlib.sha256(''.join(f'{x}\n' for x in lines).encode()).hexdigest()


def checker(root: pathlib.Path, run: dict) -> str:
    """The checker's identity now (`tools_digest` of `lean_bins`: the `lean` of `run['prefix']`,
    as a check runs it; with no prefix in `run`, `lean_dirs` at `root` sets the toolchain's), once
    per run (`run['checker']`: a replay of proofs.tsv hashes the binary and its libraries once).
    `Unbuilt` as `lean_dirs` and `lean_bins`."""
    if 'checker' not in run:
        if 'prefix' not in run:
            lean_dirs(root, run)
        run['checker'] = tools_digest(lean_bins(run, root))
    return run['checker']


def loader_files(root: pathlib.Path, theorem: pathlib.Path,
                 run: dict) -> list[tuple[str, str, pathlib.Path]]:
    """The files of `LOADER_FILES` there for each module a theorem file's check loads (`built`:
    the repository's, the packages' and the toolchain's; its `.olean` and the ones beside it), as
    (module, suffix, path), sorted."""
    out = []
    for m, o in sorted(built(root, theorem, run).items()):
        stem = str(o).removesuffix('.olean')
        out += [(m, x, pathlib.Path(stem + x)) for x in LOADER_FILES
                if x == '.olean' or os.path.isfile(stem + x)]
    return out


def oleans(root: pathlib.Path, theorem: pathlib.Path, run: dict | None = None) -> str:
    """The SHA-256 of the lines `module<TAB>suffix<TAB>sha256` of each file of `loader_files`:
    the files Lean's loader may read when it checks the theorem, a file there at one call and not
    at another changing it. `Unbuilt` when a module's `.olean` is not there, or when a file
    cannot be read. Nothing is cached: each call reads the compiled closure (`built`) and hashes
    every file (`file_sha`); `run` counts them."""
    run = {} if run is None else run
    return hashlib.sha256(''.join(f'{m}\t{x}\t{file_sha(f, run)}\n' for m, x, f in
                                  loader_files(root, theorem, run)).encode()).hexdigest()


def unbuilt(root: pathlib.Path, theorem: pathlib.Path, limit: float = 600) -> str | None:
    """Why the modules a theorem file imports are not the build of their sources now, or None:
    `lake build --no-build <modules>` at `root`, its exit when not 0. Lake computes each module's
    inputs' hash (its source, its imports' outputs and the toolchain) and compares it with the
    one its `.trace` records; with `--no-build` it exits nonzero when a module of the closure
    would be rebuilt (a source changed since its build). It reads no module's outputs: their
    hashes come from the `.hash` files the build wrote (`Lake.fetchFileHash`), so an `.olean`
    replaced with its `.trace` and `.hash` as they were is accepted here; `recorded` compares the
    outputs themselves with the trace. The modules are the theorem's header's (`Headers`) and
    its `IMPORT` lines', of the repository and of the listed packages (`source`; the
    toolchain's, and a name `source` refuses, which `closure` refuses, left out)."""
    text = theorem.read_text(errors='replace')
    try:
        lp = lake_path(root)
        with Headers.at(lp) as hp:
            first = hp.read(theorem, text)
    except Unbuilt as e:
        return f'{e}: not checked, not credited'

    def ours(m: str) -> bool:
        try:
            return source(root, m, lp) is not None
        except Unbuilt:
            return False
    mods = [m for m in dict.fromkeys(first + [x.group(1) for x in IMPORT.finditer(text)])
            if ours(m)]
    p = subprocess.run(['timeout', str(int(limit)), 'lake', 'build', '--no-build'] + mods,
                       cwd=root, capture_output=True, text=True)
    if p.returncode == 0:
        return None
    out = (p.stdout + p.stderr).split('\n')
    err = next((' '.join(l.split()) for l in out if 'error:' in l), 'no error line')[:200]
    names = [l[2:].strip() for l in out if l.startswith('- ')][:5]
    return (f'the modules the theorem imports ({", ".join(mods)}) are not built from their '
            f'sources now (`lake build --no-build` exited {p.returncode}: {err}'
            f'{"; " + ", ".join(names) if names else ""}): not checked, not credited')


FICLONE = 0x40049409   # linux/fs.h's _IOW(0x94, 9, int): a reflink of a whole file


def clone(src: pathlib.Path, dst: pathlib.Path) -> bool:
    """The file `src` copied to the new file `dst`: by a reflink (`FICLONE`, the blocks shared
    until either file is written, a write to one leaving the other as it was), else (another file
    system, or one with no reflinks) by a copy of its bytes; whether it was a reflink."""
    with open(src, 'rb') as a, open(dst, 'xb') as b:
        try:
            fcntl.ioctl(b.fileno(), FICLONE, a.fileno())
            return True
        except OSError:
            shutil.copyfileobj(a, b, 1 << 22)
            return False


def dir_prefix(b: pathlib.Path) -> str:
    """The text a path under the directory `b` begins with: `b`'s and a `/` (`/` for the root).
    For `pathlib`'s paths (no `//`, no `.` part, no `/` at the end),
    `str(f).startswith(dir_prefix(b))` is `f.is_relative_to(b)` for a file `f` and a directory
    `b` other than `.`, and the rest of `str(f)` is `str(f.relative_to(b))`."""
    return os.path.join(str(b), '')


# Lake's record of a module's build, beside its outputs: `<stem>.trace`, whose `outputs` name
# the hash of each file the build wrote (`Lake.buildAction`, Lake/Build/Common.lean:307), and
# `<file>.hash`, one output's hash, which a later build reads instead of the file's bytes
# (`Lake.fetchFileHash`, Common.lean:414)
TRACE, HASH = '.trace', '.hash'


def snapshot(root: pathlib.Path, theorem: pathlib.Path, at: pathlib.Path,
             run: dict) -> tuple[str, str, dict[str, str], dict[pathlib.Path, str]]:
    """A read-only copy of what the check of `theorem` reads, in the new directory `at`: each
    file of `loader_files` (`clone`) at its path under its build directory under `at/<k>` (`k`
    the build directory's place in `lean_dirs`), with Lake's record of it when that directory is
    not the toolchain's (`run['lake']`: the repository's and the packages', a `path` dependency's
    outside `root` too: the file's `.hash` and its module's `.trace`, when there; the toolchain's
    modules were not built by Lake and have none), and the
    theorem file as `at/theorem.lean`, each file hashed from the copy's bytes; then every file
    and directory of it made read-only (`chmod -R a-w`). Returns the check's search path (the
    directories `at/<k>`, in `lean_dirs`' order, `:`-separated), the digest of `oleans`' lines
    with each file hashed from the snapshot's bytes, the SHA-256 of every file of the snapshot by
    its path under `at` (`again`), and each record file of the tree with the SHA-256 of its copy.
    `run['snap']` adds the loader files (`files`: each copied and hashed), those of them of the
    toolchain's modules (`toolchain`: no record of Lake's to compare), their bytes and reflinks,
    and the seconds; `file_sha`'s counts in `run` are the loader files' too. A file's build
    directory is found by its path's text (`dir_prefix`), not by `pathlib`'s comparisons, which
    took most of a snapshot's seconds (some 24,000 files, each against every build directory)."""
    t0, places = time.monotonic(), lean_dirs(root, run)
    lines, dirs, n, size, linked, tool, shas, recs = [], set(), 0, 0, 0, 0, {}, {}
    ups, ours, made = [dir_prefix(b) for _, b in places], [b in run['lake'] for _, b in places], \
        set()

    def copy(f: str, rel: str, loader: bool) -> str:
        # `f` cloned to `at/rel` and hashed there; a loader file counted in `run` and `linked`
        nonlocal linked
        d = at / rel
        if (up := os.path.dirname(rel)) not in made:
            d.parent.mkdir(parents=True, exist_ok=True)
            made.add(up)
        try:
            r = clone(pathlib.Path(f), d)
        except OSError as e:
            raise Unbuilt(f'{f} cannot be copied into the snapshot ({e.strerror})') from None
        linked += r and loader
        shas[rel] = h = file_sha(d, run if loader else {})
        return h
    for m, x, f in loader_files(root, theorem, run):
        s = str(f)
        k = next(i for i, u in enumerate(ups) if s.startswith(u))
        rel = f'{k}/{s[len(ups[k]):]}'
        lines.append(f'{m}\t{x}\t{copy(s, rel, True)}\n')
        dirs.add(k)
        n, size = n + 1, size + os.stat(at / rel).st_size
        tool += not ours[k]
        if ours[k]:
            for r in (f'{s}{HASH}', s.removesuffix(x) + TRACE):
                if pathlib.Path(r) not in recs and os.path.isfile(r):
                    recs[pathlib.Path(r)] = copy(r, f'{k}/{r[len(ups[k]):]}', False)
    copy(str(theorem), 'theorem.lean', False)
    for d, _, fs in os.walk(at, topdown=False):
        for f in fs:
            os.chmod(os.path.join(d, f), 0o444)
        os.chmod(d, 0o555)
    s = run.setdefault('snap', {})
    for c, v in (('count', 1), ('files', n), ('toolchain', tool), ('bytes', size),
                 ('linked', linked), ('secs', time.monotonic() - t0), ('compared', 0),
                 ('unread', 0), ('record', 0.0), ('again', 0.0)):
        s[c] = s.get(c, 0) + v
    return (':'.join(str(at / str(k)) for k in sorted(dirs)),
            hashlib.sha256(''.join(lines).encode()).hexdigest(), shas, recs)


def recorded(root: pathlib.Path, at: pathlib.Path, shas: dict[str, str], run: dict) -> None:
    """Each loader file of the snapshot `at` (`shas`' paths) from a build directory of Lake's
    (`run['lake']`: the repository's and the packages') the output Lake recorded at its module's
    build:
    `IMPORTS_LEAN --record`, run by the toolchain's `lean --run` on the snapshot's files, gives
    each file's hash by Lake's own function for a module's outputs (`Lake.computeBinFileHash`,
    Lake/Build/Trace.lean:228, which `Lake.computeArtifact` calls through `Lake.fetchFileHash`
    when a module's build ends, `Module.computeArtifacts`, Lake/Build/Module.lean:1015), the one
    its module's `.trace` names among its `outputs`, the one of its `.hash` file, and whether
    Lean's loader reads the file as it imports the module (`reads` there: an `.olean.server` or
    `.olean.private` beside a non-`module`'s `.olean`, or an `.ir` with no `.ir.sig` beside it,
    is not read). `Unbuilt` unless the trace names the file's hash and the `.hash` file, when
    there, says the same (Lake reads it, not the bytes, when it decides a build is up to date),
    or the trace names none and the loader does not read the file: such a file is skipped, its
    `.hash` file read only for whether Lake's parser takes it (one that parses is not compared
    with anything, as no record and no load of the file's bytes is there to compare it with).
    A `.hash` file that is there but that Lake's parser refuses, or that cannot be read (`!`,
    SweepImports.lean's `cachedHash`), is refused wherever it is, beside a file the loader does
    not read and Lake has no record of too, not taken as missing. With `unbuilt` (each trace's
    inputs those of the sources now) that makes each such file the one Lake wrote at the build of
    the sources, up to Lake's hash (64 bits, not a cryptographic one: it tells a stale file or
    another build's, not one made to collide). The toolchain's modules have no record (docs/
    TRUST.md). `run['snap']` adds the files compared (`compared`), those skipped as unrecorded
    and unread (`unread`) and the seconds (`record`)."""
    t0, places = time.monotonic(), lean_dirs(root, run)
    ours = {str(at / f): places[int(f.split('/', 1)[0])][1] / f.split('/', 1)[1]
            for f in shas if f.endswith(LOADER_FILES) and '/' in f
            and places[int(f.split('/', 1)[0])][1] in run['lake']}
    if not ours:
        return
    p = subprocess.run(['timeout', '600', str(pathlib.Path(run['prefix']) / 'bin' / 'lean'),
                        '--run', str(IMPORTS_LEAN), '--record'], input=''.join(
                            f'{f}\n' for f in sorted(ours)), capture_output=True, text=True)
    if p.returncode != 0:
        raise Unbuilt(f'Lake\'s record of the built modules: Lean exited {p.returncode} reading '
                      f'it: {" ".join((p.stderr + p.stdout).split())[:300]}')
    got = {f: rest for f, *rest in (line.split('\t') for line in p.stdout.splitlines())}
    unread = 0
    for f in sorted(ours):
        h, t, c, r = got.get(f, ('-', '-', '-', '1'))
        if t == '-' and r == '0' and c[:1] != '!':
            unread += 1
            continue  # no record, the loader does not read it, no `.hash` file Lake refuses
        why = (f'its `.hash` file is not one Lake reads: {c[1:].strip()}' if c[:1] == '!' and
               t == '-' and r == '0'
               else 'Lake has no record of it (no `.trace`, or no such output in it)' if t == '-'
               else 'Lake\'s record of it cannot be read' if t == '!'
               else f'its hash {h}, the one recorded {t}' if t != h
               else f'its `.hash` file is not one Lake reads: {c[1:].strip()}' if c[:1] == '!'
               else f'its hash {h}, its `.hash` file\'s {c}' if c not in ('-', h) else None)
        if why:
            raise Unbuilt(f'the built module {place(root, ours[f])} is not the output Lake '
                          f'recorded at its build ({why})')
    s = run['snap']
    s.update(compared=s['compared'] + len(ours) - unread, unread=s['unread'] + unread,
             record=s['record'] + time.monotonic() - t0)


def again(at: pathlib.Path, shas: dict[str, str], run: dict) -> str | None:
    """The first file of the snapshot `at`, by its path under `at`, whose SHA-256 now is not the
    one `snapshot` took (`shas`), or that is there now and was not, or is gone or unreadable;
    None when every file hashed again from its bytes is as it was. `run['snap']['again']` adds the
    seconds. Each file's path under `at` is taken from its path's text (`dir_prefix`)."""
    t0, now, up = time.monotonic(), {}, dir_prefix(at)
    for d, _, fs in os.walk(at):
        for f in fs:
            p = os.path.join(d, f)
            try:
                now[p[len(up):]] = file_sha(pathlib.Path(p), {})
            except Unbuilt:
                now[p[len(up):]] = None
    run['snap']['again'] += time.monotonic() - t0
    return next((f for f in sorted(shas.keys() | now.keys()) if shas.get(f) != now.get(f)), None)


def remove(at: pathlib.Path) -> None:
    """Removes the snapshot directory `at` and only it: each directory and file of it made
    writable by its owner (`chmod -R u+w`), then `at` removed (`rm -rf` of that directory)."""
    for d, _, fs in os.walk(at):
        os.chmod(d, 0o755)
        for f in fs:
            os.chmod(os.path.join(d, f), 0o644)
    shutil.rmtree(at)


DURING = ('the witness: a module the theorem imports, or a file the loader reads for one, '
          'changed during the check: not credited')


def snapshot_check(root: pathlib.Path, theorem: pathlib.Path, digest: str, limit: float,
                   wrap: str | None, tag: str, under: pathlib.Path,
                   run: dict) -> tuple[dict, str, str]:
    """The check of `theorem` (SHA-256 `digest`) against a read-only snapshot of what it reads:
    the import closure's digest (`closure`), the snapshot in a new directory under `under`
    (`snapshot`: the loader files' digest taken from its bytes, every file of it hashed), then
    the modules the theorem imports the build of their sources now (`unbuilt`, else refused),
    each of the snapshot's built modules from the repository and the packages the output Lake
    recorded at that build (`recorded`, else refused), the snapshot's theorem of `digest` (else
    refused), the `lean` binary and the libraries it loads hashed (`lean_bins`), the check
    (`check` of the snapshot's theorem file, `LEAN_PATH` the snapshot's), then the closure, the
    loader files and Lake's records of them in the tree at `root` again: a change since the
    snapshot refuses it (`DURING`: the check read the snapshot, but its bytes
    are no longer the tree's); then every file of the snapshot hashed again (`again`): a file
    changed, added or gone refuses it (what the check read need not be what was hashed); then
    the binary and its libraries hashed again (`lean_bins`): another file or other bytes refuse
    it. The snapshot removed after the check (`remove`). Returns `check`'s result (its `bytes`
    the theorem's checked, its `lean` the lines of `lean_bins`, the files that ran it with their
    SHA-256) or `refused`, the closure's digest and the snapshot's."""
    cl, ol, at = '-', '-', None
    try:
        cl = closure(root, theorem)
        at = pathlib.Path(tempfile.mkdtemp(prefix='snapshot-', dir=under))
        lp, ol, shas, recs = snapshot(root, theorem, at, run)
        if (why := unbuilt(root, theorem)):
            return {'refused': 'the witness: ' + why}, cl, ol
        recorded(root, at, shas, run)
        b = (at / 'theorem.lean').read_bytes()
        if hashlib.sha256(b).hexdigest() != digest:
            return {'refused': 'the witness: the theorem file is not of its digest: not checked, '
                               'not credited'}, cl, ol
        tools = lean_bins(run, root)
        res = dict(check(at / 'theorem.lean', limit, wrap, tag, root, lp, run), bytes=b,
                   lean=tools)
        if 'refused' in res:
            return res, cl, ol
        try:
            now = (closure(root, theorem), oleans(root, theorem, run),
                   {r: file_sha(r, {}) for r in recs})
        except Unbuilt:
            now = None
        if now != (cl, ol, recs):
            return {'refused': DURING}, cl, ol
        if (f := again(at, shas, run)):
            return {'refused': f'the witness: the snapshot\'s file {f} changed during the check '
                               '(hashed again after it): not credited'}, cl, ol
        try:
            after = lean_bins(run, root)
        except Unbuilt:
            after = None
        if after != tools:
            return {'refused': 'the witness: the `lean` binary or a library it loads changed '
                               'during the check (hashed again after it): not credited'}, cl, ol
        return res, cl, ol
    except Unbuilt as e:
        return {'refused': f'the witness: {e}: not checked, not credited'}, cl, ol
    finally:
        if at is not None:
            remove(at)
