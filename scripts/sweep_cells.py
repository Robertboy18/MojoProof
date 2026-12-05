#!/usr/bin/env python3
"""order.tsv's cells, its format line and its `# read` lines (sweep_graph.py imports every name of
this module, and safe_sweep.py reads them there): the `reaches` and `own` cells written and read
back (`reach_cells`, `chain_lines`, `own_cells`, `order_cells`; `reach_entries`, `reach_chains`,
`chain_files`, `may_only`, `own_entries`, `own_sure`, `parse_reached`), the format line with the
revision of the code that writes the graph (`order_line`, `producer`, `producer_files`,
`format_refused`, `order_refused`) and the files the order step read with their digests
(`read_source`, `file_digest`, `read_entries`, `sources_changed`). The library tree's roots the
format line records are sweep_graph.py's (`LIB_ROOTS`, `ROOTS_WORDS`), read when a line is written
or checked."""
import hashlib
import io
import pathlib
import re


# `reach_entries`' line of an entry `:-`: the node's definition is no universe definition at its
# path
NO_DEF = 0


def own_entries(own: str) -> list[tuple[str, int | None, int | None, bool]]:
    """order.tsv's `own` cell read back (`Graph.own_launches`' entries): (name, the line of its
    definition, the code offset of its `def`, whether a chain of must-edges launches it) of each
    entry, the line and offset None for `-:-` (two or more definitions); an entry of a bare name
    (an order.tsv of an earlier step) is read as (name, None, None, False): no identity, no
    edge kind; [] for `-`."""
    out = []
    for e in (own or '-').split(','):
        if e in ('', '-'):
            continue
        n, *at = e.rstrip('?').split(':')
        line, off = (int(at[0]), int(at[1])) if len(at) == 2 and all(
            x.isdigit() for x in at) else (None, None)
        out.append((n, line, off, line is not None and not e.endswith('?')))
    return out


def own_sure(own: str, fn: str, line: str) -> int | None:
    """The code offset of the `def` of the test's own `fn` at line `line` when order.tsv's `own`
    cell (`own`, `own_entries`) has it launched through must-edges with that identity, else
    None (an entry of `fn` through a may-edge, of two or more definitions, of a bare name, or
    of another line gives no chain)."""
    return next((o for n, l, o, must in own_entries(own)
                 if n == fn and must and str(l) == str(line)), None)


def chain_files(reaches: str, own: str, test: str, fn: str, path: str, line: str) -> set[str]:
    """The files whose launch of the definition of `fn` at `path`, line `line` order.tsv puts on a
    chain of calls from the entry of the test file `test` (`Graph.entries`, `walk`): the test when
    its `reaches` cell (`reaches`, `reach_chains`) has the definition launched from the test's own
    functions through must-edges (wrapper `-`), or the definition is the test's own and its `own`
    cell (`own`) has that definition (its line) launched through must-edges (`own_sure`); each
    wrapper's file and the other files on the chains through it, of an entry at the line through
    must-edges. Empty: no chain from the entry reaches a launch of it, and no launch read is its
    witness."""
    out = {test} if path == test and own_sure(own, fn, line) is not None else set()
    for n, p, at, must, w, on in reach_chains(reaches):
        if n == fn and p == path and str(at) == str(line) and must:
            out |= {test} if w == '-' else {w.split(':', 1)[0], *(f.split(':', 1)[0] for f in on)}
    return out


def may_only(reaches: str, own: str, test: str, fn: str, path: str, line: str) -> bool:
    """Whether order.tsv's `reaches` and `own` cells of the test file `test` put a launch of the
    definition of `fn` at `path`, line `line` on chains from the test's entry only through a
    may-edge: no chain of must-edges (`chain_files` empty) and an entry of it with `?` (a `reaches`
    entry of the name, path and line, or an `own` entry of the name and line when the definition
    is the test's): a `source candidate` (`witness_row`)."""
    if chain_files(reaches, own, test, fn, path, line):
        return False
    return (path == test and any(n == fn and not must and str(at) == str(line)
                                 for n, at, _, must in own_entries(own))) or \
        any(n == fn and p == path and str(at) == str(line) and not must
            for n, p, at, must, _, _ in reach_chains(reaches))


