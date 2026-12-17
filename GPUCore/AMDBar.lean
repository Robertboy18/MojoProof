module

public import GPUCore.Lint
public import GPUCore.PTXBar
public import GPUCore.Registry.AMD

/-!
# The barrier faults of LLVM's AMDGPU barrier model

LANES.md A8 (BUGS.md B119) and REDESIGN.md 3.4: the stated rules of the barrier model of
AMDGPUExecutionSynchronization.md (LLVM main 373d1cb2) on barrier objects, as the faults
`barMisuse .dropNegative`, `.expectedBelowArrive`, `.arriveThenDrop` and `.uninit` of
GPUCore/Fault.lean, over programs of the barrier operations of threads.

* `AMDBar.AmdOp`: barrier init, drop, arrive (with an optional new expected count) and wait, on a
  barrier object named by a number. `AMDBar.AmdProg`: the operations of each thread and, as its
  parameter, the expected count of each barrier object initialized before the threads run.
* `AMDBar.AmdState` and `AMDBar.amdStep`: a run, one operation at a time; a wait blocks its thread
  until the phase it waits for (`AmdState.waitPhase`) completes. For the barrier drop races the
  state also records the phases each thread arrived in, the phases the waits waited for, and,
  for each thread, the waits that barrier-execute-before its next operation (`AmdState.seen`).
* The clauses, each a `@[clause]` with its registry entries of GPUCore/Registry/AMD.lean and
  GPUCore/Registry/Readings.lean: `AMDBar.DropNegative` (LLVM-BAR-DROP, the fault
  `barMisuse .dropNegative`), `AMDBar.ExpectedBelowArrive` (LLVM-BAR-EXPECTED,
  `.expectedBelowArrive`), `AMDBar.ArriveThenDrop` (LLVM-BAR-DROP-RACE, the formal barrier drop
  races, with the reading R-AMD-PARTICIPATES; `.arriveThenDrop`) and `AMDBar.Uninit`
  (LLVM-BAR-UNINIT, `.uninit`).
