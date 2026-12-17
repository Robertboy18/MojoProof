module

public import GPUCore.SCContract
public import GPUCore.Registry.Docs

/-!
# The HSA/AMDGPU memory model as a contract over PTX candidates

`AMD P O` is a third `Contract` over `ptxSpace P O`, the candidate executions `PTX95` and `SC` use,
with the law vocabulary `PTXVocab`, for every program `P` and observations `O`: its raw model is
the HSA memory consistency model (HSA Platform System Architecture Specification 1.2, chapter 3),
on which LLVM's AMDGPU memory model is based (AMDGPUUsage.md, Memory Scopes), read on the
candidates' labels. Each clause is a definition tagged with its registry entries, whose quotes are
verbatim sentences of the pinned texts `hsa`, `amdgpuMemoryModel` and `amdgpuUsage`
(`scripts/gpucore_quotes.py check` finds them).

The reading of a candidate (R-AMD-CAND):
* a PTX scope is the AMDGPU scope of the same extent: `.cta` the work-group, `.cluster` the
  cluster, `.gpu` the agent and `.sys` the system scope (AMDGPUMemoryModel.md, AMDGPU scopes).
  The wavefront and single-thread scopes have no PTX label and are not represented;
* an operation is atomic when it is strong (`Label.Strong`: not weak) and ordinary when weak; a
  release is `Label.Releasing` and an acquire `Label.Acquiring`;
* two operations have inclusive scopes when the scope of each includes the other's thread
  (`Label.Includes` both ways, AMDGPUMemoryModel.md's informational note), with a `.cluster` scope
  read as agent scope (`Label.hsaNorm`): AMDGPUUsage.md (Memory Scopes) says cluster scope behaves
  as agent scope on targets without workgroup cluster launch mode, and on GFX942 maps both to the
  same cache bits. So `AMD` is the contract of targets without workgroup cluster launch mode,
  GFX942 among them; on a target with that mode cluster scope is narrower than agent scope, and
  `AMD` does not describe it;
* the candidate's coherence `co` is HSA's coherent order on stores; HSA's coherent order also
  orders loads, which a candidate does not, so the clause on the value of a load
  (`HsaLoadValue`) is stated on reads-from and coherence of writes.

The clauses (`Cand.AMDConsistent`): the candidate is well formed (`Cand.WellFormed`, the shape of
reads-from, coherence and program order, no memory rule); coherence relates every two distinct
overlapping writes (`Cand.CoTotal` of GPUCore/SCContract.lean, the part on stores of HSA §3.7's
total coherent order of loads and stores); coherence is consistent with HSA-happens-before
(`HsaHbCo`, §3.12.1); HSA-happens-before has no cycle (`HsaHbAcyclic`, §3.11); a load reads
neither from a write after it in happens-before nor from before, in coherence, a write before it
in happens-before (`HsaLoadValue`, §3.7 and §3.12.1); coherence is a strict order on the writes of
each byte (`HsaCoOrder`, the part of §3.7 on writes: irreflexive and transitive on the writes of
each byte, so with `CoTotal` a strict total order there); the coherent order of each byte is
consistent with happens-before and with what each load reads (`HsaCoLoc`, §3.7 and §3.12.1:
happens-before, reads-from, coherence and from-reads on the events of one byte have no cycle, so
CoRR, CoWR, CoRW and CoWW are refused within a thread and across threads through
synchronization); and
an atomic load that reads a byte from an atomic store of the same naturally aligned bytes reads no
byte from before that store in coherence (`HsaSingleCopy`, §3.3.2). HSA-happens-before (`HsaHB`)
is the transitive closure of program order, the scoped synchronization order (`HsaSSO`), here
§3.9.1's synchronization of an atomic release store or read-modify-write with an atomic acquire
load or read-modify-write of the same bytes, with inclusive scopes, that reads it or a later write
in coherence, and the barrier synchronization of AMDGPUUsage.md (`HsaBarSync`, AMDGPU-BAR-SW): a
release fence program-ordered before a barrier arrive synchronizes with an acquire fence
program-ordered after a barrier wait that the arrive barrier-executes-before (`HsaBarExec`), with
inclusive scopes, under R-AMD-BAR-PART's reading of barrier-participates-in as `HsaBarPart`:
`Cand.BarSW` with the wait not before the arrive in program order, the rule's uniqueness condition
unstated. That the synchronization then has at least the rule's pairs among the operations a
candidate represents holds only under the reading that a candidate's phase and CTA labels stand for
the pinned barrier object and its arrive-count intervals (R-AMD-BAR-PART), which no theorem
supplies; no inclusion of the two models is proved (barrier drops, arrive-count intervals and
barrier-modification-order are not represented).

Unstated or not modelled, so not filled in from PTX's rules (each recorded in the entry
R-AMD-UNSTATED and in `Cand.amdHolds`, where each such law holds of no candidate, so `AMD` does
not provide it):
* fence synchronization (HSA §3.9.2-3.9.4) and the sequentially consistent synchronization order
  (§3.10) are not modelled: `HsaSSO` has fewer edges than HSA's order, so `AMD` admits at least the
  executions HSA admits under this reading (it is weaker);
* the indivisibility of read-modify-writes in the coherent order, the global dependence order and
  its no-thin-air acyclicity (§3.8), and forward progress are not modelled (`rmwAtomic`, `ntaSem`,
  `ntaExit` and `memFair` are not provided);
* barriers order memory only through the fences around them (AMDGPU-BAR-SW, above; the barrier
  operations themselves synchronize execution only), so `edge barPhase` is the law of that
  synchronization; the arrive counts, drops and the one-as syncscope are unstated at this reading
  (R-AMD-BAR-PART), the barrier objects of GPUCore/AMDBar.lean are not the candidates', and the
  other `edge` kinds are not provided;
* the Fence-SC order of PTX's `fence.sc` has no HSA counterpart (`fenceSC` is not provided).

The contract: `ord` is HSA-happens-before at every location; `exempt` holds of two atomic
operations of the same bytes with inclusive scopes (no ordinary or special conflict, HSA §3.12.2);
a race (`Cand.HsaRace`, which `Contract.Race` at `AMD` is) makes a load undefined (`.undefRead`).
`AMD` applies at a launch when no candidate that the program supplies (`P.cands`) and that its
clauses admit has a race or an unaligned atomic access (`AMDWellDefined`, HSA §3.12.5 and §3.3.2;
`AMD.applies_iff`; races and unaligned accesses are counted at reached events only, so an event the
replay does not reach, one that waits for itself, voids nothing), and has no surviving law, so where
it does not apply, hardware admission admits
every numerically admissible candidate: UB voids the whole input (`.perInput`, which rule R7 reads
to ask a theorem over `AMD` for the applicability premise). `Applies` is a condition the model
imposes, not HSA's definition of a defined execution, and HSA-3.12.4-RACE and HSA-3.12.5-UB are
readings, not directions established against HSA. Each clause of the pinned chapter 3 is read in
its own term. Of the causes of an undefined operation, the model states two, an unordered ordinary
or special conflict (§3.12.3, a race of `AMD`) and an unaligned atomic access ("the operation is
undefined", §3.3.2, `Cand.HsaUnaligned`), and omits, for want of a notion of kernel arguments or
segments, the undefined loads of §3.3.3.1 ("any load from the kernel arguments by the dispatched
kernel is undefined" after a further update of their backing memory before the dispatch
completes) and §3.3.3.2 ("all reads from the readonly segment by that kernel are undefined" when
it is updated during the kernel's execution), and the operations that depend on an undefined value
(§3.12.3). For want of a notion of allocations or ownership it also omits two clauses that make no
load undefined and are omissions from program definedness: §3.3.4 makes an access to an allocation
that its allocation does not happen before, or that does not happen before its deallocation, and
a deallocation with no allocation before it, a second one or one by the other allocator's API,
"undefined behavior"; and §3.3.5 makes "the program" "undefined" when an agent accesses an address
that another agent owns, for which one store suffices, with no load and no result used
(GPUCoreTest/AMDContract.lean's `loneStore`). So an input can apply where HSA calls it undefined:
a load undefined by §3.3.3.1 or §3.3.3.2, with no conflict and no unaligned atomic, whose result is
used as an address, a coordinate of an image operation or a condition, makes HSA's execution
undefined (§3.12.5) and is no race of `AMD`; and an access §3.3.4 or §3.3.5 covers makes the
behaviour or the program undefined with no race of `AMD` at all. And an input can be
voided where HSA defines it: two unordered stores of one byte with no load are a race of `AMD` and
no HSA-race, and a race or an unaligned atomic access voids the input even when no undefined result
is used as an address, as a coordinate ("X is an image load or store operation and any of the
coordinates of the image operation X is the result of an undefined operation", §3.12.5) or as a
condition. The result is also about the supplied candidates that the clauses admit only: a
program's candidates are given, not generated from a program semantics (GPUCore/PTX95.lean's
`Prog`), so an input applies when each of them is refused by the clauses or has no race and no
unaligned atomic access (vacuously when every one is refused), and no theorem relates them to HSA's
valid candidate executions of a program. Where `AMD` applies, no execution of the raw model or of
hardware admission has a race (`AMD.not_race_of_applies`).

It provides D1's laws (`AMD.d1Laws`): `noReadFuture`, `noReadStale` (clauses), `coOrd` (from
`CoTotal`, `HsaHbCo` and `HsaHbAcyclic`), `ordAcyclic` (happens-before is transitive, so a cycle of
it is a cycle of one step), `chain` (happens-before composes), `coTotalStrong` and the soundness of
`ordAcyclic`. Every SC-consistent candidate is admitted by its clauses
(`Cand.SCConsistent.amdConsistent`: happens-before, and each step of the per-byte order of
`HsaCoLoc`, lie in SC order, `HsaHB.scOrd` and `HsaLocStep.scOrd`; a step of `HsaLocStepPo`, the
per-byte step with program order for happens-before, is one step of SC order,
`HsaLocStepPo.scStep`). `Cand.HsaCoLocPo` and `Cand.AMDConsistentPo` are the per-byte clause and
the clauses as they were at 0d1ae7b8, frozen: over `HsaLocStepPo` and over 0d1ae7b8's
happens-before `Cand.HsaHBPo` (program order or `HsaSSO`, no barrier synchronization), kept to
state the results of that revision over its relations and never changed with the live ones; the
live clauses imply them (`Cand.HsaCoLoc.coLocPo`,
`Cand.AMDConsistent.amdConsistentPo`), and GPUCoreTest/AMDContract.lean's `corrX` meets them and
not the live ones. `AMD.hbMeaning` reads every
certificate step as happens-before, so a certificate at `AMD` supplies its own steps of
happens-before; it is an interface, not a theorem derived from `AMD`'s laws.
GPUCoreTest/AMDContract.lean instantiates `D1Laws.ordAcyclic` and `StagedCert.ord` at `AMD` beside
their `PTX95` instances, shows candidates that `AMD` admits, and inputs at which it applies and does
not apply.
-/

@[expose] public section

namespace GPUCore.Registry

/-- **AMDGPU-MM-BASIS** (kind `mem`, stated, active, equal): LLVM's AMDGPU memory model is based on
the HSA memory model (AMDGPUUsage.md, Memory Scopes), which is the raw model of `AMD`. -/
def amdgpu_mm_basis : Entry :=
  { id := "AMDGPU-MM-BASIS", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨amdgpuUsage, "Memory Scopes", "The memory model supported is based on the HSA memory model [{ref}HSA <hsa>] which is based in turn on HRF-indirect with scope inclusion [{ref}HRF <hrf>]."⟩ }

/-- **R-AMD-CAND** (kind `mem`, reading, active): the reading of a PTX candidate as an HSA
candidate execution (the module docstring of GPUCore/AMDContract.lean), on targets without
workgroup cluster launch mode (GFX942 among them): PTX scopes as the AMDGPU scopes of the same
extent, strong operations as atomics, inclusive scopes as mutual `Label.Includes` with `.cluster`
read as agent scope (`Label.hsaNorm`), and coherence as the coherent order on stores. -/
def r_amd_cand : Entry :=
  { id := "R-AMD-CAND", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.5", "Candidate executions are a subset of plausible executions in which a requisite set of observable apparent orders of operations (both ordinary and special), defined below, exist and are consistent."⟩,
      ⟨amdgpuMemoryModel, "AMDGPU scopes", "These are arranged from largest scope (system scope) to smallest scope (\"singlethread\")."⟩,
      ⟨amdgpuMemoryModel, "Inclusive Scopes", "Two operations X and Y are said to have inclusive scopes if their common scope instance contains both X and Y."⟩,
      ⟨amdgpuUsage, "Memory Scopes", "On targets that do not support workgroup cluster launch mode, this behaves like agent scope instead."⟩,
      ⟨amdgpuUsage, "AMDGPU Load-Visible Implementation", "gfx942 - global_load_dwordx4 - - sc0 - sc1 - sc1 - sc0 sc1"⟩]
      "A PTX candidate read as an HSA candidate execution on a target without workgroup cluster launch mode (GFX942 among them), the only targets AMD describes: the PTX scopes cta, gpu and sys are the AMDGPU work-group, agent and system scopes, and the PTX scope cluster is read as the agent scope, as cluster scope behaves on such targets and as GFX942 implements it (the same cache bits as agent scope); on a target with workgroup cluster launch mode, cluster scope is narrower than agent scope and this reading does not hold; a strong operation is atomic and a weak one ordinary; two operations have inclusive scopes when the scope of each, so read, includes the other's thread; the candidate's coherence is the coherent order on stores. The wavefront and single-thread scopes are not represented" }

/-- **HSA-3.7-COHERENT** (kind `mem`, stated, active, weaker): HSA §3.7, a total coherent order of
the loads and stores of each byte. `Cand.CoTotal` states its part on stores only: coherence relates
every two distinct overlapping writes. A candidate's coherence does not order loads (their place is
read by R-AMD-LOAD-VALUE and R-AMD-CO-LOC), so the clause is a consequence of the text on writes
and asks less than it (weaker). -/
def hsa_coherent_total : Entry :=
  { id := "HSA-3.7-COHERENT", kind := "mem", status := .active, dir := "weaker",
    ev := .stated ⟨hsaPsa, "3.7", "For any given byte location L in any segment, there is an apparent, total Coherent Order ( ) of all loads and stores in an HSA-race-free program."⟩ }

