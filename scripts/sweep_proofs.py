"""proofs.tsv's side of the sweep's witness step (scripts/sweep_witness.py, which imports every
name of this module, its docstring the design): the wrappers order.tsv's `reaches` cell selects
for a row (`selected`, `wrappers`, `via_of`) and the files on its chains (`launch_set`,
`selected_cell`), the check's record and outcome (`record`, `outcome`), the reader's files,
revision and modules (`READER_FILES`, `manifest`, `reader`, `foreign`, `same_reader`),
proofs.tsv's rows (`PROOF_COLS`, `rows_of`, `order_reads`, `kept_key`), the replay of a cached
row (`moved`, `located`, `proofs`) and the attempts the theorems apply to (`applied`);
order.tsv's format is checked by the graph's `format_refused`, which the witness step calls."""
import hashlib
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_graph import (  # noqa: E402
    LIB, NO_DEF, PRODUCER, PY_IMPORT, chain_files, file_digest, in_roots, own_cells, reach_cells,
    reach_chains, read_entries)
from sweep_closure import (  # noqa: E402
    PINS, Unbuilt, checker, closure, digest_files, oleans)

CHECK_OK = 'proved'

def selected(reaches: str, fn: str, path: str, line: str) -> tuple[list[str], str | None]:
    """The wrappers (`file:function:line`) and the other files on the chains of calls through
    which order.tsv's `reaches` cell (`reach_chains`, of `reach_cells`' cell: each wrapper, the
    first function of another file than the test's on a chain, its own entry) has the test reach
    the definition of `fn` at `path`, line `line`, sorted: of each entry of that name, path and
    line, through must-edges only, whose wrapper is a function (not `-`), the wrapper and every
    other file holding a function on the chains through it to a launch of the definition (a nested
    launcher, which may launch it too: each such file is read); and
    why the row is unresolved, or None: an entry of the name and path with no line, with `:-` (a
    definition that is no universe definition, `NO_DEF`) or at the line with `?` (reached through
    a may-edge) may reach the definition at `line`, and the step does not read which definition
    it reaches (the row is unresolved; no agreement over the candidates is read). An entry at
    another known line reaches another definition of the name, through must-edges or a may-edge
    alike: it is set apart before its `?` is read."""
    ws, why = set(), None
    for n, p, at, must, w, on in reach_chains(reaches):
        if n != fn or p != path or (at is not None and at != NO_DEF and str(at) != str(line)):
            continue
        if at is None or at == NO_DEF or not must:
            e = (f'{n}@{p}{":" + str(at) if at else ":-" if at == NO_DEF else ""}'
                 f'{"" if must else "?"}<{w}')
            why = why or (f'order.tsv\'s entry {e} may reach the definition of {fn} at {path}:'
                          f'{line} (' + ('through a may-edge' if not must else 'a definition '
                                         'that is no universe definition' if at == NO_DEF else
                                         'no line') + '): the step does not read which it reaches')
            continue
        if str(at) == str(line) and w != '-':
            ws.add(w)
            ws.update(on)
    return sorted(ws), why


def wrappers(reaches: str, fn: str, path: str, line: str) -> list[str]:
    """The files `selected` gives for the definition of `fn` at `path`, line `line` (each
    wrapper's and every other file on its chains to a launch), but `path`, sorted: the
    files besides the test and the definition's file the witness is read from (every launch in
    each, of the definition at the line, `denotes`)."""
    return sorted({w.split(':', 1)[0] for w in selected(reaches, fn, path, line)[0]} - {path})



RECORD = 'witness check complete: '
RECORD_AT = b'\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n'


def record(text: bytes) -> str | None:
    """The completion record a theorem file's check prints: the line `witness check complete:
    <name> <digest>` of the file's last command (SafeSweep.lean's `completion`, which `--theorems`
    appends: an `#eval` that prints it only when `<name>.safe_at` is in the environment and
    depends on no axiom but `propext`, `Classical.choice` and `Quot.sound`), `<digest>` the SHA-256
    of the file's bytes before that command; None when the file has no such command or its digest
    is not of those bytes. Lean runs a file's commands in order, so a check that ends before the
    last one (a signal, the time limit, the memory cap) prints no record, and a check of another
    theorem file prints that file's digest."""
    i = text.rfind(RECORD_AT)
    if i < 0:
        return None
    m = re.search(rb'IO\.println "(' + re.escape(RECORD.encode()) + rb'\S+ ([0-9a-f]{64}))"',
                  text[i:])
    if not m or hashlib.sha256(text[:i]).hexdigest() != m.group(2).decode():
        return None
    return m.group(1).decode()


