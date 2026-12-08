import MojoProof.Kernels.SetBufFoot
import MojoProof.Kernels.Witness

/-!
# A caller of MLA's buffer-lengths reset at one thread

`Kernels.setBuf_safe.foot`'s caller's side (`Kernel.Foot.Pre`, MojoProof/Kernels/SetBufFoot.lean)
at concrete arguments and memory, at the source's launch of one block of one thread, so that the
family's premises have an instance there. These are tests of the family at one launch, arguments
and memory, not kernel theorems: the kernel theorem is `Kernels.setBuf_safe`, at every launch of
its footprint's launch test.

* `mem1`: one global writable block, block 1, of one 4-byte word, 7, at address 16
  (`Witness.mem`).
* `args1`: the buffer struct `{ ptr, { { {} }, { {} } } }` with the pointer to offset 0 of
  block 1.
* `pre1`: the caller's side at them, by `Kernel.Foot.pre?_sound` and the test `pre?` evaluated;
  `launch1`: the launch valid, of the footprint's launch test, and the start accepting it
  (`Kernel.Foot.Pre.start`); `safe1`: the family there.
* `launch_two`: the launch test refuses one block of two threads and two blocks of one thread,
  since every thread would store to the same word.
-/

namespace MojoProofTest.SetBufFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- The caller's memory: one global writable block of one 4-byte little-endian word, 7. -/
def mem1 : Mem := Witness.mem Kernels.setBuf.prog.layout [(4, [7])]

/-- The argument: the buffer struct, its pointer to offset 0 of block 1. -/
def args1 : List Val := [.agg [.ptr ⟨1, 0⟩, .agg [.agg [.agg []], .agg [.agg []]]]]

/-- **A caller of the footprint**: `args1` and `mem1` meet every field of
`Kernels.setBuf_safe.foot.Pre`, by `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the
kernel, and `Witness.mem_free`. -/
theorem pre1 : Kernels.setBuf_safe.foot.Pre Kernels.setBuf.fn_0 Kernels.setBuf.prog.layout
    args1 mem1 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of one thread is valid and passes the footprint's launch test, and
the start accepts it with `args1` and `mem1` (`Kernel.Foot.Pre.start` at `pre1`, for every
address choice `ch` and oracle; the module has no global). -/
theorem launch1 (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 1 1).Valid ∧
      Kernels.setBuf_safe.foot.launch (launch2 1 1 1 1) = true ∧
      ∃ g c, Grid.start Kernels.setBuf.prog Kernels.setBuf.fn_0 (launch2 1 1 1 1)
        args1 mem1 ch oracle = .ok (g, c) :=
  have hL : Kernels.setBuf_safe.foot.launch (launch2 1 1 1 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.setBuf_safe.foot_eq hL pre1 rfl
      (fun g hg => by
        rw [show Kernels.setBuf.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.setBuf_safe` has a caller**: at `launch1`'s launch, `args1` and `mem1` (`pre1`),
at every admission. A test of the family at this one launch, not a kernel theorem. -/
theorem safe1 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.setBuf.prog Kernels.setBuf.fn_0 (launch2 1 1 1 1) args1 mem1
      adm (fun m => some m.blocks) :=
  setBuf_safe (launch1 id (fun _ _ => 0)).2.1 pre1

/-- **A launch of two threads is refused**: the footprint's launch test refuses one block of two
threads and two blocks of one thread (`Kernel.footOf_one_written`: the kernel's store is at the
buffer's base). -/
theorem launch_two : Kernels.setBuf_safe.foot.launch (launch2 1 1 2 1) = false ∧
    Kernels.setBuf_safe.foot.launch (launch2 2 1 1 1) = false := by
  decide +kernel

/-- The footprint: the buffer (parameter 0) written at element 0, one 4-byte word, 4-byte
aligned, in the generic space; no scalar. -/
example : (Kernels.setBuf_safe.foot.bufs.map (fun e => (e.param, e.extent.eval [], e.align,
    e.reads, e.writes, e.space, e.inv, e.xor)) ==
      [((0 : Nat), (4 : Nat), (4 : Nat), false, true, (0 : Nat), false, (none : Option Nat))] &&
    Kernels.setBuf_safe.foot.scalars.isEmpty) = true := by
  decide +kernel

end MojoProofTest.SetBufFoot
