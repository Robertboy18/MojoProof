"""Which statements of a function's body run (the call graph's, sweep_graph.py's, which imports
every name of this module, and the witness reader's): the logical statements' view of the code
(`statement_view`, `logical`), the statements sure to run each time a body runs (`sure_spans`,
a decided `comptime if`'s compiled suite among them), a body that never returns (`halts`, over
its statements' nesting, `statements`), the `comptime if` on the pinned target predicate the
compile decides (`TARGET_IF`) and the pinned functions read by their meaning (`PINNED_CALLS`)."""
import re
import typing

# a branch suite's header (`SUITE_KINDS`, `comptime` or `@parameter` before it): `if`, `elif`,
# `else`, `for`, `while`, `with`, `try`, `except`, `finally`, `match`, `case` and `guard`, not a
# name of that spelling assigned or read as a value (`match = 1`, `case.x`)
SUITE = re.compile(r'[ \t]*(?:(?:comptime|@parameter)[ \t]+)?(?:if|elif|else|for|while|with|try|'
                   r'except|finally|match|case|guard)\b(?![ \t]*(?:=(?!=)|\.))')

# the keywords a compound statement's header starts with, after a `comptime` or `@parameter` or
# neither (the pinned library's forms: `if`, `elif`, `else`, `for`, `while`, `with`, `try`,
# `except`, `finally`, `def`, `fn`, `struct`, `trait`, `__extension`, `match`, `case`, `guard
# ... else:`, `comptime if`, `comptime for`, `comptime match`, `comptime guard ... else:`,
# `@parameter if`, `@parameter for`): a statement may follow its colon on its logical line
# (`if c: ref r = n`, `comptime if c: ref r = n`)
COMPOUND = ('if', 'elif', 'else', 'for', 'while', 'with', 'try', 'except', 'finally', 'def', 'fn',
            'struct', 'trait', '__extension', 'match', 'case', 'guard')
HEADER = re.compile(r'[ \t]*(?:(?:comptime|@parameter)[ \t]+)?([A-Za-z_]\w*)')
# a backslash that ends a line (spaces between allowed): the line continues on the next one
CONTINUED = re.compile(r'\\[ \t]*\n')


def statement_view(t: str, opened: list[int]) -> str:
    """The code `t` (`opened`: the bracket depth at each offset) as its logical statements, each
    starting a line of its own, every offset kept: a line break inside brackets is a space (a
    header or a statement across lines is one line: `if (a and\n b): n += 4`), a `;` outside
    brackets is a line break, and so is the colon of a compound statement's header (`HEADER`,
    `COMPOUND`) that another statement follows on its logical line (`if c: ref r = n`,
    `comptime if c: ref r = n`). Every line-anchored pattern of the witness reader's `Src` reads
    this view (`BIND`, `TUPLE`, `ASSIGN`, `FOR`, `DEF`, `LOOP`, `WRITE`, `FOR_ALL`, `REF_BIND`,
    `CASE`, `WITH`, `MOJO_IMPORT`, the definitions `Src.pins` reads and the statements of
    `Src.statements`), so `var unused = 0; ref r = n` and `if c: ref r = n` are references to
    `n`, and so do the graph's import patterns (`FROM`, `WHOLE`: `Graph.imports_of`), so
    `var unused = 0; from b import k` imports `k`. A backslash that ends a line outside brackets
    joins the next line to it (the backslash and the line break are spaces), as a line break inside
    brackets does, so every scan that pairs a callee with its argument list reads this view
    (`callee_expr`, `Src.called`, the write check, the graph's calls in `Graph.out`): `(bump) \\`
    then `(n)` on the next line is a call of `(bump)`, and so is `((bump)` then `(n))`."""
    v = ['\n' if c == ';' and opened[i] <= 0 else ' ' if c == '\n' and opened[i] > 0 else c
         for i, c in enumerate(t)]
    for m in CONTINUED.finditer(t):
        if opened[m.start()] <= 0:
            v[m.start()] = v[m.end() - 1] = ' '
    j = 0
    while j < len(v):
        k = next((i for i in range(j, len(v)) if v[i] == '\n'), len(v))
        w = HEADER.match(''.join(v[j:k]))
        c = next((i for i in range(j + w.end(), k) if v[i] == ':' and opened[i] <= 0 and
                  v[i + 1:i + 2] != ['=']), None) if w and w.group(1) in COMPOUND else None
        if c is not None and ''.join(v[c + 1:k]).strip():
            v[c] = '\n'
            k = c
        j = k + 1
    return ''.join(v)


