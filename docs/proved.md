# What is proved

MojoProof reads the LLVM IR file that `mojo build --emit llvm` writes for each GPU kernel, gives it
a semantics in Lean (integers, byte memory, threads, barriers, warp shuffles, and IEEE floats
through [FloatLib](https://github.com/lean-dojo/FloatLib)), and proves theorems about it. The
semantics leaves two things to choices: an address choice (where the blocks a launch allocates are
placed) and a float choice (the payload of each NaN result, whether and how a `contract` operation
is fused, and the other float freedoms of [TRUST.md](TRUST.md) T7).

A kernel theorem (`Kernel.Sound`) says that, at every address choice and float choice it admits, the
launch starts and has no undefined behavior, no unsupported operation, no data race and no deadlock,
that no write touches bytes that a load marked `!invariant.load` reads, that every run terminates,
that every schedule gives the same result, and that the result meets the spec. No undefined behavior
means no fault of the semantics, some of whose faults are stricter than LangRef and PTX, such as an
aligned barrier with a returned peer. One, threads of a block at two barrier sites, is undefined
behavior in PTX only on a premise about the lowering ([TRUST.md](TRUST.md) T7).

The release of an aligned barrier or `mma` by threads that took other decisions at a condition of
the site, which PTX leaves undefined when they evaluate the condition differently, and, whatever the
decisions, in a cycle with several entries of the blocks the function's entry block reaches (this
library's restriction), is refused, unsupported ([TRUST.md](TRUST.md) T23: the reading of LLVM's
branch decisions as PTX's evaluation of the condition is trusted). A call of `llvm.trap` aborts the
program, a fault of its own kind (`Fault.abort`), not undefined behavior. Each section below gives
its scope (every program, a family of kernels, one named kernel, one intrinsic, every formula or
every float format) and the Lean declaration.

## Spec-free kernel theorems

A spec-free kernel theorem (`Kernel.Safe`, MojoProof/Kernels/Safe.lean) is `Kernel.Sound` at the
relation that holds of every result: all of the above but the spec. Every kernel theorem gives it
(`Kernel.Safe.of_sound`, for every program, kernel, launch, arguments, memory, admission,
observation and relation); its instance is a test at `vector_addition` (MojoProofTest/SafeVadd.lean
`vadd_safe`).

The spec-free mode proves it from the function alone, with no specification: `Kernel.safe_of_admits`
(MojoProof/Kernels/SafeCmd.lean), for every program, kernel and list of paths that `coversEntry`
accepts and every launch, arguments and memory whose pointer bytes are known, gives `Kernel.Safe`
for the observation of the blocks at the admission `Kernel.Admits`: the start succeeds, the block
checker accepts each thread's path, and the trace has no data race and keeps `!invariant.load`'s
promise, decided by evaluation at each choice (not a formula of the sizes).

The command `mojo_safe` applies it to one kernel; it proves the two `bitonic_global_step` kernels of
Modular's tests (MojoProofTest/SweepSafe.lean `bitonicT.safe`, `bitonicF.safe`, one kernel each,
every launch of the admission; their families are below).

For loops, the mode by walks (`Kernel.safe_of_walks`, MojoProof/Kernels/SafeCmd.lean, and `mojo_safe
… walk F`) puts one table check of every block's summary (`coversTable`, MojoProof/Sym/Walk.lean) in
place of the list of paths, and decides each thread's walk of at most `F` blocks at the launch. It
proves the naive matmul kernel with `fmul contract` (MojoProofTest/SweepSafe.lean `naiveT.safe`, one
kernel, every launch of its admission). A witness at one valid launch passes the address check
(`Kernel.Apart`, MojoProof/Kernels/Apart.lean; docs/TRUST.md T11 lists what it asks):
MojoProofTest/NaiveWalk.lean `naiveW.obs` from `naiveW.apart`, by `Kernel.sound_apart`, one block of
2 × 3 threads, `K = 4`, two `1 × 768` binary32 rows, at `Kernel.SepChoice`; `naive_sep`
(MojoProofTest/NaiveWalkSep.lean) adds that check to `NaiveKernel.correct` at that launch.

MojoProofTest/NaiveWalk2.lean `naiveW2.obs` is the same witness with all six threads in bounds, on a
`2 × 768` and a `3 × 768` matrix (`m = 2`, `n = 3`, `K = 4`).

## Kernels from their footprints

vector_addition (tests/corpus/vadd, IR 793e5fe3) is `Kernel.Safe` for the observation of the blocks
at every launch of its footprint's launch test `vaddF.launch` (one-dimensional, `Launch.valid` and
the kernel's launch check), every arguments and memory of `vaddF.Pre`, and every address choice and
oracle, with no admission decided and no premise proved by hand (`vadd_safe_tree`,
MojoProof/Kernels/VaddFoot.lean, by `mojo_foot`). One program.

It is the library's `Kernel.safe_of_foot_ro` (MojoProof/Kernels/FootGuard.lean) at that footprint,
which holds for every footprint `Kernel.footOf` accepts with no `alloca` and no path whose last
block exits by a `phi`, every launch of its launch test and every arguments and memory of `F.Pre`,
given the entry and tree checks, `noAlloca`, the kernel's and its globals' checks and `sharedFits`,
each decided by evaluation ([proofs/safe.md](proofs/safe.md), "The theorem over a launch family
(plan)").

`Kernel.footOf` checks each `byval` parameter and each extent, then the paths it is given: each
access indexes its buffer by the global thread index (at a literal stride too, or computed in 32
bits), by the partner `i ^ s` under the guard `i < i ^ s`, by its base, or, in a read-only buffer,
by an index below a bound proved for every program (`Kernel.idxUb_holds_maps`). Only an access at
the base of a written one-element buffer limits the launch to one thread
(`Kernel.footOf_one_written`). The rules are in [proofs/safe.md](proofs/safe.md).

It accepts 17 of the 268 IR files of tests/corpus and tests/sweep: 11 elementwise at the global
index, 4a6ca6ec (conv3d_transpose_qrscf_to_nk) and 6e66d10b (fcrs_to_krsc), whose read indices are
not the global index, 038f86d8 (repeat_interleave's emit kernel), whose read index adds an entry of
its offset map, the two bitonic steps and set_buf at one thread.

gpu-intro's vector_addition (max/examples/gpu-intro/vector_addition.mojo, IR 4343bce2) is
`Kernel.Safe` at every launch of its footprint's launch test and arguments and memory of
`vaddIntroF.Pre` (`Kernels.vaddIntro_safe`, MojoProof/Kernels/VaddIntro.lean:96, by `mojo_foot`);
the caller proves `Pre`, which `Kernel.Foot.pre?_sound` gives by evaluation at one concrete launch,
arguments and memory; its footprint's bound is the literal 1000
(`Kernel.guardConst`). One program. `mojo_foot` also gives this repository's vmul and vsub
(227fc544, a0b4d9d2: `Kernels.vmul_safe`, `Kernels.vsub_safe`, MojoProof/Kernels/FootFams.lean) and
its f16 and bf16 vadd (b15c0625, de5bc266: MojoProofTest/FootFams.lean), none a Modular function.

cumsum's mask-clearing kernel (max/kernels/src/nn/cumsum.mojo:608, IR f8baf2a1), conv3d's QRSCF
filter transpose (max/kernels/src/nn/conv/gpu/im2col_matmul_3d.mojo:178, IR 4a6ca6ec) and
`set_buffer_lengths_to_zero` (max/kernels/src/nn/attention/gpu/mla.mojo:6017, IR ebe44f31) are each
`Kernel.Safe` at every launch of its footprint's launch test and arguments and memory of its
`Kernel.Foot.Pre` (`Kernels.cumsumClear_safe`, MojoProof/Kernels/CumsumFoot.lean:42,
`Kernels.qrscfNk_safe`, MojoProof/Kernels/QrscfFoot.lean:48, and `Kernels.setBuf_safe`,
MojoProof/Kernels/SetBufFoot.lean:42, by `mojo_foot`); MojoProofTest/CumsumFoot.lean, QrscfFoot.lean
and SetBufFoot.lean meet the premises at the tests' launches, one block of 128 threads (`safe3`,
zero masks) and 864 blocks of 256 (`qSafe`, zero-filled blocks, not the test's data), and at
set_buf's source launch, one thread (`safe1`; its test runs the other branch). One program each.

So is fcrs's filter transpose (cudnn_filter.mojo:41, IR 6e66d10b at width 1, `Kernels.fcrs_safe`,
MojoProof/Kernels/FcrsFoot.lean:46), which none of its five tests launches. So is
repeat_interleave's emit kernel (repeat_interleave.mojo:231, IR 038f86d8, `Kernels.repeat_safe`,
MojoProof/Kernels/RepeatFoot.lean:60), at its test's launch, one block of 256 threads
(MojoProofTest/RepeatFoot.lean's `rSafe`; with every block writable, MojoProofTest/RepeatRw.lean's
`emit_safe_at`).

argsort's `bitonic_global_step` (max/kernels/src/nn/argsort.mojo:341), both compare directions (IR
a4065c82 and 06300ccc), is `Kernel.Safe` at every launch of its footprint's launch test (valid,
one-dimensional, at most 256 threads a block, `Kernel.idxTest`) and arguments and memory of its
`Kernel.Foot.Pre` (`Kernels.bitonicF_safe`, `Kernels.bitonicT_safe`,
MojoProof/Kernels/BitonicFoot.lean, by `mojo_foot`): both buffers read and written at the cell and
at the partner `i ^ j`, the branch on the two loaded words, and the loads after the swap's stores
read defined words (`Kernel.storesLoaded`; not necessarily the words stored).

