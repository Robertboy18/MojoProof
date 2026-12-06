"""The functions of a test file that Mojo may run, the call graph's entries (sweep_graph.py's
`Graph.entries` and `Graph.sure_entries`, whose chains of calls start at these): its top-level
`main`, and the `test_` functions the pinned test runner's discovery selects (`entry_sets`), sure
entries only when `main` runs the pinned suite on a sure span (`sure_stmts`, `suite_pinned`)."""
import re

# the pinned test runner's discovery (Mojo/stdlib/std/testing/suite.mojo at modular 483e1348):
# `TestSuite.discover_tests[__functions_in_module()]()` (:504) registers, of the module's
# functions, each whose name starts with `test_` (:492) and whose type is `_Test.fn_type`,
# `def() thin raises` (:406, :493), and raises for a `test_` function of another type (:495-499),
# so that no test runs; a `test_` function the runner registers runs when `main` runs the suite
DISCOVERY = re.compile(r'\bTestSuite\s*\.\s*discover_tests\s*\[\s*__functions_in_module\s*\(\s*\)'
                       r'\s*\]')
CONFORMING = re.compile(r'(?:def|fn)\s+test_\w*\s*\(\s*\)\s*raises\s*:')
# a statement that runs the discovery's suite at once, of no argument (`entry_sets`): the
# suite a temporary, so no statement can `skip[f]` a test of it or filter it before `run()` (:682)
RUN_SUITE = re.compile(r'TestSuite\s*\.\s*discover_tests\s*\[\s*__functions_in_module\s*\(\s*\)'
                       r'\s*\]\s*\(\s*\)\s*\.\s*run\s*\(\s*\)')


def entries(g, test: str) -> list[str]:
    """The functions of the test file at `test` that Mojo may run, sorted: its top-level
    `main` (a `def` or `fn` at the file's top level, not a type's), and, when a `main`'s body
    names the pinned test runner's discovery (`DISCOVERY`), each top-level function the
    runner's rule selects (`test_` names, each `def() raises` with no parameter: `CONFORMING`;
    one of another signature makes the discovery raise, so none is selected); [] when there is
    no `main` (a file the reader finds no entry of: its rows are a `source candidate`). The
    call graph's chains start at these (`walk`), not at every function of the file; those
    sure to run are `sure_entries`'."""
    return entry_sets(g, test)[1]


def sure_entries(g, test: str) -> list[str]:
    """The entries of the test file at `test` (`entries`) that run each time it runs: `main`,
    and the `test_` functions the discovery selects only when `main` runs the suite on a
    must-edge (`entry_sets`); the chains of must-edges start at these only (`walk`)."""
    return entry_sets(g, test)[0]


def entry_sets(g, test: str) -> tuple[list[str], list[str]]:
    """(`sure_entries`, `entries`) of the test file at `test`, computed once. The selected
    `test_` functions are sure entries only when a statement of `main`'s body sure to run
    (`sure_spans`, a `main` of one definition) is the runner's (`runner`: the whole statement
    `RUN_SUITE`, its `TestSuite` the pinned one), the pinned runner's discovery of
    the module's functions with no argument then its `run()` with no argument (no
    `cli_args`, no `skip_all`, and a suite that no statement can `skip[f]` or filter before
    it runs, Mojo/stdlib/std/testing/suite.mojo at modular 483e1348: `discover_tests` :504,
    `skip` :549, `run` :682, the filters :562), and its `TestSuite` is the pinned one
    (`sweep_scope.pin_check` of `PINNED_SUITE`: the import that binds it at that statement
    is `from std.testing import TestSuite`, and the file it reaches is the pinned suite.mojo
    at its digest); otherwise they are may-entries (a suite of a `skip`, a `skip_all`, a
    filter, a run under a branch or never). The runner runs each one it registers in turn,
    a raising one caught (`generate_report` :631, its loop :656 and `try` :663-665), when the
    test runs with no command-line argument (the filters `--only` and `--skip` it parses from
    `argv()`, :484, :566-586): a row's condition names that selection of its test
    (`sweep_complete.SELECTED`)."""
    if test in g._entry_sets:
        return g._entry_sets[test]
    g.text(test)
    code, ind = g.code.get(test, []), g.ind.get(test, [])
    top = [(q, d, j, k) for q, d, j, k in g.nodes.get(test, [])
           if '.' not in q and d < len(ind) and ind[d] == 0]
    mains = [n for n in top if n[0] == 'main']
    if not mains:
        g._entry_sets[test] = ([], [])
        return [], []
    out, tests = {'main'}, set()
    if any(DISCOVERY.search('\n'.join(code[d:k])) for _, d, _, k in mains):
        found = [n for n in top if n[0].startswith('test_')]
        if all(CONFORMING.fullmatch(' '.join(code[d:j + 1]).split(':', 1)[0].strip() + ':')
               for _, d, j, _ in found):
            tests = {q for q, *_ in found}
    sure = out | tests if tests and len(mains) == 1 and any(
        runner(g, test, o, s) for o, s in sure_stmts(g, test, 'main')) else out
    g._entry_sets[test] = (sorted(sure), sorted(out | tests))
    return g._entry_sets[test]


