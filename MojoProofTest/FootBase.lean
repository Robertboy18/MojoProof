import MojoProof.Kernels.CumsumFoot
import MojoProofTest.FootHalf

/-!
# A footprint read at a read-only buffer's base, and a caller at a launch of eight threads

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at a kernel written by hand, not compiled
(tests/foot/base_bcast.nvptx.ll): thread `i`, the global index `ctaid.x * ntid.x + tid.x`, copies
the source's `float` at its base (a `load` through the buffer's pointer itself, no index) to the
destination's cell `i` when `i < %2` (`icmp slt` of `sext %2`). `Kernel.footOf` reads the load as
an access at the buffer's base (`Kernel.baseAcc`): element 0, extent one `float`, never written.
Its launch test asks one thread only when some path has an access at the base of a written
buffer whose extent is one element (`Kernel.footOf_one_written`; both tests of one buffer). Here
the one buffer of one element, the source, is never written, so every thread may read the
source's element 0 and the test passes a launch of many threads. The destination's extent is `%2`
times 4 bytes, written.

* `base_safe`: `Kernel.Safe` at every launch of its footprint's launch test, every arguments and
  memory of its caller's side, every admission.
* `args7` (MojoProofTest/FootHalf.lean's: the source at block 1, the destination at block 2,
  the count 7), `mem7`: a source of 1 float (4 bytes, read-only) and a destination of 7 floats
  (28 bytes); `pre7`: the caller's side there, by `Kernel.Foot.pre?_sound` and the test
  `pre?` evaluated; `test_launch`: one block of 8 threads valid, of the launch test, and the start
  accepting it; `safe7`: `base_safe` there. Threads 0 to 6 pass the guard and read cell 0; thread
  7 does not pass it.
* `base_many`: a path has an access at a buffer's base, and the launch test passes 8 threads.
* `launch_1025`: the launch test refuses a block of 1025 threads (`Kernel.launchOf`).
* `pre7_empty`: the caller's side fails with a source of no float: the extent is one element.
* `lit1_many`: tests/foot/base_lit1.nvptx.ll, the same kernel with the guard `i < 1` (a
  literal): the destination, written, has one element but no access at its base, the source an
  access at its base but no write, and the launch test passes 8 threads (only thread 0 passes the
  guard).
* `dsx_safe`: tests/foot/dead_sext.nvptx.ll, base_lit1 with a dead `sext` of `%2`, a node no
  effect, condition or store reads. A cast faults on `undef` (`intCast`), and the block runs
  every node, so `%2` must be a defined word: `Kernel.bitWords` makes the parameter a cast reads
  a footprint word (`Kernel.Foot.words`), its argument a word of its width of any value, and
  `mojo_foot` proves the kernel. The caller's side passes at `%2 = 2 ^ 31` (`preWhy`).

One program (this hand-written IR), every launch; the caller is one launch, arguments and memory.
The module imports MojoProofTest/FootHalf.lean (and so MojoProof.Kernels.Vadd) and
MojoProof.Kernels.CumsumFoot and sets `mojo_kernel.share`, so that the intrinsics' declarations
and the guard's exit block are vector_addition's, and base_lit1's exit block (label 20, no
statement, `ret void`) is block 3 of `Kernels.cumsumClear`'s function, not definitions of the same
values again.
-/

namespace MojoProofTest.FootBase

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootHalf (args7)

set_option mojo_import.root "tests/foot" in
mojo_import "base_bcast.nvptx.ll" as bcast

set_option mojo_kernel.share true in
mojo_foot base_safe := bcast.prog bcast.fn_0

-- The footprint: the source read at its base (extent one 4-byte element, `!invariant.load`), the
-- destination written at the guard's count.
#guard base_safe.foot.bufs ==
  [{ param := 0, extent := .mul (.const 1) (.const 4), align := 4, reads := true,
     writes := false, space := 0, inv := true },
   { param := 1, extent := .mul (.word 2) (.const 4), align := 4, reads := false, writes := true,
     space := 0, inv := false }]
#guard base_safe.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
-- No written buffer's extent is one element (`Kernel.unitExt`).
#guard !base_safe.foot.bufs.any fun e => e.writes && Kernel.unitExt e.extent

