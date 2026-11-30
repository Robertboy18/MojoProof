# The spec-free kernel theorem (`Kernel.Safe`) and the sweep of Modular's GPU tests

Lean: MojoProof/Kernels/Safe.lean (`MojoProof.Sem.Kernel.Safe`, `Kernel.Safe.of_sound`); the
instance at `vector_addition` in MojoProofTest/SafeVadd.lean; the spec-free mode in
MojoProof/Kernels/SafeCmd.lean (`Kernel.safe_of_admits`, `Kernel.safe_of_walks`, `mojo_safe`) with
the walks of MojoProof/Sym/Walk.lean (`coversTable`, `walk_covers`), its address check
in MojoProof/Kernels/Apart.lean (`Kernel.Apart`, `Kernel.sound_apart`), tested in
MojoProofTest/SweepSafe.lean. Scripts: scripts/safe_sweep.py (the
sweep's order, compile, keep, corpus and table steps), scripts/SafeSweep.lean (its attempt),
scripts/L3Programs.lean (the kinds table roadmap/llvm-ir/kinds.tsv). Table:
roadmap/kernels/sweep.tsv. Corpus: tests/sweep/.

**Scope.** `Kernel.Safe` is defined for every program, kernel, launch, arguments, memory,
admission and observation; `Kernel.Safe.of_sound` is proved for all of them and every relation.
The theorems of MojoProofTest/SafeVadd.lean are about `vector_addition` (tests/corpus/vadd/)
only. `Kernel.safe_of_admits` is proved for every flag `contract`, program, kernel, list of
paths that `coversEntryWith contract` accepts, launch, arguments and memory, and
`Kernel.safe_of_walks` for every flag, program, kernel, table that `coversTable contract`
accepts, fuel, launch, arguments and memory; the theorems `mojo_safe` adds are about the
one kernel it is given, and those at a launch (`n.safe_at`, `n.apart`, `n.obs`) about that
launch, one address choice and one oracle only. `Kernel.Apart` and `Kernel.sound_apart` are for
every program, kernel, launch, arguments and memory with no block from its `next` on; no theorem
says that some choice passes the address check at every launch (below, under The address check:
the plan).
The sweep is one compile of the files under `max/kernels/test/gpu` and `max/examples` of
modular/modular at one commit, with one Mojo nightly, up to the time budget of its round; the
table says which files it reached. It proves no theorem: its outcome is that of the attempt, and
its last column names the theorems a test module supplies for the row's file, apart from the
outcome.

## Statement

`Kernel.Safe prog fn L args m adm obs` is `MojoProof.Sem.Kernel.Sound prog fn L args m adm obs
(fun _ => True)`: soundness at the relation that holds of every output. Unfolded: for every
address choice `ch` and oracle family `ω` with `adm ch ω`, `Grid.start` returns `.ok (g, c)` and
`MojoProof.Sem.Grid.Sound L c g obs (fun _ => True)` holds, that is:

| field of `Grid.Sound` | what it says of every grid reachable from `g` |
|---|---|
| `safe` (`MojoProof.Sem.Grid.Safe`) | no step faults: no undefined behavior, out-of-bounds or dead access, or unsupported instruction |
| `raceFree` (`MojoProof.Sem.Grid.RaceFree`) | its trace has no data race |
| `kept` (`MojoProof.Sem.Grid.Kept`) | the promise of every `!invariant.load` is kept |
| `progress` (`MojoProof.Sem.Grid.Progress`) | a grid with a thread that has not returned has a step (no barrier deadlock) |
| `terminates` (`MojoProof.Sem.Grid.Terminates`) | every execution is finite, under every schedule |
| `determinate` (`MojoProof.Sem.Grid.Determinate`) | the grids in which every thread returned agree on `obs` |
| `post` | each of those grids has an observation (`obs` is `some y`) |

`MojoProof.Sem.Kernel.Sound.exists_obs` applies to it as to any soundness theorem: at an admitted
choice, some complete run is observed (`Kernel.Obs`), and the relation, `True`, holds of it.

What it does not say: anything of the observed value. No elementwise sum, product or error
bound, and no relation between the inputs and the output; those are `Kernel.Sound` at a relation
that depends on its argument, and the kinds table calls such a theorem `correct`.

`Kernel.Safe.of_sound`: `Kernel.Sound prog fn L args m adm obs R` gives `Kernel.Safe prog fn L
args m adm obs`, for every `R`. So every kernel theorem of the library gives its spec-free
statement; MojoProofTest/SafeVadd.lean does it at `Kernels.vadd.correct`.

## Premises, launch family, admission, observation

A spec-free theorem has the premises of the kernel it is about, in the form of the kernel
theorems (docs/proofs/kernel.md): a valid launch (`Launch.Valid`) and the shape the kernel
supports (for `vector_addition`, grid and block of side 1 in `y` and `z`), the arguments
(`Kernels.vadd.args a b out n`), and a memory with the buffers the arguments point to
(`Map2.Pre`). It does not need the inputs' values: the premise that gives the output's
specification (`x` and `y` the tensors at `a` and `b`) is kept only because `Kernels.vadd.correct`
takes it; a theorem proved directly from the symbolic run would not.

The admission `adm` is the set of address choices and oracle families the theorem is for.
`vadd_safe` admits all of them (`fun _ _ => True`): `Kernels.vadd.correct` is for one oracle
family `ω` (its admission is `fun _ ω' => ω' = ω`), and `vadd_safe` applies it at each.

The observation is that of the kernel theorem: for `vector_addition`, the blocks
(`fun m => some m.blocks`). An observation that does not depend on the memory (a constant) would
make `determinate` trivial; the witness rule refuses one (below).

## Witness

A spec-free theorem is counted when it has a witness that L3Programs accepts
(scripts/L3Programs.lean, `witnessOf`). The witness form is

```lean
theorem w : L.Valid ∧ ∃ y, Kernel.Obs prog fn L args m obs ch ω y ∧ Q y :=
  ⟨Launch.Valid.of_valid (by decide), Kernel.Sound.exists_obs (T a₁ … aₙ) …⟩
```

with the same closed launch `L` in both conjuncts, read by its syntax (no `abbrev` or `def`
around the statement), no premise, and only binders whose types have an `Inhabited` instance in
the empty context (the address choice and the oracle family do). The observation must depend on
its argument. `w` credits the theorems its soundness proof applies: `T`, and through a
conversion (one `GPUProof.Kernel.Sound` premise at the same program, function, launch,
arguments, memory, admission and relation, the observations corresponding as in
`Kernel.Sound.of_sig`, the premise used by the proof) or an instance (a proof that is another
theorem applied) the theorems below it; a case split, `match`, `if` or bridge ends the chain.
`L.Valid` rules out a launch with no thread, where every kernel is sound for any relation of the
initial memory.

A witness credits a theorem only with **the address check**: the observation is the blocks
(`fun m => some m.blocks`) and `Q y` has the conjunct `Kernel.Apart w y` at the program's pointer
widths (`w := fun a => (prog.layout.ptr a).1`), so the observed run's blocks pass the check
(below, under The address check). A witness at the relation `fun _ => True` (`Kernel.Safe`'s) with
no check is refused: at a choice whose blocks overlap (the constant `0` puts every block at address
0) every spec-free statement observes a run, which says nothing of the kernel on a machine; and a
kernel theorem's witness at a memory whose blocks overlap shows its relation of a run no allocator
gives. So a witness without the check credits nothing, whatever its relation: witnesses.tsv's third
column, `check`, is `apart` for a witness with the check and `-` otherwise, and a kernel card's L2
evidence (scripts/roadmap_status.py), a proved kernel (scripts/roadmap_llvm.py), the L3 and L4
levels (evidence.tsv, scripts/L3Programs.lean) and the sweep's theorem column read only the rows
with `apart`.

So `mojo_safe`'s `n.obs` (with `n.apart` in its chain, at `Kernel.SepChoice`) credits `n.apart`
and `Kernel.sound_apart`; `n.safe_at` and `n.safe`, which no witness applies, are credited by no
witness. `vadd_safe_obs23` (MojoProofTest/SafeVadd.lean) is in the witness form at the relation
`True`, so it is no witness: its memory `mem5` (MojoProofTest/ElemObs.lean) places the two inputs'
blocks on common bytes of the global space, which the check refuses at every choice, so
`vadd_safe` and `vadd_safe23` have no witness. `MojoProofTest.SweepSafe.vaddS.obs` is the checked
witness at `vector_addition` (kernel22's launch, arguments and memory at `Kernel.SepChoice`).

## The spec-free mode (`mojo_safe`)

`mojo_safe n := P fn` proves `Kernel.Safe` of kernel `fn` of program `P` from the function
alone, with no specification and no hand-written proof line (MojoProof/Kernels/SafeCmd.lean).

- **What is proved, and for which launches, arguments and memories.** `n.safe`: for every
  launch `L`, arguments `args` and memory `m` whose pointer bytes are known (`Mem.BytesIn`),
  `Kernel.Safe P fn L args m (Kernel.Admits false P fn L args m paths) (fun m => some m.blocks)`,
  at the kernel's paths `paths` (`Kernel.Admits true` with `contract`). It is one application of
  the library theorem `MojoProof.Sem.Kernel.safe_of_admits`, proved once for every flag, program,
  kernel and list of paths that `coversEntryWith` accepts at that flag, at the `covers` theorem
  of the kernel. With `walk F` (a kernel with loops) it is `Kernel.safe_of_walks` instead (Loops,
  by walks, below).
- **The parameter clauses** are derived from `fn.params` (`MojoProof.Sym.clausesFor`): a
  `byval` buffer struct (`Param.buffer`) is a `reads` clause, an integer (`Param.scalar`) a
  `scalars` clause, a plain pointer (`Param.pointer`) a `pointers` clause, parameter `i` named
  `p<i>`, and any other parameter an error naming it. Outside `map2` and `mat`, `mojo_kernel`
  checks `reads` and `writes` alike, so every buffer is a `reads` clause. The command runs
  `mojo_kernel n := P fn <clauses>` (the summaries `n.b<i>`, the paths `n.paths`, `n.covers` by
  `decide +kernel`, `n.sound_of`, and, for a constant `fn` in a program with no globals and no
  launch limit, `n.args`, `n.starts`, `n.sound`), unless the environment has a `covers` theorem
  of the same program and kernel (`coversEntry P fn _ = true`, the same terms), which it uses
  instead; `n.safe` likewise is not added when a theorem `safe` of the same statement exists.
  So `mojo_safe` at `Kernels.vadd` uses `Kernels.vadd.covers` and adds no second copy of its
  summaries. A kernel that `mojo_kernel` refuses (a block outside the fragment, a loop) is an
  error with `mojo_kernel`'s message.
- **The admission** `Kernel.Admits P fn L args m paths ch ω` (`Kernel.admits … = true`) is a
  test that the kernel decides by evaluation at one concrete launch, arguments, memory, address
  choice and oracle at a time. It is no closed form of the choices and oracles it admits: it
  names no footprint of the addresses a run touches and no family of launches, arguments or
  memories, so `n.safe` says something of a launch only where the admission is shown true
  there (`n.safe_at`, by evaluation). It holds when
  the start succeeds with grid `g` and contexts `c`; each thread in turn, from the
  memory the threads before it left (`Kernel.mems`), has a path of `paths` that `Ret.check`
  accepts (`MojoProof.Sym.Kernel.check`: the obligations of every block of the path, the exits
  between them, `ret`, and the last block's effects); and the trace of the memory the threads
  leave has no data race (the core's `GPUProof.racy` at `MojoProof.Sem.sig` is false) and keeps
  the promise of `!invariant.load` (`GPUProof.kept`). The first part is the conjunction of the
  block summaries' obligations over the threads, each at its own entry valuation; race freedom
  adds a condition on pairs of threads that no per-thread obligation states: no two threads'
  accesses to one cell, one a write, in the trace of that serial run. It is not a symbolic
  footprint: the conditions are evaluated at a concrete valuation, not stated of the launch's
  sizes.
- **The observation** is the blocks (`fun m => some m.blocks`), so `determinate` says every
  schedule ends with the same memory contents.
- **At one launch.** `mojo_safe n := P fn at L args m ch ω hm hf` (`hm : m.BytesIn m.Known`,
  `hf : m.FreeAbove`) first evaluates `Kernel.firstFail` there, then the address check
  (`Kernel.apartWhy`). When both pass it adds `n.safe_at`,
  `Kernel.Safe P fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)`, by
  `Kernel.Safe.narrow` from `n.safe` with the admission decided by `decide +kernel`; `n.apart`,
  `Kernel.Sound P fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)
  (Kernel.Apart (fun a => (P.layout.ptr a).1))`, by `Kernel.sound_apart` with the admission and
  the check decided by `decide +kernel`; and the witness `n.obs : L.Valid ∧ ∃ y, Kernel.Obs P fn
  L args m (fun m => some m.blocks) ch ω y ∧ Kernel.Apart (fun a => (P.layout.ptr a).1) y` (the
  witness form above, with the check: `Launch.Valid.of_valid (by decide)` for the launch, any
  closed launch, and `Kernel.Sound.exists_obs` at `n.apart`). The heartbeat limit of one
  declaration (`maxHeartbeats`, in thousands; 200,000 by default, which the library keeps) is
  compared with two counts: the elaborator's, the small allocations since the declaration's
  start, the kernel's in a `decide +kernel` included, at the elaborator's own checks only, none of
  which runs inside the kernel; and the kernel's, the count of its own type checker's steps, as
  it goes (past the limit, `(kernel) deterministic timeout`). In `n.safe_at` and `n.apart` no
  check of the elaborator follows the decision (`n.apart` passes `Kernel.sound_apart`'s `hfn` as
  the term `rfl`, not by its default, the tactic `rfl`), so there the limit bounds the
  elaborator's work and the kernel's steps, not the kernel's allocations. In a scratch file
  (`lake env lean`), the `decide +kernel` of a sum of 20,000 ones fails in the kernel at a limit
  of 20 and passes at 2,000, where followed by `by trivial` it fails at the elaborator's check
  (the measurements at the naive matmul: `naiveW2`, below). The choice `ch` is the witness's;
  the tests take the separating choice `Kernel.SepChoice` (below). When the
  admission does not hold, the command fails with the first obligation left, and adds
  nothing after `mojo_kernel`'s declarations: `the start faults: <fault>`; `thread <k>: block
  %<name>: obligation <i> of <n> (<what it says>) does not hold: <fault>`, the first thread none
  of whose paths is a `Ret` and the first block and obligation on its paths that fails (or `its
  effects fault`, or `none of the kernel's paths is the one the thread follows`); `race
  freedom: the trace of the threads, run in turn, has a data race (GPUProof.racy)`; or the
  broken `!invariant.load` promise (`GPUProof.kept`). When the admission holds and the check
  does not, it fails with `mojo_safe: the addresses at the choice <ch> fail the address check at
  <L>: <why> (<fn>)`, the first block that does not fit (past its space's end, larger than the
  largest signed index, of a space the check does not know, or holding the generic address 0) or
  the first two blocks that are not apart (an overlap one thread can access, two window bases
  of one space, or a window's range over another window's or over a generic or global block),
  and adds nothing either.
- **What it does not cover.** A kernel with a loop without `walk F`: `mojo_kernel` stops at the
  loop's block, the obligation left being its invariant (with `walk F`, below). A block outside the
  checker's fragment at the `alloca` flag off and the chosen `contract` flag (a warp shuffle, a
  barrier, `fcmp`, `lifetime.start`, `alloca`, and `fmul contract` without `contract`):
  `Kernel.safe_of_admits` is at `coversEntryWith contract`, and `MojoProof.Sym.Kernel.sound_eval`,
  which it applies, is at the `alloca` flag off. With the flag on (`summarizeAt true`, as the
  sweep's attempt runs it at its step 2, below), the block checker takes `alloca` and the lifetime
  markers: a call of `llvm.lifetime.start.p0` or `llvm.lifetime.end.p0` with one argument, no
  call-site attributes and no fast-math flags, of a declaration whose parameter is not a vector and
  has only attributes with arguments (the corpus's `captures(none)`), is the effect `SEff.live`
  (MojoProof/Sym/Term.lean), the semantics' rule for the marker: the pointer's block made live with
  undefined bytes (`start`) or dead (`end`) by `Mem.setLive` when the thread owns it, a poison
  pointer leaving the memory as it is, and any other value or owner a fault. The statement case
  tests the call by `SState.lifeAt` (MojoProof/Sym/Checker.lean), as the segment checker does, and
  the case of `SState.stmt_sound` (MojoProof/Sym/Block.lean) is by `exec_lifetime`
  (MojoProof/Sym/Exec.lean). An access to a block outside its lifetime is then a fault of the
  summary's obligations at the launch, as in the semantics: a `load` after `lifetime.end` or a
  `store` before `lifetime.start` (MojoProofTest/SymLifetime.lean, which also runs the interpreter
  on each test). No theorem of the mode is at the flag on, so a kernel with an `alloca` or a marker
  stays outside it. A family of launches (every count `n`): the admission is not reduced to a
  formula of `n`; each instance is decided, at one choice and one oracle. And `n.safe` alone does
  not show its admission is satisfiable, nor that an admitted choice passes the address check: that
  is `n.obs`, at one launch and one choice.

Tests (MojoProofTest/SweepSafe.lean): the two `bitonic_global_step` files of tests/sweep whose
kernels are in the fragment (`True`, the files' `sgt`, and `False`, `slt`; both have
`"nvvm.maxntid"="256"`, so `mojo_kernel` adds no `n.starts` for them), each safe at 2 blocks of 4
threads on 8 values with partner distance 1 and run length 2 at the separating choice
(`bitonicT.safe_at`, `bitonicF.safe_at`, `bitonicT.apart`, `bitonicF.apart`, `bitonicT.obs`,
`bitonicF.obs`); `vector_addition` at `kernel22`'s launch, arguments, memory and oracle
(MojoProofTest/Kernel.lean) at the separating choice (`vaddS`). At the constant choice 0, which
the earlier statements used, the kernels are safe too (`bitonicT_safe_zero`,
`bitonicF_safe_zero`, `vadd_safe_zero`, the last `Kernel.Safe.of_sound kernel22` by `rfl`, with
`bitonicT_obs_zero` and `bitonicF_obs_zero` in the witness form at the relation `True`), but the
command refuses that choice (`#guard_msgs`), naming the pair, and the check is false there
(`decide +kernel`): for the bitonic step the value buffer (block 1, 64 bytes at 16) and thread
0's `byval` copy of its first argument (block 5, 16 bytes at 8), for `vector_addition` thread
0's two `byval` copies (blocks 6 and 7, both 8 bytes at 8). A negative twin of the admission
for each kernel, refused with the obligation named (`#guard_msgs`) and its admission false
(`decide +kernel`): `bitonic_global_step` at partner distance 4 with four values for a count of
8 (thread 0 loads value 4: `block %34: obligation 0 of 7 (a branch condition evaluates to a
word) does not hold: undefined behavior: access out of bounds`), and `vector_addition` with its
output one cell after its first input, in the first input's block (`race freedom: …`). And
`Launch.Valid.of_valid` at a launch of `2 × 3 × 4` blocks of `8 × 4 × 2` threads, with the
test false at a block 65 threads deep (the limit in `z` is 64) and at one of `16 × 16 × 8`
threads (2048, over 1024).

## The address check (`Kernel.Apart`)

A run of the semantics is at one address choice `ch`: `Mem.alloc` gives a block the addresses
`a` and `g` times its alignment, modulo its space's size, in its own space and in the generic one,
where `a` and `g` are two values of the choice (`Grid.start`: block of threads `b`'s shared memory
reads `ch (Nat.pair (b + 2) i)`, thread `n`'s `byval` copies `ch (Nat.pair 0 (Nat.pair n i))` and
its `alloca`s `ch (Nat.pair 1 (Nat.pair n j))`). `Kernel.Safe` and every `Kernel.Sound` are for
every choice the admission admits, so a choice a machine never makes is admitted too, and the
semantics still runs there: at the constant choice 0 every block is at address 0, and both kernels
of the tests run, are safe and are observed there. A witness at such a choice shows a run of the
semantics, not one a machine can make. The address check `Kernel.Apart w bs`
(MojoProof/Kernels/Apart.lean), at the pointer widths `w` by address space, is a test of the
blocks' fields that the placements a machine makes pass:

- every block fits (`Block.fits`): its range ends below `2 ^ w space` in its own space and below
  `2 ^ w 0` in the generic one (`Block.ends`); its size is at most the largest signed index,
  `2 ^ (w - 1) - 1`, at both widths (`Block.sized`, below `2 ^ (w - 1)`; LangRef, "Allocated
  Objects", which allows a size equal to it, at the index width, which is the pointer width, as
  `Layout.parse` refuses another); and its space is one the check knows,
  generic (0), global (1), shared (3), constant (4) or local (5), with, in a window space, a generic
  address at least its own (`Block.known`). The parameter space (101) and every other are refused:
  the semantics makes no block of space 101, and PTX places its window inside the global one. A
  block of bytes, of every space, does not hold the generic address 0 (`Block.nonnull`: LangRef,
  "Pointer Type", the null pointer of space 0 points to no object; a shared, constant or local
  block is reached through the generic space too), while its own address 0 in another space is
  allowed;
- two blocks at different numbers that one thread can access at once (`Owner.meets`) share no byte
  in their space when it is one space, and none in the generic space (`Block.disjoint`, at
  `Block.gen`, the address `Mem.addr` reads for a generic pointer). The pairs are those the PTX
  ISA's state spaces give (section 5.1, "State Spaces", Table 6): global memory is every thread's,
  so a block owned by all meets every block; shared memory is one CTA's, so two blocks of one CTA
  meet; local memory is one thread's, so two blocks of one thread meet; a CTA's block and a
  thread's meet too (a block's fields do not say which CTA the thread is in, so the check counts
  them as meeting, which refuses more choices, not fewer);
- every two blocks, whatever their owners, are consistent with one window per space
  (`Block.windows`; section 6.4.1.1, "Generic Addressing": the shared, constant and local spaces
  are windows of the generic space, each at one window base, and global memory is the rest): two
  blocks of one window space have one window base (`Block.base`, the generic address less the own
  one), so two CTAs' shared blocks may share addresses but not bases; the generic range a window
  must cover for a block, from the base to the end of the block's own range (`Block.span`, through
  `Block.extent`, the size and at least 1, so it covers the address of a block of no bytes too),
  shares no byte with that of a block of another window space, nor with the generic range, at
  least one byte, of a block of the generic or the global space. So every block's address, of no
  bytes or not, is in its window's extent and outside the other windows and the global blocks.

So the blocks of a run that passes are consistent with a placement of one window per space that
covers its blocks, the windows apart from each other and from every generic and global block. The
check does not say that the hardware's windows are that large (a window's size is not in the model),
that a global block's own address is its generic one, nor that a machine would choose these
addresses. Tests (MojoProofTest/ApartCheck.lean), each refusal with `Kernel.Apart.not_of_fits` or
`Kernel.Apart.not_of_apart`, and most with `Kernel.apartFail`'s text: two shared blocks of one CTA
at (own, generic) addresses `(16, 272)` and `(32, 544)`, which share no byte but need two window
bases; a `2 ^ 31`-byte global block at 32 bits, which ends below `2 ^ 32`; a global block inside
the shared window; a block of space 101; a one-byte block of space 0 at address 0, a one-byte
global block at 0 and a 4-byte shared block at own and generic address 0 (`Block.nonnull`); a
shared block of no bytes far up its window (own address 53248, base 4096) with a global block at
32768 inside that window, and a global block of no bytes at generic address 260 inside a shared
window from 256 (each by `Block.windows`). Accepted: a global block of no bytes at 0, a shared
block at own address 0 and generic 256, two CTAs' shared blocks at the same addresses, one CTA's
two shared blocks at one base, the shared block of no bytes with the global block at 65536 (past
its window), the global block of no bytes at 4096, and a global block added to two shared blocks
by `Kernel.Apart.insert`. And the check implies its two earlier forms, of 16642d6 (an `example`)
and of 8deffd1 (`MojoProofTest.ApartCheck.apart_earlier`), for every widths and blocks.

The check is on every block of the run's last memory, dead ones included. That suffices: no step
removes a block or changes its fields' addresses (`ret` sets its frame's blocks dead and keeps
them; for the mode's paths, with no `alloca`, `Kernel.mems_shape` proves that the threads' run
keeps the start's blocks at their shapes and adds none), so every two blocks that are ever live at
once in a run are two blocks of its last memory, and the check asks them to be apart. It asks more
than a machine needs (an allocator may give a dead block's bytes to a later one), so it may refuse
a choice a machine could make; it accepts no run with two blocks one thread can access at once on a
common byte, a block past its space's end or above the largest signed size, or two window bases of
one space. `Kernel.apartBelow` decides it below the start memory's `next`; `Kernel.Apart.of_below`
gives `Kernel.Apart` when no block is numbered from there on (`Mem.FreeAbove`, kept by
`Grid.start` and, with no `alloca` on the paths, by every thread's run: `Kernel.mems_free`,
`Kernel.mems_shape`).

The separating choice is defined once, `Kernel.SepChoice`; the tests take it, and `mojo_safe`
takes the witness's choice, whatever it is, and decides the check there. At an index `Nat.pair
(b + 2) x`, CTA `b`'s shared memory (`Grid.start`: `x = 0` and `1` the dynamic block's own and
generic addresses, `x = 2 j + 2` and `2 j + 3` internal shared global `j`'s), it is `(x / 2 + 1) *
2 ^ 16`, plus `2 ^ 48` for odd `x`: every CTA's shared blocks at own addresses `65536`, `131072`,
… and window base `2 ^ 48`, times their alignment; at every other index `i` (the threads' `byval`
copies and `alloca`s) it is `(i + 1) * 2 ^ 12`. The index is split by `Kernel.unpair`, by
`Kernel.sqrtBits`, a square root by 64 bits that the kernel reduces (Mathlib's `Nat.unpair` uses
`Nat.sqrt`, by well-founded recursion); the tests compare it with `Nat.unpair` below 1000 only.
Both forms hold only at indices below `2 ^ 128`, where the root has at most 64 bits: from `2 ^ 128`
on, the root is cut at `2 ^ 64 - 1`, and an index may take the other branch, as `Nat.pair 0 (2 ^
64) = 2 ^ 128` (a `byval` copy's index) does: `Kernel.unpair` gives `(2 ^ 64 - 1, 2 ^ 64)`, so the
choice there is the shared form `(2 ^ 63 + 1) * 2 ^ 16` (MojoProofTest/ApartCheck.lean, by
`decide`). The check of a run is decided at the addresses the choice gives, so a run it accepts
is unaffected. At
8deffd1 the choice was `fun i => (i + 1) * 2 ^ 12` at every index: CTA 0's dynamic shared block,
of no bytes, had own address 28672 and generic 32768, base 4096, its window from 4096 holding
thread 0's first `byval` copy (8 bytes at 32768) of `vector_addition` and the bitonic step, which
the check of 8deffd1 accepted only because a block of no bytes needed no window. It is no
allocator: at two alignments two choices can give one address (choice 0 at alignment 2 and choice
1 at alignment 1 both give 8192), and shared blocks of two alignments get two window bases.

What is proved: `Kernel.sound_apart`, for every program, kernel, paths `coversEntry` accepts,
launch, arguments, memory with known pointer bytes and no block from its `next` on, and choice and
oracle at which `Kernel.admitsApart` holds (the mode's admission, the program's globals shared
ones, no `alloca` on the paths, and the check on the blocks the threads leave in turn): the kernel
is sound at that one choice and oracle for the relation `Kernel.Apart` at the program's pointer
widths, so every complete run there, under every schedule, ends with blocks that pass the check;
`Kernel.obs_apart`, one such run exists; `Kernel.apart_of_obs`, the check of any observed run there,
to add to a witness of another relation. At the tests' launches `n.apart` and `n.obs` are these.
`Kernel.Apart.insert`, for every widths, blocks that pass the check, number and block: a block that
fits and is apart from every block, both ways, set at the number, keeps the check (the first step
of the plan below). What is not proved: that some choice passes the check at every launch,
arguments and memory (the plan below); that `Kernel.SepChoice` does (it does not when a block
outside shared memory is larger than `4096` bytes times its alignment or a shared one than
`65536`, when the addresses wrap, or with shared blocks of two alignments); and the check for a
kernel with an `alloca` or a loop.

The witnesses, checked at their own launch, memory and choice (by `Kernel.apart_of_obs`, or by
evaluating `Kernel.apartFail` on their observed blocks):

- `vector_addition`'s `MojoProofTest.Kernel.kernel22` fails at the choice 0 (thread 0's two
  `byval` copies, blocks 6 and 7, both 8 bytes at 8) and passes at `Kernel.SepChoice`
  (`MojoProofTest.SweepSafe.vaddS.obs`);
- the elementwise kernels' witnesses `MojoProofTest.ElemSep.vadd_sep`, `vmul_sep` and `vsub_sep`
  (`Kernels.vadd.correct`, `Kernels.vmul.correct`, `Kernels.vsub.correct` and the thread-0 results
  `vadd_real`, `vmul_real`, `vsub_real`) pass at `Kernel.SepChoice`, on the memories `memS` and
  `memSV`, `Map2.mem` with block `i + 1` at address `32 (i + 1)` (`sepAddr` at alignment 16), by
  `Kernel.apart_of_obs` with `map2_free` (`Map2.mem` has no block from its `next` on, for every
  layout, inputs and addresses). MojoProofTest/ElemObs.lean's memory `mem5` fails at every choice
  (its blocks 1 and 2, the two inputs, overlap in the global space: the memory is given, not
  allocated), so its closed witnesses, the named theorems `vadd_obs23`, `vmul_obs23` and
  `vsub_obs23` (witnesses.tsv check `-`), credit nothing;
- MojoProofTest/GemvObs.lean's memory `n3` fails at every choice too (block 1, 32 bytes at 16, and
  block 2, 16 bytes at 32), and its kernel loops and has three `alloca`s per thread;
  MojoProofTest/NaiveStart.lean's `mem12` places its blocks 1 and 2 on common bytes, and its kernel
  loops over `K`. A run keeps those blocks, so neither can have the check at its memory; at
  another memory the check needs the run's blocks, and `Kernel.apart_of_obs` is at the mode's
  paths from the entry to `ret`, which these kernels' loops and `alloca`s are not, and no result
  gives the blocks for an evaluation of `Kernel.apartBelow`. So their witnesses have no check and
  credit nothing (the gemv and the naive matmul theorems have no L2 credit, the naive matmul no
  proved kernel);
- MojoProofTest/Theorem0.lean observes `fun _ => some ()`, no blocks, so its witness has no check.

A witness without the check credits nothing (above, under Witness).

### The universal theorem (plan)

The goal: one choice, computed from the program, kernel, launch, arguments and memory, at which
every run passes the check, so that a witness needs no evaluation of the check and a kernel theorem
gives the check at every launch it covers.

**What a launch allocates.** `Grid.start prog fn L args m ch ω` and the steps after it make these
blocks and no other (MojoProof/Sem/Grid.lean, `shared`; MojoProof/Sem/Thread.lean, `launchArgs`
and `exec`'s `alloca`), with `l := prog.layout`:

- per CTA `b`, the dynamic shared block, `L.dynShared` bytes of space 3 at the alignment `al₀`
  (the largest of the `external` shared globals', 1 with none), at the values
  `ch (Nat.pair (b + 2) 0)` and `ch (Nat.pair (b + 2) 1)`; and per `internal` shared global `j` of
  `prog.module.globals`, the size of its type, of space 3 at its alignment, at
  `ch (Nat.pair (b + 2) (2 j + 2))` and `ch (Nat.pair (b + 2) (2 j + 3))`;
- per thread `n`, a copy of each `byval` parameter `i` of `fn`, `l.size t` bytes of space 0 at
  `l.align t`, at `place (l.ptr 0).1 (l.align t) (l.size t) true (ch (Nat.pair 0 (Nat.pair n
  (2 i))))`. The start bounds these itself: `Func.byvalPlaced` refuses it when no address admits
  a copy (its size at least `2 ^ (w 0 - 1)`, or the lowest nonzero aligned address plus the size
  reaching `2 ^ w 0`);
- per thread `n` and step `k` that runs an `alloca` of type `T`, count `c` (1 when it has none)
  and alignment `al` (`l.align T` when it has none), a block of `c * l.size T` bytes of space
  `l.allocaSpace`, number `m.fresh n k`, at `ch (Nat.pair 1 (Nat.pair n (Nat.pair k 0)))` and
  `ch (Nat.pair 1 (Nat.pair n (Nat.pair k 1)))`. A thread runs `fn` and its callees, which `exec`
  finds by name in `prog.module.funcs` (the `call` case, `funcs.find?`). `Grid.start` does not
  ask that `fn` be one of `prog.module.funcs`, so a premise on the module's functions says
  nothing of `fn`'s own `alloca`s: the plan of 8deffd1, with `prog.noAlloca`, missed them. And
  nothing bounds an `alloca`'s size: an entry's `alloca [2147483648 x i8]` makes a block of
  `2 ^ 31` bytes, which fails `Block.sized` at 32-bit pointers at every choice, and the room test
  of 8deffd1 bounded only the launch's shared blocks.

So the premises test `fn` itself and the functions its calls reach, and bound every one of these
blocks by its size: the shared blocks and the `alloca`s by the room test, the copies by the start.

**The `alloca` rule** `Kernel.entryAllocas prog fn` (not defined), a test of the IR: every
`alloca` of `fn` is in its entry block (`fn.blocks[0]`), before the block's first call, with a
constant count; no branch or `switch` of `fn` targets the entry block's label (LangRef's rule
that the entry block has no predecessor, which the semantics does not check); and no function
that a call of `fn`, or of a function so reached, names (`prog.module.funcs.find?` at the name)
has an `alloca`, `fn` included when a call names it. Then a thread's run enters the entry block
once, at its first step (`Thread.start`: `pc := 0`, `k := 0`; `step` adds 1 to `k` per statement,
and no frame is pushed before the first call), so its `alloca` at position `j` of the entry block
runs at step `j`, once (lemma 6): the launch's `alloca` blocks are one per thread and position at
most, of the sizes `sⱼ := cⱼ * l.size Tⱼ` the IR fixes. A kernel with no `alloca` (none in `fn` nor
in a reached function) passes with no position: the plan's case of 8deffd1, now with `fn` itself
tested. A kernel with an `alloca` outside the entry block, after a call, in a reached function or
with a count that is not a constant is **not covered**: the step that runs it, and so the choice
value it reads, or its size depends on the run.

**The choice** `Kernel.BumpChoice prog fn L args m` (not defined): one counter runs up the generic
space and gives the global, window and generic addresses. The launch makes no global block
(`shared` refuses a global outside space 3), so the global blocks are the caller's, below the
counter's start `t`: the least multiple of `A` at or above every `Block.gen b + Block.extent b`
of a block `b` of `m` (a block of no bytes counts its address) and at least `A`, where `A` is the
least common multiple of the alignments of the launch's blocks (the dynamic shared block's, the
internal shared globals', the `byval` types' and the entry `alloca`s'). Below, `⌈x⌉` is the next
multiple of `A` and every offset advances by the extent (`max size 1`), so a block of no bytes
holds its address alone. From `t`, in order:

1. the shared window, base `B₃ := t`: CTA `b`'s shared blocks at own offsets `o₀ := 0` (the dynamic
   block) and `oⱼ₊₁ := oⱼ + ⌈max sⱼ 1⌉` (`sⱼ` block `j`'s size; block `j + 1` the global at
   position `j` of `prog.module.globals`, of size 0 when it is external, as it makes no block), the
   same for every `b`, since two CTAs' blocks never meet but share the window:
   `ch (Nat.pair (b + 2) (2 j)) := oⱼ / alⱼ` (own) and `ch (Nat.pair (b + 2) (2 j + 1)) :=
   (B₃ + oⱼ) / alⱼ` (generic), which `Mem.alloc` multiplies back by `alⱼ`. The window ends at
   `B₃ + W₃`, `W₃` the last offset plus the last extent;
2. the threads' copies, from `G := ⌈B₃ + W₃⌉`: thread `n`'s copy of parameter `i` at `G + pᵢ`
   (`pᵢ` the rounded extents of the copies before it), the same for every thread, since two
   threads' blocks never meet: `ch (Nat.pair 0 (Nat.pair n (2 i))) := (G + pᵢ) / alᵢ`, which
   `place` keeps (`placed`: nonzero, its end below `2 ^ w 0`, its size below `2 ^ (w 0 - 1)`);
   the generic value `ch (Nat.pair 0 (Nat.pair n (2 i + 1)))` is not read for a block of space 0
   (`Block.gen`). The copies end at `G + P`;
3. the threads' `alloca`s, from `H := ⌈G + P⌉`: thread `n`'s `alloca` at entry position `j` at
   offset `qⱼ` (the rounded extents of the entry's `alloca`s before it), the same for every
   thread. When `l.allocaSpace = 5`, a local window of base `H`:
   `ch (Nat.pair 1 (Nat.pair n (Nat.pair j 0))) := qⱼ / alⱼ` (own) and
   `ch (Nat.pair 1 (Nat.pair n (Nat.pair j 1))) := (H + qⱼ) / alⱼ` (generic); when it is 0, both
   `(H + qⱼ) / alⱼ`. The `alloca`s end at `H + Q`.

**Every alignment in `A` is at least 1.** The start allocates a shared global (`shared`,
MojoProof/Sem/Grid.lean) and an `alloca` (MojoProof/Sem/Thread.lean) at `Layout.alignOf`
(MojoProof/Sem/Value.lean): `match al with | some (k + 1) => k + 1 | _ => l.align t`, so an explicit
`align 0`, like an absent alignment, is the type's ABI alignment. That reading is this semantics'
interpretation (the parser's `alignment`, MojoProof/LLVM/Parser.lean), not LangRef's text:
LangRef's "Global Variables" says of a global's alignment "If not present, or if the alignment is
set to zero, the alignment of the global is set by the target to whatever it feels convenient",
and its "'alloca' Instruction" speaks only of an omitted alignment ("If not specified, the target
can choose to align the allocation on any convenient boundary compatible with the type"), not of
`align 0`. `Layout.align` is at least 1 by its definition (every case is a
`max 1 _`, a `nextPowerOfTwo` or 1; MojoProof/Sem/Layout.lean, with no lemma stating it yet), and so
is the dynamic shared block's alignment (the largest of 1 and the globals'). The start places each
block at `place w al size true (ch _)` for its generic address (and `place … false` for a space-3
or space-5 address), which keeps the choice when its address (the choice times the alignment) is
`placed` (in range, and nonzero for the generic one) and falls back to choice 1 (the address `al`;
choice 0 for the own address) otherwise: the choices above give `H > 0`, so their generic addresses
are nonzero and in range when `Kernel.room` holds, and the plan's addresses are the start's.

The index families (`Nat.pair 0 _`, `Nat.pair 1 _`, `Nat.pair (b + 2) _`) are disjoint
(`Nat.pair` is injective), so the choice is one function by cases on `Nat.unpair`. No address
depends on the number of CTAs or threads, so the room the choice needs does not grow with the
launch.

**The statement**, for every program, kernel, launch, arguments and memory, with
`w := fun a => (prog.layout.ptr a).1`:

```lean
theorem Kernel.exists_apart (hA : Kernel.Apart w m.blocks) (hf : m.FreeAbove)
    (hw : ∀ i b, m.blocks i = some b → windowSpace b.space = false)
    (he : Kernel.entryAllocas prog fn = true) (hr : Kernel.room prog fn L args m = true) :
    ∀ ω g c, Grid.start prog fn L args m (Kernel.BumpChoice prog fn L args m) ω = .ok (g, c) →
      ∀ g', Relation.ReflTransGen (Grid.Step L c) g g' → Kernel.Apart w g'.mem.blocks
```

(a plan: `Kernel.exists_apart`, `Kernel.BumpChoice`, `Kernel.entryAllocas` and `Kernel.room` are
not defined). The premises:

- `hA`: the caller's blocks pass the check (`memS` does; `mem5` does not, and no choice repairs a
  given memory);
- `hf`: no block of `m` from its `next` on (`Grid.start` allocates there, `Mem.alloc_freeAbove`;
  an `alloca`'s number `m.fresh n k` is at or above `next` too);
- `hw`: no block of `m` is in a window space (else the caller fixes a window's base and the
  counter must start at it);
- `he`: the `alloca` rule above, on `fn` itself and the functions its calls reach, so the theorem
  needs no membership of `fn` in `prog.module.funcs`. When `Grid.start` refuses a kernel outside
  its module (the start's membership test), a start that succeeds gives `fn ∈ prog.module.funcs`
  and the statement is unchanged; the plan uses neither the test nor the membership;
- `hr`: `Kernel.room`, decided by evaluation at a closed launch: `t`, `B₃ + W₃`, `G + P` and
  `H + Q` below `2 ^ w 0`; `W₃` below `2 ^ w 3` and, for `alloca`s in space 5, `Q` below
  `2 ^ w 5`; `l.allocaSpace` 0 or 5 when there is an `alloca`; and the size of every block the
  launch makes but the copies (the dynamic shared block's `L.dynShared`, each internal shared
  global's, each entry `alloca`'s `cⱼ * l.size Tⱼ`) below `2 ^ (w s - 1)` (`s` its space) and
  `2 ^ (w 0 - 1)`, at most the largest signed index. An entry's `alloca [2147483648 x i8]` at
  32-bit pointers fails it, as it fails `Block.sized` at every choice.

No premise on the launch's validity, the program's globals or the kernel's paths: a start that
fails (a global outside space 3, a launch over its limits, a copy no address admits) makes the
statement hold vacuously, and the statement is of the semantics, loops included, not of the mode's
paths: a loop outside the entry block runs no `alloca` under `he`.

**The lemmas**, in order:

1. `Kernel.Apart.insert` (proved: MojoProof/Kernels/Apart.lean, tested in
   MojoProofTest/ApartCheck.lean): a block that fits and is apart from every block, both ways, set
   at a number, keeps the check. It is the step of the induction over the allocations.
2. `Mem.alloc`'s block (MojoProof/Sem/Value.lean; statement only), for the launch's blocks
   (`num := none`, at `next`) and an `alloca`'s (`num := some (m.fresh n k)`):

   ```lean
   theorem Mem.alloc_blocks :
       (m.alloc l space size align live readOnly owner a g init num).1.blocks = fun c =>
         if c = num.getD m.next then some { space, size, live, readOnly, owner,
           bytes := ByteTree.bytesOf init, addr := a * align % 2 ^ (l.ptr space).1,
           gaddr := g * align % 2 ^ (l.ptr 0).1 } else m.blocks c
   ```

   with `Mem.allocNext`'s case (`.ok (m', d)` gives `d = m.next` and `m'` that allocation), and
   `a * align % 2 ^ k = a * align` when `a * align < 2 ^ k` (`Nat.mod_eq_of_lt`), which `hr`
   gives at every value of the choice.
3. `place` keeps a placed choice (MojoProof/Sem/Thread.lean; statement only):

   ```lean
   theorem place_of_placed (h : placed w size nz (a * al % 2 ^ w) = true) :
       place w al size nz a = a
   ```

4. The start's allocations (MojoProof/Sem/Grid.lean; statement only): when `Grid.start … ch ω =
   .ok (g, c)` from a memory with `Mem.FreeAbove`, `g.mem`'s blocks are `m`'s
   (`Grid.start_blocks`; `Mem.compact` is the identity) and, from `m.next` on, the allocations of
   the two folds in order (each CTA's `shared`, then each thread's `launchArgs`), each by
   `Mem.allocNext` with the values of `ch` at the indices above, and `c n`'s `addr` is
   `fun j => ch (Nat.pair 1 (Nat.pair n j))`. With 1 to 3, an induction over the folds at the
   bump choice gives the check of `g.mem`: each new block fits by `hr` (`Block.ends`,
   `Block.sized`; `Block.known`, its generic address the base plus its own; `Block.nonnull`, its
   generic address at least `t ≥ A`, and `A ≥ 1` only at the normalized alignments above), and is
   apart from every earlier one: from the caller's
   (`hw`, and their generic ranges with extents end at or below `t`); a shared block from a shared
   block of its CTA (own offsets apart, one base `B₃`) or of another CTA (one base); a copy from a
   shared block (its generic range above the window), from a copy of its thread (offsets apart)
   and from another thread's (no meeting, no window).
5. The step's shape (MojoProof/Sem/Thread.lean and Grid.lean; statement only):
   `Grid.Step L c g g'` keeps every block's space, size, owner and addresses (`ret` sets its
   frame's blocks dead and keeps them) and makes a block only by an `alloca`, at
   `g.mem.fresh n k` for the thread `n` that steps and its step `k`, with the fields `exec` gives
   it (space `l.allocaSpace`, size the count times the type's, owner `.thread n`, addresses
   `(c n).addr (Nat.pair k 0)` and `(c n).addr (Nat.pair k 1)` times the alignment, modulo the
   widths). It is more than `Mem.SameShape`, whose `Block.shape` has no owner. With it and the
   check's reading of those five fields only (`Kernel.Apart.congr`, to prove in Apart.lean),
   every grid the start reaches has the start's blocks at their places.
6. The entry `alloca`s (MojoProof/Sem/Thread.lean and Grid.lean; statement only): under `he`,
   every block a step makes in a run from the start is thread `n`'s `alloca` at a position `j` of
   `fn`'s entry block, made at step `j`, so at number `m.fresh n j` with size `sⱼ` and the choice
   values of position `j`; no number is made twice (a thread's entry block runs once and no
   reached function has an `alloca`):

   ```lean
   theorem Kernel.entry_allocas (he : Kernel.entryAllocas prog fn = true)
       (hs : Grid.start prog fn L args m ch ω = .ok (g, c))
       (hr : Relation.ReflTransGen (Grid.Step L c) g g') (hd : g.mem.blocks d = none)
       (hb : g'.mem.blocks d = some b) :
       ∃ n j, d = g.mem.fresh n j ∧ Kernel.entryAlloca prog fn j = some (b.space, b.size) ∧
         b.owner = .thread n ∧ b.addr = (c n).addr (Nat.pair j 0) * Kernel.entryAlign prog fn j %
           2 ^ w b.space ∧ b.gaddr = (c n).addr (Nat.pair j 1) * Kernel.entryAlign prog fn j %
           2 ^ w 0
   ```

   (`Kernel.entryAlloca` and `Kernel.entryAlign`, the space and size and the alignment of the
   entry block's `alloca` at position `j`, not defined). With 5 and 6, an induction over the run
   from lemma 4's check gives the theorem: each `alloca` block fits by `hr` (its generic address at
   least `H > 0`) and is apart, by 1, from every other block: from the caller's and the shared
   blocks (its generic range, and its window for space 5, above `G`), from its thread's copies
   (above `G + P`), from its thread's other `alloca`s (offsets apart, one base `H` in space 5) and
   from another thread's (no meeting; in space 5 one base).

`Kernel.exists_apart` keeps the check along a run **given** a start that succeeds at the bump
choice; it does not give the run. A witness takes the run from the kernel theorem: at an admission
that admits `Kernel.BumpChoice prog fn L args m` and `ω` (`fun _ ω' => ω' = ω` admits every
choice), `Kernel.Sound.exists_obs` (MojoProof/Sem/Spec.lean) gives the start `.ok (g, c)`, a grid
`g'` it reaches with every thread returned, and the observation `some g'.mem.blocks`; then
`Kernel.exists_apart` at that start and reach gives `Kernel.Apart w g'.mem.blocks`, the check of
the observed blocks. So a kernel theorem's witness gets the check at `Kernel.BumpChoice` from the
theorem and `Kernel.exists_apart`, in place of the evaluation, on a memory whose blocks pass the
check: for the naive matmul (loops, no `alloca`) a memory other than `mem12`, from the general
constructors; for the gemv (loops and three `alloca`s per thread) such a memory, with `he` checked
on its IR (its `alloca`s in the entry block before the first call), and no step bound.

## The kinds table

roadmap/llvm-ir/kinds.tsv: the header `theorem\tprogram\tentry\tkind\twitness`, then one row per
soundness term of each theorem of roadmap/llvm-ir/programs.tsv (`MojoProof.Sem.Kernel.Sound`,
`Kernel.Safe`, or `GPUProof.Kernel.Sound` at `MojoProof.Sem.sig`; each conjunct of a conjunction
its own row), at the term's program and entry as programs.tsv writes them (the entry `-` for a
term bound to no file), sorted. Each test reads the term up to unfolding at one transparency, the
default one (through definitions and abbreviations). The theorem's premises (a launch's
validity, a memory's precondition, `hfn : prog.entry fn.name = some fn`) are opened and not read:
none is a guard or an output premise of the relation.

- `safe` when the term's relation applied to a variable reduces to `True` (so `fun _ => True`,
  `Kernel.Safe`'s, and a definition that unfolds to it) or is the address check `Kernel.Apart w`
  at the program's pointer widths (`n.apart`, and a definition that unfolds to it: a property of
  the addresses, not of the output's values); `unclassified` for the check at other widths;
- `summary` when the relation is, up to eta, a variable the theorem quantifies (`mojo_kernel`'s
  `n.sound_of`);
- `correct` only by a positive rule: the relation **determines the interface's declared output
  projection**, the output tensor's cells at its layout at every active element, from the inputs
  (scripts/L3Programs.lean, `projOf?` and `determines`):
  - **The projection.** The chain learns it from the interface table (`ifaces`, below): for the
    program's digest and the entry the term's function constant names in its file, the output
    tensor's parameter, the float type and the count's parameter. At the term's arguments the
    output argument is a pointer at offset 0 (its block is the projection's block) and the
    count's argument a 32-bit word; the launch gives the extent along `x`, `L.grid .x * L.block
    .x`. Element `k`'s cell is `layout.stored (.fp ft) * k` bytes into the block (the contiguous
    row-major layout), and `k` is **active** when `(k : Int) < count.toInt ∧ k < extent`: the
    IR's guard (`icmp slt` of the global index with the count sign-extended) and the launch's
    threads. The observation must be the blocks (`fun m => some m.blocks`). A kernel whose
    interface is not told, another observation, an output argument that is no pointer at offset
    0, or a count that is no 32-bit word gives no projection, and the term is `unclassified`.
  - **The reading.** The relation applied to a new variable `y` is read as a conjunction of
    equations under `∀`s over data whose type has a closed inhabitant, premises of two forms only
    (a binding `e = some x` and a guard `i ≠ c`), and an `∃` only when one of its conjuncts is `z
    = t` (`t` not mentioning `y`), which is substituted. An equation `=` under no guard fixes what
    its **output side** (the side with `y`, read without unfolding) is, and only these: `y`
    itself, or `y i` at a variable `i` of a `∀` that no premise binds (the whole map); `y a` at a
    term `a` free of the reading's variables (block `a`); `Elem.word l ft b cell y k` (the float
    cell `cell k` of block `b` holds).
  - **The projection determined.** The reading fixes the whole map, or the output tensor's block
    (`Elem.Out`'s `B out = some (Elem.put …)` under its binding `m.blocks out = some x`), or the
    cell of every active element (each `Elem.word` at the projection's block, float type and
    layout, at a numeral `k` with `cell k = stored * k` decided, and the first element that no
    read fixes decided inactive). A relation that fixes a subset of the active cells is not
    `correct`.
  - **What fixes nothing**: a lossy function of the output (`y % 2 = 0`, `(B 3).map (·.size) =
    some 20`, `MojoProofTest.Kernel.kernel22`'s `sums3 B = true` and `SkelVadd.out_vadd`'s `outV ·
    = true`, each a Boolean check of some floats), the output at computed indices (`∀ i, y (2 *
    i) = 0`), an equation under a guard (`Elem.Out`'s frame alone, `b ≠ out → m.blocks b = some
    x → B b = some x`, and `∀ i, i ≠ 0 → y i = 0`), an equation up to NaN payloads or
    non-finite values (`NaNEq`, `FinEq`), FloatLib's rounding `Model.toReal o = Model.roundAt fmt
    r` (the real value only: not the sign of zero nor a NaN, so no cell), and a bound (gemv's and
    gevm's `Tile.Loads`: `∃ W, (∀ i, f i = ok (ofFloat (W i))) ∧ Q W`, `Q` a rounding bound, no
    substitutable `W`).
  - **Input premises.** A binding whose `e` reads no variable of the relation is an input
    premise: when the statement's own memory does not decide it `some` for every value of the
    statement's variables (`e.isSome` unfolds to `true`, or `e` is closed and `e.isSome = true`
    is decided), the term is `correct` only with a witness at the row's program and entry whose
    run decides every input premise `some`, and `unclassified` without one (the f16 and bf16
    `vector_addition`s', `vadd_min`'s and the others', and the naive matmul's
    `NaiveOff.correct_unfused` and `NaiveSound`'s);
- everything else `unclassified`: an implication whose premise is of another form (`False → y =
  0`), an `∃` with no substitutable witness (`∃ z, y = z ∧ z = z`), an equation that holds of every
  value (`y = y`, `fun _ => 1 = 1`), one under a binder of no inhabitant (`∀ _ : Empty, y = 0`), an
  observation that ignores the memory, and the forms above that fix nothing.

**The witness column.** A row's witness is the first by name of the witnesses (`witnessOf`: a
closed theorem in the witness form `L.Valid ∧ ∃ y, Kernel.Obs … ∧ R y`, below) with the address
check (`hasCheck`: `R y` has the conjunct `Kernel.Apart` at the program's widths, so the run's
blocks are disjoint; a run whose blocks may overlap is no evidence, check `-` in the witness
table) whose soundness proof applies the row's theorem at the row's program and entry (`chain`),
that depend on no axiom beyond `propext`, `Classical.choice` and `Quot.sound` (`axiomsOk`: a
witness through `sorry` is none), and, for a term with input premises, that decide them; `-`
when none does. The Lean kernel
checked the witness's proof, which applies the theorem to a proof of each of its premises
(`hfn : prog.entry fn.name = some fn` among them) and gives `Kernel.Sound.exists_obs` a proof of
the admission `adm ch ω` at the witness's choice and oracle. So a theorem whose admission is
`fun _ _ => False`, or with a premise no closed value meets (an entry the module does not
define), has no witness: it keeps its kind and gets **no credit**. Every reader credits a row
only with a witness: the sweep's theorem column (scripts/safe_sweep.py, `supplied`) and the
coverage page's count; a table of four columns (no witness) is read as no row.

At this tree: `vadd.correct`, `vmul.correct` and `vsub.correct` are `correct` at the witnesses
`ElemSep.vadd_sep`, `vmul_sep` and `vsub_sep`, `NaiveKernel.correct` at `NaiveWalkSep.naive_sep`
and `GemvDet.kernel_cells` at `GemvDet.cellsSep`, each with the check. `correct23`, `correctV23`
and `correctS23`, `NaiveKernel.sound12` and `NaiveStart.soundOff12`, whose only witnesses
(`ElemObs.vadd_obs23`, `vmul_obs23`, `vsub_obs23`, `NaiveStart.obs12`, `obsOff12`) have no check,
and `MojoProofTest.Kernel.correct12`, `SkelVadd.correct_one` and `SkelVadd.elem_vadd` (no
witness applies them) are `correct` with no witness, so they get no credit. `NaiveOff.correct`,
which needs a witness and has none with the check, `kernel22` and `out_vadd` are
`unclassified`.

A theorem with no soundness term has one row `-`, `-`, `safe`, `-`. Each conjunct has its own
kind at its own entry, and every reader joins the table on the theorem, the program and the
entry: a theorem with a `safe` conjunct at one kernel of a file and a `correct` one at another is
`safe` at the first only and `correct` at the second only.

## The levels' chain

roadmap/llvm-ir/evidence.tsv credits a level (`L3:eq`, `L4:round`, …) to a theorem `t` only at a
witness with the address check that applies `t` at its run, fully applied, and only from an atom
whose output and reference are bound to that run (scripts/L3Programs.lean, `levelCredits`):

- **The interface.** The IR's parameters carry no direction and no operation, so the chain is
  told each kernel's interface (`ifaces`): for a file digest and entry, the output tensor's
  parameter, the input tensors' parameters in operand order, the float type, the count's
  parameter and the operation, read off the Mojo source (`vector_addition`, `vector_multiply`
  and `vector_subtraction`: inputs `lhs`, `rhs` at parameters 0 and 1, output `out` at parameter
  2, the size at parameter 3, `float32`, and `HAdd.hAdd`, `HMul.hMul`, `HSub.hSub`; the naive
  matmul's two builds: output `c` at parameter 0, inputs at 1 and 2, no count and no elementwise
  operation, so no level). It binds them at the run's arguments (`bindAt?`: each tensor a
  pointer, or a tensor struct whose first field is one, at offset 0 of a numeral block; the
  count a 32-bit word) and the run's launch (its extent along `x`). A run of a kernel whose
  interface is not told, or that has no operation, gets no level (fail closed).
- **The output.** The atom's observed value must be read from the run's final blocks
  (`Elem.word l ft out cell y k`) at the output parameter's block, at the interface's float type
  and at the cell `l.stored (.fp ft) * k` of element `k` (the contiguous row-major layout from
  offset 0), from a block that is live and holds the read's bytes, and `k` must be **active**
  (`(k : Int) < count.toInt ∧ k < L.grid .x * L.block .x`, decided): an element the IR's guard
  skips or no thread reaches is no operator result, so a value already in the output there (a
  launch at count 0, a cell beyond the threads) gives no token. A read of an input's block, of
  another block holding the expected bytes (a no-op kernel at a memory with an extra block) or at
  another offset is no output.
- **The reference.** The atom's reference must be the operation applied to the inputs at the
  launch's start: its leaf tensors are as many as the interface's inputs, each read at element
  `k`, and the `j`-th holds there what the `j`-th input's block of the run's start memory holds
  (`Elem.word l ft in_j cell m.blocks k = some (x_j i)`, decided), and the reference must be the
  interface's operation applied to those reads in operand order (`opIs`, by the elaborator's
  `isDefEq` at instances transparency, the one transparency of every test: instances unfold, the
  operation's definitions do not), in one of three forms: the tensors' `(op x₀ x₁).get i`, the
  real values' `op (toReal x₀_i) (toReal x₁_i)`, or its rounding `Model.roundAt (FloatTy.fmt ft)
  … .nearest`. A reference to no input's tensors (`y + y` where the inputs are `x` and `y`),
  another operation (`x - y` at `vector_addition`, though at inputs `1` and `0` the two agree),
  the inputs swapped at a kernel whose operation is not commutative (`y - x` at
  `vector_subtraction`) or another element gives no token.

`vadd_real`, `vmul_real` and `vsub_real` keep `L3:eq L4:round` at their witnesses
`ElemSep.vadd_sep`, `vmul_sep` and `vsub_sep`; every other row has no level.

## The sweep

One round compiles the test files, keeps the per-kernel files of the functions of
roadmap/kernels/universe.tsv, and tries the spec-free theorem at each.

1. **Order** (`safe_sweep.py order`): the `.mojo` files under the two directories, the files that
   launch a universe function by name in an `enqueue_function[...]` (not a function the file
   defines itself) or reach one in the call graph first, the smaller files first within each
   group. The call graph (`Graph`) is static, over the test files and the library modules their
   imports reach, its functions each file's top-level functions and its structs' methods (a nested
   function is part of the enclosing function's body, and a line that begins inside brackets opened
   on an earlier line, such as a signature's `) raises:` or a struct header's `](Trait):`,
   continues that line whatever its indent): a test reaches a function when a chain of calls from
   one of its functions ends at a launch of it (an `enqueue_function[`, its kernel's name on the
   same or a later line, an alias of the name read only in a scope that holds the launch: the
   launching function's own lines, or the file's top level, never an exited nested function's or
   another function's), and
   a call the graph cannot resolve (a method; a name bound on the call's line: a parameter, a
   local, a `for`, `comptime for` or `with` target, a nested function or closure, of the calling
   function or of the nested function the line is in, even one that shadows an import, a nested
   function's parameters and locals being bound on its own lines only; an overload; a name from
   outside the trees) is counted and never followed. The first
   target is read from the path: an AMD or Apple test is not compiled; Blackwell (`sm_100a`),
   Hopper, its TMA and clusters, and the multistage GEMM (`sm_90a`); `sm_80` otherwise.
2. **Compile** (`safe_sweep.py compile`): one file at a time with tools/mojoc.sh (the
   per-kernel `.nvptx.ll` files of the corpus's form) and `-I` the test's directory, into a
   directory named by the test's path (so a new order moves no output), until the round's budget
   is spent, first the files whose rows end in a failure whose log names a newer target, then those
   with no rows; a compile that fails on a constraint naming a newer NVIDIA target (SM90 or SM100
   by number, Hopper, Blackwell, a cluster launch), or with an LLVM `Cannot select: intrinsic` of
   an instruction PTX ISA 9.5's Target ISA Notes put at sm_90 or higher
   (`fence.proxy.tensormap::generic`, §9.7.15.4; `mbarrier.arrive.expect_tx`, §9.7.15.16.16), is
   compiled again at that target, `sm_90a` or `sm_100a`, while each failure names a newer one, each
   attempt a row; a file's old rows and output are replaced only when its new rows are committed,
   in one rewrite of compile.tsv renamed onto it; at the budget's end or on a SIGTERM (which the
   step's handler only records, and the step acts on within a second and before each commit, then
   exits 143) the running compile is ended with every process it started, and leaves no row and no
   output; every compile's session is ended when it returns;
   before each, the available memory and the box's load are read and recorded, and the compile
   waits while either is out of bounds. Each row of the state's compile.tsv records mojo's exit
   status (the last `mojoc.sh: mojo exit` line of the compile's log; `-` when it has none), whether
   the attempt built (the status is 0 and the host `.ll` and every listed per-kernel file are
   there), the seconds, the peak resident set and, for an attempt that built, the emitted kernels
   (`-` for one that failed); a compile.tsv of the earlier columns, whose exit said whether mojo
   emitted the host file, is rewritten once by `safe_sweep.py statuses`, its rows with no status
   line marked `host` and read as before; each run appends its start, end and counts to
   compile_runs.tsv; the step resumes at the files whose rows do not end in a final attempt (one
   that built, or failed with no newer target named by a constraint or an unselectable intrinsic).
3. **Keep** (`safe_sweep.py keep`): each per-kernel file a built attempt (mojo's status 0, its host
   file and every listed per-kernel file there) emitted whose one
   `ptx_kernel` is a specialization of a universe function (its name is the function's name or
   starts with it and `_`, the longest such name; or, for a name the compiler cut short (the
   module's name, `_`, the start of the function's name, then `6A` and the compiler's other
   parameter codes, then `_` and a 16-digit hexadecimal hash at its end), the one function of all
   those the module's source file defines, launched or not, whose name begins with the cut part,
   when it is a universe function; none when two do or the module has no source file) that the test
   file does not define itself, one file per sha256.
   The attempt runs at every kept file. Of them, the smallest for each (function, test file)
   pair goes to the corpus (`safe_sweep.py corpus`, by `corpus.py add --root tests/sweep`): the
   directory tests/sweep/, with a manifest of its own (tests/sweep/MANIFEST.tsv, checked by
   `corpus.py check --root tests/sweep`), so that the gate's `#mojo_corpus`, which reads
   tests/corpus/MANIFEST.tsv, does not read them.
4. **Attempt** (scripts/SafeSweep.lean, `lake env lean --run scripts/SafeSweep.lean <state>
   <files> <revision>`): each kept file is imported as `mojo_import` imports it (the parser, then
   the module's checks at the file's SHA-256), and its kernel is run, block by block, by the block
   checker with no specification (`MojoProof.Sym.summarizeAt`; after round 4, a block with a
   collective call by the segment checker, below), and the branches between the blocks' summaries
   are searched for a loop. The steps stop at the first that fails, and the reason says which:
   `importer refusal` (the importer's message), `automation failure` with `outside the fragment:
   <opcode>` (the block and the statement the checker refuses), `a loop at block <label>` (the
   spec-free mode has no loop invariant), `collective calls (…)` (after round 4: every block
   passes, and no theorem of the mode is automated for collective calls), or, from round 2, the
   spec-free mode's own steps as `mojo_safe` runs them (`mode`: the parameter clauses from the
   function, the summaries with both flags off, the paths, and `coversEntry` on them, evaluated),
   with reason `the mode: <the step that fails>` or `the mode applies`: then
   `Kernel.safe_of_admits` gives `Kernel.Safe` at the admission `Kernel.Admits` for every
   launch, arguments and memory, but the attempt chooses no launch, arguments and memory at which
   the admission holds, so the outcome stays `automation failure`. No step proves a theorem and
   no step finds a counterexample: the attempt measures how far the automation gets without a
   specification, and no step's outcome is `proved`. The kernel attempted is the kept row's
   `kernel`, the entry, by its name among the file's `ptx_kernel` functions; when the importer
   accepts the file and the name is none of them, the step fails closed as for a stale digest,
   and no other kernel of the file is attempted in its place. An attempt is keyed by the file's
   sha256, the kernel and the checker revision (`safe_sweep.py revision`): the first 16
   hexadecimal digits of a
   SHA-256 digest of scripts/SafeSweep.lean and every repository module it imports,
   transitively (the importer, the block checker, the spec-free mode and everything they
   import), with lean-toolchain and lake-manifest.json. It is a digest of the sources, not a
   commit: an uncommitted change is a new revision too. The step reads each kept file once and
   attempts the bytes it read: it hashes them and compares the digest with the kept.tsv row's;
   when a file's digest is not the one its row records, it fails closed: it names each such
   file, writes nothing and exits 1, since the row's function, kernel and corpus pick describe
   the bytes that were kept, so the keep step runs again first. A file that changes after its
   read is not read again, so the bytes attempted are those hashed. Otherwise a row of the
   state's attempts.tsv (`file, sha256, kernel, revision, outcome, reason`) is reused only at the
   file's digest, its kernel and the revision; at another revision the file is attempted again,
   and a row of the older five-column format (no kernel) is dropped. The step runs as
   `safe_sweep.py attempt
   <state> <kept> --workers <k>` (at most 8): `k` fresh `lake env lean --run
   scripts/SafeSweep.lean <state> <kept> <revision> <i>/<k>` processes, worker `i` taking every
   `k`-th file, whose rows the command merges into attempts.tsv; it appends `revision, tree,
   attempts, workers, seconds` to the state's runs.tsv, the tree being the commit it ran at
   (`git rev-parse HEAD`, with ` (uncommitted changes)` when a tracked file differs).
5. **Table** (`safe_sweep.py table … [--files <dir>]`): roadmap/kernels/sweep.tsv, one row per
   (universe function, its source path, test file, specialization, sha256) with its outcome and
   reason; it first hashes each kept file under `<dir>` (default `<state>/kept`) and, as the attempt
   step, writes nothing and exits 1 when one's bytes have another digest than kept.tsv records. The
   outcome is that of the attempt at the row's sha256, its kernel and the current revision (else
   `not attempted at revision <revision>`), and a last column `theorem`: the theorems a test
   module supplies for the row's digest and kernel, `T (witness W)`, or `-`. A theorem is
   supplied when it is of kind `safe` in roadmap/llvm-ir/kinds.tsv at that program and entry with
   a witness (not `-`), its
   programs.tsv row has the row's sha256 and the row's kernel as entry, and witnesses.tsv has a
   witness of it with the check (`apart`) that observes a run of that row's program at that entry
   (the table's `program` and `entry` columns); so a theorem about two kernels of one file whose
   witness runs one, or that is `safe` at one and `correct` at the other, is supplied at that
   kernel's row only. The elaborated environment's tables are read, never a module's text, so a
   `mojo_safe` in a comment supplies nothing. The outcome and the theorem are two columns and
   neither overrides the other: a file whose attempt fails and that has a supplied theorem is
   reported as both. The header names the tree the table was written at and the files compiled
   in all (compile.tsv's paths) and by the last compile run (compile_runs.tsv), and says what its
   rows count: the rows; the kept files' rows (one per kept file and kernel), those attempted at the
   current checker revision by outcome, with the trees runs.tsv records for the attempt step at
   that revision (`a tree runs.tsv does not record` for a state with no such row), and those not
   attempted at it; the rows of no kept file, by outcome; and the kept files' rows the `theorem`
   column annotates, by outcome, each also counted at its outcome (an annotation, not an outcome).
   A test file that launches a function and was not compiled this round, is an AMD or Apple test
   by its path or by its compile log (the log's first constraint note names an AMD or Apple target
   and no NVIDIA one), built and emitted no specialization of it at its target, failed at a target
   older than the one its log's constraint or unselectable intrinsic names, its compile there still
   to come, or was ended by mojoc.sh's timeout (exit 124) or killed (exit 137, as at the memory
   cap) or left no status line (`not compiled`, each with its own reason), or failed to compile
   otherwise (`the file does not build`, with the compiler's first error line, or `mojo exited 0
   but its host file or a per-kernel file is missing`), and a function that no compiled file
   specializes and no listed file launches by name (`no test launches it`), get a row too, its
   reason saying whether a listed file reaches it in the static call graph of the tests and the
   library (`scripts/safe_sweep.py`, `Graph`: a chain of calls in the source, unresolved calls
   counted and never followed) and, if so, the most advanced status of those files (they built
   and emitted no specialization of it, did not build, failed at an older target than their
   constraint names, or were not compiled), with the first few and
   their wrappers. A function is keyed by its source path
   and its name: universe.tsv has 14 names of two or more functions (the two `_bmm0_bs` of the
   attention kernels, `mha.mojo` and `mha_cross.mojo`, among them), and a test file's launch of such
   a name is of the function of the module it imports the name from (or imports whole), or of none
   when its imports do not say which.

The table is the round's measurement, not a proof: no row's outcome is `proved`, and the Lean
theorems it names are those of its `theorem` column, in MojoProofTest/Safe*.lean or
MojoProofTest/Sweep*.lean.

## Round 1

modular/modular at 483e1348 with Mojo 1.3.0.dev2026112705 (03c5ad77). Of the functions of
roadmap/kernels/universe.tsv, 58 are launched by name by a listed file; the round compiled every
such file at an NVIDIA target, which launches 54 of them, and kept per-kernel files of 30:

| step | count |
|---|---|
| test files ordered | 1003 (676 at `sm_80`, 62 at `sm_90a`, 154 at `sm_100a`, 111 AMD or Apple, not compiled) |
| compiled in the round's budget | 255: 211 built, 44 did not (below) |
| kept per-kernel files | 820, one per sha256: 820 runs of the attempt's steps, none a proof attempt (no step had a proof path) |
| in tests/sweep/ | 130, the smallest of each (function, test file) pair, 15.4 MB |
| `proved`, `counterexample` | 0, 0 |
| `importer refusal` | 34 at step 1, 28 at step 2 |
| `automation failure` | 786 at step 1, 792 at step 2 |
| rows `not compiled`, `the file does not build`, `no test launches it` | 70, 23, 373 |

Step 2 reran the attempt step on the 31 kept files refused at step 1 for a special or bit-pattern
float literal or a comment in a call's arguments, after the lexer (MojoProof/LLVM/Lexer.lean)
read both; the other 789 attempts are step 1's, made before the lexer change and kept at step 2
because the attempt was then keyed by the file name alone (the keys of step 4 above did not
exist yet), so step 2's table mixed two revisions of the importer. None
of the 31 is proved: 25 are refused at their next construct (an intrinsic the importer does not
know, or an inline `ex2.approx.ftz.f32`), and 6 reach the block checker and fail there (5 at
`call @llvm.lifetime.start.p0`, 1 at a branch to a block with a vector `phi`).

The 44 files that did not build: 19 import a module of their own directory (tools/mojoc.sh
passes no include path); 21 use a Blackwell or AMD feature their path does not name (`mxfp`,
`tmem`, `amd_structured`, `ping_pong`, `lds`) and were compiled at `sm_80` (11 `function
instantiation failed`, 10 `failed to run the pass manager for offload functions`); 2 fail a
`shmem_p` conversion, 1 a `shmem_put` aliasing check, and 1 at `syncscope("agent")`, which the
NVPTX backend does not support.

The automation failures and importer refusals at step 2, by reason, most frequent first (step 1
had 141 at `lifetime.start`, 25 at a terminator, and the 31 refusals step 2 reran: 29 for a
literal, `-inf`, `+inf`, `+qnan` or `f0xF1800000`, and 2 for a `/* (inf) */` comment):

| files | reason | functions |
|---|---|---|
| 461 | outside the fragment: `call @llvm.nvvm.shfl.sync.idx.i32` (a warp shuffle; the block checker runs one thread) | the `gemv_kernel` family, the `multistage_gemm_kernel` family, `multistage_gemm_split_k_kernel` |
| 146 | outside the fragment: `call @llvm.lifetime.start.p0` (in the semantics, not in the block checker) | the `gemv_split_k` family, `mha` |
| 113 | a loop (no invariant) | the `matmul_kernel_naive` family, `conv2d_gpu_naive_nhwc_rscf`, `mha`, `naive_batched_matmul_kernel` |
| 26 | outside the fragment: a terminator (a branch to a block with vector `phi`s) | `conv3d_gpu_naive_ndhwc_qrscf`, `mha` |
| 22 | outside the fragment: `call @llvm.nvvm.barrier.cta.sync.aligned.all` | the `gevm_kernel` family |
| 11 | outside the fragment: a call of a `grid_controls` function | the `gevm_kernel` family, `mha` |
| 9 | importer: the intrinsic `@llvm.ctlz.i64`, which it does not know | `matmul_kernel_naive` at 8-bit floats |
| 8 | importer: the intrinsic `@llvm.nvvm.cp.async.wait.all`, which it does not know | `mha`, `mha_decoding` |
| 6 | outside the fragment: `insertvalue` (into `{ i64, {} }`) | `multistage_gemm_split_k_kernel` |
| 6 | importer: an inline `ex2.approx.ftz.f32` | `mha_splitk_reduce` |
| 3 | outside the fragment: `call @llvm.lifetime.end.p0` | `repack_Q4_0_for_sm8x` |
| 3 | importer: an inline `cvt.rn.satfinite.e4m3x2.f32` | `matmul_kernel_naive`, `multistage_gemm_kernel`, `multistage_gemm_split_k_kernel` |
| 2 | importer: the intrinsic `@llvm.fabs.f32`, which it does not know | `gemv_kernel`, `gevm_kernel` at 8-bit floats |
| 2 | outside the fragment: `fcmp` (the block checker refuses it) | `bitonic_global_step` |
| 2 | in the fragment, no loop | `bitonic_global_step` |

A family is the function and its `_compute_fn` and `_epilogue_fn` (and, for `gemv_kernel`, its
`_vector` and `_vector_multirow`) variants, each a function of universe.tsv. The first reason is
no gap of the importer: the warp kernels the library proves (`gemv_kernel`, `gevm_kernel`) are
proved by the warp tactics, with a specification, and the attempt uses the per-thread block
checker only. The two files of `bitonic_global_step` in the fragment are the round's nearest
spec-free theorems: their kernels have 10 blocks and no loop, and no command proves
`Kernel.Safe` from the block summaries alone.

The naive matmul kernel at the nightly file
(tests/corpus/mgemm_dev2026112705/g_matmul_kernel_naive_float32_float32_float32_True_16_343aedc5.nvptx.ll)
is byte for byte a kept file of the round (from
`max/kernels/test/gpu/linalg/test_multistage_gemm_kernel.mojo`, the same sha256), so the run
covers it: `a loop at block %46`. No spec-free theorem of it is proved.

## Round 2

The attempt step again, over round 1's 820 kept files, at checker revision `f31ec9ed6c0b88a8`
(step 4 with the mode; the attempts keyed by digest and revision, the functions by source path
and name). No file was compiled again. None of round 1's attempts was reused (they carry no
revision), so all 820 ran again: 36:58 in one process, 3.4 GB at most. The table, before (round
1, step 2) and after:

| outcome | round 1 | round 2 |
|---|---|---|
| `proved` | 0 | 0 |
| `importer refusal` | 28 | 28 |
| `automation failure` | 792 | 792 |
| `counterexample` | 0 | 0 |
| `not compiled` | 70 | 39 |
| `the file does not build` | 23 | 14 |
| `no test launches it` | 373 | 393 |

At the kept files, 818 of the 820 attempts have round 1's outcome and reason, the 789 that round
1 kept from its step 1 among them: the two revisions that round 1's table mixed gave the same
outcomes. The other two are the `bitonic_global_step` files in the fragment, now `the mode applies
(10 blocks, 4 paths)` at step 4: still `automation failure`, since the attempt chooses no launch.
Their two theorems were supplied, not found: a test module, MojoProofTest/SweepSafe.lean, gives
the launch, arguments, memory and choice by hand, and the theorem column names them
(`MojoProofTest.SweepSafe.bitonicT.apart (witness MojoProofTest.SweepSafe.bitonicT.obs)` and
`bitonicF`'s; `bitonicT.safe` and `bitonicF.safe` are for every launch, arguments and memory of
the admission). The table as first written for this round counted the two rows `proved`, read from
the module's text; the outcome and the theorem are two columns since (step 5), so the sweep proved
0 of the 820 files and 2 have a supplied theorem. No file stops inside the mode: these two are the
only files that reach step 4. The rows of no kept file differ by the keys alone: round 1 had one
row per bare
name, so a test file's row for a name of two or more functions was repeated (31 `not compiled`
rows and 9 `the file does not build` rows were copies), and a name that no file launches had one
row for all its functions; round 2 has one row per function (source path and name), 451 of them,
58 launched by a listed file.

The reasons at round 2, most frequent first, are round 1's (the table above, under Round 1) less
the two files `in the fragment, no loop`: 461 at the warp shuffle, 146 at `lifetime.start`, 113 at
a loop, 26 at a branch to a block with vector `phi`s, 22 at the CTA barrier, 11 at a call of a
`grid_controls` function, 9 at `ctlz`, 8 at `cp.async.wait.all`, 6 at `insertvalue`, 6 at an
inline `ex2.approx.ftz.f32`, 3 at `lifetime.end`, 3 at an inline `cvt.rn.satfinite`, 2 at `fabs`
and 2 at `fcmp`.

Round 2's attempt step was run six times more, each because the checker revision changed (no
file was compiled again, and every row was attempted again, none reused): at `09f3ab5a772ffdfd`,
with the digest taken before reuse and the attempt in workers, at `e360bb1d47deda4a`, with the
spec-free mode's first address check (MojoProof/Kernels/Apart.lean, imported by SafeCmd.lean), at
`fd46ca2ac98015a3`, the tree with the importer's struct `getelementptr` checks, `byval` refusal
and dead loads (MojoProof/LLVM/Syntax.lean, MojoProof/Sem/Thread.lean) merged in, at
`75bbf84839dcacf9`, with each file's bytes read once and attempted at the kept kernel
(scripts/SafeSweep.lean, the attempts keyed by digest, kernel and revision) and the address check
that refuses a block of bytes at the generic address 0 and counts a block of no bytes as one byte
at its address (MojoProof/Kernels/Apart.lean), at `d70913015c12b21f`, a tree with the changes
of the checker's modules named below merged in and two theorems added to
MojoProof/Kernels/Apart.lean (`Kernel.Apart.of_key` and `Sym.Elem.apart`, no change to the
check), and at `45b1d9ca1d10a994`, the tree with the all-zero `getelementptr` by the indices' own
values (MojoProof/Sem/Eval.lean), an access at generic address 0 undefined behavior and
`Layout.alignOf` (MojoProof/Sem/Value.lean), allocas and shared blocks at nonzero generic
addresses (MojoProof/Sem/Thread.lean, Grid.lean), and `Module.check`'s refusal of a load, store
or alloca of a type with no size and of a `phi` in the entry block (MojoProof/LLVM/Import.lean).
The command, from the repository, in a scope of at most 24 GB:

```
python3 scripts/safe_sweep.py attempt <state> <kept files> --workers 6
```

| revision | attempts | wall time | peak resident set, per worker |
|---|---|---|---|
| `09f3ab5a772ffdfd` | 820 in 6 workers | 459 s | 3.27 to 3.38 GB |
| `e360bb1d47deda4a` | 820 in 6 workers | 517 s | 3.36 to 3.39 GB |
| `fd46ca2ac98015a3` | 820 in 6 workers | 415 s | 3.32 to 3.35 GB |
| `75bbf84839dcacf9` | 820 in 6 workers | 490 s | 3.37 to 3.40 GB |
| `d70913015c12b21f` | 820 in 6 workers | 609 s | 3.38 to 3.40 GB |
| `45b1d9ca1d10a994` | 820 in 6 workers | 465 s | 3.38 to 3.41 GB |

At each, every attempt's outcome and reason are the earlier revision's; the table was written
again from them (`safe_sweep.py table`), with the theorem column read from roadmap/llvm-ir/: at
the second to the sixth, the two `bitonic_global_step` rows name `bitonicT.apart` and
`bitonicF.apart`, whose witnesses have the check, and no row names a `safe_at` theorem, which no
witness applies.

**What the archived table counts.** roadmap/kernels/sweep.tsv, as written at the sixth revision,
has 1,266 rows: 820 rows of kept files, each an attempt at checker revision `45b1d9ca1d10a994`
(28 `importer refusal`, 792 `automation failure`, 0 `counterexample`, 0 `proved`), and 446 rows
of no kept file (39 `not compiled`, 14 `the file does not build`, 393 `no test launches it`).
The two supplied theorems annotate two of the 792 `automation failure` rows; they are not two
more outcomes. The attempt step and the table both ran at the tree
e091c3ee91bf9184fe1f55b1f3a22790c75ad3bf (the attempt step printed `820 attempts in 6 workers,
465 s` at that tree and revision; the table's header names the tree). At the fourth revision the
same counts were of the tree d58f4a79b039ef151bd51f00e27947dce7bd932b, before the modules the
checker revision digests changed (`Layout.encode`'s refusal of a whole poison value, the all-zero
`getelementptr` and its lossy index, `Func.check` by `Module.defines`, the refusal of a branch to
the entry block); at the fifth they are of the checker with those changes, and at the sixth of
the semantics and import checks named above. A later tree whose
checker modules change is a new revision, at which every row is attempted again.

## Loops, by walks

Of the reasons after the mode, the loop is the one the mode reaches first: a file whose blocks
the checker summarizes stops at step 3 (`a loop at block %<label>`) before the mode runs, while a
warp shuffle or a barrier stopped it at step 2, in the block checker, up to round 4 (after it, the
segment checker takes them, and the reason is `collective calls (…)`). The loop needs no invariant
in the spec-free mode, because the admission is decided by evaluation at each launch: each
thread's path through the loop is computed there (its walk) instead of enumerated once for the
kernel. What is proved, in MojoProof/Sym/Walk.lean and MojoProof/Kernels/SafeCmd.lean, for every
flag `contract` (with or without `fmul contract` in the block checker's fragment), program,
kernel, table, launch, arguments, memory and fuel:

1. **The table** (Walk.lean:46): `coversTable contract P fn sums`, with
   `sums : List (Nat × Summary)` a list of labels and summaries, holds when every pair `(l, S)`
   is accepted by the block checker at block `l` from after its `phi`s:
   `coversAt false P fn l (phiCount fn l) (fun σ tm => σ.exitAt fn l tm) S.obls S contract`.
   No path is enumerated, so a back edge is no error. `coversTable.sumAt` (Walk.lean:53) gives
   that check for the summary `sumAt sums l` (the first pair of label `l`).
2. **The walk** (Walk.lean:74, :124): `walkAt contract fn sums fuel V l` follows the table from
   label `l` at valuation `V`: with `S := sumAt sums l`, it ends with `[(l, S.obls, S)]` when
   `S.exit = .ret`; otherwise it goes to `l' := S.exit.dest V (vals V S.nodes)` at
   `V.intoWith contract l S` when `S.exit.pc fn l' = phiCount fn l'`, with one unit of fuel
   less, and is `none` when the exit has no target, the label has no summary, the positions
   differ or the fuel is spent. `walk contract fn sums V fuel` is `walkAt` from the label of
   `fn`'s first block, `none` when that block starts with a `phi`.
3. **The lemma** (Walk.lean:88, :134, by induction on the fuel; no change to the checker): for
   every flag, program, kernel, table that `coversTable` accepts, valuation, fuel and path,

   ```lean
   theorem walk_covers (ht : coversTable contract P fn sums = true)
       (h : walk contract fn sums V fuel = some ps) :
       ps.head?.map (·.1) = fn.blocks[0]?.map (·.label) ∧
         coversPathAt false contract P fn 0 ps = true
   ```

   each block accepted at `SState.exitAt` (the first case of `coversPathAt`'s inner block), at
   the position its edge enters it.
4. **The walks** (Walk.lean:155, :190, :201): `Kernel.walks contract P fn L args m sums fuel ch ω`
   runs `Grid.start` at `ch` and `ω` (empty when it faults) and gives, for each thread in turn
   with one frame, its walk from its entry valuation on the memory the walks of the threads
   before it leave (`Kernel.walksTo`, `Ret.out contract` along each walk, as `Kernel.mems` does).
   `Kernel.walks_covers`: `coversEntryWith contract P fn (Kernel.walks …) = true` for every
   table `coversTable` accepts and every fuel, launch, arguments, memory, choice and oracle (each
   walk is a `some` of `walk`, `Kernel.walksTo_walk`).
5. **The admission and the theorem** (SafeCmd.lean:152, :172):
   `Kernel.admitsWalk contract P fn L args m sums fuel ch ω` is `Kernel.admits contract` at the
   paths `Kernel.walks contract P fn L args m sums fuel ch ω`, and

   ```lean
   theorem Kernel.safe_of_walks (ht : MojoProof.Sym.coversTable contract prog fn sums = true)
       (fuel : Nat) (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known)
       (hfn : prog.entry fn.name = some fn := by rfl) :
       Kernel.Safe prog fn L args m
         (fun ch ω => Kernel.admitsWalk contract prog fn L args m sums fuel ch ω = true)
         (fun m => some m.blocks)
   ```

   at each admitted choice and oracle `Kernel.safe_of_admits` at the walks there, whose entry
   check is `Kernel.walks_covers`. `Kernel.check` then decides each thread against the walks,
   so the walks need not be the paths the threads follow: they are candidates the check accepts
   or not. A short fuel loses the theorem and never gives a false one: a thread whose walk
   reaches no `ret` within the fuel has no path among the walks, and the admission is false.
6. **The command**: `mojo_safe n := P fn [contract] walk F` (no `mojo_kernel`, no `covers`)
   summarizes each block (`n.b<i>`, `n.sums`), adds `n.table` (`coversTable … = true` by
   `decide +kernel`) and `n.safe` (`Kernel.safe_of_walks` at it and `F`), each reused when an
   earlier theorem has its statement (the summaries from the imports under
   `mojo_kernel.share`), and at a launch
   (`at L args m ch ω hm hf`) evaluates `Kernel.walkFail` (SafeCmd.lean:283: the first thread
   whose walk is `none`), then `Kernel.firstFail` and `Kernel.apartWhy` at the walks, and adds
   `n.safe_at`, `n.apart` and `n.obs` as the loop-free mode does.
7. **The address check** at the walks' paths: `Kernel.sound_apart` (Apart.lean:538) at
   `hc := Kernel.walks_covers n.table F L args m ch ω`, with `Kernel.mems_shape` (Apart.lean:463)
   asking only that no summary has an `alloca`'s effect; `Kernel.apart_of_obs` (Apart.lean:607)
   adds the check to a witness of another relation at the same choice and oracle.

**`fmul contract`.** The mode's obligation at `fmul contract` on is proved: `Kernel.sound_of_paths`
(MojoProof/Sym/Kernel.lean:599) and `Kernel.sound_eval` (:750) are for every flag, at
`coversEntryWith contract`, `Ret.check contract` (at `WalkWith contract`) and
`Kernel.mems contract` (at `Valuation.intoWith contract`); `Kernel.admits`, `Kernel.Admits`,
`Kernel.safe_of_admits`, `Kernel.admitsApart`, `Kernel.mems_shape`, `Kernel.sound_apart` and
`Kernel.apart_of_obs` take the flag the same way, and each theorem's earlier statement is an
`example` at `contract := false` after it. `mojo_safe … contract` sets it. No loop-free kernel
with `fmul contract` is in tests/corpus or tests/sweep; the tests at the flag on are the naive
matmul's below, and `naiveOn` (MojoProofTest/SweepSafe.lean), the loop-free mode at the flag on
refused at the naive matmul's loop (no loop clause).

**The instances** (MojoProofTest/SweepSafe.lean, MojoProofTest/NaiveWalk.lean,
MojoProofTest/NaiveWalk2.lean): the naive matmul
`matmul_kernel_naive_float32_float32_float32_True_16_16826c8c` (tests/corpus/mgemm/, `naive` of
MojoProofTest/SymPhi.lean), whose body block `%52` has `fmul contract` and `fadd contract`.

- `naiveT` (`mojo_safe naiveT := SymPhi.naive.prog SymPhi.naive.fn_0 contract walk 18` under
  `mojo_kernel.share`, which reuses MojoProofTest/SymSelect.lean's `entry` as the summary of the
  entry block): `naiveT.sums`, `naiveT.table` and `naiveT.safe`, the kernel safe at every launch,
  arguments and memory whose walks of at most 18 blocks pass the admission. One kernel, every
  launch of its admission; the theorem alone shows no launch admitted.
- `naiveW` (MojoProofTest/NaiveWalk.lean, under `mojo_kernel.share`): the same command at one
  launch, `launch2 1 1 2 3` (one block of 2 × 3 threads; at `m = n = 1` thread 0 is in bounds
  and the five others are not), `K = 4`, the fuel 18 (`3 K + 6`: an in-bounds thread walks the
  blocks 0, 2, 3, then 4, 6, 3 `K` times, then 5, 7, 8), on `Mat.mem` of two `1 × 768` binary32
  rows with block `i + 1` at `4 (2 ^ 32 + 120000 i)` in both spaces (C of 201,028 bytes from
  `2 ^ 34`, A from `2 ^ 34 + 480,000`, B from `2 ^ 34 + 960,000`: apart, none at 0, and above
  the threads' `byval` copies, which `Kernel.SepChoice` places at `4096 (i + 1)` times their
  alignment), at `Kernel.SepChoice` and the oracle 0. It reuses `naiveT.sums`, `naiveT.table`
  and `naiveT.safe` (the same statements; the module checks that `naiveW.table` and
  `naiveW.safe` are not added), so one `safe` stays for the kernel and the fuel, and adds
  `naiveW.safe_at`, `naiveW.apart` and the witness `naiveW.obs`, a theorem with no premise: one
  launch, one choice, one oracle. Its twins are refused: the fuel 17 (thread 0's walk reaches no
  `ret`, `Kernel.walkFail`) and the flag off (block `%52` is outside the fragment, the walk
  mode's own summary). The address check refused, with the overlapping pair named, is
  SweepSafe.lean's `bitonicZero`.
- `naive_sep` (MojoProofTest/NaiveWalkSep.lean) adds the address check to the naive matmul's
  theorem `NaiveKernel.correct` at that launch, memory, choice and oracle (`Kernel.Sound.obs` at
  `naiveW.apart`, as ElemSep.lean's `vadd_sep` does at `vadd`).
- `naiveW2` (MojoProofTest/NaiveWalk2.lean, under `mojo_kernel.share`): the same command at the
  same launch, by its name `L2x3` (MojoProofTest/KernelXY.lean), with `m = 2`, `n = 3` and
  `K = 4`, so all six threads are in bounds, each walking the 18 blocks of `naiveW`'s thread 0;
  on `Mat.mem` of a `2 × 768` and a `3 × 768` binary32 matrix whose cells all differ (A of 1,536
  cells, 6,144 bytes, B of 2,304 cells, 9,216 bytes, C of 402,056 bytes, at `naiveW`'s
  addresses), each built by `Tensor.Rep.ofArray` from the list of its cells (the next paragraph
  says why). It reuses `naiveT.sums`, `naiveT.table` and `naiveT.safe` (checked: `naiveW2.table`
  and `naiveW2.safe` are not added) and adds `naiveW2.safe_at`, `naiveW2.apart` and the witness
  `naiveW2.obs`, a theorem with no premise: one launch, one choice, one oracle. The module builds
  in 164 s at a peak of 12.2 GB, at the default heartbeat limit. Until `n.apart` passed `hfn` as a
  term, the test ran at `n = 1` (two threads in bounds; 114 s, 10.0 GB): at `n = 3`, and at
  `m = n = 2`, `naiveW2.apart` exceeded the limit, since the tactic `by rfl` that filled
  `Kernel.sound_apart`'s `hfn` ran after the decision and its check counted the decision's
  allocations (the limit's two counts: **At one launch**, above). In scratch checks at `n = 3`,
  the decision takes 67 to 74 s in each form, at about 12 GB: `Kernel.admitsApart` alone,
  `naiveW2.safe_at`, and `naiveW2.apart` written out with `(hfn := rfl)` pass; `naiveW2.apart`
  with `hfn` by the tactic, and the decision followed by `by trivial`, stop at the limit. At
  `n = 1` the profiler gave `naiveW2.safe_at` 50 s and `naiveW2.apart` 100 s of type checking in
  115 s of wall time, the two checks running at once; with `Elab.async false`, 49 s and 60 s, the
  decision alone 49 s.

**The deep recursion and the inputs (fixed at the inputs).** At the inputs of `2 × 768` and
`3 × 768` built by `Tensor.Rep.ofFn` (MojoProofTest/Precond.lean's `xN` and `yN`, 6,144 and
9,216 bytes) the kernel's evaluation of the walks (`decide +kernel` of `Kernel.admitsWalk`,
already at one thread and `K = 1`) stops with "(kernel) deep recursion detected", at any address
(4 or `2 ^ 34`), from walk fuel 6, the first block that reads an input (the loop's header entered
from the body, whose `fadd` needs the two `load`s); it passes at inputs of 3,072 bytes
(`1 × 768`) and at input blocks of 9,216 bytes of `List.replicate`. The term that recurses is the
tensor's buffer, not its encoding: `Tensor.Rep.ofFn` builds the buffer by
`TorchLean.Storage.ofFn`, a `Fin.foldl` of `Array.push` from an empty array, and `Array.push` is
`List.concat` on the array's list, so a buffer of `n` cells is `n` nested `List.concat`s, which
the kernel unfolds down to the first cell to read any cell (`Tensor.getFlat`). A form of
`tensorBytes` (MojoProof/Sem/Buffer.lean:290) that checks every element's encoding by `List.all`
and then joins the encodings by `List.flatMap`, proved equal to the present one, does not change
this: with it, at `xN` and `yN`, `Kernel.admitsWalk` at one thread (68.8 s) and at
`launch2 1 1 2 3` (82.8 s), and `Kernel.admitsApart` at that launch (87.1 s), still stop with the
deep recursion. With the same cells in tensors built by `Tensor.Rep.ofArray` from the list of the
cells, whose buffer is then that list, both pass with either form: `Kernel.admitsWalk` at
`launch2 1 1 2 3` in 72.1 s with the other form and 72.9 s with the present one,
`Kernel.admitsApart` in 85.9 s and 79.6 s (`m = 2`, `n = 3`; about 12 GB a file; each a scratch
file of one theorem a line, by `lake env lean` with the profiler). So `tensorBytes` stays as it
is, and a launch test at larger inputs builds its tensors from the list of their cells, as
MojoProofTest/NaiveWalk2.lean does at these sizes.

What it covers: every launch, arguments and memory of the admission; a loop of any trip count,
the count being evaluated at each launch, not stated of the launch's sizes. What it does not: a
family of launches by one formula (the same as the loop-free mode: the result covers the
admitted launches, each decided by evaluation); a loop whose blocks are outside the fragment at
the flag chosen; a loop with an `alloca` in its body (the step's shape lemma and the `alloca`
premises of the universal theorem's plan, one block per iteration, a slot per step); and any
file of the sweep (round 3, below: the walk mode applies at 113 files, none proved).

**Round 3 of the sweep**: the attempt with the walks (scripts/SafeSweep.lean `walkMode`, at a
kernel whose first gap is a loop: each block's summary at `fmul contract` with `alloca` off, then
`coversTable` on them; a new checker revision, so every file is attempted again), run at checker
revision `966aeafb6d507f91` on the 820 kept files and rerun at `64b63cd0a3fe6c29` (the at-form's
`hfn` in SafeCmd.lean) with every outcome and reason the same (the table then: 28
importer refusals, 792 automation failures, 0 proved, 0 counterexamples). The 113 files whose first gap is
`a loop at block`, each of which has `fmul contract` and `fadd contract` and no `alloca` (the
measurement at revision `e360bb1d47deda4a`), now have the reason `a loop at block %<h>; the walk
mode applies (<n> blocks)` (101 files at 7 blocks, 12 at 19); the outcome stays
`automation failure`, since the attempt chooses no launch, arguments, memory or fuel, and a test
module supplies the theorem at one launch as for the bitonic step. The self-test's row is
the naive matmul kernel's: `a loop at block %46; the walk mode applies (9 blocks)`. The
`coversTable` there is evaluated on the summaries the attempt itself built, so "applies" says
only that every block summarizes at the flag with `alloca` off: no walk and no admission is
evaluated.

**Round 4 of the sweep**: the order by the call graph (step 1), the compile with `-I` (step 2) and
the lifetime markers in the block checker (`SEff.live`, MojoProof/Sym/Term.lean; a new checker
revision). The order step was run again on the same export, with the library read from a checkout
at bbc13a71 (the export has no max/kernels/src); 306 test files reach a universe function, 251 of
them naming none in an `enqueue_function`. The compile step went on from round 3's state, less the
rows of the 19 files that had not built for want of `-I`: 183 files (4 of the 19 among them; 156
built, 27 did not, every one at `sm_80`, 25 of them on a constraint that names a newer target), so
that 419 of the 892 files at an NVIDIA target are compiled; of the 473 not compiled, 23 launch or
reach a universe function. The keep step kept 2,359 files (round 3's 820 among them, at the same
digests) of 48 functions from 72 test files. The attempt ran at checker revision
`8d9505cbc2e3ece6` on tree 99f6b60, 2,359 attempts in 8 workers, 643 s, at most 3.34 GB a worker;
the table was written at the same tree with one sentence of this page uncommitted (no module of
the revision). roadmap/kernels/sweep.tsv has 2,787 rows: 2,359 of kept files (134 importer
refusals, 2,225 automation failures, 0 proved, 0 counterexamples) and 428 of no kept file (42 not
compiled, 11 whose file does not build, 375 that no test launches: no listed file reaches 165, the
files that launch the name launch another function of it or do not say which 20, the files that
reach it built and emitted no specialization of it 145, did not build 22, were not compiled 23).
The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. Of round 3's 820
files, 671 have round 3's outcome and reason; the other 149 are the files whose first gap was
`lifetime.start` (146) or `lifetime.end` (3): every one passes its markers, and stops at
`shfl.sync.bfly` (69), `griddepcontrol.launch.dependents` (67), a branch to a block with vector
`phi`s (5), a block of a loop outside the walk mode's flag (5) or the CTA barrier (3). The first
gaps of the 2,359, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 858 | `call @llvm.nvvm.shfl.sync.idx.i32` | the `multistage_gemm_kernel` family, the `gemv_kernel` family |
| 404 | `call @llvm.vector.reduce.and.*` (a one-argument reduction) | `rms_norm_gpu_warp_tiling`, `rms_norm_gpu_warp_per_row`, `rms_norm_gpu_block` |
| 291 | a loop; the walk mode applies (181 at 7 blocks, 55 at 10, 1 at 16, 48 at 19, 6 at 20) | `matmul_kernel_naive` (112), `naive_grouped_matmul_kernel` (61), `conv2d_gpu_naive_nhwc_rscf` (42), `matmul_kernel_naive_epilogue_fn` (36), `_compute_fn` (27) |
| 153 | a call of a `grid_controls` function | `conv2d_gpu_naive_nhwc_rscf`, `rms_norm_gpu_warp_tiling`, `gemv_split_k_compute_fn` |
| 143 | `call @llvm.nvvm.shfl.sync.bfly.i32` | the `gemv_split_k` family, `rms_norm_gpu_block` |
| 138 | `call @llvm.nvvm.griddepcontrol.launch.dependents` | the `gemv_split_k` family |
| 110 | a branch to a block with vector `phi`s | the `conv3d_gpu_naive_ndhwc_qrscf` family, `rms_norm_gpu_warp_tiling_128`, `mha` |
| 48 | `call @llvm.nvvm.barrier.cta.sync.aligned.all` | the `gevm_kernel` family, `repack_Q4_0_for_sm8x` |
| 134 | importer: the intrinsics `bar.warp.sync` (32), `fabs.f*` (24), `ctlz.i*` (20), `cp.async.wait.all` (18); the type `contract` (14); a line that does not parse (10); inline `ex2.approx.ftz.f32` (11), `cvt.rn.satfinite` (3); `fence` (2) | `group_norm_gpu_*`, the `*_epilogue_fn` variants, `grouped_matmul_rowwise_scaled_fp8_kernel`, `mha`, `matmul_sm100_blockwise_scaled_fp8_1d2d_wrapper` |
| 80 | the rest: `insertvalue` 21, a `store` 18, `fcmp` 10, `maxnum` 13, `select` 8, a loop outside the walk mode's flag 8, the mode applies 2 | `multistage_gemm_split_k_kernel`, `topk_wrapper`, `group_norm_gpu_multi_block_norm`, `bitonic_global_step` |

No `lifetime` call is a first gap. As in round 3, a loop's "the walk mode applies" evaluates no
walk and no admission, so none of the 291 is proved, and no kept file of the round is proved. The
corpus step was not run this round: tests/sweep/ keeps its 131 files, of the 372 (function, test
file) pairs the kept files now have.

**Step 2 at collective calls** (after round 4; round 5, below, ran at this checker revision).
The block checker runs one thread, so a call of a collective (`Coll.of`: the CTA barrier
`llvm.nvvm.barrier.cta.sync.aligned.all` and the warp shuffles `llvm.nvvm.shfl.sync.*`) is outside
its fragment, and 1,049 of round 4's first gaps were one. The attempt's step 2 now runs a block
with such a call by the segment checker: `MojoProof.Sym.pieceStops P b alloca`
(MojoProof/Sym/Segment.lean) is the list of the positions of block `b` whose callee
`P.intrinsics` names a collective, and with the `alloca` flag off a lifetime marker too (the
block checker takes the markers only with the flag); `MojoProof.Sym.summarizePieces P fn
b.label p0 (pieceStops P b true) true` summarizes the segments between them with the `alloca`
flag, each call at a stop as `SState.waitAt` takes it, and `Piece.through` runs a thread through
the segments of such a summary for every program (a fact of each thread: what a collective
delivers to it is a premise). A block without a collective call runs by `summarizeAt true … true`
as before. A refusal names the first segment refused: the first statement in it that the block
checker refuses (`in a segment between collective calls`) or the call that ends it (`a
collective call the segment checker refuses (SState.waitAt)`). A kernel whose blocks all pass and
that has a collective call goes to neither mode: its reason is `collective calls (@<callee>
<calls>, …) in <n> blocks: every block passes the per-thread block checker …`, after `a loop at
block <label>; ` when it has a loop, and its outcome `automation failure`. Every block passing is
not a theorem of the kernel: the theorems of a kernel with collective calls,
`Kernel.sound_of_warps`, `Kernel.sound_of_prefixes` and `Kernel.sound_of_phases`
(MojoProof/Sym/KernelWarps.lean), take each lane's runs and what the collectives deliver as
premises, which no step of the attempt discharges. The segment checker has no `fmul contract`
flag, so a segment with an `fmul contract` is refused where the block checker with the flag
takes it. Tests: MojoProofTest/SymStops.lean computes the stops at two blocks of each of the two
kernels of tests/corpus/gemv/ by evaluation, and runs no launch: at gemv_kernel's entry block `%6`
with the flag off they are the hand list `gemvStops` of MojoProofTest/SymSeg.lean (the two
`shfl.sync.idx` calls and the nine lifetime markers; with the flag on, the two calls), at its
warp reduction `%78` the five `shfl.sync.bfly` calls, at gevm_kernel's `%59` the barrier and five
shuffles (with the flag off and on), at its entry block `%6`, which has no collective, none, and
`summarizePieces` at gevm_kernel's `%59` gives a summary (with the open twin: `%6` from statement 0
with the flag off has none). `gemvStops` stays, since three other test modules name it
(MojoProofTest/GemvEntryRun.lean, GemvWarp.lean and SymGemvTail.lean). The attempt's self-test
has three new rows: gemv_kernel (`a loop at block %54; collective calls
(@llvm.nvvm.shfl.sync.idx.i32 2, @llvm.nvvm.shfl.sync.bfly.i32 5) in 2 blocks`), gevm_kernel (`a
loop at block %39; collective calls (@llvm.nvvm.barrier.cta.sync.aligned.all 1,
@llvm.nvvm.shfl.sync.bfly.i32 5) in 1 block`), and the layernorm kernel of
tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs128_847b1b53.nvptx.ll, refused inside a
segment of block `%151`, at statement 31 (`call float @llvm.maxnum.f32`).

A check of the new step on 60 of round 4's kept files, the first 20 in attempts.tsv's order of
each of the three first gaps at a collective (`shfl.sync.idx`, `shfl.sync.bfly`, the CTA
barrier), by a scratch copy of the attempt: 33 pass every block, each with a loop (`a loop at
block …; collective calls …`), and 27 have a new first gap.

| first gap in round 4 | every block passes | new first gap (count) |
|---|---|---|
| `call @llvm.nvvm.shfl.sync.idx.i32` | 1 | a call of a `grid_controls` function 7, a branch to a block with vector `phi`s 6, `sub` with a `ptrtoint` constant operand 5 (4 inside a segment), a `getelementptr` with a constant `getelementptr` operand inside a segment 1 |
| `call @llvm.nvvm.shfl.sync.bfly.i32` | 16 | `call @llvm.nvvm.rsqrt.approx.ftz.f` inside a segment 4 |
| `call @llvm.nvvm.barrier.cta.sync.aligned.all` | 16 | `fmul contract` inside a segment 4 (the segment checker has no `fmul contract` flag) |

None of the 60 is proved, and no theorem is added by the check.

**The block checker at grid dependency control and at the pure intrinsics** (after the check
above; round 5, below, ran at this checker revision). Two of round 4's first gaps are now in
the block checker's fragment (docs/automation.md, What the checker checks). A call of
`llvm.nvvm.griddepcontrol.wait` or `llvm.nvvm.griddepcontrol.launch.dependents` (138 first gaps,
the `gemv_split_k` family) with no arguments and no fast-math flags, of a declaration whose
attributes `Func.check` accepts, adds no node and no effect (`exec_griddep`,
MojoProof/Sym/Exec.lean), as the semantics' call does nothing (T19 of docs/TRUST.md: a launch is
an isolated grid). The target check stays at the launch (`Func.check` of the kernel,
`Func.griddepBad`). MojoProofTest/SymGriddep.lean, by evaluation at one kernel parsed from LLVM
text: at `sm_90a` the summary of the entry block, its obligations holding at a launch, the
checker accepting it and the interpreter's run reaching the end; at `sm_80` the refusal of
`Func.check` and of `Grid.start`, with its message (the block checker still summarizes the
block: it checks the declarations, not the kernel). A call of `llvm.vector.reduce.and` (404
first gaps, the `rms_norm_gpu_*` kernels), `llvm.vector.extract` or `llvm.stepvector`, with no
fast-math flags and no call-site attributes, each argument an operand or a closed constant
(`Value.closedLit`, such as `splat (i1 true)` or `zeroinitializer`), is one node `SNode.callAt`
(MojoProof/Sym/Term.lean) whose value is the semantics' own `intrinsic` on the arguments'
values. The purity lemma `intrinsic_argsOnly` (MojoProof/Sym/ArgsOnly.lean: for every intrinsic
of `Intrinsic.argsOnly`, contexts, scopes, fast-math flags and argument values, `intrinsic`
reads neither the context nor the scope and leaves the memory) gives the case of
`SState.stmt_sound` for every program (`SState.callAt_sound`, MojoProof/Sym/Block.lean). The
integer maximum and minimum keep their own node `SNode.minmax`, which seven library modules and
three test modules read: it is payload only when an operand is and passes the payload check
(O3) (`SNode.pay`, `SNode.payOk`, MojoProof/Sym/Payload.lean), and `mojo_obl` evaluates it
(`SNode.eval_smax_ofNat`, MojoProof/Sym/OblLemmas.lean), where `SNode.callAt` is always payload
and fails (O3); as an instance of `SNode.callAt` it would lose both, and keeping them would need
`SNode.callAt`'s payload role and (O3) case by intrinsic, with their two lemmas
(`SNode.eval_skel`, `SNode.eval_rel`). `SNode.minmax` is the node of a scalar integer maximum or
minimum only (`minmax signed max (.int w)` on two operands that `SState.op` takes), since its
evaluation is the scalar `intMinMax`: a vector maximum or minimum (`llvm.smax.v4i32`), whose
`intrinsic` case is lane by lane (`lanes2`), and one on a closed constant (`zeroinitializer`),
which `SState.op` does not take, are `SNode.callAt`, as is a call of `minmax` whose declaration
fails the node's conditions: `SState.stmt`'s arm falls through to `SState.argsOps` in place of
refusing. `llvm.vector.extract` at an index that is not a multiple of the result's length and
`llvm.stepvector` of elements narrower than 8 bits are ill-formed ("'llvm.vector.extract'
Intrinsic", Arguments; "'llvm.stepvector' Intrinsic"): `intrinsic` refuses the first
(`Fault.unsupported`, as a call it does not admit), so `SNode.callAt`'s obligation fails, and
`Intrinsic.sig` refuses the second, so the importer refuses its declaration
(MojoProofTest/SymTyped.lean evaluates these cases, the lifetime marker's operand type and `select`
of floats and of pointers). MojoProofTest/SymPure.lean, by evaluation at one kernel
parsed from LLVM text: `reduce.and` of `splat (i1 true)`, of `zeroinitializer` and of a mask
computed by `insertelement`, `stepvector` of `<4 x i32>` and `extract` of `<2 x i32>` at index
2 are accepted, the obligations hold at a launch, and each register's value under the summary is
the interpreter's; a call whose argument has the call-site attribute `noundef` is refused. Round
5, below, attempted every file of these first gaps again.

**Round 5 of the sweep**: the call graph with one launch scanner over whole function bodies and
the names a function binds not followed (step 1), its library read from an export of
max/kernels/src at 483e1348 (the commit of the test files' export; round 4 read a checkout at
bbc13a71), the compile with the retry at a newer target (step 2), and the block checker through
collective calls, grid dependency control and the pure intrinsics (the three paragraphs above;
checker revision `84a6e46da936ad03`). Of the 1,003 test files, 61 launch a universe function by
name and 319 reach one in the call graph, 262 of them naming none in an `enqueue_function` (306
and 251 in round 4). The compile step went on from round 4's state, less the rows of the 34 files
whose failure names a newer target: 204 files compiled (172 built, 32 did not; 48 retried at a
newer target, 42 of them built), the 34 among them (28 built at `sm_100a`, 2 at `sm_90a`, 4 failed
at `sm_90a` on a note that names `sm_100`). So 589 of the 892 files at an NVIDIA target are
compiled; the 303 not compiled are the last of the order, none of them launching or reaching a
universe function. The largest compile that built had a peak resident set of 5.33 GB; one at
`sm_90a` was ended at mojoc.sh's 16 GB cap. The keep step kept 3,328 files (round 4's 2,359 among
them, at the same digests) of 56 functions from 111 test files. The attempt ran at tree a983dff,
3,328 attempts in 8 workers, 790 s, at most 3.30 GB a worker. roadmap/kernels/sweep.tsv has 3,747
rows: 3,328 of kept files (322 importer refusals, 3,006 automation failures, 0 proved, 0
counterexamples) and 419 of no kept file (45 not compiled, 7 whose file does not build, 367
that no test launches: no listed file reaches 132, the files that launch the name launch another
function of it or do not say which 20, the files that reach it built and emitted no
specialization of it 189, did not build 15, were not compiled 11). The 2 supplied theorems
annotate the `bitonic_global_step` rows, as before. Of round 4's 2,359 files, 768 have round 4's
outcome and reason; the other 1,591 are exactly the files whose first gap was a collective call
(1,049), `griddepcontrol.launch.dependents` (138) or `vector.reduce.and` (404), and each passes
the call. Of the 1,049, 214 pass every block (all with a loop), 567 stop at a statement the block
checker refuses outside a segment (`grid_controls` 245, a branch to a block with vector `phi`s
182, `sub` 122, `select` 16, `fadd` and `fmul` 1 each) and 268 inside one (`sub` 201,
`cp.async.wait.group` 29, `rsqrt.approx` 20, `fmul contract` 16, `getelementptr` 2); the 138 stop
at a call of a `grid_controls` function, and of the 404, 360 at `select` and 44 at a
`grid_controls` call. The first gaps of the 3,328, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 830 | a call of a `grid_controls` function (a defined function, not an intrinsic) | the `gemv_split_k` family, the `gemv_kernel_vector` family |
| 458 | `select` of `float` (414) or `ptr` (44) values (the block checker takes `select` of integers) | `rms_norm_gpu_warp_tiling`, `rms_norm_gpu_warp_per_row`, `rms_norm_gpu_block`, `gemv_kernel_epilogue_fn` |
| 385 | a loop; the walk mode applies (242 at 7 blocks, 84 at 10, 2 at 13, 3 at 16, 48 at 19, 6 at 20) | `matmul_kernel_naive` (135), `naive_grouped_matmul_kernel` (90), `matmul_kernel_naive_epilogue_fn` (56), `_compute_fn` (43), `conv2d_gpu_naive_nhwc_rscf` (42) |
| 379 | a branch to a block with vector `phi`s | the `gemv_kernel_vector` family, `conv3d_gpu_naive_ndhwc_qrscf` |
| 304 | `sub` with a `ptrtoint` constant operand, inside a segment between collective calls | the `multistage_gemm_kernel` family |
| 283 | a loop; collective calls, every block passes | `gemv_split_k` (76), `gemv_kernel` (42), `gemv_split_k_compute_fn` (39), `gemv_kernel_epilogue_fn` (35), `gevm_kernel` (22) |
| 154 | `sub` with a `ptrtoint` constant operand, in a block with no collective call | `multistage_gemm_split_k_kernel`, `multistage_gemm_kernel` |
| 322 | importer: the intrinsics `rcp.approx.ftz.f` (94), `cp.async.wait.all` (40), `bar.warp.sync` (32), `fabs.f*` (24), `ctlz.i*` (20), `vector.interleave2` (12), `vector.deinterleave2` (10), `nvvm.fabs.v2bf16` (2); inline `ex2.approx.ftz.f32` (56), `cvt.rn.satfinite` (3); the type `contract` (14); a line that does not parse (13); `fence` (2) | `grouped_quantize_nvfp4_row_amax_kernel`, `mha`, `mha_splitk_reduce`, `group_norm_gpu_*`, the `*_epilogue_fn` variants |
| 43 | `insertvalue` | `multistage_gemm_split_k_kernel`, `batched_matmul_kernel_gpu` |
| 43 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 29 | `fmul contract` inside a segment (the segment checker has no `fmul contract` flag) | `gemv_kernel_compute_fn`, `gevm_kernel_compute_fn` |
| 23 | `call @llvm.nvvm.rsqrt.approx.ftz.f` inside a segment | `rms_norm_gpu_block` |
| 18 | a `store` | `topk_wrapper` |
| 57 | the rest: a loop outside the walk mode's flag 18, `fcmp` 12, `maxnum` 13, `shufflevector` 8, a `getelementptr` inside a segment 2, the mode applies 2, `fadd` 1, `fmul` 1 | `mha`, `group_norm_gpu_multi_block_norm`, `matmul_kernel_naive_epilogue_fn`, `gemv_split_k_compute_fn`, `bitonic_global_step` |

In the block checker no collective call, lifetime marker, `griddepcontrol` call or
`vector.reduce.and` is a first gap (the importer refuses 32 files at the intrinsic
`bar.warp.sync`), and no refusal is at a collective call itself (`a collective call the segment checker refuses`).
Every row with collective calls whose blocks all pass has a loop. As in round 4, "the walk mode
applies" evaluates no walk and no admission, and "every block passes" is a fact of each block for
one thread, not a theorem of the kernel: none of the 385 and none of the 283 is proved, and no
kept file of the round is proved. The corpus step was not run this round: tests/sweep/ keeps its
131 files.

**Round 6 of the sweep**: the compile's evidence per attempt and its resume (steps 2 and 3: only
a built attempt's kernels kept, a file's rows in one append, resume at a final attempt), the call
graph's scopes (step 1), cut kernel names (step 3), and the block checker with `select` at every
first-class type and the integer maximum and minimum at a scalar integer only (`SNode.callAt`
otherwise; checker revision `d133b78288a25142`, tree dc31669). The order step gives round 5's
order and reach (61 of the 1,003 test files launch a universe function by name, 319 reach one). The
compile step went on from round 5's state: first the 6 files whose failure named a newer target
(each built at `sm_100a`), then the files with no row in the order, until its budget of 5,592 s
ended: 212 files in 241 attempts, 190 built (20 at a newer target after a failure) and 22 failed
(7 AMD-only by their compile log, 3 at `sm_80` with `Cannot select: intrinsic` and no constraint
note, so not compiled again at `sm_90a`); 97 files, the last of the order, were not reached. So
795 of the 892 files at an NVIDIA target are compiled. The largest compile peaked at 12.0 GiB.
The keep step kept 3,893 files (round 5's 3,328 among them, at the same digests; 44 of the 565 new
ones by the cut-name rule) of 64 functions from 145 test files. The attempt ran at every kept file
(the checker revision changed, so no row is reused), 3,893 attempts in 8 workers, 1,666 s, at most
3.23 GB a worker. roadmap/kernels/sweep.tsv has 4,304 rows: 3,893 of kept files (558 importer
refusals, 3,335 automation failures, 0 proved, 0 counterexamples) and 411 of no kept file (51 not
compiled, 1 whose file does not build, 359 that no test launches: no listed file reaches 132, the
files that launch the name launch another function of it or do not say which 20, the files that
reach it built and emitted no specialization of it 182, did not build 14, were not compiled 11).
The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. Of round 5's 3,328
files, 2,870 have round 5's outcome and reason; the other 458 are exactly the files whose first
gap was `select`, and each passes it: 230 stop at a branch to a block with vector `phi`s, 188 at
`llvm.nvvm.rsqrt.approx.ftz.f` (184 inside a segment, 4 in a block) and 40 at a loop (32 with
collective calls whose blocks all pass, 5 at a block outside the walk mode's flag, 3 where the
walk mode applies). Of the 565 new files, 236 are importer refusals (`cp.async.wait.all` 157,
inline `ex2.approx` 44, `mbarrier.init.p3` 20, then 15 more) and 329 automation failures (a
vector-`phi` branch 100, a `grid_controls` call 64, the walk mode applies 57, `sub` 46, a loop
outside the walk mode's flag 27, collective calls whose blocks all pass 24, then 11 more). The
first gaps of the 3,893, most frequent first (tmp/s81m/reasons.py):

| files | first gap | functions (the most frequent) |
|---|---|---|
| 894 | a call of a `grid_controls` function (a defined function, not an intrinsic; 2 inside a segment) | the `gemv_split_k` family, the `gemv_kernel_vector` family |
| 709 | a branch to a block with vector `phi`s | `rms_norm_gpu_warp_tiling` (138), `mha` (116), `gemv_kernel_vector` (113), `rms_norm_gpu_warp_per_row` (92) |
| 558 | importer: the intrinsics `cp.async.wait.all` (197), `rcp.approx.ftz.f` (94), `bar.warp.sync` (37), `fabs.f*` (24), `mbarrier.init.p3` (20), `ctlz.i*` (20), `vector.deinterleave2` (16), `vector.interleave2` (12), `nvvm.fabs.v2bf16` (2); inline `ex2.approx.ftz.f32` (100), `cvt.rn.satfinite` (4), `cvt.rn.f16x2.e4m3x2` (2), `redux.sync.max` (1); `select contract` (14: the parser reads the flag `contract` as the condition's type); a line that does not parse (13); `fence` (2) | `mha` (100), `mha_decoding` (99), `grouped_quantize_nvfp4_row_amax_kernel` (92), `mha_splitk_reduce` (63), `_routed_rows_finalize` (20) |
| 504 | `sub` with a `ptrtoint` constant operand (330 inside a segment between collective calls, 174 not) | the `multistage_gemm_kernel` family, `multistage_gemm_split_k_kernel` |
| 445 | a loop; the walk mode applies (285 at 7 blocks, 93 at 10, 50 at 19, 6 at 20, 5 at 16, 3 at 4, 2 at 13, 1 at 28) | `matmul_kernel_naive` (147), `naive_grouped_matmul_kernel` (99), `matmul_kernel_naive_epilogue_fn` (61), `_compute_fn` (43), `conv2d_gpu_naive_nhwc_rscf` (42), `mha` (41) |
| 339 | a loop; collective calls, every block passes (217 with the CTA barrier, 212 of them with shuffles too; 122 with shuffles only) | `gemv_split_k` (80), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (50), `gemv_split_k_compute_fn` (39) |
| 211 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (207 inside a segment, 4 in a block) | `rms_norm_gpu_warp_tiling` (138), `rms_norm_gpu_block` (46), `rms_norm_gpu_warp_per_row` (23), `apply_qk_rms_norm_gpu_block` (4) |
| 50 | a loop at a block outside the walk mode's fragment (the walk summarizes with `fmul contract` on and `alloca` off; each of the 50 blocks it reports begins with an `alloca`) | `mha` (43), `matmul_kernel_naive_epilogue_fn` (5), `repack_GPTQ_for_sm8x` (2) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 43 | `insertvalue` | `multistage_gemm_split_k_kernel`, `batched_matmul_kernel_gpu` |
| 29 | `fmul contract` inside a segment | `gemv_kernel_compute_fn`, `gevm_kernel_compute_fn` |
| 18 | a `store` | `topk_wrapper` |
| 46 | the rest: `maxnum` 13, `fcmp` 12, `shufflevector` 10, `atomicrmw` 4, the mode applies 3, a `getelementptr` inside a segment 2, `fadd` 1, `fmul` 1 | `matmul_kernel_naive_epilogue_fn`, `group_norm_gpu_multi_block_norm`, `gemv_split_k_compute_fn`, `_moe_histogram_kernel`, `bitonic_global_step` |

In the block checker, no `select`, collective call, lifetime marker, `griddepcontrol` call or
`vector.reduce.and` is a first gap. In the importer, `select contract` stops 14 files (the parser
reads the flag as the condition's type) and the intrinsic `bar.warp.sync` 37 (the importer has no
signature for it). Of the 3 rows where the mode applies, 2 are `bitonic_global_step`'s (as before) and 1
is `set_buffer_lengths_to_zero`'s, a kept file of the cut-name rule (one block, `coversEntry`
holds); the attempt chooses no launch, arguments or memory, so none is proved. As in round 5,
"the walk mode applies" and "every block passes" are facts of the blocks, not theorems of the
kernel: no kept file of the round is proved. Of round 5's 283 rows whose blocks all pass, 189
have the CTA barrier (184 with shuffles too) and 94 shuffles only; the plan's 38 below are only
the files whose round-4 first gap was the barrier. The corpus step was not run this round:
tests/sweep/ keeps its 131 files.

After round 6, three changes reach these rows at the next round. The parser reads a `select`'s
fast-math flags (`Inst.select`'s `FastMath` field), and the importer's static check
(`selectBad`, which `Func.check` runs on every `select`, reachable or not) admits none or
`contract` alone on a floating-point result, with the flagless value, and refuses every other
flag, naming it, a condition that is not `i1` or `<n x i1>` with arms of `n` lanes, and arms of
different types; the 14 `select contract` files are of the admitted form. The same check
refuses an `llvm.vector.extract` call whose index is not a constant multiple of the result's
length with the result inside the source (`extractBad`). The walk mode's message at a block
refused there names both flags and the first statement the block checker refuses: `a loop at
block <label>; the walk mode summarizes with fmul contract on and alloca off: block <label> is
outside the fragment at statement <i>: <statement>` (scripts/SafeSweep.lean, `walkMode`; its
self-test pins the text).

**Round 7 of the sweep**: the compile step takes mojo's status from the compile log and calls an
attempt built only when that status is 0 and the host file and every listed per-kernel file are
there; it compiles a file whose log names an intrinsic its target cannot select at the target
`INTRINSIC_TARGET` gives; and it checks for a stop before each file's commit (step 2). The call
graph reads an alias only in a scope that holds the launch, and a line inside brackets opened on an
earlier line continues that line (step 1). A cut kernel name maps to a function only when exactly
one of its module's functions begins with it (step 3). The block checker has `select`'s flags and
typing, `ptr null` operands and the lifetime marker on `poison` (checker revision
`3102ad05b2c9c4d8`, tree 34ded55). The order step's 1,003 rows have round 6's rank, path, size,
target and launches; 29 of them reach one more function, and 319 files reach a universe function, as
before. The compile step went on from round 6's state, after the one-time `statuses` migration of
its rows: first the 3 files whose log names an intrinsic `sm_80` cannot select (each built at
`sm_90a`), then the 97 files with no row, in the order's rank. It compiled all 100 before its budget
ended, in 126 attempts: 89 built (19 at a newer target after a failure) and 11 failed (3 AMD-only by
their compile log, 2 killed at mojoc.sh's 16 GiB cap). So all 892 files at an NVIDIA target are
compiled, 818 of them built. The largest compile that built peaked at 5.1 GiB. The keep step kept
4,073 files of 62 functions from 153 test files: round 6's 3,893 at the same digests less 3, and 183
new ones, all from this run's compiles. The 3 are 3 of round 6's 44 cut-rule files, which the
stricter rule drops (`init_vector_gpu` 2, `_init_block_scaled_scales_gpu` 1). The attempt ran at
every kept file (the checker revision changed, so no row is reused), 4,073 attempts in 8 workers,
1,660 s, at most 3.29 GB a worker. roadmap/kernels/sweep.tsv has 4,486 rows: 4,073 of kept files
(587 importer refusals, 3,486 automation failures, 0 proved, 0 counterexamples) and 413 of no kept
file (51 not compiled, 1 whose file does not build, 361 that no test launches: no listed file
reaches 130, the files that launch the name launch another function of it or do not say which 20,
the files that reach it built and emitted no specialization of it 186, did not build 14, were not
compiled 11). The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. Of the
3,890 files of both rounds, 3,826 have round 6's outcome and reason. The other 64 are the 14 `select
contract` files, which the importer now reads and which stop at the intrinsic `llvm.ctlz.i64` (no
signature), and the 50 at a block outside the walk mode's flag, whose reason now names the statement
(an `alloca` at statement 0 in each). Of the 183 new files, 30 are importer refusals
(`cp.async.wait.all` 24, inline `ex2.approx` 6) and 153 automation failures (a vector-`phi` branch
37, a `grid_controls` call 36, collective calls whose blocks all pass 34, the walk mode applies 22,
`insertvalue` 12, `sub` 8, 4 of them inside a segment, a loop outside the walk mode's flag 4). The
first gaps of the 4,073, most frequent first (tmp/s82m/reasons.py):

| files | first gap | functions (the most frequent) |
|---|---|---|
| 930 | a call of a `grid_controls` function (a defined function, not an intrinsic; 2 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `gemv_split_k_compute_fn` (64), `gemv_kernel_vector_compute_fn` (63) |
| 746 | a branch to a block with vector `phi`s | `rms_norm_gpu_warp_tiling` (138), `mha` (126), `gemv_kernel_vector` (117), `rms_norm_gpu_warp_per_row` (92) |
| 587 | importer: the intrinsics `cp.async.wait.all` (221), `rcp.approx.ftz.f` (94), `bar.warp.sync` (37), `ctlz.i*` (34, 14 of them the round-6 `select contract` files), `fabs.f*` (24), `mbarrier.init.p3` (20), `vector.deinterleave2` (16), `vector.interleave2` (12), `nvvm.fabs.v2bf16` (2); inline `ex2.approx.ftz.f32` (106), `cvt.rn.satfinite` (3), `cvt.rn.f16x2.e4m3x2` (2), `redux.sync.max` (1); a line that does not parse (13); `fence` (2) | `mha` (112), `mha_decoding` (111), `grouped_quantize_nvfp4_row_amax_kernel` (92), `mha_splitk_reduce` (67), `_routed_rows_finalize` (20) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment between collective calls, 178 not) | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175), `multistage_gemm_kernel_epilogue_fn` (86), `_compute_fn` (52) |
| 467 | a loop; the walk mode applies (307 at 7 blocks, 93 at 10, 50 at 19, 6 at 20, 5 at 16, 3 at 4, 2 at 13, 1 at 28) | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `matmul_kernel_naive_epilogue_fn` (61), `_compute_fn` (51), `conv2d_gpu_naive_nhwc_rscf` (42), `mha` (42) |
| 373 | a loop; collective calls, every block passes (235 with the CTA barrier, 230 of them with shuffles too; 138 with shuffles only) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 211 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (207 inside a segment, 4 in a block) | `rms_norm_gpu_warp_tiling` (138), `rms_norm_gpu_block` (46), `rms_norm_gpu_warp_per_row` (23), `apply_qk_rms_norm_gpu_block` (4) |
| 55 | `insertvalue` | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment (the walk summarizes with `fmul contract` on and `alloca` off; in each of the 54 the statement it reports is an `alloca` at statement 0) | `mha` (47), `matmul_kernel_naive_epilogue_fn` (5), `repack_GPTQ_for_sm8x` (2) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 29 | `fmul contract` inside a segment | `gemv_kernel_compute_fn`, `gevm_kernel_compute_fn` |
| 18 | a `store` | `topk_wrapper` |
| 44 | the rest: `maxnum` 13, `fcmp` 12, `shufflevector` 8, `atomicrmw` 4, the mode applies 3, a `getelementptr` inside a segment 2, `fadd` 1, `fmul` 1 | `matmul_kernel_naive_epilogue_fn`, `group_norm_gpu_multi_block_norm`, `gemv_split_k_compute_fn`, `_moe_histogram_kernel`, `bitonic_global_step` |

No first gap is a `select`, a `ptr null` operand, a collective call, a lifetime marker, a
`griddepcontrol` call or a `vector.reduce.and`, and none is a refusal of the importer's static
check (`selectBad`, `extractBad`). The 3 rows where the mode applies are round 6's. As in round
6, "the walk mode applies" and "every block passes" are facts of the blocks, not theorems of the
kernel: no kept file of the round is proved. The corpus step was not run this round: tests/sweep/
keeps its 131 files.

## Next: the spec-free mode with warp shuffles (plan)

No theorem of this section exists; it is the plan for the files whose first gap is a warp
shuffle (round 4: 858 at `shfl.sync.idx`, 143 at `shfl.sync.bfly`; round 5: 283 files with
collective calls whose blocks all pass, every one with a loop; round 6: 339, 217 of them with the
CTA barrier, every one with a loop; round 7: 373, 235 of them with the CTA barrier, every one
with a loop).

What the kernel theorem asks. `Kernel.sound_of_warps` (MojoProof/Sym/KernelWarps.lean) gives
`Kernel.Sound`, which `Kernel.Safe.of_sound` makes `Kernel.Safe`, at each admitted choice and
oracle, from a family `P` of memory predicates indexed by the number of warps done (`P 0` of the
start's memory, `EndChecks` of every memory after the last warp: the race and `!invariant.load`
checks the loop-free mode evaluates) and, for each warp and every memory of `P i`, `WarpSegs` to
`P (i + 1)`. `WarpSegs` at one warp asks:

- per lane, `RunsVia`: the lane's run from the start's thread through its waits
  `(us j).getD i d`, each at `Piece.Wait.via fn (lbl i)`, to its end. The segment checker gives it
  in a block with collective calls (`Piece.throughTo`, then `RunsVia.of_fires`, a Boolean
  `Piece.fires` at the lane's entry valuation and its list of deliveries; `RunsVia.of_block` or
  `RunsVia.of_blocks` put it in the indexed form for one or two blocks of waits), and the block
  checker's paths and chains between such blocks (`RunsVia.of_steps`, `RunsVia.of_chain`,
  `RunsVia.of_ends`);
- per lane, `Piece.Wait.shflOk`, a Boolean of the lane's waits once the warp's offers `X` are
  known: its `i`-th wait is the shuffle of mode `mo i` at position `pos i`, with the full mask,
  its offer `X i j`, lane operand `ofs i` and clamp `cl i`, and its delivery is `Grid.fire`'s
  from the offers of the warp's lanes;
- the shuffle declarations keeping each delivery under their result attributes
  (`Program.shfl_nil` when `Program.shflNil`, a Boolean of the program; the corpus's shuffle
  declarations have no result attributes);
- the memories chained: lane `j`'s `i`-th wait is on `M i (j + 1)` and delivers `M (i + 1) j`,
  and phase `i + 1` starts on the memory phase `i`'s last lane leaves.

The warp-uniform reach check is in the second premise: `lbl`, `mo`, `pos`, `ofs` and `cl` are one
function of the phase for all the warp's lanes, and every lane has the `J` waits. So every lane
of a warp calls the same shuffles, in the same order, with the same lane operand and clamp; the
lanes' paths between two shuffles may differ (a loop with a lane-dependent trip count passes).
A kernel with a shuffle that some lanes of a warp branch around, or call with a lane-dependent
offset, fails it and is outside `Kernel.sound_of_warps`. The check is decided per warp at a
launch, as the admission is: each lane's walk gives its waits, and lane 0's give `lbl`, `mo`,
`pos`, `ofs` and `cl`, which the other lanes' must match. The deliveries are a computation across
the warp: lane `j`'s delivery at phase `i` is read from the other lanes' offers at phase `i`, each
of which depends on that lane's deliveries before it. So the evaluator runs phase by phase: every
lane to its `i`-th wait with the deliveries of the phases before, the offers `X i` collected, each
lane's delivery `shflVal` at `shflSource`'s lane. `warp_route` (MojoProof/Sym/WarpRoute.lean)
closes these premises from hand-stated lane facts at one warp (`warp78` and `warp43`,
MojoProofTest/GemvWarp.lean, gemv_kernel's seven shuffles at hand launches); the plan computes
them.

The smallest next theorem: `Kernel.safe_of_warps`, for every program, kernel that is the
module's `ptx_kernel` definition of its name, launch, arguments and memory whose pointer bytes are
known, `Kernel.Safe` at an admission `Kernel.admitsWarps` (the start succeeds; per warp, the
evaluator above gives waits, offers and memories that pass `Piece.Wait.shflOk` at every lane;
`Program.shflNil`; the race and `!invariant.load` checks of `Kernel.admits` on the final memory)
for the observation of the blocks, for a kernel with no barrier and no loop whose shuffles are
in one block, entered from the entry block by a path of the block checker and left by one to
the return. Proof: at each admitted choice and oracle, `P i` the memory after the warps before
`i` (as `Kernel.sound_of_chainsAt` has one by threads), each warp's `WarpSegs` from
`Piece.throughTo`, `RunsVia.of_fires`, `RunsVia.of_block`, the evaluated `shflOk` and
`Program.shfl_nil`, then `Kernel.sound_of_warps` and `Kernel.Safe.of_sound`. It covers every
launch the admission admits, each decided by evaluation, not a family of launches.

Which sweep files it reaches, by count: of the 40 files of the check above whose round 4 first
gap was a shuffle, 17 pass every block at the new step 2 (1 of the 20 at `shfl.sync.idx`, 16 of
the 20 at `shfl.sync.bfly`), and every one of them has a loop; so the smallest theorem reaches
none of the checked files, and none of the 1,001 is measured to be loop-free. The theorem after
it joins the walks (`Kernel.admitsWalk`): per lane, the walk's paths between the blocks with
shuffles (`RunsVia.of_chain`), the shape of gemv_kernel (two `shfl.sync.idx` in its entry block,
the loop at `%54`, five `shfl.sync.bfly` in `%78`) and of the 17. The 48 files at the CTA barrier
(16 of the check's 20 pass every block, each with a loop) need `Kernel.sound_of_phases` instead,
with each phase's lanes stopping at the barrier's wait. Round 5 gives the counts over all 1,001
files: 176 pass every block (59 of the 858 at `shfl.sync.idx`, 117 of the 143 at
`shfl.sync.bfly`), and 38 of the 48 at the CTA barrier; every one has a loop, as have the 69 new
files of the round that pass every block with collective calls, so the smallest theorem reaches
no file of round 5: the 283 need the walks, and those with the CTA barrier
`Kernel.sound_of_phases` too. Rounds 6 and 7 are the same: their 339 and 373 each have a loop.

## Calls of defined functions (plan)

No theorem of this section exists; it is the plan for the files whose first gap is a call of a
defined function: round 5's 830 files, each at `call void @max_gpu_primitives_grid_contr…()`,
whose callee (`define internal void …() #0`, the group `#0` with `noinline` and target attributes
only) is one block, `call void @llvm.nvvm.griddepcontrol.wait()` then `ret void`. The block
checker refuses the call: `SState.stmt`'s call cases are of declarations `P.intrinsics` names.

What the semantics does. `exec` of a call of a function with blocks evaluates the arguments,
gives them to `withAttrs` at the parameters' and the call site's attributes (fast-math flags, a
call-site attribute other than `noundef` and a `byval` parameter are unsupported) and returns
`.call g vs`. `step` then takes the entry block `g.blocks[0]?`, checks `g.check` and, when `g` is
`norecurse`, that no frame of the stack runs `g`, and pushes the callee's frame: the registers the
parameters' names to `vs`, no `fmul contract` operands, no `alloca` blocks, `dest` the call's
result register, `outer` the caller's blocks. Each statement of the callee is one step, and its
`ret` ends the callee's `alloca` blocks and sets the caller's result register to the value (by
`withAttrs` at `g.ret` and `g.retAttrs`), the caller's `pc` one past the call. So a call whose
callee's block has `L` statements is `L + 2` steps of the thread, not one.

What is to be proved, for which callees. One case of `SState.stmt`, for every program: a call,
with a result register or none, of a module function `g` with blocks, when these checks pass,
each decided when the caller's block is summarized:
- `g` has one block, so no branch and no `phi`; its terminator is `ret void`, or `ret` of a
  register its block sets to a node with no `fmul contract` operand terms (`SNode.factors`), so
  the caller's result register is a node of the table (`Rel.wf`, `Rel.prods`);
- its statements are in the block checker's fragment at the `alloca` flag off, with no call of a
  function with blocks (so no recursion and no deeper frame) and, in the first version, no node
  or effect that names a statement by block and position or reads the memory (no `load`, `store`,
  `getelementptr`, constant operand node (`SNode.constAt`, `SNode.globalAt`), `SNode.callAt`, or
  `icmp` or `ptrtoint` of pointers; item 2 below), so its summary has no effect;
- the call has no fast-math flags and no call-site attributes, and `g` no parameter or result
  attributes, so `withAttrs` gives back its value; `g.check P.module` passes;
- `g` is not the caller, the caller's effects before the call make no `alloca` block, and every
  register the callee's block reads is a parameter or set before it in the block.

The callee's block is summarized by `SState.stmt` itself, from a state with the caller's table and
the registers the parameters' names to the arguments' entries (`SState.op`), no effect and no
obligation, at the step offsets `n + 1` to `n + L`; then the caller's registers are back, the
result register set to the `ret` operand's entry, the callee's obligations appended to the
caller's, and the next statement is at offset `n + L + 2`.

The caller's prefix is frozen. A valuation names its function (`Valuation.fn`), and an effect or a
node that names a statement by block and position looks the statement up there
(`Valuation.stmt`): `SEff.apply` of a `load`, `store` or `alloca` effect and the nodes
`SNode.constAt`, `SNode.globalAt`, `SNode.gep` and `SNode.callAt`. A relation of the callee's frame
at `{ V with fn := g }` that kept the caller's effects (`Rel.mem`: `SEff.run` of them is the
frame's memory) would replay a caller's `store` before a call of a pure `ret void` helper at the
callee's statement of that block and position. So the callee's relation is at the valuation
`{ V with fn := g, mem := mi }`, `mi` the memory the caller's effects made (the caller's `Rel.mem`),
with the callee's state's effects empty: the caller's effects are evaluated once, before the
call, and not replayed. The caller's nodes are not evaluated again either: the relation takes
their values `vs` as given (`Rel V vs …`), evaluated at `V`. The other choice, qualifying every
statement reference by its function (a function name in each of the constructors above and in
`Valuation.stmt`), changes every constructor and proof that names a statement, for callees that,
in the first version, name none; it is for the version with callees' `load`s and `store`s. The
`grid_controls` callee is the instance with no parameter, `L = 1`, a statement of no node and no
effect (grid dependency control) and `ret void`: no name is tested.

How the frame stack enters the soundness proof. `SState.stmt_sound` is of one `exec` step, and
`SState.run_ptrs` of one thread step per statement, in a relation `Rel V vs f σ fi mi` whose
frame runs the valuation's function `V.fn` and reads an unset register at `V.regs`. The plan:
1. **Step counts.** `SState.run` already gives `SState.stmt` a statement's position and its step
   offset apart (`p0 + n` and `n`); it advances the offset by the statement's steps (`1`, or
   `L + 2` in the new case), and `Summary` gets its steps beside `len`, its statements: `Steps` in
   `SState.run_ptrs`, `EndsWith`, `EndsAt` and the walks' chains count steps, the frame's
   position counts statements.
2. **The callee's relation.** `Rel` gets the entry registers and `fmul contract` operands as
   parameters (`V.regs` and `V.prods` for the caller, as now; none for the callee's frame), at
   the valuation `{ V with fn := g, mem := mi }` (the frozen prefix above), with the callee's
   state's effects empty, so its `Rel.mem` is `SEff.run` of no effect, `mi`, and its `Rel.trace`
   holds of `mi` itself; the callee's state reads only the registers it has (`SState.op` of an
   unset register `none`, by a flag of the state as `alloca` is one). The first version's nodes
   evaluate alike at `V` and there, since they name no statement and read no memory (a lemma of
   `SVal.eval` at two valuations with the same context, step count, entry registers and
   operands); a node that names a statement (`SNode.callAt lbl pc …`) needs its function in its
   statement reference, the other choice above.
3. **`SState.callDef_sound`.** From `Rel` before the call: `exec` gives `.call g vs`, `vs` the
   arguments' values; `step` pushes the callee's frame, which the callee's relation describes;
   `SState.run_ptrs`, general in the frames below (here the caller's and `rest`), runs the `L`
   statements at the frozen valuation; the `ret` step ends no block and sets the caller's result
   register. Back at `V`: the caller's effects are unchanged (the callee's summary has none), so
   the caller's `Rel.mem` and `Rel.allocas` carry over; the callee's nodes, appended to the
   table, have the values at `V` they have at the frozen valuation (item 2's lemma); its
   obligations, which name its nodes only, hold at `V` as there. Conclusion: `Steps` from
   `⟨fi :: rest, k⟩` to `⟨fi' :: rest, k + L + 2⟩` with `Rel` at `V` after the call, which
   `SState.run_ptrs` uses for the new case where it uses `SState.stmt_sound` now.
4. **The stack premise.** `step`'s `norecurse` test reads the whole stack, which a summary does
   not see: `SState.run_ptrs` gets the premise that no frame of `rest` runs a function the
   summary calls. The mode's theorems use it at the kernel's frame, where `rest = []`
   (`Grid.start` gives each thread one frame). The frozen prefix does not change this item: the
   test reads frames' functions, not the valuation.

## `ptrtoint` constant expressions of globals (plan)

No theorem of this section exists either. Round 5's 458 files whose first gap is `sub` (154 in a
block, 304 in a segment between collective calls) are all at one form, `sub i64 %x, ptrtoint (ptr
addrspace(3) @extern_ptr_syml… to i64)`, of an `external` shared global `[0 x T]`. The semantics'
value of the operand (`evalV` of the cast constant expression, then `castV`'s `ptrtoint`) is the
address `Mem.addr` of the global's pointer in the scope's memory: its block's address in its space
(or its generic address in space 0), plus the offset, wrapped to the result's width. The block
checker's operand evaluation `SState.op` takes registers, integer constants and float constants;
other constants are nodes named by statement and operand (`SNode.constAt`, `SNode.globalAt`),
which only the cases of `insertvalue`, `insertelement`, `getelementptr`, `load` and `store` make.
The plan is one case of `SState.op`, for every instruction: at `.int w`, the cast constant
expression `ptrtoint` of a global `@g` written at `ptr addrspace(a)` is a new term of `SVal`, the
address of global `g` in space `a` at width `w`, evaluated as the semantics evaluates the
expression but at the entry memory `V.mem`. Its soundness is a new case of `SState.op_eval`, whose
scope premise is too weak for it: `hs : s.regs = fi.regs` says only that the scope `s` has the
frame's registers, so `s.globals` may have no `@g` (`evalV` of `.glob g` is then unsupported)
or another pointer, and `s.mem` may be any memory. The new case needs the scope to be the one
`exec` runs the statement in, `V.ctx.scope mi fi k` (Ctx.scope, MojoProof/Sem/Thread.lean): its
globals the context's, `s.globals = V.ctx.globals`, and its memory the one the state's effects
make, `s.mem = mi`, which `Rel.mem` relates to the entry memory (`SEff.run V vs σ.effs = .ok mi`).
As the statement changes, the theorem is a new one, `SState.op_evalAt` with the premise
`hs : s = V.ctx.scope mi fi k`, and `SState.op_eval` stays as its corollary for the operands
that are not the new term. The premise holds by `rfl` where `SState.stmt_sound` uses
`SState.op_eval` now: each of its cases applies an `exec_…` lemma at the scope
`V.ctx.scope mi fi (V.k + n)`. At a kernel's start it holds by `Rel.startAt`
(MojoProof/Sym/Block.lean), whose relation is at `Valuation.entry c k m f` with `mi = m`: the
valuation's context is `c`, the context `Grid.start` makes (its `globals` the start's shared
tables), and its memory `m` is the frame's memory, so `V.ctx.globals = c.globals` and
`V.mem = mi` there. The term's value at `V.mem` is then its value at `mi` because every effect
the summary runs keeps the address, space and generic address of each block of the entry memory
(a `store` writes bytes, an `alloca` adds a block at a number not in use, a lifetime marker sets
the live flag), a lemma of `SEff.run` with no `alloca` premise; no premise that `@g` has a block
is needed, since the case assumes the term evaluates at `V.mem`, which needs the block there.
The term names no node, so the facts on the table (`SVal.eval_append`, `SState.op_wf`) hold of it
as of a constant. It is a new address term, so it waits for its own change.

## Files

- MojoProof/Kernels/Safe.lean: `Kernel.Safe`, `Kernel.Safe.of_sound`.
- MojoProof/Kernels/SafeCmd.lean: `Kernel.admits`, `Kernel.Admits`, `Kernel.safe_of_admits`,
  `Kernel.admitsWalk`, `Kernel.safe_of_walks`, `Kernel.Safe.narrow`, `Kernel.firstFail`,
  `Kernel.walkFail` and `mojo_safe`.
- MojoProof/Sym/Walk.lean: `coversTable`, `walkAt`, `walk`, `walk_covers`, `Kernel.walks`,
  `Kernel.walks_covers`.
- MojoProof/Kernels/Apart.lean: `Kernel.Apart`, `Kernel.apartBelow`, `Kernel.apartFail`,
  `Kernel.SepChoice`, `Launch.valid`, `Launch.Valid.of_valid`, `Kernel.admitsApart`,
  `Kernel.sound_apart`, `Kernel.obs_apart`, `Kernel.apart_of_obs`, `Kernel.apartWhy`.
- MojoProofTest/SafeVadd.lean: `vadd_safe`, `vadd_safe23`, `vadd_safe_obs23` (in the witness
  form, no witness: no check).
- MojoProofTest/SweepSafe.lean: the spec-free mode's tests and their refused twins.
- MojoProof/Sym/Segment.lean: `pieceStops`, the stops of the attempt's step 2;
  MojoProofTest/SymStops.lean: its value at gemv_kernel and gevm_kernel.
- MojoProof/Sym/ArgsOnly.lean: `Intrinsic.argsOnly`, `intrinsic_argsOnly`, `Value.closedLit`;
  MojoProofTest/SymPure.lean: the block checker at `reduce.and`, `extract` and `stepvector`;
  MojoProofTest/SymGriddep.lean: at grid dependency control, `sm_90a` and `sm_80`.
- MojoProofTest/SymTyped.lean: the block checker at `select` of floats and of pointers, `minmax`
  of vectors and of a constant, `extract` at an index that is not a multiple of the result's
  length (which `Func.check` refuses), `stepvector` of `i1` and `i8`, and a lifetime marker's
  operand at a type other than `ptr`.
- MojoProofTest/SymStatic.lean: the importer's static check of `select` (flags, condition and
  arm types) and of `llvm.vector.extract` (the index, with and without `immarg`), `select` of the
  pointer constant `null`, and lifetime markers on `poison`.
- MojoProofTest/SymLifetime.lean: the block checker's lifetime markers (`SEff.live`) at the
  `alloca` flag on: a block whose obligations hold at a launch, a marker on a `getelementptr`
  (refused by the importer's `Func.check`), and accesses outside the lifetime (faults of the
  obligations).
- MojoProofTest/NaiveWalk.lean: the mode by walks at the naive matmul, with its twins;
  MojoProofTest/NaiveWalkSep.lean: `naive_sep`; MojoProofTest/NaiveWalk2.lean: the mode by walks
  at six threads in bounds on inputs of 1,536 and 2,304 cells.
- scripts/safe_sweep.py: the sweep (`--self-test`).
- scripts/L3Programs.lean: roadmap/llvm-ir/kinds.tsv and the witness rule (`--self-test`).
- scripts/SafeSweep.lean: the attempt (`--self-test`).
- roadmap/kernels/sweep.tsv: the sweep's table.
- tests/sweep/: the sweep's corpus, with its manifest and notice.
