# Proof documents

Each file states one family of theorems with its exact premises and scope, gives the informal proof,
and names the Lean declarations, the instances and the twins (tests showing that a premise is needed).
The Lean statement is the reference: where a document's statement and the Lean one differ, the
document says so. The parts below go from the grid of threads to single kernels; each part uses the
ones before it. Some documents number their statements (T2 to T5, with parts such as T3a) and
invariants (W1 to W5); these numbers are the documents' own, not the items of `docs/TRUST.md`.

## 1. One run is enough

1. `one-run.md`: `Confluent.one_run`, for every relation: if a step relation is confluent up to an
   equivalence and a set of bad states (`Confluent`), one run to a normal state that is not bad shows
   that every run from the start is finite, that no reachable state is bad, that every normal
   reachable state is equivalent to that one, and that every reachable state reaches a state
   equivalent to it in at most as many steps as the run (`MojoProof/Core/OneRun.lean`).
2. `adapter.md`: `Grid.sound_of_one_run`, the seven fields of `Grid.Sound` from one run, for every
   program: for a step relation on states that projects onto `Grid.Step` and lifts every grid step,
   confluent up to an equivalence that keeps `Done` and the observation, with persistent bad states
   that include faults, racy traces and broken `!invariant.load` promises, one run to a done state
   that is not bad and whose observation meets `R` makes the start's grid sound. It is the core's
   `MojoProof.Core.Clean.of_lift` at `sig`, carried back by `Grid.Sound.of_clean`. Its instances:
   `Grid.sound_commuting` (`N` threads that each return in one step, changing the memory by maps
   that commute and keep the trace; at 2 and 3 threads that end their allocas: `MojoProofTest/Close.lean`,
   `sound_dead`) and its case `Grid.sound_returning` (no change of the memory),
   for every observation and relation that the final memory meets when its trace has no race and
   keeps `!invariant.load` (at one thread on `Launch.one`: `MojoProofTest/Close.lean`,
   `sound_one_ret`); and `Kernel.sound_ret_launch`, the kernel `ret void`, on every launch, closed
   memory, address choice and oracle (`MojoProof/Sem/Trace.lean`). Its section "The observation of
   an elementwise output": the observation of a block after stores to some of
   its cells, for every layout, codec, shape and order (`Block.holds_writes`, `Mem.tensor_writes`),
   on a rank-1 binary32 buffer (`Mem.tensor_vec`), and TorchLean's elementwise `a + c` when every
   cell stores what `fadd` gives and no sum is a NaN (`Mem.tensor_vec_add`,
   `MojoProof/Sem/Elementwise.lean`; instances `vec_inst`, `add_inst`, twins `add_twin_partial`,
   `add_twin_nan` in `MojoProofTest/Elementwise.lean`).

## 2. Schedule independence and race freedom

3. `schedule.md`: T2, schedule independence up to bad grids (a fault or an enabled race), for every
   program, kernel, launch, arguments, address choice and oracle, on a caller's memory whose pointer
   bytes name known numbers (`Grid.confluent`, `MojoProof/Sem/Determinism.lean`). Its conclusions:
   one run to a done grid that is not bad makes the start's grid sound for every observation that
   reads only the blocks (`Grid.start_sound`); a barrier with a running participant does not
   complete, for every launch with non-empty blocks of threads (`Grid.fired_run`), so an enabled
   race stays enabled or makes the trace racy at contexts that put each running thread `n` in block
   `n / volume L.block` (`Grid.Step.raceEnabled_of_ctx`); if a reachable grid is bad, so is every
   reachable grid
   without a step (`Grid.start_refute`). The document lists the lemmas in order: the trace relation
   `Trace.Same` and the grid relation `Grid.Same`, the pending accesses of a step
   (`Thread.pending`, `step_pending`), the cases of the diamond (two threads' steps,
   `Grid.advance_comm`; a step and a collective call, `Grid.advance_fire_comm`; two collective calls,
   `Grid.fire_fire_comm`; two `atomicrmw`s of one operation at one pointer,
   `Grid.advance_atomic_comm`), and that a bad grid stays bad (`Grid.Step.bad`,
   `MojoProof/Sem/Bad.lean`). Two design choices make it hold: the diamond admits two bad grids
   (S1), and an admitted `atomicrmw` leaves its result register unset (S2). The invariants W1 to W5
   hold in every grid reachable from the start, for every program (`MojoProof/Sem/Confluence.lean`).
   Instances and twins: `MojoProofTest/Determinism.lean`, `Bad.lean`, `Start.lean`.
4. `schedule-owned.md`: T2′, schedule independence under an ownership discipline, for every program
   whose accesses follow one tiling (`Grid.confluent_owned`, `Grid.owned_bad`, `Grid.owned_clean`,
   `MojoProof/Sem/ScheduleOwned.lean`), and `Grid.Sound` from one run whose trace meets the
   discipline (`Grid.owned_sound` with `racy_kept_of_local`). It takes the caller's memory to be
   closed: the start's check `Mem.checkClosed` is finite and reads no block from `next` on, so a
   memory that is not closed can pass it (`Closed.start_twin`), and that the start's grid is closed
   takes the caller's hypothesis on the pointer bytes (`Grid.start_closed`). Instances and twins:
   `cells_sound`, `cells_sound_twin`, `confluent_owned2`, `clean2`, `inv_twin`, `confluent_cells`,
   `cells_twin` in `MojoProofTest/ScheduleOwned.lean`.
5. `fast-race.md`: `fast_sound`, for every launch and every shaped trace whose accesses are by the
   launch's threads in their blocks: if the fast race check `fast`, which groups the accesses by
   byte, finds no race, then the core's `racy` at `sig` finds none (the converse is not proved;
   `MojoProof/Sem/RaceSig.lean`).
6. `barrier-owned.md`: race freedom when ownership changes at barriers, per barrier interval, for
   every trace (`racy_eq_false_of_phased`, from the writer form `racy_eq_false_of_writers`,
   `MojoProof/Sem/Trace.lean`). On a run, one race-free run makes the start's grid sound
   (`Grid.start_sound_of_racy`), and so do cells written before the barrier and read after it,
   gevm_kernel's transposition pattern, for every block size, cell width and cell map injective on a
   block of threads (`Grid.sound_cells`, `Grid.sound_rounds`, `MojoProof/Sem/Shared.lean`).
   `reduction.md`: the halving tree of a reduction has no race, for every number of threads per
   block of threads, cell width and stride sequence (`racy_halving`), blocks whose accesses are
   atomics of one commuting operation on the same bytes do not race (`racy_dropBlocks`), on a run
   both (`Grid.sound_halving`), and an atomic sum's output word is the same for every order of the
   blocks of threads, width, number of blocks and words (`rmw_add_perm`, `MojoProof/Sem/Rmw.lean`).
   That the kernels' traces have these access patterns is not proved.

