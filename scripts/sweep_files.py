"""The sweep state's files (scripts/safe_sweep.py, which imports every name of this module, its
steps and its self-test reading them there): the TSV reader (`read_tsv_text`, `read_tsv`), the
state's one writer (`hold`, `one_writer`, its lock `LOCK`), the link check of `out`
(`linked_out`), the output directories by source key and their migration from ranks (`out_key`,
`rank_dirs`, `migrate`, `migrated`, `unstatused`, `out_dir`, `row_log`, `first_dir`, `publish`),
compile.tsv's rows (`COMPILE_COLS`, `by_path`, `row_text`, `write_rows`, `versions`, `generation`)
and its outputs (`lacking`, `outputs`, `emitted`, `required`, `built`, `status_of`, `statuses`),
the collection of outputs no row names (`garbage`, `discard`, `collect`), and the kept files'
records the keep and table steps read (`kernel_of`, `KEPT_COLS`, `AMB_COLS`, `pathless`,
`lineless`, `generation_of`, `pair_refused`, `compiled_changed`, `digest_of`, `stale`). The
docstring of safe_sweep.py says what each step does with them."""
import collections
import fcntl
import functools
import hashlib
import inspect
import os
import pathlib
import posixpath
import re
import shutil
import sys
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_graph import read_entries  # noqa: E402


KERNEL = re.compile(r'^define [^@]*ptx_kernel [^@]*@([\w.$-]+)\(', re.M)


COMPILE_COLS = ['path', 'arch', 'exit', 'seconds', 'peak_rss_kb', 'avail_gb', 'busy_pct', 'kernels',
                'when', 'built', 'dir']


STATUS = re.compile(r'^mojoc\.sh: mojo exit (\d+)', re.M)


def read_tsv_text(text: str) -> list[dict]:
    """The rows of a TSV text with a header line, as dicts, lines starting with `#` skipped."""
    lines = text.split('\n')
    head = lines[0].split('\t')
    return [dict(zip(head, l.split('\t'))) for l in lines[1:] if l and not l.startswith('#')]


def read_tsv(path: pathlib.Path) -> list[dict]:
    """The rows of a TSV file with a header line (`read_tsv_text`); [] if the file is missing."""
    return read_tsv_text(path.read_text()) if path.exists() else []


def linked_out(state: pathlib.Path) -> str | None:
    """The refusal of the steps that write `<state>/out` (order, compile) when it is a symbolic
    link: a copy of a state that links its `out` shares it with the state it was copied from, so
    their moves and compiles would change that state's outputs; None when `out` is no link."""
    o = state / 'out'
    if o.is_symlink():
        return (f'{o} is a link to {o.resolve()}: the outputs of another state; replace it with a '
                'copy of that directory first')
    return None


LOCK = 'writer.lock'


