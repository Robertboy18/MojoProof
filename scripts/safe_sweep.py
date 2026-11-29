#!/usr/bin/env python3
"""The sweep of Modular's GPU tests for the spec-free theorem `MojoProof.Sem.Kernel.Safe`
(docs/proofs/safe.md): compile, keep, classify.

The sweep works in a state directory outside the repository (`<state>`), one file at a time, so
that every step can stop and resume:

  safe_sweep.py order <src-root> <state>
      lists the `.mojo` files under <src-root>/max/kernels/test/gpu and <src-root>/max/examples
      (an export of modular/modular at one commit) in compile order (`order`): first the files that
      launch a function of roadmap/kernels/universe.tsv by name in an `enqueue_function[...]`
      (`universe_launches`: not a function the file defines itself), then the others; within each
      group, the smaller files first.
      Writes <state>/order.tsv (`rank, path, bytes, arch, universe launches`), the target each file
      is compiled for (`arch_of`) included.
  safe_sweep.py compile <src-root> <state> --mojoc <mojoc.sh> --budget <seconds> [--cores <list>]
      compiles the files of order.tsv that <state>/compile.tsv does not list yet, in order, one at
      a time, until the budget is spent: before each, it reads `free -g` and `mpstat 5 1`, and waits
      (polling every 60 s, within the budget) while the available memory is under 400 GB or the box
      is more than 75% busy. Each compile runs `<mojoc.sh> <state>/out/<rank> <file> <arch>` (the
      Mojo binary from the environment's MOJO) under `taskset -c <cores>` and `/usr/bin/time -v`,
      and appends to compile.tsv: `path, arch, exit, seconds, peak_rss_kb, avail_gb, busy_pct,
      kernels, when`, `kernels` being the per-kernel `.nvptx.ll` files it emitted. A failed compile
      leaves its log in the output directory (`compile.log`).
  safe_sweep.py keep <src-root> <state> <dest>
      copies to <dest> every emitted per-kernel file whose one `ptx_kernel` is a specialization of a
      universe function (`universe_fn`: the kernel's name is the function's name, or starts with it
      followed by `_`; the longest such name) that the compiled file does not define itself
      (`local_defs`), one file per digest (the first in compile order), and
      writes <state>/kept.tsv (`file, source, function, kernel, sha256, arch`).
  safe_sweep.py corpus <src-root> <state> <modular-commit> <nightly>
      adds to the sweep's corpus tests/sweep/<modular-commit>/ (`scripts/corpus.py add --root
      tests/sweep`, its own MANIFEST.tsv) the smallest kept file of each (universe function, test
      file) pair (`corpus_pick`), source `modular/modular@<modular-commit>:<path>`, Mojo version
      <nightly>, lib the file of the universe function the test refers to (`fn_path`; `-` if
      <src-root> has no such file); files already in the manifest are skipped.
  safe_sweep.py revision
      prints the checker revision (`revision`: a digest of `scripts/SafeSweep.lean` and the
      repository modules it imports, transitively, with the toolchain and the manifest), the third
      argument of `lake env lean --run scripts/SafeSweep.lean <state> <files> <revision>`, which
      writes <state>/attempts.tsv (`file, sha256, kernel, revision, outcome, reason`) and
      attempts again every kept row whose file's digest and kernel have no row at that revision,
      reading each file once and attempting the bytes it hashed at the row's kernel (the entry);
      when a kept file's bytes have another digest than kept.tsv records, or its kernel is none of
      the file's, it names the files, writes nothing and exits 1 (the keep step runs again
      first).
  safe_sweep.py attempt <state> <files> --workers <k>
      the attempt step in k (1 to 8) fresh `lake env lean --run scripts/SafeSweep.lean <state>
      <files> <revision> <i>/<k>` processes, all started before any loads the checker and none
      forked from a loaded one, each attempting the kept rows at the indices `i` modulo k into
      <state>/attempts.<i>.tsv, then merged into <state>/attempts.tsv (`cmd_attempt`), and a row
      `revision, tree, attempts, workers, seconds` appended to <state>/runs.tsv; prints each
      worker's exit, time and peak RSS, and the count with the revision and the tree. One such job
      runs under tools/mbuild.sh at a 24G cap with 6 workers (each holds the checker's modules,
      3.3 to 3.4 GB at peak).
  safe_sweep.py table <src-root> <state> <modular-commit> <nightly> <round> [--files <dir>]
      writes roadmap/kernels/sweep.tsv (`table`) from order.tsv, compile.tsv, kept.tsv and
      attempts.tsv, each kept file by its attempt at its digest, its kernel and the current
      revision, after
      hashing each kept file under <dir> (default <state>/kept): when one's bytes have another
      digest than kept.tsv records, it names the files, writes nothing and exits 1; each
      universe function keyed by (source path, name): a test file's launch or specialization of a
      name is of the function `fn_path` resolves from the file's imports under <src-root>; its
      header names the tree the table is written at (`tree`) and says what its rows count
      (`counts`): the rows, the kept files' rows attempted at the current checker revision and the
      trees the attempt step made those attempts at (runs.tsv, `ran_at`), by outcome, the rest,
      and the rows its `theorem` column annotates, the theorems supplied for each digest
      (`supplied`), read from roadmap/llvm-ir/.
  safe_sweep.py --self-test
      exits 1 unless `universe_fn`, `arch_of`, `order`, `universe_rows`, `fn_path`, `table`,
      `counts`, `ran_at`, `supplied`, `merge_attempts` and `revision` give the expected results
      on the cases
      `self_test` lists.

The outcome of a (universe function, its path, file, specialization, digest) row of sweep.tsv is
the sweep's own, one of: `importer refusal` (the importer's message), `automation failure`
(where the automation stopped), `counterexample` (a race, an out-of-bounds access, a deadlock or a
nontermination the checker found), and for a file with no kept specialization of that function
`not compiled` (the round's budget ended before it, the target is not NVIDIA, or the file built
and emitted no specialization of it), `the file does not build` (the compile's exit and first
error line); a universe function that no compiled file specializes gets one row with `no test
launches it` when no listed file launches it by name, else the outcome of those files. The
attempt proves nothing, so no row is `proved` (the outcome is kept in the vocabulary, `OUTCOMES`,
for a checker that does). Its last column, `theorem`, is apart: the theorems a test module
supplies for the row's digest (`supplied`: a spec-free theorem, `Kernel.Safe` or `mojo_safe`'s
`n.apart`, with a witness that has the address check, bound to the file by the built
environment), or `-`; a supplied theorem never changes the outcome, and an
outcome never hides a theorem.
"""
import collections
import hashlib
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import kernel_universe  # noqa: E402  (read only: its launch scanner)

ROOT = pathlib.Path(__file__).resolve().parent.parent
UNIVERSE = ROOT / 'roadmap' / 'kernels' / 'universe.tsv'
SWEEP = ROOT / 'roadmap' / 'kernels' / 'sweep.tsv'
DIRS = ['max/kernels/test/gpu', 'max/examples']
KERNEL = re.compile(r'^define [^@]*ptx_kernel [^@]*@([\w.$-]+)\(', re.M)
MIN_AVAIL_GB = 400
MAX_BUSY = 75.0
COMPILE_COLS = ['path', 'arch', 'exit', 'seconds', 'peak_rss_kb', 'avail_gb', 'busy_pct', 'kernels',
                'when']
OUTCOMES = ['proved', 'importer refusal', 'automation failure', 'counterexample', 'not compiled',
            'no test launches it', 'the file does not build']


