module

public import GPUCore.Registry.Docs

/-!
# Reading entries of the registry

The registry entries whose evidence is a reading (REDESIGN.md section 2, the tier `reading`): our
reading of quoted vendor text, which `#footprint` prints wherever a statement's proof reaches a
clause that carries it. Each quote is at most two sentences of the pinned text, which
`scripts/gpucore_quotes.py check` finds, as for the stated entries of `GPUCore.Registry.NVIDIA`.

* `R-MIXED-RAW` (REDESIGN.md 4.1): PTX ISA 9.5 §8.7.2's "a PTX program contains one or more
  mixed-size data-races", read over the raw executions of the contract at a numeric
  interpretation rather than over every candidate. It is the applicability of `Contract.raw`
  (GPUCore/Contract.lean), the clause `Contract.NoRawMixedRace`.
* The readings of GPUCore/PTX95.lean (LANES.md A8): `R-RMW-SERIAL` (the surviving atomicity of
  §8.7.2), `R-SAMEADDR` (§8.9.5's "the same address"), `R-BAR-PHASE` (§8.9.4's "the same
  barrier"), `R-CAUSALITY-SHAPE` (§8.9.5's causality order under `CausalityShape`),
  `R-FENCE-SC-BASE` (§8.10.2 over base causality) and `R-NTA-SYNTACTIC` (§8.10.4 over a syntactic
  dependency relation), and `R-INIT-WRITE` (§8.2.6's initial write W0, which a candidate does not
  represent: a read with no reads-from source reads it, and it precedes every write of its byte
  in coherence).
* `R-MBAR-VALID` (REDESIGN.md 3.4, LANES.md A8): §9.7.15.16.19's valid phases of an mbarrier
  wait, read as the fault `mbarLag` of GPUCore/PTXBar.lean.
* `R-AMD-PARTICIPATES` (LANES.md A8): the barrier-participates-in relation
  of LLVM's AMDGPU barrier model, which the model leaves non-deterministic, read as the phase that
  each wait of GPUCore/AMDBar.lean waits for.
* `R-TMEM-EXCL-TARGET` (LANES.md A8, BUGS.md B119): §9.7.18.7.1's column range of an exclusive
  Tensor Memory allocation, read with the target's maximum as a parameter of the program of
  GPUCore/PTXAlloc.lean, and Table 58's sm_107 against the support list of `.exclusive`.
* `R-FABRIC-ARRIVE`, `R-FABRIC-GROUP` and `R-FABRIC-PENDING` (LANES.md A8, BUGS.md B119, shift
  97): the fabric submit groups of §9.7.11.5.5-6 in GPUCore/PTXFabric.lean, the thread's arrive
  at its mbarrier as the phase advance, `fabric.submit.commit_group` as a submit, and when a
  group is pending without a model of completion.
* `R-STORAGE-DURATION` and `R-XCTA-DEVICE` (the second): CUDA
  §5.9.2's device.threads.4 condition of R-MEMFAIR-XCTA, an object without automatic storage
  duration, read per word; and this library's policy of applying R-MEMFAIR-XCTA on device memory
  only, which no vendor sentence states.
* `R-TMEM-EXCL-OWNER` (BUGS.md R97-F2): §9.7.18.7.1's exclusive allocation, with a
  `tcgen05.alloc` without `.exclusive` of the CTA that holds it read as a fault, not as blocking.
-/

@[expose] public section

namespace GPUCore.Registry

/-- The registry entry `R-MIXED-RAW` (kind `mem`, a reading, active, direction `reading`): PTX
ISA 9.5 §8.7.2 withdraws the axioms from a program that "contains" a mixed-size data race, and
this entry reads "contains" over the raw executions, the candidates that satisfy the contract's
clauses and are numerically admissible at the interpretation in use, where the default PTX
contract reads it over every candidate (REDESIGN.md 4.1). The raw reading is the narrower
condition, so it applies to more programs; a statement that uses it prints it. -/
def r_mixed_raw : Entry :=
  { id := "R-MIXED-RAW", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.7.2", "The axioms in the memory consistency model do not apply if a PTX program contains one or more mixed-size data-races. But these axioms are sufficient to describe the behavior of a PTX program with only uniform-size data-races."⟩]
      "A PTX program contains a mixed-size data race when one of its raw executions at the numeric interpretation in use (a candidate that satisfies the clauses and is numerically admissible) has one, rather than when any candidate has one." }

/-- The registry entry `R-RMW-SERIAL` (kind `mem`, a reading, active, direction `reading`): PTX
ISA 9.5 §8.7.2's serial atomics, read on a candidate as: two distinct overlapping read-modify-write
operations whose scopes include each other's threads, on memory of one kind, are ordered by
coherence, the later one reads no byte of the earlier's from a write that precedes the earlier in
coherence or from the initial value, and the earlier one reads no byte from the later one or from a
write that the later one precedes in coherence (GPUCore/PTX95.lean, `PTX.Cand.RmwSerial`, the
surviving law `rmwAtomic`). -/
def r_rmw_serial : Entry :=
  { id := "R-RMW-SERIAL", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.7.2", "In any program with or without mixed-size data-races, the following property holds for every pair of overlapping atomic operations A1 and A2 such that each specifies a scope that includes the other: Either the read-modify-write operation specified by A1 is performed completely before A2 is initiated, or vice versa."⟩]
      "Two distinct overlapping read-modify-write operations whose scopes include each other's threads are related in coherence order, the later one reads no byte that it shares with the earlier one from a write that precedes the earlier one in coherence order or from the initial value, and the earlier one reads no byte from the later one or from a write that the later one precedes in coherence order." }

/-- The registry entry `R-INIT-WRITE` (kind `mem`, a reading, active, direction `reading`): PTX
ISA 9.5 §8.2.6's hypothetical initial write W0 of each byte, which a candidate does not represent
as an event, read as: a read of a byte with no reads-from source for it reads W0, and W0 precedes
in coherence every write of that byte, so such a read reads from before every write of the byte
(GPUCore/PTX95.lean, `PTX.Cand.ReadsInit` and `PTX.Cand.ReadsBefore`). -/
def r_init_write : Entry :=
  { id := "R-INIT-WRITE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.2.6", "Each byte in memory is initialized by a hypothetical write W0 executed before starting any thread in the program."⟩]
      "A read of a byte that has no reads-from source for it reads the initial write W0 of the byte, and W0 precedes in coherence order every write of that byte." }