def reach_chains(col: str) -> list[tuple[str, str, int | None, bool, str, list[str]]]:
    """order.tsv's `reaches` cell read back (`reached`'s entries, each chain written in full:
    `reach_cells` gives the cells so): (name, path, the line of the definition reached, `NO_DEF`
    for an entry `:-` (a definition that is no universe definition) or None for an entry with no
    line, whether the file reaches it through must-edges only (no `?`), wrapper, and the other
    files than the test's and the wrapper's holding a function on the chains through the wrapper
    to a launch of it) of each entry; [] for `-` or a missing column (an order.tsv written before
    the call graph; `format_refused` refuses an order.tsv of an earlier format)."""
    out = []
    for e in (col or '-').split(','):
        if e == '-' or '@' not in e or '<' not in e:
            continue
        n, rest = e.split('@', 1)
        p, w = rest.split('<', 1)
        w, *on = w.split('>')
        must = not p.endswith('?')
        p, _, line = p.rstrip('?').partition(':')
        at = int(line) if line.isdigit() else NO_DEF if line == '-' else None
        out.append((n, p, at, must, w, on))
    return out


def reach_entries(col: str) -> list[tuple[str, str, int | None, bool, str]]:
    """`reach_chains` of order.tsv's `reaches` column without each entry's other files on its
    chains: (name, path, line, must, wrapper) of each entry (a chain's reference `>#<k>` is read
    as no file: the heads only)."""
    return [e[:5] for e in reach_chains(col)]


# order.tsv's format line (its third line): the format its `reaches` and `own` columns are written
# in, the commit of the universe.tsv the `order` step read and the revision of the code that wrote
# its graph and cells (`producer`); `FORMAT_LINE` reads the format of any format's line
ORDER_FORMAT = 6
FORMAT_LINE = re.compile(r'# format ([0-9]+): ')
ORDER_LINE = re.compile(
    r'# format ([0-9]+): .*; universe\.tsv at modular/modular@([0-9a-f]{40}); the order step\'s '
    r'code at ([0-9a-f]{16})\.$')
# an order.tsv line naming one file `order` read: `# read<TAB>path<TAB>digest<TAB>file`
READ_LINE = '# read\t'
# an order.tsv line giving one chain's files (`order_cells`): `# chain<TAB>k<TAB>file>file...`;
# an entry of the `reaches` column ending `>#k` names it (`CHAIN_REF`)
CHAIN_LINE = '# chain\t'
CHAIN_REF = re.compile(r'>#([0-9]+)(?=[,\t\n]|$)')
# what a refusal of an order.tsv says to run
RUN_ORDER = ('run order again at this tree (`python3 scripts/safe_sweep.py order <src-root> '
             '<state> [--lib <tree>]`, the state\'s own source and library)')
# a Python module's imports of modules (`import m`, `from m import`, at a line's start): the
# traversal of the producer's files (`producer_files`) and of the witness reader's manifest
# (`sweep_proofs.manifest`)
PY_IMPORT = re.compile(r'^[ \t]*(?:from|import)[ \t]+(\w+)', re.M)
# the repository this module runs from (a snapshot's root when the witness step runs from one),
# and the modules the producer's traversal starts from: the order step's decisions (sweep_order.py:
# the test files listed, `DIRS`, and the rows, cells and files read, `order_table`), sweep_graph.py
# (the graph, `reached`, `order`, and through its import this module: `order_cells`, `order_line`)
# and the reading of universe.tsv the
# graph's nodes and definition lines are taken from (sweep_credit.py: `universe_rows`,
# `universe_keys`, `def_lines`), and each row's compile target, its `arch` column (sweep_proc.py:
# `ARCH_RULES`, `arch_of`); the witness step's snapshot holds them (`sweep_proofs.manifest`)
CODE = pathlib.Path(__file__).resolve().parent.parent
PRODUCER = ('scripts/sweep_order.py', 'scripts/sweep_graph.py', 'scripts/sweep_credit.py',
            'scripts/sweep_proc.py')


