module

public import GPUCore.PTXMultimem

/-!
# The multimem fault of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXMultimem.lean: a two-thread
program that triggers the fault `multimemMisuse` and one that shows no fault, each decided by
`decide`.

* `misuse`: address 0 is a multimem address; thread 0 accesses it by a `multimem.*` operation and
  thread 1 by another memory operation.
* `noMisuse`: thread 1's access is at address 1, which is not a multimem address.
* `#footprint` of `PTXMultimem.multimemSched`.
* The direct check: `PTXMultimem.triggers_iff_misuse` at `misuse` and at `wideMisuse`,
  and `PTXMultimem.faultFree_iff_noMisuse` at `noMisuse` and at `wideClean`, four threads with too
  many schedules for `decide` over the machine; `AgentProg.length_le_size` at two threads, and
  `#lint_strata` of the two `@[stratum U]` theorems.
-/

@[expose] public section

namespace GPUCore.Tests.PTXMultimem

open GPUCore.PTXMultimem

/-- **Triggers.** Address 0 is a multimem address; thread 0 accesses it by a `multimem.*`
operation, and thread 1 by another memory operation. -/
def misuse : MultimemProg := ⟨[[⟨true, 0⟩], [⟨false, 0⟩]], fun x => x == 0⟩

/-- `misuse` triggers `multimemMisuse`. -/
theorem misuse_triggers : misuse.Triggers .multimemMisuse := by decide

/-- **No fault.** Thread 0 accesses the multimem address 0 by a `multimem.*` operation, and
thread 1 accesses address 1, which is not a multimem address, by another memory operation. -/
def noMisuse : MultimemProg := ⟨[[⟨true, 0⟩], [⟨false, 1⟩]], fun x => x == 0⟩

/-- `noMisuse` shows no fault. -/
theorem noMisuse_faultFree : noMisuse.FaultFree := by decide

