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

**The executable** (`mojo_refused`, `launcher_files`): mojoc.sh runs `"$MOJO"` after `cd` into
the output directory (tools/mojoc.sh:9, :11), so the step refuses a relative `$MOJO` and one that
does not resolve to the file its venv's `bin/mojo` resolves to (another launcher, in the same `bin`
directory or not, is refused rather than named and hashed: what an arbitrary launcher runs is not
read, while the venv's is). The venv's `bin/mojo` is a Python script: its first line names the
interpreter (`<venv>/bin/python3`, a link to the base interpreter), and it runs `from
mojo._entrypoints import exec_mojo`; `exec_mojo` (`mojo/_entrypoints.py`) runs `os.execve` on
`MODULAR_MOJO_MAX_DRIVER_PATH`, which `mojo/run.py` defaults to `bin/mojo` under
`mojo/_package_root.py`'s root, site-packages' `modular` (the driver, `DRIVER`), the environment
overriding it (a `MODULAR_` variable refuses the compile). The record holds the launcher's
resolved path and digest (`launcher`), the interpreter's (`interpreter`) and those of the modules
of the `mojo` package the script imports and those import in turn (`entry`), read from the script
and the modules, with the site's `.pth` files; a script launcher with no entry module, a missing
one or an interpreter found through `env` is refused (`toolchain_refused`). Those modules are the
ones the interpreter imports only if it is the venv's: the interpreter takes its prefix, and so
its site-packages, from the path it is run by, the script's first line as written, not from the
file that path resolves to (`site.venv` of the standard library: `sys.prefix` is the directory
above the one `sys.executable` is named in, when a `pyvenv.cfg` is in either; the venv's
`bin/python3` is a link to the base interpreter outside the venv). So the step refuses
(`toolchain_refused`) a script launcher whose first line names an interpreter that is not a file
of the venv's own `bin` directory, as written (`shebang_lines`: a venv copied from another
without its launcher rewritten names the other venv's interpreter, which imports the other venv's
modules), and one whose venv has no `pyvenv.cfg` (its interpreter is then the base's, with the
base's site-packages); the venv's `pyvenv.cfg`, and one in its `bin` directory, which the
interpreter reads first, are `compiler` lines; and one whose first line passes the interpreter
an option (`-E`, `-I` or `-P` and the rest: the system passes it before the script, and it changes
where the interpreter imports from or whether it reads a bytecode cache; the real launcher's line
has none). Then the interpreter is asked (`site_lines`, `site_answer`): run as the launcher's
first line names it, in the compile's environment (`compile_env`: no `PYTHON` variable but the
two that make it read no bytecode cache), it names its mode (`MODE`: its flags, its bytecode cache
prefix, a `sitecustomize` module run at its start) and the file and loader it would import each
entry module by as it runs the launcher; another mode than the compile's (a `mode` line), a
module it would import from another file (a directory before the site-packages on its path, a
`.pth` file's, another site-packages of the venv, a regular `mojo` package elsewhere on its path
over the venv's namespace package, a sourceless `.pyc` or a zip archive: a `site` line) or by
another loader than the source loader (a `loader` line), or no answer, refuses the compile: an
origin other than a source file is refused, not hashed. The
site-packages recorded is the one the interpreter imports from: of a venv with several (`sites_of`:
the tree of another Python version kept beside its own), the first on the interpreter's path
(`toolchain`). With those, the files the interpreter imports from the `mojo` package, as it
resolves them, and the driver `exec_mojo` runs are the ones under the venv the record hashes.

**Immutable inputs** (`compile_one`, safe_sweep.py): the step hashes the inputs (`inputs`: the
test file, each file its imports can name, `importable`, and the toolchain, `toolchain_lines`)
before the compile; copies the test file and those files into a directory of the state
(`compile-inputs.*`, `copy_inputs`: `cp --reflink=auto`, a reflink copy where the filesystem has
them) and makes the copy read-only; hashes the copy (it must be the inputs hashed before); compiles
the copy (its directory is the `-I` directory); and hashes the copy, the files it was copied from,
the copy of the test that mojoc.sh compiled and the toolchain again after each attempt. A
difference refuses the compile (`inputs changed during the compile`: no row is written), and so
does an attempt that built with no copy of the test in its output directory (`no source copy`:
mojoc.sh's `cp "$SRC" "$OUT/"`, tools/mojoc.sh:9). The compiler's packages and files are not
copied: they are hashed before and after each attempt.

**The record** (`record`, written by `compile_one` as `compile.deps` beside each attempt's
outputs): the header `# compile snapshot <digest>` (the SHA-256 of the input lines), the format line
(`FORMAT`), the input lines `test <name> <sha256>` (the bytes compiled), `import <path> <sha256>`
for each file an import of the test can name (the path relative to its directory), `toolchain
<site-packages>` with `dist <name>` for each of its `mojo*` and `max*` distributions, `lib <path>
<sha256>` for each file of its `modular/lib/mojo/`, `launcher`, `interpreter` and `entry <path>
<sha256>` for the files the launcher runs (`launcher_files`), and `compiler <path> <sha256>` for
each other file of the compiler (`compiler_files`: the venv's `pyvenv.cfg`, the other files of
the `mojo` package, and every file of `modular/bin/` and of `modular/lib/` outside
`modular/lib/mojo/`: the driver `modular/bin/mojo`, the shared libraries it links (`ldd`:
libLLVMSupport, libLLVM, libMLIR, libMDriverCompilation, libAsyncRTRuntimeGlobals,
libMSupportGlobals, libclangBasic) and those it can load as it runs; paths relative to the venv,
absolute outside it), `mode <items>` when the interpreter runs in another mode than the
compile's, `site <module> <file or ->` or `site - <why>` when it would import an entry module
from another file or gave no answer, `loader <module> <class> <file>` when by another loader than
the source loader (`site_lines`), and `shebang <interpreter>` when the launcher names one outside
its venv's `bin` or `shebang <line>` when its first line passes an option (`shebang_lines`); each
is a line of a refused toolchain only, so a verified record has none; then
`source <sha256>`, the copy of the test mojoc.sh compiled (`-` for none,
which a failed attempt may leave), `ir <file> <sha256>` for each `.ll` file the attempt left in its
directory (the host file and every per-kernel file), and, for a compile that replaced a built one
(`reproduction`), the comparison of the two compiles' IR files. A record names a toolchain whose
launcher is read or it is refused (`toolchain_refused`: `toolchain -`, no launcher, a script
launcher not read, no driver, or a `shebang`, `mode`, `loader` or `site` line).

**What a verified record establishes**, and what it does not: that the bytes the compile read from
the test tree are those of its `test` and `import` lines (the compile read a read-only copy hashed
before and after it), that the compiler's packages and files were those of its `lib` and
`compiler` lines before and after each attempt, and that the IR files in its directory are the
bytes that attempt emitted (`ir`), from the copy of the test mojoc.sh made (`source`); and that the
launcher's interpreter, run as the launcher runs it in the compile's environment, imports each
entry module from the file of its `entry` line, under the recorded site-packages, by the
source loader, in the compile's mode (`site_lines`, asked as the record is taken and again by
each check, which takes the lines again), so from that file's source, not a bytecode cache
(`compile_env`, `MODE`). It does not establish what the compiler did
with them: the compiler (the launcher, the driver, its libraries and its packages, named by
digest) is trusted to compile what it read, and the interpreter's standard library (its `site`,
`importlib` and `encodings` modules, read from its prefix outside the venv), the system libraries
loaded from outside the venv (libpython, libc, libstdc++, libm) and the environment are not
recorded (a `MODULAR_` variable, which the launcher would let move the driver's paths, refuses the
compile: `env_refused`; a `PYTHON` variable is cleared: `compile_env`).

