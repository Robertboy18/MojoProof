import MojoProof.Sem.CountBar

/-!
# CountBar: a counted barrier of two warps and a cluster barrier of three threads

`MojoProof.Sem.CountBar` (MojoProof/Sem/CountBar.lean) by evaluation and by its theorems: at
thread count 64, the first warp's arrival records itself and the second completes the phase, the
barrier then idle again; an arrival at another count in the same phase, a count of 48 (not a
multiple of the warp size) and a third warp past the count are refused; a cluster barrier of 3
threads completes at the third arrival; and for every run of warp arrivals that completes a
phase, the arrivals before it are `n / 32` warps at one count `n` (`CountBar.cta_wait_after`).
-/

namespace MojoProofTest.CountBar

open MojoProof.Sem

example : CountBar.run [(32, 64)] ⟨0, none⟩ = some ⟨0, some (64, 32)⟩ := by decide

example : CountBar.run [(32, 64), (32, 64)] ⟨0, none⟩ = some ⟨1, none⟩ := by decide

example : CountBar.run [(32, 64), (32, 96)] ⟨0, none⟩ = none := by decide

example : CountBar.run [(32, 48)] ⟨0, none⟩ = none := by decide

example : CountBar.step 32 64 ⟨0, some (64, 64)⟩ = none := by decide

/-- The cluster barrier of 3 threads: three arrivals of weight 1, then the next phase's first. -/
example : CountBar.run [(1, 3), (1, 3), (1, 3), (1, 3)] ⟨0, none⟩ = some ⟨1, some (3, 1)⟩ := by
  decide

/-- For every run of warp arrivals from an idle barrier at phase 0 that ends at phase 1 or later,
a first part of `j` warps at one count `n` with `32 * j = n` completes phase 0. -/
example (ops : List (Nat × Nat)) (t : CountBar) (h : CountBar.run ops ⟨0, none⟩ = some t)
    (ht : 1 ≤ t.phase) (hw : ∀ o ∈ ops, o.1 = 32) :
    ∃ j n u, CountBar.run (ops.take j) ⟨0, none⟩ = some u ∧ u.phase = 1 ∧
      (∀ o ∈ ops.take j, o.2 = n) ∧ 32 * (ops.take j).length = n :=
  CountBar.cta_wait_after h rfl ht hw

end MojoProofTest.CountBar