def outcome(code: int | None, out: str, limit: float, sizes: str, secs: str, wrapper: int = 0,
            want: str | None = None) -> tuple[str, str]:
    """The outcome and reason of one theorem file's check: the wrapper's own exit `wrapper`
    (anything but 0: the check is not credited, whatever its log holds), the check's exit code
    (`None` or 124 when the limit ended it; 137 or 143, a SIGKILL or SIGTERM, with no output when
    the memory cap's out-of-memory kill ended it, the scope then stopped), its output, the limit,
    the launch's sizes, the seconds it took, and the completion record `want` (`record`) its
    output must hold as a line: `proved` only at exit 0, no error and that line."""
    if wrapper != 0:
        return 'automation failure', (f'the witness ({sizes}): the check\'s wrapper exited '
                                      f'{wrapper}: not credited (no log of this check is read)')
    if code == 0 and 'error' not in out:
        if want is not None and re.search('^' + re.escape(want) + '$', out, re.M):
            return CHECK_OK, ''
        return 'automation failure', ('the witness: the check exited 0 with no completion record '
                                      + (f'`{want}`' if want else '(the theorem file has none)')
                                      + ': not credited')
    if code is None or code == 124:
        return 'automation failure', (f'the witness ({sizes}): the check did not end within '
                                      f'{limit:g} s ({secs} s)')
    if code in (137, 143) and 'error' not in out:
        return 'automation failure', (f'the witness ({sizes}): the check was ended by a signal '
                                      f'(exit {code}) after {secs} s, with no error: the memory '
                                      f'cap\'s out-of-memory kill or a stop')
    m = re.search(r'error: (mojo_safe: [^\n]*(?:\n(?!\S+:\d+:\d+:)[^\n]*)*)', out)
    if m:
        return 'automation failure', 'the witness: ' + ' '.join(m.group(1).split())
    m = re.search(r'error[^\n]*', out)
    return 'automation failure', 'the witness: the check failed: ' + \
        ' '.join((m.group(0) if m else f'exit {code}').split())[:300]


# the files the witness step runs, from which its manifest's traversal starts (`manifest`): the
# process's program (sweep_run.py, which picks the compile evidence's check and passes the step
# its arguments), the reader (sweep_witness.py, with its reading of a source file by the scope
# rule, sweep_scope.py), the compile evidence's check (sweep_deps.py, with sweep_files.py) and the
# modules of the call graph and the crediting rules beside them, proofs.tsv's side of the reader
# (sweep_proofs.py), and the theorems' generator; with the order step's code (`PRODUCER`), whose
# revision the step checks order.tsv's against in its process (`format_refused`)
READER_FILES = ('scripts/sweep_run.py', 'scripts/sweep_witness.py', 'scripts/sweep_scope.py',
                'scripts/sweep_deps.py', 'scripts/sweep_files.py', 'scripts/sweep_graph.py',
                'scripts/sweep_credit.py', 'scripts/sweep_proofs.py')
READER_LEAN = ('scripts/SafeSweep.lean', 'scripts/SweepImports.lean')


def manifest(root: pathlib.Path, to: pathlib.Path | None = None) -> list[str]:
    """The files of the witness reader under `root`, sorted: `READER_FILES` and the order step's
    code (`PRODUCER`: sweep_order.py, whose revision `format_refused` takes in the step's process,
    from these files of the snapshot), the repository Python modules they import, transitively
    (`PY_IMPORT`: `import m`, `from m import`, the file `scripts/m.py` when it is there),
    `READER_LEAN` and the pins (`PINS`), each file's bytes read once and its imports read from
    those bytes; with `to`, each file's bytes written under `to` at its path (the snapshot
    safe_sweep.py runs the step from)."""
    todo, seen = [*PINS, *READER_LEAN, *READER_FILES, *PRODUCER], set()
    while todo:
        f = todo.pop()
        if f in seen or not (root / f).is_file():
            continue
        seen.add(f)
        b = (root / f).read_bytes()
        if to is not None:
            (to / f).parent.mkdir(parents=True, exist_ok=True)
            (to / f).write_bytes(b)
        if f.endswith('.py'):
            todo += [f'scripts/{m}.py' for m in PY_IMPORT.findall(b.decode(errors='replace'))]
    return sorted(seen)