/-- The registry entry `R-SAMEADDR` (kind `mem`, a reading, active, direction `reading`): PTX ISA
9.5 §8.9.5's proxy-preserved base causality order, with "performed to the same address" read as
"overlap in at least one byte through one view" and "aliases" as "overlap in at least one byte
through two views" (`PTX.Label.view`, `PTX.Label.Alias`, `PTX.Cand.PPBase`). -/
def r_sameaddr : Entry :=
  { id := "R-SAMEADDR", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.9.5", "A memory operation X precedes a memory operation Y in proxy-preserved base causality order if X precedes Y in base causality order, and: X and Y are performed to the same address, using the generic proxy, or X and Y are performed to the same address, using the same proxy, and by the same thread block, or X and Y are aliases and there is an alias proxy fence along the base causality path from X to Y."⟩]
      "Two memory operations are performed to the same address when their bytes overlap and they access them through one view, and are aliases when their bytes overlap and they access them through two views." }

/-- The registry entry `R-BAR-PHASE` (kind `mem`, a reading, active, direction `reading`): PTX ISA
9.5 §8.9.4's barrier synchronization, with "the same barrier" read as one phase of one barrier of
one CTA, and `bar.sync` and `bar.red` read as an arrive followed in program order by a wait: an
arrive synchronizes with every wait of the same barrier, phase and CTA (`PTX.Cand.BarSW`). -/
def r_bar_phase : Entry :=
  { id := "R-BAR-PHASE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.9.4", "A bar{.cta}.sync or bar{.cta}.red or bar{.cta}.arrive operation synchronizes with a bar{.cta}.sync or bar{.cta}.red operation executed on the same barrier."⟩]
      "The same barrier is one phase of one barrier of one CTA; bar.sync and bar.red are an arrive followed in program order by a wait, and an arrive synchronizes with each wait of its barrier, phase and CTA." }

