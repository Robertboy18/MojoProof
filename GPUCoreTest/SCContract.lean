module

public import GPUCore.SCContract
public import GPUCore.PTXLaws

/-!
# Sequential consistency as a contract

Tests of GPUCore/SCContract.lean, with exact messages:

* One law-parametric theorem at two contracts (contracts: 2 instances): `D1Laws.ordAcyclic`, an
  acyclic order on every raw-consistent execution of every contract with D1's laws, at
  `PTX95 P O o` for every program whose candidates are those of valid interleavings
  (`PTX95.d1Laws`, `ptx95_ordAcyclic`) and at `SC P O fp` for every program (`SC.d1Laws`,
  `sc_ordAcyclic`).
* One concrete program, `barProg`, whose one candidate is `barCycle` (a thread that waits at a
  barrier before its own arrive): `barCycle` is not SC-consistent (`barCycle_not_sc`), so `SC`
  satisfies the full `D1Laws` bundle for `barProg` while `PTX95` does not (`barProg_d1Laws`).
  `SC`'s are vacuous
 : `barProg` has no SC-consistent execution, so `SC` provides every law for it,
  `ntaExit`, which holds of no candidate, included (`barProg_sc_vacuous`).
* The separation at a program with an SC-consistent execution: `twoProg`, whose
  candidates are `barCycle` and that of `barOk` (`barCycle` with its arrive and wait exchanged, a
  valid interleaving with no dependency, SC-consistent by `Interleaving.scConsistent_iff`).
  `SC` provides `ordAcyclic` for it at an SC-consistent execution, on which it holds, and `PTX95`
  does not (`twoProg_ordAcyclic`); `SC` does not provide `ntaExit` for it
  (`twoProg_not_ntaExit`). At both programs `PTX95` lacks exactly `ordAcyclic` of D1's laws: it
  provides every other component (`PTX95.d1Laws_but_ordAcyclic`, `ptx95_lacks_ordAcyclic`).
* `SC` is not the trace model of GPUCore/SC.lean: `crossDep`, two reads by two
  threads, the second dependent on the first, is a valid interleaving (`crossDep_valid`) whose
  candidate is not SC-consistent (`crossDep_not_sc`, by `Interleaving.scConsistent_iff`, whose
  other instance is `barOk_sc`); the candidates of both are well formed
  (`Interleaving.wellFormed`, `crossDep_wellFormed`, `barOk_wellFormed`).
* The footprint of `sc_ordAcyclic`: the reading R-SC-CAND of `Cand.SCConsistent`, and the PTX
  clauses that `SC`'s meanings of the laws reuse (`Cand.scHolds`: `RmwSerial`, `NTAOf`,
  `FenceSCClause` and what base causality and causality order name); the strata linter on
  stratum-U declarations; and the axioms of the instances.
* The traces of GPUCore/SC.lean as PTX interleavings, at the traces `w1` (one
  write) and `mp3` (a write, a read of it by another agent, and an event of neither kind): their
  interleavings are valid and their candidates SC-consistent (`w1_mp3_valid`, `w1_mp3_sc`, by
  `Trace.toInterleaving_sc`), with two instances of each label lemma (`ptxLabel_tid_mp3` to
  `ptxLabel_kind_mp3`) and of `Trace.lastWrite_iff` (`lastWrite_mp3_rd1`). `Trace.wf_iff_lastWrite`
  at the well-formed `mp3` (`mp3_rf`) and at `rd1`, one read that names the source `1`, which is
  not an event: round 139's proposed right-hand side holds at `rd1` (`rd1_old_rhs`), `rd1` is not
  well formed (`rd1_not_wf`), and the corrected right-hand side fails at it (`rd1_not_rhs`).
  `dup` shows that the theorem needs an injective byte map (`dup_wf_not_rhs`).
* The converse with coherence equal to trace order on all writes is false:
  `twoW`, two writes to different bytes with empty relations, is SC-consistent (`twoW_sc`) and the
  candidate of no trace's interleaving up to a bijection of events keeping labels and coherence
  (`twoW_not_toCand`, `twoW_not_trace`).
* Round 140's converse with coherence compared between overlapping writes
  (`Trace.exists_of_scConsistent`), at `twoW` (two events; `twoW_trace`) and at `mp3`'s candidate
  (three events, a round trip; `mp3_trace`). It is one way: `twoWco`, `twoW` with
  coherence `a ≠ b`, is well formed, has its other hypotheses and meets all its conclusions
  (`twoWco_old`), is not SC-consistent (`twoWco_not_sc`), and fails the order condition at every
  trace (`twoWco_not_order`), all in `twoWco_one_way`.
* SC-consistency characterized by traces, with the order condition
  (`Trace.Represents`: every coherence edge joins two writes and goes forward in trace order):
  `Trace.exists_represents` at
  `twoW` and `mp3`'s candidate (`twoW_represents`, `mp3_represents`),
  `Trace.scConsistent_of_represents` at `twoWco` and `mp3`'s candidate (`twoWco_not_represents`,
  `mp3_sc_of_represents`), and `Trace.scConsistent_iff_represents` at both (`twoWco_iff`, both
  sides false; `mp3_iff`, both true).
* Going forward in trace order alone is not the order condition: `fenceCo`, the
  candidate of `fences` (two weak fences) with one coherence edge, from the first fence to the
  second, meets every conclusion of `Trace.exists_of_scConsistent` at `fences` and the identity
  bijection, where its coherence edge goes forward (`fenceCo_old`: the fences access no byte, so
  no coherence is compared), is not well formed (`fenceCo_not_wf`: neither endpoint writes), and
  no trace represents it (`fenceCo_not_represents`).
* The label hypothesis at maps other than the identity: `Trace.ptxLabel_id` at the
  byte maps `(· + 5)` and `fun _ => 0`, not injective (`ptxLabel_id_shift`, `ptxLabel_id_const`),
  and `Trace.exists_represents` at `mp3`'s candidate at both (`mp3_shift_represents`,
  `mp3_const_represents`).
-/

@[expose] public section

namespace GPUCore.Tests.SCContract

open PTX

/-- **`D1Laws.ordAcyclic` at `PTX95`**, for every program whose candidates are those of valid
interleavings, observations, option, set of endpoint rules and raw-consistent execution. -/
@[stratum U]
theorem ptx95_ordAcyclic {P : Prog} {O : SpaceObs P} (o : PTXOptions)
    (E : Set PTXVocab.EndpointRule)
    (h : ∀ L X, P.cands L X → ∃ tr : PTX.Interleaving, tr.Valid ∧ X = tr.toCand)
    {L : (ptxSpace P O).Launch} (X : (ptxSpace P O).Exec L) (hX : (PTX95 P O o).Consistent X) :
    (PTX95 P O o).OrdAcyclic X :=
  D1Laws.ordAcyclic (h := PTX95.d1Laws E h) X hX

