module

public import GPUCore.Lint
public import GPUCore.PTXBar

/-!
# The Tensor Memory and `setmaxnreg` faults of PTX ISA 9.5

LANES.md A8 (BUGS.md B119) and REDESIGN.md 3.5: the stated rules of PTX ISA 9.5 on
`tcgen05.alloc` (§9.7.18.7.1) as the faults `tmem` of GPUCore/Fault.lean, and those on
`setmaxnreg` (§9.7.21.5) as the faults `regs`, over programs of the warps of one warpgroup of one
CTA, with the CTA barriers of GPUCore/PTXBar.lean to order them.

* `PTXAlloc.AllocOp`: a barrier instruction of GPUCore/PTXBar.lean, `tcgen05.alloc`,
  `tcgen05.dealloc`, `tcgen05.relinquish_alloc_permit`, `setmaxnreg`, and another `tcgen05`
  instruction by its `.cta_group` value (`AllocOp.ctaGroup`). `PTXAlloc.AllocProg`: the
  instructions of each warp and, as its parameter, the arrivals that complete a phase of each
  barrier object.
* `PTXAlloc.AllocState` and `PTXAlloc.allocStep`: a run, one instruction at a time; a barrier
  instruction runs as `PTXBar.barExec`, and blocks its warp as it does there. The kernel exits
  when every warp has run all its instructions and waits at no barrier. `PTXAlloc.exitFault` is
  the check at the end of a run: `Live` when the kernel exits, `RegPartial` whether or not it
  does, and `CtaGroupMix`, which a `tcgen05` instruction also checks when it runs.
* The clauses, each a `@[clause]` with its registry entry of GPUCore/Registry/NVIDIA.lean:
  `PTXAlloc.AfterRelinquish` (PTX-9.7.18.7.1-RELINQUISH, the fault `tmem .allocAfterRelinquish`),
  `PTXAlloc.BadCols` (PTX-9.7.18.7.1-NCOLS, `tmem .nCols`), `PTXAlloc.ColsGrow`
  (PTX-9.7.18.7.1-COLS-GROW, `tmem .colsGrow`), `PTXAlloc.CtaGroupMix`
  (PTX-9.7.18.7.1-CTA-GROUP, `tmem .ctaGroupMix`), `PTXAlloc.Live` (PTX-9.7.18.7.1-DEALLOC-EXIT,
  `tmem .notDeallocated`), `PTXAlloc.RegMismatch` (PTX-9.7.21.5-WARPGROUP, `regs
  .partialWarpgroup`), `PTXAlloc.RegPartial` (PTX-9.7.21.5-PARTIAL-UB, `regs .partialWarpgroup`)
  and `PTXAlloc.RegUnsynced` (PTX-9.7.21.5-SYNC, `regs .unsynchronized`).
* `PTXAlloc.allocSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs,
  with `exitFault` as its check at the end of a schedule; a program's
  `AgentProg.Triggers` and `AgentProg.FaultFree` are as in GPUCore/PTXBar.lean, decided by
  `decide`.
* Exclusive allocations (BUGS.md B119): `PTXAlloc.PermitProg`, the programs of the CTAs
  that share the Tensor Memory allocation permit, one agent per CTA (its index), with the target's
  maximum for an exclusive allocation as the parameter, never a fixed 512 or 576.
  `PTXAlloc.PermitOp`: `tcgen05.alloc` and `tcgen05.dealloc`, each with or without `.exclusive`
  (`allocExclusive`, `deallocExclusive`), by column count. `PTXAlloc.permitSched` is their schedule
  machine: `PermitBlocked` (PTX-9.7.18.7.1-EXCLUSIVE and -EXCL-OTHER, read as blocking) makes an
  exclusive allocation wait until no other allocation is live, the exclusive allocation of its own
  CTA included, and another CTA's allocation wait while it is live, and the
  clauses `ExclCols` (PTX-9.7.18.7.1-EXCL-NCOLS and the reading R-TMEM-EXCL-TARGET, the fault `tmem
  .nCols`), `NotSole` (-EXCL-SOLE, `tmem .exclusiveNotSole`) with `OwnAlloc` (the reading
  R-TMEM-EXCL-OWNER), `DeallocMismatch` (-EXCL-DEALLOC, `tmem .exclusiveMismatch`), `DeallocCols`
  (-EXCL-MATCH, `tmem .exclusiveDeallocCols`) and `Held` (-DEALLOC-EXIT, `tmem .notDeallocated`)
  give its faults. `PTXAlloc.sole_run` and `sole_reach`: for every program and schedule, the
  exclusive allocation is the only live allocation (`Sole`).
Readings and departures, each printed on its declaration:

* The agents of a program are the warps of one warpgroup of one CTA: the CTA of the Tensor Memory
  rules and the warpgroup of `setmaxnreg`. A `setmaxnreg` instruction is named by its direction
  and register count, so two warps execute the same instruction when both agree.
* The explicit synchronization of §9.7.21.5 is a phase of a CTA barrier that every warp of the
  program arrives at; a warp's arrival counts the `setmaxnreg` instructions it ran before it.
* Tensor Memory is counted per CTA: a `tcgen05.dealloc` frees one live allocation, whichever warp
  made it; the column count of an allocation is not checked against what is free, and no
  instruction blocks for Tensor Memory or registers (PTX-9.7.18.7.1-ALLOC-BLOCKS and
  PTX-9.7.21.5-INC-BLOCKS are not transcribed).
* `tcgen05.alloc`, `tcgen05.dealloc` and `tcgen05.relinquish_alloc_permit` are read as
  `.cta_group::1`, since a program is of one CTA; a `.cta_group::2` value comes only from another
  `tcgen05` instruction, whose effect is not transcribed. `CtaGroupMix` is a condition on the
  program's instructions: a `tcgen05` instruction that runs checks it, and so does the end of
  every run, so that it holds when no `tcgen05` instruction runs (BUGS.md B119).
* Not transcribed: `.exclusive` in the programs of the warps of a CTA (`AllocProg`; it is in
  `PermitProg`), the peer CTA of `.cta_group::2`, Tensor Memory accesses, and the register
  contents of `setmaxnreg.inc` (PTX-9.7.21.5-UNDEF-REGS).
* `PermitProg`: each CTA's instructions are those of the one warp that, under
  `.cta_group::1`, performs its allocations and deallocations; every allocation is read as
  `.cta_group::1`, held by one CTA ("If .cta_group::1 is specified, ownership of the sole
  allocation is held by a single CTA."), so the joint ownership of `.cta_group::2` is not
  transcribed. "No other CTA may allocate" is read as blocking until the exclusive allocation is
  freed, "at which point the allocation permit becomes available again", not as a fault. An
  exclusive allocation of the CTA that holds the exclusive allocation blocks, as there is another
  live allocation (until round 98 it faulted), and so blocks for ever; its
  allocation without `.exclusive` is a fault (`OwnAlloc`): the reading R-TMEM-EXCL-OWNER, as the
  text blocks only exclusive allocations and other CTAs' allocations. Column counts
  are not checked against what is free, a deallocation names its allocation by its column count
  and frees nothing when the CTA has none of that count (the rule that `taddr` points to a live
  allocation is not transcribed), and the per-CTA rules of `AllocProg` (`ColsGrow`,
  `AfterRelinquish`, `CtaGroupMix`) are not checked over `PermitProg`. The target's maximum is
  the program's parameter, and which targets support `.exclusive` is not checked: the reading
  R-TMEM-EXCL-TARGET prints Table 58's values and the support list, which names only the
  families of sm_100f and sm_110f, against the text's sm_107f range.

Theorems, for every program of `allocSched` (BUGS.md B119), through
`AgentProg.not_triggers_of_inv` of GPUCore/Fault.lean: `ctaGroupMix_of_triggers` (`tmem
.ctaGroupMix` needs `CtaGroupMix`), with its converse `triggers_iff_ctaGroupMix` when some warp
starts with a `tcgen05` instruction; `nCols_of_triggers` (a `tcgen05.alloc` of a count that
`BadCols` refuses), with the sufficient condition `triggers_nCols_of_first` (such an allocation
first in a warp, and no `CtaGroupMix`); `allocAfterRelinquish_of_triggers` (a relinquish and an
allocation), `colsGrow_of_triggers` (two allocations of growing counts),
`notDeallocated_of_triggers` (an allocation) and `partialWarpgroup_of_triggers` (a `setmaxnreg`
and a second warp), necessary conditions whose converses do not hold for every program: the order
of the instructions, the barriers and the faults met first decide; and
`unsynchronized_of_triggers` (a warp with a `setmaxnreg` after a `setmaxnreg`), also only
necessary. `Live` is `@[resource_safety]` since round 98, as these `@[stratum U]` theorems
reach it. Sufficient conditions (BUGS.md B119), not converses:
`allocAfterRelinquish_of_code` (a warp that starts with a relinquish and then an allocation) and
`colsGrow_of_code` (a warp that starts with two allocations of growing counts that `BadCols`
accepts), each with no `CtaGroupMix`; `partialWarpgroup_of_code` (two warps that start with
different `setmaxnreg` instructions), `unsynchronized_of_code` (a warp that starts
with two `setmaxnreg` instructions) and `notDeallocated_of_code` (every instruction an
allocation of one count that `BadCols` accepts, and some instruction).
-/

@[expose] public section

namespace GPUCore.PTXAlloc

open GPUCore.PTXBar (upd)

/-- An instruction of a warp. -/
inductive AllocOp where
  /-- A barrier instruction of GPUCore/PTXBar.lean. -/
  | bar (op : PTXBar.BarOp)
  /-- `tcgen05.alloc` of `n` columns of Tensor Memory, without `.exclusive`. -/
  | alloc (n : Nat)
  /-- `tcgen05.dealloc` of a live allocation. -/
  | dealloc
  /-- `tcgen05.relinquish_alloc_permit`. -/
  | relinquish
  /-- `setmaxnreg.inc` (`inc`) or `setmaxnreg.dec` with the register count `r`. -/
  | setmaxnreg (inc : Bool) (r : Nat)
  /-- Another `tcgen05` instruction that takes the `.cta_group` qualifier (`tcgen05.mma`,
  `tcgen05.cp`, `tcgen05.shift`, `tcgen05.commit`), with `.cta_group::2` (`two`) or
  `.cta_group::1`; only its `.cta_group` value is transcribed, and it changes no state. -/
  | tcgen05 (two : Bool)
  deriving DecidableEq, Repr

/-- The `.cta_group` value that the instruction `op` specifies, `some true` for `.cta_group::2` and
`some false` for `.cta_group::1`, when it is a `tcgen05` instruction, and `none` when it is not.
`tcgen05.alloc`, `tcgen05.dealloc` and `tcgen05.relinquish_alloc_permit` are read as specifying
`.cta_group::1`: the warps of a program are of one CTA, which holds its allocations alone. -/
def AllocOp.ctaGroup : AllocOp → Option Bool
  | .alloc _ => some false
  | .dealloc => some false
  | .relinquish => some false
  | .tcgen05 two => some two
  | .bar _ => none
  | .setmaxnreg _ _ => none

/-- A program of the warps of a warpgroup: the instructions of each warp, in program order, and,
as its parameter `par`, the number of arrivals that completes a phase of each barrier object. -/
abbrev AllocProg := AgentProg AllocOp (PTXBar.Obj → Nat)

/-- The state of a run. -/
structure AllocState where
  /-- The state of the barrier objects (GPUCore/PTXBar.lean); its instructions are not read. -/
  bar : PTXBar.BarState
  /-- The instructions each warp has left. -/
  code : Nat → List AllocOp
  /-- The live Tensor Memory allocations of the CTA. -/
  live : Nat
  /-- The column count of the CTA's last allocation, if any. -/
  lastCols : Option Nat
  /-- Whether a warp of the CTA has run `tcgen05.relinquish_alloc_permit`. -/
  relinquished : Bool
  /-- The `setmaxnreg` instructions each warp has run, in order, each as its direction and
  register count. -/
  regs : Nat → List (Bool × Nat)
  /-- The number of `setmaxnreg` instructions each warp had run at its last arrival at each CTA
  barrier. -/
  regsAt : Nat → Nat → Nat
  /-- The number of `setmaxnreg` instructions after which every warp has synchronized: the most,
  over the completed phases of a CTA barrier that every warp arrives at, of the fewest that a warp
  had run at its arrival. -/
  synced : Nat

/-- The initial state of the program `P`: each warp at the start of its instructions, no
allocation and no `setmaxnreg`. -/
def allocInit (P : AllocProg) : AllocState where
  bar := PTXBar.barInit ⟨[], P.par⟩
  code := fun a => P.code.getD a []
  live := 0
  lastCols := none
  relinquished := false
  regs := fun _ => []
  regsAt := fun _ _ => 0
  synced := 0

/-- **tmem .allocAfterRelinquish**, PTX ISA 9.5 §9.7.18.7.1: "So, it is illegal for a CTA to
perform tcgen05.alloc after any of its constituent threads execute
tcgen05.relinquish_alloc_permit." A `tcgen05.alloc` when a warp of the CTA has run
`tcgen05.relinquish_alloc_permit` earlier in the run. -/
@[clause Registry.ptx_tmem_relinquish]
def AfterRelinquish (σ : AllocState) : Prop := σ.relinquished = true

/-- `AfterRelinquish` is decidable: it is an equality of Booleans. -/
instance (σ : AllocState) : Decidable (AfterRelinquish σ) := instDecidableEqBool _ _

/-- **tmem .nCols**, PTX ISA 9.5 §9.7.18.7.1: "If .exclusive is not specified, the operand nCols
must be a power of 2, in the range [32, 512]." The column count `n` of a `tcgen05.alloc` without
`.exclusive` is none of 32, 64, 128, 256 and 512, the powers of 2 in [32, 512]
(`badCols_iff`). `@[stated_text]`, since it is a stated clause: `#lint_release` waives its
equation lemma `BadCols.eq_1`, which `badCols_iff` realizes, only because the rules run on
`BadCols` itself. -/
@[clause Registry.ptx_tmem_ncols, stated_text]
def BadCols (n : Nat) : Prop := [32, 64, 128, 256, 512].contains n = false