/-- **A base access with no written buffer of one element asks for no single thread**: a path of
`base_safe.paths` (the paths of `base_safe.foot_eq`) has an access at the source's base
(`Kernel.pathBase` at `Kernel.footOf`'s fuel), and the footprint's launch test passes one block of
8 threads. So the conclusion of `Kernel.footOf_one_written`, one thread, needs its premise of a
written buffer of one element. -/
theorem base_many :
    (∃ p ∈ base_safe.paths,
      Kernel.pathBase bcast.prog.layout bcast.fn_0 (p.length + 1) 0 [] p = true) ∧
    base_safe.foot.launch (launch2 1 1 8 1) = true ∧
    volume (launch2 1 1 8 1).grid * volume (launch2 1 1 8 1).block = 8 := by
  decide +kernel

/-- The caller's memory: a read-only source of one cell of 4 bytes holding 5 and a writable
destination of 7 cells 0 (28 bytes), blocks 1 and 2 (`Witness.mem`). -/
def mem7 : Mem :=
  Witness.mem bcast.prog.layout [(4, [5]), (4, List.replicate 7 0)] [true, false]

/-- **A caller of the footprint**: `args7` and `mem7` meet every field of
`base_safe.foot.Pre`: `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the kernel. -/
theorem pre7 : base_safe.foot.Pre bcast.fn_0 bcast.prog.layout args7 mem7 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of 8 threads is valid and passes the footprint's launch test, and
the start accepts it with `args7` and `mem7` (`Kernel.Foot.Pre.start` at `pre7`, for every address
choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 8 1).Valid ∧ base_safe.foot.launch (launch2 1 1 8 1) = true ∧
      ∃ g c, Grid.start bcast.prog bcast.fn_0 (launch2 1 1 8 1) args7 mem7 ch oracle =
        .ok (g, c) :=
  have hL : base_safe.foot.launch (launch2 1 1 8 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start base_safe.foot_eq hL pre7 rfl
      (fun g hg => by rw [show bcast.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`base_safe` has a caller whose threads share a read**: at `test_launch`'s launch, `args7`
and `mem7` (`pre7`), at every admission. A test at this one launch, arguments and memory. -/
theorem safe7 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe bcast.prog bcast.fn_0 (launch2 1 1 8 1) args7 mem7 adm (fun m => some m.blocks) :=
  base_safe (test_launch id (fun _ _ => 0)).2.1 pre7

/-- **A block past the hardware's limit is refused**: the footprint's launch test refuses one
block of 1025 threads. -/
theorem launch_1025 : base_safe.foot.launch (launch2 1 1 1025 1) = false := by
  decide +kernel

/-- **The source's extent is one element**: with a source of no float the test of the caller's
side fails, every thread's read at cell 0 being past it. -/
theorem pre7_empty :
    base_safe.foot.pre? bcast.fn_0 bcast.prog.layout args7
      (Witness.mem bcast.prog.layout [(4, []), (4, List.replicate 7 0)] [true, false]) =
      false := by
  decide +kernel

set_option mojo_import.root "tests/foot" in
mojo_import "base_lit1.nvptx.ll" as lit1

set_option mojo_kernel.share true in
mojo_foot lit1_safe := lit1.prog lit1.fn_0

-- The footprint: the source read at its base, the destination written at the literal count 1,
-- both of one element; the written one is accessed at no base.
#guard lit1_safe.foot.bufs.map (·.extent) ==
  [.mul (.const 1) (.const 4), .mul (.const 1) (.const 4)]
#guard lit1_safe.foot.bufs.map (·.writes) == [false, true]

/-- **A written buffer of one element accessed at no base asks for no single thread**: a path of
`lit1_safe.paths` has an access at the source's base and none at the destination's (parameter
1), the destination is written with one element, and the footprint's launch test passes one
block of 8 threads. A launch test that read the two apart, a base access on one buffer and a
written buffer of one element on another, would ask one thread here. -/
theorem lit1_many :
    (∃ p ∈ lit1_safe.paths,
      Kernel.pathBase lit1.prog.layout lit1.fn_0 (p.length + 1) 0 [] p = true) ∧
    (∀ p ∈ lit1_safe.paths,
      Kernel.pathBase lit1.prog.layout lit1.fn_0 (p.length + 1) 1 [] p = false) ∧
    lit1_safe.foot.launch (launch2 1 1 8 1) = true := by
  decide +kernel

-- The base test before it was tied to a buffer: a `load` or `store` whose pointer
-- `Kernel.bufParam` reads as some buffer's base is one `Kernel.effBase` accepts at some parameter.
example (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) {x : SEff} {lbl pc : Nat}
    {v p : SVal} (hx : x = .load lbl pc p ∨ x = .store lbl pc v p) :
    (∃ i, Kernel.effBase l fn fuel ctx i x = true) ↔
      (Kernel.bufParam l fn fuel ctx p).isSome = true := by
  rcases hx with rfl | rfl <;> simp [Kernel.effBase, Option.isSome_iff_exists]

set_option mojo_import.root "tests/foot" in
mojo_import "dead_sext.nvptx.ll" as dsx

set_option mojo_kernel.share true in
mojo_foot dsx_safe := dsx.prog dsx.fn_0

-- The dead `sext`'s parameter is a footprint word of 32 bits, and no scalar; the buffers are
-- lit1's.
#guard dsx_safe.foot.scalars == []
#guard dsx_safe.foot.words == [(2, 32)]
#guard dsx_safe.foot.bufs == lit1_safe.foot.bufs

-- The caller's side at the witness's memory passes at `%2 = 2 ^ 31` (`preWhy` names no conjunct
-- of `Kernel.Foot.pre?`): a word's argument is any word of its width. At 86946cd7 the parameter
-- was a scalar of bound `2 ^ 31` (`Kernel.bitScalars`), which refused it.
#guard match footWitness dsx_safe.foot dsx.prog.layout dsx.fn_0 with
  | .ok (args, bufs, ro, al) =>
    (preWhy dsx_safe.foot dsx.fn_0 dsx.prog.layout (args.set 2 (Witness.int 32 (2 ^ 31)))
      (dataView (Witness.mem dsx.prog.layout bufs ro al))).isNone
  | .error _ => false

end MojoProofTest.FootBase
