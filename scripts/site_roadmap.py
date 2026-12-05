"""The roadmap as a dependency graph that changes day by day, for the roadmap page and the home page.

Figure: every card of roadmap/status.yaml, green when it is done (its level is the top of its ladder: L4 for a kernel
card, L3 for a construct card) and red when it is not. Panel (a) draws the cards that depend on another card or that
another card depends on, in columns by depth, with an arrow from each card to the cards that need it. Panel (b) holds
the cards that have no dependencies either way. A row of days above the panels picks the day the colours show, from
roadmap/history.tsv (scripts/roadmap_history.py), and Play steps through the days. A second figure counts the done
cards day by day.

There is no JavaScript: the days are radio buttons, and the stylesheet (css(), which reads the same files) colours
the cards for the checked one. Each card is also drawn in its current colour, so a reader without CSS sees today; its
tooltip gives the level and status the history records from each day either changes. The graph draws today's cards,
and each day's count is of the cards that day's history records, those deleted since among them.
"""
import datetime
import os
import re
import subprocess
from html import escape

import roadmap_history

GREEN, RED = '#1e9e57', '#d6453d'
AREA_ORDER = ['floats', 'gpu-model', 'layout', 'std-math', 'llvm-ir', 'kernels']
AREA_SHORT = {'gpu-model': 'GPU model', 'std-math': 'std.math', 'llvm-ir': 'LLVM IR', 'layout': 'Layout',
              'floats': 'Floats', 'kernels': 'Kernels'}


def esc(s) -> str:
    return escape(str(s), quote=True)


def timeline(root, areas):
    """The days the figure can show, every current card's state on each (0 not there yet, 1 not done, 2 done) and
    the history: for each day, every card it records with its level and done.

    The days are those of roadmap/history.tsv and every day after its last one up to the tree's own commit date (so
    the figure gains a day each day the site is built, whether or not a card changed): such a day carries the
    history's last state, and the tree's status.yaml is the state on the last day."""
    hist = roadmap_history.read(root / 'roadmap' / 'history.tsv')
    days = sorted(hist)
    now = {f'{a["id"]}/{c["id"]}': (str(c.get('level', 'L0')), int(roadmap_history.done(c)))
           for a in areas for c in a['cards']}
    head = head_date(root)
    if not days:
        days, hist = [head], {head: now}
    d = datetime.date.fromisoformat(days[-1])
    while d.isoformat() < head:
        d += datetime.timedelta(days=1)
        hist[d.isoformat()] = hist[days[-1]]
        days.append(d.isoformat())
    hist[days[-1]] = now
    state = {k: [0 if k not in hist[d] else 2 if hist[d][k][1] else 1 for d in days] for k in now}
    return days, state, hist


def head_date(root) -> str:
    """The commit date (UTC) of the tree the site is built from, which a shallow checkout has too."""
    r = subprocess.run(['git', '-C', str(root), 'log', '-1', '--format=%cd', '--date=format-local:%Y-%m-%d'],
                       capture_output=True, text=True, env={**os.environ, 'TZ': 'UTC'})
    out = r.stdout.strip()
    if r.returncode or not re.fullmatch(r'\d{4}-\d\d-\d\d', out):
        raise SystemExit(f'site_roadmap: no commit date for {root}: {r.stderr.strip()}')
    return out


def day_counts(days, hist) -> tuple[list[int], list[int]]:
    """(done, total) on each day: the cards that day's history records, those deleted since among them."""
    return ([sum(dn for _, dn in hist[d].values()) for d in days], [len(hist[d]) for d in days])


def day_label(d: str) -> str:
    t = datetime.date.fromisoformat(d)
    return f'{t.strftime("%b")} {t.day}'


def text_w(s: str, size: float = 11.5) -> float:
    """A width for `s` in the figure's bold sans serif at `size` px, enough for its widest common font (bold
    DejaVu Sans, the fallback on many Linux systems)."""
    narrow = sum(s.count(ch) for ch in 'ijlrt.-_:/ ')
    return (len(s) - narrow) * size * 0.64 + narrow * size * 0.38


def _cards(areas):
    cards, order = {}, []
    for a in sorted(areas, key=lambda a: AREA_ORDER.index(a['id']) if a['id'] in AREA_ORDER else 99):
        for c in a['cards']:
            k = f'{a["id"]}/{c["id"]}'
            cards[k] = dict(c, area=a['id'], key=k)
            order.append(k)
    return cards, order


