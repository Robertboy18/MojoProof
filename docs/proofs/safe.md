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
launch, one address choice and one oracle only (on the footprint's route, `n.safe_at` and the family
`n.fam`, at every launch and caller of the footprint, and no `n.apart` or `n.obs`). `Kernel.Apart`
and `Kernel.sound_apart` are for every program, kernel, launch, arguments and memory with no block
from its `next` on; no theorem says that some choice passes the address check at every launch
(below, under The address check: the plan).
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
conversion (one `MojoProof.Core.Kernel.Sound` premise at the same program, function, launch,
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
  leave has no data race (the core's `MojoProof.Core.racy` at `MojoProof.Sem.sig` is false) and keeps
  the promise of `!invariant.load` (`MojoProof.Core.kept`). The first part is the conjunction of the
  block summaries' obligations over the threads, each at its own entry valuation; race freedom
  adds a condition on pairs of threads that no per-thread obligation states: no two threads'
  accesses to one cell, one a write, in the trace of that serial run. It is not a symbolic
  footprint: the conditions are evaluated at a concrete valuation, not stated of the launch's
  sizes.
- **The observation** is the blocks (`fun m => some m.blocks`), so `determinate` says two runs
  from one start grid that both end leave the same memory contents (that each run ends is
  `terminates`).
- **At one launch.** `mojo_safe n := P fn at L args m ch ω hm hf` (`hm : m.BytesIn m.Known`, `hf :
  m.FreeAbove`), with no `walk` and no `contract`, first evaluates `Kernel.footRoute`
  (MojoProof/Kernels/FootDec.lean: `Kernel.footOf` gives a footprint, `Kernel.progOk`, the
  footprint's launch test, `Kernel.Foot.pre?` and the shared memory's placement). When it passes,
  the command elaborates `hm` (the route's theorems do not use it), refusing a term
  that leaves a hole or holds a placeholder for a missing proof (`Expr.hasSorry`), and adds `n.foot`, its `footOf`
  equation `n.foot_eq` and the family `n.fam` by `mojo_foot`'s code (MojoProof/Kernels/FootCmd.lean,
  `elabFam`: `Kernel.safe_of_foot_ok`, `Kernel.Safe` at every launch of the footprint's launch test,
  every arguments and memory of `Kernel.Foot.Pre` and every admission, with `sharedFits` a premise
  unless `rfl` proves it at every launch), or aliases of earlier ones, and `n.safe_at` as its
  instance (`Kernel.Foot.pre?_sound`); it runs no thread, but scans each read
  extent (`Mem.dataBytes?`): 6.5, 27.0 and 107.7 s at buffers of 8,192, 16,384 and 32,768
  floats. `mojo_foot n := P fn` adds the family alone, as `n`, and `n.wit`, its premises at a
  launch, arguments and memory it finds, refusing with a reason when it finds none or
  `Kernel.footOf`, `Kernel.byvalOne` or `Kernel.progOk` refuses. Otherwise it evaluates
  `Kernel.firstFail` there, then the address check (`Kernel.apartWhy`). When both pass it adds
  `n.apart`, `Kernel.Sound P fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)
  (Kernel.Apart (fun a => (P.layout.ptr a).1))`, by `Kernel.sound_apart` with the admission and the
  check decided by `decide +kernel` (the command's one decision); `n.safe_at`, `Kernel.Safe P fn L
  args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)`, by `Kernel.Safe.of_sound` at
  `n.apart` (the relation dropped; no decision); and the witness `n.obs : L.Valid ∧ ∃ y, Kernel.Obs
  P fn L args m (fun m => some m.blocks) ch ω y ∧ Kernel.Apart (fun a => (P.layout.ptr a).1) y` (the
  witness form above, with the check: `Launch.Valid.of_valid (by decide)` for the launch, any closed
  launch, and `Kernel.Sound.exists_obs` at `n.apart`). The heartbeat limit of one declaration
  (`maxHeartbeats`, in thousands; 200,000 by default, which the library keeps) is compared with two
  counts: the elaborator's, the small allocations since the declaration's start, the kernel's in a
  `decide +kernel` included, at the elaborator's own checks only, none of which runs inside the
  kernel; and the kernel's, the count of its own type checker's steps, as it goes (past the limit,
  `(kernel) deterministic timeout`). In `n.apart` no check of the elaborator follows the decision
  (`n.apart` passes `Kernel.sound_apart`'s `hfn` as the term `rfl`, not by its default, the tactic
  `rfl`), so there the limit bounds the elaborator's work and the kernel's steps, not the kernel's
  allocations. (Measured at `naiveW2`, below.) The choice `ch` is the witness's; the tests take the
  separating choice `Kernel.SepChoice` (below). When the admission does not hold, the command fails
  with the first obligation left, and adds nothing after `mojo_kernel`'s declarations: `the start
  faults: <fault>`; `thread <k>: block %<name>: obligation <i> of <n> (<what it says>) does not
  hold: <fault>`, the first thread none of whose paths is a `Ret` and the first block and obligation
  on its paths that fails (or `its effects fault`, or `none of the kernel's paths is the one the
  thread follows`); `race freedom: the trace of the threads, run in turn, has a data race
  (MojoProof.Core.racy)`; or the broken `!invariant.load` promise (`MojoProof.Core.kept`). When the
  admission holds and the check does not, it fails with `mojo_safe: the addresses at the choice <ch>
  fail the address check at <L>: <why> (<fn>)`, the first block that does not fit (past its space's
  end, larger than the largest signed index, of a space the check does not know, or holding the
  generic address 0) or the first two blocks that are not apart (an overlap one thread can access,
  two window bases of one space, or a window's range over another window's or over a generic or
  global block), and adds nothing either.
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
(MojoProofTest/Kernel.lean), with the inputs writable (`mem0w`), at the separating choice
(`vaddS`). At the constant choice 0, which
the earlier statements used, the kernels are safe too (`bitonicT_safe_zero`,
`bitonicF_safe_zero`, `vadd_safe_zero`, the last `Kernel.Safe.of_sound kernel22` by `rfl`, with
`bitonicT_obs_zero` and `bitonicF_obs_zero` in the witness form at the relation `True`), but the
command refuses that choice (`#guard_msgs`; for `vector_addition` at `mem0w`, as `mem0` takes the
footprint's route, which runs no address check), naming the pair, and the check is false there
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
  credit nothing (the gemv theorems have no L2 credit; the naive matmul's L2 is
  `MojoProofTest.NaiveWalkSep.naive_sep`'s, at another memory);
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

### The theorem over a launch family (plan)

The choice above is one part of the universal theorem; this part is the admission. `n.safe` holds
at `Kernel.Admits`, which the kernel decides at one launch, arguments, memory, choice and oracle
at a time (the spec-free mode above), so a launch the sweep finds is covered only where that
evaluation runs, over all of its threads. The goal: for a kernel whose blocks are all in the checker's
fragment and whose paths (and, with loops, chains) are derived from the program (`kernelLoops`,
docs/proofs/loop.md, "The paths and the chain from the program"), `Kernel.Safe` at every launch
of a family and every arguments and memory that meet a footprint the automation computes, a
closed form in the launch and the arguments as `Map2.Pre` and `Mat.Pre`
(MojoProof/Sem/Precond.lean) are for the two families with a specification, proved from
`Kernel.Safe.of_sound` and the symbolic run, with the per-launch `mojo_safe … at` kept as its
test.

**The first statement** (a plan: `Kernel.safe_of_foot` is proved, MojoProof/Kernels/FootStep.lean,
at the contract off, every admission and no `alloca`s (`noAlloca`), with one premise more than
below: `hG`, each thread's `PathGuard` along each path at its entry valuation on each memory of
`Kernel.Foot.Keeps`, which `Kernel.safe_of_foot_ro` (MojoProof/Kernels/FootGuard.lean) proves for
every footprint with no buffer both read and written and no path whose last block exits by a
`phi`; `Kernel.footOf`, `Kernel.Foot` and
`Kernel.Foot.Pre`, MojoProof/Kernels/Foot.lean, their facts along a run of a path,
MojoProof/Kernels/FootRun.lean, and the tree check `pathTree`, below, are defined), for a kernel
without loops, at its derived paths:

```lean
theorem Kernel.safe_of_foot {contract : Bool} {prog : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : pathTree paths = true)
    {F : Kernel.Foot} (hF : Kernel.footOf prog fn paths = some F)
    {L : Launch} (hLF : F.launch L = true)
    {args : List Val} {m : Mem} (hm : m.BytesIn m.Known) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by rfl)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m (fun _ _ => True) (fun m => some m.blocks)
```

with the caller's side the structure `Kernel.Foot.Pre` (in the sources, its fields' docstrings
left out here), which takes the kernel `fn`, whose first field is the memory's closure, whose
next four are the arguments' fit to `fn`'s parameters, whose next five read the footprint
(`Kernel.argBlock fn args i`: the block that argument `i` names, a pointer at offset 0 for a
pointer parameter, `Param.pointer`, or a struct whose first element is one for a buffer
parameter, `Param.buffer`; `none` for any other parameter or value), and whose last, `typed`, is
the start's argument check, which the others do not give (an `i8` word at an `i32` parameter
meets them, MojoProofTest/PreDec.lean:170):

```lean
structure Kernel.Foot.Pre (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Prop where
  closed : m.Closed args
  arity : args.length = fn.params.length
  byval : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
    ∃ bs, l.encode t v = some bs ∧ l.decode t bs = some v
  attrs : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
    ∀ m' : Mem, m.KeepsBlocks m' → withAttrs l m' p.ty p.attrs v = .ok v
  placed : fn.byvalPlaced l args = true
  bufs : ∀ e ∈ F.bufs, ∃ c, Kernel.argBlock fn args e.param = some c ∧
    m.Buffer c (e.extent.eval args) e.align e.writes ∧ m.Fits l c (e.extent.eval args)
  apart : (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup
  scalars : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
    v.toNat < s.bound
  data : ∀ e ∈ F.bufs, e.reads = true → ∃ c, Kernel.argBlock fn args e.param = some c ∧
    m.DataBytes c (e.extent.eval args)
  nowrap : ∀ e ∈ F.bufs, ∃ c, Kernel.argBlock fn args e.param = some c ∧
    e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1) ∧ m.FitsIn l c e.space (e.extent.eval args)
  typed : fn.checkArgs l m args = .ok ()
```

- **The memory's closure is a field of `F.Pre`, `closed`, not a premise beside it**.
  `Mem.Buffer` (MojoProof/Sem/Precond.lean:184) constrains the one block it names, while
  `Mem.Closed` (MojoProof/Sem/Grid.lean:354) also says that no block has number 0 or a number
  from `next` on: a memory with every named buffer live and an unrelated block at 0 meets every
  `bufs` field and fails the start (`Mem.checkClosed`). So no set of per-buffer fields gives it,
  and the statement carries it whole, as a field, so that `F.Pre` is the whole of the caller's
  side, the one test the per-launch check runs (as `Map2.Pre`'s and `Mat.Pre`'s `closed`,
  Precond.lean). `footOf` computes `F.bufs`, `F.scalars` and `F.launch`; `closed`, the four
  fields of the arguments' fit (`arity`, `byval`, `attrs`, `placed`: below, at `hs`) and `typed`
  are fixed by the structure. Its instances:
  vector_addition's footprint `vaddF`, computed by `footOf` from its two paths (`vaddF_of`; its
  value by evaluation, `vaddF_eq`; MojoProof/Kernels/VaddFoot.lean), with a full satisfying launch,
  arguments and memory at each of two launches (2 blocks of 3 threads, count 5; 1 block of 4
  threads, count 4), every field proved by evaluation (`vaddF_pre23`, `vaddF_pre14`, the four
  fields of the fit at every count by `vaddF_abi`); a memory whose output is 4 bytes short fails
  it (`vaddF_pre_len`); the memory of the first launch with a copy of a block at number 0 meets
  every field but `closed`, and the start fails on it (`vaddF_pre_null`); and five arguments, or
  bare pointers where the parameters are `byval` structs, fail it on every memory (fields `arity`
  and `bufs`), and the start fails on both (`vaddF_pre_arity`, `vaddF_pre_bare`).
