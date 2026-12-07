import MojoProof.Kernels.CumsumFoot

/-!
# A caller of cumsum's mask-clearing kernel at its test's launch

`Kernels.cumsumClear_safe.foot`'s caller's side (`Kernel.Foot.Pre`, MojoProof/Kernels/
CumsumFoot.lean) at concrete arguments and memory, at the launch Modular's
max/kernels/src/nn/cumsum.mojo (commit 483e1348, lines 1312-1323) makes for its test
max/kernels/test/gpu/nn/test_cumsum_gpu.mojo's shape `[3, 49_152]` scanned along axis 1 (line
150), so that `Kernels.cumsumClear_safe`'s premises have an instance there. These are tests of
the family at one launch, arguments and memory, not kernel theorems: the kernel theorem is
`Kernels.cumsumClear_safe`, at every launch of its footprint's launch test.

* The launch: the source's number of lines is 3 (the shape's 3 rows of stride 1). For its integer
  formats the split can take the single-launch path, whose condition is `2 < chunks ≤ 8` and
  `3 * chunks` blocks at most one block per SM (lines 1300-1302). The rows of 49,152 elements
  split at the tile (line 1187): formats of at most 32 bits scan a 16,384 element tile (line 1178),
  so three chunks and 9 blocks; `int64`, of more than 32 bits (line 1259), scans an 8,192 element
  tile (line 1180), so six chunks and 18 blocks, and takes the path only on a device of at least
  18 SMs. When the path is taken, for every such format, the source launches the kernel with
  `grid_dim = ceildiv(3, 128) = 1` and `block_dim = 128` (`_CUMSUM_CHAIN_CLEAR_THREADS`) on the
  count `Int32(num_lines) = 3` (lines 1319-1321): `launch2 1 1 128 1`.
* `mem3`: one writable block of 24 bytes 0 (the 3 masks of 8 bytes), at alignment 8. The bytes
  are zeros, not the test's data: the source creates the masks' buffer on the device without
  writing it, and the family asks nothing of them but that a pointer's byte name a block below
  `next` (`Kernel.Foot.Pre`'s field `closed`): its one buffer is written, not read, so its field
  `data` asks nothing of it.
* `args3`: the masks' `byval` struct at block 1 (its layout fields zero, as `mojo_kernel`'s
  arguments are) and the count 3.
* `pre3`: the caller's side at them, by `Kernel.Foot.pre?_sound` and the test `pre?` evaluated;
  `test_launch`: the launch valid, of the footprint's launch test, and the start accepting it
  (`Kernel.Foot.Pre.start`: `Grid.start` returns a grid); `safe3`: `Kernels.cumsumClear_safe`
  there.
* `launch_129`: the launch test refuses a block of 129 threads, past the kernel's limit of 128
  (`"nvvm.maxntid"="128"`).
-/

namespace MojoProofTest.CumsumFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- The bytes of 3 zero masks: 24 data bytes 0. -/
def zeros : List MemByte := List.replicate 24 (.byte 0)

/-- The caller's memory: one global block (space 1) of 24 bytes holding `zeros`, live and
writable, at alignment 8, at address `1024 * 8` in space 1 and in the generic space. -/
def mem3 : Mem :=
  (({} : Mem).alloc Kernels.cumsumClear.prog.layout 1 24 8 true false .all 1024 1024 zeros).1

/-- The arguments: the masks' `byval` struct with a pointer to offset 0 of block 1 and its
layout fields zero, and the count 3 (`Int32(num_lines)`). -/
def args3 : List Val :=
  [.agg [.ptr ⟨1, 0⟩, .agg [.agg [.bits 64 0], .agg [.agg []]]], .bits 32 3]

/-- **A caller of the footprint**: `args3` and `mem3` meet every field of
`Kernels.cumsumClear_safe.foot.Pre`: `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the
kernel, and `mem3`'s `Mem.FreeAbove` (one allocation from the empty memory,
`Mem.alloc_freeAbove`). -/
theorem pre3 :
    Kernels.cumsumClear_safe.foot.Pre Kernels.cumsumClear.fn_0 Kernels.cumsumClear.prog.layout
      args3 mem3 :=
  Kernel.Foot.pre?_sound (Mem.alloc_freeAbove Mem.empty_freeAbove _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- **The test's launch**: one block of 128 threads is valid and passes the footprint's launch
test, and the start accepts it with `args3` and `mem3` (`Kernel.Foot.Pre.start` at `pre3`, for
every address choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 128 1).Valid ∧
      Kernels.cumsumClear_safe.foot.launch (launch2 1 1 128 1) = true ∧
      ∃ g c, Grid.start Kernels.cumsumClear.prog Kernels.cumsumClear.fn_0 (launch2 1 1 128 1)
        args3 mem3 ch oracle = .ok (g, c) :=
  have hL : Kernels.cumsumClear_safe.foot.launch (launch2 1 1 128 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.cumsumClear_safe.foot_eq hL pre3 rfl
      (fun g hg => by
        rw [show Kernels.cumsumClear.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.cumsumClear_safe` has a caller**: at the test's launch (`test_launch`), `args3`
and `mem3` (`pre3`), at every admission. A test of the family at this one launch, arguments and
memory, not a kernel theorem. -/
theorem safe3 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.cumsumClear.prog Kernels.cumsumClear.fn_0 (launch2 1 1 128 1) args3 mem3
      adm (fun m => some m.blocks) :=
  cumsumClear_safe (test_launch id (fun _ _ => 0)).2.1 pre3

/-- **A block past the kernel's limit is refused**: the footprint's launch test refuses one block
of 129 threads (the IR's `"nvvm.maxntid"="128"`, `Func.checkLaunch`). -/
theorem launch_129 : Kernels.cumsumClear_safe.foot.launch (launch2 1 1 129 1) = false := by
  decide +kernel

end MojoProofTest.CumsumFoot
