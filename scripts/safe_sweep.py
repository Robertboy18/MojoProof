#!/usr/bin/env python3
"""The sweep of Modular's GPU tests for the spec-free theorem `MojoProof.Sem.Kernel.Safe`
(docs/proofs/safe.md): compile, keep, classify.

The sweep works in a state directory outside the repository (`<state>`), one file at a time, so
that every step can stop and resume. One step at a time works on a state: each step below that
takes a <state> holds its writer lock, an exclusive `flock` on <state>/writer.lock, from
before it reads, writes or removes anything of the state to its end (`one_writer`), and a step
started while another holds it prints so and exits 1, having done nothing; so the temporary
names a step writes through (`compile.tsv.new`, `order.tsv.new`, `kept.tsv.new`,
`ambiguous.tsv.new`, `attempts.tsv.new`) are one writer's:

  safe_sweep.py order <src-root> <state> [--lib <tree>]
      lists the `.mojo` files under <src-root>/max/kernels/test/gpu and <src-root>/max/examples (an
      export of modular/modular at one commit) in compile order (`order`): first the files that
      launch a function of roadmap/kernels/universe.tsv by name in an `enqueue_function[...]`
      (`file_launches`, each launched name read where it is bound as the call graph reads it, a
      struct's or trait's member only through its type; not a function the file defines itself) or
      reach one in the call graph (`reached`), then the others; within each group, the smaller files
      first. The call graph (`Graph`) is static, over the test files and the modules their imports
      reach, the library's package roots `max/kernels/src` and `max/kernels/src/graph_compiler` (its
      packages, `builtin_kernels` among them, installed by their names) read from <tree> when given
      (a checkout of modular/modular, read only; its commit need not be the export's, so order.tsv's
      second line names both trees), else from <src-root>. A test reaches a universe function when a
      chain of calls from one of its functions ends at a launch of it (a launch's name may be on a
      later line than its `enqueue_function[`: `launch_sites`, the one launch scanner; a function
      nested in another is a node of its own, `<function>/<name>`, its calls and launches on the
      chain only through a call, a launch or a mention (as a value passed) of it); a call the graph
      cannot resolve (a method of a value or a trait, a name bound on the call's line (a parameter,
      a local `var`, `comptime` or `alias`, a `for`, `comptime for` or `with ... as` target, a
      nested function other than the one a bare name's nearest binding is, of the calling function
      or of the nested function the line is in, even when it shadows an imported function:
      `bound_names`), an overload of which no one alone binds the call's arguments by their count
      and keywords (`Graph.choose`), a name from a package outside the trees, the standard library's
      among them) is counted and never followed,
      so a file can launch a function the graph does not see it reach, and a reach is a chain in the
      source, not a specialization the compile emits (the compiled IR stays the evidence: `keep`
      reads it). Writes <state>/order.tsv (`rank, path, bytes, arch, launches, reaches`: the target
      each file is compiled for (`arch_of`), the universe functions it launches by name, and those
      it reaches, `name@path<wrapper`, the wrapper the first function of another file on the chain,
      `path:name`, or `-`), through a temporary file renamed onto it, after moving the output
      directories of the earlier layout, `out/<rank>`, to their sources' keys with the ranks of the
      order.tsv it replaces (`migrate`, `publish`: a directory is named by its source, `out_key`, so
      no reorder moves one, and a migration stopped at any point is finished by the next `order`;
      refused when `out` is a link, `linked_out`), and prints the graph's size (functions, calls,
      resolved and unresolved by kind, launches) and the files that reach a universe function.
  safe_sweep.py compile <src-root> <state> --mojoc <mojoc.sh> --budget <seconds> [--cores <list>]
      compiles the files of order.tsv whose rows in <state>/compile.tsv do not end in a final
      attempt (`final`: built, or failed with no newer target to try; a file whose rows end in a
      failure whose log names a newer target is compiled first, its rows replaced when its new
      ones are committed), in order, one at a time, until the budget is spent: before each, it
      reads `free -g` and
      `mpstat 5 1`, and waits (polling every 60 s, within the budget) while the available memory
      is under 400 GB or the box is more than 75% busy (a budget that ends there ends the step,
      its last line the count of files compiled, as at any other end of the budget). A file's
      outputs are versioned: an attempt writes into `out/<key>/<generation>` (`out_key`; the
      generation one more than the largest under `out/<key>`, `generation`, so a directory no
      committed row names). Each compile runs `<mojoc.sh> <that directory> <file> <arch> -I <the
      file's directory>` (`compile_cmd`; the Mojo binary from the environment's MOJO) under
      `taskset -c <cores>` and `/usr/bin/time -v`, in a session of its own; a compile that fails
      at its target and whose log's first constraint note names a newer NVIDIA target, or, with
      no such note, whose first `Cannot select: intrinsic` line names an intrinsic whose PTX
      instruction needs one (`retry_arch`, `INTRINSIC_TARGET`), runs again at that target,
      `sm_90a` or `sm_100a`, and so on while an attempt's log names a
      newer target than its own (at most three attempts), each earlier log kept as
      `compile.<arch>.log` and its other outputs removed (`compile_one`), so the directory holds
      the last attempt's outputs only. An attempt built when mojo's status, mojoc.sh's last
      `mojoc.sh: mojo exit <status>` line, is 0 and the host `.ll` and every listed per-kernel
      file are there, none empty (`status_of`, `emitted`). A file's rows, a row per attempt:
      `path, arch, exit, seconds, peak_rss_kb, avail_gb, busy_pct, kernels, when, built, dir`,
      `exit` being mojo's status (`-`: no status line), `kernels` the per-kernel `.nvptx.ll` files
      a built attempt emitted (`-` for a failed one: `table` reads a path's last row, `keep` the
      built rows' kernels), `built` `yes` or `no` (`host` for a row of the earlier columns,
      `statuses`) and `dir` the generation every row of the file names (the older rows' logs,
      when the file is compiled again, copied there under their targets' names: `row_log`). The
      commit of a file's rows, after its last attempt, is the one `os.replace` of compile.tsv
      (`write_rows`) by a copy without its old rows and with its new ones (`commit`); the
      directories and entries no row names are removed only after it (`collect`, `garbage`), and
      at the run's start, before any log is read. Every reader (`final`, the retry rule, `keep`,
      `table`) reads a row's own directory (`out_dir`). So after any stop, every committed row
      names an existing directory whose log is that row's: a stop before the replace leaves the
      old rows and their directory, one after it the new rows and theirs, and the next run
      removes the other. Its SIGTERM handler only records the signal, which the step looks for
      before each file, each second of a wait or a compile, before a retry and before a commit
      (`Stop`). Its two boundaries: a SIGTERM recorded before a file's commit commits no row of
      the file (its directory is removed); one during or after the last commit (and its report)
      keeps the committed rows, and the step reports it. The cutoff is the step's last look, after
      its run's record line (`record_run`): a SIGTERM up to it, one inside that line's write
      included, makes the record's last line say stopped (exit 143; a second line of the run when
      the first said 0), or, to a run recorded as stopped or ended by an error, is reported by a
      line of output; one after it finds the disposition and the signal mask the step found
      (the command line's default ends the process by the signal; a SIGTERM the caller blocks
      is none of the step's and stays pending). After a SIGTERM the step exits 143. At
      the budget's end and on a SIGTERM it ends the running compile with every process of its
      session, by the exact id of each process group there (`end_session`, which also runs after
      every compile), and commits nothing of the file. Each run appends `start, end, compiled,
      again, exit` to compile_runs.tsv, `exit` 143 for a run a SIGTERM stopped and 1 for one an
      error ended. It compiles nothing when <state>/out is a link (`linked_out`), and refuses a
      compile.tsv of the earlier columns (`unstatused`).
  safe_sweep.py statuses <state>
      rewrites a compile.tsv of the earliest columns (its exit 0 when mojo emitted the host
      file) with a `built` column, once (`statuses`): each row whose attempt's log has mojoc.sh's
      status line gets that status and `built` by the compile step's rule; the others keep their
      exit and get `built` `host` (derived from the host file).
  safe_sweep.py versions <state>
      moves each file's outputs of the unversioned layout, `out/<key>`, to its first generation,
      `out/<key>/0`, through `out/<key>.v/0` (`versions`: a run stopped at any point is finished
      by the next), and rewrites compile.tsv with the `dir` column `0` (`write_rows`), once; it
      prints the rows, files, output directories, built rows, final files and pending ones before
      and after, checks that every file is classified as before (`classes`: final, built,
      retry target and emitted kernels), leaves out of the rewrite every row of a file whose
      rows need a file that `out/<key>/0` lacks (`required`, `lacking`, missing or empty: a row's
      log, `row_log`, or a built row's host file or a per-kernel file it lists; printed with
      those files: the compile step, which reads a file's rows against the same list, compiles
      it again, as a file with no rows) and then removes the entries no row names (`collect`).
  safe_sweep.py keep <src-root> <state> <dest> [--lib <tree>]
      copies to <dest> every emitted per-kernel file whose one `ptx_kernel` is a specialization of a
      universe function (`universe_fn`: the kernel's name is the function's name, or starts with it
      followed by `_`, the longest such name; or a name the compiler cut short, ending in its hash,
      its module's name and the start of the name of the one function of all those the module's file
      defines that begins so, or the longest name of those functions followed by `_` (the compiler
      cut the name in the function's parameters); or a name a function gives its kernels, `@__name`,
      matched by its template with the most literal characters, `name_templates`; the file read from
      <tree>'s `max/kernels/src` when given, else from <src-root>: `module_defs`) that no function
      of the compiled file explains as well (`keep_credit`: its own functions, `local_defs`, weighed
      against the library's by the characters each rule reads, `explains`; a file at the library
      function's path is that module), of a built attempt's row (`built`, its host file and listed
      per-kernel files there), one file per digest (the first in compile order), and writes
      <state>/kept.tsv (`file, source, function, kernel, sha256, arch, path`, `KEPT_COLS`: `path`
      the source path of the universe function keep matched, `credited`: the one a template or a cut
      name matched, the one function of the longest name when the compiled file reaches it or
      imports it, or of two or more the one the compiled file imports by that name (or imports the
      module of, whole) unless order.tsv's `reaches` says the file reaches that name at other paths
      only, else the one `reaches` says the file reaches, `kept_path`; the only place it is
      decided), and <state>/ambiguous.tsv (`file, source, function, path, kernel, why`): for an
      emitted kernel credited to no function, a row per universe function it may be, with the reason
      (`why`): two or more functions match its cut name, or their templates its name, alike
      (`ALIKE`, `ambiguous`), a function of the compiled file explains it as well under another name
      (`LOCAL`), the file neither reaches nor imports the one function its name alone names
      (`UNREACHED`), or the imports and the reaches name apart (`CONFLICT`) or do not decide among
      (`UNDECIDED`) the paths of its name's functions, the kernel kept nowhere; and a row with
      function and path `-` (`NO_MATCH`) for each emitted kernel no rule credits to a function nor
      names two or more functions for, and that no function of the compiled file explains: a kernel
      credited to no function; it and `table` read each row's own directory (`out_dir`) and refuse a
      state of an earlier layout or columns (`migrated`). The two are one generation: both are
      written to temporary names (`kept.tsv.new`, `ambiguous.tsv.new`), each with the second line
      `# generation <id>`, the id the digest of both files' rows, then renamed onto their names,
      kept.tsv first; `table` reads them only when both name one id (`pair_refused`), so a keep
      stopped between the two renames leaves a pair `table` refuses, and one stopped before them
      leaves the earlier pair; a pair with no generation (written before generations) is refused
      too, until the keep step runs again. Only `table` reads both; the attempt step and `corpus`
      read kept.tsv alone (its rename is atomic), skipping the `#` line.
  safe_sweep.py corpus <src-root> <state> <modular-commit> <nightly>
      adds to the sweep's corpus tests/sweep/<modular-commit>/ (`scripts/corpus.py add --root
      tests/sweep`, its own MANIFEST.tsv) the smallest kept file of each (library path, universe
      function, test file) triple (`corpus_pick`), source `modular/modular@<modular-commit>:<path>`,
      Mojo version <nightly>, lib the file of the universe function keep matched (kept.tsv's `path`;
      `-` if <src-root> has no such file); files already in the manifest are skipped. It adds
      nothing when a kept row records no path (`pathless`: a kept.tsv of a keep step before the
      column; the keep step runs again), nor unless every kept file's bytes are at the digest its
      kept.tsv row records (`stale`, the table's check too): a keep step stopped after its copies
      and before its renames leaves new bytes under the earlier kept.tsv, and `corpus` names each
      such file and refuses.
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
      the attempt step: hashes every kept file (exit 1, nothing started, when one's bytes have
      another digest than kept.tsv records: `stale`), then attempts the kept rows whose digest
      and kernel have no row of attempts.tsv at the revision (`unattempted`; the others are reused,
      their files read by no worker) in min(k, rows) (k 1 to 8) fresh `lake env lean --run
      scripts/SafeSweep.lean <run> <files> <revision> <i>/<k>` processes, each in a session of
      its own, all started before any loads the checker and none forked from a loaded one, `<run>`
      a new directory of the run's own, <state>/attempt_runs/<time>.<pid>.<n>, made after the lock
      is taken, with the run's kept.tsv (those rows alone) and a copy of attempts.tsv (`run_dir`),
      each worker attempting the run's kept rows at the indices `i` modulo k into
      <run>/attempts.<i>.tsv, its log <run>/attempt.<i>.log, then those shards alone merged into
      <state>/attempts.tsv (`cmd_attempt`; a worker of an earlier, killed run writes into its own
      run's directory, which no later run reads), and a row `revision, tree, attempts, workers,
      seconds` appended to <state>/runs.tsv; with no row to attempt it starts no worker; on a
      SIGTERM it ends every worker's session and merges the rows they completed (each shard's
      complete lines), exit 143, so the next run attempts only the rest; on an exception, or a
      worker's failure, it publishes nothing; it ends every worker's session before the lock is
      released; every run's directory is kept; prints each worker's exit, time and peak RSS, and
      the count with the revision and the tree. One such job
      runs under tools/mbuild.sh at a 24G cap with 6 workers (each holds the checker's modules,
      3.3 to 3.4 GB at peak).
  safe_sweep.py table <src-root> <state> <modular-commit> <nightly> <round> [--files <dir>]
      writes roadmap/kernels/sweep.tsv (`table`) from order.tsv, compile.tsv, kept.tsv,
      ambiguous.tsv (refused, nothing written, when the two are not one keep step's pair:
      `pair_refused`) and attempts.tsv, each kept
      file by its attempt at its digest, its kernel and the current
      revision, after
      hashing each kept file under <dir> (default <state>/kept): when one's bytes have another
      digest than kept.tsv records, it names the files, writes nothing and exits 1; each
      universe function keyed by (source path, name): a kept file is at its kept.tsv row's
      `path` (refused, nothing written, when a row has none: `pathless`), a test file's launch of a
      name of the function `fn_path` resolves from the file's imports under <src-root>; its
      header names the tree the table is written at (`tree`), the files compiled in all and by
      the last compile run (`compiled_counts`), and says what its rows count (`counts`): the
      rows, the kept files' rows attempted at the current checker revision and the trees the
      attempt step made those attempts at (runs.tsv, `ran_at`), by outcome, the rest, and the
      rows its `theorem` column annotates, the theorems supplied for each digest
      (`supplied`), read from roadmap/llvm-ir/.
  safe_sweep.py --self-test
      exits 1 unless `universe_fn`, `ambiguous`, `module_defs`, `name_templates` (a name a function
      gives its kernels; a placeholder's string literals read whole, a placeholder giving no
      text), `arch_of`, `retry_arch`, `amd_only`, `launch_sites`, `file_defs`,
      `bound_names`, `def_scopes`, `order` (its launches by name, `file_launches`), `universe_rows`,
      `fn_path`, `table` (with ambiguous.tsv's rows), `counts`, `ran_at`, `supplied`,
      `merge_attempts`, `revision`, the call graph (`reached`, an alias in its owning scope, a
      launch's nearest binding and an alias's target read in the alias's scope among them, a
      struct's or trait's member read only through its type, an alias whose target is one of its
      own parameters not followed, a launch of a function nested in the scope that binds its
      name followed, a nested function's launches reached only through a call, a launch or a
      mention of it, the same reading as `order`'s, `parse_reached`), `publish`,
      `migrate`, `migrated`, `linked_out`, `compile_cmd`, `compiled_counts`, `cmd_compile` (a
      migrated built row whose host file is missing compiled again), `statuses`, `versions` (a
      file whose log, or a built row's host file or listed per-kernel file, is missing or empty
      left out), the writer lock (a second step refused while a compile holds the state),
      `cmd_attempt` (a fake worker: the shard a killed run's worker writes after a later run took
      the lock is not merged; a SIGTERM and an exception end the workers' sessions; a SIGTERM
      after the last wait exits 143 with the completed rows merged, a row cut by the kill not;
      a stale kept file refused before any worker starts; the run's kept.tsv holds only the rows
      with no attempt at their digest, kernel and revision; a rerun with every row reused starts
      no worker), `unattempted`, `cmd_table`'s refusal of a state with
      no ambiguous.tsv, of a pair of two generations or none and of a kept row with no path, and
      `cmd_keep` (its ambiguous.tsv, a kernel credited by its function's `@__name`, the path of
      the function it matched under each rule, its pair's generation, a stop between its writes
      and between its renames; `cmd_corpus`'s refusal of the kept bytes a keep stopped before its
      renames left under the earlier kept.tsv; a fake mojoc.sh: its child ended at the budget's
      end and on a SIGTERM,
      at its start, within 30 s, between two attempts and as the last one ends, its leftover process
      ended, retries, a resume, the file compiled again first, rows replaced only at a commit, a
      kill at each point of a commit, a SIGTERM inside the last one and inside the run record's
      write, mojo's status, the kernels of a built attempt only) give the expected results on the
      cases that `self_test` lists, and unless it runs at least `FLOOR` checks (a check removed or
      skipped fails it); it prints `self-test: N checks run, M failed`. `self_test` and `FLOOR` are
      in scripts/safe_sweep_test.py, which this flag imports and runs (as does `python3
      scripts/safe_sweep_test.py`); the checks it runs are in scripts/sweep_test_keep.py,
      sweep_test_compile.py, sweep_test_order.py and sweep_test_table.py.

The outcome of a (universe function, its path, file, specialization, digest) row of sweep.tsv is
the sweep's own, one of: `importer refusal` (the importer's message), `automation failure`
(where the automation stopped), `counterexample` (a race, an out-of-bounds access, a deadlock or a
nontermination the checker found), and for a file with no kept specialization of that function
`not compiled` (the round's budget ended before it, the target is not NVIDIA by the file's path
or by the first constraint its compile log at an NVIDIA target notes (`amd_only`), the file built
and emitted no specialization of it or one whose cut name may be of it or of another function
of its module (`ambiguous`; the reason says the name is ambiguous, uncredited) or kernels keep
credits to no function (the reason gives their count), it failed at
an older target than its constraint names and its compile at that target is pending, or its
compile timed out, was killed or left no status line: `OWN_EXIT`), `the file does not build`
(the compile's first error line); a universe function that no compiled file specializes gets
one row with `no test launches it` when no listed file launches it by name, else the outcome of
those files; the row's reason says whether a listed file reaches it in the call graph and, if
so, the most advanced status of those files (`unlaunched`: no listed file reaches it; they
built and emitted a specialization whose name is ambiguous, uncredited (ambiguous.tsv); they
built and emitted kernels credited to no function; they built and emitted no kernel keep could
credit to it or leave uncredited; they did not build; they failed at an older target
than their constraint names; they were not compiled), with the first few and their wrappers.
The call graph orders the files and gives that reason only: no row is an outcome of a
kept file because of it. The attempt proves nothing, so no row is `proved` (the outcome is kept
in the vocabulary, `OUTCOMES`, for a checker that does). Its last column, `theorem`, is apart:
the theorems a test module supplies for the row's digest (`supplied`: a spec-free theorem,
`Kernel.Safe` or `mojo_safe`'s `n.apart`, with a witness that has the address check, bound to
the file by the built environment), or `-`; a supplied theorem never changes the outcome, and an
outcome never hides a theorem.
"""
import collections
import contextlib
import fcntl
import functools
import hashlib
import inspect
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
from sweep_graph import *  # noqa: E402,F403  (the launch reading and the call graph)

