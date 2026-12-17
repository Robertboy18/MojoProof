module

public import GPUCore.Lint
public import GPUCore.PTXBar

/-!
# The cluster launch control faults of PTX ISA 9.5

LANES.md A8 (BUGS.md B119): the stated rules of PTX ISA 9.5 §9.7.15.18 on
`clusterlaunchcontrol.try_cancel`, PTX-9.7.15.18-RETRY and PTX-9.7.15.18-MULTICAST-EXITED, as the
faults `clcRetry` and `clcMulticastExited` of GPUCore/Fault.lean, over programs of the CTAs of one
cluster, with the cluster barrier of GPUCore/PTXBar.lean to order them.

* `PTXClc.ClcOp`: a barrier instruction of GPUCore/PTXBar.lean, `clusterlaunchcontrol.try_cancel`
  (with or without `.multicast::cluster::all`) and `clusterlaunchcontrol.query_cancel`.
  `PTXClc.ClcProg`: the instructions of each CTA and, as its parameter (`PTXClc.ClcPar`), the
  arrivals that complete a phase of each barrier object and the clusters of the grid that are not
  launched.
* `PTXClc.ClcState` and `PTXClc.clcStep`: a run, one instruction at a time; a barrier
  instruction runs as `PTXBar.barExec`, and blocks its CTA as it does there. `PTXClc.deliver`:
  the response of a `try_cancel` is delivered to the issuing CTA and, with
  `.multicast::cluster::all`, to every CTA of the cluster.
* The clauses `PTXClc.Retry` (PTX-9.7.15.18-RETRY, the fault `clcRetry`) and
  `PTXClc.MulticastExited` (PTX-9.7.15.18-MULTICAST-EXITED, `clcMulticastExited`).
