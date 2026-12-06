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
import typing

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
# order.tsv's call graph: the resolver of the imports and re-exports over the files read, and a
# statement read whole
from sweep_graph import (  # noqa: E402
    COMPILED, COMPILING, CONTINUED, Graph, LAUNCH, LAUNCHING, MAX_ROOT, invocation,
    statement_view)
# a file's SHA-256, the pinned files' digests compared with it
from sweep_proofs import sha  # noqa: E402
# an integer literal, as the implicit calls' reading reads one, and an `Int` expression
from sweep_implicit import INT_LITERAL, int_kind, tokens  # noqa: E402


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
    a comment is read as code (a launch spelled in a docstring is no launch). A backquoted name
    on one line (an MLIR one, ``__mlir_attr.`#lit.struct<...>` ``) is blanked the same way, so a
    `#` or a bracket inside it is neither a comment nor a bracket."""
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
        elif c == '`' and (j := text.find('`', i + 1)) > 0 and '\n' not in text[i:j]:
            out.append('`' + ' ' * (j - i - 1) + '`')
            i = j + 1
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


def one_call(text: str, i: int) -> bool:
    """Whether `text` from the `[` or the `(` at `text[i]` is the rest of one call and nothing
    after it: the square brackets balanced (`balanced`) when there are any, then `(` and its
    arguments balanced, then only white space, as in `r.m[T](n)` and `T(n)`, and not
    `r.m[T](n)[0]`, `r.m[T](n).f()`, `r.m[T](n)(2)` or `T(i) < T(j)`."""
    j = balanced(text, i, '[', ']') if text[i:i + 1] == '[' else i
    a = re.match(r'\s*\(', text[j:]) if j >= 0 else None
    return a is not None and balanced(text, j + a.end() - 1, '(', ')') == len(text.rstrip())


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


def arg_use(text: str, name: str) -> str | None:
    """How a call's argument `text` (its value, without a keyword's `k=`) names the variable
    `name`: 'whole' for the name itself, alone or in grouping parentheses (`(n)`, `((n))`; not a
    tuple `(n,)`); 'unparsed' for an argument whose brackets do not balance, each closing the
    kind it opens, and that holds `name` as a word; 'expr' for any other expression that holds
    `name` as a whole name (`n.x`, `n[0]`, `f(n)`, `n if c else m`, `n + 1`; not an attribute
    `x.n` or a keyword `n=` of a call in it); None for an argument that does not name it."""
    v, stack = text.strip(), []
    for c in v:
        if c in '([{':
            stack.append(')]}'['([{'.index(c)])
        elif c in ')]}' and (not stack or stack.pop() != c):
            stack.append('')
            break
    word = re.compile(r'(?<![\w.])' + re.escape(name) + r'(?!\w)')
    if stack:
        return 'unparsed' if word.search(v) else None
    while v[:1] == '(' and balanced(v, 0, '(', ')') == len(v) and \
            len(split_top(v[1:-1])) == 1 and not v[1:-1].rstrip().endswith(','):
        v = v[1:-1].strip()
    if v == name:
        return 'whole'
    return 'expr' if any(not re.match(r'\s*=(?!=)', v[m.end():]) for m in word.finditer(v)) \
        else None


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
# a `for` statement over a call of `range` with one target (`Src.type_of`)
FOR_RANGE = re.compile(r'[ \t]*(?:comptime[ \t]+|@parameter[ \t]+)?for[ \t]+([A-Za-z_]\w*)[ \t]+in'
                       r'[ \t]+range[ \t]*\(')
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
# a callee `CALL` reads (a bare or dotted name, spaces removed); any other is an expression
NAMED = re.compile(r'[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*')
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
MOJO_ROOT = MAX_ROOT + '/'
# the files of the pinned library that define the three types, by their path in the library
# (`--lib`) and the SHA-256 of their bytes: the conventions of their methods are read from them at
# each run (`pinned_table`), never copied. Both modules of `PINNED_FROM` re-export each type from
# its file's module (`reexports`); HostBuffer is the type the pinned DeviceContext's
# `enqueue_create_host_buffer` returns (`CREATES`)
DISPATCH = 'max/mojo/max/_driver/max_license/device_context_dispatch/'
PINNED_SRC = {
    'DeviceContext': (DISPATCH + 'device_context.mojo',
                      '33f64f79d18d3ccce388d70f93c9a4cf731c3fbeadc2b5ad85ab9434f21b78f4'),
    'DeviceBuffer': (DISPATCH + 'device_buffer.mojo',
                     '3a21cd43912457d915693c1cfbf1f90ef3bedd5438483441b262387fe82a4829'),
    'HostBuffer': (DISPATCH + 'host_buffer.mojo',
                   'a193748dd464b7f7a856d53cdf07bb9a3ca3d85466173624138d7e1faaaa9ca2'),
}
# the pinned DeviceContext's methods that create a value of a pinned type, and that type (read by
# hand at the pinned digest: `enqueue_create_buffer` declared `-> DeviceBuffer[dtype]` at
# device_context.mojo:1581-1583, `enqueue_create_host_buffer` `-> HostBuffer[dtype]` at
# :1633-1635, each one overload): `Src.type_of` reads `var x = r.<method>[...](...)` of a pinned
# DeviceContext `r` as that type
CREATES = {'enqueue_create_buffer': 'DeviceBuffer', 'enqueue_create_host_buffer': 'HostBuffer'}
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
# `seed` and `rand`, which it does not bind either, through an import from std.random
# (std/random/__init__.mojo binds both by `from .random import (...)` at :27, rand :28, seed :35,
# from std/random/random.mojo, whose top-level definitions of seed at :39 and :53 and of rand at
# :208 and :238 take no parameter but by read and none `raises`: pinned calls for how a call
# completes, never values the geometry reading evaluates, no `READ_CALLS`); and `range`, a call
# that only reads its arguments (`READ_CALLS`, never a value the reader evaluates), which the
# prelude binds by `from std.builtin.range import range` at :93 and
# std/builtin/range.mojo defines by its six top-level overloads, `(end: T)` :461, `(start: T,
# end: T)` :498, `(start: T, end: T, step: T)` :535 and the same three of `Scalar[dtype]` at :612,
# :651 and :692, each run-time parameter by read (`STD_DEFINED`: the pinned module that defines
# each name at the top level, each overload's parameters by read); the std.math and std.random
# files and range.mojo by their path in the library (`--lib`) and the SHA-256 of their bytes,
# read at each run (`std_names`)
# the floating-point casts the prelude binds by the same `from std.simd import (...)` (BFloat16
# :99, Float16 :107, Float32 :108, Float64 :109): pinned calls for how a call completes
# (`sweep_complete.pinned_call`), never values the geometry reading evaluates (no `RANGE`); each
# `Scalar[DType.<float>]` in the pinned simd.mojo (:218, :220, :222, :224; `PINNED_INT`'s digest),
# so a call's result is a value of the pinned SIMD, whose operators `sweep_implicit.forms` reads
# on it (`FLOAT_KINDS`)
FLOATS = ('BFloat16', 'Float16', 'Float32', 'Float64')
STD_PRELUDE = {**{n: 'std.simd' for n in (*RANGE, *FLOATS)}, 'print': 'std.io.io',
               'range': 'std.builtin.range'}
STD_IMPORTED = {'ceildiv': ('std.math', '.math'), 'seed': ('std.random', '.random'),
                'rand': ('std.random', '.random')}
STD_DEFINED = {'ceildiv': 'std.math.math', 'range': 'std.builtin.range',
               'seed': 'std.random.random', 'rand': 'std.random.random'}
PINNED_STD = {
    'std.math': ('Mojo/stdlib/std/math/__init__.mojo',
                 '7d3d00fa3391850ac252d819a24795a0c7ea60eab281af03920aee5cf7efb418'),
    'std.math.math': ('Mojo/stdlib/std/math/math.mojo',
                      '1fd6d3df50b7fb50217923d9ba23a2e9fee08ab01513488bbee74264ac067c61'),
    'std.builtin.range': ('Mojo/stdlib/std/builtin/range.mojo',
                          '722a28fe396d9e62741d9047c2be9056b5227c62fbe17a64bfad0199c8cd9563'),
    'std.random': ('Mojo/stdlib/std/random/__init__.mojo',
                   'a1513459a3b5cf3b43a6dc21145bc3e69530f8cc06602ec80ba85f9cee4d4b22'),
    'std.random.random': ('Mojo/stdlib/std/random/random.mojo',
                          '9101b2712c15fc78f4fdc38a2d287bfcc17a9cc9b48cf5f18aec93e284b5236b'),
}
# the pinned test runner (Mojo/stdlib/std/testing/suite.mojo at modular 483e1348, `TestSuite`
# :411), whose discovery and run the call graph reads as running each selected `test_` function
# (`Graph.entry_sets`), checked by `pin_check`; no file of `pinned_files`, since the reader reads
# no launch by its meaning, so the import closure follows its imports as any file's
PINNED_SUITE = {'TestSuite': ('Mojo/stdlib/std/testing/suite.mojo',
                              '5414d4ae4fa4af72b7e8d07122de43c087a7b5042e4faed3bf038db14d8c55f7')}
# the names of `STD_PRELUDE` and `STD_IMPORTED` the reader reads as the pinned standard
# library's, each to the module a use's import of it must name ('' for a name of the prelude):
# derived at each run from the pinned files (`std_names`, `load_pinned`); empty until then (no
# cast, `ceildiv`, `print` or `range` read)
STD: dict[str, str] = {}
# the pinned files the table was read from (`load_pinned`: each path in the library and the
# SHA-256 checked there, a fixture's own pins included), the digest `pin_check` asks of the file a
# pinned name's binding resolves to; empty until then (each table's own digest asked)
PINNED_AT: dict[str, str] = {}
# `STD` as `std_names` derives it from the pinned files (a fixture's, `use_pinned`)
STD_READ = {**{n: '' for n in STD_PRELUDE}, **{n: m for n, (m, _) in STD_IMPORTED.items()}}
# the methods the step reads a call of on a receiver of each type (a method of no list, or a
# receiver of another type, is a call whose conventions the step does not know): DeviceContext's
# allocations, copies, fills, launches and `synchronize`; DeviceBuffer's length, view, pointer,
# context, copies, fill and map, and the two that consume the buffer (`take_ptr`, `take_handle`:
# their `var` and `deinit` `self` make a call a write, named); HostBuffer's element read and
# write (`x[i]`, `x[i] = v`), length, pointer and span (host_buffer.mojo:211, :229, :245, :265,
# :281 at the pinned digest)
PINNED_METHODS = {
    'DeviceContext': ('enqueue_create_buffer', 'enqueue_create_host_buffer', 'enqueue_copy',
                      'enqueue_memset', 'enqueue_function', 'synchronize'),
    'DeviceBuffer': ('__len__', 'create_sub_buffer', 'unsafe_ptr', 'context', 'take_ptr',
                     'enqueue_copy_to', 'enqueue_copy_from', 'enqueue_fill', 'take_handle',
                     'map_to_host'),
    'HostBuffer': ('__getitem__', '__setitem__', '__len__', 'unsafe_ptr', 'as_span'),
}
# the pinned standard library's `Int` (modular 483e1348), the type of an `Int`-typed binding, an
# integer literal's declaration and a `for` target over the pinned `range` (`Src.type_of`): the
# files that tie it to its methods, by their path in the library (`--lib`) and the SHA-256 of
# their bytes, read at each run (`int_table`). The prelude binds `Int` by its `from std.simd
# import (...)` (:110, `std_names`); simd.mojo defines `comptime Int = Scalar[DType.int]` at :110,
# `comptime Scalar = SIMD[...]` of length 1 at :105 and `struct SIMD` at :548, whose operators the
# table reads (`INT_METHODS`); int_literal.mojo declares `@__nonmaterializable(Int)` on `struct
# IntLiteral` at :18-19, so an integer literal a run-time declaration binds is an `Int`
PINNED_INT = {
    'std.simd': ('Mojo/stdlib/std/simd.mojo',
                 '406149e6209e3926b66b5213c21dbaca27734cddb8fa66660634730b073970c9'),
    'std.builtin.int_literal': ('Mojo/stdlib/std/builtin/int_literal.mojo',
                                '77b42d48b6b53ec94e4a10de484e3fb56cfaba183a3159842e800efb269c8962'),
}
# the methods of the pinned SIMD the step reads an implicit call of on an `Int` receiver
# (`sweep_implicit.forms`: an operator, a comparison, a truth value), each taking `rhs: Self`
# where it has an operand: `__add__` :1229, `__sub__` :1245, `__mul__` :1261, `__truediv__` :1277,
# `__floordiv__` :1293, `__mod__` :1321, `__neg__` :1475, `__and__` :1485, `__xor__` :1507,
# `__or__` :1529, `__lshift__` :1551, `__rshift__` :1569, `__eq__` :1608, `__ne__` :1623,
# `__gt__` :1636, `__ge__` :1652, `__lt__` :1668, `__le__` :1684, the reflected ones of
# `INT_REFLECTED` (:1978-2143), `__bool__` :2199
INT_METHODS = ('__add__', '__sub__', '__mul__', '__truediv__', '__floordiv__', '__mod__',
               '__neg__', '__and__', '__xor__', '__or__', '__lshift__', '__rshift__', '__eq__',
               '__ne__', '__gt__', '__ge__', '__lt__', '__le__', '__radd__', '__rsub__',
               '__rmul__', '__rfloordiv__', '__rmod__', '__rand__', '__rxor__', '__ror__',
               '__rlshift__', '__rrshift__', '__bool__')
# the methods of `INT_METHODS` whose every definition in the pinned SIMD declares its result
# `-> Self` (`int_table` refuses the file otherwise; :1229, :1245, :1261, :1293, :1321, :1475,
# :1485, :1507, :1529, :1551, :1569), so an operation of an `Int` value under one is an `Int`
# (`sweep_implicit.int_kind`: the result type of an `Int` expression)
INT_SELF = ('__add__', '__sub__', '__mul__', '__floordiv__', '__mod__', '__neg__', '__and__',
            '__xor__', '__or__', '__lshift__', '__rshift__')
# the reflected methods of `INT_SELF`'s binary operators, each one definition in the pinned SIMD
# taking `Self` (by its line), every definition's result `-> Self` (`int_table` refuses the file
# otherwise):
# `__radd__` :1978, `__rsub__` :1991, `__rmul__` :2004, `__rfloordiv__` :2017, `__rmod__` :2047,
# `__rand__` :2073, `__rxor__` :2091, `__ror__` :2109, `__rlshift__` :2127, `__rrshift__` :2143.
# The form an integer literal on the left of an `Int` value takes (`2 * x`: `IntLiteral.__mul__`
# takes only an `IntLiteral`, int_literal.mojo :183, so the call is `x.__rmul__(2)`, the literal
# materialized as `Int`; `sweep_implicit.forms`), an `Int`
INT_REFLECTED = ('__radd__', '__rsub__', '__rmul__', '__rfloordiv__', '__rmod__', '__rand__',
                 '__rxor__', '__ror__', '__rlshift__', '__rrshift__')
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
    `struct <struct>` (its header's brackets across lines included), as `PINNED` writes it: its
    overloads in the file's order, each the line of its `def` and its run-time parameters (an
    `out` one, a result, dropped; `/` dropped; after a lone `*` or a variadic one, keyword only).
    Raises `Unpinned` when the struct is not defined once or its header's brackets do not close,
    a method is not defined in it, a definition of one is not at the struct's member
    indentation (a nested function or a branch the step does not tell from a method), its brackets
    do not close, its first parameter is not `self`, or a parameter is not `[convention] [*|**]name
    [: type] [= default]`."""
    s = Src(text, where)
    t = s.t
    heads = list(re.finditer(r'^struct[ \t]+' + re.escape(struct) + r'\b', t, re.M))
    if len(heads) != 1:
        raise Unpinned(f'{where} defines struct {struct} {len(heads)} times at the top level')
    h = heads[0].end()
    for o, c in (('[', ']'), ('(', ')')):
        h += len(t[h:]) - len(t[h:].lstrip(' \t'))
        if t[h:h + 1] == o and (h := balanced(t, h, o, c)) < 0:
            raise Unpinned(f'{where}: the header of struct {struct} does not close')
    lo = s.line(h)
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
                                        if k not in PINNED_DTYPE and k not in PINNED_STD and
                                        k not in PINNED_INT}}
    out = {}
    texts = {ty: pinned_file(lib, rel, digest, f'the pinned {ty}' if ty in PINNED_METHODS or
                             ty in PINNED_DIM else f'the pinned module {ty}')
             for ty, (rel, digest) in pins.items()}
    for ty in PINNED_METHODS:
        out[ty] = overloads(texts[ty], ty, PINNED_METHODS[ty], pins[ty][0])
    launching(texts['DeviceContext'], pins['DeviceContext'][0])
    for m in PINNED_FROM:
        reexports(texts[m], pins[m][0], {ty: module_of(pins[ty][0]) for ty in PINNED_METHODS})
    return out


