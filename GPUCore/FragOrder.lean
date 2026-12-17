module

public import GPUCore.CandIso
public import GPUCore.Par

/-!
# Orders of PTX candidates that the value theorem uses

Lemmas about the relations of a PTX candidate (`PTX.Cand`), for every candidate, that need none of
the fragment's syntax, split from GPUCore/Frag.lean in round 180 with their names and statements
unchanged; GPUCore/Frag.lean imports this module publicly, so `import GPUCore.Frag` provides every
declaration here:
* `Frag.Terminates`: every event of the candidate is reached at `Cand.PreservedRfBar`;
* `transGen_or_split` and `po_of_transGen`: paths of a union, and of a transitive program order
  (`exists_linear`, a finite acyclic relation has a linear extension, is declared in
  GPUCore/Par.lean since round 186, which this module imports publicly);
* `not_plain_of_kind` and `byte_of_sameBytes`: labels;
* `sync_path`, `sync_chain` and `base_barNeeds_acyclic`: base causality and the barrier waits
  (`Cand.BarNeeds`) have no cycle when `Cand.PreservedRfBar` and the Fence-SC order have none;
  `acyclic_of_noWait`: with no barrier wait, the waits add no cycle to a strict order;
* `barHold_of_equiv`: a hold (`Cand.BarHold`) carries over along an equivalence that keeps labels;
* `valueCom`: reads-from, coherence of distinct overlapping writes, and from-reads;
  `IsWeakInterleaving`: an interleaving that numbers a candidate, without the holds; `scByte`: the
  sequential byte an interleaving gives a read;
* `hsaHB_of_noRace`: with no HSA-race, a terminating candidate's conflicting pairs are ordered by
  HSA-happens-before or exempt (`Cand.HsaExempt`);
* `hsaHB_reach` and `hsa_barNeeds_acyclic`: in a terminating candidate whose conflicting pairs
  HSA-happens-before orders, an HSA-happens-before path is preserved (`Cand.PreservedRfBar`)
  between its ends, and HSA-happens-before with the barrier waits (`Cand.BarNeeds`) has no cycle.
-/

@[expose] public section

namespace GPUCore.Frag

/-- `Terminates X`: every event of the candidate `X` is reached (`Replay.Reached`) at
`Cand.PreservedRfBar`, the relation at which `ptxSpace.done` reads a thread's exit as reached; in particular every exit is. A candidate of `Cands` need not terminate: it is a
graph, and may represent a hang (GPUCoreTest/Frag.lean's `cr_not_terminates`; a matched-order
program's candidates terminate, `mt_terminates`). -/
def Terminates (X : PTX.Cand) : Prop := ∀ e, Replay.Reached X.PreservedRfBar e

section

open PTX

/-- A path of `r ∪ s` is a path of `r` alone or passes through an `s` edge (for every two relations
and path). -/
theorem transGen_or_split {α : Type} {r s : α → α → Prop} {a b : α}
    (h : Relation.TransGen (fun a b => r a b ∨ s a b) a b) :
    Relation.TransGen r a b ∨ ∃ x y, s x y ∧
      Relation.ReflTransGen (fun a b => r a b ∨ s a b) a x ∧
      Relation.ReflTransGen (fun a b => r a b ∨ s a b) y b := by
  induction h with
  | single h =>
    rcases h with h | h
    · exact .inl (.single h)
    · exact .inr ⟨_, _, h, .refl, .refl⟩
  | tail hab hbc ih =>
    rcases hbc with h | h
    · rcases ih with ih | ⟨x, y, hs, h1, h2⟩
      · exact .inl (ih.tail h)
      · exact .inr ⟨x, y, hs, h1, h2.tail (.inl h)⟩
    · exact .inr ⟨_, _, h, hab.to_reflTransGen, .refl⟩

/-- A path of program order is a program-order edge, when program order is transitive (`PoOrder`;
for every candidate). -/
theorem po_of_transGen {X : Cand} (hpo : X.PoOrder) {a b : X.E}
    (h : Relation.TransGen X.po a b) : X.po a b := by
  induction h with
  | single h => exact h
  | tail _ h ih => exact hpo.2.1 _ _ _ ih h

/-- A label whose kind is neither a read nor a write is no plain access (for every label and
kind). -/
theorem not_plain_of_kind {l : Label} {k : Kind} (h : l.kind = k) (hr : k ≠ .read)
    (hw : k ≠ .write) : ¬ l.Plain :=
  fun hp => hp.elim (fun h' => hr (h.symm.trans h')) fun h' => hw (h.symm.trans h')

