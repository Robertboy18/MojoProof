module

public import GPUCore.PTXClc

/-!
# The cluster launch control faults of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXClc.lean: for each of the
faults `clcRetry` and `clcMulticastExited`, a two-CTA program that triggers it and a two-CTA
program that shows no fault and completes, each decided by `decide`.

* `retry`: one cluster is left to cancel and both CTAs request it; the CTA whose request fails
  observes the failure and requests again. `retryAfterSuccess`, with two clusters left, shows no
  fault: each request succeeds, and the third fails but is not observed.
* `multicastExited`: a `try_cancel` with `.multicast::cluster::all` while the peer CTA may have
  exited; `multicastSynced`, whose peer waits at the cluster barrier until the request has run,
  shows no fault.
* `peerRetry`: CTA 0's multicast request fails, CTA 1 waits for it at the cluster
  barrier, observes the failure in the response delivered to it and requests again, which
  triggers `clcRetry` (at d4f985cb, where the response reached CTA 0 only, the program was
  `FaultFree` and the schedule `[1, 1, 0, 0, 1, 1]` ran without a fault); `peerQuery`, the peer
  observes the failed response and does not request again, shows no fault.
* `#footprint` of `PTXClc.clcSched`, and `#lint_strata` of the three delivery theorems of
  GPUCore/PTXClc.lean, each `@[stratum U]`, of `clcExec` (`@[stratum U]`) and of `Retry`
  (`@[stated_text]`), the parents of the equation lemmas the theorems use.
* Round 98 (BUGS.md B119), the theorems for every program: `retry_of_triggers` at `peerRetry` and
  `noQuery` (three CTAs, ten instructions, no `query_cancel`); `triggers_retry_of_first` at
  `retryWide` (CTA 0, eleven instructions) and `retryLast` (CTA 2, ten instructions);
  `multicastExited_of_triggers` at `multicastExited`, `soloMulticast` (one CTA) and `unicast` (three
  CTAs, eleven instructions, no `.multicast::cluster::all`); and `#lint_strata` of the three and of
  `PTXBar.barExec_error`.
-/

@[expose] public section

namespace GPUCore.Tests.PTXClc

open GPUCore.PTXClc