def logical(t: str) -> str:
    """`statement_view` of the code `t`, its bracket depths counted from its start."""
    opened, depth = [], 0
    for c in t:
        opened.append(depth)
        depth += (c in '([{') - (c in ')]}')
    return statement_view(t, opened)


# a statement after which no later statement of a body is sure to run (`sure_spans`), at any
# depth: one that may leave the body (`return`, `raise`) or a loop that may not end (`while`)
LEAVES = re.compile(r'[ \t]*(?:(?:comptime|@parameter)[ \t]+)?(?:return|raise|while)\b'
                    r'(?![ \t]*(?:=(?!=)|\.))')
# a word that makes part of a statement run only sometimes: a short-circuit operand (`and`,
# `or`), a conditional expression or a comprehension (`if`, `else`, `for`), a function value
# (`lambda`)
CONDITIONAL = re.compile(r'\b(?:and|or|if|else|for|lambda)\b')
# the tokens `chained` reads: a string (its contents not read), a shift or an arrow (no
# comparison), a comparison (`==` `!=` `<` `>` `<=` `>=`, `in`, `not in`, `is`, `is not`), a
# bracket, and a token that ends an expression's run of operands (`,` `;` `:` `=`, a word
# operator or keyword that no comparison's operand holds)
CHAIN_TOKEN = re.compile(r'(?P<str>"[^"\n]*"|\'[^\'\n]*\'|`[^`\n]*`)|(?P<skip><<=|>>=|<<|>>|->|'
                         r'[-+*/%&|^@]=)|(?P<cmp><=|>=|==|!=|<|>|\bnot[ \t]+in\b|'
                         r'\bis[ \t]+not\b|\bin\b|\bis\b)|(?P<open>[(\[{])|(?P<close>[)\]}])|'
                         r'(?P<cut>[,;:=]|\b(?:and|or|not|if|else|for|lambda|return|yield)\b)')


def chained(s: str) -> int | None:
    """The offset in the statement `s` (a logical view's line, `logical`) of the second
    comparison of its first comparison chain, or None for no chain: two comparisons in one run
    of operands, at one bracket depth with no `,`, `;`, `:`, `=` or word operator between them
    (`a < b < c`, `0 < n <= m`). Mojo reads `a < b < c` as `(a < b) and (b < c)`, its middle
    operand run once (Mojo/docs/site/manual/operators.mdx :160 at modular 483e1348), so the
    comparisons after the first, and their operands, run only when the ones before them hold: a
    short-circuit operand, as an `and`'s is (`CONDITIONAL`); what is before the second
    comparison (`a < b`, and the start of the statement) runs whenever the statement does."""
    runs = [0]
    for m in CHAIN_TOKEN.finditer(s):
        k = m.lastgroup
        if k == 'open':
            runs.append(0)
        elif k == 'close':
            if len(runs) > 1:
                runs.pop()
        elif k == 'cut':
            runs[-1] = 0
        elif k == 'cmp':
            runs[-1] += 1
            if runs[-1] > 1:
                return m.start()
    return None


def conditional(s: str) -> bool:
    """Whether part of the statement `s` runs only sometimes: a word of `CONDITIONAL` in it, or a
    comparison chain (`chained`)."""
    return bool(CONDITIONAL.search(s)) or chained(s) is not None