def producer_files(root: pathlib.Path = CODE) -> dict[str, bytes]:
    """The files of the code that decides order.tsv's rows under `root`, path -> bytes:
    `PRODUCER` (sweep_order.py, sweep_graph.py, sweep_credit.py and sweep_proc.py) and the
    repository Python modules they import, transitively (`PY_IMPORT`: `import m`, `from m
    import`, the file `scripts/m.py` when it is there: this module, kernel_universe.py, the
    launch scanner, and cited.py, which it imports), each file's bytes read once and its imports read from those
    bytes (`sweep_proofs.manifest`'s traversal, from these four modules)."""
    todo, seen = list(PRODUCER), {}
    while todo:
        f = todo.pop()
        if f in seen or not (root / f).is_file():
            continue
        seen[f] = b = (root / f).read_bytes()
        todo += [f'scripts/{m}.py' for m in PY_IMPORT.findall(b.decode(errors='replace'))]
    return seen


def producer(root: pathlib.Path = CODE) -> str:
    """The order step's code revision, which order.tsv's format line records (16 hex digits): the
    SHA-256 of the lines `path<TAB>sha256(bytes)<LF>` of `producer_files(root)` (sweep_order.py,
    sweep_graph.py, sweep_credit.py, sweep_proc.py and every module of scripts/ they import,
    transitively, read
    from `root`'s bytes: of the snapshot when the witness step runs from one), sorted by path, its
    first 16 hex digits: the reader revision's construction (`sweep_proofs.reader`,
    `sweep_closure.digest_files`) over these files, without the pins (lean-toolchain and
    lake-manifest.json: the graph reads no Lean file). safe_sweep.py's `cmd_order`, which is not
    among them, decides nothing of a row: it passes `order_table` its arguments (the trees,
    universe.tsv's path and the compile target's function, sweep_proc.py's `arch_of`, among them,
    whose rules write the `arch` column), writes the lines it returns and prints their counts."""
    return hashlib.sha256(''.join(f'{f}\t{hashlib.sha256(b).hexdigest()}\n'
                                  for f, b in sorted(producer_files(root).items()))
                          .encode()).hexdigest()[:16]


def order_line(commit: str, rev: str | None = None) -> str:
    """order.tsv's format line for a universe.tsv at `commit` and a graph the order step's code at
    `rev` wrote (`producer()` by default: the running code's; `ORDER_LINE` reads it back)."""
    from sweep_graph import ROOTS_WORDS
    return (f'# format {ORDER_FORMAT}: `reaches` lists each wrapper a node is reached through as '
            'its own entry (the wrapper\'s file, function and definition line), then after `>` '
            'each other file than the test\'s and the wrapper\'s holding a function on the chains '
            'through it to a launch of the node, each distinct chain once, an entry\'s `>#k` the '
            'files of its `# chain` line k, marks one reached '
            'through that wrapper only through a may-edge `?` and a definition that is no universe '
            'definition at its path `:-`, `own` names the '
            'universe names the file launches a function of its own of, and each `# read` line '
            'names a file order read (path, the SHA-256 of its bytes or - for no file, the file); '
            f'{ROOTS_WORDS}; universe.tsv at modular/modular@{commit}; the order step\'s code at '
            f'{rev or producer()}.')