/-- The instructions that the CTAs of `P` have left after the run of the schedule `s` from `σ`,
and the CTAs blocked at its end, or `none` when a step faults: `some 0` when the run executes every
instruction and leaves no CTA waiting. -/
def left (P : ClcProg) : ClcState → List Nat → Option Nat
  | σ, [] => some ((List.range P.code.length).map fun a =>
      (σ.code a).length + if σ.bar.blocked a then 1 else 0).sum
  | σ, a :: s =>
    match clcStep P σ a with
    | none => left P σ s
    | some (.error _) => none
    | some (.ok σ') => left P σ' s

/-- The program `P` completes: the run of some schedule of `P.size` steps executes every
instruction of every CTA, with no fault on the way, and leaves no CTA waiting. -/
def Completes (P : ClcProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, left P (clcInit P) s = some 0

/-- `Completes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : ClcProg) : Decidable (Completes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-! ## `clcRetry` (PTX-9.7.15.18-RETRY) -/

/-- **Triggers.** One cluster of the grid is not launched. Both CTAs run `try_cancel` and
`query_cancel`, and CTA 0 then runs `try_cancel` again: when CTA 1's request runs first, CTA 0's
fails, CTA 0 observes it, and its second request is after the failure. -/
def retry : ClcProg :=
  ⟨[[.tryCancel false, .query, .tryCancel false], [.tryCancel false, .query]], fun _ => 2, 1⟩

/-- `retry` triggers `clcRetry`. -/
theorem retry_triggers : retry.Triggers .clcRetry := by decide

/-- **No fault.** `retry` with two clusters not launched: both first requests succeed, so neither
CTA observes a failure, and CTA 0's second request, which fails, is not observed. -/
def retryAfterSuccess : ClcProg :=
  ⟨[[.tryCancel false, .query, .tryCancel false], [.tryCancel false, .query]], fun _ => 2, 2⟩

/-- `retryAfterSuccess` shows no fault in any schedule, and some schedule runs every
instruction. -/
theorem retryAfterSuccess_faultFree :
    retryAfterSuccess.FaultFree ∧ Completes retryAfterSuccess := by decide

/-! ## `clcMulticastExited` (PTX-9.7.15.18-MULTICAST-EXITED) -/

/-- **Triggers.** CTA 0 runs `try_cancel` with `.multicast::cluster::all`, and CTA 1 arrives at
the cluster barrier: when CTA 1 runs first, it has exited when the request runs. -/
def multicastExited : ClcProg := ⟨[[.tryCancel true], [.bar .clusterArrive]], fun _ => 2, 1⟩

/-- `multicastExited` triggers `clcMulticastExited`. -/
theorem multicastExited_triggers : multicastExited.Triggers .clcMulticastExited := by decide

/-- **No fault.** CTA 0 runs the request and then arrives at the cluster barrier; CTA 1 arrives
and waits, so it is blocked until CTA 0's arrival, after the request. -/
def multicastSynced : ClcProg :=
  ⟨[[.tryCancel true, .bar .clusterArrive], [.bar .clusterArrive, .bar .clusterWait]],
    fun _ => 2, 1⟩

/-- `multicastSynced` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem multicastSynced_faultFree : multicastSynced.FaultFree ∧ Completes multicastSynced := by
  decide

/-! ## A peer's multicast response -/

/-- **Triggers** (audit 95 F2's program). No cluster of the grid is left to cancel, and the
cluster barrier completes at two arrivals. CTA 0 runs `try_cancel` with
`.multicast::cluster::all` and arrives; CTA 1 arrives, waits, runs `query_cancel` and then
`try_cancel`: its wait ends after CTA 0's request, whose failed response is delivered to it, so
its query observes the failure and its request is a retry. -/
def peerRetry : ClcProg :=
  ⟨[[.tryCancel true, .bar .clusterArrive],
    [.bar .clusterArrive, .bar .clusterWait, .query, .tryCancel false]], fun _ => 2, 0⟩

/-- `peerRetry` triggers `clcRetry`, at the review's schedule `[1, 1, 0, 0, 1, 1]` among
others. -/
theorem peerRetry_triggers :
    peerRetry.Triggers .clcRetry ∧
      peerRetry.run (Sched.start peerRetry) [1, 1, 0, 0, 1, 1] = some .clcRetry := by
  decide

/-- **No fault.** `peerRetry` without CTA 1's second request: the peer observes the failed
multicast response and does not request again. -/
def peerQuery : ClcProg :=
  ⟨[[.tryCancel true, .bar .clusterArrive],
    [.bar .clusterArrive, .bar .clusterWait, .query]], fun _ => 2, 0⟩

/-- `peerQuery` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem peerQuery_faultFree : peerQuery.FaultFree ∧ Completes peerQuery := by decide

/--
info: footprint of GPUCore.PTXClc.clcSched: 6 clauses
  GPUCore.PTXBar.ClusterTwice: PTX-9.7.15.3-ONCE (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.MbarLag: R-MBAR-VALID (isa), tiers {reading}, status {active}
  GPUCore.PTXBar.Overrun: PTX-9.7.15.1-OVERRUN (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.RedMix: PTX-9.7.15.1-RED-MIX (isa), tiers {stated}, status {active}
  GPUCore.PTXClc.MulticastExited: PTX-9.7.15.18-MULTICAST-EXITED (isa), tiers {stated}, status {active}
  GPUCore.PTXClc.Retry: PTX-9.7.15.18-RETRY (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXClc.clcSched

/-- info: lint_strata: 5 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXClc.clcExec_resp GPUCore.PTXClc.clcExec_multicast
  GPUCore.PTXClc.retry_of_multicast GPUCore.PTXClc.clcExec GPUCore.PTXClc.Retry

/-! ## The theorems for every program (BUGS.md B119) -/

/-- `retry_of_triggers` at `peerRetry`: CTA 1 runs `query_cancel` and then `try_cancel`. -/
theorem peerRetry_queryFirst :
    ∃ a l₁ l₂ m, peerRetry.code.getD a [] = l₁ ++ ClcOp.query :: l₂ ∧ ClcOp.tryCancel m ∈ l₂ :=
  retry_of_triggers peerRetry_triggers.1

/-- **No `clcRetry`, by `retry_of_triggers`.** Three CTAs with ten instructions (`3 ^ 10`
schedules, which `decide` does not enumerate here), requests with and without
`.multicast::cluster::all` and cluster barriers, and no `query_cancel`. -/
def noQuery : ClcProg :=
  ⟨[[.tryCancel false, .tryCancel false, .tryCancel true],
    [.tryCancel false, .bar .clusterArrive, .bar .clusterWait, .tryCancel false],
    [.bar .clusterArrive, .tryCancel false, .tryCancel true]], fun _ => 3, 1⟩

/-- `noQuery` does not trigger `clcRetry`: no CTA has a `query_cancel`. -/
theorem noQuery_not_retry : ¬ noQuery.Triggers .clcRetry := by
  intro h
  obtain ⟨a, l₁, l₂, m, h1, -⟩ := retry_of_triggers h
  have hq : ClcOp.query ∈ noQuery.code.getD a [] := by
    rw [h1]
    simp
  rcases a with _ | _ | _ | a <;> simp [noQuery] at hq

/-- **Triggers, by `triggers_retry_of_first`.** No cluster of the grid is left to cancel; CTA 0
requests, queries and requests again, among three CTAs with eleven instructions and cluster
barriers. -/
def retryWide : ClcProg :=
  ⟨[[.tryCancel false, .query, .tryCancel true, .bar .clusterArrive, .bar .clusterWait],
    [.bar .clusterArrive, .tryCancel true, .bar .clusterWait],
    [.query, .bar .clusterArrive, .bar .clusterWait]], fun _ => 3, 0⟩

/-- `retryWide` triggers `clcRetry`, by `triggers_retry_of_first` at CTA 0. -/
theorem retryWide_triggers : retryWide.Triggers .clcRetry :=
  triggers_retry_of_first (a := 0) (by decide) rfl rfl

/-- **Triggers, by `triggers_retry_of_first`.** No cluster of the grid is left to cancel; CTA 2,
the last of three, requests with `.multicast::cluster::all`, queries and requests again; ten
instructions. -/
def retryLast : ClcProg :=
  ⟨[[.tryCancel true, .bar .clusterArrive], [.query, .tryCancel false, .bar .clusterArrive],
    [.tryCancel true, .query, .tryCancel false, .bar .clusterArrive, .query]], fun _ => 3, 0⟩

/-- `retryLast` triggers `clcRetry`, by `triggers_retry_of_first` at CTA 2. -/
theorem retryLast_triggers : retryLast.Triggers .clcRetry :=
  triggers_retry_of_first (a := 2) (by decide) rfl rfl

/-- `multicastExited_of_triggers` at `multicastExited`: CTA 0 runs `try_cancel` with
`.multicast::cluster::all`, and CTA 1 has an instruction. -/
theorem multicastExited_peer :
    ∃ a c, ClcOp.tryCancel true ∈ multicastExited.code.getD a [] ∧ c ≠ a ∧
      c < multicastExited.code.length ∧ multicastExited.code.getD c [] ≠ [] :=
  multicastExited_of_triggers multicastExited_triggers

/-- **No `clcMulticastExited`, by `multicastExited_of_triggers`.** One CTA, which runs `try_cancel`
with `.multicast::cluster::all`, `query_cancel` and the cluster barrier: it has no peer to exit. -/
def soloMulticast : ClcProg :=
  ⟨[[.tryCancel true, .query, .bar .clusterArrive, .bar .clusterWait, .tryCancel true]],
    fun _ => 1, 2⟩

/-- `soloMulticast` does not trigger `clcMulticastExited`: it has one CTA. -/
theorem soloMulticast_not_multicastExited : ¬ soloMulticast.Triggers .clcMulticastExited := by
  intro h
  obtain ⟨a, c, hm, hca, hc, -⟩ := multicastExited_of_triggers h
  change c < 1 at hc
  rcases a with _ | a
  · exact hca (by omega)
  · simp [soloMulticast] at hm

/-- **No `clcMulticastExited`, by `multicastExited_of_triggers`.** `noQuery` without
`.multicast::cluster::all`, and with `query_cancel` instructions: three CTAs, eleven
instructions. -/
def unicast : ClcProg :=
  ⟨[[.tryCancel false, .query, .tryCancel false],
    [.tryCancel false, .bar .clusterArrive, .bar .clusterWait, .query, .tryCancel false],
    [.bar .clusterArrive, .tryCancel false, .query]], fun _ => 3, 1⟩

/-- `unicast` does not trigger `clcMulticastExited`: no request has
`.multicast::cluster::all`. -/
theorem unicast_not_multicastExited : ¬ unicast.Triggers .clcMulticastExited := by
  intro h
  obtain ⟨a, c, hm, -⟩ := multicastExited_of_triggers h
  rcases a with _ | _ | _ | a <;> simp [unicast] at hm

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXClc.retry_of_triggers GPUCore.PTXClc.triggers_retry_of_first
  GPUCore.PTXClc.multicastExited_of_triggers GPUCore.PTXBar.barExec_error

end GPUCore.Tests.PTXClc
