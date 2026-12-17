"""The sweep's search step (`scripts/safe_sweep.py search`): for each attempted kept row whose
spec-free mode applies (SafeSweep.lean's step 4, `the mode applies`), whose walk mode applies
(step 3, `a loop at block ...; the walk mode applies`) or whose run mode applies (a kernel with
collective calls, `..., and the run mode applies: ...`), a witness launch searched from the
kernel's IR, its theorem, and that theorem checked by Lean.

**The search reads no test.** SafeSweep.lean's `--search` (`searchWit`) tries, in order, the
candidates of one block of one thread (`launch2 1 1 1 1`) whose integers (arguments, a struct's
fields, runtime dimensions) are all one value of `searchValues` and whose buffers (each pointer of
a parameter, a `byval` struct's included) are one size of `searchSizes`, zero bytes and then
4-byte cells holding their indices (`searchFills`), built from the kernel's parameter types
(`searchArgs`), and takes the first at which
the tests `mojo_safe ... at` decides pass by evaluation: with a loop, each thread's walk through the
walk mode's table reaches `ret` within `searchFuel` blocks (the fuel is the longest walk's
length); the admission at those
paths holds; the addresses pass the address check; and some thread stores (`Kernel.stores`, the
witness is not empty). Its theorem (`theoremOf`, origin `search`) is `mojo_safe <name> := P fn
[contract walk F] at (launch2 1 1 1 1) args (Witness.mem ...) Kernel.SepChoice (fun _ _ => 0) ...`
with `#print axioms` pinned, then `<name>.work`, `Kernel.stores` at that launch and the paths the
admission runs (the walks at the fuel `F`, or `<name>.paths`), by `decide +kernel`, then the
completion record. The file goes to `<state>/search/<sha256>/<the theorem's SHA-256>.lean`, beside
a copy of the kept file and its `MANIFEST.tsv` (the theorem's `mojo_import` root), so the check
imports the bytes that were hashed.

In the run mode (`searchRun`) the candidates are one block of one thread and then of one warp
(`runBlocks`, `launch2 1 1 b 1`) at the same values, sizes and fills, every buffer writable, and
the search takes the first at which the grid's own run (`Grid.run`, at most `runFuel` steps per
thread and phase and phases) passes `Kernel.admitsRun` and writes memory (`Kernel.runStores`). Its
theorem (`runText`) is `<name>.runs`, the admission at that launch by `decide +kernel`;
`<name>.safe_at`, `Kernel.safe_of_runs` narrowed to the one choice and oracle; and `<name>.work`,
`Kernel.runStores` by `decide +kernel`; the file imports MojoProof/Kernels/SafeRun.lean too
(`runHeader`).

The step (`cmd_search`): `--workers` fresh `lake env lean --run scripts/SafeSweep.lean --search
<state> <files> <revision> <i>/<k>` processes (each in a session of its own, under `/usr/bin/time
-v`, none forked from a loaded one; one whose shard gains no row for `--limit` seconds is ended,
its row's reason that the search ran over the limit, and a fresh one goes on after it:
`search_workers`), their shards `<state>/search.<i>.tsv` merged into
`<state>/search.tsv` (`file, sha256, kernel, revision, witness, theorem, reason`); then each
theorem file checked by `lake env lean <file>` (`CHECK`), at most `--workers` at a time, each in a
session of its own and ended with it at `--limit` seconds; `<state>/searched.tsv` (`SEARCH_COLS`)
gets each row's outcome (rows and checks an earlier run left at the revision reused: `held_rows`,
`checked`; so a run ended part way, by its caller's timeout say, goes on where it stopped, and a
new revision searches every row again): `proved` only when the check exits 0 with no error and its output holds
the file's completion record (`sweep_proofs.record`: `<name>.safe_at` in the environment on no
axiom beyond `propext`, `Classical.choice` and `Quot.sound`; the file's `#guard_msgs` pin both
theorems' axioms, so another axiom or `sorry` is an error), else `automation failure` with the
search's reason or the check's (`sweep_proofs.outcome`). A proved row's reason names `<name>.fam`
when the file pins its axioms, else the file's reason there is no theorem for every launch
(`every`); an unproved row's reason says where the check's `decide` got stuck (`stuck`). The
step prints, per mode (`mode_of`), the rows Safe at every launch, Safe at one launch, with no
witness and with a failed check (`scope`). The step runs at the tree it is started
in and checks with the `lean` of that tree's toolchain, which T1 trusts; unlike the witness step
it does not snapshot the modules the check loads, so a build of the tree during the step is not
detected: run it on a built tree that nothing else writes.

`searched` reads searched.tsv back for the table: a `proved` row counts only at the current
revision, while its theorem file still hashes to its name and the kept file's copy beside it to
the row's digest; `applied` puts those outcomes on the attempt rows that the witness step's
proofs.tsv left unproved. A proved row is the kernel safe (`Kernel.Safe`) at the searched launch
and arguments with zero-filled memory, at the separating choice and the oracle 0, with some thread
storing there: one launch of that kernel file, not the test's launch and not every launch.
"""

