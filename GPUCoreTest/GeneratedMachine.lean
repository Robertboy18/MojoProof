module

public import GPUCoreTest.Generated
public import GPUCoreTest.Handoff
public import GPUCore.MachineAdmission

/-!
# Generated runs as machine executions

BUGS.md B136's embedding of GPUCoreTest/Generated.lean into GPUCore's machine: the generated
runs of the sequentially consistent semantics `gen` as executions of `machineSpace`
(GPUCore/Progress.lean) over a thread semantics `sem` (GPUCore/Machine.lean's `ThreadSem`).

* `vocab` and `sem`: the vocabulary (agents `Fin 2`, accesses `Acc`, replies `Bool`) and the thread
  semantics whose programs are Generated.lean's four programs (`Generated.Prog`): a thread issues
  its first instruction (`first`: a producer's store, a consumer's read), then its exit, a
  consumer reading again until the reply to its read is `true`.
* `toExec p L σ`: the machine execution of the schedule `σ` of `p` at any launch `L`; its events
  are the steps of `σ` (`evAt`), program order is index order within a thread.
  `toExec_follows_sem`: for every generated run, each thread starts at `sem.init`, and at each of
  its events the request is the one `sem.step` issues from its state (`tstate`) and the reply to
  its last request (`lastReply`), so the events of each thread follow `sem`.
* `mobs p` (`MachineObs`) and `mcobs p` (`CudaObs`): the observations over `mspace p`, the
  `machineSpace` of `p`. Read off the events: launchable, complete, a prefix's runnable and
  launchable threads, the awaited flag, HOST-WAIT (`waiting`) and the kept dependencies
  (`depsKept`, read as "a thread with an event has its dependencies done": `Exec` has no order
  between the events of different threads). Read off the launch: the co-progress relation of the
  two threads of one grid (Device.0, the two-flag program) is CUDA §5.9.2's, one cluster or a
  cooperative launch (`Launch.CoProgress`, GPUCore/Launch.lean), and their dispatch-and-ID order is
  their CTAs' (`Launch.cta`); `mspec p` admits the launches that place them as the program says,
  one CTA for Device.0 and two for the two-flag program (`launchOf_admits`, `group_iff`).
  Premises, as in `genObs`: that Stream.0's and Stream.1's threads are of two
  grids, and those grids' dispatch order (one `Launch` is one grid); launch order (`before`: no
  field of `Launch` or `Exec` orders block launches); ENV-ALONE, HOST-CFP and no polling (`sem`
  has no host agent); the word classes (`vocab` has one allocation and no scopes); and `co ∪ fr`
  on the flag being prefix-finite.
* `toExec_preserves`: for every program, launch and generated run, the map preserves started,
  done, infinite, blocked, launchable, the run's infiniteness, killed (never), completion,
  maximality, and fairness under `cudaStated` (`toExec_fair`), with `genObs`'s relation replaced
  by the launch's (`gobs L`). Where the launch relates Device.0's threads, fairness over the
  machine gives fairness under `cudaStated genObs` (`genObs_fair_of_fair`), and at `launchOf p`
  the two are equivalent (`toExec_fair_launchOf`).
* Design test 1 over machine executions (`spinner_hangs_machine`, one example): Device.0's code
  at `twoL`, two one-thread CTAs, each its own cluster, where `spin0` (thread `0` spins forever,
  thread `1` never starts) is a fair hang, the co-progress relation being read off the launch.
  Audit 102 F1's regression (`spin0_not_fair`, every launch relating the two threads): at
  `Handoff.oneL` (two one-thread CTAs in one cluster) and at `coopL` (a cooperative launch of two
  CTAs), which `spinSpec` admits too, `spin0` is not fair, so it is no `Hangs` witness there.
* Design test 5 over generated runs (`killExec`, `msemK`, `killable`): a generated run cut after
  any number of entries and ended by the kill event is maximal and killed
  (`killExec_maximal_killed`), unfair under `cudaStated` (`killExec_not_fair`) and fair under
  `killable p`, which admits kills (`killExec_fair_killable`); over the machine executions with
  these added, `TerminatesOrKilled` under `killable p` is `Terminates` over the generated runs
  (`terminatesOrKilled_machine_iff`, every program), and `Terminates` under `killable p` fails for
  every program, the witness being an execution at `launchOf p`, which `mspec p` admits
  (`killable_not_terminates`).
* `terminates_machine_iff` and `hangs_machine_iff`, for every program: `Terminates` and `Hangs`
  under `cudaStated (mcobs p)` over the machine executions are those over the generated runs.
  Their corollaries `device0_terminates_machine`, `stream1_terminates_machine`,
  `stream0_hangs_machine`, `twoFlag_hangs_machine` and `machine_terminates_iff` transfer
  Generated.lean's verdicts, which stay.

* Audit GPU-04's regressions (`spinner_not_unconditional_gen` over the generated runs,
  `spinner_not_unconditional_machine` over the machine executions, one example each, every bound):
  read as blocking-only, Device.0 is not unconditional, since `spin0` is an infinite execution of
  an admitted launch and U's blocking part asks for a finite run (`Unconditional.finite_run`).

What `machineSpace` does not express: a `Launch` is one grid (GPUCore/Launch.lean), and
`machineSpace I P O`'s executions of a launch `L` are `Exec I P L` (`Launch := Launch`), so the
two grids of Stream.0 and Stream.1 and the stream order between them are not two launches here:
both grids' threads are the agents of the one program, the stream dependency is the program's
(`Generated.deps`), and for those two programs the launch is read for nothing.
-/

@[expose] public section

namespace GPUCore.Tests.GeneratedMachine

open GPUCore GPUCore.Tests.Generated
open GPUCore.Tests.Handoff (twoL oneL)

/-! ## The vocabulary, the thread semantics and the map -/

/-- The accesses of the generated programs: a store of `true` to the flag, or a read of it. -/
inductive Acc
  /-- A store of `true` to the flag. -/
  | store
  /-- A read of the flag. -/
  | read
  deriving DecidableEq

/-- The vocabulary of the generated programs: the agents are the two device threads (`Fin 2`),
the accesses `Acc` and the replies `Bool` (the value a read returns); the one location is the flag
(`Unit`), holding a `Bool`: a read reads it, a store writes `true` to it, and the reply to accesses
with a read is the flag's value; no agent is in a scope instance, the inclusion
policy is `exact`, the one allocation is on device memory, every path and address translates to
nothing, every granule is one byte, and every other type is `Unit`. -/
abbrev vocab : Vocab where
  Agent := Fin 2
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Acc
  Loc := Unit
  Val := Bool
  reads x := Set.ofPred fun _ => x = Acc.read
  writes x _ := if x = Acc.store then some true else none
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := Bool
  readReply as v := if Acc.read ∈ as then some (v ()) else none
  readReply_congr as v v' h := by
    by_cases hr : Acc.read ∈ as
    · simp only [hr, ite_true, h () ⟨Acc.read, hr, rfl⟩]
    · simp only [hr, ite_false]
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- The first instruction of thread `a` of `p` (`Generated.role`): a producer's store, a consumer's
read. -/
def first (p : Prog) (a : Fin 2) : Acc :=
  match role p a with
  | .producer => .store
  | .consumer => .read

/-- **The thread semantics of the generated programs**: its programs are `Generated.Prog`. A
thread's state is its agent and a count: `0`, it has issued nothing; `1`, it has issued its first
instruction (`first`), and as a consumer perhaps reads since; `2`, it has issued its exit. From `0`
it issues its first instruction and moves to `1`. From `1` a producer issues its exit and moves to
`2`, and a consumer issues its exit and moves to `2` when the reply to its last request is `true`,
and otherwise issues another read and stays at `1`. From any other count it faults with `noRule`:
no instruction follows the exit. The launch is not read, and the flag is initially `false`. -/
abbrev sem : ThreadSem vocab where
  Prog := Prog
  TState := Fin 2 × ℕ
  init _ _ a := (a, 0)
  step p t r :=
    if t.2 = 0 then .ok ((t.1, 1), .access [first p t.1])
    else if t.2 = 1 then
      match role p t.1 with
      | .producer => .ok ((t.1, 2), .exit)
      | .consumer =>
        if r = some true then .ok ((t.1, 2), .exit) else .ok ((t.1, 1), .access [Acc.read])
    else .error .noRule
  initMem _ _ _ := false

/-- The request of thread `a`'s step of `p` from the state `s` (`Generated.step`): its first
instruction (`first`) while its program counter is `0`, its exit otherwise. -/
def req (p : Prog) (a : Fin 2) (s : St) : Request vocab :=
  if s.pc a = 0 then .access [first p a] else .exit

/-- The reply to that request: the flag's value `s.flag` for a consumer's read (program counter
`0`), none for a store or an exit. -/
def reply (p : Prog) (a : Fin 2) (s : St) : Option Bool :=
  if s.pc a = 0 ∧ role p a = .consumer then some s.flag else none

/-- The event at the index `i` of the schedule `σ` of `p`: for `σ i = some a`, the step of `a`
with the request `req` and the reply `reply` at the state `run p σ i`; for `σ i = none`, the kill
event (which `toExec` never takes: its events are the steps). -/
def evAt (p : Prog) (σ : ℕ → Option (Fin 2)) (i : ℕ) : Event vocab :=
  match σ i with
  | none => .kill
  | some a => .step a (req p a (run p σ i)) (reply p a (run p σ i))

/-! ## The events of each thread follow `sem` -/

/-- **The agent of the event at `i` is `σ i`** (for every program, schedule and index). -/
theorem agent_evAt (p : Prog) (σ : ℕ → Option (Fin 2)) (i : ℕ) :
    (evAt p σ i).agent? = σ i := by
  rcases h : σ i with _ | a <;> simp [evAt, h, Event.agent?]

/-- **A step of `a` takes its program counter to `2` exactly from past its first instruction**
(for every program, thread and state). -/
theorem step_pc_self (p : Prog) (a : Fin 2) (s : St) : (step p a s).pc a = 2 ↔ s.pc a ≠ 0 := by
  unfold step
  split <;> (try split) <;> (try split) <;> simp_all [St.set]

/-- The reply to thread `a`'s last step among the first `i` entries of `σ`: the `reply` at that
step, none when `a` has no step before `i`. -/
def lastReply (p : Prog) (σ : ℕ → Option (Fin 2)) (a : Fin 2) : ℕ → Option Bool
  | 0 => none
  | i + 1 => if σ i = some a then reply p a (run p σ i) else lastReply p σ a i

/-- The state of thread `a` under `sem` after the first `i` entries of the schedule `σ` of `p`:
its agent and the count `2` once it has exited, `1` once it has a step and has not exited, `0`
before its first step. -/
def tstate (p : Prog) (σ : ℕ → Option (Fin 2)) (a : Fin 2) (i : ℕ) : sem.TState :=
  (a, if (run p σ i).pc a = 2 then 2 else if ∃ j < i, σ j = some a then 1 else 0)

/-- **What a step's reply records** (for every program, thread and state): after a step of `a`, a
program counter of `0` means `a` is a consumer whose read returned `false`, and a program counter
of `1` means the step was a producer's store (no reply) or a consumer's read of `true`. -/
theorem reply_of_step (p : Prog) (a : Fin 2) (s : St) :
    ((step p a s).pc a = 0 → role p a = .consumer ∧ reply p a s = some false) ∧
    ((step p a s).pc a = 1 →
      reply p a s = if role p a = .producer then none else some true) := by
  obtain ⟨pc, flag⟩ := s
  unfold step reply
  rcases hr : role p a with _ | _ <;> by_cases h0 : pc a = 0 <;> cases flag <;>
    simp_all [St.set]

/-- **What the last reply records** (for every program, schedule, thread and step count): before
its first step a thread is at its first instruction with no reply; a thread back at its first
instruction after a step is a consumer whose last read returned `false`; a thread at its exit
last had no reply as a producer and read `true` as a consumer. -/
theorem lastReply_inv (p : Prog) (σ : ℕ → Option (Fin 2)) (a : Fin 2) : ∀ i,
    ((¬ ∃ j < i, σ j = some a) → (run p σ i).pc a = 0 ∧ lastReply p σ a i = none) ∧
    ((∃ j < i, σ j = some a) → (run p σ i).pc a = 0 →
      role p a = .consumer ∧ lastReply p σ a i = some false) ∧
    ((run p σ i).pc a = 1 →
      lastReply p σ a i = if role p a = .producer then none else some true)
  | 0 => by simp [run, St.init, lastReply]
  | i + 1 => by
    obtain ⟨h1, h2, h3⟩ := lastReply_inv p σ a i
    by_cases hσ : σ i = some a
    · have hrun : run p σ (i + 1) = step p a (run p σ i) := by simp [run, hσ]
      have hlr : lastReply p σ a (i + 1) = reply p a (run p σ i) := by simp [lastReply, hσ]
      rw [hrun, hlr]
      exact ⟨fun h => absurd ⟨i, Nat.lt_succ_self i, hσ⟩ h,
        fun _ => (reply_of_step p a _).1, (reply_of_step p a _).2⟩
    · have hpc : (run p σ (i + 1)).pc a = (run p σ i).pc a := by
        rcases h : σ i with _ | b
        · simp [run, h]
        · simp only [run, h]
          exact step_pc_ne p (fun hb => hσ (h.trans (congrArg some hb.symm))) _
      have hlr : lastReply p σ a (i + 1) = lastReply p σ a i := by simp [lastReply, hσ]
      have hex : (∃ j < i + 1, σ j = some a) ↔ ∃ j < i, σ j = some a :=
        ⟨fun ⟨j, hj, hja⟩ => ⟨j, lt_of_le_of_ne (Nat.lt_succ_iff.1 hj)
          (by rintro rfl; exact hσ hja), hja⟩, fun ⟨j, hj, hja⟩ => ⟨j, by omega, hja⟩⟩
      rw [hpc, hlr, hex]
      exact ⟨h1, h2, h3⟩

/-- **A step of a schedule by an enabled thread is `sem`'s step** (for every program, schedule,
index and thread; audit 103 F12: only that step's thread need be enabled): when `σ i = some a`
and `a` is enabled at `run p σ i`, `sem.step` from `a`'s state `tstate p σ a i` and its last reply
`lastReply p σ a i` returns `a`'s state after the step and the request `req p a (run p σ i)` of
the step's event. -/
theorem sem_step_run {p : Prog} {σ : ℕ → Option (Fin 2)} {i : ℕ} {a : Fin 2}
    (hσ : σ i = some a) (hen : Enabled p a (run p σ i)) :
    sem.step p (tstate p σ a i) (lastReply p σ a i) =
      .ok (tstate p σ a (i + 1), req p a (run p σ i)) := by
  have hrun : run p σ (i + 1) = step p a (run p σ i) := by simp [run, hσ]
  have hen := hen.1
  have hex' : ∃ j < i + 1, σ j = some a := ⟨i, Nat.lt_succ_self _, hσ⟩
  obtain ⟨h1, h2, h3⟩ := lastReply_inv p σ a i
  rcases (by omega : (run p σ i).pc a = 0 ∨ (run p σ i).pc a = 1) with h0 | h0
  · have hst : (run p σ (i + 1)).pc a ≠ 2 := by
      rw [hrun]
      exact fun h => (step_pc_self p a _).1 h h0
    have ht1 : tstate p σ a (i + 1) = (a, 1) := by
      simp only [tstate]
      rw [ite_eq_right hst, ite_eq_left hex']
    have hq : req p a (run p σ i) = .access [first p a] := by simp [req, h0]
    rw [ht1, hq]
    by_cases hex : ∃ j < i, σ j = some a
    · obtain ⟨hc, hr⟩ := h2 hex h0
      have ht0 : tstate p σ a i = (a, 1) := by
        simp only [tstate]
        rw [ite_eq_right (by omega), ite_eq_left hex]
      rw [ht0, hr]
      simp [first, hc]
    · obtain ⟨-, hr⟩ := h1 hex
      have ht0 : tstate p σ a i = (a, 0) := by
        simp only [tstate]
        rw [ite_eq_right (by omega), ite_eq_right hex]
      rw [ht0, hr]
      simp
  · have hex : ∃ j < i, σ j = some a := by
      by_contra hex
      have := (h1 hex).1
      omega
    have ht0 : tstate p σ a i = (a, 1) := by
      simp only [tstate]
      rw [ite_eq_right (by omega), ite_eq_left hex]
    have ht1 : tstate p σ a (i + 1) = (a, 2) := by
      simp only [tstate]
      rw [hrun, ite_eq_left ((step_pc_self p a _).2 (by omega))]
    have hq : req p a (run p σ i) = .exit := by simp [req, h0]
    rw [ht0, ht1, hq, h3 h0]
    rcases hc : role p a with _ | _ <;> simp [hc]

/-- **A thread's state and last reply change only at its own steps** (for every program,
schedule, thread and index): when `σ i` is not a step of `a`, `tstate` and `lastReply` of `a` are
the same after `i + 1` entries as after `i`. -/
theorem tstate_frame (p : Prog) (σ : ℕ → Option (Fin 2)) (a : Fin 2) (i : ℕ) (hσ : σ i ≠ some a) :
    tstate p σ a (i + 1) = tstate p σ a i ∧ lastReply p σ a (i + 1) = lastReply p σ a i := by
  have hpc : (run p σ (i + 1)).pc a = (run p σ i).pc a := by
    rcases h : σ i with _ | b
    · simp [run, h]
    · simp only [run, h]
      exact step_pc_ne p (fun hb => hσ (h.trans (congrArg some hb.symm))) _
  have hex : (∃ j < i + 1, σ j = some a) ↔ ∃ j < i, σ j = some a :=
    ⟨fun ⟨j, hj, hja⟩ => ⟨j, lt_of_le_of_ne (Nat.lt_succ_iff.1 hj)
      (by rintro rfl; exact hσ hja), hja⟩, fun ⟨j, hj, hja⟩ => ⟨j, by omega, hja⟩⟩
  exact ⟨by simp only [tstate, hpc, hex], by simp [lastReply, hσ]⟩

/-- **A step event of a schedule by an enabled thread is `sem`'s step** (for every program,
schedule and index whose step's thread is enabled): when the event at `i` is a
step of `a` with the request `q` and the reply `r`, `sem.step` from `a`'s state and last reply at
`i` returns `q` and `a`'s state at `i + 1`, whose last reply is `r`. -/
theorem evAt_step_sem {p : Prog} {σ : ℕ → Option (Fin 2)} {i : ℕ}
    (hen : ∀ b, σ i = some b → Enabled p b (run p σ i)) {a : Fin 2}
    {q : Request vocab} {r : Option vocab.Reply} (h : evAt p σ i = .step a q r) :
    sem.step p (tstate p σ a i) (lastReply p σ a i) = .ok (tstate p σ a (i + 1), q) ∧
      lastReply p σ a (i + 1) = r := by
  have hσ : σ i = some a := by
    have h' := agent_evAt p σ i
    rw [h] at h'
    exact h'.symm
  simp only [evAt, hσ, Event.step.injEq] at h
  obtain ⟨-, rfl, rfl⟩ := h
  exact ⟨sem_step_run hσ (hen a hσ),
    show lastReply p σ a (i + 1) = reply p a (run p σ i) by simp [lastReply, hσ]⟩

