#!/usr/bin/env python3
"""Counts of near-duplicate theorems in a Lean library: the `width_families` and `near_dups` rows of
scripts/counts.tsv.

    python3 scripts/near_dups.py <tree> [--lib DIR ...] [--list N]

--lib names the library directories under <tree> to scan (default: every top-level directory with .lean files,
except .lake, lake-packages, tests, test, scratch, attic and build). This repository's check is
`python3 scripts/near_dups.py . --lib MojoProof --list 5`.

Prints three counts and, with --list, the N largest clusters:
- width families: theorems whose text is identical once widths, types and chunk names are replaced
  (UInt8/16/32/64, USize, Float, Mint*, byte/word/half, bare 8/16/32/64);
- framed twins: a theorem `X` next to a theorem `framedX`;
- near-duplicate clusters: theorems of 15+ lines sharing at least 70% of their 5-token shingles
  (Jaccard similarity of the shingle sets, computed exactly for every pair of such theorems, so no
  pair is missed), with the lines beyond one theorem per cluster; clusters are the connected
  components of the pairs at or above the threshold. Names do not count: before shingling, every
  name a binder introduces (`(x y : T)`, `{x}`, `⦃x⦄`, `fun x =>`, `∀ x,`, `∃ x,`) becomes `_`, in
  its projections too (`h.1` is `_.1`, `h.left` is `_.left`), a named hypothesis `(h : P) → Q` is
  `P → Q`, and parentheses are dropped, so naming or renaming hypotheses moves no score. A name is
  Lean's identifier, subscripts, Greek and Latin-1 letters, `!` and `?` included (`m₁`, `get?`, `é`).
A declaration starts at a line's start, or indented in a `mutual` block (a line `mutual` to the next
line `end`), so a quotation's indented `theorem $id` is none. Both delimiters and the declarations are
matched on the text with its comments and literals blanked (`masked`): line and nested block comments,
and string literals (plain, interpolated, raw `r"…"` and `r#"…"#`), char literals and `«…»` names, as
scripts/cited.py's `lex` reads them (a `/-` or `--` in a literal opens no comment). So a line `end` in a
comment closes no `mutual` block, and a column-zero `theorem` in a multi-line string starts nothing.
Read-only; the standard library and scripts/cited.py only."""
import collections, glob, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cited import lex  # noqa: E402

START = re.compile(r"^[ \t]*(?P<d>(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|nonrec|noncomputable|partial|unsafe)\s+)*"
                   r"(theorem|lemma|def|abbrev|instance|structure|inductive)\b)", re.M)
MUTUAL = re.compile(r"^mutual\b.*?^end\b", re.M | re.S)
HEAD = re.compile(r"(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|nonrec|noncomputable)\s+)*(theorem|lemma)\s+(\S+)")
WIDTH = re.compile(r"(U?Int(8|16|32|64)|USize|ISize|Float32|Float64|Float|Bool|Mint(8|16|32|64)(signed|unsigned)?|"
                   r"Many(32|64)|Mfloat(32|64)|(?<![A-Za-z0-9])(8|16|32|64)(?![0-9])|Byte|Word|Half|byte|word|half|"
                   r"uint(8|16|32|64)(_t)?|int(8|16|32|64)(_t)?)")


SKIP = {".lake", "lake-packages", "tests", "test", "scratch", "attic", "build", ".git"}


def library_dirs(tree, wanted):
    if wanted:
        return wanted
    return sorted(d for d in os.listdir(tree) if d not in SKIP and os.path.isdir(os.path.join(tree, d))
                  and glob.glob(os.path.join(tree, d, "**", "*.lean"), recursive=True))


def uncommented(t, a, b, cs):
    """`t[a:b]` without the parts of the comments `cs` inside it."""
    out = []
    for c, d in cs:
        if d <= a or c >= b:
            continue
        out.append(t[a:max(a, c)])
        a = min(b, d)
    return "".join(out) + t[a:b]


NONL = re.compile(r"[^\n]")


def masked(t):
    """`t`'s comments (scripts/cited.py's `lex`: `--` to the line's end, `/-` to its `-/`, nested) and `t`
    with every character of each comment and literal (string, interpolated or raw string, char literal,
    `«…»` name) but a newline made a space, so that offsets and line starts are `t`'s."""
    cs, ends = [], {}
    lex(t, 0, cs, ends)
    out, k = [], 0
    for a, b in sorted(cs + [(a, b) for b, (a, c) in ends.items() if not c]):
        if b > k:
            a = max(a, k)
            out += [t[k:a], NONL.sub(" ", t[a:b])]
            k = b
    return cs, "".join(out) + t[k:]