## 3. Memory layout and the launch

7. `layout-tiles.md`: written tiles give the tensor, for every layout, codec, shape and offset map
   (`Block.holds_of_tiles`, `Block.holds_puts`, `MojoProof/Sem/Buffer.lean`), and the stride
   arithmetic proved once (`stride_lt`, `apart_stride`, `Tiling.ofApart`).
8. `index.md`: the global thread index `ctaid.x * ntid.x + tid.x`, as the IR computes it in `i64`,
   is the word of the thread number for the threads of a launch with a one-dimensional grid and
   block, so it is injective there (on a two-dimensional block it is not, `twin22`); two threads
   with one index have equal `ctaid` and `tid` in that dimension; for every valid launch, thread
   number, width and flags (`Launch.index_ops`, `Launch.index_oneDim`, `Launch.index_inj`, and the
   word lemmas `intCast_ofNat`, `intCast_sext_ofNat`, `intCast_trunc_sext`, `intBin_add_ofNat`,
   `intBin_mul_ofNat`; the word lemmas at `2 k < 2 ^ w` are corollaries of the core's
   `MojoProof.Core.WordFit` (`MojoProof.Core.WordFit.of_lt` through `MojoProof.Core.WordFit.two_mul_lt_iff`), and
   `coord_onto`'s bound is `MojoProof.Core.MixedRadix.lt_prod` ([mixed-radix.md](mixed-radix.md));
   `MojoProof/Sem/Index.lean`; instances `index24`, `eval24`, `inj24`,
   `roundtrip24`, twins `twin22`, `roundtrip_twin` in `MojoProofTest/Index.lean`).
9. `precond.md`: the precondition of a binary elementwise kernel over `LayoutTensor`s with a static
   layout, and that it can be met, for every layout, element codec, length, inputs, element count
   and address choice (`Map2.Pre`, `Map2.mem`, `Map2.pre_mem`), with the byval codecs
   (`Layout.Codec.ptr`, `Layout.Codec.ptrArg`) and `Mem.Closed.alloc`
   (`MojoProof/Sem/Precond.lean`). On `vector_addition` the precondition gives the start and W1
   (`pre_starts`); instances `byval_codec`, `pre5`, `start5`, twins `alias_twin`, `missing_twin` in
   `MojoProofTest/Precond.lean`. The same for a kernel `C = A Bᵀ` over row-major buffers, for
   every layout, element codec, sizes, row strides and tensors (`Mat.Pre`, `Mat.args`, `Mat.mem`,
   `Mat.pre_mem`); instance `preN`, twins `overlap_twin`, `absent_twin`. A store or a logged
   access at another block keeps `Mem.Buffer`, `Mem.Fits` and `Mem.Holds` (`Mem.Buffer.of_block`
   and its store forms); instance `store_x`.

## 4. The symbolic block checker and kernel theorems

