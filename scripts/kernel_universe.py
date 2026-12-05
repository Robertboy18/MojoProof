"""The GPU kernels in Modular's repository, for the coverage page (roadmap/kernels/universe.tsv).

A kernel here is a Mojo function that some code in max/kernels/src, max/examples or Mojo/examples launches on a GPU
with `DeviceContext.enqueue_function` (or its `_checked`, `_experimental` and `_collective_checked` forms). Each
launch names the function directly or through a `comptime`/`alias` in the launching file; this script follows the
nearest such alias above the launch, and the alias its target names where it is bound, binding by binding, until a
function or a qualified name (`follow`; each target read through parameter lists, `Kernel[N].run[cfg]`, and only
when it is the alias's whole value, `alias_value`), and records the function's definition in those same directories. Every definition is indexed with
the struct whose body holds it, or the function a nested one is defined in (`def_index`, by indentation). A dotted
name (`Self._kernel`, `Kernel.run`, directly or as an alias's target) names a struct's method, cited at the
definition of it in that struct (`where`: the struct `owner_in` reads from the qualifier, through the launching
file's aliases, each read where the alias before it is bound, or the one around a `Self.` launch); an unqualified
name, at a function of it nested in a function around the line where the name is looked up (`scope_of`: the binding
line of the alias that names it, else the launch's), else at a free function of it; where there is none, at another
definition of the name that is no function nested in another (a fallback the header counts by its reason); a launch
whose name has only nested definitions outside the functions around it cites none (it cannot name them) and is
counted on the summary line. Kernels launched only through other paths (the `elementwise` helper, which builds a
kernel from a closure, and launches behind further indirection) are not in the list; the calls of `elementwise` in
max/kernels/src are counted on the summary line instead (`elementwise_calls`: call sites, not lines, and no
definition).

The scanner reads every Mojo source (a `.mojo` file, as the definition scan does) that mentions `enqueue_function`
whole, with its comments and the contents of its string literals blanked (`mojo_code`), so a launch whose `[` and the
function's name are on different lines counts, and a launch in a comment or a docstring does not; the other files that
mention it (a README's code block) are counted on the summary line and not read. A use of `enqueue_function` that
names no function in brackets (a compiled function passed as a value) is counted on the summary line, with the first
few listed (`launches`).

Usage:
  python3 scripts/kernel_universe.py universe <modular-clone> <commit>
      writes roadmap/kernels/universe.tsv, its first line naming the commit by its full hash (as the sweep's readers
      require), whatever name of it is given; reads the clone with `git rev-parse`, `git show` and `git grep` only.
  python3 scripts/kernel_universe.py history
      writes roadmap/kernels/proved.tsv (Modular's kernel functions with a kernel theorem at the last commit of each
      day, `proved_functions`, from the day roadmap/llvm-ir/programs.tsv was first written) and
      roadmap/kernels/theorems.tsv (the `theorem` and `lemma` declarations in the source of the library and of
      MojoProofTest at the last commit of each day, `count_theorems`), from this repository's history. It needs the
      full history, so it runs on a clone, not in CI; the site adds the current tree's numbers when it is built, so
      the figure is never older than the site.
  python3 scripts/kernel_universe.py --self-test
      exits 1 unless the launch scanner, the theorem counter and the kinds reader read the cases `self_test` lists as
      they should.
"""
import collections
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import cited  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / 'roadmap' / 'kernels' / 'universe.tsv'
PATHS = ['max/kernels/src', 'max/examples', 'Mojo/examples']
LAUNCH = re.compile(r'\benqueue_function(?:_checked|_experimental|_collective_checked)?\[\s*([A-Za-z_][A-Za-z0-9_.]*)')
DEF = re.compile(r'^\s*(?:@[A-Za-z_][\w.]*(?:\[[^\]]*\]|\([^)]*\))?\s*)*(?:def|fn)\s+([A-Za-z_][A-Za-z0-9_]*)\s*([\[(]|$)')
ALIAS = re.compile(r'^\s*(?:comptime|alias|var)\s+(?!(?:if|elif|else|for|while|assert|match)\b)([A-Za-z_][A-Za-z0-9_]*)\s*(?::[^=]*)?(?:=(?!=)\s*([A-Za-z_][A-Za-z0-9_.]*)?|$)')
USE = re.compile(r'\benqueue_function(?:_checked|_experimental|_collective_checked)?\b')
PARAMETRIC = re.compile(r'^\s*(?:comptime|alias)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\[')
TYPE = re.compile(r'^\s*(?:@[A-Za-z_][\w.]*(?:\[[^\]]*\]|\([^)]*\))?\s*)*(struct|trait|__extension)\s+'
                  r'([A-Za-z_][A-Za-z0-9_]*)')
TICKED = re.compile(r'`[^`\n]*`')


def def_name(line: str, after) -> str | None:
    """The name a `def` or `fn` line defines: its name is followed by `[` or `(` on the line or, when it ends the
    line, at the start of the next line, `after()` (a signature broken after the name, as sweep_graph.def_args reads
    it); else None."""
    if (m := DEF.match(line)) and (m.group(2) or after().lstrip().startswith(('[', '('))):
        return m.group(1)
    return None


def def_index(text: str) -> tuple[list[tuple[str, int, str | tuple[str, int] | None]], list[str], list[str | None],
                                  list[tuple[tuple[str, int], ...]]]:
    """The definitions of a Mojo file, by the blocks its indentation opens: (name, line, its owner) for each `def`
    or `fn` (`def_name`), its owner the struct, trait or `__extension S` (`TYPE`, the methods it adds to struct `S`,
    defined elsewhere: `S`) whose body holds it directly; for a function nested in a function, the enclosing
    function as (its name, its line); else None (a free function); the names of the structs it defines (`struct`);
    for each line (0-based), the struct around it (the innermost type whose body holds it, through functions, None
    when that is a trait or there is none: the struct a `Self.` name in that line names, `owner_in`); and for each
    line, the functions whose bodies hold it (or whose `def` it is), as (name, line), outermost first (the scope of
    a nested function, `where`). Read in `mojo_code`'s lines, each backquoted name's contents (an MLIR attribute's
    `#`) blanked first: a line opens a block that the next line indented no deeper closes; a blank line, and a line
    that begins inside brackets opened on an earlier line (a signature's `) -> T:`, a struct header's `](Trait):`),
    opens and closes none."""
    lines = mojo_code(TICKED.sub(lambda m: ' ' * len(m.group()), text)).split('\n')
    defs, structs, around, inside = [], [], [], []
    # scope: (indent, the type's name or None for a function, struct name or None, the function (name, line) or None)
    scope, depth = [], 0
    for i, line in enumerate(lines):
        at, depth = depth, max(0, depth + sum(map(line.count, '([{')) - sum(map(line.count, ')]}')))
        if not at and line.strip():
            ind = len(line) - len(line.lstrip())
            while scope and scope[-1][0] >= ind:
                scope.pop()
            if (m := TYPE.match(line)):
                scope.append((ind, m.group(2), None if m.group(1) == 'trait' else m.group(2), None))
                structs += [m.group(2)] if m.group(1) == 'struct' else []
            elif (name := def_name(line, lambda: lines[i + 1] if i + 1 < len(lines) else '')):
                defs.append((name, i + 1, (scope[-1][3] or scope[-1][1]) if scope else None))
                scope.append((ind, None, scope[-1][2] if scope else None, (name, i + 1)))
        around.append(scope[-1][2] if scope else None)
        inside.append(tuple(s[3] for s in scope if s[3] is not None))
    return defs, structs, around, inside


def mojo_code(text: str) -> str:
    """`text` with every `#` comment and the contents of every string literal (`"…"`, `'…'`, and the triple-quoted
    forms, docstrings among them) replaced by spaces, line breaks kept, so offsets and line numbers are the text's."""
    out = list(text)

    def blank(a: int, b: int) -> None:
        for k in range(a, b):
            if out[k] != '\n':
                out[k] = ' '
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == '#':
            j = text.find('\n', i)
            j = n if j < 0 else j
            blank(i, j)
            i = j
        elif c in '"\'':
            q = c * 3 if text.startswith(c * 3, i) else c
            j = i + len(q)
            while j < n and not text.startswith(q, j) and not (len(q) == 1 and text[j] == '\n'):
                j += 2 if text[j] == '\\' else 1
            j = min(j, n)
            blank(i + len(q), j)
            i = j + (len(q) if text.startswith(q, j) else 0)
        else:
            i += 1
    return ''.join(out)


def launches(text: str) -> tuple[list[tuple[int, str]], list[int]]:
    """The launches of a Mojo file: (line, launched name) for each `enqueue_function[` form, whose name may be on a
    later line than the bracket, and the lines of the other uses of `enqueue_function` (no bracket: a compiled
    function passed as a value), both in `mojo_code(text)`, so never in a comment or a string. A launched name with a
    dot (`Self._kernel`, `mod.kernel`) keeps its qualifier (`resolve_in` reads it); a definition of a method named
    `enqueue_function` (a wrapper's `def enqueue_function[...]`) is no use."""
    code = mojo_code(text)
    found, other = [], []
    named = {m.start(): m for m in LAUNCH.finditer(code)}
    for u in USE.finditer(code):
        if re.search(r'\b(?:def|fn)\s+$', code[code.rfind('\n', 0, u.start()) + 1:u.start()]):
            continue
        line = code.count('\n', 0, u.start()) + 1
        if u.start() in named:
            found.append((line, named[u.start()].group(1)))
        else:
            other.append(line)
    return found, other


def alias_at(lines: list[str], ln: int, name: str, bound: bool = False) -> re.Match | None:
    """The nearest alias of the unqualified `name` in scope at line `ln` of a file (its `mojo_code` lines), plain
    (`ALIAS`) or parametric (`PARAMETRIC`), else `None` (`alias_line`'s match, `bound` as there)."""
    return hit[0] if (hit := alias_line(lines, ln, name, bound)) is not None else None


_CONTINUED: dict[int, tuple[list[str], list[bool]]] = {}   # id of a file's lines -> (the lines, `continued`'s)


def continued(lines: list[str]) -> list[bool]:
    """For each of a file's `mojo_code` lines, whether it begins inside brackets opened on an earlier line (`N].run`
    in `comptime k = K[\nN].run`), counted as `def_index` counts them; computed once for each list."""
    if (hit := _CONTINUED.get(id(lines))) is not None and hit[0] is lines:
        return hit[1]
    out, depth = [], 0
    for line in lines:
        out.append(depth > 0)
        line = TICKED.sub(lambda m: ' ' * len(m.group()), line)
        depth = max(0, depth + sum(map(line.count, '([{')) - sum(map(line.count, ')]}')))
    _CONTINUED[id(lines)] = (lines, out)
    return out