**`snapshot_changed`** takes each built file's inputs again now, from its test's directory and the
recorded toolchain, and refuses (`compile it again`, naming the file and the first line that moved)
a compile with no record, a record of an earlier format (format 2, with no launcher or source
copy digests, and before it no compiler or IR digests: a record of the legacy step or of a compile
before this format, unverified until the step compiles it again), one that names no toolchain or
whose launcher is not read, a built compile's whose source copy is not its test's bytes, one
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
import ast
import hashlib
import json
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
FORMAT = ('# format 3: the inputs hashed before and after the compile, which read a read-only copy '
          'of the test tree; the launcher $MOJO resolves to, its interpreter and entry modules, '
          'the compiler\'s files, the source copy mojoc.sh compiled and the emitted IR files with '
          'their digests')
INPUTS = ('test ', 'import ', 'toolchain ', 'dist ', 'lib ', 'launcher ', 'interpreter ', 'entry ',
          'compiler ', 'site ', 'shebang ', 'mode ', 'loader ')
SHEBANG = 'shebang '
SITE = 'site '
LOADER = 'loader '
SOURCE = 'source '
IR = 'ir '
REPRODUCED = 'reproduced '
COPY = 'compile-inputs.'
IMPORTABLE = ('.mojo', '.\N{FIRE}', '.mojopkg', '.mojoc')
DRIVER = 'site-packages/modular/bin/mojo'


class Refused(Exception):
    """A compile the step does not credit, raised by `compile_one` before it writes a record: no
    toolchain (`toolchain_refused`), a `$MOJO` that is relative or another launcher
    (`mojo_refused`), a `MODULAR_` variable (`env_refused`), inputs that changed during the
    compile, or a built attempt with no source copy; its message says which. The step writes no
    row of the file."""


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


