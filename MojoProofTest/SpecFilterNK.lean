import MojoProof.Kernels.SpecFilterNK
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness
import MojoProofTest.SpecPad

/-!
# Tests of the filter to NK spec (MojoProof/Kernels/SpecFilterNK.lean)

At hand memories (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words) of a filter of
four entries `1, 2, 3, 4` (block 2) and a six-cell destination (block 1, all bits 7 before the
run, `nPre`): two filters `F = 2`, two taps, one channel, `K = 2` columns padded to `Kp = 3`.

* `nkCells`: read as an RSCF `[1, 2, 1, 2]` filter (`inv = [1, 2, 3, 0]`), the destination
  `1 3 0 | 2 4 0` (`nRscf`) satisfies `Spec.pullOr` at `Spec.padRows 2 3 (Spec.permAt …)`;
  `nkFcrs`: read as an FCRS `[2, 1, 1, 2]` filter (`inv = [0, 3, 1, 2]`), the destination
  `1 2 0 | 3 4 0` (`nFcrs`) does; `nkSwapped`: the RSCF spec at `nFcrs` is refused;
  `nkNoPad`: a destination whose padding cells keep their bits 7 is refused.
* `rscfInv`, `fcrsInv`: the two permutations `rscf`, `fcrs` (into `[F, R, S, C]`) have those
  inverses.
* `nkTorch`: so, by `Spec.holds_permutePad`, for every RSCF filter block 2 holds before the run,
  block 1 holds TorchLean's pad of the reshaped permute; `nkInput`: block 2 holds some filter.
* `permCells`, `permTorch`: `Spec.pull` at `Spec.permAt` alone and `Spec.holds_permuteAt`, the
  destination `1 3 2 4` (`nPerm`) holding TorchLean's `Tensor.permute` of the RSCF filter.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecFilterNK

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange

/-- The RSCF filter's axes `[R, S, C, F]` into `[F, R, S, C]`: output axis `j` is input axis
`[3, 0, 1, 2][j]`. -/
def rscf : Equiv.Perm (Fin (Shape.rank [1, 2, 1, 2])) :=
  Equiv.swap ⟨2, by decide⟩ ⟨3, by decide⟩ * Equiv.swap ⟨1, by decide⟩ ⟨2, by decide⟩ *
    Equiv.swap ⟨0, by decide⟩ ⟨1, by decide⟩

/-- The FCRS filter's axes `[F, C, R, S]` into `[F, R, S, C]`: output axis `j` is input axis
`[0, 2, 3, 1][j]`. -/
def fcrs : Equiv.Perm (Fin (Shape.rank [2, 1, 1, 2])) :=
  Equiv.swap ⟨1, by decide⟩ ⟨2, by decide⟩ * Equiv.swap ⟨2, by decide⟩ ⟨3, by decide⟩

/-- `rscf`'s inverse is `[1, 2, 3, 0]`. -/
theorem rscfInv :
    ∀ i : Fin (Shape.rank [1, 2, 1, 2]), (rscf.symm i).val = [1, 2, 3, 0].getD i 0 := by
  decide

/-- `fcrs`'s inverse is `[0, 3, 1, 2]`. -/
theorem fcrsInv :
    ∀ i : Fin (Shape.rank [2, 1, 1, 2]), (fcrs.symm i).val = [0, 3, 1, 2].getD i 0 := by
  decide

/-- Before the run: the destination all bits 7, the filter `1, 2, 3, 4`. -/
def nPre : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, List.replicate 6 7), (2, [16256, 16384, 16448, 16512])]

/-- After the RSCF transpose: the destination `1 3 0 | 2 4 0`. -/
def nRscf : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16448, 0, 16384, 16512, 0]), (2, [16256, 16384, 16448, 16512])]

/-- After the FCRS transpose: the destination `1 2 0 | 3 4 0`. -/
def nFcrs : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16384, 0, 16448, 16512, 0]), (2, [16256, 16384, 16448, 16512])]

/-- The RSCF spec holds from `nPre` to `nRscf`. -/
theorem nkCells : Spec.pullOr 2 1 2 6 (Spec.padRows 2 3 (Spec.permAt [1, 2, 1, 2] [2, 1, 2, 1]
    [1, 2, 3, 0])) (leBytes 2 0) nPre.blocks nRscf.blocks = true := by
  decide +kernel

/-- The FCRS spec holds from `nPre` to `nFcrs`. -/
theorem nkFcrs : Spec.pullOr 2 1 2 6 (Spec.padRows 2 3 (Spec.permAt [2, 1, 1, 2] [2, 1, 2, 1]
    [0, 3, 1, 2])) (leBytes 2 0) nPre.blocks nFcrs.blocks = true := by
  decide +kernel

/-- The RSCF spec at the FCRS transpose is refused. -/
theorem nkSwapped : Spec.pullOr 2 1 2 6 (Spec.padRows 2 3 (Spec.permAt [1, 2, 1, 2] [2, 1, 2, 1]
    [1, 2, 3, 0])) (leBytes 2 0) nPre.blocks nFcrs.blocks = false := by
  decide +kernel

/-- A destination whose padding cells keep the bits 7 is refused. -/
theorem nkNoPad : Spec.pullOr 2 1 2 6 (Spec.padRows 2 3 (Spec.permAt [1, 2, 1, 2] [2, 1, 2, 1]
    [1, 2, 3, 0])) (leBytes 2 0) nPre.blocks (Witness.mem Kernels.vadd.prog.layout
      [(2, [16256, 16448, 7, 16384, 16512, 7]), (2, [16256, 16384, 16448, 16512])]).blocks =
    false := by
  decide +kernel

/-- Every RSCF filter block 2 holds before the run is transposed into block 1 after it. -/
theorem nkTorch (x : Tensor (Model FloatTy.bfloat.fmt) [1, 2, 1, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 4 x
      nPre.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 6
      (Tensor.pad (Tensor.reshape (Tensor.permute x rscf [2, 1, 2, 1] (by decide)) [2, 2]
        (by decide)) (fun _ => 0) (Spec.padCols 2 3) (fun _ => 0) (Model.ofNatBits 0))
      nRscf.blocks :=
  Spec.holds_permutePad _ rscfInv _ (by decide) (by decide +kernel) SpecPad.padZero nkCells hx

/-- Block 2 of `nPre` holds some `[1, 2, 1, 2]` filter. -/
theorem nkInput : ∃ x : Tensor (Model FloatTy.bfloat.fmt) [1, 2, 1, 2],
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 4 x nPre.blocks :=
  Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)

/-- After the RSCF permute alone: the destination `1 3 2 4`. -/
def nPerm : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16448, 16384, 16512]), (2, [16256, 16384, 16448, 16512])]

/-- The gather spec at `Spec.permAt` holds from `nPre` to `nPerm`. -/
theorem permCells : Spec.pull 2 1 2 4 (Spec.permAt [1, 2, 1, 2] [2, 1, 2, 1] [1, 2, 3, 0])
    nPre.blocks nPerm.blocks = true := by
  decide +kernel

/-- Every RSCF filter block 2 holds before the run is permuted into `[F, R, S, C]` after it. -/
theorem permTorch (x : Tensor (Model FloatTy.bfloat.fmt) [1, 2, 1, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 4 x
      nPre.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 4
      (Tensor.permute x rscf [2, 1, 2, 1] (by decide)) nPerm.blocks :=
  Spec.holds_permuteAt _ rscfInv permCells hx

/-- info: 'MojoProofTest.SpecFilterNK.nkTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms nkTorch

end MojoProofTest.SpecFilterNK