def layout(areas):
    """Panel (a): positions for the linked cards, in columns by the length of their longest chain of dependencies,
    each column grouped by area and ordered to keep arrows short. Panel (b): the other cards, by area."""
    cards, order = _cards(areas)
    deps = {k: [d for d in c.get('depends', []) if d in cards] for k, c in cards.items()}
    users = {k: [] for k in cards}
    for k, ds in deps.items():
        for d in ds:
            users[d].append(k)
    linked = [k for k in order if deps[k] or users[k]]
    loose = [k for k in order if not deps[k] and not users[k]]
    rank: dict[str, int] = {}

    def depth(k, seen=()):
        if k not in rank:
            rank[k] = 1 + max((depth(d, seen + (k,)) for d in deps[k] if d not in seen), default=-1)
        return rank[k]
    for k in linked:
        depth(k)
    ncol = 1 + max((rank[k] for k in linked), default=0)
    for k in linked:   # the kernels are what everything is for: they all go in the last column
        if cards[k]['area'] == 'kernels':
            rank[k] = ncol - 1
    if any(rank[k] == ncol - 1 and cards[k]['area'] != 'kernels' for k in linked):
        ncol += 1
        for k in linked:
            if cards[k]['area'] == 'kernels':
                rank[k] = ncol - 1
    cols = [[k for k in linked if rank[k] == r] for r in range(ncol)]
    area_ix = {a: i for i, a in enumerate(AREA_ORDER)}
    pos = {k: i for col in cols for i, k in enumerate(col)}
    for _ in range(6):   # barycentre sweeps, right then left, inside each area group
        for r in list(range(1, ncol)) + list(range(ncol - 2, -1, -1)):
            def bary(k):
                nb = [pos[d] for d in deps[k] if rank[d] < r] + [pos[u] for u in users[k] if rank[u] > r]
                return sum(nb) / len(nb) if nb else pos[k]
            cols[r].sort(key=lambda k: (area_ix.get(cards[k]['area'], 99), bary(k), k))
            for i, k in enumerate(cols[r]):
                pos[k] = i
    return cards, deps, cols, loose


