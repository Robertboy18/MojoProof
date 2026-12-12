# MojoProof's signature (`sig`)

Lean: `MojoProof/Sem/SigDef.lean` (the signature and the definitions it reaches above
`MojoProof/Sem/Grid.lean`), `MojoProof/Sem/Sig.lean` (its simp lemmas, the logging of a step, the
transport lemmas and `Levels sig`) and `MojoProof/Sym/SigOneRun.lean` (the instance
`OneRun sig`). Tests: `MojoProofTest/Sig.lean` and `MojoProofTest/Theorem0.lean` (the
gate example).

**Scope.** `sig` is one machine of the core (`MojoProof.Core.Sig`, docs/proofs/core.md). Its lemmas
hold for every program, kernel, launch, arguments, memory, address choice and oracle; the tests
are one program (vadd) at two launches, pairs of `atomicrmw` updates at two launches,
`Grid.start_sound`'s statement for every program (`theorem0.md`), and `ret void` at two memories
that are not closed (`Mem.Closed`), on two launches.

## The fields

A state is `(g, L, c)`: a grid, its launch and its contexts, which no step changes. Each of the 84
fields of `Sig` is filled by MojoProof's own definition. The last column names a theorem of
this tree that unfolds the field at `sig`, or says that none does yet.

| Field | Filled by | Used by |
|---|---|---|
| `Launch` | `Launch` | every lemma below |
| `Tid` | `Nat`, the thread's number in the grid | every lemma below |
| `Job` | `Empty`: MojoProof has no asynchronous jobs | `Grid.done_iff` (no job is issued) |
| `threads` | `List.range (volume L.grid * volume L.block)` | `Grid.done_iff`, `sig_levels` |
| `Level` | `Fin 4`: thread, warp, block of threads, grid | `sig_levels` |
| `order` | `Fin 4`'s linear order | `sig_levels` (`nest`) |
| `bounds` | `Fin 4`'s bounds, 0 and 3 | `sig_levels` (`top`, `bot`) |
| `Gid` | `Fin 4 × Nat`: a level and a number | `sig_levels` |
| `group` | `(l, L.groupNum l n)` (`Launch.groupNum`) | `sig_levels` |
| `levelOf` | `Prod.fst` | `sig_levels` |
| `members` | `Launch.members`: the threads of the launch with that number at that level | `sig_levels`, `racy_sig_iff` (a barrier's rendezvous) |
| `Space` | `Nat`, the LLVM address space | none yet |
| `home` | `spaceHome`: shared memory (3) the block of threads', local memory (5) the thread's, every other space the grid's | none yet |
| `Loc` | `Nat × Int`, a block number and an offset | `racy_sig_iff`, `kept_sig_iff` |
| `space` | `0` for every byte | none yet |
| `key` | `Nat.pair` of the block number and the offset's number (`2·n` for `n`, `2·n+1` for `-(n+1)`), so that different bytes get different numbers (`sig_key_inj`) | `kept`'s cost only (`kept_iff` holds for every numbering) |
| `Byte` | `MemByte` | none yet |
| `Buf` | `Nat`, a block number | `racy_sig_iff`, `kept_sig_iff` |
| `place` | `(b, i)` | `conflict_sig` |
| `placeInj` | `some` of `Prod.mk.inj`: `(b, i) = (b', j)` gives `b = b'` and `i = j` | `racy`'s cost only (`Sig.share_iff` holds with or without it; `vadd_sig_racy`) |
| `Meta` | `BlockMeta`, a block without its bytes (`Block.meta`) | none yet |
| `Bytes` | `Nat → Option Block`, the blocks | `sig_obs`, `sig_oneRun` |
| `byteAt` | `sigByteAt`: byte `i` of block `b`, none outside its size | none yet |
| `metaAt` | `Block.meta` of block `b` | none yet |
| `Op` | `RmwOp`, an `atomicrmw` operation | `racy_sig_iff`, `kept_sig_iff` (`Access.kind`) |
| `commutes` | `RmwOp.commutes`: the operations `Stmt.checkAtomic` admits | none yet |
| `combine` | `sigCombine`: the old and operand bytes as integers, combined by `rmw`, stored little-endian | none yet |
| `Proxy` | `Unit`: MojoProof has one proxy | `racy_sig_iff` (`Ordered`) |
| `exempt` | `sigExempt`: MojoProof's exemption of `Access.conflict`, two updates by one commuting operation (`RmwOp.commutes`) on the same bytes | `conflict_sig` |
| `Obj` | `Nat`: a barrier's object is its block of threads | `racy_sig_iff` |
| `Prog` | `Program × Func`: a module and its kernel | `sig_oneRun`, the gate example |
| `Val` | `Val` | `sig_oneRun` |
| `Mem` | `Mem` | `sig_oneRun` |
| `memBytes` | `Mem.blocks` | none yet |
| `Choice` | `(Nat → Nat) × (Nat → Nat → Nat)`: the address choices and the oracle | `sig_oneRun` |
| `FloatSite` | `Nat × Nat`: a thread and the oracle's index in it (`Nat.pair` of the thread's step and the choice in that step) | none yet |
| `site` | the oracle at that thread and index | none yet |
| `State` | `Grid × Launch × (Nat → Ctx)` | every lemma below |
| `Thread` | `Thread` | `Grid.done_iff` (`sigStatus`) |
| `Site` | `String × Nat × Nat`, a function, block and statement | none yet |
| `Call` | `Intrinsic × List Val × Func`: a waiting thread's intrinsic, arguments and declaration | `Grid.done_iff` (`sigStatus`) |
| `CollKind` | `Intrinsic` | none yet |
| `kindOf` | `Prod.fst` | none yet |
| `operandsOf` | the arguments | none yet |
| `siteOf` | `Thread.at` | none yet |
| `level` | `collLevel`: a barrier the block of threads, a shuffle, `ldmatrix` and `mma` the warp, any other intrinsic the thread | none yet |
| `orders` | the barrier only | none yet |
| `Fault` | `Fault` | `Grid.faults_iff` |
| `launchOf` | the state's launch | `Grid.done_iff` |
| `status` | `sigStatus`: the grid's run or wait, returned for a number with no thread | `Grid.done_iff`, `Grid.raceEnabled_iff` |
| `jobs` | `[]` | `Grid.done_iff` |
| `landed` | none (no job) | `Grid.done_iff` |
| `bytes` | `g.mem.blocks` | `sig_obs`, `sig_oneRun` (`same_bytes`) |
| `trace` | `(g.mem.trace.map (Event.toCore L)).reverse`, oldest first | `sig_advance_logs`, `racy_sig_iff`, `Grid.raceEnabled_iff` |
| `pending` | `((g.pending c n).map (Event.toCore L)).reverse` (reversed, so that a step appends it) | `sig_advance_logs`, `Grid.raceEnabled_iff` |
| `firePending` | `((g.fired L n).map (Event.toCore L)).reverse` | `sig_fire_logs`, `Grid.raceEnabled_iff` |
| `reads` | `sigReads`: the bytes of the pending reads, the block of each pending access, and the block an `alloca` would get | none yet |
| `resume` | `Thread.resume` | none yet |
| `start` | `Grid.start` with the launch kept | `sig_reach_start`, `sig_oneRun` |
| `advance` | `Grid.advance` with `(L, c)` kept | `sig_advance_logs`, `sig_step_iff` |
| `fire` | `Grid.fire` with `(L, c)` kept | `sig_fire_logs`, `sig_step_iff` |
| `Same` | equal `(L, c)` and `Grid.Same` | `sig_oneRun` |
| `Agree` | `sigAgree`: `Grid.advance_agree`'s premises | none yet |
| `Delta` | `Status × List Mem.Op`: the thread's new status and its memory operations | none yet |
| `apply` | the thread's status set and the operations run (`Mem.run`) | none yet |
| `Closed` | `m.BytesIn m.Known` for every argument list, `Grid.confluent`'s premise | `sig_oneRun`, the gate example |
| `ArgsOk` | `Mem.checkClosed` succeeds | none yet |
| `StartOk` | `Func.check` succeeds | none yet |
| `ValidLaunch` | `Launch.Valid` | none yet |
| `launchCells` | `sigCells`: each block below `next` owned by a block of threads or by a thread, with that owner | none yet |
| `endLaunch` | the caller's memory with the launch's blocks owned by every thread and its `next` | none yet |
| `decTid` | `Nat`'s | `racy_sig_iff` (`edge`) |
| `decJob` | `Empty`'s | `racy_sig_iff` (`edge`) |
| `decGid` | `Fin 4 × Nat`'s | none yet |
| `decLoc` | `Nat × Int`'s | `racy_sig_iff`, `kept_sig_iff` (`Access.locs`) |
| `decBuf` | `Nat`'s | none yet |
| `decByte` | `MemByte`'s | none yet |
| `decMeta` | `BlockMeta`'s (derived) | none yet |
| `decOp` | `RmwOp`'s | `kept_sig_iff` (a frozen read) |
| `decProxy` | `Unit`'s | `racy_sig_iff` (`Ordered`) |
| `decObj` | `Nat`'s | `racy_sig_iff` (`Event.relAcq`) |
| `decKind` | `Intrinsic`'s, from `Ty.decEq` | none yet |
| `decSite` | `String × Nat × Nat`'s | none yet |
| `decVal` | `Val.decEq` | none yet |

