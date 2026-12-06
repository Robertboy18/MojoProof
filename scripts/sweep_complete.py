"""How a call on a function's body completes, for the call graph's sure spans (sweep_graph.py's
`Graph.must`, `Graph.cut`, `Graph.noreturn`, `Graph.may_edges`) and the witness reader's chain and
condition (sweep_witness.py): one function, `completion`, decides it for every scan. A sure edge
is reached when every call its body makes before it returns normally; each call the reader passes
has one of four completions:

1. returns (`RETURNS`, no condition): the callee is resolved to one body the reader reads
   (`Graph.bodies`), and every call that body makes on any path returns (or is the pinned
   library's, then a condition), with no `raise` and no `while` loop on any path (`simple`): a
   least fixed point over the definitions read (`returns`), so a function that calls itself is not
   read as returning (it may not end); every branch of an `if` counts, the reader decides none;
2. never returns (`NEVER`): the pinned `abort`, or a body `halts` reads as never returning
   (`Graph.never`): the span ends there;
3. pinned (`RETURNS` with the call as its condition): the callee is the pinned library's
   (`pinned_call`: a function defined in a pinned file at its digest, `pinned_node`; a name the
   reader reads by its pinned meaning where `sweep_scope`'s one check of it passes, the pinned
   `DeviceContext`, `DeviceBuffer` and `HostBuffer` types, `Dim`, `TileTensor`, `row_major`,
   `Idx`, the standard library's casts, `print`, `range`, `ceildiv` and std.random's `seed` and
   `rand`; or a method called on a value whose type `Src.type_of` reads as one of the three
   pinned types at its digest, `ctx.compile_function` among them, in a file with no
   `__extension`; an implicit call on such a value or on the pinned `Int`, `ctx == c`, `n + 1`,
   `sweep_implicit`): the span goes on under the condition that it returns normally, and the
   call joins the row's condition (`condition`), named (callee, file, line);
4. unknown (`UNKNOWN`): any other call (a resolved function not shown to return, such as one that
   raises under an `if`; a call the graph does not resolve; a method of a value of no pinned type;
   a call of a call's result, `f().g()`; a launch on a receiver of no pinned type; an implicit
   call whose receiver is a value of no pinned type, `d[k]` of a `Dict`, `n + 1` of an `n` whose
   type `Src.type_of` does not read):
   the edges after it are may-edges, and a source candidate's refusal names it first, `a call
   of unknown completion`.

A statement's calls run in evaluation order (`items`, `before`): the calls in a call's arguments,
left to right and innermost first, then the call itself, so each call is ordered by the offset
after its argument list (`Graph.ends`): in `publish(die())` `die` runs first, and in `f(g(), h())`
`g`, then `h`, then `f`. A call in a compile-time parameter list (`f[g()](x)`) or in a `comptime`
or `@parameter` statement runs at compile time, never at the test's run, and is no item; nor is a
call in a suite a decided `comptime if` does not compile (`sweep_flow.dropped`). A `raise`
statement's calls are items as any statement's (`raise publish(die())`: `die`, then `publish`,
then the statement leaves the body, `sure_spans`, `halts`), so a launch in `publish` is sure only
when `die` returns. A statement's implicit calls (`sweep_implicit.forms`: a subscript, an
operator, an augmented assignment, a value's truth, a `for` loop's iteration, a collection
literal) are items too, each after the calls of its operands: one returns when its operands are
constant (and a `for` over the pinned `range`), is pinned on a value of a pinned type, and is
otherwise of unknown completion; the forms it does not scan (a destructor, a copy or a move, a
`with` statement's `__exit__`, an implicit conversion) are its module docstring's list. The
pinned runner's statement (the whole statement `RUN_SUITE`: the discovery, then `run()`,
`sweep_entries.runner`) is one item, pinned when its `TestSuite` is the pinned one where it is
written; a statement that only holds such a text is read as any other."""
import bisect
import re

import sweep_entries
import sweep_implicit

from sweep_flow import RAISE, dropped, statements

# a name's characters from its first (the launching method's name at a launch, `launch_calls`)
WORD_RE = re.compile(r'\w+')

