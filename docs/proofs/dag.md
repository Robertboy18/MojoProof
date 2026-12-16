# Blocks of 1024: reading a kernel by its blocks

Lean: `MojoProof/Sym/Dag.lean`, `MojoProof/Sym/DagRun.lean`, `MojoProof/Kernels/DagChain.lean`.
Tests: `MojoProofTest/Dag.lean`, `MojoProofTest/DagWitness.lean`, `MojoProofTest/DagAccess.lean`,
`MojoProofTest/DagChain.lean`.

**Scope.** Neither the safety nor the output of a kernel of blocks of 1024 is proved. Of
vadd_b1024.ll's kernel, by one kernel's guard proof (its positions, registers and cases are
vadd_b1024.ll's; the word lemmas any width's): the control-flow facts and the register invariant
(`MojoProofTest/Dag.lean:131`, :144), each guard as the launch's comparison with the run to it
(:193, :245, :598), each guarded block that a run enters entered with its offset below `n < 2^31`
at every launch of at most `2^21` blocks (`guard_grid_stmt`, :866), their words to a run's end
(:1152), and the 24 access blocks' ends at `accSum?`'s summaries along every such run to the
block's entry (`MojoProofTest/DagAccess.lean:612`, :620) given argument `s` the start of a
buffer (`args[s]? = some (.ptr ⟨cb, 0⟩)`, :617) at its first memory of at least `4 n` bytes,
4 dividing its alignment, its end within `2^64`, and data bytes at its first or last memory
(a load; :790) or, at the store, the output writable, the stored word or inputs' data (:1649),
all met at one launch. For every function of at least one block, whose edges pass the order check
and whose every block the block checker accepts, its edge chains pass the tree check
(`Kernel.treeOk_chains`); the block checker refuses a block ending in `unreachable`, and the
tree check fails at a reachable branch to it (`MojoProofTest/DagChain.lean:171`). Under layer 3's premises,
each chain meets `PathGuard` if each block's conditions hold at every run's entry to it
(`Func.guard_chains`), and the blocks' checks with the footprint `Kernel.footOf` gives of the
chains give `Kernel.Safe` (`Kernel.safe_of_chains`): vector_addition meets every premise;
vadd_b1024.ll its blocks' and edges' checks (`vadd1024_checks`), but no footprint is proved.
Every chain starts with the entry's compare of `or disjoint (shl ctaid.x, 10), (and tid.x, 127)`
(`MojoProofTest/Dag.lean:1228`), which the word reader reads at both of the entry's edges (the
operands' masks, `Kernel.bitsOf`, MojoProof/Kernels/Foot.lean:485, share no bit; `#guard`,
MojoProofTest/DagChain.lean:307). The index reader takes the entry's `%11`, the mask 127 below
the stride 2^10 keeping `tid.x` at the launch check's block of 128 threads (`Kernel.maskCap`,
`Kernel.blockCap`, MojoProof/Kernels/FootRead.lean:659, :673; `Kernel.Foot.tid_cap`,
MojoProof/Kernels/FootLaunch.lean:102), and refuses `%12` to `%19`, `%11` with a literal offset
(`#guard`, MojoProofTest/DagChain.lean:404). So thread 0's chain alone, whose accesses are at
`%11`, gets a footprint (`#guard`, :471), and a chain through an access at `%12` to `%19` gets
none. A second reader, which `Kernel.footOf` does not use yet, reads all of `%11` to `%19` with
their offsets 0, 128, ..., 768, 0 and 896 and every one of the 24 accesses' indices
(`Kernel.offOf`, MojoProof/Kernels/FootRead.lean; `#guard`, MojoProofTest/DagOff.lean:52, :78).
`Kernel.footOf` is not evaluated at the 2^24 chains, and the kernel's safety is not proved.
This page says why `vadd128_foot`'s route (triton.md) misses them, chooses between two routes,
states the layers proved and plans the rest.

## The measurement