The fields no theorem uses yet are those of the laws that are not Lean (`Local`, `Atomic`,
`Stream`, `Choices`; docs/proofs/core.md "The laws"): a byte's space and value, a buffer's
state, the operations' laws, the float sites, the collective kinds, `reads`, `Agree`, `Delta`,
`apply`, the start's checks, `launchCells` and `endLaunch`. Each is MojoProof's definition of the
thing the field names, or the nearest one; the rows below say where it falls short.

`exempt` meets the clause `exempt_rmw` of the law `Atomic` for every pair of accesses:
`Access.conflict` and `sigExempt` exempt two updates by one operation on the same bytes only when
the operation commutes (`RmwOp.commutes`, the field `commutes`). Two `xchg`s of the same bytes by
two threads with no barrier between them conflict and race, for MojoProof's `racy` and for
`MojoProof.Core.racy sig`; with `add` they race for neither (MojoProofTest/Sig.lean, `rmwRacy`). Where a
proof needs the operations of a run's atomics to commute, it uses `Grid.start_reach_commutes`: in
every grid reachable from the start's, for every program, kernel, launch, arguments, address
choice and oracle, on a caller's memory with `m.BytesIn m.Known`, every `atomicrmw`'s operation in
the trace commutes, because an update by `rmw` succeeds only for one (`rmw_commutes`).