- `Kernel.footOf prog fn paths` (MojoProof/Kernels/Foot.lean), a function the kernel evaluates,
  reads every `load` and `store` effect of the paths' summaries with the branch conditions its path
  took before it, following registers back through the earlier blocks' summaries: the parameter its
  address is based on (a pointer parameter, `Param.pointer`, or the first element of a buffer
  parameter's struct, `Param.buffer`, as Mojo passes a `LayoutTensor`), its one-index
  `getelementptr` index, which must be the one-dimensional global index `ctaid.x * S + tid.x`
  as the IR computes it, at the stride `S` the kernel's first `mul` of `ctaid.x` by a positive
  literal (`Kernel.fnStride`, `Kernel.strideLit`) or else `ntid.x`: in 64 bits (the `add` of the
  `mul` of the `zext` of `ctaid.x` by `S` or the `sext` of `ntid.x`, and the `zext` of `tid.x`:
  `Kernel.isGidx`), the sign extension of its truncation, or, in a kernel that multiplies
  `ctaid.x` in 32 bits (`Kernel.fn32`), the `zext` to 64 bits of the same index computed in
  `i32` with any flags (`Kernel.isGidx32`, keyed as the 32-bit index, `Kernel.indexKey`); the
  index is thread `n`'s cell `n / block.x * S + n % block.x` (`Kernel.cellOf`), which is `n`
  without a literal stride (`Kernel.cellOf_none`). A comparison taken before bounds the index:
  `icmp slt` or `icmp ult` taken as true, or `icmp sge` or `icmp uge` taken as false
  (`Kernel.taken`, `Kernel.ltPol`, `Kernel.ultPol`), with a count that is a word parameter of
  the comparison's width or its `sext` or `zext` (`Kernel.countParam`, `Kernel.guardCount`),
  or the same with a literal `c`, `0 ≤ c` below
  `Kernel.countBound w tw` at its width `w` (`Kernel.guardConst`; a `sext (trunc x)` index is read
  as `x`, with the truncation's width), its
  type's size, its alignment, its pointer's address space, and whether it writes. A buffer's
  extent is a `Kernel.Extent` term, the count (`.word n`, or `.const c` at a literal) times the
  element's size, with its value
  `Kernel.Extent.eval args`, in the space of its accesses (`FootBuf.space`); each count is a
  scalar of its width `w` below `Kernel.countBound w tw`: below `2 ^ (w - 1)`, so that the count
  compared signed is its unsigned value, and, for an index truncated to `t` bits (`tw = some t`),
  also at most `2 ^ (t - 1)`, so that every index below the count, at most `2 ^ (t - 1) - 1`, is
  given back by the truncation and its sign extension (`Kernel.countBound_lt`, from
  `Kernel.Foot.index_in`'s non-strict form); the launch test is the index test (`Kernel.idxTest`: for a kernel with a literal
  stride `C`, `block.x ≤ C` and `grid.x * C < 2 ^ 31`; for one without that multiplies
  `ctaid.x` in 32 bits, `grid.x * block.x ≤ 2 ^ 31`), the one-dimensional shape,
  `Launch.valid` and the kernel's launch check (`Kernel.launchOf`). It returns `none` when a
  parameter is marked `byval` twice or a non-pointer is marked `byval` (`Kernel.byvalOne`), when a
  block of a path but its last exits through `phi`s (the register lemmas below follow registers
  along paths without them; `Kernel.pathAccs_phi`, and at every path of a footprint
  `Kernel.footOf_phi`, so `vadd_path2_phi` is read from `vaddF_of`), when an access is based on
  no parameter, when its pointer is of an address space other than 0 (the generic one, through
  which vector_addition's `ptr`s reach their space-1 blocks) or 1 (the global one, `Mem.Buffer`'s,
  MojoProof/Sem/Precond.lean:184), when its index is not the global index (the guard compares
  signed and bounds the index above only: a `sub` there can give −1, `footOf_sub`, `sub_index`),
  when no guard bounds its index, when an access's alignment does not divide its element's size
  (the base is aligned, so every element's address is then as aligned), when an access's width
  (`Layout.stored`, the bytes `Mem.load` and `Mem.store` access: an aggregate's allocation size,
  not its store size, which is 0) is 0, when a buffer is loaded at a type that is not a data type
  (`Kernel.dataTy`: an integer whose width is a multiple of 8, a float, or a vector of them; on
  data bytes a load at such a type decodes to a defined value, `Kernel.dataTy_decode`,
  `Kernel.dataTy_load`, while at `i1` the byte 2 is `poison`, undefined behavior under
  `!noundef`), when a load of a `byval` copy is at another type than the copy's own (a load the
  check accepts reads the whole copy at the type the start encoded it at,
  `Kernel.copyLoad_whole`; a load of `[3 x i64]` of a 16-byte copy reads 24 bytes, and one of
  `i64` reads a pointer's bytes, which `Layout.decode` does not decode as an integer), is
  aligned beyond the type or carries `!noundef` (an aligned
  load with `!noundef` of a copy with a `poison` field is undefined behavior,
  MojoProof/Sem/Thread.lean:1229; of the two load metadata the semantics supports, :1066, it is
  the one that makes a value undefined behavior; `F.Pre`'s `byval` asks the encoding to exist
  and decode back to the argument, not the argument to be defined (a `poison` field of a type with
bytes does both; one of a type with no bytes does not, its bytes decoding to the type's empty
value: MojoProofTest/FootRun.lean's `poison_not_pre`, whose arguments meet `F.Pre` at no memory);
  `Kernel.copyLoad`; such a load is at offset 0 of the copy, the parameter itself), when two
  accesses of one buffer have different extents, alignments or spaces, when a buffer a path
  loads with `!invariant.load` is written (`Kernel.FootBuf.inv`, `Kernel.footOf_inv`: LangRef
  makes such a load's location unmodified while it is dereferenceable), or when a branch of a
  path is on a condition it does not read as defined (`Kernel.condDef`: an `i1` constant, or an
  `icmp` of operands `Kernel.defd` reads as defined, integer constants, the global index, the
  register of a footprint scalar's parameter and integer casts of these; `Kernel.pathConds`,
  `Kernel.footOf_conds`: the tree check asks a branch's condition to be listed, `Cond.bool`, and
  nothing in `F.Pre` made it hold, so a branch on an `i1` parameter with no `noundef`, `poison`
  at some arguments, passed every check); two threads'
  writes at a launch of `F.launch` are at two indices, the threads' numbers (every index is the
  global index; route step 3). vector_addition's paths give `vaddF`, every buffer in space 0, and
  with the count's guard left out of the entry block's exit they are refused (`footOf_mutant`);
  with its index truncated to 8 bits the count is bounded by `2 ^ 7 + 1`, so count 128 meets
  `F.Pre` and counts 129 and 200 fail it (`footOf_i8`, `vaddF8_128`, `vaddF8_129`, `vaddF8_200`:
  at count 129 thread 128's index would sign-extend to −128, `vadd_index128_i8`); a 16-byte load
  of an 8-byte copy, 8-byte alignment on 4-byte floats, a `{ptr, i64}` copy's aligned load with
  `!noundef`, a buffer read through `ptr addrspace(3)` and a path whose first block exits
  through `phi`s are refused (`footOf_copy128`, `footOf_align8`, `footOf_noundef`,
  `footOf_space3`, `footOf_phi`), and so are loads of a `{ptr, i64}` copy at `[3 x i64]`,
  `[2 x i64]` and `i64` (`copy_whole`), the body's first load at `i1`, with `!noundef` and
  without (`footOf_i1`), the output's store at the empty struct, stored in 0 bytes
  (`footOf_zero`), the body's store through the pointer of its first load, an
  `!invariant.load` (`footOf_inv_store`), and a branch on an `i1` parameter with no attributes
  whose two targets return, which `pathTree` accepts (`footOf_flag`); vector_addition's inputs
  are loaded with `!invariant.load` and not written (`vaddF_inv`), its three copies are loaded
  at their own type, at which its struct arguments encode and decode back (`vadd_copy_decode`,
  by evaluation; at every pointer, `vadd_copy_round`: `Kernel.copyLoad_round`, the round trip of
  `Layout.encode` and `Layout.decode` at every codec of a copy's type, with
  `Layout.Codec.ptrArg`), its output store's base is the first field of the output's copy load
  (`vadd_store_base`, `Kernel.bufParam_some`), which at each thread's entry valuation at the
  start at `L23` gives the output's argument, a pointer to block 3 (`vaddW_copy`,
  `Kernel.copyLoad_start` with `vaddF_pre23`'s round trip), its inputs' floats at the first launch below
  decode to defined values (`vaddF_load23`, `Kernel.dataTy_load` at `F.Pre`'s `data`), and its
  entry condition, the
  `icmp slt` of the global index and the count's `sext`, is read as defined for its scalar and
  not without it (`vadd_cond_def`, `vaddF_conds`). `Param.pointer`
  (MojoProof/Sym/KernelCmd.lean:218) keeps its behavior: it accepts a pointer parameter of
  every space, as the `pointers` clause of `mojo_kernel` names its parameters, and it bounds no
  access; the footprint's spaces are the accesses' own, which `footOf` checks. Its bounds are
  proved (route step 2, `Kernel.Foot.acc_ptr`).
- **Exhaustiveness is the tree check, `ht`, a `Bool` the kernel evaluates, not a premise on the
  threads**. `coversEntryWith` checks each path of the list and accepts `[]`
  (MojoProof/Sym/Kernel.lean:304), while `Kernel.sound_of_paths` needs every thread to return
  along some path of it (its `H`, `∃ ps ∈ paths`, :606), so footprints checked on the list say
  nothing of a branch it leaves out. `pathTree paths` (MojoProof/Sym/PathTree.lean) accepts the
  list when its paths cover the tree of the summaries' exits from its first block: all paths
  start with one block; at its exit `ret` the one-block path is in the list; at `br d` the paths
  that go on to `d` cover such a tree; at `cond x d e` or `phi x d e`, `Cond.bool x` (`x` is a
  word of some width, not necessarily `i1`, neither `undef` nor `poison`, whose bit 0 picks the
  destination; the block checker adds it for every such exit) is among the block's conditions
  and the paths that go on to `d` and those that go on to `e` cover trees. It checks coverage,
  not that the list is exactly the tree: the other paths of the list are not checked, so a path
  that goes on past a block that returns, or stops at a block that branches, passes (for a block
  `R` that returns, `[[R], [R, R]]` passes: `vadd_tree_extra`), and is never the path
  `pathTree_sound` gives, which is a walk whose last block returns. Its theorem,
  `pathTree_sound`: at every valuation at which each path of the list meets `PathGuard` (each
  block's conditions at its entry valuation, for every block that a run reaches along the path,
  its exit going to the next block's label), some path of the list is a `WalkWith` whose last
  block returns, by induction on the depth (the first block's conditions make the branch's
  condition a word, so its exit goes to one label, whose subtree is one level less deep);
  `RetWith.of_tree` adds the last block's effects and gives a thread's part of `H`. No block
  needs to be entered once only: the list is finite, so a run that follows it ends, and a
  loop's tree has no finite list (the deepest copy of the loop's head has no path on to the
  head). The theorem's premise is `PathGuard` of each path at the thread's entry valuation, not
  that one path is taken: the guard of the path a run does not follow holds by its branch (the
  exit's label is not the next block's: `PathGuard.of_walk_ne`, from the walk of the path it
  follows, and no two paths that part at an exit are both walked, `WalkWith.next_eq`), and of
  the path it follows by the obligations `footOf`'s bounds prove (step 2 below).
  vector_addition's derived paths pass the check and each list with one of its two branches
  left out is refused, while the entry check accepts both (MojoProofTest/PathTree.lean,
  `vadd_tree`, `vadd_tree_mutant`), and `pathTree_sound` gives a path to `ret` at the entry
  valuations of two threads of a concrete start, one below the count and one not, by
  evaluation of the guards (`vadd_walk22`); at the first of them the walk along the first path
  gives the second path's guard by `PathGuard.of_walk_ne` (`vadd_other0`). So the tree check is
  the exhaustiveness `Kernel.sound_of_paths`'s `H` asks (every thread's run follows a listed path)
  on every list it accepts, and what is left of it is exactly `RetWith.of_tree`'s two premises,
  at each thread `k`, memory `m'` of the invariant `P k` and frame `f` the start gives, at
  `V := Valuation.entry (c k) 0 m' f`: `hG`, `∀ p ∈ paths, PathGuard contract V p`, and `hE`,
  the effects of the last block of each path that is a `WalkWith` from `V` and returns succeed
  with a memory of `P (k + 1)`. At
  vector_addition `hG` holds at two threads of one start by evaluation (`vadd_walk22`), and at
  every launch of `vaddF.launch`, start and thread on every memory that keeps the start's blocks
  for `vaddF` at the thread (`Kernel.Foot.Keeps` at `(· = k)`, MojoProof/Kernels/FootInv.lean:
  the thread's own blocks of the start, and the caller's block of each buffer but for its bytes,
  its own bytes where the buffer is not written; the start's memory among them,
  `Kernel.Foot.Keeps.refl`; `Kernel.Foot.guard_of_foot`, by `PathGuard.of_walk` from each
  block's conditions), so that `RetWith.of_tree` gives the thread a path to
  `ret` there (`vadd_ret`). The invariant is over every footprint (`Kernel.Foot.H_of_step`):
  `P k M` is that `M` keeps the start's blocks at the threads from `k` on (`Kernel.Foot.Keeps` at
  `(k ≤ ·)`, which the runs of the other threads keep, `Kernel.Foot.Keeps.path`, a store passing
  its check only at a block its thread may write) and that its trace has the footprint's
  accesses at `k` (`Kernel.Foot.Accs`: reads of blocks no written buffer names and each earlier
  thread's access of its element of a written buffer); it holds of the start's memory at 0 and
  after each thread from the kernel's step (`Kernel.Foot.Step`: the guards, the run of each
  path's last block and the accesses it adds), so that `hG` and `hE` hold at every thread of
  every start. The step is proved for every footprint at the guards
  (`Kernel.Foot.step_of_foot`, MojoProof/Kernels/FootStep.lean): the last block's effects of a
  walk run, since the entry check puts their run among the block's conditions
  (`Sym.WalkWith.run_last`), and the accesses are `Kernel.Foot.Accs.of_foot`'s
  (`Kernel.Foot.Accs.path` at the places `Kernel.Foot.effAt_path` gives,
  MojoProof/Kernels/FootAt.lean). At vector_addition the step is `vadd_foot_step`
  (MojoProof/Kernels/VaddFoot.lean), at every launch of `vaddF.launch`: `step_of_foot` at
  `vaddF_of` and the guards `Kernel.Foot.guard_of_foot` gives.
- `F.launch L`: the launch shape the offsets assume, the launch's validity and the kernel's
  launch check, a test of `L` (`Kernel.launchOf`: `Launch.valid`, so `L.Valid` is no premise
  beside it, `Kernel.Foot.launch_valid`; `Func.checkLaunch` with as many arguments as
  parameters, so the block is within the kernel's launch limits). `Grid.start` does not check
  validity, and the kernel's launch check passes a block of `2 ^ 31 + 1` threads and a grid of
  `2 ^ 32 + 1` blocks at vector_addition, which has no launch limit: on the first the `sext` of
  `ntid.x` is negative, so thread `2 ^ 31 + 1`'s index is `-(2 ^ 31 - 1)`, below every count
  compared signed, and the `range` of vector_addition's declaration of `ntid.x` refuses its word,
  so the run stops at the call (`ntid_wide`); on the second thread `2 ^ 32` has thread 0's
  `ctaid.x` word, inside its range, and so its index (`ctaid_long`); `vaddF.launch` refuses both
  (`launch_wide`, `launch_long`).
  At every launch of the test, each thread's global index is its cell (`Kernel.cellOf`), below
  `2 ^ 42`, and below `2 ^ 31` for an index computed in 32 bits (`Kernel.Foot.cell_word`); the
  cell is the thread's number for a kernel without a literal stride (`Kernel.Foot.index_word`;
  at `L23`, `vaddF_index23`), and at least it otherwise (`Kernel.Foot.le_cell`). For a later
  index of `x`
  registers only, side 1 in `y` and `z` for the grid and the block; for an index `ctaid.x * c + tid.x` with a literal `c`, `ntid.x ≤ c` and
  `nctaid.x * c < 2 ^ 31` (`Kernel.idxTest`, `Kernel.Foot.launch_stride`), with any flags, so
  that the index does not wrap, is below the sign bit of 32 bits, and two threads have two
  indices (`Kernel.cellOf_injective`): `ntid.x ≤ c` alone makes no index injective once `ctaid.x * c` wraps).
- `F.Pre fn l args m`: the memory closed for the arguments (`closed`, above); the arguments fit
  `fn`'s parameters as the start asks (`arity`, `byval`, `attrs`, `placed`, at `hs` below); for
  each parameter of `F.bufs`, its argument's block (by the parameter's kind) is a live buffer
  (`Mem.Buffer`) of at least the extent `F` computes (the offset's bound plus the width, a
  `Kernel.Extent` term of the word arguments, at its value `e.extent.eval args`), read-only unless a
  path writes it, and its first extent bytes do not wrap (`Mem.Fits`); the buffers are distinct
  blocks (`apart`); each scalar meets the range the IR's arithmetic assumes (as `Map2.Pre`'s
  `n < 2 ^ 31`); and the bytes of each extent a path reads are bytes of data (`Mem.DataBytes`),
  neither `undef` (an operation on `undef` stops the run as unsupported, MojoProof/Sem/Value.lean)
  nor `poison` nor a pointer's; each extent is below the sign bit of its space's pointers, `2 ^
  (w - 1)` for pointers of `w` bits there, and its bytes from the block's address in that space
  (`Mem.addr`'s base: its own address in its own space, its generic one in another) do not wrap
  (`nowrap`, `Mem.FitsIn`), so that at every index below the count the element's offset is
  inside the signed range of the pointer's width and the address plus it inside the unsigned
  range, the checks of `gepPtr` for `inbounds` and `nusw` (`Kernel.Foot.Pre.gep_nowrap`, from
  `Kernel.Foot.index_nowrap`, for an extent the count times a positive size; at vector_addition's
  first launch, `vaddF_gep23`; a count of `2 ^ 31 - 1` elements of `2 ^ 33` bytes, whose extent
  reaches `2 ^ 63`, is outside `F.Pre` on every memory, `vaddFbig_wrap`). It is `Map2.Pre`'s shape
  with the data field in place of `Holds`: the theorem says nothing of the values.
- The start at every choice is no premise: `Kernel.Foot.Pre.start` (MojoProof/Kernels/Foot.lean)
  gives it at every choice and oracle for every footprint `footOf` gives, every launch of
  `F.launch` and every arguments and memory of `F.Pre`, from the module's premises (the
  kernel's check `hf`, the globals' shape `hg`, `hfn` and `hsh`, tests of the program). It is
  `Sym.Grid.start_ok_at` (MojoProof/Sym/Start.lean:145) at the memories that keep `m`'s blocks
  (`Mem.KeepsBlocks`, which every launch allocation of a `byval` copy keeps,
  `Mem.KeepsBlocks.allocNext`), each of whose argument premises is a part of `F.launch` or a
  field of `F.Pre`: the launch check `hk` (as many arguments as parameters, the block within the
  launch limits) from `F.launch L` and `arity`, the memory's closure from `closed`, each
  `byval(T)` argument encoding as a `T` from `byval`, every other parameter's attributes giving
  its argument itself (`= .ok v`: no `range` or `nonnull` turning it to `poison`, so the
  register the kernel reads is the argument the footprint bounds) at every such memory from
  `attrs`, and the placement of the
  `byval` copies from `placed` (`Func.byvalPlaced`, MojoProof/Sem/Thread.lean:1695: each copy's
  type has a nonzero lowest aligned address at which a block of its size is `placed`); at
  vector_addition, the start at both launches above (`vaddF_start23`, `vaddF_start14`), and
  `n.starts` of `mojo_kernel` is it for one kernel. `Grid.start_ok` (Start.lean:234), the start on
  attributes that accept their arguments on every memory, keeps its statement and is
  `start_ok_at` at the relation that holds of every memory. The field's cases
  (MojoProofTest/Foot.lean): a `range(i32 0, 4)` count without `noundef` at 5 fails it, as the
  start installs `poison` there (`fnR_count5`), at 3 it holds (`fnR_count3`), and a `ptr nonnull
  align 4` pointer on a live block at address 16 passes it at every memory that keeps the
  block, while on the empty memory, with no such block, `withAttrs` fails, so the field's
  earlier form (some result on every memory) was false of it (`attrs_ptr_kept`). The copies'
  addresses are not values of the choice: the start puts copy `i` at `place w al size true (ch
  i)` (MojoProof/Sem/Value.lean:495), which is the choice when that choice's aligned,
  width-reduced address is `placed` and the lowest nonzero aligned address otherwise, so that
  every choice gives a `placed`, nonzero address (`place_placed`, Thread.lean:1648), whatever the
  choice's value. The start's argument is that placement property, at every
  choice, not an equation between a choice's value and an address.
- The admission is every choice, `adm := fun _ _ => True`, in the statement, since the start
  holds at every choice (`Kernel.Foot.Pre.start`). It is no free parameter: at
  `adm := fun _ _ => False` both the start at every admitted choice and `Kernel.Safe` hold of
  every kernel (`Kernel.Sound` speaks only of admitted choices,
  MojoProof/Sem/Spec.lean:475; `Kernel.Safe` is it at `True`, MojoProof/Kernels/Safe.lean:45),
  so the statement fixes the admission to every choice, which the start's lemma covers. Each
  family the plan names, with its admitted instance (a choice and oracle admitted at which the
  start succeeds) where there is one.
  vector_addition: `adm := fun _ _ => True`, as `vadd_safe` (MojoProofTest/SafeVadd.lean) has
  it; it admits the separating choice `Kernel.SepChoice` with the oracle `ω₀`, the choice and
  oracle at which `vaddS` (MojoProofTest/SweepSafe.lean) also passes the address check, and the
  start succeeds at every choice and oracle for every launch of `vaddF.launch` and every
  arguments and memory of `vaddF.Pre` (`Kernel.Foot.Pre.start` at `vaddF_of`; its instances
  `vaddF_start23`, `vaddF_start14`), not from `closed` alone: five arguments, or a bare pointer
  for a `byval` struct, meet `closed` and every per-buffer field of the earlier structure while
  the start fails on them, and they fail the fields `arity` and `bufs` now (`vaddF_pre_arity`,
  `vaddF_pre_bare`). The `_fcrs_to_krsc` kernels: no instance, and the plan claims none for
  them: `footOf` refuses their paths (their offsets, below), so no footprint and no `F.Pre` of
  theirs exist to start from. Of their start, only this is known: their two buffer parameters
  are `ptr noundef nonnull readonly byval(…)`, and the start runs no attribute test on a copy's
  pointer: it installs the pointer to the block it allocates for the copy (`launchArgs`,
  MojoProof/Sem/Thread.lean:1753), whose address the placement property above makes nonzero at
  every choice, so `nonnull` holds of it by construction; their three
  words are `i32 noundef`, which `attrs` gives back whenever they are words. The naive matmul:
  no instance (its loop: the statement above has none).

**Its route** (a plan; of the lemmas below, only the ones named are in the sources):

1. `Kernel.sound_of_paths` (MojoProof/Sym/Kernel.lean) at the relation `True`, with the invariant
   after `k` threads: `m`'s blocks with the write cells of the threads below `k` set to some
   bytes, and a trace of only those threads' accesses at their offsets; each thread's path from
   `RetWith.of_tree` at `ht` (in the sources).
2. Each path's `PathGuard` at each thread's entry valuation: the path's recorded obligations at
   the blocks the run reaches along it (a `Cond.ok` node's evaluation to some value, `undef` or
   `poison` among them; a `Cond.bool` condition a word; a `Cond.mem` run of effects succeeding:
   each load's pointer a pointer, its access logged, its block not looked up, each store's value
   encodable and its cell present, live, the thread's, in bounds, aligned and not read-only, a
   load's own checks being its node's `Cond.ok`; each read by `Kernel.oblOk`,
   `Kernel.footOf_obls`), from `F.Pre` and the index
   bounds (`Launch.index_lt`), at every launch of `F.launch`, and the last block's effects for
   `RetWith.of_tree`'s second premise. This is the symbolic run: `footOf`'s bound needs a
   soundness lemma over the summary terms (the bound holds of a term's value at every valuation
   that meets its path's conditions), proved once for every term `footOf` accepts. For the
   pattern it accepts now, the lemma needs two facts the guard does not give: the index is not
   negative (the guard compares signed, so it bounds `x` above only; `footOf` accepts only the
   global index, which at every launch of `F.launch` is the thread's number,
   `Kernel.Foot.index_word`), and `sext (trunc x)` is `x` for `0 ≤ x < n ≤ 2 ^ (w' - 1)`, `w'`
   the truncation's width, which `footOf`'s bound on the count gives (`Kernel.countBound`: at a
   truncation to 8 bits count 128 is admitted, `vaddF8_128`; proved for every
   word below the sign bit, `Kernel.intCast_sext_trunc`, MojoProof/Kernels/Foot.lean; at
   vector_addition's index 4 and refused at `2 ^ 31`, `vadd_index4`, `vadd_index_big`); the
   access is aligned at its address from the buffer's alignment (`Mem.Buffer` checks the base)
   and `footOf`'s check that the access's alignment divides the element's size. Below the
   count the element is inside the extent and aligned in it (`Kernel.Foot.index_in`; at
   vector_addition's width, size and alignment, `vaddF_index_in`), and its `getelementptr`
   passes `inbounds`'s and `nusw`'s checks at the buffer's address in its space
   (`Kernel.Foot.Pre.gep_nowrap`, from `F.Pre`'s `nowrap`). The special registers'
   nodes `isGidx` reads evaluate, at every valid launch and valuation of the thread's
   environment, to the register's word: `Kernel.isSreg` accepts a call only when its
   declaration's return attributes keep every word of a valid launch (`keepsWord`), and
   `Kernel.isSreg_eval` gives the word through `withAttrs` (at vector_addition's three
   declarations, `vadd_sreg_eval`; a `tid.x` declared `range(i32 0, 256)` is refused,
   `footOf_tid256`, its call undefined behavior at thread 300 of a block of 512, `tid256_ub`).
   The registers a path's summaries read follow back to their values: along a path whose
   blocks exit without `phi`s, at the entry valuation of its last block
   (`Valuation.lastWith false`), a register holds the path's start's value when no block before
   sets it, and otherwise the value of the entry `Kernel.chaseReg` finds at the entry
   valuation of the block that sets it (`Kernel.chaseReg_lastWith`), and an operand has the
   value of what `Kernel.resolve` gives (`Kernel.resolve_lastWith`), on every valuation (at
   vector_addition's index register at block 21, node 14 of the entry block,
   `vadd_index_reg`). The nodes `isGidx` reads follow too: an operand `isGidx` reads, when it
   has a value at the entry valuation of a path's last block, is the i64 word of the thread's cell (`Kernel.cellOf`) at every launch of `F.launch` and valuation of the thread (`Kernel.isGidx_eval`, from
   `Kernel.nodeOf_lastWith`: the node an operand is along a path gives its value, on the nodes
   before it in its block), and so is the index `Kernel.indexKey` reads, the sign extension of
   the global index's truncation to `t` bits, for a cell below `2 ^ (t - 1)`, or the `zext` of the 32-bit index (`Kernel.isGidx32_eval`)
   (`Kernel.indexKey_eval`; at vector_addition's index register and index at block 21,
   `vadd_index_eval` and `vadd_index21_eval`, each with an instance of its value premise at
   thread 4 of `L23`). Both take the operand's value as a premise; an access that runs
   evaluates its pointer, whose `getelementptr` node evaluates its index. The guard is proved:
   two operands of one key have one value along a path (`Kernel.keyOf_lastWith`), so the
   comparison's operand of the index's key is the thread's number; the count's register holds
   the argument at the start's frame (`Kernel.Foot.Pre.scalar_regs`, below); and a signed or
   unsigned comparison of an index and a count both below the sign bit gives the same order
   (`Kernel.cmp_lt`). So a
   guard at its block's entry valuation, true for `slt` or `ult`, or false for `sge` or `uge` (`Kernel.ltPol_slt`, `Kernel.ultPol_ult`),
   bounds the thread's cell by the count's value, and so its number (`Kernel.Foot.le_cell`) (`Kernel.guardCount_lt`), and by the count's
   argument at a footprint's caller, every scalar's bound being below its sign bit
   (`Kernel.footOf_bound`, `Kernel.Foot.Pre.guard_lt`, MojoProof/Kernels/FootRun.lean); so does an
   exit that goes to the block the path takes next, whose condition, taken as true to the true
   target or as false to the false one, has bit 0 that value (`Kernel.taken_dest`,
   `Kernel.guardCount_true`, `Kernel.Foot.Pre.taken_lt`). At vector_addition's entry block:
   `vadd_guard_lt` (MojoProofTest/Foot.lean), `vaddF_guard_lt` and `vaddF_taken_lt`
   (MojoProofTest/FootRun.lean). The `getelementptr`'s address is proved too: at a footprint's
   caller, an index below a buffer's count gives the buffer's block at the index times the
   element's size, on every memory of the caller's block shapes (`Kernel.Foot.Pre.gep_eq`, and
   at a `getelementptr` node `Kernel.Foot.Pre.gep_node`; at vector_addition `vaddF_gep_eq`,
   `vadd_gep_node` and, from the guard, `vaddF_guard_gep`). An access `footOf` reads is such a
   `getelementptr` on a buffer's parameter at an index that a guard of its context bounds by the
   count of the buffer's extent (`Kernel.accOf_some`; at vector_addition's output store,
   `vadd_store_guard`). Along a path (`Kernel.pathAccs_guard`): at a given split of the path
   `ps₀ ++ (l, ds, S) :: rest` and effect `j` of `S` whose access `Kernel.effAcc` reads as `a`, in
   the context of `S` and the blocks of `ps₀` under the guards `Kernel.guardsTo` gives there,
   `a` is one of the path's accesses, through a `getelementptr` whose index has a key `k`, and a
   guard of those bounds `k` by the count; every guard of them is a condition a block of `ps₀`
   takes to the block after it in `ps₀ ++ [(l, ds, S)]`, in the context of that block and those
   before it (the premise `ht` of `Kernel.Foot.Pre.taken_lt`). The guard is that occurrence's: two
   effects of a path with equal accesses may have different guards (`guard_two`,
   each load's guard its own), and fea1c6ff's form, from an access's membership in the path's
   accesses, could give the other's; nothing else uses that form, which does not follow from
   the new one (the converse direction), and it is proved as an example after it by its own
   induction over the path, with the form before it. At
   vector_addition's split before block 21 (`vadd_path_guard`): each of block 21's two loads and
   its store, its guard the entry block's condition `%15`, taken to block 21. On a walk (`WalkWith`, the path `pathTree_sound` gives) the block of
   such a split goes on to the next one at its `lastWith` valuation, the premises `h₁`, `ht`
   and `hd` of `Kernel.Foot.Pre.taken_lt` (`WalkWith.dest_lastWith`, `WalkWith.taken_at`), and
   a start's frame runs the kernel (`Kernel.start_frame_fn`), its premise `hfn` at a thread's
   entry valuation. At vector_addition's start at `L23`: every thread whose run walks the first
   path's first two blocks from its entry valuation has its number below the count's argument
   (`vaddW_walk_lt`, the count's register from the start's frame), and thread 4's does
   (`vaddW_taken_lt`).
   A copy's load that `Kernel.copyLoad` accepts evaluates to the argument at a thread's entry
   valuation on the start's memory when the argument encodes at the copy's type to bytes that
   decode back to it, which `F.Pre`'s `byval` asks (`Kernel.copyLoad_start`,
   `Kernel.Foot.Pre.copy_round`; at vector_addition, the output's copy at every thread of `L23`
   from `vaddF_pre23`, `vaddW_copy`).
   The base's value, over every footprint (`Kernel.Foot.Pre.base_at` at a run,
   MojoProof/Kernels/FootAt.lean; `Kernel.Foot.Pre.base_val` at a walk,
   MojoProof/Kernels/FootHold.lean): the buffer's pointer through `Kernel.bufParam`, a pointer
   parameter's register holding its argument, or the first element of a copy whose load
   `Kernel.copyLoad` accepts in the path's first block, on a memory that keeps the thread's
   copy (`Kernel.Foot.Keeps`). The ret run of each path's last block, for every footprint, is
   `Sym.WalkWith.run_last` (MojoProof/Kernels/FootStep.lean). The step's guards, `PathGuard` of
   each path at a thread's entry valuation on a memory of `Kernel.Foot.Keeps`, are
   `Kernel.Foot.guard_of_foot`'s (MojoProof/Kernels/FootGuard.lean) for every footprint with no
   `alloca`, no buffer both read and written and no path whose last block exits by a `phi` (a
   branch into a block that begins with a `phi`, as an acyclic join's can; the paths' finite tree
   is what excludes a loop): each obligation of a block holds at its entry valuation
   (`Kernel.Foot.block_holds`), a `.mem` by `Kernel.Foot.walk_run` with the stores' values
   encoding at their types (`Kernel.Foot.store_vals`), a `.bool` by `Kernel.Foot.bool_holds`, an
   `.ok` by `Kernel.Foot.ok_holds`, `Kernel.Foot.total_holds` and `Kernel.Foot.gep_holds`.
   It is not a `decide` at one launch, nor a tactic run for each kernel, as `mojo_kernel`'s
   `map2` clause proves `n.ret` for vector_addition.
3. Race freedom from the writes: every buffer access `footOf` accepts is at the global index, the
   thread's cell at every launch of `F.launch` (`Kernel.Foot.cell_word`; its number for a kernel
   without a literal stride, `Kernel.Foot.index_word`), and distinct threads have distinct cells
   (`Kernel.cellOf_injective`, from the launch test's `block.x ≤ C`), so two distinct threads'
   writes are at offsets that differ by at least the width (`apart_stride`,
   MojoProof/Sem/Buffer.lean, as in `Kernel.sound_map2With`'s proof). The trace's form of it is
   `Kernel.Foot.Accs` (race-free by `Kernel.Foot.Accs.racy_kept`), which a thread's run of a path
   keeps where each of the path's effects is at the footprint's place (`Kernel.Foot.Accs.path` at
   `Kernel.Foot.EffAt`, over every footprint; MojoProof/Kernels/FootInv.lean). The effects
   `footOf` accepts are at those places at every block reached (`Kernel.Foot.effAt_reach`,
   MojoProof/Kernels/FootAt.lean): a load of a `byval` copy at a block its thread owns, which
   no buffer's argument names; a buffer's access at the thread's element of the buffer
   (`Kernel.Foot.Pre.gep_node` at the index `Kernel.indexKey_eval` gives, below the count of the
   guard the path takes); a load of a buffer no path writes at a block no written buffer names
   (`F.Pre`'s field `apart`), and no `!invariant.load` on a load of a written buffer
   (`Kernel.footOf_inv`). So a run keeps `Kernel.Foot.Accs` at the next thread
   (`Kernel.Foot.Accs.of_foot`).
4. `Kernel.Safe.of_sound`.

**The order of the pieces**, each with its concrete instance in the change that adds it:

1. Done: the tree check, `pathTree` with `pathTree_sound` and `RetWith.of_tree`
   (MojoProof/Sym/PathTree.lean), on every list of paths; its instances on vector_addition's
   paths and their mutants (MojoProofTest/PathTree.lean).
2. Done of it: `Kernel.Foot` (`F.bufs`, `F.scalars`, `F.launch`), its extents as
   `Kernel.Extent` terms with `Kernel.Extent.eval`, `Kernel.Foot.Pre` with its field `closed`
   and the arguments' fit to the kernel's parameters, `Kernel.footOf` on loop-free paths with
   its launch test `Kernel.launchOf` (with `Launch.valid`), the truncation's width in the
   count's bound kept apart from the count's own (`Kernel.countBound`), the copies' loads inside
   their types and without `!noundef`, the accesses' alignment at their addresses, their space
   (0 or 1) and their index the global index (`Kernel.isGidx`), `phi` exits refused before a
   path's last block, the argument installed (`attrs`: the argument itself at every memory that
   keeps the caller's blocks) and the extents below the sign bit at addresses that do not wrap
   (`nowrap`, `Kernel.Foot.Pre.gep_nowrap`), the start from `F.launch` and `F.Pre`,
   `Kernel.Foot.Pre.start` (from `Sym.Grid.start_ok_at`), the index's value and bounds at every
   launch of
   `F.launch`, `Kernel.Foot.launch_valid`, `Kernel.Foot.index_word` and `Kernel.Foot.index_in`,
   the special registers' nodes' values, `Kernel.isSreg_eval`, each access's width
   `Layout.stored`, a buffer's loads and stores at data types (`Kernel.dataTy`,
   `Kernel.dataTy_load`), a copy's loads whole at its type, a struct, in the path's first block
   (`Kernel.copyLoad_whole`, `Kernel.copyAt`), no
   `!invariant.load` buffer written (`Kernel.footOf_inv`), every branch on a condition
   `Kernel.condDef` reads (an `i1` constant, or an `icmp` of two words of its width), which is
   an `i1` word (`Kernel.footOf_conds`, `Kernel.condDef_val` in
   MojoProof/Kernels/FootHold.lean), every obligation of every block of every path, the block checker's own
   (`Summary.obls`, checked whatever the path's conditions are; `footOf_udiv_bare`) and its
   entry's conditions (read from the summaries, not computed from the nodes: a hand-built summary
   that omits a node's obligation is not refused for it, `footOf_hand_udiv`, so the refusal of a
   faulting node holds for the block checker's summaries, which record one with each node
   `SState.def` adds), one `Kernel.oblOk` reads as holding (a node that reads only earlier nodes,
   through every operand its evaluation reads, `SNode.opnds` with `SNode.eval_congr`, and
   evaluates without a fault when its operands do: an integer operation, `icmp` or cast of
   words `Kernel.wordW` reads as defined, whose operands have no flag, with no division by a word that may be 0 and no shift by a register,
   or a float operation at its type other than `frem` with no flag but `contract`; a
   `getelementptr` an effect of its own block has as its pointer, compared in that block's
   terms (`Kernel.resolve`); a one-index `getelementptr` in space 0 or 1 on a footprint buffer's
   base at a word `Kernel.wordW` reads, in any block (`Kernel.gepOk`); a defined condition; the
   block's effects) and every store of a value
   `Kernel.defV` reads as defined at the store's type: a word of its width, a float of its type,
   or `zeroinitializer` of that type whose zero encodes at it (`Kernel.zeroAt`;
   `Kernel.footOf_obls`). Of those, proved: an operand `Kernel.wordW` reads at width `w` is a
   word of width `w` when it has a value, at a valuation of a launch `F.launch` accepts whose
   registers of the integer scalars' parameters hold words of their widths
   (`Kernel.wordW_eval`); an integer operation `Kernel.binOk` accepts, an `icmp` and a `trunc`,
   `zext` or `sext` of two words of the node's width have a value, the `icmp` an `i1` word
   (`Kernel.total_eval`, `Kernel.binOk_intBin`; instances at vector_addition's count,
   `vadd_count_word` and `udiv4_eval`). The induction's step is proved at every kind
   `Kernel.stepKind` takes (integer operations, `icmp`s, casts, special registers' calls, float
   literals and constants): such a node of a path's last block that `Kernel.total` accepts has a
   value when its operands have values (`Kernel.total_step`; instance `vadd_trunc_step`, block 21's `trunc` of the index; at a float
   literal and at an `undef` constant of other programs, `ln_flit_step` (layernorm's block 73) and
   `gemv_const_step` (gemv_kernel's block 6), MojoProofTest/FootObl.lean), and in an ordered block a node's entry is its value on the whole
   table, at every node kind (`Kernel.vals_ordered`). The induction over ordered nodes, for
   those kinds: every node of a list `J` of them, each of whose operands is a node of
   `J` or has a value, has its value in the block's node values (`Kernel.total_vals`, by strong
   induction on the node's number, over the operands `Kernel.totalOps` reads); along a
   footprint's path, each such node `Kernel.total` accepts has one (`Kernel.total_node`,
   MojoProof/Kernels/FootHold.lean: its operands' words do, `Kernel.wordW_val`). Instance
   `vadd_vals`, at every launch `vaddF.launch` accepts: the entry block's nodes 6 to 15 (the
   count's `sext`, the special registers and their casts, the global index and the branch's
   `icmp`) and block 21's nodes 0 and 1 (the index register's `trunc` and `sext`).
   The other nodes of the two blocks stop it: the entry block's nodes 0 to 5, the loads of the
   arguments' copies and their `extractvalue`s, and block 21's `getelementptr`s (nodes 2, 4 and 7,
   whose value needs the base pointer's address, `Mem.addr`), loads (3 and 5, the accesses) and
   `fadd` (6, of the loads). Proved since, outside the induction: an `extractvalue` at index 0
   of a struct load has a value when the load has one (`SNode.extract_load`, by
   `Mem.load_struct`), a load's effect applies when its node has a value and a run of such loads
   succeeds (`SEff.apply_of_load`, `SEff.run_loads`); with `Kernel.copyLoad_start`, at every
   start of every launch `vaddF.launch` accepts and every arguments and memory of `vaddF.Pre`,
   every node of the entry block has its value at each thread's entry valuation on the start's
   memory, and on the memory after every run of the other threads (`vadd_entry_kept`: such a run
   keeps each block the thread owns, its copies among them, `Grid.start_others_keep`), and each
   of the 18 conditions of the paths' first block holds (`vadd_entry_holds`,
   MojoProofTest/VaddBlocks.lean: the first block's part of `PathGuard` and `WalkWith` there; one
   program, every launch). At each such start, a thread `k` whose entry block exits to block 21
   has `k` below the count's argument and block 21's three `getelementptr`s the pointers `4 k`
   bytes into buffers' blocks (`vadd_ptr21`: `Kernel.Foot.acc_ptr`, for every footprint, by
   `Kernel.indexKey_val`, `Kernel.Foot.Pre.taken_lt`, `Kernel.Foot.Pre.base_val` and
   `Kernel.Foot.Pre.gep_node`), at block 21's entry valuation along `[4, 21]` from the thread's
   entry valuation on every memory of `Kernel.Foot.Keeps` at `(· = k)` (the start's memory
   among them, `Kernel.Foot.Keeps.refl`). There, block 21's loads (nodes 3 and 5) and its
   `fadd` (node 6) are 32-bit words (`vadd_loads21`, `vadd_fadd21`: `Kernel.Foot.load_words`),
   its effects run (`vadd_run21`: `Kernel.Foot.walk_run`, `Kernel.Foot.store_vals`), and so
   `RetWith.of_tree`'s premise `hE` holds at the path `[4, 21, 31]` for every predicate that
   holds of the memory block 21's run gives (`vadd_ret21`); with `Kernel.Foot.guard_of_foot`,
   every path's `PathGuard`, so a path to `ret` (`vadd_ret`). Done too: the registers' values along
   a path, `Kernel.chaseReg_lastWith` and `Kernel.resolve_lastWith`, the index's value
   along a path, `Kernel.isGidx_eval` and `Kernel.indexKey_eval`, each scalar's argument in its
   registers at the start (`Kernel.launchArgs_kept`, `Kernel.start_args_at`,
   `Kernel.Foot.Pre.scalar_regs`; a count whose parameter has `byval` refused), and the guard
   and the `getelementptr`'s address of route step 2 (MojoProof/Kernels/Foot.lean,
   MojoProof/Kernels/FootLaunch.lean, MojoProof/Kernels/FootEval.lean,
   MojoProof/Kernels/FootRun.lean);
   vector_addition's `F` computed by it (`vaddF_of`, its value `vaddF_eq` by evaluation), the
   mutants it refuses or bounds (`footOf_mutant`, `footOf_i8`, `footOf_copy128`,
   `footOf_align8`, `footOf_sub`, `footOf_tid256`, `footOf_noundef`, `footOf_space3`,
   `footOf_phi`, `copy_whole`, `footOf_i1`, `footOf_zero`, `footOf_inv_store`, `footOf_flag`),
   the arguments the field `attrs` refuses and accepts (`fnR_count5`, `fnR_count3`,
   `attrs_ptr_kept`), the launches its launch test refuses (`launch_wide`,
   `launch_long`), the index's value at vector_addition's block 21 (`vadd_index_eval`,
   `vadd_index21_eval`), the count's register at the start (`vaddF_regs`, `vaddF_scalar_regs`)
   and a count with `byval` refused (`footOf_byval_count`), and a full satisfying launch,
   arguments and memory of the computed `F`, every field proved at two unrelated launches by
   evaluation, with the start at both and the four refusals above
   (MojoProof/Kernels/VaddFoot.lean, MojoProofTest/Foot.lean, MojoProofTest/FootRun.lean).
   The bounds' soundness over the summaries' terms (route step 2) is `Kernel.Foot.acc_ptr`'s, and
   the trace's form of the race check (route step 3) `Kernel.Foot.Accs.of_foot`'s. The start's
   lemma is proved: the register `launchArgs` installs for a
   parameter that is not `byval` is its argument itself at every memory that keeps the caller's
   blocks (`Kernel.launchArgs_kept`; `LaunchArg`, MojoProof/Sym/Start.lean:362, says only that
   `withAttrs` gives it at some memory, and `attrs` makes it the argument there), so each
   register naming a scalar's parameter holds the scalar's argument in each thread's start frame
   (`Kernel.Foot.Pre.scalar_regs`), the register premise of `Kernel.defd_eval` and
   `Kernel.condDef_eval` (`Kernel.Foot.Pre.regs`; the second makes a branch condition
   `Kernel.condDef` reads an `i1` word when it has a value, and `Kernel.condDef_val` gives the
   value). Also left of the loads: a
   load of a buffer that a path also writes may read bytes a store of the thread put there,
   which `F.Pre`'s `data` does not cover (`Kernel.dataTy_load` gives a defined value on the
   caller's data bytes only; a store of a pointer, of `undef` or of `poison` there and a later
   load of its cell would give a value `Layout.decode` refuses, or one that is not defined), so
   `footOf` refuses a store at a type that is no data type (a pointer, `<8 x i1>`) and a store of
   a value `Kernel.defV` does not read as defined (`undef`, `poison`, a zero of another type;
   MojoProofTest/FootObl.lean, MojoProofTest/FootGuard.lean),
   and the invariant of route step 1 is to carry that the cells a thread wrote hold the encoding
   of a defined value of a data type (a store of a word at an integer or float type keeps every
   block's data bytes, `Mem.store_dataBytes` with `Kernel.encode_word_data`, at vector_addition's
   `store float`, `vadd_store_data`; a store's value encodes at its type at a run where no
   buffer is both read and written, `Kernel.Foot.store_vals`). The load node of an element of a
   buffer, read, written or both, is a defined value under two premises
   (`Kernel.Foot.ElemAt.load`, MojoProof/Kernels/FootPtr.lean; its memory
   fact `Kernel.Foot.Pre.load_data`, MojoProof/Kernels/FootVals.lean, at vector_addition's output
   after a store of a float word, `vadd_store_load_out`): the memory has the caller's block but
   for its bytes, and those bytes over the extent are data (`Mem.DataBytes`). A buffer only read
   meets both from `Kernel.Foot.Keeps` at the start and after stores into other buffers
   (`Kernel.Foot.Keeps.read_block`, `Kernel.Foot.walk_keeps`; `Kernel.Foot.ElemAt.load_ro`); one
   also written does not, since `Kernel.Foot.Keeps` lets its bytes be any, `poison` among them:
   that invariant is left.
   A copy's load at a run reads the start's encoding of the argument, so that the base
   `Kernel.bufParam` reads (the first field of that load, `Kernel.bufParam_some`) holds the
   argument's pointer (`Kernel.Foot.Pre.base_at`, MojoProof/Kernels/FootAt.lean): the round trip of
   `Layout.encode` and `Layout.decode` at the copy's type is proved at every codec of it
   (`Kernel.copyLoad_round`; at vector_addition's three copies at every pointer, with
   `Layout.Codec.ptrArg`, `vadd_copy_round`), and `F.Pre`'s `byval` asks it of every `byval`
   argument (`Kernel.Foot.Pre.copy_round`). At fea1c6ff `byval` asked only that the argument
   encode, which a struct with a `poison` tail does at vector_addition's copy type, though it is in
   no codec's image and its bytes decode to another value (`poison_not_pre`: such
   arguments meet no `vaddF.Pre` now). The domain is narrowed: the general fix, that decoding an
   encoded argument at a type whose first field is a pointer keeps that pointer, so that every
   argument that encodes would do, is not proved (it needs `Layout.decode` to give a value on
   every encoding, through every type). The load gives the argument at a thread's entry
   valuation on every memory with the thread's own blocks of the start (`Kernel.copyLoad_start`,
   from that round trip, `Grid.start_arg` and `Mem.load_byval`; `vaddW_copy`, from
   `vaddF_pre23`), and the `extractvalue` of its first field the buffer's pointer at every
   block of the path (`Kernel.Foot.Pre.base_val`); `Kernel.bufParam` takes a copy's load in the path's first
   block only, which reads the thread's entry memory, and `Kernel.Foot.Keeps` keeps the thread's
   copies in it.
   `Kernel.taken`'s `phi` case is unreachable
   from `footOf`, which refuses those exits first, and stays until the register lemmas have
   theirs.
3. `Kernel.safe_of_foot` from `Kernel.sound_of_paths`, `RetWith.of_tree`,
   `Kernel.Foot.Pre.start` and `Kernel.Safe.of_sound`; its first instance vector_addition at
   every launch of `F.launch` and every arguments and memory of `F.Pre` (each of which starts,
   `Kernel.Foot.Pre.start`, given the module's premises, which vector_addition's module meets by
   evaluation), with `vaddS.safe_at` and `vadd_safe` as its tests.
   Done of it: the two lemmas on the path a thread does not take, `PathGuard.of_walk_ne` and
   `WalkWith.next_eq` (MojoProof/Sym/PathTree.lean; at vector_addition, `vadd_other0`). The
   composition itself, `Kernel.Safe` from the two checks, the start and an invariant along which
   every path meets `PathGuard` and the path a thread walks leaves the next invariant, with the
   final trace race-free, is `Kernel.safe_of_tree` (MojoProof/Kernels/FootSafe.lean), and over
   every footprint, from the kernel's step alone, `Kernel.Foot.safe_of_step`
   (MojoProof/Kernels/FootInv.lean: the invariant `Kernel.Foot.H_of_step`'s, its final traces
   race-free and keeping their promises by `Kernel.Foot.Accs.racy_kept` where the written
   buffers' indices are injective). Its one instance is vector_addition at every launch of
   `vaddF.launch` and every arguments and memory of `vaddF.Pre` (MojoProof/Kernels/VaddFoot.lean,
   `vadd_safe_tree`, `Kernel.safe_of_foot_ro` at `vaddF`). `Kernel.safe_of_foot`
   (MojoProof/Kernels/FootStep.lean) is `safe_of_step` at the start `Kernel.Foot.Pre.start` and
   the step `Kernel.Foot.step_of_foot`, for every footprint, from `F.Pre`, the footprint's
   summaries, the module's premises (`hf`, `hg`, `hfn`, `hsh`) and the guards `hG`;
   `Kernel.safe_of_foot_ro` is it with `hG` from `Kernel.Foot.guard_of_foot`.

**What it would reach**, measured by a probe of each kernel, not tracked (the kernel's first
block outside the fragment at the `alloca` flag off and on, then `kernelLoops` at the headers of
`cutPoints` and both path checkers):

- vector_addition: 2 paths, no loop; its writes `out[i]` for `i < n` and reads `a[i]`, `b[i]`.
  Its `F.Pre` would be `Map2.Pre` with the data-bytes field `data` for `Holds`. The first instance,
  the theorem at every launch of its file by a `mojo_safe` mode that computes `F`, is not built:
  `vadd_safe` (MojoProofTest/SafeVadd.lean), the same conclusion from the kernel's specification,
  and `vaddS.safe_at` at one launch would be its tests.
- The 64 rows of the sweep's `_fcrs_to_krsc` kernels (`cudnn_filter_fcrs_to_krsc_<type>_<n>` of
  12 of Modular's conv test files, `<type>` bfloat16, float16 or float32, `<n>` 1 or 8) are not
  covered: no footprint of theirs is computed and no bound below is proved. Each kernel has 4
  blocks in the fragment and 2 derived paths, no loop, which both checkers accept; `footOf`
  computes none, since their offsets go through `udiv` and `urem`: thread
  `i := ctaid.x * 256 + tid.x` writes `p1[i]` for `i < p4` and reads `p0[j]`,
  `j := (i / P) * P + (i mod P mod p2) * p3 + i mod P / p2` with `P := p2 * p3`, and at `<n>` 8
  writes `p1[8 i … 8 i + 7]` and reads `p0[j + k p3]` for `k ≤ 7`, `j` at `8 i` (the two
  `bfloat16` files of test_conv_sm100_flux). A footprint would also need the launch test
  `ntid.x ≤ 256` and `nctaid.x ≤ 2 ^ 24`, since `i` is an `i32` with no flags: at
  `nctaid.x = 2 ^ 24 + 1`, `ntid.x = 1` and `p4 = 1`, a valid launch, CTAs 0 and `2 ^ 24` both
  write `p1[0]`; and at `<n>` 8 its own extent of `p0`, `⌈8 p4 / P⌉ * P + 7 p3` elements, since
  the guard tests `i`, not `8 i` (at `p2 = p3 = 1` and `p4 = 2` thread 1 reads `p0[8]` to
  `p0[15]`). Their rows stop at the witness (the witness step's round below).
- The naive matmul at its Mojo 1.3.0.dev2026112705 files (MojoProofTest/Nightly.lean): 7 blocks,
  one loop, in the fragment, 1 path and 1 chain derived and accepted (`naiveRun`). The statement
  above has no loops; a loop's offsets change with the round, so its footprint needs the trip
  count and the chain's case (`Kernel.sound_of_chainsAt`), after the loop clause's design
  (docs/proofs/loop.md).
- gemv_kernel at those files: block 0 is outside the fragment at its first statement, an
  `alloca`, with the flag off, and at a warp shuffle (`shfl.sync.idx`) with it on. gevm_kernel:
  block 3 at a barrier (`barrier.cta.sync.aligned.all`). Neither is reached.

### The index bound of read-only buffers

A library theorem for every program, not a kernel theorem; `Kernel.accOf` does not read it
yet. `Kernel.idxUb` (MojoProof/Kernels/FootIdx.lean) bounds an integer operand of a path's block
by a term of the arguments (`Kernel.Bnd`), with obligations, each a term below a power of 2
(`Kernel.IdxBnd`, `Holds`, `Ok`), by the rules of the module's doc: literals, parameters, `range`
calls, `add` and `mul` that do not wrap, `udiv` and `urem` by a divisor kept nonzero, casts, the
remainder `x - (x / d) * d` (`Kernel.remBnd`) and a guard `x < b`. `Kernel.idxUb_holds`
(MojoProof/Kernels/FootIdxEval.lean): when the path's blocks do not exit through `phi`s (`hx`),
its integer parameters' registers hold their arguments (`hreg`) and its guards hold (`hg`), an
operand the bound covers is at most the bound at the arguments whenever its obligations hold.
MojoProofTest/FootIdx.lean: 4a6ca6ec's read index is at most 221183; fcrs's is `⌈n / d⌉ * d - 1`
and `n - 1` at its launches; 32fd60cf's equals the brute-force maximum at 36 argument lists.

## The kinds table

roadmap/llvm-ir/kinds.tsv: the header `theorem\tprogram\tentry\tkind\twitness`, then one row per
soundness term of each theorem of roadmap/llvm-ir/programs.tsv (`MojoProof.Sem.Kernel.Sound`,
`Kernel.Safe`, or `MojoProof.Core.Kernel.Sound` at `MojoProof.Sem.sig`; each conjunct of a conjunction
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
roadmap/kernels/universe.tsv (written by scripts/kernel_universe.py: a launch of `Q.f` or `Self.f`,
`Q` followed through the launching file's aliases, each alias read where the alias before it is
bound, cites `f` in the body of struct `Q` or of an `__extension Q`, and an unqualified name a free
function, or a function nested in the function around the launch (a nested function is cited only
there, never as a fallback elsewhere), an alias's unqualified target being looked up where the alias
is bound; every `comptime`, `alias` or `var` declaration binds its name, a parenthesized name
`(K[...])` read as `K` and any other value the scanner does not read as no function; an alias of a
conditional expression is not followed; only `.mojo` files are scanned for launches; 478 kernels at
modular/modular@483e1348, the commit the sweep compiles, which the table checks), and tries the
spec-free theorem at each.

1. **Order** (`safe_sweep.py order`): the `.mojo` files under the two directories, the files that
   launch a universe function by name in an `enqueue_function[...]` (not a function the file
   defines itself; the launched name read as the call graph reads it, below) or reach one in the
   call graph first, the smaller files first within each
   group. The call graph (`Graph`) is static, over the test files and the library modules their
   imports reach, its functions each file's top-level functions, its structs' and traits' methods,
   and each function nested in another, a node of its own `<function>/<name>` (`/<name>` again one
   deeper) whose calls and launches are on a chain only through a call, a launch or a mention of it
   (a bare name whose nearest binding is that nested function, called or passed as a value, as
   `unswitch(c, f)` or `ctx.execution_time(f, n)`; in a body that launches it, the launch) (a line
   that begins inside brackets opened on an earlier line, such as a signature's `) raises:` or a
   struct header's `](Trait):`, continues that line whatever its indent): a test reaches a function
   when a chain of calls from its entry ends at a launch of it (the entry: the file's top-level
   `main` and, when `main` runs the pinned testing module's discovery, the `test_` functions it
   selects; a file with no `main` has no entry and reaches nothing, a source candidate, and a
   `suite.test[f]()` registration is not read as an entry) (an `enqueue_function[`,
   its kernel's name on the same or a later line, read through its nearest binding: the innermost
   scope that holds the launch and binds the name, else the file's top level, never an exited nested
   function's or another function's lines, nor the body of a `struct` or `trait` that does not hold
   the launch: a binding there is a member, read only through its type (`T.m` for the file's one
   type `T`, `Self.m` inside it), and a bare member name in a method is not followed; an alias found
   there (`comptime`, `alias` or `var`, or a parametric alias `comptime name[...] = target`, its
   parameter list on any number of lines) has its target read again by the same rule at the alias's
   line, in the alias's scope, a target `S[...].m` read as `S.m`, so an alias of an alias is
   followed and the launch's parameters and locals do not bind it; a parametric alias whose target
   begins with one of its own parameters (`comptime K[T: S] = T.run`) is not followed (the order
   step prints how many launches it leaves), and a nearest binding that is the one function of that
   name nested directly in the scope that binds it is followed to that function (a node
   `<function>/<name>`); any other nearest binding that is no alias (a parameter, a local, a
   function nested deeper, two nested functions of one name) leaves the launch unresolved), and a
   call the graph cannot resolve (a method; a name bound on the call's line: a parameter, a local, a
   `for`, `comptime for` or `with` target, a nested function other than the one its nearest binding
   is, of the calling function or of the nested function the line is in, even one that shadows an
   import, a nested function's parameters and locals being bound on its own lines only; an
   overloaded name of which no definition binds the call's arguments by their count and keywords, or
   one of whose definitions' signatures is not read (when one or more bind them and every signature
   is read, the call is of each definition that binds them, a node `<name>#<k>` each: the arguments'
   types, which would tell two apart, are not read, so a reach through a call that two or more bind
   may be one the compile never takes; the order step counts those calls; a required
   parameter is bound only by a positional argument or a keyword of its own name that the signature
   allows, so a keyword that `**kwargs` absorbs binds none of the named parameters and `f(x=v)`
   leaves the positional-only `x` of `f(x, /, **kwargs)` unbound; a signature is read across spaces
   and line breaks between the name, its `[...]` and its `(...)`); a name from
   outside the trees) is counted and never followed; a call `S[...].f(...)` is read as `S.f`, and a
   call `T.f(...)` whose first component no scope binds, through the file's alias `T` of `S[...]`
   (read as a launch's alias is) as `S.f`, `S` being the struct's name in the file that defines it
   (after `from pkg import S as T`, `T[N].f()` is pkg's `S.f`, also through a module that re-exports
   `S` under another name), and max/kernels/src/graph_compiler and max/mojo are package roots
   (graph_compiler's packages, such as `builtin_kernels`, and max/mojo's `max`, imported by their
   own names; a path under max/kernels/src, its graph_compiler or max/mojo is read from the library
   tree, `--lib`, by every step that finds a file or finds it absent (the graph, the witness, keep,
   table, the replay and the credit), and order.tsv's format line records these roots, compared at
   replay, so a `*` import of `max.gpu`
   is decided by the pinned modules' text when they are there, and is a module of no file read,
   which may bind any name, when they are not). The first target is read from the path: an
   AMD or Apple test is not compiled; Blackwell (`sm_100a`), Hopper, its TMA and clusters, and the
   multistage GEMM (`sm_90a`); `sm_80` otherwise. Each `reaches` entry of order.tsv is
   `name@path:line`, the line of the definition reached, or `name@path:-` when the function reached
   is no universe definition at that path (another function of the name there), followed by `?` when
   no chain to it is of must-edges (calls and launches sure to run each time their caller runs; a
   may-edge is one under an `if`, `for`, `while`, `with` (but a `with` of one call, as below) or
   `try` suite, in a short-circuit operand, after a `return` or `raise` (a `raise` statement's own
   calls, its error's construction among them, are calls of the body before it), a call two or more
   overloads bind, or a `test_` function the pinned runner may not run; a `test_` function the
   pinned runner discovers is reached through main's sure chain to the runner's statement
   (`TestSuite.discover_tests[__functions_in_module()]().run()`); its pinned call in the row's
   condition is the discovery's return, `TestSuite.discover_tests` (which registers the tests
   before any runs, suite.mojo :504), not the run's, which returns only after every test ran;
   the condition names the test's selection, a fifth kind of item, "the runner runs these
   tests, its command-line filters (suite.mojo :651, :657 at modular 483e1348) skipping none:
   test_k at f.mojo:L", and the tests the runner
   runs before it, in `__functions_in_module()`'s order (declaration order: suite.mojo :486-499
   and the loop :656 at modular 483e1348), as a fourth kind of item, "these earlier tests
   terminate: test_a at f.mojo:L, ...", every other selected test when that order is not
   determined (the loop catches an earlier test's raising, :665, not its running forever); an
   edge is an invocation,
   the name followed by its `[...]` parameters and its `(...)` arguments within one logical
   statement, one rule every scan of calls reads, and a name not invoked, a function value that
   escapes, is a may-edge; a sure edge is reached when every earlier call of its body, in evaluation
   order (the calls in a call's arguments, left to right and innermost first, before the call
   itself, each keyed by the offset after its argument list), returns normally; each call has one of
   four completions (scripts/sweep_complete.py's `completion`, the one rule the graph's sure spans,
   `halts` and the witness reader read): it returns when it resolves to one body with no `raise` and
   no `while` on any path whose every call returns or is pinned (a least fixed point, so a recursion
   is not read as returning); it never returns when it is the pinned `abort` or a function each path
   of whose body ends at a `raise`, a `while True` with no `break` or `return`, or such a call (the
   greatest fixed point over the functions its calls reach), which ends its caller's sure span, the
   call itself sure; it is pinned when it is the pinned library's (a function of a pinned file at
   its digest, a constructor or method of the pinned `DeviceContext`, `DeviceBuffer` or `HostBuffer`
   (host_buffer.mojo of the dispatch directory: element read and write, length, pointer and span),
   `Dim`, `TileTensor`, `row_major`, `Idx`, the standard library's casts, `print`, `range`,
   `ceildiv` and std.random's `seed` and `rand`, each by the pin check at its digest), and the span
   goes on under the condition that it returns normally, which the row's credit names; any other
   call is of unknown completion (one that raises under an `if`, the reader deciding no branch of a
   callee; a call the step does not resolve; a method of a value of no pinned type; a call of a
   call's result), and the edges after it are may-edges; a statement's implicit calls are calls of
   its body too, each after the calls of its operands (scripts/sweep_implicit.py's `forms`: a
   subscript, `__getitem__`, or `__setitem__` after the right side's calls and an update's
   method, the assigned value one of its operands; a binary, comparison, membership or unary
   operator; an
   augmented assignment; the truth of an `if`, `elif` or `while` condition and of an operand of
   `not`, `and`, `or` or a conditional expression; a `for` loop's iteration, its iterable's
   `__iter__` and then the iterator's `__next__`; a list, dict or set
   literal): one returns when every operand is constant (a literal, a `comptime` or `alias` name, a
   compile-time parameter, a type's or a function's name; an imported name is what its module's
   file binds it to at its top level, followed through that file's re-export: a `var` a value,
   a `comptime` or `alias` name a constant, a definition, a type, or a name of a module of no
   file read a type's name), and so do both of a `for` over the pinned `range`; a `for`'s
   `__next__` returns where its `__iter__` returns and is otherwise of unknown completion (the
   iterator's type is not read); one whose receiver is a value of the pinned `DeviceContext`,
   `DeviceBuffer` or
   `HostBuffer`; or an `Int`: a binding or a parameter, compile-time or run-time, declared `Int`; a
   run-time binding of an integer literal or of an `Int` expression; a `comptime` or `alias` name of
   an integer literal, or of an `Int` expression with an `Int` name in it; a `for` target over the
   pinned `range` each of whose arguments is an `Int` expression. The `Int` is the pinned
   `Scalar[DType.int]` of std/simd.mojo, whose operators it reads, an integer literal being an `Int`
   by int_literal.mojo's `@__nonmaterializable(Int)`. An `Int` expression is a group of such `Int`
   values, at least one, and integer literals under operators each of whose methods simd.mojo
   declares `-> Self` (`+`, `-`, `*`, `//`, `%`, the shifts and the bit operators), with no call but
   the pinned `ceildiv` of two of them (std/math/math.mojo :104, an `Int` where an argument is one):
   `(h + 2 - 3)`, `ceildiv(h + s, 4)`. An integer literal on the left of an `Int` value is that
   value's reflected method: `2 * x` is `x.__rmul__(2)` (simd.mojo :2004), as `IntLiteral.__mul__`
   takes only an `IntLiteral` (int_literal.mojo :183). The receiver may also be a value of a pinned
   float cast (`BFloat16`, `Float16`, `Float32` or `Float64` of the prelude, each a `Scalar` of the
   pinned SIMD, simd.mojo :218-224) whose other operand is such a value or a literal, which SIMD's
   implicit constructors from `FloatLiteral` and `IntLiteral` (simd.mojo :1103-1104 and :944-945,
   neither `raises`) make of the cast's type; an `Int` is not one. The other operands must be pinned
   values or integer constants (an integer literal, a `comptime` or `alias` name of one, or a group
   of one or more of them by `+`, `-`, `*`, `//`, `%`, the shifts and the bit operators; brackets
   alone, `()`, are a value, no constant), a buffer's setter taking a pinned float cast's result
   as its value too (`hb[i] = Float32(x)`: `HostBuffer.__setitem__` takes a `Scalar[dtype]`,
   host_buffer.mojo :229 at modular 483e1348); a float constant is not one of an `Int`'s, so
   `h * F` with `comptime F = 1.5` is of unknown completion. Such a call is pinned
   (`ctx.__eq__`, `hb[i] = v`, `h * w`, `(h + 2 - 3) // s`, `x + 1 < 2`, `Float64(i) * 0.5`, each
   named in the row's condition). A binary operator's left operand is the longest run before it of
   operands under operators that bind tighter, or equally tight and left associative, by Mojo's
   precedence (its manual's table, Mojo/docs/site/manual/operators.mdx :409-430 at modular 483e1348;
   scripts/sweep_implicit.py's `PREC`). So `cout * 9 * cin` is `(cout * 9) * cin`, named
   `(cout * 9).__mul__`, and `x + 1 < 2` is `(x + 1) < 2`, named `(x + 1).__lt__`. `**` groups from
   the right. The comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`, with `in` and `is` at their level)
   chain, `a < b <= c` being the two comparisons `a < b` and `b <= c`. A comparison's result is no
   `Int`, and an integer literal on a comparison's left (`2 < h`) is of unknown completion. Any
   other call is of unknown completion (`d[k]` of a `Dict` raises on a missing key, dict.mojo :891
   at modular 483e1348). The reader reads no type for a binding of an expression under `/`, a
   `comptime` expression of literals alone (an `IntLiteral`) as an `Int`'s operand, the result of a
   float operation (`(Float64(i) * 0.5) * 2`), or a float cast times an `Int`; a destructor, a copy
   or a move, an implicit conversion, a `with` statement's
   `__exit__`, unpacking and an attribute's accessor are not scanned (T3); a `with` statement of one
   call runs its suite at the `with`'s level, its manager's call and that value's `__enter__` each a
   call of the body (the pinned `DeviceContext`'s `__enter__`, device_context.mojo :968 and :989 at
   modular 483e1348, returns `self^` and raises nothing, a pinned call), and a one-line `with` suite
   stays under the `with`; the compiled suite of a `comptime if` on the pinned `has_accelerator` is
   sure where its header is, read only when the name resolves where it is read to the pinned
   definition at its file's digest (True in every compile of the sweep, each of which names a target
   accelerator: tools/mojoc.sh passes `--target-accelerator`); a name of `from m import n` reaches
   the module's definition of it, else the submodule `n.mojo` or `n/__init__.mojo` of a package `m`
   only when `m`'s `__init__.mojo` is sure not to bind `n` (no file of `m` read, or no definition,
   type, alias or import of `n` there, every star import of it of a module of a file read, and
   every star import of each such file in turn), else the
   binding is unresolved, by one rule the resolver and the import closure read; a source candidate's
   refusal names the first four may-edge sites of its chains, each with its kind and its file and
   line (each occurrence classified as must or may before the sites are counted), and counts the
   rest by kind, and a may-edge in the compiled suite of a decided `comptime if` is named by its own
   kind or by the statement outside it); keep reads a reach as evidence only through must-edges, and
   a reach `:-` never as a reach of a universe definition. The `own` column records each launch of a
   function of the file's own as `name:line:offset`, `name:-:-` for a name the file defines twice or
   more, followed by `?` when no chain to it is of must-edges. order.tsv's third line is its format
   line (format 6, with the commit of the universe.tsv the step read and the order step's code
   revision, `producer`: the SHA-256 of the lines `path<TAB>sha256` over sweep_order.py (the step's
   decisions: the directories it lists, the rows' order and cells), sweep_graph.py, sweep_credit.py
   and the scripts modules they import, the first 16 hex digits); keep, the table and the witness
   step refuse an order.tsv without it, of another format, of another universe.tsv or of another
   producer revision, saying to run order again. Each distinct chain is written once, as a `# chain`
   line, and an entry names it by number.
2. **Compile** (`safe_sweep.py compile`): one file at a time with tools/mojoc.sh (the per-kernel
   `.nvptx.ll` files of the corpus's form) and `-I` the test's directory, into a directory named by
   the test's path, one generation per commit (so a new order moves no output), until the round's
   budget is spent, first the files whose rows end in a failure whose log names a newer target,
   then those with no rows; a compile that fails on a constraint naming a newer NVIDIA target (SM90
   or SM100 by number, Hopper, Blackwell, a cluster launch), or with an LLVM `Cannot select:
   intrinsic` of an instruction PTX ISA 9.5's Target ISA Notes put at sm_90 or higher
   (`fence.proxy.tensormap::generic`, §9.7.15.4; `mbarrier.arrive.expect_tx`, §9.7.15.16.16), is
   compiled again at that target, `sm_90a` or `sm_100a`, while each failure names a newer one, each
   attempt a row; a file's attempts write into a new directory, `out/<the path's
   key>/<generation>`, which no committed row names, and its rows are committed by one `os.replace`
   of compile.tsv whose new rows (and its earlier rows, their logs copied there) name that
   directory; the directories no row names are removed only after it and at a run's start, before
   any log is read, so after any stop every committed row names an existing directory whose log is
   that row's, and every reader (the retry rule, keep, table) reads a row's own directory; at the
   budget's end or on a SIGTERM (which the step's handler only records, and the step acts on within
   a second, before each commit and after the last commit and its report, then exits 143) the
   running compile is ended with every process it started, and leaves no row and no output; a
   SIGTERM before a file's commit commits no row of it, and one during or after the last commit
   keeps the committed rows and the run is recorded as stopped (exit 143 in compile_runs.tsv); the
   reporting cutoff is the step's last look for a SIGTERM, after the run's last line of
   compile_runs.tsv: one during the write of a line of exit 0 adds a second line of the run, exit
   143, one to a run already recorded as stopped or failed is printed, and one after the cutoff ends
   the process by the signal; the step sets back, as it ends, the signal mask it found
   (`pthread_sigmask`), so a caller that entered with SIGTERM blocked gets it back blocked, and a
   SIGTERM that mask blocks is the caller's: the step never takes it, and it stays pending;
   every compile's session is ended when it returns; before each, the available memory and the
   box's load are read and recorded, and the compile waits while either is out of bounds. Each row
   of the state's compile.tsv records mojo's exit status (the last `mojoc.sh: mojo exit` line of
   the compile's log; `-` when it has none), whether the attempt built (the status is 0 and the
   host `.ll` and every listed per-kernel file are there), the seconds, the peak resident set and,
   for an attempt that built, the emitted kernels (`-` for one that failed); a compile.tsv of the
   earlier columns, whose exit said whether mojo emitted the host file, is rewritten once by
   `safe_sweep.py statuses`, its rows with no status line marked `host` and read as before; each
   run appends its start, end and counts to compile_runs.tsv; the step resumes at the files whose
   rows do not end in a final attempt (one that built, or failed with no newer target named by a
   constraint or an unselectable intrinsic). Every step that writes the state (order, compile,
   statuses, versions, keep, attempt) or reads it whole (table, corpus) holds the state's writer
   lock, an exclusive non-blocking `flock` on `<state>/writer.lock`, from before it reads or
   removes anything to its end; a second step on the same state exits 1 having done nothing, so the
   temporary names (`compile.tsv.new`, ...) are one writer's. The migration to versioned
   directories (`safe_sweep.py versions`) leaves out every row of a file one of whose rows has no
   log, or which built and lacks, or has empty, its host file `<stem>.ll` or a listed per-kernel
   file there (`required`: the one list of the files a row needs, which the compile step checks too,
   so a built row lacking one is compiled again), says so and removes the file's directory, so the
   next compile
   compiles that file as one
   with no rows. Each compile hashes its inputs: the bytes of the test, of every file the test's
   imports can name (mojo resolves an import from `-I <the test's directory>`, its importable files
   and packages, and the library modules from the compiler's own packages, not from a source tree),
   and the toolchain's distributions, packages and compiler files: the file the venv's `bin/mojo`
   resolves to (`launcher`; mojoc.sh runs `$MOJO`, which must be that file), and, the venv's
   `bin/mojo` being a Python script, its interpreter (`interpreter`, the file its first line names,
   resolved) and the modules of the `mojo` package it imports (`entry`: `from mojo._entrypoints
   import exec_mojo`, and that module's `mojo/_package_root.py` and `mojo/run.py`; `exec_mojo`
   runs the driver `modular/bin/mojo`, `run.py`'s default under the package root), read from the
   script and the modules (`launcher_files`), the venv's `pyvenv.cfg`, the rest of the `mojo`
   package, the driver and the other files of `modular/bin/` and of `modular/lib/` outside the
   packages. It compiles a read-only copy of the test and those files (`compile-inputs.*` in the
   state), hashes them again after each attempt, and refuses the compile, writing no row, when they
   moved (`inputs changed during the compile`), when it names no toolchain (`toolchain -`:
   `$MOJO` unset or naming no mojo; mojoc.sh's own default is never used), when `$MOJO` is a
   relative path (mojoc.sh runs it after `cd` into the output directory) or does not resolve to
   its venv's `bin/mojo` (another launcher, in the same `bin` directory or not: what it runs is
   not read, so it is refused rather than named), when the launcher is a script that imports no
   module of the `mojo` package or names its interpreter through `env`, when its first line names
   an interpreter outside its venv's `bin` or passes it an option (`-E`, `-I`, `-P` and the rest:
   `shebang_lines`), when that interpreter, asked as the launcher runs it in the compile's
   environment, runs in another mode than the compile's (its flags, its bytecode cache prefix, a
   `sitecustomize`) or would import an entry module from another file or by another loader than
   the source loader (`site_lines`: a sourceless, zip or frozen origin is refused, not hashed),
   when a `MODULAR_` variable is set, and when an attempt that built (mojo's status 0, its
   per-kernel files there) left no copy of the test in its output directory (`no source copy`:
   mojoc.sh's `cp "$SRC" "$OUT/"`, its line 9) or one at other bytes than the test's. It writes
   `compile.deps` beside its outputs: the input lines, the source copy's digest (`source`) and the
   digest of each IR file it emitted (`scripts/sweep_deps.py`'s docstring). Keep and the
   table refuse a missing compile table, an order.tsv with no `# read` line, a compile with no
   record, one of an earlier format (format 2, with no launcher or source copy digests, and
   before it no compiler or IR digests: an earlier compile's, or the removed legacy step's), a
   built compile's record whose source copy is not its test's bytes, and one whose inputs or IR
   files are not those now (`compile it again`); the table also refuses a kept row whose source
   has no built compile or whose digest is no IR file's of that compile (`deps_changed`, the check
   a step that reads kept rows calls). The
   compile step compiles each such file again and, for a built one, appends to the new record the
   two compiles' digests of each IR file (the reproduction). A kept file of a compile made before
   the record is credited only when the new compile emitted the same bytes (its digest an `ir`
   line of the new record); the host file can differ, as it holds the path of the copy mojoc.sh
   compiled (in the attempt's directory) for its error messages.
3. **Keep** (`safe_sweep.py keep`): each per-kernel file a built attempt (mojo's status 0, its host
   file and every listed per-kernel file there) emitted whose one
   `ptx_kernel` is a specialization of a universe function (its name is the function's name or
   starts with it and `_`, the longest such name, unless an `@__name` template below of a function
   of another name matches the whole name with more literal characters than that name has and no
   template of that name matches as many, when the template rule decides (`mha_bmm0_…` is
   `_bmm0_bs`'s, `t"mha_bmm0_{q_type}_{p_type}_{ragged}"`, not `mha`'s); or, for a name the compiler
   cut short (the module's name, `_`, the start of the function's name, then `6A` and the compiler's
   other parameter codes, then `_` and a 16-digit hexadecimal hash at its end), the one function of
   all those the module's source file defines, launched or not, whose name begins with the cut part,
   or else the longest of their names that, followed by `_`, begins the cut part (a name the
   compiler cut in the function's parameters), when it is a universe function; none when two do or
   the module has no source file; or, when neither rule credits one, the one function of the
   universe's modules whose `@__name` template (a `@__name(…)` decorator in the code (not in a
   comment or a string) whose argument is one string literal (`"…"`, `'…'`, `t"…"` or `t'…'`, not
   triple-quoted) or two or more side by side, read as their concatenation, on one line or several,
   with comments between them, optionally followed by a comma, each placeholder `{…}` of a t-string
   (it ends at the `}` of its own bracket depth, its string literals read whole, so `{"_gated" if
   gated else ""}` is one placeholder) standing for any text, none included, then `_` and 8
   hexadecimal digits; any other argument (a call, a `+` of strings, a triple-quoted string) gives
   no template; a function's decorators are the lines at its indent that begin with `@`, with their
   continuations, above its `def` (the def or fn line and the name, its `(` or `[` after spaces or
   on a later line): inside a decorator's open brackets every line continues it (a blank or
   comment-only one included) and only its closing bracket ends it; outside brackets the scan stops
   at a blank or comment-only line, at a line that is no decorator at the def's indent, and at
   another function's body) matches the whole name, among those that match the one
   with the most literal characters, when it is a universe function), unless a function of the test
   file explains the name as well (`keep_credit`: `explains` counts the characters of the name each
   rule reads literally: the function's name for the first rule, the text before the cut for a cut
   name whose module is the function's file, the literal text of its best whole-matching template;
   the test file's function wins when it explains more, or as much under a candidate's very name,
   while as much under another name gives ambiguous rows; a test file at the library function's path
   is that module, credited with its path), and, for a kernel the first rule credits to one function
   by its name alone, unless the test file neither reaches the name at that path (order.tsv's
   reaches) nor imports it from there (the name, a star or the whole module), one file per sha256.
   kept.tsv's columns are `file, source, function, kernel, sha256, arch, path, line` (`KEPT_COLS`),
   `line` being the line of the definition the kernel specializes (`def_line`: the name's one
   definition at the path; of two or more in one file, the one whose `@__name` template matches the
   kernel's name with the most literal characters, else the one the test file reaches at its line
   through must-edges only; else none, and a row per definition in ambiguous.tsv), and `path` being
   the source file of the function the kernel is credited to: the one function the rule matched,
   else the one path among those functions that the test file imports the name from (a module
   imported whole among them) when the test file reaches the name at that path or at no path, else
   the one that order.tsv says the test file reaches; an import of one path and a reach of only
   another decide nothing; a kernel whose path none of these decides is written to ambiguous.tsv,
   one row per candidate. The table and the corpus step read `path` and refuse a kept.tsv without
   it, or with a row at `-` (run `keep` again). A kernel that no universe function is credited with,
   whose cut name two or more functions of its module begin with, or which two or more functions'
   templates match alike, or that a function of the test file explains as well under another name,
   or under the very name when the call graph has the test file reach the name at no one of the
   candidates' paths through must-edges (a must-reach at exactly one credits the library function
   there; an import is no evidence, the file's own definition taking the name), or that the first
   rule alone credits to one function the test file neither reaches nor imports, or whose path none
   of the rules above decides, is written to ambiguous.tsv
   (`file, source, function, path, kernel, why, line`: one row per such universe definition, `line`
   universe.tsv's, `-` with function `-`; `why` one of `two or more functions match its name alike`,
   `a function of the compiled file matches its name as well`, `the file neither reaches nor imports
   the one function of its name`, `the imports name one path and the reaches others`, `neither the
   imports nor the reaches decide among the paths`, `the compiled file defines a function of its
   name too, and reaches no one library one` (a reach through a may-edge, a call two or more
   overloads bind, is none), `the compiled file launches its own function of its name too, and
   nothing in its name tells which it specializes` (order.tsv's `own`: a must-reach of the library's
   function then decides nothing), `the file reaches a function of its name at the path that is no
   universe definition, and nothing in its name tells which it specializes` (a reach `:-`, unless a
   template of a universe definition of the name matches the kernel), `two or more definitions of
   its function's name in one file, and nothing tells which of them it specializes`), and a kernel
   that no rule credits and no rule names
   two or more functions for, and that no function of the test file explains, one row with function
   and path `-` and why `no function matches its name` (a kernel credited to no function), and the
   table reports it apart (step 6). Both files carry one generation on their second line (`#
   generation <id>`, the digest of both files' rows, then the commit of the universe.tsv the step
   read): they are written to new names and renamed,
   kept.tsv first, so a stop leaves the earlier pair, or a pair of two generations that the table
   refuses. The attempt runs at every kept file. Of them, the smallest for each (library path,
   function, test file) triple, kept.tsv's `path`, `function` and `source` goes to the corpus
   (`safe_sweep.py corpus`, by `corpus.py add --root tests/sweep`): the directory tests/sweep/ (the
   step adds files only when every kept file's bytes hash to kept.tsv's sha256; else it names each
   such file, adds nothing and exits 1), with a manifest of its own (tests/sweep/MANIFEST.tsv,
   checked by `corpus.py check --root tests/sweep`), so that the gate's `#mojo_corpus`, which reads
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
   launch, arguments and memory, but the attempt itself chooses no launch, arguments and memory at
   which the admission holds, so its outcome stays `automation failure`; the witness step (step 5)
   chooses the test's own launch. The attempt proves no theorem and finds no counterexample: it
   measures how far the automation gets without a specification, and only step 5's kernel-checked
   theorem makes a row `proved`. The kernel attempted is the kept row's
   `kernel`, the entry, by its name among the file's `ptx_kernel` functions; when the importer
   accepts the file and the name is none of them, the step fails closed as for a stale digest,
   and no other kernel of the file is attempted in its place. An attempt is keyed by the file's
   sha256, the kernel and the checker revision (`safe_sweep.py revision`): the first 16
   hexadecimal digits of a
   SHA-256 digest of scripts/SafeSweep.lean and the source of every module it imports,
   transitively (the importer, the block checker, the spec-free mode and everything they
   import, the packages' modules included, each at the source Lake builds it from; the
   toolchain's modules not, pinned by lean-toolchain), with lean-toolchain and
   lake-manifest.json. It is a digest of the sources, not a
   commit: an uncommitted change is a new revision too. The step first hashes every kept file (in
   Python): when a file is missing or its digest is not the one its kept.tsv row records, it names
   each such file, starts nothing, writes nothing and exits 1, since the row's function, kernel and
   corpus pick describe the bytes that were kept, so the keep step runs again first. A row of the
   state's attempts.tsv (`file, sha256, kernel, revision, outcome, reason`) is reused only at the
   file's digest, its kernel and the revision; at another revision the file is attempted again, and
   a row of the older five-column format (no kernel) is dropped. The step runs as `safe_sweep.py
   attempt <state> <kept> --workers <k>` (at most 8) in a directory of the run's own
   (`<state>/attempt_runs/<time>.<pid>.<n>`, made under the writer lock, with a copy of attempts.tsv
   and a kept.tsv of the rows with no reusable attempt alone, kept afterwards with the workers'
   logs): `min(k, rows)` fresh `lake env lean --run scripts/SafeSweep.lean <run> <kept> <revision>
   <i>/<k>` processes, each in a session of its own, worker `i` taking every `k`-th of those rows,
   and none when every row is reused (a run of 0 attempts in 0 workers). Each worker reads each of
   its files once and attempts the bytes it read, hashing them again: a file changed after the
   step's hash fails the worker, the step exits 1 and publishes nothing. Such a worker first cuts
   its shard back to the header line (scripts/SafeSweep.lean, `attemptAll`), so no merge can read a
   row of a rejected shard, and hashes the rest of its files, attempting none of them, so that its
   error names each changed file. A worker writes each row to its shard as its attempt completes;
   the command merges that run's shards (each read as bytes, cut after its last line break, then
   decoded, so a worker ended inside a multi-byte character leaves its complete rows), and no
   other's, but a missing shard and the shard of a worker the step last saw ended by a failure of
   its own (an exit status other than 0 that is no signal's end, a stale input among them; the
   statuses are read before the step ends the sessions), each skipped with a line saying so, on a
   SIGTERM as on a normal end, into the state's attempts.tsv (through `attempts.tsv.new` and a
   rename) and appends `revision, tree, attempts, workers, seconds` to the state's runs.tsv, the
   tree being the commit it ran at (`git rev-parse HEAD`, with ` (uncommitted changes)` when a
   tracked file differs). After the merge it reconciles the kept rows it attempted against the
   merged rows at the revision, and prints, for each worker with any, `worker i/k: N of its M kept
   rows have no attempt at revision REV: <files>`. On a normal end with any such row it records the
   run and exits 3 (`INCOMPLETE`; 2 is its usage error); with none, 0. A run chain must treat 3 as
   incomplete (run the attempt step again: it attempts only the rows with no attempt at the
   revision), 143 as stopped (the complete rows are merged; run it again), 1 as failed (nothing
   merged) and 0 as complete. Its SIGTERM handler only records the signal; the step looks for one
   each second while its workers run and once after the last exits. A SIGTERM up to then ends the
   workers' sessions, merges the rows they completed (but those of a worker that had failed by
   itself), prints the rows still missing as above, records the run and exits 143, so the next run
   attempts the rest; one after that look changes only the exit, 143. On an exception it ends the
   workers' sessions and raises, and when a worker fails with no SIGTERM it exits 1: in both cases
   attempts.tsv is unchanged and no run is recorded.
5. **Witness** (`safe_sweep.py witness <src> <state> --lib <lib> --limit <s> --max-threads <n>
   --wrap <cmd>`, scripts/sweep_witness.py; the theorems by `lake env lean --run
   scripts/SafeSweep.lean --theorems <state> <files>`): for each row of `the mode applies` the
   witness is the enqueue call its test reaches, with its arguments: the grid and block of the
   `enqueue_function` (or of
   another launching method of the pinned `DeviceContext`, each listed with its line in
   device_context.mojo, a compiled handle's `enqueue_function(f, …)` read through the
   `compile_function[k, …]` of its last binding before the call (an assignment, an `as`, or a
   `for`, `comptime for` or `@parameter for` target, which binds no compiled kernel); a launching
   method's name is a launch only where its statement invokes it; a method of a launching name, or a
   `compile_*`, the list does not hold is refused) that launches the kernel, in the test or in the
   library file that defines it, its buffers (element type and count) and its integers, evaluated at
   the test's own values; the source is read with comments and string contents blanked; a name is
   the one binding that reaches its use (the enclosing block, the enclosing function's assignments
   and parameters, then the module); a parameter is the argument of each call that reaches the
   launch, in its file, in the test and in the file of each wrapper through which order.tsv's call
   graph has the test reach the function (its `reaches` column), each file checked against its read
   digest, up to 5 calls deep (the deepest chain a kept row of the 483e1348 mode reaches: at 5 each
   of the 96 reads as at 16); every call of the launcher in those files is read, each use of its
   name resolved where it is written by the scope rule (to the launcher, followed; to another
   definition, skipped, a method call only on a receiver whose struct the step resolves; to no one
   definition, the row unresolved, the site named), and calls that give different launches leave it
   unresolved; a launcher's calls of itself are no path: each parameter one passes on by its own
   name (positionally or as `n=n`), denoting the launcher's parameter, unwritten before the call and
   passed to no mutating parameter, keeps the outer call's value, and any other parameter of the
   call is unresolved where it is read, with the call named; an incomplete call path (a function
   used as a value, a qualified call such as `wrappers.launcher(…)`, an import of the launcher under
   another name, a call the step cannot close) is unresolved, with the path named; the launches are
   read from the definition at the kept row's path and line (the function defined there; a launch's
   kernel name bound to a definition through the launching file's own definitions, imports and
   re-exports, over the files order.tsv read, each import in its own scope (the innermost enclosing
   function's or type's imports, then each enclosing function's or type's, then the module's, one
   set of scopes for named and `*` imports, a type's import binding in its methods too: a binding of
   a name in a scope (`import other as a`, `var a = 0`) hides there each outer import of it and of a
   path through it, so `a.b.k` resolves through the inner `a` or is unresolved; a sibling function's
   import binds nothing at the launch; two or more imports of the name in one scope of different
   targets leave the launch unresolved, named, and one target imported twice is one binding; an
   import in a branch suite binds inside that suite only; the nearest binding of the name at the use
   (an import, alias or declaration, a parameter of an enclosing function or struct, a
   with/for/except/walrus/case target, a definition) is taken before it is expanded, by every
   resolver (the grid and block, a buffer's size, the kernel, a callee's convention, the builtin
   names, the receiver's type); an import of a module no file is read of, or read without the name,
   is unresolved and named, and a parameter is its instantiation at the followed call or unresolved;
   an explicit import beside a `*` import of a module that may bind the name (one of which no file
   is read may bind any) is two bindings, unresolved, naming both): `from m import k [as j]`,
   `import m [as j]` with a dotted `m.k`, a module's top-level value alias of a name (`comptime j =
   k`, `alias j = m.k`, followed only when its whole value is a name, to the name it denotes (a
   conditional, an operator, a call or a parenthesized value binds it unread), its right side
   resolved in the alias's own scope; every `comptime`, `alias` or `var` declaration binds its name,
   and one bound with a value the step does not read to one name (`(k)`, a call, an expression, a
   tuple, none), bound twice, beside an import, to another value or in a cycle leaves the launch
   unresolved, named), a package's `__init__.mojo`, relative imports and `*` imports; a launch bound
   to another definition is not counted, and one that names a present file order.tsv records no read
   of, or a module of no file read, is unresolved, named), and the wrappers are those of order.tsv's
   `reaches` entries of that name, path and line (order.tsv's format 6: each wrapper a node is
   reached through is its own entry, with the wrapper's file, function and definition line and its
   may-edge mark from the chains through that wrapper only, then its chain: every other file than
   the test's and the wrapper's that holds a function on a chain through that wrapper to a launch of
   the node; another format or producer revision is refused), the test's file, each selected
   wrapper's file and every file its chain names read, and every launch of the definition in each
   file read counts, and every call of a launching function there, on a chain from the test or not
   (a call the graph does not follow, a function passed as a value or a callee no file read defines,
   may reach any of them); a launch in another file of the test's import closure is read too when a
   call on a chain from the test's entry is one the graph does not resolve (a method, a callee from
   outside the trees, a local, an alias), and must give the same launch, else the row is unresolved,
   the file named; when every call on every chain from the entry is resolved, no other file's
   launcher can run and the closure is not read (its absent probes are in the row's `read` as
   `path=-`, checked absent at replay); a row is credited only on a chain from the test's entry, at
   the witness and at replay; with the launches of each, through must-edges only (an entry at
   another known definition line of the name is set apart; an entry with no line, `:-`, or a
   may-edge to the row's line leaves the row unresolved); a launch whose kernel the step does not
   resolve to a definition and that may be the function (a qualified name ending in its name, any
   dotted name bound to no definition, an expression that is no name, a parameter, a value, an
   import alias, a name a `*` import may bind) leaves the row unresolved, named; a row whose test,
   definition file or selected wrapper's file is missing is unresolved, and the credit requires each
   of them read; when more than one file read launches the kernel, the row is credited only when
   every one gives the same launch; a call in a file the step does not read is unseen; integers
   carry their types, and a cast or fixed-width operation out of its type's range is unresolved, not
   wrapped; `ceildiv`, the integer casts (`Int`, `UInt`, `Int8` to `Int64`, `UInt8` to `UInt64`),
   `print`, `range` and std.random's `seed` and `rand` are the pinned standard library's only where
   the binding the scope rule resolves at the use leads to the pinned file: for the casts, `print`
   and `range`, the prelude's (Mojo/stdlib/std/prelude/__init__.mojo), so no binding, import,
   definition or parameter of the name reaches the use and no `*` import may bind it; for `ceildiv`,
   the import that binds it at the use is `from std.math import ceildiv` (std/math/__init__.mojo and
   math.mojo); for `seed` and `rand`, `from std.random import seed` or `rand`, no `as`
   (std/random/__init__.mojo, whose one re-export line binds each from .random, and random.mojo, its
   top-level definitions and their read conventions); `Int`'s methods the pinned std/simd.mojo's
   (`Int` defined once as `Scalar[DType.int]`, `Scalar` once of length 1, each of the eleven
   operators an `Int` expression is read under declared `-> Self` on its line) with
   std/builtin/int_literal.mojo; `range` only reads its arguments, each of the six overloads of
   std/builtin/range.mojo taking them by read; each file at its pinned SHA-256 under `--lib`, read
   at each run (else the step is refused), and any other binding of these names unresolved, named; a
   tuple declaration is unresolved; an argument of a parameter declared an integer type is cast as
   the declaration's binding of that type's name resolves it; a prelude name or DType imported only
   in a sibling function is the builtin at a use outside it; `grid_dim=Dim(...)` and
   `block_dim=Dim(...)` are read as dimensions only where the import that binds Dim at the use is
   the pinned max.gpu.host's (max/mojo/max/gpu/host/_legacy/dim.mojo e904e012…), else unresolved,
   naming Dim; every name read by its pinned meaning (these, the pinned types, `DeviceContext` and
   its methods) goes through one check: the binding at the use reaches the pinned file at its path
   and SHA-256, else the row is unresolved, the file reached named; every scope is a span of
   character offsets (a function's body from its signature's colon to its end, a one-line suite to
   the end of its statement, a block and a loop by their extents), so a use is in a scope by its
   offset, not its line; the source is read as logical statements: a line break inside brackets
   joins a statement or header across lines, each statement after a `;` outside brackets is read as
   a statement of its own, and a write after a compound header's colon (`if c: ref r = n`, one after
   `comptime` or `@parameter`, and the headers of `struct`, `trait`, `match`, `case`, `guard` and
   `__extension`) as one on its own line; a `case` pattern's names are writes; every other write to
   a name that reaches its use (a binding or loop by reference, `[var] ref x = e` or `for ref x in
   e`, which writes every name `e` names, the alias not followed; an augmented assignment such as
   `<<=`, an assignment the step does not parse whole (a tuple or chained target, a target of nested
   brackets, one after a compound statement's colon: a write of each name of its targets), a field
   or element write, a `for` or `as` target, a transfer `^`, a method call on or with a bound name,
   unless the receiver is bound once to the pinned library's `DeviceContext` or `DeviceBuffer` and
   the pinned definition takes that parameter by read, an argument to a `mut`, `inout`, `owned`,
   `var`, `deinit` or `ref` parameter, a mutable name passed to a function where not every
   definition the call resolves to takes it by read (every argument read: the name alone, grouped or
   by keyword, by that parameter's convention; any other expression naming it, an attribute, an
   index, a call or a conditional, a write unless that parameter is read-only; an argument whose
   brackets do not balance, or a call whose parentheses do not close, holding it, a write; an
   argument list after a callee the step does not resolve to one definition, a parenthesized
   expression, a call's result, a subscript or a lambda among them, is a call, and an argument
   naming it a write) (the convention read from each resolved definition, never another file's of
   that name; the pinned TileTensor's constructor only where TileTensor is the pinned one)) is
   unresolved, with the write named (each pinned overload's conventions are read from its
   definition); an argument past a function's positional parameters is its variadic parameter's, a
   write when that one is `mut`, and a parameter after a variadic one is bound only by keyword (else
   its default); a launch keyword other than `grid_dim` and `block_dim` (`attributes`,
   `execution_config`, `shared_mem_bytes`, …) is unresolved before any argument is read, with the
   keyword named: the theorem's launch has no dynamic shared memory, cluster or other launch option;
   `as_imm()` and `as_unsafe_any_origin()` are views of the same allocation only on the kinds the
   pinned library defines them for, `_raw` only where the name resolves to the pinned definition
   (max/kernels/src/nn/indexer_candidates.mojo, by its definition digest), and a sub-buffer's offset
   and count are elements of the view's own dtype, its extent in bytes within the parent's (beyond
   them, unresolved); where `TileTensor`, `row_major` and `Idx` (and `LayoutTensor` and `Layout`)
   are the pinned library's (an import the step sees binds the name in the file and reaches the
   pinned file at its SHA-256 through the imports and re-exports: `row_major`
   max/kernels/src/layout/layout.mojo 19a546c4fd71159b…, `TileTensor` tile_tensor.mojo
   6648200ecfbaf660…, `Idx` coord.mojo f105bab7e3d63284…; a name no import binds, or with a
   definition, binding, parameter or `*` import of it in the file, is unresolved), a TileTensor's
   `reshape(row_major(…))` is its allocation with the layout's runtime shape and then its strides
   but the last (the pinned `TileTensor.reshape`: the same storage under the layout given), and a
   layout of dimensions known at compile time and at run time, a tensor's layout (followed through
   each of its bindings, a binding met twice a cycle; a bare `row_major(a, b, ...)` read as its
   dimensions) of any form other than `row_major(...)` and `row_major[...]()`, a LayoutTensor's
   reshape and the other overloads are unresolved; two arguments of one allocation, or a view at an
   offset, are unresolved (`Witness.mem` gives each argument its own block at offset 0); an
   allocation is `enqueue_create_buffer` and a launch is `enqueue_function` only on a receiver bound
   to the pinned `DeviceContext` (a user type's method of that name, or a `DeviceContext` imported
   from another module, is unresolved), imported, by the import that binds the name at the use by
   the scope rule (a sibling function's import binds nothing there; a `*` import that may bind it
   leaves the launch unresolved), through max/mojo/max/gpu/host/__init__.mojo or
   device_context.mojo, each at its pinned SHA-256 and read at each run to re-export both types from
   their pinned files by one import (else the step is refused); a dtype is read from the width table
   only where `DType` and the dtype's name are the builtins (a binding, import, definition or
   parameter of either in the file, or a `*` import that may bind it, one of a module of no file
   read or of a file that binds the name in any statement of a line, itself or through its own `*`
   imports, leaves it unresolved); the table is derived at each run from the pinned prelude
   (Mojo/stdlib/std/prelude/__init__.mojo, SHA-256 90ee75b5c3d73f1c…) and dtype.mojo
   (Mojo/stdlib/std/builtin/dtype.mojo, 4273edc5df55b987…) under `--lib`, never copied; a value the
   step cannot evaluate is unresolved, with the expression named, never guessed. The theorem is
   generated, not written: `mojo_safe n := P fn at L args (Witness.mem P.layout bufs ro)
   Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)`
   (MojoProof/Kernels/Witness.lean: one global block of zero cells per buffer, read-only when its
   flag in `ro` is `true`, and its two premises for every list of buffers and flags; a buffer's
   flag is set when `Kernel.footOf` gives the kernel a footprint in which the buffer is only read,
   and no flag is written otherwise), the arguments built from the importer's parameter types,
   after the file's `mojo_import` an `example` that pins the imported program's digest to the kept
   file's (`rfl`: a check of the file with its IR and its manifest row both replaced fails), and a
   comment that says where the launch came from (the test's, read by the witness step, or one
   supplied by hand: the generator's origin argument), `#print axioms` pinned to `propext`,
   `Classical.choice` and `Quot.sound`. Each file is checked by the toolchain's `lean` (not `lake
   env`, which may build), run on a read-only snapshot of what the check reads with `LEAN_PATH` set
   to the snapshot's directories, under the time limit, and `<state>/proofs.tsv` records the
   outcome: `proved` only when the check's wrapper exits 0, its fresh log (named by the theorem's
   digest and a nonce) ends with no error and holds the file's completion record (`witness check
   complete: <name> <digest>`, printed by the file's last command only when the theorem is in the
   environment with no axiom beyond the three), else `automation failure` with the reason
   (unresolved; a witness that does not fit the parameters; the admission false at the witness, with
   `Kernel.firstFail`'s obligation; over the time limit, with the sizes and the seconds; ended by
   the memory cap); above `--max-threads` threads, `not checked`, with the cutoff. Each credited
   row's witness.tsv line is followed by a `# condition` line (`# condition`, sha256, kernel, text):
   "the test reaches this enqueue call with these arguments if these pinned calls return normally",
   then the pinned calls on the chain to its enqueue call, each by name, file and line, or "the test
   reaches this enqueue call with these arguments on a chain that passes no pinned call (an empty
   condition)"; and by a `# launch` line (`# launch`, sha256, kernel, text): the enqueue call
   (callee, file and line; each enqueue call on the chains that is a must-edge of its body, so none
   after a call not shown to return) and the line of its overload in device_context.mojo at modular
   483e1348 with the lines of its declared `raises` and its documented raising (:2703, :2726, :2772
   for `enqueue_function[f](...)`; :2544, :2557, :2592 for a compiled handle's `enqueue_function(f,
   ...)`), then "the test makes this enqueue request at this grid and block; the witness observes
   neither the kernel's submission nor its completion, and the call can raise after submitting it".
   A proved row's reason in proofs.tsv carries both texts, and the summary counts the proved rows
   under pinned calls, those of an empty condition, and those whose launch line names their enqueue
   call. Each row records the checker's identity too (`checker`: the SHA-256 of the lines
   `path<TAB>sha256` of the check's `lean` binary and of each shared library `ldd` lists for it;
   `ldd` runs in the directory the check runs in, with its environment, and the step refuses when
   `LD_LIBRARY_PATH` holds an empty or non-absolute entry, its entries split at `:` and at `;` as
   the loader splits them); a stored `proved` row is kept at a replay only when the running
   checker's identity is the row's, else it is checked again, both digests named. A `proved` row is
   `Kernel.Safe` at that one launch, those arguments, that memory, one address choice and one
   oracle (with `Kernel.Sound` for `Kernel.Apart` when the admission proved it; on the footprint's
   route its `n.safe_at` is an instance of `n.fam`, and there is no `n.apart`): the kernel safe at
   the test's geometry and sizes with zero-filled memory, the buffers it only reads read-only, not
   at the test's data. The step is refused, nothing checked, when `deps_changed` refuses the state's
   compile evidence (as keep and table) or order.tsv is missing, and when `--lib` does not hold the
   pinned library's device_context.mojo and device_buffer.mojo
   (max/mojo/max/_driver/max_license/device_context_dispatch/), and the prelude and dtype.mojo
   above, at their pinned SHA-256: the conventions of the `DeviceContext` and `DeviceBuffer` methods
   the step reads are derived from those files at each run, and a read method's definition the step
   does not read whole (a parameter not `[convention] [*]name[: type]`, a first parameter not
   `self`, a definition off the struct's member indentation, the struct defined twice, a method not
   defined) refuses the step too; before each check the theorem's imports must be built from their
   sources (`lake build --no-build`), else the row is refused unchecked. Each proofs row records the
   digests of the sources it read, of its witness, of its theorem's import closure (the source of
   every module the theorem imports, transitively, of the repository and of the packages
   lake-manifest.json lists, each the file Lake builds the module from: under the one directory of
   Lake's source path (`lake env`'s `LEAN_SRC_PATH`, each library's package and source directory as
   its lakefile gives them) that holds the module's first component, its imports those of its header
   as Lean's own header parser reads it (`Lean.parseImports'`, the function Lake reads a module's
   imports with; SweepImports.lean's `--headers`, one process for the closure); and lean-toolchain
   and lake-manifest.json, which pin the toolchain's modules, whose sources are not hashed; a module
   no directory or two hold, one of a directory in no listed package, one whose source is missing,
   or a header the parser refuses or the step's own reading (`header`, a cross-check) reads apart
   refuses the row unchecked) and of every file Lean's loader may read for every module the check
   loads (its `.olean`, and its `.olean.server`, `.olean.private`, `.ir.sig` and `.ir` when there:
   Lean v4.36.0's `readModuleDataPartsOfMod` and `readIRPartsOfMod`; the repository's, the listed
   packages' and the toolchain's: the build directories of `lake env`'s `LEAN_PATH` at the
   repository, in its order, each package's of the workspace and then the toolchain's `lib/lean`, so
   a directory under `.lake/packages` that the manifest does not list is not among them, and one of
   the path in no listed package refuses the row). The modules are the compiled closure: each
   module's imports are read with Lean from its `.olean` (scripts/SweepImports.lean: `findOLean`
   over the build directories, then the `imports` of `readModuleData`), not from its source, from
   the theorem's header's (read by Lean's header parser, `Init` among them unless the file is a
   prelude), again for each row; each module's `.olean` is that of the one build directory holding
   its first component, as Lean searches its path, and its source must be under the package that
   build directory is under (a module's source and the files the loader reads for it are one
   package's; a build directory is read as the package's whose directory holds it, as Lake's default
   `buildDir` (.lake/build) is, so a package whose `buildDir` is configured outside its own
   directory has its modules refused, the rule named, never credited). Before the check those files
   and the theorem file are copied (by reflink where the file system allows, else byte for byte)
   into a new directory `snapshot-…` under the state, with Lake's record of each repository and
   package module (its `.trace` and each file's `.hash`), every file of it hashed and every file and
   directory of it made read-only, and the loader files' digest the row records is taken from the
   snapshot's bytes. Each loader file of the repository's and the packages' is then compared with
   Lake's record of the build that wrote it: its hash by Lake's own function
   (`Lake.computeBinFileHash`, which `Lake.computeArtifact` calls through `fetchFileHash` as a
   module's build ends; SweepImports.lean's `--record`) must be the one its module's `.trace` names
   among its `outputs`, and its `.hash` file's when there, else the row is refused unchecked; a file
   the trace names no hash for passes only when Lean's loader does not read it (an `.olean.server`
   or `.olean.private` beside a non-`module`'s `.olean`, an `.ir` with no `.ir.sig` beside it)
   (`lake build --no-build` reads the `.hash` files, not the outputs, so it accepts an `.olean` of
   another build put in place with its record as it was). With `lake build --no-build` that makes
   each such file the one Lake wrote at the build of the sources now, up to Lake's hash (64 bits,
   not a cryptographic one: a stale file or another build's is told apart, not one made to collide;
   a writer with the owner's rights can write a matching file and record, docs/TRUST.md T24); the
   toolchain's modules have no such record. The check reads only the snapshot, which is removed
   after it (made writable by its owner, then that one directory removed). After the check the
   closure, the tree's loader files and their records are read and hashed again, no digest reused: a
   difference, a file that cannot be read, or one that appears or disappears, refuses the row as
   changed during the check (what the check read is no longer the tree's); a change put back before
   the check ends leaves the row as recorded, since the check read the snapshot's bytes, those of
   the digest recorded. Then every file of the snapshot is hashed again: one whose bytes differ, or
   one that appears, disappears or cannot be read, refuses the row (its owner can make a snapshot
   file writable, so what the check read need not be what was hashed); a write undone between the
   two hashes is not seen (T24). A module whose `.olean` is missing or that Lean cannot read, held
   by two build directories, or whose source is another package's than its build directory, refuses
   the row unchecked. The row also records the witness reader's revision (the digest of every file
   the step's snapshot holds and runs: sweep_run.py (the process's program), sweep_witness.py,
   sweep_proofs.py, sweep_closure.py, sweep_credit.py, sweep_graph.py, sweep_deps.py, sweep_files.py
   and the repository modules they import, SafeSweep.lean, SweepImports.lean, lean-toolchain and
   lake-manifest.json), the kept row's source, function, path and definition line, and the wrappers
   order.tsv's `reaches` cell selected (`via`) and the files on the row's chains that cell selects,
   each with its digest (`selected`, the definition's file's membership included); the table counts
   it only at its checker revision (which follows the generated header's imports) and while its
   theorem file, those sources, that witness, that closure, those loader files, that reader, that
   kept row, that selection and that selected file set are unchanged and a fresh read of order.tsv's
   `reaches` cell (its entries and their may-edge marks) still selects it, and each module candidate
   it read as no file is still none, else `check again`. The witness command copies its code (the
   files of the reader's revision above) into a new read-only directory and runs the step there in a
   new Python process (`-I -B -S`: no site initialization, so no `.pth` file or `sitecustomize`
   runs) whose program is the snapshot's sweep_run.py, which, before the step and again before it
   writes, refuses the run, nothing checked, when a module of the reader's in `sys.modules` was
   loaded from a file outside the snapshot, so the reader's revision and the theorems' generator are
   those of the bytes it runs; the revision is taken before the step reads a source and again before
   witness.tsv and proofs.tsv are written; a difference refuses the run (`the reader changed during
   the run`), with nothing written, or with witness.tsv and theorems.tsv put back and proofs.tsv not
   written. Every run on the 96 from ed788103 to 5fea04c5 proved the same one row: vector_addition
   of max/examples/gpu-functions at its example's geometry and sizes (2 blocks of 5 threads) with
   zero-filled memory, `safe_vector_addition_vector_addition6A6A_793e5fe36a195e73` in
   MojoProofTest/SweepWitness.lean. The runs before cc6c616c (at 3758541e, ed788103, b84b98c6,
   18ffe476, 2493d62d, 715d7bf9, 5f89b04b and 4dcc853c), with their revisions, times, snapshots and
   the moves of the rows' first stops, are in this file's history (`git log -p
   docs/proofs/safe.md`). Since 4dcc853c the reader reads a chained comparison's operands after its
   first comparison as conditional, a comparison's right operand to its precedence, a float cast's
   dtype (an operator between two float dtypes is refused), `()` as no `Int`, the `HostBuffer` rule
   only when the allocator call is the whole initializer, and a `for` loop's targets only before its
   `in`. At cc6c616c (checker revision `2a84196d56804f74`, which moved with
   `MojoProof.Core.keyMerge`'s and `addClock`'s bodies; witness reader `305e3946923b601f` and the
   order step's code `aacbaff9ebabe848`, which moved with the reader's fixes; `--max-threads` 320;
   the order step 9:23.17, the witness step 10:11.01), no row gained or lost a credit: the same row
   is proved, 89 rows are source candidates and 5 have no chain, and witness.tsv's condition and
   launch lines are the run at 4dcc853c's. 31 rows' first stops moved (listed in this file's
   history).

   At 5fea04c5 (the same revisions, `--max-threads` 480; 12-05) no outcome and no first stop moved,
   and gpu-intro's vector_addition (IR 4343bce2, 1,024 threads) was not checked. At 0f9061c3
   (checker revision `e6afdecc7a033874`, witness reader `273487be59bcaec4`, which moved with the
   read-only flags; `--max-threads` 1024; the order step 12:47.57, the witness step 15:08.61; 12-05)
   one outcome moved: 4343bce2 is proved at `launch2 4 1 256 1` with three buffers of 1,000 zeros,
   its two inputs read-only, on the footprint's route (18.04 s, 4.23 GB); 793e5fe3 too (8.31 s,
   3.49 GB). No first stop moved.
6. **Table** (`safe_sweep.py table … [--files <dir>]`): roadmap/kernels/sweep.tsv, one row per
   (universe definition: function, source path and line; test file, specialization, sha256) with its
   outcome and reason (columns `function, path, line, file, …`; the header counts the rows and the
   definitions (function, path, line)); it first hashes each kept file under `<dir>` (default
   `<state>/kept`) and, as the attempt step, writes nothing and exits 1 when one's bytes have
   another digest than kept.tsv records. The outcome is that of the attempt at the row's sha256, its
   kernel and the current revision (else `not attempted at revision <revision>`), and a last column
   `theorem`: the theorems a test module supplies for the row's digest and kernel, `T (witness W)`,
   or `-`. A theorem is supplied when it is of kind `safe` in roadmap/llvm-ir/kinds.tsv at that
   program and entry with a witness (not `-`), its programs.tsv row has the row's sha256 and the
   row's kernel as entry, and witnesses.tsv has a witness of it with the check (`apart`) that
   observes a run of that row's program at that entry (the table's `program` and `entry` columns);
   so a theorem about two kernels of one file whose witness runs one, or that is `safe` at one and
   `correct` at the other, is supplied at that kernel's row only. The elaborated environment's
   tables are read, never a module's text, so a `mojo_safe` in a comment supplies nothing. The
   outcome and the theorem are two columns and neither overrides the other: a file whose attempt
   fails and that has a supplied theorem is reported as both. The header names the tree the table
   was written at and the files compiled in all (compile.tsv's paths) and by the last compile run
   (compile_runs.tsv), and says what its rows count: the rows; the kept files' rows (one per kept
   file and kernel), those attempted at the current checker revision by outcome, with the trees
   runs.tsv records for the attempt step at that revision (`a tree runs.tsv does not record` for a
   state with no such row), and those not attempted at it; the rows of no kept file, by outcome; and
   the kept files' rows the `theorem` column annotates, by outcome, each also counted at its outcome
   (an annotation, not an outcome). A test file that launches a function and was not compiled this
   round, is an AMD or Apple test by its path or by its compile log (the log's first constraint note
   names an AMD or Apple target and no NVIDIA one), built and emitted a specialization keep credits
   to no function (ambiguous.tsv names it: `the file built at <arch> and emitted a specialization
   keep credits to no function, why: <whys>`, its rows' whys in keep's order, or
   `no why recorded (a keep step before the column)`; the header counts these rows by why, a row
   once per why it gives), or kernels keep credits to no function (`the file built at <arch> and
   emitted N kernel(s) credited to no function`), or no kernel keep could credit to it or leave
   uncredited at its target, failed at a target older than the one its log's constraint or
   unselectable intrinsic names, its compile there still to come, or was ended by mojoc.sh's timeout
   (exit 124) or killed (exit 137, as at the memory cap) or left no status line (`not compiled`,
   each with its own reason), or failed to compile otherwise (`the file does not build`, with the
   compiler's first error line, or `mojo exited 0 but its host file or a per-kernel file is
   missing`), and a function that no compiled file specializes and no listed file launches by name
   (`no test launches it`), get a row too, its reason saying whether a listed file reaches it in the
   static call graph of the tests and the library (`scripts/sweep_graph.py`, `Graph`: a chain of
   calls in the source, unresolved calls counted and never followed) and, if so, the most advanced
   status of those files (they built and emitted a specialization keep credits to no function, with
   the whys as above, built and emitted kernels credited to no function, built and emitted no
   specialization of it, did not build, failed at an older target than their constraint names, or
   were not compiled), with the first few and their wrappers. A function is keyed by its source
   path, its name and its definition's line: universe.tsv has 15 names of two or more functions (the
   two `_bmm0_bs` of the attention kernels, `mha.mojo` and `mha_cross.mojo`, among them), and a test
   file's launch of such a name is of the function of the module it imports the name from (or
   imports whole), or of none when its imports do not say which; a kept file's row is at the path
   kept.tsv records, and a launch row at no decided path is not called "emitted no specialization of
   it" when the file emitted an uncredited kernel of that name. A direct launch (a `reaches` entry
   through no wrapper) is a launch of the definition at its line only; a launch that does not tell
   which of two or more definitions of the name at the path it is gives a row of each, its reason
   ending `(the file launches the name, and nothing tells which of its two or more definitions at
   the path: a row for each)`, which the header counts; and a launch of a function that is no
   universe definition (`:-`) is one of none. The table refuses a universe.tsv whose commit is not
   the sweep's source commit (its `commit` argument), an order.tsv keep would refuse, a state whose
   keep step wrote no ambiguous.tsv, a pair of which either file has no generation line (written
   before generations: the keep step runs again once), a pair of two generations, and a pair of a
   keep step at another universe.tsv or at none recorded.

The table is the round's measurement: a row's outcome is `proved` only by step 5's theorem,
checked by Lean at that row's launch (proofs.tsv, its text under the state's theorems/ by digest),
and the Lean theorems it names are those of its `theorem` column, in MojoProofTest/Safe*.lean or
MojoProofTest/Sweep*.lean (both vector_additions' in MojoProofTest/SweepWitness.lean).

## The sweep's counts

These counts continue the sweep section of [What is proved](../proved.md).

627 of the automation failures are files whose first gap is a loop (154 specializations of
`matmul_kernel_naive`, 99 of `naive_grouped_matmul_kernel`, 65 of `_cumsum_serial_kernel`, 61 of
`matmul_kernel_naive_epilogue_fn`, and others), each `a loop at block %<h>; the walk mode applies`:
every block summarizes with `fmul contract` on and `alloca` off, and `coversTable` accepts the
summaries. That is the premise of `Kernel.safe_of_walks` on the kernel's side only: the attempt
evaluates no walk and chooses no launch, arguments, memory or fuel, so none of the 627 is proved.

436 more have collective calls (432 with a loop), and every block passes the per-thread block
checker (the segment checker at the calls): no theorem of the mode is automated for collective
calls, so none of them is proved either.

The witness observes neither the kernel's submission nor its completion, and the enqueue call can
raise after submitting it (its overload, device_context.mojo:2703 at modular 483e1348, is declared
`raises` at :2726 and documents its raising at :2772; the CUDA context submits at
MLRT/lib/Driver/DeviceContext/CUDA/CUDADeviceContext.cpp:1709 and in its synchronous mode then
checks the stream at :1711, which can fail; witness.tsv's `# launch` line); of the other 95, one
reaches its launch and is proved (gpu-intro's vector_addition, in [What is
proved](../proved.md)), and the launch of 94 is unresolved: in 89 every chain of calls from the
test's entry to the launch has a may-edge (a call that need not run each time its caller runs),
which gives no credit (the first stops of the 90 such rows at the earlier reader `f56364a55f86b713`:
in 55 a written call of unknown completion, 29 of them of the pinned library the reader's tables do
not hold, 22 a test's own checking helper and 4 a test's own function whose body holds an implicit
call of unknown completion; in 33 an implicit call on a value of no pinned type, an `Int`'s operator
(`__mul__`, `__add__`, `__sub__`) or a host buffer's store `buf[i] = x` (`__setitem__`); in 2 a call
under a `for`; the reader since then also reads `HostBuffer`'s accessors, `Int`'s operators on `Int`
operands and integer literals, `comptime` and `alias` literals and std.random's `seed` and `rand`
(53 rows' first stops moved, none to a launch it reads), then the comparisons by precedence, the
bindings and compile-time parameters of `Int` expressions, `for` targets over their range, the
pinned `ceildiv`, an integer literal on an `Int`'s left and a pinned float cast's operators (28 more
moved, one to its launch), then six fixes that moved no row's first stop).

The other 5 of the 94 have no chain of calls from the test's entry to a launch. The other 217 rows
have no kept file: 24 not compiled, 193 that no test launches (round 15: 26 and 193; the tree's
universe.tsv has 478 kernels at modular/modular@483e1348, the commit the sweep compiles). 2 supplied
theorems (`MojoProofTest.SweepSafe.bitonicT.apart`, `bitonicF.apart`, at one launch, at
`Kernel.SepChoice`, with the address check) annotate two of the automation-failure rows; they are
not outcomes.

A call of a `grid_controls` function (1,340 files), a branch to a block with `phi`s (1,300), `sub`
with a `ptrtoint` constant operand (512, 334 of them between collective calls) or a floating-point
`select` of an `fmul contract` result and a `phi` (414, every one a specialization of
`rms_norm_gpu_warp_tiling`, `rms_norm_gpu_warp_per_row` or `rms_norm_gpu_block`) stops most of the
rest. At the block checker's stage, no first gap is a collective call, a lifetime marker, a
`griddepcontrol` call, a `vector.reduce.and`, or a call of `ctlz`, `cttz` or `trap`.

Of the 7,634 importer refusals, 5,008 are at an unsupported intrinsic (42 intrinsics;
`nvvm.mbarrier.init.p3` in 1,737, `nvvm.read.ptx.sreg.cluster.ctarank` in 768, `nvvm.bar.warp.sync`
in 653), 1,512 at inline assembly (`redux.sync.max.NaN.f32` in 943), 1,111 at an instruction the
parser does not read (`fence` 759, `store atomic` 256, `load atomic` 96) and 3 at a value the parser
does not read.

At the target check that takes the module's target from the functions that state one, with PTX ISA
versions, the library's `sm_70` for the barrier and the shuffles, the `+sm_` and `+ptxNN` features
and the inline-assembly rows, a scan of 12,869 of round 15's 13,153 kept files (not the 284 largest,
each an importer refusal) refuses none: the 396 modules that the earlier check refused at an unknown
target pass, as do 2 of round 15's new files refused the same way, and no first refusal of the
importer changes; every module that parses states a target (`sm_100a` in 6,268 files, `sm_80` in
5,057, `sm_90a` in 430) and a PTX ISA version (`+ptx88`, `+ptx81` and `+ptx85` with them).

`MojoProofTest.SafeVadd.vadd_safe` and `vadd_safe23` have no witness (roadmap/llvm-ir/witnesses.tsv:
no run of theirs with the address check). roadmap/llvm-ir/kinds.tsv gives each soundness term of
each listed theorem its kind at its program and entry, with a witness (`theorem, program, entry,
kind, witness`). `correct` names determination of the kernel's declared output tensor, not of the
whole memory: the observation is the memory's blocks, the kernel's interface
(scripts/L3Programs.lean's `ifaces`: the output, input and count parameters and the operation, per
file digest and entry) is known, and equations under no guard fix every cell of the output tensor at
every active element (below the count and inside the launch), by an output side that is the output
itself, the output tensor's block, or each cell.

A lossy function of the output (a Boolean check, `y % 2`, a size) or a subset of the active cells
fixes nothing. The witness is a theorem the Lean kernel checked that applies the theorem at one
launch, arguments, memory and choice with the address check (the run's blocks pass `Kernel.Apart`),
so its premises and its admission are inhabited at a run whose blocks are disjoint; a `correct` row
with witness `-` gets no credit. The other kinds: `summary` (the relation the block checker
generated from the IR); `safe` (the relation `True` or the address check); `unclassified` (anything
else: a bound such as gemv's and gevm's, a relation true of every output, an observation that
ignores the memory).

The history's days before 2026-11-29, whose kinds table had no witness column, count `correct` rows
with none. roadmap/llvm-ir/evidence.tsv awards a level only from a statement that constrains the
observed result, read from the output parameter's block at the declared tensor's cells, its
reference read from the input arguments' blocks at the launch's start (the interface
scripts/L3Programs.lean's `ifaces` gives with an elementwise operation, for vadd, vmul and vsub; any
other kernel gets no level): `L3:eq L4:round` for vadd, vmul and vsub
(`MojoProofTest.Kernel.vadd_real` and the others), witnessed with the address check by
`MojoProofTest.ElemSep.vadd_sep`, `vmul_sep` and `vsub_sep`.

The naive matmul's theorems have no level, because its interface in `ifaces` has no elementwise
operation (a dot product per cell), so no level credit reads its output. That is not for want of a
witness: `MojoProofTest.NaiveWalkSep.naive_sep` has the address check, at the memory
`NaiveWalk.memW`, where the observed blocks are apart (`mem12`'s blocks 1 and 2 share bytes).

## Round 1

modular/modular at 483e1348 with Mojo 1.3.0.dev2026112705 (03c5ad77). Of the functions of
roadmap/kernels/universe.tsv, 58 are launched by name by a listed file; the round compiled every
such file at an NVIDIA target, which launches 54 of them, and kept per-kernel files of 30:

| step | count |
|---|---|
| test files ordered | 1003 (676 at `sm_80`, 62 at `sm_90a`, 154 at `sm_100a`, 111 AMD or Apple, not compiled) |
| compiled in the round's budget | 255: 211 built, 44 did not |
| kept per-kernel files | 820, one per sha256: 820 runs of the attempt's steps, none a proof attempt (no step had a proof path) |
| in tests/sweep/ | 130, the smallest of each (function, test file) pair, 15.4 MB |
| `proved`, `counterexample` | 0, 0 |
| `importer refusal` | 34 at step 1, 28 at step 2 |
| `automation failure` | 786 at step 1, 792 at step 2 |
| rows `not compiled`, `the file does not build`, `no test launches it` | 70, 23, 373 |

The automation failures and importer refusals at step 2, by reason, most frequent first:

| files | reason | functions |
|---|---|---|
| 461 | outside the fragment: `call @llvm.nvvm.shfl.sync.idx.i32` (a warp shuffle; the block checker runs one thread) | the `gemv_kernel` family, the `multistage_gemm_kernel` family, `multistage_gemm_split_k_kernel` |
| 146 | outside the fragment: `call @llvm.lifetime.start.p0` (in the semantics, not in the block checker) | the `gemv_split_k` family, `mha` |
| 113 | a loop (no invariant) | the `matmul_kernel_naive` family, `conv2d_gpu_naive_nhwc_rscf`, `mha`, `naive_batched_matmul_kernel` |
| 26 | outside the fragment: a terminator (a branch to a block with vector `phi`s) | `conv3d_gpu_naive_ndhwc_qrscf`, `mha` |
| 22 | outside the fragment: `call @llvm.nvvm.barrier.cta.sync.aligned.all` | the `gevm_kernel` family |
| 50 | the rest: a call of a `grid_controls` function 11; importer: the intrinsics `ctlz` 9, `cp.async.wait.all` 8 and `fabs` 2, inline `ex2.approx.ftz.f32` 6 and `cvt.rn.satfinite` 3; `insertvalue` 6, `lifetime.end` 3, `fcmp` 2 | `gevm_kernel`, `mha`, `matmul_kernel_naive`, `multistage_gemm_split_k_kernel` |
| 2 | in the fragment, no loop | `bitonic_global_step` |

A family is the function and its `_compute_fn` and `_epilogue_fn` (and, for `gemv_kernel`, its
`_vector` and `_vector_multirow`) variants, each a function of universe.tsv. The two files of
`bitonic_global_step` in the fragment are the round's nearest spec-free theorems: their kernels
have 10 blocks and no loop, and no command proves `Kernel.Safe` from the block summaries alone.

## Round 2

The attempt step again, over round 1's 820 kept files, at checker revision `f31ec9ed6c0b88a8`
(step 4 with the mode; the attempts keyed by digest and revision, the functions by source path
and name). No file was compiled again. None of round 1's attempts was reused (they carry no
revision), so all 820 ran again: 36:58 in one process, 3.4 GiB at most. The table, before (round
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
the module's text; the outcome and the theorem are two columns since (step 6), so the sweep proved
0 of the 820 files and 2 have a supplied theorem. No file stops inside the mode: these two are the
only files that reach step 4. The rows of no kept file differ by the keys alone: round 1 had one
row per bare
name, so a test file's row for a name of two or more functions was repeated (31 `not compiled`
rows and 9 `the file does not build` rows were copies), and a name that no file launches had one
row for all its functions; round 2 has one row per function (source path and name), 451 of them,
58 launched by a listed file.

The reasons at round 2 are round 1's (the table above, under Round 1) less the two files `in the
fragment, no loop`.

Round 2's attempt step was run six times more, each because the checker revision changed (no
file was compiled again, and every row was attempted again, none reused), at the revisions of
the table below.
The command, from the repository, in a scope of at most 24 GiB:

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

At the sixth revision roadmap/kernels/sweep.tsv had 1,266 rows: 820 of kept files (28 `importer
refusal`, 792 `automation failure`; the two supplied theorems annotate two of these) and 446 of no
kept file, the attempt and the table both at the tree e091c3ee91bf9184fe1f55b1f3a22790c75ad3bf.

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
5. **The admission and the theorem** (SafeCmd.lean:163, :183):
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
   (`at L args m ch ω hm hf`) evaluates `Kernel.walkFail` (SafeCmd.lean:295: the first thread
   whose walk is `none`), then `Kernel.firstFail` and `Kernel.apartWhy` at the walks, and adds
   `n.safe_at`, `n.apart` and `n.obs` as the loop-free mode does.
7. **The address check** at the walks' paths: `Kernel.sound_apart` (Apart.lean:771) at
   `hc := Kernel.walks_covers n.table F L args m ch ω`, with `Kernel.mems_shape` (Apart.lean:696)
   asking only that no summary has an `alloca`'s effect; `Kernel.apart_of_obs` (Apart.lean:840)
   adds the check to a witness of another relation at the same choice and oracle.

**`fmul contract`.** The mode's obligation at `fmul contract` on is proved: `Kernel.sound_of_paths`
(MojoProof/Sym/Kernel.lean:600) and `Kernel.sound_eval` (:766) are for every flag, at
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
  in 71 s at a peak of 12.3 GB, at the default heartbeat limit (164 s when `naiveW2.safe_at` was
  decided apart from `naiveW2.apart`, under another load). Until `n.apart` passed `hfn` as a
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
rows of the 19 files that had not built for want of `-I`: 183 files (156 built, 27 did not), so
that 419 of the 892 files at an NVIDIA target are compiled; of the 473 not compiled, 23 launch or
reach a universe function. The keep step kept 2,359 files (round 3's 820 among them, at the same
digests) of 48 functions from 72 test files. The attempt ran at checker revision
`8d9505cbc2e3ece6` on tree 99f6b60, 2,359 attempts in 8 workers, 643 s, at most 3.34 GiB a worker;
roadmap/kernels/sweep.tsv had 2,787 rows: 2,359 of kept files (134 importer
refusals, 2,225 automation failures, 0 proved, 0 counterexamples) and 428 of no kept file (42 not
compiled, 11 whose file does not build, 375 that no test launches).
The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. Of round 3's 820
files, 671 have round 3's outcome and reason; the other 149, whose first gap was a lifetime marker, pass
their markers and stop at a later gap. The first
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
`Func.targetBad`, with the table of minimum targets of docs/TRUST.md T21).
MojoProofTest/SymGriddep.lean, by evaluation at one kernel parsed from LLVM text: at `sm_90a` the
summary of the entry block, its obligations holding at a launch, the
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
`sm_90a` was ended at mojoc.sh's 16 GiB cap. The keep step kept 3,328 files (round 4's 2,359 among
them, at the same digests) of 56 functions from 111 test files. The attempt ran at tree a983dff,
3,328 attempts in 8 workers, 790 s, at most 3.30 GiB a worker. roadmap/kernels/sweep.tsv has 3,747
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
3.23 GiB a worker. roadmap/kernels/sweep.tsv has 4,304 rows: 3,893 of kept files (558 importer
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
1,660 s, at most 3.29 GiB a worker. roadmap/kernels/sweep.tsv has 4,486 rows: 4,073 of kept files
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

At the block checker's stage, no first gap is a `select`, a `ptr null` operand, a collective
call, a lifetime marker, a `griddepcontrol` call or a `vector.reduce.and`; at the importer's
stage, 37 first gaps are the collective intrinsic `llvm.nvvm.bar.warp.sync` (declared, not
defined). The static check (`selectBad`, `extractBad`) runs when a function is launched or
entered, not at import, and the round's attempt does not run it on every function: this round
does not show that it refuses no kept file (a separate scan, every function of 324 files, refused
none). The 3 rows where the mode applies are round 6's. As in round
6, "the walk mode applies" and "every block passes" are facts of the blocks, not theorems of the
kernel: no kept file of the round is proved. The corpus step was not run this round: tests/sweep/
keeps its 131 files.

**Round 8 of the sweep**: the importer types every operand and runs the static check on every
function at import (`Module.check`: `Func.typeBad`, `Func.staticBadAt`); the semantics gives a
`select`'s result its chosen arm's `fmul contract` operands (`selectProd`), and the block checker
refuses a floating-point `select` with an arm that may carry them (`SState.noProd`), instead of
carrying them (checker revision `7521f14e98b1782c`, tree 6576474). The compile step writes each
attempt into a directory no committed row names and commits by one replace of compile.tsv (step 2);
the call graph resolves a launch's name by its nearest binding (step 1); the table gives an emitted
specialization whose name is ambiguous its own reason (step 4). The state is round 7's after the
one-time `versions` migration (992 rows of 892 files, every count and classification unchanged).
The order step's rows are round 7's (byte-identical). The compile step had nothing to compile:
every one of the 892 files at an NVIDIA target ends in a final attempt (818 built, 74 failed), and
the other 111 are at no NVIDIA target. The keep step kept round 7's 4,073 files (kept.tsv
byte-identical) and wrote 156 candidate rows of ambiguous names (62 emitted files of 14 test
files, none of them kept). The
attempt ran at every kept file (the checker revision changed, so no row is reused), 4,073 attempts
in 8 workers, 1,943 s, at most 3.33 GiB a worker. roadmap/kernels/sweep.tsv has 4,486 rows: 4,073 of
kept files (587 importer refusals, 3,486 automation failures, 0 proved, 0 counterexamples) and 413
of no kept file (51 not compiled, 1 whose file does not build, 361 that no test launches: no listed
file reaches 130, the files that launch the name launch another function of it or do not say which
20, the files that reach it built and emitted a specialization whose name is ambiguous 9, built and
emitted no specialization of it 177, did not build 14, were not compiled 11). Of round 7's 413
rows, 14 now give the ambiguous reason (9 that no test launches, 5 not compiled), with the same
outcome. The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. Of the 4,073
files, 3,659 have round 7's outcome and reason, the 587 importer refusals among them: 460
unsupported intrinsics and 15 parser errors, reported before any function is typed or checked, and
112 inline-assembly refusals, reported before the refused function and the ones after it are. So
neither the operand typing nor the static check at import is the first refusal of a kept file, and
all 3,486 files that reach the automation pass both. The other 414 are specializations of
`rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115) and `rms_norm_gpu_block` (23),
which now stop earlier, at a `select i1 %c, float %p, float %q` of an `fmul contract` result and a
`phi` (230 of them stopped at a vector-`phi` branch in round 7, 184 at `rsqrt.approx` inside a
segment). The first gaps of the 4,073, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 930 | a call of a `grid_controls` function (a defined function, not an intrinsic; 2 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `gemv_split_k_compute_fn` (64), `gemv_kernel_vector_compute_fn` (63) |
| 587 | importer: as in round 7 (each row's reason unchanged) | `mha` (112), `mha_decoding` (111), `grouped_quantize_nvfp4_row_amax_kernel` (92), `mha_splitk_reduce` (67), `_routed_rows_finalize` (20) |
| 516 | a branch to a block with vector `phi`s | `mha` (126), `gemv_kernel_vector` (117), `gemv_kernel_vector_epilogue_fn` (62), `gemv_kernel_vector_compute_fn` (59), `conv3d_gpu_naive_ndhwc_qrscf` (46) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment between collective calls, 178 not) | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175), `multistage_gemm_kernel_epilogue_fn` (86), `_compute_fn` (52) |
| 467 | a loop; the walk mode applies | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `matmul_kernel_naive_epilogue_fn` (61), `_compute_fn` (51), `conv2d_gpu_naive_nhwc_rscf` (42), `mha` (42) |
| 414 | a floating-point `select` of an `fmul contract` result and a `phi`, in a block (the checker carries no record through a `select`) | `rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115), `rms_norm_gpu_block` (23) |
| 373 | a loop; collective calls, every block passes (235 with the CTA barrier) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 55 | `insertvalue` | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment (an `alloca` at statement 0 in each) | `mha` (47), `matmul_kernel_naive_epilogue_fn` (5), `repack_GPTQ_for_sm8x` (2) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 29 | `fmul contract` inside a segment | `gemv_kernel_compute_fn`, `gevm_kernel_compute_fn` |
| 27 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (23 inside a segment, 4 in a block) | `rms_norm_gpu_block` (23), `apply_qk_rms_norm_gpu_block` (4) |
| 18 | a `store` | `topk_wrapper` |
| 44 | the rest, as in round 7: `maxnum` 13, `fcmp` 12, `shufflevector` 8, `atomicrmw` 4, the mode applies 3, a `getelementptr` inside a segment 2, `fadd` 1, `fmul` 1 | `matmul_kernel_naive_epilogue_fn`, `group_norm_gpu_multi_block_norm`, `gemv_split_k_compute_fn`, `_moe_histogram_kernel`, `bitonic_global_step` |

At the block checker's stage, no first gap is a collective call, a lifetime marker, a
`griddepcontrol` call or a `vector.reduce.and`; the 414 `select` first gaps are the checker's
refusal of a recorded arm, not a `select` the semantics refuses. As in round 7, "the walk mode
applies" and "every block passes" are facts of the blocks, not theorems of the kernel: no kept file
of the round is proved. The corpus step was not run this round: tests/sweep/ keeps its 131 files.

**Round 9 of the sweep**: the importer refuses a `ret` that does not match its function's return
type (`Term.retBad`), a local that no parameter or statement defines, a result name on a `store` or
a void call and a statement whose written types give no result type (`Func.defBad`), and types an
`insertvalue`'s value, a constant `getelementptr` and a global's address space (`Ty.atIndices`,
`gepTy`); the run and the checker take an `immarg` argument only as a constant of its written type
(`Value.immargOk`) (checker revision `77d799fdc8f6e22c`, tree 855b71b). The order step and the call
graph read a launched name one way, by its nearest binding and an alias's target in the alias's own
scope; keep writes kept.tsv and ambiguous.tsv under one generation, which the table checks; one
step at a time holds a state (writer.lock). The state is round 8's, copied, with the order and keep
steps run again: 559 order.tsv rows change (rank 547, launches 4, reaches 41), and 57 test files
launch a universe function by name and 322 reach one (round 8: 61 and 319). The compile step had
nothing to compile. The keep step kept round 8's 4,073 files and wrote 156 candidate rows of
ambiguous names (62 emitted files of 14 test files, none of them kept), both files' rows unchanged
(generation `b49d3943d04dac1a`). The attempt ran at every
kept file, 4,073 attempts in 8 workers, 2,004 s, at most 3.34 GiB a worker.
roadmap/kernels/sweep.tsv has 4,482 rows: 4,073 of kept files (587 importer refusals, 3,486
automation failures, 0 proved, 0 counterexamples) and 409 of no kept file (48 not compiled, 361
that no test launches: no listed file reaches 115, the files that launch the name launch another
function of it or do not say which 4, the files that reach it built and emitted a specialization
whose name is ambiguous 9, built and emitted no specialization of it 192, did not build 22, were
not compiled 19). Of round 8's 413 rows, 4 are gone: the test files that launch a parameter named
`kernel` (3 not compiled, 1 whose file does not build) no longer read as launching a universe
function. 34 rows that no test launches give another reason (16 had the reason that the files
launch another function of the name, 18 that no listed file reaches it): 31 are now reached through
an alias chain read in its own scope, 3 by no listed file. The 2 supplied theorems annotate the
`bitonic_global_step` rows, as before. Every one of the 4,073 files has round 8's outcome and
reason, and round 8's first-gap table above holds row for row. So no new check at import is the
first refusal of a kept file, and all 3,486 files that reach the automation pass every new check.
Whether a new check would refuse one of the 587 refused files is not measured: 475 of them (460
unsupported intrinsics, 15 parser errors) are refused before any function is typed or checked, and
112 at inline assembly, before the refused function and the ones after it are checked.

**The kept files at the new import checks** (not a round of the sweep: no sweep step ran, and
sweep.tsv is unchanged): the importer at tree fe8d946 refuses an unnamed local numbered below LLVM's
counter of unnamed values, a use of a local whose definition does not dominate it where the entry
reaches it (`Func.dominance`, in `Func.defBad`'s one walk, so every local it types is defined and
dominating), an `extractvalue` or `insertvalue` with no index, an `insertelement`, `extractelement`
or `shufflevector` operand off its rule, a `getelementptr` whose vector arguments differ in lane
count (`gepTy`), a global's initializer off the global's written type, and a name of a global or
function the module does not declare (`Value.typeBad`, `Module.spaces`). One process parsed and
checked (`Module.check`) the kept files in kept.tsv's order (generation `b49d3943d04dac1a`) and was
stopped at its time limit of 2,400 s: it covers the first 3,375 of the 4,073 files, 465 MB of their
909 MB (51.2%); the other 698 files are not measured. Every covered file has its round 9 outcome
(checker revision `77d799fdc8f6e22c`): the 3,019 that reached the automation import, the 356
importer refusals are refused with round 9's message (282 at an unsupported intrinsic, 59 at inline
assembly, 13 at `expected '='` and 2 at `fence`, all 15 of round 9's parser errors). The 13 are one
form, `align 64 "nvvm.grid_constant" %0`: a string parameter attribute with no value (LangRef,
"Parameter Attributes": "either simple keywords or strings"), which the parser does not read. A
covered file has a function of 2,704 blocks, which imports. So no new check is the first refusal of
a covered kept file, and every covered file that reaches the automation passes every new check; as
in round 9, whether a new check would refuse a function after a file's first refusal is not
measured.

**Round 10 of the sweep**: keep credits a function with the kernels its `@__name` decorator names (a
template of literal text and parameters that matches the whole emitted name, read only when the
prefix and cut rules credit no function; two functions that match alike are ambiguous). The order
step's rows are round 9's (order.tsv byte-identical; the call graph resolves 1,020 launches, round 9
1,012). The compile step had nothing to compile: the 111 ordered files with no compile.tsv row are
all at no NVIDIA target. The keep step kept round 9's 4,073 files and 4,967 more, from 198 test
files at 154 universe functions (9,040 in all, none gone or changed; generation `d87d3ca553b27f1e`),
and ambiguous.tsv is unchanged (156 rows of 14 test files). **The attempt ran at round 9's checker
revision `77d799fdc8f6e22c`** (the importer and checker of tree 855b71b, without the import checks
of the previous paragraph; the merged tree's revision differs, so the next round attempts every kept
file again): it reused round 9's 4,073 attempts and attempted the 4,967 new files, in 8 workers,
2,461 s, at most 3.28 GiB a worker (the run's directory attempt_runs/20261130T220136Z.3779653.0 holds
the workers' logs). roadmap/kernels/sweep.tsv has 9,288 rows: 9,040 of kept files, of 216 universe
functions (round 9: 62), with 4,084 importer refusals, 4,956 automation failures, 0 proved and 0
counterexamples, and 248 of no kept file (28 not compiled: 15 AMD or Apple tests, 8 that built at an
NVIDIA target and emitted no specialization of it, 5 that emitted one whose name is ambiguous; 220
that no test launches: no listed file reaches 92, the files that launch the name launch another
function of it or do not say which 4, the files that reach it built and emitted a specialization
whose name is ambiguous 8, built and emitted no specialization of it 75, did not build 22, were not
compiled 19). Of round 9's 409 rows of no kept file, 161 are gone, each a function or file that now
has kept files (117 "built and emitted no specialization of it", 23 "no listed file reaches it", 20
not compiled at an NVIDIA target, 1 ambiguous), and none is added. 670 new kept rows have the path
`-`: kept.tsv named the credited function, not its file (since fixed: kept.tsv records the path, and
the next table has no kept row at `-`). The 2 supplied theorems annotate the
`bitonic_global_step` rows, as before. Every one of round 9's 4,073 files has round 9's outcome and
reason; of the 4,967 new files, 3,497 are importer refusals and 1,470 reach the automation. The
first gaps of the 9,040, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 2,528 | importer: an unsupported intrinsic (30 of them: `nvvm.read.ptx.sreg.cluster.ctarank` 502, `ctlz.i64` 339, `nvvm.bar.warp.sync` 338, `trap` 294, `nvvm.cp.async.wait.all` 221, `nvvm.vote.ballot.sync` 163, `memset.p0.i64` 149, `vector.reduce.or` 135, `fabs` 146, `nvvm.rcp.approx.ftz.f` 98) | `_topk_cluster_bounded_kernel` (400), `_reducescatter_kernel` (217), `blockwise_scaled_fp8_matmul_nvidia_kernel` (166), `_allreduce_lamport_kernel` (135) |
| 1,332 | a call of a `grid_controls` function (26 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `_im2col_nhwc_rows_kernel` (68), `gemv_split_k_compute_fn` (64) |
| 1,035 | a branch to a block with `phi`s: 857 with vector `phi`s, 178 with `i1` and `i64` `phi`s that have an `undef` incoming value (12 inside a segment) | `mha` (126), `gemv_kernel_vector` (117), the four `_cumsum_row_scan*_kernel` (65 each) |
| 861 | importer: `expected '='`, a string parameter attribute with no value (`"nvvm.grid_constant"`) | `run` (660), `grouped_quantize_dynamic_scaled_fp4_async_kernel` (80), `fp8_index_kernel` (39), `dispatch_wait_kernel` (37) |
| 626 | a loop; the walk mode applies | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `_cumsum_serial_kernel` (65), `matmul_kernel_naive_epilogue_fn` (61) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment), round 9's | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175) |
| 434 | collective calls, every block passes (430 with a loop) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 414 | a floating-point `select` of an `fmul contract` result and a `phi`, round 9's | `rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115), `rms_norm_gpu_block` (23) |
| 357 | importer: an instruction the parser does not read (`store atomic` 196, `load atomic` 96, `fence` 62) or the value `c` (3) | `_allreduce_2stage_kernel` (101), `_allreduce_rmsnorm_exit_concat_kernel` (72), `TopKTopPMaskedProbsKernel` (60), the three `_cumsum_row_chain*_kernel` (32 each) |
| 338 | importer: inline assembly (`ex2.approx.ftz.f32` 202, `redux.sync` 87, `mma.sync` 42) | `_softmax_warp_kernel` (67), `mha_splitk_reduce` (67), `blockwise_scaled_fp8_matmul_nvidia_tc_kernel` (42), `_histsel_resident_kernel` (30) |
| 104 | a `store` (28 inside a segment) | `radix_sort_pairs_kernel` (36), `topk_wrapper` (18), `_split_partial_kernel` (14), `_streaming_topk_kernel` (14) |
| 94 | the mode applies: `coversEntry` holds, so `Kernel.safe_of_admits` gives `Kernel.Safe` at an admission, and no admitted launch, arguments and memory are chosen | `_fcrs_to_krsc` (64), `_transpose_filter_to_nk` (10), `_transpose_qrscf_to_nk` (9), `_repeat_interleave_emit_kernel` (5) |
| 66 | `shufflevector` (12 inside a segment) | `moe_finalize_gather_kernel` (45) |
| 55 | `insertvalue`, round 9's | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment, round 9's | `mha` (47) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment, round 9's | the `multistage_gemm_kernel` family |
| 37 | the mode: a parameter that is not a byval buffer struct, an integer or a pointer | `_concat_gpu_flat_kernel` (23), `_concat_inner_most_single_dim` (9) |
| 34 | `fmul` (33 inside a segment) | `gemv_kernel_compute_fn` (12), `gevm_kernel_compute_fn` (8) |
| 32 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (28 inside a segment) | `rms_norm_gpu_block` (23), `mtp_eh_norm_kernel` (5), `apply_qk_rms_norm_gpu_block` (4) |
| 25 | `fcmp` (9 inside a segment) | `_topk_warp` (9), `group_norm_gpu_multi_block_norm` (8) |
| 18 | `insertelement` | `_persistent_topk_2048_bounded_kernel` (11), `_persistent_topk_2048_kernel` (7) |
| 37 | the rest: `maxnum` 13, `and` 12, `atomicrmw` 7, `load` 2, a `getelementptr` inside a segment 2, `fadd` 1 | `matmul_kernel_naive_epilogue_fn`, `topp_minp_sampling_kernel`, `_moe_histogram_kernel` |

The 861 refusals at `expected '='` are one form, `align 64 "nvvm.grid_constant" %0` (848 of them
new): the parser's one gap that stops the most files. The import checks of the previous paragraph
did not run at this round's attempts: at the merged tree, the first refusal of the 4,967 new files
and of the 698 files the scan did not cover is not measured. As in round 9, "the walk mode applies",
"every block passes" and "the mode applies" are facts of the blocks, not theorems of the kernel: no
kept file of the round is proved. The corpus step was not run this round: tests/sweep/ keeps its 131
files.

**Round 11 of the sweep** ran at the importer and checker of tree 1abc3a6 (checker revision
`a0fda289605ecb8a`), so the import checks of the kept-file paragraph above ran at every attempt.
Round 10's 9,040 files were attempted again, in 8 workers, 3,413 s, at most 3.41 GiB a worker, and
every one has round 10's outcome and reason: no import check of tree 1abc3a6 is the first refusal of
a round 10 file, and the 4,956 that reach the automation pass every one. The keep step then ran
again, reading a decorator at its code position (a comma after its string allowed) and writing
kept.tsv's `path` (step 3); the order and compile steps did not run (order.tsv and compile.tsv are
round 10's). It kept round 10's 9,040 files with the same (kernel, sha256), 2 of them now credited
to `single_group_router_eplb_kernel`, whose template matches with more literal characters than the
prefix of `single_group_router_kernel`, and 2,551 more, of 24 functions in 86 test files, each
credited by a decorator whose string a comma follows (11,591 in all; generation `82cef75656d3d542`);
ambiguous.tsv gains 10 rows, 5 kernels of one test file that two templates match alike, and loses
none. The 2,551 were attempted at the same revision, in 8 workers, 2,666 s, at most 3.35 GiB a worker
(attempt_runs/20261201T004917Z.1453842.0). roadmap/kernels/sweep.tsv has 11,807 rows: 11,591 of kept
files, of 238 function names, 97 library paths and 245 (path, function name) pairs, with 6,629
importer refusals, 4,962 automation failures, 0 proved and 0 counterexamples (the 2,551: 2,545
importer refusals, 6 automation failures), and 216 of no kept file (27 not compiled: 10 AMD or Apple
tests, 5 that require MI355X, 7 that built at `sm_80` and emitted no specialization of it, 5 that
emitted one whose name is ambiguous; 189 that no test launches: no listed file reaches 82, the files
that launch the name launch another function of it or do not say which 4, the files that reach it
built and emitted a specialization whose name is ambiguous 8, built and emitted no specialization of
it 54, did not build 22, were not compiled 19). Of round 10's 248 rows of no kept file, 32 are gone,
each a function that now has kept files (21 "built and emitted no specialization of it": 14 credited
by a decorator with a comma, 7 that round 10 kept at the path `-`; 10 "no listed file reaches it",
credited by a template, which needs no reach; 1 not compiled), and none is added. No kept row has
the path `-`. The 2 supplied theorems annotate the `bitonic_global_step` rows, as before. The first
gaps of the 11,591, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 3,117 | importer: an unsupported intrinsic (38 of them: `nvvm.bar.warp.sync` 550, `nvvm.read.ptx.sreg.cluster.ctarank` 502, `ctlz.i64` 420, `trap` 354, `nvvm.cp.async.wait.all` 221, `nvvm.vote.ballot.sync` 163, `memset.p0.i64` 149, `nvvm.rcp.approx.ftz.f` 98, `fabs.f32` 91, `vector.reduce.or.v4i1` 70) | `_topk_cluster_bounded_kernel` (400), `_reducescatter_kernel` (217), `TopKTopPSamplingFromProbKernel` (190), `mla_combine_kernel_split_parallel` (171) |
| 1,433 | importer: inline assembly (`redux.sync.max.NaN.f32` 943, `ex2.approx.ftz.f32` 254, `cvt.rn.f16x2.e4m3x2` 117, `redux.sync.add.u32` 52, `mma.sync` 42, `redux.sync.min.u32` 20) | `mla_combine_kernel` (628), `_fa4_splitk_combine_kernel` (352), `naive_blockwise_scaled_fp8_matmul_kernel` (75), `_softmax_warp_kernel` (67) |
| 1,332 | a call of a `grid_controls` function (26 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `_im2col_nhwc_rows_kernel` (68), `gemv_split_k_compute_fn` (64) |
| 1,035 | a branch to a block with `phi`s: 857 with vector `phi`s, 178 with `i1` and `i64` `phi`s that have an `undef` incoming value (12 inside a segment), round 10's | `mha` (126), `gemv_kernel_vector` (117), the four `_cumsum_row_scan*_kernel` (65 each) |
| 1,002 | importer: `expected '='`, a string parameter attribute with no value (`"nvvm.grid_constant"`; 141 new) | `run` (660), `grouped_quantize_dynamic_scaled_fp4_async_kernel` (80), `run_with_epilogue_fn` (53), `fp8_index_kernel` (39) |
| 722 | importer: `fence`, an instruction the parser does not read (660 new) | `TopKTopPSamplingFromProbKernel` (640), `TopKTopPMaskedProbsKernel` (60), `combine_wait_kernel` (20) |
| 626 | a loop; the walk mode applies | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `_cumsum_serial_kernel` (65), `matmul_kernel_naive_epilogue_fn` (61) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment) | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175) |
| 436 | collective calls, every block passes (432 with a loop) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 414 | a floating-point `select` of an `fmul contract` result and a `phi` | `rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115), `rms_norm_gpu_block` (23) |
| 355 | importer: `store atomic` 256 and `load atomic` 96, instructions the parser does not read, or the value `c` (3) | `_allreduce_2stage_kernel` (101), `_allreduce_rmsnorm_exit_concat_kernel` (72), `_allreduce_rmsnorm_fp8_kernel_2stage` (60), the three `_cumsum_row_chain*_kernel` (32 each) |
| 104 | a `store` (28 inside a segment) | `radix_sort_pairs_kernel` (36), `topk_wrapper` (18), `_split_partial_kernel` (14), `_streaming_topk_kernel` (14) |
| 94 | the mode applies: `coversEntry` holds, so `Kernel.safe_of_admits` gives `Kernel.Safe` at an admission, and no admitted launch, arguments and memory are chosen | `_fcrs_to_krsc` (64), `_transpose_filter_to_nk` (10), `_transpose_qrscf_to_nk` (9), `_repeat_interleave_emit_kernel` (5) |
| 66 | `shufflevector` (12 inside a segment) | `moe_finalize_gather_kernel` (45) |
| 55 | `insertvalue` | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment | `mha` (47) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 37 | the mode: a parameter that is not a byval buffer struct, an integer or a pointer | `_concat_gpu_flat_kernel` (23), `_concat_inner_most_single_dim` (9) |
| 34 | `fmul` (33 inside a segment) | `gemv_kernel_compute_fn` (12), `gevm_kernel_compute_fn` (8) |
| 32 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (28 inside a segment) | `rms_norm_gpu_block` (23), `mtp_eh_norm_kernel` (5), `apply_qk_rms_norm_gpu_block` (4) |
| 29 | `fcmp` (9 inside a segment) | `_topk_warp` (9), `group_norm_gpu_multi_block_norm` (8), `_bitonic_merge_local_kernel` (4) |
| 18 | `insertelement` | `_persistent_topk_2048_bounded_kernel` (11), `_persistent_topk_2048_kernel` (7) |
| 37 | the rest: `maxnum` 13, `and` 12, `atomicrmw` 7, `load` 2, a `getelementptr` inside a segment 2, `fadd` 1 | `matmul_kernel_naive_epilogue_fn`, `topp_minp_sampling_kernel`, `_moe_histogram_kernel` |

Of the 2,551 new files, 1,095 stop at inline assembly (`redux.sync.max.NaN.f32` 928,
`cvt.rn.f16x2.e4m3x2` 115, `ex2.approx.ftz.f32` 52), 660 at `fence`, 589 at an unsupported intrinsic
(`nvvm.bar.warp.sync` 212, `vector.reduce.fmax` 128, `ctlz.i64` 81, `trap` 60,
`nvvm.cp.async.mbarrier.arrive.noinc.shared` 46), 141 at the valueless attribute and 60 at `store
atomic`; the 6 of `_bitonic_merge_local_kernel` reach the automation (4 at `fcmp`, 2 with collective
calls whose blocks all pass).

**Round 12 of the sweep** ran at the importer and checker of tree f91d82a (checker revision
`149bb3a727be5a42`). Round 11's 11,591 files were attempted again, in 8 workers, 3,800 s, at most
3.52 GiB a worker: 10,589 have round 11's outcome and reason, and the other 1,002, round 11's
refusals at `expected '='` (a string parameter attribute with no value, which this importer reads),
stop at a later importer refusal, none importing: an unsupported intrinsic 965
(`nvvm.prefetch.tensormap.p0` 705, `nvvm.read.ptx.sreg.cluster.ctarank` 96,
`nvvm.rcp.approx.ftz.f` 82, `nvvm.mbarrier.init.p3` 42, `ctlz.i64` 30, `nvvm.elect.sync` 10) or
`fence` 37. So the previous scan's reading holds at every kept file: no import check of tree
f91d82a is the first refusal of a round 11 file, and the 4,962 that reach the automation pass every
one. The keep step then ran at tree cd4dd1b (its scripts, f91d82a's Lean, so the same revision),
reading a decorator's adjacent string literals as one template (step 3); the order and compile
steps did not run (order.tsv and compile.tsv are round 10's). It kept round 11's 11,591 files with
the same (kernel, sha256), credit and path, and 4 more, the `_gumbel_argmax_fused_kernel` kernels of
test_gumbel_argmax_from_probs and test_topk_gpu (2 each), whose decorator is two adjacent t-strings
(11,595 in all; generation `59afddc11cea8f54`); ambiguous.tsv keeps its 166 named rows and gains
16,873 rows with function and path `-`, each a kernel credited to no function, of 507 test files.
The 4 were attempted at the same revision, in 8 workers, 2,441 s, at most 3.29 GiB a worker
(attempt_runs/20261201T040718Z.3670656.0): the attempt reads and hashes every kept file to find its
earlier row, and the 2.16 GB of kept files at about 111 KB/s, the interpreted SHA-256's speed, are
about 2,430 s on 8 workers, so most of both runs' time is the hashing. roadmap/kernels/sweep.tsv
has 11,810 rows: 11,595 of kept files, of 239 function names, 97 library paths and 246 (path,
function name) pairs, with 6,633 importer refusals, 4,962 automation failures, 0 proved and 0
counterexamples (the 4: importer refusals at inline assembly, `lg2.approx.ftz.f32`), and 215 of no
kept file (26 not compiled: 10 AMD or Apple tests, 5 that require MI355X, 5 that built at `sm_80`
and emitted a specialization whose name is ambiguous, 3 that emitted kernels credited to no
function, 3 that emitted no specialization of it; 189 that no test launches: no listed file
reaches 82, the files that launch the name launch another function of it or do not say which 4,
the files that reach it built and emitted a specialization whose name is ambiguous 8, kernels
credited to no function 42, no specialization of it 12, did not build 22, were not compiled 19). Of
round 11's 61 rows of a function whose tests "emitted no specialization of it", 45 now say their
tests emitted kernels credited to no function, 1 is kept (`_gumbel_argmax_fused_kernel`) and 15 are
unchanged. No kept row has the path `-`. The 2 supplied theorems annotate the `bitonic_global_step`
rows, as before. The first gaps of the 11,595, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 4,082 | importer: an unsupported intrinsic (40 of them: `nvvm.prefetch.tensormap.p0` 705, `nvvm.read.ptx.sreg.cluster.ctarank` 598, `nvvm.bar.warp.sync` 550, `ctlz.i64` 450, `trap` 354, `nvvm.cp.async.wait.all` 221, `nvvm.rcp.approx.ftz.f` 180, `nvvm.vote.ballot.sync` 163, `memset.p0.i64` 149, `fabs.f32` 91) | `run` (660), `_topk_cluster_bounded_kernel` (400), `_reducescatter_kernel` (217), `TopKTopPSamplingFromProbKernel` (190) |
| 1,437 | importer: inline assembly (`redux.sync.max.NaN.f32` 943, `ex2.approx.ftz.f32` 254, `cvt.rn.f16x2.e4m3x2` 117, `redux.sync.add.u32` 52, `mma.sync` 42, `redux.sync.min.u32` 20, `lg2.approx.ftz.f32` 6) | `mla_combine_kernel` (628), `_fa4_splitk_combine_kernel` (352), `naive_blockwise_scaled_fp8_matmul_kernel` (75), `_softmax_warp_kernel` (67) |
| 1,332 | a call of a `grid_controls` function (26 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `_im2col_nhwc_rows_kernel` (68), `gemv_split_k_compute_fn` (64) |
| 1,035 | a branch to a block with `phi`s (12 inside a segment) | `mha` (126), `gemv_kernel_vector` (117), the four `_cumsum_row_scan*_kernel` (65 each) |
| 759 | importer: `fence`, an instruction the parser does not read | `TopKTopPSamplingFromProbKernel` (640), `TopKTopPMaskedProbsKernel` (60), `dispatch_wait_kernel` (37), `combine_wait_kernel` (20) |
| 626 | a loop; the walk mode applies | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `_cumsum_serial_kernel` (65), `matmul_kernel_naive_epilogue_fn` (61) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment) | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175) |
| 436 | collective calls, every block passes (432 with a loop) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 414 | a floating-point `select` of an `fmul contract` result and a `phi` | `rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115), `rms_norm_gpu_block` (23) |
| 355 | importer: `store atomic` 256 and `load atomic` 96, instructions the parser does not read, or the value `c` (3) | `_allreduce_2stage_kernel` (101), `_allreduce_rmsnorm_exit_concat_kernel` (72), `_allreduce_rmsnorm_fp8_kernel_2stage` (60), the three `_cumsum_row_chain*_kernel` (32 each) |
| 104 | a `store` (28 inside a segment) | `radix_sort_pairs_kernel` (36), `topk_wrapper` (18), `_split_partial_kernel` (14), `_streaming_topk_kernel` (14) |
| 94 | the mode applies: `coversEntry` holds, so `Kernel.safe_of_admits` gives `Kernel.Safe` at an admission, and no admitted launch, arguments and memory are chosen | `_fcrs_to_krsc` (64), `_transpose_filter_to_nk` (10), `_transpose_qrscf_to_nk` (9), `_repeat_interleave_emit_kernel` (5) |
| 66 | `shufflevector` (12 inside a segment) | `moe_finalize_gather_kernel` (45) |
| 55 | `insertvalue` | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment | `mha` (47) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 37 | the mode: a parameter that is not a byval buffer struct, an integer or a pointer | `_concat_gpu_flat_kernel` (23), `_concat_inner_most_single_dim` (9) |
| 34 | `fmul` (33 inside a segment) | `gemv_kernel_compute_fn` (12), `gevm_kernel_compute_fn` (8) |
| 32 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (28 inside a segment) | `rms_norm_gpu_block` (23), `mtp_eh_norm_kernel` (5), `apply_qk_rms_norm_gpu_block` (4) |
| 29 | `fcmp` (9 inside a segment) | `_topk_warp` (9), `group_norm_gpu_multi_block_norm` (8), `_bitonic_merge_local_kernel` (4) |
| 18 | `insertelement` | `_persistent_topk_2048_bounded_kernel` (11), `_persistent_topk_2048_kernel` (7) |
| 37 | the rest: `maxnum` 13, `and` 12, `atomicrmw` 7, `load` 2, a `getelementptr` inside a segment 2, `fadd` 1 | `matmul_kernel_naive_epilogue_fn`, `topp_minp_sampling_kernel`, `_moe_histogram_kernel` |

At the merged tree's scripts (tree e3973eb's), keep credits a kernel whose name the compiler cut in
its parameters to the longest function name that, followed by `_`, begins the cut part, and the
order step follows overloads chosen by the call's arguments, `S[...].f(...)` calls, the
graph_compiler packages and nested functions as nodes of their own (steps 1 and 3): on a copy of
round 12's state, order reaches 71 more (function, path) pairs (319 to 390) and loses none, and keep
credits 6 more files, the `_moe_scatter_kernel` kernels of fuzz_moe_indices, test_moe_indices and
test_moe_routing_pdl (2 each; 11,601 in all), with no other kept row changed. The 6 are not
attempted this round. As in round 11, "the walk mode applies", "every block passes" and "the mode
applies" are facts of the blocks, not theorems of the kernel: no kept file of the round is proved.
The corpus step was not run this round: tests/sweep/ keeps its 131 files.

**The kept files at the importer of the merged tree** (not a round of the sweep: no sweep step
ran): the importer refuses a `getelementptr` index after the walk reaches a type that is no array,
vector or struct (`gepStop`), a function with blocks named in the namespace `llvm.`, two `switch`
cases of one value at the condition's width, a `phi` after its block's first other statement, and
a name or label of a minus sign and digits; it compares a repeated edge's `phi` values at the
`phi`'s type (`Ty.sameConst`) and reads `splat` and `zeroinitializer` mask elements and `bitcast`
between `ptr` and `<1 x ptr>`, which it refused before; and it gives `llvm.ctlz` and `llvm.cttz`,
`llvm.nvvm.prefetch.tensormap.p0` and `llvm.trap` a meaning. Eight processes parsed and checked
(`Module.check`) all 11,591 files of round 11's kept.tsv (generation `82cef75656d3d542`, each file
checked against its sha256) at the importer without the three intrinsics, against their round 12
attempts: no first refusal changed, no file imports anew and none is refused anew. The lexer's rule
ran on all 11,591 and the `getelementptr` walk at every instruction of the 10,477 files that parse;
the control-flow, `phi`, mask and cast checks ran in full on the 4,962 importable files only (not on
the 4,082 refused at an unsupported intrinsic or the 1,114 parser refusals; on the 1,433
inline-assembly refusals only at the functions before the refused one). Then the 1,509 files whose
round 12 first refusal is one of the three intrinsics were checked at the merged importer: 569
import (410 that call `ctlz` or `cttz`, 159 that call `trap`), and the rest stop at a later
refusal: `nvvm.mbarrier.init.p3` 705 (every `prefetch.tensormap` file), `nvvm.bar.warp.sync` 103,
inline assembly 78 (`multimem.ld_reduce` 68, `redux.sync.add.u32` 10),
`nvvm.read.ptx.sreg.cluster.ctarank` 30 and `memcpy.p0.p0.i64` 24. The scan measures import only
(the importer's checks, not the block checker's): which check stops each of the 569 is the attempt's
to say, and round 13 (below) says it.

**Round 13 of the sweep** ran at the importer and checker of tree 5adb961 (checker revision
`087f6e953573e3bf`), on a copy of round 12's state with order and keep run again at tree e3973eb's
scripts (two paragraphs above). The keep step ran again at tree 5adb961 and wrote the same kept.tsv
and ambiguous.tsv (generation `1e88ed8b23558ea9`, 11,601 kept files); the order and compile steps
did not run. All 11,601 were attempted, in 8 workers, 3,232 s, at most 3.26 GiB a worker
(attempt_runs/20261201T062738Z.1523776.0). Of round 12's 11,595, 10,086 have round 12's outcome and
reason. The other 1,509 are the files whose round 12 first refusal was `prefetch.tensormap`, `trap`,
`ctlz` or `cttz`, which tree 5adb961's importer reads. 940 of them stop at a later importer refusal,
as the scan above found: `nvvm.mbarrier.init.p3` 705 (every `prefetch.tensormap` file),
`nvvm.bar.warp.sync` 103, inline assembly 78 (`multimem.ld_reduce` 68, `redux.sync.add.u32` 10),
`nvvm.read.ptx.sreg.cluster.ctarank` 30 and `memcpy.p0.p0.i64` 24. The other 569 import, and each is
an automation failure; none is proved. Their first failures, from the attempt rows:
- the 159 that call `trap` stop at a call of `llvm.trap`, which the block checker has no case for;
- none of the 410 that call `ctlz` or `cttz` stops at that call. They stop at a branch to a block
  with `phi`s (264), a call of an fp8 conversion helper (101:
  `__kgen_pop_cast_f8e4m3fn_to_f32_branching` 100, `__kgen_pop_cast_f8e5m2_to_f32_branching` 1), a
  `store` (26) or a `getelementptr` (13) whose address is a constant expression of a shared global,
  or a call of a `grid_controls` function (6). The block checker reads the kernel's own blocks and
  returns at the first one that fails, and their `ctlz` can be in a helper:
  test_index_fp8_fp8_index_float8_e4m3fn_5b4ed533's only `ctlz` is in a helper its kernel calls, and
  the kernel stops first at a `getelementptr` in block `%122`.

The 6 new files are automation failures: 4 at an `atomicrmw` (`fuzz_moe_indices` and
`test_moe_indices`) and 2 at a `grid_controls` call (`test_moe_routing_pdl`).
roadmap/kernels/sweep.tsv has 11,815 rows:
- 11,601 of kept files, of 240 function names, 97 library paths and 247 (path, function name) pairs:
  6,064 importer refusals, 5,537 automation failures, 0 proved and 0 counterexamples;
- 214 of no kept file:
  - 26 not compiled, as in round 12;
  - 188 that no test launches (round 12's counts in parentheses): no listed file reaches it 48 (82),
    the files that launch the name launch another function of it or do not say which 3 (4), the
    files that reach it built and emitted a specialization whose name is ambiguous 8 (8), kernels
    credited to no function 86 (42), no specialization of it 12 (12), did not build 12 (22), were
    not compiled 19 (19).

No kept row has the path `-`. The 2 supplied theorems annotate the `bitonic_global_step` rows, as
before. The first gaps of the 11,601, most frequent first:

| files | first gap | functions (the most frequent) |
|---|---|---|
| 3,435 | importer: an unsupported intrinsic (38 of them: `nvvm.mbarrier.init.p3` 767, `nvvm.bar.warp.sync` 653, `nvvm.read.ptx.sreg.cluster.ctarank` 628, `nvvm.cp.async.wait.all` 221, `nvvm.rcp.approx.ftz.f` 180, `nvvm.vote.ballot.sync` 163, `memset.p0.i64` 149, `fabs.f32` 91, `vector.reduce.or.v4i1` 70, `vector.reduce.or.v8i1` 65) | `run` (660), `_topk_cluster_bounded_kernel` (400), `TopKTopPSamplingFromProbKernel` (190), `mla_combine_kernel_split_parallel` (171) |
| 1,515 | importer: inline assembly (`redux.sync.max.NaN.f32` 943, `ex2.approx.ftz.f32` 254, `cvt.rn.f16x2.e4m3x2` 117, `multimem.ld_reduce` 68, `redux.sync.add.u32` 62, `mma.sync` 42, `redux.sync.min.u32` 20, `lg2.approx.ftz.f32` 6, `cvt.rn.satfinite.e4m3x2.f32` 3) | `mla_combine_kernel` (628), `_fa4_splitk_combine_kernel` (352), `naive_blockwise_scaled_fp8_matmul_kernel` (75), `_softmax_warp_kernel` (67) |
| 1,340 | a call of a `grid_controls` function (26 inside a segment) | `gemv_split_k` (135), `gemv_kernel_vector` (104), `_im2col_nhwc_rows_kernel` (68), `gemv_split_k_compute_fn` (64) |
| 1,299 | a branch to a block with `phi`s (12 inside a segment) | `blockwise_scaled_fp8_matmul_nvidia_kernel` (166), `mha` (126), `gemv_kernel_vector` (117), `blockwise_scaled_fp8_gemv_nvidia_kernel` (84) |
| 759 | importer: `fence`, an instruction the parser does not read | `TopKTopPSamplingFromProbKernel` (640), `TopKTopPMaskedProbsKernel` (60), `dispatch_wait_kernel` (37), `combine_wait_kernel` (20) |
| 626 | a loop; the walk mode applies | `matmul_kernel_naive` (154), `naive_grouped_matmul_kernel` (99), `_cumsum_serial_kernel` (65), `matmul_kernel_naive_epilogue_fn` (61) |
| 512 | `sub` with a `ptrtoint` constant operand (334 inside a segment) | `multistage_gemm_kernel` (199), `multistage_gemm_split_k_kernel` (175) |
| 436 | collective calls, every block passes (432 with a loop) | `gemv_split_k` (82), `gemv_kernel_epilogue_fn` (55), `gemv_kernel` (54), `gemv_split_k_compute_fn` (46) |
| 414 | a floating-point `select` of an `fmul contract` result and a `phi` | `rms_norm_gpu_warp_tiling` (276), `rms_norm_gpu_warp_per_row` (115), `rms_norm_gpu_block` (23) |
| 355 | importer: `store atomic` 256 and `load atomic` 96, instructions the parser does not read, or the value `c` (3) | `_allreduce_2stage_kernel` (101), `_allreduce_rmsnorm_exit_concat_kernel` (72), `_allreduce_rmsnorm_fp8_kernel_2stage` (60), the three `_cumsum_row_chain*_kernel` (32 each) |
| 159 | a call of `llvm.trap` | `_allreduce_1stage_kernel` (67), `_reducescatter_kernel` (34), `_allgather_p2p_kernel` (21), `_all_to_all_p2p_kernel` (16) |
| 130 | a `store` (28 inside a segment) | `radix_sort_pairs_kernel` (36), `_histsel_topk_bounded_kernel` (26), `_histsel_topk_kernel` (20), `topk_wrapper` (18) |
| 101 | a call of an fp8 conversion helper (`__kgen_pop_cast_f8e4m3fn_to_f32_branching` 100, `_f8e5m2_` 1) | `naive_blockwise_scaled_fp8_matmul_kernel` (71), `matmul_kernel_naive_epilogue_fn` (10), `naive_blockwise_scaled_fp8_grouped_matmul_kernel` (10), `matmul_kernel_naive` (9) |
| 94 | the mode applies: `coversEntry` holds, so `Kernel.safe_of_admits` gives `Kernel.Safe` at an admission, and no admitted launch, arguments and memory are chosen | `_fcrs_to_krsc` (64), `_transpose_filter_to_nk` (10), `_transpose_qrscf_to_nk` (9), `_repeat_interleave_emit_kernel` (5) |
| 66 | `shufflevector` (12 inside a segment) | `moe_finalize_gather_kernel` (45) |
| 55 | `insertvalue` | `multistage_gemm_split_k_kernel` (39), `batched_matmul_kernel_gpu` (16) |
| 54 | a loop at a block outside the walk mode's fragment | `mha` (47) |
| 47 | `call @llvm.nvvm.cp.async.wait.group` inside a segment | the `multistage_gemm_kernel` family |
| 37 | the mode: a parameter that is not a byval buffer struct, an integer or a pointer | `_concat_gpu_flat_kernel` (23), `_concat_inner_most_single_dim` (9) |
| 34 | `fmul` (33 inside a segment) | `gemv_kernel_compute_fn` (12), `gevm_kernel_compute_fn` (8) |
| 32 | `call @llvm.nvvm.rsqrt.approx.ftz.f` (28 inside a segment) | `rms_norm_gpu_block` (23), `mtp_eh_norm_kernel` (5), `apply_qk_rms_norm_gpu_block` (4) |
| 29 | `fcmp` (9 inside a segment) | `_topk_warp` (9), `group_norm_gpu_multi_block_norm` (8), `_bitonic_merge_local_kernel` (4) |
| 18 | `insertelement` | `_persistent_topk_2048_bounded_kernel` (11), `_persistent_topk_2048_kernel` (7) |
| 15 | a `getelementptr` (2 inside a segment) | `fp8_index_kernel` (13), `multistage_gemm_kernel` (2) |
| 39 | the rest: `maxnum` 13, `and` 12, `atomicrmw` 11, `load` 2, `fadd` 1 | `matmul_kernel_naive_epilogue_fn`, `topp_minp_sampling_kernel`, `_moe_histogram_kernel`, `_moe_scatter_kernel` |

As in every round, "the walk mode applies", "every block passes" and "the mode applies" are facts of
the blocks, not theorems of the kernel: no kept file of the round is proved. The corpus step was not
run this round: tests/sweep/ keeps its 131 files.

**The kept files at the importer and block checker of tree 1a0b4fb** (not a round of the sweep: no
sweep step ran). The importer now refuses a non-constant at an intrinsic's immediate position
(`Intrinsic.imm`), a `switch` whose condition has no integer type, and a global variable or declared
global in the namespace `llvm.`; it compares repeated `phi` edges without expanding constants
(`Ty.sameConst`), reads `-<digits>` names as LLVM's lexer does and refuses a colon not right after a
name. Eight processes parsed and checked (`Module.check`) all 11,601 files of round 13's kept.tsv
(each checked against its sha256) at that importer, against their round 13 attempts: no first
refusal changed (the 5,537 automation failures still import; the 6,064 importer refusals have the
same first refusal), so none of the new checks is the first refusal of any kept file. 831 kept files
call `prefetch.tensormap`: 2,566 calls in 670 files pass a `getelementptr` of the kernel's `byval`
grid_constant parameter and 434 in 161 files the parameter itself, all at `sm_100a`, so each passes
the target check and falls in the domain's unsupported case (a parameter's `byval` copy, not a
constant-space block); none is reached, as 705 of the files stop at `nvvm.mbarrier.init.p3` and 126
at `nvvm.read.ptx.sreg.cluster.ctarank` first. On the 38 largest kept files (3.5-4.9 MB) the parse
takes 97% of the import (28.3-55.8 s a file, about 9.7 s per MB); of the per-function checks, timed
on every defined function, the definitions check takes 56%, the type check 36%, and the control-flow
check and the dominance 1.7%. The block checker now takes `ctlz`, `cttz` and `trap`
(`Intrinsic.argsOnly`). The 569 files that import at tree 5adb961 were attempted again at this
checker (revision `ca4c55ab01c83e5b`, on a scratch state, outside the round): 569 automation
failures, 0 proved. The 159 that call `trap` get past the trap's block and stop at a `store
volatile` in a later block (test_scatter_scatter_pull_uint32_91167318: block `%44`, statement 14),
which the semantics leaves unsupported; the 410 that call `ctlz` or `cttz` have round 13's first
failures, and no first failure names a `ctlz`, `cttz` or `trap` call.

**Round 14 of the sweep** ran at the importer and checker of tree 493c66a (checker revision
`f30c82145464b31d`), on a copy of round 13's state. Only the attempt and table steps ran: order,
keep, compile and corpus did not, so round 13's kept.tsv (11,601 kept files) is the round's. All
11,601 were attempted, in 8 workers, 3,826 s, at most 3.41 GiB a worker
(attempt_runs/20261201T102412Z.3777645.0). 11,442 have round 13's outcome and reason. The other 159
are the files that call `trap`: at tree 493c66a's block checker they get past the call and stop, as
the scan of the paragraph above found, at a `store volatile i32` in a later block, which the
semantics leaves unsupported (`_allreduce_1stage_kernel` 67, `_reducescatter_kernel` 34,
`_allgather_p2p_kernel` 21, `_all_to_all_p2p_kernel` 16, `broadcast_pull_1stage_kernel` 15,
`scatter_pull_kernel` 6). roadmap/kernels/sweep.tsv has 11,830 rows:
- 11,601 of kept files, of 240 function names, 97 library paths and 247 (path, function name) pairs:
  6,064 importer refusals, 5,537 automation failures, 0 proved, 0 counterexamples, as in round 13;
- 229 of no kept file: 26 not compiled, as in round 13, and 203 that no test launches. The table
  step reads the tree's roadmap/kernels/universe.tsv, which has 464 kernels at tree 493c66a (449 at
  round 13's tree). 17 rows are new, all no test launches it: the files that launch the name launch
  another function of it or do not say which 8 (`run` of the AMD matmul and ping-pong matmul, of
  five sm100_structured matmul kernels and of sm100's `conv2d_fprop_kernel`), no listed file reaches
  it 9 (`run_with_compute_fn` and `run_with_epilogue_fn` of the AMD matmul, the ping-pong matmul and
  sm100_structured's default `matmul_kernels.mojo`, `run_splitk` of sm90's `matmul_kernels.mojo`,
  and `kernel` of sm100 attention's `kernel.mojo` and `mla_decode_sparse_qkv_fp8.mojo`). 2 are gone
  (`kernel` of `compress_windows.mojo` and `run` of the CPU `mha.mojo`). The other 212 have round
  13's outcome and reason; the 203 by reason: no listed file reaches it 56, the files that launch
  the name launch another function of it or do not say which 10, a specialization whose name is
  ambiguous 8, kernels credited to no function 86, no specialization of it 12, did not build 12,
  were not compiled 19.

The first gaps are round 13's table above with one change: the row of the 159 `llvm.trap` calls is
gone, and the `store` row has 289 files (28 inside a segment), 159 of them at a `store volatile`.
No kept file of the round is proved. The corpus step was not run: tests/sweep/ keeps its 131 files.

**The kept files at tree 8a733e2's importer and target check** (a scan outside the round, of round
14's 11,601 kept files, from a copy of that tree: `parse` and `Module.check`, then `Func.targetBad`
at the first defined function of each file that parses; 8 shards, 21:50, at most 3.17 GiB a process).
No first refusal of the importer changes: the 6,064 importer refusals have round 14's messages, and
the 5,537 automation failures still import, with no immediate-position, call-site `immarg` or colon
refusal. The target check, which the attempt does not run, passes 10,091 files (1,114 do not parse)
and refuses 396, each at a minimum not met and none at an unrecognized target: at the barrier 210,
`shfl.sync.bfly` 168, `shfl.sync.idx` 17 (the barrier and the shuffles, sm_30, not gated at tree
493c66a) and `griddepcontrol.wait` 1 (refused at tree 493c66a too). Each of the 396 is a module
whose defined functions do not all give one `"target-cpu"` (`sm_80` and none in 395, `sm_100a` and
none in 1; in the example, `blockwise_scaled_fp8_gemv_nvidia`'s kernel gives `sm_80` and the helper
`__kgen_pop_cast_f8e4m3fn_to_f32`, `internal` with `alwaysinline` only, gives none), so the module's
target, `Module.cpu`, is unknown and meets no minimum. 263 of them are automation failures of round
14: they import, and a theorem at their launch is now refused at the target; the other 133 are
importer refusals. The target's value per file: `sm_80` 5,137, `sm_100a` 4,991, `sm_90a` 359 and
none 531 (a file once per value it gives); no `f` target and no value outside the table. No corpus
file is refused: 120 of the 127 import, the 7 others refused at the inline assembly of REFUSALS.tsv,
and the target check passes all 127.

**Round 15 of the sweep** ran its attempt at the importer and checker of tree e10909d (checker
revision `8e4279ffd5489a55`) and its table at tree e1fbadb's scripts, whose checker revision is the
same. Compile and corpus did not run, so the round's compiled files are round 14's. Order and keep
ran at tree e10909d on a copy of round 14's state and keep 13,153 files. The attempt took them in
four runs of 8 workers; each run but the last was stopped by its timeout and merged its completed
rows, which the next run reused (3,531, 2,772, 3,197 and 3,653 files in 3,156, 2,385, 2,390 and
1,446 s: 9,377 s in all, about 0.71 s a file; at most 3.45 GiB a worker in the last run,
attempt_runs/20261201T173742Z.1782316.0). The table ran on a reflink copy of that state after order
and keep at tree e1fbadb's scripts, which keep the same 13,153 rows (file, source, function, kernel,
sha256) and add their `line`; roadmap/kernels/universe.tsv has 477 kernels at that tree.
roadmap/kernels/sweep.tsv has 13,372 rows:
- 13,153 of kept files, of 254 function names, 113 library paths, 269 (path, function name) pairs
  and 270 definitions (path, function name, line): 7,632 importer refusals, 5,521 automation
  failures, 0 proved, 0 counterexamples. 11,562 are round 14's files (by sha256 and kernel), each
  with round 14's outcome and reason. 1,591 are new: 1,573 importer refusals and 18 automation
  failures, of `kernel` of sm100 attention's `kernel.mojo` 1,118, `kernel` of
  `mla_decode_qkv_fp8.mojo` 104, `run` of sm100_structured's `matmul_kernels.mojo` 69, and others.
  39 of round 14's kept rows are not kept: 38 that the keep leaves unreached, with the why "the file
  neither reaches nor imports the one function of its name" (`mha` 35 and `mha_splitk_reduce` 3, of
  `mha.mojo`), and 1 now credited to its test file's own `mtp_eh_norm_base_kernel`;
- 219 of no kept file: 26 not compiled, as in round 14, and 193 that no test launches, by reason:
  the files that reach it built and emitted kernels credited to no function 103, no listed file
  reaches it 40, no specialization of it 16, were not compiled 13, did not build 12, the files that
  reach it emitted a specialization the keep credits to no function 7 (each with the why "two or
  more functions match its name alike"), and the files that launch its name launch another function
  of it or do not say which 2. 176 rows have round 14's function, path, outcome and reason. A row is
  now one definition: `int8_matmul.mojo`'s two `run`s (lines 697 and 1045) are two rows. 15 of round
  14's no-kept rows now have kept files (the examples `vector_addition` in two directories,
  `mandelbrot`, `naive_matrix_multiplication`, `color_to_grayscale`, `sum_kernel`,
  `tiled_matmul_kernel` and `top_k_gpu`, sm100 attention's `kernel`, sm100 conv2d's `run`, and five
  library kernels), and 1 is no longer a kernel of the universe (`color_to_grayscale` of
  `image_pipeline.mojo`).

The first gaps are round 14's, with the counts that the 1,591 new and the 39 gone rows move: an
unsupported intrinsic 5,008 (3,435 in round 14; 42 intrinsics, `nvvm.mbarrier.init.p3` in 1,737,
`nvvm.read.ptx.sreg.cluster.ctarank` in 768, `nvvm.bar.warp.sync` in 653), inline assembly 1,510
(1,515), a call of a `grid_controls` function 1,313 (1,340), a branch to a block with `phi`s 1,297
(1,299), a loop where the walk mode applies 624 (626), a call of an fp8 conversion helper 112
(101), the mode applies 96 (94). The 1,573 new importer refusals are each at an unsupported
intrinsic (`nvvm.mbarrier.init.p3` 970, `nvvm.read.ptx.sreg.cluster.nctaid.x` 234,
`nvvm.read.ptx.sreg.cluster.ctarank` 140, `nvvm.elect.sync` 51, and 9 others). Of the 18 new
automation failures, 11 stop at an fp8 conversion helper's call, in 2 the mode applies (the two
`vector_addition` examples), and 1 each stops at a loop where the walk mode applies
(`naive_matrix_multiplication`), an `fptoui` (`color_to_grayscale`), an `atomicrmw` (`sum_kernel`),
an `fmul` between collective calls (`tiled_matmul_kernel`) and a branch to a block with `phi`s
(`top_k_gpu`). The round's rows are at tree e10909d's checker, not tree 451077e's (revision
`cd9e838899b24af1`): the attempt does not run the target check, and the next paragraph's scan finds
that tree 5499d0b's importer changes no first refusal of the 12,869 kept files it covers. No kept
file of the round is proved. The corpus step was not run: tests/sweep/ keeps its 131 files.

**The kept files at tree 5499d0b's importer and target check** (a scan outside the round, of round
15's 13,153 kept files, each checked against its sha256: `parse` and `Module.check`, then
`Func.targetBad` at the first defined function of each file that parses, at this check and at tree
e10909d's; 8 shards, stopped at a time limit of 2,700 s). It covers 12,869 files: the 284 largest
(2.79 to 4.26 MB) were not reached, each an importer refusal of the round. No first refusal of the
importer changes: the round's 5,521 automation failures import, and the 7,348 importer refusals
covered are refused with the round's message (its first 60 characters compared), 1,114 of them at
the parse; no defined function has an `immarg` parameter. The target check refuses no file. 398
files that tree e10909d's check refuses at a module with no one `"target-cpu"` (the barrier 210,
`shfl.sync.bfly` 170, `shfl.sync.idx` 17, `griddepcontrol.wait` 1) pass, since the module's target
is now the one target its functions state (`sm_80` beside a helper that states none in 397,
`sm_100a` in 1): these are round 14's 396 of the paragraph above and 2 new files of round 15. 263 of
them are automation failures of round 14, 133 importer refusals of round 14, and the 2 new files had
no attempt then. No file is refused at PTX's target, at the library's `sm_70` for the barrier and
the shuffles (no module is below `sm_80`), at a PTX ISA version, at an inline-assembly form's row
(`cpAsyncCgSrc` in 795 files and `cpAsyncCg` in 402, all at `sm_80` or higher with `+ptx81` or
more), at a `+sm_` feature, at two `+ptxNN` values or at a `"target-cpu"` that names no target:
11,755 pass, 1,114 do not parse. Every module that parses states a target, `sm_100a` in 6,268 files,
`sm_80` in 5,057 and `sm_90a` in 430 (and in 544 files a helper states none), with `+ptx88`,
`+ptx81` and `+ptx85` exactly (and `+sm_100a`, `+sm_80` and `+sm_90a`), so no module's PTX bound
comes from its target alone. No corpus file is refused: 120 of the 127 import, the 7 others refused
at the inline assembly of REFUSALS.tsv, and the target check passes all 127.

**Round 16 of the sweep** ran its attempt at the importer and checker of tree 451077e (checker
revision `cd9e838899b24af1`) and its table at tree 5ce0e84's scripts, whose checker revision is the
same. Compile and corpus did not run, so the round's compiled files are round 14's. Its state was a
copy of round 15's as round 15's table read it: order and keep at tree e1fbadb's scripts, which are
tree 451077e's (scripts/*.py and roadmap/kernels/universe.tsv the same), and the 13,153 kept files.
The attempt took them in four runs of 8 workers; each run but the last was stopped by its timeout of
2,400 s and merged its completed rows, which the next run reused (3,446, 1,574, 3,220 and 4,913
files in 2,385, 2,387, 2,391 and 2,000 s of attempts, runs.tsv's: 9,163 s in all, about 0.70 s a
file; at most 3.49 GiB a worker in the last run, attempt_runs/20261201T210535Z.283539.0). Each of the
13,153 rows has round 15's outcome and reason (by sha256 and kernel; the reason compared in full),
so tree 451077e's checker changes no row. The table ran on a reflink copy of that state after order,
keep and the attempt at tree 5ce0e84's scripts and roadmap/kernels/universe.tsv (477 kernels at
modular/modular@483e1348): the table there refuses the state as the attempt left it (its order.tsv
has no format line, its kept.tsv names no universe commit), so order and keep ran again there and
keep 13,188 files; the attempt took the 35 new ones (44.5 s, at most 3.31 GiB).
roadmap/kernels/sweep.tsv has 13,405 rows:
- 13,188 of kept files, of 256 function names, 113 library paths, 271 (path, function name) pairs
  and 272 definitions: 7,634 importer refusals, 5,554 automation failures, 0 proved, 0
  counterexamples. 13,153 are round 15's files, each with round 15's outcome and reason; 228 of
  them are now credited to `mha.mojo`'s `_bmm0_bs` (133) or `_bmm1_bs` (95), not to `mha`, since
  the `@__name` template of each reads more of the kernel's name than `mha` does. The 35 new ones
  are kernels of those two functions (18 and 17) that round 15 left with the why "the file neither
  reaches nor imports the one function of its name" under `mha`: 33 automation failures (27 at a
  call of a `grid_controls` function, 3 at a branch to a block with `phi`s and 3 at a loop where
  the walk mode applies) and 2 importer refusals at inline assembly;
- 217 of no kept file: 24 not compiled and 193 that no test launches, each reason with round 15's
  count. 215 are round 15's rows. The two
  `mla_graph.mojo` rows (`_mla_split_dispatch_triple_kernel` and `_mla_split_row_lengths_kernel`)
  are at their lines of modular/modular@483e1348, 5520 and 5704 (round 15 gave bead9c4fd's 5290
  and 5474), and the two not-compiled rows of `_bmm0_bs` and `_bmm1_bs` of
  test_mha_fallback_pdl_wait.mojo are gone, the kernels of their names that file emits now being
  theirs. No row is of a launch that does not tell which definition it is, and no row gives the
  why of a reach `:-` or of a file's own function.

The first gaps are round 15's, with the 35 new rows: a call of a `grid_controls` function 1,340
(1,313 in round 15), inline assembly 1,512 (1,510), a branch to a block with `phi`s 1,300 (1,297)
and a loop where the walk mode applies 627 (624); every other count is round 15's. The round's rows
are at tree 451077e's checker, not this tree's (revision `2a84196d56804f74`): the trees between them
change, in the files the revision digests, docstrings, the modules' paths and namespaces (GPUProof/
to MojoProof/Core), `kept` by access ranges (`MojoProof.Core.keptFrom`; `MojoProof.Core.kept_iff`,
its statement unchanged, says it is the same Boolean), `Kernel.firstFail`'s memories in one fold
(its message the old body's by reading the code, not by a theorem), `Kernel.check` and `Kernel.mems` by
`Kernel.turns`, `Kernel.apartWhy` by `Kernel.apartBelow`, the target check, which the
attempt does not
run, the release of the aligned barrier and `mma` (the participants' decisions, then also at the
cycles that contain the site, then at every round of cutting them, and refused in a cycle with
several entries, then of the blocks the entry block reaches, then with the callers' call numbers),
the race check's pass with its clocks and fences in a walk of their own (`MojoProof.Core.Scan.ticks`),
each clock joined in place (`MojoProof.Core.joinClock`), the admission's race check by access and
range of keys (`MojoProof.Core.racyByKey`, equal to `racy` by `MojoProof.Core.racyByKey_eq`) and its
sort's merge giving one element a step (`MojoProof.Core.keyMerge`), a branch on `undef`, the address check's decision (the blocks sorted by
start, `Kernel.apartBelow`, its statement of every two blocks `Kernel.apartBelow_iff`), `mojo_safe …
at`'s `safe_at` (from its `apart`, the admission decided once), scripts/SafeSweep.lean's witness
theorems and their text (the digest pin after the import, and the origin comment), and
`mojo_kernel`'s `mat` clause with no terms (it derives the paths and the chain) and that
derivation's two refusals (a block with no exit among the exits given, a branch to a label no
block has; no clause the attempt runs changes), the statement lookup in one place (`Func.stmtAt`,
which `Valuation.stmt` and the payload checks' definitions read, its body the lookup they each
wrote) and the start at a relation of memories (`Sym.Grid.start_ok_at`, `Sym.launchArgs_res_at`,
of which `Grid.start_ok` and `launchArgs_res` are the cases at every memory), no definition
computing another value, and this tree's revision also digests the packages' module sources, which
round 16's did not; the round's rows are not attempted again at this tree, and its compile records
are of an earlier format than this tree's (no launcher or source copy digest), which keep and the
table refuse until each test is compiled again (`compile it again`). No kept file of the round is
proved. The corpus step was not run: tests/sweep/ keeps its 131 files.

## Next: the spec-free mode with warp shuffles (plan)

No theorem of this section exists; it is the plan for the files whose first gap is a warp
shuffle (round 4: 858 at `shfl.sync.idx`, 143 at `shfl.sync.bfly`; round 5: 283 files with
collective calls whose blocks all pass, every one with a loop; round 6: 339, 217 of them with the
CTA barrier, every one with a loop; round 7 and round 8: 373, 235 of them with the CTA barrier,
every one with a loop).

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
That release is PTX's meaning at `sm_70` and higher (section 9.7.10.6: each thread waits "until
all non-exited threads corresponding to membermask have executed shfl.sync with the same
qualifiers and same membermask value"); a module whose target is below `sm_70` is refused at the
launch (`Func.targetBad`, this library's `sm_70` for the shuffles and the barrier, docs/TRUST.md
T21), since the Notes of sections 9.7.10.6 and 9.7.15.1 require convergence at `sm_6x`.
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

## `fmul contract` operands through a `phi` (plan)

No theorem of this section exists; it is the plan for an `fmul contract` result that reaches an
`fadd` or `fsub contract` through a `phi`, which today is one case of TRUST T9's assumption
(the code generator performs no contraction the semantics does not offer, and the semantics does
not fuse along that path; MojoProofTest/Eval.lean's `oracleTests` has the control).

What the semantics would do. `enter` (MojoProof/Sem/Thread.lean:1295) sets each `phi`'s register
with no `fmul contract` operands (`f.set st.res (some v) none`). The change: each `phi`'s record
is `f.prodOf v` (Thread.lean:1138) of its incoming operand `v` for the edge, read from the frame
`f` before any `phi` is set, as its value is (the `phi`s take their values together, LangRef,
"'phi' Instruction"): none for a constant, the register's record for a register. The
semantics' lemmas about `enter` then need the record term in the fold: `enter_fields`
(MojoProof/Sym/Rel.lean:804) and `SState.enter_ok` (Rel.lean:845), `enter_contractOff`
(MojoProof/Sem/ContractOff.lean:641), `enter_skel` (MojoProof/Sem/SkelExec.lean:1272),
`enter_closed` (MojoProof/Sem/Closed.lean:205), `enter_retrace` (MojoProof/Sem/Schedule.lean:549),
`enter_fn` (MojoProof/Sem/SkelStep.lean:245), `enter_allocas` (MojoProof/Sem/Writes.lean:363),
`enter_of_find` and `enter_of_phiOps`
(MojoProof/Sym/OblLemmas.lean:1726, :1865) and `enter_rel` (MojoProof/Sym/Payload.lean:990);
`enter_congr` (Rel.lean:756) already has the premise `g.prods = f.prods`. Every module rebuilds.

What the block checker needs: no change. It enters a block's `phi`s through `Exit.phi` and
`Valuation.into_of_enter` (MojoProof/Sym/Loop.lean:1086), which takes the next block's `fmul
contract` operands from the frame `enter` gives; the next block's summary reads a `phi`'s register
as an entry register, whose record `Rel.prods` (Rel.lean:108) reads from the valuation and which
`SState.noProd` (MojoProof/Sym/Checker.lean:161) refuses as an arm of a floating-point `select`.

What the automation needs. `mojo_obl` computes a register's `fmul contract` operands at a
valuation (`prodOf`, MojoProof/Sym/Obl.lean:1573), and at an edge into blocks with `phi`s
(Obl.lean:1627-1646) it uses two lemmas that become false for a `phi` whose incoming operand is
an `fmul contract` register:
- `Valuation.intoWith_prods_phi` (OblLemmas.lean:2060): a register a `phi` sets has none after
  the edge. It is replaced by the incoming operand's record, read from the frame before the
  `phi`s are set: with the same premises (the exit `hx`, the destination `hd`, the function `hF`,
  the operands `hops` and their values `hxs` in the edge's scope, so that `enter` succeeds) and
  `(some r, t, v)` the last entry of `ops` whose register is `r`,
  `(V.intoWith c l S).prods r = (V.frameAtWith c l S).prodOf v`. For `v = .loc q` that is
  `(V.afterWith c S).prods q` (the frame's operands are those after the block), which `prodOf`
  computes as for any register after the block; for a constant it is none.
- `Valuation.intoWith_prods_phi_none` (OblLemmas.lean:2172, by `foldl_set_prods_of_none`, :2154):
  a register with none after the block has none after the edge, whether or not a `phi` sets it,
  with no operand evaluated. It is false when a `phi` sets the register from a register with a
  record. It keeps its form with one more premise: every entry of `ops` whose register is `r` has
  an operand with none in the frame before the `phi`s
  (`∀ e ∈ ops, e.1 = some r → (V.frameAtWith c l S).prodOf e.2.2 = none`), still with no operand
  evaluated: `Valuation.intoWith_phi_of` (:2095) then folds `f.set st.res (some v) (f₀.prodOf w)`
  with `f₀ = V.frameAtWith c l S` fixed, and `foldl_set_prods_of_none`'s step reads `f₀`'s record.
- Obl.lean:1636 tries the second (now with the extra premise, by `prodOf` of each operand
  register after the block), then the first (`phiVals` for `hxs`, then `prodOf` of the operand).
  `Valuation.intoWith_prods_phi_ne` (OblLemmas.lean:2129: a register no `phi` sets keeps its
  operands) stays.

Which obligations change: those whose value reads a `phi`'s register's record at the entry of
the block after the edge, the `.ok` obligations (and values) of an `fadd` or `fsub contract` node
with that register as an operand. For an `SNode.fbin` node `mojo_obl` uses
`SNode.eval_fbin_ofFloat` (OblLemmas.lean:1220), whose premises `a.prods V = none` and
`b.prods V = none` it proves by `prodOf` (Obl.lean:1137-1150); with a record those premises fail,
and the node's value is the fused one, which needs the route of `SNode.fbinP` (the operands'
factors as float pairs, `laneOf_prodsWith_none`, Obl.lean:1170-1187) at an entry register. Where
every incoming operand is a constant or a register with none, the values are unchanged and only
the proof terms change: the naive matmul kernel's `%48 = phi float [0.0, %45], [%66, %52]` and
`%68 = phi float [%48, %51]` (`%66` an `fadd contract`; MojoProofTest/SymPhi.lean), and
MojoProofTest/Obl.lean's `%inext` (an integer `add`).

## Calls of defined functions (plan)

No theorem of this section exists; it is the plan for the files whose first gap is a call of a
defined function: round 5's 830 files, each at `call void @max_gpu_primitives_grid_contr…()`,
whose callee (`define internal void …() #0`, the group `#0` with `noinline` and target attributes
only) is one block, `call void @llvm.nvvm.griddepcontrol.wait()` then `ret void`. The block
checker refuses the call: `SState.stmt`'s call cases are of declarations `P.intrinsics` names.
The node the plan gives the formals and the result, `SNode.arg x` (MojoProof/Sym/Term.lean:231),
exists: its value is its operand's (`SNode.eval`, Term.lean:559), `SNode.factors` (Term.lean:237)
gives `none` for it (both tested in MojoProofTest/SymCallDef.lean), and every function over
`SNode` has its arm; no summary the checker makes has one yet.

What the semantics does. `exec` of a call of a function with blocks evaluates the arguments,
gives them to `withAttrs` at the parameters' and the call site's attributes (fast-math flags, a
call-site attribute other than `noundef` and a `byval` parameter are unsupported) and returns
`.call g vs`. `step` then takes the entry block `g.blocks[0]?`, checks `g.check` and, when `g` is
`norecurse`, that no frame of the stack runs `g`, and pushes the callee's frame: the registers the
parameters' names to `vs`, no `fmul contract` operands, no `alloca` blocks, `dest` the call's
result register, `outer` the caller's blocks. Each statement of the callee is one step, and its
`ret` ends the callee's `alloca` blocks and sets the caller's result register to the value (by
`withAttrs` at `g.ret` and `g.retAttrs`), the caller's `pc` one past the call. So a call whose
callee's block has `L` statements before its `ret` is `L + 2` steps of the thread, not one: the
call's step (`exec` gives `.call fn vs`, MojoProof/Sem/Thread.lean:1253, and `step` pushes the
callee's frame, Thread.lean:1565-1562), one step for each of the `L` statements, and the `ret`'s
step (Thread.lean:1593-1586), which pops the frame; each step adds 1 to the thread's step count
(`t' := { t with k := t.k + 1 }`, Thread.lean:1558). A helper that is only `ret void` takes 2.

What is to be proved, for which callees. One case of `SState.stmt`, for every program: a call,
with a result register or none, of a module function `g` with blocks, when these checks pass,
each decided when the caller's block is summarized:
- `g` has one block, so no branch and no `phi`; its terminator is `ret void`, or `ret` of an
  operand with an entry in the callee's state (`SState.op`);
- its statements are in the block checker's fragment at the `alloca` flag off, with no call of a
  function with blocks (so no recursion and no deeper frame) and, in the first version, no node
  or effect that names a statement by block and position or reads the memory (no `load`, `store`,
  `getelementptr`, constant operand node (`SNode.constAt`, `SNode.globalAt`), `SNode.callAt`, or
  `icmp` or `ptrtoint` of pointers; item 2 below), so its summary has no effect;
- the call has no fast-math flags and no call-site attributes, and `g` no parameter or result
  attributes, so `withAttrs` gives back its value (a lemma: `withAttrs l m t [] v = .ok v`); each
  argument has an entry in the caller's state (`SState.op`: a register, an integer constant,
  `null`, or a float constant's node), and there are as many arguments as `g` has parameters;
  `g.check P.module` passes;
- every actual argument, used by the callee or not, gets the obligation that its entry evaluates
  (`Cond.ok x`, MojoProof/Sym/Term.lean:761): `exec` evaluates all of them before it looks the
  callee up (`args.mapM`, MojoProof/Sem/Thread.lean:1240), so a call with an argument that faults
  faults whatever the callee reads, and the callee's summary, which reads only the formals it
  uses, would not show it (an argument's fresh node, below, appended by `SState.def`,
  MojoProof/Sym/Checker.lean:185, gets that obligation as its own `.ok`);
- `g` is not the caller, and the caller's effects before the call make no `alloca` block.

**Formals and the result are fresh value-only nodes.** The interpreter's call entry gives the
callee's frame the formals' values and no `fmul contract` operands (`prods := fun _ => none`,
MojoProof/Sem/Thread.lean:1573), and its `ret` gives the caller's result register the value with
none (`g.set f.dest v none`, Thread.lean:1599). So the callee's state does not take the caller's
entries for its formals: the call appends to the table, for each formal, a new node `SNode.arg x`
of the argument's entry `x` in the caller's state, whose value is `x`'s and which has no `fmul
contract` operand terms (`SNode.factors` gives `none` for it), and sets the formal's register to
that node. Then a literal argument is a node too, so `Rel.wf` (every register the block set is a
node of the table, MojoProof/Sym/Rel.lean:110) holds of the callee's state, and `Rel.prods`
(Rel.lean:108) holds of the callee's entry frame, since `regProdIn` of a formal is the new
node's operands, none (MojoProof/Sym/Checker.lean:124, MojoProof/Sym/Term.lean:244). A caller's
`fmul contract` node passed to a helper that returns `fsub contract` of that formal and another
is the case this settles: in the callee the formal's node has no operand terms, so its
`fsub contract` is the node `SNode.fbin` (`SNode.fbinOf` of no operands), unfused as the
interpreter computes it, and the caller's factors do not reach it. After the `ret`, the caller's
result register is set to one more fresh node `SNode.arg y` of the `ret` operand's entry `y`,
again with no operand terms (as Thread.lean:1599 records none), so no restriction on the
returned operand's node is needed and a returned constant is a node. A `select` in the callee
whose arm is a formal passes `SState.noProd` (its node has no operand terms); before, an arm that
is a register at the block entry did not.

The callee's block is summarized by `SState.stmt` itself, from a state with the caller's table
(and the new nodes), the formals' registers set to their nodes, no effect and no obligation, and
the flag `callee` on: a field of `SState` of default `false`, as `alloca` is one (Checker.lean:150),
by which `SState.op` of an unset register is `none` (its case `.loc r`, Checker.lean:171, reads
`σ.regs.lookup r` in place of `some (σ.get r)`, whose fallback `.reg r`, Checker.lean:156,
evaluates at the valuation's entry registers, Term.lean:288, the caller's), since the callee's
frame has only the formals' registers (Thread.lean:1571). So the callee's state has no fallback: no
entry of it is `.reg r`, no node it appends reads the valuation's entry registers or operands
(`SVal.eval` and `SVal.prods` of `.reg r`, Term.lean:288, :279), and a callee statement that reads
a register its block does not set (which the importer's dominance check refuses already) is
refused by the checker case. Its float constants' nodes (`SNode.flit`) are appended
too, as `SState.start` makes them only for the caller's block (`litNodes`, Checker.lean:619), so
`Rel.lits` (Rel.lean:115) holds. The step offsets are `n + 1` to `n + L`; then the caller's
registers are back, the result register set to its fresh node, the callee's obligations appended
to the caller's, and the next statement is at offset `n + L + 2`.

The caller's prefix is frozen. A valuation names its function (`Valuation.fn`, Term.lean:257),
and an effect or a node that names a statement by block and position looks the statement up
there (`Valuation.stmt`, Term.lean:268): `SEff.apply` of a `load`, `store` or `alloca` effect and
the nodes `SNode.constAt`, `SNode.globalAt`, `SNode.gep` and `SNode.callAt`. A relation of the
callee's frame at `{ V with fn := g }` that kept the caller's effects (`Rel.mem`, Rel.lean:117:
`SEff.run` of them is the frame's memory) would replay a caller's `store` before a call of a pure
`ret void` helper at the callee's statement of that block and position. So the callee's relation
is at the valuation `{ V with fn := g, mem := mi }`, `mi` the memory the caller's effects made
(the caller's `Rel.mem`), with the callee's state's effects empty: the caller's effects are
evaluated once, before the call, and not replayed. The caller's nodes are not evaluated again
either: the relation takes their values `vs` as given (`Rel V vs …`), evaluated at `V`. The
valuation keeps `V.regs` and `V.prods`, so a new node of an argument that is a caller's register
at its block entry (`SVal.reg r`) has the caller's value there. The other choice, qualifying
every statement reference by its function (a function name in each of the constructors above and
in `Valuation.stmt`), changes every constructor and proof that names a statement, for callees
that, in the first version, name none; it is for the version with callees' `load`s and `store`s.
The `grid_controls` callee is the instance with no parameter, `L = 1`, a statement of no node and
no effect (`llvm.nvvm.griddepcontrol.wait`, `griddepWait`, MojoProof/Sym/Checker.lean:490) and
`ret void`: no name is tested.

How the frame stack enters the soundness proof. `SState.stmt_sound` is of one `exec` step, and
`SState.run_ptrs` (MojoProof/Sym/Block.lean:1244) of one thread step per statement, in a relation
`Rel V vs f σ fi mi` (Rel.lean:88) whose frame runs the valuation's function `V.fn` (`Rel.vfn`,
Rel.lean:96) and reads an unset register at `V.regs` (`Rel.regs` by `regVal`, Rel.lean:105,
Checker.lean:108). What each item of the plan becomes:
1. **Step counts.** `SState.run` already gives `SState.stmt` a statement's position and its
   step offset apart (`p0 + n` and `n`); it advances the offset by the statement's steps
   (`Stmt.steps`, below: `1`, or `L + 2` in the new case: the call step pushes the frame,
   Thread.lean:1565-1562, each callee statement is one step, and the `ret` step pops it,
   Thread.lean:1593-1586), and `Summary`
   gets its steps beside `len`, its statements: `Steps` in `SState.run_ptrs` (whose `kk = V.k +
   n` ties the two today), `EndsWith`, `EndsAt` and the walks' chains count steps, the frame's
   position counts statements.
2. **The callee's relation.** `Rel` gets the entry registers `ρ` and `fmul contract` operands
   `π` as parameters in place of `V.regs` and `V.prods` in `Rel.regs` and `Rel.prods` (`regVal`
   and `regProdIn` read them for an unset register; `V.regs` and `V.prods` for the caller, as now;
   `fun _ => none` for the callee's frame, Thread.lean:1571-1560). They are tied to the registers
   the checker falls back to by the state's mode: in the caller's mode (`σ.callee = false`) an
   unset register's entry is `.reg r`, whose value and operands are the valuation's (`W.regs r`
   and `W.prods r`, Term.lean:288, :279), so the relation is sound only at `ρ = W.regs` and
   `π = W.prods` (`SState.run_from`'s premise, below); in the callee's mode (`σ.callee = true`)
   the checker falls back to no register (the flag above), so the run reads `ρ` and `π` at no
   register it reads, and `fun _ => none` is free. The relation is at the valuation
   `{ V with fn := g, mem := mi }` (the frozen prefix above), with the callee's state's effects
   empty, so its `Rel.mem` is `SEff.run` of no effect, `mi`, its `Rel.trace` (Rel.lean:119) holds
   of `mi` itself, and its `Rel.allocas` (Rel.lean:101) of the callee's empty `allocas`. The
   formals are set registers of the callee's state, bound to the fresh nodes, so `Rel.regs`
   holds of them by the nodes' values and `Rel.prods` by their having no operand terms; `Rel.wf`
   and `Rel.fwf` (Rel.lean:110, :112) hold as the nodes are appended to the table. The first
   version's nodes evaluate alike at `V` and there, since they name no statement and read no
   memory (a lemma of `SVal.eval` at two valuations with the same context, step count, entry
   registers and operands); a node that names a statement (`SNode.callAt lbl pc …`) needs its
   function in its statement reference, the other choice above.
3. **`SState.callDef_sound`.** From `Rel` before the call: `exec` gives `.call g vs`
   (Thread.lean:1239-1240: the arguments' values, through `withAttrs` with no attributes, no `byval`),
   `vs` the values of the arguments' fresh nodes; `step` checks `g.check` and pushes the callee's
   frame (Thread.lean:1565-1562), which the callee's relation describes; `SState.run_from` (below),
   general in the frames below (here the caller's and `rest`), runs the `L` statements at the frozen
   valuation, in the callee's mode (`σ.callee = true`, so its premise on `ρ` and `π` holds with
   nothing to show at `ρ = π = fun _ => none`); the `ret` step ends no block (the callee's `allocas`
   are empty) and sets the caller's result register to the value with no operands (Thread.lean:1599),
   which the result's fresh node and `Rel.prods` at the caller describe. Back at `V`: the caller's
   effects are unchanged (the callee's summary has none), so the caller's `Rel.mem` and
   `Rel.allocas` carry over; the callee's nodes, appended to the table, have the values at `V` they
   have at the frozen valuation (item 2's lemma); its obligations, which name its nodes only, hold
   at `V` as there. Premises beyond `Rel`: the checker case's checks, and that no frame of `rest`
   runs `g` and `g` is not the caller, by name (item 4). Conclusion: `Steps` from `⟨fi :: rest, k⟩`
   to `⟨fi' :: rest, k + L + 2⟩` with `Rel` at `V` after the call, which the caller's run with calls
   (`SState.run_calls`, below) uses for the new case where `SState.run_ptrs` uses
   `SState.stmt_sound`.
4. **The stack premise.** `step`'s `norecurse` test reads the whole stack, by name
   (`(f :: rest).any (·.fn.name == g.name)`, Thread.lean:1568-1557), which a summary does not see:
   the caller's run with calls (`SState.run_calls`, below) gets the premise that no frame of
   `rest` runs a function the summary calls (`hstack`), and the checker case checks that `g` is
   not the caller (`g.name ≠ V.fn.name`), which is the frame `f` of the test. The mode's theorems
   use it at the kernel's frame, where `rest = []` (`Thread.start` gives each thread one frame,
   Thread.lean:1787). The premise is stronger than the test, which only a `norecurse` callee
   runs; the first version needs no more. The frozen prefix does not change this item: the test
   reads frames' functions, not the valuation. The callee's run (`SState.run_from`) needs no
   stack premise: its statements call no function with blocks, so no step of it reaches the
   test.

**The callee's run: a suffix-evaluation invariant.** `SState.run_ptrs` cannot run the callee's
statements at the callee's valuation `W = { V with fn := g, mem := mi }`: its premise
`Good W vs σf` (MojoProof/Sym/Block.lean:1216) asks `vs = vals W σf.nodes ++ ws`, every node of
the table evaluated at `W` (`vals`, Term.lean:619), the caller's included, and a caller's `load`
node (`SNode.load lbl pc p`, Term.lean:517) looks its statement up in `W.fn = g`
(`Valuation.stmt`, Term.lean:268): at a `ret void` helper there is no `load` at the caller's
`lbl` and `pc`, so the node gives `.unsupported "symbolic load at no load"` where the caller's
table has the load's value, and `Good W vs σf` is false (so for `SNode.gep`, Term.lean:512,
`SNode.call`, :503, and `SNode.constAt` and `SNode.globalAt`, `SNode.evalMore`, :431). The
caller's nodes are not evaluated again: their values are the frozen `vs₀`, and only the nodes
the callee appends are evaluated, at `W`, on the values before them:

```lean
/-- The values of table `ns` whose first `vs₀.length` nodes have the frozen values `vs₀` (the
caller's, at the caller's valuation) and whose later nodes evaluate at `W` on the values before
them; `valsFrom V [] ns = vals V ns`. -/
def valsFrom (W : Valuation) (vs₀ : List (Except Fault Val)) (ns : List SNode) :
    List (Except Fault Val) :=
  (ns.drop vs₀.length).foldl (fun vs nd => vs ++ [nd.eval W vs]) vs₀

/-- `Good` with the first `vs₀.length` values frozen; `GoodFrom V [] vs σ ↔ Good V vs σ`. -/
def GoodFrom (W : Valuation) (vs₀ vs : List (Except Fault Val)) (σ : SState) : Prop :=
  (∀ d ∈ σ.obls, d.Holds W vs) ∧ (∃ m, SEff.run W vs σ.effs = .ok m) ∧
    ∃ ws, vs = valsFrom W vs₀ σ.nodes ++ ws

/-- The function with blocks that statement `st` calls (`exec` gives `.call fn vs` for it,
Thread.lean:1250-1240), or `none`. -/
def Stmt.callee (P : Program) (st : Stmt) : Option Func :=
  match st.inst with
  | .call _ _ (.fn g) _ => (P.module.funcs.find? (·.name == g)).filter (!·.blocks.isEmpty)
  | _ => none

theorem SState.run_from {W : Valuation} {vs₀ vs : List (Except Fault Val)}
    {ρ : Nat → Option Val} {π : Nat → Option (Val × Val)} {f : Frame} {b : LLVM.Block}
    {lbl : Nat} {rest : List Frame} {contract : Bool}
    (hb : W.fn.blocks.find? (·.label == lbl) = some b) (hfn : f.fn = W.fn)
    (hlbl : f.label = lbl) :
    ∀ (sts : List Stmt) (p n : Nat) (σ σf : SState) (fi : Frame) (mi : Mem) (kk : Nat),
      sts <+: b.stmts.toList.drop p → fi.pc = p → kk = W.k + n →
      (∀ st ∈ sts, Stmt.callee W.ctx.prog st = none) →
      vs₀.length ≤ σ.nodes.length → (σ.callee = false → ρ = W.regs ∧ π = W.prods) →
      Rel W ρ π vs f σ fi mi → SState.run contract W.ctx.prog lbl p sts n σ = some σf →
      GoodFrom W vs₀ vs σf →
      (∃ fe me, Steps W.ctx ⟨fi :: rest, kk⟩ mi ⟨fe :: rest, kk + sts.length⟩ me ∧
        Rel W ρ π vs f σf fe me ∧ fe.pc = fi.pc + sts.length) ∧
      (∀ j l pc q, σ.nodes.length ≤ j → σf.nodes[j]? = some (.load l pc q) →
        PtrAt W.ctx ⟨fi :: rest, kk⟩ mi rest W.fn l pc true
          (q.eval W (valsFrom W vs₀ (σf.nodes.take j)))) ∧
      ∀ l pc v q, SEff.store l pc v q ∈ σf.effs.drop σ.effs.length →
        PtrAt W.ctx ⟨fi :: rest, kk⟩ mi rest W.fn l pc false (q.eval W vs) ∧
          StoreAt W.fn l pc σf.nodes σf.regs v
```

Each premise and conclusion, against the code at this tree:
- `hb`, `hfn`, `hlbl`, `sts <+: …`, `kk = W.k + n`, `Rel … → SState.run … → GoodFrom …` and the
  three conclusions are `SState.run_ptrs`'s (MojoProof/Sym/Block.lean:1244-1258, `PtrAt` at
  Block.lean:1223, `StoreAt` at MojoProof/Sym/Rel.lean:993, `Steps` at Rel.lean:40) at `W`, with
  the position `p` apart from the step offset `n` (`fi.pc = p`; today `fi.pc = p0 + n`,
  Block.lean:1248, and `SState.run`, MojoProof/Sym/Checker.lean:556-561, gives `SState.stmt`
  the position `p0 + n` and the offset `n`). `W.k = V.k`, so the callee's statements, at offsets
  `n + 1` to `n + L`, count from the caller's start.
- **Call-free** (`Stmt.callee … = none` for every statement): then each statement is one step,
  `exec`'s `.next` (Thread.lean:1562-1550), and the conclusion's count `kk + sts.length` holds.
  Without it the count is false: a one-statement suffix that calls a `ret void` helper takes 2 steps
  (push, Thread.lean:1565-1562, and return, Thread.lean:1593-1586). The callee's body is call-free in
  the first version (the checker case refuses a callee with a call of a function with blocks), and
  so is every summary the current checker makes (its call cases are of declarations,
  Checker.lean:480-545), so `SState.run_ptrs` is `SState.run_from` at `vs₀ = []`, `ρ = V.regs` and
  `π = V.prods`, the mode's premise by `⟨rfl, rfl⟩`. No stack premise: no step of a call-free run
  reaches `step`'s `norecurse` test (Thread.lean:1568-1557, in the push's case only).
- `vs₀.length ≤ σ.nodes.length`: the frozen nodes are the start table's first ones (the
  caller's at the call, the arguments' fresh nodes among them), so every node the run appends
  is evaluated at `W`.
