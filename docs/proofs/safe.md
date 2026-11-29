# The spec-free kernel theorem (`Kernel.Safe`) and the sweep of Modular's GPU tests

Lean: MojoProof/Kernels/Safe.lean (`MojoProof.Sem.Kernel.Safe`, `Kernel.Safe.of_sound`); the
instance at `vector_addition` in MojoProofTest/SafeVadd.lean; the spec-free mode in
MojoProof/Kernels/SafeCmd.lean (`Kernel.safe_of_admits`, `mojo_safe`), its address check
in MojoProof/Kernels/Apart.lean (`Kernel.Apart`, `Kernel.sound_apart`), tested in
MojoProofTest/SweepSafe.lean. Scripts: scripts/safe_sweep.py (the
sweep's order, compile, keep, corpus and table steps), scripts/SafeSweep.lean (its attempt),
scripts/L3Programs.lean (the kinds table roadmap/llvm-ir/kinds.tsv). Table:
roadmap/kernels/sweep.tsv. Corpus: tests/sweep/.

**Scope.** `Kernel.Safe` is defined for every program, kernel, launch, arguments, memory,
admission and observation; `Kernel.Safe.of_sound` is proved for all of them and every relation.
The theorems of MojoProofTest/SafeVadd.lean are about `vector_addition` (tests/corpus/vadd/)
only. `Kernel.safe_of_admits` is proved for every program, kernel, list of paths that
`coversEntry` accepts, launch, arguments and memory; the theorems `mojo_safe` adds are about the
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
  `Kernel.Safe P fn L args m (Kernel.Admits P fn L args m paths) (fun m => some m.blocks)`, at
  the kernel's paths `paths`. It is one application of the library theorem
  `MojoProof.Sem.Kernel.safe_of_admits`, proved once for every program, kernel and list of
  paths that `coversEntry` accepts, at the `covers` theorem of the kernel.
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
  closed launch, and `Kernel.Sound.exists_obs` at `n.apart`). The choice `ch` is the witness's;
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
  the first two blocks that are
  not apart (an overlap one thread can access, two window bases of one space, or a window's range
  over another window's or over a generic or global block), and adds nothing either.
- **What it does not cover.** A kernel with a loop: `mojo_kernel` stops at the loop's block, the
  obligation left being its invariant. A block outside the checker's fragment with both flags
  off (a warp shuffle, a barrier, `fcmp`, `lifetime.start`, `fmul contract`, `alloca`):
  `Kernel.safe_of_admits` is at `coversEntry`, and `MojoProof.Sym.Kernel.sound_eval`, which it
  applies, is at the flags off. A family of launches (every count `n`): the admission is not
  reduced to a formula of `n`; each instance is decided, at one choice and one oracle. And
  `n.safe` alone does not show its admission is satisfiable, nor that an admitted choice passes
  the address check: that is `n.obs`, at one launch and one choice.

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
`align 0`, like an absent alignment, is the type's ABI alignment, as LangRef ("Global Variables",
"alloca") lets the target choose. `Layout.align` is at least 1 by its definition (every case is a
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

roadmap/llvm-ir/kinds.tsv: the header `theorem\tprogram\tentry\tkind`, then one row per
soundness term of each theorem of roadmap/llvm-ir/programs.tsv (`MojoProof.Sem.Kernel.Sound`,
`Kernel.Safe`, or `GPUProof.Kernel.Sound` at `MojoProof.Sem.sig`; each conjunct of a conjunction
its own row), at the term's program and entry as programs.tsv writes them (the entry `-` for a
term bound to no file), sorted. Each test reads the term up to unfolding at one transparency, the
default one (through definitions and abbreviations):

- `safe` when the term's relation applied to a variable reduces to `True` (so `fun _ => True`,
  `Kernel.Safe`'s, and a definition that unfolds to it) or is the address check `Kernel.Apart w`
  at the program's pointer widths (`n.apart`, and a definition that unfolds to it: a property of
  the addresses, not of the output's values); `unclassified` for the check at other widths;