/-- **HSA-3.9.1-SSO** (kind `mem`, stated, active, weaker): HSA §3.9 and §3.9.1, the scoped
synchronization order of an atomic release with an atomic acquire (`Cand.HsaSSO`); fence
synchronization (§3.9.2-3.9.4) is not modelled, so the order has fewer edges (weaker). -/
def hsa_sso : Entry :=
  { id := "HSA-3.9.1-SSO", kind := "mem", status := .active, dir := "weaker",
    ev := .stated ⟨hsaPsa, "3.9", "In the execution of an HSA-race-free program, acquire operations are ordered after any prior release operation that specifies (directly or indirectly through inclusion) the same scope."⟩ }

/-- **HSA-3.11-HB** (kind `mem`, stated, active, equal): HSA §3.11, HSA-happens-before is the
transitive closure of scoped synchronization order and program order (`Cand.HsaHB`, whose
synchronization also has AMDGPU-BAR-SW's barrier edges). -/
def hsa_hb : Entry :=
  { id := "HSA-3.11-HB", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨hsaPsa, "3.11", "Formally, HSA-happens-before is the irreflexive transitive closure of scope synchronization order and program order ( )."⟩ }

/-- **HSA-3.11-ACYCLIC** (kind `mem`, stated, active, equal): HSA §3.11, happens-before has no
cycle (`Cand.HsaHbAcyclic`). -/
def hsa_hb_acyclic : Entry :=
  { id := "HSA-3.11-ACYCLIC", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨hsaPsa, "3.11", "There can be no cycle in happens-before."⟩ }

/-- **HSA-3.12.1-HB-CO** (kind `mem`, stated, active, equal): HSA §3.12.1, happens-before is
consistent with each coherent order (`Cand.HsaHbCo`). -/
def hsa_hb_co : Entry :=
  { id := "HSA-3.12.1-HB-CO", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨hsaPsa, "3.12.1", "order must be consistent with each coherent order in the candidate execution."⟩ }

/-- **R-AMD-LOAD-VALUE** (kind `mem`, reading, active): HSA §3.7 and §3.12.1, the value of a load,
read on reads-from and the coherence of stores (`Cand.HsaLoadValue`): a load does not read from a
write after it in happens-before, nor from before, in coherence, a write before it in
happens-before. -/
def r_amd_load_value : Entry :=
  { id := "R-AMD-LOAD-VALUE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.12.1", "Value of a load: In a well-defined execution, a load (ordinary or atomic) from byte location L will always observe the most recent store in the coherent order of byte location L."⟩,
      ⟨hsaPsa, "3.7", "Each byte of a load will observe the value produced by the most recent store to the same byte location in the coherent order."⟩]
      "The coherent order orders the loads of a byte with its stores, consistently with happens-before, and a load observes the most recent store before it; on a candidate, whose coherence orders stores only, a load does not read a byte from a store after it in happens-before, nor from a store (or the initial value) before, in coherence, a store of that byte before the load in happens-before" }

/-- **HSA-3.12.2-CONFLICT** (kind `mem`, stated, active, equal): HSA §3.12.2, an ordinary conflict
needs an ordinary operation, so two atomics of the same bytes with inclusive scopes are exempt
(`Cand.HsaExempt`). -/
def hsa_conflict : Entry :=
  { id := "HSA-3.12.2-CONFLICT", kind := "mem", status := .active, dir := "equal",
    ev := .stated ⟨hsaPsa, "3.12.2", "Ordinary conflict: Two operations X and Y conflict iff they access one or more common byte locations, at least one is a write, and at least one is an ordinary data operation."⟩ }

/-- **HSA-3.12.4-RACE** (kind `mem`, reading, active): HSA §3.12.4, a race is an undefined load
(`AMD`'s outcome `.undefRead`), read as `Cand.HsaRace` (`Contract.Race` at `AMD`): a conflicting
pair of reached events unordered by happens-before and not exempt, two stores included. It is the
model's reading, not a direction established against HSA, because the model omits causes of an
undefined load that the pinned chapter 3 lists. It states one, an ordinary or special conflict of
the load, or of the store it reads, with a store unordered with it (§3.12.3; neither conflict is
exempt, since an ordinary one has a weak access and a special one different sizes or no inclusive
scopes). It treats an unaligned atomic access (§3.3.2) apart, in `AMDWellDefined`
(HSA-3.3.2-ALIGN). It omits, having no notion of kernel arguments or segments, the loads the pinned
text calls undefined: any load from the kernel arguments after a further update of their backing
memory before the dispatch completes (§3.3.3.1, "is undefined"), every read of the readonly segment
by a kernel during whose execution it is updated (§3.3.3.2, "are undefined"), and a load that
depends on an undefined value from one of these (§3.12.3). §3.3.4 ("undefined behavior") and
§3.3.5 ("the program is undefined") make no load undefined and are not read here: they are
omissions from program definedness (HSA-3.12.5-UB). No predicate of the model states the
executions that meet the omitted rules, so the domain cannot be restricted to them. A load
undefined by §3.3.3.1, with no conflict, is an HSA-race and no race of `AMD`
(GPUCoreTest/AMDContract.lean's `karg`, a store and a load of disjoint bytes, as the model sees
such a kernel-argument update and load), and so is an unaligned atomic load alone (`unal`). Two
unordered ordinary stores of one byte with no load are a race of `AMD` and no HSA-race
(`twoS_race_noLoad`). So neither contains the other. -/
def hsa_race : Entry :=
  { id := "HSA-3.12.4-RACE", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.12.4", "HSA-race: An HSA-race occurs iff either an ordinary or atomic load is undefined."⟩,
      ⟨hsaPsa, "3.3.3.1", "If there is a race between the kernarg backing memory updates and the release to the packet processor of the dispatch packet, or a further update occurs before the dispatch packet completes then any load from the kernel arguments by the dispatched kernel is undefined."⟩,
      ⟨hsaPsa, "3.3.3.2", "If a readonly segment update api call occurs during a kernel execution accessing the readonly segment then all reads from the readonly segment by that kernel are undefined."⟩,
      ⟨hsaPsa, "3.12.3", "Note that any operation depending on an undefined value is itself undefined."⟩]
      "An HSA-race is an undefined load; the model reads it as a conflicting pair of reached events, two stores included, unordered by happens-before and not exempt (atomics of the same bytes with inclusive scopes), which states the ordinary and special conflicts of 3.12.3 and counts two unordered stores with no load, which HSA does not. The model has no kernel arguments or readonly segment, so it omits the loads that 3.3.3.1 (any load from the kernel arguments) and 3.3.3.2 (all reads from the readonly segment) call undefined, and the loads that depend on them (3.12.3); an unaligned atomic (3.3.2) is treated apart, by the applicability condition. 3.3.4 (undefined behavior) and 3.3.5 (an undefined program) make no load undefined; they are omissions from program definedness, read by HSA-3.12.5-UB. Neither the model's races nor HSA's contain the other, so this is a reading of the model, not a direction against HSA" }