def alias_line(lines: list[str], ln: int, name: str, bound: bool = False) -> tuple[re.Match, int] | None:
    """The nearest alias of the unqualified `name` in scope at line `ln` of a file (its `mojo_code` lines), plain
    (`ALIAS`) or parametric (`PARAMETRIC`), and its line's index, else `None`. Scanning up from the launch's line, an
    alias counts only while no code line from just below it down to the launch's line is indented less than the
    alias: such a line closes the alias's block, so an alias local to an earlier function, a sibling method or an
    ended branch is out of scope (Mojo's names are lexically scoped). Blank lines (comments and docstrings are blank
    in `mojo_code`) and lines that begin inside brackets opened on an earlier line (`continued`: an alias's value or
    a call's arguments continued at any indentation) are skipped, as `def_index` skips them. When `bound`, line `ln`
    is the line of an alias's binding (`K = Q`, read for the `Q` visible there, `owner_in`): it binds no name the scan
    reads, and its indentation is the first bound."""
    least = None   # the least indentation of a code line below the current one, down to the launch's
    cont = continued(lines)
    for i in range(min(ln, len(lines)) - 1, -1, -1):
        line = lines[i]
        if not line.strip() or cont[i]:
            continue
        ind = len(line) - len(line.lstrip())
        if bound and i == ln - 1:
            least = ind
            continue
        if least is None or ind <= least:
            for pat in (PARAMETRIC, ALIAS):
                if (m := pat.match(line)) and m.group(1) == name:
                    return m, i
        least = ind if least is None else min(least, ind)
    return None


PARAMS, MEMBER, COND = re.compile(r'[ \t]*\['), re.compile(r'[ \t]*\.([A-Za-z_][A-Za-z0-9_]*)'), re.compile(r'\s*if\b')
NAME, OPEN, CLOSE = re.compile(r'[ \t]*([A-Za-z_][A-Za-z0-9_.]*)'), re.compile(r'[ \t]*\(\s*'), re.compile(r'\s*\)')
EQ, END = re.compile(r'[ \t]*=(?!=)[ \t]*'), re.compile(r'[ \t]*(?:\n|$)')


def bracket_end(text: str, k: int) -> int | None:
    """The offset just after the bracket that closes the one at `text[k]` (`(`, `[` and `{` counted alike), else None."""
    depth = 0
    for j in range(k, len(text)):
        depth += (text[j] in '([{') - (text[j] in ')]}')
        if depth == 0:
            return j + 1
    return None


def name_value(text: str, at: int) -> tuple[str | None, int]:
    """The dotted name the expression at `text[at:]` begins with, and the offset just after it: a dotted name, or such
    a value in parentheses (across lines: `(K[N])` reads `K`), then each `[...]` parameter list (across lines)
    skipped and each `.member` read, in any order: `Kernel[N,\n M].run[cfg]` reads `Kernel.run`, `(Q).run.f` reads
    `Q.run.f`. (None, the offset where reading stopped) when the expression begins with no name and no `(`, and when
    its parentheses hold more than such a value (`(a if c else b)` stops after `a`)."""
    if p := NAME.match(text, at):
        target, at = p.group(1), p.end()
    elif o := OPEN.match(text, at):
        target, at = name_value(text, o.end())
        if target is None or not (q := CLOSE.match(text, at)):
            return None, at
        at = q.end()
    else:
        return None, at
    while True:
        if (b := PARAMS.match(text, at)) and (e := bracket_end(text, b.end() - 1)) is not None:
            at = e
        elif d := MEMBER.match(text, at):
            target, at = f'{target}.{d.group(1)}', d.end()
        else:
            return target, at


CHAIN_PARAMETRIC, CHAIN_CONDITIONAL, CHAIN_VALUE, CHAIN_CYCLE = 'parametric', 'conditional', 'value', 'cycle'


def alias_value(lines: list[str], ln: int, name: str, parametric: bool = False,
                bound: bool = False) -> tuple[str | None, str | None]:
    """The target of the nearest alias of `name` in scope at line `ln` (`alias_line`, `bound` as there), and why it
    has none: (the dotted name its value reads as, `name_value`, None) when that name is the whole value, nothing but
    the line's end after it: `comptime kernel = Kernel[N,\n M].run[cfg]` targets `Kernel.run` (`ALIAS` alone reads
    `Kernel`), `comptime kernel = (Kernel[N].run)` too. A parametric alias's (`comptime K[T: X] = Kernel[T]`, after
    its parameter list) only when `parametric` (`owner_in` reads a qualifier's struct so) and its target's first
    component is none of its parameters (`comptime K[T: X] = T` names no fixed type), else (None, `CHAIN_PARAMETRIC`).
    (None, `CHAIN_CONDITIONAL`) when an `if` follows the name the value begins with, at its level or inside its
    parentheses (`A[...].f if c else B[...].f`, `(A.f) if c else B.f`, `(A.f if c else B.f)`: two functions);
    (None, `CHAIN_VALUE`) for any other value that is more or other than a name (a call's result `make(K)`, an
    operator's `a.f + 1`, a literal, a declaration with no value); (None, None) when there is no such alias."""
    if (hit := alias_line(lines, ln, name, bound)) is None:
        return None, None
    m, i = hit
    text = '\n'.join(lines[i:i + 400])
    if m.re is PARAMETRIC:
        if not parametric or (e := bracket_end(text, m.end() - 1)) is None or not (q := EQ.match(text, e)):
            return None, CHAIN_PARAMETRIC
        target, at = name_value(text, q.end())
        if target is not None and re.search(rf'(?<![\w.]){re.escape(target.split(".")[0])}\s*:', text[m.end():e - 1]):
            return None, CHAIN_PARAMETRIC
    elif '=' not in m.group(0):
        return None, CHAIN_VALUE
    else:
        target, at = name_value(text, m.start(2) if m.group(2) is not None else m.end())
    if target is not None and END.match(text, at):
        return target, None
    return None, CHAIN_CONDITIONAL if COND.match(text, at) else CHAIN_VALUE


def alias_target(lines: list[str], ln: int, name: str, parametric: bool = False, bound: bool = False) -> str | None:
    """The target of the nearest alias of `name` in scope at line `ln` (`alias_value`'s), else None."""
    return alias_value(lines, ln, name, parametric, bound)[0]


def follow(lines: list[str], ln: int, name: str) -> tuple[str | None, int, bool, str | None]:
    """The name a launch of `name` at line `ln` of a file (its `mojo_code` lines) ends at, through its aliases: while
    the name is unqualified or `Self.` (`local_name`) and an alias of it is in scope (`alias_line`), its target
    (`alias_target`), looked up again where that alias is bound (the next hop reads the aliases in scope at the
    binding line, `bound`: with `comptime K1 = f` and `comptime K2 = K1`, a launch of `K2` ends at `f`, whatever
    function the global index has named `K1`). Returns (the last name, the line whose scope it is looked up in, whether
    that line binds an alias, why the chain gives no name): the launched name and `ln` with no alias; the last
    target and the line after its alias's binding otherwise; `None` with `CHAIN_PARAMETRIC` at a parametric alias
    (its target may depend on parameters the launch does not keep), `CHAIN_CONDITIONAL` at an alias of a conditional
    expression (two functions), `CHAIN_VALUE` at an alias of any other value that is no name (`alias_value`), and
    `CHAIN_CYCLE` when an alias's binding is reached twice. Each hop reads a line
    strictly above the one before it (`alias_line` with `bound` skips the binding line), so the chain ends; the
    cycle check stands as the guard (a module's `comptime A = B` and `comptime B = A` ends at `B`, looked up above
    both, so no alias and, with no function `B`, no candidate)."""
    at, bound, seen = ln, False, set()
    while (local := local_name(name)) is not None and (hit := alias_line(lines, at, local, bound)) is not None:
        m, i = hit
        if i in seen:
            return None, at, bound, CHAIN_CYCLE
        seen.add(i)
        if m.re is PARAMETRIC:
            return None, at, bound, CHAIN_PARAMETRIC
        target, why = alias_value(lines, at, local, bound=bound)
        if target is None:
            return None, at, bound, why
        name, at, bound = target, i + 1, True
    return name, at, bound, None


def conditional_at(lines: list[str], ln: int, name: str) -> bool:
    """Whether the alias chain of launched `name` at line `ln` of a file (`follow`) stops at a plain alias whose
    target is a conditional expression (`alias_target`), not followed."""
    return follow(lines, ln, name)[3] == CHAIN_CONDITIONAL


def local_name(name: str) -> str | None:
    """The name a launched `name` gives to the file's aliases: itself when unqualified, its last component when the
    qualifier is `Self` (a struct's `comptime` member), and `None` for any other qualifier (`mod.kernel` names a
    member of `mod`, which no alias of the file binds)."""
    qual, _, base = name.rpartition('.')
    return base if qual in ('', 'Self') else None


def parametric_at(lines: list[str], ln: int, name: str) -> bool:
    """Whether the alias chain of launched `name` at line `ln` of a file (`follow`) stops at a parametric alias
    (`comptime K[T: SomeTrait] = T.run`, `PARAMETRIC`): its target may depend on its parameters, and the launch's
    name (`LAUNCH`) keeps no actual parameters to substitute, so the launch is not followed."""
    return follow(lines, ln, name)[3] == CHAIN_PARAMETRIC


def resolve_in(lines: list[str], ln: int, name: str, defs) -> str | None:
    """The function a launch at line `ln` of a file (its `mojo_code` lines) names: the last component of the name its
    alias chain ends at (`follow`: files define several `comptime kernel = ...` in different scopes, each hop read
    where the alias before it is bound), the launched name's own last component when it has no alias; `None` when
    that is no function of `defs` (a type parameter), and when the chain stops at a parametric alias
    (`parametric_at`), an alias of a conditional expression (`conditional_at`) or of another value that is no name,
    or a cycle, none followed."""
    target = follow(lines, ln, name)[0]
    if target is None:
        return None
    target = target.split('.')[-1]
    return target if target in defs else None