RETURNS, NEVER, UNKNOWN = 'returns', 'never', 'unknown'
# a statement that runs at compile time (its calls are no items of the run): `comptime ...`,
# `@parameter ...`
COMPTIME = re.compile(r'[ \t]*(?:comptime|@parameter)\b(?![ \t]*(?:=(?!=)|\.))')
# a `while` loop's header at any depth: a loop the reader does not read to end
WHILE = re.compile(r'[ \t]*(?:(?:comptime|@parameter)[ \t]+)?while\b(?![ \t]*(?:=(?!=)|\.))')
# a call of a call's or a subscript's result (`f().g(`, `a[i].g(`): no name the graph binds
CHAINED = re.compile(r'[)\]][ \t]*\.[ \t]*([A-Za-z_]\w*)[ \t]*[\[(]')
# the receiver of a launch, before its `.enqueue_function`
RECEIVER = re.compile(r"(?<![\w.])([A-Za-z_]\w*)[ \t]*\.[ \t]*$")
# a `with` statement's header (not a name of that spelling assigned or read as a value)
WITH = re.compile(r'[ \t]*with\b(?![ \t]*(?:=(?!=)|\.))')
# a `with` header's one context manager, a call (`entered`): `with`, the callee's name, ...
WITH_CALL = re.compile(r'[ \t]*with[ \t]+([A-Za-z_]\w*)')
# ... and after its argument list, `as <name>` or nothing, then the header's colon (none where
# the view breaks a one-line suite's header at it, `statement_view`)
WITH_REST = re.compile(r'[ \t]*(?:as[ \t]+[A-Za-z_]\w*[ \t]*)?:?[ \t]*$')
# the pinned types whose `__enter__` the reader reads as the pinned library's (`entered`,
# `completion`): `DeviceContext` (device_context.mojo :968 at modular 483e1348, `def
# __enter__(var self) -> Self`, which returns `self^`, :989, no `raises`)
ENTER = ('DeviceContext',)


def entered(s: str) -> tuple[str, int] | None:
    """The context manager of the `with` statement `s` (a statement of a logical view,
    `statement_view`), when it is one call (`with E:` or `with E as x:`, `E` a name, its
    compile-time parameters allowed, then its argument list, `invocation`): (the callee's name,
    its offset in `s`); else None (`with x:`, two managers, `with f().g() as x:`). A `with`
    statement runs `E`, then `x`'s `__enter__`, then its suite: the suite of a top-level `with`
    of one call is at the `with`'s level (`sure_spans`), and its `__enter__` is a call of its body
    (`items`, kind `enter`), so the suite is on a sure span only when `E` and its `__enter__`
    return (`completion`: a call of a pinned type of `ENTER`, its `__enter__` pinned)."""
    from sweep_graph import invocation  # (sweep_graph imports this module)
    if not (m := WITH_CALL.match(s)):
        return None
    _, p, e = invocation(s, m.end())
    if p is None or e < 0 or not WITH_REST.match(s, e):
        return None
    return m.group(1), m.start(1)


