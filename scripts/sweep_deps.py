"""A compile's record (scripts/safe_sweep.py, which imports every name of this module, its steps
and its self-test reading them there): what one compile of a test file read, by which compiler, and
what it emitted, so that keep and the table credit a compile's kernels only while all of it is as
it was and the kernels are the bytes it emitted.

**Where the compile resolves imports.** mojoc.sh copies the test file into its output directory and
runs `mojo build` there, with `-I <the test file's directory>` (`compile_cmd`): an import names a
module of that directory (an importable file of it, `IMPORTABLE`, or a package below it, a directory
with an `__init__.mojo`), and a library module (`layout`, `linalg`, `gpu`, `std` and the rest) is
read from the compiler's own packages, the `.mojoc` files of `modular/lib/mojo/` in the
site-packages of the mojo that mojoc.sh runs (`$MOJO`, which the step requires: `toolchain`), not
from a source tree: the library source the order step reads is not what the compile reads.

**Immutable inputs** (`compile_one`, safe_sweep.py): the step hashes the inputs (`inputs`: the
test file, each file its imports can name, `importable`, and the toolchain, `toolchain_lines`)
before the compile; copies the test file and those files into a directory of the state
(`compile-inputs.*`, `copy_inputs`: `cp --reflink=auto`, a reflink copy where the filesystem has
them) and makes the copy read-only; hashes the copy (it must be the inputs hashed before); compiles
the copy (its directory is the `-I` directory); and hashes the copy, the files it was copied from,
the copy of the test that mojoc.sh compiled and the toolchain again after each attempt. A
difference refuses the compile (`inputs changed during the compile`: no row is written). The
compiler's packages and files are not copied: they are hashed before and after each attempt.

**The record** (`record`, written by `compile_one` as `compile.deps` beside each attempt's
outputs): the header `# compile snapshot <digest>` (the SHA-256 of the input lines), the format line
(`FORMAT`), the input lines `test <name> <sha256>` (the bytes compiled), `import <path> <sha256>`
for each file an import of the test can name (the path relative to its directory), `toolchain
<site-packages>` with `dist <name>` for each of its `mojo*` and `max*` distributions, `lib <path>
<sha256>` for each file of its `modular/lib/mojo/` and `compiler <path> <sha256>` for each file of
the compiler (`compiler_files`: the launcher `bin/mojo` that mojoc.sh runs, the files of its
`mojo` package, which set the driver's paths, and every file of `modular/bin/` and of
`modular/lib/` outside `modular/lib/mojo/`: the driver `modular/bin/mojo`, the shared libraries it
links (`ldd`: libLLVMSupport, libLLVM, libMLIR, libMDriverCompilation, libAsyncRTRuntimeGlobals,
libMSupportGlobals, libclangBasic) and those it can load as it runs; paths relative to the venv);
then `ir <file> <sha256>` for each `.ll` file the attempt left in its directory (the host file and
every per-kernel file), and, for a compile that replaced a built one (`reproduction`), the
comparison of the two compiles' IR files. A record names a toolchain or it is refused
(`toolchain_refused`: `toolchain -`, or no driver).

**What a verified record establishes**, and what it does not: that the bytes the compile read from
the test tree are those of its `test` and `import` lines (the compile read a read-only copy hashed
before and after it), that the compiler's packages and files were those of its `lib` and
`compiler` lines before and after each attempt, and that the IR files in its directory are the
bytes that attempt emitted (`ir`). It does not establish what the compiler did with them: the
compiler (the driver, its libraries and its packages, named by digest) is trusted to compile what
it read, and the system libraries it loads from outside the venv (libc, libstdc++, libm) and the
environment are not recorded (a `MODULAR_` variable, which the launcher would let move the
driver's paths, refuses the compile: `env_refused`).

**`snapshot_changed`** takes each built file's inputs again now, from its test's directory and the
recorded toolchain, and refuses (`compile it again`, naming the file and the first line that moved)
a compile with no record, a record of an earlier format (no compiler or IR digests: a record of
the legacy step or of a compile before this format, unverified), one that names no toolchain, one
whose input lines are not the ones now (a module beside the test changed while the test did not,
the compiler moved) and one whose IR files are not the bytes it recorded. The compile step
reschedules each such file (`unverified`, safe_sweep.py), so `compile it again` is the command
that repairs it; for a built file it compares the new IR files with the old ones before it commits
(`reproduction`): a compile before this record is credited only through that reproduction, its
evidence in the new record (`reproduced` lines: each IR file's digest in the old compile and in the
new). **`deps_changed`** is the one check for a step that reads kept rows (the table and the witness
call it): a missing compile table, an order.tsv with no `# read` line, a built file's bytes compiled
other than order's (`compiled_changed`), a record `snapshot_changed` refuses (`compiles_changed`,
keep's check, which writes the kept rows), a missing kept table and a kept row whose source has no
built compile or whose bytes are no IR file of that compile's record are each refused."""
import hashlib
import os
import pathlib
import re
import shutil
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_files import built, by_path, compiled_changed, out_dir, read_tsv  # noqa: E402