def owner_in(lines: list[str], ln: int, name: str, around: list[str | None] | None = None) -> str | None:
    """The struct whose method a launch at line `ln` of a file (its `mojo_code` lines) names, for `where`: for `Q.f`
    (the launched name, or the target of its nearest plain alias in scope, `alias_target`), the last component of
    `Q`, or, when `Q` is one name with an alias in scope (`comptime KernelType = Kernel[N]`), its target's last
    component (`Kernel`), followed so while it is one name with an alias in scope (at most 8 steps; a parametric
    alias's target only when it is none of its parameters, `alias_target`); for `Self.f`, the struct around the
    launch's line, or the line binding the launched alias whose target it is (`around`, `def_index`'s, the launching
    file's own struct; None without it); `None` for an
    unqualified name, when the launched name's alias chain stops (`follow`: parametric, conditional, a cycle), and
    when an alias it follows has a conditional expression or one of its parameters as target. The launched name is
    first followed to the end of its alias chain (`follow`, each hop where the alias before it is bound), and each
    step on the qualifier reads the aliases in scope where the alias it follows is bound (`alias_line`'s `bound`):
    with `comptime Q = A` and `comptime K = Q` in a module and `comptime Q = B` in the launching function, `K.f` is
    `A`'s, the `Q` visible at `K`'s binding; the first step, the launch's."""
    # the line whose aliases in scope the next step reads, and whether it binds an alias
    name, at, bound, _ = follow(lines, ln, name)
    if name is None:
        return None
    qual = name.rpartition('.')[0]
    if qual == 'Self':
        return around[at - 1] if around is not None and 0 < at <= len(around) else None
    if qual == '':
        return None
    head = qual.rsplit('.', 1)[-1]
    for _ in range(8 if '.' not in qual else 0):
        if (hit := alias_line(lines, at, head, bound)) is None:
            break
        if (target := alias_target(lines, at, head, parametric=True, bound=bound)) is None:
            return None
        if target.split('.')[-1] == head:
            break
        head, at, bound = target.split('.')[-1], hit[1] + 1, True
        if '.' in target:
            break
    return head


def scope_of(lines: list[str], ln: int, name: str,
             inside: list[tuple[tuple[str, int], ...]] | None) -> tuple[tuple[str, int], ...]:
    """The functions (name, line), outermost first, whose bodies hold the line where the function a launch at line
    `ln` of a file (its `mojo_code` lines) names is looked up, for `where`'s nested functions: the binding line of the
    last alias of the launched name's chain (`follow`; its target is the name visible where it is bound: with a
    module's `f` and `comptime K = f` and an `f` nested in the launching function, `K` names the module's `f`), else
    the launch's line; read in `inside` (`def_index`'s, of the launching file); none when the name looked up there is
    qualified (the launched name, or the chain's last target: `Q.f` names a struct's method, never a nested
    function), when the chain stops (`follow`'s `None`) or `inside` is None."""
    target, at, _, _ = follow(lines, ln, name)
    target = target if target is not None else '.'
    if '.' in target or inside is None or not 0 < at <= len(inside):
        return ()
    return inside[at - 1]


METHOD, FREE, NESTED = 'method', 'free', 'nested'
NO_METHOD, NO_STRUCT, NO_FREE = 'no method of the struct', 'no struct', 'no free function'


def where(defs, structs, name: str, launch_path: str, owner: str | None,
          enclosing: tuple[tuple[str, int], ...] = ()) -> tuple[str, int, str] | None:
    """The definition of function `name` to cite for a launch in `launch_path`, and how it was picked (`defs`:
    function name -> [(path, line, owner)], `def_index`'s, the owner the struct, trait or `__extension` whose body
    holds the definition, the enclosing function (name, line) of a nested one, else None; `structs`: struct name ->
    paths defining it; `enclosing`, the functions whose bodies hold the line where the name is looked up,
    `scope_of`'s). For a launch of a struct's method (`owner`, `owner_in`), a definition of `name` in the body of a
    struct `owner` or an `__extension owner` (`METHOD`): one in a file defining the struct, else the launching file's,
    else its package's, else the first; for a name with no owner (unqualified, or qualified through a parametric
    alias), a function nested in one of `enclosing` in the launching file (`NESTED`; the innermost function's when two
    are), else a free function (`FREE`): the launching file's, else its package's, else the first. When there is none
    (the fallback, which `main` counts by its reason: `NO_METHOD`, the files defining a struct `owner` define no `name`
    in it; `NO_STRUCT`, no file defines a struct `owner`, as when the qualifier is a module or a type parameter;
    `NO_FREE`, no free function has the name), any definition of `name` that is no function nested in another (one
    in a file defining a struct `owner`, else the launching file's, else the launching package's, else the first);
    None when every definition of `name` is a function nested in another that `enclosing` does not hold (the launch
    cannot name it: a nested function is visible only in the function around it, so it is never cited outside it,
    neither as a free function nor as the fallback)."""
    cands = defs[name]
    if owner is None and (near := [c for c in cands if c[0] == launch_path and c[2] in enclosing]):
        path, line = max(near, key=lambda c: c[2][1])[:2]
        return path, line, NESTED
    own = [c for c in cands if c[2] == owner] if owner is not None else [c for c in cands if c[2] is None]
    how = METHOD if owner is not None else FREE
    if not own:
        own = [c for c in cands if not isinstance(c[2], tuple)]
        how = NO_FREE if owner is None else NO_METHOD if owner in structs else NO_STRUCT
    for pred in (lambda p: owner is not None and p in structs.get(owner, ()),
                 lambda p: p == launch_path,
                 lambda p: p.split('/')[:4] == launch_path.split('/')[:4],
                 lambda p: True):
        hit = [c for c in own if pred(c[0])]
        if hit:
            path, line = sorted(hit)[0][:2]
            return path, line, how
    return None


ELEMENTWISE = re.compile(r'(?<![\w.])elementwise\[')
ELEMENTWISE_DEF = re.compile(r'\b(?:def|fn)\s+$')


def elementwise_calls(text: str) -> int:
    """The calls of the `elementwise` helper in a Mojo file's text: each unqualified `elementwise[` in its code
    (`mojo_code`: never in a comment or a string literal, a docstring among them), one per occurrence (two on one
    line count two), but a definition (`def elementwise[` or `fn elementwise[`, the helper's own overloads and the
    operation traits' methods) and a qualified `Q.elementwise[` (a member of `Q`, such as a trait's `Op.elementwise`
    method, no call of the helper)."""
    code = mojo_code(text)
    return sum(1 for m in ELEMENTWISE.finditer(code)
               if not ELEMENTWISE_DEF.search(code[code.rfind('\n', 0, m.start()) + 1:m.start()]))


def mojo_sources(paths: list[str]) -> tuple[list[str], list[str]]:
    """`paths` (a `git grep -l`'s) split into the Mojo sources (a `.mojo` file), which `main` scans for launches and
    definitions, and the rest (a README's code block, a notebook), which it does not read and counts on the summary
    line."""
    return [p for p in paths if p.endswith('.mojo')], [p for p in paths if not p.endswith('.mojo')]


def scan_launches(paths: list[str], read, texts: dict[str, str], files: dict[str, list[str]]):
    """The launches in the Mojo sources of `paths` (the files that mention `enqueue_function`, `mojo_sources`), each
    read by `read(path)` into `texts` and its `mojo_code` lines into `files`: (the sites (path, line, launched name),
    the other uses (path, line), `launches`', and the paths that are no Mojo source, neither read nor scanned)."""
    sites, others = [], []
    sources, skipped = mojo_sources(paths)
    for path in sources:
        texts[path] = text = read(path)
        files[path] = mojo_code(text).split('\n')
        found, other = launches(text)
        sites += [(path, ln, name) for ln, name in found]
        others += [(path, ln) for ln in other]
    return sites, others, skipped


def git(clone: str, *args: str) -> str:
    return subprocess.run(['git', '-C', clone, *args], check=True, capture_output=True, text=True).stdout


def area(path: str) -> str:
    """The area of a definition: max/kernels/src/<area>/..., or the examples."""
    parts = path.split('/')
    if parts[:3] == ['max', 'kernels', 'src'] and len(parts) > 4:
        return parts[3]
    if parts[:3] == ['max', 'kernels', 'src']:
        return 'misc'
    return 'examples'


THEOREM = re.compile(r'^\s*(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|noncomputable|nonrec)\s+)*(?:theorem|lemma)\s+(?!\$)')
LIBRARY = ['MojoProof', 'GPUProof']   # GPUProof/: the library's core until 72aade2a moved it to MojoProof/Core
TESTS = ['MojoProofTest']


def count_theorems(text: str) -> int:
    """The `theorem` and `lemma` declarations of a Lean file's text: the lines that start one once its comments
    (docstrings among them), string and char literals are blanked (cited.py's lexer, `cited.lex`), with a quoted
    declaration whose name is an antiquotation (`theorem $id`, a command's template) left out. The theorems a command
    generates (`mojo_kernel`'s `covers`, `sound` and the rest) are not in the text and are not counted."""
    spans: list[tuple[int, int]] = []
    ends: dict[int, tuple[int, bool]] = {}
    cited.lex(text, 0, spans, ends)
    chars = list(text)
    for a, b in spans + [(a, b) for b, (a, _) in ends.items()]:
        chars[a:b] = re.sub(r'[^\n]', ' ', text[a:b])
    return sum(1 for line in ''.join(chars).split('\n') if THEOREM.match(line))


def theorems_at(here: str, rev: str, cache: dict[str, int]) -> tuple[int, int]:
    """(library, tests): `count_theorems` summed over the Lean files of `LIBRARY` and `TESTS` at commit `rev`, each
    blob read once (`cache`, by its hash)."""
    blobs = [l.split(None, 3)[2:] for l in git(here, 'ls-tree', '-r', rev, '--', *LIBRARY, *TESTS).splitlines()]
    blobs = [(h, f) for h, f in blobs if f.endswith('.lean')]
    todo = sorted({h for h, _ in blobs} - cache.keys())
    if todo:
        raw = subprocess.run(['git', '-C', here, 'cat-file', '--batch'], input=('\n'.join(todo) + '\n').encode(),
                             capture_output=True, check=True).stdout
        i = 0
        for h in todo:
            head_end = raw.index(b'\n', i)
            size = int(raw[i:head_end].split()[2])
            cache[h] = count_theorems(raw[head_end + 1:head_end + 1 + size].decode('utf-8', 'replace'))
            i = head_end + 1 + size + 1
    lib = sum(cache[h] for h, f in blobs if f.split('/')[0] in LIBRARY)
    return lib, sum(cache[h] for h, f in blobs if f.split('/')[0] in TESTS)


MANIFEST_COLS = ['path', 'sha256', 'lines', 'kernel', 'arch', 'ptx', 'mojo', 'flags', 'source', 'source_sha256', 'lib']


