"""The sweep's witness step (`scripts/safe_sweep.py witness`): for each attempted kept row whose
spec-free mode applies (SafeSweep.lean's step 4, reason `the mode applies`), the enqueue call its
test reaches, read from the Mojo source, then the theorem of the launch that call makes when it
returns normally, checked by Lean.

**Where the witness is read: a new step, after the attempt.** The witness is the launch of the
`enqueue_function` call whose kernel is the row's function (`enqueue_function[f]`, or a
`comptime`/`alias` name bound to `f` or to `f[...]`) on a receiver of the pinned library's
`DeviceContext` (`Src.type_of`, `PINNED`: a name the import that binds it where it is written,
by the scope rule, imports by that name from the pinned module, with no other binding of it that
may compete, `Src.pins`; a launch on another receiver is unresolved). `PINNED`, the
conventions of the pinned methods the step reads, is derived at each run from the pinned library's
own definitions (`pinned_table`: device_context.mojo's `struct DeviceContext` and
device_buffer.mojo's `struct DeviceBuffer` under `--lib`, each file's SHA-256 pinned in
`PINNED_SRC`), and the two modules a file imports them from (`PINNED_FROM`, each pinned by its
SHA-256, each re-exporting both types from those files: `reexports`); a file missing, of another
digest, or with a definition of one of those methods the step does not read whole, or a module not
re-exporting them so, refuses the step, nothing written. The files read are the
row's test file (kept.tsv's `source`), the files of the wrappers order.tsv's `reaches` names for the
row's function at its path (`wrappers`: each first function of another file on a chain of calls
from the test, and every function of another file on its chains to a launch of the function, a
nested launcher among them, each such file named: order.tsv's format 6, `format_refused` refusing
another format or a graph another revision of the order step's code wrote) and the file of
the function's definition (kept.tsv's `path`, read from `lib`
for a library path); the launch in each of them is read with the others as the files a call of its
launching function is read from, and the row has a witness only when every file that launches the
function gives the same one (`witness_row`): its `grid_dim` and `block_dim` (an expression, a
tuple of up to three, or `Dim(...)` only where the import that binds `Dim` at the use is the
pinned max.gpu.host's, `dims3`, `dim_pinned`) and its positional arguments (any other keyword, as `shared_mem_bytes` or `attributes`, unresolved before any argument
is read: the theorem's launch has no other option), evaluated at the values that reach the launch
(`value`). The source is read as code (`code`: comments and the contents of string literals blanked,
so a launch in a docstring is none). A name is the one binding that reaches its use (`Src.reaches`,
`one`): a `comptime`, `alias`, `var` or `let` of the module, or of a block whose indentation
encloses the use and that comes before it; an assignment in the enclosing function; a parameter of
an enclosing function, which is the argument of the call that reaches the launch (each call of that
function in its file, in the test file and in the wrappers' files, each use of its name resolved
where it is written, `Src.sites`, up to `DEPTH` calls deep and `PATHS` call paths, a call in
another file unseen; the default when a call leaves it out); none, or two or more, or a name
only assigned, or one of a tuple declaration's names, is unresolved, and two call paths that give
different launches are unresolved (`N different launches`). Every other write to the name that
reaches the use is unresolved, the
write's line in the reason (`Src.written`): an augmented assignment (`<<=`, `+=`, ...), a write to
its field or element, a `for` or `as` target, a transfer `name^`, any assignment whose targets the
step does not parse whole (a tuple target `n, m = m, n`, a chained assignment, a target of nested
brackets, an assignment after a compound statement's colon: each name of its targets), a method call
on a `var` or a mutable parameter (but on a name of a pinned type whose method's pinned definition
takes `self` by read, `pinned_param`), the name passed to a call of a bare name whose resolved
definition does not take it by read (`Src.callee_defs`: each definition the call resolves to by
the scope rule, read from its own file, never another file's of that name; its parameter at that
position or keyword of a convention other than `read`, `borrowed` or none, `READ_ONLY`), or a
mutable name passed to a method `r.m` (but where `r` is of a pinned type and each overload of the
pinned `m` takes that argument, by position or keyword, by read) or to a call that resolves to no
definition the files read, but where the pinned library's takes it by read (`unread_call`:
`READ_CALLS`, `range`, `ceildiv`, `print` and the casts each only where the binding at the call
leads to the pinned standard library's, `std_name`; a DeviceBuffer passed first to the pinned
TileTensor, `TENSOR_READ`); so is an incomplete call path (`Src.sites`:
each use of the function's name resolved where it is written by the scope rule, one that denotes
another definition skipped): a use the step binds to no one definition, a function used as a value,
a qualified call `x.f(...)` of it (but one on a receiver of a struct the step resolves whose method
of that name is another definition, `receiver_struct`, skipped: the step resolves no other `x` to a
definition), an import of it under another name, a call whose brackets do not close; a function's
calls of itself are no path (their launches read each parameter they pass on by its own name at
the outer call's value and leave any other unresolved where it is read, `by_name`). The
values are
integer literals, `ceildiv`, `//`, `*`, `+`, `-` and the integer casts `Int`, `UInt`, `Int8` to
`Int64` and `UInt8` to `UInt64`, each value carrying its type (`RANGE`, a declared type a cast),
`ceildiv` and each cast read only where the binding at its use leads to the pinned standard
library's definition (`std_name`: the prelude's for a cast, std.math's import for `ceildiv`; a
parameter's declared type at its declaration, the cast its call's argument is read as, `CAST`, not
at the call): a cast or an operation of a fixed width whose value is outside the type's range is
unresolved (the step does not wrap it), and so is an operation of two types. An argument is an
integer, or a buffer:
a name bound to `ctx.enqueue_create_buffer[dtype](count)` (`ctx` of the pinned `DeviceContext`;
another receiver's method of that name is unresolved) or to a tensor or pointer of such a name
(`TileTensor(b, layout)`, `LayoutTensor[...](b)`, `b.unsafe_ptr()`, a view `p.as_imm()` or
`p.as_unsafe_any_origin()` of a pointer or tensor the same memory (only the views the pinned library
defines for that kind, `VIEW_OF`: a buffer defines neither), `_raw(t)` the tensor's pointer only
where `_raw` is the pinned library's definition (`HELPERS`: its file and the digest of its
definition's code, and no other binding, import or nested definition of the name reaching the
use), with no runtime dimension), followed across the call's arguments, which gives
its element width (`BUILTIN`, by the dtype: `DType.x` or `.x` of the prelude's DType, or a name
followed to its one binding in scope, `width_of`) and count, and, for a tensor whose layout
is `row_major(n)` or `Layout.row_major(n)` (a runtime dimension), the dimension `n` (none for
`row_major[...]()`; a layout of another form unresolved); a TileTensor's reshape
`t.reshape(row_major(...))` is `t`'s memory with that layout's runtime dimensions
(`reshape_of`, `layout_dims`: the pinned definition's same storage under the layout given), its
shape, then its strides but the last; a layout of dimensions known at compile time and at run time
is unresolved. Each buffer argument keeps its allocation and its offset in it, in bytes
(`b.create_sub_buffer[dtype](off, count)`, `off` and `count` elements of the view's own dtype, the
view within the parent's bytes; `b.unsafe_ptr() + k`): the witness's memory gives each argument a
block of its own at offset 0, so two arguments of one allocation, or a view at an offset other than
0, are unresolved (`arguments i and j alias one allocation`), not read as separate blocks. Each file
read is checked first against the digest order.tsv's `# read` lines record for it (`source`): a
file with no recorded digest, or whose bytes moved since the order step, is unresolved (`order
again`). A value the step cannot evaluate so is **unresolved** (`Unresolved`): the reason names the
expression and why (a name bound more than once, or nowhere in the scopes that reach it; a parameter
no call binds; another call; another operator; a value out of its type's range), and nothing is
guessed. It is a step of its own and not a column of `keep`: keep reads no launch's arguments, and
a witness is needed only for the rows whose mode applies, which only the attempt knows.

The witness is written to `<state>/witness.tsv` (`file, sha256, kernel, witness`), its text `grid X
Y Z; block X Y Z; buf W N [D]; int V; ...` or `unresolved: <reason>`; the `path=sha256` of each
source file it was read from goes to proofs.tsv's `reads`, sorted. After each row with a witness, a `#
condition` line (`# condition, sha256, kernel, text`, a line every reader of the table skips)
gives the row's condition (sweep_complete.py's `condition`: the pinned calls on the chain to the
enqueue call, which must return normally for the test to reach that call with its arguments, or
the empty condition said so), and a `# launch` line (`# launch, sha256, kernel, text`,
`launch_text`) names the enqueue call (callee, file:line) and the line of the overload it resolves
to that declares it raises (`OVERLOAD`: the compilation or the launch may fail), with the claim
that the test makes the enqueue request at the witness's grid and block, the kernel's submission
and completion not observed (the call can raise after submitting it);
the reason in proofs.tsv of a row proved ends with both. `lake env lean --run
scripts/SafeSweep.lean --theorems <state> <files>` then builds each row's arguments from the IR's
parameter types and writes its theorem (`<state>/theorems/`, by digest; `SafeSweep.lean`'s
docstring), the file ending in a completion record: an `#eval` that prints `witness check complete:
<name> <digest>` (the digest of the file's bytes before the record) only if `<name>.safe_at` is in
the environment and depends on no axiom beyond `propext`, `Classical.choice` and `Quot.sound`. First
the step asks `deps(state, src, order text)` (safe_sweep.py passes `sweep_deps.deps_changed`, as
keep and the table do) whether the state's compile evidence stands: if not, or with no order.tsv,
nothing is checked or written. It checks each theorem file against a read-only snapshot of what the
check reads (sweep_closure.py's `snapshot_check`): every module its check loads (the repository's,
the packages' under .lake/packages and the toolchain's), the compiled closure read with Lean from
each module's .olean (`built`, SweepImports.lean's `readModuleData`), each with the files Lean's
loader may read for it (`LOADER_FILES`: `.olean`, `.olean.server`, `.olean.private`, `.ir.sig`,
`.ir`), copied by reflink into a new directory under the state, made read-only and hashed there; the
check is the toolchain's `lean` run directly with `LEAN_PATH` set to the snapshot (`check`, through
the `--wrap` command: on the box, tools/mbuild.sh, its log named by the theorem's digest and a fresh
nonce, refused if that path exists, so no log of an earlier check is read), at most `--limit`
seconds a file, and the snapshot is removed after it; a row whose launch has more threads than
`--max-threads` is not checked (`not checked`, with the count). A module whose .olean is missing, or
modules the theorem imports that are not the build of their sources now (`unbuilt`: `lake build
--no-build`, which exits nonzero when a module would be rebuilt), refuse the row unchecked; an
import closure or a loader file of the tree that differs after the check from the snapshot's
(changed, appeared or gone: each hashed from its bytes, no digest reused while its stat stays,
`file_sha`) is not credited. A run whose witness reader changed while it ran is refused
(`same_reader`) and writes no proofs.tsv, and so is one whose process holds a module of the reader
loaded from elsewhere than the snapshot (`foreign`). It writes `<state>/proofs.tsv` (`PROOF_COLS`:
`file, sha256, kernel, revision, reader, kept, reads, via, selected, witness, closure, olean,
outcome, reason, theorem, seconds, rss_kb, peak_kb, checker`; `reader` the witness reader's
revision (`reader`), `kept` the kept row's source, function, path and definition line, `via` the
wrappers order.tsv's `reaches` cell selected (`via_of`), `selected` the files on the row's chains
that cell selects, each with its digest (`selected_cell`), `witness` the digest of the witness's
text, `closure` the digest of the repository modules the theorem imports and the pins, `olean` the
digest of the loader's files of every module its check loads (`oleans`), `peak_kb` the check's
memory scope's `memory.peak`, `checker` the digest of the `lean` binary that ran the check and the
libraries it loads, each with its digest, hashed before the check and again after it (`lean_bins`,
`tools_digest`; a replay compares it with the checker now, `moved`)): `proved` only when the
wrapper exits 0, the check exits 0 with no error line and its output holds the completion record
of that theorem's digest (the generated file also pins `#print axioms` by `#guard_msgs`, so an
error, another axiom or `sorry` fails it); else `automation failure` with the reason
(`outcome`): the witness unresolved (its reason whole, as witness.tsv holds it: `reason_of`), the
admission false at the witness with `Kernel.firstFail`'s obligation (the
`mojo_safe` error's text), the check over the time limit or ended by a signal with no error (the
memory cap's out-of-memory kill or a stop; each with the launch's sizes and the seconds), the
wrapper's failure, no completion record, or another error of the check. `table` reads proofs.tsv
(`proofs`): a row is `proved` only at its revision and only while the witness reader is the one that
read it, kept.tsv's row of its digest and kernel names the source, function, path and line read (the
source and the definition's file among the files read), order.tsv's `reaches` cell of the source
selects the wrappers read (each among the files read), its theorem file's bytes hash to the recorded
digest, each source file it was read from still has the digest order.tsv records (and each it read
as no file, a module candidate, is still no file where it would be, `located`), witness.tsv still
holds the witness checked, and the theorem's import closure and its loader files are unchanged and
there (`moved`: else `check again`, with what moved); a row of the earlier columns is not read.
proofs.tsv's side of the step (the wrappers a row is read through, the check's outcome, the reader's
files and revision, the replay of a cached row) is sweep_proofs.py, whose names this module imports;
the reading of a source file, its bindings by the scope rule, the call search's launches and the
pinned library's tables (`Src`, `Env`, `one`, `denotes`, `kernel_at`, `launches`, `shadowed`,
`std_name`, `pinned_table`) are sweep_scope.py, whose names it imports too.
"""

