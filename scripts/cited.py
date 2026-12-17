#!/usr/bin/env python3
"""cited.py: every name a module docstring or a roadmap card cites is declared where it can mean it.

A module docstring (`/-! ... -/`) in MojoProof/ or MojoProofTest/ that cites in backticks a name
whose last component is snake_case (`addr_twin`, `Mem.load_skel`) must name a declaration `N.name`
where `N` is a namespace the name can resolve in from the citing file: a namespace the file
declares or opens, one that a file the docstring names (by path, `MojoProofTest/Skeleton.lean`, or
module, `MojoProofTest.Skeleton`) declares, or an enclosing namespace of one of these, the root
included (`_root_.name` resolves only there). A structure or class field `f` of `S` is the
declaration `S.f`, a constructor `c` of an inductive type `T` (a line `| c …` of its
declaration) is `T.c`, and a bare name (no dot) that is a field of the library or its tests needs
nothing more, so `Confluent.bad_step` resolves but `Ghost.bad_step` does not (a field's name does not stand
in for every qualified name ending in it). A name in
OTHER (file, kernel and keyword names, which are not Lean) or PLANNED needs nothing. A command
`mojo_kernel N := …` names the test `N`, and when it is not under `#guard_msgs` (a refusal) it
declares the theorems `N.covers`, `N.sound_of`, `N.starts` and `N.sound` (the last two, and
`N.sound_loop`, the command adds only when `fn` is a constant and the program has no globals;
cited.py does not check that condition); with `loop` clauses also `N.coversChains`, `N.loop`,
`N.sound_loop` and each loop's `N.entry`, `N.init`, `N.step` and `N.exit`, with the loop's header
after each when there are several (`N.entry4`); with a `mat` clause `N.names`, `N.starts`, `N.out`
and `N.sound_mat` and not `N.covers`, `N.sound_of` or `N.sound`, and with `inv` at the end of the
`mat` clause's line also `N.runInv`, `N.kept` and `N.sound_inv`; with a `map2` clause also `N.ret`
and `N.correct`. It declares none of the command's definitions (`N.b<i>`, `N.paths`, `N.chains`,
`N.args`, `N.argTy`, `N.argTail`): in a library module, or with the option `mojo_kernel.share`,
each may be an earlier command's constant (MojoProof/Sym/KernelCmd.lean:147-156), which a scan of
the sources cannot tell. For the same reason it declares none of `mojo_import`'s functions and
blocks (`N.fn_<i>`, `N.fn_<i>.b_<j>`): `share` (MojoProof/LLVM/Quote.lean:108) names an earlier
import's equal term instead of adding one (`vaddIntro.fn_1` to `fn_3` are `vadd`'s), so a
docstring names the program and the block's number (`Kernels.qrscfNk`, its block 3). A command
`mojo_family F := …`
declares `F.prog`, `F.fn` and `F.prog_corpus` when it is not under `#guard_msgs`, a command
`sym_summary_family n (x₁ … xₖ) := …` declares `n` and `n_eq` when it is not under `#guard_msgs`,
a command `sym_segs n := P fn lbl p₀ [c₀, …, cₖ]` declares `n_0`, …, `n_k`, one segment to each
call position of the list (written on the command's line), when it is not under `#guard_msgs`,
a command `tile_map2 k …` declares `k_tile`, and a command
`import_spec imp p₁ … pₖ : Src (σ : Sz) where | op … | op' …` declares `Src`, `Src.SIn`,
`Src.SOut`, `Src.denote`, `Src.translate`, `readIn`, `readOut` and, at each operation `op` (a line
of the command beginning with `| op`), `Src.op`, `readIn_op` and `readOut_op`, and the importer
`imp` when it is not under `#guard_msgs` (a refusal; cited.py does not check that every `eq` case
closes). The scan reads code only: it first blanks every comment, a block comment up to the `-/`
that closes it past the block comments nested in it (Lean's comments nest), so an example in a
docstring declares nothing; a `/-` or `--` in a string literal (an interpolated one's terms
included), a raw string, a char literal or a `«…»` name opens no comment. A string literal is
interpolated when the tokens before it, past whitespace and comments, are those of a syntax that
reads one (`s!`, `throwError`, `throwErrorAt stx[3]`, `throwErrorAt views[i]!.declId`,
`trace[cls]`, `throwNamedError id` and the rest of `HEADS`); after any other token (`panic!`,
`Lean.throwError`) its braces are text. A
command is under `#guard_msgs` when the last non-blank lines before it, comments blanked, are
`#guard_msgs in` with or without options (`#guard_msgs (whitespace := lax) in`), read whole from
`#guard_msgs` to `in` (a comment among the options may hold a newline); there a
`mojo_add_parts`, whose failure is an error, declares its theorem unless the guard may hide an error
(`guard_error`: an expected `error:` message, options that drop errors, or `substring := true`); `CHECKS` (run
before the scan) pins the refusals of `mojo_kernel`, `mojo_family` and `sym_summary_family` under
both forms, both cases of `mojo_add_parts`, the segments of `sym_segs` and its refusal, that a docstring's example declares nothing and that a comment delimiter in each kind
of literal opens nothing, and `DOCS` that a docstring ends past its nested comments and is found
after a string holding `/-` and after a string after each kind of head, interpolated or not. A
tactic or command declared by `elab`, `syntax` or `macro` with a quoted name
(`elab "kernel_check" : tactic`, with or without a trailing space
inside the quotes, after an optional `(name := …)` and an optional `docComment`, `(docComment)?`
or `d:docComment`, and with `: tactic` or `: command` on the same line or an indented line below)
is a declaration of that name at the root. So a library lemma `Mem.load_skel` does not stand in for a deleted test
`load_skel`. The Lean files of GPUCore/ and GPUCoreTest/ are scanned for declarations
as ours are (their module docstrings are not checked), and a docstring that names a GPUCore file
or module adds its namespaces as one of ours does, so a docstring can cite `PTX.tsc_ptx95` from a
file that opens `GPUCore`. A name that none of our files declares at those namespaces may be a dependency's: it
resolves if a Lean file of a package under `.lake/packages/` or of the toolchain's own library
(`Init`, `Std` and `Lean` under the toolchain's `src/lean/`) declares it at one of them (these are
read, by the same scan, at the first such name), so a docstring can cite Mathlib's
`Fin.ofFn_take_eq_take_ofFn` and Lean's `BitVec.toNat_add`.

The body of every roadmap card (`roadmap/**/cards/*.md`, after the front matter between its
first two `---` lines) is checked too, against the same declarations: every backticked span that
begins with a fully qualified name (`MojoProof.` or `MojoProofTest.` and one or more components,
`MojoProofTest.NaiveOff.correct`, or the head of a term, `MojoProof.Sem.deliver r n`) must begin
with a declaration (a structure field or a name a command above generates included) or a module
of the library or its tests (`MojoProofTest.NaiveStart`). Short names in card bodies are not
checked: a card opens no namespace, so they are ambiguous.

Prints each failed self-check, each missing name and the count; exits 1 if any check fails or
any name is missing.

With `--deleted REV` it checks instead the names that the commit `REV` declares (by the same
scan of its `MojoProof/` and `MojoProofTest/` files, read with `git show`) and the
working tree no longer declares. Every suffix of such a name, of one or more components
(`warpBound`, `Sem.warpBound`, `MojoProof.Sem.warpBound`), that is no suffix of a declaration of
ours, of a package or of the toolchain's library and no field name must not begin a backticked
span (the whole span, or its head before a space) in a docstring or comment of our Lean files or in a tracked Markdown file,
fenced code included. docs/found-bugs.md and docs/UPSTREAM.md are skipped: they
record deleted names on purpose. This covers the names a change deletes in whatever case they
are written (the default check reads only snake_case names in module docstrings, and only
qualified names in cards), so it is run on the commits since the last check.

With `--heads` it checks instead that `HEADS` and its neighbours hold every syntax that the
toolchain's Lean sources, the packages' and ours declare to read an interpolated string, and
prints any other.
"""
import functools
import pathlib
import re
import subprocess
import sys