def graph_figure(site, prefix: str, fig: str) -> str:
    """The figure: the day picker and the two panels. `prefix` turns a card's page path into a link from the page
    the figure is on; `fig` names the radio group, so two figures could share a page."""
    days, state, hist = timeline(site.root, site.areas)
    cards, deps, cols, loose = layout(site.areas)
    n = len(days)
    pitch, h, gap_x, head = 30, 22, 74, 22
    colw = [max([text_w(k.split('/')[1]) + 22 for k in col] + [60]) for col in cols]
    xs = [0.0]
    for w in colw[:-1]:
        xs.append(xs[-1] + w + gap_x)
    place = {}
    col_h = []
    for r, col in enumerate(cols):
        y, last = 6.0, None
        for k in col:
            a = cards[k]['area']
            if a != last:
                y += head if last is None else head + 12
                last = a
            place[k] = (xs[r], y, colw[r])
            y += pitch
        col_h.append(y)
    W = xs[-1] + colw[-1] + 4
    H = max(col_h) + 4
    idx = {k: i for i, k in enumerate(cards)}

    def classes(k):
        st = state[k]
        return ' '.join([f'n{idx[k]}'] + [f'x{j}' for j, s in enumerate(st) if s] +
                        [f'd{j}' for j, s in enumerate(st) if s == 2] + [f'p{pattern_id(st)}'])

    def node(k, x, y, w):
        c = cards[k]
        size = min(11.5, 11.5 * (w - 16) / max(text_w(c['id']), 1))
        now = state[k][-1]
        fill = GREEN if now == 2 else RED
        recs = [(d, hist[d][k]) for d in days if k in hist[d]]
        steps = [f'{day_label(d)}: {lv}, {"done" if dn else "not done"}'
                 for i, (d, (lv, dn)) in enumerate(recs) if i == 0 or recs[i - 1][1] != (lv, dn)]
        tip = (f'{c["title"]} ({AREA_SHORT.get(c["area"], c["area"])}): ' + '; '.join(steps)
               + ('' if now == 2 else f'; next: {c.get("next", "")}'))
        return (f'<a href="{prefix}{c["area"]}/{c["id"]}.html" class="nd {classes(k)}"><title>{esc(tip)}</title>'
                f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h}" rx="{h / 2}" fill="{fill}"/>'
                f'<text x="{x + w / 2:.1f}" y="{y + 15.2:.1f}" text-anchor="middle" fill="#ffffff" font-size="{size:.1f}" '
                f'font-weight="600">{esc(c["id"])}</text></a>')

    out = []
    # group labels: the area name above each run of cards of one area in a column
    for r, col in enumerate(cols):
        last = None
        for k in col:
            a = cards[k]['area']
            if a != last:
                x, y, w = place[k]
                out.append(f'<text class="grp" x="{x + 2:.1f}" y="{y - 6:.1f}" fill="#5d5f66" font-size="11" '
                           f'font-weight="600">{esc(AREA_SHORT.get(a, a).upper())}</text>')
                last = a
    edges = []
    for k, ds in deps.items():
        for d in ds:
            if k not in place or d not in place:
                continue
            x1, y1, w1 = place[d]
            x2, y2, _ = place[k]
            x1, y1, y2 = x1 + w1, y1 + h / 2, y2 + h / 2
            mid = (x2 - x1) * 0.5
            edges.append(f'<path class="e f{idx[d]} t{idx[k]}" d="M{x1:.1f},{y1:.1f} C{x1 + mid:.1f},{y1:.1f} '
                         f'{x2 - mid:.1f},{y2:.1f} {x2 - 4:.1f},{y2:.1f}" fill="none" stroke="#9a9890" '
                         f'stroke-width="1.2" marker-end="url(#{fig}-arr)"/>')
    nodes = [node(k, *place[k]) for col in cols for k in col]
    panel_a = (f'<svg class="fig rmap" viewBox="0 0 {W:.0f} {H:.0f}" role="group" aria-labelledby="{fig}-a">'
               f'<title id="{fig}-a">The roadmap cards that depend on each other</title>'
               f'<defs><marker id="{fig}-arr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" '
               'orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#9a9890"/></marker></defs>' +
               ''.join(edges) + ''.join(out) + ''.join(nodes) + '</svg>')
    # panel (b): the cards with no dependencies either way, in rows, by area
    per = 5
    bw = (W - 10 * (per - 1)) / per
    out_b, y, last, i = [], 0.0, None, 0
    for k in loose:
        a = cards[k]['area']
        if a != last:
            if last is not None:
                y += pitch + 8
            out_b.append(f'<text class="grp" x="2" y="{y + 14:.1f}" fill="#5d5f66" font-size="11" '
                         f'font-weight="600">{esc(AREA_SHORT.get(a, a).upper())}</text>')
            y += head
            last, i = a, 0
        r, cpos = divmod(i, per)
        if cpos == 0 and r:
            y += pitch
        out_b.append(node(k, cpos * (bw + 10), y, bw))
        i += 1
    Hb = y + h + 4
    Wb = W
    panel_b = (f'<svg class="fig rmap" viewBox="0 0 {max(Wb, 1):.0f} {Hb:.0f}" role="group" aria-labelledby="{fig}-b">'
               f'<title id="{fig}-b">The roadmap cards with no dependencies</title>' + ''.join(out_b) + '</svg>')
    done, total = day_counts(days, hist)
    radios = ''.join(f'<input type="radio" name="{fig}" id="{fig}-{j}" class="rd{j}"' +
                     (' checked' if j == n - 1 else '') + '>' for j in range(n))
    chips = ''.join(f'<label for="{fig}-{j}" class="day dl{j}">{esc(day_label(d))}</label>' for j, d in enumerate(days))
    counts = ''.join(f'<span class="c c{j}"><b>{done[j]}</b> of {total[j]} cards done</span>' for j in range(n))
    return (f'<div class="rm">{radios}<input type="checkbox" id="{fig}-play" class="play-box">'
            f'<div class="rm-bar"><span class="rm-days">{chips}</span>'
            f'<label for="{fig}-play" class="play"><span class="go">Play \u25B6</span><span class="halt">Stop \u25A0</span></label><span class="rm-count">{counts}</span></div>'
            f'<div class="rm-figs"><p class="panel">(a) Cards linked by dependencies</p>{panel_a}'
            f'<p class="panel">(b) Cards with no dependencies</p>{panel_b}</div></div>')


_PATTERNS: dict[tuple, int] = {}


def pattern_id(st) -> int:
    return _PATTERNS.setdefault(tuple(st), len(_PATTERNS))