def starts(u):
    """The starts of the declarations of the masked text `u` (`masked`): at a line's start, or indented in
    a `mutual` block (a line `mutual` to the next line `end`)."""
    ms = [(m.start(), m.end()) for m in MUTUAL.finditer(u)]
    return [m.start("d") for m in START.finditer(u)
            if m.start("d") == m.start() or any(a <= m.start() < b for a, b in ms)]


def theorems(tree, libs):
    paths = [p for d in libs for p in glob.glob(f"{tree}/{d}/**/*.lean", recursive=True)]
    for p in sorted(paths):
        t = open(p, encoding="utf-8").read()
        # a declaration starts outside every comment and literal (a docstring line may begin with "theorem")
        cs, u = masked(t)
        st = starts(u) + [len(t)]
        for a, b in zip(st, st[1:]):
            m = HEAD.match(t[a:b])
            if m:
                clean = uncommented(t, a, b, cs)
                yield m.group(2), p[len(tree) + 1:], clean.count("\n"), clean

# Lean's identifier characters (`isIdFirst`, `isIdRest`, `isLetterLike` in Lean 4.36's Init/Meta/Defs.lean):
# letters, `_`, Greek but λ, Π and Σ, the letter-like blocks, Latin-1's letters (not × and ÷) and Latin
# Extended-A, and after the first character digits, `'`, `!`, `?` and subscripts (`m₁`).
LET = ("A-Za-z_\u03b1-\u03ba\u03bc-\u03c9\u0391-\u039f\u03a1\u03a2\u03a4-\u03a9\u03ca-\u03fb\u1f00-\u1ffe\u2100-\u214f"
       "\U0001d49c-\U0001d59f\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u017f")
REST = LET + "0-9'!?\u2080-\u2089\u2090-\u209c\u1d62-\u1d6a\u2c7c"
IDENT = re.compile(f"[{LET}][{REST}]*$")
TOKEN = re.compile(f"[{LET}][{REST}.]*|\\S")
OPEN = {"(": ")", "{": "}", "⦃": "⦄", "[": "]"}


def norm(toks):
    """The tokens with binder names `_` (in a projection `h.1` too), a named arrow hypothesis's name
    and colon dropped, and no parentheses."""
    binders, out, drop, n, i = set(), [], set(), len(toks), 0
    while i < n:
        t = toks[i]
        if t in OPEN:
            j = i + 1
            while j < n and IDENT.match(toks[j]):
                j += 1
            if j > i + 1 and j < n and toks[j] == ":":
                binders.update(toks[i + 1:j])
                depth, k = 0, i
                while k < n:
                    depth += toks[k] in OPEN
                    depth -= toks[k] in OPEN.values()
                    if depth == 0:
                        break
                    k += 1
                if t == "(" and k + 1 < n and toks[k + 1] == "→":
                    drop.add(k)
                    i = j + 1
                    continue
            elif t in "{⦃" and j > i + 1 and j < n and toks[j] == OPEN[t]:
                binders.update(toks[i + 1:j])
        elif t in ("fun", "λ", "∀", "∃"):
            j = i + 1
            while j < n and (IDENT.match(toks[j]) or toks[j] in "{}⦃⦄"):
                if IDENT.match(toks[j]):
                    binders.add(toks[j])
                j += 1
        if i not in drop:
            out.append(t)
        i += 1
    # A token is a name with its projections (`h.1`, `h.left`): its head is the binder's name.
    return ["_" + t[len(t.split(".")[0]):] if t.split(".")[0] in binders else t
            for t in out if t not in ("(", ")")]