The block checker (`MojoProof/Sym/Checker.lean`: `summarize`, `Summary`, `SState`, `covers`,
`coversTo`) summarizes each basic block as terms and checks a path of blocks once for every thread.
These documents prove that what it accepts holds of the semantics; the proofs are in
`MojoProof/Sym/Block.lean` and `MojoProof/Sym/Rel.lean` (the block relation, its lemmas and the
pointer facts' definitions) unless another file is named.

10. `phi.md`: `Block.sound_pathWith_ptrs` and `Block.sound_retWith`, soundness along a path whose
    edges may enter blocks with `phi`s, for every program and flag and every `alloca` flag
    (`Block.sound_retWith` takes it; `Block.sound_pathWith_ptrs` is the flag-off case of
    `Block.sound_pathAt_ptrs`), with `Ends.edge` and
    `Ends.edgeWith` (`MojoProof/Sym/Path.lean`; instance and twins `trip0_cell`, `trip0_twins` in
    `MojoProofTest/SymPhi.lean`, one program).
11. `edge.md`: `Block.sound_to`, one edge of a `br i1` into blocks with `phi`s, with
    `Block.sound_with` and `SState.exitTo_sound`, for every program; `coversPathWith false` takes
    `covers` or `coversTo` (`MojoProof/Sym/Checker.lean`) per block (`MojoProof/Sym/Block.lean`;
    instances and twins `edge_covers`, `edge_walk`, `edge_run`, `edge_twins` in
    `MojoProofTest/SymPhi.lean`, one program).
12. `back.md`: `Block.sound_retWith` and `Block.sound_back`, a `ret void` to a caller frame, for
    every program, path and caller, and `Block.sound_retWith` for every `alloca` and `contract`
    flag; with one frame it is the `.done` case (`MojoProof/Sym/Path.lean`; instance `edge_back` in
    `MojoProofTest/SymPhi.lean`, one program).
13. `loop.md`: `Block.sound_loop`, soundness of a loop for every trip count, by induction on it, for
    every program; the trip count is a premise, and nothing is said about termination.
    `Round.of_inv` and `Block.sound_loop_inv` give the premises of every round from an invariant.
    `Runs.of_chainWith` and `Runs.of_chainsWith` (with the `alloca` flag `Runs.of_chainsAt`) take a
    thread through loops in sequence, with loops nested in their rounds, to its end, for every
    program, `fmul contract` flag and chain the checker accepts (`coversChainWith`), trip counts and
    invariants; `Runs.of_loop` and `Runs.of_loops` are the one-loop corollaries, and
    `Runs.of_chainsDead` carries a postcondition that reads only the start memory's blocks. The
    facts at a loop's heads, for every program and loop, are in `MojoProof/Sym/LoopFacts.lean`
    (`LoopSeg.kept`, `LoopSeg.loadsFrom`, `LoopSeg.steps_k`) (`MojoProof/Sym/Loop.lean`; instances
    and twins in `MojoProofTest/SymLoop.lean` and `MojoProofTest/SymLoopAlloca.lean`, one function
    each).
14. `ptrs.md`: `Block.sound_ptrs`, `Block.sound_pathAt_ptrs` (with `Block.sound_pathWith_ptrs` its
    flag-off case) and `SState.run_ptrs`, the pointer
    facts (`Ptrs`, `PtrAt`) of every block and path the checker accepts, for every program;
    `Ptrs.loadsOk` and `Ptrs.storesOk` give `Valuation.LoadsOk` and `Valuation.StoresOk` from
    `Labels.MemNext`, `Valuation.pathMem_of_ptrs` and `Block.sound_pathMem` along a path, and
    `Labels.MemOk.steps` gives `MemNext` from `MemOk` along a thread's `Steps`
    (`MojoProof/Sym/Block.lean`, `MojoProof/Sym/PtrMem.lean`; instances `vadd21_ptrs`,
    `vadd21_memNext_twin`, `store_pathMem`, one block).
15. `contract.md`: `Block.soundC`, soundness of a block with `fmul contract`, whose product a later
    `fadd contract` may fuse, for every program, block, entry position and summary that `coversC`
    accepts: the block ends with the frame's products recorded (`EndsC`), and `Block.sound` is the
    case with `contract` off (`Ends.of_C`). Along an edge and at the end of a path:
    `Valuation.afterC`, `Valuation.intoC`, `Ends.edgeC` and `Block.sound_pathC`
    (`MojoProof/Sym/Block.lean`; instances and twins `latch_nodes`, `latch_covers`,
    `latch_refused`, `latch_twins`, `latch_prods`, `latch_edge`, `latch_afterC` in
    `MojoProofTest/SymContract.lean`, and `trip1_covers`, `trip1_latch`, `trip1_round` in
    `MojoProofTest/SymNaive.lean`, on the naive matmul kernel's latch, one program). A block with
    `fmul contract` inside a path or in a loop's round is not covered.
16. `kernel.md`: the kernel theorem from one covered path or sequence of loops per thread, for every
    program, kernel, launch, arguments, admission, caller's memory whose pointer bytes are known and
    observation that reads only the blocks: if the start succeeds on every admitted choice and
    oracle, and memory predicates indexed by the number of threads done are carried by each thread's
    `Ret` or `RetLs` to memories whose trace has no race, keeps `!invariant.load` and has an
    observation that meets `R` (`Kernel.sound_of_chains`, `Kernel.sound_of_paths`;
    `MojoProof/Sym/Kernel.lean`). Its forms (`Kernel.sound_cells`, `Kernel.sound_map2`,
    `Kernel.sound_mat` in `MojoProof/Sym/KernelMat.lean`) give `vector_addition` and
    `vector_multiply` at every address choice and oracle, valid one-dimensional launch and caller's
    memory of `Map2.Pre` with an alignment that 4 divides (`vadd.correct`, `vmul.correct`;
    `MojoProof/Kernels/Vadd.lean`, `MojoProof/Kernels/Vmul.lean`), and the naive matmul kernel at
    every row stride, oracle family, valid launch with side 1 in `z`, sizes below `2 ^ 31` and
    caller's memory of `Mat.Pre` (`NaiveFam.sound`, naive.md; at the corpus strides
    `NaiveKernel.correct`). `Kernel.sound_eval` gives it at one choice and oracle by evaluation;
    twins `out_twin`, `entry_twin`, `elem_twin` in `MojoProofTest/Kernel.lean`.
17. `obl.md`: `vector_addition` walks the path its index selects, for every valid launch,
    thread, count `n ≤ N` with `n < 2 ^ 31` and memory whose distinct buffers are aligned
    to a multiple of 4 and do not wrap (`vadd_walk` and its open-goal twin `vadd_walk_open`
    in `MojoProofTest/Obl.lean`, with `vadd_walk_launch` and `vadd_walk_launch_open` their
    corollaries for one-dimensional launches, by the tactic `mojo_obl` of
    `MojoProof/Sym/Obl.lean` with the lemmas of `MojoProof/Sym/OblLemmas.lean`).
18. `race.md`: `vector_addition`'s accesses are race-free by construction: the disjointness premises
    of the race-freedom results, for every launch and thread index `k`, on the access template of
    thread `k`'s active path (`vadd_apart`, `vadd_owned`, `vadd_stores`, `vadd_loads`, `vadd_hX`,
    `vadd_hL`, `vadd_hI`, by `mojo_race`; `MojoProof/Sym/Race.lean`; the `tid.x` twin in
    `MojoProofTest/Race.lean`). `vadd_owned` has no execution premise, no bound `k < n` and no
    one-dimensional hypothesis: that a run makes these accesses is not proved there. And
    `Grid.owned_sound`'s `hO` for every trace and launch whose accesses are owned and end by the
    extent, through the tiling `Tiling.clip` of the thread numbers (`Elem.Own.owned`, `vadd_hO` by
    `mojo_race`).
19. `gemv.md`: the two float32 gemv kernels in the block checker. Proved for every program: the
    lane number, the casts and same-width `bitcast`s, segments that end at a barrier, a warp
    shuffle or a lifetime marker (`summarizeTo`, `Seg.sound`, `summarizeLife`), a block's segments
    in a row and into a continuation (`Seg.through`, `Piece.throughTo`, `RunsVia.of_fires`), the
    vector and aggregate nodes, `getelementptr` with any number of indices, accesses of a global
    and a `load` after a `store` (`SNode.loadAfter`). The kernels:
    - gevm_kernel's `MojoProof.Core.Kernel.Sound` against `Spec.vecMat` and TorchLean's `.vecmat`
      (`kernel_sound`, `gevm_torchLean`, with `sound1024` and `torch1024` at one block,
      `N = K = 32`, `MojoProofTest/GevmSound.lean`), from its phases by warp
      (`MojoProofTest/GevmWarp0.lean`, `GevmWarp1.lean`);
    - gemv_kernel's thread and warp at every `M` and `K` below 2^31 with `M·K < 2^61`
      (`MojoProofTest/GemvThread.lean`, `GemvWarpRun.lean`), lane 0's word as row `r`'s `warpDot` up
      to NaNs (`MojoProofTest/GemvWarpWord.lean`), and `MojoProof.Core.Kernel.Sound` against
      `MojoProof.Core.Spec.matVec` and TorchLean's contraction (`kernel_sound_any`, `gemv_torchLean_any`,
      `MojoProofTest/GemvSound.lean`, `GemvTorch.lean`) at every valid launch with `y` and `z` sizes
      1 whose block's `x` size 32 divides and whose warps' rows cover the matrix's rows, every
      premise proved at one block of 64 threads, `M = 2`, `K = 4` (`sound64`, `torch64_any`); at 32 × 2
      threads, the first threads of both warps have row 0, and their two row-0 stores form a racy
      trace (`row_race`, a hand-built trace: no theorem says a run reaches both).

    What is left (launches with a `y` or `z` size above 1 among it) is in gemv.md.