SNAPSHOT = 'compile.deps'
HEAD = '# compile snapshot '
# the record's second line: a record without it (an earlier format, the legacy step's) is
# unverified
FORMAT = ('# format 2: the inputs hashed before and after the compile, which read a read-only copy '
          'of the test tree; the compiler\'s files and the emitted IR files with their digests')
INPUTS = ('test ', 'import ', 'toolchain ', 'dist ', 'lib ', 'compiler ')
IR = 'ir '
REPRODUCED = 'reproduced '
COPY = 'compile-inputs.'
IMPORTABLE = ('.mojo', '.\N{FIRE}', '.mojopkg', '.mojoc')
DRIVER = 'site-packages/modular/bin/mojo'


class Refused(Exception):
    """A compile the step does not credit, raised by `compile_one` before it writes a record: no
    toolchain (`toolchain_refused`), a `MODULAR_` variable (`env_refused`), or inputs that changed
    during the compile; its message says which. The step writes no row of the file."""


def sha_of(f: pathlib.Path) -> str:
    """The SHA-256 of file `f`'s bytes."""
    return hashlib.sha256(f.read_bytes()).hexdigest()


def is_package(d: pathlib.Path) -> bool:
    """Whether directory `d` is a Mojo package (it holds an `__init__` module)."""
    return any((d / f'__init__{s}').is_file() for s in IMPORTABLE[:2])


def importable(d: pathlib.Path, skip: str) -> list[pathlib.Path]:
    """The files an import of a file in directory `d` can name (`mojo build -I <d>`): each
    importable file of `d` (`IMPORTABLE`) but `skip` (the test itself), and every importable file
    of each package below it (a directory with an `__init__` module, all its files), sorted."""
    out = []
    if not d.is_dir():
        return out
    for p in sorted(d.iterdir()):
        if p.is_file() and p.suffix in IMPORTABLE and p.name != skip:
            out.append(p)
        elif p.is_dir() and is_package(p):
            out += sorted(q for q in p.rglob('*') if q.is_file() and q.suffix in IMPORTABLE)
    return out


def toolchain() -> pathlib.Path | None:
    """The site-packages directory of the mojo that `$MOJO` names, `<venv>/bin/mojo` giving
    `<venv>/lib/python3.*/site-packages`; None when `$MOJO` is unset or names none. mojoc.sh's
    own default is never read: with `$MOJO` unset the compile is refused (`toolchain -`), so a
    compile never runs at a toolchain the environment did not name."""
    m = os.environ.get('MOJO')
    if not m:
        return None
    sites = sorted(pathlib.Path(m).absolute().parent.parent.glob('lib/python3*/site-packages'))
    return sites[0] if sites else None


def compiler_files(site: pathlib.Path) -> list[pathlib.Path]:
    """The compiler's files of the toolchain at `site` (module docstring): the venv's `bin/mojo`,
    the files of site-packages' `mojo` package (no `__pycache__`), and every file of `modular/bin/`
    and of `modular/lib/` outside `modular/lib/mojo/` (the packages, the `lib` lines), sorted."""
    venv, mod = site.parents[2], site / 'modular'
    fs = [venv / 'bin' / 'mojo'] + list((site / 'mojo').rglob('*')) + list(
        (mod / 'bin').rglob('*')) + [q for q in (mod / 'lib').rglob('*')
                                     if (mod / 'lib' / 'mojo') not in q.parents]
    return sorted(q for q in fs if q.is_file() and '__pycache__' not in q.parts)


def toolchain_lines(site: pathlib.Path | None) -> list[str]:
    """The record's lines of the toolchain at `site` (module docstring): `toolchain -` for
    none."""
    if site is None:
        return ['toolchain -']
    lines = [f'toolchain {site}']
    lines += [f'dist {p.name}' for p in sorted(site.glob('*.dist-info'))
              if re.match(r'(?:mojo|max)', p.name)]
    lib = site / 'modular' / 'lib' / 'mojo'
    if lib.is_dir():
        lines += [f'lib {q.relative_to(lib)} {sha_of(q)}' for q in sorted(lib.rglob('*'))
                  if q.is_file()]
    return lines + [f'compiler {q.relative_to(site.parents[2])} {sha_of(q)}'
                    for q in compiler_files(site)]


