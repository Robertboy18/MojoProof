#!/usr/bin/env python3
"""The launch reading and the call graph of the sweep (scripts/safe_sweep.py, which imports every
name of this module, its steps and its self-test reading them there): the functions a Mojo file
defines (`local_defs`, and as the graph's nodes `file_defs`, with the scope rule of
`line_depths`, `line_indents` and `scope_end`), the names each function's scopes bind (`def_scopes`,
`scope_names`, `bound_names`), the launches a file writes and the name each launches
(`launch_sites`, `launch_target` through `alias_at`, `body_launches`, `file_launches`), the
static call graph over the test files and the library (`Graph`), the universe functions a test
file reaches through it (`reached`, read back from order.tsv by `reach_entries` and
`parse_reached`, each chain written once, `order_cells`, `reach_cells`) and its own functions
it launches (`Graph.own_launches`), the compile order of the `order` step (`order`), order.tsv's
format line with the revision of the code that writes the graph (`order_line`, `producer`,
`format_refused`, `order_refused`) and its `# read` lines, the files it read with their digests
(`read_source`, `file_digest`, `read_entries`, `sources_changed`)."""
import bisect
import collections
import hashlib
import io
import itertools
import pathlib
import posixpath
import re
import sys
import typing

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import kernel_universe  # noqa: E402  (read only: its launch scanner)


