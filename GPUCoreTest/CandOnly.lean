module

public import GPUCore.AMDContract
public import GPUCoreTest.PTX95

/-!
# Contracts that read the candidate only, and what they provide passes to a smaller program

A family of contracts over `ptxSpace`, one contract `F P O` for each program `P` and observations
`O`, **reads the candidate only** (`CandOnly F`) when at two executions, of any two programs under
any two observations at one launch, with one candidate, its consistency and its meaning of each
law agree. For such a family, what `F Q O'` provides, `F P O` provides, for every program `P`
whose candidates are among `Q`'s at every launch (`CandOnly.provides_of_sub`), proved once for
every such family.

* Instances (contracts: 3): `PTX95` at every option (`ptx95_candOnly`: `Cand.Allowed` and
  `Cand.holds`), `SC` at every fence-proxy reading (`sc_candOnly`: `Cand.SCConsistent` and
  `Cand.scHolds`) and `AMD` (`amd_candOnly`: `Cand.AMDConsistent` and `Cand.amdHolds`); none of
  the three reads the program or the observations in these two fields.
* The subset lemma at each, at the program `prog seq3.toCand` inside the program `seq3or`, whose
  candidates are `seq3`'s and `fresh`'s (the three `example`s after `seq3_sub`); at `PTX95` it is
  GPUCoreTest/Portability.lean's `ptx95_provides_of_sub` (statement unchanged).
* The converse is false: a family whose every law holds of every execution passes every law to
  every smaller program, and its consistency can still read the observations, so it does not read
  the candidate only (`completeOnly`, `completeOnly_not_candOnly`).
  `CandOnly` is sufficient for the subset lemma, not necessary.
-/

@[expose] public section

namespace GPUCore.Tests.AMDContract

open PTX GPUCore.Tests.PTX95

