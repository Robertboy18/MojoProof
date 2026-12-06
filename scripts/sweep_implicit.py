"""The implicit calls of a function's body (sweep_complete.py's `items`, kind `implicit`): the forms
of Mojo that call a method of a value with no call written, each an item of how the body completes
as a written call is (`sweep_complete.completion`). The forms (`forms`), in a statement that runs
at the test's run:

- a subscript `x[i]` (`__getitem__`), a subscript assigned or updated, `x[i] = v`, `x[i] += v`
  (`__setitem__`, after the right side: keyed after the statement's end, so after the right side's
  calls and the update's method; its value an operand, an update's result a value of no type read;
  an update reads the cell first, `__getitem__`, keyed before the update's method), its receiver a
  value (a type's or a function's parameter list, `List[Int]`,
  `ctx.enqueue_create_buffer[DType.float32](n)`, is none);
- a binary operator (`+` `-` `*` `/` `//` `%` `**` `<<` `>>` `&` `|` `^` `@`), a comparison (`==`
  `!=` `<` `>` `<=` `>=`, `is`, `is not`), a membership test (`in`, `not in`: the right operand's
  `__contains__`), a unary operator (`-` `+` `~`), and the truth of one value (`__bool__`: the
  operand of `not`, of `and` and of `or`, the condition of an `if`, `elif` or `while` header and of
  a conditional expression);
- an augmented assignment (`x += v`, each `op=`: `__iadd__` and the others);
- a `for` loop's iteration over its iterable (`__iter__`, then the iterator's `__next__`, two
  forms at the iterable's end, `xs.__iter__` and `xs.__iter__().__next__`, the second returning
  where the first does by constant operands, else of unknown completion: the iterator's type is
  not read), but over the pinned `range` (`sweep_complete.pinned_call` of `range` where it is
  written: the standard library's range, std/builtin/range.mojo at modular 483e1348, iterates an
  integer range, both read as returning);
- a list, dict or set literal (`[a, b]`, `{k: v}`: the collection's construction).

Each form's completion (`forms`' verdict): it returns when every operand is constant (a number, a
string, `True`, `False`, `None`, a name bound by `comptime` or `alias`, a compile-time parameter,
the name of a type, a function or a module, and groups and subscripts of these with no call); it is
pinned when its receiver (the left operand, the right one of `in`, a unary operator's, a
subscript's, an iterable's) is a value whose type `Src.type_of` reads as a pinned type at its digest
(`DeviceContext`, `DeviceBuffer`, `HostBuffer`: the pinned file defines the method, else the form
does not compile), in a file with no `__extension`, and every other operand is pinned or constant
(a setter's value a pinned float cast's result too, `float`: `HostBuffer.__setitem__` takes a
`Scalar[dtype]`, host_buffer.mojo :229 at modular 483e1348); or when its receiver is a value of
the pinned `Int` (`Src.type_of`: an `Int`-typed binding, an `Int` expression's declaration, a `for`
target over the pinned `range`; `int` at the run, `cint` for a compile-time parameter or a
`comptime` or `alias` name of type `Int`, a constant), its method one the table reads from the
pinned SIMD (`sweep_scope.INT_METHODS`: the operators, comparisons and truth value), and every
other operand an `Int` value, run-time or compile-time, or an integer literal (`lit`: a constant of
another type could resolve the form to its own reflected method, `__radd__`); a pinned type's
receiver takes these operands too; an integer literal on the left of a run-time `Int` (`2 * x`)
is pinned as the `Int`'s reflected method (`sweep_scope.INT_REFLECTED`:
`IntLiteral`'s operators take only an `IntLiteral`, int_literal.mojo :183, so the call is
`x.__rmul__(2)`), its label `x.__rmul__`; a value of a pinned float cast (`float`: one call
`Float64(i)` of a name of `sweep_scope.FLOATS`, the prelude's, in a file with no `__extension`, a
constructor's result being of its type) is a receiver of the pinned SIMD too, its method one of
`INT_METHODS` and every other operand such a value of its dtype (`FLOAT_DTYPES`: `Float32(i) *
Float64(i)` is of unknown completion), a floating-point literal (`flit`) or an integer literal
(`FLOAT_KINDS`): `Float64(i) * 0.5` is pinned as `Float64(i).__mul__`. An integer literal
(`lit`) is a literal's token, a name bound by `comptime` or `alias` to one with no type written, or
a group of these under the operators by which an `IntLiteral` gives an `IntLiteral` (`+` `-` `*`
`//` `%` `<<` `>>` `&` `|` `^` `~`: Mojo/stdlib/std/builtin/int_literal.mojo :165, :174, :183, :192,
:227, :261, :362, :384, :406, :428, :450, :472, :494 at modular 483e1348, each taking
`IntLiteral[_]`), an `IntLiteral` being materialized as `Int` (`@__nonmaterializable(Int)`, :18);
otherwise it is of unknown completion (`Dict.__getitem__` raises on a missing key,
Mojo/stdlib/std/collections/dict.mojo :891 at modular 483e1348; a `List`, or an `Int` the reader
does not bind, is no pinned type here). An operand is read by the tokens next to the form (a name, a
dotted name, a literal, a bracketed group, each with its trailing calls, subscripts and attributes:
a call's or a subscript's result is a value of no type read, so of unknown completion); a binary
operator's left operand is the longest run before it of operands under operators that bind tighter,
or as tight and left associative, with their unary operators, by Mojo's precedence (`PREC`, from the
manual's table: `a * 9 * b` is `(a * 9) * b`, its label `(a * 9).__mul__`; `x + 1 < 2` is `(x + 1) <
2`, its label `(x + 1).__lt__`; a chained comparison `a < b < c` its two, `a.__lt__` and `b.__lt__`,
joined by an `and` as a written one is, so the ones after the first run only sometimes,
`sweep_flow.chained`); its right operand is the longest run after it of operands under operators
that bind tighter, with their unary operators (`Statement.right_of`: `a + b * c` is `a + (b * c)`,
the `+` read on `b * c` and the `*` on `b`; `1 < 2 * h` compares `1` with `2 * h`, an integer
literal on the left of an `Int` compared, of unknown completion). An operand is an `Int` value
too where it is a group of `Int` values (at least one) and integer literals under operators each
of whose methods on `Int` the pinned SIMD declares `-> Self` (`sweep_scope.INT_SELF`, which
`int_table` checks), with no call (`int_kind`: `int` with a run-time value in it, else `cint`):
`(h + 2 - 3)` of `(h + 2 - 3) // stride`. Each form is ordered by the end
of its operands (its key), before a call whose arguments hold it, and after a call that ends where
its operands do (its offset their last character's: `f(x) + g()` reads `g` before the `+`, as it
runs).

Not scanned (no item; each a method the toolchain may call with no form written, listed as the
least sure): the destructor of a value at its last use (`__del__`), a copy or a move of a value
(`__copyinit__`, `__moveinit__`: an assignment, an argument, a `return`, a transfer `x^`), an
argument's implicit conversion (an `@implicit` constructor), a `with` statement's `__exit__`,
unpacking (`*xs`, `a, b = t`), and a property's or a dynamic attribute's accessor
(`__getattr__`, `__setattr__`)."""
import re