# Names cited in module docstrings that are not Lean declarations.
OTHER = {
    'n.sound_of',       # what `mojo_kernel n` adds, schematic in n (MojoProof/Sym/KernelCmd.lean)
    'n.loop',           # what `mojo_kernel n` adds with a loop clause: the thread's run
    'n.sound_loop',     # and the kernel theorem through the loop (MojoProof/Sym/KernelCmd.lean)
    'n.sound_mat',      # what `mojo_kernel n` adds with the mat clause (MojoProof/Sym/KernelCmd.lean)
    'n.sound_inv',      # and with `mat … inv` (MojoProof/Sym/KernelCmd.lean)
    'n.safe_at',        # what `mojo_safe n … at …` adds (MojoProof/Kernels/SafeCmd.lean)
    'bitonic_global_step',  # corpus kernels
    'matmul_kernel_naive_float32_float32_float32_True_16_16826c8c',  # corpus kernels
    'tiled_matmul',     # corpus kernels
    'vector_addition',
    'vector_multiply',
    'seq_cst',          # an LLVM ordering keyword
    'mojo_import.root', # the importer's root directory (MojoProof/LLVM/Quote.lean)
    'readIn_op',        # what `import_spec` adds at each operation `op`, schematic in op
    'readOut_op',       # (MojoProof/Import/Command.lean)
}

# Theorems the docs name as not yet proved.
PLANNED: set[str] = set()

DECL = re.compile(
    r'^\s*(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|noncomputable|unsafe|partial)\s+)*'
    r'(theorem|lemma|def|abbrev|structure|inductive|instance|class|opaque)\s+([^\s:({\[]+)')
SCOPE = re.compile(r'^\s*(?:noncomputable\s+)?(namespace|section|mutual|end|open)\b\s*(.*)$')
FIELD = re.compile(r'^  ([a-z][A-Za-z0-9_\']*) :')
CTOR = re.compile(r'^\s*\|\s*([A-Za-z_][A-Za-z0-9_\'!?]*)')
KERNEL = re.compile(r'^mojo_kernel\s+([^\s:]+)\s+:=')
SAFE = re.compile(r'^mojo_safe\s+([^\s:]+)\s+:=')
SAFEAT = re.compile(r'(?:^|\s)at\s')
# What `mojo_safe n := P fn at …` may add besides `n.safe` (MojoProof/Kernels/SafeCmd.lean):
# `n.safe_at`, and `n.foot`, `n.foot_eq` and `n.fam` on the footprint's route or `n.apart` and
# `n.obs` on the admission's. Which route a command takes is decided by evaluation, so a text scan
# declares both: a citation of the other route's name is not caught here (the build is).
AT_NAMES = ('safe_at', 'obs', 'apart', 'foot', 'foot_eq', 'fam')
# `mojo_foot n := P fn` adds the family `n`, `n.foot` and `n.foot_eq` (MojoProof/Kernels/
# FootCmd.lean); its `covers` theorem may be an earlier command's, so none is declared
FOOT = re.compile(r'^mojo_foot\s+([^\s:]+)\s+:=')
# `mojo_add_parts n := …` adds the theorem `n` (MojoProof/Kernels/FootSum.lean), also under a
# `#guard_msgs` that expects no error (`guard_error`): its failure is an error
ADDPARTS = re.compile(r'^mojo_add_parts\s+([^\s:]+)\s+:=')
# An expected message that is an error; a guard's options, and one of them that filters a
# severity (Lean/Elab/GuardMsgs.lean, `parseGuardMsgsSpec`: an optional action, then the severity)
EXPECT_ERROR = re.compile(r'^(?:/--\s*)?error:', re.M)
GUARD_SPEC = re.compile(r'#guard_msgs\s*\(([^)]*)\)')
FILTER = re.compile(r'^(?:(check|drop|pass)\s+)?(trace|info|warning|error|all)$')
# A guard's `substring` option (`parseGuardMsgsSpec` reads the options in reverse: the first decides)
SUBSTRING = re.compile(r'^substring\s*:=\s*(true|false)$')
LOOP = re.compile(r'^\s+loop\s+(\d+)\s*:=')
MAT = re.compile(r'(?:^|\s)mat\s')
INV = re.compile(r'\sinv\s*$')
MAP2 = re.compile(r'(?:^|\s)map2\s')
FAMILY = re.compile(r'^\s*mojo_family\s+([^\s:]+)\s+:=')
TILE = re.compile(r'^\s*tile_map2\s+([^\s:]+)\s')
SUMFAM = re.compile(r'^\s*sym_summary_family\s+([^\s:(]+)\s+\(')
SEGS = re.compile(r'^\s*sym_segs\s+([^\s:]+)\s+:=.*\[([^\]]*)\]\s*$')
IMPSPEC = re.compile(r'^import_spec\s+([^\s:]+)[^:]*:\s*([A-Za-z_][A-Za-z0-9_\']*)\s*\(')
IMPOP = re.compile(r'^\s+\|\s*([A-Za-z_][A-Za-z0-9_\']*)\s')
TACTIC = re.compile(
    r'^\s*(?:(?:local|scoped)\s+)?(?:elab|syntax|macro)(?:\s+\(name\s*:=\s*[^)]*\))?'
    r'(?:\s+(?:\(docComment\)\??|(?:[A-Za-z_]+:)?docComment))?\s+"([a-z][A-Za-z0-9_]*) ?"(.*)$')
CATEGORY = re.compile(r':\s*(?:tactic|command)\b')
GUARD = re.compile(r'^#guard_msgs(?:\s*\([^)]*\))*\s+in$')
# The tokens that open a comment or a literal, for `comments`: a raw string `r#"…"#` (its `r` not
# the end of a name), a string, a char literal (its `'` not a name's prime), a `«…»` name; in an
# interpolated string's term, also the braces.
LEX = re.compile(r'/-|--|(?<![\w\'.!?])r#*"|"|(?<![\w\'])\'(?:\\(?:x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|.)|[^\\\'\n])\'|«[^»]*»')
TERM = re.compile(LEX.pattern + r'|[{}]')
NEST = re.compile(r'/-|-/')
TICK = re.compile(r"`((?:[A-Za-z_][A-Za-z0-9_'₂]*\.)*[a-z][A-Za-z0-9'₂]*(?:_[A-Za-z0-9'₂]+)+)`")
PATH = re.compile(r'\b((?:GPUProof|GPUCore(?:Test)?|MojoProof(?:Test)?)/[A-Za-z0-9_/]+\.lean)\b')
MODULE = re.compile(r'\b((?:GPUProof|GPUCore(?:Test)?|MojoProof(?:Test)?)(?:\.[A-Z][A-Za-z0-9_]*)+)\b')
FRONT = re.compile(r'\A---\n.*?\n---\n', re.S)
SPAN = re.compile(r'`([^`]*)`')
QUAL = re.compile(r"((?:GPUProof|MojoProof(?:Test)?)(?:\.[\w'!?]+)+)(?![\w'!?.])")