- `summary` when the relation is, up to eta, a variable the theorem quantifies (`mojo_kernel`'s
  `n.sound_of`);
- `correct` only by a positive rule: the observation depends on the memory (it reads the run's
  result) and the relation **determines** the observed value `y` from the inputs. The forms that
  count: a conjunction of equations `y = t`, `t = y` or `∀ i, y i = t i` (`=`, `NaNEq` or
  `FinEq`), `t` not mentioning `y` and the side with `y` keeping it after unfolding; under `∀`s
  over data whose type has a closed inhabitant, premises of two forms only, a binding `e = some x`
  (or `e = x`) and a guard `i ≠ c`; and an `∃` only when one of its conjuncts is `z = t` (`t` not
  mentioning `y`), which is substituted. At least one equation must be under no guard and no
  binding of a variable of the relation, and each guard's `c` must be an index such an equation
  fixes (`y c = t`), so a guard leaves no index free: `Elem.Out`'s frame alone (`b ≠ out → m.blocks
  b = some x → B b = some x`, nothing about block `out`) and `∀ i, i ≠ 0 → y i = 0` are
  `unclassified`, `y 0 = 1 ∧ ∀ i, i ≠ 0 → y i = 0` is `correct`. `Elem.Out` counts (its output
  block `B out = some (Elem.put …)` under the binding `m.blocks out = some x`, every other block
  `B b = some x`), and
  so does FloatLib's rounding `Model.toReal o = Model.roundAt fmt r` (an equation of `o`'s real
  value). A binding whose `e` reads no variable of the relation is an **input premise**: when the
  statement's own memory does not decide it `some` for every value of the statement's variables
  (`e.isSome` unfolds to `true`, or `e` is closed and `e.isSome = true` is decided), the term is
  `correct` only at a witness of the theorem at the row's program and entry whose run decides
  every input premise `some` so, and `unclassified` without one. So `Kernels.vadd.correct`,
  `vmul.correct` and `vsub.correct` (every memory) are `correct` at their witnesses,
  `NaiveKernel.correct` and `NaiveOff.correct` (every memory meeting the matmul precondition) at
  `NaiveStart.obs12` and `obsOff12` (whose memory `mem12 A B` has its blocks 1 to 3 for every `A`
  and `B`), and `correct23`, SkelVadd's `elem_vadd` (closed memories), `NaiveKernel.sound12` and
  `NaiveStart.soundOff12` (at `mem12 A B`) by themselves;
- everything else `unclassified`: an implication whose premise is of another form (`False → y =
  0`), an `∃` with no substitutable witness (`∃ z, y = z ∧ z = z`), an equation that holds of every
  value (`y = y`, `fun _ => 1 = 1`), one under a binder of no inhabitant (`∀ _ : Empty, y = 0`), an
  observation that ignores the memory, and a bound: gemv's and gevm's `Tile.Loads` (`∃ W, (∀ i, f
  i = ok (ofFloat (W i))) ∧ Q W`, `Q` a rounding bound, no substitutable `W`), and `Elem.Out` at a
  memory no witness decides: the f16 and bf16 `vector_addition`s', `vadd_min`'s and the others',
  and the naive matmul's `NaiveOff.correct_unfused` and `NaiveSound`'s, which have no witness.

A theorem with no soundness term has one row `-`, `-`, `safe`. Each conjunct has its own kind at
its own entry, and every reader joins the table on the theorem, the program and the entry: a
theorem with a `safe` conjunct at one kernel of a file and a `correct` one at another is `safe` at
the first only and `correct` at the second only. The sweep's theorem column (scripts/safe_sweep.py)
reads it so; scripts/kernel_universe.py reads it for the coverage page (the functions with a
`correct` theorem are those it calls proved, `kind='safe'` those with a spec-free one). A theorem a
current table does not list counts for no kind; with no table, every theorem counts as `correct`.

## The levels' chain

roadmap/llvm-ir/evidence.tsv credits a level (`L3:eq`, `L4:round`, …) to a theorem `t` only at a
witness with the address check that applies `t` at its run, fully applied, and only from an atom
whose output and reference are bound to that run (scripts/L3Programs.lean, `levelCredits`):

- **The interface.** The IR's parameters carry no direction, so the chain is told each kernel's
  interface (`ifaces`): for a file digest and entry, the output tensor's parameter, the input
  tensors' parameters in operand order and the float type, read off the Mojo source
  (`vector_addition`, `vector_multiply` and `vector_subtraction`: inputs `lhs`, `rhs` at
  parameters 0 and 1, output `out` at parameter 2, `float32`). It binds them at the run's
  arguments (`bindAt?`: each a pointer, or a tensor struct whose first field is one, at offset 0
  of a numeral block). A run of a kernel whose interface is not told gets no level (fail closed).
- **The output.** The atom's observed value must be read from the run's final blocks
  (`Elem.word l ft out cell y k`) at the output parameter's block, at the interface's float type
  and at the cell `l.stored (.fp ft) * k` of element `k` (the contiguous row-major layout from
  offset 0), from a block that is live and holds the read's bytes. A read of an input's block, of
  another block holding the expected bytes (a no-op kernel at a memory with an extra block) or at
  another offset is no output.
- **The reference.** The atom's reference must be the operation applied to the inputs at the
  launch's start: its leaf tensors are as many as the interface's inputs, each read at element
  `k`, and the `j`-th holds there what the `j`-th input's block of the run's start memory holds
  (`Elem.word l ft in_j cell m.blocks k = some (x_j i)`, decided). A reference to no input's
  tensors (`y + y` where the inputs are `x` and `y`), the inputs swapped or another element gives
  no token.

`vadd_real`, `vmul_real` and `vsub_real` keep `L3:eq L4:round` at their witnesses
`ElemSep.vadd_sep`, `vmul_sep` and `vsub_sep`; every other row has no level.

## The sweep

One round compiles the test files, keeps the per-kernel files of the functions of
roadmap/kernels/universe.tsv, and tries the spec-free theorem at each.

1. **Order** (`safe_sweep.py order`): the `.mojo` files under the two directories, the files that
   launch a universe function by name in an `enqueue_function[...]` first (not a function the
   file defines itself), the smaller files first within each group. The target is read from the
   path: an AMD or Apple test is not compiled; Blackwell (`sm_100a`), Hopper, its TMA and clusters,
   and the multistage GEMM (`sm_90a`); `sm_80` otherwise.
2. **Compile** (`safe_sweep.py compile`): one file at a time with tools/mojoc.sh (the
   per-kernel `.nvptx.ll` files of the corpus's form), until the round's budget is spent; before
   each, the available memory and the box's load are read and recorded, and the compile waits
   while either is out of bounds. Each row of the state's compile.tsv records the exit, the
   seconds, the peak resident set and the emitted kernels; the step resumes where it stopped.
3. **Keep** (`safe_sweep.py keep`): each emitted per-kernel file whose one `ptx_kernel` is a
   specialization of a universe function (its name is the function's name or starts with it and
   `_`, the longest such name) that the test file does not define itself, one file per sha256.
   The attempt runs at every kept file. Of them, the smallest for each (function, test file)
   pair goes to the corpus (`safe_sweep.py corpus`, by `corpus.py add --root tests/sweep`): the
   directory tests/sweep/, with a manifest of its own (tests/sweep/MANIFEST.tsv, checked by
   `corpus.py check --root tests/sweep`), so that the gate's `#mojo_corpus`, which reads
   tests/corpus/MANIFEST.tsv, does not read them.
