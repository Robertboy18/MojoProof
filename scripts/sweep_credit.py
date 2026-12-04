#!/usr/bin/env python3
"""Keep's crediting rules for the sweep (scripts/safe_sweep.py, which imports every name of this
module, its steps and its self-test reading them there): the universe's definitions
(`universe_rows`, by name `universe_keys`), a Mojo file's imports (`imports`, `module_matches`,
`imported`) and the function a name refers to by them (`fn_path`); the universe function an
emitted kernel's name specializes (`universe_fn`, `credited`, `cut_candidates`,
`named_candidates`, `module_keys`) or may specialize (`ambiguous`); the names a function gives its
kernels by `@__name` (`def_templates`, by name `name_templates` and `by_name`, with
`decorator_lines`, `name_strings`, `literal_end`, `placeholder_end` and `template`); the library
modules' functions (`module_defs`); keep's decision for one kernel (`keep_credit`, with
`explains` and `kept_path`, and ambiguous.tsv's reasons `ALIKE`, `LOCAL`, `SAME_NAME`, `OWN_TOO`,
`NO_MATCH`, `UNREACHED`, `CONFLICT`, `UNDECIDED`, `SAME_NAME_DEF`, `OFF_DEF` and `OFF_NAMED`,
with `named_by` and `template_lines`);
the definition a credited kernel specializes (`def_line`, of the lines `def_lines` gives); and
the commit universe.tsv was written at (`universe_commit`). safe_sweep.py's docstring says how keep
uses them."""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import kernel_universe  # noqa: E402  (read only: its comment and string reader, `mojo_code`)
from sweep_graph import *  # noqa: E402,F403  (`local_defs`, `line_depths`, `LIB`)


def universe_rows(text: str) -> list[tuple[str, str, int]]:
    """The definitions of universe.tsv's text, each keyed by (source path, name, line) (its
    `path`, `name` and `line` columns, the line of the definition's `def`; comment lines skipped),
    in the file's order, without repetition: two definitions of one name in one file are two
    rows, as two functions of one name in two files are. The sweep's identity of a function."""
    out = []
    for line in text.split('\n'):
        cols = line.split('\t')
        if line.startswith('#') or len(cols) < 5 or cols[0] == 'name' or not cols[3].isdigit():
            continue
        if (cols[2], cols[0], int(cols[3])) not in out:
            out.append((cols[2], cols[0], int(cols[3])))
    return out


UNIVERSE_AT = re.compile(r'# Modular GPU kernels at modular/modular@([0-9a-f]{40}) ')


def universe_commit(text: str) -> str | None:
    """The modular/modular commit universe.tsv's text was written at (its first line, as
    `kernel_universe.py universe` writes it), None when its first line names none."""
    m = UNIVERSE_AT.match(text)
    return m.group(1) if m else None


def universe_keys(rows: list[tuple[str, str, int]]) -> list[tuple[str, str]]:
    """The (source path, name) of each definition of `rows` (`universe_rows`), in order, without
    repetition: the key a kernel's name is credited by (`credited`), which a definition's line
    then refines (`def_line`)."""
    return list(dict.fromkeys((p, n) for p, n, _ in rows))


def def_lines(rows: list[tuple[str, str, int]]) -> dict[tuple[str, str], list[int]]:
    """(source path, name) -> the lines of its definitions in `rows` (`universe_rows`), sorted."""
    out: dict[tuple[str, str], list[int]] = {}
    for p, n, line in rows:
        out.setdefault((p, n), []).append(line)
    return {k: sorted(v) for k, v in out.items()}


IMPORT = re.compile(r'^\s*from\s+([\w.]+)\s+import\s+(\([^)]*\)|[^\n]*)'
                    r'|^\s*import\s+([\w.]+)', re.M)


