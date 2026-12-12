# Blocks of 1024: reading a kernel by its blocks

Lean: `MojoProof/Sym/Dag.lean`, `MojoProof/Sym/DagRun.lean`. Tests: `MojoProofTest/Dag.lean`.

**Scope.** Neither the safety nor the output of a kernel of blocks of 1024 is proved. Of
vadd_b1024.ll's kernel the control-flow facts (`vadd1024_steps`, `MojoProofTest/Dag.lean:123`), the
register invariant (`vadd1024_regs`, :136), the guard at each access block's entry with the run
to it (`vadd1024_guard`, :185; `vadd1024_guard_icmp`, :236) and the first guard as the launch's
comparison (`vadd1024_guard_launch`, :348) are. This page measures why the
footprint route of `vadd128_foot` (triton.md) does not reach them, compares two routes, chooses
one, states the layers proved and plans the last.

## The measurement

Each predicated call (T25) becomes a `br i1` on its predicate around one access: the expansion
keeps the function's blocks and adds two per call (`Func.expandAsm`,
MojoProof/LLVM/Expand.lean:200), so these files' kernels, one block with `n` calls, have `2n + 1`
blocks and `2^n` paths. A decided path is one on which a `br i1` on a register the
path already branched on goes the way it went (`MojoProofTest.Dag.decided`).

| file | calls | blocks | edges | paths (blocks) | decided paths (blocks) | `i1` registers |
|---|---|---|---|---|---|---|
| vadd_b128.ll | 3 | 7 | 9 | 8 (44) | 2 (11) | 1 |
| vadd_b1024.ll | 24 | 49 | 72 | 16,777,216 (620,756,992) | 256 (9,472) | 8 |
| vadd_b1024_d16.ll | 6 | 13 | 18 | 64 (640) | 4 (40) | 2 |

At vadd_b1024.ll the 24 calls test 8 registers, `%20` to `%27` (lines 20-27, `icmp slt i32 %11,
%3` to `icmp slt i32 %19, %3`), each three times: element `i`'s `%(20+i)` by the loads of `x` and
`y` and the store at lines `44+2i`, `68+2i` and `101+2i`; vadd_b1024_d16.ll's 6 test `%14` and
`%15`, vadd_b128.ll's 3 test `%12`, each three times.

The loads' joins of vadd_b1024_d16.ll (`asm.0.join` to `asm.3.join`, results `%20`, `%29`, `%40`,
`%49`) are `phi { i32, i32, i32, i32 } [ zeroinitializer, … ]`, the zero on the bypass edge and
the loaded register on the load's edge (MojoProof/LLVM/Expand.lean:172). The block checker has no
aggregate constant (`SState.op`, MojoProof/Sym/Checker.lean:174), so the checker cannot build the
obligations of the bypass edge into each join (`SState.phiConds`, Checker.lean:657, is `none`) and
no list of paths covers the kernel, in either route. The load's edge has them, and the path checker
takes a block's exit to that edge alone (`SState.exitTo`, `coversPathAt`,
MojoProof/Sym/Path.lean:417).
vadd_b1024.ll's joins are of one `i32` each.

## Two routes

**(a) Decide a branch on a register already tested.** On a run that takes each block at most
once (`FrameSteps.nodup`, at a function the order check accepts), a register defined once, by a
statement other than a `phi`, is set at most once, so two branches on it after its definition go
the same way. A run (`FrameSteps`) need not start at the entry: a branch before the definition
runs may read another value (`FrameSteps.regs_def` asks that the definition ran, `i < f.pc`). In
a loop the same definition runs again and may branch the other way (the counted loop of
`MojoProofTest/Dag.lean:504`). A tree check that reads only the side taken leaves
the decided paths, `2^r` for `r` registers. It feeds
`Kernel.safe_of_edges` (MojoProof/Kernels/FootStep.lean:295) only after a change to an existing
declaration:
`pathTreeN_sound` (MojoProof/Sym/PathTree.lean:204) needs both sides of every `cond`, so
`Kernel.treeOk` (MojoProof/Kernels/FootSafe.lean:37) needs a third disjunct, or
`Kernel.safe_of_tree`'s `ht` (FootSafe.lean:133) becomes the conclusion of `Kernel.treeOk_sound`
(FootSafe.lean:88).