`Closed` and `ArgsOk`: in Lean, `Closed` enters only the good start (`MojoProof.Core.GoodStart`) and
Theorem 0's premise, and no theorem uses `ArgsOk`. `Closed` is `Grid.confluent`'s premise, which
every proof at `sig` needs and which memories that are not closed (`Mem.Closed`) meet
(`MojoProofTest/Theorem0.lean`, `applies_one`: `next = 2`, no block 0 and a block 5). `ArgsOk` is
the start's check `Mem.checkClosed`, which every start that succeeds has passed. Neither gives
the other: the check reads no block from `next` on, so a memory with `next = 2` and a block 5
holding a pointer to block 100 passes it (MojoProofTest/Closed.lean, `start_twin`) and is not
`Closed`; and `Closed` says nothing of `next`, block 0 or the arguments, which the check reads.

## Where MojoProof falls short

- `space`: a byte is a block and an offset, and its address space is its block's
  (`Block.space`), which lies in the memory, not in the byte. `space : Loc → Space` cannot read it.
  The interface needs the space of a byte from the bytes (`space : Bytes → Loc → Option Space`)
  or from a buffer's state (`Meta → Space`, through `metaAt`).
- `Access.kind`: MojoProof logs an `atomicrmw` as a read and a write of the same bytes,
  the write first in the newest-first trace; the core has one update. Both map to `.rmw op`, so
  the core counts the read as an update, which writes. The two `racy`s agree on traces where
  every `atomicrmw`'s read is followed at once by its write (`Trace.Shaped`), which every
  reachable grid's trace is (`Grid.start_reach_shaped`). The promise of `!invariant.load` is the
  core's `kept` at `sig`, for which an `atomicrmw`'s read writes too (`Access.kind_writes`); on a
  shaped trace every access that writes for the core has a write with its pointer
  (`Trace.Shaped.writes`). MojoProof records no use of the
  result, so `.rmwRet` never arises: `Stmt.checkAtomic` admits only unused results.