def venv_path(site: pathlib.Path, q: pathlib.Path) -> str:
    """File `q`'s path in a record of the toolchain at `site`: relative to the venv
    (`<venv>/lib/python3.*/site-packages` is `site`, or the directory the venv resolves to, for a
    resolved `q`) when it is under it, absolute when not."""
    for venv in (site.parents[2], pathlib.Path(os.path.realpath(site.parents[2]))):
        if venv in q.parents:
            return str(q.relative_to(venv))
    return str(q)


def mojo_refused() -> str | None:
    """Why `$MOJO` refuses a compile, or None (None too when it is unset, which
    `toolchain_refused` refuses): a relative path (mojoc.sh `cd`s into the output directory before
    it runs `"$MOJO"`, so a relative one names a file there, not the one the step hashed), or a
    path that does not resolve to the file its venv's `bin/mojo` resolves to (another launcher,
    in the same `bin` directory or elsewhere: what it runs is not read, `launcher_files`)."""
    m = os.environ.get('MOJO')
    if not m:
        return None
    if not os.path.isabs(m):
        return (f'$MOJO ({m}) is a relative path (mojoc.sh runs it from the output directory, so '
                'it names another file there)')
    own = pathlib.Path(m).parent.parent / 'bin' / 'mojo'
    if os.path.realpath(m) != os.path.realpath(own):
        return (f'$MOJO ({m}, resolved {os.path.realpath(m)}) is not its venv\'s bin/mojo ({own}, '
                f'resolved {os.path.realpath(own)}): another launcher, whose program is not read')
    return None


def module_files(tree: ast.AST, pkg: str) -> list[str]:
    """The modules of site-packages' `mojo` package that the parsed module `tree` imports (an
    `import mojo.x` or `from mojo.x import y`, and in a module of package `pkg` a relative
    `from .x import y` or `from . import x`), as dotted names; standard library and other
    packages' imports are not followed."""
    names = []
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            names += [a.name for a in n.names if a.name.split('.')[0] == 'mojo']
        elif isinstance(n, ast.ImportFrom):
            up = pkg.split('.')[:len(pkg.split('.')) - (n.level - 1)] if n.level else []
            base = '.'.join(up + ([n.module] if n.module else []))
            if base.split('.')[0] != 'mojo':
                continue
            names += [base] if n.module else [f'{base}.{a.name}' for a in n.names]
    return names


def first_line(f: pathlib.Path) -> str | None:
    """The first line of file `f` after its `#!`, stripped (the interpreter path and what follows
    it, as written), None for a file that is no script."""
    head = f.read_bytes()
    if not head.startswith(b'#!'):
        return None
    return head[2:].split(b'\n', 1)[0].decode(errors='replace').strip()


def shebang(f: pathlib.Path) -> str | None:
    """The interpreter path the first line of file `f` names, as written (`#!<path> <args>`, not
    resolved), `''` for a `#!` line that names none, None for a file that is no script."""
    line = first_line(f)
    return None if line is None else (line.split() or [''])[0]


def shebang_lines(site: pathlib.Path) -> list[str]:
    """The record's `shebang` line of the toolchain at `site` when the launcher (the file the
    venv's `bin/mojo` resolves to, `launcher_files`) is a script whose first line passes its
    interpreter an argument (`shebang <the line after #!>`: an option such as `-E`, `-I`, `-P`,
    `-B`, `-s`, `-S` or `-X`, which the system passes the interpreter before the script, changes
    where it imports from and whether it reads a bytecode cache, `compile_env`; the launcher's
    real first line has none), or whose interpreter path, as its first line writes it (`shebang`),
    is not a file of the venv's own `bin` directory (`shebang <path>`: an absolute path whose
    directory is `<venv>/bin`, compared as written: a `..` or a link in it is not followed); none
    otherwise. The interpreter takes its prefix from that path, not from the file it resolves to
    (the standard library's `site.venv`: `sys.prefix` is the directory above the one
    `sys.executable` is named in, when a `pyvenv.cfg` is in either), so one named in another
    venv's `bin` imports that venv's site-packages, not the modules the record hashes
    (`toolchain_refused` refuses either line)."""
    venv = site.parents[2]
    f = venv / 'bin' / 'mojo'
    if not f.is_file():
        return []
    line = first_line(pathlib.Path(os.path.realpath(f)))
    written = (line.split() or [''])[0] if line is not None else None
    if not written:
        return []
    p = pathlib.Path(written)
    own = p.is_absolute() and p.parent == venv / 'bin'
    return [] if own and line == written else [f'{SHEBANG}{line if own else written}']


