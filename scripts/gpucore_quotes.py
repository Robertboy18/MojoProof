#!/usr/bin/env python3
"""Checks the quotes of GPUCore's registry against their pinned texts (local only).

A registry entry in the repository carries a quote of at most two sentences, its section and the
sha256 digest of its document's normalized pinned text (the owner's rule). The pinned full texts and their digests stay outside the repository, under `STORE`
(the directory $GPUCORE_QUOTES): `STORE/texts/<key>.txt`
is the normalized pinned text of the document `<key>`, and `STORE/<key>.sha256` its digest.

Normalization: the text is extracted by its format (HTML through the standard library's parser,
with whitespace at block tags only and without code line numbers; PDF through `pdftotext`; Markdown and AsciiDoc with the
emphasis marks `*` and backticks removed), then put in Unicode NFKC form, with every run of
whitespace collapsed to one space. A quote is found when its own normalized form occurs in the
normalized pinned text.

Commands:
  pin KEY FILE [--format html|pdf|md|adoc]   normalize FILE, store it as KEY and print its digest
  find KEY PHRASE                            print the sentences of KEY's text that contain PHRASE
  check [LEAN ...]                           check every Doc and quote of the registry modules
  selftest                                   check, then mutate one word of one quote in a copy
                                             and require that quote to be reported stale

`check` reads the registry modules (default: every GPUCore/**/*.lean, since clause modules such as
GPUCore/Num/Rows.lean quote too) in their fixed form: a
document is `def NAME : Doc := ⟨"KEY", "VERSION", "DIGEST"⟩`, and a quote is the anonymous
constructor `⟨NAME, "SECTION", "TEXT"⟩` of a `Quote` whose first field names such a document. It
reports, and exits 1 on, any of: a document whose digest differs from the stored digest or from
the sha256 of the stored text (every quote of that document is then stale); a quote whose text is
not found (stale); a quote of more than two sentences; a quote of an unknown document; two
entries (`{ id := "ID", ...`) with the same id.
"""

from __future__ import annotations

import argparse
import hashlib
import html
import html.parser
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STORE = Path(os.environ.get("GPUCORE_QUOTES", "registry-quotes"))
GPUCORE = ROOT / "GPUCore"

BLOCK = {"p", "div", "li", "td", "th", "tr", "br", "h1", "h2", "h3", "h4", "h5", "h6", "pre",
         "table", "section", "dt", "dd", "ul", "ol", "blockquote", "caption", "figcaption",
         "thead", "tbody", "hr", "nav", "header", "footer", "article", "aside", "main"}
SKIP = {"script", "style", "noscript", "template"}


