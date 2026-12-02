"""The sweep's witness step (`scripts/safe_sweep.py witness`): for each attempted kept row whose
spec-free mode applies (SafeSweep.lean's step 4, reason `the mode applies`), the launch its test
performs, read from the Mojo source, then the theorem of that launch, checked by Lean.

**Where the witness is read: a new step, after the attempt.** The witness is the launch of the
`enqueue_function` call whose kernel is the row's function (`enqueue_function[f]`, or a
`comptime`/`alias` name bound to `f` or to `f[...]`), in the row's test file (kept.tsv's `source`),
else in the file of the function's definition (kept.tsv's `path`, read from `lib` for a library
path, with the test file as a caller of the library's functions, and the files of the wrappers
order.tsv's `reaches` names for the row's function at that path, `wrappers`: the first function of
another file on a shortest chain of calls from the test): its `grid_dim` and `block_dim` and its
positional arguments (any other keyword, as `shared_mem_bytes` or `attributes`, unresolved before
any argument is read: the theorem's launch has no other option), evaluated at the values that reach
the launch (`value`). The source is read as code (`code`: comments and the contents of string
literals blanked, so a launch in a docstring is none). A name is the one binding that reaches its
use (`Src.reaches`, `one`): a `comptime`, `alias`, `var` or `let` of the module, or of a block whose
indentation encloses the use and that comes before it; an assignment in the enclosing function; a
parameter of an enclosing function, which is the argument of the call that reaches the launch (each
call of that function in its file, and in the test file and the wrappers' files when they define no
function of that name, up to `DEPTH` calls deep and `PATHS` call paths, a call in another file
unseen; the default when a call leaves it out); none, or two or more, or a name only assigned, or
one of a tuple declaration's names, is unresolved, and two call paths that give different launches
are unresolved (`N different launches`). Every other write to the name that reaches the use is
unresolved, the write's line in the reason (`Src.written`): an augmented assignment (`<<=`, `+=`,
...), a write to its field or element, a `for` or `as` target, a transfer `name^`, a method call on
a `var` or a mutable parameter (but the pinned `DeviceBuffer`'s methods that only read it,
`READ_SELF`), the name passed to a parameter declared `mut`, `inout`, `owned`, `var`, `deinit` or
`ref`, or a mutable name passed to a function the read files do not define and the step does not
know only reads (`READ_CALLS`, `READ_METHODS`); so is an incomplete call path (`Src.incomplete`): a
function that calls itself, a function used as a value, a call whose brackets do not close. The
values are integer literals, `ceildiv`, `//`, `*`, `+`, `-` and the integer casts `Int`, `UInt`,
`Int8` to `Int64` and `UInt8` to `UInt64`, each value carrying its type (`RANGE`, a declared type a
cast): a cast or an operation of a fixed width whose value is outside the type's range is unresolved
(the step does not wrap it), and so is an operation of two types. An argument is an integer, or a
buffer: a name bound to `ctx.enqueue_create_buffer[dtype](count)` or to a tensor or pointer of such
a name (`TileTensor(b, layout)`, `LayoutTensor[...](b)`, `b.unsafe_ptr()`, a view `p.as_imm()` or
`p.as_unsafe_any_origin()` of a pointer or tensor the same memory (only the views the pinned library
defines for that kind, `VIEW_OF`: a buffer defines neither), `_raw(t)` the tensor's pointer only
where `_raw` is the pinned library's definition (`HELPERS`: its file and the digest of its
definition's code), with no runtime dimension), followed across the call's arguments, which gives
its element width (`WIDTH`, by the dtype) and count, and, for a tensor whose layout is
`row_major(n)` or `Layout.row_major(n)` (a runtime dimension), the dimension `n`. Each buffer
argument keeps its allocation and its offset in it, in bytes (`b.create_sub_buffer[dtype](off,
count)`, `off` and `count` elements of the view's own dtype, the view within the parent's bytes;
`b.unsafe_ptr() + k`): the witness's memory gives each argument a block of its own at offset 0, so
two arguments of one allocation, or a view at an offset other than 0, are unresolved (`arguments i
and j alias one allocation`), not read as separate blocks. Each file read is checked first against
the digest order.tsv's `# read` lines record for it (`source`): a file with no recorded digest, or
whose bytes moved since the order step, is unresolved (`order again`). A value the step cannot
evaluate so is **unresolved** (`Unresolved`): the reason names the expression and why (a name bound
more than once, or nowhere in the scopes that reach it; a parameter no call binds; another call;
another operator; a value out of its type's range), and nothing is guessed. It is a step of its own
and not a column of `keep`: keep reads no launch's arguments, and a witness is needed only for the
rows whose mode applies, which only the attempt knows.

The witness is written to `<state>/witness.tsv` (`file, sha256, kernel, witness`), its text `grid X
Y Z; block X Y Z; buf W N [D]; int V; ...` or `unresolved: <reason>`; the `path=sha256` of each
source file it was read from goes to proofs.tsv's `reads`. `lake env lean --run
scripts/SafeSweep.lean --theorems <state> <files>` then builds each row's arguments from the IR's
parameter types and writes its theorem (`<state>/theorems/`, by digest; `SafeSweep.lean`'s
docstring), the file ending in a completion record: an `#eval` that prints `witness check complete:
<name> <digest>` (the digest of the file's bytes before the record) only if `<name>.safe_at` is in
the environment and depends on no axiom beyond `propext`, `Classical.choice` and `Quot.sound`. First
the step asks `deps(state, src, order text)` (safe_sweep.py passes `sweep_deps.deps_changed`, as
keep and the table do) whether the state's compile evidence stands: if not, or with no order.tsv,
nothing is checked or written. It checks each theorem file by `lake env lean` (`check`, through the
`--wrap` command: on the box, tools/mbuild.sh, its log named by the theorem's digest and a fresh
nonce, refused if that path exists, so no log of an earlier check is read), at most `--limit`
seconds a file; a row whose launch has more threads than `--max-threads` is not checked (`not
checked`, with the count). Before each check the modules the theorem imports must be the build of
their sources now (`unbuilt`: `lake build --no-build`, which exits nonzero when a module would be
rebuilt), else the row is refused unchecked; an import closure or .olean that changed during the
check is not credited. It writes `<state>/proofs.tsv` (`PROOF_COLS`: `file, sha256, kernel,
revision, reader, kept, reads, witness, closure, olean, outcome, reason, theorem, seconds, rss_kb,
peak_kb`; `reader` the witness reader's revision (`reader`), `kept` the kept row's source, function
and path, `witness` the digest of the witness's text, `closure` the digest of the modules the
theorem imports and the pins, `olean` the digest of their .olean files, `peak_kb` the check's memory
scope's `memory.peak`): `proved` only when the wrapper exits 0, the check exits 0 with no error line
and its output holds the completion record of that theorem's digest (the generated file also pins
`#print axioms` by `#guard_msgs`, so an error, another axiom or `sorry` fails it); else `automation
failure` with the reason (`outcome`): the witness unresolved (its reason whole, as witness.tsv
holds it: `reason_of`), the admission false at the witness with `Kernel.firstFail`'s obligation
(the `mojo_safe` error's text), the check over the time limit or ended by a signal with no error
(the memory cap's out-of-memory kill or a stop; each with the launch's sizes and the seconds), the
wrapper's failure, no completion record, or another error of the check. `table` reads proofs.tsv
(`proofs`): a row is `proved` only at its revision and only while the witness reader is the one
that read it, kept.tsv's row of its digest and kernel names the source, function and path read
(the source among the files read), its theorem file's bytes hash to the recorded digest, each
source file it was read from still has the digest order.tsv records, witness.tsv still holds the
witness checked, and the theorem's import closure and its .olean files are unchanged (`moved`: else
`check again`, with what moved); a row of the earlier columns is not read.
"""

import bisect
import hashlib
import pathlib
import re
import secrets
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_graph import reach_entries  # noqa: E402  (order.tsv's `reaches` column read back)

# element widths in bytes, by Mojo dtype
WIDTH = {'bool': 1, 'int8': 1, 'uint8': 1, 'int16': 2, 'uint16': 2, 'float16': 2,
         'bfloat16': 2, 'int32': 4, 'uint32': 4, 'float32': 4, 'int64': 8, 'uint64': 8,
         'float64': 8, 'index': 8}
# the integer types a cast or a declared type names, and their ranges (`Int` and `UInt` are 64
# bits wide on the targets)
RANGE = {f'{u}Int{b}': ((0, 2 ** b - 1) if u else (-2 ** (b - 1), 2 ** (b - 1) - 1))
         for u in ('', 'U') for b in (8, 16, 32, 64)}