Each predicated call (T25) becomes a `br i1` on its predicate around one access: the expansion
keeps the function's blocks and adds two per call (`Func.expandAsm`,
MojoProof/LLVM/Expand.lean:208), so these files' kernels, one block with `n` calls, have `2n + 1`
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
the loaded register on the load's edge (MojoProof/LLVM/Expand.lean:180). The block checker has no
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
`MojoProofTest/Dag.lean:1277`). A tree check that reads only the side taken leaves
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
(FootInv.lean:982-990), so layer 3 needs a statement over blocks; its `ht`
(`Kernel.treeOk`), `hc` and `hn` hold at the chains without (a)'s change (below).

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
takes an edge or runs a statement of its block (:71 `step_edge`), so the blocks `w` of a
run of one frame (`FrameSteps c t m w t' m'`, MojoProof/Sym/TraceRun.lean:115: no call, no
return) follow edges (DagRun.lean:123 `FrameSteps.isChain`), each once at a function the order check
accepts (:170 `FrameSteps.nodup`).

## Layers 1 and 2

MojoProof/Sym/DagRun.lean. A statement sets its result alone (:207 `exec_regs`) and
entering a block the results of its `phi`s alone (:219 `enter_regs`,
:180 `Func.definesAt_eq`), so a run keeps each register it does not define
(:376 `FrameSteps.regs_keep`). Layer 1, :465 `FrameSteps.regs_def`: at a function
both checks accept, a register that a statement of the run's first block which ran defines holds
its value to the run's end.