* `AMDBar.amdSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs, with
  no check at the end of a schedule; a program's `AgentProg.Triggers` and `AgentProg.FaultFree`
  are as in GPUCore/PTXBar.lean, decided by `decide`. `AMDBar.amdRun`: the state after the run of
  a schedule.
* `AMDBar.waitPhase_lt`, for every program, state, thread, barrier object and
  schedule: after a wait of a thread at an object, every later wait of that thread at that object
  waits for a later phase, so two waits of one thread at one object wait for distinct phases.
* Round 98 (BUGS.md B119), for every program, through `AgentProg.not_triggers_of_inv`, each a
  necessary condition whose converse does not hold: `AMDBar.uninit_of_triggers` (a drop, arrive
  or wait on an object that `par` does not initialize), `AMDBar.dropNegative_of_triggers` (a drop)
  and `AMDBar.expectedBelowArrive_of_triggers` (an arrive with a new expected count). Round 99,
  the same for `barMisuse .arriveThenDrop`: `AMDBar.arriveThenDrop_of_triggers` (a thread that
  arrives at an object and later, in program order, drops it, and a thread that waits at it).
  Also round 99, sufficient conditions for every program, in the schedule that runs one thread
  alone: `AMDBar.triggers_uninit_of_first` (a thread's first operation is a drop, arrive or wait
  on an object that `par` does not initialize), `AMDBar.triggers_dropNegative_of_first` (a first
  drop of an object of expected count 0) and `AMDBar.triggers_expectedBelowArrive_of_first` (a
  first arrive with the new expected count 0). And `AMDBar.triggers_arriveThenDrop_of_first`, in
  the schedule that runs a waiting thread once and then an arriving one: a thread starts with an
  arrive at an object of expected count 1 or 2 and then a drop of it, and another thread starts
  with a wait at it. None of the four is exact.

Readings and departures, each printed on its declaration:

* The model's barrier-modification-order of a barrier object is the order in which the run
  performs its init, drop and arrive operations, and its phases are read operationally: a phase
  completes when, after an arrive or a drop, the arrive count equals the expected count; the
  arrive count is then zero again and the expected count is kept.
* Barrier-participates-in, which the model leaves non-deterministic (its footnote 0), is read by
  the reading R-AMD-PARTICIPATES: a wait waits for the first phase of its object that is at or
  after the phase of its thread's last arrive at the object (the current phase, if the thread has
  not arrived at it) and after every phase that an earlier wait of its thread at the object waited
  for (`AmdState.waitPhase`); the arrives and drops of that phase, once it completes, are the
  operations that participate in the wait. The model's conditions that this choice meets: "X and
  W are both performed on the same barrier object" and "X is a barrier arrive or drop operation"
  (a phase is made of the arrives and drops of one object); "W -> X not in thread-barrier-order"
  (the thread of a wait is blocked until its phase completes, so no later operation of the thread
  is in it); "X does not barrier-participate-in another distinct barrier wait W' in the same
  thread as W" (a later wait of the thread waits for a later phase, `waitPhase_lt`);
  and the continuity and count conditions on the set of a wait's participants (a phase is the
  interval of the object's arrives and drops from arrive count zero to the arrive or drop at which
  the two counts are equal). Not checked: the dependent constraints of footnote 0, among them
  barrier phase separation, the consistency of barrier-executes-before with
  barrier-modification-order and that no barrier completes out of thin air (LLVM-BAR-NO-OOTA);
  where the model admits several participation relations the machine takes this one, so a wait
  that it leaves blocked may complete under another (a wait of a thread that has not arrived at
  the object waits for the current phase, not for one that completed earlier).
* Barrier arrive-then-drop is read by the formal barrier drop races (LLVM-BAR-DROP-RACE,
  audit 96 F2): a drop of a thread at an object races with an earlier arrive of the thread at
  the object when some wait waits for the arrive's phase and that phase completes, while no wait
  for it barrier-executes-before the drop (program order and participation, transitively:
  `AmdState.seen`). The informational note's description (LLVM-BAR-ARRIVE-DROP, which no clause
  carries) differs both ways: an arrive in a phase that no wait waits for is exempt from the
  formal rule (the program `arriveDrop` of GPUCoreTest/AMDBar.lean shows no fault), and a phase
  that completed before the drop races when its waits are all in other threads with no
  barrier-executes-before path to the drop, which the note allows. A later wait can make an
  earlier drop race: the fault shows at the first step at which the race is known, the drop, a
  wait for the phase, or the arrive or drop that completes it.
* A barrier object of the program's parameter is initialized before every operation of the run;
  an operation on a barrier object before any init of it is `Uninit`.
* Not transcribed: an init of an initialized object, an init of expected count zero, waits that
  never complete (LLVM-BAR-NEVER-COMPLETES, a liveness rule: such a wait leaves its thread
  blocked and shows no fault), barrier phase separation, and the model's relation to memory
  (LLVM-BAR-EXEC-ONLY).
-/

@[expose] public section

namespace GPUCore.AMDBar

open GPUCore.PTXBar (upd)

/-- A barrier operation of a thread, on the barrier object `o`. -/
inductive AmdOp where
  /-- Barrier init with the expected count `k`: the expected count of `o` becomes `k`, and its
  arrive count zero. -/
  | init (o : Nat) (k : Nat)
  /-- Barrier drop: the expected count of `o` decrements by one. -/
  | drop (o : Nat)
  /-- Barrier arrive: the arrive count of `o` increments by one, after its expected count becomes
  `k` when the operation gives one (`e = some k`). -/
  | arrive (o : Nat) (e : Option Nat)
  /-- Barrier wait: the thread waits until the phase of `o` that `AmdState.waitPhase` chooses
  completes (the phase of its last arrive at `o`, or the current phase of `o` if it has not
  arrived, and after the phase of its last wait at `o`). -/
  | wait (o : Nat)
  deriving DecidableEq, Repr

/-- A program of the barrier operations of threads: the operations of each thread, in program
order, and, as its parameter `par`, the expected count of each barrier object initialized before
the threads run (`none`: not initialized). -/
abbrev AmdProg := AgentProg AmdOp (Nat → Option Nat)

/-- The state of a run. A phase of a barrier object is named by its number; a pair `(o, p)` is
the phase `p` of the barrier object `o`. -/
structure AmdState where
  /-- The operations each thread has left. -/
  code : Nat → List AmdOp
  /-- Whether each barrier object has been initialized. -/
  inited : Nat → Bool
  /-- The expected count of each barrier object. -/
  expected : Nat → Nat
  /-- The arrive count of the current phase of each barrier object. -/
  count : Nat → Nat
  /-- The phases of each barrier object that have completed; the current phase is the next one. -/
  phase : Nat → Nat
  /-- The phases of each thread's arrives at each barrier object, the latest first. -/
  arrivals : Nat → Nat → List Nat
  /-- For each thread and barrier object, the first phase that a wait of the thread at the object
  may still wait for: one after the phase that the thread's last wait at the object waited for,
  zero before its first. -/
  fresh : Nat → Nat → Nat
  /-- The barrier object and phase each thread waits for, if any: it is blocked until that phase
  completes, and the record is cleared at its next step. -/
  waits : Nat → Option (Nat × Nat)
  /-- The phases that the waits of the run have waited for. -/
  waited : List (Nat × Nat)
  /-- For each thread, the phases of the waits that barrier-execute-before its next operation:
  the waits it has passed and, transitively, those that barrier-execute-before an arrive or a drop
  of a phase it has waited for. -/
  seen : Nat → List (Nat × Nat)
  /-- For each barrier object and phase, the phases of the waits that barrier-execute-before some
  arrive or drop of that phase (the `seen` of its thread at the operation). -/
  joined : Nat → Nat → List (Nat × Nat)
  /-- The phases that a drop forbids every wait to wait for, once they complete: each phase in
  which the dropping thread arrived at the dropped object and for which no wait
  barrier-executes-before the drop. -/
  banned : List (Nat × Nat)

/-- The initial state of the program `P`: each thread at the start of its operations, the barrier
objects of `P.par` initialized with their expected counts, no arrive, no completed phase, no wait
and no drop. -/
def amdInit (P : AmdProg) : AmdState where
  code := fun a => P.code.getD a []
  inited := fun o => (P.par o).isSome
  expected := fun o => (P.par o).getD 0
  count := fun _ => 0
  phase := fun _ => 0
  arrivals := fun _ _ => []
  fresh := fun _ _ => 0
  waits := fun _ => none
  waited := []
  seen := fun _ => []
  joined := fun _ _ => []
  banned := []

/-- Whether the thread `a` is blocked at `σ`: it waits for a phase that has not completed. -/
def AmdState.stalled (σ : AmdState) (a : Nat) : Bool :=
  match σ.waits a with
  | some (o, p) => decide (σ.phase o ≤ p)
  | none => false

/-- **The phase that a wait of the thread `a` at the barrier object `o` waits for at `σ`**, the
reading R-AMD-PARTICIPATES of barrier-participates-in: the first phase that is at or after the
phase of `a`'s last arrive at `o` (the current phase of `o`, if `a` has not arrived at it) and at
or after `σ.fresh a o`, that is after every phase that an earlier wait of `a` at `o` waited for.
The model's "W -> X not in thread-barrier-order<BO>" is why the phase is not before the
thread's last arrive (that arrive may participate in the wait, and a later operation of the
thread may not), and its "X does not barrier-participate-in another distinct barrier wait W' in
the same thread as W" is why it is after the phase of the thread's last wait at `o` (each arrive
or drop belongs to one phase, so two waits of one thread wait for distinct phases).
A wait for a phase that never completes leaves its thread blocked. -/
def AmdState.waitPhase (σ : AmdState) (a o : Nat) : Nat :=
  max (((σ.arrivals a o).head?).getD (σ.phase o)) (σ.fresh a o)

/-- The state `σ` after an arrive or a drop on the barrier object `o`: when the arrive count of
`o` equals its expected count, the current phase completes and the arrive count is zero again;
otherwise `σ`. -/
def AmdState.completePhase (σ : AmdState) (o : Nat) : AmdState :=
  if σ.count o = σ.expected o then
    { σ with phase := upd σ.phase o (σ.phase o + 1), count := upd σ.count o 0 }
  else σ

/-- The state `σ` when the thread `a` takes part with an arrive or a drop in the current phase of
the barrier object `o`: the waits that barrier-execute-before `a`'s operation (`σ.seen a`) are
recorded for that phase (`joined`), since its operations barrier-participate-in every wait for
it. -/
def AmdState.join (σ : AmdState) (a o : Nat) : AmdState :=
  { σ with
    joined := upd σ.joined o (upd (σ.joined o) (σ.phase o) (σ.seen a ++ σ.joined o (σ.phase o))) }

/-- The state `σ` after the thread `a` arrives at the barrier object `o`, whose expected count an
arrive with a new one has already updated: the arrive count of `o` increments, the arrive is
recorded for `a` with the current phase of `o` (`arrivals`, `join`), and the phase completes when
the two counts are equal (`completePhase`). -/
def AmdState.countArrive (σ : AmdState) (a o : Nat) : AmdState :=
  ({ σ with count := upd σ.count o (σ.count o + 1),
            arrivals := upd σ.arrivals a (upd (σ.arrivals a) o (σ.phase o :: σ.arrivals a o)) }.join
    a o).completePhase o

/-- The phases that a drop of the thread `a` at the barrier object `o` forbids at `σ` (barrier
drop races): each phase of `o` in which `a` arrived and for which no wait barrier-executes-before
the drop (`σ.seen a`). -/
def AmdState.dropBans (σ : AmdState) (a o : Nat) : List (Nat × Nat) :=
  ((σ.arrivals a o).filter fun q => decide ((o, q) ∉ σ.seen a)).map fun q => (o, q)

/-- The state `σ` when the thread `a`, not blocked, takes its next step: if it waited for the
phase `p` of the barrier object `o`, which has then completed, that wait and the waits that
barrier-execute-before the arrives and drops of the phase (`joined o p`) now barrier-execute-before
`a`'s next operation (`seen`), and `a` waits no more. -/
def AmdState.resume (σ : AmdState) (a : Nat) : AmdState :=
  match σ.waits a with
  | some (o, p) =>
    { σ with seen := upd σ.seen a ((o, p) :: σ.joined o p ++ σ.seen a),
             waits := upd σ.waits a none }
  | none => σ

/-- **barMisuse .uninit**, AMDGPUExecutionSynchronization.md, Informational Notes: "It is undefined
behavior to operate on an uninitialized barrier object." A drop, arrive or wait on the barrier
object `o` when no init of `o` has run and `o` is not initialized before the threads run. -/
@[clause Registry.llvm_bar_uninit]
def Uninit (σ : AmdState) (o : Nat) : Prop := σ.inited o = false

/-- `Uninit` is decidable: it is an equality of Booleans. -/
instance (σ : AmdState) (o : Nat) : Decidable (Uninit σ o) := instDecidableEqBool _ _

/-- **barMisuse .dropNegative**, AMDGPUExecutionSynchronization.md, Barrier Operations: "A barrier
drop cannot cause the expected count of the barrier object to become negative; otherwise, the
behavior is undefined." A drop on the barrier object `o` when its expected count is zero. -/
@[clause Registry.llvm_bar_drop_negative]
def DropNegative (σ : AmdState) (o : Nat) : Prop := σ.expected o = 0

/-- `DropNegative` is decidable: it is an equality of numbers. -/
instance (σ : AmdState) (o : Nat) : Decidable (DropNegative σ o) := Nat.decEq _ _

/-- **barMisuse .expectedBelowArrive**, AMDGPUExecutionSynchronization.md, Barrier Operations: "If
supported, an additional argument to arrive can also update the expected count of the barrier
object before the arrive count is incremented; the new expected count cannot be less than or equal
to the arrive count, otherwise the behavior is undefined." An arrive on the barrier object `o`
whose new expected count `k` is at most the arrive count of `o` before the arrive. -/
@[clause Registry.llvm_bar_expected_count]
def ExpectedBelowArrive (σ : AmdState) (o k : Nat) : Prop := k ≤ σ.count o

/-- `ExpectedBelowArrive` is decidable: it is an inequality of numbers. -/
instance (σ : AmdState) (o k : Nat) : Decidable (ExpectedBelowArrive σ o k) := Nat.decLe _ _

/-- **barMisuse .arriveThenDrop**, AMDGPUExecutionSynchronization.md, Barrier drop races: "For
every pair of barrier arrive A and barrier drop D performed on a barrier object BO, such that A ->
D in thread-barrier-order<BO>, one of the following must be true: A does not
barrier-participates-in any barrier wait. A barrier-participates-in at least one barrier wait W
such that W -> D in barrier-executes-before.". At `σ`, some phase that a drop
forbids (`banned`: the dropping thread arrived in it, so the arrive is before the drop in
thread-barrier-order, and no wait for it barrier-executes-before the drop) has completed and some
wait waits for it, so the arrive participates in that wait (R-AMD-PARTICIPATES). The informational
note's description of the rule (LLVM-BAR-ARRIVE-DROP) is not the clause: it would also forbid a
drop after an arrive in a phase that no wait waits for, and allow one after a phase that completed
before the drop whatever its waits. -/
@[clause Registry.llvm_bar_drop_race Registry.r_amd_participates]
def ArriveThenDrop (σ : AmdState) : Prop := ∃ x ∈ σ.banned, x ∈ σ.waited ∧ x.2 < σ.phase x.1

/-- `ArriveThenDrop` is decidable: it quantifies over the finite list `banned`. -/
instance (σ : AmdState) : Decidable (ArriveThenDrop σ) :=
  inferInstanceAs (Decidable (∃ x ∈ σ.banned, _))

/-- The outcome of an arrive, drop or wait whose next state is `σ`: the fault
`barMisuse .arriveThenDrop` when `σ` shows a barrier drop race (`ArriveThenDrop`), else `σ`. -/
def AmdState.checkRace (σ : AmdState) : Except Fault AmdState :=
  if ArriveThenDrop σ then .error (.barMisuse .arriveThenDrop) else .ok σ

/-- The thread `a` runs the operation `op` at `σ`: the fault it shows or the next state. A drop,
arrive or wait faults with `Uninit` first; a drop then with `DropNegative`, an arrive with a new
expected count with `ExpectedBelowArrive`; then each of the three with `ArriveThenDrop` at its
next state (`checkRace`). A drop records the phases it forbids (`dropBans`) and takes part in the
current phase (`join`); a wait waits for `σ.waitPhase a o`. An init runs without a fault.
`@[stratum U]`: `#lint_release` waives its equation lemmas `amdExec.eq_1` to `amdExec.eq_5`, which
`exec_wait` and `fresh_le_exec` use, only because the rules run on `amdExec` itself. -/
@[stratum U]
def amdExec (σ : AmdState) (a : Nat) : AmdOp → Except Fault AmdState
  | .init o k =>
    .ok { σ with inited := upd σ.inited o true, expected := upd σ.expected o k,
                 count := upd σ.count o 0 }
  | .drop o =>
    if Uninit σ o then .error (.barMisuse .uninit)
    else if DropNegative σ o then .error (.barMisuse .dropNegative)
    else (({ σ with expected := upd σ.expected o (σ.expected o - 1),
                    banned := σ.dropBans a o ++ σ.banned }.join a o).completePhase o).checkRace
  | .arrive o (some k) =>
    if Uninit σ o then .error (.barMisuse .uninit)
    else if ExpectedBelowArrive σ o k then .error (.barMisuse .expectedBelowArrive)
    else ({ σ with expected := upd σ.expected o k }.countArrive a o).checkRace
  | .arrive o none =>
    if Uninit σ o then .error (.barMisuse .uninit) else (σ.countArrive a o).checkRace
  | .wait o =>
    if Uninit σ o then .error (.barMisuse .uninit)
    else { σ with waits := upd σ.waits a (some (o, σ.waitPhase a o)),
                  fresh := upd σ.fresh a (upd (σ.fresh a) o (σ.waitPhase a o + 1)),
                  waited := (o, σ.waitPhase a o) :: σ.waited }.checkRace

