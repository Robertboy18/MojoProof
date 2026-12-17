module

public import GPUCore.AMDContract

/-!
# Isomorphic candidates

`Cand.Iso X Y` is an isomorphism of the PTX candidates `X` and `Y` (GPUCore/PTX95.lean): an
equivalence of their events that preserves the labels, program order, reads-from byte by byte,
coherence order, the Fence-SC order and the two dependency relations. PTX95's clauses
(`Cand.Allowed`, GPUCore/PTX95.lean) and the HSA model's clauses (`Cand.AMDConsistent`,
GPUCore/AMDContract.lean) hold on `X` exactly when they hold on `Y` (`Cand.Iso.allowed`,
`Cand.Iso.amdConsistent`), at every option of `PTX95`: no clause reads more of a candidate than its
fields up to a renaming of its events. `Cand.Allowed.iso` and `Cand.AMDConsistent.iso` move each
from `X` to `Y`.

Each relation of the clauses has a lemma that it holds at the images of two events exactly when it
holds at the events (`Cand.Iso.ms` to `Cand.Iso.hsaLocStep`); a transitive closure is moved by
`Cand.Iso.transGen`, a quantifier over the events by the equivalence's surjectivity, the finiteness
of the program-order predecessors of an event by `Set.Finite.preimage` and `Set.Finite.of_preimage`,
and a quantifier over the sets of events of `SCPerLocAx` by the surjectivity of the preimage along
the inverse equivalence. The proofs unfold definitions with `delta`, which adds no equation lemma:
`unfold` or `simp` at a clause would add its equation lemma `eq_1` to this module, a
released theorem that `#lint_release` rejects as unclassified, since the clause has no stratum.
-/

@[expose] public section

namespace GPUCore.PTX.Cand

/-- An **isomorphism** of the candidates `X` and `Y`: an equivalence `e` of their events under
which the label of `e a` is that of `a`, and each of program order, reads-from (at each byte),
coherence order, the Fence-SC order and the syntactic and semantic dependency relations holds at
`e a` and `e b` exactly when it holds at `a` and `b`. -/
structure Iso (X Y : Cand) where
  /-- The equivalence of the events. -/
  e : X.E ≃ Y.E
  /-- It preserves the labels. -/
  lab : ∀ a, Y.lab (e a) = X.lab a
  /-- It preserves program order. -/
  po : ∀ a b, Y.po (e a) (e b) ↔ X.po a b
  /-- It preserves reads-from at each byte. -/
  rf : ∀ a b ℓ, Y.rf (e a) (e b) ℓ ↔ X.rf a b ℓ
  /-- It preserves coherence order. -/
  co : ∀ a b, Y.co (e a) (e b) ↔ X.co a b
  /-- It preserves the Fence-SC order. -/
  sc : ∀ a b, Y.sc (e a) (e b) ↔ X.sc a b
  /-- It preserves the syntactic dependency relation. -/
  dep : ∀ a b, Y.dep (e a) (e b) ↔ X.dep a b
  /-- It preserves the semantic dependency relation. -/
  sdep : ∀ a b, Y.sdep (e a) (e b) ↔ X.sdep a b

/-- The transitive closure of a relation `s` on `β` holds at `e a` and `e b` exactly when that of
`r` on `α` holds at `a` and `b`, when `s` holds at `e a` and `e b` exactly when `r` holds at `a`
and `b`, for an equivalence `e : α ≃ β`. -/
@[stratum U]
theorem Iso.transGen {α β : Type} (e : α ≃ β) {r : α → α → Prop} {s : β → β → Prop}
    (h : ∀ a b, s (e a) (e b) ↔ r a b) (a b : α) :
    Relation.TransGen s (e a) (e b) ↔ Relation.TransGen r a b := by
  constructor
  · intro hs
    have key : ∀ x y, Relation.TransGen s x y → Relation.TransGen r (e.symm x) (e.symm y) := by
      intro x y hxy
      induction hxy with
      | single hab => exact .single ((h _ _).1 (by simpa using hab))
      | tail _ hbc ih => exact .tail ih ((h _ _).1 (by simpa using hbc))
    simpa using key _ _ hs
  · intro hr
    induction hr with
    | single hab => exact .single ((h _ _).2 hab)
    | tail _ hbc ih => exact .tail ih ((h _ _).2 hbc)

