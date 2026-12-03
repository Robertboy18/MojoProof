"""The witness step's reading of a Mojo source file (scripts/sweep_witness.py, the step, imports
these names; its docstring states the rules): the code read (`code`: comments and the contents of
string literals blanked; `balanced`, `split_top`, `top_eq`), a file's statements, declarations,
assignments, functions, writes and call sites (`Src`), and the binding a name takes where it is
used, by the scope rule (`Env`: a point of a file and the calls the evaluation is at): the one
expression a name is bound to (`one`), a call's arguments bound to the callee's parameters
(`bind`, `by_name`), a use of a function's name resolved to a definition (`denotes`, `visible`,
`receiver_struct`, `valued`, `imports_name`, `star_or_alias`), a builtin or a name of the pinned
standard library only where no other binding of it may compete (`bound`, `shadowed`, `std_name`,
`star_binds`), the imports and re-exports over the files read (`graph_of`, sweep_graph.py's
`Graph`); the call search's launches of a kernel (`launches`: each `enqueue_function` whose kernel
expression names it, `kernel_at`); and the pinned library's tables those read, derived at each run
from its definitions under `--lib` (`PINNED`, `BUILTIN`, `STD`: `pinned_table`, `builtin_widths`,
`std_names`, `load_pinned`; `Unpinned`, the step refused, for a pinned file missing or at another
digest, or a definition or re-export of it not read whole), with the calls read as reads of their
arguments (`pinned_param`, `REF_READS`, `READ_CALLS`, `TENSOR_READ`). The values read at a launch
(its geometry and its arguments: `value`, `dims3`, `buffer`), the files read checked against
order.tsv (`source`, `Checked`) and the step itself are sweep_witness.py's.
"""

import bisect
import hashlib
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
# order.tsv's call graph: the resolver of the imports and re-exports over the files read, and a
# statement read whole
from sweep_graph import Graph, statement_view  # noqa: E402
# a file's SHA-256, the pinned files' digests compared with it
from sweep_proofs import sha  # noqa: E402


# element widths in bytes, by Mojo dtype
WIDTH = {'bool': 1, 'int8': 1, 'uint8': 1, 'int16': 2, 'uint16': 2, 'float16': 2,
         'bfloat16': 2, 'int32': 4, 'uint32': 4, 'float32': 4, 'int64': 8, 'uint64': 8,
         'float64': 8, 'int': 8, 'uint': 8}
# the widths the reader reads a builtin dtype at (`width_of`): derived at each run from the
# pinned prelude and dtype.mojo (`builtin_widths`, `load_pinned`), each name of `WIDTH` checked
# against the width read by hand at the pinned file; empty until then (no dtype read)
BUILTIN: dict[str, int] = {}
# the integer types a cast or a declared type names, and their ranges (`Int` and `UInt` are 64
# bits wide on the targets)
RANGE = {f'{u}Int{b}': ((0, 2 ** b - 1) if u else (-2 ** (b - 1), 2 ** (b - 1) - 1))
         for u in ('', 'U') for b in (8, 16, 32, 64)}
RANGE.update({'Int': RANGE['Int64'], 'UInt': RANGE['UInt64']})
UNRESOLVED = 'unresolved: '
# at most this many calls followed from a launch to the test, and call paths tried: 5 the deepest
# chain the kept rows of the 483e1348 mode reach (the conv filter kernels' launches, through
# conv_gpu's callers to _conv_gpu_with_residual_epilogue's `filter`), each row read at 5 as at 16
DEPTH, PATHS = 5, 64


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
# `import ... as` name; a walrus; a transfer `name^`; a method call on the name; a reference to
# the name (`REF_BIND`); an argument of a call that can write it (`Src.written`: a pointer or an
# origin of the name, `UnsafePointer(to=n)`, `Pointer.address_of(n)`, `origin_of(n)`, is a call's
# argument whose convention the step does not read, a write)
WRITE = re.compile(r'^[ \t]*([A-Za-z_]\w*)((?:[ \t]*\.[ \t]*\w+|\[[^\]\n]*\])*)[ \t]*'
                   r'(<<|>>|\*\*|//|[-+*/%&|^@])?=(?!=)', re.M)
FOR_ALL = re.compile(r'^[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?for[ \t]+(.+?)[ \t]+in\b',
                     re.M)
AS = re.compile(r'\bas[ \t]+\(?[ \t]*([A-Za-z_]\w*(?:[ \t]*,[ \t]*[A-Za-z_]\w*)*)')
WALRUS = re.compile(r'(?<![\w.])([A-Za-z_]\w*)[ \t]*:=')
TRANSFER = re.compile(r'(?<![\w.])([A-Za-z_]\w*)\^(?![=\w])')
# a binding by reference, `[var] ref x[: T] = e`, and a loop by reference, `for ref x in e`: the
# reader does not follow the alias, so each is a write of every name `e` names (`Src.writes`)
# a `case` pattern of a `match`, whose names it binds (`case .Some(x):`): the reader does not read
# the binding, so each is a write of the name (`Src.writes`)
CASE = re.compile(r'^[ \t]*case[ \t]+([^\n]*)', re.M)
REF_BIND = re.compile(r'^[ \t]*(?:var[ \t]+)?ref(?:\[[^\]\n]*\])?[ \t]+[A-Za-z_]\w*[ \t]*'
                      r'(?::[^=\n]*)?=(?!=)|^[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?for[ \t]+ref'
                      r'\b[^\n]*?[ \t]in\b', re.M)
METHOD = re.compile(r'(?<![\w.])([A-Za-z_]\w*)[ \t]*\.[ \t]*([A-Za-z_]\w*)[ \t]*(?=[\[(])')
CALL = re.compile(r'(?<![\w.])([A-Za-z_]\w*(?:[ \t]*\.[ \t]*[A-Za-z_]\w*)*)[ \t]*(?=[\[(])')
LOOP = re.compile(r'^[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?(?:for|while)\b', re.M)
# an import statement, its parenthesized name list across lines included: the names it lists are
# no uses of them
MOJO_IMPORT = re.compile(r'^[ \t]*(?:from[ \t]+[\w.]+[ \t]+)?import\b(?:[ \t]*\([^)]*\)|'
                         r'[^\n]*)', re.M)
# the pinned library (modular 483e1348): the modules a file imports `DeviceContext` and
# `DeviceBuffer` from for them to be its types, each by its path in the library (`--lib`) and the
# SHA-256 of its bytes; both re-export the two types from the files of `PINNED_SRC`
# (__init__.mojo's import statements at :20 and :23, device_context.mojo's at :22 and :28), which
# `pinned_table` reads from their bytes at each run (`reexports`)
PINNED_FROM = {
    'max.gpu.host': ('max/mojo/max/gpu/host/__init__.mojo',
                     '7a72ec1d57f7ef131e0f5157380806755ee5013d3a4df40537c61cefe0e690fb'),
    'max.gpu.host.device_context': (
        'max/mojo/max/gpu/host/device_context.mojo',
        '7607fa1cbc0dec93f270abda53ab67eb8333866df34ce266d4899e935605570d'),
}
# the library directory Mojo's module names are relative to (a file `max/mojo/a/b.mojo` is the
# module `a.b`)
MOJO_ROOT = 'max/mojo/'
# the files of the pinned library that define the two types, by their path in the library (`--lib`)
# and the SHA-256 of their bytes: the conventions of their methods are read from them at each run
# (`pinned_table`), never copied
DISPATCH = 'max/mojo/max/_driver/max_license/device_context_dispatch/'
PINNED_SRC = {
    'DeviceContext': (DISPATCH + 'device_context.mojo',
                      '33f64f79d18d3ccce388d70f93c9a4cf731c3fbeadc2b5ad85ab9434f21b78f4'),
    'DeviceBuffer': (DISPATCH + 'device_buffer.mojo',
                     '3a21cd43912457d915693c1cfbf1f90ef3bedd5438483441b262387fe82a4829'),
}
# the pinned library's `Dim` (modular 483e1348), the type of a launch's `grid_dim` and
# `block_dim`: the file that defines it (`struct Dim` at :19, whose constructors take one, two or
# three `Indexer` values, :34, :47 and :62, or a tuple of one to three, :80, :94 and :113, the
# tuple ones implicit, and set each dimension left out to 1), by its path in the library
# (`--lib`) and the SHA-256 of its bytes, checked at each run (`pinned_table`); the pinned
# max.gpu.host (`PINNED_FROM`, its digest checked) re-exports it (`from ._legacy.dim import Dim`,
# :56). The reader reads `Dim(...)` as those dimensions only where the import that binds `Dim`
# at the use is that module's (`dim_pinned`)
PINNED_DIM = {'Dim': ('max/mojo/max/gpu/host/_legacy/dim.mojo',
                      'e904e0122662edbb89fa10c4c1e704e6ccaabdf064f94db6ddbca7dc720e4169')}
DIM_FROM = 'max.gpu.host'
# the builtin DType's provenance (modular 483e1348): the prelude every file imports implicitly,
# which binds `DType` by its `from std.builtin.dtype import DType` (:66), and the file that defines
# it (`struct DType` at :28, each member a `comptime <name> = DType(mlir_value=...)` of a
# `#kgen.dtype.constant<...>` attribute), each by its path in the library (`--lib`) and the
# SHA-256 of its bytes; the widths the reader uses (`BUILTIN`) are derived from their bytes at
# each run (`builtin_widths`), never copied
PINNED_DTYPE = {
    'std.prelude': ('Mojo/stdlib/std/prelude/__init__.mojo',
                    '90ee75b5c3d73f1cfe42e744d8a34e7b794f93eb3c796392031f91ea99e2108a'),
    'std.builtin.dtype': ('Mojo/stdlib/std/builtin/dtype.mojo',
                          '4273edc5df55b987b71832c72899c7beb6043d427a56e952695af08fba757d6e'),
}
# the standard library's names the geometry reading evaluates as their pinned definitions
# (modular 483e1348), each only where the binding the scope rule resolves at its use leads to the
# pinned file (`std_name`): the integer casts of `RANGE` (a declared integer type included) and
# `print`, which the prelude binds (`STD_PRELUDE`: `PINNED_DTYPE`'s prelude binds the casts by
# its `from std.simd import (...)` at :97, Int :110, Int8 :111, Int16 :112, Int32 :113, Int64
# :114, UInt8 :118, UInt16 :119, UInt32 :120, UInt64 :121, UInt :124, and print by `from
# std.io.io import input, print` at :55), and `ceildiv`, which it does not, through an import
# from std.math (`STD_IMPORTED`: std/math/__init__.mojo binds it by `from .math import (...)` at
# :34, ceildiv :56, from std/math/math.mojo, whose two top-level definitions at :104 and :123
# return `numerator.__ceildiv__(denominator)`, the ceiling of the quotient the reader computes);
# and `range`, a call that only reads its arguments (`READ_CALLS`, never a value the reader
# evaluates), which the prelude binds by `from std.builtin.range import range` at :93 and
# std/builtin/range.mojo defines by its six top-level overloads, `(end: T)` :461, `(start: T,
# end: T)` :498, `(start: T, end: T, step: T)` :535 and the same three of `Scalar[dtype]` at :612,
# :651 and :692, each run-time parameter by read (`STD_DEFINED`: the pinned module that defines
# each name at the top level, each overload's parameters by read); the std.math files and
# range.mojo by their path in the library (`--lib`) and the SHA-256 of their bytes, read at each
# run (`std_names`)
STD_PRELUDE = {**{n: 'std.simd' for n in RANGE}, 'print': 'std.io.io',
               'range': 'std.builtin.range'}