/-- The registry entry `R-CAUSALITY-SHAPE` (kind `mem`, a reading, active, direction `reading`):
PTX ISA 9.5 §8.9.5's causality order, with the step before the final proxy-preserved base
causality path read as observation order or from-reads (`CausalityShape.rfFr`), or as observation
order, coherence or from-reads (`CausalityShape.rfCoFr`), the two shapes of LANDSCAPE.md:700
(`PTX.Cand.Cause`). -/
def r_causality_shape : Entry :=
  { id := "R-CAUSALITY-SHAPE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.9.5", "Causality order combines base causality order with some non-transitive relations as follows: An operation X precedes an operation Y in causality order if: X precedes Y in proxy-preserved base causality order, or For some operation Z, X precedes Z in observation order, and Z precedes Y in proxy-preserved base causality order."⟩]
      "The step from X to Z is observation order or from-reads under the shape rfFr, and observation order, coherence order or from-reads under the shape rfCoFr." }

/-- The registry entry `R-FENCE-SC-BASE` (kind `mem`, a reading, active, direction `reading`): PTX
ISA 9.5 §8.10.2 read over base causality order rather than causality order (LANDSCAPE.md:700,
`FenceSCBase.base`; `PTX.Cand.FenceSCAx` at `PTX.Cand.Base`). -/
def r_fence_sc_base : Entry :=
  { id := "R-FENCE-SC-BASE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.10.2", "Fence-SC order cannot contradict causality order. For a pair of morally strong fence.sc operations F1 and F2, if F1 precedes F2 in causality order, then F1 must precede F2 in Fence-SC order."⟩]
      "Causality order is read as base causality order, which relates fences; proxy-preserved base causality order relates memory operations only." }

/-- The registry entry `R-NTA-SYNTACTIC` (kind `mem`, a reading, active, direction `reading`): PTX
ISA 9.5 §8.10.4 read over a syntactic dependency relation, as Dat3M does (`NTA.syntactic`;
`PTX.Cand.NoThinAir .syn`). -/
def r_nta_syntactic : Entry :=
  { id := "R-NTA-SYNTACTIC", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "8.10.4", "Values may not appear “out of thin air”: an execution cannot speculatively produce a value in such a way that the speculation becomes self-satisfying through chains of instruction dependencies and inter-thread communication."⟩]
      "The chains of instruction dependencies are those of a syntactic dependency relation of the candidate: no cycle of syntactic dependencies and reads-from." }

/-- The registry entry `R-MBAR-VALID` (kind `isa`, a reading, active, direction `reading`): PTX
ISA 9.5 §9.7.15.16.19 makes `mbarrier.test_wait` and `mbarrier.try_wait` valid only for the current
incomplete phase and the immediately preceding one and names no consequence of any other use; this
entry reads a test by a waiter for a phase two or more phases before the current one as a fault,
`mbarLag`, a conservative refusal rather than stated undefined behaviour (REDESIGN.md 3.4;
GPUCore/PTXBar.lean, `PTXBar.MbarLag`). -/
def r_mbar_valid : Entry :=
  { id := "R-MBAR-VALID", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.15.16.19", "The test_wait and try_wait operations are valid only for : the current incomplete phase, for which waitComplete returns False. the immediately preceding phase, for which waitComplete returns True."⟩]
      "A waiter tracks the phase it waits for as a software epoch; a test or wait for an epoch two or more phases before the mbarrier's current phase is refused as the fault mbarLag, since its parity names the current or the immediately preceding phase instead." }

/-- The registry entry `R-AMD-PARTICIPATES` (kind `isa`, a reading, active, direction
`reading`): AMDGPUExecutionSynchronization.md leaves barrier-participates-in non-deterministic
(its footnote 0); this entry reads it as the choice of GPUCore/AMDBar.lean, where a wait waits for
the first phase of its barrier object at or after the phase of its thread's last arrive at the
object (the current phase, if the thread has not arrived) and after every phase an earlier wait of
its thread at the object waited for, and the arrives and drops of that phase participate in the
wait once it completes (`AMDBar.AmdState.waitPhase`). The clause
`AMDBar.ArriveThenDrop` carries it, since which waits an arrive participates in decides a barrier
drop race. -/
def r_amd_participates : Entry :=
  { id := "R-AMD-PARTICIPATES", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨llvm, "Barrier-participates-in", "The definition of barrier-participates-in (in its current state) is non-deterministic and will be improved in the future: Within a valid execution, there may be multiple ways to build barrier-participates-in, however there is only one way to build it that also satisfies all other relations and constraints that depend on barrier-participates-in and relations derived from it."⟩]
      "A barrier wait waits for the first phase of its barrier object that is at or after the phase of its thread's last arrive at the object, or the current phase if the thread has not arrived at it, and after every phase that an earlier wait of its thread at the object waited for; the arrives and drops of that phase barrier-participate-in the wait once the phase completes. Barrier phase separation and the other dependent constraints are not checked." }