ROOT = pathlib.Path(__file__).resolve().parent.parent
UNIVERSE = ROOT / 'roadmap' / 'kernels' / 'universe.tsv'
SWEEP = ROOT / 'roadmap' / 'kernels' / 'sweep.tsv'
DIRS = ['max/kernels/test/gpu', 'max/examples']
KERNEL = re.compile(r'^define [^@]*ptx_kernel [^@]*@([\w.$-]+)\(', re.M)
MIN_AVAIL_GB = 400
MAX_BUSY = 75.0
COMPILE_COLS = ['path', 'arch', 'exit', 'seconds', 'peak_rss_kb', 'avail_gb', 'busy_pct', 'kernels',
                'when', 'built', 'dir']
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
    hit = imported(name, text, paths)
    return hit.pop() if len(hit) == 1 else None


def imported(name: str, text: str, paths: list[str]) -> set[str]:
    """The paths of `paths` whose module a Mojo file with text `text` imports `name` from (`from
    m import name`, or `*`) or imports whole (`import m`), by `imports`."""
    return {p for p in paths for mod, ns in imports(text)
            if module_matches(p, mod) and (ns is None or name in ns or '*' in ns)}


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
                defs: dict[str, set[str]] | None = None, names: dict | None = None) -> str | None:
    """The universe function kernel `kernel` specializes, of the functions `fns` ((source path,
    name), `universe_rows`): the longest name `n` with `kernel == n` or `kernel` starting with
    `n + '_'` (kernel_universe.proved_functions' rule); else, for a name the compiler cut short
    (`CUT`: it ends in `_` and 16 hexadecimal digits, the hash the compiler puts after a cut, and
    has a `6A` run, the first of the parameter codes after the cut; its text before its first
    `6A` run: a module's name (`module_keys`), `_`, then the start of a function's name, at least
    one character, or a function's name and `_`, the cut in its parameters), the functions of the
    universe's modules whose path gives that module name and whose name begins with that start, or
    the longest of their names that, followed by `_`, begins it, of all the functions each module's
    file defines (`defs`: source path -> `local_defs` of its file, `module_defs`; a module with no
    entry gives none), launched or not: that function when it is the only one and a universe
    function, else None. So a cut name two functions of its module begin with maps to none. Else,
    for a name a function gives its kernels (`named_candidates`, the templates of its `@__name`
    decorator, `names`: source path -> `name_templates` of its file, `module_defs`), the one
    function of the universe's modules whose template matches it with the most literal
    characters, when that is a universe function; else None. The name of `credited`'s
    functions."""
    got = credited(kernel, fns, defs, names)
    return got[0][1] if got else None


