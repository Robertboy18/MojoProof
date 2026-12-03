"""The self-test's checks of the compile step (scripts/safe_sweep_test.py's `self_test` runs
them, in its order, with the other modules'): the targets (`arch_of`, `retry_arch`,
`amd_only`), then the step itself with fake compilers on states in the self-test's temporary
directory: its child's process groups, retries, budgets, signals, resumes, statuses, versioned
directories, commits, the one writer and migrations."""
from safe_sweep import *  # noqa: F403  (the steps, their constants and the modules they import)
from sweep_test_deps import keep_ev  # noqa: E402

# an order.tsv's header and format line, at the universe.tsv the steps read (`order_refused`)
U_AT = universe_commit(UNIVERSE.read_text())
ORDER_AT = order_line(U_AT) + '\n'
ORDER_HEAD = 'rank\tpath\tbytes\tarch\n' + ORDER_AT


def part_targets(env: dict) -> dict:
    """Checks `arch_of`, `retry_arch` and `amd_only` on real constraint notes (a part of
    `self_test`: see safe_sweep_test.py)."""
    check = env['check']
    check('arch amd', arch_of('max/kernels/test/gpu/linalg/test_amd_matmul_asm.mojo'), None)
    sm100 = 'max/kernels/test/gpu/linalg/test_matmul_sm100_bf16.mojo'
    check('arch sm100', arch_of(sm100), 'sm_100a')
    check('arch tma', arch_of('max/kernels/test/gpu/layout/tma/test_tma_load.mojo'), 'sm_90a')
    check('arch default', arch_of('max/examples/gpu-functions/vector_addition.mojo'), 'sm_80')
    # the retry's target, from the first constraint note of real sm_80 failures' logs (the error
    # and note lines' paths shortened): a newer NVIDIA target is retried, an AMD, Apple or build
    # flag constraint is not, and only the first constraint note counts
    note = 'a.mojo:1:1: error: function instantiation failed\nb.mojo:2:5: note: constraint failed: '
    retry = {'SM100MLA.decode_dispatch requires an SM100 GPU.': 'sm_100a',
             'The tcgen05 instructions are only applicable on nVidia Blackwell (sm_100a, sm_101a) '
             'hardware.': 'sm_100a',
             'only supported on NVIDIA GPUs with SM 100 or newer': 'sm_100a',
             'This kernel is only supported on SM100 or SM120': 'sm_100a',
             'gated block-scaled quantization needs SM100 or SM120, or CDNA4 (MI355X) with E8M0 '
             'scales and 32-element blocks': 'sm_100a',
             '1D TMA copies are currently only supported on SM100+ GPUs': 'sm_100a',
             'block rank identifier is only supported by NVIDIA SM90+ GPUs': 'sm_90a',
             'elect one sync is only implemented for NVIDIA SM90+ GPUs': 'sm_90a',
             'this target does not support thread block cluster launch': 'sm_90a',
             'Only support SM100, SM90, or AMD GPUs': 'sm_90a',
             'test_mxfp6_fused_silu requires MI355X (CDNA4)': None,
             'from_expcnt is only supported on AMD CDNA GPUs': None,
             'This intrinsic is only defined for AMD GPUs': None,
             'build with -D MAX_CHECK_PDL_WAIT=True': None,
             'no valid implementation of mma for a=8xbfloat16, b=8xbfloat16, c=4xfloat32, '
             'd=4xfloat32': None, '': None}
    check('retry_arch: real constraint notes', {t: retry_arch(note + t + '\n', 'sm_80')
                                                for t in retry}, retry)
    check('retry_arch: no note, the first note only, an older or the same target',
          [retry_arch('a.mojo:1:1: error: failed to translate an offload kernel to LLVM IR\n',
                      'sm_80'),
           retry_arch(note + 'requires MI355X\n' + note + 'requires an SM100 GPU\n', 'sm_80'),
           retry_arch(note + 'requires SM90+\n', 'sm_90a'),
           retry_arch(note + 'requires an SM100 GPU\n', 'sm_90a'),
           retry_arch(note + 'requires an SM100 GPU\n', 'sm_100a')],
          [None, None, None, 'sm_100a', None])
    # the real `Cannot select` lines of the three SM90-only crashes at sm_80 retry at sm_90a
    # (`INTRINSIC_TARGET`); neighbours the table does not name (mbarrier.arrive without
    # expect_tx, sm_80 on; fence.proxy.async, sm_90 on) give no retry, nor does sm_90a itself;
    # a constraint note goes first
    sel = 'LLVM ERROR: Cannot select: intrinsic %llvm.nvvm.'
    check('retry_arch: an intrinsic the target cannot select', [retry_arch(sel + i + '\n', a) for
                                                                i, a in (
        ('fence.proxy.tensormap_generic.acquire.gpu', 'sm_80'),
        ('mbarrier.arrive.expect.tx.scope.cta.space.cta', 'sm_80'),
        ('fence.proxy.tensormap_generic.release.gpu', 'sm_80'),
        ('mbarrier.arrive.scope.cta.space.cta', 'sm_80'), ('fence.proxy.async.shared_cta', 'sm_80'),
        ('fence.proxy.tensormap_generic.acquire.gpu', 'sm_90a'))] + [retry_arch(
            note + 'requires an SM100 GPU\n' + sel + 'mbarrier.arrive.expect.tx.x\n', 'sm_80')],
          ['sm_90a', 'sm_90a', 'sm_90a', None, None, None, 'sm_100a'])
    amd = {t: t for t in ('from_expcnt is only supported on AMD CDNA GPUs',
                          'This intrinsic is only defined for AMD GPUs',
                          'The buffer_store function is only applicable on AMDGPU hardware.',
                          'test_mxfp6_send_buf requires MI355X (CDNA4)',
                          '32x32x64 f8f6f4 MFMA test requires MI355X',
                          'requires an RDNA3 GPU', 'only supported on Apple Metal GPUs')}
    amd.update({t: None for t in (
        'The tcgen05 instructions are only applicable on nVidia Blackwell (sm_100a, sm_101a) '
        'hardware.', 'requires MI300X or SM90', 'requires an AMD or a CUDA GPU',
        'Unsupported mma shape.', 'build with -D MAX_CHECK_PDL_WAIT=True', '')})
    check('amd_only: real constraint notes, and notes that also name NVIDIA or name no target',
          {t: amd_only(note + t + '\n') for t in amd}, amd)
    check('amd_only: no note, the first note only',
          [amd_only('a.mojo:1:1: error: requires an AMD GPU\n'),
           amd_only(note + 'requires SM90+\n' + note + 'requires MI355X\n'),
           amd_only(note + 'requires MI355X\n' + note + 'requires SM90+\n')],
          [None, None, 'requires MI355X'])
    return {'note': note, 'sel': sel}