def imports(text: str) -> list[tuple[str, set[str] | None]]:
    """The modules a Mojo file imports, outside comments and strings: (module, the names `from
    module import ...` brings, `as` renamings by their original name, `*` kept) for a `from`
    import, (module, None) for `import module`."""
    out = []
    for m in IMPORT.finditer(kernel_universe.mojo_code(text)):
        if m.group(3):
            out.append((m.group(3), None))
            continue
        names = {w.split()[0] for w in re.sub(r'[()]', ' ', m.group(2)).split(',') if w.split()}
        out.append((m.group(1), names))
    return out


def module_matches(path: str, module: str) -> bool:
    """Whether the Mojo file at `path` is the module `module` (`a.b.c`): the path, without
    `.mojo` and a final `/__init__`, ends with `/a/b/c` or is `a/b/c`."""
    stem = re.sub(r'(/__init__)?\.mojo$', '', path)
    tail = module.replace('.', '/')
    return stem == tail or stem.endswith('/' + tail)


def fn_path(name: str, text: str, paths: list[str]) -> str | None:
    """The universe function of name `name` that a Mojo file with text `text` refers to, given the
    source paths of the universe's functions of that name (`paths`): the one path when there is
    one, else the one path among them of a module the file imports `name` from (or imports whole),
    else None (the file's imports do not say which)."""
    if len(paths) == 1:
        return paths[0]
    hit = imported(name, text, paths)
    return hit.pop() if len(hit) == 1 else None


def imported(name: str, text: str, paths: list[str]) -> set[str]:
    """The paths of `paths` whose module a Mojo file with text `text` imports `name` from (`from
    m import name`, or `*`) or imports whole (`import m`), by `imports`."""
    return {p for p in paths for mod, ns in imports(text)
            if module_matches(p, mod) and (ns is None or name in ns or '*' in ns)}


CUT = re.compile(r'^(\w+?)(?:6A)+\w*?_[0-9a-f]{16}$')


def module_keys(path: str) -> set[str]:
    """The names a kernel name may begin with for the module of the Mojo file at `path`: each
    tail of its path's components (without `.mojo` and a final `/__init__`) joined by `_`
    (`max/kernels/src/nn/moe.mojo` gives `moe`, `nn_moe`, `src_nn_moe`, ...)."""
    parts = re.sub(r'(/__init__)?\.mojo$', '', path).split('/')
    return {'_'.join(parts[i:]) for i in range(len(parts))}


def universe_fn(kernel: str, fns: list[tuple[str, str]],
                defs: dict[str, set[str]] | None = None, names: dict | None = None) -> str | None:
    """The universe function kernel `kernel` specializes, of the functions `fns` ((source path,
    name), `universe_rows`): the longest name `n` with `kernel == n` or `kernel` starting with
    `n + '_'` (kernel_universe.proved_functions' rule), unless a template of a function of
    another name matches it with more literal characters than `n` has (`credited`: that
    function then, by the `@__name` rule below); else, for a name the compiler cut short
    (`CUT`: it ends in `_` and 16 hexadecimal digits, the hash the compiler puts after a cut, and
    has a `6A` run, the first of the parameter codes after the cut; its text before its first
    `6A` run: a module's name (`module_keys`), `_`, then the start of a function's name, at least
    one character, or a function's name and `_`, the cut in its parameters), the functions of the
    universe's modules whose path gives that module name and whose name begins with that start, or
    the longest of their names that, followed by `_`, begins it, of all the functions each module's
    file defines (`defs`: source path -> `local_defs` of its file, `module_defs`; a module with no
    entry gives none), launched or not: that function when it is the only one and a universe
    function, else None. So a cut name two functions of its module begin with maps to none. Else,
    for a name a function gives its kernels (`named_candidates`, the templates of its `@__name`
    decorator, `names`: source path -> `name_templates` of its file, `module_defs`), the one
    function of the universe's modules whose template matches it with the most literal
    characters, when that is a universe function; else None. The name of `credited`'s
    functions."""
    got = credited(kernel, fns, defs, names)
    return got[0][1] if got else None


