"""The program of the witness step's process: safe_sweep.py's `witness_entry` runs this file from
the read-only snapshot of the reader's files (`python3 -I -B -S <snapshot>/scripts/sweep_run.py
<arguments>`: no other path, no environment, no site initialization, so no `.pth` file or
`sitecustomize` runs, nor imports a module, before this file), which imports the snapshot's reader,
refuses the step when a module of the reader's manifest the process holds is not the snapshot's
file (`sweep_proofs.foreign`; `cmd_witness`, given the snapshot as its code, checks it again before
it writes witness.tsv and proofs.tsv), prints its revision, then runs its `cmd_witness` with the
snapshot as its code and `sweep_deps.deps_changed` as the compile evidence's check. The file is one of the reader's files (sweep_proofs.py's
`READER_FILES`), so the reader revision proofs.tsv records moves with a change to it alone. Its
one argument is a JSON object of the step's state, src, lib, prefix, rev, root, limit, wrap,
max_threads and code (the snapshot's directory)."""
import json
import pathlib
import sys


def path(x: str | None) -> pathlib.Path | None:
    """`x` as a path, None for None."""
    return None if x is None else pathlib.Path(x)


def main(arg: str) -> int:
    """The witness step at the arguments `arg` (the JSON object of the module docstring), run with
    the reader of the snapshot `code`; returns `cmd_witness`'s exit."""
    a = json.loads(arg)
    sys.path.insert(0, a['code'] + '/scripts')
    import sweep_deps
    import sweep_witness
    c = path(a['code'])
    if (why := sweep_witness.foreign(c)):
        print(f'witness: {why}; nothing checked', flush=True)
        return 1
    print(f'witness: the reader at {sweep_witness.reader(c)}, run from a read-only snapshot of its '
          'files', flush=True)
    return sweep_witness.cmd_witness(path(a['state']), path(a['src']), path(a['lib']), a['prefix'],
                                     a['rev'], path(a['root']), a['limit'], a['wrap'],
                                     a['max_threads'], sweep_deps.deps_changed, None, c)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