def universe_rows(text: str) -> list[tuple[str, str]]:
    """The functions of universe.tsv's text, each keyed by (source path, name) (its `path` and
    `name` columns, comment lines skipped), in the file's order, without repetition: two functions
    of one name in two files are two rows."""
    out = []
    for line in text.split('\n'):
        cols = line.split('\t')
        if line.startswith('#') or len(cols) < 5 or cols[0] == 'name':
            continue
        if (cols[2], cols[0]) not in out:
            out.append((cols[2], cols[0]))
    return out


def universe_names(text: str) -> list[str]:
    """The function names of universe.tsv's text (`universe_rows`' names), sorted, without
    repetition: the names a test launches or a kernel specializes."""
    return sorted({n for _, n in universe_rows(text)})


IMPORT = re.compile(r'^\s*from\s+([\w.]+)\s+import\s+(\([^)]*\)|[^\n]*)'
                    r'|^\s*import\s+([\w.]+)', re.M)


def imports(text: str) -> list[tuple[str, set[str] | None]]:
    """The modules a Mojo file imports, outside comments and strings: (module, the names `from
    module import ...` brings, `as` renamings by their original name, `*` kept) for a `from`
    import, (module, None) for `import module`."""
    out = []
    for m in IMPORT.finditer(kernel_universe.mojo_code(text)):
        if m.group(3):
            out.append((m.group(3), None))
            continue
        names = {w.split()[0] for w in re.sub(r'[()]', ' ', m.group(2)).split(',') if w.split()}
        out.append((m.group(1), names))
    return out


def module_matches(path: str, module: str) -> bool:
    """Whether the Mojo file at `path` is the module `module` (`a.b.c`): the path, without
    `.mojo` and a final `/__init__`, ends with `/a/b/c` or is `a/b/c`."""
    stem = re.sub(r'(/__init__)?\.mojo$', '', path)
    tail = module.replace('.', '/')
    return stem == tail or stem.endswith('/' + tail)


def fn_path(name: str, text: str, paths: list[str]) -> str | None:
    """The universe function of name `name` that a Mojo file with text `text` refers to, given the
    source paths of the universe's functions of that name (`paths`): the one path when there is
    one, else the one path among them of a module the file imports `name` from (or imports whole),
    else None (the file's imports do not say which)."""
    if len(paths) == 1:
        return paths[0]
    hit = {p for p in paths for mod, ns in imports(text)
           if module_matches(p, mod) and (ns is None or name in ns or '*' in ns)}
    return hit.pop() if len(hit) == 1 else None


def revision(root: pathlib.Path, script: str = 'scripts/SafeSweep.lean') -> str:
    """The checker revision the attempt runs at: the first 16 hexadecimal digits of the SHA-256
    digest of the lines `path<TAB>sha256(file)` (sorted by path, each ending in a line break) of
    `script`, of every repository module it imports, transitively (`import A.B` is the file
    `A/B.lean` under `root` when it exists: the importer, the block checker and the spec-free
    mode, with everything they import), and of `lean-toolchain` and `lake-manifest.json` (the
    Lean release and the dependencies' commits). A digest of the sources, not a commit: a change
    to any of those files, committed or not, is a new revision."""
    todo, seen = [script], set()
    while todo:
        f = todo.pop()
        if f in seen:
            continue
        seen.add(f)
        for m in re.finditer(r'^import\s+([\w.]+)', (root / f).read_text(), re.M):
            g = m.group(1).replace('.', '/') + '.lean'
            if (root / g).is_file():
                todo.append(g)
    seen |= {f for f in ('lean-toolchain', 'lake-manifest.json') if (root / f).is_file()}
    lines = ''.join(f'{f}\t{hashlib.sha256((root / f).read_bytes()).hexdigest()}\n'
                    for f in sorted(seen))
    return hashlib.sha256(lines.encode()).hexdigest()[:16]


def universe_fn(kernel: str, names: list[str]) -> str | None:
    """The universe function kernel `kernel` specializes: the longest name `n` of `names` with
    `kernel == n` or `kernel` starting with `n + '_'` (kernel_universe.proved_functions' rule), or
    None."""
    hit = [n for n in names if kernel == n or kernel.startswith(n + '_')]
    return max(hit, key=len) if hit else None


ARCH_RULES = [
    (re.compile(r'amd|mi300|mi355|rdna|cdna|apple|metal|hip_', re.I), None),
    (re.compile(r'sm100|sm_100|blackwell|b200|tcgen05|umma|sm120|gb10|rtx5090', re.I), 'sm_100a'),
    (re.compile(r'sm90|sm_90|hopper|h100|wgmma|tma|cluster|multistage', re.I), 'sm_90a'),
]


def arch_of(path: str) -> str | None:
    """The target a test file is compiled for, from its path: None (not compiled: an AMD or Apple
    test) for a path naming those targets, `sm_100a` for one naming Blackwell, `sm_90a` for one
    naming Hopper, its TMA or clusters, or the multistage GEMM (as the corpus's rows were),
    `sm_80` otherwise."""
    for pat, arch in ARCH_RULES:
        if pat.search(path):
            return arch
    return 'sm_80'