def items(g, node: tuple[str, str]) -> list[tuple[int, int, str, object]]:
    """The calls `node`'s body (one definition read, `Graph.bodies`) makes, in evaluation order,
    computed once: (its order key, `before`: the offset after its argument list in the body; its
    offset; its kind; what it calls): `call` (an invoked call the graph resolves, `Graph.events`:
    the nodes it binds), `blind` (one it does not resolve, `Graph.blind_at`: the name as written),
    `launch` (a launch site, `Graph.sites`: its receiver's name and method, `ctx.enqueue_function`,
    or None), `implicit` (an implicit call, `sweep_implicit.forms`: its label, `d.__getitem__`,
    and its verdict; keyed by the end of its operands, its offset their last character's),
    `chained` (a call of a call's or a subscript's result: its name, keyed by the end of its
    own argument list), `suite` (the pinned runner's statement, `RUN_SUITE`: its statement's
    end), `enter` (a `with` statement's `__enter__`, `WITH`: keyed by its header's end, after the
    manager's calls; its offset the statement's, and (the offset of the manager's callee, its
    name) when it is one call, `entered`, else (None, the header's text)). None of a node of no
    body read."""
    if node in g._items:
        return g._items[node]
    g.out(node)
    if node not in g.bodies:
        g._items[node] = None
        return None
    from sweep_graph import WORD, invocation  # (sweep_graph imports this module)
    body, view, base = g.bodies[node]
    ends, params = g.ends.get(node, {}), g.params.get(node, [])
    gone = dropped(body, view, g.decides.get(node))

    def key(o: int) -> int:
        return before(g, node, o)
    st = statements(body, view)
    starts = [a for a, _, _ in st]

    def stmt(o: int) -> tuple[int, int]:
        x = max(bisect.bisect_right(starts, o) - 1, 0)
        return st[x][:2] if st else (0, len(view))

    def run_time(o: int) -> bool:
        a, b = stmt(o)
        return not COMPTIME.match(view[a:b]) and not any(p < o < q for p, q in params) and \
            not any(x <= o < y for x, y in gone)
    suites = {(a, b) for a, b, _ in st if sweep_entries.runner_at(view[a:b]) is not None}
    out = []
    for o, kind, ts, _, inv in g.events.get(node, []):
        if kind == 'call' and inv and ts and o in ends:
            out.append((key(o), o, 'call', ts))
    for o, _, q, _ in g.blind_at.get(node, []):
        if o in ends:
            out.append((key(o), o, 'blind', q))
    for o in g.sites.get(node, []):
        r = RECEIVER.search(view, stmt(o)[0], o)
        out.append((key(o), o, 'launch',
                    r.group(1) + '.' + WORD.match(view, o).group() if r else None))
    for m in CHAINED.finditer(view):
        e = invocation(view, m.end() - 1)
        if e[1] is not None:
            out.append((e[2] if e[2] > 0 else m.start(1), m.start(1), 'chained', m.group(1)))
    for a, b, _ in st:
        if WITH.match(view[a:b]):
            w = entered(view[a:b])
            out.append((b, a, 'enter', (a + w[1], w[0]) if w else
                        (None, ' '.join(view[a:b].split()).rstrip(':')[:60])))
    kind_of, pinned_name = operand_kinds(g, node[0], base)
    for a, b, _ in st:
        if run_time(a) and (a, b) not in suites:
            out += [(k, o, 'implicit', (lab, v))
                    for k, o, lab, v in sweep_implicit.forms(view, a, b, kind_of, pinned_name)]
    out = [x for x in out if run_time(x[1]) and stmt(x[1]) not in suites]
    out += [(b, a, 'suite', a) for a, b in suites if run_time(a)]
    g._items[node] = sorted(out)
    return g._items[node]


def operand_kinds(g, path: str, base: int):
    """`sweep_implicit.forms`' readers of the body at code offset `base` of the file at `path`:
    a name token's kind by its nearest binding where it is written (`sweep_scope.nearest_binding`:
    `lit` for a `comptime` or `alias` declaration of an integer literal with no type written,
    `cint` for another or a compile-time parameter of a function or a struct's whose type
    `Src.type_of` reads as the pinned `Int`, in a file with no `__extension`, `const` for any
    other of these or a struct; `int` for any other value whose type `Src.type_of` reads as the
    pinned `Int`, and
    `pinned` for one it reads as another pinned type, each in a file with no `__extension`;
    `value` for any other value, two bindings among them; an imported name's kind where its
    module binds it, `imported`; `type` for a definition's, a type's or no binding, a name the
    file does not bind as a value), and whether the name written at a token is the pinned
    library's (`pinned_call`: a `range`; a float cast of `FLOATS` only in a file with no
    `__extension`, which could add a method to the pinned SIMD its value's operators are read
    from)."""
    from sweep_scope import FLOATS, PINNED, VALUE_KINDS, lit_decl, nearest_binding
    s = src_of(g, path)
    ext = '__extension' in (g.text(path) or '')
    seen: dict = {}

    def kind_of(t) -> str:
        if (key := (t.text, base + t.a)) in seen:
            return seen[key]
        b = nearest_binding(s, base + t.a, t.text, g)
        k = 'value' if b.kind == 'many' else 'lit' if lit_decl(b) else 'const' if \
            b.kind == 'struct' else ('cint' if not ext and s.type_of(t.text, base + t.a) ==
                                     'Int' else 'const') if \
            b.kind == 'decl' and b.what[4] in ('comptime', 'alias') or \
            b.kind == 'param' and any(p is b.what[1] for p in b.what[0]['cparams']) else \
            ('value' if ext else 'int' if (ty := s.type_of(t.text, base + t.a)) == 'Int' else
             'pinned' if ty in PINNED else 'value') if b.kind in VALUE_KINDS else \
            imported(g, path, b.what[1], b.what[2]) if b.kind == 'import' and \
            b.what[0] == 'from' else imported(g, path, b.what[0], t.text) if \
            b.kind == 'star' else 'type'
        seen[key] = k
        return k

    def pinned_name(t) -> bool:
        return not (ext and t.text in FLOATS) and pinned_call(g, path, base + t.a, t.text)
    return kind_of, pinned_name