STD_IMPORTED = {'ceildiv': ('std.math', '.math')}
STD_DEFINED = {'ceildiv': 'std.math.math', 'range': 'std.builtin.range'}
PINNED_STD = {
    'std.math': ('Mojo/stdlib/std/math/__init__.mojo',
                 '7d3d00fa3391850ac252d819a24795a0c7ea60eab281af03920aee5cf7efb418'),
    'std.math.math': ('Mojo/stdlib/std/math/math.mojo',
                      '1fd6d3df50b7fb50217923d9ba23a2e9fee08ab01513488bbee74264ac067c61'),
    'std.builtin.range': ('Mojo/stdlib/std/builtin/range.mojo',
                          '722a28fe396d9e62741d9047c2be9056b5227c62fbe17a64bfad0199c8cd9563'),
}
# the names of `STD_PRELUDE` and `STD_IMPORTED` the reader reads as the pinned standard
# library's, each to the module a use's import of it must name ('' for a name of the prelude):
# derived at each run from the pinned files (`std_names`, `load_pinned`); empty until then (no
# cast, `ceildiv`, `print` or `range` read)
STD: dict[str, str] = {}
# `STD` as `std_names` derives it from the pinned files (a fixture's, `use_pinned`)
STD_READ = {**{n: '' for n in STD_PRELUDE}, **{n: m for n, (m, _) in STD_IMPORTED.items()}}
# the methods the step reads a call of on a receiver of either type (a method of neither list, or a
# receiver of another type, is a call whose conventions the step does not know): DeviceContext's
# allocations, copies, fills, launches and `synchronize`; DeviceBuffer's length, view, pointer,
# context, copies, fill and map, and the two that consume the buffer (`take_ptr`, `take_handle`:
# their `var` and `deinit` `self` make a call a write, named)
PINNED_METHODS = {
    'DeviceContext': ('enqueue_create_buffer', 'enqueue_create_host_buffer', 'enqueue_copy',
                      'enqueue_memset', 'enqueue_function', 'synchronize'),
    'DeviceBuffer': ('__len__', 'create_sub_buffer', 'unsafe_ptr', 'context', 'take_ptr',
                     'enqueue_copy_to', 'enqueue_copy_from', 'enqueue_fill', 'take_handle',
                     'map_to_host'),
}
# the table the reader uses (`pinned_param`, `Src.type_of`): for each type of `PINNED_SRC`, each
# method of `PINNED_METHODS`, its overloads as their definitions write their parameters, each
# `<line> <parameter> ...` (`overloads`): `self` first, a convention other than read before the
# name, `*` before a variadic one, `**` before a variadic keyword one, `=` after a keyword-only
# one. Empty until `load_pinned` derives it from the pinned files (cmd_witness, before it reads a
# source): while it is empty no name is of a pinned type, so no launch is read
PINNED: dict[str, dict[str, tuple[str, ...]]] = {}
CONVENTIONS = ('mut', 'owned', 'ref', 'var', 'read', 'deinit', 'inout', 'borrowed')


class Unpinned(Exception):
    """The pinned files the reader's table is derived from are missing, have other bytes than
    `PINNED_SRC` pins, or define a method of `PINNED_METHODS` in a way `overloads` does not read
    whole."""


def overloads(text: str, struct: str, methods: tuple[str, ...], where: str
              ) -> dict[str, tuple[str, ...]]:
    """Each method of `methods` that the source `text` (at `where`) defines in its one top-level
    `struct <struct>`, as `PINNED` writes it: its overloads in the file's order, each the line of
    its `def` and its run-time parameters (an `out` one, a result, dropped; `/` dropped; after a
    lone `*` or a variadic one, keyword only). Raises `Unpinned` when the struct is not defined
    once, a method is not defined in it, a definition of one is not at the struct's member
    indentation (a nested function or a branch the step does not tell from a method), its brackets
    do not close, its first parameter is not `self`, or a parameter is not `[convention] [*|**]name
    [: type] [= default]`."""
    s = Src(text, where)
    t = s.t
    heads = list(re.finditer(r'^struct[ \t]+' + re.escape(struct) + r'\b', t, re.M))
    if len(heads) != 1:
        raise Unpinned(f'{where} defines struct {struct} {len(heads)} times at the top level')
    lo = s.line(heads[0].start())
    hi = lo + 1
    while hi < len(s.ind) and (s.ind[hi] is None or s.ind[hi] > 0):
        hi += 1
    member = min((i for i in s.ind[lo + 1:hi] if i), default=None)
    out: dict[str, list[str]] = {}
    for m in DEF.finditer(t):
        ln = s.line(m.start())
        if not lo < ln < hi or m.group(2) not in methods:
            continue
        at = f'{where}:{ln + 1}: {struct}.{m.group(2)}'
        if len(m.group(1)) != member:
            raise Unpinned(f'{at} is not at the struct\'s member indentation')
        j = m.end() + len(t[m.end():]) - len(t[m.end():].lstrip())
        if t[j:j + 1] == '[':
            j = balanced(t, j, '[', ']')
            if j < 0:
                raise Unpinned(f'{at}: its compile-time parameter list does not close')
            j += len(t[j:]) - len(t[j:].lstrip())
        if t[j:j + 1] != '(' or (e := balanced(t, j, '(', ')')) < 0:
            raise Unpinned(f'{at}: no parameter list that closes')
        toks, kw = [], False
        for p in split_top(t[j + 1:e - 1]):
            if p == '/':
                continue
            if p == '*':
                kw = True
                continue
            if re.match(r'out\s', p):
                continue
            k = top_eq(p)
            q = CONVENTION.match((p[:k] if k >= 0 else p).strip())
            if not q or q.group(3) in CONVENTIONS + ('out',) or q.group(4) == '':
                raise Unpinned(f'{at}: the parameter `{" ".join(p.split())}` is not read')
            c, star, name = q.group(1) or 'read', q.group(2), q.group(3)
            toks.append(('' if c == 'read' else c + ' ') + (
                star + name if star else name + '=' if kw else name))
            kw = kw or star == '*'
        if not toks or toks[0].split(' ')[-1] != 'self':
            raise Unpinned(f'{at}: its first parameter is not `self`')
        out.setdefault(m.group(2), []).append(f'{ln + 1} ' + ' '.join(toks))
    if (gone := [n for n in methods if n not in out]):
        raise Unpinned(f'{where}: struct {struct} defines no {", ".join(gone)}')
    return {n: tuple(out[n]) for n in methods}


def module_of(rel: str) -> str:
    """The Mojo module name of the library file `rel` (`MOJO_ROOT`)."""
    return rel.removeprefix(MOJO_ROOT).removesuffix('.mojo').replace('/', '.')


def reexports(text: str, where: str, mods: dict[str, str]) -> None:
    """Checks that the module `text` (its library path `where`) binds each type of `mods` (the
    type to the module of its pinned file) by one import statement, `from <that module> import
    ...` listing it by itself, and binds the name no other way (no other import, `as` alias,
    definition or declaration of it): else `Unpinned`, naming the line."""
    t = code(text)
    stmts = [(m.start(), ' '.join(t[m.start():m.end()].split())) for m in MOJO_IMPORT.finditer(t)]
    for ty, mod in mods.items():
        hits = [(off, st) for off, st in stmts
                if re.search(r'(?<![\w.])' + re.escape(ty) + r'(?!\w)', st)]
        ok = [off for off, st in hits
              if (f := re.match(r'from ([\w.]+) import \(?(.*?),?\s*\)?$', st)) and
              f.group(1) == mod and ty in [x.strip() for x in f.group(2).split(',')]]
        if len(hits) != 1 or len(ok) != 1:
            raise Unpinned(f'{where} does not re-export {ty} by one `from {mod} import {ty}` ('
                           + (', '.join(f'line {t.count(chr(10), 0, o) + 1}' for o, _ in hits)
                              or 'no import of it') + '; the pinned module\'s link to the pinned '
                           'type)')
        if (m := re.search(r'^[ \t]*(?:(?:struct|trait|def|fn|comptime|alias|var|let)[ \t]+' +
                           re.escape(ty) + r'\b|' + re.escape(ty) + r'[ \t]*=(?!=))', t, re.M)):
            raise Unpinned(f'{where}:{t.count(chr(10), 0, m.start()) + 1} binds {ty} again (the '
                           'pinned module\'s link to the pinned type)')


def pinned_file(lib: pathlib.Path, rel: str, digest: str, what: str) -> str:
    """The text of the pinned file `rel` under `lib` (`what` it is, for the reason), its bytes
    read once: `Unpinned` when it is missing, of a SHA-256 other than `digest`, or not UTF-8."""
    f = lib / rel
    if not f.is_file():
        raise Unpinned(f'{f} is missing ({what})')
    b = f.read_bytes()
    if (d := hashlib.sha256(b).hexdigest()) != digest:
        raise Unpinned(f'{f} has sha256 {d[:16]}, not the pinned {digest[:16]} ({what})')
    try:
        return b.decode()
    except UnicodeDecodeError:
        raise Unpinned(f'{f} is not UTF-8') from None


def constant_width(c: str) -> int | None:
    """The width in bytes of the dtype attribute `#kgen.dtype.constant<c>`: `bool` one byte,
    `si<N>`, `ui<N>`, `f<N>` and `bf<N>` N bits (a multiple of 8), `index` and `uindex` the
    targets' 64 bits; None for another (`f8e4m3fn`, a width the step does not read)."""
    if c == 'bool':
        return 1
    if c in ('index', 'uindex'):
        return 8
    m = re.fullmatch(r'(?:si|ui|f|bf)(\d+)', c)
    return int(m.group(1)) // 8 if m and int(m.group(1)) % 8 == 0 else None


def builtin_widths(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None
                   ) -> dict[str, int]:
    """The widths in bytes of the builtin DType's members, derived from the pinned files under
    `lib` (`pins`' entries of `PINNED_DTYPE`'s keys, else `PINNED_DTYPE`'s: the prelude's and
    dtype.mojo's path and digest; `pinned_file`): the prelude binds `DType` by one `from
    std.builtin.dtype import DType` and no other way (`reexports`) and has no `*` import;
    dtype.mojo defines `struct DType` once at the top level, and each member of its body, `comptime
    <name> = DType(mlir_value=__mlir_attr.`#kgen.dtype.constant<c> : !kgen.dtype`)` at the
    member indentation, gives `name` the width of `c` (`constant_width`). Raises `Unpinned` with
    no library, a file missing, of another digest or not UTF-8, the import not found, a `*`
    import, the struct not defined once, a member defined twice, or a name of `WIDTH` of no
    member or of another width than the one read by hand at the pinned file."""
    if lib is None:
        raise Unpinned('no library (--lib) to read the builtin DType from')
    pins = {**PINNED_DTYPE, **{k: v for k, v in (pins or {}).items() if k in PINNED_DTYPE}}
    texts = {k: pinned_file(lib, rel, digest, f'the pinned module {k}')
             for k, (rel, digest) in pins.items()}
    pre, dt = pins['std.prelude'][0], pins['std.builtin.dtype'][0]
    reexports(texts['std.prelude'], pre, {'DType': 'std.builtin.dtype'})
    if (m := re.search(r'^[ \t]*from[ \t]+[\w.]+[ \t]+import[ \t(]*\*', code(texts['std.prelude']),
                       re.M)):
        raise Unpinned(f'{pre}:{texts["std.prelude"].count(chr(10), 0, m.start()) + 1} has a `*` '
                       'import, which may bind DType again')
    raw = texts['std.builtin.dtype']
    t = code(raw)
    tops = [m.start() for m in re.finditer(r'^struct[ \t]+DType\b', t, re.M)]
    if len(tops) != 1:
        raise Unpinned(f'{dt} defines struct DType {len(tops)} times at the top level')
    h = tops[0] + len('struct DType')
    h = balanced(t, h, '(', ')') if t[h:h + 1] == '(' else h
    h = t.find('\n', h) + 1 if h > 0 and '\n' in t[h:] else len(t)
    end = next((h + m.start() for m in re.finditer(r'^\S', t[h:], re.M)), len(t))
    out, twice = {}, []
    for m in re.finditer(r'^    comptime[ \t]+([A-Za-z_]\w*)[ \t]*=[ \t]*DType[ \t]*\(', t[h:end],
                         re.M):
        j = h + m.end() - 1
        e = balanced(t, j, '(', ')')
        a = re.fullmatch(r'\(\s*mlir_value\s*=\s*__mlir_attr\.`#kgen\.dtype\.constant<(\w+)>\s*:'
                         r'\s*!kgen\.dtype`\s*\)', raw[j:e]) if e > 0 else None
        if a and (w := constant_width(a.group(1))) is not None:
            if m.group(1) in out:
                twice.append(m.group(1))
            out[m.group(1)] = w
    if twice:
        raise Unpinned(f'{dt}: struct DType defines {", ".join(twice)} twice')
    if (bad := [f'{n} ({out[n] if n in out else "no member"}, not {w})'
                for n, w in WIDTH.items() if out.get(n) != w]):
        raise Unpinned(f'{dt}: struct DType\'s members {", ".join(bad)} are not of the widths '
                       'the step read by hand at the pinned file')
    return out