- `Rel W ρ π vs f σ fi mi`: item 2's relation (`Rel`, Rel.lean:88), whose entry registers `ρ`
  and operands `π` replace `V.regs` and `V.prods` in `Rel.regs` and `Rel.prods` (Rel.lean:105,
  :108; `regVal` and `regProdIn`, Checker.lean:108, :124); `fun _ => none` for the callee's
  frame, whose registers are the formals' only and whose operands are none
  (Thread.lean:1571-1560). `Rel.vfn` (Rel.lean:96) holds as `W.fn = g = fi.fn`. `Rel.mem`
  (Rel.lean:117) holds of the callee's empty effects at `W`, since `SEff.run W vs [] = .ok W.mem`
  (MojoProof/Sym/Term.lean:388-389) and `W.mem = mi`.
- **The entry registers by mode** (`σ.callee = false → ρ = W.regs ∧ π = W.prods`): without it
  the statement is false. In the caller's mode take the empty state (`SState.init`), the one
  statement `%x = add i32 %r, 1`, `ρ r = some 1` and `W.regs r = some 7`. `Rel W ρ π vs f σ fi mi`
  holds of a frame with `%r = 1` (`Rel.regs` of an unset register reads `ρ`); the checker's
  operand is `σ.get r = .reg r` (Checker.lean:156, :171), whose value is `W.regs r = 7`
  (Term.lean:288), so `GoodFrom` admits the table whose node for `%x` has the value 8, while the
  frame's one step writes 2, and the conclusion's `Rel W ρ π vs f σf fe me` (`fe.regs x = 2`, its
  `regVal` 8) is false. The premise refuses this case: in the caller's mode it gives
  `ρ = W.regs`, so `ρ r = 1` with `W.regs r = 7` is excluded, and at `ρ r = W.regs r = 7` the
  step writes 8, the node's value. In the callee's mode the statement on a state that does not
  set `%r` is refused by the checker (`SState.op` is `none` under the flag, so the premise
  `SState.run … = some σf` is false), and with `%r` a formal its entry is a node, whose value
  `Rel.regs` gives the frame (`regVal` of a set register, Checker.lean:108). `SState.stmt`
  changes no flag (as for `alloca`), so the mode at the start is the mode at every suffix of
  the induction.