def credited(kernel: str, fns: list[tuple[str, str]], defs: dict[str, set[str]] | None = None,
             names: dict | None = None) -> list[tuple[str, str]]:
    """The universe functions (source path, name) `universe_fn`'s rules credit kernel `kernel`
    to, sorted: by the first rule, every function of `fns` of the longest name it gives (one per
    module of the universe that defines a function of that name); by the cut and the `@__name`
    rules, the one function the rule matched, with the path of the module it matched in; else
    none."""
    hit = [n for _, n in fns if kernel == n or kernel.startswith(n + '_')]
    if hit:
        top = max(hit, key=len)
        return sorted({f for f in fns if f[1] == top})
    for got in (cut_candidates(kernel, fns, defs), named_candidates(kernel, names)):
        if got:
            return sorted(got) if len(got) == 1 and next(iter(got)) in set(fns) else []
    return []


def kept_path(pairs: list[tuple[str, str]], text: str, reached: set[str]) -> tuple[str | None, str]:
    """The path keep records for a kept file (kept.tsv's `path`) from the library functions
    `credited` gives its kernel (`pairs`, one name), and '', or None and why there is none:
    the path of the one function; of two or more, the one path among theirs that the compiled
    test file (its text `text`) imports the name from (`fn_path`, a module imported whole among
    them) when the file reaches the name at that path in the call graph or at none of theirs
    (`reached`, order.tsv's `reaches` of the file for that name), else none (`CONFLICT`: the
    imports' one path and reaches of the name at other paths only are conflicting evidence);
    when the imports say none, the one path among theirs that the file reaches the name at,
    else none (`UNDECIDED`). With none, the kernel is credited to none (keep lists it in
    ambiguous.tsv, a row per function, with that reason)."""
    ps = [p for p, _ in pairs]
    if not ps:
        return None, UNDECIDED
    hit = set(ps) & reached
    if len(ps) == 1:
        return ps[0], ''
    if (p := fn_path(pairs[0][1], text, ps)) is not None:
        return (p, '') if p in hit or not hit else (None, CONFLICT)
    return (hit.pop(), '') if len(hit) == 1 else (None, UNDECIDED)


# ambiguous.tsv's `why`: the reason keep credits a kernel to none of its rows' functions
ALIKE = 'two or more functions match its name alike'
LOCAL = 'a function of the compiled file matches its name as well'
NO_MATCH = 'no function matches its name'
UNREACHED = 'the file neither reaches nor imports the one function of its name'
CONFLICT = 'the imports name one path and the reaches others'
UNDECIDED = 'neither the imports nor the reaches decide among the paths'


def explains(kern: str, n: str, templates: list[tuple[int, re.Pattern]],
             keys: set[str] = frozenset()) -> int:
    """How much of a kernel's name `kern` the function named `n` explains, by `universe_fn`'s
    rules, given its `@__name` templates `templates` (`name_templates`' entry of it) and the
    module names of its file `keys` (`module_keys`): the count of the name's characters the rule
    reads literally, the most of `len(n)` when `kern` is `n` or begins with `n + '_'`, the
    literal characters of a template that matches `kern` whole, and for a name the compiler cut
    short (`CUT`) whose text before the cut is a name of `keys`, `_`, then a start of `n` or `n`
    and `_` (`cut_candidates`' rule), the length of that text; 0 when no rule reads it so."""
    head = m.group(1) if (m := CUT.match(kern)) else ''
    cut = [len(head) for k in keys if head.startswith(k + '_') and len(head) > len(k) + 1
           and (n.startswith(head[len(k) + 1:]) or head[len(k) + 1:].startswith(n + '_'))]
    return max([len(n)] * (kern == n or kern.startswith(n + '_'))
               + [k for k, r in templates if r.fullmatch(kern)] + cut, default=0)


def keep_credit(kern: str, here: str, text: str, mine: set[str], named: dict,
                fns: list[tuple[str, str]], defs: dict, names: dict,
                reach: dict) -> tuple[str | None, str | None, list[tuple[str, ...]]]:
    """What keep makes of a kernel `kern` emitted by the compiled file at `here` (its text
    `text`, its functions `mine`, `local_defs`, and their templates `named`,
    `name_templates`): (function, path, []) for a kernel credited to a library function, else
    (None, None, ambiguous.tsv's rows (function, path, why)). The library's candidates are
    `credited`'s (over `fns`, `defs`, `names`), else `ambiguous`'s; a file at a candidate's path
    is that module (its functions are the library's), else the file's own function that
    explains the name best (`explains`, with the file's module names) is weighed against the
    candidates (`explains`, each with its template and its module's names) before any credit:
    when it explains more of the name, or as much and is of a candidate's name (the file
    defines the very name, and its definition is the one it refers to), the kernel is the
    file's own: no credit and no row (`foo_local_...` of the file's `foo_local`, never library
    `foo`'s); as much under another name, a row per candidate (`LOCAL`: the two explain it
    alike, and the name does not say which). Else `ambiguous`'s candidates give a row each
    (`ALIKE`), and with no candidate, a row `-` (`NO_MATCH`) when no function of the file's
    explains the name. A name credited to the library by its name alone (`universe_fn`'s first
    rule: the name reads no module, and a function of that name outside the universe's modules
    or the file gives it too) to one function needs evidence that the file runs that one: the
    file reaches the name at its path (`reach[here, name]`: order.tsv's `reaches`, (source,
    name) -> paths) or imports it from there (`imported`), else a row (`UNREACHED`); a cut name
    reads its module and a template its function's own text, the path's evidence. A name
    credited to the library takes its path from `kept_path` (with the file's reaches of the
    name), else a row per function with `kept_path`'s reason."""
    pairs = credited(kern, fns, defs, names)
    cand = pairs or ambiguous(kern, fns, defs, names)
    if here in {p for p, _ in cand}:
        return (cand[0][1], here, []) if pairs else (None, None, [(n, p, ALIKE) for p, n in cand])
    lib = max((explains(kern, n, (names or {}).get(p, {}).get(n, []), module_keys(p))
               for p, n in cand), default=0)
    best = {n: explains(kern, n, named.get(n, []), module_keys(here))
            for n in set(mine) | set(named)}
    top = max(best.values(), default=0)
    if top > lib or (top and top == lib and any(best.get(n) == top for _, n in cand)):
        return None, None, []
    if top and top == lib:
        return None, None, [(n, p, LOCAL) for p, n in cand]
    if not pairs:
        return None, None, [(n, p, ALIKE) for p, n in cand] or [('-', '-', NO_MATCH)]
    fn, reached = pairs[0][1], reach.get((here, pairs[0][1]), set())
    if len(pairs) == 1 and (kern == fn or kern.startswith(fn + '_')) and not (
            pairs[0][0] in reached or imported(fn, text, [pairs[0][0]])):
        return None, None, [(fn, pairs[0][0], UNREACHED)]
    path, why = kept_path(pairs, text, reached)
    if path is None:
        return None, None, [(n, p, why) for p, n in pairs]
    return fn, path, []