def order_cells(reach: dict[str, list[str]]) -> tuple[dict[str, list[str]], list[str]]:
    """`reached`'s entries of each file (`reach`: path -> entries) as order.tsv writes them, each
    chain once: an entry's `>` and the files after it (its chain) written `>#k`, the `k`-th (from
    0) of the distinct chains of every file's entries in their text's order, and the chain `k`
    written once, in the line `# chain<TAB>k<TAB>file>file...` (`CHAIN_LINE`), the lines in `k`'s
    order; an entry with no `>` written as it is. Returns the cells and the chain lines;
    `reach_cells` reads them back."""
    tails = sorted({e[e.index('>'):] for es in reach.values() for e in es if '>' in e})
    at = {t: k for k, t in enumerate(tails)}
    cells = {p: [f'{e[:e.index(">")]}>#{at[e[e.index(">"):]]}' if '>' in e else e for e in es]
             for p, es in reach.items()}
    return cells, [f'{CHAIN_LINE}{k}\t{t[1:]}' for k, t in enumerate(tails)]


def chain_lines(text: str) -> dict[str, str]:
    """order.tsv's `# chain` lines (`CHAIN_LINE`) read back: k -> the chain's files, `>`
    between them."""
    return dict(l[len(CHAIN_LINE):].split('\t', 1) for l in text.split('\n')
                if l.startswith(CHAIN_LINE) and l.count('\t') == 2)


def own_cells(text: str) -> dict[str, str]:
    """order.tsv's `own` cells (its text) by the row's path (`-` for a row with none): the test
    file's own functions a chain from its entry launches, each with its definition's line and
    offset and its edge kind (`Graph.own_launches`; `own_entries` reads a cell back)."""
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    head = ls[0].split('\t') if ls else []
    return {(r := dict(zip(head, l.split('\t')))).get('path', '-'): r.get('own', '-')
            for l in ls[1:]}


def reach_cells(text: str) -> dict[str, str]:
    """order.tsv's `reaches` cells (its text) by the row's path, each chain written in full: an
    entry's `>#k` read as `>` and the files of the `# chain` line `k` (`order_cells`,
    `chain_lines`), what `reach_chains` and the witness step's `selected` read; `-` for a row
    with no `reaches` column. A reference no chain line gives is left as it is (`format_refused`
    refuses such an order.tsv before any step reads its cells)."""
    chains, out = chain_lines(text), {}
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    head = ls[0].split('\t') if ls else []
    for l in ls[1:]:
        r = dict(zip(head, l.split('\t')))
        out[r.get('path', '-')] = CHAIN_REF.sub(
            lambda m: '>' + chains.get(m.group(1), '#' + m.group(1)), r.get('reaches', '-'))
    return out


def file_digest(f: pathlib.Path) -> str:
    """The SHA-256 (hex) of the bytes of the file `f`, `-` when there is no file there."""
    return hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else '-'


def read_source(f: pathlib.Path) -> tuple[str | None, str]:
    """The text of the file `f` (UTF-8, undecodable bytes replaced, universal newlines: as
    `read_text(errors='replace')` reads it at a UTF-8 locale) and the SHA-256 (hex) of the bytes
    it was decoded from, one read; (None, `-`) when there is no file there."""
    if not f.is_file():
        return None, '-'
    data = f.read_bytes()
    return (io.TextIOWrapper(io.BytesIO(data), encoding='utf-8', errors='replace').read(),
            hashlib.sha256(data).hexdigest())


def read_entries(text: str) -> list[tuple[str, str, str]]:
    """order.tsv's `# read` lines (`READ_LINE`) read back: (path, digest, file) of each, in the
    file's order."""
    return [tuple(l[len(READ_LINE):].split('\t', 2)) for l in text.split('\n')
            if l.startswith(READ_LINE) and l.count('\t') == 3]


def sources_changed(text: str, where) -> str | None:
    """Why the step reading an order.tsv (its text) does not read it: a file of its `# read`
    lines (`read_entries`) whose bytes where the step reads them (`where(path, file)`, the file
    order read; None: the step does not read that path) are not at the recorded digest (`-`, no
    file: so a file the call graph found absent and now there is one too), the first such named
    with its digest now and the count of the others; None when there is none. Says `run order
    again`."""
    bad = [(p, at, now, d) for p, d, f in read_entries(text)
           if (at := where(p, pathlib.Path(f))) is not None and (now := file_digest(at)) != d]
    if not bad:
        return None
    p, at, now, d = bad[0]
    more = f' (and {len(bad) - 1} more files)' if len(bad) > 1 else ''
    return (f'{p}: its bytes at {at} are at digest {now}, order.tsv records {d}{more}: run order '
            'again')