import hashlib
import os
import pathlib
import re
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_files import read_tsv_text  # noqa: E402
from sweep_proc import end_session  # noqa: E402
from sweep_proofs import CHECK_OK, outcome, record  # noqa: E402

# the search's worker, before its arguments `<state> <files> <revision> <i>/<k>`
SEARCH = ['lake', 'env', 'lean', '--run', 'scripts/SafeSweep.lean', '--search']
# the check of one theorem file, before its path
CHECK = ['lake', 'env', 'lean']
SEARCH_HEAD = ['file', 'sha256', 'kernel', 'revision', 'witness', 'theorem', 'reason']
SEARCH_COLS = ['file', 'sha256', 'kernel', 'revision', 'outcome', 'reason', 'theorem', 'seconds',
               'peak_kb']
# what an attempt's reason ends in when no witness is chosen, which a searched proof replaces
UNCHOSEN = re.compile(r'; no (admitted )?launch, arguments(,| and) memory( or fuel|, fuel or '
                      r'phases)? (are|is) chosen$')


def shard_rows(text: str) -> list[str]:
    """The complete rows of a search shard's text after its header (a worker writes each row as
    it completes, so a worker ended mid-row leaves a part of one, dropped)."""
    return [l for l in text.split('\n')[1:-1] if len(l.split('\t')) == len(SEARCH_HEAD)]


def theorem_path(state: pathlib.Path, sha: str, digest: str) -> pathlib.Path:
    """Where the search writes the theorem file of digest `digest` for the kept file `sha`."""
    return state / 'search' / sha / f'{digest}.lean'


def sha_of(p: pathlib.Path) -> str | None:
    """The SHA-256 of `p`'s bytes, or None when it is no file."""
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None


def mode_of(reason: str) -> str | None:
    """The search's mode of an attempt's reason, as SafeSweep.lean's `searchMode` reads it:
    `paths` (step 4's `the mode applies`), `walk` (`; the walk mode applies (`) or `run`
    (`, and the run mode applies: `); None for any other reason."""
    if reason.startswith('the mode applies'):
        return 'paths'
    if '; the walk mode applies (' in reason:
        return 'walk'
    if ', and the run mode applies: ' in reason:
        return 'run'
    return None


# the classes of a searched row's outcome that the step counts per mode, in the order printed
SCOPES = ['Safe at every launch', 'Safe at one launch', 'no witness', 'check failed']


def scope(o: str, why: str) -> str:
    """The class of a searched.tsv row's outcome `o` and reason `why` (`SCOPES`): a proved row
    whose reason names `<name>.fam` (`EVERY`) is Kernel.Safe at every launch of the footprint's
    launch test, any other proved row at its searched launch; an unproved row has no witness when
    its reason is the search's (`the witness search: ...`, no theorem written), else its theorem's
    check failed."""
    if o == CHECK_OK:
        return SCOPES[0] if '.fam, Kernel.Safe at every launch' in why else SCOPES[1]
    return SCOPES[2] if not why.startswith('the witness:') else SCOPES[3]


def stuck(log: str) -> str:
    """Where a failed check's `decide` stopped, from Lean's `Reduction got stuck at` and the term
    after it (its first 240 characters, spaces collapsed), as a clause after the check's reason;
    empty when the log has none."""
    m = re.search(r'Reduction got stuck at\n((?:[ \t]+[^\n]*\n?)+)', log)
    return f' (reduction stuck at `{" ".join(m.group(1).split())[:240]}`)' if m else ''