- `reads`: the design's `reads` holds every buffer the step names. MojoProof's
  `Grid.advance_agree` also needs the blocks that the thread's registers name (`Frame.NamesIn`),
  and a frame's registers are a function, so they have no list. `Agree` is filled with
  `Grid.advance_agree`'s premises directly.
- `endLaunch`: MojoProof has no launch boundary. The field keeps the caller's trace and
  takes the final blocks owned by every thread and the final `next`, which drops the blocks of
  shared memory and the threads' own blocks; no MojoProof theorem says what a caller sees after a
  launch.
- `ArgsOk` and `StartOk`: `Grid.start` checks the kernel (`Func.check`) and the memory
  (`Mem.checkClosed`) first; it checks the `byval` arguments and the parameters' attributes
  (`launchArgs`) and the shared globals (`shared`) while it builds the threads and blocks, by
  faulting. So `StartOk` reads no launch and `ArgsOk` no program.

The float sites are the oracle's indices, a thread and a position in its steps, not places in
the program; `FloatResultsReadOwnSite`, the law that reads them, has no definition yet. `level`
and `orders` are read only of a waiting thread's call, and a MojoProof thread waits only at a
barrier, a shuffle, `ldmatrix` or `mma`.

## The lemmas at `sig`

- `sig_advance`, `sig_fire`: a thread's step and a fire at `(g, L, c)`, by definition
  (`MojoProof/Sem/Spec.lean`).
- `sig_advance_logs` and `sig_fire_logs`: a step appends its pending events
  (`trace s' = trace s ++ pending s (.thread n)`, and `firePending` for a fire), from
  `Grid.advance_set` and `Grid.fire_frame`. So `pending`'s reversal is proved, not argued.
  `MojoProofTest/Sig.lean` runs vadd at two launches by `sig`'s steps and checks that the trace is
  the grid evaluator's, reversed.
- The transport lemmas `sig_step_iff`, `sig_reach_iff` (`MojoProof/Sem/Spec.lean`), `sig_cta`
  and `sig_obs` (`theorem0.md`).