def compile_env() -> dict[str, str]:
    """The environment a compile runs in (`run_compile`, sweep_proc.py) and the launcher's
    interpreter is asked in (`site_answer`): the step's own without any variable whose name starts
    with `PYTHON`, then `PYTHONDONTWRITEBYTECODE=1` and `PYTHONPYCACHEPREFIX=/dev/null`. The
    interpreter reads such variables as it starts: `PYTHONPATH` puts directories before its
    site-packages, `PYTHONHOME` and `PYTHONPLATLIBDIR` move its prefix and library directory,
    `PYTHONUSERBASE` its user site, `PYTHONSTARTUP`, `PYTHONSAFEPATH`, `PYTHONNOUSERSITE` and the
    others change what it runs or imports; so the modules the launcher imports could be other than
    the files its record hashes. They are cleared, not refused: the box's own environment sets one
    (`PYTHONDONTWRITEBYTECODE`), which would refuse every compile. The two set make the interpreter
    compile each module it imports from its source, the file the record hashes: it reads no bytecode
    cache (a `__pycache__` file, which the record does not hash, is used while its source's size and
    time match), since no file exists under `/dev/null`, and writes none. They do so only in the
    interpreter's own mode, which the launcher's first line may change (an option: `-E` and `-I`
    make it ignore every `PYTHON` variable, so it reads a `__pycache__` file again; `shebang_lines`
    refuses any option) and its start may change (a `.pth` import line or a `sitecustomize`
    module can set `sys.pycache_prefix`): so the interpreter is asked for its mode as it runs
    (`QUERY`, `MODE`, `site_lines`)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith('PYTHON')}
    return env | {'PYTHONDONTWRITEBYTECODE': '1', 'PYTHONPYCACHEPREFIX': os.devnull}


# The mode the interpreter runs the launcher in, in the compile's environment (`compile_env`) with
# no option on the launcher's first line: the `sys.flags` that move where it imports from or
# whether it reads or writes a bytecode cache, each 0 (the environment read, the script's
# directory first on the path, the user site's rule the interpreter's own) but
# `dont_write_bytecode` 1 (from `PYTHONDONTWRITEBYTECODE`); `sys.pycache_prefix` the null device
# (from `PYTHONPYCACHEPREFIX`: no bytecode cache is read); and no `sitecustomize` or
# `usercustomize` module run at its start (what such a module runs is not read: it is refused,
# not hashed)
MODE = {'ignore_environment': 0, 'isolated': 0, 'safe_path': 0, 'no_user_site': 0,
        'dont_write_bytecode': 1, 'pycache_prefix': os.devnull, 'customize': []}
MODE_LINE = 'mode '


# The loader that compiles a module from its source file (`importlib.machinery.SourceFileLoader`):
# an entry module the interpreter would load by any other (a sourceless `.pyc`, a zip's, a frozen
# or built-in module, an extension, a finder's own, a class of that name defined elsewhere or a
# subclass of it) is refused, not hashed (`site_lines`); the question compares the loader's class
# with it by identity, in the interpreter (`QUERY`), not by its name
SOURCE_LOADER = 'importlib.machinery.SourceFileLoader'


# The question `site_answer` asks an interpreter, as one JSON line: its `sys.path` as it runs the
# script `argv[1]`, each module named after it as `[the file it would be imported from, the
# loader's class (its module and qualified name), whether that class is the interpreter's own
# `importlib.machinery.SourceFileLoader` (`is`)]` (`importlib.util.find_spec`, which imports the
# packages above a module, not the module) and its mode (`MODE`'s keys). The path's first entry
# is set to the script's directory, links resolved: the entry a script's run has (the standard library's documentation of
# `sys.path`: "python script.py: prepend the script's directory. If it's a symbolic link, resolve
# symbolic links"), where `-c` has the current directory; that is what the interpreter does unless
# it runs in safe-path or isolated mode (then it prepends nothing), which `site_lines` refuses
# from the mode (the self-test runs a script through a linked directory and compares)
QUERY = ('import importlib.machinery, importlib.util, json, os, sys\n'
         'sys.path[0] = os.path.dirname(os.path.realpath(sys.argv[1]))\n'
         'def origin(n):\n'
         '    try:\n'
         '        s = importlib.util.find_spec(n)\n'
         '    except Exception:\n'
         '        return [None, None, False]\n'
         '    if s is None:\n'
         '        return [None, None, False]\n'
         '    c = type(s.loader)\n'
         '    return [s.origin if s.has_location else None, '
         'f\'{getattr(c, "__module__", None)}.{getattr(c, "__qualname__", None)}\', '
         'c is importlib.machinery.SourceFileLoader]\n'
         'mode = {k: int(getattr(sys.flags, k, 0)) for k in (\'ignore_environment\', '
         '\'isolated\', \'safe_path\', \'no_user_site\', \'dont_write_bytecode\')}\n'
         'mode[\'pycache_prefix\'] = sys.pycache_prefix\n'
         'mode[\'customize\'] = [m for m in (\'sitecustomize\', \'usercustomize\') '
         'if m in sys.modules]\n'
         'print(json.dumps([sys.path, {n: origin(n) for n in sys.argv[2:]}, mode]))\n')


def site_answer(launcher: pathlib.Path,
                names: list[str]) -> tuple[list[str], dict[str, list], dict] | str:
    """What the interpreter of the script `launcher` imports from, asked as the script runs it:
    the interpreter its first line names, as written (`shebang`; the interpreter takes its venv
    from that path), with the rest of that line as one argument when there is one (as the system
    passes it; `shebang_lines` refuses such a launcher), in the compile's environment
    (`compile_env`: no `PYTHON` variable but two), with `-c` and the question `QUERY`, for at most
    30 s (it opens no port and reads no network): its `sys.path` as it runs `launcher`, for each
    module of `names` the file it imports it from, its loader's class (None for none) and whether
    that class is the source loader itself (`SOURCE_LOADER`, compared by identity), and its mode
    (`MODE`'s keys). A string says why there is no answer (the interpreter did not run,
    failed or printed no answer)."""
    line = first_line(launcher) or ''
    written = (line.split() or [''])[0]
    rest = line[len(written):].strip()
    try:
        p = subprocess.run([written] + ([rest] if rest else []) + ['-c', QUERY, str(launcher)] +
                           names, capture_output=True, text=True, timeout=30, env=compile_env())
    except (OSError, subprocess.TimeoutExpired) as e:
        return f'{written} did not run ({type(e).__name__})'
    out = p.stdout.strip().split('\n')[-1] if p.stdout.strip() else ''
    try:
        path, origins, mode = json.loads(out) if p.returncode == 0 else (None, None, None)
    except (TypeError, ValueError):
        path = origins = mode = None
    if not isinstance(path, list) or not isinstance(origins, dict) or not isinstance(mode, dict):
        return f'{written} gave no answer (exit {p.returncode})'
    return path, origins, mode


def module_name(site: pathlib.Path, q: pathlib.Path) -> str:
    """The dotted name of the module of file `q` under `site` (`mojo/run.py`: `mojo.run`;
    `mojo/__init__.py`: `mojo`)."""
    parts = q.relative_to(site).with_suffix('').parts
    return '.'.join(parts[:-1] if parts[-1] == '__init__' else parts)


def mode_said(mode: dict) -> str:
    """The items of an interpreter's mode (`site_answer`) that are not the compile's own (`MODE`),
    as `<key>=<value>` each (a key missing from the answer as `None`), in `MODE`'s order."""
    return ' '.join(f'{k}={json.dumps(mode.get(k))}' for k in MODE if mode.get(k) != MODE[k])