Layer 2: a run splits at each edge it takes (:511 `FrameSteps.leave`; at a cut, :725
`FrameSteps.cut`) and enters each later block after its `phi`s (:573 `FrameSteps.entered`),
where `Block.sound_ptrs`
(MojoProof/Sym/Block.lean:1692) starts a summary; a `br i1` on a register enters the side its
bit 0 picks and keeps the register if that block does not define it (DagRun.lean:877 `step_condBr`), so a
block whose one predecessor so branches on a register the block does not define, taken after the
run's first block, is entered with a word there whose bit 0 picks the block (:995
`FrameSteps.guard`), the starting frame's word if an earlier statement of its block defined it
(:1032 `FrameSteps.guard_def`), and from a frame at or before the defining statement, in its
block, the word its `exec` gave at a frame holding the starting frame's value at each register
no statement of the block before the definition has as its result (:1088 `FrameSteps.guard_exec`,
by :855 `FrameSteps.exec_at`), at an `icmp` its operands' comparison (:243 `exec_icmp_res`); and
a check of each block from its `phiCount` and of each edge (the exit enters after the
destination's `phi`s) makes every list of labels along edges, from its first block's `phiCount`,
a path `coversPathAt` (MojoProof/Sym/Path.lean:417) accepts (DagRun.lean:926 `coversPathAt_blocks`; a
run's blocks, :953 `FrameSteps.coversPath`). Facts of words, for every width, read the
guards: `or` of words with no set bit in common is their `|||` (:1125 `intBin_or_of_and`; LangRef
makes `or disjoint` poison only if both inputs have a one in the same bit position), as `a <<< k`
and a word below `2^k` are (:1134 `shiftLeft_and_lt`), `shl` without `nuw` and `nsw` by an amount
below the width is the shift (:1148 `intBin_shl_lt`; LangRef: poison at an amount of the width or
more); `or` of the word of `c * 2^K + t` (`t < 2^k`) with that of a multiple of `2^k` below `2^K`
is the word of their sum (:1163 `intBin_or_low`), so is `or` with the ones from bit `k` to `K - 1`
of the word of `c * 2^K + t` (`t < 2^K`) at `t % 2^k` (:1197 `intBin_or_ones`); `icmp slt` of the
words of two numbers below `2^(w-1)` giving bit 0 set orders the numbers (:1238 `icmpV_slt_lt`).

`Block.sound_ptrs`' `hds` asks each condition of the block's list at its entry valuation; the list
starts with the summary's obligations (`coversAt`): `Cond.ok` of a node that may fault or of a `phi`
operand of the exit's edge, `Cond.mem` of the block's effects, `Cond.bool` of a `br i1`'s condition.

## Layer 3: the chains and the tree theorem

MojoProof/Kernels/DagChain.lean, for every function. A chain (:109 `Func.Chain fn u c`) is a list
of labels from `u` along edges to a block that ends in a `ret` (:68 `Func.retAt`), and every such
list is one (:123 `Func.Chain.isChain`, :137 `Func.Chain.of_isChain`). `Func.chains fn` (:190) is
the chains from the first block's label of at most `fn.blocks.size` labels. It is evaluated at
small kernels (vector_addition's, by `decide +kernel`, MojoProofTest/DagChain.lean; the
detour's), never at vadd_b1024.ll, which has 2^24: each is a chain (MojoProof/Kernels/DagChain.lean:226
`Func.chain_of_mem_chains`) and, as the order check bounds a chain by the blocks (:166
`Func.Chain.length_le`), every chain from the entry is one of them (:238 `Func.mem_chains`), a run
of one frame from the entry to a `ret` too (:296 `FrameSteps.mem_chains`).

The tree theorem. At a function the order check accepts whose every block `coversAt` accepts with
`SState.exitAt` (from any positions, conditions `ds u`, summaries `S u`), every label with a block
starts a chain (:440 `Func.chain_of_covers`) and each exit goes along edges to such labels, a
`br i1`'s `Cond.bool` among the conditions (:473 `Func.exitsTo_of_covers`), so the chains hold both
sides of each branch, `pathTreeN_sound`'s premise (:529 `Func.pathTreeN_chains`, :588
`Func.pathTree_chains`), and pass `Kernel.treeOk` (:613 `Kernel.treeOk_chains`; at the checker's
own summaries, :653 `Kernel.treeOk_summaries`) by its disjunct with the word `true`: a `br` into a
block with `phi`s exits `Exit.phi (.int 1 1) d d`, whose `Cond.bool` no block obliges. A block the
checker refuses can break it: `br i1` to a block ending in `unreachable` leaves that side without a
chain (MojoProofTest/DagChain.lean, `#guard`).

The guards. At a function that calls no function with blocks (:247 `Func.callsNoBody`), steps
from a thread of one frame are a run of one frame (:716 `Steps.frameSteps`). At a function whose
every block `coversAt` accepts from its `phiCount` with `SState.exitAt` and whose exits enter after
their destinations' `phi`s (:675 `Func.entersAfter`), from a thread of one frame at the first
block's label and its `phiCount`, each chain meets `PathGuard` from the thread's entry valuation
(:807 `Func.guard_chains`) if each label's conditions hold at the entry valuation of every run of
one frame from the thread that ends at a block's `phiCount` (`hds`): where a block's exit goes to
the next label, the block ends and its exit's step enters that label at the entry valuation
`Valuation.intoWith` gives (:768 `PathGuard.of_steps`, by `Block.sound_pathAt_ptrs` and
`Ends.edgeWith`). The order check is not used. `hds` does not follow from the checks: at the
diamond's entry frame with `%c` poison the entry's `Cond.bool` fails, and with it every chain's
`PathGuard` (MojoProofTest/DagChain.lean:163). At such a function with a first block without
`phi` the chains pass the entry check (MojoProof/Kernels/DagChain.lean:856
`Func.coversEntry_chains`); at every function, with summaries that allocate nothing they pass
`noAlloca` (:889 `Func.noAlloca_chains`), and with each edge's `Kernel.edgeOk` (:906
`Func.edgesOkBy`) the edges' test (:935 `Func.edgesOk_chains`).
With these and `Kernel.treeOk_chains`, at a function whose blocks that end in a `ret` do not exit
by `Exit.phi`, `Kernel.safe_of_edges_ro` (MojoProof/Kernels/FootGuard.lean:677) at the chains gives
`Kernel.Safe` from the footprint `Kernel.footOf` gives of the chains on their edges, whose guards
it proves (`Kernel.Foot.guard_of_foot`, :599), so `hds` is no premise
(MojoProof/Kernels/DagChain.lean:960 `Kernel.safe_of_chains`).

Planned: `Kernel.Foot.safe_of_blocks`, `Kernel.safe_of_chains` with `hF` from the blocks'
summaries. `Kernel.footOf` refuses a path with a block before the last that exits with `phi`s
(`Kernel.footOf_phi`, MojoProof/Kernels/Foot.lean:1961), as vadd_b1024.ll's block 108 does, so
`hF` is of the chains on their edges, and reads each. The reader `Kernel.footBlocks P fn maps dom
ds S` (MojoProof/Kernels/DagChain.lean:1011) is `Kernel.footWith`'s tests
(MojoProof/Kernels/Foot.lean:1592) at one path per block `u`, the labels of `dom u` then `u` read
on their edges, each path's blocks read again (on a line of `n` blocks the paths built have `n(n+1)/2` entries; `Kernel.footWith` may refuse before it reads them, and reads them in several passes).
`Func.doms` (MojoProof/Kernels/DagChain.lean:261) drops the predecessors it has given no list, so
at `entry → a → join` with an unreachable `dead → join` it gives `join` `entry, a` (`#guard`);
that it gives the dominators is not proved. `Kernel.footBlocks_block` (:1023) gives facts of each
block's path only. It gives no footprint at vadd_b1024.ll (`blocksF_none`,
MojoProofTest/DagChain.lean:663) and one at vector_addition (:699).