def hold(state: pathlib.Path, step: str) -> int | None:
    """Takes <state>'s writer lock: an exclusive `fcntl.flock` on <state>/writer.lock (made when
    missing, never removed), not waiting. Returns the lock's descriptor, the lock held until it is
    closed (by the caller, or the process's exit; the descriptor is not inherited by a child,
    `os.open`'s default), or None, printing that another step holds it, when one does: a lock
    of another descriptor, of this process or another, until that one is closed."""
    fd = os.open(state / LOCK, os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(fd)
        print(f'{step}: {state / LOCK} is held by another step on this state (one writer at a '
              'time); nothing done')
        return None
    return fd


def one_writer(step: str, make: bool = False):
    """The decorator of the steps that write <state> (order, compile, statuses, versions, keep,
    attempt) or read it whole (table, corpus): the step's argument `state` is bound first, then
    the step runs holding its writer lock (`hold`; with `make`, <state> made first), taken before
    the step reads, writes or removes anything of the state and released when the step returns
    or raises. When another step holds the lock it returns 1 having done nothing else."""
    def wrap(f):
        @functools.wraps(f)
        def run(*a, **kw):
            state = pathlib.Path(inspect.signature(f).bind(*a, **kw).arguments['state'])
            if make:
                state.mkdir(parents=True, exist_ok=True)
            fd = hold(state, step)
            if fd is None:
                return 1
            try:
                return f(*a, **kw)
            finally:
                os.close(fd)
        return run
    return wrap


def out_key(path: str) -> str:
    """The name of a test file's compile output directory under `<state>/out`: its path (relative
    to <src-root>) quoted (`urllib.parse.quote(path, safe='')`, `/` as `%2F`), a name of that path
    alone (no other path has it, and no rank, a name of digits only, is one), so a new order moves
    no output directory."""
    return urllib.parse.quote(path, safe='')


def rank_dirs(out: pathlib.Path) -> list[str]:
    """The output directories under `out` named by a rank (digits only): those of the layout of an
    earlier version of the sweep, `out/<rank>`, which `migrate` moves."""
    return sorted(d.name for d in out.iterdir() if d.name.isdigit()) if out.is_dir() else []


def migrate(out: pathlib.Path, ranks: dict[str, str]) -> int | None:
    """Moves each output directory `out/<rank>` of the earlier layout to `out/<out_key(path)>`,
    `path` the one at that rank in `ranks` (path -> rank: the order.tsv those directories were
    written under, which the caller does not replace before this returns), one rename each, so a
    migration stopped at any point is finished by running it again with the same `ranks`.
    Returns the number moved; None, moving nothing, when a rank directory is no rank of `ranks`
    or a path's key directory exists beside its rank directory."""
    path_of = {r: p for p, r in ranks.items()}
    left = rank_dirs(out)
    if any(r not in path_of or (out / out_key(path_of[r])).exists() for r in left):
        return None
    for r in left:
        (out / r).rename(out / out_key(path_of[r]))
    return len(left)


def migrated(state: pathlib.Path, step: str) -> str | None:
    """The refusal of the steps that read the output directories (keep, table) when `<state>/out`
    still has the earlier layout (`rank_dirs`): `order` or `compile` migrates it first."""
    left = rank_dirs(state / 'out')
    if left:
        return (f'{step}: {len(left)} output directories under {state / "out"} are named by rank '
                '(an earlier layout); run `safe_sweep.py order` first, which moves them')
    return unstatused(state, step)


def unstatused(state: pathlib.Path, step: str) -> str | None:
    """The refusal of the steps that read compile.tsv (compile, keep, table) when its header is not
    `COMPILE_COLS`: a compile.tsv with no `dir` (`COMPILE_COLS[:-1]`, each file's outputs in
    `out/<key>` itself, a layout `versions` moves), or of the earliest columns, with no `built`
    either (whose exit says whether mojo emitted the host file), which `statuses` rewrites first;
    None for no compile.tsv or the current header."""
    f = state / 'compile.tsv'
    head = f.read_text().split('\n', 1)[0].split('\t') if f.exists() else COMPILE_COLS
    if head == COMPILE_COLS[:-1]:
        return (f'{step}: {f} has no `dir` column (the outputs in out/<key> itself); run '
                '`safe_sweep.py versions` first')
    if head != COMPILE_COLS:
        return (f'{step}: {f} has the earlier columns (no `built`); run `safe_sweep.py statuses` '
                'first')
    return None


def out_dir(state: pathlib.Path, c: dict) -> pathlib.Path:
    """The output directory a compile.tsv row names: `out/<out_key(path)>/<dir>`, `dir` the
    generation (digits) of the commit that wrote the row. Every row of a file names the
    directory of the file's last commit, which holds the logs of all its attempts."""
    return state / 'out' / out_key(c['path']) / c['dir']


def row_log(state: pathlib.Path, rows: list[dict], i: int) -> pathlib.Path:
    """The log of row `i` of a file's rows (`rows`, in compile.tsv's order): `compile.log` in the
    row's directory for the last row, `compile.<arch>.log` for an earlier one."""
    return out_dir(state, rows[i]) / ('compile.log' if i == len(rows) - 1
                                      else f'compile.{rows[i]["arch"]}.log')


def by_path(rows: list[dict]) -> dict[str, list[dict]]:
    """compile.tsv's rows grouped by path, each file's in compile.tsv's order."""
    out = collections.defaultdict(list)
    for c in rows:
        out[c['path']].append(c)
    return out


def garbage(state: pathlib.Path, rows: dict[str, list[dict]],
            only: str | None = None) -> list[pathlib.Path]:
    """The entries under <state>/out that no row of `rows` (path -> its rows) names: each
    `out/<name>` that is no key of a path of `rows` (`out_key`), and in a path's `out/<key>` each
    entry no row of that path names (`out_dir`); with `only`, those of that path's `out/<key>`
    only."""
    named = {out_key(p): {c['dir'] for c in rs} for p, rs in rows.items()}
    out = state / 'out'
    left = []
    for d in sorted(out.iterdir()) if out.is_dir() else []:
        if only is not None and d.name != out_key(only):
            continue
        if d.name not in named or d.is_symlink() or not d.is_dir():
            left.append(d)
        else:
            left += [g for g in sorted(d.iterdir()) if g.name not in named[d.name]]
    return left


def discard(d: pathlib.Path, out: pathlib.Path) -> None:
    """Removes the entry `d` under the directory `out` (a directory's whole tree; a link itself),
    then `d`'s parent when it is not `out` and is left empty."""
    if d.is_dir() and not d.is_symlink():
        shutil.rmtree(d)
    elif d.exists() or d.is_symlink():
        d.unlink()
    if d.parent != out and d.parent.is_dir() and not any(d.parent.iterdir()):
        d.parent.rmdir()


def collect(state: pathlib.Path, rows: dict[str, list[dict]], only: str | None = None) -> int:
    """Removes the entries under <state>/out that no row of `rows` names (`garbage`, `discard`);
    returns their number."""
    left = garbage(state, rows, only)
    for d in left:
        discard(d, state / 'out')
    return len(left)


def generation(state: pathlib.Path, path: str) -> str:
    """The name of the directory a new commit of `path`'s rows writes into: one more than the
    largest generation under its `out/<key>` (0 when there is none), so no committed row names
    it."""
    d = state / 'out' / out_key(path)
    gens = [int(g.name) for g in d.iterdir() if g.name.isdigit()] if d.is_dir() else []
    return str(max(gens, default=-1) + 1)


def row_text(c: dict) -> str:
    """A compile.tsv row's line (`COMPILE_COLS`)."""
    return '\t'.join(c[k] for k in COMPILE_COLS) + '\n'


def write_rows(state: pathlib.Path, text: str) -> None:
    """Writes `text` as <state>/compile.tsv: through compile.tsv.new, flushed and synced, then
    one `os.replace` onto it, so a stop leaves either the old text or `text`."""
    tmp = state / 'compile.tsv.new'
    with tmp.open('w') as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, state / 'compile.tsv')