4. **Attempt** (scripts/SafeSweep.lean, `lake env lean --run scripts/SafeSweep.lean <state>
   <files> <revision>`): each kept file is imported as `mojo_import` imports it (the parser, then
   the module's checks at the file's SHA-256), and its kernel is run, block by block, by the block
   checker with no specification (`MojoProof.Sym.summarizeAt`), and the branches between the
   blocks' summaries are searched for a loop. The steps stop at the first that fails, and the
   reason says which: `importer refusal` (the importer's message), `automation failure` with
   `outside the fragment: <opcode>` (the block and the statement the checker refuses), `a loop at
   block <label>` (the spec-free mode has no loop invariant), or, from round 2, the spec-free
   mode's own steps as `mojo_safe` runs them (`mode`: the parameter clauses from the function,
   the summaries with both flags off, the paths, and `coversEntry` on them, evaluated), with
   reason `the mode: <the step that fails>` or `the mode applies`: then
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
   supplied when it is of kind `safe` in roadmap/llvm-ir/kinds.tsv at that program and entry, its
   programs.tsv row has the row's sha256 and the row's kernel as entry, and witnesses.tsv has a
   witness of it with the check (`apart`) that observes a run of that row's program at that entry
   (the table's `program` and `entry` columns); so a theorem about two kernels of one file whose
   witness runs one, or that is `safe` at one and `correct` at the other, is supplied at that
   kernel's row only. The elaborated environment's tables are read, never a module's text, so a
   `mojo_safe` in a comment supplies nothing. The outcome and the theorem are two columns and
   neither overrides the other: a file whose attempt fails and that has a supplied theorem is
   reported as both. The header names the tree the table was written at and says what its rows
   count: the rows; the kept files' rows (one per kept file and kernel), those attempted at the
   current checker revision by outcome, with the trees runs.tsv records for the attempt step at
   that revision (`a tree runs.tsv does not record` for a state with no such row), and those not
   attempted at it; the rows of no kept file, by outcome; and the kept files' rows the `theorem`
   column annotates, by outcome, each also counted at its outcome (an annotation, not an outcome).
   A test file that launches a function and was not compiled this round, or built and
   emitted no specialization of it at its target (`not compiled`), or failed to compile (`the file
   does not build`, with the compiler's first error line), and a function that no listed file
   launches by name (`no test launches it`), get a row too. A function is keyed by its source path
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

Round 2's attempt step was run five times more, each because the checker revision changed (no
file was compiled again, and every row was attempted again, none reused): at `09f3ab5a772ffdfd`,
with the digest taken before reuse and the attempt in workers, at `e360bb1d47deda4a`, with the
spec-free mode's first address check (MojoProof/Kernels/Apart.lean, imported by SafeCmd.lean), at
`fd46ca2ac98015a3`, the tree with the importer's struct `getelementptr` checks, `byval` refusal
and dead loads (MojoProof/LLVM/Syntax.lean, MojoProof/Sem/Thread.lean) merged in, at
`75bbf84839dcacf9`, with each file's bytes read once and attempted at the kept kernel
(scripts/SafeSweep.lean, the attempts keyed by digest, kernel and revision) and the address check
that refuses a block of bytes at the generic address 0 and counts a block of no bytes as one byte
at its address (MojoProof/Kernels/Apart.lean), and at `d70913015c12b21f`, a tree with the changes
of the checker's modules named below merged in and two theorems added to
MojoProof/Kernels/Apart.lean (`Kernel.Apart.of_key` and `Sym.Elem.apart`, no change to the
check).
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

At each, every attempt's outcome and reason are the earlier revision's; the table was written
again from them (`safe_sweep.py table`), with the theorem column read from roadmap/llvm-ir/: at
the second to the fifth, the two `bitonic_global_step` rows name `bitonicT.apart` and
`bitonicF.apart`, whose witnesses have the check, and no row names a `safe_at` theorem, which no
witness applies.

**What the archived table counts.** roadmap/kernels/sweep.tsv, as written at the fifth revision,
has 1,266 rows: 820 rows of kept files, each an attempt at checker revision `d70913015c12b21f`
(28 `importer refusal`, 792 `automation failure`, 0 `counterexample`, 0 `proved`), and 446 rows
of no kept file (39 `not compiled`, 14 `the file does not build`, 393 `no test launches it`).
The two supplied theorems annotate two of the 792 `automation failure` rows; they are not two
more outcomes. The attempt step and the table both ran at the tree
3d77a60a4b78f2a0dc2d3a1857c996b1d62a57ee (the attempt step printed `820 attempts in 6 workers,
609 s` at that tree and revision; the table's header names the tree). At the fourth revision the
same counts were of the tree d58f4a79b039ef151bd51f00e27947dce7bd932b, before the modules the
checker revision digests changed (`Layout.encode`'s refusal of a whole poison value, the all-zero
`getelementptr` and its lossy index, `Func.check` by `Module.defines`, the refusal of a branch to
the entry block); at the fifth they are of the checker with those changes. A later tree whose
checker modules change is a new revision, at which every row is attempted again.

## The next reason: loops, by walks (plan)

Of the reasons after the mode, the loop is the one the mode reaches first: a file whose blocks
the checker summarizes stops at step 3 (`a loop at block %<label>`) before the mode runs, while a
warp shuffle or a barrier stops it at step 2, in the block checker, a change of the checker and
not of the mode. The loop needs no invariant in the spec-free mode, because the admission is decided
by evaluation at each launch: each thread's path through the loop can be computed there instead of
enumerated once for the kernel. The plan, for every program, kernel, launch, arguments and memory:

1. **The table** (one per kernel, decided once): `MojoProof.Sym.coversTable P fn sums`, with
   `sums : Array Summary` (`sums[i]` the summary of `fn.blocks[i]`), holds when `phiCount fn` is
   0 at the first block's label, and for every `i` with `l := fn.blocks[i].label`,
   `coversAt false P fn l (phiCount fn l) (fun σ tm => σ.exitAt fn l tm) sums[i].obls sums[i]`.
   These are the summaries `mojo_kernel` already computes (`summarizeAt false … (phiCount fn l)
   …`); no path is enumerated, so a back edge is no error.
2. **The walk** (per thread, evaluated): `MojoProof.Sym.walk fn sums V fuel :
   Option (List (Nat × List Cond × Summary))` follows the table from the first block at `V`: at
   label `l` with `S` the summary of `l`'s block, it ends with `[(l, S.obls, S)]` when
   `S.exit = .ret`; otherwise it goes to `l' := S.exit.dest V (vals V S.nodes)` at
   `V.intoWith false l S` when `S.exit.pc fn l' = phiCount fn l'`, with one unit of fuel less, and
   is `none` when the exit has no target, the positions differ, or the fuel is spent.
3. **The lemma** (no change to the checker): for every program, kernel, table, valuation, fuel
   and path,

   ```lean
   theorem walk_covers (ht : coversTable P fn sums = true)
       (hw : walk fn sums V fuel = some ps) :
       ps.head?.map (·.1) = fn.blocks[0]?.map (·.label) ∧
         coversPathAt false false P fn 0 ps = true
   ```

   by induction on the fuel, each block accepted at `SState.exitAt` (the first case of
   `coversPathAt`'s inner block), at the position its edge enters it.
4. **The admission and the theorem.** `Kernel.admitsWalk P fn L args m sums fuel ch ω` is
   `Kernel.admits` (MojoProof/Kernels/SafeCmd.lean) at the paths `Kernel.walks g c sums fuel`:
   thread `k`'s walk from its entry valuation on the memory `Kernel.mems` gives at the walks of
   the threads before it. `Kernel.safe_of_walks (ht : coversTable P fn sums = true) (fuel L args
   m) (hm : m.BytesIn m.Known)` is `Kernel.Safe` at the admission `Kernel.admitsWalk … = true`,
   for the observation of the blocks: at each admitted choice and oracle, `Kernel.sound_eval`
   at the paths `ws := Kernel.walks g c sums fuel`, whose `coversEntry` is `walk_covers` at each
   element of `ws` (they are the `some`s of `walk`). `Kernel.check` then decides each thread
   against `ws`, so the walks need not be the paths the threads follow: they are candidates the
   check accepts or not.
5. **The command**: `mojo_safe` with no `covers` (the kernel has a loop) adds `n.table`
   (`coversTable … = true`, by `decide +kernel`) and `n.safe`, `Kernel.safe_of_walks` at it, and
   at a launch `n.safe_at`, `n.apart` and `n.obs` as now. The fuel is the command's argument (the
   trip counts of the launch bound it: the naive matmul at size `K` needs about `3 K + 4` blocks).
6. **The address check**: `Kernel.sound_apart` at the walks' paths unchanged, since
   `Kernel.mems_shape` asks only that no summary has an `alloca`'s effect, which a loop's blocks
   keep or not as the loop-free ones do; a loop with an `alloca` in its body needs the step's
   shape lemma and the `alloca` premises of the universal theorem's plan (one block per
   iteration, a slot per step).
7. **Round 3 of the sweep**: the attempt with the walks (SafeSweep.lean's mode step evaluating
   `coversTable` where it now evaluates `coversEntry`, a new checker revision, so every file is
   attempted again), at the 113 files of `a loop at block`; the outcome stays `automation
   failure` with reason `the mode applies` at a file whose table holds, since the attempt chooses
   no launch, and a test module supplies the theorem at one launch as for the bitonic step.

**Where it stops.** The first measurement, made on the kept files at revision `e360bb1d47deda4a`:
each of the 113 files of `a loop at block` has `fmul contract` and `fadd contract` and none has an
`alloca`. The mode is at `fmul contract` off (`Kernel.sound_eval` is at `coversEntry`, the path
checker without `contract`), and the block checker with the flag off refuses `fmul contract`, as at
the naive matmul's latch `%52`, statement 12 (MojoProofTest/SymNaive.lean, `naive_refusals`). So
every loop file stops before the walk matters, at the obligation `Kernel.sound_eval` with
`fmul contract` on: `Kernel.sound_of_paths` at `coversEntryWith true`, with `Ret.check` at
`WalkWith true` and `Kernel.mems` at `Valuation.intoWith true` (MojoProof/Sym/Kernel.lean, a change
of the checker's library, not of the mode). With it, steps 1 to 5 are at `contract` on (`walk` at
`summarizeAt false … true`, `walk_covers` at `coversPathAt false true`). No part of the walk is in
the library yet, and round 3 was not run: with the walk at `contract` off, the mode would refuse
every loop file at its first `fmul contract`.

What it covers: every launch, arguments and memory of the admission, as now; a loop of any trip
count, the count being evaluated at each launch, not stated of the launch's sizes. What it does
not: a family of launches by one formula (the same as the loop-free mode), and a loop whose
blocks are outside the fragment with both flags off. The naive matmul files (113 at `a loop at
block`, the `matmul_kernel_naive` family, `conv2d_gpu_naive_nhwc_rscf`,
`naive_batched_matmul_kernel`) are the first candidates; whether their blocks are in the fragment
with both flags off is the first measurement (the sweep's step 2 is with both flags on).

## Files

- MojoProof/Kernels/Safe.lean: `Kernel.Safe`, `Kernel.Safe.of_sound`.
- MojoProof/Kernels/SafeCmd.lean: `Kernel.admits`, `Kernel.Admits`, `Kernel.safe_of_admits`,
  `Kernel.Safe.narrow`, `Kernel.firstFail` and `mojo_safe`.
- MojoProof/Kernels/Apart.lean: `Kernel.Apart`, `Kernel.apartBelow`, `Kernel.apartFail`,
  `Kernel.SepChoice`, `Launch.valid`, `Launch.Valid.of_valid`, `Kernel.admitsApart`,
  `Kernel.sound_apart`, `Kernel.obs_apart`, `Kernel.apart_of_obs`, `Kernel.apartWhy`.
- MojoProofTest/SafeVadd.lean: `vadd_safe`, `vadd_safe23`, `vadd_safe_obs23` (in the witness
  form, no witness: no check).
- MojoProofTest/SweepSafe.lean: the spec-free mode's tests and their refused twins.
- scripts/safe_sweep.py: the sweep (`--self-test`).
- scripts/L3Programs.lean: roadmap/llvm-ir/kinds.tsv and the witness rule (`--self-test`).
- scripts/SafeSweep.lean: the attempt (`--self-test`).
- roadmap/kernels/sweep.tsv: the sweep's table.
- tests/sweep/: the sweep's corpus, with its manifest and notice.