# a token of a statement in a body's logical view (strings' contents blanked: a string is its
# quotes; a backquoted MLIR name one token too)
TOKEN = re.compile(r'(?P<num>0[xXoObB][0-9A-Fa-f_]+|(?:\d[\d_]*(?:\.(?![A-Za-z_])[\d_]*)?|'
                   r'\.\d[\d_]*)(?:[eE][-+]?\d+)?)|(?P<str>"[^"\n]*"|\'[^\'\n]*\'|`[^`\n]*`)|'
                   r'(?P<name>[A-Za-z_]\w*)|(?P<op>\*\*=|//=|<<=|>>=|->|:=|\*\*|//|<<|>>|==|!=|'
                   r'<=|>=|[-+*/%&|^@]=|[-+*/%&|^@<>~=.,:;()\[\]{}!])')
BINARY = {'+': '__add__', '-': '__sub__', '*': '__mul__', '/': '__truediv__',
          '//': '__floordiv__', '%': '__mod__', '**': '__pow__', '<<': '__lshift__',
          '>>': '__rshift__', '&': '__and__', '|': '__or__', '^': '__xor__', '@': '__matmul__',
          '==': '__eq__', '!=': '__ne__', '<': '__lt__', '>': '__gt__', '<=': '__le__',
          '>=': '__ge__', 'is': '__is__', 'is not': '__isnot__', 'in': '__contains__',
          'not in': '__contains__'}