## 5. Skeleton and payload

20. `payload.md`: T3, skeleton transfer, in parts.
    - T3a: a lockstep bisimulation carries runs, bad grids and `Grid.Sound`, for every relation
      (`Grid.Lockstep`, `Grid.payload_run`, `MojoProof/Sem/Lockstep.lean`; `eq_run`, twin
      `lockstep_twin`).
    - T3b: the skeleton relation (`Grid.SkelRel`, `MojoProof/Sem/Skeleton.lean`) is a lockstep
      bisimulation from every start whose program passes `Labels.Ok`, whose kernel is the module's
      function of its name, and whose reachable grids all meet `Labels.MemOk`, for contexts that
      differ only in their oracles (`Grid.skel_lockstep`, `MojoProof/Sem/SkelStep.lean`). So, at one
      address choice, one run from such a start to a done grid that is not bad, on a caller's memory
      naming only known numbers in its pointer bytes, makes the start on every memory related to it
      by `Mem.SkelEq`, at every oracle, `Grid.Sound` for the blocks with the trivial relation
      (`Grid.skel_run`, `Grid.skel_six`).
    - T3c on terms: the checks on a block summary (`MojoProof/Sym/Payload.lean`) give related values
      and memories along a path and after its return (`Block.sound_ret_rel`; `vadd21_cellOk` at
      `vector_addition`'s block `%21`).
    - T5's rows, one float operation at a time, with their premises (`MojoProof/Sem/FloatRel.lean`):
      `floatOp_finEq`, `rsqrt_close`, `contract_est`, `floatOp_nanEq` and the `maxnum` and `minnum`
      rows.

21. `skel-kernel.md`: `Grid.skel_six` at the level of `Kernel.Sound`, for every program, kernel,
    launch, arguments, labelling, payload blocks and set of address choices: one run per address
    choice in the set, on a first memory naming only known numbers in its pointer bytes, to a done
    grid that is not bad, with `Labels.Ok`, the kernel's lookup and `Labels.MemOk` at each start,
    gives `Kernel.Sound` on every memory related to the first by `Mem.SkelEq`, at every address
    choice in the set and every oracle, for the blocks and the trivial relation
    (`Kernel.skel_sound`); and the seventh field for an observation that reads only the blocks from
    one final grid per admitted pair (`Kernel.Sound.of_blocks`) (`MojoProof/Sem/SkelStep.lean`;
    instances `kernel_six_inst`, `kernel_sum_inst`, twin `kernel_six_twin` in
    `MojoProofTest/SkelKernel.lean`, one kernel; on `vector_addition` at one thread, with every
    premise by evaluation, `skel_vadd`, `out_vadd` and `elem_vadd` in
    `MojoProofTest/SkelVadd.lean`; at six threads (`L23`), with `Labels.MemOk` by
    `Labels.MemOk.of_threads` from each thread's run alone, `skel_vadd23` in
    `MojoProofTest/SkelVadd23.lean`).
    `vadd.correct` does not use them.
22. `dot.md`: the naive matmul kernel's contracted dot-product loop `dotLoop`, for every list of
    factor pairs and every oracle sequence (`MojoProof/Sem/Dot.lean`): without contraction, or with
    no `fadd` oracle number 2 modulo 3, its word is FloatLib's `Model.dotInOrder` up to NaN
    payloads, for every format (`dotLoop_nanEq`); with contraction and every oracle, a finite result
    is within `dotBound` of the exact sum, for every IEEE format (`dotLoop_error`); it is
    `MojoProof.Core.Approx` at `MojoProof.Core.dotGrade` for every format, length and input grade
    (`dotLoop_approx`), and lanes' loops added along a tree at `MojoProof.Core.laneGrade`
    (`treeDot_approx`, `MojoProof/Tile/MatVec.lean`). Against TorchLean, for every format and all
    sizes: the loop without contraction is TorchLean's `Tensor.matmul A B` entry up to NaN payloads,
    the exact sum is the entry over `ℝ`, and a finite contracted result is within `dotBound` of it
    (`matmul_cell_nanEq`, `matmul_cell_real`, `matmul_cell_error`; the matrix-vector product,
    `matVec_cell_error`; `MojoProof/Sem/Matmul.lean`). That the kernel's loop computes `dotLoop` of
    its loaded pairs is not proved.
23. `bfly.md`: the warp butterfly of the gemv kernels as a FloatLib reduction tree whose depth is
    the number of rounds, for every combining operation, offsets, values and lane (`eval_bflyTree`,
    `depth_bflyTree`); at any order of the offsets 1, 2, …, 2 ^ (k - 1) each lane below 2 ^ k is a
    leaf exactly once (`leaves_bfly`), so in every IEEE format a lane's finite sum is within
    FloatLib's tree bound (`bfly_add_error`; `MojoProof/Sem/Bfly.lean`). `warp-dot.md`: the warp's
    dot product `warpDot`, the butterfly over the 32 strided loops `dotLoop`, for every format,
    length, flag and oracle: in every IEEE format a finite result is within
    `MojoProof.Core.laneGrade`'s error of the exact sum and of TorchLean's real entries
    (`warpDot_error`, `warpDot_matVec`), and with the contraction off it is FloatLib's tree of
    in-order dot products up to NaNs (`warpDot_nanEq`); and gevm_kernel's transposition through
    shared memory (`racy_tpose`, `warpDot_tpose`) (`MojoProof/Sem/WarpDot.lean`,
    `MojoProof/Sem/Transpose.lean`). `float-reductions.md`: the float bounds in every IEEE format of
    reductions along any tree, block trees, mean and variance, softmax, log-sum-exp and
    `ex2.approx.ftz.f32` under its contract, and trees up to swapped children (`sum_error`,
    `block_error`, `var_error`, `softmax_error`, `ex2_error`, `eval_add_eq_iff`;
    `MojoProof/Float/Tree.lean`, `MojoProof/Float/Halve.lean`, `MojoProof/Float/Stats.lean`,
    `MojoProof/Float/ExpSum.lean`, `MojoProof/Float/Ex2.lean`, `MojoProof/Float/Canon.lean`,
    `MojoProof/Float/CanonIff.lean`, `MojoProof/Float/CardSums.lean`,
    `MojoProof/Float/CanonHalve.lean`). `float-welford.md`: Welford's merge along any tree
    (`welford_error`, `MojoProof/Float/Welford.lean`). `float-norm.md`: layer norm and RMS norm with
    `rsqrt.approx`'s contract (`lnorm_error`, `rmsnorm_error`, `MojoProof/Float/Norm.lean`). That a
    grid run of a kernel computes these is not proved.

## 6. Checking a run

24. `replay.md`: the trace-replay checker `Kernel.replay` and its soundness, for every program: a
    reported violation refutes `Grid.Sound` and `Kernel.Sound` (`Replay.found_bad`,
    `Kernel.replay_sound`, `Kernel.replay_unsafe`, `Kernel.replay_block`), and the fault side of
    `Grid.run_reach` (`Grid.run_ub`) (`MojoProof/Sem/Replay.lean`; instances in
    `MojoProofTest/Replay.lean` on `vector_addition` at one launch: a correct output, wrong outputs
    the checker must refuse, and a short output buffer).
25. `naive.md`: every in-bounds thread of the naive matmul kernel, at every row stride `sA`, `sB`,
    `sC` (`NaiveFam.prog sA sB sC`), oracle family, valid launch, sizes below `2 ^ 31` and within
    the strides, blocks and tensors, from the entry facts `Mat.Entry` and a memory of `Elem`, runs
    its loop to `ret` and stores the contracted dot loop of its row and column at its cell
    (`NaiveFam.runInF`, from `NaiveFam.runF` with the premises `head_inF`, `round_inF`,
    `exit_inF`, which read the registers the loop keeps from `NaiveFam.keptF`); every thread out
    of bounds stores nothing (`NaiveFam.outF`), so the kernel is sound at every row stride
    (`NaiveFam.sound`; `MojoProofTest/NaiveFamRun.lean`). At the corpus strides 768, 768 and
    50257 the run is `NaiveIn.runIn`, from the entry facts `NaiveSpec.At`
    (`MojoProofTest/NaiveIn.lean`, with `head_in`, `round_in` and `exit_in` the family's premises
    there). Its instance at an evaluated start is
    `NaiveStart.runs12` (one block of 2 × 2 threads, `m = 1`, `n = 2`, every `A`, `B`, `K ≤ 768`
    and oracle; `MojoProofTest/NaiveStart.lean`). Its start evaluates in the kernel with its
    check of the caller's memory in place, for every `K` (`NaiveStart.start12`). At `K = 768`,
    `NaiveKernel.sound12` is `correct` at that start; at every address choice and oracle some
    complete run exists, and its blocks meet `Elem.Out` (`NaiveStart.obs12`, by `Grid.Sound.result`;
    `obs12` is a run of the semantics on `mem12`, whose blocks 1 and 2 share bytes, so no run there
    passes the address check, and it credits nothing (docs/proofs/safe.md)), so
    `NaiveKernel.read12`'s cells of row 0 are those of a run that exists
    (`NaiveStart.cells12`).

## 7. Compile flags

26. `contract-off.md`: a program with contraction off runs as the program under a never-fusing
    oracle. For every program of the fragment `Program.fbinOracle`, kernel of `Func.fbinOracle`,
    program with its module's `contract` flags removed and its layout and intrinsics, launch,
    arguments, memory, admissibility, observation and relation: `Kernel.Sound` of the kernel gives
    `Kernel.Sound` of the kernel with its flags removed, for every oracle family whose rows
    `neverFuse (ω n)` are admitted (`Kernel.Sound.contractOff`, `MojoProof/Sem/ContractOff.lean`),
    with the converse at the never-fusing rows (`Kernel.Sound.contractOff_iff`,
    `Kernel.Obs.contractOff_iff`, `MojoProof/Sym/ContractOff.lean`). For the naive family at every
    row stride, oracle family, launch valid with `z` sides 1, sizes below `2 ^ 31`, tensors and
    memory of `Mat.Pre`, the flags-removed kernel is sound at the rows `neverFuse (ω k)`
    (`NaiveOff.soundF`), and for every `K ≤ min sA sB` each cell in bounds and in the window is
    `NaNEq` to TorchLean's `Tensor.matmul` of the first `K` columns, with no premise on the oracle,
    and within `dotBound` of the real product when finite (`NaiveOff.matmul_nanEqF`,
    `NaiveOff.matmul_errorF`); at the corpus kernel compiled with contraction off,
    `NaiveOff.correct` (`MojoProofTest/NaiveOff.lean`). At a family with a fusing row the converse
    fails (`ContractOff.twin`).

## 8. The layout library

27. `layout-laws.md`: a model of Mojo's layout library (shape, stride and coordinate trees with
    static and runtime leaves, `crd2idx`, `idx2crd`, `coalesce`, `composition`, `zipped_divide`,
    `blocked_product`, `upcast`, `Swizzle`, `BitLayout`, `TwoLevelLayout` and others), transcribed
    from modular/modular bbc13a71, and its laws for every layout meeting each premise
    (`Lay.call_scalar`, `Lay.cosize_eq`, `Lay.coalesce_call`, `rowMajor_inj`, `idx2crd_call`,
    `Lay.upcast_fuse`, `Swizzle.call_call`, `BitLayout.call_xor`, `Swizzle.twoLevel_call`,
    `Lay.compose_all` and others; `MojoProof/Core/Layout/`). Counterexamples by `decide` show the
    laws fail without their premises (`MojoProofTest/Core/LayoutLaws.lean`). Two tests, not proofs,
    check the model: against the compiler's folded values on 43 static cases
    (`MojoProofTest/LayoutConformance.lean`), and against a CPU run on 9 layouts with runtime
    leaves, which agrees on 8 (`MojoProofTest/LayoutRuntime.lean`). Neither covers bit layouts or
    two-level layouts.