def first_dir(state: pathlib.Path, path: str) -> pathlib.Path:
    """Where `versions` finds a file's outputs: its first generation `out/<key>/0` once moved,
    `out/<key>.v/0` in the middle of its move, else `out/<key>` itself (the earlier layout)."""
    k = out_key(path)
    for d in (state / 'out' / (k + '.v') / '0', state / 'out' / k / '0'):
        if d.is_dir():
            return d
    return state / 'out' / k


def versions(state: pathlib.Path) -> tuple[str, int] | None:
    """Moves the outputs of the layout before versioned directories (compile.tsv without `dir`,
    `COMPILE_COLS[:-1]`; each file's outputs in `out/<key>` itself) into each file's first
    generation, `out/<key>/0`, through `out/<key>.v`: `out/<key>` renamed to `out/<key>.v/0`
    (an empty one made for a file that has none), then `out/<key>.v` to `out/<key>`, so each
    file's outputs are in one place at every point (`first_dir`) and a run stopped at any point
    is finished by running it again; an `out/<key>` that holds only a directory `0` has been
    moved. Returns compile.tsv's text with each row's `dir` `0` and the number of files moved,
    writing nothing else; None, moving nothing, when the header is another one, or an
    `out/<key>` of a row holds an entry `0` beside others or a file `0`."""
    log = state / 'compile.tsv'
    if not log.exists() or log.read_text().split('\n', 1)[0].split('\t') != COMPILE_COLS[:-1]:
        return None
    rows = read_tsv(log)
    keys = sorted({out_key(c['path']) for c in rows})
    out = state / 'out'
    if any((out / k / '0').exists() and not (out / (k + '.v')).exists() and (
            not (out / k / '0').is_dir() or len(list((out / k).iterdir())) > 1) for k in keys):
        return None
    moved = 0
    for k in keys:
        d, tmp = out / k, out / (k + '.v')
        if (d / '0').is_dir() and not tmp.exists():
            continue
        tmp.mkdir(parents=True, exist_ok=True)
        if not (tmp / '0').exists():
            if d.exists():
                d.rename(tmp / '0')
            else:
                (tmp / '0').mkdir()
        tmp.rename(d)
        moved += 1
    return ''.join(row_text(dict(c, dir='0')) for c in rows), moved