/-- The registry entry `R-TMEM-EXCL-TARGET` (kind `isa`, a reading, active, direction `reading`):
PTX ISA 9.5 §9.7.18.7.1, the most columns that a `tcgen05.alloc.exclusive` may take is the
target's maximum, which a program of GPUCore/PTXAlloc.lean gives as its parameter
(`PTXAlloc.PermitProg`). Table 58 gives 512 on sm_100, sm_103 and sm_110 and 576 on sm_107, and
the text gives 512 on sm_100f and 576 on sm_107f; the support list of `.exclusive` names the
families of sm_100f and sm_110f only. The text does not say whether sm_107f is in the family of
sm_100f (other support lists name sm_107f apart), so the two sources disagree, or may, about
sm_107; the machine checks no target's support of `.exclusive`. The clause `PTXAlloc.ExclCols`
carries it. -/
def r_tmem_excl_target : Entry :=
  { id := "R-TMEM-EXCL-TARGET", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.18.7.1", "Exclusive (.exclusive) sm_100, sm_103, sm_110 -> 512 sm_107 -> 576"⟩,
      ⟨ptx, "9.7.18.7.1", "Qualifier .exclusive supported on following family-specific architectures: sm_100f or higher in the same family sm_110f or higher in the same family"⟩]
      "The most columns that an exclusive allocation may take on the target is a parameter of the program, 512 on sm_100, sm_103 and sm_110 and 576 on sm_107 by Table 58. The support list of .exclusive names only the families of sm_100f and sm_110f, and the text does not say whether sm_107f is in either; which targets support .exclusive is not checked." }

/-- The reading entry `R-FABRIC-ARRIVE` (kind `isa`, a reading): the mbarrier phase
that tracks a thread's fabric operations, before whose advance PTX-9.7.11.5.5-SUBMIT-PHASE has the
thread submit them, read as the thread's own arrive at that mbarrier, as §9.7.11.3 orders the
steps. The clause `PTXFabric.ArriveUnsubmitted` carries it. -/
def r_fabric_arrive : Entry :=
  { id := "R-FABRIC-ARRIVE", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.11.3", "Each thread submits the fabric operations before the associated mbarrier phase completes. Threads arrive-on and expect-tx at the mbarrier phase to ensure it advances once the fabric operations complete."⟩]
      "A thread that arrives at the mbarrier that tracks its fabric operations while one of them is not submitted is read as the undefined behavior of submitting after the phase advances: the phase may advance at the arrive. A thread's fabric operations are read as tracked by one mbarrier, at which the thread arrives; other threads' arrivals and the transaction count are not modelled." }

/-- The reading entry `R-FABRIC-GROUP` (kind `isa`, a reading, round 97, rewritten at round 98
for audit 97 F1): `fabric.submit.commit_group` read as submitting every fabric operation that the
thread issued before it and had not submitted, which are the operations of the group it starts,
as the example of §9.7.11.5.6 submits with it alone; an operation that a plain `fabric.submit`
submitted is in no group, as these operations have no effect on operations already submitted. The
clauses `PTXFabric.commit`, `PTXFabric.submitPlain` and `PTXFabric.GroupOp.toFabric` carry it. -/
def r_fabric_group : Entry :=
  { id := "R-FABRIC-GROUP", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.11.5.5", "Instruction fabric.submit.commit_group starts a new fabric submit group, tracking the submit of all prior fabric operations issued by the current thread before the fabric.submit.commit_group."⟩,
      ⟨ptx, "9.7.11.5.6", "// Wait for all prior fabric submit groups before arriving at the mbarrier."⟩,
      ⟨ptx, "9.7.11.5.5", "These operations have no effect on fabric operations that have already been submitted."⟩]
      "fabric.submit.commit_group submits every fabric operation that the thread issued before it and had not submitted, as fabric.submit does, and starts a new fabric submit group, whose operations are those it submits; the text does not say outright that it submits, and the example of fabric.wait submits its fabric operations with fabric.submit.commit_group alone before it arrives at the mbarrier. An operation that a plain fabric.submit (or an earlier fabric.submit.commit_group) submitted is in no later group, as these operations have no effect on fabric operations that have already been submitted: an operation that a plain fabric.submit submitted is in no fabric submit group at all. A group with no fabric operation is a group." }

