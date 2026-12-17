module

public import GPUCore.ParInst
public import GPUCore.Rounds

/-!
# Round programs at PTX95, the HSA model and SC

GPUCore/Rounds.lean's round value theorem at a candidate (`PTX.Cand`) of each memory contract,
through GPUCore/ParInst.lean's `candGraph` (B301's `runBlock_hw`, part (a)). A
candidate embeds a round program `P` (over bytes) at a map `f` of `P`'s events to its events
(`Par.Rounds.CandEmbeds`) when each fiber of `f` is of one round, one worker and one phase (the
bytes of one access: a four-byte store is the image of four writes of `P`), the
candidate's reads and writes are the images of `P`'s, at their bytes, and `f` sends each worker's
order, at distinct images, into the candidate's program order; the barriers are each contract's.

* `Par.Rounds.cand_round_value`: for every synchronization edges `s` whose closure with program
  order has the value laws (`Frag.ValueLaws`) and no cycle, and that hold from the image of every
  arrival at a barrier of `P` to the image of every wait at it: the candidate's graph is race free
  and the image of each read has the round value (`Par.Rounds.RoundValue`: it returns the value
  of the image of the last write of the rounds up to its own; `Par.Rounds.value_of_embed`).
* `Par.Rounds.ptx95_round_value`: at PTX95 (R-BAR-PHASE, `Cand.BarSW` from each arrival to each
  wait), under `Frag.ptx95_seq`'s premises.
* `Par.Rounds.amd_round_value`: at the HSA model with fenced barriers (AMDGPU-BAR-SW,
  `Cand.HsaBarSync` from the image of each arrival to the image of each wait: the images are the
  release fence before the barrier arrive and the acquire fence after the barrier wait, as in
  GPUCoreTest/FragAMD.lean's `fstagedP`), at every HSA-consistent candidate.
* `Par.Rounds.sc_round_value`: at SC (`Cand.BarSW`), at every SC-consistent candidate.

The negative control is GPUCore/Rounds.lean's `Par.Rounds.laws_unsynced` (GPUCoreTest/Rounds.lean
`swap_stale`): without the barriers the round value theorem fails at a graph with the laws. No
theorem here builds a candidate. GPUCoreTest/RoundsFrag.lean builds, for one round program of
four-byte accesses at two sizes, a candidate of `Frag.Cands` of its fragment program that embeds
it, at SC, PTX95 and (fenced) the HSA model, and a candidate of the program without its barriers
that every contract allows, with a stale read; it proves, at every round count, that every
candidate of that program embeds it, with each barrier in the contract's edges (PTX95, SC and,
fenced, the HSA model). That every candidate of the fragment program of every round program embeds
it is B301's rest.
-/

@[expose] public section

namespace GPUCore.Par.Rounds

open PTX GPUCore.Frag

/-- **A candidate embeds a round program** at `f` (for every round program `P` over bytes,
candidate `X` and map `f` of `P`'s events to `X`'s events): two events of `P` with one image are
of one round, one worker and one phase (the bytes of one access of `X`: `P`'s locations are
bytes, so a multibyte read or write of `X` is the image of one read or write of `P` per byte);
`X`'s reads and writes are the images of `P`'s, at their bytes; and `f` sends two steps of a
worker in order with distinct images into `X`'s program order. -/
structure CandEmbeds (P : Rounds ℕ) (X : Cand) (f : P.Ev → X.E) : Prop where
  fiber : ∀ x y, f x = f y → x.1 = y.1 ∧ x.2.1 = y.2.1 ∧ P.phase x = P.phase y
  rd : ∀ a ℓ, (X.lab a).IsRead ∧ (X.lab a).Byte ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ
  wr : ∀ a ℓ, (X.lab a).IsWrite ∧ (X.lab a).Byte ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ
  po : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → X.po (f x) (f y)

