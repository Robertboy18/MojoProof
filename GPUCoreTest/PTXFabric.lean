module

public import GPUCore.PTXFabric

/-!
# The fabric fault of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXFabric.lean: two-thread
programs that trigger the fault `fabricAfterExit` and ones that show no fault, each decided by
`decide`.

* `late`: thread 0 issues a fabric operation and submits it; thread 1 submits and then issues
  one, which it does not submit before it exits.
* `submitted`: each thread submits its fabric operations, the second after two of them.
* `fetchOnly`: thread 1 submits a non-fetching fabric operation with
  `fabric.submit.op_restrict::fetching` only; `fetchSubmitted`, where each thread submits its
  fetching operations with either submit and its other ones with `fabric.submit`, shows no fault.
* `#footprint` of `PTXFabric.fabricSched`.
* Fabric submit groups (BUGS.md B119), over `PTXFabric.groupSched`: `arriveFirst`
  triggers `fabricArriveUnsubmitted`; `waitOne` (one group still pending after
  `fabric.wait.sync_restrict::read 1`) and `noWait` trigger `fabricArrivePending`, and `waited`
  shows no fault; `groupLate` triggers `fabricAfterExit`; `example956`, the example of PTX ISA 9.5
  §9.7.11.5.6 followed by the arrive, shows no fault.
* Audit 97 F1: `plainSubmit`, the review's program, and `submitArrive`, where every
  operation is submitted with a plain `fabric.submit` before the arrive, and `bareThenGroup`, where
  a later group and wait do not take in an operation submitted before them, trigger
  `fabricArrivePending`; `commitWait` (one group, `fabric.wait.sync_restrict::read 0`, then the
  arrive) shows no fault.
* The direct check: `PTXFabric.triggers_iff_unsubmitted` at `late` and at `wideLate`,
  and `PTXFabric.faultFree_iff_submitted` at `submitted` and at `wideSubmitted`, four threads with
  too many schedules for `decide` over the machine; `mem_schedules` at two schedules.
* The threads of the group machine: `PTXFabric.triggers_iff_thread` at `arriveFirst`
  (no `fabricArrivePending`) and at `wideGroup` (`fabricArrivePending`), and
  `PTXFabric.faultFree_iff_thread` at `wideWaited` and at `wideGrouped`, four threads with too many
  schedules for `decide` over the machine, decided over the threads; `#footprint` of
  `PTXFabric.groupSched` and of `PTXFabric.triggers_iff_thread` (R-FABRIC-ARRIVE, R-FABRIC-GROUP
  and R-FABRIC-PENDING are printed as readings), and `#lint_strata` of the eight `@[stratum U]`
  declarations.
-/

@[expose] public section

namespace GPUCore.Tests.PTXFabric

open GPUCore.PTXFabric

/-- **Triggers.** Thread 0 issues a fabric operation and submits it; thread 1 runs
`fabric.submit` first and then issues a fabric operation that it does not submit. -/
def late : FabricProg := ⟨[[.fabric, .submit], [.submit, .fabric]], ()⟩

/-- `late` triggers `fabricAfterExit`. -/
theorem late_triggers : late.Triggers .fabricAfterExit := by decide

/-- **No fault.** Thread 0 issues a fabric operation and submits it; thread 1 issues two and
submits both with one `fabric.submit`. -/
def submitted : FabricProg := ⟨[[.fabric, .submit], [.fabric, .fabric, .submit]], ()⟩

/-- `submitted` shows no fault. -/
theorem submitted_faultFree : submitted.FaultFree := by decide

/-! ## `fabric.submit.op_restrict::fetching` -/

/-- **Triggers.** Thread 0 issues a fetching fabric operation and submits it with
`fabric.submit.op_restrict::fetching`; thread 1 issues a non-fetching one and runs only
`fabric.submit.op_restrict::fetching`, which does not submit it. -/
def fetchOnly : FabricProg := ⟨[[.fetch, .submitFetching], [.fabric, .submitFetching]], ()⟩

/-- `fetchOnly` triggers `fabricAfterExit`. -/
theorem fetchOnly_triggers : fetchOnly.Triggers .fabricAfterExit := by decide

/-- **No fault.** Thread 0 issues a fetching fabric operation and submits it with `fabric.submit`;
thread 1 issues a fetching and a non-fetching one, submits the fetching one with
`fabric.submit.op_restrict::fetching` and then both with `fabric.submit`. -/
def fetchSubmitted : FabricProg :=
  ⟨[[.fetch, .submit], [.fetch, .fabric, .submitFetching, .submit]], ()⟩