RANGE.update({'Int': RANGE['Int64'], 'UInt': RANGE['UInt64']})
CHECK_OK = 'proved'
UNRESOLVED = 'unresolved: '
# at most this many calls followed from a launch to the test, and call paths tried
DEPTH, PATHS = 4, 64


class Unresolved(Exception):
    """A value of the launch the step cannot evaluate from the source: the reason."""


class NeedCall(Unresolved):
    """A parameter of function `fn` (in the file `key[0]`, defined at offset `key[1]`) is read:
    its value is the argument of the call that reaches the launch (`witness_of`)."""

    def __init__(self, why: str, key: tuple[str, int], fn: dict):
        super().__init__(why)
        self.key, self.fn = key, fn


def code(text: str) -> str:
    """`text` with each `#` comment and the contents of each string literal blanked to spaces
    (`"…"`, `'…'`, `\"\"\"…\"\"\"`, `'''…'''`, a prefix such as `t` left as it is; the quotes and
    the line breaks kept, so every offset and line stays where it was): nothing inside a string or
    a comment is read as code (a launch spelled in a docstring is no launch)."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '#':
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i))
            i = j
        elif c in '"\'':
            q = text[i:i + 3] if text[i:i + 3] in ('"""', "'''") else c
            j = i + len(q)
            while j < n and not text.startswith(q, j) and (len(q) == 3 or text[j] != '\n'):
                j += 2 if text[j] == '\\' else 1
            j = min(j, n)
            out.append(q + re.sub(r'[^\n]', ' ', text[i + len(q):j]))
            if text.startswith(q, j):
                out.append(q)
                j += len(q)
            i = j
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def balanced(text: str, i: int, open_: str, close: str) -> int:
    """The index just after the bracket that closes the one at `text[i]` (`open_`), or -1."""
    depth = 0
    for j in range(i, len(text)):
        if text[j] == open_:
            depth += 1
        elif text[j] == close:
            depth -= 1
            if depth == 0:
                return j + 1
    return -1


def split_top(text: str) -> list[str]:
    """`text` split at its commas outside brackets, each part stripped, empty parts dropped."""
    parts, depth, cur = [], 0, ''
    for c in text:
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        if c == ',' and depth == 0:
            parts.append(cur.strip())
            cur = ''
        else:
            cur += c
    parts.append(cur.strip())
    return [p for p in parts if p]


def top_eq(s: str) -> int:
    """The index of the first `=` of `s` outside brackets that is an assignment's (not `==`,
    `<=`, `>=` or `!=`), or -1."""
    depth = 0
    for j, c in enumerate(s):
        depth += (c in '([{') - (c in ')]}')
        if c == '=' and depth == 0 and s[j + 1:j + 2] != '=' and s[j - 1:j] not in ('=', '<', '>',
                                                                                     '!'):
            return j
    return -1


BIND = re.compile(r'^[ \t]*(comptime|alias|var|let)[ \t]+([A-Za-z_]\w*)[ \t]*(?::([^=\n]*))?='
                  r'(?!=)[ \t]*', re.M)
TUPLE = re.compile(r'^[ \t]*(comptime|alias|var|let)[ \t]+([A-Za-z_]\w*(?:[ \t]*,[ \t]*'
                   r'[A-Za-z_]\w*)+)[ \t]*=(?!=)', re.M)
ASSIGN = re.compile(r'^[ \t]*([A-Za-z_]\w*)[ \t]*=(?!=)', re.M)
FOR = re.compile(r'^[ \t]*for[ \t]+([A-Za-z_]\w*)[ \t]+in\b', re.M)
DEF = re.compile(r'^([ \t]*)(?:def|fn)[ \t]+([A-Za-z_]\w*)', re.M)
CONVENTION = re.compile(r'^(?:(mut|owned|ref|var|read|deinit|inout|borrowed)(?:\[[^\]]*\])?\s+)?'
                        r'(\*{0,2})([A-Za-z_]\w*)\s*(?::\s*(.*))?$', re.S)
# the conventions under which a callee can write its argument (Mojo's `mut`, `inout`, `owned`,
# `var`, `deinit`, and `ref`, which can be a mutable reference)
MUTATING = ('mut', 'inout', 'owned', 'var', 'deinit', 'ref')
# a write to a name other than its binding (`Src.writes`): an assignment, augmented or not, to the
# name or to an attribute or element of it; a `for` target; a `with ... as`, `except ... as` or
# `import ... as` name; a walrus; a transfer `name^`; a method call on the name
WRITE = re.compile(r'^[ \t]*([A-Za-z_]\w*)((?:[ \t]*\.[ \t]*\w+|\[[^\]\n]*\])*)[ \t]*'
                   r'(<<|>>|\*\*|//|[-+*/%&|^@])?=(?!=)', re.M)
FOR_ALL = re.compile(r'^[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?for[ \t]+(.+?)[ \t]+in\b',
                     re.M)
AS = re.compile(r'\bas[ \t]+\(?[ \t]*([A-Za-z_]\w*(?:[ \t]*,[ \t]*[A-Za-z_]\w*)*)')
WALRUS = re.compile(r'(?<![\w.])([A-Za-z_]\w*)[ \t]*:=')
TRANSFER = re.compile(r'(?<![\w.])([A-Za-z_]\w*)\^(?![=\w])')
METHOD = re.compile(r'(?<![\w.])([A-Za-z_]\w*)[ \t]*\.[ \t]*([A-Za-z_]\w*)[ \t]*(?=[\[(])')
CALL = re.compile(r'(?<![\w.])([A-Za-z_]\w*(?:[ \t]*\.[ \t]*[A-Za-z_]\w*)*)[ \t]*(?=[\[(])')
LOOP = re.compile(r'^[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?(?:for|while)\b', re.M)
# an import statement, its parenthesized name list across lines included: the names it lists are
# no uses of them
MOJO_IMPORT = re.compile(r'^[ \t]*(?:from[ \t]+[\w.]+[ \t]+)?import\b(?:[ \t]*\([^)]*\)|'
                         r'[^\n]*)', re.M)
# the pinned library's DeviceBuffer methods that take `self` by read (modular 483e1348,
# max/mojo/max/_driver/max_license/device_context_dispatch/device_buffer.mojo: `__len__` :370,
# `create_sub_buffer` :391, `unsafe_ptr` :439 (a `ref` self whose body only reads the handle),
# `context` :507, `enqueue_copy_to` :548 :564 :580 :654, `enqueue_copy_from` :593 :609 :624 :641,
# `enqueue_fill` :667, `map_to_host` :854): a call of one on a name bound to
# `enqueue_create_buffer` does not write the buffer's handle (its allocation and size); every other
# method call on a name is a write (`take_ptr` :522 takes `var self`, `take_handle` :725 `deinit
# self`, `_legacy_buffer` :340 and `device_ptr` :705 a `ref self` they return a reference into)
READ_SELF = {'__len__', 'create_sub_buffer', 'unsafe_ptr', 'context', 'enqueue_copy_to',
             'enqueue_copy_from', 'enqueue_fill', 'map_to_host'}
# the calls the read files do not define that take every argument by read (a mutable binding
# passed to another such call is a write of unknown effect): the integer casts (`RANGE`),
# `ceildiv` and `print` (Mojo's standard library: `read` arguments), the `TileTensor` constructor
# of a DeviceBuffer (max/kernels/src/layout/tile_tensor.mojo:1017, a `ref` parameter whose body
# reads only its `unsafe_ptr()`), the launches (`enqueue_function` and its variants,
# device_context.mojo:2443, `*args: *Ts` by read), `enqueue_create_buffer` (:1581) and
# `enqueue_create_host_buffer` (:1633), `size: Int` by read, and `enqueue_copy` (its 13 overloads,
# :1728 to :2081, each argument by read: a DeviceBuffer's contents are copied, its handle neither
# rebound nor resized)
READ_CALLS = set(RANGE) | {'ceildiv', 'print', 'TileTensor'}
READ_METHODS = re.compile(r'^(?:enqueue_function\w*|enqueue_create(?:_host)?_buffer|'
                          r'enqueue_copy)$')


def params(parts: list[str], infer: bool) -> list[tuple[str, str | None, str, bool, str]]:
    """A parameter list's entries (`name`, its default or None, its type, whether a positional
    argument binds it, its convention or ''): `out` results dropped; before `//` (`infer`, a
    compile-time list) or after a lone `*`, keyword only; `*args` not bound."""
    out, pos = [], not (infer and '//' in parts)
    for p in parts:
        if p in ('//', '*', '/'):
            pos = p != '*'
            continue
        if re.match(r'out\s', p):
            continue
        k = top_eq(p)
        head, default = (p[:k].strip(), p[k + 1:].strip()) if k >= 0 else (p, None)
        m = CONVENTION.match(head)
        if m:
            out.append((m.group(3), default, (m.group(4) or '').strip(), pos and not m.group(2),
                        m.group(1) or ''))
    return out