/-- The reading entry `R-FABRIC-PENDING` (kind `isa`, a reading, round 97, rewritten at round 98
for audit 97 F1): PTX-9.7.11.5.5-GROUP-WAIT read as an obligation on every fabric operation the
thread issued, to be in a fabric submit group that it committed and that a wait completed before
it arrives, and when a group is pending, with no model of completion. The clauses
`PTXFabric.afterWait` and `PTXFabric.Pending` carry it. -/
def r_fabric_pending : Entry :=
  { id := "R-FABRIC-PENDING", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.11.5.6", "For example, when N is 0, the executing thread waits on all the prior fabric submit groups to complete."⟩,
      ⟨ptx, "9.7.11.5.6", "// Wait for all prior fabric submit groups before arriving at the mbarrier."⟩]
      "A fabric submit group is pending from its fabric.submit.commit_group until a later fabric.wait.sync_restrict::read N of the same thread after which N or fewer newer groups are committed; completion is not modelled, so a group that may have completed is read as pending until such a wait, and the wait never blocks for ever. PTX-9.7.11.5.5-GROUP-WAIT is read as an obligation on every fabric operation that the thread issued, fetching or not: when the thread arrives at the mbarrier that tracks its fabric operations, each must be in a group that the thread committed and that is no longer pending. A thread that arrives while a group it committed is pending, even one with no fabric operation, or after a plain fabric.submit submitted one of its operations, which is in no group (R-FABRIC-GROUP), is read as the undefined behavior of the sentence. The weaker reading, under which the sentence binds only a program that waits with fabric.wait.sync_restrict::read, so that a plain fabric.submit before the arrive suffices as in the life of a fabric operation of 9.7.11.3, which names no group, is not taken: it exempts a thread that commits no group, and the machine flags that thread's arrive." }

/-- The reading entry `R-TMEM-EXCL-OWNER` (kind `isa`, a reading, active, direction `reading`,
round 98 for audit 97 F2): PTX ISA 9.5 §9.7.18.7.1, a `tcgen05.alloc` without `.exclusive` of the
CTA that holds the live exclusive allocation, read as the undefined behavior of a second live
allocation (the fault `tmem .exclusiveNotSole`), not as blocking. The text blocks an exclusive
allocation until no other allocation is live and keeps other CTAs from allocating, and does not
say what the holder's own allocation without `.exclusive` does. The clause `PTXAlloc.OwnAlloc`
carries it. -/
def r_tmem_excl_owner : Entry :=
  { id := "R-TMEM-EXCL-OWNER", kind := "isa", status := .active, dir := "reading",
    ev := .reading [⟨ptx, "9.7.18.7.1", "No other allocation may exist at the same time as an exclusive allocation."⟩,
      ⟨ptx, "9.7.18.7.1", "An exclusive allocation operation blocks until there is no other live allocation. Until the sole live allocation is deallocated, no other CTA may allocate, whether exclusively or nonexclusively."⟩]
      "A tcgen05.alloc without .exclusive by the CTA that holds the live exclusive allocation is read as making a second live allocation, which may not exist at the same time as the exclusive one, and so as undefined behavior; it does not block. The text blocks an exclusive allocation until there is no other live allocation, whichever CTA holds it, and keeps every other CTA from allocating until the sole allocation is freed, but does not say what the holder's own allocation without .exclusive does. The other reading, that it blocks as a tcgen05.alloc whose Tensor Memory is not available, is not taken: under .cta_group::1 one warp of the CTA performs its allocations and deallocations, so nothing would free the exclusive allocation and the allocation would block for ever, and the program would be stuck with no fault where this reading flags it." }