def credited(kernel: str, fns: list[tuple[str, str]], defs: dict[str, set[str]] | None = None,
             names: dict | None = None) -> list[tuple[str, str]]:
    """The universe functions (source path, name) `universe_fn`'s rules credit kernel `kernel`
    to, sorted: by the first rule, every function of `fns` of the longest name it gives (one per
    module of the universe that defines a function of that name), unless a template reads more
    of `kernel` (`named_top`: more literal characters than that name has) and the templates that
    match it with the most are not that name's alone (`mha_bmm0_bfloat16_float32_False_…` is
    `_bmm0_bs`'s, `@__name(t"mha_bmm0_{q_type}_{p_type}_{ragged}")`, not `mha`'s; with `f` and
    `g` both `@__name(t"f_more_{n}")`, `f_more_7_…` is a tie, neither's: the prefix `f` breaks no
    tie of templates, `ambiguous`; a template of another function that reads as many characters
    as the name has is a tie too, `tied`); by the `@__name` rule then, or by the cut rule and then
    the `@__name` rule for a name the first rule gives none, the one function the rule matched,
    with the path of the module it matched in; else none."""
    hit = [n for _, n in fns if kernel == n or kernel.startswith(n + '_')]
    k, named = named_top(kernel, names)
    if tied(kernel, fns, names) is not None:
        return []
    if hit and (k < len(top := max(hit, key=len)) or {n for _, n in named} == {top}):
        return sorted({f for f in fns if f[1] == top})
    for got in ([] if hit else cut_candidates(kernel, fns, defs), named):
        if got:
            return sorted(got) if len(got) == 1 and next(iter(got)) in set(fns) else []
    return []


def kept_path(pairs: list[tuple[str, str]], text: str, reached: set[str]) -> tuple[str | None, str]:
    """The path keep records for a kept file (kept.tsv's `path`) from the library functions
    `credited` gives its kernel (`pairs`, one name), and '', or None and why there is none:
    the path of the one function; of two or more, the one path among theirs that the compiled
    test file (its text `text`) imports the name from (`fn_path`, a module imported whole among
    them) when the file reaches the name at that path in the call graph or at none of theirs
    (`reached`, order.tsv's `reaches` of the file for that name), else none (`CONFLICT`: the
    imports' one path and reaches of the name at other paths only are conflicting evidence);
    when the imports say none, the one path among theirs that the file reaches the name at,
    else none (`UNDECIDED`). With none, the kernel is credited to none (keep lists it in
    ambiguous.tsv, a row per function, with that reason)."""
    ps = [p for p, _ in pairs]
    if not ps:
        return None, UNDECIDED
    hit = set(ps) & reached
    if len(ps) == 1:
        return ps[0], ''
    if (p := fn_path(pairs[0][1], text, ps)) is not None:
        return (p, '') if p in hit or not hit else (None, CONFLICT)
    return (hit.pop(), '') if len(hit) == 1 else (None, UNDECIDED)


# ambiguous.tsv's `why`: the reason keep credits a kernel to none of its rows' functions
ALIKE = 'two or more functions match its name alike'
LOCAL = 'a function of the compiled file matches its name as well'
NO_MATCH = 'no function matches its name'
UNREACHED = 'the file neither reaches nor imports the one function of its name'
CONFLICT = 'the imports name one path and the reaches others'
UNDECIDED = 'neither the imports nor the reaches decide among the paths'
SAME_NAME = 'the compiled file defines a function of its name too, and reaches no one library one'
SAME_NAME_DEF = ('two or more definitions of its function\'s name in one file, and nothing tells '
                 'which of them it specializes')
OWN_TOO = ('the compiled file launches its own function of its name too, and nothing in its name '
           'tells which it specializes')
OFF_DEF = ('the file reaches a function of its name at the path that is no universe definition, '
           'and nothing in its name tells which it specializes')
OFF_NAMED = ('the @__name template that matches its name best is that of a definition of its '
             'function\'s name at the path that is no universe definition')


def template_lines(kern: str, fn: str, templates: dict) -> set[int]:
    """The lines of the definitions of `fn` in one file whose `@__name` templates (`templates`:
    (name, line) -> templates, `def_templates` of the file: every definition it has, a universe
    definition or not) match kernel `kern` whole with the most literal characters; empty when
    none matches. Two or more are a tie: each could have written the name."""
    hits = [(k, line) for (n, line), ts in templates.items() if n == fn
            for k, r in ts if r.fullmatch(kern)]
    top = max((k for k, _ in hits), default=None)
    return {line for k, line in hits if k == top}