def universe_rows(text: str) -> list[dict]:
    """The rows of universe.tsv's text: name, area, path, line, launch sites."""
    rows = []
    for line in text.split('\n'):
        if line and not line.startswith('#') and not line.startswith('name\t'):
            n, a, p, ln, s = line.split('\t')
            rows.append({'name': n, 'area': a, 'path': p, 'line': int(ln), 'sites': int(s)})
    return rows


KINDS = ('correct', 'summary', 'safe')
# The kind L3Programs.lean writes for a soundness term it cannot classify: listed, and counted for no kind.
UNCLASSIFIED = 'unclassified'


def theorem_kinds(kinds: str | None) -> dict[str | tuple[str, ...], set[str]] | None:
    """The kinds of each theorem from the text of roadmap/llvm-ir/kinds.tsv (scripts/L3Programs.lean), or None when
    there is no table (`kinds` is None: the days before kinds.tsv). The kinds (`KINDS`): `correct` for a soundness term
    whose relation determines the observed value from the inputs, `summary` for one whose relation is the block
    checker's summary of the IR, `safe` for the spec-free statement (no fault, race free, one observation for every
    schedule, with no claim about the output's values). A row `theorem, program, entry, kind, witness` adds the kind
    of one of that theorem's soundness terms about that program and the kernel it launches, keyed `(theorem, program,
    entry)`, only when its witness is not `-`: the witness is a theorem the Lean kernel checked whose soundness proof
    applies the theorem at that program and entry, so it proves the theorem's premises and its admission at one launch
    and choice; a row whose witness is `-` (no such proof: an admission `fun _ _ => False`, a premise no closed value
    meets) adds no kind, whatever its kind column says. A row `theorem, program, entry, kind` (the table before it had
    a witness column) adds the kind keyed `(theorem, program, entry)`; a
    row `theorem, program, kind` (the table before it had an entry column) adds it keyed `(theorem, program)`; a row
    `theorem, kind` (the table before it had a program column) the theorem's, keyed by its name. A key with several
    rows has all their kinds, so a conjunction's `correct` term is kept beside its `safe` one. A row of kind
    `unclassified` (`UNCLASSIFIED`) adds no kind. A table with no row (an empty text or a header only) gives no kind to
    any theorem: an empty dict, never None. Raises ValueError at a row of another width or a kind not in `KINDS` or
    `UNCLASSIFIED`."""
    if kinds is None:
        return None
    out: dict[str | tuple[str, ...], set[str]] = collections.defaultdict(set)
    for n, line in enumerate(kinds.split('\n'), 1):
        cols = line.split('\t')
        if not line or cols[0] == 'theorem' or line.startswith('#'):
            continue
        kind = cols[3] if len(cols) == 5 else cols[-1]
        if len(cols) not in (2, 3, 4, 5) or kind not in KINDS + (UNCLASSIFIED,):
            raise ValueError(f'kinds.tsv:{n}: {line!r} is not a row `theorem[, program[, entry]], kind[, witness]` '
                             f'of a kind in {KINDS + (UNCLASSIFIED,)}')
        ks = out[tuple(cols[:3]) if len(cols) == 5 else tuple(cols[:-1]) if len(cols) > 2 else cols[0]]
        if kind != UNCLASSIFIED and (len(cols) < 5 or cols[4] != '-'):
            ks.add(kind)
    return dict(out)


def tree_kinds(root: pathlib.Path = ROOT) -> str | None:
    """The text of roadmap/llvm-ir/kinds.tsv under `root`, or None when the tree has none."""
    f = root / 'roadmap' / 'llvm-ir' / 'kinds.tsv'
    return f.read_text() if f.is_file() else None


def proved_functions(programs: str, manifest: str, rows: list[dict], kinds: str | None,
                     kind: str = 'correct') -> dict[tuple[str, str], list[tuple[str, str, str]]]:
    """Modular's kernel functions with a kernel theorem of kind `kind`, from the texts of roadmap/llvm-ir/programs.tsv
    (each theorem, the corpus file its program is bound to by its term, and the digest; scripts/L3Programs.lean), of
    roadmap/llvm-ir/kinds.tsv (`theorem_kinds`; `tree_kinds` reads a tree's; the coverage page counts only `correct`
    theorems as proved) and of tests/corpus/MANIFEST.tsv. A theorem counts when `kind` (one of `KINDS`) is one of its
    kinds for its program and entry (in the three-column table, for its program; in the two-column table, for its
    name); in the five-column kinds table a row counts only with a witness (`theorem_kinds`: a `correct` row whose
    witness is `-` gives no kind); a row of the five-column programs table has no entry, so the four- and five-column
    kinds tables give it no kind. With
    a kinds table, a theorem it does not list or
    lists as `unclassified` counts for no kind, and so does every theorem of a table with no row; with none (`kinds`
    None: the days before kinds.tsv, when programs.tsv listed only spec theorems) every theorem is `correct`. Raises
    ValueError at a `kind` not in `KINDS`. A file's manifest row names the Mojo file that
    defines its kernel (`lib`, or `source` when `lib` is `-`) and the kernel's name, which is the function's name
    followed by the specialization the compiler appends; the function is the one of `rows` (universe rows) defined in
    that file whose name is the kernel's name or the longest one that starts it followed by `_`. A file compiled from a
    source written for MojoProof (`repo:`), a row whose digest is not the file's manifest row's, a row of the six-column
    table whose `entry` (the kernel the theorem's term launches) is not the manifest's `kernel`, and a program bound to
    no file count for no function; a row of the older five-column table has no entry to compare. Returns
    {(path, name): [(theorem, file, sha256), ...]}."""
    if kind not in KINDS:
        raise ValueError(f'proved_functions: {kind!r} is not a kind in {KINDS}')
    kind_of = theorem_kinds(kinds)
    man = {}
    for line in manifest.split('\n'):
        cols = line.split('\t')
        if len(cols) == len(MANIFEST_COLS) and cols[0] != 'path':
            man['tests/corpus/' + cols[0]] = dict(zip(MANIFEST_COLS, cols))
    names_in = collections.defaultdict(list)
    for r in rows:
        names_in[r['path']].append(r['name'])
    out: dict[tuple[str, str], list[tuple[str, str, str]]] = collections.defaultdict(list)
    for line in programs.split('\n'):
        cols = line.split('\t')
        if len(cols) not in (5, 6) or cols[0] == 'theorem' or cols[3] == '-':
            continue
        thm, _, prog, f, digest = cols[:5]
        m = man.get(f)
        keys = ([(thm, prog, cols[5])] if len(cols) == 6 else []) + [(thm, prog), thm]
        if kind not in ({'correct'} if kind_of is None else next((kind_of[k] for k in keys if k in kind_of), set())):
            continue
        if not m or m['sha256'] != digest or (len(cols) == 6 and cols[5] != m['kernel']):
            continue
        for src in (m['lib'].split(',') if m['lib'] != '-' else [m['source']]):
            if src.startswith('repo:'):
                continue
            src = re.sub(r'^modular/modular@[0-9a-f]+:', '', src)
            hit = [n for n in names_in.get(src, []) if m['kernel'] == n or m['kernel'].startswith(n + '_')]
            if hit:
                out[(src, max(hit, key=len))].append((thm, f, digest))
                break
    return dict(out)


def history() -> int:
    here = str(ROOT)
    ref = 'main'   # the development line; a side branch's own first-parent history would skip main's days
    days: dict[str, str] = {}
    for line in git(here, 'log', '--first-parent', '--reverse', '--format=%H %cs', ref).split('\n'):
        if line:
            h, d = line.split()
            days[d] = h   # the last commit of the day
    rows = ['# Theorems at the last commit of each day (scripts/kernel_universe.py history): the `theorem` and `lemma`',
            '# declarations in the source of MojoProof/ (the library, with GPUProof/ before 2026-12-05) and of',
            '# MojoProofTest/ (kernels and test programs), outside comments, strings and quoted templates',
            '# (`count_theorems`); the theorems commands generate are not counted.',
            'date\tlibrary\ttests']
    cache: dict[str, int] = {}
    for d, h in sorted(days.items()):
        lib, tests = theorems_at(here, h, cache)
        rows.append(f'{d}\t{lib}\t{tests}')
    (ROOT / 'roadmap' / 'kernels' / 'theorems.tsv').write_text('\n'.join(rows) + '\n')
    uni = universe_rows(OUT.read_text())
    proved = ['# Modular\'s kernel functions with a kernel theorem at the last commit of each day (scripts/kernel_universe.py',
              '# history): roadmap/llvm-ir/programs.tsv, kinds.tsv and tests/corpus/MANIFEST.tsv of that commit, read by',
              '# proved_functions against the current universe.tsv (`correct` theorems only, not the `summary` or',
              '# spec-free `safe` ones), as path:name separated by `;`. The days before programs.tsv was first written are',
              '# not listed. A day whose kinds.tsv has no witness column (every day before 2026-11-29) counts a `correct`',
              '# theorem with no witness; a five-column table counts only the rows with one.',
              'date\tfunctions']
    for d, h in sorted(days.items()):
        try:
            programs = git(here, 'show', f'{h}:roadmap/llvm-ir/programs.tsv')
            manifest = git(here, 'show', f'{h}:tests/corpus/MANIFEST.tsv')
        except subprocess.CalledProcessError:
            continue
        try:
            kinds = git(here, 'show', f'{h}:roadmap/llvm-ir/kinds.tsv')
        except subprocess.CalledProcessError:
            kinds = None
        proved.append(f'{d}\t' + ';'.join(sorted(f'{p}:{n}' for p, n in proved_functions(programs, manifest, uni, kinds))))
    (ROOT / 'roadmap' / 'kernels' / 'proved.tsv').write_text('\n'.join(proved) + '\n')
    print(f'{len(rows) - 5} days of theorem counts, {len(proved) - 6} days of proved functions')
    return 0