class Src:
    """A source file's code (`code`), its lines' indentation (None for a blank line or one that
    continues an open bracket), its declarations and assignments (`BIND`, `ASSIGN`, `FOR`; a
    keyword argument inside a call binds nothing) and its functions (`DEF`: the name, the
    offset, the first line, the header's last line, the body's last line and the parameters)."""

    def __init__(self, text: str, where: str):
        self.t, self.where = code(text), where
        t = self.t
        self.starts = [0] + [m.end() for m in re.finditer('\n', t)]
        self.ind, depth = [], 0
        for s in t.split('\n'):
            self.ind.append(None if not s.strip() or depth > 0 else len(s) - len(s.lstrip()))
            depth = max(0, depth + sum(map(s.count, '([{')) - sum(map(s.count, ')]}')))
        opened, depth = [], 0
        for c in t:
            opened.append(depth)
            depth += (c in '([{') - (c in ')]}')
        self.decls, self.assigns, at = [], [], set()
        for m in BIND.finditer(t):
            j, d = m.end(), 0
            while j < len(t) and not (t[j] == '\n' and d <= 0):
                d += (t[j] in '([{') - (t[j] in ')]}')
                j += 1
            if opened[m.start()] <= 0:
                self.decls.append((m.group(2), m.start(), ' '.join(t[m.end():j].split()),
                                   (m.group(3) or '').strip(), m.group(1)))
            at.add(m.start())
        for m in TUPLE.finditer(t):
            if opened[m.start()] <= 0:
                for n in re.split(r'[ \t]*,[ \t]*', m.group(2).strip()):
                    self.decls.append((n, m.start(), '', '', 'tuple'))
            at.add(m.start())
        for m in list(ASSIGN.finditer(t)) + list(FOR.finditer(t)):
            if m.start() not in at and opened[m.start()] <= 0:
                self.assigns.append((m.group(1), m.start()))
        self.fns, self._end = [], {}
        for m in DEF.finditer(t):
            j = m.end() + len(t[m.end():]) - len(t[m.end():].lstrip())
            cp = []
            if t[j:j + 1] == '[':
                e = balanced(t, j, '[', ']')
                if e < 0:
                    continue
                cp, j = split_top(t[j + 1:e - 1]), e + len(t[e:]) - len(t[e:].lstrip())
            if t[j:j + 1] != '(' or (e := balanced(t, j, '(', ')')) < 0:
                continue
            hdr, ind, k = self.line(e), len(m.group(1)), self.line(e) + 1
            while k < len(self.ind) and (self.ind[k] is None or self.ind[k] > ind):
                k += 1
            self.fns.append({'name': m.group(2), 'off': m.start(), 'first': self.line(m.start()),
                             'hdr': hdr, 'last': k - 1, 'cparams': params(cp, True),
                             'params': params(split_top(t[j + 1:e - 1]), False)})
        self.loops = []
        for m in LOOP.finditer(t):
            ln = self.line(m.start())
            i, k = self.ind[ln] or 0, ln + 1
            while k < len(self.ind) and (self.ind[k] is None or self.ind[k] > i):
                k += 1
            self.loops.append((ln, k - 1))
        # the writes (name, offset, what) and the calls (offset, callee, arguments)
        self.writes = []
        for m in WRITE.finditer(t):
            if opened[m.start()] <= 0:
                self.writes.append((m.group(1), m.start(), ' '.join(
                    t[m.start():t.find('\n', m.end()) if '\n' in t[m.end():] else len(t)]
                    .split())))
        for m in FOR_ALL.finditer(t):
            for n in re.findall(r'[A-Za-z_]\w*', m.group(1)):
                self.writes.append((n, m.start(), f'a for target ({" ".join(m.group(0).split())})'))
        for rx, what in ((AS, 'an `as` target'), (WALRUS, 'a walrus'), (TRANSFER, 'a transfer')):
            for m in rx.finditer(t):
                for n in re.findall(r'[A-Za-z_]\w*', m.group(1)):
                    self.writes.append((n, m.start(), f'{what} (`{" ".join(m.group(0).split())}`)'))
        self.methods = [(m.group(1), m.start(), m.group(2)) for m in METHOD.finditer(t)]
        self.called = []
        for m in CALL.finditer(t):
            if re.search(r'\b(?:def|fn|struct|trait)\s+$', t[self.starts[self.line(m.start())]:
                                                             m.start()]):
                continue
            j = m.end()
            if t[j] == '[':
                e = balanced(t, j, '[', ']')
                j = e + len(t[e:]) - len(t[e:].lstrip()) if e > 0 else len(t)
            if t[j:j + 1] == '(' and (e := balanced(t, j, '(', ')')) > 0:
                self.called.append((m.start(), re.sub(r'\s', '', m.group(1)),
                                    split_top(t[j + 1:e - 1])))

    def line(self, off: int) -> int:
        """The line (0-based) of offset `off`."""
        return bisect.bisect_right(self.starts, off) - 1

    def reaches(self, off: int, at: int) -> bool:
        """Whether the declaration at offset `off` reaches the use at offset `at`: a declaration
        of the module (no indentation) reaches every use; another one, the uses after it in its
        block (the lines after it at its indentation or deeper)."""
        ln = self.line(off)
        i = self.ind[ln] or 0
        if i == 0:
            return True
        if ln not in self._end:
            k = ln + 1
            while k < len(self.ind) and (self.ind[k] is None or self.ind[k] >= i):
                k += 1
            self._end[ln] = k - 1
        return off < at and ln <= self.line(at) <= self._end[ln]

    def def_digest(self, f: dict) -> str:
        """The SHA-256 of function `f`'s definition: its code (`code`), from its `def` line to
        its body's last line, trailing blank lines dropped."""
        return sha('\n'.join(self.t.split('\n')[f['first']:f['last'] + 1]).rstrip())

    def defines(self, name: str) -> list[dict]:
        """The functions of this file and of the files read with it (`peers`, set by
        `witness_of`) named `name`."""
        return [f for c in getattr(self, 'peers', [self]) for f in c.fns if f['name'] == name]

    def written(self, name: str, b0: int, at: int, mutable: bool, buf: bool,
                scope: tuple[int, int] | None = None) -> str | None:
        """The first write (`Src.writes`, a method call, a call's argument) of `name` that
        reaches the use at offset `at` from its binding at offset `b0`, or None: a write in the
        binding's scope (`reaches`, or the lines `scope` for a parameter) that comes after the
        binding and before the use, or that a loop holding the use and not the binding repeats.
        A method call is a write unless the binding is immutable (`mutable` False) or a
        DeviceBuffer (`buf`) and the method takes it by read (`READ_SELF`); a bare argument
        `name` of a call is a write when the callee the read files define (`defines`) takes it
        under a convention that can write it (`MUTATING`), or, for a mutable binding, when the
        read files define no such callee and it is not one of `READ_CALLS` and `READ_METHODS`."""
        lb, lu = self.line(b0), self.line(at)

        def reach(off: int) -> bool:
            ln = self.line(off)
            if (scope and not scope[0] <= ln <= scope[1]) or \
                    (not scope and not self.reaches(b0, off) and off != b0):
                return False
            return b0 < off < at or any(a <= ln <= z and a <= lu <= z and not a <= lb <= z
                                        for a, z in self.loops)
        out = [(off, f'{what}') for n, off, what in self.writes if n == name and off != b0]
        out += [(off, f'a call of its method {m}') for n, off, m in self.methods
                if n == name and mutable and not (buf and m in READ_SELF)]
        for off, callee, args in self.called:
            if not mutable and '.' in callee:
                continue
            for i, a in enumerate(args):
                kw = re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S)
                if (kw.group(2) if kw else a).strip() != name:
                    continue
                last = callee.rsplit('.', 1)[-1]
                fs = self.defines(callee) if '.' not in callee else []
                if fs:
                    pos = sum(1 for b in args[:i] if not re.match(r'^[A-Za-z_]\w*\s*=(?!=)', b))
                    for f in fs:
                        ps = f['cparams'] + f['params']
                        p = next((p for p in ps if p[0] == kw.group(1)), None) if kw else \
                            ([p for p in f['params'] if p[3]] + [None] * (pos + 1))[pos]
                        if p is not None and p[4] in MUTATING:
                            out.append((off, f'an argument of {callee} under its `{p[4]} '
                                             f'{p[0]}` parameter'))
                elif mutable and callee not in READ_CALLS and not READ_METHODS.search(last):
                    out.append((off, f'an argument of {callee}, which the files read do not '
                                     'define (its parameter\'s convention unknown)'))
        hits = sorted((off, what) for off, what in out if reach(off))
        if not hits:
            return None
        off, what = hits[0]
        return f'{self.where}:{self.line(off) + 1}: {what}'

    def enclosing(self, at: int) -> list[dict]:
        """The functions whose bodies hold offset `at`, outermost first."""
        ln = self.line(at)
        return sorted((f for f in self.fns if f['hdr'] < ln <= f['last']),
                      key=lambda f: f['first'])

    def incomplete(self, name: str) -> str | None:
        """The first use of the function name `name` in this file that is not a call the step
        follows, or None: a call inside a function of that name (a recursion, whose launches at
        the inner call's values are not followed), a use of the name that is no call and no
        definition (a call through a value), or a call whose brackets do not close. A name an
        import statement lists (`MOJO_IMPORT`) is no use."""
        t = self.t
        inside = [f for f in self.fns if f['name'] == name]
        imported = [(m.start(), m.end()) for m in MOJO_IMPORT.finditer(t)]
        for m in re.finditer(r'(?<![\w.])' + re.escape(name) + r'(?!\w)', t):
            ln = self.line(m.start())
            head = t[self.starts[ln]:m.start()]
            if re.search(r'\b(?:def|fn)\s+$', head) or \
                    any(a <= m.start() < z for a, z in imported):
                continue
            j = m.end() + len(t[m.end():]) - len(t[m.end():].lstrip())
            if t[j:j + 1] == '[':
                e = balanced(t, j, '[', ']')
                j = e + len(t[e:]) - len(t[e:].lstrip()) if e > 0 else -1
            where = f'{self.where}:{ln + 1}'
            if j < 0 or (t[j:j + 1] == '(' and balanced(t, j, '(', ')') < 0):
                return f'{where}: a call of {name} whose brackets do not close'
            if t[j:j + 1] != '(':
                return f'{where}: {name} used as a value (a call through it the step does not ' \
                       'follow)'
            if any(f['first'] <= ln <= f['last'] for f in inside):
                return f'{where}: {name} calls itself (a recursion the step does not follow)'
        return None

    def calls(self, name: str) -> list[tuple[int, list[str], list[str]]]:
        """The calls `name[...](...)` or `name(...)` of the code (not its definition, not a
        method call `x.name(...)`, not a call inside a function of that name): the offset, the
        compile-time arguments and the arguments."""
        out, t = [], self.t
        inside = [f for f in self.fns if f['name'] == name]
        for m in re.finditer(r'(?<![\w.])' + re.escape(name) + r'\s*(?=[\[(])', t):
            ln = self.line(m.start())
            if re.search(r'\b(?:def|fn)\s+$', t[self.starts[ln]:m.start()]) or \
                    any(f['first'] <= ln <= f['last'] for f in inside):
                continue
            j, ca = m.end(), []
            if t[j] == '[':
                e = balanced(t, j, '[', ']')
                if e < 0:
                    continue
                ca, j = split_top(t[j + 1:e - 1]), e + len(t[e:]) - len(t[e:].lstrip())
            if t[j:j + 1] == '(' and (e := balanced(t, j, '(', ')')) > 0:
                out.append((m.start(), ca, split_top(t[j + 1:e - 1])))
        return out