def local_defs(text: str) -> set[str]:
    """The names of the functions a Mojo file defines itself (`kernel_universe.DEF`, outside
    comments and strings)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    return {m.group(1) for line in lines if (m := kernel_universe.DEF.match(line))}


def universe_launches(text: str, names: list[str]) -> list[str]:
    """The universe functions a Mojo file launches by name: each `enqueue_function[...]` name,
    through the nearest alias above it (`kernel_universe.resolve_in`), that is a universe name and
    not a function the file defines itself (a test's own `kernel`), sorted, without repetition."""
    own = local_defs(text)
    known = set(names) | own
    lines = kernel_universe.mojo_code(text).split('\n')
    out = set()
    for ln, n in kernel_universe.launches(text)[0]:
        t = kernel_universe.resolve_in(lines, ln, n, known)
        if t is not None and t not in own and t in names:
            out.add(t)
    return sorted(out)


def order(files: dict[str, str], names: list[str]) -> list[tuple[str, int, list[str]]]:
    """The compile order of `files` (path -> text): (path, bytes, the universe functions it
    launches by name), the files that launch one first, the smaller files first within each group,
    then by path."""
    rows = []
    for p, text in files.items():
        rows.append((p, len(text.encode()), universe_launches(text, names)))
    return sorted(rows, key=lambda r: (not r[2], r[1], r[0]))


def read_tsv(path: pathlib.Path) -> list[dict]:
    """The rows of a TSV file with a header line, as dicts; [] if the file is missing."""
    if not path.exists():
        return []
    lines = path.read_text().split('\n')
    head = lines[0].split('\t')
    return [dict(zip(head, l.split('\t'))) for l in lines[1:] if l and not l.startswith('#')]


def cmd_order(src: pathlib.Path, state: pathlib.Path) -> int:
    files = {}
    for d in DIRS:
        for p in sorted((src / d).rglob('*.mojo')):
            files[str(p.relative_to(src))] = p.read_text(errors='replace')
    names = universe_names(UNIVERSE.read_text())
    state.mkdir(parents=True, exist_ok=True)
    out = ['rank\tpath\tbytes\tarch\tlaunches']
    for i, (p, n, hits) in enumerate(order(files, names)):
        out.append(f'{i}\t{p}\t{n}\t{arch_of(p) or "-"}\t{",".join(hits) or "-"}')
    (state / 'order.tsv').write_text('\n'.join(out) + '\n')
    hits = sum(1 for line in out[1:] if not line.endswith('\t-'))
    print(f'{len(files)} files, {hits} launch a universe function by name')
    return 0


def box() -> tuple[int, float]:
    """The available memory in GB (`free -g`) and the busy percentage (100 minus mpstat's idle over
    5 s)."""
    free = subprocess.run(['free', '-g'], capture_output=True, text=True).stdout
    mp = subprocess.run(['mpstat', '5', '1'], capture_output=True, text=True).stdout
    free, mp = free.split('\n')[1].split(), mp.strip().split('\n')[-1]
    return int(free[6]), round(100.0 - float(mp.split()[-1]), 1)


def cmd_compile(src: pathlib.Path, state: pathlib.Path, mojoc: str, budget: float,
                cores: str) -> int:
    start = time.time()
    done = {r['path'] for r in read_tsv(state / 'compile.tsv')}
    todo = [r for r in read_tsv(state / 'order.tsv') if r['path'] not in done and r['arch'] != '-']
    log = state / 'compile.tsv'
    if not log.exists():
        log.write_text('\t'.join(COMPILE_COLS) + '\n')
    n = 0
    for r in todo:
        while True:
            avail, busy = box()
            if avail >= MIN_AVAIL_GB and busy <= MAX_BUSY:
                break
            print(f'waiting: {avail} GB available, {busy}% busy', flush=True)
            if time.time() - start + 60 > budget:
                return 0
            time.sleep(60)
        if time.time() - start > budget:
            break
        out = state / 'out' / r['rank']
        if out.exists():
            shutil.rmtree(out)
        out.mkdir(parents=True)
        t0 = time.time()
        p = subprocess.run(['taskset', '-c', cores, '/usr/bin/time', '-v', mojoc, str(out),
                            str(src / r['path']), r['arch']], capture_output=True, text=True)
        secs = round(time.time() - t0, 1)
        text = p.stdout + p.stderr
        (out / 'compile.log').write_text(text)
        rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', text)
        ks = sorted(f.name for f in out.glob('*.nvptx.ll'))
        # mojoc.sh's exit is that of its last command: the compile failed when it emitted no `.ll`.
        ok = (out / (pathlib.Path(r['path']).stem + '.ll')).exists()
        with log.open('a') as f:
            f.write('\t'.join([r['path'], r['arch'], '0' if ok else '1', str(secs),
                               rss.group(1) if rss else '-', str(avail), str(busy),
                               ','.join(ks) or '-',
                               time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())]) + '\n')
        for f in out.glob('*.mojo'):
            f.unlink()
        n += 1
        print(f'{r["rank"]} {r["path"]} {r["arch"]}: {"ok" if ok else "FAILED"} {secs}s '
              f'{rss.group(1) if rss else "-"} kB, {len(ks)} kernels', flush=True)
    print(f'compiled {n} files in {round(time.time() - start)} s')
    return 0


def kernel_of(text: str) -> str | None:
    """The one `ptx_kernel` of a per-kernel file's text, or None."""
    ks = KERNEL.findall(text)
    return ks[0] if len(ks) == 1 else None


def cmd_keep(src_root: pathlib.Path, state: pathlib.Path, dest: pathlib.Path) -> int:
    names = universe_names(UNIVERSE.read_text())
    own: dict[str, set[str]] = {}
    ranks = {r['path']: r['rank'] for r in read_tsv(state / 'order.tsv')}
    seen = set()
    rows = ['file\tsource\tfunction\tkernel\tsha256\tarch']
    dest.mkdir(parents=True, exist_ok=True)
    for c in sorted(read_tsv(state / 'compile.tsv'), key=lambda c: int(ranks[c['path']])):
        if c['kernels'] == '-':
            continue
        for k in c['kernels'].split(','):
            f = state / 'out' / ranks[c['path']] / k
            text = f.read_text()
            kern = kernel_of(text)
            fn = universe_fn(kern, names) if kern else None
            if fn is not None and fn in own.setdefault(c['path'], local_defs(
                    (src_root / c['path']).read_text(errors='replace') if src_root else '')):
                fn = None
            digest = hashlib.sha256(f.read_bytes()).hexdigest()
            if fn is None or digest in seen:
                continue
            seen.add(digest)
            shutil.copyfile(f, dest / k)
            rows.append(f'{k}\t{c["path"]}\t{fn}\t{kern}\t{digest}\t{c["arch"]}')
    (state / 'kept.tsv').write_text('\n'.join(rows) + '\n')
    print(f'kept {len(rows) - 1} files')
    return 0


def corpus_pick(kept: list[dict], sizes: dict[str, int]) -> list[dict]:
    """The kept rows the sweep's corpus holds: for each (function, source) pair, the row of the
    smallest file (`sizes`: file name -> bytes), the first in `kept`'s order among equals."""
    best: dict[tuple[str, str], dict] = {}
    for k in kept:
        key = (k['function'], k['source'])
        if key not in best or sizes[k['file']] < sizes[best[key]['file']]:
            best[key] = k
    return sorted(best.values(), key=lambda k: k['file'])


def cmd_corpus(src: pathlib.Path, state: pathlib.Path, commit: str, nightly: str) -> int:
    kept = read_tsv(state / 'kept.tsv')
    files = state / 'kept'
    sizes = {k['file']: (files / k['file']).stat().st_size for k in kept}
    where = where_in(src, universe_rows(UNIVERSE.read_text()))
    root = ROOT / 'tests' / 'sweep'
    have = {r['path'] for r in read_tsv(root / 'MANIFEST.tsv')}
    n = size = 0
    for k in corpus_pick(kept, sizes):
        size += sizes[k['file']]
        if f'{commit}/{k["file"]}' in have:
            continue
        lp = where(k['function'], k['source']) or '-'
        p = subprocess.run([sys.executable, str(ROOT / 'scripts' / 'corpus.py'), 'add', '--root',
                            'tests/sweep', '--mojo', nightly,
                            '--lib', lp if (src / lp).is_file() else '-', commit,
                            str(src / k['source']), f'modular/modular@{commit}:{k["source"]}',
                            f'--emit llvm --target-accelerator {k["arch"]}',
                            str(files / k['file'])],
                           capture_output=True, text=True)
        if p.returncode != 0:
            print(f'{k["file"]}: corpus.py add failed: {(p.stdout + p.stderr).strip()}')
            return 1
        n += 1
    print(f'added {n} files; the sweep corpus holds {size} bytes of kept files')
    return 0


def first_error(log: str) -> str:
    """The first line of a compile log that says `error`, shortened, or `exit` and nothing else."""
    for line in log.split('\n'):
        if 'error' in line.lower():
            return re.sub(r'\s+', ' ', line.split('error:', 1)[-1]).strip()[:160]
    return 'no error line'