namespace Iso

variable {X Y : Cand} (i : X.Iso Y) (fp : FenceProxy) (cs : CausalityShape)

include i

/-- Moral strength at the images of two events. -/
@[stratum U]
theorem ms (a b : X.E) : Y.MS fp (i.e a) (i.e b) ↔ X.MS fp a b := by
  delta MS
  simp only [i.lab]

/-- Observation order at the images of two events. -/
@[stratum U]
theorem obsOrd (a b : X.E) : Y.ObsOrd fp (i.e a) (i.e b) ↔ X.ObsOrd fp a b := by
  delta ObsOrd
  exact Iso.transGen i.e (fun a b => by simp only [i.ms, i.rf]) a b

/-- A read of the initial value at the image of an event. -/
@[stratum U]
theorem readsInit (r : X.E) (ℓ : ℕ) : Y.ReadsInit (i.e r) ℓ ↔ X.ReadsInit r ℓ := by
  delta ReadsInit
  simp only [i.lab, i.e.surjective.forall, i.rf]

/-- `ReadsBefore` at the images of two events. -/
@[stratum U]
theorem readsBefore (r w : X.E) (ℓ : ℕ) :
    Y.ReadsBefore (i.e r) (i.e w) ℓ ↔ X.ReadsBefore r w ℓ := by
  delta ReadsBefore
  simp only [i.lab, i.e.surjective.exists, i.rf, i.co, i.readsInit]

/-- From-reads at the images of two events. -/
@[stratum U]
theorem fr (r w : X.E) : Y.FR (i.e r) (i.e w) ↔ X.FR r w := by
  delta FR
  simp only [ne_eq, Equiv.apply_eq_iff_eq, i.readsBefore]

/-- A release pattern at the images of two events. -/
@[stratum U]
theorem relPat (x w : X.E) : Y.RelPat (i.e x) (i.e w) ↔ X.RelPat x w := by
  delta RelPat
  simp only [i.lab, i.po, Equiv.apply_eq_iff_eq]

/-- An acquire pattern at the images of two events. -/
@[stratum U]
theorem acqPat (r y : X.E) : Y.AcqPat (i.e r) (i.e y) ↔ X.AcqPat r y := by
  delta AcqPat
  simp only [i.lab, i.po, Equiv.apply_eq_iff_eq]

/-- Barrier synchronization at the images of two events. -/
@[stratum U]
theorem barSW (a b : X.E) : Y.BarSW (i.e a) (i.e b) ↔ X.BarSW a b := by
  delta BarSW
  simp only [i.lab]

/-- Synchronizes-with at the images of two events. -/
@[stratum U]
theorem sw (a b : X.E) : Y.SW fp (i.e a) (i.e b) ↔ X.SW fp a b := by
  delta SW
  simp only [i.lab, i.sc, i.barSW, i.e.surjective.exists, i.relPat, i.acqPat, i.obsOrd, i.ms]

/-- Base causality at the images of two events. -/
@[stratum U]
theorem base (a b : X.E) : Y.Base fp (i.e a) (i.e b) ↔ X.Base fp a b := by
  delta Base
  exact Iso.transGen i.e (fun a b => by simp only [i.po, i.sw]) a b

/-- An alias proxy fence between the images of two events. -/
@[stratum U]
theorem aliasFenced (a b : X.E) : Y.AliasFenced fp (i.e a) (i.e b) ↔ X.AliasFenced fp a b := by
  delta AliasFenced
  simp only [i.e.surjective.exists, i.lab, i.base]

/-- Proxy-preserved base causality at the images of two events. -/
@[stratum U]
theorem ppBase (a b : X.E) : Y.PPBase fp (i.e a) (i.e b) ↔ X.PPBase fp a b := by
  delta PPBase
  simp only [i.base, i.lab, i.aliasFenced]

/-- A step of causality order at the images of two events. -/
@[stratum U]
theorem step (a b : X.E) : Y.Step fp cs (i.e a) (i.e b) ↔ X.Step fp cs a b := by
  delta Step
  simp only [i.obsOrd, i.fr, i.co]

/-- Causality order at the images of two events. -/
@[stratum U]
theorem cause (a b : X.E) : Y.Cause fp cs (i.e a) (i.e b) ↔ X.Cause fp cs a b := by
  delta Cause
  simp only [i.ppBase, i.e.surjective.exists, i.step]

