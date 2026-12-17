module

public import GPUCore.PTX95

/-!
# D1's laws of `PTX95`, and the replayed executions of `ptxSpace`

T-SC, the first group below (from `PTX.Interleaving` to `PTX95.tsc`), was moved unchanged from the
end of GPUCore/PTX95.lean at round 117 (PTX95.lean's size bound, before audit 116 H1), and
`PTX.barCycle` and its lemmas, which follow it, at round 116 (PTX95.lean's size bound, before
audit 115 H1). The next three groups were moved from the end of GPUCore/PTX95.lean at round 115
(2ca67d36, which changed no declaration; audit 114: PTX95.lean was at its size bound);
audit 114 M2 then corrected the docstrings of `HangCert.reached` and `HangCert.reached_hw`. The
next three groups are new, and so are the last two.

Imports: these declarations are not exposed by importing `GPUCore.PTX95` alone, as
they were before round 115 (the 17 moved then: `PTX95.provides_ordAcyclic`,
`PTX95.not_provides_ordAcyclic`, `PTX95.d1Laws_iff`, `PTX95.d1Laws`, `PTX.Prog.ofTraces`,
`PTX95.d1Laws_ofTraces`, `PTX95.not_d1Laws`, `PTX.ptxSpace_reached_of_admissible`,
`PTX.SpaceObs.RawCounted`, `PTX.SpaceObs.RawCounted.countedSteps_eq_top`,
`PTX.SpaceObs.card_le_countedSteps_of_replayed`, `PTX.SpaceObs.rawCounted_of_reached`,
`PTX.Cand.PoRf`, `PTX.Cand.PoRf.exists_numbering`, `PTX.Interleaving.reached_poRf`,
`HangCert.reached`, `HangCert.reached_hw`) or before round 116 (the 8 of `barCycle`:
`PTX.barCycleKind`, `PTX.barCycle`, `PTX.barCycle_not_isWrite`, `PTX.barCycle_not_rmw`,
`PTX.barCycle_not_fenceSC`, `PTX.barCycle_isMem`, `PTX.barCycle_allowed`, `PTX.barCycle_cause`)
or before round 117 (the 18 of T-SC, listed in GPUCore/PTX95.lean's header). A module that uses
them imports `GPUCore.PTXLaws`.

* T-SC (REDESIGN.md 4.2): `PTX.Interleaving`, an interleaving of labelled events, its candidate
  `PTX.Interleaving.toCand` (reads-from the last write per byte, coherence and the Fence-SC order
  from trace order), `PTX.Interleaving.wellFormed` (its candidate is well formed; audit 138 H1,
  new at round 139), `PTX.tsc_ptx95` (a race-free valid interleaving satisfies the clauses of
  every option) and `PTX95.tsc` at the contract.
* `PTX.barCycle` (BUGS.md B120): a thread that waits at a barrier before its own arrive, with
  `PTX.barCycle_allowed` (it satisfies the clauses of every option) and `PTX.barCycle_cause` (its
  read precedes itself in causality order).
* `PTX95.provides_ordAcyclic` and `PTX95.not_provides_ordAcyclic` (BUGS.md B120): `ordAcyclic` for
  programs of valid interleavings, and not with `barCycle`.
* D1's laws (audit GPU-01): `PTX95.d1Laws_iff`, `PTX95.d1Laws`, `PTX.Prog.ofTraces`,
  `PTX95.d1Laws_ofTraces` and `PTX95.not_d1Laws`; and `PTX95.d1Laws_but_ordAcyclic` (audit 138
  H2, new at round 139): every component of D1's laws but `ordAcyclic`, for every program, so that
  a program with `barCycle` lacks exactly `ordAcyclic` of them, not all.
* Replayed executions (B160) and the old replay relation:
  `PTX.ptxSpace_reached_of_admissible`, `PTX.SpaceObs.RawCounted`,
  `PTX.SpaceObs.card_le_countedSteps_of_replayed`, `PTX.Cand.PoRf`,
  `PTX.Interleaving.reached_poRf`, `HangCert.reached` and `HangCert.reached_hw`.
* A cycle suffices for rejection: `PTX.ptxSpace_not_admissible_of_cycle`, at
  `Cand.PreservedRfDep`. Admission excludes more than its cycles: an acyclic
  relation can leave an event unreached (GPUCoreTest/Replay.lean's `pred_not_reached`).
* Observers that admit every replayed candidate: `PTX.SpaceObs.AdmitsReplayed`,
  with `PTX.SpaceObs.AdmitsReplayed.mem_ax_iff`, the termination transfers
  `PTX.SpaceObs.AdmitsReplayed.terminates_iff` (`Ax`) and `complete_of_terminates_hw` (`Hw`), and
  their general forms over an observer that admits them up to a numeric check:
  `PTX.SpaceObs.AdmitsReplayedUpTo`, with `mem_ax`, `complete_of_terminates`,
  `complete_of_terminates_hw` and `terminates_iff`.
* The readings of bd1594a7 over observers that replay at `Cand.PreservedRfBar`:
  `PTX.SpaceObs.ReplaysBar`, `PTX.ptxSpace_reached_of_admissible_of_replaysBar`,
  `PTX.SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar`,
  `HangCert.reached_of_replaysBar` and `HangCert.reached_hw_of_replaysBar`.
* Causality order among reached events: `PTX.Cand.endpointOK_restrict`,
  `PTX.Cand.restrict_cause_or` (what causality order of the restriction to a set
  ends at, an event of the set, a barrier wait or an acquire; `reached_or`'s content before
  audit 116 H2) and its corollary `PTX.Cand.RCause.reached_or`.
* T-SC from race freedom on reached traces: `PTX95.tsc_of_reached` and
  `PTX95.tsc_of_cert`.
-/

@[expose] public section

namespace GPUCore

open PTX

variable {P : Prog} {O : SpaceObs P} {o o' : PTXOptions}

/-! ## T-SC for `PTX95` (REDESIGN.md 4.2, `tsc_ptx95`) -/

namespace PTX

/-- An interleaving of PTX events (REDESIGN.md 4.2's traces, with PTX labels): `n` events in trace
order, their labels, and the syntactic and semantic dependency relations between them. -/
structure Interleaving where
  /-- The number of events. -/
  n : ℕ
  /-- The label of each event, in trace order. -/
  lab : Fin n → Label
  /-- The syntactic dependency relation. -/
  dep : Fin n → Fin n → Prop
  /-- The semantic dependency relation. -/
  sdep : Fin n → Fin n → Prop

namespace Interleaving

variable (tr : Interleaving)

/-- `w` is the last write to the byte `ℓ` before the read `r` in trace order: `w` precedes `r`,
writes `ℓ`, `r` reads `ℓ`, and no write between them writes `ℓ`. -/
def LastWrite (w r : Fin tr.n) (ℓ : ℕ) : Prop :=
  w < r ∧ (tr.lab w).IsWrite ∧ (tr.lab w).Byte ℓ ∧ (tr.lab r).IsRead ∧ (tr.lab r).Byte ℓ ∧
    ∀ w', w < w' → w' < r → (tr.lab w').IsWrite → ¬ (tr.lab w').Byte ℓ

/-- The candidate of the interleaving `tr` (REDESIGN.md 4.2: coherence order and the Fence-SC order
from trace order): its events and labels; program order, trace order within a thread (one
`Label.SameThread`); each byte of
a read read from the last write to it before the read, and from no write when there is none (the
initial value); coherence, trace order on writes; the Fence-SC order, trace order on `fence.sc`;
and the dependencies of `tr`. -/
abbrev toCand : Cand where
  E := Fin tr.n
  lab := tr.lab
  po a b := a < b ∧ (tr.lab a).SameThread (tr.lab b)
  rf w r ℓ := tr.LastWrite w r ℓ
  co a b := a < b ∧ (tr.lab a).IsWrite ∧ (tr.lab b).IsWrite
  sc a b := a < b ∧ (tr.lab a).IsFenceSC ∧ (tr.lab b).IsFenceSC
  dep := tr.dep
  sdep := tr.sdep

/-- `tr` is valid: its dependencies follow trace order, and each barrier wait follows every
arrive of its barrier, phase and CTA (`Cand.BarSW`, R-BAR-PHASE). -/
def Valid : Prop :=
  (∀ a b, tr.dep a b → a < b) ∧ (∀ a b, tr.sdep a b → a < b) ∧
    ∀ a b : Fin tr.n, tr.toCand.BarSW a b → a < b

/-- **Program order of an interleaving is transitive** (BUGS.md B181's first
half), for every interleaving: it is trace order within one thread (`toCand`: `a < b` and one
qualified thread, `Label.SameThread`), and both are transitive. So `applies_of_sizeCert_at` and
`applies_of_sizeCert` take their premise `ht` from it at a program whose candidates are
interleavings. A program's candidates in general (`Prog.cands`) need not have transitive program
order (GPUCoreTest/PTX95.lean's `chain_not_trans`). -/
@[stratum U]
theorem po_trans : ∀ a b d : tr.toCand.E, tr.toCand.po a b → tr.toCand.po b d → tr.toCand.po a d :=
  fun _ _ _ h h' => ⟨h.1.trans h'.1, Eq.trans h.2 h'.2⟩

/-- A relation inside trace order has its transitive closure inside trace order. -/
theorem lt_of_transGen {r : Fin tr.n → Fin tr.n → Prop} (hr : ∀ a b, r a b → a < b)
    {a b : Fin tr.n} (h : Relation.TransGen r a b) : a < b := by
  induction h with
  | single h => exact hr _ _ h
  | tail _ h ih => exact ih.trans (hr _ _ h)

/-- In trace order, a read of the byte `ℓ` that a write of `ℓ` precedes has a last write to `ℓ`
before it (`LastWrite`): in the candidate of `tr`, it reads `ℓ` from a write, not the initial
value. -/
theorem exists_lastWrite {w r : Fin tr.n} {ℓ : ℕ} (hwr : w < r) (hw : (tr.lab w).IsWrite)
    (hb : (tr.lab w).Byte ℓ) (hr : (tr.lab r).IsRead) (hb' : (tr.lab r).Byte ℓ) :
    ∃ w', tr.LastWrite w' r ℓ := by
  classical
  let S := Finset.univ.filter fun w' : Fin tr.n =>
    w' < r ∧ (tr.lab w').IsWrite ∧ (tr.lab w').Byte ℓ
  have hS : S.Nonempty := ⟨w, Finset.mem_filter.2 ⟨Finset.mem_univ _, hwr, hw, hb⟩⟩
  obtain ⟨-, hm₁, hm₂, hm₃⟩ := Finset.mem_filter.1 (S.max'_mem hS)
  exact ⟨S.max' hS, hm₁, hm₂, hm₃, hr, hb', fun w' h₁ h₂ h₃ h₄ =>
    absurd (S.le_max' w' (Finset.mem_filter.2 ⟨Finset.mem_univ _, h₂, h₃, h₄⟩)) (not_le.2 h₁)⟩

/-- In the candidate of `tr`, a read of the byte `ℓ` from before the write `w` in coherence
(`Cand.ReadsBefore`, the initial value included) comes no later than `w` in trace order. -/
@[stratum U]
theorem readsBefore_le {r w : Fin tr.n} {ℓ : ℕ} (h : tr.toCand.ReadsBefore r w ℓ) : r ≤ w := by
  obtain ⟨hw, hb, ⟨w', hrf, hco⟩ | ⟨hr, hb', hn⟩⟩ := h
  · exact not_lt.1 fun h => hrf.2.2.2.2.2 w hco.1 h hw hb
  · exact not_lt.1 fun h => (tr.exists_lastWrite h hw hb hr hb').elim hn

/-- From-reads follows trace order in the candidate of `tr`: a write that a read reads a byte
from before in coherence (`Cand.ReadsBefore`, the initial value included) comes after the read. -/
@[stratum U]
theorem fr_lt {r w : Fin tr.n} (h : tr.toCand.FR r w) : r < w := by
  obtain ⟨hne, ℓ, h⟩ := h
  exact lt_of_le_of_ne (tr.readsBefore_le h) hne

/-- Observation order follows trace order in the candidate of `tr`, for every fence proxy
reading. -/
theorem obsOrd_lt (fp : FenceProxy) {a b : Fin tr.n} (h : tr.toCand.ObsOrd fp a b) : a < b :=
  tr.lt_of_transGen (fun _ _ h => h.2.choose_spec.1) h

/-- Synchronizes-with follows trace order in the candidate of a valid `tr`, for every fence
proxy reading. -/
@[stratum U]
theorem sw_lt {tr : Interleaving} (hw : tr.Valid) (fp : FenceProxy) {a b : Fin tr.n}
    (h : tr.toCand.SW fp a b) : a < b := by
  rcases h with ⟨_, _, h⟩ | h | ⟨w, r, hrel, hacq, hobs, _⟩
  · exact h.1
  · exact hw.2.2 a b h
  · have h₁ : a ≤ w := by
      rcases hrel.2.2.2 with h | ⟨h, _⟩
      · exact le_of_eq h
      · exact le_of_lt h.1
    have h₂ : r ≤ b := by
      rcases hacq.2.2.2 with h | ⟨h, _⟩
      · exact le_of_eq h.symm
      · exact le_of_lt h.1
    exact lt_of_le_of_lt h₁ (lt_of_lt_of_le (tr.obsOrd_lt fp hobs) h₂)

/-- Base causality order follows trace order in the candidate of a valid `tr`, for every fence
proxy reading. -/
@[stratum U]
theorem base_lt {tr : Interleaving} (hw : tr.Valid) (fp : FenceProxy) {a b : Fin tr.n}
    (h : tr.toCand.Base fp a b) : a < b :=
  tr.lt_of_transGen (fun _ _ h => h.elim (fun h => h.1) (sw_lt hw fp)) h

/-- Causality order follows trace order in the candidate of a valid `tr`, for every fence
proxy reading and causality shape. -/
@[stratum U]
theorem cause_lt {tr : Interleaving} (hw : tr.Valid) (fp : FenceProxy) (cs : CausalityShape)
    {a b : Fin tr.n} (h : tr.toCand.Cause fp cs a b) : a < b := by
  rcases h with h | ⟨z, hs, hp⟩
  · exact base_lt hw fp h.1
  · refine lt_trans ?_ (base_lt hw fp hp.1)
    rcases hs with h | h | ⟨_, h⟩
    · exact tr.obsOrd_lt fp h
    · exact tr.fr_lt h
    · exact h.1

/-- **Causality order is acyclic** in the candidate of a valid `tr` (the law `ordAcyclic`,
BUGS.md B120), for every option: it follows trace order (`cause_lt`). -/
@[stratum U]
theorem ordAcyclic {tr : Interleaving} (hw : tr.Valid) (o : PTXOptions) :
    tr.toCand.holds o .ordAcyclic := fun a h =>
  lt_irrefl a (tr.lt_of_transGen (fun _ _ => cause_lt hw _ _) h)

/-- The candidate of `tr` has no thin air over either dependency relation when `tr` is well
formed. -/
@[stratum U]
theorem noThinAir {tr : Interleaving} (hw : tr.Valid) (d : Dep) : tr.toCand.NoThinAir d := by
  intro a h
  refine lt_irrefl a (tr.lt_of_transGen ?_ h)
  rintro x y (h | ⟨ℓ, h⟩)
  · cases d
    · exact hw.1 x y h
    · exact hw.2.1 x y h
  · exact h.1

/-- **The candidate of every interleaving is well formed** (`Cand.WellFormed`),
for every interleaving, valid or not: reads-from takes a byte from the last write to it before the
read (`LastWrite`), so from at most one write; coherence relates writes and the Fence-SC order
`fence.sc`; and program order, trace order within a thread, relates events of one thread and is a
strict order with finitely many predecessors of each event that relates any two distinct events of
one thread. The first component of `tsc_ptx95`'s proof until round 139, which moved it here for
`Interleaving.scConsistent_iff` (GPUCore/SCContract.lean). -/
@[stratum U]
theorem wellFormed : tr.toCand.WellFormed := by
  refine ⟨fun _ _ _ h => ⟨h.2.1, h.2.2.2.1, h.2.2.1, h.2.2.2.2.1⟩, ?_, fun _ _ h => ⟨h.2.1, h.2.2⟩,
    fun _ _ h => ⟨h.2.1, h.2.2⟩, fun _ _ h => h.2, fun a h => lt_irrefl a h.1,
    fun _ _ _ h h' => ⟨h.1.trans h'.1, Eq.trans h.2 h'.2⟩, fun _ => Set.toFinite _,
    fun a b h => (lt_trichotomy a b).elim (fun h' => .inr (.inl ⟨h', h⟩))
      fun h' => h'.elim .inl fun h' => .inr (.inr ⟨h', Eq.symm h⟩)⟩
  -- reads-from takes each byte of a read from at most one write
  intro w w' r ℓ h h'
  rcases lt_trichotomy w w' with hl | hl | hl
  · exact absurd h'.2.2.1 (h.2.2.2.2.2 w' hl h'.1 h'.2.1)
  · exact hl
  · exact absurd h.2.2.1 (h'.2.2.2.2.2 w hl h.1 h.2.1)

end Interleaving

/-- **Every event of a valid interleaving's candidate is reached when each barrier wait follows
every event that holds it** (for every valid
interleaving, `Interleaving.Valid`, in which `Cand.BarHold` goes forwards, and every event): program
order and reads-from go forwards in trace order, and so do barrier synchronization and the
dependencies in a valid interleaving, and the holds by hypothesis (`Cand.reached_of_order` at the
event's position). So `ptxSpace` reads such an interleaving's candidates as before audit 107 H1
(`ptxSpace_started_iff_of_reached` and its companions). Before audit 108 H1 the replay relation
left out barrier synchronization, and this took no validity; before audit 109 H2 it took no
premise on `Cand.BarHold`, and the wait of the one thread `[barWait, exit]`, which never arrives,
was reached (scratch/s110/b/verify/R109-H2.lean). At the old relation, all of program order and
reads-from (`Cand.PoRf`), every event is reached with no premise (`Interleaving.reached_poRf`). -/
@[stratum U]
theorem Interleaving.reached (tr : Interleaving) (hw : tr.Valid)
    (hh : ∀ a b : Fin tr.n, tr.toCand.BarHold a b → a < b) (e : Fin tr.n) :
    Replay.Reached tr.toCand.PreservedRfBar e :=
  tr.toCand.reached_of_order (fun e => e.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1)
    (fun a b h => h.elim (hw.2.2 a b) (hh a b)) (fun a b h => h.elim (hw.1 a b) (hw.2.1 a b))
    (fun _ => Set.toFinite _) e

/-- **Every event of a valid interleaving with no barrier wait is reached** (for every
valid interleaving none of whose events is a barrier wait, and every event of it): at
`Cand.PreservedRfBar` (`Interleaving.reached`, whose premise on `Cand.BarHold` holds since a hold
ends at a wait). So its candidate's races under `PTX95` are its data races
(`PTX95.race_iff_of_reached`). -/
@[stratum U]
theorem Interleaving.reached_of_noWait (tr : Interleaving) (hw : tr.Valid)
    (hn : ∀ i, (tr.lab i).kind ≠ .barWait) (e : Fin tr.n) :
    Replay.Reached tr.toCand.PreservedRfBar e :=
  tr.reached hw (fun _ b h => absurd h.1 (hn b)) e

/-- **T-SC for `PTX95` from the absence of a racing pair of writes** (for every option and every
valid interleaving): if no two writes of its candidate (`Interleaving.toCand`) that share a byte
race under the option's fence proxy reading and causality shape, it satisfies every clause of the
option. The proof reads race freedom only at the clause on two overlapping writes, so a candidate
whose only races are between a read and a write is allowed. `tsc_ptx95` is the case of no data race
at all. -/
@[stratum U]
theorem tsc_ww (o : PTXOptions) {tr : Interleaving} (hw : tr.Valid)
    (hr : ∀ w w' ℓ, (tr.lab w).IsWrite → (tr.lab w').IsWrite → tr.toCand.Conflict w w' ℓ →
      ¬ tr.toCand.Racy o.fenceProxy o.causality w w') : tr.toCand.Allowed o := by
  refine ⟨tr.wellFormed, ⟨fun w h => lt_irrefl w h.1,
    fun _ _ _ h h' => ⟨h.1.trans h'.1, h.2.1, h'.2.2⟩, ?_, ?_⟩, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · -- coherence relates every two distinct writes
    intro w w' hne hw₁ hw₂ _ _
    exact (lt_or_gt_of_ne hne).imp (fun h => ⟨h, hw₁, hw₂⟩) (fun h => ⟨h, hw₂, hw₁⟩)
  · -- no two overlapping racing writes: no racing pair of writes
    rintro w w' hw₁ hw₂ ⟨ℓ, hb, hb'⟩ hrc hco
    exact hr w w' ℓ hw₁ hw₂ ⟨ne_of_lt hco.1, hb, hb', .inl hw₁⟩ hrc
  · -- coherence
    exact fun w w' hw₁ hw₂ _ hc => ⟨Interleaving.cause_lt hw _ _ hc, hw₁, hw₂⟩
  · -- single-copy atomicity
    rintro r w - - - ⟨⟨ℓ, -, hrf⟩, ℓ', h⟩
    exact absurd (tr.readsBefore_le h) (not_le.2 hrf.1)
  · -- read-modify-write atomicity
    rintro a w - - - - ⟨⟨ℓ, h⟩, hco⟩
    exact absurd (tr.readsBefore_le h) (not_le.2 hco.1)
  · -- serial atomics on every memory kind
    rintro k a b ⟨hne, ha, hb, -⟩
    exact ⟨(lt_or_gt_of_ne hne).imp (fun h => ⟨h, .inr ha, .inr hb⟩)
      (fun h => ⟨h, .inr hb, .inr ha⟩), fun hab =>
        ⟨fun ℓ h => absurd (tr.readsBefore_le h) (not_le.2 hab.1),
          fun ℓ w hrf => ⟨ne_of_lt (hrf.1.trans hab.1), fun h => lt_asymm (hrf.1.trans hab.1) h.1⟩⟩⟩
  · -- causality
    exact ⟨fun r w ℓ hc hrf => lt_asymm (Interleaving.cause_lt hw _ _ hc) hrf.1,
      fun w r ℓ hc h => absurd (tr.readsBefore_le h) (not_le.2 (Interleaving.cause_lt hw _ _ hc))⟩
  · -- SC per location
    intro _ _ _ _ a _ h
    refine lt_irrefl a (tr.lt_of_transGen ?_ h)
    rintro x y ⟨-, -, h | ⟨ℓ, h⟩ | h | h⟩
    · exact h.1
    · exact h.1
    · exact h.1
    · exact tr.fr_lt h
  · -- Fence-SC
    cases o.fenceSC with
    | absent => trivial
    | base => exact fun _ _ h₁ h₂ _ hb => ⟨Interleaving.base_lt hw _ hb, h₁, h₂⟩
    | full => exact tr.toCand.fenceSCAx_cause _ _
  · -- the SC-order axioms
    exact fun _ => ⟨fun f h => lt_irrefl f h.1, fun _ _ _ h h' => ⟨h.1.trans h'.1, h.2.1, h'.2.2⟩,
      fun f₁ f₂ hne h₁ h₂ _ => (lt_or_gt_of_ne hne).imp (fun h => ⟨h, h₁, h₂⟩)
        (fun h => ⟨h, h₂, h₁⟩)⟩
  · -- No-Thin-Air
    cases o.nta with
    | absent => trivial
    | syntactic => exact Interleaving.noThinAir hw .syn
    | semantic => exact Interleaving.noThinAir hw .sem

/-- **T-SC for `PTX95`** (REDESIGN.md 4.2, `tsc_ptx95`), for every option and every valid
interleaving: if its candidate (`Interleaving.toCand`) has no data race under the option's fence
proxy reading and causality shape, it satisfies every clause of the option (`tsc_ww`, which asks
only that no two writes race). -/
@[stratum U]
theorem tsc_ptx95 (o : PTXOptions) {tr : Interleaving} (hw : tr.Valid)
    (hr : ¬ tr.toCand.DataRace o.fenceProxy o.causality) : tr.toCand.Allowed o :=
  tsc_ww o hw fun w w' ℓ _ _ hc hrc => hr ⟨w, w', ℓ, hc, hrc⟩

end PTX

/-- **T-SC for `PTX95`** at the contract (REDESIGN.md 4.2), for every program, observations, option
and launch: a candidate that is the candidate of a valid interleaving and has no data race
(`Cand.DataRace`, of every two events) satisfies the clauses of `PTX95 o`. Before audit 114 H1
the premise read `¬ (PTX95 P O o).Race X`, then the same proposition (`PTX95.race_iff` was
`Iff.rfl` onto `Cand.DataRace`); the races of `PTX95 o` are now those of reached events, which do
not give the clauses (`PTX95.race_iff_of_reached` converts when every event is reached). -/
@[stratum U]
theorem PTX95.tsc {L : Launch} (X : (ptxSpace P O).Exec L) {tr : PTX.Interleaving}
    (hX : X.1 = tr.toCand) (hw : tr.Valid) (hr : ¬ X.1.DataRace o.fenceProxy o.causality) :
    (PTX95 P O o).Consistent X := by
  obtain ⟨Y, hY⟩ := X
  subst hX
  exact tsc_ptx95 o hw hr

namespace PTX

/-- The kinds of the events of `barCycle`: the wait of a CTA barrier, a read and the arrive of
that barrier, in program order. -/
def barCycleKind (i : Fin 3) : Kind :=
  if i = 0 then .barWait else if i = 1 then .read else .barArrive

/-- **A causality cycle through a barrier** (BUGS.md B120): one thread waits at the CTA barrier 0
in phase 0, reads the byte 0 of device memory (weak, CTA scope, naming no proxy), and then
arrives at the barrier in phase 0. Its program order is the order of `Fin 3`, and it has no
reads-from, coherence, Fence-SC order or dependency. The arrive synchronizes with the earlier
wait (`BarSW`, R-BAR-PHASE), so the read precedes itself in base causality order: a thread that
waits for its own later arrival hangs, but the clauses of `PTX95` do not exclude the candidate. -/
def barCycle : Cand where
  E := Fin 3
  lab i :=
    { kind := barCycleKind i, sem := .weak, scope := .cta, thread := 0, cta := 0, cluster := 0,
      gpu := 0, proxy := none, addr := 0, size := 1, bar := 0, phase := 0, mem := .device }
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `barCycle` writes. -/
theorem barCycle_not_isWrite : ∀ e : Fin 3, ¬ (barCycle.lab e).IsWrite := by
  unfold Label.IsWrite; decide

/-- No event of `barCycle` is a read-modify-write. -/
theorem barCycle_not_rmw : ∀ e : Fin 3, (barCycle.lab e).kind ≠ .rmw := by decide

/-- No event of `barCycle` is a `fence.sc`. -/
theorem barCycle_not_fenceSC : ∀ e : Fin 3, ¬ (barCycle.lab e).IsFenceSC := by
  unfold Label.IsFenceSC; decide

/-- The one memory operation of `barCycle` is its read, the event 1. -/
theorem barCycle_isMem : ∀ e : Fin 3, (barCycle.lab e).IsMem → e = 1 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- `barCycle` satisfies the clauses of `PTX95 o` (`Cand.Allowed`), for every option `o`: it has
no write, read-modify-write, `fence.sc`, reads-from or dependency (its read reads the initial
value, and no write follows it), and its one memory operation is not in program order with
itself. -/
@[stratum U]
theorem barCycle_allowed (o : PTXOptions) : barCycle.Allowed o := by
  refine ⟨⟨fun _ _ _ h => False.elim h, fun _ _ _ _ h => False.elim h, fun _ _ h => False.elim h,
    fun _ _ h => False.elim h, fun _ _ _ => rfl, fun a h => @lt_irrefl (Fin 3) _ a h,
    fun _ _ _ h h' => @lt_trans (Fin 3) _ _ _ _ h h', fun _ => Set.toFinite (α := Fin 3) _,
    fun a b _ => (@lt_trichotomy (Fin 3) _ a b).elim (fun h => .inr (.inl h))
      fun h => h.elim .inl fun h => .inr (.inr h)⟩,
    ⟨fun _ h => h, fun _ _ _ h => False.elim h,
    fun w _ _ hw => absurd hw (barCycle_not_isWrite w),
    fun w _ hw => absurd hw (barCycle_not_isWrite w)⟩,
    fun w _ hw => absurd hw (barCycle_not_isWrite w),
    fun _ w _ hw => absurd hw (barCycle_not_isWrite w),
    fun a _ ha => absurd ha (barCycle_not_rmw a),
    fun _ a _ hp => absurd hp.2.1 (barCycle_not_rmw a),
    ⟨fun _ _ _ _ h => h, fun w _ _ _ h => barCycle_not_isWrite w h.1⟩, ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => False.elim h,
      fun f _ _ hf => absurd hf (barCycle_not_fenceSC f)⟩, ?_⟩
  · -- SC per location: the read is the one memory operation, and it does not precede itself
    intro _ s hmem _ a ha hcyc
    obtain ⟨b, ⟨hx, hy, h⟩, -⟩ := Relation.TransGen.head'_iff.mp hcyc
    have ha1 := barCycle_isMem a (hmem a hx)
    have hb1 := barCycle_isMem b (hmem b hy)
    rcases h with h | ⟨_, h⟩ | h | ⟨-, _, hw, -⟩
    · have h' : @LT.lt (Fin 3) _ a b := h
      rw [ha1, hb1] at h'
      exact absurd h' (by decide)
    · exact h
    · exact h
    · exact barCycle_not_isWrite b hw
  · -- Fence-SC
    cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (barCycle_not_fenceSC f)
    | full => exact fun f _ hf => absurd hf (barCycle_not_fenceSC f)
  · -- No-Thin-Air
    have nta : ∀ d, barCycle.NoThinAir d := fun d a hcyc => by
      obtain ⟨b, h | ⟨_, h⟩, -⟩ := Relation.TransGen.head'_iff.mp hcyc
      · cases d <;> exact h
      · exact h
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- The read of `barCycle` precedes itself in causality order (`Cand.Cause`), for every fence
proxy reading and causality shape: in base causality, it precedes the arrive in program order,
which synchronizes with the wait (`BarSW`), which precedes the read in program order; and the read
overlaps itself, through its own view, in its own proxy and CTA. -/
@[stratum U]
theorem barCycle_cause (fp : FenceProxy) (cs : CausalityShape) :
    barCycle.Cause fp cs (1 : Fin 3) (1 : Fin 3) := by
  refine Or.inl ⟨?_, ⟨0, ?_, ?_⟩, Or.inl ⟨rfl, Or.inr ⟨rfl, ⟨rfl, rfl⟩, rfl⟩⟩⟩
  · refine .tail (b := (0 : Fin 3)) (.tail (b := (2 : Fin 3)) (.single ?_) ?_) ?_
    · exact Or.inl (show (1 : Fin 3) < 2 by decide)
    · exact Or.inr (Or.inr (Or.inl ⟨by decide, by decide, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩))
    · exact Or.inl (show (0 : Fin 3) < 1 by decide)
  all_goals (unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide)

end PTX

/-- **`ordAcyclic` for programs of valid interleavings** (BUGS.md B120), for every program,
observations and option: when every candidate of `P` at every launch is the candidate of a valid
interleaving (`Interleaving.Valid`: its dependencies and barrier synchronization follow trace
order, and its program order is trace order within a thread), the raw model of `PTX95 P O o`
provides `ordAcyclic` (`Interleaving.ordAcyclic`). -/
@[stratum U]
theorem PTX95.provides_ordAcyclic
    (h : ∀ L X, P.cands L X → ∃ tr : PTX.Interleaving, tr.Valid ∧ X = tr.toCand) :
    Provides (PTX95 P O o) .ordAcyclic := by
  refine ⟨fun {L} X _ => ?_⟩
  obtain ⟨Y, hY⟩ := X
  obtain ⟨tr, hw, rfl⟩ := h L Y hY
  exact PTX.Interleaving.ordAcyclic hw o

/-- **`ordAcyclic` is not a law of `PTX95`** (BUGS.md B120), for every program, observations and
option: when the program `P` has the candidate `barCycle` at some launch, the raw model of
`PTX95 P O o` does not provide `ordAcyclic`, since `barCycle` satisfies its clauses
(`barCycle_allowed`) and its causality order has a cycle (`barCycle_cause`). -/
@[stratum U]
theorem PTX95.not_provides_ordAcyclic (h : ∃ L, P.cands L barCycle) :
    ¬ Provides (PTX95 P O o) .ordAcyclic := by
  rintro ⟨hp⟩
  obtain ⟨L, hL⟩ := h
  exact hp (L := L) ⟨barCycle, hL⟩ (barCycle_allowed o) (1 : Fin 3)
    (.single (barCycle_cause o.fenceProxy o.causality))

/-! ## D1's laws (audit GPU-01) -/

/-- **Every component of D1's laws but `ordAcyclic`**, for every program,
observations, option and set of endpoint rules: `PTX95 P O o` provides `noReadFuture`,
`noReadStale`, `coOrd`, `chain` at every endpoint rule of `E` and `coTotalStrong`, and its meaning
of `ordAcyclic` is the shared one (`PTX95.lawSound`). These are the components of `D1Laws` other
than `ordAcyclic` (`D1Laws.ac`), in the order of its fields. So a program with the candidate
`barCycle`, for which `PTX95` does not satisfy the full `D1Laws` bundle (`PTX95.not_d1Laws`),
lacks exactly `ordAcyclic` of it (`PTX95.not_provides_ordAcyclic`), not all of its laws;
GPUCoreTest/SCContract.lean states both at two programs. -/
@[stratum U]
theorem PTX95.d1Laws_but_ordAcyclic (E : Set PTXVocab.EndpointRule) :
    Provides (PTX95 P O o) .noReadFuture ∧ Provides (PTX95 P O o) .noReadStale ∧
      Provides (PTX95 P O o) .coOrd ∧ (∀ ep ∈ E, Provides (PTX95 P O o) (.chain ep)) ∧
      Provides (PTX95 P O o) .coTotalStrong ∧ LawSound (PTX95 P O o) :=
  ⟨inferInstance, inferInstance, inferInstance, fun ep _ => PTX95.provides_chain ep, inferInstance,
    PTX95.lawSound⟩

/-- **D1's laws of `PTX95` are `ordAcyclic`** (audit GPU-01), for every program, observations,
option and set of endpoint rules: `PTX95 P O o` provides `noReadFuture`, `noReadStale`, `coOrd`,
`coTotalStrong` and `chain` at every endpoint rule, and its meaning of `ordAcyclic` is the shared
one (`PTX95.lawSound`), so it provides D1's laws at `E` exactly when it provides `ordAcyclic`. -/
@[stratum U]
theorem PTX95.d1Laws_iff (E : Set PTXVocab.EndpointRule) :
    D1Laws (PTX95 P O o) E ↔ Provides (PTX95 P O o) .ordAcyclic :=
  ⟨fun h => h.ac, fun h => ⟨inferInstance, inferInstance, inferInstance, h,
    fun ep _ => PTX95.provides_chain ep, inferInstance, PTX95.lawSound⟩⟩

/-- **D1's laws for programs of valid interleavings** (audit GPU-01), for every program,
observations, option and set of endpoint rules: when every candidate of `P` is the candidate of a
valid interleaving, `PTX95 P O o` provides D1's laws at `E` (`PTX95.provides_ordAcyclic`).
Coverage: the programs all of whose candidates are those of valid finite
interleavings (`Interleaving.toCand`: each read takes each byte from the last write to it before
the read in trace order), so sequentially consistent ones, with any number of candidates
(`PTX95.d1Laws_ofTraces`, GPUCoreTest/PTX95.lean `twoProg_d1Laws`). It says nothing of a
program with a weak candidate, one whose read takes a byte from a write that no trace order makes
the last: this is nonvacuity of D1's laws, not the general weak-execution D1 route, which is
open (and `PTX95.not_d1Laws` shows that a program with the consistent candidate `barCycle` has no
D1 laws). -/
@[stratum U]
theorem PTX95.d1Laws (E : Set PTXVocab.EndpointRule)
    (h : ∀ L X, P.cands L X → ∃ tr : PTX.Interleaving, tr.Valid ∧ X = tr.toCand) :
    D1Laws (PTX95 P O o) E :=
  (PTX95.d1Laws_iff E).2 (PTX95.provides_ordAcyclic h)

/-- The program whose candidates at `L` are those of the valid interleavings of `T L`. -/
def PTX.Prog.ofTraces (T : Launch → Set PTX.Interleaving) : PTX.Prog :=
  ⟨fun L X => ∃ tr ∈ T L, tr.Valid ∧ X = tr.toCand⟩

/-- **D1's laws for every program of valid interleavings**, for every set of
traces at each launch, observations, option and set of endpoint rules: `PTX95` provides D1's laws
at `E` for `Prog.ofTraces T` (`PTX95.d1Laws`). -/
@[stratum U]
theorem PTX95.d1Laws_ofTraces (T : Launch → Set PTX.Interleaving)
    {O : SpaceObs (PTX.Prog.ofTraces T)} (E : Set PTXVocab.EndpointRule) :
    D1Laws (PTX95 (PTX.Prog.ofTraces T) O o) E :=
  PTX95.d1Laws E fun _ _ ⟨tr, _, hv, h⟩ => ⟨tr, hv, h⟩

/-- **Not the full `D1Laws` bundle with `barCycle`** (BUGS.md B120), for every program,
observations, option and set of endpoint rules: when `P` has the candidate `barCycle` at some
launch, `PTX95 P O o` does not satisfy the full `D1Laws` bundle at `E`
(`PTX95.not_provides_ordAcyclic`). It lacks `ordAcyclic` of it, not all of its laws: it provides
the others at every program (`PTX95.d1Laws_but_ordAcyclic`). -/
@[stratum U]
theorem PTX95.not_d1Laws (E : Set PTXVocab.EndpointRule) (h : ∃ L, P.cands L barCycle) :
    ¬ D1Laws (PTX95 P O o) E :=
  fun hd => PTX95.not_provides_ordAcyclic h ((PTX95.d1Laws_iff E).1 hd)

/-! ## Replayed executions (B160) and the old replay relation -/

namespace PTX

/-- **Every event of an admissible execution of `ptxSpace` is reached at `Cand.PreservedRfDep`**
(for every program, observations, launch, numeric rules and
candidate that `ptxSpace P O` admits): `O` admits only such candidates
(`SpaceObs.replayed_of_admissible`, docs/TRUST.md T78). -/
@[stratum U]
theorem ptxSpace_reached_of_admissible {L : Launch} {N : NumRules} {X : (ptxSpace P O).Exec L}
    (h : (ptxSpace P O).admissible N X) (e : X.1.E) : Replay.Reached X.1.PreservedRfDep e :=
  O.replayed_of_admissible h e

/-- **Admission excludes the cycles of `Cand.PreservedRfDep`** (for every program,
observations, launch, numeric rules and candidate): a candidate one event of which precedes itself
in the transitive closure of `Cand.PreservedRfDep` (kept program order, reads-from at a byte and the
dependencies) is not admissible, since every event of an admissible one is reached there
(`ptxSpace_reached_of_admissible`) and no event of such a cycle is (`Replay.not_reached_of_cycle`).
It says nothing of other cycles: a cycle of the barrier needs (`Cand.BarNeeds`, in
`Cand.PreservedRfBar`) or of causality order (`Cand.Cause`) can be admitted, as
GPUCoreTest/PTXSpace.lean's `stuckObs` admits `barCross`, which has both. A cycle suffices and
is not needed: an event can be unreached in an acyclic relation, as `0` is along
the chain `n + 1 → n` on `ℕ`, which has no finite cut containing it (GPUCoreTest/Replay.lean's
`pred_acyclic` and `pred_not_reached`). -/
@[stratum U]
theorem ptxSpace_not_admissible_of_cycle {L : Launch} {N : NumRules} {X : (ptxSpace P O).Exec L}
    {e : X.1.E} (h : Relation.TransGen X.1.PreservedRfDep e e) :
    ¬ (ptxSpace P O).admissible N X :=
  fun hA => Replay.not_reached_of_cycle h (ptxSpace_reached_of_admissible hA e)

/-- `O.AdmitsReplayed`: `O` admits, at every launch and numeric rules, each candidate every event
of which is reached at `Cand.PreservedRfDep`. Admission asks at least that
(`SpaceObs.replayed_of_admissible`), so under it admission is exactly that replay
(`SpaceObs.AdmitsReplayed.admissible_iff`), and every `Allowed` candidate so replayed, its barriers
blocked or not, is an execution of `Ax (PTX95 P O o) N` (`SpaceObs.AdmitsReplayed.mem_ax_iff`) and
of `Hw` (through `Ax_sub_Hw`). It drops the numeric check: such an observer admits a candidate
whatever values its float events return; `SpaceObs.AdmitsReplayedUpTo` keeps one,
and `SpaceObs.AdmitsReplayed` is it at the check that always passes
(`SpaceObs.AdmitsReplayed.upTo`). GPUCoreTest/PTXSpace.lean's `stuckObs P` has it for
every program `P`; `Tests.PTX95.obs (prog barCross)` lacks it, and the raw model of `barCross`
terminates under it because its one candidate, blocked, is no execution. -/
def SpaceObs.AdmitsReplayed (O : SpaceObs P) : Prop :=
  ∀ {L} (N : NumRules) (X : P.Candidate L), (∀ e, Replay.Reached X.1.PreservedRfDep e) →
    O.admissible N X

/-- **Under `SpaceObs.AdmitsReplayed`, admission is replay at `Cand.PreservedRfDep`** (for every program, observer with it, launch, numeric rules and candidate). -/
@[stratum U]
theorem SpaceObs.AdmitsReplayed.admissible_iff (hO : O.AdmitsReplayed) {L : Launch} {N : NumRules}
    {X : (ptxSpace P O).Exec L} :
    (ptxSpace P O).admissible N X ↔ ∀ e, Replay.Reached X.1.PreservedRfDep e :=
  ⟨fun h => O.replayed_of_admissible h, hO N X⟩

/-- `O.AdmitsReplayedUpTo ok`: `O` admits, at every launch and numeric rules `N`, each candidate
every event of which is reached at `Cand.PreservedRfDep` and that passes the numeric check
`ok N`. Admission asks at least the replay (`SpaceObs.replayed_of_admissible`), so
the check is what an observer may add, as one that rejects a candidate for the values its float
events return at `N`. The property, and every transfer through it (`mem_ax`,
`complete_of_terminates`, `complete_of_terminates_hw`, `terminates_iff`), is conditional on the
observer's numeric check `ok`, which it does not constrain: at `ok := O.admissible` it holds of
every observer, one that rejects every candidate included. GPUCoreTest/
PTXSpace.lean's `numObs P ok` has it at a check `ok` on the rules alone, and lacks
`SpaceObs.AdmitsReplayed` when `ok` fails at some rules. GPUCoreTest/PTXNumAdmit.lean has it
at two checks that read the words a candidate's events return through `GPUCore.Num`'s rules:
`resObs P D` at the check at every event (`ResultDecode.AdmittedBy`;
`resObs_admitsReplayedUpTo`), and `reachObs P D` at the check at the reached events, those reached
at `Cand.PreservedRfBar`, which every replay that ends in a maximal cut performs
(`Replay.Reached.mem_maxCut`; audit 120 L1: one that never stops need not;
`ResultDecode.ReachedAdmittedBy`; `reachObs_admitsReplayedUpTo`). The property is
sufficient for admission, not necessary: it says which candidates the observer admits, and
nothing of those it rejects. So under the one rules
`fN binary32` the admissions follow from it (`readGood_admitted`, and through the transfer
`pairR_not_terminates`), and the rejections from the observer's definition, its first conjunct,
the numeric check (`readBad_rejected`, `bad_rejected`; `readAt_four_terminates` and
`bad_terminates`, vacuous: the rejected candidate leaves its program with no execution). Round 118 had made `resObs` the check at the reached events; audit 118 H1 restored it and
named that check `reachObs`. -/
def SpaceObs.AdmitsReplayedUpTo (O : SpaceObs P) (ok : ∀ {L}, NumRules → P.Candidate L → Prop) :
    Prop :=
  ∀ {L} (N : NumRules) (X : P.Candidate L), (∀ e, Replay.Reached X.1.PreservedRfDep e) → ok N X →
    O.admissible N X

/-- **`SpaceObs.AdmitsReplayed` is `SpaceObs.AdmitsReplayedUpTo` at the check that always
passes** (for every program and observer with it). -/
@[stratum U]
theorem SpaceObs.AdmitsReplayed.upTo (hO : O.AdmitsReplayed) :
    O.AdmitsReplayedUpTo fun _ _ => True :=
  fun N X hr _ => hO N X hr

/-- `O.ReplaysBar`: `O` admits only candidates every event of which is reached at
`Cand.PreservedRfBar`, barrier needs included, as `Tests.PTX95.obs` and
`Tests.Handoff.obs` do. Every observer did at bd1594a7 (`SpaceObs.replayed_of_admissible` asked
it); from audit 110 H2 on admission asks only `Cand.PreservedRfDep`, so that a candidate whose
barriers never complete is an execution that blocks, and an observer with `ReplaysBar` admits none
such. The readings of bd1594a7 hold under it: `ptxSpace_reached_of_admissible_of_replaysBar`,
`SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar`, `HangCert.reached_of_replaysBar` and
`HangCert.reached_hw_of_replaysBar`. -/
def SpaceObs.ReplaysBar (O : SpaceObs P) : Prop :=
  ∀ {L} {N : NumRules} {X : P.Candidate L}, O.admissible N X →
    ∀ e, Replay.Reached X.1.PreservedRfBar e

/-- **Every event of an admissible execution is reached at `Cand.PreservedRfBar` when the observer
replays there** (for every program, observer with `SpaceObs.ReplaysBar`, launch,
numeric rules and admissible candidate): bd1594a7's `ptxSpace_reached_of_admissible`, which held of
every observer then and fails of `Tests.PTXSpace.stuckObs` now (it admits `barCross`, whose wait 1
is unreached there). -/
@[stratum U]
theorem ptxSpace_reached_of_admissible_of_replaysBar (hO : O.ReplaysBar) {L : Launch}
    {N : NumRules} {X : (ptxSpace P O).Exec L} (h : (ptxSpace P O).admissible N X) (e : X.1.E) :
    Replay.Reached X.1.PreservedRfBar e :=
  hO h e

/-- `O.RawCounted`: the counted steps of `O` bound every event of each candidate, reached or not
(B160): the bound `SpaceObs.card_le_countedSteps` asked before B160, which now bounds the reached
events. -/
def SpaceObs.RawCounted (O : SpaceObs P) : Prop :=
  ∀ {L} (X : P.Candidate L), ENat.card X.1.E ≤ O.countedSteps X

/-- **An observer that counts every event charges `⊤` to every infinite candidate** (B160; for
every program, observer with `SpaceObs.RawCounted`, launch and candidate with infinitely many
events, reached or not). -/
@[stratum U]
theorem SpaceObs.RawCounted.countedSteps_eq_top (h : O.RawCounted) {L : Launch}
    (X : P.Candidate L) (hX : Infinite X.1.E) : O.countedSteps X = ⊤ :=
  top_le_iff.1 (ENat.card_eq_top_of_infinite (α := X.1.E) ▸ h X)

/-- **The counted steps bound every event of a replayed candidate** (B160; for every
program, observations, launch and candidate every event of which is reached):
`SpaceObs.card_le_countedSteps` bounds them all. Before audit 110 H2 every admitted candidate was
replayed (`SpaceObs.card_le_countedSteps_of_admissible`); one whose barriers never complete is not. -/
@[stratum U]
theorem SpaceObs.card_le_countedSteps_of_replayed {L : Launch} {X : P.Candidate L}
    (h : ∀ e, Replay.Reached X.1.PreservedRfBar e) : ENat.card X.1.E ≤ O.countedSteps X :=
  (ENat.card_congr (Equiv.subtypeUnivEquiv h)).symm.trans_le (O.card_le_countedSteps X)

/-- **The counted steps bound every event of an admissible execution when the observer replays at
`Cand.PreservedRfBar`** (for every program, observer with `SpaceObs.ReplaysBar`,
launch, numeric rules and admissible candidate): bd1594a7's
`SpaceObs.card_le_countedSteps_of_admissible`, deleted by audit 110 H2's fix, which fails of an
observer that admits a candidate with unreached events and counts only the reached ones
(scratch/s115/a/verify/R114-M2.lean's `cObs`). -/
@[stratum U]
theorem SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar (hO : O.ReplaysBar)
    {L : Launch} {N : NumRules} {X : (ptxSpace P O).Exec L} (h : (ptxSpace P O).admissible N X) :
    ENat.card X.1.E ≤ O.countedSteps X :=
  SpaceObs.card_le_countedSteps_of_replayed (hO h)

/-- **Every observer counts every event of a program whose candidates are replayed** (B160; for
every program each event of each of whose candidates is reached, and every observer):
`SpaceObs.RawCounted`, from `SpaceObs.card_le_countedSteps`. -/
@[stratum U]
theorem SpaceObs.rawCounted_of_reached
    (h : ∀ {L} (X : P.Candidate L) (e : X.1.E), Replay.Reached X.1.PreservedRfBar e) :
    O.RawCounted :=
  fun X => (ENat.card_congr (Equiv.subtypeUnivEquiv (h X))).symm.trans_le
    (O.card_le_countedSteps X)

/-- `X.PoRf e' e`: the old replay relation of the candidate `X`, all of program
order and reads-from: `e'` precedes `e` in program order, or `e` reads some byte from `e'`. Shift
108 read cuts, reached events and replays at it, before audit 108 H1 (`Cand.PreservedRfBar`); its
cuts are `Replay.IsCut X.PoRf`. -/
def Cand.PoRf (X : Cand) (e' e : X.E) : Prop :=
  X.po e' e ∨ ∃ ℓ, X.rf e' e ℓ

/-- **Round 108's numbering, at the old relation** (the old `Cut.exists_replay`;
for every candidate and cut of `Replay` at `Cand.PoRf`): the events of the cut can be numbered
with each after every event it needs (`Replay.IsCut.exists_numbering`). -/
@[stratum U]
theorem Cand.PoRf.exists_numbering {X : Cand} {s : Set X.E} (h : Replay.IsCut X.PoRf s) :
    ∃ t : X.E → ℕ, ∀ e₁ e₂, X.PoRf e₁ e₂ → e₂ ∈ s → t e₁ < t e₂ :=
  h.exists_numbering

/-- **Round 108's `Interleaving.reached`, at the old relation** (for every
interleaving, valid or not, and event): every event of its candidate is reached at `Cand.PoRf`,
which goes forwards in trace order (`Replay.reached_of_time` at the event's position). -/
@[stratum U]
theorem Interleaving.reached_poRf (tr : Interleaving) (e : Fin tr.n) :
    Replay.Reached tr.toCand.PoRf e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => h.elim (·.1) fun ⟨_, h⟩ => h.1)
    (fun _ => Set.toFinite _) e

end PTX

/-- **The execution of a hang certificate of raw models over `ptxSpace` is replayed** (for every program, observations, family of contracts `C`, numeric rules `N`,
spec, progress model and certificate of `fun o => Ax (C o) N`): every event of it is reached at
`Cand.PreservedRfDep`, since it is an execution of `Ax (C o) N` at a top, so admissible
(`ptxSpace_reached_of_admissible`). So a candidate with a cycle of `Cand.PreservedRfDep` certifies
no hang (`ptxSpace_not_admissible_of_cycle`); one with a cycle of causality order (`Cand.Cause`)
or of barrier needs can (GPUCoreTest/PTXSpace.lean's `barCross_cert`). This is weaker than
bd1594a7's `HangCert.reached`, which concluded reached at `Cand.PreservedRfBar`
(`HangCert.reached_of_replaysBar` gives that under `SpaceObs.ReplaysBar`). -/
@[stratum E]
theorem HangCert.reached {W : LawVocab} {C : PTXOptions → Contract (ptxSpace P O) W}
    {N : NumRules} {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)}
    (c : HangCert (fun o => Ax (C o) N) Sp PM) (e : c.X.1.E) :
    Replay.Reached c.X.1.PreservedRfDep e :=
  ptxSpace_reached_of_admissible (c.execs _ (PTXOptions.top_mem (.bot .generic .rfFr))).2 e

/-- **The execution of a hang certificate of hardware models over `ptxSpace` is replayed**
(for every program, observations, family of contracts `C`, numeric
rules `N`, spec, progress model and certificate of `fun o => Hw (C o) N`): every event of it is
reached at `Cand.PreservedRfDep`, since it is an execution of `Hw (C o) N` at a top, so admissible
(`ptxSpace_reached_of_admissible`). This is weaker than bd1594a7's `HangCert.reached_hw`, which
concluded reached at `Cand.PreservedRfBar` (`HangCert.reached_hw_of_replaysBar`). -/
@[stratum E]
theorem HangCert.reached_hw {W : LawVocab} {C : PTXOptions → Contract (ptxSpace P O) W}
    {N : NumRules} {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)}
    (c : HangCert (fun o => Hw (C o) N) Sp PM) (e : c.X.1.E) :
    Replay.Reached c.X.1.PreservedRfDep e :=
  ptxSpace_reached_of_admissible (c.execs _ (PTXOptions.top_mem (.bot .generic .rfFr))).1 e

/-- **The execution of a hang certificate of raw models is reached at `Cand.PreservedRfBar` when the
observer replays there** (for every program, observer with `SpaceObs.ReplaysBar`,
family of contracts, numeric rules, spec, progress model and certificate of `fun o => Ax (C o) N`):
bd1594a7's `HangCert.reached`, which fails of `Tests.PTXSpace.stuckObs` (`barCross_cert`). -/
@[stratum E]
theorem HangCert.reached_of_replaysBar (hO : O.ReplaysBar) {W : LawVocab}
    {C : PTXOptions → Contract (ptxSpace P O) W} {N : NumRules} {Sp : Spec (ptxSpace P O)}
    {PM : ProgressModel (ptxSpace P O)} (c : HangCert (fun o => Ax (C o) N) Sp PM) (e : c.X.1.E) :
    Replay.Reached c.X.1.PreservedRfBar e :=
  hO (c.execs _ (PTXOptions.top_mem (.bot .generic .rfFr))).2 e

/-- **The execution of a hang certificate of hardware models is reached at `Cand.PreservedRfBar`
when the observer replays there** (for every program, observer with
`SpaceObs.ReplaysBar`, family of contracts, numeric rules, spec, progress model and certificate of
`fun o => Hw (C o) N`): bd1594a7's `HangCert.reached_hw`, which fails of `Tests.PTXSpace.stuckObs`
(`barCross_cert_hw`). -/
@[stratum E]
theorem HangCert.reached_hw_of_replaysBar (hO : O.ReplaysBar) {W : LawVocab}
    {C : PTXOptions → Contract (ptxSpace P O) W} {N : NumRules} {Sp : Spec (ptxSpace P O)}
    {PM : ProgressModel (ptxSpace P O)} (c : HangCert (fun o => Hw (C o) N) Sp PM) (e : c.X.1.E) :
    Replay.Reached c.X.1.PreservedRfBar e :=
  hO (c.execs _ (PTXOptions.top_mem (.bot .generic .rfFr))).1 e

/-! ## Observers that admit every replayed candidate -/

/-- **Under `SpaceObs.AdmitsReplayedUpTo ok`, a replayed `Allowed` candidate that passes the check
is an execution of `Ax`** (for every program, observer, check it admits up to,
option, numeric rules, launch and candidate), whether its barriers complete or not. -/
@[stratum U]
theorem PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax {ok : ∀ {L}, NumRules → P.Candidate L → Prop}
    (hO : O.AdmitsReplayedUpTo ok) {N : NumRules} {L : Launch} {X : (ptxSpace P O).Exec L}
    (ha : X.1.Allowed o) (hr : ∀ e, Replay.Reached X.1.PreservedRfDep e) (hk : ok N X) :
    X ∈ (Ax (PTX95 P O o) N).execs L :=
  ⟨ha, hO N X hr hk⟩

/-- **Under `SpaceObs.AdmitsReplayed` the executions of `Ax` are the replayed `Allowed`
candidates** (for every program, observer with it, option, numeric rules, launch
and candidate): no `Allowed` candidate reached at `Cand.PreservedRfDep` is filtered out, whether its
barriers complete or not. -/
@[stratum U]
theorem PTX.SpaceObs.AdmitsReplayed.mem_ax_iff (hO : O.AdmitsReplayed) {N : NumRules}
    {L : Launch} {X : (ptxSpace P O).Exec L} :
    X ∈ (Ax (PTX95 P O o) N).execs L ↔
      X.1.Allowed o ∧ ∀ e, Replay.Reached X.1.PreservedRfDep e :=
  ⟨fun h => ⟨h.1, O.replayed_of_admissible h.2⟩, fun h =>
    (@SpaceObs.AdmitsReplayed.upTo _ _ hO).mem_ax h.1 h.2 trivial⟩

/-- **The termination transfer of `Ax` under `SpaceObs.AdmitsReplayedUpTo ok`, one way**
(for every program, observer, check it admits up to, option, numeric rules, spec
and progress model): if the raw model terminates, every `Allowed` candidate of an admitted launch
reached at `Cand.PreservedRfDep` that passes the check `ok N`, is maximal and fair is complete, its
barriers blocked or not. The converse holds when admission implies the check
(`SpaceObs.AdmitsReplayedUpTo.terminates_iff`). -/
@[stratum E]
theorem PTX.SpaceObs.AdmitsReplayedUpTo.complete_of_terminates
    {ok : ∀ {L}, NumRules → P.Candidate L → Prop} (hO : O.AdmitsReplayedUpTo ok) {N : NumRules}
    {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)}
    (h : Terminates (Ax (PTX95 P O o) N) Sp PM) :
    ∀ L ∈ Sp.admits, ∀ X : (ptxSpace P O).Exec L, X.1.Allowed o →
      (∀ e, Replay.Reached X.1.PreservedRfDep e) → ok N X → X.Maximal → PM.Fair X →
        (ptxSpace P O).complete X :=
  fun L hL X ha hr hk => h.2 L hL X (hO.mem_ax ha hr hk)

/-- **The termination transfer of `Hw` under `SpaceObs.AdmitsReplayedUpTo ok`** (for every program, observer, check it admits up to, option, numeric rules, spec and progress
model): if the hardware model terminates, every `Allowed` candidate of an admitted launch reached
at `Cand.PreservedRfDep` that passes the check, is maximal and fair is complete, since it is an
execution of `Hw` (`Ax_sub_Hw`, `PTX95.survivorsRaw`). The converse is not claimed: `Hw` has more
executions where `PTX95` does not apply. -/
@[stratum E]
theorem PTX.SpaceObs.AdmitsReplayedUpTo.complete_of_terminates_hw
    {ok : ∀ {L}, NumRules → P.Candidate L → Prop} (hO : O.AdmitsReplayedUpTo ok) {N : NumRules}
    {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)}
    (h : Terminates (Hw (PTX95 P O o) N) Sp PM) :
    ∀ L ∈ Sp.admits, ∀ X : (ptxSpace P O).Exec L, X.1.Allowed o →
      (∀ e, Replay.Reached X.1.PreservedRfDep e) → ok N X → X.Maximal → PM.Fair X →
        (ptxSpace P O).complete X :=
  fun L hL X ha hr hk => h.2 L hL X (Ax_sub_Hw PTX95.survivorsRaw (hO.mem_ax ha hr hk))

/-- **The termination transfer of `Ax` under `SpaceObs.AdmitsReplayedUpTo ok`** (for every program, observer, check it admits up to that admission implies (the named premise
`hk`), option, numeric rules, spec and progress model): the raw model terminates exactly when the
progress model excludes kills and every `Allowed` candidate of an admitted launch reached at
`Cand.PreservedRfDep` that passes the check `ok N`, is maximal and fair is complete. It is
conditional on the observer's numeric check: the candidates it reads are those that pass `ok N`, so
a candidate that fails the check, complete or not, does not bear on termination.
GPUCoreTest/PTXNumAdmit.lean instantiates it at two observers whose checks read the words that
a candidate's events return through `GPUCore.Num`'s rules, `resObs` at every event and `reachObs`
at the reached events (at `Cand.PreservedRfBar`; every replay that ends in a maximal cut performs
them, `Replay.Reached.mem_maxCut`): under `fN binary32`, under each, a blocked candidate whose one
read returns the exact result keeps its program from terminating (`pairR_not_terminates`,
`pairR_not_terminates_reach`), and the program whose one candidate differs from it only in the
address of its events, so that its read, which is reached and so performed by every replay that
ends in a maximal cut (`readAt_read_mem_maxCut`), returns the canonical NaN, terminates
(`readAt_four_terminates`, `readAt_four_terminates_reach`), vacuously: the check rejects that one
candidate, so the raw model has no execution, though the candidate blocks as the first does. -/
@[stratum E]
theorem PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff
    {ok : ∀ {L}, NumRules → P.Candidate L → Prop} (hO : O.AdmitsReplayedUpTo ok) {N : NumRules}
    (hk : ∀ {L} (X : P.Candidate L), O.admissible N X → ok N X)
    {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)} :
    Terminates (Ax (PTX95 P O o) N) Sp PM ↔ PM.env.noKill ∧
      ∀ L ∈ Sp.admits, ∀ X : (ptxSpace P O).Exec L, X.1.Allowed o →
        (∀ e, Replay.Reached X.1.PreservedRfDep e) → ok N X → X.Maximal → PM.Fair X →
          (ptxSpace P O).complete X :=
  ⟨fun h => ⟨h.1, hO.complete_of_terminates h⟩, fun h => ⟨h.1, fun L hL X hX =>
    h.2 L hL X hX.1 (O.replayed_of_admissible hX.2) (hk X hX.2)⟩⟩

/-- **The termination transfer of `Ax` under `SpaceObs.AdmitsReplayed`** (for
every program, observer with it, option, numeric rules, spec and progress model): the raw model
terminates exactly when the progress model excludes kills and every `Allowed` candidate of an
admitted launch reached at `Cand.PreservedRfDep` that is maximal and fair is complete, its
barriers blocked or not. So termination never holds because a blocked candidate was not admitted,
as it does under `Tests.PTX95.obs` at `barCross` (scratch/s115/a/verify/R114-H2.lean's
`c_obs_terminates`). `SpaceObs.AdmitsReplayedUpTo.terminates_iff` at the check that always passes. -/
@[stratum E]
theorem PTX.SpaceObs.AdmitsReplayed.terminates_iff (hO : O.AdmitsReplayed) {N : NumRules}
    {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)} :
    Terminates (Ax (PTX95 P O o) N) Sp PM ↔ PM.env.noKill ∧
      ∀ L ∈ Sp.admits, ∀ X : (ptxSpace P O).Exec L, X.1.Allowed o →
        (∀ e, Replay.Reached X.1.PreservedRfDep e) → X.Maximal → PM.Fair X →
          (ptxSpace P O).complete X :=
  ((@SpaceObs.AdmitsReplayed.upTo _ _ hO).terminates_iff fun _ _ => trivial).trans
    (and_congr Iff.rfl ⟨fun h L hL X ha hr => h L hL X ha hr trivial,
      fun h L hL X ha hr _ => h L hL X ha hr⟩)

/-- **The termination transfer of `Hw` under `SpaceObs.AdmitsReplayed`** (for
every program, observer with it, option, numeric rules, spec and progress model): if the hardware
model terminates, every `Allowed` candidate of an admitted launch reached at
`Cand.PreservedRfDep` that is maximal and fair is complete, since it is an execution of `Hw`
(`Ax_sub_Hw`, `PTX95.survivorsRaw`). The converse is not claimed: `Hw` has more executions where
`PTX95` does not apply. `SpaceObs.AdmitsReplayedUpTo.complete_of_terminates_hw` at the check that
always passes. -/
@[stratum E]
theorem PTX.SpaceObs.AdmitsReplayed.complete_of_terminates_hw (hO : O.AdmitsReplayed)
    {N : NumRules} {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)}
    (h : Terminates (Hw (PTX95 P O o) N) Sp PM) :
    ∀ L ∈ Sp.admits, ∀ X : (ptxSpace P O).Exec L, X.1.Allowed o →
      (∀ e, Replay.Reached X.1.PreservedRfDep e) → X.Maximal → PM.Fair X →
        (ptxSpace P O).complete X :=
  fun L hL X ha hr =>
    (@SpaceObs.AdmitsReplayed.upTo _ _ hO).complete_of_terminates_hw h L hL X ha hr trivial

/-! ## Causality order among reached events -/

/-- **`Cand.EndpointOK` holds in the restriction to a set of all events**, for
every candidate, set `p` that holds every event (the named premise `hp`), fence proxy reading,
endpoint rule and events (`PTX.Cand.reorder_endpointOK`). -/
@[stratum U]
theorem PTX.Cand.endpointOK_restrict {X : PTX.Cand} {p : X.E → Prop} (hp : ∀ e, p e)
    {fp : FenceProxy} {ep : Endpoint} {a b : X.E} (h : X.EndpointOK fp ep a b) :
    (X.restrict p).EndpointOK fp ep a b :=
  PTX.Cand.reorder_endpointOK (X := X) (po := X.po) (co := X.co) (sc := X.sc)
    (fun a b h => ⟨hp a, hp b, h⟩) (fun a b h => ⟨hp a, hp b, h⟩) h

/-- **What causality order of a restriction ends at**, for every
candidate, set of events `p`, fence proxy reading, shape and events: if `a` precedes `b` in
causality order of `X` restricted to `p` (`Cand.restrict`), then `b` is in `p`, or a barrier wait
(the end of a `Cand.BarSW` edge), or has acquire semantics (the end of an acquire pattern,
`Cand.AcqPat`, whose read is `b`): the restricted program order and Fence-SC order end in `p`,
while barrier synchronization and reads-from are those of `X`. It is the statement and proof of
`Cand.RCause.reached_or` before audit 116 H2 (a6d7ecbf, GPUCore/PTXLaws.lean:592), when
`Cand.RCause` was this order at the reached events, stated for every set. At the reached events
of GPUCoreTest/PTXRace.lean's `relAcq` the edge `0 → 2` of the restriction ends at an unreached
acquire load (`relAcq_restrict_or`), and none ends at the unreached plain read of
GPUCoreTest/PTXAlias.lean's `barMP` (`barMP_restrict_not_cause`). -/
@[stratum U]
theorem PTX.Cand.restrict_cause_or {X : PTX.Cand} {p : X.E → Prop} {fp : FenceProxy}
    {cs : CausalityShape} {a b : X.E} (h : (X.restrict p).Cause fp cs a b) :
    p b ∨ (X.lab b).kind = .barWait ∨ (X.lab b).Acquiring := by
  have hl : ∀ c, ((X.restrict p).po c b ∨ (X.restrict p).SW fp c b) →
      p b ∨ (X.lab b).kind = .barWait ∨ (X.lab b).Acquiring := by
    rintro c (h | (⟨-, -, h⟩ | h | ⟨w, r, -, ⟨-, -, hq, -⟩, -, -⟩))
    · exact .inl h.2.1
    · exact .inl h.2.1
    · exact .inr (.inl h.2.1)
    · exact .inr (.inr hq)
  have hb : ∀ z, (X.restrict p).Base fp z b →
      p b ∨ (X.lab b).kind = .barWait ∨ (X.lab b).Acquiring := by
    intro z h
    cases h with
    | single h => exact hl _ h
    | tail _ h => exact hl _ h
  rcases h with h | ⟨z, -, h⟩
  · exact hb _ h.1
  · exact hb _ h.1

/-- **What causality order among reached events ends at**, for every candidate,
fence proxy reading, shape and events: if `a` precedes `b` in `Cand.RCause`, then `b` is reached
(`Replay.Reached` at `Cand.PreservedRfBar`), or a barrier wait, or has acquire semantics, by
`Cand.restrict_cause_or` at the reached events. Since audit 116 H2 the premise holds the first
disjunct itself (`Cand.RCause.reached`), so this statement classifies no edge that ends at an
unreached event; the classification of the restriction's edges, its content before audit 116
H2, is `Cand.restrict_cause_or`. So an unreached event follows nothing in
`PTX95`'s order (GPUCoreTest/PTXAlias.lean's `barMP_not_ord`). -/
@[stratum U]
theorem PTX.Cand.RCause.reached_or {X : PTX.Cand} {fp : FenceProxy} {cs : CausalityShape}
    {a b : X.E} (h : X.RCause fp cs a b) :
    Replay.Reached X.PreservedRfBar b ∨ (X.lab b).kind = .barWait ∨ (X.lab b).Acquiring :=
  PTX.Cand.restrict_cause_or h.2.2

/-! ## T-SC from race freedom on reached traces -/

/-- **T-SC for `PTX95` from no race, on a candidate every event of which is reached**, for every program, observations, option and launch: a candidate of a valid
interleaving every event of which is reached (`Replay.Reached` at `Cand.PreservedRfBar`, the
named premise `hR`) and that has no race under `PTX95 o` (`Contract.Race`, which
`OrderCert.raceFree` concludes) satisfies the clauses, its races being then its data races
(`PTX95.race_iff_of_reached`). Without `hR` this fails: two threads that each wait at a barrier
that nobody arrives at and then weakly store the same byte make a valid interleaving whose
candidate has no race under `PTX95 o` and is consistent at no option
(scratch/s116/a/verify/R115-H2.lean). -/
@[stratum U]
theorem PTX95.tsc_of_reached {L : Launch} (X : (ptxSpace P O).Exec L) {tr : PTX.Interleaving}
    (hX : X.1 = tr.toCand) (hw : tr.Valid) (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    (hr : ¬ (PTX95 P O o).Race X) : (PTX95 P O o).Consistent X :=
  PTX95.tsc X hX hw fun h => hr ((PTX95.race_iff_of_reached hR).2 h)

/-- **T-SC for `PTX95` from a checked ordering certificate, on a candidate every event of which is
reached**, for every program, observations, option, launch, certificate, meaning
of steps and ends of the pairs: `OrderCert.raceFree`'s premises (the laws of the steps, one-step
witnesses, the check and the cover) give no race under `PTX95 o`, and so the clauses when the
candidate is that of a valid interleaving every event of which is reached
(`PTX95.tsc_of_reached`). -/
@[stratum U]
theorem PTX95.tsc_of_cert {Pair : Type} (c : OrderCert PTXVocab Pair)
    (M : StepMeaning (PTX95 P O o)) {L : Launch} (X : (ptxSpace P O).Exec L)
    {tr : PTX.Interleaving} (hX : X.1 = tr.toCand) (hw : tr.Valid)
    (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    (ends : Pair → (ptxSpace P O).Loc × (ptxSpace P O).Ev X × (ptxSpace P O).Ev X)
    (hl : ∀ p, ∀ s ∈ c.witness p, (PTX95 P O o).Holds s.law X) (hd : c.Direct)
    (ho : c.Orders M X ends) (hc : (PTX95 P O o).Covers X ends) : (PTX95 P O o).Consistent X :=
  PTX95.tsc_of_reached X hX hw hR (c.raceFree M X ends hl hd ho hc)

end GPUCore