def publish(state: pathlib.Path, text: str) -> int | None:
    """Writes `text` as <state>/order.tsv after `migrate` with the ranks of the order.tsv there
    now, through `order.tsv.new` renamed onto it; returns the number of directories moved, or
    None, writing nothing, when the migration is refused."""
    moved = migrate(state / 'out', {r['path']: r['rank'] for r in read_tsv(state / 'order.tsv')})
    if moved is None:
        print(f'order: an output directory under {state / "out"} named by rank is no rank of '
              'order.tsv, or its source has a directory already; order.tsv not written')
        return None
    (state / 'order.tsv.new').write_text(text)
    (state / 'order.tsv.new').replace(state / 'order.tsv')
    print(f'{moved} output directories moved from their ranks to their sources\' keys')
    return moved


def status_of(log: str) -> str:
    """mojo's exit status in a compile's log, as the last `mojoc.sh: mojo exit <status>` line
    (`STATUS`) says it, or `-` when the log has no such line (no status line: mojoc.sh stopped
    before it, or failed to copy the file)."""
    m = STATUS.findall(log)
    return m[-1] if m else '-'


def lacking(out: pathlib.Path, names: list[str]) -> list[str]:
    """The files of `names` that `out` lacks: each one that is not a file there, or is empty, in
    the order of `names`. The one check of a compile's outputs: the compile step's (`emitted`,
    `required`) and the migration's (`cmd_versions`, `required`)."""
    return [n for n in names if not (out / n).is_file() or (out / n).stat().st_size == 0]


def outputs(stem: str, kernels: list[str]) -> list[str]:
    """The files a built compile emits: the host file `<stem>.ll` and the per-kernel files
    `kernels` it lists."""
    return [stem + '.ll'] + kernels


def emitted(out: pathlib.Path, stem: str, kernels: list[str]) -> bool:
    """Whether a compile's outputs are in `out`: `outputs`, each a file there and not empty
    (`lacking`)."""
    return not lacking(out, outputs(stem, kernels))


def required(state: pathlib.Path, rows: list[dict]) -> list[str]:
    """The files a file's compile.tsv rows (`rows`, in compile.tsv's order, all naming one
    directory, `out_dir`) need there, in order: each row's log (`row_log`), then for each built
    row (`built`) its `outputs`, the host file and every per-kernel file it lists. The one list
    of a file's artifacts: the migration commits no row of a file whose directory lacks one of
    them (`lacking`), and the compile step compiles such a file again, from its order.tsv
    target, as a file with no rows."""
    stem = posixpath.basename(rows[0]['path'])[:-5]
    return [row_log(state, rows, i).name for i in range(len(rows))] + [
        n for c in rows if built(c)
        for n in outputs(stem, c['kernels'].split(',') if c['kernels'] != '-' else [])]


def built(c: dict) -> bool:
    """Whether a compile.tsv row is of a built attempt: `built` is `yes` (mojo's status 0, the
    host file and every per-kernel file listed there, `compile_one`), or `host` (a row of the
    earlier columns, whose exit says whether mojo emitted the host file, `statuses`) and the
    exit is 0."""
    return c['built'] == 'yes' or c['built'] == 'host' and c['exit'] == '0'