## 9. Tensor cores and async copies

28. `tensor-core.md`: the fragment layouts of `mma` and `ldmatrix`, `mma` as a warp-collective
    step, exact and under an accumulation contract.
29. `async-copy.md`: `cp.async`, its commit and wait groups, and visibility after
    `wait_group 0`.

## 10. The tile layer

30. `tile.md`: tile programs, finite trees of loads, stores, choices, barriers and faults over cells
    of numbered buffers, with an interpreter that runs threads in order and logs every access
    (`MojoProof/Tile/`, not in the trusted base). Every kernel whose theorem has
    `Kernel.sound_map2`'s conclusion refines the element-wise program `map2` (`map2_refines`), at
    the tile oracle computed from the kernel's paths. The tile matrix product `dot` stores, at every
    placed cell, a word that meets TorchLean's `Tensor.matmul` of the first `K` columns (`dot_run`,
    `dot_meets`; every format, flag, size and placement), and every kernel sound for `Elem.Out` with
    `matBytes` refines it in every observation of a complete run (`mat_refines`; the naive matmul's
    family, `naive_tile`). With one column, these kernels' observed output words meet
    `MojoProof.Core.Spec.matVec MojoProof.Core.matVecGrade`'s rule (`mat_holds`,
    `MojoProof/Tile/MatVec.lean`), as do words NaN-equal to `groupDot` per row
    (`groupDot_rows_holds`); `groupDot` and `warpDot` per column meet `MojoProof.Core.Spec.vecMat`'s
    at `MojoProof.Core.vecMatLaneGrade` (`groupDot_cols_holds`, `warpDot_vecMat_holds`). Phases,
    shared memory and collectives are not covered.