/-- **No event of a schedule is a fault** (for every program, schedule and index): `evAt` is a
step or the kill. -/
theorem evAt_ne_fault (p : Prog) (σ : ℕ → Option (Fin 2)) (i : ℕ) (a : Fin 2) (f : Fault) :
    evAt p σ i ≠ .fault a f := by
  unfold evAt
  split <;> exact fun h => nomatch h

/-- **The event of a step is not the kill** (for every program, schedule and index with a step). -/
theorem evAt_ne_kill (p : Prog) (σ : ℕ → Option (Fin 2)) {i : ℕ} (h : σ i ≠ none) :
    evAt p σ i ≠ .kill := fun hk => by
  have h' := agent_evAt p σ i
  rw [hk] at h'
  exact h h'.symm

/-- **The steps of a generated run follow `sem`** (for every program, generated run and launch;
audits GPU-02 and GPU-18): the events `evAt p σ i` of the steps `i` of `σ`, two of
one thread in program order when in index order, follow `sem`'s program `p` at `L` (`Follows`), at
the times `i`, with the states `tstate p σ` and the last replies `lastReply p σ`; program order
relates two steps of one thread, and no event is a kill. -/
theorem evAt_follows {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    Follows sem p L (fun e : {i // σ i ≠ none} => evAt p σ e.1)
      (fun e e' => e.1 < e'.1 ∧ σ e.1 = σ e'.1) := by
  refine ⟨fun e => e.1, tstate p σ, lastReply p σ, fun _ => ⟨by simp [tstate, run, St.init], rfl⟩,
    fun a n hn => tstate_frame p σ a n fun h => hn ⟨n, by simp [h]⟩ ((agent_evAt p σ n).trans h)
      rfl, ⟨.of_injective fun _ _ => Subtype.ext, fun e e' a he he' => ?_⟩,
    fun e _ _ _ he => evAt_step_sem (hg.2 e.1) he,
    fun e a f he => absurd he (evAt_ne_fault p σ e.1 a f), fun e e' h => ?_,
    fun e _ he _ => absurd he (evAt_ne_kill p σ e.2)⟩
  · rw [agent_evAt] at he he'
    exact ⟨fun h => h.1, fun h => ⟨h, he.trans he'.symm⟩⟩
  · obtain ⟨a, ha⟩ := Option.ne_none_iff_exists'.mp e.2
    exact ⟨a, (agent_evAt p σ e.1).trans ha, (agent_evAt p σ e'.1).trans (h.2.symm.trans ha)⟩

/-- **The flag is `true` only after a store** (for every program, schedule and index): when the
flag of `run p σ i` is `true`, some step before `i` is a producer's store. -/
theorem flag_stored (p : Prog) (σ : ℕ → Option (Fin 2)) : ∀ i, (run p σ i).flag = true →
    ∃ j < i, ∃ a, σ j = some a ∧ req p a (run p σ j) = .access [Acc.store]
  | 0 => by simp [run, St.init]
  | i + 1 => fun h => by
    by_cases hf : (run p σ i).flag = true
    · obtain ⟨j, hj, a, h1, h2⟩ := flag_stored p σ i hf
      exact ⟨j, by omega, a, h1, h2⟩
    · rcases hσ : σ i with _ | a
      · simp only [run, hσ] at h
        exact absurd h hf
      · refine ⟨i, Nat.lt_succ_self i, a, hσ, ?_⟩
        simp only [run, hσ] at h
        unfold step at h
        unfold req first
        rcases hr : role p a with _ | _ <;> by_cases h0 : (run p σ i).pc a = 0 <;> simp_all

/-- Reads-from between the steps of `σ` at the indices `i` and `j`: the step at `i` is a
producer's store (`req`), and the later step at `j` reads `true` (`reply`). -/
def rfAt (p : Prog) (σ : ℕ → Option (Fin 2)) (i j : ℕ) : Prop :=
  i < j ∧ (∃ a, σ i = some a ∧ req p a (run p σ i) = .access [Acc.store]) ∧
    ∃ b, σ j = some b ∧ reply p b (run p σ j) = some true

/-- **Reads-from relates a store to a read** (for every program, schedule and indices): when
`rfAt p σ i j`, the event at `i` stores `true` to the flag and the event at `j` reads it. -/
theorem rfAt_stores_reads {p : Prog} {σ : ℕ → Option (Fin 2)} {i j : ℕ} (h : rfAt p σ i j) :
    (evAt p σ i).Writes () true ∧ (evAt p σ j).Reads () := by
  obtain ⟨-, ⟨a, ha, hq⟩, b, hb, hr⟩ := h
  have hr' : (run p σ j).pc b = 0 ∧ role p b = .consumer := by
    by_contra hn
    rw [reply, ite_eq_right hn] at hr
    exact nomatch hr
  have hq' : req p b (run p σ j) = .access [Acc.read] := by simp [req, first, hr'.1, hr'.2]
  simp only [evAt, ha, hb, hq, hq', Event.Writes, Event.Reads]
  exact ⟨⟨Acc.store, List.mem_singleton_self _, rfl⟩, ⟨Acc.read, List.mem_singleton_self _, rfl⟩⟩

/-- **A read's reply is the flag that reads-from gives** (for every program, schedule and index): at a step of `σ` at `j` whose request is the accesses `as` with the reply `y`, `y`
is `vocab.readReply as` at the flag's value at `j`; and when the step reads the flag, that value
is `true` and some store before `j` is an `rfAt`-predecessor, or it is `false`, the initial
value, and the step has no `rfAt`-predecessor. -/
theorem evAt_reply {p : Prog} {σ : ℕ → Option (Fin 2)} {j : ℕ} {a : Fin 2} {as : List Acc}
    {y : Option Bool} (h : evAt p σ j = .step a (.access as) y) :
    y = vocab.readReply as (fun _ => (run p σ j).flag) ∧ ((evAt p σ j).Reads () →
      ((run p σ j).flag = true ∧ ∃ i < j, rfAt p σ i j) ∨
        ((run p σ j).flag = false ∧ ∀ i, ¬ rfAt p σ i j)) := by
  have hσ : σ j = some a := by
    have h' := agent_evAt p σ j
    rw [h] at h'
    exact h'.symm
  have hrd : (evAt p σ j).Reads () ↔ Acc.read ∈ as := by
    rw [h]
    simp only [Event.Reads]
    exact ⟨fun ⟨x, hx, hx'⟩ => (show x = Acc.read from hx') ▸ hx, fun hx => ⟨_, hx, rfl⟩⟩
  rw [hrd]
  simp only [evAt, hσ, Event.step.injEq] at h
  obtain ⟨-, hq, hy⟩ := h
  by_cases h0 : (run p σ j).pc a = 0
  · rw [req, ite_eq_left h0] at hq
    cases hq
    rcases hr : role p a with _ | _
    · have hy' : y = none := by rw [← hy, reply, ite_eq_right (by simp [hr])]
      refine ⟨by simp [hy', first, hr], fun hx => ?_⟩
      simp [first, hr] at hx
    · have hy' : y = some (run p σ j).flag := by rw [← hy, reply, ite_eq_left ⟨h0, hr⟩]
      refine ⟨by simp [hy', first, hr], fun _ => ?_⟩
      cases hf : (run p σ j).flag
      · refine .inr ⟨rfl, fun i ⟨_, _, b, hb, hb'⟩ => ?_⟩
        rw [hσ, Option.some_inj] at hb
        subst hb
        rw [reply, ite_eq_left ⟨h0, hr⟩, hf] at hb'
        exact nomatch hb'
      · obtain ⟨i, hi, hst⟩ := flag_stored p σ j hf
        exact .inl ⟨rfl, i, hi, hi, hst, a, hσ, by rw [reply, ite_eq_left ⟨h0, hr⟩, hf]⟩
  · rw [req, ite_eq_right h0] at hq
    exact nomatch hq

/-- **Every write stores `true`** (for every event of `vocab`, location and value): the store is
the only access that writes, and it writes `true`. -/
theorem writes_true {e : Event vocab} {ℓ : Unit} {v : Bool} (h : e.Writes ℓ v) : v = true := by
  unfold Event.Writes at h
  split at h
  · obtain ⟨x, -, hx⟩ := h
    change (if x = Acc.store then some true else none) = some v at hx
    split at hx
    · exact (Option.some_inj.mp hx).symm
    · exact nomatch hx
  · exact h.elim

/-- **A program has at most one producer** (for every program and two threads). -/
theorem producer_unique (p : Prog) {a b : Fin 2} (ha : role p a = .producer)
    (hb : role p b = .producer) : a = b := by
  revert a b
  cases p <;> decide

/-- **A store moves its thread off its first instruction** (for every program, schedule, index and
thread): a step of `a` at `i` whose request is the store is a producer's, at program counter `0`,
and after it `a`'s program counter is `1`. -/
theorem store_step {p : Prog} {σ : ℕ → Option (Fin 2)} {i : ℕ} {a : Fin 2} (hσ : σ i = some a)
    (hq : req p a (run p σ i) = .access [Acc.store]) :
    role p a = .producer ∧ (run p σ i).pc a = 0 ∧ (run p σ (i + 1)).pc a = 1 := by
  have h0 : (run p σ i).pc a = 0 := by
    by_contra h
    rw [req, ite_eq_right h] at hq
    exact nomatch hq
  have hr : role p a = .producer := by
    rw [req, ite_eq_left h0] at hq
    unfold first at hq
    cases hr : role p a with
    | producer => rfl
    | consumer => rw [hr] at hq; exact nomatch hq
  refine ⟨hr, h0, ?_⟩
  simp [run, hσ, step, h0, hr, St.set]

/-- **A thread off its first instruction never returns to it** (for every program, schedule,
thread and indices `i ≤ k`): a step of the thread at program counter `1` or `2` sets it to `2`,
and a step of the other thread leaves it (`step_pc_ne`). -/
theorem run_pc_ne_zero {p : Prog} {σ : ℕ → Option (Fin 2)} {a : Fin 2} {i : ℕ}
    (h : (run p σ i).pc a ≠ 0) : ∀ k, i ≤ k → (run p σ k).pc a ≠ 0 := by
  intro k hk
  induction k, hk using Nat.le_induction with
  | base => exact h
  | succ k _ ih =>
    rcases hσ : σ k with _ | b
    · simpa only [run, hσ] using ih
    · simp only [run, hσ]
      by_cases hb : a = b
      · subst hb
        simp [step, ih, St.set]
      · rw [step_pc_ne p hb]
        exact ih

/-- **A read has at most one store to read from** (for every program, schedule and indices): `rfAt p σ i j` and `rfAt p σ i' j` give `i = i'`, since a program has at most one
producer (`producer_unique`) and it stores once: its program counter leaves `0` at its store
(`store_step`) and never returns (`run_pc_ne_zero`). -/
theorem rfAt_unique {p : Prog} {σ : ℕ → Option (Fin 2)} {i i' j : ℕ} (h : rfAt p σ i j)
    (h' : rfAt p σ i' j) : i = i' := by
  obtain ⟨-, ⟨a, ha, hq⟩, -⟩ := h
  obtain ⟨-, ⟨a', ha', hq'⟩, -⟩ := h'
  obtain ⟨hr, h0, h1⟩ := store_step ha hq
  obtain ⟨hr', h0', h1'⟩ := store_step ha' hq'
  obtain rfl := producer_unique p hr hr'
  rcases Nat.lt_trichotomy i i' with hlt | heq | hlt
  · exact absurd h0' (run_pc_ne_zero (by rw [h1]; exact one_ne_zero) i' hlt)
  · exact heq
  · exact absurd h0 (run_pc_ne_zero (by rw [h1']; exact one_ne_zero) i hlt)

/-- **The steps of a schedule get the replies that `rfAt` gives** (for every program, schedule and
launch): the events of `σ`'s steps, in program order within a
thread by index, with reads-from `rfAt`, satisfy `ReadsFrom`: a read's store comes before it, and
it is the read's one source (`rfAt_unique`). -/
theorem evAt_readsFrom (p : Prog) (σ : ℕ → Option (Fin 2)) (L : Launch) :
    ReadsFrom sem p L (fun e : {i // σ i ≠ none} => evAt p σ e.1)
      (fun e e' => e.1 < e'.1 ∧ σ e.1 = σ e'.1) (fun e e' _ => rfAt p σ e.1 e'.1) := by
  refine ⟨fun w e ⟨⟩ h => ⟨⟨true, (rfAt_stores_reads h).1⟩, (rfAt_stores_reads h).2, fun he => ?_,
    fun hpo => lt_asymm h.1 hpo.1⟩, fun e a as y he => ?_⟩
  · subst he
    exact lt_irrefl _ h.1
  obtain ⟨hy, hr⟩ := evAt_reply he
  refine ⟨fun _ => (run p σ e.1).flag, hy, fun ℓ hℓ => ?_⟩
  rcases hr hℓ with ⟨hf, i, hi, hrf⟩ | ⟨hf, hn⟩
  · have hσi : σ i ≠ none := by
      obtain ⟨-, ⟨b, hb, -⟩, -⟩ := hrf
      simp [hb]
    refine .inl ⟨⟨i, hσi⟩, hrf, ?_, fun w' v hw' hwv =>
      ⟨Subtype.ext (rfAt_unique hw' hrf), (writes_true hwv).trans hf.symm⟩⟩
    simp only [hf]
    exact (rfAt_stores_reads hrf).1
  · exact .inr ⟨fun w hw => absurd hw (hn w.1), hf⟩

/-- **The machine execution of the schedule `σ` of `p`** at the launch `L`, which it does not
read: its events are the steps of `σ`, the indices `i` with `σ i ≠ none`, the one at `i` being
`evAt p σ i`; program order relates two steps of one thread in index order; a step whose reply is
`true` reads from every earlier store (`rfAt`; there is at most one, `rfAt_unique`: the one
producer stores once); coherence is empty; no synchronization instance matches an event, no job
lands, and every float event returns `()`. Its events follow `sem` (`evAt_follows`), since `σ` is
generated (`hg`, found by `assumption` where omitted), and their replies are the flag's values that
reads-from gives (`evAt_readsFrom`). -/
def toExec (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (hg : Gen p σ := by assumption) :
    Exec sem p L where
  E := {i // σ i ≠ none}
  ev e := evAt p σ e.1
  po e e' := e.1 < e'.1 ∧ σ e.1 = σ e'.1
  rf e e' _ := rfAt p σ e.1 e'.1
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := evAt_follows hg L
  readsFrom := evAt_readsFrom p σ L

/-- `a` is done in the machine execution `X` of `p` (`machineSpace`'s `done`,
GPUCore/Progress.lean): it has an exit event that comes after each of its other events in program
order. -/
def MDone {p : Prog} {L : Launch} (X : Exec sem p L) (a : Fin 2) : Prop :=
  ∃ e r, X.ev e = .step a .exit r ∧ ∀ e', (X.ev e').agent? = some a → e' = e ∨ X.po e' e

/-- **The observations of the machine executions of `p`**: no thread is blocked (there are no
blocking waits); a thread is launchable when it has no event and every thread it depends on
(`Generated.deps`) is done (`MDone`); the run is complete when both threads are done (there are no
jobs); no run is mixed-size; every run keeps frozen reads; the counted steps are the number of
events (`ENat.card`), which bounds the agents' events (`ENat.card_le_card_of_injective`); every launch's resource world is closed; at a prefix, a thread is runnable
when it has an event there and no exit event there, and launchable when it has no event there and
every thread it depends on has an exit event there; both threads are device threads; the one word
is the flag, of the class `p`, on device memory, awaited when a read event occurs; `co ∪ fr` on it
is prefix-finite (a premise, as in `gen`); no float is decoded (`FloatDecode.rejectAll`, which
rejects every float event) and every run is admitted otherwise, so, as `sem` requests no float,
every run is numerically admissible (`mspace_admissible`); no events conflict or overlap
partially. -/
noncomputable abbrev mobs (p : Prog) : MachineObs sem p where
  blocked _ _ := False
  launchable X a := (¬ ∃ e, (X.ev e).agent? = some a) ∧ ∀ b, deps p a b → MDone X b
  complete X := ∀ a, MDone X a
  mixedSize _ := False
  frozenKept _ := True
  countedSteps X := ENat.card X.E
  card_le_countedSteps _ := ENat.card_le_card_of_injective Subtype.val_injective
  resClosed _ := True
  prefixRunnable {_ X} P a :=
    (∃ e ∈ P.1, (X.ev e).agent? = some a) ∧ ¬ ∃ e ∈ P.1, ∃ r, X.ev e = .step a .exit r
  prefixLaunchable {_ X} P a := (¬ ∃ e ∈ P.1, (X.ev e).agent? = some a) ∧
    ∀ b, deps p a b → ∃ e ∈ P.1, ∃ r, X.ev e = .step b .exit r
  device _ := True
  Word := Unit
  WordClass := Prog
  awaited X _ := ∃ e a r, X.ev e = .step a (.access [Acc.read]) r
  memKind _ _ := .device
  wordClass _ _ := p
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- The execution space of the machine executions of `p`: `machineSpace sem p (mobs p)`. -/
noncomputable abbrev mspace (p : Prog) : ExecSpace := machineSpace sem p (mobs p)

/-- **`sem` requests no float** (for every program, state, reply, next state, key and operands):
its steps are accesses, exits and faults. -/
theorem sem_step_ne_float (p : Prog) (s : sem.TState) (y : Option vocab.Reply) (s' : sem.TState)
    (k : vocab.OpKey) (args : List vocab.Word) : sem.step p s y ≠ .ok (s', .float k args) := by
  intro h
  simp only [sem] at h
  repeat' split at h
  all_goals cases h

/-- **What `mobs p` admits (audit GPU-05's rest; every program, launch, rules and execution).**
`mspace p` admits every machine execution of `p`: `mobs p` admits every one, and `sem` requests no
float (`sem_step_ne_float`), so no event is a float event for `FloatDecode.rejectAll` to reject
(`Exec.admittedBy_of_noFloatStep`). -/
theorem mspace_admissible (p : Prog) {L : Launch} (N : NumRules) (X : Exec sem p L) :
    (mspace p).admissible N X :=
  ⟨trivial, Exec.admittedBy_of_noFloatStep _ N X (sem_step_ne_float p)⟩

/-- **Regression (audit GPU-05; every program and decoding).** `mobs p` admits every run
(`admissible _ _ := True`), so it is sound for a decoding only if that decoding admits every
machine execution of `p` (`MachineObs.admissionSound_iff_of_true`); the decoded observations
`(mobs p).withAdmittedBy D` are sound (`MachineObs.withAdmittedBy_admissionSound`). -/
example (p : Prog) (D : FloatDecode vocab) :
    ((mobs p).AdmissionSound D ↔ ∀ {L} (N : NumRules) (X : Exec sem p L), X.AdmittedBy D N) ∧
      ((mobs p).withAdmittedBy D).AdmissionSound D :=
  ⟨(mobs p).admissionSound_iff_of_true D fun _ _ => trivial,
    (mobs p).withAdmittedBy_admissionSound D⟩

/-- `machineSpace_admittedBy` at `(mobs p).withAdmittedBy D` (every program, launch, decoding,
rules and execution; audit GPU-05): an execution its admission admits is admitted by `D`. -/
example (p : Prog) (D : FloatDecode vocab) {L : Launch} {N : NumRules} {X : Exec sem p L}
    (h : (machineSpace sem p ((mobs p).withAdmittedBy D)).admissible N X) : X.AdmittedBy D N :=
  machineSpace_admittedBy _ D ((mobs p).withAdmittedBy_admissionSound D) h

/-- **The counted steps of a machine execution of a schedule are its agents' events**
(for every program, launch and generated schedule): every event of `toExec p L σ`
is a step of a thread (`agent_evAt`), so the bound `MachineObs.card_le_countedSteps` is an
equality, and both are the number of steps of `σ`. -/
theorem toExec_card_agentEvents {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    ENat.card {e // ((toExec p L σ).ev e).agent?.isSome} =
      (mspace p).countedSteps (toExec p L σ) :=
  ENat.card_congr (Equiv.subtypeUnivEquiv fun e => by
    show (evAt p σ e.1).agent?.isSome = true
    rw [agent_evAt]
    exact Option.isSome_iff_ne_none.2 e.2)

/-- The programs whose two threads are of one grid: Device.0 and the two-flag program (Stream.0's
and Stream.1's threads are of two grids, one per stream). -/
abbrev oneGrid (p : Prog) : Prop := p = .device0 ∨ p = .twoFlag

/-- **The CUDA observations of the machine executions of `p`** over `mspace p`: at the launch `L`,
thread `a` is guaranteed progress with thread `b` when they are of one grid (`oneGrid`) and
`L.CoProgress a b` holds, read off the launch as CUDA §5.9.2 says: both are threads of `L`'s grid
and the launch is cooperative or their CTAs (`L.cta`, the linear index divided by the CTA size)
are in one cluster (`L.clusterOf`, the CTA's 3D grid coordinates divided by the cluster's
dimensions); the two threads are the linear indices `0` and `1`; in Stream.0, thread `0`'s block comes first in launch order; the
host synchronizes once and waits until the run completes, so a call is pending at every prefix of
a run in which a thread is not done (HOST-WAIT, read off the events), and it does not poll; no
other process runs; HOST-CFP holds; the dependencies are `Generated.deps`, and a run keeps them
when every thread that has an event has every thread it depends on done (read off the events:
`Exec` orders only the events of one thread, so "before" across threads is read as "in the run");
in one grid, a work-group comes before another in dispatch-and-ID order when its CTA index
`L.cta` is lower (read off the launch), and of the two grids of Stream.0 and Stream.1, thread
`0`'s is the older dispatch; no launch is dispatched in reverse; no class is taken to be a
same-block atomic (as in `genObs`: `co ∪ fr` is prefix-finite, `coFrFinite := True`, and
`mobs p` takes no access to be a device-scope atomic, `MachineObs.atomicAt`, so the same-block
rule, `blockAtomic_meets`, finds no store on the events; audit 106 M6, R107-M2); no word is cross-proxy or special,
and none is taken to meet R-MEMFAIR-XCTA's condition (`xctaWord` is false). Its CTA, store and
waiter observations (`sameCta`, `xctaStore`, `waiter`), which R-MEMFAIR-XCTA alone reads, are
`False`. -/
noncomputable abbrev mcobs (p : Prog) : CudaObs (mspace p) where
  group L a b := oneGrid p ∧ L.CoProgress (Fin.val (n := 2) a) (Fin.val (n := 2) b)
  group_equivalence _ :=
    equivalence_eq_or (fun h => ⟨h.1, h.2.symm⟩) fun h h' => ⟨h.1, h.2.trans h'.2⟩
  before _ a b := p = .stream0 ∧ @Eq (Fin 2) a 0 ∧ @Eq (Fin 2) b 1
  waiting X _ := ¬ ∀ a, MDone X a
  polling _ _ := False
  alone _ := True
  hostCFP _ := True
  depsKept X := ∀ e a b, (X.ev e).agent? = some a → deps p a b → MDone X b
  deps _ := deps p
  idLt L a b := (oneGrid p ∧ L.cta (Fin.val (n := 2) a) < L.cta (Fin.val (n := 2) b)) ∨
    (¬ oneGrid p ∧ @Eq (Fin 2) a 0 ∧ @Eq (Fin 2) b 1)
  reverseDispatch _ := False
  blockAtomic _ := False
  crossProxy _ := False
  special _ := False
  sameCta _ _ _ := False
  xctaStore _ _ _ := False
  waiter _ _ _ := False
  xctaWord _ := False
  xctaWord_meets _ _ _ h := False.elim h
  automatic _ _ := False
  xctaWord_static _ _ _ h := False.elim h
  blockAtomic_static _ _ _ _ h := False.elim h
  blockAtomic_meets _ _ _ h := False.elim h

/-- `genObs` with the co-progress relation of the machine launch `L`: at the program `p`, thread
`a` is guaranteed progress with thread `b` when `p`'s threads are of one grid and `L` relates them
(`Launch.CoProgress`), as in `mcobs p`; every other observation is `genObs`'s. -/
abbrev gobs (L : Launch) : CudaObs gen :=
  { genObs with
    group := fun p a b => oneGrid p ∧ L.CoProgress (Fin.val (n := 2) a) (Fin.val (n := 2) b)
    group_equivalence := fun _ =>
      equivalence_eq_or (fun h => ⟨h.1, h.2.symm⟩) fun h h' => ⟨h.1, h.2.trans h'.2⟩ }

/-- The machine semantics of `p`: the executions of every launch `L` are the machine executions
`toExec p L σ` of the generated runs `σ` of `p` (`Gen p σ`); no race; `genSem`'s rule. -/
noncomputable abbrev msem (p : Prog) : Semantics (mspace p) :=
  { execs := fun L => {X | ∃ σ, ∃ hg : Gen p σ, X = toExec p L σ}, Race := fun _ => False,
    rule := genSem.rule }

/-- The specification of `p` over `mspace p`: it admits the proper launches (`Launch.Proper`: every
extent positive, the cluster dividing the grid) that place the two threads as the
program says, as threads of the grid in one CTA for Device.0 and in different CTAs for the
two-flag program, whatever the cluster and whether or not the launch is cooperative (for Stream.0
and Stream.1, of two grids, every launch); its postcondition is `True`, not every wait blocks, and
the step bound is `0`, which U reads only when every wait blocks. -/
noncomputable abbrev mspec (p : Prog) : Spec (mspace p) :=
  { admits := {L | L.Proper ∧ (oneGrid p → ∀ a : Fin 2, L.InGrid a) ∧ ∀ a b : Fin 2, a ≠ b →
      ((oneGrid p ∧ L.cta a = L.cta b) ↔ p = .device0)},
    Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- The launch of one CTA of two threads on device 0, setting no cluster, with no resources, AMD
data or dependencies: Device.0's launch. -/
def blockL : Launch :=
  { device := 0, grid := Dim3.one, block := ⟨2, 1, 1⟩, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- The launch at which the transfers below pick an execution of `p`: `blockL` (one block of two
threads) for Device.0, `Handoff.twoL` (two blocks of one thread) for the others. -/
def launchOf : Prog → Launch
  | .device0 => blockL
  | _ => twoL

/-- **`mspec p` admits `launchOf p`** (for every program). -/
theorem launchOf_admits (p : Prog) : launchOf p ∈ (mspec p).admits := by
  show (launchOf p).Proper ∧ (oneGrid p → ∀ a : Fin 2, (launchOf p).InGrid a) ∧
    ∀ a b : Fin 2, a ≠ b → ((oneGrid p ∧ (launchOf p).cta a = (launchOf p).cta b) ↔ p = .device0)
  cases p <;> decide

/-- **An admitted launch of Device.0 relates its two threads** (for every program and admitted
launch): when `p` is Device.0, `mspec p` puts both threads in the grid and in one CTA, so
`Launch.coProgress_of_cta_eq` relates them. -/
theorem coProgress_of_admits {p : Prog} {L : Launch} (hL : L ∈ (mspec p).admits) :
    p = .device0 → ∀ a b : Fin 2, a ≠ b → L.CoProgress a b :=
  fun hp a b hab => Launch.coProgress_of_cta_eq (hL.2.1 (.inl hp) a) (hL.2.1 (.inl hp) b)
    ((hL.2.2 a b hab).2 hp).2

/-- **`launchOf p` relates the threads only for Device.0** (for every program): `blockL` puts
Device.0's threads in one CTA, and `twoL` puts the two-flag program's in two CTAs, each its own
cluster, of a launch that is not cooperative. -/
theorem coProgress_launchOf (p : Prog) :
    ∀ a b : Fin 2, oneGrid p ∧ (launchOf p).CoProgress a b → a = b ∨ p = .device0 := by
  cases p <;> decide

/-- **The co-progress relation at an admitted launch** (for every program, admitted launch and
pair of threads): `b` is `a` or guaranteed progress with `a` under `mcobs p` exactly when `b` is
`a`, the program is Device.0 (one CTA), or the program is the two-flag one and the launch relates
`b` to `a` (one cluster, or a cooperative launch); for Stream.0 and Stream.1 only `b = a`. -/
theorem group_iff {p : Prog} {L : Launch} (hL : L ∈ (mspec p).admits) (a b : Fin 2) :
    (b = a ∨ (mcobs p).group L b a) ↔
      (b = a ∨ p = .device0 ∨ (p = .twoFlag ∧ L.CoProgress b a)) := by
  by_cases h : b = a
  · exact iff_of_true (.inl h) (.inl h)
  · refine or_congr Iff.rfl ⟨fun ⟨hg, hc⟩ => ?_, ?_⟩
    · rcases hg with hp | hp
      · exact .inl hp
      · exact .inr ⟨hp, hc⟩
    · rintro (hp | ⟨hp, hc⟩)
      · exact ⟨.inl hp, coProgress_of_admits hL hp b a h⟩
      · exact ⟨.inr hp, hc⟩

/-! ## What the map preserves -/

/-- **The event at `i` is an exit of `a` exactly at a step of `a` past its first instruction**
(for every program, schedule, index and thread). -/
theorem evAt_exit_iff (p : Prog) (σ : ℕ → Option (Fin 2)) (i : ℕ) (a : Fin 2) :
    (∃ r, evAt p σ i = .step a .exit r) ↔ σ i = some a ∧ (run p σ i).pc a ≠ 0 := by
  rcases h : σ i with _ | b
  · simp [evAt, h]
  · by_cases hp : (run p σ i).pc b = 0
    · simp [evAt, h, req, hp]
      rintro rfl
      exact hp
    · simp [evAt, h, req, hp]
      rintro rfl
      exact hp

/-- **A thread has exited exactly after a step past its first instruction** (for every program,
schedule, thread and step count): `a`'s program counter is `2` after `i` steps exactly when some
step `j < i` is `a`'s, from a program counter other than `0`. -/
theorem run_pc_two_iff (p : Prog) (σ : ℕ → Option (Fin 2)) (a : Fin 2) :
    ∀ i, (run p σ i).pc a = 2 ↔ ∃ j < i, σ j = some a ∧ (run p σ j).pc a ≠ 0
  | 0 => by simp [run, St.init]
  | i + 1 => by
    have ih := run_pc_two_iff p σ a i
    have split : (∃ j < i + 1, σ j = some a ∧ (run p σ j).pc a ≠ 0) ↔
        (∃ j < i, σ j = some a ∧ (run p σ j).pc a ≠ 0) ∨
          (σ i = some a ∧ (run p σ i).pc a ≠ 0) := by
      constructor
      · rintro ⟨j, hj, h⟩
        rcases Nat.lt_succ_iff_lt_or_eq.1 hj with hj | rfl
        · exact .inl ⟨j, hj, h⟩
        · exact .inr h
      · rintro (⟨j, hj, h⟩ | h)
        · exact ⟨j, by omega, h⟩
        · exact ⟨i, by omega, h⟩
    rw [split, ← ih]
    rcases hσ : σ i with _ | b
    · simp [run, hσ]
    · simp only [run, hσ]
      by_cases hab : a = b
      · subst hab
        rw [step_pc_self]
        constructor
        · exact fun h => .inr ⟨rfl, h⟩
        · rintro (h | ⟨-, h⟩)
          · rw [h]
            decide
          · exact h
      · rw [step_pc_ne p hab]
        simp [Ne.symm hab]

/-- `Exec.acyclic_of_time` at the machine execution of a run (every program, launch and generated
run): a need goes from an earlier step to a later one. -/
theorem toExec_acyclic {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    (toExec p L σ).Acyclic :=
  (toExec p L σ).acyclic_of_time (fun e => e.1) fun e₁ e₂ h => by
    rcases h with h | ⟨hk, -⟩ | ⟨_, h⟩
    · exact h.1
    · exact absurd hk (evAt_ne_kill p σ e₂.2)
    · exact h.1

/-- The cut of the machine execution of a run made of the steps before `i` (every program, launch,
generated run and `i`): a read reads from an earlier step (`rfAt`),
and no event needs itself (`toExec_acyclic`). -/
def toExecCut {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) (i : ℕ) :
    MachineCut (toExec p L σ) :=
  ⟨⟨{e | e.1 < i}, (Set.finite_Iio i).preimage Subtype.val_injective.injOn,
    fun _ e' h h' => h.elim (fun h => lt_trans h.1 h') fun hk =>
      absurd hk (evAt_ne_kill p σ e'.2)⟩, fun _ _ _ h h' => lt_trans h.1 h',
    fun e _ => toExec_acyclic hg L e⟩

/-- Every event of the machine execution of a run lies in a cut (every program, launch, generated
run and event): the steps up to it (`toExecCut`). So `machineSpace` reads all its
events (`machineSpace_reads_of_reached`). -/
theorem toExec_reached {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch)
    (e : (toExec p L σ).E) : Replay.Reached (toExec p L σ).PoKillRf e :=
  (toExecCut hg L (e.1 + 1)).reached (Nat.lt_succ_self _)

/-- **Having an event is having a step** (for every program, launch, schedule and thread): `a` has
an event in `toExec p L σ` exactly when it has a step in `σ`. -/
theorem toExec_exists_ev (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (a : Fin 2)
    (hg : Gen p σ := by assumption) :
    (∃ e, ((toExec p L σ).ev e).agent? = some a) ↔ gen.started (L := p) σ a := by
  show (∃ e : {i // σ i ≠ none}, (evAt p σ e.1).agent? = some a) ↔ ∃ i, σ i = some a
  simp only [agent_evAt]
  exact ⟨fun ⟨e, h⟩ => ⟨e.1, h⟩, fun ⟨i, h⟩ => ⟨⟨i, by simp [h]⟩, h⟩⟩

/-- **Started is preserved** (for every program, launch, generated run and thread): `a` has an
event in `toExec p L σ`, which lies in a cut (`toExec_reached`), exactly when it has a step in
`σ` (`toExec_exists_ev`). -/
theorem toExec_started (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (a : Fin 2)
    (hg : Gen p σ := by assumption) :
    (mspace p).started (toExec p L σ) a ↔ gen.started (L := p) σ a :=
  ((machineSpace_reads_of_reached _ (toExec_reached hg L)).1 a).trans (toExec_exists_ev p L σ a)

/-- **Infinite is preserved** (for every program, launch, schedule and thread): `a` has infinitely
many events in `toExec p L σ` exactly when it has infinitely many steps in `σ`. -/
theorem toExec_infinite (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (a : Fin 2)
    (hg : Gen p σ := by assumption) :
    (mspace p).infinite (toExec p L σ) a ↔ gen.infinite (L := p) σ a := by
  refine ((machineSpace_reads_of_reached _ (toExec_reached hg L)).2.2.1 a).trans ?_
  show Infinite {e : {i // σ i ≠ none} // (evAt p σ e.1).agent? = some a} ↔
    {i | σ i = some a}.Infinite
  simp only [agent_evAt]
  rw [← Set.infinite_coe_iff]
  exact Equiv.infinite_iff ⟨fun e => ⟨e.1.1, e.2⟩,
    fun i => ⟨⟨i.1, by simp [show σ i.1 = some a from i.2]⟩, i.2⟩, fun _ => rfl, fun _ => rfl⟩

/-- **`MDone` is having exited** (for every program, launch, generated run and thread): `a` has an
exit event after its other events in `toExec p L σ` exactly when it has exited by some step of
`σ`. -/
theorem toExec_mdone {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) (a : Fin 2) :
    MDone (toExec p L σ) a ↔ gen.done (L := p) σ a := by
  show (∃ e : {i // σ i ≠ none}, ∃ r, evAt p σ e.1 = .step a .exit r ∧
      ∀ e' : {i // σ i ≠ none}, (evAt p σ e'.1).agent? = some a →
        e' = e ∨ (e'.1 < e.1 ∧ σ e'.1 = σ e.1)) ↔ ∃ i, (run p σ i).pc a = 2
  simp only [agent_evAt]
  constructor
  · rintro ⟨e, r, he, -⟩
    exact ⟨e.1 + 1, (run_pc_two_iff p σ a _).2
      ⟨e.1, Nat.lt_succ_self _, (evAt_exit_iff p σ e.1 a).1 ⟨r, he⟩⟩⟩
  · rintro ⟨i, hi⟩
    obtain ⟨j, -, hj, hj'⟩ := (run_pc_two_iff p σ a i).1 hi
    obtain ⟨r, hr⟩ := (evAt_exit_iff p σ j a).2 ⟨hj, hj'⟩
    refine ⟨⟨j, by simp [hj]⟩, r, hr, fun e' he' => ?_⟩
    rcases lt_trichotomy e'.1 j with h | h | h
    · exact .inr ⟨h, he'.trans hj.symm⟩
    · exact .inl (Subtype.ext h)
    · have h2 := (run_pc_two_iff p σ a e'.1).2 ⟨j, h, hj, hj'⟩
      have h3 := (hg.2 e'.1 a he').1
      omega

/-- **Done is preserved** (for every program, launch, generated run and thread): `a`'s exit, after
its other events, lies in a cut (`toExec_reached`), so `a` is done in `toExec p L σ` exactly when
it has exited by some step of `σ` (`toExec_mdone`). -/
theorem toExec_done {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) (a : Fin 2) :
    (mspace p).done (toExec p L σ) a ↔ gen.done (L := p) σ a :=
  ((machineSpace_reads_of_reached _ (toExec_reached hg L)).2.1 a).trans (toExec_mdone hg L a)

/-- **Blocked is preserved** (for every program, launch, schedule and thread): no thread is
blocked on either side. -/
theorem toExec_blocked (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (a : Fin 2)
    (hg : Gen p σ := by assumption) :
    (mspace p).blocked (toExec p L σ) a ↔ gen.blocked (L := p) σ a :=
  Iff.rfl

/-- **Launchable is preserved** (for every program, launch, generated run and thread): `a` has no
event and the threads it depends on are done in `toExec p L σ` exactly when the same holds of
`σ`. -/
theorem toExec_launchable {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch)
    (a : Fin 2) : (mspace p).launchable (toExec p L σ) a ↔ gen.launchable (L := p) σ a :=
  and_congr (not_congr (toExec_exists_ev p L σ a))
    (forall_congr' fun b => imp_congr_right fun _ => toExec_mdone hg L b)

/-- **Infinitely many events are an endless schedule** (for every program, launch and generated
run): `toExec p L σ` has infinitely many events exactly when no entry of `σ` is `none`. -/
theorem toExec_infinite_events {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    Infinite (toExec p L σ).E ↔ gen.infiniteRun (L := p) σ := by
  show Infinite {i // σ i ≠ none} ↔ ∀ i, σ i ≠ none
  constructor
  · intro hinf i hi
    have : Finite {i // σ i ≠ none} :=
      Finite.of_injective (fun e => (⟨e.1, by
        by_contra hle
        exact e.2 (hg.none_of_le hi e.1 (not_lt.1 hle))⟩ : Fin i))
        fun e e' h => Subtype.ext (congrArg Fin.val h)
    exact not_finite {i // σ i ≠ none}
  · intro h
    exact Infinite.of_injective (fun n : ℕ => (⟨n, h n⟩ : {i // σ i ≠ none}))
      fun _ _ e => congrArg Subtype.val e

/-- **The run's infiniteness is preserved** (for every program, launch and generated run): every
event of `toExec p L σ` lies in a cut (`toExec_reached`), so it is an infinite run exactly when no
entry of `σ` is `none` (`toExec_infinite_events`). -/
theorem toExec_infiniteRun {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    (mspace p).infiniteRun (toExec p L σ) ↔ gen.infiniteRun (L := p) σ :=
  (machineSpace_reads_of_reached _ (toExec_reached hg L)).2.2.2.1.trans
    (toExec_infinite_events hg L)

/-- **No machine execution of a schedule is killed** (for every program, launch and schedule): its
events are steps, and none is the kill event. -/
theorem toExec_not_killed (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2))
    (hg : Gen p σ := by assumption) : ¬ (mspace p).killed (toExec p L σ) := by
  rintro ⟨e, he, -⟩
  have h := agent_evAt p σ e.1
  rw [show evAt p σ e.1 = .kill from he] at h
  exact e.2 h.symm

/-- **Completion is preserved** (for every program, launch and generated run): both threads are
done in `toExec p L σ` exactly when both have exited in `σ`. -/
theorem toExec_complete {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    (mspace p).complete (toExec p L σ) ↔ gen.complete (L := p) σ :=
  forall_congr' fun a => toExec_mdone hg L a

/-- **Maximality is preserved** (for every program, launch and generated run): `toExec p L σ` is
maximal in `mspace p` exactly when `σ` is maximal in `gen`. -/
theorem toExec_maximal {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    ExecSpace.Exec.Maximal (S := mspace p) (L := L) (toExec p L σ) ↔
      ExecSpace.Exec.Maximal (S := gen) (L := p) σ :=
  or_congr (toExec_infiniteRun hg L) (or_congr (iff_of_false (toExec_not_killed p L σ) id)
    (forall_congr' fun a => not_congr (and_congr (toExec_started p L σ a)
      (and_congr (not_congr (toExec_infinite p L σ a))
        (and_congr (not_congr (toExec_done hg L a)) Iff.rfl)))))

/-- **Fairness under `cudaStated` is preserved** (for every program, launch and generated run):
`toExec p L σ` is fair under `cudaStated (mcobs p)` exactly when `σ` is fair under
`cudaStated (gobs L)`. Thread fairness corresponds through started, done and infinite, the
co-progress relation being `L`'s on both sides. For the kick,
from left to right a prefix of `i` steps is the machine cut of the events before `i`
(`toExecCut`: a read reads from an earlier step, `rfAt`); from right to left a run
that is not complete and fair does not end (`gen_complete_of_none`), so every machine cut leaves
out an event, which lies in a cut (`toExecCut`). Memory fairness and the environment premises hold on
both sides of every generated run. -/
theorem toExec_fair {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    (cudaStated (mcobs p)).Fair (toExec p L σ) ↔ (cudaStated (gobs L)).Fair (L := p) σ := by
  constructor
  · rintro ⟨-, hf⟩
    obtain ⟨ht, hk, -, -, -⟩ := hf (toExec_not_killed p L σ)
    refine ⟨fun h => h.elim, fun _ => ⟨?_, ?_, fun h => (Bool.false_ne_true h).elim,
      fun _ _ _ => trivial, trivial, gen_depsKept hg⟩⟩
    · rintro a ⟨-, b, hb, -, hba⟩
      rcases ht a ⟨trivial, b, (toExec_started p L σ b).2 hb, trivial, hba⟩
        with h | h | h
      · exact .inl ((toExec_infinite p L σ a).1 h)
      · exact .inr (.inl ((toExec_done hg L a).1 h))
      · exact h.elim
    · rintro i ⟨-, hw⟩ ⟨a, -, hra⟩
      let P : MachineCut (toExec p L σ) := toExecCut hg L i
      have hw' : (mcobs p).waiting (toExec p L σ) P ∨ (mcobs p).polling (toExec p L σ) P := by
        rcases hw with hw | hw
        · exact .inl fun hc => hw ((toExec_complete hg L).1 hc)
        · exact hw.elim
      have hra' : (mspace p).prefixRunnable P a ∨ (mspace p).prefixLaunchable P a := by
        rcases hra with ⟨⟨j, hj, hja⟩, hpc⟩ | ⟨hns, hd⟩
        · refine .inl ⟨⟨⟨j, by simp [hja]⟩, hj, (agent_evAt p σ j).trans hja⟩, ?_⟩
          rintro ⟨e, he, r, her⟩
          exact hpc ((run_pc_two_iff p σ a i).2 ⟨e.1, he, (evAt_exit_iff p σ e.1 a).1 ⟨r, her⟩⟩)
        · refine .inr ⟨fun ⟨e, he, hea⟩ => hns ⟨e.1, he, (agent_evAt p σ e.1).symm.trans hea⟩,
            fun b hb => ?_⟩
          obtain ⟨j, hj, hjb, hjb'⟩ := (run_pc_two_iff p σ b i).1 (hd b hb)
          obtain ⟨r, hr⟩ := (evAt_exit_iff p σ j b).2 ⟨hjb, hjb'⟩
          exact ⟨⟨j, by simp [hjb]⟩, hj, r, hr⟩
      obtain ⟨e, -, -, he, -, -⟩ := hk P ⟨trivial, hw'⟩ ⟨a, trivial, hra'⟩
      exact ⟨e.1, not_lt.1 he, e.2⟩
  · intro hF
    obtain ⟨ht, hk, -, -, -⟩ := hF.2 id
    refine ⟨fun h => absurd h (toExec_not_killed p L σ), fun _ => ⟨?_, ?_,
      fun h => (Bool.false_ne_true h).elim, fun _ _ _ => trivial, trivial, ?_⟩⟩
    · rintro a ⟨-, b, hb, -, hba⟩
      rcases ht a ⟨trivial, b, (toExec_started p L σ b).1 hb, trivial, hba⟩
        with h | h | h
      · exact .inl ((toExec_infinite p L σ a).2 h)
      · exact .inr (.inl ((toExec_done hg L a).2 h))
      · exact h.elim
    · rintro P ⟨-, hw | hw⟩ -
      · have hall : ∀ i, σ i ≠ none := fun i hi =>
          hw fun a => (toExec_mdone hg L a).2 (gen_complete_of_kick hg (hF.2 id).2.1 hi a)
        have : Infinite (toExec p L σ).E := (toExec_infinite_events hg L).2 hall
        obtain ⟨e, he⟩ := P.1.2.1.infinite_compl.nonempty
        obtain ⟨a, ha⟩ := Option.ne_none_iff_exists'.1 e.2
        exact ⟨e, a, (toExecCut hg L (e.1 + 1)).reached (Nat.lt_succ_self _), he,
          (agent_evAt p σ e.1).trans ha, trivial⟩
      · exact hw.elim
    · exact fun e a b he hd => (toExec_mdone hg L b).2
        ⟨e.1, (hg.2 e.1 a ((agent_evAt p σ e.1).symm.trans he)).2 b hd⟩

/-- **Fairness over the machine gives fairness under `cudaStated genObs`** (for every program,
generated run and launch that relates the two threads when the program is Device.0, every
admitted launch among them, `coProgress_of_admits`): `genObs`'s relation, both threads of
Device.0, is contained in `gobs L`'s off the diagonal, so fairness under the larger relation gives
fairness under the smaller one (`cudaStated_fair_of_group`). The converse fails at launches that
relate the two-flag program's threads (one cluster, or a cooperative launch). -/
theorem genObs_fair_of_fair {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) {L : Launch}
    (hL : p = .device0 → ∀ a b : Fin 2, a ≠ b → L.CoProgress a b)
    (h : (cudaStated (mcobs p)).Fair (toExec p L σ)) : (cudaStated genObs).Fair (L := p) σ :=
  cudaStated_fair_of_group (g := (gobs L).group) (hg := (gobs L).group_equivalence)
    (fun a b hp => (em (a = b)).imp_right fun hab => ⟨.inl hp, hL hp a b hab⟩)
    ((toExec_fair hg L).1 h)

/-- **At `launchOf p`, fairness is preserved with `genObs`** (for every program and generated
run): `toExec p (launchOf p) σ` is fair under `cudaStated (mcobs p)` exactly when `σ` is fair
under `cudaStated genObs`; from left to right `genObs_fair_of_fair`, from right to left
`launchOf p` relates no two threads beyond `genObs` (`coProgress_launchOf`). -/
theorem toExec_fair_launchOf (p : Prog) {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) :
    (cudaStated (mcobs p)).Fair (toExec p (launchOf p) σ) ↔
      (cudaStated genObs).Fair (L := p) σ :=
  ⟨genObs_fair_of_fair hg (coProgress_of_admits (launchOf_admits p)), fun h =>
    (toExec_fair hg _).2 (cudaStated_fair_of_group (O := gobs (launchOf p))
      (g := genObs.group) (hg := genObs.group_equivalence) (coProgress_launchOf p) h)⟩

/-- **What the map preserves** (for every program `p`, launch `L` and generated run `σ`): the
machine execution `toExec p L σ` and the run `σ` agree on which threads have started, are done,
are infinite, are blocked (none) and are launchable, on whether the run is infinite, killed
(neither is) and complete, on maximality, and on fairness under `cudaStated`, with `L`'s
co-progress relation on both sides (`gobs L`). -/
theorem toExec_preserves {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch) :
    (∀ a, (mspace p).started (toExec p L σ) a ↔ gen.started (L := p) σ a) ∧
    (∀ a, (mspace p).done (toExec p L σ) a ↔ gen.done (L := p) σ a) ∧
    (∀ a, (mspace p).infinite (toExec p L σ) a ↔ gen.infinite (L := p) σ a) ∧
    (∀ a, (mspace p).blocked (toExec p L σ) a ↔ gen.blocked (L := p) σ a) ∧
    (∀ a, (mspace p).launchable (toExec p L σ) a ↔ gen.launchable (L := p) σ a) ∧
    ((mspace p).infiniteRun (toExec p L σ) ↔ gen.infiniteRun (L := p) σ) ∧
    ((mspace p).killed (toExec p L σ) ↔ gen.killed (L := p) σ) ∧
    ((mspace p).complete (toExec p L σ) ↔ gen.complete (L := p) σ) ∧
    (ExecSpace.Exec.Maximal (S := mspace p) (L := L) (toExec p L σ) ↔
      ExecSpace.Exec.Maximal (S := gen) (L := p) σ) ∧
    ((cudaStated (mcobs p)).Fair (toExec p L σ) ↔ (cudaStated (gobs L)).Fair (L := p) σ) :=
  ⟨toExec_started p L σ, toExec_done hg L, toExec_infinite p L σ, toExec_blocked p L σ,
    toExec_launchable hg L, toExec_infiniteRun hg L, iff_of_false (toExec_not_killed p L σ) id,
    toExec_complete hg L, toExec_maximal hg L, toExec_fair hg L⟩

/-- **The events of each thread follow `sem`** (for every program `p`, launch `L`, generated run
`σ` and thread `a`): `a`'s state before any step is `sem.init`; its state and last reply change
only at its own steps; and at each event of `a` in `toExec p L σ`, the request is the one
`sem.step` issues from `a`'s state and the reply to its last request, `a`'s state moves to the
one `sem.step` returns, and its last reply becomes the event's reply. `evAt_follows`, which
`toExec`'s `follows` field records, states it as `Follows`. -/
theorem toExec_follows_sem {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (L : Launch)
    (a : Fin 2) :
    tstate p σ a 0 = sem.init p L a ∧
    (∀ i, σ i ≠ some a →
      tstate p σ a (i + 1) = tstate p σ a i ∧ lastReply p σ a (i + 1) = lastReply p σ a i) ∧
    ∀ (e : (toExec p L σ).E) q r, (toExec p L σ).ev e = .step a q r →
      sem.step p (tstate p σ a e.1) (lastReply p σ a e.1) = .ok (tstate p σ a (e.1 + 1), q) ∧
        lastReply p σ a (e.1 + 1) = r :=
  ⟨by simp [tstate, run, St.init], tstate_frame p σ a, fun e _ _ he => evAt_step_sem (hg.2 e.1) he⟩

/-! ## Audit GPU-02: a machine-space execution follows its thread semantics

Before the audit, `machineSpace`'s executions were all `Exec I P L`, events and orders with no tie
to `I`, so an exit step showed against a thread semantics whose every step faults
(scratch/s103/a/verify/GPU-02.lean). An execution now follows `I` (`Exec.follows`): against such a
semantics no execution has a step event, so no agent is done (`machineSpace_not_done_of_error`),
for every program, observation, launch and execution. The two semantics below are `sem` with every
step failing: `faultSem` with one fault, `faultSem2` with a fault that depends on the state. -/

/-- `sem` with every step failing with `noRule`. -/
abbrev faultSem : ThreadSem vocab := { sem with step := fun _ _ _ => .error .noRule }

/-- `sem` with every step failing: with `noRule` from the count `0`, with `hazard` otherwise. -/
abbrev faultSem2 : ThreadSem vocab :=
  { sem with step := fun _ t _ => .error (if t.2 = 0 then .noRule else .hazard) }

/-- **Regression (audit GPU-02; every program, observation, launch, execution and agent).** Against
`faultSem`, no agent of a machine-space execution is done. -/
example (p : Prog) (O : MachineObs faultSem p) {L : Launch} (X : (machineSpace faultSem p O).Exec L)
    (a : Fin 2) : ¬ (machineSpace faultSem p O).done X a :=
  machineSpace_not_done_of_error O (fun _ _ => ⟨.noRule, rfl⟩) X a

/-- **Regression (audit GPU-02; every program, observation, launch, execution and agent).** Against
`faultSem2`, no agent of a machine-space execution is done, and no event is an exit step. -/
example (p : Prog) (O : MachineObs faultSem2 p) {L : Launch}
    (X : (machineSpace faultSem2 p O).Exec L) (a : Fin 2) :
    ¬ (machineSpace faultSem2 p O).done X a ∧ ∀ e y, X.ev e ≠ .step a .exit y := by
  have h : ∀ s y, ∃ f, faultSem2.step p s y = .error f := fun _ _ => ⟨_, rfl⟩
  exact ⟨machineSpace_not_done_of_error O h X a, fun e y => Exec.no_step_of_error X h e a .exit y⟩

/-- `Exec.agent_event_unique_of_error` and `Exec.card_agentEvents_le_of_error` at `faultSem2`
(every program, launch and execution): each thread has at most one event, a fault,
so an execution has at most two events of threads. -/
example (p : Prog) {L : Launch} (X : Exec faultSem2 p L) :
    (∀ e e' a, (X.ev e).agent? = some a → (X.ev e').agent? = some a → e = e') ∧
      ENat.card {e // (X.ev e).agent?.isSome} ≤ 2 := by
  have h : ∀ s y, ∃ f, faultSem2.step p s y = .error f := fun _ _ => ⟨_, rfl⟩
  refine ⟨fun _ _ _ he he' => X.agent_event_unique_of_error h he he',
    (X.card_agentEvents_le_of_error h).trans ?_⟩
  show ENat.card (Fin 2) ≤ 2
  simp [ENat.card_eq_coe_fintype_card]

/-- **Regression (audit GPU-02; every program and launch).** The verify file's execution data, one
exit step of thread `0` and no order, does not follow `faultSem`: it is no execution of
`machineSpace faultSem p O`. -/
example (p : Prog) (L : Launch) :
    ¬ Follows faultSem p L (fun _ : Unit => (.step (0 : Fin 2) .exit none : Event vocab))
      (fun _ _ => False) := by
  rintro ⟨t, st, rep, -, -, -, hs, -, -, -⟩
  exact nomatch (hs () 0 .exit none rfl).1

/-! ## Audit 103 F1: replies come from reads-from

Before audit 103, `Follows` left every reply free, so an execution of the two-flag program
could read `true` with no store and then exit (scratch/s104/a/verify/F1.lean, `invented`). An
execution now carries `ReadsFrom` (`Exec.readsFrom`): a read's reply is the value of a write it
reads from, or the initial flag, `false`. Against it no thread of the two-flag program, whose
threads only read, exits (`twoFlag_no_exit`), for every launch and execution; the generated runs'
executions `toExec` keep `toExec_follows_sem` and the verdicts below. -/

/-- **The steps of `sem`** (for every program, state, reply, next state and request): a step keeps
the state's agent, and moves its count from `0` to `1` with the first instruction (`first`), from
`1` to `2` with the exit (a consumer's only after the reply `true`), or keeps it at `1` with a
read. -/
theorem sem_step_ok {p : Prog} {s s' : sem.TState} {y : Option Bool} {r : Request vocab}
    (h : sem.step p s y = .ok (s', r)) :
    s'.1 = s.1 ∧ ((s.2 = 0 ∧ s'.2 = 1 ∧ r = .access [first p s.1]) ∨
      (s.2 = 1 ∧ s'.2 = 2 ∧ r = .exit ∧ (role p s.1 = .consumer → y = some true)) ∨
      (s.2 = 1 ∧ s'.2 = 1 ∧ r = .access [Acc.read])) := by
  obtain ⟨a, c⟩ := s
  obtain ⟨a', c'⟩ := s'
  simp only [sem] at h
  by_cases h0 : c = 0
  · rw [ite_eq_left h0] at h
    cases h
    simp [h0]
  · rw [ite_eq_right h0] at h
    by_cases h1 : c = 1
    · rw [ite_eq_left h1] at h
      rcases hr : role p a with _ | _ <;> rw [hr] at h
      · cases h
        simp [h1]
      · by_cases hy : y = some true
        · rw [ite_eq_left hy] at h
          cases h
          simp [h1, hy]
        · rw [ite_eq_right hy] at h
          cases h
          simp [h1]
    · rw [ite_eq_right h1] at h
      exact nomatch h

/-- **A read of `true` reads from a store of `true`** (for every program, launch and
execution of `sem`): at a step event whose request is accesses and whose reply is `true`, some
event of the execution stores `true` to the flag, since the initial flag is `false`. -/
theorem store_of_reply_true {p : Prog} {L : Launch} (X : Exec sem p L) {e : X.E} {a : Fin 2}
    {as : List Acc} (he : X.ev e = .step a (.access as) (some true)) :
    ∃ w, (X.ev w).Writes () true := by
  obtain ⟨val, hy, hv⟩ := X.readsFrom.2 e a as (some true) he
  change some true = (if Acc.read ∈ as then some (val ()) else none) at hy
  have hr : Acc.read ∈ as := by
    by_contra hr
    rw [ite_eq_right hr] at hy
    exact nomatch hy
  rw [ite_eq_left hr, Option.some_inj] at hy
  have hreads : (X.ev e).Reads () := by
    rw [he]
    simp only [Event.Reads]
    exact ⟨Acc.read, hr, rfl⟩
  rcases hv () hreads with ⟨w, -, hw, -⟩ | ⟨-, h⟩
  · exact ⟨w, hy ▸ hw⟩
  · exact nomatch (hy.trans h : true = false)

/-- **A consumer exits only after a store of `true`** (for every program, launch
and execution of `sem`, by `Exec.step_inv`): at an exit event of a consumer, some event of the
execution stores `true` to the flag. The invariant: a thread at a count below `2` whose last reply
is `true` has read it from a store. -/
theorem consumer_exit_store {p : Prog} {L : Launch} (X : Exec sem p L) {e : X.E} {a : Fin 2}
    {y : Option Bool} (he : X.ev e = .step a .exit y) (hc : role p a = .consumer) :
    ∃ w, (X.ev w).Writes () true := by
  have hs : ∀ e a r y s y₀ s', X.ev e = .step a r y →
      (s.1 = a ∧ (s.2 ≤ 1 → y₀ = some true → ∃ w, (X.ev w).Writes () true)) →
      sem.step p s y₀ = .ok (s', r) →
      s'.1 = a ∧ (s'.2 ≤ 1 → y = some true → ∃ w, (X.ev w).Writes () true) := by
    intro e a r y s y₀ s' he hq hst
    obtain ⟨hs1, h⟩ := sem_step_ok hst
    refine ⟨hs1.trans hq.1, fun hle hy => ?_⟩
    subst hy
    rcases h with ⟨-, -, rfl⟩ | ⟨-, h2, -⟩ | ⟨-, -, rfl⟩
    · exact store_of_reply_true X he
    · omega
    · exact store_of_reply_true X he
  obtain ⟨s, y₀, ⟨hsa, hq⟩, hstep, -⟩ := X.step_inv
    (fun a s y => s.1 = a ∧ (s.2 ≤ 1 → y = some true → ∃ w, (X.ev w).Writes () true))
    (fun _ => ⟨rfl, fun _ h => nomatch h⟩) hs (show (X.ev e).agent? = some a by rw [he]; rfl)
  obtain ⟨s', hst⟩ := hstep .exit y he
  obtain ⟨-, h | h | h⟩ := sem_step_ok hst
  · exact nomatch h.2.2
  · exact hq h.1.le (h.2.2.2 (hsa ▸ hc))
  · exact nomatch h.2.2

/-- **Regression (every launch and execution of `sem` at the two-flag program).**
No event of an execution of the two-flag program is an exit: both threads are consumers, so an
exit would need a store of `true` (`consumer_exit_store`), and every request of the two-flag
program is a read or the exit. So no thread is done in `mspace .twoFlag`; the verify file's
`invented`, a read of thread `0` replied `true` with no write and then its exit, is no
execution. -/
theorem twoFlag_no_exit {L : Launch} (X : Exec sem .twoFlag L) (e : X.E) (a : Fin 2)
    (y : Option Bool) : X.ev e ≠ .step a .exit y := by
  intro he
  obtain ⟨w, hw⟩ := consumer_exit_store X he rfl
  cases hev : X.ev w with
  | step b r y' =>
    rw [hev] at hw
    obtain ⟨s, y₀, s', hs⟩ := X.exists_step_ok hev
    obtain ⟨-, h⟩ := sem_step_ok hs
    rcases h with ⟨-, -, rfl⟩ | ⟨-, -, rfl, -⟩ | ⟨-, -, rfl⟩ <;>
      simp [Event.Writes, first, role] at hw
  | fault b f => rw [hev] at hw; exact hw
  | kill => rw [hev] at hw; exact hw

/-- `twoFlag_no_exit`'s corollary: no thread of the two-flag program is done in any execution
(every launch and execution). -/
example {L : Launch} (X : (mspace .twoFlag).Exec L) (a : Fin 2) : ¬ (mspace .twoFlag).done X a :=
  fun ⟨e, r, he, _⟩ => twoFlag_no_exit X e a r he

/-- **Regression (every launch).** The verify file's `invented` events, a read of
thread `0` replied `true` and then its exit, with no reads-from, do not satisfy `ReadsFrom`: the
read reads from no write, so its reply is the initial flag, `false`. -/
example (L : Launch) :
    ¬ ReadsFrom sem .twoFlag L (fun i : Fin 2 => if i = 0 then
      (.step 0 (.access [Acc.read]) (some true) : Event vocab) else .step 0 .exit none)
      (fun i j => i < j) (fun _ _ _ => False) := by
  rintro ⟨-, h⟩
  obtain ⟨val, hy, hv⟩ := h 0 0 [Acc.read] (some true) rfl
  change some true = (if Acc.read ∈ [Acc.read] then some (val ()) else none) at hy
  rw [ite_eq_left (List.mem_singleton_self _)] at hy
  rcases hv () (show ∃ x ∈ [Acc.read], () ∈ vocab.reads x from
      ⟨Acc.read, List.mem_singleton_self _, rfl⟩) with ⟨_, hw, -, -⟩ | ⟨-, h0⟩
  · exact hw
  · exact nomatch ((Option.some_inj.mp hy).trans h0 : true = false)

/-- `Exec.step_inv` at `sem` (for every program, launch, execution and event of a thread): every
event of thread `a` is taken from a state of `a`. -/
example {p : Prog} {L : Launch} (X : Exec sem p L) {e : X.E} {a : Fin 2}
    (he : (X.ev e).agent? = some a) : ∃ s y₀, s.1 = a ∧
      (∀ r y, X.ev e = .step a r y → ∃ s', sem.step p s y₀ = .ok (s', r)) ∧
      ∀ f, X.ev e = .fault a f → sem.step p s y₀ = .error f :=
  X.step_inv (fun a s _ => s.1 = a) (fun _ => rfl)
    (fun _ _ _ _ _ _ _ _ hq hst => (sem_step_ok hst).1.trans hq) he

/-- `store_of_reply_true` at the machine execution of `ctaRun`: no step of it reads `true`, since
its one producer's store is the only store and thread `1`, the reader, never steps. Here in the
contrapositive: an event replied `true` would give a store. -/
example (e : (toExec .stream0 blockL ctaRun ctaRun_gen).E) (a : Fin 2) (as : List Acc)
    (he : (toExec .stream0 blockL ctaRun ctaRun_gen).ev e = .step a (.access as) (some true)) :
    ∃ w, ((toExec .stream0 blockL ctaRun ctaRun_gen).ev w).Writes () true :=
  store_of_reply_true _ he

/-! ## The verdicts over the machine -/

/-- **Termination transfers** (for every program `p`): `p` terminates under `cudaStated (mcobs p)`
over its machine executions at every admitted launch exactly when it terminates under
`cudaStated genObs` over its generated runs; from left to right at `launchOf p`. -/
theorem terminates_machine_iff (p : Prog) :
    Terminates (msem p) (mspec p) (cudaStated (mcobs p)) ↔
      Terminates genSem (genSpec p) (cudaStated genObs) := by
  constructor
  · rintro ⟨-, h⟩
    refine ⟨trivial, ?_⟩
    rintro _ rfl σ hg hm hf
    have hg : Gen _ σ := hg
    exact (toExec_complete hg _).1 (h _ (launchOf_admits _) _ ⟨σ, hg, rfl⟩
      ((toExec_maximal hg _).2 hm) ((toExec_fair_launchOf _ hg).2 hf))
  · rintro ⟨-, h⟩
    refine ⟨trivial, ?_⟩
    rintro L hL _ ⟨σ, hg, rfl⟩ hm hf
    exact (toExec_complete hg L).2
      (h p rfl σ hg ((toExec_maximal hg L).1 hm) (genObs_fair_of_fair hg (coProgress_of_admits hL) hf))

/-- **Hangs transfer** (for every program `p`): `p` hangs under `cudaStated (mcobs p)` over its
machine executions exactly when it hangs under `cudaStated genObs` over its generated runs; the
witness is the generated run's machine execution, at `launchOf p` from right to left. -/
theorem hangs_machine_iff (p : Prog) :
    Hangs (msem p) (mspec p) (cudaStated (mcobs p)) ↔
      Hangs genSem (genSpec p) (cudaStated genObs) := by
  constructor
  · rintro ⟨L, hL, _, ⟨σ, hg, rfl⟩, hm, hf, hc, -⟩
    exact ⟨p, rfl, σ, hg, (toExec_maximal hg L).1 hm,
      genObs_fair_of_fair hg (coProgress_of_admits hL) hf,
      fun h => hc ((toExec_complete hg L).2 h), id⟩
  · rintro ⟨_, rfl, σ, hg, hm, hf, hc, -⟩
    have hg : Gen _ σ := hg
    exact ⟨_, launchOf_admits _, _, ⟨σ, hg, rfl⟩, (toExec_maximal hg _).2 hm,
      (toExec_fair_launchOf _ hg).2 hf, fun h => hc ((toExec_complete hg _).1 h),
      toExec_not_killed _ _ _⟩

/-- **Device.0 terminates under `cudaStated` over its machine executions** (one program, every
generated run at every launch): `device0_terminates_gen` through `terminates_machine_iff`. -/
theorem device0_terminates_machine :
    Terminates (msem .device0) (mspec .device0) (cudaStated (mcobs .device0)) :=
  (terminates_machine_iff _).2 device0_terminates_gen

/-- **Stream.1 terminates under `cudaStated` over its machine executions** (one program, every
generated run at every launch): `stream1_terminates_gen` through `terminates_machine_iff`. -/
theorem stream1_terminates_machine :
    Terminates (msem .stream1) (mspec .stream1) (cudaStated (mcobs .stream1)) :=
  (terminates_machine_iff _).2 stream1_terminates_gen

/-- **Stream.0 hangs under `cudaStated` over its machine executions** (one example: the machine
execution of `s0Hang` at `twoL`): `stream0_hangs_gen` through `hangs_machine_iff`. -/
theorem stream0_hangs_machine :
    Hangs (msem .stream0) (mspec .stream0) (cudaStated (mcobs .stream0)) :=
  (hangs_machine_iff _).2 stream0_hangs_gen

/-- **The two-flag deadlock hangs under `cudaStated` over its machine executions** (one example:
the machine execution of `twoFlagRun` at `twoL`): `twoFlag_hangs_gen` through
`hangs_machine_iff`. -/
theorem twoFlag_hangs_machine :
    Hangs (msem .twoFlag) (mspec .twoFlag) (cudaStated (mcobs .twoFlag)) :=
  (hangs_machine_iff _).2 twoFlag_hangs_gen

/-- **The verdict of every program over its machine executions** (for every program `p` of the
four): `p` terminates under `cudaStated (mcobs p)` exactly when it is Device.0 or Stream.1
(`gen_terminates_iff` through `terminates_machine_iff`). -/
theorem machine_terminates_iff (p : Prog) :
    Terminates (msem p) (mspec p) (cudaStated (mcobs p)) ↔ p = .device0 ∨ p = .stream1 :=
  (terminates_machine_iff p).trans (gen_terminates_iff p)

/-! ## Design test 1 over machine executions: the launch decides -/

/-- The schedule in which thread `0` steps forever and thread `1` never does. -/
def spin0 : ℕ → Option (Fin 2) := fun _ => some 0

/-- In `spin0`, Device.0's state never changes: thread `0`, its consumer, reads `false` at every
step, since thread `1`, its producer, never stores. -/
theorem run_spin0 : ∀ i, run .device0 spin0 i = .init
  | 0 => rfl
  | i + 1 => by simp only [run, spin0, run_spin0 i]; rfl

/-- **`spin0` is a generated run of Device.0** (one schedule): it has no empty entry, and at each
entry thread `0`, Device.0's consumer, is at its read (the state never changes, `run_spin0`) and
depends on no thread. -/
theorem gen_spin0 : Gen .device0 spin0 :=
  ⟨fun _ h => absurd h (by simp [spin0]), fun i a h => by
    obtain rfl : a = 0 := (Option.some.inj h).symm
    rw [run_spin0]
    exact ⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩⟩

/-- The specification of Device.0's code over `mspace .device0` that admits the proper launches
(`Launch.Proper`) whose grid holds both its threads (`Launch.InGrid`) and that place them in different CTAs (`Launch.cta`):
`twoL`, two one-thread CTAs that are each their own cluster, and also `Handoff.oneL` (the two CTAs
in one cluster) and `coopL` (a cooperative launch), at which `spin0` is not fair
(`spin0_not_fair`); its postcondition is `True`, not every wait blocks, and the step bound is `0`,
which U reads only when every wait blocks. -/
noncomputable abbrev spinSpec : Spec (mspace .device0) :=
  { admits := {L | L.Proper ∧ (∀ a : Fin 2, L.InGrid a) ∧ L.cta 0 ≠ L.cta 1},
    Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- `spinSpec` admits `twoL`: it is proper, its grid holds threads `0` and `1`, and they are in
CTAs `0` and `1`. -/
theorem twoL_mem_spinSpec : twoL ∈ spinSpec.admits :=
  (by decide : twoL.Proper ∧ (∀ a : Fin 2, twoL.InGrid a) ∧ twoL.cta 0 ≠ twoL.cta 1)

/-- `twoL` with a grid of one one-thread CTA: proper, with threads `0` and `1` in different CTAs
(`Launch.cta 1 = 1`), but thread `1` is not a thread of its grid. -/
def soloL : Launch := { twoL with grid := Dim3.one }

/-- **Audit 104 F10's regression**: `spinSpec` does not admit `soloL`, a proper launch whose
threads `0` and `1` are in different CTAs, since thread `1` is not in its grid; before round 105
`spinSpec` asked only properness and different CTAs, which `soloL` has. -/
example : soloL.Proper ∧ soloL.cta 0 ≠ soloL.cta 1 ∧ ¬ soloL.InGrid 1 ∧
    soloL ∉ spinSpec.admits :=
  ⟨by decide, by decide, by decide, fun h => absurd (h.2.1 1) (by decide)⟩

/-- **A permitted infinite spinner starving another cluster** (design test 1 over machine
executions, one example): Device.0's code at `twoL`, which puts its two threads in two CTAs, each
its own cluster. In the machine execution of `spin0`, thread `0` spins forever on the flag and
thread `1`, of the other cluster, never starts while the host waits. It is maximal (infinite),
fair under `cudaStated (mcobs .device0)` (the co-progress relation read off `twoL`, two CTAs in
two clusters of a launch that is not cooperative, does not relate thread `1` to thread `0`, so
only thread `0` is guaranteed, and it supplies the kick's later device steps), neither complete
nor killed. At a launch of one CTA of both threads, Device.0 terminates instead
(`device0_terminates_machine`); at a launch relating the threads otherwise (one cluster, or a
cooperative launch), `spin0` is not fair (`spin0_not_fair`). -/
theorem spinner_hangs_machine : Hangs (msem .device0) spinSpec (cudaStated (mcobs .device0)) := by
  have hg := gen_spin0
  have hinf : ∀ i, spin0 i ≠ none := fun i => by simp [spin0]
  refine ⟨twoL, twoL_mem_spinSpec, _, ⟨spin0, hg, rfl⟩,
    .inl ((toExec_infiniteRun hg twoL).2 hinf), ⟨fun h => absurd h (toExec_not_killed _ _ _),
      fun _ => ⟨?_, ?_, fun h => (Bool.false_ne_true h).elim, fun _ _ _ => trivial, trivial,
        fun _ _ _ _ hd => absurd hd.1 (by decide)⟩⟩, fun hc => ?_, toExec_not_killed _ _ _⟩
  · rintro a ⟨-, b, hb, -, hba⟩
    change Fin 2 at a b
    obtain ⟨i, hi⟩ := (toExec_started _ _ _ b).1 hb
    obtain rfl : b = 0 := (Option.some.inj hi).symm
    have ha : a = 0 := by
      rcases hba with h | ⟨-, h⟩
      · exact h.symm
      · fin_cases a
        · rfl
        · exact absurd h (by decide)
    subst ha
    exact .inl ((toExec_infinite _ _ _ 0).2 (by simp [spin0, Set.infinite_univ]))
  · rintro P ⟨-, hw | hw⟩ -
    · have : Infinite (toExec .device0 twoL spin0).E := (toExec_infinite_events hg twoL).2 hinf
      obtain ⟨e, he⟩ := P.1.2.1.infinite_compl.nonempty
      exact ⟨e, (0 : Fin 2), (toExecCut hg twoL (e.1 + 1)).reached (Nat.lt_succ_self _), he,
        agent_evAt .device0 spin0 e.1, trivial⟩
    · exact hw.elim
  · obtain ⟨i, hi⟩ := (toExec_complete hg twoL).1 hc 1
    rw [run_spin0] at hi
    exact absurd hi (by decide)

/-- `spinner_hangs_machine` read through `Hangs.not_terminates`: Device.0's code does not terminate
at the launches that put its threads in different CTAs. -/
example : ¬ Terminates (msem .device0) spinSpec (cudaStated (mcobs .device0)) :=
  spinner_hangs_machine.not_terminates

/-- **Where the launch relates Device.0's threads, `spin0` is not fair** (audit 102 F1's
regression, for every launch `L` that relates thread `0` to thread `1`): in the machine execution
of `spin0` at `L`, thread `1` is guaranteed under `cudaStated (mcobs .device0)` through thread
`0`, which has started and which `L.CoProgress` relates to it, but thread `1` never steps, is not
done (Device.0's state never changes, `run_spin0`) and is not blocked. So at such a launch `spin0`
is no `Hangs` witness, whatever the specification. -/
theorem spin0_not_fair {L : Launch} (hL : L.CoProgress 0 1) :
    ¬ (cudaStated (mcobs .device0)).Fair (toExec .device0 L spin0 gen_spin0) := by
  have hg := gen_spin0
  rintro ⟨-, hf⟩
  obtain ⟨ht, -⟩ := hf (toExec_not_killed _ _ _)
  rcases ht (1 : Fin 2) ⟨trivial, (0 : Fin 2), (toExec_started _ _ _ 0).2 ⟨0, rfl⟩, trivial,
      .inr ⟨.inl rfl, hL⟩⟩ with h | h | h
  · exact (toExec_infinite _ _ _ 1).1 h
      (Set.finite_empty.subset fun i hi => by simp [spin0] at hi)
  · obtain ⟨i, hi⟩ := (toExec_done gen_spin0 L 1).1 h
    rw [run_spin0] at hi
    exact absurd hi (by decide)
  · exact h.elim

/-- A cooperative launch of two one-thread CTAs on device 0: `twoL`, cooperative. -/
def coopL : Launch := { twoL with cooperative := true }

/-- **Audit 102 F1's regression** at `Handoff.oneL` (two one-thread CTAs in one cluster) and at
`coopL` (a cooperative launch of two one-thread CTAs): `spinSpec` admits both, `mcobs .device0`
relates the two threads at both, and `spin0` is fair at neither (`spin0_not_fair`), so neither is
a `Hangs` witness; at `twoL` the relation does not hold. -/
example : oneL ∈ spinSpec.admits ∧ coopL ∈ spinSpec.admits ∧
    (mcobs .device0).group oneL (0 : Fin 2) (1 : Fin 2) ∧
    (mcobs .device0).group coopL (0 : Fin 2) (1 : Fin 2) ∧
    ¬ (mcobs .device0).group twoL (0 : Fin 2) (1 : Fin 2) ∧
    ¬ (cudaStated (mcobs .device0)).Fair (toExec .device0 oneL spin0 gen_spin0) ∧
    ¬ (cudaStated (mcobs .device0)).Fair (toExec .device0 coopL spin0 gen_spin0) :=
  ⟨(by decide : oneL.Proper ∧ (∀ a : Fin 2, oneL.InGrid a) ∧ oneL.cta 0 ≠ oneL.cta 1),
    (by decide : coopL.Proper ∧ (∀ a : Fin 2, coopL.InGrid a) ∧ coopL.cta 0 ≠ coopL.cta 1),
    ⟨.inl rfl, by decide⟩, ⟨.inl rfl, by decide⟩, fun h => absurd h.2 (by decide),
    spin0_not_fair (by decide), spin0_not_fair (by decide)⟩

/-- `group_iff` at Device.0's launch `blockL`: its two threads are in one CTA. -/
example : (mcobs .device0).group blockL (0 : Fin 2) (1 : Fin 2) :=
  ((group_iff (launchOf_admits .device0) 1 0).2 (.inr (.inl rfl))).resolve_left (by decide)

/-- `group_iff` at the two-flag program's launches: at `twoL` its two threads are in two CTAs of
two clusters and not related; at `oneL` (one cluster) and at `coopL` (cooperative), which
`mspec .twoFlag` admits, they are; and `mspec .twoFlag` does not admit `blockL`, which puts them
in one CTA. -/
example : ¬ (mcobs .twoFlag).group twoL (0 : Fin 2) (1 : Fin 2) ∧
    (mcobs .twoFlag).group oneL (0 : Fin 2) (1 : Fin 2) ∧
    (mcobs .twoFlag).group coopL (0 : Fin 2) (1 : Fin 2) ∧
    blockL ∉ (mspec .twoFlag).admits := by
  have hone : oneL ∈ (mspec .twoFlag).admits := by
    show oneL.Proper ∧ (oneGrid .twoFlag → ∀ a : Fin 2, oneL.InGrid a) ∧ ∀ a b : Fin 2, a ≠ b →
      ((oneGrid .twoFlag ∧ oneL.cta a = oneL.cta b) ↔ Prog.twoFlag = .device0)
    decide
  have hcoop : coopL ∈ (mspec .twoFlag).admits := by
    show coopL.Proper ∧ (oneGrid .twoFlag → ∀ a : Fin 2, coopL.InGrid a) ∧ ∀ a b : Fin 2, a ≠ b →
      ((oneGrid .twoFlag ∧ coopL.cta a = coopL.cta b) ↔ Prog.twoFlag = .device0)
    decide
  refine ⟨fun h => ?_, ?_, ?_, fun h => absurd ((h.2.2 0 1 (by decide)).1 ⟨.inr rfl, by decide⟩)
    (by decide)⟩
  · rcases (group_iff (launchOf_admits .twoFlag) 1 0).1 (.inr h) with h | h | ⟨-, h⟩
    · exact absurd h (by decide)
    · exact absurd h (by decide)
    · exact absurd h (by decide)
  · exact ((group_iff hone 1 0).2 (.inr (.inr ⟨rfl, by decide⟩))).resolve_left (by decide)
  · exact ((group_iff hcoop 1 0).2 (.inr (.inr ⟨rfl, by decide⟩))).resolve_left (by decide)

/-- `genObs_fair_of_fair` at `oneL` and at `coopL`, for every generated run of Device.0: both
relate its threads, so a fair machine execution there is fair under `cudaStated genObs`. -/
example {σ : ℕ → Option (Fin 2)} (hg : Gen .device0 σ) :
    ((cudaStated (mcobs .device0)).Fair (toExec .device0 oneL σ) →
      (cudaStated genObs).Fair (L := Prog.device0) σ) ∧
    ((cudaStated (mcobs .device0)).Fair (toExec .device0 coopL σ) →
      (cudaStated genObs).Fair (L := Prog.device0) σ) :=
  ⟨genObs_fair_of_fair hg (fun _ => by decide), genObs_fair_of_fair hg (fun _ => by decide)⟩

/-! ## CUDA §5.9.2's co-progress relation at two launch sizes

The facts of GPUCore/Launch.lean at `twoL`, `oneL`, `coopL` and `blockL` (two threads), and at
`bigL` and `bigCoopL` (sixteen threads, in two clusters of four CTAs); and `cudaStated_le_group`
at two observations. -/

/-- A launch of a 4×2 grid of 2-thread CTAs (sixteen threads) with 2×2 clusters, not cooperative:
CTAs `0, 1, 4, 5` (coordinates `(0..1, 0..1)`) are one cluster and CTAs `2, 3, 6, 7` another. -/
def bigL : Launch := { twoL with grid := ⟨4, 2, 1⟩, block := ⟨2, 1, 1⟩, cluster := ⟨2, 2, 1⟩ }

/-- `bigL`, cooperative. -/
def bigCoopL : Launch := { bigL with cooperative := true }

/-- Two one-thread CTAs on device 0 with the cluster extents `(0, 1, 1)`, not cooperative:
audit 103 F10's launch, at which `Dim3.div` divides by zero and puts both CTAs in the cluster
`(0, 0, 0)`. -/
def zeroL : Launch := { twoL with cluster := ⟨0, 1, 1⟩ }

/-- **Audit 103 F10's regression**: `zeroL` is not proper (`Launch.Proper`), so neither
`mspec .twoFlag` nor `spinSpec` admits it, though its threads are in different CTAs and
`Launch.CoProgress` relates them. -/
example : ¬ zeroL.Proper ∧ zeroL ∉ (mspec .twoFlag).admits ∧ zeroL ∉ spinSpec.admits ∧
    zeroL.cta 0 ≠ zeroL.cta 1 ∧ zeroL.CoProgress 0 1 :=
  ⟨by decide, fun h => absurd h.1 (by decide), fun h => absurd h.1 (by decide), by decide,
    by decide⟩

/-- `Launch.clusterIndex_eq_iff` at `bigL` (proper): threads `0` and `9` (CTAs `0` and `4`, one
cluster) have one cluster index, threads `0` and `4` (CTAs `0` and `2`) different ones; and
`Dim3.linear_inj` at the extents `(2, 2, 1)` and `(2, 1, 1)`. -/
example : bigL.clusterIndex 0 = bigL.clusterIndex 9 ∧ bigL.clusterIndex 0 ≠ bigL.clusterIndex 4 ∧
    Dim3.linear ⟨2, 2, 1⟩ ⟨1, 0, 0⟩ ≠ Dim3.linear ⟨2, 2, 1⟩ ⟨0, 1, 0⟩ ∧
    Dim3.linear ⟨2, 1, 1⟩ ⟨1, 0, 0⟩ ≠ Dim3.linear ⟨2, 1, 1⟩ ⟨0, 0, 1⟩ :=
  ⟨(Launch.clusterIndex_eq_iff (by decide) 0 9).2 (by decide),
    fun h => absurd ((Launch.clusterIndex_eq_iff (by decide) 0 4).1 h) (by decide),
    fun h => absurd (Dim3.linear_inj (by decide) (by decide) (by decide) (by decide) h)
      (by decide),
    fun h => absurd (Dim3.linear_inj (by decide) (by decide) (by decide) (by decide) h)
      (by decide)⟩

/-- `Launch.coProgress_equivalence` at `twoL` and at `bigL`: at `bigL`, threads `0` and `9` (CTAs
`0` and `4`, one cluster) and threads `8` and `9` (CTA `4`) are related, so `0` and `8` are, by
symmetry and transitivity on the grid's threads. -/
example : Equivalence (fun a b : {t // twoL.InGrid t} => twoL.CoProgress a b) ∧
    bigL.CoProgress 0 8 :=
  ⟨twoL.coProgress_equivalence, bigL.coProgress_equivalence.trans
    (x := ⟨0, by decide⟩) (y := ⟨9, by decide⟩) (z := ⟨8, by decide⟩) (by decide)
    (bigL.coProgress_equivalence.symm (x := ⟨8, by decide⟩) (y := ⟨9, by decide⟩) (by decide))⟩

/-- `Launch.coProgress_of_cta_eq` at `blockL` (threads `0` and `1`, its one CTA) and at `bigL`
(threads `6` and `7`, CTA `3`). -/
example : blockL.CoProgress 0 1 ∧ bigL.CoProgress 6 7 :=
  ⟨Launch.coProgress_of_cta_eq (by decide) (by decide) rfl,
    Launch.coProgress_of_cta_eq (by decide) (by decide) rfl⟩

/-- `Launch.coProgress_iff_cta_eq` at `twoL` (implicit cluster, not cooperative): threads `0` and
`1` are in two CTAs and not related; and at `blockL`: they are in one CTA and related. -/
example : ¬ twoL.CoProgress 0 1 ∧ blockL.CoProgress 0 1 :=
  ⟨fun h => absurd ((Launch.coProgress_iff_cta_eq rfl rfl).1 h).2.2 (by decide),
    (Launch.coProgress_iff_cta_eq rfl rfl).2 ⟨by decide, by decide, rfl⟩⟩

/-- `Launch.coProgress_iff_of_cooperative` at `coopL` (threads `0` and `1`, two CTAs) and at
`bigCoopL` (threads `0` and `15`, two clusters, related; thread `16` is not in the grid). -/
example : coopL.CoProgress 0 1 ∧ bigCoopL.CoProgress 0 15 ∧ ¬ bigCoopL.CoProgress 0 16 :=
  ⟨(Launch.coProgress_iff_of_cooperative rfl).2 ⟨by decide, by decide⟩,
    (Launch.coProgress_iff_of_cooperative rfl).2 ⟨by decide, by decide⟩,
    fun h => absurd ((Launch.coProgress_iff_of_cooperative rfl).1 h).2 (by decide)⟩

/-- At `bigL` without cooperation, threads `0` and `4` (CTAs `0` and `2`) are in two clusters and
not related, though both are threads of the grid. -/
example : ¬ bigL.CoProgress 0 4 ∧ bigL.InGrid 0 ∧ bigL.InGrid 4 := by decide

/-- `cudaStated_le_group` at `genObs` and the relation of `blockL` (`gobs blockL`, which relates
Device.0's two threads, as `genObs` does): every run fair under `cudaStated (gobs blockL)` is fair
under `cudaStated genObs`. -/
example : cudaStated genObs ≤ cudaStated (gobs blockL) :=
  cudaStated_le_group genObs _ (gobs blockL).group_equivalence fun p a b hp =>
    (em (a = b)).imp_right fun _ => ⟨.inl hp, (by decide : ∀ a b : Fin 2, blockL.CoProgress a b) a b⟩

/-- `cudaStated_le_group` at `mcobs .twoFlag` and the relation of every pair: the two-flag
program's machine executions fair when every two threads are related are fair under
`cudaStated (mcobs .twoFlag)`. -/
example : cudaStated (mcobs .twoFlag) ≤ cudaStated
    { mcobs .twoFlag with
      group := fun _ _ _ => True
      group_equivalence := fun _ => equivalence_eq_or (fun h => h) fun h _ => h } :=
  cudaStated_le_group _ _ _ fun _ _ _ _ => .inr trivial

/-! ## U's blocking part asks for a finite run (audit GPU-04) -/

/-- **Audit GPU-04's regression, over generated runs** (one example, every bound `n`): with every
wait read as blocking, Device.0 is not unconditional over its generated runs at any natural-number
step bound, since `spin0` (thread `0` reads the flag forever) is a generated run of the admitted
launch and is infinite (`Unconditional.finite_run`). Before, the bound `⊤` met every run. -/
theorem spinner_not_unconditional_gen (n : ℕ) :
    ¬ Unconditional genSem { genSpec .device0 with blockingOnly := True, bound := fun _ => n } :=
  fun h => (h.finite_run trivial rfl trivial (X := spin0) gen_spin0).1 fun i => by simp [spin0]

/-- **Audit GPU-04's regression, over machine executions** (one example, every bound `n`): with
every wait read as blocking, Device.0's code at `twoL` is not unconditional over the machine
executions, since `toExec .device0 twoL spin0` is infinite (`toExec_infiniteRun`,
`Unconditional.finite_run`). -/
theorem spinner_not_unconditional_machine (n : ℕ) :
    ¬ Unconditional (msem .device0) { spinSpec with blockingOnly := True, bound := fun _ => n } :=
  fun h => (h.finite_run trivial twoL_mem_spinSpec trivial
    (X := toExec .device0 twoL spin0 gen_spin0) ⟨spin0, gen_spin0, rfl⟩).1
    ((toExec_infiniteRun gen_spin0 twoL).2 fun i => by simp [spin0])

/-- **U's step bound bounds the spinner's work** (one example, every bound `n`;
`Unconditional.card_agentEvents_le`, every event being reached, `toExec_reached`): with every wait
read as blocking, Device.0's code at `twoL` is not unconditional over the machine executions at
the bound `n`, since `toExec .device0 twoL spin0` has infinitely many events of agents
(`toExec_card_agentEvents`). -/
theorem spinner_work_unbounded_machine (n : ℕ) :
    ¬ Unconditional (msem .device0) { spinSpec with blockingOnly := True, bound := fun _ => n } :=
  fun h => by
    have hc := h.card_agentEvents_le trivial twoL_mem_spinSpec
      trivial (X := toExec .device0 twoL spin0 gen_spin0) ⟨spin0, gen_spin0, rfl⟩
      (toExec_reached gen_spin0 twoL)
    have : Infinite (toExec .device0 twoL spin0 gen_spin0).E :=
      (toExec_infinite_events gen_spin0 twoL).2 fun i => by simp [spin0]
    have ht : (mspace .device0).countedSteps (toExec .device0 twoL spin0 gen_spin0) = ⊤ :=
      ENat.card_eq_top_of_infinite
    exact ENat.natCast_ne_top n
      (top_le_iff.1 (ht.symm.trans_le ((toExec_card_agentEvents gen_spin0 twoL).symm.trans_le hc)))

/-! ## Design test 5 over generated runs: kills -/

/-- The schedule `σ` of `p` is generated before `N`: `Gen`'s two
rules on its first `N` entries, that no step follows a `none` among them and that each of them
that is a step is of a thread enabled there. A cut run needs only this of the entries it keeps;
it holds exactly when a generated schedule agrees with `σ` before `N` (`genBelow_iff`). -/
def GenBelow (p : Prog) (σ : ℕ → Option (Fin 2)) (N : ℕ) : Prop :=
  (∀ i, i + 1 < N → σ i = none → σ (i + 1) = none) ∧
    ∀ i < N, ∀ a, σ i = some a → Enabled p a (run p σ i)

/-- A generated run is generated before every `N`. -/
theorem genBelow_of_gen {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ) (N : ℕ) :
    GenBelow p σ N :=
  ⟨fun i _ h => hg.1 i h, fun i _ a h => hg.2 i a h⟩

/-- Every schedule is generated before `0`. -/
theorem genBelow_zero (p : Prog) (σ : ℕ → Option (Fin 2)) : GenBelow p σ 0 :=
  ⟨fun _ hi => absurd hi (Nat.not_lt_zero _), fun i hi => absurd hi (Nat.not_lt_zero i)⟩

/-- The state of `p` after the first `i` entries of a schedule depends only on those entries: two
schedules that agree before `i` reach one state at `i`. -/
theorem run_congr {p : Prog} {σ τ : ℕ → Option (Fin 2)} {i : ℕ} (h : ∀ j < i, τ j = σ j) :
    run p τ i = run p σ i := by
  induction i with
  | zero => rfl
  | succ i ih =>
    simp only [run, h i (Nat.lt_succ_self i), ih fun j hj => h j (Nat.lt_succ_of_lt hj)]

/-- **A schedule is generated before `N` exactly when a generated schedule agrees with it before
`N`** (every program, schedule and cut): `GenBelow` is `Gen` restricted to the
first `N` entries. From left to right, `σ` with every entry from `N` on replaced by `none` is
generated: below `N` by `GenBelow`'s two rules, since its states there are `σ`'s
(`run_congr`), and from `N` on since only `none` follows. From right to left, the generated
schedule's entries and states below `N` are `σ`'s. -/
theorem genBelow_iff {p : Prog} {σ : ℕ → Option (Fin 2)} {N : ℕ} :
    GenBelow p σ N ↔ ∃ τ, Gen p τ ∧ ∀ i < N, τ i = σ i := by
  constructor
  · rintro ⟨hn, he⟩
    refine ⟨fun i => if i < N then σ i else none, ⟨fun i hi => ?_, fun i a hi => ?_⟩,
      fun i h => ite_eq_left h⟩
    · dsimp only at hi ⊢
      by_cases h1 : i + 1 < N
      · rw [ite_eq_left (Nat.lt_of_succ_lt h1)] at hi
        exact (ite_eq_left h1).trans (hn i h1 hi)
      · exact ite_eq_right h1
    · dsimp only at hi
      by_cases h0 : i < N
      · rw [ite_eq_left h0] at hi
        rw [run_congr fun j hj => ite_eq_left (Nat.lt_trans hj h0)]
        exact he i h0 a hi
      · rw [ite_eq_right h0] at hi
        exact absurd hi (by simp)
  · rintro ⟨τ, hg, hτ⟩
    refine ⟨fun i h1 hi => ?_, fun i hi a h => ?_⟩
    · rw [← hτ (i + 1) h1]
      exact hg.1 i ((hτ i (Nat.lt_of_succ_lt h1)).trans hi)
    · rw [← run_congr fun j hj => hτ j (Nat.lt_trans hj hi)]
      exact hg.2 i a ((hτ i hi).trans h)

/-- **The machine execution of `σ` cut after `N` entries and killed**, at the launch `L`, which it
does not read: its events are the kill (`none`) and the steps of `σ` before `N` (`some`), the one
at `i` being `evAt p σ i`; program order relates two steps of one thread in index order, and the
kill to nothing; reads-from is `rfAt` among the steps; coherence is empty; no synchronization
instance matches an event, no job lands, and every float event returns `()`. Its events follow
`sem`: the steps at their indices, with `tstate` and `lastReply` stopped at `N`, and the kill at
time `N`, after every step (audit GPU-18). Only the kept entries need be generated
(`GenBelow`; found from a `Gen` or at `N = 0` where omitted). -/
def killExec (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    Exec sem p L where
  E := Option {i // i < N ∧ σ i ≠ none}
  ev e := match e with
    | none => .kill
    | some e => evAt p σ e.1
  po e e' := match e, e' with
    | some e, some e' => e.1 < e'.1 ∧ σ e.1 = σ e'.1
    | _, _ => False
  rf e e' _ := match e, e' with
    | some e, some e' => rfAt p σ e.1 e'.1
    | _, _ => False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨fun e => e.elim N (·.1), fun a n => tstate p σ a (min n N),
      fun a n => lastReply p σ a (min n N), fun _ => ⟨by simp [tstate, run, St.init], rfl⟩,
      fun a n hn => ?_, ⟨.of_injective fun e e' h => ?_, fun e e' a he he' => ?_⟩,
      fun e a q r he => ?_,
      fun e a f he => ?_, fun e e' h => ?_, fun e e' he hne => ?_⟩
    · beta_reduce
      rcases lt_or_ge n N with h | h
      · rw [min_eq_left h.le, min_eq_left (Nat.succ_le_of_lt h)]
        exact tstate_frame p σ a n fun hσ => hn (some ⟨n, h, by simp [hσ]⟩)
          ((agent_evAt p σ n).trans hσ) rfl
      · rw [min_eq_right h, min_eq_right (Nat.le_succ_of_le h)]
        exact ⟨rfl, rfl⟩
    · rcases e with _ | e <;> rcases e' with _ | e'
      · rfl
      · change N = e'.1 at h
        exact absurd h (Nat.ne_of_gt e'.2.1)
      · change e.1 = N at h
        exact absurd h (Nat.ne_of_lt e.2.1)
      · change e.1 = e'.1 at h
        exact congrArg some (Subtype.ext h)
    · rcases e with _ | e <;> rcases e' with _ | e'
      · exact absurd he (by simp [Event.agent?])
      · exact absurd he (by simp [Event.agent?])
      · exact absurd he' (by simp [Event.agent?])
      · have he1 : σ e.1 = some a := (agent_evAt p σ e.1).symm.trans he
        have he2 : σ e'.1 = some a := (agent_evAt p σ e'.1).symm.trans he'
        exact ⟨fun h => h.1, fun h => ⟨h, he1.trans he2.symm⟩⟩
    · rcases e with _ | e
      · exact nomatch he
      · have hi : e.1 + 1 ≤ N := e.2.1
        show sem.step p (tstate p σ a (min e.1 N)) (lastReply p σ a (min e.1 N)) =
            .ok (tstate p σ a (min (e.1 + 1) N), q) ∧ lastReply p σ a (min (e.1 + 1) N) = r
        rw [min_eq_left (Nat.le_of_succ_le hi), min_eq_left hi]
        exact evAt_step_sem (hg.2 e.1 e.2.1) he
    · rcases e with _ | e
      · exact nomatch he
      · exact absurd he (evAt_ne_fault p σ e.1 a f)
    · rcases e with _ | e <;> rcases e' with _ | e'
      all_goals try exact (h : False).elim
      obtain ⟨a, ha⟩ := Option.ne_none_iff_exists'.mp e.2.2
      exact ⟨a, (agent_evAt p σ e.1).trans ha, (agent_evAt p σ e'.1).trans (h.2.symm.trans ha)⟩
    · rcases e with _ | e
      · rcases e' with _ | e'
        · exact absurd rfl hne
        · exact e'.2.1
      · exact absurd he (evAt_ne_kill p σ e.2.2)
  readsFrom := by
    refine ⟨fun w e ℓ h => ?_, fun e a as y he => ?_⟩
    · cases ℓ
      rcases w with _ | w <;> rcases e with _ | e
      all_goals try exact (h : False).elim
      have h' : rfAt p σ w.1 e.1 := h
      refine ⟨⟨true, (rfAt_stores_reads h').1⟩, (rfAt_stores_reads h').2, fun he => ?_,
        fun hpo => ?_⟩
      · cases he
        exact lt_irrefl _ h'.1
      · exact lt_asymm h'.1 (hpo : e.1 < w.1 ∧ σ e.1 = σ w.1).1
    · rcases e with _ | e
      · exact nomatch he
      · obtain ⟨hy, hr⟩ := evAt_reply he
        refine ⟨fun _ => (run p σ e.1).flag, hy, fun ℓ hℓ => ?_⟩
        rcases hr hℓ with ⟨hf, i, hi, hrf⟩ | ⟨hf, hn⟩
        · have hσi : σ i ≠ none := by
            obtain ⟨-, ⟨b, hb, -⟩, -⟩ := hrf
            simp [hb]
          refine .inl ⟨some ⟨i, hi.trans e.2.1, hσi⟩, hrf, ?_, fun w' v hw' hwv => ?_⟩
          · simp only [hf]
            exact (rfAt_stores_reads hrf).1
          · rcases w' with _ | w'
            · exact (hw' : False).elim
            · exact ⟨congrArg some (Subtype.ext (rfAt_unique hw' hrf)),
                (writes_true hwv).trans hf.symm⟩
        · refine .inr ⟨fun w hw => ?_, hf⟩
          rcases w with _ | w
          · exact (hw : False).elim
          · exact absurd hw (hn w.1)

/-- `Exec.acyclic_of_time` at a cut run (every program, launch, cut `N` and schedule generated
before `N`): a need goes from an earlier step to a later one, or from a step to the
kill at time `N`. -/
theorem killExec_acyclic (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    (killExec p L σ N).Acyclic :=
  (killExec p L σ N).acyclic_of_time (fun e => e.elim N (·.1)) fun e₁ e₂ h => by
    rcases e₁ with _ | e₁ <;> rcases e₂ with _ | e₂
    · rcases h with h | ⟨-, h⟩ | ⟨_, h⟩
      · exact (h : False).elim
      · exact absurd rfl h
      · exact (h : False).elim
    · rcases h with h | ⟨hk, -⟩ | ⟨_, h⟩
      · exact (h : False).elim
      · exact absurd hk (evAt_ne_kill p σ e₂.2.2)
      · exact (h : False).elim
    · exact e₁.2.1
    · rcases h with h | ⟨hk, -⟩ | ⟨_, h⟩
      · exact h.1
      · exact absurd hk (evAt_ne_kill p σ e₂.2.2)
      · exact h.1

/-- **A cut run is killed** (for every program, launch, cut `N` and schedule generated before `N`):
`killExec p L σ N` has the kill event and no event that needs itself (`killExec_acyclic`), so a
cut holds its kill (`machineSpace_killed_iff_acyclic`). -/
theorem killExec_killed (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    (mspace p).killed (killExec p L σ N) :=
  (machineSpace_killed_iff_acyclic _ _).2 ⟨⟨none, rfl⟩, killExec_acyclic p L σ N⟩

/-- Every event of a cut run is reached (for every program, launch, cut `N`, schedule generated
before `N` and event): the run is finite, having the kill (`Exec.finite_of_kill`),
and no event needs itself (`killExec_acyclic`), so a cut holds every event
(`Exec.reached_of_cutFinite`). -/
theorem killExec_reached (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _)
    (e : (killExec p L σ N).E) : Replay.Reached (killExec p L σ N).PoKillRf e :=
  haveI := (killExec p L σ N hg).finite_of_kill (e := none) rfl
  Exec.reached_of_cutFinite (Exec.cutFinite_of_finite _) (killExec_acyclic p L σ N hg) e

/-- **A cut run is maximal and killed** (design test 5, for every program, launch, cut and schedule
generated before it): `killExec p L σ N` is killed (`killExec_killed`), so it is maximal
whichever thread is runnable at the cut. -/
theorem killExec_maximal_killed (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    ExecSpace.Exec.Maximal (S := mspace p) (L := L) (killExec p L σ N) ∧
      (mspace p).killed (killExec p L σ N) :=
  ⟨.inr (.inl (killExec_killed p L σ N)), killExec_killed p L σ N⟩

/-- **A run cut at `0` is not complete** (for every program, launch and schedule, generated or
not): `killExec p L σ 0` has no step, so no thread is done. -/
theorem killExec_zero_not_complete (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) :
    ¬ (mspace p).complete (killExec p L σ 0) := by
  rintro h
  obtain ⟨e, r, he, -⟩ := h 0
  rcases e with _ | ⟨i, hi, -⟩
  · have h : (Event.kill : Event vocab) = .step 0 .exit r := he
    cases h
  · exact absurd hi (Nat.not_lt_zero i)

/-- `cudaStated (mcobs p)` with an environment that admits kills: `noKill` is `False`, and every
other component is `cudaStated (mcobs p)`'s. -/
@[liveness_only]
noncomputable def killable (p : Prog) : ProgressModel (mspace p) :=
  { cudaStated (mcobs p) with env := ⟨False, fun X => CudaEnvHolds (mcobs p) X⟩ }

/-- **A cut run is unfair when the environment excludes kills** (design test 5, for every program,
launch, cut and schedule generated before it): `killExec p L σ N` is killed and `cudaStated`'s
`noKill` is `True`. -/
theorem killExec_not_fair (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    ¬ (cudaStated (mcobs p)).Fair (killExec p L σ N) :=
  fun h => h.1 (killExec_killed p L σ N) trivial

/-- **A cut run is fair when the environment admits kills** (design test 5, for every program,
launch, cut and schedule generated before it): `killExec p L σ N` is killed, `killable p`'s
`noKill` is `False`, and the other conditions apply to executions that are not killed. -/
theorem killExec_fair_killable (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ)
    (hg : GenBelow p σ N := by
      first | assumption | exact genBelow_of_gen (by assumption) _ | exact genBelow_zero _ _) :
    (killable p).Fair (killExec p L σ N) :=
  ⟨fun _ h => h, fun h => absurd (killExec_killed p L σ N) h⟩

/-- **On executions that are not killed, `killable p` is `cudaStated (mcobs p)`** (for every
program and every execution of `mspace p` that is not killed). -/
theorem killable_fair_iff {p : Prog} {L : Launch} {X : (mspace p).Exec L}
    (hk : ¬ (mspace p).killed X) : (killable p).Fair X ↔ (cudaStated (mcobs p)).Fair X :=
  ⟨fun h => ⟨fun h' => absurd h' hk, h.2⟩, fun h => ⟨fun h' => absurd h' hk, h.2⟩⟩

/-- The machine semantics of `p` with kills: the executions of every launch `L` are the machine
executions of the generated runs of `p` (`toExec`) and the schedules generated before a cut `N`,
cut after `N` entries and killed (`killExec`; audit 104 F12: only the cut's entries are asked to
be generated, `GenBelow`); no race; `genSem`'s rule. -/
noncomputable abbrev msemK (p : Prog) : Semantics (mspace p) :=
  { execs := fun L => {X | ∃ σ, (∃ hg : Gen p σ, X = toExec p L σ) ∨
      ∃ N, ∃ hg : GenBelow p σ N, X = killExec p L σ N},
    Race := fun _ => False, rule := genSem.rule }

/-- **Kills count for `TerminatesOrKilled`** (design test 5, for every program `p`): over the
machine executions of `p` with its cut and killed runs, `p` terminates or is killed under
`killable p` exactly when it terminates under `cudaStated genObs` over its generated runs: the
killed executions are killed, and on the others `killable p` is `cudaStated (mcobs p)`
(`killable_fair_iff`, `terminates_machine_iff`'s correspondence). -/
theorem terminatesOrKilled_machine_iff (p : Prog) :
    TerminatesOrKilled (msemK p) (mspec p) (killable p) ↔
      Terminates genSem (genSpec p) (cudaStated genObs) := by
  constructor
  · intro h
    refine ⟨trivial, ?_⟩
    rintro q rfl σ hg hm hf
    have hg : Gen q σ := hg
    have hk := toExec_not_killed q (launchOf q) σ
    rcases h _ (launchOf_admits q) _ ⟨σ, .inl ⟨hg, rfl⟩⟩ ((toExec_maximal hg _).2 hm)
      ((killable_fair_iff hk).2 ((toExec_fair_launchOf q hg).2 hf)) with hc | hc
    · exact (toExec_complete hg _).1 hc
    · exact absurd hc hk
  · rintro ⟨-, h⟩ L hL _ ⟨σ, ⟨hg, rfl⟩ | ⟨N, hg, rfl⟩⟩ hm hf
    · have hk := toExec_not_killed p L σ
      exact .inl ((toExec_complete hg L).2 (h p rfl σ hg ((toExec_maximal hg L).1 hm)
        (genObs_fair_of_fair hg (coProgress_of_admits hL) ((killable_fair_iff hk).1 hf))))
    · exact .inr (killExec_killed p L σ N)

/-- **Kills never count for `Terminates`, at an admitted launch** (design test 5, for every
program `p`): `mspec p` admits `launchOf p` (`launchOf_admits`), and at every launch `L` the empty
run cut at `0` and killed is an execution of `msemK p` that is maximal, fair under `killable p`
and not complete. So no program terminates under `killable p`: the admitted witness at
`launchOf p` contradicts `Terminates`' completeness clause, and does not use `killable p`'s
`noKill = False` (which alone also refutes `Terminates`' first clause). -/
theorem killable_not_terminates (p : Prog) :
    ¬ Terminates (msemK p) (mspec p) (killable p) ∧ launchOf p ∈ (mspec p).admits ∧
      ∀ L, ∃ X ∈ (msemK p).execs L, ExecSpace.Exec.Maximal (S := mspace p) (L := L) X ∧
        (killable p).Fair X ∧ ¬ (mspace p).complete X := by
  obtain ⟨σ, hg⟩ : ∃ σ, Gen p σ :=
    ⟨fun _ => none, fun _ _ => rfl, fun _ _ h => absurd h (by simp)⟩
  have hw : ∀ L, ∃ X ∈ (msemK p).execs L, ExecSpace.Exec.Maximal (S := mspace p) (L := L) X ∧
      (killable p).Fair X ∧ ¬ (mspace p).complete X := fun L =>
    ⟨killExec p L σ 0, ⟨σ, .inr ⟨0, genBelow_zero p σ, rfl⟩⟩, (killExec_maximal_killed p L σ 0).1,
      killExec_fair_killable p L σ 0, killExec_zero_not_complete p L σ⟩
  refine ⟨fun h => ?_, launchOf_admits p, hw⟩
  obtain ⟨X, hX, hm, hf, hc⟩ := hw (launchOf p)
  exact hc (h.2 _ (launchOf_admits p) X hX hm hf)

/-- `killable_not_terminates` gives its statement before audit 102 F2 (for every program): the
witness at `blockL`, which `mspec .twoFlag` does not admit. -/
example (p : Prog) :
    ¬ Terminates (msemK p) (mspec p) (killable p) ∧
      ∃ X ∈ (msemK p).execs blockL, ExecSpace.Exec.Maximal (S := mspace p) (L := blockL) X ∧
        (killable p).Fair X ∧ ¬ (mspace p).complete X :=
  ⟨(killable_not_terminates p).1, (killable_not_terminates p).2.2 blockL⟩

/-- `terminatesOrKilled_machine_iff` at Device.0: it terminates or is killed under `killable`. -/
example : TerminatesOrKilled (msemK .device0) (mspec .device0) (killable .device0) :=
  (terminatesOrKilled_machine_iff _).2 device0_terminates_gen

/-- `terminatesOrKilled_machine_iff` at Stream.0, read from left to right: its hang is not
killed, so it does not terminate or get killed under `killable`. -/
example : ¬ TerminatesOrKilled (msemK .stream0) (mspec .stream0) (killable .stream0) :=
  fun h => absurd ((machine_terminates_iff .stream0).1
    ((terminates_machine_iff _).2 ((terminatesOrKilled_machine_iff _).1 h))) (by decide)

/-- `killable_not_terminates` at Device.0 and at Stream.1, which terminate without kills. -/
example : ¬ Terminates (msemK .device0) (mspec .device0) (killable .device0) ∧
    ¬ Terminates (msemK .stream1) (mspec .stream1) (killable .stream1) :=
  ⟨(killable_not_terminates _).1, (killable_not_terminates _).1⟩

/-- `killExec_maximal_killed`, `killExec_not_fair` and `killExec_fair_killable` at `ctaRun` cut
after its first step. -/
example : ExecSpace.Exec.Maximal (S := mspace .stream0) (L := blockL)
      (killExec .stream0 blockL ctaRun 1 (genBelow_of_gen ctaRun_gen 1)) ∧
    ¬ (cudaStated (mcobs .stream0)).Fair
      (killExec .stream0 blockL ctaRun 1 (genBelow_of_gen ctaRun_gen 1)) ∧
    (killable .stream0).Fair (killExec .stream0 blockL ctaRun 1 (genBelow_of_gen ctaRun_gen 1)) :=
  have hg := ctaRun_gen
  ⟨(killExec_maximal_killed _ _ _ _).1, killExec_not_fair _ _ _ _, killExec_fair_killable _ _ _ _⟩

/-- **A killed run's steps count against U's bound** (one example;
`Unconditional.card_reachedAgentEvents_le`): with every wait read as blocking, Device.0's code at
`twoL` is not unconditional at the bound `0` over the machine executions with kills, since `spin0`
cut after its first step and killed is finite and has a step, an event of thread `0`, which a cut
holds (`killExec_reached`). -/
theorem killed_step_counted :
    ¬ Unconditional (msemK .device0) { spinSpec with blockingOnly := True, bound := fun _ => 0 } :=
  fun h => by
    have hc := h.card_reachedAgentEvents_le trivial twoL_mem_spinSpec
      trivial (X := killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1))
      ⟨spin0, .inr ⟨1, genBelow_of_gen gen_spin0 1, rfl⟩⟩
    have hp : 0 < ENat.card {e // ((killExec .device0 twoL spin0 1
        (genBelow_of_gen gen_spin0 1)).ev e).agent?.isSome ∧ Replay.Reached
          (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).PoKillRf e} :=
      (ENat.card_pos_iff_nonempty _).2 ⟨⟨some ⟨0, Nat.one_pos, by simp [spin0]⟩, by
        show (evAt .device0 spin0 0).agent?.isSome = true
        rw [agent_evAt]
        rfl, killExec_reached _ _ _ _ (genBelow_of_gen gen_spin0 1) _⟩⟩
    exact absurd (lt_of_lt_of_le hp hc) (by simp)

/-- `killExec_zero_not_complete` at `oneStepRun` and `killable_fair_iff` at the machine execution
of `ctaRun`, which is not killed. -/
example : ¬ (mspace .twoFlag).complete (killExec .twoFlag blockL oneStepRun 0) ∧
    ((killable .stream0).Fair (toExec .stream0 blockL ctaRun ctaRun_gen) ↔
      (cudaStated (mcobs .stream0)).Fair (toExec .stream0 blockL ctaRun ctaRun_gen)) :=
  ⟨killExec_zero_not_complete _ _ _,
    killable_fair_iff (toExec_not_killed _ _ _ ctaRun_gen)⟩

/-- `sem_step_run` at `ctaRun`'s second step, thread `0`'s exit. -/
example : sem.step .stream0 (tstate .stream0 ctaRun 0 1) (lastReply .stream0 ctaRun 0 1) =
    .ok (tstate .stream0 ctaRun 0 2, req .stream0 0 (run .stream0 ctaRun 1)) :=
  sem_step_run (by simp [ctaRun]) (ctaRun_gen.2 1 0 (by simp [ctaRun]))

/-- `toExec_follows_sem` at `ctaRun`: thread `0` starts at `sem.init`, and thread `1`, which never
steps, keeps its state. -/
example : tstate .stream0 ctaRun 0 0 = sem.init .stream0 blockL 0 ∧
    ∀ i, tstate .stream0 ctaRun 1 (i + 1) = tstate .stream0 ctaRun 1 i :=
  ⟨(toExec_follows_sem ctaRun_gen blockL 0).1,
    fun i => ((toExec_follows_sem ctaRun_gen blockL 1).2.1 i (ctaRun_never1 i)).1⟩

/-- `lastReply_inv` at `s0Hang`: thread `1` of Stream.0, back at its read after a step, last read
`false`. -/
example : lastReply .stream0 s0Hang 1 1 = some false :=
  ((lastReply_inv .stream0 s0Hang 1 1).2.1 ⟨0, by decide, rfl⟩ (by rw [run_s0Hang]; rfl)).2

/-- `reply_of_step` at Device.0's producer: its store from the initial state moves it to its exit
with no reply. -/
example : reply .device0 1 .init = none :=
  ((reply_of_step .device0 1 .init).2 (by decide)).trans (by decide)

/-- `machine_terminates_iff` at the two-flag program, read from left to right. -/
example : ¬ Terminates (msem .twoFlag) (mspec .twoFlag) (cudaStated (mcobs .twoFlag)) :=
  fun h => absurd ((machine_terminates_iff .twoFlag).mp h) (by decide)

/-- `s0Hang`, Stream.0's hang, is a generated run: thread `1` steps forever from the initial
state, where it is enabled. -/
theorem gen_s0Hang : Gen .stream0 s0Hang :=
  ⟨fun _ h => absurd h (by simp [s0Hang]), fun i a h => by
    rw [run_s0Hang]
    exact ⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩⟩

/-- `toExec_preserves` at `s0Hang`, Stream.0's hang: its machine execution is maximal. -/
example : ExecSpace.Exec.Maximal (S := mspace .stream0) (L := twoL)
    (toExec .stream0 twoL s0Hang gen_s0Hang) :=
  ((toExec_preserves gen_s0Hang twoL).2.2.2.2.2.2.2.2.1).2
    (.inl fun _ => by simp [s0Hang])

/-- `machine_terminates_iff` at Stream.0, read from left to right. -/
example : ¬ Terminates (msem .stream0) (mspec .stream0) (cudaStated (mcobs .stream0)) :=
  fun h => absurd ((machine_terminates_iff .stream0).mp h) (by decide)

/-- `toExec_preserves` at `ctaRun`: thread `0` is done in its machine execution, since it has
exited after two steps. -/
example : (mspace .stream0).done (toExec .stream0 twoL ctaRun ctaRun_gen) (0 : Fin 2) :=
  ((toExec_preserves ctaRun_gen twoL).2.1 (0 : Fin 2)).2
    ⟨2, (run_pc_two_iff _ _ _ 2).2 ⟨1, by decide, by decide, by decide⟩⟩

/-- `toExec_complete` at `ctaRun`: its machine execution is not complete (thread `1` never
steps). -/
example : ¬ (mspace .stream0).complete (toExec .stream0 blockL ctaRun ctaRun_gen) := fun h => by
  obtain ⟨i, hi⟩ := (toExec_complete ctaRun_gen blockL).1 h 1
  rw [run_pc_of_never ctaRun_never1] at hi
  exact absurd hi (by decide)

/-- `run_pc_two_iff` at `ctaRun`: thread `0` of Stream.0 has exited after two steps. -/
example : (run .stream0 ctaRun 2).pc 0 = 2 :=
  (run_pc_two_iff _ _ _ 2).2 ⟨1, by decide, by decide, by decide⟩

/-- `run_pc_two_iff` at the empty schedule: no thread has exited. -/
example (p : Prog) (a : Fin 2) (i : ℕ) : (run p (fun _ => none) i).pc a ≠ 2 := fun h => by
  obtain ⟨j, -, hj, -⟩ := (run_pc_two_iff p _ a i).1 h
  exact absurd hj (by simp)

/-! ## Audit 103 F2 and F12, audit GPU-18: program order within one agent, the kill last

`Follows` relates by program order only events of one agent and puts a kill event after every
other event (GPUCore/Machine.lean). Before, GPU-18's `killExec .device0 twoL spin0 1` had its kill
at time `0` with thread `0`'s step (scratch/s103/a/verify/GPU-18.lean); `killExec` puts it at time
`N`, after every kept step. And a cut run needs only its kept entries generated (`GenBelow`,
scratch/s104/a/verify/F12.lean). -/

/-- **Regression (audit GPU-18; one example).** In GPU-18's
`killExec .device0 twoL spin0 1`, thread `0`'s step comes before the kill (`Exec.kill_last`). -/
example : ∃ t : (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).E → ℕ,
    t (some ⟨0, Nat.zero_lt_one, by simp [spin0]⟩) < t none :=
  let ⟨t, _, h⟩ :=
    (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).kill_last (e := none) rfl
  ⟨t, h _ (Option.some_ne_none _)⟩

/-- **Regression (one example).** `{kill}` is no prefix of the one-step-then-kill
run `killExec .device0 twoL spin0 1`: a prefix that holds the kill holds thread `0`'s step
(`MachinePrefix.eq_univ_of_kill`), and no device step comes after a cut that holds it
(`machineSpace_not_deviceStepAfter`). Before, `{none}` was a prefix, and the executed step a
device step after it (scratch/s105/a/verify/R104-F5.lean). -/
theorem killExec_kill_prefix :
    (¬ ∃ p : MachinePrefix (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)),
      p.1 = {none}) ∧
    ∀ p : MachineCut (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)),
      none ∈ p.1.1 → ¬ (mspace .device0).deviceStepAfter
        (X := killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)) p := by
  refine ⟨fun ⟨p, hp⟩ => ?_, fun p hm => machineSpace_not_deviceStepAfter (mobs .device0) p rfl hm⟩
  have hu := p.eq_univ_of_kill (e := none) rfl (by rw [hp]; exact Set.mem_singleton _)
  rw [hp] at hu
  have ht : (some ⟨0, Nat.zero_lt_one, by simp [spin0]⟩ :
      (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).E) ∈ ({none} : Set _) :=
    hu ▸ Set.mem_univ _
  exact Option.some_ne_none _ (Set.mem_singleton_iff.mp ht)

/-- `MachinePrefix.not_deviceStep_of_kill` at the spinner's run killed after one step (every finite prefix that holds the kill): no device event lies outside it, the statement of
`machineSpace_not_deviceStepAfter` before audit 105 M4. -/
example (p : MachinePrefix (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)))
    (hm : none ∈ p.1) : ¬ ∃ e a, e ∉ p.1 ∧
      ((killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).ev e).agent? = some a ∧
      (mobs .device0).device a :=
  MachinePrefix.not_deviceStep_of_kill (mobs .device0) p rfl hm

/-- `Exec.predecessors_closed_kill`, `Exec.mem_prefixOf` and `machineSpace_killed_iff_kill` at
the spinner's run killed after one step (audit 104 F2 and BUGS.md B145): the kill's predecessors
hold the step, the kill lies in its own finite prefix, and the run is killed by its kill. -/
example :
    some ⟨0, Nat.zero_lt_one, by simp [spin0]⟩ ∈
        (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).predecessors none ∧
      none ∈ (Exec.prefixOf
        (X := killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)) none).1 ∧
      (mspace .device0).killed (killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)) :=
  ⟨(killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1)).predecessors_closed_kill none
      (e₂ := none) rfl (Or.inr (Or.inl rfl)),
    Exec.mem_prefixOf _, (machineSpace_killed_iff_kill (mobs .device0) _
      (killExec_acyclic _ _ _ _ (genBelow_of_gen gen_spin0 1))).2 ⟨none, rfl⟩⟩

/-- `Exec.rf_not_po` and `Exec.po_of_rf` at the machine execution of a generated run (every
program, launch and generated run): a read's store is not the read and not after
it, and a store of the read's own thread would come before it in program order. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (hg : Gen p σ) {w e : (toExec p L σ).E}
    (h : (toExec p L σ).rf w e ()) :
    (w ≠ e ∧ ¬ (toExec p L σ).po e w) ∧ ∀ a, ((toExec p L σ).ev w).agent? = some a →
      ((toExec p L σ).ev e).agent? = some a → (toExec p L σ).po w e :=
  ⟨(toExec p L σ).rf_not_po h, fun _ hw he => (toExec p L σ).po_of_rf h hw he⟩

/-- `Exec.rf_not_po_of_exists` and `Exec.po_of_rf_of_exists` at the machine execution of a
generated run (every program, launch and generated run): the statements before
audit 105 H1, over a source at some location. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (hg : Gen p σ) {w e : (toExec p L σ).E}
    (h : ∃ ℓ, (toExec p L σ).rf w e ℓ) :
    (w ≠ e ∧ ¬ (toExec p L σ).po e w) ∧ ∀ a, ((toExec p L σ).ev w).agent? = some a →
      ((toExec p L σ).ev e).agent? = some a → (toExec p L σ).po w e :=
  ⟨(toExec p L σ).rf_not_po_of_exists h, fun _ hw he => (toExec p L σ).po_of_rf_of_exists h hw he⟩

/-- `Exec.kill_unique`, `Exec.not_po_kill`, `Exec.finite_of_kill` and `machineSpace_killed_iff` at
a cut run (every program, launch, cut and schedule generated before it): its one kill event is
`none`, unrelated by program order, the run is finite, and it is killed because it has the kill. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ) (hg : GenBelow p σ N) :
    (∀ e, (killExec p L σ N).ev e = .kill → e = none) ∧
    (∀ e, ¬ (killExec p L σ N).po none e) ∧ Finite (killExec p L σ N).E ∧
    (mspace p).killed (killExec p L σ N) :=
  ⟨fun _ he => (killExec p L σ N).kill_unique (e' := none) he rfl,
    fun e => ((killExec p L σ N).not_po_kill (e := none) rfl e).1,
    (killExec p L σ N).finite_of_kill (e := none) rfl,
    (machineSpace_killed_iff (mobs p) _ (killExec_acyclic p L σ N)).2 ⟨none, rfl⟩⟩

/-- `machineSpace_killed_iff_acyclic` at a cut run (every program, launch, cut and schedule
generated before it): it is killed, so it has the kill and no event that needs
itself. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (N : ℕ) (hg : GenBelow p σ N) :
    (∃ e, (killExec p L σ N).ev e = .kill) ∧ (killExec p L σ N).Acyclic :=
  (machineSpace_killed_iff_acyclic (mobs p) _).1 (killExec_killed p L σ N)

/-- The statements of `machineSpace_killed_iff` and `machineSpace_fault_iff` before audit 103 F2
(every thread semantics, program, observations, launch and execution), one-line corollaries of
`machineSpace_killed_iff_kill` and `machinePrefix_fault_iff`: the earlier finiteness,
last-event and local-finiteness hypotheses are no longer needed. Since audit 107 H2 a kill is read
on cuts, so the kill statement asks that no event needs itself (`Exec.Acyclic`; without it it
fails at GPUCoreTest/MachineCut.lean's `cycKill`); since audit 106 H2 `machineSpace`'s faults
are read on cuts, so the fault statement holds of the finite prefixes (`MachinePrefix`), on which
`machineSpace`'s `fault` was read before. -/
example {V : Vocab} {I : ThreadSem V} {P : I.Prog} {L : Launch} (O : MachineObs I P)
    {X : Exec I P L} (f : Fault) :
    (Finite X.E → (∀ e e', X.ev e = .kill → ¬ X.po e e') → X.Acyclic →
      ((machineSpace I P O).killed X ↔ ∃ e, X.ev e = .kill)) ∧
    (X.LocallyFinite → ((∃ p : MachinePrefix X, ∃ e ∈ p.1, ∃ a, X.ev e = .fault a f) ↔
      ∃ e a, X.ev e = .fault a f)) :=
  ⟨fun _ _ hA => machineSpace_killed_iff_kill O X hA, fun _ => machinePrefix_fault_iff X f⟩

/-- `Exec.po_agent`, `Exec.locallyFinite` and `machineSpace_fault_iff` at the machine execution of
a generated run (every program, launch and generated run): program order relates two steps of
one thread, every event has finitely many predecessors, and no fault shows, since no event is a
fault. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (hg : Gen p σ) :
    (∀ e e', (toExec p L σ).po e e' → ∃ a, ((toExec p L σ).ev e).agent? = some a ∧
      ((toExec p L σ).ev e').agent? = some a) ∧ (toExec p L σ).LocallyFinite ∧
    ∀ f, ¬ (mspace p).fault (toExec p L σ) f :=
  ⟨fun _ _ h => (toExec p L σ).po_agent h, (toExec p L σ).locallyFinite, fun f h =>
    let ⟨e, a, he, _⟩ := (machineSpace_fault_iff (mobs p) (toExec p L σ) f).1 h
    evAt_ne_fault p σ e.1 a f he⟩

/-- `Exec.exists_time` at a generated run and at its cut (every program, launch, cut and
generated run): the generated run has a time that goes forwards along program order, and the cut
run one that puts every kept step before the kill `none`. -/
example (p : Prog) (L : Launch) (σ : ℕ → Option (Fin 2)) (hg : Gen p σ) (N : ℕ) :
    (∃ t : (toExec p L σ).E → ℕ, ∀ e e', (toExec p L σ).po e e' → t e < t e') ∧
    ∃ t : (killExec p L σ N).E → ℕ, ∀ e, e ≠ none → t e < t none :=
  ⟨(toExec p L σ).exists_time.imp fun _ h => h.1,
    (killExec p L σ N).exists_time.imp fun _ h e he => h.2.2 none e rfl he⟩

/-- Thread `0` of Stream.0 scheduled forever: generated before `2` (its store, then its exit),
and not generated (its third step comes after its exit). -/
theorem stuck0_genBelow :
    GenBelow .stream0 (fun _ => some 0) 2 ∧ ¬ Gen .stream0 (fun _ => some 0) := by
  refine ⟨⟨fun _ _ h => absurd h (by simp), fun i hi a h => ?_⟩, fun hg => ?_⟩
  · obtain rfl := Option.some_inj.mp h
    interval_cases i <;> exact ⟨by decide, fun b hb => absurd hb.1 (by decide)⟩
  · exact absurd (hg.2 2 0 rfl).1 (by decide)

/-- **Regression (one example).** A cut run need only keep generated entries:
`stuck0_genBelow`'s schedule, which is not generated, cut after its two generated steps, is a
killed execution of `mspace .stream0`. -/
example : (mspace .stream0).killed
    (killExec .stream0 blockL (fun _ => some 0) 2 stuck0_genBelow.1) :=
  killExec_killed _ _ _ _ stuck0_genBelow.1

/-- **Audit 104 F12's membership regression** (one example): `stuck0_genBelow`'s schedule, not
generated, cut after its two generated steps and killed, is an execution of `msemK .stream0` at
`blockL`, with no generated tail supplied; `genBelow_iff` gives a generated schedule that agrees
with it before the cut. -/
example : killExec .stream0 blockL (fun _ => some 0) 2 stuck0_genBelow.1 ∈
      (msemK .stream0).execs blockL ∧
    ∃ τ, Gen .stream0 τ ∧ ∀ i < 2, τ i = some 0 :=
  ⟨⟨_, .inr ⟨2, stuck0_genBelow.1, rfl⟩⟩, genBelow_iff.1 stuck0_genBelow.1⟩

/-- `none`, then thread `0`, then `none`: a step after a `none`. -/
def gapRun : ℕ → Option (Fin 2) := fun i => if i = 1 then some 0 else none

/-- **Audit 104 F12's regression** (one example): `gapRun` at the cut `2` keeps the rule of
`GenBelow` before round 105 (each step among its first two entries is of an enabled thread), but
not the no-gap rule, so it is not generated before `2`, and (`genBelow_iff`) no generated
schedule agrees with it before `2`. -/
theorem gapRun_not_genBelow :
    (∀ i < 2, ∀ a, gapRun i = some a → Enabled .stream0 a (run .stream0 gapRun i)) ∧
      ¬ GenBelow .stream0 gapRun 2 ∧ ¬ ∃ τ, Gen .stream0 τ ∧ ∀ i < 2, τ i = gapRun i := by
  have hn : ¬ GenBelow .stream0 gapRun 2 := fun h =>
    absurd (h.1 0 (by decide) (by simp [gapRun])) (by simp [gapRun])
  refine ⟨fun i hi a h => ?_, hn, fun h => hn (genBelow_iff.2 h)⟩
  interval_cases i
  · exact absurd h (by simp [gapRun])
  · obtain rfl : a = 0 := (Option.some_inj.mp (by simpa [gapRun] using h)).symm
    exact ⟨by decide, fun b hb => by revert b; decide⟩

end GPUCore.Tests.GeneratedMachine