def part_child(env: dict) -> dict:
    """Checks the compile step's child process groups, budget, retries and built attempts, in
    `env['o']` (a part of `self_test`: see safe_sweep_test.py)."""
    check, o = env['check'], env['o']
    # the compile step's child: a fake mojoc.sh sleeping in two process groups of its session
    # (`timeout` takes a group of its own), ended through the driver at the budget's end and by a
    # SIGTERM to the driver: no process of either group survives (`os.killpg(g, 0)` and `ps` on
    # each group's id), no row is written and no output directory is left; a fake that builds at
    # sm_100a only, with the real notes of a cluster launch at sm_80 for t.mojo and of tcgen05
    # (Blackwell) otherwise, gives t.mojo's three attempts and u.mojo's two, with their logs
    (o / 'src').mkdir()
    (o / 'src' / 't.mojo').write_text('from kernels import copy_rows_kernel\n\ndef main():\n'
                                      '    pass\n')
    fake = o / 'sleep.sh'
    fake.write_text(f'#!/bin/sh\nps -o pgid= -p $$ > {o}/groups\ntimeout 120 sleep 120 &\n'
                    f'echo $! >> {o}/groups\nsleep 120\n')
    fake.chmod(0o755)
    cores = ','.join(map(str, sorted(os.sched_getaffinity(0))))
    idle = (lambda: (MIN_AVAIL_GB, 0.0))
    for how, budget, want in (('budget', 3, 0), ('SIGTERM', 60, 143)):
        st = o / how
        st.mkdir()
        (st / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n')
        if how == 'SIGTERM':
            threading.Timer(3, os.kill, (os.getpid(), signal.SIGTERM)).start()
        got = cmd_compile(o / 'src', st, str(fake), budget, cores, idle)
        groups = [int(g) for g in (o / 'groups').read_text().split()]
        alive = []
        for g in groups:
            try:
                os.killpg(g, 0)
                alive.append(g)
            except ProcessLookupError:
                pass
        ps = subprocess.run(['ps', '-e', '-o', 'pgid='], capture_output=True, text=True)
        listed = [g for g in groups if str(g) in ps.stdout.split()]
        check(f'compile: the child ended at {how}',
              (got, len(set(groups)), alive, listed, read_tsv(st / 'compile.tsv'),
               (st / 'out' / out_key('t.mojo')).exists()), (want, 2, [], [], [], False))
    (o / 'src' / 'u.mojo').write_text('from kernels import copy_rows_kernel\n\ndef main():\n'
                                      '    pass\n')
    fake = o / 'retry.sh'
    fake.write_text(
        '#!/bin/sh\ncp "$2" "$1/"\nstem=$(basename "$2" .mojo)\n'
        'echo "x.mojo:1:1: error: function instantiation failed"\n'
        'note="y.mojo:2:2: note: constraint failed:"\nst=1\ncase "$stem:$3" in\n'
        '  *:sm_100a) echo x > "$1/$stem.ll"; echo x > "$1/${stem}_k.nvptx.ll"; st=0;;\n'
        '  t:sm_80) echo "$note this target does not support thread block cluster launch";;\n'
        '  *) echo "$note The tcgen05 instructions are only applicable on nVidia Blackwell '
        '(sm_100a, sm_101a) hardware.";;\nesac\necho "mojoc.sh: mojo exit $st"\n')
    fake.chmod(0o755)
    st = o / 'retry'
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n'
                                  '1\tu.mojo\t1\tsm_80\n')
    got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    check('compile: the retries at the targets the constraints name',
          (got, [(c['path'], c['arch'], c['exit'], c['kernels'])
                 for c in read_tsv(st / 'compile.tsv')],
           [sorted(f.name for f in (st / 'out' / out_key(t) / '0').iterdir())
            for t in ('t.mojo', 'u.mojo')]),
          (0, [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '1', '-'),
               ('t.mojo', 'sm_100a', '0', 't_k.nvptx.ll'), ('u.mojo', 'sm_80', '1', '-'),
               ('u.mojo', 'sm_100a', '0', 'u_k.nvptx.ll')],
           [['compile.deps', 'compile.log', 'compile.sha256', 'compile.sm_80.log',
             'compile.sm_90a.log', 't.ll', 't_k.nvptx.ll'],
            ['compile.deps', 'compile.log', 'compile.sha256', 'compile.sm_80.log', 'u.ll',
             'u_k.nvptx.ll']]))
    # compile.sha256: the digest of the copy of the file mojoc.sh compiled (`compile_one`; this
    # fake copies it as mojoc.sh does); a file whose last compile read other bytes than its
    # file's now is compiled again, its rows replaced; the control, the same bytes, compiled once
    fake_c = o / 'copy.sh'
    fake_c.write_text('#!/bin/sh\ncp "$2" "$1/"\nstem=$(basename "$2" .mojo)\n'
                      'echo x > "$1/$stem.ll"\necho x > "$1/${stem}_k.nvptx.ll"\n'
                      'echo "mojoc.sh: mojo exit 0"\n')
    fake_c.chmod(0o755)
    bf, st, seen = o / 'src' / 'b.mojo', o / 'bytes', []
    bf.write_text('def main():\n    pass\n')
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tb.mojo\t1\tsm_80\n')
    for text in (None, None, 'def main():\n    pass\n# x\n'):
        if text:
            bf.write_text(text)
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake_c), 60, cores, idle)
        rs = read_tsv(st / 'compile.tsv')
        seen.append((got, [(c['path'], c['dir']) for c in rs], file_digest(bf) == (
            out_dir(st, rs[-1]) / 'compile.sha256').read_text().strip()))
    snap = out_dir(st, rs[-1]) / SNAPSHOT
    check('compile: compile.deps, the dependency snapshot of the bytes compiled, the files beside '
          'the test and the toolchain, is the snapshot now (`snapshot_changed` finds none moved)',
          [body_of(snap.read_text())[0], snapshot_changed(o / 'src', {'b.mojo': snap.parent})],
          [f'test b.mojo {file_digest(bf)}', None])
    bf.unlink()
    check('compile: compile.sha256, the bytes compiled; a changed file compiled again; the '
          'control', seen, [(0, [('b.mojo', '0')], True), (0, [('b.mojo', '0')], True),
                            (0, [('b.mojo', '1')], True)])
    copied_venv(env, fake_c, cores, idle)
    python_env(env, cores, idle)
    # a budget that ends while the box is busy ends the step with its count line, no row
    st = o / 'busy'
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n')
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        got = cmd_compile(o / 'src', st, str(fake), 30, cores, lambda: (MIN_AVAIL_GB, 100.0))
    check('compile: the budget ended while waiting',
          (got, read_tsv(st / 'compile.tsv'),
           said.getvalue().splitlines()[-1].split(' in ')[0]),
          (0, [], 'compiled 0 files (0 of them again at a newer target)'))
    # only a built attempt's kernels are listed and kept: both of t.mojo's attempts emit
    # t_k.nvptx.ll, with other bytes, and its retry builds; u.mojo's failed attempt emits
    # u_k.nvptx.ll and its built retry emits none. keep keeps t's built attempt's file,
    # labelled with its target, and nothing of u's; a failed row of an older state that lists
    # a file that is gone is not read (keep does not fail). With FAKE_SLOW set, the fake
    # first sleeps in two process groups, as sleep.sh. The kernels are of copy_rows_kernel,
    # a universe function at one path, which the files import (keep keeps a kernel only at the
    # path of the function it matched, a name alone only from a file that reaches or imports
    # it, and nothing in these files decides between vector_addition's two)
    fake = o / 'twice.sh'
    fake.write_text(
        f'#!/bin/sh\ncp "$2" "$1/"\nps -o pgid= -p $$ >> {o}/groups2\n'
        'if [ -n "$FAKE_SLOW" ]; then\n'
        f'  timeout 120 sleep 120 &\n  echo $! >> {o}/groups2\n  sleep 120\nfi\n'
        'out=$1\nstem=$(basename "$2" .mojo)\nemit() {\n'
        '  printf \'define ptx_kernel void @copy_rows_kernel_%s() {\\n}\\n\' "$1" '
        '> "$out/${stem}_k.nvptx.ll"\n}\n'
        'note="y.mojo:2:2: note: constraint failed: requires sm_90"\nst=0\n'
        'case "$stem:$3" in\n  t:sm_80) emit 80; echo "$note"; st=1;;\n'
        '  t:sm_90a) emit 90; echo x > "$out/$stem.ll";;\n'
        '  u:sm_80) emit 80; echo "$note"; st=1;;\n'
        '  *) echo x > "$out/$stem.ll";;\nesac\necho "mojoc.sh: mojo exit $st"\n')
    fake.chmod(0o755)
    two = ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n1\tu.mojo\t1\tsm_80\n'

    def snap(st: pathlib.Path) -> tuple:
        return ([(c['path'], c['arch'], c['exit'], c['kernels'])
                 for c in read_tsv(st / 'compile.tsv')],
                sorted((str(f.relative_to(st / 'out')),
                        f.read_bytes() if f.suffix == '.ll' else b'')
                       for f in (st / 'out').rglob('*') if f.is_file()))
    whole = o / 'whole'
    whole.mkdir()
    (whole / 'order.tsv').write_text(two)
    with contextlib.redirect_stdout(io.StringIO()):
        got = (cmd_compile(o / 'src', whole, str(fake), 60, cores, idle),
               keep_ev(o / 'src', whole, whole / 'kept'))
    kept = [(k['file'], k['source'], k['function'], k['kernel'], k['arch'])
            for k in read_tsv(whole / 'kept.tsv')]
    check('compile and keep: only a built attempt\'s kernels',
          (got, snap(whole)[0], kept, (whole / 'kept' / 't_k.nvptx.ll').read_text()),
          ((0, 0), [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll'),
                    ('u.mojo', 'sm_80', '1', '-'), ('u.mojo', 'sm_90a', '0', '-')],
           [('t_k.nvptx.ll', 't.mojo', 'copy_rows_kernel', 'copy_rows_kernel_90', 'sm_90a')],
           'define ptx_kernel void @copy_rows_kernel_90() {\n}\n'))
    st = o / 'older'
    (st / 'out').mkdir(parents=True)
    (st / 'order.tsv').write_text(two)
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['t.mojo', 'sm_80', '1', '1', '-', '900', '0', 'u_k.nvptx.ll', '-', 'host', '0'])
        + '\n')
    with contextlib.redirect_stdout(io.StringIO()):
        got = keep_ev(o / 'src', st, st / 'kept')
    check('keep: a failed row of an older state', (got, read_tsv(st / 'kept.tsv')), (0, []))
    return {'cores': cores, 'fake': fake, 'idle': idle, 'snap': snap, 'two': two, 'whole': whole}