def statuses(state: pathlib.Path) -> str | None:
    """The text of compile.tsv in `COMPILE_COLS[:-1]` (with `built`, before `dir`: each file's
    outputs in `out/<key>` itself, which `versions` then moves) from the earliest columns (no
    `built`, its exit 0 when mojo emitted the host file, else 1), or None when it has later
    ones: each row of an attempt whose log has mojoc.sh's status line (`status_of` of the file's
    `compile.log` for its last row, of `compile.<arch>.log` for an earlier one) gets that status
    as its exit, and `built` `yes` when that status is 0, the row's exit was 0 and, for a last
    row, the host file and every listed per-kernel file are there (`emitted`), else `no`; every
    other row keeps its exit, derived from the host file, with `built` `host` (`built` reads it
    as before)."""
    lines = (state / 'compile.tsv').read_text().split('\n')
    if lines[0].split('\t') != COMPILE_COLS[:-2]:
        return None
    rows = read_tsv_text('\n'.join(lines))
    last = {c['path']: i for i, c in enumerate(rows)}
    out = []
    for i, c in enumerate(rows):
        d = state / 'out' / out_key(c['path'])
        f = d / ('compile.log' if last[c['path']] == i else f'compile.{c["arch"]}.log')
        status = status_of(f.read_text(errors='replace')) if f.exists() else '-'
        ks = c['kernels'].split(',') if c['kernels'] != '-' else []
        if status == '-':
            c['built'] = 'host'
        else:
            c['built'] = 'yes' if status == '0' and c['exit'] == '0' and (
                last[c['path']] != i or emitted(d, posixpath.basename(c['path'])[:-5], ks)) \
                else 'no'
            c['exit'] = status
        out.append('\t'.join(c[k] for k in COMPILE_COLS[:-1]) + '\n')
    return '\t'.join(COMPILE_COLS[:-1]) + '\n' + ''.join(out)


def kernel_of(text: str) -> str | None:
    """The one `ptx_kernel` of a per-kernel file's text, or None."""
    ks = KERNEL.findall(text)
    return ks[0] if len(ks) == 1 else None


GENERATION = re.compile(r'# generation ([0-9a-f]+)\b')


# kept.tsv's columns: `path` is the source path of the credited function, the one keep matched
# (`kept_path`), and `line` the line of its definition there (universe.tsv's `line`, `def_line`);
# the checker reads `kernel` and `sha256` by position, so a column goes last
KEPT_COLS = ['file', 'source', 'function', 'kernel', 'sha256', 'arch', 'path', 'line']


# ambiguous.tsv's columns: `function`, `path` and `line` one definition a kernel may specialize
# (`line` `-` for a row `-`), `why` the reason keep credits it to none
AMB_COLS = ['file', 'source', 'function', 'path', 'kernel', 'why', 'line']


def pathless(kept: list[dict]) -> str | None:
    """Why kept.tsv's rows (`kept`) are not read, or None: the files of the rows that record no
    path of their function (no `path`, or `-`: a kept.tsv of a keep step before kept.tsv had
    that column, or a row cut short), the first three named; `table` and `corpus` refuse such a
    kept.tsv, and a path is never recovered from the function's name afterwards."""
    bad = [k['file'] for k in kept if k.get('path') in (None, '', '-')]
    if not bad:
        return None
    return (f'{len(bad)} kept rows record no path of their function ('
            + ', '.join(bad[:3]) + (', ...' if len(bad) > 3 else '') + '); kept.tsv is of a keep '
            'step before kept.tsv recorded it')


def lineless(kept: list[dict]) -> str | None:
    """Why kept.tsv's rows (`kept`) are not read by `table`, or None: the files of the rows that
    record no line of their function's definition (no `line`, or not a number: a kept.tsv of a
    keep step before kept.tsv had that column), the first three named; a line is never recovered
    from the function's name afterwards."""
    bad = [k['file'] for k in kept if not (k.get('line') or '').isdigit()]
    if not bad:
        return None
    return (f'{len(bad)} kept rows record no line of their function\'s definition ('
            + ', '.join(bad[:3]) + (', ...' if len(bad) > 3 else '') + '); kept.tsv is of a keep '
            'step before kept.tsv recorded it')


