#!/usr/bin/env python3
"""roadmap_history.py: every roadmap card's level on every day, from the git history of roadmap/status.yaml.

  python3 scripts/roadmap_history.py          write roadmap/history.tsv
  python3 scripts/roadmap_history.py --check  exit 1 if roadmap/history.tsv differs from what it would write

For each day (UTC) from the first commit of roadmap/status.yaml to its last, the file holds the status.yaml of the
last commit on or before the end of that day, one row per card: its level, and whether it is done (its level is the
top of its ladder: L4 for a kernel card, L3 for a construct card; a past status.yaml says so in its `next`, "top level"). The site draws the roadmap's history from this file,
since the site is built from a checkout without history. Run it after each commit that changes status.yaml.
"""
import argparse
import datetime
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / 'roadmap' / 'history.tsv'
SRC = 'roadmap/status.yaml'


def parse_status(text: str) -> list[dict]:
    """A roadmap/status.yaml, as scripts/roadmap_status.py writes it: the areas, each with its cards."""
    def value(v: str):
        v = v.strip()
        if v.startswith('"'):
            return re.sub(r'\\(.)', r'\1', v[1:-1])
        if v.startswith('['):
            return [x.strip() for x in v[1:-1].split(',') if x.strip()]
        if v.startswith('{'):   # counts, or quoted texts that may hold commas
            return {k: value(x) for k, x in
                    re.findall(r'(\w+):\s*("(?:[^"\\]|\\.)*"|[^,}]+)', v[1:-1])}
        return int(v) if v.isdigit() else v

    areas: list[dict] = []
    for line in text.split('\n'):
        m = re.match(r'^( *)(- )?([a-z_]+):(.*)$', line)
        if not m or m.group(3) == 'areas':
            continue
        ind, dash, key, v = len(m.group(1)), m.group(2), m.group(3), m.group(4)
        if ind == 2 and dash:
            areas.append({'cards': []})
        elif ind == 6 and dash:
            areas[-1]['cards'].append({})
        if key == 'cards' and ind == 4:
            continue
        (areas[-1] if ind < 6 else areas[-1]['cards'][-1])[key] = value(v)
    return areas


TOP = {'kernel': 'L4', 'construct': 'L3'}


def done(card: dict) -> bool:
    if 'next' in card:
        return card['next'] == 'top level'
    return card.get('level') == TOP.get(card.get('kind'))


def rows_of(areas: list[dict]) -> list[tuple[str, str, int]]:
    return sorted((f'{a["id"]}/{c["id"]}', str(c.get('level', 'L0')), int(done(c)))
                  for a in areas for c in a['cards'])


def git(*args: str) -> str:
    return subprocess.run(['git', '-C', str(ROOT), *args], check=True, capture_output=True, text=True).stdout


def history() -> str:
    commits = []   # (time, sha), oldest first
    for line in git('log', '--reverse', '--format=%H %ct', '--', SRC).split('\n'):
        if line.strip():
            sha, t = line.split()
            commits.append((int(t), sha))
    if not commits:
        raise SystemExit(f'roadmap_history: {SRC} has no history')
    day = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).date()
    first, last = day(commits[0][0]), day(commits[-1][0])
    out = ['# Written by scripts/roadmap_history.py from the git history of roadmap/status.yaml. Do not edit.',
           '# One row per card per day (UTC): its level and done (1 when its next level is "top level") in the',
           '# status.yaml of the last commit on or before the end of that day.',
           'date\tcard\tlevel\tdone']
    i, d, text = 0, first, None
    while d <= last:
        while i < len(commits) and day(commits[i][0]) <= d:
            text = git('show', f'{commits[i][1]}:{SRC}')
            i += 1
        for card, level, ok in rows_of(parse_status(text)):
            out.append(f'{d.isoformat()}\t{card}\t{level}\t{ok}')
        d += datetime.timedelta(days=1)
    return '\n'.join(out) + '\n'


def read(path: pathlib.Path = OUT) -> dict[str, dict[str, tuple[str, int]]]:
    """roadmap/history.tsv: day -> card -> (level, done)."""
    days: dict[str, dict[str, tuple[str, int]]] = {}
    if not path.is_file():
        return days
    for line in path.read_text().split('\n'):
        if not line or line.startswith('#') or line.startswith('date\t'):
            continue
        d, card, level, ok = line.split('\t')
        days.setdefault(d, {})[card] = (level, int(ok))
    return days


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--check', action='store_true')
    args = ap.parse_args(argv)
    text = history()
    if args.check:
        if not OUT.is_file() or OUT.read_text() != text:
            print(f'roadmap_history: {OUT.relative_to(ROOT)} is out of date; run scripts/roadmap_history.py')
            return 1
        return 0
    OUT.write_text(text)
    print(f'roadmap_history: wrote {OUT.relative_to(ROOT)} ({text.count(chr(10)) - 4} rows)')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
