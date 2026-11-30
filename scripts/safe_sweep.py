#!/usr/bin/env python3
"""The sweep of Modular's GPU tests for the spec-free theorem `MojoProof.Sem.Kernel.Safe`
(docs/proofs/safe.md): compile, keep, classify.

The sweep works in a state directory outside the repository (`<state>`), one file at a time, so
that every step can stop and resume:

  safe_sweep.py order <src-root> <state> [--lib <tree>]
      lists the `.mojo` files under <src-root>/max/kernels/test/gpu and <src-root>/max/examples
      (an export of modular/modular at one commit) in compile order (`order`): first the files that
      launch a function of roadmap/kernels/universe.tsv by name in an `enqueue_function[...]`
      (`universe_launches`: not a function the file defines itself) or reach one in the call graph
      (`reached`), then the others; within each group, the smaller files first. The call graph
      (`Graph`) is static, over the test files and the modules their imports reach, the library's
      package root `max/kernels/src` read from <tree> when given (a checkout of modular/modular,
      read only; its commit need not be the export's, so order.tsv's second line names both
      trees), else from <src-root>. A test reaches a universe function when a chain of calls from
      one of its functions ends at a launch of it (a launch's name may be on a later line than its
      `enqueue_function[`: `launch_sites`, the one launch scanner); a call the graph cannot
      resolve (a method of a value or a trait, a name bound on the call's line (a parameter, a
      local `var`, `comptime` or `alias`, a `for`, `comptime for` or `with ... as` target, a
      nested function, of the calling function or of the nested function the line is in, even
      when it shadows an imported function: `bound_names`), an overload, a name from a package
      outside the trees, the standard library's among them) is counted and never followed, so a
      file can launch a function the graph does not see it reach, and a reach is a chain in the
      source, not a specialization the compile emits (the compiled IR stays the evidence: `keep`
      reads it). Writes <state>/order.tsv (`rank, path, bytes, arch, launches, reaches`: the target
      each file is compiled for (`arch_of`), the universe functions it launches by name, and those
      it reaches, `name@path<wrapper`, the wrapper the first function of another file on the
      chain, `path:name`, or `-`), through a temporary file renamed onto it, after moving the
      output directories of the earlier layout, `out/<rank>`, to their sources' keys with the
      ranks of the order.tsv it replaces (`migrate`, `publish`: a directory is named by its
      source, `out_key`, so no reorder moves one, and a migration stopped at any point is finished
      by the next `order`; refused when `out` is a link, `linked_out`), and prints the graph's
      size (functions, calls, resolved and unresolved by kind, launches) and the files that reach
      a universe function.
  safe_sweep.py compile <src-root> <state> --mojoc <mojoc.sh> --budget <seconds> [--cores <list>]
      compiles the files of order.tsv whose rows in <state>/compile.tsv do not end in a final
      attempt (`final`: built, or failed with no newer target to try; a file whose rows end in a
      failure whose log names a newer target is compiled first, its rows replaced when its new
      ones are committed), in order, one at a time, until the budget is spent: before each, it
      reads `free -g` and
      `mpstat 5 1`, and waits (polling every 60 s, within the budget) while the available memory
      is under 400 GB or the box is more than 75% busy (a budget that ends there ends the step,
      its last line the count of files compiled, as at any other end of the budget). Each
      compile runs `<mojoc.sh> <state>/out/<key> <file> <arch> -I <the file's directory>`
      (`out_key`, `compile_cmd`; the Mojo binary from the environment's MOJO) under `taskset -c
      <cores>` and `/usr/bin/time -v`, in a session of its own; a compile that fails at its
      target and whose log's first constraint note names a newer NVIDIA target, or, with no
      such note, whose first `Cannot select: intrinsic` line names an intrinsic whose PTX
      instruction needs one (`retry_arch`, `INTRINSIC_TARGET`), runs again at that target,
      `sm_90a` or `sm_100a`, and so on while an attempt's log names a
      newer target than its own (at most three attempts), each earlier log kept as
      `compile.<arch>.log` and its other outputs removed (`compile_one`), so the directory holds
      the last attempt's outputs only. An attempt built when mojo's status, mojoc.sh's last
      `mojoc.sh: mojo exit <status>` line, is 0 and the host `.ll` and every listed per-kernel
      file are there (`status_of`, `emitted`). A file's rows, a row per attempt:
      `path, arch, exit, seconds, peak_rss_kb, avail_gb, busy_pct, kernels, when, built`, `exit`
      being mojo's status (`-`: no status line), `kernels` the per-kernel `.nvptx.ll` files a
      built attempt emitted (`-` for a failed one: `table` reads a path's last row, `keep` the
      built rows' kernels) and `built` `yes` or `no` (`host` for a row of the earlier columns,
      `statuses`), are committed after its last attempt, compile.tsv rewritten in one write
      without its old rows, its output directory replaced (`commit`); its log stays there
      (`compile.log`). Its SIGTERM handler only records the signal, which the step looks for
      before each file, each second of a wait or a compile, before a retry and before a commit
      (`Stop`): a file's rows are committed only if no SIGTERM was recorded before the commit,
      and after a SIGTERM the step exits 143. At the budget's end and on a SIGTERM it ends the
      running compile with every process of its session, by the exact id of each process group
      there (`end_session`, which also runs after every compile), and commits nothing of the
      file. Each run appends `start, end, compiled, again, exit` to compile_runs.tsv. It
      compiles nothing when <state>/out is a link (`linked_out`).
  safe_sweep.py statuses <state>
      rewrites a compile.tsv of the earlier columns (its exit 0 when mojo emitted the host
      file) in the current ones, once (`statuses`): each row whose attempt's log has mojoc.sh's
      status line gets that status and `built` by the compile step's rule; the others keep their
      exit and get `built` `host` (derived from the host file).
  safe_sweep.py keep <src-root> <state> <dest> [--lib <tree>]
      copies to <dest> every emitted per-kernel file whose one `ptx_kernel` is a specialization of a
      universe function (`universe_fn`: the kernel's name is the function's name, or starts with it
      followed by `_`, the longest such name; or a name the compiler cut short, ending in its hash,
      its module's name and the start of the name of the one function of all those the module's file
      defines that begins so, the file read from <tree>'s `max/kernels/src` when given, else from
      <src-root>: `module_defs`) that the compiled file does not define itself (`local_defs`), of a
      built attempt's row (`built`, its host file and listed per-kernel files there), one file per
      digest (the first in compile order), and writes <state>/kept.tsv (`file, source, function,
      kernel, sha256, arch`); it and `table` read `out/<key>` and refuse a state of the earlier
      layout (`migrated`).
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
      header names the tree the table is written at (`tree`), the files compiled in all and by
      the last compile run (`compiled_counts`), and says what its rows count (`counts`): the
      rows, the kept files' rows attempted at the current checker revision and the trees the
      attempt step made those attempts at (runs.tsv, `ran_at`), by outcome, the rest, and the
      rows its `theorem` column annotates, the theorems supplied for each digest
      (`supplied`), read from roadmap/llvm-ir/.
  safe_sweep.py --self-test
      exits 1 unless `universe_fn`, `module_defs`, `arch_of`, `retry_arch`, `amd_only`,
      `launch_sites`, `file_defs`, `bound_names`, `order`, `universe_rows`, `fn_path`, `table`,
      `counts`, `ran_at`, `supplied`, `merge_attempts`, `revision`, the call graph (`reached`, an
      alias in its owning scope among them, `parse_reached`), `publish`, `migrate`, `migrated`,
      `linked_out`, `compile_cmd`, `compiled_counts`, `cmd_compile`, `statuses` and `cmd_keep` (a
      fake mojoc.sh: its child ended at the budget's end and on a SIGTERM, at its start, within 30
      s, between two attempts and as the last one ends, its leftover process ended, retries, a
      resume, the file compiled again first, rows replaced only at a commit, mojo's status, the
      kernels of a built attempt only) give the expected results on the cases `self_test` lists.

The outcome of a (universe function, its path, file, specialization, digest) row of sweep.tsv is
the sweep's own, one of: `importer refusal` (the importer's message), `automation failure`
(where the automation stopped), `counterexample` (a race, an out-of-bounds access, a deadlock or a
nontermination the checker found), and for a file with no kept specialization of that function
`not compiled` (the round's budget ended before it, the target is not NVIDIA by the file's path
or by the first constraint its compile log at an NVIDIA target notes (`amd_only`), the file built
and emitted no specialization of it, it failed at an older target than its constraint names
and its compile at that target is pending, or its compile timed out, was killed or left no
status line: `OWN_EXIT`), `the file does not build` (the compile's first error line); a
universe function that no compiled file specializes gets one row with `no test launches it`
when no listed file launches it by name, else the outcome of those files; the row's
reason says whether a listed file reaches it in the call graph and, if so, the most advanced
status of those files (`unlaunched`: no listed file reaches it; they built and emitted no
specialization of it; they did not build; they failed at an older target than their constraint
names; they were not compiled), with the first few and their
wrappers. The call graph orders the files and gives that reason only: no row is an outcome of a
kept file because of it. The
attempt proves nothing, so no row is `proved` (the outcome is kept in the vocabulary, `OUTCOMES`,
for a checker that does). Its last column, `theorem`, is apart: the theorems a test module
supplies for the row's digest (`supplied`: a spec-free theorem, `Kernel.Safe` or `mojo_safe`'s
`n.apart`, with a witness that has the address check, bound to the file by the built
environment), or `-`; a supplied theorem never changes the outcome, and an
outcome never hides a theorem.
"""
import bisect
import collections
import contextlib
import hashlib
import io
import os
import pathlib
import posixpath
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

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
                'when', 'built']
STATUS = re.compile(r'^mojoc\.sh: mojo exit (\d+)', re.M)
OWN_EXIT = {'124': 'the compile timed out (exit 124, mojoc.sh\'s 900 s timeout)',
            '137': 'the compile was killed (exit 137, as at the memory cap)',
            '-': 'no status line (the compile log has no `mojoc.sh: mojo exit` line)'}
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


CUT = re.compile(r'^(\w+?)(?:6A)+\w*?_[0-9a-f]{16}$')


def module_keys(path: str) -> set[str]:
    """The names a kernel name may begin with for the module of the Mojo file at `path`: each
    tail of its path's components (without `.mojo` and a final `/__init__`) joined by `_`
    (`max/kernels/src/nn/moe.mojo` gives `moe`, `nn_moe`, `src_nn_moe`, ...)."""
    parts = re.sub(r'(/__init__)?\.mojo$', '', path).split('/')
    return {'_'.join(parts[i:]) for i in range(len(parts))}


def universe_fn(kernel: str, fns: list[tuple[str, str]],
                defs: dict[str, set[str]] | None = None) -> str | None:
    """The universe function kernel `kernel` specializes, of the functions `fns` ((source path,
    name), `universe_rows`): the longest name `n` with `kernel == n` or `kernel` starting with
    `n + '_'` (kernel_universe.proved_functions' rule); else, for a name the compiler cut short
    (`CUT`: it ends in `_` and 16 hexadecimal digits, the hash the compiler puts after a cut, and
    has a `6A` run, the first of the parameter codes after the cut; its text before its first
    `6A` run: a module's name (`module_keys`), `_`, then the start of a function's name, at least
    one character), the functions of the universe's modules whose path gives that module name
    and whose name begins with that start, of all the functions each module's file defines
    (`defs`: source path -> `local_defs` of its file, `module_defs`; a module with no entry
    gives none), launched or not: that function when it is the only one and a universe function,
    else None. So a cut name two functions of its module begin with maps to none."""
    hit = [n for _, n in fns if kernel == n or kernel.startswith(n + '_')]
    if hit:
        return max(hit, key=len)
    m = CUT.match(kernel)
    head = m.group(1) if m else ''
    cut = {(p, n) for p in {p for p, _ in fns} for k in module_keys(p)
           if head.startswith(k + '_') and len(head) > len(k) + 1
           for n in (defs or {}).get(p, set()) if n.startswith(head[len(k) + 1:])}
    return cut.pop()[1] if len(cut) == 1 and next(iter(cut)) in set(fns) else None


def module_defs(src_root: pathlib.Path | None, lib: pathlib.Path | None,
                paths: set[str]) -> dict[str, set[str]]:
    """The names each module at `paths` (the universe's source paths) defines (`local_defs` of
    its file): a path under `LIB` read from `lib` when given, else every path from `src_root`; a
    path with no file there has no entry."""
    out = {}
    for p in sorted(paths):
        base = lib if lib and p.startswith(LIB + '/') else src_root
        if base and (base / p).is_file():
            out[p] = local_defs((base / p).read_text(errors='replace'))
    return out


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


CONSTRAINT = re.compile(r'note: constraint failed: ([^\n]*)')
INTRINSIC = re.compile(r'Cannot select: intrinsic %llvm\.nvvm\.([\w.]+)')
# The lowest target whose PTX ISA 9.5 Target ISA Notes admit the instruction of an NVVM intrinsic
# the backend cannot select, by the start of the intrinsic's name (the dot after it included)
INTRINSIC_TARGET = [
    # fence.proxy.tensormap::generic.{acquire,release}: section 9.7.15.4 (membar / fence), Target
    # ISA Notes: the .to_proxykind::from_proxykind qualifier, and the .acquire and .release
    # qualifiers of fence, require sm_90 or higher
    ('fence.proxy.tensormap_generic.', 'sm_90a'),
    # mbarrier.arrive.expect_tx: section 9.7.15.16.16 (mbarrier.arrive), Target ISA Notes: the
    # qualifier .expect_tx requires sm_90 or higher
    ('mbarrier.arrive.expect.tx.', 'sm_90a')]
TARGET_NAME = re.compile(r'\bsm[ _]?(\d{2,3})|\b(blackwell)\b|\b(hopper)\b|(cluster launch)', re.I)


def retry_arch(log: str, arch: str) -> str | None:
    """The next target of a compile that failed at `arch`, read from its log: the
    first `note: constraint failed:` text of `log` (the constraint the first error's note chain
    ends at), the targets it names (`TARGET_NAME`: `SM<n>`, `SM <n>`, `sm_<n>` as the number
    `n`, Blackwell as 100, Hopper and a cluster launch, which NVIDIA targets support from SM90
    on, as 90), the smallest of those numbers above `arch`'s: `sm_100a` for 100 or more, else
    `sm_90a`; None when the log has no such note, the note names no newer NVIDIA target (an AMD
    or Apple constraint, a build flag), or that target is `arch`. A log with no such note: the
    target `INTRINSIC_TARGET` gives the first intrinsic of its `Cannot select: intrinsic` lines
    when that is newer than `arch` (a retry there, not a prediction that the file builds), else
    None (an intrinsic the table does not name gives no retry)."""
    m = CONSTRAINT.search(log)
    have = int(re.sub(r'\D', '', arch))
    if not m:
        i = INTRINSIC.search(log)
        to = next((t for p, t in INTRINSIC_TARGET if i and i.group(1).startswith(p)), None)
        return to if to and int(re.sub(r'\D', '', to)) > have else None
    named = [int(t.group(1)) if t.group(1) else 100 if t.group(2) else 90
             for t in TARGET_NAME.finditer(m.group(1))]
    newer = [n for n in named if n > have]
    if not newer:
        return None
    to = 'sm_100a' if min(newer) >= 100 else 'sm_90a'
    return None if to == arch else to


AMD_NAME = re.compile(r'\b(?:amd(?:gpu)?|cdna\d*|rdna\d*|mi\d{3}x?|apple|metal)\b', re.I)
NVIDIA_NAME = re.compile(r'\b(?:nvidia|cuda|ptx)\b', re.I)


def amd_only(log: str) -> str | None:
    """The constraint by which a file compiled for an NVIDIA target is an AMD or Apple test,
    read from its compile log `log`: the first `note: constraint failed:` text of `log` (the
    one `retry_arch` reads) when it names an AMD or Apple target (`AMD_NAME`: AMD, AMDGPU,
    CDNA, RDNA, an MI<n> part, Apple, Metal, in any case) and no NVIDIA one (`TARGET_NAME`, or
    `NVIDIA_NAME`: NVIDIA, CUDA, PTX); else None (no such note, or a note that names no AMD or
    Apple target or also an NVIDIA one). A path that names those targets is not compiled at all
    (`arch_of`); this is the same test for the files whose path does not say so."""
    m = CONSTRAINT.search(log)
    if not m or not AMD_NAME.search(m.group(1)):
        return None
    return None if TARGET_NAME.search(m.group(1)) or NVIDIA_NAME.search(m.group(1)) else \
        m.group(1).strip()


