import MojoProof.Kernels.FootCmd
import MojoProofTest.FootHalf

/-!
# A footprint read at an `xor` of a bounded index, and a caller at a launch that reads

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at a kernel written by hand, not compiled
(tests/foot/half_xor.nvptx.ll): tests/foot/half_copy.nvptx.ll (MojoProofTest/FootHalf.lean) with
the source read at cell `i xor 0` (`xor i64 %i, 0`) instead of `i / 2`, `i` the global index under
the guard `i < %2`. The bound of an `xor` (`Kernel.xorHi`, MojoProof/Kernels/FootIdxEval.lean)
whose operand names an argument is the sum of its operands' bounds, here `(%2 - 1) + 0`, with no
obligation of its own, so the source's extent is `Kernel.idxCnt` of that bound times 4 bytes and
a caller meets it.

* `xor_safe`: `Kernel.Safe` at every launch of its footprint's launch test, every arguments and
  memory of its caller's side, every admission.
* `mem7`, with FootHalf's `args7` (the source at block 1, the destination at block 2, the count
  7): a source of 7 floats (28 bytes, read-only) and a destination of 7 floats; `pre7`: the
  caller's side there, by `Kernel.Foot.pre?_sound` and the test `pre?` evaluated; `test_launch`:
  one block of 8 threads valid, of the launch test, and the start accepting it; `safe7`:
  `xor_safe` there. Threads 0 to 6 pass the guard and read cells 0 to 6.
* `launch_eq`: the launch test is `Kernel.launchOf`, the kernel accessing no buffer's base.
* `pre7_short`: the caller's side fails with a source of 6 floats: the extent is the bound's.

One program (this hand-written IR), every launch; the caller is one launch, arguments and memory.
The module imports MojoProofTest/FootHalf.lean (its arguments `args7`) and sets
`mojo_kernel.share`, so that the blocks and declarations equal to half_copy's and
vector_addition's are those modules' definitions.
-/

namespace MojoProofTest.FootXorIdx

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootHalf (args7)

set_option mojo_import.root "tests/foot" in
mojo_import "half_xor.nvptx.ll" as hx

set_option mojo_kernel.share true in
mojo_foot xor_safe := hx.prog hx.fn_0

-- The footprint: the source read at the bound `(%2 - 1) + 0` (`Kernel.xorHi` of the guard's
-- bound and the literal; `Kernel.idxCnt`, the guard's obligations `%2 < 2 ^ 31` and
-- `%2 < 2 ^ 64`), the destination written at the guard's count.
#guard xor_safe.foot.bufs ==
  [{ param := 0, align := 4, reads := true, writes := false, space := 0, inv := true,
     extent := .mul (Kernel.idxCnt ⟨.add (.sub (.word 2) (.const 1)) (.const 0), 64, false,
       [(.word 2, 31), (.word 2, 64)]⟩) (.const 4) },
   { param := 1, extent := .mul (.word 2) (.const 4), align := 4, reads := false, writes := true,
     space := 0, inv := false }]
#guard xor_safe.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]

/-- The caller's memory: a read-only source of 7 cells of 4 bytes holding 0 to 6 (28 bytes) and
a writable destination of 7 cells 0 (28 bytes), blocks 1 and 2 (`Witness.mem`). -/
def mem7 : Mem :=
  Witness.mem hx.prog.layout [(4, List.range 7), (4, List.replicate 7 0)] [true, false]

/-- **A caller of the footprint**: `args7` and `mem7` meet every field of
`xor_safe.foot.Pre`: `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the kernel. -/
theorem pre7 : xor_safe.foot.Pre hx.fn_0 hx.prog.layout args7 mem7 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of 8 threads is valid and passes the footprint's launch test, and
the start accepts it with `args7` and `mem7` (`Kernel.Foot.Pre.start` at `pre7`, for every address
choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 8 1).Valid ∧ xor_safe.foot.launch (launch2 1 1 8 1) = true ∧
      ∃ g c, Grid.start hx.prog hx.fn_0 (launch2 1 1 8 1) args7 mem7 ch oracle = .ok (g, c) :=
  have hL : xor_safe.foot.launch (launch2 1 1 8 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start xor_safe.foot_eq hL pre7 rfl
      (fun g hg => by rw [show hx.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **The launch test is the kernel's launch check** (`Kernel.footOf_launch_eq`): no path of
the kernel loads or stores at a buffer's base, so the one-thread test asks nothing, at every
launch. -/
theorem launch_eq (L : Launch) : xor_safe.foot.launch L = Kernel.launchOf hx.prog hx.fn_0 L :=
  Kernel.footOf_launch_eq xor_safe.foot_eq (by decide +kernel) L

/-- **`xor_safe` has a caller whose threads read**: at `test_launch`'s launch, `args7` and
`mem7` (`pre7`), at every admission. A test at this one launch, arguments and memory. -/
theorem safe7 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe hx.prog hx.fn_0 (launch2 1 1 8 1) args7 mem7 adm (fun m => some m.blocks) :=
  xor_safe (test_launch id (fun _ _ => 0)).2.1 pre7

/-- **The source's extent is the bound's**: with a source of 6 floats (24 bytes) the test of the
caller's side fails, the read of thread 6 at cell 6 being past it. -/
theorem pre7_short :
    xor_safe.foot.pre? hx.fn_0 hx.prog.layout args7
      (Witness.mem hx.prog.layout [(4, List.range 6), (4, List.replicate 7 0)] [true, false]) =
      false := by
  decide +kernel

end MojoProofTest.FootXorIdx