## 11. The core

31. `core.md`: the definitions over every machine (`MojoProof/Core/`): the signature `Sig`, the trace
    events and the race check `racy` with `racy_iff`, `HB` with `hb_iff`, `Ordered` with
    `ordered_iff`, `kept` with `kept_iff`, the runs (`Step`, `Reach`, `Faults`, `Done`, `Bad`) and
    `Clean`; one test machine with `Clean` of a family of its programs at every size
    (`MojoProofTest/Core/`); `racy`, `hb` and `ordered` read one pass with a clock per position
    (`scan`, `testBit_clock`), which checks each access only against the earlier writes and, when it
    writes, the earlier other accesses (`Scan.writes`, `Scan.reads`), and `racy` is checked by
    `decide +kernel`, measured on the toy's traces, and by chunks the kernel checks
    (`racy_by_chunks`, from `scan_add`; `MojoProof/Core/Chunks.lean`) on the toy's ring at two sizes.
    On a machine that proves its placement injective (`Sig.placeInj`, a proof of the law
    `PlaceInj`), `racy` decides whether two accesses share a byte by their buffers and intervals of
    offsets (`Sig.share`, `Sig.share_iff`, `Access.meets_iff`). The trace of the launch of
    `vector_addition` through `sig`, which the kernel checks is the run's, is race free and keeps
    its frozen reads by `decide +kernel`, in one proof each (`MojoProofTest/RacySig.lean`:
    `vadd_sig_racy`, `vadd_sig_kept`; `MojoProofTest/RacySigRun.lean`: `trSig_run`,
    `vadd_run_racy`). The law classes other than `Levels` and `OneRun` are statements only
    (`laminar.md`, `theorem0.md`), and Theorem 0 (`Sound.of_one_run`, `MojoProof/Core/Sound.lean`), the
    case of `Sound.of_lift` at the states reachable from a good start, is proved for every machine
    with `OneRun`; `Sound.of_lift` is the case at the bytes of `Clean.of_lift`, the one-run argument
    for every observation of the states.
32. `laminar.md`: for every machine with `Levels`, happens-before on a laminar trace (only
    accesses, fences and rendezvous of whole level instances) is sharing an agent or a
    rendezvous between that holds an agent of each (`HB.laminar_iff`); for every machine, a
    separated use map that admits every access at its phase decides race freedom
    (`racy_eq_false_of_uses`); the toy machine has `Levels` at every launch and laminar runs.
33. `spec.md`: the spec layer (`MojoProof/Core/Spec/`): entry types, formats, grades, `Approx` with
    the range lemma `Approx.finite_of_le`, encodings with their word positions and NaN words
    (`MojoProof.Core.UpToNaN` of `MojoProof/Core/NaN.lean`), the float rules `bitwise`, `exact` and
    `graded`, `Spec` and `Meets`; the composition of two specs along a wiring (`Wiring`,
    `MeetsAt.comp` for graded rules, `MeetsAt.comp_exact` for `exact` rules given `Wiring.MidRep`,
    `MeetsAt.comp_graded_exact` through a modulus of continuity, `Meets.comp`;
    `MojoProof/Core/Spec/Comp.lean`, `MojoProof/Core/Spec/CompGraded.lean`, step 13), with
    compositions' outputs at the behaviors `ruleK` (`ruleK_bitwise`, `out_and_all`); decidable
    equality of words (`MojoProof/Core/Spec/DecEq.lean`, step 8); the specs `matVec`, `vecMat` and
    the sums, for every size; the grades `laneGrade`, `dotGrade`, `laneGradeIn`, `laneVecGrade`,
    `vecMatLaneGrade`, `matVecGrade` and `vecMatGrade`, with `laneVecGrade_holds` and
    `vecMatLaneGrade_holds` (words that decode to the exact product meet them at every encoding);
    which kernels meet `Spec.matVec`, and how a kernel's behaviors are read from its runs for
    `MeetsAt` (step 9); the magnitude condition (`nan_needs_mag`); the TorchLean importer
    (`import.md`).