def site_lines(site: pathlib.Path) -> list[str]:
    """The record's `mode`, `site` or `loader` line of the toolchain at `site`, asked of the
    launcher's interpreter as the launcher runs it, in the compile's environment (`site_answer`):
    `mode <items>` when it runs in another mode than the compile's own (`MODE`, `mode_said`: a
    flag that makes it ignore the environment or skip the script's directory, a bytecode cache
    prefix other than the null device, which a `.pth` import line can set, a `sitecustomize` or
    `usercustomize` module run at its start); else, for the first entry module the record hashes
    (`launcher_files`: the modules of the `mojo` package the launcher imports, read from the files
    under `site`) that it would not import from that file's source, `site <module> <the file it
    imports it from, or ->` when it is another file (a directory before `site` in its `sys.path`,
    another site-packages of the venv, a regular `mojo` package elsewhere on its path over the
    venv's namespace package, a `.pth` file's path, a sourceless `.pyc`, a zip archive; `-` for a
    frozen or built-in module, which has no file) and `loader <module> <loader's class> <file>`
    when it is that file by another loader than the source loader (`SOURCE_LOADER`, the class
    itself, not one of its name or a subclass: a finder a `.pth` import line installs); `site -
    <why>` for no answer. None when each is the file
    recorded, loaded from its source, in the compile's mode, and none for a launcher that is no
    script, imports no entry module or has a `shebang` line (`shebang_lines`, which refuses it).
    `toolchain_refused` refuses each line."""
    f = site.parents[2] / 'bin' / 'mojo'
    if not f.is_file() or shebang_lines(site):
        return []
    launcher = pathlib.Path(os.path.realpath(f))
    mods = [(module_name(site, q), q) for k, q in launcher_files(site)
            if k == 'entry' and q.suffix == '.py']
    if not shebang(launcher) or not mods:
        return []
    if isinstance(ans := site_answer(launcher, [n for n, _ in mods]), str):
        return [f'{SITE}- {ans}']
    if (said := mode_said(ans[2])):
        return [f'{MODE_LINE}{said}']
    for n, q in mods:
        got = ans[1].get(n)
        got, loader, same = got if isinstance(got, list) and len(got) == 3 else (None,) * 3
        if not isinstance(got, str) or os.path.realpath(got) != os.path.realpath(q):
            return [f'{SITE}{n} {got if isinstance(got, str) else "-"}']
        if same is not True:
            return [f'{LOADER}{n} {"".join(str(loader).split())} {got}']
    return []


