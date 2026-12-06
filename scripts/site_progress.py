"""The Progress page: how far each GPU kernel function of the census has come, and what stops the rest.

Every function of roadmap/kernels/universe.tsv (the definitions Modular's source launches by name) gets one stage. A
kernel theorem (the last row of roadmap/kernels/proved.tsv) is the first. Otherwise its stage is the furthest one any
of its compiled specializations reaches in the breadth sweep (roadmap/kernels/sweep.tsv, joined by path, name and
line):

* the spec-free safety theorem is proved in Lean for that compiled file (a `safe` theorem of
  roadmap/llvm-ir/kinds.tsv whose program's file, in roadmap/llvm-ir/programs.tsv, has the row's sha256), though not
  at the launch its test makes;
* the sweep's checker accepts every block of it, the kernel's side of that theorem's premise, but no theorem is
  stated for it (the sweep evaluates the premise and proves nothing);
* the importer takes it and the checker stops; the importer refuses it; or no compiled kernel is credited to it.

The sweep's reason for that specialization says what stops it, and BLOCKERS sorts the reasons into the pieces of
general work that remove them. Called by scripts/site.py; everything is read from the repository when the site is
built.
"""
import re
from html import escape
from types import SimpleNamespace

from sweep_proc import arch_of

# (key, name, colour): the stages, furthest first.
STAGES = [
    ('thm', 'kernel theorem', '#1e9e57'),
    ('safe', "safety theorem in Lean; not checked at its test's launch", '#62bd7f'),
    ('blocks', 'the checker accepts its blocks; no theorem yet', '#b4e0bf'),
    ('check', 'imported; the checker stops', '#f0a03c'),
    ('import', 'the importer refuses an instruction', '#d6453d'),
    ('none', 'no compiled kernel credited to it', '#c9c6bd'),
]
COLOUR = {k: c for k, _, c in STAGES}

REACH_UNCOMPILED = re.compile(r'the files that reach it were not compiled \((\d+) of the (\d+) files that reach it: (.*)\)')


def amd_apple_reach(r) -> bool:
    """A row where none of the files that reach it were compiled, and each of those files is an AMD or Apple test by
    its path (the sweep compiles for NVIDIA GPUs only). The sweep lists at most three of them and ends a longer list
    with "; ...": then the others are not known, and the row is not one of these (it stays "not compiled")."""
    m = REACH_UNCOMPILED.fullmatch(r.w) if r.o == 'no test launches it' else None
    return bool(m) and m[1] == m[2] and not m[3].endswith('; ...') and all(
        arch_of(e.split(' through ')[0]) is None for e in m[3].split('; '))