* `PTXClc.clcSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs; a
  program's `AgentProg.Triggers` and `AgentProg.FaultFree` are as in GPUCore/PTXBar.lean, decided
  by `decide`.

Theorems, for every program, state and CTA:

* `PTXClc.clcExec_resp`: after a `try_cancel` of the CTA `a`, the response of each CTA `c` is the
  request's (whether a cluster was left to cancel) when `c = a` or, with
  `.multicast::cluster::all`, when `c` is one of the `n` CTAs of the program, and `c`'s last one
  otherwise; `PTXClc.clcExec_multicast`: after a multicast request every CTA's response is the
  request's.
* `PTXClc.retry_of_multicast`: after a multicast `try_cancel` that fails (no cluster left to
  cancel), any CTA of the program that runs `query_cancel` and then `try_cancel` faults with
  `clcRetry`.

Theorems, for every program (BUGS.md B119), through `AgentProg.not_triggers_of_inv`:

* `PTXClc.retry_of_triggers`: a program triggers `clcRetry` only when some CTA has a
  `query_cancel` followed by a `try_cancel` among its instructions.
* `PTXClc.triggers_retry_of_first`: a program with no cluster left to cancel, where some CTA's
  instructions start with a `try_cancel`, a `query_cancel` and a `try_cancel`, triggers
  `clcRetry`.
* `PTXClc.multicastExited_of_triggers`: a program triggers `clcMulticastExited` only when some CTA
  has a `try_cancel` with `.multicast::cluster::all` and another CTA has an instruction.
* The converses do not hold (the response observed, and whether the other CTA has exited, depend
  on the schedule, the clusters left to cancel and the barrier instructions).

Readings and departures, each printed on its declaration:

* The agents of a program are the CTAs of one cluster, each one thread.
* A `try_cancel` succeeds when a cluster of the grid is not launched, and cancels it.
* Delivery: the response is delivered when the `try_cancel` runs (the asynchronous
  write and the mbarrier complete-tx that signals it are read as immediate), to the issuing CTA
  and, with `.multicast::cluster::all`, to each CTA of the cluster, the issuing one included.
  Each CTA has one response location (every request names the same `addr`), so a delivered
  response replaces the CTA's last one, whichever CTA's request it is. A request without the
  qualifier is delivered to the issuing CTA only.
* `query_cancel` is the CTA's observation of the completion of its last delivered response, its
  own request's or a peer's multicast one; a CTA has observed a failed `try_cancel` once a query
  of a failed response ran. RETRY's sentence ("If the executing CTA has already observed the
  completion of a clusterlaunchcontrol.try_cancel instruction as failed") does not restrict the
  instruction to the CTA's own, so it is read for both. The mbarrier that signals a response's
  completion is not transcribed.
* A CTA has exited once it has run all its instructions and waits at no barrier.
* Not transcribed: the response's encoding, the first CTA id of the canceled cluster, and the
  memory model of the response's writes.
-/

@[expose] public section

namespace GPUCore.PTXClc

open GPUCore.PTXBar (upd)

/-- An instruction of a CTA. -/
inductive ClcOp where
  /-- A barrier instruction of GPUCore/PTXBar.lean. -/
  | bar (op : PTXBar.BarOp)
  /-- `clusterlaunchcontrol.try_cancel`, with `.multicast::cluster::all` when `multicast`. -/
  | tryCancel (multicast : Bool)
  /-- `clusterlaunchcontrol.query_cancel` on the CTA's last response: it observes whether the
  request succeeded. -/
  | query
  deriving DecidableEq, Repr

/-- The parameter of a program of the CTAs of a cluster: the number of arrivals that completes a
phase of each barrier object, and the clusters of the grid that are not launched, which a
`try_cancel` can cancel. -/
structure ClcPar where
  /-- The arrivals that complete a phase of each barrier object. -/
  need : PTXBar.Obj → Nat
  /-- The clusters of the grid that are not launched. -/
  unlaunched : Nat

/-- A program of the CTAs of a cluster: the instructions of each CTA, in program order, and its
parameter `par` (`ClcPar`). -/
abbrev ClcProg := AgentProg ClcOp ClcPar

/-- The state of a run. -/
structure ClcState where
  /-- The state of the barrier objects (GPUCore/PTXBar.lean); its instructions are not read. -/
  bar : PTXBar.BarState
  /-- The instructions each CTA has left. -/
  code : Nat → List ClcOp
  /-- Whether each CTA has run an instruction. -/
  started : Nat → Bool
  /-- The clusters of the grid that are not launched and not canceled. -/
  unlaunched : Nat
  /-- The response of each CTA's last `try_cancel`, if any: `true` when it canceled a cluster. -/
  resp : Nat → Option Bool
  /-- Whether each CTA has observed a `try_cancel` that failed. -/
  failed : Nat → Bool

/-- The initial state of the program `P`: each CTA at the start of its instructions, none started,
and no response. -/
def clcInit (P : ClcProg) : ClcState where
  bar := PTXBar.barInit ⟨[], P.par.need⟩
  code := fun a => P.code.getD a []
  started := fun _ => false
  unlaunched := P.par.unlaunched
  resp := fun _ => none
  failed := fun _ => false

/-- **clcRetry**, PTX ISA 9.5 §9.7.15.18: "If the executing CTA has already observed the
completion of a clusterlaunchcontrol.try_cancel instruction as failed, then the behavior of issuing
a subsequent clusterlaunchcontrol.try_cancel instruction is undefined." The CTA `a` issues a
`try_cancel` after it observed one that failed (`ClcState.failed`, set by `query_cancel`): its
own request's response, or a peer's `.multicast::cluster::all` response delivered to it
(`deliver`). `@[stated_text]`, since it is a stated clause: `#lint_release` waives its equation
lemma `Retry.eq_1`, which `retry_of_multicast` uses, only because the rules run on `Retry` itself. -/
@[clause Registry.ptx_clc_retry, stated_text]
def Retry (σ : ClcState) (a : Nat) : Prop := σ.failed a = true