def reader(root: pathlib.Path) -> str:
    """The witness reader's revision (16 hex digits of `digest_files`): the digest of its
    manifest (`manifest` of `root`, every file the snapshot holds and runs, read from `root`'s
    bytes: of the snapshot when the step runs from one). A row checked by another reader is to
    check again (`moved`), apart from the attempt's `revision`."""
    return digest_files(root, set(manifest(root)))[:16]


def kept_key(row: dict) -> str:
    """What a kept row says the witness is read from: its `source`, `function`, `path` and `line`
    (the line of the function's definition: the table's row is the `(path, function, line)` of
    it, and a file may define two functions of one name)."""
    return ';'.join(row.get(c) or '-' for c in ('source', 'function', 'path', 'line'))


def launch_set(reaches: str | None, row: dict) -> list[str] | None:
    """The files on a kept row's chains, sorted: its test and each file `selected` gives for the
    definition in order.tsv's `reaches` cell `reaches` of the test (each wrapper's file and every
    other file holding a function on its chains to a launch: the definition's file only where a
    chain holds a function of it); None for no cell. The witness reads the launches of every file
    it reads (`witness_row`), these and the definition's file; the set is what the cell selects,
    recorded so that a row read under one cell is not replayed under another."""
    if reaches is None:
        return None
    return sorted({row.get('source', '-')} | {
        w.split(':', 1)[0] for w in selected(reaches, row.get('function', '-'),
                                             row.get('path', '-'), str(row.get('line', '-')))[0]})


def selected_cell(reach: dict[str, str], row: dict, reads: dict[str, str]) -> str:
    """proofs.tsv's `selected` of a kept row: the files on its chains (`launch_set` of the
    `reaches` cell of the row's source, `reach`: path -> the cell), each
    `path=digest` (order.tsv's `# read` record of it, `reads`, `-` for none), comma-separated:
    the whole set, the definition's file's membership in it included, which the replay of a
    cached row (`moved`) compares with the set order.tsv selects now."""
    return ','.join(f'{p}={reads.get(p, "-")}' for p in
                    launch_set(reach.get(row.get('source', '-'), '-'), row))


def via_of(reach: dict[str, str], row: dict) -> str:
    """The wrappers order.tsv's `reaches` cell of a kept row's source selects for its function
    (`wrappers`, `reach`: path -> the cell), comma-separated, `-` for none: the files besides the
    test and the definition's file that the witness is read from."""
    return ','.join(wrappers(reach.get(row.get('source', '-'), '-'), row.get('function', '-'),
                             row.get('path', '-'), row.get('line', '-'))) or '-'


PROOF_COLS = ['file', 'sha256', 'kernel', 'revision', 'reader', 'kept', 'reads', 'via',
              'selected', 'witness', 'closure', 'olean', 'outcome', 'reason', 'theorem', 'seconds',
              'rss_kb', 'peak_kb', 'checker']
MODE = 'the mode applies'
NO_LAUNCH = '; no admitted launch, arguments and memory are chosen'
READ_AT = '# read\t'


def rows_of(text: str) -> list[dict]:
    """The rows of a TSV text with its header line, `#` lines skipped."""
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    if not ls:
        return []
    h = ls[0].split('\t')
    return [dict(zip(h, l.split('\t'))) for l in ls[1:]]


def order_reads(state: pathlib.Path) -> dict[str, str]:
    """order.tsv's `# read` lines in `state` (path, then the SHA-256 of the bytes order read, or
    `-`, then the file): path -> digest; empty without an order.tsv."""
    f = state / 'order.tsv'
    out = {}
    for l in f.read_text().split('\n') if f.is_file() else []:
        if l.startswith(READ_AT) and l.count('\t') == 3:
            p, d, _ = l[len(READ_AT):].split('\t', 2)
            out[p] = d
    return out