def imported(g, path: str, mod: str, name: str, seen: frozenset = frozenset()) -> str:
    """The kind (`operand_kinds`) of `name` imported from the module `mod` by the file at `path`:
    `value` where that module's file binds it at its top level by a `var` (`Graph.top_aliases`:
    a run-time value, so its subscript is `__getitem__`), `const` where by a `comptime` or
    `alias` only (a compile-time value: its subscript with a run-time value in its brackets is
    an index at the run, not a parameter list), each followed through that file's own `from`
    import of the name (a re-export) and, where that file imports no such name, through its `*`
    imports (`from a import *`: `value` where one of their modules gives `value`, else `const`
    where one gives `const`); `value` where the module has no file the graph reads (its kind not
    read: its subscript a call that may fail); `type` for any other (a definition, a type, a
    module, an import of two targets: its subscript a parameter list)."""
    f = g.module(mod, path)
    if f is None or g.text(f) is None:
        return 'value'
    if (f, name) in seen:
        return 'type'
    if (tops := g.top_aliases(f, name)):
        words = {m.group(1) for l in tops for m in re.finditer(
            r'(?:^|;)\s*(comptime|alias|var)\s+' + re.escape(name) + r'\b', g.code[f][l])}
        return 'value' if 'var' in words or not words else 'const'
    names = g.binds(f)[0]
    if isinstance(names.get(name), tuple):
        return imported(g, f, *names[name], seen | {(f, name)})
    if name not in names:
        kinds = {imported(g, f, m, name, seen | {(f, name)}) for m in g.binds(f)[2]}
        return 'value' if 'value' in kinds else 'const' if 'const' in kinds else 'type'
    return 'type'


def line_of(g, node: tuple[str, str], o: int) -> int:
    """The line (from 1) of the body offset `o` of `node` in its file."""
    return bisect.bisect_right(g.at[node[0]], g.bodies[node][2] + o)


def pinned_node(g, t: tuple[str, str]) -> bool:
    """Whether node `t` is defined in a pinned file at its digest: a file of
    `sweep_scope.pinned_files`, the pinned test runner's (`PINNED_SUITE`) or one of
    `PINNED_CALLS` (the digest of the bytes the graph read, `Graph.read`, else of the text, a
    self-test's tree)."""
    from sweep_scope import PINNED_SUITE, pinned_files, sha
    from sweep_flow import PINNED_CALLS
    pins = {**pinned_files(), **dict(PINNED_SUITE.values()), **dict(PINNED_CALLS.values())}
    if t[0] not in pins or (text := g.text(t[0])) is None:
        return False
    return (g.read[t[0]][1] if t[0] in g.read else sha(text)) == pins[t[0]]


def src_of(g, path: str):
    """The witness reader's `Src` of the file at `path`, over the graph's files (`Src.graph`), made
    once."""
    if path not in g._srcs:
        from sweep_scope import Src
        s = Src(g.text(path) or '', path)
        s.graph = g
        g._srcs[path] = s
    return g._srcs[path]


def pinned_call(g, path: str, at: int, q: str) -> bool:
    """Whether the call of the name `q` as written at the code offset `at` of the file at `path`,
    a call the graph does not resolve, is the pinned library's (`sweep_scope`'s one check of each
    name the reader reads by its pinned meaning): a constructor of a pinned type (`Src.pins`),
    `Dim` (`dim_pinned`), a name of `PINNED_NAMES` (`pinned_why`), a name of the standard
    library's the reader reads (`STD`, `std_name`), a method called on a value whose type
    `Src.type_of` reads as a pinned type of `PINNED_SRC` (the pinned file defines its methods; a
    method it does not define does not compile), in a file with no `__extension` (which could add
    one), or a method of the pinned `TestSuite` (`pin_check` of `PINNED_SUITE`)."""
    from sweep_scope import (Env, PINNED_METHODS, PINNED_NAMES, PINNED_SRC, PINNED_SUITE, STD,
                             dim_pinned, pin_check, pinned_why, std_name)
    s, (first, _, rest) = src_of(g, path), q.partition('.')
    env = Env(s, at, {})
    if rest:
        if '.' in rest:
            return False
        if first == 'TestSuite':
            return pin_check(env, 'TestSuite', ('std.testing',), PINNED_SUITE['TestSuite'],
                             toolchain=False) is None
        ty = s.type_of(first, at) or ''
        return rest in PINNED_METHODS.get(ty, ()) or \
            ty in PINNED_SRC and '__extension' not in (g.text(path) or '')
    if q in PINNED_SRC:
        return s.pins(q, at)
    if q == 'Dim':
        return dim_pinned(env) is None
    if q in PINNED_NAMES:
        return pinned_why(env, q) is None
    return q in STD and std_name(env, q) is None