def cut_candidates(kernel: str, fns: list[tuple[str, str]],
                   defs: dict[str, set[str]] | None = None) -> set[tuple[str, str]]:
    """The functions (source path, name) a name the compiler cut short (`CUT`) can be, by
    `universe_fn`'s rule: of the universe's modules (`fns`' paths), those of the functions each
    module's file defines (`defs`) whose path gives the name's module and whose name begins with
    the rest of its text before its first `6A` run, and the longest of their names that, followed
    by `_`, begins that rest (a cut in the function's parameters, as `top_k_gpu_SIMD`); empty for
    a name not cut."""
    m = CUT.match(kernel)
    head = m.group(1) if m else ''
    out = set()
    for p in {p for p, _ in fns}:
        for k in module_keys(p):
            if head.startswith(k + '_') and len(head) > len(k) + 1:
                rest, ns = head[len(k) + 1:], (defs or {}).get(p, set())
                out |= {(p, n) for n in ns if n.startswith(rest)}
                after = [n for n in ns if rest.startswith(n + '_')]
                out |= {(p, n) for n in after if len(n) == max(map(len, after))}
    return out


def ambiguous(kernel: str, fns: list[tuple[str, str]], defs: dict[str, set[str]] | None = None,
              names: dict | None = None) -> list[tuple[str, str]]:
    """The universe functions a kernel's name may specialize though `universe_fn` credits none:
    for a name no universe function's name begins (`universe_fn`'s first rule) and that the
    compiler cut short, when two or more functions of its module begin with its cut part
    (`cut_candidates`), or that two or more functions' `@__name` templates match with the most
    literal characters (`named_candidates`), those of them in `fns`, sorted; else none."""
    if any(kernel == n or kernel.startswith(n + '_') for _, n in fns):
        return []
    for got in (cut_candidates(kernel, fns, defs), named_candidates(kernel, names)):
        if got:
            return sorted(got & set(fns)) if len(got) > 1 else []
    return []


NAMED = re.compile(r'@__name\(')
DEF_AT = re.compile(r'^(\s*)(?:def|fn)\s+([A-Za-z_]\w*)\s*[\[(]')


def decorator_lines(code: list[str], depth: list[int], i: int) -> list[int]:
    """The lines of the decorators of the `def` or `fn` at line `i` of `mojo_code`'s lines `code`
    (`depth` their `line_depths`): from line `i` up, each line at the `def`'s indent that begins
    with `@`, with the lines after it that continue it (inside its brackets, depth above 0, a
    comment-only or blank line among them: only the closing bracket ends a decorator), up to the
    first other line outside brackets (a blank or comment-only line, a line that is no
    decorator, a line of another function's body at any indent, a nested `def` of it
    included)."""
    out, held, j = [], [], i
    at = len(code[i]) - len(code[i].lstrip())
    while j > 0:
        j -= 1
        if depth[j]:
            held.append(j)
        elif code[j].strip().startswith('@') and len(code[j]) - len(code[j].lstrip()) == at:
            out += held + [j]
            held = []
        else:
            break
    return sorted(out)


def literal_end(text: str, i: int, t: bool) -> tuple[int, list[str]] | None:
    """The offset after the string literal whose opening quote (`"` or `'`) is at offset `i` of
    `text`, and its pieces (its text as written, split at its placeholders when it is a t-string,
    `t`); None when it is triple-quoted or not closed on its line. A backslash escapes the next
    character; in a t-string each `{` opens a placeholder (`placeholder_end`)."""
    q = text[i]
    if text.startswith(q * 3, i):
        return None
    j, pieces, cur = i + 1, [], ''
    while j is not None and j < len(text) and text[j] not in (q, '\n'):
        if text[j] == '\\':
            cur, j = cur + text[j:j + 2], j + 2
        elif t and text[j] == '{':
            pieces, cur, j = pieces + [cur], '', placeholder_end(text, j + 1)
        else:
            cur, j = cur + text[j], j + 1
    return (j + 1, pieces + [cur]) if j is not None and text[j:j + 1] == q else None


def placeholder_end(text: str, j: int) -> int | None:
    """The offset after the `}` that closes the t-string placeholder whose text begins at offset
    `j` of `text` (the `}` at its bracket depth: `(`, `[` and `{` open, `)`, `]` and `}` close),
    the string literals in it (`{"_gated" if gated else ""}`, a `t` right before a quote a
    t-string's prefix) read whole (`literal_end`), so their quotes and brackets are not the
    placeholder's; None when it is not closed."""
    depth = 1
    while j is not None and j < len(text):
        if text[j] in '"\'':
            t = text[j - 1] == 't' and not re.match(r'\w', text[j - 2:j - 1])
            j = (literal_end(text, j, t) or (None,))[0]
            continue
        depth += (text[j] in '([{') - (text[j] in ')]}')
        j += 1
        if not depth:
            return j
    return None


def name_strings(text: str, i: int) -> list[list[str]] | None:
    """The string literals of the `@__name(` argument that begins at offset `i` of `text` (right
    after its bracket), each its pieces (`literal_end`: `"…"`, `'…'`, `t"…"` or `t'…'`), when the
    argument is one string literal or two or more side by side, with spaces, line breaks and `#`
    comments before, between and after them, a comma after the last allowed, then `)`; None for
    any other argument (`StaticString(config.get_kernel_name())`, a `+` of strings)."""
    out = []

    def blank(i: int) -> int:
        while i < len(text) and (text[i].isspace() or text[i] == '#'):
            i = i + 1 if text[i] != '#' else text.find('\n', i) + 1 or len(text)
        return i
    while True:
        i = blank(i)
        t = text[i:i + 1] == 't' and text[i + 1:i + 2] in ('"', "'")
        if text[i + t:i + t + 1] not in ('"', "'"):
            break
        if (got := literal_end(text, i + t, t)) is None:
            return None
        i, pieces = got
        out.append(pieces)
    if out and text.startswith(',', i):
        i = blank(i + 1)
    return out if out and text.startswith(')', i) else None


def template(parts: list[list[str]]) -> tuple[int, re.Pattern]:
    """The count of literal characters and the pattern of the names the compiler emits for the
    `@__name` string that is the concatenation of the string literals `parts` (each its pieces,
    `name_strings`): the literal text, each placeholder any text, none included (a placeholder
    `{"_gated" if gated else ""}` may give none), then `_` and 8 hexadecimal digits (the
    compiler's hash)."""
    pat, n = '', 0
    for pieces in parts:
        for k, piece in enumerate(pieces):
            pat += ('.*' if k else '') + re.escape(piece)
            n += len(piece)
    return n, re.compile(pat + '_[0-9a-f]{8}')


def name_templates(text: str) -> dict[str, list[tuple[int, re.Pattern]]]:
    """The kernel names each function a Mojo file defines gives itself by an `@__name("...")` or
    `@__name(t"...")` decorator (one string, or two or more string literals side by side, on one
    line or more, comment-only or blank lines between them allowed, which Mojo reads as their
    concatenation, as in `@__name(t"a_{x}" t"_b")`; a comma after it allowed; a placeholder's
    own string literals read whole; another argument gives none: `name_strings`) on its
    decorator lines (`decorator_lines`), its `@__name(` matched where it is in the code
    (`mojo_code`: never in a comment or a string) and its argument read from the text at the
    same offset: name -> for each template, its count of literal characters and the pattern of
    the names the compiler emits for it (`template`)."""
    raw, code = text.split('\n'), kernel_universe.mojo_code(text).split('\n')
    depth = line_depths(text)
    out: dict[str, list[tuple[int, re.Pattern]]] = {}
    for i, line in enumerate(code):
        if not (m := DEF_AT.match(line)):
            continue
        lines = decorator_lines(code, depth, i)
        text_at = '\n'.join(raw[k] for k in lines)
        for d in NAMED.finditer('\n'.join(code[k] for k in lines)):
            if (parts := name_strings(text_at, d.end())) is not None:
                out.setdefault(m.group(2), []).append(template(parts))
    return out


def named_candidates(kernel: str, names: dict | None) -> set[tuple[str, str]]:
    """The functions (source path, name) whose `@__name` templates (`names`: source path ->
    `name_templates` of its file) match `kernel` whole with the most literal characters, the
    most specific (`histsel_topk_bounded_{d}` over `histsel_topk_{d}` for
    `histsel_topk_bounded_bfloat16_8bdc0d63`); empty when none matches."""
    hits = [(k, (p, n)) for p, ts in (names or {}).items() for n, rs in ts.items()
            for k, r in rs if r.fullmatch(kernel)]
    top = max((k for k, _ in hits), default=None)
    return {f for k, f in hits if k == top}


def module_defs(src_root: pathlib.Path | None, lib: pathlib.Path | None,
                paths: set[str], read=local_defs) -> dict:
    """The names each module at `paths` (the universe's source paths) defines (`local_defs` of
    its file; or `read` of it, `name_templates`): a path under `LIB` read from `lib` when given,
    else every path from `src_root`; a path with no file there has no entry."""
    out = {}
    for p in sorted(paths):
        base = lib if lib and p.startswith(LIB + '/') else src_root
        if base and (base / p).is_file():
            out[p] = read((base / p).read_text(errors='replace'))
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