# Mojo texts and what `launches` reads in them: the launched names with their lines, and the lines of the other uses.
LAUNCH_CASES = [
    ('ctx.enqueue_function[k1, k1](grid_dim=1)\n', [(1, 'k1')], []),
    ('ctx.enqueue_function[\n    _qk_kernel[dtype], _qk_kernel[dtype]\n](a)\n', [(1, '_qk_kernel')], []),
    ('ctx.enqueue_function_checked[k2, k2](x)\nctx.enqueue_function_experimental[k3](y)\n',
     [(1, 'k2'), (2, 'k3')], []),
    ('# ctx.enqueue_function[gone, gone]()\nx = 1  # enqueue_function[gone2]\n', [], []),
    ('def f():\n    """Launch with `ctx.enqueue_function[doc, doc]`.\n    enqueue_function[doc2]\n    """\n'
     '    ctx.enqueue_function[real, real]()\n', [(5, 'real')], []),
    ('s = "a # b"\nctx.enqueue_function[after_hash](s)\n', [(2, 'after_hash')], []),
    ("s = 'it\\'s'\nctx.enqueue_function[after_quote]()\n", [(2, 'after_quote')], []),
    ('ctx.enqueue_function(compiled, grid_dim=1)\n', [], [1]),
    ('ctx.enqueue_function[\n    Self._planes_kernel[N=N]\n]()\n', [(1, 'Self._planes_kernel')], []),
    ('    @inline\n    def enqueue_function[\n        declared: TypeList,\n    ](self):\n', [], []),
]
# Lean texts and `count_theorems` of each.
THEOREM_CASES = [
    ('theorem a : True := trivial\nlemma b : True := trivial\n', 2),
    ('@[simp] theorem c : True := trivial\nprivate theorem d : True := trivial\n', 2),
    ('/-- Docstring:\ntheorem not_one : True := trivial -/\ntheorem e : True := trivial\n', 1),
    ('/- outer /- nested -/\ntheorem not_two : True := trivial -/\n', 0),
    ('-- theorem not_three : True := trivial\n', 0),
    ('elab_rules : command\n  | `(x) => elabCommand (← `(command|\n    theorem $id : True := trivial))\n', 0),
    ('def s : String := "x\ntheorem not_four : True := trivial\n"\ntheorem f : True := trivial\n', 1),
]


# A universe, a manifest, a programs table and a kinds table, and what `proved_functions` reads in them: the naive
# kernel's file is bound to `matmul_kernel_naive` (not the shorter `matmul_kernel`, which also starts its name); the
# file compiled from a repo: source, the theorem with no file, and the row whose digest is not its file's count for no
# function; the `safe` theorem counts only for `kind='safe'`; `V.sound`, which the kinds table does not list, counts for
# no kind (it is `correct` only with no table, `PROVED_NONE`).
PROVED_ROWS = [{'name': 'matmul_kernel', 'path': 'a/mm.mojo'}, {'name': 'matmul_kernel_naive', 'path': 'a/mm.mojo'},
               {'name': 'vector_addition', 'path': 'ex/vadd.mojo'}]
PROVED_MANIFEST = '\n'.join([
    '\t'.join(MANIFEST_COLS),
    'mm/naive_f32.ll\t11\t9\tmatmul_kernel_naive_float32_True_16_abc\tsm_80\tptx81\tv\t-\tmodular/modular@bbc1:a/t.mojo\tx\ta/mm.mojo',
    'vadd/v.ll\t22\t9\tvector_addition_6A6A_def\tsm_80\tptx81\tv\t-\tmodular/modular@bbc1:ex/vadd.mojo\tx\t-',
    'own/w.ll\t33\t9\tvector_addition_6A6A_ghi\tsm_80\tptx81\tv\t-\trepo:own/w.mojo\tx\t-'])
PROVED_PROGRAMS = '\n'.join([
    'theorem\tmodule\tprogram\tfile\tsha256',
    'N.correct\tN\tN.prog\ttests/corpus/mm/naive_f32.ll\t11',
    'V.sound\tV\tV.prog\ttests/corpus/vadd/v.ll\t22',
    'V.stale\tV\tV.prog\ttests/corpus/vadd/v.ll\t99',
    'W.sound\tW\tW.prog\ttests/corpus/own/w.ll\t33',
    'X.sound\tX\tX.term\t-\t-',
    'V.safe\tV\tV.prog\ttests/corpus/vadd/v.ll\t22'])
PROVED_KINDS = 'theorem\tkind\nN.correct\tcorrect\nV.safe\tsafe\n'
# The same in the table's three-column form: one row per theorem and program.
PROVED_KINDS3 = 'theorem\tprogram\tkind\nN.correct\tN.prog\tcorrect\nV.safe\tV.prog\tsafe\n'
PROVED_WANT = {('a/mm.mojo', 'matmul_kernel_naive'): [('N.correct', 'tests/corpus/mm/naive_f32.ll', '11')]}
SAFE_WANT = {('ex/vadd.mojo', 'vector_addition'): [('V.safe', 'tests/corpus/vadd/v.ll', '22')]}
# A theorem with both a `correct` and a `safe` term about one program (the `safe` row after the `correct` one, so a
# table of one kind per key would keep `safe`) counts at both kinds, and a `summary` theorem at `summary` only.
PROVED_BOTH = ('theorem\tprogram\tkind\nN.correct\tN.prog\tcorrect\nN.correct\tN.prog\tsafe\n'
               'V.sound\tV.prog\tsummary\n')
BOTH_WANT = {'correct': PROVED_WANT, 'safe': PROVED_WANT,
             'summary': {('ex/vadd.mojo', 'vector_addition'): [('V.sound', 'tests/corpus/vadd/v.ll', '22')]}}
# No kinds table (None): every theorem is `correct`, none `safe`.
PROVED_NONE = {'correct': {**PROVED_WANT, ('ex/vadd.mojo', 'vector_addition'): [
                   ('V.sound', 'tests/corpus/vadd/v.ll', '22'), ('V.safe', 'tests/corpus/vadd/v.ll', '22')]},
               'safe': {}}
# A table with no row, a header only or an empty text: no theorem counts at any kind (never every theorem `correct`).
PROVED_EMPTY = ['theorem\tprogram\tkind\n', '']
# An `unclassified` row adds no kind: `N.correct` counts for none, `V.safe` still for `safe`.
PROVED_UNCL = 'theorem\tprogram\tkind\nN.correct\tN.prog\tunclassified\nV.safe\tV.prog\tsafe\n'
UNCL_WANT = {'correct': {}, 'safe': SAFE_WANT, 'summary': {}}
# The six-column table: a row counts only when its entry is the file's manifest kernel (`V.safe`'s is another
# function of the file, so it counts for no kind; with the kernel as its entry, it counts).
PROVED_SIX = '\n'.join(['theorem\tmodule\tprogram\tfile\tsha256\tentry',
                        'N.correct\tN\tN.prog\ttests/corpus/mm/naive_f32.ll\t11\t'
                        'matmul_kernel_naive_float32_True_16_abc',
                        'V.safe\tV\tV.prog\ttests/corpus/vadd/v.ll\t22\tvector_addition_helper'])
PROVED_SIX_OK = PROVED_SIX.replace('vector_addition_helper', 'vector_addition_6A6A_def')
SIX_WANT = [(PROVED_SIX, 'correct', PROVED_WANT), (PROVED_SIX, 'safe', {}), (PROVED_SIX_OK, 'safe', SAFE_WANT)]
# The four-column table, with the six-column programs table: a row counts only at its theorem, program and entry.
# `N.correct` is `correct` at its file's kernel; `V.safe` is `safe` at another entry of its program and `correct` at
# its own, so it counts at `correct` only; at the five-column programs table (no entry) neither counts.
PROVED_KINDS4 = ('theorem\tprogram\tentry\tkind\nN.correct\tN.prog\tmatmul_kernel_naive_float32_True_16_abc\tcorrect\n'
                 'V.safe\tV.prog\tvector_addition_helper\tsafe\nV.safe\tV.prog\tvector_addition_6A6A_def\tcorrect\n')
FOUR_WANT = [(PROVED_SIX_OK, 'correct', {**PROVED_WANT, **{k: [('V.safe', f, d) for _, f, d in v]
                                                           for k, v in SAFE_WANT.items()}}),
             (PROVED_SIX_OK, 'safe', {}), (PROVED_PROGRAMS, 'correct', {})]
# The five-column table: a row counts only with a witness. `N.correct` is `correct` at its file's kernel with the
# witness `N.w`; `V.safe` is `correct` at its own entry with none (`-`, its admission `fun _ _ => False`, say), so it
# counts for no kind; with a witness it counts at `correct`.
PROVED_KINDS5 = ('theorem\tprogram\tentry\tkind\twitness\n'
                 'N.correct\tN.prog\tmatmul_kernel_naive_float32_True_16_abc\tcorrect\tN.w\n'
                 'V.safe\tV.prog\tvector_addition_6A6A_def\tcorrect\t-\n')
FIVE_WANT = [(PROVED_KINDS5, 'correct', PROVED_WANT), (PROVED_KINDS5, 'safe', {}),
             (PROVED_KINDS5.replace('correct\t-', 'correct\tV.w'), 'correct', FOUR_WANT[0][2])]
# Tables `theorem_kinds` refuses: an unknown kind, a row of six columns, and a five-column row whose fourth column is
# no kind.
KINDS_BAD = ['theorem\tprogram\tkind\nN.correct\tN.prog\tproved\n',
             'theorem\tprogram\tentry\tkind\twitness\nN.correct\tN.prog\te\tcorrect\tx\ty\n',
             'theorem\tprogram\tentry\tkind\twitness\nN.correct\tN.prog\te\tx\tcorrect\n']

# `resolve_in` by scope and qualifier: (text, launch line, launched name, want). An alias local to an earlier
# function binds nothing at a later function's launch (parametric or plain), but does in its own function and in an
# enclosing scope; a module-qualified name is no alias's, a `Self.` one is its struct's `comptime` member's.
SCOPE_DEFS = {'K': [], 'other': [], 'run': []}
SCOPE_CASES = [
    ('def f():\n    comptime K[T: SomeTrait] = T.run\n    pass\n\ndef g(ctx):\n    ctx.enqueue_function[K]()\n',
     6, 'K', 'K'),
    ('def f(ctx):\n    comptime K[T: SomeTrait] = T.run\n    ctx.enqueue_function[K]()\n', 3, 'K', None),
    ('def f():\n    comptime K = other\n\ndef g(ctx):\n    ctx.enqueue_function[K]()\n', 5, 'K', 'K'),
    ('comptime K = other\n\ndef g(ctx):\n    if c:\n        ctx.enqueue_function[K]()\n', 5, 'K', 'other'),
    ('def g(ctx):\n    comptime K = other\n    ctx.enqueue_function[mod.K]()\n', 3, 'mod.K', 'K'),
    ('struct S:\n    comptime K = other\n\n    def run(self, ctx):\n        ctx.enqueue_function[Self.K]()\n', 5,
     'Self.K', 'other'),
    ('struct S:\n    def a(self):\n        comptime K = other\n\n    def b(self, ctx):\n'
     '        ctx.enqueue_function[Self.K]()\n', 6, 'Self.K', 'K'),
]

