module

public import GPUCore.PTXAlloc

/-!
# The Tensor Memory and `setmaxnreg` faults of PTX ISA 9.5

LANES.md A8's fault catalogue (BUGS.md B119), the tests of GPUCore/PTXAlloc.lean: for each of the
faults `tmem .allocAfterRelinquish`, `tmem .nCols`, `tmem .colsGrow`, `tmem .notDeallocated`,
`tmem .ctaGroupMix`, `regs .partialWarpgroup` and `regs .unsynchronized`, a two-warp program that triggers it and a
two-warp program that shows no fault and completes, each decided by `decide`, and four-warp
programs for `regs .partialWarpgroup`.

* `relinquish`: one warp relinquishes the allocation permit while the other allocates;
  `relinquishAfter`, a barrier between the allocation and the relinquish, shows no fault.
* `badCols`: an allocation of 48 columns; `goodCols`, two of 32, shows no fault.
* `colsGrow`: allocations of 32 and 64 columns in either order; `colsShrink`, a barrier that puts
  the 64 before the 32, shows no fault.
* `leak`: one warp never deallocates; `noLeak`, both do, shows no fault.
* `regMix`: the warps run `setmaxnreg` with different counts; `regOne`, only one of them runs
  `setmaxnreg`, triggers the fault; `regSame` shows no fault. Audit 95 F3: `regStuck`, the
  review's four-warp program, where the warps that run no `setmaxnreg` wait forever at a barrier,
  and `regBlocked`, where a warp that waits forever has a `setmaxnreg` left, trigger the fault
  with no exit; `regFour`, four warps that all run it, shows no fault.
* `regUnsynced`: two `setmaxnreg` in each warp with no barrier between them; `regSynced`, a
  barrier between them, shows no fault, and `regArriveEarly`, whose barrier one warp reaches
  before its first `setmaxnreg`, triggers the fault.
* `groupMix`: an allocation (`.cta_group::1`) and a `tcgen05` instruction with `.cta_group::2`;
  `groupStuck`, the same behind a barrier that never completes, triggers the fault at the end of
  the run; `groupOne` (all `.cta_group::1`) and `groupTwo` (all `.cta_group::2`) show no fault.
* `badCols_iff` at two column counts, and `#footprint` of `PTXAlloc.allocSched`.
* Round 97 (BUGS.md B119), the programs of CTAs that share the allocation permit
  (`PTXAlloc.PermitProg`), at Table 58's maxima `max100` (512) and `max107` (576) as the parameter:
  `exclOdd` (48 columns) and `excl576at512` trigger `tmem .nCols`, and `excl576` (at `max107`) and
  `excl96` (not a power of 2) show no fault and complete; `mismatchPlain` and `mismatchExcl` trigger
  `tmem .exclusiveMismatch`, and `matched` shows no fault; `notSole` (an allocation without
  `.exclusive` by the CTA that holds the exclusive allocation, R-TMEM-EXCL-OWNER) triggers `tmem
  .exclusiveNotSole`; `twoExcl` (a second exclusive allocation of that CTA) shows no
  fault and never completes, and `exclTwice` (the second after the first is freed) shows no fault
  and completes; `crossCta` (an exclusive and a non-exclusive allocation in two CTAs) and
  `crossExcl` (two exclusive ones) show no fault and complete, each CTA waiting for the other's
  deallocation; `selfBlock` shows no fault and never completes; `deallocCols` triggers `tmem
  .exclusiveDeallocCols`; `heldExcl` triggers `tmem .notDeallocated`. `sole_reach` and `sole_run` at
  two programs each, `#footprint` of `PTXAlloc.permitSched` and of `PTXAlloc.sole_reach`
  (R-TMEM-EXCL-TARGET and, since round 98, R-TMEM-EXCL-OWNER are printed as readings), and
  `#lint_strata` of the five `@[stratum U]` declarations.
* Round 98 (BUGS.md B119), the theorems for every program of `allocSched`, at two programs each of
  up to four warps and 16 instructions (`wide`, `wideSame`, `wideTwo`, `wideMix`, `wideBad`,
  `wideOdd`, `soloRegs`), and `#lint_strata` of the nine `@[stratum U]` theorems.
-/

@[expose] public section

namespace GPUCore.Tests.PTXAlloc

open GPUCore.PTXAlloc

