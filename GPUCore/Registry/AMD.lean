module

public import GPUCore.Registry.Docs

/-!
# AMD registry entries

The registry entries of REDESIGN section 5.2 from the CDNA4 ISA guide (§9.1.5.1, Table 53 of
§9.2.2, §9.2.1 and §10.3.1) and LLVM's barrier model (AMDGPUExecutionSynchronization.md).
Every entry is stated, or stated by a vendor example, and active; its quote is at most two
sentences of the pinned text, which `scripts/gpucore_quotes.py check` finds (REDESIGN section 5).
-/

@[expose] public section

namespace GPUCore.Registry

/-! ## CDNA4 ISA -/

/-- The registry entry `CDNA4-9.1.5.1-RANGE` (kind `isa`, stated, active, equal): CDNA4 ISA
§9.1.5.1, an out-of-range buffer access reads zero and drops writes and atomics (defined behaviour,
not a fault). -/
def cdna4_range_check : Entry :=
  { id := "CDNA4-9.1.5.1-RANGE", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.1.5.1", "When an address is out of range, reads return zero, and writes and atomics are dropped."⟩ }

/-- The registry entry `CDNA4-9.1.5.1-SCRATCH` (kind `isa`, stated, active, equal): CDNA4 ISA
§9.1.5.1, private (scratch) buffers are not range-checked. -/
def cdna4_scratch_unchecked : Entry :=
  { id := "CDNA4-9.1.5.1-SCRATCH", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.1.5.1", "For this buffer, there is no range checking."⟩ }

/-- The registry entry `CDNA4-9.1.5.1-ALL-OR-NOTHING` (kind `isa`, stated, active, equal): CDNA4 ISA
§9.1.5.1, format accesses and atomics are range-checked as a whole. -/
def cdna4_range_all_or_nothing : Entry :=
  { id := "CDNA4-9.1.5.1-ALL-OR-NOTHING", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.1.5.1", "Load/store-format-* instruction and atomics are range-checked \"all or nothing\" - either entirely in or out."⟩ }

/-- The registry entry `CDNA4-TABLE53-ADD-F32` (kind `num`, stated, active, equal): CDNA4 ISA
§9.2.2, Table 53: ADD_F32 follows MODE in LDS and flushes denormals in the L2 cache. -/
def cdna4_add_f32_denorm : Entry :=
  { id := "CDNA4-TABLE53-ADD-F32", kind := "num", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.2.2", "ADD_F32 Mode Flush Denorms"⟩ }

/-- The registry entry `CDNA4-TABLE53-ADD-F64` (kind `num`, stated, active, equal): CDNA4 ISA
§9.2.2, Table 53: ADD_F64 flushes no denormal, in LDS or in L2. -/
def cdna4_add_f64_denorm : Entry :=
  { id := "CDNA4-TABLE53-ADD-F64", kind := "num", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.2.2", "ADD_F64 Do not Flush Denorms Do not Flush Denorms"⟩ }

/-- The registry entry `CDNA4-TABLE53-PK-ADD` (kind `num`, stated, active, equal): CDNA4 ISA §9.2.2,
Table 53: PK_ADD_F16 and PK_ADD_BF16 follow MODE in LDS and do not flush in L2. -/
def cdna4_pk_add_denorm : Entry :=
  { id := "CDNA4-TABLE53-PK-ADD", kind := "num", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.2.2", "PK_ADD_F16 / BF16 Mode Do not Flush Denorms"⟩ }

/-- The registry entry `CDNA4-9.2.1-RNE` (kind `num`, stated, active, equal): CDNA4 ISA §9.2.1,
float atomic adds round to nearest even. -/
def cdna4_atomic_rne : Entry :=
  { id := "CDNA4-9.2.1-RNE", kind := "num", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "9.2.1", "All float atomic ADD opcodes use \"Round to Nearest-Even\" rounding."⟩ }

/-- The registry entry `CDNA4-10.3.1-FLAT` (kind `num`, stated, active, equal): CDNA4 ISA §10.3.1,
flat FP32 atomics flush denormals and round to nearest even. -/
def cdna4_flat_atomics : Entry :=
  { id := "CDNA4-10.3.1-FLAT", kind := "num", status := .active, dir := "equal",
    ev := .stated ⟨cdna4, "10.3.1", "FP32 atomic operations flush denormals to zero, and both FP64 and FP16 atomic do not flush denormals. The rounding mode is fixed and \"round to nearest even\"."⟩ }

/-! ## LLVM's AMDGPU barrier model -/

/-- The registry entry `LLVM-BAR-EXEC-ONLY` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Execution Model, AMDGPU barriers order execution only, not
memory. -/
def llvm_bar_sync_only : Entry :=
  { id := "LLVM-BAR-EXEC-ONLY", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Execution Model", "Barriers only synchronize execution and do not affect the visibility of memory operations between threads."⟩ }

/-- The registry entry `LLVM-BAR-EXPERIMENTAL` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Execution Model, the barrier model is experimental. -/
def llvm_bar_experimental : Entry :=
  { id := "LLVM-BAR-EXPERIMENTAL", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Execution Model", "The barrier execution model is experimental and subject to change."⟩ }

/-- The registry entry `LLVM-BAR-DROP` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Barrier Operations, a drop below zero is undefined (the
fault `barMisuse .dropNegative`). -/
def llvm_bar_drop_negative : Entry :=
  { id := "LLVM-BAR-DROP", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Barrier Operations", "A barrier drop cannot cause the expected count of the barrier object to become negative; otherwise, the behavior is undefined."⟩ }

/-- The registry entry `LLVM-BAR-EXPECTED` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Barrier Operations, an arrive's new expected count above
the arrive count (the fault `barMisuse .expectedBelowArrive`). -/
def llvm_bar_expected_count : Entry :=
  { id := "LLVM-BAR-EXPECTED", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Barrier Operations", "If supported, an additional argument to arrive can also update the expected count of the barrier object before the arrive count is incremented; the new expected count cannot be less than or equal to the arrive count, otherwise the behavior is undefined."⟩ }

/-- The registry entry `LLVM-BAR-INIT-FIRST` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Barrier-modification-order, a barrier object's first
modification is its init. -/
def llvm_bar_init_first : Entry :=
  { id := "LLVM-BAR-INIT-FIRST", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Barrier-modification-order", "The first element in barrier-modification-order<BO> is always a barrier init, otherwise the behavior is undefined."⟩ }

/-- The registry entry `LLVM-BAR-NO-OOTA` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Informational Notes, no barrier completes out of thin air.
-/
def llvm_bar_thin_air : Entry :=
  { id := "LLVM-BAR-NO-OOTA", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Informational Notes", "Barriers do not complete \"out-of-thin-air\"; a barrier wait W cannot depend on a barrier operation X to complete if W -> X in barrier-executes-before."⟩ }

/-- The registry entry `LLVM-BAR-UNINIT` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Informational Notes, operating on an uninitialized barrier
is undefined (the fault `barMisuse .uninit`). -/
def llvm_bar_uninit : Entry :=
  { id := "LLVM-BAR-UNINIT", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Informational Notes", "It is undefined behavior to operate on an uninitialized barrier object."⟩ }

/-- The registry entry `LLVM-BAR-NEVER-COMPLETES` (kind `prog`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Informational Notes, a wait that never completes is
undefined (`LivenessUB.waitNeverCompletes`, under R-LIVEUB-FAIR). -/
def llvm_bar_never_completes : Entry :=
  { id := "LLVM-BAR-NEVER-COMPLETES", kind := "prog", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Informational Notes", "It is undefined behavior for a barrier wait to never complete."⟩ }

/-- The registry entry `LLVM-BAR-ARRIVE-DROP` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Informational Notes, no drop after an arrive before
completion: the informational note's description of the barrier drop races, which the model says
it deduces "informally" from the formal model. No clause carries it: the fault
`barMisuse .arriveThenDrop` (`AMDBar.ArriveThenDrop`) transcribes the formal rule,
LLVM-BAR-DROP-RACE, which exempts an arrive that participates in no wait and forbids a drop
after a completed phase whose waits do not barrier-execute-before it. -/
def llvm_bar_arrive_drop : Entry :=
  { id := "LLVM-BAR-ARRIVE-DROP", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Informational Notes", "A thread may not arrive and then drop a barrier object unless the barrier completes before the barrier drop."⟩ }

/-- The registry entry `LLVM-BAR-DROP-RACE` (kind `isa`, stated, active, equal):
AMDGPUExecutionSynchronization.md section Barrier drop races, the formal rule on an arrive and a
later drop of one thread at one barrier object (the fault `barMisuse .arriveThenDrop`,
`AMDBar.ArriveThenDrop`, over the reading R-AMD-PARTICIPATES of barrier-participates-in). -/
def llvm_bar_drop_race : Entry :=
  { id := "LLVM-BAR-DROP-RACE", kind := "isa", status := .active, dir := "equal",
    ev := .stated ⟨llvm, "Barrier drop races", "For every pair of barrier arrive A and barrier drop D performed on a barrier object BO, such that A -> D in thread-barrier-order<BO>, one of the following must be true: - A does not barrier-participates-in any barrier wait. - A barrier-participates-in at least one barrier wait W such that W -> D in barrier-executes-before."⟩ }

/-- The AMD registry entries of this module, in their order. -/
def amd : List Entry :=
  [cdna4_range_check,
   cdna4_scratch_unchecked,
   cdna4_range_all_or_nothing,
   cdna4_add_f32_denorm,
   cdna4_add_f64_denorm,
   cdna4_pk_add_denorm,
   cdna4_atomic_rne,
   cdna4_flat_atomics,
   llvm_bar_sync_only,
   llvm_bar_experimental,
   llvm_bar_drop_negative,
   llvm_bar_expected_count,
   llvm_bar_init_first,
   llvm_bar_thin_air,
   llvm_bar_uninit,
   llvm_bar_never_completes,
   llvm_bar_arrive_drop,
   llvm_bar_drop_race]

end GPUCore.Registry