class Env:
    """A point of a source (`src`, at offset `at`) and the calls the evaluation is at (`ctx`: a
    function, by its file and offset, to what its call binds, `bind`)."""

    def __init__(self, src: Src, at: int, ctx: dict):
        self.src, self.at, self.ctx = src, at, ctx


def typed(expr: str, ty: str) -> str:
    """`expr` cast to `ty` when `ty` is an integer type (`RANGE`), else `expr`."""
    return f'{ty}({expr})' if ty in RANGE else expr


def bind(f: dict, ca: list[str], args: list[str], src: Src, off: int) -> dict:
    """What the call at offset `off` of `src` with compile-time arguments `ca` and arguments
    `args` binds of function `f`'s parameters: each name to its argument (cast to the parameter's
    integer type, `typed`) with the caller's file and offset; `@` the call's place."""
    got = {'@': f'{src.where}:{src.line(off) + 1}'}
    for ps, given in ((f['cparams'], ca), (f['params'], args)):
        pos, k = [p for p in ps if p[3]], 0
        for a in given:
            kw = re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S)
            if kw:
                ty = next((p[2] for p in ps if p[0] == kw.group(1)), '')
                got[kw.group(1)] = (typed(kw.group(2), ty), src, off)
            elif k < len(pos):
                got[pos[k][0]] = (typed(a, pos[k][2]), src, off)
                k += 1
    return got


def one(env: Env, name: str) -> tuple[str, Env]:
    """The one expression `name` is bound to at `env`, with the point it is evaluated at, else
    `Unresolved`: the declarations that reach the use (`Src.reaches`; a declared integer type
    casts the value, `typed`), each assignment of the name in the outermost function that holds
    the use (or the module's, for a use outside functions) and each parameter of that name of a
    function that holds it are its bindings; a name with none, or with more than one, is
    unresolved, as is one only assigned; a parameter is bound by the call `env.ctx` names
    (`NeedCall` when it names none), to its argument at the caller or else its default."""
    s, at = env.src, env.at
    fns = s.enclosing(at)
    lo, hi = (fns[0]['first'], fns[0]['last']) if fns else (0, len(s.ind))
    ds = [(off, typed(e, ty), kw) for n, off, e, ty, kw in s.decls
          if n == name and s.reaches(off, at)]
    asg = [off for n, off in s.assigns if n == name and lo <= s.line(off) <= hi and
           (fns or s.ind[s.line(off)] == 0)]
    ps = [(f, p) for f in fns for p in f['cparams'] + f['params'] if p[0] == name]
    k = len(ds) + len(asg) + len(ps)
    if k == 0:
        raise Unresolved(f'{name} (bound nowhere in the scopes that reach its use in {s.where}: '
                         'a value of another file)')
    if k > 1:
        raise Unresolved(f'{name} (bound {k} times in the scopes that reach its use in '
                         f'{s.where})')
    if asg:
        raise Unresolved(f'{name} (assigned in {s.where}, with no declaration that reaches its '
                         'use)')
    if ds and ds[0][2] == 'tuple':
        raise Unresolved(f'{name} (one of the names a tuple declaration binds in {s.where}, line '
                         f'{s.line(ds[0][0]) + 1}, which the step does not evaluate)')
    if ds:
        b0, e = ds[0][0], ds[0][1]
        w = s.written(name, b0, at, ds[0][2] == 'var',
                      bool(re.search(r'enqueue_create_buffer\s*\[', e)))
    else:
        f, p = ps[0]
        w = s.written(name, f['off'], at, p[4] in MUTATING, False, (f['first'], f['last']))
    if w:
        raise Unresolved(f'{name} (written after the binding that reaches its use, at {w}: the '
                         'step does not follow writes)')
    if ds:
        return ds[0][1], Env(s, ds[0][0], env.ctx)
    f, (pn, default, ty, pos, _) = ps[0]
    key = (s.where, f['off'])
    if key not in env.ctx:
        raise NeedCall(f'{name} (a parameter of {f["name"]} in {s.where}: the argument of the '
                       'call that reaches the launch)', key, f)
    b = env.ctx[key]
    if pn in b:
        e, cs, coff = b[pn]
        return e, Env(cs, coff, env.ctx)
    if default is not None:
        return typed(default, ty), Env(s, f['off'], env.ctx)
    raise Unresolved(f'{name} (a parameter of {f["name"]} that its call at {b["@"]} does not '
                     'pass)')


def kernel_at(s: Src, i: int, expr: str, seen: tuple = ()) -> str:
    """The function the kernel expression `expr` of the launch at offset `i` of `s` names: `f`,
    `f[...]`, or a name bound by the nearest `comptime` or `alias` of it before `i` that reaches
    it (a launcher binds one name, as `kernel`, in each branch before its launch), followed in
    turn."""
    m = re.match(r'\s*([A-Za-z_]\w*)', expr)
    if not m:
        return ''
    n = m.group(1)
    bs = [(off, e) for nm, off, e, _, kw in s.decls if nm == n and kw in ('comptime', 'alias') and
          off < i and s.reaches(off, i)]
    if bs and n not in seen:
        off, e = max(bs)
        return kernel_at(s, off, e, seen + (n,))
    return n