# `owner_in`: (text, launch line, launched name, want): a qualifier that is a struct, directly, through a plain alias
# in scope (with parameters) or as a plain alias's target's, or through two aliases, the first parametric with a
# fixed target; for `Self.`, the struct around the launch; none for an unqualified name, a parametric alias of the
# qualifier whose target is its parameter, or a plain alias out of scope. Each alias read where the one before it is
# bound: a module's `Q = A` and `K = Q` with a local `Q = B` in the launching function give `K.run`'s `A`, directly
# and through a launched alias `k = K.run`; a module's `K = A` and `k = K.run` with a local `K = B` give `k`'s `A`;
# the control, `K = Q` bound after the local `Q = B`, gives `B`.
OWNER_CASES = [
    ('def g(ctx):\n    comptime KernelType = Big[4]\n    ctx.enqueue_function[KernelType.kernel]()\n', 3,
     'KernelType.kernel', 'Big'),
    ('def g(ctx):\n    ctx.enqueue_function[pkg.Big.kernel]()\n', 2, 'pkg.Big.kernel', 'Big'),
    ('def g(ctx):\n    comptime k = Big.run\n    ctx.enqueue_function[k]()\n', 3, 'k', 'Big'),
    ('struct S:\n    def b(self, ctx):\n        ctx.enqueue_function[Self.kernel]()\n', 3, 'Self.kernel', 'S'),
    ('def g(ctx):\n    ctx.enqueue_function[kernel]()\n', 2, 'kernel', None),
    ('def g(ctx):\n    comptime KernelType[T: X] = T\n    ctx.enqueue_function[KernelType.kernel]()\n', 3,
     'KernelType.kernel', None),
    ('def g(ctx):\n    comptime P[m: Int] = Big[\n        m\n    ]\n    comptime R = P[3]\n'
     '    ctx.enqueue_function[R.kernel]()\n', 6, 'R.kernel', 'Big'),
    ('def f():\n    comptime KernelType = Big[4]\n\ndef g(ctx):\n    ctx.enqueue_function[KernelType.kernel]()\n', 5,
     'KernelType.kernel', 'KernelType'),
    ('comptime Q = A\ncomptime K = Q\n\ndef g(ctx):\n    comptime Q = B\n    ctx.enqueue_function[K.run]()\n', 6,
     'K.run', 'A'),
    ('comptime Q = A\ncomptime K = Q\n\ndef g(ctx):\n    comptime Q = B\n    comptime k = K.run\n'
     '    ctx.enqueue_function[k]()\n', 7, 'k', 'A'),
    ('comptime K = A\ncomptime k = K.run\n\ndef g(ctx):\n    comptime K = B\n    ctx.enqueue_function[k]()\n', 6,
     'k', 'A'),
    ('comptime Q = A\n\ndef g(ctx):\n    comptime Q = B\n    comptime K = Q\n    ctx.enqueue_function[K.run]()\n', 6,
     'K.run', 'B'),
]
# `where` at a launch in dispatch.mojo of a `kernel` that two files of its package define as free functions: for a
# struct's method, none in the struct, the fallback to the owner struct's file, else the package's first; for an
# unqualified name, the package's first free function (the control).
WHERE_DEFS = {'kernel': [('max/kernels/src/nn/a/compress.mojo', 214, None),
                         ('max/kernels/src/nn/a/sparse.mojo', 1597, None)]}
WHERE_STRUCTS = {'Big': {'max/kernels/src/nn/a/sparse.mojo'}}
# `def_name` at a line and the next: the bracket on the line or, after a name that ends the line, on the next; a
# name at the line's end with no bracket next, and a commented-out definition, define nothing (the controls).
DEF_CASES = [('def f(x):', '', 'f'), ('    fn g[T: AnyType](x: T):', '', 'g'), ('def f', '(x):', 'f'),
             ('@always_inline fn h  ', '    [T: AnyType](x: T):', 'h'),
             ('def k', 'pass', None), ('    # def m', '(x)', None)]
WHERE_CASES = [('Big', ('max/kernels/src/nn/a/sparse.mojo', 1597, NO_METHOD)),
               (None, ('max/kernels/src/nn/a/compress.mojo', 214, FREE)),
               ('Other', ('max/kernels/src/nn/a/compress.mojo', 214, NO_STRUCT))]
# `where` at an unqualified launch of a name a function defines nested in another (`def_index`'s owner, the enclosing
# function): files and their texts, and (launching file, launch line, the files whose definitions count, want). The
# nested `zero_counts` of g/nan.mojo is cited at its enclosing function's launch, and is no free candidate of a launch
# in g/other.mojo (which cites h/free.mojo's free one, not its own package's nested one; with no free one, none: the
# fallback never cites a function nested in one not around the launch); the controls, in k/mod.mojo, a module-level
# function of the same name as a nested one: a launch in the enclosing function cites the nested one, a launch in
# another function the module-level one.
NESTED_FILES = {
    'max/kernels/src/g/nan.mojo': 'def nan_check_count(ctx):\n    def zero_counts():\n        pass\n'
                                  '    ctx.enqueue_function[zero_counts]()\n',
    'max/kernels/src/h/free.mojo': 'def zero_counts():\n    pass\n',
    'max/kernels/src/g/other.mojo': 'def other(ctx):\n    ctx.enqueue_function[zero_counts]()\n',
    'max/kernels/src/k/mod.mojo': 'def zero_counts():\n    pass\n\ndef nan_check_count(ctx):\n    def zero_counts():\n'
                                  '        pass\n    ctx.enqueue_function[zero_counts]()\n\ndef other(ctx):\n'
                                  '    ctx.enqueue_function[zero_counts]()\n'}
NESTED_CASES = [
    ('g/nan.mojo', 4, ('g/nan.mojo', 'h/free.mojo'), ('g/nan.mojo', 2, NESTED)),
    ('g/other.mojo', 2, ('g/nan.mojo', 'h/free.mojo'), ('h/free.mojo', 1, FREE)),
    ('g/other.mojo', 2, ('g/nan.mojo',), None),
    ('k/mod.mojo', 7, ('k/mod.mojo',), ('k/mod.mojo', 5, NESTED)),
    ('k/mod.mojo', 10, ('k/mod.mojo',), ('k/mod.mojo', 1, FREE)),
]
# A launch of an alias whose target is unqualified, the target looked up where the alias is bound (`scope_of`), as
# `main` reads it: (text, launch line, launched name, want: (cited line, how) or None). A module's `f` and `comptime
# K = f`, an `f` nested in the launching `g`: `K` names the module's `f` (line 1), bound outside `g`; the controls,
# `K = f` bound in `g` after its nested `f` (the nested one, line 5), and the unaliased `f` launched in `g` (the
# nested one, line 7); `K = f` bound in `h`, an `f` nested in `h` and one in `g`, `K` launched in `h` after `g`'s
# (`h`'s, line 2).
ALIAS_SCOPE_CASES = [
    ('def f():\n    pass\n\ncomptime K = f\n\ndef g(ctx):\n    def f():\n        pass\n    ctx.enqueue_function[K]()\n',
     9, 'K', (1, FREE)),
    ('def f():\n    pass\n\ndef g(ctx):\n    def f():\n        pass\n    comptime K = f\n    ctx.enqueue_function[K]()\n',
     8, 'K', (5, NESTED)),
    ('def f():\n    pass\n\ncomptime K = f\n\ndef g(ctx):\n    def f():\n        pass\n    ctx.enqueue_function[f]()\n',
     9, 'f', (7, NESTED)),
    ('def h(ctx):\n    def f():\n        pass\n    comptime K = f\n    def g():\n        def f():\n            pass\n'
     '        pass\n    ctx.enqueue_function[K]()\n', 9, 'K', (2, NESTED)),
]
# `scan_launches` over a README with a launch in a code block and a Mojo source with one: the source's launch is the
# only site, the README is skipped and never read.
SCAN_FILES = {'max/examples/x/README.md': '```mojo\nctx.enqueue_function[readme_kernel]()\n```\n',
              'max/examples/x/k.mojo': 'def go(ctx):\n    ctx.enqueue_function[kernel]()\n'}
SCAN_WANT = ([('max/examples/x/k.mojo', 2, 'kernel')], [], ['max/examples/x/README.md'], ['max/examples/x/k.mojo'])
# One file's launches, read by `def_index`, `resolve_in`, `owner_in` and `where` as `main` reads them: (launch line,
# launched name, want: (function, cited line, how) or None). Two structs define a `run` each (`B`'s header broken
# across lines), a free function `run` too: an alias of the second struct, launched, cites `B.run` (line 11, not
# the first `run` of the file); `Self.run` cites its own struct's (in `A`, the control, and in `B`); the unqualified
# `run` cites the free function; a free `kern` (the control); an alias whose target's parameters span lines before
# `.run`; an alias of a conditional expression (not followed); a method of an `__extension A`, its struct's.
CHAIN_TEXT = ('struct A:\n    def run(self):\n        pass\n\n    def go(self, ctx):\n'
              '        ctx.enqueue_function[Self.run]()\n\nstruct B[\n    n: Int\n](Copyable):\n'
              '    def run(self):\n        pass\n\n    def go(self, ctx):\n        ctx.enqueue_function[Self.run]()\n\n'
              'def run():\n    pass\n\ndef kern():\n    pass\n\ndef launch(ctx):\n    comptime Q = B[4]\n'
              '    comptime kernel = Q.run\n    ctx.enqueue_function[kernel]()\n    ctx.enqueue_function[run]()\n'
              '    ctx.enqueue_function[kern]()\n    comptime k2 = B[\n        4\n    ].run[1]\n'
              '    ctx.enqueue_function[k2]()\n    comptime k3 = A[1].run if c else B[2].run\n'
              '    ctx.enqueue_function[k3]()\n\n__extension A:\n    def ext(self, ctx):\n'
              '        ctx.enqueue_function[Self.ext]()\n')
CHAIN_CASES = [(26, 'kernel', ('run', 11, METHOD)), (6, 'Self.run', ('run', 2, METHOD)),
               (15, 'Self.run', ('run', 11, METHOD)), (27, 'run', ('run', 17, FREE)), (28, 'kern', ('kern', 20, FREE)),
               (32, 'k2', ('run', 11, METHOD)), (34, 'k3', None), (38, 'Self.ext', ('ext', 37, METHOD))]


