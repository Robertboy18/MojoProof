import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# A footprint read at a bounded index, and a caller at a launch that reads

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at a kernel written by hand, not compiled
(tests/foot/half_copy.nvptx.ll): thread `i`, the global index `ctaid.x * ntid.x + tid.x`, copies
the source's `float` at cell `i / 2` (`udiv i64 %i, 2`) to the destination's cell `i` when
`i < %2` (`icmp slt` of `sext %2`). The read's index is not the global index, so no guard bounds
it; `Kernel.accOf` reads it at its upper bound `Kernel.idxUb` under the guard, `(%2 - 1) / 2`, and
the source's extent is `Kernel.idxCnt` of that bound (the bound plus one, under `%2 < 2 ^ 31`)
times 4 bytes, never written (MojoProof/Kernels/FootIdx.lean, `Kernel.footOf_writes`). The
destination's extent is `%2` times 4 bytes, written.

* `half_safe`: `Kernel.Safe` at every launch of its footprint's launch test, every arguments and
  memory of its caller's side, every admission; `half_safe.wit` its witness (the count 0).
* `args7`, `mem7`: the count 7, a source of 4 floats (16 bytes, read-only) and a destination of
  7 floats (28 bytes); `pre7`: the caller's side there, by `Kernel.Foot.pre?_sound` and the test
  `pre?` evaluated; `test_launch`: one block of 8 threads valid, of the launch test, and the start
  accepting it; `safe7`: `half_safe` there. Threads 0 to 6 pass the guard and read cells 0 to 3,
  thread 6 the source's last (`6 / 2 = 3`); thread 7 does not pass it.
* `pre7_short`: the caller's side fails with a source of 3 floats: the extent is the bound's.

One program (this hand-written IR), every launch; the caller is one launch, arguments and memory.
The module imports MojoProof.Kernels.Vadd and sets `mojo_kernel.share`, so that the intrinsics'
declarations and the guard's exit block are vector_addition's (the three declarations of
`Kernels.vadd` and its block `Kernels.vadd.b3`), not definitions of the same values again.
-/

namespace MojoProofTest.FootHalf

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/foot" in
mojo_import "half_copy.nvptx.ll" as half

set_option mojo_kernel.share true in
mojo_foot half_safe := half.prog half.fn_0

-- The footprint: the source read at the bound `(%2 - 1) / 2` (`Kernel.idxCnt`, its obligations
-- `%2 < 2 ^ 31` and `%2 < 2 ^ 64`), the destination written at the guard's count.
#guard half_safe.foot.bufs ==
  [{ param := 0, align := 4, reads := true, writes := false, space := 0, inv := true,
     extent := .mul (Kernel.idxCnt ⟨.div (.sub (.word 2) (.const 1)) (.const 2), 64, false,
       [(.word 2, 31), (.word 2, 64)]⟩) (.const 4) },
   { param := 1, extent := .mul (.word 2) (.const 4), align := 4, reads := false, writes := true,
     space := 0, inv := false }]
#guard half_safe.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]

/-- A buffer struct of block `b` with its layout field zero (the kernel reads only its
pointer). -/
def buf (b : Nat) : Val :=
  .agg [Witness.ptr b, .agg [.agg [Witness.int 64 0], .agg [.agg []]]]

/-- The arguments: the source at block 1, the destination at block 2 and the count 7. -/
def args7 : List Val := [buf 1, buf 2, Witness.int 32 7]

/-- The caller's memory: a read-only source of 4 cells of 4 bytes holding 0 to 3 (16 bytes) and
a writable destination of 7 cells 0 (28 bytes), blocks 1 and 2 (`Witness.mem`). -/
def mem7 : Mem :=
  Witness.mem half.prog.layout [(4, List.range 4), (4, List.replicate 7 0)] [true, false]

/-- **A caller of the footprint**: `args7` and `mem7` meet every field of
`half_safe.foot.Pre`: `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the kernel. -/
theorem pre7 : half_safe.foot.Pre half.fn_0 half.prog.layout args7 mem7 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of 8 threads is valid and passes the footprint's launch test, and
the start accepts it with `args7` and `mem7` (`Kernel.Foot.Pre.start` at `pre7`, for every address
choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 8 1).Valid ∧ half_safe.foot.launch (launch2 1 1 8 1) = true ∧
      ∃ g c, Grid.start half.prog half.fn_0 (launch2 1 1 8 1) args7 mem7 ch oracle = .ok (g, c) :=
  have hL : half_safe.foot.launch (launch2 1 1 8 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start half_safe.foot_eq hL pre7 rfl
      (fun g hg => by rw [show half.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`half_safe` has a caller whose threads read**: at `test_launch`'s launch, `args7` and
`mem7` (`pre7`), at every admission. A test at this one launch, arguments and memory. -/
theorem safe7 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe half.prog half.fn_0 (launch2 1 1 8 1) args7 mem7 adm (fun m => some m.blocks) :=
  half_safe (test_launch id (fun _ _ => 0)).2.1 pre7

/-- **The source's extent is the bound's**: with a source of 3 floats (12 bytes) the test of the
caller's side fails, the read of thread 6 at cell 3 being past it. -/
theorem pre7_short :
    half_safe.foot.pre? half.fn_0 half.prog.layout args7
      (Witness.mem half.prog.layout [(4, List.range 3), (4, List.replicate 7 0)] [true, false]) =
      false := by
  decide +kernel

end MojoProofTest.FootHalf