/-- The registry entry `R-KICK-ENABLED` (kind `prog`, a reading, active, direction `reading`):
CUDA Programming Guide 13.5 §5.9.3's kick, read as binding only while some device thread of the
program is runnable or launchable (REDESIGN.md 6.1): the text cannot oblige progress when no
device thread can step. `ProgressModel.KickFair` (GPUCore/Progress.lean) has this guard, and the
kick clauses of GPUCore/ProgressModels.lean carry the entry. -/
def r_kick_enabled : Entry :=
  { id := "R-KICK-ENABLED", kind := "prog", status := .active, dir := "reading",
    ev := .reading [⟨cuda, "5.9.3", "A CUDA API call shall eventually either return or ensure at least one device thread makes progress."⟩]
      "The kick of a pending API call obliges a later device step only at a prefix where some device thread of the program is runnable or launchable." }

/-- The registry entry `R-MEMFAIR-XCTA` (kind `mem`, a reading, active, direction `reading`):
eventual visibility of a store to an awaited word across CTAs, beyond the same-block case that CUDA
Programming Guide 13.5 §5.9.2 states by Execution.Model.Device.0 and PTX ISA 9.5 §8.6.1's
cross-proxy case (REDESIGN.md 6.2 and 6.4). CUDA states thread progress and, for memory, only that
example, so a statement that needs cross-CTA visibility names this reading. -/
def r_memfair_xcta : Entry :=
  { id := "R-MEMFAIR-XCTA", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨cuda, "5.9.2", "Outcome: grid eventually terminates per device.threads.4 because the atomic object does not have automatic storage duration."⟩]
      "A store to a non-automatic object awaited by a device thread of another CTA eventually becomes visible to it: co ∪ fr is prefix-finite on every awaited word, not only on the words one block awaits." }

/-- The registry entry `R-STORAGE-DURATION` (kind `mem`, a reading, active, direction `reading`;
audit 104 F7, the second): the condition of R-MEMFAIR-XCTA as CUDA Programming Guide 13.5 §5.9.2
states it, device.threads.4's atomic read of an object that does not have automatic storage
duration. The guide does not say which allocations hold such objects, nor that their stores become
visible across CTAs; the condition is read per awaited word, as the observations' `automatic`
(`CudaObs.automatic` and `CudaObs.xctaWord_static` of GPUCore/ProgressModels.lean), not as a
memory kind. The same-block rule of Execution.Model.Device.0, whose outcome cites the same
condition, asks it in the same way (`CudaObs.blockAtomic_static`). -/
def r_storage_duration : Entry :=
  { id := "R-STORAGE-DURATION", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨cuda, "5.9.2", "perform a synchronization operation or an atomic read operation except if the designated object has automatic storage duration."⟩]
      "An awaited word meets R-MEMFAIR-XCTA's condition only if the object it designates does not have automatic storage duration; which words do is observed per word (CudaObs.automatic), whatever their memory kind." }

/-- The registry entry `R-XCTA-DEVICE` (kind `mem`, a reading, active, direction `reading`;
audit 104 F7, the second; D73): a policy of this library, not a condition of the guide, which
names no memory kind: R-MEMFAIR-XCTA is applied only to awaited words in device memory
(`MemKind.device`, `XctaDevice` of GPUCore/ProgressModels.lean), so words in every other memory
kind get no cross-CTA fairness from it. No vendor sentence states it, so the basis is empty. -/
def r_xcta_device : Entry :=
  { id := "R-XCTA-DEVICE", kind := "mem", status := .active, dir := "reading",
    ev := .reading []
      "Policy, not source: R-MEMFAIR-XCTA is applied only to words in device memory (MemKind.device). The guide's condition is storage duration (R-STORAGE-DURATION), and it names no memory kind." }

/-- The registry entry `R-PTX-PROGRESS` (kind `prog`, a reading, active, direction `reading`): the
thread progress of hand-written PTX, which the PTX ISA does not state, read as inherited from CUDA
C++'s (CUDA Programming Guide 13.5 §5.9.2; REDESIGN.md 6.2's `ptxReading`): once a device thread
progresses, every device thread of its cluster is guaranteed. -/
def r_ptx_progress : Entry :=
  { id := "R-PTX-PROGRESS", kind := "prog", status := .active, dir := "reading",
    ev := .reading [⟨cuda, "5.9.2", "If it is part of a Cooperative Grid, all device threads in its grid shall eventually make progress. Otherwise, all device threads in its thread-block cluster shall eventually make progress."⟩]
      "A PTX program's device threads get the progress CUDA C++ states for its device threads: once one progresses, every device thread of its cluster (its grid, if cooperative) is guaranteed." }

