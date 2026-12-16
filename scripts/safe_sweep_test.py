"""The self-test of safe_sweep.py (the breadth sweep's steps): `self_test` checks them on the cases
safe_sweep.py's docstring lists and returns 1 unless each gives its expected result. `python3
scripts/safe_sweep.py --self-test` (the gate's command) runs it, as does `python3
scripts/safe_sweep_test.py`. The checks are in the modules beside this one, by step:
sweep_test_keep.py (keep's crediting rules, keep and corpus), sweep_test_compile.py (compile),
sweep_test_order.py (order and the call graph), sweep_test_table.py (table and attempt) and
sweep_test_witness.py, sweep_test_bind.py, sweep_test_closure.py, sweep_test_layout.py,
sweep_test_edges.py, sweep_test_complete.py, sweep_test_host.py, sweep_test_ints.py and
sweep_test_may.py (the witness step) and sweep_test_deps.py (a compile's record), each a few parts
(functions of a dict `env`: the self-test's `check`, `result` and `S`, and the values earlier
parts return); `self_test` runs the parts in the order of `BEFORE`, `INSIDE` (in one temporary
directory, `env['o']`) and `AFTER`."""
import sys

from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)
import sweep_test_bind
import sweep_test_closure
import sweep_test_compile
import sweep_test_complete
import sweep_test_deps
import sweep_test_edges
import sweep_test_host
import sweep_test_ints
import sweep_test_keep
import sweep_test_layout
import sweep_test_may
import sweep_test_order
import sweep_test_scope
import sweep_test_table
import sweep_test_witness
import sweep_search

# the number of checks `self_test` runs (each call of its `check`, a check in a loop once per
# round) at the tree that last added one: a run of fewer fails, so a check removed or skipped
# is seen; a change that adds checks raises it to the new count
FLOOR = 504

# the parts, in the order their checks run: before the temporary directory, in it, after it
BEFORE = (sweep_test_keep.part_names, sweep_test_compile.part_targets,
          sweep_test_order.part_launches, sweep_test_table.part_rows, sweep_test_order.part_graph,
          sweep_test_table.part_counts, sweep_test_order.part_states,
          sweep_test_witness.part_witness, sweep_test_bind.part_statements,
          sweep_test_bind.part_names, sweep_search.part_search)
INSIDE = (sweep_test_compile.part_child, sweep_test_keep.part_step, sweep_test_keep.part_identity,
          sweep_test_deps.part_deps,
          sweep_test_compile.part_signals, sweep_test_keep.part_cut,
          sweep_test_compile.part_versions, sweep_test_table.part_attempt,
          sweep_test_witness.part_check, sweep_test_witness.part_proofs,
          sweep_test_witness.part_run, sweep_test_bind.part_cached,
          sweep_test_bind.part_wrappers, sweep_test_bind.part_bindings,
          sweep_test_closure.part_closure, sweep_test_layout.part_layout,
          sweep_test_order.part_producer,
          sweep_test_bind.part_nearest, sweep_test_bind.part_forms,
          sweep_test_bind.part_roots, sweep_test_bind.part_entry,
          sweep_test_bind.part_imports, sweep_test_scope.part_views,
          sweep_test_scope.part_scopes, sweep_test_scope.part_callers,
          sweep_test_scope.part_own, sweep_test_scope.part_boundary,
          sweep_test_scope.part_sure, sweep_test_scope.part_handle,
          sweep_test_scope.part_star, sweep_test_edges.part_invoked,
          sweep_test_edges.part_sites, sweep_test_edges.part_submodule,
          sweep_test_edges.part_noreturn, sweep_test_edges.part_target,
          sweep_test_complete.part_complete, sweep_test_complete.part_order,
          sweep_test_complete.part_with, sweep_test_complete.part_implicit,
          sweep_test_host.part_host, sweep_test_ints.part_compare, sweep_test_ints.part_typed,
          sweep_test_ints.part_ranges, sweep_test_ints.part_floats, sweep_test_ints.part_operands,
          sweep_test_complete.part_runner,
          sweep_test_may.part_more, sweep_test_may.part_reached)
AFTER = (sweep_test_table.part_picks,)


def self_test() -> int:
    """Runs each check (`check`: the result a step or function gives on a case, against the
    expected one), printing each failure; then prints `self-test: N checks run, M failed` and
    returns 1 when a check failed or fewer than `FLOOR` ran, else 0."""
    bad = ran = 0
    # the steps' module, whose globals they read: a fake in a part replaces a function or a
    # path there, so the steps call it, and restores it after
    S = sys.modules[cmd_compile.__module__]

    def check(what, got, want):
        nonlocal bad, ran
        ran += 1
        if got != want:
            print(f'FAIL {what}: got {got!r}, want {want!r}')
            bad += 1

    def result(f, *a):
        # what a step returns, or the error it raises (`raised <type>: <message>`): a step a
        # case expects refused that goes on, and fails on the case's state, fails that check
        # instead of ending the self-test
        try:
            return f(*a)
        except Exception as e:
            return f'raised {type(e).__name__}: {e}'
    env = {'check': check, 'result': result, 'S': S}
    for part in BEFORE:
        env.update(part(env))
    with tempfile.TemporaryDirectory() as d:
        env['o'] = pathlib.Path(d)
        # the compiles' toolchain: a fake venv (`sweep_test_deps.fake_venv`) named by MOJO, so
        # each compile records one (`toolchain_refused`)
        mojo = os.environ.get('MOJO')
        os.environ['MOJO'] = str(sweep_test_deps.fake_venv(env['o'] / 'toolchain'))
        try:
            for part in INSIDE:
                env.update(part(env))
        finally:
            os.environ.pop('MOJO') if mojo is None else os.environ.update(MOJO=mojo)
    for part in AFTER:
        env.update(part(env))
    if ran < FLOOR:
        print(f'FAIL the floor: {ran} checks run, fewer than FLOOR, {FLOOR} (a check removed or '
              'skipped)')
    print(f'self-test: {ran} checks run, {bad} failed')
    return 1 if bad or ran < FLOOR else 0


if __name__ == '__main__':
    sys.exit(self_test())