/-- **The round value at the image of a read** `y` of `ℓ` (for every round program `P` over
bytes, map `f` of its events and values `rv`, `wv`, `init`): the image of `y` returns the value of
the image of the write of `ℓ` in the latest round up to `y`'s that writes `ℓ`, and `init ℓ` when
no round up to `y`'s writes it (`Par.Rounds.value_of_embed`'s conclusion after race freedom). -/
def RoundValue {P : Rounds ℕ} {E : Type} (f : P.Ev → E) {V : Type} (rv wv : E → ℕ → V)
    (init : ℕ → V) (y : P.Ev) (ℓ : ℕ) : Prop :=
  (∀ x, P.wloc x = some ℓ → (x.1 : ℕ) ≤ y.1 →
    (∀ x', P.wloc x' = some ℓ → (x'.1 : ℕ) ≤ y.1 → (x'.1 : ℕ) ≤ x.1) → rv (f y) ℓ = wv (f x) ℓ) ∧
  ((∀ x, P.wloc x = some ℓ → (y.1 : ℕ) < x.1) → rv (f y) ℓ = init ℓ)

/-- **The round value theorem at a candidate** (for every finite candidate `X`, synchronization
edges `s` at whose closure with program order `X` has the value laws and no cycle, well-formed
`X` whose reads-from joins distinct events, round program `P` over bytes with `DisjointWrites`,
and map `f` at which `X` embeds `P`, `CandEmbeds`): if `f` sends every arrival at a barrier of
`P` and wait at it to an `s` edge, then `candGraph X s` is race free and, at values `rv`, `wv`,
`init` as in `par_value`, the image of every read `y` of `ℓ` has the round value (`RoundValue`):
it returns the value of the image of the write of `ℓ` in the latest round up to `y`'s that
writes `ℓ`, and `init ℓ` when none does. `Par.Rounds.value_of_embed` at `candGraph X s`, the laws
`laws_of_valueLaws`. -/
@[stratum U]
theorem cand_round_value {P : Rounds ℕ} (hD : P.DisjointWrites) {X : Cand} [Finite X.E]
    {s : X.E → X.E → Prop} (hVL : ValueLaws X (Relation.TransGen fun a b => X.po a b ∨ s a b))
    (hwf : X.WellFormed) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r)
    (hcyc : ∀ a, ¬ Relation.TransGen (fun a b => X.po a b ∨ s a b) a a) {f : P.Ev → X.E}
    (hE : CandEmbeds P X f) (hbar : ∀ x y, P.Bar x y → s (f x) (f y)) {V : Type}
    (rv wv : X.E → ℕ → V) (init : ℕ → V) (hv : ∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ)
    {y : P.Ev} {ℓ : ℕ} (hy : P.rloc y = some ℓ) :
    (candGraph X s).RaceFree ∧ RoundValue f rv wv init y ℓ :=
  have : Finite (candGraph X s).E := ‹Finite X.E›
  value_of_embed (G := candGraph X s) hD (fun x y h => ⟨(hE.fiber x y h).1, (hE.fiber x y h).2.2⟩)
    hE.rd hE.wr (fun x y h h' hne => .single (.inl ⟨hE.po x y h h' hne, kindOp_ne_copy _⟩))
    (fun x y h => .single (.inr (.inl (hbar x y h)))) (laws_of_valueLaws hVL hwf hrfne)
    (fun a h => hcyc a (candGraph_hb.1 h)) rv wv init hv hi hy