/-- **`D1Laws.ordAcyclic` at `SC`**, for every program, observations, fence proxy reading, set of
endpoint rules and raw-consistent execution. -/
@[stratum U]
theorem sc_ordAcyclic {P : Prog} {O : SpaceObs P} (fp : FenceProxy)
    (E : Set PTXVocab.EndpointRule) {L : (ptxSpace P O).Launch} (X : (ptxSpace P O).Exec L)
    (hX : (SC P O fp).Consistent X) : (SC P O fp).OrdAcyclic X :=
  D1Laws.ordAcyclic (h := SC.d1Laws E) X hX

/-- The program whose one candidate at every launch is `barCycle`. -/
def barProg : Prog := ⟨fun _ X => X = barCycle⟩

/-- **`barCycle` is not SC-consistent**: causality order relates its read to itself
(`barCycle_cause`), and causality order lies in SC order (`Cand.scOrd_of_cause`). -/
theorem barCycle_not_sc : ¬ barCycle.SCConsistent :=
  fun h => h.acyclic _ (Cand.scOrd_of_cause (barCycle_cause .generic .rfCoFr))

/-- **The full `D1Laws` bundle at `SC` and not at `PTX95`** for `barProg`, at every launch,
observations, option, fence proxy reading and set of endpoint rules (`SC.d1Laws`,
`PTX95.not_d1Laws`). `SC`'s hold vacuously, since `barProg` has no SC-consistent execution
(`barProg_sc_vacuous`), and `PTX95` lacks only `ordAcyclic` of them (`ptx95_lacks_ordAcyclic`);
`twoProg_ordAcyclic` separates the two contracts at a program with an SC-consistent execution. -/
theorem barProg_d1Laws (L : Launch) (O : SpaceObs barProg) (o : PTXOptions) (fp : FenceProxy)
    (E : Set PTXVocab.EndpointRule) :
    D1Laws (SC barProg O fp) E ∧ ¬ D1Laws (PTX95 barProg O o) E :=
  ⟨SC.d1Laws E, PTX95.not_d1Laws E ⟨L, rfl⟩⟩

/-- **`SC`'s laws for `barProg` are vacuous**, at every observations and fence
proxy reading: no execution of `barProg` is SC-consistent (`barCycle_not_sc`), so `SC` provides
for it even `ntaExit`, whose meaning under `SC` holds of no candidate (`Cand.scHolds`). -/
theorem barProg_sc_vacuous (O : SpaceObs barProg) (fp : FenceProxy) :
    (∀ {L : Launch} (X : (ptxSpace barProg O).Exec L), ¬ (SC barProg O fp).Consistent X) ∧
      Provides (SC barProg O fp) (.ntaExit .syn) := by
  have h : ∀ {L : Launch} (X : (ptxSpace barProg O).Exec L), ¬ (SC barProg O fp).Consistent X := by
    intro L X hX
    obtain ⟨Y, hY⟩ := X
    cases hY
    exact barCycle_not_sc hX
  exact ⟨h, ⟨fun X hX => absurd hX (h X)⟩⟩

/-! ## A program with an SC-consistent execution -/

/-- The kinds of the events of `barOk`: the arrive of a CTA barrier, a read and the wait of that
barrier, `barCycleKind` with its first and last exchanged. -/
def barOkKind (i : Fin 3) : Kind :=
  if i = 0 then .barArrive else if i = 1 then .read else .barWait

/-- **`barCycle` with its arrive and wait exchanged**, as an interleaving: one thread arrives at the
CTA barrier 0 in phase 0, reads the byte 0 of device memory (weak, CTA scope, naming no proxy) and
waits at the barrier 0 in phase 0, with no dependency. -/
def barOk : Interleaving where
  n := 3
  lab i :=
    { kind := barOkKind i, sem := .weak, scope := .cta, thread := 0, cta := 0, cluster := 0,
      gpu := 0, proxy := none, addr := 0, size := 1, bar := 0, phase := 0, mem := .device }
  dep _ _ := False
  sdep _ _ := False

/-- `barOk` is valid: it has no dependency, and its one barrier synchronization, from the arrive
to the wait, follows trace order. -/
theorem barOk_valid : barOk.Valid := by
  refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, ?_⟩
  intro a b h
  obtain ⟨h₁, h₂, -⟩ := h
  revert a b
  decide

/-- **`barOk`'s candidate is SC-consistent** (`Interleaving.scConsistent_iff`): it has no
dependency. -/
theorem barOk_sc : barOk.toCand.SCConsistent :=
  (Interleaving.scConsistent_iff barOk_valid).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- `barOk`'s candidate is well formed (`Interleaving.wellFormed`). -/
theorem barOk_wellFormed : barOk.toCand.WellFormed := barOk.wellFormed

/-- The program whose candidates at every launch are `barCycle` and `barOk`'s. -/
def twoProg : Prog := ⟨fun _ X => X = barCycle ∨ X = barOk.toCand⟩

/-- **`SC` provides `ordAcyclic` for `twoProg` not vacuously, and `PTX95` does not provide it**, at every launch, observations, option and fence proxy reading: `barOk`'s candidate
is an SC-consistent execution of `twoProg`, on which `SC`'s `ordAcyclic` holds
(`SC.provides_ordAcyclic`); and `barCycle`, which satisfies the clauses of `PTX95 o` and is not
SC-consistent, refutes it at `PTX95` (`PTX95.not_provides_ordAcyclic`). -/
theorem twoProg_ordAcyclic (L : Launch) (O : SpaceObs twoProg) (o : PTXOptions)
    (fp : FenceProxy) :
    (∃ X : (ptxSpace twoProg O).Exec L, (SC twoProg O fp).Consistent X ∧
        (SC twoProg O fp).Holds .ordAcyclic X) ∧
      Provides (SC twoProg O fp) .ordAcyclic ∧ ¬ Provides (PTX95 twoProg O o) .ordAcyclic :=
  ⟨⟨⟨barOk.toCand, Or.inr rfl⟩, barOk_sc, SC.provides_ordAcyclic.holds _ barOk_sc⟩,
    SC.provides_ordAcyclic, PTX95.not_provides_ordAcyclic ⟨L, Or.inl rfl⟩⟩

/-- **`SC` does not provide `ntaExit` for `twoProg`**, at every launch, observations and fence
proxy reading: its meaning under `SC` holds of no candidate (`Cand.scHolds`), and
`barOk`'s, an execution of `twoProg` at `L`, is SC-consistent, so `twoProg`, unlike `barProg`
(`barProg_sc_vacuous`), does not have every law. -/
theorem twoProg_not_ntaExit (L : Launch) (O : SpaceObs twoProg) (fp : FenceProxy) :
    ¬ Provides (SC twoProg O fp) (.ntaExit .syn) := fun h =>
  h.holds (⟨barOk.toCand, Or.inr rfl⟩ : (ptxSpace twoProg O).Exec L) barOk_sc