import hashlib
import math
import pathlib
import re
import secrets
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
# order.tsv's `reaches` column read back
from sweep_graph import (  # noqa: E402,F401
    COMPOUND, HEADER, LIB, MAX_ROOT, NO_DEF, ORDER_FORMAT, ORDER_LINE, Graph, chain_files,
    format_refused, import_closure, may_only, own_cells, own_entries, own_sure, tree_of, producer,
    reach_cells, reach_chains, reach_entries, read_entries, statement_view)
# the row's condition: the pinned calls the chain to its enqueue call passes, and the claim of
# that call (sweep_complete.py)
from sweep_complete import (  # noqa: E402,F401
    COND, EARLIER, EMPTY, LAUNCHED, condition, condition_text, launch_calls, launch_text)
# the check and what it reads: the closures, the loader's files, the snapshot
from sweep_closure import (  # noqa: E402,F401
    LOADER_FILES, OLEAN, PACKAGES, PEAK, PINS, Unbuilt, built, check, checker, closure,
    digest_files,
    file_sha, header, imports, lean_dirs, oleans, peak_of, place, rss_time, snapshot_check,
    tools_digest, unbuilt)
# proofs.tsv and the reader's revision: the wrappers a row is read through, the check's outcome,
# the manifest, the replay of a cached row and the rows written (sweep_proofs.py)
from sweep_proofs import (  # noqa: E402,F401
    applied, CHECK_OK, kept_key, located, manifest, MODE, moved, NO_LAUNCH,
    order_reads,
    outcome, PROOF_COLS, proofs, PY_IMPORT, READ_AT, reader, READER_FILES, READER_LEAN, reason_of,
    RECORD, record, RECORD_AT, rows_of, same_reader, selected, selected_cell, sha, threads,
    via_of, wrappers,
    foreign)
# a source file read as code, its statements, declarations and bindings, the scope rule's
# binding lookup, the launches of a kernel and the pinned library's tables (sweep_scope.py)
from sweep_scope import (  # noqa: E402,F401
    BUILTIN, CREATES, DEPTH, Env, INT_METHODS, INT_REFLECTED, INT_SELF, NeedCall, PATHS, PINNED,
    PINNED_DIM, PINNED_DTYPE, PINNED_FROM, CAST, PINNED_INT, PINNED_METHODS, PINNED_NAMES,
    PINNED_SRC, PINNED_STD, RANGE,
    STD_PRELUDE, STD_READ, Src, UNRESOLVED, Unpinned, Unresolved, WIDTH, balanced, bind, bound,
    builtin_widths, by_name, code, dim_pinned, graph_of, imports_name, int_table, launches,
    load_pinned, module_of, nearest_binding, one, overloads, pinned_table, pinned_why, shadowed,
    split_top, star_or_alias, std_name, std_names, use_pinned, visible)


TOKEN = re.compile(r'\s*(?:(\d[\d_]*)|(' + re.escape(CAST) + r'?[A-Za-z_][\w.]*)|(//|[-+*(),]))')


def evaluate(expr: str, env: Env, seen: tuple = ()) -> int:
    """The integer value of `expr` at `env` (the module docstring's operations), else
    `Unresolved` naming the expression."""
    return value(expr, env, seen)[0]


