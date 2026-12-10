import MojoProof.Kernels.Unlock
import MojoProofTest.RepeatFoot

/-!
# repeat_interleave's emit kernel at memories with every block writable

At 86946cd7 `mojo_safe` stated two tests of `_repeat_interleave_emit_kernel`
(max/kernels/src/nn/repeat_interleave.mojo:231) at memories with every block writable
(`Witness.mem` with no read-only list): MojoProofTest.RepeatEmit's k.safe_at, at one block of
256 threads, and MojoProofTest.HelpWanted.RepeatEmit's k.safe_at, at one block of 6 threads. The
footprint theorem `Kernels.repeat_safe` asks the input's and the map's blocks read-only
(`Kernel.Foot.Pre`), and its tests (MojoProofTest/RepeatFoot.lean) state the two launches at
memories whose blocks 1 and 3 are read-only. Here each statement is restated at its text at
86946cd7 (`emit_safe_at`, `six_safe_at`) and proved from the read-only one
(`MojoProofTest.RepeatFoot.rSafe` and `MojoProofTest.RepeatFoot.sixSafe`) by
`Kernel.Safe.unlock_blocks` (MojoProof/Kernels/Unlock.lean): the memory with blocks 1 and 3
unlocked is the memory with every block writable (`mem_unlock3`, by `mem_unlock` and
`mem_clear`).

HelpWanted's `k.safe` at 86946cd7 is not restated: it was `Kernel.safe_of_admits` at the
kernel's walks, safety at the admission the kernel evaluates at each memory, which holds at every
memory whatever its flags.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels

namespace MojoProofTest.RepeatRw

/-- A buffer struct `{ ptr, { { {} }, { {} } } }` of block `b` (as at 86946cd7). -/
def buf0 (b : Nat) : Val := .agg [Witness.ptr b, .agg [.agg [.agg []], .agg [.agg []]]]

/-- The read-only flags of buffers numbered from `n`, each cleared at a number of `B`. -/
def clearRo (B : List Nat) : Nat → List Bool → List Bool
  | _, [] => []
  | n, r :: ro => (r && !B.contains n) :: clearRo B (n + 1) ro

