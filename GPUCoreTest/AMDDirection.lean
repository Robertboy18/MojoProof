module

public import GPUCore.AMDContract

/-!
# Which way an added happens-before edge moves the race clause

Tests of GPUCore/AMDContract.lean's `Cand.HsaRace` (HSA-3.12.4-RACE), cited by `amd_bar_sync`'s
docstring. `RaceOver X R` is `Cand.HsaRace`'s body with the order `R` in place of `Cand.HsaHB`:

* `hsaRace_iff_raceOver`: `X.HsaRace ↔ RaceOver X X.HsaHB`, by `Iff.rfl`, so `RaceOver` is the
  clause itself at happens-before, not a restatement of it;
* `raceOver_anti`: `RaceOver X` is antitone in the order: a race over a larger order is a race over
  every smaller one, so adding edges to the order can only remove races;
* `hsaRace_of_raceOver`: a race over any order containing `Cand.HsaHB` is an `X.HsaRace`.

So a reading of a vendor rule that gives happens-before more edges (as AMDGPU-BAR-SW's reading of
barrier-participates-in may) makes `Cand.HsaRace` hold at fewer candidates, never more: that
clause is weaker, not stricter. Nothing here is about the clauses that forbid a happens-before
edge, and nothing gives a direction for the contract as a whole.
-/

@[expose] public section

namespace GPUCore.Tests.AMDDirection

open PTX

/-- `Cand.HsaRace`'s body with the order `R` in place of `Cand.HsaHB`. -/
def RaceOver (X : Cand) (R : X.E → X.E → Prop) : Prop :=
  ∃ a b ℓ, (X.Conflict a b ℓ ∧ Replay.Reached X.PreservedRfBar a ∧
      Replay.Reached X.PreservedRfBar b) ∧
    ¬ R a b ∧ ¬ R b a ∧ ¬ X.HsaExempt a b

/-- `Cand.HsaRace` is `RaceOver` at happens-before, definitionally. -/
theorem hsaRace_iff_raceOver (X : Cand) : X.HsaRace ↔ RaceOver X X.HsaHB := Iff.rfl

/-- A race over an order is a race over every smaller order. -/
theorem raceOver_anti {X : Cand} {R S : X.E → X.E → Prop} (h : ∀ a b, R a b → S a b) :
    RaceOver X S → RaceOver X R := by
  rintro ⟨a, b, ℓ, hc, hab, hba, hx⟩
  exact ⟨a, b, ℓ, hc, fun r => hab (h a b r), fun r => hba (h b a r), hx⟩

/-- A race over an order containing happens-before is a race of the candidate. -/
theorem hsaRace_of_raceOver {X : Cand} {S : X.E → X.E → Prop} (h : ∀ a b, X.HsaHB a b → S a b)
    (hS : RaceOver X S) : X.HsaRace :=
  (hsaRace_iff_raceOver X).2 (raceOver_anti h hS)

end GPUCore.Tests.AMDDirection