def local_defs(text: str) -> set[str]:
    """The names of the functions a Mojo file defines itself (`kernel_universe.DEF`, outside
    comments and strings)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    return {m.group(1) for line in lines if (m := kernel_universe.DEF.match(line))}


# the pinned DeviceContext's methods that run a function (device_context.mojo at
# `PINNED_SRC`'s digest, modular 483e1348; each overload's `def` line, checked against the pinned
# file by `pinned_table`): `enqueue_function` of a kernel in its brackets (:2703, :2839) or of a
# compiled handle (:2443 a `DeviceExternalFunction`, :2544 a `DeviceFunction`, :2644 after an
# execution configuration), `enqueue_closure` and its HAL form, and the CPU ones; and the methods
# that make a handle `enqueue_function` launches (`compile_function` :2265 of the kernel in its
# brackets, `compile_closure` :2360, `load_function` :2393). Every call of a launching method in a
# file read is read (`launches`): the kernel by its brackets, or by the `compile_function` whose
# result the handle is, else the row ends, the call named
LAUNCHING = {'enqueue_function': (2443, 2544, 2644, 2703, 2839),
             'enqueue_closure': (2963, 3009, 3148, 3279), '_enqueue_closure_hal': (3248,),
             'enqueue_cpu_range': (2190,), 'enqueue_cpu_function': (2240,)}
COMPILING = {'compile_function': (2265,), 'compile_closure': (2360,), 'load_function': (2393,)}
# a use of a launching method's name (an `enqueue_function` of any suffix among them, as the
# step has read the bracketed form)
LAUNCH = re.compile(r'(?<![\w])(enqueue_function\w*|enqueue_closure\w*|_enqueue_closure_hal|'
                    r'enqueue_cpu_function|enqueue_cpu_range)(?!\w)')
# a handle `enqueue_function` launches: `<receiver>.compile_function[<kernel>, ...](...)`
COMPILED = re.compile(r'([A-Za-z_]\w*)\s*\.\s*compile_function\s*\[', re.S)
# a launch's brackets, of the kernel's name (`enqueue_function[<kernel>`); the call of a handle
# compiled at it (`enqueue_function(<context>.compile_function[<kernel>, ...](), ...)`); a handle
# named first (`enqueue_function(<handle>, ...)`); a binding of a handle `h` to a compiled kernel
# (`h = <context>.compile_function[<kernel>`, `var h: T = ...`)
BRACKET = re.compile(r'\s*\[\s*([A-Za-z_][\w.]*)')
COMPILED_AT = re.compile(r'\s*\(\s*[A-Za-z_]\w*\s*\.\s*compile_function\s*\[\s*([A-Za-z_][\w.]*)')
HANDLE = re.compile(r'\s*\(\s*([A-Za-z_]\w*)\s*[,)]')
HANDLE_BOUND = (r'(?<![\w.]){}\s*(?::[^=\n]*)?=(?!=)\s*[A-Za-z_]\w*\s*\.\s*compile_function\s*\[\s*'
                r'([A-Za-z_][\w.]*)')


def launch_sites(code: str) -> list[tuple[int, str]]:
    """The launches in `code` (`kernel_universe.mojo_code`'s text, comments and strings blanked):
    the offset of each use of a launching method's name (`LAUNCH`, the pinned DeviceContext's
    `LAUNCHING`, the one list the reader's `sweep_scope.launches` reads) and the name it launches
    as written (dotted), over the whole text, so the name may be on a later line than the
    method's: an `enqueue_function` of the kernel in its brackets (`BRACKET`), of a handle
    compiled in its first argument (`COMPILED_AT`), or of a handle named first whose last
    binding before the call in `code` is a `compile_function` of the kernel (`HANDLE_BOUND`,
    the graph's reading of `sweep_scope.handle_kernel`, which the witness step checks); any
    other use (a closure's or the CPU's method, a handle of no such binding) launches no named
    kernel; a definition of a method of such a name (`def` or `fn` before it on its line) is
    none. The one scanner of the call graph's launches (`body_launches`, a function's body) and
    of `order`'s (`file_launches`)."""
    out = []
    for m in LAUNCH.finditer(code):
        if re.search(r'\b(?:def|fn)\s+$', code[code.rfind('\n', 0, m.start()) + 1:m.start()]):
            continue
        if not m.group(1).startswith('enqueue_function'):
            continue
        if (b := BRACKET.match(code, m.end()) or COMPILED_AT.match(code, m.end())):
            out.append((m.start(), b.group(1)))
        elif (h := HANDLE.match(code, m.end())):
            bound = list(re.finditer(HANDLE_BOUND.format(re.escape(h.group(1))), code[:m.start()]))
            if bound:
                out.append((m.start(), bound[-1].group(1)))
    return out


LIB = 'max/kernels/src'
# the directory the pinned library's Mojo modules are relative to, a package root of the library
# tree (`Graph.roots`): the module `max.gpu` is `max/mojo/max/gpu/__init__.mojo`
MAX_ROOT = 'max/mojo'
# the directory the standard library's modules are relative to (the module `std.math` is
# `Mojo/stdlib/std/math/__init__.mojo`), a package root of the library tree
STD_ROOT = 'Mojo/stdlib'
# the prefixes of the library tree (`--lib`): the kernels' library, its graph compiler's, the
# pinned library's package root and the standard library's. A source path under one of them is
# read from the library tree, any other from the source tree, by every step that reads one, to
# find it or to find it absent
# (`in_roots`, `tree_of`, `order_where`: the order step's graph, keep's and the table's checks of
# order.tsv's `# read` lines, the witness step's reads, the replay of a cached row); order.tsv's
# format line records them (`order_line`) and a step refuses one that records others
# (`format_refused`)
# the pinned test runner's discovery (Mojo/stdlib/std/testing/suite.mojo at modular 483e1348):
# `TestSuite.discover_tests[__functions_in_module()]()` (:504) registers, of the module's
# functions, each whose name starts with `test_` (:492) and whose type is `_Test.fn_type`,
# `def() thin raises` (:406, :493), and raises for a `test_` function of another type (:495-499),
# so that no test runs; a `test_` function the runner registers runs when `main` runs the suite
DISCOVERY = re.compile(r'\bTestSuite\s*\.\s*discover_tests\s*\[\s*__functions_in_module\s*\(\s*\)'
                       r'\s*\]')
CONFORMING = re.compile(r'(?:def|fn)\s+test_\w*\s*\(\s*\)\s*raises\s*:')
# a statement that runs the discovery's suite at once, of no argument (`Graph.entry_sets`): the
# suite a temporary, so no statement can `skip[f]` a test of it or filter it before `run()` (:682)
RUN_SUITE = re.compile(r'TestSuite\s*\.\s*discover_tests\s*\[\s*__functions_in_module\s*\(\s*\)'
                       r'\s*\]\s*\(\s*\)\s*\.\s*run\s*\(\s*\)')
LIB_ROOTS = (LIB, LIB + '/graph_compiler', MAX_ROOT, STD_ROOT)
# the format line's words that record `LIB_ROOTS`
ROOTS_WORDS = 'the library tree\'s roots ' + ', '.join(LIB_ROOTS)


def in_roots(p: str) -> bool:
    """Whether source path `p` is under a root of the library tree (`LIB_ROOTS`)."""
    return p.startswith(tuple(r + '/' for r in LIB_ROOTS))


def tree_of(p: str, src, lib):
    """The tree a step reads source path `p` from: the library tree `lib` for a path under one
    of `LIB_ROOTS` when there is one, else the source tree `src`."""
    return lib if lib is not None and in_roots(p) else src


def order_where(src: pathlib.Path, lib: pathlib.Path | None = None):
    """Where a step checks the file of an order.tsv `# read` line (`sources_changed`'s `where`,
    path and the file order read -> the file now): a path under one of `LIB_ROOTS` in the library
    tree `lib`, or, with none given, the file order read there (the library order read); any other
    in the source tree `src`."""
    return lambda p, f: ((lib / p if lib is not None else f) if in_roots(p) else src / p)
TYPE = re.compile(r'^\s*(?:@[A-Za-z_][\w.]*(?:\[[^\]]*\]|\([^)]*\))?\s*)*(?:struct|trait)\s+'
                  r'([A-Za-z_]\w*)')
TICKED = re.compile(r"`[^`\n]*`")
FROM = re.compile(r'^\s*from\s+([\w.]+)\s+import\s+(\([^)]*\)|[^\n]*)', re.M)
WHOLE = re.compile(r'^\s*import\s+([\w.]+)(?:\s+as\s+(\w+))?', re.M)
CALL = re.compile(r'(?<![\w.])([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)[^\S\n]*[\[(]')
UNRESOLVED = ['method', 'outside', 'overloaded', 'local', 'alias', 'twice', 'branch', 'struct',
              'module', 'other']
# which statements of a body run: the logical view, the sure spans, a body that never returns,
# the decided `comptime if` and the pinned functions read by their meaning (sweep_flow.py)
from sweep_flow import (  # noqa: E402,F401
    COMPOUND, CONDITIONAL, CONTINUED, FOREVER, HEADER, LEAVE_LOOP, LEAVES, PINNED_CALLS, RAISE,
    RETURN, SUITE, TARGET_IF, halts, logical, may_kind, statement_view, statements, sure_spans)


def sig_colon(lines: list[str], i: int) -> tuple[int, int]:
    """The line and column of the colon that ends the signature (or a type's header) at line `i`
    of `mojo_code`'s lines: the first `:` from line `i` on outside every bracket opened from
    there (not `:=`), so a one-line body after it (`def f(n: Int) raises: g(n)`, pinned syntax)
    is the body, not a header the next line ending in `:` closes; (the file's last line, its
    length) when there is none."""
    depth = 0
    for j in range(i, len(lines)):
        for c, ch in enumerate(lines[j]):
            depth += (ch in '([{') - (ch in ')]}')
            if ch == ':' and depth <= 0 and lines[j][c + 1:c + 2] != '=':
                return j, c
    return len(lines) - 1, len(lines[-1]) if lines else 0


def sig_end(lines: list[str], i: int) -> int:
    """The last line of the signature of the `def` or `fn` at line `i` of `mojo_code`'s lines: the
    line of the colon that ends it (`sig_colon`)."""
    return sig_colon(lines, i)[0]


def line_depths(text: str) -> list[int]:
    """The count of brackets open where each line of `text` begins (`(`, `[` and `{` opened on
    earlier lines and not yet closed, never below 0), counted in `mojo_code`'s lines with each
    backquoted name's contents, such as an MLIR attribute's `#`, blanked first: a line of depth
    above 0 continues the line that opened them, whatever it holds (a comment or nothing)."""
    ticked = kernel_universe.mojo_code(TICKED.sub(lambda m: ' ' * len(m.group()), text))
    out, depth = [], 0
    for t in ticked.split('\n'):
        out.append(depth)
        depth = max(0, depth + sum(t.count(c) for c in '([{') - sum(t.count(c) for c in ')]}'))
    return out


def line_indents(text: str) -> list[int | None]:
    """The indent of each line of `text` (in `mojo_code`'s lines) that can open or close a scope,
    None for the others: a blank line, and a line that begins inside brackets opened on an
    earlier line (`line_depths` above 0: a signature's `) raises:`, a struct header's
    `](Trait):`, an argument list's or a multiline expression's closing `)`), and a line after
    one that ends in a backslash (`CONTINUED`), which continue that line, whatever their indent.
    The one scope rule of `file_defs` and `def_scopes` (`scope_end`)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    return [len(l) - len(l.lstrip()) if l.strip() and d == 0 and not (
        j and CONTINUED.search(lines[j - 1] + '\n')) else None
        for j, (l, d) in enumerate(zip(lines, line_depths(text)))]


def scope_end(ind: list[int | None], i: int, start: int, stop: int) -> int:
    """The end (exclusive) of the scope opened at line `i` whose body starts at line `start`: the
    first line from `start` before `stop` that `line_indents` (`ind`) gives an indent no deeper
    than line `i`'s, else `stop`."""
    return next((m for m in range(start, stop) if ind[m] is not None and ind[m] <= ind[i]), stop)


def file_defs(text: str) -> list[tuple[str, int, int, int]]:
    """The functions a Mojo file defines, as nodes of the call graph: (name, the `def` line, the
    signature's last line (`sig_end`), end line) (0-based, end exclusive) for each `def` or `fn`
    at the top level (`f`) or directly in a `struct` or `trait` (`S.f`, `TYPE`), its body being
    the rest of the signature's last line after its colon (`sig_colon`) and the lines after it
    indented deeper than the `def` (the lines of a function nested in it among them: a nested
    function is no node of this list but the graph's `<function>/<name>`, its body its own,
    `Graph.out`), in `mojo_code`'s lines; a name defined twice at one place (an overload) is
    listed twice. A line that continues an earlier one (`line_indents`) opens no scope and closes
    none (`scope_end`)."""
    lines = kernel_universe.mojo_code(text).split('\n')
    ind = line_indents(text)
    out, scope = [], []          # scope: (indent, struct name or None for a function)
    for i, line in enumerate(lines):
        if ind[i] is None:
            continue
        while scope and scope[-1][0] >= ind[i]:
            scope.pop()
        if (m := TYPE.match(line)) and all(s is not None for _, s in scope):
            scope.append((ind[i], m.group(1)))
        elif (m := kernel_universe.DEF.match(line)):
            if all(s is not None for _, s in scope):
                j = sig_end(lines, i)
                q = '.'.join([s for _, s in scope] + [m.group(1)])
                out.append((q, i, j, scope_end(ind, i, j + 1, len(lines))))
            scope.append((ind[i], None))
    return out


def file_types(lines: list[str], ind: list[int | None]) -> list[tuple[str, int, int, int]]:
    """The types a Mojo file defines, each `struct` or `trait` (`TYPE`) at any depth: (name, its
    line, its header's last line (`sig_end`), the end of its body, `scope_end`) (0-based, end
    exclusive), in `mojo_code`'s lines `lines`, `ind` their `line_indents`: the type scopes of
    `launch_target`, by the scope rule of `file_defs`."""
    out = []
    for i, line in enumerate(lines):
        if ind[i] is not None and (m := TYPE.match(line)):
            j = sig_end(lines, i)
            out.append((m.group(1), i, j, scope_end(ind, i, j + 1, len(lines))))
    return out


PARAMETRIC = re.compile(r'^\s*(?:comptime|alias)\s+([A-Za-z_]\w*)\s*\[')
NAME = re.compile(r'[A-Za-z_][\w.]*')


def bracket_end(code: list[str], j: int, c: int) -> tuple[int, int] | None:
    """Where the bracket at column `c` of line `j` of `mojo_code` lines `code` is closed: (the
    line, the column after the bracket that closes it), on that line or a later one; None if
    none does."""
    depth = 0
    for j in range(j, len(code)):
        for c in range(c, len(code[j])):
            depth += (code[j][c] in '([{') - (code[j][c] in ')]}')
            if depth == 0:
                return j, c + 1
        c = 0
    return None


def alias_at(code: list[str], l: int, at: int = 0) -> tuple[str, str | None, set[str]] | None:
    """The alias of the statement from column `at` of line `l` of a file's `mojo_code` lines
    `code` (the line's start, or just after a `;`: `line_aliases`), as (its name, the name it is
    bound to, the names its parameter list binds): a `comptime`, `alias` or `var` of a name
    (`kernel_universe.ALIAS`, no parameters), or a parametric alias, `comptime name[...] =
    target` (`PARAMETRIC`), its parameter list from line `l` to the `]` that closes it
    (`bracket_end`; its names by `params`), then `=` and the target on the line of that `]`; else
    None. The name bound to is the target's dotted name, then, for each `[...]` after it (on its
    lines) that a `.` and a name follow, `.` and that name: `S[...].run[...]` is bound to
    `S.run`; None (a name bound with a value the graph does not read) unless the statement ends
    there, after the name, its members and a last `[...]` (nothing but blanks to a `;` or the
    line's end): a conditional (`a.k if flag else b.k`), an operator, a call's arguments, a
    second expression, a value that is no name (`(a.k)`: parentheses are not read) or none
    (`var x: T`)."""
    formals: set[str] = set()
    head = ' ' * at + code[l][at:]
    if (a := kernel_universe.ALIAS.match(head)):
        name, j, c = a.group(1), l, a.start(2)
    elif ((p := PARAMETRIC.match(head)) and (e := bracket_end(code, l, p.end() - 1))
          and (t := re.compile(r'\s*=\s*').match(code[e[0]], e[1]))
          and NAME.match(code[e[0]], t.end())):
        name, (j, _), c = p.group(1), e, t.end()
        part = code[l:e[0] + 1]
        part[-1] = part[-1][:e[1]]
        part[0] = part[0][p.end() - 1:]
        formals = params(name + '\n'.join(part))
    else:
        return None
    if c < 0:
        return name, None, formals
    to = ''
    while (m := NAME.match(head if j == l else code[j], c)):
        to, c = to + m.group(0), m.end()
        if not code[j].startswith('[', c) or not (e := bracket_end(code, j, c)):
            break
        j, c = e
        if not (d := re.compile(r'\.(?=[A-Za-z_])').match(code[j], c)):
            break
        c, to = d.end(), to + '.'
    if not to or (head if j == l else code[j])[c:].partition(';')[0].strip():
        return name, None, formals
    return name, to, formals


def line_aliases(code: list[str], l: int) -> list[tuple[str, str | None, set[str]]]:
    """The aliases of every statement of line `l` of `code` (`alias_at` from the line's start
    and from just after each `;` outside brackets on it), in the line's order: `comptime a = x;
    comptime b = y` binds both."""
    starts, depth = [0], 0
    for c, ch in enumerate(code[l]):
        depth += (ch in '([{') - (ch in ')]}')
        if ch == ';' and depth <= 0:
            starts.append(c + 1)
    return [a for c in starts if (a := alias_at(code, l, c))]


def alias_named(code: list[str], l: int, name: str) -> tuple[str, str | None, set[str]] | None:
    """The last alias of `name` among the statements of line `l` (`line_aliases`), else None."""
    return next((a for a in reversed(line_aliases(code, l)) if a[0] == name), None)


VALUE = re.compile(r'\s*(?:comptime|alias|var)\s+([A-Za-z_]\w*)\s*(?::[^=]*)?=\s*'
                   r'([A-Za-z_]\w*(?:\s*\.\s*[A-Za-z_]\w*)*)\s*(\[.*\])?\s*')


def alias_value(code: list[str], l: int, name: str) -> str | None:
    """The name the last statement of line `l` of `code` that binds `name` (a statement from the
    line's start or just after a `;` outside brackets, as `line_aliases` splits them) binds it
    to, when that statement is whole `comptime|alias|var <name> [: type] = <a name or a dotted
    name>`, the name followed by nothing or by one `[...]` that closes at the statement's end (a
    specialization of it): that name, its blanks dropped; else None (a call, an expression, a
    parametric alias, a statement that goes on to another line)."""
    starts, depth = [0], 0
    for c, ch in enumerate(code[l]):
        depth += (ch in '([{') - (ch in ')]}')
        if ch == ';' and depth <= 0:
            starts.append(c + 1)
    ends = [c - 1 for c in starts[1:]] + [len(code[l])]
    got = None
    for a, e in zip(starts, ends):
        st = code[l][a:e]
        if re.match(r'\s*(?:comptime|alias|var)\s+' + re.escape(name) + r'\b', st):
            v = VALUE.fullmatch(st)
            got = re.sub(r'\s', '', v.group(2)) if v and v.group(1) == name and (
                not v.group(3) or bracket_end([v.group(3)], 0, 0) == (0, len(v.group(3)))) \
                else None
    return got


# a statement that declares a name, whatever its value: `comptime`, `alias` or `var`, the name
# (or names and commas, `var row, col = udivmod(i, n)`), then a parameter list, a type or the
# value (`[`, `:`, `=`), or nothing more (`var x: T` with no value); the compound forms
# (`comptime if`, `comptime for`, `comptime assert`, `comptime match`) declare nothing. These are
# the declaration forms of the library at the pinned commit: `var NAME = v`, `var NAME: T [= v]`,
# `var A, B = v`, `comptime NAME [: T] [= v]` and `comptime NAME[...] = v` (no `alias` statement
# there)
DECLARED = re.compile(r'^[ \t]*(?:comptime|alias|var)[ \t]+'
                      r'(?!(?:if|elif|else|for|while|assert|match)\b)'
                      r'([A-Za-z_]\w*(?:[ \t]*,[ \t]*[A-Za-z_]\w*)*)[ \t]*(?:\[|:|=(?!=))', re.M)


def declared(code: list[str], offsets: bool = False) -> dict[str, list[int]]:
    """Each name a `comptime`, `alias` or `var` statement of a file's `mojo_code` lines `code`
    declares (`DECLARED` over its logical statements, `statement_view`: after a `;`, after a
    compound header's colon, across bracketed lines), whatever its value (a name, a call, an
    expression, `(k)`, none), with the lines (0-based) of the statements that declare it, in
    order; with `offsets`, the offset in the file's code of each declared name instead (the
    scope tests' position: a declaration after a one-line `def`'s colon is in its body)."""
    text = '\n'.join(code)
    opened, depth, starts = [], 0, [0]
    for i, c in enumerate(text):
        opened.append(depth)
        depth += (c in '([{') - (c in ')]}')
        if c == '\n':
            starts.append(i + 1)
    out: dict[str, list[int]] = {}
    for m in DECLARED.finditer(statement_view(text, opened)):
        l = m.start(1) if offsets else bisect.bisect_right(starts, m.start(1)) - 1
        for n in m.group(1).split(','):
            if l not in out.setdefault(n.strip(), []):
                out[n.strip()].append(l)
    return out


def members(code: list[str], scopes: set[tuple[int, int]], types: list[tuple[str, int, int, int]],
            t: tuple[str, int, int, int]) -> dict[str, int]:
    """The members of the type `t` (`file_types`' row) that `launch_target` follows: name -> the
    line of each `comptime`, `alias` or `var` of it (`line_aliases`) in the type's body
    outside its methods and the functions in them (the lines of `scopes`) and outside the types
    in it, the last such line of a name."""
    _, i, j, e = t
    return {a[0]: l for l in range(j + 1, e)
            if not any(x <= l < z for x, z in scopes)
            and not any(i < y and z <= e and y < l < z for _, y, _, z in types if (y, z) != (i, e))
            for a in line_aliases(code, l)}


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


KEYWORD_ARG = re.compile(r'([A-Za-z_]\w*)[^\S\n]*=(?!=)')
MEMBER_CALL = re.compile(r'\.([A-Za-z_]\w*)[^\S\n]*[\[(]')
BARE = re.compile(r'(?<![\w.])[A-Za-z_]\w*')


def bracket_items(text: str, at: int) -> tuple[list[str], int] | None:
    """The items of the bracket opened at offset `at` of `text` (`mojo_code`'s text), its text
    split at the commas outside the brackets in it, each stripped, an empty last item (after a
    trailing comma) dropped, and the offset after the bracket that closes it; None if none does."""
    depth, item, out = 0, [], []
    for c in range(at, len(text)):
        ch = text[c]
        depth += (ch in '([{') - (ch in ')]}')
        if depth == 0:
            out.append(''.join(item).strip())
            return out if out[-1] else out[:-1], c + 1
        if depth == 1 and ch == ',':
            out.append(''.join(item).strip())
            item = []
        elif c > at:
            item.append(ch)
    return None


def flat(x: str) -> str:
    """`x` with every bracket and the text inside brackets blanked: its top level."""
    depth, out = 0, []
    for ch in x:
        depth += ch in '([{'
        out.append(ch if depth == 0 and ch not in ')]}' else ' ')
        depth -= ch in ')]}'
    return ''.join(out)


SPACES = re.compile(r'[ \t]*')


def closing(text: str, at: int) -> int:
    """The offset after the bracket that closes the one opened at offset `at` of `text` (the
    brackets of its kind counted, so `(n])` closes at its `)`), or -1 when none does."""
    o, depth = text[at], 0
    c = ')]}'['([{'.index(o)]
    for i in range(at, len(text)):
        depth += (text[i] == o) - (text[i] == c)
        if depth == 0:
            return i + 1
    return -1


def invocation(view: str, at: int) -> tuple[int | None, int | None, int]:
    """The invocation of the callee whose name ends at offset `at` of a logical view `view`
    (`statement_view`, `logical`: a logical statement a line), the one rule every scan of the
    calls of a name follows (`Graph.out`'s edges, `call_args`, `Src.called`, `Src.sites`,
    `Src.calls`): its optional compile-time parameters `[...]`, then its argument list `(...)`,
    each after spaces or tabs only, never across a line break of the view (the end of a
    logical statement: `comptime cb = f` then `(1).g()` on the next line is no call of `f`).
    Returns (the `[`'s offset or None, the `(`'s offset or None, the offset after the last
    bracket read, or -1 when it does not close); a `(` of None is a name not invoked, a value
    (`comptime saved = f[1]`, an argument, a parameter binding): an escaped function value,
    which calls `f` only where some call through it does, a call the reader does not
    follow."""
    j, sq = SPACES.match(view, at).end(), None
    if view.startswith('[', j):
        if (e := closing(view, j)) < 0:
            return j, None, -1
        sq, j = j, SPACES.match(view, e).end()
    if not view.startswith('(', j):
        return sq, None, j
    return sq, j, closing(view, j)


def call_args(text: str, at: int) -> tuple[int, frozenset[str]] | None:
    """The arguments of the call whose name a `[` or `(` at offset `at` of `text` (`mojo_code`'s
    text) follows: (the count of the positional arguments, the names of the keyword arguments,
    `name=`) of its `(...)`, the one after the name or after the `[...]` of its parameters
    (`invocation`); None when no `(` follows the `[...]` (spaces between), a bracket is not
    closed, or an argument is unpacked (`*x`, `**x`: their count is not read)."""
    _, at, end = invocation(text, at)
    if at is None or end < 0 or (e := bracket_items(text, at)) is None:
        return None
    pos, kw = 0, set()
    for x in e[0]:
        if x.startswith('*'):
            return None
        if (m := KEYWORD_ARG.match(x)):
            kw.add(m.group(1))
        else:
            pos += 1
    return pos, frozenset(kw)


def def_args(code: list[str], d: int, j: int,
             implicit: bool = False) -> list[tuple[str, str, bool]] | None:
    """The arguments of the function whose `def` or `fn` is line `d` of `code` (`mojo_code`'s
    lines) and whose signature ends on line `j`: (name, kind, whether it has a default) of each
    item of its `(...)`, the one after its name or after its `[...]` parameter list, kind `pos`,
    `posonly` (before a `/`), `kwonly` (after a `*` or a `*args`), `*` (`*args`) or `**`
    (`**kwargs`), the name the last before the item's first `:` or `=` outside brackets (after a
    convention: `mut`, `owned`, `ref [o]`, `var`, `deinit`); an `out` argument (the result, which a
    call does not pass) is not one, nor, when `implicit` (a call `self.f`), a first one named
    `self`. Spaces and line breaks may come between the name, the `[...]` and the `(...)`. None
    when the signature has no such `(...)` (unreadable)."""
    text = '\n'.join(code[d:j + 1])
    at = kernel_universe.DEF.match(code[d]).end(1)
    at += len(text[at:]) - len(text[at:].lstrip())
    if text.startswith('[', at):
        if (e := bracket_items(text, at)) is None:
            return None
        at = e[1] + len(text[e[1]:]) - len(text[e[1]:].lstrip())
    if not text.startswith('(', at) or (e := bracket_items(text, at)) is None:
        return None
    out, kind = [], 'pos'
    for x in e[0]:
        if x == '/':
            out = [(n, 'posonly', f) for n, _, f in out]
            continue
        if x == '*':
            kind = 'kwonly'
            continue
        top = flat(x)
        words = re.findall(r'[A-Za-z_]\w*', re.split(r'[:=]', top)[0])
        if not words or words[0] == 'out' and len(words) > 1:
            continue
        star = '**' if x.startswith('**') else '*' if x.startswith('*') else kind
        out.append((words[-1], star, bool(re.search(r'(?<![=!<>])=(?!=)', top))))
        kind = 'kwonly' if star == '*' else kind
    if implicit and out and out[0][0] == 'self':
        out = out[1:]
    return out


def fits(args: list[tuple[str, str, bool]] | None, call: tuple[int, frozenset[str]]) -> bool:
    """Whether a call with the arguments `call` (`call_args`) binds to a function whose arguments
    are `args` (`def_args`): its positional arguments to the positional ones in order (the rest
    to a `*args`), each keyword to the argument of that name, neither positional-only nor a
    `*args`, when there is one (not already bound), else to a `**kwargs`, which binds no named
    argument (so `f(x=v)` of `def f(x, /, **kwargs)` leaves `x` unbound, and `f(v, x=w)` puts
    `x=w` in `kwargs`), and every argument with no default bound; False for `args` None."""
    if args is None:
        return False
    pos, kw = call
    slots = [a for a in args if a[1] in ('pos', 'posonly')]
    if pos > len(slots) and not any(a[1] == '*' for a in args):
        return False
    given = {a[0] for a in slots[:pos]}
    for n in kw:
        if any(a[0] == n and a[1] in ('pos', 'kwonly') for a in args):
            if n in given:
                return False
            given.add(n)
        elif not any(a[1] == '**' for a in args):
            return False
    return all(a[2] or a[0] in given for a in args if a[1] in ('pos', 'posonly', 'kwonly'))


BINDS = [re.compile(r'^\s*(?:var|let|comptime|alias|ref)\s+'
                    r'(?!(?:for|if|elif|else|while|assert|match)\b)'
                    r'([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)'),
         re.compile(r'^\s*([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s*(?::[^=]*)?=(?!=)')]
FOR = re.compile(r'^\s*(?:comptime\s+)?for\s+(.*?)\s+in\b')
WITH = re.compile(r'^\s*(?:with|except)\b(.*)')


def def_scopes(lines: list[str], d: int, j: int, k: int,
               ind: list[int | None] | None = None) -> list[tuple[int, int, int]]:
    """The scopes of the function at lines `d`, `j`, `k` (`file_defs`'s node, in `mojo_code`'s
    lines `lines`, `ind` their `line_indents`, of the file's text; by default of the lines): its
    own, `(d, j, k)`, then for each function nested in it, at any depth, (its `def` line, its
    signature's last line, its end by `file_defs`'s rule, `scope_end`, within `k`)."""
    ind = line_indents('\n'.join(lines)) if ind is None else ind
    scopes = [(d, j, k)]
    for l in range(d + 1, k):
        if ind[l] is not None and kernel_universe.DEF.match(lines[l]):
            e = sig_end(lines, l)
            scopes.append((l, e, scope_end(ind, l, e + 1, k)))
    return scopes


def scope_names(lines: list[str], d: int, j: int, k: int,
                ind: list[int | None] | None = None) -> tuple[list, list[set[str]]]:
    """The scopes of the function at lines `d` (its `def`), `j` (its signature's last line) to
    `k` (`file_defs`'s node, in `mojo_code`'s lines; `def_scopes`, `ind` as there), each with the
    names it binds itself: its parameters (`params`), the names of the functions nested directly
    in it, and on a line of its body outside brackets and outside the functions nested in it,
    the names after `var`, `let`, `comptime` (not `comptime for`, `if`, `assert` or `match`),
    `alias` or `ref`, the names an assignment begins with (`a, b = ...`, `x: T = ...`), the names
    of a `for` or `comptime for` target, the names after `as` in a `with` or `except`, and
    anywhere on such a line the name before a `:=`; `self`, `Self` and the keywords (`KEYWORDS`)
    are not bound names."""
    scopes = def_scopes(lines, d, j, k, ind)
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
    return scopes, own


def bound_names(lines: list[str], d: int, j: int, k: int,
                ind: list[int | None] | None = None) -> list[set[str]]:
    """The names bound on each line of the function at lines `d`, `j`, `k` (`scope_names`'s
    arguments): element `l - d` holds the names of the scopes line `l` is in, the function's own
    and those of the functions nested in it whose lines hold `l` (`def_scopes`). So a name a
    scope binds (`scope_names`) is bound on all its lines, before the binding too, and a nested
    function's parameters and locals on its own lines only."""
    scopes, own = scope_names(lines, d, j, k, ind)
    return [set().union(*(n for (a, _, c), n in zip(scopes, own) if a <= l < c))
            for l in range(d, k)]


def launch_target(code: list[str], scopes: set[tuple[int, int]],
                  binding: list[tuple[tuple[int, int, int], set[str]]], at: int,
                  name: str, types: list[tuple[str, int, int, int]] = (),
                  why: collections.Counter | None = None) -> str | None:
    """The name a launch of `name` (as written, dotted) on line `at` of a file's `mojo_code` lines
    `code` launches: its first component through its nearest binding, the innermost scope of
    `binding` (a function's scopes, each with the names it binds itself, `scope_names`; [] for a
    line in no function) that holds line `at` and binds the component, whose lines from line `at`
    up (and those of the scopes in it that hold the line) give a `comptime`, `alias` or `var` of
    it (`alias_at`), or none (a parameter, a local: None, not followed, even when an enclosing
    scope has an alias of it; one function of that name nested directly in that scope: `/name`,
    or `/mid/name` for that scope a function `mid` nested in the launch's function, `nested`, for
    a name with no `.`); when no scope binds it, the
    nearest such line above in the file; a line of a scope of `scopes` ((first line, end) of the
    file's functions and of the functions nested in this one) that does not hold line `at` is
    never read, nor a line of the body of a type of `types` (`file_types`) that does not hold it:
    a binding in a `struct` or `trait` body is a member, not a module binding. A member is read
    only through its type, for a name `T.m` (`T` the one type of that name in the file) or
    `Self.m` (`Self` the innermost type holding line `at`) that no scope binds: `m`'s line in the
    type's body (`members`), or the name as written when the type has no such member (a method,
    a parameter: the graph's `S.f`, `Self.f`); a bare name in a method of a type that has a
    member of that name is None (not followed: neither the member nor a module binding). An
    alias or member found, its target (with the rest of the dotted name) is read by the same
    rule at its line, from the line above it: in its own scope, where the launch's parameters and
    locals are not bound (in a type's body, its other members), so an alias of an alias is
    followed (a member met twice: None); an alias whose target's first component is one of its
    own parameters (`comptime K[T: Tr] = T.run`: `alias_at`'s third element) gives None, not
    followed (the launch's actual parameters are not substituted: the target is no name of the
    alias's scope), counted as `formal` in `why` when given; so does an alias whose value is no
    whole name (`alias_at`'s None: `comptime k = a.k if flag else b.k`, `(a.k)`), counted as
    `unread`. Else the name, whose first component no scope holding its line binds."""
    return alias_chain(code, scopes, binding, at, name, types, why)[0]


def alias_chain(code: list[str], scopes: set[tuple[int, int]],
                binding: list[tuple[tuple[int, int, int], set[str]]], at: int,
                name: str, types: list[tuple[str, int, int, int]] = (),
                why: collections.Counter | None = None) -> tuple[str | None, int]:
    """`launch_target`'s name with the line it is to be resolved at: the line of the last alias
    or member the chain followed (its binding's scope: the imports of the scopes holding that
    line bind the name, not those of the launch's or the call's function), else `at` itself."""
    top, seen = at, set()
    while True:
        head, dot, rest = name.partition('.')
        near = nearest(binding, at, head)
        home = max((t for t in types if t[1] < at < t[3]), key=lambda t: t[1], default=None)
        if near is None and home is not None and any(x <= at < z for x, z in scopes) and (
                head in members(code, scopes, types, home)):
            return None, at
        named = [t for t in types if t[0] == head]
        if near is None and dot and (t := home if head == 'Self' else
                                     named[0] if len(named) == 1 else None) is not None:
            m, dot, rest = rest.partition('.')
            if (l := members(code, scopes, types, t).get(m)) is None:
                return name, at
            if l in seen:
                return None, at
            seen.add(l)
            a = alias_named(code, l, m)
            if a[1] is None:
                return unread(why), at
            if a[1].partition('.')[0] in a[2]:
                return formal(why), at
            name, at, top = a[1] + dot + rest, l, l - 1
            continue
        for l in range(top, (near or 0) - 1, -1):
            if any(x <= l < z and not x <= at < z for x, z in scopes):
                continue
            if any(y < l < z and not y < at < z for _, y, _, z in types):
                continue
            if (a := alias_named(code, l, head)):
                break
        else:
            if near is None:
                return name, at
            return (None if dot else nested(code, binding, near, head)), at
        if a[1] is None:
            return unread(why), at
        if a[1].partition('.')[0] in a[2]:
            return formal(why), at
        name, at, top = a[1] + dot + rest, l, l - 1


def child(code: list[str], binding: list[tuple[tuple[int, int, int], set[str]]], x: int,
          name: str) -> tuple[int, int, int] | None:
    """The scope of `binding` (a function's scopes, `scope_names`) of the one function of name
    `name` nested directly in the scope whose `def` is line `x` of `code`; None when there is
    none or two or more (overloads, not told apart)."""
    z = next(c for (a, _, c), _ in binding if a == x)
    hits = [s for s, _ in binding if x < s[0] < z
            and not any(x < y < s[0] < w for (y, _, w), _ in binding)
            and kernel_universe.DEF.match(code[s[0]]).group(1) == name]
    return hits[0] if len(hits) == 1 else None


def nested(code: list[str], binding: list[tuple[tuple[int, int, int], set[str]]], x: int,
           name: str) -> str | None:
    """`launch_target`'s reading of a launch (and `Graph.out`'s of a call) of `name` whose nearest
    binding is the scope of `binding` whose `def` is line `x` of `code`, when one function of that
    name is nested directly in that scope (`child`): the rest of its node's name after the
    enclosing function's (the graph's node `<function>/<name>`, `/name`, or for one nested in a
    nested function `mid`, `/mid/name`); else None (a parameter or a local of that name, or two
    nested functions of it: not followed)."""
    if child(code, binding, x, name) is None:
        return None
    top = binding[0][0][0]
    held = [kernel_universe.DEF.match(code[y]).group(1)
            for (y, _, w), _ in sorted(binding) if top < y <= x < w]
    return '/' + '/'.join(held + [name])


def nearest(binding: list[tuple[tuple[int, int, int], set[str]]], at: int,
            name: str) -> int | None:
    """The `def` line of the innermost scope of `binding` that holds line `at` and binds `name`
    (`scope_names`), None for none: a name's nearest binding."""
    return next((x for (x, _, z), n in sorted(binding, reverse=True) if x <= at < z and name in n),
                None)


def formal(why: collections.Counter | None) -> None:
    """`launch_target`'s None for a launch through an alias whose target is one of its own
    parameters, counted as `formal` in `why` when given."""
    if why is not None:
        why['formal'] += 1
    return None


def unread(why: collections.Counter | None) -> None:
    """`launch_target`'s None for a launch through an alias of a value the graph does not read
    (`alias_at`'s None: not a whole name), counted as `unread` in `why` when given."""
    if why is not None:
        why['unread'] += 1
    return None


def fn_parts(code: list[str], ind: list[int | None], nodes: list[tuple[str, int, int, int]],
             types: list[tuple[str, int, int, int]], d: int, i: int, k: int,
             own: tuple[int, int, int] | None = None) -> tuple[list, set, str, list[int], list]:
    """What the edges of the function at lines `d`, `i`, `k` (`file_defs`'s node) of a file, or of
    the function nested in it whose scope is `own` (`def_scopes`' (def line, signature's last
    line, end)), are read from (`code` its `mojo_code` lines, `ind` their `line_indents`, `nodes`
    its `file_defs`, `types` its `file_types`): the scopes of the function at `d`, each with the
    names it binds (`scope_names`), the scopes of the file, (first line, end) of its functions
    and of the functions nested in the one at `d` (`def_scopes`), the body's text (the rest of
    the signature's last line after its colon (`sig_colon`), then the lines to the scope's end,
    every line of a function nested in it, its `def` line to its end, blanked to spaces: a nested
    function's body is its own node's, `Graph.out`; every offset of the body is the file's code
    offset of the signature's last line's start plus it), the offsets of the body's line breaks
    and the file's types."""
    nested, names = scope_names(code, d, i, k, ind)
    scopes = {(x, z) for _, x, _, z in nodes} | {(x, z) for x, _, z in nested[1:]}
    a, b, c = own or (d, i, k)
    inner = [(x, z) for x, _, z in nested if a < x < c]
    cut = sig_colon(code, a)[1] + 1 if sig_end(code, a) == b else code[b].rfind(':') + 1
    body = '\n'.join([' ' * cut + code[b][cut:]] + [
        ' ' * len(code[l]) if any(x <= l < z for x, z in inner) else code[l]
        for l in range(b + 1, c)])
    return (list(zip(nested, names)), scopes, body, [m.start() for m in re.finditer('\n', body)],
            types)


def body_launches(code: list[str], parts: tuple, i: int,
                  why: collections.Counter | None = None) -> list[tuple[int, str, str | None, int]]:
    """The launches in a function's body (`parts`: `fn_parts` of the function, or of the nested
    function, whose signature ends on line `i` of `code`): the line of each `launch_sites`
    bracket, the name as written, the name it launches (`launch_target`, its `why`; None: not
    followed) and the bracket's offset in the body (`fn_parts`: from the start of line `i`)."""
    binding, scopes, body, breaks, types = parts
    out = []
    for off, t in launch_sites(body):
        at = i + bisect.bisect_left(breaks, off)
        out.append((at, t, launch_target(code, scopes, binding, at, t, types, why), off))
    return out


def file_launches(text: str) -> list[tuple[int, str, str | None]]:
    """The launches of a Mojo file, as `body_launches` gives them: those in each function's body
    and in the body of each function nested in it (`file_defs`'s nodes, `fn_parts` of each of
    their scopes, `def_scopes`: the call graph's, `Graph.out`), by line within each function,
    then those on a line of no function (outside every node's `def` line to its end), read at the
    file's level (no scope binds a name, no function's lines read). A launch on a function's
    lines outside its body (its signature, a nested function's signature) is not one."""
    code = kernel_universe.mojo_code(text).split('\n')
    ind, nodes = line_indents(text), file_defs(text)
    types = file_types(code, ind)
    out, inside = [], set()
    for _, d, i, k in nodes:
        out += sorted((x[:3] for s in def_scopes(code, d, i, k, ind) for x in body_launches(
            code, fn_parts(code, ind, nodes, types, d, i, k, s), s[1])), key=lambda x: x[0])
        inside.update(range(d, k))
    whole = '\n'.join(code)
    for off, t in launch_sites(whole):
        if (at := whole.count('\n', 0, off)) not in inside:
            out.append((at, t, launch_target(code, {(x, z) for _, x, _, z in nodes}, [], at, t,
                                             types)))
    return out


class Graph:
    """A static call graph of Mojo sources: its nodes are the functions `file_defs` lists, keyed by
    (path, name), `path` relative to its tree; a test file under `src` and the modules it imports,
    resolved as `mojo build -I <the test's directory>` would find them: a module `a.b` is the file
    `a/b.mojo` or `a/b/__init__.mojo` in the importing file's own directory, else in a package
    root (`roots`: path prefix -> the tree holding it; `max/kernels/src` and
    `max/kernels/src/graph_compiler`, whose packages, such as `builtin_kernels`, are installed by
    their own names, and `MAX_ROOT`, the pinned library's (`max.gpu`), each of `lib` when given,
    else of `src`: a `*` import of a module whose file the tree holds is decided by its text,
    `may_bind`), and `.a` (`..a`) is relative to the importing file's package (its parent). Each
    node's edges are the calls in its body (`CALL`: a name or dotted name followed by `[` or `(`
    on its line, outside comments and strings, the signature's lines excluded; `S[...].f` followed
    by `[` or `(`, `MEMBER_CALL`, read as `S.f`)
    and its launches
    (`body_launches`: `launch_sites` over the whole body, so a launched name on a later line than
    its `enqueue_function[` is found; the name's first component through its nearest binding:
    the innermost of the scopes that hold the bracket's line and bind the name (`scope_names`:
    the function's own and those of the functions nested in it, `def_scopes`, which end where
    `file_defs`'s do, `scope_end`), through the nearest `comptime`, `alias` or `var` of it above
    the bracket's line in that scope's lines and those of the scopes in it that hold the line;
    a launch of a name whose nearest binding gives no such line (a parameter, a local) is not
    followed, even when an enclosing scope has an alias of it, and one whose nearest binding is
    a function nested directly in that scope launches the node `<function>/<name>` (`nested`;
    `<function>/<mid>/<name>` one deeper: `file_defs` lists no nested function, and a nested
    function's body is its own node's, not its enclosing function's, its calls and launches
    reached only through a launch, a call or a mention of it, a bare name called or named (passed
    as a value) where its nearest binding is that nested function, `Graph.out`); when no scope of
    the function binds the name, the nearest such line of the file's lines in no function
    (`file_defs`'s nodes), so never another function's local, nor a `struct`'s or `trait`'s
    member (`file_types`), which is read only through its type (`T.m`, `Self.m`: `members`); an
    alias's target read by the same rule at the alias's line, in the alias's scope, so an alias
    of an alias is followed, except a parametric alias whose target's first component is one of
    its own parameters (`comptime A[T: K] = T.run`: the target depends on the actual, which the
    graph does not read), not followed and counted (`unfollowed['formal']`, printed by `order`),
    nor an alias whose value is no whole name (`alias_at`: `a.k if flag else b.k`, counted as
    `unfollowed['unread']`; a call through it resolves to `alias`, an unresolved kind):
    `launch_target`, the one reading of `order`'s launches by name too), the name launched
    resolved by `resolve` with no names bound (none binds its first component where it is read):
    a call's name the function binds (`bound_names`: a parameter, a local `var`, `let`,
    `comptime` or `alias`, a `for` or `with ... as` target, a nested function, anywhere in the
    function) as a call of no node, except a call of the nested function above; a call's name whose
    first component no scope of the function binds and a `comptime`, `alias` or `var` line of the
    file does (`aliased`) read first through that line where it binds the name, as a launched name
    is (`launch_target`: `comptime T = S[...]`, then `T.f(...)`, is a call of `S.f`), the name it
    gives (when one, and not the name as written) resolved with no names bound; else a bare name to
    the file's own function of that name, else to the function a `from m import` of the file brings
    (by its local name, `as` renamings included, `*` too), followed through the re-exports of `m`'s
    file; `self.f`, `Self.f` to the enclosing struct's method; `S.f` to struct `S`'s method, `S` the
    file's own or imported; `m.f` to module `m`'s function, `m` an `import m [as n]` or a submodule
    a `from` import brings; a name a file binds at its top level by one `comptime`, `alias` or
    `var` of a name (`comptime other = k`, `alias other = a.k`: `member`, `alias_value`) to what
    that name is there, as `from m import other` or `m.other` reaches it; a name with two or more
    definitions there (overloads) to each one
    whose parameters bind the call's arguments by their count and keywords (`choose`), the node
    `<name>#<k>`, the `k`-th definition of the name (from 0) only: the one when exactly one binds
    them, each of them when two or more do and every one's signature is read (the graph reads no
    argument's type, so the call may be of any of them: an edge to each, the call counted in
    `alike`). A call it cannot resolve is counted, never followed, by kind
    (`UNRESOLVED`): `method` (a method of a value or a trait: `x.f` with `x` a name the function
    binds, or no module or struct of the graph), `outside` (a name imported from a module the graph
    has no file of: a package outside the trees, the standard library's among them), `overloaded`
    (two or more definitions of the name where it resolves and none that binds the call's
    arguments by their count and keywords, or arguments not read; or one of them whose signature
    is not read, unknown: it may be the one the call is of),
    `local` (a bare name the function binds: a parameter, a closure, a local callable, even one that
    shadows an imported or top-level function), `alias` (`member`'s: a top-level alias the graph
    does not read to one name), `twice` (a name two imports of one scope bind to different
    targets), `branch` (a name an import in a branch suite binds, read outside that suite after
    it: a binding that may or may not have happened, `binds`), `struct` (a struct of the graph
    called: its constructor, which the graph does not follow), `module` (a module of the graph
    called as a function) and `other` (no definition: a builtin, a type of no file of the
    graph). An import binds its names in the scope that holds it (the top level, the innermost
    function whose body holds its offset, or the innermost branch suite that does, `held`: every
    scope by code offsets, from just after its header's colon to its end, so a one-line `def` or
    suite is a scope of its own) and the scopes nested in it, an inner scope's shadowing an
    outer one's and a top-level definition (`binds`, `inner`), and a name's nearest binding of
    any kind is the one read (`import_level`): an outer alias of a name an import nearer the use
    binds is not followed; a call or a launch is resolved at its offset. It reads a file when an
    import first reaches it."""

    def __init__(self, src: pathlib.Path, lib: pathlib.Path | None = None,
                 files: dict[str, str] | None = None):
        self.src, self.files = src, files
        self.lib = lib
        self.roots = {r: lib or src for r in LIB_ROOTS}
        self.texts: dict[str, str | None] = {}
        # path -> (the file read from disk, the SHA-256 of its bytes or `-` for no file there)
        self.read: dict[str, tuple[pathlib.Path, str]] = {}
        self.code: dict[str, list[str]] = {}
        self.ind: dict[str, list[int | None]] = {}
        self.types: dict[str, list[tuple[str, int, int, int]]] = {}
        # (path, the innermost function scope of a line or None) -> its imports (`binds`)
        self.bound: dict[tuple[str, tuple[int, int] | None], tuple[dict, dict, list]] = {}
        # path -> (the start, the body's start, the end) of each function, nested ones included
        # (`fn_scopes`), each branch suite (`suite_scopes`) and each type (`type_scopes`), as
        # offsets of the file's code (`at`: the code offset of each line's start)
        self.scopes: dict[str, list[tuple[int, int, int]]] = {}
        self.suites: dict[str, list[tuple[int, int, int]]] = {}
        self.tscopes: dict[str, list[tuple[int, int, int]]] = {}
        self.at: dict[str, list[int]] = {}
        # path -> each import: the scopes holding it, outermost first, None (the top level) the
        # first (`held`), the local name and ('from', module, name), ('whole', module) or
        # ('star', module)
        self.imported: dict[str, list[tuple[tuple, str, tuple]]] = {}
        # (path, the innermost scope of an offset or None) -> the names the imports of `binds`
        # bind in a scope but the top level or by a branch suite's import (`inner`), and the
        # start offset of the innermost scope holding the offset whose imports bind each name
        # (-1: the top level, `import_level`)
        self.shadows: dict[tuple, set[str]] = {}
        self.levels: dict[tuple, dict[str, int]] = {}
        # (path, the innermost scope of an offset or None) -> the module of each `*` import of
        # `binds` with the start offset of the scope it binds in (-1: the top level; a branch
        # suite's at the scope holding the suite), for `star_beside`
        self.stars: dict[tuple, list[tuple[str, int]]] = {}
        self.nodes: dict[str, list[tuple[str, int, int, int]]] = {}
        self.edges: dict[tuple[str, str], tuple[set, set]] = {}
        self.unresolved: collections.Counter = collections.Counter()
        # node -> the kinds of the calls (and launched names) in its body it does not resolve
        # (`out`), for `blind_calls`
        self.blind: dict[tuple[str, str], collections.Counter] = {}
        self.unfollowed: collections.Counter = collections.Counter()
        self.resolved = 0
        self.alike = 0
        # node -> each call and launch of its body, in its order (`out`): (its code offset in the
        # body, `call` or `launch`, the nodes it binds, whether it is in a statement sure to run,
        # `sure_spans`, by a call one definition binds, whether the callee is invoked); a call of
        # two or more overloads (`choose`'s `fns`), a nested function named as a value (`BARE`)
        # and every edge of a node of two or more definitions are not sure: may-edges (`must`)
        self.events: dict[tuple[str, str], list[tuple[int, str, frozenset, bool, bool]]] = {}
        # node -> each call of its body the graph does not resolve: (its code offset in the body,
        # the kind, `UNRESOLVED`, the callee's name, whether it is in a statement sure to run)
        self.blind_at: dict[tuple[str, str], list[tuple[int, str, str, bool]]] = {}
        # node of one definition -> (its body, the body's logical view, the body's code offset in
        # the file): the statements `halts` and `cut` read
        self.bodies: dict[tuple[str, str], tuple[str, str, int]] = {}
        # node -> whether it never returns (`noreturn`), and its must-edges (`must`)
        self._noreturn: dict[tuple[str, str], bool] = {}
        self._must: dict[tuple[str, str], tuple[set, set]] = {}
        # node -> its statements sure to run (`sure_spans`): (code offset, text) of each
        self.sure_at: dict[tuple[str, str], list[tuple[int, str]]] = {}
        # test file -> (`sure_entries`, `entries`)
        self._entry_sets: dict[str, tuple[list[str], list[str]]] = {}
        # path -> the names a `comptime`, `alias` or `var` statement of the file binds, one after
        # a `;` included (`line_aliases`), and every name a statement of the file declares
        # whatever its value (`declared`): a call whose first component is none of them reads no
        # alias
        self.aliased: dict[str, set[str]] = {}
        # path -> each name a `comptime`, `alias` or `var` statement declares -> its lines
        # (`declared`), and the code offsets of the names (`decl_at`)
        self.declared: dict[str, dict[str, list[int]]] = {}
        self.decl_at: dict[str, dict[str, list[int]]] = {}
        # node -> its wrapper label (`wrapper`)
        self._wrappers: dict[tuple[str, str], str] = {}
        # the (path, name) pairs of the top-level aliases `member` is following (`top_aliases`):
        # one met again is a cycle, not followed
        self.following: set[tuple[str, str]] = set()

    def root(self, path: str) -> pathlib.Path:
        """The tree the graph reads the file at `path` from (`tree_of`: the library tree for a
        path under a root of `LIB_ROOTS`, else `src`)."""
        return tree_of(path, self.src, self.lib)

    def text(self, path: str) -> str | None:
        """The text of the file at `path`, read once: from `files` when given (the self-test's
        trees), else from its tree (`root`, `read_source`, the file and the digest of the bytes
        read, `-` for no file, recorded in `read`); None if none."""
        if path not in self.texts:
            if self.files is not None:
                self.texts[path] = self.files.get(path)
            else:
                f = self.root(path) / path
                self.texts[path], digest = read_source(f)
                self.read[path] = (f, digest)
            if self.texts[path] is not None:
                self.nodes[path] = file_defs(self.texts[path])
                self.code[path] = kernel_universe.mojo_code(self.texts[path]).split('\n')
                self.ind[path] = line_indents(self.texts[path])
                self.types[path] = file_types(self.code[path], self.ind[path])
                self.declared[path] = declared(self.code[path])
                self.decl_at[path] = declared(self.code[path], True)
                self.at[path] = list(itertools.accumulate(
                    [0] + [len(l) + 1 for l in self.code[path][:-1]]))
                self.aliased[path] = {a[0] for l in range(len(self.code[path]))
                                      for a in line_aliases(self.code[path], l)} | \
                    set(self.declared[path])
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

    def from_files(self, mod: str, orig: str, at: str) -> tuple[str | None, str | None]:
        """What the name `orig` of `from mod import orig` in the file at `at` reaches, the one
        rule the resolver (`member`, `origin`) and the import closure (`import_closure`) read:
        (the file of the module `mod`, `module`: a module's file or a package's `__init__.mojo`;
        the file of its submodule `orig` when it has one: of a package, its directory's
        `orig.mojo` or `orig/__init__.mojo`, and of a module of no file, `module` of
        `mod.orig`, else None). The resolver reads the name in the module's file first and the
        submodule when the file does not define it; the closure reads both."""
        f = self.module(mod, at)
        if f is None:
            return None, self.module(mod + ('' if mod.endswith('.') else '.') + orig, at)
        if posixpath.basename(f) == '__init__.mojo':
            d = posixpath.dirname(f)
            for p in (posixpath.join(d, orig + '.mojo'), posixpath.join(d, orig, '__init__.mojo')):
                if self.text(p) is not None:
                    return f, p
        return f, None

    def span(self, path: str, i: int, end: int) -> tuple[int, int, int]:
        """The scope of the header at line `i` of the file at `path` whose body ends at line `end`
        (exclusive), as code offsets: (the start of line `i`, just after the header's colon,
        `sig_colon`, the start of line `end` or the code's end): a statement after the colon on
        line `i` is in the body, the header before it is not."""
        code, at = self.code[path], self.at[path]
        j, c = sig_colon(code, i)
        return at[i], at[j] + c + 1, at[end] if end < len(code) else at[-1] + len(code[-1])

    def fn_scopes(self, path: str) -> list[tuple[int, int, int]]:
        """The scope (`span`) of each function of the file at `path`, nested ones and methods
        included (a `def` or `fn` line at any depth, its body as `file_defs` reads it:
        `sig_end`, `scope_end`), computed once."""
        if path not in self.scopes:
            self.text(path)
            code, ind = self.code.get(path, []), self.ind.get(path, [])
            self.scopes[path] = [
                self.span(path, i, scope_end(ind, i, sig_end(code, i) + 1, len(code)))
                for i, line in enumerate(code)
                if ind[i] is not None and kernel_universe.DEF.match(line)]
        return self.scopes[path]

    def suite_scopes(self, path: str) -> list[tuple[int, int, int]]:
        """The scope (`span`) of each branch suite of the file at `path` (a line `SUITE` matches
        at any depth, its body the rest of its line after the header's colon and the lines after
        it indented deeper, those inside brackets it opens included, `scope_end`), computed
        once."""
        if path not in self.suites:
            self.text(path)
            code, ind = self.code.get(path, []), self.ind.get(path, [])
            self.suites[path] = [self.span(path, i, scope_end(ind, i, i + 1, len(code)))
                                 for i, line in enumerate(code)
                                 if ind[i] is not None and SUITE.match(line)]
        return self.suites[path]

    def type_scopes(self, path: str) -> list[tuple[int, int, int]]:
        """The scope (`span`) of each type of the file at `path` (`file_types`, in its order)."""
        if path not in self.tscopes:
            self.text(path)
            self.tscopes[path] = [self.span(path, i, e) for _, i, _, e in self.types.get(path, [])]
        return self.tscopes[path]

    def held(self, path: str, at: int | None) -> list[tuple[int, int, int]]:
        """The scopes of the file at `path` whose body holds the code offset `at`, outermost
        first: the function scopes (`fn_scopes`) and the branch suites (`suite_scopes`), each
        from just after its header's colon to its end, so the body of a one-line `def` or suite
        (`def f(): from b import k`, `if c: from b import k`) is its scope; none for None (the
        top level)."""
        if at is None:
            return []
        return sorted([x for x in self.fn_scopes(path) + self.suite_scopes(path)
                       if x[1] <= at < x[2]], key=lambda x: (x[0], -x[2]))

    def moved(self, path: str, line: int, off: int, to: int) -> int:
        """The code offset an alias chain's name is resolved at (`alias_chain`'s line `to`, from
        a use at line `line`, offset `off`): `off` when the chain followed no alias (`to` is
        `line`), else the position of the statement at line `to` (`pos`)."""
        return off if to == line else self.pos(path, to)

    def pos(self, path: str, line: int) -> int:
        """The code offset of the first character of line `line` of the file at `path` that is
        not blank: the position of a statement that starts the line."""
        t = self.code[path][line]
        return self.at[path][line] + len(t) - len(t.lstrip())

    def imports_of(self, path: str) -> list[tuple[tuple, str, tuple]]:
        """The import statements of the file at `path` (its logical statements, `statement_view`:
        one after a `;` or a compound header's colon, or across bracketed lines, included), each
        name they bind with the scopes that hold the statement, outermost first, None (the top
        level) the first (`held` of its line, a function's or a branch suite's): ('from',
        module, original name) for each name of a `from` import by its local name (`as`
        renamings included), ('whole', module) for an `import m [as n]`, ('star', module) for
        `from m import *` (its local name `*`); computed once."""
        if path not in self.imported:
            code = '\n'.join(self.code.get(path, []) if self.text(path) is not None else [])
            opened, depth = [], 0
            for c in code:
                opened.append(depth)
                depth += (c in '([{') - (c in ')]}')
            # the patterns read the logical statements (`statement_view`, every offset kept:
            # a statement's line is that of its offset in `code`)
            view, out = statement_view(code, opened), []

            def scope(m: re.Match) -> tuple:
                return (None, *self.held(path, m.start(1)))
            for m in FROM.finditer(view):
                for w in re.sub(r'[()]', ' ', m.group(2)).split(','):
                    ws = w.split()
                    if ws == ['*']:
                        out.append((scope(m), '*', ('star', m.group(1))))
                    elif ws:
                        out.append((scope(m), ws[-1] if len(ws) == 3 and ws[1] == 'as' else
                                    ws[0], ('from', m.group(1), ws[0])))
            for m in WHOLE.finditer(view):
                out.append((scope(m), m.group(2) or m.group(1), ('whole', m.group(1))))
            self.imported[path] = out
        return self.imported[path]

    def binds(self, path: str, at: int | None = None) -> tuple[dict, dict, list]:
        """The imports that bind names at the code offset `at` of the file at `path` (None: at
        its top level, as a module's attributes), as Mojo's scopes read them (`imports_of`, each
        import's scopes by its offset, `held`): a name is
        bound by the imports of the innermost scope holding `at` that imports it (`held`: a
        function's or a branch suite's; a nested function's own, not its enclosing one's, nor a
        sibling's), else of the next enclosing one, else of the top level: local name -> (module,
        original name) of a `from` import, or None for two or more imports of the name in that
        scope of different targets (`member`: `twice`; one target imported twice is one
        binding), local name -> module of an `import`, and the modules of the `*` imports of
        every scope holding `at` and of the top level and of the branch suites in them (computed
        once a scope). An import in a branch suite (`if`, `else`, `for`, `while`, `with`, `try`
        and the others of `SUITE`) that does not hold `at`, nested in a scope that holds it
        through branch suites only (no function between), binds its names in that scope for a
        use outside the suite as a binding that may or may not have happened: local name ->
        'branch' (`member`: `branch`, an unresolved kind; the reader knows of no rule of Mojo's
        that makes such a binding unconditional), unless every import of the name in that
        scope, the suite's among them, has one target and one of them is not in a suite. A scope
        that binds a name (`import m as a`, `from m import a`, `import a.c`) hides each outer
        binding of it and of a path through it (`import a.b`): `a.b.k` there resolves through
        that scope's `a`, never through an outer `a.b`."""
        chain = [None] + self.held(path, at)
        key = (path, chain[-1])
        if key in self.bound:
            return self.bound[key]
        names, mods, star, stars = {}, {}, [], []
        shadow, levels = set(), {}
        suites = set(self.suite_scopes(path))
        level: dict = {c: [] for c in chain}
        for anc, n, t in self.imports_of(path):
            k = 0
            while k < len(anc) and k < len(chain) and anc[k] == chain[k]:
                k += 1
            if all(x in suites for x in anc[k:]):
                level[chain[k - 1]].append((n, t, k < len(anc)))
        for c in chain:
            # each name's targets in this scope: its own imports' and its branch suites'
            got: dict[str, tuple[set, set]] = {}
            for n, t, branch in level[c]:
                if t[0] == 'star':
                    star.append(t[1])
                    stars.append((t[1], -1 if c is None else c[0]))
                    continue
                got.setdefault(n, (set(), set()))[branch].add(t)
            local: dict[str, tuple | str | None] = {
                n: None if len(own) > 1 else 'branch' if sub and not sub <= own else
                next(iter(own)) for n, (own, sub) in got.items()}
            for n in {n.split('.')[0] for n in local}:
                # a scope's binding of a name hides every outer one of it and of a path through
                # it (`import other as a` hides an outer `import a.b`): a dotted name is looked
                # up through the innermost scope that binds its first name
                for d in (names, mods):
                    for k in [k for k in d if k.split('.')[0] == n]:
                        del d[k]
            for n, t in local.items():
                if c is not None or t == 'branch':
                    shadow.add(n)
                levels[n.split('.')[0]] = -1 if c is None else c[0]
                if t is None or t == 'branch':
                    names[n] = t
                elif t[0] == 'from':
                    names[n] = t[1:]
                else:
                    mods[n] = t[1]
        self.bound[key] = names, mods, star
        self.shadows[key], self.levels[key], self.stars[key] = shadow, levels, stars
        return self.bound[key]

    def may_bind(self, path: str | None, name: str, seen: set | None = None) -> str | None:
        """Why the module whose file is at `path` may bind `name` as an attribute, or None when
        it provably does not: no file of it read (None: the step cannot read what it exports),
        a definition, declaration or import of the name there (`origin` not `other`), or a `*`
        import of its top level whose module may, transitively (a module met again adds
        nothing)."""
        if path is None or self.text(path) is None:
            return 'a module of which no file is read'
        seen = seen if seen is not None else set()
        if path in seen:
            return None
        seen.add(path)
        if self.origin(path, name) != 'other':
            return f'{path} defines, declares or imports it'
        for mod in self.binds(path)[2]:
            if (why := self.may_bind(self.module(mod, path), name, seen)):
                return why
        return None

    def star_beside(self, path: str, name: str, at: int | None = None) -> str | None:
        """Why the import that binds the name `name` (the first name of a dotted one) at the code
        offset `at` of the file at `path` (`binds`: a `from` import or an `import`) is one of two
        bindings of
        it, naming both, or None: a `*` import of a scope holding `at` no outer than that
        import's (`stars`: the same scope, or one inside it) whose module may bind it
        (`may_bind`). The step reads no rule of Mojo's that ranks an explicit import above a `*`
        one, so it takes neither."""
        names, mods, _ = self.binds(path, at)
        key = (path, ([None] + self.held(path, at))[-1])
        first = name.split('.')[0]
        t = names.get(first)
        whole = sorted(k for k in mods if k.split('.')[0] == first)
        if not isinstance(t, tuple) and not whole:
            return None
        lvl = self.levels[key].get(first, -1)
        imp = f'from {t[0]} import {t[1]}' + ('' if t[1] == first else f' as {first}') \
            if isinstance(t, tuple) else f'import {mods[whole[0]]}' + (
                '' if mods[whole[0]] == whole[0] else f' as {whole[0]}')
        for mod, l in self.stars[key]:
            if l >= lvl and (why := self.may_bind(self.module(mod, path), first)):
                return f'`{imp}` and `from {mod} import *` ({why}) in {path}'
        return None

    def inner(self, path: str, at: int | None) -> set[str]:
        """The names an import binds in a scope holding the code offset `at` of the file at
        `path` but the top level (`binds`: a function's, a branch suite's), and those a branch
        suite's import binds there for a use outside it (`branch`, the top level's suites' too):
        each shadows the file's top-level definition or alias of it there."""
        self.binds(path, at)
        return self.shadows[(path, ([None] + self.held(path, at))[-1])]

    def import_level(self, path: str, name: str, at: int | None) -> int | None:
        """The start offset (`span`: its header line's) of the innermost scope holding the code
        offset `at` of the file at `path` whose imports bind `name` there (`binds`; -1: the top
        level's), None when no import binds it: a binding of another kind in a deeper scope is
        nearer the use (`Graph.out` compares the start of the line of `nearest`'s scope), one in
        a shallower scope is hidden by the import."""
        self.binds(path, at)
        return self.levels[(path, ([None] + self.held(path, at))[-1])].get(name)

    def choose(self, path: str, q: str, call: tuple[str, int] | None,
               implicit: bool = False) -> tuple[str, object]:
        """The node a call of `q` defined in the file at `path` is a call of: ('fn', (path, q))
        for one definition; for two or more (overloads), when every one's signature is read,
        ('fn', (path, f'{q}#{k}')) when exactly one of them, the `k`-th (from 0, in the file's
        order), binds the call's arguments (`call`: the text and the offset of the bracket after
        the call's name, `call_args`; `fits` of the definition's `def_args`, `implicit` for a call
        `self.f`), and ('fns', [each such node]) when two or more do (the arguments' types, which
        would tell them apart, are not read); else 'overloaded' (none binds them, arguments not
        read, or a signature not read: unknown, it may bind them too); 'method' for no
        definition."""
        defs = [d for d in self.nodes.get(path, []) if d[0] == q]
        if len(defs) == 1:
            return 'fn', (path, q)
        if not defs:
            return 'method', None
        got = call_args(*call) if call is not None else None
        sigs = [def_args(self.code[path], d, j, implicit) for _, d, j, _ in defs]
        hit = [k for k, a in enumerate(sigs) if got is not None and fits(a, got)]
        if len(hit) == 1 and None not in sigs:
            return 'fn', (path, f'{q}#{hit[0]}')
        if len(hit) > 1 and None not in sigs:
            return 'fns', [(path, f'{q}#{k}') for k in hit]
        return 'overloaded', None

    def top_aliases(self, path: str, name: str) -> list[int]:
        """The lines of the file at `path` outside its functions and types (`file_defs`' nodes,
        `file_types`: its top level) whose statements bind `name` by a `comptime`, `alias` or
        `var` (`alias_named`), or declare it whatever its value (`declared`: `comptime picked =
        (k)`, `var picked: T`, `var picked, x = k, 1`, a name bound with a value `alias_value`
        does not read)."""
        self.text(path)
        if name not in self.aliased.get(path, set()):
            return []
        inside = [(d, k) for _, d, _, k in self.nodes.get(path, [])] + \
            [(i, e) for _, i, _, e in self.types.get(path, [])]
        code, decl = self.code[path], set(self.declared.get(path, {}).get(name, ()))
        return [l for l in range(len(code)) if not any(x <= l < z for x, z in inside)
                and (l in decl or alias_named(code, l, name))]

    def member(self, path: str | None, name: str, seen=None,
               call: tuple[str, int] | None = None, at: int | None = None) -> tuple[str, object]:
        """What `name` is in the file at `path`: ('fn', node) (an overload by `call`'s arguments,
        `choose`), ('struct', (path, its name there)), ('module', path), or an unresolved kind;
        a name the file imports is followed to its module (re-exports), under the name it has
        there (`from m import S as T`: `T` is `S` of m's file, and `T.f` is `S.f`); a name the
        file binds at its top level by a `comptime`, `alias` or `var` (`top_aliases`) and in no
        other way, once, to a name or a dotted name (`alias_value`: `comptime other = k`, `alias
        other = a.k`, `k[...]` a specialization of `k`) is what that name is there, followed in
        turn (`resolve` for a dotted one); bound so twice or more, or beside an import of it, or
        to another value (a call, an expression, `(k)`, a parametric alias) or none (`var k: T`:
        a name bound with an unread value, `declared`), or met again while it is followed (a
        cycle): `alias`, an unresolved kind (the step does not read which definition,
        if any, the name is). The imports read are those that bind names at offset `at` (`binds`;
        None, the top level: a module's attributes, as every file an import reaches is read): one
        in a function scope holding `at` shadows the file's top-level definition or alias of the
        name (`inner`), and two of the name in one scope of different targets are `twice`, an
        unresolved kind."""
        if path is None:
            return 'outside', None
        seen = seen or set()
        if (path, name) in seen:
            return 'other', None
        seen.add((path, name))
        self.text(path)
        shadow = name in self.inner(path, at)
        if not shadow and any(d[0] == name for d in self.nodes.get(path, [])):
            return self.choose(path, name, call)
        if not shadow and any(d[0].startswith(name + '.') for d in self.nodes.get(path, [])):
            return 'struct', (path, name)
        names, mods, star = self.binds(path, at)
        if names.get(name, ()) is None:
            return 'twice', None
        if names.get(name) == 'branch':
            return 'branch', None
        if (name in names or name in mods) and self.star_beside(path, name, at):
            return 'twice', None
        if not shadow and (tops := self.top_aliases(path, name)):
            v = alias_value(self.code[path], tops[0], name) if len(tops) == 1 and \
                name not in names and name not in mods else None
            if v is None or (path, v.split('.')[0]) in seen or (path, name) in self.following:
                return 'alias', None
            if '.' not in v:
                return self.member(path, v, seen, call)
            self.following.add((path, name))
            try:
                return self.resolve(path, '', v, call=call)
            finally:
                self.following.discard((path, name))
        if name in names:       # the module's name, else its submodule's (`from_files`)
            f = self.module(names[name][0], path)
            got = ('outside', None) if f is None else self.member(f, names[name][1], seen, call)
            if got[0] in ('outside', 'other') and (sub := self.from_files(*names[name], path)[1]):
                return 'module', sub
            return got
        if name in mods:
            f = self.module(mods[name], path)
            return ('module', f) if f else ('outside', None)
        for mod in star:
            got = self.member(self.module(mod, path), name, seen, call)
            if got[0] in ('fn', 'fns', 'struct', 'module', 'overloaded', 'alias', 'twice',
                          'branch'):
                return got
        return 'other', None

    def origin(self, path: str | None, name: str, seen=None,
               at: int | None = None) -> tuple[str, str] | str:
        """The file and the name of the definition (a function, its overloads, a struct, a
        `comptime`, `alias` or `var`) `name` at offset `at` of the file at `path` is (None: its top
        level), followed through the imports and re-exports as `member` follows them (the imports
        that bind names there, `binds`, one in a function scope holding `at` shadowing a
        definition of the file, `inner`), without choosing an overload; for a name a file imports
        from a module of no file the graph reads (the standard library's), that file and the name;
        else `module`, `outside` (no file at `path`), `twice` (two imports of it in one scope, of
        different targets) or `other`."""
        if path is None:
            return 'outside'
        seen = seen or set()
        if (path, name) in seen:
            return 'other'
        seen.add((path, name))
        self.text(path)
        if name not in self.inner(path, at) and (
                any(d[0] == name or d[0].startswith(name + '.') for d in self.nodes.get(path, []))
                or any(d[0] == name for d in self.types.get(path, [])) or
                name in self.aliased.get(path, set())):
            return path, name
        names, mods, star = self.binds(path, at)
        if names.get(name, ()) is None:
            return 'twice'
        if names.get(name) == 'branch':
            return 'branch'
        if (name in names or name in mods) and self.star_beside(path, name, at):
            return 'twice'
        if name in names:       # the module's name, else its submodule's (`from_files`)
            f = self.module(names[name][0], path)
            got = (path, name) if f is None else self.origin(f, names[name][1], seen)
            return 'module' if (f is None or got in ('outside', 'other')) and \
                self.from_files(*names[name], path)[1] else got
        if name in mods:
            return 'module' if self.module(mods[name], path) else 'outside'
        for mod in star:
            if isinstance(got := self.origin(self.module(mod, path), name, seen), tuple):
                return got
        return 'other'

    def resolve(self, path: str, scope: str, dotted: str, bound: set[str] | frozenset = frozenset(),
                call: tuple[str, int] | None = None, at: int | None = None) -> tuple[str, object]:
        """The node a name or dotted name used in function `scope` of the file at `path`, at its
        offset `at` (the imports that bind names there, `binds`; None: the top level's only), which
        binds the names `bound`, refers to: ('fn', (path, name)) (an overload by the arguments of
        the call `call`, `choose`), ('fns', [(path, name), ...]) for each of two or more overloads
        that bind them, or an unresolved kind (the class docstring's rule: `local` for a bound
        name, `method` for a bound name's member)."""
        parts = dotted.split('.')
        if parts[0] in bound:
            return ('local' if len(parts) == 1 else 'method'), None
        if len(parts) == 1:
            return self.member(path, parts[0], call=call, at=at)
        if parts[0] in ('self', 'Self') and '.' in scope and len(parts) == 2:
            return self.choose(path, scope.rsplit('.', 1)[0] + '.' + parts[1], call,
                               parts[0] == 'self')
        names, mods, _ = self.binds(path, at)
        for k in range(len(parts) - 1, 0, -1):        # `import a.b` then `a.b.f`
            if '.'.join(parts[:k]) in mods:
                if parts[0] in names:      # `import a.b` and `from m import a` both bind `a`
                    return ('branch' if names[parts[0]] == 'branch' else 'twice'), None
                if self.star_beside(path, parts[0], at):
                    return 'twice', None
                f = self.module(mods['.'.join(parts[:k])], path)
                return self.chain(f, parts[k:], call) if f else ('outside', None)
        kind, what = self.member(path, parts[0], at=at)
        if kind == 'module':
            return self.chain(what, parts[1:], call)
        if kind == 'struct' and len(parts) == 2:
            return self.choose(what[0], what[1] + '.' + parts[1], call)
        if kind in ('outside', 'overloaded', 'alias', 'twice', 'branch'):
            return kind, None
        return 'method', None

    def chain(self, path: str, parts: list[str],
              call: tuple[str, int] | None = None) -> tuple[str, object]:
        """`parts` (a dotted name's rest) looked up from the module at `path` (`call` as in
        `resolve`)."""
        kind, what = self.member(path, parts[0], call=call if len(parts) == 1 else None)
        if len(parts) == 1:
            return (kind, what) if kind in ('fn', 'fns', 'outside', 'overloaded', 'alias',
                                            'twice', 'branch') else ('other', None)
        if kind == 'module':
            return self.chain(what, parts[1:], call)
        if kind == 'struct' and len(parts) == 2:
            return self.choose(what[0], what[1] + '.' + parts[1], call)
        return (kind, None) if kind in ('outside', 'alias', 'twice', 'branch') else \
            ('method', None)

    def out(self, node: tuple[str, str]) -> tuple[set, set]:
        """The node's edges, computed once: (the nodes its body calls, the nodes it launches). A
        node `<function>/<name>` (`/<name>` again for each level deeper) is the one function of
        that name nested directly in the scope before it (`child`; none or two: no edges), its
        body its own lines, outside the functions nested in it (`fn_parts`), its names bound by
        its scopes and those that hold it; a bare name called where its nearest binding is the
        one function of that name nested directly in that scope (`nearest`, `nested`) is a call
        of that node, and so is such a name where it is not called (`BARE`: passed as a value or
        a parameter, as `unswitch(c, f)` or `ctx.execution_time(f, n)`) in a body that does not
        launch that node, so a nested function's calls and launches are reached only through a
        call, a launch or a mention of it. A node `<name>#<k>` is the `k`-th definition (from 0)
        of `name` only (`choose`), a node `<name>` with two or more definitions all of them. An
        edge is a must-edge only from a call or launch in a statement sure to run each time the
        body runs (`sure_spans`) of a node of one definition, by a call one definition binds,
        the callee invoked (`invocation`: its argument list after it, so a name only specialized
        or passed, `comptime saved = f[1]`, an escaped value, is a may-edge to what it names);
        every other is a may-edge (`may`, `may_launch`), which `walk` never puts on a chain of
        must-edges."""
        if node in self.edges:
            return self.edges[node]
        path, name = node
        head, *chain = name.split('/')
        top, _, which = head.partition('#')
        self.text(path)
        code = self.code.get(path, [])
        calls, launched = set(), set()
        ev = self.events.setdefault(node, [])
        self.edges[node] = (calls, launched)
        defs = [n for n in self.nodes.get(path, []) if n[0] == top]
        for nth, (q, d, i, k) in enumerate(defs):
            if which and nth != int(which):
                continue
            parts = fn_parts(code, self.ind[path], self.nodes[path], self.types[path], d, i, k)
            own = parts[0][0][0]
            for n in chain:
                if (own := child(code, parts[0], own[0], n)) is None:
                    break
            if own is None:
                continue
            parts = fn_parts(code, self.ind[path], self.nodes[path], self.types[path], d, i, k,
                             own)
            binding, _, body, breaks, _ = parts
            bound_at = [set().union(*(n for (a, _, c), n in binding if a <= l < c))
                        for l in range(d, k)]
            # a launched name read where it is bound (`launch_target`), so resolved with no names
            # bound: no scope holding the line it is read at binds its first component
            # the name an alias chain gives resolved at the line of its last alias (`alias_chain`:
            # the scope that binds it, not the launch's)
            # the launched name's nearest binding (`import_level` beside `nearest`, the
            # function's own bindings, and the file's top-level alias at -1): an import nearer
            # the launch is read, never an outer alias or binding (`launch_target`'s); an import
            # in the scope of another binding of the name it read is two bindings, not followed
            # each position read by code offset (`fn_parts`: the body's offset `o` is the file's
            # `base + o`), the scopes' by `span`; `nearest`'s scope compared by its line's start
            base, at0 = self.at[path][own[1]], self.at[path]
            # the statements sure to run each time the body runs (`sure_spans`; none of a node of
            # two or more definitions, of which the step does not read which runs): an edge of
            # a call or launch in one is a must-edge, every other a may-edge (`may`, `may_launch`)
            view, one = logical(body), bool(which) or len(defs) == 1

            def decided(o: int, s: str) -> bool | None:
                # a `comptime if` on the pinned target predicate (`TARGET_IF`), the name
                # resolved where it is read to the pinned definition (`pinned`): the compile
                # decides it (True in every compile of the sweep, `PINNED_CALLS`), so the `if`
                # suite is compiled for `has_accelerator()` and the `else` one for its `not`
                if not (x := TARGET_IF.match(s)):
                    return None
                o2 = o + x.start(2)
                names = bound_at[own[1] + bisect.bisect_left(breaks, o2) - d]
                r = self.resolve(path, top, x.group(2), names, (view, view.index('(', o2)),
                                 base + o2) if x.group(2) not in names else (None, None)
                return x.group(1) is None if r[0] == 'fn' and self.pinned(r[1]) else None
            spans = sure_spans(body, view, decided) if one else []
            starts = [a for a, _ in spans]
            if one:
                self.bodies[node] = (body, view, base)
            if not chain:
                self.sure_at.setdefault(node, []).extend((base + a, view[a:b]) for a, b in spans)

            def at_sure(o: int) -> bool:
                x = bisect.bisect_right(starts, o) - 1
                return x >= 0 and o < spans[x][1]
            for la, w, t, lo in body_launches(code, parts, own[1], self.unfollowed):
                first, got = w.partition('.')[0], None
                imp, near = self.import_level(path, first, base + lo), nearest(binding, la, first)
                near = -1 if near is None else at0[near]
                if imp is not None and imp > near:
                    if (r := self.resolve(path, top, w, at=base + lo))[0] == 'fn':
                        got = r[1]
                elif imp is not None and imp == near and (near != -1 or t != w):
                    self.unresolved['alias'] += 1
                    self.blind.setdefault(node, collections.Counter())['alias'] += 1
                elif t is not None and t.startswith('/'):
                    got = (path, head + t)
                elif t is not None and (r := self.resolve(path, top, t, at=self.moved(
                        path, la, base + lo, alias_chain(code, parts[1], binding, la, w,
                                                         parts[4])[1])))[0] == 'fn':
                    got = r[1]
                if got is not None:
                    launched.add(got)
                    ev.append((lo, 'launch', frozenset({got}), at_sure(lo), True))
            # the calls, each callee paired with its argument list in the body's logical view
            # (`logical`: a call across lines inside brackets or a backslash continuation is one)
            # a name with no argument list after it (`invocation`: `comptime saved = f[1]`, an
            # escaped function value) is no call: an edge to what it names is a may-edge
            for m in CALL.finditer(view):
                if m.group(1) in KEYWORDS or 'enqueue_function' in m.group(1):
                    continue
                at = own[1] + bisect.bisect_left(breaks, m.start())
                bound = bound_at[at - d]
                if m.group(1) in bound and (x := nearest(binding, at, m.group(1))) is not None \
                        and (t := nested(code, binding, x, m.group(1))) is not None:
                    self.resolved += 1
                    calls.add((path, head + t))
                    inv = invocation(view, m.end() - 1)[1] is not None
                    ev.append((m.start(), 'call', frozenset({(path, head + t)}),
                               inv and at_sure(m.start()), inv))
                    continue
                q, b = m.group(1), m.end() - 1
                if view[b] == '[' and (e := bracket_items(view, b)) and (
                        x := MEMBER_CALL.match(view, e[1])):      # `S[...].f(`: `S.f`
                    q, b = q + '.' + x.group(1), x.end() - 1
                # a first component no scope binds, read through the file's alias of it where
                # the alias binds it, as a launch's is (`alias_chain`): `comptime T = S[...]`,
                # then `T.f(...)`, is a call of `S.f`, its target resolved at the alias's line
                # (the imports of the scopes holding it, not the call's), unless an import binds
                # it there (`import_level`: an import in a scope holding the call is nearer than
                # the top-level alias, and one at the top level beside it is two bindings,
                # `member`'s `alias`)
                first, line = q.partition('.')[0], base + m.start()
                if first not in bound and first not in ('self', 'Self') and first in \
                        self.aliased.get(path, ()) and \
                        self.import_level(path, first, line) is None and (t := alias_chain(
                            code, parts[1], binding, at, q, self.types[path]))[0] not in (None, q):
                    q, bound, line = t[0], frozenset(), self.moved(path, at, line, t[1])
                kind, what = self.resolve(path, top, q, bound, (view, b), line)
                inv = invocation(view, b)[1] is not None
                if kind == 'fn':
                    self.resolved += 1
                    calls.add(what)
                    ev.append((m.start(), 'call', frozenset({what}), inv and at_sure(m.start()),
                               inv))
                elif kind == 'fns':        # two or more overloads bind the arguments: each
                    self.resolved += 1
                    self.alike += 1
                    calls.update(what)
                    ev.append((m.start(), 'call', frozenset(what), False, inv))
                else:
                    self.unresolved[kind] += 1
                    self.blind.setdefault(node, collections.Counter())[kind] += 1
                    self.blind_at.setdefault(node, []).append((m.start(), kind, q,
                                                               at_sure(m.start())))
            # a nested function named where it is not called (passed as a value or a parameter):
            # an edge to its node too, as for a call of it (a launched one, by its launch, is not)
            inner = {m.group(1) for (x, _, _), _ in binding[1:]
                     if (m := kernel_universe.DEF.match(code[x]))}
            for m in BARE.finditer(body):
                if m.group(0) not in inner:
                    continue
                at = own[1] + bisect.bisect_left(breaks, m.start())
                if m.group(0) in bound_at[at - d] and (
                        x := nearest(binding, at, m.group(0))) is not None and (
                        t := nested(code, binding, x, m.group(0))) is not None \
                        and (path, head + t) not in launched:
                    calls.add((path, head + t))
                    ev.append((m.start(), 'call', frozenset({(path, head + t)}), False, False))
        return calls, launched

    def pinned(self, node: tuple[str, str]) -> bool:
        """Whether `node` is a definition of a pinned function of `PINNED_CALLS` (its name, an
        overload's `#<k>` dropped, in the pinned file, the file read at the pinned digest: the
        digest of the bytes read, `read`, else of the text, a self-test's tree)."""
        name = re.sub(r'#[0-9]+$', '', node[1])
        if name not in PINNED_CALLS or PINNED_CALLS[name][0] != node[0] or \
                (text := self.text(node[0])) is None:
            return False
        got = self.read[node[0]][1] if node[0] in self.read else \
            hashlib.sha256(text.encode()).hexdigest()
        return got == PINNED_CALLS[name][1]

    def aborts(self, node: tuple[str, str]) -> bool:
        """Whether `node` is a definition of the pinned `abort` (`pinned`, `PINNED_CALLS`)."""
        return re.sub(r'#[0-9]+$', '', node[1]) == 'abort' and self.pinned(node)

    def never(self, node: tuple[str, str]) -> bool:
        """Whether a call of `node` never returns: the pinned `abort` (`aborts`), or a function
        whose body never returns (`noreturn`)."""
        return self.aborts(node) or self.noreturn(node)

    def stops(self, node: tuple[str, str]) -> list[int]:
        """The code offsets in `node`'s body of its calls that never return, in order: a callee
        invoked whose every node binding the call (one, or each overload of `fns`) never returns
        (`never`)."""
        self.out(node)
        return [o for o, kind, ts, _, inv in self.events.get(node, [])
                if kind == 'call' and inv and ts and all(self.never(t) for t in ts)]

    def noreturn(self, node: tuple[str, str]) -> bool:
        """Whether `node`'s body never returns, computed once for the nodes its calls reach
        (every edge, `out`), together: the greatest fixed point of `halts` over them (each assumed
        never to return, then each whose body has a path that returns, `halts` with the offsets of
        its calls of the nodes still assumed so, or of the pinned `abort`, `stops`, read as
        returning, until none changes), so a recursion with no path out never returns; a node of
        no body read (none or two or more definitions, `bodies`) returns."""
        if node in self._noreturn:
            return self._noreturn[node]
        part, todo = set(), [node]
        while todo:
            if (n := todo.pop()) in part or n in self._noreturn:
                continue
            part.add(n)
            todo.extend(self.out(n)[0])
        nr = {n for n in part if n in self.bodies}

        def stops(n):
            return {o for o, kind, ts, _, inv in self.events.get(n, []) if kind == 'call' and inv
                    and ts and all(self.aborts(t) or (t in nr if t in part else self.never(t))
                                   for t in ts)}
        changed = True
        while changed:
            changed = False
            for n in sorted(nr):
                if not halts(*self.bodies[n][:2], stops(n)):
                    nr.discard(n)
                    changed = True
        for n in part:
            self._noreturn[n] = n in nr
        return self._noreturn[node]

    def cut(self, node: tuple[str, str]) -> tuple[int, int] | None:
        """Where `node`'s sure span ends at a call that never returns (`stops`, the first by
        offset): (the code offset in the body of the logical statement that holds it, the call's
        own), or None for none: a call that never returns ends the span as a `raise` does, the
        call itself sure to run, every other call and launch of that statement and after it not
        (`must`)."""
        if not (got := self.stops(node)) or node not in self.bodies:
            return None
        view = self.bodies[node][1]
        return view.rfind('\n', 0, got[0]) + 1, got[0]

    def must(self, node: tuple[str, str]) -> tuple[set, set]:
        """`node`'s must-edges, computed once: (the nodes its body calls on one, the nodes it
        launches on one), the calls and launches in a statement sure to run each time the body
        runs (`out`'s `events`: by a call one definition binds, the callee invoked) before the
        statement of its first call that never returns (`cut`; that call included); every other
        edge of `out` is a may-edge, which `walk` never puts on a chain of must-edges."""
        if node in self._must:
            return self._must[node]
        self.out(node)
        c = self.cut(node)
        calls, launched = set(), set()
        for o, kind, ts, sure, _ in self.events.get(node, []):
            if sure and (c is None or o < c[0] or o == c[1]):
                (calls if kind == 'call' else launched).update(ts)
        self._must[node] = (calls, launched)
        return calls, launched

    def may_why(self, node: tuple[str, str], o: int, kind: str, ts: frozenset, inv: bool) -> str:
        """Why the edge of `node`'s call or launch at the body offset `o` (`out`'s `events`) is
        a may-edge (`must`), in the words a source candidate's refusal names it with: a name with
        no argument list after it (an escaped value), a call two or more overloads bind, a call in
        a function of two or more definitions (the step does not read which runs), a statement in
        no sure span (`may_kind`: under a compound statement, in its header, after a `return`, a
        `raise` or a `while`, in a short-circuit operand), or after a call that never returns
        (`cut`)."""
        if not inv:
            return 'a function named with no call of it (an escaped value)'
        if kind == 'call' and len(ts) > 1:
            return 'a call two or more overloads bind'
        if node not in self.bodies:
            return 'in a function of two or more definitions'
        if (c := self.cut(node)) is not None and o >= c[0] and o != c[1]:
            got = [ts for x, k, ts, _, _ in self.events.get(node, []) if x == c[1] and k == 'call']
            names = sorted({re.sub(r'#[0-9]+', '', t[1]) for t in (got[0] if got else ())})
            return f'after a call of {", ".join(names) or "a function"}, which never returns'
        return may_kind(*self.bodies[node][:2], o) or 'in no statement sure to run'

    def may_edges(self, test: str, hit: typing.Callable[[tuple[str, str]], bool],
                  files: set[str] | None = None) -> list[tuple[str, str, int]]:
        """The first may-edge of each chain of calls from an entry of the test file at `test`
        (`entries`) to a launch of a node `hit` accepts, the chains through the functions of the
        files `files` only (when given: order.tsv's files of the chains, `reach_chains`): (why,
        path, line from 1) of each, sorted: a call or launch on a chain whose caller a chain of
        must-edges from a sure entry reaches (`sure_entries`, `must`) while the edge is no
        must-edge (`may_why`), and an entry on a chain that is not sure (`a test_ function the
        runner may not run`, `entry_sets`). Read for a source candidate's refusal, which names
        them; [] when none is found."""
        ent, sure = self.entries(test), set(self.sure_entries(test))
        start = [(test, q) for q in ent]
        seen, back, todo, launching = set(start), collections.defaultdict(set), list(start), set()
        while todo:
            n = todo.pop()
            if files is not None and n[0] not in files:
                continue
            calls, launched = self.out(n)
            if any(hit(x) for x in launched):
                launching.add(n)
            for c in sorted(calls):
                back[c].add(n)
                if c not in seen:
                    seen.add(c)
                    todo.append(c)
        on, todo = set(launching), list(launching)
        while todo:
            for x in back[todo.pop()]:
                if x not in on:
                    on.add(x)
                    todo.append(x)
        must, todo = {(test, q) for q in sure} & on, [(test, q) for q in sure if (test, q) in on]
        while todo:
            for c in self.must(todo.pop())[0]:
                if c in on and c not in must:
                    must.add(c)
                    todo.append(c)

        def line(path: str, at: int) -> int:
            return bisect.bisect_right(self.at[path], at)
        out = {(f'{q}, a `test_` function the runner may not run', test,
                min(self.node_lines((test, q)) or {0})) for q in ent
               if q not in sure and (test, q) in on}
        for n in sorted(must):
            mc, ml = self.must(n)
            base = self.bodies[n][2] if n in self.bodies else None
            for o, kind, ts, _, inv in self.events.get(n, []):
                if kind == 'call' and any(x in on and x not in must for x in ts) and \
                        not ts <= mc or kind == 'launch' and any(hit(x) for x in ts) and \
                        not ts <= ml:
                    out.add((self.may_why(n, o, kind, ts, inv), n[0],
                             line(n[0], base + o) if base is not None else
                             min(self.node_lines(n) or {0})))
        return sorted(out, key=lambda x: (x[1], x[2], x[0]))

    def node_lines(self, node: tuple[str, str]) -> set[int]:
        """The lines (from 1) of the `def` lines of the definitions a node names, those `out`
        reads: of `<name>#<k>` the `k`-th definition of `name`, of `<name>` each one, and of
        `<function>/<name>` the one function of that name nested directly in the function (`child`;
        none or two: none)."""
        path, name = node
        head, *chain = name.split('/')
        top, _, which = head.partition('#')
        self.text(path)
        code, out = self.code.get(path, []), set()
        for nth, (q, d, i, k) in enumerate(n for n in self.nodes.get(path, []) if n[0] == top):
            if which and nth != int(which):
                continue
            if not chain:
                out.add(d + 1)
                continue
            parts = fn_parts(code, self.ind[path], self.nodes[path], self.types[path], d, i, k)
            own = parts[0][0][0]
            for n in chain:
                if (own := child(code, parts[0], own[0], n)) is None:
                    break
            if own is not None:
                out.add(own[0] + 1)
        return out

    def reaches(self, test: str) -> list[tuple[tuple[str, str], str]]:
        """The nodes some function of the test file at `test` launches through a chain of calls,
        each with each wrapper it is reached through (`walk`: the first function of another file
        on a chain, `path:name:line`, or `-` when the chain stays in the test file), one pair a
        node and wrapper, sorted; a launch of a function the test file defines itself is not
        listed (`own_launches` lists those)."""
        return sorted((t, w) for t, ws in self.walk(test)[0].items() for w in ws)

    def entries(self, test: str) -> list[str]:
        """The functions of the test file at `test` that Mojo may run, sorted: its top-level
        `main` (a `def` or `fn` at the file's top level, not a type's), and, when a `main`'s body
        names the pinned test runner's discovery (`DISCOVERY`), each top-level function the
        runner's rule selects (`test_` names, each `def() raises` with no parameter: `CONFORMING`;
        one of another signature makes the discovery raise, so none is selected); [] when there is
        no `main` (a file the reader finds no entry of: its rows are a `source candidate`). The
        call graph's chains start at these (`walk`), not at every function of the file; those
        sure to run are `sure_entries`'."""
        return self.entry_sets(test)[1]

    def sure_entries(self, test: str) -> list[str]:
        """The entries of the test file at `test` (`entries`) that run each time it runs: `main`,
        and the `test_` functions the discovery selects only when `main` runs the suite on a
        must-edge (`entry_sets`); the chains of must-edges start at these only (`walk`)."""
        return self.entry_sets(test)[0]

    def entry_sets(self, test: str) -> tuple[list[str], list[str]]:
        """(`sure_entries`, `entries`) of the test file at `test`, computed once. The selected
        `test_` functions are sure entries only when a statement of `main`'s body sure to run
        (`sure_spans`, a `main` of one definition) is `RUN_SUITE`, the pinned runner's discovery of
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
        `argv()`, :484, :566-586)."""
        if test in self._entry_sets:
            return self._entry_sets[test]
        self.text(test)
        code, ind = self.code.get(test, []), self.ind.get(test, [])
        top = [(q, d, j, k) for q, d, j, k in self.nodes.get(test, [])
               if '.' not in q and d < len(ind) and ind[d] == 0]
        mains = [n for n in top if n[0] == 'main']
        if not mains:
            self._entry_sets[test] = ([], [])
            return [], []
        out, tests = {'main'}, set()
        if any(DISCOVERY.search('\n'.join(code[d:k])) for _, d, _, k in mains):
            found = [n for n in top if n[0].startswith('test_')]
            if all(CONFORMING.fullmatch(' '.join(code[d:j + 1]).split(':', 1)[0].strip() + ':')
                   for _, d, j, _ in found):
                tests = {q for q, *_ in found}
        runs = [o for o, s in self.sure_stmts(test, 'main') if RUN_SUITE.fullmatch(s.strip())]
        sure = out | tests if tests and len(mains) == 1 and any(
            self.suite_pinned(test, o) for o in runs) else out
        self._entry_sets[test] = (sorted(sure), sorted(out | tests))
        return self._entry_sets[test]

    def sure_stmts(self, test: str, name: str) -> list[tuple[int, str]]:
        """The statements sure to run each time the top-level function `name` of the file at
        `test` runs (`Graph.out`'s `sure_spans` of its body), each (its code offset in the file,
        its text in the logical view): none for a name of no definition or two or more."""
        self.out((test, name))
        c = self.cut((test, name))
        return [(o, s) for o, s in self.sure_at.get((test, name), [])
                if c is None or o < self.bodies[test, name][2] + c[0]]

    def suite_pinned(self, test: str, at: int) -> bool:
        """Whether `TestSuite` at the code offset `at` of the file at `test` is the pinned test
        runner's (`sweep_scope.pin_check`, the one check of every pinned name, of `PINNED_SUITE`
        over this graph's files, the import `from std.testing import TestSuite`)."""
        from sweep_scope import Env, PINNED_SUITE, Src, pin_check  # (sweep_scope imports this)
        s = Src(self.text(test) or '', test)
        s.graph = self
        return pin_check(Env(s, at, {}), 'TestSuite', ('std.testing',),
                         PINNED_SUITE['TestSuite'], toolchain=False) is None

    def blind_calls(self, test: str) -> collections.Counter:
        """The kinds of the calls the graph does not resolve (`out`: a callee no file read
        defines, a method, a local, ...) in the bodies of the functions on the chains of calls from
        the entry of the test file at `test` (`entries`, every edge, may-edges too), counted: empty
        when every call on every chain from the entry is resolved, so no chain reaches a function
        the graph does not see (the witness step reads the launches of the test's import closure
        unless it is empty, `import_closure`). No entry: every function of the file, as no entry
        bounds what runs."""
        self.text(test)
        start = [(test, q) for q in self.entries(test)] or \
            [(test, q) for q, *_ in self.nodes.get(test, [])]
        out, seen, todo = collections.Counter(), set(start), list(start)
        while todo:
            n = todo.pop()
            calls, _ = self.out(n)
            out.update(self.blind.get(n, {}))
            for c in sorted(calls - seen):
                seen.add(c)
                todo.append(c)
        return out

    def own_launches(self, test: str) -> list[str]:
        """order.tsv's `own` entries of the test file at `test` (`own_entries` reads them back):
        for each function of it that some function of it launches through a chain of calls from
        its entry (`walk`: the file's own kernels, which `reaches` does not list), sorted,
        `name:line:offset`: the last component of the node's name (after its last `.` or `/`),
        the line (from 1) and the code offset of its `def` (`node_lines`, `pos`: the
        definition's identity in the test) when the node is one definition, `-:-` when it is
        two or more (the step does not read which one runs), then `?` when no chain of
        must-edges launches it (`walk`: a may-edge, a call two or more overloads bind, on every
        chain to it)."""
        out = set()
        for (p, q), must in self.walk(test)[1].items():
            n, ls = re.split(r'[./]', re.sub(r'#[0-9]+', '', q))[-1], self.node_lines((p, q))
            at = f'{min(ls)}:{self.pos(p, min(ls) - 1)}' if len(ls) == 1 else '-:-'
            out.add(f'{n}:{at}{"" if must else "?"}')
        return sorted(out)

    def wrapper(self, node: tuple[str, str]) -> str:
        """The wrapper label of `node`, a function of another file than the test's that a test
        function calls: `path:name`, `name` without an overload's `#<k>`, then `:<line>` of its
        definition when `node_lines` gives one line (none for a definition it does not read)."""
        if node not in self._wrappers:
            ls = self.node_lines(node)
            self._wrappers[node] = (f'{node[0]}:{re.sub(r"#[0-9]+", "", node[1])}'
                                    f'{":" + str(min(ls)) if len(ls) == 1 else ""}')
        return self._wrappers[node]

    def walk(self, test: str) -> tuple[dict[tuple[str, str], dict[str, bool]],
                                       dict[tuple[str, str], bool],
                                       dict[tuple, dict[tuple[str, str], bool]]]:
        """The launches of the chains of calls from the functions of the test file at `test`:
        the nodes of other files launched, each with every wrapper it is reached through (the
        first function of another file on a chain, `wrapper`, or `-` when the chain stays in the
        test file) and, for each, whether a chain through that wrapper of must-edges only reaches
        it (each wrapper its own path evidence: a chain through another wrapper never makes it
        must; `reaches`); the test file's own nodes launched, each with whether a chain of
        must-edges only launches it (`own_launches`); and, for each node
        launched and each wrapper but `-`, every function of another file than the test's on a
        chain through that wrapper to a function that launches the node (the wrapper itself
        included: a function nested in the launch's chain launches it too, so the witness step
        reads each one's file), each with whether a chain of must-edges only holds it. The states
        walked are (node, wrapper) pairs, first over must-edges only (`Graph.out`: no may-edge
        and no may-launch) from the entries sure to run (`sure_entries`), then over every edge
        from every entry (`entries`); the functions on the chains are the states of that wrapper
        from which a state of it that launches the node is reached, read back over the edges
        walked."""
        start = {True: [(test, q) for q in self.sure_entries(test)],
                 False: [(test, q) for q in self.entries(test)]}
        found: dict[tuple[str, str], dict[str, bool]] = {}
        own: dict[tuple[str, str], bool] = {}
        via: dict[tuple, dict[tuple[str, str], bool]] = {}
        for sure in (True, False):
            todo = collections.deque((n, '-') for n in start[sure])
            seen = set(todo)
            back = collections.defaultdict(set)     # a state -> the states that call it
            at = collections.defaultdict(set)       # (node, wrapper) -> the states launching it
            while todo:
                n, w = todo.popleft()
                calls, launched = self.out(n)
                for t in sorted(self.must(n)[1] if sure else launched):
                    if t[0] == test:
                        own[t] = own.get(t, False) or sure
                    if t[0] != test:
                        ws = found.setdefault(t, {})
                        ws[w] = ws.get(w, False) or sure
                        if w != '-':
                            at[t, w].add((n, w))
                for c in sorted(self.must(n)[0] if sure else calls):
                    cw = w if w != '-' or c[0] == test else self.wrapper(c)
                    back[c, cw].add((n, w))
                    if (c, cw) not in seen:
                        seen.add((c, cw))
                        todo.append((c, cw))
            for (t, w), states in sorted(at.items()):
                on, todo = set(states), list(states)
                while todo:
                    for x in back[todo.pop()]:
                        if x[1] == w and x not in on:
                            on.add(x)
                            todo.append(x)
                fs = via.setdefault((t, w), {})
                for n, _ in on:
                    if n[0] != test:
                        fs[n] = fs.get(n, False) or sure
        return found, own, via


KEYWORDS = {'def', 'fn', 'if', 'elif', 'while', 'for', 'return', 'struct', 'trait', 'with', 'and',
            'or', 'not', 'in', 'is', 'raise', 'var', 'comptime', 'alias', 'assert', 'else', 'del',
            'yield', 'lambda', 'except', 'try', 'import', 'from', 'as', 'ref', 'owned', 'out',
            'mut', 'read', 'inout', 'borrowed', 'deinit', 'pass', 'break', 'continue'}


def import_closure(g: Graph, test: str, gaps: list[str] | None = None) -> list[str]:
    """The files of the import closure of the test file at `test`, the test first: each module
    an import statement of a file of it names (`Graph.imports_of`, any scope: a `from` import, an
    `import`, a `*` import), resolved as the graph resolves it (`Graph.module`; a `from`
    import's name, `Graph.from_files`: its module's file and its submodule's, `from pkg import
    extra` reaching pkg/__init__.mojo and pkg/extra.mojo), transitively,
    under every root (`LIB_ROOTS`: the pinned library's and the standard library's modules
    included), stopping only at a file of the pin list (`sweep_scope.pinned_files`: its path and
    the SHA-256 of its text both the pinned ones), which is read but whose imports are not
    followed (its launching methods are the pinned DeviceContext's, which the reader reads by
    their pinned meaning); a file of a pinned path with other bytes is followed as any other. A
    module of no file adds nothing, and, unless its path under a root is a pinned one (a pinned
    module, whose meaning the reader reads from the pinned file, `load_pinned`), is appended to
    `gaps` (when given), `<module> (imported by <file>)`: the closure is then incomplete, and
    the witness step gives a row that reads it no credit (`witness_row`). The order step reads
    it for each test file, so order.tsv records its files and probes (`# read`); the witness step
    reads its launches when a call on a chain from the test's entry is not resolved
    (`Graph.blind_calls`, `witness_row`)."""
    from sweep_scope import pinned_files  # the one pin list (sweep_scope imports this module)
    pins, out, todo = pinned_files(), [], [test]
    while todo:
        p = todo.pop()
        if p in out or (t := g.text(p)) is None:
            continue
        out.append(p)
        if p != test and pins.get(p) == hashlib.sha256(t.encode()).hexdigest():
            continue
        for _, _, imp in g.imports_of(p):
            # a `from` import's name reaches its module's file and the submodule of that name
            # when there is one (`from_files`: `from pkg import extra`, pkg/extra.mojo), but a
            # pinned module's (its path under a root a pinned one), which the reader reads by its
            # pinned meaning
            rest = imp[1].replace('.', '/')
            pinned = any(f'{r}/{rest}{e}' in pins for r in LIB_ROOTS
                         for e in ('.mojo', '/__init__.mojo'))
            q, sub = g.from_files(imp[1], imp[2], p) if imp[0] == 'from' and not pinned else \
                (g.module(imp[1], p), None)
            todo.extend(x for x in (q, sub) if x is not None and x not in out)
            if q is None and sub is None:
                if pinned:
                    continue
                if gaps is not None and f'{imp[1]} (imported by {p})' not in gaps:
                    gaps.append(f'{imp[1]} (imported by {p})')
    return out


def reached(g: Graph, test: str, fns: set[tuple[str, str]],
            lines: dict[tuple[str, str], set[int]] | None = None) -> list[str]:
    """The universe functions (`fns`: (path, name)) the test file at `test` reaches in the call
    graph `g` (`Graph.reaches`), each `name@path<wrapper` (the wrapper `-` for a launch in the
    test file's own functions), sorted, without repetition: a node is a universe function when its
    path and the last component of its name (after its last `.` or `/`) are a row of `fns`. With
    `lines` ((path, name) -> the lines of universe.tsv's definitions of it), the path is followed
    by `:<line>` when the node's definition (`Graph.node_lines`, one) is at one of those lines,
    the definition the file reaches, and by `:-` when the node's definitions are at none of them
    (another function of the name at the path, `B.run` beside the universe's `A.run`, or a
    universe.tsv of another revision: `reach_entries` reads it as `NO_DEF`, never as a reach of
    the universe's definitions); and a `?` before the `<` marks a node the file reaches only
    through a may-edge (`Graph.walk`: every chain to it through that wrapper has a call that two
    or more overloads bind, so the file may not reach it there). Each wrapper the node is reached
    through is its own entry (`path:name:line`, the wrapper's file, function and definition line,
    `Graph.wrapper`), its `?` from the chains through that wrapper only, then `>` and each other
    file than the test's and the wrapper's that holds a function on a chain through that wrapper
    to a function that launches the node (`Graph.walk`), sorted: the files, not the functions, and
    no `?` after one, since the witness step reads each of those files whole, every launch in it
    (`wrappers` keeps the file of each function it selects, and only the wrapper's own `?`
    decides whether the entry is read: `selected`)."""
    out = []
    found, _, via = g.walk(test)
    for (p, q), ws in sorted(found.items()):
        if (p, (n := re.split(r'[./]', q)[-1])) in fns:
            node = g.node_lines((p, q)) if lines else set()
            at = node & (lines or {}).get((p, n), set())
            line = f':{min(at)}' if len(at) == 1 else ':-' if node and not at else ''
            for w, must in ws.items():
                on = {g.wrapper(f).split(':', 1)[0] for f in via.get(((p, q), w), {})}
                out.append(f'{n}@{p}{line}{"" if must else "?"}<{w}' + ''.join(
                    f'>{f}' for f in sorted(on - {w.split(':', 1)[0]})))
    return sorted(set(out))


# `reach_entries`' line of an entry `:-`: the node's definition is no universe definition at its
# path
NO_DEF = 0


def own_entries(own: str) -> list[tuple[str, int | None, int | None, bool]]:
    """order.tsv's `own` cell read back (`Graph.own_launches`' entries): (name, the line of its
    definition, the code offset of its `def`, whether a chain of must-edges launches it) of each
    entry, the line and offset None for `-:-` (two or more definitions); an entry of a bare name
    (an order.tsv of an earlier step) is read as (name, None, None, False): no identity, no
    edge kind; [] for `-`."""
    out = []
    for e in (own or '-').split(','):
        if e in ('', '-'):
            continue
        n, *at = e.rstrip('?').split(':')
        line, off = (int(at[0]), int(at[1])) if len(at) == 2 and all(
            x.isdigit() for x in at) else (None, None)
        out.append((n, line, off, line is not None and not e.endswith('?')))
    return out


def own_sure(own: str, fn: str, line: str) -> int | None:
    """The code offset of the `def` of the test's own `fn` at line `line` when order.tsv's `own`
    cell (`own`, `own_entries`) has it launched through must-edges with that identity, else
    None (an entry of `fn` through a may-edge, of two or more definitions, of a bare name, or
    of another line gives no chain)."""
    return next((o for n, l, o, must in own_entries(own)
                 if n == fn and must and str(l) == str(line)), None)


def chain_files(reaches: str, own: str, test: str, fn: str, path: str, line: str) -> set[str]:
    """The files whose launch of the definition of `fn` at `path`, line `line` order.tsv puts on a
    chain of calls from the entry of the test file `test` (`Graph.entries`, `walk`): the test when
    its `reaches` cell (`reaches`, `reach_chains`) has the definition launched from the test's own
    functions through must-edges (wrapper `-`), or the definition is the test's own and its `own`
    cell (`own`) has that definition (its line) launched through must-edges (`own_sure`); each
    wrapper's file and the other files on the chains through it, of an entry at the line through
    must-edges. Empty: no chain from the entry reaches a launch of it, and no launch read is its
    witness."""
    out = {test} if path == test and own_sure(own, fn, line) is not None else set()
    for n, p, at, must, w, on in reach_chains(reaches):
        if n == fn and p == path and str(at) == str(line) and must:
            out |= {test} if w == '-' else {w.split(':', 1)[0], *(f.split(':', 1)[0] for f in on)}
    return out


def may_only(reaches: str, own: str, test: str, fn: str, path: str, line: str) -> bool:
    """Whether order.tsv's `reaches` and `own` cells of the test file `test` put a launch of the
    definition of `fn` at `path`, line `line` on chains from the test's entry only through a
    may-edge: no chain of must-edges (`chain_files` empty) and an entry of it with `?` (a `reaches`
    entry of the name, path and line, or an `own` entry of the name and line when the definition
    is the test's): a `source candidate` (`witness_row`)."""
    if chain_files(reaches, own, test, fn, path, line):
        return False
    return (path == test and any(n == fn and not must and str(at) == str(line)
                                 for n, at, _, must in own_entries(own))) or \
        any(n == fn and p == path and str(at) == str(line) and not must
            for n, p, at, must, _, _ in reach_chains(reaches))


def reach_chains(col: str) -> list[tuple[str, str, int | None, bool, str, list[str]]]:
    """order.tsv's `reaches` cell read back (`reached`'s entries, each chain written in full:
    `reach_cells` gives the cells so): (name, path, the line of the definition reached, `NO_DEF`
    for an entry `:-` (a definition that is no universe definition) or None for an entry with no
    line, whether the file reaches it through must-edges only (no `?`), wrapper, and the other
    files than the test's and the wrapper's holding a function on the chains through the wrapper
    to a launch of it) of each entry; [] for `-` or a missing column (an order.tsv written before
    the call graph; `format_refused` refuses an order.tsv of an earlier format)."""
    out = []
    for e in (col or '-').split(','):
        if e == '-' or '@' not in e or '<' not in e:
            continue
        n, rest = e.split('@', 1)
        p, w = rest.split('<', 1)
        w, *on = w.split('>')
        must = not p.endswith('?')
        p, _, line = p.rstrip('?').partition(':')
        at = int(line) if line.isdigit() else NO_DEF if line == '-' else None
        out.append((n, p, at, must, w, on))
    return out


def reach_entries(col: str) -> list[tuple[str, str, int | None, bool, str]]:
    """`reach_chains` of order.tsv's `reaches` column without each entry's other files on its
    chains: (name, path, line, must, wrapper) of each entry (a chain's reference `>#<k>` is read
    as no file: the heads only)."""
    return [e[:5] for e in reach_chains(col)]


# order.tsv's format line (its third line): the format its `reaches` and `own` columns are written
# in, the commit of the universe.tsv the `order` step read and the revision of the code that wrote
# its graph and cells (`producer`); `FORMAT_LINE` reads the format of any format's line
ORDER_FORMAT = 6
FORMAT_LINE = re.compile(r'# format ([0-9]+): ')
ORDER_LINE = re.compile(
    r'# format ([0-9]+): .*; universe\.tsv at modular/modular@([0-9a-f]{40}); the order step\'s '
    r'code at ([0-9a-f]{16})\.$')
# an order.tsv line naming one file `order` read: `# read<TAB>path<TAB>digest<TAB>file`
READ_LINE = '# read\t'
# an order.tsv line giving one chain's files (`order_cells`): `# chain<TAB>k<TAB>file>file...`;
# an entry of the `reaches` column ending `>#k` names it (`CHAIN_REF`)
CHAIN_LINE = '# chain\t'
CHAIN_REF = re.compile(r'>#([0-9]+)(?=[,\t\n]|$)')
# what a refusal of an order.tsv says to run
RUN_ORDER = ('run order again at this tree (`python3 scripts/safe_sweep.py order <src-root> '
             '<state> [--lib <tree>]`, the state\'s own source and library)')
# a Python module's imports of modules (`import m`, `from m import`, at a line's start): the
# traversal of the producer's files (`producer_files`) and of the witness reader's manifest
# (`sweep_proofs.manifest`)
PY_IMPORT = re.compile(r'^[ \t]*(?:from|import)[ \t]+(\w+)', re.M)
# the repository this module runs from (a snapshot's root when the witness step runs from one),
# and the modules the producer's traversal starts from: the order step's decisions (sweep_order.py:
# the test files listed, `DIRS`, and the rows, cells and files read, `order_table`), this module
# (the graph, `reached`, `order`, `order_cells`, `order_line`) and the reading of universe.tsv the
# graph's nodes and definition lines are taken from (sweep_credit.py: `universe_rows`,
# `universe_keys`, `def_lines`), and each row's compile target, its `arch` column (sweep_proc.py:
# `ARCH_RULES`, `arch_of`); the witness step's snapshot holds them (`sweep_proofs.manifest`)
CODE = pathlib.Path(__file__).resolve().parent.parent
PRODUCER = ('scripts/sweep_order.py', 'scripts/sweep_graph.py', 'scripts/sweep_credit.py',
            'scripts/sweep_proc.py')


def producer_files(root: pathlib.Path = CODE) -> dict[str, bytes]:
    """The files of the code that decides order.tsv's rows under `root`, path -> bytes:
    `PRODUCER` (sweep_order.py, sweep_graph.py, sweep_credit.py and sweep_proc.py) and the
    repository Python modules they import, transitively (`PY_IMPORT`: `import m`, `from m
    import`, the file `scripts/m.py` when it is there: kernel_universe.py, the launch scanner,
    and cited.py, which it imports), each file's bytes read once and its imports read from those
    bytes (`sweep_proofs.manifest`'s traversal, from these four modules)."""
    todo, seen = list(PRODUCER), {}
    while todo:
        f = todo.pop()
        if f in seen or not (root / f).is_file():
            continue
        seen[f] = b = (root / f).read_bytes()
        todo += [f'scripts/{m}.py' for m in PY_IMPORT.findall(b.decode(errors='replace'))]
    return seen


def producer(root: pathlib.Path = CODE) -> str:
    """The order step's code revision, which order.tsv's format line records (16 hex digits): the
    SHA-256 of the lines `path<TAB>sha256(bytes)<LF>` of `producer_files(root)` (sweep_order.py,
    sweep_graph.py, sweep_credit.py, sweep_proc.py and every module of scripts/ they import,
    transitively, read
    from `root`'s bytes: of the snapshot when the witness step runs from one), sorted by path, its
    first 16 hex digits: the reader revision's construction (`sweep_proofs.reader`,
    `sweep_closure.digest_files`) over these files, without the pins (lean-toolchain and
    lake-manifest.json: the graph reads no Lean file). safe_sweep.py's `cmd_order`, which is not
    among them, decides nothing of a row: it passes `order_table` its arguments (the trees,
    universe.tsv's path and the compile target's function, sweep_proc.py's `arch_of`, among them,
    whose rules write the `arch` column), writes the lines it returns and prints their counts."""
    return hashlib.sha256(''.join(f'{f}\t{hashlib.sha256(b).hexdigest()}\n'
                                  for f, b in sorted(producer_files(root).items()))
                          .encode()).hexdigest()[:16]


def order_line(commit: str, rev: str | None = None) -> str:
    """order.tsv's format line for a universe.tsv at `commit` and a graph the order step's code at
    `rev` wrote (`producer()` by default: the running code's; `ORDER_LINE` reads it back)."""
    return (f'# format {ORDER_FORMAT}: `reaches` lists each wrapper a node is reached through as '
            'its own entry (the wrapper\'s file, function and definition line), then after `>` '
            'each other file than the test\'s and the wrapper\'s holding a function on the chains '
            'through it to a launch of the node, each distinct chain once, an entry\'s `>#k` the '
            'files of its `# chain` line k, marks one reached '
            'through that wrapper only through a may-edge `?` and a definition that is no universe '
            'definition at its path `:-`, `own` names the '
            'universe names the file launches a function of its own of, and each `# read` line '
            'names a file order read (path, the SHA-256 of its bytes or - for no file, the file); '
            f'{ROOTS_WORDS}; universe.tsv at modular/modular@{commit}; the order step\'s code at '
            f'{rev or producer()}.')


def order_cells(reach: dict[str, list[str]]) -> tuple[dict[str, list[str]], list[str]]:
    """`reached`'s entries of each file (`reach`: path -> entries) as order.tsv writes them, each
    chain once: an entry's `>` and the files after it (its chain) written `>#k`, the `k`-th (from
    0) of the distinct chains of every file's entries in their text's order, and the chain `k`
    written once, in the line `# chain<TAB>k<TAB>file>file...` (`CHAIN_LINE`), the lines in `k`'s
    order; an entry with no `>` written as it is. Returns the cells and the chain lines;
    `reach_cells` reads them back."""
    tails = sorted({e[e.index('>'):] for es in reach.values() for e in es if '>' in e})
    at = {t: k for k, t in enumerate(tails)}
    cells = {p: [f'{e[:e.index(">")]}>#{at[e[e.index(">"):]]}' if '>' in e else e for e in es]
             for p, es in reach.items()}
    return cells, [f'{CHAIN_LINE}{k}\t{t[1:]}' for k, t in enumerate(tails)]


def chain_lines(text: str) -> dict[str, str]:
    """order.tsv's `# chain` lines (`CHAIN_LINE`) read back: k -> the chain's files, `>`
    between them."""
    return dict(l[len(CHAIN_LINE):].split('\t', 1) for l in text.split('\n')
                if l.startswith(CHAIN_LINE) and l.count('\t') == 2)


def own_cells(text: str) -> dict[str, str]:
    """order.tsv's `own` cells (its text) by the row's path (`-` for a row with none): the test
    file's own functions a chain from its entry launches, each with its definition's line and
    offset and its edge kind (`Graph.own_launches`; `own_entries` reads a cell back)."""
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    head = ls[0].split('\t') if ls else []
    return {(r := dict(zip(head, l.split('\t')))).get('path', '-'): r.get('own', '-')
            for l in ls[1:]}


def reach_cells(text: str) -> dict[str, str]:
    """order.tsv's `reaches` cells (its text) by the row's path, each chain written in full: an
    entry's `>#k` read as `>` and the files of the `# chain` line `k` (`order_cells`,
    `chain_lines`), what `reach_chains` and the witness step's `selected` read; `-` for a row
    with no `reaches` column. A reference no chain line gives is left as it is (`format_refused`
    refuses such an order.tsv before any step reads its cells)."""
    chains, out = chain_lines(text), {}
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    head = ls[0].split('\t') if ls else []
    for l in ls[1:]:
        r = dict(zip(head, l.split('\t')))
        out[r.get('path', '-')] = CHAIN_REF.sub(
            lambda m: '>' + chains.get(m.group(1), '#' + m.group(1)), r.get('reaches', '-'))
    return out


def file_digest(f: pathlib.Path) -> str:
    """The SHA-256 (hex) of the bytes of the file `f`, `-` when there is no file there."""
    return hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else '-'


def read_source(f: pathlib.Path) -> tuple[str | None, str]:
    """The text of the file `f` (UTF-8, undecodable bytes replaced, universal newlines: as
    `read_text(errors='replace')` reads it at a UTF-8 locale) and the SHA-256 (hex) of the bytes
    it was decoded from, one read; (None, `-`) when there is no file there."""
    if not f.is_file():
        return None, '-'
    data = f.read_bytes()
    return (io.TextIOWrapper(io.BytesIO(data), encoding='utf-8', errors='replace').read(),
            hashlib.sha256(data).hexdigest())


def read_entries(text: str) -> list[tuple[str, str, str]]:
    """order.tsv's `# read` lines (`READ_LINE`) read back: (path, digest, file) of each, in the
    file's order."""
    return [tuple(l[len(READ_LINE):].split('\t', 2)) for l in text.split('\n')
            if l.startswith(READ_LINE) and l.count('\t') == 3]


def sources_changed(text: str, where) -> str | None:
    """Why the step reading an order.tsv (its text) does not read it: a file of its `# read`
    lines (`read_entries`) whose bytes where the step reads them (`where(path, file)`, the file
    order read; None: the step does not read that path) are not at the recorded digest (`-`, no
    file: so a file the call graph found absent and now there is one too), the first such named
    with its digest now and the count of the others; None when there is none. Says `run order
    again`."""
    bad = [(p, at, now, d) for p, d, f in read_entries(text)
           if (at := where(p, pathlib.Path(f))) is not None and (now := file_digest(at)) != d]
    if not bad:
        return None
    p, at, now, d = bad[0]
    more = f' (and {len(bad) - 1} more files)' if len(bad) > 1 else ''
    return (f'{p}: its bytes at {at} are at digest {now}, order.tsv records {d}{more}: run order '
            'again')


def format_refused(text: str) -> str | None:
    """Why no step reads an order.tsv (its text) as the graph the running code writes, or None
    (`keep`, `table` through `order_refused`, and the witness step): no format line among its first
    three lines (`FORMAT_LINE`); a format other than `ORDER_FORMAT` (by design: no earlier format
    records the code that wrote its graph, so an order.tsv of an older resolver, one that missed a
    wrapper whose launch the reader then never reads, cannot be told from a current one, and every
    state of an earlier format is ordered again); a format line `ORDER_LINE` does not read; one
    that records other library roots than `LIB_ROOTS` (`ROOTS_WORDS`); a
    producer revision other than the running code's (`producer`: a graph another resolver wrote);
    or an entry's chain `>#k` that no `# chain` line gives (a file cut short). Each says what to
    run (`RUN_ORDER`)."""
    lines = text.split('\n')[:3]
    m = next((m for l in lines if (m := FORMAT_LINE.match(l))), None)
    if m is None:
        return f'order.tsv has no format line: {RUN_ORDER}'
    if int(m.group(1)) != ORDER_FORMAT:
        return (f'order.tsv is of format {m.group(1)}, not {ORDER_FORMAT} (format '
                f'{ORDER_FORMAT} records the revision of the code that wrote its graph, no earlier '
                f'one does): {RUN_ORDER}')
    m = next((m for l in lines if (m := ORDER_LINE.match(l))), None)
    if m is None:
        return f'order.tsv\'s format line is not format {ORDER_FORMAT}\'s: {RUN_ORDER}'
    if f'; {ROOTS_WORDS}; ' not in m.group(0):
        return (f'order.tsv\'s format line records library roots other than the running code\'s '
                f'({", ".join(LIB_ROOTS)}): {RUN_ORDER}')
    if m.group(3) != (now := producer()):
        return (f'order.tsv\'s graph was written by the order step\'s code at {m.group(3)}, the '
                f'running code is at {now}: {RUN_ORDER}')
    chains = chain_lines(text)
    if (lost := next((k for k in CHAIN_REF.findall(text) if k not in chains), None)) is not None:
        return f'order.tsv names the chain #{lost}, which no `# chain` line gives: {RUN_ORDER}'
    return None


def order_refused(text: str | None, commit: str | None) -> str | None:
    """Why an order.tsv (its text, None for no file) is not read by `keep` or `table` with the
    universe.tsv at `commit` (`universe_commit`), or None: no file; `format_refused`'s refusals
    (no format line, another format, another producer revision, a chain no line gives); or the
    format line's universe commit is not `commit` (its `:<line>` entries are lines of another
    revision's definitions). Each says what to run (`RUN_ORDER`)."""
    if text is None:
        return f'there is no order.tsv: {RUN_ORDER}'
    if (why := format_refused(text)):
        return why
    m = next(m for l in text.split('\n')[:3] if (m := ORDER_LINE.match(l)))
    if m.group(2) != commit:
        return (f'order.tsv read the universe.tsv at modular/modular@{m.group(2)}, universe.tsv '
                f'is at {commit}: {RUN_ORDER}')
    return None


def parse_reached(col: str) -> list[tuple[str, str, str]]:
    """order.tsv's `reaches` column read back: (name, path, wrapper) of each entry (`reach_entries`,
    its line and its `?` dropped); [] for `-` or a missing column (an order.tsv written before the
    call graph)."""
    return [(n, p, w) for n, p, _, _, w in reach_entries(col)]


def own_launch(target: str, own: set[str], types: set[str]) -> bool:
    """Whether a launch's `target` (`launch_target`'s name, dotted) names a function the file
    defines itself, for `order`: its last component is one of `own` (`local_defs`) and it is
    unqualified, or its qualifier's first component is `Self` or one of `types` (the file's own
    `struct`s and `trait`s, `file_types`); a qualifier that is a module or an imported type
    (`lib.f`, `lib.S.run`) names another file's function."""
    *qual, base = target.split('.')
    return base in own and (not qual or qual[0] == 'Self' or qual[0] in types)


def order(files: dict[str, str], names: list[str],
          reach: dict[str, list[str]] | None = None) -> list[tuple[str, int, list[str], list[str]]]:
    """The compile order of `files` (path -> text): (path, bytes, the universe functions it
    launches by name, the universe functions it reaches in the call graph, `reach[path]`), the
    files that launch or reach one first, the smaller files first within each group, then by
    path. A file launches by name the last component of each name its launches launch, read as
    the call graph reads them (`file_launches`, `launch_target`), that is a name of `names`,
    sorted, without repetition, but a launch of a function the file defines itself
    (`own_launch`: a test's own `kernel`, launched unqualified or as a member of `Self` or of a
    type the file defines); a qualified launch of another module's function of the name
    (`lib.f` beside the test's own `f`) is kept."""
    rows = []
    for p, text in files.items():
        code = kernel_universe.mojo_code(text).split('\n')
        own, types = local_defs(text), {t[0] for t in file_types(code, line_indents(text))}
        hits = {t.split('.')[-1] for _, _, t in file_launches(text)
                if t is not None and not own_launch(t, own, types)}
        rows.append((p, len(text.encode()), sorted(hits & set(names)), (reach or {}).get(p, [])))
    return sorted(rows, key=lambda r: (not (r[2] or r[3]), r[1], r[0]))