34. `import.md`: spec importers (`MojoProof/Core/Spec/Import.lean`, `MojoProof.Core.Importer`, for every
    front end: the source's operations, sizes, tensors, meaning at the reals, proposed specs,
    readings and the equation `eq` on the spec's domain); the TorchLean instance for the
    matrix-vector and vector-matrix products (`MojoProof/Import/TorchLean.lean`,
    `MojoProof.Import.torchLean`, with `matVec_eq` and `vecMat_eq` at every shape, and its
    reading as `matVecPairs`' in every format, `readIn_map`, `readOut_map`, a graded rule's words
    as within its grade of the importer's denotation, `MojoProof.Core.Importer.Graded`,
    `graded_of_holds`), tested at 2 × 3,
    3 × 5 and 2 × 2 with a transposed-reading mutant for each; the `import_spec` command
    that declares it (`MojoProof/Import/Command.lean`, with `import_fact`), tested in
    `MojoProofTest/ImportSpec.lean` at sizes 2 and 5 with the open goal and a mutant pinned, and at
    a spec with a domain in `MojoProofTest/ImportDom.lean` (a bridge at `Fin n` accepted for
    `Sp.Out n`, one at `Fin (0 + n)` refused).
35. `mixed-radix.md`: mixed-radix indices at symbolic sizes (`MojoProof/Core/MixedRadix.lean`):
    `SizeExpr`, `MixedRadix` and `MojoProof.Core.WordFit`; `lt_prod` and `fits` for every size
    assignment, radix list and width, `eq_iff_digits` at two size assignments whose radices have the
    same values, and `val_append`; gemv's and the naive matmul's indices as tests
    (`MojoProofTest/Core/MixedRadix.lean`). Footprints at symbolic sizes in
    `MojoProof/Core/View.lean` (proved): `View`, `View.WF` at one size assignment and launch,
    `View.tiling` (the owners' tiles lie in the view's bytes and are pairwise disjoint, for every
    machine whose placement is injective) and `View.tilingAt` at a key stride, coverage
    (`View.cover_iff`, `View.cover_iffAt`), coarsening (`View.coarsen_tile`, `View.coarsenAt`) and
    guarded tiles (`View.guardAt`) with layer norm at every row length (`ln_guard_*`,
    [layernorm.md](layernorm.md)); gemv's warp view and the naive matmul's thread view at
    MojoProof's `sig`, with their tilings and coverage at every admissible assignment and launch
    (`MojoProofTest/Core/View.lean`), as MojoProof's `Tiling`
    (`MojoProofTest/Core/ViewTiling.lean`), and, under `View.key_fits` at 32-bit words, the kernels'
    index words (`MojoProofTest/Core/ViewWords.lean`). The layout algebra is in
    `MojoProof/Core/Layout/`.

## 12. Theorem 0 at the grid

36. `theorem0.md`: what MojoProof proves so that the core's `Sound.of_one_run` gives
    `Grid.start_sound` at MojoProof's signature, for every program and launch: the five fields of
    `OneRun` at the grid from the start (`Grid.start_oneRun`), the number of threads and `Done`
    (`Grid.start_reach_size`, `Grid.done_iff`), the pending accesses by their threads in their
    blocks (`Grid.start_reach_pending`), observations of the blocks (`Mem.obs_blocks`) and the
    core's `RaceEnabled` at `sig` in the grid's terms (`Grid.raceEnabled_iff`,
    `Access.overlaps_iff_bytes`); the core's `Confluent.transfer`, for every surjection that maps
    the steps, the equivalence and the bad set (`MojoProof/Core/Transfer.lean`). MojoProof's signature
    `sig` (`MojoProof/Sem/SigDef.lean`, its lemmas in `MojoProof/Sem/Sig.lean`), the transport
    lemmas `sig_step_iff`, `sig_reach_iff` (`MojoProof/Sem/Spec.lean`), `sig_cta` and `sig_obs`, the
    core's `racy` at `sig` by positions and by phases on shaped traces by the launch's threads
    (`racy_sig_rev`, `racy_iff`, `MojoProof/Sem/RaceSig.lean`), the core's `kept` at `sig` as no
    access that writes for the core overlapping a frozen read (`kept_sig_iff`), the instance `OneRun
    sig`, and `Grid.start_sound`'s
    exact statement, at `m.BytesIn m.Known`, from Theorem 0 (`MojoProofTest/Theorem0.lean`:
    `sound_sig`, through the conversion `Grid.Sound.of_sig` and `Kernel.Sound.of_sig` of
    `MojoProof/Sym/SigKernel.lean`, with `applies_one` and `applies_six` at two memories that are
    not closed); `Clean.of_lift`, the one-run argument along a projection with no good start for every
    observation of the states, with its cases `Sound.of_lift` (the bytes) and
    `Grid.sound_of_one_run` (the grid's memory at `sig`, through `Grid.Sound.of_clean`); and
    `Grid.sound_commuting` and its case `Grid.sound_returning`, at one thread on `Launch.one` (`MojoProofTest/Close.lean`,
    `sound_one_ret`).
37. `sig.md`: MojoProof's machine as a machine of the core, for every program and launch: what fills
    each of the 84 fields of `Sig`, which theorem uses it, and where MojoProof falls short; the simp
    lemmas, a step appending its pending events (`sig_advance_logs`, `sig_fire_logs`) and `Levels
    sig`; the core's `racy`, `kept`, faults, `Done` and `Bad` at `sig` in place of MojoProof's own,
    with their premises (`racy_iff`, `kept_sig_iff`, `Grid.faults_iff`, `Grid.done_iff`,
    `Grid.raceEnabled_iff`), and the one-run argument written once (`Clean.of_lift`,
    `MojoProof/Core/Sound.lean`), with `Sound.of_lift` and `Grid.sound_of_one_run` its cases.
38. `canon.md`: the canonical run at one level and at the phase level, for every program, launch and
    contexts: warps in turn, each warp's lanes in turn to their next shuffle, which `Grid.fire`
    fires once the last lane waits, until the lanes end (`WarpRun`, `CanonRun`); its run to a done
    grid and soundness through `Grid.start_sound` (`CanonRun.grid`, `CanonRun.done`,
    `CanonRun.start_sound`), the run from per-lane predicates (`WarpRun.of_inv`, `CanonRun.of_inv`)
    and from the lanes' waits (`WarpRun.of_waits`), and `warp_route`'s lane and shuffle steps
    (`RunsVia.of_runs`, `RunsVia.of_blocks`, `MojoProof/Sym/WarpRoute.lean`); the phase level
    (`PhaseRun`, `BlockRun`, `CanonWait`, `WarpWait`, `BlockBar`): blocks in turn, a block's phases,
    its warps in turn to the barrier, with `PhaseRun.done`, `start_done` and `start_sound`; and the
    kernel theorem from each block's phases between its barriers (`Kernel.run_of_phases`,
    `Kernel.sound_of_phases`; `Kernel.sound_of_warps` its case with no barrier). The instances are
    at hand-built kernels, gemv_kernel's warps at five launches and gevm_kernel's warps, blocks and
    grid.
39. `layernorm.md`: layer norm's last loop at every block size `B` of its corpus family (the files'
    `%469` to `%534`, the family `lnFam` of the bs128 program at `B`), run by the symbolic layer
    for one thread at every row length, context and memory with the four row buffers, under
    `0 < B`, `B ≤ 2 ^ 32` and the covers `LnCovers B`: the pointers past the row (`ln_gep_row`,
    `ln_gep_past`), one round per guard value (`round_trueB`, `round_falseB`), and the run
    (`run_fromB`, `runB`, `run_entryB`; at 128 `run_from`, `run`, `run_entry`) with its two
    conclusions, the trace's order and number of accesses (`LnTrace`, `lnAcc_writes`) and the final
    blocks with the floats stored (`LnOut` at `LnBytes`, `lnVal`, `lnVal_cases`, `lnVal_finite`,
    `lnVal_error`, `LnOut.read`); the instance at a built memory (`run_mem`, `run_floats`,
    `run_300`, `float_43`, `run_lnorm`, `run_torch`, `torch_iota`, `lnVal_two`, `log_blind`,
    `short`), the instances at 64, 256 and 1024 (MojoProofTest/LnFamily.lean) and what is not
    proved (the mean and inverse deviation, the files' own functions at 64, 256 and 1024, the whole
    launch).
