import MojoProof.Kernels.RepeatFoot
import MojoProofTest.RepeatRead

/-!
# A caller of repeat_interleave's emit kernel at its test's launch

`Kernels.repeat_safe.foot`'s caller's side (`Kernel.Foot.Pre`, MojoProof/Kernels/RepeatFoot.lean)
at concrete arguments and memory, at the launch that
max/kernels/test/gpu/nn/test_repeat_interleave_gpu.mojo's test_repeat_interleave_gpu_tensor_repeats
(commit 483e1348, :117-:158) makes, so that `Kernels.repeat_safe`'s premises have an instance
there, at a footprint with a map. These are tests of the family at one launch, arguments and
memory, not kernel theorems: the kernel theorem is `Kernels.repeat_safe`, at every launch of its
footprint's launch test.

The test's launch: the input `[10, 20, 30]` (`row_major[3]`), the repeats `[2, 0, 3]` (a buffer
of 3, so per-element repeats), axis 0 and an output of 5 (`row_major[5]`).
`_repeat_interleave_gpu` (repeat_interleave.mojo:289) collapses the shapes around the axis to
`[1, 3, 1]` and `[1, 5, 1]` (`_collapse_dims_around_axis`, :43; in_axis 3, out_axis 5), skips the
scalar-repeats branch (:336, 3 repeats), launches `_repeat_offset_map_kernel` (:392-:399), which
writes the offset map of out_axis `i32` cells, `[0, 0, 2, 2, 2]` at these repeats, and then the
emit kernel (:420-:436) at grid `ceildiv(1 * 5 * 1, 256)`, so 1, and block 256, with the input,
the output, the map (its one extent 5 a run-time value) and the `i64` arguments in_axis 3,
out_axis 5, outer 1 and inner 1. Threads 0 to 4 each store one output cell; threads 5 to 255
return. The IR file is this call's: the test file compiled by Mojo 1.3.0.dev2026112705 emits it
(the same bytes) and three other `float32` specializations of the kernel, and the test file cut to
this one test emits six kernel files, this file the only emit specialization among them (the
others: the offset map kernel and four `elementwise` kernels). Not here: the rank-2 call
test_repeat_interleave_gpu_tensor_repeats_axis1 (:161-:200), whose specialization (rank-2
layouts) is another file, the `int32` call (:211), and the map kernel.

* `foot_maps`: the footprint `Kernel.footOf` gives at the kernel's paths
  (`Kernels.repeat_safe.foot_eq`) has the one map `[(2, .word 3)]`, buffer 2's `i32` cells
  below parameter 3 (in_axis). So `Kernels.repeat_safe`'s proof reads the map's loads
  (`Kernel.Foot.load_maps`, MojoProof/Kernels/FootMaps.lean) at a footprint whose maps are not
  empty, and `rSafe` is its instance there.
* The launch: one block of 256 threads (`launch2 1 1 256 1`). The arguments: `riCall 3`
  (MojoProofTest/RepeatRead.lean), the input, the output and the map at blocks 1, 2 and 3,
  in_axis 3, out_axis 5, outer 1 and inner 1.