**(b) Read the kernel by its blocks.** Two checks per function, proved for every function: the
order check (every edge goes to a later block) and the single-definition check. Later layers:
(1) the register invariant, every register a taken block defined holds its one definition's
value; (2) the footprint by blocks, one summary per block, an access block's guard read from its
one predecessor's branch; (3) safety by `Kernel.Foot.safe_of_step`
(MojoProof/Kernels/FootInv.lean:982) over every path at once (below).

**The choice: (b).** One summary per block and one check per edge (49 and 72 at vadd_b1024.ll),
a number of checks linear in the file, while (a)'s count doubles with each register a thread
tests. The time is not linear: `Func.pos` scans
the blocks for each rank, so `Func.forward` is quadratic in them. Nor is (b) free of paths yet:
`Kernel.Foot.safe_of_step` takes `paths` in its coverage, tree, `alloca` and step premises
(FootInv.lean:982-990), so layer 3 needs a statement over blocks. (a) changes an existing
declaration before it feeds any theorem; (b)'s layers 1 and 2 need none, and layer 3's `ht`
(`Kernel.treeOk`) may need (a)'s change.

## The first layer

MojoProof/Sym/Dag.lean, namespace `MojoProof.LLVM` (`fn : Func`, `rk : Nat → Nat`):

- :41 `Func.succs fn u`: the destinations (`Term.dests`) of the first block labelled `u`, the
  one `step` finds (`[]` when none is); :46 `Func.Edge fn u v := v ∈ fn.succs u`; :66
  `Func.mem_succs`: an edge is a block's branch.
- :50 `Func.forwardBy fn rk`: `rk b.label < rk d` for every block `b` and destination `d`; :62
  `Func.forward fn := fn.forwardBy fn.pos`, a label's rank its first block's position (:55;
  `fn.blocks.size` when no block has it).
- :130 `Func.ssa fn`: the parameters' names and the statements' results (`Func.results`, :125)
  are distinct; :168 `Func.definesAt fn u r`: the first block labelled `u` defines `r`.
- At `fn.forwardBy rk = true`, an edge raises the rank (:79 `Func.lt_of_edge`), so does a chain
  of edges (:87 `Func.lt_of_transGen`), so no cycle (:95 `Func.not_transGen_self`), and along a
  list that follows edges (`List.IsChain fn.Edge`) the ranks increase (:102
  `Func.pairwise_of_isChain`) and no label repeats (:116 `Func.nodup_of_isChain`).
- At `fn.ssa = true`, no result is a parameter (:135 `Func.not_param_of_ssa`), a block defines
  each register once (:141 `Func.nodup_results`), and one block (:147 `Func.eq_of_results`) and
  one label (:173 `Func.eq_of_definesAt`) define it; with the order check, at most one label of
  a list that follows edges defines `r` (:193 `Func.definesAt_le_one`).

MojoProof/Sym/DagRun.lean, namespace `MojoProof.Sym`: a step that keeps the frames below the top
takes an edge or runs a statement of its block (:48 `step_edge`), so the blocks `w` of a
run of one frame (`FrameSteps c t m w t' m'`, MojoProof/Sym/TraceRun.lean:115: no call, no
return) follow edges (:100 `FrameSteps.isChain`), each once at a function the order check
accepts (:147 `FrameSteps.nodup`).

## Layers 1 and 2

MojoProof/Sym/DagRun.lean. A statement sets its result alone (:184 `exec_regs`) and
entering a block the results of its `phi`s alone (:196 `enter_regs`,
:157 `Func.definesAt_eq`), so a run keeps each register it does not define
(:323 `FrameSteps.regs_keep`). Layer 1, :412 `FrameSteps.regs_def`: at a function
both checks accept, a register that a statement of the run's first block which ran defines holds
its value to the run's end.