def sha(text: str) -> str:
    """The SHA-256 (hex) of `text`'s UTF-8 bytes."""
    return hashlib.sha256(text.encode()).hexdigest()


def located(order_text: str, src: pathlib.Path):
    """Where a step replaying a cached row (`moved`) looks for a source path, as `Checked` and
    `source` do: a library path (under a root of `LIB_ROOTS`, `in_roots`, the one rule of every
    step) under the library order read its library files from (the one directory a `# read`
    line's file holding its path is under, `read_entries` of order.tsv's text `order_text`), any
    other under `src`; None for a library path when order read no library file or read them from
    two directories (the step does not know where it is)."""
    libs = {f[:-len(p)] for p, _, f in read_entries(order_text)
            if in_roots(p) and f.endswith('/' + p)}
    lib = pathlib.Path(next(iter(libs))) if len(libs) == 1 else None
    return lambda p: ((lib / p if lib is not None else None) if in_roots(p) else src / p)


def moved(state: pathlib.Path, root: pathlib.Path, row: dict, reads: dict[str, str],
          wit: dict[tuple[str, str], str], kept: dict[tuple[str, str], dict], rdr: str,
          reach: dict[str, str], run: dict | None = None, where=None,
          own: dict[str, str] | None = None) -> str | None:
    """What a proved proofs.tsv row rests on that is not the state's now, or None: the witness
    reader (`reader` now, `rdr`), the kept row of its digest and kernel (kept.tsv's now, `kept`:
    its source, function, path and line, `kept_key`, the source and the definition's file among
    the files the witness read), with `own` (order.tsv's `own` cells, which `proofs` always
    passes), a chain from the test's entry to a launch of the definition in order.tsv's `reaches`
    and `own` cells of the source now (`chain_files`: none refuses the row, as a fresh read leaves
    it unresolved), the wrappers its `reaches` cell selects now
    (`via_of`, `reach`: the same files, each among the files read), the files on its chains
    (`selected_cell`: each path, its digest now, the definition's file's membership; the whole
    set compared), its theorem file
    (`theorems/<digest>.lean`, the digest of its bytes), each source file it was read from
    (`reads`: its `path=sha256` against order.tsv's `# read` record now; one it read as no file,
    `path=-`, replayed as `Checked` read it: order.tsv records no digest of it now and there is
    still no file where it would be, `where(path)`, `located`; with no `where`, or None for the
    path, it is not replayed: check again; a library file, under a root of `LIB_ROOTS`, it read
    at a digest still at it where `where` puts it: a library tree whose file changed refuses the
    row, as `table`'s check of order.tsv's records refuses the step), its resolved witness
    (the digest of witness.tsv's text now for the row's digest and kernel), the theorem's import
    closure (`closure` at `root` now: the sources of the repository's and the listed packages'
    modules it imports and the pins; one it does not read, a module of no listed package or a
    missing source, named), its built modules' loader files (`oleans` at `root` now, a missing
    one named; `run` counts the files hashed), each read for this row, and the checker that ran
    the check (`checker` at `root` now, once per run: the `lean` binary and the libraries it loads
    with their digests, against the row's `checker`)."""
    if row['reader'] != rdr:
        return f'the witness reader is at {rdr}, the row was read by {row["reader"]}'
    k = kept.get((row['sha256'], row['kernel']))
    if k is None or kept_key(k) != row['kept']:
        return (f'kept.tsv\'s row of the digest and kernel reads '
                f'{kept_key(k) if k else "nothing"}, the witness read {row["kept"]}')
    cell = reach.get(k.get('source', '-'), '-')
    if (why := selected(cell, k.get('function', '-'), k.get('path', '-'),
                        k.get('line', '-'))[1]):
        return f'order.tsv\'s `reaches` cell of {k["source"]} now leaves the row unresolved ({why})'
    if (via := via_of(reach, k)) != row['via']:
        return (f'order.tsv\'s `reaches` cell of {k["source"]} selects the wrappers {via}, the '
                f'witness read through {row["via"]}')
    files = {r.partition('=')[0] for r in row['reads'].split(',')}
    if (v := next((v for v in via.split(',') if via != '-' and v not in files), None)):
        return f'the witness read no file of the wrapper {v}'
    t = state / 'theorems' / f'{row["theorem"]}.lean'
    if not t.is_file() or hashlib.sha256(t.read_bytes()).hexdigest() != row['theorem']:
        return f'theorems/{row["theorem"]}.lean is missing or changed'
    if row['reads'] in ('', '-'):
        return 'the row records no source file it was read from'
    if not any(r.partition('=')[0] == k['source'] for r in row['reads'].split(',')):
        return f'the witness read no file of the kept row\'s source {k["source"]}'
    if k.get('path', '-') not in files:
        return f'the witness read no file of the kept row\'s definition {k.get("path", "-")}'
    if own is not None and not chain_files(cell, own.get(k.get('source', '-'), '-'),
                                           k.get('source', '-'), k.get('function', '-'),
                                           k.get('path', '-'), k.get('line', '-')):
        return (f'order.tsv\'s `reaches` and `own` cells of {k.get("source", "-")} now put no '
                'launch of the row\'s definition on a chain from the test\'s entry')
    for r in row['reads'].split(','):
        p, _, d = r.partition('=')
        if d == '-':
            if reads.get(p, '-') != '-':
                return f'{p}: order.tsv records {reads[p]}, the witness read no file there'
            if (at := where(p) if where is not None else None) is None:
                return (f'{p}: the witness read no file there, and the step does not know where '
                        'it would be')
            if at.is_file():
                return f'{p}: the witness read no file there, and there is one now'
        elif reads.get(p) != d:
            return f'{p}: order.tsv records {reads.get(p, "no digest")}, the witness read {d}'
        elif in_roots(p) and (at := where(p) if where is not None else None) is not None and \
                (now := file_digest(at)) != d:
            return f'{p}: its bytes at {at} are at digest {now}, the witness read {d}'
    if (sel := selected_cell(reach, k, reads)) != row['selected']:
        return (f'order.tsv selects the files {sel} for the launches of the row now (the `reaches` '
                f'cell of {k["source"]} and the `# read` records), the witness read those of '
                f'{row["selected"]}')
    w = wit.get((row['sha256'], row['kernel']))
    if w is None or sha(w) != row['witness']:
        return 'witness.tsv\'s witness of the row is not the one checked'
    try:
        cl = closure(root, t)
    except Unbuilt as e:
        return f'the theorem\'s import closure is not read now ({e})'
    try:
        ol = oleans(root, t, run)
    except Unbuilt as e:
        return f'a built module the theorem imports is not there ({e})'
    if cl != row['closure']:
        return 'a module the theorem imports, or a pin, changed (its import closure\'s digest)'
    if ol != row['olean']:
        return ('a built module the theorem imports changed (the digest of the files the loader '
                'reads for them)')
    try:
        ck = checker(root, {} if run is None else run)
    except Unbuilt as e:
        return f'the checker\'s `lean` and the libraries it loads are not read now ({e})'
    if ck != row['checker']:
        return (f'the checker (the `lean` binary and the libraries it loads) is at digest '
                f'{ck[:16]} now, the row was checked by {row["checker"][:16]}')
    return None