def supplied(programs: str, kinds: str, witnesses: str,
             digest) -> dict[tuple[str, str], list[str]]:
    """The theorems supplied for each (digest, entry), the entry a kernel's name in its file, read
    from the elaborated environment through the tables scripts/L3Programs.lean writes from the built
    modules (roadmap/llvm-ir/programs.tsv, kinds.tsv and witnesses.tsv, which the gate checks
    against the build with `--check`), never from a module's text: a theorem `T` with a programs.tsv
    row (`theorem, module, program, file, sha256, entry`) whose file is under `tests/sweep/` and
    whose bytes have the row's digest now (`digest(file)`, the file's SHA-256; the row's digest is
    the one the imported program constant records, which `mojo_import` checked against the file),
    whose kinds.tsv row (`theorem, program, entry, kind`) at that program and entry is `safe` (its
    relation constant `True` or the address check), and which has a witness in witnesses.tsv at that
    program and entry with the address check (a row `theorem, witness, check, program, function,
    entry` whose witness is a theorem in the witness form, not `-`, whose `check` column is `apart`:
    its observed blocks are apart, and whose `program` and `entry` are the row's: the witness
    observes a run of that kernel of that program), gives that (digest, entry) `T (witness W)`, one
    per such witness, sorted. So a witness at a choice whose blocks overlap supplies nothing, a
    theorem about two programs whose witness runs one supplies nothing at the other's digest, a
    theorem about two kernels of one file whose witness runs one supplies nothing at the other's
    entry, a row whose entry is `-` (an open function) is supplied by no witness, and a `mojo_safe`
    in a comment, a string or a refused twin under `#guard_msgs` adds no declaration and supplies
    nothing; a theorem with a `safe` term at one kernel of a file and a `correct` one at another is
    supplied at the first only. Rows of the older formats (five columns, no entry; kinds.tsv's
    three, no entry) are read as no row."""
    def rows(text: str, n: int) -> list[list[str]]:
        out = []
        for line in text.split('\n')[1:]:
            cols = line.split('\t')
            if line and not line.startswith('#') and len(cols) == n:
                out.append(cols)
        return out
    safe = {(r[0], r[1], r[2]) for r in rows(kinds, 4) if r[3] == 'safe'}
    wit = collections.defaultdict(list)
    for th, w, c, prog, _, entry in rows(witnesses, 6):
        if w != '-' and c == 'apart' and entry != '-':
            wit[th, prog, entry].append(w)
    out = collections.defaultdict(set)
    for th, _, prog, fp, sha, entry in rows(programs, 6):
        if not fp.startswith('tests/sweep/') or (th, prog, entry) not in safe:
            continue
        if not wit[th, prog, entry] or digest(fp) != sha:
            continue
        for w in wit[th, prog, entry]:
            out[sha, entry].add(f'{th} (witness {w})')
    return {d: sorted(v) for d, v in out.items()}


def table(fns: list[tuple[str, str]], where, order_rows: list[dict], compiled: list[dict],
          kept: list[dict], attempts: list[dict], rev: str, logs: dict[str, str],
          header: str, now, theorems: dict[tuple[str, str], list[str]] | None = None,
          ran: list[str] | None = None) -> str:
    """sweep.tsv's text (the module docstring's outcomes), its functions keyed by (source path,
    name) (`fns`, `universe_rows`), `where(name, test file)` naming the path of the function a
    test file refers to by that name (`fn_path`, `-` when its imports do not say which): a row
    per kept file, by the outcome of its attempt at its digest, its kernel (the row's entry) and
    the checker revision `rev` (`automation failure` with reason `not attempted at revision
    <rev>` when attempts.tsv has no row with that digest, kernel and revision: an attempt at
    another revision, at another digest or at another kernel of the file is not reused; a row of
    the older format, with no kernel, is none), per (function, compiled file with no kept
    specialization of it) when the file launches the function by name, per (function, file not
    compiled or failed) for the files that launch it by name, and one row per universe function
    with none of those. The last column, `theorem`, is a kept file's supplied theorems at its
    digest and kernel (`theorems`, from `supplied`: `T (witness W)`, joined by `; `) or `-`: the
    sweep's own outcome and a supplied theorem are two columns, and neither overrides the other
    (a file whose attempt failed and that has a theorem is reported as both). It fails closed on
    a stale keep: `now(file)` is the digest of a kept file's bytes now (None for no file), and
    when it is not the digest its kept.tsv row records for some kept file, it raises ValueError
    naming each such file and gives no table (the row's digest, function, kernel and attempt
    describe bytes that are gone, so the keep step must run again). The first line is `header`,
    then a space and `counts` of the rows, the attempts at `rev` and `ran` (the trees the attempt
    step made them at, `ran_at`)."""
    stale = [f'{k["file"]}: bytes at digest {now(k["file"])}, kept.tsv records {k["sha256"]}'
             for k in kept if now(k['file']) != k['sha256']]
    if stale:
        raise ValueError('; '.join(stale) + '; kept.tsv is stale: run `safe_sweep.py keep` again')
    rows = []
    theorems = theorems or {}
    by_key = {(a['sha256'], a.get('kernel'), a['revision']): a for a in attempts}
    comp = {c['path']: c for c in compiled}
    has = collections.defaultdict(list)
    none = {'outcome': 'automation failure', 'reason': f'not attempted at revision {rev}'}
    tried: collections.Counter = collections.Counter()
    for k in kept:
        a = by_key.get((k['sha256'], k['kernel'], rev), none)
        if a is not none:
            tried[a['outcome']] += 1
        fp = where(k['function'], k['source']) or '-'
        rows.append((k['function'], fp, k['source'], k['kernel'], k['sha256'], a['outcome'],
                     a['reason'], '; '.join(theorems.get((k['sha256'], k['kernel']), [])) or '-'))
        has[fp, k['function']].append(k['source'])
    launched = collections.defaultdict(list)
    for r in order_rows:
        for n in (r['launches'].split(',') if r['launches'] != '-' else []):
            launched[where(n, r['path']) or '-', n].append(r)
    names = {n for _, n in fns}
    for fp, n in sorted(set(fns) | {(fp, n) for fp, n in launched if fp == '-' and n in names}):
        for r in launched.get((fp, n), []):
            if r['path'] in has[fp, n]:
                continue
            c = comp.get(r['path'])
            if r['arch'] == '-':
                out, why = 'not compiled', 'an AMD or Apple test'
            elif c is None:
                out, why = 'not compiled', 'not reached this round'
            elif c['exit'] != '0':
                out, why = 'the file does not build', first_error(logs.get(r['path'], ''))
            else:
                out = 'not compiled'
                why = f'the file built at {c["arch"]} and emitted no specialization of it'
            rows.append((n, fp, r['path'], '-', '-', out, why, '-'))
        if fp != '-' and not has[fp, n] and not launched.get((fp, n)):
            why = ('no listed file launches it by name' if not any(
                m == n for _, m in launched) else 'the files that launch its name launch '
                'another function of that name, or do not say which')
            rows.append((n, fp, '-', '-', '-', 'no test launches it', why, '-'))
    rows.sort()
    return header + ' ' + counts(rows, tried, rev, ran or []) + \
        '\nfunction\tpath\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n' + \
        ''.join('\t'.join(r) + '\n' for r in rows)


def counts(rows: list[tuple[str, ...]], tried: collections.Counter, rev: str,
           ran: list[str]) -> str:
    """What sweep.tsv's rows count, for its header: the rows; the kept files' rows (a digest in
    the `sha256` column, one row per kept file and kernel), split into those attempted at
    checker revision `rev` (`tried`, by outcome: each such row's outcome is its attempt's) and
    those not attempted at it; the trees the attempt step at `rev` ran at (`ran`; `a tree
    runs.tsv does not record` when empty); the rows of no kept file, by outcome; and the kept
    rows the `theorem` column annotates, by outcome (each is counted at its own outcome too: a
    supplied theorem is not an outcome)."""
    kept = [r for r in rows if r[4] != '-']
    other = collections.Counter(r[5] for r in rows if r[4] == '-')
    sup = collections.Counter(r[5] for r in kept if r[7] != '-')
    n = sum(tried.values())

    def by(c: collections.Counter, outs: list[str]) -> str:
        return ', '.join(f'{o} {c[o]}' for o in outs)
    at = (('tree ' if len(ran) == 1 else 'trees ') + ', '.join(ran)) if ran else \
        'a tree runs.tsv does not record'
    return (f'{len(rows)} rows. {len(kept)} rows of kept files (a digest and a kernel each): {n} '
            f'attempted at checker revision {rev} (the attempt step at {at}), by outcome '
            f'{by(tried, OUTCOMES[:4])}; {len(kept) - n} not attempted at that revision '
            f'(automation failure, reason `not attempted at revision {rev}`). '
            f'{len(rows) - len(kept)} rows of no kept file, by outcome {by(other, OUTCOMES[4:])}. '
            f'The theorem column annotates {sum(sup.values())} of the kept files\' rows '
            f'({by(sup, sorted(sup)) or "none"}), each counted at its outcome above: a supplied '
            'theorem is not an outcome.')