MojoProofTest/BitonicFoot.lean meets the premises at the test's launch of 512 cells, 2 blocks of
256, `j = 256`, `k = 512` (`safeT`, `safeF`), and at its three launches of 1024 cells (`safeT1024`,
`safeF1024`; values 0 to 1023, not the test's data), not at its ten of 4,096 cells. Safety only, not
a sort; one program each.

## The sweep of Modular's GPU tests

The sweep's sixteenth round ([proofs/safe.md](proofs/safe.md), roadmap/kernels/sweep.tsv) has 13,405
rows. 13,188 are the kept files' rows (of 256 function names, 113 library paths and 272 definitions
(path, function name, line)), each an attempt at checker revision `cd9e838899b24af1` (tree 451077e;
[proofs/safe.md](proofs/safe.md)'s "Round 16 of the sweep" gives its first gaps): 7,634 importer refusals, 5,554 automation failures, 0 proved, 0
counterexamples.

Of the 13,188, the loop-free mode applies (`coversEntry` holds) in 96.

The witness step tries to read each one's launch from its test and checks the generated theorem only
where it reads one (checker revision `e6afdecc7a033874`, at 0f9061c3 on 12-05, witness
reader `273487be59bcaec4`, `--max-threads` 1024): 2 are proved at their examples' geometry and sizes
with zero-filled memory, the inputs read-only.

One is vector_addition of max/examples/gpu-functions (2 blocks of 5 threads, three buffers of 10
zeros, `safe_vector_addition_vector_addition6A6A_793e5fe36a195e73`; the example fills its inputs
with 1.25 and 2.5, so the theorem is about neither those values nor every input), where the test
reaches its enqueue call (`ctx.enqueue_function` at vector_addition.mojo:51) with these arguments if
the example's 11 pinned calls before it return normally (witness.tsv's `# condition` line).

