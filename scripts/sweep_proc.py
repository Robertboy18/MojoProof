"""A compile's target, command, process and log (scripts/safe_sweep.py, which imports every name
of this module, its steps and its self-test reading them there): the target a source path is
compiled for and the retry a log asks for (`ARCH_RULES`, `arch_of`, `retry_arch`, `amd_only`), the
box's load (`box`), the compile's command line (`compile_cmd`), and its child process: run in
its environment (`compile_env`, sweep_deps.py) in a session of its own under a SIGTERM the step
records, not handles (`Stop`, `SIGTERMS`, `stopped`, `take_term`, `session`, `end_session`,
`run_compile`). The docstring of safe_sweep.py says how the compile step uses them."""
import os
import pathlib
import re
import signal
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sweep_deps import compile_env  # noqa: E402


ARCH_RULES = [
    (re.compile(r'amd|mi300|mi355|rdna|cdna|apple|metal|hip_', re.I), None),
    (re.compile(r'sm100|sm_100|blackwell|b200|tcgen05|umma|sm120|gb10|rtx5090', re.I), 'sm_100a'),
    (re.compile(r'sm90|sm_90|hopper|h100|wgmma|tma|cluster|multistage', re.I), 'sm_90a'),
]


def arch_of(path: str) -> str | None:
    """The target a test file is compiled for, from its path: None (not compiled: an AMD or Apple
    test) for a path naming those targets, `sm_100a` for one naming Blackwell, `sm_90a` for one
    naming Hopper, its TMA or clusters, or the multistage GEMM (as the corpus's rows were),
    `sm_80` otherwise."""
    for pat, arch in ARCH_RULES:
        if pat.search(path):
            return arch
    return 'sm_80'


CONSTRAINT = re.compile(r'note: constraint failed: ([^\n]*)')


INTRINSIC = re.compile(r'Cannot select: intrinsic %llvm\.nvvm\.([\w.]+)')


# The lowest target whose PTX ISA 9.5 Target ISA Notes admit the instruction of an NVVM intrinsic
# the backend cannot select, by the start of the intrinsic's name (the dot after it included)
INTRINSIC_TARGET = [
    # fence.proxy.tensormap::generic.{acquire,release}: section 9.7.15.4 (membar / fence), Target
    # ISA Notes: the .to_proxykind::from_proxykind qualifier, and the .acquire and .release
    # qualifiers of fence, require sm_90 or higher
    ('fence.proxy.tensormap_generic.', 'sm_90a'),
    # mbarrier.arrive.expect_tx: section 9.7.15.16.16 (mbarrier.arrive), Target ISA Notes: the
    # qualifier .expect_tx requires sm_90 or higher
    ('mbarrier.arrive.expect.tx.', 'sm_90a')]


TARGET_NAME = re.compile(r'\bsm[ _]?(\d{2,3})|\b(blackwell)\b|\b(hopper)\b|(cluster launch)', re.I)


def retry_arch(log: str, arch: str) -> str | None:
    """The next target of a compile that failed at `arch`, read from its log: the
    first `note: constraint failed:` text of `log` (the constraint the first error's note chain
    ends at), the targets it names (`TARGET_NAME`: `SM<n>`, `SM <n>`, `sm_<n>` as the number
    `n`, Blackwell as 100, Hopper and a cluster launch, which NVIDIA targets support from SM90
    on, as 90), the smallest of those numbers above `arch`'s: `sm_100a` for 100 or more, else
    `sm_90a`; None when the log has no such note, the note names no newer NVIDIA target (an AMD
    or Apple constraint, a build flag), or that target is `arch`. A log with no such note: the
    target `INTRINSIC_TARGET` gives the first intrinsic of its `Cannot select: intrinsic` lines
    when that is newer than `arch` (a retry there, not a prediction that the file builds), else
    None (an intrinsic the table does not name gives no retry)."""
    m = CONSTRAINT.search(log)
    have = int(re.sub(r'\D', '', arch))
    if not m:
        i = INTRINSIC.search(log)
        to = next((t for p, t in INTRINSIC_TARGET if i and i.group(1).startswith(p)), None)
        return to if to and int(re.sub(r'\D', '', to)) > have else None
    named = [int(t.group(1)) if t.group(1) else 100 if t.group(2) else 90
             for t in TARGET_NAME.finditer(m.group(1))]
    newer = [n for n in named if n > have]
    if not newer:
        return None
    to = 'sm_100a' if min(newer) >= 100 else 'sm_90a'
    return None if to == arch else to


AMD_NAME = re.compile(r'\b(?:amd(?:gpu)?|cdna\d*|rdna\d*|mi\d{3}x?|apple|metal)\b', re.I)


NVIDIA_NAME = re.compile(r'\b(?:nvidia|cuda|ptx)\b', re.I)


def amd_only(log: str) -> str | None:
    """The constraint by which a file compiled for an NVIDIA target is an AMD or Apple test,
    read from its compile log `log`: the first `note: constraint failed:` text of `log` (the
    one `retry_arch` reads) when it names an AMD or Apple target (`AMD_NAME`: AMD, AMDGPU,
    CDNA, RDNA, an MI<n> part, Apple, Metal, in any case) and no NVIDIA one (`TARGET_NAME`, or
    `NVIDIA_NAME`: NVIDIA, CUDA, PTX); else None (no such note, or a note that names no AMD or
    Apple target or also an NVIDIA one). A path that names those targets is not compiled at all
    (`arch_of`); this is the same test for the files whose path does not say so."""
    m = CONSTRAINT.search(log)
    if not m or not AMD_NAME.search(m.group(1)):
        return None
    return None if TARGET_NAME.search(m.group(1)) or NVIDIA_NAME.search(m.group(1)) else \
        m.group(1).strip()