def launcher_files(site: pathlib.Path) -> list[tuple[str, pathlib.Path]]:
    """What runs when mojoc.sh runs the venv's `bin/mojo` (`mojo_refused` makes `$MOJO` that
    file), read from the files: `launcher`, the file `bin/mojo` resolves to; when it is a script
    (a first line `#!<interpreter>`), `interpreter`, the file its interpreter resolves to, and
    `entry`, each module of site-packages' `mojo` package that the script imports and, from those,
    every module of the package each imports in turn (`module_files`) and each package's
    `__init__.py` above them, a missing module at its path in the package; and `entry` for each
    `.pth` file of site-packages (the interpreter runs their import lines as it starts). The venv's
    own launcher is `from mojo._entrypoints import exec_mojo`, whose `exec_mojo` runs `os.execve` on
    the driver `modular/bin/mojo` (the default of `MODULAR_MOJO_MAX_DRIVER_PATH` in `mojo/run.py`,
    under `mojo/_package_root.py`'s root, site-packages' `modular`, a `compiler` line), so its entry
    modules are `mojo/_entrypoints.py`, `mojo/_package_root.py` and `mojo/run.py`; that the
    interpreter imports each from these files is asked of it (`site_lines`). The interpreter's
    standard library and the libraries it links are not read."""
    venv, out = site.parents[2], []
    f = venv / 'bin' / 'mojo'
    if not f.is_file():
        return out
    f = pathlib.Path(os.path.realpath(f))
    out.append(('launcher', f))
    head = f.read_bytes()
    if (written := shebang(f)) is not None:
        out.append(('interpreter', pathlib.Path(os.path.realpath(written)) if written
                    else pathlib.Path('-')))
        try:
            todo = module_files(ast.parse(head.decode()), '')
        except (SyntaxError, ValueError):
            todo = []
        seen = set()
        while todo:
            name = todo.pop(0)
            if name in seen:
                continue
            seen.add(name)
            # importing a module runs each package above it (its `__init__.py`, when it has one)
            parts = name.split('.')
            todo += ['.'.join(parts[:i]) for i in range(1, len(parts))
                     if (site.joinpath(*parts[:i]) / '__init__.py').is_file()]
            mod = site / (name.replace('.', '/') + '.py')
            init = site / name.replace('.', '/') / '__init__.py'
            q = init if init.is_file() else mod
            out.append(('entry', q))
            if q.is_file():
                try:
                    tree = ast.parse(q.read_bytes().decode())
                except (SyntaxError, ValueError):
                    continue
                todo += module_files(tree, name if q == init else name.rsplit('.', 1)[0])
    return out + [('entry', q) for q in sorted(site.glob('*.pth')) if q.is_file()]


def sites_of(venv: pathlib.Path) -> list[pathlib.Path]:
    """The venv's site-packages directories: each `lib/python3*/site-packages`, then each
    `lib64/python3*/site-packages` that is no other one (a venv's `lib64` is often a link to
    `lib`), sorted."""
    out, seen = [], set()
    for d in ('lib', 'lib64'):
        for q in sorted(venv.glob(f'{d}/python3*/site-packages')):
            if os.path.realpath(q) not in seen:
                seen.add(os.path.realpath(q))
                out.append(q)
    return out


def toolchain() -> pathlib.Path | None:
    """The site-packages directory of the mojo that `$MOJO` names (`<venv>/bin/mojo`): the venv's
    only one (`sites_of`), or, when it has several (a venv that kept the tree of another Python
    version), the first entry of the launcher's interpreter's `sys.path` that is one of them
    (`site_answer`; the first of them when the interpreter gives no answer or names none:
    `site_lines` then refuses it); None when `$MOJO` is unset or names none. mojoc.sh's own
    default is never read: with `$MOJO` unset the compile is refused (`toolchain -`), so a
    compile never runs at a toolchain the environment did not name."""
    m = os.environ.get('MOJO')
    if not m:
        return None
    venv = pathlib.Path(m).absolute().parent.parent
    sites = sites_of(venv)
    f = venv / 'bin' / 'mojo'
    if len(sites) > 1 and f.is_file() and shebang(launcher := pathlib.Path(os.path.realpath(f))):
        if not isinstance(ans := site_answer(launcher, []), str):
            by_real = {os.path.realpath(q): q for q in sites}
            return next((by_real[os.path.realpath(e)] for e in ans[0]
                         if os.path.realpath(e) in by_real), sites[0])
    return sites[0] if sites else None


