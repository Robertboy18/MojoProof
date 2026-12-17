module

public import GPUCore.Fault
public import GPUCore.Lint
public import GPUCore.Registry.NVIDIA
public import GPUCore.Registry.Readings

/-!
# The barrier faults of PTX ISA 9.5

LANES.md A8 (BUGS.md B119) and REDESIGN.md 3.4: the stated rules of PTX ISA 9.5 on `bar` and
`barrier{.cta}` (§9.7.15.1) and on `barrier.cluster` (§9.7.15.3), as the faults `barMisuse` of
GPUCore/Fault.lean, and the valid phases of an mbarrier wait (§9.7.15.16.19), as the fault
`mbarLag`, over programs of barrier instructions.

* `PTXBar.Obj` and `PTXBar.BarOp`: the barrier objects (a named CTA barrier, the cluster barrier,
  an mbarrier) and the barrier instructions of an agent. `PTXBar.BarProg`: the instructions of
  each agent and, as its parameter, the arrivals that complete a phase of each object.
* `PTXBar.BarState`, `PTXBar.BarState.arrive` and `PTXBar.barStep`: a run, one instruction at a
  time. An object counts the arrivals of its current phase, and the phase completes, and the
  object is reinitialized, when the count reaches the program's need. `barrier{.cta}.sync`,
  `barrier{.cta}.red` and `barrier.cluster.wait` block their agent until the phase it arrived in
  completes; `barrier{.cta}.arrive`, `barrier.cluster.arrive`, `mbarrier.arrive` and the test
  `mbarrier.test_wait.parity` do not block.
* The clauses, each a `@[clause]` with its registry entry: `PTXBar.Overrun` (PTX-9.7.15.1-OVERRUN,
  the fault `barMisuse .overrun`), `PTXBar.RedMix` (PTX-9.7.15.1-RED-MIX, `barMisuse .redMix`),
  `PTXBar.ClusterTwice` (PTX-9.7.15.3-ONCE, `barMisuse .clusterTwice`) and `PTXBar.MbarLag` (the
  reading R-MBAR-VALID, `mbarLag`). `PTXBar.barStep` returns the fault of the first clause that
  holds of the instruction it runs.
* `PTXBar.barSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs, whose
  `AgentProg.run`, `AgentProg.Triggers` and `AgentProg.FaultFree` run them: a schedule names the
  agent of each step, a step of a blocked or finished agent is skipped, and a program triggers a
  fault when the run of some schedule of its length meets that fault first. Each schedule's run is
  a prefix of an interleaving, and every interleaving prefix is the run of such a schedule, since
  each step that runs uses one instruction. The schedules are a finite list, so both are decided
  by `decide`.

Theorems, for every program (BUGS.md B119):

* `PTXBar.redMix_of_triggers`: a program triggers `barMisuse .redMix` only when some agent has a
  `barrier{.cta}.red` on a CTA barrier `b` and some agent a `barrier{.cta}.sync` or
  `barrier{.cta}.arrive` on `b`.
* `PTXBar.clusterTwice_of_triggers`: a program triggers `barMisuse .clusterTwice` only when some
  agent has two or more `barrier.cluster.arrive` instructions.
* The converses do not hold: whether the phase of `b`, or of the cluster barrier, completes between
  the two instructions depends on the program's counts and on its other instructions.
* `PTXBar.mbarLag_of_triggers`: a program triggers `mbarLag` only when some agent tests an
  mbarrier `m` and some agent arrives at `m`; the converse does not hold either.
* `PTXBar.overrun_of_triggers`: a program triggers `barMisuse .overrun` only when some agent has a
  `barrier{.cta}` instruction on a CTA barrier `b` after another on `b`; also only necessary (the
  text's condition, an arrive followed by another instruction before the phase completes, is
  narrower).
* `PTXBar.barExec_error`, for every state, agent and instruction: `barExec` shows only `barMisuse`
  and `mbarLag` faults.

Sufficient conditions, for every program (BUGS.md B119), each an agent whose first
instructions show the fault when it runs alone from the initial state, or, for `redMix`, two agents
that run one instruction each:

* `PTXBar.clusterTwice_of_code`: an agent that starts with two `barrier.cluster.arrive`, when a
  phase of the cluster barrier needs two or more arrivals, triggers `barMisuse .clusterTwice`.
* `PTXBar.overrun_of_code`: an agent that starts with `barrier{.cta}.arrive b` and then a
  `barrier{.cta}` instruction on `b`, when a phase of `b` needs two or more arrivals, triggers
  `barMisuse .overrun`.
* `PTXBar.mbarLag_of_code`: an agent that starts with two `mbarrier.arrive` on an mbarrier `m` of
  expected count 1 and then a test of its phase 0 triggers `mbarLag`.
* `PTXBar.redMix_of_code`: an agent that starts with `barrier{.cta}.arrive b` and another that
  starts with `barrier{.cta}.red b`, when a phase of `b` needs two or more arrivals, trigger
  `barMisuse .redMix`.

These are not the converses of the necessary conditions above: a program whose faulting
instructions come after others, or whose counts differ, is covered by neither.

Readings and departures, each printed on its declaration:

* The agents of a program stand for warps at a CTA barrier, whose arrival PTX marks per warp
  (§9.7.15.1), and for threads at the cluster barrier and at an mbarrier. A program gives the
  number of arrivals that completes a phase of each object; the thread count of `barrier{.cta}`
  and the expected count of `mbarrier.init` are not instructions here.
* An mbarrier wait is the test of a phase, named by its software epoch: the phase the waiter means,
  whose parity the instruction carries (REDESIGN.md 3.4). `mbarLag` flags a test for a phase two or
  more phases before the current one; a test for a phase after the current one, which no waiter
  that advances its epoch on an observed completion makes, is not flagged.
* Only these four faults are transcribed: no other instruction, no memory access, no transaction
  count of an mbarrier, and none of the other rules of the three sections (the `.aligned` rule, the
  thread count, exited threads), nor the AMDGPU barrier rules of `BarRule`.
-/

@[expose] public section

namespace GPUCore.PTXBar

/-- A barrier object of a program: the named CTA barrier `b` of `barrier{.cta}` (PTX §9.7.15.1
numbers them 0 to 15), the cluster barrier of `barrier.cluster` (§9.7.15.3), or the mbarrier
object `m` (§9.7.15.16). -/
inductive Obj where
  /-- The named CTA barrier `b`. -/
  | cta (b : Nat)
  /-- The cluster barrier. -/
  | cluster
  /-- The mbarrier object `m`. -/
  | mbar (m : Nat)
  deriving DecidableEq, Repr

/-- A barrier instruction of an agent. -/
inductive BarOp where
  /-- `barrier{.cta}.arrive b`: arrive at the CTA barrier `b`, without waiting. -/
  | arrive (b : Nat)
  /-- `barrier{.cta}.sync b`: arrive at the CTA barrier `b` and wait until its phase completes. -/
  | sync (b : Nat)
  /-- `barrier{.cta}.red b`: arrive at the CTA barrier `b` with a reduction and wait until its
  phase completes. -/
  | red (b : Nat)
  /-- `barrier.cluster.arrive`: arrive at the cluster barrier, without waiting. -/
  | clusterArrive
  /-- `barrier.cluster.wait`: wait until the phase of the agent's last arrival at the cluster
  barrier completes (the current phase, if it has not arrived). -/
  | clusterWait
  /-- `mbarrier.arrive` on the mbarrier `m`: arrive, without waiting. -/
  | mbarArrive (m : Nat)
  /-- `mbarrier.test_wait.parity` on the mbarrier `m` for the phase `e`, the waiter's software
  epoch, whose parity `e % 2` the instruction carries: a test, which does not block. -/
  | mbarTest (m : Nat) (e : Nat)
  deriving DecidableEq, Repr

/-- The function `f` with the value `v` at `x`. -/
def upd {α β : Type} [DecidableEq α] (f : α → β) (x : α) (v : β) : α → β :=
  fun y => if y = x then v else f y

/-- A program of barrier instructions: the instructions of each agent, in program order (the
agent `a` runs `code[a]`), and, as its parameter `par`, the number of arrivals that completes a
phase of each object (the participating warps of a CTA barrier, the threads of the cluster, the
expected count of an mbarrier). -/
abbrev BarProg := AgentProg BarOp (Obj → Nat)

/-- The state of a run of a program of barrier instructions. -/
structure BarState where
  /-- The phases of each object that have completed; the current phase is the next one. -/
  phase : Obj → Nat
  /-- The arrivals of the current phase of each object. -/
  count : Obj → Nat
  /-- Whether the current phase of the CTA barrier `b` has an arrival by `barrier{.cta}.red`. -/
  red : Nat → Bool
  /-- Whether the current phase of the CTA barrier `b` has an arrival by `barrier{.cta}.sync` or
  `barrier{.cta}.arrive`. -/
  other : Nat → Bool
  /-- The instructions each agent has left. -/
  code : Nat → List BarOp
  /-- The phase of each agent's last arrival at each object, if it arrived. -/
  arrived : Nat → Obj → Option Nat
  /-- The object and phase each agent waits for, if any: it is blocked until that phase
  completes. -/
  waits : Nat → Option (Obj × Nat)

/-- The initial state of the program `P`: no phase completed, no arrival, no waiter, and each
agent at the start of its instructions. -/
def barInit (P : BarProg) : BarState where
  phase := fun _ => 0
  count := fun _ => 0
  red := fun _ => false
  other := fun _ => false
  code := fun a => P.code.getD a []
  arrived := fun _ _ => none
  waits := fun _ => none

/-- Whether the agent `a` is blocked at `σ`: it waits for a phase that has not completed. -/
def BarState.blocked (σ : BarState) (a : Nat) : Bool :=
  match σ.waits a with
  | some (o, p) => decide (σ.phase o ≤ p)
  | none => false

/-- The state after the agent `a` arrives at the object `o` of the program `P`: the arrival is
recorded for `a` with the current phase of `o`, and counted; when the count reaches `P.par o`,
the phase completes and the object is reinitialized (no arrival, and, for a CTA barrier, no
arrival kind). -/
def BarState.arrive (P : BarProg) (σ : BarState) (a : Nat) (o : Obj) : BarState :=
  let arrived := upd σ.arrived a (upd (σ.arrived a) o (some (σ.phase o)))
  if P.par o ≤ σ.count o + 1 then
    { σ with
      phase := upd σ.phase o (σ.phase o + 1)
      count := upd σ.count o 0
      red := fun b => if o = .cta b then false else σ.red b
      other := fun b => if o = .cta b then false else σ.other b
      arrived := arrived }
  else
    { σ with count := upd σ.count o (σ.count o + 1), arrived := arrived }

/-- **barMisuse .overrun**, PTX ISA 9.5 §9.7.15.1: "Care must be taken to keep a warp from
executing more barrier{.cta} instructions than intended (barrier{.cta}.arrive followed by any
other barrier{.cta} instruction to the same barrier) prior to the reset of the barrier." The agent
`a` issues a `barrier{.cta}` instruction on the CTA barrier `b` while its last arrival at `b` is in
the current phase of `b`, which has not completed. Only an arrival by `barrier{.cta}.arrive` can
be: `barrier{.cta}.sync` and `barrier{.cta}.red` block the agent until the phase completes. -/
@[clause Registry.ptx_bar_overrun]
def Overrun (σ : BarState) (a b : Nat) : Prop :=
  σ.arrived a (.cta b) = some (σ.phase (.cta b))

/-- `Overrun` is decidable: it is an equality of options. -/
instance (σ : BarState) (a b : Nat) : Decidable (Overrun σ a b) :=
  inferInstanceAs (Decidable (_ = _))

/-- **barMisuse .redMix**, PTX ISA 9.5 §9.7.15.1: "barrier{.cta}.red should not be intermixed with
barrier{.cta}.sync or barrier{.cta}.arrive using the same active barrier. Execution in this case is
unpredictable." An arrival at the CTA barrier `b` by `barrier{.cta}.red` (`isRed`) while the
current phase of `b` has an arrival by `barrier{.cta}.sync` or `barrier{.cta}.arrive`, or one by
either of these while it has an arrival by `barrier{.cta}.red`. -/
@[clause Registry.ptx_bar_red_mix]
def RedMix (σ : BarState) (b : Nat) (isRed : Bool) : Prop :=
  (isRed = true ∧ σ.other b = true) ∨ (isRed = false ∧ σ.red b = true)

/-- `RedMix` is decidable: it is a disjunction of conjunctions of Boolean equalities. The instance
is `instDecidableOr` itself, so that Lean abstracts no proof out of it (an untagged abstracted proof
that reaches the clause is unclassified by `#lint_release`). -/
instance (σ : BarState) (b : Nat) (isRed : Bool) : Decidable (RedMix σ b isRed) :=
  instDecidableOr