- **The load pointers by the frozen prefix**: a `load` node's pointer term is evaluated on
  `valsFrom W vs₀ (σf.nodes.take j)`, whose first `vs₀.length` values are the caller's as
  computed at the caller's valuation and whose later ones are the run's nodes at `W` (a value
  for every node before `j`, as `vs₀.length ≤ σ.nodes.length ≤ j`). `SState.run_ptrs`'s
  conjunct evaluates the prefix by `vals V (σf.nodes.take j)` (Block.lean:1253-1255); at `W`
  that would evaluate the caller's nodes again at the callee's valuation, where a caller's
  `load` node looks its statement up in `g` (`Valuation.stmt`, Term.lean:268; `SNode.load`,
  Term.lean:517) and gives `.unsupported "symbolic load at no load"`, the error the frozen
  prefix prevents. The store conjunct reads the final table `vs`, whose first values are the
  frozen ones (`GoodFrom`), so it changes only to `W`. In the first version the callee has no
  `load` or `store` (its summary has no effect and no node that names a statement), so both
  conjuncts are empty there; they are stated for the version with callees' memory accesses.

`SState.stmt_sound` (Block.lean:148) takes the same change: its premise
`hN : ∃ ws, vs = vals V σ'.nodes ++ ws` becomes `∃ ws, vs = valsFrom W vs₀ σ'.nodes ++ ws` with
`vs₀.length ≤ σ.nodes.length`, and its lifting of an operand's value to the final table
(`SVal.eval_append` with `vals_length`) uses `(valsFrom W vs₀ ns).length = ns.length` when
`vs₀.length ≤ ns.length`. `SState.run_ptrs`'s old statement is kept as an `example`. At the
call, `GoodFrom W vs₀ vs σc` (σc the callee's final state) comes from the caller's
`Good V vs σf`, whose table and obligations contain the callee's: `vs₀ = vals V σ₀.nodes` for
the caller's state `σ₀` at the call (`vals_append`, Term.lean:639); the callee's nodes, which in
the first version name no statement and read no memory, evaluate alike at `V` and `W` (item 2's
lemma); and its obligations, `.ok` and `.bool` of nodes (its summary has no effect), read the
table only (`SVal.eval` of `.node j` is `vs[j]?`, Term.lean:292), so they hold at `W` as at `V`.

**The caller's run with calls** counts steps and has the stack premise:

```lean
/-- The steps statement `st` takes: `L + 2` for a call of a function with blocks whose entry
block has `L` statements (push, the body, return), else 1. -/
def Stmt.steps (P : Program) (st : Stmt) : Nat :=
  match Stmt.callee P st with
  | some g => (g.blocks[0]?.map (·.stmts.size)).getD 0 + 2
  | none => 1

theorem SState.run_calls {V : Valuation} {vs : List (Except Fault Val)} {f : Frame}
    {b : LLVM.Block} {lbl : Nat} {rest : List Frame} {contract : Bool}
    (hb : V.fn.blocks.find? (·.label == lbl) = some b) (hfn : f.fn = V.fn)
    (hlbl : f.label = lbl) :
    ∀ (sts : List Stmt) (p n : Nat) (σ σf : SState) (fi : Frame) (mi : Mem) (kk : Nat),
      sts <+: b.stmts.toList.drop p → fi.pc = p → kk = V.k + n →
      (∀ st ∈ sts, ∀ g, Stmt.callee V.ctx.prog st = some g → ∀ fr ∈ rest, fr.fn.name ≠ g.name) →
      Rel V V.regs V.prods vs f σ fi mi → SState.run contract V.ctx.prog lbl p sts n σ = some σf →
      Good V vs σf →
      (∃ fe me, Steps V.ctx ⟨fi :: rest, kk⟩ mi
          ⟨fe :: rest, kk + (sts.map (Stmt.steps V.ctx.prog)).sum⟩ me ∧
        Rel V V.regs V.prods vs f σf fe me ∧ fe.pc = fi.pc + sts.length) ∧
      (∀ j l pc q, σ.nodes.length ≤ j → σf.nodes[j]? = some (.load l pc q) →
        PtrAt V.ctx ⟨fi :: rest, kk⟩ mi rest V.fn l pc true
          (q.eval V (vals V (σf.nodes.take j)))) ∧
      ∀ l pc v q, SEff.store l pc v q ∈ σf.effs.drop σ.effs.length →
        PtrAt V.ctx ⟨fi :: rest, kk⟩ mi rest V.fn l pc false (q.eval V vs) ∧
          StoreAt V.fn l pc σf.nodes σf.regs v
```

- The count: `Stmt.steps` is what `step` takes for a callee the checker case accepts (one block,
  a body with no call of a function with blocks, so `L` steps between the push and the `ret`);
  `SState.run … = some σf` gives that for each call of `sts`, and `SState.run` advances the
  offset by `Stmt.steps` (`n + 1` after a statement, `n + L + 2` after a call) and the position
  by 1: positions count statements (`fe.pc = fi.pc + sts.length`), offsets count steps. For a
  call-free `sts` the sum is `sts.length` (a lemma), so the kernel theorems' counts stay.
- The stack premise (`hstack`, the fourth): item 4; the checker case checks `g.name ≠ V.fn.name`.
- The pointer conjuncts are `SState.run_ptrs`'s, at `V`: the caller's prefix at the caller's
  valuation, where `vals V` is right; the callee's nodes appended to the caller's table evaluate
  alike at `V` and `W` (item 2's lemma), and in the first version none is a `load` node.
- The proof: induction on `sts`; at a call, `SState.callDef_sound` (item 3, whose callee's body
  runs by `SState.run_from` at `W`); at any other statement, `SState.stmt_sound` as in
  `SState.run_ptrs`.

The plan's earlier text bound each formal to the caller's entry itself; that fails both ways
the fresh nodes settle: a literal argument is not a node (`Rel.wf`), and a caller's `fmul
contract` node keeps its operand terms in the callee (`regProdIn`), where the interpreter has
none. Its restriction of `ret` to a register whose node has no operand terms is replaced by the
result's fresh node, and its premise that every register the callee reads is a formal or set
before in the block is the unset-register flag, checked as the callee is summarized.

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

## Volatile accesses (plan)

A `volatile` load, store or `atomicrmw` is unsupported (`Stmt.checkMd`, MojoProof/Sem/Thread.lean,
which `exec` and the block checker's `load` and `store` rules run first), so a kernel that writes
one has no theorem: in the kept files of round 13 the 159 files that call `llvm.trap` pass the
trap's block and stop at a `store volatile`. The plan gives a volatile `load` or `store` of the
global or shared space the meaning of the ordinary access.

**The texts.** LangRef, "Volatile Memory Accesses": "The optimizers must not change the number of
volatile operations or change their order of execution relative to other volatile operations",
"This is not Java's “volatile” and has no cross-thread synchronization behavior", and "A volatile
load or store may have additional target-specific semantics. Any volatile operation can have side
effects, and any volatile operation can read and/or modify state which is not accessible via a
regular load or store in this module"; its memory model's read rule: "If R is volatile, the result
is target-dependent". So LangRef gives the access no meaning of its own; the target's is the one to
read. PTX ISA 9.5 section 8.4.2 ("volatile Operation"): "A volatile operation is a memory
operation with .volatile qualifier specified. The semantics of volatile operations are
equivalent to a relaxed memory operation with system-scope but with the following extra
implementation-specific constraints: The number of volatile instructions (not operations) executed
by a program is preserved. ... Volatile instructions are not re-ordered around other volatile
instructions, but the memory operations performed by those instructions may be re-ordered around
each other"; and sections 9.7.10.8 and 9.7.10.11 (`ld`, `st`): ".volatile: May be used with .global,
.shared, .local spaces, or with generic addressing where the address points to .global, .shared,
or .local space". NVPTX writes a volatile IR access as `ld.volatile` or `st.volatile` (its
instruction selection; to be checked in the LLVM sources of the corpus's Mojo before the trust
item is written). Section 8.4.2's "relaxed memory operation with system-scope" is a term of the
memory consistency model, and section 8.1 ("Scope and applicability of the model") limits that
model: "The constraints specified under this model apply to PTX programs with any PTX ISA version
number, running on sm_70 or later architectures". Below `sm_70` the texts read here give a
volatile access no meaning.

**The rule.** A `volatile` `load` or `store` whose pointer is into a block of address space 1
(global) or 3 (shared), written in that space or generic, has the meaning of the same access
without `volatile`: the same bytes, the same value, the same alignment and bounds checks, and the
same race check. A relaxed operation at system scope is a strong operation, and PTX calls two
morally strong accesses no data race; the semantics' race check still refuses two threads'
volatile stores to one address without an order between them, a restriction of this library (it
admits fewer programs, and a theorem says nothing of those). Every other volatile access stays
unsupported, with a message that names the space and says the restriction is the library's: the
local space (an `alloca`; PTX allows `.local`, the semantics does not read it), the constant and
parameter spaces (PTX does not allow `.volatile` there), and a volatile `atomicrmw` (no PTX text
read). The rule holds only in a module whose target is `sm_70` or higher (`Module.cpu`; section
8.1): a volatile access in a module with a lower or unknown target is refused at the launch, with
a message that quotes section 8.1 and says the restriction is the library's (PTX writes
`ld.volatile` at every target; the model that gives it a meaning starts at `sm_70`). The number
and order of volatile instructions need nothing: the semantics runs each instruction once, in
program order per thread.

**The definitions it changes.** `Stmt.checkMd` admits a volatile `load` and `store` (its metadata
rule unchanged, the `atomicrmw` case kept); `exec`'s `load` and `store` cases refuse a volatile
access whose block is not of space 1 or 3, after the pointer's block is known (the generic case);
`Func.targetBad` (MojoProof/Sem/Thread.lean) refuses a volatile `load` or `store` in any function
of a module whose target does not meet `sm_70`, a row (`Req`) of this library's `lib` 70 with
section 8.1's sentence as its reason, scanned as the inline-assembly forms are;
the block checker's `load` and `store` rules (MojoProof/Sym/Block.lean) admit a volatile access
whose pointer's space is statically 1 or 3 and refuse the others, each rule's soundness case by
the same lemma as the access without `volatile`; and a new trust item of docs/TRUST.md: that a
volatile access of these spaces is the target's ordinary relaxed access (section 8.4.2), not a
meaning LangRef gives.

**The tests.** By `Grid.run`: a volatile store then a volatile load of one global address by one
thread gives the stored value; the same through a generic pointer; two threads' volatile stores to
one global address with no barrier between them are a race; a volatile store to an `alloca`, a
volatile `atomicrmw` and a volatile load of the constant space are unsupported, each message naming
the space; a volatile store at `sm_60` and in a module with no `"target-cpu"` refused at the
launch, at `sm_70` run. The block checker: the summary of a block with a volatile global store and
load, its obligations holding at a launch, equal to the summary of the twin without `volatile`; a
volatile access to an `alloca` refused. The sweep: the 159 trap files attempted again at the
revision.

## Aligned barriers in divergent code

The semantics releases an aligned barrier, and an `mma`, only when the threads that wait at it
reached it by the same decisions at the site's conditions, and never when the site's block, or the
block of a caller's call, is in a cycle with more than one entry; a release it refuses is
unsupported, this library's restriction (docs/TRUST.md T23, which says what of the release stays trusted). PTX ISA 9.5
section 9.7.15.1: "Instruction barrier{.cta} has optional .aligned modifier. When specified, it
indicates that all threads in CTA will execute the same barrier{.cta} instruction. In conditionally
executed code, an aligned barrier{.cta} instruction should only be used if it is known that all
threads in CTA evaluate the condition identically, otherwise behavior is undefined." Section
9.7.16.5.14, of `mma`, whose `.aligned` is mandatory: "The mandatory .aligned qualifier indicates
that all threads in the warp must execute the same mma instruction. In conditionally executed code,
a mma instruction should only be used if it is known that all threads in the warp evaluate the
condition identically, otherwise behavior is undefined." The intrinsic
`llvm.nvvm.barrier.cta.sync.aligned.all` is the aligned barrier. Neither rule is one of `sm_6x`
only: the release at one site whatever iteration each thread reached it at is PTX's meaning of
`shfl.sync` from `sm_70` (section 9.7.10.6), which is not `.aligned`, and only the shuffles'.
`ldmatrix`, `.aligned` too (section 9.7.16.5.15), is unsupported in a grid.

**What the release checks.** A block `B` is control dependent on the terminator of a block `A` when
`B` post-dominates a successor of `A` but does not strictly post-dominate `A`. The function's exits
are its blocks with no successor (`ret`, `unreachable`) and its blocks from which none is reachable
(a loop with no way out; taking them as exits counts more dependences there, not fewer). The graph
is the function's reachable graph: the blocks its entry block reaches, with their edges, and no
edge from a block it does not reach, so such a block is no predecessor of an entry and has no
condition (`ctrlScan`). A site's conditions are the terminators on which the site's block is
control dependent, and those on which their blocks are, iterated (`depsIn`), together with, round
by round, the same in each graph that cutting the cycle that contains the site's block at its
entries leaves (`cycleOf`, `cutCycles`; `ctrlScan`, `ctrlDepsOf` and `Func.ctrlDeps`,
MojoProof/Sem/Thread.lean). The cycle of a block `b` is the set of blocks reachable from `b` from
which `b` is reachable (`reachBack` both ways, no dominators); its entries are its blocks with a
predecessor outside it, and the function's entry block if it is in it. A round redirects every edge from a block of the cycle to one of its entries
to a new block with no successor; the next round takes the cycle of `b` in what is left, until `b`
is in no cycle, and every round's dependences count, not only the last's. A block is in a cycle
with several entries when, in the reachable graph or in some round's, its cycle has more than one
entry (the function's entry block counting as one; `ctrlScan`'s flag, `Func.irreducible`). That
such a block has a condition is a theorem, for every graph (`ctrlScan_flag`, below). The cut
cycles and the refusal in a cycle with several entries are this library's rule, not LLVM's
convergence model: neither PTX nor LangRef states them. Each frame records the decisions of its conditional branches and
switches, newest first (`Frame.trace`: the label of the block and the label of the successor taken,
the edge's `Term.dec`; a conditional branch whose two targets are one block decides nothing and
records nothing), and the positions of the calls it made (`Frame.calls`). At a
release (`Grid.fire`'s barrier case and `mmaRes`, MojoProof/Sem/Grid.lean), every participant's
frames must be the waiting thread's, level by level: the same function, block and position, the
same decisions at the conditions of that frame's block (for a frame below the top, the block of its
call; `Thread.decisions`, `Thread.ctrlAt`), and, for each frame below the top, the same number of
calls made at the position of its current call, that call counted (`Frame.callNo`). The top
frame's visits of the site's block are not counted (step 6 of the iteration theorem's plan, below). Before the decisions, a participant at the site one of
whose frames' blocks (for a frame below the top, the block of its call) is in a cycle with several
entries is refused, unsupported, whatever the decisions, with a message that names the collective,
the function and the block (`Thread.irreducibleAt`). Otherwise, where the decisions differ, the
release is refused, unsupported (`Fault.unsupported`), with a message that names the collective and
gives the rule as the reason of the refusal: section 9.7.15.1 for the barrier, whose participants are the threads of the block;
section 9.7.16.5.14 for `mma`, whose participants are the 32 lanes of the warp. A refusal is not a
claim of undefined behavior in PTX: the decisions are LLVM branch decisions, and no lowering
invariant relates them to PTX's evaluation of the guarding condition. Threads of a block at two
barrier sites keep the semantics' own fault, "threads of a block at different barriers" (TRUST T7).

**Why it is the rule's, and what it keeps.** Two threads whose restricted traces are equal have
evaluated the same conditions of the site, in the same order, with the same outcomes, so each
condition under which they execute the site, at each of its evaluations, they evaluate identically,
on T23's reading of the LLVM conditions as PTX's; a thread that reaches the site by another sequence
of decisions is refused. The reduction pattern `if tid < s {..}; barrier`, alone or in a loop over
`s`, stays admitted: the barrier's block post-dominates both successors of `if tid < s`, so that
branch is not among its conditions; the loop's branch is (whether the barrier is reached again
depends on it), and every thread decides it alike when `s` is the same for all. In a kernel of 32
threads with the loop `for i in 0..2: if (tid < 16 ? i == 0 : i == 1): barrier`, threads 0-15 reach
the barrier at iteration 0 and threads 16-31 at iteration 1: thread 0's restricted trace is the
condition taken at iteration 0, thread 16's the condition not taken, the loop's branch, then the
condition taken, so the release is refused. A loop around the site whose trip count differs between
threads is refused too (their traces differ at the loop's branch), as the text requires when it is
read per evaluation of the condition. Control dependence alone misses a cycle whose branch the
site's block post-dominates: in `h: if i >= sp then b else h`, `b: site; if done then exit else h`,
every path from `h` to an exit passes `b`, so `b`'s only control dependence is its own branch, and
threads that spin at `h` a different number of times (`sp` 0 for threads below 16, 1 for the others)
and decide `done` alike reached `b` with equal restricted traces and were released (reproduced for
the barrier at 32 and 48 threads and for `mma` at 32 and 64). With the edges `h -> h` and `b -> h`
into the cycle's entry `h` cut, `b` is control dependent on `h`, so `h`'s decisions are compared and
those threads are refused; so are they when `h`'s other way goes through a latch `l: br h`. Taking
the last round's graph alone missed a cycle inside another: in `h: br j`, `j: br b`,
`b: site; if second visit then exit else a`, `a: if p then h else j`, block `b` post-dominates `a`,
and `a` is a control dependence of `b` once the first round cuts `a -> h` and no longer once the
second cuts `a -> j`, so threads below 16 back to `h` (the outer cycle's next iteration) and the
others to `j` (the inner one's) reached `b` the second time with equal restricted traces and were
released (reproduced for the barrier at 32 and 48 threads and for `mma` at 32 and 64); with every
round's dependences, `a` is a condition and they are refused. A cycle with two entries lost its
decisions in one round: in `entry: if c then h else b`, `h: if i >= sp then b else h`,
`b: site; if done then exit else h`, with `c` true for every thread, both `h` and `b` are entries,
the round cuts `h -> h`, `h -> b` and `b -> h`, and `h` is no control dependence of `b` in what is
left, so threads that spin at `h` a different number of times were released (reproduced the same
way). Taking every block of such a cycle with two or more distinct successors as a condition missed
a decision outside the cycle: in `entry: if c then E else B`, `E: if tid < 16 then A else C`,
`A: br C`, `C: br B`, `B: site; if done then exit else A`, with `c` true and `done` true for every
thread, the cycle `{A, C, B}` has the entries `A`, `C` and `B`, and the threads below 16, sent
through `A` by `E` (outside the cycle), and the others, sent straight to `C`, reached `B` with equal
restricted traces and were released (reproduced for the barrier at 32 and 48 threads and for `mma`
at 32 and 64), while counting the edges into the cycle's entries since the path entered it puts them
one and two edges in. In a cycle with several entries the iteration a thread is in has no one
reading, so no condition is relied on there: the release is refused whatever the decisions, even
where every thread takes the same path (one pass through a cycle `{h, b}` entered at `h` and at `b`,
`entry: if c then h else b`, `h: br b`, `b: site; if done then exit else h`), and both kernels above
are refused. A loop that does not contain the site adds nothing: after
`for i in range(tid, 40, ntid)` the site's block has no condition, and the threads are released
whatever trip counts they took. Nor does an inner loop of a cycle that contains the site but not the
site itself: in a loop over tiles whose header is not the site's block, with an inner loop that even
threads run once and odd ones twice before the site, the site's only condition is the tile loop's
header, which every thread decides alike, and the threads are released. Evaluated next to the
conditions before the cut cycles at every collective call site of the corpus's and the sweep's
kernels (259 files, 247 imported, 721 call sites) and, counted apart, of the test modules' kernel
texts (10 call sites), the cut cycles added a condition to none; next to those, every round's
dependences change the conditions of none of the 721 corpus sites and none of the 10 test sites,
nor those of any other block of those functions, and none of those blocks is in a cycle with several
entries, so the refusal there refuses none of them; no block of those functions is one that its
entry block does not reach, so the reachable graph changes none of their conditions or flags:
every kernel theorem keeps its result, and of the `Grid.run` tests only those of
AlignedRelease.lean's cycles with several entries change (below).
That the conditions suffice in a cycle with one entry at every round is tested, not proved: for every
graph of at most 4 blocks and an exit, each block with one or two successors, and of 5 blocks and an
exit with the entry block fixed and the site at block 0 or 1 (one graph per renaming of the others),
every block in a cycle as the site, and every path of at most 8 edges from the entry block to it,
two paths that reach the site equally often with the same decisions at its conditions reach it at
the same iteration of each cycle that contains it, the cycles taken one inside the other as each is
cut at its entries (an iteration: the edges into the cycle's entries since the path last entered
it), except where the release is refused. With the earlier rule for several entries, 340 groups of
paths at 5 blocks split (2 of them in the graph above), and none at 4; with the refusal, none at 4
or at 5 blocks. With the reachable graph, none at 4 or at 5 either, and the release is refused at
fewer sites, newly at none: 5,879 of the 139,586 sites in a cycle at 4 blocks and 45,537 of the
464,383 at 5, where the whole graph refused 28,037 and 187,402 (a block the entry block does not
reach no longer makes an entry). No theorem relates the conditions to iteration counts yet (the
iteration theorem's plan, below). The shuffles are not changed: `shfl.sync` has no `.aligned`
modifier (section 9.7.10.6's syntax), and its release is the one the warp shuffles' plan above
reads.

**Two callers.** A barrier in a function called from two blocks, the two sides of a branch on `tid <
16`: the threads wait at the one barrier site of the callee, but their callers' frames are at two
call sites, so their decisions differ and the release is refused, unsupported. That is this
library's restriction, not undefined behavior PTX is known to give: two LLVM call sites are not by
themselves two PTX instructions, or divergently executed ones (the code generator may inline the
callee at both and merge the two copies of the barrier into one instruction, which both sides then
execute). Under a branch every thread takes alike (`ntid > 16`), the threads come from one call site
and are released. A callee called at each trip of a caller's loop with no condition, its collective
under `trip != 0 || tid < 16` (`tripLoop` of MojoProofTest/AlignedRelease.lean, and the loop in a
callee, `midTrip`): the threads below 16 reach the site at the first call and the others at the
second, with the same decisions at every frame's conditions (the caller's loop decides nothing), so
the comparison of the decisions alone puts them at one site with one value; the callers' call
numbers differ, and the release is refused, unsupported. With `tid < 1024` every thread is at the
site at every trip, and the release is admitted at each.

**What is built.** In MojoProof/Sem/Thread.lean: `Frame.trace` (empty at a frame's start); `step`'s
`condBr` case (`Frame.branched`, `Frame.decided`) and `switch` case (`Frame.switched`); `reachBack`,
`predsOf`, `depsIn` (the post-dominance by a backward search from the exits that avoids the block,
each block marked once; the closure adds each block once), `cycleOf`, `cutCycles` (one round),
`ctrlScan` (the reachable graph, the rounds, at most one more than its edges, each redirecting at
least one, and whether a round's cycle has several entries), `ctrlDepsOf`, `Func.ctrlDeps`,
`Func.irreducible` (`ctrlScan`'s flag), `Thread.conds`, `Thread.irreducibleAt`, `Frame.ctrls`,
`Thread.ctrlAt` and `Thread.decisions`. In MojoProof/Sem/CtrlGraph.lean, for every graph, with a
path a `Relation.ReflTransGen` or `Relation.TransGen` of the successor relation: `mem_predsOf_iff`
(`predsOf` lists exactly the predecessors), `reachBack_path` (a block `reachBack` marks reaches a
start other than the avoided block), `cycleOf_transGen` (a block whose cycle has an entry is in a
cycle), `depsIn_ne_nil` (a block in a cycle has a control dependence) and `depsIn_lt`; from them
`ctrlScan_flag`, for every label bound `n`, graph `cfg` and label `l`:
`(ctrlScan n cfg l).2 = true → (ctrlScan n cfg l).1 ≠ []` (a block in a cycle with several
entries at some round has a condition), and its corollaries, for every function `fn`, label `l`
and thread `t`: `Func.irreducible_of_ctrlDeps` (`fn.ctrlDeps l = [] → fn.irreducible l = false`)
and `Thread.irreducibleAt_eq_none` (`(∀ f ∈ t.frames, f.fn.ctrlDeps f.label = []) →
t.irreducibleAt = none`). For the iteration theorem's plan (below), also in CtrlGraph.lean:
`reachBack_of_path`, `cycleOf_mem`, `mem_cycleOf`, `mem_cutCycles`, `mem_cutCycles_of_mem`,
`cutCycles_path` and `path_cutCycles`.
That the conditions suffice in a cycle with one entry at every round (two threads with equal
decisions at them are at the same iteration) is still only tested (above), not proved. In
MojoProof/Sem/Grid.lean: `Grid.fire`'s barrier case and `mmaRes` refuse a participant whose
`Thread.irreducibleAt` is not `none`, then compare every participant's decisions with the waiting
thread's, and `mmaRes_ok`'s conclusion gains their equality. Every module
after them that unfolds `step` or the release, or builds a `Frame`, follows, in MojoProof/Sem/
(among them Closed.lean, Bad.lean, SkelExec.lean, SkelStep.lean, ContractOff.lean, Confluence.lean
and TensorCoreWarp.lean) and in MojoProof/Sym/: the decision recorded at a block's exit
(`Exit.next`, Rel.lean, with `enter_trace`); `Grid.fire_barrier`, `Grid.fire_barriers` and
`Seq.start_sound_bar` (SchedWait.lean) with the decisions' equality and `Thread.irreducibleAt`
`none` as premises; `BlockBar` (CanonBar.lean), which asks both; `WarpSegsBar`, `WarpSegsTo` and
`Kernel.sound_of_phases` (KernelWarps.lean), whose premise is, for each phase, decisions `D` that
every lane's waiting thread has, and `Thread.irreducibleAt` `none` there; and `Grid.fire_mma`
(TensorCoreWarp.lean), with both for each lane.
`Thread.decisions_one` (KernelWarps.lean) gives them for a thread of one frame at a block with no
condition (`Func.ctrlDeps` empty): `[(name, block, position, [])]`. The kernel theorems that release
a barrier or `mma` supply `D` by that static premise or by computing each lane's decisions: gevm's
barrier (`gevm.fn_0`'s block `b_5`, position 6, after the row loop, which depends on no branch; the
waiting thread's one frame from MojoProofTest/GevmBar.lean, its decisions by `Thread.decisions_one`
in GevmWarp0.lean, passed on by GevmWarp1.lean), and the barrier phases of
MojoProofTest/KernelPhases.lean, KernelTwoWarp.lean (whose barrier's block post-dominates the branch
on `tid`), SymCanonBar.lean and SymWait.lean, each kernel's result unchanged; the grid steps at an
`mma` of MojoProofTest/TensorCoreGrid.lean take the lanes' equal decisions, and
`Thread.irreducibleAt` `none`, as premises. The kernel theorems supply `Thread.irreducibleAt`
`none` by `Thread.irreducibleAt_eq_none` (gevm) or by evaluating it (the test modules).

**The tests.** MojoProofTest/AlignedRelease.lean, by `Grid.run` at two sizes each (32 and 48 threads
for the barrier, 32 and 64 for `mma`): the split loop above, with the barrier and with the f16/f32
`m16n8k16` `mma` on zero operands, refused at the release, unsupported; the same loop with the
condition `tid < 1024`, which every thread of these blocks evaluates alike, released;
`if tid < 16 {store}; barrier`, the reduction loop
`for s in [16, 8, 4, 2, 1]: if tid < s {store s to word tid}; barrier` and the loop
`for i in 0..2: barrier`, released, the stored words checked; the barrier in a function called from
the two sides of a branch on `tid < 16`, refused, and on `ntid > 16`, released; an `mma` in the
entry block, released; the cycle above and its latch variant, with threads from 16 on spinning once
more (half of a warp's lanes, for `mma`), the barrier and `mma`, refused, and with every thread
spinning `ntid / 32` times, released; the strided loop before the site and the tiles loop, the
barrier and `mma`, released; the cycle inside another above (`reenter`), with the threads below 16
back to `h`, the barrier and `mma`, refused, and the same with every thread back to `h`, released;
in cycles with several entries, refused whatever the decisions, the fault naming the function and
the block: the cycle with two entries (`spin2`), with threads from 16 on spinning once more and
with every thread spinning `ntid / 32` times, the cycle `{A, C, B}` above (`twoPaths`), a cycle
`{A, I, B}` entered at `A` and at `B` around an inner loop that even threads run once and odd ones
twice (`innerTwo`), and the one pass through `{h, b}` above (`pass2`), the barrier and `mma`, and
the same pass with the barrier in a callee called from `b` (`pass2Call`, the caller's function
and block named); a cycle `{H, B}` entered at `H` from the entry block and at `B` from a block
`dead` that the entry block does not reach (`deadIn`), every thread through it twice alike, the
barrier and `mma`, released, and the same with the entry block branching to `dead` on
`tid >= 1024`, which no thread of these blocks takes, refused (`B` a second entry); and the
conditions (`Func.ctrlDeps`) of the cycle's site, `b` and `h`, of the
strided loop's site, none, of the tiles loop's site, its header, of `reenter`'s site, `b` and `a`,
of the sites of `spin2`, `twoPaths`, `innerTwo` and `pass2`, the site's block and the entry
block, and of `deadIn`'s site, its own block without `dead` reachable and with it the entry block
too.

**What is left.** A barrier or `mma` whose block depends on a branch, which `Thread.decisions_one`
does not cover: a barrier in a loop (its block depends on the loop's branch), layernorm's barriers
(whose block depends on a branch that reads a phi of constants of the row loop, a block-uniform
condition) and mgemm's `mma` sites in its k-loop. There the symbolic walk must carry the trace
(`Exit.next` records it, `enter_trace` relates it), and a uniformity fact must show the lanes'
recorded decisions at the dependent blocks equal: a Boolean of the walk's values, equal across the
block's lanes (the warp's, for `mma`). No kernel theorem of the library or of the test modules needs
it yet. The kept files that call the barrier or `mma` have not been attempted again with the check.

**The iteration theorem (plan).** The tests' claim above, for every graph, stated here and not
proved. On a graph `g : Array (List Nat)` (each block's successors, by position) whose successors
are positions (`∀ u, ∀ v ∈ g.getD u [], v < g.size`), with the positions as labels
(`cfg := g.mapIdx fun i ds => (i, ds)`, `n := g.size`, as in the search), block 0 the entry block
and `b` a block:
- a path is a list `w : List Nat` from the entry block along the successors (`w.head? = some 0`
  and `w.Chain' fun u v => v ∈ g.getD u []`); its edges are its consecutive pairs, in order;
- the rounds are `ctrlScan`'s: `G 0` is the reachable graph (`ctrlScan`'s `succ`) and
  `G (k + 1) = cutCycles (G k) b`; round `k`'s cycle `C k` is the set of blocks
  `(cycleOf (G k) b).1` marks and its entries are `H k = (cycleOf (G k) b).2`, for the rounds
  `k < K`, `K` the first round with `H K = []`;
- the conditions are `D = (ctrlScan n cfg b).1` and the flag is `(ctrlScan n cfg b).2`;
- each block `u` has a terminator `tm u` whose destinations are its successors
  (`(tm u).dests = g.getD u []`), and the decisions `dec w` are, in order, `(tm u).dec u v`
  (`Term.dec`, MojoProof/Sem/Thread.lean) for the edges `(u, v)` of `w` whose `u` is in `D`:
  `[(u, v)]` where `tm u` is a conditional branch with two distinct targets or a `switch` (one whose
  cases all go to its default, a single successor, included), `[]` otherwise; these are what
  `Frame.trace` records (`Frame.decided`, `Frame.switched`) and what the release compares of it
  (`Frame.ctrls`);
- the iteration `iter k w` is the number of edges of `w` from a block of `C k` into a block of
  `H k` after its last edge into `C k` from a block outside it (from its start if there is none):
  the search's `iters`.

The theorem: if the flag is `false`, then for every two paths `w` and `w'` that end at `b`, visit
`b` equally often (`w.count b = w'.count b`) and have the same decisions (`dec w = dec w'`),
`iter k w = iter k w'` for every round `k < K`. With a frame's `Frame.trace` read as `dec` of the
blocks the frame took, newest first (step 7), and the visits of `b` equal (step 6), it says that two
threads whose release the rule admits are at the same iteration of each cycle that contains the
site. The lemmas
it needs, in order, each for every graph:
1. Proved, in MojoProof/Sem/CtrlGraph.lean: `mem_predsOf_iff`, `reachBack_path`, `cycleOf_mem` (a
   block of the cycle of `b` reaches `b` and is reached from it), `cycleOf_transGen`,
   `mem_cutCycles` (a cut graph's edge is the graph's or into the new block),
   `mem_cutCycles_of_mem` (an edge into a block that is no entry survives the cut),
   `cutCycles_path` (a path of the cut graph to a block of the graph is a path of the graph) and
   `path_cutCycles` (a path of the graph that enters no entry is a path of the cut graph).
2. Partly proved, in CtrlGraph.lean: `reachBack_of_path`, `reachBack`'s converse, with the premise
   that the entries of `preds` are below `nb` (a block with a path to a start below `nb` other than
   the avoided block that avoids it is marked; each block is pushed at most once, so the loop's
   `nb + starts.length + 1` rounds suffice); and `mem_cycleOf`: on a graph whose successors are
   positions, if `b` is a position and its cycle has an entry, `cycleOf` marks every block that `b`
   reaches and that reaches `b`, so with `cycleOf_mem` it marks exactly those. Not proved: the
   entries are exactly the cycle's blocks with a predecessor outside it, and block 0 if it is one
   of them (`b` alone if there is none).
3. The rounds: `C (k + 1)` is the set of blocks that `b` reaches and that reach `b` inside `C k`
   without `H k` (by 1 and 2: the cut redirects exactly the edges from `C k` into `H k`); a block of
   `C (k + 1)` has the same predecessors outside it in `G (k + 1)` as in `G 0`, so the entries are
   the search's (`hier`); and `K` is below `ctrlScan`'s bound (each round redirects to its new
   block at least one edge between two blocks of `g`, of which there are fewer than the bound).
4. Post-dominance: `depsIn (G k) b` is the closure of `b`'s control dependence on the terminators
   (`b` post-dominates a successor of `a` and does not strictly post-dominate `a`, with the exits
   `depsIn` takes), by 2 at the exits.
5. The core, at a round `k` whose one entry is `h`: cut the path at its edges from `C k` into `h`
   (its iterations of `C k`); within one iteration the path is a path of `G (k + 1)` (by 3), where
   those edges go to the new block, an exit; whether, and how often, an iteration reaches `b` is
   given by its decisions at `b`'s conditions in `G (k + 1)` (by 4), which are in `D`. So equal
   decisions, in order, and equal counts of `b` pair the two paths' iterations, and `iter k` is
   equal at their ends; the rounds by induction, each inner cycle within an iteration of the outer.
6. The visits. The theorem takes `w.count b = w'.count b`, which the rule does not compare: it
   compares the top frame's decisions, and only below the top the number of calls made at the
   frame's position (`Frame.callNo`, the visits of the call). The step: two participants that wait
   at the site in one top frame with equal decisions at its conditions have visited `b` equally
   often. From the paths alone that holds where every cycle through `b` has an edge that `dec`
   records; in a cycle through `b` with none (an unconditional loop through `b`, `b: site; br b`,
   or one whose branches `b` post-dominates on both sides) two paths that end at `b` with equal
   decisions visit it a different number of times, and what keeps the participants at one visit is
   the release itself (each earlier visit of the site a release of the same participants), not the
   comparison. Neither is proved, nor tested: the tests above take the counts equal.
7. The trace as `dec`. Proved, for every context, thread, memory and program: a terminator's
   step other than a `ret` that gives a next thread leaves its frames `f' :: rest`, `f'` in
   `f`'s function, with `f'.trace = b.term.dec f.label f'.label ++ f.trace` (`step_term_trace`,
   MojoProof/Sym/TraceStep.lean); a statement's step either continues in the frame, at its
   block and next position, with its trace (`exec_trace`), or calls, and the callee's frame
   starts with an empty trace above the caller's, which keeps its trace (`step_stmt_trace`);
   and along a run of one frame with no call and no return (`FrameSteps`, with `w` the blocks
   it took) the last frame's trace is `pathDec fn w`, the decisions of every edge of `w`, newest
   first, before the first frame's (`steps_trace`), all in MojoProof/Sym/TraceRun.lean, with
   `frameSteps?`, which evaluates such a run, and `frameSteps?_sound`; the test is the counting
   loop at two trip counts (MojoProofTest/TraceRun.lean). `pathDec` keeps every block's
   decision, and `dec w` above only those of the blocks of `D`, so `dec w` reversed is the
   trace's decisions at `D`'s blocks, the ones `Frame.ctrls` keeps. Not proved: that filter
   lemma, and a run through a call and its return (the return's step, which pops the callee
   and leaves the caller's trace as it was, is not stated).
Step 2's entries, steps 3 to 6, step 7's filter to `D` and its runs through calls are not proved.

**The plan for the loops**, in order, each step for every program:
1. *The frame's trace in the block relation.* No statement of a block changes a frame's trace: only
   a terminator's step does (`Frame.decided` at a conditional branch, `Frame.switched` at a
   `switch`), a call pushes a frame with an empty trace and a return pops it. `Rel`
   (MojoProof/Sym/Rel.lean) gets the fact that the frame's trace is the entry frame's, so
   `SState.exit_sound` and `SState.exitAt_sound` give the trace after the exit as `fe.decided d e`
   at the branch's value, which `Exit.next` records.
