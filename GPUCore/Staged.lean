module

public import GPUCore.Contract

/-!
# The D1 certificate (audit GPU-01: F6-STAGED)

REDESIGN.md 4.3's `StagedCert`, over the executions of an `ExecSpace` (GPUCore/Progress.lean) and
a contract (GPUCore/Contract.lean), with the one field whose meaning the library can state: the
ordering field, `OrderCert` ("every conflicting pair of the skeleton has a witness built from
edge kinds and `chain`").

* `StagedCert W Pair`: a D1 certificate for the pairs `Pair`, with its ordering field `order`.
* `StagedCert.Check c M X ends`: the check of `c` on the execution `X`, under the meaning `M` of
  the steps of its witnesses, for the pairs with the ends `ends`. It is the conjunction of the
  checks of its fields, so today the ordering check `OrderCert.Orders`. REDESIGN.md's
  `StagedCert.check : StagedCert I P → Bool` reads the certificate alone; here the check reads an
  execution, since `OrderCert.Orders` does: the library has no skeleton of a program whose pairs
  a static check could read.
* `StagedCert.laws`, `StagedCert.ord` and `StagedCert.raceFree`: the consumers of a checked
  certificate, from `OrderCert.laws`, `OrderCert.ord` and `OrderCert.raceFree`.

The other fields of REDESIGN.md 4.3 are absent, each since no structure of `ExecSpace`, `Contract`
or `StepMeaning` gives it a meaning (a field the check cannot read would be accepted unread):
* stages and steering: they assign a stage to each event of the program's skeleton and speak of
  "every possible writer of its bytes, over all values" of a read that steers control, an
  address, a mask, a trip count, a collective operand, a job descriptor or a resource request.
  `ExecSpace` has the events of each execution only (`Ev X`), no skeleton shared by executions,
  no edge kinds of event pairs, and no classification of the reads that steer;
* protocol words: `ExecSpace` has words and polls (`Word`, `awaited`), but not the writes the
  launch fixes in location, value and count, nor a poll's exit predicate;
* lag: mbarrier phases are not in `ExecSpace` (the CTA barrier phases of GPUCore/PTXBar.lean are
  PTX labels, not a field of every space);
* poll forms: the release and acquire patterns of PTX §8.8 are qualifiers of PTX labels, which a
  contract over an arbitrary `ExecSpace` does not see;
* lifetimes and resources: the orders that REDESIGN.md 3.3 and 3.5 ask of peer shared memory,
  fabric submission and TMEM ownership are not stated by `ExecSpace` (which has `resClosed`
  only);
* the commuting-RMW alternative of the ordering field (a pair of RMWs that commute exactly, with
  unused results no read observes unordered): `ExecSpace` has no RMW operation or result, so
  every pair needs a witness, the conservative choice (fewer certificates are accepted).
-/

@[expose] public section

namespace GPUCore

variable {S : ExecSpace} {W : LawVocab}

/-- A D1 certificate for the pairs `Pair` (REDESIGN.md 4.3's `StagedCert`): its
ordering field, an `OrderCert`. The module docstring lists the absent fields and why. -/
structure StagedCert (W : LawVocab) (Pair : Type) where
  /-- The ordering field: the steps of the ordering witness of each pair. -/
  order : OrderCert W Pair

/-- `c.Check M X ends`, the check of the certificate `c` on the execution `X`:
the check of each of its fields; today the ordering check, that the steps of each pair's witness
lead from its first event to its second, each through its relation under `M`
(`OrderCert.Orders`). -/
def StagedCert.Check {C : Contract S W} {Pair : Type} (c : StagedCert W Pair) (M : StepMeaning C)
    {L : S.Launch} (X : S.Exec L) (ends : Pair → S.Loc × S.Ev X × S.Ev X) : Prop :=
  c.order.Orders M X ends

/-- **The check of a certificate is the check of its ordering field** (for every contract,
certificate, meaning of steps, execution and ends of the pairs). -/
theorem StagedCert.check_iff {C : Contract S W} {Pair : Type} (c : StagedCert W Pair)
    (M : StepMeaning C) {L : S.Launch} (X : S.Exec L) (ends : Pair → S.Loc × S.Ev X × S.Ev X) :
    c.Check M X ends ↔ c.order.Orders M X ends :=
  Iff.rfl

/-- **The D1 consumer of a certificate** (for every contract, certificate and raw-consistent
execution; `OrderCert.laws`): D1's laws at the endpoint rules the certificate uses, with the edge
laws of its edge steps, give the law of every step of every witness and an acyclic order. -/
@[stratum U]
theorem StagedCert.laws {C : Contract S W} {Pair : Type} (c : StagedCert W Pair)
    [h : D1Laws C c.order.endpoints]
    (he : ∀ p k, OrderStep.edge k ∈ c.order.witness p → Provides C (.edge k))
    {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) :
    (∀ p, ∀ s ∈ c.order.witness p, C.Holds s.law X) ∧ C.OrdAcyclic X :=
  c.order.laws (h := h) he X hX

/-- **A checked certificate orders its pairs** (for every contract, certificate, meaning of
steps, raw-consistent execution and ends of the pairs; `OrderCert.ord`): when `C` provides D1's
laws at the endpoint rules that `c` uses and the edge laws of its edge steps, and `c`'s check
passes on `X`, each pair is ordered from its first event to its second by `C.ord` at its
location, transitively, and not the other way. -/
@[stratum U]
theorem StagedCert.ord {C : Contract S W} {Pair : Type} (c : StagedCert W Pair)
    (M : StepMeaning C) [h : D1Laws C c.order.endpoints]
    (he : ∀ p k, OrderStep.edge k ∈ c.order.witness p → Provides C (.edge k))
    {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) (ends : Pair → S.Loc × S.Ev X × S.Ev X)
    (ho : c.Check M X ends) (p : Pair) :
    Relation.TransGen (C.ord X (ends p).1) (ends p).2.1 (ends p).2.2 ∧
      ¬ Relation.TransGen (C.ord X (ends p).1) (ends p).2.2 (ends p).2.1 :=
  c.order.ord M (h := h) he X hX ends ho p

/-- **A checked certificate that covers the conflicts excludes a race** (for every contract,
certificate, meaning of steps, execution and ends of the pairs; `OrderCert.raceFree`): when the
law of every step of every witness holds on `X`, every witness is one step (`OrderCert.Direct`),
`c`'s check passes on `X` and its pairs cover the conflicts that `C` does not exempt
(`Contract.Covers`), `X` has no race under `C`. -/
@[stratum U]
theorem StagedCert.raceFree {C : Contract S W} {Pair : Type} (c : StagedCert W Pair)
    (M : StepMeaning C) {L : S.Launch} (X : S.Exec L) (ends : Pair → S.Loc × S.Ev X × S.Ev X)
    (hl : ∀ p, ∀ s ∈ c.order.witness p, C.Holds s.law X) (hd : c.order.Direct)
    (ho : c.Check M X ends) (hc : C.Covers X ends) : ¬ C.Race X :=
  c.order.raceFree M X ends hl hd ho hc

end GPUCore