/-- A race at the images of two events. -/
@[stratum U]
theorem racy (a b : X.E) : Y.Racy fp cs (i.e a) (i.e b) ↔ X.Racy fp cs a b := by
  delta Racy
  simp only [i.cause, i.ms]

/-- Communication order at the images of two events. -/
@[stratum U]
theorem com (a b : X.E) : Y.Com (i.e a) (i.e b) ↔ X.Com a b := by
  delta Com
  simp only [i.rf, i.co, i.fr]

/-- The dependency relation `d` at the images of two events. -/
@[stratum U]
theorem deps (d : Dep) (a b : X.E) : Y.deps d (i.e a) (i.e b) ↔ X.deps d a b := by
  cases d <;> simp only [Cand.deps, i.dep, i.sdep]

/-- Two serial read-modify-writes at the images of two events. -/
@[stratum U]
theorem serialPair (k : MemKind) (a b : X.E) :
    Y.SerialPair k (i.e a) (i.e b) ↔ X.SerialPair k a b := by
  delta SerialPair
  simp only [ne_eq, Equiv.apply_eq_iff_eq, i.lab]

/-- The program-order predecessors of the image of an event are finite exactly when those of the
event are. -/
@[stratum U]
theorem finite_po (b : X.E) : {a | Y.po a (i.e b)}.Finite ↔ {a | X.po a b}.Finite := by
  have hs : {a | Y.po a (i.e b)} = i.e.symm ⁻¹' {a | X.po a b} := by
    ext a
    simp only [Set.mem_ofPred_eq, Set.mem_preimage]
    rw [← i.po, Equiv.apply_symm_apply]
  rw [hs]
  exact ⟨fun h => h.of_preimage i.e.symm.surjective,
    fun h => h.preimage fun _ _ _ _ hxy => i.e.symm.injective hxy⟩

/-- `PoOrder`. -/
@[stratum U]
theorem poOrder : Y.PoOrder ↔ X.PoOrder := by
  delta PoOrder
  simp only [i.e.surjective.forall, i.po, i.finite_po, i.lab, Equiv.apply_eq_iff_eq]

/-- `WellFormed`. -/
@[stratum U]
theorem wellFormed : Y.WellFormed ↔ X.WellFormed := by
  delta WellFormed
  simp only [i.e.surjective.forall, i.rf, i.lab, i.co, i.sc, i.po,
    Equiv.apply_eq_iff_eq, i.poOrder]

/-- `CoDef`. -/
@[stratum U]
theorem coDef : Y.CoDef fp cs ↔ X.CoDef fp cs := by
  delta CoDef
  simp only [i.e.surjective.forall, i.co, ne_eq, Equiv.apply_eq_iff_eq, i.lab, i.ms,
    i.cause, i.racy]

/-- `Coherence`. -/
@[stratum U]
theorem coherence : Y.Coherence fp cs ↔ X.Coherence fp cs := by
  delta Coherence
  simp only [i.e.surjective.forall, i.lab, i.cause, i.co]

/-- `Atomicity`. -/
@[stratum U]
theorem atomicity : Y.Atomicity fp ↔ X.Atomicity fp := by
  delta Atomicity
  simp only [i.e.surjective.forall, i.lab, i.ms, i.rf, i.readsBefore]

/-- `RmwAtomicity`. -/
@[stratum U]
theorem rmwAtomicity : Y.RmwAtomicity fp ↔ X.RmwAtomicity fp := by
  delta RmwAtomicity
  simp only [i.e.surjective.forall, i.lab, i.ms, i.readsBefore, i.co]

/-- `RmwSerial`. -/
@[stratum U]
theorem rmwSerial (k : MemKind) : Y.RmwSerial k ↔ X.RmwSerial k := by
  delta RmwSerial
  simp only [i.e.surjective.forall, i.serialPair, i.co, i.readsBefore, i.rf, ne_eq,
    Equiv.apply_eq_iff_eq]

/-- `CausalityAx`. -/
@[stratum U]
theorem causalityAx : Y.CausalityAx fp cs ↔ X.CausalityAx fp cs := by
  delta CausalityAx
  simp only [i.e.surjective.forall, i.cause, i.rf, i.readsBefore]