/-- `Retry` is decidable: it is an equality of Booleans. -/
instance (σ : ClcState) (a : Nat) : Decidable (Retry σ a) := instDecidableEqBool _ _

/-- **clcMulticastExited**, PTX ISA 9.5 §9.7.15.18: "The behavior of instruction with
.multicast::cluster::all qualifier is undefined if any CTA in the cluster is exited." The CTA
`a` issues a `try_cancel` with `.multicast::cluster::all` while another of the `n` CTAs of the
cluster has run all its instructions and waits at no barrier; `a` itself runs the instruction, so
it has not exited. -/
@[clause Registry.ptx_clc_multicast_exited]
def MulticastExited (n : Nat) (σ : ClcState) (a : Nat) : Prop :=
  ((List.range n).any fun c =>
    c != a && σ.started c && (σ.code c).isEmpty && !σ.bar.blocked c) = true

/-- `MulticastExited` is decidable: it is an equality of Booleans. -/
instance (n : Nat) (σ : ClcState) (a : Nat) : Decidable (MulticastExited n σ a) :=
  instDecidableEqBool _ _

/-- The responses of the CTAs after the CTA `a` of a cluster of `n` CTAs receives the response
`r` of its `try_cancel`: `a`'s and, with `.multicast::cluster::all` (`multicast`), each of the
`n` CTAs', the others' unchanged. PTX ISA 9.5 §9.7.15.18: "The .multicast::cluster::all
qualifier indicates that the response is asynchronously written using weak async-proxy writes to
the corresponding local shared memory addr of each CTA in the requesting cluster. The completion
of the writes to addr of a particular CTA is signaled via a complete-tx operation to the mbarrier
object on the shared memory of that CTA." -/
def deliver (n : Nat) (resp : Nat → Option Bool) (a : Nat) (multicast : Bool) (r : Bool) :
    Nat → Option Bool :=
  fun c => if c = a ∨ multicast ∧ c < n then some r else resp c

/-- The CTA `a` of `P` runs the instruction `op` at `σ`: a barrier instruction as `PTXBar.barExec`
runs it; a `try_cancel` faults with `Retry`, else, with `.multicast::cluster::all`, with
`MulticastExited`, and otherwise cancels a cluster that is not launched, if there is one, and
delivers its response (`deliver`: to `a`, and with the qualifier to each of the `n` CTAs of `P`);
a `query_cancel` observes the CTA's last delivered response. `@[stratum U]`: `#lint_release`
waives its equation lemmas `clcExec.eq_1` to `clcExec.eq_3`, which `clcExec_resp`,
`clcExec_multicast` and `retry_of_multicast` use, only because the rules run on `clcExec` itself. -/
@[stratum U]
def clcExec (P : ClcProg) (σ : ClcState) (a : Nat) : ClcOp → Except Fault ClcState
  | .bar op => (PTXBar.barExec ⟨[], P.par.need⟩ σ.bar a op).map fun bar => { σ with bar := bar }
  | .tryCancel multicast =>
    if Retry σ a then .error .clcRetry
    else if multicast && decide (MulticastExited P.code.length σ a) then
      .error .clcMulticastExited
    else
      let ok := decide (0 < σ.unlaunched)
      .ok { σ with unlaunched := σ.unlaunched - 1,
                   resp := deliver P.code.length σ.resp a multicast ok }
  | .query => .ok { σ with failed := upd σ.failed a (σ.failed a || σ.resp a == some false) }