def completion(g, node: tuple[str, str], it: tuple, never=None, ret=None
               ) -> tuple[str, frozenset]:
    """The completion of the call `it` (`items`) of `node`'s body, with its condition (the pinned
    calls, each (callee, path, line), that must return normally for it to): (`NEVER`, {}) when
    every node it binds never returns (`never`, by default `Graph.never`); (`RETURNS`, the calls)
    when every node it binds is a pinned function (`pinned_node`: the call itself) or returns
    (`ret`, by default `returns`: the conditions inside it), or it is a pinned call the graph
    does not resolve (`pinned_call`), a launch on a value of the pinned `DeviceContext`, or the
    pinned runner's statement, or the `__enter__` of a `with` whose one manager is a constructor of
    a pinned type of `ENTER` (`Src.pins` where it is written; the constructor itself one more
    item), or an implicit call `sweep_implicit` reads as returning (no condition) or as pinned
    (the form itself, `ctx.__eq__`); else (`UNKNOWN`, {}). The one rule every scan of a body's calls
    reads (`Graph.cut`, `Graph.must`, `Graph.noreturn`, `returns`, `condition`)."""
    never = g.never if never is None else never
    ret = (lambda t: returns(g, t)) if ret is None else ret
    _, o, kind, what = it
    path, at = node[0], g.bodies[node][2] + o
    here = (path, line_of(g, node, o))
    if kind == 'call':
        if all(never(t) for t in what):
            return NEVER, frozenset()
        cond = set()
        for t in what:
            if pinned_node(g, t):
                cond.add((re.sub(r'#[0-9]+', '', t[1]), *here))
            elif (r := ret(t)) is not None:
                cond |= r
            else:
                return UNKNOWN, frozenset()
        return RETURNS, frozenset(cond)
    if kind == 'blind' and pinned_call(g, path, at, what):
        return RETURNS, frozenset({(what, *here)})
    if kind == 'launch' and what is not None and pinned_call(g, path, at, what):
        return RETURNS, frozenset({(what, *here)})
    if kind == 'suite' and g.runner(path, at, g.bodies[node][1][o:it[0]]):
        return RETURNS, frozenset({('TestSuite.discover_tests().run', *here)})
    if kind == 'implicit' and what[1] != sweep_implicit.UNKNOWN:
        return RETURNS, frozenset({(what[0], *here)} if what[1] == sweep_implicit.PINNED else ())
    if kind == 'enter' and what[0] is not None and what[1] in ENTER and \
            src_of(g, path).pins(what[1], g.bodies[node][2] + what[0]):
        return RETURNS, frozenset({(label(it), *here)})
    return UNKNOWN, frozenset()


def label(it: tuple) -> str:
    """The name a call `it` (`items`) is named by in a refusal and a condition: the callee's
    name or names, `TestSuite` for the pinned runner's statement, `<callee>().__enter__` for a
    `with` statement's `__enter__` (``the __enter__ of `<header>` `` when its manager is no one
    call)."""
    _, _, kind, what = it
    if kind == 'call':
        return ', '.join(sorted({re.sub(r'#[0-9]+', '', t[1]) for t in what}))
    if kind == 'suite':
        return 'TestSuite'
    if kind == 'implicit':
        return what[0]
    if kind == 'enter':
        return what[1] + '().__enter__' if what[0] is not None else \
            f'the __enter__ of `{what[1]}`'
    return str(what or 'a launch on no named receiver')


