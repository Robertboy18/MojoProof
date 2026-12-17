import MojoProof.Kernels.SpecTorch
import MojoProofTest.SpecFam

/-!
# Tests of the family specs against TorchLean (MojoProof/Kernels/SpecTorch.lean)

The three `Kernel.Sound` instances of MojoProofTest/SpecFam.lean restated against TorchLean's
ops, each a one-line use of a transfer corollary, at the same launch, arguments and memory, with
the bytes read as FloatLib `float32` values (`Val.ofFloat .float`):

* `fcrsTorch`: the FCRS to KRSC filter transpose, from `fcrsSound`, is sound for "the
  destination holds TorchLean's `Tensor.permute` of the `[2, 2, 3]` source swapping axes 1 and 2"
  (`Kernel.Sound.permute`);
* `repeatTorch`: repeat_interleave's emit kernel, from `repeatSound`, is sound for "the
  destination holds TorchLean's index selection along axis 1 of the `[2, 2, 2]` source at the
  index block's 3 indices" (`Kernel.Sound.indexSelect`);
* `setBufTorch`: set_buf, from `setBufSound`, is sound for "the destination's first cell holds
  TorchLean's `Tensor.full` at `+0.0`" (`Kernel.Sound.full`).

`zero_bytes` pins the decoding the fill corollary reads. The premises are met
(`Spec.holds_exists`, `Spec.indices_exists`, with the cells decoded by the kernel): `fcrsInput`
(the filter transpose's source holds a `[2, 2, 3]` tensor at `fcrsTorch`'s memory),
`repeatInput` (repeat_interleave's source a `[2, 2, 2]` tensor and its index block 3 indices
below 2), `repeatInts` (the index block read as a tensor of `i32`, `Layout.onto_int`) and
`setBufCells` (the output side: set_buf's destination holds a 64-entry tensor before the run).
`fcrsShort` is the mutant: at a source of 11 cells the premise reading 12 is unsatisfiable
(`Spec.exists_holds_iff`) and `holds_exists`'s side condition `Spec.decodes` is refused. Each is
a test at one launch, not a family theorem.

The sources read in the launch's memory: `fcrsPull` (the filter transpose sound for
`Spec.pull` from `fcrsMem.blocks`) and `repeatSelect` (repeat_interleave for `Spec.select` from
`repeatMem.blocks`), each by the block checker at the launch, and their TorchLean forms
`fcrsPermute` (`Kernel.Sound.transpose`) and `repeatGather` (`Kernel.Sound.select`), whose
premises read the source (and index block) in the launch's memory, not in the final blocks. The
closing `example` is the mutant: a run that overwrote its source and copied the overwritten
cells passes `Spec.gather` on the final blocks and is refused by `Spec.pull` from the launch's.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem TorchLean FloatLib.Floats.Formats.BinaryInterchange

/-- The four zero bytes decode at `float` to FloatLib's `+0.0` (bits 0). -/
theorem zero_bytes : Kernels.setBuf.prog.layout.decode (.fp .float) (leBytes 4 0) =
    some (Val.ofFloat .float (Model.ofNatBits 0)) := by
  decide +kernel

/-- The filter transpose is sound at this launch for TorchLean's permute of axes 1 and 2 of the
`[2, 2, 3]` `float32` filter its source holds. -/
theorem fcrsTorch :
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
    (fun bs => ∀ x : Tensor (Model FloatTy.float.fmt) [2, 2, 3],
      Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 12 x bs →
      Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 12
        (Tensor.permute x (Equiv.swap (⟨1, by simp [Shape.rank]⟩ : Fin (Shape.rank [2, 2, 3]))
          ⟨2, by simp [Shape.rank]⟩) [2, 3, 2] (by tensor_shape)) bs) :=
  fcrsSound.permute _ _ _ fun _ hj => Spec.krsc_lt (F := 2) hj