class _Text(html.parser.HTMLParser):
    """The text of an HTML page: inline tags join, block tags separate, scripts and the line
    numbers of code listings (`<span class="linenos">`) are dropped."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.skip = 0
        self.linenos = False

    def handle_starttag(self, tag, attrs):
        if tag in SKIP:
            self.skip += 1
        elif tag == "span" and "linenos" in (dict(attrs).get("class") or "").split():
            self.linenos = True
        elif tag in BLOCK:
            self.parts.append(" ")

    def handle_endtag(self, tag):
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
        elif tag == "span" and self.linenos:
            self.linenos = False
        elif tag in BLOCK:
            self.parts.append(" ")

    def handle_data(self, data):
        if not self.skip and not self.linenos:
            self.parts.append(data)


def collapse(s: str) -> str:
    """NFKC form, with each run of whitespace (soft hyphens and zero-width spaces dropped first)
    collapsed to one space."""
    s = unicodedata.normalize("NFKC", s)
    s = s.replace("\u00ad", "").replace("\u200b", "").replace("\ufeff", "")
    return re.sub(r"\s+", " ", s).strip()


def extract(path: Path, fmt: str) -> str:
    """The raw text of `path` read in the format `fmt`."""
    if fmt == "html":
        p = _Text()
        p.feed(path.read_text(encoding="utf-8", errors="replace"))
        p.close()
        return "".join(p.parts)
    if fmt == "pdf":
        out = subprocess.run(["pdftotext", "-enc", "UTF-8", str(path), "-"], check=True,
                             capture_output=True, timeout=600)
        return out.stdout.decode("utf-8", errors="replace")
    if fmt in ("md", "adoc"):
        return re.sub(r"[*`]", "", path.read_text(encoding="utf-8", errors="replace"))
    raise SystemExit(f"quotes.py: unknown format {fmt}")


def normalize(path: Path, fmt: str) -> str:
    """The normalized text of `path`: extracted by `fmt`, then `collapse`d."""
    return collapse(extract(path, fmt))


def digest(text: str) -> str:
    """The sha256 of `text` in UTF-8, in hex."""
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def pin(key: str, path: Path, fmt: str, store: Path = STORE) -> str:
    """Store the normalized text of `path` as `key` and its digest; return the digest."""
    text = normalize(path, fmt)
    (store / "texts").mkdir(parents=True, exist_ok=True)
    (store / "texts" / f"{key}.txt").write_text(text, encoding="utf-8")
    d = digest(text)
    (store / f"{key}.sha256").write_text(d + "\n", encoding="utf-8")
    return d


STR = r'"((?:[^"\\]|\\.)*)"'
DOC_RE = re.compile(r"def\s+(\w+)\s*:\s*Doc\s*:=\s*⟨\s*" + STR + r"\s*,\s*" + STR + r"\s*,\s*"
                    + STR + r"\s*⟩")
QUOTE_RE = re.compile(r"⟨\s*(\w+)\s*,\s*" + STR + r"\s*,\s*" + STR + r"\s*⟩")
ID_RE = re.compile(r"\{\s*id\s*:=\s*" + STR)


def unescape(s: str) -> str:
    """The value of a Lean string literal's body (the escapes `\\\\`, `\\"`, `\\n`, `\\t`)."""
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), s)


def sentences(q: str) -> int:
    """The number of sentences of `q`: a sentence ends at `.`, `!` or `?` followed by a space and
    a capital letter, a digit, a quotation mark or a parenthesis, or by the end."""
    q = q.strip()
    return len([p for p in re.split(r'(?<=[.!?])["”)]?\s+(?=[A-Z0-9"“(])', q) if p])


def parse(files: list[Path]):
    """The documents `{name: (key, version, digest, where)}` and the quotes
    `[(doc name, section, text, where)]` of the registry modules `files`."""
    docs, quotes = {}, []
    for f in files:
        src = f.read_text(encoding="utf-8")
        for m in DOC_RE.finditer(src):
            line = src.count("\n", 0, m.start()) + 1
            docs[m.group(1)] = (unescape(m.group(2)), unescape(m.group(3)), unescape(m.group(4)),
                                f"{f.name}:{line}")
        for m in QUOTE_RE.finditer(src):
            line = src.count("\n", 0, m.start()) + 1
            quotes.append((m.group(1), unescape(m.group(2)), unescape(m.group(3)),
                           f"{f.name}:{line}"))
    return docs, quotes


def check(files: list[Path], store: Path = STORE) -> list[str]:
    """Every problem of the registry modules `files` against the store `store`, one line each."""
    docs, quotes = parse(files)
    problems, texts = [], {}
    for name, (key, _version, d, where) in docs.items():
        tp, dp = store / "texts" / f"{key}.txt", store / f"{key}.sha256"
        if not tp.is_file() or not dp.is_file():
            problems.append(f"{where}: {name}: no pinned text or digest for {key} in {store}")
            continue
        text = tp.read_text(encoding="utf-8")
        stored = dp.read_text(encoding="utf-8").strip()
        if d != stored or digest(text) != stored:
            problems.append(f"{where}: {name}: stale document {key}: the registry's digest {d}, "
                            f"the stored digest {stored}, the text's {digest(text)}")
            continue
        texts[name] = text
    seen: dict[str, str] = {}
    for f in files:
        src = f.read_text(encoding="utf-8")
        for m in ID_RE.finditer(src):
            where = f"{f.name}:{src.count(chr(10), 0, m.start()) + 1}"
            if m.group(1) in seen:
                problems.append(f"{where}: the entry id {m.group(1)} is also at {seen[m.group(1)]}")
            seen.setdefault(m.group(1), where)
    for name, sec, q, where in quotes:
        if name not in docs:
            problems.append(f"{where}: a quote of the unknown document {name}")
            continue
        n = sentences(q)
        if n > 2:
            problems.append(f"{where}: {name} §{sec}: {n} sentences, more than two")
        if name not in texts:
            problems.append(f"{where}: {name} §{sec}: stale, its document is stale or unpinned")
        elif collapse(q) not in texts[name]:
            problems.append(f"{where}: {name} §{sec}: stale, not found in {docs[name][0]}: {q!r}")
    return problems