def compiler_files(site: pathlib.Path) -> list[pathlib.Path]:
    """The compiler's files of the toolchain at `site` (module docstring): the files
    `launcher_files` reads (the file the venv's `bin/mojo` resolves to, its interpreter, its entry
    modules), the venv's `pyvenv.cfg` and a `pyvenv.cfg` in its `bin` directory when it has one
    (the interpreter reads the one in the directory it is named in when there is one, else the
    venv's: it makes the venv its prefix, `shebang_lines`, and says whether the base's
    site-packages follow the venv's), the other files of site-packages' `mojo` package (no
    `__pycache__`), and every file of `modular/bin/` and of `modular/lib/` outside
    `modular/lib/mojo/` (the packages, the `lib` lines); the launcher's files first, in
    `launcher_files`' order, then the others sorted."""
    venv, mod = site.parents[2], site / 'modular'
    first = [q for _, q in launcher_files(site)]
    seen = {os.path.realpath(q) for q in first}
    fs = [venv / 'pyvenv.cfg', venv / 'bin' / 'pyvenv.cfg'] + list((site / 'mojo').rglob('*')) + (
        list((mod / 'bin').rglob('*'))) + [q for q in (mod / 'lib').rglob('*')
                                           if (mod / 'lib' / 'mojo') not in q.parents]
    return first + sorted(q for q in fs if q.is_file() and '__pycache__' not in q.parts
                          and os.path.realpath(q) not in seen)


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
    kinds = {q: k for k, q in launcher_files(site)}
    return lines + [f'{kinds.get(q, "compiler")} {venv_path(site, q)} '
                    f'{sha_of(q) if q.is_file() else "-"}' for q in compiler_files(site)] + (
        site_lines(site) + shebang_lines(site))


def toolchain_refused(lines: list[str]) -> str | None:
    """Why a compile at the toolchain lines `lines` is not credited, or None: no toolchain
    (`toolchain -`: `$MOJO` is unset or names no mojo with a site-packages, `toolchain`), no
    `launcher` line (the venv has no `bin/mojo`), a script launcher whose interpreter is missing
    or is `env` (which finds the program on `PATH`), one that imports no module of the `mojo`
    package (what it runs is not read: `launcher_files`), an entry module missing (`-`), or no
    driver among its compiler's files (`DRIVER`); and a script launcher whose interpreter, as its
    first line writes it, is not a file of the venv's `bin` directory (a `shebang` line,
    `shebang_lines`: that interpreter imports another venv's site-packages than the one recorded)
    or whose first line passes it an option (a `shebang` line with the whole line), or whose venv
    has no `pyvenv.cfg` (no `compiler pyvenv.cfg` line: the interpreter is then no venv's and
    imports its base's site-packages); last, a `mode`, `loader` or `site` line (`site_lines`: the
    interpreter, asked, runs in another mode than the compile's, would load an entry module by
    another loader than its source's, or from another file than the one recorded, or gave no
    answer)."""
    if 'toolchain -' in lines or not any(l.startswith('toolchain ') for l in lines):
        return ('it names no toolchain (`toolchain -`: $MOJO is unset or names no mojo with a '
                'site-packages)')
    if not any(l.startswith('launcher ') for l in lines):
        return 'its toolchain has no launcher (the venv\'s bin/mojo)'
    interp = [l for l in lines if l.startswith('interpreter ')]
    if interp and (interp[0].endswith(' -') or interp[0].split(' ')[1].endswith('/env')):
        return f'its launcher\'s interpreter is missing or found on PATH (`{interp[0]}`)'
    entry = [l for l in lines if l.startswith('entry ') and not l.split(' ')[1].endswith('.pth')]
    if interp and not entry:
        return ('its launcher is a script that imports no module of the mojo package (what it '
                'runs is not read)')
    if (gone := [l for l in entry if l.endswith(' -')]):
        return f'its launcher\'s entry module is missing (`{gone[0]}`)'
    venv = pathlib.Path(next(l for l in lines if l.startswith('toolchain '))[10:]).parents[2]
    if (sb := [l[len(SHEBANG):] for l in lines if l.startswith(SHEBANG)]) and len(sb[0].split()) > 1:
        return (f'its launcher\'s first line passes its interpreter an argument (`#!{sb[0]}`): '
                'an option changes where the interpreter imports from or whether it reads a '
                'bytecode cache, so the modules it runs need not be the files recorded')
    if sb:
        return (f'its launcher\'s first line names the interpreter {sb[0]}, not a '
                f'file of its venv\'s bin directory ({venv / "bin"}): that interpreter imports the '
                'site-packages of the venv it is named in, not the modules recorded')
    if interp and not any(l.startswith('compiler pyvenv.cfg ') for l in lines):
        return (f'its venv has no pyvenv.cfg ({venv / "pyvenv.cfg"}): its launcher\'s '
                'interpreter would import its base\'s site-packages, not the modules recorded')
    if not any(l.startswith('compiler ') and l.split(' ')[1].endswith(DRIVER) for l in lines):
        return f'its toolchain has no driver ({DRIVER})'
    if (md := [l[len(MODE_LINE):] for l in lines if l.startswith(MODE_LINE)]):
        return (f'its launcher\'s interpreter runs in another mode than the compile\'s own '
                f'({md[0]}): the files it imports, or whether it reads a bytecode cache, are '
                'not the ones the record establishes')
    if (ld := [l[len(LOADER):] for l in lines if l.startswith(LOADER)]):
        mod, cls, got = ld[0].split(' ', 2)
        return (f'its launcher\'s interpreter loads {mod} from {got} by {cls}, not by '
                f'{SOURCE_LOADER} itself (what that loader runs is not the file\'s source)')
    if (st := [l[len(SITE):] for l in lines if l.startswith(SITE)]):
        mod, got = st[0].split(' ', 1)
        site = next(l for l in lines if l.startswith('toolchain '))[10:]
        return (f'its launcher\'s interpreter gave no answer to where it imports its modules '
                f'from ({got})' if mod == '-' else
                f'its launcher\'s interpreter imports {mod} from {got}, not from {site}, whose '
                'file the record hashes (its effective import path is not the recorded '
                'site-packages)')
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