UNARY = {'-': '__neg__', '+': '__pos__', '~': '__invert__'}
AUGMENTED = {o + '=': '__i' + BINARY[o][2:] for o in
             ('+', '-', '*', '/', '//', '%', '**', '<<', '>>', '&', '|', '^', '@')}
# the operators by which integer literals give an integer literal (the module's docstring)
LIT_OPS = ('+', '-', '*', '//', '%', '<<', '>>', '&', '|', '^', '~', '(', ')')
# the binary operators' precedence, Mojo's, from its manual's table at modular 483e1348
# (Mojo/docs/site/manual/operators.mdx :409-430: `**` :417, the unary prefix operators :418, which
# bind tighter than every binary operator but `**`, `* @ / // %` :419, then `+ -`, `<< >>`, `&`,
# `^`, `|`, and the comparisons, membership and identity tests at one level, :425, `not in` read
# at its `not` and `is not` at its `is`): the left operand of one is the longest run before it of
# operands under operators that bind tighter, or as tight and left associative, and the unary
# operators on them (`forms`' `left_of`: `a * 9 * b` is `(a * 9) * b`, `x + 1 < 2` is
# `(x + 1) < 2`); `**` groups from the right (:97, `a ** b ** c` is `a ** (b ** c)`), and the
# comparisons chain (:160, :170: `a < b < c` is `(a < b) and (b < c)`, its middle operand run
# once), so neither takes a run of its own level
COMPARE = -1
PREC = {'==': COMPARE, '!=': COMPARE, '<': COMPARE, '<=': COMPARE, '>': COMPARE, '>=': COMPARE,
        'in': COMPARE, 'is': COMPARE, '|': 0, '^': 1, '&': 2, '<<': 3, '>>': 3, '+': 4, '-': 4,
        '*': 5, '/': 5, '//': 5, '%': 5, '@': 5, '**': 7}
# the words that are no operand (a statement's keywords, the word operators)
WORDS = {'and', 'or', 'not', 'in', 'is', 'if', 'elif', 'else', 'for', 'while', 'return', 'raise',
         'var', 'ref', 'comptime', 'alias', 'with', 'as', 'pass', 'break', 'continue', 'from',
         'import', 'try', 'except', 'finally', 'def', 'fn', 'struct', 'trait', 'lambda', 'yield',
         'del', 'mut', 'owned', 'deinit', 'read', 'out', 'inout', 'borrowed', 'raises', 'await'}
CONSTANT_WORDS = ('True', 'False', 'None')
# the bounds of the operand of `not`, `and`, `or` and a conditional expression's condition
BOOL_STOP = {'and', 'or', 'not', 'if', 'else', 'for', 'return', 'raise', ',', ':', '=', ';', '->',
             ':=', *AUGMENTED}
RETURNS, PINNED, UNKNOWN = 'returns', 'pinned', 'unknown'
# the operand kinds that are constant (`forms`): a constant, one integer literal (`lit`), a
# compile-time `Int` (`cint`: a compile-time parameter, or a `comptime` or `alias` name, whose type
# `Src.type_of` reads as the pinned `Int`), and one floating-point literal (`flit`)
CONST = ('const', 'lit', 'cint', 'flit')
# the operand kinds of the pinned `Int` (`int_kind`): a run-time value, a compile-time one, an
# integer literal (an `IntLiteral` materialized as `Int` where it meets one)
INT_KINDS = ('int', 'cint', 'lit')
# the operand kinds a value of a pinned float cast (`float`: `sweep_scope.FLOATS`) takes as its
# operator's other operand: such a value, a floating-point literal and an integer literal, each
# made the value's own type by the pinned SIMD's implicit constructors from `FloatLiteral` and
# `IntLiteral` (Mojo/stdlib/std/simd.mojo :1103-1104 and :944-945 at modular 483e1348, neither
# `raises`), so the operator is the SIMD method on two values of one float type; not an `Int`
# (SIMD's implicit constructor from a scalar, :1019-1020, takes only its own dtype)
FLOAT_KINDS = ('float', 'flit', 'lit')
# the dtype of each pinned float cast's value (`sweep_scope.FLOATS`: each a `Scalar` of its dtype,
# Mojo/stdlib/std/simd.mojo :218, :220, :222, :224 at modular 483e1348): a binary operator on
# two casts' values is the SIMD method only where their dtypes are one (`__mul__(self, rhs:
# Self)`, :1261, its implicit constructor from a scalar taking `Scalar[Self.dtype]` only,
# :1020), so `Float32(i) * Float64(i)` is of unknown completion
FLOAT_DTYPES = {'BFloat16': 'bfloat16', 'Float16': 'float16', 'Float32': 'float32',
                'Float64': 'float64'}