/-- **Delivery**, for every program `P`, state `σ`, CTA `a` and qualifier `m`: after the CTA
`a`'s `try_cancel` runs, the response of each CTA `c` is the request's (`0 < unlaunched`) when
`c = a` or, with `.multicast::cluster::all`, when `c` is one of the `n` CTAs of `P`, and `c`'s
last one otherwise. `@[stratum U]`: its footprint holds only the fault clauses of `PTXBar` and
this module. -/
@[stratum U]
theorem clcExec_resp {P : ClcProg} {σ σ' : ClcState} {a : Nat} {m : Bool}
    (h : clcExec P σ a (.tryCancel m) = .ok σ') (c : Nat) :
    σ'.resp c = if c = a ∨ m ∧ c < P.code.length then some (decide (0 < σ.unlaunched))
      else σ.resp c := by
  simp only [clcExec] at h
  split at h
  · cases h
  · split at h
    · cases h
    · injection h with h
      subst h
      rfl

/-- **A multicast response reaches every CTA**, for every program `P`, state `σ` and CTA `a`:
after `a`'s `try_cancel` with `.multicast::cluster::all` runs, each of the `n` CTAs of `P` has the
request's response. `@[stratum U]`. -/
@[stratum U]
theorem clcExec_multicast {P : ClcProg} {σ σ' : ClcState} {a : Nat}
    (h : clcExec P σ a (.tryCancel true) = .ok σ') {c : Nat} (hc : c < P.code.length) :
    σ'.resp c = some (decide (0 < σ.unlaunched)) := by
  simp [clcExec_resp h, hc]

/-- **A peer that observes a failed multicast response cannot request again**, for every program
`P`, state `σ`, CTAs `a` and `c` of `P` and qualifier `m`: when `a`'s `try_cancel` with
`.multicast::cluster::all` runs with no cluster left to cancel, and then `c` runs `query_cancel`,
`c`'s next `try_cancel` faults with `clcRetry`. `@[stratum U]`. -/
@[stratum U]
theorem retry_of_multicast {P : ClcProg} {σ σ' σ'' : ClcState} {a c : Nat} (m : Bool)
    (h : clcExec P σ a (.tryCancel true) = .ok σ') (h0 : σ.unlaunched = 0)
    (hc : c < P.code.length) (hq : clcExec P σ' c .query = .ok σ'') :
    clcExec P σ'' c (.tryCancel m) = .error .clcRetry := by
  have hr := clcExec_multicast h hc
  simp only [clcExec] at hq
  cases hq
  simp [clcExec, Retry, upd, hr, h0]

/-- One step of the CTA `a` of `P` at `σ`: `none` when `a` has no instruction left or is blocked
at a barrier (the step is skipped); otherwise `a` has started and its next instruction runs
(`clcExec`). -/
def clcStep (P : ClcProg) (σ : ClcState) (a : Nat) : Option (Except Fault ClcState) :=
  match σ.code a with
  | [] => none
  | op :: rest =>
    if σ.bar.blocked a then none
    else some (clcExec P { σ with code := upd σ.code a rest, started := upd σ.started a true } a op)

/-- The schedule machine of the programs of the CTAs of a cluster (`Sched` of GPUCore/Fault.lean):
the initial state `clcInit`, the step `clcStep`, and no check at the end of a schedule. A program's
`AgentProg.Triggers` and `AgentProg.FaultFree` are those of this machine. -/
instance clcSched : Sched ClcOp ClcPar ClcState where
  start := clcInit
  next := clcStep

/-! ## Which programs trigger `clcRetry` and `clcMulticastExited` (BUGS.md B119)

The proofs of this section unfold `clcStep` by `change` and `unfold`, and `MulticastExited` by
`change`, not by `simp`, so that no equation lemma of a definition that reaches a clause is
generated (`#lint_release` would find it unclassified); `clcExec` is `@[stratum U]`, so its
equation lemmas are waived, and the faults of a barrier instruction are those of
`PTXBar.barExec_error`. -/

/-- A step of the CTA `a` of `P` at `σ` that runs: `a`'s instructions left are `op :: rest`, and
`op` runs (`clcExec`) after they become `rest` and `a` has started. -/
private theorem clcStep_some {P : ClcProg} {σ : ClcState} {a : Nat}
    {r : Except Fault ClcState} (h : Sched.next P σ a = some r) :
    ∃ op rest, σ.code a = op :: rest ∧
      clcExec P { σ with code := upd σ.code a rest, started := upd σ.started a true } a op = r := by
  change clcStep P σ a = _ at h
  unfold clcStep at h
  split at h
  · cases h
  · rename_i op rest hc
    split at h
    · cases h
    · exact ⟨op, rest, hc, Option.some.inj h⟩

/-- An instruction of the CTA `a` that runs with no fault at `τ` leaves the instructions left and
the started CTAs as they were, and a CTA `c` has observed a failed `try_cancel` after it only if
it had at `τ`, or `c = a` and the instruction is `query_cancel`. -/
private theorem clcExec_ok {P : ClcProg} {τ σ' : ClcState} {a : Nat} {op : ClcOp}
    (h : clcExec P τ a op = .ok σ') : σ'.code = τ.code ∧ σ'.started = τ.started ∧
      ∀ c, σ'.failed c = true → τ.failed c = true ∨ c = a ∧ op = .query := by
  cases op with
  | bar o =>
    simp only [clcExec] at h
    cases hx : PTXBar.barExec ⟨[], P.par.need⟩ τ.bar a o with
    | error e => rw [hx] at h; cases h
    | ok b => rw [hx] at h; cases h; exact ⟨rfl, rfl, fun _ hc => .inl hc⟩
  | tryCancel m =>
    simp only [clcExec] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        exact ⟨rfl, rfl, fun _ hc => .inl hc⟩
  | query =>
    simp only [clcExec] at h
    cases h
    refine ⟨rfl, rfl, fun c hc => ?_⟩
    by_cases hca : c = a
    · exact .inr ⟨hca, rfl⟩
    · left
      simpa [upd, hca] using hc

/-- An instruction of the CTA `a` that faults at `τ` with `clcRetry` is a `try_cancel` run after
`a` observed a failed one (`τ.failed a`); one that faults with `clcMulticastExited` is a
`try_cancel` with `.multicast::cluster::all` run while `MulticastExited` holds. -/
private theorem clcExec_error {P : ClcProg} {τ : ClcState} {a : Nat} {op : ClcOp} {f : Fault}
    (h : clcExec P τ a op = .error f) :
    (f = .clcRetry → (∃ m, op = .tryCancel m) ∧ τ.failed a = true) ∧
    (f = .clcMulticastExited → op = .tryCancel true ∧ MulticastExited P.code.length τ a) := by
  cases op with
  | bar o =>
    simp only [clcExec] at h
    cases hx : PTXBar.barExec ⟨[], P.par.need⟩ τ.bar a o with
    | error e =>
      rw [hx] at h
      cases h
      rcases PTXBar.barExec_error hx with ⟨m, rfl⟩ | rfl <;> exact ⟨nofun, nofun⟩
    | ok b => rw [hx] at h; cases h
  | tryCancel m =>
    simp only [clcExec] at h
    split at h
    · rename_i hr
      cases h
      exact ⟨fun _ => ⟨⟨m, rfl⟩, hr⟩, nofun⟩
    · split at h
      · rename_i hm
        cases h
        refine ⟨nofun, fun _ => ?_⟩
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hm
        obtain ⟨rfl, hm⟩ := hm
        exact ⟨rfl, hm⟩
      · cases h
  | query =>
    simp only [clcExec] at h
    cases h

/-- What every state `σ` of a run of `P` keeps of `P`: each CTA's instructions left are the end
of its instructions in `P`; a CTA has started only if it has an instruction in `P`; and a CTA has
observed a failed `try_cancel` only after it ran a `query_cancel`, its instructions in `P` being
those before the `query_cancel`, the `query_cancel`, those it ran since and those left. -/
private structure ClcInv (P : ClcProg) (σ : ClcState) : Prop where
  /-- Each CTA's instructions left are the end of its instructions in `P`. -/
  code : ∀ a, ∃ l, P.code.getD a [] = l ++ σ.code a
  /-- A CTA has started only if it has an instruction in `P`. -/
  started : ∀ c, σ.started c = true → P.code.getD c [] ≠ []
  /-- A CTA has observed a failed `try_cancel` only after a `query_cancel` of its instructions. -/
  failed : ∀ a, σ.failed a = true →
    ∃ l₁ l₂, P.code.getD a [] = l₁ ++ ClcOp.query :: (l₂ ++ σ.code a)

/-- `ClcInv` holds at the initial state. -/
private theorem inv_init (P : ClcProg) : ClcInv P (clcInit P) :=
  ⟨fun _ => ⟨[], rfl⟩, nofun, nofun⟩

/-- `ClcInv` is kept by every step that runs with no fault. -/
private theorem inv_step {P : ClcProg} {σ σ' : ClcState} {a : Nat} (hI : ClcInv P σ)
    (e : Sched.next P σ a = some (.ok σ')) : ClcInv P σ' := by
  obtain ⟨op, rest, hσ, hx⟩ := clcStep_some e
  obtain ⟨h1, h2, h3⟩ := clcExec_ok hx
  obtain ⟨l, hl⟩ := hI.code a
  rw [hσ] at hl
  refine ⟨fun b => ?_, fun c hc => ?_, fun b hb => ?_⟩
  · rw [h1]
    by_cases hba : b = a
    · rw [hba]
      refine ⟨l ++ [op], ?_⟩
      rw [hl]
      simp [upd]
    · obtain ⟨l', h'⟩ := hI.code b
      refine ⟨l', ?_⟩
      rw [h']
      simp [upd, hba]
  · rw [h2] at hc
    by_cases hca : c = a
    · rw [hca, hl]
      simp
    · exact hI.started c (by simpa [upd, hca] using hc)
  · rcases h3 b hb with hf | ⟨hba, hop⟩
    · have hf' : σ.failed b = true := hf
      obtain ⟨l₁, l₂, h'⟩ := hI.failed b hf'
      rw [h1]
      by_cases hba : b = a
      · rw [hba] at h' ⊢
        rw [hσ] at h'
        refine ⟨l₁, l₂ ++ [op], ?_⟩
        rw [h']
        simp [upd]
      · refine ⟨l₁, l₂, ?_⟩
        rw [h']
        simp [upd, hba]
    · rw [h1, hba]
      rw [hop] at hl
      refine ⟨l, [], ?_⟩
      rw [hl]
      simp [upd]

/-- **`clcRetry` needs a `query_cancel` before a `try_cancel`**, for every program `P` of the CTAs
of a cluster: when `P` triggers `clcRetry`, the instructions of some CTA `a` of `P` are
`l₁ ++ query_cancel :: l₂` where `l₂` has a `try_cancel`, so that a `try_cancel` follows a
`query_cancel` in `a`'s program order. The converse does not hold: the query must observe a
failed response, which depends on the clusters left to cancel and on the order of the requests. -/
@[stratum U]
theorem retry_of_triggers {P : ClcProg} (h : P.Triggers .clcRetry) :
    ∃ a l₁ l₂ m, P.code.getD a [] = l₁ ++ ClcOp.query :: l₂ ∧ ClcOp.tryCancel m ∈ l₂ := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (ClcInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e)
      (fun _ _ e => nomatch e) h
  intro σ a hI e
  obtain ⟨op, rest, hσ, hx⟩ := clcStep_some e
  obtain ⟨⟨m, rfl⟩, hf⟩ := (clcExec_error hx).1 rfl
  obtain ⟨l₁, l₂, h'⟩ := hI.failed a hf
  rw [hσ] at h'
  exact hn ⟨a, l₁, l₂ ++ ClcOp.tryCancel m :: rest, m, h', by simp⟩

/-- **`clcMulticastExited` needs a multicast `try_cancel` and a second CTA**, for every program
`P` of the CTAs of a cluster: when `P` triggers `clcMulticastExited`, some CTA `a` of
`P` has a `try_cancel` with `.multicast::cluster::all` among its instructions, and another CTA
`c ≠ a` of `P` has an instruction. The converse does not hold: `c` must have run all its
instructions, waiting at no barrier, when `a`'s request runs, which the barrier instructions of
the program can prevent. -/
@[stratum U]
theorem multicastExited_of_triggers {P : ClcProg} (h : P.Triggers .clcMulticastExited) :
    ∃ a c, ClcOp.tryCancel true ∈ P.code.getD a [] ∧ c ≠ a ∧ c < P.code.length ∧
      P.code.getD c [] ≠ [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (ClcInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e)
      (fun _ _ e => nomatch e) h
  intro σ a hI e
  obtain ⟨op, rest, hσ, hx⟩ := clcStep_some e
  obtain ⟨rfl, hm⟩ := (clcExec_error hx).2 rfl
  have hm' : ((List.range P.code.length).any fun c => c != a && upd σ.started a true c &&
      (upd σ.code a rest c).isEmpty && !σ.bar.blocked c) = true := hm
  obtain ⟨c, hc, hc'⟩ := List.any_eq_true.mp hm'
  simp only [Bool.and_eq_true, bne_iff_ne, ne_eq] at hc'
  obtain ⟨⟨⟨hca, hs⟩, -⟩, -⟩ := hc'
  obtain ⟨l, hl⟩ := hI.code a
  rw [hσ] at hl
  refine hn ⟨a, c, ?_, hca, List.mem_range.mp hc, hI.started c ?_⟩
  · rw [hl]
    simp
  · simpa [upd, hca] using hs

/-- The step of a CTA `a` that is not blocked and whose instructions left are `op :: rest`: `op`
runs (`clcExec`) after `a`'s instructions left become `rest` and `a` has started. -/
private theorem clcStep_cons {P : ClcProg} {σ : ClcState} {a : Nat} {op : ClcOp}
    {rest : List ClcOp} (hσ : σ.code a = op :: rest) (hb : σ.bar.blocked a = false) :
    Sched.next P σ a =
      some (clcExec P { σ with code := upd σ.code a rest, started := upd σ.started a true }
        a op) := by
  change clcStep P σ a = _
  unfold clcStep
  rw [hσ]
  simp only [hb, Bool.false_eq_true, ↓reduceIte]

/-- A run from `σ` along `a :: s` whose first step runs with no fault, to `σ'`, is the run from
`σ'` along `s`. -/
private theorem run_cons_ok {P : ClcProg} {σ σ' : ClcState} {a : Nat} {s : List Nat}
    (h : Sched.next P σ a = some (.ok σ')) : P.run σ (a :: s) = P.run σ' s := by
  rw [AgentProg.run, h]

/-- A `try_cancel` of the CTA `a` while no other CTA has started is not `MulticastExited`. -/
private theorem not_multicastExited {n : Nat} {σ : ClcState} {a : Nat}
    (hs : ∀ c, c ≠ a → σ.started c = false) : ¬ MulticastExited n σ a := by
  intro hm
  have hm' : ((List.range n).any fun c =>
      c != a && σ.started c && (σ.code c).isEmpty && !σ.bar.blocked c) = true := hm
  obtain ⟨c, -, hc⟩ := List.any_eq_true.mp hm'
  simp only [Bool.and_eq_true, bne_iff_ne, ne_eq] at hc
  obtain ⟨⟨⟨hca, hsc⟩, -⟩, -⟩ := hc
  rw [hs c hca] at hsc
  cases hsc

/-- **A request, a query and a request again, with no cluster left, trigger `clcRetry`**, for
every program `P` of the CTAs of a cluster: when no cluster of the grid is left to
cancel and the instructions of some CTA `a` of `P` start with a `try_cancel`, a `query_cancel` and
a `try_cancel` (each with or without `.multicast::cluster::all`), `P` triggers `clcRetry`, in the
schedule that runs `a` alone: the first request fails, the query observes it, and the second
request is a retry. -/
@[stratum U]
theorem triggers_retry_of_first {P : ClcProg} {a : Nat} {m m' : Bool} {rest : List ClcOp}
    (ha : a < P.code.length) (h0 : P.par.unlaunched = 0)
    (hcode : P.code.getD a [] = .tryCancel m :: .query :: .tryCancel m' :: rest) :
    P.Triggers .clcRetry := by
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha]
    exact List.getElem_mem ha
  have hl := AgentProg.length_le_size hmem
  rw [hcode] at hl
  simp only [List.length_cons] at hl
  obtain ⟨k, hk⟩ : ∃ k, P.size = k + 1 + 1 + 1 := ⟨P.size - 3, by omega⟩
  refine ⟨List.replicate P.size a, mem_schedules.mpr ⟨List.length_replicate, fun b hb => ?_⟩, ?_⟩
  · rw [List.eq_of_mem_replicate hb]
    exact ha
  · show P.run (clcInit P) (List.replicate P.size a) = some .clcRetry
    let τ₁ : ClcState := { clcInit P with
      code := upd (clcInit P).code a (.query :: .tryCancel m' :: rest),
      started := upd (clcInit P).started a true }
    let σ₁ : ClcState := { τ₁ with
      unlaunched := τ₁.unlaunched - 1,
      resp := deliver P.code.length τ₁.resp a m (decide (0 < τ₁.unlaunched)) }
    have e₁ : Sched.next P (clcInit P) a = some (.ok σ₁) := by
      have hne : ¬ MulticastExited P.code.length τ₁ a := not_multicastExited fun c hc => by
        show upd (fun _ : Nat => false) a true c = false
        simp [upd, hc]
      rw [clcStep_cons (σ := clcInit P) hcode rfl]
      simp only [clcExec]
      split
      · rename_i hr
        exact absurd hr Bool.false_ne_true
      · split
        · rename_i hm
          simp only [Bool.and_eq_true, decide_eq_true_eq] at hm
          exact absurd hm.2 hne
        · rfl
    have c₁ : σ₁.code a = .query :: .tryCancel m' :: rest := by
      show upd (clcInit P).code a (.query :: .tryCancel m' :: rest) a = _
      simp [upd]
    let τ₂ : ClcState := { σ₁ with
      code := upd σ₁.code a (.tryCancel m' :: rest),
      started := upd σ₁.started a true }
    let σ₂ : ClcState :=
      { τ₂ with failed := upd τ₂.failed a (τ₂.failed a || τ₂.resp a == some false) }
    have e₂ : Sched.next P σ₁ a = some (.ok σ₂) := by
      rw [clcStep_cons c₁ rfl]
      rfl
    have c₂ : σ₂.code a = .tryCancel m' :: rest := by
      show upd σ₁.code a (.tryCancel m' :: rest) a = _
      simp [upd]
    have e₃ : Sched.next P σ₂ a = some (.error .clcRetry) := by
      rw [clcStep_cons c₂ rfl]
      simp only [clcExec]
      split
      · rfl
      · rename_i hr
        exfalso
        apply hr
        show upd (fun _ : Nat => false) a
          (false || deliver P.code.length (fun _ => none) a m (decide (0 < P.par.unlaunched)) a ==
            some false) a = true
        simp [upd, deliver, h0]
    rw [hk, List.replicate_succ, List.replicate_succ, List.replicate_succ, run_cons_ok e₁,
      run_cons_ok e₂, AgentProg.run, e₃]

end GPUCore.PTXClc