def named_by(kern: str, path: str, fn: str, lines: dict[tuple[str, str], list[int]],
             templates: dict) -> bool:
    """Whether kernel `kern`'s name is one a universe definition of `fn` at `path` gives its
    kernels and no other definition of the file does: the definitions whose templates match it
    best (`template_lines`, over `templates`, `def_templates` of the file at `path`, universe
    definitions or not) are one, and a universe definition (`lines[path, fn]`, `def_lines`):
    evidence of the definition that a name `fn_...` alone is not, nor a template two definitions
    share (`A.run` and `B.run` both `@__name(t"a_run_{n}")`)."""
    best = template_lines(kern, fn, templates)
    return len(best) == 1 and best <= set(lines.get((path, fn), []))


def def_line(kern: str, path: str, fn: str, lines: dict[tuple[str, str], list[int]],
             templates: dict, reached: set[int] = frozenset(),
             sure: set[int] = frozenset()) -> int | None:
    """The definition (its line, universe.tsv's `line`) of the universe function `fn` at `path`
    that kernel `kern` credited to (`fn`, `path`) specializes. The definitions that could have
    written `kern`: those of `fn` in the file whose `@__name` templates match it whole with the
    most literal characters (`template_lines`, over `templates`, `def_templates` of the file at
    `path`: every definition of `fn` there, one that is no universe definition included), else,
    when no template matches, the universe definitions (`lines[path, fn]`, `def_lines`). The one
    when there is one and it is a universe definition (None when it is not: keep's
    `OFF_NAMED`); of two or more (a template two definitions share is no identity), the one the
    compiled file reaches (`reached`: the lines of its order.tsv `reaches` entries of `fn` at
    `path`, `reach_entries`, universe definitions only: a reach of one that is no universe
    definition is keep's `OFF_DEF`, decided before) when it reaches one of them and that one
    through must-edges only (`sure`); else None (keep gives a row per universe definition,
    `SAME_NAME_DEF`)."""
    ls = set(lines.get((path, fn), []))
    cands = template_lines(kern, fn, templates) or ls
    if len(cands) == 1:
        return next(iter(cands)) if cands <= ls else None
    if len(at := set(reached) & cands) == 1 and at <= set(sure):
        return at.pop()
    return None




def explains(kern: str, n: str, templates: list[tuple[int, re.Pattern]],
             keys: set[str] = frozenset()) -> int:
    """How much of a kernel's name `kern` the function named `n` explains, by `universe_fn`'s
    rules, given its `@__name` templates `templates` (`name_templates`' entry of it) and the
    module names of its file `keys` (`module_keys`): the count of the name's characters the rule
    reads literally, the most of `len(n)` when `kern` is `n` or begins with `n + '_'`, the
    literal characters of a template that matches `kern` whole, and for a name the compiler cut
    short (`CUT`) whose text before the cut is a name of `keys`, `_`, then a start of `n` or `n`
    and `_` (`cut_candidates`' rule), the length of that text; 0 when no rule reads it so."""
    head = m.group(1) if (m := CUT.match(kern)) else ''
    cut = [len(head) for k in keys if head.startswith(k + '_') and len(head) > len(k) + 1
           and (n.startswith(head[len(k) + 1:]) or head[len(k) + 1:].startswith(n + '_'))]
    return max([len(n)] * (kern == n or kern.startswith(n + '_'))
               + [k for k, r in templates if r.fullmatch(kern)] + cut, default=0)