# an integer literal (decimal, hexadecimal, octal or binary)
INT_LITERAL = re.compile(r'0[xX][0-9A-Fa-f_]+|0[oO][0-7_]+|0[bB][01_]+|\d[\d_]*')


class Tok:
    """A token: its kind (`TOKEN`'s group), its text and its offsets in the view."""
    __slots__ = ('kind', 'text', 'a', 'b')

    def __init__(self, kind: str, text: str, a: int, b: int):
        self.kind, self.text, self.a, self.b = kind, text, a, b


def tokens(view: str, a: int, b: int) -> list[Tok]:
    """The tokens of `view[a:b]`, each by its offsets in `view`."""
    return [Tok(m.lastgroup, m.group(), m.start(), m.end()) for m in TOKEN.finditer(view, a, b)]


def ends_operand(t: Tok | None) -> bool:
    """Whether the token `t` ends an operand (a binary operator or a subscript may follow)."""
    return t is not None and (t.kind in ('num', 'str') or t.kind == 'name' and
                              t.text not in WORDS or t.text in (')', ']', '}'))


def int_kind(ts: list[Tok], kind_of, call_of=None) -> str | None:
    """The kind of the tokens `ts` as an `Int` expression (`INT_KINDS`), or None for none: integer
    literals, names `kind_of` reads as `int`, `cint` or `lit`, and groups of these under operators
    each of whose methods on `Int` the pinned SIMD declares `-> Self` (`sweep_scope.INT_SELF`, and
    each one of `LIT_OPS`; `-` the binary `__sub__` or the unary `__neg__`), with no call but the
    calls `call_of(name, count)` accepts (a name and its count of arguments: a function whose
    result is of its arguments' kind, the pinned `ceildiv`; None: none), each argument such an
    expression: `int` where one name is `int` (a run-time `Int`), else `cint` where one is `cint`
    (a compile-time one), else `lit` (literals only: each operation of two literals an
    `IntLiteral`; any other operation one of an `Int`, the literal materialized as `Int`, so an
    `Int`); None where no operand is seen, a literal, a name or a call (`()`, the empty tuple,
    Mojo/stdlib/test/builtin/test_tuple.mojo :234 at modular 483e1348)."""
    from sweep_scope import INT_SELF
    kinds: set[str] = set()
    x, seen = 0, False
    while x < len(ts):
        t, p = ts[x], ts[x - 1] if x else None
        x += 1
        if t.kind == 'num' and INT_LITERAL.fullmatch(t.text):
            seen = True
            continue
        if t.kind == 'name' and t.text not in WORDS and t.text not in CONSTANT_WORDS:
            if x < len(ts) and ts[x].text == '(' and call_of is not None:
                args, depth, y = [[]], 0, x + 1
                while y < len(ts) and (depth or ts[y].text != ')'):
                    depth += (ts[y].text in ('(', '[', '{')) - (ts[y].text in (')', ']', '}'))
                    if ts[y].text == ',' and not depth:
                        args.append([])
                    else:
                        args[-1].append(ts[y])
                    y += 1
                ks = [int_kind(g, kind_of, call_of) for g in args]
                if y == len(ts) or None in ks or not call_of(t, len(args)):
                    return None
                kinds.update(ks)
                x, seen = y + 1, True
                continue
            k = kind_of(t)
            if k not in INT_KINDS:
                return None
            kinds.add(k)
            seen = True
            continue
        if t.text in ('(', ')'):
            if t.text == '(' and ends_operand(p):
                return None              # a call
            continue
        unary = not ends_operand(p)
        if t.kind != 'op' or (UNARY.get(t.text) if unary else BINARY.get(t.text)) \
                not in INT_SELF or t.text not in LIT_OPS:
            return None
    return next((k for k in INT_KINDS if k in kinds), 'lit') if seen else None