/--
info: footprint of GPUCore.PTXMultimem.multimemSched: 1 clause
  GPUCore.PTXMultimem.Misuse: PTX-8.2.3-MULTIMEM (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXMultimem.multimemSched

/-! ## The machine and the direct check -/

/-- `PTXMultimem.triggers_iff_misuse` at `misuse`: the direct check of its accesses, by
`decide`, gives `misuse_triggers`. -/
theorem misuse_triggers_direct : misuse.Triggers .multimemMisuse :=
  triggers_iff_misuse.mpr (by decide)

/-- `PTXMultimem.faultFree_iff_noMisuse` at `noMisuse`: the direct check of its accesses, by
`decide`, gives `noMisuse_faultFree`. -/
theorem noMisuse_faultFree_direct : noMisuse.FaultFree :=
  faultFree_iff_noMisuse.mpr (by decide)

/-- **Triggers.** Four threads of nine accesses in all, too many schedules (4 ^ 9) for `decide`
over the machine; addresses 0 and 3 are multimem addresses, and the last access of thread 3 is at
address 3 by another memory operation. -/
def wideMisuse : MultimemProg :=
  ⟨[[⟨true, 0⟩, ⟨false, 1⟩], [⟨false, 2⟩, ⟨true, 3⟩], [⟨true, 0⟩, ⟨false, 1⟩, ⟨false, 2⟩],
    [⟨false, 1⟩, ⟨false, 3⟩]], fun x => x == 0 || x == 3⟩

/-- `PTXMultimem.triggers_iff_misuse` at `wideMisuse`, by `decide` over its accesses. -/
theorem wideMisuse_triggers : wideMisuse.Triggers .multimemMisuse :=
  triggers_iff_misuse.mpr (by decide)

/-- **No fault.** The threads of `wideMisuse` with the last access of thread 3 by a
`multimem.*` operation. -/
def wideClean : MultimemProg :=
  ⟨[[⟨true, 0⟩, ⟨false, 1⟩], [⟨false, 2⟩, ⟨true, 3⟩], [⟨true, 0⟩, ⟨false, 1⟩, ⟨false, 2⟩],
    [⟨false, 1⟩, ⟨true, 3⟩]], fun x => x == 0 || x == 3⟩

/-- `PTXMultimem.faultFree_iff_noMisuse` at `wideClean`, by `decide` over its accesses. -/
theorem wideClean_faultFree : wideClean.FaultFree :=
  faultFree_iff_noMisuse.mpr (by decide)

/-- `AgentProg.length_le_size` (GPUCore/Fault.lean) at the second thread of `misuse`. -/
theorem misuse_length : [(⟨false, 0⟩ : Access)].length ≤ misuse.size :=
  AgentProg.length_le_size (by decide)

/-- `AgentProg.length_le_size` at the third thread of `wideMisuse`. -/
theorem wideMisuse_length :
    [(⟨true, 0⟩ : Access), ⟨false, 1⟩, ⟨false, 2⟩].length ≤ wideMisuse.size :=
  AgentProg.length_le_size (by decide)


/-! ### `AgentProg.not_triggers_of_inv` and `AgentProg.run_ne_of_inv` -/

/-- For every program `P` of memory accesses, state `σ`, thread `a` and fault `f` other than
`multimemMisuse`, the step of `a` at `σ` does not show `f`. -/
theorem multimemStep_ne {P : MultimemProg} {σ : Nat → List Access} {a : Nat} {f : Fault}
    (hf : f ≠ .multimemMisuse) : Sched.next P σ a ≠ some (.error f) := by
  change multimemStep P σ a ≠ _
  unfold multimemStep
  split
  · nofun
  · split
    · intro h
      cases h
      exact hf rfl
    · nofun

/-- `AgentProg.not_triggers_of_inv` at `misuse`, with the invariant that always holds: `misuse`
does not trigger `peerSmem`. -/
theorem misuse_not_peerSmem : ¬ misuse.Triggers .peerSmem :=
  AgentProg.not_triggers_of_inv (fun _ => True) trivial (fun _ _ _ => multimemStep_ne nofun)
    (fun _ _ _ _ _ => trivial) (fun _ _ e => by cases e)

/-- `AgentProg.not_triggers_of_inv` at `wideMisuse`: it does not trigger `mbarLag`. -/
theorem wideMisuse_not_mbarLag : ¬ wideMisuse.Triggers .mbarLag :=
  AgentProg.not_triggers_of_inv (fun _ => True) trivial (fun _ _ _ => multimemStep_ne nofun)
    (fun _ _ _ _ _ => trivial) (fun _ _ e => by cases e)

/-- `AgentProg.run_ne_of_inv` at `misuse` along the schedule [1, 0]: the run does not meet
`peerSmem`. -/
theorem misuse_run_ne : misuse.run (multimemInit misuse) [1, 0] ≠ some .peerSmem :=
  AgentProg.run_ne_of_inv (P := misuse) (f := .peerSmem) (fun _ => True)
    (fun _ _ _ => multimemStep_ne nofun)
    (fun _ _ _ _ _ => trivial) (fun _ _ e => by cases e) _ _ trivial

/-- `AgentProg.run_ne_of_inv` at `noMisuse` along the schedule [0, 1, 0]: the run does not meet
`mbarLag`. -/
theorem noMisuse_run_ne : noMisuse.run (multimemInit noMisuse) [0, 1, 0] ≠ some .mbarLag :=
  AgentProg.run_ne_of_inv (P := noMisuse) (f := .mbarLag) (fun _ => True)
    (fun _ _ _ => multimemStep_ne nofun)
    (fun _ _ _ _ _ => trivial) (fun _ _ e => by cases e) _ _ trivial

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXMultimem.triggers_iff_misuse GPUCore.PTXMultimem.faultFree_iff_noMisuse

end GPUCore.Tests.PTXMultimem