def classes(state: pathlib.Path, rows: dict[str, list[dict]],
            where=None) -> dict[str, tuple[bool, bool, str, bool]]:
    """Each file's classification by its rows (`rows`: path -> its rows) and the logs of its
    output directory (`where(path)`, default `out_dir` of its last row): whether its rows end in a
    final attempt (`final`), whether the last built (`built`), the target a retry of it would
    have (`retry_arch` of its last log; `-` when none), and whether that directory holds its
    host file and every listed per-kernel file (`emitted`)."""
    out = {}
    for p, rs in rows.items():
        d = where(p) if where else out_dir(state, rs[-1])
        f = d / 'compile.log'
        log = f.read_text(errors='replace') if f.is_file() else ''
        ks = rs[-1]['kernels'].split(',') if rs[-1]['kernels'] != '-' else []
        out[p] = (final(rs, log), built(rs[-1]), retry_arch(log, rs[-1]['arch']) or '-',
                  emitted(d, posixpath.basename(p)[:-5], ks))
    return out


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


@one_writer('versions')
def cmd_versions(state: pathlib.Path) -> int:
    """The versions step: compile.tsv and `out` of the layout before versioned directories moved
    to the current one (`versions`), compile.tsv written in `COMPILE_COLS` (`write_rows`, the
    migration's commit) only when every file's classification (`classes`) is the same after
    the move as before (each read where `first_dir` finds it, so a rerun after a stop compares
    the same files), then the entries under `out` no row names removed (`collect`). Prints the
    rows, the output directories, the built rows, and the files whose rows end in a final
    attempt or not (pending), before and after; 0 and nothing done when compile.tsv has the
    current columns already; 1 and nothing moved when `out` is a link, it has a rank directory
    (`migrated`), its columns are the earliest (`statuses` first) or `versions` refuses it; 1
    and compile.tsv not written when a classification differs. Before the commit it checks every
    row's log where the row will name it (`row_log` in `out/<key>/0`), and each per-kernel file a
    built row (`built`) lists, by the compile step's check (`lacking`: a file there, not empty): a
    file whose rows name one it lacks (its old outputs missing or cut short) is left out of the
    commit, all its rows, and printed with the files it lacks; its directory, named by no
    committed row, is then removed with the other garbage, so no committed row names an empty or
    partial generation, and the next compile compiles the file again from its order.tsv target,
    as a file with no rows."""
    log = state / 'compile.tsv'
    head = log.read_text().split('\n', 1)[0].split('\t') if log.exists() else COMPILE_COLS
    if head == COMPILE_COLS:
        print(f'versions: {log} has the current columns; nothing done')
        return 0
    refusal = linked_out(state)
    if refusal is None and rank_dirs(state / 'out'):
        refusal = migrated(state, 'versions')
    if refusal is None and head != COMPILE_COLS[:-1]:
        refusal = unstatused(state, 'versions')
    if refusal:
        print(f'versions: {refusal}; nothing moved')
        return 1
    rows = by_path(read_tsv(log))

    def counts(cls: dict, dirs: int, rows: dict) -> str:
        return (f'{sum(map(len, rows.values()))} rows of {len(rows)} files, {dirs} output '
                f'directories, {sum(built(c) for rs in rows.values() for c in rs)} built rows, '
                f'{sum(cls[p][0] for p in rows)} files final, '
                f'{sum(not cls[p][0] for p in rows)} pending')
    before = classes(state, rows, lambda p: first_dir(state, p))
    dirs = sum(d.is_dir() for d in (state / 'out').iterdir()) if (state / 'out').is_dir() else 0
    print(f'versions: before, {counts(before, dirs, rows)}', flush=True)
    got = versions(state)
    if got is None:
        print('versions: an output directory holds an entry 0 beside others, or a file 0; '
              'nothing moved')
        return 1
    text, moved = got
    after = classes(state, rows, lambda p: state / 'out' / out_key(p) / '0')
    if after != before:
        print(f'versions: {sum(after[p] != before[p] for p in rows)} files classified otherwise '
              f'after the move; compile.tsv not written ({moved} files moved)')
        return 1
    lost = {}
    for p, rs in rows.items():
        if (miss := lacking(state / 'out' / out_key(p) / '0',
                            required(state, [dict(c, dir='0') for c in rs]))):
            lost[p] = miss
            print(f'versions: {p}: its {len(rs)} rows left out, its outputs lacking '
                  f'{", ".join(lost[p])} (compiled again by the next compile)', flush=True)
    write_rows(state, '\t'.join(COMPILE_COLS) + '\n' + ''.join(
        l for l in text.splitlines(True) if l.split('\t', 1)[0] not in lost))
    removed = collect(state, by_path(read_tsv(log)))
    gens = sum(1 for d in (state / 'out').iterdir() for g in d.iterdir()) \
        if (state / 'out').is_dir() else 0
    kept = {p: rs for p, rs in rows.items() if p not in lost}
    print(f'versions: after, {counts(after, gens, kept)}; {moved} files moved, {removed} entries '
          f'no row names removed, every file classified as before, {len(lost)} files left out '
          '(a file their rows need missing or empty)', flush=True)
    return 0


@one_writer('order', make=True)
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
          f'{sum(len(l) for _, l in g.edges.values())} launches resolved, '
          f'{g.unfollowed["formal"]} not followed through an alias whose target is one of its '
          'own parameters (formal)')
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
    """A SIGTERM to the compile or the attempt step, raised where the step next looks
    (`stopped`), never by the signal's handler, which only records the signal (`SIGTERMS`): so no
    SIGTERM interrupts the start of a child before the step holds it (`Popen`'s return) or a file
    between two attempts or two rows."""


SIGTERMS: list[int] = []


def stopped() -> None:
    """Raises `Stop` when the step's handler has recorded a SIGTERM (`SIGTERMS`)."""
    if SIGTERMS:
        raise Stop()


def take_term(mask: set) -> None:
    """With SIGTERM blocked, takes a pending SIGTERM (`sigtimedwait`) as recorded (`SIGTERMS`),
    unless the signal mask the step found (`mask`, which it restores as it ends) blocks SIGTERM:
    a SIGTERM its caller blocks is none of the step's, left pending for the caller."""
    if signal.SIGTERM not in mask and signal.sigtimedwait([signal.SIGTERM], 0) is not None:
        SIGTERMS.append(signal.SIGTERM)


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