2. *The walk's decisions.* The walk over blocks (`walkAt`, MojoProof/Sym/Walk.lean) and the loop
   rules (MojoProof/Sym/Loop.lean) record, at each conditional exit, the block and the exit's
   condition term; at a lane's valuation these give that lane's `Frame.trace`.
3. *Uniformity as obliviousness at two lanes.* The two-run relation of payload.md
   (`Valuation.Skel`, MojoProof/Sym/Payload.lean) asks one environment and one thread; two lanes of
   a block are two runs whose environments differ in the thread and lane indices only. With those
   relaxed to equal special registers where the labelling leaves the call's result skeleton (the
   thread and lane indices labelled payload, the block index, the block's and grid's sizes and the
   kernel's arguments skeleton), `Summary.oblivious_skel` gives one exit block under two lanes'
   valuations. It is asked only of the summaries of the site's conditions (`Func.ctrlDeps`), so a
   branch on the thread index elsewhere stays allowed. Layernorm's condition reads a `phi` of
   constants of the row loop, whose edges a skeleton condition picks; mgemm's reads the k-loop's
   counter and a kernel argument.
4. *From the walk to the release's premise.* Lanes whose frames agree on the function, block and
   position and whose traces agree at their blocks' conditions have equal decisions
   (`Thread.decisions_congr`, MojoProof/Sym/KernelWarps.lean, for every two threads), which is
   `WarpSegsBar`'s `u.decisions = D` with `D` the first lane's; `Thread.decisions_one` stays the
   case of a block with no condition.