# (key, stage, what stops it, what removes it, test on the row r: r.o its outcome, r.w its reason, r.safe whether
# Lean proves the safety theorem for its file, r.loop whether the reason is about a kernel with a loop).
# The first match wins.
BLOCKERS = [
    ('platform', 'none', 'Its tests are for AMD or Apple GPUs',
     'Compiling for AMD and Apple GPUs and importing their IR: the sweep compiles for NVIDIA GPUs only.',
     lambda r: 'AMD or Apple' in r.w or amd_apple_reach(r)),
    ('noemit', 'none', 'Its tests build, but emit no kernel of it',
     'A test, target or configuration that takes the branch that launches it: its tests build, and no kernel they '
     'emit is of it.',
     lambda r: 'emitted no specialization of it' in r.w),
    ('uncredited', 'none', 'Its tests compile, but no compiled kernel is credited to it',
     'Crediting each kernel a test emits to the function it comes from (two functions that match a name alike, or '
     'a name the sweep does not read, leave it credited to none).',
     lambda r: re.search(r'credit(ed|s) to no function', r.w)),
    ('ambig', 'none', 'Its tests launch another function of its name',
     'Telling the functions of one name apart at each launch.',
     lambda r: 'launch another function of that name' in r.w),
    ('nocompile', 'none', 'Its tests were not compiled or did not build',
     'A test or launch that the sweep compiles and that builds with the current Mojo.',
     lambda r: r.o == 'not compiled' or re.search(r'did not build|were not compiled', r.w)),
    ('notest', 'none', 'No test file the sweep compiles reaches it',
     'A compiled file of its own: a launch written for it.',
     lambda r: r.o == 'no test launches it'),
    ('unsurveyed', 'none', 'Not in the sweep',
     'A sweep row: the kernel list has it, and the last breadth sweep has none for it.',
     lambda r: False),    # the fallback of kernels() for a definition with no sweep row
    ('async', 'import', 'Mbarriers and asynchronous copies',
     'Mbarriers and the rest of the asynchronous-copy intrinsics (mbarrier.init, cp.async.mbarrier.arrive, '
     'cp.async.wait.all, from sm_80 on) in the importer and the GPU model.',
     lambda r: r.o == 'importer refusal' and re.search(r'mbarrier|cp\.async|tensormap|bulk', r.w)),
    ('cluster', 'import', 'Thread-block clusters',
     'Clusters (their special registers and distributed shared memory) in the GPU model.',
     lambda r: r.o == 'importer refusal' and 'cluster' in r.w),
    ('tensor', 'import', 'Tensor-core forms the model lacks',
     'Reading mma.sync written as inline PTX as the mma it is, here with FP8 (e4m3) inputs. The GPU model runs mma '
     'on f16 and bf16 inputs with an f32 accumulator; wgmma and tcgen05 are not modelled.',
     lambda r: r.o == 'importer refusal' and re.search(r'wgmma|\bmma\b|\.mma|tcgen05|ldmatrix', r.w)),
    ('atomic', 'import', 'Atomics and fences',
     'Atomic loads and stores and memory fences, which need more of the memory model than plain accesses.',
     lambda r: r.o == 'importer refusal' and re.search(r"'fence'|atomic", r.w)),
    ('warp', 'import', 'Warp votes, reductions and syncs',
     'Warp-level collectives (vote, redux, bar.warp.sync, elect) in the importer and the GPU model.',
     lambda r: r.o == 'importer refusal' and re.search(r'redux|vote|warp\.sync|elect\.sync|match\.', r.w)),
    ('asm', 'import', 'Other inline PTX',
     'Each inline asm string read as the PTX instruction it is.',
     lambda r: r.o == 'importer refusal' and 'inline asm' in r.w),
    ('instr', 'import', 'Other instructions and intrinsics',
     'A semantics for each one (rcp.approx, memset, fabs, vector reductions and the like).',
     lambda r: r.o == 'importer refusal'),
    ('loopsafe', 'safe', "The check at its test's launch, for a kernel with a loop",
     "Reading the launch its Modular test makes (today only loop-free kernels' launches are read), then a fuel and "
     "the walks checked at that launch.",
     lambda r: r.safe and r.loop and 'gives Kernel.Safe' in r.w),
    ('launch', 'safe', "The check at its test's launch",
     'Reading the launch its Modular test makes, and the per-launch check run there, fast enough for that launch.',
     lambda r: r.safe and 'gives Kernel.Safe' in r.w),
    ('stateloop', 'blocks', 'A safety theorem and a launch, for a kernel with a loop',
     'Stating the safety theorem with mojo_safe in walk mode (every block already passes), then reading the launch '
     'its test makes and checking the walks there.',
     lambda r: r.loop and 'gives Kernel.Safe' in r.w),
    ('state', 'blocks', "A safety theorem, then its test's launch",
     "Stating the safety theorem with mojo_safe on its compiled file (every block already passes), then the check at "
     "its test's launch.",
     lambda r: 'gives Kernel.Safe' in r.w),
    ('coll', 'check', 'Barriers and shuffles',
     'An automated safety theorem across barriers and warp shuffles (today every block passes, but the theorem '
     'that joins them takes per-lane runs as premises).',
     lambda r: 'every block passes' in r.w),
    ('call', 'check', 'Calls the checker cannot summarize yet',
     'Summaries for the functions and intrinsics a kernel calls, used at each call.',
     lambda r: 'outside the fragment: call' in r.w),
    ('param', 'check', 'Parameter types the checker does not take yet',
     'Parameters other than byval buffer structs, integers and pointers in the spec-free mode.',
     lambda r: 'is not a byval buffer struct' in r.w),
    ('form', 'check', 'Instruction forms the checker does not take yet',
     "The rest of the checker's fragment (some branches, selects on floats, pointer arithmetic on shared memory, "
     'volatile stores, atomics and others).',
     lambda r: r.o == 'automation failure'),
]
STAGE_OF = {k: s for k, s, *_ in BLOCKERS}
NAME_OF = {k: t for k, _, t, *_ in BLOCKERS}
RANK = {k: i for i, (k, *_) in enumerate(STAGES)}


def esc(s) -> str:
    return escape(str(s), quote=True)


def plural(n: int, word: str) -> str:
    return f'{n} {word}' + ('' if n == 1 else 's')


def _tsv(site, rel: str) -> tuple[list[str], list[list[str]], list[str]]:
    text = (site.root / rel).read_text().split('\n')
    head = [ln for ln in text if ln.startswith('#')]
    rows = [ln.split('\t') for ln in text if ln and not ln.startswith('#')]
    return rows[0], rows[1:], head