def simple(g, node: tuple[str, str]) -> bool:
    """Whether `node`'s body (one definition read) has no `raise` and no `while` loop on any path
    (`statements`, at any depth): the first test of `returns`."""
    if node not in g.bodies:
        return False
    body, view, _ = g.bodies[node]
    gone = dropped(body, view, g.decides.get(node))
    return not any((RAISE.match(view[a:b]) or WHILE.match(view[a:b])) and
                   not any(x <= a < y for x, y in gone) for a, b, _ in statements(body, view))


def returns(g, node: tuple[str, str]) -> frozenset | None:
    """The condition under which a call of `node` returns normally (the pinned calls its body and
    the bodies it calls make, `completion`), or None when it is not shown to return: computed once
    for the nodes its calls reach, together, as a least fixed point (none assumed to return, then
    each `simple` body whose every call returns or is pinned, until none changes), so a recursion
    is never read as returning."""
    if node in g._returns:
        return g._returns[node]
    part, todo = set(), [node]
    while todo:
        if (n := todo.pop()) in part or n in g._returns:
            continue
        part.add(n)
        todo.extend(g.out(n)[0])
    got: dict = {}
    cand = {n for n in part if simple(g, n)}

    def ret(t):
        return got.get(t) if t in part else g._returns.get(t)
    changed = True
    while changed:
        changed = False
        for n in sorted(cand - set(got)):
            cond = set()
            for it in items(g, n) or []:
                k, c = completion(g, n, it, ret=ret)
                if k != RETURNS:
                    break
                cond |= c
            else:
                got[n] = frozenset(cond)
                changed = True
    for n in part:
        g._returns[n] = got.get(n)
    return g._returns[node]


def cut(g, node: tuple[str, str], never=None) -> tuple[int, int, int, str, str] | None:
    """The first call of `node`'s body, in evaluation order (`items`), that is not shown to return
    (`completion` `NEVER` or `UNKNOWN`), or None: (the body offset of the logical statement that
    holds it, its own offset, its key (`before`: the offset after its argument list), its
    completion, the callee's name or names). The calls and launches after it in evaluation
    order are not on a sure span (`Graph.must`); the call itself runs, and so do those its
    arguments make."""
    for it in items(g, node) or []:
        k, _ = completion(g, node, it, never)
        if k != RETURNS:
            view = g.bodies[node][1]
            return view.rfind('\n', 0, it[1]) + 1, it[1], it[0], k, label(it)
    return None


def before(g, node: tuple[str, str], o: int) -> int:
    """The evaluation key of the call or launch at body offset `o` of `node` (`Graph.ends`: the
    offset after its argument list; its own offset when it has none)."""
    return g.ends.get(node, {}).get(o, o)


def chain_nodes(g, test: str, hit) -> set:
    """The nodes on the chains of must-edges (`Graph.must`) from the sure entries of the test
    file at `test` (`Graph.sure_entries`) to a launch of a node `hit` accepts."""
    start = {(test, q) for q in g.sure_entries(test)}
    seen, todo = set(start), list(start)
    while todo:
        for c in g.must(todo.pop())[0]:
            if c not in seen:
                seen.add(c)
                todo.append(c)
    on = {n for n in seen if any(hit(x) for x in g.must(n)[1])}
    grow = True
    while grow:
        grow = False
        for n in seen - on:
            if g.must(n)[0] & on:
                on.add(n)
                grow = True
    return on