/-- The instructions that the warps of `P` have left after the run of the schedule `s` from `σ`,
and the warps blocked at its end, or `none` when a step faults: `some 0` when the run executes
every instruction and leaves no warp waiting. -/
def left (P : AllocProg) : AllocState → List Nat → Option Nat
  | σ, [] => some ((List.range P.code.length).map fun a =>
      (σ.code a).length + if σ.bar.blocked a then 1 else 0).sum
  | σ, a :: s =>
    match allocStep P σ a with
    | none => left P σ s
    | some (.error _) => none
    | some (.ok σ') => left P σ' s

/-- The program `P` completes: the run of some schedule of `P.size` steps executes every
instruction of every warp, with no fault on the way, and leaves no warp waiting. -/
def Completes (P : AllocProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, left P (allocInit P) s = some 0

/-- `Completes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : AllocProg) : Decidable (Completes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- Two arrivals complete a phase of each barrier object: both warps of the program. -/
def two : PTXBar.Obj → Nat := fun _ => 2

/-! ## `tmem .allocAfterRelinquish` (PTX-9.7.18.7.1-RELINQUISH) -/

/-- **Triggers.** One warp runs `tcgen05.relinquish_alloc_permit`, the other allocates 32 columns
and deallocates them; when the relinquish runs first, the allocation is after it. -/
def relinquish : AllocProg := ⟨[[.relinquish], [.alloc 32, .dealloc]], two⟩

/-- `relinquish` triggers `tmem .allocAfterRelinquish`. -/
theorem relinquish_triggers : relinquish.Triggers (.tmem .allocAfterRelinquish) := by decide

/-- **No fault.** The allocating warp allocates and deallocates before a barrier, and the other
relinquishes after it. -/
def relinquishAfter : AllocProg :=
  ⟨[[.alloc 32, .dealloc, .bar (.sync 0)], [.bar (.sync 0), .relinquish]], two⟩

/-- `relinquishAfter` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem relinquishAfter_faultFree : relinquishAfter.FaultFree ∧ Completes relinquishAfter := by
  decide

/-! ## `tmem .nCols` (PTX-9.7.18.7.1-NCOLS) -/

/-- **Triggers.** One warp allocates 48 columns, which is no power of 2; the other allocates 32. -/
def badCols : AllocProg := ⟨[[.alloc 48, .dealloc], [.alloc 32, .dealloc]], two⟩

/-- `badCols` triggers `tmem .nCols`. -/
theorem badCols_triggers : badCols.Triggers (.tmem .nCols) := by decide

/-- **No fault.** Each warp allocates 32 columns and deallocates them. -/
def goodCols : AllocProg := ⟨[[.alloc 32, .dealloc], [.alloc 32, .dealloc]], two⟩

/-- `goodCols` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem goodCols_faultFree : goodCols.FaultFree ∧ Completes goodCols := by decide

/-! ## `tmem .colsGrow` (PTX-9.7.18.7.1-COLS-GROW) -/

/-- **Triggers.** One warp allocates 32 columns and the other 64; when the 32 runs first, the
column count increases. -/
def colsGrow : AllocProg := ⟨[[.alloc 32, .dealloc], [.alloc 64, .dealloc]], two⟩

/-- `colsGrow` triggers `tmem .colsGrow`, and not `tmem .nCols`. -/
theorem colsGrow_triggers :
    colsGrow.Triggers (.tmem .colsGrow) ∧ ¬ colsGrow.Triggers (.tmem .nCols) := by decide

/-- **No fault.** A barrier puts the allocation of 64 columns before the allocation of 32. -/
def colsShrink : AllocProg :=
  ⟨[[.alloc 64, .bar (.sync 0), .dealloc], [.bar (.sync 0), .alloc 32, .dealloc]], two⟩

/-- `colsShrink` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem colsShrink_faultFree : colsShrink.FaultFree ∧ Completes colsShrink := by decide

/-! ## `tmem .notDeallocated` (PTX-9.7.18.7.1-DEALLOC-EXIT) -/

/-- **Triggers.** Each warp allocates 32 columns and only the second deallocates: one allocation
is live when the kernel exits. -/
def leak : AllocProg := ⟨[[.alloc 32], [.alloc 32, .dealloc]], two⟩

/-- `leak` triggers `tmem .notDeallocated`, and some schedule runs every instruction with no fault
before the exit. -/
theorem leak_triggers : leak.Triggers (.tmem .notDeallocated) ∧ Completes leak := by decide

/-- **No fault.** Both warps deallocate every allocation they make; the second makes two. -/
def noLeak : AllocProg := ⟨[[.alloc 32, .dealloc], [.alloc 32, .alloc 32, .dealloc, .dealloc]], two⟩

/-- `noLeak` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem noLeak_faultFree : noLeak.FaultFree ∧ Completes noLeak := by decide

/-! ## `regs .partialWarpgroup` (PTX-9.7.21.5-WARPGROUP, PTX-9.7.21.5-PARTIAL-UB) -/

/-- **Triggers.** The two warps run `setmaxnreg.dec` with different register counts: not the same
instruction. -/
def regMix : AllocProg := ⟨[[.setmaxnreg false 40], [.setmaxnreg false 24]], two⟩

/-- `regMix` triggers `regs .partialWarpgroup`. -/
theorem regMix_triggers : regMix.Triggers (.regs .partialWarpgroup) := by decide

/-- **Triggers.** Only the first warp runs `setmaxnreg`; the second synchronizes on a barrier of
its own, and has no `setmaxnreg` left once the first ran its own. -/
def regOne : AllocProg := ⟨[[.setmaxnreg true 232], [.bar (.sync 1)]], fun _ => 1⟩

/-- `regOne` triggers `regs .partialWarpgroup`, and some schedule runs every instruction with no
fault before the exit. -/
theorem regOne_triggers : regOne.Triggers (.regs .partialWarpgroup) ∧ Completes regOne := by
  decide

/-- **No fault.** Both warps run `setmaxnreg.inc` with 232 registers. -/
def regSame : AllocProg := ⟨[[.setmaxnreg true 232], [.setmaxnreg true 232]], two⟩

/-- `regSame` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem regSame_faultFree : regSame.FaultFree ∧ Completes regSame := by decide

/-- Four arrivals complete a phase of each barrier object: the four warps of a warpgroup. -/
def four : PTXBar.Obj → Nat := fun _ => 4

/-- **Triggers, with no exit.** Four warps: the first runs `setmaxnreg.dec` with 40
registers and finishes; the other three only run `bar.sync 0`, whose phase needs four arrivals, so
they wait forever and the kernel never exits. The other three run no `setmaxnreg`. -/
def regStuck : AllocProg :=
  ⟨[[.setmaxnreg false 40], [.bar (.sync 0)], [.bar (.sync 0)], [.bar (.sync 0)]], four⟩

/-- `regStuck` triggers `regs .partialWarpgroup`, and no schedule runs every instruction. Its 256
schedules pass the elaborator's recursion depth under `decide`, so the kernel evaluates the
instance (`decide +kernel`, no axiom). -/
theorem regStuck_triggers : regStuck.Triggers (.regs .partialWarpgroup) ∧ ¬ Completes regStuck := by
  decide +kernel

/-- **Triggers, with no exit.** The first warp runs `setmaxnreg.dec` with 40
registers; the second waits at `bar.sync 0`, which the first never reaches, before its own
`setmaxnreg.dec`: it has one left, but once the first finished, no warp can step. -/
def regBlocked : AllocProg :=
  ⟨[[.setmaxnreg false 40], [.bar (.sync 0), .setmaxnreg false 40]], two⟩

/-- `regBlocked` triggers `regs .partialWarpgroup`, and no schedule runs every instruction. -/
theorem regBlocked_triggers :
    regBlocked.Triggers (.regs .partialWarpgroup) ∧ ¬ Completes regBlocked := by decide

/-- **No fault.** All four warps run `setmaxnreg.dec` with 40 registers. -/
def regFour : AllocProg :=
  ⟨[[.setmaxnreg false 40], [.setmaxnreg false 40], [.setmaxnreg false 40],
    [.setmaxnreg false 40]], four⟩

/-- `regFour` shows no fault in any schedule, and some schedule runs every instruction. Its 256
schedules pass the elaborator's recursion depth under `decide`, so the kernel evaluates the
instance (`decide +kernel`, no axiom). -/
theorem regFour_faultFree : regFour.FaultFree ∧ Completes regFour := by decide +kernel

/-! ## `regs .unsynchronized` (PTX-9.7.21.5-SYNC) -/

/-- **Triggers.** Each warp runs `setmaxnreg.dec` and then `setmaxnreg.inc`, with no barrier
between them. -/
def regUnsynced : AllocProg :=
  ⟨[[.setmaxnreg false 40, .setmaxnreg true 232], [.setmaxnreg false 40, .setmaxnreg true 232]],
    two⟩

/-- `regUnsynced` triggers `regs .unsynchronized`, and not `regs .partialWarpgroup`. -/
theorem regUnsynced_triggers :
    regUnsynced.Triggers (.regs .unsynchronized) ∧
      ¬ regUnsynced.Triggers (.regs .partialWarpgroup) := by decide

/-- **No fault.** `regUnsynced` with a barrier that both warps reach between their two
`setmaxnreg`. -/
def regSynced : AllocProg :=
  ⟨[[.setmaxnreg false 40, .bar (.sync 0), .setmaxnreg true 232],
    [.setmaxnreg false 40, .bar (.sync 0), .setmaxnreg true 232]], two⟩

/-- `regSynced` shows no fault in any schedule, and some schedule runs every instruction. -/
theorem regSynced_faultFree : regSynced.FaultFree ∧ Completes regSynced := by decide

/-- **Triggers.** The first warp arrives at the barrier, without waiting, before its first
`setmaxnreg`: the barrier's phase does not synchronize it after that instruction, so the second
warp's second `setmaxnreg` is not synchronized with it. -/
def regArriveEarly : AllocProg :=
  ⟨[[.bar (.arrive 0), .setmaxnreg false 40, .setmaxnreg true 232],
    [.setmaxnreg false 40, .bar (.sync 0), .setmaxnreg true 232]], two⟩

/-- `regArriveEarly` triggers `regs .unsynchronized`. -/
theorem regArriveEarly_triggers : regArriveEarly.Triggers (.regs .unsynchronized) := by decide

/-! ## `tmem .ctaGroupMix` (PTX-9.7.18.7.1-CTA-GROUP) -/

/-- **Triggers.** One warp allocates 32 columns and deallocates them, read as `.cta_group::1`, and
the other runs a `tcgen05` instruction with `.cta_group::2`; the first `tcgen05` instruction that
runs shows the fault. -/
def groupMix : AllocProg := ⟨[[.alloc 32, .dealloc], [.tcgen05 true]], two⟩

/-- `groupMix` triggers `tmem .ctaGroupMix`. -/
theorem groupMix_triggers : groupMix.Triggers (.tmem .ctaGroupMix) := by decide

/-- Three arrivals complete a phase of each barrier object: more than the two warps of a
program. -/
def three : PTXBar.Obj → Nat := fun _ => 3

/-- **Triggers.** The warps of `groupMix` each wait first at `bar.sync 0`, which needs three
arrivals, so that neither `tcgen05` instruction runs; the end of the run shows the fault. -/
def groupStuck : AllocProg :=
  ⟨[[.bar (.sync 0), .alloc 32, .dealloc], [.bar (.sync 0), .tcgen05 true]], three⟩

/-- `groupStuck` triggers `tmem .ctaGroupMix` and never completes. -/
theorem groupStuck_triggers :
    groupStuck.Triggers (.tmem .ctaGroupMix) ∧ ¬ Completes groupStuck := by decide

/-- **No fault.** The warps of `groupMix`, with the other `tcgen05` instruction at
`.cta_group::1`. -/
def groupOne : AllocProg := ⟨[[.alloc 32, .dealloc], [.tcgen05 false]], two⟩

/-- `groupOne` shows no fault and completes. -/
theorem groupOne_faultFree : groupOne.FaultFree ∧ Completes groupOne := by decide

/-- **No fault.** Both warps run a `tcgen05` instruction with `.cta_group::2`. -/
def groupTwo : AllocProg := ⟨[[.tcgen05 true], [.tcgen05 true]], two⟩

/-- `groupTwo` shows no fault and completes. -/
theorem groupTwo_faultFree : groupTwo.FaultFree ∧ Completes groupTwo := by decide

/-! ## The column counts and the clauses -/

/-- `badCols_iff` at a refused count: 48 is no power of 2 in [32, 512]. -/
theorem badCols_48 : ¬ ∃ k, 5 ≤ k ∧ k ≤ 9 ∧ 48 = 2 ^ k :=
  fun h => (badCols_iff 48).mpr h (by decide)

/-- `badCols_iff` at an accepted count: 256 is `2 ^ 8`. -/
theorem badCols_256 : ∃ k, 5 ≤ k ∧ k ≤ 9 ∧ 256 = 2 ^ k :=
  (badCols_iff 256).mp (by decide)

/--
info: footprint of GPUCore.PTXAlloc.allocSched: 12 clauses
  GPUCore.PTXAlloc.AfterRelinquish: PTX-9.7.18.7.1-RELINQUISH (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.BadCols: PTX-9.7.18.7.1-NCOLS (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.ColsGrow: PTX-9.7.18.7.1-COLS-GROW (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.CtaGroupMix: PTX-9.7.18.7.1-CTA-GROUP (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.Live: PTX-9.7.18.7.1-DEALLOC-EXIT (res), tiers {stated}, status {active}
  GPUCore.PTXAlloc.RegMismatch: PTX-9.7.21.5-WARPGROUP (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.RegPartial: PTX-9.7.21.5-PARTIAL-UB (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.RegUnsynced: PTX-9.7.21.5-SYNC (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.ClusterTwice: PTX-9.7.15.3-ONCE (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.MbarLag: R-MBAR-VALID (isa), tiers {reading}, status {active}
  GPUCore.PTXBar.Overrun: PTX-9.7.15.1-OVERRUN (isa), tiers {stated}, status {active}
  GPUCore.PTXBar.RedMix: PTX-9.7.15.1-RED-MIX (isa), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXAlloc.allocSched

/-! ## Exclusive allocations across CTAs (BUGS.md B119)

The programs of `PermitProg`: each agent is a CTA, and the parameter is the target's maximum for an
exclusive allocation (R-TMEM-EXCL-TARGET), here Table 58's values `max100` and `max107`. -/

/-- The instructions that the CTAs of `P` have left after the run of the schedule `s` from `σ`, or
`none` when a step faults: `some 0` when the run executes every instruction. -/
def permitLeft (P : PermitProg) : PermitState → List Nat → Option Nat
  | σ, [] => some ((List.range P.code.length).map fun c => (σ.code c).length).sum
  | σ, c :: s =>
    match permitStep P σ c with
    | none => permitLeft P σ s
    | some (.error _) => none
    | some (.ok σ') => permitLeft P σ' s

/-- The program `P` of CTAs completes: the run of some schedule of `P.size` steps executes every
instruction of every CTA, with no fault on the way. -/
def PermitCompletes (P : PermitProg) : Prop :=
  ∃ s ∈ schedules P.code.length P.size, permitLeft P (permitInit P) s = some 0

/-- `PermitCompletes` is decidable: it quantifies over a finite list of schedules. -/
instance (P : PermitProg) : Decidable (PermitCompletes P) :=
  inferInstanceAs (Decidable (∃ s ∈ _, _))

/-- Table 58's maximum for an exclusive allocation on sm_100, sm_103 and sm_110. -/
def max100 : Nat := 512

/-- Table 58's maximum for an exclusive allocation on sm_107. -/
def max107 : Nat := 576

/-! ### `tmem .nCols` with `.exclusive` (PTX-9.7.18.7.1-EXCL-NCOLS, R-TMEM-EXCL-TARGET) -/

/-- **Triggers.** An exclusive allocation of 48 columns, not a multiple of 32. -/
def exclOdd : PermitProg := ⟨[[.allocExclusive 48, .deallocExclusive 48]], max100⟩

/-- `exclOdd` triggers `tmem .nCols`. -/
theorem exclOdd_triggers : exclOdd.Triggers (.tmem .nCols) := by decide

/-- **Triggers.** An exclusive allocation of 576 columns at sm_100's maximum. -/
def excl576at512 : PermitProg := ⟨[[.allocExclusive 576, .deallocExclusive 576]], max100⟩

/-- `excl576at512` triggers `tmem .nCols`. -/
theorem excl576at512_triggers : excl576at512.Triggers (.tmem .nCols) := by decide

/-- **No fault.** The same exclusive allocation of 576 columns at sm_107's maximum. -/
def excl576 : PermitProg := ⟨[[.allocExclusive 576, .deallocExclusive 576]], max107⟩

/-- `excl576` shows no fault and completes. -/
theorem excl576_faultFree : excl576.FaultFree ∧ PermitCompletes excl576 := by decide

/-- **No fault.** An exclusive allocation of 96 columns, a multiple of 32 that is not a power of 2,
which a non-exclusive allocation may not take (`badCols_iff`). -/
def excl96 : PermitProg := ⟨[[.allocExclusive 96, .deallocExclusive 96]], max100⟩

/-- `excl96` shows no fault and completes. -/
theorem excl96_faultFree : excl96.FaultFree ∧ PermitCompletes excl96 := by decide

/-! ### `tmem .exclusiveMismatch` (PTX-9.7.18.7.1-EXCL-DEALLOC) -/

/-- **Triggers.** An exclusive allocation freed by `tcgen05.dealloc` without `.exclusive`. -/
def mismatchPlain : PermitProg := ⟨[[.allocExclusive 64, .dealloc 64]], max100⟩

/-- `mismatchPlain` triggers `tmem .exclusiveMismatch`. -/
theorem mismatchPlain_triggers : mismatchPlain.Triggers (.tmem .exclusiveMismatch) := by decide

/-- **Triggers.** An allocation without `.exclusive` freed by `tcgen05.dealloc.exclusive`. -/
def mismatchExcl : PermitProg := ⟨[[.alloc 64, .deallocExclusive 64]], max100⟩

/-- `mismatchExcl` triggers `tmem .exclusiveMismatch`. -/
theorem mismatchExcl_triggers : mismatchExcl.Triggers (.tmem .exclusiveMismatch) := by decide

/-- **No fault.** Each allocation freed with its own kind, one CTA after the other. -/
def matched : PermitProg := ⟨[[.alloc 64, .dealloc 64, .allocExclusive 64, .deallocExclusive 64]],
  max100⟩

/-- `matched` shows no fault and completes. -/
theorem matched_faultFree : matched.FaultFree ∧ PermitCompletes matched := by decide

/-! ### `tmem .exclusiveNotSole` (PTX-9.7.18.7.1-EXCL-SOLE, R-TMEM-EXCL-OWNER) -/

/-- **Triggers.** A CTA allocates without `.exclusive` while it holds the exclusive
allocation. -/
def notSole : PermitProg :=
  ⟨[[.allocExclusive 64, .alloc 32, .dealloc 32, .deallocExclusive 64]], max100⟩

/-- `notSole` triggers `tmem .exclusiveNotSole`. -/
theorem notSole_triggers : notSole.Triggers (.tmem .exclusiveNotSole) := by decide

/-- **Blocked forever, no fault.** One CTA allocates exclusively twice, the second
time while it holds the first exclusive allocation, at sm_100's maximum. -/
def twoExcl : PermitProg := ⟨[[.allocExclusive 32, .allocExclusive 32]], max100⟩

/-- `twoExcl` shows no fault and does not complete, in this machine: its
second exclusive allocation blocks while the first is live (PTX-9.7.18.7.1-EXCLUSIVE), and only a
later instruction of the same CTA could free it. The machine of round 97 faulted there with
`tmem .exclusiveNotSole`, along the schedule [0, 0]. -/
theorem twoExcl_stuck : twoExcl.FaultFree ∧ ¬ PermitCompletes twoExcl := by decide

/-- **No fault.** One CTA allocates exclusively, frees the allocation with the
matching `tcgen05.dealloc.exclusive`, and allocates exclusively again. -/
def exclTwice : PermitProg :=
  ⟨[[.allocExclusive 32, .deallocExclusive 32, .allocExclusive 32, .deallocExclusive 32]], max100⟩

/-- `exclTwice` shows no fault and completes: its second exclusive allocation runs once the first
is freed. -/
theorem exclTwice_faultFree : exclTwice.FaultFree ∧ PermitCompletes exclTwice := by decide

/-- **No fault, across CTAs.** CTA 0 allocates exclusively while CTA 1 allocates without
`.exclusive`: whichever allocates first, the other blocks until the deallocation (PTX-9.7.18.7.1-
EXCLUSIVE and -EXCL-OTHER), so no schedule faults and one completes. -/
def crossCta : PermitProg :=
  ⟨[[.allocExclusive 64, .deallocExclusive 64], [.alloc 32, .dealloc 32]], max100⟩

/-- `crossCta` shows no fault and completes. -/
theorem crossCta_faultFree : crossCta.FaultFree ∧ PermitCompletes crossCta := by decide

/-- **No fault, across CTAs, two exclusive allocations.** Both CTAs allocate exclusively, one
after the other's deallocation. -/
def crossExcl : PermitProg :=
  ⟨[[.allocExclusive 512, .deallocExclusive 512], [.allocExclusive 256, .deallocExclusive 256]],
    max100⟩

/-- `crossExcl` shows no fault and completes. -/
theorem crossExcl_faultFree : crossExcl.FaultFree ∧ PermitCompletes crossExcl := by decide

/-- **Blocked forever, no fault.** A CTA's exclusive allocation waits for its own live allocation
without `.exclusive`, which only its later instructions free. -/
def selfBlock : PermitProg :=
  ⟨[[.alloc 32, .allocExclusive 64, .deallocExclusive 64, .dealloc 32]], max100⟩

/-- `selfBlock` shows no fault and does not complete. -/
theorem selfBlock_stuck : selfBlock.FaultFree ∧ ¬ PermitCompletes selfBlock := by decide

/-! ### `tmem .exclusiveDeallocCols` (PTX-9.7.18.7.1-EXCL-MATCH) -/

/-- **Triggers.** The exclusive allocation of 64 columns freed as 32. -/
def deallocCols : PermitProg := ⟨[[.allocExclusive 64, .deallocExclusive 32]], max100⟩

/-- `deallocCols` triggers `tmem .exclusiveDeallocCols`. -/
theorem deallocCols_triggers : deallocCols.Triggers (.tmem .exclusiveDeallocCols) := by decide

/-! ### `tmem .notDeallocated` across CTAs (PTX-9.7.18.7.1-DEALLOC-EXIT) -/

/-- **Triggers.** CTA 0's exclusive allocation is never freed; CTA 1 allocates and frees before
it, or waits forever. -/
def heldExcl : PermitProg := ⟨[[.allocExclusive 64], [.alloc 32, .dealloc 32]], max100⟩

/-- `heldExcl` triggers `tmem .notDeallocated`: at the end of a schedule in which CTA 1 frees its
allocation before CTA 0 allocates. -/
theorem heldExcl_triggers : heldExcl.Triggers (.tmem .notDeallocated) := by decide

/-! ### `sole_reach` -/

/-- `sole_reach` at `crossCta` after CTA 0's exclusive allocation: no CTA has a live allocation
without `.exclusive`. -/
theorem crossCta_sole {σ' : PermitState} (h : permitRun crossCta (permitInit crossCta) [0] = some σ') :
    Sole crossCta.code.length σ' :=
  sole_reach h

/-- `sole_reach` at `crossExcl`, along a schedule that runs both CTAs in turn. -/
theorem crossExcl_sole {σ' : PermitState}
    (h : permitRun crossExcl (permitInit crossExcl) [1, 0, 1, 0] = some σ') :
    Sole crossExcl.code.length σ' :=
  sole_reach h

/-- `sole_run` from the state after CTA 1 of `crossCta` allocates: the later run, in which CTA 0's
exclusive allocation waits for CTA 1's deallocation, keeps `Sole`. -/
theorem crossCta_sole_run {σ' : PermitState}
    (h : permitRun crossCta ((permitRun crossCta (permitInit crossCta) [1]).getD
      (permitInit crossCta)) [0, 1, 0, 0] = some σ') :
    Sole crossCta.code.length σ' :=
  sole_run (by unfold Sole; decide) h

/-- `sole_run` from the state after the first three instructions of `matched`, the third its
exclusive allocation, along the step that frees it. -/
theorem matched_sole_run {σ' : PermitState}
    (h : permitRun matched ((permitRun matched (permitInit matched) [0, 0, 0]).getD
      (permitInit matched)) [0] = some σ') :
    Sole matched.code.length σ' :=
  sole_run (by unfold Sole; decide) h

/--
info: footprint of GPUCore.PTXAlloc.permitSched: 8 clauses
  GPUCore.PTXAlloc.BadCols: PTX-9.7.18.7.1-NCOLS (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.DeallocCols: PTX-9.7.18.7.1-EXCL-MATCH (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.DeallocMismatch: PTX-9.7.18.7.1-EXCL-DEALLOC (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.ExclCols: PTX-9.7.18.7.1-EXCL-NCOLS, R-TMEM-EXCL-TARGET (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXAlloc.Held: PTX-9.7.18.7.1-DEALLOC-EXIT (res), tiers {stated}, status {active}
  GPUCore.PTXAlloc.NotSole: PTX-9.7.18.7.1-EXCL-SOLE (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.OwnAlloc: R-TMEM-EXCL-OWNER (isa), tiers {reading}, status {active}
  GPUCore.PTXAlloc.PermitBlocked: PTX-9.7.18.7.1-EXCLUSIVE, PTX-9.7.18.7.1-EXCL-OTHER (res), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXAlloc.permitSched

/--
info: footprint of GPUCore.PTXAlloc.sole_reach: 7 clauses
  GPUCore.PTXAlloc.BadCols: PTX-9.7.18.7.1-NCOLS (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.DeallocCols: PTX-9.7.18.7.1-EXCL-MATCH (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.DeallocMismatch: PTX-9.7.18.7.1-EXCL-DEALLOC (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.ExclCols: PTX-9.7.18.7.1-EXCL-NCOLS, R-TMEM-EXCL-TARGET (isa), tiers {stated, reading}, status {active}
  GPUCore.PTXAlloc.NotSole: PTX-9.7.18.7.1-EXCL-SOLE (isa), tiers {stated}, status {active}
  GPUCore.PTXAlloc.OwnAlloc: R-TMEM-EXCL-OWNER (isa), tiers {reading}, status {active}
  GPUCore.PTXAlloc.PermitBlocked: PTX-9.7.18.7.1-EXCLUSIVE, PTX-9.7.18.7.1-EXCL-OTHER (res), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint GPUCore.PTXAlloc.sole_reach

/-- info: lint_strata: 5 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.permitExec GPUCore.PTXAlloc.permitStep GPUCore.PTXAlloc.permitRun
  GPUCore.PTXAlloc.sole_run GPUCore.PTXAlloc.sole_reach

/-! ## Which programs trigger the faults `tmem` and `regs` (BUGS.md B119)

The theorems of GPUCore/PTXAlloc.lean for every program, at programs of up to 16 instructions,
whose schedules are too many to decide: `ctaGroupMix_of_triggers`, `triggers_iff_ctaGroupMix`,
`nCols_of_triggers`, `triggers_nCols_of_first`, `allocAfterRelinquish_of_triggers`,
`colsGrow_of_triggers`, `notDeallocated_of_triggers`, `partialWarpgroup_of_triggers` and
`unsynchronized_of_triggers`, at two programs each. -/

/-- An instruction of the warp `a` of `P` makes `a` a warp of `P`, and is among the instructions of
all the warps of `P`. -/
theorem mem_flatten {P : AllocProg} {a : Nat} {op : AllocOp} (h : op ∈ P.code.getD a []) :
    a < P.code.length ∧ op ∈ P.code.flatten := by
  have ha : a < P.code.length := Nat.lt_of_not_le fun hle => by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none hle] at h
    cases h
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha, Option.getD_some] at h
  exact ⟨ha, List.mem_flatten.mpr ⟨_, List.getElem_mem ha, h⟩⟩

/-- The column counts of the `tcgen05.alloc` instructions of `P`, over all its warps. -/
def allocCounts (P : AllocProg) : List Nat :=
  P.code.flatten.filterMap fun op => match op with
    | .alloc n => some n
    | _ => none

/-- The column count of a `tcgen05.alloc` of a warp of `P` is among `allocCounts P`. -/
theorem mem_allocCounts {P : AllocProg} {a n : Nat} (h : AllocOp.alloc n ∈ P.code.getD a []) :
    n ∈ allocCounts P :=
  List.mem_filterMap.mpr ⟨_, (mem_flatten h).2, rfl⟩

/-- Four warps, 16 instructions, all `.cta_group::1`: allocations of 64 and 32 columns, `setmaxnreg`
in two warps, CTA barriers, and no `tcgen05.relinquish_alloc_permit`. -/
def wide : AllocProg :=
  ⟨[[.alloc 64, .bar (.sync 0), .tcgen05 false, .dealloc],
    [.bar (.sync 0), .alloc 32, .tcgen05 false, .dealloc],
    [.tcgen05 false, .bar (.sync 0), .setmaxnreg true 232, .bar (.sync 1)],
    [.bar (.sync 0), .setmaxnreg false 40, .bar (.sync 1), .tcgen05 false]], four⟩

/-- Four warps, 16 instructions, all `.cta_group::1`: four allocations of 128 columns, a
`tcgen05.relinquish_alloc_permit`, and no `setmaxnreg`. -/
def wideSame : AllocProg :=
  ⟨[[.alloc 128, .bar (.sync 0), .dealloc, .relinquish],
    [.bar (.sync 0), .alloc 128, .tcgen05 false, .dealloc],
    [.alloc 128, .tcgen05 false, .bar (.sync 0), .dealloc],
    [.tcgen05 false, .bar (.sync 0), .alloc 128, .dealloc]], four⟩

/-- Four warps, 16 instructions: `tcgen05` instructions with `.cta_group::2` only, the first one
first in warp 0, `setmaxnreg` in every warp, and no allocation. -/
def wideTwo : AllocProg :=
  ⟨[[.tcgen05 true, .bar (.sync 0), .setmaxnreg true 232, .tcgen05 true],
    [.setmaxnreg false 40, .bar (.sync 0), .tcgen05 true, .bar (.sync 1)],
    [.bar (.sync 0), .tcgen05 true, .setmaxnreg false 40, .bar (.sync 1)],
    [.tcgen05 true, .tcgen05 true, .bar (.sync 0), .setmaxnreg false 40]], four⟩

/-- Four warps, 16 instructions: `tcgen05` instructions with `.cta_group::2`, the first one first
in warp 0, and an allocation, read as `.cta_group::1`, in warp 1. -/
def wideMix : AllocProg :=
  ⟨[[.tcgen05 true, .bar (.sync 0), .tcgen05 true, .setmaxnreg true 232],
    [.bar (.sync 0), .alloc 32, .dealloc, .setmaxnreg true 232],
    [.setmaxnreg true 232, .bar (.sync 0), .tcgen05 true, .bar (.sync 1)],
    [.bar (.sync 0), .tcgen05 true, .bar (.sync 1), .setmaxnreg true 232]], four⟩

/-- Three warps, 13 instructions, all `.cta_group::1`: warp 1 first allocates 48 columns, which is
no power of 2. -/
def wideBad : AllocProg :=
  ⟨[[.bar (.sync 0), .alloc 32, .tcgen05 false, .dealloc, .bar (.sync 1)],
    [.alloc 48, .bar (.sync 0), .dealloc, .bar (.sync 1)],
    [.setmaxnreg false 40, .bar (.sync 0), .tcgen05 false, .bar (.sync 1)]], three⟩

/-- Four warps, 16 instructions, all `.cta_group::1`: warp 3 first allocates 1024 columns, above
512. -/
def wideOdd : AllocProg :=
  ⟨[[.bar (.sync 0), .alloc 256, .tcgen05 false, .dealloc],
    [.tcgen05 false, .bar (.sync 0), .setmaxnreg true 232, .relinquish],
    [.setmaxnreg true 232, .bar (.sync 0), .tcgen05 false, .dealloc],
    [.alloc 1024, .bar (.sync 0), .dealloc, .setmaxnreg true 232]], four⟩

/-- One warp, eight instructions: three `setmaxnreg`, CTA barriers of one arrival, `tcgen05`
instructions with `.cta_group::2`, a `tcgen05.relinquish_alloc_permit`, and no allocation. -/
def soloRegs : AllocProg :=
  ⟨[[.setmaxnreg true 232, .bar (.sync 0), .setmaxnreg false 40, .tcgen05 true, .bar (.sync 0),
    .setmaxnreg true 120, .relinquish, .tcgen05 true]], fun _ => 1⟩

/-- `ctaGroupMix_of_triggers` at `wide`: all its `tcgen05` instructions are `.cta_group::1`. -/
theorem wide_not_ctaGroupMix : ¬ wide.Triggers (.tmem .ctaGroupMix) :=
  fun h => absurd (ctaGroupMix_of_triggers h) (by decide)

/-- `ctaGroupMix_of_triggers` at `wideSame`. -/
theorem wideSame_not_ctaGroupMix : ¬ wideSame.Triggers (.tmem .ctaGroupMix) :=
  fun h => absurd (ctaGroupMix_of_triggers h) (by decide)

/-- `triggers_iff_ctaGroupMix` at `wideMix`, whose warp 0 starts with a `tcgen05` instruction:
it triggers `tmem .ctaGroupMix`. -/
theorem wideMix_triggers : wideMix.Triggers (.tmem .ctaGroupMix) :=
  (triggers_iff_ctaGroupMix (a := 0) (by decide) rfl (by decide)).mpr (by decide)

/-- `triggers_iff_ctaGroupMix` at `wideTwo`, all `.cta_group::2`: it does not trigger `tmem
.ctaGroupMix`. -/
theorem wideTwo_not_ctaGroupMix : ¬ wideTwo.Triggers (.tmem .ctaGroupMix) := fun h =>
  absurd ((triggers_iff_ctaGroupMix (a := 0) (by decide) rfl (by decide)).mp h) (by decide)

/-- `nCols_of_triggers` at `wide`: it allocates 64 and 32 columns. -/
theorem wide_not_nCols : ¬ wide.Triggers (.tmem .nCols) := fun h =>
  let ⟨_, n, hm, hb⟩ := nCols_of_triggers h
  (by decide : ∀ n ∈ allocCounts wide, ¬ BadCols n) n (mem_allocCounts hm) hb

/-- `nCols_of_triggers` at `wideSame`: it allocates 128 columns. -/
theorem wideSame_not_nCols : ¬ wideSame.Triggers (.tmem .nCols) := fun h =>
  let ⟨_, n, hm, hb⟩ := nCols_of_triggers h
  (by decide : ∀ n ∈ allocCounts wideSame, ¬ BadCols n) n (mem_allocCounts hm) hb

/-- `triggers_nCols_of_first` at `wideBad`, warp 1. -/
theorem wideBad_triggers : wideBad.Triggers (.tmem .nCols) :=
  triggers_nCols_of_first (a := 1) (by decide) rfl (by decide) (by decide)

/-- `triggers_nCols_of_first` at `wideOdd`, warp 3. -/
theorem wideOdd_triggers : wideOdd.Triggers (.tmem .nCols) :=
  triggers_nCols_of_first (a := 3) (by decide) rfl (by decide) (by decide)

/-- `allocAfterRelinquish_of_triggers` at `wide`: no warp relinquishes the permit. -/
theorem wide_not_afterRelinquish : ¬ wide.Triggers (.tmem .allocAfterRelinquish) := fun h =>
  let ⟨_, _, _, hm, _⟩ := allocAfterRelinquish_of_triggers h
  (by decide : AllocOp.relinquish ∉ wide.code.flatten) (mem_flatten hm).2

/-- `allocAfterRelinquish_of_triggers` at `soloRegs`: it relinquishes the permit and never
allocates. -/
theorem soloRegs_not_afterRelinquish : ¬ soloRegs.Triggers (.tmem .allocAfterRelinquish) :=
  fun h =>
    let ⟨_, _, n, _, hm⟩ := allocAfterRelinquish_of_triggers h
    (by decide : ∀ n ∈ allocCounts soloRegs, False) n (mem_allocCounts hm)

/-- `colsGrow_of_triggers` at `wideSame`: all its allocations are of 128 columns. -/
theorem wideSame_not_colsGrow : ¬ wideSame.Triggers (.tmem .colsGrow) := fun h =>
  let ⟨_, _, m, n, hm, hn, hlt⟩ := colsGrow_of_triggers h
  (by decide : ∀ m ∈ allocCounts wideSame, ∀ n ∈ allocCounts wideSame, ¬ m < n) m
    (mem_allocCounts hm) n (mem_allocCounts hn) hlt

/-- `colsGrow_of_triggers` at `wideTwo`: it never allocates. -/
theorem wideTwo_not_colsGrow : ¬ wideTwo.Triggers (.tmem .colsGrow) := fun h =>
  let ⟨_, _, m, _, hm, _, _⟩ := colsGrow_of_triggers h
  (by decide : ∀ m ∈ allocCounts wideTwo, False) m (mem_allocCounts hm)

/-- `notDeallocated_of_triggers` at `wideTwo`: it never allocates. -/
theorem wideTwo_not_notDeallocated : ¬ wideTwo.Triggers (.tmem .notDeallocated) := fun h =>
  let ⟨_, n, hm⟩ := notDeallocated_of_triggers h
  (by decide : ∀ n ∈ allocCounts wideTwo, False) n (mem_allocCounts hm)

/-- `notDeallocated_of_triggers` at `soloRegs`: it never allocates. -/
theorem soloRegs_not_notDeallocated : ¬ soloRegs.Triggers (.tmem .notDeallocated) := fun h =>
  let ⟨_, n, hm⟩ := notDeallocated_of_triggers h
  (by decide : ∀ n ∈ allocCounts soloRegs, False) n (mem_allocCounts hm)

/-- `partialWarpgroup_of_triggers` at `soloRegs`: it has one warp. -/
theorem soloRegs_not_partial : ¬ soloRegs.Triggers (.regs .partialWarpgroup) := by
  intro h
  obtain ⟨a, v, _, _, hm, hva, hv⟩ := partialWarpgroup_of_triggers h
  have ha := (mem_flatten hm).1
  have hl : soloRegs.code.length = 1 := rfl
  omega

/-- `partialWarpgroup_of_triggers` at `wideSame`: it has no `setmaxnreg`. -/
theorem wideSame_not_partial : ¬ wideSame.Triggers (.regs .partialWarpgroup) := by
  intro h
  obtain ⟨_, _, _, _, hm, -, -⟩ := partialWarpgroup_of_triggers h
  have hall : wideSame.code.flatten.all (fun op => !(op matches .setmaxnreg _ _)) = true := by
    decide
  exact Bool.false_ne_true (List.all_eq_true.mp hall _ (mem_flatten hm).2)

/-- `true` at a `setmaxnreg` instruction. -/
def isReg : AllocOp → Bool
  | .setmaxnreg _ _ => true
  | _ => false

/-- Instructions `l₁ ++ setmaxnreg inc r :: l₂`, with a `setmaxnreg` in `l₂`, have at least two
`setmaxnreg` (`isReg`). -/
theorem two_le_countP_isReg {l l₁ l₂ : List AllocOp} {inc inc' : Bool} {r r' : Nat}
    (h : l = l₁ ++ .setmaxnreg inc r :: l₂) (hm : AllocOp.setmaxnreg inc' r' ∈ l₂) :
    2 ≤ l.countP isReg := by
  subst h
  have h₂ : 0 < l₂.countP isReg := List.countP_pos_iff.mpr ⟨_, hm, rfl⟩
  simp only [List.countP_append, List.countP_cons, isReg, ↓reduceIte]
  omega

/-- `unsynchronized_of_triggers` at `P` whose warps have at most one `setmaxnreg` each. -/
theorem not_unsynchronized {P : AllocProg}
    (hP : ∀ a < P.code.length, (P.code.getD a []).countP isReg < 2) :
    ¬ P.Triggers (.regs .unsynchronized) := by
  intro h
  obtain ⟨a, l₁, l₂, inc, r, inc', r', hc, hm⟩ := unsynchronized_of_triggers h
  have hmem : AllocOp.setmaxnreg inc r ∈ P.code.getD a [] := by
    rw [hc]
    exact List.mem_append_right _ (List.mem_cons_self ..)
  exact absurd (two_le_countP_isReg hc hm) (Nat.not_le.mpr (hP a (mem_flatten hmem).1))

/-- `unsynchronized_of_triggers` at `wide`: warps 2 and 3 have one `setmaxnreg` each, the others
none. -/
theorem wide_not_unsynchronized : ¬ wide.Triggers (.regs .unsynchronized) :=
  not_unsynchronized (by decide)

/-- `unsynchronized_of_triggers` at `wideTwo`: each of its four warps has one `setmaxnreg`. -/
theorem wideTwo_not_unsynchronized : ¬ wideTwo.Triggers (.regs .unsynchronized) :=
  not_unsynchronized (by decide)

/-- info: lint_strata: 9 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.ctaGroupMix_of_triggers GPUCore.PTXAlloc.triggers_iff_ctaGroupMix
  GPUCore.PTXAlloc.nCols_of_triggers GPUCore.PTXAlloc.triggers_nCols_of_first
  GPUCore.PTXAlloc.allocAfterRelinquish_of_triggers GPUCore.PTXAlloc.colsGrow_of_triggers
  GPUCore.PTXAlloc.notDeallocated_of_triggers GPUCore.PTXAlloc.partialWarpgroup_of_triggers
  GPUCore.PTXAlloc.unsynchronized_of_triggers

/-! ## Programs that trigger `tmem .allocAfterRelinquish` and `.colsGrow` (BUGS.md B119)

The sufficient conditions of GPUCore/PTXAlloc.lean for every program, `allocAfterRelinquish_of_code`
and `colsGrow_of_code`, at two programs each: one of a single warp, decided by the theorem, and one
of four warps and 12 instructions or more, where the warp that faults is not the first. -/

/-- One warp that relinquishes the allocation permit and then allocates 32 columns. -/
def relinquishFirst : AllocProg := ⟨[[.relinquish, .alloc 32, .dealloc]], two⟩

/-- `relinquishFirst` triggers `tmem .allocAfterRelinquish`, by `allocAfterRelinquish_of_code` at
its warp 0. -/
theorem relinquishFirst_triggers : relinquishFirst.Triggers (.tmem .allocAfterRelinquish) :=
  allocAfterRelinquish_of_code (a := 0) (by decide) rfl (by decide)

/-- Four warps behind a barrier, whose warp 2 relinquishes the allocation permit and then
allocates 64 columns. -/
def relinquishMid : AllocProg :=
  ⟨[[.alloc 32, .bar (.sync 0), .dealloc], [.bar (.sync 0), .tcgen05 false],
    [.relinquish, .alloc 64, .dealloc, .bar (.sync 0)], [.bar (.sync 0), .tcgen05 false]], four⟩

/-- `relinquishMid` triggers `tmem .allocAfterRelinquish`, by `allocAfterRelinquish_of_code` at its
warp 2. -/
theorem relinquishMid_triggers : relinquishMid.Triggers (.tmem .allocAfterRelinquish) :=
  allocAfterRelinquish_of_code (a := 2) (by decide) rfl (by decide)

/-- One warp that allocates 32 columns and then 64. -/
def growFirst : AllocProg := ⟨[[.alloc 32, .alloc 64, .dealloc, .dealloc]], two⟩

/-- `growFirst` triggers `tmem .colsGrow`, by `colsGrow_of_code` at its warp 0. -/
theorem growFirst_triggers : growFirst.Triggers (.tmem .colsGrow) :=
  colsGrow_of_code (a := 0) (by decide) rfl (by decide) (by decide) (by decide) (by decide)

/-- Four warps behind a barrier, whose warp 3 allocates 128 columns and then 256. -/
def growMid : AllocProg :=
  ⟨[[.bar (.sync 0)], [.tcgen05 false, .bar (.sync 0)], [.bar (.sync 0), .alloc 32, .dealloc],
    [.alloc 128, .alloc 256, .dealloc, .dealloc, .bar (.sync 0)]], four⟩

/-- `growMid` triggers `tmem .colsGrow`, by `colsGrow_of_code` at its warp 3. -/
theorem growMid_triggers : growMid.Triggers (.tmem .colsGrow) :=
  colsGrow_of_code (a := 3) (by decide) rfl (by decide) (by decide) (by decide) (by decide)

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.allocAfterRelinquish_of_code GPUCore.PTXAlloc.colsGrow_of_code

/-! ## Programs that trigger `regs .partialWarpgroup` from their first instructions (BUGS.md B119)

The sufficient condition of GPUCore/PTXAlloc.lean for every program, `partialWarpgroup_of_code`, at
two programs: one of two warps, and one of four warps and 12 instructions, where the two warps whose
first `setmaxnreg` instructions differ are not the first and the warp run first is the later one. -/

/-- Two warps that start with `setmaxnreg.inc` to 232 registers and `setmaxnreg.dec` to 40, then
synchronize on a barrier. -/
def regDiffer : AllocProg :=
  ⟨[[.setmaxnreg true 232, .bar (.sync 0)], [.setmaxnreg false 40, .bar (.sync 0)]], two⟩

/-- `regDiffer` triggers `regs .partialWarpgroup`, by `partialWarpgroup_of_code` at its warps 0
and 1. -/
theorem regDiffer_triggers : regDiffer.Triggers (.regs .partialWarpgroup) :=
  partialWarpgroup_of_code (v := 0) (a := 1) (by decide) (by decide) rfl rfl (by decide)

/-- Four warps behind a barrier, whose warps 2 and 3 start with `setmaxnreg.dec` to 24 and to 40
registers and later run `setmaxnreg.inc` to 232. -/
def regDifferMid : AllocProg :=
  ⟨[[.tcgen05 false, .bar (.sync 0), .tcgen05 false], [.tcgen05 false, .bar (.sync 0),
    .tcgen05 false], [.setmaxnreg false 24, .bar (.sync 0), .setmaxnreg true 232],
    [.setmaxnreg false 40, .bar (.sync 0), .setmaxnreg true 232]], four⟩

/-- `regDifferMid` triggers `regs .partialWarpgroup`, by `partialWarpgroup_of_code` at its warps 3
and 2, warp 3 run first. -/
theorem regDifferMid_triggers : regDifferMid.Triggers (.regs .partialWarpgroup) :=
  partialWarpgroup_of_code (v := 3) (a := 2) (by decide) (by decide) rfl rfl (by decide)

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.partialWarpgroup_of_code

/-! ## Programs that trigger `regs .unsynchronized` from their first instructions (BUGS.md B119)

The sufficient condition of GPUCore/PTXAlloc.lean for every program, `unsynchronized_of_code`, at
two programs: one of a single warp, and one of four warps and 12 instructions, where the warp that
runs two `setmaxnreg` instructions with no barrier between them is not the first. -/

/-- One warp that runs `setmaxnreg.dec` to 40 registers and then `setmaxnreg.inc` to 232, with no
barrier between them. -/
def regTwice : AllocProg := ⟨[[.setmaxnreg false 40, .setmaxnreg true 232]], two⟩

/-- `regTwice` triggers `regs .unsynchronized`, by `unsynchronized_of_code` at its warp 0. -/
theorem regTwice_triggers : regTwice.Triggers (.regs .unsynchronized) :=
  unsynchronized_of_code (a := 0) (by decide) rfl

/-- Four warps behind a barrier, whose warp 1 runs `setmaxnreg.dec` to 40 and to 24 registers
before it arrives at the barrier. -/
def regTwiceMid : AllocProg :=
  ⟨[[.tcgen05 false, .bar (.sync 0), .tcgen05 false], [.setmaxnreg false 40,
    .setmaxnreg false 24, .bar (.sync 0)], [.bar (.sync 0), .tcgen05 false],
    [.tcgen05 false, .bar (.sync 0), .tcgen05 false, .tcgen05 false]], four⟩

/-- `regTwiceMid` triggers `regs .unsynchronized`, by `unsynchronized_of_code` at its warp 1. -/
theorem regTwiceMid_triggers : regTwiceMid.Triggers (.regs .unsynchronized) :=
  unsynchronized_of_code (a := 1) (by decide) rfl

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.unsynchronized_of_code

/-! ## Programs that trigger `tmem .notDeallocated` from allocations never freed (BUGS.md B119)

The sufficient condition of GPUCore/PTXAlloc.lean for every program, `notDeallocated_of_code`, at
two programs: one of a single warp, and one of four warps of 12 allocations, one warp with none. -/

/-- One warp that allocates 32 columns twice and frees nothing. -/
def allocKeep : AllocProg := ⟨[[.alloc 32, .alloc 32]], two⟩

/-- `allocKeep` triggers `tmem .notDeallocated`, by `notDeallocated_of_code` at 32 columns. -/
theorem allocKeep_triggers : allocKeep.Triggers (.tmem .notDeallocated) :=
  notDeallocated_of_code (n := 32) (by decide) (by decide) ⟨_, List.mem_cons_self .., by simp⟩

/-- Four warps, three of which allocate 128 columns, 12 times in all, and none of which frees. -/
def allocKeepFour : AllocProg :=
  ⟨[[.alloc 128, .alloc 128, .alloc 128], [], [.alloc 128, .alloc 128, .alloc 128, .alloc 128,
    .alloc 128, .alloc 128], [.alloc 128, .alloc 128, .alloc 128]], four⟩

/-- `allocKeepFour` triggers `tmem .notDeallocated`, by `notDeallocated_of_code` at 128 columns. -/
theorem allocKeepFour_triggers : allocKeepFour.Triggers (.tmem .notDeallocated) :=
  notDeallocated_of_code (n := 128) (by decide) (by decide) ⟨_, List.mem_cons_self .., by simp⟩

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata GPUCore.PTXAlloc.notDeallocated_of_code

end GPUCore.Tests.PTXAlloc
