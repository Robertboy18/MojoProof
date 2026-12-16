# The async-aware memory model (`Ev`, `Ev.core`, `asig`, `Vis`, `Sees`, `Consistent`, `SC`, `Synced`, `Consistent.sc`, `Consistent.unique`, `Grid.consistent_sc`)

Lean: MojoProof/Sem/Event.lean (the events), MojoProof/Sem/Visible.lean (what a read may return,
DRF-SC), MojoProof/Sem/GridSC.lean (the grid as the model's SC case). Instances and twins:
MojoProofTest/MemModel.lean. The statements of Visible.lean are for every machine of the core
(`MojoProof.Core.Sig`), every trace, every initial memory and every written bytes; the instances
are about the one trace each names. The reading of the PTX ISA is trusted ([TRUST.md](../TRUST.md)
T13).

## The model

The source is the PTX ISA, version 9.5 (the page T7 names): section 8.6 (proxies), 8.9.1.1
(asynchronous operations), 8.9.4 (memory synchronization), 8.9.5 (causality order), 9.7.10.28.2
(the async proxy of `cp.async.bulk`), 9.7.10.28.3.3 and 9.7.10.28.6.2 (the wait-group
instructions), 9.7.15.1 and 9.7.15.3 (`bar`, `barrier.cluster`), 9.7.15.4 (`fence.proxy.async`)
and 9.7.15.16 (mbarrier, 9.7.15.16.19 for `try_wait`).

An execution is a trace of events, oldest first. Its agents are threads and the two sides of each
asynchronous job (`src j`, its reads; `dst j`, its writes and its completion). Each event of the
asynchronous subset (`Ev`) is a list of the core's events (`Ev.core`): accesses through a proxy
(generic or async), rendezvous, releases and acquires of a phase of a synchronization object (a
CTA barrier, the cluster barrier, an mbarrier, a job's completion, a job's issue), and proxy
fences.

| Operation | Event | Core events |
|-----------|-------|-------------|
| load, store, `atom`, `red`, `atomicrmw` | `access a` | the access (an atomic's ordering adds no edge) |
| `cp.async`, `cp.async.bulk`, TMA issue | `issue t j` | rendezvous of thread `t` and `src j` |
| completion of a copy | `land j bulk` | for a bulk copy, `dst j`'s fence async to generic; then `dst j` releases the job |
| `cp.async.wait_group`, `wait_all`, `cp.async.bulk.wait_group` | `waitJobs t js` | `t` acquires each job of `js` |
| `mbarrier.arrive`, complete-tx, `bar.arrive`, `barrier.cluster.arrive` | `arrive w o ph` | `w` releases phase `ph` of `o` |
| `try_wait`/`test_wait` True, `barrier.cluster.wait`, waiting `bar.sync` | `acquire t o ph` | `t` acquires phase `ph` of `o` |
| `cp.async.mbarrier.arrive` | `cpArrive a js o ph` | `dst a` acquires each job of `js`, then releases phase `ph` of `o` |
| `bar.sync`, `__syncthreads` of every participant | `bar o ts` | rendezvous of the threads `ts` |
| `fence.proxy.async` | `proxyFence t` | fences generic to async and async to generic |
| `mbarrier.init`, `expect_tx`, `try_wait` False, `.relaxed` arrive or wait, `elect.sync`, votes, `fence.sc` | `quiet w k` | none |

Happens-before is the core's `HB`: the transitive closure of program order (two events sharing an
agent; a rendezvous is on every member's) and of release to acquire of one phase of one object.
An access at `i` is visible at an access at `j` (`Vis`) when the core's `Ordered` orders them at
their proxies: by happens-before at one proxy, or by happens-before to a fence from the first's
proxy to the second's and from that fence on. That is the causality order of 8.9.5 restricted to
the edges the events record, with proxy-preserved base causality order across proxies.

The issue orders the thread's earlier operations before the copy's reads only (`src j`). The copy's
writes and its completion (`dst j`) are not ordered after them, because 8.9.1.1 says the
complete-tx of a bulk copy "is ordered only with respect to the memory operations performed by the
same asynchronous instruction, and in particular it does not transitively establish ordering with
respect to prior instructions from the issuing thread". In a transitive happens-before, an edge
from the thread to the copy's writes would carry the thread's earlier stores to every reader of
the completion. Dropping that edge is conservative: a read of the thread before the issue that
the copy's write of the same byte follows is a race here, though PTX orders it.

## What a read may return

Values are given by position: `wr i ℓ` is the byte the access at `i` writes at byte `ℓ`, `rd j ℓ`
the byte the access at `j` reads, and `m₀ ℓ` the byte before the trace. The read at `j` of `ℓ` may
return `x` (`Sees`) in three cases:

1. a write of `ℓ` at another position is visible neither way: any `x` (a race; LangRef's `undef`
   for a racing load, read as any byte);
2. else a write of `ℓ` visible at `j`, and hidden by no write of `ℓ` visible after it and before
   `j`, wrote `x`;
3. else no write of `ℓ` is visible at `j`, and `x = m₀ ℓ`.

An assignment `rd` is consistent (`Consistent`) when every read returns a byte it may return.
Sequential consistency (`SC`) is that every read returns `scVal`: the byte of the last write of
`ℓ` before `j` in the trace (`lastW`), else `m₀ ℓ`.

## What is proved

For every machine, trace, initial bytes and written bytes:

* `sees_scVal`, `SC.consistent`, `consistent_scVal`: the sequentially consistent byte is always one
  a read may return, so sequential consistency is consistent and a consistent assignment exists.
  Proof: if the last write before `j` is visible at `j`, no write between hides it (each would be
  after it in the trace, and none is a write of `ℓ`); if it is not visible, case 1 holds (it is not
  after `j`, so `j` is not visible at it); with no write before `j`, none is visible at `j`.
* `Synced.of_not_racy`: a trace with no race in the core's sense (`Racy`) and no pair of accesses
  the machine exempts is synced (`Synced`: every two accesses sharing a byte, one of which writes,
  are ordered).
* `Consistent.sc` (DRF-SC): in a synced trace every consistent assignment is the sequentially
  consistent one. Proof: case 1 cannot hold, since every write of `ℓ` and the read are ordered one
  way. In case 2 every write of `ℓ` between the visible write and `j` would be visible at `j` and
  see the visible write, so would hide it; so the visible write is `lastW`'s. In case 3 the last
  write before `j`, if any, would be visible at `j`.
* `Consistent.unique`: in a synced trace two consistent assignments agree at every read. This is
  the determinism statement: a run whose conflicting accesses are all ordered by sync edges has one
  result.
* `exists_consistent_of_race`: when a write of `ℓ` and the read at `j` are visible neither way,
  every byte is the read's value under some consistent assignment.

At the grid (`Grid.consistent_sc`, for every launch, contexts and reachable grid): at every grid
reachable from a race-free start (`Grid.RaceFree`) whose trace has no pair of accesses the grid's
race check exempts, every consistent assignment of its trace is the sequentially consistent one.
The other way holds with no premise (`SC.consistent`). The grid has no asynchronous operation: its
core events are accesses of the one proxy and the rendezvous of a block's barrier.

## Instances and twins (MojoProofTest/MemModel.lean)

* `tma_reads`: thread 0 stores a byte of global buffer 1, runs `fence.proxy.async` and issues a
  bulk copy of it to shared buffer 2 that completes on an mbarrier; thread 1's `try_wait` returns
  True for phase 0 and it loads the copied byte. At every initial and written bytes in which the
  copy writes the byte it read, every consistent assignment has thread 1 read thread 0's byte.
* `tmaNoWait_racy`, `tmaNoWait_open`: without the `try_wait`, the trace is racy and the load may
  return every byte. `tmaNoFence_racy`: without the proxy fence, the trace is racy. `tmaPrior_racy`:
  a store of thread 0 before the issue is not published by the copy's completion.
* `cpWait_reads`: the same through a non-bulk `cp.async`, `cp.async.wait_all` in thread 0 and a
  barrier of threads 0 and 1. `cpNoWait_open`: without the wait the load is open, although the
  barrier orders the two threads.
* `twoAdds_not_racy`, `twoAdds_open`: at the grid's machine, two unordered `atomicrmw add` of one
  byte pass the grid's race check (they are exempt), and the model leaves the second update's read
  open. So the premise on exempt pairs is needed.

## A sound kernel and a recorded run of copies

* `Kernel.Sound.consistent_sc` (MojoProof/Sem/KernelSC.lean): for every sound kernel and every
  admitted address choice and oracle, the launch starts at a grid at which the model allows only
  the sequentially consistent result (`Grid.ModelSC`), at every reachable grid whose trace has no
  exempt pair. MojoProofTest/MemModelGrid.lean: `vadd128_model_sc` at the Triton `vadd128` kernel,
  for every launch, arguments and memory whose known bytes are in range and every choice and
  oracle that `vadd128_safe`'s admission admits; `vadd128_model_sc_at` at one launch of 128
  threads. The exempt-pair premise is not discharged there; it is in the next section.
* `asyncEvs` (MojoProof/Sem/AsyncEv.lean): a recorded run of a thread's copies (operations and
  landings, each copy named by its job number) as events; `wait_group n` acquires the jobs of the
  groups other than the `n` most recent. `land_wait_hb`: on every trace, a job's write, the
  release of its completion, a thread's acquire of it and a later event of that thread put the
  write before the event. MojoProofTest/AsyncEv.lean: a covered copy before `wait_all` is ordered
  before the load (`covRun_hb`, `covRun_not_racy`); its twin, a copy of the newest group that
  `wait_group 1` does not cover, is racy (`uncovRun_racy`), and both recorded runs are runs of
  `Async.Run` (`covRun_run`, `uncovRun_run`).

## Programs without `atomicrmw` (MojoProof/Sem/NoRmw.lean, MojoProof/Sem/ScCmd.lean)

* `Grid.Step.fnsAll`, `Grid.Step.plain`, `Grid.reach_plain`: for every launch and contexts whose
  modules have no `atomicrmw` statement (`Program.noRmw`), every grid step keeps every thread's
  frames on functions without one and keeps every access of the trace without an operation. So
  no trace has an exempt pair (`Grid.Plain.exempt`), and from every start of such a program
  (`Grid.start_exempt`) every reachable grid has none. Every program, kernel, launch, arguments,
  memory, choice and oracle.
* `Kernel.Sound.sc`: every sound kernel of a program with `Program.noRmw` runs in the model's SC
  case with no premise (`Kernel.ModelSC`); `Kernel.Sound.sc_sig` the same from a kernel theorem at
  the core machine `sig`. Every program without `atomicrmw`.
* `model_sc n₁ n₂ …` states `nᵢ.sc` for each named kernel theorem, checking `Program.noRmw` of its
  program by evaluation. MojoProofTest/ModelSC.lean runs it at Modular's five functions
  (`Kernels.vaddIntro_safe`, `Kernels.qrscfNk_safe`, `Kernels.bitonicF_safe`,
  `Kernels.bitonicT_safe`, `Kernels.repeat_safe`, `CumsumSerial.Zero13.k.safe_at`,
  `CumsumSerial.Data13.k.safe_at`), at Triton's (`Triton.vadd128_safe.safe`,
  `Triton.vadd128_safe_at`, `TritonOther.other32_add`, `other16_add`, `otherBf16_add`), at the
  specification theorems (`Kernels.vadd.correct`, `NaiveKernel.correct`,
  `GemvSound.kernel_sound_any`, `GevmSound.kernel_sound`) and at five more footprint families: 21
  corollaries, each covering what its theorem covers. None of these programs has an `atomicrmw`,
  so none keeps the premise; `Triton.vadd128_safe.safe.sc` and `Triton.vadd128_safe_at.sc` are
  `vadd128_model_sc` and `vadd128_model_sc_at` without it.