/-- **`PTX95` lacks exactly `ordAcyclic` of D1's laws** at `barProg` and at `twoProg`, at every launch, observations, option and set of endpoint rules: it provides every other
component (`PTX95.d1Laws_but_ordAcyclic`) and not `ordAcyclic` (`PTX95.not_provides_ordAcyclic`,
at `barCycle`, a candidate of both). -/
theorem ptx95_lacks_ordAcyclic (L : Launch) (O : SpaceObs barProg) (O' : SpaceObs twoProg)
    (o : PTXOptions) (E : Set PTXVocab.EndpointRule) :
    ((Provides (PTX95 barProg O o) .noReadFuture ∧ Provides (PTX95 barProg O o) .noReadStale ∧
        Provides (PTX95 barProg O o) .coOrd ∧ (∀ ep ∈ E, Provides (PTX95 barProg O o) (.chain ep)) ∧
        Provides (PTX95 barProg O o) .coTotalStrong ∧ LawSound (PTX95 barProg O o)) ∧
      ¬ Provides (PTX95 barProg O o) .ordAcyclic) ∧
    ((Provides (PTX95 twoProg O' o) .noReadFuture ∧ Provides (PTX95 twoProg O' o) .noReadStale ∧
        Provides (PTX95 twoProg O' o) .coOrd ∧
        (∀ ep ∈ E, Provides (PTX95 twoProg O' o) (.chain ep)) ∧
        Provides (PTX95 twoProg O' o) .coTotalStrong ∧ LawSound (PTX95 twoProg O' o)) ∧
      ¬ Provides (PTX95 twoProg O' o) .ordAcyclic) :=
  ⟨⟨PTX95.d1Laws_but_ordAcyclic E, PTX95.not_provides_ordAcyclic ⟨L, rfl⟩⟩,
    ⟨PTX95.d1Laws_but_ordAcyclic E, PTX95.not_provides_ordAcyclic ⟨L, Or.inl rfl⟩⟩⟩

/-! ## `SC` is not the trace model of GPUCore/SC.lean -/

/-- A weak CTA-scope read of the byte 0 of device memory by the thread `t` of the CTA 0, naming no
proxy. -/
def rd (t : ℕ) : Label :=
  { kind := .read, sem := .weak, scope := .cta, thread := t, cta := 0, cluster := 0, gpu := 0,
    proxy := none, addr := 0, size := 1, bar := 0, phase := 0, mem := .device }

/-- **A dependency across threads**: the reads of the byte 0 by the threads 0 and
1, in that trace order, the second syntactically dependent on the first. -/
def crossDep : Interleaving where
  n := 2
  lab i := rd i.val
  dep a b := a = 0 ∧ b = 1
  sdep _ _ := False

/-- `crossDep` is valid (`Interleaving.Valid`): its dependency follows trace order, and it has no
barrier event. The trace model of GPUCore/SC.lean reads it as a well-formed trace. -/
theorem crossDep_valid : crossDep.Valid :=
  ⟨by rintro a b ⟨rfl, rfl⟩; decide, fun _ _ h => h.elim,
    fun _ _ h => absurd h.1 (by simp [crossDep, rd])⟩

/-- `crossDep`'s candidate is well formed (`Interleaving.wellFormed`). -/
theorem crossDep_wellFormed : crossDep.toCand.WellFormed := crossDep.wellFormed

/-- **`SC` rejects `crossDep`'s candidate**: its dependency joins two threads, so
it does not follow program order (`Cand.DepsPo`, `Interleaving.scConsistent_iff`). -/
theorem crossDep_not_sc : ¬ crossDep.toCand.SCConsistent := fun h =>
  absurd (((Interleaving.scConsistent_iff crossDep_valid).1 h).1 (0 : Fin 2) (1 : Fin 2) ⟨rfl, rfl⟩)
    (by decide)

/-! ## SC.lean's traces as PTX interleavings -/

/-- The qualified thread of the agent `a`: the thread `a` of CTA 0 of cluster 0 of GPU 0. -/
def thOf (a : ℕ) : ℕ × ℕ × ℕ × ℕ := (0, 0, 0, a)

/-- One event: a write of the location 0 by the agent 0. -/
def w1 : Trace ℕ ℕ := ⟨1, fun _ => ⟨0, .write, 0, none⟩⟩

/-- The events of `mp3`: a write of the location 0 by the agent 0, a read of the location 0 by
the agent 1 that names the event 0, and an event of neither kind by the agent 0 at the location
1. -/
def mp3Ev (i : Fin 3) : TEvent ℕ ℕ :=
  if i.val = 0 then ⟨0, .write, 0, none⟩ else if i.val = 1 then ⟨1, .read, 0, some 0⟩
  else ⟨0, .other, 1, none⟩

/-- Three events, `mp3Ev`. -/
def mp3 : Trace ℕ ℕ := ⟨3, mp3Ev⟩

/-- `mp3` is well formed: its read names the write before it, the last write to its location. -/
theorem mp3_wf : mp3.WF := by
  unfold Trace.WF
  decide

/-- `Trace.ptxLabel_tid` at two events: the labels of `mp3`'s write and read are of the threads
`thOf 0` and `thOf 1`. -/
theorem ptxLabel_tid_mp3 : (Trace.ptxLabel thOf id (mp3Ev 0)).tid = thOf 0 ∧
    (Trace.ptxLabel thOf id (mp3Ev 1)).tid = thOf 1 :=
  ⟨Trace.ptxLabel_tid _, Trace.ptxLabel_tid _⟩

/-- `Trace.ptxLabel_isWrite` at two events: `mp3`'s write is labelled as a write, and its read is
not. -/
theorem ptxLabel_isWrite_mp3 : (Trace.ptxLabel thOf id (mp3Ev 0)).IsWrite ∧
    ¬ (Trace.ptxLabel thOf id (mp3Ev 1)).IsWrite :=
  ⟨(Trace.ptxLabel_isWrite _).2 (by decide),
    fun h => absurd ((Trace.ptxLabel_isWrite _).1 h) (by decide)⟩

/-- `Trace.ptxLabel_isRead` at two events: `mp3`'s read is labelled as a read, and its write is
not. -/
theorem ptxLabel_isRead_mp3 : (Trace.ptxLabel thOf id (mp3Ev 1)).IsRead ∧
    ¬ (Trace.ptxLabel thOf id (mp3Ev 0)).IsRead :=
  ⟨(Trace.ptxLabel_isRead _).2 (by decide),
    fun h => absurd ((Trace.ptxLabel_isRead _).1 h) (by decide)⟩

/-- `Trace.ptxLabel_isMem` at two events: `mp3`'s read accesses memory, and its event of neither
kind does not. -/
theorem ptxLabel_isMem_mp3 : (Trace.ptxLabel thOf id (mp3Ev 1)).IsMem ∧
    ¬ (Trace.ptxLabel thOf id (mp3Ev 2)).IsMem :=
  ⟨(Trace.ptxLabel_isMem _).2 (by decide),
    fun h => absurd ((Trace.ptxLabel_isMem _).1 h) (by decide)⟩

/-- `Trace.ptxLabel_byte` at two events: `mp3`'s write accesses the byte 0, and its event of
neither kind not the byte 1 of its location. -/
theorem ptxLabel_byte_mp3 : (Trace.ptxLabel thOf id (mp3Ev 0)).Byte 0 ∧
    ¬ (Trace.ptxLabel thOf id (mp3Ev 2)).Byte 1 :=
  ⟨(Trace.ptxLabel_byte _ _).2 (by decide),
    fun h => absurd ((Trace.ptxLabel_byte _ _).1 h) (by decide)⟩

/-- `Trace.ptxLabel_kind_ne_barArrive` at two events, `mp3`'s write and its event of neither
kind. -/
theorem ptxLabel_kind_mp3 : (Trace.ptxLabel thOf id (mp3Ev 0)).kind ≠ .barArrive ∧
    (Trace.ptxLabel thOf id (mp3Ev 2)).kind ≠ .barArrive :=
  ⟨Trace.ptxLabel_kind_ne_barArrive _, Trace.ptxLabel_kind_ne_barArrive _⟩

/-- `Trace.toInterleaving_valid` at two traces of lengths 1 and 3. -/
theorem w1_mp3_valid : (w1.toInterleaving thOf id).Valid ∧ (mp3.toInterleaving thOf id).Valid :=
  ⟨Trace.toInterleaving_valid _ _ _, Trace.toInterleaving_valid _ _ _⟩

/-- **`Trace.toInterleaving_sc` at two traces** of lengths 1 and 3: the candidates of `w1`'s and
`mp3`'s interleavings are SC-consistent. -/
theorem w1_mp3_sc : (w1.toInterleaving thOf id).toCand.SCConsistent ∧
    (mp3.toInterleaving thOf id).toCand.SCConsistent :=
  ⟨Trace.toInterleaving_sc _ _ _, Trace.toInterleaving_sc _ _ _⟩

/-- One event, a read of the location 0 by the agent 0 that names the source `1`, which is not an
event. -/
def rd1 : Trace ℕ ℕ := ⟨1, fun _ => ⟨0, .read, 0, some 1⟩⟩

/-- `Trace.lastWrite_iff` at two traces of lengths 3 and 1: in `mp3`'s interleaving the write is
the last write before the read to its byte, and in `rd1`'s the read is not the last write before
itself. -/
theorem lastWrite_mp3_rd1 :
    (mp3.toInterleaving thOf id).LastWrite (⟨0, by decide⟩ : Fin 3) (⟨1, by decide⟩ : Fin 3) 0 ∧
      ¬ (rd1.toInterleaving thOf id).LastWrite (⟨0, Nat.zero_lt_one⟩ : Fin 1)
        (⟨0, Nat.zero_lt_one⟩ : Fin 1) 0 :=
  ⟨(Trace.lastWrite_iff (th := thOf) (tr := mp3) (w := ⟨0, by decide⟩) (r := ⟨1, by decide⟩)
      Function.injective_id (by decide)).2 (by decide),
    fun h => absurd ((Trace.lastWrite_iff Function.injective_id rfl).1 h).1 (lt_irrefl 0)⟩

/-- **`Trace.wf_iff_lastWrite` at `mp3`**, a trace of length 3: it is well formed (`mp3_wf`), so its
read's source is in range and is the last write before it to its byte. -/
theorem mp3_rf : ∀ r : Fin mp3.n, (mp3.ev r).act = .read →
    (∀ k, (mp3.ev r).src = some k → k < mp3.n) ∧ ∀ w : Fin mp3.n,
      ((mp3.ev r).src = some w.val ↔ (mp3.toInterleaving thOf id).LastWrite w r (mp3.ev r).loc) :=
  (Trace.wf_iff_lastWrite Function.injective_id mp3).1 mp3_wf

/-- **Round 139's proposed right-hand side holds at `rd1`** (scratch/s139/a/REPORT.md
:66-:69): the one index `0` is neither named nor the last write before the read. -/
theorem rd1_old_rhs : ∀ r : Fin rd1.n, (rd1.ev r).act = .read → ∀ w : Fin rd1.n,
    ((rd1.ev r).src = some w.val ↔ (rd1.toInterleaving thOf id).LastWrite w r (rd1.ev r).loc) := by
  intro r _ w
  have hw₁ : w.val < 1 := w.isLt
  have hr₁ : r.val < 1 := r.isLt
  have hw : w = r := Fin.ext (by omega)
  subst hw
  refine ⟨fun h => ?_, fun h => absurd h.1 (lt_irrefl _)⟩
  have h' : (1 : ℕ) = w.val := Option.some.inj h
  omega

/-- **`rd1` is not well formed**: its source is neither the initial value nor an
event. -/
theorem rd1_not_wf : ¬ rd1.WF := by
  intro h
  rcases h (⟨0, Nat.zero_lt_one⟩ : Fin 1) rfl with ⟨hn, _⟩ | ⟨w, hs, hlt, _⟩
  · have hn' : (some 1 : Option ℕ) = none := hn
    cases hn'
  · have h' : (1 : ℕ) = w.val := Option.some.inj hs
    have hw₁ : w.val < 1 := w.isLt
    omega

/-- **`Trace.wf_iff_lastWrite` at `rd1`**, a trace of length 1: its right-hand side fails at `rd1`,
which is not well formed, at its range condition (`rd1_old_rhs`: the rest holds). -/
theorem rd1_not_rhs : ¬ ∀ r : Fin rd1.n, (rd1.ev r).act = .read →
    (∀ k, (rd1.ev r).src = some k → k < rd1.n) ∧ ∀ w : Fin rd1.n,
      ((rd1.ev r).src = some w.val ↔ (rd1.toInterleaving thOf id).LastWrite w r (rd1.ev r).loc) :=
  fun h => rd1_not_wf ((Trace.wf_iff_lastWrite Function.injective_id rd1).2 h)

/-- The events of `dup`: a write of the location 0 and a read of the location 1 that names no
source, both by the agent 0. -/
def dupEv (i : Fin 2) : TEvent ℕ ℕ :=
  if i.val = 0 then ⟨0, .write, 0, none⟩ else ⟨0, .read, 1, none⟩

/-- Two events, `dupEv`. -/
def dup : Trace ℕ ℕ := ⟨2, dupEv⟩

/-- **`Trace.wf_iff_lastWrite` needs an injective byte map**: `dup` is well formed
(no write to the location 1), and at the byte map that sends both locations to the byte 0 its
read names no source while the write is the last write before it to that byte. -/
theorem dup_wf_not_rhs : dup.WF ∧ ¬ ∀ r : Fin dup.n, (dup.ev r).act = .read →
    (∀ k, (dup.ev r).src = some k → k < dup.n) ∧ ∀ w : Fin dup.n,
      ((dup.ev r).src = some w.val ↔
        (dup.toInterleaving thOf fun _ => 0).LastWrite w r ((fun _ => 0) (dup.ev r).loc)) := by
  refine ⟨by unfold Trace.WF; decide, fun h => ?_⟩
  have hs := ((h (⟨1, by decide⟩ : Fin 2) (by decide)).2 (⟨0, by decide⟩ : Fin 2)).2
    ⟨show (0 : ℕ) < 1 by decide, Or.inl rfl, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      Or.inl rfl, ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, fun w' h₁ h₂ => by
        have a : 0 < w'.val := h₁
        have b : w'.val < 1 := h₂
        omega⟩
  cases hs

/-- A weak write of one byte at `a` by the thread `t` of CTA 0. -/
def wlab (t a : ℕ) : Label :=
  { kind := .write, sem := .weak, scope := .cta, thread := t, cta := 0, cluster := 0, gpu := 0,
    proxy := none, addr := a, size := 1, bar := 0, phase := 0, mem := .device }

/-- Two one-byte writes, to the bytes 0 and 1, by the threads 0 and 1, with empty relations. -/
def twoW : Cand where
  E := Fin 2
  lab i := wlab i.val i.val
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `twoW` has no step of SC order. -/
theorem twoW_noStep : ∀ a b, ¬ twoW.SCStep a b := by
  rintro a b (h | (⟨ℓ, h⟩ | h | ⟨-, ℓ, -, -, ⟨w, h, -⟩ | ⟨h, -⟩⟩) | h | h)
  · exact h
  · exact h
  · exact h
  · exact h
  · rcases h with h | h <;> exact Kind.noConfusion h
  · exact Kind.noConfusion h.1
  · exact h

/-- **`twoW` is SC-consistent**: its two writes do not overlap, so `Cand.CoTotal`
asks nothing of its coherence, and it has no step of SC order. -/
theorem twoW_sc : twoW.SCConsistent := by
  refine ⟨⟨fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ h => h, fun _ _ _ h => h.elim,
    fun _ => Set.finite_empty.subset fun _ h => h.elim, ?_⟩, ?_, ?_,
    by rintro (_ | _) _ _ h <;> exact h.elim, ?_⟩
  · intro a b h
    left
    have h' : a.val = b.val := congrArg (fun t : ℕ × ℕ × ℕ × ℕ => t.2.2.2) h
    exact Fin.ext h'
  · rintro w w' hne - - ⟨ℓ, ⟨-, h₁, h₂⟩, ⟨-, h₃, h₄⟩⟩
    exfalso
    apply hne
    apply Fin.ext
    change w.val ≤ ℓ at h₁
    change ℓ < w.val + 1 at h₂
    change w'.val ≤ ℓ at h₃
    change ℓ < w'.val + 1 at h₄
    omega
  · rintro f₁ f₂ - ⟨h, -⟩
    exact Kind.noConfusion h
  · intro a h
    cases h with
    | single h => exact twoW_noStep _ _ h
    | tail _ h => exact twoW_noStep _ _ h

/-- **No interleaving's candidate is `twoW`** up to a bijection of events that keeps labels and
coherence: the two writes are distinct, so `Interleaving.toCand`'s coherence
relates them one way, while `twoW`'s relates nothing. -/
theorem twoW_not_toCand : ¬ ∃ (tr : Interleaving) (e : twoW.E ≃ Fin tr.n),
    (∀ a, tr.lab (e a) = twoW.lab a) ∧ ∀ a b, twoW.co a b ↔ tr.toCand.co (e a) (e b) := by
  rintro ⟨tr, e, hl, hco⟩
  let a₀ : twoW.E := (0 : Fin 2)
  let a₁ : twoW.E := (1 : Fin 2)
  have hne : e a₀ ≠ e a₁ := fun h =>
    Nat.zero_ne_one (congrArg Fin.val (show (0 : Fin 2) = 1 from e.injective h))
  have hw : ∀ a, (tr.lab (e a)).IsWrite := fun a => by rw [hl]; exact Or.inl rfl
  rcases lt_or_gt_of_ne hne with h | h
  · exact (hco a₀ a₁).2 ⟨h, hw a₀, hw a₁⟩
  · exact (hco a₁ a₀).2 ⟨h, hw a₁, hw a₀⟩

/-- **The converse with coherence kept on all writes is false**: `twoW` is
SC-consistent, has finitely many events, each a one-byte write labelled as a trace event, and no
dependency, and it is the candidate of no trace's interleaving (`Trace.toInterleaving`), at any
thread and byte maps, up to a bijection of events that keeps labels and coherence. -/
theorem twoW_not_trace : twoW.SCConsistent ∧ Finite twoW.E ∧
    (∀ a, twoW.lab a =
      Trace.ptxLabel id id (⟨(0, 0, 0, a.val), .write, a.val, none⟩ : TEvent _ ℕ)) ∧
    (∀ a b, ¬ twoW.dep a b) ∧ (∀ a b, ¬ twoW.sdep a b) ∧
    ¬ ∃ (A Lc : Type) (tr : Trace A Lc) (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ)
      (e : twoW.E ≃ Fin (tr.toInterleaving th ad).n),
      (∀ a, (tr.toInterleaving th ad).lab (e a) = twoW.lab a) ∧
        ∀ a b, twoW.co a b ↔ (tr.toInterleaving th ad).toCand.co (e a) (e b) :=
  ⟨twoW_sc, inferInstanceAs (Finite (Fin 2)), fun _ => rfl, fun _ _ h => h, fun _ _ h => h,
    fun ⟨_, _, tr, th, ad, e, h⟩ => twoW_not_toCand ⟨tr.toInterleaving th ad, e, h⟩⟩

/-- **`Trace.exists_of_scConsistent` at `twoW`**, a candidate of two events: some well-formed
trace and bijection keep its labels and its coherence between overlapping writes (where
`twoW_not_trace` shows that no trace keeps its coherence on all writes). -/
theorem twoW_trace : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoW.E ≃ Fin tr.n), tr.WF ∧
    (∀ a, (tr.toInterleaving id id).lab (e a) = twoW.lab a) ∧
    ∀ a b, (twoW.lab a).Overlap (twoW.lab b) →
      (twoW.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b)) := by
  have : Finite twoW.E := inferInstanceAs (Finite (Fin 2))
  obtain ⟨tr, e, hwf, hl, -, -, hco, -⟩ := Trace.exists_of_scConsistent twoW_sc
    (X := twoW) (hlab := fun a => ⟨⟨(0, 0, 0, a.val), .write, a.val, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)
  exact ⟨tr, e, hwf, hl, hco⟩

/-- **`Trace.exists_of_scConsistent` at `mp3`'s candidate**, of three events (a round trip of
`Trace.toInterleaving_sc`): some well-formed trace and bijection keep its labels, program order
and reads-from. -/
theorem mp3_trace : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ)
    (e : (mp3.toInterleaving thOf id).toCand.E ≃ Fin tr.n), tr.WF ∧
    (∀ a, (tr.toInterleaving id id).lab (e a) = (mp3.toInterleaving thOf id).toCand.lab a) ∧
    (∀ a b, (mp3.toInterleaving thOf id).toCand.po a b ↔
      (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
    ∀ w r ℓ, (mp3.toInterleaving thOf id).toCand.rf w r ℓ ↔
      (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ := by
  obtain ⟨tr, e, hwf, hl, hpo, hrf, -⟩ := Trace.exists_of_scConsistent
    (Trace.toInterleaving_sc mp3 thOf id)
    (hlab := fun a => ⟨⟨thOf (mp3.ev a).agent, (mp3.ev a).act, (mp3.ev a).loc, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)
  exact ⟨tr, e, hwf, hl, hpo, hrf⟩

/-- `twoW` with coherence `a ≠ b`: each of its two writes, to the bytes 0 and 1,
before the other. -/
def twoWco : Cand := { twoW with co := fun a b => a ≠ b }

/-- Two events of `twoW` whose labels overlap are one event: its writes are to different bytes. -/
theorem twoW_overlap {a b : twoW.E} (h : (twoW.lab a).Overlap (twoW.lab b)) : a = b := by
  obtain ⟨ℓ, ⟨-, h₁, h₂⟩, ⟨-, h₃, h₄⟩⟩ := h
  apply Fin.ext
  change a.val ≤ ℓ at h₁
  change ℓ < a.val + 1 at h₂
  change b.val ≤ ℓ at h₃
  change ℓ < b.val + 1 at h₄
  omega

/-- `twoWco` is well formed: its coherence relates two writes, and the rest is `twoW`'s. -/
theorem twoWco_wf : twoWco.WellFormed := by
  obtain ⟨h, -⟩ := twoW_sc
  exact ⟨h.1, h.2.1, fun _ _ _ => ⟨Or.inl rfl, Or.inl rfl⟩, h.2.2.2⟩

/-- **`twoWco` is not SC-consistent**: its coherence edges `0 → 1 → 0` are a cycle
of SC order (`Cand.SCStep`). -/
theorem twoWco_not_sc : ¬ twoWco.SCConsistent := by
  intro h
  have h01 : twoWco.SCStep (0 : Fin 2) (1 : Fin 2) :=
    Cand.SCStep.com (Or.inr (Or.inl (show (0 : Fin 2) ≠ 1 by decide)))
  have h10 : twoWco.SCStep (1 : Fin 2) (0 : Fin 2) :=
    Cand.SCStep.com (Or.inr (Or.inl (show (1 : Fin 2) ≠ 0 by decide)))
  exact h.2.2.2.2 (0 : Fin 2) (Relation.TransGen.head h01 (Relation.TransGen.single h10))

/-- **`twoWco` meets every conclusion of `Trace.exists_of_scConsistent`** at the
trace and bijection that it gives `twoW` (those of `twoW_trace`): its coherence differs from
`twoW`'s only between writes that do not overlap, which the conclusions do not compare. -/
theorem twoWco_old : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n), tr.WF ∧
    (∀ a, (tr.toInterleaving id id).lab (e a) = twoWco.lab a) ∧
    (∀ a b, twoWco.po a b ↔ (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
    (∀ w r ℓ, twoWco.rf w r ℓ ↔ (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ) ∧
    (∀ a b, (twoWco.lab a).Overlap (twoWco.lab b) →
      (twoWco.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b))) ∧
    (∀ a b, twoWco.sc a b ↔ (tr.toInterleaving id id).toCand.sc (e a) (e b)) ∧
    (∀ a b, twoWco.dep a b ↔ (tr.toInterleaving id id).toCand.dep (e a) (e b)) ∧
    ∀ a b, twoWco.sdep a b ↔ (tr.toInterleaving id id).toCand.sdep (e a) (e b) := by
  have : Finite twoW.E := inferInstanceAs (Finite (Fin 2))
  obtain ⟨tr, e, hwf, hl, hpo, hrf, hco, hsc, hd, hs⟩ := Trace.exists_of_scConsistent twoW_sc
    (X := twoW) (hlab := fun a => ⟨⟨(0, 0, 0, a.val), .write, a.val, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)
  refine ⟨tr, e, hwf, hl, hpo, hrf, fun a b hab => ?_, hsc, hd, hs⟩
  obtain rfl := twoW_overlap hab
  exact ⟨fun h => absurd rfl h, fun h => ((hco a a hab).2 h).elim⟩

/-- **`twoWco` fails the order condition at every trace and bijection**: its
coherence relates `0` to `1` and `1` to `0`, which cannot both be coherence edges of a trace's
candidate, since those join two writes and go forward in trace order, and these two cannot both go
forward. -/
theorem twoWco_not_order (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n) :
    ¬ ∀ a b, twoWco.co a b → (tr.toInterleaving id id).toCand.co (e a) (e b) := fun h =>
  lt_asymm (h (0 : Fin 2) (1 : Fin 2) (show (0 : Fin 2) ≠ 1 by decide)).1
    (h (1 : Fin 2) (0 : Fin 2) (show (1 : Fin 2) ≠ 0 by decide)).1

/-- **`Trace.exists_of_scConsistent` is one way and the order condition is needed**: `twoWco` has the other hypotheses of `Trace.exists_of_scConsistent` (finitely many events,
each labelled as a trace event, no dependency), is well formed and meets all its conclusions
(`twoWco_old`), is not SC-consistent (`twoWco_not_sc`), and fails the order condition of
`Trace.Represents` at every trace and bijection (`twoWco_not_order`). -/
theorem twoWco_one_way : Finite twoWco.E ∧
    (∀ a, ∃ t : TEvent (ℕ × ℕ × ℕ × ℕ) ℕ, twoWco.lab a = Trace.ptxLabel id id t) ∧
    (∀ a b, ¬ twoWco.dep a b) ∧ (∀ a b, ¬ twoWco.sdep a b) ∧ twoWco.WellFormed ∧
    (∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n), tr.WF ∧
      (∀ a, (tr.toInterleaving id id).lab (e a) = twoWco.lab a) ∧
      (∀ a b, twoWco.po a b ↔ (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
      (∀ w r ℓ, twoWco.rf w r ℓ ↔ (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ) ∧
      (∀ a b, (twoWco.lab a).Overlap (twoWco.lab b) →
        (twoWco.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b))) ∧
      (∀ a b, twoWco.sc a b ↔ (tr.toInterleaving id id).toCand.sc (e a) (e b)) ∧
      (∀ a b, twoWco.dep a b ↔ (tr.toInterleaving id id).toCand.dep (e a) (e b)) ∧
      ∀ a b, twoWco.sdep a b ↔ (tr.toInterleaving id id).toCand.sdep (e a) (e b)) ∧
    ¬ twoWco.SCConsistent ∧
    ∀ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n),
      ¬ ∀ a b, twoWco.co a b → (tr.toInterleaving id id).toCand.co (e a) (e b) :=
  ⟨inferInstanceAs (Finite (Fin 2)), fun a => ⟨⟨(0, 0, 0, a.val), .write, a.val, none⟩, rfl⟩,
    fun _ _ h => h, fun _ _ h => h, twoWco_wf, twoWco_old, twoWco_not_sc, twoWco_not_order⟩

/-- **`Trace.exists_represents` at `twoW`**, a candidate of two events: some
well-formed trace and bijection represent it, the order condition included. -/
theorem twoW_represents :
    ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoW.E ≃ Fin tr.n), Trace.Represents twoW tr e := by
  have : Finite twoW.E := inferInstanceAs (Finite (Fin 2))
  exact Trace.exists_represents twoW_sc
    (hlab := fun a => ⟨⟨(0, 0, 0, a.val), .write, a.val, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`Trace.exists_represents` at `mp3`'s candidate**, of three events: some
well-formed trace and bijection represent it. -/
theorem mp3_represents : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ)
    (e : (mp3.toInterleaving thOf id).toCand.E ≃ Fin tr.n),
    Trace.Represents (mp3.toInterleaving thOf id).toCand tr e :=
  Trace.exists_represents (Trace.toInterleaving_sc mp3 thOf id)
    (hlab := fun a => ⟨⟨thOf (mp3.ev a).agent, (mp3.ev a).act, (mp3.ev a).loc, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`Trace.scConsistent_of_represents` at `twoWco`**, of two events: no
well-formed trace and bijection represent it, since it is not SC-consistent. -/
theorem twoWco_not_represents (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n) :
    ¬ Trace.Represents twoWco tr e := fun h =>
  twoWco_not_sc (Trace.scConsistent_of_represents h)

/-- **`Trace.scConsistent_of_represents` at `mp3`'s candidate**, of three events, a round trip: the representation of `mp3_represents` gives its SC-consistency back. -/
theorem mp3_sc_of_represents : (mp3.toInterleaving thOf id).toCand.SCConsistent :=
  let ⟨_, _, h⟩ := mp3_represents
  Trace.scConsistent_of_represents h

/-- **`Trace.scConsistent_iff_represents` at `twoWco`**, of two events: both
sides are false (`twoWco_not_sc`, `twoWco_not_represents`). -/
theorem twoWco_iff : twoWco.SCConsistent ↔
    ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : twoWco.E ≃ Fin tr.n), Trace.Represents twoWco tr e := by
  have : Finite twoWco.E := inferInstanceAs (Finite (Fin 2))
  exact Trace.scConsistent_iff_represents
    (fun a => ⟨⟨(0, 0, 0, a.val), .write, a.val, none⟩, rfl⟩) (fun _ _ h => h) (fun _ _ h => h)

/-- **`Trace.scConsistent_iff_represents` at `mp3`'s candidate**, of three events:
both sides are true (`w1_mp3_sc`, `mp3_represents`). -/
theorem mp3_iff : (mp3.toInterleaving thOf id).toCand.SCConsistent ↔
    ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : (mp3.toInterleaving thOf id).toCand.E ≃ Fin tr.n),
      Trace.Represents (mp3.toInterleaving thOf id).toCand tr e :=
  Trace.scConsistent_iff_represents
    (fun a => ⟨⟨thOf (mp3.ev a).agent, (mp3.ev a).act, (mp3.ev a).loc, none⟩, rfl⟩)
    (fun _ _ h => h) (fun _ _ h => h)

/-- Two weak fences: two events of neither kind, by the agents `(0, 0, 0, 0)` and
`(0, 0, 0, 1)`, at the location 0. -/
def fences : Trace (ℕ × ℕ × ℕ × ℕ) ℕ := ⟨2, fun i => ⟨(0, 0, 0, i.val), .other, 0, none⟩⟩

/-- The candidate of `fences` at the identity maps with one coherence edge, from its first fence to
its second: coherence is trace order. -/
def fenceCo : Cand := { (fences.toInterleaving id id).toCand with co := fun a b => a < b }

/-- **`fenceCo` meets every conclusion of `Trace.exists_of_scConsistent`, and its coherence goes
forward in trace order**, one example: at `fences` and the identity bijection,
the trace is well formed (it has no read), the labels, program order, reads-from, the Fence-SC
order and the dependencies are those of `fences`'s candidate, coherence between overlapping
writes is compared at no pair (the fences access no byte), and the one coherence edge goes forward
(`e a < e b`). -/
theorem fenceCo_old : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : fenceCo.E ≃ Fin tr.n), (tr.WF ∧
    (∀ a, (tr.toInterleaving id id).lab (e a) = fenceCo.lab a) ∧
    (∀ a b, fenceCo.po a b ↔ (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
    (∀ w r ℓ, fenceCo.rf w r ℓ ↔ (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ) ∧
    (∀ a b, (fenceCo.lab a).Overlap (fenceCo.lab b) →
      (fenceCo.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b))) ∧
    (∀ a b, fenceCo.sc a b ↔ (tr.toInterleaving id id).toCand.sc (e a) (e b)) ∧
    (∀ a b, fenceCo.dep a b ↔ (tr.toInterleaving id id).toCand.dep (e a) (e b)) ∧
    ∀ a b, fenceCo.sdep a b ↔ (tr.toInterleaving id id).toCand.sdep (e a) (e b)) ∧
    ∀ a b, fenceCo.co a b → e a < e b :=
  ⟨fences, Equiv.refl _, ⟨fun _ h => (nomatch h), fun _ => rfl, fun _ _ => Iff.rfl,
    fun _ _ _ => Iff.rfl, fun a _ ⟨ℓ, h, _⟩ => (by
      rcases ((Trace.ptxLabel_byte (th := id) (ad := id) (fences.ev a) ℓ).1 h).1 with h | h <;>
        cases h),
    fun _ _ => Iff.rfl, fun _ _ => Iff.rfl, fun _ _ => Iff.rfl⟩, fun _ _ h => h⟩

/-- **`fenceCo` is not well formed**: it breaks the coherence clause of
`Cand.WellFormed`, since its coherence edge joins two fences, which do not write. -/
theorem fenceCo_not_wf : ¬ fenceCo.WellFormed := fun h =>
  absurd ((Trace.ptxLabel_isWrite (th := id) (ad := id) (fences.ev (0 : Fin 2))).1
    (h.2.2.1 (0 : Fin 2) (1 : Fin 2) (show (0 : Fin 2) < 1 by decide)).1) (by decide)

/-- **No trace and bijection represent `fenceCo`**, by
`Trace.scConsistent_of_represents`: it is not well formed, so not SC-consistent. -/
theorem fenceCo_not_represents (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : fenceCo.E ≃ Fin tr.n) :
    ¬ Trace.Represents fenceCo tr e := fun h =>
  fenceCo_not_wf (Trace.scConsistent_of_represents h).1

/-- **`Trace.ptxLabel_id` at the byte map `(· + 5)`**: the label of `mp3`'s read
(agent 1, location 0) at `thOf` and `(· + 5)` is the label at the identity maps of a read by
`(0, 0, 0, 1)` of the byte 5. -/
theorem ptxLabel_id_shift : Trace.ptxLabel thOf (· + 5) (mp3Ev 1) =
    Trace.ptxLabel id id (⟨(0, 0, 0, 1), .read, 5, some 0⟩ : TEvent _ ℕ) :=
  Trace.ptxLabel_id _ _ _

/-- **`Trace.ptxLabel_id` at the constant byte map**, not injective: the label of
`mp3`'s event of neither kind (agent 0, location 1) at `thOf` and `fun _ => 0` is the label at the
identity maps of an event of neither kind by `(0, 0, 0, 0)` at the byte 0. -/
theorem ptxLabel_id_const : Trace.ptxLabel thOf (fun _ => 0) (mp3Ev 2) =
    Trace.ptxLabel id id (⟨(0, 0, 0, 0), .other, 0, none⟩ : TEvent _ ℕ) :=
  Trace.ptxLabel_id _ _ _

/-- **`Trace.exists_represents` at `mp3`'s candidate at the byte map `(· + 5)`**:
`Trace.ptxLabel_id` gives the label hypothesis at maps other than the identity, with no renaming. -/
theorem mp3_shift_represents : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ)
    (e : (mp3.toInterleaving thOf (· + 5)).toCand.E ≃ Fin tr.n),
    Trace.Represents (mp3.toInterleaving thOf (· + 5)).toCand tr e :=
  Trace.exists_represents (Trace.toInterleaving_sc mp3 thOf (· + 5))
    (hlab := fun a => ⟨_, Trace.ptxLabel_id thOf (· + 5) (mp3.ev a)⟩)
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`Trace.exists_represents` at `mp3`'s candidate at the constant byte map**,
which is not injective: `Trace.ptxLabel_id` gives the label hypothesis. -/
theorem mp3_const_represents : ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ)
    (e : (mp3.toInterleaving thOf fun _ => 0).toCand.E ≃ Fin tr.n),
    Trace.Represents (mp3.toInterleaving thOf fun _ => 0).toCand tr e :=
  Trace.exists_represents (Trace.toInterleaving_sc mp3 thOf fun _ => 0)
    (hlab := fun a => ⟨_, Trace.ptxLabel_id thOf (fun _ => 0) (mp3.ev a)⟩)
    (fun _ _ h => h) (fun _ _ h => h)

/-- info: lint_strata: 16 declarations, no violation -/
#guard_msgs in
#lint_strata SC.provides_ordAcyclic SC.lawSound SC.d1Laws Cand.SCConsistent.baseAcyclic
  ptx95_ordAcyclic sc_ordAcyclic Interleaving.scConsistent_iff Interleaving.wellFormed
  PTX95.d1Laws_but_ordAcyclic Trace.toInterleaving_sc Trace.wf_iff_lastWrite
  Trace.exists_of_scConsistent Trace.ptxLabel_id Trace.exists_represents
  Trace.scConsistent_of_represents Trace.scConsistent_iff_represents

/--
info: footprint of GPUCore.Tests.SCContract.sc_ordAcyclic: 10 clauses
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.Cause: R-CAUSALITY-SHAPE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.FenceSCAx: PTX-8.10.2-FENCE-SC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCOverBase: R-FENCE-SC-BASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.NTASem: PTX-8.10.4-NTA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.NTASyn: R-NTA-SYNTACTIC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.PPBase: R-SAMEADDR (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.RmwSerial: R-RMW-SERIAL, PTX-8.7.2-RMW-PARTIAL (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.SCConsistent: R-SC-CAND (mem), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint sc_ordAcyclic

/--
info: 'GPUCore.Tests.SCContract.sc_ordAcyclic' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms sc_ordAcyclic

/--
info: 'GPUCore.Tests.SCContract.barProg_d1Laws' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms barProg_d1Laws

/--
info: 'GPUCore.Tests.SCContract.twoProg_ordAcyclic' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms twoProg_ordAcyclic

/--
info: 'GPUCore.Tests.SCContract.crossDep_not_sc' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms crossDep_not_sc

/-- info: 'GPUCore.Tests.SCContract.w1_mp3_sc' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms w1_mp3_sc

/-- info: 'GPUCore.Tests.SCContract.mp3_rf' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_rf

/-- info: 'GPUCore.Tests.SCContract.rd1_not_rhs' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms rd1_not_rhs

/-- info: 'GPUCore.Tests.SCContract.twoW_not_trace' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoW_not_trace

/-- info: 'GPUCore.Tests.SCContract.twoW_trace' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoW_trace

/-- info: 'GPUCore.Tests.SCContract.mp3_trace' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_trace

/-- info: 'GPUCore.Tests.SCContract.twoWco_one_way' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoWco_one_way

/-- info: 'GPUCore.Tests.SCContract.twoW_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoW_represents

/-- info: 'GPUCore.Tests.SCContract.mp3_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_represents

/-- info: 'GPUCore.Tests.SCContract.twoWco_not_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoWco_not_represents

/-- info: 'GPUCore.Tests.SCContract.mp3_sc_of_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_sc_of_represents

/-- info: 'GPUCore.Tests.SCContract.twoWco_iff' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms twoWco_iff

/-- info: 'GPUCore.Tests.SCContract.mp3_iff' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_iff

/-- info: 'GPUCore.Tests.SCContract.ptxLabel_id_shift' depends on axioms: [propext] -/
#guard_msgs in
#print axioms ptxLabel_id_shift

/-- info: 'GPUCore.Tests.SCContract.ptxLabel_id_const' depends on axioms: [propext] -/
#guard_msgs in
#print axioms ptxLabel_id_const

/-- info: 'GPUCore.Tests.SCContract.mp3_shift_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_shift_represents

/-- info: 'GPUCore.Tests.SCContract.mp3_const_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mp3_const_represents

/-- info: 'GPUCore.Tests.SCContract.fenceCo_old' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms fenceCo_old

/-- info: 'GPUCore.Tests.SCContract.fenceCo_not_wf' depends on axioms: [propext] -/
#guard_msgs in
#print axioms fenceCo_not_wf

/-- info: 'GPUCore.Tests.SCContract.fenceCo_not_represents' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms fenceCo_not_represents

end GPUCore.Tests.SCContract