def ancestors(ns: str) -> list[str]:
    """`ns` and its enclosing namespaces, the root `''` last."""
    parts = ns.split('.') if ns else []
    return ['.'.join(parts[:i]) for i in range(len(parts), -1, -1)]


def scan(text: str) -> tuple[set[str], set[str], set[str], set[str]]:
    """The full names a file declares (structure fields `S.f` included), the namespaces it declares,
    those it opens, and its field names."""
    decls, spaces, opens, fields = set(), set(), set(), set()
    stack: list[tuple[str, str]] = []   # (kind, namespace segment or '')
    struct = None   # the full name of the structure or class whose fields follow
    induct = None   # the full name of the inductive type whose constructors follow
    raw = text.split('\n')
    text = blank(text)
    prev, prev_i = '', -1   # the last non-blank line and its index, or the last whole guard
    gstart = None   # the index of the line that starts the `#guard_msgs` guard being read
    kernel = None   # the full name of the unrefused `mojo_kernel` command whose clauses follow
    heads: list[str] = []   # the headers of its `loop` clauses
    safe = None     # the full name of the unrefused `mojo_safe` command whose `at` may follow
    impspec = None  # the namespace and `Src` of the `import_spec` command whose operations follow
    lines = text.split('\n')
    for i, line in enumerate(lines):
        cur = '.'.join(s for _, s in stack if s)
        if kernel and line[:1].strip():
            decls |= loop_names(kernel, heads)
            kernel, heads = None, []
        if safe and line[:1].strip():
            safe = None
        if safe and SAFEAT.match(line.lstrip()):
            decls.update(f'{safe}.{x}' for x in AT_NAMES)
        if (m := SAFE.match(line)) and not GUARD.match(prev.strip()):
            safe = f'{cur}.{m.group(1)}' if cur else m.group(1)
            decls.update((safe, f'{safe}.safe'))
            if SAFEAT.search(line.split(':=', 1)[1]):
                decls.update(f'{safe}.{x}' for x in AT_NAMES)
        if (m := FOOT.match(line)) and not GUARD.match(prev.strip()):
            full = f'{cur}.{m.group(1)}' if cur else m.group(1)
            decls.update((full, f'{full}.foot', f'{full}.foot_eq'))
        if (m := ADDPARTS.match(line)) and not (GUARD.match(prev.strip())
                                                and guard_error(raw, prev_i, prev)):
            decls.add(f'{cur}.{m.group(1)}' if cur else m.group(1))
        if impspec and line[:1].strip():
            impspec = None
        if impspec and (m := IMPOP.match(line)):
            pre = f'{impspec[0]}.' if impspec[0] else ''
            decls.update((f'{pre}{impspec[1]}.{m.group(1)}', f'{pre}readIn_{m.group(1)}',
                          f'{pre}readOut_{m.group(1)}'))
        if m := IMPSPEC.match(line):
            pre = f'{cur}.' if cur else ''
            src = f'{pre}{m.group(2)}'
            decls.update((src, f'{src}.SIn', f'{src}.SOut', f'{src}.denote', f'{src}.translate',
                          f'{pre}readIn', f'{pre}readOut'))
            if not GUARD.match(prev.strip()):
                decls.add(f'{pre}{m.group(1)}')
            impspec = (cur, m.group(2))
        if kernel and (m := LOOP.match(line)):
            heads.append(m.group(1))
        if m := KERNEL.match(line):
            full = f'{cur}.{m.group(1)}' if cur else m.group(1)
            decls.add(full)
            if not GUARD.match(prev.strip()):
                decls.update(f'{full}.{x}' for x in ('covers', 'sound_of', 'starts', 'sound'))
                kernel = full
        if kernel and MAT.search(line):
            decls.difference_update(f'{kernel}.{x}' for x in ('covers', 'sound_of', 'sound'))
            decls.update(f'{kernel}.{x}' for x in ('names', 'starts', 'out', 'sound_mat'))
            if INV.search(line):
                decls.update(f'{kernel}.{x}' for x in ('runInv', 'kept', 'sound_inv'))
        if kernel and MAP2.search(line):
            decls.update(f'{kernel}.{x}' for x in ('ret', 'correct'))
        if (m := FAMILY.match(line)) and not GUARD.match(prev.strip()):
            full = f'{cur}.{m.group(1)}' if cur else m.group(1)
            decls.update(f'{full}.{x}' for x in ('prog', 'fn', 'prog_corpus'))
        if (m := SUMFAM.match(line)) and not GUARD.match(prev.strip()):
            full = f'{cur}.{m.group(1)}' if cur else m.group(1)
            decls.update((full, f'{full}_eq'))
        if (m := SEGS.match(line)) and not GUARD.match(prev.strip()):
            full = f'{cur}.{m.group(1)}' if cur else m.group(1)
            calls = [c for c in m.group(2).split(',') if c.strip()]
            decls.update(f'{full}_{k}' for k in range(len(calls)))
        if m := TILE.match(line):
            decls.add(f'{cur}.{m.group(1)}_tile' if cur else f'{m.group(1)}_tile')
        if m := TACTIC.match(line):
            # the rest of the line and the indented lines that continue the declaration
            rest = [m.group(2)]
            for nxt in lines[i + 1:]:
                if not nxt[:1].isspace() or not nxt.strip():
                    break
                rest.append(nxt)
            if any(CATEGORY.search(r) for r in rest):
                decls.add(m.group(1))
        if line.strip():
            prev, prev_i = line, i
            # a guard is read whole, from its `#guard_msgs` to its `in`, its lines joined (a
            # block comment among its options may hold a newline)
            if line.lstrip().startswith('#guard_msgs'):
                gstart = i
            if gstart is not None:
                whole = ' '.join(x.strip() for x in lines[gstart:i + 1] if x.strip())
                if GUARD.match(whole):
                    prev, prev_i, gstart = whole, gstart, None
                elif re.search(r'(?:^|\s)in$', line.strip()):
                    gstart = None
        if struct and line[:1].strip():
            struct = None
        if induct and line[:1].strip() and line[:1] != '|':
            induct = None
        if induct and (m := CTOR.match(line)):
            decls.add(f'{induct}.{m.group(1)}')
        if struct and (m := FIELD.match(line)):
            decls.add(f'{struct}.{m.group(1)}')
            fields.add(m.group(1))
            continue
        if m := SCOPE.match(line):
            kind, rest = m.group(1), m.group(2).split()
            if kind == 'namespace':
                stack.append(('namespace', rest[0]))
                spaces.add('.'.join(s for _, s in stack if s))
            elif kind in ('section', 'mutual'):
                stack.append((kind, ''))
            elif kind == 'end' and stack:
                stack.pop()
            elif kind == 'open':
                # a top-level `open` continues on the indented lines after it
                if not line[:1].isspace():
                    for nxt in lines[i + 1:]:
                        if not nxt[:1].isspace() or not nxt.strip():
                            break
                        rest += nxt.split()
                for o in rest:
                    if o in ('in', 'hiding', 'renaming') or not o[:1].isupper():
                        break
                    opens.update(f'{a}.{o}' if a else o for a in ancestors(cur))
            continue
        if m := DECL.match(line):
            kind, name = m.group(1), m.group(2)
            full = name.removeprefix('_root_.') if name.startswith('_root_.') else (
                f'{cur}.{name}' if cur else name)
            decls.add(full)
            struct = full if kind in ('structure', 'class') else None
            induct = full if kind == 'inductive' else None
    decls |= loop_names(kernel, heads)
    return decls, spaces, opens, fields