def sure_spans(body: str, view: str, decided: dict[int, bool] | None = None,
               entered: typing.Callable[[str], object] | None = None
               ) -> list[tuple[int, int]]:
    """The extents (start and end offsets) of the statements of a function's body `body` (its
    logical view `view`, `logical`: a statement a line, and a one-line suite's statement after its
    header's colon on a line of its own, every offset kept) that run each time the body runs,
    in order: each at the body's top level (on a line of the code, after a line break or a `;`
    of such a line, its indent the first statement's: not after a compound header's colon, so
    `if c: g()` is a suite's), not a compound statement's header (`SUITE`, `HEADER` of
    `COMPOUND`: `if`, `for`, `while`, `with`, `try`, ..., `comptime` or `@parameter` before it),
    without a part that runs only sometimes (`conditional`: a short-circuit operand, a conditional
    expression, a comprehension, a `lambda`; of a statement with a chained comparison and none of
    these, its part before the chain's second comparison, `chained`: `first() < middle()` of
    `first() < middle() < last()`), and before every statement, at
    any depth, that may leave the body or not end (`LEAVES`: `return`, `raise`, `while`; a `return`
    itself runs). A call or launch outside these is a may-edge (`Graph.out`): it may not run. With
    `decided` (the body offset of each `comptime if` the compile decides -> which branch it
    compiles, True the `if` suite and False the `else` one: `Graph.decides`), the statements of a
    suite such an `if` does not compile (`dropped`) are not read at all, so a `return`, `raise` or
    `while` there ends no span, and the statements of its compiled suite (its lines on lines of
    their own, at its first statement's indent, by these rules again, a decided `comptime if` in it
    included) run when the header does: the header at a level of statements that run (control
    reaches it on a sure span) and the suite the `if`'s, or the `else` that ends the chain (an
    `elif` before it: no suite of the chain), never a one-line suite after the header's colon. With
    `entered` (a `with` header's text -> its one context manager's call, or None:
    `sweep_complete.entered`), the suite of a `with` of one call runs when the header does, by the
    same rules (its header at a level of statements that run, a suite on lines of its own): the
    `with` runs its manager's call and that value's `__enter__`, each a call of the body that may
    not return (`sweep_complete.items`, kind `enter`), which `Graph.cut` reads like any other, so
    the suite's edges are must-edges only when both return."""
    out, levels, top, j, pend = [], [], False, 0, None
    gone = dropped(body, view, decided)
    while j <= len(view):
        k = view.find('\n', j)
        k = len(view) if k < 0 else k
        s = view[j:k]
        if s.strip() and not any(a <= j < b for a, b in gone):
            sep = body[j - 1] if j else '\n'
            ind = len(s) - len(s.lstrip())
            h = HEADER.match(s)
            word = h.group(1) if h else None
            if sep == '\n':
                levels = levels or [ind]
                while len(levels) > 1 and ind < levels[-1]:
                    levels.pop()
                if pend is not None:      # (indent, the suite compiled, the chain's clause)
                    lv, take, phase = pend
                    if ind < lv or (ind == lv and word not in ('elif', 'else')):
                        pend = None
                    elif ind == lv:
                        pend = (lv, take, 'done' if phase == 'done' or word == 'elif' else 'else')
                    elif levels[-1] == lv and take == phase:
                        levels.append(ind)
                top = ind == levels[-1]
            elif sep != ';':
                top = False
            if top and decided and word == 'if' and sep == '\n' and \
                    (v := decided.get(j)) is not None:
                pend = (ind, 'if' if v else 'else', 'if')
            elif top and entered is not None and word == 'with' and sep == '\n' and \
                    entered(s) is not None:
                pend = (ind, 'with', 'with')
            elif top and not SUITE.match(s) and not (h and word in COMPOUND) and \
                    not CONDITIONAL.search(s):
                c = chained(s)
                out.append((j, k if c is None else j + c))
            if LEAVES.match(s):
                break
        j = k + 1
    return out