def history_svg(site, fig: str) -> str:
    """Done and not-done cards on each day, as stacked bars, the done count on each bar."""
    days, _, hist = timeline(site.root, site.areas)
    n = len(days)
    done, total = day_counts(days, hist)
    left, top, ph, bw, step = 40, 14, 170, 30, 44
    W, H = left + n * step + 10, top + ph + 44
    ymax = max(total + [1])
    ymax = ((ymax + 24) // 25) * 25
    sy = lambda v: top + ph - v / ymax * ph
    out = [f'<svg class="fig rmhist" viewBox="0 0 {W} {H}" role="img" aria-labelledby="{fig}-t">'
           f'<title id="{fig}-t">Roadmap cards done on each day</title>']
    for v in range(0, ymax + 1, 25):
        out.append(f'<line x1="{left - 4}" x2="{W - 6}" y1="{sy(v):.1f}" y2="{sy(v):.1f}" stroke="#dcdad3" '
                   f'stroke-width="1"/><text class="tick" x="{left - 8}" y="{sy(v) + 4:.1f}" text-anchor="end" '
                   f'fill="#5d5f66" font-size="11">{v}</text>')
    for j, d in enumerate(days):
        x = left + j * step + (step - bw) / 2
        out.append(f'<g><title>{esc(day_label(d))}: {done[j]} of {total[j]} cards done</title>'
                   f'<rect x="{x:.1f}" y="{sy(total[j]):.1f}" width="{bw}" height="{sy(done[j]) - sy(total[j]):.1f}" '
                   f'fill="{RED}"/><rect x="{x:.1f}" y="{sy(done[j]):.1f}" width="{bw}" '
                   f'height="{sy(0) - sy(done[j]):.1f}" fill="{GREEN}"/>'
                   f'<text class="val" x="{x + bw / 2:.1f}" y="{sy(done[j]) - 4 if done[j] < 8 else sy(done[j]) + 13:.1f}" '
                   f'text-anchor="middle" fill="{"#1f2023" if done[j] < 8 else "#ffffff"}" font-size="11" '
                   f'font-weight="600">{done[j]}</text></g>')
        if j % 2 == 0 or j == n - 1:
            out.append(f'<text class="tick" x="{x + bw / 2:.1f}" y="{top + ph + 16}" text-anchor="middle" '
                       f'fill="#5d5f66" font-size="11">{esc(day_label(d))}</text>')
    ly = top + ph + 34
    out.append(f'<rect x="{left}" y="{ly - 9}" width="11" height="11" fill="{GREEN}"/>'
               f'<text class="tick" x="{left + 16}" y="{ly}" fill="#5d5f66" font-size="11">done</text>'
               f'<rect x="{left + 64}" y="{ly - 9}" width="11" height="11" fill="{RED}"/>'
               f'<text class="tick" x="{left + 80}" y="{ly}" fill="#5d5f66" font-size="11">not done</text>')
    out.append('</svg>')
    return ''.join(out)


def css(root, areas) -> str:
    """The rules that colour the graph for the checked day and run Play, for as many days as the history has."""
    days, state, _ = timeline(root, areas)
    n = len(days)
    pats = {}
    for st in state.values():
        pats[tuple(st)] = pattern_id(st)
    rules, delays = [STATIC], []
    for j in range(n):
        rules.append(f'.rm > input.rd{j}:checked ~ .rm-figs .nd rect {{ fill: {RED}; }}\n'
                     f'.rm > input.rd{j}:checked ~ .rm-figs .nd.d{j} rect {{ fill: {GREEN}; }}\n'
                     f'.rm > input.rd{j}:checked ~ input.play-box:not(:checked) ~ .rm-figs .nd:not(.x{j}) {{ opacity: .12; }}\n'
                     f'.rm > input.rd{j}:checked ~ .rm-bar .dl{j} {{ background: var(--fg); color: var(--bg); border-color: var(--fg); }}\n'
                     f'.rm > input.rd{j}:checked ~ .rm-bar .c{j} {{ visibility: visible; }}')
        delays.append(f'.rm > input.play-box:checked ~ .rm-bar .dl{j}, .rm > input.play-box:checked ~ .rm-bar .c{j} '
                      f'{{ animation-delay: {j - n}s; }}')
    _, deps, cols, _ = layout(areas)
    ix = {k: i for i, k in enumerate(_cards(areas)[0])}
    linked = [k for col in cols for k in col]
    rules.append('\n'.join(f'svg.rmap:has(.n{ix[k]}:hover) .e.f{ix[k]}, svg.rmap:has(.n{ix[k]}:hover) .e.t{ix[k]} '
                           f'{{ opacity: 1; stroke: var(--fg); stroke-width: 2; }}' for k in linked))
    slot = 100 / n
    for st, p in sorted(pats.items(), key=lambda x: x[1]):
        # the fill on the pill (its own fill attribute would beat an inherited one), the fade on the whole card, so
        # its label fades with it and the animation overrides the picked day's static fade
        fills, fades, prev = [], [], None
        for j, s in enumerate(st):
            if s != prev:
                fills.append(f'{j * slot:.4f}% {{ fill: {GREEN if s == 2 else RED}; }}')
                fades.append(f'{j * slot:.4f}% {{ opacity: {1 if s else .12}; }}')
                prev = s
        fills.append(f'100% {{ fill: {GREEN if st[-1] == 2 else RED}; }}')
        fades.append(f'100% {{ opacity: {1 if st[-1] else .12}; }}')
        rules.append(f'@keyframes rm-p{p} {{ {" ".join(fills)} }}\n@keyframes rm-o{p} {{ {" ".join(fades)} }}\n'
                     f'.rm > input.play-box:checked ~ .rm-figs .nd.p{p} rect {{ animation: rm-p{p} {n}s step-end infinite; }}\n'
                     f'.rm > input.play-box:checked ~ .rm-figs .nd.p{p} {{ animation: rm-o{p} {n}s step-end infinite; }}')
    rules.append(f'@keyframes rm-on {{ 0% {{ visibility: visible; }} {slot:.4f}% {{ visibility: hidden; }} 100% {{ visibility: hidden; }} }}\n'
                 f'@keyframes rm-hl {{ 0% {{ background: var(--fg); color: var(--bg); border-color: var(--fg); }} '
                 f'{slot:.4f}% {{ background: transparent; color: var(--fg); border-color: var(--rule); }} '
                 f'100% {{ background: transparent; color: var(--fg); border-color: var(--rule); }} }}\n'
                 f'.rm > input.play-box:checked ~ .rm-bar .c {{ animation: rm-on {n}s step-end infinite; }}\n'
                 f'.rm > input.play-box:checked ~ .rm-bar .day {{ animation: rm-hl {n}s step-end infinite; }}')
    rules += delays   # after the shorthands, which set the delay too: at equal specificity the later rule wins
    return '\n'.join(rules) + '\n'


STATIC = '''
/* The roadmap graph (scripts/site_roadmap.py) */
.rm { position: relative; }
.rm > input { position: absolute; opacity: 0; width: 1px; height: 1px; margin: 0; }
.rm-bar { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem 1rem; margin: .4rem 0 .8rem;
  font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; font-size: .82rem; }
.rm-days { display: flex; flex-wrap: wrap; gap: .3rem; }
.rm-bar .day { padding: .12rem .5rem; border: 1px solid var(--rule); border-radius: 999px; cursor: pointer; white-space: nowrap; color: var(--fg); }
.rm-bar .day:hover { border-color: var(--link); }
.rm > input[type="radio"]:focus-visible ~ .rm-bar .rm-days { outline: 2px solid var(--link); outline-offset: 3px; border-radius: 6px; }
.rm > input.play-box:focus-visible ~ .rm-bar .play { outline: 2px solid var(--link); outline-offset: 2px; }
.rm-bar .play { padding: .12rem .7rem; border: 1px solid var(--link); color: var(--link); border-radius: 999px; cursor: pointer; font-weight: 600; }
.rm-bar .play .halt, .rm > input.play-box:checked ~ .rm-bar .play .go { display: none; }
.rm > input.play-box:checked ~ .rm-bar .play .halt { display: inline; }
.rm-count { display: inline-grid; font-size: .95rem; }
.rm-count .c { grid-area: 1 / 1; visibility: hidden; white-space: nowrap; }
.rm-count .c b { font-size: 1.1rem; }
.rm-figs { overflow-x: auto; }
.rm-figs .panel { font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; font-size: .85rem; font-weight: 600; margin: .6rem 0 .3rem; }
svg.rmap { min-width: 40rem; }
svg.rmap .nd rect { transition: fill .25s; }
svg.rmap .nd:hover rect { stroke: var(--fg); stroke-width: 2; }
svg.rmap .grp { fill: var(--muted); letter-spacing: .04em; }
svg.rmap .e { stroke: var(--muted); opacity: .32; transition: opacity .15s; }
svg.rmap:has(.nd:hover) .e { opacity: .12; }
svg.rmhist .tick { fill: var(--muted); }
svg.rmhist line { stroke: var(--rule); }
@media (prefers-reduced-motion: reduce) { .rm-bar .play { display: none; } svg.rmap .nd rect { transition: none; } }
'''