def toolchain_refused(lines: list[str]) -> str | None:
    """Why a compile at the toolchain lines `lines` is not credited, or None: no toolchain
    (`toolchain -`: `$MOJO` is unset or names no mojo with a site-packages, `toolchain`), or no
    driver among its compiler's files (`DRIVER`)."""
    if 'toolchain -' in lines or not any(l.startswith('toolchain ') for l in lines):
        return ('it names no toolchain (`toolchain -`: $MOJO is unset or names no mojo with a '
                'site-packages)')
    if not any(l.startswith('compiler ') and l.split(' ')[1].endswith(DRIVER) for l in lines):
        return f'its toolchain has no driver ({DRIVER})'
    return None


def env_refused() -> str | None:
    """Why the environment refuses a compile, or None: a `MODULAR_` variable (the mojo launcher
    takes the driver's and the packages' paths from such variables over the venv's)."""
    names = sorted(k for k in os.environ if k.startswith('MODULAR_'))
    return f'the environment sets {", ".join(names)} (the driver\'s paths)' if names else None


def inputs(file: pathlib.Path, tools: list[str], shas: dict | None = None) -> list[str]:
    """The input lines of a compile of `file` at the toolchain lines `tools` (module docstring):
    the file's digest, each file `importable` names with its digest, the toolchain's lines; `shas`
    caching the files' digests by path within one step."""
    shas = {} if shas is None else shas

    def sha(q):
        if q not in shas:
            shas[q] = sha_of(q)
        return shas[q]
    return [f'test {file.name} {sha_of(file) if file.is_file() else "-"}'] + [
        f'import {q.relative_to(file.parent)} {sha(q)}'
        for q in importable(file.parent, file.name)] + tools


def ir_digests(out: pathlib.Path) -> dict[str, str]:
    """Each `.ll` file of directory `out` (the host file and the per-kernel files) and its
    digest."""
    return {q.name: sha_of(q) for q in sorted(out.glob('*.ll')) if q.is_file()}


def record(lines: list[str], ir: dict[str, str], extra: list[str] = ()) -> str:
    """The record's text (module docstring): the header (the digest of the input lines `lines`),
    `FORMAT`, the input lines, an `ir` line for each file of `ir` (name to digest), then `extra`."""
    body = '\n'.join(lines) + '\n'
    return (f'{HEAD}{hashlib.sha256(body.encode()).hexdigest()}\n{FORMAT}\n' + body +
            ''.join(f'{IR}{n} {d}\n' for n, d in ir.items()) + ''.join(l + '\n' for l in extra))


def body_of(text: str) -> list[str]:
    """A record's input lines (`INPUTS`)."""
    return [l for l in text.split('\n') if l.startswith(INPUTS)]


def ir_of(text: str) -> dict[str, str]:
    """A record's IR files and their digests (its `ir` lines)."""
    return dict(l[len(IR):].rsplit(' ', 1) for l in text.split('\n') if l.startswith(IR))


def copy_inputs(file: pathlib.Path, to: pathlib.Path) -> pathlib.Path:
    """Copies the test `file` and the files `importable` names into the empty directory `to`, at
    their paths relative to the file's directory (`cp --reflink=auto --parents`; no test file, none
    copied), makes the copy read-only (`chmod -R a-w`) and returns the copy of the test."""
    rel = [file.name] * file.is_file() + [str(q.relative_to(file.parent))
                                          for q in importable(file.parent, file.name)]
    if rel:
        subprocess.run(['cp', '--reflink=auto', '--parents', '-t', str(to.resolve())] + rel,
                       cwd=file.parent, check=True, capture_output=True)
    subprocess.run(['chmod', '-R', 'a-w', str(to)], check=True)
    return to / file.name


def drop_copy(d: pathlib.Path) -> None:
    """Removes a read-only copy of the inputs (`copy_inputs`): write permission back, then the
    tree."""
    if d.exists():
        subprocess.run(['chmod', '-R', 'u+w', str(d)], check=False)
        shutil.rmtree(d, ignore_errors=True)


def first_moved(old: list[str], new: list[str]) -> str:
    """The first line of `old` not in `new` and the first of `new` not in `old`, said."""
    gone = [l for l in old if l not in new]
    came = [l for l in new if l not in old]
    return ((f'recorded `{gone[0]}`' if gone else '') + ('; ' if gone and came else '') +
            (f'now `{came[0]}`' if came else '')) or 'reordered'