def pinned_table(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None
                 ) -> dict[str, dict[str, tuple[str, ...]]]:
    """The reader's table (`PINNED`) derived from the pinned files under `lib` (`pins`, by
    default `PINNED_SRC`, `PINNED_FROM` and `PINNED_DIM`: each type's and each module's path and
    digest; a module or `Dim` that `pins` does not name keeps its default): each file's bytes read
    once, its SHA-256 checked, then each type's struct read (`overloads`) and each module's
    re-export of both types from their files' modules (`reexports`); `Dim`'s file by its digest
    only. Raises `Unpinned` with no library, a file missing, of another digest or not UTF-8, a
    definition not read whole, or a re-export not found."""
    if lib is None:
        raise Unpinned('no library (--lib) to read the pinned DeviceContext and DeviceBuffer from')
    pins = {**PINNED_SRC, **PINNED_FROM, **PINNED_DIM} if pins is None else {
        **PINNED_FROM, **PINNED_DIM, **{k: v for k, v in pins.items()
                                        if k not in PINNED_DTYPE and k not in PINNED_STD}}
    out = {}
    texts = {ty: pinned_file(lib, rel, digest, f'the pinned {ty}' if ty in PINNED_METHODS or
                             ty in PINNED_DIM else f'the pinned module {ty}')
             for ty, (rel, digest) in pins.items()}
    for ty in PINNED_METHODS:
        out[ty] = overloads(texts[ty], ty, PINNED_METHODS[ty], pins[ty][0])
    for m in PINNED_FROM:
        reexports(texts[m], pins[m][0], {ty: module_of(pins[ty][0]) for ty in PINNED_METHODS})
    return out


def std_names(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None
              ) -> dict[str, str]:
    """`STD` derived from the pinned files under `lib` (`pins`' entries of the prelude's and of
    `PINNED_STD`'s keys, else `PINNED_DTYPE`'s prelude and `PINNED_STD`'s: path and digest;
    `pinned_file`): the prelude binds each name of `STD_PRELUDE` by one `from <its module>
    import` listing it and no other way (`reexports`) and has no `*` import; std.math's
    __init__.mojo binds each name of `STD_IMPORTED` by one `from <its module> import` (`.math`)
    and no other way and has no `*` import; and the module of `STD_DEFINED` of each name
    (math.mojo, range.mojo) defines it at the top level, each such definition's run-time
    parameters by read (`std_reads`), and has no import of it and no `*` import. Raises
    `Unpinned` with no library, a file missing, of another digest or not UTF-8, or a binding or
    definition not found or not as written."""
    if lib is None:
        raise Unpinned('no library (--lib) to read the pinned standard library\'s names from')
    keys = {'std.prelude': PINNED_DTYPE['std.prelude'], **PINNED_STD}
    pins = {**keys, **{k: v for k, v in (pins or {}).items() if k in keys}}
    texts = {k: code(pinned_file(lib, rel, digest, f'the pinned module {k}'))
             for k, (rel, digest) in pins.items()}
    reexports(texts['std.prelude'], pins['std.prelude'][0], STD_PRELUDE)
    reexports(texts['std.math'], pins['std.math'][0], {n: m for n, (_, m) in STD_IMPORTED.items()})
    for k, names in (('std.prelude', list(STD_PRELUDE)), ('std.math', list(STD_IMPORTED)),
                     *((d, [n for n in STD_DEFINED if STD_DEFINED[n] == d])
                       for d in dict.fromkeys(STD_DEFINED.values()))):
        if (m := re.search(r'^[ \t]*from[ \t]+[\w.]+[ \t]+import[ \t(]*\*', texts[k], re.M)):
            raise Unpinned(f'{pins[k][0]}:{texts[k].count(chr(10), 0, m.start()) + 1} has a `*` '
                           f'import, which may bind {", ".join(names)} again')
    for n, d in STD_DEFINED.items():
        t, mm = texts[d], pins[d][0]
        if not re.search(r'^(?:def|fn)[ \t]+' + re.escape(n) + r'\b', t, re.M) or any(
                re.search(r'(?<![\w.])' + re.escape(n) + r'(?!\w)', t[m.start():m.end()])
                for m in MOJO_IMPORT.finditer(t)):
            raise Unpinned(f'{mm} does not define {n} at the top level, or imports it (the '
                           'pinned module\'s definition of it)')
        std_reads(t, mm, n)
    return dict(STD_READ)


def std_reads(t: str, where: str, name: str) -> None:
    """Raises `Unpinned` unless each top-level definition of `name` in the source `t` (code, at
    `where`) has a compile-time parameter list that closes, if any, then a run-time one that
    closes, each of whose parameters (but `/` and a lone `*`) is `[read] [*|**]name [: type] [=
    default]`: one under another convention (`out` included), or not of that form, is named."""
    for m in re.finditer(r'^(?:def|fn)[ \t]+' + re.escape(name) + r'\b', t, re.M):
        at, j = f'{where}:{t.count(chr(10), 0, m.start()) + 1}: {name}', m.end()
        j += len(t[j:]) - len(t[j:].lstrip())
        if t[j:j + 1] == '[':
            j = balanced(t, j, '[', ']')
            if j < 0:
                raise Unpinned(f'{at}: its compile-time parameter list does not close')
            j += len(t[j:]) - len(t[j:].lstrip())
        if t[j:j + 1] != '(' or (e := balanced(t, j, '(', ')')) < 0:
            raise Unpinned(f'{at}: no parameter list that closes')
        for p in split_top(t[j + 1:e - 1]):
            k = top_eq(p)
            q = CONVENTION.match((p[:k] if k >= 0 else p).strip())
            if p not in ('/', '*') and (not q or q.group(1) not in (None, 'read') or
                                        q.group(3) in CONVENTIONS + ('out',)):
                raise Unpinned(f'{at}: the parameter `{" ".join(p.split())}` is not read (the '
                               'pinned definition\'s convention)')


def use_pinned(table: dict[str, dict[str, tuple[str, ...]]],
               widths: dict[str, int] | None = None, std: dict[str, str] | None = None) -> None:
    """Makes `table` the reader's `PINNED`, `widths` its `BUILTIN` and `std` its `STD`; with no
    `widths` or no `std`, those of `WIDTH` and `STD_READ` for a table (a fixture's, the ones read
    by hand at the pinned files) and none for no table."""
    PINNED.clear()
    PINNED.update(table)
    BUILTIN.clear()
    BUILTIN.update(widths if widths is not None else WIDTH if table else {})
    STD.clear()
    STD.update(std if std is not None else STD_READ if table else {})


def load_pinned(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None) -> None:
    """`PINNED`, `BUILTIN` and `STD` emptied, then derived from the pinned files under `lib`
    (`pinned_table`, `builtin_widths`, `std_names`; raises `Unpinned`, leaving them empty)."""
    use_pinned({}, {}, {})
    use_pinned(pinned_table(lib, pins), builtin_widths(lib, pins), std_names(lib, pins))


# the names the layout and tensor reading recognizes, each read only where it is the pinned
# library's (modular 483e1348; `pinned_why`): the file the file's import of it reaches through
# the imports and re-exports (`Graph.origin`) and the SHA-256 of that file's bytes. `row_major`
# (layout.mojo:1002, :1052, :1108), `TileTensor` (tile_tensor.mojo:715, its `reshape` :2815
# among its methods), `Idx` (coord.mojo:14, its import from the standard library's
# std.utils.coord, a module of no file read); `LayoutTensor` and `Layout` (the layout package
# exports neither by that name) have none, so one imported is unresolved
PINNED_NAMES = {
    'row_major': ('max/kernels/src/layout/layout.mojo',
                  '19a546c4fd71159b1dc9944813186f498240ae821e5294c4b81b5c5eeae4459d'),
    'TileTensor': ('max/kernels/src/layout/tile_tensor.mojo',
                   '6648200ecfbaf660d2fab41777b29fd2150fbc303b9c72e930ad0eb57bf37dd3'),
    'Idx': ('max/kernels/src/layout/coord.mojo',
            'f105bab7e3d63284f6dfba11e69944f3a59f561e9cc611ae54e6e1202be1e332'),
}

# the `ref` parameters of the pinned methods whose definition only reads through them, an
# exception to the conventions `PINNED` derives (the step reads no method's body; read by hand
# at the pinned digest): DeviceBuffer's `unsafe_ptr` (device_buffer.mojo:439, `ref[origin] self`,
# whose body returns the handle's device pointer and writes nothing of the buffer's handle, its
# allocation and size)
REF_READS = {('DeviceBuffer', 'unsafe_ptr', 'self')}
# the calls the read files do not define that take every argument by read (a mutable binding
# passed to another such call is a write of unknown effect): the integer casts (`RANGE`),
# `ceildiv`, `print` and `range` (Mojo's standard library: `read` arguments, `std_names` reading
# ceildiv's and range's pinned definitions; each only where it is the pinned standard library's
# at the call, `std_name`)
READ_CALLS = set(RANGE) | {'ceildiv', 'print', 'range'}
# the pinned TileTensor's constructor of a DeviceBuffer (`PINNED_NAMES`' tile_tensor.mojo at its
# digest; read by hand): `__init__(out self, ref[Self.origin] device_buffer:
# DeviceBuffer[Self.dtype], var layout: Self.LayoutType)` at :1018, a `ref` parameter whose body
# reads only `device_buffer.unsafe_ptr()` (`REF_READS`), so its first argument is read
TENSOR_READ = 'max/kernels/src/layout/tile_tensor.mojo:1018, `ref[Self.origin] device_buffer`'
# the conventions under which a callee only reads its argument (Mojo's argument conventions,
# the manual's "Ownership" chapter: `read`, the default when none is written, an immutable
# reference; `borrowed`, its older name); any other (`mut`, `inout`, `owned`, `var`, `deinit`,
# `ref`) can change the caller's value or take it
READ_ONLY = ('', 'read', 'borrowed')
# a `with <type>(...) as <name>:` binding
WITH = re.compile(r'^[ \t]*with[ \t]+([A-Za-z_]\w*)[ \t]*(?:\[[^\]\n]*\])?[ \t]*\([^\n]*?\)[ \t]*as'
                  r'[ \t]+([A-Za-z_]\w*)[ \t]*(?::|$)', re.M)