The other is gpu-intro's vector_addition (IR 4343bce2, 4 blocks of 256 threads, three buffers of
1,000 zeros, `safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847`), launched in the compiled
suite of a `comptime if not has_accelerator()`, where the test reaches its launch
(`ctx.enqueue_function` at its :96) on a chain of calls with no may-edge, if the pinned calls at 21
call sites before it return normally (a site in a loop runs once each iteration),
`Float64(i).__mul__` at :68 among them. Both are on the footprint's data route (no thread run, no
byte of the memory read): 9.99 s, 3.90 GiB and 10.24 s, 3.90 GiB (`lake env lean` of the command
alone, imports included).

The coverage history counts only the `correct` rows with a witness: 3 kernel functions
(vector_addition, gemv_kernel and the naive matmul, at `ElemSep.vadd_sep`, `GemvDet.cellsSep` and
`NaiveWalkSep.naive_sep`). The sweep's two `safe` statements above, each at one launch, are not
counted here; MojoProofTest/SweepWitness.lean keeps both. The rest of the sweep's counts, what stops
the other rows, and what the kinds and levels tables credit are in [proofs/safe.md](proofs/safe.md)
("The sweep's counts").

## The semantics

The semantics follows LLVM's LangRef where the corpus reaches it. A `byval` copy lies where
LangRef's allocated objects may (`place`, `launchArgs_placed`): at a nonzero aligned address `x`
with `x + size < 2 ^ w` and `size < 2 ^ (w - 1)` for `w`-bit pointers; an address choice outside
these rules is moved to the lowest placed address, and every placed aligned address is some choice's
(`place_onto`). What else the semantics makes undefined behavior or unsupported, and what the
importer refuses, is in [proofs/semantics.md](proofs/semantics.md).

## The core (`MojoProof/Core/`)

For every machine ([proofs/core.md](proofs/core.md), [proofs/theorem0.md](proofs/theorem0.md),
[proofs/laminar.md](proofs/laminar.md)): a signature `Sig`, trace events, the race check `racy` and
its keyed form `racyByKey` (`racy_iff`, `racyByKey_eq`), happens-before `HB` decided by `hb`
(`hb_iff`), and Theorem 0 (`Sound.of_one_run`): for every machine with `OneRun`, one run from a good
start to a done state that is not bad makes the start sound (`Clean.of_lift` is its form along a
projection). MojoProof's grid is the core's machine `sig` (`Grid.faults_iff`, `Grid.done_iff`,
`kept_sig_iff`), and `Grid.sound_of_one_run` is Theorem 0 there. At one program and launch
(vector_addition), `decide +kernel` proves the run's trace race free
(`MojoProofTest.RacySig.vadd_run_racy`).

## Specifications and their composition

For every size, encoding and rule ([proofs/spec.md](proofs/spec.md)): float rules (`exact`,
`bitwise`, or graded: `laneGrade` is the error of a dot product over `W` lanes added along a tree of
depth `d`, with `dotGrade`, `laneVecGrade` and `vecMatLaneGrade` its cases), the matrix-vector,
vector-matrix and sum specs, and their composition along a wiring (`MojoProof.Core.Wiring`):
behaviors that meet two specs meet the composite (`MeetsAt.comp` for graded rules, `comp_exact`,
`comp_exact_graded`, `comp_bitwise_graded`, `comp_bitwise_exact`, `comp_bitwise`, and
`comp_graded_exact` through a modulus of continuity), each with its representability or NaN premise
and a test where the composition fails without it (MojoProofTest/Core/SpecComp.lean,
SpecCompGraded.lean).

## The TorchLean importer

At every shape ([proofs/import.md](proofs/import.md)): TorchLean's `Tensor.contract … .matvec` and
`.vecMat` over the reals are `Spec.matVec`'s and `Spec.vecMat`'s functions
(`MojoProof.Import.matVec_eq`, `vecMat_eq`), through the importer `MojoProof.Import.torchLean` that
the `import_spec` command declares; for every importer, words that meet a graded rule are within the
grade of the importer's denotation (`MojoProof.Core.Importer.Graded`, `graded_of_holds`).

## Matrix-vector and vector-matrix products

For every IEEE format, lane count, length, tree and input grade, lanes' dot loops added along a tree
are `MojoProof.Core.Approx` at `laneGrade` (`MojoProof.Sem.treeDot_approx`), and so is every lane of
a butterfly (`MojoProof.Tile.bfly_approx`, `groupDot_approx`); words NaN-equal per row to `groupDot`
meet `Spec.matVec`'s rule (`MojoProof.Tile.groupDot_rows_holds`), and per column `Spec.vecMat`'s
(`groupDot_cols_holds`) ([proofs/tile.md](proofs/tile.md), [proofs/gemv.md](proofs/gemv.md),
[proofs/dot.md](proofs/dot.md)).