/-- `BadCols` is decidable: it is an equality of Booleans. -/
instance (n : Nat) : Decidable (BadCols n) := instDecidableEqBool _ _

/-- **tmem .colsGrow**, PTX ISA 9.5 §9.7.18.7.1: "The number of columns allocated must not increase
between any two allocations in the execution order within the CTA. Increasing the number of
columns between two allocations results in undefined behavior." A `tcgen05.alloc` of `n` columns
after an allocation of the CTA of fewer columns: the last one, since by this clause the column
counts before it do not increase. -/
@[clause Registry.ptx_tmem_cols_grow]
def ColsGrow (σ : AllocState) (n : Nat) : Prop := σ.lastCols.any (· < n) = true

/-- `ColsGrow` is decidable: it is an equality of Booleans. -/
instance (σ : AllocState) (n : Nat) : Decidable (ColsGrow σ n) := instDecidableEqBool _ _

/-- **tmem .notDeallocated**, PTX ISA 9.5 §9.7.18.7.1: "All of the Tensor Memory that was
allocated using tcgen05.alloc instruction in a kernel, must be explicitly deallocated using
tcgen05.dealloc before the kernel exits." The CTA has a live allocation when the kernel exits.
`@[resource_safety]`: its entry is a stated finite resource-safety rule, deallocation
before the kernel exits, which the `@[stratum U]` theorems on the faults of `allocSched` reach
(rule R1). -/
@[clause Registry.ptx_tmem_dealloc_exit, resource_safety]
def Live (σ : AllocState) : Prop := 0 < σ.live

/-- `Live` is decidable: it is an inequality of numbers. -/
instance (σ : AllocState) : Decidable (Live σ) := Nat.decLt _ _

/-- **regs .partialWarpgroup**, PTX ISA 9.5 §9.7.21.5: "The same setmaxnreg instruction must be
executed by all warps in a warpgroup." The warp `a` runs the `setmaxnreg` `x` (its direction and
count) after `k` of them, while one of the `n` warps of the warpgroup ran another one after `k` of
its own. -/
@[clause Registry.ptx_setmaxnreg_warpgroup]
def RegMismatch (n : Nat) (σ : AllocState) (a : Nat) (x : Bool × Nat) : Prop :=
  ((List.range n).any fun w => ((σ.regs w)[(σ.regs a).length]?).any (· != x)) = true

/-- `RegMismatch` is decidable: it is an equality of Booleans. -/
instance (n : Nat) (σ : AllocState) (a : Nat) (x : Bool × Nat) : Decidable (RegMismatch n σ a x) :=
  instDecidableEqBool _ _

/-- The warp `w` of the `n` warps of the warpgroup can run no `setmaxnreg` after `σ`: no
`setmaxnreg` is left in its instructions, or no warp can step at `σ` (each has no instruction left
or is blocked at a barrier, and only a step changes the state), so that the run stays at `σ`. -/
def RegDone (n : Nat) (σ : AllocState) (w : Nat) : Bool :=
  (σ.code w).all (fun op => !(op matches .setmaxnreg _ _)) ||
    (List.range n).all fun a => (σ.code a).isEmpty || σ.bar.blocked a

/-- **regs .partialWarpgroup**, PTX ISA 9.5 §9.7.21.5: "If a setmaxnreg instruction is not executed
by all warps in the warpgroup, then the behavior is undefined." A warp `w` of the `n` warps of the
warpgroup that can run no `setmaxnreg` after `σ` (`RegDone`) has run fewer `setmaxnreg`
instructions than a warp `v`: for `k` above the count of `w`, the `k`-th `setmaxnreg` of `v` is
one that `w` never executes, whatever follows `σ`. It is checked at the end of every run
(`exitFault`), whether or not the kernel exits: a warp that waits forever at a
barrier never runs the instruction either. When the kernel exits, every warp is done, and the
clause is that two warps ran different numbers of `setmaxnreg` instructions. -/
@[clause Registry.ptx_setmaxnreg_partial_ub]
def RegPartial (n : Nat) (σ : AllocState) : Prop :=
  ((List.range n).any fun w =>
    RegDone n σ w && (List.range n).any fun v => (σ.regs w).length < (σ.regs v).length) = true

/-- `RegPartial` is decidable: it is an equality of Booleans. -/
instance (n : Nat) (σ : AllocState) : Decidable (RegPartial n σ) := instDecidableEqBool _ _

/-- **regs .unsynchronized**, PTX ISA 9.5 §9.7.21.5: "After executing a setmaxnreg instruction, all
warps in the warpgroup must synchronize explicitly before executing subsequent setmaxnreg
instructions." The warp `a` runs a `setmaxnreg` after `k ≥ 1` of them, and no phase of a CTA
barrier that every warp arrives at has completed with every warp arriving after its `k`-th. -/
@[clause Registry.ptx_setmaxnreg_sync]
def RegUnsynced (σ : AllocState) (a : Nat) : Prop := σ.synced < (σ.regs a).length

/-- `RegUnsynced` is decidable: it is an inequality of numbers. -/
instance (σ : AllocState) (a : Nat) : Decidable (RegUnsynced σ a) := Nat.decLt _ _

/-- **tmem .ctaGroupMix**, PTX ISA 9.5 §9.7.18.7.1: "All tcgen05 instructions within a kernel must
specify the same value for the .cta_group qualifier." Two `tcgen05` instructions of the program
`P`, of any warps, specify different `.cta_group` values (`AllocOp.ctaGroup`): one specifies
`.cta_group::1` and one `.cta_group::2`. A condition on the instructions of the kernel, whether or
not they run. -/
@[clause Registry.ptx_tmem_cta_group]
def CtaGroupMix (P : AllocProg) : Prop :=
  ((P.code.any fun c => c.any (·.ctaGroup == some false)) &&
    (P.code.any fun c => c.any (·.ctaGroup == some true))) = true

/-- `CtaGroupMix` is decidable: it is an equality of Booleans. -/
instance (P : AllocProg) : Decidable (CtaGroupMix P) := instDecidableEqBool _ _

/-- The warp `a` of `P` runs the barrier instruction `op` at `σ`, as `PTXBar.barExec` runs it. An
arrival at a CTA barrier records the number of `setmaxnreg` instructions `a` has run; when it
completes a phase of a CTA barrier that every warp arrives at, `synced` becomes at least the
fewest that a warp had run at its arrival. -/
def allocBar (P : AllocProg) (σ : AllocState) (a : Nat) (op : PTXBar.BarOp) :
    Except Fault AllocState :=
  let cta : Option Nat := match op with
    | .arrive b | .sync b | .red b => some b
    | _ => none
  match PTXBar.barExec ⟨[], P.par⟩ σ.bar a op with
  | .error f => .error f
  | .ok bar =>
    match cta with
    | none => .ok { σ with bar := bar }
    | some b =>
      let regsAt := upd σ.regsAt b (upd (σ.regsAt b) a (σ.regs a).length)
      let n := P.code.length
      let done := bar.phase (.cta b) != σ.bar.phase (.cta b) && P.par (.cta b) == n
      let low := ((List.range n).map (regsAt b)).foldr min (σ.regs a).length
      .ok { σ with bar := bar, regsAt := regsAt,
                   synced := if done then max σ.synced low else σ.synced }

/-- The warp `a` of `P` runs the instruction `op` at `σ`: the fault it shows or the next state.
A `tcgen05` instruction faults with `CtaGroupMix` first; `tcgen05.alloc` then with
`AfterRelinquish`, else `BadCols`, else `ColsGrow`; `setmaxnreg` with `RegMismatch`, else
`RegUnsynced`. -/
def allocExec (P : AllocProg) (σ : AllocState) (a : Nat) : AllocOp → Except Fault AllocState
  | .bar op => allocBar P σ a op
  | .alloc n =>
    if CtaGroupMix P then .error (.tmem .ctaGroupMix)
    else if AfterRelinquish σ then .error (.tmem .allocAfterRelinquish)
    else if BadCols n then .error (.tmem .nCols)
    else if ColsGrow σ n then .error (.tmem .colsGrow)
    else .ok { σ with live := σ.live + 1, lastCols := some n }
  | .dealloc =>
    if CtaGroupMix P then .error (.tmem .ctaGroupMix) else .ok { σ with live := σ.live - 1 }
  | .relinquish =>
    if CtaGroupMix P then .error (.tmem .ctaGroupMix) else .ok { σ with relinquished := true }
  | .setmaxnreg inc r =>
    if RegMismatch P.code.length σ a (inc, r) then .error (.regs .partialWarpgroup)
    else if RegUnsynced σ a then .error (.regs .unsynchronized)
    else .ok { σ with regs := upd σ.regs a (σ.regs a ++ [(inc, r)]) }
  | .tcgen05 _ => if CtaGroupMix P then .error (.tmem .ctaGroupMix) else .ok σ

/-- One step of the warp `a` of `P` at `σ`: `none` when `a` has no instruction left or is blocked
at a barrier (the step is skipped); otherwise its next instruction runs (`allocExec`). -/
def allocStep (P : AllocProg) (σ : AllocState) (a : Nat) : Option (Except Fault AllocState) :=
  match σ.code a with
  | [] => none
  | op :: rest =>
    if σ.bar.blocked a then none
    else some (allocExec P { σ with code := upd σ.code a rest } a op)

/-- The fault at the end of a run at `σ`: `tmem .notDeallocated` when the kernel exits (every warp
of `P` has run all its instructions and waits at no barrier) and `Live` holds; else `regs
.partialWarpgroup` when `RegPartial` holds, whether or not the kernel exits; else
`tmem .ctaGroupMix` when `CtaGroupMix` holds, though no `tcgen05` instruction ran; else `none`. -/
def exitFault (P : AllocProg) (σ : AllocState) : Option Fault :=
  if ((List.range P.code.length).all fun a => (σ.code a).isEmpty && !σ.bar.blocked a) = true ∧
      Live σ then some (.tmem .notDeallocated)
  else if RegPartial P.code.length σ then some (.regs .partialWarpgroup)
  else if CtaGroupMix P then some (.tmem .ctaGroupMix)
  else none

/-- The schedule machine of the programs of the warps of a warpgroup (`Sched` of
GPUCore/Fault.lean): the initial state `allocInit`, the step `allocStep`, and the check `exitFault`
at the end of a schedule. A program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of
this machine. -/
instance allocSched : Sched AllocOp (PTXBar.Obj → Nat) AllocState where
  start := allocInit
  next := allocStep
  halt := exitFault