KEYWORDS = {'if', 'elif', 'else', 'for', 'while', 'in', 'not', 'and', 'or', 'is', 'return',
            'comptime', 'alias', 'var', 'let', 'ref', 'mut', 'with', 'as', 'def', 'fn', 'assert',
            'raise', 'try', 'except', 'finally', 'pass', 'True', 'False', 'None', 'lambda'}


def pinned_param(ty: str, method: str, pos: int | None, kw: str | None) -> str | None:
    """The convention under which the pinned `ty.method` (`PINNED`) takes the argument at
    positional index `pos` (`self` is 0) or keyword `kw`: `read` when each overload with such a
    parameter takes it by read (or by a `ref` its definition only reads, `REF_READS`) and one
    overload has it; else the first other convention, as `<convention> <name> (:<line>)`; None
    for a method the table does not hold or a parameter no overload has. A positional argument
    past the positional parameters is the variadic one's; a keyword no named parameter has, the
    variadic keyword one's."""
    got = []
    for ov in PINNED.get(ty, {}).get(method, ()):
        ln, *toks = ov.split(' ')
        ps, conv = [], 'read'
        for q in toks:
            if q in CONVENTIONS:
                conv = q
                continue
            ps.append((conv, q))
            conv = 'read'
        p = None
        if kw is not None:
            p = next(((c, q) for c, q in ps if not q.startswith('*') and q.rstrip('=') == kw),
                     None) or next(((c, q) for c, q in ps if q.startswith('**')), None)
        else:
            k = 0
            for c, q in ps:
                if q.endswith('=') or q.startswith('**'):
                    continue
                if q.startswith('*') or k == pos:
                    p = (c, q)
                    break
                k += 1
        if p is None:
            continue
        conv, name = p[0], p[1].strip('*=')
        if conv != 'read' and (ty, method, name) not in REF_READS:
            return f'{conv} {name} (:{ln})'
        got.append('read')
    return 'read' if got else None


def assignments(stmt: str) -> list[tuple[int, int]]:
    """The assignment operators of statement `stmt` outside brackets: each one's index and
    length (`=`, or an augmented one as `+=` or `<<=`; not `==`, `!=`, `<=`, `>=` or `:=`)."""
    out, depth, j = [], 0, 0
    while j < len(stmt):
        c = stmt[j]
        depth += (c in '([{') - (c in ')]}')
        if c == '=' and depth == 0:
            if stmt[j + 1:j + 2] == '=':
                j += 2
                continue
            m = re.search(r'(<<|>>|\*\*|//|[-+*/%&|^@])?$', stmt[:j])
            op = m.group(1) or ''
            if not op and stmt[j - 1:j] in ('<', '>', '!', ':'):
                j += 1
                continue
            out.append((j - len(op), len(op) + 1))
        j += 1
    return out


def parsed_target(target: str) -> bool:
    """Whether the target of a statement's one assignment is one of the forms `Src` reads: a
    declaration of one name (`BIND`) or of names (`TUPLE`), a name (`ASSIGN`), or a name with
    fields and elements of no nested brackets (`WRITE`)."""
    x = target.rstrip()
    return bool(re.fullmatch(r'[ \t]*(?:comptime|alias|var|let)[ \t]+[A-Za-z_]\w*[ \t]*'
                             r'(?::[^=\n]*)?', x) or
                re.fullmatch(r'[ \t]*(?:comptime|alias|var|let)[ \t]+[A-Za-z_]\w*(?:[ \t]*,'
                             r'[ \t]*[A-Za-z_]\w*)+', x) or
                re.fullmatch(r'[ \t]*[A-Za-z_]\w*((?:[ \t]*\.[ \t]*\w+|\[[^\]\[\n]*\])*)'
                             r'[ \t]*(<<|>>|\*\*|//|[-+*/%&|^@])?', x))


def params(parts: list[str], infer: bool
           ) -> list[tuple[str, str | None, str, bool, str, str]]:
    """A parameter list's entries (`name`, its default or None, its type, whether a positional
    argument binds it, its convention or '', `*` for a variadic one, `**` for a variadic keyword
    one, else ''): `out` results dropped; before `//` (`infer`, a compile-time list), after a lone
    `*` or after a variadic one, keyword only; a variadic one bound by no single argument (the
    positional arguments past the positional parameters are its)."""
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
                        m.group(1) or '', m.group(2)))
            pos = pos and not m.group(2)
    return out