/-- repeat_interleave's emit kernel is sound at this launch for TorchLean's index selection along
axis 1 of the `[2, 2, 2]` `float32` source at the 3 indices its index block holds. -/
theorem repeatTorch :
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
    (fun bs => ∀ (x : Tensor (Model FloatTy.float.fmt) [2, 2, 2]) (ind : Tensor (Fin 2) [3]),
      Spec.Holds Kernels.repeatEmit.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
        (Shape.size [2, 2, 2]) x bs → Spec.Indices 3 ind bs →
      Spec.Holds Kernels.repeatEmit.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 12
        (Tensor.gather x (Shape.selectDims [2, 2, 2] ⟨1, by simp [Shape.rank]⟩)
          (Shape.selectBatch [2, 2, 2] ⟨1, by simp [Shape.rank]⟩ 3)
          (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind) ([2, 2, 2].set 1 3)
          (.select [2, 2, 2] ⟨1, by simp [Shape.rank]⟩ 3) (by tensor_shape)) bs) :=
  repeatSound.indexSelect _ _ _

/-- set_buf is sound at this launch for TorchLean's `full` at `+0.0` on its first cell, at every
shape. -/
theorem setBufTorch (s : Shape) :
    Kernel.Sound Kernels.setBuf.prog Kernels.setBuf.fn_0 (launch2 1 1 1 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem Kernels.setBuf.prog.layout
      [(4, List.replicate 64 7)])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (Spec.Holds Kernels.setBuf.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 1
      (Tensor.full s (Model.ofNatBits 0 : Model FloatTy.float.fmt))) :=
  setBufSound.full _ _ _ _ s zero_bytes

/-- info: 'MojoProof.Kernels.repeatTorch' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms repeatTorch

/-- The filter transpose's memory at `fcrsTorch`. -/
def fcrsMem : Mem :=
  Witness.mem Kernels.fcrs.prog.layout [(4, List.range 12), (4, List.replicate 12 0)] [true, false]

/-- `fcrsTorch`'s premise is met at its memory: the source holds a `[2, 2, 3]` `float32` tensor. -/
theorem fcrsInput : ∃ x : Tensor (Model FloatTy.float.fmt) [2, 2, 3],
    Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 12 x
      fcrsMem.blocks :=
  Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)

/-- The mutant: at a source of 11 cells no `[2, 2, 3]` tensor's 12 entries are held, and the
side condition of `Spec.holds_exists` is refused there. -/
theorem fcrsShort : Spec.decodes Kernels.fcrs.prog.layout (.fp .float) 1 4 12
      (Witness.mem Kernels.fcrs.prog.layout [(4, List.range 11), (4, List.replicate 12 0)]
        [true, false]).blocks = false ∧
    ¬ ∃ x : Tensor (Model FloatTy.float.fmt) [2, 2, 3],
      Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 12 x
        (Witness.mem Kernels.fcrs.prog.layout [(4, List.range 11), (4, List.replicate 12 0)]
          [true, false]).blocks :=
  have h : Spec.decodes Kernels.fcrs.prog.layout (.fp .float) 1 4 12
      (Witness.mem Kernels.fcrs.prog.layout [(4, List.range 11), (4, List.replicate 12 0)]
        [true, false]).blocks = false := by decide +kernel
  ⟨h, fun hx => by
    rw [Spec.exists_holds_iff (Layout.Codec.float _ _) (Layout.onto_float _ _) (by decide), h]
      at hx
    exact Bool.false_ne_true hx⟩

/-- repeat_interleave's memory at `repeatTorch`. -/
def repeatMem : Mem :=
  Witness.mem Kernels.repeatEmit.prog.layout
    [(4, List.range 8), (4, List.replicate 12 0), (4, [1, 0, 1])] [true, false, true]

/-- `repeatTorch`'s premises are met at its memory: the source holds a `[2, 2, 2]` `float32`
tensor and the index block 3 indices below 2. -/
theorem repeatInput : (∃ x : Tensor (Model FloatTy.float.fmt) [2, 2, 2],
      Spec.Holds Kernels.repeatEmit.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
        (Shape.size [2, 2, 2]) x repeatMem.blocks) ∧
    ∃ ind : Tensor (Fin 2) [3], Spec.Indices 3 ind repeatMem.blocks :=
  ⟨Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel),
    Spec.indices_exists (by decide +kernel)⟩

/-- The index block read as `i32` holds a 3-entry tensor of `BitVec 32` (`Layout.onto_int`). -/
theorem repeatInts : ∃ x : Tensor (BitVec 32) [3],
    Spec.Holds Kernels.repeatEmit.prog.layout (.int 32) (Val.bits 32) 3 4 3 x repeatMem.blocks :=
  Spec.holds_exists (Layout.onto_int _ _) (by decide +kernel)