/-- `BadCols` is the text's condition: a column count is not refused exactly when it is a power of
2 in [32, 512]. For every `n`. `@[stated_text]`: it reaches the stated clause `BadCols` only. -/
@[stated_text]
theorem badCols_iff (n : Nat) : ¬ BadCols n ↔ ∃ k, 5 ≤ k ∧ k ≤ 9 ∧ n = 2 ^ k := by
  constructor
  · intro h
    rw [BadCols, Bool.not_eq_false] at h
    simp only [List.contains_cons, List.contains_nil, Bool.or_false, Bool.or_eq_true,
      beq_iff_eq] at h
    rcases h with rfl | rfl | rfl | rfl | rfl
    · exact ⟨5, by decide, by decide, rfl⟩
    · exact ⟨6, by decide, by decide, rfl⟩
    · exact ⟨7, by decide, by decide, rfl⟩
    · exact ⟨8, by decide, by decide, rfl⟩
    · exact ⟨9, by decide, by decide, rfl⟩
  · rintro ⟨k, h5, h9, rfl⟩
    have : k = 5 ∨ k = 6 ∨ k = 7 ∨ k = 8 ∨ k = 9 := by omega
    rcases this with rfl | rfl | rfl | rfl | rfl <;> decide

/-! ## Exclusive allocations and the allocation permit of the CTAs (BUGS.md B119) -/

/-- An allocation instruction of a CTA, for the allocation permit of the Tensor Memory that the
CTAs of a program share (PTX ISA 9.5 §9.7.18.7.1): `tcgen05.alloc` and `tcgen05.dealloc`, each
with or without `.exclusive`, by the column count `n` that it names, all read as
`.cta_group::1`. -/
inductive PermitOp where
  /-- `tcgen05.alloc` of `n` columns, without `.exclusive`. -/
  | alloc (n : Nat)
  /-- `tcgen05.alloc.exclusive` of `n` columns. -/
  | allocExclusive (n : Nat)
  /-- `tcgen05.dealloc` of `n` columns, without `.exclusive`. -/
  | dealloc (n : Nat)
  /-- `tcgen05.dealloc.exclusive` of `n` columns. -/
  | deallocExclusive (n : Nat)
  deriving DecidableEq, Repr

/-- A program of the CTAs that share the Tensor Memory allocation permit: the agent `c` is the CTA
with index `c`, and its instructions are those of the one warp that performs its allocations and
deallocations under `.cta_group::1`, in program order; the parameter `par` is the most columns that
an exclusive allocation may take on the target (`ExclCols`, the reading R-TMEM-EXCL-TARGET). -/
abbrev PermitProg := AgentProg PermitOp Nat

/-- The state of a run of a `PermitProg`. -/
structure PermitState where
  /-- The instructions each CTA has left. -/
  code : Nat → List PermitOp
  /-- The column counts of the live allocations without `.exclusive` of each CTA. -/
  live : Nat → List Nat
  /-- The live exclusive allocation, if any: the CTA that holds it and its column count. -/
  owner : Option (Nat × Nat)

/-- The initial state of the program `P`: each CTA at the start of its instructions, and no live
allocation. -/
def permitInit (P : PermitProg) : PermitState where
  code := fun c => P.code.getD c []
  live := fun _ => []
  owner := none

/-- The CTA `c` holds the live exclusive allocation at `σ`. -/
def PermitState.Owns (σ : PermitState) (c : Nat) : Bool := σ.owner.any (·.1 == c)

/-- **tmem .nCols** with `.exclusive`, PTX ISA 9.5 §9.7.18.7.1: "If .exclusive is specified, nCols
must be a multiple of 32, in the range [32, 512] on target sm_100f, or the range [32, 576] on
target sm_107f." The column count `n` of a `tcgen05.alloc.exclusive` is not a multiple of 32 in
[32, `max`], where `max`, the most columns an exclusive allocation may take on the target, is the
program's parameter: the reading R-TMEM-EXCL-TARGET, which also prints the disagreement about
sm_107 between Table 58 and the support list of `.exclusive`. A power of 2 is not required: "An
exclusive allocation operation may allocate a number of columns that is not a power of 2." -/
@[clause Registry.ptx_tmem_excl_ncols Registry.r_tmem_excl_target]
def ExclCols (max n : Nat) : Prop := (n % 32 == 0 && decide (32 ≤ n) && decide (n ≤ max)) = false

/-- `ExclCols` is decidable: it is an equality of Booleans. -/
instance (max n : Nat) : Decidable (ExclCols max n) := instDecidableEqBool _ _

/-- **tmem .exclusiveNotSole**, PTX ISA 9.5 §9.7.18.7.1: "This must be the only live allocation,
until it is deallocated with a corresponding tcgen05.dealloc.exclusive operation." The CTA `c`
allocates, with or without `.exclusive`, while it holds the live exclusive allocation. In
`permitSched` only an allocation without `.exclusive` reaches it, through `OwnAlloc`: another
CTA's allocation, and an exclusive allocation of any CTA, block instead (`PermitBlocked`).
`@[stated_text]`, since it is a stated clause: `#lint_release` waives an equation lemma of it only
because the rules run on `NotSole` itself. -/
@[clause Registry.ptx_tmem_excl_sole, stated_text]
def NotSole (σ : PermitState) (c : Nat) : Prop := σ.Owns c = true

/-- `NotSole` is decidable: it is an equality of Booleans. -/
instance (σ : PermitState) (c : Nat) : Decidable (NotSole σ c) := instDecidableEqBool _ _