/-- `fetchSubmitted` shows no fault. -/
theorem fetchSubmitted_faultFree : fetchSubmitted.FaultFree := by decide

/-! ## The clauses that the fault reaches -/

/--
info: footprint of GPUCore.PTXFabric.fabricSched: 1 clause
  GPUCore.PTXFabric.Unsubmitted: PTX-9.7.11.5-FABRIC-EXIT (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXFabric.fabricSched

/-! ## The machine and the direct check -/

/-- `PTXFabric.triggers_iff_unsubmitted` at `late`: the direct check of its threads, by
`decide`, gives `late_triggers`. -/
theorem late_triggers_direct : late.Triggers .fabricAfterExit :=
  triggers_iff_unsubmitted.mpr (by decide)

/-- `PTXFabric.faultFree_iff_submitted` at `submitted`: the direct check of its threads, by
`decide`, gives `submitted_faultFree`. -/
theorem submitted_faultFree_direct : submitted.FaultFree :=
  faultFree_iff_submitted.mpr (by decide)

/-- **Triggers.** Four threads of twelve instructions in all, too many schedules (4 ^ 12) for
`decide` over the machine: the fourth thread issues a fetching operation after its last
`fabric.submit` and does not submit it. -/
def wideLate : FabricProg :=
  ⟨[[.fabric, .submit], [.fetch, .submitFetching], [.fabric, .fetch, .submit],
    [.submitFetching, .fetch, .fabric, .submit, .fetch]], ()⟩

/-- `PTXFabric.triggers_iff_unsubmitted` at `wideLate`, by `decide` over its threads. -/
theorem wideLate_triggers : wideLate.Triggers .fabricAfterExit :=
  triggers_iff_unsubmitted.mpr (by decide)

/-- **No fault.** Four threads of eleven instructions in all, each of which submits what it
issues. -/
def wideSubmitted : FabricProg :=
  ⟨[[.fabric, .submit], [.fetch, .submitFetching], [.fabric, .fetch, .submit],
    [.fetch, .fabric, .submitFetching, .submit]], ()⟩

/-- `PTXFabric.faultFree_iff_submitted` at `wideSubmitted`, by `decide` over its threads. -/
theorem wideSubmitted_faultFree : wideSubmitted.FaultFree :=
  faultFree_iff_submitted.mpr (by decide)

/-- `mem_schedules` (GPUCore/Fault.lean) at a schedule of three steps over two agents. -/
theorem schedule_mem : [1, 0, 1] ∈ schedules 2 3 := mem_schedules.mpr ⟨rfl, by decide⟩

/-- `mem_schedules` at the schedules of `late`: each has `late.size` steps. -/
theorem late_schedule_length : ∀ s ∈ schedules late.code.length late.size, s.length = 4 :=
  fun _ h => (mem_schedules.mp h).1

/-! ## Fabric submit groups -/

/-- **Triggers.** Thread 0 issues a fabric operation and arrives at its mbarrier before it
submits it; thread 1 submits. -/
def arriveFirst : GroupProg := ⟨[[.fabric, .arrive, .submit], [.submit]], ()⟩

/-- `arriveFirst` triggers `fabricArriveUnsubmitted`. -/
theorem arriveFirst_triggers : arriveFirst.Triggers .fabricArriveUnsubmitted := by decide

/-- **Triggers** (round 97 decided that it shows no fault). Each thread issues a fabric
operation, submits it with a plain `fabric.submit`, which puts it in no fabric submit group, and
then arrives at its mbarrier. -/
def submitArrive : GroupProg := ⟨[[.fabric, .submit, .arrive], [.fabric, .submit, .arrive]], ()⟩

/-- `submitArrive` triggers `fabricArrivePending`. -/
theorem submitArrive_triggers : submitArrive.Triggers .fabricArrivePending := by decide

/-- **Audit 97 F1.** One thread issues a fabric operation, submits it with plain `fabric.submit`
(no fabric submit group) and arrives at the mbarrier that tracks it. -/
def plainSubmit : GroupProg := ⟨[[.fabric, .submit, .arrive]], ()⟩

/-- Audit 97 F1 after the fix: `plainSubmit` triggers `fabricArrivePending`, along
its one schedule, and so shows a fault; the machine of round 97 decided that it shows none. -/
theorem plainSubmit_triggers : plainSubmit.Triggers .fabricArrivePending ∧
    plainSubmit.run (groupInit plainSubmit) [0, 0, 0] = some .fabricArrivePending := by decide

/-- **No fault**. One thread issues a fabric operation, commits its group, waits for it
with `fabric.wait.sync_restrict::read 0` and arrives. -/
def commitWait : GroupProg := ⟨[[.fabric, .commitGroup, .wait 0, .arrive]], ()⟩

/-- `commitWait` shows no fault. -/
theorem commitWait_faultFree : commitWait.FaultFree := by decide

/-- **Triggers**. One thread issues a fabric operation and submits it with a plain
`fabric.submit`; then it issues a second one, commits a group, waits for it with
`fabric.wait.sync_restrict::read 0` and arrives. The group does not take in the first operation,
which was submitted before it (R-FABRIC-GROUP). -/
def bareThenGroup : GroupProg :=
  ⟨[[.fabric, .submit, .fabric, .commitGroup, .wait 0, .arrive]], ()⟩

/-- `bareThenGroup` triggers `fabricArrivePending`. -/
theorem bareThenGroup_triggers : bareThenGroup.Triggers .fabricArrivePending := by decide

/-- **Triggers.** Thread 0 issues two fabric operations, each in its own group, waits with
`fabric.wait.sync_restrict::read 1`, which leaves the second group pending, and arrives; thread 1
has no instruction. -/
def waitOne : GroupProg :=
  ⟨[[.fabric, .commitGroup, .fabric, .commitGroup, .wait 1, .arrive], []], ()⟩

/-- `waitOne` triggers `fabricArrivePending`. -/
theorem waitOne_triggers : waitOne.Triggers .fabricArrivePending := by decide

/-- **Triggers.** Thread 0 issues a fabric operation, commits its group and arrives without a
wait; thread 1 issues one and submits it. -/
def noWait : GroupProg := ⟨[[.fabric, .commitGroup, .arrive], [.fabric, .submit]], ()⟩

/-- `noWait` triggers `fabricArrivePending`. -/
theorem noWait_triggers : noWait.Triggers .fabricArrivePending := by decide

/-- **No fault.** Thread 0 issues a fabric operation, commits its group, waits for it with
`fabric.wait.sync_restrict::read 0` and arrives; thread 1 issues one and submits it. -/
def waited : GroupProg := ⟨[[.fabric, .commitGroup, .wait 0, .arrive], [.fabric, .submit]], ()⟩

/-- `waited` shows no fault. -/
theorem waited_faultFree : waited.FaultFree := by decide

/-- **Triggers.** Thread 0 issues a fabric operation and commits its group; thread 1 commits a
group and then issues a fabric operation, which it does not submit before it exits. -/
def groupLate : GroupProg := ⟨[[.fabric, .commitGroup], [.commitGroup, .fabric]], ()⟩

/-- `groupLate` triggers `fabricAfterExit`. -/
theorem groupLate_triggers : groupLate.Triggers .fabricAfterExit := by decide

/-- **No fault.** The example of PTX ISA 9.5 §9.7.11.5.6 (:17854-17869) in one thread: two fabric
operations, each in its own group, `fabric.wait.sync_restrict::read 1`, a third operation in a
third group, `fabric.wait.sync_restrict::read 0`, and then the arrive at the mbarrier. -/
def example956 : GroupProg :=
  ⟨[[.fabric, .commitGroup, .fabric, .commitGroup, .wait 1, .fabric, .commitGroup, .wait 0,
    .arrive]], ()⟩

/-- `example956` shows no fault. -/
theorem example956_faultFree : example956.FaultFree := by decide

/-! ## The threads of the group machine -/

/-- `PTXFabric.triggers_iff_thread` at `arriveFirst`, decided over its threads: no schedule meets
`fabricArrivePending`, as thread 0 meets `fabricArriveUnsubmitted` first and thread 1 no fault. -/
theorem arriveFirst_noPending : ¬ arriveFirst.Triggers .fabricArrivePending :=
  mt triggers_iff_thread.mp (by decide)

/-- **Triggers.** Four threads of thirteen instructions in all: thread 2 submits its fabric
operation with a plain `fabric.submit` before it arrives; the others put theirs in groups and wait
for them. -/
def wideGroup : GroupProg :=
  ⟨[[.fabric, .commitGroup, .wait 0, .arrive], [.commitGroup, .wait 0],
    [.fabric, .submit, .arrive], [.fabric, .commitGroup, .wait 0, .arrive]], ()⟩

/-- `PTXFabric.triggers_iff_thread` at `wideGroup`, by `decide` over its threads. -/
theorem wideGroup_triggers : wideGroup.Triggers .fabricArrivePending :=
  triggers_iff_thread.mpr (by decide)

/-- **No fault.** Four threads of thirteen instructions in all: threads 0 and 3 put their fabric
operation in a group and wait for it before they arrive; threads 1 and 2 submit theirs, with a
plain `fabric.submit` or in a group, and do not arrive. -/
def wideWaited : GroupProg :=
  ⟨[[.fabric, .commitGroup, .wait 0, .arrive], [.fabric, .submit],
    [.fabric, .commitGroup, .wait 0], [.fabric, .commitGroup, .wait 0, .arrive]], ()⟩

/-- `PTXFabric.faultFree_iff_thread` at `wideWaited`, by `decide` over its threads. -/
theorem wideWaited_faultFree : wideWaited.FaultFree :=
  faultFree_iff_thread.mpr (by decide)

/-- **No fault.** Four threads of seventeen instructions in all: thread 0 runs the example of PTX
ISA 9.5 §9.7.11.5.6 and arrives; thread 1 commits two groups and waits for both, with
`fabric.wait.sync_restrict::read 1` and then `fabric.wait.sync_restrict::read 0`, and arrives;
thread 2 has no instruction, and thread 3 arrives and issues no fabric operation. -/
def wideGrouped : GroupProg :=
  ⟨[[.fabric, .commitGroup, .fabric, .commitGroup, .wait 1, .fabric, .commitGroup, .wait 0,
    .arrive], [.fabric, .commitGroup, .fabric, .commitGroup, .wait 1, .wait 0, .arrive], [],
    [.arrive]], ()⟩

/-- `PTXFabric.faultFree_iff_thread` at `wideGrouped`, by `decide` over its threads. -/
theorem wideGrouped_faultFree : wideGrouped.FaultFree :=
  faultFree_iff_thread.mpr (by decide)

/-! ## The clauses of the group machine -/

/--
info: footprint of GPUCore.PTXFabric.groupSched: 7 clauses
  GPUCore.PTXFabric.ArriveUnsubmitted: PTX-9.7.11.5.5-SUBMIT-PHASE, R-FABRIC-ARRIVE (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.Pending: PTX-9.7.11.5.5-GROUP-WAIT, R-FABRIC-PENDING (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.Unsubmitted: PTX-9.7.11.5-FABRIC-EXIT (isa), tiers {stated}, status {active}
  GPUCore.PTXFabric.afterWait: PTX-9.7.11.5.6-WAIT, R-FABRIC-PENDING (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.commit: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
  GPUCore.PTXFabric.submitPlain: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
  GPUCore.PTXFabric.GroupOp.toFabric: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXFabric.groupSched

/--
info: footprint of GPUCore.PTXFabric.triggers_iff_thread: 7 clauses
  GPUCore.PTXFabric.ArriveUnsubmitted: PTX-9.7.11.5.5-SUBMIT-PHASE, R-FABRIC-ARRIVE (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.Pending: PTX-9.7.11.5.5-GROUP-WAIT, R-FABRIC-PENDING (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.Unsubmitted: PTX-9.7.11.5-FABRIC-EXIT (isa), tiers {stated}, status {active}
  GPUCore.PTXFabric.afterWait: PTX-9.7.11.5.6-WAIT, R-FABRIC-PENDING (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXFabric.commit: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
  GPUCore.PTXFabric.submitPlain: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
  GPUCore.PTXFabric.GroupOp.toFabric: R-FABRIC-GROUP (isa), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXFabric.triggers_iff_thread

/-- info: lint_strata: 8 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXFabric.groupExec GPUCore.PTXFabric.groupStep
  GPUCore.PTXFabric.threadRun GPUCore.PTXFabric.threadFault
  GPUCore.PTXFabric.triggers_iff_thread GPUCore.PTXFabric.faultFree_iff_thread
  GPUCore.PTXFabric.triggers_iff_unsubmitted GPUCore.PTXFabric.faultFree_iff_submitted

end GPUCore.Tests.PTXFabric