40. `elementwise.md`: the three elementwise kernels at every float format: the retyping of a
    program at a format (`Program.retype`, `Func.retype`, `Paths.retype`,
    `MojoProof/Sym/Formats.lean`), the start for every kernel with `vector_addition`'s layout and
    parameters (`vadd.startsOf`), the kernel theorem at every format for every kernel with that
    layout and those parameters (`vadd.sound_retype`) and the tactic `mojo_map2_step`, and
    `vadd.family`, `vmul.family`, `vsub.family` for every `FloatTy`
    (`MojoProof/Kernels/Formats.lean`); the equations at `.float` and at the f16 and bf16 files,
    and the kernel theorems at those files, in `MojoProofTest/Formats.lean`.
41. `safe.md`: the spec-free kernel theorem `Kernel.Safe` (`Kernel.Sound` at the relation that
    holds of every output; `MojoProof/Kernels/Safe.lean`) for every program, kernel, launch,
    arguments, memory, admission and observation, and `Kernel.Safe.of_sound` from every kernel
    theorem; its instance at `vector_addition` (`MojoProofTest/SafeVadd.lean` `vadd_safe`,
    `vadd_safe23`, `vadd_safe_obs23`); the kinds table roadmap/llvm-ir/kinds.tsv (keyed by theorem,
    program and entry, with a witness; `correct` only when the relation determines the kernel's
    declared output tensor at every active element, and credited only with a witness); and the sweep of
    Modular's GPU tests (scripts/safe_sweep.py, scripts/SafeSweep.lean, roadmap/kernels/sweep.tsv,
    tests/sweep/); the spec-free mode (`MojoProof/Kernels/SafeCmd.lean`: `Kernel.safe_of_admits`
    for every program, kernel and list of paths that `coversEntry` accepts, at the admission
    `Kernel.Admits` decided by evaluation, and the command `mojo_safe`), which proves the two
    `bitonic_global_step` kernels (`MojoProofTest/SweepSafe.lean`); the mode by walks for loops
    (`Kernel.safe_of_walks`, `mojo_safe … walk F`), which proves the naive matmul kernel
    (`naiveT.safe`, every launch of its admission; `naiveW.obs` at one launch with the address
    check, MojoProofTest/NaiveWalk.lean; `naiveW2.obs`, the same at six threads in bounds on
    inputs of 1,536 and 2,304 cells, MojoProofTest/NaiveWalk2.lean; `naive_sep`,
    MojoProofTest/NaiveWalkSep.lean); and the sweep's third and fourth rounds (the walk mode; the
    order by the call graph and the lifetime markers).
42. `torchlean.md`: TorchLean's staged matrix product (`Staged.source` at
    `Problem.batched 1 64 2 64 false true`) as clang 15.0.7's LLVM IR, at the importer. Nothing
    about the kernel is proved: the importer's first refusal of the file is pinned
    (`MojoProofTest/TorchLeanStaged.lean`), and the plan to `Kernel.Sound` against TorchLean's
    `Program.runBlock` is written out.
43. `dag.md`: the blocks of 1024 (vadd_b1024.ll: 2^24 paths, 49 blocks, 72 edges) by blocks, with
    layers 1 and 2 for every function that passes the order check (`Func.forwardBy`, so no loop):
    a run of one frame takes each block at most once (`FrameSteps.nodup`), keeps a register that
    `Func.ssa` lets it define once, defined before the run's start (`FrameSteps.regs_def`), and,
    after its first block, enters a block that does not define its one predecessor's branch
    register with that register picking it (`FrameSteps.guard`). At vadd_b1024.ll each guarded block
    a run enters is entered with its offset `ctaid.x * 2^10 + tid.x % 128 + 128 j` below the
    argument `n < 2^31` at launches of at most `2^21` blocks (`vadd1024_guard_grid`), and each of
    the 24 access blocks ends along every such run to its entry given, as premises, its pointer
    argument the start of a buffer at the run's first memory of
    at least `4 n` bytes, 4 dividing its alignment, its end within `2^64`, and data bytes at the
    run's last or first memory (`vadd1024_run_ends`, `vadd1024_run_data`) for loads, and at the
    store the output writable and stored or joins' words or inputs' data (`vadd1024_run_phi`, `vadd1024_run_word`). Nothing about the kernel's safety is proved.

## Not proved

- T4, the output term of a whole kernel from its block summaries, has no Lean statement;
  `payload.md` fixes only its invariants.
- T3c is proved on terms only; its statement on the grid is not.
- The load and store premises of T3c on terms are not derived from `Labels.MemOk` and the grid.
- `Labels.MemOk`, the memory premise of T3b and of `Grid.skel_run` and `Grid.skel_six`, is not
  derived from the block checker's access terms. Evaluation closes it at one thread; at
  `vector_addition`'s six threads (`L23`) the thread-modular `Labels.MemOk.of_threads` closes it
  from each thread's run alone (`memOk23`), and other launches have no instance; `skel-kernel.md`
  gives the counts that rule out evaluating it on the whole grid.
- The error relation along terms is not proved; T5's rows are proved one operation at a time.
- T5's statement for every term, `SVal.eval_respects`, is not stated in Lean.
