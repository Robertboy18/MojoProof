module

public import GPUCore.PTX95

/-!
# Aliases of PTX candidates

PTX ISA 9.5 §8.9.5's alias case of proxy-preserved base causality order, on the definitions of
GPUCore/PTX95.lean. A label's bytes (`PTX.Label.addr`, `PTX.Label.size`) are physical memory
locations, and its view (`PTX.Label.view`, `0` by default) is the virtual mapping it reaches
them through: two operations that overlap through one view are performed to the same address
(R-SAMEADDR), and two that overlap through two views are aliases (`PTX.Label.Alias`).
`PTX.Cand.PPBase` relates aliases when an alias proxy fence (`fence.proxy.alias`,
`PTX.Label.IsAliasFence`) lies on a base causality path from the first to the second
(`PTX.Cand.AliasFenced`), the endpoint rule `PTX.Endpoint.alias`.

* `PTX.Cand.ppBase_sameView_iff`, for every candidate, fence proxy reading and two events of one
  view: proxy-preserved base causality between them is round 111's relation, R-SAMEADDR's reading
  before audit 104 F6 (the same address as overlapping bytes). `PTX.Cand.ppBase_oneView_iff`:
  the same at every pair of a candidate all of whose labels have the view `0`.
* `PTX.Cand.cause_of_aliasFenced`, for every candidate, fence proxy reading and causality shape:
  aliases with an alias proxy fence after the first and before the second in base causality are
  in causality order.
* `PTX.Cand.not_ppBase_alias`, for every candidate and fence proxy reading: aliases are not in
  proxy-preserved base causality order when no event is an alias proxy fence.

GPUCoreTest/PTXAlias.lean has the instances: aliases ordered through an alias proxy fence and
not ordered without it, on a one-thread candidate and on a candidate whose path crosses a
barrier.
-/

@[expose] public section

namespace GPUCore.PTX

namespace Cand

variable (X : Cand)

/-- **Between events of one view, proxy-preserved base causality is round 111's relation**
(R-SAMEADDR), for every candidate, fence proxy reading and events `a` and `b` of
one view (`Label.view`): `a` precedes `b` in base causality, they overlap, and both act in the
generic proxy or both act in the same proxy and are of the same CTA. -/
@[stratum U]
theorem ppBase_sameView_iff (fp : FenceProxy) {a b : X.E} (hv : (X.lab a).view = (X.lab b).view) :
    X.PPBase fp a b ↔ X.Base fp a b ∧ (X.lab a).Overlap (X.lab b) ∧
      (((X.lab a).actsIn fp = some .generic ∧ (X.lab b).actsIn fp = some .generic) ∨
        ((X.lab a).actsIn fp = (X.lab b).actsIn fp ∧ (X.lab a).SameCta (X.lab b))) := by
  constructor
  · rintro ⟨hb, ho, ⟨-, h⟩ | ⟨hne, -⟩⟩
    · exact ⟨hb, ho, h⟩
    · exact absurd hv hne
  · rintro ⟨hb, ho, h⟩
    exact ⟨hb, ho, .inl ⟨hv, h⟩⟩

/-- **On a candidate of one view, proxy-preserved base causality is round 111's relation**
(R-SAMEADDR), for every candidate all of whose labels have the view `0` (the
default, so every candidate written before audit 104 F6), fence proxy reading and events
(`Cand.ppBase_sameView_iff`). -/
@[stratum U]
theorem ppBase_oneView_iff (fp : FenceProxy) (hv : ∀ e, (X.lab e).view = 0) (a b : X.E) :
    X.PPBase fp a b ↔ X.Base fp a b ∧ (X.lab a).Overlap (X.lab b) ∧
      (((X.lab a).actsIn fp = some .generic ∧ (X.lab b).actsIn fp = some .generic) ∨
        ((X.lab a).actsIn fp = (X.lab b).actsIn fp ∧ (X.lab a).SameCta (X.lab b))) :=
  X.ppBase_sameView_iff fp ((hv a).trans (hv b).symm)

/-- **Aliases ordered through an alias proxy fence are in causality order** (PTX ISA 9.5 §8.9.5), for every candidate, fence proxy reading and causality shape: when `a` and `b`
are aliases (`Label.Alias`), `f` is an alias proxy fence (`Label.IsAliasFence`), and `a` precedes
`f` and `f` precedes `b` in base causality, `a` precedes `b` in proxy-preserved base causality, so
in causality order. -/
@[stratum U]
theorem cause_of_aliasFenced (fp : FenceProxy) (cs : CausalityShape) {a b f : X.E}
    (ha : (X.lab a).Alias (X.lab b)) (hf : (X.lab f).IsAliasFence) (h₁ : X.Base fp a f)
    (h₂ : X.Base fp f b) : X.Cause fp cs a b :=
  .inl ⟨Relation.TransGen.trans h₁ h₂, ha.1, .inr ⟨ha.2, f, hf, h₁, h₂⟩⟩

/-- **Without an alias proxy fence, events of two views are not in proxy-preserved base causality
order** (PTX ISA 9.5 §8.9.5), for every candidate and fence proxy reading: when
`a` and `b` have different views (`Label.view`) and no event of the candidate is an alias proxy
fence (`Label.IsAliasFence`). -/
@[stratum U]
theorem not_ppBase_alias (fp : FenceProxy) {a b : X.E} (hv : (X.lab a).view ≠ (X.lab b).view)
    (hf : ∀ f, ¬ (X.lab f).IsAliasFence) : ¬ X.PPBase fp a b := by
  rintro ⟨-, -, ⟨hv', -⟩ | ⟨-, f, hf', -⟩⟩
  · exact hv hv'
  · exact hf f hf'

end Cand

end GPUCore.PTX
