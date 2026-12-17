module

public import GPUCore.Footprint

/-!
# Faults and liveness UB

REDESIGN.md 3.3: `Fault` is the undefined behaviour that a finite prefix of an execution shows,
which the unconditional stratum U proves absent; `LivenessUB` is the undefined behaviour that only
a fair infinite or maximal execution shows, which lives in the liveness stratum L (6.7). Each
rule constructor names the vendor rule it stands for (REDESIGN.md 3.4 and 3.5); the names of the
`BarRule`, `TmemRule` and `RegRule` constructors other than the five 3.4 names are this file's.

`LivenessUB` is `@[liveness_only]`: linter rule R1 rejects a U declaration that reaches it.

GPUCore/PTXBar.lean gives `barMisuse .overrun`, `barMisuse .redMix`, `barMisuse .clusterTwice` and
`mbarLag` their clauses, with registry entries, over programs of barrier instructions (LANES.md
A8); GPUCore/PTXAlloc.lean gives them to the `tmem` faults (`ctaGroupMix` since round 96, and the
exclusive allocations' `nCols` range, `exclusiveNotSole`, `exclusiveMismatch` and
`exclusiveDeallocCols` over the CTAs that share the allocation permit since round 97) and to
the `regs` faults, GPUCore/PTXDsmem.lean to `peerSmem`, GPUCore/PTXClc.lean to `clcRetry` and
`clcMulticastExited`, GPUCore/PTXMultimem.lean to `multimemMisuse`, GPUCore/PTXFabric.lean to
`fabricAfterExit` (and, over fabric submit groups since round 97, `fabricArriveUnsubmitted` and
`fabricArrivePending`), and GPUCore/AMDBar.lean to the AMDGPU `barMisuse` rules `dropNegative`,
`expectedBelowArrive`, `arriveThenDrop` and `uninit`.
-/

@[expose] public section

namespace GPUCore

/-- A misuse of a barrier that a finite prefix shows (REDESIGN.md 3.4). -/
inductive BarRule where
  /-- PTX §9.7.15.1: a warp executes more `barrier{.cta}` instructions than intended (an arrive
  followed by any other `barrier{.cta}` instruction to the same barrier) before the barrier's
  reset. -/
  | overrun
  /-- PTX §9.7.15.1: `barrier{.cta}.red` intermixed with `barrier{.cta}.sync` or
  `barrier{.cta}.arrive` on the same active barrier. -/
  | redMix
  /-- PTX §9.7.15.3: a thread arrives at `barrier.cluster` twice before the barrier completes. -/
  | clusterTwice
  /-- AMDGPU barrier model: a drop makes the barrier object's expected count negative. -/
  | dropNegative
  /-- AMDGPU barrier model: an arrive that updates the expected count makes it less than or equal
  to the arrive count. -/
  | expectedBelowArrive
  /-- AMDGPU barrier model, barrier drop races: a thread arrives at a barrier object and then
  drops it, and the arrive barrier-participates-in a wait while no wait that it
  barrier-participates-in barrier-executes-before the drop. -/
  | arriveThenDrop
  /-- AMDGPU barrier model: an operation on an uninitialized barrier object. -/
  | uninit
  deriving Repr, BEq, DecidableEq