def condition(g, test: str, hit) -> list[tuple]:
    """The row's condition: the pinned calls (callee, path, line) on the chains of must-edges
    from the sure entries of the test file at `test` to a launch of a node `hit` accepts
    (`chain_nodes`), each call before the chain's last edge out of its body (`items`,
    `completion`: a pinned call, and the pinned calls inside a function that returns; that edge
    a must-edge, `Graph.must_at`, so never after a call not shown to return), sorted; [] when
    the chains pass none (an empty condition). The enqueue call itself is no item of it
    (`launch_calls`): the condition is that of the test reaching that call with its arguments.
    A chain that starts at a `test_` function the pinned runner discovered (a sure entry other
    than `main`) is reached through `main`: its condition holds `main`'s pinned calls before the
    runner's statement and the discovery's (`runner_path`), then, after the pinned calls, the
    test's selection (name, path, line, `SELECTED`: the runner's command-line filters skip it
    not) and the earlier tests (name, path, line, `TERMINATES`): those the runner runs before
    it, in the order of `sweep_entries.test_order`, each of which must end for the runner to
    reach it (every other selected test when that order is not read)."""
    on, out, tests = chain_nodes(g, test, hit), set(), set()
    for n in on:
        if n not in g.bodies:
            continue
        last = max([before(g, n, o) for o, kind, ts, sure, _ in g.events.get(n, [])
                    if g.must_at(n, o, sure) and
                    (kind == 'call' and ts & on or kind == 'launch' and any(hit(x) for x in ts))]
                   or [0])
        for it in items(g, n) or []:
            if it[0] < last or it[2] == 'launch' and it[0] == last:
                k, c = completion(g, n, it)
                if k == RETURNS and not (it[2] == 'launch' and it[0] == last):
                    out |= c
    found = sorted(q for q in set(g.sure_entries(test)) - {'main'} if (test, q) in on)
    if found:
        before_run = runner_path(g, test)
        if before_run is None:
            from sweep_scope import Unresolved
            raise Unresolved(f'no sure runner\'s statement in main of {test} reaches the '
                             f'discovered {", ".join(found)}')
        out |= before_run
        order, known = sweep_entries.test_order(g, test)
        for q in found:
            first = min((l for n, l in order if n == q), default=0)
            tests.add((q, test, min(g.node_lines((test, q)) or {0}), SELECTED))
            tests |= {(n, test, l, TERMINATES) for n, l in order
                      if n != q and (not known or l < first)}
    return sorted(out, key=lambda x: (x[1], x[2], x[0])) + sorted(tests, key=lambda x: x[2])


def runner_path(g, test: str) -> frozenset | None:
    """The condition of `main` of the test file at `test` reaching the pinned runner and of the
    runner reaching a test it discovered (`condition`): the pinned calls of `main`'s items before
    its first runner's statement on a sure span (`sweep_entries.runner`, `sure_stmts`), each
    returning (a call before it of another completion leaves no runner sure: None), and the
    discovery's (`DISCOVERS`, pinned, which registers the tests before any runs: suite.mojo at
    modular 483e1348 :504), not the run's return, which comes after the test ran (`run` raises at
    :698 when a test failed; the statement's item `completion` reads, the whole run returning,
    is the condition of a call after it, not of a test it runs); the run reaches a test when its
    command-line filters skip it not (:651, :657, the selection item of the condition,
    `SELECTED`) and the tests before it end: it runs each registered test in turn, :656, a test
    that raises caught, :663-665; the `except` catches a raise, not a test that never ends nor
    one that aborts the process (the earlier tests' item, `TERMINATES`); None for none."""
    m = (test, 'main')
    its = items(g, m)
    if not its:
        return None
    base = g.bodies[m][2]
    sure = {o for o, t in g.sure_stmts(test, 'main') if g.runner(test, o, t)}
    out: set = set()
    for it in its:
        k, c = completion(g, m, it)
        if it[2] == 'suite' and k == RETURNS and base + it[1] in sure:
            return frozenset(out | {(DISCOVERS, p, l) for _, p, l in c})
        if k != RETURNS:
            return None
        out |= c
    return None


# the overload of the pinned `DeviceContext.enqueue_function` a launch the witness reads
# resolves to (`sweep_scope.launches`; device_context.mojo at modular 483e1348, `LAUNCHING`): its
# kernel in its brackets (`enqueue_function[k](..., grid_dim=..., block_dim=...)`) the one of
# :2703, declared `raises` at :2726, its docstring's `Raises:` at :2772 (the compilation or the
# launch fails); a handle (`enqueue_function(h, ...)`, a `DeviceFunction` `compile_function`
# gives) the one of :2544, `raises` at :2557, `Raises:` at :2592 (the launch fails). Each may
# raise, also after the kernel is submitted (the CUDA context checks the stream after the launch
# in its synchronous mode, MLRT/lib/Driver/DeviceContext/CUDA/CUDADeviceContext.cpp:1709, :1711),
# so the call's return is neither necessary nor sufficient for the launch: the claim
# (`launch_text`) is the request alone
OVERLOAD = {'[': (2703, 2726, 2772), '(': (2544, 2557, 2592)}
DEVICE_CONTEXT = 'max/mojo/max/_driver/max_license/device_context_dispatch/device_context.mojo'


