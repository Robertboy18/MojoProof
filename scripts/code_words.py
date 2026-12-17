#!/usr/bin/env python3
"""code_words.py DIR...: fail when the Lean code of a directory (its text outside comments and string
literals) uses `sorry`, `admit`, `native_decide`, `implemented_by` or `extern`, or declares an `axiom`.
The gate's plain grep over MojoProof/ reads prose too; GPUCore's docstrings discuss these words (its lint
rejects them), so its library is checked here on the code alone. Prints each hit as file:line: word."""
import re
import sys
from pathlib import Path

WORD = re.compile(r"\b(sorry|admit|native_decide|implemented_by|extern)\b")
AXIOM = re.compile(r"^\s*(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|noncomputable|unsafe|partial)\s+)*axiom\b")


def code(text: str) -> str:
    """The text with comments (`--` lines, nested `/- -/` blocks) and string literals blanked; newlines kept."""
    out, i, n, depth = [], 0, len(text), 0
    while i < n:
        c = text[i]
        if depth:
            if text.startswith("/-", i):
                depth += 1; out.append("  "); i += 2
            elif text.startswith("-/", i):
                depth -= 1; out.append("  "); i += 2
            else:
                out.append("\n" if c == "\n" else " "); i += 1
        elif text.startswith("/-", i):
            depth = 1; out.append("  "); i += 2
        elif text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i)); i = j
        elif c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            out.append(" " * (min(j, n - 1) - i + 1)); i = j + 1
        elif c == "'" and i + 2 < n and (text[i + 2] == "'" or text[i + 1] == "\\"):
            j = text.find("'", i + 2 if text[i + 1] == "\\" else i + 1)   # a character literal
            j = n - 1 if j < 0 else j
            out.append(" " * (j - i + 1)); i = j + 1
        else:
            out.append(c); i += 1
    return "".join(out)


def main(dirs: list[str]) -> int:
    hits = 0
    for d in dirs:
        for f in sorted(Path(d).rglob("*.lean")):
            for k, line in enumerate(code(f.read_text(encoding="utf-8")).splitlines(), 1):
                for m in WORD.finditer(line):
                    print(f"{f}:{k}: {m.group(1)}"); hits += 1
                if AXIOM.match(line):
                    print(f"{f}:{k}: axiom"); hits += 1
    print(f"{hits} hits")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