def blocker(r) -> str:
    return next(k for k, _, _, _, test in BLOCKERS if test(r))


def safe_digests(site) -> set[str]:
    """The sha256 of every compiled file that a `safe` theorem of roadmap/llvm-ir/kinds.tsv is about: a kinds row and a
    roadmap/llvm-ir/programs.tsv row joined on theorem, program and entry, since one theorem can have a kind at each of
    its programs and entries (scripts/L3Programs.lean, `kindRows`)."""
    key = ('theorem', 'program', 'entry')
    kh, krows, _ = _tsv(site, 'roadmap/llvm-ir/kinds.tsv')
    ph, prows, _ = _tsv(site, 'roadmap/llvm-ir/programs.tsv')
    safe = {tuple(d[k] for k in key) for d in (dict(zip(kh, r)) for r in krows) if d['kind'] == 'safe'}
    return {d['sha256'] for d in (dict(zip(ph, r)) for r in prows) if tuple(d[k] for k in key) in safe}


def kernels(site) -> dict:
    """Each function of the universe, with its area, source, stage and what stops it."""
    uh, urows, _ = _tsv(site, 'roadmap/kernels/universe.tsv')
    sh, srows, shead = _tsv(site, 'roadmap/kernels/sweep.tsv')
    I = {k: i for i, k in enumerate(sh)}
    _, prows, _ = _tsv(site, 'roadmap/kernels/proved.tsv')
    proved = set(prows[-1][1].split(';')) if prows else set()
    digests = safe_digests(site)
    best: dict[tuple[str, str, str], tuple[int, str, str]] = {}
    for row in srows:
        key = (row[I['path']], row[I['function']], row[I['line']])
        w = row[I['reason']]
        r = SimpleNamespace(o=row[I['outcome']], w=w, safe=row[I['sha256']] in digests,
                            loop='a loop at block' in w)
        b = blocker(r)
        cand = (RANK[STAGE_OF[b]], b, w)
        if key not in best or cand[0] < best[key][0]:
            best[key] = cand
    rev = next((m.group(1) for ln in shead for m in [re.search(r'modular/modular@([0-9a-f]{7,40})', ln)] if m), 'main')
    out = {}
    for row in urows:
        u = dict(zip(uh, row))
        key = (u['path'], u['name'], u['line'])
        if f'{u["path"]}:{u["name"]}' in proved:
            stage, b, why = 'thm', '', ''
        elif key in best:
            _, b, why = best[key]
            stage = STAGE_OF[b]
        else:
            stage, b, why = 'none', 'unsurveyed', 'not in the sweep'
        out[key] = dict(u, stage=stage, blocker=b, reason=why,
                        url=f'https://github.com/modular/modular/blob/{rev}/{u["path"]}#L{u["line"]}')
    return out


def counts(ks: dict) -> dict:
    c = {k: 0 for k, *_ in STAGES}
    for k in ks.values():
        c[k['stage']] += 1
    return c


def bar_svg(ks: dict, fig: str) -> str:
    """Figure: one bar, the functions by stage."""
    c = counts(ks)
    n = len(ks)
    W, h, top = 900, 34, 6
    x, out = 0.0, [f'<svg class="fig pg-bar" viewBox="0 0 {W} {top + h + 30}" role="img" aria-labelledby="{fig}-t">'
                   f'<title id="{fig}-t">Modular\'s GPU kernel functions launched by name, by how far they have come</title>']
    for k, name, col in STAGES:
        w = c[k] / n * W
        if not w:
            continue
        out.append(f'<g><title>{esc(name)}: {c[k]} of {n}</title><rect x="{x:.2f}" y="{top}" width="{w:.2f}" '
                   f'height="{h}" fill="{col}"/></g>')
        if w > 26:
            out.append(f'<text class="val" x="{x + w / 2:.1f}" y="{top + h / 2 + 5}" text-anchor="middle" '
                       f'fill="{"#ffffff" if k in ("thm", "import") else "#1f2023"}" font-size="14" '
                       f'font-weight="700">{c[k]}</text>')
        else:   # too narrow for its number: put it under the bar
            out.append(f'<text class="tick" x="{x + w / 2:.1f}" y="{top + h + 16}" text-anchor="middle" '
                       f'fill="#1f2023" font-size="13" font-weight="700">{c[k]}</text>')
        x += w
    out.append('</svg>')
    return ''.join(out)


def legend() -> str:
    return ('<p class="pg-legend">' + ''.join(f'<span><i style="background:{col}"></i>{esc(name)}</span>'
                                             for _, name, col in STAGES) + '</p>')