Dominators do not suffice. The detour (MojoProofTest/DagChain.lean:714 `detourFn`: vector_addition
with `entry: if i < n then store else detour`, `detour → store`) gives the store the path `[entry,
store]`, read where `i < n` holds, so `Kernel.footBlocks` gives `vaddF`'s buffers and scalars
(:772 `blocksD_eq`; `Kernel.footOf` refuses the chain through `detour`). At one block of 5
threads and `n = 4` that footprint's launch test and precondition hold (:782 `detourF_pre`) and
thread 4 takes the detour and attempts a store past the output, which faults (:791 `detour_unsafe`), so `Kernel.safe_of_chains` with it for
`hF` is false (:827 `not_safeOfBlocks`). The plan needs the guarded edge, not its source block, to
dominate the access. None is proved.

## The route to vadd_b1024.ll's safety

Step 1's mask and its literal offsets' reader are proved; the footprint's reading them, and the
rest, are planned. `Kernel.Safe` of the kernel at every launch of a
footprint, with a witness launch, needs four steps.

1. The index reader (`Kernel.isGidx32`, `Kernel.isStride32`, `Kernel.isTid32`, `Kernel.maskCap`,
   `Kernel.strideShl`, MojoProof/Kernels/FootRead.lean:637-732) at a wider index. It reads
   `ctaid.x * 2^k` (a `mul` or a `shl`) joined with `tid.x & (2^k' - 1)` (`k' ≤ k`) by an `add`,
   or by an `or` at a stride `2^k`, at a launch whose block the launch check bounds by `2^k'` when
   `k' < k` (`Kernel.blockCap`: `"nvvm.reqntid"`'s `x` extent or `"nvvm.maxntid"`'s product, with
   `block.x` at most it at every launch of a footprint's launch test, `Kernel.Foot.launch_cap`). It
   must also read a literal `c` joined the same way:
   vadd_b1024.ll's `%12` to `%17` are `or disjoint %11, 128 j` (`j` from 1 to 6), and `128 j`
   shares no bit with `tid.x & 127`; `%18` is `or disjoint %9, %8`, the unmasked `tid.x` with the
   shifted block index, and `%19`, the last guard's operand, is `or %18, 896`, with no `disjoint`
   (tests/triton/vadd_b1024.ll:18-19, :27). This holds at a launch test asking `block.x ≤ 2^k'`,
   where the mask keeps `tid.x` and the unmasked `tid.x` is below `2^k'`, so `896` shares no bit
   with `%18`. The cell map is `(ctaid.x, tid.x, c) ↦ ctaid.x * 2^k + tid.x + c`, in place of
   `Kernel.cellOf`'s one cell per thread.
   - Proved, for every kernel (the readers in MojoProof/Kernels/FootRead.lean, with the other
     index readers; their theorems in MojoProof/Kernels/FootOff.lean): `Kernel.isBase32` reads the index
     in either order of its operands, and `Kernel.offOf` its `add` (any stride) or `or` (a stride
     `C` that is a power of two), with or without `disjoint`, with a literal `c`, a multiple of
     the step `D` (`Kernel.offStep`, the least power of two at least the bound on `tid.x`) with
     `c + D ≤ C`, at a kernel with `D ≤ C`: it refuses every operand, the index itself too, at a
     kernel with `C < D` (stride 3 and no bound on the block: `D = 4`), so every offset it reads
     meets the injectivity premises (`Kernel.offOf_ok`). On a path whose blocks exit without
     `phi`s, the operand's value, where it has one, is the cell plus `c`, below `2^31`
     (`Kernel.offOf_eval`, at every launch of a footprint's launch test). Only at the `or` is `c`
     free of the cell's bits; at the `add` it may share them (stride 6, `D = 2`: block 1's cell 6
     and `c = 2`), and the `add` is the sum. The arithmetic map on thread numbers,
     `(n, c) ↦ Kernel.cellOf fn L n + c`, is injective at every launch with `0 < block.x ≤ D`
     (`Kernel.cellOff_inj`, `Kernel.Foot.offCell_inj`), so the thread numbers' cells at such
     offsets meet the race step's premise `Kernel.Foot.Excl` (`Kernel.Foot.Excl.of_off`, at the
     elements `Kernel.offIx`). That map is the kernel's address `ctaid.x * C + tid.x + c` only at
     a one-dimensional launch (`Kernel.oneD`) and for threads below the launch's thread count
     (`Kernel.Foot.cell_word`), which a footprint's launch test asks
     (MojoProof/Kernels/Foot.lean:1411, `Kernel.launchOf`). `0 < block.x ≤ D` alone does not
     make it so: at the grid `(1, 2, 1)` and block `(128, 1, 1)`, which pass the index test and
     the launch check, threads 0 and 128 have the same `ctaid.x` and `tid.x` (PTX's `%ctaid` and
     `%tid` are vectors of coordinates, one a dimension), so at offset 0 they compute the same
     address while their cells are 0 and 1024 (MojoProofTest/DagChain.lean:432). With each
     buffer's partner, the elements are `Kernel.pairIx` at the cell plus each offset
     (`Kernel.offPair`): at the one offset 0 they contain `Kernel.pairIx`'s, the elements every
     footprint proof reads now (`Kernel.offPair_zero`), at a buffer with no partner they are
     `Kernel.offIx`'s (`Kernel.offPair_none`), and they meet `Kernel.Foot.Excl` when a written
     buffer with a partner has the offset 0 alone (`Kernel.Foot.Excl.of_offPair`; at vadd_b1024.ll,
     MojoProofTest/DagOff.lean:183). At vadd_b1024.ll `D = 128`; the reader takes the 24
     accesses at `128 j` and refuses mutants of `%12` at 64, 1024, 960 and -128, each of which
     passes module validation, and `Kernel.Foot.Excl` holds at its cells at the eight offsets at
     one block of 128 threads (MojoProofTest/DagOff.lean:147-171).
   - Proved, for every kernel: the access's index, the `sext` or `zext` to 64 bits of an operand
     `Kernel.offOf` reads, is keyed at that operand with its offset (`Kernel.offKey`), the key the
     guard's reader `Kernel.guardCount` matches, and its value is the i64 word of the cell plus
     the offset (`Kernel.offKey_eval`). At vadd_b1024.ll each of the 24 accesses is keyed with
     its offset `128 j` and guarded by its own compare with `%3` (MojoProofTest/DagOff.lean:104).
   - Proved, for every kernel: a guard taken along a run bounds every number whose word its
     operand is, below the word's sign bit, by its count (`Kernel.Foot.Pre.guard_lt`,
     `Kernel.Foot.Pre.taken_lt`, `Kernel.Foot.Pre.bound_lt`, through `Kernel.guardCount_val_lt`
     and `Kernel.guardConst_lt`; their statements at the cell are kept as examples through
     `Kernel.isGidxAny_eval`). At an operand `Kernel.offOf` reads with the offset `c`, the access's
     own guard gives `cellOf + c` below the count (`Kernel.Foot.Pre.bound_lt` at the value
     `Kernel.offOf_eval` gives, an example in MojoProof/Kernels/FootOff.lean): at vadd_b1024.ll's
     `icmp slt i32 %12, %3`, the cell plus 128 below `%3`'s argument. Its premise `hF` is a
     footprint `Kernel.footOf` gives, which at vadd_b1024.ll it does not yet.
   - Left: `Kernel.indexKey` and `Kernel.footOf` read one cell a thread. A footprint whose
     accesses carry offsets needs the step of `Kernel.Foot.safe_of_step` (`Kernel.Foot.Step`) at
     the elements `cellOf + c` (`Kernel.offPair`, with the step's present lemmas at
     `Kernel.pairIx` kept as its corollaries at offset 0): each access's word in range and at an
     element of its thread. The reader and the step go in one change: once `Kernel.guardCnt` keys
     an access by `Kernel.offKey`, `Kernel.footOf` gives vadd_b1024.ll's accesses at
     `cellOf + 128 j`, and `Kernel.Foot.effAt_reach`, which states each access at `Kernel.pairIx`'s
     element `cellOf` (MojoProof/Kernels/FootReach.lean), is false there. Those are proofs over
     `Kernel.Foot`'s reader (MojoProof/Kernels/FootHold.lean and the step modules), which every
     footprint proof imports; `Kernel.offOf` is not yet read there.
   - Each access's guard compares its own offset with `n` (`icmp slt %(11 + j), %3` for `j` up
     to 6, and `icmp slt %19, %3` for the last, not `%18`), as `Kernel.guardCount` reads a guard
     at the global index.
   - gfx942's index (`workgroup.id.x` and `workitem.id.x` for `ctaid.x` and `tid.x`) is then a
     later instance at other special registers.