def format_refused(text: str) -> str | None:
    """Why no step reads an order.tsv (its text) as the graph the running code writes, or None
    (`keep`, `table` through `order_refused`, and the witness step): no format line among its first
    three lines (`FORMAT_LINE`); a format other than `ORDER_FORMAT` (by design: no earlier format
    records the code that wrote its graph, so an order.tsv of an older resolver, one that missed a
    wrapper whose launch the reader then never reads, cannot be told from a current one, and every
    state of an earlier format is ordered again); a format line `ORDER_LINE` does not read; one
    that records other library roots than `LIB_ROOTS` (`ROOTS_WORDS`); a
    producer revision other than the running code's (`producer`: a graph another resolver wrote);
    or an entry's chain `>#k` that no `# chain` line gives (a file cut short). Each says what to
    run (`RUN_ORDER`)."""
    from sweep_graph import LIB_ROOTS, ROOTS_WORDS
    lines = text.split('\n')[:3]
    m = next((m for l in lines if (m := FORMAT_LINE.match(l))), None)
    if m is None:
        return f'order.tsv has no format line: {RUN_ORDER}'
    if int(m.group(1)) != ORDER_FORMAT:
        return (f'order.tsv is of format {m.group(1)}, not {ORDER_FORMAT} (format '
                f'{ORDER_FORMAT} records the revision of the code that wrote its graph, no earlier '
                f'one does): {RUN_ORDER}')
    m = next((m for l in lines if (m := ORDER_LINE.match(l))), None)
    if m is None:
        return f'order.tsv\'s format line is not format {ORDER_FORMAT}\'s: {RUN_ORDER}'
    if f'; {ROOTS_WORDS}; ' not in m.group(0):
        return (f'order.tsv\'s format line records library roots other than the running code\'s '
                f'({", ".join(LIB_ROOTS)}): {RUN_ORDER}')
    if m.group(3) != (now := producer()):
        return (f'order.tsv\'s graph was written by the order step\'s code at {m.group(3)}, the '
                f'running code is at {now}: {RUN_ORDER}')
    chains = chain_lines(text)
    if (lost := next((k for k in CHAIN_REF.findall(text) if k not in chains), None)) is not None:
        return f'order.tsv names the chain #{lost}, which no `# chain` line gives: {RUN_ORDER}'
    return None


def order_refused(text: str | None, commit: str | None) -> str | None:
    """Why an order.tsv (its text, None for no file) is not read by `keep` or `table` with the
    universe.tsv at `commit` (`universe_commit`), or None: no file; `format_refused`'s refusals
    (no format line, another format, another producer revision, a chain no line gives); or the
    format line's universe commit is not `commit` (its `:<line>` entries are lines of another
    revision's definitions). Each says what to run (`RUN_ORDER`)."""
    if text is None:
        return f'there is no order.tsv: {RUN_ORDER}'
    if (why := format_refused(text)):
        return why
    m = next(m for l in text.split('\n')[:3] if (m := ORDER_LINE.match(l)))
    if m.group(2) != commit:
        return (f'order.tsv read the universe.tsv at modular/modular@{m.group(2)}, universe.tsv '
                f'is at {commit}: {RUN_ORDER}')
    return None


def parse_reached(col: str) -> list[tuple[str, str, str]]:
    """order.tsv's `reaches` column read back: (name, path, wrapper) of each entry (`reach_entries`,
    its line and its `?` dropped); [] for `-` or a missing column (an order.tsv written before the
    call graph)."""
    return [(n, p, w) for n, p, _, _, w in reach_entries(col)]