def generation_of(path: pathlib.Path) -> str | None:
    """The generation a keep step wrote into its kept.tsv or ambiguous.tsv at `path`: the id on
    the file's second line, `# generation <id>`; None for a file with no such line (written by a
    keep step before generations)."""
    lines = path.read_text().split('\n', 2)
    m = GENERATION.match(lines[1]) if len(lines) > 1 else None
    return m.group(1) if m else None


KEPT_AT = re.compile(
    r'# generation [0-9a-f]+\b.*; universe\.tsv at modular/modular@([0-9a-f]{40})$')


def pair_refused(state: pathlib.Path) -> str | None:
    """Why the state's kept.tsv and ambiguous.tsv are not read as one keep step's pair, or None
    when they are: either file is missing (ambiguous.tsv: a keep step before it wrote none),
    either has no generation line (`generation_of`: a pair written before generations, read as
    one generation never, so its keep step runs again once), or their generations differ (a keep
    step stopped between its two renames, `cmd_keep`)."""
    k, a = state / 'kept.tsv', state / 'ambiguous.tsv'
    if not k.exists() or not a.exists():
        return (f'{a} is missing (kept.tsv is of a keep step that did not write it)'
                if k.exists() else f'{k} is missing')
    gk, ga = generation_of(k), generation_of(a)
    if gk is None or ga is None:
        return (f'{k if gk is None else a} has no generation line (written by a keep step before '
                'kept.tsv and ambiguous.tsv carried one)')
    if gk != ga:
        return (f'kept.tsv is of generation {gk}, ambiguous.tsv of {ga} (not one keep step\'s '
                'pair: a keep step stopped between its two renames)')
    return None


def compiled_changed(state: pathlib.Path, order_text: str) -> tuple[str | None, int]:
    """The compile records checked against order's (`read_entries` of `order_text`): for each
    file with a built row in compile.tsv, the digest of the bytes its last compile compiled
    (`compile.sha256` in its directory, `out_dir`, written by `compile_one`) against the digest
    order.tsv records for its path. Returns why the step refuses, or None, and the number of
    unrecorded files: an order.tsv with no `# read` line (no digests: `run order again`) is
    refused, and so is a file whose directory has no `compile.sha256` (a compile before it was
    written) or whose path order.tsv records no digest of (unrecorded), and a file whose two
    digests differ, the first named with the count of the others: `compile it again`."""
    digests = {p: d for p, d, _ in read_entries(order_text)}
    if not digests:
        return ('order.tsv has no `# read` line (no digest of the files order read): run order '
                'again'), 0
    dirs = {c['path']: out_dir(state, c) for c in read_tsv(state / 'compile.tsv') if built(c)}
    bad, unrecorded = [], 0
    for p, d in sorted(dirs.items()):
        f = d / 'compile.sha256'
        if not f.is_file() or p not in digests:
            unrecorded += 1
            bad.append(f'{p}: its compile records no digest of the bytes it compiled ({f})'
                       if not f.is_file() else f'{p}: order.tsv records no digest of it')
        elif (got := f.read_text().strip()) != digests[p]:
            bad.append(f'{p}: compiled from bytes at digest {got} ({f}), order.tsv records '
                       f'{digests[p]}')
    more = f' (and {len(bad) - 1} more files)' if len(bad) > 1 else ''
    return (f'{bad[0]}{more}: compile it again' if bad else None), unrecorded


def digest_of(f: pathlib.Path) -> str | None:
    """The SHA-256 digest (hex) of a file's bytes, None when there is no file there: the digest
    keep records for a kept file (kept.tsv's `sha256`) and `stale` checks it against."""
    return hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else None


def stale(kept: list[dict], now) -> list[str]:
    """`file: bytes at digest D, kept.tsv records R` for each kept row (`kept`, kept.tsv's rows)
    whose file's bytes now are not at its digest (`now(file)`, `digest_of` the kept file, None
    for no file), in kept.tsv's order: the one check that the kept files are the bytes kept.tsv
    names, `table`'s and `cmd_corpus`'s (a keep step copies the files before it renames its
    manifests, so one stopped between leaves new bytes under the earlier kept.tsv)."""
    return [f'{k["file"]}: bytes at digest {now(k["file"])}, kept.tsv records {k["sha256"]}'
            for k in kept if now(k['file']) != k['sha256']]