/-- **tmem .exclusiveNotSole** for a `tcgen05.alloc` without `.exclusive`: the CTA `c` holds the live exclusive allocation at `σ` (`NotSole`), and its allocation is
read as the undefined behavior of a second live allocation, not as blocking (the reading
R-TMEM-EXCL-OWNER; the text blocks only an exclusive allocation and other CTAs' allocations). -/
@[clause Registry.r_tmem_excl_owner]
def OwnAlloc (σ : PermitState) (c : Nat) : Prop := NotSole σ c

/-- `OwnAlloc` is decidable: it is an equality of Booleans. -/
instance (σ : PermitState) (c : Nat) : Decidable (OwnAlloc σ c) := instDecidableEqBool _ _

/-- **tmem .exclusiveMismatch**, PTX ISA 9.5 §9.7.18.7.1: "Memory must be deallocated with
.exclusive if and only if it is allocated with .exclusive." The CTA `c` runs `tcgen05.dealloc`
without `.exclusive` (`ex = false`) while it holds the live exclusive allocation, or
`tcgen05.dealloc.exclusive` (`ex = true`) while it holds none. -/
@[clause Registry.ptx_tmem_excl_dealloc]
def DeallocMismatch (σ : PermitState) (c : Nat) (ex : Bool) : Prop := (σ.Owns c != ex) = true

/-- `DeallocMismatch` is decidable: it is an equality of Booleans. -/
instance (σ : PermitState) (c : Nat) (ex : Bool) : Decidable (DeallocMismatch σ c ex) :=
  instDecidableEqBool _ _

/-- **tmem .exclusiveDeallocCols**, PTX ISA 9.5 §9.7.18.7.1: "The sole allocation must be
deallocated by a matching tcgen05.dealloc.exclusive with the same number of columns, at which
point the allocation permit becomes available again." A `tcgen05.dealloc.exclusive` of `n`
columns while the live exclusive allocation has another number of columns. -/
@[clause Registry.ptx_tmem_excl_match]
def DeallocCols (σ : PermitState) (n : Nat) : Prop := σ.owner.any (·.2 != n) = true

/-- `DeallocCols` is decidable: it is an equality of Booleans. -/
instance (σ : PermitState) (n : Nat) : Decidable (DeallocCols σ n) := instDecidableEqBool _ _

/-- PTX ISA 9.5 §9.7.18.7.1, PTX-9.7.18.7.1-EXCLUSIVE ("An exclusive allocation operation blocks
until there is no other live allocation.") and PTX-9.7.18.7.1-EXCL-OTHER ("Until the sole live
allocation is deallocated, no other CTA may allocate, whether exclusively or nonexclusively."),
the latter read as blocking until the permit is available again: the instruction `op` of the CTA
`c`, of the `n` CTAs of the program, blocks at `σ`. A `tcgen05.alloc` blocks while another CTA
holds the live exclusive allocation; a `tcgen05.alloc.exclusive` while any allocation is live:
while some CTA holds the exclusive allocation, `c` itself included, or a
CTA has a live allocation without `.exclusive`, its own included; a deallocation never blocks. A
`tcgen05.alloc` of `c` while `c` holds the exclusive allocation does not block: it faults
(`OwnAlloc`, R-TMEM-EXCL-OWNER). `@[resource_safety]`: its entries are stated release conditions of
a blocking instruction (rule R1); `@[stated_text]`, since it is a stated clause, for its equation
lemmas, which `sole_run` uses. -/
@[clause Registry.ptx_tmem_exclusive Registry.ptx_tmem_excl_other, resource_safety, stated_text]
def PermitBlocked (n : Nat) (σ : PermitState) (c : Nat) : PermitOp → Bool
  | .alloc _ => σ.owner.any (·.1 != c)
  | .allocExclusive _ =>
    σ.owner.isSome || (List.range n).any fun d => !(σ.live d).isEmpty
  | .dealloc _ => false
  | .deallocExclusive _ => false

/-- **tmem .notDeallocated**, PTX ISA 9.5 §9.7.18.7.1: "All of the Tensor Memory that was
allocated using tcgen05.alloc instruction in a kernel, must be explicitly deallocated using
tcgen05.dealloc before the kernel exits." One of the `n` CTAs has a live allocation, with or
without `.exclusive`, at `σ`. -/
@[clause Registry.ptx_tmem_dealloc_exit]
def Held (n : Nat) (σ : PermitState) : Prop :=
  (σ.owner.isSome || (List.range n).any fun c => !(σ.live c).isEmpty) = true

/-- `Held` is decidable: it is an equality of Booleans. -/
instance (n : Nat) (σ : PermitState) : Decidable (Held n σ) := instDecidableEqBool _ _

/-- The CTA `c` of `P` runs the instruction `op` at `σ`, which does not block there: the fault it
shows or the next state. `tcgen05.alloc` faults with `OwnAlloc` (`NotSole` read with
R-TMEM-EXCL-OWNER), else `BadCols` (`tmem .nCols`), and otherwise adds a live allocation of `c`;
`tcgen05.alloc.exclusive` with `NotSole`, else `ExclCols` at the parameter of `P` (`tmem .nCols`),
and otherwise makes `c` hold the exclusive allocation (`permitStep` never runs it while `NotSole`
holds, as `PermitBlocked` blocks it there); `tcgen05.dealloc` with `DeallocMismatch`, and otherwise
frees a live allocation of `c` of its column count, if `c` has one (a deallocation of no allocation
is not transcribed); `tcgen05.dealloc.exclusive` with `DeallocMismatch`, else `DeallocCols`, and
otherwise frees the exclusive allocation. `@[stratum U]`, for its equation lemmas, which `sole_run`
uses. -/
@[stratum U]
def permitExec (P : PermitProg) (σ : PermitState) (c : Nat) : PermitOp → Except Fault PermitState
  | .alloc n =>
    if OwnAlloc σ c then .error (.tmem .exclusiveNotSole)
    else if BadCols n then .error (.tmem .nCols)
    else .ok { σ with live := upd σ.live c (σ.live c ++ [n]) }
  | .allocExclusive n =>
    if NotSole σ c then .error (.tmem .exclusiveNotSole)
    else if ExclCols P.par n then .error (.tmem .nCols)
    else .ok { σ with owner := some (c, n) }
  | .dealloc n =>
    if DeallocMismatch σ c false then .error (.tmem .exclusiveMismatch)
    else .ok { σ with live := upd σ.live c ((σ.live c).erase n) }
  | .deallocExclusive n =>
    if DeallocMismatch σ c true then .error (.tmem .exclusiveMismatch)
    else if DeallocCols σ n then .error (.tmem .exclusiveDeallocCols)
    else .ok { σ with owner := none }

/-- One step of the CTA `c` of `P` at `σ`: `none` when `c` has no instruction left or its next
instruction blocks (`PermitBlocked`; the step is skipped); otherwise that instruction runs
(`permitExec`). `@[stratum U]`, for its equation lemmas, which `sole_run` uses. -/
@[stratum U]
def permitStep (P : PermitProg) (σ : PermitState) (c : Nat) :
    Option (Except Fault PermitState) :=
  match σ.code c with
  | [] => none
  | op :: rest =>
    if PermitBlocked P.code.length σ c op then none
    else some (permitExec P { σ with code := upd σ.code c rest } c op)

/-- The fault at the end of a run at `σ`: `tmem .notDeallocated` when the kernel exits (every CTA
of `P` has run all its instructions; one blocked at an allocation has not) and `Held` holds; else
`none`. -/
def permitExit (P : PermitProg) (σ : PermitState) : Option Fault :=
  if ((List.range P.code.length).all fun c => (σ.code c).isEmpty) = true ∧
      Held P.code.length σ then some (.tmem .notDeallocated)
  else none

/-- The schedule machine of the programs of the CTAs that share the allocation permit (`Sched` of
GPUCore/Fault.lean): the initial state `permitInit`, the step `permitStep`, and the check
`permitExit` at the end of a schedule. A program's `AgentProg.Triggers` and `AgentProg.FaultFree`
are those of this machine. -/
instance permitSched : Sched PermitOp Nat PermitState where
  start := permitInit
  next := permitStep
  halt := permitExit

/-- The run of the schedule `s` from `σ` in the program `P`: the state it ends in, or `none` when a
step faults. `@[stratum U]`, for its equation lemmas, which `sole_run` uses. -/
@[stratum U]
def permitRun (P : PermitProg) : PermitState → List Nat → Option PermitState
  | σ, [] => some σ
  | σ, c :: s =>
    match permitStep P σ c with
    | none => permitRun P σ s
    | some (.error _) => none
    | some (.ok σ') => permitRun P σ' s

/-- At `σ`, of the `n` CTAs, the exclusive allocation is the only live allocation when there is
one: "No other allocation may exist at the same time as an exclusive allocation." (PTX ISA 9.5
§9.7.18.7.1). When a CTA holds it, no CTA below `n` has a live allocation without `.exclusive`. -/
def Sole (n : Nat) (σ : PermitState) : Prop := σ.owner.isSome = true → ∀ d < n, σ.live d = []

/-- A step that shows no fault keeps `Sole`: the exclusive allocation is made only when no
allocation is live (`PermitBlocked`), and no other is made while it is live (`PermitBlocked` for
another CTA, `OwnAlloc` for its own). -/
private theorem sole_exec {P : PermitProg} {σ σ' : PermitState} {c : Nat} {op : PermitOp}
    (hs : Sole P.code.length σ) (hb : PermitBlocked P.code.length σ c op = false)
    (h : permitExec P σ c op = .ok σ') : Sole P.code.length σ' := by
  cases op with
  | alloc m =>
    simp only [permitExec] at h
    split at h
    · cases h
    · rename_i hn
      split at h
      · cases h
      · cases h
        intro ho
        simp only [PermitBlocked] at hb
        replace hn : ¬ σ.Owns c = true := hn
        simp only [PermitState.Owns] at hn
        cases hw : σ.owner with
        | none => rw [hw] at ho; cases ho
        | some p =>
          rw [hw] at hb hn
          simp only [Option.any_some, bne_eq_false_iff_eq] at hb
          simp only [Option.any_some, hb, beq_self_eq_true, not_true_eq_false] at hn
  | allocExclusive m =>
    simp only [permitExec] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        intro _ d hd
        simp only [PermitBlocked, Bool.or_eq_false_iff, List.any_eq_false, List.mem_range,
          Bool.not_eq_true'] at hb
        simpa [List.isEmpty_iff] using hb.2 d hd
  | dealloc m =>
    simp only [permitExec] at h
    split at h
    · cases h
    · cases h
      intro ho d hd
      simp only [upd]
      split
      · rename_i hdc
        subst hdc
        rw [hs ho d hd]
        rfl
      · exact hs ho d hd
  | deallocExclusive m =>
    simp only [permitExec] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        intro ho
        cases ho

/-- `Sole` holds after every step of `P` that shows no fault, when it holds before. -/
private theorem sole_step {P : PermitProg} {σ σ' : PermitState} {c : Nat}
    (hs : Sole P.code.length σ) (h : permitStep P σ c = some (.ok σ')) :
    Sole P.code.length σ' := by
  unfold permitStep at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i hb
      cases h' : permitExec P _ c _ with
      | error f => rw [h'] at h; cases h
      | ok σ₁ =>
        rw [h'] at h
        cases h
        refine sole_exec ?_ ?_ h'
        · exact hs
        · exact Bool.of_not_eq_true hb

/-- **The exclusive allocation is the only live allocation** (PTX ISA 9.5 §9.7.18.7.1, "No other
allocation may exist at the same time as an exclusive allocation."), for every program `P`, state
`σ` and schedule `s`: when `Sole` holds at `σ` and the run of `s` from `σ` gives the state `σ'`
with no fault, `Sole` holds at `σ'`. It holds by the blocking of `PermitBlocked` and the fault
`OwnAlloc`, not by a check of `Sole` itself. `@[stratum U]`. -/
@[stratum U]
theorem sole_run {P : PermitProg} {σ σ' : PermitState} {s : List Nat}
    (hs : Sole P.code.length σ) (h : permitRun P σ s = some σ') : Sole P.code.length σ' := by
  induction s generalizing σ with
  | nil => cases h; exact hs
  | cons c s ih =>
    unfold permitRun at h
    split at h
    · exact ih hs h
    · cases h
    · rename_i σ₁ h₁
      exact ih (sole_step hs h₁) h

/-- `sole_run` from the initial state, for every program `P` and schedule `s`: when the run of `s`
from `permitInit P` gives the state `σ'` with no fault, the exclusive allocation is the only live
allocation at `σ'`. `@[stratum U]`. -/
@[stratum U]
theorem sole_reach {P : PermitProg} {σ' : PermitState} {s : List Nat}
    (h : permitRun P (permitInit P) s = some σ') : Sole P.code.length σ' :=
  sole_run (fun ho => by cases ho) h

/-! ## Which programs trigger the faults `tmem` and `regs` of `allocSched` (BUGS.md B119)

The proofs of this section unfold `allocExec`, `allocBar`, `allocStep` and `exitFault` by the
`rfl` lemmas below, by `change` and by `unfold`, not by `simp`, so that no equation lemma of a
definition that reaches a clause is generated (`#lint_release` would find it unclassified); the
faults of a barrier instruction are those of `PTXBar.barExec_error`. -/

/-- A barrier instruction of a warp, run as `allocBar` runs it, shows only the faults of
`PTXBar.barExec` (`PTXBar.barExec_error`). -/
private theorem allocBar_error {P : AllocProg} {σ : AllocState} {a : Nat} {o : PTXBar.BarOp}
    {f : Fault} (h : allocBar P σ a o = .error f) : (∃ m, f = .barMisuse m) ∨ f = .mbarLag := by
  unfold allocBar at h
  dsimp only at h
  split at h
  · rename_i f' hx
    cases h
    exact PTXBar.barExec_error hx
  · split at h <;> cases h

/-- A barrier instruction of a warp that runs with no fault, as `allocBar` runs it, leaves the
instructions left, the live allocations, the last column count, the permit and the `setmaxnreg`
instructions run as they were. -/
private theorem allocBar_ok {P : AllocProg} {σ σ' : AllocState} {a : Nat} {o : PTXBar.BarOp}
    (h : allocBar P σ a o = .ok σ') : σ'.code = σ.code ∧ σ'.live = σ.live ∧
      σ'.lastCols = σ.lastCols ∧ σ'.relinquished = σ.relinquished ∧ σ'.regs = σ.regs := by
  unfold allocBar at h
  dsimp only at h
  split at h
  · cases h
  · split at h <;> (cases h; exact ⟨rfl, rfl, rfl, rfl, rfl⟩)

/-- `allocExec` at a barrier instruction, by definition. -/
private theorem allocExec_bar (P : AllocProg) (σ : AllocState) (a : Nat) (o : PTXBar.BarOp) :
    allocExec P σ a (.bar o) = allocBar P σ a o := rfl

/-- `allocExec` at `tcgen05.alloc`, by definition. -/
private theorem allocExec_alloc (P : AllocProg) (σ : AllocState) (a n : Nat) :
    allocExec P σ a (.alloc n) =
      if CtaGroupMix P then .error (.tmem .ctaGroupMix)
      else if AfterRelinquish σ then .error (.tmem .allocAfterRelinquish)
      else if BadCols n then .error (.tmem .nCols)
      else if ColsGrow σ n then .error (.tmem .colsGrow)
      else .ok { σ with live := σ.live + 1, lastCols := some n } := rfl

/-- `allocExec` at `tcgen05.dealloc`, by definition. -/
private theorem allocExec_dealloc (P : AllocProg) (σ : AllocState) (a : Nat) :
    allocExec P σ a .dealloc =
      if CtaGroupMix P then .error (.tmem .ctaGroupMix) else .ok { σ with live := σ.live - 1 } :=
  rfl

/-- `allocExec` at `tcgen05.relinquish_alloc_permit`, by definition. -/
private theorem allocExec_relinquish (P : AllocProg) (σ : AllocState) (a : Nat) :
    allocExec P σ a .relinquish =
      if CtaGroupMix P then .error (.tmem .ctaGroupMix)
      else .ok { σ with relinquished := true } := rfl

/-- `allocExec` at `setmaxnreg`, by definition. -/
private theorem allocExec_setmaxnreg (P : AllocProg) (σ : AllocState) (a : Nat) (inc : Bool)
    (r : Nat) : allocExec P σ a (.setmaxnreg inc r) =
      if RegMismatch P.code.length σ a (inc, r) then .error (.regs .partialWarpgroup)
      else if RegUnsynced σ a then .error (.regs .unsynchronized)
      else .ok { σ with regs := upd σ.regs a (σ.regs a ++ [(inc, r)]) } := rfl

/-- `allocExec` at another `tcgen05` instruction, by definition. -/
private theorem allocExec_tcgen05 (P : AllocProg) (σ : AllocState) (a : Nat) (two : Bool) :
    allocExec P σ a (.tcgen05 two) =
      if CtaGroupMix P then .error (.tmem .ctaGroupMix) else .ok σ := rfl

/-- An instruction `op` of the warp `a` that runs with no fault, from `τ` to `σ'`: it leaves the
instructions left as they were; the permit is relinquished at `σ'` only if it is at `τ` or `op` is
`tcgen05.relinquish_alloc_permit`; the last column count at `σ'` is the one at `τ` or that of `op`,
a `tcgen05.alloc`; a live allocation at `σ'` needs one at `τ` or `op` a `tcgen05.alloc`; and a warp
has run a `setmaxnreg` at `σ'` only if it has at `τ` or it is `a` and `op` is a `setmaxnreg`. -/
private theorem allocExec_ok {P : AllocProg} {τ σ' : AllocState} {a : Nat} {op : AllocOp}
    (h : allocExec P τ a op = .ok σ') :
    σ'.code = τ.code ∧ (σ'.relinquished = true → τ.relinquished = true ∨ op = .relinquish) ∧
    (∀ m, σ'.lastCols = some m → τ.lastCols = some m ∨ op = .alloc m) ∧
    (0 < σ'.live → 0 < τ.live ∨ ∃ n, op = .alloc n) ∧
    (∀ v, σ'.regs v ≠ [] → τ.regs v ≠ [] ∨ ∃ inc r, op = .setmaxnreg inc r ∧ v = a) := by
  cases op with
  | bar o =>
    rw [allocExec_bar] at h
    obtain ⟨h1, h2, h3, h4, h5⟩ := allocBar_ok h
    refine ⟨h1, fun e => .inl ?_, fun m e => .inl ?_, fun e => .inl ?_, fun v e => .inl ?_⟩
    · rw [← h4]
      exact e
    · rw [← h3]
      exact e
    · rw [← h2]
      exact e
    · rw [← h5]
      exact e
  | alloc n =>
    rw [allocExec_alloc] at h
    split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · cases h
        · split at h
          · cases h
          · cases h
            exact ⟨rfl, fun e => .inl e, fun m e => .inr (by cases e; rfl),
              fun _ => .inr ⟨n, rfl⟩, fun _ e => .inl e⟩
  | dealloc =>
    rw [allocExec_dealloc] at h
    split at h
    · cases h
    · cases h
      refine ⟨rfl, fun e => .inl e, fun _ e => .inl e, fun e => .inl ?_, fun _ e => .inl e⟩
      have e' : 0 < τ.live - 1 := e
      omega
  | relinquish =>
    rw [allocExec_relinquish] at h
    split at h
    · cases h
    · cases h
      exact ⟨rfl, fun _ => .inr rfl, fun _ e => .inl e, fun e => .inl e, fun _ e => .inl e⟩
  | setmaxnreg inc r =>
    rw [allocExec_setmaxnreg] at h
    split at h
    · cases h
    · split at h
      · cases h
      · cases h
        refine ⟨rfl, fun e => .inl e, fun _ e => .inl e, fun e => .inl e, fun v e => ?_⟩
        by_cases hv : v = a
        · exact .inr ⟨inc, r, rfl, hv⟩
        · have e' : upd τ.regs a (τ.regs a ++ [(inc, r)]) v ≠ [] := e
          exact .inl (by simpa [upd, hv] using e')
  | tcgen05 two =>
    rw [allocExec_tcgen05] at h
    split at h
    · cases h
    · cases h
      exact ⟨rfl, fun e => .inl e, fun _ e => .inl e, fun e => .inl e, fun _ e => .inl e⟩

/-- An instruction `op` of the warp `a` at `τ` that faults with `f`: `tmem .ctaGroupMix` only when
`CtaGroupMix P` holds; `tmem .nCols` only at a `tcgen05.alloc` of a count that `BadCols` refuses;
`tmem .allocAfterRelinquish` only at a `tcgen05.alloc` when the permit is relinquished at `τ`;
`tmem .colsGrow` only at a `tcgen05.alloc` of more columns than the last allocation at `τ`; never
`tmem .notDeallocated`; and `regs .partialWarpgroup` only at a `setmaxnreg` where `RegMismatch`
holds. -/
private theorem allocExec_error {P : AllocProg} {τ : AllocState} {a : Nat} {op : AllocOp}
    {f : Fault} (h : allocExec P τ a op = .error f) :
    (f = .tmem .ctaGroupMix → CtaGroupMix P) ∧
    (f = .tmem .nCols → ∃ n, op = .alloc n ∧ BadCols n) ∧
    (f = .tmem .allocAfterRelinquish → (∃ n, op = .alloc n) ∧ τ.relinquished = true) ∧
    (f = .tmem .colsGrow → ∃ n m, op = .alloc n ∧ τ.lastCols = some m ∧ m < n) ∧
    f ≠ .tmem .notDeallocated ∧
    (f = .regs .partialWarpgroup →
      ∃ inc r, op = .setmaxnreg inc r ∧ RegMismatch P.code.length τ a (inc, r)) := by
  cases op with
  | bar o =>
    rw [allocExec_bar] at h
    rcases allocBar_error h with ⟨m, rfl⟩ | rfl
    · exact ⟨nofun, nofun, nofun, nofun, nofun, nofun⟩
    · exact ⟨nofun, nofun, nofun, nofun, nofun, nofun⟩
  | alloc n =>
    rw [allocExec_alloc] at h
    split at h
    · rename_i hm
      cases h
      exact ⟨fun _ => hm, nofun, nofun, nofun, nofun, nofun⟩
    · split at h
      · rename_i hr
        cases h
        exact ⟨nofun, nofun, fun _ => ⟨⟨n, rfl⟩, hr⟩, nofun, nofun, nofun⟩
      · split at h
        · rename_i hb
          cases h
          exact ⟨nofun, fun _ => ⟨n, rfl, hb⟩, nofun, nofun, nofun, nofun⟩
        · split at h
          · rename_i hg
            cases h
            refine ⟨nofun, nofun, nofun, fun _ => ?_, nofun, nofun⟩
            have hg' : τ.lastCols.any (· < n) = true := hg
            cases hl : τ.lastCols with
            | none =>
              rw [hl] at hg'
              cases hg'
            | some m =>
              rw [hl] at hg'
              exact ⟨n, m, rfl, rfl, of_decide_eq_true hg'⟩
          · cases h
  | dealloc =>
    rw [allocExec_dealloc] at h
    split at h
    · rename_i hm
      cases h
      exact ⟨fun _ => hm, nofun, nofun, nofun, nofun, nofun⟩
    · cases h
  | relinquish =>
    rw [allocExec_relinquish] at h
    split at h
    · rename_i hm
      cases h
      exact ⟨fun _ => hm, nofun, nofun, nofun, nofun, nofun⟩
    · cases h
  | setmaxnreg inc r =>
    rw [allocExec_setmaxnreg] at h
    split at h
    · rename_i hm
      cases h
      exact ⟨nofun, nofun, nofun, nofun, nofun, fun _ => ⟨inc, r, rfl, hm⟩⟩
    · split at h
      · cases h
        exact ⟨nofun, nofun, nofun, nofun, nofun, nofun⟩
      · cases h
  | tcgen05 two =>
    rw [allocExec_tcgen05] at h
    split at h
    · rename_i hm
      cases h
      exact ⟨fun _ => hm, nofun, nofun, nofun, nofun, nofun⟩
    · cases h

/-- A step of the warp `a` of `P` at `σ` that runs: `a`'s instructions left are `op :: rest`, and
`op` runs (`allocExec`) after they become `rest`. -/
private theorem allocStep_some {P : AllocProg} {σ : AllocState} {a : Nat}
    {r : Except Fault AllocState} (h : Sched.next P σ a = some r) :
    ∃ op rest, σ.code a = op :: rest ∧
      allocExec P { σ with code := upd σ.code a rest } a op = r := by
  change allocStep P σ a = _ at h
  unfold allocStep at h
  split at h
  · cases h
  · rename_i op rest hc
    split at h
    · cases h
    · exact ⟨op, rest, hc, Option.some.inj h⟩

/-- The step of a warp `a` that is not blocked and whose instructions left are `op :: rest`: `op`
runs (`allocExec`) after `a`'s instructions left become `rest`. -/
private theorem allocStep_cons {P : AllocProg} {σ : AllocState} {a : Nat} {op : AllocOp}
    {rest : List AllocOp} (hσ : σ.code a = op :: rest) (hb : σ.bar.blocked a = false) :
    Sched.next P σ a = some (allocExec P { σ with code := upd σ.code a rest } a op) := by
  change allocStep P σ a = _
  unfold allocStep
  rw [hσ]
  simp only [hb, Bool.false_eq_true, ↓reduceIte]

/-- The check at the end of a run at `σ` that gives `f`: `tmem .ctaGroupMix` only when
`CtaGroupMix P` holds, `tmem .notDeallocated` only when `Live σ` does, `regs .partialWarpgroup`
only when `RegPartial` does, and never `tmem .nCols`, `tmem .allocAfterRelinquish` or `tmem
.colsGrow`. -/
private theorem exitFault_some {P : AllocProg} {σ : AllocState} {f : Fault}
    (h : Sched.halt P σ = some f) :
    (f = .tmem .ctaGroupMix → CtaGroupMix P) ∧ (f = .tmem .notDeallocated → Live σ) ∧
    (f = .regs .partialWarpgroup → RegPartial P.code.length σ) ∧ f ≠ .tmem .nCols ∧
    f ≠ .tmem .allocAfterRelinquish ∧ f ≠ .tmem .colsGrow := by
  change exitFault P σ = some f at h
  unfold exitFault at h
  split at h
  · rename_i hx
    cases h
    exact ⟨nofun, fun _ => hx.2, nofun, nofun, nofun, nofun⟩
  · split at h
    · rename_i hp
      cases h
      exact ⟨nofun, nofun, fun _ => hp, nofun, nofun, nofun⟩
    · split at h
      · rename_i hm
        cases h
        exact ⟨fun _ => hm, nofun, nofun, nofun, nofun, nofun⟩
      · cases h

/-- A warp with an instruction of `P` is a warp of `P`. -/
private theorem lt_of_mem_code {P : AllocProg} {a : Nat} {op : AllocOp}
    (h : op ∈ P.code.getD a []) : a < P.code.length := by
  refine Nat.lt_of_not_le fun hle => ?_
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none hle] at h
  cases h

/-- What every state `σ` of a run of `P` keeps of `P`: each warp's instructions left are
instructions of that warp in `P`; the permit is relinquished only if some warp of `P` has a
`tcgen05.relinquish_alloc_permit`; the last column count is that of a `tcgen05.alloc` of `P`; a
live allocation needs a `tcgen05.alloc` in `P`; and a warp has run a `setmaxnreg` only if it has
one in `P`. -/
private structure AllocInv (P : AllocProg) (σ : AllocState) : Prop where
  /-- Each warp's instructions left are among its instructions in `P`. -/
  code : ∀ a op, op ∈ σ.code a → op ∈ P.code.getD a []
  /-- The permit is relinquished only if some warp of `P` relinquishes it. -/
  relinquished : σ.relinquished = true → ∃ a, AllocOp.relinquish ∈ P.code.getD a []
  /-- The last column count is that of an allocation of `P`. -/
  lastCols : ∀ m, σ.lastCols = some m → ∃ a, AllocOp.alloc m ∈ P.code.getD a []
  /-- A live allocation needs an allocation in `P`. -/
  live : 0 < σ.live → ∃ a n, AllocOp.alloc n ∈ P.code.getD a []
  /-- A warp has run a `setmaxnreg` only if it has one in `P`. -/
  regs : ∀ v, σ.regs v ≠ [] → ∃ inc r, AllocOp.setmaxnreg inc r ∈ P.code.getD v []

/-- `AllocInv` holds at the initial state. -/
private theorem inv_init (P : AllocProg) : AllocInv P (allocInit P) :=
  ⟨fun _ _ hm => hm, nofun, nofun, fun h => absurd h (Nat.lt_irrefl 0),
    fun _ h => absurd rfl h⟩

/-- `AllocInv` is kept by every step that runs with no fault. -/
private theorem inv_step {P : AllocProg} {σ σ' : AllocState} {a : Nat} (hI : AllocInv P σ)
    (e : Sched.next P σ a = some (.ok σ')) : AllocInv P σ' := by
  obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
  have hop : op ∈ P.code.getD a [] := hI.code a op (by rw [hσ]; exact List.mem_cons_self ..)
  obtain ⟨h1, h2, h3, h4, h5⟩ := allocExec_ok hx
  refine ⟨fun b op' hm => ?_, fun hr => ?_, fun m hm => ?_, fun hl => ?_, fun v hv => ?_⟩
  · rw [h1] at hm
    by_cases hb : b = a
    · rw [hb] at hm ⊢
      simp [upd] at hm
      exact hI.code a op' (by rw [hσ]; exact List.mem_cons_of_mem _ hm)
    · simp [upd, hb] at hm
      exact hI.code b op' hm
  · rcases h2 hr with e | rfl
    · exact hI.relinquished e
    · exact ⟨a, hop⟩
  · rcases h3 m hm with e | rfl
    · exact hI.lastCols m e
    · exact ⟨a, hop⟩
  · rcases h4 hl with e | ⟨n, rfl⟩
    · exact hI.live e
    · exact ⟨a, n, hop⟩
  · rcases h5 v hv with e | ⟨inc, r, rfl, rfl⟩
    · exact hI.regs v e
    · exact ⟨inc, r, hop⟩

/-- **`tmem .ctaGroupMix` needs two `.cta_group` values**, for every program `P` of the warps of a
warpgroup: when `P` triggers `tmem .ctaGroupMix`, `CtaGroupMix P` holds. -/
@[stratum U]
theorem ctaGroupMix_of_triggers {P : AllocProg} (h : P.Triggers (.tmem .ctaGroupMix)) :
    CtaGroupMix P := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (fun _ : AllocState => True) trivial ?_
      (fun _ _ _ _ _ => trivial) ?_ h
  · intro σ a _ e
    obtain ⟨op, rest, -, hx⟩ := allocStep_some e
    exact hn ((allocExec_error hx).1 rfl)
  · intro σ _ e
    exact hn ((exitFault_some e).1 rfl)

/-- A warp `a` of `P` whose instructions are `op :: rest`, where `op` faults with `f` at the
initial state once `a`'s instructions left are `rest`, makes `P` trigger `f`, in the schedule that
runs `a` alone. -/
private theorem triggers_of_first {P : AllocProg} {a : Nat} {op : AllocOp} {rest : List AllocOp}
    {f : Fault} (ha : a < P.code.length) (hcode : P.code.getD a [] = op :: rest)
    (hf : allocExec P { allocInit P with code := upd (allocInit P).code a rest } a op = .error f) :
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
  · show P.run (allocInit P) (List.replicate P.size a) = some f
    rw [hk, List.replicate_succ, AgentProg.run, allocStep_cons (σ := allocInit P) hcode rfl, hf]

/-- **The programs that trigger `tmem .ctaGroupMix`**, for every program `P` of the warps of a
warpgroup where the first instruction `op` of some warp `a` is a `tcgen05` instruction:
`P` triggers `tmem .ctaGroupMix` exactly when `CtaGroupMix P` holds, two `tcgen05` instructions of
`P` specifying different `.cta_group` values. When `CtaGroupMix` holds, `op` faults as it runs
first. -/
@[stratum U]
theorem triggers_iff_ctaGroupMix {P : AllocProg} {a : Nat} {op : AllocOp} {rest : List AllocOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = op :: rest) (hop : op.ctaGroup ≠ none) :
    P.Triggers (.tmem .ctaGroupMix) ↔ CtaGroupMix P := by
  refine ⟨ctaGroupMix_of_triggers, fun hm => triggers_of_first ha hcode ?_⟩
  cases op with
  | bar o => exact absurd rfl hop
  | setmaxnreg inc r => exact absurd rfl hop
  | alloc n =>
    rw [allocExec_alloc]
    simp only [hm, ↓reduceIte]
  | dealloc =>
    rw [allocExec_dealloc]
    simp only [hm, ↓reduceIte]
  | relinquish =>
    rw [allocExec_relinquish]
    simp only [hm, ↓reduceIte]
  | tcgen05 two =>
    rw [allocExec_tcgen05]
    simp only [hm, ↓reduceIte]

/-- **`tmem .nCols` needs a refused column count**, for every program `P` of the warps of a
warpgroup: when `P` triggers `tmem .nCols`, some warp `a` of `P` has a `tcgen05.alloc`
of `n` columns among its instructions, where `BadCols n` holds (`n` is none of 32, 64, 128, 256
and 512). -/
@[stratum U]
theorem nCols_of_triggers {P : AllocProg} (h : P.Triggers (.tmem .nCols)) :
    ∃ a n, AllocOp.alloc n ∈ P.code.getD a [] ∧ BadCols n := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AllocInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e) ?_ h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
    obtain ⟨n, rfl, hb⟩ := (allocExec_error hx).2.1 rfl
    exact hn ⟨a, n, hI.code a _ (by rw [hσ]; exact List.mem_cons_self ..), hb⟩
  · intro σ _ e
    exact (exitFault_some e).2.2.2.1 rfl

/-- **`tmem .nCols` from a first allocation**, for every program `P` of the warps of a warpgroup: when the first instruction of a warp `a` of `P` is a `tcgen05.alloc` of `n` columns,
where `BadCols n` holds, and `CtaGroupMix P` does not, `P` triggers `tmem .nCols`, in the schedule
that runs `a` alone. -/
@[stratum U]
theorem triggers_nCols_of_first {P : AllocProg} {a n : Nat} {rest : List AllocOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = .alloc n :: rest) (hb : BadCols n)
    (hm : ¬ CtaGroupMix P) : P.Triggers (.tmem .nCols) := by
  refine triggers_of_first ha hcode ?_
  rw [allocExec_alloc]
  split
  · contradiction
  · split
    · rename_i hr
      exact absurd hr Bool.false_ne_true
    · rfl

/-- **`tmem .allocAfterRelinquish` needs a relinquish and an allocation**, for every program `P` of
the warps of a warpgroup: when `P` triggers `tmem .allocAfterRelinquish`, some warp `a`
of `P` has a `tcgen05.relinquish_alloc_permit` and some warp `a'` a `tcgen05.alloc` among its
instructions. -/
@[stratum U]
theorem allocAfterRelinquish_of_triggers {P : AllocProg}
    (h : P.Triggers (.tmem .allocAfterRelinquish)) :
    ∃ a a' n, AllocOp.relinquish ∈ P.code.getD a [] ∧ AllocOp.alloc n ∈ P.code.getD a' [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AllocInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e) ?_ h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
    obtain ⟨⟨n, rfl⟩, hr⟩ := (allocExec_error hx).2.2.1 rfl
    obtain ⟨a₀, h₀⟩ := hI.relinquished hr
    exact hn ⟨a₀, a, n, h₀, hI.code a _ (by rw [hσ]; exact List.mem_cons_self ..)⟩
  · intro σ _ e
    exact (exitFault_some e).2.2.2.2.1 rfl

/-- **`tmem .colsGrow` needs two allocations of growing column counts**, for every program `P` of
the warps of a warpgroup: when `P` triggers `tmem .colsGrow`, some warps `a` and `a'`
of `P` have a `tcgen05.alloc` of `m` columns and one of `n` columns among their instructions, with
`m < n`. -/
@[stratum U]
theorem colsGrow_of_triggers {P : AllocProg} (h : P.Triggers (.tmem .colsGrow)) :
    ∃ a a' m n, AllocOp.alloc m ∈ P.code.getD a [] ∧ AllocOp.alloc n ∈ P.code.getD a' [] ∧
      m < n := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AllocInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e) ?_ h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
    obtain ⟨n, m, rfl, hl, hmn⟩ := (allocExec_error hx).2.2.2.1 rfl
    obtain ⟨a₀, h₀⟩ := hI.lastCols m hl
    exact hn ⟨a₀, a, m, n, h₀, hI.code a _ (by rw [hσ]; exact List.mem_cons_self ..), hmn⟩
  · intro σ _ e
    exact (exitFault_some e).2.2.2.2.2 rfl

/-- A step of the warp `a` at `σ` that `Sched.next` takes with no fault to `σ'`: the run of
`a :: s` from `σ` is the run of `s` from `σ'`. -/
private theorem run_ok {P : AllocProg} {σ σ' : AllocState} {a : Nat} (s : List Nat)
    (h : Sched.next P σ a = some (.ok σ')) : P.run σ (a :: s) = P.run σ' s := by
  rw [AgentProg.run, h]

/-- A warp `a` of `P` whose instructions start with `op :: op' :: rest`, whose first instruction
`op` runs from the initial state with no fault to `σ`, where `a` is not blocked and has `op' ::
rest` left, and whose second instruction `op'` then shows the fault `f`: `P` triggers `f`, in the
schedule that runs `a` alone. -/
private theorem triggers_of_second {P : AllocProg} {a : Nat} {op op' : AllocOp}
    {rest : List AllocOp} {f : Fault} (σ : AllocState) (ha : a < P.code.length)
    (hcode : P.code.getD a [] = op :: op' :: rest)
    (h1 : allocExec P { allocInit P with code := upd (allocInit P).code a (op' :: rest) } a op =
      .ok σ)
    (hc : σ.code a = op' :: rest) (hb : σ.bar.blocked a = false)
    (hf : allocExec P { σ with code := upd σ.code a rest } a op' = .error f) :
    P.Triggers f := by
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha]
    exact List.getElem_mem ha
  have hl := AgentProg.length_le_size hmem
  rw [hcode] at hl
  simp only [List.length_cons] at hl
  obtain ⟨k, hk⟩ : ∃ k, P.size = k + 1 + 1 := ⟨P.size - 2, by omega⟩
  have e1 : Sched.next P (allocInit P) a = some (.ok σ) := by
    rw [allocStep_cons (σ := allocInit P) hcode rfl, h1]
  refine ⟨List.replicate P.size a, mem_schedules.mpr ⟨List.length_replicate, fun b hb => ?_⟩, ?_⟩
  · rw [List.eq_of_mem_replicate hb]
    exact ha
  · show P.run (allocInit P) (List.replicate P.size a) = some f
    rw [hk, List.replicate_succ, List.replicate_succ, run_ok _ e1, AgentProg.run,
      allocStep_cons hc hb, hf]

/-- **`tmem .allocAfterRelinquish` from a relinquish and then an allocation**, for every program
`P` of the warps of a warpgroup (BUGS.md B119): when the instructions of a warp `a` of
`P` start with `tcgen05.relinquish_alloc_permit` and then a `tcgen05.alloc` of `n` columns, and
`CtaGroupMix P` does not hold, `P` triggers `tmem .allocAfterRelinquish`, in the schedule that runs
`a` alone. A sufficient condition, not the converse of `allocAfterRelinquish_of_triggers`. -/
@[stratum U]
theorem allocAfterRelinquish_of_code {P : AllocProg} {a n : Nat} {rest : List AllocOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = .relinquish :: .alloc n :: rest)
    (hm : ¬ CtaGroupMix P) : P.Triggers (.tmem .allocAfterRelinquish) := by
  refine triggers_of_second
    { { allocInit P with code := upd (allocInit P).code a (.alloc n :: rest) } with
      relinquished := true } ha hcode ?_ (by simp [upd]) rfl ?_
  · rw [allocExec_relinquish]
    split
    · contradiction
    · rfl
  · rw [allocExec_alloc]
    split
    · contradiction
    · split
      · rfl
      · rename_i hr
        exact (hr rfl).elim

/-- **`tmem .colsGrow` from two allocations of growing counts**, for every program `P` of the warps
of a warpgroup (BUGS.md B119): when the instructions of a warp `a` of `P` start with a
`tcgen05.alloc` of `m` columns and then one of `n` columns, where `m < n` and `BadCols` refuses
neither count, and `CtaGroupMix P` does not hold, `P` triggers `tmem .colsGrow`, in the schedule
that runs `a` alone. A sufficient condition, not the converse of `colsGrow_of_triggers`. -/
@[stratum U]
theorem colsGrow_of_code {P : AllocProg} {a m n : Nat} {rest : List AllocOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = .alloc m :: .alloc n :: rest)
    (hbm : ¬ BadCols m) (hbn : ¬ BadCols n) (hlt : m < n) (hm : ¬ CtaGroupMix P) :
    P.Triggers (.tmem .colsGrow) := by
  refine triggers_of_second
    { { allocInit P with code := upd (allocInit P).code a (.alloc n :: rest) } with
      live := 1, lastCols := some m } ha hcode ?_ (by simp [upd]) rfl ?_
  · -- `split` also drops the `BadCols m` check, by `hbm`.
    rw [allocExec_alloc]
    split
    · contradiction
    · split
      · rename_i hr
        exact absurd hr Bool.false_ne_true
      · split
        · rename_i hg
          exact absurd hg Bool.false_ne_true
        · rfl
  · -- `split` also drops the `BadCols n` check, by `hbn`.
    rw [allocExec_alloc]
    split
    · contradiction
    · split
      · rename_i hr
        exact absurd hr Bool.false_ne_true
      · split
        · rfl
        · rename_i hg
          exact absurd (decide_eq_true hlt) hg

/-- **`tmem .notDeallocated` needs an allocation**, for every program `P` of the warps of a
warpgroup: when `P` triggers `tmem .notDeallocated`, some warp `a` of `P` has a
`tcgen05.alloc` among its instructions. -/
@[stratum U]
theorem notDeallocated_of_triggers {P : AllocProg} (h : P.Triggers (.tmem .notDeallocated)) :
    ∃ a n, AllocOp.alloc n ∈ P.code.getD a [] := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AllocInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e) ?_ h
  · intro σ a _ e
    obtain ⟨op, rest, -, hx⟩ := allocStep_some e
    exact (allocExec_error hx).2.2.2.2.1 rfl
  · intro σ hI e
    exact hn (hI.live ((exitFault_some e).2.1 rfl))

/-- **`regs .partialWarpgroup` needs a `setmaxnreg` and another warp**, for every program `P` of
the warps of a warpgroup: when `P` triggers `regs .partialWarpgroup`, some warp `a` of
`P` has a `setmaxnreg` among its instructions, and `P` has a warp `v` other than `a`. -/
@[stratum U]
theorem partialWarpgroup_of_triggers {P : AllocProg} (h : P.Triggers (.regs .partialWarpgroup)) :
    ∃ a v inc r, AllocOp.setmaxnreg inc r ∈ P.code.getD a [] ∧ v ≠ a ∧ v < P.code.length := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (AllocInv P) (inv_init P) ?_ (fun _ _ _ hI e => inv_step hI e) ?_ h
  · intro σ a hI e
    obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
    obtain ⟨inc, r, rfl, hm⟩ := (allocExec_error hx).2.2.2.2.2 rfl
    have ha : a < P.code.length :=
      lt_of_mem_code (hI.code a _ (by rw [hσ]; exact List.mem_cons_self ..))
    have hm' : ((List.range P.code.length).any fun w =>
        ((σ.regs w)[(σ.regs a).length]?).any (· != (inc, r))) = true := hm
    obtain ⟨w, -, hy⟩ := List.any_eq_true.mp hm'
    have hlt : (σ.regs a).length < (σ.regs w).length := by
      refine Nat.lt_of_not_le fun hle => ?_
      rw [List.getElem?_eq_none hle] at hy
      cases hy
    obtain ⟨inc', r', hw⟩ := hI.regs w fun e => by rw [e] at hlt; cases hlt
    exact hn ⟨w, a, inc', r', hw, fun e => by rw [e] at hlt; exact Nat.lt_irrefl _ hlt, ha⟩
  · intro σ hI e
    have hp : RegPartial P.code.length σ := (exitFault_some e).2.2.1 rfl
    obtain ⟨w, hw, hwv⟩ := List.any_eq_true.mp hp
    obtain ⟨-, hv⟩ := Bool.and_eq_true_iff.mp hwv
    obtain ⟨v, -, hlt⟩ := List.any_eq_true.mp hv
    have hlt' := of_decide_eq_true hlt
    obtain ⟨inc, r, hv'⟩ := hI.regs v fun e => by rw [e] at hlt'; cases hlt'
    exact hn ⟨v, w, inc, r, hv', fun e => by rw [e] at hlt'; exact Nat.lt_irrefl _ hlt',
      List.mem_range.mp hw⟩


/-- The instruction lists of two different warps `v` and `a` of `P` have at most `P.size`
instructions together. -/
private theorem length_add_length_le_size {P : AllocProg} {v a : Nat} (hv : v < P.code.length)
    (ha : a < P.code.length) (hva : v ≠ a) :
    (P.code.getD v []).length + (P.code.getD a []).length ≤ P.size := by
  obtain ⟨code, par⟩ := P
  show _ ≤ (code.map List.length).sum
  change v < code.length at hv
  change a < code.length at ha
  change (code.getD v []).length + (code.getD a []).length ≤ _
  induction code generalizing v a with
  | nil => exact absurd hv (Nat.not_lt_zero _)
  | cons u L ih =>
    rw [List.map_cons, List.sum_cons]
    have one : ∀ j, (L.getD j []).length ≤ (L.map List.length).sum := fun j => by
      by_cases hj : j < L.length
      · exact AgentProg.length_le_size (P := (⟨L, par⟩ : AllocProg))
          (by
            rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hj]
            exact List.getElem_mem hj)
      · rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega)]
        exact Nat.zero_le _
    cases v with
    | zero =>
      cases a with
      | zero => exact absurd rfl hva
      | succ a =>
        rw [List.getD_cons_zero, List.getD_cons_succ]
        exact Nat.add_le_add_left (one a) _
    | succ v =>
      cases a with
      | zero =>
        rw [List.getD_cons_zero, List.getD_cons_succ, Nat.add_comm]
        exact Nat.add_le_add_left (one v) _
      | succ a =>
        rw [List.getD_cons_succ, List.getD_cons_succ]
        exact Nat.le_trans (ih (fun e => hva (congrArg Nat.succ e)) (Nat.lt_of_succ_lt_succ hv)
          (Nat.lt_of_succ_lt_succ ha)) (Nat.le_add_left _ _)

/-- **`regs .partialWarpgroup` from two first `setmaxnreg` instructions that differ**, for every
program `P` of the warps of a warpgroup (BUGS.md B119): when the instructions of two warps `v` and
`a` of `P` start with `setmaxnreg` instructions of different directions or register counts, `P`
triggers `regs .partialWarpgroup`, in the schedule that runs `v` once and then `a`: the first
`setmaxnreg` of `a` is not the one `v` ran (`RegMismatch`). A sufficient condition, not the
converse of `partialWarpgroup_of_triggers`. -/
@[stratum U]
theorem partialWarpgroup_of_code {P : AllocProg} {v a : Nat} {i j : Bool} {r s : Nat}
    {rv ra : List AllocOp} (hv : v < P.code.length) (ha : a < P.code.length)
    (hcv : P.code.getD v [] = .setmaxnreg i r :: rv)
    (hca : P.code.getD a [] = .setmaxnreg j s :: ra) (hne : (i, r) ≠ (j, s)) :
    P.Triggers (.regs .partialWarpgroup) := by
  have hva : v ≠ a := by
    rintro rfl
    rw [hcv] at hca
    cases hca
    exact hne rfl
  have hl := length_add_length_le_size hv ha hva
  rw [hcv, hca] at hl
  simp only [List.length_cons] at hl
  obtain ⟨k, hk⟩ : ∃ k, P.size = k + 1 + 1 := ⟨P.size - 2, by omega⟩
  have e1 : Sched.next P (allocInit P) v = some (.ok
      { { allocInit P with code := upd (allocInit P).code v rv } with
        regs := upd (fun _ => []) v [(i, r)] }) := by
    rw [allocStep_cons (σ := allocInit P) hcv rfl, allocExec_setmaxnreg]
    split
    · rename_i h
      have h' : ((List.range P.code.length).any fun w =>
          (([] : List (Bool × Nat))[([] : List (Bool × Nat)).length]?).any (· != (i, r))) = true := h
      simp at h'
    · split
      · rename_i h
        exact absurd (h : 0 < ([] : List (Bool × Nat)).length) (Nat.lt_irrefl 0)
      · rfl
  have hc : (upd (allocInit P).code v rv) a = .setmaxnreg j s :: ra := by
    simp only [upd, Ne.symm hva, ↓reduceIte]
    exact hca
  obtain ⟨σ1, e1, hc1, hr1, hb1⟩ : ∃ σ1, Sched.next P (allocInit P) v = some (.ok σ1) ∧
      σ1.code a = .setmaxnreg j s :: ra ∧ σ1.regs = upd (fun _ => []) v [(i, r)] ∧
      σ1.bar.blocked a = false := ⟨_, e1, hc, rfl, rfl⟩
  have e2 : allocExec P { σ1 with code := upd σ1.code a ra } a (.setmaxnreg j s) =
      .error (.regs .partialWarpgroup) := by
    rw [allocExec_setmaxnreg]
    split
    · rfl
    · rename_i h
      refine absurd (List.any_eq_true.mpr ⟨v, List.mem_range.mpr hv, ?_⟩) h
      simp [hr1, upd, Ne.symm hva, hne]
  refine ⟨v :: List.replicate (k + 1) a, mem_schedules.mpr ⟨?_, fun b hb => ?_⟩, ?_⟩
  · rw [List.length_cons, List.length_replicate, hk]
  · rcases List.mem_cons.mp hb with rfl | hb
    · exact hv
    · rw [List.eq_of_mem_replicate hb]
      exact ha
  · show P.run (allocInit P) _ = _
    rw [run_ok _ e1, List.replicate_succ, AgentProg.run, allocStep_cons hc1 hb1, e2]

/-- An instruction `op` of the warp `a` at `τ` that faults with `regs .unsynchronized` is a
`setmaxnreg`, and `a` has run a `setmaxnreg` before it at `τ`. -/
private theorem allocExec_unsynced {P : AllocProg} {τ : AllocState} {a : Nat} {op : AllocOp}
    (h : allocExec P τ a op = .error (.regs .unsynchronized)) :
    (∃ inc r, op = .setmaxnreg inc r) ∧ τ.regs a ≠ [] := by
  cases op with
  | bar o =>
    rw [allocExec_bar] at h
    rcases allocBar_error h with ⟨m, hm⟩ | hm <;> cases hm
  | alloc n =>
    rw [allocExec_alloc] at h
    split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · cases h
        · split at h
          · cases h
          · cases h
  | dealloc =>
    rw [allocExec_dealloc] at h
    split at h
    · cases h
    · cases h
  | relinquish =>
    rw [allocExec_relinquish] at h
    split at h
    · cases h
    · cases h
  | setmaxnreg inc r =>
    rw [allocExec_setmaxnreg] at h
    split at h
    · cases h
    · split at h
      · rename_i hu
        refine ⟨⟨inc, r, rfl⟩, fun e => ?_⟩
        have hu' : τ.synced < (τ.regs a).length := hu
        rw [e] at hu'
        exact Nat.not_lt_zero _ hu'
      · cases h
  | tcgen05 two =>
    rw [allocExec_tcgen05] at h
    split at h
    · cases h
    · cases h

/-- The check at the end of a run never gives `regs .unsynchronized`. -/
private theorem exitFault_ne_unsynced {P : AllocProg} {σ : AllocState}
    (h : Sched.halt P σ = some (.regs .unsynchronized)) : False := by
  change exitFault P σ = some _ at h
  unfold exitFault at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · cases h

/-- What every state `σ` of a run of `P` keeps of the order of `P`'s instructions: each warp's
instructions left end its instructions in `P`, and a warp that has run a `setmaxnreg` has one in
`P` before its instructions left. -/
private structure SInv (P : AllocProg) (σ : AllocState) : Prop where
  /-- Each warp's instructions left end its instructions in `P`. -/
  suffix : ∀ v, ∃ l, P.code.getD v [] = l ++ σ.code v
  /-- A warp that has run a `setmaxnreg` has one in `P` before its instructions left. -/
  regs : ∀ v, σ.regs v ≠ [] → ∃ l₁ inc r l₂,
    P.code.getD v [] = l₁ ++ AllocOp.setmaxnreg inc r :: l₂ ++ σ.code v

/-- `SInv` holds at the initial state. -/
private theorem sinv_init (P : AllocProg) : SInv P (allocInit P) :=
  ⟨fun _ => ⟨[], rfl⟩, fun _ h => absurd rfl h⟩

/-- `SInv` is kept by every step that runs with no fault. -/
private theorem sinv_step {P : AllocProg} {σ σ' : AllocState} {a : Nat} (hS : SInv P σ)
    (e : Sched.next P σ a = some (.ok σ')) : SInv P σ' := by
  obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
  obtain ⟨h1, -, -, -, h5⟩ := allocExec_ok hx
  have hca : σ'.code a = rest := by
    rw [h1]
    simp [upd]
  have hcv : ∀ v, v ≠ a → σ'.code v = σ.code v := fun v hv => by
    rw [h1]
    simp [upd, hv]
  refine ⟨fun v => ?_, fun v hv => ?_⟩
  · obtain ⟨l, hl⟩ := hS.suffix v
    by_cases hva : v = a
    · subst hva
      refine ⟨l ++ [op], ?_⟩
      rw [hca, hl, hσ]
      simp
    · exact ⟨l, by rw [hcv v hva]; exact hl⟩
  · by_cases hva : v = a
    · subst hva
      rcases h5 v hv with e' | ⟨inc, r, rfl, -⟩
      · obtain ⟨l₁, inc, r, l₂, hl⟩ := hS.regs v e'
        refine ⟨l₁, inc, r, l₂ ++ [op], ?_⟩
        rw [hca, hl, hσ]
        simp
      · obtain ⟨l, hl⟩ := hS.suffix v
        refine ⟨l, inc, r, [], ?_⟩
        rw [hca, hl, hσ]
        simp
    · rcases h5 v hv with e' | ⟨_, _, -, hva'⟩
      · obtain ⟨l₁, inc, r, l₂, hl⟩ := hS.regs v e'
        exact ⟨l₁, inc, r, l₂, by rw [hcv v hva]; exact hl⟩
      · exact absurd hva' hva

/-- **`regs .unsynchronized` needs two `setmaxnreg` in one warp**, for every program `P` of the
warps of a warpgroup: when `P` triggers `regs .unsynchronized`, the instructions of
some warp `a` of `P` are `l₁ ++ setmaxnreg inc r :: l₂` with a `setmaxnreg` in `l₂`. -/
@[stratum U]
theorem unsynchronized_of_triggers {P : AllocProg} (h : P.Triggers (.regs .unsynchronized)) :
    ∃ a l₁ l₂ inc r inc' r', P.code.getD a [] = l₁ ++ AllocOp.setmaxnreg inc r :: l₂ ∧
      AllocOp.setmaxnreg inc' r' ∈ l₂ := by
  refine Classical.byContradiction fun hn =>
    AgentProg.not_triggers_of_inv (SInv P) (sinv_init P) ?_ (fun _ _ _ hS e => sinv_step hS e)
      ?_ h
  · intro σ a hS e
    obtain ⟨op, rest, hσ, hx⟩ := allocStep_some e
    obtain ⟨⟨inc', r', rfl⟩, hr⟩ := allocExec_unsynced hx
    obtain ⟨l₁, inc, r, l₂, hl⟩ := hS.regs a hr
    rw [hσ] at hl
    exact hn ⟨a, l₁, l₂ ++ AllocOp.setmaxnreg inc' r' :: rest, inc, r, inc', r',
      by rw [hl]; simp, by simp⟩
  · intro σ _ e
    exact exitFault_ne_unsynced e

/-- **`regs .unsynchronized` from two `setmaxnreg` instructions first in a warp**, for every program
`P` of the warps of a warpgroup (BUGS.md B119): when the instructions of a warp `a` of `P` start
with a `setmaxnreg` and then another one, of any directions and register counts, `P` triggers
`regs .unsynchronized`, in the schedule that runs `a` alone: no warp has run a second
`setmaxnreg`, so the second one of `a` is no `RegMismatch`, and no barrier phase has completed
after the first (`RegUnsynced`). A sufficient condition, not the converse of
`unsynchronized_of_triggers`. -/
@[stratum U]
theorem unsynchronized_of_code {P : AllocProg} {a : Nat} {i j : Bool} {r s : Nat}
    {rest : List AllocOp} (ha : a < P.code.length)
    (hcode : P.code.getD a [] = .setmaxnreg i r :: .setmaxnreg j s :: rest) :
    P.Triggers (.regs .unsynchronized) := by
  refine triggers_of_second
    { { allocInit P with code := upd (allocInit P).code a (.setmaxnreg j s :: rest) } with
      regs := upd (fun _ => []) a [(i, r)] } ha hcode ?_ (by simp [upd]) rfl ?_
  · rw [allocExec_setmaxnreg]
    split
    · rename_i h
      have h' : ((List.range P.code.length).any fun w =>
          (([] : List (Bool × Nat))[([] : List (Bool × Nat)).length]?).any (· != (i, r))) =
          true := h
      simp at h'
    · split
      · rename_i h
        exact absurd (h : 0 < ([] : List (Bool × Nat)).length) (Nat.lt_irrefl 0)
      · rfl
  · rw [allocExec_setmaxnreg]
    split
    · rename_i h
      have hn : ∀ w, (upd (fun _ => ([] : List (Bool × Nat))) a [(i, r)] w)[1]? = none := by
        intro w
        unfold upd
        split <;> rfl
      have h' : ((List.range P.code.length).any fun w =>
          ((upd (fun _ => ([] : List (Bool × Nat))) a [(i, r)] w)[1]?).any (· != (j, s))) =
          true := by
        refine Eq.trans ?_ h
        simp [upd]
      simp [hn] at h'
    · split
      · rfl
      · rename_i h
        exact absurd (show 0 < (upd (fun _ => ([] : List (Bool × Nat))) a [(i, r)] a).length by
          simp [upd]) h

/-- What every state `σ` of a run of a program whose instructions are all `tcgen05.alloc` of `n`
columns keeps: no barrier instruction has run, no warp has relinquished the allocation permit,
the last allocation, if any, is of `n` columns, and every instruction left is a `tcgen05.alloc`
of `n` columns. -/
private structure AllocOnly (P : AllocProg) (n : Nat) (σ : AllocState) : Prop where
  /-- No barrier instruction has run. -/
  bar : σ.bar = (allocInit P).bar
  /-- No warp has relinquished the allocation permit. -/
  rel : σ.relinquished = false
  /-- The last allocation, if any, is of `n` columns. -/
  cols : σ.lastCols = none ∨ σ.lastCols = some n
  /-- Every instruction left is a `tcgen05.alloc` of `n` columns. -/
  code : ∀ v, ∀ op ∈ σ.code v, op = .alloc n

/-- In a program `P` with no `CtaGroupMix`, from a state that keeps `AllocOnly P n`, where
`BadCols` accepts `n`, the warp `w` runs its instructions left `l` with no fault: the run of
`l.length` steps of `w` and then `s` is the run of `s` from a state that keeps `AllocOnly P n`,
where `w` has no instruction left, every other warp has what it had, and `l.length` more
allocations are live. -/
private theorem allocOnly_warp {P : AllocProg} {n w : Nat} (hn : ¬ BadCols n)
    (hm : ¬ CtaGroupMix P) (s : List Nat) :
    ∀ (l : List AllocOp) (σ : AllocState), AllocOnly P n σ → σ.code w = l →
      ∃ σ', AllocOnly P n σ' ∧ σ'.code w = [] ∧ (∀ v, v ≠ w → σ'.code v = σ.code v) ∧
        σ'.live = σ.live + l.length ∧
        P.run σ (List.replicate l.length w ++ s) = P.run σ' s
  | [], σ, hI, h => ⟨σ, hI, h, fun _ _ => rfl, rfl, rfl⟩
  | op :: rest, σ, hI, hσ => by
    have hop : op = .alloc n := hI.code w op (by rw [hσ]; exact List.mem_cons_self ..)
    subst hop
    have hb : σ.bar.blocked w = false := by
      rw [hI.bar]
      rfl
    have hr : ¬ AfterRelinquish { σ with code := upd σ.code w rest } := fun h =>
      Bool.false_ne_true (hI.rel.symm.trans (h : σ.relinquished = true))
    have hg : ¬ ColsGrow { σ with code := upd σ.code w rest } n := fun h => by
      change σ.lastCols.any (· < n) = true at h
      rcases hI.cols with e | e <;> rw [e] at h <;> simp at h
    have e : Sched.next P σ w = some (.ok
        { { σ with code := upd σ.code w rest } with live := σ.live + 1, lastCols := some n }) := by
      rw [allocStep_cons hσ hb, allocExec_alloc]
      simp only [hm, hr, hn, hg, ↓reduceIte]
    obtain ⟨σ1, e, rfl⟩ : ∃ σ1, Sched.next P σ w = some (.ok σ1) ∧
        σ1 = { σ with code := upd σ.code w rest, live := σ.live + 1, lastCols := some n } :=
      ⟨_, e, rfl⟩
    have hI' : AllocOnly P n
        { σ with code := upd σ.code w rest, live := σ.live + 1, lastCols := some n } := by
      refine ⟨hI.bar, hI.rel, Or.inr rfl, fun v op hop => ?_⟩
      by_cases hv : v = w
      · subst hv
        refine hI.code v op ?_
        rw [hσ]
        simp only [upd, ↓reduceIte] at hop
        exact List.mem_cons_of_mem _ hop
      · simp only [upd, hv, ↓reduceIte] at hop
        exact hI.code v op hop
    obtain ⟨σ', h1, h2, h3, h4, h5⟩ := allocOnly_warp (w := w) hn hm s rest _ hI' (by simp [upd])
    refine ⟨σ', h1, h2, fun v hv => ?_, ?_, ?_⟩
    · rw [h3 v hv]
      simp [upd, hv]
    · rw [h4, List.length_cons]
      exact (by omega : σ.live + 1 + rest.length = σ.live + (rest.length + 1))
    · rw [List.length_cons, List.replicate_succ, List.cons_append, run_ok _ e, h5]

/-- In a program `P` with no `CtaGroupMix`, from a state that keeps `AllocOnly P n`, where
`BadCols` accepts `n`, the warps of a list `ws` with no repetition run in turn with no fault,
each for all its instructions left, which are `c w`: the run ends at a state that keeps
`AllocOnly P n`, where the warps of `ws` have no instruction left and the others have what they
had, and some allocation is live when one was before or some `c w` is not empty. -/
private theorem allocOnly_warps {P : AllocProg} {n : Nat} (hn : ¬ BadCols n)
    (hm : ¬ CtaGroupMix P) (c : Nat → List AllocOp) :
    ∀ (ws : List Nat), ws.Nodup → ∀ σ, AllocOnly P n σ → (∀ v ∈ ws, σ.code v = c v) →
      ∃ σ', AllocOnly P n σ' ∧ (∀ v ∈ ws, σ'.code v = []) ∧
        (∀ v, v ∉ ws → σ'.code v = σ.code v) ∧
        ((∃ v ∈ ws, c v ≠ []) ∨ 0 < σ.live → 0 < σ'.live) ∧
        P.run σ (ws.flatMap fun w => List.replicate (c w).length w) = P.run σ' []
  | [], _, σ, hI, _ => ⟨σ, hI, by simp, fun _ _ => rfl, by simp, by simp⟩
  | w :: ws, hnd, σ, hI, hc => by
    obtain ⟨hw, hnd'⟩ := List.nodup_cons.mp hnd
    obtain ⟨σ1, h1, h2, h3, h4, h5⟩ := allocOnly_warp hn hm
      (ws.flatMap fun w => List.replicate (c w).length w) (c w) σ hI (hc w List.mem_cons_self)
    obtain ⟨σ2, g1, g2, g3, g4, g5⟩ := allocOnly_warps hn hm c ws hnd' σ1 h1 fun v hv => by
      rw [h3 v fun e => hw (e ▸ hv), hc v (List.mem_cons_of_mem _ hv)]
    refine ⟨σ2, g1, fun v hv => ?_, fun v hv => ?_, ?_, ?_⟩
    · rcases List.mem_cons.mp hv with rfl | hv
      · rw [g3 v hw, h2]
      · exact g2 v hv
    · rw [g3 v fun h => hv (List.mem_cons_of_mem _ h), h3 v fun e => hv (e ▸ List.mem_cons_self)]
    · rintro (⟨v, hv, hne⟩ | hl)
      · rcases List.mem_cons.mp hv with rfl | hv
        · refine g4 (Or.inr ?_)
          rw [h4]
          have := List.length_pos_iff.mpr hne
          omega
        · exact g4 (Or.inl ⟨v, hv, hne⟩)
      · refine g4 (Or.inr ?_)
        rw [h4]
        omega
    · rw [List.flatMap_cons, h5, g5]

/-- **`tmem .notDeallocated` from allocations that are never freed**, for every program `P` of
the warps of a warpgroup (BUGS.md B119): when every instruction of every warp of `P` is a
`tcgen05.alloc` of the same `n` columns, `BadCols` accepts `n`, and some warp has an instruction,
`P` triggers `tmem .notDeallocated`, in the schedule that runs the warps in turn, each for all its
instructions: no allocation faults (no `CtaGroupMix`, no relinquish, the count never grows), and
the kernel exits with a live allocation. A sufficient condition, not the converse of
`notDeallocated_of_triggers`: it does not cover a program with a deallocation, a barrier, a
`setmaxnreg` or another `tcgen05` instruction. -/
@[stratum U]
theorem notDeallocated_of_code {P : AllocProg} {n : Nat} (hn : ¬ BadCols n)
    (hall : ∀ c ∈ P.code, ∀ op ∈ c, op = .alloc n) (hne : ∃ c ∈ P.code, c ≠ []) :
    P.Triggers (.tmem .notDeallocated) := by
  have hm : ¬ CtaGroupMix P := fun h => by
    obtain ⟨-, h2⟩ := Bool.and_eq_true_iff.mp h
    obtain ⟨c, hc, h3⟩ := List.any_eq_true.mp h2
    obtain ⟨op, hop, h4⟩ := List.any_eq_true.mp h3
    rw [hall c hc op hop] at h4
    exact Bool.false_ne_true h4
  have hget : ∀ v, ∀ op ∈ P.code.getD v [], op = .alloc n := by
    intro v op hop
    by_cases hv : v < P.code.length
    · rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hv] at hop
      exact hall _ (List.getElem_mem hv) op hop
    · rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega)] at hop
      cases hop
  obtain ⟨σ, g1, g2, -, g4, g5⟩ := allocOnly_warps hn hm (fun v => P.code.getD v [])
    (List.range P.code.length) List.nodup_range (allocInit P) ⟨rfl, rfl, Or.inl rfl, hget⟩
    fun _ _ => rfl
  have hlen : ((List.range P.code.length).flatMap fun w =>
      List.replicate (P.code.getD w []).length w).length = P.size := by
    simp only [List.length_flatMap, List.length_replicate]
    show _ = (P.code.map List.length).sum
    congr 1
    refine List.ext_getElem (by simp) fun i h1 h2 => ?_
    simp only [List.length_map, List.length_range] at h1
    simp [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem h1]
  obtain ⟨c, hc, hcne⟩ := hne
  obtain ⟨v, hv, hvc⟩ := List.mem_iff_getElem.mp hc
  have hlive : Live σ := g4 (Or.inl ⟨v, List.mem_range.mpr hv, by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hv]
    simpa [hvc] using hcne⟩)
  refine ⟨_, mem_schedules.mpr ⟨hlen, fun b hb => ?_⟩, ?_⟩
  · obtain ⟨w, hw, hb⟩ := List.mem_flatMap.mp hb
    rw [List.eq_of_mem_replicate hb]
    exact List.mem_range.mp hw
  · show P.run (allocInit P) _ = _
    rw [g5]
    show exitFault P σ = _
    have hdone : ((List.range P.code.length).all fun a =>
        (σ.code a).isEmpty && !σ.bar.blocked a) = true := by
      rw [List.all_eq_true]
      intro a ha
      rw [g2 a ha, g1.bar]
      rfl
    unfold exitFault
    rw [ite_eq_left_of_eq_true _ _ (eq_true ⟨hdone, hlive⟩)]

end GPUCore.PTXAlloc