/-- A misuse of Tensor Memory that a finite prefix shows (REDESIGN.md 3.5, PTX §9.7.18.7.1). -/
inductive TmemRule where
  /-- An allocation not deallocated with `tcgen05.dealloc` before the kernel exits. -/
  | notDeallocated
  /-- The number of columns increases between two allocations. -/
  | colsGrow
  /-- `nCols` outside its range: a power of 2 in [32, 512] without `.exclusive`; with it, a
  multiple of 32 in [32, 512] on sm_100f and in [32, 576] on sm_107f, which GPUCore/PTXAlloc.lean
  reads as [32, the target's maximum], the maximum a parameter of the program. -/
  | nCols
  /-- Two `.cta_group` values in one kernel. -/
  | ctaGroupMix
  /-- An allocation after `relinquish_alloc_permit`. -/
  | allocAfterRelinquish
  /-- An allocation without `.exclusive` by the CTA that holds a live exclusive allocation
  (`tcgen05.alloc.exclusive`), which must be the only live allocation until its
  `tcgen05.dealloc.exclusive` (R-TMEM-EXCL-OWNER; an exclusive allocation of that CTA blocks
  instead). -/
  | exclusiveNotSole
  /-- A deallocation with `.exclusive` of an allocation made without it, or without `.exclusive`
  of one made with it. -/
  | exclusiveMismatch
  /-- A `tcgen05.dealloc.exclusive` of another number of columns than the exclusive allocation. -/
  | exclusiveDeallocCols
  deriving Repr, BEq, DecidableEq

/-- A misuse of `setmaxnreg` that a finite prefix shows (REDESIGN.md 3.5, PTX §9.7.21.5). -/
inductive RegRule where
  /-- A `setmaxnreg` instruction not executed by all warps in the warpgroup. -/
  | partialWarpgroup
  /-- The warpgroup does not synchronize explicitly before a subsequent `setmaxnreg`. -/
  | unsynchronized
  deriving Repr, BEq, DecidableEq

/-- Undefined behaviour that a finite prefix shows (REDESIGN.md 3.3). The unconditional stratum
proves that none occurs. -/
inductive Fault where
  /-- An operation is still in flight where its completion is required. -/
  | inFlight
  /-- No rule of the semantics covers the step. -/
  | noRule
  /-- A hazard on a resource. -/
  | hazard
  /-- Divergence where convergence is required. -/
  | divergence
  /-- A misuse of a barrier (REDESIGN.md 3.4). -/
  | barMisuse (r : BarRule)
  /-- A waiter more than one phase behind its mbarrier: a conservative refusal (R-MBAR-VALID, a
  reading), not stated UB. -/
  | mbarLag
  /-- A misuse of Tensor Memory (REDESIGN.md 3.5). -/
  | tmem (r : TmemRule)
  /-- A misuse of `setmaxnreg` (REDESIGN.md 3.5). -/
  | regs (r : RegRule)
  /-- PTX §2.2.2: shared memory of a peer CTA used before it exists or after the peer exited. -/
  | peerSmem
  /-- PTX §9.7.11.5: a fabric operation submitted after grid exit. -/
  | fabricAfterExit
  /-- PTX §9.7.11.5.5: a thread arrives at the mbarrier that tracks its fabric operations while
  one of them is not submitted (R-FABRIC-ARRIVE reads the arrive as the phase advance). -/
  | fabricArriveUnsubmitted
  /-- PTX §9.7.11.5.5: a thread arrives at the mbarrier that tracks its fabric operations while a
  fabric operation that it issued is in no fabric submit group that a wait completed: a group that
  it committed is pending, or a plain `fabric.submit` submitted the operation, which puts it in no
  group (R-FABRIC-GROUP, R-FABRIC-PENDING). -/
  | fabricArrivePending
  /-- PTX §9.7.15.18: a `clusterlaunchcontrol.try_cancel` issued after the CTA observed one
  fail. -/
  | clcRetry
  /-- PTX §9.7.15.18: an instruction with `.multicast::cluster::all` while a CTA of the cluster
  has exited. -/
  | clcMulticastExited
  /-- PTX §8.2.3: an operation other than `multimem.*` or a `.multimem` fabric instruction on a
  multimem address. -/
  | multimemMisuse
  deriving Repr, BEq, DecidableEq

/-- Undefined behaviour that only a fair infinite or maximal execution shows (REDESIGN.md 3.3 and
6.7). Only the liveness stratum L may reach it (linter rule R1). -/
@[liveness_only]
inductive LivenessUB where
  /-- AMDGPU barrier model: a barrier wait never completes. -/
  | waitNeverCompletes
  /-- PTX §9.7.18.7.1, `.cta_group::2`: a peer CTA never participates. -/
  | peerNeverParticipates
  /-- CUDA C++ [intro.progress.1], LLVM `mustprogress`, SPIR-V maximal reconvergence: a device
  thread never performs a progress action. -/
  | noProgressAction
  deriving Repr, BEq, DecidableEq

/-! ## The schedule machine of the fault modules

The fault modules GPUCore/PTXBar.lean, PTXAlloc.lean, PTXDsmem.lean, PTXClc.lean,
PTXMultimem.lean, PTXFabric.lean and AMDBar.lean run a program of agents one instruction at a time
along a schedule, which names the agent of each step. `AgentProg` is their program type, and a module's
`Sched` instance gives its initial state, its step and its check at the end of a schedule;
`AgentProg.run`, `AgentProg.Triggers` and `AgentProg.FaultFree` are defined once over them. -/

/-- Every schedule of `n` steps over the agents `0`, ..., `k - 1`: every list of length `n` of
numbers below `k`. -/
def schedules (k : Nat) : Nat → List (List Nat)
  | 0 => [[]]
  | n + 1 => (List.range k).flatMap fun a => (schedules k n).map (a :: ·)

/-- A program of agents of a fault module: the instructions `code` of each agent, of type `Op`, in
program order (the agent `a` runs `code[a]`), and the module's parameter `par` of the program, of
type `π` (for GPUCore/PTXBar.lean, the arrivals that complete a phase of each barrier object). -/
structure AgentProg (Op π : Type) where
  /-- The instructions of each agent. -/
  code : List (List Op)
  /-- The module's parameter of the program. -/
  par : π

/-- The schedule machine of a fault module, over its instructions `Op`, its program parameter `π`
and its states `S`: the initial state of a program, one step of an agent, and the check at the
end of a schedule. -/
class Sched (Op π : Type) (S : outParam Type) where
  /-- The initial state of the program. -/
  start : AgentProg Op π → S
  /-- One step of the agent `a` of the program at a state: `none` when the step is skipped (the
  agent has no instruction left or is blocked), otherwise the fault it shows or the next state. -/
  next : AgentProg Op π → S → Nat → Option (Except Fault S)
  /-- The fault that the state at the end of a schedule shows, if any; by default none. -/
  halt : AgentProg Op π → S → Option Fault := fun _ _ => none

namespace AgentProg

variable {Op π S : Type}

/-- The number of instructions of `P`, over all its agents. -/
def size (P : AgentProg Op π) : Nat := (P.code.map List.length).sum

variable [Sched Op π S]

/-- The first fault of the run of `P` from the state `σ` along the schedule `s`, which names the
agent of each step: the fault of the first step that faults, or, when no step faults, the fault
that `Sched.halt` gives at the end of `s`. -/
def run (P : AgentProg Op π) : S → List Nat → Option Fault
  | σ, [] => Sched.halt P σ
  | σ, a :: s =>
    match Sched.next P σ a with
    | none => run P σ s
    | some (.error f) => some f
    | some (.ok σ') => run P σ' s

/-- The program `P` triggers the fault `f`: the run of some schedule of `P.size` steps over its
agents, from its initial state, meets `f` as its first fault. -/
def Triggers (P : AgentProg Op π) (f : Fault) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, P.run (Sched.start P) s = some f

/-- `AgentProg.Triggers` is decidable: it quantifies over a finite list of schedules. -/
instance (P : AgentProg Op π) (f : Fault) : Decidable (P.Triggers f) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- The program `P` shows no fault: the run of every schedule of `P.size` steps over its agents,
from its initial state, meets none. -/
def FaultFree (P : AgentProg Op π) : Prop :=
  ∀ s ∈ schedules P.code.length P.size, P.run (Sched.start P) s = none

/-- `AgentProg.FaultFree` is decidable: it quantifies over a finite list of schedules. -/
instance (P : AgentProg Op π) : Decidable P.FaultFree :=
  inferInstanceAs (Decidable (∀ s ∈ _, _))

end AgentProg

/-- A list is a schedule of `schedules k n` exactly when it has `n` entries, each below `k`. -/
theorem mem_schedules {k n : Nat} {s : List Nat} :
    s ∈ schedules k n ↔ s.length = n ∧ ∀ a ∈ s, a < k := by
  induction n generalizing s with
  | zero => cases s <;> simp [schedules]
  | succ n ih =>
    cases s with
    | nil => simp [schedules]
    | cons b s =>
      simp only [schedules, List.mem_flatMap, List.mem_range, List.mem_map, List.cons.injEq,
        List.length_cons, Nat.add_right_cancel_iff, List.mem_cons, forall_eq_or_imp]
      constructor
      · rintro ⟨a, ha, s', hs', rfl, rfl⟩
        exact ⟨(ih.mp hs').1, ha, (ih.mp hs').2⟩
      · rintro ⟨hl, hb, hs⟩
        exact ⟨b, hb, s, ih.mpr ⟨hl, hs⟩, rfl, rfl⟩

/-- Every instruction list of a program `P` has at most `P.size` instructions. -/
theorem AgentProg.length_le_size {Op π : Type} {P : AgentProg Op π} {t : List Op}
    (h : t ∈ P.code) : t.length ≤ P.size := by
  obtain ⟨code, par⟩ := P
  show t.length ≤ (code.map List.length).sum
  have h' : t ∈ code := h
  clear h
  induction code with
  | nil => cases h'
  | cons u L ih =>
    rw [List.map_cons, List.sum_cons]
    cases List.mem_cons.mp h' with
    | inl e => subst e; exact Nat.le_add_right _ _
    | inr m => exact Nat.le_trans (ih m) (Nat.le_add_left _ _)


/-- **A state invariant that excludes a fault**, for every schedule machine, program `P`, fault
`f`, predicate `I` on states, schedule `s` and state `σ`: when no step of any agent from
a state where `I` holds shows `f`, every step from such a state that shows no fault gives a state
where `I` holds, and the check at the end of a schedule gives no `f` at such a state, the run of
`s` from `σ`, where `I` holds, does not meet `f` as its first fault. -/
theorem AgentProg.run_ne_of_inv {Op π S : Type} [Sched Op π S] {P : AgentProg Op π} {f : Fault}
    (I : S → Prop) (hstep : ∀ σ a, I σ → Sched.next P σ a ≠ some (.error f))
    (hok : ∀ σ σ' a, I σ → Sched.next P σ a = some (.ok σ') → I σ')
    (hhalt : ∀ σ, I σ → Sched.halt P σ ≠ some f) :
    ∀ (s : List Nat) (σ : S), I σ → P.run σ s ≠ some f
  | [], σ, h => by rw [AgentProg.run]; exact hhalt σ h
  | a :: s, σ, h => by
    rw [AgentProg.run]
    cases hn : Sched.next P σ a with
    | none => exact AgentProg.run_ne_of_inv I hstep hok hhalt s σ h
    | some r =>
      cases r with
      | error e =>
        intro he
        cases he
        exact hstep σ a h hn
      | ok σ' => exact AgentProg.run_ne_of_inv I hstep hok hhalt s σ' (hok σ σ' a h hn)

/-- `AgentProg.run_ne_of_inv` from the initial state, for every schedule machine, program `P`,
fault `f` and predicate `I` on states: when `I` holds at `Sched.start P` and is kept
as there, `P` does not trigger `f`. -/
theorem AgentProg.not_triggers_of_inv {Op π S : Type} [Sched Op π S] {P : AgentProg Op π}
    {f : Fault} (I : S → Prop) (h0 : I (Sched.start P))
    (hstep : ∀ σ a, I σ → Sched.next P σ a ≠ some (.error f))
    (hok : ∀ σ σ' a, I σ → Sched.next P σ a = some (.ok σ') → I σ')
    (hhalt : ∀ σ, I σ → Sched.halt P σ ≠ some f) : ¬ P.Triggers f :=
  fun ⟨s, _, hr⟩ => AgentProg.run_ne_of_inv I hstep hok hhalt s _ h0 hr

end GPUCore