/-- **The family `F` reads the candidate only**: for every two programs `P` and `Q`, observations
`O` of `P` and `O'` of `Q`, launch `L` and executions `X` of `P` and `Y` of `Q` at `L` with one
candidate, `F P O` and `F Q O'` agree on the consistency of `X` and `Y` and on each law at them. -/
def CandOnly (F : (P : Prog) → (O : SpaceObs P) → Contract (ptxSpace P O) PTXVocab) : Prop :=
  ∀ {P Q : Prog} {O : SpaceObs P} {O' : SpaceObs Q} {L : Launch} (X : (ptxSpace P O).Exec L)
    (Y : (ptxSpace Q O').Exec L), X.1 = Y.1 →
    ((F P O).Consistent X ↔ (F Q O').Consistent Y) ∧ ∀ l, ((F P O).Holds l X ↔ (F Q O').Holds l Y)

/-- **What a family that reads the candidate only provides for a program it provides for every
program whose candidates are among that program's**, for every such family `F`, every two programs
`P` and `Q` with `P.cands L X → Q.cands L X` at every launch `L` and candidate `X`, observations `O`
of `P` and `O'` of `Q`, and law `l`: a consistent execution of `P` is, as a candidate, a consistent
execution of `Q` (`hF`), which keeps `l` (`h`), so the execution of `P` keeps it (`hF`). -/
theorem CandOnly.provides_of_sub
    {F : (P : Prog) → (O : SpaceObs P) → Contract (ptxSpace P O) PTXVocab} (hF : CandOnly F)
    {P Q : Prog} (hPQ : ∀ L X, P.cands L X → Q.cands L X) (O : SpaceObs P) (O' : SpaceObs Q)
    (l : Law PTXVocab) (h : Provides (F Q O') l) : Provides (F P O) l :=
  ⟨fun {L} X hX =>
    have e := hF X (⟨X.1, hPQ L X.1 X.2⟩ : (ptxSpace Q O').Exec L) rfl
    (e.2 l).2 (h.holds _ (e.1.1 hX))⟩

/-- **`PTX95` reads the candidate only**, at every option `o`: its consistency is
`Cand.Allowed X.1 o` and its meaning of a law `Cand.holds X.1 o`. -/
theorem ptx95_candOnly (o : PTXOptions) : CandOnly fun P O => PTX95 P O o :=
  fun X Y h => ⟨by show X.1.Allowed o ↔ Y.1.Allowed o; rw [h], fun l => by
    show Cand.holds X.1 o l ↔ Cand.holds Y.1 o l; rw [h]⟩

/-- **`SC` reads the candidate only**, at every fence-proxy reading `fp`: its consistency is
`Cand.SCConsistent` and its meaning of a law `Cand.scHolds fp`. -/
theorem sc_candOnly (fp : FenceProxy) : CandOnly fun P O => SC P O fp :=
  fun X Y h => ⟨by show X.1.SCConsistent ↔ Y.1.SCConsistent; rw [h], fun l => by
    show X.1.scHolds fp l ↔ Y.1.scHolds fp l; rw [h]⟩

/-- **`AMD` reads the candidate only**: its consistency is `Cand.AMDConsistent` and its meaning
of a law `Cand.amdHolds`. -/
theorem amd_candOnly : CandOnly AMD :=
  fun X Y h => ⟨by show X.1.AMDConsistent ↔ Y.1.AMDConsistent; rw [h], fun l => by
    show X.1.amdHolds l ↔ Y.1.amdHolds l; rw [h]⟩

/-- The program whose candidates, at every launch, are `seq3`'s and `fresh`'s. -/
def seq3or : Prog := ⟨fun _ X => X = seq3.toCand ∨ X = fresh.toCand⟩

/-- The candidates of `prog seq3.toCand` are among `seq3or`'s. -/
theorem seq3_sub : ∀ L X, (prog seq3.toCand).cands L X → seq3or.cands L X :=
  fun _ _ h => .inl h

/-- `CandOnly.provides_of_sub` at `PTX95`, at the option `PTXOptions.bot .generic .rfFr`. -/
example (O : SpaceObs _) (O' : SpaceObs seq3or) (l : Law PTXVocab)
    (h : Provides (PTX95 seq3or O' (.bot .generic .rfFr)) l) :
    Provides (PTX95 (prog seq3.toCand) O (.bot .generic .rfFr)) l :=
  CandOnly.provides_of_sub (ptx95_candOnly _) seq3_sub O O' l h

/-- `CandOnly.provides_of_sub` at `SC`, at the fence-proxy reading `.notGeneric`. -/
example (O : SpaceObs _) (O' : SpaceObs seq3or) (l : Law PTXVocab)
    (h : Provides (SC seq3or O' .notGeneric) l) :
    Provides (SC (prog seq3.toCand) O .notGeneric) l :=
  CandOnly.provides_of_sub (sc_candOnly _) seq3_sub O O' l h

/-- `CandOnly.provides_of_sub` at `AMD`. -/
example (O : SpaceObs _) (O' : SpaceObs seq3or) (l : Law PTXVocab)
    (h : Provides (AMD seq3or O') l) : Provides (AMD (prog seq3.toCand) O) l :=
  CandOnly.provides_of_sub amd_candOnly seq3_sub O O' l h

/-- `AMD` with its consistency the observations' completeness and every law kept by every
execution: a family whose consistency reads the observations. -/
def completeOnly (P : Prog) (O : SpaceObs P) : Contract (ptxSpace P O) PTXVocab :=
  { AMD P O with Consistent := fun X => O.complete X, Holds := fun _ {_} _ => True }

/-- **The converse of `CandOnly.provides_of_sub` is false**: `completeOnly` provides every law at
every program and observations, so what it provides for a program it provides for every smaller
one, and it does not read the candidate only: at `prog seq3.toCand` and one launch, `obs` makes
its one execution complete, and `obs` with no execution complete does not. -/
theorem completeOnly_not_candOnly :
    (∀ P O l, Provides (completeOnly P O) l) ∧ ¬ CandOnly completeOnly :=
  ⟨fun _ _ _ => ⟨fun _ _ => trivial⟩, fun h =>
    (h (O := obs (prog seq3.toCand)) (O' := { obs _ with complete := fun _ => False })
      (L := { device := 0, grid := Dim3.one, block := Dim3.one, cooperative := false,
              domain := 0, partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none,
              stream := 0, deps := [] })
      ⟨seq3.toCand, rfl⟩ ⟨seq3.toCand, rfl⟩ rfl).1.1 trivial⟩

end GPUCore.Tests.AMDContract