def proofs(state: pathlib.Path, root: pathlib.Path, run: dict | None = None,
           src: pathlib.Path | None = None) -> dict[tuple[str, str, str], tuple[str, str]]:
    """proofs.tsv's outcome and reason by (sha256, kernel, revision), each `proved` row only while
    nothing it rests on moved (`moved`, at `root`, order.tsv's `reaches` cells now, the files read
    as no file looked for under `src` and order's library, `located`; `run` the counts of
    `oleans`, a new one by default): else `check again` with what moved. A row of
    another number of columns (an earlier format, which records none of that) is skipped."""
    f = state / 'proofs.tsv'
    wf = state / 'witness.tsv'
    wit = {(r['sha256'], r['kernel']): r.get('witness', '')
           for r in rows_of(wf.read_text() if wf.is_file() else '')}
    kf = state / 'kept.tsv'
    kept = {(r['sha256'], r['kernel']): r for r in rows_of(kf.read_text() if kf.is_file() else '')}
    reads, out, rdr = order_reads(state), {}, reader(root)
    of = state / 'order.tsv'
    reach = reach_cells(of.read_text()) if of.is_file() else {}
    owns = own_cells(of.read_text()) if of.is_file() else {}
    run = {} if run is None else run
    where = located(of.read_text() if of.is_file() else '', src) if src is not None else None
    for row in rows_of(f.read_text()) if f.is_file() else []:
        if len(row) != len(PROOF_COLS):
            continue
        o, why = row['outcome'], row['reason']
        if o == CHECK_OK and (m := moved(state, root, row, reads, wit, kept, rdr, reach, run,
                                         where, owns)):
            o, why = 'automation failure', f'the witness: check again ({m})'
        out[(row['sha256'], row['kernel'], row['revision'])] = (o, why)
    return out