Two programs, hand-proved, not by `mojo_kernel`. gemv_kernel
(tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll) meets
`Kernel.Sound` against `Spec.matVec (laneVecGrade 32 5 ⌈n / 32⌉)` at every valid launch with `y` and
`z` sizes 1 whose block's `x` size 32 divides and whose warps' rows cover the matrix's rows, for a
closed caller memory holding the inputs (`MojoProofTest.GemvSound.kernel_sound_any`, a corollary of
`GemvDet.kernel_det`).

gevm_kernel (tests/corpus/gemv/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll)
meets it against `Spec.vecMat (vecMatLaneGrade 32 5 ⌈m / 32⌉)` at every valid launch with 1024
threads a block in `x`, a one-dimensional grid and `N = 32 · L.grid .x`, `32 ∣ K`, `K < 2 ^ 31` and
`K N < 2 ^ 29` (`MojoProofTest.GevmSound.kernel_sound`, by `MojoProof.Sem.kernel_sound_sig`).

Each holds against TorchLean's operation too (`gemv_torchLean_any`, `gevm_torchLean`), with every
premise met at one launch (`sound64`, `torch64_any`; `sound1024`, `torch1024`). `N = 32 · L.grid .x`
stays a premise: the IR has no guard against `N`. Not proved: gemv_kernel at a `y` or `z` size above
1, where two warps can share a row and two stores at its cell would race (`row_race`, by evaluation
of the stores' events).

`GemvDet.kernel_cells` states gemv_kernel's rows in the blocks, with the witness `GemvDet.cellsSep`
at `launch2 1 1 64 1`: some complete run's blocks hold the rows and pass `Kernel.Apart`
(`GemvDet.apartSep`, from `GemvDet.sepSlots`).

## Mixed-radix indices and views

For every size assignment, radix list and width ([proofs/mixed-radix.md](proofs/mixed-radix.md)):
an index in range is below its radix product, two are equal exactly when their digits are, and one
whose radix product is below `2 ^ (w - 1)` fits `w` bits (`MojoProof.Core.MixedRadix.lt_prod`,
`eq_iff_digits`, `fits`). For every machine with an injective placement, the tiles of a well formed
view are a tiling (`MojoProof.Core.View.tiling`; at a key stride `tilingAt`, exactly when the layout
is separated, `tiling_separated`), cover a range of key values under the least premises (`cover`,
`cover_iff`, `coverAt`, `cover_iffAt`), and coarsen to the union of the tiles inside
(`coarsen_tile`). Tests at gemv's warp view, the naive matmul's thread view and layer norm's block
view, with mutants (MojoProofTest/Core/View.lean, ViewStride.lean, ViewWords.lean).

## Layer norm's loop

One family of programs, the corpus's four rank-1 block files
(ln_rowwise_block_t0_r1_ax0_w1_bs{64,128,256,1024}, which differ only in the block size `B`;
[proofs/layernorm.md](proofs/layernorm.md)): the loop's guarded tiles tile and cover the row at
every block size and row length (`ln_guard_tiling`, `ln_guard_cover`); for thread `tid < 1024` and
`n < 2 ^ 32`, from a given thread state at the loop's header, the run to the loop's exit writes the
output floats `B j + tid < n` (`lnStores`), each a layer norm output by the semantics' float rules,
and nothing else (`MojoProofTest.LnRun.runB`, `run_entryB`; at each file, `run_entry_64`,
`run_entry_256`, `run_entry_1024`).

At block size 128, `tid < 128` and `n ≤ 2 ^ 24`, given Welford words as the mean and inverse
deviation and `lnorm_error`'s premises, a finite output is within FloatLib's mixed error of
TorchLean's `layerNorm` (`run_torch`). Not proved: the code that computes the mean and inverse
deviation, the 64, 256 and 1024 files' runs in their own programs, and any launch (the padded
`byval` argument makes every launch's start unsupported).

## Schedule independence

Every program: from a memory whose stored pointers name only blocks it has allocated, the steps of a
launch are confluent up to faults and races (`Grid.confluent`), so one run to the end with no fault,
no race and no broken `!invariant.load` promise shows that every schedule of that launch, at the
run's address choice and float choice, is safe, race free, makes progress, terminates and gives the
same result for every observation that reads only the memory's blocks (`Grid.start_sound`; a run at
another address or float choice is not covered and may differ); the same statement, at the same
premise, follows from Theorem 0 at `sig` (MojoProofTest/Theorem0.lean).

## The blocks of a run

Every program (MojoProof/Sem/Slots.lean): for every kernel, launch, arguments, memory, address
choice and oracle, every block of every grid the start's grid reaches is a start block with its
shape and owner, or the `alloca` slot of some thread `n` at some step `k`, numbered `next + Nat.pair
n k` at the step's placement (`Grid.start_reach_slots`); for a kernel whose `alloca`s come first,
`k` is below their count and every block's fields are in `Mem.runKeys` (`Grid.start_reach_keys`; its
instance is gemv_kernel's `GemvDet.sepSlots`).

## The block checker is sound