def keep_credit(kern: str, here: str, text: str, mine: set[str], named: dict,
                fns: list[tuple[str, str]], defs: dict, names: dict, reach: dict,
                sure: dict | None = None, own: set[str] = frozenset()
                ) -> tuple[str | None, str | None, list[tuple[str, ...]]]:
    """What keep makes of a kernel `kern` emitted by the compiled file at `here` (its text `text`,
    its functions `mine`, `local_defs`, and their templates `named`, `name_templates`): (function,
    path, []) for a kernel credited to a library function, else (None, None, ambiguous.tsv's rows
    (function, path, why)). The library's candidates are `credited`'s (over `fns`, `defs`, `names`),
    else `ambiguous`'s; a file at a candidate's path is that module (its functions are the
    library's), else the file's own function that explains the name best (`explains`, with the
    file's module names) is weighed against the candidates (`explains`, each with its template and
    its module's names) before any credit: when it explains more of the name, the kernel is the
    file's own: no credit and no row (`foo_local_...` of the file's `foo_local`, never library
    `foo`'s); as much and of a candidate's name (the file defines the very name, and a launch of it
    may be its own or, as `lib.foo`, the library's): when the file launches its own function of
    the name too (`own`, order.tsv's `own`, `Graph.own_launches`), a row per candidate
    (`OWN_TOO`: the file emits a `foo_...` of each, and a reach of the library's says nothing of
    which this one is); else the library's only on the call graph's
    evidence that the file runs it, the file reaching the name at one of `credited`'s paths and no
    other through must-edges only (`sure[here, name]`: order.tsv's `reaches` entries with no `?`,
    `reach_entries`; a reach through a may-edge, a call two or more overloads bind, is none, nor is
    an import, the file's own definition taking the name), credited with that path, else a row per
    candidate (`SAME_NAME`); a library template that matches the name with more literal
    characters than the file's own functions explain is the kernel's evidence (above: `lib`
    exceeds them, no tie); as much under another name, a row per candidate
    (`LOCAL`: the two explain it alike, and the name does not say which). Else `ambiguous`'s
    candidates give a row each (`ALIKE`), and with no candidate, a row `-` (`NO_MATCH`) when no
    function of the file's explains the name. A name credited to the library by its name alone
    (`universe_fn`'s first rule: the name reads no module, and a function of that name outside the
    universe's modules or the file gives it too) to one function needs evidence that the file runs
    that one: the file reaches the name at its path (`reach[here, name]`: order.tsv's `reaches`,
    (source, name) -> paths) or imports it from there (`imported`), else a row (`UNREACHED`); a cut
    name reads its module and a template its function's own text, the path's evidence. A name
    credited to the library takes its path from `kept_path` (with the file's reaches of the name),
    else a row per function with `kept_path`'s reason."""
    pairs = credited(kern, fns, defs, names)
    cand = pairs or ambiguous(kern, fns, defs, names)
    if here in {p for p, _ in cand}:
        return (cand[0][1], here, []) if pairs else (None, None, [(n, p, ALIKE) for p, n in cand])
    lib = max((explains(kern, n, (names or {}).get(p, {}).get(n, []), module_keys(p))
               for p, n in cand), default=0)
    best = {n: explains(kern, n, named.get(n, []), module_keys(here))
            for n in set(mine) | set(named)}
    top = max(best.values(), default=0)
    if top > lib:
        return None, None, []
    if top and top == lib and any(best.get(n) == top for _, n in cand):
        if pairs and pairs[0][1] in own:
            return None, None, [(n, p, OWN_TOO) for p, n in cand]
        hit = ({p for p, _ in pairs} & (sure or {}).get((here, pairs[0][1]), set())
               if pairs else set())
        if len(hit) != 1:
            return None, None, [(n, p, SAME_NAME) for p, n in cand]
        return pairs[0][1], hit.pop(), []
    if top and top == lib:
        return None, None, [(n, p, LOCAL) for p, n in cand]
    if not pairs:
        return None, None, [(n, p, ALIKE) for p, n in cand] or [('-', '-', NO_MATCH)]
    fn, reached = pairs[0][1], reach.get((here, pairs[0][1]), set())
    if len(pairs) == 1 and (kern == fn or kern.startswith(fn + '_')) and not (
            pairs[0][0] in reached or imported(fn, text, [pairs[0][0]])):
        return None, None, [(fn, pairs[0][0], UNREACHED)]
    path, why = kept_path(pairs, text, reached)
    if path is None:
        return None, None, [(n, p, why) for p, n in pairs]
    return fn, path, []