2. The paths. `Kernel.footOf` reads every path (`mapM`), so at 2^24 chains it is never computed.
   The route reads the kernel per block, keyed on edges. An access block `u` whose one
   predecessor `p` ends in a `br i1` on a register is read at the path `[p, u]`, with `p`'s branch
   as the one condition taken. Each of vadd_b1024.ll's 24 access blocks is such a block, on the
   branch's true side (`#guard`, MojoProofTest/DagOff.lean:115), and `FrameSteps.guard` gives the
   register's bit at every run's entry to `u`. The registers of earlier blocks are read through
   their defining blocks' summaries (layer 1, `FrameSteps.regs_def`), not through a path's edges.
   - The detour is the regression. Its store block has two predecessors, so this reader refuses
     it.
   - `Kernel.footBlocks` at `Func.doms` reads the conditions of the dominators' path, and it gives
     a footprint where the kernel is not safe (`not_safeOfBlocks`). It is to be replaced by this
     reader or deleted.
3. The theorem `Kernel.Foot.safe_of_blocks`: `Kernel.safe_of_chains` with `hF` from step 2's
   footprint. Each chain's accesses are those of its access blocks, each read at its block's path,
   whose guard holds on every run (`FrameSteps.guard`). `hL` and `hP` are then of that footprint.
   The witness launch is `vadd1024_wit_at`'s, one block of 128 threads.