def self_test():
    """Three fixtures, each with the theorems it starts and its comments; a failing one is named.
    1. Comment delimiters inside strings, a raw string with a quote in it, an interpolated string's term,
       a quote's character literal and a line comment open nothing, and a `mutual` block's indented
       theorem counts, a quotation's does not.
    2. A line `end` inside a block comment in a `mutual` block closes nothing: the block's later
       indented theorem counts.
    3. A column-zero theorem inside a multi-line string literal (raw `r"…"`, raw `r#"…"#`, plain) is none."""
    fixtures = [
        ("literals, comments and a mutual block",
         'def a := "/-"\ntheorem x : True := trivial\ndef b := "-/"\n-- a /- here\n'
         'def q := \'"\'\ntheorem y : 1 = 1 := rfl\n/- c /- d -/ e -/\ntheorem z : True := trivial\n'
         'def r := r#"a"/-"#\ntheorem u : True := trivial\ndef i := s!"{"/-" ++ "}"}"\n'
         'mutual\n  theorem v : True := trivial\nend\nmacro "m" : command => `(\n  theorem w : True := trivial)\n',
         ["x", "y", "z", "u", "v"], ["-- a /- here", "/- c /- d -/ e -/"]),
        ("a line `end` in a block comment in a mutual block",
         'mutual\n  theorem v1 : True := trivial\n/-\nend\n-/\n  theorem v2 : True := trivial\nend\n',
         ["v1", "v2"], ["/-\nend\n-/"]),
        ("a column-zero theorem in multi-line strings",
         'def s := r"\ntheorem ghost : True := trivial\n"\ndef s2 := r#"\ntheorem ghost2 : True := trivial\n"#\n'
         'def s3 := "\ntheorem ghost3 : True := trivial\n"\ntheorem real : True := trivial\n',
         ["real"], []),
    ]
    bad = 0
    for name, t, want, wantc in fixtures:
        cs, u = masked(t)
        got = [HEAD.match(t[a:]).group(2) for a in starts(u) if HEAD.match(t[a:])]
        com = [t[a:b] for a, b in cs]
        if got != want or com != wantc:
            bad += 1
            print(f"near_dups self-test FAILED ({name}): theorems {got}, comments {com}")
    if bad:
        sys.exit(1)
    print("near_dups self-test ok")


def main():
    if "--self-test" in sys.argv:
        return self_test()
    tree = sys.argv[1].rstrip("/")
    show = int(sys.argv[sys.argv.index("--list") + 1]) if "--list" in sys.argv else 0
    wanted = [sys.argv[i + 1] for i, a in enumerate(sys.argv) if a == "--lib"]
    libs = library_dirs(tree, wanted)
    print("libraries:", " ".join(libs))
    items = list(theorems(tree, libs))
    fam = collections.defaultdict(list)
    for name, path, n, clean in items:
        fam[WIDTH.sub("W", re.sub(r"\s+", " ", clean)).strip()].append((name, path, n))
    fam = [g for g in fam.values() if len(g) > 1]
    names = {n.split(".")[-1] for n, *_ in items}
    twins = sorted(n for n in names if "framed" + n[:1].upper() + n[1:] in names)
    big = [(n, p, k, norm(TOKEN.findall(c))) for n, p, k, c in items
           if k >= 15]
    shingles = [{" ".join(toks[i:i + 5]) for i in range(max(1, len(toks) - 4))} for *_, toks in big]
    parent = list(range(len(big)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for a in range(len(big)):
        for b in range(a + 1, len(big)):
            sa, sb = shingles[a], shingles[b]
            # |A ∩ B| / |A ∪ B| ≥ 0.7 needs min/max ≥ 0.7 first; skip the set operations otherwise.
            if min(len(sa), len(sb)) < 0.7 * max(len(sa), len(sb)):
                continue
            inter = len(sa & sb)
            if inter >= 0.7 * (len(sa) + len(sb) - inter):
                parent[find(a)] = find(b)
    cl = collections.defaultdict(list)
    for i in range(len(big)):
        cl[find(i)].append(i)
    cl = sorted((c for c in cl.values() if len(c) > 1), key=lambda c: -sum(big[i][2] for i in c))
    extra = sum(sum(big[i][2] for i in c) - max(big[i][2] for i in c) for c in cl)
    print(f"theorems {len(items)}")
    print(f"width families {len(fam)} groups, {sum(len(g) for g in fam)} theorems, "
          f"{sum(sum(x[2] for x in g[1:]) for g in fam)} repeated lines")
    print(f"framed twins {len(twins)}")
    print(f"near-duplicate clusters {len(cl)}, {sum(len(c) for c in cl)} theorems, {extra} lines beyond one per cluster")
    for c in cl[:show]:
        print(f"  {len(c)} theorems, {sum(big[i][2] for i in c)} lines: "
              + ", ".join(f"{big[i][0].split('.')[-1]} ({big[i][1]})" for i in c[:4]))


if __name__ == "__main__":
    main()
