module

public import GPUCore.PTXBar

/-!
# The barrier faults of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXBar.lean: for each of the
faults `barMisuse .overrun`, `barMisuse .redMix`, `barMisuse .clusterTwice` and `mbarLag`, a
two-agent program that triggers it and two-agent programs that show no fault, each decided by
`decide`.

* `overrun`: a producer arrives twice at a CTA barrier before its phase completes; `prodCons`, the
  producer/consumer pattern of PTX ISA 9.5 §9.7.15.1 over two barriers, and `syncTwice`, two
  `barrier{.cta}.sync` on one barrier by each agent, show no fault.
* `redMix`: `barrier{.cta}.red` and `barrier{.cta}.sync` in one phase of one barrier; `redRed`,
  two reductions, and `redThenSync`, a reduction phase and then a sync phase of one barrier, show
  no fault.
* `clusterTwice`: a thread arrives twice at the cluster barrier in one phase; `clusterReuse`, a
  thread that waits before it arrives again (§9.7.15.3: "a thread may immediately arrive at the
  barrier once again"), shows no fault.
* `mbarLag`: the lag-2 parity message passing of LANES.md A6, a producer that completes two phases
  of an mbarrier of expected count 1 and a waiter that tests the first; `mbarLag1`, one phase, and
  `mbarPair`, two threads that arrive at an mbarrier of expected count 2 and test its first phase,
  show no fault. `mbarAhead`, a test for a phase two or more after the current one, shows no
  fault: such a test is not flagged (BUGS.md B119, open).
* Each program that shows no fault also completes (`Completes`): some schedule runs every
  instruction, so no barrier phase it waits for stays incomplete in every schedule; `stuck`, whose
  barrier 0 never completes, shows that `Completes` can fail.
* `#footprint` of `PTXBar.barSched` prints the four clauses with their registry entries.
* Round 98 (BUGS.md B119), the theorems for every program: `redMix_of_triggers` at `redMix` (the
  barrier and agents it names) and at `splitKinds` (no `redMix`; three agents, nine instructions,
  whose schedules are not enumerated); `clusterTwice_of_triggers` at `clusterTwice` and at
  `clusterOnce` (no `clusterTwice`; four agents, twelve instructions); `barExec_error` at the
  faults `clcRetry` and `tmem`, which no barrier instruction shows; `mbarLag_of_triggers` at
  `mbarLag2` (the mbarrier it names), at `testOther` (no `mbarLag`; three agents, nine
  instructions) and at `clusterOnce`; `overrun_of_triggers` at `overrun`, `clusterOnce` and
  `testOther`; and `#lint_strata` of the four (`barExec_error`'s is in
  GPUCoreTest/PTXClc.lean).
* Round 100 (BUGS.md B119), the sufficient conditions for every program, each at two programs:
  `clusterTwice_of_code` at `clusterTwice` and `clusterLate` (three agents, ten instructions);
  `overrun_of_code` at `overrun` and `arriveThenRed`; `mbarLag_of_code` at `lagSelf` and `lagMid`
  (three agents, eight instructions); `redMix_of_code` at `arriveRed` and `arriveRedLate`; and
  `#lint_strata` of the four.
-/

@[expose] public section

namespace GPUCore.Tests.PTXBar

open GPUCore.PTXBar

/-- The instructions that the agents of `P` have left after the run of the schedule `s` from `σ`,
and the agents blocked at its end, or `none` when a step faults: `some 0` when the run executes
every instruction and leaves no agent waiting. -/
def left (P : BarProg) : BarState → List Nat → Option Nat
  | σ, [] => some ((List.range P.code.length).map fun a =>
      (σ.code a).length + if σ.blocked a then 1 else 0).sum
  | σ, a :: s =>
    match barStep P σ a with
    | none => left P σ s
    | some (.error _) => none
    | some (.ok σ') => left P σ' s

/-- The program `P` completes: the run of some schedule of `P.size` steps executes every
instruction of every agent, with no fault, and leaves no agent waiting for a phase. -/
def Completes (P : BarProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, left P (barInit P) s = some 0

/-- `Completes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : BarProg) : Decidable (Completes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- **Does not complete.** One agent executes `barrier{.cta}.sync 0` and then
`barrier{.cta}.arrive 1`, the other only `barrier{.cta}.arrive 1`; two arrivals complete a phase,
so barrier 0 never completes and the first agent stays blocked. -/
def stuck : BarProg := ⟨[[.sync 0, .arrive 1], [.arrive 1]], fun _ => 2⟩

/-- `stuck` shows no fault in any schedule, and no schedule runs every instruction: `Completes`
is not vacuous. -/
theorem stuck_faultFree : stuck.FaultFree ∧ ¬ Completes stuck := by decide

/-! ## `barMisuse .overrun` (PTX-9.7.15.1-OVERRUN) -/

/-- **Triggers.** A producer that executes `barrier{.cta}.arrive 0` twice, and a consumer that
executes `barrier{.cta}.sync 0` twice; two arrivals complete a phase of barrier 0. When the
producer runs both its arrivals first, the second is a `barrier{.cta}` instruction after an
arrive, in a phase that has not completed. -/
def overrun : BarProg := ⟨[[.arrive 0, .arrive 0], [.sync 0, .sync 0]], fun _ => 2⟩

/-- `overrun` triggers `barMisuse .overrun`. -/
theorem overrun_triggers : overrun.Triggers (.barMisuse .overrun) := by decide

/-- `overrun` triggers no other fault first: not `barMisuse .redMix`, not `mbarLag`. -/
theorem overrun_not_redMix :
    ¬ overrun.Triggers (.barMisuse .redMix) ∧ ¬ overrun.Triggers .mbarLag := by decide

/-- **No fault.** The producer/consumer pattern of PTX ISA 9.5 §9.7.15.1: the producer arrives at
barrier 0 and then waits at barrier 1, the consumer waits at barrier 0 and then arrives at barrier
1; two arrivals complete a phase of each barrier. -/
def prodCons : BarProg := ⟨[[.arrive 0, .sync 1], [.sync 0, .arrive 1]], fun _ => 2⟩

/-- `prodCons` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem prodCons_faultFree : prodCons.FaultFree ∧ Completes prodCons := by decide

/-- **No fault.** Each of two agents executes `barrier{.cta}.sync 0` twice; two arrivals complete a
phase, so each agent's second sync is in the next phase. -/
def syncTwice : BarProg := ⟨[[.sync 0, .sync 0], [.sync 0, .sync 0]], fun _ => 2⟩

/-- `syncTwice` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem syncTwice_faultFree : syncTwice.FaultFree ∧ Completes syncTwice := by decide

/-! ## `barMisuse .redMix` (PTX-9.7.15.1-RED-MIX) -/

/-- **Triggers.** One agent executes `barrier{.cta}.red 0` and the other `barrier{.cta}.sync 0`;
two arrivals complete a phase of barrier 0, so both arrive in its first phase. -/
def redMix : BarProg := ⟨[[.red 0], [.sync 0]], fun _ => 2⟩

/-- `redMix` triggers `barMisuse .redMix`, and not `barMisuse .overrun`. -/
theorem redMix_triggers :
    redMix.Triggers (.barMisuse .redMix) ∧ ¬ redMix.Triggers (.barMisuse .overrun) := by decide

/-- **No fault.** Both agents execute `barrier{.cta}.red 0`. -/
def redRed : BarProg := ⟨[[.red 0], [.red 0]], fun _ => 2⟩

/-- `redRed` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem redRed_faultFree : redRed.FaultFree ∧ Completes redRed := by decide

/-- **No fault.** Both agents execute `barrier{.cta}.red 0` and then `barrier{.cta}.sync 0`: the
reductions complete the first phase of barrier 0, which is reinitialized, and the syncs arrive in
the second. -/
def redThenSync : BarProg := ⟨[[.red 0, .sync 0], [.red 0, .sync 0]], fun _ => 2⟩

/-- `redThenSync` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem redThenSync_faultFree : redThenSync.FaultFree ∧ Completes redThenSync := by decide

/-! ## `barMisuse .clusterTwice` (PTX-9.7.15.3-ONCE) -/

/-- **Triggers.** One thread executes `barrier.cluster.arrive` twice, the other arrives and waits;
the cluster has two threads. When the first runs both its arrivals first, the second is in the
phase of the first. -/
def clusterTwice : BarProg :=
  ⟨[[.clusterArrive, .clusterArrive], [.clusterArrive, .clusterWait]], fun _ => 2⟩

/-- `clusterTwice` triggers `barMisuse .clusterTwice`. -/
theorem clusterTwice_triggers : clusterTwice.Triggers (.barMisuse .clusterTwice) := by decide

/-- **No fault.** One thread arrives at the cluster barrier, waits, and arrives again; the other
arrives and waits. -/
def clusterReuse : BarProg :=
  ⟨[[.clusterArrive, .clusterWait, .clusterArrive], [.clusterArrive, .clusterWait]], fun _ => 2⟩

/-- `clusterReuse` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem clusterReuse_faultFree : clusterReuse.FaultFree ∧ Completes clusterReuse := by
  decide

/-! ## `mbarLag` (R-MBAR-VALID) -/

/-- **Triggers.** The lag-2 parity message passing: a producer arrives twice at mbarrier 0, of
expected count 1, so it completes two phases; a waiter tests phase 0, with parity 0. When the
producer runs first, phase 0 is two phases before the current phase 2. -/
def mbarLag2 : BarProg := ⟨[[.mbarArrive 0, .mbarArrive 0], [.mbarTest 0 0]], fun _ => 1⟩

/-- `mbarLag2` triggers `mbarLag`. -/
theorem mbarLag2_triggers : mbarLag2.Triggers .mbarLag := by decide

/-- **No fault.** The producer arrives once: phase 0 is the current phase or the one before it. -/
def mbarLag1 : BarProg := ⟨[[.mbarArrive 0], [.mbarTest 0 0]], fun _ => 1⟩

/-- `mbarLag1` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem mbarLag1_faultFree : mbarLag1.FaultFree ∧ Completes mbarLag1 := by decide

/-- **No fault.** Two threads arrive at mbarrier 0, of expected count 2, and test phase 0: at most
one phase completes. -/
def mbarPair : BarProg :=
  ⟨[[.mbarArrive 0, .mbarTest 0 0], [.mbarArrive 0, .mbarTest 0 0]], fun _ => 2⟩

/-- `mbarPair` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem mbarPair_faultFree : mbarPair.FaultFree ∧ Completes mbarPair := by decide

/-- **Not flagged (BUGS.md B119, open).** A test for a phase ahead of the current one: the
producer arrives once at mbarrier 0, of expected count 1, and the waiter tests phase 3, with parity
1, which in every schedule is two or more phases after the current phase (0 or 1), and whose parity
names the immediately preceding phase or the current one instead. `MbarLag` flags only a phase two
or more before the current one (GPUCore/PTXBar.lean's module docstring), so the program shows no
fault. -/
def mbarAhead : BarProg := ⟨[[.mbarArrive 0], [.mbarTest 0 3]], fun _ => 1⟩

/-- `mbarAhead` shows no fault in any schedule, and some schedule runs every instruction: the test
for a phase ahead of the current one is not flagged. -/
theorem mbarAhead_faultFree : mbarAhead.FaultFree ∧ Completes mbarAhead := by decide

/-! ## The clauses that the faults reach -/

/--
info: footprint of GPUCore.PTXBar.barSched: 4 clauses
  GPUCore.PTXBar.ClusterTwice: PTX-9.7.15.3-ONCE (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.MbarLag: R-MBAR-VALID (isa), tiers {reading}, status {active}
  GPUCore.PTXBar.Overrun: PTX-9.7.15.1-OVERRUN (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.RedMix: PTX-9.7.15.1-RED-MIX (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXBar.barSched


/-! ## Which programs trigger `redMix` and `clusterTwice` (BUGS.md B119) -/

/-- `redMix_of_triggers` at `redMix`: some agent reduces at a CTA barrier at which some agent
synchronizes or arrives. -/
theorem redMix_kinds : ∃ b a a', BarOp.red b ∈ redMix.code.getD a [] ∧
    (BarOp.sync b ∈ redMix.code.getD a' [] ∨ BarOp.arrive b ∈ redMix.code.getD a' []) :=
  redMix_of_triggers redMix_triggers.1

/-- **No `redMix`, by `redMix_of_triggers`.** Three agents: two reduce at CTA barrier 0 twice and
synchronize at CTA barrier 1 between, and the third arrives and synchronizes at CTA barrier 1 and
arrives at the cluster barrier. No CTA barrier has both kinds of arrival. -/
def splitKinds : BarProg :=
  ⟨[[.red 0, .sync 1, .red 0], [.red 0, .sync 1, .red 0], [.arrive 1, .sync 1, .clusterArrive]],
    fun _ => 2⟩

/-- `splitKinds` does not trigger `barMisuse .redMix`, by `redMix_of_triggers` (its 3 ^ 9
schedules are not enumerated). -/
theorem splitKinds_not_redMix : ¬ splitKinds.Triggers (.barMisuse .redMix) := fun h => by
  obtain ⟨b, a, a', h1, h2⟩ := redMix_of_triggers h
  rcases a with _ | _ | _ | a <;> simp [splitKinds] at h1 <;> subst h1 <;>
    rcases a' with _ | _ | _ | a' <;> simp [splitKinds] at h2

/-- `clusterTwice_of_triggers` at `clusterTwice`: some agent has two `barrier.cluster.arrive`. -/
theorem clusterTwice_twice : ∃ a, 2 ≤ (clusterTwice.code.getD a []).count .clusterArrive :=
  clusterTwice_of_triggers clusterTwice_triggers

/-- **No `clusterTwice`, by `clusterTwice_of_triggers`.** Four threads, each of which arrives at
the cluster barrier once and waits, around CTA barrier instructions. -/
def clusterOnce : BarProg :=
  ⟨[[.sync 0, .clusterArrive, .clusterWait], [.sync 0, .clusterArrive, .clusterWait],
    [.clusterArrive, .arrive 1, .clusterWait], [.clusterArrive, .clusterWait, .sync 1]],
    fun _ => 4⟩

/-- `clusterOnce` does not trigger `barMisuse .clusterTwice`, by `clusterTwice_of_triggers` (its
4 ^ 12 schedules are not enumerated). -/
theorem clusterOnce_not_clusterTwice : ¬ clusterOnce.Triggers (.barMisuse .clusterTwice) :=
  fun h => by
    obtain ⟨a, ha⟩ := clusterTwice_of_triggers h
    rcases a with _ | _ | _ | _ | a <;> first | (revert ha; decide) | simp [clusterOnce] at ha

/-- `barExec_error` at `clcRetry`, the fault of GPUCore/PTXClc.lean: no barrier instruction shows
it, at any state. -/
theorem barExec_ne_clcRetry (P : BarProg) (σ : BarState) (a : Nat) (op : BarOp) :
    barExec P σ a op ≠ .error .clcRetry := fun h => by
  rcases barExec_error h with ⟨_, h'⟩ | h' <;> cases h'

/-- `barExec_error` at the `tmem` faults of GPUCore/PTXAlloc.lean: no barrier instruction shows
one, at any state. -/
theorem barExec_ne_tmem (P : BarProg) (σ : BarState) (a : Nat) (op : BarOp) (r : TmemRule) :
    barExec P σ a op ≠ .error (.tmem r) := fun h => by
  rcases barExec_error h with ⟨_, h'⟩ | h' <;> cases h'

/-- `mbarLag_of_triggers` at `mbarLag2`: an agent tests mbarrier 0, at which an agent arrives. -/
theorem mbarLag2_pair : ∃ a a' m e, BarOp.mbarTest m e ∈ mbarLag2.code.getD a [] ∧
    BarOp.mbarArrive m ∈ mbarLag2.code.getD a' [] :=
  mbarLag_of_triggers mbarLag2_triggers

/-- `true` at a test of an mbarrier and an arrival at the same mbarrier. -/
def lagPair : BarOp → BarOp → Bool
  | .mbarTest m _, .mbarArrive m' => m == m'
  | _, _ => false

/-- An agent with an instruction of `P` is an agent of `P`. -/
theorem lt_of_mem {P : BarProg} {a : Nat} {op : BarOp} (h : op ∈ P.code.getD a []) :
    a < P.code.length := Nat.lt_of_not_le fun hle => by
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none hle] at h
  cases h

/-- `mbarLag_of_triggers` at `P` where no agent tests an mbarrier at which some agent arrives. -/
theorem not_mbarLag {P : BarProg}
    (hP : ∀ a < P.code.length, ∀ a' < P.code.length, ∀ op ∈ P.code.getD a [],
      ∀ op' ∈ P.code.getD a' [], lagPair op op' = false) :
    ¬ P.Triggers .mbarLag := by
  intro h
  obtain ⟨a, a', m, e, h1, h2⟩ := mbarLag_of_triggers h
  have h3 := hP a (lt_of_mem h1) a' (lt_of_mem h2) _ h1 _ h2
  simp [lagPair] at h3

/-- **No `mbarLag`, by `mbarLag_of_triggers`.** Three agents, nine instructions, every object of
expected count 1: two arrive at mbarrier 1, completing two of its phases, and each also
synchronizes at CTA barrier 0 and tests mbarrier 0 (for phase 0, and for phase 2); the third synchronizes at CTA barrier 0, tests
mbarrier 0 and arrives at the cluster barrier. No agent arrives at mbarrier 0, whose phase stays
0. -/
def testOther : BarProg :=
  ⟨[[.mbarArrive 1, .sync 0, .mbarTest 0 0], [.mbarArrive 1, .mbarTest 0 2, .sync 0],
    [.sync 0, .mbarTest 0 0, .clusterArrive]], fun _ => 1⟩

/-- `testOther` does not trigger `mbarLag`, by `mbarLag_of_triggers`. -/
theorem testOther_not_mbarLag : ¬ testOther.Triggers .mbarLag := not_mbarLag (by decide)

/-- `clusterOnce` does not trigger `mbarLag`, by `mbarLag_of_triggers`: it has no mbarrier
instruction. -/
theorem clusterOnce_not_mbarLag : ¬ clusterOnce.Triggers .mbarLag := not_mbarLag (by decide)

/-- `overrun_of_triggers` at `overrun`: an agent has a `barrier{.cta}` instruction on a CTA
barrier after another on it. -/
theorem overrun_pair : ∃ a b l₁ l₂ op, overrun.code.getD a [] = l₁ ++ op :: l₂ ∧
    (op = .arrive b ∨ op = .sync b ∨ op = .red b) ∧
    (BarOp.arrive b ∈ l₁ ∨ BarOp.sync b ∈ l₁ ∨ BarOp.red b ∈ l₁) :=
  overrun_of_triggers overrun_triggers

/-- `true` at a `barrier{.cta}` instruction on the CTA barrier `b`. -/
def onCta (b : Nat) : BarOp → Bool
  | .arrive b' | .sync b' | .red b' => b == b'
  | _ => false

/-- `onCta b` when the instruction is a `barrier{.cta}` instruction on `b`, and `false` at every
instruction otherwise. -/
def sameCta : BarOp → BarOp → Bool
  | .arrive b | .sync b | .red b => onCta b
  | _ => fun _ => false

/-- `overrun_of_triggers` at `P` where no agent has two `barrier{.cta}` instructions on one CTA
barrier. -/
theorem not_overrun {P : BarProg}
    (hP : ∀ a < P.code.length, ∀ op ∈ P.code.getD a [],
      (P.code.getD a []).countP (sameCta op) < 2) :
    ¬ P.Triggers (.barMisuse .overrun) := by
  intro h
  obtain ⟨a, b, l₁, l₂, op, hc, hop, hin⟩ := overrun_of_triggers h
  have hmem : op ∈ P.code.getD a [] := by
    rw [hc]
    exact List.mem_append_right _ (List.mem_cons_self ..)
  have h2 := hP a (lt_of_mem hmem) op hmem
  have hs : sameCta op = onCta b := by rcases hop with rfl | rfl | rfl <;> rfl
  have hb : onCta b op = true := by rcases hop with rfl | rfl | rfl <;> simp [onCta]
  have h₁ : 0 < l₁.countP (onCta b) := by
    rcases hin with m | m | m <;> exact List.countP_pos_iff.mpr ⟨_, m, by simp [onCta]⟩
  rw [hs, hc, List.countP_append, List.countP_cons_of_pos hb] at h2
  omega

/-- `clusterOnce` does not trigger `barMisuse .overrun`, by `overrun_of_triggers`: each agent has
one `barrier{.cta}` instruction. -/
theorem clusterOnce_not_overrun : ¬ clusterOnce.Triggers (.barMisuse .overrun) :=
  not_overrun (by decide)

/-- `testOther` does not trigger `barMisuse .overrun`, by `overrun_of_triggers`: each agent has
one `barrier{.cta}` instruction. -/
theorem testOther_not_overrun : ¬ testOther.Triggers (.barMisuse .overrun) :=
  not_overrun (by decide)

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXBar.redMix_of_triggers GPUCore.PTXBar.clusterTwice_of_triggers
  GPUCore.PTXBar.mbarLag_of_triggers GPUCore.PTXBar.overrun_of_triggers

/-! ## Programs that trigger the faults, by the theorems for every program -/

/-- `clusterTwice_of_code` at `clusterTwice`: its agent 0 starts with two
`barrier.cluster.arrive`, and a phase of the cluster barrier needs two arrivals. -/
theorem clusterTwice_by_code : clusterTwice.Triggers (.barMisuse .clusterTwice) :=
  clusterTwice_of_code (a := 0) (rest := []) rfl (by decide)

/-- **`barMisuse .clusterTwice`, by `clusterTwice_of_code`.** Three agents, ten instructions,
every object of three arrivals: the third agent starts with two `barrier.cluster.arrive`. -/
def clusterLate : BarProg :=
  ⟨[[.sync 0, .clusterArrive, .clusterWait], [.mbarArrive 0, .sync 0, .clusterArrive],
    [.clusterArrive, .clusterArrive, .clusterWait, .mbarTest 0 0]], fun _ => 3⟩

/-- `clusterLate` triggers `barMisuse .clusterTwice`, by `clusterTwice_of_code` (its 3 ^ 10
schedules are not enumerated). -/
theorem clusterLate_clusterTwice : clusterLate.Triggers (.barMisuse .clusterTwice) :=
  clusterTwice_of_code (a := 2) (rest := [.clusterWait, .mbarTest 0 0]) rfl (by decide)

/-- `overrun_of_code` at `overrun`: its agent 0 starts with two `barrier{.cta}.arrive 0`, and a
phase of CTA barrier 0 needs two arrivals. -/
theorem overrun_by_code : overrun.Triggers (.barMisuse .overrun) :=
  overrun_of_code (a := 0) (b := 0) (op := .arrive 0) (rest := []) rfl (.inl rfl) (by decide)

/-- **`barMisuse .overrun`, by `overrun_of_code`.** Three agents, six instructions, every object
of two arrivals: the third agent starts with `barrier{.cta}.arrive 2` and then
`barrier{.cta}.red 2`. -/
def arriveThenRed : BarProg :=
  ⟨[[.red 1], [.sync 0, .arrive 1], [.arrive 2, .red 2, .sync 0]], fun _ => 2⟩

/-- `arriveThenRed` triggers `barMisuse .overrun`, by `overrun_of_code`. -/
theorem arriveThenRed_overrun : arriveThenRed.Triggers (.barMisuse .overrun) :=
  overrun_of_code (a := 2) (b := 2) (op := .red 2) (rest := [.sync 0]) rfl (.inr (.inr rfl))
    (by decide)

/-- **`mbarLag`, by `mbarLag_of_code`.** One agent arrives twice at mbarrier 0, of expected count
1, and tests its phase 0. -/
def lagSelf : BarProg := ⟨[[.mbarArrive 0, .mbarArrive 0, .mbarTest 0 0]], fun _ => 1⟩

/-- `lagSelf` triggers `mbarLag`, by `mbarLag_of_code`. -/
theorem lagSelf_mbarLag : lagSelf.Triggers .mbarLag :=
  mbarLag_of_code (a := 0) (m := 0) (rest := []) rfl (by decide)

/-- **`mbarLag`, by `mbarLag_of_code`.** Three agents, eight instructions, every object of one
arrival: the second agent arrives twice at mbarrier 1 and tests its phase 0. -/
def lagMid : BarProg :=
  ⟨[[.clusterArrive, .clusterWait], [.mbarArrive 1, .mbarArrive 1, .mbarTest 1 0, .sync 0],
    [.sync 0, .mbarArrive 1]], fun _ => 1⟩

/-- `lagMid` triggers `mbarLag`, by `mbarLag_of_code` (its 3 ^ 8 schedules are not
enumerated). -/
theorem lagMid_mbarLag : lagMid.Triggers .mbarLag :=
  mbarLag_of_code (a := 1) (m := 1) (rest := [.sync 0]) rfl (by decide)

/-- **`barMisuse .redMix`, by `redMix_of_code`.** Two agents, every object of two arrivals: the
first starts with `barrier{.cta}.arrive 0`, the second with `barrier{.cta}.red 0`. -/
def arriveRed : BarProg := ⟨[[.arrive 0, .sync 0], [.red 0]], fun _ => 2⟩

/-- `arriveRed` triggers `barMisuse .redMix`, by `redMix_of_code`. -/
theorem arriveRed_redMix : arriveRed.Triggers (.barMisuse .redMix) :=
  redMix_of_code (a := 0) (a' := 1) (b := 0) (rest := [.sync 0]) (rest' := []) (by decide) rfl
    rfl (by decide)

/-- **`barMisuse .redMix`, by `redMix_of_code`.** Three agents, six instructions, every object of
two arrivals: the third starts with `barrier{.cta}.arrive 3`, the second with
`barrier{.cta}.red 3`. -/
def arriveRedLate : BarProg :=
  ⟨[[.mbarArrive 0], [.red 3, .sync 1], [.arrive 3, .sync 1, .clusterArrive]], fun _ => 2⟩

/-- `arriveRedLate` triggers `barMisuse .redMix`, by `redMix_of_code`. -/
theorem arriveRedLate_redMix : arriveRedLate.Triggers (.barMisuse .redMix) :=
  redMix_of_code (a := 2) (a' := 1) (b := 3) (rest := [.sync 1, .clusterArrive])
    (rest' := [.sync 1]) (by decide) rfl rfl (by decide)

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXBar.clusterTwice_of_code GPUCore.PTXBar.overrun_of_code
  GPUCore.PTXBar.mbarLag_of_code GPUCore.PTXBar.redMix_of_code

end GPUCore.Tests.PTXBar