class Src:
    """A source file's code (`code`), its lines' indentation (None for a blank line or one that
    continues an open bracket), its declarations and assignments (`BIND`, `ASSIGN`, `FOR`; a
    keyword argument inside a call binds nothing) and its functions (`DEF`: the name, the
    offset, the first line, the header's last line, the body's last line and the parameters)."""

    def __init__(self, text: str, where: str):
        self.t, self.where, self.raw = code(text), where, text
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
        # the logical statements (`statement_view`): the line-anchored patterns below read a
        # statement after a `;` or a compound header's colon as one on a line of its own, and a
        # statement across lines inside brackets as one line
        self.ts = ts = statement_view(t, opened)
        self.decls, self.assigns, at = [], [], set()
        for m in BIND.finditer(ts):
            j, d = m.end(), 0
            while j < len(ts) and not (ts[j] == '\n' and d <= 0):
                d += (ts[j] in '([{') - (ts[j] in ')]}')
                j += 1
            if opened[m.start()] <= 0:
                self.decls.append((m.group(2), m.start(), ' '.join(ts[m.end():j].split()),
                                   (m.group(3) or '').strip(), m.group(1)))
            at.add(m.start())
        for m in TUPLE.finditer(ts):
            if opened[m.start()] <= 0:
                for n in re.split(r'[ \t]*,[ \t]*', m.group(2).strip()):
                    self.decls.append((n, m.start(), '', '', 'tuple'))
            at.add(m.start())
        for m in list(ASSIGN.finditer(ts)) + list(FOR.finditer(ts)):
            if m.start() not in at and opened[m.start()] <= 0:
                self.assigns.append((m.group(1), m.start()))
        self.fns, self._end = [], {}
        for m in DEF.finditer(ts):
            j = m.end() + len(t[m.end():]) - len(t[m.end():].lstrip())
            cp = []
            if t[j:j + 1] == '[':
                e = balanced(t, j, '[', ']')
                if e < 0:
                    continue
                cp, j = split_top(t[j + 1:e - 1]), e + len(t[e:]) - len(t[e:].lstrip())
            if t[j:j + 1] != '(' or (e := balanced(t, j, '(', ')')) < 0:
                continue
            hdr, ind, k = self.line(e), self.ind[self.line(m.start())] or 0, self.line(e) + 1
            while k < len(self.ind) and (self.ind[k] is None or self.ind[k] > ind):
                k += 1
            self.fns.append({'name': m.group(2), 'off': m.start(), 'first': self.line(m.start()),
                             'hdr': hdr, 'last': k - 1, 'cparams': params(cp, True),
                             'params': params(split_top(t[j + 1:e - 1]), False)})
        self.loops = []
        for m in LOOP.finditer(ts):
            ln = self.line(m.start())
            i, k = self.ind[ln] or 0, ln + 1
            while k < len(self.ind) and (self.ind[k] is None or self.ind[k] > i):
                k += 1
            self.loops.append((ln, k - 1))
        # the writes (name, offset, what) and the calls (offset, callee, arguments)
        self.writes = []
        for m in WRITE.finditer(ts):
            if opened[m.start()] <= 0:
                self.writes.append((m.group(1), m.start(), ' '.join(
                    ts[m.start():ts.find('\n', m.end()) if '\n' in ts[m.end():] else len(ts)]
                    .split())))
        for m in FOR_ALL.finditer(ts):
            for n in re.findall(r'[A-Za-z_]\w*', m.group(1)):
                self.writes.append((n, m.start(), f'a for target ({" ".join(m.group(0).split())})'))
        for rx, what in ((AS, 'an `as` target'), (WALRUS, 'a walrus'), (TRANSFER, 'a transfer')):
            for m in rx.finditer(t):
                for n in re.findall(r'[A-Za-z_]\w*', m.group(1)):
                    self.writes.append((n, m.start(), f'{what} (`{" ".join(m.group(0).split())}`)'))
        for m in REF_BIND.finditer(ts):
            j, d = m.end(), 0
            while j < len(ts) and not (ts[j] == '\n' and d <= 0):
                d += (ts[j] in '([{') - (ts[j] in ')]}')
                j += 1
            if opened[m.start()] <= 0:
                for n in dict.fromkeys(re.findall(r'(?<![\w.])[A-Za-z_]\w*', ts[m.end():j])):
                    if n not in KEYWORDS:
                        self.writes.append((n, m.start(), 'a reference to it (`' + ' '.join(
                            ts[m.start():j].split()) + '`, an alias the step does not follow)'))
        for m in CASE.finditer(ts):
            for n in dict.fromkeys(re.findall(r'(?<![\w.])[A-Za-z_]\w*', m.group(1))):
                if n not in KEYWORDS and n != '_':
                    self.writes.append((n, m.start(), 'a name a case pattern binds (`' + ' '.join(
                        m.group(0).split()) + '`, a binding the step does not read)'))
        # an assignment the patterns above do not read whole (a tuple target, a chained
        # assignment, a target of nested brackets, one after a compound statement's colon): a
        # write of each name of its targets
        for off, stmt in self.statements():
            eqs = assignments(stmt)
            if not eqs or (len(eqs) == 1 and parsed_target(stmt[:eqs[0][0]])):
                continue
            seen = set()
            for k, (j, n) in enumerate(eqs):
                lo = eqs[k - 1][0] + eqs[k - 1][1] if k else 0
                for m in re.finditer(r'(?<![\w.])[A-Za-z_]\w*', stmt[lo:j]):
                    if m.group(0) not in KEYWORDS and m.group(0) not in seen:
                        seen.add(m.group(0))
                        self.writes.append((m.group(0), off, 'an assignment the step does not '
                                            f'parse (`{" ".join(stmt.split())}`)'))
        self.withs = [(m.group(2), m.start(), m.group(1)) for m in WITH.finditer(ts)]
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
                                    split_top(t[j + 1:e - 1]), e))

    def statements(self) -> list[tuple[int, str]]:
        """Each logical statement of the code (a line of `statement_view`'s view): its offset and
        text, from a line's start to the next line break of the view."""
        out, j = [], 0
        for x in self.ts.split('\n'):
            if x.strip():
                out.append((j, x))
            j += len(x) + 1
        return out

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

    def callee_defs(self, name: str, off: int) -> list[tuple['Src', dict]]:
        """The definitions a call of the bare name `name` at offset `off` resolves to, each with
        the file it is in, by the scope rule where the call is written: none where a value
        binding, a parameter or a `with` of the name reaches the call (a function value the step
        does not follow); this file's `visible` ones where no import of a scope holding the call
        binds the name (`Graph.inner`); else those the resolver binds it to (`Graph.resolve`
        over the files read: one function, or each overload it does not tell apart), each found
        by its `def` line (`Graph.node_lines`) in the text of the file the resolver read it
        from, so a definition of the name in another file read with this one (a peer, one of
        the same base name among them) is never it; none for a name bound to no function the
        files read (a struct, a module of no file read, an alias, no binding) or a node whose
        definition is not found in its file."""
        if any(n == name and self.reaches(o, off) for n, o, *_ in self.decls) or \
                any(w == name and self.reaches(o, off) for w, o, _ in self.withs) or \
                any(p[0] == name for f in self.enclosing(off) for p in f['cparams'] + f['params']):
            return []
        g, ln = graph_of(self), self.line(off)
        if name not in g.inner(self.where, ln) and (vis := visible(self, off, name)):
            return [(self, f) for f in vis]
        kind, what = g.resolve(self.where, '', name, at=ln)
        out = []
        for node in [what] if kind == 'fn' else list(what) if kind == 'fns' else []:
            if (text := g.text(node[0])) is None:
                return []
            c = next((c for c in getattr(self, 'peers', [self]) if c.where == node[0] and
                      c.raw == text), None) or parsed(text, node[0])
            lines = g.node_lines(node)
            if not (fs := [f for f in c.fns if f['first'] + 1 in lines]):
                return []
            out += [(c, f) for f in fs]
        return out

    def unread_call(self, callee: str, off: int, name: str, pos: int, kw) -> str | None:
        """Why the argument `name` (the `pos`-th positional one, or keyword `kw`) of a call of
        the bare name `callee` at offset `off` that resolves to no definition the files read
        (`callee_defs`) may be written, or None where the pinned library's definition takes it
        by read: a call of `READ_CALLS` where `std_name` finds the pinned standard library's
        definition there; the pinned TileTensor's constructor of a DeviceBuffer (`pinned_why`:
        the binding at the call reaches the pinned tile_tensor.mojo, `PINNED_NAMES`), which
        takes its first argument, a name of the pinned DeviceBuffer (`type_of`), by read
        (`TENSOR_READ`)."""
        at = Env(self, off, {})
        if callee == 'TileTensor':
            if (why := pinned_why(at, callee)):
                return f'an argument of TileTensor, not the pinned library\'s there ({why})'
            if kw or pos or self.type_of(name, off) != 'DeviceBuffer':
                return ('an argument of the pinned TileTensor other than a DeviceBuffer passed '
                        'first, which its constructor of a DeviceBuffer takes by read '
                        f'({TENSOR_READ})')
            return None
        if callee in READ_CALLS and not (why := std_name(at, callee)):
            return None
        return (f'an argument of {callee}, which the files read do not define (its parameter\'s '
                'convention unknown' + (f'; not the pinned standard library\'s there: {why})'
                                        if callee in READ_CALLS else ')'))

    def pins(self, ty: str, at: int) -> bool:
        """Whether the name `ty` written at offset `at` is the pinned library's type there: the
        import that binds it at `at` by the scope rule (`Graph.binds`: the innermost scope's that
        imports it, a sibling function's none) imports it by that name from a module of
        `PINNED_FROM` (each pinned, its re-export read by `pinned_table`), and no value binding
        that reaches `at`, definition or parameter of the name and no `*` import that may bind
        it (`shadowed` with `imported`) competes with it."""
        if shadowed(Env(self, at, {}), ty, True):
            return False
        got = graph_of(self).binds(self.where, self.line(at))[0].get(ty)
        return isinstance(got, tuple) and got[0] in PINNED_FROM and got[1] == ty

    def type_of(self, name: str, at: int, seen: tuple = ()) -> str | None:
        """The pinned type (`PINNED`, a name this file `pins`) of the one binding of `name` that
        reaches offset `at`, or None: a declaration (`var x: T`, `var x = T(...)`, a DeviceBuffer
        `var x = r.enqueue_create_buffer[...](...)` of a pinned DeviceContext `r`), a parameter of
        an enclosing function declared `T` or `T[...]`, or a `with T(...) as x:`; a name bound
        more than once, or only assigned, has none."""
        fns = self.enclosing(at)
        ds = [(off, e, ty, kw) for n, off, e, ty, kw in self.decls
              if n == name and self.reaches(off, at)]
        ws = [(off, ty) for n, off, ty in self.withs if n == name and self.reaches(off, at)]
        ps = [p for f in fns for p in f['cparams'] + f['params'] if p[0] == name]
        lo, hi = (fns[0]['first'], fns[0]['last']) if fns else (0, len(self.ind))
        asg = [off for n, off in self.assigns if n == name and lo <= self.line(off) <= hi]
        if len(ds) + len(ws) + len(ps) != 1 or asg or (name, at) in seen:
            return None

        def named(ty: str, off: int) -> str | None:
            b = re.match(r'([A-Za-z_]\w*)\s*(?:\[.*\])?$', ty.strip(), re.S)
            return b.group(1) if b and b.group(1) in PINNED and self.pins(b.group(1), off) \
                else None
        if ws:
            return named(ws[0][1], ws[0][0])
        if ps:
            f = next(f for f in fns if any(p is ps[0] for p in f['cparams'] + f['params']))
            return named(ps[0][2], f['off']) if ps[0][4] in ('', 'read', 'mut', 'owned', 'var') \
                else None
        off, e, ty, kw = ds[0]
        if kw == 'tuple':
            return None
        if ty:
            return named(ty, off)
        if (c := re.match(r'([A-Za-z_]\w*)\s*(?:\[[^\]]*\])?\s*\(.*\)$', e, re.S)):
            return named(c.group(1), off)
        if (c := re.match(r'([A-Za-z_]\w*)\s*\.\s*enqueue_create_buffer\s*\[', e)) and \
                self.type_of(c.group(1), off, seen + ((name, at),)) == 'DeviceContext':
            return 'DeviceBuffer'
        return None

    def written(self, name: str, b0: int, at: int, mutable: bool,
                scope: tuple[int, int] | None = None) -> str | None:
        """The first write (`Src.writes`, a method call, a call's argument) of `name` that
        reaches the use at offset `at` from its binding at offset `b0`, or None: a write in the
        binding's scope (`reaches`, or the lines `scope` for a parameter) that comes after the
        binding and before the use, or that a loop holding the use and not the binding repeats;
        the call that holds the use is no write of it. A method call on the name is a write
        unless the binding is immutable (`mutable` False) or the name is of a pinned type
        (`type_of`) whose method's definition takes `self` by read (`pinned_param`). An argument
        of a call of `READ_CALLS` whose binding at the call is the pinned standard library's
        (`std_name`) is left unchanged, and one of the pinned TileTensor (`pinned_why`) as its
        constructor takes it (`unread_call`), no other file read for either; an argument `name`
        of a call of another bare name is left unchanged only where each definition the call
        resolves to (`callee_defs`: by the scope rule at the call, read from its own file, never
        another file's definition of that name) takes it, at that position or keyword, under a
        convention that only reads it (`READ_ONLY`), else it is a write; for a mutable binding,
        also an argument a definition binds to no parameter, an argument of a method `r.m`
        unless `r` is of a pinned type whose method `m` takes the argument at that position or
        keyword by read in each overload, and of a call that resolves to no definition the files
        read unless the pinned library's definition takes it by read (`unread_call`)."""
        lb, lu = self.line(b0), self.line(at)

        def reach(off: int) -> bool:
            ln = self.line(off)
            if (scope and not scope[0] <= ln <= scope[1]) or \
                    (not scope and not self.reaches(b0, off) and off != b0):
                return False
            return b0 < off < at or any(a <= ln <= z and a <= lu <= z and not a <= lb <= z
                                        for a, z in self.loops)
        out = [(off, f'{what}') for n, off, what in self.writes if n == name and off != b0]
        for n, off, m in self.methods:
            if n == name and mutable:
                ty = self.type_of(name, off)
                c = pinned_param(ty, m, 0, None) if ty else None
                if c != 'read':
                    out.append((off, f'a call of its method {m}' + (
                        f' (the pinned {ty}.{m} takes {c})' if c else
                        f' (no method of the pinned {ty} the step reads)' if ty else
                        ' (a receiver of no pinned type)')))
        for off, callee, args, end in self.called:
            if (not mutable and '.' in callee) or off <= at < end:
                continue
            for i, a in enumerate(args):
                kw = re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S)
                if (kw.group(2) if kw else a).strip() != name:
                    continue
                pos = sum(1 for b in args[:i] if not re.match(r'^[A-Za-z_]\w*\s*=(?!=)', b))
                if '.' in callee and mutable:
                    r, m = callee.rsplit('.', 1)
                    ty = self.type_of(r, off) if re.fullmatch(r'[A-Za-z_]\w*', r) else None
                    c = pinned_param(ty, m, None if kw else pos + 1, kw.group(1) if kw else None) \
                        if ty else None
                    if c != 'read':
                        out.append((off, f'an argument of {callee}' + (
                            f', whose pinned definition takes it as `{c}`' if c else
                            f', no method of the pinned {ty} the step reads at that parameter'
                            if ty else f', whose receiver {r} is of no pinned type (its '
                            'parameter\'s convention unknown)')))
                    continue
                if callee in READ_CALLS and not std_name(Env(self, off, {}), callee):
                    continue
                if callee == 'TileTensor' and not pinned_why(Env(self, off, {}), callee):
                    if mutable and (why := self.unread_call(callee, off, name, pos, kw)):
                        out.append((off, why))
                    continue
                if (fs := self.callee_defs(callee, off)):
                    for c, f in fs:
                        ps = f['cparams'] + f['params']
                        byp = [p for p in f['params'] if p[3]]
                        p = (next((p for p in ps if p[0] == kw.group(1) and not p[5]), None) or
                             next((p for p in f['params'] if p[5] == '**'), None)) if kw else \
                            byp[pos] if pos < len(byp) else \
                            next((p for p in f['params'] if p[5] == '*'), None)
                        if p is not None and p[4] not in READ_ONLY:
                            out.append((off, f'an argument of {callee} under its `{p[4]} '
                                             f'{p[0]}` parameter'))
                        elif p is None and mutable:
                            out.append((off, f'an argument of {callee} that its definition at '
                                             f'{c.where}:{f["first"] + 1} binds to no parameter '
                                             'the step reads'))
                elif mutable and (why := self.unread_call(callee, off, name, pos, kw)):
                    out.append((off, why))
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

    def sites(self, f: dict, key: tuple[str, int]) -> tuple[list, str | None]:
        """The calls of function `f` (defined in the file `key[0]`) in this file the step follows,
        and the first use of its name here that leaves its calls unread (None: none). Each use of
        the name is resolved where it is written, by the scope rule (`denotes`: the innermost
        function's definitions and imports, then the enclosing ones, then the module's, its
        imports and aliases): a call `name(...)` or `name[...](...)` that denotes `f` is followed
        (its offset, compile-time arguments and arguments), but one inside `f`'s own body (its
        calls of itself, which `by_name` reads); a use that denotes another definition (a
        function of this file or another, a struct, a module) is no call of `f` and is skipped; a
        use the step binds to no one definition leaves the calls unread, the site named; so does
        a use of `f` that is no call (a value, a call through it the step does not follow), a call
        whose brackets do not close, an import of the name under another (`import ... name as
        other`: an alias of it). A method call `x.name(...)` is skipped when the receiver is of a
        struct the step resolves (`receiver_struct`) whose method `name` is not `f`; any other
        qualified use `x.name` leaves the calls unread (the step does not resolve `x` to a
        definition, so the call could launch at other values). A name an import statement lists
        by itself (`MOJO_IMPORT`) is no use."""
        t, name, out = self.t, f['name'], []
        path, line = key[0], f['first'] + 1
        imported = [(m.start(), m.end()) for m in MOJO_IMPORT.finditer(self.ts)]
        for a, z in imported:
            if (m := re.search(r'(?<![\w.])' + re.escape(name) + r'\s+as\s+([A-Za-z_]\w*)',
                               t[a:z])):
                return [], f'{self.where}:{self.line(a) + 1}: {name} imported as {m.group(1)} ' \
                    '(a call through the alias the step does not follow)'
        for m in re.finditer(r'(?<!\w)' + re.escape(name) + r'(?!\w)', t):
            ln = self.line(m.start())
            head, where = t[self.starts[ln]:m.start()], f'{self.where}:{ln + 1}'
            if re.search(r'\b(?:def|fn)\s+$', head) or \
                    any(a <= m.start() < z for a, z in imported):
                continue
            if (q := re.search(r'([\w.]*)\s*\.\s*$', head)):
                s = receiver_struct(self, q.group(1), m.start())
                if s is not None and (s[0], s[1]) != (path, f['first']):
                    continue
                return [], f'{where}: a qualified reference {q.group(1)}.{name} (a call the ' \
                    'step does not resolve to a definition' + (
                        f'; the method of {s[2]} is {name} itself' if s else '') + ')'
            j = m.end() + len(t[m.end():]) - len(t[m.end():].lstrip())
            ca = []
            if t[j:j + 1] == '[':
                e = balanced(t, j, '[', ']')
                ca = split_top(t[j + 1:e - 1]) if e > 0 else []
                j = e + len(t[e:]) - len(t[e:].lstrip()) if e > 0 else -1
            if j < 0 or (t[j:j + 1] == '(' and balanced(t, j, '(', ')') < 0):
                return [], f'{where}: a call of {name} whose brackets do not close'
            try:
                hit = denotes(self, m.start(), name, name, path, line,
                              getattr(self, 'graph', None), True)
            except Unresolved as u:
                return [], f'{where}: a use of {name} the step binds to no one definition ({u})'
            if not hit:
                continue
            if t[j:j + 1] != '(':
                return [], f'{where}: {name} used as a value (a call through it the step does ' \
                    'not follow)'
            if self.where == path and f['first'] <= ln <= f['last']:
                continue
            out.append((m.start(), ca, split_top(t[j + 1:balanced(t, j, '(', ')') - 1])))
        return out, None

    def type_name(self, name: str, at: int) -> tuple[str, int] | None:
        """The type name of the one binding of `name` that reaches offset `at`, as written, with
        the binding's offset (where its type name is resolved), or None: a declaration `var x:
        T` or `var x = T(...)`, a parameter of an enclosing function declared `T` or `T[...]`
        (the `def`'s offset), a `with T(...) as x:`; a name bound more than once, or assigned in
        its function, has none (as `type_of` reads a binding)."""
        fns = self.enclosing(at)
        ds = [(off, e, ty, kw) for n, off, e, ty, kw in self.decls
              if n == name and self.reaches(off, at)]
        ws = [(off, ty) for n, off, ty in self.withs if n == name and self.reaches(off, at)]
        ps = [(f, p) for f in fns for p in f['cparams'] + f['params'] if p[0] == name]
        lo, hi = (fns[0]['first'], fns[0]['last']) if fns else (0, len(self.ind))
        asg = [off for n, off in self.assigns if n == name and lo <= self.line(off) <= hi]
        if len(ds) + len(ws) + len(ps) != 1 or asg:
            return None
        ty, off = (ws[0][1], ws[0][0]) if ws else (ps[0][1][2], ps[0][0]['off']) if ps and \
            ps[0][1][4] in ('', 'read', 'mut', 'owned', 'var') else (None, None) if ps else \
            (None, None) if ds[0][3] == 'tuple' else (ds[0][2], ds[0][0]) if ds[0][2] else \
            ((c.group(1) if (c := re.match(r'([A-Za-z_]\w*)\s*(?:\[[^\]]*\])?\s*\(.*\)$', ds[0][1],
                                             re.S)) else None), ds[0][0])
        b = re.match(r'([A-Za-z_]\w*)\s*(?:\[.*\])?$', ty.strip(), re.S) if ty else None
        return (b.group(1), off) if b else None

    def calls(self, name: str, within: dict | None = None
              ) -> list[tuple[int, list[str], list[str]]]:
        """The calls `name[...](...)` or `name(...)` of the code (not its definition, not a
        method call `x.name(...)`, not a call inside a function of that name; with `within`, a
        function of that name, only the calls inside its body): the offset, the compile-time
        arguments and the arguments."""
        out, t = [], self.t
        inside = [f for f in self.fns if f['name'] == name]
        for m in re.finditer(r'(?<![\w.])' + re.escape(name) + r'\s*(?=[\[(])', t):
            ln = self.line(m.start())
            if re.search(r'\b(?:def|fn)\s+$', t[self.starts[ln]:m.start()]) or \
                    (any(f['first'] <= ln <= f['last'] for f in inside) if within is None else
                     not within['first'] <= ln <= within['last']):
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