def copied_venv(env: dict, fake: pathlib.Path, cores: str, idle) -> None:
    """The compile step at a copied venv (`shebang_lines`): venv B a copy of the toolchain MOJO
    names (venv A, `fake_venv`), its `bin/mojo`'s first line still naming A's `bin/python3`: the
    compile at B refused (`toolchain_refused`), no row, and again after A's entry module changed;
    the control: the compile at A, built, its record at A's toolchain; B with its launcher's
    first line rewritten to its own `bin/python3`: built, its record at B's toolchain. `fake`
    copies the test and emits IR as mojoc.sh does."""
    check, o = env['check'], env['o']
    site_a = toolchain()
    a, b = site_a.parents[2], o / 'copied'
    subprocess.run(['cp', '-a', str(a), str(b)], check=True)
    site_b = b / site_a.relative_to(a)
    cf = o / 'src' / 'c.mojo'
    cf.write_text('def main():\n    pass\n')
    entry = site_a / 'mojo' / '_entrypoints.py'
    old_entry, mojo_a = entry.read_bytes(), os.environ['MOJO']
    seen = []

    def at(tag: str, mojo: pathlib.Path) -> None:
        st = o / f'copied-{tag}'
        st.mkdir()
        (st / 'order.tsv').write_text(ORDER_HEAD + '0\tc.mojo\t1\tsm_80\n')
        os.environ['MOJO'] = str(mojo)
        try:
            with contextlib.redirect_stdout(io.StringIO()) as buf:
                got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            os.environ['MOJO'] = mojo_a
        rs = read_tsv(st / 'compile.tsv')
        seen.append((got, [(c['path'], c['dir']) for c in rs],
                     [l for l in buf.getvalue().split('\n') if l.startswith('0 ') and
                      'refused' in l],
                     [l for l in body_of((out_dir(st, rs[-1]) / SNAPSHOT).read_text())
                      if l.startswith('toolchain ')] if rs else []))
    at('b', b / 'bin' / 'mojo')
    entry.write_bytes(old_entry + b'# A changed\n')
    at('b2', b / 'bin' / 'mojo')
    entry.write_bytes(old_entry)
    at('a', a / 'bin' / 'mojo')
    launcher = (b / 'bin' / 'mojo').read_bytes()
    (b / 'bin' / 'mojo').write_bytes(launcher.replace(f'{a}/bin/python3'.encode(),
                                                      f'{b}/bin/python3'.encode(), 1))
    at('own', b / 'bin' / 'mojo')
    cf.unlink()
    shutil.rmtree(b)
    refused = (1, [], [f'0 c.mojo: compile refused: its launcher\'s first line names the '
                       f'interpreter {a}/bin/python3, not a file of its venv\'s bin directory '
                       f'({b}/bin): that interpreter imports the site-packages of the venv it is '
                       'named in, not the modules recorded; no row written'], [])
    check('compile: at a venv copied from MOJO\'s, its launcher naming the other venv\'s '
          'interpreter: refused, no row, and after the other venv\'s entry module changed; the '
          'control at MOJO\'s venv, and the copy with its own interpreter: built', seen,
          [refused, refused, (0, [('c.mojo', '0')], [], [f'toolchain {site_a}']),
           (0, [('c.mojo', '0')], [], [f'toolchain {site_b}'])])


def python_env(env: dict, cores: str, idle) -> None:
    """The compile's environment (`compile_env`): with `PYTHONPATH` and `PYTHONSTARTUP` set in the
    step's, a fake mojoc.sh that records each `PYTHON` variable it sees sees only
    `PYTHONDONTWRITEBYTECODE=1` and `PYTHONPYCACHEPREFIX=/dev/null`, and builds."""
    check, o = env['check'], env['o']
    fake = o / 'env.sh'
    fake.write_text('#!/bin/sh\ncp "$2" "$1/"\nstem=$(basename "$2" .mojo)\n'
                    'env | grep \'^PYTHON\' | sort > "$1/python.env"\n'
                    'echo x > "$1/$stem.ll"\necho "mojoc.sh: mojo exit 0"\n')
    fake.chmod(0o755)
    st, pf = o / 'pyenv', o / 'src' / 'p.mojo'
    st.mkdir()
    pf.write_text('def main():\n    pass\n')
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tp.mojo\t1\tsm_80\n')
    os.environ['PYTHONPATH'] = str(o / 'elsewhere')
    os.environ['PYTHONSTARTUP'] = str(o / 'startup.py')
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    finally:
        del os.environ['PYTHONPATH'], os.environ['PYTHONSTARTUP']
    rs = read_tsv(st / 'compile.tsv')
    pf.unlink()
    check('compile: PYTHONPATH and PYTHONSTARTUP set in the step\'s environment: the compile sees '
          'neither, only the two variables compile_env sets; built',
          (got, [(c['path'], c['exit']) for c in rs],
           (out_dir(st, rs[-1]) / 'python.env').read_text() if rs else None),
          (0, [('p.mojo', '0')], f'PYTHONDONTWRITEBYTECODE=1\nPYTHONPYCACHEPREFIX={os.devnull}\n'))


