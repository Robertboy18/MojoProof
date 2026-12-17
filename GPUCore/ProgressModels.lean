module

public import GPUCore.Progress
public import GPUCore.Lint
public import Mathlib.Data.Set.Card
public import GPUCore.Registry.NVIDIA
public import GPUCore.Registry.Readings

/-!
# The progress-model instances

LANES.md A11's instances of `ProgressModel S` (REDESIGN.md 6.2), each with its evidence: every
component is a `@[clause]` with its registry entries, so `#footprint` of a statement over an
instance prints the instance's tiers.

* `CudaObs S`: what the instances read off the executions of an execution space `S` that
  `ExecSpace` does not give: the cluster (or cooperative grid) relation of each launch, the
  launch order, the host's pending wait and repeated queries at a prefix (HOST-WAIT, HOST-POLL),
  ENV-ALONE, HOST-CFP, the dependencies of §5.9.3.1 (kept, `depsKept`, and per thread, `deps`),
  the order of dispatch and work-group ID (`idLt`), AMD's reverse_dispatch_order, and the word
  classes that memory fairness covers. They are premises; nothing here derives them from a
  program, except that `group`'s reflexive closure is an equivalence at every launch
  (`CudaObs.group_equivalence`, audit GPU-10; `equivalence_eq_or` gives it from a symmetric and
  transitive relation). `CudaObs.groupOf` is an agent's work-group (or cluster), its class, so two
  work-groups are equal or disjoint (`CudaObs.groupOf_eq_or_disjoint`), and `CudaObs.occupied` the
  device work-groups that have started and not completed, which `obe` counts with `Set.encard`
  (a host agent occupies none), each once: no more than the incomplete device
  threads (`CudaObs.encard_occupied_le_incomplete`). Every guarantee is started only by a device
  thread: a started host agent guarantees nothing, even one that `group` or `before` relates to a
  device thread, which their docstrings exclude and nothing enforces.
* `cudaStated O` (CUDA Programming Guide 13.5 §5.9): the cluster guarantee of §5.9.2
  (`CudaGuaranteed`, stated), the kick of §5.9.3 with ENV-ALONE and R-KICK-ENABLED (`CudaKick`),
  no minimal progress (`cudaMinimal`, stated by Execution.Model.API.2), memory fairness for
  same-block device-scope atomics on non-automatic objects (stated by Execution.Model.Device.0)
  and §8.6.1's cross-proxy case (`CudaMemFair`), HOST-CFP and the dependencies (`CudaEnvHolds`),
  no kill, admission by kick. `cudaXcta O` adds R-MEMFAIR-XCTA (`MemFairXcta O`) on device memory
  for the word classes of `O.xctaWord` (audit GPU-09: it was every class, `True`), each of whose
  awaited words has the reading's condition in its execution (`CudaObs.xctaWord_meets`, audit 103
  F7: a store by a device thread to an object without automatic storage duration, `xctaStore`,
  and a device thread of another CTA, `sameCta`, waiting on it, `waiter`; `MemFairXcta.meets`);
  `cudaXcta_memFair_iff` and `cudaXcta_memFair_iff_of_not` read it off. The guide's condition is
  storage duration (`CudaObs.automatic` and `CudaObs.xctaWord_static`, `MemFairXcta.static`,
  R-STORAGE-DURATION; audit 104 F7, the second), which the same-block branch of `CudaMemFair`
  asks too (`CudaObs.blockAtomic_static`, `CudaMemFair.static`, `cudaXcta_static`; audit 105
  M2; the cross-proxy branch, PTX §8.6.1's, states none); the same-block branch also asks a
  same-block hand-off read on the execution's events (`ExecSpace.Exec.BlockHandoff`: a reached
  device-scope atomic store and a reached device-scope atomic read of the word, by device threads
  that the launch places in one CTA; `CudaObs.blockAtomic_meets`, `CudaMemFair.meets`; audit 106
  M6, R107-M2, B154), and device memory
  only a policy reading (`XctaDevice`, R-XCTA-DEVICE). R-MEMFAIR-XCTA's stores, waiters and CTAs
  are read from `O`, so they mean what they say only at observations faithful to them
  (`CudaObs.XctaFaithful`, `MemFairXcta.meets_faithful`; audit 104 F7, the first). `cudaStated O`
  and U do not read these observations.
* `ptxReading O`: `cudaStated O` with the guarantee of `PtxGuaranteed`, cluster co-residency
  stated by PTX ISA 9.5 §2.2.2 and thread progress read as inherited from CUDA C++
  (R-PTX-PROGRESS).
* `hsa O` (R-HSA-PROGRESS: the lowest-ID incomplete work-group of the oldest dispatch is
  guaranteed, nothing under reverse_dispatch_order), `vulkanModel` (REDESIGN.md 6.2's `vulkan`;
  R-MINIMAL, minimal progress only), `obe O n` (R-OBE: a started work-group is guaranteed, and
  while fewer than `n` device work-groups are occupied, so is every thread whose dependencies are
  done)
  and `lobe O` (R-LOBE): readings.
* `obe_fair_iff`, `obe_threadFair_of_full`, `obe_not_fair_of_capacity` and `obe_mono`: an
  execution is fair under `obe O n` exactly when it is not killed and thread-fair; it is
  thread-fair when at least `n` work-groups are occupied and every thread of a started work-group
  is infinite, done or blocked; it is not fair when fewer than `n` are occupied and a thread whose
  dependencies are done never starts; and more capacity leaves fewer fair executions
  (`obe O n ≤ obe O m` for `n ≤ m`). `hsa_not_fair_of_lowest`: an execution in which the
  lowest-ID incomplete work-group has a thread that is neither infinite nor done nor blocked is not
  fair under `hsa O`.
* `launchOrder O`: `cudaStated O` with the launch-order guarantee `LaunchOrderGuaranteed`, which
  CUDA denies (CUDA-5.9.3.1-NO-LAUNCH-ORDER). Its companion for rule R3 is the separation
  `launchOrder_separates`: a maximal execution of an admitted launch, fair under `cudaStated O`
  and neither complete nor killed, in which a thread that the launch order guarantees is neither
  infinite nor done nor blocked, is a hang under `cudaStated O` and is not fair under
  `launchOrder O`, the second through that thread's guarantee (`launchOrder_not_fair`).
  `launchOrder_countermodel` concludes `Hangs` under `cudaStated O` by projecting the hang its
  caller gives, so it does not depend on the denied clause and is no companion (audit GPU-15).
* `cudaStated_le_launchOrder` and `cudaStated_le_cudaXcta`: `launchOrder` adds a guarantee and
  `cudaXcta` memory fairness, so both are above `cudaStated` in the order of progress models.
  `cudaStated_fair_of_group` and `cudaStated_le_group`: a relation `group` that relates more
  pairs (off the diagonal) leaves fewer fair executions under `cudaStated`; GPUCore/Launch.lean's
  `Launch.CoProgress` is the relation of §5.9.2 read off a `Launch`.

The instances are `@[liveness_only]`, as `ProgressModel` is. `ProgressModel.Fair` does not read
`ProgressModel.admission`: each instance's guarantee carries its admission obligation (REDESIGN.md
6.1: an agent starts only when something guarantees it). `obe`'s occupancy is `ObeGuaranteed`'s
capacity clause; a cooperative grid's co-residency is the `group` clause of `CudaGuaranteed` when
`group` relates the threads of the grid; `hsa`'s is `HsaGuaranteed`'s lowest-ID clause. The field
is the label of that obligation, and `hsa`'s label `.kick` names none: `Admission` has no
constructor for HSA's.
-/

@[expose] public section

namespace GPUCore

universe u