def ran_at(runs: str, rev: str) -> list[str]:
    """The trees at which the attempt step made attempts at checker revision `rev`: the `tree` of
    each row of `runs` (<state>/runs.tsv's text, `revision, tree, attempts, workers, seconds`,
    one row per `cmd_attempt`) at `rev` with at least one attempt, in order, each once."""
    out = []
    for line in runs.split('\n')[1:]:
        cols = line.split('\t')
        if len(cols) == 5 and cols[0] == rev and cols[2].isdigit() and int(cols[2]) > 0 \
                and cols[1] not in out:
            out.append(cols[1])
    return out


def where_in(src: pathlib.Path, fns: list[tuple[str, str]]):
    """`fn_path` at the test files under `src` (read once each): the path of the universe function
    of a name that a test file refers to, or None."""
    paths = collections.defaultdict(list)
    for fp, n in fns:
        paths[n].append(fp)
    texts: dict[str, str] = {}

    def where(name: str, test: str) -> str | None:
        if test not in texts:
            f = src / test
            texts[test] = f.read_text(errors='replace') if f.is_file() else ''
        return fn_path(name, texts[test], paths.get(name, []))
    return where


def tree(root: pathlib.Path) -> str:
    """The repository tree at `root`: its `git rev-parse HEAD`, with ` (uncommitted changes)` when
    `git status --porcelain -uno` lists a tracked file, or `unknown` outside a repository."""
    head = subprocess.run(['git', '-C', str(root), 'rev-parse', 'HEAD'], capture_output=True,
                          text=True)
    if head.returncode != 0:
        return 'unknown'
    st = subprocess.run(['git', '-C', str(root), 'status', '--porcelain', '-uno'],
                        capture_output=True, text=True)
    return head.stdout.strip() + (' (uncommitted changes)' if st.stdout.strip() else '')


def cmd_table(src: pathlib.Path, state: pathlib.Path, files: pathlib.Path, commit: str,
              nightly: str, rnd: str) -> int:
    """Writes roadmap/kernels/sweep.tsv (`table`), the kept files' bytes read under `files`;
    writes nothing and returns 1 when a kept file's bytes have another digest than kept.tsv
    records."""
    fns = universe_rows(UNIVERSE.read_text())
    order_rows = read_tsv(state / 'order.tsv')
    ranks = {r['path']: r['rank'] for r in order_rows}
    compiled = read_tsv(state / 'compile.tsv')
    logs = {}
    for c in compiled:
        lf = state / 'out' / ranks[c['path']] / 'compile.log'
        logs[c['path']] = lf.read_text() if lf.exists() else ''
    rev, here = revision(ROOT), tree(ROOT)
    header = (f'# The breadth sweep at modular/modular@{commit}, Mojo {nightly}, round {rnd}, '
              f'written by scripts/safe_sweep.py table at tree {here}: {len(order_rows)} test '
              f'files ordered, {len(compiled)} compiled this round; the theorem column from '
              'roadmap/llvm-ir/ (scripts/L3Programs.lean).')
    runs = state / 'runs.tsv'
    ran = ran_at(runs.read_text() if runs.exists() else '', rev)
    ir = ROOT / 'roadmap' / 'llvm-ir'

    def digest(p: str) -> str:
        f = ROOT / p
        return hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else '-'
    theorems = supplied((ir / 'programs.tsv').read_text(), (ir / 'kinds.tsv').read_text(),
                        (ir / 'witnesses.tsv').read_text(), digest)
    def now(f: str) -> str | None:
        p = files / f
        return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
    try:
        text = table(fns, where_in(src, fns), order_rows, compiled, read_tsv(state / 'kept.tsv'),
                     read_tsv(state / 'attempts.tsv'), rev, logs, header, now, theorems, ran)
    except ValueError as e:
        print(f'table: {e}; {SWEEP} not written')
        return 1
    SWEEP.write_text(text)
    rows = [l.split('\t') for l in text.split('\n')[2:] if l]
    by = collections.Counter(r[5] for r in rows)
    print(f'at checker revision {rev}, tree {here}: '
          + ', '.join(f'{o} {by[o]}' for o in OUTCOMES)
          + f'; with a supplied theorem {sum(r[7] != "-" for r in rows)}')
    return 0


def merge_attempts(old: str, parts: list[str]) -> str:
    """attempts.tsv's text after a sharded attempt step: the header, the rows of `old` (the file
    before the step) that no row of `parts` (the shards' new rows, each file's text with its
    header) has at the same digest, kernel and revision, then the new rows in shard order; rows
    of the older formats (five columns, no kernel; three) are dropped."""
    head = 'file\tsha256\tkernel\trevision\toutcome\treason\n'

    def body(text: str) -> list[str]:
        return [l for l in text.split('\n')[1:] if l and len(l.split('\t')) == 6]
    new = [l for p in parts for l in body(p)]
    keys = {tuple(l.split('\t')[1:4]) for l in new}
    kept = [l for l in body(old) if tuple(l.split('\t')[1:4]) not in keys]
    return head + ''.join(l + '\n' for l in kept + new)


def cmd_attempt(state: pathlib.Path, files: pathlib.Path, workers: int) -> int:
    """The attempt step in `workers` (1 to 8) fresh processes: each `lake env lean --run
    scripts/SafeSweep.lean <state> <files> <revision> <i>/<workers>` under `/usr/bin/time -v`,
    all started before any of them loads the checker (this process loads nothing large and starts
    no other), then their rows merged into <state>/attempts.tsv (`merge_attempts`) and the run
    recorded in <state>/runs.tsv (`revision, tree, attempts, workers, seconds`; `ran_at`). Prints
    each worker's exit, seconds and peak RSS, and the counts with the revision and the tree."""
    if not 1 <= workers <= 8:
        print('attempt: --workers must be 1 to 8')
        return 2
    rev, here = revision(ROOT), tree(ROOT)
    start = time.time()
    procs = []
    for i in range(workers):
        for f in (state / f'attempts.{i}.tsv', state / f'attempt.{i}.log'):
            f.unlink(missing_ok=True)
        log = open(state / f'attempt.{i}.log', 'w')
        procs.append((subprocess.Popen(
            ['/usr/bin/time', '-v', 'lake', 'env', 'lean', '--run', 'scripts/SafeSweep.lean',
             str(state), str(files), rev, f'{i}/{workers}'], cwd=ROOT, stdout=log,
            stderr=subprocess.STDOUT), log))
    bad = 0
    for i, (p, log) in enumerate(procs):
        p.wait()
        log.close()
        text = (state / f'attempt.{i}.log').read_text(errors='replace')
        rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', text)
        wall = re.search(r'Elapsed \(wall clock\) time \(h:mm:ss or m:ss\): (\S+)', text)
        print(f'worker {i}/{workers}: exit {p.returncode}, {wall.group(1) if wall else "?"}, '
              f'peak RSS {rss.group(1) if rss else "?"} kB')
        bad += p.returncode != 0
    if bad:
        print(f'attempt: {bad} workers failed; attempts.tsv unchanged (logs in {state})')
        return 1
    att = state / 'attempts.tsv'
    parts = [(state / f'attempts.{i}.tsv').read_text() for i in range(workers)]
    att.write_text(merge_attempts(att.read_text() if att.exists() else '', parts))
    new = sum(len(p.split('\n')) - 2 for p in parts)
    secs = time.time() - start
    runs = state / 'runs.tsv'
    if not runs.exists():
        runs.write_text('revision\ttree\tattempts\tworkers\tseconds\n')
    with open(runs, 'a') as f:
        f.write(f'{rev}\t{here}\t{new}\t{workers}\t{secs:.0f}\n')
    print(f'at checker revision {rev}, tree {here}: {new} attempts in {workers} workers, '
          f'{secs:.0f} s')
    return 0