Layer 2: a run splits at each edge it takes (:459 `FrameSteps.leave`) and enters each later
block after its `phi`s (:521 `FrameSteps.entered`), where `Block.sound_ptrs`
(MojoProof/Sym/Block.lean:1666) starts a summary; a `br i1` on a register enters the side its
bit 0 picks and keeps the register if that block does not define it (:597 `step_condBr`), so a
block whose one predecessor so branches on a register the block does not define, taken after the
run's first block, is entered with a word there whose bit 0 picks the block (:715
`FrameSteps.guard`), the starting frame's word if an earlier statement of its block defined it
(:752 `FrameSteps.guard_def`), and from a frame at or before the defining statement, in its
block, the word its `exec` gave at a frame holding the starting frame's value at each register
no statement of the block before the definition has as its result (:808 `FrameSteps.guard_exec`,
by :543 `FrameSteps.exec_at`), at an `icmp` its operands' comparison (:220 `exec_icmp_res`); and
a check of each block from its `phiCount` and of each edge (the exit enters after the
destination's `phi`s) makes every list of labels along edges, from its first block's `phiCount`,
a path `coversPathAt` (MojoProof/Sym/Path.lean:417) accepts (:646 `coversPathAt_blocks`; a
run's blocks, :673 `FrameSteps.coversPath`).

`Block.sound_ptrs`' `hds` asks each condition of the block's list at its entry valuation; the list
starts with the summary's obligations (`coversAt`): `Cond.ok` of a node that may fault or of a `phi`
operand of the exit's edge, `Cond.mem` of the block's effects, `Cond.bool` of a `br i1`'s condition.

## Layer 3, planned

`Kernel.Foot.safe_of_step` (MojoProof/Kernels/FootInv.lean:982) at `paths` the edge chains from
the entry block to a `ret` (a new `Func.chains`, finite under the order check, never computed),
each label `u` with its conditions `ds u` and summary `S u`. The planned
`Kernel.Foot.safe_of_blocks` concludes `Kernel.Safe` from `Kernel.Foot.Pre`, the start at every
admitted choice, `Kernel.Foot.Excl`, the step premise at the chains and five checks of the
function: the order check, each block's `coversAt` from its `phiCount`, each edge's exit entering
after its destination's `phi`s, no `phi` in the entry block and no summary that allocates.

`safe_of_step`'s `hc` follows from `coversPathAt_blocks`, `hn` (`noAlloca`) from the last check,
and `ht` (`Kernel.treeOk`) from a theorem that the chains hold both sides of each branch
(`pathTreeN_sound`'s premise). `hstep` is `Kernel.Foot.step_of_foot`
(MojoProof/Kernels/FootStep.lean:216) at the chains, with `hF` a reader of the summaries' effects
(`Kernel.footOf` reads each of the 2^24 paths) and `hG` (`PathGuard` along each chain) from
`FrameSteps.guard_exec` and the access blocks' `hds`, `PathGuard`'s valuations, composed along the
summaries (`Valuation.intoWith`), being the run's frames by `Ends` along the run. Not proved:
that reader, the tree theorem, that composition.

## Instances

MojoProofTest/Dag.lean: the table's counts (`#guard`); both checks pass at the three files; at
vadd_b1024.ll `vadd1024_forward` and `vadd1024_ssa` (`decide +kernel`), `vadd1024_nodup`,
`vadd1024_once` and `vadd1024_steps`: a run of one frame of its kernel takes each block at most once
and at most one of those blocks defines a given register; `vadd1024_regs`: such a register, the
conditions `%20` to `%27` (statements 13 to 20 of the entry block, each tested three times,
`#guard`) among them, keeps its value; `vadd1024_guard`: at each of the 24 blocks of its predicated
loads and stores (`#guard` counts them) that such a run enters after its first block, a run reaches
it after its `phi`s, its predecessor's branch register holding the starting frame's word, bit 0 set,
and from a frame before the condition (the entry's) the `icmp`'s comparison when it runs
(`vadd1024_guard_icmp`); at the first condition `%20`, from the kernel's entry at a valid
launch's environment `L.env k` with `ctaid.x < 2^21`, that comparison is `icmp slt` of the word of
`ctaid.x * 2^10 + tid.x % 128` and the entry frame's `%3` (`vadd1024_guard_launch`; its branch
premises hold at three blocks, `#guard`); there `hds` asks a load's node and run or a store's run
(`#guard`), which hold when the access is in bounds (from the guard, the address register and the
launch's buffers: layer 3). `blocksOk`: the block and edge checks of layer 2 pass at vadd_b128.ll
and vadd_b1024.ll and fail at vadd_b1024_d16.ll. The order check fails on a counted loop and on a
function without a cycle listed out of order (which passes `Func.forwardBy` at another rank); the
single-definition check fails on vadd_b128.ll's kernel with a result defined twice and with a
result that is a parameter.

## Not proved

- The `icmp`'s operands as the launch's values at `%21` to `%27`, at `%20` for `ctaid.x` from
  `2^21` (the `shl` wraps), and `%3` as the launch's argument `n`; `hds` at an access block, the
  footprint read off the summaries and layer 3.
- The joins of vadd_b1024_d16.ll, in either route.
- Runs across a call, a `ret` or a collective's wait.
- `Func.ssa` reads no label and no `phi` operand; `Func.forward` accepts a branch to a label no
  block has (rank `fn.blocks.size`), where `step` faults.
