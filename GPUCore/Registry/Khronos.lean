module

public import GPUCore.Registry.Docs

/-!
# Khronos registry entries

The registry entries of REDESIGN section 5.3 from the Vulkan memory model (memorymodel.adoc at
Vulkan-Docs 825e9b73): the location-ordered bullets, the chain-length feature bit, visible-to,
data races, happens-before and acyclicity. Sections are the appendix's anchors.
Every entry is stated, or stated by a vendor example, and active; its quote is at most two
sentences of the pinned text, which `scripts/gpucore_quotes.py check` finds (REDESIGN section 5).
-/

@[expose] public section

namespace GPUCore.Registry

/-! ## Vulkan memory model -/

/-- The registry entry `VK-LO-SAME-REF` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 1: the same agent and reference, and
happens-before. -/
def vk_lo_same_ref : Entry :=
  { id := "VK-LO-SAME-REF", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "A~X~ == A~Y~ and R~X~ == R~Y~ and X->Y NOTE: this case means no availability/visibility ops are required when it is the same (agent,reference)."⟩ }

/-- The registry entry `VK-LO-READ` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 2: a non-private read that happens
before. -/
def vk_lo_read_nonprivate : Entry :=
  { id := "VK-LO-READ", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a read, both X and Y are non-private, and X->Y"⟩ }

/-- The registry entry `VK-LO-READ-SYS` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 3: a read that system-synchronizes
with Y. -/
def vk_lo_read_sys : Entry :=
  { id := "VK-LO-READ-SYS", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a read, and X (transitively) system-synchronizes with Y"⟩ }

/-- The registry entry `VK-LO-AVC-WW` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 4 (write to write): an availability
chain through a common domain. -/
def vk_lo_domain_ww : Entry :=
  { id := "VK-LO-AVC-WW", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a write, Y is a write, AVC(A~X~,R~X~,D,L) is an availability chain making (X,L) available to domain D, and X->^rcpo^AVC(A~X~,R~X~,D,L)->Y"⟩ }

/-- The registry entry `VK-LO-AVC-WR` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 4 (write to read): availability then
visibility chains through a common domain. -/
def vk_lo_domain_wr : Entry :=
  { id := "VK-LO-AVC-WR", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a write, Y is a read, AVC(A~X~,R~X~,D,L) is an availability chain making (X,L) available to domain D, VISC(A~Y~,R~Y~,D,L) is a visibility chain making writes to L available in domain D visible to Y, and X->^rcpo^AVC(A~X~,R~X~,D,L)->VISC(A~Y~,R~Y~,D,L)->^rcpo^Y"⟩ }

/-- The registry entry `VK-LO-DOM-WW` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 5 (write to write): through the
device or host domains. -/
def vk_lo_host_ww : Entry :=
  { id := "VK-LO-DOM-WW", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a write and Y is a write, and X->AV(A~X~,R~X~,D~X~,L)->DOM(D~X~,D~Y~)->Y"⟩ }

/-- The registry entry `VK-LO-DOM-WR` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, location-ordered, bullet 5 (write to read): through the
device or host domains. -/
def vk_lo_host_wr : Entry :=
  { id := "VK-LO-DOM-WR", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "X is a write and Y is a read, and X->AV(A~X~,R~X~,D~X~,L)->DOM(D~X~,D~Y~)->VIS(A~Y~,R~Y~,D~Y~,L)->Y"⟩ }

/-- The registry entry `VK-AVC-FEATURE` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-location-ordered, the feature bit limits the chains to one element (a parameter
of the contract). -/
def vk_chain_feature : Entry :=
  { id := "VK-AVC-FEATURE", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-location-ordered", "If slink:VkPhysicalDeviceVulkanMemoryModelFeatures::pname:vulkanMemoryModelAvailabilityVisibilityChains is ename:VK_FALSE, then AVC and VISC must: each only have a single element in the chain, in each sub-bullet above."⟩ }

/-- The registry entry `VK-VISIBLE-READS` (kind `mem`, stated, active, equal): the Vulkan memory
model section memory-model-visible-to, a visible write is read (noReadStale). -/
def vk_visible_reads : Entry :=
  { id := "VK-VISIBLE-READS", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-visible-to", "If X is visible-to Y, then Y reads the value written by X for locations M~2~."⟩ }

/-- The registry entry `VK-NO-RACES` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-access-data-race, a data race is undefined (the outcome `.ub`). -/
def vk_no_races : Entry :=
  { id := "VK-NO-RACES", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-access-data-race", "Applications must: ensure that no data races occur during the execution of their application."⟩ }

/-- The registry entry `VK-HB-NOT-TRANSITIVE` (kind `mem`, stated, active, equal): the Vulkan memory
model section memory-model-happens-before, happens-before is not transitive (`chain` per Vulkan's
bullets). -/
def vk_hb_not_transitive : Entry :=
  { id := "VK-HB-NOT-TRANSITIVE", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-happens-before", "Happens-before is not transitive, but each of program-order and inter-thread-happens-before<SC> are transitive."⟩ }

/-- The registry entry `VK-ACYCLIC` (kind `mem`, stated, active, equal): the Vulkan memory model
section memory-model-acyclicity, no cycle in location-ordered, scoped modification order, reads-from
and from-reads (noReadFuture, ordAcyclic). -/
def vk_acyclic : Entry :=
  { id := "VK-ACYCLIC", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨vulkan, "memory-model-acyclicity", "Then the implementation must: guarantee that no cycles exist in the union of the following relations: location-ordered scoped modification order (over all atomic writes) reads-from from-reads"⟩ }

/-- The Khronos registry entries of this module, in their order. -/
def khronos : List Entry :=
  [vk_lo_same_ref,
   vk_lo_read_nonprivate,
   vk_lo_read_sys,
   vk_lo_domain_ww,
   vk_lo_domain_wr,
   vk_lo_host_ww,
   vk_lo_host_wr,
   vk_chain_feature,
   vk_visible_reads,
   vk_no_races,
   vk_hb_not_transitive,
   vk_acyclic]

end GPUCore.Registry