def mutate(src: str) -> tuple[str, str]:
    """`src` with one word of its first quote's text replaced, and that quote's old text."""
    for m in QUOTE_RE.finditer(src):
        text = m.group(3)
        w = re.search(r"\b[a-z]{4,}\b", text)
        if w:
            new = text[:w.start()] + "zzyzx" + text[w.end():]
            return src[:m.start(3)] + new + src[m.end(3):], unescape(text)
    raise SystemExit("quotes.py selftest: no quote with a word of four letters")


def selftest(files: list[Path]) -> int:
    """Check `files`; then, in a copy, mutate one word of the first quote (of the first file that
    has one) and require exactly one stale report, for that quote."""
    base = check(files)
    if base:
        print("\n".join(base))
        print(f"quotes.py selftest: the unmutated registry has {len(base)} problem(s)")
        return 1
    with tempfile.TemporaryDirectory() as d:
        copies = []
        for i, f in enumerate(files):
            copies.append(Path(d) / f"{i}-{f.name}")
            shutil.copy(f, copies[-1])
        k = next((i for i, c in enumerate(copies)
                  if QUOTE_RE.search(c.read_text(encoding="utf-8"))), 0)
        src, old = mutate(copies[k].read_text(encoding="utf-8"))
        copies[k].write_text(src, encoding="utf-8")
        got = check(copies)
    if len(got) == 1 and "stale, not found" in got[0] and "zzyzx" in got[0]:
        print(f"quotes.py selftest: PASS; the mutation of {old!r} is reported:\n  {got[0]}")
        return 0
    print("quotes.py selftest: FAIL; the mutated copy gave:\n" + "\n".join(got))
    return 1


def registry_files(args: list[str]) -> list[Path]:
    """The registry modules: `args`, or every GPUCore/**/*.lean (a module without a `Doc` or a
    quote adds nothing; a quote names a document of any of them)."""
    files = [Path(a) for a in args] if args else sorted(GPUCORE.rglob("*.lean"))
    if not files:
        raise SystemExit(f"quotes.py: no registry module under {GPUCORE}")
    return files


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("pin")
    p.add_argument("key")
    p.add_argument("file")
    p.add_argument("--format", choices=["html", "pdf", "md", "adoc"])
    f = sub.add_parser("find")
    f.add_argument("key")
    f.add_argument("phrase")
    c = sub.add_parser("check")
    c.add_argument("files", nargs="*")
    s = sub.add_parser("selftest")
    s.add_argument("files", nargs="*")
    a = ap.parse_args(argv)
    if a.cmd == "pin":
        path = Path(a.file)
        fmt = a.format or {".html": "html", ".htm": "html", ".pdf": "pdf", ".md": "md",
                           ".adoc": "adoc"}[path.suffix]
        print(f"{a.key} {pin(a.key, path, fmt)}")
        return 0
    if a.cmd == "find":
        text = (STORE / "texts" / f"{a.key}.txt").read_text(encoding="utf-8")
        ph = collapse(a.phrase)
        for m in re.finditer(re.escape(ph), text):
            print("...", text[max(0, m.start() - 300):m.end() + 300], "...\n")
        return 0
    if a.cmd == "check":
        files = registry_files(a.files)
        problems = check(files)
        docs, quotes = parse(files)
        print("\n".join(problems))
        print(f"quotes.py check: {len(docs)} document(s), {len(quotes)} quote(s), "
              f"{len(problems)} problem(s)")
        return 1 if problems else 0
    return selftest(registry_files(a.files))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