/-- The output side at set_buf: before the run its destination holds a 64-entry `float32`
tensor (`Spec.holds_exists`), so `setBufTorch`'s conclusion is about a buffer the reading
accepts. -/
theorem setBufCells : ∃ y : Tensor (Model FloatTy.float.fmt) [64],
    Spec.Holds Kernels.setBuf.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 64 y
      (Witness.mem Kernels.setBuf.prog.layout [(4, List.replicate 64 7)]).blocks :=
  Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)


set_option maxHeartbeats 0 in
/-- The filter transpose is sound at `fcrsTorch`'s launch for the gather spec at `Spec.krsc 2 3`
with its source read in the launch's memory (`Spec.pull` at `fcrsMem.blocks`). -/
theorem fcrsPull :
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
    (fun bs => Spec.pull 1 2 4 12 (Spec.krsc 2 3) fcrsMem.blocks bs = true) :=
  Kernel.sound_at_runSpec fcrsAt.safe_at 512 4 _ (by decide +kernel)

/-- The filter transpose is sound at this launch for TorchLean's permute of axes 1 and 2 of the
`[2, 2, 3]` `float32` filter its source holds in the launch's memory (`Kernel.Sound.transpose`;
`fcrsInput` is the premise met there). -/
theorem fcrsPermute :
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
    (fun bs => ∀ x : Tensor (Model FloatTy.float.fmt) [2, 2, 3],
      Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 12 x
        fcrsMem.blocks →
      Spec.Holds Kernels.fcrs.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 12
        (Tensor.permute x (Equiv.swap (⟨1, by simp [Shape.rank]⟩ : Fin (Shape.rank [2, 2, 3]))
          ⟨2, by simp [Shape.rank]⟩) [2, 3, 2] (by tensor_shape)) bs) :=
  fcrsPull.transpose _ _ _ fun _ hj => Spec.krsc_lt (F := 2) hj

set_option maxHeartbeats 0 in
/-- repeat_interleave's emit kernel is sound at `repeatTorch`'s launch for the index-select spec
with its source and index block read in the launch's memory (`Spec.select` at
`repeatMem.blocks`). -/
theorem repeatSelect :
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
    (fun bs => Spec.select 1 2 3 2 3 2 12 repeatMem.blocks bs = true) :=
  Kernel.sound_at_runSpec repeatAt.safe_at 512 4 _ (by decide +kernel)

/-- repeat_interleave's emit kernel is sound at this launch for TorchLean's index selection
along axis 1 of the `[2, 2, 2]` `float32` source at the 3 indices, both held in the launch's
memory (`Kernel.Sound.select`; `repeatInput` is the premises met there). -/
theorem repeatGather :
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
    (fun bs => ∀ (x : Tensor (Model FloatTy.float.fmt) [2, 2, 2]) (ind : Tensor (Fin 2) [3]),
      Spec.Holds Kernels.repeatEmit.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
        (Shape.size [2, 2, 2]) x repeatMem.blocks → Spec.Indices 3 ind repeatMem.blocks →
      Spec.Holds Kernels.repeatEmit.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 12
        (Tensor.gather x (Shape.selectDims [2, 2, 2] ⟨1, by simp [Shape.rank]⟩)
          (Shape.selectBatch [2, 2, 2] ⟨1, by simp [Shape.rank]⟩ 3)
          (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind) ([2, 2, 2].set 1 3)
          (.select [2, 2, 2] ⟨1, by simp [Shape.rank]⟩ 3) (by tensor_shape)) bs) :=
  repeatSelect.select _ _ _

/-- info: 'MojoProof.Kernels.repeatGather' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms repeatGather

/-- The mutant of the reading: a run that overwrote its source (cells 1, 2 to 5, 5) and copied
the overwritten cells. The copy spec on the final blocks (`Spec.gather`) accepts it; the one
from the launch's blocks (`Spec.pull`) refuses it, since the destination does not hold the
source as the run found it. -/
example :
    Spec.gather 1 2 4 2 id (Witness.mem Kernels.fcrs.prog.layout
      [(4, [5, 5]), (4, [5, 5])]).blocks = true ∧
    Spec.pull 1 2 4 2 id (Witness.mem Kernels.fcrs.prog.layout [(4, [1, 2]), (4, [0, 0])]).blocks
      (Witness.mem Kernels.fcrs.prog.layout [(4, [5, 5]), (4, [5, 5])]).blocks = false := by
  decide +kernel

end MojoProof.Kernels