/-- The registry entry `R-MINIMAL` (kind `prog`, a reading, active, direction `reading`): minimal
progress for Vulkan, which states nothing about progress between invocations (REDESIGN.md 6.2's
`vulkan`): work that can run does when nothing else does. The pinned Vulkan memory model appendix
has no sentence on progress, so the basis is empty. -/
def r_minimal : Entry :=
  { id := "R-MINIMAL", kind := "prog", status := .active, dir := "reading",
    ev := .reading []
      "Vulkan guarantees no invocation; read as minimal progress only: a launchable invocation does not wait forever while nothing else runs." }

/-- The registry entry `R-HSA-PROGRESS` (kind `prog`, a reading, active, direction `reading`):
REDESIGN.md 6.2's `hsa` and its AMD table's row "the lowest-ID incomplete workgroup of the oldest
dispatch is active | `hsa` | stated for HSA; reading for AMD hardware; void under
reverse_dispatch_order | SysArch §2.11": every work-item of the lowest-ID incomplete work-group of
the oldest dispatch is guaranteed, nothing under reverse_dispatch_order, and memory fairness holds
for special operations only. The HSA text is not pinned (no HSA document is on the box), so the
basis is empty and the row is read as REDESIGN.md gives it. -/
def r_hsa_progress : Entry :=
  { id := "R-HSA-PROGRESS", kind := "prog", status := .active, dir := "reading",
    ev := .reading []
      "The lowest-ID incomplete work-group of the oldest dispatch is active (HSA SysArch §2.11, as REDESIGN.md cites it; the text is not pinned): every work-item of it is guaranteed. Stated for HSA, read for AMD hardware, void under reverse_dispatch_order; memory fairness holds only for the words of special operations." }

/-- The registry entry `R-OBE` (kind `prog`, a reading, active, direction `reading`): the
occupancy-bound execution model of Sorensen et al. (PACMPL 5, OOPSLA 2021; REDESIGN.md 6.2's
`obe n`): once a work-group has started, every thread of it is guaranteed, and `n` work-groups are
co-resident (RES-OCC(n), co-residency from occupancy, a reading in REDESIGN.md's table), so while
fewer than `n` work-groups have started and not completed, every thread whose dependencies are
done is guaranteed. The paper reports it refuted on Apple A12 and A14 by an Apple-supplied mutex
test; it is not pinned, so the basis is empty. -/
def r_obe : Entry :=
  { id := "R-OBE", kind := "prog", status := .active, dir := "reading",
    ev := .reading []
      "Once a work-group has started, every thread of it is guaranteed, and n work-groups are co-resident: while fewer than n work-groups have started and not completed, every thread whose dependencies are done is guaranteed (occupancy-bound execution); refuted on Apple A12 and A14 by Sorensen et al." }

/-- The registry entry `R-LOBE` (kind `prog`, a reading, active, direction `reading`): the linear
occupancy-bound execution model of Sorensen et al. (PACMPL 5, OOPSLA 2021; REDESIGN.md 6.2's
`lobe`): once a work-group has started, it and every work-group before it in launch order are
guaranteed. The paper's abstract says Apple and ARM GPUs do not support it; it is not pinned, so
the basis is empty. -/
def r_lobe : Entry :=
  { id := "R-LOBE", kind := "prog", status := .active, dir := "reading",
    ev := .reading []
      "Once a work-group has started, it and every work-group before it in launch order are guaranteed (linear occupancy-bound execution); Sorensen et al. report that Apple and ARM GPUs do not support it." }

/-- The reading entries of this module, in their order. -/
def readings : List Entry := [r_mixed_raw, r_rmw_serial, r_sameaddr, r_bar_phase,
  r_causality_shape, r_fence_sc_base, r_nta_syntactic, r_mbar_valid, r_init_write,
  r_amd_participates, r_tmem_excl_target, r_fabric_arrive, r_fabric_group, r_fabric_pending,
  r_tmem_excl_owner, r_kick_enabled, r_memfair_xcta, r_storage_duration, r_xcta_device,
  r_ptx_progress, r_minimal, r_hsa_progress, r_obe, r_lobe]

end GPUCore.Registry