# the mark `bind` puts before the name of a cast to a parameter's declared integer type (`typed`):
# the cast is the one the binding of that name at the parameter's declaration resolves to, which
# `one` reads there (the pinned standard library's, else the parameter is unresolved) before it
# gives the argument, so `value` reads the marked cast as the pinned one and looks up no binding
# of its name at the caller's place; no expression read from a source holds it outside a string,
# where `value` stops at the quote
CAST = '$'


def typed(expr: str, ty: str, mark: str = '') -> str:
    """`expr` cast to `ty`, the cast's name after `mark` (`CAST` for a parameter's declared type
    at its call, `bind`), when `ty` is an integer type (`RANGE`), else `expr`."""
    return f'{mark}{ty}({expr})' if ty in RANGE else expr


def bind(f: dict, ca: list[str], args: list[str], src: Src, off: int, cast: bool = True) -> dict:
    """What the call at offset `off` of `src` with compile-time arguments `ca` and arguments
    `args` binds of function `f`'s parameters: each name to its argument (cast to the parameter's
    integer type, `typed`, the cast marked `CAST`: the declaration's type, which `one` reads at
    the declaration, not the caller's binding of that name; no cast where `cast` is false) with
    the caller's file and offset; `@` the call's place."""
    got = {'@': f'{src.where}:{src.line(off) + 1}'}
    for ps, given in ((f['cparams'], ca), (f['params'], args)):
        pos, k = [p for p in ps if p[3]], 0
        for a in given:
            kw = re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S)
            if kw:
                ty = next((p[2] for p in ps if p[0] == kw.group(1)), '') if cast else ''
                got[kw.group(1)] = (typed(kw.group(2), ty, CAST), src, off)
            elif k < len(pos):
                got[pos[k][0]] = (typed(a, pos[k][2] if cast else '', CAST), src, off)
                k += 1
    return got


def by_name(s: Src, f: dict) -> dict[str, str]:
    """The parameters of function `f` (of `s`) that a call of `f` inside its own body (`Src.calls`
    within it) does not pass on by its own name, each with the place of the first such call: a
    parameter passed by its name alone (positionally at its place or as `name=name`) that there
    denotes `f`'s parameter, with no write to it before the call (`one`) and of no mutating
    convention, is the same value in the inner call as in the outer one, so the launches the
    inner call reaches read it at the value the outer call binds; any other parameter (passed
    another value, left to its default, or of a mutating convention) is in the result."""
    out, key, mark = {}, (s.where, f['off']), '\0outer'
    for off, ca, args in s.calls(f['name'], f):
        got = bind(f, ca, args, s, off, False)
        for pn, _, _, _, conv, _ in f['cparams'] + f['params']:
            ok = pn in got and got[pn][0].strip() == pn and conv not in MUTATING
            if ok:
                try:
                    ok = one(Env(s, off, {key: {'@': '', pn: (mark, s, off)}}), pn)[0] == mark
                except Unresolved:
                    ok = False
            if not ok:
                out.setdefault(pn, f'{s.where}:{s.line(off) + 1}')
    return out


def one(env: Env, name: str) -> tuple[str, Env]:
    """The one expression `name` is bound to at `env`, with the point it is evaluated at, else
    `Unresolved`: the declarations that reach the use (`Src.reaches`; a declared integer type
    casts the value, `typed`), each assignment of the name in the outermost function that holds
    the use (or the module's, for a use outside functions) and each parameter of that name of a
    function that holds it are its bindings; a name with none, or with more than one, is
    unresolved, as is one only assigned; a parameter is bound by the call `env.ctx` names
    (`NeedCall` when it names none), to its argument at the caller or else its default, but one
    that the function's call of itself passes another value of (the binding's `!`, `by_name`) is
    unresolved."""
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
        w = s.written(name, b0, at, ds[0][2] == 'var')
    else:
        f, p = ps[0]
        w = s.written(name, f['off'], at, p[4] in MUTATING, (f['first'], f['last']))
    if w:
        raise Unresolved(f'{name} (written after the binding that reaches its use, at {w}: the '
                         'step does not follow writes)')
    if ds:
        return ds[0][1], Env(s, ds[0][0], env.ctx)
    f, (pn, default, ty, pos, _, _) = ps[0]
    if ty in RANGE and (why := std_name(Env(s, f['off'], env.ctx), ty)):
        raise Unresolved(f'{name} (a parameter of {f["name"]} declared {ty}, not the pinned '
                         f'standard library\'s there: {why})')
    key = (s.where, f['off'])
    if key not in env.ctx:
        raise NeedCall(f'{name} (a parameter of {f["name"]} in {s.where}: the argument of the '
                       'call that reaches the launch)', key, f)
    b = env.ctx[key]
    if pn in b.get('!', {}):
        raise Unresolved(f'{name} (a parameter of {f["name"]} in {s.where}: at {b["!"][pn]}: '
                         f'{f["name"]} calls itself with another value of it (a recursion the '
                         'step follows only for a parameter passed on by its own name))')
    if pn in b:
        e, cs, coff = b[pn]
        return e, Env(cs, coff, env.ctx)
    if default is not None:
        return typed(default, ty), Env(s, f['off'], env.ctx)
    raise Unresolved(f'{name} (a parameter of {f["name"]} that its call at {b["@"]} does not '
                     'pass)')


def bound(env: Env, name: str, scoped: bool = False) -> bool:
    """Whether a binding of `name` reaches `env` (a declaration, an assignment or a parameter, as
    `one` counts them) or an import statement of its file names it (with `scoped`, an import that
    binds it at `env` by the scope rule, `Graph.binds`: the innermost scope's that imports it, a
    branch suite's for a use outside the suite, two of different targets, an `import` of a module
    of that first name; a sibling function's binds nothing there)."""
    s, at = env.src, env.at
    fns = s.enclosing(at)
    lo, hi = (fns[0]['first'], fns[0]['last']) if fns else (0, len(s.ind))
    if any(n == name and s.reaches(off, at) for n, off, *_ in s.decls) or \
            any(n == name and lo <= s.line(off) <= hi for n, off in s.assigns) or \
            any(p[0] == name for f in fns for p in f['cparams'] + f['params']):
        return True
    if scoped:
        names, mods, _ = graph_of(s).binds(s.where, s.line(at))
        return name in names or any(k.split('.')[0] == name for k in mods)
    return any(re.search(r'(?<![\w.])' + re.escape(name) + r'(?!\w)', s.ts[m.start():m.end()])
               for m in MOJO_IMPORT.finditer(s.ts))