TOKEN = re.compile(r'\s*(?:(\d[\d_]*)|([A-Za-z_][\w.]*)|(//|[-+*(),]))')


def evaluate(expr: str, env: Env, seen: tuple = ()) -> int:
    """The integer value of `expr` at `env` (the module docstring's operations), else
    `Unresolved` naming the expression."""
    return value(expr, env, seen)[0]


def value(expr: str, env: Env, seen: tuple = ()) -> tuple[int, str | None]:
    """`evaluate`'s value with its integer type (`RANGE`; None for a literal's, which takes the
    other operand's): each cast, declared type and operation of a fixed-width type gives a value
    in its type's range or is unresolved (never wrapped); an operation of two types is
    unresolved."""
    toks, i = [], 0
    expr = expr.strip()
    while i < len(expr):
        m = TOKEN.match(expr, i)
        if not m or m.end() == i:
            raise Unresolved(f'`{expr}` (an operation the step does not evaluate)')
        toks.append(m.group(1) or m.group(2) or m.group(3))
        i = m.end()
    pos = [0]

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
        if not re.match(r'[A-Za-z_]', x):
            raise Unresolved(f'`{expr}` (an expression the step does not evaluate)')
        if peek() == '(':
            take('(')
            args = [] if peek() == ')' else [add()]
            while args and peek() == ',':
                take(',')
                args.append(add())
            take(')')
            if x == 'ceildiv' and len(args) == 2 and args[1][0] > 0:
                return fit(-(-args[0][0] // args[1][0]), both(*args))
            if x in RANGE and len(args) == 1:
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


LAUNCH = re.compile(r'\benqueue_function\w*\s*\[')


def launches(s: Src, fn: str) -> list[tuple[int, str]]:
    """The `enqueue_function` calls of `s` whose kernel is the function `fn` (`base_name`): each
    one's offset and argument list (the text inside the parentheses)."""
    t, out = s.t, []
    for m in LAUNCH.finditer(t):
        b = m.end() - 1
        e = balanced(t, b, '[', ']')
        if e < 0:
            continue
        k = split_top(t[b + 1:e - 1])
        p = e + len(t[e:]) - len(t[e:].lstrip())
        if not k or p >= len(t) or t[p] != '(' or kernel_at(s, m.start(), k[0]) != fn:
            continue
        q = balanced(t, p, '(', ')')
        if q > 0:
            out.append((m.start(), ' '.join(t[p + 1:q - 1].split())))
    return out


def dims3(expr: str, env: Env) -> list[int]:
    """A `grid_dim` or `block_dim`: one expression, a tuple of up to three, or `Dim(...)`."""
    e = expr.strip()
    m = re.match(r'^(?:Dim)?\((.*)\)$', e)
    parts = split_top(m.group(1)) if m and balanced(e, e.index('('), '(', ')') == len(e) else [e]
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


def width_of(d: str, at: Env, seen: tuple) -> int:
    """The element width in bytes of the dtype expression `d` at `at` (`WIDTH`; a name followed
    to its one binding, `one`), else `Unresolved`."""
    while d not in WIDTH and not d.startswith(('DType.', '.')):
        d, at = one(at, d)
        if (at.src.where, at.at) in seen:
            raise Unresolved(f'{d} (bound in a cycle in {at.src.where})')
        seen += ((at.src.where, at.at),)
    w = WIDTH.get(d.removeprefix('DType.').removeprefix('.'))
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
    `LayoutTensor[...](b)`) is `b` (a `row_major(n)` layout the runtime dimension `n`); `VIEW` of
    a pointer or a tensor (`VIEW_OF`) is its operand; `RAW` of a tensor its pointer, only where
    `_raw`'s definition is the pinned one (`HELPERS`). `NotBuffer` for an expression of none of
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
        w, n, _, root, off, kind = of(m.group(2))
        if kind != 'tensor':
            raise Unresolved(f'`{x}` ({m.group(1)} of a {kind}, not a tensor)')
        return w, n, [], root, off, 'pointer'
    if re.fullmatch(r'[A-Za-z_]\w*', x):
        e, at = one(env, x)
        key = (at.src.where, at.at)
        if key in seen:
            raise Unresolved(f'{x} (bound in a cycle in {at.src.where})')
        m = re.match(r'^[\w.]*enqueue_create_buffer\s*\[\s*([\w.]+)\s*\]\s*\((.*)\)$', e)
        if not m:
            return buffer(e, at, seen + (key,))
        return width_of(m.group(1), at, seen), evaluate(m.group(2), at), [], key + (x,), 0, \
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
    m = re.match(r'^(?:TileTensor|LayoutTensor)\s*(?:\[.*\])?\s*\((.*)\)$', x, re.S)
    if m:
        a = split_top(m.group(1))
        if not a:
            raise Unresolved(f'`{x}` (a tensor of no buffer)')
        w, n, _, root, off, kind = of(a[0])
        if kind != 'buffer':
            raise Unresolved(f'`{x}` (a tensor of a {kind})')
        rt = []
        if len(a) > 1:
            lay, at = (one(env, a[1]) if re.fullmatch(r'[A-Za-z_]\w*', a[1]) else (a[1], env))
            lm = re.fullmatch(r'(?:Layout\.)?row_major\s*\((.*)\)', lay)
            rt = [evaluate(lm.group(1), at)] if lm else []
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


def witness_of(text: str, fn: str, where: str, callers: tuple = ()) -> str:
    """The witness of the launch of `fn` in `text` (file `where`), as witness.tsv writes it: each
    launch of `fn` (`launches`) evaluated at each path of calls that binds the parameters it
    reads (`NeedCall`: each call of that function in `text` or in the files `callers`, pairs of
    a text and its file, none of which defines a function of that name, at most `DEPTH` calls
    and `PATHS` paths); one witness when every path gives the same, else unresolved (the
    reason of the first path that fails, or how many launches differ)."""
    s = Src(text, where)
    srcs = [s] + [Src(t, w) for t, w in callers]
    for c in srcs:
        c.peers = srcs
    ls = launches(s, fn)
    if not ls:
        raise Unresolved(f'no enqueue_function of {fn} in {where}')
    todo, got, paths = [(at, args, {}) for at, args in ls], [], 0
    while todo:
        at, args, ctx = todo.pop(0)
        paths += 1
        if paths > PATHS:
            raise Unresolved(f'more than {PATHS} paths of calls to the launch of {fn} in {where}')
        try:
            got.append(launch_witness(s, at, args, ctx, fn))
        except NeedCall as e:
            f, by = e.fn, [c for c in srcs if c.where != e.key[0] and
                           not any(g['name'] == e.fn['name'] for g in c.fns)]
            scan = [x for x in srcs if x.where == e.key[0]] + by
            sites = [(c, cl) for c in scan for cl in c.calls(f['name'])]
            if (bad := next((b for c in scan if (b := c.incomplete(f['name']))), None)):
                raise Unresolved(str(e)[:-1] + f'; at {bad})')
            if not sites or len(ctx) >= DEPTH:
                files = ' or '.join(c.where for c in srcs)
                raise Unresolved(str(e)[:-1] + (f'; no call of {f["name"]} in {files})'
                                                 if not sites else
                                                 f'; more than {DEPTH} calls from the launch)'))
            todo += [(at, args, {**ctx, e.key: bind(f, ca, a, c, off)})
                     for c, (off, ca, a) in sites]
    if len(set(got)) > 1:
        raise Unresolved(f'{len(set(got))} different launches of {fn} in {where}' +
                         (' and its calls' if paths > len(ls) else ''))
    return got[0]


def source(src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str, p: str,
           reads: dict[str, str]) -> str:
    """The text of source file `p` (under `lib` for a library path, else under `src`), only when
    its bytes are the ones order.tsv's `# read` line for `p` records (`reads`: path -> SHA-256):
    else `Unresolved`, before anything is read from it (a file order did not read, or one that
    changed since, would give a launch no order or keep record is about)."""
    f = (lib if lib is not None and p.startswith(lib_prefix + '/') else src) / p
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


def wrappers(reaches: str, fn: str, path: str) -> list[str]:
    """The files of the wrappers through which the order step's call graph has the test reach
    function `fn` defined at `path` (order.tsv's `reaches` column, `reach_entries`: the first
    function of another file than the test's on a shortest chain of calls), but `path`, sorted."""
    return sorted({w.split(':', 1)[0] for n, p, _, _, w in reach_entries(reaches)
                   if n == fn and p == path and w != '-' and w.split(':', 1)[0] != path})


def witness_row(src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str, row: dict,
                reads: dict[str, str], via: list[str] = ()) -> tuple[str, list[str]]:
    """The witness of kept row `row` (its function's launch in its test, else in its definition's
    file, with the test and the files `via` (`wrappers`: the files of the library functions the
    test reaches the launcher through) as the files a call of the launching function is read
    from), or `unresolved: <reason>`, with `path=sha256` of each source file it read, each checked
    against order.tsv's records `reads` first (`source`; a file of `via` that fails it leaves the
    row unresolved, not read without it)."""
    why, read, texts = [], [], []
    test, path = row.get('source', '-'), row.get('path', '-')
    for p in [test] + [q for q in via if q not in (test, path)] + [path]:
        if not p or p == '-' or p in [w for _, w in texts]:
            continue
        try:
            text = source(src, lib, lib_prefix, p, reads)
        except Unresolved as e:
            why.append(str(e))
            if not str(e).endswith(': no file') or p in via:
                break
            continue
        read.append(f'{p}={reads[p]}')
        if p in via and p not in (test, path):
            texts.append((text, p))
            continue
        try:
            return witness_of(text, row['function'], p, tuple(texts)), read
        except Unresolved as e:
            why.append(str(e))
            if not str(e).startswith('no enqueue_function'):
                break
            texts.append((text, p))
    return UNRESOLVED + ('; '.join(why) or 'no source file'), read


def rss_time(log: str) -> tuple[str, str]:
    """The peak RSS (kB) and the elapsed seconds that `/usr/bin/time -v` wrote to `log`."""
    r = re.search(r'Maximum resident set size \(kbytes\): (\d+)', log)
    t = re.search(r'Elapsed \(wall clock\) time \(h:mm:ss or m:ss\): ([\d:.]+)', log)
    secs = '-'
    if t:
        v = 0.0
        for x in t.group(1).split(':'):
            v = v * 60 + float(x)
        secs = f'{v:.2f}'
    return (r.group(1) if r else '-'), secs


PEAK = 'witness scope memory.peak: '
# the check's command inside the wrapper: the check, then the memory peak of the control group
# it ran in (cgroup v2's `memory.peak`, bytes: on the box mbuild.sh's scope, whose cap the check
# runs under; `/usr/bin/time -v`'s figure is one process's resident set, file pages another group
# was charged for included), then the check's exit
PEAK_SH = ('"$@"; s=$?; c=$(sed -n "s/^0:://p" /proc/self/cgroup); '
           f'echo "{PEAK}$(cat "/sys/fs/cgroup$c/memory.peak" 2>/dev/null || echo -)"; exit $s')


def peak_of(log: str) -> str:
    """The memory peak in kB of the scope a wrapped check ran in (`PEAK_SH`'s line), or `-`."""
    m = re.findall(r'^' + re.escape(PEAK) + r'(\d+)$', log, re.M)
    return str(int(m[-1]) // 1024) if m else '-'


RECORD = 'witness check complete: '
RECORD_AT = b'\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n'


def record(text: bytes) -> str | None:
    """The completion record a theorem file's check prints: the line `witness check complete:
    <name> <digest>` of the file's last command (SafeSweep.lean's `completion`, which `--theorems`
    appends: an `#eval` that prints it only when `<name>.safe_at` is in the environment and
    depends on no axiom but `propext`, `Classical.choice` and `Quot.sound`), `<digest>` the SHA-256
    of the file's bytes before that command; None when the file has no such command or its digest
    is not of those bytes. Lean runs a file's commands in order, so a check that ends before the
    last one (a signal, the time limit, the memory cap) prints no record, and a check of another
    theorem file prints that file's digest."""
    i = text.rfind(RECORD_AT)
    if i < 0:
        return None
    m = re.search(rb'IO\.println "(' + re.escape(RECORD.encode()) + rb'\S+ ([0-9a-f]{64}))"',
                  text[i:])
    if not m or hashlib.sha256(text[:i]).hexdigest() != m.group(2).decode():
        return None
    return m.group(1).decode()


def outcome(code: int | None, out: str, limit: float, sizes: str, secs: str, wrapper: int = 0,
            want: str | None = None) -> tuple[str, str]:
    """The outcome and reason of one theorem file's check: the wrapper's own exit `wrapper`
    (anything but 0: the check is not credited, whatever its log holds), the check's exit code
    (`None` or 124 when the limit ended it; 137 or 143, a SIGKILL or SIGTERM, with no output when
    the memory cap's out-of-memory kill ended it, the scope then stopped), its output, the limit,
    the launch's sizes, the seconds it took, and the completion record `want` (`record`) its
    output must hold as a line: `proved` only at exit 0, no error and that line."""
    if wrapper != 0:
        return 'automation failure', (f'the witness ({sizes}): the check\'s wrapper exited '
                                      f'{wrapper}: not credited (no log of this check is read)')
    if code == 0 and 'error' not in out:
        if want is not None and re.search('^' + re.escape(want) + '$', out, re.M):
            return CHECK_OK, ''
        return 'automation failure', ('the witness: the check exited 0 with no completion record '
                                      + (f'`{want}`' if want else '(the theorem file has none)')
                                      + ': not credited')
    if code is None or code == 124:
        return 'automation failure', (f'the witness ({sizes}): the check did not end within '
                                      f'{limit:g} s ({secs} s)')
    if code in (137, 143) and 'error' not in out:
        return 'automation failure', (f'the witness ({sizes}): the check was ended by a signal '
                                      f'(exit {code}) after {secs} s, with no error: the memory '
                                      f'cap\'s out-of-memory kill or a stop')
    m = re.search(r'error: (mojo_safe: [^\n]*(?:\n(?!\S+:\d+:\d+:)[^\n]*)*)', out)
    if m:
        return 'automation failure', 'the witness: ' + ' '.join(m.group(1).split())
    m = re.search(r'error[^\n]*', out)
    return 'automation failure', 'the witness: the check failed: ' + \
        ' '.join((m.group(0) if m else f'exit {code}').split())[:300]


def check(file: pathlib.Path, limit: float, wrap: str | None, tag: str,
          cwd: pathlib.Path) -> dict:
    """Check theorem file `file` by `lake env lean` under `timeout limit`, through the `wrap`
    command (its `{n}` replaced by `tag`, the theorem's digest and a nonce: a new log path for
    each check, which the wrapper writes; a path that is there already, or its `.exit` or `.wait`,
    is refused unrun), the check followed by its scope's memory peak (`PEAK_SH`), else directly:
    the check's exit code (the wrapper's `.exit`), the wrapper's own exit, the output, the seconds
    and the peak RSS of `/usr/bin/time -v` (the wrapper's own seconds when `time` wrote none), the
    scope's memory peak in kB (`peak_of`), and the log; `refused` the reason a check was not run."""
    cmd = ['timeout', str(int(limit)), 'lake', 'env', 'lean', str(file)]
    t0 = time.monotonic()
    if wrap:
        w = wrap.replace('{n}', tag).split()
        log = pathlib.Path(w[-1])
        there = [f for f in (log, pathlib.Path(f'{log}.exit'), pathlib.Path(f'{log}.wait'))
                 if f.exists()]
        if there:
            return {'refused': f'the witness: the check\'s log {there[0]} is there before the '
                               'check: not run, not credited'}
        p = subprocess.run(w + ['sh', '-c', PEAK_SH, 'check'] + cmd, cwd=cwd,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        text = log.read_text(errors='replace') if log.is_file() else ''
        ex = pathlib.Path(f'{log}.exit')
        e = ex.read_text().strip() if ex.is_file() else ''
        rss, secs = rss_time(text)
        return {'code': int(e) if re.fullmatch(r'-?\d+', e) else None, 'wrapper': p.returncode,
                'text': text, 'secs': secs if secs != '-' else f'{time.monotonic() - t0:.2f}',
                'rss': rss, 'peak': peak_of(text), 'log': str(log)}
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return {'code': p.returncode, 'wrapper': 0, 'text': p.stdout + p.stderr,
            'secs': f'{time.monotonic() - t0:.2f}', 'rss': '-', 'peak': '-', 'log': '-'}


# `import A.B` at a line's start, or inside a string literal after its `"` or a `\n` (the text
# of a file a script writes, as SafeSweep.lean's theorem header)
IMPORT = re.compile(r'(?:^|"|\\n)import\s+([\w.]+)', re.M)
PINS = ('lean-toolchain', 'lake-manifest.json')


def imports(root: pathlib.Path, first: pathlib.Path) -> set[str]:
    """The repository modules `first` imports, transitively (`IMPORT`; `import A.B` is the file
    `A/B.lean` under `root` when it is there), as paths under `root`."""
    todo, seen = [], set()
    for m in IMPORT.finditer((root / first).read_text(errors='replace')):
        todo.append(m.group(1).replace('.', '/') + '.lean')
    while todo:
        f = todo.pop()
        if f in seen or not (root / f).is_file():
            continue
        seen.add(f)
        todo += [m.group(1).replace('.', '/') + '.lean'
                 for m in IMPORT.finditer((root / f).read_text(errors='replace'))]
    return seen


def digest_files(root: pathlib.Path, files: set[str]) -> str:
    """The SHA-256 of the lines `path<TAB>sha256(file)` of `files` under `root` and of
    `lean-toolchain` and `lake-manifest.json` (the Lean release and the dependencies' commits),
    sorted by path, each ending in a line break."""
    fs = files | {f for f in PINS if (root / f).is_file()}
    return hashlib.sha256(''.join(f'{f}\t{hashlib.sha256((root / f).read_bytes()).hexdigest()}\n'
                                  for f in sorted(fs)).encode()).hexdigest()


def closure(root: pathlib.Path, theorem: pathlib.Path) -> str:
    """The digest of a theorem file's import closure at `root` (`digest_files` of `imports`):
    every repository module its check reads, and the pins."""
    return digest_files(root, imports(root, theorem))


OLEAN = '.lake/build/lib/lean'


def oleans(root: pathlib.Path, theorem: pathlib.Path) -> str:
    """The SHA-256 of the lines `path<TAB>sha256` of the built module (`OLEAN`, `.olean`) of each
    module of a theorem file's import closure (`imports`), sorted, `-` for a module with none: the
    files `lake env lean` reads when it checks the theorem."""
    lines = []
    for f in sorted(imports(root, theorem)):
        o = root / OLEAN / (f.removesuffix('.lean') + '.olean')
        lines.append(f'{o.relative_to(root)}\t'
                     f'{hashlib.sha256(o.read_bytes()).hexdigest() if o.is_file() else "-"}\n')
    return hashlib.sha256(''.join(lines).encode()).hexdigest()


def unbuilt(root: pathlib.Path, theorem: pathlib.Path, limit: float = 600) -> str | None:
    """Why the modules a theorem file imports are not the build of their sources now, or None:
    `lake build --no-build <modules>` at `root` (Lake recomputes each module's trace from its
    source, its imports' traces and the toolchain and, with `--no-build`, exits nonzero when any
    module of the closure would be rebuilt: a source changed since its `.olean` was built), its
    exit when not 0."""
    mods = [m.group(1) for m in IMPORT.finditer(theorem.read_text(errors='replace'))
            if (root / (m.group(1).replace('.', '/') + '.lean')).is_file()]
    p = subprocess.run(['timeout', str(int(limit)), 'lake', 'build', '--no-build'] + mods,
                       cwd=root, capture_output=True, text=True)
    if p.returncode == 0:
        return None
    out = (p.stdout + p.stderr).split('\n')
    err = next((' '.join(l.split()) for l in out if 'error:' in l), 'no error line')[:200]
    names = [l[2:].strip() for l in out if l.startswith('- ')][:5]
    return (f'the modules the theorem imports ({", ".join(mods)}) are not built from their '
            f'sources now (`lake build --no-build` exited {p.returncode}: {err}'
            f'{"; " + ", ".join(names) if names else ""}): not checked, not credited')


PY_IMPORT = re.compile(r'^[ \t]*(?:from|import)[ \t]+(\w+)', re.M)


def reader(root: pathlib.Path) -> str:
    """The witness reader's revision (16 hex digits of `digest_files`): scripts/sweep_witness.py,
    the repository Python modules it imports, transitively (`import m`, `from m import`, the file
    `scripts/m.py`), and scripts/SafeSweep.lean (the theorems' generator), with the pins. A row
    checked by another reader is to check again (`moved`), apart from the attempt's
    `revision`."""
    todo, seen = ['scripts/sweep_witness.py'], set()
    while todo:
        f = todo.pop()
        if f in seen or not (root / f).is_file():
            continue
        seen.add(f)
        todo += [f'scripts/{m}.py' for m in PY_IMPORT.findall((root / f).read_text(
            errors='replace'))]
    return digest_files(root, seen | {f for f in ('scripts/SafeSweep.lean',)
                                      if (root / f).is_file()})[:16]


def kept_key(row: dict) -> str:
    """What a kept row says the witness is read from: its `source`, `function` and `path`."""
    return ';'.join(row.get(c) or '-' for c in ('source', 'function', 'path'))


PROOF_COLS = ['file', 'sha256', 'kernel', 'revision', 'reader', 'kept', 'reads', 'witness',
              'closure', 'olean', 'outcome', 'reason', 'theorem', 'seconds', 'rss_kb', 'peak_kb']
MODE = 'the mode applies'
NO_LAUNCH = '; no admitted launch, arguments and memory are chosen'
READ_AT = '# read\t'


def rows_of(text: str) -> list[dict]:
    """The rows of a TSV text with its header line, `#` lines skipped."""
    ls = [l for l in text.split('\n') if l and not l.startswith('#')]
    if not ls:
        return []
    h = ls[0].split('\t')
    return [dict(zip(h, l.split('\t'))) for l in ls[1:]]


def order_reads(state: pathlib.Path) -> dict[str, str]:
    """order.tsv's `# read` lines in `state` (path, then the SHA-256 of the bytes order read, or
    `-`, then the file): path -> digest; empty without an order.tsv."""
    f = state / 'order.tsv'
    out = {}
    for l in f.read_text().split('\n') if f.is_file() else []:
        if l.startswith(READ_AT) and l.count('\t') == 3:
            p, d, _ = l[len(READ_AT):].split('\t', 2)
            out[p] = d
    return out


def sha(text: str) -> str:
    """The SHA-256 (hex) of `text`'s UTF-8 bytes."""
    return hashlib.sha256(text.encode()).hexdigest()


def moved(state: pathlib.Path, root: pathlib.Path, row: dict, reads: dict[str, str],
          wit: dict[tuple[str, str], str], closures: dict[str, tuple[str, str]],
          kept: dict[tuple[str, str], dict], rdr: str) -> str | None:
    """What a proved proofs.tsv row rests on that is not the state's now, or None: the witness
    reader (`reader` now, `rdr`), the kept row of its digest and kernel (kept.tsv's now, `kept`:
    its source, function and path, `kept_key`, the source among the files the witness read), its
    theorem file (`theorems/<digest>.lean`, the digest of its bytes), each source file it was read
    from (`reads`: its `path=sha256` against order.tsv's `# read` record now), its resolved
    witness (the digest of witness.tsv's text now for the row's digest and kernel), the theorem's
    import closure and its built modules (`closure` and `oleans` at `root` now; `closures` caches
    them by the file's import lines)."""
    if row['reader'] != rdr:
        return f'the witness reader is at {rdr}, the row was read by {row["reader"]}'
    k = kept.get((row['sha256'], row['kernel']))
    if k is None or kept_key(k) != row['kept']:
        return (f'kept.tsv\'s row of the digest and kernel reads '
                f'{kept_key(k) if k else "nothing"}, the witness read {row["kept"]}')
    t = state / 'theorems' / f'{row["theorem"]}.lean'
    if not t.is_file() or hashlib.sha256(t.read_bytes()).hexdigest() != row['theorem']:
        return f'theorems/{row["theorem"]}.lean is missing or changed'
    if row['reads'] in ('', '-'):
        return 'the row records no source file it was read from'
    if not any(r.partition('=')[0] == k['source'] for r in row['reads'].split(',')):
        return f'the witness read no file of the kept row\'s source {k["source"]}'
    for r in row['reads'].split(','):
        p, _, d = r.partition('=')
        if reads.get(p) != d:
            return f'{p}: order.tsv records {reads.get(p, "no digest")}, the witness read {d}'
    w = wit.get((row['sha256'], row['kernel']))
    if w is None or sha(w) != row['witness']:
        return 'witness.tsv\'s witness of the row is not the one checked'
    key = '\n'.join(l for l in t.read_text().split('\n') if l.startswith('import '))
    if key not in closures:
        closures[key] = closure(root, t), oleans(root, t)
    if closures[key][0] != row['closure']:
        return 'a module the theorem imports, or a pin, changed (its import closure\'s digest)'
    if closures[key][1] != row['olean']:
        return 'a built module the theorem imports changed (its .olean files\' digest)'
    return None


def proofs(state: pathlib.Path, root: pathlib.Path) -> dict[tuple[str, str, str], tuple[str, str]]:
    """proofs.tsv's outcome and reason by (sha256, kernel, revision), each `proved` row only while
    nothing it rests on moved (`moved`, at `root`): else `check again` with what moved. A row of
    another number of columns (an earlier format, which records none of that) is skipped."""
    f = state / 'proofs.tsv'
    wf = state / 'witness.tsv'
    wit = {(r['sha256'], r['kernel']): r.get('witness', '')
           for r in rows_of(wf.read_text() if wf.is_file() else '')}
    kf = state / 'kept.tsv'
    kept = {(r['sha256'], r['kernel']): r for r in rows_of(kf.read_text() if kf.is_file() else '')}
    reads, closures, out, rdr = order_reads(state), {}, {}, reader(root)
    for row in rows_of(f.read_text()) if f.is_file() else []:
        if len(row) != len(PROOF_COLS):
            continue
        o, why = row['outcome'], row['reason']
        if o == CHECK_OK and (m := moved(state, root, row, reads, wit, closures, kept, rdr)):
            o, why = 'automation failure', f'the witness: check again ({m})'
        out[(row['sha256'], row['kernel'], row['revision'])] = (o, why)
    return out


def applied(attempts: list[dict], pr: dict) -> list[dict]:
    """The attempt rows with proofs.tsv's outcomes (`proofs`) applied: a row whose (sha256,
    kernel, revision) has one gets its outcome, and its reason is the attempt's with `no
    admitted launch, arguments and memory are chosen` replaced by the witness step's reason (a
    proved row's: the theorem checked at the test's geometry and sizes, with zero-filled memory,
    not the test's data)."""
    out = []
    for a in attempts:
        k = (a.get('sha256'), a.get('kernel'), a.get('revision'))
        if k not in pr:
            out.append(a)
            continue
        o, why = pr[k]
        base = a.get('reason', '').removesuffix(NO_LAUNCH)
        out.append(dict(a, outcome=o, reason=f'{base}; ' + (
            why or 'the witness\'s theorem checked by Lean at the test\'s geometry and sizes, '
            'zero-filled memory (proofs.tsv, theorems/)')))
    return out


def threads(wit: str) -> int | None:
    """The thread count of a resolved witness (the product of its grid and block sizes)."""
    g = re.search(r'grid (\d+) (\d+) (\d+); block (\d+) (\d+) (\d+)', wit)
    if not g:
        return None
    n = 1
    for x in g.groups():
        n *= int(x)
    return n


def reason_of(reason: str, wit: str) -> str:
    """proofs.tsv's reason of a row with no theorem: theorems.tsv's `reason`, which SafeSweep.lean
    cuts at 240 characters (`oneLine`), or, when that is the start of `the witness: <wit>` for an
    unresolved witness `wit` (witness.tsv's text of the row), that whole sentence."""
    w = f'the witness: {wit}'
    return w if wit.startswith('unresolved: ') and w.startswith(reason) else reason


def cmd_witness(state: pathlib.Path, src: pathlib.Path, lib: pathlib.Path | None, lib_prefix: str,
                rev: str, root: pathlib.Path, limit: float, wrap: str | None,
                max_threads: int | None = None, deps=None) -> int:
    """The witness step: witness.tsv of the kept rows whose attempt at `rev` stops at `the mode
    applies` (attempts.tsv joined to kept.tsv by sha256 and kernel; `witness_row`, each source
    checked against the state's order.tsv), the theorems (`lake env lean --run
    scripts/SafeSweep.lean --theorems <state> <state>/kept`, through `wrap` as log `theorems`),
    each theorem file checked (`check`, at most `limit` seconds; a launch of more than
    `max_threads` threads not checked: `not checked: N threads, above the measured scale`) and
    proofs.tsv written (module docstring). Prints the outcomes' counts. First, the state's compile
    evidence: `deps(state, src, order text)` (safe_sweep.py passes `sweep_deps.deps_changed`, as
    keep and the table call it) refusing it, or no order.tsv, refuses the step, nothing
    written."""
    ot = state / 'order.tsv'
    if not ot.is_file():
        print(f'witness: {ot} is missing: order and keep first; nothing checked')
        return 1
    if deps is not None and (why := deps(state, src, ot.read_text())):
        print(f'witness: {why}; nothing checked')
        return 1
    kept = {(r['sha256'], r['kernel']): r for r in rows_of((state / 'kept.tsv').read_text())}
    reads = order_reads(state)
    reach = {r['path']: r.get('reaches', '-') for r in rows_of(ot.read_text())}
    todo = []
    for a in rows_of((state / 'attempts.tsv').read_text()):
        if a.get('revision') == rev and a.get('reason', '').startswith(MODE) and \
                (a['sha256'], a['kernel']) in kept:
            todo.append(kept[(a['sha256'], a['kernel'])])
    wit, read = {}, {}
    lines = ['file\tsha256\tkernel\twitness']
    for r in todo:
        w, rd = witness_row(src, lib, lib_prefix, r, reads,
                            wrappers(reach.get(r['source'], '-'), r['function'], r['path']))
        w = ' '.join(w.split())
        wit[(r['sha256'], r['kernel'])], read[(r['sha256'], r['kernel'])] = w, rd
        lines.append('\t'.join([r['file'], r['sha256'], r['kernel'], w]))
    (state / 'witness.tsv').write_text('\n'.join(lines) + '\n')
    gen = ['lake', 'env', 'lean', '--run', 'scripts/SafeSweep.lean', '--theorems', str(state),
           str(state / 'kept')]
    w = (wrap or '').replace('{n}', f'theorems-{secrets.token_hex(4)}').split()
    (state / 'theorems.tsv').unlink(missing_ok=True)
    p = subprocess.run(w + gen, cwd=root, capture_output=True, text=True)
    tt = state / 'theorems.tsv'
    if p.returncode != 0 or not tt.is_file():
        print(f'witness: SafeSweep.lean --theorems failed (exit {p.returncode}): '
              f'{(p.stdout + p.stderr)[-500:]}')
        return 1
    out, rdr = ['\t'.join(PROOF_COLS)], reader(root)
    for t in rows_of(tt.read_text()):
        key = (t['sha256'], t['kernel'])
        sizes = wit.get(key, '-')
        rd = ','.join(read.get(key, [])) or '-'
        cl, ol, res = '-', '-', {'secs': '-', 'rss': '-', 'peak': '-'}
        n = threads(sizes)
        if t['theorem'] == '-':
            o, why = 'automation failure', reason_of(t['reason'], sizes)
        elif max_threads is not None and n is not None and n > max_threads:
            o, why = 'automation failure', (f'the witness ({sizes}): not checked: {n} threads, '
                                            f'above the measured scale ({max_threads} threads, '
                                            '--max-threads)')
        else:
            f = state / 'theorems' / f'{t["theorem"]}.lean'
            cl, ol = closure(root, f), oleans(root, f)
            if (why := unbuilt(root, f)):
                res = {'refused': 'the witness: ' + why}
            else:
                res = check(f, limit, wrap, f'{t["theorem"][:16]}-{secrets.token_hex(4)}', root)
                if 'refused' not in res and (closure(root, f), oleans(root, f)) != (cl, ol):
                    res = {'refused': 'the witness: a module the theorem imports, or its .olean, '
                                      'changed during the check: not credited'}
            if 'refused' in res:
                o, why = 'automation failure', res['refused']
                res = {'secs': '-', 'rss': '-', 'peak': '-'}
            else:
                o, why = outcome(res['code'], res['text'], limit, sizes, res['secs'],
                                 res['wrapper'], record(f.read_bytes()))
        kr = kept.get(key)
        out.append('\t'.join([t['file'], t['sha256'], t['kernel'], rev, rdr,
                              kept_key(kr) if kr else '-', rd,
                              sha(sizes) if sizes != '-' else '-', cl, ol, o,
                              ' '.join(why.split()),
                              t['theorem'] if t['theorem'] != '-' else '-', res['secs'],
                              res['rss'], res['peak']]))
        at = f', {res["log"]}' if 'log' in res else ''
        print(f'witness: {t["file"]}: {o}{": " + why[:200] if why else ""} ({res["secs"]} s, '
              f'{res["rss"]} kB RSS, scope peak {res["peak"]} kB{at})', flush=True)
    (state / 'proofs.tsv').write_text('\n'.join(out) + '\n')
    by = {}
    for l in out[1:]:
        o = l.split('\t')[PROOF_COLS.index('outcome')]
        by[o] = by.get(o, 0) + 1
    print(f'witness: {len(todo)} rows of the mode at revision {rev}: ' +
          ', '.join(f'{o} {n}' for o, n in sorted(by.items())))
    return 0