Every program ([automation.md](automation.md)): a block, a path of blocks or a path to `ret` that
the symbolic checker accepts runs as its summary says whenever the path's conditions hold at its
entry (`Block.sound`, `Block.sound_pathWith_ptrs`, `Block.sound_retWith`), with `fmul contract`
products (`Block.soundC`), with `alloca`s (`Block.soundAt`, `Block.sound_pathAt_ptrs`) and through
loops with `alloca`s, the blocks the run adds set dead at its end (`Runs.of_chainsAt`,
`Runs.of_chainsDead`). automation.md lists the fragment: the statements, casts, intrinsics and
constants the checker reads. A block's `mem` obligation holds exactly when its effects run on
`sig`'s metadata (`SEff.holds_iff_runMeta`), which decides a closed one
(`SEff.holds_of_runMeta_toBool`).

## Segments that end at a collective

Every program ([proofs/canon.md](proofs/canon.md), [proofs/gemv.md](proofs/gemv.md)): the statements
of a block up to a barrier, a warp shuffle or a lifetime marker that the checker accepts run to the
call's wait (`Seg.sound`, `Seg.resume`, `Seg.lifetime`), and a block's segments run in turn for
every value each collective delivers (`Seg.through`, `Piece.through`, `Piece.throughTo`, the premises
one decided checker, `Piece.walk`). One program, gevm_kernel `1308aaae`: every thread runs from its
entry through its loop to the barrier and then its five butterfly shuffles to `ret`
(`MojoProofTest.GevmBar.bar`, `GevmLane.thread`), and the grid's run is built by
`MojoProof.Sym.Kernel.run_of_prefixes` (`MojoProofTest.GevmWarp1.grid`).

## The release's refusal in a cycle with several entries

Every label bound, graph, label, function and thread (MojoProof/Sem/CtrlGraph.lean,
[proofs/safe.md](proofs/safe.md)): the release rule's flag for a cycle with several entries implies a
control dependence (`MojoProof.Sem.ctrlScan_flag`), so a thread whose frames have no control
dependence is in no such cycle (`Func.irreducible_of_ctrlDeps`, `Thread.irreducibleAt_eq_none`); along a run
of one frame with no call, the frame's trace is the decisions of its edges
(`MojoProof.Sym.steps_trace`). Not proved: that two threads with equal decisions are at the same
iteration of each cycle with one entry.

## A start through one barrier, and butterfly rounds

Every program and launch ([kernel.md](kernel.md), [proofs/canon.md](proofs/canon.md)): threads that
run in turn to a barrier, then every block's barrier fired, then to their ends, with no race and the
`!invariant.load` promise kept, make the launch sound (`Seq.start_sound_bar`); a full-mask shuffle
resumes each lane with its source lane's operand (`Grid.fire_shfl`); butterfly rounds leave each lane
`bflyRoundsAt F` of the first values, and the semantics' `fadd` rounds are `Model.add`'s wherever no
partial sum is a NaN (`bflyRoundsAt_of_shfl`, `bflyRoundsAt_deliver`). Tests on hand-written kernels
at 2, 4 and 8 threads (MojoProofTest/SymWait.lean, SymColl.lean, SymChain.lean).

## Canonical runs through blocks, barriers and warps

Every program and launch ([proofs/canon.md](proofs/canon.md)): the canonical run takes the blocks, a
block's phases between barriers, its warps and each warp's lanes in turn, firing a shuffle once its
last lane waits and a barrier once its block's threads wait (`PhaseRun`, `BlockRun`, `CanonWait`,
`WarpWait`; one phase per block, `CanonRun` and `WarpRun`, `PhaseRun.of_canon`); it is a run of grid
steps to a done grid, and with the end checks the start is sound (`PhaseRun.start_sound`,
`CanonRun.start_sound`).

From each warp's lanes' runs in the segment checker's form the kernel theorem follows for every
program (`Kernel.sound_of_phases`, with `Kernel.sound_of_warps` its case with no barrier, both
corollaries of `Kernel.sound_of_prefixes`); the `warp_route` tactic builds a warp's run. Tests on
hand-written kernels at 4 to 70 threads, with twins for a missing fire, another mode, a mask that is
not full and another barrier word (MojoProofTest/SymCanon.lean, SymCanonBar.lean, KernelWarps.lean,
KernelPhases.lean, KernelTwoWarp.lean); no corpus kernel uses `Kernel.sound_of_warps` or
`Kernel.sound_of_phases` yet.

## Kernels from checked paths

Every program ([kernel.md](kernel.md)): from a per-thread invariant, each thread taking a loop-free
path the checker accepts or a sequence of checked loops to `ret`, with every final memory's trace
race free, keeping `!invariant.load` and meeting the spec, the kernel theorem follows
(`Kernel.sound_of_chains`; `Kernel.sound_of_paths` its loop-free case; `Kernel.sound_of_chainsAt`
with `alloca`s), and the tree check gives that some listed path is taken
(`MojoProof.Sym.pathTree_sound`). The `mojo_kernel` command applies it to one named kernel with the
user's precondition, invariants, trip counts and postcondition; it refuses a nested loop and a loop
with no clause.

## Loops

Every program: a loop the checker accepts runs its rounds for every trip count whose rounds meet
their conditions (`Block.sound_loop`), and a thread runs through a sequence of loops to its end
(`Runs.of_chainWith`, `Runs.of_chainsAt`), with the facts the rounds keep (MojoProof/Sym/LoopFacts.lean:
`LoopSeg.kept_round`, `Valuation.iterate_loads`, `LoopSeg.steps_k`). This is only partly automated:
the invariant and the trip count are the user's. The `loop` clause's kernel theorems are for test
programs, each at one memory, address choice and float choice (MojoProofTest/KernelLoop.lean
`kernelK`, KernelCells.lean `kernelC`).