def error_action(guard: str) -> str:
    """What the `#guard_msgs` line `guard` does with an error (Lean/Elab/GuardMsgs.lean,
    `parseGuardMsgsSpec`): `check` with no options or none that filters a severity
    (`(whitespace := lax)`), else the action of the first filter whose severity is `error` or
    `all` (`check` when it writes none: `(error, drop all)`), and `pass` when none is."""
    m = GUARD_SPEC.search(guard)
    filters = [f for e in (m.group(1).split(',') if m else [])
               if (f := FILTER.match(' '.join(e.split())))]
    if not filters:
        return 'check'
    return next((f.group(1) or 'check' for f in filters if f.group(2) in ('error', 'all')), 'pass')


def substring(guard: str) -> bool:
    """Whether the `#guard_msgs` line `guard` matches its expected text as a substring of the
    messages it checks (`substring := true`, the first such option deciding), not exactly."""
    m = GUARD_SPEC.search(guard)
    vals = [v.group(1) for e in (m.group(1).split(',') if m else [])
            if (v := SUBSTRING.match(' '.join(e.split())))]
    return bool(vals) and vals[0] == 'true'


def guard_error(raw: list[str], k: int, guard: str) -> bool:
    """Whether the `#guard_msgs` on line `k` of `raw` (a file's lines, comments kept), `guard`
    with its comments blanked, may hide a failure of the command after it: its options (read
    from `guard`, so a comment among them is no option) drop errors (`error_action`: `(drop all)`,
    `(drop info, drop error)`), or check them with `substring := true`, under which any expected
    text, the default `""` included, may be part of an error's message (Lean/Elab/GuardMsgs.lean,
    `elabGuardMsgs`), or the doc comment that ends on the last non-blank line before
    it, its expected messages, has one that begins `error:`. An error a guard checks and does
    not expect, or passes, fails the build, so under any other guard the command succeeded. Under
    a dropped error it may have succeeded or not: the scan cannot tell, so its name is omitted
    and a citation of it is refused."""
    act = error_action(guard)
    if act == 'drop' or act == 'check' and substring(guard):
        return True
    j = k - 1
    while j >= 0 and not raw[j].strip():
        j -= 1
    if j < 0 or not raw[j].rstrip().endswith('-/'):
        return False
    first = j
    while first > 0 and not raw[first].lstrip().startswith('/--'):
        first -= 1
    return bool(EXPECT_ERROR.search('\n'.join(raw[first:j + 1])))


def loop_names(kernel: str | None, heads: list[str]) -> set[str]:
    """The theorems that the `loop` clauses with headers `heads` of `mojo_kernel kernel` add
    (MojoProof/Sym/KernelCmd.lean:48-60, :83): `coversChains`, `loop` and `sound_loop`, and each
    loop's obligations, `entry`, `init`, `step` and `exit`, with its header after each name when
    there are several (`entry1`, `entry4`)."""
    if not kernel or not heads:
        return set()
    sfx = heads if len(heads) > 1 else ['']
    return ({f'{kernel}.{x}' for x in ('coversChains', 'loop', 'sound_loop')}
            | {f'{kernel}.{x}{h}' for x in ('entry', 'init', 'step', 'exit') for h in sfx})


def toolchain() -> pathlib.Path:
    """The Lean sources (`src/lean/`) of the toolchain that `lean-toolchain` names, under elan's
    home."""
    name = pathlib.Path('lean-toolchain').read_text().strip().replace('/', '--').replace(':', '---')
    return pathlib.Path.home() / '.elan' / 'toolchains' / name / 'src' / 'lean'


@functools.cache
def package_decls() -> frozenset[str]:
    """The full names that the Lean files of the packages under `.lake/packages/` (each package's
    own `.lake` directory skipped) and of the toolchain's `Init`, `Std` and `Lean` declare
    (`scan`): the dependencies' declarations."""
    decls: set[str] = set()
    for pkg in sorted((pathlib.Path('.lake') / 'packages').glob('*')):
        for p in sorted(pkg.rglob('*.lean')):
            if '.lake' not in p.relative_to(pkg).parts:
                decls |= scan(p.read_text(errors='replace'))[0]
    for lib in ('Init', 'Std', 'Lean'):
        for p in sorted((toolchain() / lib).rglob('*.lean')):
            decls |= scan(p.read_text(errors='replace'))[0]
    return frozenset(decls)


def card_names(text: str):
    """The line and the fully qualified name of every backticked span of a card's body (after its
    front matter) that begins with one."""
    front = FRONT.match(text)
    start = front.end() if front else 0
    line = text.count('\n', 0, start) + 1
    pos = start
    for s in SPAN.finditer(text, start):
        line += text.count('\n', pos, s.start())
        pos = s.start()
        if q := QUAL.match(s.group(1)):
            yield line, q.group(1)