* `rMem`: `Witness.mem` at the input's three floats (the words of 10, 20 and 30), the output's
  five cells of 0 (the test does not initialize its device buffer, and the kernel reads none of
  its cells) and the map `[0, 0, 2, 2, 2]` (the map kernel's result, taken as this launch's
  memory; the map kernel's launch and the order of the two launches are not modeled), each a cell
  of 4 bytes, the input and the map read-only: the test's geometry and data in one modeled
  allocation, not its device addresses.
* `rPre`: the caller's side at them, by `Kernel.Foot.pre?_sound` and `Kernel.Foot.pre?_of_data`
  (MojoProof/Kernels/WitnessPre.lean), the rest, the map's cells among it, evaluated;
  `test_launch`: the launch valid, of the footprint's launch test, and the start accepting it
  (`Kernel.Foot.Pre.start`); `rSafe`: `Kernels.repeat_safe` there, at every admission, the
  separating address choice `Kernel.SepChoice` with the oracle 0 among them (an `example`).
* The map's field refuses: with a cell 3 at in_axis 3, or at in_axis 2, `Kernel.Foot.pre?` fails
  at the footprint and `preWhy` names the map (`rPre?`). With every block writable the buffers'
  field refuses: a buffer no path writes is read-only (`Mem.Buffer`), and `preWhy` names the
  map's buffer (parameter 2).
* An `example` at a second launch, one block of 6 threads, in_axis 2, out_axis 3, outer 1 and
  inner 2, the input `[0, 1, 2, 3]` (4 cells), an output of 6 cells and the map `[0, 1, 1]`,
  the input and the map read-only: `Kernels.repeat_safe` at its launch test and its caller's
  side, evaluated, at the address choice `Kernel.SepChoice` and the oracle 0.

`Kernel.Sound` at the relation `Kernel.Apart` (the blocks' addresses apart at that choice,
`Kernel.sound_apart`) is not here: it is an evaluated check at one choice, not a consequence of
`Kernels.repeat_safe`.
-/

namespace MojoProofTest.RepeatFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels
open MojoProofTest.RepeatRead (riCall)

/-- **The footprint of the kernel's paths has the one map `[(2, .word 3)]`**: `Kernel.footOf`
gives a footprint at the paths `Kernels.repeat_safe` reads, and its maps are buffer 2's entries
below parameter 3 (in_axis), not none. -/
theorem foot_maps : Kernels.repeat_safe.foot.maps = [(2, .word 3)] := by decide +kernel

/-- The caller's memory: `Witness.mem` at the input's three floats (the words of 10, 20 and 30)
in block 1, the output's five cells of 0 in block 2 and the cells `map` in block 3, each a cell
of 4 bytes, the input's and the map's blocks read-only. -/
def rMemAt (map : List Nat) : Mem :=
  Witness.mem Kernels.repeatEmit.prog.layout
    [(4, [1092616192, 1101004800, 1106247680]), (4, List.replicate 5 0), (4, map)]
    [true, false, true]

/-- The caller's memory at the test's map `[0, 0, 2, 2, 2]` (`rMemAt`). -/
def rMem : Mem := rMemAt [0, 0, 2, 2, 2]

/-- `Kernel.Foot.pre?` at the footprint and its first failing conjunct (`preWhy`), at the test's
arguments at in_axis `inAxis` (`riCall`) and the memory `rMemAt map`. -/
def rPre? (inAxis : Nat) (map : List Nat) : Bool × Option String :=
  (Kernels.repeat_safe.foot.pre? Kernels.repeatEmit.fn_0 Kernels.repeatEmit.prog.layout
      (riCall inAxis) (rMemAt map),
    preWhy Kernels.repeat_safe.foot Kernels.repeatEmit.fn_0 Kernels.repeatEmit.prog.layout
      (riCall inAxis) (rMemAt map))

-- At the test's map and in_axis 3 the caller's side passes; with a cell 3 at in_axis 3, or at
-- in_axis 2, the map's field fails, and `preWhy` names the map.
#guard rPre? 3 [0, 0, 2, 2, 2] == (true, none)
#guard [rPre? 3 [0, 0, 3, 2, 2], rPre? 2 [0, 0, 2, 2, 2]].all fun
  | (false, some w) => w.startsWith "the map of parameter a2"
  | _ => false

-- With every block writable (`Witness.mem` with no read-only block, otherwise `rMem`), the
-- buffers' field fails, and `preWhy` names the map's buffer: no path writes it, and `Mem.Buffer`
-- asks such a block to be read-only.
#guard
  let m := Witness.mem Kernels.repeatEmit.prog.layout
    [(4, [1092616192, 1101004800, 1106247680]), (4, List.replicate 5 0), (4, [0, 0, 2, 2, 2])]
  (Kernels.repeat_safe.foot.pre? Kernels.repeatEmit.fn_0 Kernels.repeatEmit.prog.layout
      (riCall 3) m,
    preWhy Kernels.repeat_safe.foot Kernels.repeatEmit.fn_0 Kernels.repeatEmit.prog.layout
      (riCall 3) m) == (false, some "the buffer of parameter a2 (Kernel.FootBuf.ok?)")

/-- **A caller of the footprint**: `riCall 3` and `rMem` meet every field of
`Kernels.repeat_safe.foot.Pre`, the map's among them: `Kernel.Foot.pre?_sound` at `pre?`, which
`Kernel.Foot.pre?_of_data` gives without the memory's data bytes but the maps' cells, the rest
evaluated by the kernel, and `rMem`'s `Mem.FreeAbove` (`Witness.mem_free`). -/
theorem rPre :
    Kernels.repeat_safe.foot.Pre Kernels.repeatEmit.fn_0 Kernels.repeatEmit.prog.layout
      (riCall 3) rMem :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _)
    ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
      (Witness.mem_zero _ _)).trans (by decide +kernel))