def local_defs(text: str) -> set[str]:
    """The names of the functions a Mojo file defines itself (`kernel_universe.DEF`, outside
    comments and strings)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    return {m.group(1) for line in lines if (m := kernel_universe.DEF.match(line))}


def launch_sites(code: str) -> list[tuple[int, str]]:
    """The launches in `code` (`kernel_universe.mojo_code`'s text, comments and strings blanked):
    the offset of each `enqueue_function[` form and the name it launches as written (dotted),
    `kernel_universe.LAUNCH` over the whole text, so the name may be on a later line than the
    bracket, except a definition of a method named `enqueue_function` (`def` or `fn` before it on
    its line): `kernel_universe.launches`'s rule, and the one scanner of `universe_launches` (a
    whole file) and of the call graph (`Graph.out`, a function's body)."""
    out = []
    for m in kernel_universe.LAUNCH.finditer(code):
        if not re.search(r'\b(?:def|fn)\s+$', code[code.rfind('\n', 0, m.start()) + 1:m.start()]):
            out.append((m.start(), m.group(1)))
    return out


def universe_launches(text: str, names: list[str]) -> list[str]:
    """The universe functions a Mojo file launches by name: the last component of each name
    `launch_sites` finds, through the nearest alias above its bracket's line
    (`kernel_universe.resolve_in`), that is a universe name and not a function the file defines
    itself (a test's own `kernel`), sorted, without repetition."""
    own = local_defs(text)
    known = set(names) | own
    code = kernel_universe.mojo_code(text)
    lines = code.split('\n')
    out = set()
    for off, n in launch_sites(code):
        t = kernel_universe.resolve_in(lines, code.count('\n', 0, off) + 1, n.split('.')[-1],
                                       known)
        if t is not None and t not in own and t in names:
            out.add(t)
    return sorted(out)


LIB = 'max/kernels/src'
STRUCT = re.compile(r'^\s*(?:@[A-Za-z_][\w.]*(?:\[[^\]]*\]|\([^)]*\))?\s*)*struct\s+([A-Za-z_]\w*)')
TICKED = re.compile(r"`[^`\n]*`")
FROM = re.compile(r'^\s*from\s+([\w.]+)\s+import\s+(\([^)]*\)|[^\n]*)', re.M)
WHOLE = re.compile(r'^\s*import\s+([\w.]+)(?:\s+as\s+(\w+))?', re.M)
CALL = re.compile(r'(?<![\w.])([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)[^\S\n]*[\[(]')
UNRESOLVED = ['method', 'outside', 'overloaded', 'local', 'other']


def sig_end(lines: list[str], i: int) -> int:
    """The last line of the signature of the `def` or `fn` at line `i` of `mojo_code`'s lines: the
    first line from `i` on where the brackets opened from `i` on are closed and that ends in `:`
    (the file's last line when none does)."""
    depth = 0
    for j in range(i, len(lines)):
        depth += sum(lines[j].count(c) for c in '([{') - sum(lines[j].count(c) for c in ')]}')
        if depth <= 0 and lines[j].rstrip().endswith(':'):
            return j
    return len(lines) - 1


def file_defs(text: str) -> list[tuple[str, int, int, int]]:
    """The functions a Mojo file defines, as nodes of the call graph: (name, the `def` line, the
    signature's last line (`sig_end`), end line) (0-based, end exclusive) for each `def` or `fn`
    at the top level (`f`) or directly in a `struct` (`S.f`), its body being the rest of the
    signature's last line after its last `:` and the lines after it indented deeper than the
    `def` (a function nested in a function is part of the enclosing function's body), in
    `mojo_code`'s lines; a name defined twice at one place (an overload) is listed twice. A line
    that begins inside brackets opened on an earlier line (a signature's `) raises:`, a struct
    header's `](Trait):`, an argument list's) continues that line: it opens no scope and closes
    none, whatever its indent (the brackets counted with each backquoted name's contents, such
    as an MLIR attribute's `#`, blanked first)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    ticked = kernel_universe.mojo_code(TICKED.sub(lambda m: ' ' * len(m.group()), text))
    ind, depth = [], 0
    for l, t in zip(lines, ticked.split('\n')):
        ind.append(len(l) - len(l.lstrip()) if l.strip() and depth == 0 else None)
        depth = max(0, depth + sum(t.count(c) for c in '([{') - sum(t.count(c) for c in ')]}'))
    out, scope = [], []          # scope: (indent, struct name or None for a function)
    for i, line in enumerate(lines):
        if ind[i] is None:
            continue
        while scope and scope[-1][0] >= ind[i]:
            scope.pop()
        if (m := STRUCT.match(line)) and all(s is not None for _, s in scope):
            scope.append((ind[i], m.group(1)))
        elif (m := kernel_universe.DEF.match(line)):
            if all(s is not None for _, s in scope):
                j = sig_end(lines, i)
                k = j + 1
                while k < len(lines) and (ind[k] is None or ind[k] > ind[i]):
                    k += 1
                q = '.'.join([s for _, s in scope] + [m.group(1)])
                out.append((q, i, j, k))
            scope.append((ind[i], None))
    return out


def params(sig: str) -> set[str]:
    """The names a signature binds (`sig`: its text from the function's name on): the name of each
    item of its parameter and argument lists (`[...]`, `(...)`) before the first `:` or `-` (of
    `->`) outside brackets, an item's name being the last name before its first `:` or `=` (so
    after `mut`, `owned`, `out`, `ref [o]`, `*`, `**`), the text inside nested brackets skipped;
    an item with no name (`//`, `*`) binds none."""
    names, depth, item = set(), 0, []
    for ch in sig:
        if depth == 0 and ch in ':-':
            break
        if ch in '([{':
            depth += 1
            if depth == 1:
                continue
        elif ch in ')]}':
            depth -= 1
        if depth == 0 or (depth == 1 and ch == ','):
            w = re.findall(r'[A-Za-z_]\w*', re.split(r'[:=]', ''.join(item))[0])
            if w:
                names.add(w[-1])
            item = []
        elif depth == 1:
            item.append(ch)
    return names


BINDS = [re.compile(r'^\s*(?:var|let|comptime|alias|ref)\s+'
                    r'(?!(?:for|if|elif|else|while|assert|match)\b)'
                    r'([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)'),
         re.compile(r'^\s*([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s*(?::[^=]*)?=(?!=)')]
FOR = re.compile(r'^\s*(?:comptime\s+)?for\s+(.*?)\s+in\b')
WITH = re.compile(r'^\s*(?:with|except)\b(.*)')


def indent(line: str) -> int:
    """The number of blanks a line begins with."""
    return len(line) - len(line.lstrip())


def def_scopes(lines: list[str], d: int, j: int, k: int) -> list[tuple[int, int, int]]:
    """The scopes of the function at lines `d`, `j`, `k` (`file_defs`'s node, in `mojo_code`'s
    lines): its own, `(d, j, k)`, then for each function nested in it, at any depth, (its `def`
    line, its signature's last line, the next nonblank line indented no deeper than its `def`,
    or `k`)."""
    scopes = [(d, j, k)]
    for l in range(d + 1, k):
        if kernel_universe.DEF.match(lines[l]):
            e = sig_end(lines, l)
            scopes.append((l, e, next((m for m in range(e + 1, k) if lines[m].strip()
                                       and indent(lines[m]) <= indent(lines[l])), k)))
    return scopes


def bound_names(lines: list[str], d: int, j: int, k: int) -> list[set[str]]:
    """The names bound on each line of the function at lines `d` (its `def`), `j` (its
    signature's last line) to `k` (`file_defs`'s node, in `mojo_code`'s lines): element `l - d`
    holds the names of the scopes line `l` is in, the function's own and those of the functions
    nested in it whose lines hold `l` (a nested function's lines: its `def` up to the next
    nonblank line indented no deeper than its `def`). A scope's names are its parameters
    (`params`), the names of the functions nested directly in it, and on a line of its body
    outside brackets and outside the functions nested in it, the names after `var`, `let`,
    `comptime` (not `comptime for`, `if`, `assert` or `match`), `alias` or `ref`, the names an
    assignment begins with (`a, b = ...`, `x: T = ...`), the names of a `for` or `comptime for`
    target, the names after `as` in a `with` or `except`, and anywhere on such a line the name
    before a `:=`; `self`, `Self` and the keywords (`KEYWORDS`) are not bound names. So a name a
    scope binds is bound on all its lines, before the binding too, and a nested function's
    parameters and locals on its own lines only (the scopes: `def_scopes`)."""
    scopes = def_scopes(lines, d, j, k)
    own = []
    for a, b, c in scopes:
        inner = [(x, z) for x, _, z in scopes if a < x < c]
        m = kernel_universe.DEF.match(lines[a])
        names = params('\n'.join(lines[a:b + 1])[m.start(1):])
        names |= {kernel_universe.DEF.match(lines[x]).group(1) for x, _ in inner
                  if not any(y < x < w for y, w in inner)}
        depth = 0
        for l in range(b + 1, c):
            if any(x <= l < z for x, z in inner):
                continue
            line = lines[l]
            if depth <= 0:
                for bind in BINDS:
                    if (m := bind.match(line)):
                        names |= {w.strip() for w in m.group(1).split(',')}
                if (m := FOR.match(line)):
                    names |= set(re.findall(r'[A-Za-z_]\w*', m.group(1)))
                if (m := WITH.match(line)):
                    names |= set(re.findall(r'\bas\s+([A-Za-z_]\w*)', m.group(1)))
            names |= set(re.findall(r'([A-Za-z_]\w*)\s*:=', line))
            depth += sum(line.count(ch) for ch in '([{') - sum(line.count(ch) for ch in ')]}')
        own.append(names - KEYWORDS - {'self', 'Self'})
    return [set().union(*(n for (a, _, c), n in zip(scopes, own) if a <= l < c))
            for l in range(d, k)]


class Graph:
    """A static call graph of Mojo sources: its nodes are the functions `file_defs` lists, keyed by
    (path, name), `path` relative to its tree; a test file under `src` and the modules it imports,
    resolved as `mojo build -I <the test's directory>` would find them: a module `a.b` is the file
    `a/b.mojo` or `a/b/__init__.mojo` in the importing file's own directory, else in a package
    root (`roots`: path prefix -> the tree holding it; `max/kernels/src` of `lib` when given, else
    of `src`), and `.a` (`..a`) is relative to the importing file's package (its parent). Each
    node's edges are the calls in its body (`CALL`: a name or dotted name followed by `[` or `(`
    on its line, outside comments and strings, the signature's lines excluded) and its launches
    (`launch_sites` over the whole body, so a launched name on a later line than its
    `enqueue_function[` is found; the name's first component through the nearest `comptime`,
    `alias` or `var` of it above the bracket's line in a scope that holds that line, the scopes
    `bound_names` uses (`def_scopes`): the function's own lines and those of the functions nested
    in it that hold the bracket's line, never a nested function the line is after; then, when the
    function does not bind the name, the file's lines in no function (`file_defs`'s nodes), so
    never another function's local; a launch of a name the function binds and no such line of
    it gives is not followed), resolved by
    `resolve`: a name the function binds (`bound_names`: a parameter, a local `var`, `let`,
    `comptime` or `alias`, a `for` or `with ... as` target, a nested function, anywhere in the
    function) as a call of no node; else a bare name to the file's own function of that name,
    else to the function a `from m import` of the file brings (by its local name, `as` renamings
    included, `*` too), followed through the re-exports of `m`'s file; `self.f`, `Self.f` to the
    enclosing struct's method; `S.f` to struct `S`'s method, `S` the file's own or imported; `m.f`
    to module `m`'s function, `m` an `import m [as n]` or a submodule a `from` import brings. A
    call it cannot resolve is counted, never followed, by kind (`UNRESOLVED`): `method` (a method
    of a value or a trait: `x.f` with `x` a name the function binds, or no module or struct of
    the graph), `outside` (a name imported from a module the graph has no file of: a package
    outside the trees, the standard library's among them), `overloaded` (two or more definitions
    of the name where it resolves: the graph does not pick by arguments), `local` (a bare name the
    function binds: a parameter, a closure, a local callable, even one that shadows an imported
    or top-level function), `other` (no definition: a builtin, a type). Imports anywhere in a
    file count for the whole file. It reads a file when an import first reaches it."""

    def __init__(self, src: pathlib.Path, lib: pathlib.Path | None = None,
                 files: dict[str, str] | None = None):
        self.src, self.files = src, files
        self.roots = {LIB: lib or src}
        self.texts: dict[str, str | None] = {}
        self.code: dict[str, list[str]] = {}
        self.bound: dict[str, tuple[dict, dict, list]] = {}
        self.nodes: dict[str, list[tuple[str, int, int, int]]] = {}
        self.edges: dict[tuple[str, str], tuple[set, set]] = {}
        self.unresolved: collections.Counter = collections.Counter()
        self.resolved = 0

    def text(self, path: str) -> str | None:
        """The text of the file at `path`, read once: from `files` when given (the self-test's
        trees), else from the tree its prefix names (`roots`), else from `src`; None if none."""
        if path not in self.texts:
            if self.files is not None:
                self.texts[path] = self.files.get(path)
            else:
                base = next((t for r, t in self.roots.items() if path.startswith(r + '/')),
                            self.src)
                f = base / path
                self.texts[path] = f.read_text(errors='replace') if f.is_file() else None
            if self.texts[path] is not None:
                self.nodes[path] = file_defs(self.texts[path])
                self.code[path] = kernel_universe.mojo_code(self.texts[path]).split('\n')
        return self.texts[path]

    def module(self, mod: str, at: str) -> str | None:
        """The file of module `mod` imported by the file at `at` (the class docstring's rule)."""
        here = posixpath.dirname(at)
        if mod.startswith('.'):
            up = len(mod) - len(mod.lstrip('.'))
            base = here
            for _ in range(up - 1):
                base = posixpath.dirname(base)
            rest = mod[up:].replace('.', '/')
            bases = [posixpath.join(base, rest) if rest else base]
        else:
            rest = mod.replace('.', '/')
            bases = [posixpath.join(here, rest)] + [posixpath.join(r, rest) for r in self.roots]
        for b in bases:
            for p in (b + '.mojo', b + '/__init__.mojo'):
                if self.text(p) is not None:
                    return p
        return None

    def binds(self, path: str) -> tuple[dict, dict, list]:
        """The file's imports: local name -> (module, original name) of each `from` import, local
        name -> module of each `import`, and the modules of `from m import *` (computed once)."""
        if path in self.bound:
            return self.bound[path]
        names, mods, star = {}, {}, []
        self.text(path)
        code = '\n'.join(self.code.get(path, []))
        for m in FROM.finditer(code):
            for w in re.sub(r'[()]', ' ', m.group(2)).split(','):
                ws = w.split()
                if ws == ['*']:
                    star.append(m.group(1))
                elif ws:
                    names[ws[-1] if len(ws) == 3 and ws[1] == 'as' else ws[0]] = (m.group(1),
                                                                                    ws[0])
        for m in WHOLE.finditer(code):
            mods[m.group(2) or m.group(1)] = m.group(1)
        self.bound[path] = names, mods, star
        return self.bound[path]

    def member(self, path: str | None, name: str, seen=None) -> tuple[str, object]:
        """What `name` is in the file at `path`: ('fn', node), ('struct', path), ('module', path),
        or an unresolved kind; a name the file imports is followed to its module (re-exports)."""
        if path is None:
            return 'outside', None
        seen = seen or set()
        if (path, name) in seen:
            return 'other', None
        seen.add((path, name))
        self.text(path)
        defs = [d for d in self.nodes.get(path, []) if d[0] == name]
        if len(defs) == 1:
            return 'fn', (path, name)
        if len(defs) > 1:
            return 'overloaded', None
        if any(d[0].startswith(name + '.') for d in self.nodes.get(path, [])):
            return 'struct', path
        names, mods, star = self.binds(path)
        if name in names:
            mod, orig = names[name]
            f = self.module(mod, path)
            sub = mod + ('' if mod.endswith('.') else '.') + orig
            if f is None:
                f = self.module(sub, path)
                return ('module', f) if f else ('outside', None)
            got = self.member(f, orig, seen)
            if got[0] in ('outside', 'other') and (f := self.module(sub, path)):
                return 'module', f
            return got
        if name in mods:
            f = self.module(mods[name], path)
            return ('module', f) if f else ('outside', None)
        for mod in star:
            got = self.member(self.module(mod, path), name, seen)
            if got[0] in ('fn', 'struct', 'module', 'overloaded'):
                return got
        return 'other', None

    def resolve(self, path: str, scope: str, dotted: str,
                bound: set[str] | frozenset = frozenset()) -> tuple[str, object]:
        """The node a name or dotted name used in function `scope` of the file at `path`, which
        binds the names `bound`, refers to: ('fn', (path, name)) or an unresolved kind (the class
        docstring's rule: `local` for a bound name, `method` for a bound name's member)."""
        parts = dotted.split('.')
        if parts[0] in bound:
            return ('local' if len(parts) == 1 else 'method'), None
        if len(parts) == 1:
            return self.member(path, parts[0])
        if parts[0] in ('self', 'Self') and '.' in scope and len(parts) == 2:
            q = scope.rsplit('.', 1)[0] + '.' + parts[1]
            n = sum(d[0] == q for d in self.nodes.get(path, []))
            return ('fn', (path, q)) if n == 1 else ('overloaded' if n else 'method', None)
        _, mods, _ = self.binds(path)
        for k in range(len(parts) - 1, 0, -1):        # `import a.b` then `a.b.f`
            if '.'.join(parts[:k]) in mods:
                f = self.module(mods['.'.join(parts[:k])], path)
                return self.chain(f, parts[k:]) if f else ('outside', None)
        kind, what = self.member(path, parts[0])
        if kind == 'module':
            return self.chain(what, parts[1:])
        if kind == 'struct' and len(parts) == 2:
            q = parts[0] + '.' + parts[1]
            n = sum(d[0] == q for d in self.nodes.get(what, []))
            return ('fn', (what, q)) if n == 1 else ('overloaded' if n else 'method', None)
        if kind in ('outside', 'overloaded'):
            return kind, None
        return 'method', None

    def chain(self, path: str, parts: list[str]) -> tuple[str, object]:
        """`parts` (a dotted name's rest) looked up from the module at `path`."""
        kind, what = self.member(path, parts[0])
        if len(parts) == 1:
            return (kind, what) if kind in ('fn', 'outside', 'overloaded') else ('other', None)
        if kind == 'module':
            return self.chain(what, parts[1:])
        if kind == 'struct' and len(parts) == 2:
            q = parts[0] + '.' + parts[1]
            n = sum(d[0] == q for d in self.nodes.get(what, []))
            return ('fn', (what, q)) if n == 1 else ('overloaded' if n else 'method', None)
        return ('outside', None) if kind == 'outside' else ('method', None)

    def out(self, node: tuple[str, str]) -> tuple[set, set]:
        """The node's edges, computed once: (the nodes its body calls, the nodes it launches)."""
        if node in self.edges:
            return self.edges[node]
        path, name = node
        self.text(path)
        code = self.code.get(path, [])
        calls, launched = set(), set()
        self.edges[node] = (calls, launched)
        for q, d, i, k in self.nodes.get(path, []):
            if q != name:
                continue
            bound_at = bound_names(code, d, i, k)
            # the scopes in the file: its functions (`file_defs`'s nodes) and the functions nested
            # in this one (`def_scopes`, those of `bound_names`)
            scopes = {(x, z) for _, x, _, z in self.nodes.get(path, [])} | {
                (x, z) for x, _, z in def_scopes(code, d, i, k)[1:]}
            cut = code[i].rfind(':') + 1
            body = '\n'.join([' ' * cut + code[i][cut:]] + [
                l if not kernel_universe.DEF.match(l) else '' for l in code[i + 1:k]])
            breaks = [m.start() for m in re.finditer('\n', body)]
            for off, t in launch_sites(body):
                at = i + bisect.bisect_left(breaks, off)   # the bracket's line in the file
                bound = bound_at[at - d]
                head, dot, rest = t.partition('.')
                # an alias's binding counts only on a line every scope of which holds the
                # launch's line: in the function's own lines when it binds the name, else in
                # the file; never in a function the launch's line is not in
                for l in range(at, (d if head in bound else 0) - 1, -1):
                    if any(x <= l < z and not x <= at < z for x, z in scopes):
                        continue
                    if (a := kernel_universe.ALIAS.match(code[l])) and a.group(1) == head:
                        t = a.group(2) + dot + rest
                        break
                else:
                    if head in bound:
                        continue
                kind, what = self.resolve(path, name, t, bound - {head})
                if kind == 'fn':
                    launched.add(what)
            for m in CALL.finditer(body):
                if m.group(1) in KEYWORDS or 'enqueue_function' in m.group(1):
                    continue
                bound = bound_at[i + bisect.bisect_left(breaks, m.start()) - d]
                kind, what = self.resolve(path, name, m.group(1), bound)
                if kind == 'fn':
                    self.resolved += 1
                    calls.add(what)
                else:
                    self.unresolved[kind if kind in UNRESOLVED else 'other'] += 1
        return calls, launched

    def reaches(self, test: str) -> list[tuple[tuple[str, str], str]]:
        """The nodes some function of the test file at `test` launches through a chain of calls,
        each with the wrapper it is reached through (the first function of another file on a
        shortest chain, `path:name`, or `-` when the chain stays in the test file), sorted; a
        launch of a function the test file defines itself is not listed."""
        self.text(test)
        start = [(test, q) for q, *_ in self.nodes.get(test, [])]
        via = {n: '-' for n in start}
        todo = collections.deque(start)
        found: dict[tuple[str, str], str] = {}
        while todo:
            n = todo.popleft()
            calls, launched = self.out(n)
            for t in sorted(launched):
                if t[0] != test and t not in found:
                    found[t] = via[n]
            for c in sorted(calls):
                if c not in via:
                    via[c] = via[n] if via[n] != '-' or c[0] == test else f'{c[0]}:{c[1]}'
                    todo.append(c)
        return sorted(found.items())


KEYWORDS = {'def', 'fn', 'if', 'elif', 'while', 'for', 'return', 'struct', 'trait', 'with', 'and',
            'or', 'not', 'in', 'is', 'raise', 'var', 'comptime', 'alias', 'assert', 'else', 'del',
            'yield', 'lambda', 'except', 'try', 'import', 'from', 'as', 'ref', 'owned', 'out',
            'mut', 'read', 'inout', 'borrowed', 'deinit', 'pass', 'break', 'continue'}


def reached(g: Graph, test: str, fns: set[tuple[str, str]]) -> list[str]:
    """The universe functions (`fns`: (path, name)) the test file at `test` reaches in the call
    graph `g` (`Graph.reaches`), each `name@path<wrapper` (the wrapper `-` for a launch in the
    test file's own functions), sorted: a node is a universe function when its path and the last
    component of its name are a row of `fns`."""
    out = []
    for (p, q), w in g.reaches(test):
        if (p, q.split('.')[-1]) in fns:
            out.append(f'{q.split(".")[-1]}@{p}<{w}')
    return sorted(set(out))


def parse_reached(col: str) -> list[tuple[str, str, str]]:
    """order.tsv's `reaches` column read back: (name, path, wrapper) of each entry; [] for `-` or
    a missing column (an order.tsv written before the call graph)."""
    out = []
    for e in (col or '-').split(','):
        if e == '-' or '@' not in e or '<' not in e:
            continue
        n, rest = e.split('@', 1)
        p, w = rest.split('<', 1)
        out.append((n, p, w))
    return out


def order(files: dict[str, str], names: list[str],
          reach: dict[str, list[str]] | None = None) -> list[tuple[str, int, list[str], list[str]]]:
    """The compile order of `files` (path -> text): (path, bytes, the universe functions it
    launches by name, the universe functions it reaches in the call graph, `reach[path]`), the
    files that launch or reach one first, the smaller files first within each group, then by
    path."""
    rows = []
    for p, text in files.items():
        rows.append((p, len(text.encode()), universe_launches(text, names),
                     (reach or {}).get(p, [])))
    return sorted(rows, key=lambda r: (not (r[2] or r[3]), r[1], r[0]))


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
    `COMPILE_COLS` (a compile.tsv of the earlier columns, whose exit says whether mojo emitted the
    host file): `statuses` rewrites it first; None for no compile.tsv or the current header."""
    f = state / 'compile.tsv'
    if f.exists() and f.read_text().split('\n', 1)[0].split('\t') != COMPILE_COLS:
        return (f'{step}: {f} has the earlier columns (no `built`); run `safe_sweep.py statuses` '
                'first')
    return None


def cmd_order(src: pathlib.Path, state: pathlib.Path, lib: pathlib.Path | None = None) -> int:
    """Writes <state>/order.tsv (`order`, the `reaches` column from the call graph `Graph(src,
    lib)`) after moving the output directories of the earlier layout to their sources' keys with
    the ranks of the order.tsv it replaces (`migrate`; when that cannot be done, it writes nothing
    and returns 1), through a temporary file renamed onto it, and prints the graph's size."""
    if linked_out(state):
        print(f'order: {linked_out(state)}; order.tsv not written')
        return 1
    files = {}
    for d in DIRS:
        for p in sorted((src / d).rglob('*.mojo')):
            files[str(p.relative_to(src))] = p.read_text(errors='replace')
    rows = universe_rows(UNIVERSE.read_text())
    names, fns = sorted({n for _, n in rows}), set(rows)
    g = Graph(src, lib)
    reach = {p: reached(g, p, fns) for p in files}
    state.mkdir(parents=True, exist_ok=True)
    out = ['rank\tpath\tbytes\tarch\tlaunches\treaches',
           f'# reaches: the call graph over {src} and the library {LIB} of {lib or src}']
    for i, (p, n, hits, via) in enumerate(order(files, names, reach)):
        out.append(f'{i}\t{p}\t{n}\t{arch_of(p) or "-"}\t{",".join(hits) or "-"}\t'
                   f'{",".join(via) or "-"}')
    if publish(state, '\n'.join(out) + '\n') is None:
        return 1
    cols = [l.split('\t') for l in out[2:]]
    loaded = [f for f, t in g.texts.items() if t is not None]
    print(f'{len(files)} files, {sum(c[4] != "-" for c in cols)} launch a universe function by '
          f'name, {sum(c[5] != "-" for c in cols)} reach one in the call graph '
          f'({sum(c[5] != "-" and c[4] == "-" for c in cols)} of them name none in an '
          f'enqueue_function); the graph: {len(loaded)} files read '
          f'({sum(f.startswith(LIB + "/") for f in loaded)} under {LIB}), '
          f'{sum(len(g.nodes[f]) for f in loaded)} functions, {len(g.edges)} of them reached, '
          f'{g.resolved + sum(g.unresolved.values())} calls in those, {g.resolved} resolved, '
          f'{sum(g.unresolved.values())} unresolved ('
          + ', '.join(f'{k} {g.unresolved[k]}' for k in UNRESOLVED) + '), '
          f'{sum(len(l) for _, l in g.edges.values())} launches resolved')
    return 0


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


def box() -> tuple[int, float]:
    """The available memory in GB (`free -g`) and the busy percentage (100 minus mpstat's idle over
    5 s)."""
    free = subprocess.run(['free', '-g'], capture_output=True, text=True).stdout
    mp = subprocess.run(['mpstat', '5', '1'], capture_output=True, text=True).stdout
    free, mp = free.split('\n')[1].split(), mp.strip().split('\n')[-1]
    return int(free[6]), round(100.0 - float(mp.split()[-1]), 1)


def compile_cmd(mojoc: str, out: pathlib.Path, file: pathlib.Path, arch: str,
                cores: str) -> list[str]:
    """The command line of one compile: `<mojoc.sh> <out> <file> <arch> -I <the file's
    directory>` (mojoc.sh passes the arguments after its third to `mojo build`, whose `-I <PATH>`
    appends a directory to those searched for imported Mojo files: mojoc.sh compiles a copy of the
    file in <out>, so without it a module beside the test is not found) under `taskset -c <cores>`
    and `/usr/bin/time -v`, the directory absolute."""
    return ['taskset', '-c', cores, '/usr/bin/time', '-v', mojoc, str(out), str(file), arch, '-I',
            str(file.resolve().parent)]


class Stop(Exception):
    """A SIGTERM to the compile step, raised where the step next looks (`stopped`), never by the
    signal's handler, which only records the signal (`SIGTERMS`): so no SIGTERM interrupts the
    start of a child before the step holds it (`Popen`'s return) or a file between two attempts
    or two rows."""


SIGTERMS: list[int] = []


def stopped() -> None:
    """Raises `Stop` when the compile step's handler has recorded a SIGTERM (`SIGTERMS`)."""
    if SIGTERMS:
        raise Stop()


def session(sid: int) -> list[tuple[int, int]]:
    """The processes of session `sid` (zombies included), (pid, process group) each, read from
    /proc/<pid>/stat (the fields after the command's closing parenthesis: state, parent, group,
    session)."""
    out = []
    for d in os.listdir('/proc'):
        if not d.isdigit():
            continue
        try:
            st = pathlib.Path('/proc', d, 'stat').read_text()
        except OSError:
            continue
        f = st[st.rindex(')') + 2:].split()
        if int(f[3]) == sid:
            out.append((int(d), int(f[2])))
    return out


def end_session(p: subprocess.Popen) -> None:
    """Ends the child `p`, started in a session of its own (`start_new_session`, so the session's
    id is its pid), with everything it started: SIGTERM to each process group of that session by
    its id (mojoc.sh's `timeout` runs the compile in a group of its own, in the session), then
    SIGKILL to the groups left after 10 s; returns when `p` is reaped and the session has no
    process left (a killed process whose parent died is reaped by the system), or after a further
    10 s."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        for g in sorted({g for _, g in session(p.pid)}):
            try:
                os.killpg(g, sig)
            except ProcessLookupError:
                pass
        t = time.time()
        while time.time() - t < 10 and (p.poll() is None or session(p.pid)):
            time.sleep(0.1)
        if p.poll() is not None and not session(p.pid):
            break
    p.wait()


def run_compile(cmd: list[str], timeout: float) -> tuple[int | None, str]:
    """Runs one compile's command line in a session of its own and returns (its exit, its standard
    output then its standard error); the exit is None when it was still running after `timeout`
    seconds (the budget's end). On every return, and on an exception, it ends the child's
    session (`end_session`), so a process the child left behind, holding no pipe, does not
    outlive it. A SIGTERM recorded before the start starts nothing (`stopped`); one recorded
    from the start on is seen within a second of waiting, when the child and its session are
    ended and `Stop` is raised (the handler raises nothing, so the child is held from `Popen`'s
    return on); one recorded while the child ends is the caller's to see (`cmd_compile` looks
    before it commits a file's rows)."""
    stopped()
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         start_new_session=True)
    end = time.time() + max(timeout, 0.1)
    out = err = None
    try:
        while out is None and not SIGTERMS and time.time() < end:
            try:
                out, err = p.communicate(timeout=min(1.0, max(end - time.time(), 0.01)))
            except subprocess.TimeoutExpired:
                pass
    finally:
        end_session(p)
        if out is None:
            p.communicate()
    if out is None:
        stopped()
        return None, ''
    return p.returncode, out + err


def status_of(log: str) -> str:
    """mojo's exit status in a compile's log, as the last `mojoc.sh: mojo exit <status>` line
    (`STATUS`) says it, or `-` when the log has no such line (no status line: mojoc.sh stopped
    before it, or failed to copy the file)."""
    m = STATUS.findall(log)
    return m[-1] if m else '-'


def emitted(out: pathlib.Path, stem: str, kernels: list[str]) -> bool:
    """Whether a compile's outputs are in `out`: the host file `<stem>.ll` and every per-kernel
    file of `kernels`."""
    return (out / (stem + '.ll')).exists() and all((out / k).exists() for k in kernels)


def built(c: dict) -> bool:
    """Whether a compile.tsv row is of a built attempt: `built` is `yes` (mojo's status 0, the
    host file and every per-kernel file listed there, `compile_one`), or `host` (a row of the
    earlier columns, whose exit says whether mojo emitted the host file, `statuses`) and the
    exit is 0."""
    return c['built'] == 'yes' or c['built'] == 'host' and c['exit'] == '0'


def compile_one(mojoc: str, out: pathlib.Path, file: pathlib.Path, arch: str, cores: str,
                deadline: float) -> list[tuple[str, str, bool, float, str, list[str]]] | None:
    """Compiles `file` at `arch` into the empty directory `out` (`compile_cmd`, `run_compile`), and
    while an attempt fails and its log names a newer target than the attempt's (`retry_arch`, whose
    target is always newer than the one it is given: at most `sm_80`, `sm_90a`, `sm_100a`), again
    at that target in the same directory, each earlier attempt's log kept as `compile.<arch>.log`
    and its other outputs removed: each attempt's (target, mojo's status (`status_of`), built,
    seconds, peak RSS in kB or `-`, the per-kernel files it emitted when it built, none when it
    failed: so the directory holds only the last attempt's kernels, and only a built attempt's
    are listed), the attempt having built when mojo's status is 0 and the file's `.ll` and every
    listed per-kernel file are there (`emitted`; mojoc.sh's own exit is its last command's, the
    count of those files). Returns None, `out` removed, when the budget ended (at `deadline`)
    during an attempt; on a SIGTERM recorded during an attempt or before a retry (`stopped`) it
    removes `out` and raises `Stop`."""
    tries = []
    try:
        while True:
            t0 = time.time()
            code, text = run_compile(compile_cmd(mojoc, out, file, arch, cores),
                                     deadline - t0)
            if code is None:
                shutil.rmtree(out)
                return None
            (out / 'compile.log').write_text(text)
            rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', text)
            status = status_of(text)
            ks = sorted(f.name for f in out.glob('*.nvptx.ll'))
            ok = status == '0' and emitted(out, file.stem, ks)
            tries.append((arch, status, ok, round(time.time() - t0, 1),
                          rss.group(1) if rss else '-', ks if ok else []))
            for f in out.glob('*.mojo'):
                f.unlink()
            to = None if ok else retry_arch(text, arch)
            if to is None:
                return tries
            stopped()
            (out / 'compile.log').rename(out / f'compile.{arch}.log')
            for f in out.iterdir():
                if not f.name.startswith('compile.'):
                    shutil.rmtree(f) if f.is_dir() else f.unlink()
            arch = to
    except Stop:
        shutil.rmtree(out, ignore_errors=True)
        raise


def final(rows: list[dict], log: str) -> bool:
    """Whether a file's compile.tsv rows (`rows`, in the file's order) end in a final attempt:
    the last one built (`built`), or failed with no newer target to try (`retry_arch` of `log`,
    the file's `compile.log`, the last attempt's, at the row's target)."""
    return built(rows[-1]) or retry_arch(log, rows[-1]['arch']) is None


def cmd_compile(src: pathlib.Path, state: pathlib.Path, mojoc: str, budget: float,
                cores: str, measure=box) -> int:
    """The compile step (the module docstring's): each file of order.tsv whose compile.tsv rows do
    not end in a final attempt (`final`; none, or a failure whose log names a newer target: such
    a file is compiled before the files with no rows, at that target, after its old rows, its
    old logs copied, the last as `compile.<its target>.log`), each in order.tsv's order, at its
    order.tsv target, into `out/<out_key(path)>.new` (`compile_one`), then committed (`commit`):
    its new directory put in place of `out/<out_key(path)>` and compile.tsv rewritten, in one
    write, without its old rows and with its new ones, so a file's old rows and log are replaced
    only when its new rows are committed; `measure` gives the box's available memory and busy
    percentage (`box`). The SIGTERM handler only records the signal (`Stop`); the step looks
    before each file, each second of a wait or a compile, before a retry, and before a commit:
    a file's rows are committed only if no SIGTERM was recorded before the commit, and after a
    SIGTERM the step exits 143. It ends the running compile at the budget's end and on a SIGTERM
    (`run_compile`), commits nothing of the file and removes its new directory. Each run appends
    `start, end, compiled, again, exit` (UTC times; the files it wrote rows of, those of them
    compiled again at a newer target, its exit) to compile_runs.tsv. It migrates a state of the
    earlier layout first (`migrate`, with order.tsv's ranks) and refuses (1, nothing compiled) a
    linked `out`, a migration it cannot do or a compile.tsv of the earlier columns
    (`unstatused`)."""
    if linked_out(state):
        print(f'compile: {linked_out(state)}; nothing compiled')
        return 1
    if unstatused(state, 'compile'):
        print(unstatused(state, 'compile') + '; nothing compiled')
        return 1
    order_rows = read_tsv(state / 'order.tsv')
    if migrate(state / 'out', {r['path']: r['rank'] for r in order_rows}) is None:
        print(f'compile: an output directory under {state / "out"} named by rank is no rank of '
              'order.tsv, or its source has a directory already; nothing compiled')
        return 1
    start = time.time()
    log = state / 'compile.tsv'
    if not log.exists():
        log.write_text('\t'.join(COMPILE_COLS) + '\n')
    rows = collections.defaultdict(list)
    for c in read_tsv(log):
        rows[c['path']].append(c)

    def last_log(path: str) -> str:
        f = state / 'out' / out_key(path) / 'compile.log'
        return f.read_text(errors='replace') if f.exists() else ''
    again_paths = {p for p, rs in rows.items() if not final(rs, last_log(p))}
    if again_paths:
        print(f'compile: {len(again_paths)} files whose rows end in a failure with a newer target '
              'to try, compiled first, their rows replaced when their new rows are committed: '
              f'{", ".join(sorted(again_paths))}', flush=True)
    todo = sorted((r for r in order_rows if r['arch'] != '-' and
                   (r['path'] in again_paths or r['path'] not in rows)),
                  key=lambda r: r['path'] not in again_paths)
    n = again = 0
    code = 0
    new = None
    SIGTERMS.clear()
    before = signal.signal(signal.SIGTERM, lambda signum, frame: SIGTERMS.append(signum))
    try:
        for r in todo:
            stopped()
            while True:
                avail, busy = measure()
                ready = avail >= MIN_AVAIL_GB and busy <= MAX_BUSY
                if ready:
                    break
                print(f'waiting: {avail} GB available, {busy}% busy', flush=True)
                if time.time() - start + 60 > budget:
                    break
                for _ in range(60):
                    stopped()
                    time.sleep(1)
            stopped()
            if not ready:
                print('compile: the budget ended while the step waited for the box', flush=True)
                break
            if time.time() - start > budget:
                break
            out = state / 'out' / out_key(r['path'])
            new = out.with_name(out.name + '.new')
            if new.exists():
                shutil.rmtree(new)
            new.mkdir(parents=True)
            arch, prior = r['arch'], ''
            if r['path'] in again_paths:
                old = rows[r['path']]
                arch = retry_arch(last_log(r['path']), old[-1]['arch'])
                prior = ''.join('\t'.join(c[k] for k in COMPILE_COLS) + '\n' for c in old)
                for f in out.glob('compile*.log'):
                    shutil.copyfile(f, new / (f'compile.{old[-1]["arch"]}.log'
                                              if f.name == 'compile.log' else f.name))
            tries = compile_one(mojoc, new, src / r['path'], arch, cores, start + budget)
            if tries is None:
                print(f'{r["rank"]} {r["path"]}: the budget ended during its compile, which was '
                      'ended; no row written', flush=True)
                break
            when = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
            text = prior + ''.join('\t'.join([r['path'], arch, status, str(secs), rss, str(avail),
                                      str(busy), ','.join(ks) or '-', when,
                                      'yes' if ok else 'no']) + '\n'
                           for arch, status, ok, secs, rss, ks in tries)
            stopped()
            commit(state, r['path'], text, new, out)
            n += 1
            again += len(tries) > 1 or bool(prior)
            for arch, status, ok, secs, rss, ks in tries:
                print(f'{r["rank"]} {r["path"]} {arch}: {"ok" if ok else "FAILED"} (mojo exit '
                      f'{status}) {secs}s {rss} kB, {len(ks)} kernels', flush=True)
    except Stop:
        print('compile: SIGTERM; the running compile was ended, its directory removed, no row '
              'of its file written', flush=True)
        code = 143
    finally:
        if new is not None and new.exists():
            shutil.rmtree(new)
        signal.signal(signal.SIGTERM, before)
        runs = state / 'compile_runs.tsv'
        stamp = '%Y-%m-%dT%H:%M:%SZ'
        line = '\t'.join([time.strftime(stamp, time.gmtime(start)),
                          time.strftime(stamp, time.gmtime()), str(n), str(again), str(code)])
        with runs.open('a') as f:
            f.write(('' if runs.stat().st_size else 'start\tend\tcompiled\tagain\texit\n') +
                    line + '\n')
    print(f'compiled {n} files ({again} of them again at a newer target) in '
          f'{round(time.time() - start)} s')
    return code


def commit(state: pathlib.Path, path: str, text: str, new: pathlib.Path,
           out: pathlib.Path) -> None:
    """Commits a file's compile: its new output directory `new` put in place of `out` (the old
    one removed), then compile.tsv rewritten through compile.tsv.new, flushed and renamed onto
    it, without the file's old rows and with `text`, its new rows, at the end (one write). The
    rename is the commit: a step killed between the two leaves the old rows beside the new log,
    and a file whose old rows are not final is compiled again."""
    if out.exists():
        shutil.rmtree(out)
    new.rename(out)
    log = state / 'compile.tsv'
    lines = log.read_text().split('\n')
    rest = [l + '\n' for l in lines[1:] if l and l.split('\t')[0] != path]
    with (state / 'compile.tsv.new').open('w') as f:
        f.write(lines[0] + '\n' + ''.join(rest) + text)
        f.flush()
        os.fsync(f.fileno())
    (state / 'compile.tsv.new').replace(log)


def statuses(state: pathlib.Path) -> str | None:
    """The text of compile.tsv in `COMPILE_COLS` from one of the earlier columns (no `built`, its
    exit 0 when mojo emitted the host file, else 1), or None when it has the current ones: each
    row of an attempt whose log has mojoc.sh's status line (`status_of` of the file's
    `compile.log` for its last row, of `compile.<arch>.log` for an earlier one) gets that status
    as its exit, and `built` `yes` when that status is 0, the row's exit was 0 and, for a last
    row, the host file and every listed per-kernel file are there (`emitted`), else `no`; every
    other row keeps its exit, derived from the host file, with `built` `host` (`built` reads it
    as before)."""
    lines = (state / 'compile.tsv').read_text().split('\n')
    if lines[0].split('\t') == COMPILE_COLS:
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
        out.append('\t'.join(c[k] for k in COMPILE_COLS) + '\n')
    return '\t'.join(COMPILE_COLS) + '\n' + ''.join(out)


def cmd_statuses(state: pathlib.Path) -> int:
    """The statuses step: compile.tsv rewritten in `COMPILE_COLS` (`statuses`) through
    compile.tsv.new renamed onto it, with the counts of (exit, built) before and after; 0 and
    nothing written when it has the current columns already."""
    log = state / 'compile.tsv'
    text = statuses(state)
    if text is None:
        print(f'statuses: {log} has the current columns; nothing written')
        return 0

    def tally(rows: list[dict]) -> str:
        n = collections.Counter((c['exit'], c.get('built', '-')) for c in rows)
        return ', '.join(f'exit {e} built {b}: {k}' for (e, b), k in sorted(n.items()))
    print(f'statuses: before, {tally(read_tsv(log))}')
    (state / 'compile.tsv.new').write_text(text)
    (state / 'compile.tsv.new').replace(log)
    print(f'statuses: after, {tally(read_tsv(log))}')
    return 0


def kernel_of(text: str) -> str | None:
    """The one `ptx_kernel` of a per-kernel file's text, or None."""
    ks = KERNEL.findall(text)
    return ks[0] if len(ks) == 1 else None


def cmd_keep(src_root: pathlib.Path, state: pathlib.Path, dest: pathlib.Path,
             lib: pathlib.Path | None = None) -> int:
    if migrated(state, 'keep'):
        print(migrated(state, 'keep'))
        return 1
    fns = universe_rows(UNIVERSE.read_text())
    defs = module_defs(src_root, lib, {p for p, _ in fns})
    own: dict[str, set[str]] = {}
    ranks = {r['path']: r['rank'] for r in read_tsv(state / 'order.tsv')}
    seen = set()
    rows = ['file\tsource\tfunction\tkernel\tsha256\tarch']
    gone = 0
    dest.mkdir(parents=True, exist_ok=True)
    for c in sorted(read_tsv(state / 'compile.tsv'), key=lambda c: int(ranks[c['path']])):
        if not built(c) or c['kernels'] == '-':
            continue
        if not emitted(state / 'out' / out_key(c['path']), posixpath.basename(c['path'])[:-5],
                       c['kernels'].split(',')):
            gone += 1
            continue
        for k in c['kernels'].split(','):
            f = state / 'out' / out_key(c['path']) / k
            text = f.read_text()
            kern = kernel_of(text)
            fn = universe_fn(kern, fns, defs) if kern else None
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
    print(f'kept {len(rows) - 1} files; {gone} built rows read as not built, their host file or a '
          'listed per-kernel file missing')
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
    whose kinds.tsv row (`theorem, program, entry, kind, witness`) at that program and entry is
    `safe` (its relation constant `True` or the address check) with a witness (not `-`: a theorem
    the kernel checked applies `T` there, so `T`'s premises and admission have an inhabitant), and
    which has a witness in witnesses.tsv at that program and entry with the address check (a row
    `theorem, witness, check, program, function, entry` whose witness is a theorem in the witness
    form, not `-`, whose `check` column is `apart`: its observed blocks are apart, and whose
    `program` and `entry` are the row's: the witness observes a run of that kernel of that
    program), gives that (digest, entry) `T (witness W)`, one per such witness, sorted. So a
    witness at a choice whose blocks overlap supplies nothing, a theorem about two programs whose
    witness runs one supplies nothing at the other's digest, a theorem about two kernels of one
    file whose witness runs one supplies nothing at the other's entry, a row whose entry is `-`
    (an open function) is supplied by no witness, and a `mojo_safe` in a comment, a string or a
    refused twin under `#guard_msgs` adds no declaration and supplies nothing; a theorem with a
    `safe` term at one kernel of a file and a `correct` one at another is supplied at the first
    only, and a `safe` row whose witness is `-` supplies nothing. Rows of the older formats (five
    columns, no entry; kinds.tsv's three, no entry, or four, no witness) are read as no row."""
    def rows(text: str, n: int) -> list[list[str]]:
        out = []
        for line in text.split('\n')[1:]:
            cols = line.split('\t')
            if line and not line.startswith('#') and len(cols) == n:
                out.append(cols)
        return out
    safe = {(r[0], r[1], r[2]) for r in rows(kinds, 5) if r[3] == 'safe' and r[4] != '-'}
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
    with none of those (`no test launches it`, its reason from `unlaunched` and the order rows'
    `reaches`, read as empty for an order.tsv with no such column). A kept file's function path
    is `where`'s, else the one path of that name the file reaches. The last column, `theorem`,
    is a kept file's supplied theorems at its digest and kernel (`theorems`, from `supplied`: `T
    (witness W)`, joined by `; `) or `-`: the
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
    reach = collections.defaultdict(list)
    paths_of = collections.defaultdict(set)
    for r in order_rows:
        for n, p, w in parse_reached(r.get('reaches', '-')):
            reach[p, n].append((r, w))
            paths_of[r['path'], n].add(p)
    for k in kept:
        a = by_key.get((k['sha256'], k['kernel'], rev), none)
        if a is not none:
            tried[a['outcome']] += 1
        ps = sorted(paths_of[k['source'], k['function']])
        fp = where(k['function'], k['source']) or (ps[0] if len(ps) == 1 else '-')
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
            elif (to := pending(c, logs.get(r['path'], ''))):
                out = 'not compiled'
                why = (f'the file failed at {c["arch"]}, an older target than its constraint '
                       f'names ({to}): its compile there is pending')
            elif not built(c) and (amd := amd_only(logs.get(r['path'], ''))):
                out, why = 'not compiled', f'an AMD or Apple test by its compile log: {amd}'
            elif not built(c) and c['exit'] in OWN_EXIT:
                out, why = 'not compiled', OWN_EXIT[c['exit']]
            elif not built(c):
                out, why = 'the file does not build', first_error(logs.get(r['path'], '')) \
                    if c['exit'] != '0' else 'mojo exited 0 but its host file or a per-kernel ' \
                    'file is missing'
            else:
                out = 'not compiled'
                why = f'the file built at {c["arch"]} and emitted no specialization of it'
            rows.append((n, fp, r['path'], '-', '-', out, why, '-'))
        if fp != '-' and not has[fp, n] and not launched.get((fp, n)):
            why = unlaunched(reach.get((fp, n), []), comp, any(m == n for _, m in launched),
                             logs)
            rows.append((n, fp, '-', '-', '-', 'no test launches it', why, '-'))
    rows.sort()
    return header + ' ' + counts(rows, tried, rev, ran or []) + \
        '\nfunction\tpath\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n' + \
        ''.join('\t'.join(r) + '\n' for r in rows)


NAMED_WHY = ('the files that launch its name launch another function of that name, or do not say '
             'which')
REACH_WHY = ['the files that reach it built and emitted no specialization of it',
             'the files that reach it did not build',
             'the files that reach it failed at an older target than their constraint names',
             'the files that reach it were not compiled']
UNLAUNCHED = ['no listed file reaches it', NAMED_WHY] + REACH_WHY


def pending(c: dict | None, log: str) -> str | None:
    """The newer target a file's last compile row (`c`, None for none) failed short of: when the
    row is not built (`built`), the target `retry_arch` reads from its log `log` (the file's
    `compile.log`), else None (built, a failure with no newer target to try, or not compiled)."""
    return retry_arch(log, c['arch']) if c is not None and not built(c) else None


def unlaunched(reaching: list[tuple[dict, str]], comp: dict[str, dict], named: bool,
               logs: dict[str, str]) -> str:
    """The reason of the `no test launches it` row of a universe function that no listed file
    launches by name (with that path) and no compiled file specializes, from the files that reach
    it in the call graph (`reaching`: each file's order.tsv row and the wrapper, order.tsv's
    order): with none, `no listed file reaches it` (or, when some file launches its name,
    `NAMED_WHY`); else the most advanced status of those files, `REACH_WHY`'s order (some built
    and emitted no specialization of it, else some did not build, else some failed at a target
    older than the one their log's constraint names (`pending`, from `logs`: path -> its
    `compile.log`), so their compile at that target is still to come, else none was compiled:
    an AMD or Apple test by its path or by its log (`amd_only`: a failed compile counts as
    such, not as one that did not build), a compile that timed out, was killed or left no
    status line (`OWN_EXIT`), or not reached by a round), with the count of the
    files at that status among those that reach it and the first three, each with its wrapper
    (`name (path)`, or `its own function`)."""
    if not reaching:
        return NAMED_WHY if named else UNLAUNCHED[0]

    def status(r: dict) -> int:
        c = comp.get(r['path'])
        log = logs.get(r['path'], '')
        if r['arch'] == '-' or c is None or not built(c) and (amd_only(log) or
                                                              c['exit'] in OWN_EXIT):
            return 3
        return 0 if built(c) else 2 if pending(c, log) else 1
    best = min(status(r) for r, _ in reaching)
    sel = [(r, w) for r, w in reaching if status(r) == best]
    first = '; '.join(r['path'] + ' through ' + (
        f'{w.split(":", 1)[1]} ({w.split(":", 1)[0]})' if w != '-' else 'its own function')
        for r, w in sel[:3])
    return (f'{REACH_WHY[best]} ({len(sel)} of the {len(reaching)} files that reach it: {first}'
            f'{"; ..." if len(sel) > 3 else ""})')


def counts(rows: list[tuple[str, ...]], tried: collections.Counter, rev: str,
           ran: list[str]) -> str:
    """What sweep.tsv's rows count, for its header: the rows; the kept files' rows (a digest in
    the `sha256` column, one row per kept file and kernel), split into those attempted at
    checker revision `rev` (`tried`, by outcome: each such row's outcome is its attempt's) and
    those not attempted at it; the trees the attempt step at `rev` ran at (`ran`; `a tree
    runs.tsv does not record` when empty); the rows of no kept file, by outcome, and the `no test
    launches it` rows by the start of their reason (`UNLAUNCHED`, from `unlaunched`; a reason none
    of those starts is counted as `another`); and the kept
    rows the `theorem` column annotates, by outcome (each is counted at its own outcome too: a
    supplied theorem is not an outcome)."""
    kept = [r for r in rows if r[4] != '-']
    other = collections.Counter(r[5] for r in rows if r[4] == '-')
    sup = collections.Counter(r[5] for r in kept if r[7] != '-')
    n = sum(tried.values())
    nl = collections.Counter(next((u for u in UNLAUNCHED if r[6].startswith(u)), 'another')
                             for r in rows if r[5] == 'no test launches it')
    why = ', '.join(f'{u} {nl[u]}' for u in UNLAUNCHED + ['another'] * ('another' in nl))

    def by(c: collections.Counter, outs: list[str]) -> str:
        return ', '.join(f'{o} {c[o]}' for o in outs)
    at = (('tree ' if len(ran) == 1 else 'trees ') + ', '.join(ran)) if ran else \
        'a tree runs.tsv does not record'
    return (f'{len(rows)} rows. {len(kept)} rows of kept files (a digest and a kernel each): {n} '
            f'attempted at checker revision {rev} (the attempt step at {at}), by outcome '
            f'{by(tried, OUTCOMES[:4])}; {len(kept) - n} not attempted at that revision '
            f'(automation failure, reason `not attempted at revision {rev}`). '
            f'{len(rows) - len(kept)} rows of no kept file, by outcome {by(other, OUTCOMES[4:])}; '
            f'`no test launches it` by reason: {why}. '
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


def compiled_counts(compiled: list[dict], runs: str) -> str:
    """The header's compile counts: the files compile.tsv has rows of (`compiled`), compiled by
    all the compile runs of the state, and the files the last compile run wrote rows of, from the
    last row of compile_runs.tsv's text `runs` (its start and end; `not recorded` when the state
    has no such row, a state written before runs were recorded)."""
    total = f'{len({c["path"] for c in compiled})} files compiled in all (compile.tsv\'s paths)'
    last = read_tsv_text(runs)[-1:] if runs else []
    if not last:
        return total + ', the last compile run not recorded'
    r = last[0]
    return (f'{total}, {r["compiled"]} of them by the last compile run ({r["start"]} to '
            f'{r["end"]}, compile_runs.tsv)')


def cmd_table(src: pathlib.Path, state: pathlib.Path, files: pathlib.Path, commit: str,
              nightly: str, rnd: str) -> int:
    """Writes roadmap/kernels/sweep.tsv (`table`), the kept files' bytes read under `files`;
    writes nothing and returns 1 when a kept file's bytes have another digest than kept.tsv
    records."""
    if migrated(state, 'table'):
        print(migrated(state, 'table'))
        return 1
    fns = universe_rows(UNIVERSE.read_text())
    order_rows = read_tsv(state / 'order.tsv')
    compiled = read_tsv(state / 'compile.tsv')
    logs = {}
    for c in compiled:
        lf = state / 'out' / out_key(c['path']) / 'compile.log'
        logs[c['path']] = lf.read_text() if lf.exists() else ''
    rev, here = revision(ROOT), tree(ROOT)
    cr = state / 'compile_runs.tsv'
    header = (f'# The breadth sweep at modular/modular@{commit}, Mojo {nightly}, round {rnd}, '
              f'written by scripts/safe_sweep.py table at tree {here}: {len(order_rows)} test '
              f'files ordered, {compiled_counts(compiled, cr.read_text() if cr.exists() else "")}'
              '; the theorem column from roadmap/llvm-ir/ (scripts/L3Programs.lean).')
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
    rows = [('a.mojo', n) for n in names]
    check('universe_fn exact', universe_fn('vector_addition', rows), 'vector_addition')
    check('universe_fn longest', universe_fn('gemv_kernel_vector_float32_7', rows),
          'gemv_kernel_vector')
    check('universe_fn prefix needs _', universe_fn('gemv_kernelx', rows), None)
    # names the compiler cut short, from the sweep's kept files (one each of the seven functions
    # mapped this way), and refused ones: two functions of the module begin with the cut part
    # (real names), the module is not the function's, or nothing is left of the function's name;
    # each module defining its listed functions only (`defs`)
    src = 'max/kernels/src/'
    cut = [(src + 'nn/routed_rows_finalize.mojo', '_routed_rows_finalize'),
           (src + 'nn/moe.mojo', '_moe_histogram_kernel'),
           (src + 'nn/indexer_k_store.mojo', '_indexer_k_store'),
           (src + 'nn/moe_indices_packed.mojo', '_moe_indices_packed'),
           (src + 'kv_cache/mixed_step_split.mojo', '_rebase_row_offsets_kernel'),
           (src + 'internal_utils/_utils.mojo', 'init_vector_gpu'),
           (src + 'nn/attention/gpu/mla.mojo', 'set_buffer_lengths_to_zero'),
           (src + 'state_space/causal_conv1d.mojo', 'causal_conv1d_update_gpu'),
           (src + 'state_space/causal_conv1d.mojo', 'causal_conv1d_update_gpu_functional'),
           (src + 'nn/moe_indices_packed.mojo', '_moe_route')] + rows
    defs = {p: {n for q, n in cut if q == p} for p, _ in cut}
    check('universe_fn: names cut short', [universe_fn(k, cut, defs) for k in (
        'nn_routed_rows_finalize__route6A6A6A6A_0a163a8c27a43cc8',
        'nn_moe__moe_histogram_kernel6A6A_6c1b1a1ad62a8e5e',
        'nn_indexer_k_store__indexer_k_6A6A_0d3d01a6f7e1c2a3',
        'nn_moe_indices_packed__moe_ind6A6A_7b61b7c3e3d2b5d1',
        'kv_cache_mixed_step_split__reb6A6A_8d6a9b0f0b6e4a62',
        'internal_utils__utils_init_vec6A6A_3a6f8c1d2e4b5a69',
        'nn_attention_gpu_mla_set_buf6A6A6A_1f2e3d4c5b6a7980',
        'state_space_causal_conv1d_caus6A6A6A6A_20415cc4e32bd269',
        'nn_moe_indices_packed__moe_6A6A_7b61b7c3e3d2b5d1',
        'nn_moe__moe_ind6A6A_7b61b7c3e3d2b5d1',
        'nn_moe_6A6A_7b61b7c3e3d2b5d1')],
          ['_routed_rows_finalize', '_moe_histogram_kernel', '_indexer_k_store',
           '_moe_indices_packed', '_rebase_row_offsets_kernel', 'init_vector_gpu',
           'set_buffer_lengths_to_zero', None, None, None, None])
    # against all the functions of the module, not the universe's only: the real kernels of
    # internal_utils/_utils.mojo, whose cut parts `_init_bl` and `init_vec` begin the launched
    # `_init_block_scaled_scales_gpu` and `init_vector_gpu` and the host functions
    # `_init_block_scaled_scales_launch` and `init_vector_launch` the module also defines: none;
    # the control, the module defining the launched ones only; a name with no terminal hash (the
    # shape of the real `test_launch_dims_noop6A6AoApA`, not cut), a module with no file, and the
    # one function beginning so not a universe function (`random_fill`): none
    utils = src + 'internal_utils/_utils.mojo'
    ufs = [(utils, '_init_block_scaled_scales_gpu'), (utils, 'init_vector_gpu')]
    real = ('internal_utils__utils__init_bl6A6A6A6A_35252bd533799950',
            'internal_utils__utils_init_vec6A6A6A6A_70eb9d040aeb37d2')
    both = {utils: {'_init_block_scaled_scales_gpu', '_init_block_scaled_scales_launch',
                    'init_vector_gpu', 'init_vector_launch', 'random_fill'}}
    only = {utils: {n for _, n in ufs}}
    check('universe_fn: a cut name against the module\'s functions',
          [[universe_fn(k, ufs, d) for k in real] for d in (both, only)]
          + [universe_fn('internal_utils__utils_init_vec6A6AoApA', ufs, only),
             universe_fn(real[1], ufs, {}), universe_fn(real[1], ufs),
             universe_fn('internal_utils__utils_random6A6A6A6A_70eb9d040aeb37d2', ufs, both)],
          [[None, None], ['_init_block_scaled_scales_gpu', 'init_vector_gpu'], None, None, None,
           None])
    with tempfile.TemporaryDirectory() as d:
        lib, root = pathlib.Path(d) / 'lib', pathlib.Path(d) / 'root'
        for t, q in ((lib, utils), (root, 'max/examples/e.mojo'), (root, utils + '.x')):
            (t / q).parent.mkdir(parents=True, exist_ok=True)
            (t / q).write_text('def init_vector_gpu():\n    pass\n\n'
                               '# def init_vector_launch():\nfn f[](x: Int):\n    pass\n')
        check('module_defs: the library for its paths, else the root',
              [module_defs(root, lib, {utils, 'max/examples/e.mojo', 'max/examples/none.mojo'}),
               module_defs(root, None, {utils})],
              [{utils: {'init_vector_gpu', 'f'}, 'max/examples/e.mojo': {'init_vector_gpu', 'f'}},
               {}])
    check('arch amd', arch_of('max/kernels/test/gpu/linalg/test_amd_matmul_asm.mojo'), None)
    sm100 = 'max/kernels/test/gpu/linalg/test_matmul_sm100_bf16.mojo'
    check('arch sm100', arch_of(sm100), 'sm_100a')
    check('arch tma', arch_of('max/kernels/test/gpu/layout/tma/test_tma_load.mojo'), 'sm_90a')
    check('arch default', arch_of('max/examples/gpu-functions/vector_addition.mojo'), 'sm_80')
    # the retry's target, from the first constraint note of real sm_80 failures' logs (the error
    # and note lines' paths shortened): a newer NVIDIA target is retried, an AMD, Apple or build
    # flag constraint is not, and only the first constraint note counts
    note = 'a.mojo:1:1: error: function instantiation failed\nb.mojo:2:5: note: constraint failed: '
    retry = {'SM100MLA.decode_dispatch requires an SM100 GPU.': 'sm_100a',
             'The tcgen05 instructions are only applicable on nVidia Blackwell (sm_100a, sm_101a) '
             'hardware.': 'sm_100a',
             'only supported on NVIDIA GPUs with SM 100 or newer': 'sm_100a',
             'This kernel is only supported on SM100 or SM120': 'sm_100a',
             'gated block-scaled quantization needs SM100 or SM120, or CDNA4 (MI355X) with E8M0 '
             'scales and 32-element blocks': 'sm_100a',
             '1D TMA copies are currently only supported on SM100+ GPUs': 'sm_100a',
             'block rank identifier is only supported by NVIDIA SM90+ GPUs': 'sm_90a',
             'elect one sync is only implemented for NVIDIA SM90+ GPUs': 'sm_90a',
             'this target does not support thread block cluster launch': 'sm_90a',
             'Only support SM100, SM90, or AMD GPUs': 'sm_90a',
             'test_mxfp6_fused_silu requires MI355X (CDNA4)': None,
             'from_expcnt is only supported on AMD CDNA GPUs': None,
             'This intrinsic is only defined for AMD GPUs': None,
             'build with -D MAX_CHECK_PDL_WAIT=True': None,
             'no valid implementation of mma for a=8xbfloat16, b=8xbfloat16, c=4xfloat32, '
             'd=4xfloat32': None, '': None}
    check('retry_arch: real constraint notes', {t: retry_arch(note + t + '\n', 'sm_80')
                                                for t in retry}, retry)
    check('retry_arch: no note, the first note only, an older or the same target',
          [retry_arch('a.mojo:1:1: error: failed to translate an offload kernel to LLVM IR\n',
                      'sm_80'),
           retry_arch(note + 'requires MI355X\n' + note + 'requires an SM100 GPU\n', 'sm_80'),
           retry_arch(note + 'requires SM90+\n', 'sm_90a'),
           retry_arch(note + 'requires an SM100 GPU\n', 'sm_90a'),
           retry_arch(note + 'requires an SM100 GPU\n', 'sm_100a')],
          [None, None, None, 'sm_100a', None])
    # the real `Cannot select` lines of the three SM90-only crashes at sm_80 retry at sm_90a
    # (`INTRINSIC_TARGET`); neighbours the table does not name (mbarrier.arrive without
    # expect_tx, sm_80 on; fence.proxy.async, sm_90 on) give no retry, nor does sm_90a itself;
    # a constraint note goes first
    sel = 'LLVM ERROR: Cannot select: intrinsic %llvm.nvvm.'
    check('retry_arch: an intrinsic the target cannot select', [retry_arch(sel + i + '\n', a) for
                                                                i, a in (
        ('fence.proxy.tensormap_generic.acquire.gpu', 'sm_80'),
        ('mbarrier.arrive.expect.tx.scope.cta.space.cta', 'sm_80'),
        ('fence.proxy.tensormap_generic.release.gpu', 'sm_80'),
        ('mbarrier.arrive.scope.cta.space.cta', 'sm_80'), ('fence.proxy.async.shared_cta', 'sm_80'),
        ('fence.proxy.tensormap_generic.acquire.gpu', 'sm_90a'))] + [retry_arch(
            note + 'requires an SM100 GPU\n' + sel + 'mbarrier.arrive.expect.tx.x\n', 'sm_80')],
          ['sm_90a', 'sm_90a', 'sm_90a', None, None, None, 'sm_100a'])
    amd = {t: t for t in ('from_expcnt is only supported on AMD CDNA GPUs',
                          'This intrinsic is only defined for AMD GPUs',
                          'The buffer_store function is only applicable on AMDGPU hardware.',
                          'test_mxfp6_send_buf requires MI355X (CDNA4)',
                          '32x32x64 f8f6f4 MFMA test requires MI355X',
                          'requires an RDNA3 GPU', 'only supported on Apple Metal GPUs')}
    amd.update({t: None for t in (
        'The tcgen05 instructions are only applicable on nVidia Blackwell (sm_100a, sm_101a) '
        'hardware.', 'requires MI300X or SM90', 'requires an AMD or a CUDA GPU',
        'Unsupported mma shape.', 'build with -D MAX_CHECK_PDL_WAIT=True', '')})
    check('amd_only: real constraint notes, and notes that also name NVIDIA or name no target',
          {t: amd_only(note + t + '\n') for t in amd}, amd)
    check('amd_only: no note, the first note only',
          [amd_only('a.mojo:1:1: error: requires an AMD GPU\n'),
           amd_only(note + 'requires SM90+\n' + note + 'requires MI355X\n'),
           amd_only(note + 'requires MI355X\n' + note + 'requires SM90+\n')],
          [None, None, 'requires MI355X'])
    # one launch scanner: `launch_sites` gives kernel_universe's launches on its own cases
    sites = []
    for text, found, _ in kernel_universe.LAUNCH_CASES:
        code = kernel_universe.mojo_code(text)
        sites.append([(code.count('\n', 0, o) + 1, n.split('.')[-1])
                      for o, n in launch_sites(code)] == found)
    check('launch_sites: kernel_universe.LAUNCH_CASES', sites, [True] * len(sites))
    sig = ('def f[T: AnyType, //, n: Int = 4](mut self, x: T, *args: Int, ref [o] y: Int, '
           'owned z: Int) -> Int:\n')
    body = ('    var a, b = g(1), 2\n    comptime C = 3\n    for i, j in zip(p, q):\n'
            '        pass\n    with open(p) as fh:\n        pass\n    fn inner(\n'
            '        w: Int,\n    ):\n        pass\n    if (m := g()):\n        e = 1\n'
            '    h(\n        kw=1,\n    )\n    return T(a)\n')
    bl = kernel_universe.mojo_code(sig + body).split('\n')
    check('file_defs: the def line, the signature\'s last line, the end',
          file_defs(sig + body)[0], ('f', 0, 0, len(bl)))
    # the nested function `inner` (lines 7 to 10) binds `w` on its own lines only
    outer = set('T n x args y z a b C i j fh inner m e'.split())
    check('bound_names: parameters, locals, targets, a nested function and its scope',
          bound_names(bl, 0, 0, len(bl)), [outer] * 7 + [outer | {'w'}] * 4 + [outer] * 7)
    cf = kernel_universe.mojo_code(
        'def g():\n    comptime for q, r in zip(a, b):\n        comptime if q:\n'
        '            pass\n    comptime match q:\n        pass\n    comptime assert q\n'
        '    comptime N = 2\n').split('\n')
    check('bound_names: a comptime for target, comptime if, match and assert bind nothing',
          bound_names(cf, 0, 0, len(cf))[0], {'q', 'r', 'N'})
    own = 'def k():\n    pass\nctx.enqueue_function[k, k]()\n'
    check('own kernel', universe_launches(own, names), [])
    alias = 'comptime kk = mod.gemv_kernel\nctx.enqueue_function[kk, kk]()\n'
    check('alias', universe_launches(alias, names), ['gemv_kernel'])
    files = {'b.mojo': 'x' * 50 + '\nctx.enqueue_function[k, k]()\n', 'a.mojo': 'x' * 10,
             'c.mojo': '# ctx.enqueue_function[k, k]()\n',
             'd.mojo': 'ctx.enqueue_function[k, k]()\n'}
    check('order', [p for p, *_ in order(files, names)], ['d.mojo', 'b.mojo', 'a.mojo', 'c.mojo'])
    orows = [dict(rank='0', path='d.mojo', bytes='1', arch='sm_80', launches='k'),
             dict(rank='1', path='b.mojo', bytes='2', arch='sm_80', launches='k'),
             dict(rank='2', path='e.mojo', bytes='3', arch='-', launches='vector_addition')]
    orows.append(dict(rank='3', path='f.mojo', bytes='4', arch='sm_80', launches='k'))
    comp = [dict(path='d.mojo', arch='sm_80', exit='0', built='host', kernels='d_k_1.nvptx.ll'),
            dict(path='b.mojo', arch='sm_80', exit='1', built='host', kernels='-'),
            dict(path='f.mojo', arch='sm_80', exit='0', built='host', kernels='f_other_1.nvptx.ll')]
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
    # the header splits the `no test launches it` rows by reason (`unlaunched`)
    SPLIT = ('; `no test launches it` by reason: no listed file reaches it 2, the files that '
             'launch its name launch another function of that name, or do not say which 1, the '
             'files that reach it built and emitted no specialization of it 0, the files that '
             'reach it did not build 0, the files that reach it failed at an older target '
             'than their constraint names 0, the files that reach it were not compiled 0.')
    # the header's counts: 10 rows, 3 of kept files (k_1 attempted at r1, k_2 and k_3 not), 7 of
    # no kept file; no tree recorded, no theorem
    want = ('# h 10 rows. 3 rows of kept files (a digest and a kernel each): 1 attempted at '
            'checker revision r1 (the attempt step at a tree runs.tsv does not record), by '
            'outcome proved 0, importer refusal 0, automation failure 1, counterexample 0; 2 not '
            'attempted at that revision (automation failure, reason `not attempted at revision '
            'r1`). 7 rows of no kept file, by outcome not compiled 3, no test launches it 3, the '
            'file does not build 1' + SPLIT + ' The theorem column annotates 0 of the kept '
            'files\' rows '
            '(none), each counted at its outcome above: a supplied theorem is not an outcome.\n'
            'function\tpath\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n'
            f'_bmm0_bs\t{lib}mha.mojo\th.mojo\t-\t-\tnot compiled\tan AMD or Apple test\t-\n'
            f'_bmm0_bs\t{lib}mha_cross.mojo\t-\t-\t-\tno test launches it\tthe files that '
            'launch its name launch another function of that name, or do not say which\t-\n'
            'gemv_kernel\tg.mojo\t-\t-\t-\tno test launches it\tno listed file reaches it\t-\n'
            'gemv_kernel_vector\tg.mojo\t-\t-\t-\tno test launches it\tno listed file reaches '
            'it\t-\n'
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
    kinds = ('theorem\tprogram\tentry\tkind\twitness\nT.a.safe_at\tT.a.prog\tka\tsafe\tT.a.obs\n'
             'T.b.safe_at\tT.b.prog\tkb\tsafe\t-\nT.a.sound_of\tT.a.prog\tka\tsummary\tT.a.obs\n'
             'T.d.safe_at\tT.d.prog\tka\tsafe\tT.d.obs\nT.e.safe_at\tT.e.prog\tke\tsafe\tT.e.obs\n'
             'T.f.safe_at\tT.f.prog\tkf\tsafe\tT.f.obs\n')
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
        'theorem\tmodule\tprogram\tfile\tsha256\tentry\n',
        'theorem\tprogram\tentry\tkind\twitness\n',
        'theorem\twitness\tcheck\tprogram\tfunction\tentry\n', now.get), {})
    # the older formats (programs.tsv and witnesses.tsv with no entry column) are read as no row
    check('supplied: the five-column format', supplied(
        'theorem\tmodule\tprogram\tfile\tsha256\n'
        'T.a.safe_at\tT\tT.a.prog\ttests/sweep/c/a.ll\tcc\n', kinds,
        'theorem\twitness\tcheck\tprogram\tfunction\n'
        'T.a.safe_at\tT.a.obs\tapart\tT.a.prog\tT.a.fn\n', now.get), {})
    # kinds.tsv's three-column format (no entry) and four-column format (no witness) are read as
    # no row: nothing is safe
    check('supplied: the three-column kinds', supplied(
        progs, 'theorem\tprogram\tkind\nT.a.safe_at\tT.a.prog\tsafe\n', wits, now.get), {})
    check('supplied: the four-column kinds', supplied(
        progs, 'theorem\tprogram\tentry\tkind\nT.a.safe_at\tT.a.prog\tka\tsafe\n', wits,
        now.get), {})
    # a `safe` row whose witness column is `-` (no inhabitant of the theorem's premises and
    # admission) supplies nothing, though witnesses.tsv names a witness with the check
    check('supplied: a safe row with no witness', supplied(
        progs, kinds.replace('ka\tsafe\tT.a.obs', 'ka\tsafe\t-'), wits, now.get), {})
    # a safe theorem about two sweep programs (T.g.prog at gg2, T.h.prog at hh2) whose one
    # witness observes a run of T.g.prog only: T.g.prog's digest gets it, T.h.prog's nothing
    two = supplied(progs + 'T.gh.safe_at\tT\tT.g.prog\ttests/sweep/c/g.ll\tgg2\tkg\n'
                   'T.gh.safe_at\tT\tT.h.prog\ttests/sweep/c/h.ll\thh2\tkh\n',
                   kinds + 'T.gh.safe_at\tT.g.prog\tkg\tsafe\tT.gh.obs\n'
                   'T.gh.safe_at\tT.h.prog\tkh\tsafe\tT.gh.obs\n',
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
                   kinds + 'T.w.safe_at\tT.w.prog\te1\tsafe\tT.w.obs\n'
                   'T.w.safe_at\tT.w.prog\te2\tsafe\tT.w.obs\n',
                   wits + 'T.w.safe_at\tT.w.obs\tapart\tT.w.prog\tT.w.fn_1\te2\n',
                   {**now, 'tests/sweep/c/w.ll': 'ww'}.get)
    # the kinds join: a theorem with a `safe` term at kernel e2 and a `correct` one at e1 of one
    # file, witnessed with the check at both: (ww, e2) gets it, (ww, e1) nothing (its kind there
    # is no `safe`)
    kj = supplied(progs + 'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te1\n'
                  'T.w.safe_at\tT\tT.w.prog\ttests/sweep/c/w.ll\tww\te2\n',
                  kinds + 'T.w.safe_at\tT.w.prog\te1\tcorrect\tT.w.obs\n'
                  'T.w.safe_at\tT.w.prog\te2\tsafe\tT.w.obs\n',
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
        'file, by outcome not compiled 3, no test launches it 3, the file does not build 1' +
        SPLIT + ' The theorem column annotates 1 of the kept files\' rows (automation failure 1), '
        'each counted '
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
    # the call graph (`Graph`, `reached`): a test file `t1` calls `run_one` (a wrapper one call
    # deep: it launches k_one), `run_two` (two calls deep: it calls `outer_call` of another module,
    # `.deep`, which launches k_two through a `comptime` alias of a module-qualified name), `ping`
    # (a cycle with `pong`; `ping` launches k_three), `over` (overloaded: its launch of k_four is
    # not followed), a method of a value and a name from a package outside the trees (unresolved),
    # and launches its own `k_five` (not the universe's k_five); `t2` reaches k_one through a
    # module beside it (`helper`, the directory `-I` adds)
    kl = 'max/kernels/src/linalg/'
    tree = {
        kl + 'kern.mojo': ''.join(f'fn k_{w}(x: Int):\n    pass\n\n'
                                  for w in ('one', 'two', 'three', 'four', 'five')),
        kl + 'wrap.mojo': (
            'from linalg.kern import k_one, k_three, k_four\nfrom .deep import outer_call\n\n'
            'def run_one(ctx: DeviceContext):\n'
            '    ctx.enqueue_function[k_one, k_one](grid_dim=1)\n\n'
            'def run_two(\n    ctx: DeviceContext,\n):\n    outer_call(ctx)\n\n'
            'def ping(n: Int):\n    if n > 0:\n        pong(n - 1)\n'
            '    ctx.enqueue_function[k_three, k_three]()\n\n'
            'def pong(n: Int):\n    ping(n)\n\n'
            'def over(n: Int):\n    ctx.enqueue_function[k_four, k_four]()\n\n'
            'def over(n: Float32):\n    pass\n'),
        kl + 'deep.mojo': ('import linalg.kern as kern\n\ndef outer_call(ctx: DeviceContext):\n'
                           '    comptime kk = kern.k_two\n    ctx.enqueue_function[kk, kk]()\n'),
        'max/kernels/test/gpu/a/t1.mojo': (
            'from linalg.wrap import run_one, run_two, ping, over\nfrom gpu.host import '
            'DeviceContext\n\nfn k_five(x: Int):\n    pass\n\ndef main():\n'
            '    var ctx = DeviceContext()\n    run_one(ctx)\n    run_two(ctx)\n    ping(3)\n'
            '    over(1)\n    ctx.enqueue_function[k_five, k_five]()\n    ctx.synchronize()\n'),
        'max/kernels/test/gpu/a/helper.mojo': ('from linalg.wrap import run_one\n\n'
                                               'def go(ctx: DeviceContext):\n    run_one(ctx)\n'),
        'max/kernels/test/gpu/a/t2.mojo': 'from helper import go\n\ndef main():\n    go(ctx)\n'}
    ufns = {(kl + 'kern.mojo', 'k_' + w) for w in ('one', 'two', 'three', 'four', 'five')}
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: one deep, two deep, a cycle; not overloaded, not its own',
          reached(g, 'max/kernels/test/gpu/a/t1.mojo', ufns),
          [f'k_one@{kl}kern.mojo<{kl}wrap.mojo:run_one',
           f'k_three@{kl}kern.mojo<{kl}wrap.mojo:ping',
           f'k_two@{kl}kern.mojo<{kl}wrap.mojo:run_two'])
    check('reached: a module beside the test', reached(g, 'max/kernels/test/gpu/a/t2.mojo', ufns),
          [f'k_one@{kl}kern.mojo<max/kernels/test/gpu/a/helper.mojo:go'])
    check('graph: unresolved calls by kind', dict(g.unresolved),
          {'outside': 1, 'overloaded': 1, 'method': 1})
    # a wrapper whose launch's name is on the line after its `enqueue_function[` (reached from
    # t3); the names a function binds: a parameter and a local alias that shadow the imported
    # wrapper `run_one` and a parameter that shadows the imported kernel `k_three` are calls and
    # a launch of no node (t4 reaches nothing); the control, the unshadowed call of `run_one`,
    # is followed (t5)
    tree[kl + 'wrap2.mojo'] = (
        'from linalg.kern import k_two, k_three\nfrom linalg.wrap import run_one\n\n'
        'def run_split(ctx: DeviceContext):\n    ctx.enqueue_function[\n'
        '        k_two, k_two\n    ](grid_dim=1)\n\n'
        'def by_param(run_one: OpaquePointer, ctx: DeviceContext):\n    run_one(ctx)\n\n'
        'def by_alias(ctx: DeviceContext):\n    comptime run_one = Int\n    run_one(ctx)\n\n'
        'def by_launch_param[k_three: AnyType](ctx: DeviceContext):\n'
        '    ctx.enqueue_function[k_three, k_three]()\n\n'
        'def plain(ctx: DeviceContext):\n    run_one(ctx)\n')
    for t, calls in (('t3', 'run_split'), ('t4', 'by_param, by_alias, by_launch_param'),
                     ('t5', 'plain')):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap2 import {calls}\n\ndef main():\n'
            + ''.join(f'    {c}(1)\n' for c in calls.split(', ')))
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a launch over two lines, shadowed names, the control',
          [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns) for t in ('t3', 't4', 't5')],
          [[f'k_two@{kl}kern.mojo<{kl}wrap2.mojo:run_split'], [],
           [f'k_one@{kl}kern.mojo<{kl}wrap2.mojo:plain']])
    check('graph: the calls of bound names', dict(g.unresolved), {'local': 2})
    # a `comptime for` target that shadows the imported wrapper `run_one`, and a nested
    # function's parameter that shadows it inside the nested function: calls of no node (t6
    # reaches nothing); a nested function's parameter or local of that name leaves the outer
    # function's call of `run_one` followed (t7, t8)
    tree[kl + 'wrap3.mojo'] = (
        'from linalg.wrap import run_one\n\n'
        'def by_comptime_for(ctx: DeviceContext):\n    comptime for run_one in range(2):\n'
        '        run_one(ctx)\n\n'
        'def nested_own(ctx: DeviceContext):\n    def helper(run_one: Int):\n'
        '        run_one(ctx)\n    helper(1)\n\n'
        'def nested_param(ctx: DeviceContext):\n    def helper(run_one: Int):\n'
        '        pass\n    run_one(ctx)\n\n'
        'def nested_local(ctx: DeviceContext):\n    def helper():\n'
        '        var run_one = 1\n    run_one(ctx)\n')
    for t, calls in (('t6', 'by_comptime_for, nested_own'), ('t7', 'nested_param'),
                     ('t8', 'nested_local')):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap3 import {calls}\n\ndef main():\n'
            + ''.join(f'    {c}(1)\n' for c in calls.split(', ')))
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: a comptime for target, a nested function\'s parameter and local',
          [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns) for t in ('t6', 't7', 't8')],
          [[], [f'k_one@{kl}kern.mojo<{kl}wrap3.mojo:nested_param'],
           [f'k_one@{kl}kern.mojo<{kl}wrap3.mojo:nested_local']])
    # an alias's owning scope: an outer alias, then a nested function's alias of that name, then
    # the outer launch resolves to the outer alias (t9); a file-level alias, then another
    # function's local alias of that name, then a launch resolves to the file-level one (t12);
    # the controls: an alias in the nested function holding the launch (t10), one in the
    # enclosing function of the nested function holding the launch (t11), and both in a function
    # whose signature's last line is at its `def`'s indent, its nested functions in its body
    # (t13, as in test_wmma.mojo)
    tree[kl + 'wrap4.mojo'] = (
        'from linalg.kern import k_one, k_two, k_three, k_four, k_five\n\n'
        'comptime KF = k_four\n\ndef other():\n    comptime KF = k_five\n    pass\n\n'
        'def nested_exited(ctx: DeviceContext):\n    comptime K = k_one\n    def helper():\n'
        '        comptime K = k_two\n        pass\n    ctx.enqueue_function[K, K]()\n\n'
        'def same_scope(ctx: DeviceContext):\n    comptime K = k_one\n    def helper():\n'
        '        comptime K = k_two\n        ctx.enqueue_function[K, K]()\n    helper()\n\n'
        'def enclosing(ctx: DeviceContext):\n    comptime K = k_three\n    def helper():\n'
        '        ctx.enqueue_function[K, K]()\n    helper()\n\n'
        'def file_level(ctx: DeviceContext):\n    ctx.enqueue_function[KF, KF]()\n')
    tree['max/kernels/test/gpu/b/t13.mojo'] = (
        'from linalg.kern import k_one, k_two\n\ndef run_outer(\n    n: Int,\n):\n'
        '    comptime K = k_one\n    def helper(ctx: DeviceContext):\n'
        '        ctx.enqueue_function[K, K]()\n    def helper2(ctx: DeviceContext):\n'
        '        comptime K = k_two\n        ctx.enqueue_function[K, K]()\n'
        '    helper(1)\n    helper2(1)\n\ndef main():\n    run_outer(1)\n')
    fours = ('nested_exited', 'same_scope', 'enclosing', 'file_level')
    for t, f in zip(('t9', 't10', 't11', 't12'), fours):
        tree[f'max/kernels/test/gpu/b/{t}.mojo'] = (
            f'from linalg.wrap4 import {f}\n\ndef main():\n    {f}(1)\n')
    g = Graph(pathlib.Path('/nonexistent'), files=tree)
    check('reached: an alias in its owning scope, not an exited nested function\'s or another '
          'function\'s', [reached(g, f'max/kernels/test/gpu/b/{t}.mojo', ufns)
                           for t in ('t9', 't10', 't11', 't12', 't13')],
          [[f'{k}@{kl}kern.mojo<{kl}wrap4.mojo:{f}'] for k, f in
           zip(('k_one', 'k_two', 'k_three', 'k_four'), fours)]
          + [[f'k_one@{kl}kern.mojo<-', f'k_two@{kl}kern.mojo<-']])
    check('file_defs: a signature\'s last line at its def\'s indent',
          file_defs(tree['max/kernels/test/gpu/b/t13.mojo']),
          [('run_outer', 2, 4, 14), ('main', 14, 14, 17)])
    # a struct header's last line at the struct's indent, a string's last line at column 0 in a
    # call, after an MLIR attribute whose `#` mojo_code reads as a comment (as in amd_tile_io.mojo
    # and test_fast_div.mojo)
    check('file_defs: lines inside brackets opened on an earlier line',
          file_defs('comptime A = __mlir_attr.`[#llvm.x<id= "a">]`\nstruct S[\n    n: Int,\n'
                    '](Copyable):\n    def f(self):\n        g(\n"""x\n""",\n        )\n'
                    '    def h(self):\n        pass\ndef k():\n    pass\n'),
          [('S.f', 4, 4, 9), ('S.h', 9, 9, 11), ('k', 11, 11, 14)])
    check('parse_reached', parse_reached(f'k_one@{kl}kern.mojo<{kl}wrap.mojo:run_one,k@p<-'),
          [('k_one', kl + 'kern.mojo', kl + 'wrap.mojo:run_one'), ('k', 'p', '-')])
    check('parse_reached: an old order.tsv', parse_reached(None), [])
    # the table's `no test launches it` split: fa is reached by x1 (built, no specialization) and
    # x2 (not compiled); fb by x3 (did not build); fc by x2 only; fd by no file; fe has a kept
    # file of x1, its path from x1's reaches (the test's imports do not say which)
    lp = 'l/lib.mojo'
    rr = [dict(rank='0', path='x1', bytes='1', arch='sm_80', launches='-',
               reaches=f'fa@{lp}<{lp}:wa,fe@{lp}<-'),
          dict(rank='1', path='x2', bytes='2', arch='sm_80', launches='-',
               reaches=f'fa@{lp}<{lp}:wb,fc@{lp}<{lp}:wc'),
          dict(rank='2', path='x3', bytes='3', arch='sm_80', launches='-',
               reaches=f'fb@{lp}<{lp}:wa'),
          dict(rank='3', path='x4', bytes='4', arch='sm_80', launches='fh',
               reaches=f'fg@{lp}<{lp}:wa'),
          dict(rank='4', path='x5', bytes='5', arch='sm_80', launches='fi',
               reaches=f'fj@{lp}<{lp}:wa,fb@{lp}<{lp}:wb')]
    rc = [dict(path='x1', arch='sm_80', exit='0', built='host', kernels='x1_fe.nvptx.ll'),
          dict(path='x3', arch='sm_80', exit='1', built='host', kernels='-'),
          dict(path='x4', arch='sm_80', exit='1', built='host', kernels='-'),
          dict(path='x5', arch='sm_80', exit='1', built='host', kernels='-')]
    rk = [dict(file='x1_fe.nvptx.ll', source='x1', function='fe', kernel='fe_1', sha256='ee',
               arch='sm_80')]
    # x4 failed at sm_80 and its log's constraint names SM90: fg, which only x4 reaches, and fh,
    # which x4 launches by name, are pending at that target, each with its own reason; x5 failed
    # at sm_80 on a constraint that names AMD only: fi, which it launches, is not compiled by its
    # log, and fj, which only x5 reaches, too, while fb, which x3 and x5 reach, did not build
    split = table([(lp, f) for f in ('fa', 'fb', 'fc', 'fd', 'fe', 'ff', 'fg', 'fh', 'fi', 'fj')]
                  + [('m/lib.mojo', 'fe')], lambda n, t: None, rr, rc, rk, [], 'r1',
                  {'x4': note + 'requires SM90+\n',
                   'x5': note + 'from_expcnt is only supported on AMD CDNA GPUs\n'}, '# h',
                  {'x1_fe.nvptx.ll': 'ee'}.get)
    check('table: the no-launch split', [l.split('\t')[:2] + l.split('\t')[5:7]
                                          for l in split.split('\n')[2:] if l], [
        ['fa', lp, 'no test launches it', 'the files that reach it built and emitted no '
         f'specialization of it (1 of the 2 files that reach it: x1 through wa ({lp}))'],
        ['fb', lp, 'no test launches it', 'the files that reach it did not build (1 of the 2 '
         f'files that reach it: x3 through wa ({lp}))'],
        ['fc', lp, 'no test launches it', 'the files that reach it were not compiled (1 of the 1 '
         f'files that reach it: x2 through wc ({lp}))'],
        ['fd', lp, 'no test launches it', 'no listed file reaches it'],
        ['fe', lp, 'automation failure', 'not attempted at revision r1'],
        ['fe', 'm/lib.mojo', 'no test launches it', 'no listed file reaches it'],
        ['ff', lp, 'no test launches it', 'no listed file reaches it'],
        ['fg', lp, 'no test launches it', 'the files that reach it failed at an older target than '
         f'their constraint names (1 of the 1 files that reach it: x4 through wa ({lp}))'],
        ['fh', '-', 'not compiled', 'the file failed at sm_80, an older target than its '
         'constraint names (sm_90a): its compile there is pending'],
        ['fh', lp, 'no test launches it', NAMED_WHY],
        ['fi', '-', 'not compiled', 'an AMD or Apple test by its compile log: from_expcnt is only '
         'supported on AMD CDNA GPUs'],
        ['fi', lp, 'no test launches it', NAMED_WHY],
        ['fj', lp, 'no test launches it', 'the files that reach it were not compiled (1 of the 1 '
         f'files that reach it: x5 through wa ({lp}))']])
    check('table: the split in the header', split.split('\n')[0].split('by reason: ')[1].split(
        '.')[0], 'no listed file reaches it 3, the files that launch its name launch another '
        'function of that name, or do not say which 2, the files that reach it built and emitted '
        'no specialization of it 1, the files that reach it did not build 1, the files that reach '
        'it failed at an older target than their constraint names 1, the files that reach it were '
        'not compiled 2')
    # mojo's status: 124 and 137 are their own reasons and no status line its own (`not
    # compiled`), 134 does not build, nor does a status 0 whose files are not there; `built`
    es = ['-', '0', '124', '134', '137']
    own = table([('g.mojo', 'k')], lambda n, t: 'g.mojo',
                [dict(rank=str(i), path=f'e{e}.mojo', bytes='1', arch='sm_80', launches='k')
                 for i, e in enumerate(es)],
                [dict(path=f'e{e}.mojo', arch='sm_80', exit=e, kernels='-', built='no')
                 for e in es], [], [], 'r1', {'e134.mojo': 'x.mojo:1:1: error: crashed\n'}, '# h',
                {}.get)
    check('table: mojo\'s status', [l.split('\t')[2:3] + l.split('\t')[5:7]
                                     for l in own.split('\n')[2:] if l], [
        ['e-.mojo', 'not compiled', OWN_EXIT['-']],
        ['e0.mojo', 'the file does not build', 'mojo exited 0 but its host file or a per-kernel '
         'file is missing'], ['e124.mojo', 'not compiled', OWN_EXIT['124']],
        ['e134.mojo', 'the file does not build', 'crashed'],
        ['e137.mojo', 'not compiled', OWN_EXIT['137']]])
    check('built', [built(dict(exit=e, built=b)) for e, b in (
        ('0', 'yes'), ('0', 'no'), ('1', 'no'), ('0', 'host'), ('1', 'host'))],
          [True, False, False, True, False])
    runs = 'start\tend\tcompiled\tagain\texit\n' + ''.join(
        f'2026-11-30T0{h}:00:00Z\t2026-11-30T0{h}:30:00Z\t{n}\t0\t0\n' for h, n in ((4, 2), (5, 1)))
    check('compiled_counts: the total and the last run\'s, or none recorded',
          [compiled_counts(rc, runs), compiled_counts(rc, '')],
          ["4 files compiled in all (compile.tsv's paths), 1 of them by the last compile run "
           '(2026-11-30T05:00:00Z to 2026-11-30T05:30:00Z, compile_runs.tsv)',
           "4 files compiled in all (compile.tsv's paths), the last compile run not recorded"])
    check('order: a file that reaches one first', [p for p, *_ in order(
        {'a.mojo': 'x', 'b.mojo': 'xx' * 9}, names, {'b.mojo': ['k@g.mojo<-']})],
        ['b.mojo', 'a.mojo'])
    # the output directories keyed by source: a state of the rank layout (a.mojo at 0, b.mojo at
    # 1, c/d.mojo at 2) that a new order (a and b swapped) migrates, uninterrupted, stopped after
    # its first move, and stopped after its moves before order.tsv is written: each rerun ends in
    # the uninterrupted run's state; a later reorder moves nothing; a rank directory of no rank of
    # order.tsv, or beside its source's key, moves nothing and writes no order.tsv
    old_tsv = 'rank\tpath\n0\ta.mojo\n1\tb.mojo\n2\tc/d.mojo\n'
    new_tsv = 'rank\tpath\n0\tb.mojo\n1\ta.mojo\n2\tc/d.mojo\n'

    def rank_state(st: pathlib.Path) -> None:
        for r, w in (('0', 'a.mojo'), ('1', 'b.mojo'), ('2', 'c/d.mojo')):
            (st / 'out' / r).mkdir(parents=True)
            (st / 'out' / r / 'compile.log').write_text(w)
        (st / 'order.tsv').write_text(old_tsv)

    def layout(st: pathlib.Path) -> dict[str, str]:
        return {str(f.relative_to(st)): f.read_text() for f in sorted(st.rglob('*'))
                if f.is_file()}
    with tempfile.TemporaryDirectory() as d:
        ends = []
        for stop in ('none', 'first', 'write'):
            st = pathlib.Path(d) / stop
            rank_state(st)
            if stop == 'first':
                (st / 'out' / '0').rename(st / 'out' / out_key('a.mojo'))
            elif stop == 'write':
                migrate(st / 'out', {'a.mojo': '0', 'b.mojo': '1', 'c/d.mojo': '2'})
            check(f'publish: stopped at {stop}', publish(st, new_tsv), {'none': 3, 'first': 2,
                                                                         'write': 0}[stop])
            ends.append(layout(st))
        check('publish: the keyed state', ends[0], {
            'order.tsv': new_tsv, 'out/a.mojo/compile.log': 'a.mojo',
            'out/b.mojo/compile.log': 'b.mojo', 'out/c%2Fd.mojo/compile.log': 'c/d.mojo'})
        check('publish: a stopped migration rerun', ends[1:], [ends[0], ends[0]])
        st = pathlib.Path(d) / 'none'
        check('publish: a reorder moves nothing', (publish(st, old_tsv), layout(st)),
              (0, dict(ends[0], **{'order.tsv': old_tsv})))
        check('migrated: keep and table read the keyed layout only',
              (migrated(st, 'keep'), migrated(pathlib.Path(d) / 'x', 'table'),
               migrated(pathlib.Path(d) / 'first', 'keep') is None), (None, None, True))
        for name, w in (('stray', '7'), ('beside', '0')):
            st = pathlib.Path(d) / name
            rank_state(st)
            (st / 'out' / ('7' if name == 'stray' else out_key('a.mojo'))).mkdir()
            before = layout(st)
            check(f'publish: refused, {name}', (publish(st, new_tsv), layout(st),
                                                 migrated(st, 'keep') is not None),
                  (None, before, True))
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        # a state whose `out` links another state's: order and compile refuse it, writing nothing
        st = o / 'copy'
        st.mkdir()
        (st / 'out').symlink_to(o)
        check('linked_out', linked_out(st) is not None and linked_out(o) is None, True)
        check('compile: a linked out', cmd_compile(o, st, 'm.sh', 9, '0'), 1)
        check('order: a linked out', (cmd_order(o, st), (st / 'order.tsv').exists()), (1, False))
    # the compile step's command line passes the test's own directory to `mojo build -I`
    check('compile_cmd', compile_cmd('m.sh', pathlib.Path('/s/out/3'),
                                     pathlib.Path('/e/max/kernels/test/gpu/a/t2.mojo'), 'sm_80',
                                     '48-55'),
          ['taskset', '-c', '48-55', '/usr/bin/time', '-v', 'm.sh', '/s/out/3',
           '/e/max/kernels/test/gpu/a/t2.mojo', 'sm_80', '-I', '/e/max/kernels/test/gpu/a'])
    # the compile step's child: a fake mojoc.sh sleeping in two process groups of its session
    # (`timeout` takes a group of its own), ended through the driver at the budget's end and by a
    # SIGTERM to the driver: no process of either group survives (`os.killpg(g, 0)` and `ps` on
    # each group's id), no row is written and no output directory is left; a fake that builds at
    # sm_100a only, with the real notes of a cluster launch at sm_80 for t.mojo and of tcgen05
    # (Blackwell) otherwise, gives t.mojo's three attempts and u.mojo's two, with their logs
    with tempfile.TemporaryDirectory() as d:
        o = pathlib.Path(d)
        (o / 'src').mkdir()
        (o / 'src' / 't.mojo').write_text('def main():\n    pass\n')
        fake = o / 'sleep.sh'
        fake.write_text(f'#!/bin/sh\nps -o pgid= -p $$ > {o}/groups\ntimeout 120 sleep 120 &\n'
                        f'echo $! >> {o}/groups\nsleep 120\n')
        fake.chmod(0o755)
        cores = ','.join(map(str, sorted(os.sched_getaffinity(0))))
        idle = (lambda: (MIN_AVAIL_GB, 0.0))
        for how, budget, want in (('budget', 3, 0), ('SIGTERM', 60, 143)):
            st = o / how
            st.mkdir()
            (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n')
            if how == 'SIGTERM':
                threading.Timer(3, os.kill, (os.getpid(), signal.SIGTERM)).start()
            got = cmd_compile(o / 'src', st, str(fake), budget, cores, idle)
            groups = [int(g) for g in (o / 'groups').read_text().split()]
            alive = []
            for g in groups:
                try:
                    os.killpg(g, 0)
                    alive.append(g)
                except ProcessLookupError:
                    pass
            ps = subprocess.run(['ps', '-e', '-o', 'pgid='], capture_output=True, text=True)
            listed = [g for g in groups if str(g) in ps.stdout.split()]
            check(f'compile: the child ended at {how}',
                  (got, len(set(groups)), alive, listed, read_tsv(st / 'compile.tsv'),
                   (st / 'out' / out_key('t.mojo')).exists()), (want, 2, [], [], [], False))
        (o / 'src' / 'u.mojo').write_text('def main():\n    pass\n')
        fake = o / 'retry.sh'
        fake.write_text(
            '#!/bin/sh\nstem=$(basename "$2" .mojo)\n'
            'echo "x.mojo:1:1: error: function instantiation failed"\n'
            'note="y.mojo:2:2: note: constraint failed:"\nst=1\ncase "$stem:$3" in\n'
            '  *:sm_100a) : > "$1/$stem.ll"; : > "$1/${stem}_k.nvptx.ll"; st=0;;\n'
            '  t:sm_80) echo "$note this target does not support thread block cluster launch";;\n'
            '  *) echo "$note The tcgen05 instructions are only applicable on nVidia Blackwell '
            '(sm_100a, sm_101a) hardware.";;\nesac\necho "mojoc.sh: mojo exit $st"\n')
        fake.chmod(0o755)
        st = o / 'retry'
        st.mkdir()
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n'
                                      '1\tu.mojo\t1\tsm_80\n')
        got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        check('compile: the retries at the targets the constraints name',
              (got, [(c['path'], c['arch'], c['exit'], c['kernels'])
                     for c in read_tsv(st / 'compile.tsv')],
               [sorted(f.name for f in (st / 'out' / out_key(t)).iterdir())
                for t in ('t.mojo', 'u.mojo')]),
              (0, [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '1', '-'),
                   ('t.mojo', 'sm_100a', '0', 't_k.nvptx.ll'), ('u.mojo', 'sm_80', '1', '-'),
                   ('u.mojo', 'sm_100a', '0', 'u_k.nvptx.ll')],
               [['compile.log', 'compile.sm_80.log', 'compile.sm_90a.log', 't.ll',
                 't_k.nvptx.ll'], ['compile.log', 'compile.sm_80.log', 'u.ll', 'u_k.nvptx.ll']]))
        # a budget that ends while the box is busy ends the step with its count line, no row
        st = o / 'busy'
        st.mkdir()
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n')
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            got = cmd_compile(o / 'src', st, str(fake), 30, cores, lambda: (MIN_AVAIL_GB, 100.0))
        check('compile: the budget ended while waiting',
              (got, read_tsv(st / 'compile.tsv'),
               said.getvalue().splitlines()[-1].split(' in ')[0]),
              (0, [], 'compiled 0 files (0 of them again at a newer target)'))
        # only a built attempt's kernels are listed and kept: both of t.mojo's attempts emit
        # t_k.nvptx.ll, with other bytes, and its retry builds; u.mojo's failed attempt emits
        # u_k.nvptx.ll and its built retry emits none. keep keeps t's built attempt's file,
        # labelled with its target, and nothing of u's; a failed row of an older state that lists
        # a file that is gone is not read (keep does not fail). With FAKE_SLOW set, the fake
        # first sleeps in two process groups, as sleep.sh
        fake = o / 'twice.sh'
        fake.write_text(
            f'#!/bin/sh\nps -o pgid= -p $$ >> {o}/groups2\nif [ -n "$FAKE_SLOW" ]; then\n'
            f'  timeout 120 sleep 120 &\n  echo $! >> {o}/groups2\n  sleep 120\nfi\n'
            'out=$1\nstem=$(basename "$2" .mojo)\nemit() {\n'
            '  printf \'define ptx_kernel void @vector_addition_%s() {\\n}\\n\' "$1" '
            '> "$out/${stem}_k.nvptx.ll"\n}\n'
            'note="y.mojo:2:2: note: constraint failed: requires sm_90"\nst=0\n'
            'case "$stem:$3" in\n  t:sm_80) emit 80; echo "$note"; st=1;;\n'
            '  t:sm_90a) emit 90; : > "$out/$stem.ll";;\n  u:sm_80) emit 80; echo "$note"; st=1;;\n'
            '  *) : > "$out/$stem.ll";;\nesac\necho "mojoc.sh: mojo exit $st"\n')
        fake.chmod(0o755)
        two = 'rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n1\tu.mojo\t1\tsm_80\n'

        def snap(st: pathlib.Path) -> tuple:
            return ([(c['path'], c['arch'], c['exit'], c['kernels'])
                     for c in read_tsv(st / 'compile.tsv')],
                    sorted((str(f.relative_to(st / 'out')),
                            f.read_bytes() if f.suffix == '.ll' else b'')
                           for f in (st / 'out').rglob('*') if f.is_file()))
        whole = o / 'whole'
        whole.mkdir()
        (whole / 'order.tsv').write_text(two)
        with contextlib.redirect_stdout(io.StringIO()):
            got = (cmd_compile(o / 'src', whole, str(fake), 60, cores, idle),
                   cmd_keep(o / 'src', whole, whole / 'kept'))
        kept = [(k['file'], k['source'], k['function'], k['kernel'], k['arch'])
                for k in read_tsv(whole / 'kept.tsv')]
        check('compile and keep: only a built attempt\'s kernels',
              (got, snap(whole)[0], kept, (whole / 'kept' / 't_k.nvptx.ll').read_text()),
              ((0, 0), [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll'),
                        ('u.mojo', 'sm_80', '1', '-'), ('u.mojo', 'sm_90a', '0', '-')],
               [('t_k.nvptx.ll', 't.mojo', 'vector_addition', 'vector_addition_90', 'sm_90a')],
               'define ptx_kernel void @vector_addition_90() {\n}\n'))
        st = o / 'older'
        (st / 'out').mkdir(parents=True)
        (st / 'order.tsv').write_text(two)
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
            ['t.mojo', 'sm_80', '1', '1', '-', '900', '0', 'u_k.nvptx.ll', '-', 'host']) + '\n')
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_keep(o / 'src', st, st / 'kept')
        check('keep: a failed row of an older state', (got, read_tsv(st / 'kept.tsv')), (0, []))
        # a SIGTERM at each boundary: right after the child's start, before `Popen` returns
        # (the fake sleeping), and between t.mojo's two attempts (after the first's `retry_arch`):
        # the step ends with 143 within 30 s (the fake sleeps 120 s and the budget is 60 s: a
        # step that acts on the signal only at the budget's end takes 60 s), no process of the
        # child's session or of a group the fake recorded survives (`os.killpg(g, 0)` and ps on
        # each id), no row is written and no output directory is left; a rerun ends in the
        # uninterrupted run's state
        real_popen, real_retry, sids = subprocess.Popen, retry_arch, []

        class Signalled(real_popen):
            def __init__(self, *a, **kw):
                super().__init__(*a, **kw)
                sids.append(self.pid)
                os.kill(os.getpid(), signal.SIGTERM)

        def signalled(log: str, arch: str) -> str | None:
            os.kill(os.getpid(), signal.SIGTERM)
            return real_retry(log, arch)
        for how in ('start', 'between attempts'):
            st = o / how.replace(' ', '_')
            st.mkdir()
            (st / 'order.tsv').write_text(two)
            (o / 'groups2').write_text('')
            sids.clear()
            if how == 'start':
                os.environ['FAKE_SLOW'] = '1'
                subprocess.Popen = Signalled
            else:
                globals()['retry_arch'] = signalled
            t0 = time.time()
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
            finally:
                subprocess.Popen, globals()['retry_arch'] = real_popen, real_retry
                os.environ.pop('FAKE_SLOW', None)
            soon = time.time() - t0 < 30
            groups = sorted({int(g) for g in (o / 'groups2').read_text().split()} | set(sids))
            alive = []
            for g in groups:
                try:
                    os.killpg(g, 0)
                    alive.append(g)
                    os.killpg(g, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            ps = subprocess.run(['ps', '-e', '-o', 'pgid=,sid='], capture_output=True, text=True)
            listed = [g for g in groups if str(g) in ps.stdout.split()]
            first = (got, soon, alive, listed, read_tsv(st / 'compile.tsv'),
                     sorted(f.name for f in (st / 'out').iterdir()) if (st / 'out').exists()
                     else [], read_tsv(st / 'compile_runs.tsv')[-1]['exit'])
            with contextlib.redirect_stdout(io.StringIO()):
                again = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
            check(f'compile: a SIGTERM at the {how}, then a rerun',
                  (first, again, snap(st)), ((143, True, [], [], [], [], '143'), 0, snap(whole)))
        # resume: t.mojo's row failed at sm_80 and its log names SM90 (not final: its row is
        # removed and it is compiled again, first); u.mojo's failed with no newer target (final)
        st = o / 'resume'
        for t in ('t.mojo', 'u.mojo'):
            (st / 'out' / out_key(t)).mkdir(parents=True)
        (st / 'out' / out_key('t.mojo') / 'compile.log').write_text(note + 'requires SM90+\n')
        (st / 'out' / out_key('u.mojo') / 'compile.log').write_text(note + 'requires MI355X\n')
        (st / 'order.tsv').write_text(two)
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
            '\t'.join([t, 'sm_80', '1', '1', '-', '900', '0', '-', '-', 'no']) + '\n'
            for t in ('t.mojo', 'u.mojo')))
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        check('compile: resume at the last final attempt',
              (got, snap(st)[0], read_tsv(st / 'compile_runs.tsv')[-1]['compiled']),
              (0, [('u.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_80', '1', '-'),
                   ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll')], '1'))
        # the file compiled again goes first: u.mojo, ranked before t.mojo, has no rows, and
        # t.mojo's row is not final, so t.mojo is compiled before u.mojo
        st = o / 'resume_first'
        (st / 'out' / out_key('t.mojo')).mkdir(parents=True)
        (st / 'out' / out_key('t.mojo') / 'compile.log').write_text(note + 'requires SM90+\n')
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tu.mojo\t1\tsm_80\n'
                                      '1\tt.mojo\t1\tsm_80\n')
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
            ['t.mojo', 'sm_80', '1', '1', '-', '900', '0', '-', '-', 'host']) + '\n')
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        check('compile: the file compiled again goes first', (got, snap(st)[0]),
              (0, [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll'),
                   ('u.mojo', 'sm_80', '1', '-'), ('u.mojo', 'sm_90a', '0', '-')]))
        # mojo's status (`status_of`): a fake that writes the host file and a kernel and exits 1
        # (p), one that crashes (c, 134), times out (h, 124), is killed (m, 137), leaves no
        # status line after writing both files (n), and one that builds (z): only z is built
        # and kept; with z's kernel file gone, keep reads its row as not built
        fake = o / 'status.sh'
        fake.write_text(
            '#!/bin/sh\nout=$1\nstem=$(basename "$2" .mojo)\nemit() {\n'
            '  printf \'define ptx_kernel void @vector_addition_%s() {\\n}\\n\' "$stem" '
            '> "$out/${stem}_k.nvptx.ll"\n  : > "$out/$stem.ll"\n}\ncase "$stem" in\n'
            '  p) emit; echo "mojoc.sh: mojo exit 1";;\n'
            '  c) echo "x.mojo:1:1: error: crashed"; echo "mojoc.sh: mojo exit 134";;\n'
            '  h) echo "mojoc.sh: mojo exit 124";;\n  m) echo "mojoc.sh: mojo exit 137";;\n'
            '  n) emit;;\n  z) emit; echo "mojoc.sh: mojo exit 0";;\nesac\necho 1\n')
        fake.chmod(0o755)
        st = o / 'status'
        st.mkdir()
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n' + ''.join(
            f'{i}\t{t}.mojo\t1\tsm_80\n' for i, t in enumerate('pchmnz')))
        for t in 'pchmnz':
            (o / 'src' / f'{t}.mojo').write_text('def main():\n    pass\n')
        with contextlib.redirect_stdout(io.StringIO()):
            got = (cmd_compile(o / 'src', st, str(fake), 60, cores, idle),
                   cmd_keep(o / 'src', st, st / 'kept'))
        kept = [k['file'] for k in read_tsv(st / 'kept.tsv')]
        (st / 'out' / out_key('z.mojo') / 'z_k.nvptx.ll').unlink()
        with contextlib.redirect_stdout(io.StringIO()):
            cmd_keep(o / 'src', st, st / 'kept2')
        check('compile and keep: mojo\'s status',
              (got, [(c['path'], c['exit'], c['built'], c['kernels'])
                     for c in read_tsv(st / 'compile.tsv')], kept, read_tsv(st / 'kept.tsv'),
               emitted(st / 'out' / out_key('z.mojo'), 'z', ['z_k.nvptx.ll'])),
              ((0, 0), [('p.mojo', '1', 'no', '-'), ('c.mojo', '134', 'no', '-'),
                        ('h.mojo', '124', 'no', '-'), ('m.mojo', '137', 'no', '-'),
                        ('n.mojo', '-', 'no', '-'), ('z.mojo', '0', 'yes', 'z_k.nvptx.ll')],
               ['z_k.nvptx.ll'], [], False))
        # keep's cut names against the module's file (`--lib`): the real kernel of
        # init_vector_gpu, kept when the library's _utils.mojo defines that function, not when
        # it also defines init_vector_launch, nor when the module has no file
        st = o / 'cutkeep'
        d = st / 'out' / out_key('v.mojo')
        d.mkdir(parents=True)
        kn = 'internal_utils__utils_init_vec6A6A6A6A_70eb9d040aeb37d2'
        (d / 'v.ll').write_text('')
        (d / f'v_{kn}.nvptx.ll').write_text(f'define ptx_kernel void @{kn}() {{\n}}\n')
        (o / 'src' / 'v.mojo').write_text('def main():\n    pass\n')
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tv.mojo\t1\tsm_80\n')
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
            ['v.mojo', 'sm_80', '0', '1', '-', '900', '0', f'v_{kn}.nvptx.ll', '-', 'yes']) + '\n')
        mod = o / 'cutlib' / LIB / 'internal_utils' / '_utils.mojo'
        mod.parent.mkdir(parents=True)
        got = []
        for text in ('', 'def init_vector_launch():\n    pass\n', None):
            if text is None:
                mod.unlink()
            else:
                mod.write_text('def init_vector_gpu():\n    pass\n' + text)
            with contextlib.redirect_stdout(io.StringIO()):
                got.append((main(['', 'keep', str(o / 'src'), str(st), str(st / 'kept'), '--lib',
                                  str(o / 'cutlib')]),
                            [k['function'] for k in read_tsv(st / 'kept.tsv')]))
        check('keep: a cut name against the module\'s file', got,
              [(0, ['init_vector_gpu']), (0, []), (0, [])])
        # the earlier columns: compile and keep refuse them; `statuses` gives each row whose
        # attempt's log has the status line that status (a's 0 with its files, b's two attempts'
        # 1 and 134, e's 0 with its kernel file gone, not built) and the others `host` (c's log
        # has no status line, d has no log); a second run writes nothing
        st = o / 'columns'
        rows9 = [('a', 'sm_80', '0', 'a_k.nvptx.ll'), ('b', 'sm_80', '1', '-'),
                 ('b', 'sm_90a', '1', '-'), ('c', 'sm_80', '0', '-'), ('d', 'sm_80', '1', '-'),
                 ('e', 'sm_80', '0', 'e_k.nvptx.ll')]
        logs = {'a/compile.log': 0, 'b/compile.sm_80.log': 1, 'b/compile.log': 134,
                'c/compile.log': None, 'e/compile.log': 0}
        for f, e in logs.items():
            t, name = f.split('/')
            (st / 'out' / out_key(t + '.mojo')).mkdir(parents=True, exist_ok=True)
            (st / 'out' / out_key(t + '.mojo') / name).write_text(
                'x\n' + ('' if e is None else f'mojoc.sh: mojo exit {e} (124: ...)\n1\n'))
        for f in ('a/a.ll', 'a/a_k.nvptx.ll', 'e/e.ll'):
            (st / 'out' / out_key(f.split('/')[0] + '.mojo') / f.split('/')[1]).write_text('')
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n' + ''.join(
            f'{i}\t{t}.mojo\t1\tsm_80\n' for i, t in enumerate('abcde')))
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS[:-1]) + '\n' + ''.join(
            f'{t}.mojo\t{a}\t{e}\t1\t-\t900\t0\t{k}\t-\n' for t, a, e, k in rows9))
        with contextlib.redirect_stdout(io.StringIO()):
            refused = (cmd_compile(o / 'src', st, str(fake), 60, cores, idle),
                       cmd_keep(o / 'src', st, st / 'kept'), (st / 'kept').exists())
            got = cmd_statuses(st)
            text = (st / 'compile.tsv').read_text()
            again = (cmd_statuses(st), (st / 'compile.tsv').read_text() == text)
        check('statuses: the earlier columns',
              (refused, got, [(c['path'], c['arch'], c['exit'], c['built'])
                              for c in read_tsv(st / 'compile.tsv')], again,
               migrated(st, 'keep')),
              ((1, 1, False), 0, [('a.mojo', 'sm_80', '0', 'yes'), ('b.mojo', 'sm_80', '1', 'no'),
                                  ('b.mojo', 'sm_90a', '134', 'no'),
                                  ('c.mojo', 'sm_80', '0', 'host'),
                                  ('d.mojo', 'sm_80', '1', 'host'),
                                  ('e.mojo', 'sm_80', '0', 'no')], (0, True), None))
        # a SIGTERM as the final attempt's compile ends (a fake that sleeps, builds, then signals
        # the step and exits: the step sees the signal only after `communicate` returns) commits
        # no row, leaves no directory and exits 143; a fake that leaves a process behind, holding
        # no pipe, leaves none after a normal return (its pid is gone)
        fake = o / 'term.sh'
        fake.write_text('#!/bin/sh\nsleep 1\n: > "$1/$(basename "$2" .mojo).ll"\n'
                        'echo "mojoc.sh: mojo exit 0"\nkill -TERM "$FAKE_TERM"\n')
        fake.chmod(0o755)
        st = o / 'term'
        st.mkdir()
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n')
        os.environ['FAKE_TERM'] = str(os.getpid())
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            os.environ.pop('FAKE_TERM', None)
        check('compile: a SIGTERM as the last attempt ends',
              (got, read_tsv(st / 'compile.tsv'), sorted(f.name for f in (st / 'out').iterdir()),
               read_tsv(st / 'compile_runs.tsv')[-1]['exit']), (143, [], [], '143'))
        fake = o / 'left.sh'
        fake.write_text(f'#!/bin/sh\nsleep 60 </dev/null >/dev/null 2>&1 &\necho $! > {o}/leftpid\n'
                        ': > "$1/$(basename "$2" .mojo).ll"\necho "mojoc.sh: mojo exit 0"\n')
        fake.chmod(0o755)
        st = o / 'left'
        st.mkdir()
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tt.mojo\t1\tsm_80\n')
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        pid = int((o / 'leftpid').read_text())
        alive = pathlib.Path('/proc', str(pid)).exists()
        if alive:
            os.kill(pid, signal.SIGKILL)
        check('compile: no process left after a normal return',
              (got, alive, [c['built'] for c in read_tsv(st / 'compile.tsv')]), (0, False, ['yes']))
        # resume replaces rows only when they are committed: t.mojo's row is pending at sm_90a by
        # its log's real `Cannot select` line, u.mojo's by its constraint note, w.mojo has none.
        # A zero budget, then a SIGTERM during t's compile, leave compile.tsv and both logs as
        # they were; the next run compiles t and u first, each at its pending target after its
        # old row, the old log kept as compile.sm_80.log, then w
        fake = o / 'twice.sh'
        (o / 'src' / 'w.mojo').write_text('def main():\n    pass\n')
        st = o / 'pending'
        for t, text in (('t.mojo', sel + 'fence.proxy.tensormap_generic.acquire.gpu\n'
                         'mojoc.sh: mojo exit 134\n'),
                        ('u.mojo', note + 'requires SM90+\nmojoc.sh: mojo exit 1\n')):
            (st / 'out' / out_key(t)).mkdir(parents=True)
            (st / 'out' / out_key(t) / 'compile.log').write_text(text)
        (st / 'order.tsv').write_text('rank\tpath\tbytes\tarch\n0\tw.mojo\t1\tsm_80\n'
                                      '1\tt.mojo\t1\tsm_80\n2\tu.mojo\t1\tsm_80\n')
        (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
            f'{t}\tsm_80\t{e}\t1\t-\t900\t0\t-\t-\tno\n' for t, e in (('t.mojo', '134'),
                                                                     ('u.mojo', '1'))))

        def kept_state(st: pathlib.Path) -> dict[str, bytes]:
            return {str(f.relative_to(st)): f.read_bytes() for f in sorted(st.rglob('*'))
                    if f.is_file() and f.name != 'compile_runs.tsv'}
        before = kept_state(st)
        with contextlib.redirect_stdout(io.StringIO()):
            zero = cmd_compile(o / 'src', st, str(fake), 0, cores, idle)
        after_zero = kept_state(st)
        os.environ['FAKE_SLOW'] = '1'
        subprocess.Popen = Signalled
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                term = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            subprocess.Popen = real_popen
            os.environ.pop('FAKE_SLOW', None)
        after_term = kept_state(st)
        with contextlib.redirect_stdout(io.StringIO()):
            full = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        check('compile: rows replaced only when committed',
              (zero, after_zero == before, term, after_term == before, full,
               [(c['path'], c['arch'], c['exit'], c['built'])
                for c in read_tsv(st / 'compile.tsv')],
               [(st / 'out' / out_key(t) / 'compile.sm_80.log').read_bytes() ==
                before[f'out/{out_key(t)}/compile.log'] for t in ('t.mojo', 'u.mojo')]),
              (0, True, 143, True, 0, [('t.mojo', 'sm_80', '134', 'no'),
                                       ('t.mojo', 'sm_90a', '0', 'yes'),
                                       ('u.mojo', 'sm_80', '1', 'no'),
                                       ('u.mojo', 'sm_90a', '0', 'yes'),
                                       ('w.mojo', 'sm_80', '0', 'yes')], [True, True]))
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
    if a[:1] == ['order'] and len(a) in (3, 5) and (len(a) == 3 or a[3] == '--lib'):
        return cmd_order(pathlib.Path(a[1]), pathlib.Path(a[2]),
                         pathlib.Path(a[4]) if len(a) == 5 else None)
    if a[:1] == ['compile'] and len(a) >= 3:
        opts = dict(zip(a[3::2], a[4::2]))
        if '--mojoc' not in opts or '--budget' not in opts:
            print(__doc__)
            return 2
        return cmd_compile(pathlib.Path(a[1]), pathlib.Path(a[2]), opts['--mojoc'],
                           float(opts['--budget']), opts.get('--cores', '48-55'))
    if a[:1] == ['statuses'] and len(a) == 2:
        return cmd_statuses(pathlib.Path(a[1]))
    if a[:1] == ['keep'] and len(a) in (4, 6) and (len(a) == 4 or a[4] == '--lib'):
        return cmd_keep(pathlib.Path(a[1]), pathlib.Path(a[2]), pathlib.Path(a[3]),
                        pathlib.Path(a[5]) if len(a) == 6 else None)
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