def part_signals(env: dict) -> dict:
    """Checks the compile step's SIGTERM boundaries, its resume and `status_of`, in `env['o']` (a
    part of `self_test`: see safe_sweep_test.py)."""
    S, check, cores, fake, idle = env['S'], env['check'], env['cores'], env['fake'], env['idle']
    note, o, snap, two, whole = env['note'], env['o'], env['snap'], env['two'], env['whole']
    # a SIGTERM at each boundary: right after the child's start, before `Popen` returns
    # (the fake sleeping), and between t.mojo's two attempts (after the first's `retry_arch`):
    # the step ends with 143 within 30 s (the fake sleeps 120 s and the budget is 60 s: a
    # step that acts on the signal only at the budget's end takes 60 s), no process of the
    # child's session or of a group the fake recorded survives (`os.killpg(g, 0)` and ps on
    # each id), no row is written and no output directory is left; a rerun ends in the
    # uninterrupted run's state
    real_popen, real_retry, sids = subprocess.Popen, retry_arch, []

    class Signalled(real_popen):
        def __init__(self, *a, **kw):
            super().__init__(*a, **kw)
            sids.append(self.pid)
            os.kill(os.getpid(), signal.SIGTERM)

    def signalled(log: str, arch: str) -> str | None:
        os.kill(os.getpid(), signal.SIGTERM)
        return real_retry(log, arch)
    for how in ('start', 'between attempts'):
        st = o / how.replace(' ', '_')
        st.mkdir()
        (st / 'order.tsv').write_text(two)
        (o / 'groups2').write_text('')
        sids.clear()
        if how == 'start':
            os.environ['FAKE_SLOW'] = '1'
            subprocess.Popen = Signalled
        else:
            S.retry_arch = signalled
        t0 = time.time()
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            subprocess.Popen, S.retry_arch = real_popen, real_retry
            os.environ.pop('FAKE_SLOW', None)
        soon = time.time() - t0 < 30
        groups = sorted({int(g) for g in (o / 'groups2').read_text().split()} | set(sids))
        alive = []
        for g in groups:
            try:
                os.killpg(g, 0)
                alive.append(g)
                os.killpg(g, signal.SIGKILL)
            except ProcessLookupError:
                pass
        ps = subprocess.run(['ps', '-e', '-o', 'pgid=,sid='], capture_output=True, text=True)
        listed = [g for g in groups if str(g) in ps.stdout.split()]
        first = (got, soon, alive, listed, read_tsv(st / 'compile.tsv'),
                 sorted(f.name for f in (st / 'out').iterdir()) if (st / 'out').exists()
                 else [], read_tsv(st / 'compile_runs.tsv')[-1]['exit'])
        with contextlib.redirect_stdout(io.StringIO()):
            again = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        check(f'compile: a SIGTERM at the {how}, then a rerun',
              (first, again, snap(st)), ((143, True, [], [], [], [], '143'), 0, snap(whole)))

    def masked(how: str, step) -> tuple:
        # `step()` entered with SIGTERM blocked (`how` 'blocked') or unblocked: what it returns,
        # whether SIGTERM is blocked after it and whether one is pending; then the pending one
        # taken and the mask found restored
        found = signal.pthread_sigmask(signal.SIG_BLOCK if how == 'blocked' else
                                       signal.SIG_UNBLOCK, {signal.SIGTERM})
        try:
            return (step(), signal.SIGTERM in signal.pthread_sigmask(signal.SIG_BLOCK, []),
                    signal.SIGTERM in signal.sigpending())
        finally:
            signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM})
            if signal.SIGTERM in signal.sigpending():
                signal.sigtimedwait([signal.SIGTERM], 0)
            signal.pthread_sigmask(signal.SIG_SETMASK, found)
    # the step restores the signal mask it found: entered with SIGTERM blocked, a SIGTERM sent
    # between t.mojo's two attempts is the caller's, none of the step's (exit 0, the
    # uninterrupted run's state), still pending and still blocked after it; the controls,
    # entered unblocked, with no signal (exit 0) and with that SIGTERM (exit 143): unblocked
    # after it, none pending
    masks = []
    for how in ('blocked', 'unblocked', 'unblocked, a SIGTERM'):
        st = o / ('mask_' + how.replace(', ', '_').replace(' ', '_'))
        st.mkdir()
        (st / 'order.tsv').write_text(two)
        S.retry_arch = real_retry if how == 'unblocked' else signalled
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = masked(how, lambda: cmd_compile(o / 'src', st, str(fake), 60, cores, idle))
        finally:
            S.retry_arch = real_retry
        masks.append(got + (snap(st) == snap(whole),))
    check('compile: entered with SIGTERM blocked, it leaves it blocked and a SIGTERM pending; '
          'entered unblocked, unblocked', masks,
          [(0, True, True, True), (0, False, False, True), (143, False, False, False)])
    # resume: t.mojo's row failed at sm_80 and its log names SM90 (not final: its row is
    # removed and it is compiled again, first); u.mojo's failed with no newer target (final)
    st = o / 'resume'
    for t in ('t.mojo', 'u.mojo'):
        (st / 'out' / out_key(t) / '0').mkdir(parents=True)
    (st / 'out' / out_key('t.mojo') / '0' / 'compile.log').write_text(note + 'requires SM90+\n')
    (st / 'out' / out_key('u.mojo') / '0' / 'compile.log').write_text(
        note + 'requires MI355X\n')
    (st / 'order.tsv').write_text(two)
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
        '\t'.join([t, 'sm_80', '1', '1', '-', '900', '0', '-', '-', 'no', '0']) + '\n'
        for t in ('t.mojo', 'u.mojo')))
    with contextlib.redirect_stdout(io.StringIO()):
        got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    check('compile: resume at the last final attempt',
          (got, snap(st)[0], read_tsv(st / 'compile_runs.tsv')[-1]['compiled']),
          (0, [('u.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_80', '1', '-'),
               ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll')], '1'))
    # the file compiled again goes first: u.mojo, ranked before t.mojo, has no rows, and
    # t.mojo's row is not final, so t.mojo is compiled before u.mojo
    st = o / 'resume_first'
    (st / 'out' / out_key('t.mojo') / '0').mkdir(parents=True)
    (st / 'out' / out_key('t.mojo') / '0' / 'compile.log').write_text(note + 'requires SM90+\n')
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tu.mojo\t1\tsm_80\n'
                                  '1\tt.mojo\t1\tsm_80\n')
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['t.mojo', 'sm_80', '1', '1', '-', '900', '0', '-', '-', 'host', '0']) + '\n')
    with contextlib.redirect_stdout(io.StringIO()):
        got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    check('compile: the file compiled again goes first', (got, snap(st)[0]),
          (0, [('t.mojo', 'sm_80', '1', '-'), ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll'),
               ('u.mojo', 'sm_80', '1', '-'), ('u.mojo', 'sm_90a', '0', '-')]))
    # mojo's status (`status_of`): a fake that writes the host file and a kernel and exits 1
    # (p), one that crashes (c, 134), times out (h, 124), is killed (m, 137), leaves no
    # status line after writing both files (n), and one that builds (z): only z is built
    # and kept; with z's kernel file gone, keep reads its row as not built
    fake = o / 'status.sh'
    fake.write_text(
        '#!/bin/sh\ncp "$2" "$1/"\nout=$1\nstem=$(basename "$2" .mojo)\nemit() {\n'
        '  printf \'define ptx_kernel void @copy_rows_kernel_%s() {\\n}\\n\' "$stem" '
        '> "$out/${stem}_k.nvptx.ll"\n  echo x > "$out/$stem.ll"\n}\ncase "$stem" in\n'
        '  p) emit; echo "mojoc.sh: mojo exit 1";;\n'
        '  c) echo "x.mojo:1:1: error: crashed"; echo "mojoc.sh: mojo exit 134";;\n'
        '  h) echo "mojoc.sh: mojo exit 124";;\n  m) echo "mojoc.sh: mojo exit 137";;\n'
        '  n) emit;;\n  z) emit; echo "mojoc.sh: mojo exit 0";;\nesac\necho 1\n')
    fake.chmod(0o755)
    st = o / 'status'
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + ''.join(
        f'{i}\t{t}.mojo\t1\tsm_80\n' for i, t in enumerate('pchmnz')))
    for t in 'pchmnz':
        (o / 'src' / f'{t}.mojo').write_text('from kernels import copy_rows_kernel\n\n'
                                             'def main():\n    pass\n')
    with contextlib.redirect_stdout(io.StringIO()):
        got = (cmd_compile(o / 'src', st, str(fake), 60, cores, idle),
               keep_ev(o / 'src', st, st / 'kept'))
    kept = [k['file'] for k in read_tsv(st / 'kept.tsv')]
    (st / 'out' / out_key('z.mojo') / '0' / 'z_k.nvptx.ll').unlink()
    with contextlib.redirect_stdout(io.StringIO()):
        keep_ev(o / 'src', st, st / 'kept2')
    check('compile and keep: mojo\'s status',
          (got, [(c['path'], c['exit'], c['built'], c['kernels'])
                 for c in read_tsv(st / 'compile.tsv')], kept, read_tsv(st / 'kept.tsv'),
           emitted(st / 'out' / out_key('z.mojo') / '0', 'z', ['z_k.nvptx.ll'])),
          ((0, 0), [('p.mojo', '1', 'no', '-'), ('c.mojo', '134', 'no', '-'),
                    ('h.mojo', '124', 'no', '-'), ('m.mojo', '137', 'no', '-'),
                    ('n.mojo', '-', 'no', '-'), ('z.mojo', '0', 'yes', 'z_k.nvptx.ll')],
           ['z_k.nvptx.ll'], [], False))
    return {'Signalled': Signalled, 'fake': fake, 'masked': masked, 'real_popen': real_popen}


