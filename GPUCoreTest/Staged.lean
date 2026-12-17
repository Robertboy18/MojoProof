module

public import GPUCore.Staged
public import GPUCoreTest.PTX95

/-!
# The D1 certificate (audit GPU-01: F6-STAGED)

Tests of GPUCore/Staged.lean, each general theorem at two instances, on the litmus programs of
GPUCoreTest/PTX95.lean under `PTX95` and `noSameCta`.

* `genStaged`, the certificate whose ordering field is `genCert`'s (one chain at the generic
  endpoint rule for the one pair of `Unit`): `StagedCert.laws` on `rmw2` under `noSameCta` and on
  `seq3` under `PTX95`; `StagedCert.ord` on `seq3` and `fresh`; its check fails on `seq3` and
  `fresh` for the pairs in reverse order (`StagedCert.check_iff`).
* `traceStaged tr`, the certificate whose ordering field is `traceCert tr`'s (one chain for each
  pair in trace order): `StagedCert.raceFree` makes the candidates of `seq3` and `fresh`
  consistent by T-SC, without their supplied race freedom.
-/

@[expose] public section

namespace GPUCore.Tests.Staged

open PTX GPUCore.Tests.PTX95

/-- The D1 certificate whose ordering field is `genCert`'s: one chain at the generic endpoint
rule for the one pair of `Unit`. -/
def genStaged : StagedCert PTXVocab Unit :=
  ⟨⟨fun _ => [.chain .generic], fun _ => List.cons_ne_nil _ _⟩⟩

/-- `genStaged` uses the generic endpoint rule and no other. -/
theorem genStaged_endpoints : genStaged.order.endpoints = {.generic} := by
  ext ep
  simp [OrderCert.endpoints, genStaged]
  exact ⟨fun h => by cases h; exact Set.mem_singleton _, fun h => by rw [Set.mem_singleton_iff.1 h]⟩

/-- **`StagedCert.laws` under `noSameCta`**: `noSameCta`, which lacks the same-CTA chain, serves
`genStaged`, which uses only the generic rule: on the raw-consistent candidate of `rmw2`, under
every option, the law of its one step holds and the order is acyclic. -/
theorem genStaged_laws_rmw2 (o : PTXOptions) (L : Launch) :
    (∀ p, ∀ s ∈ genStaged.order.witness p, (noSameCta (prog rmw2.toCand) (obs _) o).Holds s.law
        (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L)) ∧
      (noSameCta (prog rmw2.toCand) (obs _) o).OrdAcyclic
        (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L) := by
  have : D1Laws (noSameCta (prog rmw2.toCand) (obs _) o) genStaged.order.endpoints := by
    rw [genStaged_endpoints]
    exact (noSameCta_d1Laws o L).1
  exact StagedCert.laws genStaged (fun _ _ h => by simp [genStaged] at h) _
    (tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _))

/-- **`StagedCert.laws` under `PTX95`**: on the raw-consistent candidate of `seq3`, under every
option, the law of `genStaged`'s one step holds and the order is acyclic. -/
theorem genStaged_laws_seq3 (o : PTXOptions) (L : Launch) :
    (∀ p, ∀ s ∈ genStaged.order.witness p, (PTX95 (prog seq3.toCand) (obs _) o).Holds s.law
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)) ∧
      (PTX95 (prog seq3.toCand) (obs _) o).OrdAcyclic
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) :=
  have : D1Laws (PTX95 (prog seq3.toCand) (obs _) o) genStaged.order.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨seq3, seq3_valid, h⟩
  StagedCert.laws genStaged (fun _ _ h => by simp [genStaged] at h) _
    (tsc_ptx95 o seq3_valid (seq3_raceFree _ _))