@one_writer('compile')
def cmd_compile(src: pathlib.Path, state: pathlib.Path, mojoc: str, budget: float,
                cores: str, measure=box) -> int:
    """The compile step (the module docstring's): each file of order.tsv whose compile.tsv rows do
    not end in a final attempt (`final` of the log in its last row's directory, `out_dir`; none,
    or a failure whose log names a newer target: such a file is compiled before the files with
    no rows, at that target, after its old rows, its old logs copied, the last as
    `compile.<its target>.log`), and each whose rows' directory lacks a file they need
    (`required`, `lacking`: the migration's list; compiled again as a file with no rows, its rows
    replaced at its commit), each in order.tsv's order, at its order.tsv target, into a new
    directory, `out/<out_key(path)>/<generation>` (`generation`, `compile_one`), which no
    committed row names, then committed (`commit`): compile.tsv rewritten by one `os.replace`
    without the file's old rows and with its new ones, each naming the new directory, and only
    then the old rows' directory removed. The invariant: after any stop, every committed row
    names an existing directory whose log is that row's. A stop before the replace leaves the
    old rows with their directory, the new one garbage that no row names; a stop after it leaves
    the new rows with theirs, the old one garbage; the next run removes the garbage at its start
    (`collect`), before it reads a log, so it compiles again or keeps exactly what a run that was
    not stopped would. `measure` gives the box's available memory and busy percentage (`box`).
    The SIGTERM handler only records the signal (`Stop`); the step looks before each file, each
    second of a wait or a compile, before a retry, before a commit, and as it ends: from the end
    of its last file (after the last commit and its report) to its last look SIGTERM is blocked,
    and the step takes a pending one as recorded before the run's record line (`record_run`) and
    after each such line. The cutoff is the last look, after the last record line. A SIGTERM up
    to it changes the outcome or is reported: before the first line of a run that would exit 0,
    it makes that line's exit 143; during a line of exit 0 (its write), a second line of the run
    follows, exit 143, the end later; to a run whose line says 143 or 1 (an error), the step
    prints that it came, the record standing. At the cutoff the step restores the disposition and
    the signal mask (`pthread_sigmask`) it found: one after it (and up to the process's exit)
    gets that disposition, the command line's default, which ends the process by the signal; a
    SIGTERM the mask it found blocks (its caller's) is never taken (`take_term`) and stays
    pending, still blocked, when the step returns. The two boundaries: a
    SIGTERM recorded before a file's commit commits no row of that file; one during or after the
    commit keeps its rows. After either the step exits 143 and compile_runs.tsv's last line
    records the run as stopped (exit 143). It
    ends the running compile at the budget's end and on a SIGTERM (`run_compile`), commits
    nothing of the file and removes its new directory. Each run appends
    `start, end, compiled, again, exit` (UTC times; the files it wrote rows of, those of them
    compiled again at a newer target, its exit: 143 stopped, 1 an error) to compile_runs.tsv. It
    migrates a state of the rank layout first (`migrate`, with order.tsv's ranks) and refuses
    (1, nothing compiled) a linked `out`, a migration it cannot do or a compile.tsv of the
    earlier columns (`unstatused`)."""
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
    rows = by_path(read_tsv(log))
    removed = collect(state, rows)
    if removed:
        print(f'compile: {removed} entries under {state / "out"} that no row names (a stopped '
              'run\'s) removed', flush=True)

    def last_log(path: str) -> str:
        f = out_dir(state, rows[path][-1]) / 'compile.log'
        return f.read_text(errors='replace') if f.exists() else ''
    lost = {p: miss for p, rs in rows.items() if (miss := lacking(out_dir(state, rs[-1]),
                                                                  required(state, rs)))}
    again_paths = {p for p, rs in rows.items() if p not in lost and not final(rs, last_log(p))}
    if again_paths:
        print(f'compile: {len(again_paths)} files whose rows end in a failure with a newer target '
              'to try, compiled first, their rows replaced when their new rows are committed: '
              f'{", ".join(sorted(again_paths))}', flush=True)
    for p in sorted(lost):
        print(f'compile: {p}: its rows\' directory lacks {", ".join(lost[p])}; compiled again as '
              'a file with no rows, its rows replaced when its new rows are committed', flush=True)
    todo = sorted((r for r in order_rows if r['arch'] != '-' and
                   (r['path'] in again_paths or r['path'] in lost or r['path'] not in rows)),
                  key=lambda r: r['path'] not in again_paths)
    n = again = 0
    code, done = 0, False
    doing = None
    SIGTERMS.clear()
    mask = signal.pthread_sigmask(signal.SIG_BLOCK, [])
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
            gen = generation(state, r['path'])
            doing = r['path']
            (state / 'out' / out_key(r['path']) / gen).mkdir(parents=True)
            arch, prior = r['arch'], ''
            if r['path'] in again_paths:
                old = rows[r['path']]
                arch = retry_arch(last_log(r['path']), old[-1]['arch'])
                prior = ''.join(row_text(dict(c, dir=gen)) for c in old)
                for f in out_dir(state, old[-1]).glob('compile*.log'):
                    shutil.copyfile(f, state / 'out' / out_key(r['path']) / gen / (
                        f'compile.{old[-1]["arch"]}.log' if f.name == 'compile.log' else f.name))
            tries = compile_one(mojoc, state / 'out' / out_key(r['path']) / gen,
                                src / r['path'], arch, cores, start + budget)
            if tries is None:
                print(f'{r["rank"]} {r["path"]}: the budget ended during its compile, which was '
                      'ended; no row written', flush=True)
                break
            when = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
            text = prior + ''.join(row_text(dict(zip(COMPILE_COLS, [
                r['path'], arch, status, str(secs), rss, str(avail), str(busy), ','.join(ks) or '-',
                when, 'yes' if ok else 'no', gen]))) for arch, status, ok, secs, rss, ks in tries)
            stopped()
            commit(state, r['path'], text)
            n += 1
            again += len(tries) > 1 or bool(prior)
            for arch, status, ok, secs, rss, ks in tries:
                print(f'{r["rank"]} {r["path"]} {arch}: {"ok" if ok else "FAILED"} (mojo exit '
                      f'{status}) {secs}s {rss} kB, {len(ks)} kernels', flush=True)
        done = True
    except Stop:
        print('compile: SIGTERM; the rows committed before it are kept; a compile it interrupted '
              'was ended, its directory removed, no row of its file written', flush=True)
        code, done = 143, True
    finally:
        signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM})
        try:
            if doing is not None:
                collect(state, by_path(read_tsv(log)), doing)
            if not done:
                code = 1
            recorded = None
            while True:
                take_term(mask)
                if recorded == len(SIGTERMS):
                    break
                if code == 0 and SIGTERMS:
                    print('compile: SIGTERM ' + (
                        'during or after the last commit; its rows and those committed before '
                        'are kept' if recorded is None else 'during the run\'s record; recorded '
                        'again, as stopped'), flush=True)
                    code = 143
                elif SIGTERMS and (code == 1 or recorded is not None):
                    print('compile: SIGTERM to a run ended by ' + ('an error' if code == 1 else
                                                                   'a SIGTERM') +
                          f' (exit {code}), recorded so', flush=True)
                    if recorded is not None:
                        break
                recorded = len(SIGTERMS)
                record_run(state, start, n, again, code)
        finally:
            signal.signal(signal.SIGTERM, before)
            signal.pthread_sigmask(signal.SIG_SETMASK, mask)
    print(f'compiled {n} files ({again} of them again at a newer target) in '
          f'{round(time.time() - start)} s')
    return code


def record_run(state: pathlib.Path, start: float, n: int, again: int, code: int) -> None:
    """Appends a compile run's line, `start, end, compiled, again, exit` (UTC times, the end
    now), to <state>/compile_runs.tsv, after its header when the file is empty."""
    runs, stamp = state / 'compile_runs.tsv', '%Y-%m-%dT%H:%M:%SZ'
    line = '\t'.join([time.strftime(stamp, time.gmtime(start)),
                      time.strftime(stamp, time.gmtime()), str(n), str(again), str(code)])
    with runs.open('a') as f:
        f.write(('' if runs.stat().st_size else 'start\tend\tcompiled\tagain\texit\n') + line +
                '\n')


def commit(state: pathlib.Path, path: str, text: str) -> None:
    """Commits a file's compile: compile.tsv rewritten without the file's old rows and with
    `text`, its new rows (each naming the new output directory), at the end, by one
    `os.replace` (`write_rows`), which is the commit; then the entries of the file's
    `out/<key>` that its new rows do not name, its old rows' directory, removed (`collect`)."""
    lines = (state / 'compile.tsv').read_text().split('\n')
    rest = [l + '\n' for l in lines[1:] if l and l.split('\t')[0] != path]
    write_rows(state, lines[0] + '\n' + ''.join(rest) + text)
    collect(state, by_path(read_tsv_text(lines[0] + '\n' + text)), path)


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


@one_writer('statuses')
def cmd_statuses(state: pathlib.Path) -> int:
    """The statuses step: compile.tsv rewritten with `built` (`statuses`) through
    compile.tsv.new renamed onto it, with the counts of (exit, built) before and after; 0 and
    nothing written when it has a `built` column already."""
    log = state / 'compile.tsv'
    text = statuses(state)
    if text is None:
        print(f'statuses: {log} has a `built` column; nothing written')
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


GENERATION = re.compile(r'# generation ([0-9a-f]+)\b')
# kept.tsv's columns: `path` is the source path of the credited function, the one keep matched
# (`kept_path`); the checker reads `kernel` and `sha256` by position, so a column goes last
KEPT_COLS = ['file', 'source', 'function', 'kernel', 'sha256', 'arch', 'path']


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


def generation_of(path: pathlib.Path) -> str | None:
    """The generation a keep step wrote into its kept.tsv or ambiguous.tsv at `path`: the id on
    the file's second line, `# generation <id>`; None for a file with no such line (written by a
    keep step before generations)."""
    lines = path.read_text().split('\n', 2)
    m = GENERATION.match(lines[1]) if len(lines) > 1 else None
    return m.group(1) if m else None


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


@one_writer('keep')
def cmd_keep(src_root: pathlib.Path, state: pathlib.Path, dest: pathlib.Path,
             lib: pathlib.Path | None = None) -> int:
    if migrated(state, 'keep'):
        print(migrated(state, 'keep'))
        return 1
    fns = universe_rows(UNIVERSE.read_text())
    defs = module_defs(src_root, lib, {p for p, _ in fns})
    names = module_defs(src_root, lib, {p for p, _ in fns}, name_templates)
    own: dict[str, tuple[str, set[str], dict]] = {}
    order_rows = read_tsv(state / 'order.tsv')
    ranks = {r['path']: r['rank'] for r in order_rows}
    reach = collections.defaultdict(set)
    for r in order_rows:
        for n, p, _ in parse_reached(r.get('reaches', '-')):
            reach[r['path'], n].add(p)
    seen = set()
    rows = ['\t'.join(KEPT_COLS)]
    amb = ['file\tsource\tfunction\tpath\tkernel\twhy']
    gone = 0
    dest.mkdir(parents=True, exist_ok=True)
    for c in sorted(read_tsv(state / 'compile.tsv'), key=lambda c: int(ranks[c['path']])):
        if not built(c) or c['kernels'] == '-':
            continue
        if not emitted(out_dir(state, c), posixpath.basename(c['path'])[:-5],
                       c['kernels'].split(',')):
            gone += 1
            continue
        for k in c['kernels'].split(','):
            f = out_dir(state, c) / k
            text = f.read_text()
            kern = kernel_of(text)
            if c['path'] not in own:
                t = (src_root / c['path']).read_text(errors='replace') if src_root else ''
                own[c['path']] = (t, local_defs(t), name_templates(t))
            test, mine, mine_named = own[c['path']]
            fn = path = None
            if kern:
                fn, path, why = keep_credit(kern, c['path'], test, mine, mine_named, fns, defs,
                                            names, reach)
                amb += [f'{k}\t{c["path"]}\t{n}\t{p}\t{kern}\t{w}' for n, p, w in why]
            digest = digest_of(f)
            if fn is None or digest in seen:
                continue
            seen.add(digest)
            shutil.copyfile(f, dest / k)
            rows.append(f'{k}\t{c["path"]}\t{fn}\t{kern}\t{digest}\t{c["arch"]}\t{path}')
    gen = hashlib.sha256('\n'.join(rows + ['\0'] + amb).encode()).hexdigest()[:16]
    line = (f'# generation {gen}: kept.tsv and ambiguous.tsv of one keep step (the digest of '
            'both; `table` reads the two only at one generation)')
    for name, text in (('kept.tsv', rows), ('ambiguous.tsv', amb)):
        (state / (name + '.new')).write_text('\n'.join(text[:1] + [line] + text[1:]) + '\n')
    for name in ('kept.tsv', 'ambiguous.tsv'):
        (state / (name + '.new')).replace(state / name)
    two = [a.split('\t') for a in amb[1:] if a.split('\t')[2] != '-']
    none = [a.split('\t') for a in amb[1:] if a.split('\t')[2] == '-']
    print(f'kept {len(rows) - 1} files; {gone} built rows read as not built, their host file or a '
          f'listed per-kernel file missing; ambiguous.tsv: {len(two)} rows, of '
          f'{len({a[1] for a in two})} test files that emitted a kernel whose name is ambiguous '
          f'(uncredited), and {len(none)} rows of kernels credited to no function, of '
          f'{len({a[1] for a in none})} test files')
    return 0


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