/-- **HSA-3.12.5-UB** (kind `mem`, reading, active): HSA §3.12.5, an HSA program is undefined when
one of its valid candidate executions is, and an execution is undefined when an undefined result is
used as an address, as a coordinate of an image load or store, or as a condition. `AMD` applies at
a launch exactly when no candidate that the program supplies (`P.cands`) and its clauses admit has
a race of `AMD` or an unaligned atomic access (`AMDWellDefined`, `AMD.applies_iff`); where it does
not apply, with no surviving law, hardware admission admits every numerically admissible
candidate, so a race or an unaligned atomic in one of those candidates voids the whole input (the
UB scope `.perInput`). That condition is the model's, not HSA's definition of a defined execution,
and the entry is the model's reading, not a direction established against HSA. `AMD` can apply
where HSA calls the program undefined: by the undefined loads that the model omits
(HSA-3.12.4-RACE lists them: §3.3.3.1's kernel arguments, §3.3.3.2's readonly segment and §3.12.3's
dependence on them), a load can be undefined with no race of `AMD` and no unaligned atomic, and its
result used as an address or a condition makes HSA's execution undefined; by the two clauses the
model omits from program definedness, which make no load undefined: §3.3.4's "undefined behavior"
of an access to an allocation outside its allocation and deallocation (and of a deallocation with
no allocation before it, a second one or one by the other allocator's API), and §3.3.5's
"undefined" program, in which an agent accesses an address another agent owns, for which one store
suffices, with no load and no result used (GPUCoreTest/AMDContract.lean's `loneStore`, at which
`AMD` applies); and vacuously, when the clauses refuse each supplied candidate,
since the supplied candidates are given, not generated from a program semantics
(GPUCore/PTX95.lean's `Prog`), and no theorem relates them to HSA's valid candidate executions.
`AMD` can void an input HSA defines: one whose race or unaligned atomic gives no address, image
coordinate or condition, or whose race is two stores with no load. -/
def hsa_ub_program : Entry :=
  { id := "HSA-3.12.5-UB", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.12.5", "An HSA program is well-defined iff all valid candidate executions of the program are well-defined executions; otherwise, it is undefined."⟩,
      ⟨hsaPsa, "3.12.5", "X is a load or store operation and the address of X is the result of an undefined operation"⟩,
      ⟨hsaPsa, "3.12.5", "X is a conditional operation and the condition of X is the result of an undefined operation."⟩,
      ⟨hsaPsa, "3.3.3.1", "If there is a race between the kernarg backing memory updates and the release to the packet processor of the dispatch packet, or a further update occurs before the dispatch packet completes then any load from the kernel arguments by the dispatched kernel is undefined."⟩,
      ⟨hsaPsa, "3.3.4", "If there is a call A to an HSA Runtime or OS memory allocation API that returns a memory allocation M; and there is a memory operation B that reads, writes or read-modify-writes a memory location that is a member of M; then it is undefined behavior unless A happens-before B."⟩,
      ⟨hsaPsa, "3.3.5", "If an agent accesses an address that is owned by another agent then the program is undefined."⟩]
      "A program is undefined when one of its valid candidate executions is, and an execution is undefined when an undefined result is used as an address, an image coordinate or a condition; the model reads a program as defined at a launch when no candidate it supplies that the clauses admit has a race of the model or an unaligned atomic access at a reached event, and voids the whole input otherwise. That is a condition the model imposes, not HSA's definition: the undefined loads the model omits (kernel arguments 3.3.3.1, the readonly segment 3.3.3.2, and dependence on them 3.12.3), and the two clauses it omits from program definedness, which make no load undefined (3.3.4's undefined behavior of an access outside an allocation's lifetime, and 3.3.5's undefined program when an agent accesses an address another agent owns, for which a lone store suffices), leave inputs HSA calls undefined where the model applies, and a race or an unaligned atomic whose result is never used as an address, a coordinate or a condition voids an input HSA defines, so neither contains the other" }

/-- **HSA-3.7-CO-ORDER** (kind `mem`, stated, active, weaker): HSA §3.7, the coherent order of each
byte is an order. `Cand.HsaCoOrder` states that coherence is irreflexive and transitive on the
writes of each byte: a consequence of §3.7's total order of loads and stores on its writes only.
Totality on the writes is `Cand.CoTotal`'s (HSA-3.7-COHERENT), and the place of the loads is read
by R-AMD-LOAD-VALUE and R-AMD-CO-LOC, so the clause asks less than the text (weaker). -/
def hsa_co_order : Entry :=
  { id := "HSA-3.7-CO-ORDER", kind := "mem", status := .active, dir := "weaker",
    ev := .stated ⟨hsaPsa, "3.7", "For any given byte location L in any segment, there is an apparent, total Coherent Order ( ) of all loads and stores in an HSA-race-free program."⟩ }

/-- **R-AMD-CO-LOC** (kind `mem`, reading, active): HSA §3.7 and §3.12.1, the coherent order of each
byte, which orders its loads and stores, is consistent with program order and with
happens-before, and each load observes the most recent store before it; read on a candidate, whose
coherence orders stores only, as no cycle of happens-before, reads-from, coherence and from-reads
among the events of one byte (`Cand.HsaCoLoc`). -/
def r_amd_co_loc : Entry :=
  { id := "R-AMD-CO-LOC", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.7", "The coherent order must be consistent with program order ( . )."⟩,
      ⟨hsaPsa, "3.12.1", "order must be consistent with each coherent order in the candidate execution."⟩,
      ⟨hsaPsa, "3.7", "Each byte of a load will observe the value produced by the most recent store to the same byte location in the coherent order."⟩]
      "The coherent order of a byte orders its loads and stores, consistently with program order (3.7) and with happens-before (3.12.1), which contains program order, and each load of the byte observes the most recent store before it; on a candidate, whose coherence orders stores only, happens-before between two accesses of the byte, reads-from of the byte, coherence between two writes of it, and from-reads of it (a load before a store that is later in coherence than the store it reads, or than the initial value) have no cycle, so a load that happens after another load of the byte reads no store that is earlier in coherence than the one the other reads, across threads through synchronization as within a thread" }

/-- **HSA-3.3.2-SCA** (kind `mem`, stated, active, weaker): HSA §3.3.2, atomic loads and stores are
single-copy atomic: an atomic load that reads a byte from an atomic store of the same naturally
aligned bytes reads none of them from before that store in coherence (`Cand.HsaSingleCopy`;
read-modify-writes included as loads and as stores). Coherence orders whole writes, so two
overlapping stores are inserted into the coherent order of every common byte in one order. Pairs
that overlap partially are not covered, where HSA's definition covers every overlapping pair
(weaker); an atomic operation that is not naturally aligned is undefined in HSA, and an input with
one in a candidate the clauses admit is voided (HSA-3.3.2-ALIGN). -/
def hsa_single_copy : Entry :=
  { id := "HSA-3.3.2-SCA", kind := "mem", status := .active, dir := "weaker",
    ev := .stated ⟨hsaPsa, "3.3.2", "Atomic loads and stores are single-copy atomic."⟩ }