# a statement that ends every path through it: `raise` (not a name of that spelling assigned or
# read as a value)
RAISE = re.compile(r'[ \t]*raise\b(?![ \t]*(?:=(?!=)|\.))')
# a statement after which the body returns: `return`
RETURN = re.compile(r'[ \t]*return\b(?![ \t]*(?:=(?!=)|\.))')
# a loop that ends only by a statement of its suite that leaves it: `while True`
FOREVER = re.compile(r'[ \t]*while[ \t]+(?:True|\([ \t]*True[ \t]*\))[ \t]*:?[ \t]*$')
# a statement that leaves a loop's suite: `break`, `return`
LEAVE_LOOP = re.compile(r'\b(?:break|return)\b')
# a statement after which the rest of its loop's suite is not run: `break`, `continue`
SKIP_REST = re.compile(r'[ \t]*(?:break|continue)\b(?![ \t]*(?:=(?!=)|\.))')
# a `comptime if` (or `@parameter if`) on the pinned target predicate, alone on its header's
# line, its suite on the lines after it: `comptime if has_accelerator():`, `comptime if not
# has_accelerator():` (group 1 the `not`, group 2 the name)
TARGET_IF = re.compile(r'[ \t]*(?:comptime|@parameter)[ \t]+if[ \t]+(not[ \t]+)?'
                       r'(has_accelerator)[ \t]*\([ \t]*\)[ \t]*:[ \t]*$')
# the pinned functions the call graph reads by their meaning (Mojo/stdlib/std at modular
# 483e1348, each path and SHA-256 of its file; a call binds one when the graph resolves it to a
# definition of that name in that file at that digest, `Graph.pinned`): `abort` (os.mojo :233,
# :326, :342, each `-> Never`), a call of which never returns (`Graph.never`); `has_accelerator`
# (info.mojo :1795, `is_gpu() or _accelerator_arch() != ""`, :1801, the second the target
# accelerator's name, :997-1009), True in every compile of the sweep, which names a target
# accelerator (tools/mojoc.sh passes `--target-accelerator <arch>`, the kept file's target, its
# kept.tsv `arch`), so a `comptime if` on it compiles the same suite for every kept file
# (`Graph.decides`)
PINNED_CALLS = {
    'abort': ('Mojo/stdlib/std/os/os.mojo',
              '8bf90357ba63d0d0f4cafd97458ac173086eddfd9d9cefb03b486646a248ba35'),
    'has_accelerator': ('Mojo/stdlib/std/sys/info.mojo',
                        'e628f9fac877c4d7d0a35c39873f27dfa96ff9e9fcf8913e66f2d705c6384c73'),
}


def statements(body: str, view: str) -> list[tuple[int, int, float]]:
    """The logical statements of a function's body `body` (its view `view`, `logical`), each
    (start, end, depth): the depth the indent of a statement on a line of its own, that of the
    statement before it for one after a `;`, and a half more than its header's for a one-line
    suite's statement after a compound header's colon (`if c: raise` is the `if`'s suite)."""
    out, j = [], 0
    while j <= len(view):
        k = view.find('\n', j)
        k = len(view) if k < 0 else k
        s = view[j:k]
        if s.strip():
            sep = body[j - 1] if j else '\n'
            last = out[-1][2] if out else 0.0
            out.append((j, k, float(len(s) - len(s.lstrip())) if sep == '\n' else
                        last if sep == ';' else last + 0.5))
        j = k + 1
    return out


def dropped(body: str, view: str, decided: dict[int, bool] | None) -> list[tuple[int, int]]:
    """The extents (from its first statement's start to its last's end) of each suite a decided
    `comptime if` does not compile (`decided`: the body offset of each such header, on a line of
    its own, -> True when its `if` suite is compiled, False when its `else` one is,
    `Graph.decides`), in order: for True, every clause after the `if` suite (each `elif` and the
    `else`, its header and its suite, a one-line suite after its colon among them); for False,
    the `if` suite (an `elif` after it, and the `else` after that, may be compiled: read as any
    `if`'s). No statement of these is compiled, so none runs: the one reading of a decided
    `comptime if` that `sure_spans`, `halts` and `sweep_complete`'s `items` and `simple` share."""
    if not decided:
        return []
    st, out = statements(body, view), []

    def past(y: int, d: float) -> int:
        while y < len(st) and st[y][2] > d:
            y += 1
        return y
    for x, (a, _, d) in enumerate(st):
        if (v := decided.get(a)) is None:
            continue
        y = past(x + 1, d)
        if v is False:
            if y > x + 1:
                out.append((st[x + 1][0], st[y - 1][1]))
            continue
        z = y
        while z < len(st) and st[z][2] == d and (h := HEADER.match(view[st[z][0]:st[z][1]])) \
                and h.group(1) in ('elif', 'else'):
            z = past(z + 1, d)
        if z > y:
            out.append((st[y][0], st[z - 1][1]))
    return out


