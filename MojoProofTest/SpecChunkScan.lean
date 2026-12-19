import MojoProof.Kernels.SpecChunkScan
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the chunked serial scan spec (MojoProof/Kernels/SpecChunkScan.lean)

At one memory (layout `Kernels.vadd.prog.layout`, all cells `float32` words; block 1 the source
`1, 2, 3, 4`; block 2 its prefix sums `1, 3, 6, 10`; block 3 the offsets `0, 3` of two chunks of
two, the sums before each chunk):

* `chunkCells`: `Spec.chunkScanAt` inclusive in index order at chunk length 2 and FloatLib's `+`
  of the words (`Spec.lift2`) holds there: chunk 0 is `0 + 1`, `0 + 1 + 2`, chunk 1 is `3 + 3`,
  `3 + 3 + 4`, the folds decided by the kernel;
* `chunkLen`: the mutant at chunk length 3 refuses it (its second chunk starts at entry 3 from
  offset `3`: `3 + 4 = 7`, not `10`);
* `chunkTorch`: so, by `Spec.holds_chunkCumsumMap`, for every `[4]` tensor block 1 holds and every
  `[2]` offsets block 3 holds, each the sum of the entries before its chunk, block 2 holds
  TorchLean's `Tensor.cumsum` of the source;
* `chunkInput`: blocks 1 and 3 hold some source and offsets tensors, so `chunkTorch`'s first two
  premises are met.
* `carry_flat_differ`: in `float32` at the entries `2^26, 1, -2^26, 1` and chunk length 2, the
  offset of chunk 2 in the carries' order (`Spec.CarryOffsets`: the totals `2^26` and `-2^26`)
  is `+0`, in the flat order (`Spec.PrefixOffsets`) `1`, so `Spec.prefixOffsets_of_carry` needs
  its associative sum;
* `carry_bits`: at 32-bit integers the carries' order gives the flat one
  (`Spec.prefixOffsets_of_carry_bits`).

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecChunkScan

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange

/-- Block 1 the cells `1, 2, 3, 4`, block 2 their prefix sums `1, 3, 6, 10`, block 3 the chunk
offsets `0, 3`, all `float32` words. -/
def chunkMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1065353216, 1073741824, 1077936128, 1082130432]),
     (4, [1065353216, 1077936128, 1086324736, 1092616192]),
     (4, [0, 1077936128])]
    [true, false, true]

/-- FloatLib's `float32` addition of the words. -/
def fAdd : Val → Val → Option Val :=
  Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)

/-- The inclusive chunked scan in index order at chunk length 2 holds at `chunkMem`. -/
theorem chunkCells : Spec.chunkScanAt Kernels.vadd.prog.layout (.fp .float) (.fp .float)
    (.fp .float) 1 3 2 4 4 4 id 4 2 1 fAdd some chunkMem.blocks chunkMem.blocks = true := by
  decide +kernel

/-- At chunk length 3 the spec refuses `chunkMem`. -/
theorem chunkLen : Spec.chunkScanAt Kernels.vadd.prog.layout (.fp .float) (.fp .float)
    (.fp .float) 1 3 2 4 4 4 id 4 3 1 fAdd some chunkMem.blocks chunkMem.blocks = false := by
  decide +kernel

/-- Every `[4]` tensor block 1 holds, with offsets in block 3 that are the sums before each
chunk, has TorchLean's cumulative sum in block 2. -/
theorem chunkTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (O : Tensor (Model FloatTy.float.fmt) [2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x chunkMem.blocks)
    (hO : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4
      (Shape.size [2]) O chunkMem.blocks)
    (hP : Spec.PrefixOffsets 2 id (fun r => x (r, PUnit.unit)) O) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 4
      (Tensor.map id (Tensor.cumsum (Tensor.map id x) ⟨0, Nat.zero_lt_one⟩)) chunkMem.blocks :=
  Spec.holds_chunkCumsumMap (u := id) (h := id) (Spec.lift2_enc (Val.float?_ofFloat _))
    (fun _ => rfl) (by decide) chunkCells hx hO hP

/-- Blocks 1 and 3 of `chunkMem` hold some source and offsets tensors. -/
theorem chunkInput :
    (∃ x : Tensor (Model FloatTy.float.fmt) [4],
      Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
        (Shape.size [4]) x chunkMem.blocks) ∧
    ∃ O : Tensor (Model FloatTy.float.fmt) [2],
      Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4
        (Shape.size [2]) O chunkMem.blocks :=
  ⟨Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel),
    Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)⟩

/-- info: 'MojoProofTest.SpecChunkScan.chunkTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms chunkTorch

/-- The `float32` entries `2^26, 1, -2^26, 1`, then `+0`. -/
def carryX (r : Nat) : Model FloatTy.float.fmt :=
  [Model.ofNatBits 0x4c800000, Model.ofNatBits 0x3f800000, Model.ofNatBits 0xcc800000,
    Model.ofNatBits 0x3f800000].getD r 0

/-- Chunk 2's offset at chunk length 2: the sum of the chunk totals `2^26 + 1 = 2^26` and
`-2^26 + 1 = -2^26` (nearest even) is `+0`; the flat fold `2^26, 2^26, +0, 1` gives `1`. -/
theorem carry_flat_differ :
    Fin.foldl 2 (fun s (d : Fin 2) => s + Fin.foldl 2 (fun s' (r : Fin 2) =>
      s' + carryX (d * 2 + r)) 0) 0 = Model.ofNatBits 0 ∧
    Fin.foldl (2 * 2) (fun s (r : Fin (2 * 2)) => s + carryX r) 0 =
      Model.ofNatBits 0x3f800000 := by
  decide +kernel

/-- At 32-bit integer entries and offsets of two chunks of two, offsets in the carries' order are
in the flat order. -/
theorem carry_bits (X : Fin 4 → BitVec 32) (O : Tensor (BitVec 32) [2])
    (h : Spec.CarryOffsets 2 id X O) : Spec.PrefixOffsets 2 id X O :=
  Spec.prefixOffsets_of_carry_bits h

end MojoProofTest.SpecChunkScan