def self_test() -> int:
    bad = 0

    def check(what, got, want):
        nonlocal bad
        if got != want:
            print(f'FAIL {what}: got {got!r}, want {want!r}')
            bad += 1
    names = ['gemv_kernel', 'gemv_kernel_vector', 'vector_addition', 'k']
    check('universe_fn exact', universe_fn('vector_addition', names), 'vector_addition')
    check('universe_fn longest', universe_fn('gemv_kernel_vector_float32_7', names),
          'gemv_kernel_vector')
    check('universe_fn prefix needs _', universe_fn('gemv_kernelx', names), None)
    check('arch amd', arch_of('max/kernels/test/gpu/linalg/test_amd_matmul_asm.mojo'), None)
    sm100 = 'max/kernels/test/gpu/linalg/test_matmul_sm100_bf16.mojo'
    check('arch sm100', arch_of(sm100), 'sm_100a')
    check('arch tma', arch_of('max/kernels/test/gpu/layout/tma/test_tma_load.mojo'), 'sm_90a')
    check('arch default', arch_of('max/examples/gpu-functions/vector_addition.mojo'), 'sm_80')
    own = 'def k():\n    pass\nctx.enqueue_function[k, k]()\n'
    check('own kernel', universe_launches(own, names), [])
    alias = 'comptime kk = mod.gemv_kernel\nctx.enqueue_function[kk, kk]()\n'
    check('alias', universe_launches(alias, names), ['gemv_kernel'])
    files = {'b.mojo': 'x' * 50 + '\nctx.enqueue_function[k, k]()\n', 'a.mojo': 'x' * 10,
             'c.mojo': '# ctx.enqueue_function[k, k]()\n',
             'd.mojo': 'ctx.enqueue_function[k, k]()\n'}
    check('order', [p for p, _, _ in order(files, names)], ['d.mojo', 'b.mojo', 'a.mojo', 'c.mojo'])
    orows = [dict(rank='0', path='d.mojo', bytes='1', arch='sm_80', launches='k'),
             dict(rank='1', path='b.mojo', bytes='2', arch='sm_80', launches='k'),
             dict(rank='2', path='e.mojo', bytes='3', arch='-', launches='vector_addition')]
    orows.append(dict(rank='3', path='f.mojo', bytes='4', arch='sm_80', launches='k'))
    comp = [dict(path='d.mojo', arch='sm_80', exit='0', kernels='d_k_1.nvptx.ll'),
            dict(path='b.mojo', arch='sm_80', exit='1', kernels='-'),
            dict(path='f.mojo', arch='sm_80', exit='0', kernels='f_other_1.nvptx.ll')]
    kept = [dict(file='d_k_1.nvptx.ll', source='d.mojo', function='k', kernel='k_1', sha256='aa',
                 arch='sm_80'),
            dict(file='d_k_2.nvptx.ll', source='d.mojo', function='k', kernel='k_2', sha256='bb',
                 arch='sm_80'),
            dict(file='d_k_3.nvptx.ll', source='d.mojo', function='k', kernel='k_3', sha256='cc',
                 arch='sm_80')]
    # the attempt at k_1 is at the current revision `r1`; k_2's at an older one; the row at k_3's
    # file name is of another digest: neither is reused
    att = [dict(file='d_k_1.nvptx.ll', sha256='aa', kernel='k_1', revision='r1',
                outcome='automation failure', reason='a loop at block %3'),
           dict(file='d_k_2.nvptx.ll', sha256='bb', kernel='k_2', revision='r0', outcome='proved',
                reason='-'),
           dict(file='d_k_3.nvptx.ll', sha256='dd', kernel='k_3', revision='r1', outcome='proved',
                reason='-')]
    fns = [('g.mojo', n) for n in names]
    lib = 'max/kernels/src/nn/attention/gpu/'
    fns += [(lib + 'mha.mojo', '_bmm0_bs'), (lib + 'mha_cross.mojo', '_bmm0_bs')]
    check('universe_rows', universe_rows(
        'name\tarea\tpath\tline\tlaunch_sites\n# c\n'
        f'_bmm0_bs\tnn\t{lib}mha.mojo\t6273\t1\n_bmm0_bs\tnn\t{lib}mha_cross.mojo\t47\t1\n'),
          [(lib + 'mha.mojo', '_bmm0_bs'), (lib + 'mha_cross.mojo', '_bmm0_bs')])
    bmm = 'from nn.attention.gpu.mha import (\n    _bmm0_bs,\n    _bmm1_bs as b1,\n)\n'
    two = [lib + 'mha.mojo', lib + 'mha_cross.mojo']
    check('fn_path by import', fn_path('_bmm0_bs', bmm, two), lib + 'mha.mojo')
    check('fn_path renamed', fn_path('_bmm1_bs', bmm, two), lib + 'mha.mojo')
    check('fn_path whole module', fn_path('_bmm0_bs', 'import nn.attention.gpu.mha_cross\n', two),
          lib + 'mha_cross.mojo')
    check('fn_path unsaid', fn_path('_bmm0_bs', '# from nn.attention.gpu.mha import _bmm0_bs\n',
                                    two), None)
    orows.append(dict(rank='4', path='h.mojo', bytes='5', arch='-', launches='_bmm0_bs'))
    texts = {'h.mojo': bmm}
    paths = collections.defaultdict(list)
    for fp, n in fns:
        paths[n].append(fp)
    at = {k['file']: k['sha256'] for k in kept}
    got = table(fns, lambda n, t: fn_path(n, texts.get(t, ''), paths[n]), orows, comp, kept, att,
                'r1', {'b.mojo': 'mojo: error: no such module\n'}, '# h', at.get)
    # the header's counts: 10 rows, 3 of kept files (k_1 attempted at r1, k_2 and k_3 not), 7 of
    # no kept file; no tree recorded, no theorem
    want = ('# h 10 rows. 3 rows of kept files (a digest and a kernel each): 1 attempted at '
            'checker revision r1 (the attempt step at a tree runs.tsv does not record), by '
            'outcome proved 0, importer refusal 0, automation failure 1, counterexample 0; 2 not '
            'attempted at that revision (automation failure, reason `not attempted at revision '
            'r1`). 7 rows of no kept file, by outcome not compiled 3, no test launches it 3, the '
            'file does not build 1. The theorem column annotates 0 of the kept files\' rows '
            '(none), each counted at its outcome above: a supplied theorem is not an outcome.\n'
            'function\tpath\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n'
            f'_bmm0_bs\t{lib}mha.mojo\th.mojo\t-\t-\tnot compiled\tan AMD or Apple test\t-\n'
            f'_bmm0_bs\t{lib}mha_cross.mojo\t-\t-\t-\tno test launches it\tthe files that '
            'launch its name launch another function of that name, or do not say which\t-\n'
            'gemv_kernel\tg.mojo\t-\t-\t-\tno test launches it\tno listed file launches it by '
            'name\t-\n'
            'gemv_kernel_vector\tg.mojo\t-\t-\t-\tno test launches it\tno listed file launches '
            'it by name\t-\n'
            'k\tg.mojo\tb.mojo\t-\t-\tthe file does not build\tno such module\t-\n'
            'k\tg.mojo\td.mojo\tk_1\taa\tautomation failure\ta loop at block %3\t-\n'
            'k\tg.mojo\td.mojo\tk_2\tbb\tautomation failure\tnot attempted at revision r1\t-\n'
            'k\tg.mojo\td.mojo\tk_3\tcc\tautomation failure\tnot attempted at revision r1\t-\n'
            'k\tg.mojo\tf.mojo\t-\t-\tnot compiled\t'
            'the file built at sm_80 and emitted no specialization of it\t-\n'
            'vector_addition\tg.mojo\te.mojo\t-\t-\tnot compiled\tan AMD or Apple test\t-\n')
    check('table', got, want)
    # supplied theorems from the elaborated environment's tables: a safe theorem with a witness at
    # a sweep file whose bytes have the row's digest; not one with no witness, of another kind, at
    # a file outside tests/sweep/, at a file whose bytes changed since the build, or whose only
    # witness has no address check (T.f: check `-`)
    progs = ('theorem\tmodule\tprogram\tfile\tsha256\tentry\n'
             'T.a.safe_at\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\tka\n'
             'T.b.safe_at\tT\tT.b.prog\ttests/sweep/c/b.ll\tee\tkb\n'
             'T.a.sound_of\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\tka\n'
             'T.d.safe_at\tT\tT.d.prog\ttests/corpus/d.ll\tcc\tka\n'
             'T.e.safe_at\tT\tT.e.prog\ttests/sweep/c/e.ll\tff\tke\n'
             'T.f.safe_at\tT\tT.f.prog\ttests/sweep/c/f.ll\thh\tkf\n')
    kinds = ('theorem\tprogram\tentry\tkind\nT.a.safe_at\tT.a.prog\tka\tsafe\n'
             'T.b.safe_at\tT.b.prog\tkb\tsafe\nT.a.sound_of\tT.a.prog\tka\tsummary\n'
             'T.d.safe_at\tT.d.prog\tka\tsafe\nT.e.safe_at\tT.e.prog\tke\tsafe\n'
             'T.f.safe_at\tT.f.prog\tkf\tsafe\n')
    wits = ('theorem\twitness\tcheck\tprogram\tfunction\tentry\n'
            'T.a.safe_at\tT.a.obs\tapart\tT.a.prog\tT.a.fn\tka\nT.b.safe_at\t-\t-\t-\t-\t-\n'
            'T.a.sound_of\tT.a.obs\tapart\tT.a.prog\tT.a.fn\tka\n'
            'T.d.safe_at\tT.d.obs\tapart\tT.d.prog\tT.d.fn\tka\n'
            'T.e.safe_at\tT.e.obs\tapart\tT.e.prog\tT.e.fn\tke\n'
            'T.f.safe_at\tT.f.obs\t-\tT.f.prog\tT.f.fn\tkf\n')
    now = {'tests/sweep/c/a.ll': 'cc', 'tests/sweep/c/b.ll': 'ee', 'tests/corpus/d.ll': 'cc',
           'tests/sweep/c/e.ll': 'gg', 'tests/sweep/c/f.ll': 'hh'}
    sup = supplied(progs, kinds, wits, now.get)
    check('supplied', sup, {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)']})
    # a module whose only `mojo_safe` is in a block comment adds no declaration: the tables the
    # build writes have no row for it, and nothing is supplied whatever the module's text says
    check('supplied: a block-comment mojo_safe', supplied(
        'theorem\tmodule\tprogram\tfile\tsha256\tentry\n', 'theorem\tprogram\tentry\tkind\n',
        'theorem\twitness\tcheck\tprogram\tfunction\tentry\n', now.get), {})
    # the older formats (programs.tsv and witnesses.tsv with no entry column) are read as no row
    check('supplied: the five-column format', supplied(
        'theorem\tmodule\tprogram\tfile\tsha256\n'
        'T.a.safe_at\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\n', kinds,
        'theorem\twitness\tcheck\tprogram\tfunction\n'
        'T.a.safe_at\tT.a.obs\tapart\tT.a.prog\tT.a.fn\n', now.get), {})
    # kinds.tsv's three-column format (no entry) is read as no row: nothing is safe
    check('supplied: the three-column kinds', supplied(
        progs, 'theorem\tprogram\tkind\nT.a.safe_at\tT.a.prog\tsafe\n', wits, now.get), {})
    # a safe theorem about two sweep programs (T.g.prog at gg2, T.h.prog at hh2) whose one
    # witness observes a run of T.g.prog only: T.g.prog's digest gets it, T.h.prog's nothing
    two = supplied(progs + 'T.gh.safe_at\tT\tT.g.prog\ttests/sweep/c/g.ll\tgg2\tkg\n'
                   'T.gh.safe_at\tT\tT.h.prog\ttests/sweep/c/h.ll\thh2\tkh\n',
                   kinds + 'T.gh.safe_at\tT.g.prog\tkg\tsafe\nT.gh.safe_at\tT.h.prog\tkh\tsafe\n',
                   wits + 'T.gh.safe_at\tT.gh.obs\tapart\tT.g.prog\tT.g.fn\tkg\n',
                   {**now, 'tests/sweep/c/g.ll': 'gg2', 'tests/sweep/c/h.ll': 'hh2'}.get)
    check('supplied: a witness of one program of two', two,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('gg2', 'kg'): ['T.gh.safe_at (witness T.gh.obs)']})
    # a safe theorem about both kernels `e1` and `e2` of one file `w.ll` (one program) whose one
    # witness observes a run of the second only: (ww, e2) gets it, (ww, e1) nothing, and the
    # table's row of the file at kernel e1 has no theorem (and no attempt: the attempt at e2 is
    # not the attempt at e1)
    ent = supplied(progs + 'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te1\n'
                   'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te2\n',
                   kinds + 'T.w.safe_at\tT.w.prog\te1\tsafe\nT.w.safe_at\tT.w.prog\te2\tsafe\n',
                   wits + 'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_1\te2\n',
                   {**now, 'tests/sweep/c/w.ll': 'ww'}.get)
    # the kinds join: a theorem with a `safe` term at kernel e2 and a `correct` one at e1 of one
    # file, witnessed with the check at both: (ww, e2) gets it, (ww, e1) nothing (its kind there
    # is no `safe`)
    kj = supplied(progs + 'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te1\n'
                  'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te2\n',
                  kinds + 'T.w.safe_at\tT.w.prog\te1\tcorrect\nT.w.safe_at\tT.w.prog\te2\tsafe\n',
                  wits + 'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_0\te1\n'
                  'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_1\te2\n',
                  {**now, 'tests/sweep/c/w.ll': 'ww'}.get)
    check('supplied: the kinds join on the entry', kj,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('ww', 'e2'): ['T.w.safe_at (witness T.w.obs)']})
    check('supplied: a witness of one entry of two', ent,
          {('cc', 'ka'): ['T.a.safe_at (witness T.a.obs)'],
           ('ww', 'e2'): ['T.w.safe_at (witness T.w.obs)']})
    wk = [dict(file='w.ll', source='d.mojo', function='k', kernel=e, sha256='ww', arch='sm_80')
          for e in ('e1', 'e2')]
    wa = [dict(file='w.ll', sha256='ww', kernel='e2', revision='r1', outcome='automation failure',
               reason='the mode applies')]
    check('table: the entry join', [l.split('\t')[3:] for l in table(
        fns, lambda n, t: None, orows, comp, wk, wa, 'r1', {}, '# h', {'w.ll': 'ww'}.get, ent
    ).split('\n') if '\tww\t' in l],
          [['e1', 'ww', 'automation failure', 'not attempted at revision r1', '-'],
           ['e2', 'ww', 'automation failure', 'the mode applies', 'T.w.safe_at (witness T.w.obs)']])
    # a stale keep through the table: kept.tsv records x.ll at aa, attempts.tsv has its attempt
    # at aa and an attempt at the bytes' new digest zz (written by a step that rehashed and went
    # on), and x.ll's bytes now have digest zz: the table names x.ll and gives no row
    xk = [dict(file='x.ll', source='d.mojo', function='k', kernel='k_9', sha256='aa',
               arch='sm_80')]
    xa = [dict(file='x.ll', sha256='aa', kernel='k_9', revision='r1',
               outcome='automation failure', reason='the mode applies'),
          dict(file='x.ll', sha256='zz', kernel='k_9', revision='r1', outcome='importer refusal',
               reason='e')]
    try:
        stale = table(fns, lambda n, t: None, orows, comp, xk, xa, 'r1', {}, '# h',
                      {'x.ll': 'zz'}.get)
    except ValueError as e:
        stale = str(e)
    check('table: a stale keep', stale.split(';')[0], 'x.ll: bytes at digest zz, kept.tsv '
          'records aa')
    check('table: a fresh keep', [l.split('\t')[4:7] for l in table(
        fns, lambda n, t: None, orows, comp, xk, xa, 'r1', {}, '# h', {'x.ll': 'aa'}.get
    ).split('\n') if '\tk_9\t' in l], [['aa', 'automation failure', 'the mode applies']])
    # a failed attempt with a supplied theorem is reported as both, neither overriding the other
    got = table(fns, lambda n, t: fn_path(n, texts.get(t, ''), paths[n]), orows, comp, kept, att,
                'r1', {'b.mojo': 'mojo: error: no such module\n'}, '# h', at.get,
                {('aa', 'k_1'): ['T.a.safe_at (witness T.a.obs)']})
    check('table: an attempt and a theorem', [l.split('\t')[5:] for l in got.split('\n')
                                              if '\taa\t' in l],
          [['automation failure', 'a loop at block %3', 'T.a.safe_at (witness T.a.obs)']])
    # the theorem is an annotation of k_1's row, counted at its outcome: still 1 attempt, 1
    # automation failure, and the attempt step's trees from runs.tsv
    runs = ('revision\ttree\tattempts\tworkers\tseconds\nr1\tt0\t0\t6\t1\nr0\tt1\t5\t6\t9\n'
            'r1\tt2\t3\t6\t9\nr1\tt3 (uncommitted changes)\t1\t6\t9\nr1\tt2\t2\t6\t9\n')
    check('ran_at', ran_at(runs, 'r1'), ['t2', 't3 (uncommitted changes)'])
    check('ran_at: no runs.tsv', ran_at('', 'r1'), [])
    rows = [tuple(l.split('\t')) for l in got.split('\n')[2:] if l]
    check('counts: a theorem and two trees', counts(
        rows, collections.Counter({'automation failure': 1}), 'r1', ran_at(runs, 'r1')),
        '10 rows. 3 rows of kept files (a digest and a kernel each): 1 attempted at checker '
        'revision r1 (the attempt step at trees t2, t3 (uncommitted changes)), by outcome proved '
        '0, importer refusal 0, automation failure 1, counterexample 0; 2 not attempted at that '
        'revision (automation failure, reason `not attempted at revision r1`). 7 rows of no kept '
        'file, by outcome not compiled 3, no test launches it 3, the file does not build 1. The '
        'theorem column annotates 1 of the kept files\' rows (automation failure 1), each counted '
        'at its outcome above: a supplied theorem is not an outcome.')
    check('table: the counts line', got.split('\n')[0], '# h ' + counts(
        rows, collections.Counter({'automation failure': 1}), 'r1', []))
    head = 'file\tsha256\tkernel\trevision\toutcome\treason\n'
    # a new row replaces the old row at its digest, kernel and revision only (y's at kernel k2
    # stays beside y2's at k); a five-column row (no kernel) is dropped
    check('merge_attempts', merge_attempts(
        head + 'x\taa\tk\tr1\to\t-\ny\tbb\tk\tr0\to\t-\ny\tbb\tk2\tr0\to\t-\n'
        'v\tdd\tr1\to\t-\n',
        [head + 'y2\tbb\tk\tr0\tp\t-\n', head + 'z\tcc\tk\tr1\tq\t-\n']),
        head + 'x\taa\tk\tr1\to\t-\ny\tbb\tk2\tr0\to\t-\ny2\tbb\tk\tr0\tp\t-\n'
        'z\tcc\tk\tr1\tq\t-\n')
    with tempfile.TemporaryDirectory() as d:
        r = pathlib.Path(d)
        (r / 'scripts').mkdir()
        (r / 'A').mkdir()
        (r / 'scripts' / 'SafeSweep.lean').write_text('import A.B\nimport Lean\n')
        (r / 'A' / 'B.lean').write_text('import A.C\n')
        (r / 'A' / 'C.lean').write_text('def c := 1\n')
        (r / 'A' / 'D.lean').write_text('def d := 1\n')
        r0 = revision(r)
        (r / 'A' / 'D.lean').write_text('def d := 2\n')
        check('revision: a file not imported', revision(r), r0)
        (r / 'A' / 'C.lean').write_text('def c := 2\n')
        check('revision: an imported file changed', revision(r) != r0, True)
    picks = corpus_pick([dict(file='x1', function='f', source='s'),
                         dict(file='x2', function='f', source='s'),
                         dict(file='x3', function='f', source='t')], {'x1': 9, 'x2': 4, 'x3': 7})
    check('corpus_pick', [k['file'] for k in picks], ['x2', 'x3'])
    print(f'self-test: {bad} failures')
    return 1 if bad else 0