def kernel_at(s: Src, i: int, expr: str, seen: tuple = (),
              graph: Graph | None = None) -> tuple[str, str, int]:
    """What the kernel expression `expr` of the launch at offset `i` of `s` names, with the offset
    the name is read at: `('name', f, off)` for `f` or `f[...]`, a name bound by the nearest
    `comptime` or `alias` of it before `i` that reaches it followed in turn (a launcher binds one
    name, as `kernel`, in each branch before its launch; `off` the binding's offset), unless an
    import binds the name in a scope nearer `i` (`Graph.import_level` against the declaration's
    `Graph.level_of`: the import is read, the alias not followed; `graph` the resolver,
    `graph_of`'s by default); `Unresolved`, named, for such a declaration and an import of the
    name in one scope (two bindings); `('qualified', 'a.f', off)` for a dotted name `a.f` or
    `a.f[...]`; `('other', expr, off)` for any other expression (a call, an index, a
    parenthesized one)."""
    e = expr.strip()
    m = re.match(r'([A-Za-z_]\w*(?:\s*\.\s*[A-Za-z_]\w*)*)\s*', e)
    rest = e[m.end():] if m else e
    if not m or (rest and not (rest[0] == '[' and balanced(rest, 0, '[', ']') == len(rest))):
        return 'other', ' '.join(e.split()), i
    n = re.sub(r'\s', '', m.group(1))
    if '.' in n:
        return 'qualified', n, i
    bs = [(off, e) for nm, off, e, _, kw in s.decls if nm == n and kw in ('comptime', 'alias') and
          off < i and s.reaches(off, i)]
    g = graph or graph_of(s)
    if bs and (imp := g.import_level(s.where, n, s.line(i))) is not None:
        lv = {off: g.level_of(s.where, s.line(off)) for off, _ in bs}
        if (same := [off for off, _ in bs if lv[off] == imp]):
            raise Unresolved(f'the kernel name `{n}` read at {s.where}:{s.line(i) + 1} is bound '
                             f'by a declaration at {s.where}:{s.line(same[0]) + 1} and by an '
                             'import in the same scope (two bindings: the step does not tell '
                             'which the launch reads)')
        bs = [(off, e) for off, e in bs if lv[off] > imp]
    if bs and n not in seen:
        off, e = max(bs)
        return kernel_at(s, off, e, seen + (n,), g)
    return 'name', n, i


def imports_name(s: Src, name: str) -> bool:
    """Whether an import statement of `s` lists `name` by itself (`from m import name`, not
    `name as other`)."""
    for m in MOJO_IMPORT.finditer(s.ts):
        st = ' '.join(s.ts[m.start():m.end()].split())
        f = re.match(r'from ([\w.]+) import \(?(.*?)\)?$', st)
        if f and name in [x.strip() for x in f.group(2).split(',')]:
            return True
    return False


def valued(s: Src, at: int, name: str) -> str | None:
    """What binds `name` as a value at offset `at` of `s`, or None: a declaration that reaches it
    (a `comptime` or `alias` `kernel_at` did not follow to a name, a `var`, a `let`) in a scope no
    shallower than the innermost one whose import binds the name there (`Graph.level_of`,
    `Graph.import_level`: an import nearer the use hides it), an assignment in the function that
    holds it, a parameter of a function that holds it."""
    fns = s.enclosing(at)
    lo, hi = (fns[0]['first'], fns[0]['last']) if fns else (0, len(s.ind))
    g = graph_of(s)
    imp = g.import_level(s.where, name, s.line(at))
    if (d := next((d for d in s.decls if d[0] == name and s.reaches(d[1], at) and (
            imp is None or g.level_of(s.where, s.line(d[1])) >= imp)), None)):
        return f'a value {d[4]} {name} binds at {s.where}:{s.line(d[1]) + 1}'
    if (a := next((off for n, off in s.assigns if n == name and lo <= s.line(off) <= hi), None)):
        return f'a value {name} is assigned at {s.where}:{s.line(a) + 1}'
    if (f := next((f for f in fns for q in f['cparams'] + f['params'] if q[0] == name), None)):
        return f'a parameter of {f["name"]} ({s.where}:{f["first"] + 1})'
    return None


def star_or_alias(s: Src, name: str) -> str | None:
    """For a name `s` neither defines nor imports by itself: the import that may bind it, or None
    (no import binds it: Mojo's prelude does, no definition of a file read). An import of
    another name `as name` binds an alias of it; `from m import *` may bind any name."""
    for m in MOJO_IMPORT.finditer(s.ts):
        st = ' '.join(s.ts[m.start():m.end()].split())
        if re.search(r'\bas\s+' + re.escape(name) + r'(?!\w)', st):
            return f'an alias `{st}` binds ({s.where}:{s.line(m.start()) + 1})'
        if re.search(r'\bimport\s+\*', st):
            return f'a name `{st}` may bind ({s.where}:{s.line(m.start()) + 1})'
    return None


def visible(c: Src, off: int | None, fn: str) -> list[dict]:
    """The definitions of `fn` a name read at offset `off` of `c` sees in `c` itself, as Mojo's
    scopes resolve a name: those in the innermost function that holds `off` and defines one
    directly, else the file's top-level ones (none: the name is bound elsewhere, an import)."""
    own = [f for f in c.fns if f['name'] == fn]
    for g in reversed(c.enclosing(off) if off is not None else []):
        inner = [f for f in own if (c.enclosing(f['off']) or [None])[-1] is g]
        if inner:
            return inner
    return [f for f in own if c.ind[f['first']] == 0]


def receiver_struct(c: Src, x: str, at: int) -> tuple[str, int, str] | None:
    """The method `x.name` at offset `at` of `c` (its file, its `def` line, 0-based, and its
    qualified name), as the receiver's struct defines it, when the step resolves the receiver's
    type, else None: `self` in a method of a struct (the innermost struct whose body holds the
    method, `Graph.types`, the method one of its own, `S.m` in `Graph.nodes`), or a name whose
    one binding that reaches `at` gives its type (`Src.type_name`), resolved where the binding
    is (`Graph.resolve` at its line: the scope rule) to a struct of a file the graph reads,
    which defines one method of that name (a struct with none, or with overloads of it, gives
    None)."""
    g, name = graph_of(c), c.t[at:at + len(re.match(r'\w*', c.t[at:]).group(0))]
    if x == 'self':
        fns = c.enclosing(at)
        g.text(c.where)
        hold = [ty for ty in g.types.get(c.where, []) if fns and ty[1] < fns[-1]['first'] < ty[3]]
        st = max(hold, key=lambda ty: ty[1]) if hold else None
        if st is None or not any(d[0] == f'{st[0]}.{fns[-1]["name"]}' and d[1] == fns[-1]['first']
                                 for d in g.nodes.get(c.where, [])):
            return None
        path, sname = c.where, st[0]
    else:
        if not re.fullmatch(r'[A-Za-z_]\w*', x) or not (b := c.type_name(x, at)):
            return None
        kind, what = g.resolve(c.where, '', b[0], at=c.line(b[1]))
        if kind != 'struct':
            return None
        path, sname = what
    g.text(path)
    ms = [d for d in g.nodes.get(path, []) if d[0] == f'{sname}.{name}']
    return (path, ms[0][1], f'{path}:{sname}.{name}') if len(ms) == 1 else None


# why `Graph.resolve` binds a launched name to no definition, by its kind
NO_BINDING = {'outside': 'an import of a module of which no file is read',
              'overloaded': 'two or more definitions where it is bound, none of them told apart '
              'by the launch',
              'other': 'no definition, declaration or import of it the step reads (a name of '
              'the prelude, which it does not read), or a `*` import of a module it reads no '
              'file of',
              'method': 'a member of a value or of no module or struct the step reads',
              'alias': 'a top-level `comptime`, `alias` or `var` of it the step does not read to '
              'one name: bound with an unread value (a call, an expression, `(k)`, none), bound '
              'twice, beside an import, or in a cycle',
              'twice': 'two or more imports of it in one scope, of different targets, or one '
              'beside a `*` import, in that scope or one inside it, of a module that may bind it '
              '(`Graph.star_beside`)',
              'branch': 'an import in a branch suite (`if`, `else`, `for`, `while`, `with`, '
              '`try` and the like) read outside the suite: a binding that may or may not have '
              'happened'}


def denotes(s: Src, at: int, n: str, fn: str, path: str, line: int,
            graph: Graph | None = None, call: bool = False) -> bool:
    """Whether the launched name `n` (a name or a dotted name), read at offset `at` of `s`, names
    the definition of `fn` at line `line` (1-based) of the file `path`. A bare name that `s` defines
    (`visible`: the innermost function's definitions, else the top-level ones) and no import of a
    function holding the launch binds (`Graph.inner`) denotes it only in `path` itself, when `n` is
    `fn` and that is one definition, at `line`. Any other name is bound through the imports that
    bind names at the launch's line, those of the innermost scope that imports the name
    (`Graph.binds`), and the re-exports (`Graph.resolve` over `graph`, the files read with their
    digests checked, `Checked`; without it over the files read with `s`, `peers`): `from b import
    k`, `from b import k as other`, `import b` (`as c`, dotted) then `b.k`, a package's
    `__init__.mojo`, `.b` relative to the file's package, `from b import *`, each followed through
    the `from` imports of the module's file (a re-export, `k as other` included), and through a
    module's top-level value alias (`comptime other = k`, `alias other = a.k`: `Graph.member`). It
    denotes the definition when that gives a definition at `path`, line `line`; a definition
    elsewhere, a struct or a module is another one; `Unresolved`, named, when it gives two or more
    overloads one of which is at `line`, or no definition and the name may be `fn`'s (`NO_BINDING`:
    an import of a module of no file read, overloads not told apart, a top-level alias not read to
    one name, two imports of the name in one scope of different targets or one beside a `*` import
    of a module that may bind it (`Graph.star_beside`, both named), a `*` import of an unread
    module, and any name bound to no definition: a dotted one, a member of a value or an
    attribute of a module that binds no such name, whatever its last name, and a bare one no file
    the step reads defines or declares and no import binds, a name of the prelude, which it does
    not read, among them). A bare name a `comptime`, `alias` or `var` declares where the launch
    sees it (`Graph.declared_at`: at the top level or in a function holding the launch) and that
    `kernel_at` did not follow to another name is bound with an unread value (`comptime picked =
    (k)`, `comptime picked: T`): `Unresolved`, named. With `call`, `n` is a called name, not a
    launched one (`Src.sites`), and the reasons say so."""
    where = f'{s.where}:{s.line(at) + 1}'
    use = f'the call at {where} names `{n}`' if call else \
        f'the launch at {where} names its kernel `{n}`'
    g = graph or graph_of(s)
    if '.' not in n and (d := g.declared_at(s.where, n, s.line(at))) is not None:
        raise Unresolved(f'{use}, which a `comptime`, `alias` or `var` at {s.where}:{d + 1} '
                         'declares with a value the step does not read to a definition (bound '
                         f'with an unread value), so it may be {fn}')
    if '.' not in n and n not in g.inner(s.where, s.line(at)) and (cands := visible(s, at, n)):
        if s.where != path or n != fn:
            return False
        at_line = [f for f in cands if f['first'] + 1 == line]
        if at_line and len(cands) > 1:
            raise Unresolved(f'the {"call" if call else "launch"} of {fn} at {where} names one '
                             f'of {len(cands)} definitions of {fn} in {path} (lines '
                             f'{", ".join(str(f["first"] + 1) for f in cands)}): the step does not '
                             'tell which an overloaded name denotes')
        return bool(at_line)
    last, first = n.rsplit('.', 1)[-1], n.split('.')[0]
    # a dotted name whose first name a value, a definition or a `with` binds where it is read
    # is a member of that, never a path through an import of an outer scope
    kind, what = ('method', None) if '.' in n and (
        valued(s, at, first) or visible(s, at, first) or
        any(w == first and s.reaches(o, at) for w, o, _ in s.withs)) else \
        g.resolve(s.where, '', n, at=s.line(at))
    nodes = [what] if kind == 'fn' else list(what) if kind == 'fns' else []
    hit = [x for x in nodes if x[0] == path and line in g.node_lines(x)]
    if kind == 'fns' and hit:
        raise Unresolved(f'{use}, which binds to {len(nodes)} overloads, one of them the '
                         f'definition of {fn} at {path}:{line}: the step does not tell which an '
                         'overloaded name denotes')
    if kind in ('fn', 'fns'):
        return bool(hit)
    if kind in ('outside', 'overloaded', 'alias', 'twice', 'branch', 'other', 'method'):
        both = g.star_beside(s.where, first, s.line(at)) if kind == 'twice' else None
        raise Unresolved(f'{use}, which the step binds to no definition '
                         f'({NO_BINDING[kind]}{": " + both if both else ""}), so it may be {fn}')
    return False