5. *The instances*, each a kernel theorem whose result is the Grid test's: the barrier in the
   loop `for i in 0..2` of MojoProofTest/AlignedRelease.lean, then layernorm's barriers, then
   mgemm's `mma` sites.

Step 4's lemma is written, with its instance in MojoProofTest/KernelWarps.lean: a hand-built
function of the tiles loop's shape (a loop whose body runs an inner loop, which the threads may run
different numbers of times, then the site's block), two threads at the site with traces that
differ at the inner loop's block and agree at the tiles loop's header, which the lemma gives equal
decisions (`decisions_tile`), and a thread one iteration further, whose decisions differ. Steps 1
to 3 wait: they change Rel.lean, Walk.lean, Loop.lean and Payload.lean, below the symbolic layer's
kernel theorems, a build of most of the library.

## The admission's cost in the threads (plan)

No theorem of this section exists; it is the plan for the admission at launches of many threads,
for kernels off the footprint's route (gpu-intro's `vector_addition`, 1,024 threads, is on it).

**The parts, measured.** At the proved row's kernel (the kept file
`vector_addition_vector_addition_vector_addition6A6A_793e5fe36a195e73`), at `launch2 B 1 T 1` for `B
× T` of `2 × 5`, `4 × 10` and `8 × 20`, on three zero-filled buffers of `B·T` binary32 cells with
the count `B·T`, at `Kernel.SepChoice` and the oracle 0, each part of `Kernel.admitsApart` is a
Boolean decided by `decide +kernel` in a theorem of its own, in a scratch file checked by `lake env
lean` with the profiler at a 48 GiB cap. The kernel checked the theorems one after another (the user
time is about the sum of their times) and its caches are those of one declaration, so each time is
that theorem's alone and includes what the part reads: `Grid.start` in every one, `Kernel.mems` in
the parts of the trace and of the blocks, and `Kernel.mems` at every thread in `Kernel.check`.