def unique(rows: list[str]) -> list[str]:
    """The search rows `rows` with only the first row of each (file, sha256, kernel), in order."""
    seen, out = set(), []
    for l in rows:
        k = tuple(l.split('\t')[:3])
        if k not in seen:
            seen.add(k)
            out.append(l)
    return out


def held_rows(state: pathlib.Path, rev: str) -> list[str]:
    """The search rows at revision `rev` that an earlier run of the step left: search.tsv's, then
    the complete rows of the shards a run ended before its merge left (`shard_rows`), one per
    (file, sha256, kernel) (`unique`). A row whose theorem file no longer hashes to its name is
    dropped, so it is searched again. The step seeds every worker's shard with them, and
    SafeSweep.lean's `searchAll` skips the rows its shard holds."""
    texts = [state / 'search.tsv'] + sorted(state.glob('search.*.tsv'))
    rows = [l for f in texts if f.is_file() for l in shard_rows(f.read_text())]
    return unique([l for l in rows if (r := l.split('\t'))[3] == rev and
                   (r[5] == '-' or sha_of(theorem_path(state, r[1], r[5])) == r[5])])


def checked(state: pathlib.Path, rev: str) -> dict[str, tuple[str, str, str, str]]:
    """searched.tsv's checks at revision `rev` by theorem digest (outcome, reason, seconds, peak
    kB), each only while the theorem file hashes to its name and the check ended by itself (not
    over the limit, not by a signal), so a later run of the step reuses it and does not check that
    file again."""
    f = state / 'searched.tsv'
    out = {}
    for r in read_tsv_text(f.read_text()) if f.is_file() else []:
        if r.get('revision') != rev or r.get('theorem', '-') == '-' or \
                'did not end within' in r['reason'] or 'ended by a signal' in r['reason']:
            continue
        if sha_of(theorem_path(state, r['sha256'], r['theorem'])) == r['theorem']:
            out[r['theorem']] = (r['outcome'], r['reason'], r['seconds'], r['peak_kb'])
    return out


def run_workers(root: pathlib.Path, cmds: list[list[str]], logs: list[pathlib.Path],
                limit: float | None, k: int) -> list[tuple[int | None, float, str]]:
    """Runs the command lines `cmds` at most `k` at a time, each in a session of its own under
    `/usr/bin/time -v` in `root`, its output to its log; one still running after `limit` seconds
    (None: no limit) is ended with its session (`end_session`). The exit, seconds and log text of
    each, in order."""
    out: list = [None] * len(cmds)
    running: dict[int, tuple[subprocess.Popen, float, object]] = {}
    nxt = 0
    while nxt < len(cmds) or running:
        while nxt < len(cmds) and len(running) < k:
            f = open(logs[nxt], 'w')
            p = subprocess.Popen(['/usr/bin/time', '-v'] + cmds[nxt], cwd=root, stdout=f,
                                 stderr=subprocess.STDOUT, start_new_session=True)
            running[nxt] = (p, time.time(), f)
            nxt += 1
        time.sleep(0.5)
        for i, (p, t0, f) in list(running.items()):
            over = limit is not None and time.time() - t0 > limit
            if p.poll() is None and not over:
                continue
            code = p.poll()
            end_session(p)
            f.close()
            out[i] = (code, time.time() - t0, logs[i].read_text(errors='replace'))
            del running[i]
    return out