def applied(attempts: list[dict], pr: dict) -> list[dict]:
    """The attempt rows with proofs.tsv's outcomes (`proofs`) applied: a row whose (sha256,
    kernel, revision) has one gets its outcome, and its reason is the attempt's with `no
    admitted launch, arguments and memory are chosen` replaced by the witness step's reason (a
    proved row's: the theorem checked at the test's geometry and sizes, with zero-filled memory,
    not the test's data, then its condition, the pinned calls that must return normally for the
    test to reach its enqueue call with those arguments, then the claim of that call: the test
    makes the enqueue request, its submission and completion not observed)."""
    out = []
    for a in attempts:
        k = (a.get('sha256'), a.get('kernel'), a.get('revision'))
        if k not in pr:
            out.append(a)
            continue
        o, why = pr[k]
        base = a.get('reason', '').removesuffix(NO_LAUNCH)
        done = ('the witness\'s theorem checked by Lean at the test\'s geometry and sizes, '
                'zero-filled memory (proofs.tsv, theorems/)')
        out.append(dict(a, outcome=o, reason=f'{base}; ' + (
            (f'{done}; {why}' if why else done) if o == CHECK_OK else why or done)))
    return out


def threads(wit: str) -> int | None:
    """The thread count of a resolved witness (the product of its grid and block sizes)."""
    g = re.search(r'grid (\d+) (\d+) (\d+); block (\d+) (\d+) (\d+)', wit)
    if not g:
        return None
    n = 1
    for x in g.groups():
        n *= int(x)
    return n


def reason_of(reason: str, wit: str) -> str:
    """proofs.tsv's reason of a row with no theorem: theorems.tsv's `reason`, which SafeSweep.lean
    cuts at 240 characters (`oneLine`), or, when that is the start of `the witness: <wit>` for an
    unresolved witness `wit` (witness.tsv's text of the row), that whole sentence."""
    w = f'the witness: {wit}'
    return w if wit.startswith('unresolved: ') and w.startswith(reason) else reason


def foreign(code: pathlib.Path) -> str | None:
    """Why the running process's reader is not the one under `code` (the snapshot the step runs
    from), or None: a Python module of the reader's manifest (`manifest` of `code`, each
    `scripts/m.py` by its name `m`) that is in `sys.modules` with no `__file__`, or with one that
    does not resolve to that file under `code` (a module of that name imported before the
    snapshot's path was inserted, by the interpreter's start-up or otherwise, stays in
    `sys.modules`, and an import of the name returns it, not the snapshot's file)."""
    base = code.resolve()
    for f in manifest(code):
        m = sys.modules.get(f[len('scripts/'):-3]) if f.startswith('scripts/') and \
            f.endswith('.py') else None
        if m is None:
            continue
        at = getattr(m, '__file__', None)
        if at is None or pathlib.Path(at).resolve() != base / f:
            return (f'the reader\'s module {m.__name__} was loaded from {at or "no file"}, not '
                    f'from {base / f}, the snapshot the step runs from')
    return None


def same_reader(root: pathlib.Path, rdr: str, loaded: bool = False) -> str | None:
    """None while the witness reader's revision (`reader`) is `rdr`, the one taken before the step
    read anything, and, with `loaded` (the step run from the snapshot `root`), while every module
    of the reader the process holds is the snapshot's file (`foreign`); else the refusal: `the
    reader changed during the run`, or the module loaded from elsewhere."""
    now = reader(root)
    if now != rdr:
        return f'the reader changed during the run (at {rdr} when the step began, at {now} now)'
    return foreign(root) if loaded else None