# A launch through a chain of aliases, as `main` reads it: (text, a second file's text defining more functions,
# launch line, launched name, want: (file, cited line, how) or None). `comptime K1 = f` and `comptime K2 = K1`, a
# launch of `K2`: `f` (line 1), with no function `K1` and with another file's function `K1` (the binding wins over the
# global name index); a module's `A = B` and `B = A` (a cycle in Mojo's module scope), a launch of `B`, another file's
# function `A`: no candidate; a parametric alias in the middle of the chain: none; the controls: one alias (`f`), a
# chain ending at a struct's method (`S.run`, line 5), and a chain whose middle hop is read where `K2` is bound (the
# module's `K1 = f`, not the launching function's own `K1 = h`).
CHAIN_ALIAS = 'def f():\n    pass\n\ncomptime K1 = f\ncomptime K2 = K1\n\ndef g(ctx):\n    ctx.enqueue_function[K2]()\n'
ALIAS_CHAIN_CASES = [
    (CHAIN_ALIAS, '', 8, 'K2', ('m.mojo', 1, FREE)),
    (CHAIN_ALIAS, 'def K1():\n    pass\n', 8, 'K2', ('m.mojo', 1, FREE)),
    ('comptime A = B\ncomptime B = A\n\ndef g(ctx):\n    ctx.enqueue_function[B]()\n', 'def A():\n    pass\n', 5, 'B',
     None),
    ('comptime K1[T: X] = T.run\ncomptime K2 = K1\n\ndef g(ctx):\n    ctx.enqueue_function[K2]()\n',
     'def K1():\n    pass\ndef run():\n    pass\n', 5, 'K2', None),
    ('def f():\n    pass\n\ncomptime K = f\n\ndef g(ctx):\n    ctx.enqueue_function[K]()\n', '', 7, 'K',
     ('m.mojo', 1, FREE)),
    ('def f():\n    pass\n\nstruct S:\n    def run(self):\n        pass\n\ncomptime K1 = S.run\ncomptime K2 = K1\n\n'
     'def g(ctx):\n    ctx.enqueue_function[K2]()\n', '', 12, 'K2', ('m.mojo', 5, METHOD)),
    ('def f():\n    pass\n\ndef h():\n    pass\n\ncomptime K1 = f\ncomptime K2 = K1\n\ndef g(ctx):\n'
     '    comptime K1 = h\n    ctx.enqueue_function[K2]()\n', '', 12, 'K2', ('m.mojo', 1, FREE)),
]
# An alias's value, as `follow` reads it at a launch of `k` on the next line: (the value, want: (the name the chain
# ends at, why it gives none)). The reviewer's `(a.launch) if flag else b.launch`, its parenthesized whole and its
# bare form (a conditional expression: two functions, none followed); a call's result, an operator's, a literal and
# a declaration with no value (no name, none followed); the controls: a parenthesized whole name, one with its
# parameter lists and members read inside and after the parentheses, a member after a member, and a target whose
# parameters span lines, indented or at column 0 (lines inside brackets close no scope, `continued`).
FOLLOW_CASES = [('(a.launch) if flag else b.launch', (None, CHAIN_CONDITIONAL)),
                ('(a.launch if flag else b.launch)', (None, CHAIN_CONDITIONAL)),
                ('a.launch if flag else b.launch', (None, CHAIN_CONDITIONAL)),
                ('make(a.launch)', (None, CHAIN_VALUE)), ('a.launch + 1', (None, CHAIN_VALUE)),
                ('4', (None, CHAIN_VALUE)), (None, (None, CHAIN_VALUE)),
                ('(a.launch)', ('a.launch', None)), ('(\n        K[N].run\n    )[cfg].f', ('K.run.f', None)),
                ('K[N].run.inner', ('K.run.inner', None)), ('K[\n        N\n    ].run[1]', ('K.run', None)),
                ('K[\nN\n].run[1]', ('K.run', None))]
# `elementwise_calls`: two definitions (`def` and `fn`), a call on its own line, two calls on one line, a call in a
# comment and one in a docstring, a qualified method call (`Op.elementwise[`), and a name that only ends in it: 3.
ELEMENTWISE_TEXT = ('def elementwise[w: Int](x: Int):\n    pass\n\nfn elementwise[w: Int]():\n    pass\n\n'
                    'def go(ctx):\n    elementwise[\n        4\n    ](f, ctx)\n    elementwise[1](a); elementwise[2](b)\n'
                    '    # elementwise[3](c)\n    """Calls `elementwise[...]`."""\n    Op.elementwise[d](x)\n'
                    '    _elementwise[1](y)\n')
ELEMENTWISE_WANT = 3


def self_test() -> int:
    """Check `launches` on `LAUNCH_CASES`, `resolve_in` on an alias and on `SCOPE_CASES`, `owner_in` on
    `OWNER_CASES`, `def_name` on `DEF_CASES`, `where` on `WHERE_CASES` and `NESTED_CASES`, the four on
    `CHAIN_TEXT`'s launches (`CHAIN_CASES`, with `conditional_at`), the four with `scope_of` on
    `ALIAS_SCOPE_CASES` and `ALIAS_CHAIN_CASES` (alias chains, `follow`), `follow` on `FOLLOW_CASES` (an alias's
    whole value), `elementwise_calls` on `ELEMENTWISE_TEXT`,
    `scan_launches` on `SCAN_FILES`, `count_theorems` on
    `THEOREM_CASES`, `proved_functions` on `PROVED_*` at each kind, with no kinds table, with tables of no row, with an
    `unclassified` row, with the four-column table keyed by the entry and with the five-column table's witness
    column, its refusal of the kind `unclassified`, and
    `theorem_kinds` on `KINDS_BAD`; print each failure and return 1 if there is one."""
    bad = []
    for text, want, other in LAUNCH_CASES:
        if (got := launches(text)) != (want, other):
            bad.append(f'launches({text!r}) is {got!r}, not {(want, other)!r}')
    lines = mojo_code('comptime kernel = mod.real_kernel\nctx.enqueue_function[kernel, kernel]()\n').split('\n')
    if (got := resolve_in(lines, 2, 'kernel', {'real_kernel': []})) != 'real_kernel':
        bad.append(f'resolve_in at an alias is {got!r}')
    # an alias whose target is one of its own parameters, nearer the launch than a plain alias of the name: not
    # followed (neither to the plain alias's function nor to the module's `T.run`); the control, the plain alias alone
    lines = mojo_code('comptime K = real_kernel\ncomptime K[T: SomeTrait] = T.run\n'
                      'ctx.enqueue_function[K[Impl]]()\n').split('\n')
    if (got := (resolve_in(lines, 3, 'K', {'real_kernel': [], 'run': []}),
                resolve_in(lines[:1] + lines[2:], 2, 'K', {'real_kernel': [], 'run': []}))) != (None, 'real_kernel'):
        bad.append(f'resolve_in at a parametric alias, the control: {got!r}')
    for text, ln, name, want in SCOPE_CASES:
        if (got := resolve_in(mojo_code(text).split('\n'), ln, name, SCOPE_DEFS)) != want:
            bad.append(f'resolve_in({text!r}, {ln}, {name!r}) is {got!r}, not {want!r}')
    for text, ln, name, want in OWNER_CASES:
        if (got := owner_in(mojo_code(text).split('\n'), ln, name, def_index(text)[2])) != want:
            bad.append(f'owner_in({text!r}, {ln}, {name!r}) is {got!r}, not {want!r}')
    for line, after, want in DEF_CASES:
        if (got := def_name(line, lambda: after)) != want:
            bad.append(f'def_name({line!r}, {after!r}) is {got!r}, not {want!r}')
    for owner, want in WHERE_CASES:
        if (got := where(WHERE_DEFS, WHERE_STRUCTS, 'kernel', 'max/kernels/src/nn/a/dispatch.mojo', owner)) != want:
            bad.append(f'where at owner {owner!r} is {got!r}, not {want!r}')
    src = 'max/kernels/src/'
    for launch, ln, files, want in NESTED_CASES:
        ndefs = collections.defaultdict(list)
        for f in files:
            for name, dl, typ in def_index(NESTED_FILES[src + f])[0]:
                ndefs[name].append((src + f, dl, typ))
        enclosing = def_index(NESTED_FILES[src + launch])[3][ln - 1]
        got = where(ndefs, {}, 'zero_counts', src + launch, None, enclosing)
        if (got := got and (got[0].removeprefix(src), *got[1:])) != want:
            bad.append(f'where at {launch}:{ln} over {files} (a nested function) is {got!r}, not {want!r}')
    found, types, around, _ = def_index(CHAIN_TEXT)
    cdefs, cstructs, lines = collections.defaultdict(list), collections.defaultdict(set), mojo_code(CHAIN_TEXT).split('\n')
    for name, ln, typ in found:
        cdefs[name].append(('m.mojo', ln, typ))
    for name in types:
        cstructs[name].add('m.mojo')
    for ln, name, want in CHAIN_CASES:
        target = resolve_in(lines, ln, name, cdefs)
        got = target and (target, *where(cdefs, cstructs, target, 'm.mojo', owner_in(lines, ln, name, around))[1:])
        if got != want:
            bad.append(f'the launch of {name!r} at CHAIN_TEXT:{ln} cites {got!r}, not {want!r}')
    for text, ln, name, want in ALIAS_SCOPE_CASES:
        found, _, around, inside = def_index(text)
        adefs, alines = collections.defaultdict(list), mojo_code(text).split('\n')
        for fname, dl, typ in found:
            adefs[fname].append(('m.mojo', dl, typ))
        target = resolve_in(alines, ln, name, adefs)
        got = target and where(adefs, {}, target, 'm.mojo', owner_in(alines, ln, name, around),
                               scope_of(alines, ln, name, inside))
        if (got := got and got[1:]) != want:
            bad.append(f'the launch of {name!r} at line {ln} of {text!r} cites {got!r}, not {want!r}')
    for text, other, ln, name, want in ALIAS_CHAIN_CASES:
        adefs, alines = collections.defaultdict(list), mojo_code(text).split('\n')
        found, types, around, inside = def_index(text)
        for fname, dl, typ in found:
            adefs[fname].append(('m.mojo', dl, typ))
        astructs = {t: {'m.mojo'} for t in types}
        for fname, dl, typ in def_index(other)[0]:
            adefs[fname].append(('o.mojo', dl, typ))
        target = resolve_in(alines, ln, name, adefs)
        got = target and where(adefs, astructs, target, 'm.mojo', owner_in(alines, ln, name, around),
                               scope_of(alines, ln, name, inside))
        if got != want:
            bad.append(f'the launch of {name!r} at line {ln} of the alias chain {text!r} cites {got!r}, not {want!r}')
    for value, want in FOLLOW_CASES:
        text = f'def g(ctx):\n    comptime k{"" if value is None else " = " + value}\n    ctx.enqueue_function[k]()\n'
        flines = mojo_code(text).split('\n')
        if (got := follow(flines, len(flines) - 1, 'k')) and (got[0], got[3]) != want:
            bad.append(f'follow at an alias of {value!r} is {(got[0], got[3])!r}, not {want!r}')
    if (got := elementwise_calls(ELEMENTWISE_TEXT)) != ELEMENTWISE_WANT:
        bad.append(f'elementwise_calls(ELEMENTWISE_TEXT) is {got}, not {ELEMENTWISE_WANT}')
    read = []
    got = scan_launches(list(SCAN_FILES), lambda p: read.append(p) or SCAN_FILES[p], {}, {})
    if (got := (*got, read)) != SCAN_WANT:
        bad.append(f'scan_launches over {list(SCAN_FILES)} is {got!r}, not {SCAN_WANT!r}')
    if not conditional_at(lines, 34, 'k3') or conditional_at(lines, 26, 'kernel'):
        bad.append('conditional_at at CHAIN_TEXT:34 (a conditional alias) and :26 (the control) is wrong')
    for text, want in THEOREM_CASES:
        if (got := count_theorems(text)) != want:
            bad.append(f'count_theorems({text!r}) is {got}, not {want}')
    cases = [(kinds, kind, want) for kinds in (PROVED_KINDS, PROVED_KINDS3)
             for kind, want in (('correct', PROVED_WANT), ('safe', SAFE_WANT), ('summary', {}))]
    cases += [(PROVED_BOTH, kind, want) for kind, want in BOTH_WANT.items()]
    cases += [(None, kind, want) for kind, want in PROVED_NONE.items()]
    cases += [(kinds, kind, {}) for kinds in PROVED_EMPTY for kind in KINDS]
    cases += [(PROVED_UNCL, kind, want) for kind, want in UNCL_WANT.items()]
    for kinds, kind, want in cases:
        if (got := proved_functions(PROVED_PROGRAMS, PROVED_MANIFEST, PROVED_ROWS, kinds, kind)) != want:
            bad.append(f'proved_functions on PROVED_* at {kind} ({kinds!r}) is {got!r}, not {want!r}')
    for programs, kind, want in SIX_WANT:
        if (got := proved_functions(programs, PROVED_MANIFEST, PROVED_ROWS, PROVED_KINDS, kind)) != want:
            bad.append(f'proved_functions on the six-column table at {kind} is {got!r}, not {want!r}')
    for programs, kind, want in FOUR_WANT:
        if (got := proved_functions(programs, PROVED_MANIFEST, PROVED_ROWS, PROVED_KINDS4, kind)) != want:
            bad.append(f'proved_functions on the four-column kinds at {kind} is {got!r}, not {want!r}')
    for kinds, kind, want in FIVE_WANT:
        if (got := proved_functions(PROVED_SIX_OK, PROVED_MANIFEST, PROVED_ROWS, kinds, kind)) != want:
            bad.append(f'proved_functions on the five-column kinds at {kind} ({kinds!r}) is {got!r}, not {want!r}')
    try:
        proved_functions(PROVED_PROGRAMS, PROVED_MANIFEST, PROVED_ROWS, PROVED_UNCL, UNCLASSIFIED)
        bad.append(f'proved_functions at kind {UNCLASSIFIED!r} is accepted')
    except ValueError:
        pass
    for kinds in KINDS_BAD:
        try:
            theorem_kinds(kinds)
            bad.append(f'theorem_kinds({kinds!r}) is accepted')
        except ValueError:
            pass
    n = (len(LAUNCH_CASES) + 2 + len(SCOPE_CASES) + len(OWNER_CASES) + len(DEF_CASES) + len(WHERE_CASES)
         + len(NESTED_CASES) + len(CHAIN_CASES) + len(ALIAS_SCOPE_CASES) + len(ALIAS_CHAIN_CASES)
         + len(FOLLOW_CASES) + 1 + 1
         + 1 + len(THEOREM_CASES)
         + len(cases) + len(SIX_WANT) + len(FOUR_WANT) + len(FIVE_WANT) + 1 + len(KINDS_BAD))
    print('\n'.join(bad) or f'self-test: {n} cases pass')
    return 1 if bad else 0


