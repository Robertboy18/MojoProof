import MojoProof.Kernels.FootLoopSafe
import MojoProofTest.FootCell

/-!
# Tests of the counted loop's footprint

MojoProof/Kernels/FootLoopOf.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoopJoin.lean), one
kernel: instances of the reader, not a count over kernels.

* `off_rowBound`: the guards the path into the loop takes (`gsO`) bound the row by the 32-bit
  scalar parameter 3 (`Kernel.rowBound`).
* `off_footLoopOf`: `Kernel.footLoopOf` reads the written buffer of parameter 0 at extent
  `p3 * 50257 * 4`, then the round's buffers of parameters 1 and 2, with the one scalar parameter 3
  below `2 ^ 31`; its launch test (`Kernel.loopLaunch`) refuses the naive launch and accepts
  `small`.
* `off_cell`: MojoProof/Kernels/FootLoopSafe.lean's element of the written buffer: its extent's
  cell `(50257, 4)` (`Kernel.extCell`), element width 4 (`Kernel.loopWd`); `off_excl`:
  `Kernel.footLoopOf_excl` at `small`, each element of the written buffer one thread's.
* `off_chains`: the chain checker accepts `Kernel.loopOf`'s chain (`coversChainsAt`, both flags
  off), the premise `hcL` of `Kernel.safe_of_foot_loop`. Its premise `hR`, each thread's run, has
  no instance here.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip MojoProofTest.FootLoopJoin
open MojoProofTest.FootLoopFoot MojoProofTest.FootCell

namespace MojoProofTest.FootLoopOf

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- **The row's bound**: of the guards the path into the loop takes, the part `row >= p3` (taken
false) bounds the row, the 64-bit global index along `x`, by the 32-bit scalar parameter 3. -/
theorem off_rowBound : Kernel.rowBound offP offFn 40 gsO = some (3, 32) := by
  decide +kernel

/-- **The loop's footprint**: `Kernel.footLoopOf` reads, first, the written buffer of parameter 0
(space 0, 4-byte aligned) of extent `p3 * 50257 * 4`, then two read buffers of parameters 1 and 2
(`Kernel.roundBufs`); its scalar is parameter 3 at 32 bits below `2 ^ 31`, and its launch test
(`Kernel.loopLaunch`, at `Kernel.cellTest 50257 32`) accepts `small` and refuses the naive
launch. -/
theorem off_footLoopOf :
    ((Kernel.footLoopOf offP offFn false 40).bind (·.bufs.head?) =
      some ⟨0, .mul (.mul (.word 3) (.const 50257)) (.const 4), 4, false, true, 0, false, none⟩) ∧
    (Kernel.footLoopOf offP offFn false 40).map (·.bufs.map fun e => (e.param, e.reads, e.writes)) =
      some [(0, false, true), (1, true, false), (2, true, false)] ∧
    (Kernel.footLoopOf offP offFn false 40).map (·.scalars) = some [⟨3, 32, 2 ^ 31⟩] ∧
    (Kernel.footLoopOf offP offFn false 40).map
      (fun F => (F.launch small, F.launch (launch2 2 3142 16 16))) = some (true, false) := by
  decide +kernel

/-- info: some [(0, false, true), (1, true, false), (2, true, false)] -/
#guard_msgs in
#eval (Kernel.footLoopOf offP offFn false 40).map fun F =>
  F.bufs.map fun e => (e.param, e.reads, e.writes)

/-- **The written buffer's cell**: the first buffer's extent `p3 * 50257 * 4` has the cell
`(50257, 4)` (`Kernel.extCell`) and element width 4 (`Kernel.loopWd`); a round's buffer, of
another extent, has none. -/
theorem off_cell : (Kernel.footLoopOf offP offFn false 40).map (fun F =>
      (F.bufs.map fun e => Kernel.extCell e.extent, F.bufs.map Kernel.loopWd)) =
    some ([some (50257, 4), none, none], [4, 0, 0]) := by
  decide +kernel

/-- **Each element of the written buffer is one thread's at `small`**: `Kernel.footLoopOf_excl`,
its launch test from `off_footLoopOf`. -/
theorem off_excl (Fo : Kernel.Foot) (h : Kernel.footLoopOf offP offFn false 40 = some Fo) :
    Kernel.Foot.Excl Fo (Kernel.loopIx small) := by
  have hl := off_footLoopOf.2.2.2
  rw [h] at hl
  exact Kernel.footLoopOf_excl h (Prod.mk.inj (Option.some.inj hl)).1

/-- **The chain checker accepts the loop's chain**: `coversChainsAt` at `Kernel.loopOf`'s chain,
both flags off (`Kernel.safe_of_foot_loop`'s `hcL`). -/
theorem off_chains : coversChainsAt false false offP offFn [offCF.1] = true := by
  decide +kernel

-- The naive launch (2 × 3142 blocks of 16 × 16 threads, columns to 50272) fails the launch test:
-- `Kernel.safe_of_foot_loop` says nothing there.
/-- info: some false -/
#guard_msgs in
#eval (Kernel.footLoopOf offP offFn false 40).map (·.launch (launch2 2 3142 16 16))

-- `Kernel.oneStore`: loads and one store through a register give the store; two stores give none.
#guard Kernel.oneStore [.load 1 0 (.reg 2), .store 1 1 (.reg 3) (.reg 4)] == some (1, 1, .reg 3, 4)
#guard Kernel.oneStore [.store 1 0 (.reg 3) (.reg 4), .store 1 1 (.reg 3) (.reg 4)] == none

end MojoProofTest.FootLoopOf