/-- The observations of the executions of `S` that REDESIGN.md 6.2's progress models read and
`ExecSpace` does not give, each a premise. -/
structure CudaObs (S : ExecSpace.{u}) where
  /-- `group L a b`: in the launch `L`, the device threads `a` and `b` are in one thread-block
  cluster, or in one grid when it is a cooperative grid (CUDA §5.9.2); for `hsa`, `obe` and
  `lobe`, in one work-group. -/
  group : S.Launch → S.Agent → S.Agent → Prop
  /-- At every launch `L`, the reflexive closure of `group L` (`a = b ∨ group L a b`), which
  `CudaObs.groupOf` and the guarantees read, is an equivalence (audit GPU-10): the work-groups are
  its classes, two of them equal or disjoint, so `CudaObs.occupied` counts each once. Before the
  audit any relation was allowed, and a thread could be in two occupied work-groups. -/
  group_equivalence : ∀ L, Equivalence fun a b => a = b ∨ group L a b
  /-- `before L a b`: in the launch `L`, the block of `a` comes before the block of `b` in launch
  order. -/
  before : S.Launch → S.Agent → S.Agent → Prop
  /-- `waiting X P`: a host call issued in the prefix `P` of `X` waits for device work, is pending
  at `P` and never returns in `X` (HOST-WAIT, REDESIGN.md 6.1). -/
  waiting : ∀ {L} (X : S.Exec L), S.Prefix X → Prop
  /-- `polling X P`: the host issues infinitely many queries after `P`, and all of them return
  `cudaErrorNotReady` (HOST-POLL). -/
  polling : ∀ {L} (X : S.Exec L), S.Prefix X → Prop
  /-- `alone X`: no device thread of another process makes progress in `X` (ENV-ALONE). -/
  alone : ∀ {L}, S.Exec L → Prop
  /-- `hostCFP X`: the main host thread and every host thread that `X` creates are infinite, done
  or blocked (HOST-CFP, [intro.progress.7]). -/
  hostCFP : ∀ {L}, S.Exec L → Prop
  /-- `depsKept X`: no device thread of `X` starts before all its dependencies complete
  (§5.9.3.1). -/
  depsKept : ∀ {L}, S.Exec L → Prop
  /-- `deps L a b`: in the launch `L`, the device thread `a` may not start until `b` is done (a
  dependency of §5.9.3.1, which `depsKept` asks an execution to keep). `obe`'s capacity clause
  guarantees only a thread whose dependencies are done. -/
  deps : S.Launch → S.Agent → S.Agent → Prop
  /-- `idLt L a b`: in the launch `L`, the work-group of `a` comes before the work-group of `b` in
  dispatch-and-ID order: its dispatch is older, or both are of one dispatch and its work-group ID
  is lower (`hsa`). It is not launch order, `before`: under AMD's reverse_dispatch_order the
  work-groups of a dispatch are launched in the reverse of their ID order. -/
  idLt : S.Launch → S.Agent → S.Agent → Prop
  /-- `reverseDispatch L`: the launch `L` is dispatched under AMD's reverse_dispatch_order, under
  which REDESIGN.md's AMD table calls `hsa`'s guarantee void. -/
  reverseDispatch : S.Launch → Prop
  /-- `blockAtomic w`: the words of the class `w` are device-scope atomics on objects without
  automatic storage duration, awaited and written within one block (Execution.Model.Device.0).
  `blockAtomic_static` asks the storage condition of each awaited word of the class, and
  `blockAtomic_meets` the access condition, read on the execution's events (  R107-M2). -/
  blockAtomic : S.WordClass → Prop
  /-- `crossProxy w`: the words of the class `w` are written and awaited by strong accesses
  through different proxies, under PTX §8.6.1's scope condition. -/
  crossProxy : S.WordClass → Prop
  /-- `special w`: the words of the class `w` are accessed by AMD's special operations (`hsa`). -/
  special : S.WordClass → Prop
  /-- `sameCta L a b`: in the launch `L`, the device threads `a` and `b` are in one CTA (thread
  block). R-MEMFAIR-XCTA reads it (`xctaWord_meets`); the same-block rule reads the launch's
  placement instead (`ExecSpace.sameBlock`, R107-M2: before, it read `sameCta` too). -/
  sameCta : S.Launch → S.Agent → S.Agent → Prop
  /-- `xctaStore X x a`: in `X`, the agent `a` stores to the word `x`, of an object without
  automatic storage duration (R-MEMFAIR-XCTA's qualifying store). -/
  xctaStore : ∀ {L}, S.Exec L → S.Word → S.Agent → Prop
  /-- `waiter X x b`: in `X`, the agent `b` waits on the word `x` (polls it). -/
  waiter : ∀ {L}, S.Exec L → S.Word → S.Agent → Prop
  /-- `xctaWord w`: the words of the class `w` meet R-MEMFAIR-XCTA's condition
  (GPUCore/Registry/Readings.lean's `r_memfair_xcta`), which `xctaWord_meets` asks of each awaited
  word of the class in its execution. Observations that leave it false read no cross-CTA memory
  fairness (audit GPU-09). -/
  xctaWord : S.WordClass → Prop
  /-- R-MEMFAIR-XCTA's condition, required of every awaited word `x` of an `xctaWord` class in its
  execution `X`: a started device thread `a` stores to it (`xctaStore`) and a
  started device thread `b` of another CTA than `a`'s (`sameCta`) waits on it (`waiter`). Before,
  `xctaWord` constrained nothing, and a constant-true `xctaWord` made every awaited word fair. -/
  xctaWord_meets : ∀ {L} (X : S.Exec L) (x : S.Word), S.awaited X x → xctaWord (S.wordClass X x) →
    ∃ a b, S.started X a ∧ S.started X b ∧ S.device a ∧ S.device b ∧ xctaStore X x a ∧
      waiter X x b ∧ ¬ sameCta L a b
  /-- `automatic X x`: in `X`, the word `x` is of an object with automatic storage duration
  (R-STORAGE-DURATION: CUDA §5.9.2's device.threads.4 excepts the atomic reads of such objects).
  The guide does not tie storage duration to a memory kind, so it is observed per word. -/
  automatic : ∀ {L}, S.Exec L → S.Word → Prop
  /-- R-MEMFAIR-XCTA's condition as the guide states it (the second): every awaited
  word `x` of an `xctaWord` class in its execution `X` is of an object without automatic storage
  duration. Before, the storage condition was only the docstring of `xctaStore`, and `MemFairXcta`
  read it as the memory kind `.device`. -/
  xctaWord_static : ∀ {L} (X : S.Exec L) (x : S.Word), S.awaited X x →
    xctaWord (S.wordClass X x) → ¬ automatic X x
  /-- The same-block rule's storage condition, the reading R-STORAGE-DURATION:
  every awaited word `x` of a `blockAtomic` class in its execution `X` is of an object without
  automatic storage duration, the condition that Execution.Model.Device.0's outcome cites
  (device.threads.4). Before, only `xctaWord_static` asked it, and `blockAtomic := True` with
  `automatic := True` made an awaited automatic word fair under `cudaStated`. -/
  blockAtomic_static : ∀ {L} (X : S.Exec L) (x : S.Word), S.awaited X x →
    blockAtomic (S.wordClass X x) → ¬ automatic X x
  /-- The same-block rule's access condition, read on the execution's events (  R107-M2, B154; the registry row CUDA-5.9.2-Execution.Model.Device.0, `Registry.cuda_ex_device0`
  of GPUCore/Registry/NVIDIA.lean, reads the example as "a relaxed device-scope spin on a
  non-automatic atomic within one block terminates"): every awaited word `x` of a `blockAtomic`
  class in its execution `X` has a same-block hand-off in `X` (`ExecSpace.Exec.BlockHandoff`): a
  reached event of a device thread `a` that stores to `x` by a device-scope atomic and a reached
  event of a device thread `b` that reads `x` by a device-scope atomic, `a` and `b` placed in one
  CTA by the launch. R107-M2: before, the store, the wait and the CTA were the observer's own
  `blockStore`, `blockWait` and `sameCta`, so an observer that took every thread to store and
  await every word made the awaited flag of the store-free spin fair; B154: at observations
  faithful to the labels (73414c17's `CudaObs.BlockFaithful`; R111-M1: now
  `ExecSpace.BlockFaithful`, of the space's readings) the store was any write. Audit 106
  M6: before that, the same-block branch asked only the storage condition. -/
  blockAtomic_meets : ∀ {L} (X : S.Exec L) (x : S.Word), S.awaited X x →
    blockAtomic (S.wordClass X x) → X.BlockHandoff x

variable {S : ExecSpace.{u}}

/-- **The reflexive closure of a symmetric and transitive relation is an equivalence** (for every
type and relation): the form in which `CudaObs.group_equivalence` is discharged for a relation
that holds between two agents of one work-group. -/
theorem equivalence_eq_or {α : Sort*} {r : α → α → Prop} (hs : ∀ {a b}, r a b → r b a)
    (ht : ∀ {a b c}, r a b → r b c → r a c) : Equivalence fun a b => a = b ∨ r a b where
  refl _ := .inl rfl
  symm h := h.elim (fun h => .inl h.symm) fun h => .inr (hs h)
  trans h h' := by
    rcases h with rfl | h
    · exact h'
    · rcases h' with rfl | h'
      · exact .inr h
      · exact .inr (ht h h')

/-- The work-group of the agent `b` in the launch `L` (its cluster, or its cooperative grid, for
`cudaStated`): `b` and every agent that `O.group L b` relates to it. -/
def CudaObs.groupOf (O : CudaObs S) (L : S.Launch) (b : S.Agent) : Set S.Agent :=
  {c | b = c ∨ O.group L b c}

/-- The occupied device work-groups of an execution of `L` whose started agents are `started` and
whose incomplete agents are `incomplete`: the work-groups (`CudaObs.groupOf`) of the started
device threads that hold an incomplete device thread, so the device work-groups that have started
and not completed. A host agent occupies nothing: it is never the started thread
of an occupied work-group, and an incomplete host agent that `O.group` relates to a device thread
(which `group`'s docstring excludes and nothing enforces) does not keep that work-group occupied,
since a work-group completes when its device threads do. `obe` counts them with `Set.encard`,
which is `⊤` for infinitely many, so no finiteness is assumed: a capacity clause
`(O.occupied L started incomplete).encard < n` fails when infinitely many are occupied. -/
def CudaObs.occupied (O : CudaObs S) (L : S.Launch) (started incomplete : Set S.Agent) :
    Set (Set S.Agent) :=
  {g | ∃ b ∈ started, S.device b ∧ g = O.groupOf L b ∧ ∃ c ∈ g, S.device c ∧ c ∈ incomplete}

/-- No more work-groups are occupied than device threads have started, for every observations
and sets: an occupied work-group is the work-group of a started device thread. -/
theorem CudaObs.encard_occupied_le_device (O : CudaObs S) (L : S.Launch)
    (started incomplete : Set S.Agent) :
    (O.occupied L started incomplete).encard ≤ (started ∩ {b | S.device b}).encard := by
  refine (Set.encard_le_encard ?_).trans
    (Set.encard_image_le (O.groupOf L) (started ∩ {b | S.device b}))
  rintro _ ⟨b, hb, hd, rfl, -⟩
  exact ⟨b, ⟨hb, hd⟩, rfl⟩

/-- **A work-group is the work-group of each of its agents** (for every observations, launch and
agents; audit GPU-10): `c ∈ O.groupOf L b` gives `O.groupOf L c = O.groupOf L b`, by
`CudaObs.group_equivalence`. -/
theorem CudaObs.groupOf_eq_of_mem (O : CudaObs S) {L : S.Launch} {b c : S.Agent}
    (h : c ∈ O.groupOf L b) : O.groupOf L c = O.groupOf L b :=
  let E := O.group_equivalence L
  Set.ext fun _ => ⟨fun h' => E.trans h h', fun h' => E.trans (E.symm h) h'⟩

/-- **Two work-groups are equal or disjoint** (for every observations, launch and agents; audit
GPU-10): an agent of both has both as its work-group (`CudaObs.groupOf_eq_of_mem`). -/
theorem CudaObs.groupOf_eq_or_disjoint (O : CudaObs S) (L : S.Launch) (b c : S.Agent) :
    O.groupOf L b = O.groupOf L c ∨ Disjoint (O.groupOf L b) (O.groupOf L c) :=
  or_iff_not_imp_right.2 fun h =>
    let ⟨_, hb, hc⟩ := Set.not_disjoint_iff.1 h
    (O.groupOf_eq_of_mem hb).symm.trans (O.groupOf_eq_of_mem hc)

/-- **Each occupied work-group is the work-group of an incomplete device thread** (for every
observations, launch and sets; audit GPU-10): it holds one (`CudaObs.occupied`), and is its
work-group (`CudaObs.groupOf_eq_of_mem`). -/
theorem CudaObs.occupied_subset_image (O : CudaObs S) (L : S.Launch)
    (started incomplete : Set S.Agent) :
    O.occupied L started incomplete ⊆ O.groupOf L '' (incomplete ∩ {c | S.device c}) := by
  rintro _ ⟨b, -, -, rfl, c, hc, hd, hi⟩
  exact ⟨c, ⟨hi, hd⟩, O.groupOf_eq_of_mem hc⟩

/-- **No more work-groups are occupied than device threads are incomplete** (for every
observations, launch and sets; audit GPU-10): an occupied work-group is the work-group of one of
them (`CudaObs.occupied_subset_image`), so no thread is counted in two. Before the audit, with a
relation whose reflexive closure is not an equivalence, two occupied work-groups could share their
one incomplete thread (scratch/s103/a/verify/GPU-10.lean). -/
theorem CudaObs.encard_occupied_le_incomplete (O : CudaObs S) (L : S.Launch)
    (started incomplete : Set S.Agent) :
    (O.occupied L started incomplete).encard ≤ (incomplete ∩ {c | S.device c}).encard :=
  (Set.encard_le_encard (O.occupied_subset_image L started incomplete)).trans
    (Set.encard_image_le _ _)

/-- No more work-groups are occupied than agents have started, for every observations and sets
(`CudaObs.encard_occupied_le_device`, which counts only the started device threads). -/
theorem CudaObs.encard_occupied_le (O : CudaObs S) (L : S.Launch)
    (started incomplete : Set S.Agent) :
    (O.occupied L started incomplete).encard ≤ started.encard :=
  (O.encard_occupied_le_device L started incomplete).trans
    (Set.encard_le_encard Set.inter_subset_left)

/-! ## `cudaStated` -/

/-- CUDA §5.9.2's guarantee, read off an execution of `L` with the started agents `started`: the
device thread `a` is guaranteed when it, or a device thread of its cluster (its grid, if
cooperative), has started. Threads of other clusters are not guaranteed, and a started host agent
guarantees nothing, even one that `O.group` relates to `a` (audit 101 F1's audit). -/
@[clause Registry.cuda_res_cluster Registry.cuda_other_clusters]
def CudaGuaranteed (O : CudaObs S) (L : S.Launch) (started _incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ∃ b ∈ started, S.device b ∧ (b = a ∨ O.group L b a)

/-- CUDA §5.9.3's kick at the prefix `P` of `X`: no other process's device threads make progress
(ENV-ALONE), and the host waits at `P` (HOST-WAIT) or polls after it (HOST-POLL). It binds only
while a device thread is runnable or launchable (R-KICK-ENABLED), which `ProgressModel.KickFair`
checks. -/
@[clause Registry.cuda_res_kick Registry.cuda_host_poll Registry.cuda_env_alone
  Registry.r_kick_enabled]
def CudaKick (O : CudaObs S) {L : S.Launch} (X : S.Exec L) (P : S.Prefix X) : Prop :=
  O.alone X ∧ (O.waiting X P ∨ O.polling X P)

/-- `cudaStated` asks for no minimal progress (`false`): Execution.Model.API.2's rationale, CUDA
guarantees that the producer starts only if the synchronization API is called. -/
@[clause Registry.cuda_ex_api2]
def cudaMinimal : Bool := false

/-- CUDA's memory fairness: the awaited words of the class `w` are fair, on memory of every kind,
when they are same-block device-scope atomics on non-automatic objects (stated by
Execution.Model.Device.0; `CudaObs.blockAtomic_static` asks the storage condition of each awaited
word, `CudaMemFair.static`, and `CudaObs.blockAtomic_meets` a same-block hand-off on the events, a
reached device-scope atomic store and read by device threads of one CTA,
`ExecSpace.Exec.BlockHandoff` and `CudaMemFair.meets`) or strong cross-proxy words
under PTX §8.6.1's scope condition, which states no storage condition. -/
@[clause Registry.cuda_ex_device0 Registry.ptx_cross_proxy, liveness_only]
def CudaMemFair (O : CudaObs S) (_k : MemKind) (w : S.WordClass) : Prop :=
  O.blockAtomic w ∨ O.crossProxy w

/-- **CUDA's stated memory fairness asks R-STORAGE-DURATION of its same-block branch**
(for every space, observations, memory kind, execution and awaited word): when
`CudaMemFair O k` takes the class of the awaited word `x` of `X` to be fair, `x` is not of an
object with automatic storage duration (`CudaObs.automatic`), or its class is cross-proxy
(`CudaObs.crossProxy`), PTX ISA 9.5 §8.6.1's case, which states no storage condition. Before
audit 105 M2 a same-block class (`CudaObs.blockAtomic`) could hold automatic words. -/
@[stratum E]
theorem CudaMemFair.static (O : CudaObs S) {k : MemKind} {L : S.Launch} {X : S.Exec L}
    {x : S.Word} (hx : S.awaited X x) (h : CudaMemFair O k (S.wordClass X x)) :
    ¬ O.automatic X x ∨ O.crossProxy (S.wordClass X x) :=
  h.imp (O.blockAtomic_static X x hx) id

/-- **CUDA's stated memory fairness asks a same-block hand-off on the events** (R107-M2, B154; for every space, observations, memory kind, execution and awaited word): when
`CudaMemFair O k` takes the class of the awaited word `x` of `X` to be fair, its class is
cross-proxy (`CudaObs.crossProxy`), or `X` has a same-block hand-off of `x`
(`ExecSpace.Exec.BlockHandoff`): a reached device-scope atomic store to `x` by a device thread
`a`, and a reached device-scope atomic read of `x` by a device thread `b` that the launch places
in `a`'s CTA. Before R107-M2 the store, the read and the CTA were `O`'s own observations
(`blockStore`, `blockWait`, `sameCta`), and `CudaMemFair.meets_faithful` read the events only at
observations faithful to them; before audit 106 M6 a same-block class asked no store. -/
@[stratum E]
theorem CudaMemFair.meets (O : CudaObs S) {k : MemKind} {L : S.Launch} {X : S.Exec L}
    {x : S.Word} (hx : S.awaited X x) (h : CudaMemFair O k (S.wordClass X x)) :
    O.crossProxy (S.wordClass X x) ∨ X.BlockHandoff x :=
  h.symm.imp_right (O.blockAtomic_meets X x hx)

/-- **The same-block hand-off's threads have started** (R107-M2; for every space in which an agent
of a reached event has started, as in `machineSpace` and `PTX.ptxSpace`, and every observations,
memory kind, execution and awaited word): when `CudaMemFair O k` takes the class of the awaited
word `x` of `X` to be fair, its class is cross-proxy, or started device threads `a` and `b`, which
the launch places in one CTA (`ExecSpace.sameBlock`), store `x` and read it by device-scope
atomics at events of theirs (`CudaMemFair.meets`). This is the form of `CudaMemFair.meets` before
R107-M2, a started storing thread and a started awaiting thread of one CTA, with the store, the
read and the CTA read on the events. -/
@[stratum E]
theorem CudaMemFair.meets_started (O : CudaObs S) {k : MemKind} {L : S.Launch} {X : S.Exec L}
    {x : S.Word} (hs : ∀ (e : S.Ev X) a, S.evReached e → S.evAgent e = some a → S.started X a)
    (hx : S.awaited X x) (h : CudaMemFair O k (S.wordClass X x)) :
    O.crossProxy (S.wordClass X x) ∨ ∃ (s w : S.Ev X) (a b : S.Agent), S.started X a ∧
      S.started X b ∧ S.device a ∧ S.device b ∧ S.evAgent s = some a ∧ S.evAgent w = some b ∧
      S.evStores s x ∧ S.evAwaits w x ∧ S.sameBlock L a b :=
  (CudaMemFair.meets O hx h).imp_right
    fun ⟨s, w, a, b, hrs, hrw, has, haw, hda, hdb, hst, hwt, hsb⟩ =>
      ⟨s, w, a, b, hs s a hrs has, hs w b hrw haw, hda, hdb, has, haw, hst, hwt, hsb⟩

/-- **CUDA's same-block memory fairness gives a started storing thread and a started awaiting
thread of one CTA** (R111-M1; for every space in which the agent of a reached event has started,
`ExecSpace.ReachedStarted`, as `machineSpace` and `PTX.ptxSpace`, and every observations, memory
kind, execution and awaited word): when `CudaMemFair O k` takes the class of the awaited word `x`
of `X` to be fair, its class is cross-proxy, or started device threads `a` and `b`, which the
launch places in one CTA (`ExecSpace.sameBlock`), store `x` at a reached event
(`ExecSpace.Exec.StoresAt`) and read it at a reached event (`ExecSpace.Exec.AwaitsAt`) by
device-scope atomics. This is 73414c17's `CudaMemFair.meets`, both agents started, with `O`'s
`blockStore`, `blockWait` and `sameCta` (R107-M2 removed the first two) read on the events. -/
@[stratum E]
theorem CudaMemFair.meets_agents (O : CudaObs S) (hS : S.ReachedStarted) {k : MemKind}
    {L : S.Launch} {X : S.Exec L} {x : S.Word} (hx : S.awaited X x)
    (h : CudaMemFair O k (S.wordClass X x)) :
    O.crossProxy (S.wordClass X x) ∨ ∃ a b, S.started X a ∧ S.started X b ∧ S.device a ∧
      S.device b ∧ X.StoresAt x a ∧ X.AwaitsAt x b ∧ S.sameBlock L a b :=
  (CudaMemFair.meets O hx h).imp_right
    fun ⟨s, w, a, b, hrs, hrw, has, haw, hda, hdb, hst, hwt, hsb⟩ =>
      ⟨a, b, hS s a hrs has, hS w b hrw haw, hda, hdb, ⟨s, hrs, has, hst⟩, ⟨w, hrw, haw, hwt⟩, hsb⟩

/-- **CUDA's same-block memory fairness, transported to a faithful ground truth** (R111-M1;
73414c17's `CudaMemFair.meets_faithful`; for every space in which the agent of a reached event has
started, every `cta`, `stores` and `waits` that its event readings are faithful to
(`ExecSpace.BlockFaithful`), and every observations, memory kind, execution and awaited word):
when `CudaMemFair O k` takes the class of the awaited word `x` of `X` to be fair, its class is
cross-proxy, or a started device thread `a` stores to `x` (`stores`) and a started device thread
`b` of `a`'s CTA (`cta`) awaits it (`waits`). The conclusion is 73414c17's; the faithfulness is of
the space's readings instead of `O`'s `blockStore`, `blockWait` and `sameCta`, and the space must
have `ExecSpace.ReachedStarted`. -/
@[stratum E]
theorem CudaMemFair.meets_faithful {ι : Type*} (O : CudaObs S) (hS : S.ReachedStarted)
    {cta : S.Launch → S.Agent → ι} {stores waits : ∀ {L}, S.Exec L → S.Word → S.Agent → Prop}
    (hf : S.BlockFaithful cta stores waits) {k : MemKind} {L : S.Launch} {X : S.Exec L}
    {x : S.Word} (hx : S.awaited X x) (h : CudaMemFair O k (S.wordClass X x)) :
    O.crossProxy (S.wordClass X x) ∨ ∃ a b, S.started X a ∧ S.started X b ∧ S.device a ∧
      S.device b ∧ stores X x a ∧ waits X x b ∧ cta L a = cta L b :=
  (CudaMemFair.meets_agents O hS hx h).imp_right fun ⟨a, b, ha, hb, hda, hdb, hs, hw, hc⟩ =>
    ⟨a, b, ha, hb, hda, hdb, hf.store_of hs, hf.wait_of hw, hf.cta_of hc⟩

/-- **CUDA's same-block memory fairness over `machineSpace`, with no premise** (for
every thread semantics, program, machine observations, CUDA observations, memory kind, launch,
execution and awaited word): `CudaMemFair.meets_agents` with its premise
`ExecSpace.ReachedStarted` discharged (`machineSpace_reachedStarted`). Over a general `ExecSpace`
the premise can fail: it is a property of the space's `started` and `evReached`. -/
@[stratum E]
theorem machineSpace_meets_agents {V : Vocab} {I : ThreadSem V} {P : I.Prog} {M : MachineObs I P}
    (O : CudaObs (machineSpace I P M)) {k : MemKind} {L : (machineSpace I P M).Launch}
    {X : (machineSpace I P M).Exec L} {x : (machineSpace I P M).Word}
    (hx : (machineSpace I P M).awaited X x)
    (h : CudaMemFair O k ((machineSpace I P M).wordClass X x)) :
    O.crossProxy ((machineSpace I P M).wordClass X x) ∨ ∃ a b, (machineSpace I P M).started X a ∧
      (machineSpace I P M).started X b ∧ (machineSpace I P M).device a ∧
      (machineSpace I P M).device b ∧ ExecSpace.Exec.StoresAt (S := machineSpace I P M) X x a ∧
      ExecSpace.Exec.AwaitsAt (S := machineSpace I P M) X x b ∧
      (machineSpace I P M).sameBlock L a b :=
  CudaMemFair.meets_agents O (machineSpace_reachedStarted I P M) hx h

/-- CUDA's environment premises on `X` other than the kick: HOST-CFP (§5.9.1) and the
dependencies of §5.9.3.1. -/
@[clause Registry.cuda_host_cfp Registry.cuda_launch_deps]
def CudaEnvHolds (O : CudaObs S) {L : S.Launch} (X : S.Exec L) : Prop :=
  O.hostCFP X ∧ O.depsKept X

/-- **`cudaStated O`** (REDESIGN.md 6.2, CUDA Programming Guide 13.5 §5.9): guaranteed threads
`CudaGuaranteed O`, kick `CudaKick O`, minimal progress `cudaMinimal` (none), memory fairness
`CudaMemFair O`, the environment premises `CudaEnvHolds O` with no kill, and admission by kick. -/
@[liveness_only]
def cudaStated (O : CudaObs S) : ProgressModel S where
  guaranteed := CudaGuaranteed O
  kick X P := CudaKick O X P
  minimal := cudaMinimal
  memFair := CudaMemFair O
  env := ⟨True, fun X => CudaEnvHolds O X⟩
  admission := .kick

/-- R-XCTA-DEVICE, a policy reading (the second; D73): R-MEMFAIR-XCTA is applied
only to words in device memory. It is this library's restriction, not the guide's condition,
which is storage duration (`CudaObs.automatic` and `CudaObs.xctaWord_static`,
R-STORAGE-DURATION); before audit 104 F7 it was written into `MemFairXcta` as `k = .device`. -/
@[clause Registry.r_xcta_device, liveness_only]
def XctaDevice (k : MemKind) : Prop := k = .device

/-- R-MEMFAIR-XCTA: the awaited words of the class `w` are fair on device memory (`XctaDevice k`,
the policy reading R-XCTA-DEVICE) when `w` is a class of `O.xctaWord`, each of whose awaited words
has a qualifying store and a device waiter of another CTA in its execution
(`CudaObs.xctaWord_meets`, `MemFairXcta.meets`) and is of an object without automatic storage
duration, the guide's condition (`CudaObs.xctaWord_static`, `MemFairXcta.static`,
R-STORAGE-DURATION). Before audit GPU-09 it was `True`: every awaited word of every class was
fair, whoever awaited it and whatever its storage; before audit 103 F7 it read neither the kind
nor the condition, only `O.xctaWord w`, which constrained nothing; before audit 104 F7 (the
second) the storage condition was read as `k = .device`. -/
@[clause Registry.r_memfair_xcta Registry.r_storage_duration, liveness_only]
def MemFairXcta (O : CudaObs S) (k : MemKind) (w : S.WordClass) : Prop :=
  XctaDevice k ∧ O.xctaWord w

/-- **R-MEMFAIR-XCTA is read only of words without automatic storage duration** (the second; for every space, observations, execution and awaited word): when `MemFairXcta` takes
the awaited word `x` of `X` to be fair, `x` is not of an object with automatic storage duration
(`CudaObs.automatic`), the guide's condition, and it is in device memory, R-XCTA-DEVICE's
policy. -/
@[stratum E]
theorem MemFairXcta.static (O : CudaObs S) {L : S.Launch} {X : S.Exec L} {x : S.Word}
    (hx : S.awaited X x) (h : MemFairXcta O (S.memKind X x) (S.wordClass X x)) :
    ¬ O.automatic X x ∧ XctaDevice (S.memKind X x) :=
  ⟨O.xctaWord_static X x hx h.2, h.1⟩

/-- **R-MEMFAIR-XCTA is read only of qualifying words** (for every space,
observations, execution and awaited word): when `MemFairXcta` takes the awaited word `x` of `X` to
be fair, `x` is in device memory, a started device thread `a` stores to it (`xctaStore`), and a
started device thread `b` of another CTA (`sameCta`) waits on it (`waiter`). -/
@[stratum E]
theorem MemFairXcta.meets (O : CudaObs S) {L : S.Launch} {X : S.Exec L} {x : S.Word}
    (hx : S.awaited X x) (h : MemFairXcta O (S.memKind X x) (S.wordClass X x)) :
    S.memKind X x = .device ∧ ∃ a b, S.started X a ∧ S.started X b ∧ S.device a ∧ S.device b ∧
      O.xctaStore X x a ∧ O.waiter X x b ∧ ¬ O.sameCta L a b :=
  ⟨h.1, O.xctaWord_meets X x hx h.2⟩

/-- **The facts R-MEMFAIR-XCTA reads from `O` are faithful** to a ground truth that `ExecSpace`
does not carry (the first): `cta L a`, the CTA of the agent `a` in the launch `L`
(the launch's placement), and `stores X x a` and `waits X x b`, the agents whose events in `X`
store to and wait on the word `x` (the events' labels). Every qualifying store of `O`
(`xctaStore`) is a store, every waiter of `O` (`waiter`) waits, and two agents of one CTA,
one agent included, are in one CTA for `O` (`sameCta`). The fields of `CudaObs` alone constrain
none of this: `sameCta := False` and a constant-true `xctaStore`, `waiter` and `xctaWord` meet
`xctaWord_meets` with one waiting thread as both witnesses, in an execution with no store. -/
structure CudaObs.XctaFaithful {ι : Type*} (O : CudaObs S) (cta : S.Launch → S.Agent → ι)
    (stores waits : ∀ {L}, S.Exec L → S.Word → S.Agent → Prop) : Prop where
  /-- Every qualifying store of `O` stores. -/
  store_of : ∀ {L} {X : S.Exec L} {x a}, O.xctaStore X x a → stores X x a
  /-- Every waiter of `O` waits. -/
  wait_of : ∀ {L} {X : S.Exec L} {x b}, O.waiter X x b → waits X x b
  /-- Two agents of one CTA are in one CTA for `O`. -/
  sameCta_of : ∀ {L a b}, cta L a = cta L b → O.sameCta L a b

/-- **R-MEMFAIR-XCTA is read only of qualifying words, at faithful observations** (the first; for every space, observations faithful to `cta`, `stores` and `waits`, execution and
awaited word): when `MemFairXcta` takes the awaited word `x` of `X` to be fair, `x` is in device
memory, a started device thread `a` stores to it (`stores`), and a started device thread `b` of
another CTA (`cta`) waits on it (`waits`). `MemFairXcta.meets` gives the same with `O`'s own
`xctaStore`, `waiter` and `sameCta`, which mean nothing unless `O` is faithful. -/
@[stratum E]
theorem MemFairXcta.meets_faithful {ι : Type*} (O : CudaObs S) {cta : S.Launch → S.Agent → ι}
    {stores waits : ∀ {L}, S.Exec L → S.Word → S.Agent → Prop}
    (hf : O.XctaFaithful cta stores waits) {L : S.Launch} {X : S.Exec L} {x : S.Word}
    (hx : S.awaited X x) (h : MemFairXcta O (S.memKind X x) (S.wordClass X x)) :
    S.memKind X x = .device ∧ ∃ a b, S.started X a ∧ S.started X b ∧ S.device a ∧ S.device b ∧
      stores X x a ∧ waits X x b ∧ cta L a ≠ cta L b := by
  obtain ⟨hk, a, b, ha, hb, hda, hdb, hs, hw, hc⟩ := MemFairXcta.meets O hx h
  exact ⟨hk, a, b, ha, hb, hda, hdb, hf.store_of hs, hf.wait_of hw, fun e => hc (hf.sameCta_of e)⟩

/-- `cudaStated O` with R-MEMFAIR-XCTA (REDESIGN.md 6.4's `PM.cudaStated.with RMemFairXCTA`): its
memory fairness adds the word classes of `O.xctaWord` on device memory (`MemFairXcta O`), and
every other component is `cudaStated O`'s. -/
@[liveness_only]
def cudaXcta (O : CudaObs S) : ProgressModel S :=
  { cudaStated O with memFair := fun k w => CudaMemFair O k w ∨ MemFairXcta O k w }

/-- **Every branch of `cudaXcta`'s memory fairness but the cross-proxy one asks
R-STORAGE-DURATION** (for every space, observations, execution and awaited word):
when `cudaXcta O` takes the awaited word `x` of `X` to be fair, `x` is not of an object with
automatic storage duration (`CudaObs.automatic`), or its class is cross-proxy
(`CudaObs.crossProxy`, PTX ISA 9.5 §8.6.1, which states no storage condition). The same-block
branch asks it by `CudaObs.blockAtomic_static` (`CudaMemFair.static`), R-MEMFAIR-XCTA by
`CudaObs.xctaWord_static` (`MemFairXcta.static`). -/
@[stratum E]
theorem cudaXcta_static (O : CudaObs S) {L : S.Launch} {X : S.Exec L} {x : S.Word}
    (hx : S.awaited X x) (h : (cudaXcta O).memFair (S.memKind X x) (S.wordClass X x)) :
    ¬ O.automatic X x ∨ O.crossProxy (S.wordClass X x) :=
  Or.elim h (CudaMemFair.static O hx) fun h => .inl (MemFairXcta.static O hx h).1

/-! ## `ptxReading` -/

/-- The guarantee of `ptxReading`: the device thread `a` is guaranteed when it, or a device
thread of its cluster, has started. Cluster co-residency is stated by PTX ISA 9.5 §2.2.2 ("a
group of CTAs that run concurrently or in parallel"); that a started thread keeps progressing is
read as inherited from CUDA C++ (R-PTX-PROGRESS). A started host agent guarantees nothing. -/
@[clause Registry.ptx_cluster_corun Registry.r_ptx_progress]
def PtxGuaranteed (O : CudaObs S) (L : S.Launch) (started _incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ∃ b ∈ started, S.device b ∧ (b = a ∨ O.group L b a)

/-- **`ptxReading O`** (REDESIGN.md 6.2): guaranteed threads `PtxGuaranteed O`; the kick
`CudaKick O`, minimal progress `cudaMinimal` (none), memory fairness `CudaMemFair O`, the
environment premises `CudaEnvHolds O` with no kill, and admission by kick, as in `cudaStated O`.
It is written out, not as `cudaStated O` with a new guarantee, so that its footprint does not hold
CUDA's `CudaGuaranteed`. -/
@[liveness_only]
def ptxReading (O : CudaObs S) : ProgressModel S where
  guaranteed := PtxGuaranteed O
  kick X P := CudaKick O X P
  minimal := cudaMinimal
  memFair := CudaMemFair O
  env := ⟨True, fun X => CudaEnvHolds O X⟩
  admission := .kick

/-! ## Readings: `hsa`, `vulkanModel`, `obe n` and `lobe` -/

/-- The guarantee of `hsa` (R-HSA-PROGRESS, HSA SysArch §2.11 as REDESIGN.md's AMD table cites
it: "the lowest-ID incomplete workgroup of the oldest dispatch is active"): unless the launch is
dispatched under reverse_dispatch_order (`O.reverseDispatch L`, where the table calls the
guarantee void and this one guarantees nothing), the device thread `a` is guaranteed when its
work-group is the lowest incomplete one: an incomplete device thread is `a` or in its work-group,
and no incomplete device thread is in a work-group before it in dispatch-and-ID order
(`O.idLt`, the oldest dispatch first, then the lowest ID). Whether a thread has started does not
matter: a started work-group of higher ID is not guaranteed while a lower one is incomplete, and an
unstarted lowest one is. -/
@[clause Registry.r_hsa_progress]
def HsaGuaranteed (O : CudaObs S) (L : S.Launch) (_started incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ¬ O.reverseDispatch L ∧
    (∃ c ∈ incomplete, S.device c ∧ (c = a ∨ O.group L c a)) ∧
    ∀ b ∈ incomplete, S.device b → ¬ O.idLt L b a

/-- The memory fairness of `hsa` (R-HSA-PROGRESS): only the words of special operations. -/
@[clause Registry.r_hsa_progress, liveness_only]
def HsaMemFair (O : CudaObs S) (_k : MemKind) (w : S.WordClass) : Prop := O.special w

/-- **`hsa O`** (REDESIGN.md 6.2, stated for HSA, a reading for AMD hardware): guarantee
`HsaGuaranteed O` (the lowest-ID incomplete work-group of the oldest dispatch), no kick, no minimal
progress, memory fairness `HsaMemFair O`, no environment premise other than excluding kills. Its
admission is `HsaGuaranteed`'s (an unstarted lowest-ID incomplete work-group is guaranteed, so it
starts); the label `admission` is `.kick`, which `Fair` does not read, since `Admission` has no
constructor for it. OBE's guarantee of every started work-group is not part of it. -/
@[liveness_only]
def hsa (O : CudaObs S) : ProgressModel S where
  guaranteed := HsaGuaranteed O
  kick _ _ := False
  minimal := false
  memFair := HsaMemFair O
  env := ⟨True, fun _ => True⟩
  admission := .kick

/-- `vulkanModel` asks for minimal progress (`true`), a reading (R-MINIMAL): Vulkan states nothing
about progress between invocations. -/
@[clause Registry.r_minimal]
def vulkanMinimal : Bool := true

/-- **`vulkanModel`** (REDESIGN.md 6.2's `vulkan`, named apart from the registry document
`Registry.vulkan`): unfair; no agent is guaranteed, no kick, no memory fairness,
no environment premise other than excluding kills; the only component is minimal progress
(`vulkanMinimal`, R-MINIMAL). -/
@[liveness_only]
def vulkanModel : ProgressModel S where
  guaranteed _ _ _ _ := False
  kick _ _ := False
  minimal := vulkanMinimal
  memFair _ _ := False
  env := ⟨True, fun _ => True⟩
  admission := .kick

/-- The guarantee of `obe n` (R-OBE, with the co-residency of `n` work-groups, RES-OCC(n)): the
device thread `a` is guaranteed when it, or a device thread of its work-group, has started; and
also when fewer than `n` device work-groups are occupied (`CudaObs.occupied`, counted by
`Set.encard`; host agents occupy none) and every dependency of `a` (`O.deps L a`) is done, since a
free slot then admits it. In a fair execution an
unstarted guaranteed thread must start, so one with a thread left unstarted whose dependencies
are done has at least `n` occupied work-groups (`obe_not_fair_of_capacity`). -/
@[clause Registry.r_obe]
def ObeGuaranteed (O : CudaObs S) (n : ℕ) (L : S.Launch) (started incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ((∃ b ∈ started, S.device b ∧ (b = a ∨ O.group L b a)) ∨
    ((O.occupied L started incomplete).encard < n ∧ ∀ b, O.deps L a b → b ∉ incomplete))

/-- **`obe O n`** (REDESIGN.md 6.2, occupancy-bound execution, a reading): guarantee
`ObeGuaranteed O n` (a started work-group, and every thread whose dependencies are done while
fewer than `n` work-groups are occupied), no kick, no minimal progress, no memory fairness, no
environment premise other than excluding kills. The occupancy of `n` is enforced by the guarantee;
`admission := .occupancy n` is its label, which `Fair` does not read. -/
@[liveness_only]
def obe (O : CudaObs S) (n : ℕ) : ProgressModel S where
  guaranteed := ObeGuaranteed O n
  kick _ _ := False
  minimal := false
  memFair _ _ := False
  env := ⟨True, fun _ => True⟩
  admission := .occupancy n

/-- **Fairness under `obe O n`**, for every execution `X`: `X` is fair exactly when it is not killed
and is thread-fair under `obe O n`; the kick, memory fairness and environment premises ask
nothing, and kills are excluded. -/
@[stratum E]
theorem obe_fair_iff (O : CudaObs S) (n : ℕ) {L : S.Launch} (X : S.Exec L) :
    (obe O n).Fair X ↔ ¬ S.killed X ∧ (obe O n).ThreadFair X :=
  ⟨fun h => ⟨fun hk => h.1 hk trivial, (h.2 fun hk => h.1 hk trivial).1⟩,
    fun h => ⟨fun hk => absurd hk h.1, fun _ =>
      ⟨h.2, fun _ hk _ => hk.elim, fun hm => Bool.noConfusion hm, fun _ _ hf => hf.elim,
        trivial⟩⟩⟩

/-- **`obe O n` is thread-fair at full occupancy**, for every execution `X`: if at least `n` device
work-groups are occupied in `X` and every thread of a started work-group (a started agent, or one
that `O.group` relates to a started agent) is infinite, done or blocked, `X` is thread-fair under
`obe O n`, whatever the threads left unstarted. -/
@[stratum E]
theorem obe_threadFair_of_full (O : CudaObs S) (n : ℕ) {L : S.Launch} {X : S.Exec L}
    (hn : (n : ℕ∞) ≤ (O.occupied L {b | S.started X b} {b | ¬ S.done X b}).encard)
    (hs : ∀ a b, S.started X b → (b = a ∨ O.group L b a) →
      S.infinite X a ∨ S.done X a ∨ S.blocked X a) :
    (obe O n).ThreadFair X := by
  rintro a ⟨-, ⟨b, hb, -, hba⟩ | ⟨hlt, -⟩⟩
  · exact hs a b hb hba
  · exact absurd hn (not_le.mpr hlt)

/-- **The capacity of `obe O n` is enforced**, for every execution `X` that is not killed: if
fewer than `n` device work-groups are occupied in `X` (host agents occupy none), and a device
thread `a` whose dependencies are all done in `X` is neither infinite nor done nor blocked (as a
thread that never starts is), `X` is not fair under `obe O n`. -/
@[stratum E]
theorem obe_not_fair_of_capacity (O : CudaObs S) (n : ℕ) {L : S.Launch} {X : S.Exec L}
    (hk : ¬ S.killed X)
    (hn : (O.occupied L {b | S.started X b} {b | ¬ S.done X b}).encard < n)
    {a : S.Agent} (hd : S.device a) (hdeps : ∀ b, O.deps L a b → S.done X b)
    (ha : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) : ¬ (obe O n).Fair X :=
  fun hf => by
    rcases (hf.2 hk).1 a ⟨hd, .inr ⟨hn, fun b hb hb' => hb' (hdeps b hb)⟩⟩ with h | h | h
    · exact ha.1 h
    · exact ha.2.1 h
    · exact ha.2.2 h

/-- **More capacity, fewer fair executions**: `obe O n ≤ obe O m` when `n ≤ m`, for every
observations; every execution fair under `obe O m` is fair under `obe O n` (`obe O n` guarantees
no thread that `obe O m` does not), and both exclude kills. So termination under `obe O n` gives
termination under `obe O m`, and a hang under `obe O m` a hang under `obe O n`. -/
@[stratum E]
theorem obe_mono (O : CudaObs S) {n m : ℕ} (h : n ≤ m) : obe O n ≤ obe O m :=
  ⟨fun X hf => (obe_fair_iff O n X).2 ⟨((obe_fair_iff O m X).1 hf).1, fun a ⟨hd, hg⟩ =>
    ((obe_fair_iff O m X).1 hf).2 a ⟨hd, hg.imp_right fun ⟨hlt, hdeps⟩ =>
      ⟨hlt.trans_le (by exact_mod_cast h), hdeps⟩⟩⟩, id⟩

/-- **The lowest-ID incomplete work-group is guaranteed under `hsa O`**, for every execution `X`
that is not killed and every launch not dispatched under reverse_dispatch_order: if a device
thread `a` is not done in `X`, no device thread that is not done is in a work-group before it in
dispatch-and-ID order (`O.idLt`), and `a` is neither infinite nor blocked (as a thread that never
starts is), `X` is not fair under `hsa O`. -/
@[stratum E]
theorem hsa_not_fair_of_lowest (O : CudaObs S) {L : S.Launch} {X : S.Exec L}
    (hk : ¬ S.killed X) (hr : ¬ O.reverseDispatch L) {a : S.Agent} (hd : S.device a)
    (hi : ¬ S.done X a) (hlow : ∀ b, ¬ S.done X b → S.device b → ¬ O.idLt L b a)
    (ha : ¬ S.infinite X a ∧ ¬ S.blocked X a) : ¬ (hsa O).Fair X :=
  fun hf => by
    rcases (hf.2 hk).1 a ⟨hd, hr, ⟨a, hi, hd, .inl rfl⟩, hlow⟩ with h | h | h
    · exact ha.1 h
    · exact hi h
    · exact ha.2 h

/-- The guarantee of `lobe` (R-LOBE): the device thread `a` is guaranteed when it, a device thread
of its work-group, or a device thread of a later work-group in launch order has started; a started
host agent guarantees nothing. -/
@[clause Registry.r_lobe]
def LobeGuaranteed (O : CudaObs S) (L : S.Launch) (started _incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ∃ b ∈ started, S.device b ∧ (b = a ∨ O.group L b a ∨ O.before L a b)

/-- **`lobe O`** (REDESIGN.md 6.2, linear occupancy-bound execution, a reading): guarantee
`LobeGuaranteed O`, no kick, no minimal progress, no memory fairness, no environment premise
other than excluding kills, admission by kick. -/
@[liveness_only]
def lobe (O : CudaObs S) : ProgressModel S where
  guaranteed := LobeGuaranteed O
  kick _ _ := False
  minimal := false
  memFair _ _ := False
  env := ⟨True, fun _ => True⟩
  admission := .kick

/-! ## `launchOrder`, denied -/

/-- The launch-order guarantee (RES-ORDER), which CUDA denies (CUDA-5.9.3.1-NO-LAUNCH-ORDER): the
device thread `a` is guaranteed when a device thread of a later block in launch order has started;
a started host agent guarantees nothing. -/
@[clause Registry.cuda_no_launch_order]
def LaunchOrderGuaranteed (O : CudaObs S) (L : S.Launch) (started _incomplete : Set S.Agent)
    (a : S.Agent) : Prop :=
  S.device a ∧ ∃ b ∈ started, S.device b ∧ O.before L a b

/-- **`launchOrder O`** (REDESIGN.md 6.2, denied): `cudaStated O` whose guarantee also holds the
launch-order guarantee `LaunchOrderGuaranteed O`. -/
@[liveness_only]
def launchOrder (O : CudaObs S) : ProgressModel S :=
  { cudaStated O with
    guaranteed := fun L st inc a =>
      CudaGuaranteed O L st inc a ∨ LaunchOrderGuaranteed O L st inc a }

/-- **The countermodel of `launchOrder`**, for every semantics, specification and observations:
an execution of an admitted launch that is maximal, fair under `cudaStated O`, neither complete
nor killed, and in which a device thread that the launch order guarantees
(`LaunchOrderGuaranteed`) has not started, is a hang under `cudaStated O`. The toy instance, two
single-thread blocks where the second spins on the first's flag and the first never starts, is in
GPUCoreTest/ProgressModels.lean. The proof projects the hang that its hypothesis gives and does
not use the launch-order conjunct, so rule R3 does not count it as a companion of the denied
clause (audit GPU-15): R3's companion is the separation `launchOrder_separates`. -/
@[stratum L]
theorem launchOrder_countermodel {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X ∧
      ∃ a, LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
        ¬ S.started X a) :
    Hangs Sem Sp (cudaStated O) :=
  ⟨L, hL, X, hX, h.1, h.2.1, h.2.2.1, h.2.2.2.1⟩

/-- **The countermodel's execution is not fair under `launchOrder O`**, for every execution `X`
that is not killed: if a device thread `a` that the launch order guarantees is neither infinite
nor done nor blocked in `X` (as a thread that never starts is, on the toy machine), `X` is not
thread-fair under `launchOrder O`. -/
@[stratum E]
theorem launchOrder_not_fair (O : CudaObs S) {L : S.Launch} {X : S.Exec L}
    (hk : ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) : ¬ (launchOrder O).Fair X :=
  fun hf => by
    rcases (hf.2 hk).1 a (.inr ha) with h | h | h
    · exact hn.1 h
    · exact hn.2.1 h
    · exact hn.2.2 h

/-- **The countermodel separates `cudaStated O` from `launchOrder O`** (R3's companion of the
denied clause, a separation, audit GPU-15), for every semantics, specification and observations:
an execution of an admitted launch that is maximal, fair under `cudaStated O`, neither complete
nor killed, in which a device thread `a` that the launch order guarantees is neither infinite nor
done nor blocked, is a hang under `cudaStated O` and is not fair under `launchOrder O`. The second
conjunct is proved through `a`'s launch-order guarantee (`launchOrder_not_fair`), so the denied
clause is what excludes the hang. -/
@[stratum E]
theorem launchOrder_separates {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  ⟨⟨L, hL, X, hX, h.1, h.2.1, h.2.2.1, h.2.2.2⟩, launchOrder_not_fair O h.2.2.2 ha hn⟩

/-! ## The order -/

/-- `cudaStated O ≤ launchOrder O`, for every observations: every execution fair under
`launchOrder O` is fair under `cudaStated O` (its guarantee is larger, every other component the
same), and both exclude kills. -/
@[stratum E]
theorem cudaStated_le_launchOrder (O : CudaObs S) : cudaStated O ≤ launchOrder O :=
  ⟨fun _ h => ⟨h.1, fun hk => let h' := h.2 hk
    ⟨fun a ha => h'.1 a (.inl ha), h'.2⟩⟩, id⟩

/-- `cudaStated O ≤ cudaXcta O`, for every observations: every execution fair under `cudaXcta O`
is fair under `cudaStated O` (its memory fairness is larger, every other component the same),
and both exclude kills. -/
@[stratum E]
theorem cudaStated_le_cudaXcta (O : CudaObs S) : cudaStated O ≤ cudaXcta O :=
  ⟨fun _ h => ⟨h.1, fun hk => let h' := h.2 hk
    ⟨h'.1, h'.2.1, h'.2.2.1, fun w hw hf => h'.2.2.2.1 w hw (.inl hf), h'.2.2.2.2⟩⟩, id⟩

/-- **`cudaXcta O`'s memory fairness** (for every observations `O`, memory kind and word class;
audit GPU-09): the class `w` is fair on memory of the kind `k` exactly when CUDA's
memory fairness covers it or `k` is device memory and `w` is a class of `O.xctaWord`, whose
awaited words meet R-MEMFAIR-XCTA's condition (`CudaObs.xctaWord_meets`). -/
@[stratum E]
theorem cudaXcta_memFair_iff (O : CudaObs S) (k : MemKind) (w : S.WordClass) :
    (cudaXcta O).memFair k w ↔ CudaMemFair O k w ∨ (k = .device ∧ O.xctaWord w) :=
  Iff.rfl

/-- **R-MEMFAIR-XCTA adds nothing off its condition** (for every observations `O`, memory kind
and word class `w` that `O` does not observe to meet the condition; audit GPU-09): `cudaXcta O`
asks of `w` what `cudaStated O` asks. Before the fix every class was fair under `cudaXcta O`. -/
@[stratum E]
theorem cudaXcta_memFair_iff_of_not (O : CudaObs S) {w : S.WordClass} (h : ¬ O.xctaWord w)
    (k : MemKind) : (cudaXcta O).memFair k w ↔ (cudaStated O).memFair k w :=
  ⟨fun h' => h'.resolve_right fun h'' => h h''.2, fun h' => Or.inl h'⟩

/-- **A larger cluster relation leaves fewer fair executions** (for every space, observations
`O`, relation `g` whose reflexive closure is an equivalence at every launch, and execution `X` of
a launch `L` at which `g` relates every pair of distinct agents that `O.group` relates): an
execution fair under `cudaStated` of `O` with the relation `g` is fair under `cudaStated O`. Every thread that `CudaGuaranteed O` guarantees, the relation `g`
guarantees too, and every other component is `O`'s. -/
@[stratum E]
theorem cudaStated_fair_of_group {O : CudaObs S} {g : S.Launch → S.Agent → S.Agent → Prop}
    {hg : ∀ L, Equivalence fun a b => a = b ∨ g L a b} {L : S.Launch} {X : S.Exec L}
    (h : ∀ a b, O.group L a b → a = b ∨ g L a b)
    (hX : (cudaStated { O with group := g, group_equivalence := hg }).Fair X) :
    (cudaStated O).Fair X :=
  ⟨hX.1, fun hk => let h' := hX.2 hk
    ⟨fun a ⟨hd, b, hb, hbd, hba⟩ => h'.1 a ⟨hd, b, hb, hbd, hba.elim .inl (h b a)⟩, h'.2⟩⟩

/-- `cudaStated O ≤ cudaStated` of `O` with the relation `g`, for every observations `O` and
relation `g` whose reflexive closure is an equivalence (`hg`) and that relates, at every launch,
every pair of distinct agents that `O.group` relates (`cudaStated_fair_of_group` at every
execution); both exclude kills. -/
@[stratum E]
theorem cudaStated_le_group (O : CudaObs S) (g : S.Launch → S.Agent → S.Agent → Prop)
    (hg : ∀ L, Equivalence fun a b => a = b ∨ g L a b)
    (h : ∀ L a b, O.group L a b → a = b ∨ g L a b) :
    cudaStated O ≤ cudaStated { O with group := g, group_equivalence := hg } :=
  ⟨fun _ hX => cudaStated_fair_of_group (h _) hX, id⟩

end GPUCore