def box() -> tuple[int, float]:
    """The available memory in GB (`free -g`) and the busy percentage (100 minus mpstat's idle over
    5 s)."""
    free = subprocess.run(['free', '-g'], capture_output=True, text=True).stdout
    mp = subprocess.run(['mpstat', '5', '1'], capture_output=True, text=True).stdout
    free, mp = free.split('\n')[1].split(), mp.strip().split('\n')[-1]
    return int(free[6]), round(100.0 - float(mp.split()[-1]), 1)


def compile_cmd(mojoc: str, out: pathlib.Path, file: pathlib.Path, arch: str,
                cores: str) -> list[str]:
    """The command line of one compile: `<mojoc.sh> <out> <file> <arch> -I <the file's
    directory>` (mojoc.sh passes the arguments after its third to `mojo build`, whose `-I <PATH>`
    appends a directory to those searched for imported Mojo files: mojoc.sh compiles a copy of the
    file in <out>, so without it a module beside the test is not found) under `taskset -c <cores>`
    and `/usr/bin/time -v`, the directory absolute."""
    return ['taskset', '-c', cores, '/usr/bin/time', '-v', mojoc, str(out), str(file), arch, '-I',
            str(file.resolve().parent)]


class Stop(Exception):
    """A SIGTERM to the compile or the attempt step, raised where the step next looks
    (`stopped`), never by the signal's handler, which only records the signal (`SIGTERMS`): so no
    SIGTERM interrupts the start of a child before the step holds it (`Popen`'s return) or a file
    between two attempts or two rows."""


SIGTERMS: list[int] = []


def stopped() -> None:
    """Raises `Stop` when the step's handler has recorded a SIGTERM (`SIGTERMS`)."""
    if SIGTERMS:
        raise Stop()


def take_term(mask: set) -> None:
    """With SIGTERM blocked, takes a pending SIGTERM (`sigtimedwait`) as recorded (`SIGTERMS`),
    unless the signal mask the step found (`mask`, which it restores as it ends) blocks SIGTERM:
    a SIGTERM its caller blocks is none of the step's, left pending for the caller."""
    if signal.SIGTERM not in mask and signal.sigtimedwait([signal.SIGTERM], 0) is not None:
        SIGTERMS.append(signal.SIGTERM)


def session(sid: int) -> list[tuple[int, int]]:
    """The processes of session `sid` (zombies included), (pid, process group) each, read from
    /proc/<pid>/stat (the fields after the command's closing parenthesis: state, parent, group,
    session)."""
    out = []
    for d in os.listdir('/proc'):
        if not d.isdigit():
            continue
        try:
            st = pathlib.Path('/proc', d, 'stat').read_text()
        except OSError:
            continue
        f = st[st.rindex(')') + 2:].split()
        if int(f[3]) == sid:
            out.append((int(d), int(f[2])))
    return out


def end_session(p: subprocess.Popen) -> None:
    """Ends the child `p`, started in a session of its own (`start_new_session`, so the session's
    id is its pid), with everything it started: SIGTERM to each process group of that session by
    its id (mojoc.sh's `timeout` runs the compile in a group of its own, in the session), then
    SIGKILL to the groups left after 10 s; returns when `p` is reaped and the session has no
    process left (a killed process whose parent died is reaped by the system), or after a further
    10 s."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        for g in sorted({g for _, g in session(p.pid)}):
            try:
                os.killpg(g, sig)
            except ProcessLookupError:
                pass
        t = time.time()
        while time.time() - t < 10 and (p.poll() is None or session(p.pid)):
            time.sleep(0.1)
        if p.poll() is not None and not session(p.pid):
            break
    p.wait()


def run_compile(cmd: list[str], timeout: float) -> tuple[int | None, str]:
    """Runs one compile's command line in a session of its own, in the compile's environment
    (`compile_env`, sweep_deps.py: no `PYTHON` variable but two), and returns (its exit, its
    standard output then its standard error); the exit is None when it was still running after
    `timeout` seconds (the budget's end). On every return, and on an exception, it ends the child's
    session (`end_session`), so a process the child left behind, holding no pipe, does not
    outlive it. A SIGTERM recorded before the start starts nothing (`stopped`); one recorded
    from the start on is seen within a second of waiting, when the child and its session are
    ended and `Stop` is raised (the handler raises nothing, so the child is held from `Popen`'s
    return on); one recorded while the child ends is the caller's to see (`cmd_compile` looks
    before it commits a file's rows)."""
    stopped()
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         start_new_session=True, env=compile_env())
    end = time.time() + max(timeout, 0.1)
    out = err = None
    try:
        while out is None and not SIGTERMS and time.time() < end:
            try:
                out, err = p.communicate(timeout=min(1.0, max(end - time.time(), 0.01)))
            except subprocess.TimeoutExpired:
                pass
    finally:
        end_session(p)
        if out is None:
            p.communicate()
    if out is None:
        stopped()
        return None, ''
    return p.returncode, out + err