Every program: a counted loop read at its header (`LoopInv.ofHeader`, MojoProof/Sym/LoopInv.lean:
the phi's seed at its signed value at the counter's width, the phi's two incoming blocks exactly the
header's predecessors, the latch ending with a branch to the header, and the latch reached from the
body and not from the exit) keeps the counter in its interval at every round whose step and round
conditions hold at the round's iterate, for a bound `y` with `y + c ≤ 2^(w-1)` at the step `c` and
width `w` (the premise `hfit`: at `i8` from 126 with step 2 below the bound 127 the counter wraps to
-128 at round one, `MojoProofTest.LoopInv.wrap8_not_round1`) (`LoopInv.rounds_iter`,
`LoopInv.sound_loop_iter`). One program: for the naive matrix product's loop at its header `%46`, at
one context and memory, for every bound `K ≤ 4`, the thread runs `K` rounds back to the header, the
counter's signed value `j` at round `j` with `0 ≤ j < K` (`MojoProofTest.LoopInv.naive_interval`,
every premise proved). `RoundStep` is not yet derived from the path's summaries for every program.

## Elementwise kernels

A family ([proofs/elementwise.md](proofs/elementwise.md), [kernel.md](kernel.md)): every kernel whose
parameters are `byval` buffer structs and a count, at one float choice and every address choice,
meets the kernel theorem for memories and inputs that meet `Map2.Pre`, given that the launch starts
and each thread takes a checked path to `ret` storing the spec's bytes (`Kernel.sound_mapN`,
`Kernel.sound_map2` its three-struct case); a finite output float is the operation on the inputs'
cells (`Kernel.map2_real`), the same at every choice (`Kernel.map2_finEq`), on the first `min n T`
cells for `T` threads (`Kernel.map2_min`).

Modular's `vector_addition` example and this repository's vector multiply, one kernel each, at every
valid one-dimensional launch, memory that meets `Map2.Pre`, address choice and float choice: each
output cell `k` below `n` and the thread count holds `x k + y k` (`x k * y k`) rounded to binary32,
and nothing else changes (`MojoProof.Kernels.vadd.correct`, `vmul.correct`; where finite, TorchLean's
operation, `MojoProofTest.Kernel.vadd_real`, `vmul_real`). For every format (half, bfloat, float,
double), the three elementwise programs retyped at it are sound under the same premises at that
format (`vadd.family`, `vmul.family`, `vsub.family`, by `vadd.sound_retype`); at half and bfloat,
the vector_addition compiles' theorems are generated at their files (`MojoProofTest.v16.correct`,
`vb16.correct`), not derived from the family.

## Modular's naive matrix product (`matmul_kernel_naive`)

