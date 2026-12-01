"""The GPU kernels in Modular's repository, for the coverage page (roadmap/kernels/universe.tsv).

A kernel here is a Mojo function that some code in max/kernels/src, max/examples or Mojo/examples launches on a GPU
with `DeviceContext.enqueue_function` (or its `_checked`, `_experimental` and `_collective_checked` forms). Each
launch names the function directly or through a `comptime`/`alias` in the launching file; this script follows the
nearest such alias above the launch, one step, and records the function's definition in those same directories. A
dotted name (`Self._kernel`, `Kernel.run`, directly or as an alias's target) names the function by its last
component, cited at the definition `where` picks (the file defining the struct its qualifier names, `owner_in`,
else the launching file's, else its package's, else the first). Kernels
launched only through other paths (the
`elementwise` helper, which builds a kernel from a closure, and launches behind further indirection) are not in
the list; the elementwise call sites are counted on the summary line instead.

The scanner reads every file that mentions `enqueue_function` whole, with its comments and the contents of its string
literals blanked (`mojo_code`), so a launch whose `[` and the function's name are on different lines counts, and a
launch in a comment or a docstring does not. A use of `enqueue_function` that names no function in brackets (a
compiled function passed as a value) is counted on the summary line, with the first few listed (`launches`).

Usage:
  python3 scripts/kernel_universe.py universe <modular-clone> <commit>
      writes roadmap/kernels/universe.tsv; reads the clone with `git show` and `git grep` only.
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
ALIAS = re.compile(r'^\s*(?:comptime|alias|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::[^=]*)?=\s*([A-Za-z_][A-Za-z0-9_.]*)')
USE = re.compile(r'\benqueue_function(?:_checked|_experimental|_collective_checked)?\b')
PARAMETRIC = re.compile(r'^\s*(?:comptime|alias)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\[')
STRUCT = re.compile(r'^\s*(?:@[A-Za-z_][\w.]*(?:\[[^\]]*\]|\([^)]*\))?\s*)*struct\s+([A-Za-z_][A-Za-z0-9_]*)')


def def_name(line: str, after) -> str | None:
    """The name a `def` or `fn` line defines: its name is followed by `[` or `(` on the line or, when it ends the
    line, at the start of the next line, `after()` (a signature broken after the name, as sweep_graph.def_args reads
    it); else None."""
    if (m := DEF.match(line)) and (m.group(2) or after().lstrip().startswith(('[', '('))):
        return m.group(1)
    return None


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


def alias_at(lines: list[str], ln: int, name: str) -> re.Match | None:
    """The nearest alias of the unqualified `name` in scope at line `ln` of a file (its `mojo_code` lines), plain
    (`ALIAS`) or parametric (`PARAMETRIC`), else `None`. Scanning up from the launch's line, an alias counts only
    while no code line from just below it down to the launch's line is indented less than the alias: such a line
    closes the alias's block, so an alias local to an earlier function, a sibling method or an ended branch is out
    of scope (Mojo's names are lexically scoped). Blank lines (comments and docstrings are blank in `mojo_code`) are
    skipped."""
    least = None   # the least indentation of a code line below the current one, down to the launch's
    for line in reversed(lines[:ln]):
        if not line.strip():
            continue
        ind = len(line) - len(line.lstrip())
        if least is None or ind <= least:
            for pat in (PARAMETRIC, ALIAS):
                if (m := pat.match(line)) and m.group(1) == name:
                    return m
        least = ind if least is None else min(least, ind)
    return None


def local_name(name: str) -> str | None:
    """The name a launched `name` gives to the file's aliases: itself when unqualified, its last component when the
    qualifier is `Self` (a struct's `comptime` member), and `None` for any other qualifier (`mod.kernel` names a
    member of `mod`, which no alias of the file binds)."""
    qual, _, base = name.rpartition('.')
    return base if qual in ('', 'Self') else None


def parametric_at(lines: list[str], ln: int, name: str) -> bool:
    """Whether the nearest alias of launched `name` in scope at line `ln` of a file (`alias_at`, of `local_name`) is a
    parametric one (`comptime K[T: SomeTrait] = T.run`, `PARAMETRIC`): its target may depend on its parameters, and
    the launch's name (`LAUNCH`) keeps no actual parameters to substitute, so the launch is not followed."""
    local = local_name(name)
    return local is not None and (m := alias_at(lines, ln, local)) is not None and m.re is PARAMETRIC


def resolve_in(lines: list[str], ln: int, name: str, defs) -> str | None:
    """The function a launch at line `ln` of a file (its `mojo_code` lines) names: for an unqualified or `Self.`
    name, the target of the nearest alias of it in scope (`alias_at`: files define several `comptime kernel = ...`
    in different scopes), else the name's last component; `None` when that is no function of `defs` (a type
    parameter) or the nearest alias is parametric (`parametric_at`, not followed)."""
    base = name.rsplit('.', 1)[-1]
    local = local_name(name)
    m = alias_at(lines, ln, local) if local is not None else None
    if m is not None and m.re is PARAMETRIC:
        return None
    target = m.group(2).split('.')[-1] if m is not None else base
    return target if target in defs else None



def owner_in(lines: list[str], ln: int, name: str) -> str | None:
    """The struct whose method a launch at line `ln` of a file (its `mojo_code` lines) names, for `where`: for `Q.f`
    (the launched name, or the target of its nearest plain alias in scope, `alias_at`), the last component of `Q`,
    or, when `Q` is one name with a plain alias in scope (`comptime KernelType = Kernel[N]`), that alias's target's
    last component (`Kernel`); `None` for an unqualified or a `Self.` name (the launching file's own struct) and
    when either alias is parametric."""
    local = local_name(name)
    if local is not None and (m := alias_at(lines, ln, local)) is not None:
        if m.re is PARAMETRIC:
            return None
        name = m.group(2)
    qual = name.rpartition('.')[0]
    if qual in ('', 'Self'):
        return None
    head = qual.rsplit('.', 1)[-1]
    if '.' not in qual and (m := alias_at(lines, ln, head)) is not None:
        return None if m.re is PARAMETRIC else m.group(2).rsplit('.', 1)[-1]
    return head


def where(defs, structs, name: str, launch_path: str, owner: str | None) -> tuple[str, int]:
    """The definition of function `name` to cite for a launch in `launch_path` (`defs`: function name -> [(path,
    line)]; `structs`: struct name -> paths defining it): one in a file defining the struct `owner` (`owner_in`),
    else one in the launching file, else in the launching package, else the first."""
    cands = defs[name]
    for pred in (lambda p: p in structs.get(owner, ()),
                 lambda p: p == launch_path,
                 lambda p: p.split('/')[:4] == launch_path.split('/')[:4],
                 lambda p: True):
        hit = [c for c in cands if pred(c[0])]
        if hit:
            return sorted(hit)[0]
    raise KeyError(name)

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
LIBRARY = ['GPUProof', 'MojoProof']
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
            '# declarations in the source of GPUProof/ and MojoProof/ (the library) and of MojoProofTest/ (kernels and test',
            '# programs), outside comments, strings and quoted templates (`count_theorems`); the theorems commands generate',
            '# are not counted.',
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
# in scope (with parameters) or as a plain alias's target's; none for `Self.`, an unqualified name, a parametric
# alias of the qualifier, or a plain alias out of scope.
OWNER_CASES = [
    ('def g(ctx):\n    comptime KernelType = Big[4]\n    ctx.enqueue_function[KernelType.kernel]()\n', 3,
     'KernelType.kernel', 'Big'),
    ('def g(ctx):\n    ctx.enqueue_function[pkg.Big.kernel]()\n', 2, 'pkg.Big.kernel', 'Big'),
    ('def g(ctx):\n    comptime k = Big.run\n    ctx.enqueue_function[k]()\n', 3, 'k', 'Big'),
    ('struct S:\n    def b(self, ctx):\n        ctx.enqueue_function[Self.kernel]()\n', 3, 'Self.kernel', None),
    ('def g(ctx):\n    ctx.enqueue_function[kernel]()\n', 2, 'kernel', None),
    ('def g(ctx):\n    comptime KernelType[T: X] = T\n    ctx.enqueue_function[KernelType.kernel]()\n', 3,
     'KernelType.kernel', None),
    ('def f():\n    comptime KernelType = Big[4]\n\ndef g(ctx):\n    ctx.enqueue_function[KernelType.kernel]()\n', 5,
     'KernelType.kernel', 'KernelType'),
]
# `where` at a launch in dispatch.mojo of a `kernel` that two files of its package define: the owner struct's file,
# else the package's first (the control).
WHERE_DEFS = {'kernel': [('max/kernels/src/nn/a/compress.mojo', 214), ('max/kernels/src/nn/a/sparse.mojo', 1597)]}
WHERE_STRUCTS = {'Big': {'max/kernels/src/nn/a/sparse.mojo'}}
# `def_name` at a line and the next: the bracket on the line or, after a name that ends the line, on the next; a
# name at the line's end with no bracket next, and a commented-out definition, define nothing (the controls).
DEF_CASES = [('def f(x):', '', 'f'), ('    fn g[T: AnyType](x: T):', '', 'g'), ('def f', '(x):', 'f'),
             ('@always_inline fn h  ', '    [T: AnyType](x: T):', 'h'),
             ('def k', 'pass', None), ('    # def m', '(x)', None)]
WHERE_CASES = [('Big', ('max/kernels/src/nn/a/sparse.mojo', 1597)), (None, ('max/kernels/src/nn/a/compress.mojo', 214)),
               ('Other', ('max/kernels/src/nn/a/compress.mojo', 214))]


def self_test() -> int:
    """Check `launches` on `LAUNCH_CASES`, `resolve_in` on an alias and on `SCOPE_CASES`, `owner_in` on
    `OWNER_CASES`, `def_name` on `DEF_CASES`, `where` on `WHERE_CASES`, `count_theorems` on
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
        if (got := owner_in(mojo_code(text).split('\n'), ln, name)) != want:
            bad.append(f'owner_in({text!r}, {ln}, {name!r}) is {got!r}, not {want!r}')
    for line, after, want in DEF_CASES:
        if (got := def_name(line, lambda: after)) != want:
            bad.append(f'def_name({line!r}, {after!r}) is {got!r}, not {want!r}')
    for owner, want in WHERE_CASES:
        if (got := where(WHERE_DEFS, WHERE_STRUCTS, 'kernel', 'max/kernels/src/nn/a/dispatch.mojo', owner)) != want:
            bad.append(f'where at owner {owner!r} is {got!r}, not {want!r}')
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
    n = (len(LAUNCH_CASES) + 2 + len(SCOPE_CASES) + len(OWNER_CASES) + len(DEF_CASES) + len(WHERE_CASES) + len(THEOREM_CASES)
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
    clone, commit = argv[2], argv[3]
    date = git(clone, 'log', '-1', '--format=%cs', commit).strip()
    files: dict[str, list[str]] = {}   # path -> lines of mojo_code
    sites, others = [], []   # (launch path, line, launched name); (path, line) of the other uses
    for path in git(clone, 'grep', '-I', '-l', '-E', 'enqueue_function', commit, '--', *PATHS).splitlines():
        path = path.split(':', 1)[1]
        text = git(clone, 'show', f'{commit}:{path}')
        files[path] = mojo_code(text).split('\n')
        found, other = launches(text)
        sites += [(path, ln, name) for ln, name in found]
        others += [(path, ln) for ln in other]
    defs = collections.defaultdict(list)   # function name -> [(path, line)]
    shown: dict[str, list[str]] = {}   # path -> lines, read for a definition whose name ends its line

    def line_after(path: str, ln: int) -> str:
        if path not in shown:
            shown[path] = git(clone, 'show', f'{commit}:{path}').split('\n')
        return shown[path][ln] if ln < len(shown[path]) else ''

    for line in git(clone, 'grep', '-I', '-n', '-E', r'(def|fn)\s+[A-Za-z_]', commit, '--', *PATHS).splitlines():
        if line.count(':') < 3:
            continue
        _, path, ln, text = line.split(':', 3)
        if path.endswith('.mojo') and (name := def_name(text, lambda: line_after(path, int(ln)))):
            defs[name].append((path, int(ln)))

    structs = collections.defaultdict(set)   # struct name -> paths defining it
    for line in git(clone, 'grep', '-I', '-n', '-E', r'struct\s+[A-Za-z_]', commit, '--', *PATHS).splitlines():
        if line.count(':') < 3:
            continue
        _, path, ln, text = line.split(':', 3)
        if path.endswith('.mojo') and (m := STRUCT.match(text)):
            structs[m.group(1)].add(path)

    def resolve(path: str, ln: int, name: str) -> str | None:
        return resolve_in(files[path], ln, name, defs)

    kernels: dict[tuple[str, str, int], set] = collections.defaultdict(set)
    unresolved, parametric = set(), set()
    for path, ln, name in sites:
        target = resolve(path, ln, name)
        if target is None:
            (parametric if parametric_at(files[path], ln, name) else unresolved).add(name)
            continue
        dpath, dline = where(defs, structs, target, path, owner_in(files[path], ln, name))
        kernels[(target, dpath, dline)].add((path, ln))
    elementwise = sum(int(l.rsplit(':', 1)[1]) for l in
                      git(clone, 'grep', '-c', '-E', r'\belementwise\[', commit, '--', 'max/kernels/src').splitlines())
    rows = sorted(kernels.items(), key=lambda kv: (area(kv[0][1]), kv[0][0], kv[0][1]))
    named = lambda names: f' ({", ".join(sorted(names))})' if names else ''
    out = [f'# Modular GPU kernels at modular/modular@{commit} ({date}), written by scripts/kernel_universe.py.',
           f'# {len(rows)} kernels launched with enqueue_function from {len(sites)} launch sites; '
           f'{len(unresolved)} launched names are type parameters, not functions ({", ".join(sorted(unresolved))}); '
           f'{len(parametric)} are parametric aliases, not followed{named(parametric)}; '
           f'{len(others)} uses of enqueue_function name no function in brackets (a compiled function passed as a value) '
           f'and are not listed ({", ".join(f"{p}:{l}" for p, l in sorted(others)[:3])}{", ..." if len(others) > 3 else ""}); '
           f'{elementwise} elementwise call sites in max/kernels/src build further kernels from closures and are not listed.',
           'name\tarea\tpath\tline\tlaunch_sites']
    out += [f'{n}\t{area(p)}\t{p}\t{l}\t{len(s)}' for (n, p, l), s in rows]
    OUT.write_text('\n'.join(out) + '\n')
    by_area = collections.Counter(area(p) for (n, p, l), _ in rows)
    print(f'{len(rows)} kernels, {len(sites)} launch sites, {len(unresolved)} unresolved, {len(others)} other uses, '
          f'{elementwise} elementwise; '
          + ', '.join(f'{a} {c}' for a, c in by_area.most_common()))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