# Self-checks of `scan`: a source text, names it must declare, and names it must not declare.
# The second is the refusal test of MojoProofTest/NaiveFamRun.lean (`missingF`).
CHECKS = [
    ('sym_summary_family f (sA sB sC) := prog fn 0 0\n', {'f', 'f_eq'}, set()),
    ('/--\nerror: sym_summary_family: block 1000000 of fn from position 0 is outside the checker\'s '
     'fragment\n-/\n#guard_msgs (whitespace := lax) in\n'
     'sym_summary_family missingF (sA sB sC) := prog fn 1000000 0\n',
     set(), {'missingF', 'missingF_eq'}),
    ('#guard_msgs in\nsym_summary_family g (n) := prog fn 1 0\n', set(), {'g', 'g_eq'}),
    ('sym_segs seg := prog fn lbl 1 [2, 6, 10]\n', {'seg_0', 'seg_1', 'seg_2'}, {'seg', 'seg_3'}),
    ('#guard_msgs in\nsym_segs bad := prog fn lbl 1 [2]\n', set(), {'bad_0'}),
    ('mojo_family F := prog\n', {'F.prog', 'F.fn', 'F.prog_corpus'}, set()),
    ('#guard_msgs (whitespace := lax) in\nmojo_family G := prog\n', set(), {'G.prog', 'G.fn'}),
    ('mojo_kernel k := vadd\n', {'k', 'k.covers', 'k.sound_of', 'k.starts', 'k.sound'}, set()),
    # `mojo_safe n := P fn` declares `n.safe`, and with `at …` (on its line or the next) also
    # both routes' names (`AT_NAMES`); its `mojo_kernel` declarations may be an earlier command's
    # (MojoProof/Kernels/SafeCmd.lean), so none is declared
    ('mojo_safe s := p f\n', {'s', 's.safe'}, {'s.safe_at', 's.obs', 's.fam', 's.covers'}),
    ('mojo_safe t := p f\n  at L a m c w h\n',
     {'t.safe', 't.safe_at', 't.obs', 't.apart', 't.foot', 't.foot_eq', 't.fam'}, set()),
    ('mojo_safe t1 := p f at L a m c w h\n', {'t1.safe', 't1.safe_at', 't1.obs', 't1.fam'},
     set()),
    ('mojo_safe s2 := p f\ntheorem x : True := at\n', {'s2.safe'}, {'s2.safe_at'}),
    ('#guard_msgs in\nmojo_safe u := p f\n  at L a m c w h\n', set(),
     {'u', 'u.safe', 'u.safe_at', 'u.fam'}),
    ('mojo_foot g := p f\n', {'g', 'g.foot', 'g.foot_eq'}, {'g.fam', 'g.covers', 'g.safe'}),
    ('#guard_msgs in\nmojo_foot g1 := p f\n', set(), {'g1', 'g1.foot'}),
    ('#guard_msgs (drop info) in\nmojo_kernel r := vadd\n', {'r'}, {'r.covers', 'r.sound_of'}),
    ('#guard_msgs in\nmojo_kernel q := vadd\n', {'q'}, {'q.covers', 'q.sound_of'}),
    # a kernel's theorems by its clauses (the names in the audit's dump at MojoProofTest/
    # KernelLoop.lean's `loopK` and `cnt2k`, NaiveSound.lean's `naive`, Kernels/Vmul.lean's `vmul`);
    # its definitions (`b<i>`, `paths`, `chains`, `args`, `argTy`, `argTail`) may be an earlier
    # command's (KernelCmd.lean:147-156), so none is declared
    ('mojo_kernel l := p f\n  loop 1 := pre inv n post by\n    decide\n',
     {'l.covers', 'l.coversChains', 'l.entry', 'l.init', 'l.step', 'l.exit', 'l.loop',
      'l.sound_loop'}, {'l.entry1', 'l.chains', 'l.paths', 'l.args'}),
    ('mojo_kernel l2 := p f\n  loop 1 := a b c d\n  loop 4 := e f g h by\n    decide\n',
     {'l2.entry1', 'l2.exit1', 'l2.step4', 'l2.init4', 'l2.sound_loop'}, {'l2.entry', 'l2.step'}),
    ('mojo_kernel m := p f reads a := a1\n  scalars m := a3 contract mat [s] [c] inv\n',
     {'m.names', 'm.starts', 'm.out', 'm.sound_mat', 'm.runInv', 'm.kept', 'm.sound_inv'},
     {'m.covers', 'm.sound_of', 'm.sound'}),
    ('mojo_kernel v := p f\n  map2 t e bytes\n', {'v.ret', 'v.correct', 'v.sound_of'},
     {'v.argTy', 'v.argTail', 'v.b0'}),
    ('import_spec imp g mono : Src (n : ℕ) where\n  /-- op -/\n  | sum (v : Fin n → ℝ) → (y : ℝ) :=\n'
     '      ∑ i, v i\n    ↦ S g\n    from v\n    at fun _ => y\n',
     {'imp', 'Src', 'Src.SIn', 'Src.SOut', 'Src.denote', 'Src.translate', 'Src.sum', 'readIn',
      'readOut', 'readIn_sum', 'readOut_sum'}, set()),
    ('/--\nwarning: import_spec: `bad` is not declared\n-/\n#guard_msgs in\n/-- d -/\n'
     'import_spec bad g : Op (n : ℕ) where\n  | two (v : ℝ) → (y : ℝ) := 2 * v\n    ↦ S g\n'
     '    from v\n    at y\n', {'Op', 'Op.two', 'readIn_two'}, {'bad'}),
    ('/-! d\n/-- c -/\nimport_spec imp g : Src (n : ℕ) where\n  | op (v : ℝ) → (y : ℝ) := v\n'
     'namespace holds one importer.\n-/\ndef f_g := 1\n',
     {'f_g'}, {'imp', 'Src', 'Src.op', 'readIn_op', 'holds.f_g'}),
    # comment delimiters in literals open nothing: a string, one after an
    # escaped quote, a raw string with a quote in it, a char literal `'"'`, an interpolated
    # string's term, a `«…»` name; a quote in a comment opens no string; names' primes
    ('def marker : String := "/-"\n/-! `deleted_fact` -/\ntheorem after_marker : True := trivial\n',
     {'marker', 'after_marker'}, set()),
    ('def s : String := "--" /- c\ntheorem hidden : True := trivial -/\ntheorem t1 : True := trivial\n',
     {'s', 't1'}, {'hidden'}),
    ('def e : String := "\\"/-"\ntheorem t2 : True := trivial\n', {'e', 't2'}, set()),
    ('def r1 : String := r#"a"/-"#\ntheorem t3 : True := trivial\n', {'r1', 't3'}, set()),
    ('def c1 : Char := \'"\'\ndef c2 : String := "/-"\ntheorem t4 : True := trivial\n',
     {'c1', 'c2', 't4'}, set()),
    ('def m1 : String := s!"{"/-" ++ "}"}"\ntheorem t5 : True := trivial\n', {'m1', 't5'}, set()),
    ('def «a/-b» := 1\ntheorem t6 : True := trivial\n', {'t6'}, set()),
    ('-- "\ntheorem t7 : True := trivial\n/- " -/\ntheorem t8 : True := trivial\n', {'t7', 't8'}, set()),
    ("theorem h' (x' : Nat) : x' = x' := rfl\n/- theorem gone' : True := trivial -/\n",
     {"h'"}, {"gone'"}),
    # a tactic whose category is on its seventh line
    ('syntax (name := longTac) "long_tac"\n  num\n  num\n  num\n  num\n  num\n  : tactic\n',
     {'long_tac'}, set()),
    # an inductive type's constructors, indented or not, and not a later `match`'s arms
    ('namespace N\ninductive Op where\n  /-- a -/\n  | add\n  | mul (w : Nat) : Op\n  deriving Repr\n'
     'def f : Op → Nat := fun x => match x with\n  | .add => 1\n  | foo => 2\nend N\n',
     {'N.Op', 'N.Op.add', 'N.Op.mul', 'N.f'}, {'N.Op.foo', 'N.Op.deriving', 'N.f.foo'}),
    ('inductive Dim\n| x\n| y\n', {'Dim', 'Dim.x', 'Dim.y'}, set()),
    # `mojo_add_parts` under a guard that expects an info or nothing (MojoProofTest/TritonFoot.lean,
    # TritonOther.lean), its docstring between, declares its theorem; under one that expects an
    # error, or drops errors, nothing
    ('/--\ninfo: mojo_part: open goal\n  x\n-/\n#guard_msgs (whitespace := lax) in\n/-- d\n  e -/\n'
     'mojo_add_parts p1 := ps, P, fn, .float, 32, 4,\n  k, 128, 7, x, y\n', {'p1'}, set()),
    ('#guard_msgs (drop info) in\n/-- d -/\nmojo_add_parts p2 := ps, P, fn, .half, 16, 2, k, 128, 7, y, x\n',
     {'p2'}, set()),
    ('/--\nerror: (deterministic) timeout at `whnf`\n-/\n#guard_msgs in\n'
     'mojo_add_parts p3 := ps, P, fn, .float, 32, 4, k, 128, 7, x, y\n', set(), {'p3'}),
    ('/-- error: a -/\n#guard_msgs (drop info) in\nmojo_add_parts p4 := ps\n', set(), {'p4'}),
    ('#guard_msgs (drop error) in\nmojo_add_parts p5 := ps\n', set(), {'p5'}),
    # the first filter of an error's severity decides (`error_action`); no such filter passes it
    ('#guard_msgs (drop error, drop info) in\nmojo_add_parts p6 := ps\n', set(), {'p6'}),
    ('#guard_msgs (whitespace := lax, drop  all) in\nmojo_add_parts p7 := ps\n', set(), {'p7'}),
    ('#guard_msgs (drop all, error) in\nmojo_add_parts p8 := ps\n', set(), {'p8'}),
    ('#guard_msgs (error, drop all) in\nmojo_add_parts p9 := ps\n', {'p9'}, set()),
    ('#guard_msgs (info) in\nmojo_add_parts p10 := ps\n', {'p10'}, set()),
    # under `substring := true` an error's message may hold the expected text, `""` with no doc
    # comment; the first option decides, and an error it passes fails the build
    ('#guard_msgs (substring := true) in\nmojo_add_parts p11 := ps\n', set(), {'p11'}),
    ('/--\ninfo: x\n-/\n#guard_msgs (error, substring := true) in\nmojo_add_parts p12 := ps\n',
     set(), {'p12'}),
    ('#guard_msgs (substring := true, substring := false) in\nmojo_add_parts p13 := ps\n',
     set(), {'p13'}),
    ('#guard_msgs (substring := false, substring := true) in\nmojo_add_parts p14 := ps\n',
     {'p14'}, set()),
    ('#guard_msgs (pass error, substring := true) in\nmojo_add_parts p15 := ps\n', {'p15'}, set()),
    ('#guard_msgs (drop info, substring := true) in\nmojo_add_parts p16 := ps\n', {'p16'}, set()),
    # options are read with their comments blanked
    ('#guard_msgs (substring /- note -/ := true) in\nmojo_add_parts p17 := ps\n', set(), {'p17'}),
    ('#guard_msgs (drop /- ) -/ error) in\nmojo_add_parts p18 := ps\n', set(), {'p18'}),
    # the guard is read whole, a newline in a comment among its options
    ('#guard_msgs (drop /- )\n -/ error) in\nmojo_add_parts p20 := ps\n', set(), {'p20'}),
    ('#guard_msgs (info /- ,\n drop error -/) in\nmojo_add_parts p21 := ps\n', {'p21'}, set()),
    ('#guard_msgs (info /- , drop error -/) in\nmojo_add_parts p19 := ps\n', {'p19'}, set()),
]