| | 2 × 5 (10 threads) | 4 × 10 (40) | 8 × 20 (160) |
|---|---|---|---|
| accesses (writes), their bytes | 60 (10), 360 | 240 (40), 1,440 | 960 (160), 5,760 |
| pairs `MojoProof.Core.racy` checks | 545 | 8,780 | 140,720 |
| blocks below the start memory's `next` | 35 | 127 | 491 |
| `Grid.start` | 1.06 s | 1.19 s | 6.08 s |
| `Kernel.mems` (its trace not empty) | 2.98 s | 8.8 s | deep recursion |
| `Kernel.check` | 3.68 s | 14.0 s | 85.0 s |
| `!MojoProof.Core.racy` of the trace | 2.9 s | 13.3 s | 227 s, with `Kernel.check` |
| `MojoProof.Core.kept` of the trace | 3.6 s | 11.1 s | 116 s, with `Kernel.check` |
| `Kernel.apartBelow` | 3.3 s | 12.8 s | 193 s, with `Kernel.check` |
| `Kernel.admitsApart` | 5.4 s | 26.4 s | 293 s |
| the file: wall time, peak (KiB, GiB) | 37.8 s, 3,835,276, 3.7 | 110.0 s, 5,905,416, 5.6 | 505 s, 24,850,188, 23.7; 642 s, 18,941,236, 18.1 |