/-- **The test's launch**: one block of 256 threads is valid and passes the footprint's launch
test, and the start accepts it with `riCall 3` and `rMem` (`Kernel.Foot.Pre.start` at `rPre`, for
every address choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 256 1).Valid ∧
      Kernels.repeat_safe.foot.launch (launch2 1 1 256 1) = true ∧
      ∃ g c, Grid.start Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0 (launch2 1 1 256 1)
        (riCall 3) rMem ch oracle = .ok (g, c) :=
  have hL : Kernels.repeat_safe.foot.launch (launch2 1 1 256 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.repeat_safe.foot_eq hL rPre rfl
      (fun g hg => by
        rw [show Kernels.repeatEmit.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.repeat_safe` has a caller at its test's launch**: at one block of 256 threads
(`test_launch`), `riCall 3` and `rMem` (`rPre`), at every admission, at the footprint whose map is
`[(2, .word 3)]` (`foot_maps`). A test of the family at this one launch, arguments and memory, not
a kernel theorem. -/
theorem rSafe (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0 (launch2 1 1 256 1) (riCall 3)
      rMem adm (fun m => some m.blocks) :=
  repeat_safe (test_launch id (fun _ _ => 0)).2.1 rPre

/-- info: 'MojoProofTest.RepeatFoot.rSafe' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms rSafe

-- The test's launch at the separating address choice `Kernel.SepChoice` and the oracle 0
-- (MojoProofTest.RepeatEmit's `k.safe_at` at 86946cd7, there at a memory with every block
-- writable, which `Kernel.Foot.Pre` refuses): `rSafe` at that admission.
example : Kernel.Safe Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0 (launch2 1 1 256 1)
    (riCall 3) rMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0)
    (fun m => some m.blocks) :=
  rSafe _

/-- One block of 6 threads, in_axis 2, out_axis 3, outer 1 and inner 2, the input `[0, 1, 2, 3]`
in block 1, an output of 6 cells of 0 in block 2 and the map `[0, 1, 1]` in block 3, the input
and the map read-only (MojoProofTest.HelpWanted.RepeatEmit's `k.safe_at` at 86946cd7, there
with every block writable): `Kernels.repeat_safe` at the launch test and the caller's side,
evaluated (`Kernel.Foot.pre?_sound`, `Kernel.Foot.pre?_of_data`), at the address choice
`Kernel.SepChoice` and the oracle 0. A test of the family at one launch, arguments and memory,
not a kernel theorem. -/
theorem sixSafe : Kernel.Safe Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0 (launch2 1 1 6 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 3], .agg [.agg []]]],
      Witness.int 64 2, Witness.int 64 3, Witness.int 64 1, Witness.int 64 2]
    (Witness.mem Kernels.repeatEmit.prog.layout
      [(4, List.range 4), (4, List.replicate 6 0), (4, [0, 1, 1])] [true, false, true])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks) :=
  repeat_safe (by decide +kernel)
    (Kernel.Foot.pre?_sound (Witness.mem_free _ _)
      ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
        (Witness.mem_zero _ _)).trans (by decide +kernel)))

end MojoProofTest.RepeatFoot