/-- **`StagedCert.ord` on `seq3`**: `genStaged`'s check passes on the candidate of `seq3` for
the pair of its events 0 and 1 at the byte 2 (program order, at the generic endpoint rule), so
under every option causality order orders 0 before 1, transitively, and not 1 before 0. -/
theorem genStaged_ord_seq3 (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog seq3.toCand) (obs _) o).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (0 : Fin 3) (1 : Fin 3) ∧
      ¬ Relation.TransGen ((PTX95 (prog seq3.toCand) (obs _) o).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (1 : Fin 3) (0 : Fin 3) :=
  have : D1Laws (PTX95 (prog seq3.toCand) (obs _) o) genStaged.order.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨seq3, seq3_valid, h⟩
  StagedCert.ord genStaged (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
    (fun _ _ h => by simp [genStaged] at h)
    (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
    (tsc_ptx95 o seq3_valid (seq3_raceFree _ _)) (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3)))
    (fun _ => .cons (b := (1 : Fin 3)) ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
      seq3.reached_of_noWait seq3_valid (by decide) _,
      .single (.inl ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
        seq3.reached_of_noWait seq3_valid (by decide) _, (by decide : (0 : Fin 3) < 1), rfl⟩),
      seq3_generic _⟩ (.nil _))
    ()

/-- **`StagedCert.ord` on `fresh`**: `genStaged`'s check passes on the candidate of `fresh` for
the pair of its write and read at the byte 0, so under every option causality order orders the
write before the read, transitively, and not the read before the write. -/
theorem genStaged_ord_fresh (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog fresh.toCand) (obs _) o).ord
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) (0 : ℕ))
        (0 : Fin 2) (1 : Fin 2) ∧
      ¬ Relation.TransGen ((PTX95 (prog fresh.toCand) (obs _) o).ord
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) (0 : ℕ))
        (1 : Fin 2) (0 : Fin 2) :=
  have : D1Laws (PTX95 (prog fresh.toCand) (obs _) o) genStaged.order.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨fresh, fresh_valid, h⟩
  StagedCert.ord genStaged (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
    (fun _ _ h => by simp [genStaged] at h)
    (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
    (tsc_ptx95 o fresh_valid (fresh_raceFree _ _)) (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2)))
    (fun _ => .cons (b := (1 : Fin 2)) ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
      fresh.reached_of_noWait fresh_valid (by decide) _,
      .single (.inl ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
        fresh.reached_of_noWait fresh_valid (by decide) _, (by decide : (0 : Fin 2) < 1), rfl⟩),
      ⟨0, wrRd_byte 0 (ℓ := 0) (by decide),
      wrRd_byte 1 (ℓ := 0) (by decide)⟩, rfl, Label.actsIn_generic _ _ (wrRd_isMem 0) (.inl rfl),
      Label.actsIn_generic _ _ (wrRd_isMem 1) (.inl rfl)⟩ (.nil _)) ()

/-- **The check fails on `seq3` for the pair in reverse order** (`StagedCert.check_iff`): on the
candidate of `seq3`, under every option, `genStaged`'s check does not pass for the events 1 and
0, since base causality follows trace order (`Interleaving.base_lt`). -/
theorem genStaged_not_check_seq3 (o : PTXOptions) (L : Launch) :
    ¬ genStaged.Check (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
      (fun _ => ((2 : ℕ), (1 : Fin 3), (0 : Fin 3))) := by
  intro h
  rcases (StagedCert.check_iff _ _ _ _).1 h () with _ | ⟨hs, hp⟩
  cases hp
  exact absurd (Interleaving.base_lt seq3_valid _ (Cand.restrict_base hs.2.2.1))
    (by decide : ¬ (1 : Fin 3) < 0)

/-- **The check fails on `fresh` for the pair in reverse order** (`StagedCert.check_iff`): on
the candidate of `fresh`, under every option, `genStaged`'s check does not pass for the read and
then the write, since base causality follows trace order (`Interleaving.base_lt`). -/
theorem genStaged_not_check_fresh (o : PTXOptions) (L : Launch) :
    ¬ genStaged.Check (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (1 : Fin 2), (0 : Fin 2))) := by
  intro h
  rcases (StagedCert.check_iff _ _ _ _).1 h () with _ | ⟨hs, hp⟩
  cases hp
  exact absurd (Interleaving.base_lt fresh_valid _ (Cand.restrict_base hs.2.2.1))
    (by decide : ¬ (1 : Fin 2) < 0)

