# Blocks of 1024: reading a kernel by its blocks

Lean: `MojoProof/Sym/Dag.lean`, `MojoProof/Sym/DagRun.lean`.
Tests: `MojoProofTest/Dag.lean`, `MojoProofTest/DagWitness.lean`, `MojoProofTest/DagAccess.lean`.

**Scope.** Neither the safety nor the output of a kernel of blocks of 1024 is proved. Of
vadd_b1024.ll's kernel, by one kernel's guard proof (its positions, registers and cases are
vadd_b1024.ll's; the word lemmas any width's): the control-flow facts and the register invariant
(`MojoProofTest/Dag.lean:128`, :141), each guard as the launch's comparison with the run to it
(:190, :242, :595), each guarded block that a run enters entered with its offset below `n < 2^31`
at every launch of at most `2^21` blocks (`vadd1024_guard_grid`, :865), their words to a run's end
(:1151), and the 24 access blocks' ends at `accSum?`'s summaries along every such run to the
block's entry (`MojoProofTest/DagAccess.lean:596`, :604) given argument `s` the start of a
buffer (`args[s]? = some (.ptr ⟨cb, 0⟩)`, :601) at its first memory of at least `4 n` bytes,
4 dividing its alignment, its end within `2^64`, and data bytes at its first or last memory
(a load; :758) or, at the store, the output writable and the stored or joins' words (:1281).
This page says why `vadd128_foot`'s route (triton.md) misses them, chooses between two routes,
states the layers proved and plans the last.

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
`MojoProofTest/Dag.lean:1211`). A tree check that reads only the side taken leaves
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
(FootInv.lean:982-990), so layer 3 needs a statement over blocks, and its `ht`
(`Kernel.treeOk`) may need (a)'s change.

## The first layer

MojoProof/Sym/Dag.lean, namespace `MojoProof.LLVM` (`fn : Func`, `rk : Nat → Nat`):

- :46 `Func.succs fn u`: the destinations (`Term.dests`) of the first block labelled `u`, the
  one `step` finds (`[]` when none is); :51 `Func.Edge fn u v := v ∈ fn.succs u`; :71
  `Func.mem_succs`: an edge is a block's branch.
- :55 `Func.forwardBy fn rk`: `rk b.label < rk d` for every block `b` and destination `d`; :67
  `Func.forward fn := fn.forwardBy fn.pos`, a label's rank its first block's position (:60;
  `fn.blocks.size` when no block has it).
- :174 `Func.ssa fn`: the parameters' names and the statements' results (`Func.results`, :169)
  are distinct; :212 `Func.definesAt fn u r`: the first block labelled `u` defines `r`.
- At `fn.forwardBy rk = true`, an edge raises the rank (:84 `Func.lt_of_edge`), so does a chain
  of edges (:92 `Func.lt_of_transGen`), so no cycle (:100 `Func.not_transGen_self`), and along a
  list that follows edges (`List.IsChain fn.Edge`) the ranks increase (:107
  `Func.pairwise_of_isChain`) and no label repeats (:121 `Func.nodup_of_isChain`).
- At `fn.ssa = true`, no result is a parameter (:179 `Func.not_param_of_ssa`), a block defines
  each register once (:185 `Func.nodup_results`), and one block (:191 `Func.eq_of_results`) and
  one label (:217 `Func.eq_of_definesAt`) define it; with the order check, at most one label of
  a list that follows edges defines `r` (:237 `Func.definesAt_le_one`).

MojoProof/Sym/DagRun.lean, namespace `MojoProof.Sym`: a step that keeps the frames below the top
takes an edge or runs a statement of its block (:56 `step_edge`), so the blocks `w` of a
run of one frame (`FrameSteps c t m w t' m'`, MojoProof/Sym/TraceRun.lean:115: no call, no
return) follow edges (:108 `FrameSteps.isChain`), each once at a function the order check
accepts (:155 `FrameSteps.nodup`).

## Layers 1 and 2

MojoProof/Sym/DagRun.lean. A statement sets its result alone (:192 `exec_regs`) and
entering a block the results of its `phi`s alone (:204 `enter_regs`,
:165 `Func.definesAt_eq`), so a run keeps each register it does not define
(:331 `FrameSteps.regs_keep`). Layer 1, :420 `FrameSteps.regs_def`: at a function
both checks accept, a register that a statement of the run's first block which ran defines holds
its value to the run's end.