def cut_candidates(kernel: str, fns: list[tuple[str, str]],
                   defs: dict[str, set[str]] | None = None) -> set[tuple[str, str]]:
    """The functions (source path, name) a name the compiler cut short (`CUT`) can be, by
    `universe_fn`'s rule: of the universe's modules (`fns`' paths), those of the functions each
    module's file defines (`defs`) whose path gives the name's module and whose name begins with
    the rest of its text before its first `6A` run, and the longest of their names that, followed
    by `_`, begins that rest (a cut in the function's parameters, as `top_k_gpu_SIMD`); empty for
    a name not cut."""
    m = CUT.match(kernel)
    head = m.group(1) if m else ''
    out = set()
    for p in {p for p, _ in fns}:
        for k in module_keys(p):
            if head.startswith(k + '_') and len(head) > len(k) + 1:
                rest, ns = head[len(k) + 1:], (defs or {}).get(p, set())
                out |= {(p, n) for n in ns if n.startswith(rest)}
                after = [n for n in ns if rest.startswith(n + '_')]
                out |= {(p, n) for n in after if len(n) == max(map(len, after))}
    return out


def ambiguous(kernel: str, fns: list[tuple[str, str]], defs: dict[str, set[str]] | None = None,
              names: dict | None = None) -> list[tuple[str, str]]:
    """The universe functions a kernel's name may specialize though `universe_fn` credits none:
    for a name no universe function's name begins (`universe_fn`'s first rule) and that the
    compiler cut short, when two or more functions of its module begin with its cut part
    (`cut_candidates`), or that two or more functions' `@__name` templates match with the most
    literal characters (`named_candidates`; for a name the first rule reads, when they read more
    of it than that rule's name and are not of that name alone, `credited`: a template the
    prefix's function shares with another is a tie), those of them in `fns`, sorted; else
    none."""
    hit = [n for _, n in fns if kernel == n or kernel.startswith(n + '_')]
    k, named = named_top(kernel, names)
    if (both := tied(kernel, fns, names)) is not None:
        return both
    if hit and (k < len(top := max(hit, key=len)) or {n for _, n in named} == {top}):
        return []
    for got in ([] if hit else cut_candidates(kernel, fns, defs), named):
        if got:
            return sorted(got & set(fns)) if len(got) > 1 else []
    return []


NAMED = re.compile(r'@__name\(')


def decorator_lines(code: list[str], depth: list[int], i: int) -> list[int]:
    """The lines of the decorators of the `def` or `fn` at line `i` of `mojo_code`'s lines `code`
    (`depth` their `line_depths`): from line `i` up, each line at the `def`'s indent that begins
    with `@`, with the lines after it that continue it (inside its brackets, depth above 0, a
    comment-only or blank line among them: only the closing bracket ends a decorator), up to the
    first other line outside brackets (a blank or comment-only line, a line that is no
    decorator, a line of another function's body at any indent, a nested `def` of it
    included)."""
    out, held, j = [], [], i
    at = len(code[i]) - len(code[i].lstrip())
    while j > 0:
        j -= 1
        if depth[j]:
            held.append(j)
        elif code[j].strip().startswith('@') and len(code[j]) - len(code[j].lstrip()) == at:
            out += held + [j]
            held = []
        else:
            break
    return sorted(out)


def literal_end(text: str, i: int, t: bool) -> tuple[int, list[str]] | None:
    """The offset after the string literal whose opening quote (`"` or `'`) is at offset `i` of
    `text`, and its pieces (its text as written, split at its placeholders when it is a t-string,
    `t`); None when it is triple-quoted or not closed on its line. A backslash escapes the next
    character; in a t-string each `{` opens a placeholder (`placeholder_end`)."""
    q = text[i]
    if text.startswith(q * 3, i):
        return None
    j, pieces, cur = i + 1, [], ''
    while j is not None and j < len(text) and text[j] not in (q, '\n'):
        if text[j] == '\\':
            cur, j = cur + text[j:j + 2], j + 2
        elif t and text[j] == '{':
            pieces, cur, j = pieces + [cur], '', placeholder_end(text, j + 1)
        else:
            cur, j = cur + text[j], j + 1
    return (j + 1, pieces + [cur]) if j is not None and text[j:j + 1] == q else None