class Statement:
    """A statement's tokens with their brackets matched (`close`, `open`) and each token's
    innermost open bracket (`encl`, -1 at the top)."""

    def __init__(self, ts: list[Tok]):
        self.ts, n = ts, len(ts)
        self.close, self.open, self.encl = [n] * n, [-1] * n, [-1] * n
        stack: list[int] = []
        for x, t in enumerate(ts):
            self.encl[x] = stack[-1] if stack else -1
            if t.text in ('(', '[', '{'):
                stack.append(x)
            elif t.text in (')', ']', '}') and stack:
                o = stack.pop()
                self.close[o], self.open[x] = x, o
                self.encl[x] = stack[-1] if stack else -1

    def left_start(self, j: int) -> int:
        """The index of the first token of the operand that ends at token `j` (a name, a dotted
        name, a literal or a group, each with its trailing calls, subscripts and attributes)."""
        ts, i = self.ts, j
        while i >= 0:
            if ts[i].text in (')', ']', '}'):
                o = self.open[i]
                if o < 0:
                    return i + 1
                if o > 0 and ends_operand(ts[o - 1]) and ts[o].text != '{':
                    i = o - 1
                    continue
                return o
            if ts[i].kind in ('name', 'num', 'str') and ts[i].text not in WORDS:
                if i > 1 and ts[i - 1].text == '.' and ends_operand(ts[i - 2]):
                    i -= 2
                    continue
                return i
            return i + 1
        return 0

    def right_end(self, i: int) -> int:
        """The index after the operand that starts at token `i` (a name, a literal or a group,
        then its trailing calls, subscripts and attributes); `i` for none there."""
        ts = self.ts
        if i >= len(ts):
            return i
        if ts[i].text in ('(', '[', '{'):
            i = self.close[i] + 1
        elif ts[i].kind in ('name', 'num', 'str') and ts[i].text not in WORDS:
            i += 1
        else:
            return i
        while i < len(ts):
            if ts[i].text in ('(', '['):
                i = self.close[i] + 1
            elif ts[i].text == '.' and i + 1 < len(ts) and ts[i + 1].kind == 'name':
                i += 2
            else:
                break
        return min(i, len(ts))

    def right_of(self, r: int, p: int | None, end: int) -> int:
        """The index after the right operand that starts at token `r` of a binary operator of
        precedence `p` (`PREC`; None: the one operand there, `right_end`), before token `end`:
        the longest run from `r` of operands under operators that bind tighter than `p`, with
        the unary operators on them, and `**` after its operand (it groups from the right:
        `a ** b ** c` is `a ** (b ** c)`); an operator as tight as `p` ends it (left associative,
        or a comparison: comparisons chain), so `1 < 2 * h` compares `1` with `2 * h`, and
        `a - b + c` subtracts `b`."""
        ts, e = self.ts, self.right_end(r)
        while p is not None and r < e < end:
            q = ts[e].text
            if not (q in PREC and (PREC[q] > p or q == '**')):
                break
            f = e + 1
            while f < end and ts[f].text in UNARY and not ends_operand(ts[f - 1]):
                f += 1
            g = self.right_end(f)
            if g == f or g > end:
                break
            e = g
        return e

    def bool_left(self, x: int) -> int:
        """The start of the operand of the word operator at token `x` that ends before it."""
        i = x - 1
        while i >= 0:
            t = self.ts[i]
            if t.text in (')', ']', '}') and self.open[i] >= 0:
                i = self.open[i] - 1
                continue
            if t.text in ('(', '[', '{') or t.text in BOOL_STOP or t.text in WORDS:
                return i + 1
            i -= 1
        return 0

    def bool_right(self, x: int) -> int:
        """The end of the operand of the word operator at token `x` that starts after it."""
        i = x + 1
        while i < len(self.ts):
            t = self.ts[i]
            if t.text in ('(', '[', '{'):
                i = self.close[i] + 1
                continue
            if t.text in (')', ']', '}') or t.text in BOOL_STOP or \
                    t.text in WORDS and t.text not in ('in', 'is'):
                return i
            i += 1
        return len(self.ts)

    def single(self, i: int, j: int) -> bool:
        """Whether tokens `i` to `j` are one operand (no operator between its parts)."""
        return j > i and self.right_end(i) == j