def search_workers(root: pathlib.Path, state: pathlib.Path, cmds: list[list[str]],
                   logs: list[pathlib.Path], rev: str, limit: float
                   ) -> list[tuple[int | None, float, str]]:
    """Runs the search's workers `cmds` (worker `i` writes `<state>/search.<i>.tsv` and its current
    row to `search.<i>.tsv.at`), all at once, each in a session of its own under `/usr/bin/time -v`
    in `root`, appending to its log. A worker whose shard gains no row for `limit` seconds is ended
    with its session (`end_session`), its current row gets the reason that the search ran over
    `limit` seconds there, and a fresh worker is started on the same shard (SafeSweep.lean's
    `searchAll` skips the rows the shard holds). A worker that stalls at a row its shard already
    holds, or exits nonzero, is not started again. The exit, seconds and log text of each, in
    order (the exit of its last process)."""
    out: list = [None] * len(cmds)
    t0 = [time.time()] * len(cmds)
    tsv = [state / f'search.{i}.tsv' for i in range(len(cmds))]

    def start(i: int):
        f = open(logs[i], 'a')
        return (subprocess.Popen(['/usr/bin/time', '-v'] + cmds[i], cwd=root, stdout=f,
                                 stderr=subprocess.STDOUT, start_new_session=True), f)
    running = {i: start(i) for i in range(len(cmds))}
    seen = {i: (-1, time.time()) for i in range(len(cmds))}
    while running:
        time.sleep(0.5)
        for i, (p, f) in list(running.items()):
            size = tsv[i].stat().st_size if tsv[i].is_file() else -1
            if size != seen[i][0]:
                seen[i] = (size, time.time())
            code = p.poll()
            stalled = code is None and time.time() - seen[i][1] > limit
            if code is None and not stalled:
                continue
            end_session(p)
            f.close()
            del running[i]
            if not stalled:
                out[i] = (code, time.time() - t0[i], logs[i].read_text(errors='replace'))
                continue
            at = pathlib.Path(str(tsv[i]) + '.at')
            row = at.read_text().rstrip('\n').split('\t') if at.is_file() else []
            held = {tuple(l.split('\t')[:3]) for l in shard_rows(tsv[i].read_text())} \
                if tsv[i].is_file() else set()
            if len(row) != 3 or tuple(row) in held:
                out[i] = (None, time.time() - t0[i], logs[i].read_text(errors='replace'))
                continue
            with open(tsv[i], 'a') as g:
                g.write('\t'.join(row + [rev, '-', '-', f'the witness search: over {limit:.0f} s '
                                          f'at this row (its worker ended)']) + '\n')
            running[i] = start(i)
            seen[i] = (tsv[i].stat().st_size, time.time())
    return out


# the clause a proved row's reason gets when its theorem file pins `<name>.fam`
EVERY = ('; and {n}.fam, Kernel.Safe at every launch of the footprint\'s launch test and every '
         'arguments and memory of its caller\'s side (Kernel.Foot.Pre)')
# the comment a theorem file holds when `mojo_safe` does not take the footprint's route and
# `mojo_foot`'s tests fail
NO_EVERY = re.compile(r'^/-! No theorem for every launch: (.*)\. -/$', re.M)


def every(text: str, want: str | None) -> str:
    """The clause of a proved theorem file's reason for every launch: `EVERY` when the file pins
    the axioms of `<name>.fam` (`want`, the completion record, names the theorem), the theorem for
    every launch that `mojo_safe` adds on the footprint's route, or that `mojo_foot <name>.fam`
    adds with the footprint's own witness when the route is not taken at the searched launch;
    else the file's `NO_EVERY` comment, why it has neither (SafeSweep.lean's `famWhy` and
    `footCmdWhy`); else nothing."""
    n = want.split(' ')[-2] if want else None
    if n and f'#print axioms {n}.fam\n' in text:
        return EVERY.format(n=n)
    m = NO_EVERY.search(text)
    return f'; no theorem for every launch: {m.group(1)}' if m else ''


def peak(log: str) -> str:
    """`/usr/bin/time -v`'s peak RSS in a log, in kB, or `-`."""
    m = re.search(r'Maximum resident set size \(kbytes\): (\d+)', log)
    return m.group(1) if m else '-'