def test_order(g, test: str) -> tuple[list[tuple[str, int]], bool]:
    """The `test_` functions the discovery of the test file at `test` selects (`entry_sets`), each
    (its name, the line from 1 of its `def`), in the order the pinned runner runs them, and
    whether that order is read. `__functions_in_module()` gives the module's functions in the
    order they are declared (Mojo/docs/site/releases/v0.25.7.md:77-91 at modular 483e1348: the
    intrinsic `equivalent to Tuple(foo, bar)`; the standard library's test of it,
    Mojo/stdlib/test/compile/test_functions_in_module.mojo:28-44, expects declaration order across
    a `comptime` declared between the functions), `_register_tests` registers them in that
    tuple's order (Mojo/stdlib/std/testing/suite.mojo :486-499, a `comptime for` over its
    indices; `test` appends each, :541-547) and `generate_report` runs them in turn (:656, `for
    test in self.tests`); the order is not read (False) when a selected name has two or more
    definitions at the file's top level."""
    sel = set(entry_sets(g, test)[1]) - {'main'}
    ind = g.ind.get(test, [])
    defs = [(q, d + 1) for q, d, _, _ in g.nodes.get(test, [])
            if q in sel and d < len(ind) and ind[d] == 0]
    return sorted(defs, key=lambda x: x[1]), len(defs) == len({q for q, _ in defs})


def sure_stmts(g, test: str, name: str) -> list[tuple[int, str]]:
    """The statements sure to run each time the top-level function `name` of the file at
    `test` runs (`Graph.out`'s `sure_spans` of its body), each (its code offset in the file,
    its text in the logical view): none for a name of no definition or two or more."""
    g.out((test, name))
    c = g.cut((test, name))
    return [(o, s) for o, s in g.sure_at.get((test, name), [])
            if c is None or o < g.bodies[test, name][2] + c[0]]


def runner_at(s: str) -> int | None:
    """The offset in the statement `s` (its text in a body's logical view) of the pinned runner's
    statement it is (`RUN_SUITE` matching the whole statement, its indent aside: a `TestSuite`
    of no prefix, `FakeTestSuite.discover_tests[...]().run()` none, and nothing else run in it),
    else None."""
    t = s.strip()
    return len(s) - len(s.lstrip()) if t and RUN_SUITE.fullmatch(t) else None


def runner(g, test: str, at: int, s: str) -> bool | None:
    """The one check of a statement as the pinned runner's, which discovery (`entry_sets`) and a
    call's completion (`sweep_complete.items`, `completion`) both read: None when the statement
    `s` at the code offset `at` of the file at `test` is no runner's statement (`runner_at`: its
    calls are items as any statement's); else whether its `TestSuite` is the pinned one where it
    is written (`suite_pinned` at the name's own offset). A runner's statement that fails the
    check is a call of unknown completion, and its tests are may-entries."""
    x = runner_at(s)
    return None if x is None else suite_pinned(g, test, at + x)


def suite_pinned(g, test: str, at: int) -> bool:
    """Whether `TestSuite` at the code offset `at` of the file at `test` is the pinned test
    runner's (`sweep_scope.pin_check`, the one check of every pinned name, of `PINNED_SUITE`
    over this graph's files, the import `from std.testing import TestSuite`)."""
    from sweep_scope import Env, PINNED_SUITE, Src, pin_check
    s = Src(g.text(test) or '', test)
    s.graph = g
    return pin_check(Env(s, at, {}), 'TestSuite', ('std.testing',),
                     PINNED_SUITE['TestSuite'], toolchain=False) is None