def forms(view: str, a: int, b: int, kind_of, pinned_name) -> list[tuple[int, int, str, str]]:
    """The implicit calls of the statement `view[a:b]` (a body's logical view, strings blanked),
    each (its key, the end of its operands; its offset; its label, `<receiver>.<method>`; its
    verdict, `RETURNS`, `PINNED` or `UNKNOWN`), the forms of the module's docstring. `kind_of`
    reads a name token as `type` (a type's, a function's or a module's name, an import's: a
    subscript of it is its parameter list), `const` (a compile-time value: a subscript of it with
    a value in its brackets is an index at the run), `cint` (a compile-time value of the pinned
    `Int`, a constant too), `lit` (an integer literal's `comptime` or `alias` name), `pinned` (a
    value of a pinned type), `int` (a value of the pinned `Int`) or `value` (any other value);
    `pinned_name(tok)`: whether the name written at the token is the pinned library's (`range`,
    a float cast of `sweep_scope.FLOATS`). An operand that is one integer literal is `lit`, one
    floating-point literal `flit`, each a constant; one call of a pinned float cast (`Float64(i)`)
    is `float`, a value of the pinned SIMD (a constructor's result is of its type, whichever
    overload the call takes); one of operators and brackets alone (`()`, the empty tuple) is
    `value`, never a literal. A decorator's statement (`@...`) has none."""
    from sweep_scope import FLOATS, INT_METHODS, INT_REFLECTED
    ts = tokens(view, a, b)
    if not ts or ts[0].text == '@':
        return []
    st, out, n = Statement(ts), [], len(ts)
    colon = n - 1 if ts[-1].text == ':' else n

    def text(i: int, j: int) -> str:
        return ' '.join(view[ts[i].a:ts[j - 1].b].split())[:40] if j > i else '?'

    def operand(i: int, j: int) -> str:
        """`const`, `lit`, `flit`, `cint`, `int`, `float`, `pinned` or `value`: the operand of
        tokens `i` to `j`."""
        if j <= i:
            return 'value'
        if j - i == 1 and ts[i].kind == 'num':
            return 'lit' if INT_LITERAL.fullmatch(ts[i].text) else 'flit'
        if ts[i].text in FLOATS and j - i > 2 and ts[i + 1].text == '(' and \
                st.close[i + 1] == j - 1 and kind_of(ts[i]) == 'type' and pinned_name(ts[i]):
            return 'float'               # a pinned float cast's result
        if j - i == 1 and ts[i].kind == 'name':
            return 'const' if ts[i].text in CONSTANT_WORDS else \
                'value' if ts[i].text in WORDS else const(kind_of(ts[i]))
        if (k := int_kind(ts[i:j], kind_of)) in ('int', 'cint'):
            return k
        if all(t.kind == 'op' for t in ts[i:j]):
            return 'value'               # no operand: `()`, the empty tuple, no literal
        lit = all(t.text in LIT_OPS if t.kind == 'op' else t.kind == 'num' and
                  INT_LITERAL.fullmatch(t.text) or t.kind == 'name' and kind_of(t) == 'lit'
                  for t in ts[i:j])
        for x in range(i, j):
            t = ts[x]
            if t.text == '(' and x > i and ends_operand(ts[x - 1]):
                return 'value'           # a call's result
            if t.text == 'for':
                return 'value'           # a comprehension
            if t.kind == 'name' and t.text not in CONSTANT_WORDS and \
                    not (x > i and ts[x - 1].text == '.'):
                if t.text in WORDS:
                    if t.text in ('and', 'or', 'not', 'if', 'else', 'in', 'is'):
                        continue         # read as the forms they are
                    return 'value'
                if const(kind_of(t)) not in CONST:
                    return 'value'
        return 'lit' if lit else 'const'

    def const(k: str) -> str:
        return 'const' if k == 'type' else k

    def left_of(x: int, p: int | None) -> int:
        """The first token of the left operand of the binary operator at token `x` of
        precedence `p` (`PREC`; None: the one operand before it): the longest run before it of
        operands under operators that bind tighter than `p`, or as tight where `p` is left
        associative and no comparison (`COMPARE`: comparisons chain), and the unary operators
        on them (each binds tighter than any binary operator but `**`, whose left operand is the
        one before it: `-a ** b` is `-(a ** b)`)."""
        s = st.left_start(x - 1)
        while p is not None and ts[x].text != '**' and s >= 1:
            q, r = ts[s - 1].text, ts[s - 2] if s >= 2 else None
            if q in UNARY and not ends_operand(r):
                s -= 1
            elif q in PREC and ends_operand(r) and \
                    (PREC[q] > p or PREC[q] == p != COMPARE):
                s = st.left_start(s - 2)
            else:
                break
        return s

    def has_value(i: int, j: int) -> bool:
        return any(t.kind == 'name' and t.text not in WORDS and t.text not in CONSTANT_WORDS and
                   not (x > i and ts[x - 1].text == '.') and
                   kind_of(t) in ('value', 'pinned', 'int') for x, t in enumerate(ts[i:j], i))

    def verdict(recv: str, others: list[str], method: str = '') -> str:
        if recv in CONST and all(o in CONST for o in others):
            return RETURNS
        if recv == 'pinned' and all(o in CONST + ('pinned', 'int') or
                                    o == 'float' and method == '__setitem__' for o in others):
            return PINNED
        if recv in ('int', 'cint') and method in INT_METHODS and \
                all(o in INT_KINDS for o in others):
            return PINNED
        if recv == 'float' and method in INT_METHODS and all(o in FLOAT_KINDS for o in others):
            return PINNED
        return UNKNOWN

    def add(i: int, j: int, at: int, label: str, v: str) -> None:
        # a form of the operand tokens i to j (its operator at the offset `at`): keyed by the
        # operands' end, its offset their last character's (after a call that ends there)
        k = ts[j - 1].b if j > i else at + 1
        out.append((k, k - 1, label, v))

    def truth(i: int, j: int, at: int) -> None:
        if st.single(i, j):
            add(i, j, at, text(i, j) + '.__bool__', verdict(operand(i, j), [], '__bool__'))
    aug = next((x for x, t in enumerate(ts) if t.text in AUGMENTED and st.encl[x] < 0), None)
    loop_in = next((x for x in range(1, n) if ts[x].text == 'in' and st.encl[x] < 0), None) \
        if ts[0].text == 'for' else None
    if ts[0].text in ('if', 'elif', 'while'):
        truth(1, colon, ts[0].a)
    for x, t in enumerate(ts):
        prev = ts[x - 1] if x else None
        nxt = ts[x + 1] if x + 1 < n else None
        if t.text == '[' and ends_operand(prev):
            y = st.close[x]
            s0 = st.left_start(x - 1)
            follow = ts[y + 1].text if y + 1 < n else ''
            chain = all(ts[z].kind == 'name' or ts[z].text == '.' for z in range(s0, x))
            dotted = chain and x - s0 > 1
            inner = operand(x + 1, y) if y > x + 1 else 'const'
            if prev.kind == 'name' and chain:
                k = kind_of(ts[s0]) if ts[s0].text not in CONSTANT_WORDS else 'const'
                if k == 'type':
                    continue             # a type's or a function's parameter list
                if k in CONST:
                    if follow in ('(', '.') or not has_value(x + 1, y):
                        continue         # a parameter list, or a constant's subscript
                    add(s0, min(y + 1, n), t.a, text(s0, x) + '.__getitem__', UNKNOWN)
                    continue
                if follow == '(' and dotted:
                    continue             # a method's compile-time parameters
                recv = 'value' if dotted else k
            elif follow == '(' and prev.kind == 'name' and x > 1 and ts[x - 2].text == '.':
                continue                 # a method's compile-time parameters (`S[1].f[N=2](x)`)
            else:
                recv = 'const' if prev.kind == 'str' else 'value'
            if follow == '=' or follow in AUGMENTED:
                if follow in AUGMENTED:  # an update reads the cell first: its getter
                    add(s0, min(y + 1, n), t.a, text(s0, x) + '.__getitem__',
                        verdict(recv, [inner]))
                # the setter, after the right side's calls and an update's method (keyed after
                # the statement's end); its value the right side, an update's result a value
                k = ts[n - 1].b + 1
                out.append((k, k - 2, text(s0, x) + '.__setitem__',
                            verdict(recv, [inner, operand(y + 2, n) if follow == '=' else
                                           'value'], '__setitem__')))
            else:
                add(s0, min(y + 1, n), t.a, text(s0, x) + '.__getitem__', verdict(recv, [inner]))
        elif t.text in ('[', '{') and not ends_operand(prev):
            if st.encl[x] >= 0 and ts[st.encl[x]].text == '[' and \
                    ends_operand(ts[st.encl[x] - 1] if st.encl[x] else None):
                continue                 # a parameter list's own (`Dict[K, List[V]]`)
            y = st.close[x]
            what = 'a list literal' if t.text == '[' else 'a dict or set literal'
            add(x, min(y + 1, n), t.a, what,
                RETURNS if y == x + 1 or operand(x + 1, y) in CONST else UNKNOWN)
        elif x == aug:
            recv = 'value' if any(z.text == '[' for z in ts[:x]) else operand(0, x)
            add(0, n, t.a, text(0, x) + '.' + AUGMENTED[t.text],
                verdict(recv, [operand(x + 1, n)], AUGMENTED[t.text]))
        elif x == loop_in:
            if nxt is not None and nxt.text == 'range' and pinned_name(nxt) and \
                    x + 2 < colon and ts[x + 2].text == '(' and st.close[x + 2] == colon - 1:
                for m in ('__iter__', '__iter__().__next__'):
                    add(x + 1, colon, nxt.a, 'range(...).' + m, RETURNS)
            else:
                v = verdict(operand(x + 1, colon), [])
                add(x + 1, colon, t.a, text(x + 1, colon) + '.__iter__', v)
                add(x + 1, colon, t.a, text(x + 1, colon) + '.__iter__().__next__',
                    RETURNS if v == RETURNS else UNKNOWN)
        elif t.text in ('and', 'or'):
            for i, j in ((st.bool_left(x), x), (x + 1, st.bool_right(x))):
                if st.single(i, j):
                    add(i, j, ts[i].a, text(i, j) + '.__bool__',
                        verdict(operand(i, j), [], '__bool__'))
        elif t.text == 'not':
            if ends_operand(prev) and nxt is not None and nxt.text == 'in':
                e = st.right_of(x + 2, PREC.get('in'), colon)
                add(x + 2, e, t.a, (text(x + 2, e) if e == st.right_end(x + 2) else
                                    f'({text(x + 2, e)})') + '.__contains__',
                    verdict(operand(x + 2, e), [operand(left_of(x, PREC.get('in')), x)]))
            elif not (prev is not None and prev.text == 'is'):
                truth(x + 1, st.bool_right(x), t.a)
        elif t.text == 'if' and x > 0:
            e = next((z for z in range(x + 1, n) if ts[z].text == 'else' and
                      st.encl[z] == st.encl[x]), n)
            truth(x + 1, e, t.a)
        elif t.text in BINARY and ends_operand(prev):
            name = 'is not' if t.text == 'is' and nxt is not None and nxt.text == 'not' \
                else t.text
            if t.text == '^' and (nxt is None or nxt.text in (')', ',', ']', '}', ':', '=',
                                                              ';')):
                continue                 # a transfer, `x^` (a move: not scanned)
            r0 = x + (2 if name == 'is not' else 1)
            while r0 < n and (ts[r0].text in UNARY and not ends_operand(ts[r0 - 1])):
                r0 += 1                  # the right operand's unary operators, read apart
            s0 = st.left_start(x - 1)
            s1 = left_of(x, PREC.get(t.text))   # the left operand by precedence (`PREC`)
            e = st.right_of(r0, PREC.get(t.text), colon)   # and the right one
            left, right = operand(s1, x), operand(r0, e)
            if left == right == 'float' and (FLOAT_DTYPES.get(ts[s1].text) is None or
                                              FLOAT_DTYPES[ts[s1].text] !=
                                              FLOAT_DTYPES.get(ts[r0].text)):
                right = 'value'          # casts to two dtypes (`FLOAT_DTYPES`)
            rtext = text(r0, e) if e == st.right_end(r0) else f'({text(r0, e)})'
            if name == 'in':
                add(r0, e, t.a, rtext + '.__contains__', verdict(right, [left]))
            elif left == 'lit' and right == 'int' and '__r' + BINARY[name][2:] in INT_REFLECTED:
                # an integer literal on the left of an `Int`: the `Int`'s reflected method
                add(r0, e, t.a, rtext + '.__r' + BINARY[name][2:], PINNED)
            else:
                add(r0, e, t.a, (text(s0, x) if s1 == s0 else f'({text(s1, x)})') + '.' +
                    BINARY[name], verdict(left, [right], BINARY[name]))
        elif t.text in UNARY and not ends_operand(prev):
            e = e0 = st.right_end(x + 1)
            while '**' in PREC and e < n and ts[e].text == '**':
                e += 1                   # `-a ** b` is `-(a ** b)` (`PREC`)
                while e < n and ts[e].text in UNARY:
                    e += 1
                e = st.right_end(e)
            add(x + 1, e, t.a, (text(x + 1, e) if e == e0 else f'({text(x + 1, e)})') + '.' +
                UNARY[t.text], verdict(operand(x + 1, e), [], UNARY[t.text]))
    return sorted(out)
