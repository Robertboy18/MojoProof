module

public import GPUCore.Fault
public import GPUCore.Lint
public import GPUCore.Registry.NVIDIA
public import GPUCore.Registry.Readings

/-!
# The fabric fault of PTX ISA 9.5

LANES.md A8 (BUGS.md B119): the stated rule of PTX ISA 9.5 §9.7.11.5 on submitting fabric
operations, PTX-9.7.11.5-FABRIC-EXIT, as the fault `fabricAfterExit` of GPUCore/Fault.lean, over
programs of the fabric instructions of threads.

* `PTXFabric.FabricOp`: a fabric operation (the asynchronous fabric instructions of §9.7.11.5),
  fetching (`fabric.try_get`, `fabric.try_pullred`) or not, `fabric.submit`, which submits the
  fabric operations the thread issued before it, and `fabric.submit.op_restrict::fetching`, which
  submits only the fetching ones (§9.7.11.5.5). `PTXFabric.FabricProg`: the
  instructions of each thread.
* `PTXFabric.unsubmitted` and the clause `PTXFabric.Unsubmitted` (PTX-9.7.11.5-FABRIC-EXIT), the
  fault `fabricAfterExit`.
* `PTXFabric.fabricSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs,
  whose step `PTXFabric.fabricStep` runs the next instruction of a thread and, at its last one,
  checks `Unsubmitted`; a program's `AgentProg.Triggers` and `AgentProg.FaultFree` are whether the
  run of some schedule shows the fault, decided by `decide`: some schedule meets it exactly when
  some thread shows it.
* `PTXFabric.triggers_iff_unsubmitted` and `PTXFabric.faultFree_iff_submitted`: for
  every program, `fabricSched`'s `Triggers` and `FaultFree` are the direct check of the module
  before the schedule machine (68b0f7e6), some thread with `Unsubmitted` and none.

Readings and departures, each printed on its declaration:

* A thread exits after its last instruction, and the grid exits after all its threads, so a
  thread submits a fabric operation before grid exit exactly when a `fabric.submit` of the thread
  follows it, or, for a fetching one, a `fabric.submit.op_restrict::fetching`; the threads do not
  interact, so the interleaving does not matter.
* Not transcribed by `fabricSched`: submit groups and the mbarrier, which `groupSched` checks
 ; by both machines: the operands of the operations, their completion mechanisms and
  their memory model.

Fabric submit groups (BUGS.md B119), PTX ISA 9.5 §9.7.11.5.5-6, a second schedule
machine of this module, which leaves `fabricSched` and its programs unchanged:

* `PTXFabric.GroupOp`: a fabric operation, `fabric.submit`, `fabric.submit.commit_group`,
  `fabric.wait.sync_restrict::read N` and the thread's arrive at the mbarrier that tracks its
  fabric operations; `PTXFabric.GroupProg`, the instructions of each thread.
* `PTXFabric.groupSched`, whose step `PTXFabric.groupStep` checks at an arrive the clauses
  `ArriveUnsubmitted` (PTX-9.7.11.5.5-SUBMIT-PHASE with the reading R-FABRIC-ARRIVE, the fault
  `fabricArriveUnsubmitted`) and `Pending` (PTX-9.7.11.5.5-GROUP-WAIT with R-FABRIC-PENDING, the
  fault `fabricArrivePending`), and at a thread's last instruction `Unsubmitted` of the thread's
  instructions as `FabricOp`s (`GroupOp.toFabric`, the fault `fabricAfterExit`).
* `PTXFabric.triggers_iff_thread` and `PTXFabric.faultFree_iff_thread`: for every
  program, some schedule of `groupSched` meets a fault exactly when some thread run alone from the
  start meets it (`threadFault`), and every schedule shows no fault exactly when no thread does.

Readings of the group machine, printed on their declarations and entries: the thread's arrive is
the phase advance of :17804-17806 (R-FABRIC-ARRIVE); `fabric.submit.commit_group` submits what the
thread issued before it and had not submitted, which are the operations of its group, and an
operation that a plain `fabric.submit` submitted is in no group (R-FABRIC-GROUP); at the
thread's arrive every fabric operation it issued must be in a group that it committed and that a
`fabric.wait.sync_restrict::read` completed, so a pending group or an operation in no group shows
`fabricArrivePending` (R-FABRIC-PENDING, round 98, audit 97 F1: the reading of round 97, under
which a thread that committed no group need not wait, is not kept); a group is pending from its
commit until a later `fabric.wait.sync_restrict::read N` after which N or fewer newer groups are
committed, and a wait never blocks for ever (R-FABRIC-PENDING). Not transcribed:
`.op_restrict::fetching` (checked only by `fabricSched`), the deprecated
`fabric.wait.sync_restrict::reads` (which has no effect), several mbarriers, other threads'
arrivals, the transaction count and the overwriting of shared memory that a wait permits.
-/

@[expose] public section

namespace GPUCore.PTXFabric

/-- An instruction of a thread. -/
inductive FabricOp where
  /-- A fabric operation other than `fabric.try_get` and `fabric.try_pullred`: `fabric.try_put`
  or another asynchronous fabric instruction of PTX ISA 9.5 §9.7.11.5, which the thread issues. -/
  | fabric
  /-- `fabric.submit`, without `.op_restrict::fetching`: it submits every fabric operation the
  thread issued before it. -/
  | submit
  /-- A fetching fabric operation, `fabric.try_get` or `fabric.try_pullred`, which the
  thread issues. -/
  | fetch
  /-- `fabric.submit.op_restrict::fetching`, PTX ISA 9.5 §9.7.11.5.5: "If
  .op_restrict::fetching is specified, then only prior fabric.try_get and fabric.try_pullred
  operations issued by the current thread are submitted." It submits every `fetch` the thread
  issued before it, and no `fabric`. -/
  | submitFetching
  deriving DecidableEq, Repr

/-- A program of the fabric instructions of threads: the instructions of each thread, in program
order, and no parameter. -/
abbrev FabricProg := AgentProg FabricOp Unit

/-- Whether the thread that runs the instructions `t`, from no fabric operation outstanding, ends
with a fabric operation it issued and did not submit: the instructions of `t` after its last
`fabric.submit` (all of `t` when there is none) hold a `fabric`, or the instructions of `t` after
its last `fabric.submit` or `fabric.submit.op_restrict::fetching` hold a `fetch`. -/
def unsubmitted (t : List FabricOp) : Bool :=
  (t.reverse.takeWhile (· != .submit)).contains .fabric ||
    (t.reverse.takeWhile fun op => op != .submit && op != .submitFetching).contains .fetch

/-- **fabricAfterExit**, PTX ISA 9.5 §9.7.11.5.1: "Threads must submit fabric operations before
grid exit; otherwise, the behavior is undefined." The thread that runs the instructions `t` exits,
and with it the grid, with a fabric operation that no instruction of `t` that submits it follows
(`unsubmitted`): after it exits, the thread submits nothing. -/
@[clause Registry.ptx_fabric_exit]
def Unsubmitted (t : List FabricOp) : Prop := unsubmitted t = true

/-- `Unsubmitted` is decidable: it is an equality of Booleans. -/
instance (t : List FabricOp) : Decidable (Unsubmitted t) := instDecidableEqBool _ _

/-- The initial state of a run of the program `P`, the instructions each thread has left: all of
its instructions. -/
def fabricInit (P : FabricProg) : Nat → List FabricOp := fun a => P.code.getD a []

/-- One step of the thread `a` of `P` at `σ`, the instructions each thread has left: `none` when
`a` has no instruction left (the step is skipped); otherwise its next instruction runs, and when it
is the last one, the thread exits, and the step gives the fault `fabricAfterExit` when
`Unsubmitted` holds of the instructions of `a`; else the instructions left. -/
def fabricStep (P : FabricProg) (σ : Nat → List FabricOp) (a : Nat) :
    Option (Except Fault (Nat → List FabricOp)) :=
  match σ a with
  | [] => none
  | _ :: rest =>
    if rest.isEmpty && decide (Unsubmitted (P.code.getD a [])) then some (.error .fabricAfterExit)
    else some (.ok fun b => if b = a then rest else σ b)

/-- The schedule machine of the programs of fabric instructions (`Sched` of GPUCore/Fault.lean):
the initial state `fabricInit`, the step `fabricStep`, and no check at the end of a schedule. A
program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of this machine. -/
instance fabricSched : Sched FabricOp Unit (Nat → List FabricOp) where
  start := fabricInit
  next := fabricStep

/-! ## The machine and the direct check

`fabricSched` meets `fabricAfterExit` along some schedule exactly when some thread's instructions
satisfy `Unsubmitted`, the direct check of the module before the schedule machine (68b0f7e6). -/

/-- A step of `fabricSched` that faults gives `fabricAfterExit`, at a thread whose instructions
satisfy `Unsubmitted`. -/
private theorem fabricStep_error {P : FabricProg} {σ : Nat → List FabricOp} {a : Nat} {e : Fault}
    (h : fabricStep P σ a = some (.error e)) :
    e = .fabricAfterExit ∧ Unsubmitted (P.code.getD a []) := by
  delta fabricStep at h
  split at h
  · cases h
  · split at h
    · rename_i hc
      cases h
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      exact ⟨rfl, hc.2⟩
    · cases h

/-- A run of `fabricSched` that meets a fault meets `fabricAfterExit`, at a thread whose
instructions satisfy `Unsubmitted`. -/
private theorem fabricRun_fault {P : FabricProg} :
    ∀ (s : List Nat) (σ : Nat → List FabricOp) (f : Fault), P.run σ s = some f →
      f = .fabricAfterExit ∧ ∃ a, Unsubmitted (P.code.getD a [])
  | [], _, _, h => by cases h
  | a :: s, σ, f, h => by
    rw [AgentProg.run] at h
    have hq : Sched.next P σ a = fabricStep P σ a := rfl
    rw [hq] at h
    cases hn : fabricStep P σ a with
    | none => rw [hn] at h; exact fabricRun_fault s σ f h
    | some r =>
      rw [hn] at h
      cases r with
      | error e =>
        cases h
        obtain ⟨he, hu⟩ := fabricStep_error hn
        exact ⟨he, a, hu⟩
      | ok σ' => exact fabricRun_fault s σ' f h

/-- A thread `i` whose instructions `P.code.getD i []` satisfy `Unsubmitted` and that has the
non-empty instructions `u` left meets `fabricAfterExit` along `m` steps of its own, when
`u.length ≤ m`. -/
private theorem fabricRun_replicate {P : FabricProg} {i : Nat}
    (hu : Unsubmitted (P.code.getD i [])) :
    ∀ (u : List FabricOp) (σ : Nat → List FabricOp) (m : Nat), u ≠ [] → σ i = u →
      u.length ≤ m → P.run σ (List.replicate m i) = some .fabricAfterExit
  | [], _, _, hne, _, _ => absurd rfl hne
  | op :: rest, σ, m, _, hσ, hl => by
    obtain ⟨m, rfl⟩ : ∃ m', m = m' + 1 := ⟨m - 1, by simp at hl; omega⟩
    rw [List.replicate_succ, AgentProg.run]
    have hq : Sched.next P σ i = fabricStep P σ i := rfl
    rw [hq]
    have hs : fabricStep P σ i =
        if rest.isEmpty && decide (Unsubmitted (P.code.getD i [])) then
          some (.error .fabricAfterExit)
        else some (.ok fun b => if b = i then rest else σ b) := by
      delta fabricStep
      rw [hσ]
    rw [hs]
    cases rest with
    | nil => simp only [List.isEmpty_nil, Bool.true_and, decide_eq_true_eq, hu, ite_true]
    | cons op' rest' =>
      simp only [List.isEmpty_cons, Bool.false_and, Bool.false_eq_true, ite_false]
      exact fabricRun_replicate hu (op' :: rest') _ m (List.cons_ne_nil _ _) (by simp)
        (by simp at hl ⊢; omega)

/-- For every program `P` of fabric instructions, some schedule of `fabricSched` meets
`fabricAfterExit` exactly when the instructions of some thread of `P` satisfy `Unsubmitted`. -/
@[stratum U]
theorem triggers_iff_unsubmitted {P : FabricProg} :
    P.Triggers .fabricAfterExit ↔ ∃ t ∈ P.code, Unsubmitted t := by
  constructor
  · rintro ⟨s, -, hr⟩
    obtain ⟨-, a, hu⟩ := fabricRun_fault s _ _ hr
    rw [List.getD_eq_getElem?_getD] at hu
    cases hg : P.code[a]? with
    | none => rw [hg] at hu; exact absurd hu (by decide)
    | some t => rw [hg] at hu; exact ⟨t, List.mem_of_getElem? hg, hu⟩
  · rintro ⟨t, ht, hu⟩
    obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp ht
    have hd : P.code.getD i [] = P.code[i] := by
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi]; rfl
    refine ⟨List.replicate P.size i, mem_schedules.mpr ⟨List.length_replicate, ?_⟩, ?_⟩
    · intro a ha
      rw [List.eq_of_mem_replicate ha]
      exact hi
    · refine fabricRun_replicate (hd ▸ hu) P.code[i] _ _ ?_ hd (AgentProg.length_le_size ht)
      intro e
      rw [e] at hu
      exact absurd hu (by decide)

/-- For every program `P` of fabric instructions, every schedule of `fabricSched` shows no fault
exactly when the instructions of no thread of `P` satisfy `Unsubmitted`. -/
@[stratum U]
theorem faultFree_iff_submitted {P : FabricProg} :
    P.FaultFree ↔ ∀ t ∈ P.code, ¬ Unsubmitted t := by
  constructor
  · intro hf t ht hu
    obtain ⟨s, hs, hr⟩ := triggers_iff_unsubmitted.mpr ⟨t, ht, hu⟩
    rw [hf s hs] at hr
    cases hr
  · intro hn s hs
    cases hr : P.run (Sched.start P) s with
    | none => rfl
    | some f =>
      obtain ⟨he, -⟩ := fabricRun_fault s _ _ hr
      subst he
      obtain ⟨t, ht, hu⟩ := triggers_iff_unsubmitted.mp ⟨s, hs, hr⟩
      exact absurd hu (hn t ht)

/-! ## Fabric submit groups -/

/-- An instruction of a thread of the machine of fabric submit groups, PTX ISA 9.5
§9.7.11.5.5-6. -/
inductive GroupOp where
  /-- A fabric operation that the thread issues (an asynchronous fabric instruction of
  §9.7.11.5), tracked by the mbarrier at which the thread arrives. -/
  | fabric
  /-- `fabric.submit`, without `.op_restrict::fetching`: it submits every fabric operation the
  thread issued before it; read with R-FABRIC-GROUP, those it submits are in no fabric submit
  group. -/
  | submit
  /-- `fabric.submit.commit_group`: it starts a new fabric submit group and, read with
  R-FABRIC-GROUP, submits every fabric operation the thread issued before it and had not
  submitted, which are the operations of the group. -/
  | commitGroup
  /-- `fabric.wait.sync_restrict::read n`: the thread waits until n or fewer of its most recent
  fabric submit groups are pending and all its earlier ones are complete. -/
  | wait (n : Nat)
  /-- The thread's arrive at the mbarrier that tracks completion of its fabric operations. -/
  | arrive
  deriving DecidableEq, Repr

/-- A program of the machine of fabric submit groups: the instructions of each thread, in
program order, and no parameter. -/
abbrev GroupProg := AgentProg GroupOp Unit

/-- The state of a thread of the machine of fabric submit groups. -/
structure GroupThread where
  /-- The instructions the thread has left. -/
  left : List GroupOp
  /-- Whether the thread issued a fabric operation that it has not submitted. -/
  unsub : Bool
  /-- The number of fabric submit groups that the thread committed and that are pending, read
  with R-FABRIC-PENDING. -/
  pending : Nat
  /-- Whether the thread issued a fabric operation that a plain `fabric.submit` submitted (shift
  98): read with R-FABRIC-GROUP, the operation is in no fabric submit group, so no
  `fabric.wait.sync_restrict::read` completes it. -/
  ungrouped : Bool

/-- The instruction of `fabricSched` that a `GroupOp` stands for, if any, read with
R-FABRIC-GROUP: `fabric` and `submit` as themselves, `commitGroup` as `fabric.submit`, and the
others as no instruction of `fabricSched`. -/
@[clause Registry.r_fabric_group]
def GroupOp.toFabric : GroupOp → Option FabricOp
  | .fabric => some .fabric
  | .submit => some .submit
  | .commitGroup => some .submit
  | .wait _ => none
  | .arrive => none

/-- A plain `fabric.submit` at the thread `t`, read with R-FABRIC-GROUP: it submits
every fabric operation the thread issued before it, and those it submits are in no fabric submit
group, so after it the thread has an ungrouped operation when it had one before or had an
unsubmitted one. -/
@[clause Registry.r_fabric_group]
def submitPlain (t : GroupThread) : GroupThread :=
  { t with unsub := false, ungrouped := t.ungrouped || t.unsub }

/-- `fabric.submit.commit_group` at the thread `t`, read with R-FABRIC-GROUP: it submits every
fabric operation the thread issued before it and had not submitted, which are the operations of
the group it commits, and commits one more group, which is pending; an operation submitted before
it stays in no group. -/
@[clause Registry.r_fabric_group]
def commit (t : GroupThread) : GroupThread := { t with unsub := false, pending := t.pending + 1 }

/-- `fabric.wait.sync_restrict::read n` at the thread `t`, PTX-9.7.11.5.6-WAIT read with
R-FABRIC-PENDING: after it, at most the `n` most recent groups of the thread are pending; a wait
never blocks for ever, as submitted fabric operations eventually complete (§9.7.11.3.3). -/
@[clause Registry.ptx_fabric_wait Registry.r_fabric_pending]
def afterWait (n : Nat) (t : GroupThread) : GroupThread := { t with pending := min t.pending n }

/-- **fabricArriveUnsubmitted**, PTX ISA 9.5 §9.7.11.5.5: "the issuing thread is required to
submit those operations before the barrier phase tracking these operations advances. Otherwise,
the behavior is undefined.", read with R-FABRIC-ARRIVE at the thread's arrive: the thread `t`
issued a fabric operation that it has not submitted. -/
@[clause Registry.ptx_fabric_submit_phase Registry.r_fabric_arrive]
def ArriveUnsubmitted (t : GroupThread) : Prop := t.unsub = true

/-- `ArriveUnsubmitted` is decidable: it is an equality of Booleans. -/
instance (t : GroupThread) : Decidable (ArriveUnsubmitted t) := instDecidableEqBool _ _

/-- **fabricArrivePending**, PTX ISA 9.5 §9.7.11.5.5: "Programs need to create fabric submit
groups in order to use fabric.wait.sync_restrict::read to wait, before arriving at the mbarrier
that tracks completion of the fabric operation; otherwise, the behavior is undefined.", read with
R-FABRIC-PENDING at the thread's arrive as an obligation on every fabric operation the thread `t`
issued, to be in a group that `t` committed and that a wait completed: a group that
`t` committed is pending, or a plain `fabric.submit` submitted an operation of `t`, which is in
no group (R-FABRIC-GROUP). -/
@[clause Registry.ptx_fabric_group_wait Registry.r_fabric_pending]
def Pending (t : GroupThread) : Prop := (t.ungrouped || t.pending != 0) = true

/-- `Pending` is decidable: it is an equality of Booleans. -/
instance (t : GroupThread) : Decidable (Pending t) := instDecidableEqBool _ _

/-- The instruction `op` at the thread `t`: the thread state after it, or the fault it shows.
At an arrive, `ArriveUnsubmitted` gives `fabricArriveUnsubmitted` and else `Pending` gives
`fabricArrivePending`. -/
@[stratum U]
def groupExec (t : GroupThread) : GroupOp → Except Fault GroupThread
  | .fabric => .ok { t with unsub := true }
  | .submit => .ok (submitPlain t)
  | .commitGroup => .ok (commit t)
  | .wait n => .ok (afterWait n t)
  | .arrive =>
    if ArriveUnsubmitted t then .error .fabricArriveUnsubmitted
    else if Pending t then .error .fabricArrivePending
    else .ok t

/-- The initial state of a run of the program `P` of fabric submit groups: each thread has all
its instructions left, no fabric operation unsubmitted or ungrouped and no group pending. -/
def groupInit (P : GroupProg) : Nat → GroupThread :=
  fun a => { left := P.code.getD a [], unsub := false, pending := 0, ungrouped := false }

/-- One step of the thread `a` of `P` at `σ`: `none` when `a` has no instruction left (the step
is skipped); otherwise the fault of its next instruction (`groupExec`), or, when that is its last
one, the fault `fabricAfterExit` when `Unsubmitted` holds of the thread's instructions as
`FabricOp`s (`GroupOp.toFabric`); else the next state. -/
@[stratum U]
def groupStep (P : GroupProg) (σ : Nat → GroupThread) (a : Nat) :
    Option (Except Fault (Nat → GroupThread)) :=
  match (σ a).left with
  | [] => none
  | op :: rest =>
    match groupExec (σ a) op with
    | .error f => some (.error f)
    | .ok t =>
      if rest.isEmpty && decide (Unsubmitted ((P.code.getD a []).filterMap GroupOp.toFabric)) then
        some (.error .fabricAfterExit)
      else some (.ok fun b => if b = a then { t with left := rest } else σ b)

/-- The schedule machine of the programs of fabric submit groups (`Sched` of
GPUCore/Fault.lean): the initial state `groupInit`, the step `groupStep`, and no check at the end
of a schedule. -/
instance groupSched : Sched GroupOp Unit (Nat → GroupThread) where
  start := groupInit
  next := groupStep

/-! ## The group machine and its threads

The threads of `groupSched` do not interact: a step of a thread reads and writes its own state
only. So some schedule meets a fault exactly when the run of some thread alone meets it. -/

/-- The first fault of the thread whose instructions are `code` when it runs the instructions `u`
alone from the state `t`, as `groupStep` runs them: the fault of the first instruction that shows
one (`groupExec`), or `fabricAfterExit` at the last instruction when `Unsubmitted` holds of `code`
as `FabricOp`s; `none` when no instruction shows a fault. -/
@[stratum U]
def threadRun (code : List GroupOp) : List GroupOp → GroupThread → Option Fault
  | [], _ => none
  | op :: rest, t =>
    match groupExec t op with
    | .error f => some f
    | .ok t' =>
      if rest.isEmpty && decide (Unsubmitted (code.filterMap GroupOp.toFabric)) then
        some .fabricAfterExit
      else threadRun code rest { t' with left := rest }

/-- The first fault of the thread with the instructions `code` run alone from the start of a
program: `threadRun` of all of `code` from no fabric operation unsubmitted or ungrouped and no
group pending. -/
@[stratum U]
def threadFault (code : List GroupOp) : Option Fault :=
  threadRun code code { left := code, unsub := false, pending := 0, ungrouped := false }

/-- Every thread `b` of `σ` is at a state from which its run alone meets the first fault that
its run alone from the start of `P` meets. -/
private def Agree (P : GroupProg) (σ : Nat → GroupThread) : Prop :=
  ∀ b, threadRun (P.code.getD b []) (σ b).left (σ b) = threadFault (P.code.getD b [])

/-- A step of `groupStep` at the thread `a` that faults with `f` meets the first fault of the run
of `a` alone from its state; one that gives the next state `σ'` changes the state of `a` only, to
one from which the run of `a` alone meets the same first fault. -/
private theorem groupStep_thread {P : GroupProg} {σ : Nat → GroupThread} {a : Nat}
    {r : Except Fault (Nat → GroupThread)} (h : groupStep P σ a = some r) :
    (∀ f, r = .error f → threadRun (P.code.getD a []) (σ a).left (σ a) = some f) ∧
      ∀ σ', r = .ok σ' →
        threadRun (P.code.getD a []) (σ' a).left (σ' a) =
          threadRun (P.code.getD a []) (σ a).left (σ a) ∧ ∀ b, b ≠ a → σ' b = σ b := by
  unfold groupStep at h
  split at h
  · cases h
  · rename_i op rest hl
    rw [hl]
    split at h
    · rename_i f hf
      cases h
      refine ⟨fun f' e => ?_, fun σ' e => by cases e⟩
      cases e
      simp only [threadRun, hf]
    · rename_i t ht
      split at h
      · rename_i hc
        cases h
        refine ⟨fun f' e => ?_, fun σ' e => by cases e⟩
        cases e
        simp only [threadRun, ht, hc, ↓reduceIte]
      · rename_i hc
        cases h
        refine ⟨fun f' e => (by cases e), fun σ' e => ?_⟩
        cases e
        refine ⟨?_, fun b hb => by simp only [hb, ite_false]⟩
        simp only [threadRun, ht, hc, Bool.false_eq_true, ↓reduceIte]