def value(expr: str, env: Env, seen: tuple = ()) -> tuple[int, str | None]:
    """`evaluate`'s value with its integer type (`RANGE`; None for a literal's, which takes the
    other operand's): each cast, declared type and operation of a fixed-width type gives a value
    in its type's range or is unresolved (never wrapped); an operation of two types is
    unresolved. A cast whose name `bind` marks (`CAST`: a parameter's declared type at its call,
    whose binding at the declaration `one` has read as the pinned one) is the pinned cast, its
    name looked up at no other place; the messages name `expr` without the mark."""
    toks, i = [], 0
    expr = expr.strip()
    while i < len(expr):
        m = TOKEN.match(expr, i)
        if not m or m.end() == i:
            raise Unresolved(f'`{expr}` (an operation the step does not evaluate)')
        toks.append(m.group(1) or m.group(2) or m.group(3))
        i = m.end()
    expr, pos = expr.replace(CAST, ''), [0]

    def peek():
        return toks[pos[0]] if pos[0] < len(toks) else None

    def take(t=None):
        x = peek()
        if x is None or (t is not None and x != t):
            raise Unresolved(f'`{expr}` (an expression the step does not evaluate)')
        pos[0] += 1
        return x

    def fit(v: int, ty: str | None) -> tuple[int, str | None]:
        if ty is not None and not RANGE[ty][0] <= v <= RANGE[ty][1]:
            raise Unresolved(f'`{expr}` ({v} is outside the range of {ty}, {RANGE[ty][0]} to '
                             f'{RANGE[ty][1]}: the step does not wrap it)')
        return v, ty

    def both(a, b) -> str | None:
        if a[1] is not None and b[1] is not None and a[1] != b[1]:
            raise Unresolved(f'`{expr}` (an operation of {a[1]} and {b[1]})')
        return a[1] if a[1] is not None else b[1]

    def atom() -> tuple[int, str | None]:
        x = take()
        if x == '(':
            v = add()
            take(')')
            return v
        if x == '-':
            v = atom()
            return fit(-v[0], v[1])
        if x[0].isdigit():
            return int(x.replace('_', '')), None
        decl = x.startswith(CAST) and peek() == '('
        x = x.removeprefix(CAST)
        if not re.match(r'[A-Za-z_]', x):
            raise Unresolved(f'`{expr}` (an expression the step does not evaluate)')
        if peek() == '(':
            take('(')
            args = [] if peek() == ')' else [add()]
            while args and peek() == ',':
                take(',')
                args.append(add())
            take(')')
            if (x == 'ceildiv' and len(args) == 2 and args[1][0] > 0) or \
                    (x in RANGE and len(args) == 1):
                if not (decl and x in RANGE) and (why := std_name(env, x)):
                    raise Unresolved(f'`{expr}` (a call of {x}, not the pinned standard '
                                     f'library\'s there: {why})')
                if x == 'ceildiv':
                    return fit(-(-args[0][0] // args[1][0]), both(*args))
                return fit(args[0][0], x)
            raise Unresolved(f'`{expr}` (a call of {x}, which the step does not evaluate)')
        e, at = one(env, x)
        key = (at.src.where, at.at, x)
        if key in seen:
            raise Unresolved(f'{x} (bound in a cycle in {at.src.where})')
        return value(e, at, seen + (key,))

    def mul() -> tuple[int, str | None]:
        v = atom()
        while peek() in ('*', '//'):
            op = take()
            w = atom()
            if op == '//' and w[0] == 0:
                raise Unresolved(f'`{expr}` (a division by 0)')
            v = fit(v[0] * w[0] if op == '*' else v[0] // w[0], both(v, w))
        return v

    def add() -> tuple[int, str | None]:
        v = mul()
        while peek() in ('+', '-'):
            op = take()
            w = mul()
            v = fit(v[0] + w[0] if op == '+' else v[0] - w[0], both(v, w))
        return v

    v = add()
    if peek() is not None:
        raise Unresolved(f'`{expr}` (an expression the step does not evaluate)')
    return v


def dims3(expr: str, env: Env) -> list[int]:
    """A `grid_dim` or `block_dim`: one expression, a tuple of up to three, or `Dim(...)` of one to
    three, only where `Dim` is the pinned library's there (`dim_pinned`, `PINNED_DIM`: its
    constructors set each dimension left out to 1), else unresolved, naming `Dim`."""
    e = expr.strip()
    m = re.match(r'^(Dim)?\((.*)\)$', e, re.S)
    whole = m and balanced(e, e.index('('), '(', ')') == len(e)
    if whole and m.group(1) and (why := dim_pinned(env)):
        raise Unresolved(f'`{expr}` (a call of Dim, not the pinned library\'s there: {why})')
    parts = split_top(m.group(2)) if whole else [e]
    if not 1 <= len(parts) <= 3:
        raise Unresolved(f'`{expr}` (not one to three dimensions)')
    vs = [evaluate(p, env) for p in parts]
    return vs + [1] * (3 - len(vs))


class NotBuffer(Unresolved):
    """An argument that is no buffer the step reads (`buffer`): read as an integer instead."""


# a view of the same allocation at the same offset: `x.as_imm()`, `x.as_unsafe_any_origin()`
# (an origin cast of a pointer or a tensor), `_raw(t)` (a tensor's pointer)
VIEW = re.compile(r'^(.*?)\s*\.\s*(as_imm|as_unsafe_any_origin)\s*\(\s*\)$', re.S)
RAW = re.compile(r'^(_raw)\s*(?:\[[^\]]*\])?\s*\((.*)\)$', re.S)
# the view methods the step reads, by the kind of their receiver, and the pinned definitions
# (modular 483e1348) they are: an origin cast of the same address and extent. A pointer's
# (Mojo/stdlib/std/memory/pointer.mojo:2118 `as_imm`, :2132 `as_unsafe_any_origin`) and a
# TileTensor's (max/kernels/src/layout/tile_tensor.mojo:3874, :3829); a DeviceBuffer defines
# neither (device_buffer.mojo), so one on a buffer is unresolved
VIEW_OF = {'pointer': {'as_imm', 'as_unsafe_any_origin'}, 'tensor': {'as_imm',
                                                                    'as_unsafe_any_origin'}}
# the view helper functions the step reads, each only where its definition is the pinned
# library's: the file that defines it and the SHA-256 of its definition's code (`Src.def_digest`)
HELPERS = {'_raw': ('max/kernels/src/nn/indexer_candidates.mojo',
                    '1c77cb0416661f0debcb4a857d5ea747da3f469a429b425ce071fcfa93f81a8f')}


# a TileTensor's reshape view `t.reshape(layout)`: the pinned definition
# (max/kernels/src/layout/tile_tensor.mojo:2815, `reshape[new_layout](self, layout_val)`) returns
# `{self._storage, layout_val}`, the same storage under the layout given, with no check of its
# extent (the witness's memory keeps the allocation's cells); the step reads it with a
# `row_major(...)` layout only, the other overloads (:3581 `reshape[*new_shape]()`, :3641
# `reshape(new_shape: Coord)`) unresolved
def reshape_of(x: str) -> tuple[str, str] | None:
    """`(t, a)` when the expression `x` is the call `t.reshape(a)` (the call closing at its end,
    no parameter list), else None."""
    x = x.rstrip()
    i = opening(x)
    m = re.search(r'\.\s*reshape\s*$', x[:max(i, 0)])
    if i < 0 or not m or not x[:m.start()].strip():
        return None
    return x[:m.start()].strip(), x[i + 1:-1]


def row_major_call(lay: str) -> tuple[str, str] | None:
    """`(q, a)` when the layout expression `lay` is the call `q` `row_major(a)` (`q` empty or
    `Layout.`; the call's `(` the one its last `)` closes, `opening`), else None."""
    lay = lay.strip()
    i = opening(lay)
    m = re.fullmatch(r'(Layout\s*\.\s*)?row_major\s*', lay[:max(i, 0)])
    return ((m.group(1) or ''), lay[i + 1:-1]) if i >= 0 and m else None


def tensor_call(x: str) -> tuple[str, str] | None:
    """`(name, args)` when the expression `x` is one call of `TileTensor` or `LayoutTensor`: the
    name, an optional parameter list `[...]` closed where it ends (`balanced`), then the `(` that
    the `)` ending `x` closes (`opening`), so nothing but the call: `TileTensor[T](a) if f else
    TileTensor[T](b)` is none; else None."""
    x = x.strip()
    m = re.match(r'(TileTensor|LayoutTensor)\s*', x)
    i = m.end() if m else -1
    if i >= 0 and x.startswith('[', i):
        i = balanced(x, i, '[', ']')
        i = len(x) - len(x[i:].lstrip()) if i >= 0 else -1
    return (m.group(1), x[i + 1:-1]) if i >= 0 and opening(x) == i else None


def opening(x: str) -> int:
    """The offset of the `(` that the `)` ending `x` closes, else -1."""
    depth = 0
    for i in range(len(x) - 1, -1, -1) if x.endswith(')') else ():
        depth += {')': 1, '(': -1}.get(x[i], 0)
        if depth == 0:
            return i
    return -1


def tile_tensor(x: str, env: Env, seen: tuple = ()) -> bool:
    """Whether the tensor expression `x` at `env` is a TileTensor: `TileTensor(...)` (the whole
    expression, `tensor_call`), a reshape
    (`reshape_of`) or a view (`VIEW`) of one, or a name whose one binding (`one`, a parameter to
    its call's argument) is one."""
    x = x.strip()
    while True:
        if (r := reshape_of(x)):
            x = r[0]
        elif (m := VIEW.match(x)):
            x = m.group(1).strip()
        elif re.fullmatch(r'[A-Za-z_]\w*', x):
            x, env = one(env, x)
            key = (env.src.where, env.at)
            if key in seen:
                raise Unresolved(f'{x} (bound in a cycle in {env.src.where})')
            seen += (key,)
        else:
            if (hit := (tensor_call(x) or ('',))[0] == 'TileTensor'):
                pinned_name(env, 'TileTensor')
            return hit
        x = x.strip()


def layout_dims(lay: str, at: Env) -> list[int]:
    """The runtime dimensions of the TileTensor layout `lay` at `at`, in the order of the kernel's
    struct fields, else `Unresolved`: `row_major((d0, ..., dk))` or `row_major(d0, ..., dk)` with
    every dimension `Idx[...]` (known at compile time) has none; with none `Idx[...]` (each an
    `Int` at run time), the shape `d0` to `dk`, then each stride but the last (row-major: the
    product of the dimensions after it; the last, 1, known at compile time); a mix of the two, or
    another layout, is unresolved."""
    m = row_major_call(lay)
    if not m or m[0]:
        raise Unresolved(f'`{lay}` (a layout other than row_major(...), which the step does not '
                         'read for a reshape)')
    pinned_name(at, 'row_major')
    a = split_top(m[1])
    if len(a) == 1 and opening(a[0]) == 0 and (a[0][1:-1].rstrip().endswith(',') or
                                               len(split_top(a[0][1:-1])) > 1):
        a = split_top(a[0][1:-1])
    static = [bool(re.fullmatch(r'Idx\s*\[.*\]', d, re.S)) for d in a]
    if not a or (any(static) and not all(static)):
        raise Unresolved(f'`{lay}` (a layout of dimensions known at compile time and at run time, '
                         'whose runtime strides the step does not read)')
    if any(static):
        pinned_name(at, 'Idx')
    if all(static):
        return []
    ds = [evaluate(d, at) for d in a]
    return ds + [math.prod(ds[i + 1:]) for i in range(len(ds) - 1)]


def pinned_name(at: Env, name: str) -> None:
    """`Unresolved` unless the name `name` the reader recognizes is the pinned library's at `at`
    (`pinned_why`, `PINNED_NAMES`), naming it with the reason."""
    if (why := pinned_why(at, name)):
        raise Unresolved(f'`{name}` ({why})')


def width_of(d: str, at: Env, seen: tuple) -> int:
    """The element width in bytes of the dtype expression `d` at `at` (`WIDTH`), else
    `Unresolved`: `DType.x` or `.x` the member `x` of the builtin `DType`, only where `DType` is
    the builtin (`shadowed`: no binding, import, definition or parameter of the name `DType` in
    the scopes that reach it, so `from widths import Widths as DType` or `comptime DType = ...`
    makes it unresolved, and a `*` import that may bind it, `star_binds`; the builtin is the
    prelude's, whose binding of it to the pinned dtype.mojo `builtin_widths` reads at their
    digests: a member's width is `BUILTIN`'s, none before they are read); a name followed to its
    one binding in the scopes that reach it (`one`: `comptime float64 = DType.uint8` makes
    `float64` one byte wide); a name with no binding (`float64` alone) unresolved."""
    while not d.startswith(('DType.', '.')):
        d, at = one(at, d)
        if (at.src.where, at.at) in seen:
            raise Unresolved(f'{d} (bound in a cycle in {at.src.where})')
        seen += ((at.src.where, at.at),)
    if (why := shadowed(at, 'DType')):
        raise Unresolved(f'`{d}` (DType is not the builtin there: {why}; the step reads the '
                         'widths of the builtin DType only)')
    if not BUILTIN:
        raise Unresolved(f'`{d}` (the builtin DType\'s widths are not read: no pinned prelude and '
                         'dtype.mojo read)')
    w = BUILTIN.get(d.removeprefix('DType.').removeprefix('.'))
    if w is None:
        raise Unresolved(f'{d} (a dtype of no known width)')
    return w


def buffer(x: str, env: Env, seen: tuple = ()) -> tuple[int, int, list[int], tuple, int, str]:
    """The element width, count and runtime dimensions of the buffer argument `x` (a name or an
    expression at `env`), with its allocation (the file, the offset and the name of the
    `enqueue_create_buffer` it is a view of), the view's offset in bytes from the allocation's
    start, and its kind (`buffer`, `tensor` or `pointer`): a name is followed to the one binding
    that reaches it (`one`, a parameter to its call's argument); `b.create_sub_buffer[T](off,
    n)` is a view of `b`'s allocation of `n` elements of `T` from byte `off * size_of[T]` (the
    pinned DeviceBuffer's `_sub_buffer_byte_range`, device_buffer.mojo:77: the offset in
    elements of the view's type, the view within the parent's bytes, else refused), `b.unsafe_ptr()
    + k` a pointer `k` elements of `b` in; a tensor of `b` (`TileTensor(b, layout)`,
    `LayoutTensor[...](b)`) is `b` (its layout a name followed through each of its bindings,
    `one`, to a call of the pinned `row_major` whose runtime dimensions are those of
    `layout_dims`, each argument's value; `Layout.row_major(n)` the dimension `n`, a
    `row_major[...]()` none, the name `Layout` or `row_major` the pinned one, `pinned_name`; a
    layout of another form unresolved, named); a
    TileTensor's reshape `t.reshape(row_major(...))` is `t` with that layout's runtime dimensions
    (`reshape_of`, `tile_tensor`, `layout_dims`); `VIEW` of a pointer or a tensor (`VIEW_OF`) is
    its operand; `RAW` of a tensor its pointer, only where
    `_raw`'s definition is the pinned one (`HELPERS`) and the one that reaches the use. `NotBuffer` for an expression of none of
    these forms."""
    x = x.strip()

    def of(y: str, at: Env = env) -> tuple[int, int, list[int], tuple, int, str]:
        # the buffer a view's operand is: no buffer there is the view's reason, not an integer
        try:
            return buffer(y, at, seen)
        except NotBuffer as e:
            raise Unresolved(str(e)) from None
    if (m := VIEW.match(x)):
        r = of(m.group(1))
        if m.group(2) not in VIEW_OF.get(r[5], ()):
            raise Unresolved(f'`{x}` (a {m.group(2)} of a {r[5]}, which defines none the step '
                             'reads)')
        return r
    if (m := RAW.match(x)):
        want = HELPERS[m.group(1)]
        got = [env.src.def_digest(f) for f in env.src.fns if f['name'] == m.group(1)]
        if env.src.where != want[0] or got != [want[1]]:
            raise Unresolved(f'`{x}` ({m.group(1)} resolves to no pinned definition: the pinned '
                             f'one is in {want[0]}, at definition digest {want[1][:16]}; '
                             f'{env.src.where} defines it {len(got)} times' +
                             (f', at {", ".join(g[:16] for g in got)})' if got else ')'))
        b = nearest_binding(env.src, env.at, m.group(1))
        if bound(env, m.group(1)) or b.kind != 'def' or [f['off'] for f in b.what] != [
                f['off'] for f in env.src.fns if f['name'] == m.group(1)]:
            raise Unresolved(f'`{x}` ({m.group(1)} at its use in {env.src.where} is not the '
                             'file\'s pinned definition: a binding, an import or a nested '
                             'definition of the name reaches the use)')
        w, n, _, root, off, kind = of(m.group(2))
        if kind != 'tensor':
            raise Unresolved(f'`{x}` ({m.group(1)} of a {kind}, not a tensor)')
        return w, n, [], root, off, 'pointer'
    if (rs := reshape_of(x)):
        w, n, _, root, off, kind = of(rs[0])
        if kind != 'tensor' or not tile_tensor(rs[0], env, seen):
            raise Unresolved(f'`{x}` (a reshape of a {kind} that is not a TileTensor: the step '
                             'reads the pinned TileTensor.reshape only)')
        a = split_top(rs[1])
        if len(a) != 1:
            raise Unresolved(f'`{x}` (a reshape of no single layout argument)')
        lay, at = (one(env, a[0]) if re.fullmatch(r'[A-Za-z_]\w*', a[0]) else (a[0], env))
        return w, n, layout_dims(lay, at), root, off, 'tensor'
    if re.fullmatch(r'[A-Za-z_]\w*', x):
        e, at = one(env, x)
        key = (at.src.where, at.at)
        if key in seen:
            raise Unresolved(f'{x} (bound in a cycle in {at.src.where})')
        m = re.match(r'^(?:([\w.]*?)\s*\.\s*)?enqueue_create_buffer\s*\[\s*([\w.]+)\s*\]\s*'
                     r'\((.*)\)$', e)
        if not m:
            return buffer(e, at, seen + (key,))
        r = m.group(1) or ''
        if not re.fullmatch(r'[A-Za-z_]\w*', r) or at.src.type_of(r, at.at) != 'DeviceContext':
            raise Unresolved(f'`{e}` (an allocation whose receiver {r or "(none)"} is not the '
                             f'pinned DeviceContext in {at.src.where}, line '
                             f'{at.src.line(at.at) + 1})')
        return width_of(m.group(2), at, seen), evaluate(m.group(3), at), [], key + (x,), 0, \
            'buffer'
    m = re.match(r'^([A-Za-z_]\w*)\.create_sub_buffer\s*(?:\[\s*([\w.]+)\s*\])?\s*\((.*)\)$', x)
    if m:
        a = split_top(m.group(3))
        if len(a) != 2 or not m.group(2):
            raise Unresolved(f'`{x}` (a sub-buffer of no dtype, offset and count)')
        w, n, _, root, off, kind = of(m.group(1))
        if kind != 'buffer':
            raise Unresolved(f'`{x}` (a sub-buffer of a {kind})')
        wt = width_of(m.group(2), env, seen)
        k, c = evaluate(a[0], env), evaluate(a[1], env)
        if k < 0 or c < 0 or (k + c) * wt > n * w:
            raise Unresolved(f'`{x}` (bytes {k * wt} to {(k + c) * wt} of a {n * w}-byte '
                             'buffer)')
        return wt, c, [], root, off + k * wt, 'buffer'
    if (m := tensor_call(x)):
        pinned_name(env, m[0])
        a = split_top(m[1])
        if not a:
            raise Unresolved(f'`{x}` (a tensor of no buffer)')
        w, n, _, root, off, kind = of(a[0])
        if kind != 'buffer':
            raise Unresolved(f'`{x}` (a tensor of a {kind})')
        rt = []
        if len(a) > 1:
            lay, at, met = a[1].strip(), env, ()
            while re.fullmatch(r'[A-Za-z_]\w*', lay):
                name, (lay, at) = lay, one(at, lay)
                lay = lay.strip()
                if (at.src.where, at.at) in met:
                    raise Unresolved(f'{name} (bound in a cycle in {at.src.where})')
                met += ((at.src.where, at.at),)
            lm, pm = row_major_call(lay), re.match(r'row_major\s*\[', lay)
            e = balanced(lay, pm.end() - 1, '[', ']') if pm else -1
            if not lm and not (e > 0 and re.fullmatch(r'\s*\(\s*\)', lay[e:])):
                raise Unresolved(f'`{lay}` (a tensor\'s layout other than row_major(...) and '
                                 'row_major[...](), whose runtime dimensions the step does not '
                                 'read)')
            if lm and not lm[0]:
                rt = layout_dims(lay, at)
            else:
                pinned_name(at, 'Layout' if lm else 'row_major')
                rt = [evaluate(lm[1], at)] if lm else []
        return w, n, rt, root, off, 'tensor'
    m = re.match(r'^([A-Za-z_]\w*)\.unsafe_ptr\(\)(?:\s*\+\s*(.+))?$', x)
    if m:
        w, n, _, root, off, kind = of(m.group(1))
        if kind != 'buffer':
            raise Unresolved(f'`{x}` (an unsafe_ptr of a {kind})')
        k = evaluate(m.group(2), env) if m.group(2) else 0
        if not 0 <= k <= n:
            raise Unresolved(f'`{x}` (an offset {k} outside the {n} cells)')
        return w, n - k, [], root, off + k * w, 'pointer'
    raise NotBuffer(f'`{x}` (no buffer the step reads)')


def launch_witness(s: Src, at: int, args: str, ctx: dict, fn: str) -> str:
    """The witness of the launch at offset `at` of `s` with argument list `args`, at the calls
    `ctx` (`witness_of`); a keyword other than grid_dim and block_dim unresolved before any
    argument is read, so the reason names it at every call path."""
    env = Env(s, at, ctx)
    r = re.search(r'(?<![\w.])([A-Za-z_]\w*)\s*\.\s*$', s.t[s.starts[s.line(at)]:at])
    if not r or s.type_of(r.group(1), at) != 'DeviceContext':
        raise Unresolved(f'the launch of {fn} at {s.where}:{s.line(at) + 1} is a call of '
                         f'{r.group(1) + "." if r else ""}enqueue_function whose receiver is not '
                         'the pinned DeviceContext' + (s.unpinned(r.group(1), at) if r else ''))
    grid = block = None
    out, allocs = [], {}
    parts = split_top(args)
    kws = {x: k for x, a in enumerate(parts)
           if (k := re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S))}
    if (o := next((k.group(1) for k in kws.values() if k.group(1) not in ('grid_dim', 'block_dim')),
                  None)):
        raise Unresolved(f'the launch of {fn} in {s.where} passes `{o}=` (only grid_dim and '
                         'block_dim are read: the theorem\'s launch has no dynamic shared memory, '
                         'cluster or other launch option)')
    for x, a in enumerate(parts):
        if (k := kws.get(x)):
            if k.group(1) == 'grid_dim':
                grid = dims3(k.group(2), env)
            else:
                block = dims3(k.group(2), env)
            continue
        try:
            w, n, rt, root, off, _ = buffer(a, env)
        except NotBuffer:
            out.append(f'int {evaluate(a, env)}')
            continue
        i = len(out) + 1
        if root[:2] in allocs:
            j, b = allocs[root[:2]]
            raise Unresolved(f'arguments {j} and {i} ({b} and {a}) alias one allocation '
                             f'({root[2]}): the witness\'s memory gives each argument its own '
                             'block')
        if off:
            raise Unresolved(f'argument {i} ({a}) is a view at byte {off} of the allocation '
                             f'{root[2]}: the witness\'s memory gives each argument its own block '
                             'at offset 0')
        allocs[root[:2]] = (i, a)
        out.append(' '.join(['buf', str(w), str(n)] + [str(d) for d in rt]))
    if grid is None or block is None:
        raise Unresolved(f'the launch of {fn} in {s.where} names no '
                         f'{"grid_dim" if grid is None else "block_dim"}')
    return '; '.join([f'grid {" ".join(map(str, grid))}', f'block {" ".join(map(str, block))}']
                     + out)


def witness_of(text: str, fn: str, where: str, callers: tuple = (),
               defn: tuple[str, int] | None = None, graph: Graph | None = None) -> str:
    """The witness of the launch of `fn` in `text` (file `where`), as witness.tsv writes it: each
    launch of `fn` (`launches`; with `defn`, a path and a line, each launch of the definition of
    `fn` there, `denotes`) evaluated at each path of calls that binds the parameters it
    reads (`NeedCall`: each call of that function in `text` or in the files `callers`, pairs of
    a text and its file, each use of its name resolved at its own site, `Src.sites`, a use no
    one definition binds unresolved, at most `DEPTH` calls and `PATHS` paths; its calls of
    itself no path, each parameter they do not pass on by its own name unresolved where it is
    read, `by_name`; `graph` the resolver `denotes` binds launched names with; a call in any of
    these files is a path, on a chain of calls from the test or not, since a call the step does
    not follow may reach it: `witness_row`); one witness when every path gives the same, else
    unresolved (the reason of the first path that fails, or how many launches differ and the
    lines of the launches read)."""
    s = Src(text, where)
    srcs = [s] + [Src(t, w) for t, w in callers]
    for c in srcs:
        c.peers, c.graph = srcs, graph
    return witness_in(s, fn, defn, graph)


def witness_in(s: Src, fn: str, defn: tuple[str, int] | None = None,
               graph: Graph | None = None) -> str:
    """`witness_of` of the file of `s` with its peers (`Src.peers`, `s` among them: one list
    for every file of a row, `witness_row`) as the files a call of a launching function is read
    from, `s` first."""
    srcs = [s] + [c for c in s.peers if c is not s]
    where = s.where
    ls = launches(s, fn, defn, graph)
    if not ls:
        raise Unresolved(f'no enqueue_function of {fn} in {where}')
    todo, got, paths = [(at, args, {}) for at, args in ls], [], 0
    while todo:
        at, args, ctx = todo.pop(0)
        paths += 1
        if paths > PATHS:
            raise Unresolved(f'more than {PATHS} paths of calls to the launch of {fn} in {where}')
        try:
            got.append((launch_witness(s, at, args, ctx, fn), s.line(at) + 1))
        except NeedCall as e:
            f, sites = e.fn, []
            scan = [x for x in srcs if x.where == e.key[0]] + \
                [x for x in srcs if x.where != e.key[0]]
            for c in scan:
                found, bad = c.sites(f, e.key)
                if bad:
                    raise Unresolved(str(e)[:-1] + f'; at {bad})')
                sites += [(c, cl) for cl in found]
            other = by_name(scan[0], f) if scan and scan[0].where == e.key[0] else {}
            if not sites or len(ctx) >= DEPTH:
                files = ' or '.join(c.where for c in srcs)
                raise Unresolved(str(e)[:-1] + (f'; no call of {f["name"]} in {files})'
                                                 if not sites else
                                                 f'; more than {DEPTH} calls from the launch)'))
            todo += [(at, args, {**ctx, e.key: {**bind(f, ca, a, c, off), '!': other}})
                     for c, (off, ca, a) in sites]
    if len({w for w, _ in got}) > 1:
        at = sorted({n for _, n in got})
        raise Unresolved(f'{len({w for w, _ in got})} different launches of {fn} in {where}' +
                         (' and its calls' if paths > len(ls) else '') +
                         f' (the launch{"es" if len(at) > 1 else ""} at line'
                         f'{"s" if len(at) > 1 else ""} {", ".join(map(str, at))})')
    return got[0][0]


def in_lib(lib: pathlib.Path | None, lib_prefix: str, p: str) -> bool:
    """Whether the witness reads source file `p` from the library tree `lib`: a path under a
    root of `LIB_ROOTS` (`tree_of`, the one rule of every step; `lib_prefix`, the kernels'
    library, is the first), when `lib` is given."""
    return lib is not None and tree_of(p, None, lib) is lib


def source(src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str, p: str,
           reads: dict[str, str]) -> str:
    """The text of source file `p` (under `lib` for a library path, `in_lib`, else under `src`),
    only when its bytes are the ones order.tsv's `# read` line for `p` records (`reads`: path ->
    SHA-256): else `Unresolved`, before anything is read from it (a file order did not read, or
    one that changed since, would give a launch no order or keep record is about)."""
    f = (lib if in_lib(lib, lib_prefix, p) else src) / p
    if not f.is_file():
        raise Unresolved(f'{p}: no file')
    b = f.read_bytes()
    d = hashlib.sha256(b).hexdigest()
    if p not in reads or reads[p] == '-':
        raise Unresolved(f'{p}: order.tsv records no digest of it (its `# read` lines): order '
                         'again')
    if reads[p] != d:
        raise Unresolved(f'{p}: its bytes are at digest {d}, order.tsv records {reads[p]}: order '
                         'again')
    return b.decode(errors='replace')


class Checked:
    """The files `Graph` reads to bind a launched name through imports and re-exports (its
    `files`): the files the witness read (`texts`, path -> text), else each one only as order.tsv's
    `# read` lines record it (`reads`): a recorded digest read through `source`'s check, a file
    recorded absent (`-`) or not recorded only while there is no file there (None, recorded `-`
    in `read`, the row's list of what it was read from, so a cached row rests on its absence
    too); a file there that order recorded absent or did not read leaves the row unresolved."""

    def __init__(self, src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str,
                 reads: dict[str, str], texts: dict[str, str], read: list[str]):
        self.at, self.reads, self.texts, self.read = (src, lib, lib_prefix), reads, texts, read

    def get(self, p: str) -> str | None:
        if p not in self.texts:
            src, lib, pre = self.at
            if self.reads.get(p, '-') != '-':
                self.texts[p] = source(src, lib, pre, p, self.reads)
                self.read.append(f'{p}={self.reads[p]}')
            elif ((lib if in_lib(lib, pre, p) else src) / p).is_file():
                raise Unresolved(f'{p}: a module file binding a launched name reads, of which '
                                 f'order.tsv records {"no file" if p in self.reads else "no read"}'
                                 ': order again')
            else:
                self.texts[p] = None
                self.read.append(f'{p}=-')
        return self.texts[p]



# the most may-edges a source candidate's refusal names (`candidate`), then how many more, by
# kind (`more_kinds`)
MAY_NAMED = 4


def more_kinds(rest: list[tuple[str, str, int]]) -> str:
    """The kinds of the may-edges `rest` a source candidate's refusal does not name (`candidate`,
    after `MAY_NAMED`), each with its count, most first: a kind is the edge's words without the
    names they give (`a call of unknown completion (f)` is `a call of unknown completion`, `after
    a call of f, which never returns` is `after a call that never returns`)."""
    def kind(why: str) -> str:
        why = re.sub(r'^after a call of .*, which never returns$',
                     'after a call that never returns', why)
        return re.sub(r' \(.*\)$', '', why)
    n: dict[str, int] = {}
    for why, _, _ in rest:
        n[kind(why)] = n.get(kind(why), 0) + 1
    return ', '.join(f'{c} {k}' for k, c in sorted(n.items(), key=lambda x: (-x[1], x[0])))


def candidate(src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str,
              reads: dict[str, str], read: list[str], reaches: str, test: str, fn: str,
              path: str, line: str, graphs: dict | None = None) -> str:
    """The refusal of a source candidate (`may_only`: every chain order.tsv puts from the entry
    of `test` to a launch of the definition of `fn` at `path`, line `line` has a may-edge),
    naming the first may-edge of each chain, its kind and its site (`Graph.may_edges` over the
    files order.tsv's `reaches` cell puts on the chains, `reach_chains`, and the test's, each read
    through order.tsv's records, `Checked`, recorded in `read`; at most `MAY_NAMED`, the rest
    counted by kind, `more_kinds`): an escaped
    value, overloads, a statement under a compound one (`if`, `for`, `while`, `with`, `try`,
    ...), a short-circuit operand, after a `return`, a `raise` or a call that never returns, or a
    `test_` function the runner may not run. A file of them that fails its check, or no may-edge
    found, leaves the kinds unnamed. With `graphs` (the witness step's, one per run), the rows of
    one test share its graph, built once: each row's `read` then holds every file the graph read
    so far, a superset of its own (a graph a failed check left is not kept)."""
    files = {test}
    for n, p, at, must, w, on in reach_chains(reaches):
        if n == fn and p == path and str(at) == str(line) and not must and w != '-':
            files |= {w.split(':', 1)[0], *(f.split(':', 1)[0] for f in on)}
    g, seen = (graphs or {}).get(test) or (None, [])
    if g is None:
        g = Graph(src, lib, files=Checked(src, lib, lib_prefix, reads, {}, seen))

    def hit(x: tuple[str, str]) -> bool:
        return x[0] == path and re.split(r'[./]', re.sub(r'#[0-9]+', '', x[1]))[-1] == fn and \
            int(line) in g.node_lines(x)
    try:
        got = g.may_edges(test, hit, files)
    except Unresolved:
        got, g = [], None
    if graphs is not None:
        graphs[test] = g, seen
    read.extend(x for x in seen if x not in read)
    named = '; '.join(f'{why} at {p}:{at}' for why, p, at in got[:MAY_NAMED]) + (
        f'; and {len(got) - MAY_NAMED} more: {more_kinds(got[MAY_NAMED:])}'
        if len(got) > MAY_NAMED else '')
    return (f'source candidate: every chain of calls order.tsv puts from the entry of {test} to '
            f'a launch of {fn} at {path}:{line} has a may-edge (a `?` in its `reaches` or `own` '
            'cell' + (f'; the first of each chain: {named}' if got else
                      ': a call or launch under a branch, a loop, a `with` or a `try`, in a '
                      'short-circuit operand or after a `return`, a call two or more overloads '
                      'bind, or a `test_` function the runner may not run') +
            '): no launch read is sure to run')


def witness_row(src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str, row: dict,
                reads: dict[str, str], via: list[str] = (), reaches: str | None = None,
                own: str = '-', graphs: dict | None = None, cond: list | None = None,
                launch: list | None = None) -> tuple[str, list[str]]:
    """The witness of kept row `row`, or `unresolved: <reason>`, with `path=sha256` of each source
    file it read: its test, the files `via` (`wrappers`: the files of the library functions the
    test reaches the launcher through) and its function's definition's file are each read (checked
    against order.tsv's records `reads` first, `source`; a file that fails it leaves the row
    unresolved, not read without it; so does a file that does not exist), with the test's import
    closure when a call on a chain from it is not resolved (`import_closure`: every module but a
    pinned file followed; a module of no file in it leaves the row unresolved, named, since what
    it imports is not read) and each file the resolver opens to
    bind a name: the file set, complete before any launch is evaluated (a pass that opens a file
    the set did not have is made again over the larger set). Then the launches of the definition
    at the row's `path` and `line` in each file of the set (`witness_in` with the definition,
    `denotes`; every file of the set, in one list, as the files a call of the launching function
    is read from): the witness only when at least one of them launches it and every one that
    does gives the same witness (one geometry and one argument binding, over every call of the
    launcher in every file of the set), else unresolved with the first reason or both
    witnesses. A row with no path or line of its definition is unresolved;
    so is one whose order.tsv `reaches` cell (`reaches`, when given) may reach its definition
    through an entry the step does not resolve (`selected`). Every launch of the definition in
    each file read counts, and every call of a launching function in them, whether or not a chain
    of calls from the test (order's call graph, `Graph.walk`) holds it: a call the graph does not
    follow (a function passed as a value, a callee no file read defines) may reach any of them,
    so none is taken to be on no path; each file the resolver opens to bind a name is read so too.
    With the row's `reaches` cell (and its `own`, order.tsv's cells of the test), a row is
    resolved only on a positive chain: the test has an entry (`Graph.entries`; none: `source
    candidate`), order.tsv puts a launch of the definition on a chain of must-edges from it
    (`chain_files`: none, unresolved; a chain only through a may-edge, `may_only`: a `source
    candidate`, as no launch on it is sure to run), and a launch read is in one of the files it
    names (else unresolved: a launch only in a file no chain from the entry reaches, or only
    chains of may-edges reach, is no witness). With `cond` (a list), a row with a witness and a
    `reaches` cell gets its condition in it (`condition`: the pinned calls on the chains of
    must-edges to the enqueue call, each (callee, path, line), which must return normally for the
    test to reach that call with its arguments; [] for none), and one whose condition the graph
    cannot read is unresolved. With `launch` (a list) too, the enqueue calls on those chains
    (`launch_calls`: callee, path, line, form), each of which must itself return normally for the
    kernel to be launched (`launch_text`)."""
    why, read, texts = [], [], []
    test, path = row.get('source', '-'), row.get('path', '-')
    fn, line = row.get('function', '-'), str(row.get('line', '-'))
    if path in ('', '-') or not line.isdigit():
        return UNRESOLVED + (f'the kept row names no definition of {fn} (its path and line): the '
                             'step reads the launches of the definition at the row\'s line'), read
    if reaches is not None and may_only(reaches, own, test, fn, path, line):
        return UNRESOLVED + candidate(src, lib, lib_prefix, reads, read, reaches, test, fn, path,
                                      line, graphs), read
    if reaches is not None and (w := selected(reaches, fn, path, line)[1]):
        return UNRESOLVED + w, read
    for p in [test] + [q for q in via if q not in (test, path)] + [path]:
        if not p or p == '-' or p in [w for _, w in texts]:
            continue
        try:
            text = source(src, lib, lib_prefix, p, reads)
        except Unresolved as e:
            why.append(str(e))
            return UNRESOLVED + '; '.join(why), read
        read.append(f'{p}={reads[p]}')
        texts.append((text, p))
    files = Checked(src, lib, lib_prefix, reads, {p: text for text, p in texts}, read)
    got, g = [], Graph(src, lib, files=files)
    chain = None
    if reaches is not None:
        if not (ent := g.entries(test)):
            return UNRESOLVED + (f'source candidate: {test} has no entry the reader finds (a '
                                 'top-level `main`): no launch in it or another file is run from '
                                 'it'), read
        two = [e for e in own_entries(own) if e[0] == fn and e[1] is None] \
            if path == test else []
        if two and own_sure(own, fn, line) is None:
            return UNRESOLVED + (f'the test\'s own {fn} at {test}:{line} is one of two or more '
                                 'definitions the step does not choose between (order.tsv\'s '
                                 f'`own` cell: {own}): no chain from the entry is read to run '
                                 'it'), read
        if path == test and (o := own_sure(own, fn, line)) is not None and not (
                re.match(rf'(?:\w+\s+)*?(?:def|fn)\s+{re.escape(fn)}\b', (t := texts[0][0])[o:]) and
                t.count('\n', 0, o) + 1 == int(line)):
            return UNRESOLVED + (f'order.tsv\'s `own` cell puts the definition of {fn} at '
                                 f'{test}:{line} at the offset {o}, where the test has no `def` of '
                                 'it: order again'), read
        if not (chain := chain_files(reaches, own, test, fn, path, line)):
            return UNRESOLVED + (f'no chain of calls from the entry of {test} ({", ".join(ent)}) '
                                 f'reaches a launch of {fn} at {path}:{line} (order.tsv\'s '
                                 '`reaches` and `own` cells): no launch read is its witness'), read
    # the test's import closure (`import_closure`) when a call on a chain from its entry is one
    # the graph does not resolve (`Graph.blind_calls`): such a call may reach a launcher in any
    # file of it, so each joins the files whose launches and calls are read below; when every
    # call on every chain is resolved, a launcher no chain reaches is not run
    try:
        gaps = []
        closure = set(import_closure(g, test, gaps)) if (blind := g.blind_calls(test)) else set()
    except Unresolved as e:
        return UNRESOLVED + f'{e} (the import closure of {test}, read for its launches)', read
    # the file set first, then one pass over it with one list: every file read (the test, `via`,
    # the definition's, the closure's) and each file the resolver opens to bind a name
    # (`Checked.get`: a module of an import, a re-export); each file's launches are evaluated
    # with every file of the set as the files a call of the launching function is read from
    # (`witness_in`, the one `Src.peers` list), so a call of the launcher in a callback or a
    # re-export file is a path of every launch; when an evaluation opens a file the set did
    # not have, the pass is made again over the larger set, until a pass opens none (a pinned
    # library file is read by its pinned meaning, `launches`)
    first = {p for _, p in texts}
    while True:
        known, got, miss = len(files.texts), [], []
        srcs = [Src(t, p) for p, t in list(files.texts.items()) if t is not None]
        for c in srcs:
            c.peers, c.graph = srcs, g
        for c in srcs:
            p = c.where
            try:
                got.append((p, witness_in(c, fn, (path, int(line)), g)))
            except Unresolved as e:
                if str(e).startswith('no enqueue_function'):
                    if p in first and (p not in via or p in (test, path)):
                        miss.append(str(e))
                    continue
                if p in first:
                    return UNRESOLVED + '; '.join(miss + [str(e)]), read
                return UNRESOLVED + f'{e} (in {p}, ' + (
                    f'a file of the import closure of {test}, read since a call on a chain '
                    'from its entry is not resolved: ' + ', '.join(
                        f'{k} {n}' for k, n in sorted(blind.items())) + ')'
                    if p in closure else 'a module file the step read to bind a name)'), read
        if len(files.texts) == known:
            break
    why += miss
    if not got:
        return UNRESOLVED + ('; '.join(why) or 'no source file'), read
    if chain is not None and not any(p in chain for p, _ in got):
        at = ', '.join(sorted({p for p, _ in got}))
        return UNRESOLVED + (f'the launches of {fn} read are in {at}, none of the files order.tsv '
                             f'puts a launch of it on a chain from the entry of {test} in '
                             f'({", ".join(sorted(chain))})'), read
    if (d := next(((p, w) for p, w in got if w != got[0][1]), None)):
        return UNRESOLVED + (f'the launch of {row["function"]} in {got[0][0]} gives `{got[0][1]}` '
                             f'and the one in {d[0]} gives `{d[1]}`: the step credits one launch '
                             'only when every file read that launches it agrees'), read
    # a module of no file in the closure (`import_closure`'s `gaps`) takes the credit away: what
    # it imports may launch the kernel otherwise; a row refused for another reason keeps it
    if gaps:
        return UNRESOLVED + (f'the import closure of {test} (read for its launches: a call on a '
                             'chain from its entry the graph does not resolve) imports '
                             f'{len(gaps)} module(s) of no file under the trees\' roots, '
                             f'{", ".join(gaps[:3])}{", ..." if len(gaps) > 3 else ""}: the step '
                             'cannot read what they import, so the closure is incomplete'), read
    if cond is not None and reaches is not None:
        def hit(x: tuple[str, str]) -> bool:
            return x[0] == path and int(line) in g.node_lines(x) and \
                re.split(r'[./]', re.sub(r'#[0-9]+', '', x[1]))[-1] == fn
        try:
            cond[:] = condition(g, test, hit)
            if launch is not None:
                launch[:] = launch_calls(g, test, hit)
        except Unresolved as e:
            return UNRESOLVED + (f'the condition of the launch (the pinned calls on its chain '
                                 f'from the entry of {test}) is not read: {e}'), read
    return got[0][1], read



def cmd_witness(state: pathlib.Path, src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str,
                rev: str, root: pathlib.Path, limit: float, wrap: str | None,
                max_threads: int | None = None, deps=None,
                pins: dict[str, tuple[str, str]] | None = None,
                code: pathlib.Path | None = None) -> int:
    """The witness step: witness.tsv of the kept rows whose attempt at `rev` stops at `the mode
    applies` (attempts.tsv joined to kept.tsv by sha256 and kernel; `witness_row`, each source
    checked against the state's order.tsv), the theorems (`lake env lean --run
    <code>/scripts/SafeSweep.lean --theorems <state> <state>/kept` at `root`, through `wrap` as log
    `theorems`), each theorem file checked (`check`, at most `limit` seconds; a launch of more than
    `max_threads` threads not checked: `not checked: N threads, above the cutoff`) and
    proofs.tsv written (module docstring). Prints the outcomes' counts and how many modules and
    distinct files of theirs were hashed, how many times, in how long. First, the state's
    order.tsv, read once: none, or one `format_refused` refuses (another format, or a graph another
    revision of the order step's code wrote: `producer`, checked in this process, of the files it
    runs), refuses the step, nothing written; then the state's compile evidence: `deps(state,
    src, order text)` (safe_sweep.py passes `sweep_deps.deps_changed`, as keep and the table call
    it) refusing it refuses the step, nothing written; so
    do the pinned files under `lib` the reader's table is derived from (`load_pinned`, `pins` by
    default `PINNED_SRC`, `PINNED_FROM` and `PINNED_DIM`) missing, of another digest, not read whole or not
    re-exporting the types. The witness reader's revision (`reader` of `code`, the directory the
    running reader's files were read from, safe_sweep.py's read-only snapshot of them; `root` by
    default), recorded in proofs.tsv, is taken before the step reads a source and again before it
    writes witness.tsv and before it writes proofs.tsv (`same_reader`), and at both points, for a
    step given `code`, every module of the reader the process holds is checked to be the file
    under `code` (`foreign`): a difference or a module loaded from elsewhere refuses the run (`the
    reader changed during the run`, or the module named), with nothing written, or with
    witness.tsv and theorems.tsv put back as they were and no proofs.tsv written (the theorem
    files, named by their digests, may stay)."""
    ot = state / 'order.tsv'
    if not ot.is_file():
        print(f'witness: {ot} is missing: order and keep first; nothing checked')
        return 1
    otext = ot.read_text()
    if (why := format_refused(otext)):
        print(f'witness: {why}; nothing checked')
        return 1
    if deps is not None and (why := deps(state, src, otext)):
        print(f'witness: {why}; nothing checked')
        return 1
    loaded, code = code is not None, root if code is None else code
    rdr = reader(code)
    try:
        load_pinned(lib, pins)
    except Unpinned as e:
        print(f'witness: {e}; nothing checked')
        return 1
    kept = {(r['sha256'], r['kernel']): r for r in rows_of((state / 'kept.tsv').read_text())}
    reads = order_reads(state)
    reach, owns = reach_cells(otext), own_cells(otext)
    todo = []
    for a in rows_of((state / 'attempts.tsv').read_text()):
        if a.get('revision') == rev and a.get('reason', '').startswith(MODE) and \
                (a['sha256'], a['kernel']) in kept:
            todo.append(kept[(a['sha256'], a['kernel'])])
    wit, read, via, sel, graphs, conds, lnch = {}, {}, {}, {}, {}, {}, {}
    lines = ['file\tsha256\tkernel\twitness']
    for r in todo:
        v, cond, launch = via_of(reach, r), [], []
        w, rd = witness_row(src, lib, lib_prefix, r, reads, v.split(',') if v != '-' else [],
                            reach.get(r.get('source', '-'), '-'),
                            owns.get(r.get('source', '-'), '-'), graphs, cond, launch)
        w = ' '.join(w.split())
        key = (r['sha256'], r['kernel'])
        wit[key], read[key], via[key] = w, rd, v
        sel[key] = selected_cell(reach, r, reads)
        lines.append('\t'.join([r['file'], r['sha256'], r['kernel'], w]))
        if not w.startswith(UNRESOLVED):      # the row's condition, a `#` line after it
            conds[key] = condition_text(cond)
            lines.append('\t'.join(['# condition', r['sha256'], r['kernel'], conds[key]]))
            if (lt := launch_text(launch)):    # the claim of its enqueue call, a `#` line
                lnch[key] = lt
                lines.append('\t'.join(['# launch', r['sha256'], r['kernel'], lt]))
    if (why := same_reader(code, rdr, loaded)):
        print(f'witness: {why}; nothing written')
        return 1
    published = {n: (state / n).read_bytes() if (state / n).is_file() else None
                 for n in ('witness.tsv', 'theorems.tsv')}
    (state / 'witness.tsv').write_text('\n'.join(lines) + '\n')
    gen = ['lake', 'env', 'lean', '--run', str(code / 'scripts' / 'SafeSweep.lean'), '--theorems',
           str(state), str(state / 'kept')]
    w = (wrap or '').replace('{n}', f'theorems-{secrets.token_hex(4)}').split()
    (state / 'theorems.tsv').unlink(missing_ok=True)
    p = subprocess.run(w + gen, cwd=root, capture_output=True, text=True)
    tt = state / 'theorems.tsv'
    if p.returncode != 0 or not tt.is_file():
        print(f'witness: SafeSweep.lean --theorems failed (exit {p.returncode}): '
              f'{(p.stdout + p.stderr)[-500:]}')
        return 1
    out, run = ['\t'.join(PROOF_COLS)], {}
    for t in rows_of(tt.read_text()):
        key = (t['sha256'], t['kernel'])
        sizes = wit.get(key, '-')
        rd = ','.join(sorted(read.get(key, []))) or '-'  # sorted: two runs' rows compare as text
        cl, ol, res = '-', '-', {'secs': '-', 'rss': '-', 'peak': '-'}
        n = threads(sizes)
        if t['theorem'] == '-':
            o, why = 'automation failure', reason_of(t['reason'], sizes)
        elif max_threads is not None and n is not None and n > max_threads:
            o, why = 'automation failure', (f'the witness ({sizes}): not checked: {n} threads, '
                                            f'above the cutoff ({max_threads} threads, '
                                            '--max-threads)')
        else:
            res, cl, ol = snapshot_check(
                root, state / 'theorems' / f'{t["theorem"]}.lean', t['theorem'], limit, wrap,
                f'{t["theorem"][:16]}-{secrets.token_hex(4)}', state, run)
            if 'refused' in res:
                o, why = 'automation failure', res['refused']
                res = {'secs': '-', 'rss': '-', 'peak': '-'}
            else:
                o, why = outcome(res['code'], res['text'], limit, sizes, res['secs'],
                                 res['wrapper'], record(res['bytes']))
        kr = kept.get(key)
        if key in conds and o == CHECK_OK:   # the condition the credit rests on, in its reason
            why = '; '.join(x for x in (why, conds[key], lnch.get(key)) if x)
        out.append('\t'.join([t['file'], t['sha256'], t['kernel'], rev, rdr,
                              kept_key(kr) if kr else '-', rd, via.get(key, '-'),
                              sel.get(key, '-'),
                              sha(sizes) if sizes != '-' else '-', cl, ol, o,
                              ' '.join(why.split()),
                              t['theorem'] if t['theorem'] != '-' else '-', res['secs'],
                              res['rss'], res['peak'],
                              tools_digest(res['lean']) if 'lean' in res else '-']))
        at = f', {res["log"]}' if 'log' in res else ''
        print(f'witness: {t["file"]}: {o}{": " + why[:200] if why else ""} ({res["secs"]} s, '
              f'{res["rss"]} kB RSS, scope peak {res["peak"]} kB{at})', flush=True)
    if (why := same_reader(code, rdr, loaded)):
        for n, b in published.items():
            if b is None:
                (state / n).unlink(missing_ok=True)
            else:
                (state / n).write_bytes(b)
        print(f'witness: {why}; witness.tsv and theorems.tsv put back, proofs.tsv not written')
        return 1
    (state / 'proofs.tsv').write_text('\n'.join(out) + '\n')
    if run.get('hashed'):
        print(f'witness: built modules: {len(run["mods"])} modules, {len(run["files"])} distinct '
              f'files of theirs ({", ".join(LOADER_FILES)}), {run["hashed"]} hashed in '
              f'{run["secs"]:.2f} s')
    if (s := run.get('snap')):
        print(f'witness: snapshots: {s["count"]}, {s["files"]} files ({s["linked"]} reflinked, '
              f'the others copied), {s["bytes"]} bytes, made in {s["secs"]:.2f} s, each removed '
              f"after its check; of them {s['compared']} compared with Lake's record of their "
              f"build, not compared {s['toolchain']} of the toolchain's modules and "
              f"{s['unread']} with no record that the loader does not read")
    if run.get('tools'):
        print('witness: the checks\' lean and its libraries: ' + '; '.join(sorted(run['tools'])))
    print(summary(out, len(todo), rev))
    return 0


# the start of proofs.tsv's reason of a row `candidate` refuses (`reason_of`)
CANDIDATE = f'the witness: {UNRESOLVED}source candidate:'


def summary(out: list[str], n: int, rev: str) -> str:
    """The witness step's last line: its `n` rows of the mode at the checker revision `rev`, then
    the count of each outcome of proofs.tsv's lines `out` (its header first), sorted, the
    automation failures that are source candidates (`candidate`'s refusals, `CANDIDATE`) counted
    apart after theirs, then the proved rows by the condition their reason gives
    (`condition_text`): under pinned calls, and of none (an empty condition), and those whose
    launch is under its enqueue call's normal return (`launch_text`), and those reached only if
    the tests the runner runs before theirs terminate (`EARLIER`), when any are."""
    by, cand, cond, empty, lnch, term = {}, 0, 0, 0, 0, 0
    for l in out[1:]:
        c = l.split('\t')
        o, why = c[PROOF_COLS.index('outcome')], c[PROOF_COLS.index('reason')]
        by[o] = by.get(o, 0) + 1
        cand += o == 'automation failure' and why.startswith(CANDIDATE)
        cond += COND in why
        empty += EMPTY in why
        lnch += LAUNCHED in why
        term += EARLIER in why
    return (f'witness: {n} rows of the mode at revision {rev}: ' +
            ', '.join(f'{o} {k}' + (f' (source candidate {cand})'
                                    if o == 'automation failure' and cand else '')
                      for o, k in sorted(by.items())) +
            (f'; conditions: {cond} proved rows reach their enqueue call under pinned calls, '
             f'{empty} with an empty condition; {lnch} name their enqueue request, its submission '
             'not observed' + (f'; {term} reach it only if the tests run before theirs '
                                   'terminate' if term else '') if cond or empty else ''))
