import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd
import MojoProofTest.FootGuard
import MojoProofTest.FootHalf

/-!
# A footprint whose buffer is read and written, and a caller at a launch

A kernel written by hand, not compiled (tests/foot/double_inplace.nvptx.ll): thread `i`, the
global index `ctaid.x * ntid.x + tid.x`, loads the buffer's `float` at cell `i` when `i < %1`
(`icmp slt` of `sext %1`), adds it to itself and stores the sum back to cell `i`. Its one buffer
is read and written, at the one extent `%1` times 4 bytes. `mojo_foot`
(MojoProof/Kernels/FootCmd.lean) proves its family: neither `Kernel.progOk` nor the command's own
tests read whether a buffer is both read and written.

* `ip_safe` (`mojo_foot`): `Kernel.Safe` at every launch of the footprint's launch test, every
  arguments and memory of its caller's side, every admission; `ip_safe.foot` and
  `ip_safe.foot_eq` the footprint `Kernel.footOf` gives at the kernel's paths, and `ip_safe.wit`
  its witness (the count 0, a writable buffer of no bytes).
* `ipF_rw`: the footprint's buffer is read and written, so the read-only test the footprint check
  had fails at it.
* `args7`, `mem7`: the count 7 and a writable buffer of 7 floats (28 bytes) holding 0 to 6;
  `pre7`: the caller's side there; `test_launch`: one block of 8 threads valid, of the launch
  test, and the start accepting it; `safe7`: `ip_safe` there. Threads 0 to 6 pass the guard, each
  reading and writing its own cell; thread 7 does not pass it.
* `pre7_ro`, `pre7_short`: the caller's side fails with the buffer read-only, and with a buffer of
  6 floats.
* The refused neighbour: a load at cell `i + 1` instead of `i`. Its read is at the bound of
  `i + 1` under the guard and its write at `%1` times 4 bytes, and `Kernel.addBuf` joins one
  parameter's accesses at one extent only, so `Kernel.footOf` gives no footprint.
* The mutant: the store's value `poison` instead of the sum, which `Kernel.footOf` refuses (a
  stored value is to be defined, `Kernel.pathStores`).

One program (this hand-written IR), every launch; the caller is one launch, arguments and memory.
The module imports MojoProof.Kernels.Vadd and sets `mojo_kernel.share`, so that the intrinsics'
declarations and the guard's exit block are vector_addition's, not definitions of the same values
again.
-/

namespace MojoProofTest.FootInPlace

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard

set_option mojo_import.root "tests/foot" in
mojo_import "double_inplace.nvptx.ll" as ip

set_option mojo_kernel.share true in
mojo_foot ip_safe := ip.prog ip.fn_0

-- The footprint: the one buffer read and written at the guard's count, `%1` times 4 bytes.
#guard ip_safe.foot.bufs ==
  [{ param := 0, extent := .mul (.word 1) (.const 4), align := 4, reads := true, writes := true,
     space := 0, inv := false }]
#guard ip_safe.foot.scalars == [{ param := 1, width := 32, bound := 2 ^ 31 }]

/-- **The footprint's buffer is read and written**: the test that no buffer is both fails at
`ip_safe.foot`. By evaluation. -/
theorem ipF_rw : (ip_safe.foot.bufs.all fun e => !(e.reads && e.writes)) = false := by
  decide +kernel

/-- The arguments: the buffer at block 1 (`MojoProofTest.FootHalf.buf`, its layout field zero)
and the count 7. -/
def args7 : List Val := [MojoProofTest.FootHalf.buf 1, Witness.int 32 7]

/-- The caller's memory: a writable buffer of 7 cells of 4 bytes holding 0 to 6 (28 bytes),
block 1 (`Witness.mem`). -/
def mem7 : Mem := Witness.mem ip.prog.layout [(4, List.range 7)] [false]

/-- **A caller of the footprint**: `args7` and `mem7` meet every field of `ip_safe.foot.Pre`:
`Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the kernel. -/
theorem pre7 : ip_safe.foot.Pre ip.fn_0 ip.prog.layout args7 mem7 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of 8 threads is valid and passes the footprint's launch test, and
the start accepts it with `args7` and `mem7` (`Kernel.Foot.Pre.start` at `pre7`, for every address
choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 8 1).Valid ∧ ip_safe.foot.launch (launch2 1 1 8 1) = true ∧
      ∃ g c, Grid.start ip.prog ip.fn_0 (launch2 1 1 8 1) args7 mem7 ch oracle = .ok (g, c) :=
  have hL : ip_safe.foot.launch (launch2 1 1 8 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start ip_safe.foot_eq hL pre7 rfl
      (fun g hg => by rw [show ip.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`ip_safe` has a caller whose threads read and write one buffer**: at `test_launch`'s
launch, `args7` and `mem7` (`pre7`), at every admission. A test at this one launch, arguments
and memory. -/
theorem safe7 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe ip.prog ip.fn_0 (launch2 1 1 8 1) args7 mem7 adm (fun m => some m.blocks) :=
  ip_safe (test_launch id (fun _ _ => 0)).2.1 pre7

/-- **A written buffer is writable**: with the buffer read-only the test of the caller's side
fails. -/
theorem pre7_ro :
    ip_safe.foot.pre? ip.fn_0 ip.prog.layout args7
      (Witness.mem ip.prog.layout [(4, List.range 7)] [true]) = false := by
  decide +kernel

/-- **The extent is the count's**: with a buffer of 6 floats (24 bytes) the test of the caller's
side fails, the access of thread 6 at cell 6 being past it. -/
theorem pre7_short :
    ip_safe.foot.pre? ip.fn_0 ip.prog.layout args7
      (Witness.mem ip.prog.layout [(4, List.range 6)] [false]) = false := by
  decide +kernel

/-- The kernel's IR, the file `ip` is imported from. -/
def ipText : String := include_str "../tests/foot/double_inplace.nvptx.ll"

/-- The load of cell `i` (`%16`, the `getelementptr` at the global index `%12`). -/
def loadAt : String := "%17 = load float, ptr %16, align 4"

/-- The store of the sum to cell `i`. -/
def storeAt : String := "store float %18, ptr %16"

#guard (ipText.splitOn loadAt).length == 2
#guard (ipText.splitOn storeAt).length == 2

-- The control: the text's paths are `ip_safe.paths`, and `footOf` accepts them with
-- `ip_safe.foot`'s buffers.
#guard match textPaths ipText with
  | some (P, fn, ps) =>
    ps == ip_safe.paths &&
      (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => F.bufs) == some ip_safe.foot.bufs
  | none => false

-- The neighbour: the load of cell `i + 1`. The path checker accepts its paths and
-- `Kernel.pathAccs` its accesses, a read at the bound of `i + 1` and a write at `%1 * 4`;
-- `Kernel.addBuf` refuses the two extents of the one parameter, and `footOf` with it.
#guard match textPaths (ipText.replace loadAt
    "%n = add i64 %12, 1\n  %g = getelementptr inbounds float, ptr %4, i64 %n\n  \
    %17 = load float, ptr %g, align 4") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).any (fun accs =>
          (accs.flatten.map fun (x : Kernel.FootBuf × Option Kernel.FootScalar) =>
            x.1.extent).eraseDups.length == 2) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `poison` stored instead of the sum. The path checker accepts its paths and
-- `Kernel.pathAccs` its accesses; `Kernel.pathStores` refuses the stored value, and `footOf`
-- with it.
#guard match textPaths (ipText.replace storeAt "store float poison, ptr %16") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathStores P fn (p.length + 1) [1] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

end MojoProofTest.FootInPlace