Layer 2: a run splits at each edge it takes (:467 `FrameSteps.leave`; at a cut, :550
`FrameSteps.cut`) and enters each later block after its `phi`s (:529 `FrameSteps.entered`),
where `Block.sound_ptrs`
(MojoProof/Sym/Block.lean:1666) starts a summary; a `br i1` on a register enters the side its
bit 0 picks and keeps the register if that block does not define it (:661 `step_condBr`), so a
block whose one predecessor so branches on a register the block does not define, taken after the
run's first block, is entered with a word there whose bit 0 picks the block (:779
`FrameSteps.guard`), the starting frame's word if an earlier statement of its block defined it
(:816 `FrameSteps.guard_def`), and from a frame at or before the defining statement, in its
block, the word its `exec` gave at a frame holding the starting frame's value at each register
no statement of the block before the definition has as its result (:872 `FrameSteps.guard_exec`,
by :607 `FrameSteps.exec_at`), at an `icmp` its operands' comparison (:228 `exec_icmp_res`); and
a check of each block from its `phiCount` and of each edge (the exit enters after the
destination's `phi`s) makes every list of labels along edges, from its first block's `phiCount`,
a path `coversPathAt` (MojoProof/Sym/Path.lean:417) accepts (:710 `coversPathAt_blocks`; a
run's blocks, :737 `FrameSteps.coversPath`). Three facts of words, for every width, read the
guards: `or` of the word of `c * 2^K + t` (`t < 2^k`) with that of a multiple of `2^k` below
`2^K` is the word of their sum (:911 `intBin_or_low`), so is `or` with the ones from bit `k` to
`K - 1` of the word of `c * 2^K + t` (`t < 2^K`) at `t % 2^k` (:950 `intBin_or_ones`), and
`icmp slt` of the words of two numbers below `2^(w-1)` giving bit 0 set orders the numbers
(:991 `icmpV_slt_lt`).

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
conditions `%20` to `%27` (statements 13 to 20 of the entry block,
`#guard`) among them, keeps its value; `vadd1024_guard`: at each of the 24 blocks of its predicated
loads and stores (`#guard` counts them) that such a run enters after its first block, a run reaches
it after its `phi`s with its predecessor's branch register holding a word with bit 0 set: the
starting frame's word when the run starts after the condition's statement, else the word the `icmp`
sets when it runs (`vadd1024_guard_icmp`); at each condition `%(20 + j)`, from the kernel's entry at
a valid launch's environment `L.env k` with `ctaid.x < 2^21`, that word is `icmp slt` of the word of
the offset `ctaid.x * 2^10 + tid.x % 128 + 128 j` and the entry frame's `%3` (`vadd1024_guard_at`,
at `j = 0` `vadd1024_guard_launch`; its branch premises hold at 24 blocks, `#guard`); the start puts
the launch's argument at `%3` (`vadd1024_start`), so with the word of `n < 2^31` there each
guarded block is entered with its offset below `n` (`vadd1024_guard_lt`), at every launch of at
most `2^21` blocks (`vadd1024_guard_grid`; the Lean example's `⌈n / 1024⌉` blocks for
`0 < n < 2^31` is one: gen.py chooses no grid). There `hds` (a load's node and run, a store's run)
holds where the `getelementptr` register is at element `o` of a buffer as Pre gives it
(`Mem.Buffer`, its fit), 4 dividing its alignment, `4 o + 4 ≤ size`, data bytes at a load, and at
the store the buffer writable and `%(100 + j)` a 32-bit word, a premise
(`vadd1024_access_holds`, one theorem), so the block ends
(`vadd1024_access_ends`); along a run from the start each ends, its pointer derived
(`vadd1024_run_ends`; `x`'s in entry block 6, `vadd1024_xptr`; `y`'s and the output's at
blocks 130 and 154, on every run to their accesses, `vadd1024_ptr`, `Func.cutAt`) and its
buffer kept (`Steps.buffer`), data bytes (`vadd1024_run_data`, `FrameSteps.noWrite`),
joins' words a premise (`vadd1024_word`); each later `br i1` on `%(20 + j)`
has its `Cond.bool` (`vadd1024_cond_bool`; 23 summaries, `#guard`).
MojoProofTest/DagWitness.lean:178: thread 0's run at one block of 128 threads meets
`vadd1024_guard_grid`'s premises and `vadd1024_run_ends`' (`vadd1024_wit_at`) at blocks 108, 132
and 156 and, at `n = 897`, 129, 153 and 170, element 896, entered only past `n = 896`
(`vadd1024_wit_last`).
`blocksOk`: the block and edge checks of layer 2 pass at vadd_b128.ll and vadd_b1024.ll and fail at
vadd_b1024_d16.ll. The order check fails on a counted loop and on a
function without a cycle listed out of order (which passes `Func.forwardBy` at another rank); the
single-definition check fails on vadd_b128.ll's kernel with a result defined twice and with a
result that is a parameter.

## Not proved

- Launches of more than `2^21` blocks in x (32-bit offsets): an entered guard does not give the offset
  below `n` (`ctaid.x = 2^21`, `tid.x = 0`, `n = 1`: `%11` is `0x80000000`, negative to `icmp
  slt`, so `%20` holds at the offset `2^31`); the word is the offset modulo `2^32`, so blocks 0 and
  `2^22` with one `tid.x` have equal words (`MojoProofTest/Dag.lean:920-934`): if both run a store,
  they write one output cell, a potential collision; no grid run of it is built.
- The joins' words, the footprint read off the summaries and layer 3.
- The joins of vadd_b1024_d16.ll, in either route.
- Runs across a call, a `ret` or a collective's wait.
- `Func.ssa` reads no label and no `phi` operand; `Func.forward` accepts a branch to a label no
  block has (rank `fn.blocks.size`), where `step` faults.