def halts(body: str, view: str, stops: set[int], decided: dict[int, bool] | None = None) -> bool:
    """Whether every path through a function's body `body` (its own lines, a nested function's
    not among them, `fn_parts`; its logical view `view`, `statements`) ends at a statement that
    never completes, so the body never returns: a `raise` (`RAISE`), a `while True` whose suite
    has no `break` or `return` (`FOREVER`, `LEAVE_LOOP`), a statement with a call that never
    returns (its offset in `stops`: the pinned `abort`, a function that halts, `Graph.never`)
    and no part that runs only sometimes (`conditional`), a `return` of such a statement
    among them (`return stop()`: the call never returns, so the `return` is not reached), or an
    `if` (`comptime` or `@parameter` before it allowed) with an `else` each of whose suites
    halts; and no path
    reaches a `return`, at any depth of the body's suites, every branch of an `if` and every
    suite of another compound statement (`for`, `with`, `try`, `except`, `match`, ...) taken as
    a path. Every compound statement but such an `if` and `while True` may complete, and the
    body after it is read on; a suite's statements after a `break` or `continue` (`SKIP_REST`)
    are not on its path. With `decided` (`Graph.decides`), a suite a decided `comptime if` does
    not compile is on no path (`dropped`), and its compiled suite is always taken: the `if` halts
    when that suite does."""
    gone = dropped(body, view, decided)
    st = [x for x in statements(body, view) if not any(a <= x[0] < b for a, b in gone)]
    decided = decided or {}

    def end(i: int, d: float) -> int:
        while i < len(st) and st[i][2] >= d:
            i += 1
        return i

    def suite(i: int, d: float) -> tuple[str | None, int]:
        return block(i, st[i][2]) if i < len(st) and st[i][2] > d else (None, i)

    def block(i: int, d: float) -> tuple[str | None, int]:
        """The statements from `i` at depth `d`: `'return'` if a path through them reaches a
        `return`, else `'halt'` if every path ends at a statement that never completes, else
        None (a path may complete); and the index after them."""
        while i < len(st) and st[i][2] >= d:
            a, b, sd = st[i]
            s = view[a:b]
            h = HEADER.match(s)
            word = h.group(1) if h else None
            if sd > d:
                i += 1
            elif RETURN.match(s):     # `return stop()`: the call never returns, nor the body
                halt = any(a <= o < b for o in stops) and not conditional(s)
                return 'halt' if halt else 'return', end(i, d)
            elif RAISE.match(s):
                return 'halt', end(i, d)
            elif SKIP_REST.match(s):
                return None, end(i, d)
            elif FOREVER.match(s):
                if suite(i + 1, d)[0] == 'return':
                    return 'return', end(i, d)
                if not any(LEAVE_LOOP.search(view[x:y])
                           for x, y, _ in st[i + 1:end(i + 1, d + .1)]):
                    return 'halt', end(i, d)
                i = end(i + 1, d + .1)
            elif word == 'if':          # a decided one: its compiled suite always taken
                v = decided.get(a)
                (got, i), other = suite(i + 1, d), v is True
                outs = [got] if v is not False else []
                while i < len(st) and st[i][2] == d and \
                        (w := HEADER.match(view[st[i][0]:st[i][1]])) and \
                        w.group(1) in ('elif', 'else'):
                    other = w.group(1) == 'else'
                    got, i = suite(i + 1, d)
                    outs.append(got)
                if 'return' in outs:
                    return 'return', end(i, d)
                if other and outs and all(o == 'halt' for o in outs):
                    return 'halt', end(i, d)
            elif word in COMPOUND or SUITE.match(s):
                if suite(i + 1, d)[0] == 'return':
                    return 'return', end(i, d)
                i = end(i + 1, d + .1)
            elif any(a <= o < b for o in stops) and not conditional(s):
                return 'halt', end(i, d)
            else:
                i += 1
        return None, i
    return block(0, st[0][2])[0] == 'halt' if st else False