/-- A memory operation on the bytes of a label accesses each byte that label accesses (for every
two labels with `Label.SameBytes` and byte). -/
theorem byte_of_sameBytes {l l' : Label} (hm : l.IsMem) (hs : l.SameBytes l') {ℓ : ℕ}
    (h : l'.Byte ℓ) : l.Byte ℓ :=
  ⟨hm, by rw [hs.1]; exact h.2.1, by rw [hs.1, hs.2]; exact h.2.2⟩

/-- **A synchronization edge is a path of waits and the Fence-SC order from a non-plain or
releasing event** (for every well-formed candidate, fence proxy reading and edge of
synchronizes-with, `Cand.SW`, or of `Cand.BarNeeds`): two `fence.sc` are one Fence-SC edge; a
barrier arrive and its wait, and a hold, are one `Cand.BarNeeds` edge from an arrive, an exit, or
the wait itself; a release pattern, observation order and an acquire pattern are kept program
order (`Cand.Preserved`: a fence is no plain access, and a memory operation on the bytes of the
strong write or read overlaps it) around a chain of reads-from. Its source is not plain, or
releasing (a release pattern's), so program order into it is kept. -/
@[stratum U]
theorem sync_path {X : Cand} (hwf : X.WellFormed) {fp : FenceProxy} {x d : X.E}
    (h : X.SW fp x d ∨ X.BarNeeds x d) :
    (¬ (X.lab x).Plain ∨ (X.lab x).Releasing) ∧
      Relation.TransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) x d := by
  rcases h with (⟨hx, -, hsc⟩ | hb | ⟨w, r, ⟨-, -, hrel, hxw⟩, ⟨-, -, -, hrd⟩, hobs, -⟩) | hn
  · exact ⟨.inl (not_plain_of_kind hx.1 (by decide) (by decide)), .single (.inr hsc)⟩
  · exact ⟨.inl (not_plain_of_kind hb.1 (by decide) (by decide)),
      .single (.inl (.inr (.inr (.inl (.inl hb)))))⟩
  · refine ⟨.inr hrel, ?_⟩
    have hobs' : Relation.TransGen (fun w r => X.MS fp w r ∧ ∃ ℓ, X.rf w r ℓ) w r := hobs
    have hrf : Relation.TransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) w r :=
      Relation.TransGen.mono (r := fun w r => X.MS fp w r ∧ ∃ ℓ, X.rf w r ℓ)
        (p := fun a b => X.PreservedRfBar a b ∨ X.sc a b) (fun _ _ h => .inl (.inr (.inl h.2)))
        _ _ hobs'
    obtain ⟨m, ℓ, hm⟩ : ∃ m ℓ, X.rf w m ℓ := by
      obtain ⟨m, ⟨-, ℓ, h⟩, -⟩ := Relation.TransGen.head'_iff.1 hobs'
      exact ⟨m, ℓ, h⟩
    obtain ⟨m', ℓ', hm'⟩ : ∃ m ℓ, X.rf m r ℓ := by
      obtain ⟨m, -, -, ℓ, h⟩ := Relation.TransGen.tail'_iff.1 hobs'
      exact ⟨m, ℓ, h⟩
    have h1 : Relation.ReflTransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) x w := by
      rcases hxw with rfl | ⟨hpo, hk | ⟨hmem, hs⟩⟩
      · exact .refl
      · exact .single (.inl (.inl ⟨hpo, .inl (not_plain_of_kind hk (by decide) (by decide))⟩))
      · have hbw := (hwf.1 w m ℓ hm).2.2.1
        exact .single (.inl (.inl ⟨hpo,
          .inr (.inr (.inr (.inr (.inl ⟨ℓ, byte_of_sameBytes hmem hs hbw, hbw⟩))))⟩))
    have h2 : Relation.ReflTransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) r d := by
      rcases hrd with rfl | ⟨hpo, hk | ⟨hmem, hs⟩⟩
      · exact .refl
      · exact .single (.inl (.inl ⟨hpo,
          .inr (.inl (not_plain_of_kind hk (by decide) (by decide)))⟩))
      · have hbr := (hwf.1 m' r ℓ' hm').2.2.2
        exact .single (.inl (.inl ⟨hpo,
          .inr (.inr (.inr (.inr (.inl ⟨ℓ', hbr, byte_of_sameBytes hmem hs hbr⟩))))⟩))
    exact Relation.TransGen.trans_left (Relation.TransGen.trans_right h1 hrf) h2
  · refine ⟨.inl ?_, .single (.inl (.inr (.inr (.inl hn))))⟩
    rcases hn with hb | ⟨hw, _, _, _, ⟨hk, -⟩ | ⟨rfl, -⟩⟩
    · exact not_plain_of_kind hb.1 (by decide) (by decide)
    · exact not_plain_of_kind hk (by decide) (by decide)
    · exact not_plain_of_kind hw (by decide) (by decide)

/-- Along a path of program order, synchronizes-with (`Cand.SW`) and `Cand.BarNeeds` from `a` to
`c`, some `m` that `a` reaches at `Cand.PreservedRfBar` and the Fence-SC order is `c` or before
`c` in program order (for every well-formed candidate and fence proxy reading): program order is
transitive (`Cand.PoOrder`), and each other edge is such a path from a non-plain or releasing
event (`sync_path`), into which program order is kept (`Cand.Preserved`). -/
@[stratum U]
theorem sync_chain {X : Cand} (hwf : X.WellFormed) {fp : FenceProxy} {a c : X.E}
    (h : Relation.ReflTransGen (fun a b => X.po a b ∨ X.SW fp a b ∨ X.BarNeeds a b) a c) :
    ∃ m, Relation.ReflTransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) a m ∧
      (m = c ∨ X.po m c) := by
  induction h with
  | refl => exact ⟨a, .refl, .inl rfl⟩
  | tail _ hbc ih =>
    obtain ⟨m, hm, hmc⟩ := ih
    rcases hbc with h | h
    · rcases hmc with rfl | h'
      · exact ⟨m, hm, .inr h⟩
      · exact ⟨m, hm, .inr (hwf.2.2.2.2.2.2.1 _ _ _ h' h)⟩
    · obtain ⟨hx, hp⟩ := sync_path hwf h
      refine ⟨_, ?_, .inl rfl⟩
      rcases hmc with rfl | h'
      · exact hm.trans hp.to_reflTransGen
      · refine (hm.tail (.inl (.inl ⟨h', ?_⟩))).trans hp.to_reflTransGen
        rcases hx with hx | hx
        · exact .inr (.inl hx)
        · exact .inr (.inr (.inr (.inl hx)))

/-- **Base causality and the barrier waits have no cycle when `Cand.PreservedRfBar` and the
Fence-SC order have none** (for every well-formed candidate and fence proxy reading): a cycle of
program order alone is against `Cand.PoOrder`; one with an edge of synchronizes-with (`Cand.SW`)
or `Cand.BarNeeds` gives a cycle of `Cand.PreservedRfBar` and the Fence-SC order through that
edge's end (`sync_chain`, `sync_path`). With no `fence.sc` event the premise is that every event
is reached (`Terminates`; `ptx95_value_of_terminates`). -/
@[stratum U]
theorem base_barNeeds_acyclic {X : Cand} (hwf : X.WellFormed) {fp : FenceProxy}
    (hsc : ∀ a, ¬ Relation.TransGen (fun a b => X.PreservedRfBar a b ∨ X.sc a b) a a) (a : X.E) :
    ¬ Relation.TransGen (fun a b => X.Base fp a b ∨ X.BarNeeds a b) a a := by
  intro h
  have hstep : ∀ a b, X.Base fp a b ∨ X.BarNeeds a b →
      Relation.TransGen (fun a b => X.po a b ∨ (X.SW fp a b ∨ X.BarNeeds a b)) a b := by
    intro a b hab
    rcases hab with hb | hn
    · exact Relation.TransGen.mono (r := fun a b => X.po a b ∨ X.SW fp a b)
        (p := fun a b => X.po a b ∨ (X.SW fp a b ∨ X.BarNeeds a b))
        (fun _ _ h => h.elim .inl fun h => .inr (.inl h)) _ _ hb
    · exact .single (.inr (.inr hn))
  have h' : Relation.TransGen (fun a b => X.po a b ∨ (X.SW fp a b ∨ X.BarNeeds a b)) a a :=
    Relation.TransGen.lift' (r := fun a b => X.Base fp a b ∨ X.BarNeeds a b)
      (p := fun a b => X.po a b ∨ (X.SW fp a b ∨ X.BarNeeds a b)) id hstep a a h
  rcases transGen_or_split (r := X.po) (s := fun a b => X.SW fp a b ∨ X.BarNeeds a b) h' with
    hp | ⟨x, y, hxy, h1, h2⟩
  · exact hwf.2.2.2.2.2.1 a (po_of_transGen hwf.2.2.2.2.2 hp)
  · obtain ⟨m, hm, hmx⟩ := sync_chain hwf (h2.trans h1)
    obtain ⟨hx, hp⟩ := sync_path hwf hxy
    refine hsc y ?_
    rcases hmx with rfl | h'
    · exact Relation.TransGen.trans_right hm hp
    · refine Relation.TransGen.trans_right hm (Relation.TransGen.head (.inl (.inl ⟨h', ?_⟩)) hp)
      rcases hx with hx | hx
      · exact .inr (.inl hx)
      · exact .inr (.inr (.inr (.inl hx)))

/-- **With no barrier wait, the barrier waits add no cycle** (for every candidate and transitive,
irreflexive relation `hb`, when no event is a barrier wait): every `Cand.BarNeeds` edge ends at a
wait (`Cand.BarNeeds.wait`), so a cycle of `hb` and `Cand.BarNeeds` is a cycle of `hb`. -/
@[stratum U]
theorem acyclic_of_noWait {X : Cand} {hb : X.E → X.E → Prop}
    (htr : ∀ a b c, hb a b → hb b c → hb a c) (hirr : ∀ a, ¬ hb a a)
    (hk : ∀ a, (X.lab a).kind ≠ .barWait) (a : X.E) :
    ¬ Relation.TransGen (fun a b => hb a b ∨ X.BarNeeds a b) a a := by
  have h' : ∀ b, Relation.TransGen (fun a b => hb a b ∨ X.BarNeeds a b) a b → hb a b := by
    intro b hab
    induction hab with
    | single h => exact h.resolve_right fun hn => hk _ hn.wait
    | tail _ h ih => exact htr _ _ _ ih (h.resolve_right fun hn => hk _ hn.wait)
  exact fun h => hirr a (h' a h)

/-- **A hold carries over along an equivalence that keeps the labels** (for every two candidates,
equivalence of their events with `hl` and hold of the second, `Cand.BarHold`): a hold reads only
labels, and the equivalence is onto. -/
@[stratum U]
theorem barHold_of_equiv {X Y : Cand} (f : X.E ≃ Y.E) (hl : ∀ a, Y.lab (f a) = X.lab a)
    {a b : X.E} (h : Y.BarHold (f a) (f b)) : X.BarHold a b := by
  obtain ⟨hw, x, hc, hu, hx⟩ := h
  obtain ⟨x, rfl⟩ := f.surjective x
  simp only [hl] at hw hc hx
  refine ⟨hw, x, hc, fun ⟨c, h1, h2, h3, h4⟩ => hu ⟨f c, by simp only [hl]; exact ⟨h1, h2, h3, h4⟩⟩,
    ?_⟩
  rcases hx with hx | ⟨h1, h2⟩
  · exact .inl hx
  · exact .inr ⟨f.injective h1, fun y hy => by
      simpa only [hl] using h2 (f y) (by simpa only [hl] using hy)⟩

/-- The communication edges the value theorem orders a candidate's events by: reads-from at some
byte, coherence between distinct overlapping writes, and from-reads (`Cand.FR`). -/
def valueCom (X : Cand) (a b : X.E) : Prop :=
  (∃ ℓ, X.rf a b ℓ) ∨ (X.co a b ∧ (X.lab a).Overlap (X.lab b) ∧ a ≠ b) ∨ X.FR a b

/-- `IsWeakInterleaving X tr e`: `IsInterleaving` without the holds (the witness
of the s178 `ptx95_value`): the interleaving `tr` is valid (`PTX.Interleaving.Valid`: dependencies
and barrier synchronization go forwards) and numbers the events of `X` by `e` with `X`'s labels,
program order, dependencies and reads-from, the last write of each byte before the read
(`PTX.Interleaving.LastWrite`); an event that holds a barrier wait (`Cand.BarHold`) may come after
the wait. -/
def IsWeakInterleaving (X : Cand) (tr : Interleaving) (e : X.E ≃ Fin tr.n) : Prop :=
  tr.Valid ∧ (∀ a, tr.lab (e a) = X.lab a) ∧ (∀ a b, X.po a b ↔ tr.toCand.po (e a) (e b)) ∧
    (∀ a b, X.dep a b ↔ tr.dep (e a) (e b)) ∧ (∀ a b, X.sdep a b ↔ tr.sdep (e a) (e b)) ∧
    ∀ w r ℓ, X.rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ

open Classical in
/-- `scByte tr wb init i ℓ`: the value of the byte `ℓ` that the event `i` of the interleaving `tr`
reads under sequential consistency: the byte `wb j ℓ` written by the last write `j` of `ℓ` before
`i` (`PTX.Interleaving.LastWrite`), or `init ℓ` when there is none. -/
noncomputable def scByte (tr : Interleaving) (wb : Fin tr.n → ℕ → UInt8) (init : ℕ → UInt8)
    (i : Fin tr.n) (ℓ : ℕ) : UInt8 :=
  if h : ∃ j, tr.LastWrite j i ℓ then wb (Classical.choose h) ℓ else init ℓ

/-- **Without an HSA-race, a terminating candidate's conflicting pairs are ordered or exempt** (for
every terminating candidate with no HSA-race, `Cand.HsaRace`, HSA-3.12.4-RACE): every event is
reached (`Terminates`), so each conflicting pair is ordered one way by HSA-happens-before or exempt
(`Cand.HsaExempt`: atomic, of the same bytes, with inclusive scopes). -/
@[stratum U]
theorem hsaHB_of_noRace {X : Cand} (hT : Terminates X) (hr : ¬ X.HsaRace) {a b : X.E} {ℓ : ℕ}
    (h : X.Conflict a b ℓ) : X.HsaHB a b ∨ X.HsaHB b a ∨ X.HsaExempt a b := by
  by_contra hn
  exact hr ⟨a, b, ℓ, ⟨h, hT a, hT b⟩, fun h' => hn (.inl h'), fun h' => hn (.inr (.inl h')),
    fun h' => hn (.inr (.inr h'))⟩

/-- **HSA-happens-before reaches its end through `Cand.PreservedRfBar`** (for every finite
well-formed candidate that terminates, with `Cand.HsaHbCo` and its conflicting pairs ordered by
HSA-happens-before, `Cand.HsaHB`): an HSA-happens-before path from `a` to `b` is program order, or
reaches by `Cand.PreservedRfBar` an event `m` that is not plain or is acquiring and is `b` or
before `b` in program order. Each synchronization step starts at a releasing or non-plain event
and ends at an acquiring or non-plain one (`Cand.HsaSSO`, and the fenced barrier law
`Cand.HsaBarSync`, whose fences and barrier operations are not plain), so the program order next
to it is preserved (`Cand.Preserved`); a scoped synchronization reads from its write or from a
later write `w` in coherence, which conflicts with its write and so follows it in
HSA-happens-before (`Cand.HsaHbCo` excludes the other way), by induction along the well-founded
`Cand.PreservedRfBar` order of a terminating candidate (`Replay.forall_reached_iff`). -/
@[stratum U]
theorem hsaHB_reach {X : Cand} [Finite X.E] (hwf : X.WellFormed) (hT : Terminates X)
    (hco : X.HsaHbCo) (hrace : ∀ a b ℓ, X.Conflict a b ℓ → X.HsaHB a b ∨ X.HsaHB b a)
    {a b : X.E} (h : X.HsaHB a b) :
    X.po a b ∨ ∃ m, Relation.TransGen X.PreservedRfBar a m ∧
      (¬ (X.lab m).Plain ∨ (X.lab m).Acquiring) ∧ (m = b ∨ X.po m b) := by
  classical
  have hac := (Replay.forall_reached_iff.1 hT).2
  have hpo : X.PoOrder := hwf.2.2.2.2.2
  have : IsTrans X.E (Relation.TransGen X.PreservedRfBar) :=
    ⟨fun _ _ _ => Relation.TransGen.trans⟩
  have : Std.Irrefl (Relation.TransGen X.PreservedRfBar) := ⟨hac⟩
  have hgood : ∀ m z, X.po m z → (¬ (X.lab m).Plain ∨ (X.lab m).Acquiring) →
      X.PreservedRfBar m z :=
    fun m z h hm => .inl ⟨h, hm.elim .inl fun h => .inr (.inr (.inl h))⟩
  have hfin : ∀ x c, (X.po x c → X.PreservedRfBar x c) → (X.po x c ∨ ∃ m,
      Relation.TransGen X.PreservedRfBar x m ∧ (¬ (X.lab m).Plain ∨ (X.lab m).Acquiring) ∧
        (m = c ∨ X.po m c)) → Relation.TransGen X.PreservedRfBar x c := by
    rintro x c hp (h | ⟨m, hm, hg, rfl | hmc⟩)
    exacts [.single (hp h), hm, hm.tail (hgood m c hmc hg)]
  have hop : ∀ e, X.HsaBarOp e → ¬ (X.lab e).Plain := fun e he =>
    he.elim (fun h => not_plain_of_kind h (by decide) (by decide))
      fun h => not_plain_of_kind h (by decide) (by decide)
  have hbar : ∀ x y, X.HsaBarSync x y → Relation.TransGen X.PreservedRfBar x y := by
    rintro x y ⟨hfx, -, -, -, -, A, W, hxA, -, hAW, hW, hWy⟩
    have step : ∀ u v, (X.HsaBarOp u ∧ X.HsaBarOp v ∧ (X.po u v ∨ X.HsaBarPart u v)) →
        X.PreservedRfBar u v := fun u v ⟨hu, _, h⟩ =>
      h.elim (fun h => hgood u v h (.inl (hop u hu))) fun h => .inr (.inr (.inl (.inl h.1)))
    exact (Relation.TransGen.head (hgood x A hxA (.inl (not_plain_of_kind hfx (by decide)
      (by decide)))) (Relation.TransGen.mono step A W hAW)).tail
      (hgood W y hWy (.inl (not_plain_of_kind hW (by decide) (by decide))))
  refine (Finite.wellFounded_of_trans_of_irrefl (Relation.TransGen X.PreservedRfBar)).induction
    (C := fun b => ∀ a, X.HsaHB a b → X.po a b ∨ ∃ m, Relation.TransGen X.PreservedRfBar a m ∧
      (¬ (X.lab m).Plain ∨ (X.lab m).Acquiring) ∧ (m = b ∨ X.po m b)) b ?_ a h
  intro b ih a h
  have hsplit : ∀ c, X.HsaHB a c → Relation.TransGen X.po a c ∨ ∃ x y,
      Relation.ReflTransGen X.HsaStep a x ∧ (X.HsaSSO x y ∨ X.HsaBarSync x y) ∧
        Relation.ReflTransGen X.po y c := by
    intro c hc
    change Relation.TransGen X.HsaStep a c at hc
    induction hc with
    | single h =>
      rcases h with h | h
      exacts [.inl (.single h), .inr ⟨_, _, .refl, h, .refl⟩]
    | tail hab hbc ih' =>
      rcases hbc with h | h
      · rcases ih' with ih' | ⟨x, y, h1, hs, h2⟩
        exacts [.inl (ih'.tail h), .inr ⟨x, y, h1, hs, h2.tail h⟩]
      · exact .inr ⟨_, _, hab.to_reflTransGen, h, .refl⟩
  rcases hsplit b h with hp | ⟨x, y, hax, hxy, hyb⟩
  · exact .inl (po_of_transGen hpo hp)
  have hy : ¬ (X.lab y).Plain ∨ (X.lab y).Acquiring :=
    hxy.elim (fun h => .inr h.2.2.2.2.2.1) fun h => .inr h.2.2.2.1
  have hx : ¬ (X.lab x).Plain ∨ (X.lab x).Releasing :=
    hxy.elim (fun h => .inr h.2.2.1) fun h => .inr h.2.1
  have hyb' : y = b ∨ X.po y b := by
    rcases Relation.reflTransGen_iff_eq_or_transGen.1 hyb with h | h
    exacts [.inl h.symm, .inr (po_of_transGen hpo h)]
  have hto : ∀ z, Relation.TransGen X.PreservedRfBar z y →
      Relation.TransGen X.PreservedRfBar z b := fun z hz =>
    hyb'.elim (fun h => h ▸ hz) fun h => hz.tail (hgood y b h hy)
  have hxyT : Relation.TransGen X.PreservedRfBar x y := by
    rcases hxy with h | h
    · obtain ⟨ℓ, hr | ⟨w, hcw, hwr⟩⟩ := h.2.2.2.2.2.2.2.2
      · exact .single (.inr (.inl ⟨ℓ, hr⟩))
      have hwy : X.PreservedRfBar w y := .inr (.inl ⟨ℓ, hwr⟩)
      by_cases hxw : x = w
      · subst hxw; exact .single hwy
      obtain ⟨-, -, hbw, hby⟩ := hwf.1 w y ℓ hwr
      have hbx : (X.lab x).Byte ℓ := byte_of_sameBytes (.inr h.1) h.2.2.2.2.2.2.1 hby
      have hhb : X.HsaHB x w :=
        (hrace x w ℓ ⟨hxw, hbx, hbw, .inl h.1⟩).resolve_right (hco x w hcw)
      exact (hfin x w (fun hp => .inl ⟨hp, .inr (.inr (.inr (.inr (.inl ⟨ℓ, hbx, hbw⟩))))⟩)
        (ih w (hto w (.single hwy)) x hhb)).tail hwy
    · exact hbar x y h
  refine .inr ⟨y, ?_, hy, hyb'⟩
  rcases Relation.reflTransGen_iff_eq_or_transGen.1 hax with h | hax
  · exact h ▸ hxyT
  · exact (hfin a x (fun hp => .inl ⟨hp, hx.elim (fun h => .inr (.inl h))
      fun h => .inr (.inr (.inr (.inl h)))⟩) (ih x (hto x hxyT) a hax)).trans hxyT

/-- **HSA-happens-before and the barrier waits have no cycle in a terminating candidate** (for
every finite well-formed candidate that terminates, with `Cand.HsaHbCo`, `Cand.HsaHbAcyclic` and
its conflicting pairs ordered by HSA-happens-before): a cycle with no `Cand.BarNeeds` edge is one of
HSA-happens-before; a cycle through such an edge, which ends at a barrier wait, becomes by
`hsaHB_reach` a cycle of `Cand.PreservedRfBar` through the wait, which `Terminates` excludes. -/
@[stratum U]
theorem hsa_barNeeds_acyclic {X : Cand} [Finite X.E] (hwf : X.WellFormed) (hT : Terminates X)
    (hco : X.HsaHbCo) (hirr : X.HsaHbAcyclic)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → X.HsaHB a b ∨ X.HsaHB b a) (a : X.E) :
    ¬ Relation.TransGen (fun a b => X.HsaHB a b ∨ X.BarNeeds a b) a a := by
  intro h
  have hac := (Replay.forall_reached_iff.1 hT).2
  have hpo : X.PoOrder := hwf.2.2.2.2.2
  rcases transGen_or_split h with h | ⟨x, y, hxy, h1, h2⟩
  · have key : ∀ c, Relation.TransGen X.HsaHB a c → X.HsaHB a c := fun c hc => by
      induction hc with
      | single h => exact h
      | tail _ h ih => exact Relation.TransGen.trans ih h
    exact hirr a (key a h)
  have hK : ∀ z, Relation.ReflTransGen (fun a b => X.HsaHB a b ∨ X.BarNeeds a b) y z →
      ∃ m, Relation.ReflTransGen X.PreservedRfBar y m ∧
        (¬ (X.lab m).Plain ∨ (X.lab m).Acquiring) ∧ (m = z ∨ X.po m z) := by
    intro z hz
    induction hz with
    | refl => exact ⟨y, .refl, .inl (not_plain_of_kind hxy.wait (by decide) (by decide)), .inl rfl⟩
    | @tail b c _ hst ih =>
      obtain ⟨m, hm, hg, hmb⟩ := ih
      have hyb : Relation.ReflTransGen X.PreservedRfBar y b := by
        rcases hmb with rfl | hmb
        exacts [hm, hm.tail (.inl ⟨hmb, hg.elim .inl fun h => .inr (.inr (.inl h))⟩)]
      rcases hst with hst | hst
      · rcases hsaHB_reach hwf hT hco hrace hst with hp | ⟨m', hm', hg', hmc⟩
        · refine ⟨m, hm, hg, .inr ?_⟩
          rcases hmb with rfl | hmb
          exacts [hp, hpo.2.1 _ _ _ hmb hp]
        · exact ⟨m', hyb.trans hm'.to_reflTransGen, hg', hmc⟩
      · exact ⟨c, hyb.tail (.inr (.inr (.inl hst))),
          .inl (not_plain_of_kind hst.wait (by decide) (by decide)), .inl rfl⟩
  obtain ⟨m, hm, hg, hmx⟩ := hK x (h2.trans h1)
  have hyx : Relation.ReflTransGen X.PreservedRfBar y x := by
    rcases hmx with rfl | hmx
    exacts [hm, hm.tail (.inl ⟨hmx, hg.elim .inl fun h => .inr (.inr (.inl h))⟩)]
  exact hac y (Relation.TransGen.tail' hyx (.inr (.inr (.inl hxy))))

end

end GPUCore.Frag