# Texts and their module docstrings, as `docs` reads them: the first past its nested comment, one
# after a string holding `/-`, and those after the strings of `INTERP` and `PLAIN` below.
DOCS = [('/-! `a_b`\n```\n/-- c -/\n```\n`d_e` -/\n/-! `f_g` -/\n',
         [' `a_b`\n```\n/-- c -/\n```\n`d_e` ', ' `f_g` ']),
        ('def marker : String := "/-"\n/-! `deleted_fact` -/\n', [' `deleted_fact` '])]
# After each interpolated-string head (`interpolated`), `"{"/-"}"` is one literal and the docstring
# after it is found; after each other token, `"{"` is a plain one and the docstring is found.
INTERP = ['s!', 's! ', 'm! ', 'f!', 'println! ', 'dbg_trace ', 'throwError ', 'throwErrorAt stx ',
          'throwErrorAt stx[3] ', 'throwErrorAt (f x) ', 'trace[Meta.debug] ', 's! /- c -/ ',
          's! -- c\n  ', 'throwNamedError lean.id ', 'logNamedErrorAt ref lean.id ',
          'throwErrorAt stx[0][1] ', 'throwErrorAt views[i]!.declId ', 'throwErrorAt xs[0]? ',
          'throwErrorAt (f x).1 ', 'throwErrorAt stx[0].raw[1]! ',
          'logNamedErrorAt views[i]!.ref lean.id ']
PLAIN = ['', 'f ', 'panic!', 'panic! ', 'Lean.throwError ', 'trace [x] ', 'throwErrorAt stx [0] ',
         'f stx[0][1] ']
DOCS += [(f'def marker := {p}"{{"/-"}}"\n/-! `deleted_fact` -/\n', [' `deleted_fact` '])
         for p in INTERP]
DOCS += [(f'def marker := {p}"{{"\n/-! `deleted_fact` -/\n', [' `deleted_fact` ']) for p in PLAIN]


def comments(text: str) -> list[tuple[int, int]]:
    """The spans of the comments of `text`: `--` to the end of its line, and `/-` to the `-/` that
    closes it, counting the block comments nested in it (Lean's comments nest). Outside comments,
    string literals (with their escapes, and an interpolated one's terms in braces), raw strings,
    char literals and `«…»` names are skipped, so a `/-` or `--` in one opens nothing; inside a
    block comment, as in Lean, only `/-` and `-/` count."""
    out: list[tuple[int, int]] = []
    lex(text, 0, out, {})
    return out


def lex(text: str, i: int, out: list[tuple[int, int]], ends: dict[int, tuple[int, bool]],
        term: bool = False) -> int:
    """Scan `text` from `i`, appending the spans of its comments to `out` and recording in `ends`
    the start of each comment and literal by its end (with `True` for a comment), which
    `interpolated` reads back; in an interpolated string's term (`term`), stop past the `}` that
    closes it. The end of the scan."""
    depth = 0
    while m := (TERM if term else LEX).search(text, i):
        i, t = m.start(), m.group()
        if t == '--':
            j = text.find('\n', i)
            j = len(text) if j < 0 else j
            out.append((i, j))
        elif t == '/-':
            j, d = i + 2, 1
            while d and (n := NEST.search(text, j)):
                d, j = d + (1 if n.group() == '/-' else -1), n.end()
            j = j if d == 0 else len(text)
            out.append((i, j))
        elif t == '{':
            depth, j = depth + 1, m.end()
        elif t == '}':
            if not depth:
                return m.end()
            depth, j = depth - 1, m.end()
        elif t == '"':
            j = string_end(text, m.end(), out, ends, interpolated(text, i, ends))
        elif t[0] == 'r':
            k = text.find('"' + '#' * (len(t) - 2), m.end())
            j = len(text) if k < 0 else k + len(t) - 1
        else:   # a char literal or a `«…»` name
            j = m.end()
        if t not in '{}':
            ends[j] = (i, t in ('--', '/-'))
        i = j
    return len(text)


