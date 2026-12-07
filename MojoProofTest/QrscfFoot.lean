import MojoProof.Kernels.QrscfFoot

/-!
# A caller of conv3d's QRSCF filter transpose at its test's launch

`Kernels.qrscfNk_safe.foot`'s caller's side (`Kernel.Foot.Pre`, MojoProof/Kernels/QrscfFoot.lean)
at concrete arguments and memory, at the launch Modular's
max/kernels/src/nn/conv/gpu/im2col_matmul_3d.mojo (commit 483e1348, lines 380-409) makes for the
test max/kernels/test/gpu/nn/test_conv_gpu.mojo's `bfloat16` filter of shape
`[3, 1, 1, 192, 384]` (QRSCF), so that `Kernels.qrscfNk_safe`'s premises have an instance there.
These are tests of the family at one launch, arguments and memory, not kernel theorems: the
kernel theorem is `Kernels.qrscfNk_safe`, at every launch of its footprint's launch test.

* The launch: the source takes `filter_size = filter.num_elements()` (line 380), here
  `3 * 1 * 1 * 192 * 384 = 221,184`, and launches the kernel with `block_dim = 256`
  (transpose_block, line 383) and `grid_dim = ceildiv(221184, 256) = 864` (line 384; lines
  398-409, the QRSCF branch): `launch2 864 1 256 1`, 221,184 threads, one per filter element.
  The launch attribute `pdl_launch_attributes(PDLLevel.ON)` (line 408) is not modeled.
* `qArgs`: the filter's `byval` struct (`filter.as_imm()`, its layout all static, so no runtime
  field) at block 1, and the destination filter_nk_buf (line 381) at block 2.
* `qMem`: `Witness.mem` at two global blocks (space 1) of 442,368 bytes each (221,184 `bfloat`s),
  every byte 0, live, owned by every thread, block 1 (the filter) read-only at address 16 and
  block 2 (the destination) writable at address 442,384. The bytes are zeros, not the test's
  data: the test's filter holds its own values, and the source creates the destination on the
  device (enqueue_create_buffer, line 381) without writing it. Of the bytes, the family's
  caller's side asks that the extent of each buffer a path reads hold data (`Kernel.Foot.Pre`'s
  field `data`, MojoProof/Kernels/FootPre.lean: neither `undef` nor `poison` nor a pointer's
  byte) and that a pointer's byte in a block name a block below `next` (its field `closed`,
  `Mem.Closed`'s field `bytes`), not their values, and `qPre` below proves both without
  inspecting a byte (`Kernel.Foot.pre?_of_data`, from the blocks' sizes), so zero bytes serve as
  the test's would.
* `qPre`: the caller's side at them, by `Kernel.Foot.pre?_sound` and `Kernel.Foot.pre?_of_data`
  (MojoProof/Kernels/WitnessPre.lean), the rest evaluated without reading a byte;
  `test_launch`: the launch valid, of the footprint's launch test, and the start accepting it
  (`Kernel.Foot.Pre.start`: `Grid.start` returns a grid); `qSafe`: `Kernels.qrscfNk_safe` there.
-/

namespace MojoProofTest.QrscfFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- The arguments: the filter's `byval` struct with a pointer to offset 0 of block 1 and its
layout's two empty tuples of five static dimensions, and a pointer to offset 0 of block 2 (the
destination). -/
def qArgs : List Val :=
  [.agg [Witness.ptr 1, .agg [.agg [.agg [], .agg [], .agg [], .agg [], .agg []],
      .agg [.agg [], .agg [], .agg [], .agg [], .agg []]]],
   Witness.ptr 2]

/-- The caller's memory: `Witness.mem` at two global blocks of 442,368 zero bytes (each one cell
of that many bytes holding 0), block 1 (the filter) read-only at address 16 and block 2 (the
destination) writable at address 442,384. Zeros, not the test's data. -/
def qMem : Mem :=
  Witness.mem Kernels.qrscfNk.prog.layout [(442368, [0]), (442368, [0])] [true, false]

/-- **A caller of the footprint**: `qArgs` and `qMem` meet every field of
`Kernels.qrscfNk_safe.foot.Pre`: `Kernel.Foot.pre?_sound` at `pre?`, which
`Kernel.Foot.pre?_of_data` gives without the memory's bytes, the rest evaluated by the kernel, and
`qMem`'s `Mem.FreeAbove` (`Witness.mem_free`). -/
theorem qPre :
    Kernels.qrscfNk_safe.foot.Pre Kernels.qrscfNk.fn_0 Kernels.qrscfNk.prog.layout qArgs qMem :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _)
    ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
      (Witness.mem_zero _ _)).trans (by decide +kernel))

/-- **The test's launch**: 864 blocks of 256 threads are valid and pass the footprint's launch
test, and the start accepts them with `qArgs` and `qMem` (`Kernel.Foot.Pre.start` at `qPre`, for
every address choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 864 1 256 1).Valid ∧
      Kernels.qrscfNk_safe.foot.launch (launch2 864 1 256 1) = true ∧
      ∃ g c, Grid.start Kernels.qrscfNk.prog Kernels.qrscfNk.fn_0 (launch2 864 1 256 1)
        qArgs qMem ch oracle = .ok (g, c) :=
  have hL : Kernels.qrscfNk_safe.foot.launch (launch2 864 1 256 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.qrscfNk_safe.foot_eq hL qPre rfl
      (fun g hg => by
        rw [show Kernels.qrscfNk.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.qrscfNk_safe` has a caller at its test's launch**: at 864 blocks of 256 threads
(`test_launch`), `qArgs` and `qMem` (`qPre`), at every admission. A test of the family at this one
launch, arguments and memory, not a kernel theorem. -/
theorem qSafe (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.qrscfNk.prog Kernels.qrscfNk.fn_0 (launch2 864 1 256 1) qArgs qMem
      adm (fun m => some m.blocks) :=
  qrscfNk_safe (test_launch id (fun _ _ => 0)).2.1 qPre

end MojoProofTest.QrscfFoot