def unverified(src: pathlib.Path, dirs: dict[str, pathlib.Path],
               tools: dict | None = None) -> dict[str, str]:
    """Why each compile of `dirs` (a file's path under `src` to its output directory) is not
    credited, for those that are not (module docstring): its directory has no record
    (`SNAPSHOT`), a record of an earlier format (`FORMAT`), one that names no toolchain
    (`toolchain_refused`), one whose input lines are not the file's inputs now (its bytes under
    `src`, its directory, the recorded toolchain's files now, `tools` caching their lines by
    path), naming the first line that moved, or one whose IR files are not its directory's `.ll`
    files now."""
    tools, shas, bad = {} if tools is None else tools, {}, {}
    for p, d in sorted(dirs.items()):
        f = d / SNAPSHOT
        text = f.read_text() if f.is_file() else None
        if text is None:
            bad[p] = f'its compile has no record ({f}): unverified'
            continue
        if text.split('\n')[1:2] != [FORMAT]:
            bad[p] = (f'its record ({f}) is of an earlier format, with no compiler or IR digests '
                      '(a compile before them, or the legacy step\'s): unverified')
            continue
        old = body_of(text)
        if (why := toolchain_refused(old)):
            bad[p] = f'its record ({f}): {why}'
            continue
        t = next(l for l in old if l.startswith('toolchain '))[len('toolchain '):]
        if t not in tools:
            tools[t] = toolchain_lines(pathlib.Path(t))
        new = inputs(src / p, tools[t], shas)
        if old != new:
            bad[p] = f'compiled at other inputs ({first_moved(old, new)})'
        elif (ir := ir_of(text)) != (now := ir_digests(d)):
            moved = first_moved([f'{IR}{n} {x}' for n, x in ir.items()],
                                [f'{IR}{n} {x}' for n, x in now.items()])
            bad[p] = f'its IR files are not the bytes its compile emitted ({moved})'
    return bad


def snapshot_changed(src: pathlib.Path, dirs: dict[str, pathlib.Path],
                     tools: dict | None = None) -> str | None:
    """Why keep and the table refuse the compiles `dirs` (a file's path under `src` to its output
    directory), or None: the first file `unverified` names, with the count of the others:
    `compile it again`."""
    bad = unverified(src, dirs, tools)
    more = f' (and {len(bad) - 1} more files)' if len(bad) > 1 else ''
    return f'{min(bad)}: {bad[min(bad)]}{more}: compile it again' if bad else None


def compiles_changed(state: pathlib.Path, src: pathlib.Path, order_text: str) -> str | None:
    """Why a step refuses the state's compiles (module docstring; keep's check, which writes the
    kept rows), or None: no compile table, an order.tsv (`order_text`) with no `# read` line or a
    built file's compile of other bytes than order's or of none recorded (`compiled_changed`), a
    built file's record `snapshot_changed` refuses (its bytes under `src`)."""
    log = state / 'compile.tsv'
    if not log.is_file():
        return f'no compile table ({log}): compile the files'
    if (why := compiled_changed(state, order_text)[0]):
        return why
    return snapshot_changed(src, {c['path']: out_dir(state, c) for c in read_tsv(log)
                                  if built(c)})


def deps_changed(state: pathlib.Path, src: pathlib.Path, order_text: str) -> str | None:
    """The one check for a step that reads kept rows (the table and the witness call it; module
    docstring): `compiles_changed`, then a missing kept table, or a kept row whose source has no
    built row in compile.tsv or whose digest is no IR file's of that compile's record (`ir_of`),
    the first named with the count of the others: `run keep again`. None when there is none."""
    if (why := compiles_changed(state, src, order_text)):
        return why
    kept = state / 'kept.tsv'
    if not kept.is_file():
        return f'no kept table ({kept}): run keep'
    rows, bad = by_path(read_tsv(state / 'compile.tsv')), []
    for k in read_tsv(kept):
        rs = [c for c in rows.get(k['source'], []) if built(c)]
        if not rs:
            bad.append(f'kept.tsv\'s {k["file"]}: its source {k["source"]} has no built row in '
                       'compile.tsv')
            continue
        f = out_dir(state, rs[-1]) / SNAPSHOT
        if k['sha256'] not in (ir_of(f.read_text()) if f.is_file() else {}).values():
            bad.append(f'kept.tsv\'s {k["file"]}: its digest {k["sha256"]} is no IR file\'s of '
                       f'its source\'s compile ({f})')
    more = f' (and {len(bad) - 1} more rows)' if len(bad) > 1 else ''
    return f'{bad[0]}{more}: run keep again' if bad else None


def reproduction(old: pathlib.Path, new: pathlib.Path) -> list[str]:
    """The record's lines comparing a built compile's IR files (directory `old`, the compile it
    replaces) with the new compile's (`new`): `# reproduces <old>: N of M IR files byte-identical`
    then `reproduced <file> <old digest> <new digest>` for each `.ll` file of either (`-` for
    none)."""
    a, b = ir_digests(old), ir_digests(new)
    names = sorted(set(a) | set(b))
    same = sum(a.get(n) == b.get(n) for n in names)
    return [f'# reproduces {old.parent.name}/{old.name}: {same} of {len(names)} IR files '
            'byte-identical'] + [f'{REPRODUCED}{n} {a.get(n, "-")} {b.get(n, "-")}' for n in names]