def placeholder_end(text: str, j: int) -> int | None:
    """The offset after the `}` that closes the t-string placeholder whose text begins at offset
    `j` of `text` (the `}` at its bracket depth: `(`, `[` and `{` open, `)`, `]` and `}` close),
    the string literals in it (`{"_gated" if gated else ""}`, a `t` right before a quote a
    t-string's prefix) read whole (`literal_end`), so their quotes and brackets are not the
    placeholder's; None when it is not closed."""
    depth = 1
    while j is not None and j < len(text):
        if text[j] in '"\'':
            t = text[j - 1] == 't' and not re.match(r'\w', text[j - 2:j - 1])
            j = (literal_end(text, j, t) or (None,))[0]
            continue
        depth += (text[j] in '([{') - (text[j] in ')]}')
        j += 1
        if not depth:
            return j
    return None


def name_strings(text: str, i: int) -> list[list[str]] | None:
    """The string literals of the `@__name(` argument that begins at offset `i` of `text` (right
    after its bracket), each its pieces (`literal_end`: `"…"`, `'…'`, `t"…"` or `t'…'`), when the
    argument is one string literal or two or more side by side, with spaces, line breaks and `#`
    comments before, between and after them, a comma after the last allowed, then `)`; None for
    any other argument (`StaticString(config.get_kernel_name())`, a `+` of strings)."""
    out = []

    def blank(i: int) -> int:
        while i < len(text) and (text[i].isspace() or text[i] == '#'):
            i = i + 1 if text[i] != '#' else text.find('\n', i) + 1 or len(text)
        return i
    while True:
        i = blank(i)
        t = text[i:i + 1] == 't' and text[i + 1:i + 2] in ('"', "'")
        if text[i + t:i + t + 1] not in ('"', "'"):
            break
        if (got := literal_end(text, i + t, t)) is None:
            return None
        i, pieces = got
        out.append(pieces)
    if out and text.startswith(',', i):
        i = blank(i + 1)
    return out if out and text.startswith(')', i) else None


def template(parts: list[list[str]]) -> tuple[int, re.Pattern]:
    """The count of literal characters and the pattern of the names the compiler emits for the
    `@__name` string that is the concatenation of the string literals `parts` (each its pieces,
    `name_strings`): the literal text, each placeholder any text, none included (a placeholder
    `{"_gated" if gated else ""}` may give none), then `_` and 8 hexadecimal digits (the
    compiler's hash)."""
    pat, n = '', 0
    for pieces in parts:
        for k, piece in enumerate(pieces):
            pat += ('.*' if k else '') + re.escape(piece)
            n += len(piece)
    return n, re.compile(pat + '_[0-9a-f]{8}')


def name_templates(text: str) -> dict[str, list[tuple[int, re.Pattern]]]:
    """`def_templates`' templates by name only (`by_name`)."""
    return by_name(def_templates(text))


def by_name(dt: dict[tuple[str, int], list]) -> dict[str, list[tuple[int, re.Pattern]]]:
    """`def_templates`' templates `dt` by name only: name -> the templates of every definition of
    it (two definitions of one name in one file give theirs together, in their lines' order)."""
    out: dict[str, list[tuple[int, re.Pattern]]] = {}
    for (n, _), ts in sorted(dt.items(), key=lambda e: e[0][1]):
        out.setdefault(n, []).extend(ts)
    return out