/-- One step of the thread `a` of `P` at `σ`: `none` when `a` has no operation left or is blocked
at a wait (the step is skipped); otherwise `a` resumes from its last wait (`resume`) and its next
operation runs (`amdExec`). `@[stratum U]`, for its equation lemma `amdStep.eq_1`, which
`waitPhase_lt` uses (as `amdExec`). -/
@[stratum U]
def amdStep (_P : AmdProg) (σ : AmdState) (a : Nat) : Option (Except Fault AmdState) :=
  match σ.code a with
  | [] => none
  | op :: rest =>
    if σ.stalled a then none
    else some (amdExec { σ.resume a with code := upd σ.code a rest } a op)

/-- The schedule machine of the programs of the barrier operations of threads (`Sched` of
GPUCore/Fault.lean): the initial state `amdInit` and the step `amdStep`, with no check at the end
of a schedule. A program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of this
machine. -/
instance amdSched : Sched AmdOp (Nat → Option Nat) AmdState where
  start := amdInit
  next := amdStep

/-- The state after the run of `P` from `σ` along the schedule `s`, which names the thread of each
step: a skipped step leaves the state as it is, and the run gives `none` at the first step that
faults. `@[stratum U]`, for its equation lemma `amdRun.eq_def`, which `fresh_le_run` and
`waitPhase_lt` use (as `amdExec`). -/
@[stratum U]
def amdRun (P : AmdProg) : AmdState → List Nat → Option AmdState
  | σ, [] => some σ
  | σ, a :: s =>
    match amdStep P σ a with
    | none => amdRun P σ s
    | some (.error _) => none
    | some (.ok σ') => amdRun P σ' s

/-! ## Repeated waits -/

/-- `checkRace` gives `σ` or a fault: when it gives a state, it is `σ`. -/
private theorem checkRace_ok {σ σ' : AmdState} (h : σ.checkRace = .ok σ') : σ' = σ := by
  unfold AmdState.checkRace at h
  split at h
  · cases h
  · cases h; rfl

/-- `completePhase`, `join` and `countArrive` keep `fresh`. -/
private theorem countArrive_fresh (σ : AmdState) (a o : Nat) :
    (σ.countArrive a o).fresh = σ.fresh := by
  unfold AmdState.countArrive AmdState.completePhase AmdState.join
  split <;> rfl

/-- A drop keeps `fresh`. -/
private theorem drop_fresh (σ : AmdState) (e : Nat → Nat) (b : List (Nat × Nat)) (a o : Nat) :
    (({ σ with expected := e, banned := b }.join a o).completePhase o).fresh = σ.fresh := by
  unfold AmdState.completePhase AmdState.join
  split <;> rfl

/-- `resume` keeps `fresh`, `arrivals` and `phase`, so `waitPhase` too. -/
private theorem resume_waitPhase (σ : AmdState) (a b o : Nat) :
    (σ.resume b).fresh = σ.fresh ∧ (σ.resume b).waitPhase a o = σ.waitPhase a o := by
  unfold AmdState.resume
  split <;> exact ⟨rfl, rfl⟩

/-- **A wait waits for `waitPhase`**, for every state `σ`, thread `a` and barrier
object `o`: when `a`'s wait at `o` runs at `σ` without a fault, `a` waits for the phase
`σ.waitPhase a o`, and `fresh a o` becomes the phase after it. `@[stratum U]`. -/
@[stratum U]
theorem exec_wait {σ σ' : AmdState} {a o : Nat} (h : amdExec σ a (.wait o) = .ok σ') :
    σ'.waits a = some (o, σ.waitPhase a o) ∧ σ'.fresh a o = σ.waitPhase a o + 1 := by
  simp only [amdExec] at h
  split at h
  · cases h
  · have := checkRace_ok h
    subst this
    simp [upd]

/-- **No operation lowers `fresh`**, for every state `σ`, thread `b`, operation `op`, thread `a`
and barrier object `o`: when `b` runs `op` at `σ` without a fault, `σ.fresh a o` is at most its
value at the next state. `@[stratum U]`. -/
@[stratum U]
theorem fresh_le_exec {σ σ' : AmdState} {b : Nat} {op : AmdOp} (h : amdExec σ b op = .ok σ')
    (a o : Nat) : σ.fresh a o ≤ σ'.fresh a o := by
  cases op with
  | init o' k => cases h; exact Nat.le_refl _
  | drop o' =>
    simp only [amdExec] at h
    split at h
    · cases h
    · split at h
      · cases h
      · simp only [checkRace_ok h, drop_fresh, Nat.le_refl]
  | arrive o' e =>
    cases e with
    | some k =>
      simp only [amdExec] at h
      split at h
      · cases h
      · split at h
        · cases h
        · simp only [checkRace_ok h, countArrive_fresh, Nat.le_refl]
    | none =>
      simp only [amdExec] at h
      split at h
      · cases h
      · simp only [checkRace_ok h, countArrive_fresh, Nat.le_refl]
  | wait o' =>
    simp only [amdExec] at h
    split at h
    · cases h
    · rw [checkRace_ok h]
      have hm := Nat.le_max_right (((σ.arrivals b o').head?).getD (σ.phase o')) (σ.fresh b o')
      simp only [upd, AmdState.waitPhase]
      split
      · simp only [upd]
        split
        · subst_vars
          omega
        · subst_vars
          exact Nat.le_refl _
      · exact Nat.le_refl _

/-- No step lowers `fresh`, for every program `P`, state `σ` and threads `a` and `b`, barrier
object `o`: when the step of `b` at `σ` gives the state `σ'`, `σ.fresh a o ≤ σ'.fresh a o`
(`fresh_le_exec`). `@[stratum U]`. -/
@[stratum U]
theorem fresh_le_step {P : AmdProg} {σ σ' : AmdState} {b : Nat}
    (h : amdStep P σ b = some (.ok σ')) (a o : Nat) : σ.fresh a o ≤ σ'.fresh a o := by
  unfold amdStep at h
  split at h
  · cases h
  · split at h
    · cases h
    · cases h' : amdExec _ b _ with
      | error f => rw [h'] at h; cases h
      | ok σ₁ =>
        rw [h'] at h
        cases h
        have := fresh_le_exec h' a o
        rwa [show ({ σ.resume b with code := _ } : AmdState).fresh = σ.fresh from
          (resume_waitPhase σ a b o).1] at this

/-- No run lowers `fresh`, for every program `P`, state `σ`, schedule `s`, thread `a` and barrier
object `o`: when the run of `s` from `σ` gives the state `σ'`, `σ.fresh a o ≤ σ'.fresh a o`.
`@[stratum U]`. -/
@[stratum U]
theorem fresh_le_run {P : AmdProg} {σ σ' : AmdState} {s : List Nat}
    (h : amdRun P σ s = some σ') (a o : Nat) : σ.fresh a o ≤ σ'.fresh a o := by
  induction s generalizing σ with
  | nil => cases h; exact Nat.le_refl _
  | cons b s ih =>
    unfold amdRun at h
    split at h
    · exact ih h
    · cases h
    · rename_i σ₁ h₁
      exact Nat.le_trans (fresh_le_step h₁ a o) (ih h)

/-- **Two waits of one thread at one barrier object wait for distinct phases** (AMDGPUExecutionSynchronization.md, barrier-participates-in: "X does not barrier-participate-in
another distinct barrier wait W' in the same thread as W"), for every program `P`, state `σ`,
thread `a`, barrier object `o` and schedule `s`: when the next operation of `a` at `σ` is a wait
at `o` and `a` is not blocked, the run of `a :: s` from `σ`, whose first step is that wait (for
the phase `σ.waitPhase a o`, `exec_wait`), ends, if it shows no fault, in a state at which a wait
of `a` at `o` waits for a later phase. `@[stratum U]`. -/
@[stratum U]
theorem waitPhase_lt {P : AmdProg} {σ σ' : AmdState} {a o : Nat} {r : List AmdOp} {s : List Nat}
    (hc : σ.code a = .wait o :: r) (hs : σ.stalled a = false) (h : amdRun P σ (a :: s) = some σ') :
    σ.waitPhase a o < σ'.waitPhase a o := by
  unfold amdRun at h
  have hstep :
      amdStep P σ a = some (amdExec { σ.resume a with code := upd σ.code a r } a (.wait o)) := by
    simp [amdStep, hc, hs]
  rw [hstep] at h
  cases h₁ : amdExec { σ.resume a with code := upd σ.code a r } a (.wait o) with
  | error f => rw [h₁] at h; cases h
  | ok σ₁ =>
    rw [h₁] at h
    have hw := (exec_wait h₁).2
    have hr :
        ({ σ.resume a with code := upd σ.code a r } : AmdState).waitPhase a o = σ.waitPhase a o :=
      (resume_waitPhase σ a a o).2
    rw [hr] at hw
    have h₂ := fresh_le_run h a o
    have h₃ : σ'.fresh a o ≤ σ'.waitPhase a o := Nat.le_max_right _ _
    omega

/-! ## Which programs trigger `uninit`, `dropNegative` and `expectedBelowArrive` (BUGS.md B119)

The proofs of this section unfold `AmdState.checkRace`, `AmdState.completePhase` and
`AmdState.resume` by `unfold`, not by `simp`, so that no equation lemma of a definition that
reaches a clause is generated (`#lint_release` would find it unclassified); `amdExec` and
`amdStep` are `@[stratum U]`, so their equation lemmas are waived. -/

/-- A race check that faults gives `barMisuse .arriveThenDrop`. -/
private theorem checkRace_error {σ : AmdState} {f : Fault} (h : σ.checkRace = .error f) :
    f = .barMisuse .arriveThenDrop := by
  unfold AmdState.checkRace at h
  split at h
  · cases h
    rfl
  · cases h

/-- `AmdState.completePhase` leaves the operations left and the initialized objects as they
were. -/
private theorem completePhase_fields (σ : AmdState) (o : Nat) :
    (σ.completePhase o).code = σ.code ∧ (σ.completePhase o).inited = σ.inited := by
  unfold AmdState.completePhase
  split <;> exact ⟨rfl, rfl⟩

/-- `AmdState.resume` leaves the operations left and the initialized objects as they were. -/
private theorem resume_fields (σ : AmdState) (a : Nat) :
    (σ.resume a).code = σ.code ∧ (σ.resume a).inited = σ.inited := by
  unfold AmdState.resume
  split <;> exact ⟨rfl, rfl⟩

/-- An operation of the thread `a` that faults at `σ` with `uninit` is a drop, arrive or wait on
an object `o` that `σ` has not initialized; one that faults with `dropNegative` is a drop; one
that faults with `expectedBelowArrive` is an arrive with a new expected count. -/
private theorem amdExec_error {σ : AmdState} {a : Nat} {op : AmdOp} {f : Fault}
    (h : amdExec σ a op = .error f) :
    (f = .barMisuse .uninit → ∃ o, (op = .drop o ∨ (∃ e, op = .arrive o e) ∨ op = .wait o) ∧
      σ.inited o = false) ∧
    (f = .barMisuse .dropNegative → ∃ o, op = .drop o) ∧
    (f = .barMisuse .expectedBelowArrive → ∃ o k, op = .arrive o (some k)) := by
  cases op with
  | init o k =>
    simp only [amdExec] at h
    cases h
  | drop o =>
    simp only [amdExec] at h
    split at h
    · rename_i hu
      cases h
      exact ⟨fun _ => ⟨o, .inl rfl, hu⟩, nofun, nofun⟩
    · split at h
      · cases h
        exact ⟨nofun, fun _ => ⟨o, rfl⟩, nofun⟩
      · rw [checkRace_error h]
        exact ⟨nofun, nofun, nofun⟩
  | arrive o e =>
    cases e with
    | none =>
      simp only [amdExec] at h
      split at h
      · rename_i hu
        cases h
        exact ⟨fun _ => ⟨o, .inr (.inl ⟨none, rfl⟩), hu⟩, nofun, nofun⟩
      · rw [checkRace_error h]
        exact ⟨nofun, nofun, nofun⟩
    | some k =>
      simp only [amdExec] at h
      split at h
      · rename_i hu
        cases h
        exact ⟨fun _ => ⟨o, .inr (.inl ⟨some k, rfl⟩), hu⟩, nofun, nofun⟩
      · split at h
        · cases h
          exact ⟨nofun, nofun, fun _ => ⟨o, k, rfl⟩⟩
        · rw [checkRace_error h]
          exact ⟨nofun, nofun, nofun⟩
  | wait o =>
    simp only [amdExec] at h
    split at h
    · rename_i hu
      cases h
      exact ⟨fun _ => ⟨o, .inr (.inr rfl), hu⟩, nofun, nofun⟩
    · rw [checkRace_error h]
      exact ⟨nofun, nofun, nofun⟩

/-- An operation that runs with no fault at `σ` leaves the operations left as they were, and
initializes objects but leaves none uninitialized. -/
private theorem amdExec_ok {σ σ' : AmdState} {a : Nat} {op : AmdOp}
    (h : amdExec σ a op = .ok σ') :
    σ'.code = σ.code ∧ ∀ o, σ'.inited o = false → σ.inited o = false := by
  cases op with
  | init o k =>
    simp only [amdExec] at h
    cases h
    refine ⟨rfl, fun o' ho => ?_⟩
    by_cases hoo : o' = o
    · simp [upd, hoo] at ho
    · simpa [upd, hoo] using ho
  | drop o =>
    simp only [amdExec] at h
    split at h
    · cases h
    · split at h
      · cases h
      · rw [checkRace_ok h, (completePhase_fields _ o).1, (completePhase_fields _ o).2]
        exact ⟨rfl, fun _ ho => ho⟩
  | arrive o e =>
    cases e with
    | none =>
      simp only [amdExec] at h
      split at h
      · cases h
      · rw [checkRace_ok h]
        unfold AmdState.countArrive
        rw [(completePhase_fields _ o).1, (completePhase_fields _ o).2]
        exact ⟨rfl, fun _ ho => ho⟩
    | some k =>
      simp only [amdExec] at h
      split at h
      · cases h
      · split at h
        · cases h
        · rw [checkRace_ok h]
          unfold AmdState.countArrive
          rw [(completePhase_fields _ o).1, (completePhase_fields _ o).2]
          exact ⟨rfl, fun _ ho => ho⟩
  | wait o =>
    simp only [amdExec] at h
    split at h
    · cases h
    · rw [checkRace_ok h]
      exact ⟨rfl, fun _ ho => ho⟩

/-- A step of the thread `a` of `P` at `σ` that runs: `a`'s operations left are `op :: rest`, and
`op` runs (`amdExec`) after `a` resumes and its operations left become `rest`. -/
private theorem amdStep_some {P : AmdProg} {σ : AmdState} {a : Nat}
    {r : Except Fault AmdState} (h : Sched.next P σ a = some r) :
    ∃ op rest, σ.code a = op :: rest ∧
      amdExec { σ.resume a with code := upd σ.code a rest } a op = r := by
  change amdStep P σ a = _ at h
  simp only [amdStep] at h
  split at h
  · cases h
  · rename_i op rest hc
    split at h
    · cases h
    · exact ⟨op, rest, hc, Option.some.inj h⟩

/-- What every state `σ` of a run of `P` keeps of `P`: each thread's operations left are among
its operations in `P`, and an object that `σ` has not initialized is not initialized by `P.par`. -/
private structure AmdInv (P : AmdProg) (σ : AmdState) : Prop where
  /-- Each thread's operations left are among its operations in `P`. -/
  code : ∀ a op, op ∈ σ.code a → op ∈ P.code.getD a []
  /-- An object that is not initialized is not initialized before the threads run. -/
  inited : ∀ o, σ.inited o = false → P.par o = none

/-- `AmdInv` holds at the initial state. -/
private theorem inv_init (P : AmdProg) : AmdInv P (amdInit P) := by
  refine ⟨fun _ _ hm => hm, fun o h => ?_⟩
  change (P.par o).isSome = false at h
  cases hp : P.par o with
  | none => rfl
  | some k =>
    rw [hp] at h
    cases h

/-- `AmdInv` is kept by every step that runs with no fault. -/
private theorem inv_step {P : AmdProg} {σ σ' : AmdState} {a : Nat} (hI : AmdInv P σ)
    (e : Sched.next P σ a = some (.ok σ')) : AmdInv P σ' := by
  obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
  obtain ⟨h1, h2⟩ := amdExec_ok hx
  refine ⟨fun b op' hm => ?_, fun o ho => hI.inited o ?_⟩
  · rw [h1] at hm
    by_cases hb : b = a
    · rw [hb] at hm ⊢
      simp [upd] at hm
      exact hI.code a op' (by rw [hσ]; exact List.mem_cons_of_mem _ hm)
    · simp [upd, hb] at hm
      exact hI.code b op' hm
  · have h' : (σ.resume a).inited o = false := h2 o ho
    rwa [(resume_fields σ a).2] at h'

/-- An operation of a thread at a step of a run is among its operations in `P`. -/
private theorem mem_of_step {P : AmdProg} {σ : AmdState} {a : Nat} {op : AmdOp}
    {rest : List AmdOp} (hI : AmdInv P σ) (hσ : σ.code a = op :: rest) : op ∈ P.code.getD a [] :=
  hI.code a op (by rw [hσ]; exact List.mem_cons_self ..)

/-- **`barMisuse .uninit` needs an operation on an object not initialized before the threads
run**, for every program `P` of the barrier operations of threads: when `P` triggers
`barMisuse .uninit`, some thread `a` of `P` has a drop, an arrive or a wait on a barrier object
`o` that `P.par` does not initialize. The converse does not hold: a barrier init of `o` may run
before it. -/
@[stratum U]
theorem uninit_of_triggers {P : AmdProg} (h : P.Triggers (.barMisuse .uninit)) :
    ∃ a o, P.par o = none ∧ (AmdOp.drop o ∈ P.code.getD a [] ∨
      (∃ e, AmdOp.arrive o e ∈ P.code.getD a []) ∨ AmdOp.wait o ∈ P.code.getD a []) := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AmdInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e)
      (fun _ _ e => nomatch e) h
  intro σ a hI e
  obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
  obtain ⟨o, hop, hu⟩ := (amdExec_error hx).1 rfl
  have hu' : (σ.resume a).inited o = false := hu
  rw [(resume_fields σ a).2] at hu'
  have hm := mem_of_step hI hσ
  refine hn ⟨a, o, hI.inited o hu', ?_⟩
  rcases hop with rfl | ⟨e', rfl⟩ | rfl
  · exact .inl hm
  · exact .inr (.inl ⟨e', hm⟩)
  · exact .inr (.inr hm)

/-- **`barMisuse .dropNegative` needs a drop**, for every program `P` of the barrier operations
of threads: when `P` triggers `barMisuse .dropNegative`, some thread of `P` has a
barrier drop among its operations. The converse does not hold: the expected count of the object
must be zero when the drop runs. -/
@[stratum U]
theorem dropNegative_of_triggers {P : AmdProg} (h : P.Triggers (.barMisuse .dropNegative)) :
    ∃ a o, AmdOp.drop o ∈ P.code.getD a [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AmdInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e)
      (fun _ _ e => nomatch e) h
  intro σ a hI e
  obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
  obtain ⟨o, rfl⟩ := (amdExec_error hx).2.1 rfl
  exact hn ⟨a, o, mem_of_step hI hσ⟩

/-- **`barMisuse .expectedBelowArrive` needs an arrive with a new expected count**, for every
program `P` of the barrier operations of threads: when `P` triggers
`barMisuse .expectedBelowArrive`, some thread of `P` has an arrive that gives a new expected count
among its operations. The converse does not hold: the count must be at most the arrive count of
the object's current phase when the arrive runs. -/
@[stratum U]
theorem expectedBelowArrive_of_triggers {P : AmdProg}
    (h : P.Triggers (.barMisuse .expectedBelowArrive)) :
    ∃ a o k, AmdOp.arrive o (some k) ∈ P.code.getD a [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AmdInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e)
      (fun _ _ e => nomatch e) h
  intro σ a hI e
  obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
  obtain ⟨o, k, rfl⟩ := (amdExec_error hx).2.2 rfl
  exact hn ⟨a, o, k, mem_of_step hI hσ⟩

/-! ## Barrier drop races, for every program (BUGS.md B119)

`arriveThenDrop_of_triggers` runs `AgentProg.not_triggers_of_inv` with the invariant `DropInv`:
what the phases that a run records for arrives (`arrivals`), drops (`banned`) and waits
(`waited`) keep of the program text. -/

/-- A race check that faults was run at a state that shows a barrier drop race. -/
private theorem checkRace_race {σ : AmdState} {f : Fault} (h : σ.checkRace = .error f) :
    ArriveThenDrop σ := by
  unfold AmdState.checkRace at h
  split at h
  · assumption
  · cases h

/-- `AmdState.completePhase` leaves the operations left and the phases of arrives, drops and
waits as they were. -/
private theorem completePhase_keeps (σ : AmdState) (o : Nat) :
    (σ.completePhase o).code = σ.code ∧ (σ.completePhase o).arrivals = σ.arrivals ∧
      (σ.completePhase o).banned = σ.banned ∧ (σ.completePhase o).waited = σ.waited := by
  unfold AmdState.completePhase
  split <;> exact ⟨rfl, rfl, rfl, rfl⟩

/-- `AmdState.resume` leaves the phases of arrives, drops and waits as they were. -/
private theorem resume_keeps (σ : AmdState) (a : Nat) :
    (σ.resume a).arrivals = σ.arrivals ∧ (σ.resume a).banned = σ.banned ∧
      (σ.resume a).waited = σ.waited := by
  unfold AmdState.resume
  split <;> exact ⟨rfl, rfl, rfl⟩

/-- What the operation `op` of the thread `a` changes from `σ` to `τ`: not the operations left;
a phase of an arrive is new only for `a` at the object of `op`, an arrive; a phase forbidden by a
drop is new only when `op` is a drop of its object at which `a` arrived in it; and a phase of a
wait is new only when `op` is a wait at its object. -/
private def Tr (σ : AmdState) (a : Nat) (op : AmdOp) (τ : AmdState) : Prop :=
  τ.code = σ.code ∧
    (∀ b o q, q ∈ τ.arrivals b o → q ∈ σ.arrivals b o ∨ (b = a ∧ ∃ e, op = .arrive o e)) ∧
    (∀ x ∈ τ.banned, x ∈ σ.banned ∨ (op = .drop x.1 ∧ x.2 ∈ σ.arrivals a x.1)) ∧
    (∀ x ∈ τ.waited, x ∈ σ.waited ∨ op = .wait x.1)

/-- `Tr` holds from a state to itself. -/
private theorem tr_self (σ : AmdState) (a : Nat) (op : AmdOp) : Tr σ a op σ :=
  ⟨rfl, fun _ _ _ h => .inl h, fun _ h => .inl h, fun _ h => .inl h⟩

/-- An arrive of the thread `a` at the barrier object `o` changes the state as `Tr` says. -/
private theorem tr_countArrive (σ : AmdState) (a o : Nat) (e : Option Nat) :
    Tr σ a (.arrive o e) (σ.countArrive a o) := by
  unfold AmdState.countArrive
  obtain ⟨h1, h2, h3, h4⟩ := completePhase_keeps
    ({ σ with count := upd σ.count o (σ.count o + 1),
              arrivals := upd σ.arrivals a
                (upd (σ.arrivals a) o (σ.phase o :: σ.arrivals a o)) }.join a o) o
  refine ⟨h1, fun b o' q hq => ?_, fun x hx => .inl (by rw [h3] at hx; exact hx),
    fun x hx => .inl (by rw [h4] at hx; exact hx)⟩
  rw [h2] at hq
  by_cases hb : b = a
  · subst hb
    by_cases ho : o' = o
    · exact .inr ⟨rfl, e, by rw [ho]⟩
    · exact .inl (by simpa [AmdState.join, upd, ho] using hq)
  · exact .inl (by simpa [AmdState.join, upd, hb] using hq)

/-- The outcome `r` of a race check at a state `τ` that `Tr` relates to `σ`: the state it gives
is `τ`, and its fault shows a barrier drop race at `τ`. -/
private theorem tr_checkRace {σ τ : AmdState} {a : Nat} {op : AmdOp} {r : Except Fault AmdState}
    (ht : Tr σ a op τ) (h : τ.checkRace = r) :
    ∃ τ, Tr σ a op τ ∧ (∀ τ', r = .ok τ' → τ' = τ) ∧
      (r = .error (.barMisuse .arriveThenDrop) → ArriveThenDrop τ) :=
  ⟨τ, ht, fun _ h' => checkRace_ok (h.trans h'), fun h' => checkRace_race (h.trans h')⟩

/-- A fault other than `barMisuse .arriveThenDrop` gives no state and no barrier drop race. -/
private theorem tr_other {σ : AmdState} {a : Nat} {op : AmdOp} {f : Fault}
    (hf : f ≠ .barMisuse .arriveThenDrop) :
    ∃ τ, Tr σ a op τ ∧ (∀ τ', (.error f : Except Fault AmdState) = .ok τ' → τ' = τ) ∧
      ((.error f : Except Fault AmdState) = .error (.barMisuse .arriveThenDrop) →
        ArriveThenDrop τ) :=
  ⟨σ, tr_self σ a op, fun _ h => (nomatch h), fun h => absurd (Except.error.inj h) hf⟩

/-- **What an operation keeps.** The operation `op` of the thread `a` at `σ` gives a state `τ`
that `Tr` relates to `σ`, or a fault; when it faults with `barMisuse .arriveThenDrop`, some state
that `Tr` relates to `σ` shows a barrier drop race. -/
private theorem exec_tr {σ : AmdState} {a : Nat} {op : AmdOp} {r : Except Fault AmdState}
    (h : amdExec σ a op = r) :
    ∃ τ, Tr σ a op τ ∧ (∀ τ', r = .ok τ' → τ' = τ) ∧
      (r = .error (.barMisuse .arriveThenDrop) → ArriveThenDrop τ) := by
  subst h
  cases op with
  | init o k =>
    simp only [amdExec]
    refine ⟨_, ?_, fun _ h => (Except.ok.inj h).symm, fun h => (nomatch h)⟩
    exact ⟨rfl, fun _ _ _ h => .inl h, fun _ h => .inl h, fun _ h => .inl h⟩
  | drop o =>
    simp only [amdExec]
    split
    · exact tr_other nofun
    · split
      · exact tr_other nofun
      · refine tr_checkRace ?_ rfl
        obtain ⟨h1, h2, h3, h4⟩ := completePhase_keeps
          ({ σ with expected := upd σ.expected o (σ.expected o - 1),
                    banned := σ.dropBans a o ++ σ.banned }.join a o) o
        refine ⟨h1, fun _ _ _ hq => .inl (by rw [h2] at hq; exact hq), fun x hx => ?_,
          fun x hx => .inl (by rw [h4] at hx; exact hx)⟩
        rw [h3] at hx
        rcases List.mem_append.1 hx with hx | hx
        · unfold AmdState.dropBans at hx
          obtain ⟨q, hq, rfl⟩ := List.mem_map.1 hx
          exact .inr ⟨rfl, (List.mem_filter.1 hq).1⟩
        · exact .inl hx
  | arrive o e =>
    cases e with
    | none =>
      simp only [amdExec]
      split
      · exact tr_other nofun
      · exact tr_checkRace (tr_countArrive σ a o none) rfl
    | some k =>
      simp only [amdExec]
      split
      · exact tr_other nofun
      · split
        · exact tr_other nofun
        · exact tr_checkRace (tr_countArrive { σ with expected := upd σ.expected o k } a o _) rfl
  | wait o =>
    simp only [amdExec]
    split
    · exact tr_other nofun
    · refine tr_checkRace ?_ rfl
      refine ⟨rfl, fun _ _ _ h => .inl h, fun _ h => .inl h, fun x hx => ?_⟩
      rcases List.mem_cons.1 hx with rfl | hx
      · exact .inr rfl
      · exact .inl hx

/-- The thread `a` of `P` arrives at the barrier object `o` and later, in program order, drops
it. -/
private def ArriveDrop (P : AmdProg) (o : Nat) : Prop :=
  ∃ a e l₁ l₂, P.code.getD a [] = l₁ ++ AmdOp.drop o :: l₂ ∧ AmdOp.arrive o e ∈ l₁

/-- What every state `σ` of a run of `P` keeps of the text of `P`: each thread's operations left
follow the operations it has run, among which is an arrive at each object at which `σ` records
an arrive of the thread; a phase forbidden by a drop is of an object that some thread arrives at
and later drops; and a phase waited for is of an object that some thread waits at. -/
private structure DropInv (P : AmdProg) (σ : AmdState) : Prop where
  /-- The operations run, and the arrives among them. -/
  pre : ∀ a, ∃ l, P.code.getD a [] = l ++ σ.code a ∧
    ∀ o q, q ∈ σ.arrivals a o → ∃ e, AmdOp.arrive o e ∈ l
  /-- The phases forbidden by drops. -/
  banned : ∀ x ∈ σ.banned, ArriveDrop P x.1
  /-- The phases waited for. -/
  waited : ∀ x ∈ σ.waited, ∃ a, AmdOp.wait x.1 ∈ P.code.getD a []

/-- `DropInv` holds at the initial state. -/
private theorem dropInv_init (P : AmdProg) : DropInv P (amdInit P) :=
  ⟨fun _ => ⟨[], rfl, fun _ _ h => (nomatch h)⟩, fun _ h => (nomatch h), fun _ h => (nomatch h)⟩

/-- `DropInv` holds at every state that `Tr` relates to a state at which the thread `a`, with the
operations `op :: rest` left, has resumed and left `rest`, if it holds before. -/
private theorem dropInv_step {P : AmdProg} {σ τ : AmdState} {a : Nat} {op : AmdOp}
    {rest : List AmdOp} (hI : DropInv P σ) (hσ : σ.code a = op :: rest)
    (ht : Tr { σ.resume a with code := upd σ.code a rest } a op τ) : DropInv P τ := by
  obtain ⟨hc, harr, hban, hwait⟩ := ht
  obtain ⟨ka, kb, kw⟩ := resume_keeps σ a
  obtain ⟨la, hla, hla'⟩ := hI.pre a
  refine ⟨fun b => ?_, fun x hx => ?_, fun x hx => ?_⟩
  · obtain ⟨l, hl, hl'⟩ := hI.pre b
    by_cases hb : b = a
    · subst hb
      refine ⟨l ++ [op], ?_, fun o q hq => ?_⟩
      · rw [hc, hl, hσ]
        simp [upd]
      · rcases harr b o q hq with hq | ⟨-, e, rfl⟩
        · have hq' : q ∈ (σ.resume b).arrivals b o := hq
          rw [ka] at hq'
          obtain ⟨e, he⟩ := hl' o q hq'
          exact ⟨e, List.mem_append_left _ he⟩
        · exact ⟨e, by simp⟩
    · refine ⟨l, ?_, fun o q hq => ?_⟩
      · rw [hc]
        simpa [upd, hb] using hl
      · rcases harr b o q hq with hq | ⟨hb', -⟩
        · have hq' : q ∈ (σ.resume a).arrivals b o := hq
          rw [ka] at hq'
          exact hl' o q hq'
        · exact absurd hb' hb
  · rcases hban x hx with hx | ⟨rfl, hq⟩
    · have hx' : x ∈ (σ.resume a).banned := hx
      rw [kb] at hx'
      exact hI.banned x hx'
    · have hq' : x.2 ∈ (σ.resume a).arrivals a x.1 := hq
      rw [ka] at hq'
      obtain ⟨e, he⟩ := hla' x.1 x.2 hq'
      exact ⟨a, e, la, rest, by rw [hla, hσ], he⟩
  · rcases hwait x hx with hx | rfl
    · have hx' : x ∈ (σ.resume a).waited := hx
      rw [kw] at hx'
      exact hI.waited x hx'
    · exact ⟨a, by rw [hla, hσ]; simp⟩

/-- **`barMisuse .arriveThenDrop` needs an arrive before a drop and a wait**, for every program
`P` of the barrier operations of threads (BUGS.md B119): when `P` triggers
`barMisuse .arriveThenDrop`, there is a barrier object `o` at which some thread arrives and later,
in program order, drops (`l₁ ++ drop o :: l₂` with an arrive at `o` in `l₁`), and at which some
thread waits. The converse does not hold: the wait must wait for a phase of the dropping thread's
arrive that completes, and must not barrier-execute-before the drop. -/
@[stratum U]
theorem arriveThenDrop_of_triggers {P : AmdProg} (h : P.Triggers (.barMisuse .arriveThenDrop)) :
    ∃ o, (∃ a e l₁ l₂, P.code.getD a [] = l₁ ++ AmdOp.drop o :: l₂ ∧ AmdOp.arrive o e ∈ l₁) ∧
      ∃ a, AmdOp.wait o ∈ P.code.getD a [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (DropInv P) (dropInv_init P) ?_ (fun σ σ' a hI e => ?_)
      (fun _ _ e => by cases e) h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
    obtain ⟨τ, ht, -, hr⟩ := exec_tr hx
    obtain ⟨x, hb, hw, -⟩ := hr rfl
    have hJ := dropInv_step hI hσ ht
    exact hn ⟨x.1, hJ.banned x hb, hJ.waited x hw⟩
  · obtain ⟨op, rest, hσ, hx⟩ := amdStep_some e
    obtain ⟨τ, ht, hok, -⟩ := exec_tr hx
    rw [hok σ' rfl]
    exact dropInv_step hI hσ ht

/-! ## Sufficient conditions (BUGS.md B119) -/

/-- A fault of the first operation of a thread triggers it: when the operations of the thread `a`
of `P` start with `op`, and `op` faults with `f` at the initial state with `a`'s operations past
`op`, `P` triggers `f`, in the schedule that runs `a` alone. -/
private theorem triggers_alone {P : AmdProg} {a : Nat} {op : AmdOp} {rest : List AmdOp}
    {f : Fault} (ha : a < P.code.length) (hcode : P.code.getD a [] = op :: rest)
    (he : amdExec { amdInit P with code := upd (amdInit P).code a rest } a op = .error f) :
    P.Triggers f := by
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha]
    exact List.getElem_mem ha
  have hl := AgentProg.length_le_size hmem
  rw [hcode] at hl
  simp only [List.length_cons] at hl
  obtain ⟨k, hk⟩ : ∃ k, P.size = k + 1 := ⟨P.size - 1, by omega⟩
  refine ⟨List.replicate P.size a, mem_schedules.mpr ⟨List.length_replicate, fun b hb => ?_⟩, ?_⟩
  · rw [List.eq_of_mem_replicate hb]
    exact ha
  · have hc : (amdInit P).code a = op :: rest := hcode
    have e : Sched.next P (amdInit P) a = some (.error f) := by
      show amdStep P (amdInit P) a = _
      unfold amdStep
      rw [hc]
      exact congrArg some he
    show P.run (amdInit P) (List.replicate P.size a) = some f
    rw [hk, List.replicate_succ, AgentProg.run, e]

/-- **A first operation on an object not initialized before the threads run triggers
`barMisuse .uninit`**, for every program `P` of the barrier operations of threads (BUGS.md B119):
when the operations of a thread `a` of `P` start with a drop, an arrive or a wait on a barrier
object `o` that `P.par` does not initialize, `P` triggers `barMisuse .uninit`, in the schedule that
runs `a` alone. With `uninit_of_triggers`, a necessary condition, it brackets the programs that
trigger the fault; neither is exact, since an init may or may not run first. -/
@[stratum U]
theorem triggers_uninit_of_first {P : AmdProg} {a o : Nat} {op : AmdOp} {rest : List AmdOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = op :: rest)
    (hop : op = .drop o ∨ (∃ e, op = .arrive o e) ∨ op = .wait o) (hp : P.par o = none) :
    P.Triggers (.barMisuse .uninit) := by
  refine triggers_alone ha hcode ?_
  have hu : Uninit { amdInit P with code := upd (amdInit P).code a rest } o := by
    show (P.par o).isSome = false
    rw [hp]
    rfl
  rcases hop with rfl | ⟨_ | _, rfl⟩ | rfl <;> simp only [amdExec, hu, ↓reduceIte]

/-- **A first drop of an object of expected count zero triggers `barMisuse .dropNegative`**, for
every program `P` of the barrier operations of threads (BUGS.md B119): when the operations of a
thread `a` of `P` start with a drop of a barrier object `o` that `P.par` initializes with the
expected count 0, `P` triggers `barMisuse .dropNegative`, in the schedule that runs `a` alone. -/
@[stratum U]
theorem triggers_dropNegative_of_first {P : AmdProg} {a o : Nat} {rest : List AmdOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = .drop o :: rest)
    (hp : P.par o = some 0) : P.Triggers (.barMisuse .dropNegative) := by
  refine triggers_alone ha hcode ?_
  have hu : ¬ Uninit { amdInit P with code := upd (amdInit P).code a rest } o := by
    show ¬ (P.par o).isSome = false
    rw [hp]
    decide
  have hd : DropNegative { amdInit P with code := upd (amdInit P).code a rest } o := by
    show (P.par o).getD 0 = 0
    rw [hp]
    rfl
  simp only [amdExec, hu, hd, ↓reduceIte]

/-- **A first arrive with the new expected count zero triggers `barMisuse .expectedBelowArrive`**,
for every program `P` of the barrier operations of threads (BUGS.md B119): when the operations of a
thread `a` of `P` start with an arrive at a barrier object `o` that `P.par` initializes, giving the
new expected count 0, `P` triggers `barMisuse .expectedBelowArrive`, in the schedule that runs `a`
alone: the count is not above the arrive count 0. -/
@[stratum U]
theorem triggers_expectedBelowArrive_of_first {P : AmdProg} {a o : Nat} {rest : List AmdOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = .arrive o (some 0) :: rest)
    (hp : P.par o ≠ none) : P.Triggers (.barMisuse .expectedBelowArrive) := by
  refine triggers_alone ha hcode ?_
  have hu : ¬ Uninit { amdInit P with code := upd (amdInit P).code a rest } o := by
    show ¬ (P.par o).isSome = false
    cases h : P.par o
    · exact absurd h hp
    · simp
  have hx : ExpectedBelowArrive { amdInit P with code := upd (amdInit P).code a rest } o 0 :=
    Nat.zero_le _
  simp only [amdExec, hu, hx, ↓reduceIte]

/-- The operation lists of two distinct threads of a list of them have at most as many operations
together as the list. -/
private theorem length_add_le_sum {l : List (List AmdOp)} {a b : Nat} (ha : a < l.length)
    (hb : b < l.length) (hab : a ≠ b) :
    (l.getD a []).length + (l.getD b []).length ≤ (l.map List.length).sum := by
  have hle : ∀ (t : List (List AmdOp)) c, c < t.length →
      (t.getD c []).length ≤ (t.map List.length).sum := by
    intro t c hc
    have hmem : t.getD c [] ∈ t := by
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hc]
      exact List.getElem_mem hc
    exact AgentProg.length_le_size (P := (⟨t, fun _ => none⟩ : AmdProg)) hmem
  induction l generalizing a b with
  | nil => simp at ha
  | cons x t ih =>
    rw [List.map_cons, List.sum_cons]
    rcases a with _ | a <;> rcases b with _ | b
    · exact absurd rfl hab
    · have := hle t b (by simpa using hb)
      simp only [List.getD_cons_zero, List.getD_cons_succ]
      omega
    · have := hle t a (by simpa using ha)
      simp only [List.getD_cons_zero, List.getD_cons_succ]
      omega
    · have := ih (a := a) (b := b) (by simpa using ha) (by simpa using hb) (by omega)
      simp only [List.getD_cons_succ]
      omega

/-- **An arrive, a wait of another thread and then a drop trigger `barMisuse .arriveThenDrop`**,
for every program `P` of the barrier operations of threads (BUGS.md B119): when the operations of
a thread `a` of `P` start with an arrive at a barrier object `o` that gives no new expected count
and then a drop of `o`, the operations of another thread `b` start with a wait at `o`, and `P.par`
initializes `o` with the expected count 1 or 2, `P` triggers `barMisuse .arriveThenDrop`, in the
schedule that runs `b` once and then `a`. The wait waits for the phase 0 of `o`, in which `a`
arrives; no wait barrier-executes-before `a`'s drop, so the drop forbids the phase 0, which has
completed by the drop (at the arrive for the count 1, at the drop for the count 2). The condition
is not necessary: in `dropRace` of GPUCoreTest/AMDBar.lean the waiting thread arrives first. -/
@[stratum U]
theorem triggers_arriveThenDrop_of_first {P : AmdProg} {a b o k : Nat} {ra rb : List AmdOp}
    (ha : a < P.code.length) (hb : b < P.code.length) (hab : a ≠ b)
    (hca : P.code.getD a [] = .arrive o none :: .drop o :: ra)
    (hcb : P.code.getD b [] = .wait o :: rb) (hp : P.par o = some k) (hk : k = 1 ∨ k = 2) :
    P.Triggers (.barMisuse .arriveThenDrop) := by
  have hl := length_add_le_sum ha hb hab
  rw [hca, hcb] at hl
  simp only [List.length_cons] at hl
  obtain ⟨n, hn⟩ : ∃ n, P.size = n + 3 := ⟨P.size - 3, by unfold AgentProg.size; omega⟩
  refine ⟨b :: a :: a :: List.replicate n a, mem_schedules.mpr ⟨by simp [hn], fun c hc => ?_⟩, ?_⟩
  · simp only [List.mem_cons, List.mem_replicate] at hc
    omega
  · have hs : ∀ σ c, Sched.next P σ c = amdStep P σ c := fun _ _ => rfl
    have hu : ∀ σ o, Uninit σ o ↔ σ.inited o = false := fun _ _ => Iff.rfl
    have hd : ∀ σ o, DropNegative σ o ↔ σ.expected o = 0 := fun _ _ => Iff.rfl
    have hr : ∀ σ, ArriveThenDrop σ ↔ ∃ x ∈ σ.banned, x ∈ σ.waited ∧ x.2 < σ.phase x.1 :=
      fun _ => Iff.rfl
    have hc : ∀ σ : AmdState, σ.checkRace =
        if ArriveThenDrop σ then .error (.barMisuse .arriveThenDrop) else .ok σ := fun _ => rfl
    rw [List.getD_eq_getElem?_getD] at hca hcb
    show P.run (amdInit P) (b :: a :: a :: List.replicate n a) = some (.barMisuse .arriveThenDrop)
    rcases hk with rfl | rfl <;>
      simp [AgentProg.run, hs, amdStep, amdExec, amdInit, AmdState.stalled, AmdState.resume, upd,
        hca, hcb, hp, hab, hu, hd, hc, hr, AmdState.countArrive, AmdState.join,
        AmdState.completePhase, AmdState.dropBans, AmdState.waitPhase]

end GPUCore.AMDBar