## Job numbers for `Async` (MojoProof/Sem/AsyncJobs.lean)

* `NAsync`, `NStep`, `NRun`: `Async`'s state and steps with each copy named by its job number
  (`issued`), MojoProof/Sem/Async.lean's definitions unchanged. `NRun.abs`: every numbered run is a
  run of `Async.Run` of its operations, ending at its state with numbers replaced by copies.
* `Async.Run.recorded`: every run of `Async.Run` from `Async.init` is the abstraction of a numbered
  run with the same operations, whose landed jobs name the run's landed copies in order. Every
  run.
* `NRun.wait_landed`: in every numbered run from the start, every job that a `wait_group n`
  acquires in `asyncEvs`'s events (`AJobs.covered`) has landed before the wait. Every run.
  MojoProofTest/AsyncJobs.lean: a run of two copies, a commit and `wait_group 0`, its abstraction
  and the recorded run of `covRun`.

## An mbarrier's phases as events (MojoProof/Sem/MbarEv.lean)

* `mbarEvs`: a recorded run of one mbarrier object (`MbarState.step` of each agent's operation, a
  thread's parity wait, accesses) as events: an arrive-on, expect-tx arrive or complete-tx in
  phase `P` releases `P`; a wait whose parity names the completed phase acquires `P - 1`; the
  issue of `cp.async.mbarrier.arrive` adds no event.
* `mbarEvs_order`: every release of a phase precedes every acquire of it. `mbarEvs_hb`: an access
  before an agent's arrival in phase `ph` happens before every event of a thread after its wait
  acquires `ph`. Every object state and run. MojoProofTest/MbarEv.lean: a write, its arrival,
  thread 1's wait and its read (`done_hb`, `done_not_racy`), and the racy twin without the wait
  (`twin_racy`). The scope of an arrive is not modelled.
* Proxies: a complete-tx by a job's writing side is the completion of a bulk copy, so `mbarEvs`
  gives it the job's landing as a bulk copy (`Ev.land j true`, its implicit async-to-generic proxy
  fence) before its release; a thread's complete-tx (`mbarrier.complete_tx`) gives none, and a
  thread's `fence.proxy.async` label gives `Ev.proxyFence`. So an async-proxy write before the
  phase's completion reaches a generic-proxy read after the wait only through one of these fences.
  `mbarEvs_order` and `mbarEvs_hb` hold for every object that is not a job's completion.
  MojoProofTest/MbarProxy.lean, one run each: a bulk copy's write read after the completed phase
  (`bulk_not_racy`) and without the wait (`bulkNoWait_racy`); a thread's async-proxy write with
  its own complete-tx, racy without a fence although the phase orders it (`thr_racy`), and not
  racy with `fence.proxy.async` before the complete-tx (`thrFence_not_racy`).

## Not proved

* Nothing ties the events to MojoProof/Sem/Thread.lean's steps (every run of `Async.Run` has a
  numbered run, `Async.Run.recorded`, but the grid does not run `Async`). That the grid's
  one memory gives each load `scVal` of its trace is by the construction of `Grid.Step`, not
  proved (T13).
* The phase of an `arrive` or `acquire` is the trace's label. `mbarEvs` ties the label to
  `MbarState`'s phases for one object's recorded run; the grid does not run mbarriers, so a grid
  trace's label is not tied to them.
* The atomicity of read-modify-writes (exempt pairs), coherence order between unordered writes,
  scopes, and the edges of atomics' orderings and of `fence.sc` are not modeled. Every missing edge
  makes the model weaker (more races, more allowed values), not stronger.