/-- **HSA-3.3.2-ALIGN** (kind `mem`, reading, active; stricter on its domain, the candidates the
program supplies that `AMD`'s clauses admit and whose events are all reached, `Cand.AllReached`,
which the value's gloss names):
HSA §3.3.2, an atomic operation at an address that is not naturally aligned is undefined.
`Cand.HsaUnaligned` is a reached atomic (strong) access whose address is not a multiple of its
size, and `AMD` does not apply at a launch where a candidate that the program supplies and its
clauses admit has one (`AMDWellDefined`), so it voids the whole input where HSA makes the one
operation undefined (stricter). The clause has one cause, the quoted one. The direction assumes
that the model represents every operation HSA executes as a reached event of the candidate:
`Cand.HsaUnaligned` counts reached events only, and an event that waits for itself (a dependency
on itself is an edge of `Cand.PreservedRfBar`) is not reached, so a candidate whose one unaligned
atomic load depends on itself is admitted, has no `Cand.HsaUnaligned`, and `AMD` applies to it
(GPUCoreTest/AMDContract.lean's `unalDep`). The stated domain is therefore restricted to the
candidates whose events are all reached (`Cand.AllReached`, which excludes `unalDep`), where
`Cand.HsaUnaligned` is exactly a strong access at an address that is not a multiple of its size
(`Cand.HsaUnaligned.iff_of_allReached`); on that domain the direction holds against the clause's
one cause. The other causes of undefined behaviour are HSA-3.12.4-RACE's and HSA-3.12.5-UB's,
which are readings. The entry is a reading of the one quote whose gloss states the direction with
its domain, since a direction with a domain has no field of `Entry` (`dir` is one of
`entryDirs`): a consumer reads the domain from the value (`ev`'s gloss), not only from this text,
and `AMD`'s applicability is unchanged. -/
def hsa_align : Entry :=
  { id := "HSA-3.3.2-ALIGN", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.3.2", "If an address that is not naturally aligned is used for an atomic operation then the operation is undefined."⟩]
      "Stricter on the candidates whose events are all reached (Cand.AllReached), among those the program supplies that satisfy the clauses: there an unaligned atomic access (Cand.HsaUnaligned) is exactly a strong access at an address that is not a multiple of its size (Cand.HsaUnaligned.iff_of_allReached), and the model does not apply at a launch where such a candidate has one (AMDWellDefined), so it voids the whole input where HSA makes the one operation undefined; off that domain no direction is stated: the clause counts reached events only, so a candidate whose one unaligned atomic load waits for itself satisfies the clauses, has no unaligned access, and the model applies to it" }

/-- **AMDGPU-BAR-SW** (kind `mem`, reading, active; no direction stated for the contract):
AMDGPUUsage.md, synchronizes-with Using Barriers: a release fence program-ordered before a barrier
arrive synchronizes with an acquire fence program-ordered after a barrier wait that the arrive
barrier-executes-before, with inclusive scopes (`Cand.HsaBarSync`, read under R-AMD-BAR-PART).
What is read, not proved: (i) barrier-participates-in is read as `Cand.HsaBarPart`, an arrive and
a wait with equal barrier, phase and CTA labels (`Cand.BarSW`) and the wait not before the arrive
in program order, with the rule's uniqueness condition left out. The pinned rule defines
participation by the barrier object and its arrive-count intervals and derives the phase from
participation; that `HsaBarPart` has at least the rule's pairs holds only under the reading that a
candidate's phase and CTA labels stand for that object and those intervals (R-AMD-BAR-PART), which
no theorem supplies. Under that reading barrier-executes-before and the synchronization have at
least the rule's pairs, and happens-before (`Cand.HsaHB`) at least the rule's edges. (ii) More
happens-before edges make each clause that forbids a happens-before edge stricter, by reading
their text: `Cand.HsaHbAcyclic`, `Cand.HsaHbCo`, both conjuncts of `Cand.HsaLoadValue`, and
`Cand.HsaCoLoc` (whose step `Cand.HsaLocStep` contains happens-before); `WellFormed`, `CoTotal`,
`Cand.HsaCoOrder` and `Cand.HsaSingleCopy` do not mention it. They make the race clause weaker: a
race (`Cand.HsaRace`) needs two events unordered both ways, so an added edge can remove one
(GPUCoreTest/AMDDirection.lean proves `HsaRace` antitone in the order it reads), and
`AMDWellDefined` (no race among the consistent candidates) then holds at least as often, so the
program-definedness side is weaker. (iii) So no direction is stated for the contract as a whole,
nor off the represented operations: the pinned rule lets a barrier drop participate in a wait as
an arrive does and orders a barrier's operations by barrier-modification-order, and a candidate
represents neither (R-AMD-BAR-PART). No theorem shows the two relations equal or ordered. -/
def amd_bar_sync : Entry :=
  { id := "AMDGPU-BAR-SW", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨amdgpuUsage, "synchronizes-with Using Barriers", "A release fence FR synchronizes-with an acquire fence FA in address space AS if there exist a barrier arrive A and barrier wait W such that: - FR is program-ordered before A. - A barrier-executes-before W. - W is program-ordered before FA. - FR and FA have {ref}inclusive scopes<amdgpu-inclusive-scopes>. - Both fences include AS in their sets of synchronized address spaces."⟩]
      "No direction for the contract. Read, not proved: barrier-participates-in is read as Cand.HsaBarPart (equal barrier, phase and CTA labels, Cand.BarSW, the wait not before the arrive in program order, uniqueness left out), which has at least the rule's pairs only under the reading that a candidate's phase and CTA labels stand for the barrier object and its arrive-count intervals (R-AMD-BAR-PART), which no theorem supplies; then happens-before has at least the rule's edges. Added happens-before edges make Cand.HsaHbAcyclic, Cand.HsaHbCo, Cand.HsaLoadValue and Cand.HsaCoLoc stricter (by reading) and Cand.HsaRace and AMDWellDefined weaker (an added edge can remove a race), so no direction follows for the contract. Barrier drops, which the rule lets participate in a wait, and barrier-modification-order are not represented" }

/-- **R-AMD-BAR-PART** (kind `mem`, reading, active): the reading of AMDGPU's barrier terms on a
PTX candidate. A candidate has no barrier object state (expected and arrive counts, drops,
barrier-modification-order), so barrier-participates-in is read as `Cand.HsaBarPart`: an arrive
and a wait of the same barrier, phase and CTA (`Cand.BarSW`), the phase standing for the
arrive-count intervals, with the wait not before the arrive in thread-barrier order, read as
program order (two operations on one barrier, which program order relates only within one thread);
the uniqueness condition (the arrive participates in no other distinct wait of the wait's thread)
is unstated, so the relation errs toward more pairs; and barrier-executes-before as the transitive
closure of program order and that relation on barrier operations (`Cand.HsaBarExec`). A
candidate has one address space, so the fences' address-space condition holds of every two fences;
labels have no one-as syncscope, so every fence is of the pairing kind; and the barrier objects of
GPUCore/AMDBar.lean are not those of the candidates. The arrive counts, drops, the uniqueness
condition and the one-as syncscope are recorded as unstated at this reading, and none is filled in
from PTX's rules. -/
def r_amd_bar_part : Entry :=
  { id := "R-AMD-BAR-PART", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨llvm, "Barrier-participates-in", "A barrier operation X barrier-participates-in a barrier wait W if and only if all of the following is true: - X and W are both performed on the same barrier object BO. - X is a barrier arrive or drop operation. - X does not barrier-participate-in another distinct barrier wait W' in the same thread as W. - W -> X not in thread-barrier-order<BO>. - All dependent constraint and relations are satisfied as well."⟩,
      ⟨llvm, "Barrier-executes-before", "A barrier operation A barrier-executes-before another barrier operation B if any of the following is true: - A -> B in program-order. - A -> B in barrier-participates-in. - A barrier-executes-before some barrier operation X, and X barrier-executes-before B."⟩,
      ⟨llvm, "Execution Model", "Barriers only synchronize execution and do not affect the visibility of memory operations between threads."⟩,
      ⟨amdgpuUsage, "synchronizes-with Using Barriers", "A fence that specifies a {ref}one-as syncscope<amdgpu-one-as> cannot be paired in this manner with a barrier."⟩]
      "A PTX candidate has no barrier object state (expected and arrive counts, drops, barrier-modification-order): barrier-participates-in is read as Cand.HsaBarPart, an arrive and a wait of the same barrier, phase and CTA (Cand.BarSW), the phase standing for the arrive-count intervals, with the wait not before the arrive in thread-barrier order, read as program order between the two operations on one barrier (program order relates only events of one thread); the condition that the arrive participates in no other distinct wait in the wait's thread is unstated, so the relation relates an arrive to every such wait; that it has at least the rule's pairs holds only under the reading that a candidate's phase and CTA labels stand for the pinned barrier object and its arrive-count intervals, which no theorem supplies, and no inclusion of the two relations is proved (raceOver_anti in GPUCoreTest/AMDDirection.lean is antitonicity under an inclusion assumed on one candidate); and barrier-executes-before as the transitive closure of program order and that relation on barrier operations (Cand.HsaBarExec). A candidate has one address space, so the condition on the fences' synchronized address spaces holds; labels have no one-as syncscope, so no fence is excluded by it; the barrier objects of GPUCore/AMDBar.lean are not the candidates'. The arrive counts, drops and the one-as syncscope are unstated at this reading and are not filled in from PTX's rules; the barrier operations themselves order no memory" }

/-- **R-AMD-UNSTATED** (kind `mem`, reading, active): the behaviours `AMD` leaves unmodelled at
this reading, none filled in from PTX's rules: fence synchronization and the sequentially
consistent synchronization order, read-modify-write indivisibility, the global dependence order,
forward progress, the barrier edges other than one phase of a CTA barrier and PTX's Fence-SC
order. Read-modify-write indivisibility is the law `rmwAtomic` (R-RMW-SERIAL's form, every byte
of two serial read-modify-writes), which `amdHolds` sets False. A narrower consequence of the
modelled rules is proved elsewhere (B340): GPUCore/ParInst.lean's `amd_rmwAtomic`, per byte and at
every scope, from coherence totality and R-AMD-CO-LOC; it is not this law, and whether
`AMDConsistent` implies `Cand.RmwSerial` is not proved. -/
def r_amd_unstated : Entry :=
  { id := "R-AMD-UNSTATED", kind := "mem", status := .active, dir := "reading",
    ev := .reading [⟨hsaPsa, "3.8", "The acyclic requirement also prohibits out-of-thin-air values."⟩]
      "Not modelled by AMD at this reading, and not filled in from PTX's rules: fence synchronization (HSA 3.9.2-3.9.4) and the sequentially consistent synchronization order (3.10), so happens-before has fewer edges and the model is weaker; the indivisibility of read-modify-writes, the global dependence order and its no-thin-air acyclicity (3.8), and forward progress; the edges other than one phase of a CTA barrier (AMDGPU-BAR-SW gives that one through fences); and PTX's Fence-SC order, which has no HSA counterpart. The laws rmwAtomic, ntaSem, ntaExit, memFair, fenceSC and every edge law but edge barPhase hold of no candidate under AMD" }

/-- The registry entries of GPUCore/AMDContract.lean, in their order. -/
def amdMemory : List Entry :=
  [amdgpu_mm_basis, r_amd_cand, hsa_coherent_total, hsa_sso, hsa_hb, hsa_hb_acyclic, hsa_hb_co,
   r_amd_load_value, hsa_conflict, hsa_race, hsa_ub_program, hsa_co_order, r_amd_co_loc,
   hsa_single_copy, hsa_align, amd_bar_sync, r_amd_bar_part, r_amd_unstated]

end GPUCore.Registry

namespace GPUCore

/-- **R-AMD-CAND**, the scope of a label as `AMD` reads it, on targets without workgroup cluster
launch mode (GFX942 among them): `.cluster` is read as `.gpu`, the agent scope (AMDGPUUsage.md,
Memory Scopes: cluster scope behaves as agent scope on such targets, and GFX942 implements both
with the same cache bits); every other scope and field is kept. On a target with workgroup cluster
launch mode the reading does not hold, and `AMD` does not describe such a target. -/
def PTX.Label.hsaNorm (l : PTX.Label) : PTX.Label :=
  { l with scope := match l.scope with
    | .cluster => .gpu
    | s => s }

namespace PTX.Cand

variable (X : Cand)

/-- `a` and `b` have inclusive scopes (R-AMD-CAND): the scope of each, with `.cluster` read as
agent scope (`Label.hsaNorm`, on both labels), includes the other's thread. -/
def HsaInclusive (a b : X.E) : Prop :=
  (X.lab a).hsaNorm.Includes (X.lab b).hsaNorm ∧ (X.lab b).hsaNorm.Includes (X.lab a).hsaNorm

/-- **HSA-3.9.1-SSO**, the scoped synchronization order of an atomic release with an atomic
acquire (HSA §3.9.1, under R-AMD-CAND): `a` is an atomic write or read-modify-write with release
semantics, `b` an atomic read or read-modify-write with acquire semantics of the same bytes, with
inclusive scopes, and `b` reads some byte from `a` or from a write after `a` in coherence. -/
@[clause Registry.hsa_sso Registry.r_amd_cand]
def HsaSSO (a b : X.E) : Prop :=
  (X.lab a).IsWrite ∧ (X.lab a).Strong ∧ (X.lab a).Releasing ∧
  (X.lab b).IsRead ∧ (X.lab b).Strong ∧ (X.lab b).Acquiring ∧
  (X.lab a).SameBytes (X.lab b) ∧ X.HsaInclusive a b ∧
  ∃ ℓ, X.rf a b ℓ ∨ ∃ w, X.co a w ∧ X.rf w b ℓ

/-- `a` is a barrier operation: an arrive or a wait. -/
def HsaBarOp (a : X.E) : Prop := (X.lab a).kind = .barArrive ∨ (X.lab a).kind = .barWait

/-- **barrier-participates-in** under R-AMD-BAR-PART: the arrive `x` and the wait `w` are of one
barrier, phase and CTA (`Cand.BarSW`), and `w` is not before `x` in thread-barrier order, read as
program order (`x` and `w` are operations on one barrier, and program order relates only events of
one thread). The rule's uniqueness condition (`x` participates in no other distinct wait of `w`'s
thread) is not stated: `x` is related to every such wait. That the relation has at least the
rule's pairs among the operations a candidate represents holds only under the reading that a
candidate's phase and CTA labels stand for the pinned barrier object and its arrive-count intervals
(R-AMD-BAR-PART), which no theorem supplies; no inclusion of the two relations is proved
(GPUCoreTest/AMDDirection.lean's `raceOver_anti` is antitonicity under an inclusion assumed on one
candidate). -/
def HsaBarPart (x w : X.E) : Prop := X.BarSW x w ∧ ¬ X.po w x

/-- **barrier-executes-before** under R-AMD-BAR-PART: the transitive closure of program order and
barrier-participates-in (`HsaBarPart`) on barrier operations. -/
def HsaBarExec (a b : X.E) : Prop :=
  Relation.TransGen (fun x y => X.HsaBarOp x ∧ X.HsaBarOp y ∧ (X.po x y ∨ X.HsaBarPart x y)) a b

/-- **AMDGPU-BAR-SW**, synchronization through a barrier (under R-AMD-BAR-PART): `a` is a release
fence and `b` an acquire fence with inclusive scopes, `a` is program-ordered before a barrier
arrive, which barrier-executes-before a barrier wait (`HsaBarExec`) program-ordered before `b`. -/
@[clause Registry.amd_bar_sync Registry.r_amd_bar_part]
def HsaBarSync (a b : X.E) : Prop :=
  (X.lab a).kind = .fence ∧ (X.lab a).Releasing ∧ (X.lab b).kind = .fence ∧
  (X.lab b).Acquiring ∧ X.HsaInclusive a b ∧
  ∃ A W, X.po a A ∧ (X.lab A).kind = .barArrive ∧ X.HsaBarExec A W ∧
    (X.lab W).kind = .barWait ∧ X.po W b

/-- A step of HSA-happens-before: program order, the scoped synchronization order, or the
synchronization through a barrier. -/
def HsaStep (a b : X.E) : Prop := X.po a b ∨ X.HsaSSO a b ∨ X.HsaBarSync a b

/-- **HSA-3.11-HB**, HSA-happens-before (HSA §3.11): the transitive closure of program order and
the synchronization, scoped (`HsaSSO`) or through a barrier (`HsaBarSync`). -/
@[clause Registry.hsa_hb]
def HsaHB (a b : X.E) : Prop := Relation.TransGen X.HsaStep a b

/-- **HSA-3.11-ACYCLIC**: happens-before has no cycle. -/
@[clause Registry.hsa_hb_acyclic]
def HsaHbAcyclic : Prop := ∀ a, ¬ X.HsaHB a a

/-- **HSA-3.12.1-HB-CO**: happens-before is consistent with coherence, so no two writes are
ordered one way in coherence and the other way in happens-before. -/
@[clause Registry.hsa_hb_co]
def HsaHbCo : Prop := ∀ w w', X.co w w' → ¬ X.HsaHB w' w

/-- **R-AMD-LOAD-VALUE**, the value of a load (HSA §3.7 and §3.12.1): a read does not read a byte
from a write after it in happens-before, nor a byte of a write before it in happens-before from
before that write in coherence (`ReadsBefore`, the initial value included). -/
@[clause Registry.r_amd_load_value]
def HsaLoadValue : Prop :=
  (∀ r w ℓ, X.HsaHB r w → ¬ X.rf w r ℓ) ∧ (∀ w r ℓ, X.HsaHB w r → ¬ X.ReadsBefore r w ℓ)

/-- **HSA-3.7-CO-ORDER**: coherence is a strict order on the writes of each byte, irreflexive on
the events that access a byte and transitive on three events that access one byte. -/
@[clause Registry.hsa_co_order]
def HsaCoOrder : Prop :=
  (∀ ℓ w, (X.lab w).Byte ℓ → ¬ X.co w w) ∧
    ∀ ℓ a b c, (X.lab a).Byte ℓ → (X.lab b).Byte ℓ → (X.lab c).Byte ℓ →
      X.co a b → X.co b c → X.co a c

/-- A step of the order of the byte `ℓ` (R-AMD-CO-LOC): `a` and `b` both access `ℓ`, and `a`
happens before `b` (`HsaHB`, which contains program order), `b` reads `ℓ` from `a`, `a` precedes
`b` in coherence, or `a` is not `b` and reads `ℓ` from before the write `b` in coherence
(`ReadsBefore`, the initial value included: a from-read). -/
def HsaLocStep (ℓ : ℕ) (a b : X.E) : Prop :=
  (X.lab a).Byte ℓ ∧ (X.lab b).Byte ℓ ∧
    (X.HsaHB a b ∨ X.rf a b ℓ ∨ X.co a b ∨ (a ≠ b ∧ X.ReadsBefore a b ℓ))

/-- The per-byte step of program order, reads-from, coherence and from-reads at the byte `ℓ`: `a`
and `b` both access `ℓ`, and `a` precedes `b` in program order, `b` reads `ℓ` from `a`, `a`
precedes `b` in coherence, or `a` is not `b` and reads `ℓ` from before the write `b` in coherence
(`ReadsBefore`, the initial value included: a from-read). `HsaLocStep` contains it, with
happens-before in place of program order (`HsaLocStepPo.locStep`); each of its steps is one step of
SC order (`HsaLocStepPo.scStep`), where a step of `HsaLocStep` is a path. -/
def HsaLocStepPo (ℓ : ℕ) (a b : X.E) : Prop :=
  (X.lab a).Byte ℓ ∧ (X.lab b).Byte ℓ ∧
    (X.po a b ∨ X.rf a b ℓ ∨ X.co a b ∨ (a ≠ b ∧ X.ReadsBefore a b ℓ))

/-- **R-AMD-CO-LOC**, the coherent order of each byte consistent with program order (HSA §3.7) and
with happens-before (HSA §3.12.1): the steps of the order of each byte (`HsaLocStep`) have no
cycle. -/
@[clause Registry.r_amd_co_loc]
def HsaCoLoc : Prop := ∀ ℓ a, ¬ Relation.TransGen (X.HsaLocStep ℓ) a a

/-- The per-byte clause of `AMD` as it was at 0d1ae7b8: the steps of the order of each byte with
program order in place of happens-before (`HsaLocStepPo`, which is 0d1ae7b8's `HsaLocStep`) have no
cycle. It is not a clause of `AMD`: `HsaCoLoc`, the live clause, implies it (`HsaCoLoc.coLocPo`,
since a cycle of `HsaLocStepPo` is a cycle of `HsaLocStep`), and not conversely
(GPUCoreTest/AMDContract.lean's `corrX` meets it and not `HsaCoLoc`); it states the results of
that revision over its relation. -/
def HsaCoLocPo : Prop := ∀ ℓ a, ¬ Relation.TransGen (X.HsaLocStepPo ℓ) a a

/-- **HSA-3.3.2-SCA**, single-copy atomicity (HSA §3.3.2): an atomic (strong) read `r` of the same
naturally aligned bytes as an atomic write `w` that reads some byte from `w` reads no byte of `w`
from before `w` in coherence (`ReadsBefore`, the initial value included). -/
@[clause Registry.hsa_single_copy]
def HsaSingleCopy : Prop :=
  ∀ r w, (X.lab r).IsRead → (X.lab w).IsWrite → (X.lab r).Strong → (X.lab w).Strong →
    (X.lab r).SameBytes (X.lab w) → (X.lab w).addr % (X.lab w).size = 0 →
      (∃ ℓ, X.rf w r ℓ) → ∀ ℓ, ¬ X.ReadsBefore r w ℓ

/-- **HSA-3.12.2-CONFLICT**, the race exemption of `AMD`: `a` and `b` are atomic (strong), access
the same bytes and have inclusive scopes, so they are in neither an ordinary nor a special
conflict. -/
@[clause Registry.hsa_conflict]
def HsaExempt (a b : X.E) : Prop :=
  (X.lab a).Strong ∧ (X.lab b).Strong ∧ (X.lab a).SameBytes (X.lab b) ∧ X.HsaInclusive a b

/-- **HSA-3.12.4-RACE**, a race of `AMD` on `X` (`Contract.Race` at `AMD` is this predicate of the
candidate): two reached events that conflict at a byte (`Cand.Conflict`: distinct, both access the
byte, one writes), unordered both ways by happens-before and not exempt (`HsaExempt`). It is the
model's reading of an HSA-race: it counts two unordered stores with no load, and it omits the
undefined loads of the kernel arguments and the readonly segment (HSA §3.3.3.1, §3.3.3.2) and those
that depend on an undefined value (§3.12.3). -/
@[clause Registry.hsa_race]
def HsaRace : Prop :=
  ∃ a b ℓ, (X.Conflict a b ℓ ∧ Replay.Reached X.PreservedRfBar a ∧
      Replay.Reached X.PreservedRfBar b) ∧
    ¬ X.HsaHB a b ∧ ¬ X.HsaHB b a ∧ ¬ X.HsaExempt a b

/-- **HSA-3.3.2-ALIGN**, an unaligned atomic access in `X`: a reached atomic (strong) read, write
or read-modify-write whose address is not a multiple of its size. Only reached events count
(`Replay.Reached` at `Cand.PreservedRfBar`): an unaligned atomic at an event that is not reached,
one that waits for itself, is none, so the comparison with HSA §3.3.2 assumes that the model
represents every operation HSA executes as a reached event (`AllReached`). -/
@[clause Registry.hsa_align]
def HsaUnaligned : Prop :=
  ∃ e, Replay.Reached X.PreservedRfBar e ∧ (X.lab e).IsMem ∧ (X.lab e).Strong ∧
    (X.lab e).addr % (X.lab e).size ≠ 0

/-- Every event of `X` is reached (`Replay.Reached` at `Cand.PreservedRfBar`): no event waits,
through kept program order, reads-from, a barrier or a dependency, for itself or for infinitely
many events. It is the domain of HSA-3.3.2-ALIGN's direction, the candidates in which every
operation the model represents is executed; it is not a clause of `AMD`, and `AMDWellDefined` does
not ask it. -/
def AllReached : Prop := ∀ e, Replay.Reached X.PreservedRfBar e

/-- A step of HSA-happens-before as it was at 0d1ae7b8, frozen: 0d1ae7b8's text is
`def HsaStep (a b : X.E) : Prop := X.po a b ∨ X.HsaSSO a b` (GPUCore/AMDContract.lean:251 there),
program order or the scoped synchronization order, with no synchronization through a barrier.
`HsaSSO` and the `HsaInclusive` it reads are 0d1ae7b8's text unchanged. This and the frozen
clauses below state that revision's results over its relations: they must never follow a change
of the live definitions (a change of `HsaSSO` copies its old text here first). `HsaStep` contains
it (`HsaStepPo.step`). -/
def HsaStepPo (a b : X.E) : Prop := X.po a b ∨ X.HsaSSO a b

/-- HSA-happens-before as it was at 0d1ae7b8, frozen: 0d1ae7b8's text is
`def HsaHB (a b : X.E) : Prop := Relation.TransGen X.HsaStep a b`, here over `HsaStepPo`. It never
follows a change of the live `HsaHB`; the live one contains it (`HsaHBPo.hb`). -/
def HsaHBPo (a b : X.E) : Prop := Relation.TransGen X.HsaStepPo a b

/-- HSA-3.11-ACYCLIC as it was at 0d1ae7b8, frozen: 0d1ae7b8's text is
`def HsaHbAcyclic : Prop := ∀ a, ¬ X.HsaHB a a`, here over `HsaHBPo`. It never follows a change of
the live `HsaHbAcyclic`. -/
def HsaHbAcyclicPo : Prop := ∀ a, ¬ X.HsaHBPo a a

/-- HSA-3.12.1-HB-CO as it was at 0d1ae7b8, frozen: 0d1ae7b8's text is
`def HsaHbCo : Prop := ∀ w w', X.co w w' → ¬ X.HsaHB w' w`, here over `HsaHBPo`. It never follows
a change of the live `HsaHbCo`. -/
def HsaHbCoPo : Prop := ∀ w w', X.co w w' → ¬ X.HsaHBPo w' w

/-- R-AMD-LOAD-VALUE as it was at 0d1ae7b8, frozen: 0d1ae7b8's text is `def HsaLoadValue : Prop :=
(∀ r w ℓ, X.HsaHB r w → ¬ X.rf w r ℓ) ∧ (∀ w r ℓ, X.HsaHB w r → ¬ X.ReadsBefore r w ℓ)`, here over
`HsaHBPo`. It never follows a change of the live `HsaLoadValue`. -/
def HsaLoadValuePo : Prop :=
  (∀ r w ℓ, X.HsaHBPo r w → ¬ X.rf w r ℓ) ∧ (∀ w r ℓ, X.HsaHBPo w r → ¬ X.ReadsBefore r w ℓ)

/-- **The HSA model's clauses** on `X` (AMDGPU-MM-BASIS, R-AMD-CAND): well formed, coherence total
on distinct overlapping writes (`CoTotal`), happens-before consistent with coherence
(`HsaHbCo`) and acyclic (`HsaHbAcyclic`), the value of a load (`HsaLoadValue`), coherence a strict
order on the writes of each byte (`HsaCoOrder`), the order of each byte consistent with
happens-before (`HsaCoLoc`), and single-copy atomicity (`HsaSingleCopy`). -/
@[clause Registry.amdgpu_mm_basis Registry.r_amd_cand Registry.hsa_coherent_total]
def AMDConsistent : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue ∧ X.HsaCoOrder ∧
    X.HsaCoLoc ∧ X.HsaSingleCopy

/-- The HSA model's clauses on `X` as they were at 0d1ae7b8, frozen: 0d1ae7b8's text of
`AMDConsistent` is `X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue ∧
X.HsaCoOrder ∧ X.HsaCoLoc ∧ X.HsaSingleCopy`, here with that revision's happens-before and the
clauses over it (`HsaHbCoPo`, `HsaHbAcyclicPo`, `HsaLoadValuePo`, over `HsaHBPo`) and its per-byte
clause (`HsaCoLocPo`, over program order); `WellFormed`, `CoTotal`, `HsaCoOrder` and
`HsaSingleCopy` are 0d1ae7b8's text unchanged. They never follow a change of the live clauses.
They are not `AMD`'s clauses: `AMDConsistent` implies them (`AMDConsistent.amdConsistentPo`), and
not conversely (GPUCoreTest/AMDContract.lean's `corrX` meets them and not `AMDConsistent`); they
state the results of that revision over its relations. -/
def AMDConsistentPo : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCoPo ∧ X.HsaHbAcyclicPo ∧ X.HsaLoadValuePo ∧ X.HsaCoOrder ∧
    X.HsaCoLocPo ∧ X.HsaSingleCopy

/-- What the law `l` says of `X` under `AMD`, with HSA-happens-before as the order: a read does
not read from a later write, nor a byte of a write from before it in coherence; overlapping writes
are ordered in coherence as in happens-before; happens-before is acyclic; happens-before composes
(`chain`, at every endpoint rule); coherence is total on distinct overlapping writes; and the
synchronization through a barrier is happens-before (`edge barPhase`, AMDGPU-BAR-SW). The laws the
pinned texts leave unstated or this reading does not model (R-AMD-UNSTATED: the other `edge`
kinds, `rmwAtomic`, `ntaSem`, `ntaExit`, `fenceSC` and `memFair`) hold of no candidate. So
`rmwAtomic` is False here although GPUCore/ParInst.lean's `amd_rmwAtomic` proves per-byte
atomicity of racing read-modify-writes (`Par.ExecGraph.RmwAtomic`, coherence as the order) of
every `AMDConsistent` candidate: that is a consequence of `CoTotal` and `HsaCoLoc` at one byte, not
the law (B340). -/
def amdHolds : Law PTXVocab → Prop
  | .noReadFuture => ∀ r w ℓ, X.HsaHB r w → ¬ X.rf w r ℓ
  | .noReadStale => ∀ w r ℓ, X.HsaHB w r → ¬ X.ReadsBefore r w ℓ
  | .coOrd => ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
      X.HsaHB w w' → X.co w w'
  | .ordAcyclic => ∀ a, ¬ Relation.TransGen X.HsaHB a a
  | .chain _ => ∀ a b c, X.HsaHB a b → X.HsaHB b c → X.HsaHB a c
  | .edge .barPhase => ∀ a b, X.HsaBarSync a b → X.HsaHB a b
  | .edge _ => False
  | .rmwAtomic _ _ _ => False
  | .coTotalStrong => X.CoTotal
  | .ntaSem _ => False
  | .ntaExit _ => False
  | .fenceSC _ => False
  | .memFair _ _ => False

variable {X}

/-- **Happens-before is transitive**: two happens-before steps compose, for every candidate. -/
@[stratum U]
theorem HsaHB.trans {a b c : X.E} (h₁ : X.HsaHB a b) (h₂ : X.HsaHB b c) : X.HsaHB a c :=
  Relation.TransGen.trans h₁ h₂

/-- **A chain of happens-before is happens-before**, for every candidate: its transitive closure
adds no edge. -/
@[stratum U]
theorem HsaHB.of_transGen {a b : X.E} (h : Relation.TransGen X.HsaHB a b) : X.HsaHB a b := by
  induction h with
  | single h => exact h
  | tail _ h ih => exact ih.trans h

/-- **Coherence follows happens-before** on overlapping writes, for every candidate with the HSA
clauses: coherence relates two distinct ones one way (`CoTotal`), the other way contradicts
`HsaHbCo`, and equal ones would be a cycle of happens-before. -/
@[stratum U]
theorem AMDConsistent.coOrd (hX : X.AMDConsistent) :
    ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
      X.HsaHB w w' → X.co w w' := by
  intro w w' hw hw' ho h
  by_cases e : w = w'
  · subst e
    exact absurd h (hX.2.2.2.1 w)
  · rcases hX.2.1 w w' e hw hw' ho with hc | hc
    · exact hc
    · exact absurd h (hX.2.2.1 w' w hc)

/-- **A chain of happens-before has no cycle**, for every candidate with the HSA clauses. -/
@[stratum U]
theorem AMDConsistent.ordAcyclic (hX : X.AMDConsistent) :
    ∀ a, ¬ Relation.TransGen X.HsaHB a a :=
  fun a h => hX.2.2.2.1 a (HsaHB.of_transGen h)

/-- **Barrier-executes-before lies in SC order**, for every candidate: each of its steps is program
order or barrier participation (`Cand.HsaBarPart`, which is barrier synchronization `Cand.BarSW`
and more), both steps of `Cand.SCStep`. -/
@[stratum U]
theorem HsaBarExec.scOrd {a b : X.E} (h : X.HsaBarExec a b) : Relation.TransGen X.SCStep a b := by
  induction h with
  | single h => exact .single (h.2.2.elim SCStep.po fun h => SCStep.barSW h.1)
  | tail _ h ih => exact ih.tail (h.2.2.elim SCStep.po fun h => SCStep.barSW h.1)

/-- **A step of happens-before is a path of SC order**, for every candidate: program order is a
step of SC order (`Cand.SCStep`), a scoped synchronization is reads-from, or coherence then
reads-from, both communication, and a synchronization through a barrier is program order, then
program order and barrier synchronization (`Cand.BarSW`), then program order. -/
@[stratum U]
theorem HsaStep.scOrd {a b : X.E} (h : X.HsaStep a b) : Relation.TransGen X.SCStep a b := by
  rcases h with h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, hc, h⟩⟩ |
    ⟨-, -, -, -, -, A, W, h1, -, h2, -, h3⟩
  · exact .single (SCStep.po h)
  · exact .single (SCStep.com (Or.inl ⟨ℓ, h⟩))
  · exact .tail (.single (SCStep.com (Or.inr (Or.inl hc)))) (SCStep.com (Or.inl ⟨ℓ, h⟩))
  · exact .head (SCStep.po h1) (h2.scOrd.tail (SCStep.po h3))

/-- **Without a barrier arrive, no two events synchronize through a barrier**, for every
candidate: a synchronization through a barrier needs an arrive. -/
@[stratum U]
theorem noBarSync_of_noArrive (hna : ∀ e, (X.lab e).kind ≠ .barArrive) (a b : X.E) :
    ¬ X.HsaBarSync a b :=
  fun ⟨_, _, _, _, _, A, _, _, hA, _⟩ => hna A hA

/-- **Without a synchronization through a barrier, a step of happens-before is program order or
the scoped synchronization order**, for every candidate. -/
@[stratum U]
theorem HsaStep.of_noBarSync (hnb : ∀ a b, ¬ X.HsaBarSync a b) {a b : X.E} (h : X.HsaStep a b) :
    X.po a b ∨ X.HsaSSO a b :=
  h.imp_right fun h => h.resolve_right (hnb a b)

/-- **Happens-before lies in SC order**, for every candidate. -/
@[stratum U]
theorem HsaHB.scOrd {a b : X.E} (h : X.HsaHB a b) : Relation.TransGen X.SCStep a b := by
  induction h with
  | single h => exact h.scOrd
  | tail _ h ih => exact ih.trans h.scOrd

/-- **A step of the order of a byte is a path of SC order**, for every candidate and byte:
happens-before lies in SC order (`HsaHB.scOrd`), and reads-from, coherence and from-reads are steps
of `Cand.SCStep`. -/
@[stratum U]
theorem HsaLocStep.scOrd {ℓ : ℕ} {a b : X.E} (h : X.HsaLocStep ℓ a b) :
    Relation.TransGen X.SCStep a b := by
  rcases h with ⟨-, -, h | h | h | ⟨e, h⟩⟩
  · exact h.scOrd
  · exact .single (SCStep.com (Or.inl ⟨ℓ, h⟩))
  · exact .single (SCStep.com (Or.inr (Or.inl h)))
  · exact .single (SCStep.com (Or.inr (Or.inr ⟨e, ℓ, h⟩)))

/-- **A path of the order of a byte is a path of SC order**, for every candidate and byte. -/
@[stratum U]
theorem HsaLocStep.transGen_scOrd {ℓ : ℕ} {a b : X.E}
    (h : Relation.TransGen (X.HsaLocStep ℓ) a b) : Relation.TransGen X.SCStep a b := by
  induction h with
  | single h => exact h.scOrd
  | tail _ h ih => exact ih.trans h.scOrd

/-- **A step of the per-byte order of program order, reads-from, coherence and from-reads is a
step of SC order**, for every candidate and byte: program order, reads-from, coherence and
from-reads are steps of `Cand.SCStep`. -/
@[stratum U]
theorem HsaLocStepPo.scStep {ℓ : ℕ} {a b : X.E} (h : X.HsaLocStepPo ℓ a b) : X.SCStep a b := by
  rcases h with ⟨-, -, h | h | h | ⟨e, h⟩⟩
  · exact SCStep.po h
  · exact SCStep.com (Or.inl ⟨ℓ, h⟩)
  · exact SCStep.com (Or.inr (Or.inl h))
  · exact SCStep.com (Or.inr (Or.inr ⟨e, ℓ, h⟩))

/-- **`HsaLocStep` contains `HsaLocStepPo`**, for every candidate and byte: program order is a
step of happens-before, and the other three alternatives are the same. -/
@[stratum U]
theorem HsaLocStepPo.locStep {ℓ : ℕ} {a b : X.E} (h : X.HsaLocStepPo ℓ a b) :
    X.HsaLocStep ℓ a b := by
  rcases h with ⟨ha, hb, h | h⟩
  · exact ⟨ha, hb, Or.inl (.single (Or.inl h))⟩
  · exact ⟨ha, hb, Or.inr h⟩

/-- **The live per-byte clause implies 0d1ae7b8's**, for every candidate: a cycle of
`HsaLocStepPo` at a byte is a cycle of `HsaLocStep` (`HsaLocStepPo.locStep`). -/
@[stratum U]
theorem HsaCoLoc.coLocPo (h : X.HsaCoLoc) : X.HsaCoLocPo := by
  intro ℓ a hc
  have up : ∀ {b c : X.E}, Relation.TransGen (X.HsaLocStepPo ℓ) b c →
      Relation.TransGen (X.HsaLocStep ℓ) b c := by
    intro b c hbc
    induction hbc with
    | single s => exact .single s.locStep
    | tail _ s ih => exact ih.tail s.locStep
  exact h ℓ a (up hc)

/-- **The live happens-before step contains 0d1ae7b8's**, for every candidate: program order and
the scoped synchronization order are steps of `HsaStep`. -/
@[stratum U]
theorem HsaStepPo.step {a b : X.E} (h : X.HsaStepPo a b) : X.HsaStep a b :=
  h.imp_right Or.inl

/-- **The live happens-before contains 0d1ae7b8's**, for every candidate (`HsaStepPo.step`). -/
@[stratum U]
theorem HsaHBPo.hb {a b : X.E} (h : X.HsaHBPo a b) : X.HsaHB a b :=
  Relation.TransGen.mono (fun _ _ => HsaStepPo.step) a b h

/-- **Without a synchronization through a barrier, happens-before is 0d1ae7b8's**, for every
candidate: each step is then program order or the scoped synchronization order
(`HsaStep.of_noBarSync`). -/
@[stratum U]
theorem HsaHB.hbPo (hnb : ∀ a b, ¬ X.HsaBarSync a b) {a b : X.E} (h : X.HsaHB a b) :
    X.HsaHBPo a b :=
  Relation.TransGen.mono (fun _ _ => HsaStep.of_noBarSync hnb) a b h

/-- **`AMD`'s clauses imply 0d1ae7b8's**, for every candidate: the clauses over happens-before
because 0d1ae7b8's happens-before lies in the live one (`HsaHBPo.hb`), the per-byte clause by
`HsaCoLoc.coLocPo`, and the other four are the same. -/
@[stratum U]
theorem AMDConsistent.amdConsistentPo (h : X.AMDConsistent) : X.AMDConsistentPo :=
  ⟨h.1, h.2.1, fun w w' hc hb => h.2.2.1 w w' hc hb.hb, fun a hb => h.2.2.2.1 a hb.hb,
    ⟨fun r w ℓ hb => h.2.2.2.2.1.1 r w ℓ hb.hb, fun w r ℓ hb => h.2.2.2.2.1.2 w r ℓ hb.hb⟩,
    h.2.2.2.2.2.1, HsaCoLoc.coLocPo h.2.2.2.2.2.2.1, h.2.2.2.2.2.2.2⟩

/-- **On a candidate whose events are all reached, an unaligned atomic access is a strong access at
an address that is not a multiple of its size**, for every such candidate (HSA-3.3.2-ALIGN's
domain): the reachability conjunct of `HsaUnaligned` holds of every event. -/
@[stratum U]
theorem HsaUnaligned.iff_of_allReached (h : X.AllReached) :
    X.HsaUnaligned ↔
      ∃ e, (X.lab e).IsMem ∧ (X.lab e).Strong ∧ (X.lab e).addr % (X.lab e).size ≠ 0 :=
  ⟨fun ⟨e, _, he⟩ => ⟨e, he⟩, fun ⟨e, he⟩ => ⟨e, h e, he⟩⟩

/-- **Every SC-consistent candidate is admitted by the HSA clauses**: happens-before and the order
of each byte lie in SC order, which has no cycle, so happens-before has none, and a coherence
edge against it, a read from a later write or from before an earlier one (a from-read), a cycle
of coherence on one byte (`CoTotal` relates its ends), a cycle of a byte's order, and a read of a
byte from a write with another byte from before it would each close a cycle of SC order. -/
@[stratum U]
theorem SCConsistent.amdConsistent (hX : X.SCConsistent) : X.AMDConsistent := by
  refine ⟨hX.1, hX.2.1, fun w w' hc hb => ?_, fun a hb => hX.acyclic a hb.scOrd,
    ⟨fun r w ℓ hb hrf => ?_, fun w r ℓ hb hr => ?_⟩,
    ⟨fun _ w _ hc => hX.acyclic w (.single (SCStep.com (Or.inr (Or.inl hc)))), ?_⟩,
    fun ℓ a h => hX.acyclic a (HsaLocStep.transGen_scOrd h), ?_⟩
  · exact hX.acyclic w' (hb.scOrd.tail (SCStep.com (Or.inr (Or.inl hc))))
  · exact hX.acyclic r (hb.scOrd.tail (SCStep.com (Or.inl ⟨ℓ, hrf⟩)))
  · by_cases e : r = w
    · subst e
      exact hX.acyclic r hb.scOrd
    · exact hX.acyclic w (hb.scOrd.tail (SCStep.com (Or.inr (Or.inr ⟨e, ℓ, hr⟩))))
  · intro ℓ a b c ha hb hc hab hbc
    have sab : X.SCStep a b := SCStep.com (Or.inr (Or.inl hab))
    have sbc : X.SCStep b c := SCStep.com (Or.inr (Or.inl hbc))
    by_cases e : a = c
    · subst e
      exact absurd (Relation.TransGen.head sab (.single sbc)) (hX.acyclic a)
    · rcases hX.2.1 a c e (hX.1.2.2.1 a b hab).1 (hX.1.2.2.1 b c hbc).2 ⟨ℓ, ha, hc⟩ with h | h
      · exact h
      · exact absurd (Relation.TransGen.head sab (.head sbc
          (.single (SCStep.com (Or.inr (Or.inl h)))))) (hX.acyclic a)
  · rintro r w - - - - - - ⟨ℓ, hrf⟩ ℓ' hr
    have srf : X.SCStep w r := SCStep.com (Or.inl ⟨ℓ, hrf⟩)
    by_cases e : r = w
    · subst e
      exact hX.acyclic r (.single srf)
    · exact hX.acyclic w (.head srf (.single (SCStep.com (Or.inr (Or.inr ⟨e, ℓ', hr⟩)))))

end PTX.Cand

open PTX

/-- **HSA-3.12.5-UB**, the program `P` is well defined at the launch `L` under `AMD`: no candidate
that `P` supplies at `L` (`P.cands`) and the HSA clauses admit (`Cand.AMDConsistent`) has a race
(`Cand.HsaRace`) or an unaligned atomic access (`Cand.HsaUnaligned`). It is a condition the model
imposes, not HSA's definition of a defined execution (HSA-3.12.5-UB is a reading): it omits the
undefined loads the model has no notion of, a load of the kernel arguments after a further update
of their backing memory before the dispatch completes (HSA §3.3.3.1), a read of the readonly
segment during an update of it (§3.3.3.2) and an operation that depends on an undefined value
(§3.12.3), and two clauses that make no load undefined: §3.3.4's undefined behaviour of an access
to an allocation outside its allocation and deallocation, and §3.3.5's undefined program, in which
an agent accesses an address another agent owns (one store suffices); so it can hold where HSA
calls the program undefined. It does not ask that every event be reached, and `Cand.HsaRace` and
`Cand.HsaUnaligned` count reached events only, so an unaligned atomic at an event that waits for
itself voids nothing (GPUCoreTest/AMDContract.lean's `unalDep`): HSA-3.3.2-ALIGN's direction is
stated on `Cand.AllReached` candidates. And it fails on a race or an unaligned atomic whose result
is not used as an address,
an image coordinate or a condition, where HSA's execution is defined (§3.12.5). It ranges over the
supplied candidates only, which are given, not generated from a program semantics (`Prog`): it
holds vacuously when the clauses refuse every supplied candidate. -/
@[clause Registry.hsa_ub_program]
def AMDWellDefined (P : Prog) (L : Launch) : Prop :=
  ∀ X, P.cands L X → X.AMDConsistent → ¬ X.HsaRace ∧ ¬ X.HsaUnaligned

/-- **The HSA/AMDGPU memory model as a contract** (AMDGPU-MM-BASIS, R-AMD-CAND) over the executions
of `ptxSpace P O`, for every program and observations, on targets without workgroup cluster launch
mode (GFX942 among them; R-AMD-CAND reads `.cluster` as agent scope): the clauses
`Cand.AMDConsistent`; applicability at a launch where the program is well defined
(`AMDWellDefined`: no candidate the program supplies, `P.cands`, that the clauses admit has a race
or an unaligned atomic access; a condition the model imposes, not HSA's definition of a defined
execution, which omits the undefined loads of the kernel arguments and the readonly segment, HSA
§3.3.3.1 and §3.3.3.2, and the operations that depend on them, §3.12.3, and the undefined behaviour
of §3.3.4 (allocations) and undefined program of §3.3.5 (ownership); counts races and unaligned
accesses at reached events only; and a statement about those candidates, given and not generated
from a program semantics,
so not shown to void every input HSA calls undefined); no
surviving law, so where `AMD` does not apply, hardware admission `Hw (AMD P O) N` admits every
numerically admissible candidate of the launch, which voids the input; the laws `Cand.amdHolds`;
HSA-happens-before as `ord` at every location and `Cand.HsaExempt` as `exempt`; a race makes a
load undefined (`.undefRead`, HSA-3.12.4-RACE); UB that voids the whole input (`.perInput`,
HSA-3.12.5-UB, the tag rule R7 reads; the voiding itself is `Applies`); and the ids of its
clauses.

The clauses do not read an access's memory kind (`Label.mem`). An access's label has one kind;
GPUCore/Frag.lean's fragment labels an access with the kind of its first byte. Its supported
domain (`Frag.Litmus.Supported`: in bounds, barriers paired) and its candidates (`Frag.Cands`)
admit an access over bytes of two kinds, labelled with its first byte's kind
(GPUCoreTest/Frag.lean's `mixP`, supported, labels one byte with two kinds); only the theorems
that take `Frag.Litmus.OneKind` read a label's kind as each byte's (`Frag.posLabel_mem`). Group-local memory
(`MemKind.groupLocal`, B339) is HSA's group segment, HSA PSA 1.2 §3.3.3: "Group segment, shared
between work-items in the same work-group in an HSAIL kernel dispatch."; its accesses are
constrained as device memory's, at the scopes their labels name. §3.3.7's "A special operation on
a byte location in the group segment with system or agent scope behaves as if specified with
work-group scope." is not applied. -/
def AMD (P : Prog) (O : SpaceObs P) : Contract (ptxSpace P O) PTXVocab where
  Consistent X := X.1.AMDConsistent
  Applies L := AMDWellDefined P L
  survives := []
  Holds l _ X := X.1.amdHolds l
  ord X _ a b := X.1.HsaHB a b
  exempt X a b := X.1.HsaExempt a b
  outcome := .undefRead
  ubScope := .perInput
  clauses := Registry.amdMemory.map (·.id)

variable {P : Prog} {O : SpaceObs P}

/-- **`noReadFuture`** of `AMD`, for every program and observations: the value of a load. -/
@[stratum U]
theorem AMD.provides_noReadFuture : Provides (AMD P O) .noReadFuture :=
  ⟨fun X (h : X.1.AMDConsistent) => h.2.2.2.2.1.1⟩

/-- **`noReadStale`** of `AMD`, for every program and observations: the value of a load. -/
@[stratum U]
theorem AMD.provides_noReadStale : Provides (AMD P O) .noReadStale :=
  ⟨fun X (h : X.1.AMDConsistent) => h.2.2.2.2.1.2⟩

/-- **`coOrd`** of `AMD`, for every program and observations (`Cand.AMDConsistent.coOrd`). -/
@[stratum U]
theorem AMD.provides_coOrd : Provides (AMD P O) .coOrd :=
  ⟨fun X (h : X.1.AMDConsistent) => h.coOrd⟩

/-- **`ordAcyclic`** of `AMD`, for every program and observations: happens-before is transitive
and has no cycle. -/
@[stratum U]
theorem AMD.provides_ordAcyclic : Provides (AMD P O) .ordAcyclic :=
  ⟨fun X (h : X.1.AMDConsistent) => h.ordAcyclic⟩

/-- **`chain`** of `AMD`, for every program, observations and endpoint rule: happens-before
composes, on every candidate. -/
@[stratum U]
theorem AMD.provides_chain (ep : PTXVocab.EndpointRule) : Provides (AMD P O) (.chain ep) :=
  ⟨fun _ _ _ _ _ h₁ h₂ => h₁.trans h₂⟩

/-- **`coTotalStrong`** of `AMD`, for every program and observations: HSA's total coherent
order. -/
@[stratum U]
theorem AMD.provides_coTotalStrong : Provides (AMD P O) .coTotalStrong :=
  ⟨fun X (h : X.1.AMDConsistent) => h.2.1⟩

/-- **`edge barPhase`** of `AMD`, for every program and observations: a synchronization through a
barrier (AMDGPU-BAR-SW) is a step of happens-before. -/
@[stratum U]
theorem AMD.provides_barPhase : Provides (AMD P O) (.edge .barPhase) :=
  ⟨fun _ _ _ _ h => .single (Or.inr (Or.inr h))⟩

/-- **`AMD`'s meaning of `ordAcyclic` is sound**, for every program and observations: it is
`Contract.OrdAcyclic` at every location. -/
@[stratum U]
theorem AMD.lawSound : LawSound (AMD P O) :=
  ⟨fun _ h _ a => h a⟩

/-- **D1's laws of `AMD`**, for every program, observations and set of endpoint rules. -/
@[stratum U]
theorem AMD.d1Laws (E : Set PTXVocab.EndpointRule) : D1Laws (AMD P O) E :=
  ⟨AMD.provides_noReadFuture, AMD.provides_noReadStale, AMD.provides_coOrd,
    AMD.provides_ordAcyclic, fun ep _ => AMD.provides_chain ep, AMD.provides_coTotalStrong,
    AMD.lawSound⟩

/-- **Where `AMD` applies**, for every program, observations and launch: `AMD` applies at `L`
exactly when no execution of `L` that its clauses admit has a race of `AMD` (`Contract.Race`) or an
unaligned atomic access (`Cand.HsaUnaligned`). -/
@[stratum U]
theorem AMD.applies_iff {L : Launch} :
    (AMD P O).Applies L ↔ ∀ X : (ptxSpace P O).Exec L, (AMD P O).Consistent X →
      ¬ (AMD P O).Race X ∧ ¬ X.1.HsaUnaligned :=
  ⟨fun h X hX => h X.1 X.2 hX, fun h X hc hX => h ⟨X, hc⟩ hX⟩

/-- **Where `AMD` applies, its executions have no race**, for every program, observations,
numeric interpretation and launch: neither an execution of the raw model `Ax (AMD P O) N` nor one
of hardware admission `Hw (AMD P O) N` at `L` has a race of `AMD`. -/
@[stratum U]
theorem AMD.not_race_of_applies {N : NumRules} {L : Launch} (h : (AMD P O).Applies L) :
    (∀ X ∈ (Ax (AMD P O) N).execs L, ¬ (AMD P O).Race X) ∧
      ∀ X ∈ (Hw (AMD P O) N).execs L, ¬ (AMD P O).Race X :=
  ⟨fun X hX => (h X.1 X.2 hX.1).1, fun X hX => (h X.1 X.2 (hX.2.2 h)).1⟩

/-- **`AMD`'s meaning of a certificate step**, for every program and observations: every step,
whatever its kind, is read as happens-before from `a` to `b`, and is sound by identity. So a
certificate at `AMD` supplies each of its steps as a happens-before edge: this is the certificate
interface at `AMD`, not an order derived from `AMD`'s laws. -/
def AMD.hbMeaning (P : Prog) (O : SpaceObs P) : StepMeaning (AMD P O) where
  rel X _ _ a b := X.1.HsaHB a b
  sound _ _ _ _ _ _ h := h

attribute [instance] AMD.provides_noReadFuture AMD.provides_noReadStale AMD.provides_coOrd
  AMD.provides_ordAcyclic AMD.provides_chain AMD.provides_coTotalStrong AMD.provides_barPhase
  AMD.lawSound

end GPUCore