def cmd_search(state: pathlib.Path, files: pathlib.Path, rev: str, here: str, root: pathlib.Path,
               workers: int, limit: float) -> int:
    """The search step (module docstring) at revision `rev` and tree `here`, from the repository
    `root`: the workers (their shards seeded with `held_rows`), the merge into search.tsv, the
    checks not `checked` before and searched.tsv. Prints each worker's exit, time and peak RSS,
    the counts and the counts per mode (`scope`)."""
    if not 1 <= workers <= 8:
        print('search: --workers must be 1 to 8')
        return 2
    if not (state / 'attempts.tsv').is_file():
        print(f'search: {state / "attempts.tsv"} is missing; run `safe_sweep.py attempt` first')
        return 1
    runs = state / 'search_runs' / time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())
    runs.mkdir(parents=True)
    prior = held_rows(state, rev)
    for f in state.glob('search.*.tsv*'):
        f.unlink()
    for i in range(workers):
        (state / f'search.{i}.tsv').write_text('\t'.join(SEARCH_HEAD) + '\n'
                                               + ''.join(l + '\n' for l in prior))
    cmds = [SEARCH + [str(state), str(files), rev, f'{i}/{workers}'] for i in range(workers)]
    res = search_workers(root, state, cmds, [runs / f'search.{i}.log' for i in range(workers)],
                         rev, limit)
    for i, (code, secs, log) in enumerate(res):
        print(f'worker {i}/{workers}: exit {code}, {secs:.0f} s, peak RSS {peak(log)} kB')
    if any(code != 0 for code, _, _ in res):
        print(f'search: a worker failed; search.tsv and searched.tsv unchanged (logs in {runs})')
        return 1
    rows = unique(prior + [l for i in range(workers)
                           for l in shard_rows((state / f'search.{i}.tsv').read_text())])
    (state / 'search.tsv').write_text('\t'.join(SEARCH_HEAD) + '\n'
                                      + ''.join(l + '\n' for l in rows))
    for i in range(workers):
        (state / f'search.{i}.tsv').unlink()
        (state / f'search.{i}.tsv.at').unlink(missing_ok=True)
    found = [dict(zip(SEARCH_HEAD, l.split('\t'))) for l in rows]
    done = checked(state, rev)
    todo = [r for r in found if r['theorem'] != '-' and r['theorem'] not in done]
    checks = run_workers(root, [CHECK + [str(theorem_path(state, r['sha256'], r['theorem']))]
                                for r in todo],
                         [runs / f'check.{r["theorem"]}.log' for r in todo], limit, workers)
    by = dict(zip((r['theorem'] for r in todo), checks))
    out = ['\t'.join(SEARCH_COLS)]
    counts: dict[str, int] = {}
    modes = {(a['file'], a['sha256'], a['kernel']): mode_of(a.get('reason', ''))
             for a in read_tsv_text((state / 'attempts.tsv').read_text())
             if a.get('revision') == rev}
    per: dict[str, dict[str, int]] = {}
    for r in found:
        if r['theorem'] == '-':
            o, why, secs, kb = 'automation failure', r['reason'], '-', '-'
        elif r['theorem'] in done:
            o, why, secs, kb = done[r['theorem']]
        else:
            code, s, log = by[r['theorem']]
            want = record(theorem_path(state, r['sha256'], r['theorem']).read_bytes())
            o, why = outcome(None if s > limit else code, log, limit, r['witness'], f'{s:.0f}',
                             want=want)
            if o == CHECK_OK:
                why = f'the searched witness `{r["witness"]}`' + every(
                    theorem_path(state, r['sha256'], r['theorem']).read_text(), want)
            else:
                why += stuck(log)
            secs, kb = f'{s:.0f}', peak(log)
        counts[o] = counts.get(o, 0) + 1
        m = per.setdefault(modes.get((r['file'], r['sha256'], r['kernel'])) or '?', {})
        k = scope(o, why)
        m[k] = m.get(k, 0) + 1
        out.append('\t'.join([r['file'], r['sha256'], r['kernel'], r['revision'], o, why,
                              r['theorem'], secs, kb]))
    (state / 'searched.tsv.new').write_text('\n'.join(out) + '\n')
    os.replace(state / 'searched.tsv.new', state / 'searched.tsv')
    print(f'search at checker revision {rev}, tree {here}: {len(found)} rows, '
          f'{len(todo)} theorems checked; '
          + ', '.join(f'{o} {n}' for o, n in sorted(counts.items())) + f' (logs in {runs}); '
          f'{len(prior)} rows and {len(done)} checks of an earlier run at the revision reused')
    for m in sorted(per):
        print(f'search, {m} mode: ' + ', '.join(f'{k} {per[m].get(k, 0)}' for k in SCOPES))
    return 0