def may_kind(body: str, view: str, o: int,
             entered: typing.Callable[[str], object] | None = None,
             decided: dict[int, bool] | None = None) -> str:
    """Why the call or launch at offset `o` of a function's body `body` (its logical view `view`,
    `statements`) is in no statement sure to run (`sure_spans`), in the words a source
    candidate's refusal names it with: under the suite of the innermost compound statement
    holding it (``under `if` ``, `elif`, `else`, `for`, `while`, `with`, `try`, `except`, ...,
    `comptime` or `@parameter` before it kept), in a compound statement's header (``in the header
    of `while` ``), after a statement that may leave the body or a loop that may not end (``after
    `return` ``, `raise`, `while`: `LEAVES`), or in a statement part of which runs only sometimes
    (a short-circuit operand, a conditional expression, a chained comparison: `conditional`); ''
    when none holds. A `with` of one call (`entered`, `sure_spans`') holds no suite on lines of its
    own apart from its own level, so the compound statement named is the one outside it; its
    one-line suite after the header's colon (`with E: g()`, never opened) is under it. So is the
    compiled suite of a decided `comptime if` (`decided`: its header's offset -> True for the `if`
    suite, False for the `else` one that directly follows it, `Graph.decides`): a call in it is
    named by its own kind (in a short-circuit operand, after a `return`) or by the statement outside
    the `comptime if`, not by the suite that is compiled."""
    st = statements(body, view)
    at = [i for i, (a, _, _) in enumerate(st) if a <= o]
    if not at:
        return ''
    i = at[-1]
    need = st[i][2]

    def word(a: int, b: int) -> tuple[str | None, str]:
        h = HEADER.match(view[a:b])
        return (h.group(1), ' '.join(view[a:a + h.end()].split())) if h else (None, '')
    decided = decided or {}

    def compiled(x: int, w: str | None) -> bool:
        # the statement `x` is the header of a decided `comptime if`'s compiled suite: the `if`
        # itself (True), or an `else` whose statement before it at its depth is the `if` (False)
        if w == 'if':
            return decided.get(st[x][0]) is True
        y = next((y for y in range(x - 1, -1, -1) if st[y][2] <= st[x][2]), None)
        return w == 'else' and y is not None and st[y][2] == st[x][2] and \
            word(*st[y][:2])[0] == 'if' and decided.get(st[y][0]) is False
    for x in range(i - 1, -1, -1):
        a, b, d = st[x]
        if d < need:
            w, full = word(a, b)
            if (w in COMPOUND and w not in ('def', 'fn', 'struct', 'trait', '__extension') or
                    SUITE.match(view[a:b])) and not (
                        need - d >= 1 and (w == 'with' and entered is not None and
                                           entered(view[a:b]) is not None or compiled(x, w))):
                return f'under `{full}`'
            need = d
    w, full = word(*st[i][:2])
    if w in COMPOUND and w not in ('def', 'fn', 'struct', 'trait', '__extension') or \
            SUITE.match(view[st[i][0]:st[i][1]]):
        return f'in the header of `{full}`'
    for a, b, _ in st[:i]:
        if LEAVES.match(view[a:b]):
            return f'after `{word(a, b)[1]}`'
    if conditional(view[st[i][0]:st[i][1]]):
        return 'in a short-circuit operand or a conditional expression'
    return ''
