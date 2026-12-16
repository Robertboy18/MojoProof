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
      `bound_names`), an overload when none binds the call's arguments by their count and keywords
      or one's signature is not read (`Graph.choose`), a name from a package outside the trees, the
      standard library's among them) is counted and never followed, while a call that two or more
      overloads bind (the arguments' types are not read) is followed to each of them, so a file can
      launch a function the graph does not see it reach, a reach through such a call may be one
      the compile never takes, and a reach is a chain in the source, not a specialization the
      compile emits (the compiled IR stays the evidence: `keep` reads it). Writes <state>/order.tsv
      (`rank, path, bytes, arch, launches, reaches, own`: the target
      each file is compiled for (`arch_of`), the universe functions it launches by name, and those
      it reaches, `name@path[:line|:-][?]<wrapper[>#k]`, the wrapper the first function of
      another file on the chain, `path:name[:line]`, or `-`, each wrapper its own entry, then
      after `>#k` the chain `k`, the other files than the test's and the wrapper's holding a
      function on the chains through it to a launch of the node (`Graph.walk`), each distinct
      chain written once, in a `# chain<TAB>k<TAB>file>file...` line after the rows
      (`order_cells`; `reach_cells` reads them back); `:line` the line of
      universe.tsv's definition reached, when the node's definition is one of the name's at that
      path, `:-` when it is none of them (another
      function of the name there, never evidence of a universe definition), `?` when every chain to
      it has a call that two or more overloads bind, a may-edge: `reached`, `reach_entries`; `own`
      the file's own functions of universe names it launches, `name:line:offset[?]`, the line and
      offset of the definition (`-:-` for a name the file defines twice or more) and `?` when no
      chain to it is of sure edges only, `Graph.own_launches`; its third
      line the format line, `order_line`, with universe.tsv's commit and the revision of the
      order step's code that wrote the graph, `producer` (sweep_order.py, which decides the rows,
      sweep_graph.py, sweep_credit.py and the modules of scripts/ they import): `keep`, `table`
      and `witness` refuse an order.tsv with
      none, of another format (every earlier one, which records no such revision), of another
      producer revision or of another universe.tsv, saying what to run, `format_refused`,
      `order_refused`; written nothing when universe.tsv names no commit), through a
      temporary file renamed onto it, after moving the output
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
      `taskset -c <cores>` and `/usr/bin/time -v`, in a session of its own and in the compile's
      environment (`compile_env`: no `PYTHON` variable but two that make the launcher's
      interpreter read and write no bytecode cache); a compile that fails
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
      `table`) reads a row's own directory (`out_dir`). Each attempt compiles a read-only copy of
      the test and the files its imports can name, the inputs hashed before and after it, and a
      change refuses the compile (no row; the step exits 1); its directory holds its record,
      `compile.deps` (sweep_deps.py's docstring: the bytes compiled, every file the test's
      imports can name, the compiler's packages and files, the launcher `$MOJO` resolves to with
      its interpreter and entry modules, the source copy mojoc.sh compiled, the IR files it
      emitted, all by digest), which `keep` and `table` take again and compare
      (`compiles_changed`, `deps_changed`). A built file whose record they would refuse
      (`unverified`: none, an earlier format, no toolchain, a launcher not read, no source copy,
      inputs or IR files that moved), and a failed one whose
      record of this format has inputs that moved, is compiled again as a file with no rows; a
      built one's new record compares its IR files with the old compile's (`reproduction`). So after
      any stop, every committed row names an existing directory whose log is that row's: a stop
      before the replace leaves the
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
      followed by `_`, the longest such name, unless a template of a function of another name,
      `@__name`, reads more of it, by literal characters, than that name's length, `credited`, or
      as many, a tie that credits neither, `tied`; or
      a name the compiler cut short, ending in its hash,
      its module's name and the start of the name of the one function of all those the module's file
      defines that begins so, or the longest name of those functions followed by `_` (the compiler
      cut the name in the function's parameters); or a name a function gives its kernels, `@__name`,
      matched by its template with the most literal characters, `name_templates`; the file read from
      <tree>'s `max/kernels/src` when given, else from <src-root>: `module_defs`) that no function
      of the compiled file explains as well (`keep_credit`: its own functions, `local_defs`, weighed
      against the library's by the characters each rule reads, `explains`; a file at the library
      function's path is that module), of a built attempt's row (`built`, its host file and listed
      per-kernel files there), one file per digest (the first in compile order), and writes
      <state>/kept.tsv (`file, source, function, kernel, sha256, arch, path, line`, `KEPT_COLS`:
      `line` the line of the definition keep credits it to, `def_line`: of the definitions of
      the name in the file at the path whose templates match the kernel best (a universe
      definition or not: a template two definitions share is no identity), else of its universe
      definitions there, the one, else the one the file reaches at its line through must-edges
      only, else none and a row per definition, `SAME_NAME_DEF` (`OFF_NAMED` when the one is no
      universe definition); `path`
      the source path of the universe function keep matched, `credited`: the one a template or a cut
      name matched, the one function of the longest name when the compiled file reaches it or
      imports it, or of two or more the one the compiled file imports by that name (or imports the
      module of, whole) unless order.tsv's `reaches` says the file reaches that name at other paths
      only, else the one `reaches` says the file reaches, `kept_path`; the only place it is
      decided), and <state>/ambiguous.tsv (`file, source, function, path, kernel, why, line`): for
      an emitted kernel credited to no function, a row per universe definition it may be (`line`
      universe.tsv's, `-` with function `-`), with the reason
      (`why`): two or more functions match its cut name, or their templates its name, alike
      (`ALIKE`, `ambiguous`), a function of the compiled file explains it as well under another name
      (`LOCAL`) or under the very name while the file reaches that name through must-edges only
      at none or two or more of the library's paths in the call graph (`SAME_NAME`; a reach through
      a may-edge is no evidence that the file runs the library's) or while the file launches its
      own function of the name too (`OWN_TOO`, order.tsv's `own`: its own `f_...` and the
      library's are alike), the file reaches the name at the path only at a function that is no
      universe definition and no one universe definition's template there names the kernel (a
      template another definition shares names none) (`OFF_DEF`, an entry `:-`, `named_by`),
      the one template that names it best is of a definition there that is no universe
      definition (`OFF_NAMED`), the file neither reaches nor
      imports the one function its name alone names (`UNREACHED`), the imports and the reaches name
      apart (`CONFLICT`) or do not decide among (`UNDECIDED`) the paths of its name's functions, or
      nothing tells apart the two or more definitions of its function's name in one file, their
      templates alike or none (`SAME_NAME_DEF`), the
      kernel kept nowhere; and a row with function and path `-` (`NO_MATCH`) for each emitted kernel
      no rule credits to a function nor names two or more functions for, and that no function of the
      compiled file explains: a kernel credited to no function; it and `table` read each row's own
      directory (`out_dir`) and refuse a state of an earlier layout or columns (`migrated`), an
      order.tsv `order_refused` refuses, a missing compile table, an order.tsv with no `# read`
      line, a built file whose compile read other bytes than order.tsv's or records none
      (`compiled_changed`) and one whose record `snapshot_changed` refuses (none, an earlier
      format, no toolchain, a module the test imports changed while the test did not, the
      compiler moved, IR files not the bytes recorded), naming the file: compile it again
      (`compiles_changed`); `table` refuses too a kept row whose source has no built compile or
      whose bytes are no IR file of its record (`deps_changed`). The two
      are one generation: both are written to temporary names (`kept.tsv.new`, `ambiguous.tsv.new`),
      each with the second line `# generation <id>` (and universe.tsv's commit), the id the digest
      of both files' rows, then
      renamed onto their names, kept.tsv first; `table` reads them only when both name one id
      (`pair_refused`), so a keep stopped between the two renames leaves a pair `table` refuses, and
      one stopped before them leaves the earlier pair; a pair with no generation (written before
      generations) is refused too, until the keep step runs again. Only `table` reads both; the
      attempt step and `corpus` read kept.tsv alone (its rename is atomic), skipping the `#` line.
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
      complete lines, cut in bytes after the last line break, `shard_text`), exit 143, so the next
      run attempts only the rest, but not the shard of a worker it last saw ended by a failure of
      its own (an exit status other than 0, not a signal's: a stale input among them,
      `own_failure`), nor a missing shard, each with a line saying so; then each kept row it
      attempted with no attempt at its digest, kernel and revision in the merged attempts.tsv
      counted on a line of its worker's, and on a normal end with one, exit 3 (`INCOMPLETE`: a
      missing shard or a shard short of a row; 0 only when every row it attempted has its
      attempt); on an exception, or a worker's failure, it publishes nothing; it ends every
      worker's session before the lock is released; every run's directory is kept; prints each
      worker's exit, time and peak RSS, and the count with the revision and the tree. One such
      job runs under tools/mbuild.sh at a 24G cap with 6 workers (each holds the checker's
      modules, 3.3 to 3.4 GB at peak).
  safe_sweep.py witness <src-root> <state> [--lib <tree>] [--limit <s>] [--wrap <command>]
                [--max-threads <n>]
      the witness step (scripts/sweep_witness.py, its docstring the design), run in a new process
      from a read-only snapshot of its code (`witness_entry`: the reader, the process's program
      sweep_run.py, the modules they import and SafeSweep.lean; the reader revision recorded is
      the snapshot's), on a state whose compile
      evidence `deps_changed` accepts (as keep and table; else refused, nothing checked) and whose
      <tree> holds the pinned library's device_context.mojo and device_buffer.mojo at their digests
      (under max/mojo/max/_driver/max_license/device_context_dispatch/; the conventions of the
      pinned DeviceContext's and DeviceBuffer's methods are read from them) and the two modules that
      re-export them, max/mojo/max/gpu/host/__init__.mojo and device_context.mojo, at theirs (else
      refused, nothing checked): for each kept row whose attempt at the current revision stops at
      `the mode applies`, the enqueue call its test reaches, read from the source (<src-root>, a library
      path from <tree>; each file only when its bytes are the ones <state>/order.tsv's `# read`
      lines record), into <state>/witness.tsv, the value it cannot evaluate named (`unresolved: …`);
      the theorems of the resolved ones (`lake env lean --run scripts/SafeSweep.lean --theorems`,
      kept in <state>/theorems/ by digest, each ending in its completion record); each checked by
      `lake env lean` through <command> (its `{n}` the theorem's digest and a nonce, a new log path
      per check; its last word the log the wrapper writes; tools/mbuild.sh on the box) at most <s>
      seconds (default 600), a launch of more than <n> threads not checked (`not checked: N threads,
      above the cutoff`); <state>/proofs.tsv, which `table` applies (`proved` only by a
      checked theorem whose check printed its completion record, while the witness reader, the kept
      row, its file, its sources, its witness, its import closure and the files Lean's loader reads
      for the closure's modules are the ones it was checked at, the modules built from their sources
      before the check). It holds the writer lock.
  safe_sweep.py search <state> <files> --workers <k> [--limit <s>]
      the search step (scripts/sweep_search.py, its docstring the design): for each kept row
      whose attempt at the current revision stops at `the mode applies` or at the walk mode
      applying, a witness searched from the kernel's IR (one block of one thread, the arguments
      from the parameter types, no test read: SafeSweep.lean's `--search`, in k fresh
      processes, one whose shard gains no row for <s> seconds ended, its row over the limit, and
      started again after it), its theorem written under <state>/search/, each theorem checked
      by `lake env lean` at most <s> seconds (default 600), k at a time, and
      <state>/searched.tsv written,
      which `table` applies to the rows proofs.tsv leaves unproved (`proved` only by a check
      that printed the file's completion record, while the file and its kept file's copy hash as
      recorded). It holds the writer lock.
  safe_sweep.py table <src-root> <state> <modular-commit> <nightly> <round> [--files <dir>]
      writes roadmap/kernels/sweep.tsv (`table`) from order.tsv, compile.tsv, kept.tsv,
      ambiguous.tsv (refused, nothing written, when the two are not one keep step's pair:
      `pair_refused`, or are of a keep step at another universe.tsv, `kept_refused`; so too when
      universe.tsv's commit does not begin with <modular-commit>, the sweep's source, and for an
      order.tsv `order_refused` refuses) and attempts.tsv, each kept file by its attempt at its
      digest, its kernel and
      the current revision (with proofs.tsv's outcomes, then searched.tsv's on the rows left
      unproved), after hashing each kept file under <dir> (default <state>/kept): when
      one's bytes have another digest than kept.tsv records, it names the files, writes nothing and
      exits 1; each universe definition keyed by (source path, name, line), universe.tsv's rows
      (`universe_rows`, 477 at its commit, two definitions of one name in one file two): a kept file
      is at its kept.tsv row's `path` and `line` (refused, nothing written, when a row has no path,
      `pathless`, or no line, `lineless`), a test file's launch of a name at the path of the
      function `fn_path` resolves from the file's imports under <src-root>, a launch of the
      definitions there its own functions launch (order.tsv's `reaches` entries through no wrapper,
      by line, `launching`; of none for an entry `:-` alone), of each of them when no entry tells
      one (its reason says so, `LAUNCH_ALIKE`, and the header counts them); sweep.tsv's columns are
      `SWEEP_COLS`, `line` after `path`; its header names the tree the table is written at (`tree`),
      the files compiled in all and by the last compile run (`compiled_counts`), and says what its
      rows count (`counts`): the rows, the kept files' rows attempted at the current checker
      revision and the trees the attempt step made those attempts at (runs.tsv, `ran_at`), by
      outcome, the rest, and the rows its `theorem` column annotates, the theorems supplied for each
      digest (`supplied`), read from roadmap/llvm-ir/.
  safe_sweep.py --self-test
      exits 1 unless `universe_fn`, `ambiguous`, `module_defs`, `name_templates` (a name a function
      gives its kernels; a placeholder's string literals read whole, a placeholder giving no text),
      `keep_credit` (a tie with the file's own function credited only on a must-edge, never when
      the file launches its own function of the name too), `def_line`, `order_refused`, `producer`
      (over sweep_order.py's decisions),
      `Graph.own_launches`,
      `arch_of`, `retry_arch`, `amd_only`, `launch_sites`, `file_defs`, `bound_names`, `def_scopes`,
      `order` (its launches by name, `file_launches`), `universe_rows` (two definitions of one name
      in one file two rows), `fn_path`, `table` (with ambiguous.tsv's rows), `counts`, `ran_at`,
      `supplied`, `merge_attempts`, `revision`, the call graph (`reached`, an alias in its owning
      scope, a launch's nearest binding and an alias's target read in the alias's scope among them,
      a struct's or trait's member read only through its type, an alias whose target is one of its
      own parameters not followed, a launch of a function nested in the scope that binds its name
      followed, a nested function's launches reached only through a call, a launch or a mention of
      it, the same reading as `order`'s, the line of the definition reached, `:-` for none of the
      universe's and a may-edge's `?`,
      a call through the file's alias of a parametric struct, `reach_entries`, `parse_reached`),
      `publish`, `migrate`, `migrated`, `linked_out`,
      `compile_cmd`, `compiled_counts`, `cmd_compile` (a migrated built row whose host file is
      missing compiled again), `statuses`, `versions` (a file whose log, or a built row's host file
      or listed per-kernel file, is missing or empty left out), the writer lock (a second step
      refused while a compile holds the state), `cmd_attempt` (a fake worker: the shard a killed
      run's worker writes after a later run took the lock is not merged; a SIGTERM and an exception
      end the workers' sessions; a SIGTERM after the last wait exits 143 with the completed rows
      merged, a row cut by the kill not; a SIGTERM after a worker exited reporting a stale input:
      that worker's rows not merged, the killed worker's complete ones merged; a missing shard
      skipped with its line, its rows counted, exit 3, and so a shard short of a row; every shard
      complete, exit 0; a SIGTERM with a shard missing, 143; a shard cut inside a two-byte
      character: its complete rows merged; a stale kept file refused before any worker starts; the
      run's kept.tsv holds only the rows with no attempt at their digest, kernel and revision; a
      rerun with every row reused starts no worker), `unattempted`, `cmd_table`'s refusal of a state
      with no ambiguous.tsv, of a pair of two generations or none, of a kept row with no path or
      no line, of a universe.tsv of another revision and of a kept.tsv of another universe.tsv,
      `table`'s launches by definition, `cmd_keep` and `cmd_table`'s refusal of an order.tsv with
      no format line or of another universe.tsv, and `cmd_keep` (a reach of a function that is no
      universe definition, a file launching its own function of the name too, its ambiguous.tsv,
      a kernel credited by its function's `@__name`, a template of another name reading more of
      the name than the universe name it begins with, the
      path of the function it matched under each rule, two definitions of one name in one file told
      apart by their templates or a must-reach of one, else a row of each, the table's rows by line,
      its pair's generation, a stop between its writes and between its renames; `cmd_corpus`'s
      refusal of the kept bytes a keep stopped before its renames left under the earlier kept.tsv; a
      fake mojoc.sh: its child ended at the budget's end and on a SIGTERM, at its start, within 30
      s, between two attempts and as the last one ends, its leftover process ended, retries, a
      resume, the file compiled again first, rows replaced only at a commit, a kill at each point of
      a commit, a SIGTERM inside the last one and inside the run record's write, mojo's status, the
      kernels of a built attempt only) give the expected results on the cases that `self_test`
      lists, and unless it runs at least `FLOOR` checks (a check removed or skipped fails it); it
      prints `self-test: N checks run, M failed`. `self_test` and `FLOOR` are in
      scripts/safe_sweep_test.py, which this flag imports and runs (as does `python3
      scripts/safe_sweep_test.py`); the checks it runs are in scripts/sweep_test_keep.py,
      sweep_test_compile.py, sweep_test_order.py and sweep_test_table.py.

The outcome of a (universe function, its path and line, file, specialization, digest) row of
sweep.tsv is the sweep's own, one of: `importer refusal` (the importer's message), `automation
failure` (where the automation stopped), `counterexample` (a race, an out-of-bounds access, a
deadlock or a nontermination the checker found), and for a file with no kept specialization of that
function `not compiled` (the round's budget ended before it, the target is not NVIDIA by the file's
path or by the first constraint its compile log at an NVIDIA target notes (`amd_only`), the file
built and emitted no specialization of it or one whose cut name may be of it or of another function
of its module, or that keep credits to no function for another reason (ambiguous.tsv's row: the
reason gives its why, `the file neither reaches nor imports the one function of its name` for an
unreached one, `two or more functions match its name alike` for a tie, and the rest of keep's:
`keep_credit`) or kernels no function explains (the reason gives their count), it failed at an older
target than its constraint names and its compile at that target is pending, or its compile timed
out, was killed or left no status line: `OWN_EXIT`), `the file does not build` (the compile's first
error line); a universe function that no compiled file specializes gets one row with `no test
launches it` when no listed file launches it by name, else the outcome of those files; the row's
reason says whether a listed file reaches it in the call graph and, if so, the most advanced status
of those files (`unlaunched`: no listed file reaches it; they built and emitted a specialization
keep credits to no function, with ambiguous.tsv's whys; they built and emitted kernels credited to
no function; they built and emitted no kernel keep could credit to it or leave uncredited; they did
not build; they failed at an older target than their constraint names; they were not compiled), with
the first few and their wrappers. The call graph orders the files and gives that reason only: no row
is an outcome of a kept file because of it. The attempt proves nothing: a row is `proved` only by
the witness step's theorem, checked by Lean at the row's revision while its file, the sources its
witness was read from, the witness and the theorem's import closure are at the digests proofs.tsv
records (scripts/sweep_witness.py). Its last column, `theorem`,
is apart: the theorems a test module supplies for the row's digest (`supplied`: a spec-free theorem,
`Kernel.Safe` or `mojo_safe`'s `n.apart`, with a witness that has the address check, bound to the
file by the built environment), or `-`; a supplied theorem never changes the outcome, and an outcome
never hides a theorem.
"""
import collections
import contextlib
import fcntl
import functools
import hashlib
import inspect
import io
import json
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
# keep's crediting rules (`universe_rows`, `fn_path`, `universe_fn`, `credited`, `keep_credit`,
# `ambiguous`, `name_templates`, `module_defs` and the rest that the docstring cites) are in
# sweep_credit.py; every name of it is read here as this module's
from sweep_credit import *  # noqa: E402,F403  (keep's crediting rules)
import sweep_witness  # noqa: E402  (the witness step, its theorems and proofs.tsv)
import sweep_search  # noqa: E402  (the search step, its theorems and searched.tsv)
# the state's files and a compile's command, process and log; every name of each is read here
# as this module's
from sweep_files import *  # noqa: E402,F403  (the state's files)
from sweep_proc import *  # noqa: E402,F403  (a compile's target, command, process and log)
from sweep_deps import *  # noqa: E402,F403  (a compile's record and its checks)
# the order step's decisions (`DIRS`, `order_table`), which its code revision covers
from sweep_order import *  # noqa: E402,F403  (the order step's rows)

ROOT = pathlib.Path(__file__).resolve().parent.parent
UNIVERSE = ROOT / 'roadmap' / 'kernels' / 'universe.tsv'
SWEEP = ROOT / 'roadmap' / 'kernels' / 'sweep.tsv'
MIN_AVAIL_GB = 400
MAX_BUSY = 75.0
OWN_EXIT = {'124': 'the compile timed out (exit 124, mojoc.sh\'s 900 s timeout)',
            '137': 'the compile was killed (exit 137, as at the memory cap)',
            '-': 'no status line (the compile log has no `mojoc.sh: mojo exit` line)'}
OUTCOMES = ['proved', 'importer refusal', 'automation failure', 'counterexample', 'not compiled',
            'no test launches it', 'the file does not build']


def revision(root: pathlib.Path, script: str = 'scripts/SafeSweep.lean') -> str:
    """The checker revision the attempt runs at: the first 16 hexadecimal digits of the SHA-256
    digest of the lines `path<TAB>sha256(file)` (sorted by path, each ending in a line break) of
    `script`, of the source of every module it imports, transitively (`sweep_witness.imports`:
    `import A.B` at a line's start, or inside a string literal, as the header of the theorem files
    the script writes, which import modules the script itself does not; each followed to the file
    Lake builds it from, a package's module included and the toolchain's not: the importer, the
    block checker, the spec-free mode and the witness's memory, with everything they import), and
    of `lean-toolchain` and `lake-manifest.json` (the Lean release and the dependencies' commits). A digest of the sources, not a commit: a change
    to any of those files, committed or not, is a new revision."""
    mods = sweep_witness.imports(root, pathlib.Path(script))
    return sweep_witness.digest_files(root, {script} | mods)[:16]


def reader_snapshot(root: pathlib.Path, to: pathlib.Path) -> pathlib.Path:
    """Copies the witness step's code under `root` into the new directory `to`, then makes every
    file and directory of it read-only: the reader's manifest (`sweep_witness.manifest`:
    scripts/sweep_run.py (the process's program, `WITNESS_RUN`), sweep_witness.py, sweep_scope.py,
    sweep_deps.py (the compile evidence's check the step calls), sweep_files.py, sweep_graph.py,
    sweep_credit.py and sweep_proofs.py, the repository modules they import, transitively, read
    from the bytes copied, scripts/SafeSweep.lean (the theorems' generator) and the pins), each
    file's bytes read once; the reader revision the step records is the digest of the same
    manifest read from the snapshot's bytes (`sweep_witness.reader`). Returns `to`."""
    to.mkdir()
    sweep_witness.manifest(root, to)
    for f in sorted(to.rglob('*'), key=lambda x: -len(x.parts)) + [to]:
        f.chmod(0o555 if f.is_dir() else 0o444)
    return to


# the program of the witness step's process, one of the reader's files (sweep_run.py's
# docstring): run from the snapshot, so the reader revision covers it
WITNESS_RUN = 'scripts/sweep_run.py'
# its interpreter's flags: isolated (no environment variable, no user site, no script directory on
# the path), no bytecode written, and no site initialization (`-S`: no `.pth` file or
# `sitecustomize` of the interpreter's or a virtual environment's site-packages runs, so none
# imports a module of the reader's name before the snapshot's path is inserted)
WITNESS_FLAGS = ('-I', '-B', '-S')


def witness_entry(state: pathlib.Path, src: pathlib.Path, lib: pathlib.Path | None, limit: float,
                  wrap: str | None, max_threads: int | None, root: pathlib.Path = ROOT,
                  python: str | None = None) -> int:
    """The witness command: the checker revision (`revision` of `root`), then a read-only snapshot
    of the step's code (`reader_snapshot`, in a new temporary directory), then the step
    (`sweep_witness.cmd_witness`, with `sweep_deps.deps_changed`) run in a new Python process
    (`python`, by default this one's interpreter, with `WITNESS_FLAGS`, on the snapshot's
    `WITNESS_RUN`, scripts/sweep_run.py: a file of the reader's manifest) that imports the reader
    from the snapshot, refuses the step when a module of the reader it holds is another file
    (`sweep_proofs.foreign`), and runs the generator from it, so the reader revision proofs.tsv
    records is that of the bytes the process runs; its output passed on line by line, its exit
    returned; the snapshot removed after it, the process killed when the entry ends first."""
    rev = revision(root)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix='witness-code-'))
    p = None
    try:
        code = reader_snapshot(root, tmp / 'code')
        a = {'state': str(state), 'src': str(src), 'lib': None if lib is None else str(lib),
             'prefix': LIB, 'rev': rev, 'root': str(root), 'limit': limit, 'wrap': wrap,
             'max_threads': max_threads, 'code': str(code)}
        p = subprocess.Popen([python or sys.executable, *WITNESS_FLAGS, str(code / WITNESS_RUN),
                              json.dumps(a)], cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            print(line, end='', flush=True)
        return p.wait()
    finally:
        if p is not None and p.poll() is None:
            p.kill()
            p.wait()
        for f in [tmp] + list(tmp.rglob('*')):
            if f.is_dir():
                f.chmod(0o755)
        shutil.rmtree(tmp)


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
    """Writes <state>/order.tsv, the lines `order_table(src, lib, UNIVERSE, arch_of)` gives
    (sweep_order.py: the test files under its `DIRS`, the rows in `order`'s order, the `reaches`
    column from the call graph `Graph(src, lib)`, each distinct chain once in a `# chain` line,
    `order_cells`, `CHAIN_LINE`, then one `# read` line, `READ_LINE`, per file it read, with the
    SHA-256 of the bytes it read and the file's absolute name: the test files, every file the
    call graph read or looked for, `-` for one it found absent, and every module file of the
    universe, which `keep` reads), after moving the output directories of the earlier layout to
    their sources' keys with the ranks of the order.tsv it replaces (`migrate`; when that cannot
    be done, it writes nothing and returns 1), through a temporary file renamed onto it, and prints
    the graph's size (its unresolved calls by each kind, `UNRESOLVED`). Its format line records
    universe.tsv's commit and the order step's code revision (`order_line`, `producer`, whose
    files hold every decision of the rows: keep, table and the witness step refuse an order.tsv of
    another, `format_refused`); this function only reads the arguments, writes the lines and
    prints the counts. Writes nothing and returns 1 for a state whose `out` is a link, a
    universe.tsv that names no commit, or a file whose bytes two reads found different (changed
    while order ran). `keep` and `table` refuse the order.tsv when one of the files read is not
    at its digest now (`sources_changed`)."""
    if linked_out(state):
        print(f'order: {linked_out(state)}; order.tsv not written')
        return 1
    made = order_table(src, lib, UNIVERSE, arch_of)
    if isinstance(made, str):
        print(f'order: {made}; order.tsv not written')
        return 1
    state.mkdir(parents=True, exist_ok=True)
    if publish(state, '\n'.join(made.rows + made.chains + made.reads) + '\n') is None:
        return 1
    g, files, read, chains, reads = made.graph, made.files, made.read, made.chains, made.reads
    cols = [l.split('\t') for l in made.rows[3:]]
    loaded = [f for f, t in g.texts.items() if t is not None]
    print(f'{len(files)} files, {sum(c[4] != "-" for c in cols)} launch a universe function by '
          f'name, {sum(c[5] != "-" for c in cols)} reach one in the call graph '
          f'({sum(c[5] != "-" and c[4] == "-" for c in cols)} of them name none in an '
          f'enqueue_function); the graph: {len(loaded)} files read '
          f'({sum(f.startswith(LIB + "/") for f in loaded)} under {LIB}), '
          f'{sum(len(g.nodes[f]) for f in loaded)} functions, {len(g.edges)} of them reached, '
          f'{g.resolved + sum(g.unresolved.values())} calls in those, {g.resolved} resolved '
          f'({g.alike} of them to each of two or more overloads that bind their arguments), '
          f'{sum(g.unresolved.values())} unresolved ('
          + ', '.join(f'{k} {g.unresolved[k]}' for k in UNRESOLVED + sorted(
              set(g.unresolved) - set(UNRESOLVED))) + '), '
          f'{sum(len(l) for _, l in g.edges.values())} launches resolved, '
          f'{g.unfollowed["formal"]} not followed through an alias whose target is one of its '
          f'own parameters (formal), {g.unfollowed["unread"]} through an alias of a value that is '
          f'no whole name (unread); {len(chains)} distinct chains written once; {len(reads)} '
          f'files\' digests recorded ({sum(d == "-" for _, d in read.values())} of them absent)')
    return 0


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
    count of those files). The inputs are immutable (sweep_deps.py's docstring): it refuses
    (`Refused`, `out` removed) a `$MOJO` `mojo_refused` refuses (a relative path, or one that is
    not its venv's `bin/mojo`), a toolchain `toolchain_refused` refuses (`$MOJO` unset among
    them: `toolchain`, never mojoc.sh's default; a launcher whose program is not read), an
    environment `env_refused` refuses and a `file` that is not a file (a source root without it,
    whose compile would read an empty copy and fail, replacing the file's earlier rows); it hashes
    the inputs (`inputs`: the file, each file its imports can name, the toolchain's lines) before
    the first attempt, copies the file and those files into a read-only directory of the state
    (`copy_inputs`, `compile-inputs.*` beside `out`'s `out/`, removed at the end, `drop_copy`)
    and compiles that copy, its directory the `-I` directory;
    the copy must hash to the inputs, and after each attempt the copy, the files it was copied
    from, the toolchain and the copy of the file mojoc.sh compiled must hash to them still, else
    it refuses (`inputs changed during the compile`, naming the first line that moved). The copy
    of the file mojoc.sh compiled is the one its `cp "$SRC" "$OUT/"` leaves in `out` (mojoc.sh's
    line 9): an attempt that built (mojo's status 0, the per-kernel files there) with no such copy
    is refused (`no source copy`), and one with a copy at another digest than the inputs' `test`
    line is refused as above; a failed attempt may leave none. After each attempt
    `compile.sha256` holds the SHA-256 of the file's read-only copy that mojoc.sh was given
    (`inputs`' `test` line, `-` for no file), the bytes the attempt read (`compiled_changed` reads
    it), and `compile.deps` the attempt's record (`record`: the input lines hashed before, the
    copy's digest as its `source` line, `-` for none, and the attempt's IR files with their digests,
    `ir_digests`; `deps_changed` reads it). Returns None, `out` removed, when the budget ended (at
    `deadline`) during an attempt; on a SIGTERM recorded during an attempt or before a retry
    (`stopped`) it removes `out` and raises `Stop`."""
    tries = []
    site = toolchain()
    copy = None
    try:
        tools = toolchain_lines(site)
        if (why := mojo_refused() or toolchain_refused(tools) or env_refused()):
            raise Refused(f'compile refused: {why}')
        if not file.is_file():
            raise Refused(f'compile refused: {file} is not a file of the source root (a source '
                          'root without the file order.tsv lists)')
        before = inputs(file, tools)
        copy = pathlib.Path(tempfile.mkdtemp(prefix=COPY, dir=out.parents[2]))
        test = copy_inputs(file, copy)
        if (now := inputs(test, tools)) != before:
            raise Refused('inputs changed during the compile (the read-only copy is not the '
                          f'inputs hashed before it: {first_moved(before, now)})')
        while True:
            t0 = time.time()
            code, text = run_compile(compile_cmd(mojoc, out, test, arch, cores),
                                     deadline - t0)
            if code is None:
                shutil.rmtree(out)
                return None
            tools_now = toolchain_lines(site)
            for what, f in (('the read-only copy', test), ('the test tree', file)):
                if (now := inputs(f, tools_now)) != before:
                    raise Refused(f'inputs changed during the compile ({what}: '
                                  f'{first_moved(before, now)})')
            if (d := file_digest(out / file.name)) not in ('-', before[0].rsplit(' ', 1)[1]):
                raise Refused('inputs changed during the compile (the copy mojoc.sh compiled is '
                              f'at digest {d}, the inputs record `{before[0]}`)')
            (out / 'compile.log').write_text(text)
            rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', text)
            status = status_of(text)
            ks = sorted(f.name for f in out.glob('*.nvptx.ll'))
            ok = status == '0' and emitted(out, file.stem, ks)
            if ok and d == '-':
                raise Refused('no source copy (mojoc.sh left no copy of the test in its output '
                              'directory, its `cp "$SRC" "$OUT/"`: the bytes it compiled are not '
                              'known)')
            tries.append((arch, status, ok, round(time.time() - t0, 1),
                          rss.group(1) if rss else '-', ks if ok else []))
            (out / 'compile.sha256').write_text(before[0].rsplit(' ', 1)[1] + '\n')
            (out / SNAPSHOT).write_text(record(before, ir_digests(out), source=d))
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
    except (Stop, Refused):
        shutil.rmtree(out, ignore_errors=True)
        raise
    finally:
        if copy is not None:
            drop_copy(copy)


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
    replaced at its commit), and each whose last compile read other bytes than its file's now
    (`compile.sha256`, `compile_one`; compiled again so), and each whose last compile `unverified`
    does not credit (a built one; a failed one whose record of this format has inputs that moved:
    compiled again so, a built one's new record comparing its IR files with the old compile's,
    `reproduction`), each in order.tsv's order, at its order.tsv target, into a new directory,
    `out/<out_key(path)>/<generation>` (`generation`, `compile_one`), which no committed row names,
    then committed (`commit`): compile.tsv rewritten by one `os.replace`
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
    compiled again at a newer target, its exit: 143 stopped, 1 an error or a compile `compile_one`
    refused, `Refused`, which writes no row of its file) to compile_runs.tsv. It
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
    for d in state.glob(COPY + '*'):
        drop_copy(d)
    removed = collect(state, rows)
    if removed:
        print(f'compile: {removed} entries under {state / "out"} that no row names (a stopped '
              'run\'s) removed', flush=True)

    def last_log(path: str) -> str:
        f = out_dir(state, rows[path][-1]) / 'compile.log'
        return f.read_text(errors='replace') if f.exists() else ''
    lost = {p: miss for p, rs in rows.items() if (miss := lacking(out_dir(state, rs[-1]),
                                                                  required(state, rs)))}
    # files whose last compile read other bytes than the file's now (`compile.sha256`): compiled
    # again as files with no rows, as `lost` ones are
    changed = {p for p, rs in rows.items() if p not in lost
               and (f := out_dir(state, rs[-1]) / 'compile.sha256').is_file()
               and (d := f.read_text().strip()) != '-' and d != file_digest(src / p)}
    # files whose last compile `unverified` does not credit (a built one: no record, an earlier
    # format, no toolchain, inputs or IR files that moved; a failed one: a record of this format
    # whose inputs moved): compiled again as files with no rows, a built one's IR files compared
    # with the new compile's (`reproduction`)
    stale_dirs = {p: out_dir(state, rs[-1]) for p, rs in rows.items()
                  if p not in lost and p not in changed and (built(rs[-1]) or (
                      (f := out_dir(state, rs[-1]) / SNAPSHOT).is_file()
                      and f.read_text().split('\n')[1:2] == [FORMAT]))}
    moved = unverified(src, stale_dirs, failed={p for p in stale_dirs if not built(rows[p][-1])})
    again_paths = {p for p, rs in rows.items() if p not in lost and p not in changed
                   and p not in moved and not final(rs, last_log(p))}
    for p in sorted(moved):
        print(f'compile: {p}: {moved[p]}; compiled again as a file with no rows, its rows '
              'replaced when its new rows are committed', flush=True)
    for p in sorted(changed):
        print(f'compile: {p}: its last compile read other bytes than its file\'s now '
              '(compile.sha256); compiled again as a file with no rows, its rows replaced when its '
              'new rows are committed', flush=True)
    if again_paths:
        print(f'compile: {len(again_paths)} files whose rows end in a failure with a newer target '
              'to try, compiled first, their rows replaced when their new rows are committed: '
              f'{", ".join(sorted(again_paths))}', flush=True)
    for p in sorted(lost):
        print(f'compile: {p}: its rows\' directory lacks {", ".join(lost[p])}; compiled again as '
              'a file with no rows, its rows replaced when its new rows are committed', flush=True)
    todo = sorted((r for r in order_rows if r['arch'] != '-' and
                   (r['path'] in again_paths or r['path'] in lost or r['path'] in changed
                    or r['path'] in moved or r['path'] not in rows)),
                  key=lambda r: r['path'] not in again_paths)
    n = again = refused = 0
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
            new = state / 'out' / out_key(r['path']) / gen
            try:
                tries = compile_one(mojoc, new, src / r['path'], arch, cores, start + budget)
            except Refused as e:
                print(f'{r["rank"]} {r["path"]}: {e}; no row written', flush=True)
                refused += 1
                continue
            if tries is not None and r['path'] in moved and built(rows[r['path']][-1]):
                with (new / SNAPSHOT).open('a') as f:
                    f.write(''.join(l + '\n' for l in reproduction(
                        out_dir(state, rows[r['path']][-1]), new)))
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
        if refused:
            print(f'compile: {refused} compiles refused (no row written): exit 1', flush=True)
            code = 1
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


def kept_refused(state: pathlib.Path, commit: str | None) -> str | None:
    """Why the state's kept.tsv (one keep step's, with its ambiguous.tsv: `pair_refused`) is not
    read with the universe.tsv at `commit`, or None: its generation line names no universe.tsv
    (`KEPT_AT`: a keep step before it did) or another one's commit (its `line` column and
    ambiguous.tsv's are lines of another revision's definitions)."""
    lines = (state / 'kept.tsv').read_text().split('\n', 2)
    m = KEPT_AT.match(lines[1]) if len(lines) > 1 else None
    if m is None or m.group(1) != commit:
        return (f'kept.tsv is of a keep step at universe.tsv of '
                f'{"no recorded commit" if m is None else "modular/modular@" + m.group(1)}, '
                f'universe.tsv is at {commit}')
    return None


@one_writer('keep')
def cmd_keep(src_root: pathlib.Path, state: pathlib.Path, dest: pathlib.Path,
             lib: pathlib.Path | None = None) -> int:
    if migrated(state, 'keep'):
        print(migrated(state, 'keep'))
        return 1
    utext = UNIVERSE.read_text()
    commit = universe_commit(utext)
    ot = state / 'order.tsv'
    if (why := order_refused(ot.read_text() if ot.exists() else None, commit)):
        print(f'keep: {why}; nothing kept')
        return 1
    otext = ot.read_text()

    if (why := sources_changed(otext, order_where(src_root, lib)) or
            compiles_changed(state, src_root, otext)):
        print(f'keep: {why}; nothing kept')
        return 1
    urows = universe_rows(utext)
    fns, lines = universe_keys(urows), def_lines(urows)
    defs = module_defs(src_root, lib, {p for p, _ in fns})
    dnames = module_defs(src_root, lib, {p for p, _ in fns}, def_templates)
    names = {p: by_name(t) for p, t in dnames.items()}
    own: dict[str, tuple[str, set[str], dict]] = {}
    order_rows = read_tsv(state / 'order.tsv')
    ranks = {r['path']: r['rank'] for r in order_rows}
    reach, sure = collections.defaultdict(set), collections.defaultdict(set)
    at, at_sure = collections.defaultdict(set), collections.defaultdict(set)
    # (source, name) -> the paths of its reaches of a function of the name that is no universe
    # definition (`NO_DEF`): a reach of the path still, never of a universe definition's line
    off = collections.defaultdict(set)
    # the names of the test's own kernels a chain launches, through a may-edge too (`own_entries`:
    # a reason to withhold credit, never a positive one)
    own_of = {r['path']: {e[0] for e in own_entries(r.get('own', '-'))} for r in order_rows}
    for r in order_rows:
        for n, p, line, must, _ in reach_entries(r.get('reaches', '-')):
            reach[r['path'], n].add(p)
            sure[r['path'], n] |= {p} if must else set()
            if line == NO_DEF:
                off[r['path'], n].add(p)
            elif line is not None:
                at[r['path'], n, p].add(line)
                at_sure[r['path'], n, p] |= {line} if must else set()
    seen = set()
    rows = ['\t'.join(KEPT_COLS)]
    amb = ['\t'.join(AMB_COLS)]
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
            fn = path = line = None
            if kern:
                fn, path, why = keep_credit(kern, c['path'], test, mine, mine_named, fns, defs,
                                            names, reach, sure, own_of.get(c['path'], set()))
                if fn is not None and path in off[c['path'], fn] and not named_by(
                        kern, path, fn, lines, dnames.get(path, {})):
                    fn, why = None, [(fn, path, OFF_DEF)]
                if fn is not None and (line := def_line(
                        kern, path, fn, lines, dnames.get(path, {}), at[c['path'], fn, path],
                        at_sure[c['path'], fn, path])) is None:
                    one = len(template_lines(kern, fn, dnames.get(path, {}))) == 1
                    fn, why = None, [(fn, path, OFF_NAMED if one else SAME_NAME_DEF)]
                amb += [f'{k}\t{c["path"]}\t{n}\t{p}\t{kern}\t{w}\t{d}' for n, p, w in why
                        for d in lines.get((p, n), ['-'])]
            digest = digest_of(f)
            if fn is None or digest in seen:
                continue
            seen.add(digest)
            shutil.copyfile(f, dest / k)
            rows.append(f'{k}\t{c["path"]}\t{fn}\t{kern}\t{digest}\t{c["arch"]}\t{path}\t'
                        f'{line}')
    gen = hashlib.sha256('\n'.join(rows + ['\0'] + amb).encode()).hexdigest()[:16]
    line = (f'# generation {gen}: kept.tsv and ambiguous.tsv of one keep step (the digest of '
            'both; `table` reads the two only at one generation); universe.tsv at '
            f'modular/modular@{commit}')
    for name, text in (('kept.tsv', rows), ('ambiguous.tsv', amb)):
        (state / (name + '.new')).write_text('\n'.join(text[:1] + [line] + text[1:]) + '\n')
    for name in ('kept.tsv', 'ambiguous.tsv'):
        (state / (name + '.new')).replace(state / name)
    two = [a.split('\t') for a in amb[1:] if a.split('\t')[2] != '-']
    none = [a.split('\t') for a in amb[1:] if a.split('\t')[2] == '-']
    by = collections.Counter(a[5] for a in two)
    print(f'kept {len(rows) - 1} files; {gone} built rows read as not built, their host file or a '
          f'listed per-kernel file missing; ambiguous.tsv: {len(two)} rows of a function a kernel '
          f'keep credits to no function may be, of {len({a[1] for a in two})} test files, by why: '
          f'{why_counts(by)}; and {len(none)} rows of kernels no function explains, of '
          f'{len({a[1] for a in none})} test files')
    return 0


def corpus_pick(kept: list[dict], sizes: dict[str, int]) -> list[dict]:
    """The kept rows the sweep's corpus holds: for each (function's library path, function, source)
    triple (kept.tsv's `path`, `function`, `source`: two functions of one name in two modules,
    emitted by one test, are two), the row of the smallest file (`sizes`: file name -> bytes),
    the first in `kept`'s order among equals."""
    best: dict[tuple[str, str, str], dict] = {}
    for k in kept:
        key = (k['path'], k['function'], k.get('line', '-'), k['source'])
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


def table(fns: list[tuple[str, str, int]], where, order_rows: list[dict], compiled: list[dict],
          kept: list[dict], attempts: list[dict], rev: str, logs: dict[str, str],
          header: str, now, theorems: dict[tuple[str, str], list[str]] | None = None,
          ran: list[str] | None = None, amb: list[dict] | None = None) -> str:
    """sweep.tsv's text (the module docstring's outcomes), its functions keyed by (source path,
    name, line) (`fns`, `universe_rows`: one definition each, its `line` its `def`'s, a kept file's
    the one keep credited, kept.tsv's `line`; `-` for a launch whose path the file's imports do not
    say), `where(name, test file)` naming the path of the function a
    test file refers to by that name (`fn_path`, `-` when its imports do not say which): a row
    per kept file, by the outcome of its attempt at its digest, its kernel (the row's entry) and
    the checker revision `rev` (`automation failure` with reason `not attempted at revision
    <rev>` when attempts.tsv has no row with that digest, kernel and revision: an attempt at
    another revision, at another digest or at another kernel of the file is not reused; a row of
    the older format, with no kernel, is none), per (function, compiled file with no kept
    specialization of it) when the file launches the function: first by the launch sites the call
    graph resolved (order.tsv's `reaches` entries through no wrapper, the path and name of the
    function the file's own functions launch, with its line when the entry has one), then by name
    for a name of order.tsv's `launches` of which the graph resolved no launch from the file's own
    functions (the path `where` gives, a name with no line: a launch of each definition of the
    name at its path); built: whether it
    emitted a specialization keep credits to no function, `amb`, ambiguous.tsv's rows, at the
    function's path and line or, for a launch whose path the file's imports do not say, `-`, at
    any, the reason giving those rows' whys after `WHY_MARK`, `why_list`; else whether it
    emitted kernels credited to no function, `amb`'s rows with function `-`, and how many: only a
    file with neither emitted no specialization of it), per (function, file not
    compiled or failed) for the files that launch it by name, and one row per universe function
    with none of those (`no test launches it`, its reason from `unlaunched` and the order rows'
    `reaches`, read as empty for an order.tsv with no such column). A kept file's function path
    is its kept.tsv row's `path`, and its definition the row's `line`, the ones keep recorded of
    the function it matched, never read back from the name; a kept row with no path (`pathless`)
    or no line (`lineless`: a kept.tsv of a keep step before the column) raises ValueError naming
    it and gives no table. The rows of a definition the files reach (`reaches`) are those of the
    entries at its line or at no line. The last column, `theorem`,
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
    if (why := pathless(kept) or lineless(kept)):
        raise ValueError(why + '; run `safe_sweep.py keep` again')
    if (bad := stale(kept, now)):
        raise ValueError('; '.join(bad) + '; kept.tsv is stale: run `safe_sweep.py keep` again')
    rows = []
    theorems = theorems or {}
    # (source, path, function, line) -> ambiguous.tsv's whys
    whys = collections.defaultdict(set)
    for a in amb or []:
        if a['function'] != '-':
            whys[a['source'], a['path'], a['function'], a.get('line') or '-'].add(
                a.get('why') or NO_WHY)
    uncredited = set(whys)
    named = collections.defaultdict(set)
    for (s, _, m, _), w in whys.items():
        named[s, m] |= w
    nowhere = collections.Counter(a['source'] for a in amb or [] if a['function'] == '-')
    by_key = {(a['sha256'], a.get('kernel'), a['revision']): a for a in attempts}
    comp = {c['path']: c for c in compiled}
    has = collections.defaultdict(list)
    none = {'outcome': 'automation failure', 'reason': f'not attempted at revision {rev}'}
    tried: collections.Counter = collections.Counter()
    reach = collections.defaultdict(list)   # (path, name) -> (row, wrapper, line or None)
    # (file, path, name) -> the lines of the definitions its own functions launch (`reaches`
    # entries through no wrapper), `NO_DEF` for one that is no universe definition
    direct = collections.defaultdict(set)
    for r in order_rows:
        for n, p, line, _, w in reach_entries(r.get('reaches', '-')):
            # one entry a file and definition line, its first wrapper (order.tsv lists each
            # wrapper as its own entry): the files that reach it are counted once each
            if not any(x is r and li == line for x, _, li in reach[p, n]):
                reach[p, n].append((r, w, line))
            if w == '-' and line is not None:
                direct[r['path'], p, n].add(line)
    for k in kept:
        a = by_key.get((k['sha256'], k['kernel'], rev), none)
        if a is not none:
            tried[a['outcome']] += 1
        fp = k['path']
        rows.append((k['function'], fp, k['line'], k['source'], k['kernel'], k['sha256'],
                     a['outcome'], a['reason'],
                     '; '.join(theorems.get((k['sha256'], k['kernel']), [])) or '-'))
        has[fp, k['function'], k['line']].append(k['source'])
    # (path, name) -> the files that launch it: the launch sites the call graph resolved first
    # (order.tsv's `reaches` entries through no wrapper: the file's own functions launch the
    # function of that name at that path), then, for a name of the `launches` column of which the
    # graph resolved no launch from the file's own functions, the path its imports say (`where`)
    resolved = collections.defaultdict(set)   # file -> (path, name) of its resolved launches
    for r in order_rows:
        for n, p, _, _, w in reach_entries(r.get('reaches', '-')):
            if w == '-':
                resolved[r['path']].add((p, n))
    launched = collections.defaultdict(list)
    for r in order_rows:
        sure = resolved[r['path']]
        for p, n in sorted(sure):
            launched[p, n].append(r)
        for n in (r['launches'].split(',') if r['launches'] != '-' else []):
            if all(m != n for _, m in sure):
                launched[where(n, r['path']) or '-', n].append(r)
    names = {n for _, n, _ in fns}
    alike = collections.Counter((fp, n) for fp, n, _ in fns)   # definitions of a name at a path

    def launching(fp: str, n: str, at: str) -> list[dict]:
        # the files whose launch of `n` at `fp` is one of the definition at line `at`: those whose
        # own functions launch that one (`direct`), and those whose launch tells no definition
        # (a row of each definition, `LAUNCH_ALIKE`); a launch of a function of the name that is
        # no universe definition (`NO_DEF` alone) is a launch of none of them
        return [r for r in launched.get((fp, n), [])
                if fp == '-' or not direct[r['path'], fp, n] or int(at) in direct[r['path'], fp, n]]
    for fp, n, at in sorted({(fp, n, str(line)) for fp, n, line in fns}
                            | {(fp, n, '-') for fp, n in launched if fp == '-' and n in names}):
        for r in launching(fp, n, at):
            if r['path'] in has[fp, n, at]:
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
            elif (r['path'], fp, n, at) in uncredited or fp == '-' and (r['path'], n) in named:
                out = 'not compiled'
                ws = whys[r['path'], fp, n, at] if (r['path'], fp, n, at) in uncredited else \
                    named[r['path'], n]
                why = f'the file built at {c["arch"]} and {AMB_TEXT}{WHY_MARK}{why_list(ws)}'
            elif nowhere[r['path']]:
                out, m = 'not compiled', nowhere[r['path']]
                why = (f'the file built at {c["arch"]} and emitted {m} kernel{"s" * (m != 1)} '
                       'credited to no function')
            else:
                out = 'not compiled'
                why = f'the file built at {c["arch"]} and emitted no specialization of it'
            if fp != '-' and alike[fp, n] > 1 and not direct[r['path'], fp, n]:
                why += LAUNCH_ALIKE
            rows.append((n, fp, at, r['path'], '-', '-', out, why, '-'))
        if fp != '-' and not has[fp, n, at] and not launching(fp, n, at):
            # the files that reach this definition: an entry at its line, or at no line
            near = [(r, w) for r, w, line in reach.get((fp, n), []) if line in (None, int(at))]
            why = unlaunched(near, comp, any(m == n for _, m in launched), logs,
                             {s: w for (s, q, m, li), w in whys.items()
                              if (q, m, li) == (fp, n, at)},
                             set(nowhere))
            rows.append((n, fp, at, '-', '-', '-', 'no test launches it', why, '-'))
    # by function, path, the line's number (`-` first), then the rest
    rows.sort(key=lambda r: (r[:2], int(r[2]) if r[2].isdigit() else -1, r[3:]))
    return header + ' ' + counts(rows, tried, rev, ran or []) + '\n' + '\t'.join(SWEEP_COLS) + \
        '\n' + ''.join('\t'.join(r) + '\n' for r in rows)


# sweep.tsv's columns: `line` the line of the definition of `function` in `path` (universe.tsv's
# `line`; `-` with path `-`, a launch whose path the file's imports do not say)
SWEEP_COLS = ['function', 'path', 'line', 'file', 'specialization', 'sha256', 'outcome', 'reason',
              'theorem']


NAMED_WHY = ('the files that launch its name launch another function of that name, or do not say '
             'which')
# a reason that gives ambiguous.tsv's whys: its text, then `WHY_MARK`, then the whys (`why_list`)
AMB_TEXT = 'emitted a specialization keep credits to no function'
WHY_MARK = ', why: '
# ambiguous.tsv's whys of a row that names a function, in the order a reason and the header give
# them; `NO_WHY` for a row of a keep step before the column
AMB_WHYS = [UNREACHED, ALIKE, LOCAL, SAME_NAME, OWN_TOO, CONFLICT, UNDECIDED, SAME_NAME_DEF,
            OFF_DEF, OFF_NAMED]
# the end of the reason of a launch row of one of two or more definitions of a name at a path that
# the file's launch does not tell apart (no `reaches` entry of its own functions' at a line)
LAUNCH_ALIKE = (' (the file launches the name, and nothing tells which of its two or more '
                'definitions at the path: a row for each)')
NO_WHY = 'no why recorded (a keep step before the column)'
REACH_WHY = ['the files that reach it built and ' + AMB_TEXT,
             'the files that reach it built and emitted kernels credited to no function',
             'the files that reach it built and emitted no specialization of it',
             'the files that reach it did not build',
             'the files that reach it failed at an older target than their constraint names',
             'the files that reach it were not compiled']
UNLAUNCHED = ['no listed file reaches it', NAMED_WHY] + REACH_WHY


def why_list(ws: set[str]) -> str:
    """ambiguous.tsv's whys `ws` as a reason gives them: in `AMB_WHYS`' order (another after
    them, sorted), joined by `; `."""
    return '; '.join(sorted(ws, key=lambda w: (AMB_WHYS.index(w) if w in AMB_WHYS
                                                 else len(AMB_WHYS), w)))


def why_counts(c: collections.Counter) -> str:
    """A count per ambiguous.tsv why (`c`), as the keep summary and the table's header give it:
    each of `AMB_WHYS` with its count, then any other why with its own, `why n` joined by `, `."""
    return ', '.join(f'{w} {c[w]}' for w in AMB_WHYS + sorted(set(c) - set(AMB_WHYS)))


def pending(c: dict | None, log: str) -> str | None:
    """The newer target a file's last compile row (`c`, None for none) failed short of: when the
    row is not built (`built`), the target `retry_arch` reads from its log `log` (the file's
    `compile.log`), else None (built, a failure with no newer target to try, or not compiled)."""
    return retry_arch(log, c['arch']) if c is not None and not built(c) else None


def unlaunched(reaching: list[tuple[dict, str]], comp: dict[str, dict], named: bool,
               logs: dict[str, str], uncredited: dict[str, set[str]] | None = None,
               nowhere: set[str] = frozenset()) -> str:
    """The reason of the `no test launches it` row of a universe function that no listed file
    launches by name (with that path) and no compiled file specializes, from the files that reach
    it in the call graph (`reaching`: each file's order.tsv row and the wrapper, order.tsv's
    order): with none, `no listed file reaches it` (or, when some file launches its name,
    `NAMED_WHY`); else the most advanced status of those files, `REACH_WHY`'s order (some built
    and emitted a specialization keep credits to no function, of it or of another (the files
    `uncredited` names, those of ambiguous.tsv's rows of the function, each with its rows' whys:
    the reason gives the whys of those at that status, `WHY_MARK`, `why_list`); else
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
    uncredited = uncredited or {}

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
        f'{w.split(":")[1]} ({w.split(":")[0]})' if w != '-' else 'its own function')
        for r, w in sel[:3])
    ws = set().union(*(uncredited[r['path']] for r, _ in sel)) if best == 0 else set()
    return (f'{REACH_WHY[best]}{WHY_MARK + why_list(ws) if ws else ""} ({len(sel)} of the '
            f'{len(reaching)} files that reach it: {first}{"; ..." if len(sel) > 3 else ""})')


def counts(rows: list[tuple[str, ...]], tried: collections.Counter, rev: str,
           ran: list[str]) -> str:
    """What sweep.tsv's rows count, for its header: first the proved rows, their kept files and
    their functions, named (the witness step's theorems, `sweep_witness.applied`); the rows; the
    definitions they name (their (function, path, line), a line `-` not one); the kept files'
    rows (a digest in
    the `sha256` column, one row per kept file and kernel), split into those attempted at
    checker revision `rev` (`tried`, by outcome: each such row's outcome is its attempt's) and
    those not attempted at it; the trees the attempt step at `rev` ran at (`ran`; `a tree
    runs.tsv does not record` when empty); the rows of no kept file, by outcome, and the `no test
    launches it` rows by the start of their reason (`UNLAUNCHED`, from `unlaunched`; a reason none
    of those starts is counted as `another`); the rows whose reason gives ambiguous.tsv's whys
    (`WHY_MARK`: a file that emitted a specialization keep credited to no function, a `not
    compiled` row of the file or a `no test launches it` row of the files that reach it), by why
    (`AMB_WHYS`, `why_counts`), a row once per why it gives; the rows of a launch that does not
    tell which of two or more definitions of its name at the path it is (`LAUNCH_ALIKE`); and the
    kept rows the `theorem` column annotates, by outcome (each is counted at its own outcome too: a
    supplied theorem is not an outcome)."""
    kept = [r for r in rows if r[5] != '-']
    other = collections.Counter(r[6] for r in rows if r[5] == '-')
    sup = collections.Counter(r[6] for r in kept if r[8] != '-')
    n = sum(tried.values())
    nl = collections.Counter(next((u for u in UNLAUNCHED if r[7].startswith(u)), 'another')
                             for r in rows if r[6] == 'no test launches it')
    why = ', '.join(f'{u} {nl[u]}' for u in UNLAUNCHED + ['another'] * ('another' in nl))
    amb = collections.Counter(w for r in rows if WHY_MARK in r[7]
                              for w in AMB_WHYS + [NO_WHY] if w in r[7].split(WHY_MARK, 1)[1])

    def by(c: collections.Counter, outs: list[str]) -> str:
        return ', '.join(f'{o} {c[o]}' for o in outs)
    at = (('tree ' if len(ran) == 1 else 'trees ') + ', '.join(ran)) if ran else \
        'a tree runs.tsv does not record'
    pv = [r for r in rows if r[6] == 'proved']
    return (f'Proved: {len(pv)} rows, {len({r[5] for r in pv})} kept files, '
            f'{len({r[0] for r in pv})} functions ({", ".join(sorted({r[0] for r in pv})) or "none"}). '
            f'{len(rows)} rows, of {len({r[:3] for r in rows if r[2] != "-"})} definitions '
            f'(function, path, line). {len(kept)} rows of kept files (a digest and a kernel '
            f'each): {n} '
            f'attempted at checker revision {rev} (the attempt step at {at}), by outcome '
            f'{by(tried, OUTCOMES[:4])}; {len(kept) - n} not attempted at that revision '
            f'(automation failure, reason `not attempted at revision {rev}`). '
            f'{len(rows) - len(kept)} rows of no kept file, by outcome {by(other, OUTCOMES[4:])}; '
            f'`no test launches it` by reason: {why}. '
            f'Rows of a file or files that {AMB_TEXT} (their reason gives ambiguous.tsv\'s why '
            f'after `{WHY_MARK.strip()}`; a row once per why it gives), by why: {why_counts(amb)}. '
            f'{sum(r[7].endswith(LAUNCH_ALIKE) for r in rows)} rows of a launch that does not tell '
            'which definition of its name at the path it is (their reason ends `a row for each)`). '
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
    writes nothing and returns 1 when universe.tsv's commit does not begin with `commit` (the
    sweep's source: its lines would be another revision's), order.tsv is refused
    (`order_refused`), kept.tsv and ambiguous.tsv are not one keep step's pair (`pair_refused`:
    one missing, one with no generation, or two generations) or are of a keep step at another
    universe.tsv (`kept_refused`), or a kept file's bytes have another digest than kept.tsv
    records."""
    if migrated(state, 'table'):
        print(migrated(state, 'table'))
        return 1
    utext = UNIVERSE.read_text()
    if not ((u := universe_commit(utext)) and re.fullmatch(r'[0-9a-f]{7,40}', commit)
            and u.startswith(commit)):
        print(f'table: universe.tsv is at modular/modular@{u}, not the sweep\'s source commit '
              f'{commit}: run `kernel_universe.py universe` at {commit}, then order and keep '
              f'again; {SWEEP} not written')
        return 1
    ot = state / 'order.tsv'
    if (why := order_refused(ot.read_text() if ot.exists() else None, u)):
        print(f'table: {why}; {SWEEP} not written')
        return 1
    otext = ot.read_text()
    if (why := sources_changed(otext, order_where(src)) or deps_changed(state, src, otext)):
        print(f'table: {why}; {SWEEP} not written')
        return 1
    if (why := pair_refused(state) or kept_refused(state, u)):
        print(f'table: {why}; run `safe_sweep.py keep` again; {SWEEP} not written')
        return 1
    fns = universe_rows(utext)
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
        text = table(fns, where_in(src, universe_keys(fns)), order_rows, compiled,
                     read_tsv(state / 'kept.tsv'),
                     sweep_search.applied(
                         sweep_witness.applied(read_tsv(state / 'attempts.tsv'),
                                               sweep_witness.proofs(state, ROOT, src=src)),
                         sweep_search.searched(state)),
                     rev, logs, header, now, theorems, ran,
                     read_tsv(state / 'ambiguous.tsv'))
    except ValueError as e:
        print(f'table: {e}; {SWEEP} not written')
        return 1
    SWEEP.write_text(text)
    rows = [l.split('\t') for l in text.split('\n')[2:] if l]
    by = collections.Counter(r[6] for r in rows)
    print(f'at checker revision {rev}, tree {here}: '
          + ', '.join(f'{o} {by[o]}' for o in OUTCOMES)
          + f'; with a supplied theorem {sum(r[8] != "-" for r in rows)}')
    return 0


def attempt_rows(text: str) -> list[str]:
    """The rows of an attempts.tsv text or of a shard's (`file, sha256, kernel, revision, outcome,
    reason`) after its header: the complete lines (each up to a line break: a worker writes each
    row as its attempt completes, so the shard of a worker ended mid-row ends in a part of one)
    with six columns (the older formats, five columns with no kernel and three, are dropped)."""
    return [l for l in text.split('\n')[1:-1] if len(l.split('\t')) == 6]


def shard_text(path: pathlib.Path) -> str | None:
    """A shard's text up to its last line break (its bytes cut after the last `\n`, then decoded,
    so a worker ended inside a multi-byte character of its last row leaves its complete rows
    readable, the cut line dropped as `attempt_rows` drops it), or None when there is no such
    file (a worker that ended before it opened its shard)."""
    try:
        data = path.read_bytes()
    except FileNotFoundError:
        return None
    return data[:data.rfind(b'\n') + 1].decode()


def own_failure(code: int | None, log: str) -> bool:
    """Whether a worker its parent last saw with status `code` (`Popen.poll`: None while it runs)
    had ended by a failure of its own, its log `log` holding `/usr/bin/time -v`'s report: an exit
    status other than 0 (the worker's error, a stale input among them: SafeSweep.lean throws on
    one after the rows it wrote) that is no signal's end (a negative status, the wrapper itself
    ended by a signal, or the wrapper's `Command terminated by signal`: a worker killed, its
    complete rows its attempts')."""
    return code is not None and code > 0 and 'Command terminated by signal' not in log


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
# the attempt step's exit on a normal end that leaves a kept row it attempted with no attempt at the
# revision (a missing shard, or a shard short of a row): not 2, the step's usage error
INCOMPLETE = 3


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
    then their rows, `<run>/attempts.<i>.tsv`, merged with the run's copy of attempts.tsv
    (`merge_attempts`, each shard's complete lines, `shard_text`) into <state>/attempts.tsv
    (through `attempts.tsv.new`), and the run recorded in <state>/runs.tsv (`revision, tree,
    attempts, workers, seconds`; `ran_at`). With no row to attempt it starts no worker and records
    a run of 0 attempts. So the merge reads only its own run's shards: a worker of an earlier run,
    one whose parent was killed, writes into that run's directory, which no later run reads. The
    SIGTERM handler only records the signal (`Stop`); the step looks each second while its workers
    run and once more after the last of them exits. On a SIGTERM up to then it ends every worker's
    session (`end_session`: each process group of it, SIGTERM then SIGKILL, the worker reaped), as
    it does after the workers exit, for a process one left behind, and then merges and records as
    above the rows its workers completed, and returns 143: so a run a SIGTERM stops keeps its
    finished attempts, and the next run attempts the rest. The merge, on a SIGTERM as on a normal
    end, skips a missing shard and the shard of a worker that, when the step last looked (as it
    handles the SIGTERM, before it ends the sessions), had ended by a failure of its own
    (`own_failure`: a stale input among them), each with a line saying so: a worker running then,
    ended by the step, has its complete rows merged. Then it reconciles: each kept row the run
    attempted (worker `i`'s, those at the indices `i` modulo k) with no row of the merged
    attempts.tsv at its digest, kernel and revision (`unattempted`; a missing shard's rows, a
    shard short of a row, a skipped shard's) is counted on a line per worker naming its first
    files; on a normal end with any such row it records the run and returns `INCOMPLETE` (3, not
    the usage error 2) after a line with the count, so a caller that reads the exit tells a run
    that left rows unattempted from a complete one (0). A SIGTERM after that look, up to the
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
            seen = [p.poll() for p, _ in procs]
            for p, log in procs:
                end_session(p)
                log.close()
        failed, logs = 0, []
        for i, (p, log) in enumerate(procs):
            out = (run / f'attempt.{i}.log').read_text(errors='replace')
            logs.append(out)
            rss = re.search(r'Maximum resident set size \(kbytes\): (\d+)', out)
            wall = re.search(r'Elapsed \(wall clock\) time \(h:mm:ss or m:ss\): (\S+)', out)
            print(f'worker {i}/{k}: exit {p.returncode}, {wall.group(1) if wall else "?"}, '
                  f'peak RSS {rss.group(1) if rss else "?"} kB')
            failed += p.returncode != 0
        if failed and not SIGTERMS:
            print(f'attempt: {failed} workers failed; attempts.tsv unchanged (logs in {run})')
            return 1
        old = run / 'attempts.tsv'
        parts = []
        for i in range(k):
            shard = shard_text(run / f'attempts.{i}.tsv')
            if shard is None:
                print(f'worker {i}/{k}: no attempts.{i}.tsv; skipped')
            elif own_failure(seen[i], logs[i]):
                print(f'worker {i}/{k}: had exited {seen[i]} by itself; its '
                      f'{len(attempt_rows(shard))} complete rows not merged')
            else:
                parts.append(shard)
        merged = merge_attempts(old.read_text() if old.exists() else '', parts)
        (state / 'attempts.tsv.new').write_text(merged)
        os.replace(state / 'attempts.tsv.new', state / 'attempts.tsv')
        new = sum(len(attempt_rows(p)) for p in parts)
        left = set(unattempted(text.split('\n')[0] + '\n' + '\n'.join(todo), merged, rev))
        for i in range(k):
            if (miss := [l.split('\t')[0] for l in todo[i::k] if l in left]):
                print(f'worker {i}/{k}: {len(miss)} of its {len(todo[i::k])} kept rows have no '
                      f'attempt at revision {rev}: {", ".join(miss[:3])}'
                      f'{", ..." if len(miss) > 3 else ""}')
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
        print(f'attempt: SIGTERM; its {k} workers ended; {said}; {len(left)} of the {len(todo)} '
              'kept rows it attempted have no attempt at the revision (the next run attempts them)')
        return 143
    if left:
        print(f'attempt: incomplete: {len(left)} of the {len(todo)} kept rows it attempted have no '
              f'attempt at the revision; the complete rows merged; {said}')
        return INCOMPLETE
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
    if a[:1] == ['witness'] and len(a) >= 3 and len(a) % 2 == 1:
        o = dict(zip(a[3::2], a[4::2]))
        return one_writer('witness')(witness_entry)(
            pathlib.Path(a[2]).resolve(), pathlib.Path(a[1]).resolve(),
            pathlib.Path(o['--lib']).resolve() if '--lib' in o else None,
            float(o.get('--limit', '600')), o.get('--wrap'),
            int(o['--max-threads']) if '--max-threads' in o else None)
    if a[:1] == ['search'] and len(a) in (5, 7) and a[3] == '--workers' and a[4].isdigit() \
            and (len(a) == 5 or a[5] == '--limit'):
        return one_writer('search')(sweep_search.cmd_search)(
            pathlib.Path(a[1]).resolve(), pathlib.Path(a[2]).resolve(), revision(ROOT),
            tree(ROOT), ROOT, int(a[4]), float(a[6]) if len(a) == 7 else 600.0)
    if a == ['revision']:
        print(revision(ROOT))
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