/-- **barMisuse .clusterTwice**, PTX ISA 9.5 §9.7.15.3: "Each thread must arrive at the barrier
only once before the barrier completes." The agent `a` issues `barrier.cluster.arrive` while its
last arrival at the cluster barrier is in the current phase, which has not completed. -/
@[clause Registry.ptx_cluster_once]
def ClusterTwice (σ : BarState) (a : Nat) : Prop :=
  σ.arrived a .cluster = some (σ.phase .cluster)

/-- `ClusterTwice` is decidable: it is an equality of options. -/
instance (σ : BarState) (a : Nat) : Decidable (ClusterTwice σ a) :=
  inferInstanceAs (Decidable (_ = _))

/-- **mbarLag**, a conservative refusal (R-MBAR-VALID, a reading of PTX ISA 9.5 §9.7.15.16.19:
"The test_wait and try_wait operations are valid only for : the current incomplete phase, for which
waitComplete returns False. the immediately preceding phase, for which waitComplete returns
True."). A test of the mbarrier `m` for the phase `e` when two or more phases of `m` completed
after `e`: `e` is neither the current phase of `m` nor the immediately preceding one, and its
parity names one of those instead. -/
@[clause Registry.r_mbar_valid]
def MbarLag (σ : BarState) (m e : Nat) : Prop :=
  e + 2 ≤ σ.phase (.mbar m)

/-- `MbarLag` is decidable: it is an inequality of numbers. The instance is `Nat.decLe` itself, so
that Lean abstracts no proof out of it (as for `RedMix`'s instance). -/
instance (σ : BarState) (m e : Nat) : Decidable (MbarLag σ m e) :=
  Nat.decLe _ _

/-- The agent `a` runs the CTA barrier instruction on `b` of `P` at `σ`: `barrier{.cta}.red`
when `isRed`, and `barrier{.cta}.sync` or `barrier{.cta}.arrive` otherwise, which waits when
`wait`. The fault `barMisuse .overrun` when `Overrun` holds, else `barMisuse .redMix` when
`RedMix` holds, else the state after the arrival, with the agent waiting for the phase it arrived
in when `wait`. -/
def ctaStep (P : BarProg) (σ : BarState) (a b : Nat) (isRed wait : Bool) :
    Except Fault BarState :=
  if Overrun σ a b then .error (.barMisuse .overrun)
  else if RedMix σ b isRed then .error (.barMisuse .redMix)
  else
    let σ₁ := if isRed then { σ with red := upd σ.red b true }
      else { σ with other := upd σ.other b true }
    let σ₂ := σ₁.arrive P a (.cta b)
    .ok (if wait then { σ₂ with waits := upd σ₂.waits a (some (.cta b, σ.phase (.cta b))) }
      else σ₂)

/-- The agent `a` of `P` runs the instruction `op` at `σ`: the fault it shows (`Overrun`,
`RedMix`, `ClusterTwice`, `MbarLag`) or the next state. The agent's instructions are not read:
`barStep` takes `op` from them. -/
def barExec (P : BarProg) (σ : BarState) (a : Nat) : BarOp → Except Fault BarState
  | .arrive b => ctaStep P σ a b false false
  | .sync b => ctaStep P σ a b false true
  | .red b => ctaStep P σ a b true true
  | .clusterArrive =>
    if ClusterTwice σ a then .error (.barMisuse .clusterTwice)
    else .ok (σ.arrive P a .cluster)
  | .clusterWait =>
    let p := (σ.arrived a .cluster).getD (σ.phase .cluster)
    .ok { σ with waits := upd σ.waits a (some (.cluster, p)) }
  | .mbarArrive m => .ok (σ.arrive P a (.mbar m))
  | .mbarTest m e => if MbarLag σ m e then .error .mbarLag else .ok σ

/-- One step of the agent `a` of `P` at `σ`: `none` when `a` has no instruction left or is
blocked (the step is skipped); otherwise its next instruction runs (`barExec`), and the step gives
the fault it shows or the next state. -/
def barStep (P : BarProg) (σ : BarState) (a : Nat) : Option (Except Fault BarState) :=
  match σ.code a with
  | [] => none
  | op :: rest =>
    if σ.blocked a then none
    else some (barExec P { σ with code := upd σ.code a rest } a op)

/-- The schedule machine of the programs of barrier instructions (`Sched` of GPUCore/Fault.lean):
the initial state `barInit`, the step `barStep`, and no check at the end of a schedule. A
program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of this machine. -/
instance barSched : Sched BarOp (Obj → Nat) BarState where
  start := barInit
  next := barStep


/-! ## Which programs trigger `barMisuse .redMix` and `.clusterTwice` (BUGS.md B119)

The proofs of this section unfold `ctaStep`, `barExec` and `barStep` by the `rfl` lemmas below and
by `unfold`, not by `simp`, so that no equation lemma of a definition that reaches a clause is
generated (`#lint_release` would find it unclassified). -/

/-- The state after the agent `a` of `P` runs the CTA barrier instruction on `b` with no fault, as
`ctaStep` gives it: the kind of the arrival recorded (`barrier{.cta}.red` when `isRed`), the arrival
(`BarState.arrive`), and the wait for the phase it arrived in when `wait`. -/
private def ctaArrive (P : BarProg) (σ : BarState) (a b : Nat) (isRed wait : Bool) : BarState :=
  let σ₁ := if isRed then { σ with red := upd σ.red b true }
    else { σ with other := upd σ.other b true }
  let σ₂ := σ₁.arrive P a (.cta b)
  if wait then { σ₂ with waits := upd σ₂.waits a (some (.cta b, σ.phase (.cta b))) } else σ₂

/-- `ctaStep`, by definition. -/
private theorem ctaStep_eq (P : BarProg) (σ : BarState) (a b : Nat) (isRed wait : Bool) :
    ctaStep P σ a b isRed wait =
      if Overrun σ a b then .error (.barMisuse .overrun)
      else if RedMix σ b isRed then .error (.barMisuse .redMix)
      else .ok (ctaArrive P σ a b isRed wait) := rfl

/-- `barExec` at `barrier.cluster.arrive`, by definition. -/
private theorem barExec_clusterArrive (P : BarProg) (σ : BarState) (a : Nat) :
    barExec P σ a .clusterArrive =
      if ClusterTwice σ a then .error (.barMisuse .clusterTwice)
      else .ok (σ.arrive P a .cluster) := rfl

/-- `barExec` at `barrier.cluster.wait`, by definition. -/
private theorem barExec_clusterWait (P : BarProg) (σ : BarState) (a : Nat) :
    barExec P σ a .clusterWait = .ok { σ with
      waits := upd σ.waits a (some (.cluster, (σ.arrived a .cluster).getD (σ.phase .cluster))) } :=
  rfl

/-- `barExec` at `mbarrier.arrive`, by definition. -/
private theorem barExec_mbarArrive (P : BarProg) (σ : BarState) (a m : Nat) :
    barExec P σ a (.mbarArrive m) = .ok (σ.arrive P a (.mbar m)) := rfl

/-- `barExec` at `mbarrier.test_wait.parity`, by definition. -/
private theorem barExec_mbarTest (P : BarProg) (σ : BarState) (a m e : Nat) :
    barExec P σ a (.mbarTest m e) = if MbarLag σ m e then .error .mbarLag else .ok σ := rfl

/-- An arrival leaves the instructions of every agent as they were. -/
private theorem arrive_code (P : BarProg) (σ : BarState) (a : Nat) (o : Obj) :
    (σ.arrive P a o).code = σ.code := by
  simp only [BarState.arrive]
  split <;> rfl

/-- An arrival of `a` at `o` records the current phase of `o` as `a`'s last arrival at `o`. -/
private theorem arrive_arrived (P : BarProg) (σ : BarState) (a : Nat) (o : Obj) :
    (σ.arrive P a o).arrived = upd σ.arrived a (upd (σ.arrived a) o (some (σ.phase o))) := by
  simp only [BarState.arrive]
  split <;> rfl

/-- An arrival at `o` leaves the last arrivals at every other object as they were. -/
private theorem arrive_arrived_ne {P : BarProg} {σ : BarState} {a a' : Nat} {o o' : Obj}
    (h : o' ≠ o) : (σ.arrive P a o).arrived a' o' = σ.arrived a' o' := by
  rw [arrive_arrived]
  by_cases ha : a' = a
  · rw [ha]
    simp [upd, h]
  · simp [upd, ha]

/-- An arrival marks no CTA barrier as having an arrival by `barrier{.cta}.red`. -/
private theorem arrive_red {P : BarProg} {σ : BarState} {a : Nat} {o : Obj} {b : Nat}
    (h : (σ.arrive P a o).red b = true) : σ.red b = true := by
  revert h
  simp only [BarState.arrive]
  split
  · intro h
    by_cases hb : o = .cta b <;> simp_all
  · exact id

/-- An arrival marks no CTA barrier as having an arrival by `barrier{.cta}.sync` or
`barrier{.cta}.arrive`. -/
private theorem arrive_other {P : BarProg} {σ : BarState} {a : Nat} {o : Obj} {b : Nat}
    (h : (σ.arrive P a o).other b = true) : σ.other b = true := by
  revert h
  simp only [BarState.arrive]
  split
  · intro h
    by_cases hb : o = .cta b <;> simp_all
  · exact id

/-- The CTA barrier instruction on `b`, with no fault, leaves the instructions of every agent, the
last arrivals at every object other than `b`, and the arrival kinds of every CTA barrier other
than `b` as they were, and marks `b` with the kind of its arrival only. -/
private theorem ctaArrive_fields (P : BarProg) (σ : BarState) (a b : Nat) (isRed wait : Bool) :
    (ctaArrive P σ a b isRed wait).code = σ.code ∧
    (∀ a' o, o ≠ .cta b → (ctaArrive P σ a b isRed wait).arrived a' o = σ.arrived a' o) ∧
    (∀ b', (ctaArrive P σ a b isRed wait).red b' = true →
      σ.red b' = true ∨ (isRed = true ∧ b' = b)) ∧
    (∀ b', (ctaArrive P σ a b isRed wait).other b' = true →
      σ.other b' = true ∨ (isRed = false ∧ b' = b)) := by
  cases isRed <;> cases wait <;> simp only [ctaArrive] <;>
    refine ⟨arrive_code .., fun a' o ho => arrive_arrived_ne ho, fun b' hb => ?_,
      fun b' hb => ?_⟩ <;>
    first
    | (have h := arrive_red hb; by_cases e : b' = b <;> simp_all [upd])
    | (have h := arrive_other hb; by_cases e : b' = b <;> simp_all [upd])

/-- An instruction of the agent `a` that runs with no fault, from `σ` to `σ'`: it leaves the
instructions of every agent as they were; the last arrival of every agent at the cluster barrier
too, unless the agent is `a` and the instruction `barrier.cluster.arrive`; and a CTA barrier `b`
has an arrival by `barrier{.cta}.red` at `σ'` only if it has one at `σ` or the instruction is
`barrier{.cta}.red b`, and one by `barrier{.cta}.sync` or `barrier{.cta}.arrive` only if it has
one at `σ` or the instruction is one of these on `b`. -/
private theorem barExec_ok {P : BarProg} {σ σ' : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .ok σ') :
    σ'.code = σ.code ∧
    (∀ a', (a' ≠ a ∨ op ≠ .clusterArrive) → σ'.arrived a' .cluster = σ.arrived a' .cluster) ∧
    (∀ b, σ'.red b = true → σ.red b = true ∨ op = .red b) ∧
    (∀ b, σ'.other b = true → σ.other b = true ∨ op = .sync b ∨ op = .arrive b) := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait = .ok σ' →
      σ'.code = σ.code ∧ (∀ a', σ'.arrived a' .cluster = σ.arrived a' .cluster) ∧
      (∀ b', σ'.red b' = true → σ.red b' = true ∨ (isRed = true ∧ b' = b)) ∧
      (∀ b', σ'.other b' = true → σ.other b' = true ∨ (isRed = false ∧ b' = b)) := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        obtain ⟨h1, h2, h3, h4⟩ := ctaArrive_fields P σ a b isRed wait
        exact ⟨h1, fun a' => h2 a' .cluster nofun, h3, h4⟩
  cases op with
  | arrive b =>
    obtain ⟨h1, h2, h3, h4⟩ := cta b false false h
    refine ⟨h1, fun a' _ => h2 a', fun b' hb => ?_, fun b' hb => ?_⟩
    · rcases h3 b' hb with e | ⟨e, _⟩
      · exact .inl e
      · cases e
    · rcases h4 b' hb with e | ⟨_, rfl⟩
      · exact .inl e
      · exact .inr (.inr rfl)
  | sync b =>
    obtain ⟨h1, h2, h3, h4⟩ := cta b false true h
    refine ⟨h1, fun a' _ => h2 a', fun b' hb => ?_, fun b' hb => ?_⟩
    · rcases h3 b' hb with e | ⟨e, _⟩
      · exact .inl e
      · cases e
    · rcases h4 b' hb with e | ⟨_, rfl⟩
      · exact .inl e
      · exact .inr (.inl rfl)
  | red b =>
    obtain ⟨h1, h2, h3, h4⟩ := cta b true true h
    refine ⟨h1, fun a' _ => h2 a', fun b' hb => ?_, fun b' hb => ?_⟩
    · rcases h3 b' hb with e | ⟨_, rfl⟩
      · exact .inl e
      · exact .inr rfl
    · rcases h4 b' hb with e | ⟨e, _⟩
      · exact .inl e
      · cases e
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
    · cases h
      refine ⟨arrive_code .., fun a' ha => ?_, fun _ hb => .inl (arrive_red hb),
        fun _ hb => .inl (arrive_other hb)⟩
      rcases ha with ha | ha
      · rw [arrive_arrived]
        simp [upd, ha]
      · exact absurd rfl ha
  | clusterWait =>
    rw [barExec_clusterWait] at h
    cases h
    exact ⟨rfl, fun _ _ => rfl, fun _ hb => .inl hb, fun _ hb => .inl hb⟩
  | mbarArrive m =>
    rw [barExec_mbarArrive] at h
    cases h
    exact ⟨arrive_code .., fun _ _ => arrive_arrived_ne nofun, fun _ hb => .inl (arrive_red hb),
      fun _ hb => .inl (arrive_other hb)⟩
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h
    · cases h
    · cases h
      exact ⟨rfl, fun _ _ => rfl, fun _ hb => .inl hb, fun _ hb => .inl hb⟩

/-- An instruction of the agent `a` at `σ` that shows `barMisuse .redMix`: an arrival by
`barrier{.cta}.red` at a CTA barrier `b` with an arrival by `barrier{.cta}.sync` or
`barrier{.cta}.arrive` in its current phase, or one of these with an arrival by
`barrier{.cta}.red`. -/
private theorem barExec_redMix {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .error (.barMisuse .redMix)) :
    ∃ b, (op = .red b ∧ σ.other b = true) ∨ ((op = .sync b ∨ op = .arrive b) ∧ σ.red b = true) := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait = .error (.barMisuse .redMix) →
      RedMix σ b isRed := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h
      · assumption
      · cases h
  cases op with
  | arrive b =>
    rcases cta b false false h with ⟨e, _⟩ | ⟨_, hr⟩
    · cases e
    · exact ⟨b, .inr ⟨.inr rfl, hr⟩⟩
  | sync b =>
    rcases cta b false true h with ⟨e, _⟩ | ⟨_, hr⟩
    · cases e
    · exact ⟨b, .inr ⟨.inl rfl, hr⟩⟩
  | red b =>
    rcases cta b true true h with ⟨_, ho⟩ | ⟨e, _⟩
    · exact ⟨b, .inl ⟨rfl, ho⟩⟩
    · cases e
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h <;> cases h
  | clusterWait =>
    rw [barExec_clusterWait] at h
    cases h
  | mbarArrive m =>
    rw [barExec_mbarArrive] at h
    cases h
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h <;> cases h

/-- An instruction of the agent `a` at `σ` that shows `barMisuse .clusterTwice`: a
`barrier.cluster.arrive` while `ClusterTwice` holds. -/
private theorem barExec_clusterTwice {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .error (.barMisuse .clusterTwice)) :
    op = .clusterArrive ∧ ClusterTwice σ a := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait ≠ .error (.barMisuse .clusterTwice) := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h <;> cases h
  cases op with
  | arrive b => exact absurd h (cta b false false)
  | sync b => exact absurd h (cta b false true)
  | red b => exact absurd h (cta b true true)
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · exact ⟨rfl, ‹_›⟩
    · cases h
  | clusterWait =>
    rw [barExec_clusterWait] at h
    cases h
  | mbarArrive m =>
    rw [barExec_mbarArrive] at h
    cases h
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h <;> cases h

/-- A step of the agent `a` of `P` at `σ` that runs: `a`'s instructions left are `op :: rest`, and
`op` runs (`barExec`) after they become `rest`. -/
private theorem barStep_some {P : BarProg} {σ : BarState} {a : Nat} {r : Except Fault BarState}
    (h : Sched.next P σ a = some r) :
    ∃ op rest, σ.code a = op :: rest ∧
      barExec P { σ with code := upd σ.code a rest } a op = r := by
  change barStep P σ a = _ at h
  unfold barStep at h
  split at h
  · cases h
  · rename_i op rest hc
    split at h
    · cases h
    · exact ⟨op, rest, hc, Option.some.inj h⟩

/-- **`barMisuse .redMix` needs both kinds of arrival at one CTA barrier**, for every program `P`
of barrier instructions: when `P` triggers `barMisuse .redMix`, some CTA barrier `b`
has a `barrier{.cta}.red` among the instructions of some agent `a` and a `barrier{.cta}.sync` or a
`barrier{.cta}.arrive` among those of some agent `a'`. -/
@[stratum U]
theorem redMix_of_triggers {P : BarProg} (h : P.Triggers (.barMisuse .redMix)) :
    ∃ b a a', BarOp.red b ∈ P.code.getD a [] ∧
      (BarOp.sync b ∈ P.code.getD a' [] ∨ BarOp.arrive b ∈ P.code.getD a' []) := by
  refine Classical.byContradiction fun hn => ?_
  refine AgentProg.not_triggers_of_inv (fun σ : BarState =>
      (∀ a op, op ∈ σ.code a → op ∈ P.code.getD a []) ∧
      (∀ b, σ.red b = true → ∃ a, BarOp.red b ∈ P.code.getD a []) ∧
      (∀ b, σ.other b = true →
        ∃ a, BarOp.sync b ∈ P.code.getD a [] ∨ BarOp.arrive b ∈ P.code.getD a []))
    ⟨fun _ _ hm => hm, (fun _ hb => by cases hb), (fun _ hb => by cases hb)⟩ ?_ ?_
    (fun _ _ e => by cases e) h
  · intro σ a ⟨hc, hr, ho⟩ e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    have hop := hc a op (by rw [hσ]; exact List.mem_cons_self ..)
    obtain ⟨b, ⟨rfl, hb⟩ | ⟨hk, hb⟩⟩ := barExec_redMix hx
    · obtain ⟨a', ha'⟩ := ho b hb
      exact hn ⟨b, a, a', hop, ha'⟩
    · obtain ⟨a', ha'⟩ := hr b hb
      rcases hk with rfl | rfl
      · exact hn ⟨b, a', a, ha', .inl hop⟩
      · exact hn ⟨b, a', a, ha', .inr hop⟩
  · intro σ σ' a ⟨hc, hr, ho⟩ e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨h1, -, h3, h4⟩ := barExec_ok hx
    have hop := hc a op (by rw [hσ]; exact List.mem_cons_self ..)
    refine ⟨fun a'' op' hm => ?_, fun b hb => ?_, fun b hb => ?_⟩
    · rw [h1] at hm
      by_cases ha : a'' = a
      · rw [ha] at hm ⊢
        simp [upd] at hm
        exact hc a op' (by rw [hσ]; exact List.mem_cons_of_mem _ hm)
      · simp [upd, ha] at hm
        exact hc a'' op' hm
    · rcases h3 b hb with e | rfl
      · exact hr b e
      · exact ⟨a, hop⟩
    · rcases h4 b hb with e | rfl | rfl
      · exact ho b e
      · exact ⟨a, .inl hop⟩
      · exact ⟨a, .inr hop⟩

/-- **`barMisuse .clusterTwice` needs two arrivals of one agent at the cluster barrier**, for every
program `P` of barrier instructions: when `P` triggers `barMisuse .clusterTwice`, some
agent `a` of `P` has two or more `barrier.cluster.arrive` among its instructions. -/
@[stratum U]
theorem clusterTwice_of_triggers {P : BarProg} (h : P.Triggers (.barMisuse .clusterTwice)) :
    ∃ a, 2 ≤ (P.code.getD a []).count .clusterArrive := by
  refine Classical.byContradiction fun hn => ?_
  refine AgentProg.not_triggers_of_inv (fun σ : BarState => ∀ a, ∃ pre,
      pre ++ σ.code a = P.code.getD a [] ∧
        (σ.arrived a .cluster ≠ none → BarOp.clusterArrive ∈ pre))
    (fun _ => ⟨[], rfl, fun h => absurd rfl h⟩) ?_ ?_ (fun _ _ e => by cases e) h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨rfl, htw⟩ := barExec_clusterTwice hx
    obtain ⟨pre, hpre, hin⟩ := hI a
    have htw' : σ.arrived a .cluster = some (σ.phase .cluster) := htw
    have hm : BarOp.clusterArrive ∈ pre := hin (by rw [htw']; nofun)
    apply hn
    refine ⟨a, ?_⟩
    rw [← hpre, hσ, List.count_append, List.count_cons_self]
    have := List.count_pos_iff.mpr hm
    omega
  · intro σ σ' a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨h1, h2, -, -⟩ := barExec_ok hx
    intro a''
    by_cases ha : a'' = a
    · rw [ha]
      obtain ⟨pre, hpre, hin⟩ := hI a
      rw [hσ] at hpre
      refine ⟨pre ++ [op], ?_, fun hne => ?_⟩
      · rw [h1, ← hpre]
        simp [upd]
      · by_cases hop : op = .clusterArrive
        · rw [hop]
          simp
        · rw [h2 a (.inr hop)] at hne
          exact List.mem_append_left _ (hin hne)
    · obtain ⟨pre, hpre, hin⟩ := hI a''
      refine ⟨pre, ?_, fun hne => hin ?_⟩
      · rw [h1]
        simpa [upd, ha] using hpre
      · rwa [h2 a'' (.inl ha)] at hne

/-- **The faults of a barrier instruction**, for every program `P`, state `σ`, agent `a` and
instruction `op`: when `barExec` runs `op` with a fault `f`, `f` is a `barMisuse` fault
(`Overrun`, `RedMix` or `ClusterTwice`) or `mbarLag` (`MbarLag`). The modules that run barrier
instructions as `barExec` (GPUCore/PTXAlloc.lean, GPUCore/PTXClc.lean) use it to exclude their own
faults at a barrier instruction. -/
@[stratum U]
theorem barExec_error {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp} {f : Fault}
    (h : barExec P σ a op = .error f) : (∃ m, f = .barMisuse m) ∨ f = .mbarLag := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait = .error f → ∃ m, f = .barMisuse m := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
      exact ⟨_, rfl⟩
    · split at h
      · cases h
        exact ⟨_, rfl⟩
      · cases h
  cases op with
  | arrive b => exact .inl (cta b false false h)
  | sync b => exact .inl (cta b false true h)
  | red b => exact .inl (cta b true true h)
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
      exact .inl ⟨_, rfl⟩
    · cases h
  | clusterWait => cases h
  | mbarArrive m => cases h
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h
    · cases h
      exact .inr rfl
    · cases h


/-- An arrival at `o` leaves the phase of every other object as it was. -/
private theorem arrive_phase_ne {P : BarProg} {σ : BarState} {a : Nat} {o o' : Obj}
    (h : o' ≠ o) : (σ.arrive P a o).phase o' = σ.phase o' := by
  simp only [BarState.arrive]
  split
  · simp [upd, h]
  · rfl

/-- An instruction of the agent `a` that runs with no fault, from `σ` to `σ'`, leaves the phase of
the mbarrier `m` as it was, unless it is `mbarrier.arrive` on `m`. -/
private theorem barExec_ok_mbar {P : BarProg} {σ σ' : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .ok σ') (m : Nat) :
    σ'.phase (.mbar m) = σ.phase (.mbar m) ∨ op = .mbarArrive m := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait = .ok σ' →
      σ'.phase (.mbar m) = σ.phase (.mbar m) := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        have e : (ctaArrive P σ a b isRed wait).phase (.mbar m) =
            ((if isRed then { σ with red := upd σ.red b true }
              else { σ with other := upd σ.other b true }).arrive P a (.cta b)).phase (.mbar m) := by
          cases wait <;> rfl
        rw [e, arrive_phase_ne (o := .cta b) (o' := .mbar m) nofun]
        cases isRed <;> rfl
  cases op with
  | arrive b => exact .inl (cta b false false h)
  | sync b => exact .inl (cta b false true h)
  | red b => exact .inl (cta b true true h)
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
    · cases h
      exact .inl (arrive_phase_ne (o := .cluster) (o' := .mbar m) nofun)
  | clusterWait =>
    rw [barExec_clusterWait] at h
    cases h
    exact .inl rfl
  | mbarArrive m' =>
    rw [barExec_mbarArrive] at h
    cases h
    by_cases hm : m = m'
    · subst hm
      exact .inr rfl
    · exact .inl (arrive_phase_ne (o := .mbar m') (o' := .mbar m) fun e => hm (Obj.mbar.inj e))
  | mbarTest m' e =>
    rw [barExec_mbarTest] at h
    split at h
    · cases h
    · cases h
      exact .inl rfl

/-- An instruction of the agent `a` at `σ` that shows `mbarLag`: a test of an mbarrier `m` for a
phase `e` with `MbarLag σ m e`. -/
private theorem barExec_mbarLag {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .error .mbarLag) : ∃ m e, op = .mbarTest m e ∧ MbarLag σ m e := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait ≠ .error .mbarLag := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
  cases op with
  | arrive b => exact absurd h (cta b false false)
  | sync b => exact absurd h (cta b false true)
  | red b => exact absurd h (cta b true true)
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
    · cases h
  | clusterWait => cases h
  | mbarArrive m => cases h
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h
    · rename_i hl
      exact ⟨m, e, rfl, hl⟩
    · cases h

/-- **`mbarLag` needs a test of an mbarrier and an arrival at it**, for every program `P` of
barrier instructions: when `P` triggers `mbarLag`, some agent `a` of `P` has a
`mbarrier.test_wait.parity` of an mbarrier `m` and some agent `a'` an `mbarrier.arrive` on `m`
among their instructions. -/
@[stratum U]
theorem mbarLag_of_triggers {P : BarProg} (h : P.Triggers .mbarLag) :
    ∃ a a' m e, BarOp.mbarTest m e ∈ P.code.getD a [] ∧ BarOp.mbarArrive m ∈ P.code.getD a' [] := by
  refine Classical.byContradiction fun hn => ?_
  refine AgentProg.not_triggers_of_inv (fun σ : BarState =>
      (∀ a op, op ∈ σ.code a → op ∈ P.code.getD a []) ∧
      (∀ m, σ.phase (.mbar m) ≠ 0 → ∃ a', BarOp.mbarArrive m ∈ P.code.getD a' []))
    ⟨fun _ _ hm => hm, fun _ h => absurd rfl h⟩ ?_ ?_ (fun _ _ e => by cases e) h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨m, e', rfl, hl⟩ := barExec_mbarLag hx
    have hl' : e' + 2 ≤ σ.phase (.mbar m) := hl
    obtain ⟨a', ha'⟩ := hI.2 m (by omega)
    exact hn ⟨a, a', m, e', hI.1 a _ (by rw [hσ]; exact List.mem_cons_self ..), ha'⟩
  · intro σ σ' a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    have hop : op ∈ P.code.getD a [] := hI.1 a op (by rw [hσ]; exact List.mem_cons_self ..)
    refine ⟨fun b op' hm => ?_, fun m hm => ?_⟩
    · rw [(barExec_ok hx).1] at hm
      by_cases hb : b = a
      · rw [hb] at hm ⊢
        simp [upd] at hm
        exact hI.1 a op' (by rw [hσ]; exact List.mem_cons_of_mem _ hm)
      · simp [upd, hb] at hm
        exact hI.1 b op' hm
    · rcases barExec_ok_mbar hx m with e' | e'
      · exact hI.2 m fun h0 => hm (e'.trans h0)
      · subst e'
        exact ⟨a, hop⟩


/-- An instruction of the agent `a` that runs with no fault, from `σ` to `σ'`, leaves the last
arrival of every agent `a'` at the CTA barrier `b` as it was, unless `a'` is `a` and the
instruction is a `barrier{.cta}` instruction on `b`. -/
private theorem barExec_ok_cta {P : BarProg} {σ σ' : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .ok σ') (a' b : Nat) :
    σ'.arrived a' (.cta b) = σ.arrived a' (.cta b) ∨
      (a' = a ∧ (op = .arrive b ∨ op = .sync b ∨ op = .red b)) := by
  have cta : ∀ b' isRed wait, ctaStep P σ a b' isRed wait = .ok σ' →
      σ'.arrived a' (.cta b) = σ.arrived a' (.cta b) ∨ (a' = a ∧ b' = b) := by
    intro b' isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        by_cases hb : b' = b
        · by_cases ha : a' = a
          · exact .inr ⟨ha, hb⟩
          · refine .inl ?_
            have e : (ctaArrive P σ a b' isRed wait).arrived =
                ((if isRed then { σ with red := upd σ.red b' true }
                  else { σ with other := upd σ.other b' true }).arrive P a (.cta b')).arrived := by
              cases wait <;> rfl
            rw [e, arrive_arrived]
            cases isRed <;> simp [upd, ha]
        · exact .inl ((ctaArrive_fields P σ a b' isRed wait).2.1 a' (.cta b)
            fun e => hb (Obj.cta.inj e).symm)
  cases op with
  | arrive b' =>
    rcases cta b' false false h with e | ⟨ha, rfl⟩
    · exact .inl e
    · exact .inr ⟨ha, .inl rfl⟩
  | sync b' =>
    rcases cta b' false true h with e | ⟨ha, rfl⟩
    · exact .inl e
    · exact .inr ⟨ha, .inr (.inl rfl)⟩
  | red b' =>
    rcases cta b' true true h with e | ⟨ha, rfl⟩
    · exact .inl e
    · exact .inr ⟨ha, .inr (.inr rfl)⟩
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
    · cases h
      exact .inl (arrive_arrived_ne nofun)
  | clusterWait =>
    rw [barExec_clusterWait] at h
    cases h
    exact .inl rfl
  | mbarArrive m =>
    rw [barExec_mbarArrive] at h
    cases h
    exact .inl (arrive_arrived_ne nofun)
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h
    · cases h
    · cases h
      exact .inl rfl

/-- An instruction of the agent `a` at `σ` that shows `barMisuse .overrun`: a `barrier{.cta}`
instruction on a CTA barrier `b` with `Overrun σ a b`. -/
private theorem barExec_overrun {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp}
    (h : barExec P σ a op = .error (.barMisuse .overrun)) :
    ∃ b, (op = .arrive b ∨ op = .sync b ∨ op = .red b) ∧ Overrun σ a b := by
  have cta : ∀ b isRed wait, ctaStep P σ a b isRed wait = .error (.barMisuse .overrun) →
      Overrun σ a b := by
    intro b isRed wait h
    rw [ctaStep_eq] at h
    split at h
    · assumption
    · split at h
      · cases h
      · cases h
  cases op with
  | arrive b => exact ⟨b, .inl rfl, cta b false false h⟩
  | sync b => exact ⟨b, .inr (.inl rfl), cta b false true h⟩
  | red b => exact ⟨b, .inr (.inr rfl), cta b true true h⟩
  | clusterArrive =>
    rw [barExec_clusterArrive] at h
    split at h
    · cases h
    · cases h
  | clusterWait => cases h
  | mbarArrive m => cases h
  | mbarTest m e =>
    rw [barExec_mbarTest] at h
    split at h
    · cases h
    · cases h

/-- **`barMisuse .overrun` needs two `barrier{.cta}` instructions on one barrier in one agent**, for
every program `P` of barrier instructions: when `P` triggers `barMisuse .overrun`, the
instructions of some agent `a` of `P` are `l₁ ++ op :: l₂`, with `op` a `barrier{.cta}`
instruction on a CTA barrier `b` and one on `b` in `l₁`. -/
@[stratum U]
theorem overrun_of_triggers {P : BarProg} (h : P.Triggers (.barMisuse .overrun)) :
    ∃ a b l₁ l₂ op, P.code.getD a [] = l₁ ++ op :: l₂ ∧
      (op = .arrive b ∨ op = .sync b ∨ op = .red b) ∧
      (BarOp.arrive b ∈ l₁ ∨ BarOp.sync b ∈ l₁ ∨ BarOp.red b ∈ l₁) := by
  refine Classical.byContradiction fun hn => ?_
  refine AgentProg.not_triggers_of_inv (fun σ : BarState => ∀ a, ∃ pre,
      pre ++ σ.code a = P.code.getD a [] ∧ ∀ b, σ.arrived a (.cta b) ≠ none →
        (BarOp.arrive b ∈ pre ∨ BarOp.sync b ∈ pre ∨ BarOp.red b ∈ pre))
    (fun _ => ⟨[], rfl, fun _ h => absurd rfl h⟩) ?_ ?_ (fun _ _ e => by cases e) h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨b, hop, hov⟩ := barExec_overrun hx
    obtain ⟨pre, hpre, hin⟩ := hI a
    have hov' : σ.arrived a (.cta b) = some (σ.phase (.cta b)) := hov
    exact hn ⟨a, b, pre, rest, op, by rw [← hpre, hσ], hop, hin b (by rw [hov']; nofun)⟩
  · intro σ σ' a hI e
    obtain ⟨op, rest, hσ, hx⟩ := barStep_some e
    obtain ⟨h1, -, -, -⟩ := barExec_ok hx
    intro a''
    by_cases ha : a'' = a
    · rw [ha]
      obtain ⟨pre, hpre, hin⟩ := hI a
      rw [hσ] at hpre
      refine ⟨pre ++ [op], ?_, fun b hne => ?_⟩
      · rw [h1, ← hpre]
        simp [upd]
      · rcases barExec_ok_cta hx a b with e' | ⟨-, hop⟩
        · rw [e'] at hne
          rcases hin b hne with m | m | m <;> simp [m]
        · rcases hop with rfl | rfl | rfl <;> simp
    · obtain ⟨pre, hpre, hin⟩ := hI a''
      refine ⟨pre, ?_, fun b hne => hin b ?_⟩
      · rw [h1]
        simpa [upd, ha] using hpre
      · rcases barExec_ok_cta hx a'' b with e' | ⟨ha', -⟩
        · rwa [e'] at hne
        · exact absurd ha' ha

/-! ## Programs that trigger `.clusterTwice`, `.overrun` and `mbarLag` (BUGS.md B119)

Sufficient conditions, for every program: an agent whose first instructions show the fault when
it runs alone from the initial state. The proofs run these steps by the `rfl` lemmas above, by
`split` on their conditions and by the lemmas below on `BarState.arrive`, not by `simp` on a
definition that reaches a clause. -/

/-- An arrival leaves the object and phase each agent waits for as they were. -/
private theorem arrive_waits (P : BarProg) (σ : BarState) (a : Nat) (o : Obj) :
    (σ.arrive P a o).waits = σ.waits := by
  simp only [BarState.arrive]
  split <;> rfl

/-- An arrival of `a` at `o` that leaves the phase of `o` incomplete (the count after it is below
`P.par o`) records as `a`'s last arrival at `o` the phase of `o` after it, which is the current
one. -/
private theorem arrived_of_lt {P : BarProg} {σ : BarState} {a : Nat} {o : Obj}
    (h : σ.count o + 1 < P.par o) :
    (σ.arrive P a o).arrived a o = some ((σ.arrive P a o).phase o) := by
  simp only [BarState.arrive]
  split
  · omega
  · simp [upd]

/-- An arrival at an object `o` whose phases each complete at one arrival (`P.par o ≤ 1`) completes
the current phase of `o`. -/
private theorem arrive_phase_of_le {P : BarProg} {σ : BarState} {a : Nat} {o : Obj}
    (h : P.par o ≤ 1) : (σ.arrive P a o).phase o = σ.phase o + 1 := by
  simp only [BarState.arrive]
  split
  · simp [upd]
  · omega

/-- An agent that waits for nothing is not blocked. -/
private theorem blocked_of_none {σ : BarState} {a : Nat} (h : σ.waits a = none) :
    σ.blocked a = false := by
  simp only [BarState.blocked, h]

/-- An agent `a` of `P` whose instructions are `op :: rest` is an agent of `P`, and `P` has at
least `rest.length + 1` instructions. -/
private theorem agent_of_getD {P : BarProg} {a : Nat} {op : BarOp} {rest : List BarOp}
    (h : P.code.getD a [] = op :: rest) : a < P.code.length ∧ rest.length + 1 ≤ P.size := by
  have hlt : a < P.code.length := Nat.lt_of_not_le fun hle => by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none hle] at h
    simp at h
  refine ⟨hlt, ?_⟩
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
    exact List.getElem_mem hlt
  have hs := AgentProg.length_le_size hmem
  rw [h, List.length_cons] at hs
  exact hs

/-- The run of a schedule that meets the fault `f` from `σ` meets it along every extension of the
schedule: the run of `P`'s schedule machine stops at the first fault, and its check at the end of
a schedule gives none. -/
private theorem run_append {P : BarProg} {f : Fault} :
    ∀ (s t : List Nat) (σ : BarState), P.run σ s = some f → P.run σ (s ++ t) = some f
  | [], _, _, h => by
    have h' : (none : Option Fault) = some f := h
    cases h'
  | a :: s, t, σ, h => by
    rw [List.cons_append, AgentProg.run]
    rw [AgentProg.run] at h
    cases hn : Sched.next P σ a with
    | none =>
      rw [hn] at h
      exact run_append s t σ h
    | some r =>
      cases r with
      | error e =>
        rw [hn] at h
        exact h
      | ok σ' =>
        rw [hn] at h
        exact run_append s t σ' h

/-- A schedule `a :: s` over the agents of `P`, of at most `P.size` steps, whose run from the
initial state meets the fault `f`, shows that `P` triggers `f`: the schedule of `P.size` steps that
continues it with the agent `a` meets `f` too. -/
private theorem triggers_of_run {P : BarProg} {f : Fault} {a : Nat} {s : List Nat}
    (hs : s.length + 1 ≤ P.size) (hk : ∀ x ∈ a :: s, x < P.code.length)
    (h : P.run (barInit P) (a :: s) = some f) : P.Triggers f := by
  refine ⟨(a :: s) ++ List.replicate (P.size - (s.length + 1)) a, mem_schedules.mpr ⟨?_, ?_⟩,
    run_append _ _ _ h⟩
  · simp only [List.length_append, List.length_cons, List.length_replicate]
    omega
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact hk x hx
    · rw [List.eq_of_mem_replicate hx]
      exact hk a (List.mem_cons_self ..)

/-- A step of the agent `a` at `σ`, which waits for nothing and has the instructions `op :: rest`
left, that runs `op` with no fault to `σ'`: the run of `a :: s` from `σ` is the run of `s` from
`σ'`. -/
private theorem run_step {P : BarProg} {σ σ' : BarState} {a : Nat} {op : BarOp}
    {rest : List BarOp} (s : List Nat) (hc : σ.code a = op :: rest) (hw : σ.waits a = none)
    (h : barExec P { σ with code := upd σ.code a rest } a op = .ok σ') :
    P.run σ (a :: s) = P.run σ' s := by
  have hn : Sched.next P σ a = some (.ok σ') := by
    change barStep P σ a = _
    unfold barStep
    rw [hc]
    simp only [blocked_of_none hw, Bool.false_eq_true, ↓reduceIte, h]
  rw [AgentProg.run, hn]

/-- A step of the agent `a` at `σ`, which waits for nothing and has the instructions `op :: rest`
left, whose instruction `op` shows the fault `f`: the run of `a :: s` from `σ` meets `f`. -/
private theorem run_fault {P : BarProg} {σ : BarState} {a : Nat} {op : BarOp}
    {rest : List BarOp} {f : Fault} (s : List Nat) (hc : σ.code a = op :: rest)
    (hw : σ.waits a = none) (h : barExec P { σ with code := upd σ.code a rest } a op = .error f) :
    P.run σ (a :: s) = some f := by
  have hn : Sched.next P σ a = some (.error f) := by
    change barStep P σ a = _
    unfold barStep
    rw [hc]
    simp only [blocked_of_none hw, Bool.false_eq_true, ↓reduceIte, h]
  rw [AgentProg.run, hn]

/-- `barrier.cluster.arrive` of an agent `a` with no arrival at the cluster barrier shows no
fault: `a` arrives. -/
private theorem barExec_clusterArrive_ok {P : BarProg} {σ : BarState} {a : Nat}
    (h : σ.arrived a .cluster = none) :
    barExec P σ a .clusterArrive = .ok (σ.arrive P a .cluster) := by
  rw [barExec_clusterArrive]
  split
  · rename_i h'
    have h'' : σ.arrived a .cluster = some (σ.phase .cluster) := h'
    rw [h] at h''
    cases h''
  · rfl

/-- `barrier.cluster.arrive` of the agent `a` after an arrival of `a` at the cluster barrier from
`σ` that leaves its phase incomplete shows `barMisuse .clusterTwice`, whatever the instructions
left. -/
private theorem barExec_clusterTwice_of {P : BarProg} {σ : BarState} {a : Nat}
    {c : Nat → List BarOp} (h : σ.count .cluster + 1 < P.par .cluster) :
    barExec P { σ.arrive P a .cluster with code := c } a .clusterArrive =
      .error (.barMisuse .clusterTwice) := by
  rw [barExec_clusterArrive]
  split
  · rfl
  · rename_i h'
    exact absurd (arrived_of_lt h) h'

/-- `barrier{.cta}.arrive b` of an agent `a` with no arrival at `b`, at a state where `b` has no
arrival by `barrier{.cta}.red`, shows no fault: `b` is marked with an arrival by
`barrier{.cta}.arrive`, and `a` arrives. -/
private theorem barExec_arrive_ok {P : BarProg} {σ : BarState} {a b : Nat}
    (h1 : σ.arrived a (.cta b) = none) (h2 : σ.red b = false) :
    barExec P σ a (.arrive b) =
      .ok ({ σ with other := upd σ.other b true }.arrive P a (.cta b)) := by
  show ctaStep P σ a b false false = _
  rw [ctaStep_eq]
  split
  · rename_i h
    have h' : σ.arrived a (.cta b) = some (σ.phase (.cta b)) := h
    rw [h1] at h'
    cases h'
  · split
    · rename_i h
      rcases h with ⟨h, -⟩ | ⟨-, h⟩
      · cases h
      · rw [h2] at h
        cases h
    · rfl

/-- A `barrier{.cta}` instruction on `b` of the agent `a` after an arrival of `a` at `b` from `σ`
that leaves the phase of `b` incomplete shows `barMisuse .overrun`, whatever the instructions
left. -/
private theorem barExec_overrun_of {P : BarProg} {σ : BarState} {a b : Nat} {op : BarOp}
    {c : Nat → List BarOp} (hop : op = .arrive b ∨ op = .sync b ∨ op = .red b)
    (h : σ.count (.cta b) + 1 < P.par (.cta b)) :
    barExec P { σ.arrive P a (.cta b) with code := c } a op = .error (.barMisuse .overrun) := by
  have key : ∀ isRed wait,
      ctaStep P { σ.arrive P a (.cta b) with code := c } a b isRed wait =
        .error (.barMisuse .overrun) := by
    intro isRed wait
    rw [ctaStep_eq]
    split
    · rfl
    · rename_i h'
      exact absurd (arrived_of_lt h) h'
  rcases hop with rfl | rfl | rfl
  · exact key false false
  · exact key false true
  · exact key true true

/-- `mbarrier.test_wait.parity` on `m` for the phase 0 of the agent `a` after two arrivals of `a`
at `m` from `σ`, where `m` is at phase 0 and each of its phases completes at one arrival, shows
`mbarLag`, whatever the instructions left. -/
private theorem barExec_mbarLag_of {P : BarProg} {σ : BarState} {a m : Nat}
    {c c' : Nat → List BarOp} (hp : P.par (.mbar m) ≤ 1) (h0 : σ.phase (.mbar m) = 0) :
    barExec P { { σ.arrive P a (.mbar m) with code := c' }.arrive P a (.mbar m) with code := c } a
      (.mbarTest m 0) = .error .mbarLag := by
  rw [barExec_mbarTest]
  split
  · rfl
  · rename_i h
    refine absurd ?_ h
    have e1 : ({ σ.arrive P a (.mbar m) with code := c' }.arrive P a (.mbar m)).phase (.mbar m) =
        (σ.arrive P a (.mbar m)).phase (.mbar m) + 1 := arrive_phase_of_le hp
    have e2 : (σ.arrive P a (.mbar m)).phase (.mbar m) = σ.phase (.mbar m) + 1 :=
      arrive_phase_of_le hp
    show 0 + 2 ≤ ({ σ.arrive P a (.mbar m) with code := c' }.arrive P a (.mbar m)).phase (.mbar m)
    omega

/-- An arrival at `o` that leaves the phase of `o` incomplete leaves the arrival kinds of every
CTA barrier as they were. -/
private theorem other_of_lt {P : BarProg} {σ : BarState} {a : Nat} {o : Obj}
    (h : σ.count o + 1 < P.par o) : (σ.arrive P a o).other = σ.other := by
  simp only [BarState.arrive]
  split
  · omega
  · rfl

/-- `barrier{.cta}.red b` of an agent `a'` with no arrival at `b`, after an arrival by
`barrier{.cta}.arrive b` of another agent `a` from `σ` that leaves the phase of `b` incomplete,
shows `barMisuse .redMix`, whatever the instructions left. -/
private theorem barExec_redMix_of {P : BarProg} {σ : BarState} {a a' b : Nat}
    {c : Nat → List BarOp} (hne : a ≠ a') (h : σ.arrived a' (.cta b) = none)
    (hc : σ.count (.cta b) + 1 < P.par (.cta b)) :
    barExec P { { σ with other := upd σ.other b true }.arrive P a (.cta b) with code := c } a'
      (.red b) = .error (.barMisuse .redMix) := by
  have hno : ({ σ with other := upd σ.other b true }.arrive P a (.cta b)).arrived a' (.cta b) =
      none := by
    rw [arrive_arrived]
    simp [upd, Ne.symm hne, h]
  have hother : ({ σ with other := upd σ.other b true }.arrive P a (.cta b)).other b = true := by
    rw [other_of_lt (σ := { σ with other := upd σ.other b true }) hc]
    simp [upd]
  show ctaStep P _ a' b true true = _
  rw [ctaStep_eq]
  split
  · rename_i h'
    have h'' : ({ σ with other := upd σ.other b true }.arrive P a (.cta b)).arrived a' (.cta b) =
        some (({ σ with other := upd σ.other b true }.arrive P a (.cta b)).phase (.cta b)) := h'
    rw [hno] at h''
    cases h''
  · split
    · rfl
    · rename_i _ h'
      exact absurd (Or.inl ⟨rfl, hother⟩) h'

/-- A list of instruction lists with a nonempty one has at least one instruction. -/
private theorem one_le_sum {L : List (List BarOp)} {k : Nat} (h : L.getD k [] ≠ []) :
    1 ≤ (L.map List.length).sum := by
  induction L generalizing k with
  | nil => simp at h
  | cons u L ih =>
    rw [List.map_cons, List.sum_cons]
    cases k with
    | zero =>
      cases u with
      | nil => simp at h
      | cons x xs =>
        simp only [List.length_cons]
        omega
    | succ k =>
      rw [List.getD_cons_succ] at h
      have := ih h
      omega

/-- A list of instruction lists with two nonempty ones, at different indices, has at least two
instructions. -/
private theorem two_le_sum {L : List (List BarOp)} {k k' : Nat} (hne : k ≠ k')
    (h : L.getD k [] ≠ []) (h' : L.getD k' [] ≠ []) : 2 ≤ (L.map List.length).sum := by
  induction L generalizing k k' with
  | nil => simp at h
  | cons u L ih =>
    rw [List.map_cons, List.sum_cons]
    cases k with
    | zero =>
      cases k' with
      | zero => exact absurd rfl hne
      | succ k' =>
        rw [List.getD_cons_succ] at h'
        have := one_le_sum h'
        cases u with
        | nil => simp at h
        | cons x xs =>
          simp only [List.length_cons]
          omega
    | succ k =>
      rw [List.getD_cons_succ] at h
      cases k' with
      | zero =>
        have := one_le_sum h
        cases u with
        | nil => simp at h'
        | cons x xs =>
          simp only [List.length_cons]
          omega
      | succ k' =>
        rw [List.getD_cons_succ] at h'
        have := ih (by omega) h h'
        omega

/-- **An agent that starts with two `barrier.cluster.arrive` triggers `barMisuse .clusterTwice`**
when a phase of the cluster barrier needs two or more arrivals, for every program `P` of barrier
instructions (BUGS.md B119): the agent `a` runs alone from the initial state; its first
arrival leaves the phase incomplete, and its second is in the same phase. -/
@[stratum U]
theorem clusterTwice_of_code {P : BarProg} {a : Nat} {rest : List BarOp}
    (ha : P.code.getD a [] = .clusterArrive :: .clusterArrive :: rest)
    (hp : 2 ≤ P.par .cluster) : P.Triggers (.barMisuse .clusterTwice) := by
  obtain ⟨hlt, hsz⟩ := agent_of_getD ha
  refine triggers_of_run (a := a) (s := [a])
    (by simp only [List.length_cons, List.length_nil] at hsz ⊢; omega) (by simp [hlt]) ?_
  refine Eq.trans (run_step (σ := barInit P) (op := .clusterArrive)
    (rest := .clusterArrive :: rest) _ ha rfl (barExec_clusterArrive_ok (by rfl))) ?_
  refine run_fault (op := .clusterArrive) (rest := rest) _ ?_ ?_
    (barExec_clusterTwice_of (by show 0 + 1 < P.par .cluster; omega))
  · simp [arrive_code, upd]
  · simp [arrive_waits, barInit]

/-- **An agent that starts with `barrier{.cta}.arrive b` and then another `barrier{.cta}`
instruction on `b` triggers `barMisuse .overrun`** when a phase of `b` needs two or more arrivals,
for every program `P` of barrier instructions (BUGS.md B119): the agent `a` runs alone
from the initial state; its arrival leaves the phase of `b` incomplete, and its next instruction
on `b` is issued in the same phase. -/
@[stratum U]
theorem overrun_of_code {P : BarProg} {a b : Nat} {op : BarOp} {rest : List BarOp}
    (ha : P.code.getD a [] = .arrive b :: op :: rest)
    (hop : op = .arrive b ∨ op = .sync b ∨ op = .red b) (hp : 2 ≤ P.par (.cta b)) :
    P.Triggers (.barMisuse .overrun) := by
  obtain ⟨hlt, hsz⟩ := agent_of_getD ha
  refine triggers_of_run (a := a) (s := [a])
    (by simp only [List.length_cons, List.length_nil] at hsz ⊢; omega) (by simp [hlt]) ?_
  refine Eq.trans (run_step (σ := barInit P) (op := .arrive b) (rest := op :: rest) _ ha rfl
    (barExec_arrive_ok (by rfl) (by rfl))) ?_
  refine run_fault (op := op) (rest := rest) _ ?_ ?_
    (barExec_overrun_of hop (by show 0 + 1 < P.par (.cta b); omega))
  · simp [arrive_code, upd]
  · simp [arrive_waits, barInit]

/-- **An agent that arrives twice at an mbarrier `m` of expected count 1 and then tests its phase
0 triggers `mbarLag`**, for every program `P` of barrier instructions (BUGS.md B119):
the agent `a` runs alone from the initial state; each arrival completes a phase of `m`, so phase 0
is two phases before the current phase 2 at the test. -/
@[stratum U]
theorem mbarLag_of_code {P : BarProg} {a m : Nat} {rest : List BarOp}
    (ha : P.code.getD a [] = .mbarArrive m :: .mbarArrive m :: .mbarTest m 0 :: rest)
    (hp : P.par (.mbar m) ≤ 1) : P.Triggers .mbarLag := by
  obtain ⟨hlt, hsz⟩ := agent_of_getD ha
  refine triggers_of_run (a := a) (s := [a, a])
    (by simp only [List.length_cons, List.length_nil] at hsz ⊢; omega) (by simp [hlt]) ?_
  refine Eq.trans (run_step (σ := barInit P) (op := .mbarArrive m)
    (rest := .mbarArrive m :: .mbarTest m 0 :: rest) _ ha rfl (barExec_mbarArrive ..)) ?_
  refine Eq.trans (run_step (op := .mbarArrive m) (rest := .mbarTest m 0 :: rest) _ ?_ ?_
    (barExec_mbarArrive ..)) ?_
  · simp [arrive_code, upd]
  · simp [arrive_waits, barInit]
  · refine run_fault (op := .mbarTest m 0) (rest := rest) _ ?_ ?_
      (barExec_mbarLag_of hp (by rfl))
    · simp [arrive_code, upd]
    · simp [arrive_waits, barInit]


/-- **An agent that starts with `barrier{.cta}.arrive b` and another that starts with
`barrier{.cta}.red b` trigger `barMisuse .redMix`** when a phase of `b` needs two or more
arrivals, for every program `P` of barrier instructions (BUGS.md B119): from the
initial state, the agent `a` arrives and leaves the phase of `b` incomplete, and the reduction of
the agent `a'` is in the same phase. -/
@[stratum U]
theorem redMix_of_code {P : BarProg} {a a' b : Nat} {rest rest' : List BarOp} (hne : a ≠ a')
    (ha : P.code.getD a [] = .arrive b :: rest) (ha' : P.code.getD a' [] = .red b :: rest')
    (hp : 2 ≤ P.par (.cta b)) : P.Triggers (.barMisuse .redMix) := by
  obtain ⟨hlt, -⟩ := agent_of_getD ha
  obtain ⟨hlt', -⟩ := agent_of_getD ha'
  have hsz : 2 ≤ P.size :=
    two_le_sum hne (by rw [ha]; exact List.cons_ne_nil _ _)
      (by rw [ha']; exact List.cons_ne_nil _ _)
  refine triggers_of_run (a := a) (s := [a'])
    (by simp only [List.length_cons, List.length_nil]; omega) (by simp [hlt, hlt']) ?_
  refine Eq.trans (run_step (σ := barInit P) (op := .arrive b) (rest := rest) _ ha rfl
    (barExec_arrive_ok (by rfl) (by rfl))) ?_
  refine run_fault (op := .red b) (rest := rest') _ ?_ ?_
    (barExec_redMix_of hne (by rfl) (by show 0 + 1 < P.par (.cta b); omega))
  · simp only [arrive_code, upd, Ne.symm hne, ↓reduceIte]
    exact ha'
  · simp [arrive_waits, barInit]

end GPUCore.PTXBar