def main(argv: list[str]) -> int:
    if argv[1:2] == ['history']:
        return history()
    if argv[1:2] == ['--self-test']:
        return self_test()
    if argv[1:2] != ['universe'] or len(argv) != 4:
        print(__doc__)
        return 2
    clone = argv[2]
    commit = git(clone, 'rev-parse', '--verify', f'{argv[3]}^{{commit}}').strip()
    date = git(clone, 'log', '-1', '--format=%cs', commit).strip()
    files: dict[str, list[str]] = {}   # path -> lines of mojo_code, of the launching files
    texts: dict[str, str] = {}   # path -> text, of the launching files
    mentioning = [path.split(':', 1)[1] for path in
                  git(clone, 'grep', '-I', '-l', '-E', 'enqueue_function', commit, '--', *PATHS).splitlines()]
    sites, others, skipped = scan_launches(mentioning, lambda path: git(clone, 'show', f'{commit}:{path}'), texts, files)
    defs = collections.defaultdict(list)   # function name -> [(path, line, its type or None)], `def_index`'s
    structs = collections.defaultdict(set)   # struct name -> paths defining it
    around: dict[str, list[str | None]] = {}   # path -> the struct around each line (`def_index`)
    inside: dict[str, list[tuple]] = {}   # path -> the functions around each line (`def_index`)
    for path in mojo_sources([path.split(':', 1)[1] for path in git(
            clone, 'grep', '-I', '-l', '-E', r'(def|fn|struct)\s+[A-Za-z_]', commit, '--', *PATHS).splitlines()])[0]:
        found, types, around[path], inside[path] = def_index(texts.get(path) or git(clone, 'show', f'{commit}:{path}'))
        for name, ln, typ in found:
            defs[name].append((path, ln, typ))
        for name in types:
            structs[name].add(path)

    def resolve(path: str, ln: int, name: str) -> str | None:
        return resolve_in(files[path], ln, name, defs)

    kernels: dict[tuple[str, str, int], set] = collections.defaultdict(set)
    unresolved, parametric, conditional, valued = set(), set(), set(), set()
    hidden = []   # (path, line) of the launches of a name whose only definitions are nested elsewhere (`where`)
    picked = collections.Counter()   # how `where` picked each launch's definition
    for path, ln, name in sites:
        target = resolve(path, ln, name)
        if target is None:
            {CHAIN_PARAMETRIC: parametric, CHAIN_CONDITIONAL: conditional,
             CHAIN_VALUE: valued}.get(follow(files[path], ln, name)[3], unresolved).add(name)
            continue
        cited = where(defs, structs, target, path, owner_in(files[path], ln, name, around.get(path)),
                      scope_of(files[path], ln, name, inside.get(path)))
        if cited is None:
            hidden.append((path, ln))
            continue
        dpath, dline, how = cited
        picked[how] += 1
        kernels[(target, dpath, dline)].add((path, ln))
    elementwise = sum(elementwise_calls(git(clone, 'show', f'{commit}:{path}')) for path in mojo_sources(
        [l.split(':', 1)[1] for l in git(clone, 'grep', '-l', '-E', r'elementwise\[', commit, '--',
                                          'max/kernels/src').splitlines()])[0])
    rows = sorted(kernels.items(), key=lambda kv: (area(kv[0][1]), kv[0][0], kv[0][1]))
    named = lambda names: f' ({", ".join(sorted(names))})' if names else ''
    sites_at = lambda at: (f' ({", ".join(f"{p}:{l}" for p, l in sorted(at)[:3])}{", ..." if len(at) > 3 else ""})'
                           if at else '')
    out = [f'# Modular GPU kernels at modular/modular@{commit} ({date}), written by scripts/kernel_universe.py.',
           f'# {len(rows)} kernels launched with enqueue_function from {len(sites)} launch sites; '
           f'of the launches of a function, {picked[METHOD]} name a struct\'s method (`Q.f` or `Self.f`, through the '
           f'launching file\'s aliases) and cite `f` in the body of struct `Q` (or of an `__extension Q`), '
           f'{picked[NESTED]} a name with no struct and cite a function of it nested in a function around the launch, '
           f'{picked[FREE]} a name with no struct and cite a free function of it, and '
           f'{sum(picked.values()) - picked[METHOD] - picked[NESTED] - picked[FREE]} fall back to any '
           f'definition of the name (in a file defining the struct, else the launching file, its package, the first: '
           f'{picked[NO_METHOD]} whose struct defines no method of the name, {picked[NO_STRUCT]} whose qualifier is no '
           f'struct defined here, a module or a type parameter, {picked[NO_FREE]} with no struct read, unqualified or '
           f'qualified through a parametric alias, and no free function of the name, none of these a function nested '
           f'in another); {len(hidden)} launch a name whose only definitions are functions nested in others that are '
           f'not around the line where it is looked up, and are not listed{sites_at(hidden)}; '
           f'{len(unresolved)} launched names are type parameters, not functions ({", ".join(sorted(unresolved))}); '
           f'{len(parametric)} are parametric aliases, not followed{named(parametric)}; '
           f'{len(conditional)} are aliases of a conditional expression (two functions), not followed{named(conditional)}; '
           f'{len(valued)} are aliases of another value that is no name (a call\'s result, an operator\'s, a literal), '
           f'not followed{named(valued)}; '
           f'{len(others)} uses of enqueue_function name no function in brackets (a compiled function passed as a value) '
           f'and are not listed{sites_at(others)}; '
           f'{elementwise} calls of the elementwise helper in the Mojo code of max/kernels/src (each unqualified '
           f'`elementwise[` outside comments and strings, one per occurrence; a `def elementwise[` definition and a '
           f'qualified `Q.elementwise[` method call are no call) build further kernels from closures and are not listed; '
           f'{len(skipped)} files that mention enqueue_function are no Mojo source and are not read{named(skipped)}.',
           'name\tarea\tpath\tline\tlaunch_sites']
    out += [f'{n}\t{area(p)}\t{p}\t{l}\t{len(s)}' for (n, p, l), s in rows]
    OUT.write_text('\n'.join(out) + '\n')
    by_area = collections.Counter(area(p) for (n, p, l), _ in rows)
    print(f'{len(rows)} kernels, {len(sites)} launch sites, {len(unresolved)} unresolved, {len(others)} other uses, '
          f'{len(hidden)} of nested functions elsewhere, {len(skipped)} files not Mojo, {elementwise} elementwise calls; '
          + ', '.join(f'{a} {c}' for a, c in by_area.most_common()))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
