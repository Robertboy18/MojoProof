import MojoProof.Sem.Elect

/-!
# Elect: the leader of `elect.sync` at two masks

`MojoProof.Sem.Elect` (MojoProof/Sem/Elect.lean) by evaluation and by its theorems: the lowest
lane of the mask `0b1100` is lane 2, and at the full mask of 32 lanes with that choice exactly
lane 0 gets True (`Elect.leader_unique` with `Elect.low_ok`), every lane getting lane id 0.
-/

namespace MojoProofTest.Elect

open MojoProof.Sem

example : Elect.low 0b1100 = 2 := by decide

example : Elect.lanes 0b1100 = [2, 3] := by decide

/-- At the full mask, with the lowest lane as the choice, the lanes that get True are lane 0
alone. -/
example : (Elect.lanes 0xFFFFFFFF).filter (fun j => (Elect.res Elect.low 0xFFFFFFFF j).2) =
    [Elect.low 0xFFFFFFFF] :=
  Elect.leader_unique (Elect.lanes_nodup _) (Elect.low_ok (by decide))

example : Elect.low 0xFFFFFFFF = 0 ∧ (Elect.res Elect.low 0xFFFFFFFF 7) = (0, false) := by
  decide

end MojoProofTest.Elect