def map_svg(ks: dict, fig: str) -> str:
    """Figure: one square per function, grouped by area, coloured by stage."""
    per, cell, gap, label_w = 30, 15, 4, 150
    pitch = cell + gap
    areas: dict[str, list] = {}
    for k in ks.values():
        areas.setdefault(k['area'], []).append(k)
    order = sorted(areas, key=lambda a: -len(areas[a]))
    out, y = [], 4
    for a in order:
        fs = sorted(areas[a], key=lambda k: (RANK[k['stage']], k['path'], k['name']))
        c = counts({i: k for i, k in enumerate(fs)})
        out.append(f'<text class="band" x="{label_w - 12}" y="{y + 12}" text-anchor="end" fill="#1f2023" '
                   f'font-size="13">{esc(a)}</text><text class="tick" x="{label_w - 12}" y="{y + 26}" '
                   f'text-anchor="end" fill="#5d5f66" font-size="10.5">{c["thm"] + c["safe"]} of {len(fs)}</text>')
        for i, k in enumerate(fs):
            r, col = divmod(i, per)
            cx, cy = label_w + col * pitch, y + r * pitch
            tip = f'{k["name"]} ({k["path"]}:{k["line"]}): ' + next(n for s, n, _ in STAGES if s == k['stage'])
            if k['blocker']:
                t = NAME_OF[k['blocker']]
                tip += ('; next: ' if k['stage'] in ('safe', 'blocks') else '; stops at: ') + t[:1].lower() + t[1:]
            out.append(f'<a href="{esc(k["url"])}" class="sq"><title>{esc(tip)}</title><rect x="{cx}" y="{cy}" '
                       f'width="{cell}" height="{cell}" rx="3" fill="{COLOUR[k["stage"]]}"/></a>')
        y += max(1, -(-len(fs) // per)) * pitch + 12
    W = label_w + per * pitch
    return (f'<svg class="fig pg-map" viewBox="0 0 {W} {y}" role="group" aria-labelledby="{fig}-t">'
            f'<title id="{fig}-t">Modular\'s GPU kernel functions launched by name, one square each, by area</title>' +
            ''.join(out) + '</svg>')


def blocker_counts(ks: dict) -> dict:
    n = {b: 0 for b, *_ in BLOCKERS}
    for k in ks.values():
        if k['stage'] != 'thm':
            n[k['blocker']] += 1
    return n


def blockers_svg(ks: dict, fig: str) -> str:
    """Figure: what stops the functions that have no kernel theorem, one bar per piece of general work."""
    n = blocker_counts(ks)
    rows = [(b, s, t) for b, s, t, *_ in BLOCKERS if n[b]]
    rows.sort(key=lambda r: -n[r[0]])
    label_w, bar_w, pitch, h = 380, 440, 26, 18
    top = max(n.values()) or 1
    out = [f'<svg class="fig pg-block" viewBox="0 0 {label_w + bar_w + 50} {len(rows) * pitch + 6}" role="img" '
           f'aria-labelledby="{fig}-t"><title id="{fig}-t">What stops the kernel functions without a kernel '
           f'theorem</title>']
    for i, (b, s, t) in enumerate(rows):
        y = 4 + i * pitch
        w = n[b] / top * bar_w
        out.append(f'<g><title>{esc(t)}: {plural(n[b], "function")}</title>'
                   f'<text x="{label_w - 10}" y="{y + 13.5}" text-anchor="end" fill="#1f2023" font-size="13">{esc(t)}</text>'
                   f'<rect x="{label_w}" y="{y}" width="{w:.1f}" height="{h}" rx="3" fill="{COLOUR[s]}"/>'
                   f'<text class="tick" x="{label_w + w + 6:.1f}" y="{y + 13.5}" fill="#1f2023" font-size="12.5" '
                   f'font-weight="600">{n[b]}</text></g>')
    out.append('</svg>')
    return ''.join(out)


def work_table(ks: dict) -> str:
    n = blocker_counts(ks)
    rows = sorted((r for r in BLOCKERS if n[r[0]]), key=lambda r: -n[r[0]])
    body = ''.join(f'<tr><td><i class="dot" style="background:{COLOUR[s]}"></i>{esc(t)}</td>'
                   f'<td class="num">{n[b]}</td><td>{esc(fix)}</td></tr>' for b, s, t, fix, _ in rows)
    return ('<div class="table-wrap"><table class="pg-work"><thead><tr><th>What stops it</th><th class="num">'
            'Functions</th><th>What removes it</th></tr></thead><tbody>' + body + '</tbody></table></div>')


def summary_sentence(c: dict) -> str:
    """The stages past the importer and the checker, in one sentence, as every page says them."""
    return (f'{c["thm"]} have a kernel theorem, a Lean proof that the compiled kernel computes its spec. {c["safe"]} '
            f'more have the spec-free safety theorem in Lean (no undefined behaviour, no data race, the same memory '
            f'blocks whatever the schedule, at each address choice and oracle), which holds wherever a per-launch check '
            f"passes; that check hasn't been run at the launch their own test makes. For {c['blocks']} more, the "
            f"sweep's checker accepts every block of a compiled form, which is the kernel's side of that theorem's "
            f"premise, but the theorem isn't stated for them yet.")


def page(site) -> str:
    import site_coverage
    ks = kernels(site)
    c = counts(ks)
    n = len(ks)
    return f'''<h1>Progress</h1>
<p class="lede">How far each of the {n} GPU kernel functions that Modular's open-source code launches by name has
come, and what stops the rest.</p>
<p>{summary_sentence(c)} For the other {c["check"] + c["import"] + c["none"]}, the figures below say where they stop
and why. Kernels launched through a compiled handle, a conditional alias or the elementwise helper's closures are not
among the {n} (<a href="roadmap/kernels/coverage.html#how-this-is-counted">how they are counted</a>).</p>
<figure id="figure-1">
{bar_svg(ks, "pgbar")}
{legend()}
<figcaption><span class="fig">Figure 1.</span> The {n} functions by the furthest stage any compiled form of each one
reaches. Imported means the importer turns the compiled LLVM IR into a Lean program; the checker then tries to
prove it safe.</figcaption>
</figure>
<figure id="figure-2">
{map_svg(ks, "pgmap")}
<figcaption><span class="fig">Figure 2.</span> The same functions, one square each, grouped by the area of
Modular's source they are in, with the number that has a Lean theorem (a kernel theorem or the safety theorem)
under each area's name. Colours as in Figure 1. Hover a square for its function, its file and what stops it;
click it to open its source.</figcaption>
</figure>
<h2 id="whats-left">What's left</h2>
<p>Most of what stops a kernel is general: one piece of work removes it for every kernel that hits it. A kernel can
hit several; each is counted under the first one its furthest compiled form hits, so the bars say what to do next,
not everything that is missing.</p>
<figure id="figure-3">
{blockers_svg(ks, "pgblk")}
<figcaption><span class="fig">Figure 3.</span> What stops the functions without a kernel theorem, one bar per
piece of general work, coloured by stage as in Figure 1. From the breadth sweep of Modular's tests
(<code>roadmap/kernels/sweep.tsv</code>).</figcaption>
</figure>
{work_table(ks)}
<h2 id="over-time">Over time</h2>
<figure id="figure-4">
{site_coverage.progress_svg(site, "pgtime")}
<figcaption><span class="fig">Figure 4.</span> (a) Modular's kernel functions with a kernel theorem, by day,
each day counted by the rules of its own tables; (b) the <code>theorem</code> and <code>lemma</code> declarations
in the source at the last commit of each day, in the library and in the kernel and test programs. Hover a point
for its numbers. The rules got stricter on Nov 29: before, a theorem counted without a witness; since, only with
a witness the Lean kernel checked at a run that passes the address check. So the step from 4 to 3 on Nov 29 is
not a lost proof. The <a href="roadmap/index.html">roadmap</a> shows its cards day by day since Nov 22.</figcaption>
</figure>
<p>Want to move one of these? The <a href="docs/help-wanted.html">help-wanted page</a> lists small kernels
that are ready to try, and <a href="guide/index.html">How to contribute</a> says how.</p>'''


CSS = '''
/* The Progress page (scripts/site_progress.py) */
.pg-legend { display: flex; flex-wrap: wrap; gap: .3rem 1.1rem; margin: .5rem 0 0; font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; font-size: .82rem; color: var(--muted); }
.pg-legend i, .pg-work i.dot { display: inline-block; width: .8rem; height: .8rem; border-radius: 3px; margin-right: .35rem; vertical-align: -.1rem; }
svg.pg-map .sq rect { stroke: var(--bg); stroke-width: 1; }
svg.pg-map .sq:hover rect { stroke: var(--fg); stroke-width: 2; }
svg.pg-map .band { fill: var(--fg); }
svg.pg-map .tick, svg.pg-bar .tick { fill: var(--muted); }
svg.pg-block text { fill: var(--fg); }
table.pg-work td:first-child { min-width: 12rem; }
'''
