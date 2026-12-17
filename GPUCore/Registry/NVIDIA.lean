module

public import GPUCore.Registry.Docs

/-!
# NVIDIA registry entries

The registry entries of REDESIGN section 5.1 from the PTX ISA 9.5 (§9.7.15.14, §8.7.2, §8.4.2,
§2.2.2, §9.7.18.7.1 and §9.7.21.5, the barrier rules of GPUCore/PTXBar.lean: §9.7.15.1 and
§9.7.15.3, the cluster launch control rules of GPUCore/PTXClc.lean: §9.7.15.18, the multimem
rule of GPUCore/PTXMultimem.lean: §8.2.3, the fabric rule of GPUCore/PTXFabric.lean: §9.7.11.5.1,
and the chapter 8 axioms of GPUCore/PTX95.lean: §8.7.1,
§8.9.3, §8.9.6 and §8.10.1-6) and the CUDA Programming Guide 13.5 §5.9, with its eleven
examples.
Every entry is stated, or stated by a vendor example, and active; its quote is at most two
sentences of the pinned text, which `scripts/gpucore_quotes.py check` finds (REDESIGN section 5).
-/

@[expose] public section

namespace GPUCore.Registry

/-! ## PTX ISA 9.5 -/

/-- The registry entry `PTX-9.7.15.14-TRIGGER` (kind `mem`, stated, active, equal): PTX ISA 9.5
§9.7.15.14, a release fence before `griddepcontrol.launch_dependents` synchronizes with the start of
a dependent grid (the edge pdlTrigger). -/
def ptx_pdl_trigger : Entry :=
  { id := "PTX-9.7.15.14-TRIGGER", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.14", "A release fence preceding a griddepcontrol.launch_dependents in program-order synchronizes with the start of a dependent grid if either both grids have the same memory synchronization domain and the fence scope is gpu, or if the fence scope is sys."⟩ }

/-- The registry entry `PTX-9.7.15.14-WAIT` (kind `mem`, stated, active, equal): PTX ISA 9.5
§9.7.15.14, `griddepcontrol.wait` waits for the prerequisite grids and their memory operations (a
launch edge). -/
def ptx_pdl_wait : Entry :=
  { id := "PTX-9.7.15.14-WAIT", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.14", ".wait modifier causes the executing thread to wait until all prerequisite grids in flight have completed and all the memory operations from the prerequisite grids are performed and made visible to the current grid."⟩ }

/-- The registry entry `PTX-9.7.15.14-WAIT-REQUIRED` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.15.14, a dependent grid of a triggering grid must wait with `griddepcontrol.wait`. -/
def ptx_pdl_wait_required : Entry :=
  { id := "PTX-9.7.15.14-WAIT-REQUIRED", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.14", "If the prerequisite grid is using griddepcontrol.launch_dependents, then the dependent grid must use griddepcontrol.wait to ensure correct functional execution."⟩ }

/-- The registry entry `PTX-8.7.2-MIXED` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.7.2,
the axioms are withdrawn from programs with a mixed-size data race (`Applies`, the race row). -/
def ptx_mixed_size_axioms : Entry :=
  { id := "PTX-8.7.2-MIXED", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.7.2", "The axioms in the memory consistency model do not apply if a PTX program contains one or more mixed-size data-races. But these axioms are sufficient to describe the behavior of a PTX program with only uniform-size data-races."⟩ }

/-- The registry entry `PTX-8.7.2-RMW` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.7.2,
overlapping atomics with mutually including scopes stay serial with or without mixed-size races
(`survives`, R-RMW-SERIAL). -/
def ptx_rmw_serial : Entry :=
  { id := "PTX-8.7.2-RMW", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.7.2", "In any program with or without mixed-size data-races, the following property holds for every pair of overlapping atomic operations A1 and A2 such that each specifies a scope that includes the other: Either the read-modify-write operation specified by A1 is performed completely before A2 is initiated, or vice versa."⟩ }

/-- The registry entry `PTX-8.7.2-RMW-PARTIAL` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.7.2, the serial atomicity of PTX-8.7.2-RMW holds for partial overlaps too. -/
def ptx_rmw_partial : Entry :=
  { id := "PTX-8.7.2-RMW-PARTIAL", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.7.2", "This property holds irrespective of whether the two operations A1 and A2 overlap partially or completely."⟩ }

/-- The registry entry `PTX-8.4.2-VOLATILE` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.4.2,
a volatile operation is a relaxed system-scope operation (the volatile attribute). -/
def ptx_volatile_relaxed_sys : Entry :=
  { id := "PTX-8.4.2-VOLATILE", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.4.2", "The semantics of volatile operations are equivalent to a relaxed memory operation with system-scope but with the following extra implementation-specific constraints:"⟩ }

/-- The registry entry `PTX-8.4.2-VOLATILE-REORDER` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.4.2, volatile memory operations may be reordered among themselves. -/
def ptx_volatile_reorder : Entry :=
  { id := "PTX-8.4.2-VOLATILE-REORDER", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.4.2", "Volatile instructions are not re-ordered around other volatile instructions, but the memory operations performed by those instructions may be re-ordered around each other."⟩ }

/-- The registry entry `PTX-2.2.2-CLUSTER` (kind `res`, stated, active, equal): PTX ISA 9.5 §2.2.2,
the CTAs of a cluster run concurrently or in parallel (RES-CLUSTER co-residency). -/
def ptx_cluster_corun : Entry :=
  { id := "PTX-2.2.2-CLUSTER", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "2.2.2", "Cluster is a group of CTAs that run concurrently or in parallel and can synchronize and communicate with each other via shared memory."⟩ }

/-- The registry entry `PTX-2.2.2-PEER-SMEM` (kind `isa`, stated, active, equal): PTX ISA 9.5
§2.2.2, a peer CTA's shared memory must exist and the peer must not have exited (the fault
`peerSmem`). -/
def ptx_peer_smem : Entry :=
  { id := "PTX-2.2.2-PEER-SMEM", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "2.2.2", "The executing CTA has to make sure that the shared memory of the peer CTA exists before communicating with it via shared memory and the peer CTA hasn’t exited before completing the shared memory operation."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-ALLOC-BLOCKS` (kind `res`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, `tcgen05.alloc` blocks until the requested Tensor Memory is available (its release
condition). -/
def ptx_tmem_alloc_blocks : Entry :=
  { id := "PTX-9.7.18.7.1-ALLOC-BLOCKS", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "The tcgen05.alloc blocks if the requested amount of Tensor Memory is not available and unblocks as soon as the requested amount of Tensor Memory becomes available for allocation."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-DEALLOC-EXIT` (kind `res`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, every Tensor Memory allocation is deallocated before the kernel exits (the fault
`tmem .notDeallocated`). -/
def ptx_tmem_dealloc_exit : Entry :=
  { id := "PTX-9.7.18.7.1-DEALLOC-EXIT", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "All of the Tensor Memory that was allocated using tcgen05.alloc instruction in a kernel, must be explicitly deallocated using tcgen05.dealloc before the kernel exits."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-COLS-GROW` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1, the allocated column count never grows within a CTA (the fault `tmem .colsGrow`). -/
def ptx_tmem_cols_grow : Entry :=
  { id := "PTX-9.7.18.7.1-COLS-GROW", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "The number of columns allocated must not increase between any two allocations in the execution order within the CTA. Increasing the number of columns between two allocations results in undefined behavior."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-NCOLS` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1, a non-exclusive allocation's nCols is a power of two in [32, 512] (the fault `tmem
.nCols`). -/
def ptx_tmem_ncols : Entry :=
  { id := "PTX-9.7.18.7.1-NCOLS", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "If .exclusive is not specified, the operand nCols must be a power of 2, in the range [32, 512]."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-PEER-DEALLOC` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, with `.cta_group::2` the peer CTA's warp participates in the deallocation (a
LivenessUB when it never does). -/
def ptx_tmem_peer_dealloc : Entry :=
  { id := "PTX-9.7.18.7.1-PEER-DEALLOC", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "If .cta_group::2 is specified, issuing warp and peer CTA warp must synchronize Tensor Memory accesses before attempting to collectively deallocate the Tensor Memory, and tcgen05.dealloc may block to collectively performs the deallocation with the other peer CTA’s warp."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-RELINQUISH` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1, no allocation after `tcgen05.relinquish_alloc_permit` (the fault `tmem
.allocAfterRelinquish`). -/
def ptx_tmem_relinquish : Entry :=
  { id := "PTX-9.7.18.7.1-RELINQUISH", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "So, it is illegal for a CTA to perform tcgen05.alloc after any of its constituent threads execute tcgen05.relinquish_alloc_permit."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCLUSIVE` (kind `res`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1, an exclusive allocation blocks until no other allocation is live (its release
condition), whichever CTA holds it: an exclusive allocation of the CTA that holds the live
exclusive allocation blocks too (`PTXAlloc.PermitBlocked`). -/
def ptx_tmem_exclusive : Entry :=
  { id := "PTX-9.7.18.7.1-EXCLUSIVE", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "An exclusive allocation operation blocks until there is no other live allocation."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCL-NCOLS` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, an exclusive allocation's nCols is a multiple of 32 in a range that depends on the
target (the fault `tmem .nCols` of `PTXAlloc.ExclCols`, with the reading R-TMEM-EXCL-TARGET for the
target's maximum). -/
def ptx_tmem_excl_ncols : Entry :=
  { id := "PTX-9.7.18.7.1-EXCL-NCOLS", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "If .exclusive is specified, nCols must be a multiple of 32, in the range [32, 512] on target sm_100f, or the range [32, 576] on target sm_107f."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCL-DEALLOC` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, an allocation is deallocated with `.exclusive` exactly when it was made with it
(the fault `tmem .exclusiveMismatch`). -/
def ptx_tmem_excl_dealloc : Entry :=
  { id := "PTX-9.7.18.7.1-EXCL-DEALLOC", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "Memory must be deallocated with .exclusive if and only if it is allocated with .exclusive."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCL-SOLE` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1, an exclusive allocation is the only live allocation until its
`tcgen05.dealloc.exclusive` (the fault `tmem .exclusiveNotSole` of `PTXAlloc.NotSole`, which a
`tcgen05.alloc` without `.exclusive` of the CTA that holds it reaches through `PTXAlloc.OwnAlloc`,
with the reading R-TMEM-EXCL-OWNER). -/
def ptx_tmem_excl_sole : Entry :=
  { id := "PTX-9.7.18.7.1-EXCL-SOLE", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "A tcgen05.alloc.exclusive operation makes an exclusive allocation, taking control of Tensor Memory and of the allocation permit. This must be the only live allocation, until it is deallocated with a corresponding tcgen05.dealloc.exclusive operation."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCL-MATCH` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, the exclusive allocation is deallocated by a `tcgen05.dealloc.exclusive` of its
number of columns (the fault `tmem .exclusiveDeallocCols`). -/
def ptx_tmem_excl_match : Entry :=
  { id := "PTX-9.7.18.7.1-EXCL-MATCH", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "The sole allocation must be deallocated by a matching tcgen05.dealloc.exclusive with the same number of columns, at which point the allocation permit becomes available again."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-EXCL-OTHER` (kind `res`, stated, active, equal): PTX ISA
9.5 §9.7.18.7.1, while an exclusive allocation is live no other CTA allocates (read as blocking
until the permit is available again, `PTXAlloc.PermitBlocked`). -/
def ptx_tmem_excl_other : Entry :=
  { id := "PTX-9.7.18.7.1-EXCL-OTHER", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "Until the sole live allocation is deallocated, no other CTA may allocate, whether exclusively or nonexclusively."⟩ }

/-- The registry entry `PTX-9.7.18.7.1-CTA-GROUP` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.18.7.1 (the sentence is repeated in the sections of `tcgen05.cp`, `tcgen05.shift`,
`tcgen05.mma` and the other `tcgen05` instructions that take `.cta_group`), the `tcgen05`
instructions of a kernel all specify one `.cta_group` value (the fault `tmem .ctaGroupMix`). -/
def ptx_tmem_cta_group : Entry :=
  { id := "PTX-9.7.18.7.1-CTA-GROUP", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.18.7.1", "All tcgen05 instructions within a kernel must specify the same value for the .cta_group qualifier."⟩ }

/-- The registry entry `PTX-9.7.21.5-INC-BLOCKS` (kind `res`, stated, active, equal): PTX ISA 9.5
§9.7.21.5, `setmaxnreg.inc` blocks until the CTA's pool has the registers (its release condition).
-/
def ptx_setmaxnreg_blocks : Entry :=
  { id := "PTX-9.7.21.5-INC-BLOCKS", kind := "res", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.21.5", "The setmaxnreg.inc instruction blocks the execution until enough registers are available in the CTA’s register pool."⟩ }

/-- The registry entry `PTX-9.7.21.5-UNDEF-REGS` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.21.5, the new registers of `setmaxnreg.inc` are undefined until written (poison, R-REG-POISON).
-/
def ptx_setmaxnreg_undefined : Entry :=
  { id := "PTX-9.7.21.5-UNDEF-REGS", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.21.5", "After the instruction setmaxnreg.inc obtains new registers from the CTA pool, the initial contents of the new registers are undefined. The new registers must be initialized before they are used."⟩ }

/-- The registry entry `PTX-9.7.21.5-WARPGROUP` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.21.5, `setmaxnreg` is executed by the whole warpgroup (the fault `regs .partialWarpgroup`). -/
def ptx_setmaxnreg_warpgroup : Entry :=
  { id := "PTX-9.7.21.5-WARPGROUP", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.21.5", "The same setmaxnreg instruction must be executed by all warps in a warpgroup."⟩ }

/-- The registry entry `PTX-9.7.21.5-SYNC` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.21.5, the warps synchronize between two `setmaxnreg` (the fault `regs .unsynchronized`). -/
def ptx_setmaxnreg_sync : Entry :=
  { id := "PTX-9.7.21.5-SYNC", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.21.5", "After executing a setmaxnreg instruction, all warps in the warpgroup must synchronize explicitly before executing subsequent setmaxnreg instructions."⟩ }

/-- The registry entry `PTX-9.7.21.5-PARTIAL-UB` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.21.5, a partial-warpgroup `setmaxnreg` is undefined behaviour. -/
def ptx_setmaxnreg_partial_ub : Entry :=
  { id := "PTX-9.7.21.5-PARTIAL-UB", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.21.5", "If a setmaxnreg instruction is not executed by all warps in the warpgroup, then the behavior is undefined."⟩ }

/-! ## PTX ISA 9.5: the barrier faults of GPUCore/PTXBar.lean (LANES.md A8) -/

/-- The registry entry `PTX-9.7.15.1-OVERRUN` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.15.1, a warp executes no other `barrier{.cta}` instruction on a barrier after its
`barrier{.cta}.arrive` there before the barrier's reset (the fault `barMisuse .overrun`,
`PTXBar.Overrun`). -/
def ptx_bar_overrun : Entry :=
  { id := "PTX-9.7.15.1-OVERRUN", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.1", "Care must be taken to keep a warp from executing more barrier{.cta} instructions than intended (barrier{.cta}.arrive followed by any other barrier{.cta} instruction to the same barrier) prior to the reset of the barrier."⟩ }

/-- The registry entry `PTX-9.7.15.1-RED-MIX` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.15.1, `barrier{.cta}.red` and `barrier{.cta}.sync` or `barrier{.cta}.arrive` do not arrive
in one phase of one barrier (the fault `barMisuse .redMix`, `PTXBar.RedMix`). -/
def ptx_bar_red_mix : Entry :=
  { id := "PTX-9.7.15.1-RED-MIX", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.1", "barrier{.cta}.red should not be intermixed with barrier{.cta}.sync or barrier{.cta}.arrive using the same active barrier. Execution in this case is unpredictable."⟩ }

/-- The registry entry `PTX-9.7.15.3-ONCE` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.15.3, a thread arrives at `barrier.cluster` at most once in each phase (the fault
`barMisuse .clusterTwice`, `PTXBar.ClusterTwice`). -/
def ptx_cluster_once : Entry :=
  { id := "PTX-9.7.15.3-ONCE", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.3", "Each thread must arrive at the barrier only once before the barrier completes."⟩ }

/-! ## PTX ISA 9.5: the faults of GPUCore/PTXClc.lean, PTXMultimem.lean and PTXFabric.lean (A8) -/

/-- The registry entry `PTX-9.7.15.18-RETRY` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.15.18, a CTA that has observed a failed `clusterlaunchcontrol.try_cancel`, its own request's
or a peer's `.multicast::cluster::all` response delivered to it, issues no other (the fault
`clcRetry`, `PTXClc.Retry`). -/
def ptx_clc_retry : Entry :=
  { id := "PTX-9.7.15.18-RETRY", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.18", "If the executing CTA has already observed the completion of a clusterlaunchcontrol.try_cancel instruction as failed, then the behavior of issuing a subsequent clusterlaunchcontrol.try_cancel instruction is undefined."⟩ }

/-- The registry entry `PTX-9.7.15.18-MULTICAST-EXITED` (kind `isa`, stated, active, equal): PTX
ISA 9.5 §9.7.15.18, no `clusterlaunchcontrol.try_cancel` with `.multicast::cluster::all` while a
CTA of the cluster has exited (the fault `clcMulticastExited`, `PTXClc.MulticastExited`). -/
def ptx_clc_multicast_exited : Entry :=
  { id := "PTX-9.7.15.18-MULTICAST-EXITED", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.15.18", "The behavior of instruction with .multicast::cluster::all qualifier is undefined if any CTA in the cluster is exited."⟩ }

/-- The registry entry `PTX-8.2.3-MULTIMEM` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.2.3, only `multimem.*` and the `.multimem` fabric instructions access a multimem address (the
fault `multimemMisuse`, `PTXMultimem.Misuse`). -/
def ptx_multimem : Entry :=
  { id := "PTX-8.2.3-MULTIMEM", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.2.3", "Only multimem.* operations and fabric instructions with the .multimem qualifier are valid on multimem addresses. That is, the behavior of accessing a multimem address in any other memory operation is undefined."⟩ }

/-- The registry entry `PTX-9.7.11.5-FABRIC-EXIT` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.11.5.1 (and the other fabric instructions of §9.7.11.5), a thread submits its fabric
operations before grid exit (the fault `fabricAfterExit`, `PTXFabric.Unsubmitted`). -/
def ptx_fabric_exit : Entry :=
  { id := "PTX-9.7.11.5-FABRIC-EXIT", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.11.5.1", "Threads must submit fabric operations before grid exit; otherwise, the behavior is undefined."⟩ }

/-- The registry entry `PTX-9.7.11.5.5-SUBMIT-PHASE` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.11.5.5 (and §9.7.11.3.2), a thread submits its fabric operations before the mbarrier
phase that tracks them advances (the fault `fabricArriveUnsubmitted`,
`PTXFabric.ArriveUnsubmitted`, which R-FABRIC-ARRIVE reads at the thread's arrive). -/
def ptx_fabric_submit_phase : Entry :=
  { id := "PTX-9.7.11.5.5-SUBMIT-PHASE", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.11.5.5", "For any thread to observe completion of fabric operations via an mbarrier object, the issuing thread is required to submit those operations before the barrier phase tracking these operations advances. Otherwise, the behavior is undefined."⟩ }

/-- The registry entry `PTX-9.7.11.5.5-GROUP-WAIT` (kind `isa`, stated, active, equal): PTX ISA
9.5 §9.7.11.5.5, a program puts its fabric operations in fabric submit groups and waits for them
with `fabric.wait.sync_restrict::read` before it arrives at the mbarrier that tracks their
completion (the fault `fabricArrivePending`, `PTXFabric.Pending`, which R-FABRIC-PENDING
reads as an obligation on every fabric operation of the thread). -/
def ptx_fabric_group_wait : Entry :=
  { id := "PTX-9.7.11.5.5-GROUP-WAIT", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.11.5.5", "Programs need to create fabric submit groups in order to use fabric.wait.sync_restrict::read to wait, before arriving at the mbarrier that tracks completion of the fabric operation; otherwise, the behavior is undefined."⟩ }

/-- The registry entry `PTX-9.7.11.5.6-WAIT` (kind `isa`, stated, active, equal): PTX ISA 9.5
§9.7.11.5.6, what `fabric.wait.sync_restrict::read N` waits for (`PTXFabric.afterWait`, with R-FABRIC-PENDING). -/
def ptx_fabric_wait : Entry :=
  { id := "PTX-9.7.11.5.6-WAIT", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "9.7.11.5.6", "fabric.wait.sync_restrict::read causes the executing thread to wait until only N or fewer of the most recent fabric submit groups are pending and all the prior fabric submit groups committed by the executing thread are complete."⟩ }

/-! ## PTX ISA 9.5 chapter 8: the axioms of `PTX95` (LANES.md A8) -/

/-- The registry entry `PTX-8.7.1-RACE` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.7.1,
conflict and data race, the races of `PTX95` (GPUCore/PTX95.lean, `PTX.Cand.DataRace`). -/
def ptx_data_race : Entry :=
  { id := "PTX-8.7.1-RACE", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.7.1", "Two overlapping memory operations are said to conflict when at least one of them is a write. Two conflicting memory operations are said to be in a data-race if they are not related in causality order and they are not morally strong."⟩ }

/-- The registry entry `PTX-8.9.3-SC-ORDER` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.9.3, the Fence-SC order is an acyclic partial order on every pair of morally strong `fence.sc`
operations (`PTX.Cand.SCOrder`). -/
def ptx_sc_order : Entry :=
  { id := "PTX-8.9.3-SC-ORDER", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.9.3", "The Fence-SC order is an acyclic partial order, determined at runtime, that relates every pair of morally strong fence.sc operations."⟩ }

/-- The registry entry `PTX-8.9.6-CO` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.9.6, the
definition of coherence order, which relates morally strong or causality-ordered overlapping
writes and never two that race (`PTX.Cand.CoDef`). -/
def ptx_co_def : Entry :=
  { id := "PTX-8.9.6-CO", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.9.6", "Two overlapping write operations are related in coherence order if they are morally strong or if they are related in causality order. Two overlapping writes are unrelated in coherence order if they are in a data-race, which gives rise to the partial nature of coherence order."⟩ }

/-- The registry entry `PTX-8.10.1-COHERENCE` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.10.1, coherence order follows causality order on overlapping writes (`PTX.Cand.Coherence`). -/
def ptx_coherence : Entry :=
  { id := "PTX-8.10.1-COHERENCE", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.1", "If a write W precedes an overlapping write W’ in causality order, then W must precede W’ in coherence order."⟩ }

/-- The registry entry `PTX-8.10.2-FENCE-SC` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.10.2, the Fence-SC order follows causality order on morally strong `fence.sc` pairs
(`PTX.Cand.FenceSCAx`, the option `FenceSCBase.full`). -/
def ptx_fence_sc : Entry :=
  { id := "PTX-8.10.2-FENCE-SC", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.2", "Fence-SC order cannot contradict causality order. For a pair of morally strong fence.sc operations F1 and F2, if F1 precedes F2 in causality order, then F1 must precede F2 in Fence-SC order."⟩ }

/-- The registry entry `PTX-8.10.3-ATOMICITY` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.10.3, single-copy atomicity of a morally strong read and write (`PTX.Cand.Atomicity`). -/
def ptx_atomicity : Entry :=
  { id := "PTX-8.10.3-ATOMICITY", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.3", "When a read R and a write W are morally strong, then the following two communications cannot both exist in the same execution, for the set of bytes accessed by both R and W: R reads any byte from W. R reads any byte from any write W’ which precedes W in coherence order."⟩ }

/-- The registry entry `PTX-8.10.3-RMW` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.10.3,
the atomicity of a read-modify-write against an overlapping morally strong write
(`PTX.Cand.RmwAtomicity`). -/
def ptx_rmw_atomicity : Entry :=
  { id := "PTX-8.10.3-RMW", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.3", "When an atomic operation A and a write W overlap and are morally strong, then the following two communications cannot both exist in the same execution, for the set of bytes accessed by both A and W: A reads any byte from a write W’ that precedes W in coherence order. A follows W in coherence order."⟩ }

/-- The registry entry `PTX-8.10.4-NTA` (kind `mem`, stated, active, equal): PTX ISA 9.5 §8.10.4,
no value out of thin air, over semantic dependencies (`PTX.Cand.NoThinAir .sem`, the option
`NTA.semantic`). -/
def ptx_nta : Entry :=
  { id := "PTX-8.10.4-NTA", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.4", "Values may not appear “out of thin air”: an execution cannot speculatively produce a value in such a way that the speculation becomes self-satisfying through chains of instruction dependencies and inter-thread communication."⟩ }

/-- The registry entry `PTX-8.10.5-SC-PER-LOC` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.10.5, sequential consistency per location over pairwise morally strong overlapping operations
(`PTX.Cand.SCPerLocAx`, the option `SCPerLoc.separate`). -/
def ptx_sc_per_loc : Entry :=
  { id := "PTX-8.10.5-SC-PER-LOC", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.5", "Within any set of overlapping memory operations that are pairwise morally strong, communication order cannot contradict program order, i.e., a concatenation of program order between overlapping operations and morally strong relations in communication order cannot result in a cycle."⟩ }

/-- The registry entry `PTX-8.10.6-CAUSALITY` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.10.6, a read reads neither from a write it precedes in causality order nor from a write that a
causality-earlier overlapping write follows in coherence order (`PTX.Cand.CausalityAx`). -/
def ptx_causality : Entry :=
  { id := "PTX-8.10.6-CAUSALITY", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.10.6", "If a read R precedes an overlapping write W in causality order, then R cannot read from W. If a write W precedes an overlapping read R in causality order, then for any byte accessed by both R and W, R cannot read from any write W’ that precedes W in coherence order."⟩ }

/-! ## CUDA Programming Guide 13.5, §5.9 -/

/-- The registry entry `CUDA-5.9.1-HOST-CFP` (kind `prog`, stated, active, equal): CUDA Programming
Guide 13.5 §5.9.1, device threads get parallel forward progress if the host gives concurrent forward
progress (env HOST-CFP). It is a progress premise, so its kind is `prog`, which rule R1 bans from U,
not `env`. -/
def cuda_host_cfp : Entry :=
  { id := "CUDA-5.9.1-HOST-CFP", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.1", "If the host implementation provides concurrent forward progress [intro.progress.7], then CUDA C++ provides parallel forward progress [intro.progress.9] for device threads."⟩ }

/-- The registry entry `CUDA-5.9.2-RES-CLUSTER` (kind `prog`, stated, active, equal): CUDA
Programming Guide 13.5 §5.9.2, once a device thread progresses, its cluster (its grid, if
cooperative) progresses (RES-CLUSTER, RES-COOP). -/
def cuda_res_cluster : Entry :=
  { id := "CUDA-5.9.2-RES-CLUSTER", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.2", "If it is part of a Cooperative Grid, all device threads in its grid shall eventually make progress. Otherwise, all device threads in its thread-block cluster shall eventually make progress."⟩ }

/-- The registry entry `CUDA-5.9.2-OTHER-CLUSTERS` (kind `prog`, stated, active, equal): CUDA
Programming Guide 13.5 §5.9.2, threads of other clusters are not guaranteed to progress. -/
def cuda_other_clusters : Entry :=
  { id := "CUDA-5.9.2-OTHER-CLUSTERS", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.2", "[Note: Threads in other thread-block clusters are not guaranteed to eventually make progress. - end note.]"⟩ }

/-- The registry entry `CUDA-5.9.3-RES-KICK` (kind `prog`, stated, active, equal): CUDA Programming
Guide 13.5 §5.9.3, an API call returns or some device thread progresses (RES-KICK, HOST-WAIT). -/
def cuda_res_kick : Entry :=
  { id := "CUDA-5.9.3-RES-KICK", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.3", "A CUDA API call shall eventually either return or ensure at least one device thread makes progress."⟩ }

/-- The registry entry `CUDA-5.9.3-HOST-POLL` (kind `prog`, stated, active, equal): CUDA Programming
Guide 13.5 §5.9.3, repeated queries cannot keep returning NotReady while no device thread progresses
(HOST-POLL). -/
def cuda_host_poll : Entry :=
  { id := "CUDA-5.9.3-HOST-POLL", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.3", "CUDA query functions (e.g. cudaStreamQuery, cudaEventQuery, etc.) shall not consistently return cudaErrorNotReady without a device thread making progress."⟩ }

/-- The registry entry `CUDA-5.9.3.1-DEPS` (kind `prog`, stated, active, equal): CUDA Programming
Guide 13.5 §5.9.3.1, a device thread starts only after its dependencies complete (launch edges). -/
def cuda_launch_deps : Entry :=
  { id := "CUDA-5.9.3.1-DEPS", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.3.1", "A device thread shall not start until all its dependencies have completed."⟩ }

/-- The registry entry `CUDA-5.9.2-Execution.Model.Device.0` (kind `prog`, stated by the example
Execution.Model.Device.0, active, equal): CUDA Programming Guide 13.5 §5.9.2, a relaxed device-scope
spin on a non-automatic atomic within one block terminates. -/
def cuda_ex_device0 : Entry :=
  { id := "CUDA-5.9.2-Execution.Model.Device.0", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.2", "Outcome: grid eventually terminates per device.threads.4 because the atomic object does not have automatic storage duration."⟩ "Execution.Model.Device.0" }

/-- The registry entry `CUDA-5.9.2-Execution.Model.Device.1` (kind `prog`, stated by the example
Execution.Model.Device.1, active, equal): CUDA Programming Guide 13.5 §5.9.2, a device loop of
`yield` alone may make no progress. -/
def cuda_ex_device1 : Entry :=
  { id := "CUDA-5.9.2-Execution.Model.Device.1", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.2", "Allowed outcome: No thread makes progress because device threads don't support host.threads.2."⟩ "Execution.Model.Device.1" }

/-- The registry entry `CUDA-5.9.2-Execution.Model.Device.2` (kind `prog`, stated by the example
Execution.Model.Device.2, active, equal): CUDA Programming Guide 13.5 §5.9.2, a device spin on an
automatic volatile may make no progress. -/
def cuda_ex_device2 : Entry :=
  { id := "CUDA-5.9.2-Execution.Model.Device.2", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.2", "Allowed outcome: No thread makes progress because device threads don't support host.threads.4 // for objects with automatic storage duration (see exception in device.threads.3)."⟩ "Execution.Model.Device.2" }

/-- The registry entry `CUDA-5.9.2-Execution.Model.Device.3` (kind `prog`, stated by the example
Execution.Model.Device.3, active, equal): CUDA Programming Guide 13.5 §5.9.2, a device spin on an
automatic atomic may make no progress. -/
def cuda_ex_device3 : Entry :=
  { id := "CUDA-5.9.2-Execution.Model.Device.3", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.2", "Allowed outcome: No thread makes progress because device threads don't support host.threads.5 // for objects with automatic storage duration (see exception in device.threads.4)."⟩ "Execution.Model.Device.3" }

/-- The registry entry `CUDA-5.9.2-Execution.Model.Device.4` (kind `prog`, stated by the example
Execution.Model.Device.4, active, equal): CUDA Programming Guide 13.5 §5.9.2, an empty infinite
device loop may make no progress. -/
def cuda_ex_device4 : Entry :=
  { id := "CUDA-5.9.2-Execution.Model.Device.4", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.2", "Allowed outcome: No thread makes progress because device threads don't support host.thread.6."⟩ "Execution.Model.Device.4" }

/-- The registry entry `CUDA-5.9.3-Execution.Model.API.1` (kind `prog`, stated by the example
Execution.Model.API.1, active, equal): CUDA Programming Guide 13.5 §5.9.3, a `__syncthreads` grid
followed by `cudaDeviceSynchronize` terminates when the device is otherwise empty (ENV-ALONE). -/
def cuda_ex_api1 : Entry :=
  { id := "CUDA-5.9.3-Execution.Model.API.1", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3", "Outcome: if no other device threads (e.g., from other processes) are making progress, // this program terminates and returns cudaSuccess."⟩ "Execution.Model.API.1" }

/-- The registry entry `CUDA-5.9.3-Execution.Model.API.2` (kind `prog`, stated by the example
Execution.Model.API.2, active, equal): CUDA Programming Guide 13.5 §5.9.3, a host spin on a flag
before any API call may never end. -/
def cuda_ex_api2 : Entry :=
  { id := "CUDA-5.9.3-Execution.Model.API.2", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3", "Allowed outcome: eventually, no thread makes progress. // Rationale: the `cudaDeviceSynchronize` API below is only called if a device thread eventually makes progress and sets the flag."⟩ "Execution.Model.API.2" }

/-- The registry entry `CUDA-5.9.3-Execution.Model.API.3` (kind `prog`, stated by the example
Execution.Model.API.3, active, equal): CUDA Programming Guide 13.5 §5.9.3, one query call before the
host spin does not ensure the producer starts. -/
def cuda_ex_api3 : Entry :=
  { id := "CUDA-5.9.3-Execution.Model.API.3", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3", "Rationale: same as Example.Model.API.2, with the addition that a single CUDA query API call does not guarantee // the device thread eventually starts, only repeated CUDA query API calls do (see Execution.Model.API.4)."⟩ "Execution.Model.API.3" }

/-- The registry entry `CUDA-5.9.3-Execution.Model.API.4` (kind `prog`, stated by the example
Execution.Model.API.4, active, equal): CUDA Programming Guide 13.5 §5.9.3, a query call inside the
host spin makes the program terminate. -/
def cuda_ex_api4 : Entry :=
  { id := "CUDA-5.9.3-Execution.Model.API.4", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3", "Rationale: same as Execution.Model.API.3, but this example repeatedly calls // a CUDA query API in within the flag spin-loop, which guarantees that the device thread // eventually makes progress."⟩ "Execution.Model.API.4" }

/-- The registry entry `CUDA-5.9.3.1-Execution.Model.Stream.0` (kind `prog`, stated by the example
Execution.Model.Stream.0, active, equal): CUDA Programming Guide 13.5 §5.9.3.1, two unordered
streams: the spinning grid may starve the producer (a stated Hangs row). -/
def cuda_ex_stream0 : Entry :=
  { id := "CUDA-5.9.3.1-Execution.Model.Stream.0", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3.1", "That is, `second` may starve `first`."⟩ "Execution.Model.Stream.0" }

/-- The registry entry `CUDA-5.9.3.1-Execution.Model.Stream.1` (kind `prog`, stated by the example
Execution.Model.Stream.1, active, equal): CUDA Programming Guide 13.5 §5.9.3.1, the same two grids
in one stream terminate. -/
def cuda_ex_stream1 : Entry :=
  { id := "CUDA-5.9.3.1-Execution.Model.Stream.1", kind := "prog", status := .active, dir := "equal",
    ev := Evidence.«example» ⟨cuda, "5.9.3.1", "Rationale: same as Execution.Model.Stream.0, but this example has a stream dependency // between first and second, which requires CUDA to run the grids in order."⟩ "Execution.Model.Stream.1" }

/-- The registry entry `CUDA-5.9.3-ENV-ALONE` (kind `prog`, stated, active, equal): CUDA
Programming Guide 13.5 §5.9.3, the device thread an API call makes progress need not be related to
the call, so the kick binds the program's own threads only when no other process's device threads
are making progress (ENV-ALONE, REDESIGN.md 6.2). -/
def cuda_env_alone : Entry :=
  { id := "CUDA-5.9.3-ENV-ALONE", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨cuda, "5.9.3", "The device thread need not be “related” to the API call, e.g., an API operating on one stream or process may ensure progress of a device thread on another stream or process."⟩ }

/-- The registry entry `PTX-8.6.1-CROSS-PROXY` (kind `mem`, stated, active, equal): PTX ISA 9.5
§8.6.1, strong modifications through one proxy eventually become observable by strong accesses to
the same location through another, under its scope condition (the cross-proxy memory fairness of
REDESIGN.md 6.2's `cudaStated`). -/
def ptx_cross_proxy : Entry :=
  { id := "PTX-8.6.1-CROSS-PROXY", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨ptx, "8.6.1", "Strong modifications through generic-proxy, async-proxy, tensormap-proxy, fabric-proxy, eventually become observable by strong accesses to the same location performed via a different proxy in that list, if modification and access are: system-scope - even if these used distinct memory addresses - or gpu-scope if the different proxies involved are in the following list: async-proxy, generic-proxy."⟩ }

/-- The registry entry `CUDA-5.9.3.1-NO-LAUNCH-ORDER` (kind `prog`, denied, active, equal): CUDA
Programming Guide 13.5 §5.9.3.1, Execution.Model.Stream.0's rationale: with no dependency between
two grids, CUDA does not guarantee which grid's device thread makes progress, and may always pick
the one launched second. It denies a launch-order guarantee (REDESIGN.md 6.2's `launchOrder`,
RES-ORDER). REDESIGN.md cites §1.2.2.1 for the denial of block order; that page is not pinned, so
this entry quotes the pinned §5.9 page. -/
def cuda_no_launch_order : Entry :=
  { id := "CUDA-5.9.3.1-NO-LAUNCH-ORDER", kind := "prog", status := .active, dir := "equal",
    ev := .denied ⟨cuda, "5.9.3.1", "Rationale: while CUDA guarantees that one device thread makes progress, since there // is no dependency between `first` and `second`, it does not guarantee which thread, // and therefore it could always pick the device thread from `second`, which then never // unblocks from the spin-loop."⟩ }

/-- The NVIDIA registry entries of this module, in their order. -/
def nvidia : List Entry :=
  [ptx_pdl_trigger,
   ptx_pdl_wait,
   ptx_pdl_wait_required,
   ptx_mixed_size_axioms,
   ptx_rmw_serial,
   ptx_rmw_partial,
   ptx_volatile_relaxed_sys,
   ptx_volatile_reorder,
   ptx_cluster_corun,
   ptx_peer_smem,
   ptx_tmem_alloc_blocks,
   ptx_tmem_dealloc_exit,
   ptx_tmem_cols_grow,
   ptx_tmem_ncols,
   ptx_tmem_peer_dealloc,
   ptx_tmem_relinquish,
   ptx_tmem_exclusive,
   ptx_tmem_cta_group,
   ptx_tmem_excl_ncols,
   ptx_tmem_excl_dealloc,
   ptx_tmem_excl_sole,
   ptx_tmem_excl_match,
   ptx_tmem_excl_other,
   ptx_setmaxnreg_blocks,
   ptx_setmaxnreg_undefined,
   ptx_setmaxnreg_warpgroup,
   ptx_setmaxnreg_sync,
   ptx_setmaxnreg_partial_ub,
   ptx_bar_overrun,
   ptx_bar_red_mix,
   ptx_cluster_once,
   ptx_clc_retry,
   ptx_clc_multicast_exited,
   ptx_multimem,
   ptx_fabric_exit,
   ptx_fabric_submit_phase,
   ptx_fabric_group_wait,
   ptx_fabric_wait,
   ptx_data_race,
   ptx_sc_order,
   ptx_co_def,
   ptx_coherence,
   ptx_fence_sc,
   ptx_atomicity,
   ptx_rmw_atomicity,
   ptx_nta,
   ptx_sc_per_loc,
   ptx_causality,
   cuda_host_cfp,
   cuda_res_cluster,
   cuda_other_clusters,
   cuda_res_kick,
   cuda_host_poll,
   cuda_launch_deps,
   cuda_ex_device0,
   cuda_ex_device1,
   cuda_ex_device2,
   cuda_ex_device3,
   cuda_ex_device4,
   cuda_ex_api1,
   cuda_ex_api2,
   cuda_ex_api3,
   cuda_ex_api4,
   cuda_ex_stream0,
   cuda_ex_stream1,
   cuda_env_alone,
   ptx_cross_proxy,
   cuda_no_launch_order]

end GPUCore.Registry