/-- Unlocking the buffers' memory is allocating them on the unlocked memory, each flag cleared
at its number (`clearRo`). -/
theorem allocAll_unlock (B : List Nat) (l : Layout) :
    ∀ (m : Mem) (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      (Witness.allocAll l m a bs ro al).unlock B =
        Witness.allocAll l (m.unlock B) a bs (clearRo B m.next ro) al
  | _, _, [], _, _ => rfl
  | m, a, (w, xs) :: bs, ro, al => by
    have e := allocAll_unlock B l (m.alloc l 1 (w * xs.length) 16 true (ro.headD false) .all
      (Layout.roundUp a (al.headD 1)) (Layout.roundUp a (al.headD 1))
      (xs.flatMap (leBytes w))).1 (Layout.roundUp a (al.headD 1) + (w * xs.length + 15) / 16) bs
      ro.tail al.tail
    rw [Mem.unlock_alloc] at e
    cases ro <;> exact e

/-- The buffers' memory with every read-only flag `false` is the one with no read-only list. -/
theorem allocAll_clear (l : Layout) :
    ∀ (m : Mem) (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      Witness.allocAll l m a bs (ro.map fun _ => false) al = Witness.allocAll l m a bs [] al
  | _, _, [], _, _ => rfl
  | _, _, (_, _) :: _, [], _ => rfl
  | _, _, (_, _) :: bs, _ :: ro, al => allocAll_clear l _ _ bs ro al.tail

/-- **`Witness.mem` with the read-only list cleared is `Witness.mem` with none**, for every
layout, list of buffers, read-only list and slot counts. -/
theorem mem_clear (l : Layout) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat) :
    Witness.mem l bs (ro.map fun _ => false) al = Witness.mem l bs [] al :=
  allocAll_clear l {} 1 bs ro al

/-- The buffers' memory unlocked at `B` is the buffers' memory with each flag cleared at its
number, from 1. -/
theorem mem_unlock (B : List Nat) (l : Layout) (bs : List (Nat × List Nat)) (ro : List Bool)
    (al : List Nat) : (Witness.mem l bs ro al).unlock B = Witness.mem l bs (clearRo B 1 ro) al :=
  allocAll_unlock B l {} 1 bs ro al

/-- Three buffers, the first and the third read-only, unlocked at 1 and 3, are the three buffers
with every block writable. -/
theorem mem_unlock3 (l : Layout) (b₁ b₂ b₃ : Nat × List Nat) :
    (Witness.mem l [b₁, b₂, b₃] [true, false, true]).unlock [1, 3] =
      Witness.mem l [b₁, b₂, b₃] := by
  rw [mem_unlock, show clearRo [1, 3] 1 [true, false, true] = [true, false, true].map
    (fun _ => false) by decide, mem_clear]

/-- Blocks 1 and 3 are below the `next` of three buffers' memory. -/
theorem below3 (l : Layout) (b₁ b₂ b₃ : Nat × List Nat) (ro : List Bool) :
    ∀ b ∈ [1, 3], b < (Witness.mem l [b₁, b₂, b₃] ro).next := by
  intro b hb
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
  simp only [Witness.mem_next, List.length_cons, List.length_nil]
  omega

/-- **MojoProofTest.RepeatEmit's `k.safe_at` at 86946cd7**: the emit kernel at one block of 256
threads, at a memory with every block writable, at the address choice `Kernel.SepChoice` and the
oracle 0, from `rSafe` (blocks 1 and 3 read-only) by `Kernel.Safe.unlock_blocks`. -/
theorem emit_safe_at : Kernel.Safe Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0
    (launch2 1 1 256 1)
    [buf0 1, buf0 2, .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 5], .agg [.agg []]]],
      Witness.int 64 3, Witness.int 64 5, Witness.int 64 1, Witness.int 64 1]
    (Witness.mem Kernels.repeatEmit.prog.layout
      [(4, [1092616192, 1101004800, 1106247680]), (4, List.replicate 5 0), (4, [0, 0, 2, 2, 2])])
    (fun ch' ω' => ch' = Kernel.SepChoice ∧ ω' = (fun _ _ => 0)) (fun m => some m.blocks) := by
  rw [← mem_unlock3]
  exact Kernel.Safe.unlock_blocks (below3 _ _ _ _ _) (MojoProofTest.RepeatFoot.rSafe _)

/-- info: 'MojoProofTest.RepeatRw.emit_safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms emit_safe_at

/-- **MojoProofTest.HelpWanted.RepeatEmit's `k.safe_at` at 86946cd7**: the 6-thread launch at a
memory with every block writable, at the address choice `Kernel.SepChoice` and the oracle 0, from
`MojoProofTest.RepeatFoot.sixSafe` (blocks 1 and 3 read-only) by `Kernel.Safe.unlock_blocks`. -/
theorem six_safe_at : Kernel.Safe Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0
    (launch2 1 1 6 1)
    [buf0 1, buf0 2, .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 3], .agg [.agg []]]],
      Witness.int 64 2, Witness.int 64 3, Witness.int 64 1, Witness.int 64 2]
    (Witness.mem Kernels.repeatEmit.prog.layout
      [(4, List.range 4), (4, List.replicate 6 0), (4, [0, 1, 1])])
    (fun ch' ω' => ch' = Kernel.SepChoice ∧ ω' = (fun _ _ => 0)) (fun m => some m.blocks) := by
  rw [← mem_unlock3]
  exact Kernel.Safe.unlock_blocks (below3 _ _ _ _ _) MojoProofTest.RepeatFoot.sixSafe

/-- info: 'MojoProofTest.RepeatRw.six_safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms six_safe_at

end MojoProofTest.RepeatRw