def record(lines: list[str], ir: dict[str, str], extra: list[str] = (),
           source: str | None = None) -> str:
    """The record's text (module docstring): the header (the digest of the input lines `lines`),
    `FORMAT`, the input lines, the `source` line (the digest of the copy of the test mojoc.sh
    compiled, `-` for none; `source` None gives the `test` line's digest, a built compile's, as
    the self-test's records take it), an `ir` line for each file of `ir` (name to digest), then
    `extra`."""
    body = '\n'.join(lines) + '\n'
    source = lines[0].rsplit(' ', 1)[1] if source is None else source
    return (f'{HEAD}{hashlib.sha256(body.encode()).hexdigest()}\n{FORMAT}\n' + body +
            f'{SOURCE}{source}\n' + ''.join(f'{IR}{n} {d}\n' for n, d in ir.items()) +
            ''.join(l + '\n' for l in extra))


def body_of(text: str) -> list[str]:
    """A record's input lines (`INPUTS`)."""
    return [l for l in text.split('\n') if l.startswith(INPUTS)]


def source_of(text: str) -> str | None:
    """A record's `source` digest (the copy of the test mojoc.sh compiled), None for no line."""
    return next((l[len(SOURCE):] for l in text.split('\n') if l.startswith(SOURCE)), None)


def ir_of(text: str) -> dict[str, str]:
    """A record's IR files and their digests (its `ir` lines)."""
    return dict(l[len(IR):].rsplit(' ', 1) for l in text.split('\n') if l.startswith(IR))


def copy_inputs(file: pathlib.Path, to: pathlib.Path) -> pathlib.Path:
    """Copies the test `file` (a file: `compile_one` refuses a missing one) and the files
    `importable` names into the empty directory `to`, at their paths relative to the file's
    directory (`cp --reflink=auto --parents`), makes the copy read-only (`chmod -R a-w`) and
    returns the copy of the test."""
    rel = [file.name] + [str(q.relative_to(file.parent))
                         for q in importable(file.parent, file.name)]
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
               tools: dict | None = None, failed: set = frozenset()) -> dict[str, str]:
    """Why each compile of `dirs` (a file's path under `src` to its output directory) is not
    credited, for those that are not (module docstring): its directory has no record
    (`SNAPSHOT`), a record of an earlier format (`FORMAT`: format 2 and before), one that names no
    toolchain or whose launcher is not read (`toolchain_refused`), one of a compile that built
    (a path not in `failed`) whose `source` line is not its `test` line's digest (no source copy,
    `-`, or another), one whose input lines are not the file's inputs now (its bytes under `src`,
    its directory, the recorded toolchain's files now, `tools` caching their lines by path),
    naming the first line that moved, or one whose IR files are not its directory's `.ll` files
    now."""
    tools, shas, bad = {} if tools is None else tools, {}, {}
    for p, d in sorted(dirs.items()):
        f = d / SNAPSHOT
        text = f.read_text() if f.is_file() else None
        if text is None:
            bad[p] = f'its compile has no record ({f}): unverified'
            continue
        if text.split('\n')[1:2] != [FORMAT]:
            bad[p] = (f'its record ({f}) is of an earlier format, with no launcher or source copy '
                      'digests (format 2 or before; the legacy step\'s): unverified')
            continue
        old = body_of(text)
        if (why := toolchain_refused(old)):
            bad[p] = f'its record ({f}): {why}'
            continue
        if p not in failed and (got := source_of(text)) != old[0].rsplit(' ', 1)[1]:
            bad[p] = (f'its record ({f}) names no source copy (`source {got}`, its test at '
                      f'`{old[0]}`): unverified' if got in (None, '-') else
                      f'its record ({f}) names a source copy at {got}, not its test\'s bytes '
                      f'(`{old[0]}`): unverified')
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