4. `Func.guard_chains`' `hds` (`vadd1024_guard_chains`) has no instance proved. The route does not
   need one: `Kernel.safe_of_chains` does not ask for it and proves the guards from the footprint
   (`Kernel.Foot.guard_of_foot`). An instance at a footprint's precondition would come from
   `access_holds_sum` (MojoProofTest/DagAccess.lean:236), at the buffers `F.Pre` gives.

## Instances

MojoProofTest/Dag.lean: the table's counts (`#guard`); both checks pass at the three files; at
vadd_b1024.ll `vadd1024_forward` and `vadd1024_ssa` (`decide +kernel`), `vadd1024_nodup`,
`vadd1024_once` and `vadd1024_steps`: a run of one frame of its kernel takes each block at most once
and at most one of those blocks defines a given register; `vadd1024_regs`: such a register, the
conditions `%20` to `%27` (statements 13 to 20 of the entry block,
`#guard`) among them, keeps its value; `guard_entry`: at each of the 24 blocks of its predicated
loads and stores (`#guard` counts them) that such a run enters after its first block, a run reaches
it after its `phi`s with its predecessor's branch register holding a word with bit 0 set: the
starting frame's word when the run starts after the condition's statement, else the word the `icmp`
sets when it runs (`guard_icmp_fn`); at each condition `%(20 + j)`, from the kernel's entry at
a valid launch's environment `L.env k` with `ctaid.x < 2^21`, that word is `icmp slt` of the word of
the offset `ctaid.x * 2^10 + tid.x % 128 + 128 j` and the entry frame's `%3` (`guard_at_stmt`,
at `j = 0` `vadd1024_guard_launch`; its branch premises hold at 24 blocks, `#guard`); the start puts
the launch's argument at `%3` (`vadd1024_start`), so with the word of `n < 2^31` there each
guarded block is entered with its offset below `n` (`guard_lt_stmt`), at every launch of at
most `2^21` blocks (`guard_grid_stmt`; the Lean example's `⌈n / 1024⌉` blocks for
`0 < n < 2^31` is one: gen.py chooses no grid). There `hds` (a load's node and run, a store's run)
holds where the `getelementptr` register is at element `o` of a buffer as Pre gives it
(`Mem.Buffer`, its fit), 4 dividing its alignment, `4 o + 4 ≤ size`, data bytes at a load, and at
the store the buffer writable and `%(100 + j)` a 32-bit word, a premise
(`access_holds_sum`, one theorem), so the block ends
(`access_ends_sum`); along a run from the start each ends, its pointer derived
(`run_ends_sum`; `x`'s in entry block 6, `vadd1024_xptr`; `y`'s and the output's at
blocks 130 and 154, on every run to their accesses, `vadd1024_ptr`, `Func.cutAt`) and its
buffer kept (`Steps.buffer`), data bytes (`vadd1024_run_data`, `FrameSteps.noWrite`),
joins' words from data (`vadd1024_run_word`, from `vadd1024_run_phi` by
`vadd1024_joins_of_data`); each `br i1` on `%(20 + j)` has its `Cond.bool`
(`vadd1024_cond_bool`, 23 summaries, `#guard`; the entry's, `vadd1024_entry_bool`, at
thread 0 of one launch `vadd1024_wit_entry`).
MojoProofTest/DagWitness.lean:180: thread 0's run at one block of 128 threads meets
`vadd1024_guard_grid`'s premises and `vadd1024_run_ends`' (`vadd1024_wit_at`) at blocks 108, 132
and 156, `vadd1024_run_word`'s at 156 (`vadd1024_wit_word`) and, at `n = 897`, 129, 153 and 170,
element 896, entered only past `n = 896` (`vadd1024_wit_last`, a run that stops at the access
block's entry). Its run at `n = 1` to `ret` is one of the chains (`vadd1024_wit_chain`), which pass
`Kernel.treeOk` (`vadd1024_tree`). MojoProofTest/DagChain.lean: at the summaries `sumAt` the
chains meet `PathGuard` from thread `k`'s start at every valid launch of at most `2^21` blocks with
a 32-bit word at argument 3, given the conditions but `Cond.bool` at every run's block entry
(`vadd1024_guard_chains`: `vadd1024_entry_bool` at block 6, `vadd1024_cond_bool` elsewhere), and
`Kernel.condDef` reads the entry's compare at its two edges (`#guard`), and thread 0's chain alone
gets a footprint (`#guard`), but a chain through an access at `%12` gets none: the guard runs
thread 0 at `n = 129` (`startOf 129 4096`), whose path takes block 111 (the load of `x` at
`sext %12`) and whose branch conditions are all read (`Kernel.pathConds`), and pins
`Kernel.footOf`'s `none` on that one path (`#guard`). So no launch is proved safe. At a mutant
whose entry `or disjoint` is of `tid.x` and `tid.x & 127`, whose masks share bits 0 to 6,
`Kernel.footOf` gives no footprint of the chains (`ov_foot_none`: `Kernel.footOf_none_of_cond` at
the entry's two edges, `decide +kernel` at every fuel up to 50);
the other checks of `Kernel.safe_of_chains` hold (`vadd1024_checks`); at
vector_addition `vadd_safe_of_chains` meets every premise at `mojo_foot`'s witness launch; block 108
exits into its join with a `phi` (`#guard`).
`blocksOk`: the block and edge checks of layer 2 pass at vadd_b128.ll and vadd_b1024.ll and fail at
vadd_b1024_d16.ll. The order check fails on a counted loop and on a
function without a cycle listed out of order (which passes `Func.forwardBy` at another rank); the
single-definition check fails on vadd_b128.ll's kernel with a result defined twice and with a
result that is a parameter.

## Not proved

- Launches of more than `2^21` blocks in x (32-bit offsets): an entered guard does not give the offset
  below `n` (`ctaid.x = 2^21`, `tid.x = 0`, `n = 1`: `%11` is `0x80000000`, negative to `icmp
  slt`, so `%20` holds at the offset `2^31`); the word is the offset modulo `2^32`, so blocks 0 and
  `2^22` with one `tid.x` have equal words (`MojoProofTest/Dag.lean:921-935`): if both run a store,
  they write one output cell, a potential collision; no grid run of it is built.
- The footprint read off the summaries and `Kernel.Foot.safe_of_blocks` (the route's steps 2
  and 3).
- The footprint's reading of the index `ctaid.x * 2^k + tid.x` with a literal offset, and its
  step at the cells with offsets (the route's step 1; the reader, its values, the injectivity and
  the race step's premise are proved).
- The joins of vadd_b1024_d16.ll, in either route.
- Runs across a call, a `ret` or a collective's wait.
- `Func.ssa` reads no label and no `phi` operand; `Func.forward` accepts a branch to a label no
  block has (rank `fn.blocks.size`), where `step` faults.