def corpus_pick(kept: list[dict], sizes: dict[str, int]) -> list[dict]:
    """The kept rows the sweep's corpus holds: for each (function's library path, function, source)
    triple (kept.tsv's `path`, `function`, `source`: two functions of one name in two modules,
    emitted by one test, are two), the row of the smallest file (`sizes`: file name -> bytes),
    the first in `kept`'s order among equals."""
    best: dict[tuple[str, str, str], dict] = {}
    for k in kept:
        key = (k['path'], k['function'], k['source'])
        if key not in best or sizes[k['file']] < sizes[best[key]['file']]:
            best[key] = k
    return sorted(best.values(), key=lambda k: k['file'])


@one_writer('corpus')
def cmd_corpus(src: pathlib.Path, state: pathlib.Path, commit: str, nightly: str) -> int:
    kept = read_tsv(state / 'kept.tsv')
    files = state / 'kept'
    if (why := pathless(kept)):
        print(f'corpus: {why}; run `safe_sweep.py keep` again; nothing added')
        return 1
    if (bad := stale(kept, lambda f: digest_of(files / f))):
        print(f'corpus: {"; ".join(bad)}; kept.tsv is stale: run `safe_sweep.py keep` again; '
              'nothing added')
        return 1
    sizes = {k['file']: (files / k['file']).stat().st_size for k in kept}
    root = ROOT / 'tests' / 'sweep'
    have = {r['path'] for r in read_tsv(root / 'MANIFEST.tsv')}
    n = size = 0
    for k in corpus_pick(kept, sizes):
        size += sizes[k['file']]
        if f'{commit}/{k["file"]}' in have:
            continue
        lp = k['path']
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
          ran: list[str] | None = None, amb: list[dict] | None = None) -> str:
    """sweep.tsv's text (the module docstring's outcomes), its functions keyed by (source path,
    name) (`fns`, `universe_rows`), `where(name, test file)` naming the path of the function a
    test file refers to by that name (`fn_path`, `-` when its imports do not say which): a row
    per kept file, by the outcome of its attempt at its digest, its kernel (the row's entry) and
    the checker revision `rev` (`automation failure` with reason `not attempted at revision
    <rev>` when attempts.tsv has no row with that digest, kernel and revision: an attempt at
    another revision, at another digest or at another kernel of the file is not reused; a row of
    the older format, with no kernel, is none), per (function, compiled file with no kept
    specialization of it) when the file launches the function by name (built: whether it emitted
    a specialization whose name is ambiguous, `amb`, ambiguous.tsv's rows, at the function's path
    or, for a launch whose path the file's imports do not say, `-`, at any; else whether it
    emitted kernels credited to no function, `amb`'s rows with function `-`, and how many: only a
    file with neither emitted no specialization of it), per (function, file not
    compiled or failed) for the files that launch it by name, and one row per universe function
    with none of those (`no test launches it`, its reason from `unlaunched` and the order rows'
    `reaches`, read as empty for an order.tsv with no such column). A kept file's function path
    is its kept.tsv row's `path`, the one keep recorded of the function it matched, never read
    back from the name; a kept row with none (`pathless`: a kept.tsv of a keep step before the
    column) raises ValueError naming it and gives no table. The last column, `theorem`,
    is a kept file's supplied theorems at its digest and kernel (`theorems`, from `supplied`: `T
    (witness W)`, joined by `; `) or `-`: the
    sweep's own outcome and a supplied theorem are two columns, and neither overrides the other
    (a file whose attempt failed and that has a theorem is reported as both). It fails closed on
    a stale keep: `now(file)` is the digest of a kept file's bytes now (None for no file), and
    when it is not the digest its kept.tsv row records for some kept file (`stale`), it raises
    ValueError naming each such file and gives no table (the row's digest, function, kernel and
    attempt describe bytes that are gone, so the keep step must run again). The first line is
    `header`, then a space and `counts` of the rows, the attempts at `rev` and `ran` (the trees
    the attempt step made them at, `ran_at`)."""
    if (why := pathless(kept)):
        raise ValueError(why + '; run `safe_sweep.py keep` again')
    if (bad := stale(kept, now)):
        raise ValueError('; '.join(bad) + '; kept.tsv is stale: run `safe_sweep.py keep` again')
    rows = []
    theorems = theorems or {}
    uncredited = {(a['source'], a['path'], a['function']) for a in amb or []
                  if a['function'] != '-'}
    named = {(s, m) for s, _, m in uncredited}
    nowhere = collections.Counter(a['source'] for a in amb or [] if a['function'] == '-')
    by_key = {(a['sha256'], a.get('kernel'), a['revision']): a for a in attempts}
    comp = {c['path']: c for c in compiled}
    has = collections.defaultdict(list)
    none = {'outcome': 'automation failure', 'reason': f'not attempted at revision {rev}'}
    tried: collections.Counter = collections.Counter()
    reach = collections.defaultdict(list)
    for r in order_rows:
        for n, p, w in parse_reached(r.get('reaches', '-')):
            reach[p, n].append((r, w))
    for k in kept:
        a = by_key.get((k['sha256'], k['kernel'], rev), none)
        if a is not none:
            tried[a['outcome']] += 1
        fp = k['path']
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
            elif (r['path'], fp, n) in uncredited or fp == '-' and (r['path'], n) in named:
                out = 'not compiled'
                why = (f'the file built at {c["arch"]} and emitted a specialization whose name '
                       'is ambiguous (uncredited)')
            elif nowhere[r['path']]:
                out, m = 'not compiled', nowhere[r['path']]
                why = (f'the file built at {c["arch"]} and emitted {m} kernel{"s" * (m != 1)} '
                       'credited to no function')
            else:
                out = 'not compiled'
                why = f'the file built at {c["arch"]} and emitted no specialization of it'
            rows.append((n, fp, r['path'], '-', '-', out, why, '-'))
        if fp != '-' and not has[fp, n] and not launched.get((fp, n)):
            why = unlaunched(reach.get((fp, n), []), comp, any(m == n for _, m in launched),
                             logs, {s for s, q, m in uncredited if (q, m) == (fp, n)},
                             set(nowhere))
            rows.append((n, fp, '-', '-', '-', 'no test launches it', why, '-'))
    rows.sort()
    return header + ' ' + counts(rows, tried, rev, ran or []) + \
        '\nfunction\tpath\tfile\tspecialization\tsha256\toutcome\treason\ttheorem\n' + \
        ''.join('\t'.join(r) + '\n' for r in rows)


NAMED_WHY = ('the files that launch its name launch another function of that name, or do not say '
             'which')
REACH_WHY = ['the files that reach it built and emitted a specialization whose name is ambiguous '
             '(uncredited)',
             'the files that reach it built and emitted kernels credited to no function',
             'the files that reach it built and emitted no specialization of it',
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
               logs: dict[str, str], uncredited: set[str] = frozenset(),
               nowhere: set[str] = frozenset()) -> str:
    """The reason of the `no test launches it` row of a universe function that no listed file
    launches by name (with that path) and no compiled file specializes, from the files that reach
    it in the call graph (`reaching`: each file's order.tsv row and the wrapper, order.tsv's
    order): with none, `no listed file reaches it` (or, when some file launches its name,
    `NAMED_WHY`); else the most advanced status of those files, `REACH_WHY`'s order (some built
    and emitted a specialization whose name is ambiguous, of it or of another function (the
    files `uncredited` names, those of ambiguous.tsv's rows of the function, `ambiguous`); else
    some built and emitted kernels credited to no function (the files `nowhere` names, those of
    ambiguous.tsv's rows with function `-`), else some built and emitted no kernel keep could
    credit to it or leave uncredited, else some did not build, else some failed
    at a target older than the one their log's constraint names (`pending`, from `logs`: path
    -> its `compile.log`), so their compile at that target is still to come, else none was
    compiled: an AMD or Apple test by its path or by its log (`amd_only`: a failed compile
    counts as such, not as one that did not build), a compile that timed out, was killed or left
    no status line (`OWN_EXIT`), or not reached by a round), with the count of the files at that
    status among those that reach it and the first three, each with its wrapper (`name (path)`,
    or `its own function`)."""
    if not reaching:
        return NAMED_WHY if named else UNLAUNCHED[0]

    def status(r: dict) -> int:
        c = comp.get(r['path'])
        log = logs.get(r['path'], '')
        if r['arch'] == '-' or c is None or not built(c) and (amd_only(log) or
                                                              c['exit'] in OWN_EXIT):
            return 5
        if built(c):
            return 0 if r['path'] in uncredited else 1 if r['path'] in nowhere else 2
        return 4 if pending(c, log) else 3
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


@one_writer('table')
def cmd_table(src: pathlib.Path, state: pathlib.Path, files: pathlib.Path, commit: str,
              nightly: str, rnd: str) -> int:
    """Writes roadmap/kernels/sweep.tsv (`table`), the kept files' bytes read under `files`;
    writes nothing and returns 1 when kept.tsv and ambiguous.tsv are not one keep step's pair
    (`pair_refused`: one missing, one with no generation, or two generations) or a kept file's
    bytes have another digest than kept.tsv records."""
    if migrated(state, 'table'):
        print(migrated(state, 'table'))
        return 1
    if (why := pair_refused(state)):
        print(f'table: {why}; run `safe_sweep.py keep` again; {SWEEP} not written')
        return 1
    fns = universe_rows(UNIVERSE.read_text())
    order_rows = read_tsv(state / 'order.tsv')
    compiled = read_tsv(state / 'compile.tsv')
    logs = {}
    for c in compiled:
        lf = out_dir(state, c) / 'compile.log'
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
        return digest_of(files / f)
    try:
        text = table(fns, where_in(src, fns), order_rows, compiled, read_tsv(state / 'kept.tsv'),
                     read_tsv(state / 'attempts.tsv'), rev, logs, header, now, theorems, ran,
                     read_tsv(state / 'ambiguous.tsv'))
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


