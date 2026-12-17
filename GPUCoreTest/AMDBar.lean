module

public import GPUCore.AMDBar

/-!
# The barrier faults of LLVM's AMDGPU barrier model

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/AMDBar.lean: for each of the
faults `barMisuse .uninit`, `.dropNegative`, `.expectedBelowArrive` and `.arriveThenDrop`, a
two-thread program that triggers it and a two-thread program that shows no fault and completes,
each decided by `decide`. `Completes` is completion in the machine of GPUCore/AMDBar.lean (its
operational reading of the model, with the reading R-AMD-PARTICIPATES of barrier-participates-in),
not in the model itself.

* `uninit`: a thread arrives at a barrier object that the other initializes; `initFirst`, where
  the init comes before an arrive at an object initialized before the threads run, which the
  other thread waits for, shows no fault.
* `dropNeg`: two drops of an object of expected count 1; `dropTwo`, of expected count 2, shows
  no fault.
* `expectedLow`: an arrive whose new expected count 1 is not above the arrive count 1;
  `expectedHigh`, a new expected count 2, shows no fault.
* `dropRace`: a thread arrives and drops, and the other thread's wait waits for
  the arrive's phase without barrier-executing-before the drop; `arriveWaitDrop`, where the
  dropping thread waits for the phase first, shows no fault, and so does `arriveDrop`, where no
  thread waits (the formal rule's exemption; the informational note would forbid it).
* Repeated waits: `twice`, the review's one-thread program, shows no fault and does
  not complete (its second wait has no phase to wait for); `twiceFed`, where a second thread
  completes a second phase, completes; `waitPhase_lt` at both.
* `#footprint` of `AMDBar.amdSched` and of `AMDBar.waitPhase_lt` (R-AMD-PARTICIPATES is printed
  as a reading), and `#lint_strata` of the eight `@[stratum U]` declarations of audit 96 F1
  (`amdExec`, `amdStep` and `amdRun`, whose equation lemmas the theorems use, and the five
  theorems).
* Round 98 (BUGS.md B119), the theorems for every program: `uninit_of_triggers` at `allInit`
  (three threads, ten operations, whose schedules are not enumerated) and `initOne`;
  `dropNegative_of_triggers` at `allInit` and `initOne`; `expectedBelowArrive_of_triggers` at
  `allInit` and `dropTwo`; and `#lint_strata` of the three.
* Round 99 (BUGS.md B119): `arriveThenDrop_of_triggers` at `dropRace`, which triggers, and at
  `allInit` (no drop) and `wideDrop` (three threads with ten operations, arrives and later drops
  of the same objects, and no wait), which do not; and `#lint_strata` of it.
* Round 99 (BUGS.md B119), the sufficient conditions for every program:
  `triggers_uninit_of_first` at `uninit` and `firsts` (three threads with ten operations, each
  starting with a faulting operation); `triggers_dropNegative_of_first` at `zeroDrop` and
  `firsts`; `triggers_expectedBelowArrive_of_first` at `zeroArrive` and `firsts`; and
  `#lint_strata` of the three.
* Round 99 round 2 (BUGS.md B119): `triggers_arriveThenDrop_of_first` at `waitArrive` (expected
  count 1) and `waitDrop` (three threads, expected count 2), which trigger; `waitThree`, of
  expected count 3, does not trigger `barMisuse .arriveThenDrop` (by `decide`), so the count bound
  of the condition is needed; and `#lint_strata` of it.
-/

@[expose] public section

namespace GPUCore.Tests.AMDBar

open GPUCore.AMDBar

/-- The operations that the threads of `P` have left after the run of the schedule `s` from `σ`
(`amdRun`), and the threads blocked at its end, or `none` when a step faults: `some 0` when the
run executes every operation and leaves no thread waiting. -/
def left (P : AmdProg) (σ : AmdState) (s : List Nat) : Option Nat :=
  (amdRun P σ s).map fun σ' => ((List.range P.code.length).map fun a =>
    (σ'.code a).length + if σ'.stalled a then 1 else 0).sum

/-- The program `P` completes in the machine of GPUCore/AMDBar.lean: the run of some schedule of
`P.size` steps executes every operation of every thread, with no fault on the way, and leaves no
thread waiting. It is completion in this machine, whose waits wait for the phases that
`AmdState.waitPhase` chooses (R-AMD-PARTICIPATES), not a valid execution of the model. -/
def Completes (P : AmdProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, left P (amdInit P) s = some 0

/-- `Completes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : AmdProg) : Decidable (Completes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- The barrier object 0 is initialized before the threads run, with the expected count `k`; no
other object is. -/
def only0 (k : Nat) : Nat → Option Nat := fun o => if o = 0 then some k else none

/-! ## `barMisuse .uninit` (LLVM-BAR-UNINIT) -/

/-- **Triggers.** One thread arrives at the barrier object 1, which the other initializes with the
expected count 1; when the arrive runs first, the object is not initialized. -/
def uninit : AmdProg := ⟨[[.arrive 1 none], [.init 1 1]], only0 1⟩

/-- `uninit` triggers `barMisuse .uninit`. -/
theorem uninit_triggers : uninit.Triggers (.barMisuse .uninit) := by decide

/-- **No fault.** One thread initializes the barrier object 1 and then arrives at the object 0,
initialized before the threads run with the expected count 1; the other waits for the phase of
object 0 and then arrives at object 1, so the init comes first. -/
def initFirst : AmdProg := ⟨[[.init 1 1, .arrive 0 none], [.wait 0, .arrive 1 none]], only0 1⟩

/-- `initFirst` shows no fault and completes in this machine (`Completes`). -/
theorem initFirst_faultFree : initFirst.FaultFree ∧ Completes initFirst := by decide

/-! ## `barMisuse .dropNegative` (LLVM-BAR-DROP) -/

/-- **Triggers.** Both threads drop the barrier object 0, of expected count 1: the second drop
finds the expected count zero. -/
def dropNeg : AmdProg := ⟨[[.drop 0], [.drop 0]], only0 1⟩

/-- `dropNeg` triggers `barMisuse .dropNegative`. -/
theorem dropNeg_triggers : dropNeg.Triggers (.barMisuse .dropNegative) := by decide

/-- **No fault.** The drops of `dropNeg`, on the barrier object 0 of expected count 2. -/
def dropTwo : AmdProg := ⟨[[.drop 0], [.drop 0]], only0 2⟩

/-- `dropTwo` shows no fault and completes in this machine (`Completes`). -/
theorem dropTwo_faultFree : dropTwo.FaultFree ∧ Completes dropTwo := by decide

/-! ## `barMisuse .expectedBelowArrive` (LLVM-BAR-EXPECTED) -/

/-- **Triggers.** Both threads arrive at the barrier object 0, of expected count 2, one with the
new expected count 1; when the other arrives first, the arrive count is already 1. -/
def expectedLow : AmdProg := ⟨[[.arrive 0 none], [.arrive 0 (some 1)]], only0 2⟩

/-- `expectedLow` triggers `barMisuse .expectedBelowArrive`. -/
theorem expectedLow_triggers : expectedLow.Triggers (.barMisuse .expectedBelowArrive) := by
  decide

/-- **No fault.** The arrives of `expectedLow`, with the new expected count 2, above the arrive
count in either order. -/
def expectedHigh : AmdProg := ⟨[[.arrive 0 none], [.arrive 0 (some 2)]], only0 2⟩

/-- `expectedHigh` shows no fault and completes in this machine (`Completes`). -/
theorem expectedHigh_faultFree : expectedHigh.FaultFree ∧ Completes expectedHigh := by decide

/-! ## `barMisuse .arriveThenDrop` (LLVM-BAR-DROP-RACE) -/

/-- **Triggers.** Both threads arrive at the barrier object 0, of expected count 2; one then
drops it, and the other waits for the phase of the arrives. The wait is in the other thread and
before nothing of the dropping thread, so it does not barrier-execute-before the drop, while the
dropping thread's arrive participates in it: a barrier drop race, whether the drop runs before
the phase completes or after (`dropRace_late`). -/
def dropRace : AmdProg := ⟨[[.arrive 0 none, .drop 0], [.arrive 0 none, .wait 0]], only0 2⟩

/-- `dropRace` triggers `barMisuse .arriveThenDrop`. -/
theorem dropRace_triggers : dropRace.Triggers (.barMisuse .arriveThenDrop) := by decide

/-- In the schedule [0, 1, 1, 0] of `dropRace` the phase completes, and the other thread's wait
passes, before the drop: the informational note (LLVM-BAR-ARRIVE-DROP) would allow the drop, and
the formal rule forbids it, since the wait does not barrier-execute-before the drop. -/
theorem dropRace_late :
    dropRace.run (amdInit dropRace) [0, 1, 1, 0] = some (.barMisuse .arriveThenDrop) := by decide

/-- **No fault.** The threads of `dropRace` each wait for the phase of their arrives, the dropping
thread before its drop, so the arrive participates in a wait that barrier-executes-before the
drop. -/
def arriveWaitDrop : AmdProg :=
  ⟨[[.arrive 0 none, .wait 0, .drop 0], [.arrive 0 none, .wait 0]], only0 2⟩

/-- `arriveWaitDrop` shows no fault and completes in this machine (`Completes`). -/
theorem arriveWaitDrop_faultFree : arriveWaitDrop.FaultFree ∧ Completes arriveWaitDrop := by
  decide

/-- **No fault.** Both threads arrive at the barrier object 0, of expected count 2, and one then
drops it; no thread waits. The formal barrier drop races exempt an arrive that participates in no
wait, so the drop shows no fault, also when it runs before the phase completes (the program that
the informational note's description forbids, and that triggered at round 96). -/
def arriveDrop : AmdProg := ⟨[[.arrive 0 none, .drop 0], [.arrive 0 none]], only0 2⟩

/-- `arriveDrop` shows no fault and completes in this machine (`Completes`). -/
theorem arriveDrop_faultFree : arriveDrop.FaultFree ∧ Completes arriveDrop := by decide

/-! ## Repeated waits -/

/-- **Audit 96 F1.** One thread arrives at the barrier object 0, of expected count 1, and then
waits for it twice: the arrive completes phase 0, and there is no second phase for the second
wait. -/
def twice : AmdProg := ⟨[[.arrive 0 none, .wait 0, .wait 0]], only0 1⟩

/-- `twice` shows no fault and does not complete: its first wait waits for phase 0, which its
arrive completed, and its second for phase 1 (`waitPhase_lt`), which no operation completes, so
the thread stays blocked. Before audit 96 F1's repair both waits waited for phase 0 and the
program completed. -/
theorem twice_stuck : twice.FaultFree ∧ ¬ Completes twice := by decide

/-- **No fault.** The thread of `twice` and a second thread that arrives at the barrier object 0
once more, completing the phase 1 that the second wait waits for. -/
def twiceFed : AmdProg := ⟨[[.arrive 0 none, .wait 0, .wait 0], [.arrive 0 none]], only0 1⟩

/-- `twiceFed` shows no fault and completes in this machine (`Completes`): its first thread waits
for two completed phases. -/
theorem twiceFed_faultFree : twiceFed.FaultFree ∧ Completes twiceFed := by decide

/-- The state of the program `P` after the run of the schedule `s` from its initial state, or the
initial state when a step faults. -/
def after (P : AmdProg) (s : List Nat) : AmdState := (amdRun P (amdInit P) s).getD (amdInit P)

/-- `waitPhase_lt` at `twice`: after the arrive, the first wait waits for phase 0, and the second
wait, after it, for a later phase. -/
theorem twice_lt {σ' : AmdState} (h : amdRun twice (after twice [0]) [0] = some σ') :
    (after twice [0]).waitPhase 0 0 < σ'.waitPhase 0 0 :=
  waitPhase_lt (r := [.wait 0]) (by decide) (by decide) h

/-- `waitPhase_lt` at `twiceFed`, along the schedule [0, 1] after the arrive: the first wait, the
second thread's arrive, then the second wait waits for a later phase. -/
theorem twiceFed_lt {σ' : AmdState} (h : amdRun twiceFed (after twiceFed [0]) [0, 1] = some σ') :
    (after twiceFed [0]).waitPhase 0 0 < σ'.waitPhase 0 0 :=
  waitPhase_lt (r := [.wait 0]) (by decide) (by decide) h

/-- The phases of `twice_lt` and `twiceFed_lt`: 0 for the first wait, 1 for the second. -/
theorem twice_phases :
    (after twice [0]).waitPhase 0 0 = 0 ∧ (after twice [0, 0]).waitPhase 0 0 = 1 ∧
      (after twiceFed [0]).waitPhase 0 0 = 0 ∧ (after twiceFed [0, 0, 1]).waitPhase 0 0 = 1 := by
  decide

/-! ## The clauses that the faults reach -/

/--
info: footprint of GPUCore.AMDBar.amdSched: 4 clauses
  GPUCore.AMDBar.ArriveThenDrop: LLVM-BAR-DROP-RACE, R-AMD-PARTICIPATES (isa), tiers {stated, reading}, status {active}
  GPUCore.AMDBar.DropNegative: LLVM-BAR-DROP (isa), tiers {stated}, status {active}
  GPUCore.AMDBar.ExpectedBelowArrive: LLVM-BAR-EXPECTED (isa), tiers {stated}, status {active}
  GPUCore.AMDBar.Uninit: LLVM-BAR-UNINIT (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.AMDBar.amdSched

/--
info: footprint of GPUCore.AMDBar.waitPhase_lt: 4 clauses
  GPUCore.AMDBar.ArriveThenDrop: LLVM-BAR-DROP-RACE, R-AMD-PARTICIPATES (isa), tiers {stated, reading}, status {active}
  GPUCore.AMDBar.DropNegative: LLVM-BAR-DROP (isa), tiers {stated}, status {active}
  GPUCore.AMDBar.ExpectedBelowArrive: LLVM-BAR-EXPECTED (isa), tiers {stated}, status {active}
  GPUCore.AMDBar.Uninit: LLVM-BAR-UNINIT (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.AMDBar.waitPhase_lt

/-- info: lint_strata: 8 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.AMDBar.amdExec GPUCore.AMDBar.amdStep GPUCore.AMDBar.amdRun
  GPUCore.AMDBar.exec_wait GPUCore.AMDBar.fresh_le_exec GPUCore.AMDBar.fresh_le_step
  GPUCore.AMDBar.fresh_le_run GPUCore.AMDBar.waitPhase_lt

/-! ## The theorems for every program (BUGS.md B119) -/

/-- **No `uninit`, `dropNegative` or `expectedBelowArrive`, by the theorems for every program.**
Three threads with ten operations (`3 ^ 10` schedules, which `decide` does not enumerate here) on
two barrier objects that `par` initializes, with arrives without a new expected count, waits and
no drop. -/
def allInit : AmdProg :=
  ⟨[[.arrive 0 none, .wait 0, .arrive 1 none, .wait 1], [.arrive 0 none, .arrive 1 none, .wait 0],
    [.wait 1, .arrive 0 none, .arrive 1 none]], fun _ => some 3⟩

/-- `allInit` does not trigger `barMisuse .uninit`, by `uninit_of_triggers`: `par` initializes
every object. -/
theorem allInit_not_uninit : ¬ allInit.Triggers (.barMisuse .uninit) := fun h => by
  obtain ⟨_, _, hp, -⟩ := uninit_of_triggers h
  cases hp

/-- `allInit` does not trigger `barMisuse .dropNegative`, by `dropNegative_of_triggers`: it has
no drop. -/
theorem allInit_not_dropNegative : ¬ allInit.Triggers (.barMisuse .dropNegative) := fun h => by
  obtain ⟨a, o, hm⟩ := dropNegative_of_triggers h
  rcases a with _ | _ | _ | a <;> simp [allInit] at hm

/-- `allInit` does not trigger `barMisuse .expectedBelowArrive`, by
`expectedBelowArrive_of_triggers`: no arrive gives a new expected count. -/
theorem allInit_not_expectedBelowArrive :
    ¬ allInit.Triggers (.barMisuse .expectedBelowArrive) := fun h => by
  obtain ⟨a, o, k, hm⟩ := expectedBelowArrive_of_triggers h
  rcases a with _ | _ | _ | a <;> simp [allInit] at hm

/-- **No `uninit` or `dropNegative`, by the theorems for every program.** `par` initializes the
barrier object 0 only; thread 0 initializes object 1 by a barrier init, and every drop, arrive or
wait is on object 0; no drop. -/
def initOne : AmdProg :=
  ⟨[[.init 1 2, .arrive 0 none, .arrive 0 (some 2)], [.arrive 0 none, .wait 0]], only0 2⟩

/-- `initOne` does not trigger `barMisuse .uninit`, by `uninit_of_triggers`: every drop, arrive
or wait is on the object that `par` initializes. -/
theorem initOne_not_uninit : ¬ initOne.Triggers (.barMisuse .uninit) := fun h => by
  obtain ⟨a, o, hp, hm⟩ := uninit_of_triggers h
  have ho : o ≠ 0 := by
    rintro rfl
    cases hp
  rcases a with _ | _ | a <;> simp [initOne, ho] at hm

/-- `initOne` does not trigger `barMisuse .dropNegative`, by `dropNegative_of_triggers`: it has
no drop. -/
theorem initOne_not_dropNegative : ¬ initOne.Triggers (.barMisuse .dropNegative) := fun h => by
  obtain ⟨a, o, hm⟩ := dropNegative_of_triggers h
  rcases a with _ | _ | a <;> simp [initOne] at hm

/-- `dropTwo` does not trigger `barMisuse .expectedBelowArrive`, by
`expectedBelowArrive_of_triggers`: it has no arrive. -/
theorem dropTwo_not_expectedBelowArrive :
    ¬ dropTwo.Triggers (.barMisuse .expectedBelowArrive) := fun h => by
  obtain ⟨a, o, k, hm⟩ := expectedBelowArrive_of_triggers h
  rcases a with _ | _ | a <;> simp [dropTwo] at hm

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.AMDBar.uninit_of_triggers GPUCore.AMDBar.dropNegative_of_triggers
  GPUCore.AMDBar.expectedBelowArrive_of_triggers

/-! ## Barrier drop races for every program (BUGS.md B119) -/

/-- `arriveThenDrop_of_triggers` at `dropRace`, which triggers `barMisuse .arriveThenDrop`: the
barrier object 0, at which thread 0 arrives and then drops, and thread 1 waits. -/
theorem dropRace_arriveDrop :
    ∃ o, (∃ a e l₁ l₂, dropRace.code.getD a [] = l₁ ++ AmdOp.drop o :: l₂ ∧
      AmdOp.arrive o e ∈ l₁) ∧ ∃ a, AmdOp.wait o ∈ dropRace.code.getD a [] :=
  arriveThenDrop_of_triggers dropRace_triggers

/-- `allInit` does not trigger `barMisuse .arriveThenDrop`, by `arriveThenDrop_of_triggers`: it
has no drop. -/
theorem allInit_not_arriveThenDrop : ¬ allInit.Triggers (.barMisuse .arriveThenDrop) := fun h => by
  obtain ⟨o, ⟨a, e, l₁, l₂, hl, -⟩, -⟩ := arriveThenDrop_of_triggers h
  have hm : AmdOp.drop o ∈ allInit.code.getD a [] := by
    rw [hl]
    exact List.mem_append_right _ (List.mem_cons_self ..)
  rcases a with _ | _ | _ | a <;> simp [allInit] at hm

/-- **No `arriveThenDrop`, by the theorem for every program.** Three threads with ten operations
(`3 ^ 10` schedules) on two barrier objects of expected count 3 that `par` initializes: threads 0
and 2 arrive at an object and later drop it, and no thread waits. -/
def wideDrop : AmdProg :=
  ⟨[[.arrive 0 none, .drop 0, .arrive 1 none, .drop 1], [.arrive 0 none, .arrive 1 none, .drop 1],
    [.arrive 1 none, .arrive 0 none, .drop 0]], fun _ => some 3⟩

/-- `wideDrop` does not trigger `barMisuse .arriveThenDrop`, by `arriveThenDrop_of_triggers`: no
thread waits. -/
theorem wideDrop_not_arriveThenDrop : ¬ wideDrop.Triggers (.barMisuse .arriveThenDrop) :=
  fun h => by
    obtain ⟨o, -, a, hw⟩ := arriveThenDrop_of_triggers h
    rcases a with _ | _ | _ | a <;> simp [wideDrop] at hw

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata GPUCore.AMDBar.arriveThenDrop_of_triggers

/-! ## Sufficient conditions for every program (BUGS.md B119) -/

/-- `triggers_uninit_of_first` at `uninit`: thread 0 starts with an arrive at the barrier object
1, which `par` does not initialize. -/
example : uninit.Triggers (.barMisuse .uninit) :=
  triggers_uninit_of_first (a := 0) (by decide) rfl (.inr (.inl ⟨none, rfl⟩)) rfl

/-- **Each of three faults, by the theorems for every program.** Three threads with ten
operations (`3 ^ 10` schedules, which `decide` does not enumerate here) on three barrier objects:
thread 0 starts with a wait at the object 2, which `par` does not initialize; thread 1 with a drop
of the object 1, of expected count 0; thread 2 with an arrive at the object 0, of expected count 3,
giving the new expected count 0. -/
def firsts : AmdProg :=
  ⟨[[.wait 2, .arrive 0 none, .arrive 1 none, .wait 0], [.drop 1, .arrive 0 none, .wait 1],
    [.arrive 0 (some 0), .arrive 1 none, .wait 0]],
    fun o => if o = 0 then some 3 else if o = 1 then some 0 else none⟩

/-- `triggers_uninit_of_first` at `firsts`, by its thread 0. -/
example : firsts.Triggers (.barMisuse .uninit) :=
  triggers_uninit_of_first (a := 0) (by decide) rfl (.inr (.inr rfl)) rfl

/-- A drop of a barrier object of expected count 0, and an arrive at it. -/
def zeroDrop : AmdProg := ⟨[[.drop 0], [.arrive 0 none]], only0 0⟩

/-- `triggers_dropNegative_of_first` at `zeroDrop`, by its thread 0. -/
example : zeroDrop.Triggers (.barMisuse .dropNegative) :=
  triggers_dropNegative_of_first (a := 0) (by decide) rfl rfl

/-- `triggers_dropNegative_of_first` at `firsts`, by its thread 1. -/
example : firsts.Triggers (.barMisuse .dropNegative) :=
  triggers_dropNegative_of_first (a := 1) (by decide) rfl rfl

/-- An arrive at a barrier object of expected count 2, and an arrive at it giving the new
expected count 0. -/
def zeroArrive : AmdProg := ⟨[[.arrive 0 none], [.arrive 0 (some 0)]], only0 2⟩

/-- `triggers_expectedBelowArrive_of_first` at `zeroArrive`, by its thread 1. -/
example : zeroArrive.Triggers (.barMisuse .expectedBelowArrive) :=
  triggers_expectedBelowArrive_of_first (a := 1) (by decide) rfl (by decide)

/-- `triggers_expectedBelowArrive_of_first` at `firsts`, by its thread 2. -/
example : firsts.Triggers (.barMisuse .expectedBelowArrive) :=
  triggers_expectedBelowArrive_of_first (a := 2) (by decide) rfl (by decide)

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.AMDBar.triggers_uninit_of_first GPUCore.AMDBar.triggers_dropNegative_of_first
  GPUCore.AMDBar.triggers_expectedBelowArrive_of_first

/-- A wait at a barrier object of expected count 1, and an arrive at it and a drop of it. -/
def waitArrive : AmdProg := ⟨[[.wait 0], [.arrive 0 none, .drop 0]], only0 1⟩

/-- `triggers_arriveThenDrop_of_first` at `waitArrive`: thread 1 arrives and drops, thread 0
waits, at the expected count 1. -/
example : waitArrive.Triggers (.barMisuse .arriveThenDrop) :=
  triggers_arriveThenDrop_of_first (a := 1) (b := 0) (by decide) (by decide) (by decide) rfl rfl rfl
    (.inl rfl)

/-- Three threads on two barrier objects of expected count 2: thread 0 arrives at the object 0,
drops it and waits at the object 1; thread 1 arrives at the object 1; thread 2 waits at the object
0 and arrives at the object 1. -/
def waitDrop : AmdProg :=
  ⟨[[.arrive 0 none, .drop 0, .wait 1], [.arrive 1 none], [.wait 0, .arrive 1 none]],
    fun o => if o ≤ 1 then some 2 else none⟩

/-- `triggers_arriveThenDrop_of_first` at `waitDrop`: thread 0 arrives and drops, thread 2 waits,
at the expected count 2. -/
example : waitDrop.Triggers (.barMisuse .arriveThenDrop) :=
  triggers_arriveThenDrop_of_first (a := 0) (b := 2) (by decide) (by decide) (by decide) rfl rfl
    rfl (.inr rfl)

/-- A wait at a barrier object of expected count 3, and an arrive at it and a drop of it. -/
def waitThree : AmdProg := ⟨[[.arrive 0 none, .drop 0], [.wait 0]], only0 3⟩

/-- `waitThree` does not trigger `barMisuse .arriveThenDrop`, though it has the operations of
`triggers_arriveThenDrop_of_first`: at the expected count 3, the phase 0 never completes, so no
drop race shows. -/
theorem waitThree_not_arriveThenDrop : ¬ waitThree.Triggers (.barMisuse .arriveThenDrop) := by
  decide

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata GPUCore.AMDBar.triggers_arriveThenDrop_of_first

end GPUCore.Tests.AMDBar