def string_end(text: str, i: int, out: list[tuple[int, int]], ends: dict[int, tuple[int, bool]],
               interp: bool) -> int:
    """The end of the string literal whose body starts at `i`, past its escapes, and in an
    interpolated one (`interp`) past each term in braces (`lex`)."""
    while i < len(text):
        c = text[i]
        if c == '\\':
            i += 2
        elif c == '"':
            return i + 1
        elif c == '{' and interp:
            i = lex(text, i + 1, out, ends, term=True)
        else:
            i += 1
    return len(text)


# The syntax that reads a string literal after it as an interpolated string (`interpolatedStr`),
# by the tokens before the string: a head right before it (`s! "…"`, `throwError "…"`); a head
# with a bracket (`trace[cls] "…"`); a head, then a name (`throwNamedError id "…"`); a head,
# then a term at max precedence (`throwErrorAt stx "…"`, `throwErrorAt stx[0][1] "…"`,
# `throwErrorAt views[i]!.declId "…"`, `term_back`); a head, then such a term and a name
# (`logNamedErrorAt ref id "…"`). From the declarations of Lean v4.36.0
# (Init/Data/ToString/Macro.lean:14, Init/Data/Format/Macro.lean:16, Init/System/IO.lean:1814,
# Init/MacroTrace.lean:20, Lean/Message.lean:856, Lean/Exception.lean:264-272,
# Lean/Util/Trace.lean:401, Lean/Parser/Term.lean:1134-1247, Lean/Parser/Do.lean:282,
# Lean/Meta/Tactic/Grind/Types.lean:1135, Lean/Meta/Tactic/Grind/EMatch.lean:491,
# Lean/Meta/Sym/SymM.lean:488-502, lake/Lake/DSL/Syntax.lean:413) and of the packages (aesop's
# Aesop/Tracing.lean:99-110 and Aesop/Tree/ExtractProof.lean:53, leansqlite's
# SQLite/Interpolation.lean:26-40);
# `--heads` checks that these are all the heads that the toolchain's and the packages' sources
# declare. Whitespace and comments may stand between the tokens. A string after any other
# token, `panic!` and `Lean.throwError` included, is a plain one, whose braces are text.
HEADS = {'s!', 'f!', 'm!', 'v!', 'println!', 'dbg_trace', 'throwError', 'reportEMatchIssue!',
         'reportIssue!', 'reportDbgIssue!', 'throwPRError', 'sql!', 'exec!', 'query!'}
BRACKET_HEADS = {'trace', 'Macro.trace', 'trace_goal', 'aesop_trace!', 'aesop_trace'}
NAME_HEADS = {'throwNamedError', 'logNamedError', 'logNamedWarning'}
TERM_HEADS = {'throwErrorAt'}
TERM_NAME_HEADS = {'throwNamedErrorAt', 'logNamedErrorAt', 'logNamedWarningAt'}
OPEN, CLOSE = '([⟨{', ')]⟩}'


def interpolated(text: str, q: int, ends: dict[int, tuple[int, bool]]) -> bool:
    """Whether the string literal whose quote is at `q` is interpolated: whether the tokens before
    it are those of a head in `HEADS`, `BRACKET_HEADS`, `NAME_HEADS`, `TERM_HEADS` or
    `TERM_NAME_HEADS`, read back past whitespace and the comments and literals in `ends`."""
    i = skip_back(text, q, ends)
    n = name_back(text, i)
    if n is not None and text[n:i] in HEADS:
        return True
    if text[i - 1:i] == ']' and (s := group_back(text, i, ends)) is not None:
        h = name_back(text, s)
        if h is not None and text[h:s] in BRACKET_HEADS:
            return True
    if (t := term_back(text, i, ends)) is None:
        return False
    j = skip_back(text, t, ends)
    h = name_back(text, j)
    if h is not None and text[h:j] in TERM_HEADS | (NAME_HEADS if t == n else set()):
        return True
    if t == n and (t2 := term_back(text, j, ends)) is not None:
        k = skip_back(text, t2, ends)
        h = name_back(text, k)
        return h is not None and text[h:k] in TERM_NAME_HEADS
    return False


def skip_back(text: str, i: int, ends: dict[int, tuple[int, bool]]) -> int:
    """`i`, moved back past whitespace and comments."""
    while True:
        while i and text[i - 1].isspace():
            i -= 1
        e = ends.get(i)
        if e is None or not e[1]:
            return i
        i = e[0]


def name_back(text: str, i: int) -> int | None:
    """The start of the name (`a.b'`, `s!`, `x₁`) that ends at `i`, if one does."""
    j = i
    while j and (text[j - 1].isalnum() or text[j - 1] in "_'!?."):
        j -= 1
    while j < i and not (text[j].isalpha() or text[j] == '_'):
        j += 1
    return j if j < i else None


def group_back(text: str, i: int, ends: dict[int, tuple[int, bool]]) -> int | None:
    """The start of the bracketed term (`(…)`, `[…]`, `⟨…⟩`, `{…}`) that ends at `i`, past the
    comments and literals in it."""
    depth = 0
    while i > 0:
        if (e := ends.get(i)) is not None and depth:
            i = e[0]
            continue
        i -= 1
        if text[i] in CLOSE:
            depth += 1
        elif text[i] in OPEN:
            depth -= 1
            if not depth:
                return i
    return None


def term_back(text: str, i: int, ends: dict[int, tuple[int, bool]]) -> int | None:
    """The start of the term at max precedence that ends at `i`, if one does: a literal, a name or
    a bracketed term, then any chain of suffixes with no space before each, an index `[…]`, `[…]!`
    or `[…]?` (Init/GetElem.lean:81, :116, :122) and a projection `.f` or `.1`
    (Lean/Parser/Term.lean:1042): `stx[3]`, `stx[0][1]`, `views[i]!.declId`, `(f x).1`."""
    if (e := ends.get(i)) is not None and not e[1]:
        return e[0]
    if text[i - 2:i] in (']!', ']?'):
        i -= 1
    if text[i - 1:i] in CLOSE:
        s = group_back(text, i, ends)
        if s is not None and text[s] == '[' and (t := term_back(text, s, ends)) is not None:
            return t
        return s
    k = i
    while k and (text[k - 1].isalnum() or text[k - 1] in "_'!?"):
        k -= 1
    if k < i and text[k - 1:k] == '.' and (t := term_back(text, k - 1, ends)) is not None:
        return t
    return name_back(text, i)