def std_names(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None
              ) -> dict[str, str]:
    """`STD` derived from the pinned files under `lib` (`pins`' entries of the prelude's and of
    `PINNED_STD`'s keys, else `PINNED_DTYPE`'s prelude and `PINNED_STD`'s: path and digest;
    `pinned_file`): the prelude binds each name of `STD_PRELUDE` by one `from <its module>
    import` listing it and no other way (`reexports`) and has no `*` import; the package of
    `STD_IMPORTED` of each name (std.math's, std.random's __init__.mojo) binds it by one `from
    <its module> import` (`.math`, `.random`) and no other way and has no `*` import; and the
    module of `STD_DEFINED` of each name (math.mojo, range.mojo, random.mojo) defines it at the
    top level, each such definition's run-time parameters by read (`std_reads`), and has no
    import of it and no `*` import. Raises
    `Unpinned` with no library, a file missing, of another digest or not UTF-8, or a binding or
    definition not found or not as written."""
    if lib is None:
        raise Unpinned('no library (--lib) to read the pinned standard library\'s names from')
    keys = {'std.prelude': PINNED_DTYPE['std.prelude'], **PINNED_STD}
    pins = {**keys, **{k: v for k, v in (pins or {}).items() if k in keys}}
    texts = {k: code(pinned_file(lib, rel, digest, f'the pinned module {k}'))
             for k, (rel, digest) in pins.items()}
    reexports(texts['std.prelude'], pins['std.prelude'][0], STD_PRELUDE)
    packages = {p: {n: m for n, (q, m) in STD_IMPORTED.items() if q == p}
                for p, _ in STD_IMPORTED.values()}
    for p, mods in packages.items():
        reexports(texts[p], pins[p][0], mods)
    for k, names in (('std.prelude', list(STD_PRELUDE)),
                     *((p, list(mods)) for p, mods in packages.items()),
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


def int_table(lib: pathlib.Path | None, pins: dict[str, tuple[str, str]] | None = None
              ) -> dict[str, dict[str, tuple[str, ...]]]:
    """The reader's table of `Int` (`PINNED['Int']`): the methods `INT_METHODS` of the pinned
    `struct SIMD` (`overloads`), derived from the files of `PINNED_INT` under `lib` (`pins`' entries
    of its keys, else its own: path and digest; `pinned_file`), which tie `Int` to them: simd.mojo
    defines `Int` once at the top level, by `comptime Int = Scalar[DType.int]`, and `Scalar` once,
    by `comptime Scalar = SIMD[_, length=<the length 1>]`; int_literal.mojo declares
    `@__nonmaterializable(Int)` on its one top-level `struct IntLiteral`; each definition of a
    method of `INT_SELF` or `INT_REFLECTED` is one line ending `-> Self:`. (The prelude's binding of
    `Int` from std.simd is `std_names`' check.) Raises `Unpinned` with no library, a file missing,
    of another digest or not UTF-8, a definition not found or not as written, or a method not read
    whole."""
    if lib is None:
        raise Unpinned('no library (--lib) to read the pinned Int from')
    pins = {**PINNED_INT, **{k: v for k, v in (pins or {}).items() if k in PINNED_INT}}
    raw = {k: pinned_file(lib, rel, digest, f'the pinned module {k}')
           for k, (rel, digest) in pins.items()}
    simd, lit = pins['std.simd'][0], pins['std.builtin.int_literal'][0]
    for name, form in (('Int', r'Scalar\[DType\.int\][ \t]*$'),
                       ('Scalar', r'SIMD\[\s*_\s*,\s*length\s*=\s*__mlir_attr\[`#lit\.struct<'
                                  r'\{_mlir_value = 1\}> : `\s*,\s*SIMDLength\s*\]\s*\]')):
        tops = list(re.finditer(r'^(?:comptime|alias|var|struct|trait|def|fn)[ \t]+' + name +
                                r'\b', code(raw['std.simd']), re.M))
        if len(tops) != 1 or not re.match(r'comptime[ \t]+' + name + r'[ \t]*=[ \t]*' + form,
                                          raw['std.simd'][tops[0].start():], re.M):
            raise Unpinned(f'{simd} does not define {name} once, as the reader read it at the '
                           'pinned file (the pinned Int\'s link to SIMD)')
    if len(re.findall(r'^@__nonmaterializable\(Int\)[ \t]*\nstruct[ \t]+IntLiteral\b',
                      code(raw['std.builtin.int_literal']), re.M)) != 1:
        raise Unpinned(f'{lit} does not declare struct IntLiteral once, nonmaterializable as Int '
                       '(an integer literal\'s declaration of type Int)')
    table = overloads(raw['std.simd'], 'SIMD', INT_METHODS, simd)
    lines = code(raw['std.simd']).split('\n')
    for m in INT_SELF + INT_REFLECTED:
        for o in table.get(m, ()):
            ln = int(o.split(' ', 1)[0])
            if not re.search(r'\)[ \t]*->[ \t]*Self[ \t]*:[ \t]*$', lines[ln - 1]):
                raise Unpinned(f'{simd}:{ln}: SIMD.{m} does not declare `-> Self` on its line '
                               '(an Int operation\'s result type)')
    return {'Int': table}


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
    (`pinned_table` and `int_table`, `builtin_widths`, `std_names`; raises `Unpinned`, leaving
    them empty), and `PINNED_AT` the files and digests read."""
    use_pinned({}, {}, {})
    PINNED_AT.clear()
    table = pinned_table(lib, pins)
    widths, std = builtin_widths(lib, pins), std_names(lib, pins)
    use_pinned({**table, **int_table(lib, pins)}, widths, std)
    PINNED_AT.update({rel: d for rel, d in {**PINNED_SRC, **PINNED_FROM, **PINNED_DIM,
                                            **PINNED_DTYPE, **PINNED_STD, **PINNED_INT,
                                            **(pins or {})}.values()})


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
# allocation and size), and HostBuffer's `as_span` (host_buffer.mojo:281, `ref[origin] self`,
# whose body builds a span of the buffer's pointer and length and writes nothing of the buffer)
REF_READS = {('DeviceBuffer', 'unsafe_ptr', 'self'), ('HostBuffer', 'as_span', 'self')}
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


def callee_expr(t: str, j: int) -> int | None:
    """The offset where the callee of the argument list opening at `t[j]` (a `(`) starts, or
    None when that `(` opens no argument list (a group, a tuple, a keyword's operand: `if (c)`,
    `return (n)`): the expression before it (spaces between allowed), a name, a bracketed group
    (a call's or a subscript's arguments, a parenthesized expression, a lambda in it), and the
    dotted names and brackets before those, back to the first character no such expression
    holds."""
    i = j - 1
    while i >= 0 and t[i] in ' \t':
        i -= 1
    if i < 0 or not (t[i] in ')]' or t[i].isalnum() or t[i] == '_'):
        return None
    start = None
    while i >= 0:
        if t[i] in ')]':
            d, k = 0, i
            while k >= 0:
                d += (t[k] in ')]') - (t[k] in '([')
                if d == 0:
                    break
                k -= 1
            if k < 0:
                return None
            start, i = k, k - 1
        elif t[i].isalnum() or t[i] == '_':
            k = i
            while k >= 0 and (t[k].isalnum() or t[k] == '_'):
                k -= 1
            if t[k + 1:i + 1] in KEYWORDS:
                break
            start, i = k + 1, k
        else:
            break
        k = i
        while k >= 0 and t[k] in ' \t':
            k -= 1
        if k >= 0 and t[k] == '.':
            i = k - 1
            while i >= 0 and t[i] in ' \t':
                i -= 1
        elif k >= 0 and (t[k] in ')]' or t[k].isalnum() or t[k] == '_') and t[start] in '([':
            i = k
        else:
            break
    return start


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


def lit_decl(b) -> bool:
    """Whether the binding `b` (`nearest_binding`) is a `comptime` or `alias` declaration of an
    integer literal (`INT_LITERAL`) with no type written: an `IntLiteral` (`Src.type_of`'s `range`
    argument, sweep_complete.py's `operand_kinds`' `lit`)."""
    return b.kind == 'decl' and b.what[4] in ('comptime', 'alias') and not b.what[3] and \
        bool(INT_LITERAL.fullmatch((b.what[2] or '').strip()))


class Src:
    """A source file's code (`code`), its lines' indentation (None for a blank line or one that
    continues an open bracket), its declarations and assignments (`BIND`, `ASSIGN`, `FOR`; a
    keyword argument inside a call binds nothing) and its functions (`DEF`: the name, the
    offset, the first line, the header's last line, the body's last line, the body's extent as
    character offsets, `body` (after the signature's colon) to `end` (exclusive), and the
    parameters). Every scope test of the resolvers is by offsets (`enclosing`, `reaches`,
    `within`, `written`'s scope, the loops), so a one-line body (`def f(n: Int) raises: g(n)`)
    or a one-line suite (`if c: var n = 2`) is a scope of its own."""

    def __init__(self, text: str, where: str):
        self.t, self.where, self.raw = code(text), where, text
        t = self.t
        self.starts = [0] + [m.end() for m in re.finditer('\n', t)]
        self.ind, depth, joined = [], 0, False
        for s in t.split('\n'):
            # a line inside brackets or after a backslash continuation continues the one before
            self.ind.append(None if not s.strip() or depth > 0 or joined
                            else len(s) - len(s.lstrip()))
            depth = max(0, depth + sum(map(s.count, '([{')) - sum(map(s.count, ')]}')))
            joined = bool(CONTINUED.search(s + '\n'))
        opened, depth = [], 0
        for c in t:
            opened.append(depth)
            depth += (c in '([{') - (c in ')]}')
        # the logical statements (`statement_view`): the line-anchored patterns below read a
        # statement after a `;` or a compound header's colon as one on a line of its own, and a
        # statement across lines inside brackets as one line
        self.ts = ts = statement_view(t, opened)
        self.opened = opened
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
            # the body: after the signature's colon (the first `:` outside brackets after the
            # parameters), to the start of the first line after it at the `def`'s indent or less
            body = next((c + 1 for c in range(e, len(t)) if t[c] == ':' and opened[c] <= 0 and
                         t[c + 1:c + 2] != '='), self.starts[hdr + 1] if hdr + 1 < len(
                             self.starts) else len(t))
            self.fns.append({'name': m.group(2), 'off': m.start(), 'first': self.line(m.start()),
                             'hdr': hdr, 'last': k - 1, 'body': body, 'end': self.stop(k),
                             'cparams': params(cp, True),
                             'params': params(split_top(t[j + 1:e - 1]), False)})
        # each loop's extent (offsets: its header to the end of its body, `block`)
        self.loops = [(m.start(), self.block(m.start(), False)) for m in LOOP.finditer(ts)]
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
        # the names a statement binds other than a declaration, an assignment, a `with ... as`
        # (`withs`) and an import (name, offset, what), as `nearest_binding` reads them: each name
        # of a `for` target, of an `as` target of a statement that is no import (`except ... as`,
        # a `with` the pattern above does not read), of a walrus and of a case pattern
        imps = [(m.start(), m.end()) for m in MOJO_IMPORT.finditer(ts)]
        withs = {(n, self.line(o)) for n, o, _ in self.withs}
        self.targets = []
        for m in FOR_ALL.finditer(ts):
            for n in dict.fromkeys(re.findall(r'(?<![\w.])[A-Za-z_]\w*', m.group(1))):
                if n not in KEYWORDS:
                    self.targets.append((n, m.start(), 'a `for` target'))
        for m in AS.finditer(t):
            if not any(a <= m.start() < z for a, z in imps):
                for n in re.findall(r'[A-Za-z_]\w*', m.group(1)):
                    if (n, self.line(m.start())) not in withs:
                        self.targets.append((n, m.start(), 'an `as` target'))
        for m in WALRUS.finditer(t):
            self.targets.append((m.group(1), m.start(), 'a walrus'))
        for m in CASE.finditer(ts):
            for n in dict.fromkeys(re.findall(r'(?<![\w.])[A-Za-z_]\w*', m.group(1))):
                if n not in KEYWORDS and n != '_':
                    self.targets.append((n, m.start(), 'a case pattern'))
        # the methods and the calls, each callee paired with its argument list in the logical
        # statements' view (`statement_view`): a callee and its arguments on two lines inside
        # brackets or across a backslash continuation are one call
        self.methods = [(m.group(1), m.start(), m.group(2)) for m in METHOD.finditer(ts)]
        self.called, opens = [], set()

        def headed(a: int) -> bool:      # a definition's name, not a call
            return bool(re.search(r'\b(?:def|fn|struct|trait)\s+$', ts[ts.rfind('\n', 0, a) + 1:a]))
        for m in CALL.finditer(ts):
            if headed(m.start()):
                continue
            _, j, e = invocation(ts, m.end())
            if j is not None:
                opens.add(j)
                self.called.append((m.start(), re.sub(r'\s', '', m.group(1)),
                                    split_top(ts[j + 1:e - 1]) if e > 0 else None,
                                    e if e > 0 else len(ts)))
        # every other argument list, whatever its callee is (`(f)(n)`, `g()(n)`, `xs[0].f(n)`, a
        # lambda's): a call of the expression before it (`callee_expr`), which `written` reads as
        # a call of no one definition
        for m in re.finditer(r'\(', ts):
            if m.start() in opens or (a := callee_expr(ts, m.start())) is None or headed(a):
                continue
            e = balanced(ts, m.start(), '(', ')')
            self.called.append((a, ' '.join(ts[a:m.start()].split()),
                                split_top(ts[m.start() + 1:e - 1]) if e > 0 else None,
                                e if e > 0 else len(ts)))
        self.called.sort(key=lambda c: c[0])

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

    def stop(self, k: int) -> int:
        """The offset where line `k` starts (the code's end past its last line)."""
        return self.starts[k] if k < len(self.starts) else len(self.t)

    def suite(self, off: int) -> int | None:
        """The end (exclusive offset) of the one-line suite that holds the statement at offset
        `off`, or None when the statement is on a line of its own: a statement after a compound
        header's colon on its logical line (`statement_view`'s line break there), after any `;`
        between, is in that header's suite, which ends where the logical line does."""
        p = self.ts.rfind('\n', 0, off)
        while p >= 0 and self.t[p] == ';':
            p = self.ts.rfind('\n', 0, p)
        if p < 0 or self.t[p] != ':':
            return None
        q = off
        while q < len(self.t) and not (self.t[q] == '\n' and self.opened[q] <= 0):
            q += 1
        return q

    def block(self, off: int, deeper: bool = True) -> int:
        """The end (exclusive offset) of the block of the statement at offset `off`: its one-line
        suite's end (`suite`), else the start of the first line after it indented less than it
        (`deeper` False: no deeper than it, the end of a compound statement's body)."""
        if (e := self.suite(off)) is not None:
            return e
        ln = self.line(off)
        i, k = self.ind[ln] or 0, ln + 1
        while k < len(self.ind) and (self.ind[k] is None or self.ind[k] > i or
                                     (deeper and self.ind[k] == i)):
            k += 1
        return self.stop(k)

    def reaches(self, off: int, at: int) -> bool:
        """Whether the declaration at offset `off` reaches the use at offset `at`: a declaration
        of the module (no indentation, on a line of its own) reaches every use; another one, the
        uses after it in its block (`block`: the rest of its one-line suite, else the lines after
        it at its indentation or deeper), by offsets."""
        if (self.ind[self.line(off)] or 0) == 0 and self.suite(off) is None:
            return True
        if off not in self._end:
            self._end[off] = self.block(off)
        return off < at < self._end[off]

    def def_digest(self, f: dict) -> str:
        """The SHA-256 of function `f`'s definition: its code (`code`), from its `def` line to
        its body's last line, trailing blank lines dropped."""
        return sha('\n'.join(self.t.split('\n')[f['first']:f['last'] + 1]).rstrip())

    def callee_defs(self, name: str, off: int) -> list[tuple['Src', dict]]:
        """The definitions a call of the bare name `name` at offset `off` resolves to, each with
        the file it is in, by its nearest binding where the call is written (`nearest_binding`):
        none for a value binding, a parameter, a `with` or another target (a function value the
        step does not follow), a struct, or two or more bindings in one scope; this file's
        `visible` ones for its definitions; for an import, a `*` import or none, those the
        resolver binds it to (`Graph.resolve`
        over the files read: one function, or each overload it does not tell apart), each found
        by its `def` line (`Graph.node_lines`) in the text of the file the resolver read it
        from, so a definition of the name in another file read with this one (a peer, one of
        the same base name among them) is never it; none for a name bound to no function the
        files read (a struct, a module of no file read, an alias, no binding) or a node whose
        definition is not found in its file."""
        g = graph_of(self)
        b = nearest_binding(self, off, name, g)
        if b.kind in VALUE_KINDS or b.kind in ('many', 'type'):
            return []
        if b.kind == 'def':
            return [(self, f) for f in b.what]
        kind, what = g.resolve(self.where, '', name, at=off)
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
        """Whether the name `ty` written at offset `at` is the pinned library's type there
        (`pin_check`): imported by that name from a module of `PINNED_FROM` (each pinned, its
        re-export read by `pinned_table`), the import reaching the file of `PINNED_SRC` that
        defines the type at its digest (or a module of no file of the trees read), and no value
        binding, definition, parameter or `*` import of the name competing with it."""
        return pin_check(Env(self, at, {}), ty, PINNED_FROM, PINNED_SRC[ty]) is None

    def type_of(self, name: str, at: int, seen: tuple = ()) -> str | None:
        """The pinned type (`PINNED`, a name this file `pins`) of the nearest binding of `name` at
        offset `at` (`nearest_binding`), or None: a declaration (`var x: T`, `var x = T(...)` or
        `T[...](...)`, `var x = r.<m>[...](...)` of a method `m` of `CREATES` on a pinned
        DeviceContext `r`, each call the whole initializer, `one_call`: its brackets balanced and
        nothing after them, so not `T(i) < T(j)`), a
        parameter of an enclosing function declared `T` or `T[...]`, or a `with T(...) as x:`, `T`
        a type of `PINNED_SRC`; `Int` (where the table holds it, `int_table`) for a declaration
        or a parameter, compile-time or run-time, declared `Int` where `Int` is the pinned
        standard library's (`std_name`), a declaration `var x = <e>` of an `Int` expression `e`
        (`sweep_implicit.int_kind`: integer literals, names of type `Int` and names bound by
        `comptime` or `alias` to an integer literal under the operators SIMD declares `-> Self`,
        no call but one of the pinned `ceildiv` (`std_name`) of two such, math.mojo :104's `-> T`,
        `T` an `Int` where an argument is one, an `IntLiteral` promoted before overload
        resolution, :120, and of two literals :123's `IntLiteral`, int_literal.mojo :583; of
        literals alone an `IntLiteral`, which the `var` materializes as `Int`), and
        a `comptime` or `alias` one of such an `e` with a name of type `Int` in it (its names read
        where the declaration is, so never the declaration itself), and the one target of a `for
        x in range(...):` over the pinned `range` each of whose arguments is such an `e`, of
        `Int` values or of literals alone (an `IntLiteral`, an `Indexer` at int_literal.mojo :24,
        as the overloads' `T` is; range.mojo's overloads at :461, :498 and :535 iterate `Int`
        values, `_ZeroStartingRange.__next__` at :61 and the others'), its names read where the
        `for` is; any other binding (two or more in one scope, another assignment, an
        import, another target) has none."""
        b = nearest_binding(self, at, name)
        if b.kind not in ('decl', 'with', 'param', 'assign', 'target') or (name, at) in seen:
            return None
        seen = seen + ((name, at),)

        def kind(e: str, off: int) -> str | None:
            # the kind of the `Int` expression `e` read at `off` (`int_kind`): its names' by
            # their bindings there, its calls those of the pinned `ceildiv` of two arguments
            return int_kind(tokens(e, 0, len(e)), lambda t: 'lit' if lit_decl(nearest_binding(
                self, off, t.text)) else 'int' if self.type_of(t.text, off, seen) == 'Int' else
                None, lambda t, k: t.text == 'ceildiv' and k == 2 and
                std_name(Env(self, off, {}), 'ceildiv') is None)

        def named(ty: str, off: int) -> str | None:
            if ty.strip() == 'Int':
                return 'Int' if 'Int' in PINNED and std_name(Env(self, off, {}), 'Int') is None \
                    else None
            b = re.match(r'([A-Za-z_]\w*)\s*(?:\[.*\])?$', ty.strip(), re.S)
            return b.group(1) if b and b.group(1) in PINNED_SRC and b.group(1) in PINNED and \
                self.pins(b.group(1), off) else None
        if b.kind in ('assign', 'target'):
            m = FOR_RANGE.match(self.ts, b.off)
            if not m or m.group(1) != name or 'Int' not in PINNED or \
                    std_name(Env(self, b.off, {}), 'range') is not None or \
                    (e := balanced(self.ts, m.end() - 1, '(', ')')) < 0 or \
                    not re.match(r'[ \t]*:', self.ts[e:]):
                return None
            args = split_top(self.ts[m.end():e - 1])
            return 'Int' if args and all(kind(a, b.off) for a in args) else None
        if b.kind == 'with':
            return named(b.what[2], b.off)
        if b.kind == 'param':
            f, p = b.what
            return named(p[2], f['off']) if p[4] in ('', 'read', 'mut', 'owned', 'var') else None
        _, off, e, ty, kw = b.what
        if kw == 'tuple':
            return None
        if ty:
            return named(ty, off)
        if (c := re.match(r'([A-Za-z_]\w*)\s*[\[(]', e)) and one_call(e, c.end() - 1) and \
                (ty := named(c.group(1), off)):
            return ty
        if (c := re.match(r'([A-Za-z_]\w*)\s*\.\s*(\w+)\s*\[', e)) and c.group(2) in CREATES and \
                one_call(e, c.end() - 1) and self.type_of(c.group(1), off, seen) == 'DeviceContext':
            return CREATES[c.group(2)]
        if kw not in ('var', 'comptime', 'alias') or 'Int' not in PINNED:
            return None
        ints = self.__dict__.setdefault('_ints', {})
        if (b.off, name) not in ints:     # a cycle's cut may read None: never a wrong `Int`
            ints[b.off, name] = kind(e, off)
        k = ints[b.off, name]
        return 'Int' if k == 'int' or k == 'lit' and kw == 'var' else None

    def unpinned(self, name: str, at: int) -> str:
        """Why the nearest binding of `name` at offset `at` (`nearest_binding`) is of no pinned
        type, for a message: ` (<reason>)` where the type it is declared or constructed by is a
        name of `PINNED` imported from a pinned module whose file `pin_check` refuses there (a
        local file that shadows the pinned module named), else ''."""
        b = nearest_binding(self, at, name)
        ty, off = None, b.off
        if b.kind == 'with':
            ty = b.what[2]
        elif b.kind == 'param':
            ty, off = b.what[1][2], b.what[0]['off']
        elif b.kind == 'decl' and b.what[4] != 'tuple':
            off, ty = b.what[1], b.what[3] or b.what[2]
        m = re.match(r'\s*([A-Za-z_]\w*)', ty or '')
        why = m and m.group(1) in PINNED_SRC and pin_check(Env(self, off, {}), m.group(1),
                                                       PINNED_FROM, PINNED_SRC[m.group(1)])
        return f' ({why})' if why and why.startswith('the import in ') else ''

    def written(self, name: str, b0: int, at: int, mutable: bool,
                scope: tuple[int, int] | None = None) -> str | None:
        """The first write (`Src.writes`, a method call, a call's argument) of `name` that
        reaches the use at offset `at` from its binding at offset `b0`, or None: a write in the
        binding's scope (`reaches`, or the offsets `scope` for a parameter) that comes after the
        binding and before the use, or that a loop holding the use and not the binding repeats;
        the call that holds the use is no write of it. Each argument of each call is read
        (`arg_use`): the name alone or grouped (`(n)`), by position or by keyword, is the
        argument the rules below decide; any other expression holding it as a whole name
        (`n.x`, `n[0]`, `f(n)`, `n if c else m`) is decided by the same rules where they show
        the argument read (the parameter it binds read-only in each definition, the pinned
        method's or standard library's), else it is a write (a call of no definition the files
        read, the TileTensor's constructor included); an argument whose brackets do not
        balance, or a call whose parentheses do not close, holding the name is a write. A
        method call on the name is a write unless the binding is immutable (`mutable` False) or
        the name is of a pinned type (`type_of`) whose method's definition takes `self` by read
        (`pinned_param`). An argument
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
        def reach(off: int) -> bool:
            if (scope and not scope[0] <= off < scope[1]) or \
                    (not scope and not self.reaches(b0, off) and off != b0):
                return False
            return b0 < off < at or any(a <= off < z and a <= at < z and not a <= b0 < z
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
            if off <= at < end:
                continue
            if args is None:
                if re.search(r'(?<![\w.])' + re.escape(name) + r'(?!\w)', self.t[off:]):
                    out.append((off, f'an argument of {callee} the step does not parse (its '
                                     'parentheses do not close)'))
                continue
            if not mutable and ('.' in callee or not NAMED.fullmatch(callee)):
                continue
            for i, a in enumerate(args):
                kw = re.match(r'^([A-Za-z_]\w*)\s*=(?!=)\s*(.*)$', a, re.S)
                if (use := arg_use(kw.group(2) if kw else a, name)) is None:
                    continue
                if not NAMED.fullmatch(callee):
                    out.append((off, f'an argument of `{callee}`' + (
                        '' if use == 'whole' else f' naming it (`{a}`)') + ', a call of an '
                        'expression the step does not resolve to one definition (its '
                        'parameter\'s convention unknown)'))
                    continue
                if use == 'unparsed':
                    out.append((off, f'an argument of {callee} the step does not parse (`{a}`, '
                                     'its brackets do not balance)'))
                    continue
                arg = f'an argument of {callee}' + ('' if use == 'whole' else
                                                    f' naming it (`{a}`)')
                pos = sum(1 for b in args[:i] if not re.match(r'^[A-Za-z_]\w*\s*=(?!=)', b))
                if '.' in callee and mutable:
                    r, m = callee.rsplit('.', 1)
                    ty = self.type_of(r, off) if re.fullmatch(r'[A-Za-z_]\w*', r) else None
                    c = pinned_param(ty, m, None if kw else pos + 1, kw.group(1) if kw else None) \
                        if ty else None
                    if c != 'read':
                        out.append((off, arg + (
                            f', whose pinned definition takes it as `{c}`' if c else
                            f', no method of the pinned {ty} the step reads at that parameter'
                            if ty else f', whose receiver {r} is of no pinned type (its '
                            'parameter\'s convention unknown)')))
                    continue
                if callee in READ_CALLS and not std_name(Env(self, off, {}), callee):
                    continue
                if callee == 'TileTensor' and not pinned_why(Env(self, off, {}), callee):
                    if mutable and use != 'whole':
                        out.append((off, f'{arg}, not a DeviceBuffer the pinned TileTensor\'s '
                                         f'constructor takes by read ({TENSOR_READ})'))
                    elif mutable and (why := self.unread_call(callee, off, name, pos, kw)):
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
                            out.append((off, f'{arg} under its `{p[4]} {p[0]}` parameter'))
                        elif p is None and mutable:
                            out.append((off, f'{arg} that its definition at '
                                             f'{c.where}:{f["first"] + 1} binds to no parameter '
                                             'the step reads'))
                elif mutable and use != 'whole':
                    out.append((off, f'{arg}, which the files read do not define (its '
                                     'parameter\'s convention unknown)'))
                elif mutable and (why := self.unread_call(callee, off, name, pos, kw)):
                    out.append((off, why))
        hits = sorted((off, what) for off, what in out if reach(off))
        if not hits:
            return None
        off, what = hits[0]
        return f'{self.where}:{self.line(off) + 1}: {what}'

    def enclosing(self, at: int) -> list[dict]:
        """The functions whose bodies hold offset `at` (after the signature's colon, before the
        body's end: `body`, `end`), outermost first."""
        return sorted((f for f in self.fns if f['body'] <= at < f['end']), key=lambda f: f['off'])

    def within(self, f: dict, at: int) -> bool:
        """Whether offset `at` is in function `f` (its `def` to its body's end)."""
        return f['off'] <= at < f['end']

    def sites(self, f: dict, key: tuple[str, int]) -> tuple[list, str | None]:
        """The calls of function `f` (defined in the file `key[0]`) in this file the step follows,
        and the first use of its name here that leaves its calls unread (None: none). Each use of
        the name is resolved where it is written, by the scope rule (`denotes`: the innermost
        function's definitions and imports, then the enclosing ones, then the module's, its
        imports and aliases): a call `name(...)` or `name[...](...)` that denotes `f` is followed
        (its offset, compile-time arguments and arguments, its argument list read in the logical
        statements' view, `invocation`: never one of the next statement), but one inside `f`'s
        own body (its calls of itself, which `by_name` reads); a use that denotes another
        definition (a function of this file or another, a struct, a module) is no call of `f` and
        is skipped; a use the step binds to no one definition leaves the calls unread, the site
        named; so does a use of `f` that is no call (an escaped value: `comptime cb = f`, an
        argument, a call through it the step does not follow), a call whose brackets do not
        close, an import of the name under another (`import ... name as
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
            # its argument list in the logical statements' view (`invocation`): never one of
            # the next statement (`comptime cb = f` then `(1).g()` is a use of `f` as a value)
            sq, j, e = invocation(self.ts, m.end())
            if e < 0:
                return [], f'{where}: a call of {name} whose brackets do not close'
            ca = split_top(t[sq + 1:balanced(t, sq, '[', ']') - 1]) if sq is not None else []
            try:
                hit = denotes(self, m.start(), name, name, path, line,
                              getattr(self, 'graph', None), True)
            except Unresolved as u:
                return [], f'{where}: a use of {name} the step binds to no one definition ({u})'
            if not hit:
                continue
            if j is None:
                return [], f'{where}: {name} used as a value (a call through it the step does ' \
                    'not follow)'
            if self.where == path and self.within(f, m.start()):
                continue
            out.append((m.start(), ca, split_top(t[j + 1:e - 1])))
        return out, None

    def type_name(self, name: str, at: int) -> tuple[str, int] | None:
        """The type name of the nearest binding of `name` at offset `at` (`nearest_binding`), as
        written, with
        the binding's offset (where its type name is resolved), or None: a declaration `var x:
        T` or `var x = T(...)`, a parameter of an enclosing function declared `T` or `T[...]`
        (the `def`'s offset), a `with T(...) as x:`; any other binding has none (as `type_of`
        reads a binding)."""
        b = nearest_binding(self, at, name)
        if b.kind not in ('decl', 'with', 'param'):
            return None
        d = b.what
        ty, off = (d[2], b.off) if b.kind == 'with' else (d[1][2], d[0]['off']) if \
            b.kind == 'param' and d[1][4] in ('', 'read', 'mut', 'owned', 'var') else \
            (None, None) if b.kind == 'param' or d[4] == 'tuple' else (d[3], b.off) if d[3] else \
            ((c.group(1) if (c := re.match(r'([A-Za-z_]\w*)\s*(?:\[[^\]]*\])?\s*\(.*\)$', d[2],
                                             re.S)) else None), b.off)
        b = re.match(r'([A-Za-z_]\w*)\s*(?:\[.*\])?$', ty.strip(), re.S) if ty else None
        return (b.group(1), off) if b else None

    def calls(self, name: str, within: dict | None = None
              ) -> list[tuple[int, list[str], list[str]]]:
        """The calls `name[...](...)` or `name(...)` of the code (the argument list on the
        callee's logical statement, `invocation`; not its definition, not a method call
        `x.name(...)`, not a call inside a function of that name; with `within`, a function of
        that name, only the calls inside its body): the offset, the compile-time arguments and
        the arguments."""
        out, t = [], self.t
        inside = [f for f in self.fns if f['name'] == name]
        for m in re.finditer(r'(?<![\w.])' + re.escape(name) + r'(?![\w])', self.ts):
            ln = self.line(m.start())
            if re.search(r'\b(?:def|fn)\s+$', t[self.starts[ln]:m.start()]) or \
                    (any(self.within(f, m.start()) for f in inside) if within is None else
                     not self.within(within, m.start())):
                continue
            # the argument list in the logical statements' view (`invocation`)
            sq, j, e = invocation(self.ts, m.end())
            if j is not None and e > 0:
                out.append((m.start(), split_top(t[sq + 1:balanced(t, sq, '[', ']') - 1])
                            if sq is not None else [], split_top(t[j + 1:e - 1])))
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


class Binding(typing.NamedTuple):
    """The binding of a name at a use that `nearest_binding` gives: its kind (`VALUE_KINDS`,
    `def`, `type`, `import`, `star`, `many`, `none`), the start line (0-based) of the scope it
    binds in (-1 the top level), its offset in the file (None for an import), what it is (by
    kind: the declaration's tuple, the function and the parameter, the import's target, the
    bindings of one scope for `many`) and a phrase naming it."""
    kind: str
    level: int
    off: int | None
    what: object
    said: str


# the kinds of binding that bind a value (`nearest_binding`): a declaration the step reads, one
# whose value it does not (`declared`), an assignment, a function's parameter, a struct's
# parameter, a `with ... as` and a target of another statement (`Src.targets`)
VALUE_KINDS = ('decl', 'declared', 'assign', 'param', 'struct', 'with', 'target')
STRUCT_HEAD = re.compile(r'[ \t]*(?:@[^\n]*\n[ \t]*)*struct[ \t]+\w+[ \t]*')


def struct_params(s: Src, ty: tuple) -> list[tuple]:
    """The compile-time parameters of the struct `ty` (`Graph.types`' row: its name and its
    `struct` line) of `s`, as `params` reads a list; one name per `name:` in the brackets when
    the list does not close."""
    m = STRUCT_HEAD.match(s.t, s.starts[ty[1]])
    if not m or s.t[m.end():m.end() + 1] != '[':
        return []
    e = balanced(s.t, m.end(), '[', ']')
    if e < 0:
        return [(n, None, '', False, '', '') for n in re.findall(
            r'(?<![\w.])([A-Za-z_]\w*)[ \t]*:(?!=)', s.t[m.end():s.starts[min(ty[2] + 1, len(
                s.starts) - 1)]])]
    return params(split_top(s.t[m.end() + 1:e - 1]), True)


def nearest_binding(s: Src, at: int, name: str, graph: Graph | None = None) -> Binding:
    """The binding of the bare name `name` at offset `at` of `s` by Mojo's scope rule: of every
    binding of it that reaches the use, the one of the innermost scope (a function's, a branch
    suite's, a struct's: the start line of the innermost scope that holds both the binding's line
    and the use, -1 the top level) wins; two or more of that scope are `many` (unresolved for
    each reader). The bindings: each declaration that reaches the use (`Src.decls`,
    `Src.reaches`) and each the step reads no value of (`declared`: `Graph.decl_at` where a use
    there sees it); each assignment in the outermost function that holds the use (the module's
    unindented ones for a use outside functions); each parameter, compile-time or run-time, of a
    function that holds it (the function's scope) and of a struct whose body holds it (the
    struct's); each `with ... as` that reaches it; each other target in that function (`for`,
    `except ... as`, a walrus, a case pattern: `Src.targets`, in the scope that holds the
    statement and the use); the file's definitions of it the use sees (`visible`, at the scope
    of the function that defines them) and its structs of the name; the import that binds it at
    the use (`Graph.binds`, at the scope `Graph.import_level` gives: a `from` import, an
    `import`, two of different targets in one scope, a branch suite's read outside it); each
    `*` import of a scope holding the use whose module may bind it (`Graph.may_bind`: a module
    of no file read, or one that defines, declares or imports it). In one scope, a target or a
    `with ... as` beside another binding is a write of that one (`Src.writes`, which the write
    check reads), and a definition of the file hides an import (as `denotes` reads the file's
    definitions). `none` for no binding (a name of the prelude, which the step does not read)."""
    g = graph or graph_of(s)
    path = s.where
    g.text(path)
    types, tsc = g.types.get(path, []), g.type_scopes(path)
    st = [s.starts[f['first']] for f in s.fns]

    def holds(x: tuple, off: int) -> bool:      # a scope's body (`Graph.span`) holds `off`
        return x[1] <= off < x[2]

    # every scope by code offsets (`Graph.held`, `Graph.type_scopes`, `Src.fns`' bodies), its
    # level the start of its header's line, as `Graph.binds` records an import's
    def level(off: int) -> int:
        return max([x[0] for x in g.held(path, off) if holds(x, at)] +
                   [x[0] for x in tsc if holds(x, off) and holds(x, at)] +
                   [st[i] for i, f in enumerate(s.fns) if f['body'] <= off < f['end'] and
                    f['body'] <= at < f['end']], default=-1)

    def where(off: int) -> str:
        return f'{path}:{s.line(off) + 1}'
    fns = s.enclosing(at)
    lo, hi = (fns[0]['off'], fns[0]['end']) if fns else (0, len(s.t))
    c: list[Binding] = []
    for d in s.decls:
        if d[0] == name and s.reaches(d[1], at):
            c.append(Binding('decl', level(d[1]), d[1], d, (
                f'the tuple declaration at {where(d[1])}' if d[4] == 'tuple' else
                f'the `{d[4]} {name}` at {where(d[1])}')))
    lines = {s.line(d[1]) for d in s.decls if d[0] == name}
    for off in g.decl_at.get(path, {}).get(name, ()):
        ln = s.line(off)
        if ln not in lines and not any(holds(x, off) and not holds(x, at)
                                       for x in g.fn_scopes(path) + tsc):
            c.append(Binding('declared', level(off), off, ln,
                             f'the declaration of {name} at {path}:{ln + 1}, with a value the '
                             'step does not read'))
    asg = set()
    for n, off in s.assigns:
        if n == name and lo <= off < hi and (fns or not s.enclosing(off)):
            asg.add(off)
            c.append(Binding('assign', level(off), off, off,
                             f'the assignment of {name} at {where(off)}'))
    for n, off, what in s.targets:
        if n == name and off not in asg and (not fns or lo <= off < hi):
            c.append(Binding('target', level(off), off, what,
                             f'{what} at {where(off)}'))
    for n, off, ty in s.withs:
        if n == name and s.reaches(off, at):
            c.append(Binding('with', level(off), off, (n, off, ty),
                             f'the `with ... as {name}` at {where(off)}'))
    for f in fns:
        for p in f['cparams'] + f['params']:
            if p[0] == name:
                c.append(Binding('param', s.starts[f['first']], f['off'], (f, p),
                                 f'a parameter of {f["name"]} ({path}:{f["first"] + 1})'))
    for ty, x in zip(types, tsc):
        if holds(x, at):
            for p in struct_params(s, ty):
                if p[0] == name:
                    c.append(Binding('struct', x[0], x[0], (ty[0], p),
                                     f'a parameter of the struct {ty[0]} ({path}:{ty[1] + 1})'))
        if ty[0] == name:
            c.append(Binding('type', level(x[0]), x[0], ty,
                             f'the struct {name} at {path}:{ty[1] + 1}'))
    if (vis := visible(s, at, name)):
        holder = (s.enclosing(vis[0]['off']) or [None])[-1]
        c.append(Binding('def', s.starts[holder['first']] if holder else -1, vis[0]['off'], vis,
                         f'the definition of {name} at ' +
                         ', '.join(f'{path}:{f["first"] + 1}' for f in vis)))
    names, mods, _ = g.binds(path, at)
    key = (path, ([None] + g.held(path, at))[-1])
    lv = g.levels[key].get(name, -1)
    scope = 'at the top level' if lv < 0 else f'in the scope at {path}:{s.line(lv) + 1}'
    whole = sorted(k for k in mods if k.split('.')[0] == name)
    if name in names:
        t = names[name]
        c.append(Binding('import', lv, None, ('twice',) if t is None else ('branch',)
                         if t == 'branch' else ('from', *t), (
                             f'two imports of {name} of different targets {scope}' if t is None
                             else f'an import of {name} in a branch suite {scope}, read outside '
                             'the suite' if t == 'branch' else f'the import `from {t[0]} import '
                             f'{t[1]}{"" if t[1] == name else " as " + name}` {scope}')))
    elif whole:
        c.append(Binding('import', lv, None, ('whole', mods[whole[0]]),
                         f'the import `import {mods[whole[0]]}'
                         f'{"" if mods[whole[0]] == whole[0] else " as " + whole[0]}` {scope}'))
    for mod, l in g.stars[key]:
        if (why := g.may_bind(g.module(mod, path), name)):
            c.append(Binding('star', l, None, (mod, why), f'the import `from {mod} import *` ' + (
                'at the top level' if l < 0 else f'in the scope at {path}:{s.line(l) + 1}') +
                f' ({why})'))
    if not c:
        return Binding('none', -2, None, None, f'no binding of {name} in {path}')
    top = max(b.level for b in c)
    near = [b for b in c if b.level == top]
    # a target or a `with ... as` beside another binding of its scope rebinds that one (a write
    # of it, which the write check reads: `Src.writes`); the file's definition hides an import of
    # its scope
    near = [b for b in near if b.kind not in ('target', 'with')] or near
    if any(b.kind == 'def' for b in near):
        near = [b for b in near if b.kind not in ('import', 'star')]
    if len(near) == 1:
        return near[0]
    return Binding('many', top, None, near, f'{len(near)} bindings of {name} in one scope (' +
                   '; '.join(b.said for b in near) + ')')


def values(b: Binding) -> list[Binding]:
    """The bindings of `b` (each of `many`'s, else `b`) that bind a value (`VALUE_KINDS`)."""
    return [x for x in (b.what if b.kind == 'many' else [b]) if x.kind in VALUE_KINDS]


def import_why(s: Src, b: Binding, graph: Graph | None = None) -> str:
    """Why the value the import `b` (`nearest_binding`'s, of kind `import` or `star`) binds is
    not read: two imports or a branch suite's (not told apart), a module of no file read, one
    whose file binds no such name, else a value of another file (the step follows no value
    across files)."""
    g = graph or graph_of(s)
    if b.kind == 'star' or b.what[0] in ('twice', 'branch'):
        return 'which the step does not read to one value'
    f = g.module(b.what[1], s.where)
    if f is None or g.text(f) is None:
        return 'a module of which no file is read'
    if b.what[0] == 'whole':
        return 'a module, not a value'
    if g.origin(f, b.what[2]) == 'other':
        return f'{f}, the module\'s file, binds no {b.what[2]} the step reads'
    return f'a value of {f}, another file, which the step does not follow'


def one(env: Env, name: str) -> tuple[str, Env]:
    """The one expression `name` is bound to at `env`, with the point it is evaluated at, else
    `Unresolved`: its nearest binding (`nearest_binding`) read by its kind. A declaration the step
    reads gives its value (a declared integer type casts it, `typed`; a tuple's names none); a
    parameter of a function is bound by the call `env.ctx` names (`NeedCall` when it names none),
    to its argument at the caller or else its default, but one that the function's call of itself
    passes another value of (the binding's `!`, `by_name`) is unresolved. Any other is
    unresolved, named: none (a value of another file or the prelude), two or more in one scope,
    an assignment, a declaration whose value the step does not read, a struct's parameter, a
    `with` or another target, a definition or struct of the name, an import (of a module of no
    file read, one whose file binds no such name, a value of another file, which the step does
    not follow) and a `*` import that may bind it."""
    s, at = env.src, env.at
    b = nearest_binding(s, at, name)
    if b.kind == 'none':
        raise Unresolved(f'{name} (bound nowhere in the scopes that reach its use in {s.where}: '
                         'a value of another file)')
    if b.kind == 'many':
        raise Unresolved(f'{name} (bound {len(b.what)} times in the scopes that reach its use in '
                         f'{s.where})')
    if b.kind == 'assign':
        raise Unresolved(f'{name} (assigned in {s.where}, with no declaration that reaches its '
                         'use)')
    if b.kind == 'decl' and b.what[4] == 'tuple':
        raise Unresolved(f'{name} (one of the names a tuple declaration binds in {s.where}, line '
                         f'{s.line(b.off) + 1}, which the step does not evaluate)')
    if b.kind in ('import', 'star'):
        raise Unresolved(f'{name} (bound at its use in {s.where} by {b.said}: '
                         f'{import_why(s, b)})')
    if b.kind not in ('decl', 'param'):
        raise Unresolved(f'{name} (bound at its use in {s.where} by {b.said}, which the step '
                         'does not read as a value)')
    if b.kind == 'decl':
        w = s.written(name, b.off, at, b.what[4] == 'var')
    else:
        f, p = b.what
        w = s.written(name, f['off'], at, p[4] in MUTATING, (f['off'], f['end']))
    if w:
        raise Unresolved(f'{name} (written after the binding that reaches its use, at {w}: the '
                         'step does not follow writes)')
    if b.kind == 'decl':
        return typed(b.what[2], b.what[3]), Env(s, b.off, env.ctx)
    f, (pn, default, ty, pos, _, _) = b.what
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
    """Whether a binding of `name` reaches `env`: its nearest binding (`nearest_binding`) binds a
    value (`VALUE_KINDS`, one of two or more in one scope among them), or (with `scoped`) is an
    import (the
    innermost scope's that imports it, a branch suite's for a use outside the suite, two of
    different targets, an `import` of a module of that first name; a sibling function's binds
    nothing there); without `scoped`, also where an import statement of its file names it."""
    s, at = env.src, env.at
    b = nearest_binding(s, at, name)
    if values(b):
        return True
    if scoped:
        return any(x.kind == 'import' for x in (b.what if b.kind == 'many' else [b]))
    return any(re.search(r'(?<![\w.])' + re.escape(name) + r'(?!\w)', s.ts[m.start():m.end()])
               for m in MOJO_IMPORT.finditer(s.ts))


def kernel_at(s: Src, i: int, expr: str, seen: tuple = (),
              graph: Graph | None = None) -> tuple[str, str, int]:
    """What the kernel expression `expr` of the launch at offset `i` of `s` names, with the offset
    the name is read at: `('name', f, off)` for `f` or `f[...]`, a name whose nearest binding
    at `i` (`nearest_binding`, `graph` the resolver, `graph_of`'s by default) is a `comptime` or
    `alias` followed in turn (a launcher binds one name, as `kernel`, in each branch before its
    launch; `off` the binding's offset), any other binding (a parameter, a value, an import, a
    definition) read where it is (`valued`, `denotes`: two imports, or an import and a `*`
    import, of one scope among them); `Unresolved`, named, for two or more bindings of the name in
    its nearest scope one of which binds a value (a declaration and an import);
    `('qualified', 'a.f', off)` for a dotted name `a.f` or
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
    g = graph or graph_of(s)
    b = nearest_binding(s, i, n, g)
    if b.kind == 'many' and values(b):
        raise Unresolved(f'the kernel name `{n}` read at {s.where}:{s.line(i) + 1} is bound by '
                         f'{b.said} (two bindings: the step does not tell which the launch '
                         'reads)')
    if b.kind == 'decl' and b.what[4] in ('comptime', 'alias') and n not in seen:
        return kernel_at(s, b.off, b.what[2], seen + (n,), g)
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
    """What binds `name` as a value at offset `at` of `s`, or None: its nearest binding
    (`nearest_binding`) when it binds a value (a declaration the step reads, a `comptime` or
    `alias` among them that `kernel_at` did not follow to a name; an assignment, a parameter of
    a function or a struct, a `with` or another target) or is two or more in one scope one of
    which does; None for
    a declaration whose value the step does not read (`Graph.declared`, which `denotes`
    reads), a definition, a struct, an import and no binding."""
    b = nearest_binding(s, at, name)
    if b.kind == 'decl':
        return f'a value {b.what[4]} {name} binds at {s.where}:{s.line(b.off) + 1}'
    if b.kind == 'assign':
        return f'a value {name} is assigned at {s.where}:{s.line(b.off) + 1}'
    if b.kind == 'param':
        return f'a parameter of {b.what[0]["name"]} ({s.where}:{b.what[0]["first"] + 1})'
    if b.kind in ('struct', 'with', 'target') or (b.kind == 'many' and values(b)):
        return f'a value {b.said} binds'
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
    is (`Graph.resolve` at its offset: the scope rule) to a struct of a file the graph reads,
    which defines one method of that name (a struct with none, or with overloads of it, gives
    None)."""
    g, name = graph_of(c), c.t[at:at + len(re.match(r'\w*', c.t[at:]).group(0))]
    if x == 'self':
        fns = c.enclosing(at)
        g.text(c.where)
        # the struct whose body holds the def's offset (`Graph.type_scopes`), the innermost
        hold = [(x[0], ty) for ty, x in zip(g.types.get(c.where, []), g.type_scopes(c.where))
                if fns and x[1] <= fns[-1]['off'] < x[2]]
        st = max(hold, key=lambda h: h[0])[1] if hold else None
        if st is None or not any(d[0] == f'{st[0]}.{fns[-1]["name"]}' and d[1] == fns[-1]['first']
                                 for d in g.nodes.get(c.where, [])):
            return None
        path, sname = c.where, st[0]
    else:
        if not re.fullmatch(r'[A-Za-z_]\w*', x) or not (b := c.type_name(x, at)):
            return None
        kind, what = g.resolve(c.where, '', b[0], at=b[1])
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
    the definition of `fn` at line `line` (1-based) of the file `path`, by the nearest binding of
    its (first) name at `at` (`nearest_binding`). A bare name whose nearest binding is a
    definition of `s` (`visible`: the innermost function's definitions, else the top-level ones)
    denotes it only in `path` itself, when `n` is `fn` and that is one definition, at `line`; one
    whose nearest binding is a value, a parameter, a target or two or more bindings in one scope
    is `Unresolved`, named. Any other name is bound through the imports that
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
    not read, among them). A bare name whose nearest binding is a `comptime`, `alias` or `var`
    (or a declaration the step reads no value of, `Graph.declared`) that `kernel_at` did not
    follow to another name is bound with an unread value (`comptime picked =
    (k)`, `comptime picked: T`): `Unresolved`, named. With `call`, `n` is a called name, not a
    launched one (`Src.sites`), and the reasons say so."""
    where = f'{s.where}:{s.line(at) + 1}'
    use = f'the call at {where} names `{n}`' if call else \
        f'the launch at {where} names its kernel `{n}`'
    g = graph or graph_of(s)
    last, first = n.rsplit('.', 1)[-1], n.split('.')[0]
    b = nearest_binding(s, at, first, g)
    if '.' not in n and b.kind in ('decl', 'declared'):
        d = s.line(b.off)
        raise Unresolved(f'{use}, which a `comptime`, `alias` or `var` at {s.where}:{d + 1} '
                         'declares with a value the step does not read to a definition (bound '
                         f'with an unread value), so it may be {fn}')
    if '.' not in n and b.kind != 'decl' and values(b):
        raise Unresolved(f'{use}, which {b.said} binds (a value or a binding the step does not '
                         f'read to a definition), so it may be {fn}')
    if '.' not in n and b.kind == 'def':
        cands = b.what
        if s.where != path or n != fn:
            return False
        at_line = [f for f in cands if f['first'] + 1 == line]
        if at_line and len(cands) > 1:
            raise Unresolved(f'the {"call" if call else "launch"} of {fn} at {where} names one '
                             f'of {len(cands)} definitions of {fn} in {path} (lines '
                             f'{", ".join(str(f["first"] + 1) for f in cands)}): the step does not '
                             'tell which an overloaded name denotes')
        return bool(at_line)
    # a dotted name whose first name's nearest binding is a value (one of two or more in one
    # scope) or a definition is a member of that, never a path through an import of an outer
    # scope
    kind, what = ('method', None) if '.' in n and (
        values(b) or b.kind == 'def') else \
        g.resolve(s.where, '', n, at=at)
    nodes = [what] if kind == 'fn' else list(what) if kind == 'fns' else []
    hit = [x for x in nodes if x[0] == path and line in g.node_lines(x)]
    if kind == 'fns' and hit:
        raise Unresolved(f'{use}, which binds to {len(nodes)} overloads, one of them the '
                         f'definition of {fn} at {path}:{line}: the step does not tell which an '
                         'overloaded name denotes')
    if kind in ('fn', 'fns'):
        return bool(hit)
    if kind in ('outside', 'overloaded', 'alias', 'twice', 'branch', 'other', 'method'):
        both = g.star_beside(s.where, first, at) if kind == 'twice' else None
        raise Unresolved(f'{use}, which the step binds to no definition '
                         f'({NO_BINDING[kind]}{": " + both if both else ""}), so it may be {fn}')
    return False


# the launching and compiling methods (`LAUNCHING`, `COMPILING`, `LAUNCH`, `COMPILED`) are
# sweep_graph's, the one list the graph and the reader both read


def launching(text: str, where: str) -> None:
    """Checks that the pinned DeviceContext of `text` (at `where`) defines the launching and
    compiling methods at the lines `LAUNCHING` and `COMPILING` give, and no other method of a
    launching name (`LAUNCH`) or named `compile_*`: else `Unpinned`, naming the method."""
    s = Src(text, where)
    heads = list(re.finditer(r'^struct[ \t]+DeviceContext\b', s.t, re.M))
    if len(heads) != 1:
        raise Unpinned(f'{where} defines struct DeviceContext {len(heads)} times')
    lo = s.line(heads[0].start())
    hi = lo + 1
    while hi < len(s.ind) and (s.ind[hi] is None or s.ind[hi] > 0):
        hi += 1
    want = {n: list(ls) for n, ls in {**LAUNCHING, **COMPILING}.items()}
    got: dict[str, list[int]] = {}
    for f in s.fns:
        if lo < f['first'] < hi and (f['name'] in want or LAUNCH.fullmatch(f['name']) or
                                     f['name'].startswith('compile_')):
            got.setdefault(f['name'], []).append(f['first'] + 1)
    if got != want:
        bad = sorted(set(got) ^ set(want)) or sorted(n for n in want if got.get(n) != want[n])
        raise Unpinned(f'{where}: the DeviceContext\'s launching methods are not the reader\'s '
                       f'list ({", ".join(f"{n} at {got.get(n, [])}" for n in bad)})')


def handle_kernel(s: Src, at: int, h: str, where: str) -> tuple[str, int]:
    """The kernel expression of the handle `h` the call of `enqueue_function` at offset `at`
    launches, with the offset it is read at: `h` a `<context>.compile_function[<kernel>, ...]()`,
    or a name whose nearest binding at `at` (`nearest_binding`) is a declaration of one, not
    written between (`Src.written`); its receiver of the pinned DeviceContext (`Src.type_of`).
    Else `Unresolved`, naming the handle."""
    e, off = h.strip(), at
    if re.fullmatch(r'[A-Za-z_]\w*', e):
        b = nearest_binding(s, at, e)
        if b.kind != 'decl' or b.what[4] == 'tuple':
            raise Unresolved(f'the launch at {where} runs the handle `{e}`, bound by {b.said}, '
                             'which the step does not read as a compiled kernel')
        if (w := s.written(e, b.off, at, b.what[4] == 'var')):
            raise Unresolved(f'the launch at {where} runs the handle `{e}`, written after its '
                             f'binding, at {w}')
        e, off = b.what[2], b.off
    m = COMPILED.match(e)
    q = balanced(e, m.end() - 1, '[', ']') if m else -1
    rest = e[q:].strip() if q > 0 else ''
    if not m or not rest.startswith('(') or balanced(rest, 0, '(', ')') != len(rest):
        raise Unresolved(f'the launch at {where} runs the handle `{" ".join(h.split())}`, which '
                         'the step does not read as one `compile_function[...]()` of a kernel')
    if s.type_of(m.group(1), off) != 'DeviceContext':
        raise Unresolved(f'the launch at {where} runs a handle compiled by '
                         f'{m.group(1)}.compile_function, whose receiver is not the pinned '
                         'DeviceContext' + s.unpinned(m.group(1), off))
    ks = split_top(e[m.end():q - 1])
    if not ks:
        raise Unresolved(f'the launch at {where} runs a handle of a `compile_function` with no '
                         'kernel')
    return ks[0], off


def launches(s: Src, fn: str, defn: tuple[str, int] | None = None,
             graph: Graph | None = None) -> list[tuple[int, str]]:
    """The launches of `s` whose kernel is the function `fn`, each one's offset and argument list
    (the text inside the parentheses, the kernel's arguments). Every use of a launching method's
    name (`LAUNCH`, `LAUNCHING`) is read: `enqueue_function[<kernel>, ...](...)`; or
    `enqueue_function(<handle>, ...)`, its kernel the one the handle was compiled from
    (`handle_kernel`), its arguments the rest; any other use (another launching method, a closure
    or the CPU's, a bracket or a call that does not close, the name used as a value) is
    `Unresolved`, named, whatever kernel it runs. With `defn` (a path and a 1-based line) each
    launch whose kernel expression (`kernel_at`) names a definition is bound to it through
    the file's scopes, imports and re-exports (`denotes`, `graph` its resolver), whatever name it
    is launched by, and only one that denotes the definition there is listed. Without it, one that
    names `fn`. `Unresolved` for a launch whose kernel may be `fn` and that the step does not bind
    to a definition, named: an expression that is no name (a call, an index), a name a value or
    parameter binds; with `defn`, a name `denotes` binds to no definition and that may be `fn`'s;
    without it, a qualified name whose last name is `fn` (`ops.fn`) or a name other than `fn`
    that the file does not define and no import of it lists by itself (an alias of an import `k
    as other`, a name of a `*` import: the step cannot tell it is not `fn`), a qualified name
    with another last name and a name the file defines or imports by itself being another
    definition. A definition of a launching name in the file (`def enqueue_function`) is no use;
    neither is one of the pinned library's files (`pinned_files`), whose launching methods are
    the ones read here."""
    t, out = s.t, []
    if pinned_files().get(s.where) == sha(s.raw):
        return out
    for m in LAUNCH.finditer(t):
        name, where = m.group(1), f'{s.where}:{s.line(m.start()) + 1}'
        if re.search(r'\b(?:def|fn)\s+$', t[s.starts[s.line(m.start())]:m.start()]):
            continue
        # its brackets and argument list as every scan reads an invocation (`invocation` on the
        # file's logical view: after spaces or tabs only, never past the statement's end)
        b, p, _ = invocation(s.ts, m.end())
        if name.startswith('enqueue_function') and b is not None:
            e = balanced(t, b, '[', ']')
            k = split_top(t[b + 1:e - 1]) if e > 0 else []
            q = balanced(t, p, '(', ')') if p is not None and e > 0 else -1
            if not k or q < 0:
                raise Unresolved(f'the use of {name} at {where} is no launch the step reads (its '
                                 'kernel bracket or its argument list does not close, or no '
                                 'argument list follows it in its statement)')
            kern, koff, args = k[0], m.start(), ' '.join(t[p + 1:q - 1].split())
        elif name.startswith('enqueue_function') and p is not None and \
                (q := balanced(t, p, '(', ')')) > 0 and (a := split_top(t[p + 1:q - 1])) and \
                not re.match(r'^[A-Za-z_]\w*\s*=(?!=)', a[0]):
            kern, koff = handle_kernel(s, m.start(), a[0], where)
            args = ', '.join(' '.join(x.split()) for x in a[1:])
        else:
            raise Unresolved(f'the use of {name} at {where} is no launch the step reads (the '
                             'pinned DeviceContext\'s ' + (
                                 f'{name} runs a function at {DISPATCH}device_context.mojo:' +
                                 ', :'.join(map(str, LAUNCHING[name])) if name in LAUNCHING
                                 else f'has no {name}') + '; the step reads a kernel launched '
                             'by its bracket or by the handle `compile_function` gives)')
        kind, n, off = kernel_at(s, koff, kern, (), graph)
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
        out.append((m.start(), args))
    return out


def pinned_files() -> dict[str, str]:
    """The pinned library's files the reader reads by their pinned meaning, path -> SHA-256
    (`PINNED_SRC`, `PINNED_FROM`, `PINNED_DIM`, `PINNED_NAMES`, `PINNED_DTYPE`, `PINNED_STD`,
    `PINNED_INT`), each digest the one the table was read at where it was (`PINNED_AT`,
    `pin_check`'s)."""
    return {rel: PINNED_AT.get(rel, d) for pins in (PINNED_SRC, PINNED_FROM, PINNED_DIM,
                                                    PINNED_NAMES, PINNED_DTYPE, PINNED_STD,
                                                    PINNED_INT)
            for rel, d in pins.values()}


def shadowed(at: Env, name: str, imported: bool = False) -> str | None:
    """Why the builtin name `name` (`DType`, a dtype of `WIDTH`; with `imported`, a name of
    `PINNED_NAMES` an import of the file may bind, `pinned_name`) is not the builtin at `at`, or
    None: a binding of it reaches `at` (`bound`: a declaration, an assignment or a parameter of a
    function that holds it, or an import that binds it at `at` by the scope rule, `import ... as
    name` included, a sibling function's none, `scoped`; with `imported`, a binding but an
    import), or the file defines a struct, trait or function of the name, or names a
    compile-time or run-time parameter `name:` anywhere (a struct's parameter included), or has a
    `*` import (`from m import *`) in a scope that holds the use that may bind it (`star_binds`
    at the use's offset: a sibling function's binds nothing there)."""
    s = at.src
    if (bound(at, name, True) and not imported) or (imported and valued(s, at.at, name)):
        return f'a binding or an import of {name} reaches its use in {s.where}'
    return file_binds(s, name, at.at)


def file_binds(s: Src, name: str, at: int | None = None) -> str | None:
    """`shadowed`'s reasons of the file, with no binding of the use's: a `*` import of the file
    of `s` that may bind `name` (`star_binds`; with `at`, a use's offset, only the `*` imports of
    the scopes that hold it, `stars_at`), or a struct, trait or function of the name the file
    defines, or a parameter `name:` it names; None for none. Each name's is computed once for `s`
    and the resolver it has (its `graph` and `peers`, compared by identity; another resolver
    computes them again), for each set of `*` imports a use sees."""
    key = (getattr(s, 'graph', None), getattr(s, 'peers', None))
    memo = getattr(s, 'file_binds', None)
    if memo is None or memo[0] is not key[0] or memo[1] is not key[1]:
        memo = s.file_binds = (key[0], key[1], {})
    if (k := (name, stars_at(s, at))) not in memo[2]:
        why = star_binds(s, name, at)
        if why is None and ((m := re.search(r'^[ \t]*(?:struct|trait|def|fn)[ \t]+' +
                                            re.escape(name) + r'\b', s.t, re.M)) or
                            (m := re.search(r'[\[(,][ \t\n]*' + re.escape(name) +
                                            r'[ \t]*:(?!=)', s.t))):
            why = f'{s.where}:{s.line(m.start()) + 1} defines or binds {name}'
        memo[2][k] = why
    return memo[2][k]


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
    module, an `as` alias), or that module a file of the trees read (`pin_check`): the pinned
    module (`std_names`) is what that import reaches."""
    if name not in STD:
        return (f'the pinned standard library\'s {name} is not read: no pinned prelude, std.math, '
                'std.random and range.mojo read')
    s = at.src
    if not STD[name]:
        return shadowed(at, name)
    return pin_check(at, name, (STD[name],), PINNED_STD[STD_DEFINED[name]])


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
    if (pin := PINNED_NAMES.get(name)) is None:
        return (f'the import in {s.where} binds {name}, of which the pinned library has no '
                'definition by that name')
    why = pin_check(at, name, None, pin, toolchain=False)
    return why and (why if why.startswith('the import') else
                    f'not the pinned library\'s there: {why}')


def pin_check(at: Env, name: str, mods, pin: tuple[str, str], toolchain: bool = True
              ) -> str | None:
    """Why the name `name` at `at` is not the pinned library's, or None: the one check every
    name the reader reads by its pinned meaning goes through (the types of `PINNED_SRC`, `Dim`,
    the standard library's of `STD_IMPORTED`, `PINNED_NAMES`). A value binding, definition,
    parameter or `*` import of it competes (`shadowed` with `imported`); or the import that binds
    it at `at` by the scope rule (`Graph.binds`: the innermost scope's that imports it, a sibling
    function's none) is not `from <m> import <name>` for a module `m` of `mods` (None: any import
    `Graph.origin` follows, a `*` one included): none, two of different targets in one scope, a
    branch suite's, another module's, an `as` alias; or
    the file that import reaches through the imports and re-exports (`Graph.origin` over the
    resolver of the files read, `Src.graph`) is not the pinned file `pin` (its path) at the
    digest the table was read at (`PINNED_AT`, else `pin`'s; the digest order.tsv records, the
    witness step's `Checked`, else that of the text read): a local file that shadows the module
    (`Graph.module` looks in the importing file's directory first), or another file, is named,
    and so is the name when that file defines none of it and no import in it reaches one
    (`Graph.origin`'s `other`).
    With `toolchain`, an import whose module has no file in the trees read is the toolchain's
    (the pinned file read from the library at its digest by `pinned_table` or `std_names`; in a
    run with a library the trees hold the pinned modules of `PINNED_FROM`, so it is one only
    where they hold none: a self-test's trees of no library, or the standard library, whose
    files are no tree's)."""
    s = at.src
    if (why := shadowed(at, name, True)):
        return why
    g = graph_of(s)
    got = g.binds(s.where, at.at)[0].get(name, '') if mods is not None else None
    if mods is not None and not (isinstance(got, tuple) and got[1] == name and got[0] in mods):
        return (f'the import that binds {name} at its use in {s.where} is ' + (
            'none (no import of it in a scope that holds the use)' if got == '' else
            'one of two of different targets in one scope' if got is None else
            'a branch suite\'s, read outside the suite' if got == 'branch' else
            f'`from {got[0]} import {got[1]}`') + ', not ' +
            ' or '.join(f'`from {m} import {name}`' for m in mods))
    f = g.module(got[0], s.where) if got else None
    if toolchain and got and f is None:
        return None
    o = g.origin(s.where, name, at=at.at)
    # the digest order.tsv records where the resolver reads through it (`Checked`'s `reads`)
    recs = getattr(g.files, 'reads', None)
    d = (recs.get(o[0]) if recs is not None else sha(g.text(o[0]) or '')) \
        if isinstance(o, tuple) else None
    want = PINNED_AT.get(pin[0], pin[1])
    if o == (pin[0], name) and d == want:
        return None
    if o == 'other' and got and f:      # the file reached, and the name it does not give
        return (f'the import in {s.where} binds {name}, which neither the file it reaches nor '
                f'an import in that file defines (from {got[0]}, the file {f}), not the pinned '
                f'{pin[0]} at {want[:16]}')
    return (f'the import in {s.where} binds {":".join(o) if isinstance(o, tuple) else o}'
            f'{" at digest " + d[:16] if d else ""}'
            f'{" (from " + got[0] + (", the file " + f if f else "") + ")" if got else ""}, not '
            f'the pinned {pin[0]} at {want[:16]}')


def dim_pinned(at: Env) -> str | None:
    """Why the name `Dim` at `at` is not the pinned library's `Dim` (`PINNED_DIM`), or None: a
    value binding, definition, parameter or `*` import of it competes (`shadowed` with
    `imported`), or the import that binds it at `at` by the scope rule (`Graph.binds`: the
    innermost scope's that imports it, a sibling function's none) is not `from max.gpu.host
    import Dim` (`DIM_FROM`, the pinned module that re-exports the pinned file's): none, two of
    different targets in one scope, a branch suite's, another module's, an `as` alias; or the file
    that import reaches not the pinned one (`pin_check`)."""
    return pin_check(at, 'Dim', (DIM_FROM,), PINNED_DIM['Dim'])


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


def stars_at(s: Src, at: int | None = None) -> tuple:
    """The `*` import statements of the file of `s` (any `from m import *`, one after a `;`
    included), each as `MOJO_IMPORT`'s match; with `at`, a use's code offset, only those of the
    scopes that hold it: none in a function's or a type's body (`Graph.walls`, the scopes the
    resolver's named imports are read by too, `Graph.held`, `graph_of`) that does not hold `at`,
    so a sibling function's or type's is not one (a branch suite's is, as `Graph.binds` reads
    one outside it)."""
    if (ms := getattr(s, 'star_imports', None)) is None:
        ms = s.star_imports = tuple(m for m in MOJO_IMPORT.finditer(s.ts)
                                    if re.search(r'\bimport\s+\(?\s*\*', s.ts[m.start():m.end()]))
    if at is None or not ms:
        return ms
    g = graph_of(s)
    out = [x for x in g.walls(s.where) if not x[1] <= at < x[2]]
    return tuple(m for m in ms if not any(x[1] <= m.start() < x[2] for x in out))


def star_binds(s: Src, name: str, at: int | None = None) -> str | None:
    """Why a `*` import of the file of `s` may bind `name`, or None: one of a module of no file
    the step reads (`graph_of`; any statement `from m import *`, one after a `;` included), or of
    a file that defines, imports or re-exports it (`Graph.origin` not `other`) or whose own `*`
    imports may, transitively; with `at`, a use's offset, only the file's `*` imports of the
    scopes that hold the use (`stars_at`)."""
    ms = list(stars_at(s, at))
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