def def_templates(text: str) -> dict[tuple[str, int], list[tuple[int, re.Pattern]]]:
    """The kernel names each function a Mojo file defines gives itself by an `@__name("...")` or
    `@__name(t"...")` decorator (one string, or two or more string literals side by side, on one
    line or more, comment-only or blank lines between them allowed, which Mojo reads as their
    concatenation, as in `@__name(t"a_{x}" t"_b")`; a comma after it allowed; a placeholder's
    own string literals read whole; another argument gives none: `name_strings`) on its
    decorator lines (`decorator_lines`), its `@__name(` matched where it is in the code
    (`mojo_code`: never in a comment or a string) and its argument read from the text at the
    same offset: (name, line of its `def` from 1, universe.tsv's `line`) -> for each template,
    its count of literal characters and the pattern of the names the compiler emits for it
    (`template`). A function is a `def` or `fn` line as
    `kernel_universe.DEF` reads it (its name then `(` or `[`, spaces between allowed, or the end
    of the line, a signature broken after the name), the reader of `local_defs`, `file_defs` and
    `def_args`, so the functions keep weighs (`local_defs`) are those whose templates it reads."""
    raw, code = text.split('\n'), kernel_universe.mojo_code(text).split('\n')
    depth = line_depths(text)
    out: dict[tuple[str, int], list[tuple[int, re.Pattern]]] = {}
    for i, line in enumerate(code):
        if not (m := kernel_universe.DEF.match(line)):
            continue
        lines = decorator_lines(code, depth, i)
        text_at = '\n'.join(raw[k] for k in lines)
        for d in NAMED.finditer('\n'.join(code[k] for k in lines)):
            if (parts := name_strings(text_at, d.end())) is not None:
                out.setdefault((m.group(1), i + 1), []).append(template(parts))
    return out


def named_candidates(kernel: str, names: dict | None) -> set[tuple[str, str]]:
    """The functions (source path, name) whose `@__name` templates (`names`: source path ->
    `name_templates` of its file) match `kernel` whole with the most literal characters, the
    most specific (`histsel_topk_bounded_{d}` over `histsel_topk_{d}` for
    `histsel_topk_bounded_bfloat16_8bdc0d63`); empty when none matches."""
    return named_top(kernel, names)[1]


def tied(kernel: str, fns: list[tuple[str, str]], names: dict | None) -> list | None:
    """The functions of an equal-length tie, or None: the longest universe name the kernel's
    name begins with (`universe_fn`'s first rule) and the templates that match it with the most
    literal characters (`named_top`) read the same count of its characters while those templates
    are not of that name alone, so neither rule reads more of the name (`f` and `g` with
    `@__name(t"f_{n}")`, the kernel `f_7_…`): no credit, `credited`, and those of the name's and
    the templates' functions that are in `fns`, sorted, `ambiguous` (none when fewer than two)."""
    hit = [n for _, n in fns if kernel == n or kernel.startswith(n + '_')]
    k, named = named_top(kernel, names)
    if not hit or k != len(top := max(hit, key=len)) or {n for _, n in named} == {top}:
        return None
    both = sorted(({f for f in fns if f[1] == top} | named) & set(fns))
    return both if len(both) > 1 else []


def named_top(kernel: str, names: dict | None) -> tuple[int, set[tuple[str, str]]]:
    """`named_candidates`' functions with the count of literal characters of their templates
    that match `kernel` (0 and none when none matches), weighed against a name prefix's length
    (`credited`)."""
    hits = [(k, (p, n)) for p, ts in (names or {}).items() for n, rs in ts.items()
            for k, r in rs if r.fullmatch(kernel)]
    top = max((k for k, _ in hits), default=0)
    return top, {f for k, f in hits if k == top}


def module_defs(src_root: pathlib.Path | None, lib: pathlib.Path | None,
                paths: set[str], read=local_defs) -> dict:
    """The names each module at `paths` (the universe's source paths) defines (`local_defs` of
    its file; or `read` of it, `name_templates`): a path under a root of `LIB_ROOTS` read from
    `lib` when given (`tree_of`), else every path from `src_root`; a path with no file there has
    no entry."""
    out = {}
    for p in sorted(paths):
        base = tree_of(p, src_root, lib)
        if base and (base / p).is_file():
            out[p] = read((base / p).read_text(errors='replace'))
    return out