def attempt_rows(text: str) -> list[str]:
    """The rows of an attempts.tsv text or of a shard's (`file, sha256, kernel, revision, outcome,
    reason`) after its header: the complete lines (each up to a line break: a worker writes each
    row as its attempt completes, so the shard of a worker ended mid-row ends in a part of one)
    with six columns (the older formats, five columns with no kernel and three, are dropped)."""
    return [l for l in text.split('\n')[1:-1] if len(l.split('\t')) == 6]


def merge_attempts(old: str, parts: list[str]) -> str:
    """attempts.tsv's text after a sharded attempt step: the header, the rows of `old` (the file
    before the step) that no row of `parts` (the shards' new rows, each file's text with its
    header) has at the same digest, kernel and revision, then the new rows in shard order; each
    text's rows by `attempt_rows`."""
    head = 'file\tsha256\tkernel\trevision\toutcome\treason\n'
    new = [l for p in parts for l in attempt_rows(p)]
    keys = {tuple(l.split('\t')[1:4]) for l in new}
    kept = [l for l in attempt_rows(old) if tuple(l.split('\t')[1:4]) not in keys]
    return head + ''.join(l + '\n' for l in kept + new)


def unattempted(kept: str, attempts: str, rev: str) -> list[str]:
    """The kept rows an attempt run at checker revision `rev` attempts: the lines of `kept`
    (kept.tsv's text; its header and `#` lines skipped) whose digest and kernel (`sha256`,
    `kernel`) have no row of `attempts` (attempts.tsv's text, `attempt_rows`) at `rev`, in order:
    a row that has one is reused, its file read by no worker."""
    lines = kept.split('\n')
    head = lines[0].split('\t')
    done = {tuple(l.split('\t')[1:4]) for l in attempt_rows(attempts)}
    return [l for l in lines[1:] if l and not l.startswith('#')
            and ((r := dict(zip(head, l.split('\t')))).get('sha256'), r.get('kernel'), rev)
            not in done]


# the attempt step's worker, before its arguments `<state> <files> <revision> <i>/<k>`
ATTEMPT = ['lake', 'env', 'lean', '--run', 'scripts/SafeSweep.lean']


def run_dir(state: pathlib.Path, kept: str) -> pathlib.Path:
    """A new directory of one attempt run, made under the run's writer lock:
    <state>/attempt_runs/<UTC time>.<pid>.<n>, `n` the first number whose directory `mkdir`
    makes (so no earlier run's, even one of this process in the same second), holding the run's
    kept.tsv (`kept`, its text: the rows the run attempts) and a copy of <state>/attempts.tsv
    (when there is one): the `<state>` of the run's workers, which write their shards and logs
    there and nowhere else."""
    stamp = time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())
    n = 0
    while True:
        d = state / 'attempt_runs' / f'{stamp}.{os.getpid()}.{n}'
        try:
            d.mkdir(parents=True)
            break
        except FileExistsError:
            n += 1
    (d / 'kept.tsv').write_text(kept)
    if (state / 'attempts.tsv').exists():
        shutil.copyfile(state / 'attempts.tsv', d / 'attempts.tsv')
    return d


@one_writer('attempt')
def cmd_attempt(state: pathlib.Path, files: pathlib.Path, workers: int) -> int:
    """The attempt step: hashes every kept file (<state>/kept.tsv's rows, their bytes under
    `files`) and, when each has the digest its row records (`stale`, else it names the files,
    starts nothing and returns 1), attempts in a directory of the run's own (`run_dir`, made after
    the lock is taken) the kept rows with no row of attempts.tsv at their digest, kernel and
    revision (`unattempted`: the run's kept.tsv holds those alone, so the workers read and hash no
    other file), in `min(workers, rows)` (`workers` 1 to 8) fresh processes: each `ATTEMPT <run>
    <files> <revision> <i>/<k>` (`lake env lean --run scripts/SafeSweep.lean`) under
    `/usr/bin/time -v`, in a session of its own, its log `<run>/attempt.<i>.log`, all started
    before any of them loads the checker (this process loads nothing large and starts no other);
    then their rows, `<run>/attempts.<i>.tsv` (a missing one none), merged with the run's copy of
    attempts.tsv (`merge_attempts`, each shard's complete lines) into <state>/attempts.tsv
    (through `attempts.tsv.new`), and the run recorded in <state>/runs.tsv (`revision, tree,
    attempts, workers, seconds`; `ran_at`). With no row to attempt it starts no worker and records
    a run of 0 attempts. So the merge reads only its own run's shards: a worker of an earlier run,
    one whose parent was killed, writes into that run's directory, which no later run reads. The
    SIGTERM handler only records the signal (`Stop`); the step looks each second while its workers
    run and once more after the last of them exits. On a SIGTERM up to then it ends every worker's
    session (`end_session`: each process group of it, SIGTERM then SIGKILL, the worker reaped), as
    it does after the workers exit, for a process one left behind, and then merges and records as
    above the rows its workers completed, and returns 143: so a run a SIGTERM stops keeps its
    finished attempts, and the next run attempts the rest. A SIGTERM after that look, up to the
    handler's restore, is recorded too and changes nothing but the exit, 143. On an exception
    while it starts or waits for its workers it ends their sessions and raises; when a worker
    exits other than 0 with no SIGTERM recorded it returns 1; in either case attempts.tsv is
    unchanged and no run recorded. Every run's directory is kept (its logs are the run's
    evidence). Prints each worker's exit, seconds and peak RSS, and the counts with the revision
    and the tree."""
    if not 1 <= workers <= 8:
        print('attempt: --workers must be 1 to 8')
        return 2
    kept = state / 'kept.tsv'
    if not kept.exists():
        print(f'attempt: {kept} is missing; run `safe_sweep.py keep` first')
        return 1
    text = kept.read_text()
    if (bad := stale(read_tsv_text(text), lambda f: digest_of(files / f))):
        print('\n'.join(bad) + '\nattempt: kept.tsv is stale: run `safe_sweep.py keep` again; '
              'attempts.tsv unchanged')
        return 1
    rev, here = revision(ROOT), tree(ROOT)
    start = time.time()
    att = state / 'attempts.tsv'
    todo = unattempted(text, att.read_text() if att.exists() else '', rev)
    k = min(workers, len(todo))
    run = run_dir(state, text.split('\n')[0] + '\n' + ''.join(l + '\n' for l in todo))
    procs = []
    SIGTERMS.clear()
    before = signal.signal(signal.SIGTERM, lambda signum, frame: SIGTERMS.append(signum))
    try:
        try:
            for i in range(k):
                stopped()
                log = open(run / f'attempt.{i}.log', 'w')
                try:
                    procs.append((subprocess.Popen(
                        ['/usr/bin/time', '-v'] + ATTEMPT + [str(run), str(files), rev, f'{i}/{k}'],
                        cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, start_new_session=True),
                        log))
                except BaseException:
                    log.close()
                    raise
            for p, _ in procs:
                while True:
                    stopped()
                    try:
                        p.wait(timeout=1)
                        break
                    except subprocess.TimeoutExpired:
                        pass
            stopped()
        except Stop:
            pass
        finally:
            for p, log in procs:
                end_session(p)
                log.close()
        failed = 0
        for i, (p, log) in enumerate(procs):
            out = (run / f'attempt.{i}.log').read_text(errors='replace')
            rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', out)
            wall = re.search(r'Elapsed \(wall clock\) time \(h:mm:ss or m:ss\): (\S+)', out)
            print(f'worker {i}/{k}: exit {p.returncode}, {wall.group(1) if wall else "?"}, '
                  f'peak RSS {rss.group(1) if rss else "?"} kB')
            failed += p.returncode != 0
        if failed and not SIGTERMS:
            print(f'attempt: {failed} workers failed; attempts.tsv unchanged (logs in {run})')
            return 1
        old = run / 'attempts.tsv'
        shards = [run / f'attempts.{i}.tsv' for i in range(k)]
        parts = [s.read_text() if s.exists() else '' for s in shards]
        (state / 'attempts.tsv.new').write_text(
            merge_attempts(old.read_text() if old.exists() else '', parts))
        os.replace(state / 'attempts.tsv.new', state / 'attempts.tsv')
        new = sum(len(attempt_rows(p)) for p in parts)
        secs = time.time() - start
        runs = state / 'runs.tsv'
        if not runs.exists():
            runs.write_text('revision\ttree\tattempts\tworkers\tseconds\n')
        with open(runs, 'a') as f:
            f.write(f'{rev}\t{here}\t{new}\t{k}\t{secs:.0f}\n')
    finally:
        signal.signal(signal.SIGTERM, before)
    said = (f'at checker revision {rev}, tree {here}: {new} attempts in {k} workers, '
            f'{len(read_tsv_text(text)) - len(todo)} kept rows reused, {secs:.0f} s (logs in '
            f'{run})')
    if SIGTERMS:
        print(f'attempt: SIGTERM; its {k} workers ended; {said}')
        return 143
    print(said)
    return 0


def main(argv: list[str]) -> int:
    a = argv[1:]
    if a == ['--self-test']:
        # the self-test's module imports this one by name; run as a script, this one is
        # `__main__`, so it is registered under its name too (one copy of the steps' globals)
        sys.modules.setdefault('safe_sweep', sys.modules[__name__])
        import safe_sweep_test
        return safe_sweep_test.self_test()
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
    if a[:1] == ['versions'] and len(a) == 2:
        return cmd_versions(pathlib.Path(a[1]))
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