/-- The D1 certificate whose ordering field is `traceCert tr`'s: one chain at the generic
endpoint rule for each pair of the interleaving `tr` in trace order (`TracePair`). -/
def traceStaged (tr : Interleaving) : StagedCert PTXVocab (TracePair tr) :=
  ⟨⟨fun _ => [.chain .generic], fun _ => List.cons_ne_nil _ _⟩⟩

/-- **Race freedom from `traceStaged`** (`StagedCert.raceFree`), for every program,
observations, option, launch and interleaving `tr` whose candidate is the execution `X`, whose
events in trace order are of one thread and whose memory operations act in the generic proxy
through one view: the check of `traceStaged tr` passes on `X`, the law of its step holds on `X`
and its pairs cover every conflict of `X`, so `X` has no race under `PTX95 o`. -/
theorem traceStaged_raceFree {P : Prog} {O : SpaceObs P} (o : PTXOptions) {L : Launch}
    {tr : Interleaving} (X : (ptxSpace P O).Exec L) (hX : X.1 = tr.toCand)
    (hpo : ∀ a b : Fin tr.n, a < b → (tr.lab a).SameThread (tr.lab b))
    (hg : ∀ a : Fin tr.n, (tr.lab a).IsMem → (tr.lab a).actsIn o.fenceProxy = some .generic)
    (hv : ∀ a b : Fin tr.n, (tr.lab a).IsMem → (tr.lab b).IsMem → (tr.lab a).view = (tr.lab b).view) :
    ¬ (PTX95 P O o).Race X := by
  obtain ⟨Y, hY⟩ := X
  subst hX
  refine StagedCert.raceFree (traceStaged tr) (PTX95.stepMeaning P O o) _ (fun p => p.1)
    (fun _ s hs => ?_) (fun _ => ⟨_, rfl⟩) (fun p => ?_) (fun a b ℓ hab _ => ?_)
  · rw [List.mem_singleton.1 hs]
    exact PTX95.holds_chain .generic _
  · obtain ⟨⟨ℓ, a, b⟩, hlt, ⟨-, ha, hb, -⟩, hra, hrb⟩ := p
    exact .cons ⟨hra, hrb, .single (.inl ⟨hra, hrb, hlt, hpo a b hlt⟩), ⟨ℓ, ha, hb⟩,
      hv a b ha.1 hb.1, hg a ha.1, hg b hb.1⟩ (.nil _)
  · have hab' : tr.toCand.Conflict a b ℓ := hab.1
    rcases @lt_trichotomy (Fin tr.n) _ a b with h | h | h
    · exact ⟨⟨(ℓ, a, b), h, hab', hab.2.1, hab.2.2⟩, .inl rfl⟩
    · exact absurd h hab'.1
    · exact ⟨⟨(ℓ, b, a), h, ⟨hab'.1.symm, hab'.2.2.1, hab'.2.1, hab'.2.2.2.symm⟩, hab.2.2,
        hab.2.1⟩, .inr rfl⟩

/-- **`seq3` is consistent by its staged certificate**: under every option, at every launch, its
candidate has no race under `PTX95` by `traceStaged_raceFree`, so T-SC (`PTX95.tsc`) makes it
consistent; the supplied `seq3_raceFree` is not used. -/
theorem seq3_staged_consistent (o : PTXOptions) (L : Launch) :
    (PTX95 (prog seq3.toCand) (obs _) o).Consistent
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl seq3_valid <| not_dataRace_of_noWait (O := obs _) (L := L) seq3_valid seq3_noWait
    (traceStaged_raceFree o _ rfl (fun _ _ _ => rfl)
      (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl)

/-- **`fresh` is consistent by its staged certificate**: the same for the write and the read of
`fresh`; the supplied `fresh_raceFree` is not used. -/
theorem fresh_staged_consistent (o : PTXOptions) (L : Launch) :
    (PTX95 (prog fresh.toCand) (obs _) o).Consistent
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl fresh_valid <| not_dataRace_of_noWait (O := obs _) (L := L) fresh_valid fresh_noWait
    (traceStaged_raceFree o _ rfl (fun _ _ _ => rfl)
      (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl)

end GPUCore.Tests.Staged