(The trace is `(Kernel.mems …).trace.map (Event.toCore L)`, reversed; at 40 threads its length took
0.7 s more than `Kernel.mems`. The 160 row is two files: the parts alone, and the three parts after
`Kernel.check`.)

**On one basis: net of `Grid.start` at both sizes.** Each part is taken net of the start, timed
alone at each size, and the parts of the trace and of the blocks net of what they read: at 10 and
40 threads less `Kernel.mems` alone, at 160 less `Kernel.check` alone (`Kernel.mems` alone fails
there). Those three are differences of compound measurements, not parts timed alone (the reasoning
is in this file's history). From 40 to 160 threads (the exponent `e` of a growth `4^e`):

| net of `Grid.start` | 40 threads | 160 threads | growth | exponent |
|---|---|---|---|---|
| `Grid.start` itself | 1.19 s | 6.08 s | ×5.11 | 1.18 |
| `Kernel.check` | 12.8 s | 78.9 s | ×6.16 | 1.31 |
| `!MojoProof.Core.racy` of the trace (a difference) | 4.5 s | 142 s | ×31.6 | 2.49 |
| `MojoProof.Core.kept` of the trace (a difference) | 2.3 s | 31 s | ×13.5 | 1.88 |
| `Kernel.apartBelow` (a difference) | 4.0 s | 108 s | ×27.0 | 2.38 |
| `Kernel.admitsApart` | 25.2 s | 286.9 s | ×11.4 | 1.75 |

At 10 threads the parts past `Kernel.mems` are under a second each. At those exponents, from 160
to 1,536 threads (×9.6), the start would take about 90 s, `Kernel.check` past it about 1,500 s,
the race about 40,000 s, `kept` about 2,200 s and the blocks about 23,000 s, each net of the start:
the two tests of pairs are most of it, and `Kernel.check` alone stays above 900 s. The parts do not
add up to the admission (at 160 threads their sum net of the start, 360 s, is above the
admission's 286.9 s: they share what the kernel evaluates once), and the admission's own exponent
mixes parts that grow at different rates, so no total is extrapolated from it. At 160 threads
`Kernel.mems` decided alone, and with it each part of the trace and of the blocks, stops with
"(kernel) deep recursion detected" (the kernel unfolds `Kernel.mems … 160` down to thread 0 in one
recursion); after `Kernel.check`, which evaluates it at each thread in order, it does not, and the
admission (`Kernel.check` first) passes. So the 160 row's parts are measured as `Kernel.check` and
the part (`&&`), less `Kernel.check`.

**Where the time grows faster than the threads.** Each is a walk of one list for each element of
another, whose lengths grow with the threads (at `vector_addition`, 6 accesses and 3 `byval` copies
a thread):

1. `MojoProof.Core.racy`, until item 2 of the plan: the pass (`MojoProof.Core.Scan.push`) checks each access
   against every write before it and, when it writes, against every access before it (`MojoProof.Core.Scan.races`): 545, 8,780 and
   140,720 checks of a pair at 10, 40 and 160 threads, 12,975,360 at 1,536, though no byte is
   accessed twice at any of the four (360, 1,440, 5,760 and 55,296 bytes, all distinct). A check
   also costs more as the trace grows: its order test reads a bit of the later access's clock, a
   number with a bit for each position.
2. `Kernel.apartBelow` (MojoProof/Kernels/Apart.lean), until item 3 of the plan: `Block.apart` at
   every two blocks below the start memory's `next`, `n²` tests for `n` blocks (35, 127 and 491
   blocks at 10, 40 and 160 threads, 4,617 at 1,536), each block looked up in the memory's blocks
   (item 3).
3. The memory: `Mem.blocks` and `Block.bytes` are functions, and each store puts an `if` in front of
   the old one (MojoProof/Sem/Value.lean:528 and :378), so a lookup of a block passes every store
   before it: `Kernel.mems` and `Kernel.check` read thread `k`'s inputs through the stores of the
   threads before it.
4. The clocks of `MojoProof.Core.scan`: `MojoProof.Core.Scan.cur` is a list of the agents' clocks, read
   (`MojoProof.Core.clockOf`) and joined (`MojoProof.Core.addClock`) by a walk of the list at each event, one
   agent a thread here.

And `mojo_safe … at` decided the admission twice, until item 1 of the plan: `n.safe_at` decided
`Kernel.admits` and `n.apart` decided `Kernel.admitsApart`, whose tests include `Kernel.admits`'
three.

**The plan.** Each step is a new Boolean proved equal to the one it replaces for every machine (or
every program, launch, arguments, memory, choice and oracle), so `Kernel.admits`,
`Kernel.admitsApart` and every theorem about them keep their statements; at a concrete launch the
command decides the new Boolean and rewrites by the equation.

1. *One decision for both theorems* (MojoProof/Kernels/SafeCmd.lean): `n.apart` added before
   `n.safe_at`, and `n.safe_at` proved by `Kernel.Safe.of_sound` at `n.apart` (the two have one
   launch, arguments, memory, admission and observation; `Kernel.Safe.of_sound` drops the relation),
   so that the kernel decides `Kernel.admitsApart` once and `Kernel.admits` not at all. The command
   already refuses, before it adds a theorem, a launch where `Kernel.firstFail` or `Kernel.apartWhy`
   names a failure, so it adds `n.safe_at` at the same launches as before, with the same statement:
   half the decisions of a launch, at every size. *Done.* One check of the file of `mojo_safe … at`
   at the launches of the table (a scratch file, `lake env lean` at a 48 GiB cap, the two sizes run
   at once, as before the change): at 40 threads 54.97 s before and 34.94 s after, at 160 threads
   461.2 s and 297.8 s, at peaks of 5,923,288 and 5,946,352 KiB (5.6 and 5.7 GiB) and 24,828,496
   and 24,911,088 KiB (23.7 and 23.8 GiB). The files' part before the
   command (the import, `mojo_safe va` and the arguments), checked with `Grid.start` decided at both
   sizes, took 18.0 s: 1.23 s and 7.25 s of `Grid.start`, about 9.6 s the rest; net of that rest and
   of `Grid.start` at both sizes (the basis above), the command took 44.2 s before and 24.2 s after
   at 40 threads, 444.4 s and 281.0 s at 160,
   the second near the table's `Kernel.admitsApart` (286.9 s). From 40 to 160 threads, after the
   change, ×11.6 (exponent 1.77); at that exponent 1,536 threads would take about 15,000 s, a
   figure of one fixture whose parts grow at different rates (above), not a measurement.
2. *The race check by access and range of keys* (MojoProof/Core/RaceKey.lean). *Done*:
   `MojoProof.Core.racyByKey S tr` walks the trace once as `MojoProof.Core.scan` does, keeping each access
   with its position, bytes and clock (`MojoProof.Core.Scan.accesses`; its state advances by
   `MojoProof.Core.Scan.push`, whose `racy` field tests the new access against the earlier ones, so an
   eager evaluation of this walk does that pair work too, though the result reads only the clocks
   and the accesses); gives each
   access one entry with the least and the largest `MojoProof.Core.Sig.key` of its bytes
   (`MojoProof.Core.keyRange`); sorts the entries by the least (`MojoProof.Core.keySort`); and checks each
   entry against the next ones whose least is at most its largest (`MojoProof.Core.rangeAny`) by
   `MojoProof.Core.Scan.pairRaces`: one of the two writing, and the `MojoProof.Core.Scan.races` test of the
   earlier at the later's clock against the fences of the pass over the whole trace, which it
   computes once. `MojoProof.Core.racyByKey_eq : racyByKey S tr = racy S tr`, for every machine and
   trace (through `MojoProof.Core.racyByKey_iff` and `MojoProof.Core.racy_scan`: two accesses that share a
   byte both have its number in their ranges, `MojoProof.Core.keyRange_le`, so the walk meets them,
   `MojoProof.Core.rangeAny_iff`; a fence in a clock is one before it, so the whole trace's fences give
   the test the state at the later access gives, `MojoProof.Core.Scan.Inv.any_fences`).
   `Kernel.admitsApart` and `Kernel.firstFail` decide it in place of `MojoProof.Core.racy`
   (`Kernel.sound_apart` rewrites by the equality; the statements read as before). With `A`
   accesses its last walk sorts `A` entries and tests only the pairs whose ranges meet. Ranges
   meet at `vector_addition`'s launches although no byte is accessed twice: `MojoProof.Sem.sig`'s
   key of byte `i ≥ 0` of block `b` is `Nat.pair b (2 * i)` (MojoProof/Sem/SigDef.lean:534), which
   does not number each block's bytes in one run, so thread 0's four-byte load of block 1 (the
   first buffer) has keys 2, 5, 17 and 37, range [2, 37], and its four-byte store to block 3 has
   12, 14, 19 and 39, range [12, 39]; the walk tests that pair, finds no shared byte and so no
   race. The two walks before it, the collection (`MojoProof.Core.Scan.accesses`) and the pass for
   the fences (`MojoProof.Core.Scan.ticks`), advance only the clocks and the fences
   (`MojoProof.Core.Scan.tick`) and test no pair. Measured before it entered the tree, that walk
   leaves the kernel's decision as it was: 159 s of type checking at 160 threads with and without
   it, since the kernel reduces the walk lazily and never forces `MojoProof.Core.Scan.push`'s `racy`
   field. It makes the interpreter's race check 2.5 to 2.7 times faster (`MojoProof.Core.Scan.accesses`
   248 ms to 101 ms at 160 threads and 976 ms to 399 ms at 320; `MojoProof.Core.racyByKey` 472 ms to
   185 ms and 1,862 ms to 688 ms), under 2 s of an interpretation of 47 to 60 s at 160 threads. What
   still grows about ×4 for ×2 threads with it is the clocks' list (below). The part of the
   admission that recurses at 320 threads is item 4's. The entries are the
   accesses, not the bytes: the byte entries (5,760 at 160 threads) had stopped the kernel's
   decision with "(kernel) deep recursion detected". One check of the file of `mojo_safe … at`,
   as in item 1, both builds measured on 2026-12-04, each file alone: at 40 threads 34.97 s
   (53.48 s before, a cold start), at 160 threads 222.87 s (265.73 s), at peaks of 5,561,972 and
   17,258,424 KiB, 5.3 and 16.5 GiB (5,660,200 and 20,957,652 KiB, 5.4 and 20.0 GiB); the kernel's type checking of the command 20.3 s and 152 s
   (28.3 s and 195 s); the race part's own, each part a `decide +kernel` theorem in one file,
   5.3 s and 43.4 s (7.8 s and 98.4 s). The interpreter's checks (`Kernel.firstFail`,
   `Kernel.apartWhy`) are about the same: 2.75 s and 0.42 s at 40 threads, 47.1 s and 12.1 s at
   160.
3. *The address check by sorting* (MojoProof/Kernels/Apart.lean): `Kernel.apartBelow` asks
   `Block.fits` of each block and `Block.apart` of each two. `Block.apart a b` is false only when
   two of their ranges share a byte, of these kinds: their own ranges (`addr`, `size`) when they are
   of one space; their generic ranges (`Block.gen`, `size`); a block of a window space's window
   (`base`, `span`) and a block of another window space's, or the generic extent (`gen`, `extent`)
   of a block outside the window spaces; or when the two are of one window space with different
   bases. The lemma it needs, from `Block.disjoint` and `Block.windows`: for every two blocks whose
   ranges of those kinds are apart (`rangesApart`) and whose bases agree when they are of one window
   space, `Block.apart` holds. The new Boolean: each kind's ranges (the own ranges keyed by space
   first) sorted by start, each range with the next ones that start before its end (an empty range
   with none), `Block.apart` asked of the two blocks of each pair so found, and each window space's
   bases compared with those of its first block. Its theorem is the pairwise test's statement
   (`Kernel.apartBelow_iff`) for every widths, bound and blocks, so it replaces it; it makes about
   `n·log n` comparisons for `n` blocks and one `Block.apart` a pair found, a number not measured
   here (blocks of different threads whose own ranges meet are found and then passed by the owner
   test, `Owner.meets`). *Done*: `Kernel.apartBelow` is that Boolean now, and
   `Kernel.apartBelow_iff` its theorem (the pairwise Boolean is gone; `Kernel.admitsApart` and
   `Kernel.sound_apart` read as before). One check of the file of `mojo_safe … at`, as in item 1: at
   40 threads 33.90 s (34.94 s after item 1), at 160 threads 220.0 s (297.8 s), at peaks of 5,766,236
   and 21,029,904 KiB (5.5 and 20.1 GiB); on item 1's basis 23.1 s and 203.2 s, ×8.79 from 40 to 160 threads (exponent 1.57).
4. *Then measure again*, at 160 and 1,536 threads, before items 3 and 4 of the list above. At
   320 threads (`launch2 16 1 20 1`, after item 2) the part that stopped the kernel's decision with
   "(kernel) deep recursion detected" was `MojoProof.Core.kept`, the test of the frozen bytes.

   *Done*: `MojoProof.Core.kept` takes accesses, not bytes: one entry for each access that writes
   and each frozen access, with the range of its bytes' numbers, each entry written tested against
   each frozen entry and the bytes compared only where the two ranges meet
   (`MojoProof.Core.keptFrom`; no sort). `Kernel.firstFail` carries the memory from thread to thread
   in one fold. Measured on 2026-12-05, gpu-functions' vector_addition (IR 793e5fe3) at zero memory,
   each file alone in `lake env lean` (capped at 16 GiB at 40 threads, 48 GiB above; a peak is
   `/usr/bin/time`'s maximum resident set, in KiB, with its GiB): at 320 threads (`launch2 16 1 20
   1`) the kernel's decision of the admission passes (435 s of type checking; 13:56.06 wall,
   44,340,252 KiB, 42.3 GiB). The interpreter's `Kernel.firstFail` takes 211 ms at 40 threads and
   3.63 s at 320 (250 s before the fold). `Kernel.check` and `Kernel.mems` now fold over the threads
   (`Kernel.turns`), `Kernel.check` in one pass: 3.68 s at 320 threads in the interpreter,
   against 825.8 s, `Grid.start` included in both, when it folded again for each
   prefix (that was n(n+1)/2 turns only when every prefix passes: `List.all` stops at the first that
   fails). `Kernel.apartWhy` tests the final memory, tabulated, by `Kernel.apartBelow` first:
   `apartWhy` takes 6.8 s at 320 threads (134.9 s before), the kernel's check 58.7 s at 160 (95.9
   s). At cc6c616c, at 480 threads (`launch2 32 1 15 1`), the kernel decides the check alone in 240
   s of type checking (28,454,740 KiB, 27.1 GiB) and the whole admission, which passes, in 472 s
   (48,961,820 KiB, 46.7 GiB), beside other jobs on the same cores. At 640 threads (`launch2 32 1 20
   1`), at 4dcc853c, the kernel's decision of `Kernel.check` alone passes (572 s of type checking;
   9:42.12 wall, 44,084,500 KiB, 42.0 GiB). With `keySort`'s earlier merge and clocks, the admission
   recursed too deep there (11:09.32 wall, 45,632,256 KiB; the probes are in this file's history).
   The admission at 640 threads at cc6c616c then ran past the earlier peak with no error
   until the 48 GiB cap stopped it after 8:12 (its last sample of the peak, file pages included,
   51,424,484 KiB, 49.0 GiB), in a part not shown. Split into four declarations in a scratch file
   (12-05, at 5fea04c5, the same IR, launch and memory, the file alone in the 48 GiB cap): the turns
   once, deciding `Kernel.check` and that the final trace and the final blocks' fields other than
   their bytes equal two literals; `!racyByKey` and `kept` on the trace's literal; the address check
   on the fields'; joined by a lemma for every program and launch. At 480 threads the four took 480
   s, 88.6 s, 59.6 s and 19.2 s of type checking (11:34 wall), peaking at 35,810,228 KiB (34.2 GiB)
   in the first; at 640 the first was killed after 11:58 at 49,120,520 KiB of anonymous memory (46.8
   GiB). In that experiment alone (793e5fe3, 480 threads), the first declaration, the turns and the
   final blocks' reading, cost the most. At 1,024 threads (`launch2 4 1 256 1`) the 48 GiB cap
   stopped the admission after 10:17 at 4dcc853c; it was not tried at cc6c616c.

The other way, a theorem for every launch of a family by the threads' footprints (thread `n`'s
accesses as a function of `n`) and not by evaluation, is the universal theorem's plan (the address
check's section, above); its race step needs those footprints disjoint for every two threads, which
the checks above evaluate at one launch.

## Files

- MojoProof/Kernels/Safe.lean: `Kernel.Safe`, `Kernel.Safe.of_sound`.
- MojoProof/Kernels/SafeCmd.lean: `Kernel.admits`, `Kernel.Admits`, `Kernel.safe_of_admits`,
  `Kernel.admitsWalk`, `Kernel.safe_of_walks`, `Kernel.Safe.narrow`, `Kernel.firstFail`,
  `Kernel.walkFail` and `mojo_safe`.
- MojoProof/Sym/Walk.lean: `coversTable`, `walkAt`, `walk`, `walk_covers`, `Kernel.walks`,
  `Kernel.walks_covers`.
- MojoProof/Kernels/Apart.lean: `Kernel.Apart`, `Kernel.apartBelow`, `Kernel.apartFail`,
  `Kernel.SepChoice`, `Launch.valid`, `Launch.Valid.of_valid`, `Kernel.admitsApart`,
  `Kernel.sound_apart`, `Kernel.obs_apart`, `Kernel.apart_of_obs`, `Kernel.apartWhy`,
  `Kernel.apartBelow_iff`, `Block.range_of_apart`, `sweepAll_sound`, `sweepAll_complete`.
- MojoProof/Core/RaceKey.lean: `MojoProof.Core.racyByKey`, `MojoProof.Core.racyByKey_iff`,
  `MojoProof.Core.racyByKey_eq`, `MojoProof.Core.rangeAny`, `MojoProof.Core.rangeAny_iff`, `MojoProof.Core.keyRange`,
  `MojoProof.Core.Scan.accesses`, `MojoProof.Core.Scan.pairRaces`, `MojoProof.Core.sublist_pair`; its test
  MojoProofTest/Core/RaceKey.lean.
- MojoProofTest/SafeVadd.lean: `vadd_safe`, `vadd_safe23`, `vadd_safe_obs23` (in the witness
  form, no witness: no check).
- MojoProofTest/SweepSafe.lean: the spec-free mode's tests and their refused twins.
- MojoProof/Sym/Segment.lean: `pieceStops`, the stops of the attempt's step 2;
  MojoProofTest/SymStops.lean: its value at gemv_kernel and gevm_kernel.
- MojoProof/Sym/ArgsOnly.lean: `Intrinsic.argsOnly`, `intrinsic_argsOnly`, `argsOnlyVal_trap`,
  `Value.closedLit`; MojoProofTest/SymPure.lean: the block checker at `reduce.and`, `extract`,
  `stepvector`, `ctlz` and `cttz`, and at `trap` (the walks pass the admission at an argument
  whose walk does not enter the trap's block, and fail it at one whose walk does);
  MojoProofTest/SymGriddep.lean: at grid dependency control, `sm_90a` and `sm_80`.
- MojoProofTest/SymTyped.lean: the block checker at `select` of floats and of pointers, `minmax`
  of vectors and of a constant, `extract` at an index that is not a multiple of the result's
  length (which `Func.check` refuses), `stepvector` of `i1` and `i8`, and a lifetime marker's
  operand at a type other than `ptr`.
- MojoProofTest/SymStatic.lean: the importer's static check of `select` (flags, condition and
  arm types) and of `llvm.vector.extract` (the index, with and without `immarg`: an immediate
  position, `Intrinsic.imm`), `select` of the pointer constant `null`, lifetime markers on
  `poison`, and a vector constant at a parameter declared `immarg` (refused by the importer).
- MojoProofTest/Main.lean: the immediate positions as the union of the recognizer's table and the
  declaration's `immarg` (a register at a declared `immarg` parameter in an unreachable block
  refused, `immarg` on a call's argument refused, a constant accepted), `immarg` on a parameter
  of a defined function refused and on a declared intrinsic's accepted, a uniform constant against
  a vector of 2 ^ 10 and of 2 ^ 20 written elements (`Ty.normConst`), a uniform `i4096` constant
  against 2 ^ 10 and 2 ^ 12 written elements (an integer element reduced at each comparison, a
  cost linear in the lanes), and the colon refusal's message, which quotes the text written
  (`-0 :`, `12 :`).
- MojoProofTest/ImportRules.lean: the importer's rules for immediate arguments (`Intrinsic.imm`,
  in reachable and unreachable blocks), `switch` conditions (`Func.cfgBad`), `llvm.` globals,
  repeated `phi` edges (`Ty.sameConst`, at types of up to 2 ^ 20 bytes), and the one-lane
  pointer casts at run time (`Val.lane0`, on a buffer pointer and on null).
- MojoProofTest/IntrinsicMeanings.lean: the meanings of `ctlz`, `cttz`, `prefetch.tensormap`
  (at `sm_90` with PTX ISA version 8.0 and higher, on a constant block the thread may access;
  unsupported elsewhere) and `trap` (the abort), each through `Grid.run`; the table of minimums
  (`targetTests`: `cp.async` at `sm_70`, `sm_80`, `sm_90a`, `sm_100a` and `sm_100f` and with no
  target, five values that name no target of PTX's list, this library's `sm_70` for a shuffle and
  the barrier, the barrier's PTX ISA version 7.8 (this library's choice), the `cp.async` inline
  assembly of a second entry, and the `+sm_` and `+ptxNN` features; `versionTests`: a `+ptx`
  item that names no PTX ISA version, a negative item, two values in one function, and the
  version-only rows, `%laneid` at 1.3 and `rsqrt.approx.ftz.f32` at this library's 1.4; the
  table of PTX ISA versions; docs/TRUST.md T21 and T22).
- MojoProofTest/SymLifetime.lean: the block checker's lifetime markers (`SEff.live`) at the
  `alloca` flag on: a block whose obligations hold at a launch, a marker on a `getelementptr`
  (refused by the importer's `Func.check`), and accesses outside the lifetime (faults of the
  obligations).
- MojoProofTest/NaiveWalk.lean: the mode by walks at the naive matmul, with its twins;
  MojoProofTest/NaiveWalkSep.lean: `naive_sep`; MojoProofTest/NaiveWalk2.lean: the mode by walks
  at six threads in bounds on inputs of 1,536 and 2,304 cells.
- scripts/safe_sweep.py: the sweep (`--self-test`, which runs scripts/safe_sweep_test.py, prints
  `self-test: N checks run, M failed` and fails when fewer than its floor of 167 checks ran; the
  checks are in scripts/sweep_test_keep.py, sweep_test_compile.py, sweep_test_order.py and
  sweep_test_table.py, which scripts/safe_sweep_test.py runs).
- scripts/L3Programs.lean: roadmap/llvm-ir/kinds.tsv and the witness rule (`--self-test`).
- scripts/SafeSweep.lean: the attempt (`--self-test`).
- roadmap/kernels/sweep.tsv: the sweep's table.
- tests/sweep/: the sweep's corpus, with its manifest and notice.
