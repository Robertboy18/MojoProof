#!/usr/bin/env python3
"""The sweep's ML step: for every row of a searched table proved Safe at one launch whose kernel is
a row reduction, the Sound theorem file of scripts/sweep_sound.py (imported, not copied) and one
more theorem against TorchLean's op over the reals with FloatLib's error bound, and its check.

  sweep_ml.py <every.tsv> <kept-dir> <theorems-dir> <out-dir> [--workers N] [--only SHA]
              [--table NAME] [--row-timeout S]

takes the same arguments as sweep_sound.py and the rows whose outcome is `proved` and whose
family (`sweep_sound.family`) is a row reduction:

* `partials` (blockwise_scaled_fp8_nvidia_partials_reduce at float32 and bfloat16: the `K` float32
  partials of each column added in row order, the sum narrowed to the stored type): after
  sweep_sound.py's `sound_<kernel>`, `torch_<kernel>` and `input_<kernel>`, the file states
  `ml_<kernel>`, `Kernel.Sound` at the same launch, arguments, memory, choice and oracle for
  `torch_<kernel>`'s relation and, for every source tensor `x` held there, at every coordinate
  `c` where TorchLean's word sum `Tensor.reduceOuterAxis Tensor.sum x` is finite, its real value
  within `((1 + u) ^ K - 1) · Σ_k |x k c|` of TorchLean's real sum
  `Tensor.reduceOuterAxis Tensor.sum (Tensor.map Model.toReal x)` at `c` (u = 2^-24, binary32's
  unit roundoff), by `Kernel.Sound.imp` at `MojoProof.Float.outer_sum_error`
  (MojoProof/Kernels/SpecReduce.lean). For a bfloat16 row the destination holds the narrowing
  of that sum (`torch_<kernel>`'s map); the bound is the sum's, before the narrowing.

No other family is a row reduction yet: the kernels named reduce/softmax/norm whose rows are Safe
at one launch are `naive_reduce` (an elementwise `a[i] += b[i]`, sweep_sound.py's `elem`),
`mha_splitk_reduce_float32` and `softmax_kernel_float32` (no family in sweep_sound.py), and the
rms_norm/group_norm rows (no family). A row of another family is not in the table.

Writes <out-dir>/<sha256>.lean per row, the table <out-dir>/<NAME> (default ml.tsv; sweep_sound's
columns) and per-family counts on stdout. A row is proved when `ml_<kernel>`, the file's last
theorem, checks. What a proved row says is sweep_sound.py's (one launch, not every launch) plus
the bound, which is for every source tensor held at that launch's memory. Run it as a data job
(flock, scope, taskset, nice), not inside a build.
"""
import argparse
import concurrent.futures as cf
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sweep_sound as ss  # noqa: E402

FAMILIES = ('partials',)

R = 'Tensor.reduceOuterAxis (fun y => Tensor.sum y)'