def main(argv: list[str]) -> int:
    a = argv[1:]
    if a == ['--self-test']:
        return self_test()
    if a[:1] == ['order'] and len(a) == 3:
        return cmd_order(pathlib.Path(a[1]), pathlib.Path(a[2]))
    if a[:1] == ['compile'] and len(a) >= 3:
        opts = dict(zip(a[3::2], a[4::2]))
        if '--mojoc' not in opts or '--budget' not in opts:
            print(__doc__)
            return 2
        return cmd_compile(pathlib.Path(a[1]), pathlib.Path(a[2]), opts['--mojoc'],
                           float(opts['--budget']), opts.get('--cores', '48-55'))
    if a[:1] == ['keep'] and len(a) == 4:
        return cmd_keep(pathlib.Path(a[1]), pathlib.Path(a[2]), pathlib.Path(a[3]))
    if a[:1] == ['corpus'] and len(a) == 5:
        return cmd_corpus(pathlib.Path(a[1]), pathlib.Path(a[2]), a[3], a[4])
    if a[:1] == ['table'] and len(a) in (6, 8) and (len(a) == 6 or a[6] == '--files'):
        files = pathlib.Path(a[7]) if len(a) == 8 else pathlib.Path(a[2]) / 'kept'
        return cmd_table(pathlib.Path(a[1]), pathlib.Path(a[2]), files, a[3], a[4], a[5])
    if a[:1] == ['attempt'] and len(a) == 5 and a[3] == '--workers' and a[4].isdigit():
        return cmd_attempt(pathlib.Path(a[1]).resolve(), pathlib.Path(a[2]).resolve(), int(a[4]))
    if a == ['revision']:
        print(revision(ROOT))
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