/-- A run of `groupSched` from a state that `Agree`s with the start of `P` that meets the fault
`f` meets it as the first fault of some thread of `P` run alone from the start. -/
private theorem groupRun_fault {P : GroupProg} :
    ∀ (s : List Nat) (σ : Nat → GroupThread) (f : Fault), Agree P σ → P.run σ s = some f →
      ∃ a, threadFault (P.code.getD a []) = some f
  | [], _, _, _, h => by cases h
  | a :: s, σ, f, hσ, h => by
    rw [AgentProg.run] at h
    have hq : Sched.next P σ a = groupStep P σ a := rfl
    rw [hq] at h
    cases hn : groupStep P σ a with
    | none => rw [hn] at h; exact groupRun_fault s σ f hσ h
    | some r =>
      rw [hn] at h
      obtain ⟨he, hk⟩ := groupStep_thread hn
      cases r with
      | error e =>
        cases h
        exact ⟨a, (hσ a).symm.trans (he _ rfl)⟩
      | ok σ' =>
        obtain ⟨ha, hb⟩ := hk σ' rfl
        refine groupRun_fault s σ' f (fun b => ?_) h
        by_cases e : b = a
        · subst e
          rw [ha]
          exact hσ b
        · rw [hb b e]
          exact hσ b

/-- The run of `groupSched` along `m` steps of the thread `i` alone, from a state at which `i` has
at most `m` instructions left, meets the first fault of the run of `i` alone from its state. -/
private theorem groupRun_solo {P : GroupProg} {i : Nat} :
    ∀ (m : Nat) (σ : Nat → GroupThread), (σ i).left.length ≤ m →
      P.run σ (List.replicate m i) = threadRun (P.code.getD i []) (σ i).left (σ i)
  | 0, σ, hl => by
    have h0 : (σ i).left = [] := List.eq_nil_of_length_eq_zero (Nat.le_zero.mp hl)
    rw [h0]
    rfl
  | m + 1, σ, hl => by
    rw [List.replicate_succ, AgentProg.run]
    have hq : Sched.next P σ i = groupStep P σ i := rfl
    rw [hq]
    unfold groupStep
    cases hl' : (σ i).left with
    | nil =>
      simp only []
      rw [groupRun_solo m σ (by rw [hl']; exact Nat.zero_le _), hl']
    | cons op rest =>
      rw [hl'] at hl
      simp only [threadRun]
      cases ht : groupExec (σ i) op with
      | error f => rfl
      | ok t =>
        by_cases hc : (rest.isEmpty && decide (Unsubmitted
            ((P.code.getD i []).filterMap GroupOp.toFabric))) = true
        · simp only [hc, ↓reduceIte]
        · simp only [hc, Bool.false_eq_true, ↓reduceIte]
          rw [groupRun_solo m _ (by simp at hl ⊢; omega)]
          simp only [ite_true]

/-- For every program `P` of fabric submit groups and every fault `f`, some schedule of
`groupSched` meets `f` exactly when some thread of `P`, run alone from the start, meets `f` as its
first fault (`threadFault`). -/
@[stratum U]
theorem triggers_iff_thread {P : GroupProg} {f : Fault} :
    P.Triggers f ↔ ∃ t ∈ P.code, threadFault t = some f := by
  constructor
  · rintro ⟨s, -, hr⟩
    obtain ⟨a, ha⟩ := groupRun_fault s (groupInit P) f (fun b => rfl) hr
    rw [List.getD_eq_getElem?_getD] at ha
    cases hg : P.code[a]? with
    | none =>
      rw [hg] at ha
      cases ha
    | some t =>
      rw [hg] at ha
      exact ⟨t, List.mem_of_getElem? hg, ha⟩
  · rintro ⟨t, ht, hf⟩
    obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp ht
    have hd : P.code.getD i [] = P.code[i] := by
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi]
      rfl
    refine ⟨List.replicate P.size i, mem_schedules.mpr ⟨List.length_replicate, ?_⟩, ?_⟩
    · intro a ha
      rw [List.eq_of_mem_replicate ha]
      exact hi
    · have hl : (groupInit P i).left.length ≤ P.size := by
        show (P.code.getD i []).length ≤ P.size
        rw [hd]
        exact AgentProg.length_le_size ht
      have hr := groupRun_solo (P := P) P.size (groupInit P) hl
      refine hr.trans ?_
      show threadFault (P.code.getD i []) = some f
      rw [hd]
      exact hf

/-- For every program `P` of fabric submit groups, every schedule of `groupSched` shows no fault
exactly when no thread of `P`, run alone from the start, meets one (`threadFault`). -/
@[stratum U]
theorem faultFree_iff_thread {P : GroupProg} :
    P.FaultFree ↔ ∀ t ∈ P.code, threadFault t = none := by
  constructor
  · intro hf t ht
    cases hc : threadFault t with
    | none => rfl
    | some f =>
      obtain ⟨s, hs, hr⟩ := triggers_iff_thread.mpr ⟨t, ht, hc⟩
      rw [hf s hs] at hr
      cases hr
  · intro hn s hs
    cases hr : P.run (Sched.start P) s with
    | none => rfl
    | some f =>
      obtain ⟨t, ht, hc⟩ := triggers_iff_thread.mp ⟨s, hs, hr⟩
      rw [hn t ht] at hc
      cases hc

end GPUCore.PTXFabric