/-- **The round value theorem at PTX95** (`Frag.ptx95_seq`'s premises: for every finite
candidate `X` and option at which PTX95 allows it, of one view and the generic proxy, with base
causality order irreflexive and reads-from joining distinct events; every round program `P` with
`DisjointWrites` and map `f` at which `X` embeds `P`, `CandEmbeds`, with the image of every
arrival at a barrier of `P` synchronizing with the image of every wait at it, `Cand.BarSW`):
`cand_round_value` at the synchronization edges `Cand.SW`, the value laws `Frag.ptx95_laws`. -/
@[stratum U]
theorem ptx95_round_value {P : Rounds ℕ} (hD : P.DisjointWrites) {X : Cand} [Finite X.E]
    {o : PTXOptions} (hA : X.Allowed o) (hvw : ∀ a b, (X.lab a).view = (X.lab b).view)
    (hg : ∀ a, (X.lab a).Generic) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r)
    (hirr : ∀ a, ¬ X.Base o.fenceProxy a a) {f : P.Ev → X.E} (hE : CandEmbeds P X f)
    (hbar : ∀ x y, P.Bar x y → X.BarSW (f x) (f y)) {V : Type} (rv wv : X.E → ℕ → V)
    (init : ℕ → V) (hv : ∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ)
    {y : P.Ev} {ℓ : ℕ} (hy : P.rloc y = some ℓ) :
    (candGraph X (X.SW o.fenceProxy)).RaceFree ∧ RoundValue f rv wv init y ℓ :=
  cand_round_value (s := X.SW o.fenceProxy) hD (ptx95_laws hA hvw hg) hA.1 hrfne hirr hE
    (fun x y h => Or.inr (Or.inl (hbar x y h))) rv wv init hv hi hy

/-- **The round value theorem at the HSA model with fenced barriers** (for every finite
HSA-consistent candidate `X` whose reads-from joins distinct events, every round program `P`
with `DisjointWrites` and map `f` at which `X` embeds `P`, `CandEmbeds`, with the image of every
arrival at a barrier of `P` synchronizing through a barrier with the image of every wait at it,
`Cand.HsaBarSync`: the images are a release fence before a barrier arrive and an acquire fence
after the wait it executes before, the arrive and the wait out of `f`'s range):
`cand_round_value` at the synchronization edges `Cand.HsaSSO` and `Cand.HsaBarSync`, the value
laws `Frag.amd_laws`, the cycle premise `Cand.HsaHbAcyclic`. -/
@[stratum U]
theorem amd_round_value {P : Rounds ℕ} (hD : P.DisjointWrites) {X : Cand} [Finite X.E]
    (hX : X.AMDConsistent) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r) {f : P.Ev → X.E}
    (hE : CandEmbeds P X f) (hbar : ∀ x y, P.Bar x y → X.HsaBarSync (f x) (f y)) {V : Type}
    (rv wv : X.E → ℕ → V) (init : ℕ → V) (hv : ∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ)
    {y : P.Ev} {ℓ : ℕ} (hy : P.rloc y = some ℓ) :
    (candGraph X fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b).RaceFree ∧
      RoundValue f rv wv init y ℓ :=
  cand_round_value (s := fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) hD (amd_laws hX) hX.1 hrfne
    hX.2.2.2.1 hE (fun x y h => Or.inr (hbar x y h)) rv wv init hv hi hy

/-- **The round value theorem at SC** (for every finite SC-consistent candidate `X`, every round
program `P` with `DisjointWrites` and map `f` at which `X` embeds `P`, `CandEmbeds`, with the
image of every arrival at a barrier of `P` synchronizing with the image of every wait at it,
`Cand.BarSW`): `cand_round_value` at the synchronization edges communication order, `Cand.BarSW`
and the Fence-SC order, the value laws `sc_valueLaws`, the cycle premise
`Cand.SCConsistent.acyclic`. -/
@[stratum U]
theorem sc_round_value {P : Rounds ℕ} (hD : P.DisjointWrites) {X : Cand} [Finite X.E]
    (hX : X.SCConsistent) {f : P.Ev → X.E} (hE : CandEmbeds P X f)
    (hbar : ∀ x y, P.Bar x y → X.BarSW (f x) (f y)) {V : Type} (rv wv : X.E → ℕ → V)
    (init : ℕ → V) (hv : ∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ)
    {y : P.Ev} {ℓ : ℕ} (hy : P.rloc y = some ℓ) :
    (candGraph X fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b).RaceFree ∧
      RoundValue f rv wv init y ℓ :=
  cand_round_value (s := fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) hD (sc_valueLaws hX) hX.1
    (fun _ _ _ => sc_rf_ne hX) hX.acyclic hE (fun x y h => Or.inr (Or.inl (hbar x y h))) rv wv
    init hv hi hy

end GPUCore.Par.Rounds