A family, in the tests ([proofs/contract-off.md](proofs/contract-off.md), [kernel.md](kernel.md)):
the kernel compiled in Float32 with `fmul contract`, at every row stride of `A`, `B` and `C` (the
multistage GEMM test's specialization and tests/corpus/naive_k512 are members), for every oracle
family, valid launch with side 1 in `z`, sizes below `2 ^ 31` and memory that meets `Mat.Pre`: no
run faults or races, every run terminates, and each cell in the launch's window holds the contracted
dot loop of its row of `A` and row of `B`, every other byte the caller's
(`MojoProofTest.NaiveFam.sound`, from `Kernel.sound_mat`, the loop's invariant proved by hand; at
the GEMM test's strides `MojoProofTest.NaiveKernel.correct`, which `mojo_kernel` also proves).

A finite cell is within `dotBound` of the real product (`NaiveFam.matmul_error`) and, where no step
fuses, TorchLean's `Tensor.matmul` up to NaNs (`NaiveFam.matmul_nanEq`). The contraction-off build
observes exactly what the original observes under never-fusing oracles
(`Kernel.Obs.contractOff_iff`; `MojoProofTest.NaiveOff.matmul_nanEqF`), and under fusion the two can
differ (`MojoProofTest.ContractOff.twin`, one example).

## Refutations

Every program: a violation the trace-replay checker reports disproves the kernel theorem at that
input (`Kernel.replay_sound`). A fault the semantics has and PTX does not (an aligned barrier with a
returned peer, [TRUST.md](TRUST.md) T7) disproves the theorem of the semantics, not safety on the
GPU. A fault at two barrier sites disproves safety on the GPU only if the lowering keeps the sites
distinct PTX instructions, and an abort at `llvm.trap` (`Found.abort`) shows that the program
aborts. For every program, five wrong elementwise outputs (a cell left out, the output left
unchanged, two cells swapped, zeros, a copy of an input) are each refuted once the checker reports
their violation (`Kernel.replay_canaries`).

## `rsqrt.approx`

One intrinsic: the semantics gives `rsqrt.approx.ftz.f32` exactly the results that meet our reading
of PTX's documented contract (`rsqrtOk`, with a rational relative error bound of 1.0718 times
`2^-23`, just above PTX's `2^-22.9`; `rsqrtOk_of_rsqrt`, `rsqrt_toNatBits`), and FloatLib's
reciprocal square root, with subnormal inputs flushed to zero, meets it, so the contract can always
be met (`rsqrtOk_rSqrt`).

## SAT certificates

Every formula: a RUP certificate that Lean's kernel checks proves the formula unsatisfiable
(`MojoProof.Cert.unsat`).

## Skeleton transfer

Every program that passes a labelling check of its registers (`Labels.Ok`;
[proofs/skel-kernel.md](proofs/skel-kernel.md)): one run at one address choice with no fault, no
race and no broken `!invariant.load` promise gives safety, race freedom, progress, termination and
determinacy for every memory that differs from the first only in the payload blocks' data bytes, at
every float choice (`Grid.skel_run`, `Grid.skel_six`), and the kernel theorem for the blocks
(`Kernel.skel_sound`); instances at vector_addition on one and six threads
(`MojoProofTest.SkelVadd.skel_vadd`, `SkelVadd23.skel_vadd23`).

## Dot products

Every IEEE format and length ([proofs/dot.md](proofs/dot.md),
[proofs/warp-dot.md](proofs/warp-dot.md)): the loop `acc := fadd acc (fmul a b)` from `+0`
(`dotLoop`) is FloatLib's in-order dot product up to NaNs with contraction off (`dotLoop_nanEq`)
and, at every fusion choice, a finite result is within `dotBound` of the exact sum (`dotLoop_error`,
`dotLoop_error_zero`); the loops of a matrix product's and a matrix-vector product's cells are
TorchLean's entries in the same two ways (`matmul_cell_nanEq`, `matmul_cell_error`,
`matVec_cell_nanEq`, `matVec_cell_error`; on the first `K` columns at two strides,
`matmul_cols_error`).

The gemv kernels' order, 32 strided loops then five butterfly rounds (`warpDot`), and every group of
`2 ^ k` lanes (`groupDot`), at every oracle, give a result that, when finite, is within
`laneGrade`'s error of TorchLean's matrix-vector and vector-matrix entries (`warpDot_matVec`,
`warpDot_vecMat`, `groupDot_error`), and with contraction off FloatLib's `Model.reduceAlong` along
the butterfly tree up to NaNs (`warpDot_nanEq`; not the sequential fold,
`MojoProofTest.WarpDot.eq40`).

For gevm_kernel's transposition through shared memory, the accesses are race free and every schedule
gives the run's observation (`racy_tpose`, `Grid.sound_cells`, `sound_tpose`). For sum_kernel's
pattern, the halving tree in shared memory has no race (`racy_halving`) and an `atomicrmw add` sum is
the same in every order of the blocks (`rmw_add_perm`); that the kernel's runs have these patterns is
not proved.

## Reductions, Welford statistics and norms

Every IEEE format, length and tree ([proofs/float-reductions.md](proofs/float-reductions.md)): a
finite sum along any FloatLib `ReductionTree` over a permutation of the indices is within `((1 + u)
^ depth - 1) · Σ |v j|` of the exact sum (`sum_error`), with the halving loop and butterflies as
trees (`halve_error`, `block_error`); the two-pass mean and variance, softmax, masked softmax,
log-sum-exp and log-softmax are within mixed errors of the exact values, TorchLean's `var` and
softmax among them (`mean_error`, `var_error`, `softmax_error`, `maskSoftmax_error`, `lse_error`,
`logSoftmax_error`).

Two trees over the same distinct leaves agree up to NaN payloads at every input exactly when their
canonical forms are equal (`eval_add_eq_iff`; equal forms suffice for any trees,
`MojoProof.Float.eval_nanEq_of_canon`), so there are `(2n - 3)‼` sums of `n ≥ 2` distinct inputs
(`card_sums`), and a warp's butterfly and the halving rounds have one canonical form
(`bfly_nanEq_halve`).

Every IEEE format ([proofs/float-welford.md](proofs/float-welford.md),
[proofs/float-norm.md](proofs/float-norm.md)): Welford's merge along any tree and its loop, at every
choice of contraction, give, at most `2 ^ p` leaves (`p` the precision) and finite words, the exact
count and a mean and sum of squared deviations within `welfErr`'s bounds (`welfordC_error`,
`wloop_error`, `wmean_error`, `wvar_error`).

In binary32 with `rsqrt.approx`'s contract, `ε > 0`, its operand finite, positive and normal and a
relative error below 1 (`hδ`), a finite layer norm output is within a mixed error of TorchLean's
`layerNorm` (`lnorm_error`), and an RMS norm output of `x j / √(𝔼 x² + ε) · γ j` (at `γ j + o` with
a weight offset `o`) (`rmsnorm_error`, `rmsnormOff_error`, `rmsnormOff_widen`).

Mojo's float32 `exp`, through `ex2.approx.ftz.f32` under its contract (T17), is within the mixed
error `ex2Rel · |exp| + 2 ^ -126` of `exp` (a subnormal result may flush to zero; `ex2_error`,
`ex2Sum_error`). One binary32 instance each. Not proved: formats other than IEEE's, a merge with an
empty state, the loop composed with the merges, a softmax entry under the contract, and that a grid
run computes these trees.

## Layout laws

