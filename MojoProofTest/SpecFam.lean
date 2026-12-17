import MojoProof.Kernels.SpecFam
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Witness
import MojoProof.Kernels.FcrsFoot
import MojoProof.Kernels.RepeatFoot
import MojoProof.Kernels.SetBufFoot
import MojoProofTest.HelpWanted

/-!
# Tests of Sound from Safe and one run (MojoProof/Kernels/SpecFam.lean)

One instance of `Kernel.sound_at_runSpec` per family spec, at three sweep kernels of the tree
(tests/sweep/483e1348/, imported by MojoProof/Kernels/FcrsFoot.lean, RepeatFoot.lean and
SetBufFoot.lean), each at one launch, arguments and memory whose source cells hold their own
positions, so a permuted copy is told from the identity:

* `fcrsSound`: the FCRS to KRSC filter transpose at `float32`, 2 channels, 3 taps and 12 cells,
  for `Spec.gather` at `Spec.krsc 2 3`;
* `repeatSound`: repeat_interleave's emit kernel at `float32`, a `[2, 2, 2]` source, indices
  `[1, 0, 1]` and a `[2, 3, 2]` output, for `Spec.indexSelect`;
* `setBufSound`: set_buf, its one cell set to 0 over cells holding 7, for `Spec.fill`.

`krsc_eq_223` is `Spec.krsc_eq` at a `[2, 2, 3]` filter. At the fcrs and set_buf kernels
`mojo_safe` reuses the safety theorems MojoProofTest/HelpWanted.lean proved
(`MojoProofTest.HelpWanted.Fcrs.k.safe`, `MojoProofTest.HelpWanted.SetZero.k.safe`). The index
function and the specs' refusals are pinned by evaluation. Each is a test at one
launch, not a family theorem.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- Output position 1 of the `[2, 2, 3]` filter (tap 0, channel 1) reads input position 3. -/
example : Spec.krsc 2 3 1 = 3 := by decide

/-- The transpose's index permutes the 12 positions. -/
example : (List.range 12).map (Spec.krsc 2 3) = [0, 3, 1, 4, 2, 5, 6, 9, 7, 10, 8, 11] := by
  decide

/-- `Spec.krsc_eq` at filter 1, tap 2, channel 1 of a `[2, 2, 3]` filter: output position 11
reads input position 11, and at tap 1, channel 0 output position 8 reads input position 7. -/
theorem krsc_eq_223 : Spec.krsc 2 3 (1 * (2 * 3) + (2 * 2 + 1)) = 1 * (2 * 3) + (1 * 3 + 2) ∧
    Spec.krsc 2 3 (1 * (2 * 3) + (1 * 2 + 0)) = 1 * (2 * 3) + (0 * 3 + 1) :=
  ⟨Spec.krsc_eq 2 3 1 2 1 (by decide) (by decide), Spec.krsc_eq 2 3 1 1 0 (by decide) (by decide)⟩

mojo_safe fcrsAt :=
    Kernels.fcrs.prog Kernels.fcrs.fn_0
  at (launch2 1 1 12 1)
    [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     Witness.int 32 2,
     Witness.int 32 3,
     Witness.int 32 12]
    (Witness.mem Kernels.fcrs.prog.layout
      [(4, List.range 12),
       (4, List.replicate 12 0)]
      [true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

set_option maxHeartbeats 0 in
/-- The filter transpose is sound at this launch for the gather spec at `Spec.krsc 2 3`. -/
theorem fcrsSound :
    Kernel.Sound Kernels.fcrs.prog Kernels.fcrs.fn_0 (launch2 1 1 12 1)
    [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     Witness.int 32 2,
     Witness.int 32 3,
     Witness.int 32 12]
    (Witness.mem Kernels.fcrs.prog.layout
      [(4, List.range 12),
       (4, List.replicate 12 0)]
      [true, false])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.gather 1 2 4 12 (Spec.krsc 2 3) bs = true) :=
  Kernel.sound_at_runSpec fcrsAt.safe_at 512 4 _ (by decide +kernel)

set_option maxHeartbeats 0 in
/-- The identity is not the transpose's spec: the same run fails `Spec.gather` at `id`. -/
example :
    Kernel.runSpec Kernels.fcrs.prog Kernels.fcrs.fn_0 (launch2 1 1 12 1)
    [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, Witness.int 64 1], .agg [Witness.int 64 1, Witness.int 64 1, Witness.int 64 1, .agg []]]],
     Witness.int 32 2,
     Witness.int 32 3,
     Witness.int 32 12]
    (Witness.mem Kernels.fcrs.prog.layout
      [(4, List.range 12),
       (4, List.replicate 12 0)]
      [true, false])
    512 4 Kernel.SepChoice (fun _ _ => 0) (Spec.gather 1 2 4 12 id) = false := by
  decide +kernel

mojo_safe repeatAt :=
    Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0
  at (launch2 1 1 12 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 1], .agg [.agg []]]],
     Witness.int 64 2,
     Witness.int 64 3,
     Witness.int 64 2,
     Witness.int 64 2]
    (Witness.mem Kernels.repeatEmit.prog.layout
      [(4, List.range 8),
       (4, List.replicate 12 0),
       (4, [1, 0, 1])]
      [true, false, true])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

set_option maxHeartbeats 0 in
/-- repeat_interleave's emit kernel is sound at this launch for the index-select spec. -/
theorem repeatSound :
    Kernel.Sound Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0 (launch2 1 1 12 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 1], .agg [.agg []]]],
     Witness.int 64 2,
     Witness.int 64 3,
     Witness.int 64 2,
     Witness.int 64 2]
    (Witness.mem Kernels.repeatEmit.prog.layout
      [(4, List.range 8),
       (4, List.replicate 12 0),
       (4, [1, 0, 1])]
      [true, false, true])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.indexSelect 1 2 3 2 3 2 12 bs = true) :=
  Kernel.sound_at_runSpec repeatAt.safe_at 512 4 _ (by decide +kernel)

mojo_safe setBufAt :=
    Kernels.setBuf.prog Kernels.setBuf.fn_0
  at (launch2 1 1 1 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem Kernels.setBuf.prog.layout
      [(4, List.replicate 64 7)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

set_option maxHeartbeats 0 in
/-- set_buf is sound at this launch for the fill spec of its one cell. -/
theorem setBufSound :
    Kernel.Sound Kernels.setBuf.prog Kernels.setBuf.fn_0 (launch2 1 1 1 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem Kernels.setBuf.prog.layout
      [(4, List.replicate 64 7)])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.fill 1 4 1 (leBytes 4 0) bs = true) :=
  Kernel.sound_at_runSpec setBufAt.safe_at 512 4 _ (by decide +kernel)

set_option maxHeartbeats 0 in
/-- set_buf sets one cell only: cell 1 still holds 7, so the fill spec of two cells fails. -/
example :
    Kernel.runSpec Kernels.setBuf.prog Kernels.setBuf.fn_0 (launch2 1 1 1 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem Kernels.setBuf.prog.layout
      [(4, List.replicate 64 7)])
    512 4 Kernel.SepChoice (fun _ _ => 0) (Spec.fill 1 4 2 (leBytes 4 0)) = false := by
  decide +kernel

/-- info: 'MojoProof.Kernels.fcrsSound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms fcrsSound

end MojoProof.Kernels