LAUNCH = re.compile(r'\benqueue_function\w*\s*\[')


def launches(s: Src, fn: str, defn: tuple[str, int] | None = None,
             graph: Graph | None = None) -> list[tuple[int, str]]:
    """The `enqueue_function` calls of `s` whose kernel is the function `fn`, each one's offset
    and argument list (the text inside the parentheses). With `defn` (a path and a 1-based line)
    each launch whose kernel expression (`kernel_at`) names a definition is bound to it through
    the file's scopes, imports and re-exports (`denotes`, `graph` its resolver), whatever name it
    is launched by, and only one that denotes the definition there is listed. Without it, one that
    names `fn`. `Unresolved` for a launch whose kernel may be `fn` and that the step does not bind
    to a definition, named: an expression that is no name (a call, an index), a name a value or
    parameter binds; with `defn`, a name `denotes` binds to no definition and that may be `fn`'s;
    without it, a qualified name whose last name is `fn` (`ops.fn`) or a name other than `fn`
    that the file does not define and no import of it lists by itself (an alias of an import `k
    as other`, a name of a `*` import: the step cannot tell it is not `fn`), a qualified name
    with another last name and a name the file defines or imports by itself being another
    definition."""
    t, out = s.t, []
    for m in LAUNCH.finditer(t):
        b = m.end() - 1
        e = balanced(t, b, '[', ']')
        if e < 0:
            continue
        k = split_top(t[b + 1:e - 1])
        p = e + len(t[e:]) - len(t[e:].lstrip())
        if not k or p >= len(t) or t[p] != '(':
            continue
        kind, n, off = kernel_at(s, m.start(), k[0], (), graph)
        where = f'{s.where}:{s.line(m.start()) + 1}'
        if kind == 'other' or (kind == 'qualified' and n.rsplit('.', 1)[1] == fn and
                               defn is None):
            raise Unresolved(f'the launch at {where} names its kernel `{n}`, which the step does '
                             f'not resolve to a definition and which may be {fn}')
        if kind == 'name' and ((v := valued(s, off, n)) or (defn is None and n != fn and not (
                imports_name(s, n) or any(f['name'] == n for f in s.fns)) and
                (v := star_or_alias(s, n)))):
            raise Unresolved(f'the launch at {where} names its kernel `{n}`, {v} the step does '
                             f'not follow, so it may be {fn}')
        if defn is None and (kind == 'qualified' or n != fn):
            continue
        if defn is not None and not denotes(s, off, n, fn, *defn, graph):
            continue
        q = balanced(t, p, '(', ')')
        if q > 0:
            out.append((m.start(), ' '.join(t[p + 1:q - 1].split())))
    return out


def shadowed(at: Env, name: str, imported: bool = False) -> str | None:
    """Why the builtin name `name` (`DType`, a dtype of `WIDTH`; with `imported`, a name of
    `PINNED_NAMES` an import of the file may bind, `pinned_name`) is not the builtin at `at`, or
    None: a binding of it reaches `at` (`bound`: a declaration, an assignment or a parameter of a
    function that holds it, or an import that binds it at `at` by the scope rule, `import ... as
    name` included, a sibling function's none, `scoped`; with `imported`, a binding but an
    import), or the file defines a struct, trait or function of the name, or names a
    compile-time or run-time parameter `name:` anywhere (a struct's parameter included), or has a
    `*` import (`from m import *`) that may bind it (`star_binds`)."""
    s = at.src
    if (bound(at, name, True) and not imported) or (imported and valued(s, at.at, name)):
        return f'a binding or an import of {name} reaches its use in {s.where}'
    if (why := star_binds(s, name)):
        return why
    if (m := re.search(r'^[ \t]*(?:struct|trait|def|fn)[ \t]+' + re.escape(name) + r'\b', s.t,
                       re.M)) or (m := re.search(r'[\[(,][ \t\n]*' + re.escape(name) +
                                              r'[ \t]*:(?!=)', s.t)):
        return f'{s.where}:{s.line(m.start()) + 1} defines or binds {name}'
    return None


def std_name(at: Env, name: str) -> str | None:
    """Why the name `name` (of `STD_PRELUDE` or `STD_IMPORTED`) at `at` is not the pinned
    standard library's, or None: none read (`STD` empty: no pinned files read); for a name of the
    prelude, a binding of it in a scope that reaches `at`, an import that binds it there (a
    sibling function's none), a definition or parameter of it in the file, or a `*` import that
    may bind it (`shadowed`); for an imported
    one, a value binding, definition or parameter of it or a `*` import that may bind it
    (`shadowed` with `imported`), or the import that binds it at `at` by the scope rule
    (`Graph.binds`: the innermost scope's that imports it, a sibling function's none) not one
    `from <its module> import <name>` (none, two of different targets in that scope, another
    module, an `as` alias): the pinned module (`std_names`) is what that import reaches."""
    if name not in STD:
        return (f'the pinned standard library\'s {name} is not read: no pinned prelude, std.math '
                'and range.mojo read')
    s = at.src
    if not STD[name]:
        return shadowed(at, name)
    if (why := shadowed(at, name, True)):
        return why
    got = graph_of(s).binds(s.where, s.line(at.at))[0].get(name, '')
    if got == (STD[name], name):
        return None
    return (f'the import that binds {name} at its use in {s.where} is ' + (
        'none (no import of it in a scope that holds the use)' if got == '' else
        'one of two of different targets in one scope' if got is None else
        'a branch suite\'s, read outside the suite' if got == 'branch' else
        f'`from {got[0]} import {got[1]}`') + f', not `from {STD[name]} import {name}`')


def pinned_why(at: Env, name: str) -> str | None:
    """Why the name `name` the reader recognizes (`PINNED_NAMES`, `LayoutTensor`, `Layout`) is
    not the pinned library's at `at`, or None when it is: no binding but an import, no
    definition, parameter or `*` import of it in the file (`shadowed`), and an import of it by the
    file reaches the pinned file of `PINNED_NAMES` at its digest (`Graph.origin` over the resolver
    of the files read, `Src.graph`, through the imports that bind names at `at`, `Graph.binds`;
    two of different targets in one scope: not; the digest order.tsv records, the witness
    step's `Checked`, else that of the text read). A name no import of the file names is not: the
    step sees no binding of it."""
    s = at.src
    if (why := shadowed(at, name, True)):
        return f'not the pinned library\'s there: {why}'
    if not (imports_name(s, name) or star_or_alias(s, name)):
        return (f'no import of it in {s.where}: the step sees no binding of it, so it does not '
                'read it as the pinned library\'s')
    g = graph_of(s)
    got, pin = g.origin(s.where, name, at=s.line(at.at)), PINNED_NAMES.get(name)
    # the digest order.tsv records where the resolver reads through it (`Checked`'s `reads`)
    recs = getattr(g.files, 'reads', None)
    d = (recs.get(got[0]) if recs is not None else sha(g.text(got[0]) or '')) \
        if isinstance(got, tuple) else None
    if pin is None or got != (pin[0], name) or d != pin[1]:
        return (f'the import in {s.where} binds '
                f'{":".join(got) if isinstance(got, tuple) else got}'
                f'{" at digest " + d[:16] if d else ""}, not the pinned '
                f'{pin[0] + " at " + pin[1][:16] if pin else "definition, of which "}'
                f'{"" if pin else "there is none"}')
    return None


def dim_pinned(at: Env) -> str | None:
    """Why the name `Dim` at `at` is not the pinned library's `Dim` (`PINNED_DIM`), or None: a
    value binding, definition, parameter or `*` import of it competes (`shadowed` with
    `imported`), or the import that binds it at `at` by the scope rule (`Graph.binds`: the
    innermost scope's that imports it, a sibling function's none) is not `from max.gpu.host
    import Dim` (`DIM_FROM`, the pinned module that re-exports the pinned file's): none, two of
    different targets in one scope, a branch suite's, another module's, an `as` alias."""
    s = at.src
    if (why := shadowed(at, 'Dim', True)):
        return why
    got = graph_of(s).binds(s.where, s.line(at.at))[0].get('Dim', '')
    if got == (DIM_FROM, 'Dim'):
        return None
    return ('the import that binds Dim at its use in ' + s.where + ' is ' + (
        'none (no import of it in a scope that holds the use)' if got == '' else
        'one of two of different targets in one scope' if got is None else
        'a branch suite\'s, read outside the suite' if got == 'branch' else
        f'one of {got[0]}\'s {got[1]}') + f', not of {DIM_FROM}\'s Dim')


# the files `Src.callee_defs` reads a callee's definition from, each parsed once (by its path and
# text)
PARSED: dict[tuple[str, str], Src] = {}


def parsed(text: str, where: str) -> Src:
    """`Src(text, where)`, parsed once for each path and text (`PARSED`)."""
    if (where, text) not in PARSED:
        PARSED[(where, text)] = Src(text, where)
    return PARSED[(where, text)]


def graph_of(s: Src) -> Graph:
    """The resolver of the files the step read for `s` (`Src.graph`), else one over the files
    of its peers' text only."""
    return getattr(s, 'graph', None) or Graph(pathlib.Path('/nonexistent'), files={
        c.where: c.raw for c in getattr(s, 'peers', [s])})


def star_binds(s: Src, name: str) -> str | None:
    """Why a `*` import of the file of `s` may bind `name`, or None: one of a module of no file
    the step reads (`graph_of`; any statement `from m import *`, one after a `;` included), or of
    a file that defines, imports or re-exports it (`Graph.origin` not `other`) or whose own `*`
    imports may, transitively."""
    ms = [m for m in MOJO_IMPORT.finditer(s.ts)
          if re.search(r'\bimport\s+\(?\s*\*', s.ts[m.start():m.end()])]
    if not ms:
        return None
    g, why = graph_of(s), (f'{s.where}:{s.line(ms[0].start()) + 1} has a `*` import, which may '
                           f'bind {name}')
    todo, seen = [(s.where, re.search(r'from\s+([\w.]+)', s.ts[m.start():m.end()]))
                  for m in ms], set()
    while todo:
        p, m = todo.pop()
        f = g.module(m.group(1), p) if m else None
        if f is None or g.origin(f, name) != 'other':
            return why
        if f not in seen:
            seen.add(f)
            todo += [(f, re.match(r'([\w.]+)', mod)) for mod in g.binds(f)[2]]
    return None
