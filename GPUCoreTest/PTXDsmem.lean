module

public import GPUCore.PTXDsmem

/-!
# The distributed shared memory fault of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXDsmem.lean: two-CTA programs
that trigger the fault `peerSmem` and one that shows no fault and completes, each decided by
`decide`.

* `early`: a CTA accesses its peer's shared memory before the peer has run an instruction.
* `exited`: a CTA accesses its peer's shared memory after the peer has run all its instructions,
  in some schedule.
* `synced`: the pattern of PTX ISA 9.5 §2.2.2, a cluster barrier before the access and one after
  it, which the peer waits at before it exits, shows no fault.
* `#footprint` of `PTXDsmem.dsmemSched`.
* Round 98 (BUGS.md B119), the theorems for every program: `not_triggers_of_local` at `ownOnly`
  (three CTAs, eleven instructions, whose schedules are not enumerated) and `selfOnly`;
  `peer_of_triggers` at `early` and `exited`; `triggers_of_peer_first` at `beforeBar` and
  `wideEarly`; `triggers_iff_peer` at `peersOnly` (triggers) and `peersOwn` (does not); and
  `#lint_strata` of the four.
-/

@[expose] public section

namespace GPUCore.Tests.PTXDsmem

open GPUCore.PTXDsmem

/-- The instructions that the CTAs of `P` have left after the run of the schedule `s` from `σ`,
and the CTAs blocked at its end, or `none` when a step faults: `some 0` when the run executes every
instruction and leaves no CTA waiting. -/
def left (P : DsmemProg) : DsmemState → List Nat → Option Nat
  | σ, [] => some ((List.range P.code.length).map fun a =>
      (σ.code a).length + if σ.bar.blocked a then 1 else 0).sum
  | σ, a :: s =>
    match dsmemStep P σ a with
    | none => left P σ s
    | some (.error _) => none
    | some (.ok σ') => left P σ' s

/-- The program `P` completes: the run of some schedule of `P.size` steps executes every
instruction of every CTA, with no fault on the way, and leaves no CTA waiting. -/
def Completes (P : DsmemProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, left P (dsmemInit P) s = some 0

/-- `Completes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : DsmemProg) : Decidable (Completes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- **Triggers.** CTA 0 accesses the shared memory of CTA 1, which arrives at the cluster barrier;
when CTA 0 runs first, CTA 1 has run no instruction. -/
def early : DsmemProg := ⟨[[.peer 1], [.bar .clusterArrive]], fun _ => 2⟩

/-- `early` triggers `peerSmem`. -/
theorem early_triggers : early.Triggers .peerSmem := by decide

/-- **Triggers.** Both CTAs arrive at the cluster barrier and wait, and then CTA 0 accesses the
shared memory of CTA 1, which has nothing left to run: when CTA 1 runs its wait first, it has
exited when the access runs. -/
def exited : DsmemProg :=
  ⟨[[.bar .clusterArrive, .bar .clusterWait, .peer 1], [.bar .clusterArrive, .bar .clusterWait]],
    fun _ => 2⟩

/-- `exited` triggers `peerSmem`. -/
theorem exited_triggers : exited.Triggers .peerSmem := by decide

/-- **No fault.** Both CTAs arrive at the cluster barrier and wait; CTA 0 accesses the shared
memory of CTA 1 and arrives again, and CTA 1 arrives again and waits, so it exits only after the
access. -/
def synced : DsmemProg :=
  ⟨[[.bar .clusterArrive, .bar .clusterWait, .peer 1, .bar .clusterArrive],
    [.bar .clusterArrive, .bar .clusterWait, .bar .clusterArrive, .bar .clusterWait]],
    fun _ => 2⟩

/-- `synced` shows no fault in any schedule, and some schedule runs every instruction. Its 256
schedules pass the elaborator's recursion depth under `decide`, so the kernel evaluates the
instance (`decide +kernel`, no axiom). -/
theorem synced_faultFree : synced.FaultFree ∧ Completes synced := by decide +kernel

/--
info: footprint of GPUCore.PTXDsmem.dsmemSched: 5 clauses
  GPUCore.PTXBar.ClusterTwice: PTX-9.7.15.3-ONCE (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.MbarLag: R-MBAR-VALID (isa), tiers {reading}, status {active}
  GPUCore.PTXBar.Overrun: PTX-9.7.15.1-OVERRUN (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.RedMix: PTX-9.7.15.1-RED-MIX (isa), tiers {stated}, status {active}
  GPUCore.PTXDsmem.PeerGone: PTX-2.2.2-PEER-SMEM (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXDsmem.dsmemSched


/-! ## Which programs trigger `peerSmem` (BUGS.md B119) -/

/-- **No `peerSmem`, by `not_triggers_of_local`.** Three CTAs, each of which accesses only its own
shared memory, around a phase of the cluster barrier. -/
def ownOnly : DsmemProg :=
  ⟨[[.peer 0, .bar .clusterArrive, .bar .clusterWait, .peer 0],
    [.bar .clusterArrive, .peer 1, .bar .clusterWait],
    [.peer 2, .bar .clusterArrive, .bar .clusterWait, .peer 2]], fun _ => 3⟩

/-- `ownOnly` does not trigger `peerSmem`, by `not_triggers_of_local`: no CTA accesses another's
shared memory (its 3 ^ 11 schedules are not enumerated). -/
theorem ownOnly_not_triggers : ¬ ownOnly.Triggers .peerSmem :=
  not_triggers_of_local fun a c h => by
    rcases a with _ | _ | _ | a <;> simp [ownOnly] at h <;> omega

/-- **No `peerSmem`, by `not_triggers_of_local`.** Two CTAs, each of which accesses its own shared
memory, one before and one after its arrival at the cluster barrier. -/
def selfOnly : DsmemProg := ⟨[[.peer 0, .bar .clusterArrive], [.bar .clusterArrive, .peer 1]],
  fun _ => 2⟩

/-- `selfOnly` does not trigger `peerSmem`, by `not_triggers_of_local`. -/
theorem selfOnly_not_triggers : ¬ selfOnly.Triggers .peerSmem :=
  not_triggers_of_local fun a c h => by
    rcases a with _ | _ | a <;> simp [selfOnly] at h <;> omega

/-- `peer_of_triggers` at `early`: CTA 0 accesses the shared memory of CTA 1. -/
theorem early_peer : ∃ a c, DsmemOp.peer c ∈ early.code.getD a [] ∧ c ≠ a :=
  peer_of_triggers early_triggers

/-- `peer_of_triggers` at `exited`: CTA 0 accesses the shared memory of CTA 1. -/
theorem exited_peer : ∃ a c, DsmemOp.peer c ∈ exited.code.getD a [] ∧ c ≠ a :=
  peer_of_triggers exited_triggers

/-- **Triggers, by `triggers_of_peer_first`.** CTA 0 accesses its own shared memory and then that
of CTA 1 before its barrier instructions. -/
def beforeBar : DsmemProg :=
  ⟨[[.peer 0, .peer 1, .bar .clusterArrive, .bar .clusterWait],
    [.bar .clusterArrive, .bar .clusterWait]], fun _ => 2⟩

/-- `beforeBar` triggers `peerSmem`, by `triggers_of_peer_first` with `pre = [.peer 0]`. -/
theorem beforeBar_triggers : beforeBar.Triggers .peerSmem :=
  triggers_of_peer_first (a := 0) (c := 1) (pre := [.peer 0]) (by decide) rfl (by decide)
    (by simp)

/-- **Triggers, by `triggers_of_peer_first`.** Three CTAs around a phase of the cluster barrier;
CTA 2 accesses its own shared memory and then that of CTA 0 before it arrives. -/
def wideEarly : DsmemProg :=
  ⟨[[.bar .clusterArrive, .bar .clusterWait, .peer 1, .bar .clusterArrive],
    [.bar .clusterArrive, .bar .clusterWait, .bar .clusterArrive, .bar .clusterWait],
    [.peer 2, .peer 0, .bar .clusterArrive, .bar .clusterWait]], fun _ => 3⟩

/-- `wideEarly` triggers `peerSmem`, by `triggers_of_peer_first` with `pre = [.peer 2]` (its
3 ^ 12 schedules are not enumerated). -/
theorem wideEarly_triggers : wideEarly.Triggers .peerSmem :=
  triggers_of_peer_first (a := 2) (c := 0) (pre := [.peer 2]) (by decide) rfl (by decide)
    (by simp)

/-- **Triggers, with no barrier instruction.** CTA 0 accesses the shared memory of CTA 2. -/
def peersOnly : DsmemProg := ⟨[[.peer 0, .peer 2], [.peer 1], [.peer 2, .peer 2]], fun _ => 1⟩

/-- `peersOnly` triggers `peerSmem`, by `triggers_iff_peer`. -/
theorem peersOnly_triggers : peersOnly.Triggers .peerSmem :=
  (triggers_iff_peer (by simp [peersOnly])).mpr ⟨0, 2, by decide, by decide⟩

/-- **No `peerSmem`, with no barrier instruction.** Each CTA accesses its own shared memory. -/
def peersOwn : DsmemProg := ⟨[[.peer 0, .peer 0], [.peer 1]], fun _ => 1⟩

/-- `peersOwn` does not trigger `peerSmem`, by `triggers_iff_peer`. -/
theorem peersOwn_not_triggers : ¬ peersOwn.Triggers .peerSmem := fun h => by
  obtain ⟨a, c, hm, hc⟩ := (triggers_iff_peer (by simp [peersOwn])).mp h
  rcases a with _ | _ | a <;> simp [peersOwn] at hm <;> omega

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXDsmem.not_triggers_of_local GPUCore.PTXDsmem.peer_of_triggers
  GPUCore.PTXDsmem.triggers_of_peer_first GPUCore.PTXDsmem.triggers_iff_peer

end GPUCore.Tests.PTXDsmem