def heads_check() -> int:
    """`--heads`: every head that a syntax declaration of the toolchain's sources, of a package
    under `.lake/packages/` or of ours reads an interpolated string after (a quoted atom before
    `interpolatedStr(term)` or `interpolatedStr termParser`, on its line or the one before) is in
    `HEADS` or the other head sets. Prints each one that is not and the count."""
    known = HEADS | BRACKET_HEADS | NAME_HEADS | TERM_HEADS | TERM_NAME_HEADS
    tc = toolchain()
    roots = [tc, pathlib.Path('.lake/packages')] + [pathlib.Path(d) for d in
                                                     ('MojoProof', 'MojoProofTest')]
    decl = re.compile(r'^(?!\s*--)[^"\n]*"([^"\s]+?)\[?\s*"[^\n]*(?:\n[^\n]*)?'
                      r'interpolatedStr(?:\(term\)| termParser)', re.M)
    seen, bad = set(), 0
    for f in (f for r in roots for f in sorted(r.rglob('*.lean'))):
        for h in decl.findall(f.read_text(errors='replace')):
            seen.add(h)
            if h not in known:
                print(f'{f}: interpolated-string head `{h}` is not in HEADS')
                bad += 1
    print(f'interpolated-string heads: {len(seen)} declared in {tc} and the packages, {bad} unknown')
    return bad


def blank(text: str) -> str:
    """`text` with every comment (`comments`) blanked, its lines kept."""
    chars = list(text)
    for i, j in comments(text):
        chars[i:j] = re.sub(r'[^\n]', ' ', text[i:j])
    return ''.join(chars)


def docs(text: str) -> list[str]:
    """The module docstrings of `text`: the comments that begin with `/-!`, without `/-!` and `-/`."""
    return [text[i + 3:j - 2] for i, j in comments(text) if text.startswith('/-!', i)]


def selfcheck() -> int:
    """Run `CHECKS` on `scan` and `DOCS` on `docs`; print and count each failure."""
    bad = 0
    for text, want in DOCS:
        if (got := docs(text)) != want:
            print(f'self-check: docs({text!r}) is {got!r}')
            bad += 1
    for text, want, refuse in CHECKS:
        got = scan(text)[0]
        for n in sorted(want - got):
            print(f'self-check: `{n}` not declared by {text!r}')
            bad += 1
        for n in sorted(refuse & got):
            print(f'self-check: `{n}` declared by {text!r}')
            bad += 1
    return bad


def git(*args: str) -> str:
    """The output of `git args`, in the working tree."""
    return subprocess.run(['git', *args], capture_output=True, text=True, check=True).stdout


def rev_decls(rev: str) -> set[str]:
    """The full names that the Lean files of `MojoProof/` and `MojoProofTest/` (and `GPUProof/`, the
    core's directory before it moved to `MojoProof/Core/`) at the commit `rev` declare (`scan`)."""
    decls: set[str] = set()
    for f in git('ls-tree', '-r', '--name-only', rev, '--', 'GPUProof', 'MojoProof',
                 'MojoProofTest').split():
        if f.endswith('.lean'):
            decls |= scan(git('show', f'{rev}:{f}'))[0]
    return decls


def suffixes(name: str) -> list[str]:
    """The suffixes of the full name `name` of one or more components, the name itself first."""
    parts = name.split('.')
    return ['.'.join(parts[i:]) for i in range(len(parts))]


def deleted(rev: str, decls: set[str], fields: set[str]) -> int:
    """Print every backticked span of our docstrings, comments and tracked Markdown files that
    begins with a suffix of a name `rev` declares and the working tree does not, where that suffix
    names nothing now (`--deleted`, in the module docstring); return their count."""
    now = {s for n in decls | package_decls() for s in suffixes(n)} | fields
    gone: dict[str, str] = {}
    for n in sorted(rev_decls(rev) - decls):
        for s in suffixes(n):
            if s not in now:
                gone.setdefault(s, n)
    skip = {'docs/found-bugs.md', 'docs/UPSTREAM.md'}
    texts = [f for f in git('ls-files', '--', '*.md').split() if f not in skip]
    texts += [str(p) for d in ('MojoProof', 'MojoProofTest')
              for p in sorted(pathlib.Path(d).rglob('*.lean'))]
    found = 0
    for f in texts:
        text = pathlib.Path(f).read_text(errors='replace')
        if f.endswith('.lean'):
            # only docstrings and comments: blank the code, keeping the lines
            keep = comments(text)
            chars = [c if c == '\n' else ' ' for c in text]
            for i, j in keep:
                chars[i:j] = text[i:j]
            text = ''.join(chars)
        for s in SPAN.finditer(text):
            head = s.group(1).split(' ')[0]
            if head in gone:
                line = text.count('\n', 0, s.start()) + 1
                print(f'{f}:{line}: `{head}` names `{gone[head]}`, declared at {rev} and not now')
                found += 1
    print(f'cited names deleted since {rev}: {found}')
    return found


# The directories whose Lean files are scanned for declarations: the library, its tests, and
# GPUCore with its tests, so a docstring of the library can cite a GPUCore theorem by name
# (`PTX.tsc_ptx95` in MojoProof/Bridge/PTX.lean). Only the module docstrings of `CHECKED` are
# checked: GPUCore's docstrings follow GPUCore's conventions (tactic names, rows of its registry).
SCANNED = ('GPUCore', 'GPUCoreTest', 'MojoProof', 'MojoProofTest')
CHECKED = ('MojoProof', 'MojoProofTest')


def main() -> int:
    if failed := selfcheck():
        print(f'cited.py self-checks failed: {failed}')
        return 1
    files = [p for d in SCANNED for p in sorted(pathlib.Path(d).rglob('*.lean'))]
    texts = {p: p.read_text() for p in files}
    info = {p: scan(t) for p, t in texts.items()}
    decls = set().union(*(i[0] for i in info.values()))
    fields = set().union(*(i[3] for i in info.values()))
    if sys.argv[1:2] == ['--deleted']:
        return 1 if deleted(sys.argv[2], decls, fields) else 0
    if sys.argv[1:2] == ['--heads']:
        return 1 if heads_check() else 0
    missing = 0
    for p, text in texts.items():
        if p.parts[0] not in CHECKED:
            continue
        for doc in docs(text):
            named = {pathlib.Path(f) for f in PATH.findall(doc)}
            named |= {pathlib.Path(m.replace('.', '/') + '.lean') for m in MODULE.findall(doc)}
            spaces = info[p][1] | info[p][2]
            for f in named & info.keys():
                spaces |= info[f][1]
            prefixes = {a for s in spaces for a in ancestors(s)} | {''}
            for t in sorted(set(TICK.findall(doc)) - OTHER - PLANNED):
                if t in fields:
                    continue
                if t.startswith('_root_.'):
                    full = [t.removeprefix('_root_.')]
                else:
                    full = [f'{a}.{t}' if a else t for a in prefixes]
                found = any(n in decls for n in full) or any(n in package_decls() for n in full)
                if not found:
                    print(f'{p}: `{t}` names no declaration it can mean')
                    missing += 1
    modules = {'.'.join(p.with_suffix('').parts) for p in files}
    for c in sorted(pathlib.Path('roadmap').glob('**/cards/*.md')):
        for line, t in card_names(c.read_text()):
            if t not in decls and t not in modules:
                print(f'{c}:{line}: `{t}` names no declaration')
                missing += 1
    print(f'cited names missing: {missing}')
    return 1 if missing else 0


if __name__ == '__main__':
    sys.exit(main())