Every layout meeting each premise, on a model of Mojo's layout library transcribed from
modular/modular bbc13a71 (trusted, T16; [proofs/layout-laws.md](proofs/layout-laws.md)): the offsets
of scalar and mixed coordinates (`Lay.call_scalar`, `Lay.call_mixed`), coalesce (`Lay.coalesce_call`),
`row_major` a bijection (`rowMajor_inj`, `rowMajor_onto`), idx2crd (`idx2crd_call`), zipped divide
(`Lay.zippedDivide_size`), upcast (`Lay.upcast_fuse`, `Lay.upcast_scale`), swizzles and bit layouts
linear over F2 (`Swizzle.call_xor`, `BitLayout.call_xor`, `placement_call`, `Swizzle.twoLevel_call`)
and composition (`Lay.compose_call`; `Lay.compose_all` under `carryFree`). Without the premises,
counterexamples hold by evaluation (one filed as modular/modular #7738). Tests, not proofs: the
compiler's folded values equal the model's on 43 static layouts, and a CPU run's on 8 of 9 layouts
with runtime leaves.

## The tile layer

Outside the trusted base ([proofs/tile.md](proofs/tile.md)): tile programs and their interpreter
(MojoProof/Tile/Basic.lean). Every kernel with `Kernel.sound_map2`'s conclusion refines `map2`
(`map2_refines`; `vadd_tile`, `vmul_tile`, `vsub_tile`); `dot c K` ends without a fault and meets the
product at every format, flag and placement with no two threads at one cell (`dot_run`, `dot_meets`); and every kernel with
`Kernel.sound_mat`'s conclusion refines it (`mat_refines`; the naive family, `naive_tile`) and, when
the second matrix has one row, meets `Spec.matVec matVecGrade` (`mat_holds`, `kernelRows_meetsAt`;
`naive_holds`, `naive_meetsAt`). Not proved: the loop's oracle steps from the kernel's paths, phases,
shared memory and collectives.

## Tensor cores and asynchronous copies

Every layout family ([proofs/tensor-core.md](proofs/tensor-core.md)): the A, B and C/D fragments of
`mma.m16n8k<k>` and `mma.m8n8k4` (tf32, bf16, f16, f64, 8-bit and 4-bit inputs), and the
destinations of `ldmatrix.x<q>`, are bijections between the 32 lanes' registers and the tile,
checked against the ISA's tables; `mma` on the fragments (but `m8n8k4`'s f16 shape, four independent
products a warp, which has no `mmaFrags` execution) is TorchLean's `matmul A B + C` over the reals,
and within a stated bound of it under an accumulation contract (trusted, T14), which the fused block
accumulation `fuseAcc` meets in every IEEE format (`fuseAcc_ok`).

The grid fires a warp's `mma` with bf16 or f16 inputs and an f32 accumulator on finite words under
the launch's policy (`Grid.fire_mma`, `mmaWarp_spec`, `ldmWarp_spec`;
MojoProofTest/TensorCoreGrid.lean). For one thread's `cp.async` operations, at every completion
order the ISA permits (T15), after `cp.async.wait_group n` at most `n` groups are pending and every
copy of the older groups has landed ([proofs/async-copy.md](proofs/async-copy.md)).

Conformance tests, not proofs: one A100 agrees with the `mma.m16n8k16` bf16, `ldmatrix.x4` and
`cp.async` models, its accumulation exceeds `dotBound` once, and it computes `fuseAcc` at `n = 8`,
`p = 24` (tests/gpu/).

## Not proved yet

- Kernel theorems for the other corpus kernels: the importer accepts `tiled_matmul` and most
  corpus files, but only the elementwise kernels above, the tutorial's `vector_subtraction`, the
  naive matrix product's row-stride family, gevm_kernel's one file (its shared array and barrier;
  `Kernel.Sound` above) and the two files of tests/corpus/gemv/ have one; not the GEMM test's 12
  other naive specializations (the nine other float32 ones are not checked to be members of the
  family). For the family's threads in bounds, the loop's invariant, its three premises and the run
  are proved by hand in the tests, and `mojo_kernel` generates the GEMM test's one program's run
  from them, not the invariant;

- launches other than one-dimensional ones for the elementwise kernels above (the naive matrix
  product's theorem covers every valid launch with side 1 in z), and real MAX kernels (layer norm,
  softmax, GEMM) against the PyTorch-level operations they implement;

- that a grid run reaching `ldmatrix` or `cp.async` computes the models above: the grid does not
  dispatch them yet; and a grid `mma` other than bf16 or f16 inputs with an f32 accumulator on finite
  words;

- the naive matrix product's, gemv_kernel's and gevm_kernel's theorems at their Mojo
  1.3.0.dev2026112705 compiles (tests/corpus/mgemm_dev2026112705/, gemv_dev2026112705/). For the naive
  matrix product, `mojo_kernel naiveRun` (MojoProofTest/Nightly.lean) derives the contract file's
  paths and chain from the program and the path checker accepts them, but `naiveRun.sound_inv` keeps
  the thread's run through the loop (`LoopIterWith` at each `Mat.Thread`) as a premise;
  `naiveOff_of_sound` gives the nocontract file's theorem from any theorem of the contract file.
  gemv_kernel's and gevm_kernel's compiles there are outside the checker's fragment. The vector
  kernels' compiles there are the pinned files' bytes, so their theorems hold at them
  (MojoProofTest/Nightly.lean);

- any theorem of the gfx942 Triton files (tests/triton/vadd_b128_gfx942.ll, iota_b128_gfx942.ll):
  they import up to `llvm.amdgcn.readfirstlane.i32`, which is refused, since the semantics has warps
  of 32 lanes and no wave of 64 (MojoProofTest/TritonAmd.lean). `Program.entry_body` is stated at
  `Func.kernel` (`ptx_kernel` or `amdgpu_kernel`);

- anything after the LLVM IR: LLVM's optimizer, the NVPTX backend, `ptxas`, the driver and the GPU;

- the lexer, parser and printer, which are checked on every corpus file and at every import (printing
  gives back the file's tokens) but not proved.

## What the theorems assume

What the theorems assume (Lean and the libraries, where the IR comes from, and our reading of LLVM's
and PTX's documentation) is listed in [docs/TRUST.md](TRUST.md).