def searched(state: pathlib.Path) -> dict[tuple[str, str, str], tuple[str, str]]:
    """searched.tsv's proved rows by (sha256, kernel, revision): each only while its theorem file
    hashes to its name and the kept file's copy beside it to the row's digest (else not read)."""
    f = state / 'searched.tsv'
    out = {}
    for r in read_tsv_text(f.read_text()) if f.is_file() else []:
        if r.get('outcome') != CHECK_OK:
            continue
        t = theorem_path(state, r['sha256'], r['theorem'])
        if sha_of(t) != r['theorem'] or sha_of(t.parent / r['file']) != r['sha256']:
            continue
        out[(r['sha256'], r['kernel'], r['revision'])] = (
            CHECK_OK, f'{r["reason"]}: its theorem checked by Lean (search/{r["sha256"]}/'
                      f'{r["theorem"]}.lean: safe_at at that launch, zero-filled memory, not the '
                      f'test\'s launch or data, and work, some thread stores there)')
    return out


def applied(attempts: list[dict], pr: dict) -> list[dict]:
    """The attempt rows with `searched`'s outcomes applied to each row not already proved: its
    outcome `proved`, its reason the attempt's without the clause that no launch is chosen, then
    the searched witness's."""
    out = []
    for a in attempts:
        k = (a.get('sha256'), a.get('kernel'), a.get('revision'))
        if a.get('outcome') == CHECK_OK or k not in pr:
            out.append(a)
            continue
        o, why = pr[k]
        out.append(dict(a, outcome=o, reason=UNCHOSEN.sub('', a.get('reason', '')) + '; ' + why))
    return out


def part_search(env: dict) -> dict:
    """The self-test's part (scripts/safe_sweep_test.py): `shard_rows` drops a cut row and the
    header; `UNCHOSEN` removes the three modes' clauses; `applied` proves an unproved row at its
    key and leaves a proved one and another key's as they are; `mode_of` reads the three modes and
    no other; `scope` gives each class; `stuck` reads Lean's stuck term; `unique` keeps a key's
    first row."""
    check = env['check']
    t = '\t'.join(SEARCH_HEAD) + '\n' + '\t'.join('abcdefg') + '\n' + 'a\tb\n'
    check('search: shard_rows', shard_rows(t), ['\t'.join('abcdefg')])
    check('search: UNCHOSEN', [UNCHOSEN.sub('', r) for r in [
        'the mode applies (4 blocks, 2 paths): x; no admitted launch, arguments and memory are '
        'chosen',
        'a loop at block %5; the walk mode applies (9 blocks): x; no launch, arguments, memory or '
        'fuel are chosen',
        'collective calls (@b 1) in 1 block: x, and the run mode applies: y; no launch, '
        'arguments, memory, fuel or phases are chosen']],
        ['the mode applies (4 blocks, 2 paths): x', 'a loop at block %5; the walk mode applies '
         '(9 blocks): x', 'collective calls (@b 1) in 1 block: x, and the run mode applies: y'])
    a = [{'sha256': 's', 'kernel': 'k', 'revision': 'r', 'outcome': 'automation failure',
          'reason': 'the mode applies: x; no admitted launch, arguments and memory are chosen'},
         {'sha256': 's', 'kernel': 'k', 'revision': 'r', 'outcome': CHECK_OK, 'reason': 'y'},
         {'sha256': 't', 'kernel': 'k', 'revision': 'r', 'outcome': 'automation failure',
          'reason': 'z'}]
    check('search: applied', applied(a, {('s', 'k', 'r'): (CHECK_OK, 'w')}),
          [dict(a[0], outcome=CHECK_OK, reason='the mode applies: x; w'), a[1], a[2]])
    check('search: mode_of', [mode_of(r) for r in [
        'the mode applies (4 blocks, 2 paths): x', 'a loop at block %5; the walk mode applies (9 '
        'blocks): x', 'calls of defined functions (@f 1) in 1 block: x, and the run mode applies: '
        'y', 'outside the fragment: x']], ['paths', 'walk', 'run', None])
    check('search: scope', [scope(o, w) for o, w in [
        (CHECK_OK, 'the searched witness `w`' + EVERY.format(n='n')), (CHECK_OK, 'the searched '
         'witness `w`'), ('automation failure', 'the witness search: x'),
        ('automation failure', 'the witness: the check failed: x')]], SCOPES)
    check('search: stuck', [stuck('e\nReduction got stuck at\n  match\n    f  x\nnext:1:2: e'),
                            stuck('error: x')], [' (reduction stuck at `match f x`)', ''])
    check('search: unique', unique(['a\tb\tc\t1', 'a\tb\tc\t2', 'a\tb\td\t3']),
          ['a\tb\tc\t1', 'a\tb\td\t3'])
    return {}