def launch_calls(g, test: str, hit) -> list[tuple[str, str, int, str]]:
    """The enqueue calls of a node `hit` accepts on the chains of must-edges from the sure entries
    of the test file at `test` (`chain_nodes`), each a must-edge of its body (`Graph.must_at`: in
    a statement sure to run, before the body's first call not shown to return, or that call, so
    not an enqueue after a call of unknown completion; a node with none reports none): (the
    callee as written, `ctx.enqueue_function`, `items`' `label`; the path; the line; the form,
    `[` for the kernel in its brackets, `(` for a handle, the key of `OVERLOAD`), sorted."""
    out = set()
    for n in chain_nodes(g, test, hit):
        if n not in g.bodies:
            continue
        view = g.bodies[n][1]
        ats = {o for o, kind, ts, sure, _ in g.events.get(n, [])
               if kind == 'launch' and any(hit(x) for x in ts) and g.must_at(n, o, sure)}
        for it in items(g, n) or []:
            if it[2] == 'launch' and it[1] in ats:
                e = it[1] + len(WORD_RE.match(view, it[1]).group())
                form = view[e:].lstrip()[:1]
                out.add((label(it), n[0], line_of(g, n, it[1]), form))
    return sorted(out, key=lambda x: (x[1], x[2], x[0]))


# the row's condition in words (`condition_text`): of pinned calls, and of none; and the claim of
# its enqueue call (`launch_text`)
COND = 'the test reaches this enqueue call with these arguments if these pinned calls return ' \
    'normally: '
EMPTY = 'the test reaches this enqueue call with these arguments on a chain that passes no ' \
    'pinned call (an empty condition)'
LAUNCHED = 'the test makes this enqueue request at this grid and block; the witness observes ' \
    'neither the kernel\'s submission nor its completion, and the call can raise after ' \
    'submitting it'
# the fourth kind of a condition's item (`condition`, `runner_path`): a test the pinned runner runs
# before the discovered test that reaches the launch, which must end (return or raise) for the
# runner to reach it
TERMINATES = 'terminates'
EARLIER = '; these earlier tests terminate: '
# the fifth: the discovered test that reaches the launch, which the runner's command-line filters
# must not skip (`--only`, `--skip`, parsed from `argv()`: suite.mojo :484, :651, :657 at modular
# 483e1348); and the pinned call of the runner's statement whose return the test's run follows
# (the discovery, :504; the run itself returns only after every test ran)
SELECTED = 'selected'
SELECTS = '; the runner runs these tests, its command-line filters (suite.mojo :651, :657 at ' \
    'modular 483e1348) skipping none: '
DISCOVERS = 'TestSuite.discover_tests'


def condition_text(cond: list[tuple]) -> str:
    """The row's condition in words (witness.tsv's `# condition` line, proofs.tsv's reason): its
    pinned calls, then the discovered tests the runner must select (`SELECTED`, `SELECTS`), then
    the earlier tests that must terminate (`TERMINATES`, `EARLIER`)."""
    calls = [c for c in cond if len(c) == 3]
    ran = [c for c in cond if len(c) == 4 and c[3] == SELECTED]
    tests = [c for c in cond if len(c) == 4 and c[3] == TERMINATES]
    return (COND + ', '.join(f'{n} at {p}:{l}' for n, p, l in calls) if calls else EMPTY) + \
        (SELECTS + ', '.join(f'{n} at {p}:{l}' for n, p, l, _ in ran) if ran else '') + \
        (EARLIER + ', '.join(f'{n} at {p}:{l}' for n, p, l, _ in tests) if tests else '')


def launch_text(calls: list[tuple[str, str, int, str]]) -> str:
    """The claim of the row's enqueue calls in words (witness.tsv's `# launch` line, proofs.tsv's
    reason): each call (callee, file:line) and the line of the overload it resolves to that
    declares it raises (`OVERLOAD`), then `LAUNCHED`; '' for none read."""
    def one(n: str, p: str, l: int, form: str) -> str:
        if form not in OVERLOAD:
            return f'{n} at {p}:{l}'
        d, r, doc = OVERLOAD[form]
        return (f'{n} at {p}:{l}, the overload at {DEVICE_CONTEXT}:{d} at modular 483e1348 '
                f'(declared raises at :{r}, its raising documented at :{doc})')
    return '; '.join(one(*c) for c in calls) + ': ' + LAUNCHED if calls else ''