def part_versions(env: dict) -> dict:
    """Checks the earlier columns, `statuses`, the versioned directories, SIGTERM in a commit and in
    the run record, the one writer and migrations, in `env['o']` (a part of `self_test`: see
    safe_sweep_test.py)."""
    S, Signalled, check, cores = env['S'], env['Signalled'], env['check'], env['cores']
    fake, idle, note, o = env['fake'], env['idle'], env['note'], env['o']
    real_popen, result, sel, snap = env['real_popen'], env['result'], env['sel'], env['snap']
    # the earlier columns: compile and keep refuse them; `statuses` gives each row whose
    # attempt's log has the status line that status (a's 0 with its files, b's two attempts'
    # 1 and 134, e's 0 with its kernel file gone, not built) and the others `host` (c's log
    # has no status line, d has no log); a second run writes nothing
    st = o / 'columns'
    rows9 = [('a', 'sm_80', '0', 'a_k.nvptx.ll'), ('b', 'sm_80', '1', '-'),
             ('b', 'sm_90a', '1', '-'), ('c', 'sm_80', '0', '-'), ('d', 'sm_80', '1', '-'),
             ('e', 'sm_80', '0', 'e_k.nvptx.ll')]
    logs = {'a/compile.log': 0, 'b/compile.sm_80.log': 1, 'b/compile.log': 134,
            'c/compile.log': None, 'e/compile.log': 0}
    for f, e in logs.items():
        t, name = f.split('/')
        (st / 'out' / out_key(t + '.mojo')).mkdir(parents=True, exist_ok=True)
        (st / 'out' / out_key(t + '.mojo') / name).write_text(
            'x\n' + ('' if e is None else f'mojoc.sh: mojo exit {e} (124: ...)\n1\n'))
    for f in ('a/a.ll', 'a/a_k.nvptx.ll', 'e/e.ll'):
        (st / 'out' / out_key(f.split('/')[0] + '.mojo') / f.split('/')[1]).write_text('x')
    (st / 'order.tsv').write_text(ORDER_HEAD + ''.join(
        f'{i}\t{t}.mojo\t1\tsm_80\n' for i, t in enumerate('abcde')))
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS[:-2]) + '\n' + ''.join(
        f'{t}.mojo\t{a}\t{e}\t1\t-\t900\t0\t{k}\t-\n' for t, a, e, k in rows9))
    with contextlib.redirect_stdout(io.StringIO()):
        refused = (cmd_compile(o / 'src', st, str(fake), 60, cores, idle),
                   keep_ev(o / 'src', st, st / 'kept'), (st / 'kept').exists())
        got = cmd_statuses(st)
        text = (st / 'compile.tsv').read_text()
        again = (cmd_statuses(st), (st / 'compile.tsv').read_text() == text)
    check('statuses: the earlier columns',
          (refused, got, [(c['path'], c['arch'], c['exit'], c['built'])
                          for c in read_tsv(st / 'compile.tsv')], again,
           'run `safe_sweep.py versions` first' in migrated(st, 'keep')),
          ((1, 1, False), 0, [('a.mojo', 'sm_80', '0', 'yes'), ('b.mojo', 'sm_80', '1', 'no'),
                              ('b.mojo', 'sm_90a', '134', 'no'),
                              ('c.mojo', 'sm_80', '0', 'host'),
                              ('d.mojo', 'sm_80', '1', 'host'),
                              ('e.mojo', 'sm_80', '0', 'no')], (0, True), True))
    # the versioned directories (`versions`): the state above, with a stopped run's stray
    # `.new` directory, moved into each file's first generation `0`, uninterrupted, stopped
    # in the middle of a.mojo's move, and stopped after its moves before compile.tsv is
    # written: each rerun ends in the uninterrupted run's state (every row naming `0` but
    # d.mojo's, which has no log, and c.mojo's, built with no host file c.ll, which are left
    # out, the stray directory removed, each file classified as before); a second run does
    # nothing; an entry `0` beside others in an
    # output directory moves nothing
    def files_of(st: pathlib.Path) -> dict[str, bytes]:
        return {str(f.relative_to(st)): f.read_bytes() for f in sorted(st.rglob('*'))
                if f.is_file() and f.name != LOCK}
    (st / 'out' / (out_key('a.mojo') + '.new')).mkdir()
    (st / 'out' / (out_key('a.mojo') + '.new') / 'compile.log').write_text('x')
    base = o / 'versions_base'
    shutil.copytree(st, base)
    ka = out_key('a.mojo')
    ends = []
    for stop in ('none', 'middle', 'moves'):
        v = o / f'versions_{stop}'
        shutil.copytree(base, v)
        if stop == 'middle':
            (v / 'out' / (ka + '.v')).mkdir()
            (v / 'out' / ka).rename(v / 'out' / (ka + '.v') / '0')
        elif stop == 'moves':
            versions(v)
        with contextlib.redirect_stdout(io.StringIO()):
            ends.append((cmd_versions(v), files_of(v)))
    v = o / 'versions_none'
    with contextlib.redirect_stdout(io.StringIO()):
        twice = (cmd_versions(v), files_of(v) == ends[0][1])
    rows_v = by_path(read_tsv(v / 'compile.tsv'))
    flat = classes(base, by_path(read_tsv(base / 'compile.tsv')),
                   lambda p: base / 'out' / out_key(p))
    flat.pop('d.mojo')
    flat.pop('c.mojo')
    check('versions: the first generation',
          (ends[0][0], sorted(ends[0][1]), [c['dir'] for c in read_tsv(v / 'compile.tsv')],
           twice, migrated(v, 'keep'), classes(v, rows_v) == flat,
           [classes(v, rows_v)[p][:3] for p in ('a.mojo', 'b.mojo')]),
          (0, ['compile.tsv', 'order.tsv', 'out/a.mojo/0/a.ll', 'out/a.mojo/0/a_k.nvptx.ll',
               'out/a.mojo/0/compile.log', 'out/b.mojo/0/compile.log',
               'out/b.mojo/0/compile.sm_80.log',
               'out/e.mojo/0/compile.log', 'out/e.mojo/0/e.ll'], ['0'] * 4, (0, True), None,
           True, [(True, True, '-'), (True, False, '-')]))
    check('versions: a stopped run rerun', ends[1:], [ends[0], ends[0]])
    v = o / 'versions_zero'
    shutil.copytree(base, v)
    (v / 'out' / out_key('a.mojo') / '0').mkdir()
    before = files_of(v)
    with contextlib.redirect_stdout(io.StringIO()):
        got = cmd_versions(v)
    check('versions: an entry 0 beside others', (got, files_of(v) == before), (1, True))
    # a SIGTERM as the final attempt's compile ends (a fake that sleeps, builds, then signals
    # the step and exits: the step sees the signal only after `communicate` returns) commits
    # no row, leaves no directory and exits 143; a fake that leaves a process behind, holding
    # no pipe, leaves none after a normal return (its pid is gone)
    fake = o / 'term.sh'
    fake.write_text('#!/bin/sh\ncp "$2" "$1/"\nsleep 1\n'
                    'echo x > "$1/$(basename "$2" .mojo).ll"\n'
                    'echo "mojoc.sh: mojo exit 0"\nkill -TERM "$FAKE_TERM"\n')
    fake.chmod(0o755)
    st = o / 'term'
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n')
    os.environ['FAKE_TERM'] = str(os.getpid())
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    finally:
        os.environ.pop('FAKE_TERM', None)
    check('compile: a SIGTERM as the last attempt ends',
          (got, read_tsv(st / 'compile.tsv'), sorted(f.name for f in (st / 'out').iterdir()),
           read_tsv(st / 'compile_runs.tsv')[-1]['exit']), (143, [], [], '143'))
    fake = o / 'left.sh'
    fake.write_text(f'#!/bin/sh\ncp "$2" "$1/"\nsleep 60 </dev/null >/dev/null 2>&1 &\n'
                    f'echo $! > {o}/leftpid\n'
                    'echo x > "$1/$(basename "$2" .mojo).ll"\necho "mojoc.sh: mojo exit 0"\n')
    fake.chmod(0o755)
    st = o / 'left'
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n')
    with contextlib.redirect_stdout(io.StringIO()):
        got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    pid = int((o / 'leftpid').read_text())
    alive = pathlib.Path('/proc', str(pid)).exists()
    if alive:
        os.kill(pid, signal.SIGKILL)
    check('compile: no process left after a normal return',
          (got, alive, [c['built'] for c in read_tsv(st / 'compile.tsv')]), (0, False, ['yes']))
    # resume replaces rows only when they are committed: t.mojo's row is pending at sm_90a by
    # its log's real `Cannot select` line, u.mojo's by its constraint note, w.mojo has none.
    # A zero budget, then a SIGTERM during t's compile, leave compile.tsv and both logs as
    # they were; the next run compiles t and u first, each at its pending target after its
    # old row, the old log kept as compile.sm_80.log, then w
    fake = o / 'twice.sh'
    (o / 'src' / 'w.mojo').write_text('from kernels import copy_rows_kernel\n\ndef main():\n'
                                      '    pass\n')
    st = o / 'pending'
    for t, text in (('t.mojo', sel + 'fence.proxy.tensormap_generic.acquire.gpu\n'
                     'mojoc.sh: mojo exit 134\n'),
                    ('u.mojo', note + 'requires SM90+\nmojoc.sh: mojo exit 1\n')):
        (st / 'out' / out_key(t) / '0').mkdir(parents=True)
        (st / 'out' / out_key(t) / '0' / 'compile.log').write_text(text)
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tw.mojo\t1\tsm_80\n'
                                  '1\tt.mojo\t1\tsm_80\n2\tu.mojo\t1\tsm_80\n')
    (st / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + ''.join(
        f'{t}\tsm_80\t{e}\t1\t-\t900\t0\t-\t-\tno\t0\n' for t, e in (('t.mojo', '134'),
                                                                    ('u.mojo', '1'))))

    def kept_state(st: pathlib.Path) -> dict[str, bytes]:
        return {str(f.relative_to(st)): f.read_bytes() for f in sorted(st.rglob('*'))
                if f.is_file() and f.name not in ('compile_runs.tsv', LOCK)}
    before = kept_state(st)
    with contextlib.redirect_stdout(io.StringIO()):
        zero = cmd_compile(o / 'src', st, str(fake), 0, cores, idle)
    after_zero = kept_state(st)
    os.environ['FAKE_SLOW'] = '1'
    subprocess.Popen = Signalled
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            term = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    finally:
        subprocess.Popen = real_popen
        os.environ.pop('FAKE_SLOW', None)
    after_term = kept_state(st)
    with contextlib.redirect_stdout(io.StringIO()):
        full = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
    check('compile: rows replaced only when committed',
          (zero, after_zero == before, term, after_term == before, full,
           [(c['path'], c['arch'], c['exit'], c['built'])
            for c in read_tsv(st / 'compile.tsv')],
           [(st / 'out' / out_key(t) / '1' / 'compile.sm_80.log').read_bytes() ==
            before[f'out/{out_key(t)}/0/compile.log'] for t in ('t.mojo', 'u.mojo')]),
          (0, True, 143, True, 0, [('t.mojo', 'sm_80', '134', 'no'),
                                   ('t.mojo', 'sm_90a', '0', 'yes'),
                                   ('u.mojo', 'sm_80', '1', 'no'),
                                   ('u.mojo', 'sm_90a', '0', 'yes'),
                                   ('w.mojo', 'sm_80', '0', 'yes')], [True, True]))
    # the commit's one reference: the reviewer's case, t.mojo's row failed at sm_80 (mojo's
    # status 134, its log's `Cannot select` line naming the sm_90a intrinsic), compiled
    # again at sm_90a, then w.mojo compiled first. A stop at each point of each commit (the
    # state a SIGKILL leaves: the new directory written, before compile.tsv's replace;
    # after the replace; after the old directory's removal), and a fake `os.replace` that
    # raises, leave rows that agree with their logs (each row's log in its own directory,
    # its status the row's exit); the next run ends in the state, and keeps the files, of a
    # run that was not stopped
    class Killed(BaseException):
        pass
    real_replace, real_collect = os.replace, collect
    base = o / 'kill_base'
    (base / 'out' / out_key('t.mojo') / '0').mkdir(parents=True)
    (base / 'out' / out_key('t.mojo') / '0' / 'compile.log').write_text(
        sel + 'fence.proxy.tensormap_generic.acquire.gpu\nmojoc.sh: mojo exit 134\n')
    (base / 'order.tsv').write_text(ORDER_HEAD + '0\tt.mojo\t1\tsm_80\n'
                                    '1\tw.mojo\t1\tsm_80\n')
    (base / 'compile.tsv').write_text('\t'.join(COMPILE_COLS) + '\n' + '\t'.join(
        ['t.mojo', 'sm_80', '134', '261.5', '-', '900', '0', '-', '-', 'no', '0']) + '\n')

    def agree(st: pathlib.Path) -> bool:
        return all(row_log(st, rs, i).is_file() and status_of(row_log(
            st, rs, i).read_text()) == rs[i]['exit'] for rs in by_path(read_tsv(
                st / 'compile.tsv')).values() for i in range(len(rs)))

    def finish(st: pathlib.Path) -> tuple:
        with contextlib.redirect_stdout(io.StringIO()):
            got = (cmd_compile(o / 'src', st, str(fake), 60, cores, idle),
                   keep_ev(o / 'src', st, st / 'kept'))
        return got, snap(st), [(k['file'], k['function'], k['sha256'], k['arch'])
                               for k in read_tsv(st / 'kept.tsv')]
    whole = o / 'kill_whole'
    shutil.copytree(base, whole)
    want = finish(whole)
    for k, point in [(k, p) for k in (1, 2) for p in ('written', 'replaced', 'collected',
                                                       'raises')]:
        st, at = o / f'kill_{k}_{point}', o / f'kill_{k}_{point}_at'
        shutil.copytree(base, st)
        seen, fired = [0], []

        def replace(a, b):
            if pathlib.Path(b).name != 'compile.tsv':
                return real_replace(a, b)
            seen[0] += 1
            if seen[0] == k and point == 'raises':
                raise OSError('a fake os.replace that fails')
            if seen[0] == k and point == 'written':
                fired.append(shutil.copytree(st, at))
                raise Killed()
            real_replace(a, b)
            if seen[0] == k and point == 'replaced':
                fired.append(shutil.copytree(st, at))
                raise Killed()

        def collected(state, rows, only=None):
            n = real_collect(state, rows, only)
            if seen[0] == k and point == 'collected' and only and not fired:
                fired.append(shutil.copytree(st, at))
                raise Killed()
            return n
        os.replace, S.collect = replace, collected
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        except (Killed, OSError):
            pass
        finally:
            os.replace, S.collect = real_replace, real_collect
        if point == 'raises':
            at = st
            check(f'compile: an os.replace that raises at commit {k}, the run recorded',
                  read_tsv(st / 'compile_runs.tsv')[-1]['exit'], '1')
        check(f'compile: a stop at commit {k}, {point}', (agree(at), finish(at)),
              (True, want))
    check('compile: the reviewer\'s case, not stopped',
          (want[0], want[1][0], sorted(f for f, _ in want[1][1]), agree(whole)),
          ((0, 0), [('t.mojo', 'sm_80', '134', '-'), ('t.mojo', 'sm_90a', '0', 't_k.nvptx.ll'),
                    ('w.mojo', 'sm_80', '0', '-')],
           ['t.mojo/1/compile.deps', 't.mojo/1/compile.log', 't.mojo/1/compile.sha256',
            't.mojo/1/compile.sm_80.log', 't.mojo/1/t.ll', 't.mojo/1/t_k.nvptx.ll',
            'w.mojo/0/compile.deps', 'w.mojo/0/compile.log', 'w.mojo/0/compile.sha256',
            'w.mojo/0/w.ll'], True))
    # a SIGTERM inside a commit (the fake `os.replace` signals the step, then replaces): in
    # the last file's commit, and in the first of two files' (the second not compiled), the
    # step keeps the committed rows, exits 143 and records the run as stopped
    for order_text, want_rows in (
            ('0\tw.mojo\t1\tsm_80\n', [('w.mojo', 'sm_80', '0', 'yes')]),
            ('0\tw.mojo\t1\tsm_80\n1\tu.mojo\t1\tsm_90a\n', [('w.mojo', 'sm_80', '0', 'yes')])):
        st = o / f'commit_signal_{order_text.count(chr(10))}'
        st.mkdir()
        (st / 'order.tsv').write_text(ORDER_HEAD + order_text)

        def signalling(a, b):
            if pathlib.Path(b).name == 'compile.tsv':
                os.kill(os.getpid(), signal.SIGTERM)
            return real_replace(a, b)
        os.replace = signalling
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            os.replace = real_replace
        check(f'compile: a SIGTERM inside the commit, {order_text.count(chr(10))} files',
              (got, [(c['path'], c['arch'], c['exit'], c['built'])
                     for c in read_tsv(st / 'compile.tsv')], agree(st),
               read_tsv(st / 'compile_runs.tsv')[-1]['exit']), (143, want_rows, True, '143'))
    # a SIGTERM inside the run record's write (a fake `open` of compile_runs.tsv for appending
    # whose `write` signals the step, then writes), in the first `write` and in each, and the
    # control, none: a run that would exit 0 exits 143 after a second line of the run (its
    # start, exit 143), the step printing each signal; the control exits 0 after one line;
    # the committed rows are kept
    real_open = pathlib.Path.open
    for fires in (0, 1, 2):
        st, left = o / f'record_signal_{fires}', [fires]
        st.mkdir()
        (st / 'order.tsv').write_text(ORDER_HEAD + '0\tw.mojo\t1\tsm_80\n')

        def hooked(self, *a, **kw):
            f = real_open(self, *a, **kw)
            if self.name == 'compile_runs.tsv' and a[:1] == ('a',):
                raw = f.write

                def write(s):
                    if left[0]:
                        left[0] -= 1
                        os.kill(os.getpid(), signal.SIGTERM)
                    return raw(s)
                f.write = write
            return f
        said = io.StringIO()
        pathlib.Path.open = hooked
        try:
            with contextlib.redirect_stdout(said):
                got = cmd_compile(o / 'src', st, str(fake), 60, cores, idle)
        finally:
            pathlib.Path.open = real_open
        runs = read_tsv(st / 'compile_runs.tsv')
        check(f'compile: a SIGTERM inside the run record\'s write, {fires} writes',
              (got, [(c['path'], c['arch'], c['exit'], c['built'])
                     for c in read_tsv(st / 'compile.tsv')], agree(st),
               [r['exit'] for r in runs], len({r['start'] for r in runs}),
               [x for x in said.getvalue().splitlines() if x.startswith('compile: SIGTERM')]),
              ({0: 0}.get(fires, 143), [('w.mojo', 'sm_80', '0', 'yes')], True,
               ['0'] if fires == 0 else ['0', '143'], 1,
               ["compile: SIGTERM during the run's record; recorded again, as stopped",
                'compile: SIGTERM to a run ended by a SIGTERM (exit 143), '
                'recorded so'][:fires]))
    # one writer: while a compile holds its state's lock (inside its commit's `os.replace`),
    # a second compile, each other step of the state, and keep in a second process are
    # refused, 1 and a line each, the state's files unchanged; the first compile's
    # generation and rows are intact, and the lock is free after it (keep runs, 0); each
    # step's error, if one raises, is its result (`result`)
    st, seconds = o / 'one_writer', []
    st.mkdir()
    (st / 'order.tsv').write_text(ORDER_HEAD + '0\tw.mojo\t1\tsm_80\n')

    def second(a, b):
        if pathlib.Path(b).name == 'compile.tsv' and not seconds:
            seconds.append(None)
            before, buf, real_sweep = kept_state(st), io.StringIO(), SWEEP
            S.SWEEP = st / 'sweep.tsv'
            try:
                with contextlib.redirect_stdout(buf):
                    got = [result(*c) for c in (
                        (cmd_compile, o / 'src', st, str(fake), 60, cores, idle),
                        (cmd_order, o / 'src', st), (cmd_statuses, st), (cmd_versions, st),
                        (cmd_keep, o / 'src', st, st / 'kept'),
                        (cmd_corpus, o / 'src', st, 'c', 'n'),
                        (cmd_table, o / 'src', st, st / 'kept', 'c', 'n', '1'),
                        (cmd_attempt, st, st / 'kept', 0))]
            finally:
                S.SWEEP = real_sweep
            p = subprocess.run([sys.executable, S.__file__, 'keep', str(o / 'src'), str(st),
                                str(st / 'kept')], capture_output=True, text=True)
            seconds[0] = (got, buf.getvalue(), p.returncode, p.stdout,
                          kept_state(st) == before)
        return real_replace(a, b)
    os.replace = second
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            got = result(cmd_compile, o / 'src', st, str(fake), 60, cores, idle)
    finally:
        os.replace = real_replace
    with contextlib.redirect_stdout(io.StringIO()):
        after = result(keep_ev, o / 'src', st, st / 'kept')
    held = f'{st / LOCK} is held by another step on this state (one writer at a time); ' \
        'nothing done\n'
    steps = ('compile', 'order', 'statuses', 'versions', 'keep', 'corpus', 'table', 'attempt')
    check('one writer: a second step refused while a compile holds the state',
          (seconds, got, [(c['path'], c['arch'], c['exit'], c['built'], c['dir'])
                          for c in read_tsv(st / 'compile.tsv')], agree(st),
           sorted(f.name for f in (st / 'out' / out_key('w.mojo')).iterdir()), after),
          ([([1] * 8, ''.join(f'{s}: {held}' for s in steps), 1, f'keep: {held}', True)], 0,
           [('w.mojo', 'sm_80', '0', 'yes', '0')], True, ['0'], 0))
    # the files the three compiles below compile, in a tree of their own (`vsrc`; the state
    # above names them, the test tree has none of them): a compile that built leaves mojoc.sh's
    # copy of its file, or it is refused (`no source copy`)
    vsrc = o / 'vsrc'
    vsrc.mkdir()
    for t in 'abcde':
        (vsrc / f'{t}.mojo').write_text('def main():\n    pass\n')
    # a migration with one file's outputs missing: d.mojo of the earlier layout's state above
    # (its one row, no log) is reported and left out, as c.mojo (built, no host file), its
    # directory removed; the next compile compiles it, into its first generation
    v = o / 'versions_lost'
    shutil.copytree(o / 'versions_base', v)
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        got = (cmd_versions(v), sorted({c['path'] for c in read_tsv(v / 'compile.tsv')}),
               (v / 'out' / out_key('d.mojo')).exists(),
               cmd_compile(vsrc, v, str(fake), 60, cores, idle))
    check('versions: a file whose outputs are missing left out, then compiled',
          (got, [x for x in said.getvalue().splitlines() if 'left out' in x][:2],
           [(c['arch'], c['exit'], c['built'], c['dir']) for c in read_tsv(v / 'compile.tsv')
            if c['path'] == 'd.mojo'],
           (v / 'out' / out_key('d.mojo') / '0' / 'compile.log').is_file()),
          ((0, ['a.mojo', 'b.mojo', 'e.mojo'], False, 0),
           ['versions: c.mojo: its 1 rows left out, its outputs lacking c.ll (compiled '
            'again by the next compile)',
            'versions: d.mojo: its 1 rows left out, its outputs lacking compile.log (compiled '
            'again by the next compile)'], [('sm_80', '0', 'yes', '0')], True))
    # a migration with a built row's listed per-kernel file cut short (empty: a.mojo's
    # a_k.nvptx.ll) and one missing (e.mojo's e_k.nvptx.ll, its row made built): their
    # classification agrees before and after the move, and the commit leaves them out by the
    # compile step's own list and check (`required`, `lacking`), printed with the file each
    # lacks, as c.mojo's missing host file and d.mojo's missing log; the next compile
    # compiles the four again
    v = o / 'versions_cut'
    shutil.copytree(o / 'versions_base', v)
    (v / 'out' / out_key('a.mojo') / 'a_k.nvptx.ll').write_text('')
    (v / 'compile.tsv').write_text((v / 'compile.tsv').read_text().replace(
        'e_k.nvptx.ll\t-\tno', 'e_k.nvptx.ll\t-\tyes'))
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        got = (cmd_versions(v), sorted({c['path'] for c in read_tsv(v / 'compile.tsv')}),
               cmd_compile(vsrc, v, str(fake), 60, cores, idle))
    check('versions: a built row whose listed per-kernel file is empty or missing left out',
          (got, [x for x in said.getvalue().splitlines() if 'left out' in x][:4],
           sorted((c['path'], c['dir']) for c in read_tsv(v / 'compile.tsv'))),
          ((0, ['b.mojo'], 0),
           ['versions: a.mojo: its 1 rows left out, its outputs lacking a_k.nvptx.ll (compiled '
            'again by the next compile)',
            'versions: c.mojo: its 1 rows left out, its outputs lacking c.ll (compiled '
            'again by the next compile)',
            'versions: d.mojo: its 1 rows left out, its outputs lacking compile.log (compiled '
            'again by the next compile)',
            'versions: e.mojo: its 1 rows left out, its outputs lacking e_k.nvptx.ll (compiled '
            'again by the next compile)'],
           [('a.mojo', '0'), ('b.mojo', '0'), ('b.mojo', '0'), ('c.mojo', '0'), ('d.mojo', '0'),
            ('e.mojo', '0')]))
    # the compile step reads a file's rows against the same list (`required`): a migrated
    # built row whose host file is gone (a.mojo's a.ll, after the uninterrupted migration
    # above) is not final; the step names it and compiles a.mojo again, its rows replaced
    v = o / 'versions_host'
    shutil.copytree(o / 'versions_none', v)
    (v / 'out' / out_key('a.mojo') / '0' / 'a.ll').unlink()
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        got = cmd_compile(vsrc, v, str(fake), 60, cores, idle)
    check('compile: a migrated built row whose host file is missing compiled again',
          (got, [x for x in said.getvalue().splitlines() if ' lacks ' in x],
           [(c['arch'], c['exit'], c['built'], c['dir']) for c in read_tsv(v / 'compile.tsv')
            if c['path'] == 'a.mojo']),
          (0, ['compile: a.mojo: its rows\' directory lacks a.ll; compiled again as a file '
               'with no rows, its rows replaced when its new rows are committed'],
           [('sm_80', '0', 'yes', '1')]))
    return {}
