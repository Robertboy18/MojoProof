"""The order step's decisions (scripts/safe_sweep.py's `cmd_order` writes what `order_table`
returns, and imports every name of this module): the test files it lists (`DIRS`), the universe
names, functions and definition lines it reads them against (`universe_rows`, `universe_keys`,
`def_lines`), the call graph over them (`Graph`) and each file's `reaches` cell (`reached`, each
chain once: `order_cells`), the rows' order and columns (`order`, `Graph.own_launches`; the
compile target, the `arch` column, is the caller's function's), and the files it read with
their digests (`read_source`, `Graph.read` and universe.tsv's module files). The order step's
code revision, which order.tsv's format line records (sweep_graph.py's `producer`), is the digest
of this module, sweep_graph.py, sweep_credit.py, sweep_proc.py (the compile target's rules) and
the modules of scripts/ they import (`PRODUCER`): a change to any of these decisions moves it, and
keep, table and the witness step refuse an order.tsv the other code wrote (`format_refused`)."""
import os
import pathlib
import sys
import typing

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_graph import (  # noqa: E402
    LIB, READ_LINE, Graph, file_digest, import_closure, order, order_cells, order_line,
    read_source, reached)
from sweep_credit import (  # noqa: E402
    def_lines, universe_commit, universe_keys, universe_rows)

# the directories of an export of modular/modular whose `.mojo` files (each recursively) the
# order step lists
DIRS = ['max/kernels/test/gpu', 'max/examples']
# order.tsv's header line
ORDER_HEADER = 'rank\tpath\tbytes\tarch\tlaunches\treaches\town'


class Ordered(typing.NamedTuple):
    """What the order step writes (`order_table`): order.tsv's lines up to its last row (`rows`:
    the header, the graph's trees, the format line, then one row per file), its `# chain` lines
    (`chains`) and its `# read` lines (`reads`), with what its summary counts: the test files
    listed (`files`: path -> bytes), each file read (`read`: path -> (file, digest, `-` for none))
    and the graph (`graph`)."""
    rows: list[str]
    chains: list[str]
    reads: list[str]
    files: dict[str, int]
    read: dict[str, tuple[pathlib.Path, str]]
    graph: Graph


def pinned_tables(lib: pathlib.Path) -> bool:
    """The witness reader's pinned tables (`sweep_scope.load_pinned`) derived from the pinned files
    under `lib`, as the witness step derives them, so a pinned call the graph does not resolve
    (`DeviceContext()`, `ctx.enqueue_create_buffer(...)`, a cast) is read as the pinned library's
    (completion 3); when they are missing or of another digest (`Unpinned`, a self-test's tree),
    the tables as they were (a fixture's, or none: every such call of unknown completion, its
    later edges may-edges). Whether they were derived."""
    from sweep_scope import BUILTIN, PINNED, PINNED_AT, STD, Unpinned, load_pinned, use_pinned
    was = (dict(PINNED), dict(BUILTIN), dict(STD), dict(PINNED_AT))
    try:
        load_pinned(lib)
        return True
    except Unpinned:
        use_pinned(*was[:3])
        PINNED_AT.clear()
        PINNED_AT.update(was[3])
        return False


def order_table(src: pathlib.Path, lib: pathlib.Path | None, universe: pathlib.Path,
                arch: typing.Callable[[str], str | None]) -> Ordered | str:
    """order.tsv for the export `src` and the library tree `lib` (`src` when None) against the
    universe.tsv at `universe`: the `.mojo` files under `src`'s `DIRS` (each read once,
    `read_source`), universe.tsv's commit (its first line), names, functions and definition lines,
    the call graph `Graph(src, lib)` and each file's `reached` entries (`order_cells`), its
    universe module files added to the files the graph read; the rows in `order`'s order, each
    `rank, path, bytes, arch, launches, reaches, own` (`arch(path)`, `-` for None; `own` the
    entries `Graph.own_launches` gives of universe names: each with its definition's line and
    offset and its edge kind); and a `# read` line per file read (its path, the
    SHA-256 of the bytes read or `-` for no file, its absolute name), in path order. Returns why
    nothing is to be written instead: universe.tsv names no commit, or a file was read at two
    digests (changed while the step ran). With `lib`, the reader's pinned tables are first derived
    from its pinned files (`pinned_tables`), so the graph's sure spans read the pinned calls as the
    witness step does (`sweep_complete.completion`)."""
    if lib is not None:
        pinned_tables(lib)
    files, read = {}, {}
    for d in DIRS:
        for p in sorted((src / d).rglob('*.mojo')):
            files[k := str(p.relative_to(src))], digest = read_source(p)
            read[k] = (p, digest)
    utext = universe.read_text()
    if (commit := universe_commit(utext)) is None:
        return f'{universe} names no commit on its first line'
    rows = universe_rows(utext)
    names, fns = sorted({n for _, n, _ in rows}), set(universe_keys(rows))
    lines = {k: set(v) for k, v in def_lines(rows).items()}
    g = Graph(src, lib)
    reach, chains = order_cells({p: reached(g, p, fns, lines) for p in files})
    for p in files:     # the files and probes the witness step reads the closure through
        import_closure(g, p)
    for p in sorted({p for p, _ in fns}):
        if p not in g.read:
            g.read[p] = (g.root(p) / p, file_digest(g.root(p) / p))
    if (two := sorted(p for p, (_, d) in g.read.items() if p in read and read[p][1] != d)):
        return f'{two[0]} read at two digests (changed while order ran)'
    read.update(g.read)
    out = [ORDER_HEADER,
           f'# reaches: the call graph over {src} and the library {LIB} of {lib or src}',
           order_line(commit)]
    for i, (p, n, hits, via) in enumerate(order(files, names, reach)):
        own = [e for e in g.own_launches(p) if e.split(':', 1)[0] in names]
        out.append(f'{i}\t{p}\t{n}\t{arch(p) or "-"}\t{",".join(hits) or "-"}\t'
                   f'{",".join(via) or "-"}\t{",".join(own) or "-"}')
    reads = [f'{READ_LINE}{p}\t{d}\t{os.path.abspath(f)}' for p, (f, d) in sorted(read.items())]
    return Ordered(out, chains, reads, files, read, g)