def ml_text(row, text):
    """The `ml_<kernel>` theorem appended to a partials row's Sound file `text`: (file text, name),
    or (None, reason)."""
    k = re.sub(r'\W', '_', row['kernel'])
    tname, name = f'torch_{k}', f'ml_{k}'
    m = re.search(rf'^theorem {tname} :\n(.*?) :=\n  sound_', text, re.M | re.S)
    if m is None:
        return None, f'no {tname} statement in the Sound file'
    st = m.group(1)
    g = re.search(r'∀ x : Tensor \(Model FloatTy\.float\.fmt\) \[(\d+), \d+\],', st)
    tail = r'\(Tensor\.map (?:\(fun s => .*\)|id) \(' + re.escape(R) + r' x\)\) bs\)$'
    if g is None or re.search(tail, st, re.S) is None:
        return None, 'the torch relation is not the partials sum over the outer axis'
    K = g.group(1)
    bound = (f' ∧\n      ∀ c, (({R} x) c).isFinite = true →\n'
             f'        |(({R} x) c).toReal -\n'
             f'            ({R} (Tensor.map Model.toReal x)) c| ≤\n'
             f'          ((1 + Model.unitRoundoffAt FloatTy.float.fmt) ^ {K} - 1) *\n'
             f'            ({R} (Tensor.map (fun a => |Model.toReal a|) x)) c)')
    st = st[:-1] + bound
    body = (f'\n/-- `@{row["kernel"]}` is sound at this launch for `{tname}`\'s relation and, at every\n'
            f'source tensor `x` held there, TorchLean\'s word sum of `x` over the outer axis (its {K}\n'
            f'partials added in row order, before the narrowing of `{tname}`\'s map) is within\n'
            f'`((1 + u) ^ {K} - 1) · Σ_k |x k c|` of TorchLean\'s real sum at every finite entry `c`\n'
            f'(`MojoProof.Float.outer_sum_error`, MojoProof/Kernels/SpecReduce.lean). -/\n'
            f'theorem {name} :\n{st} :=\n'
            f'  Kernel.Sound.imp {tname} fun _ h x hx =>\n'
            f'    ⟨h x hx, fun c => MojoProof.Float.outer_sum_error rfl x c⟩\n\n'
            f'/-- info: \'{name}\' depends on axioms: {ss.AXIOMS} -/\n'
            f'#guard_msgs (whitespace := lax) in\n#print axioms {name}\n')
    i = text.index('\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n')
    done = text[i:].replace(f'input_{k}', name)
    imp = 'import MojoProof.Kernels.SpecTorch\n'
    head = text[:i].replace(imp, imp + 'import MojoProof.Kernels.SpecReduce\n', 1)
    return head + body + done, name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('every')
    ap.add_argument('kept')
    ap.add_argument('theorems')
    ap.add_argument('out')
    ap.add_argument('--workers', type=int, default=4)
    ap.add_argument('--only')
    ap.add_argument('--table', default='ml.tsv')
    ap.add_argument('--row-timeout', type=int, default=900)
    ap.add_argument('--dry', action='store_true', help='write the files, check none')
    o = ap.parse_args()
    workers = max(1, min(o.workers, 8))
    os.makedirs(o.out, exist_ok=True)
    kept = os.path.abspath(o.kept)
    rev = subprocess.run([sys.executable, 'scripts/safe_sweep.py', 'revision'],
                         capture_output=True, text=True).stdout.strip().split()[-1:] or ['?']
    lines = open(o.every).read().splitlines()
    cols = lines[0].split('\t')
    rows = [dict(zip(cols, ln.split('\t'))) for ln in lines[1:] if ln.strip()]
    rows = [r for r in rows if r['outcome'] == 'proved' and (not o.only or r['sha256'] == o.only)]
    jobs, fams = [], {}
    for r in rows:
        ir = open(os.path.join(kept, r['file'])).read()
        fam = ss.family(r['kernel'], r['sha256'], ir)
        if fam not in FAMILIES:
            continue
        tp = os.path.join(o.theorems, r['sha256'], r['theorem'] + '.lean')
        tt = open(tp).read() if os.path.exists(tp) else ''
        name, mark, spec, text = ss.theorem_text(r, kept, tt, ir)
        if text is not None:
            text, mark = ml_text(r, text)
            if text is None:
                spec = mark
            else:
                name = f'{name} {mark}'
        path = os.path.join(os.path.abspath(o.out), r['sha256'] + '.lean')
        if text is not None:
            open(path, 'w').write(text)
        jobs.append((r, name, spec, path if text is not None else None, mark))
        fams[r['sha256']] = fam
    res = {}
    if not o.dry:
        with cf.ThreadPoolExecutor(workers) as ex:
            fut = {ex.submit(ss.check, p, mk, o.row_timeout): j
                   for j, (r, n, s, p, mk) in enumerate(jobs) if p}
            for f in cf.as_completed(fut):
                res[fut[f]] = f.result()
                print(f'{res[fut[f]][0]}\t{jobs[fut[f]][0]["kernel"]}', flush=True)
    with open(os.path.join(o.out, o.table), 'w') as f:
        f.write('file\tsha256\tkernel\trevision\toutcome\tfamily\ttheorem\treason\n')
        for j, (r, n, s, p, _) in enumerate(jobs):
            out, why = res.get(j, ('failed', s if not p else 'not checked'))
            f.write('\t'.join([r['file'], r['sha256'], r['kernel'], rev[0], out,
                               fams[r['sha256']], n or '', why if out == 'failed' else s]) + '\n')
    count = {}
    for j, (r, *_) in enumerate(jobs):
        key = (fams[r['sha256']], res.get(j, ('failed',))[0])
        count[key] = count.get(key, 0) + 1
    for (fm, out), c in sorted(count.items()):
        print(f'{fm}\t{out}\t{c}')


if __name__ == '__main__':
    main()