/-- `SCPerLocAx`: a set of events of `Y` is the preimage of one of `X` along the inverse of the
equivalence. -/
@[stratum U]
theorem scPerLocAx : Y.SCPerLocAx fp ↔ X.SCPerLocAx fp := by
  have key : ∀ (s : Set X.E) (a : X.E),
      Relation.TransGen (fun x y => i.e.symm x ∈ s ∧ i.e.symm y ∈ s ∧ (Y.po x y ∨ Y.Com x y))
        (i.e a) (i.e a) ↔
      Relation.TransGen (fun x y => x ∈ s ∧ y ∈ s ∧ (X.po x y ∨ X.Com x y)) a a := fun s a =>
    Iso.transGen i.e (fun a b => by simp only [Equiv.symm_apply_apply, i.po, i.com]) a a
  delta SCPerLocAx
  simp only [(Set.preimage_surjective.2 i.e.symm.injective).forall, Set.mem_preimage,
    i.e.surjective.forall, Equiv.symm_apply_apply, i.lab, ne_eq, Equiv.apply_eq_iff_eq, i.ms, key]

/-- `FenceSCAx` at relations that agree at the images of events. -/
@[stratum U]
theorem fenceSCAx {R' : Y.E → Y.E → Prop} {R : X.E → X.E → Prop}
    (hR : ∀ a b, R' (i.e a) (i.e b) ↔ R a b) : Y.FenceSCAx fp R' ↔ X.FenceSCAx fp R := by
  delta FenceSCAx
  simp only [i.e.surjective.forall, i.lab, i.ms, hR, i.sc]

/-- The Fence-SC clause of each option. -/
@[stratum U]
theorem fenceSCClause (b : FenceSCBase) : Y.FenceSCClause fp cs b ↔ X.FenceSCClause fp cs b := by
  cases b with
  | absent => exact Iff.rfl
  | base => exact i.fenceSCAx fp (i.base fp)
  | full => exact i.fenceSCAx fp (i.cause fp cs)

/-- `SCOrder`. -/
@[stratum U]
theorem scOrder : Y.SCOrder fp ↔ X.SCOrder fp := by
  delta SCOrder
  simp only [i.e.surjective.forall, i.sc, ne_eq, Equiv.apply_eq_iff_eq, i.lab, i.ms]

/-- `NoThinAir` at the dependency relation `d`. -/
@[stratum U]
theorem noThinAir (d : Dep) : Y.NoThinAir d ↔ X.NoThinAir d := by
  have key : ∀ a : X.E,
      Relation.TransGen (fun x y => Y.deps d x y ∨ ∃ ℓ, Y.rf x y ℓ) (i.e a) (i.e a) ↔
      Relation.TransGen (fun x y => X.deps d x y ∨ ∃ ℓ, X.rf x y ℓ) a a := fun a =>
    Iso.transGen i.e (fun a b => by simp only [i.deps, i.rf]) a a
  delta NoThinAir
  simp only [i.e.surjective.forall, key]

/-- The No-Thin-Air clause of each option. -/
@[stratum U]
theorem ntaClause (n : NTA) : Y.NTAClause n ↔ X.NTAClause n := by
  cases n with
  | absent => exact Iff.rfl
  | syntactic => exact i.noThinAir .syn
  | semantic => exact i.noThinAir .sem

/-- **PTX95's clauses** hold on `Y` exactly when they hold on `X`, at every option. -/
@[stratum U]
theorem allowed (o : PTXOptions) : Y.Allowed o ↔ X.Allowed o := by
  delta Allowed
  simp only [i.wellFormed, i.coDef, i.coherence, i.atomicity, i.rmwAtomicity,
    i.rmwSerial, i.causalityAx, i.scPerLocAx, i.fenceSCClause, i.scOrder, i.ntaClause]

/-- The HSA scopes' inclusion at the images of two events. -/
@[stratum U]
theorem hsaInclusive (a b : X.E) : Y.HsaInclusive (i.e a) (i.e b) ↔ X.HsaInclusive a b := by
  delta HsaInclusive
  simp only [i.lab]

/-- HSA's strong synchronization at the images of two events. -/
@[stratum U]
theorem hsaSSO (a b : X.E) : Y.HsaSSO (i.e a) (i.e b) ↔ X.HsaSSO a b := by
  delta HsaSSO
  simp only [i.lab, i.hsaInclusive, i.rf, i.e.surjective.exists, i.co]

/-- A barrier operation at the image of an event. -/
@[stratum U]
theorem hsaBarOp (a : X.E) : Y.HsaBarOp (i.e a) ↔ X.HsaBarOp a := by
  delta HsaBarOp
  simp only [i.lab]

/-- Barrier participation at the images of two events. -/
@[stratum U]
theorem hsaBarPart (x w : X.E) : Y.HsaBarPart (i.e x) (i.e w) ↔ X.HsaBarPart x w := by
  delta HsaBarPart
  simp only [i.barSW, i.po]

/-- Barrier execution order at the images of two events. -/
@[stratum U]
theorem hsaBarExec (a b : X.E) : Y.HsaBarExec (i.e a) (i.e b) ↔ X.HsaBarExec a b := by
  delta HsaBarExec
  exact Iso.transGen i.e (fun a b => by simp only [i.hsaBarOp, i.po, i.hsaBarPart]) a b

/-- Barrier synchronization of fences at the images of two events. -/
@[stratum U]
theorem hsaBarSync (a b : X.E) : Y.HsaBarSync (i.e a) (i.e b) ↔ X.HsaBarSync a b := by
  delta HsaBarSync
  simp only [i.lab, i.hsaInclusive, i.e.surjective.exists, i.po, i.hsaBarExec]

/-- A step of HSA's happens-before at the images of two events. -/
@[stratum U]
theorem hsaStep (a b : X.E) : Y.HsaStep (i.e a) (i.e b) ↔ X.HsaStep a b := by
  delta HsaStep
  simp only [i.po, i.hsaSSO, i.hsaBarSync]

/-- HSA's happens-before at the images of two events. -/
@[stratum U]
theorem hsaHB (a b : X.E) : Y.HsaHB (i.e a) (i.e b) ↔ X.HsaHB a b := by
  delta HsaHB
  exact Iso.transGen i.e (fun a b => i.hsaStep a b) a b

/-- A step of the order of a byte at the images of two events. -/
@[stratum U]
theorem hsaLocStep (ℓ : ℕ) (a b : X.E) : Y.HsaLocStep ℓ (i.e a) (i.e b) ↔ X.HsaLocStep ℓ a b := by
  delta HsaLocStep
  simp only [i.lab, i.hsaHB, i.rf, i.co, ne_eq, Equiv.apply_eq_iff_eq, i.readsBefore]

/-- **The HSA model's clauses** hold on `Y` exactly when they hold on `X`. -/
@[stratum U]
theorem amdConsistent : Y.AMDConsistent ↔ X.AMDConsistent := by
  have key : ∀ (ℓ : ℕ) (a : X.E),
      Relation.TransGen (Y.HsaLocStep ℓ) (i.e a) (i.e a) ↔ Relation.TransGen (X.HsaLocStep ℓ) a a :=
    fun ℓ a => Iso.transGen i.e (fun a b => i.hsaLocStep ℓ a b) a a
  have coLoc : Y.HsaCoLoc ↔ X.HsaCoLoc := by
    delta HsaCoLoc
    simp only [i.e.surjective.forall, key]
  delta AMDConsistent CoTotal HsaHbCo HsaHbAcyclic HsaLoadValue HsaCoOrder HsaSingleCopy
  simp only [i.wellFormed, coLoc, i.e.surjective.forall, ne_eq, Equiv.apply_eq_iff_eq, i.lab, i.co,
    i.hsaHB, i.rf, i.readsBefore]

end Iso

/-- PTX95's clauses at the option `o` move along an isomorphism of candidates. -/
@[stratum U]
theorem Allowed.iso {X Y : Cand} {o : PTXOptions} (h : X.Allowed o) (i : X.Iso Y) : Y.Allowed o :=
  (i.allowed o).2 h

/-- The HSA model's clauses move along an isomorphism of candidates. -/
@[stratum U]
theorem AMDConsistent.iso {X Y : Cand} (h : X.AMDConsistent) (i : X.Iso Y) : Y.AMDConsistent :=
  i.amdConsistent.2 h

end GPUCore.PTX.Cand