- `sig_levels`, the instance `Levels sig`, with `Launch.groupNum_nest`.
- In `MojoProof/Sem/Spec.lean`: `Grid.faults_iff`, the core's faults at `sig` as a thread's
  step or fire that faults; `Grid.done_iff`, the core's `Done` at `sig` as every thread
  number of the launch absent or returned; and `Grid.Sound.of_clean`, a grid whose state is
  clean at `sig` (the core's `Clean`) is sound when its done grids observe alike.
- In `MojoProof/Sem/Trace.lean`: `kept_sig_iff`, the core's `kept` at `sig` of a trace's core
  events, at every launch, as no access that writes for the core overlapping a frozen read of the
  trace.
- In `MojoProof/Sem/RaceSig.lean`: `racy_sig_iff`, the core's `racy` at `sig` of a trace's core
  events, at every launch, for a trace whose accesses are by threads of the launch in their blocks
  of threads, as two conflicting accesses by different threads that no barrier of their block
  orders; `racy_sig_rev` and `racy_iff`, the same on shaped traces by positions and by phases.
- In `MojoProof/Sem/Bad.lean`: `Grid.raceEnabled_iff`, the core's `RaceEnabled` at `sig` as a
  running thread whose pending events in front of the trace race, or a fire that completes at a
  racy trace.
- In `MojoProof/Sym/SigOneRun.lean`: the instance `sig_oneRun`.

## The core's predicates at `sig`, and the one-run argument

MojoProof has no `racy`, `kept`, `Grid.Faults`, `Grid.Done` or `Grid.Bad` of its own: each use is
the core's at `sig`, `MojoProof.Core.racy sig ((tr.map (Event.toCore L)).reverse)`, `kept` of the
same, and `Faults`, `Done`, `Bad` or `RaceEnabled` at `(g, L, c)`, read in the grid's terms by the
lemmas above. `sig` and the definitions it reaches are in `MojoProof/Sem/SigDef.lean`, below
`Spec.lean`.

- **Races.** The core's `racy` at `sig` reads a trace oldest first and takes each event's block of
  threads from the launch, so the statements about every trace take `racy_iff`'s two premises:
  `hU` (every access is by a thread of the launch in its block of threads) and `hs`
  (`Trace.Shaped tr.reverse`: each `atomicrmw`'s read is followed at once by its write).
  `Trace.Shaped` is not closed under prefixes. `Grid.Fits` (`Bad.lean`) is the two at a grid
  (the first for the trace with each thread's pending accesses in front, the second for the trace),
  `Grid.start_reach_fits` gives it at every grid reachable from a start, and
  `Trace.fits_of_check` gives both from a check `decide +kernel` evaluates, for the tests. The
  kernel theorems that take a memory's race freedom (`Kernel.sound_of_paths` and the others of
  `Sym/Kernel.lean`, and those `KernelCmd.lean` generates) take it under the two premises and
  discharge them at the reachable grids.
- **`kept`** reads no order and no block of threads, so `kept_sig_iff` holds at every launch with
  no premise. It counts an `atomicrmw`'s read as a write, so the elementwise discipline asks for no
  `atomicrmw` off the output (`Elem.Own`).
- **Done grids.** The core's `Done` reads threads `0` to `N - 1` of the launch, so the statements
  about a done grid of any size take `g.threads.size ≤ volume L.grid * volume L.block`, which
  `Grid.start_reach_size` gives at every reachable grid.
- **`RaceEnabled`** adds the completions of collective calls to a running thread's race, so a
  theorem with it as a premise is stronger, and where it is a conclusion its fire case is the
  trace's race (`Grid.raceEnabled_iff`, `racy_barriers`). `Grid.Step.raceEnabled` takes a
  premise on barriers, and `Grid.Step.raceEnabled_of_ctx` contexts like the start's in its place;
  without either, in contexts that put a thread in another block of threads than the launch's, a
  barrier's completion can order a pending conflicting access so that no race is enabled after it
  (`fire_race_twin`, `MojoProofTest/Bad.lean`). A race already in the trace stays (`racy_append`,
  `RaceSig.lean`).

**The one-run argument** is written once, in `MojoProof/Core/Sound.lean`:

```lean
theorem Clean.of_lift {γ : Type*} {π : γ → S.State} {rc e : γ → γ → Prop} {B : γ → Prop}
    (hc : Confluent rc e B) (proj : ∀ {x x'}, rc x x' → Step S (π x) (π x'))
    (lift : ∀ {x s'}, Step S (π x) s' → ∃ x', rc x x' ∧ π x' = s')
    (hF : ∀ x, Faults S (π x) → B x) (hT : ∀ x, racy S (S.trace (π x)) = true → B x)
    (hK : ∀ x, MojoProof.Core.kept S (S.trace (π x)) = false → B x)
    (hfin : ∀ {x s'}, Done S (π x) → ¬ Step S (π x) s')
    (hD : ∀ {x x'}, e x x' → Done S (π x) → Done S (π x'))
    {α : Type*} {obs : S.State → α} (hO : ∀ {x x'}, e x x' → obs (π x) = obs (π x'))
    {n : Nat} {x₀ z : γ} (run : Path rc n x₀ z) (hz : Done S (π z)) (hb : ¬ B z) :
    Clean S (π x₀) ∧ ∀ s, Reach S (π x₀) s → Done S s → obs s = obs (π z)
```

`Sound.of_lift` is its case at `obs ∘ S.bytes`, and `Grid.sound_of_one_run` (`Trace.lean`) its
case at `sig` along `x ↦ (π x, L, c)`, for an observation `obs` of the memory that `e` keeps
(`hO`): every done grid reachable has the run's observation, not its memory, with
`Grid.Sound.of_clean` carrying the clean state back to `Grid.Sound`; its callers do not repeat
the transport. `Grid.Sound.of_sig` (`MojoProof/Sym/SigKernel.lean`) carries the core's `Sound`
back only for an observation that reads only the blocks (`hO`). `Grid.sound_returning` starts at
`retGrid`, which no start gives, so `Sound.of_one_run` does not apply to it. Still open:
`Grid.start_sound` (`Determinism.lean`) could move above `SigOneRun.lean`, with
`MojoProofTest/Theorem0.lean`'s example as its proof, if `Grid.owned_sound`, `Seq.start_sound`
and `Grid.start_done_sound` move with it, or `Grid.start_trace` moves below it.
