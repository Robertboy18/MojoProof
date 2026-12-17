module

public import GPUCoreTest.Frag
public import GPUCoreTest.Portability
public import GPUCore.ParInst

/-!
# The value theorem's witnesses and control

Tests of the value theorem (`Frag.ptx95_value`, `Frag.amd_value`, G1 step 2; GPUCore/ParInst.lean):
* `h1_value` and `h1_amd_value`: the completion witnesses at audit 173 H1's program `h1P` at
  `oneL`, one thread, at PTX95 (every option, `Frag.ptx95_value_of_terminates`) and at the HSA
  model (`Frag.amd_value_of_noRace`, from the absence of an HSA-race), every premise discharged;
  `h1P` has no load, so the values part holds vacuously there;
* `ld_value`: the completion witness with a load, `ldP` at `oneL` (a store of `5` to the byte 0,
  then a load of it), at PTX95 (every option) and at the HSA model, every premise discharged, with
  an event that reads the byte 0 (`reads_of_label`, for every run), so `RunValues` is not vacuous;
* `mpc_control`: the missing-fence control, message passing at CTA scope across two CTAs with a
  stale payload read (GPUCoreTest/Portability.lean's `mpNf .cta 1`), which both contracts allow
  and no interleaving numbers, so its race-freedom premises fail; an abstract candidate, not a
  run.
* `mr_ptx95_control` and `mr_amd_control`: the missing-fence control at a run (one example):
  relaxed message passing `mrP` at `lbL`, whose stale candidate `mrX` is a candidate
  (`mr_cands`) that PTX95 allows at every option (`mr_allowed`) and the HSA model allows
  (`mr_amd`), and that terminates (`mr_terminates`); the run of it (`run_of_cands`, `mr_run`)
  reads the flag's new value and the payload's initial `0` from before the payload write, no
  interleaving numbers it, and so, every other premise of `ptx95_value_of_terminates` and of
  `amd_value` holding, its conflicting accesses are not all ordered (base causality,
  HSA-happens-before);
* `br_amd_control`: open item 2's case, `t0: ld.acquire x; arrive 0` and
  `t1: wait 0; st.release x` (`brP` at `lbL`, not paired, `br_not_paired`; one example): a run
  whose candidate the HSA model allows (`br_amd`), race free at HSA-happens-before (`br_race`),
  in which the load reads the later store; HSA-happens-before orders neither the arrive before
  the wait nor the load before the store, so it and the barrier waits have a cycle, the premise
  that `amd_value` obtains from `hnb`; no interleaving numbers it. No candidate of `brP` in which
  the load reads the store terminates (`br_not_terminates`), so `amd_value`'s premise `hT`
  excludes it as well.
* `rv_hold`: audit 177 H1's case (one example, `rvP` at `lbL`): `t0` arrives and waits at the
  barrier 0, `t1` exits without arriving, so `t1`'s exit holds the wait (`Cand.BarHold`). The
  interleaving that `ptx95_value_of_terminates` gives orders the exit before the wait
  (`IsInterleaving.hold_lt`); the interleaving that runs `t0` first meets every other condition
  of `IsInterleaving` (validity, labels, program order, dependencies, reads-from) and orders the
  wait first, so those conditions alone allow it and `IsInterleaving` does not.
* `mpc_prog`: `mpc`'s program order and barrier synchronization have no cycle;
  `mpc_weak_control`: `mpc` has no weak interleaving either (`IsWeakInterleaving.strong`, no
  barrier wait), so `ptx95_value_weak`'s race-freedom premise fails there too.
* `fsc_control` (B305; one example, `fscP` at `lbL`, every option): a run whose
  candidate PTX95 allows, which terminates and whose conflicting pair is ordered by base causality
  (through the `fence.sc` pair), with a cycle of `Cand.PreservedRfBar` and the Fence-SC order, a
  weak interleaving (`ptx95_value_weak`) and no interleaving (`fsc_no_interleaving`): ordering
  `t0`'s hold by `t1`'s exit puts the store before the load, which reads the initial value.
* `staged_value` (every size): the two-round shared copy (`copyP n`) and the
  staged block program (`stagedP n k`, the shape of a staged matrix product) have no `fence.sc`
  (`staged_noFenceSC`) and are paired (`staged_paired`), so `ptx95_value_of_noFenceSC` applies
  with `hsc` discharged; `staged_sizes` checks `Litmus.Supported` at two sizes.
* `mr_hsa_control` (B299; one example): the run of `mr_amd_control` has no
  HSA-race (its conflicting pairs are exempt: relaxed, one byte, GPU scope), and no interleaving
  numbers it, so `amd_value_of_noRace`'s premise `hex` is needed. `weak_amd_values`:
  `amd_value_of_weak` (`hex` discharged when each conflicting pair has a weak access) at `h1P`
  and `ldP` (`seq_amd_weak`), every premise discharged.
* `mr_ptx95_raceFree` (R177-M2; one example): the same run has no PTX data race either
  (`mr_raceFree`: its conflicting pairs are morally strong), so `¬ DataRace` is not
  `ptx95_value`'s ordering premise.
* `staged_amd_value` (B299(b); every size): `amd_value_bar`, the HSA model's
  value theorem with barriers, at `copyP n` and `stagedP n k`, with its ordering premise `hrace`
  left; with two threads and a stage `hrace` fails at every run (  GPUCoreTest/FragAMD.lean's `staged_no_hrace`; that file's `fstaged_amd_value` discharges it at
  the fenced form `fstagedP n k`). `bar_amd_values`: `amd_value_bar` at `rvP` (a hold by an exit,
  no memory operation) and at `blP` (one thread: store, arrive, wait, load), every premise
  discharged; neither has a cross-thread memory effect.
* `weak_ptx95_values` (R177-M2's positive class; two examples at `oneL`, every option):
  `ptx95_value_of_weak` (race freedom gives the ordering premise when each conflicting pair has
  a weak access) at `ldP` and `blP` (`iso_ptx95_weak`), every premise discharged;
  `pa_ptx95_value`: the same at `paP` (`lbL`), a weak store and a weak load of two threads
  ordered through the barrier, `t0` arriving and `t1` waiting. Each has one write, so empty
  coherence (`chain_of_one`); GPUCoreTest/FragCo.lean has two runs with coherence edges
 .
General lemmas used by them, for every candidate, run or program as stated:
`terminates_of_time_dep`, `terminates_of_time_bar`, `terminates_of_time`, `noFenceSC_iso`,
`IsInterleaving.iso`, `IsWeakInterleaving.strong`, `replyByte_init`, `byte_iff`, `pos22`, `pos2`,
`barSW_map`,
`seq_amd_weak`, `iso_ptx95_weak` (for every run isomorphic to a valid interleaving's candidate
with no data race, weak memory operations and every two writes that share no byte joined, in
trace order, through overlapping writes), `chain_of_one` and `paired_stages`.
-/

@[expose] public section

namespace GPUCore.Frag.ValueTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test PTX GPUCore.Tests.AMDContract

/-- Two distinct events of a candidate isomorphic to an interleaving's candidate are in program
order one way, when the interleaving's events are of one thread (for every such interleaving and
candidate; `h1T` and `ldT` here). -/
theorem seq_ordered {tr : PTX.Interleaving} (hst : ∀ a b, (tr.lab a).SameThread (tr.lab b))
    {X : PTX.Cand} (i : X.Iso tr.toCand) {a b : X.E} (hne : a ≠ b) : X.po a b ∨ X.po b a := by
  rcases lt_trichotomy (i.e a) (i.e b) with h | h | h
  · exact .inl ((i.po a b).1 ⟨h, hst _ _⟩)
  · exact absurd (i.e.injective h) hne
  · exact .inr ((i.po b a).1 ⟨h, hst _ _⟩)

/-- **A candidate isomorphic to one with a time increasing along program order, reads-from, the
barrier waits and the dependencies terminates** (for every two isomorphic candidates, the second
finite, and every such time): every `Cand.PreservedRfBar` edge goes forwards in the time
(`Replay.reached_of_time`); a `Cand.BarNeeds` edge carries over the isomorphism
(`barHold_of_equiv`). -/
theorem terminates_of_time_dep {X Y : PTX.Cand} [Finite Y.E] (i : X.Iso Y) (t : Y.E → ℕ)
    (hpo : ∀ a b, Y.po a b → t a < t b) (hrf : ∀ a b ℓ, Y.rf a b ℓ → t a < t b)
    (hbn : ∀ a b, Y.BarNeeds a b → t a < t b) (hd : ∀ a b, Y.dep a b → t a < t b)
    (hs : ∀ a b, Y.sdep a b → t a < t b) : Terminates X := by
  have : Finite X.E := Finite.of_equiv _ i.e.symm
  have hl : ∀ c, X.lab (i.e.symm c) = Y.lab c := fun c => by rw [← i.lab, i.e.apply_symm_apply]
  intro x
  refine Replay.reached_of_time (fun a => t (i.e a)) ?_ (fun _ => Set.toFinite _) x
  rintro a b (⟨h, -⟩ | ⟨ℓ, h⟩ | h | h | h)
  · exact hpo _ _ ((i.po a b).2 h)
  · exact hrf _ _ ℓ ((i.rf a b ℓ).2 h)
  · refine hbn _ _ ?_
    rcases h with h | h
    · exact .inl ((i.barSW a b).2 h)
    · refine .inr (barHold_of_equiv i.e.symm hl ?_)
      rwa [i.e.symm_apply_apply, i.e.symm_apply_apply]
  · exact hd _ _ ((i.dep a b).2 h)
  · exact hs _ _ ((i.sdep a b).2 h)

/-- **A candidate isomorphic to one with a time increasing along program order, reads-from and
the barrier waits terminates** when that candidate has no dependency (for every two isomorphic
candidates, the second finite, and every such time; `terminates_of_time_dep`). -/
theorem terminates_of_time_bar {X Y : PTX.Cand} [Finite Y.E] (i : X.Iso Y) (t : Y.E → ℕ)
    (hpo : ∀ a b, Y.po a b → t a < t b) (hrf : ∀ a b ℓ, Y.rf a b ℓ → t a < t b)
    (hbn : ∀ a b, Y.BarNeeds a b → t a < t b) (hd : ∀ a b, ¬ Y.dep a b)
    (hs : ∀ a b, ¬ Y.sdep a b) : Terminates X :=
  terminates_of_time_dep i t hpo hrf hbn (fun a b h => (hd a b h).elim)
    fun a b h => (hs a b h).elim

/-- **A candidate isomorphic to one with a time increasing along program order and reads-from
terminates** when that candidate has no barrier wait and no dependency (for every two isomorphic
candidates, the second finite, and every such time; `terminates_of_time_bar`, no `Cand.BarNeeds`
edge, each ending at a wait). -/
theorem terminates_of_time {X Y : PTX.Cand} [Finite Y.E] (i : X.Iso Y) (t : Y.E → ℕ)
    (hpo : ∀ a b, Y.po a b → t a < t b) (hrf : ∀ a b ℓ, Y.rf a b ℓ → t a < t b)
    (hk : ∀ a, (Y.lab a).kind ≠ .barWait) (hd : ∀ a b, ¬ Y.dep a b) (hs : ∀ a b, ¬ Y.sdep a b) :
    Terminates X :=
  terminates_of_time_bar i t hpo hrf (fun _ b h => absurd h.wait (hk b)) hd hs

/-- No event of a candidate isomorphic to one with no `fence.sc` is a `fence.sc` (for every two
isomorphic candidates). -/
theorem noFenceSC_iso {X Y : PTX.Cand} (i : X.Iso Y) (h : ∀ a, ¬ (Y.lab a).IsFenceSC) (a : X.E) :
    ¬ (X.lab a).IsFenceSC :=
  fun hf => h (i.e a) (by rw [i.lab]; exact hf)

/-- **A candidate isomorphic to an interleaving's candidate terminates** when the interleaving has
no barrier wait and no dependency (for every such interleaving and candidate; `h1T` and `ldT`
here): time is the position in the interleaving, along which every `Cand.PreservedRfBar` edge goes
forwards (`Replay.reached_of_time`): program order and reads-from go forwards in trace order
(`terminates_of_time`). -/
theorem seq_terminates {tr : PTX.Interleaving} (hk : ∀ a, (tr.lab a).kind ≠ .barWait)
    (hd : ∀ a b, ¬ tr.dep a b) (hs : ∀ a b, ¬ tr.sdep a b) {X : PTX.Cand} (i : X.Iso tr.toCand) :
    Terminates X :=
  terminates_of_time i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) hk hd hs

/-- **An interleaving of one thread, one view and the generic proxy has no data race** under any
fence proxy reading and causality shape (for every such interleaving; `ldT` here, and `h1T` by
GPUCoreTest/Frag.lean's `h1_raceFree`): overlapping events in trace order are in causality
order. -/
theorem seq_raceFree {tr : PTX.Interleaving} (hst : ∀ a b, (tr.lab a).SameThread (tr.lab b))
    (hv : ∀ a b, (tr.lab a).view = (tr.lab b).view) (hg : ∀ a, (tr.lab a).proxy = none)
    (fp : FenceProxy) (cs : CausalityShape) : ¬ tr.toCand.DataRace fp cs := by
  have hc : ∀ {a b : Fin tr.n}, a < b → (tr.lab a).Overlap (tr.lab b) →
      tr.toCand.Cause fp cs a b := fun {a b} h ⟨ℓ, ha, hb⟩ =>
    .inl ⟨.single (.inl ⟨h, hst a b⟩), ⟨ℓ, ha, hb⟩, .inl ⟨hv a b,
      .inl ⟨PTX.Label.actsIn_generic _ fp ha.1 (.inl (hg a)),
        PTX.Label.actsIn_generic _ fp hb.1 (.inl (hg b))⟩⟩⟩
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
  rcases lt_trichotomy a b with h | h | h
  · exact h₁ (hc h ⟨ℓ, ha, hb⟩)
  · exact hne h
  · exact h₂ (hc h ⟨ℓ, hb, ha⟩)

/-- A candidate isomorphic to `h1T`'s terminates (`seq_terminates`). -/
theorem h1_terminates {X : PTX.Cand} (i : X.Iso h1T.toCand) : Terminates X :=
  seq_terminates (by decide) (fun _ _ h => h) (fun _ _ h => h) i

/-- **The completion witness of PTX95's value theorem at `h1P`** (one example, `h1P` at `oneL`,
every option): a run of `h1P` whose candidate PTX95 allows (`h1_allowed`), numbered by an
interleaving whose sequential bytes each read returns (`ptx95_value_of_terminates`, every premise
discharged: `Terminates` by `h1_terminates`, no `fence.sc`, race freedom by program order,
`seq_ordered`). `h1P` has no load, so `RunValues` holds vacuously there. -/
theorem h1_value (o : PTXOptions) :
    ∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), (R.cand sc).Allowed o ∧ IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands h1_cands
  have hA := (i.allowed o).1 (h1_allowed o).2.2.2
  obtain ⟨tr, e, h⟩ := ptx95_value_of_terminates R sc hA (h1_terminates i)
    (noFenceSC_iso i (by unfold PTX.Label.IsFenceSC; decide)) fun a b ℓ hc =>
    (seq_ordered (by decide) i hc.1).imp (fun h => .single (Or.inl h)) fun h => .single (Or.inl h)
  exact ⟨R, sc, tr, e, hA, h⟩

/-- **The completion witness of the HSA model's value theorem at `h1P`** (one example, `h1P` at
`oneL`): as `h1_value`, by `amd_value_of_noRace`, the candidate HSA-consistent by `h1_amd`, with no
barrier arrive and no HSA-race (its conflicting pairs are in program order, `seq_ordered`). -/
theorem h1_amd_value :
    ∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), (R.cand sc).AMDConsistent ∧ IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands h1_cands
  have hX := i.amdConsistent.1 h1_amd
  have hka : ∀ a : Fin 4, (h1T.lab a).kind ≠ .barArrive := by decide
  have hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a := fun a b ℓ hc =>
    (seq_ordered (by decide) i hc.1).imp (fun h => .single (Or.inl h)) fun h => .single (Or.inl h)
  obtain ⟨tr, e, h⟩ := amd_value_of_noRace R sc hX (h1_terminates i)
    (fun a h => hka (i.e a) ((congrArg Label.kind (i.lab a)).trans h))
    (fun ⟨a, b, ℓ, ⟨hc, _, _⟩, h1, h2, _⟩ => (hrace a b ℓ hc).elim h1 h2)
    fun a b ℓ hc _ => hrace a b ℓ hc
  exact ⟨R, sc, tr, e, hX, h⟩

/-! ### A witness with a load -/

/-- A run event whose label is a read of the byte `ℓ` reads `ℓ` (for every program, launch, run,
event and byte): the converse of `reads_label` on a run's events. -/
theorem reads_of_label {P : Litmus} {L : Launch} (R : Run P L) {x : R.1.E} {ℓ : ℕ}
    (hr : (evLabel P (R.1.ev x)).IsRead) (hb : (evLabel P (R.1.ev x)).Byte ℓ) :
    (R.1.ev x).Reads ℓ := by
  obtain ⟨a, r, y, hev, -⟩ := R.2.2.1 x
  rw [hev] at hr hb ⊢
  cases r with
  | access as =>
    obtain ⟨x0, rfl⟩ := run_access_one R hev
    refine reads_one.2 ?_
    obtain ⟨-, h1, h2⟩ := hb
    cases hw : x0.write
    · exact ⟨hw, h1, h2⟩
    · simp [evLabel, hw, PTX.Label.IsRead] at hr
  | coll _ w _ => cases w <;> simp [evLabel, PTX.Label.IsRead] at hr
  | _ => simp [evLabel, PTX.Label.IsRead] at hr

/-- A one-thread program that stores `5` to the byte 0 and then loads the byte 0 into the register
0, both weak at CTA scope; one byte, starting at 0. -/
def ldP : Litmus where
  threads := [[.st 0 1 (.imm [5]) .weak .cta, .ld 0 0 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- No instruction of `ldP` is a store whose source is a register. -/
theorem ld_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (ldP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, ldP] at h

/-- The sequential interleaving of `ldP`: its store, its load and its exit in program order, with
no dependency. -/
abbrev ldT : PTX.Interleaving :=
  ⟨3, fun i => posLabel ldP (onePos ldP rfl i), fun _ _ => False, fun _ _ => False⟩

/-- **The sequential candidate of `ldP` is a candidate of `ldP`** (`Cands`, at `oneL`): the load
reads the byte 0 from the store. -/
theorem ld_cands : Cands ldP oneL ldT.toCand := by
  have hst : ∀ a b : Fin 3, (ldT.lab a).SameThread (ldT.lab b) := by decide
  refine ⟨by decide, by decide, onePos ldP rfl, fun _ => rfl,
    fun a b => ⟨fun h => ⟨rfl, h.1⟩, fun h => ⟨h.2, hst a b⟩⟩, tr_rf ldT, tr_u ldT,
    fun _ _ h => h.2, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      ld_noRegSt _ _ addr size r s sc h⟩⟩

/-- `ldT` is valid: it has no dependency and no barrier. -/
theorem ld_valid : ldT.Valid := by
  have hk : ∀ a : Fin 3, (ldT.lab a).kind ≠ .barArrive := by decide
  exact ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (hk a)⟩

/-- A candidate isomorphic to `ldT`'s terminates (`seq_terminates`). -/
theorem ld_terminates {X : PTX.Cand} (i : X.Iso ldT.toCand) : Terminates X :=
  seq_terminates (by decide) (fun _ _ h => h) (fun _ _ h => h) i

/-- **The completion witness of both value theorems with a load** (one example, `ldP` at `oneL`;
PTX95 at every option, and the HSA model): a run of `ldP` whose candidate PTX95 allows
(`tsc_ptx95`, with no data race by `seq_raceFree`) and the HSA model allows (`scConsistent_iff`),
with an event that reads the byte 0, numbered by an interleaving whose sequential bytes each read
returns, by `ptx95_value_of_terminates` (the first) and by `amd_value_of_noRace` (the second),
every premise discharged (`Terminates` by `ld_terminates`, race freedom by program order,
`seq_ordered`, so no HSA-race; no `fence.sc`, no barrier arrive). So `RunValues` is not vacuous
here. -/
theorem ld_value (o : PTXOptions) :
    ∃ (R : Run ldP oneL) (sc : R.1.E → R.1.E → Prop), (R.cand sc).Allowed o ∧
      (R.cand sc).AMDConsistent ∧ (∃ x, (R.1.ev x).Reads 0) ∧
      (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e) ∧
      ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands ld_cands
  have hA := (i.allowed o).1
    (PTX.tsc_ptx95 o ld_valid (seq_raceFree (by decide) (by decide) (by decide) _ _))
  have hX := i.amdConsistent.1 ((PTX.Interleaving.scConsistent_iff ld_valid).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent
  have hka : ∀ a : Fin 3, (ldT.lab a).kind ≠ .barArrive := by decide
  have hrd : (ldT.lab 1).IsRead ∧ (ldT.lab 1).Byte 0 :=
    ⟨.inl (by decide), .inl (.inl (by decide)), by decide, by decide⟩
  have hl := i.lab (i.e.symm 1)
  rw [i.e.apply_symm_apply] at hl
  have hrace : ∀ {hb : R.1.E → R.1.E → Prop}, (∀ a b, (R.cand sc).po a b → hb a b) →
      ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → hb a b ∨ hb b a := fun hpo a b _ hc =>
    (seq_ordered (by decide) i hc.1).imp (hpo a b) (hpo b a)
  refine ⟨R, sc, hA, hX, ⟨i.e.symm 1, reads_of_label R ?_ ?_⟩,
    ptx95_value_of_terminates R sc hA (ld_terminates i)
      (noFenceSC_iso i (by unfold PTX.Label.IsFenceSC; decide))
      (hrace fun _ _ h => .single (Or.inl h)),
    amd_value_of_noRace R sc hX (ld_terminates i)
      (fun a h => hka (i.e a) ((congrArg Label.kind (i.lab a)).trans h))
      (fun ⟨a, b, ℓ, ⟨hc, _, _⟩, h1, h2, _⟩ =>
        (hrace (hb := (R.cand sc).HsaHB) (fun _ _ h => .single (Or.inl h)) a b ℓ hc).elim h1 h2)
      fun a b ℓ hc _ => hrace (fun _ _ h => .single (Or.inl h)) a b ℓ hc⟩
  · have h := hrd.1
    rw [show ldT.lab 1 = (R.cand sc).lab (i.e.symm 1) from hl] at h
    exact h
  · have h := hrd.2
    rw [show ldT.lab 1 = (R.cand sc).lab (i.e.symm 1) from hl] at h
    exact h

/-- **`amd_value_of_weak` at a sequential run with weak accesses** (for every run whose candidate is
isomorphic to an interleaving's of one thread, HSA-consistent, with no barrier arrive and no strong
memory operation, and which terminates): program order orders each conflicting pair
(`seq_ordered`), so there is no HSA-race, and `hw` holds. -/
theorem seq_amd_weak {P : Litmus} {L : Launch} {tr : PTX.Interleaving} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) (i : (R.cand sc).Iso tr.toCand)
    (hst : ∀ a b, (tr.lab a).SameThread (tr.lab b)) (hX : tr.toCand.AMDConsistent)
    (hT : Terminates (R.cand sc)) (hk : ∀ a, (tr.lab a).kind ≠ .barArrive)
    (hw : ∀ a, (tr.lab a).IsMem → ¬ (tr.lab a).Strong) :
    ∃ (tr' : PTX.Interleaving) (e : R.1.E ≃ Fin tr'.n), IsInterleaving (R.cand sc) tr' e ∧
      RunValues R tr' e := by
  have hpo : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a := fun a b _ hc =>
    (seq_ordered hst i hc.1).imp (fun h => .single (Or.inl h)) fun h => .single (Or.inl h)
  refine amd_value_of_weak R sc (i.amdConsistent.1 hX) hT
    (fun a h => hk (i.e a) ((congrArg Label.kind (i.lab a)).trans h))
    (fun ⟨a, b, ℓ, ⟨hc, _, _⟩, h1, h2, _⟩ => (hpo a b ℓ hc).elim h1 h2)
    fun a _ _ hc => .inl fun hs => hw (i.e a) ?_ ?_
  · rw [show tr.lab (i.e a) = (R.cand sc).lab a from i.lab a]; exact hc.2.1.1
  · rw [show tr.lab (i.e a) = (R.cand sc).lab a from i.lab a]; exact hs

/-- **`amd_value_of_weak` at two sizes** (two examples at `oneL`: `h1P`, three weak stores, and
`ldP`, a weak store and a weak load): `seq_amd_weak`, every premise discharged. -/
theorem weak_amd_values :
    (∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e) ∧
    ∃ (R : Run ldP oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands h1_cands
  obtain ⟨R', sc', ⟨i'⟩⟩ := run_of_cands ld_cands
  exact ⟨⟨R, sc, seq_amd_weak R sc i (by decide) h1_amd (h1_terminates i) (by decide)
      (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)⟩,
    R', sc', seq_amd_weak R' sc' i' (by decide) ((PTX.Interleaving.scConsistent_iff ld_valid).2
      ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent (ld_terminates i') (by decide)
      (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)⟩

/-- **The missing-fence control**: message passing at CTA scope between threads of two CTAs
(`mpNf .cta 1`, the payload read reading the initial value): the release and the acquire do not
synchronize, so the relaxed payload write and read are ordered by no contract. An abstract
candidate, not the candidate of a run of `mpP`. -/
abbrev mpc : PTX.Cand := mpNf .cta 1 fun _ => false

/-- `mpc`'s payload write. -/
def c0 : mpc.E := ⟨0, by decide⟩
/-- `mpc`'s release of the flag. -/
def c1 : mpc.E := ⟨1, by decide⟩
/-- `mpc`'s acquire of the flag. -/
def c2 : mpc.E := ⟨2, by decide⟩
/-- `mpc`'s payload read. -/
def c3 : mpc.E := ⟨3, by decide⟩

/-- **No interleaving numbers `mpc`** (one example): program order and the flag's reads-from put
the payload write before the payload read, so in an interleaving the read's last write of the
byte `0` is the payload write, which `mpc`'s reads-from does not have. -/
theorem mpc_no_interleaving :
    ¬ ∃ (tr : PTX.Interleaving) (e : mpc.E ≃ Fin tr.n), IsInterleaving mpc tr e := by
  rintro ⟨tr, e, -, -, hl, hpo, -, -, hrf⟩
  have h01 : e c0 < e c1 := ((hpo c0 c1).1 ⟨by decide, Or.inl (by decide)⟩).1
  have h12 : e c1 < e c2 := ((hrf c1 c2 1).1 (Or.inl ⟨rfl, rfl, rfl⟩)).1
  have h23 : e c2 < e c3 := ((hpo c2 c3).1 ⟨by decide, Or.inr (by decide)⟩).1
  have key : ∀ a : Fin (2 * 1 + 2), a.val ≤ 1 → mpnAddr 1 a.val = 0 → a = c0 := by decide
  have hlw : tr.LastWrite (e c0) (e c3) 0 := by
    refine ⟨h01.trans (h12.trans h23), ?_, ?_, ?_, ?_, fun w' h1 h2 hw' hb' => ?_⟩
    · rw [hl]; exact (mpNf_isWrite c0).2 (by decide)
    · rw [hl]; exact (mpNf_byte c0 0).2 (by decide)
    · rw [hl]; exact (mpNf_isRead c3).2 (by decide)
    · rw [hl]; exact (mpNf_byte c3 0).2 (by decide)
    · rw [← e.apply_symm_apply w', hl] at hw' hb'
      have := key _ ((mpNf_isWrite _).1 hw') ((mpNf_byte _ 0).1 hb')
      rw [← e.apply_symm_apply w', this] at h1
      exact lt_irrefl _ h1
  rcases (hrf c0 c3 0).2 hlw with ⟨h, -⟩ | h
  · exact absurd h (by decide)
  · exact h

/-- `mpc` has no barrier wait. -/
theorem mpc_noWait : ∀ a : mpc.E, (mpc.lab a).kind ≠ .barWait := by decide

/-- `mpc` has no cycle of `Cand.PreservedRfBar` and the Fence-SC order: program order and
reads-from go up the event numbers, and it has no barrier wait, dependency or Fence-SC edge. -/
theorem mpc_hsc (a : mpc.E) :
    ¬ Relation.TransGen (fun a b => mpc.PreservedRfBar a b ∨ mpc.sc a b) a a := by
  have hs : ∀ a b : mpc.E, (mpc.PreservedRfBar a b ∨ mpc.sc a b) → a.val < b.val := by
    rintro a b ((⟨h, -⟩ | ⟨_, h⟩ | h | h | h) | h)
    · exact h.1
    · rcases h with ⟨h1, h2, -⟩ | h
      · omega
      · exact (show False from h).elim
    · exact absurd h.wait (mpc_noWait _)
    · exact h.elim
    · exact h.elim
    · exact h.elim
  have : ∀ a b, Relation.TransGen (fun a b => mpc.PreservedRfBar a b ∨ mpc.sc a b) a b →
      a.val < b.val := by
    intro a b h
    induction h with
    | single h => exact hs _ _ h
    | tail _ h ih => exact ih.trans (hs _ _ h)
  exact fun h => lt_irrefl _ (this a a h)

/-- `mpc`'s reads-from joins distinct events. -/
theorem mpc_rfne : ∀ w r ℓ, mpc.rf w r ℓ → w ≠ r := by
  rintro w r ℓ (⟨h1, h2, -⟩ | h) rfl
  · omega
  · exact h

/-- `mpc` has no cycle of program order and barrier synchronization: it has no barrier. -/
theorem mpc_prog (a : mpc.E) : ¬ Relation.TransGen (fun a b => mpc.po a b ∨ mpc.BarSW a b) a a := by
  have hk : ∀ a : mpc.E, (mpc.lab a).kind ≠ .barArrive := by decide
  have : ∀ a b, Relation.TransGen (fun a b => mpc.po a b ∨ mpc.BarSW a b) a b → a.val < b.val := by
    intro a b h
    induction h with
    | single h => rcases h with h | h; exacts [h.1, absurd h.1 (hk _)]
    | tail _ h ih => rcases h with h | h; exacts [ih.trans h.1, absurd h.1 (hk _)]
  exact fun h => lt_irrefl _ (this a a h)

/-- **The race-freedom premise of the value theorem is needed** (one example, `mpc`, every option):
PTX95 allows `mpc` (`mpNf_cta_allowed`) and the HSA model allows it (`mpNf_cta_amd`), its payload
read reads from before the payload write (`mpNf_readsBefore`), no interleaving numbers it, and so
(`value_of_laws` with `ptx95_laws` and `amd_laws`, every other premise holding) its conflicting
accesses are ordered neither by PTX95's base causality order nor by HSA-happens-before. -/
theorem mpc_control (o : PTXOptions) :
    mpc.Allowed o ∧ mpc.AMDConsistent ∧ mpc.ReadsBefore c3 c0 0 ∧
      ¬ (∃ (tr : PTX.Interleaving) (e : mpc.E ≃ Fin tr.n), IsInterleaving mpc tr e) ∧
      ¬ (∀ a b ℓ, mpc.Conflict a b ℓ → mpc.Base o.fenceProxy a b ∨ mpc.Base o.fenceProxy b a) ∧
      ¬ (∀ a b ℓ, mpc.Conflict a b ℓ → mpc.HsaHB a b ∨ mpc.HsaHB b a) := by
  refine ⟨mpNf_cta_allowed o 1 _, mpNf_cta_amd 1 _,
    mpNf_readsBefore (n := 1) (i := ⟨0, by decide⟩) rfl,
    mpc_no_interleaving, fun hr => mpc_no_interleaving ?_, fun hr => mpc_no_interleaving ?_⟩
  · exact value_of_laws (ptx95_laws (mpNf_cta_allowed o 1 _) (fun _ _ => rfl) fun _ => .inl rfl)
      mpNf_wf mpc_rfne (fun _ _ h => h.elim) (fun _ _ h => h.elim)
      (base_barNeeds_acyclic mpNf_wf mpc_hsc) hr
  · exact value_of_laws (amd_laws (mpNf_cta_amd 1 _)) mpNf_wf mpc_rfne (fun _ _ h => h.elim)
      (fun _ _ h => h.elim) (acyclic_of_noWait (hb := mpc.HsaHB)
        (fun _ _ _ h h' => Relation.TransGen.trans h h') (mpNf_cta_amd 1 _).2.2.2.1 mpc_noWait) hr

/-- **A weak interleaving of a candidate with no barrier wait is an interleaving** (for every such
candidate, interleaving and numbering): a hold ends at a wait (`Cand.BarHold`). -/
theorem IsWeakInterleaving.strong {X : PTX.Cand} {tr : PTX.Interleaving} {e : X.E ≃ Fin tr.n}
    (h : IsWeakInterleaving X tr e) (hw : ∀ a, (X.lab a).kind ≠ .barWait) :
    IsInterleaving X tr e := by
  refine ⟨h.1, fun i j hij => absurd ?_ (hw (e.symm j)), h.2⟩
  rw [← h.2.1 (e.symm j), e.apply_symm_apply]
  exact hij.1

/-- **The race-freedom premise of the weak value theorem is needed** (one example, `mpc`, every
option): as `mpc_control`, by `weak_value_of_laws` with `ptx95_laws`, whose premise of no cycle of
program order and barrier synchronization is `mpc_prog`; a weak interleaving of `mpc`, which has no
barrier wait, is an interleaving (`IsWeakInterleaving.strong`), and none numbers it. -/
theorem mpc_weak_control (o : PTXOptions) :
    ¬ (∃ (tr : PTX.Interleaving) (e : mpc.E ≃ Fin tr.n), IsWeakInterleaving mpc tr e) ∧
      ¬ (∀ a b ℓ, mpc.Conflict a b ℓ → mpc.Base o.fenceProxy a b ∨ mpc.Base o.fenceProxy b a) := by
  have hno : ¬ ∃ (tr : PTX.Interleaving) (e : mpc.E ≃ Fin tr.n), IsWeakInterleaving mpc tr e :=
    fun ⟨tr, e, h⟩ => mpc_no_interleaving ⟨tr, e, IsWeakInterleaving.strong h mpc_noWait⟩
  refine ⟨hno, fun hr => hno ?_⟩
  exact weak_value_of_laws (ptx95_laws (mpNf_cta_allowed o 1 _) (fun _ _ => rfl) fun _ => .inl rfl)
    (fun _ _ h => .single (Or.inr (Or.inr (Or.inl h)))) mpNf_wf mpc_rfne (fun _ _ h => h.elim)
    (fun _ _ h => h.elim) mpc_prog hr

/-! ### The missing-fence control at a run -/

/-- **An interleaving that numbers a candidate numbers every candidate isomorphic to it** (for
every two isomorphic candidates, interleaving and numbering), through the isomorphism. -/
theorem IsInterleaving.iso {X Y : PTX.Cand} (i : X.Iso Y) {tr : PTX.Interleaving}
    {e : X.E ≃ Fin tr.n} (h : IsInterleaving X tr e) : IsInterleaving Y tr (i.e.symm.trans e) := by
  obtain ⟨hv, hh, hl, hpo, hd, hs, hrf⟩ := h
  refine ⟨hv, hh, fun a => ?_, fun a b => ?_, fun a b => ?_, fun a b => ?_, fun w r ℓ => ?_⟩
  · have := i.lab (i.e.symm a)
    rw [i.e.apply_symm_apply] at this
    exact (hl (i.e.symm a)).trans this.symm
  · have := i.po (i.e.symm a) (i.e.symm b)
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.trans (hpo (i.e.symm a) (i.e.symm b))
  · have := i.dep (i.e.symm a) (i.e.symm b)
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.trans (hd (i.e.symm a) (i.e.symm b))
  · have := i.sdep (i.e.symm a) (i.e.symm b)
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.trans (hs (i.e.symm a) (i.e.symm b))
  · have := i.rf (i.e.symm w) (i.e.symm r) ℓ
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.trans (hrf (i.e.symm w) (i.e.symm r) ℓ)

/-- **A run's read with no reads-from source for a byte returns the initial value there** (for
every program, launch, run, event and byte): `ReadsFrom`'s value clause. -/
theorem replyByte_init {P : Litmus} {L : Launch} (R : Run P L) {x : R.1.E} {ℓ : ℕ}
    (hx : (R.1.ev x).Reads ℓ) (hn : ∀ w, ¬ R.1.rf w x ℓ) : replyByte R x ℓ = P.init ℓ := by
  obtain ⟨a, r, y, hev, -⟩ := R.2.2.1 x
  cases r with
  | access as =>
    obtain ⟨val, hy, hval⟩ := R.1.readsFrom.2 x a as y hev
    rw [replyByte_of_reads R hev hy hx]
    rcases hval ℓ hx with ⟨w, hw, -, -⟩ | ⟨-, hinit⟩
    · exact absurd hw (hn w)
    · exact hinit
  | _ => rw [hev] at hx; exact False.elim hx

/-- A memory operation of one byte reads or writes the byte `ℓ` exactly when `ℓ` is its address
(for every label of one byte when it is a memory operation). -/
theorem byte_iff {l : Label} (h : l.IsMem → l.size = 1) (ℓ : ℕ) :
    l.Byte ℓ ↔ l.IsMem ∧ ℓ = l.addr := by
  constructor
  · rintro ⟨hm, h1, h2⟩
    have := h hm
    exact ⟨hm, by omega⟩
  · rintro ⟨hm, rfl⟩
    have := h hm
    exact ⟨hm, le_rfl, by omega⟩

/-- Relaxed message passing: `t0` writes 1 to the data byte 0 and then 1 to the flag byte 1;
`t1` reads the flag byte 1 into the register 0 and then the data byte 0 into the register 1; all
relaxed at GPU scope (`mpP` with its release and acquire relaxed); two threads of one CTA; two
bytes, both starting at 0. -/
def mrP : Litmus where
  threads :=
    [[.st 0 1 (.imm [1]) .relaxed .gpu, .st 1 1 (.imm [1]) .relaxed .gpu],
      [.ld 0 1 1 .relaxed .gpu, .ld 1 0 1 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 2

/-- Each thread of `mrP` has two instructions. -/
theorem mr_len : ∀ a < 2, (mrP.instrs a).length = 2 := by decide

/-- The positions of a program of two threads of two instructions each (for every such program),
numbered `3 * thread + position` (`2` and `5` the exits). -/
def pos22 (P : Litmus) (hl : P.threads.length = 2) (hP : ∀ a < 2, (P.instrs a).length = 2) :
    Fin 6 ≃ InstrPos P where
  toFun i := ⟨(i.val / 3, i.val % 3), show i.val / 3 < P.threads.length by
      have := i.2; rw [hl]; omega,
    show i.val % 3 ≤ (P.instrs (i.val / 3)).length by
      have := i.2; rw [hP _ (by omega)]; omega⟩
  invFun p := ⟨p.1.1 * 3 + p.1.2, by
    have h1 : p.1.1 < 2 := hl ▸ p.2.1
    have h2 : p.1.2 ≤ (P.instrs p.1.1).length := p.2.2
    rw [hP _ h1] at h2
    omega⟩
  left_inv i := Fin.ext (show i.val / 3 * 3 + i.val % 3 = i.val by omega)
  right_inv p := by
    obtain ⟨⟨a, k⟩, h1, h2⟩ := p
    have h1' : a < 2 := hl ▸ h1
    have h2' : k ≤ (P.instrs a).length := h2
    rw [hP _ h1'] at h2'
    exact Subtype.ext (Prod.ext (show (a * 3 + k) / 3 = a by omega)
      (show (a * 3 + k) % 3 = k by omega))

/-- The positions of `mrP` (`pos22`). -/
abbrev mrPos : Fin 6 ≃ InstrPos mrP := pos22 mrP rfl mr_len

/-- Relaxed message passing's stale candidate: `mrP`'s positions (`mrPos`) labelled by
`posLabel`, program order by position within a thread, the flag read reading the flag write, the
data read reading no write (so the initial `0`), and no coherence, Fence-SC order or
dependency. Its events: `0` the data write, `1` the flag write, `3` the flag read, `4` the data
read, `2` and `5` the exits. -/
abbrev mrX : PTX.Cand where
  E := Fin 6
  lab i := posLabel mrP (mrPos i)
  po a b := a.val / 3 = b.val / 3 ∧ a.val % 3 < b.val % 3
  rf w r ℓ := w.val = 1 ∧ r.val = 3 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No instruction of `mrP` is a store of a register's bytes. -/
theorem mr_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (mrP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, mrP] at h

/-- The writes of `mrX` are its events `0` and `1`. -/
theorem mr_isWrite : ∀ a : Fin 6, (mrX.lab a).IsWrite ↔ a.val < 2 := by
  unfold Label.IsWrite; decide

/-- The reads of `mrX` are its events `3` and `4`. -/
theorem mr_isRead : ∀ a : Fin 6, (mrX.lab a).IsRead ↔ a.val = 3 ∨ a.val = 4 := by
  unfold Label.IsRead; decide

/-- The memory operations of `mrX` are its events other than the exits. -/
theorem mr_isMem : ∀ a : Fin 6, (mrX.lab a).IsMem ↔ a.val % 3 ≠ 2 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- Each memory operation of `mrX` accesses one byte. -/
theorem mr_size : ∀ a : Fin 6, (mrX.lab a).IsMem → (mrX.lab a).size = 1 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- The bytes of `mrX`'s events: a memory operation accesses its address. -/
theorem mr_byte (a : Fin 6) (ℓ : ℕ) : (mrX.lab a).Byte ℓ ↔ a.val % 3 ≠ 2 ∧ ℓ = (mrX.lab a).addr :=
  (byte_iff (mr_size a) ℓ).trans (and_congr_left' (mr_isMem a))

/-- `mrX`'s labels: no event releases, acquires, is a fence, a barrier operation or a
read-modify-write. -/
theorem mr_kinds : ∀ a : Fin 6, ¬ (mrX.lab a).Releasing ∧ ¬ (mrX.lab a).Acquiring ∧
    (mrX.lab a).kind ≠ .fence ∧ (mrX.lab a).kind ≠ .barArrive ∧ (mrX.lab a).kind ≠ .barWait ∧
    (mrX.lab a).kind ≠ .rmw := by
  unfold Label.Releasing Label.Acquiring; decide

/-- `mrX`'s memory operations are strong (relaxed) at GPU scope, all on one GPU. -/
theorem mr_strong : (∀ a : Fin 6, a.val % 3 ≠ 2 → (mrX.lab a).Strong ∧ (mrX.lab a).scope = .gpu) ∧
    ∀ a b : Fin 6, (mrX.lab a).gpu = (mrX.lab b).gpu := by
  unfold Label.Strong; decide

/-- Program order of `mrX` joins no two memory operations of one address. -/
theorem mr_po_addr : ∀ a b : Fin 6, mrX.po a b → a.val % 3 ≠ 2 → b.val % 3 ≠ 2 →
    (mrX.lab a).addr ≠ (mrX.lab b).addr := by decide

/-- Program order of `mrX` joins no two events that access one byte. -/
theorem mr_po_byte {a b : Fin 6} {ℓ : ℕ} (h : mrX.po a b) (ha : (mrX.lab a).Byte ℓ)
    (hb : (mrX.lab b).Byte ℓ) : False := by
  obtain ⟨ha', rfl⟩ := (mr_byte a ℓ).1 ha
  obtain ⟨hb', hb''⟩ := (mr_byte b _).1 hb
  exact mr_po_addr a b h ha' hb' hb''

/-- `mrX`'s reads-from is the flag read's of the flag write. -/
theorem mr_rf {w r : Fin 6} {ℓ : ℕ} (h : mrX.rf w r ℓ) : w = 1 ∧ r = 3 ∧ ℓ = 1 :=
  ⟨Fin.ext h.1, Fin.ext h.2.1, h.2.2⟩

/-- The reads of a write's byte from before it of `mrX`: only the data read's of the data
write. -/
theorem mr_rb_aux : ∀ r w : Fin 6, w.val < 2 → (r.val = 3 ∨ r.val = 4) →
    (mrX.lab r).addr = (mrX.lab w).addr → ¬ mrX.rf (1 : Fin 6) r (mrX.lab r).addr →
      r = 4 ∧ w = 0 := by
  decide

/-- **`mrX` reads a byte from before a write only at the data read and the data write**. -/
theorem mr_rb {r w : Fin 6} {ℓ : ℕ} (h : mrX.ReadsBefore r w ℓ) : r = 4 ∧ w = 0 := by
  obtain ⟨hw, hbw, ⟨_, -, h⟩ | ⟨hr, hbr, hn⟩⟩ := h
  · exact h.elim
  obtain ⟨-, rfl⟩ := (mr_byte r ℓ).1 hbr
  obtain ⟨-, hwa⟩ := (mr_byte w _).1 hbw
  exact mr_rb_aux r w ((mr_isWrite w).1 hw) ((mr_isRead r).1 hr) hwa (hn (1 : Fin 6))

/-- `mrX`'s data read reads the data byte from before the data write: the initial value. -/
theorem mr_stale : mrX.ReadsBefore (4 : Fin 6) (0 : Fin 6) 0 := by
  refine ⟨(mr_isWrite 0).2 (by decide), (mr_byte 0 0).2 ⟨by decide, by decide⟩,
    .inr ⟨(mr_isRead 4).2 (by decide), (mr_byte 4 0).2 ⟨by decide, by decide⟩, fun w h => ?_⟩⟩
  exact absurd h.2.2 (by decide)

/-- `mrX` has no synchronization: no `fence.sc`, barrier or release pattern. -/
theorem mr_sw {fp : FenceProxy} {a b : Fin 6} : ¬ mrX.SW fp a b := by
  rintro (⟨-, -, h⟩ | h | ⟨w, r, h, -⟩)
  · exact h
  · exact (mr_kinds a).2.2.2.1 h.1
  · exact (mr_kinds a).1 h.2.2.1

/-- Program order of `mrX` is transitive. -/
theorem mr_po_trans {a b c : Fin 6} (h : mrX.po a b) (h' : mrX.po b c) : mrX.po a c :=
  ⟨h.1.trans h'.1, h.2.trans h'.2⟩

/-- `mrX`'s base causality order is its program order. -/
theorem mr_base {fp : FenceProxy} {a b : Fin 6} (h : mrX.Base fp a b) : mrX.po a b := by
  induction h with
  | single h => exact h.resolve_right mr_sw
  | tail _ h ih => exact mr_po_trans ih (h.resolve_right mr_sw)

/-- **`mrX` has no causality order** (every fence proxy reading and shape): base causality is
program order, which joins no two overlapping events. -/
theorem mr_cause {fp : FenceProxy} {cs : CausalityShape} {a b : Fin 6} :
    ¬ mrX.Cause fp cs a b := by
  have hpp : ∀ x y, ¬ mrX.PPBase fp x y := by
    rintro x y ⟨h, ⟨ℓ, h1, h2⟩, -⟩
    exact mr_po_byte (mr_base h) h1 h2
  rintro (h | ⟨z, -, h⟩)
  exacts [hpp _ _ h, hpp _ _ h]

/-- Program order of `mrX` joins events of one thread. -/
theorem mr_po_thread : ∀ a b : Fin 6, mrX.po a b → (mrX.lab a).SameThread (mrX.lab b) := by
  decide

/-- Program order of `mrX` relates any two distinct events of one thread. -/
theorem mr_thread_po : ∀ a b : Fin 6, (mrX.lab a).SameThread (mrX.lab b) →
    a = b ∨ mrX.po a b ∨ mrX.po b a := by
  decide

/-- `mrX` is well formed. -/
theorem mr_wf : mrX.WellFormed := by
  refine ⟨fun w r ℓ h => ?_, fun w w' r ℓ h h' => Fin.ext (h.1.trans h'.1.symm),
    fun _ _ h => h.elim, fun _ _ h => h.elim, mr_po_thread, fun a h => lt_irrefl _ h.2,
    fun _ _ _ => mr_po_trans, fun _ => Set.toFinite (α := Fin 6) _, mr_thread_po⟩
  obtain ⟨rfl, rfl, rfl⟩ := mr_rf h
  exact ⟨(mr_isWrite 1).2 (by decide), (mr_isRead 3).2 (by decide),
    (mr_byte 1 1).2 ⟨by decide, by decide⟩, (mr_byte 3 1).2 ⟨by decide, by decide⟩⟩

/-- Two distinct writes of `mrX` do not overlap. -/
theorem mr_ww {w w' : Fin 6} (hne : w ≠ w') (hw : (mrX.lab w).IsWrite)
    (hw' : (mrX.lab w').IsWrite) (h : (mrX.lab w).Overlap (mrX.lab w')) : False := by
  obtain ⟨ℓ, h1, h2⟩ := h
  obtain ⟨-, rfl⟩ := (mr_byte w ℓ).1 h1
  obtain ⟨-, h2⟩ := (mr_byte w' _).1 h2
  have key : ∀ w w' : Fin 6, w ≠ w' → w.val < 2 → w'.val < 2 →
      (mrX.lab w).addr ≠ (mrX.lab w').addr := by decide
  exact key w w' hne ((mr_isWrite w).1 hw) ((mr_isWrite w').1 hw') h2

/-- The rank of `mrX`'s per-byte orders: the writes above the reads. -/
def mrRank (i : Fin 6) : ℕ := if i.val % 3 = 0 then 1 else 0

/-- **PTX95 allows `mrX`**, for every option `o`: it has no causality order (`mr_cause`), so the
clauses over it hold; its only reads-from is the flag's and its only read from before a write the
data read's (`mr_rb`), and program order joins no overlapping events. -/
theorem mr_allowed (o : PTXOptions) : mrX.Allowed o := by
  refine ⟨mr_wf, ⟨fun _ h => h, fun _ _ _ h => h.elim, fun w w' hne hw hw' ho _ =>
      (mr_ww hne hw hw' ho).elim, fun _ _ _ _ _ _ h => h⟩,
    fun _ _ _ _ _ h => (mr_cause h).elim, ?_, fun a _ ha => absurd ha (mr_kinds a).2.2.2.2.2,
    fun _ a _ hp => absurd hp.2.1 (mr_kinds a).2.2.2.2.2,
    ⟨fun _ _ _ h => (mr_cause h).elim, fun _ _ _ h => (mr_cause h).elim⟩, ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => h.elim,
      fun f _ _ hf => absurd hf.1 (mr_kinds f).2.2.1⟩, ?_⟩
  · -- Atomicity: the flag read reads from the flag write, the data read from before the data write
    rintro r w - - - ⟨⟨ℓ, -, h⟩, ℓ', h'⟩
    obtain ⟨rfl, -, -⟩ := mr_rf h
    exact absurd (mr_rb h').2 (by decide)
  · -- SC per location: program order joins no overlapping events, and the rank increases along
    -- reads-from and from-reads
    intro _ s _ hpair a ha hcyc
    have hst : ∀ x y, (x ∈ s ∧ y ∈ s ∧ (mrX.po x y ∨ mrX.Com x y)) → mrRank x < mrRank y := by
      rintro x y ⟨hx, hy, h | ⟨ℓ, h⟩ | h | ⟨-, ℓ, h⟩⟩
      · obtain ⟨ℓ, h1, h2⟩ := (hpair x hx y hy (fun h' => by subst h'; exact lt_irrefl _ h.2)).2
        exact (mr_po_byte h h1 h2).elim
      · obtain ⟨rfl, rfl, -⟩ := mr_rf h
        decide
      · exact h.elim
      · obtain ⟨rfl, rfl⟩ := mr_rb h
        decide
    have key : ∀ {x y}, Relation.TransGen (fun x y => x ∈ s ∧ y ∈ s ∧ (mrX.po x y ∨ mrX.Com x y))
        x y → mrRank x < mrRank y := by
      intro x y h
      induction h with
      | single h => exact hst _ _ h
      | tail _ h ih => exact ih.trans (hst _ _ h)
    exact lt_irrefl _ (key hcyc)
  · -- Fence-SC: no `fence.sc`
    cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf.1 (mr_kinds f).2.2.1
    | full => exact fun f _ hf => absurd hf.1 (mr_kinds f).2.2.1
  · -- No-Thin-Air: no dependency, and reads-from goes forwards
    have nta : ∀ d, mrX.NoThinAir d := fun d a hcyc => by
      have key : ∀ {x y}, Relation.TransGen (fun x y => mrX.deps d x y ∨ ∃ ℓ, mrX.rf x y ℓ) x y →
          x.val < y.val := by
        intro x y h
        induction h with
        | single h =>
          rcases h with h | ⟨ℓ, h⟩
          · exact False.elim (by cases d <;> exact h)
          · obtain ⟨rfl, rfl, -⟩ := mr_rf h; decide
        | tail _ h ih =>
          rcases h with h | ⟨ℓ, h⟩
          · exact False.elim (by cases d <;> exact h)
          · obtain ⟨rfl, rfl, -⟩ := mr_rf h; exact ih.trans (by decide)
      exact lt_irrefl _ (key hcyc)
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- `mrX`'s HSA-happens-before is its program order: it has no release, acquire or fence. -/
theorem mr_hb {a b : Fin 6} (h : mrX.HsaHB a b) : mrX.po a b :=
  hb_po (fun a _ h => (mr_kinds a).1 h.2.2.1) (fun a _ h => (mr_kinds a).2.2.1 h.1)
    (fun _ _ _ => mr_po_trans) h

/-- **The HSA model allows `mrX`**: happens-before is program order (`mr_hb`), which joins no
overlapping events, and the rank `mrRank` increases along each per-byte step. -/
theorem mr_amd : mrX.AMDConsistent := by
  refine ⟨mr_wf, fun w w' hne hw hw' ho => (mr_ww hne hw hw' ho).elim, fun _ _ h => h.elim,
    fun a h => lt_irrefl _ (mr_hb h).2, ⟨fun r w ℓ h hrf => ?_, fun w r ℓ h hrb => ?_⟩,
    coOrder_of_empty fun _ _ h => h, ?_, ?_⟩
  · obtain ⟨rfl, rfl, -⟩ := mr_rf hrf
    exact absurd (mr_hb h) (by decide)
  · obtain ⟨rfl, rfl⟩ := mr_rb hrb
    exact absurd (mr_hb h) (by decide)
  · intro ℓ a hcyc
    have hst : ∀ x y, mrX.HsaLocStep ℓ x y → mrRank x < mrRank y := by
      rintro x y ⟨h1, h2, h | h | h | ⟨-, h⟩⟩
      · exact (mr_po_byte (mr_hb h) h1 h2).elim
      · obtain ⟨rfl, rfl, -⟩ := mr_rf h
        decide
      · exact h.elim
      · obtain ⟨rfl, rfl⟩ := mr_rb h
        decide
    have key : ∀ {x y}, Relation.TransGen (mrX.HsaLocStep ℓ) x y → mrRank x < mrRank y := by
      intro x y h
      induction h with
      | single h => exact hst _ _ h
      | tail _ h ih => exact ih.trans (hst _ _ h)
    exact lt_irrefl _ (key hcyc)
  · rintro r w - - - - - - ⟨ℓ, h⟩ ℓ' h'
    obtain ⟨rfl, -, -⟩ := mr_rf h
    exact absurd (mr_rb h').2 (by decide)

/-- **Relaxed message passing's stale candidate is a candidate of `mrP`** (`Cands`, at `lbL`). -/
theorem mr_cands : Cands mrP lbL mrX := by
  refine ⟨by decide, by decide, mrPos, fun _ => rfl, fun _ _ => Iff.rfl, ?_,
    fun w w' e ℓ h h' => Fin.ext (h.1.trans h'.1.symm), fun _ _ h => h.elim, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      mr_noRegSt _ _ addr size r s sc h⟩⟩
  intro w e ℓ h
  obtain ⟨rfl, rfl, rfl⟩ := mr_rf h
  exact ⟨(mr_isWrite 1).2 (by decide), (mr_byte 1 1).2 ⟨by decide, by decide⟩,
    (mr_isRead 3).2 (by decide), (mr_byte 3 1).2 ⟨by decide, by decide⟩, by decide, by decide⟩

/-- **No interleaving numbers `mrX`** (one example): program order and the flag's reads-from put
the data write before the data read, so in an interleaving the data read's last write of the
byte `0` is the data write, which `mrX`'s reads-from does not have. -/
theorem mr_no_interleaving :
    ¬ ∃ (tr : PTX.Interleaving) (e : mrX.E ≃ Fin tr.n), IsInterleaving mrX tr e := by
  rintro ⟨tr, e, -, -, hl, hpo, -, -, hrf⟩
  have h01 : e (0 : Fin 6) < e (1 : Fin 6) :=
    ((hpo (0 : Fin 6) (1 : Fin 6)).1 ⟨by decide, by decide⟩).1
  have h13 : e (1 : Fin 6) < e (3 : Fin 6) := ((hrf (1 : Fin 6) (3 : Fin 6) 1).1 ⟨rfl, rfl, rfl⟩).1
  have h34 : e (3 : Fin 6) < e (4 : Fin 6) :=
    ((hpo (3 : Fin 6) (4 : Fin 6)).1 ⟨by decide, by decide⟩).1
  have key : ∀ a : Fin 6, a.val < 2 → a.val % 3 ≠ 2 → 0 = (mrX.lab a).addr → a = 0 := by decide
  have hlw : tr.LastWrite (e (0 : Fin 6)) (e (4 : Fin 6)) 0 := by
    refine ⟨h01.trans (h13.trans h34), ?_, ?_, ?_, ?_, fun w' h1 h2 hw' hb' => ?_⟩
    · rw [hl]; exact (mr_isWrite 0).2 (by decide)
    · rw [hl]; exact (mr_byte 0 0).2 ⟨by decide, by decide⟩
    · rw [hl]; exact (mr_isRead 4).2 (by decide)
    · rw [hl]; exact (mr_byte 4 0).2 ⟨by decide, by decide⟩
    · rw [← e.apply_symm_apply w', hl] at hw' hb'
      obtain ⟨hm, ha⟩ := (mr_byte _ 0).1 hb'
      have := key _ ((mr_isWrite _).1 hw') hm ha
      rw [← e.apply_symm_apply w', this] at h1
      exact lt_irrefl _ h1
  exact absurd ((hrf (0 : Fin 6) (4 : Fin 6) 0).2 hlw).2.1 (by decide)

/-- A candidate isomorphic to `mrX` terminates (`terminates_of_time`, the time the event's
number). -/
theorem mr_terminates {X : PTX.Cand} (i : X.Iso mrX) : Terminates X :=
  terminates_of_time i (fun a : Fin 6 => a.val)
    (fun a b h => show a.val < b.val by have := h.2; have := h.1; omega)
    (fun a b ℓ h => by obtain ⟨rfl, rfl, -⟩ := mr_rf h; decide) (fun a => (mr_kinds a).2.2.2.2.1)
    (fun _ _ h => h) (fun _ _ h => h)

/-- The facts of a run whose candidate is isomorphic to `mrX` at its flag and data events. -/
theorem mr_run {R : Run mrP lbL} {sc : R.1.E → R.1.E → Prop} (i : (R.cand sc).Iso mrX) :
    (R.cand sc).rf (i.e.symm (1 : Fin 6)) (i.e.symm (3 : Fin 6)) 1 ∧
      (R.cand sc).ReadsBefore (i.e.symm (4 : Fin 6)) (i.e.symm (0 : Fin 6)) 0 ∧
      (R.1.ev (i.e.symm (4 : Fin 6))).Reads 0 ∧
      replyByte R (i.e.symm (4 : Fin 6)) 0 = 0 ∧
      ¬ ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  have hl : (R.cand sc).lab (i.e.symm (4 : Fin 6)) = mrX.lab (4 : Fin 6) :=
    (i.lab _).symm.trans (congrArg mrX.lab (i.e.apply_symm_apply (4 : Fin 6)))
  have hr : ((R.cand sc).lab (i.e.symm (4 : Fin 6))).IsRead := by
    rw [hl]; exact (mr_isRead 4).2 (by decide)
  have hb : ((R.cand sc).lab (i.e.symm (4 : Fin 6))).Byte 0 := by
    rw [hl]; exact (mr_byte 4 0).2 ⟨by decide, by decide⟩
  have hx : (R.1.ev (i.e.symm (4 : Fin 6))).Reads 0 := reads_of_label R hr hb
  refine ⟨?_, ?_, hx, replyByte_init R hx fun w h => ?_,
    fun ⟨tr, e, h⟩ => mr_no_interleaving ⟨tr, _, IsInterleaving.iso i h⟩⟩
  · have := i.rf (i.e.symm (1 : Fin 6)) (i.e.symm (3 : Fin 6)) 1
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.1 ⟨rfl, rfl, rfl⟩
  · have := i.readsBefore (i.e.symm (4 : Fin 6)) (i.e.symm (0 : Fin 6)) 0
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.1 mr_stale
  · have := (i.rf w (i.e.symm (4 : Fin 6)) 0).2 h
    rw [i.e.apply_symm_apply] at this
    exact absurd this.2.2 (by decide)

/-- **The race-freedom premise of PTX95's value theorem is needed at a run** (one example, `mrP`
at `lbL`, every option `o`): a run of relaxed message passing whose candidate PTX95 allows
(`mr_allowed`) and terminates (`mr_terminates`), whose flag read reads the flag write and whose
data read reads the data byte from before the data write, returning the initial `0` (stale); no
interleaving numbers it (`mr_no_interleaving`), so, every other premise of
`ptx95_value_of_terminates` holding (no `fence.sc`), its conflicting accesses are not all ordered
by base causality. -/
theorem mr_ptx95_control (o : PTXOptions) :
    ∃ (R : Run mrP lbL) (sc : R.1.E → R.1.E → Prop) (f g r w : R.1.E),
      (R.cand sc).Allowed o ∧ Terminates (R.cand sc) ∧ (R.cand sc).rf f g 1 ∧
      (R.cand sc).ReadsBefore r w 0 ∧ (R.1.ev r).Reads 0 ∧ replyByte R r 0 = 0 ∧
      ¬ (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e) ∧
      ¬ (∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
        (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands mr_cands
  have hA := (i.allowed o).1 (mr_allowed o)
  obtain ⟨h1, h2, h3, h4, h5⟩ := mr_run i
  refine ⟨R, sc, _, _, _, _, hA, mr_terminates i, h1, h2, h3, h4, h5, fun hr => h5 ?_⟩
  obtain ⟨tr, e, h, -⟩ := ptx95_value_of_terminates R sc hA (mr_terminates i)
    (noFenceSC_iso i fun a h => (mr_kinds a).2.2.1 h.1) hr
  exact ⟨tr, e, h⟩

/-- **`mrX` has no data race** (for every fence proxy reading and causality shape, `Cand.DataRace`,
PTX ISA 9.5 §8.7.1): each conflicting pair, the data write and read or the flag write and read, is
morally strong (`Cand.MS`: relaxed, of one byte, at GPU scope of one GPU, in the generic proxy). -/
theorem mr_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ mrX.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨-, ha, hb, -⟩, -, -, hn⟩
  obtain ⟨ha', rfl⟩ := (mr_byte a ℓ).1 ha
  obtain ⟨hb', hab⟩ := (mr_byte b _).1 hb
  obtain ⟨hs, hg⟩ := mr_strong
  have hl : ∀ l l' : Label, l.scope = .gpu → l.gpu = l'.gpu → l.Includes l' :=
    fun l l' h1 h2 => by simp [Label.Includes, h1, h2]
  have hgen : ∀ c : Fin 6, (mrX.lab c).Generic := by unfold Label.Generic; decide
  have hpa := Label.actsIn_generic _ fp ((mr_isMem a).2 ha') (hgen a)
  have hpb := Label.actsIn_generic _ fp ((mr_isMem b).2 hb') (hgen b)
  exact hn ⟨.inr ⟨(hs a ha').1, (hs b hb').1, hl _ _ (hs a ha').2 (hg a b),
      hl _ _ (hs b hb').2 (hg b a)⟩, by rw [hpa]; exact Option.some_ne_none _, hpa.trans hpb.symm,
    fun _ _ => ⟨hab, (mr_size a ((mr_isMem a).2 ha')).trans (mr_size b ((mr_isMem b).2 hb')).symm⟩⟩

/-- **PTX95's race freedom is not the ordering premise of its value theorem** (R177-M2; one example,
`mrP` at `lbL`, every option `o`): the run of `mr_ptx95_control`, which PTX95 allows and which
terminates, has no data race (`mr_raceFree`: PTX ISA 9.5 §8.7.1 exempts morally strong pairs, as
HSA exempts atomic ones), and no interleaving numbers it; so `¬ Cand.DataRace` does not give
`ptx95_value`'s `hrace` (base-causality order of each conflicting pair), here or in general. -/
theorem mr_ptx95_raceFree (o : PTXOptions) : ∃ (R : Run mrP lbL) (sc : R.1.E → R.1.E → Prop),
    (R.cand sc).Allowed o ∧ Terminates (R.cand sc) ∧
    ¬ (R.cand sc).DataRace o.fenceProxy o.causality ∧
    ¬ ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands mr_cands
  refine ⟨R, sc, (i.allowed o).1 (mr_allowed o), mr_terminates i, ?_, (mr_run i).2.2.2.2⟩
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, hw⟩, h1, h2, h3⟩
  exact mr_raceFree o.fenceProxy o.causality ⟨i.e a, i.e b, ℓ, ⟨i.e.injective.ne hne,
    by rw [i.lab]; exact ha, by rw [i.lab]; exact hb, by rw [i.lab, i.lab]; exact hw⟩,
    fun h => h1 ((i.cause _ _ a b).1 h), fun h => h2 ((i.cause _ _ b a).1 h),
    fun h => h3 ((i.ms _ a b).1 h)⟩

/-- **The race-freedom premise of the HSA model's value theorem is needed at a run** (one example,
`mrP` at `lbL`): as `mr_ptx95_control`, the HSA model allowing the run's candidate (`mr_amd`),
which has no barrier arrive; so, every other premise of `amd_value` holding, its conflicting
accesses are not all ordered by HSA-happens-before. -/
theorem mr_amd_control :
    ∃ (R : Run mrP lbL) (sc : R.1.E → R.1.E → Prop) (f g r w : R.1.E),
      (R.cand sc).AMDConsistent ∧ Terminates (R.cand sc) ∧
      (∀ a, ((R.cand sc).lab a).kind ≠ .barArrive) ∧ (R.cand sc).rf f g 1 ∧
      (R.cand sc).ReadsBefore r w 0 ∧ (R.1.ev r).Reads 0 ∧ replyByte R r 0 = 0 ∧
      ¬ (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e) ∧
      ¬ (∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands mr_cands
  have hX := i.amdConsistent.1 mr_amd
  have hnb : ∀ a, ((R.cand sc).lab a).kind ≠ .barArrive := fun a h =>
    (mr_kinds (i.e a)).2.2.2.1 ((congrArg Label.kind (i.lab a)).trans h)
  obtain ⟨h1, h2, h3, h4, h5⟩ := mr_run i
  refine ⟨R, sc, _, _, _, _, hX, mr_terminates i, hnb, h1, h2, h3, h4, h5, fun hr => h5 ?_⟩
  obtain ⟨tr, e, h, -⟩ := amd_value R sc hX (mr_terminates i) hnb hr
  exact ⟨tr, e, h⟩

/-- **The premise `hex` of `amd_value_of_noRace` is needed at a run** (B299; one
example, `mrP` at `lbL`): the run of `mr_amd_control`, HSA-consistent, terminating, with no
barrier arrive and no HSA-race (`Cand.HsaRace`: its conflicting pairs, the data write and read and
the flag write and read, are relaxed, of one byte and at GPU scope of one GPU, so exempt,
`Cand.HsaExempt`); no interleaving numbers it (`mr_run`), so, every other premise of
`amd_value_of_noRace` holding, `hex` fails. -/
theorem mr_hsa_control : ∃ (R : Run mrP lbL) (sc : R.1.E → R.1.E → Prop),
    (R.cand sc).AMDConsistent ∧ Terminates (R.cand sc) ∧
    (∀ a, ((R.cand sc).lab a).kind ≠ .barArrive) ∧ ¬ (R.cand sc).HsaRace ∧
    ¬ ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands mr_cands
  obtain ⟨hs, hg⟩ := mr_strong
  have hl : ∀ l l' : Label, l.scope = .gpu → l.gpu = l'.gpu → l.hsaNorm.Includes l'.hsaNorm :=
    fun l l' h1 h2 => by simp [Label.Includes, Label.hsaNorm, h1, h2]
  have hi : ∀ c d : Fin 6, c.val % 3 ≠ 2 → (mrX.lab c).hsaNorm.Includes (mrX.lab d).hsaNorm :=
    fun c d hc => hl _ _ (hs c hc).2 (hg c d)
  refine ⟨R, sc, i.amdConsistent.1 mr_amd, mr_terminates i, fun a h =>
    (mr_kinds (i.e a)).2.2.2.1 ((congrArg Label.kind (i.lab a)).trans h), ?_, (mr_run i).2.2.2.2⟩
  rintro ⟨a, b, ℓ, ⟨⟨-, ha, hb, -⟩, -, -⟩, -, -, hn⟩
  rw [← i.lab a] at ha
  rw [← i.lab b] at hb
  obtain ⟨ha', rfl⟩ := (mr_byte _ ℓ).1 ha
  obtain ⟨hb', hab⟩ := (mr_byte _ _).1 hb
  refine hn ⟨?_, ?_, ?_, (i.hsaInclusive a b).1 ⟨hi _ _ ha', hi _ _ hb'⟩⟩
  · rw [← i.lab a]; exact (hs _ ha').1
  · rw [← i.lab b]; exact (hs _ hb').1
  · rw [← i.lab a, ← i.lab b]
    exact ⟨hab, (mr_size _ ((mr_isMem _).2 ha')).trans (mr_size _ ((mr_isMem _).2 hb')).symm⟩

/-! ### A barrier without fences under the HSA model (open item 2) -/

/-- **Barrier synchronization carries over the events' labels** (for every two candidates and
every map of events that keeps labels): `Cand.BarSW` reads only the labels. -/
theorem barSW_map {X Y : PTX.Cand} (f : X.E → Y.E) (hl : ∀ a, Y.lab (f a) = X.lab a) {a b : X.E}
    (h : X.BarSW a b) : Y.BarSW (f a) (f b) := by
  unfold PTX.Cand.BarSW at h ⊢
  rw [hl, hl]
  exact h

/-- Open item 2's program: `t0` reads the byte 0 with acquire semantics into the register 0 and
then arrives at the barrier 0; `t1` waits at the barrier 0 and then writes 1 to the byte 0 with
release semantics; GPU scope, two threads of one CTA, one byte starting at 0. `t1`'s wait has no
arrive of its own before it, so `brP` is not paired (`br_not_paired`); `Cands` asks only placement
and bounds, and the wait is of the phase 0 (`waitedPhase`), the phase of `t0`'s arrive. -/
def brP : Litmus where
  threads := [[.ld 0 0 1 .acquire .gpu, .arrive 0], [.wait 0, .st 0 1 (.imm [1]) .release .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- `brP`'s threads have two instructions each. -/
theorem br_len : ∀ a < 2, (brP.instrs a).length = 2 := by decide

/-- `brP` is not paired: `t1`'s wait follows no arrive of `t1`. -/
theorem br_not_paired : ¬ brP.Paired := by decide

/-- The positions of `brP` (`pos22`). -/
abbrev brPos : Fin 6 ≃ InstrPos brP := pos22 brP rfl br_len

/-- The candidate of `brP` in which the load reads the later store: `brP`'s positions (`brPos`)
labelled by `posLabel`, program order by position within a thread, the load reading the byte 0
from the store, and no coherence, Fence-SC order or dependency. Its events: `0` the load, `1` the
arrive, `3` the wait, `4` the store, `2` and `5` the exits. -/
abbrev brX : PTX.Cand where
  E := Fin 6
  lab i := posLabel brP (brPos i)
  po a b := a.val / 3 = b.val / 3 ∧ a.val % 3 < b.val % 3
  rf w r ℓ := w.val = 4 ∧ r.val = 0 ∧ ℓ = 0
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No instruction of `brP` is a store of a register's bytes. -/
theorem br_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (brP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, brP] at h

/-- The write of `brX` is its event `4`. -/
theorem br_isWrite : ∀ a : Fin 6, (brX.lab a).IsWrite ↔ a.val = 4 := by
  unfold Label.IsWrite; decide

/-- The read of `brX` is its event `0`. -/
theorem br_isRead : ∀ a : Fin 6, (brX.lab a).IsRead ↔ a.val = 0 := by
  unfold Label.IsRead; decide

/-- The memory operations of `brX` are its events `0` and `4`. -/
theorem br_isMem : ∀ a : Fin 6, (brX.lab a).IsMem ↔ a.val = 0 ∨ a.val = 4 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- Each memory operation of `brX` accesses one byte. -/
theorem br_size : ∀ a : Fin 6, (brX.lab a).IsMem → (brX.lab a).size = 1 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- Every label of `brX` has the address 0. -/
theorem br_addr : ∀ a : Fin 6, (brX.lab a).addr = 0 := by decide

/-- No event of `brX` is a fence. -/
theorem br_nofence : ∀ a : Fin 6, (brX.lab a).kind ≠ .fence := by decide

/-- The bytes of `brX`'s events: the load and the store access the byte 0. -/
theorem br_byte (a : Fin 6) (ℓ : ℕ) : (brX.lab a).Byte ℓ ↔ (a.val = 0 ∨ a.val = 4) ∧ ℓ = 0 := by
  rw [byte_iff (br_size a), br_isMem, br_addr]

/-- `brX`'s reads-from is the load's of the store. -/
theorem br_rf {w r : Fin 6} {ℓ : ℕ} (h : brX.rf w r ℓ) : w = 4 ∧ r = 0 ∧ ℓ = 0 :=
  ⟨Fin.ext h.1, Fin.ext h.2.1, h.2.2⟩

/-- No read of `brX` reads a byte from before a write: its one read reads its one byte from the
store, and there is no coherence. -/
theorem br_rb {r w : Fin 6} {ℓ : ℕ} : ¬ brX.ReadsBefore r w ℓ := by
  rintro ⟨-, -, ⟨_, -, h⟩ | ⟨hr, hb, hn⟩⟩
  · exact h
  · exact hn (4 : Fin 6) ⟨rfl, (br_isRead r).1 hr, ((br_byte r ℓ).1 hb).2⟩

/-- Program order of `brX` keeps the thread. -/
theorem br_po_thread : ∀ a b : Fin 6, brX.po a b → (brX.lab a).SameThread (brX.lab b) := by
  decide

/-- Program order of `brX` relates any two distinct events of one thread. -/
theorem br_thread_po : ∀ a b : Fin 6, (brX.lab a).SameThread (brX.lab b) →
    a = b ∨ brX.po a b ∨ brX.po b a := by
  decide

/-- `brX` is well formed. -/
theorem br_wf : brX.WellFormed := by
  refine ⟨fun w r ℓ h => ?_, fun w w' r ℓ h h' => Fin.ext (h.1.trans h'.1.symm),
    fun _ _ h => h.elim, fun _ _ h => h.elim, br_po_thread, fun a h => lt_irrefl _ h.2,
    fun a b c => @mr_po_trans a b c, fun _ => Set.toFinite (α := Fin 6) _, br_thread_po⟩
  obtain ⟨rfl, rfl, rfl⟩ := br_rf h
  exact ⟨(br_isWrite 4).2 rfl, (br_isRead 0).2 rfl, (br_byte 4 0).2 ⟨.inr rfl, rfl⟩,
    (br_byte 0 0).2 ⟨.inl rfl, rfl⟩⟩

/-- **`brX` is a candidate of `brP`** (`Cands`, at `lbL`). -/
theorem br_cands : Cands brP lbL brX := by
  refine ⟨by decide, by decide, brPos, fun _ => rfl, fun _ _ => Iff.rfl, ?_,
    fun w w' e ℓ h h' => Fin.ext (h.1.trans h'.1.symm), fun _ _ h => h.elim, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      br_noRegSt _ _ addr size r s sc h⟩⟩
  intro w e ℓ h
  obtain ⟨rfl, rfl, rfl⟩ := br_rf h
  exact ⟨(br_isWrite 4).2 rfl, (br_byte 4 0).2 ⟨.inr rfl, rfl⟩, (br_isRead 0).2 rfl,
    (br_byte 0 0).2 ⟨.inl rfl, rfl⟩, by decide, by decide⟩

/-- **The release store and the acquire load of `brX` synchronize** (`Cand.HsaSSO`): atomic, of the
same byte, at GPU scope in one GPU, the load reading the store. -/
theorem br_sso : brX.HsaSSO (4 : Fin 6) (0 : Fin 6) :=
  ⟨by unfold Label.IsWrite; decide, by unfold Label.Strong; decide,
    by unfold Label.Releasing; decide, by unfold Label.IsRead; decide,
    by unfold Label.Strong; decide, by unfold Label.Acquiring; decide,
    by unfold Label.SameBytes; decide, ⟨rfl, rfl⟩, 0, .inl ⟨rfl, rfl, rfl⟩⟩

/-- The arrive of `brX` and its wait are a barrier synchronization (`Cand.BarSW`): one barrier,
phase and CTA. -/
theorem br_barSW : brX.BarSW (1 : Fin 6) (3 : Fin 6) := by
  unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide

/-- A rank of `brX`'s events that HSA-happens-before increases: the store's thread first. -/
def brRank (i : Fin 6) : ℕ := [2, 3, 4, 0, 1, 2].getD i.val 0

/-- Program order of `brX` increases `brRank`. -/
theorem br_po_rank : ∀ a b : Fin 6, brX.po a b → brRank a < brRank b := by decide

/-- A step of HSA-happens-before of `brX` increases `brRank`: program order, or the
synchronization of the store with the load; `brX` has no fence, so no synchronization through the
barrier. -/
theorem br_step_rank {a b : Fin 6} (h : brX.HsaStep a b) : brRank a < brRank b := by
  rcases h with h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨_, h, -⟩⟩ | h
  · exact br_po_rank a b h
  · obtain ⟨rfl, rfl, -⟩ := br_rf h
    decide
  · exact h.elim
  · exact absurd h.1 (br_nofence a)

/-- HSA-happens-before of `brX` increases `brRank`. -/
theorem br_hb_rank {a b : Fin 6} (h : brX.HsaHB a b) : brRank a < brRank b := by
  induction h with
  | single h => exact br_step_rank h
  | tail _ h ih => exact ih.trans (br_step_rank h)

/-- **The HSA model allows `brX`**: `brRank` increases along happens-before (`br_hb_rank`), the
load reads from the store, which is not after it, no read reads from before a write (`br_rb`), and
there is one write. -/
theorem br_amd : brX.AMDConsistent := by
  refine ⟨br_wf, fun w w' hne hw hw' _ => ?_, fun _ _ h => h.elim,
    fun a h => lt_irrefl _ (br_hb_rank h), ⟨fun r w ℓ h hrf => ?_, fun _ _ _ _ h => br_rb h⟩,
    coOrder_of_empty fun _ _ h => h, ?_, ?_⟩
  · exact (hne (Fin.ext (((br_isWrite w).1 hw).trans ((br_isWrite w').1 hw').symm))).elim
  · obtain ⟨rfl, rfl, -⟩ := br_rf hrf
    exact absurd (br_hb_rank h) (by decide)
  · intro ℓ a hcyc
    have hst : ∀ x y, brX.HsaLocStep ℓ x y → brRank x < brRank y := by
      rintro x y ⟨-, -, h | h | h | ⟨-, h⟩⟩
      · exact br_hb_rank h
      · obtain ⟨rfl, rfl, -⟩ := br_rf h
        decide
      · exact h.elim
      · exact (br_rb h).elim
    have key : ∀ {x y}, Relation.TransGen (brX.HsaLocStep ℓ) x y → brRank x < brRank y := by
      intro x y h
      induction h with
      | single h => exact hst _ _ h
      | tail _ h ih => exact ih.trans (hst _ _ h)
    exact lt_irrefl _ (key hcyc)
  · intro _ _ _ _ _ _ _ _ _ ℓ h
    exact br_rb h

/-- **`brX`'s conflicting accesses are ordered by HSA-happens-before**: the one conflicting pair is
the store and the load, which synchronize (`br_sso`). -/
theorem br_race (a b : Fin 6) (ℓ : ℕ) (h : brX.Conflict a b ℓ) :
    brX.HsaHB a b ∨ brX.HsaHB b a := by
  obtain ⟨hne, ha, hb, -⟩ := h
  have key : ∀ a b : Fin 6, a ≠ b → (a.val = 0 ∨ a.val = 4) → (b.val = 0 ∨ b.val = 4) →
      (a = 4 ∧ b = 0) ∨ (a = 0 ∧ b = 4) := by decide
  rcases key a b hne ((br_byte a ℓ).1 ha).1 ((br_byte b ℓ).1 hb).1 with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · exact .inl (Relation.TransGen.single (.inr (.inl br_sso)))
  · exact .inr (Relation.TransGen.single (.inr (.inl br_sso)))

/-- **No interleaving numbers `brX`**: an interleaving puts each barrier wait after the arrives of
its phase (`PTX.Interleaving.Valid`), so the load, before the arrive, precedes the store, after
the wait, and reads no byte from it. -/
theorem br_no_interleaving :
    ¬ ∃ (tr : PTX.Interleaving) (e : brX.E ≃ Fin tr.n), IsInterleaving brX tr e := by
  rintro ⟨tr, e, hv, -, hl, hpo, -, -, hrf⟩
  have h01 : e (0 : Fin 6) < e (1 : Fin 6) :=
    ((hpo (0 : Fin 6) (1 : Fin 6)).1 ⟨by decide, by decide⟩).1
  have h34 : e (3 : Fin 6) < e (4 : Fin 6) :=
    ((hpo (3 : Fin 6) (4 : Fin 6)).1 ⟨by decide, by decide⟩).1
  have h40 : e (4 : Fin 6) < e (0 : Fin 6) := ((hrf (4 : Fin 6) (0 : Fin 6) 0).1 ⟨rfl, rfl, rfl⟩).1
  have h13 : e (1 : Fin 6) < e (3 : Fin 6) := hv.2.2 _ _ (barSW_map (Y := tr.toCand) e hl br_barSW)
  exact lt_asymm h40 (h01.trans (h13.trans h34))

/-- **No candidate of `brP` in which the load reads the store terminates** (for every candidate of
`brP` at `lbL` with a reads-from edge): the load is before the arrive, which the wait waits for
(`Cand.BarNeeds`), which is before the store, which the load reads from, a cycle of
`Cand.PreservedRfBar` (`Replay.not_reached_of_cycle`). Program order into an arrive and out of a
wait is kept (`Cand.Preserved`: a barrier operation is not a plain access), a reading of PTX's
(docs/TRUST.md T77), which the HSA model's happens-before does not have (`br_amd_control`). -/
theorem br_not_terminates (X : PTX.Cand) (h : Cands brP lbL X) {w r : X.E} {ℓ : ℕ}
    (hrf : X.rf w r ℓ) : ¬ Terminates X := by
  obtain ⟨-, -, pos, hlab, hpo, hrf', -⟩ := h
  obtain ⟨hw, -, hr, -⟩ := hrf' w r ℓ hrf
  have hl : ∀ i : Fin 6, X.lab (pos.symm (brPos i)) = brX.lab i := fun i => by
    rw [hlab, Equiv.apply_symm_apply]
  have key : ∀ x : X.E, ∃ i : Fin 6, x = pos.symm (brPos i) := fun x =>
    ⟨brPos.symm (pos x), by rw [Equiv.apply_symm_apply, Equiv.symm_apply_apply]⟩
  obtain ⟨i, rfl⟩ := key w
  obtain ⟨j, rfl⟩ := key r
  rw [hl] at hw hr
  obtain rfl : i = 4 := Fin.ext ((br_isWrite i).1 hw)
  obtain rfl : j = 0 := Fin.ext ((br_isRead j).1 hr)
  have po : ∀ i j : Fin 6, brX.po i j → X.po (pos.symm (brPos i)) (pos.symm (brPos j)) :=
    fun i j h => (hpo _ _).2 (by rw [Equiv.apply_symm_apply, Equiv.apply_symm_apply]; exact h)
  have np1 : ¬ (X.lab (pos.symm (brPos 1))).Plain := by
    rw [hl]; unfold Label.Plain; decide
  have np3 : ¬ (X.lab (pos.symm (brPos 3))).Plain := by
    rw [hl]; unfold Label.Plain; decide
  have sw : X.BarSW (pos.symm (brPos 1)) (pos.symm (brPos 3)) :=
    barSW_map (fun i => pos.symm (brPos i)) hl br_barSW
  have cyc : Relation.TransGen X.PreservedRfBar (pos.symm (brPos 0)) (pos.symm (brPos 0)) :=
    .tail (.tail (.tail (.single (.inl ⟨po 0 1 ⟨by decide, by decide⟩, .inr (.inl np1)⟩))
      (.inr (.inr (.inl (.inl sw))))) (.inl ⟨po 3 4 ⟨by decide, by decide⟩, .inl np3⟩))
      (.inr (.inl ⟨ℓ, hrf⟩))
  exact fun ht => Replay.not_reached_of_cycle cyc (ht _)

/-- **Open item 2's case, `amd_value` with a barrier and no fence** (one example, `brP` at `lbL`):
a run of `brP` whose candidate the HSA model allows (`br_amd`), whose conflicting accesses are
HSA-happens-before ordered (`br_race`: the load acquires from the release store), and in which
the load, program-ordered before an arrive whose wait is program-ordered before the store
(`Cand.BarSW`), reads the byte 0 from that later store. HSA-happens-before does not order the
load before the store, nor the arrive before the wait (the pinned LLVM text: barriers only
synchronize execution and do not affect the visibility of memory operations), so
HSA-happens-before and the barrier waits (`Cand.BarNeeds`) have a cycle through the load, and the
premise `hcyc` of `run_value_of_laws` fails at it; `amd_value` obtains `hcyc` from its premise
`hnb` (no barrier arrive), which fails here. No interleaving numbers the candidate
(`br_no_interleaving`), so `amd_value`'s conclusion fails. The candidate does not terminate
(`br_not_terminates`): `amd_value`'s premise `hT` excludes it too, so it does not show that
`amd_value` needs `hnb`. -/
theorem br_amd_control :
    ∃ (R : Run brP lbL) (sc : R.1.E → R.1.E → Prop) (ld arr wt st : R.1.E),
      (R.cand sc).AMDConsistent ∧
      (∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) ∧
      ((R.cand sc).lab arr).kind = .barArrive ∧ (R.cand sc).po ld arr ∧
      (R.cand sc).BarSW arr wt ∧ (R.cand sc).po wt st ∧ (R.cand sc).rf st ld 0 ∧
      ¬ (R.cand sc).HsaHB ld st ∧ ¬ (R.cand sc).HsaHB arr wt ∧
      Relation.TransGen (fun a b => (R.cand sc).HsaHB a b ∨ (R.cand sc).BarNeeds a b) ld ld ∧
      ¬ (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e) ∧
      ¬ Terminates (R.cand sc) := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands br_cands
  have hl : ∀ a : Fin 6, (R.cand sc).lab (i.e.symm a) = brX.lab a := fun a =>
    (i.lab _).symm.trans (congrArg brX.lab (i.e.apply_symm_apply a))
  have hpo : ∀ a b : Fin 6, (R.cand sc).po (i.e.symm a) (i.e.symm b) ↔ brX.po a b := by
    intro a b
    have := i.po (i.e.symm a) (i.e.symm b)
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.symm
  have hb : ∀ a b : Fin 6, (R.cand sc).HsaHB (i.e.symm a) (i.e.symm b) ↔ brX.HsaHB a b := by
    intro a b
    have := i.hsaHB (i.e.symm a) (i.e.symm b)
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.symm
  have hsw : (R.cand sc).BarSW (i.e.symm (1 : Fin 6)) (i.e.symm (3 : Fin 6)) := by
    have := i.barSW (i.e.symm (1 : Fin 6)) (i.e.symm (3 : Fin 6))
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.1 br_barSW
  have hrf : (R.cand sc).rf (i.e.symm (4 : Fin 6)) (i.e.symm (0 : Fin 6)) 0 := by
    have := i.rf (i.e.symm (4 : Fin 6)) (i.e.symm (0 : Fin 6)) 0
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply] at this
    exact this.1 ⟨rfl, rfl, rfl⟩
  have h13 : ¬ brX.HsaHB (1 : Fin 6) (3 : Fin 6) := fun h => absurd (br_hb_rank h) (by decide)
  refine ⟨R, sc, i.e.symm (0 : Fin 6), i.e.symm (1 : Fin 6), i.e.symm (3 : Fin 6),
    i.e.symm (4 : Fin 6), i.amdConsistent.1 br_amd, ?_, ?_,
    (hpo (0 : Fin 6) (1 : Fin 6)).2 ⟨by decide, by decide⟩, hsw,
    (hpo (3 : Fin 6) (4 : Fin 6)).2 ⟨by decide, by decide⟩, hrf,
    fun h => absurd (br_hb_rank ((hb (0 : Fin 6) (4 : Fin 6)).1 h)) (by decide),
    fun h => h13 ((hb (1 : Fin 6) (3 : Fin 6)).1 h),
    .tail (.tail (.tail (.single (.inl ((hb (0 : Fin 6) (1 : Fin 6)).2
      (.single (.inl ⟨by decide, by decide⟩))))) (.inr (.inl hsw)))
      (.inl ((hb (3 : Fin 6) (4 : Fin 6)).2 (.single (.inl ⟨by decide, by decide⟩)))))
      (.inl ((hb (4 : Fin 6) (0 : Fin 6)).2 (.single (.inr (.inl br_sso))))),
    fun ⟨tr, e, h⟩ => br_no_interleaving ⟨tr, _, IsInterleaving.iso i h⟩,
    br_not_terminates _ (cands_of_run (by decide) R sc) hrf⟩
  · intro a b ℓ h
    obtain ⟨hne, ha, hb', hw⟩ := h
    have ha' : (brX.lab (i.e a)).Byte ℓ := by rw [i.lab]; exact ha
    have hb'' : (brX.lab (i.e b)).Byte ℓ := by rw [i.lab]; exact hb'
    have hw' : (brX.lab (i.e a)).IsWrite ∨ (brX.lab (i.e b)).IsWrite := by
      rw [i.lab, i.lab]; exact hw
    rcases br_race (i.e a) (i.e b) ℓ ⟨i.e.injective.ne hne, ha', hb'', hw'⟩ with h | h
    · exact .inl ((i.hsaHB a b).1 h)
    · exact .inr ((i.hsaHB b a).1 h)
  · rw [hl]; decide

/-! ### A hold in the interleaving -/

/-- Audit 177 H1's program: `t0` arrives at the barrier 0 and then waits at it; `t1` runs two
`fence.acq_rel` at CTA scope and exits without arriving; two threads of one CTA, one byte. -/
def rvP : Litmus where
  threads := [[.arrive 0, .wait 0], [.fence .acqRel .cta, .fence .acqRel .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- `rvP`'s threads have two instructions each. -/
theorem rv_len : ∀ a < 2, (rvP.instrs a).length = 2 := by decide

/-- The positions of `rvP` (`pos22`). -/
abbrev rvPos : Fin 6 ≃ InstrPos rvP := pos22 rvP rfl rv_len

/-- The interleaving of `rvP` that runs `t0` first, with no dependency: `0` the arrive, `1` the
wait, `2` `t0`'s exit, `3` and `4` the fences, `5` `t1`'s exit. -/
abbrev rvT : PTX.Interleaving :=
  ⟨6, fun i => posLabel rvP (rvPos i), fun _ _ => False, fun _ _ => False⟩

/-- No instruction of `rvP` is a store of a register's bytes. -/
theorem rv_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (rvP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, rvP] at h

/-- No event of `rvT` is a memory operation. -/
theorem rv_noMem : ∀ a : Fin 6, ¬ (rvT.toCand.lab a).IsMem := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- No event of `rvT` is a `fence.sc`. -/
theorem rv_noFenceSC : ∀ a : Fin 6, ¬ (rvT.toCand.lab a).IsFenceSC := by
  unfold PTX.Label.IsFenceSC; decide

/-- Program order of `rvT` is by position within a thread. -/
theorem rv_po : ∀ a b : Fin 6,
    rvT.toCand.po a b ↔ a.val / 3 = b.val / 3 ∧ a.val % 3 < b.val % 3 := by
  decide

/-- **`rvT`'s candidate is a candidate of `rvP`** (`Cands`, at `lbL`). -/
theorem rv_cands : Cands rvP lbL rvT.toCand :=
  ⟨by decide, by decide, rvPos, fun _ => rfl, rv_po, tr_rf rvT, tr_u rvT, fun _ _ h => h.2,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      rv_noRegSt _ _ addr size r s sc h⟩⟩

/-- `rvT` is valid: it has no dependency, and its barrier synchronization, the arrive with the
wait, goes forwards. -/
theorem rv_valid : rvT.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide⟩

/-- `rvT`'s candidate has no data race: it has no memory operation. -/
theorem rv_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ rvT.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨-, ha, -⟩, -⟩
  exact rv_noMem a ha.1

/-- `t1`'s exit holds `t0`'s wait in `rvT`'s candidate (`Cand.BarHold`): `t1` has no arrive. -/
theorem rv_hold51 : rvT.toCand.BarHold (5 : Fin 6) (1 : Fin 6) := by
  unfold PTX.Cand.BarHold PTX.Cand.Unarrived PTX.Label.SameCta PTX.Label.SameCluster; decide

/-- The barrier waits of `rvT`'s candidate: the arrive and `t1`'s events before the wait. -/
theorem rv_barNeeds : ∀ a b : Fin 6, rvT.toCand.BarNeeds a b → b = 1 ∧ (a = 0 ∨ 3 ≤ a.val) := by
  have hsw : ∀ a b : Fin 6, rvT.toCand.BarSW a b → a = 0 ∧ b = 1 := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have hw : ∀ b : Fin 6, (rvT.lab b).kind = .barWait → b = 1 := by decide
  have hx : ∀ x : Fin 6, (¬ ∃ a : Fin 6, (rvT.lab a).kind = .barArrive ∧
      (rvT.lab a).tid = (rvT.lab x).tid ∧ (rvT.lab a).bar = (rvT.lab 1).bar ∧
      (rvT.lab a).phase = (rvT.lab 1).phase) → 3 ≤ x.val := by decide
  have hex : ∀ a x : Fin 6, (rvT.lab a).kind = .exit → (rvT.lab a).tid = (rvT.lab x).tid →
      3 ≤ x.val → 3 ≤ a.val := by decide
  have h5 : ∀ x : Fin 6, 3 ≤ x.val → (rvT.lab 5).tid = (rvT.lab x).tid ∧
      (rvT.lab 5).kind = .exit := by decide
  rintro a b (h | ⟨hk, x, -, hu, h⟩)
  · obtain ⟨rfl, rfl⟩ := hsw a b h
    exact ⟨rfl, .inl rfl⟩
  · obtain rfl := hw b hk
    have h3 := hx x hu
    rcases h with ⟨h1, h2⟩ | ⟨-, hy⟩
    · exact ⟨rfl, .inr (hex a x h1 h2 h3)⟩
    · exact (hy (5 : Fin 6) (h5 x h3).1 (h5 x h3).2).elim

/-- A time of `rvT`'s events along which program order and the barrier waits go forwards:
`t1` before `t0`'s wait. -/
def rvTime (i : Fin 6) : ℕ := [0, 4, 5, 1, 2, 3].getD i.val 0

/-- A candidate isomorphic to `rvT`'s terminates (`terminates_of_time_bar` at `rvTime`). -/
theorem rv_terminates {X : PTX.Cand} (i : X.Iso rvT.toCand) : Terminates X := by
  have hpo : ∀ a b : Fin 6, a.val / 3 = b.val / 3 ∧ a.val % 3 < b.val % 3 →
      rvTime a < rvTime b := by
    decide
  have hbn : ∀ a b : Fin 6, b = 1 ∧ (a = 0 ∨ 3 ≤ a.val) → rvTime a < rvTime b := by decide
  exact terminates_of_time_bar i rvTime (fun a b h => hpo a b ((rv_po a b).1 h))
    (fun a _ _ h => absurd (Or.inr h.2.1) (rv_noMem a)) (fun a b h => hbn a b (rv_barNeeds a b h))
    (fun _ _ h => h) (fun _ _ h => h)

/-- **The interleaving orders a hold** (one example, `rvP` at `lbL`, every option):
a run of `rvP` whose candidate PTX95 allows (`tsc_ptx95`) and terminates (`rv_terminates`), in
which `t1`'s exit `x` holds `t0`'s wait `w` (`Cand.BarHold`). The interleaving that
`ptx95_value_of_terminates` gives (every premise discharged: no `fence.sc`, no memory operation,
so no conflict) puts `x` before `w` (`IsInterleaving.hold_lt`). The interleaving `rvT` with the
isomorphism of `run_of_cands` meets every other condition of `IsInterleaving` (`Interleaving.Valid`,
labels, program order, dependencies and reads-from), puts `w` before `x`, and is not an
`IsInterleaving`: those conditions alone do not order the hold. -/
theorem rv_hold (o : PTXOptions) :
    ∃ (R : Run rvP lbL) (sc : R.1.E → R.1.E → Prop) (x w : R.1.E),
      (R.cand sc).Allowed o ∧ Terminates (R.cand sc) ∧ ((R.cand sc).lab x).kind = .exit ∧
      ((R.cand sc).lab w).kind = .barWait ∧ (R.cand sc).BarHold x w ∧
      (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e ∧ e x < e w) ∧
      ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), tr.Valid ∧
        (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
        (∀ a b, (R.cand sc).po a b ↔ tr.toCand.po (e a) (e b)) ∧
        (∀ a b, (R.cand sc).dep a b ↔ tr.dep (e a) (e b)) ∧
        (∀ a b, (R.cand sc).sdep a b ↔ tr.sdep (e a) (e b)) ∧
        (∀ w r ℓ, (R.cand sc).rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ) ∧
        e w < e x ∧ ¬ IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands rv_cands
  have h1 : i.e (i.e.symm (1 : Fin 6)) = (1 : Fin 6) := i.e.apply_symm_apply _
  have h5 : i.e (i.e.symm (5 : Fin 6)) = (5 : Fin 6) := i.e.apply_symm_apply _
  have hA := (i.allowed o).1 (PTX.tsc_ptx95 o rv_valid (rv_raceFree _ _))
  have hT : Terminates (R.cand sc) := rv_terminates i
  have hl : ∀ a : Fin 6, (R.cand sc).lab (i.e.symm a) = rvT.toCand.lab a := fun a =>
    (i.lab _).symm.trans (congrArg rvT.toCand.lab (i.e.apply_symm_apply a))
  have hh : (R.cand sc).BarHold (i.e.symm (5 : Fin 6)) (i.e.symm (1 : Fin 6)) := by
    refine barHold_of_equiv (X := R.cand sc) (Y := rvT.toCand) i.e i.lab ?_
    rw [i.e.apply_symm_apply, i.e.apply_symm_apply]
    exact rv_hold51
  obtain ⟨tr, e, h, hv⟩ := ptx95_value_of_terminates R sc hA hT (noFenceSC_iso i rv_noFenceSC)
    fun a _ _ hc => absurd (show (rvT.toCand.lab (i.e a)).IsMem by rw [i.lab]; exact hc.2.1.1)
      (rv_noMem _)
  refine ⟨R, sc, i.e.symm (5 : Fin 6), i.e.symm (1 : Fin 6), hA, hT, ?_, ?_, hh,
    ⟨tr, e, h, hv, h.hold_lt hh⟩, rvT, i.e, rv_valid, i.lab, fun a b => (i.po a b).symm,
    fun a b => (i.dep a b).symm, fun a b => (i.sdep a b).symm, fun w r ℓ => (i.rf w r ℓ).symm,
    lt_of_eq_of_lt h1 (lt_of_lt_of_eq (by decide) h5.symm),
    fun h' => absurd (lt_of_eq_of_lt h5.symm (lt_of_lt_of_eq (h'.hold_lt hh) h1)) (by decide)⟩
  · rw [hl]; decide
  · rw [hl]; decide

/-! ### A terminating candidate with no hold-respecting interleaving (B305) -/

/-- The positions of a program of two threads of `m` and `k` instructions (for every such program,
`m` and `k`), numbered `j` for `t0`'s position `j` (`m` its exit) and `m + 1 + j` for `t1`'s
position `j` (`m + 1 + k` its exit). -/
def pos2 (P : Litmus) (hl : P.threads.length = 2) {m k : ℕ} (h0 : (P.instrs 0).length = m)
    (h1 : (P.instrs 1).length = k) : Fin (m + 1 + (k + 1)) ≃ InstrPos P where
  toFun i := ⟨(if i.val ≤ m then 0 else 1, if i.val ≤ m then i.val else i.val - (m + 1)), by
    have := i.2
    dsimp only
    split_ifs with h
    · rw [hl, h0]; exact ⟨by omega, h⟩
    · rw [hl, h1]; exact ⟨by omega, by omega⟩⟩
  invFun p := ⟨if p.1.1 = 0 then p.1.2 else m + 1 + p.1.2, by
    obtain ⟨⟨a, j⟩, ha, hj⟩ := p
    have ha' : a < 2 := hl ▸ ha
    have hj' : j ≤ (P.instrs a).length := hj
    dsimp only
    split_ifs with h
    · subst h; rw [h0] at hj'; omega
    · obtain rfl : a = 1 := by omega
      rw [h1] at hj'; omega⟩
  left_inv i := by
    apply Fin.ext
    by_cases h : i.val ≤ m
    · simp [h]
    · simp [h]
      omega
  right_inv p := by
    obtain ⟨⟨a, j⟩, ha, hj⟩ := p
    have ha' : a < 2 := hl ▸ ha
    have hj' : j ≤ (P.instrs a).length := hj
    rcases (by omega : a = 0 ∨ a = 1) with rfl | rfl
    · rw [h0] at hj'
      apply Subtype.ext
      simp [hj']
    · rw [h1] at hj'
      apply Subtype.ext
      simp
      omega

/-- Audit 178 H1's program: `t0` arrives at the barrier 0, waits at it, loads the byte 0 into the
register 0 (relaxed, GPU scope) and runs a `fence.sc` at GPU scope (`F`); `t1` runs a `fence.sc`
at GPU scope (`G`) and stores `1` to the byte 0 (relaxed, GPU scope); two threads of one CTA, one
byte, starting at 0. -/
def fscP : Litmus where
  threads := [[.arrive 0, .wait 0, .ld 0 0 1 .relaxed .gpu, .fence .sc .gpu],
    [.fence .sc .gpu, .st 0 1 (.imm [1]) .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- The positions of `fscP` (`pos2`). -/
abbrev fscPos : Fin 8 ≃ InstrPos fscP := pos2 fscP rfl (m := 4) (k := 2) rfl rfl

/-- The interleaving of `fscP` that runs `t0` first, with no dependency: `0` the arrive, `1` the
wait, `2` the load, `3` `F`, `4` `t0`'s exit, `5` `G`, `6` the store, `7` `t1`'s exit. The load
reads no write (the store comes after it), so the initial `0`, and `F` precedes `G` in its
Fence-SC order. -/
abbrev fscT : PTX.Interleaving :=
  ⟨8, fun i => posLabel fscP (fscPos i), fun _ _ => False, fun _ _ => False⟩

/-- No instruction of `fscP` is a store of a register's bytes. -/
theorem fsc_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (fscP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | _ | _ | i <;> simp [Litmus.instrs, fscP] at h

/-- Program order of `fscT` is by position within a thread. -/
theorem fsc_po : ∀ a b : Fin 8, fscT.toCand.po a b ↔
    (fscPos a).1.1 = (fscPos b).1.1 ∧ (fscPos a).1.2 < (fscPos b).1.2 := by
  decide

/-- **`fscT`'s candidate is a candidate of `fscP`** (`Cands`, at `lbL`). -/
theorem fsc_cands : Cands fscP lbL fscT.toCand :=
  ⟨by decide, by decide, fscPos, fun _ => rfl, fsc_po, tr_rf fscT, tr_u fscT, fun _ _ h => h.2,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      fsc_noRegSt _ _ addr size r s sc h⟩⟩

/-- `fscT` is valid: it has no dependency, and its barrier synchronization, the arrive with the
wait, goes forwards. -/
theorem fsc_valid : fscT.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide⟩

/-- The memory operations of `fscT`: the load `2` and the store `6`. -/
theorem fsc_mem : ∀ a : Fin 8, (fscT.toCand.lab a).IsMem ↔ a = 2 ∨ a = 6 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- Every write of `fscT` comes after every read. -/
theorem fsc_wr : ∀ a b : Fin 8, (fscT.toCand.lab a).IsWrite → (fscT.toCand.lab b).IsRead →
    b < a := by
  unfold Label.IsWrite Label.IsRead; decide

/-- `fscT`'s candidate has no reads-from: no write precedes the read. -/
theorem fsc_rf (w r : Fin 8) (ℓ : ℕ) : ¬ fscT.toCand.rf w r ℓ :=
  fun h => lt_asymm h.1 (fsc_wr w r h.2.1 h.2.2.2.1)

/-- The conflicts of `fscT`'s candidate: the load and the store. -/
theorem fsc_conflict {a b : Fin 8} {ℓ : ℕ} (h : fscT.toCand.Conflict a b ℓ) :
    (a = 2 ∧ b = 6) ∨ (a = 6 ∧ b = 2) := by
  obtain ⟨hne, ha, hb, -⟩ := h
  rcases (fsc_mem a).1 ha.1 with rfl | rfl <;> rcases (fsc_mem b).1 hb.1 with rfl | rfl
  · exact absurd rfl hne
  · exact .inl ⟨rfl, rfl⟩
  · exact .inr ⟨rfl, rfl⟩
  · exact absurd rfl hne

/-- The load precedes the store in base causality in `fscT`'s candidate, under every fence proxy
reading: program order to `F`, `F` synchronizes with `G` (Fence-SC order), program order to the
store. -/
theorem fsc_base (fp : FenceProxy) : fscT.toCand.Base fp (2 : Fin 8) (6 : Fin 8) := by
  have h3 : (fscT.toCand.lab 3).IsFenceSC := by unfold PTX.Label.IsFenceSC; decide
  have h5 : (fscT.toCand.lab 5).IsFenceSC := by unfold PTX.Label.IsFenceSC; decide
  have h23 : fscT.toCand.po 2 3 := by decide
  have h56 : fscT.toCand.po 5 6 := by decide
  exact .tail (.tail (.single (.inl h23)) (.inr (.inl ⟨h3, h5, by decide, h3, h5⟩))) (.inl h56)

/-- The load precedes the store in causality order in `fscT`'s candidate, under every fence proxy
reading and causality shape (`fsc_base`; one view, the generic proxy). -/
theorem fsc_cause (fp : FenceProxy) (cs : CausalityShape) {ℓ : ℕ}
    (h2 : (fscT.toCand.lab 2).Byte ℓ) (h6 : (fscT.toCand.lab 6).Byte ℓ) :
    fscT.toCand.Cause fp cs (2 : Fin 8) (6 : Fin 8) :=
  .inl ⟨fsc_base fp, ⟨ℓ, h2, h6⟩, .inl ⟨rfl,
    .inl ⟨PTX.Label.actsIn_generic _ fp h2.1 (.inl rfl),
      PTX.Label.actsIn_generic _ fp h6.1 (.inl rfl)⟩⟩⟩

/-- `fscT`'s candidate has no data race, under every fence proxy reading and causality shape
(`fsc_conflict`, `fsc_cause`). -/
theorem fsc_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ fscT.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, hc, h₁, h₂, -⟩
  rcases fsc_conflict hc with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · exact h₁ (fsc_cause fp cs hc.2.1 hc.2.2.1)
  · exact h₂ (fsc_cause fp cs hc.2.2.1 hc.2.1)

/-- `t1`'s exit holds `t0`'s wait in `fscT`'s candidate (`Cand.BarHold`): `t1` has no arrive. -/
theorem fsc_hold71 : fscT.toCand.BarHold (7 : Fin 8) (1 : Fin 8) := by
  unfold PTX.Cand.BarHold PTX.Cand.Unarrived PTX.Label.SameCta PTX.Label.SameCluster; decide

/-- The barrier waits of `fscT`'s candidate: the arrive and `t1`'s events before the wait. -/
theorem fsc_barNeeds : ∀ a b : Fin 8, fscT.toCand.BarNeeds a b → b = 1 ∧ (a = 0 ∨ 5 ≤ a.val) := by
  have hsw : ∀ a b : Fin 8, fscT.toCand.BarSW a b → a = 0 ∧ b = 1 := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have hw : ∀ b : Fin 8, (fscT.lab b).kind = .barWait → b = 1 := by decide
  have hx : ∀ x : Fin 8, (¬ ∃ a : Fin 8, (fscT.lab a).kind = .barArrive ∧
      (fscT.lab a).tid = (fscT.lab x).tid ∧ (fscT.lab a).bar = (fscT.lab 1).bar ∧
      (fscT.lab a).phase = (fscT.lab 1).phase) → 5 ≤ x.val := by decide
  have hex : ∀ a x : Fin 8, (fscT.lab a).kind = .exit → (fscT.lab a).tid = (fscT.lab x).tid →
      5 ≤ x.val → 5 ≤ a.val := by decide
  have h7 : ∀ x : Fin 8, 5 ≤ x.val → (fscT.lab 7).tid = (fscT.lab x).tid ∧
      (fscT.lab 7).kind = .exit := by decide
  rintro a b (h | ⟨hk, x, -, hu, h⟩)
  · obtain ⟨rfl, rfl⟩ := hsw a b h
    exact ⟨rfl, .inl rfl⟩
  · obtain rfl := hw b hk
    have h5 := hx x hu
    rcases h with ⟨h1, h2⟩ | ⟨-, hy⟩
    · exact ⟨rfl, .inr (hex a x h1 h2 h5)⟩
    · exact (hy (7 : Fin 8) (h7 x h5).1 (h7 x h5).2).elim

/-- A time of `fscT`'s events along which program order and the barrier waits go forwards:
`t1` first. -/
def fscTime (i : Fin 8) : ℕ := [3, 4, 5, 6, 7, 0, 1, 2].getD i.val 0

/-- A candidate isomorphic to `fscT`'s terminates (`terminates_of_time_bar` at `fscTime`). -/
theorem fsc_terminates {X : PTX.Cand} (i : X.Iso fscT.toCand) : Terminates X := by
  have hpo : ∀ a b : Fin 8, fscT.toCand.po a b → fscTime a < fscTime b := by decide
  have hbn : ∀ a b : Fin 8, b = 1 ∧ (a = 0 ∨ 5 ≤ a.val) → fscTime a < fscTime b := by decide
  exact terminates_of_time_bar i fscTime hpo (fun w r ℓ h => (fsc_rf w r ℓ h).elim)
    (fun a b h => hbn a b (fsc_barNeeds a b h)) (fun _ _ h => h) (fun _ _ h => h)

/-- **No interleaving numbers `fscT`'s candidate** (`IsInterleaving`): it orders `t1`'s exit
before the wait (`IsInterleaving.hold_lt`, `fsc_hold71`), so the store before the load, which then
reads from the store (`PTX.Interleaving.exists_lastWrite`), while the candidate's load reads from
no write (`fsc_rf`). -/
theorem fsc_no_interleaving : ¬ ∃ (tr : PTX.Interleaving) (e : fscT.toCand.E ≃ Fin tr.n),
    IsInterleaving fscT.toCand tr e := by
  rintro ⟨tr, e, h⟩
  have h71 := h.hold_lt fsc_hold71
  have h12 : e 1 < e 2 := ((h.2.2.2.1 1 2).1 (by decide)).1
  have h67 : e 6 < e 7 := ((h.2.2.2.1 6 7).1 (by decide)).1
  have hl := h.2.2.1
  have h6 : (fscT.toCand.lab 6).IsWrite ∧ (fscT.toCand.lab 6).Byte 0 := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  have h2 : (fscT.toCand.lab 2).IsRead ∧ (fscT.toCand.lab 2).Byte 0 := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  rw [← hl] at h6 h2
  obtain ⟨w, hw⟩ := tr.exists_lastWrite (h67.trans (h71.trans h12)) h6.1 h6.2 h2.1 h2.2
  exact fsc_rf _ _ _ ((h.2.2.2.2.2.2 (e.symm w) 2 0).2 (by rwa [e.apply_symm_apply]))

/-- **Allowed and terminating do not give `ptx95_value`'s `hsc`** (B305; one
example, `fscP` at `lbL`, every option): a run of `fscP` whose candidate PTX95 allows
(`tsc_ptx95`), that terminates (`fsc_terminates`) and whose conflicting accesses are ordered in
base causality (the load before the store, `fsc_base`), in which the load reads the initial `0`
and `F` precedes `G` in the Fence-SC order. It has a cycle of `Cand.PreservedRfBar` and the
Fence-SC order (`hsc` fails: else `ptx95_value` would number it), the weaker witness of
`ptx95_value_weak` (`IsWeakInterleaving`, holds not ordered), and no `IsInterleaving`
(`fsc_no_interleaving`): one that orders the hold of `t0`'s wait by `t1`'s exit puts the store
before the load. -/
theorem fsc_control (o : PTXOptions) : ∃ (R : Run fscP lbL) (sc : R.1.E → R.1.E → Prop),
    (R.cand sc).Allowed o ∧ Terminates (R.cand sc) ∧
    (∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) ∧
    (∃ a, Relation.TransGen
      (fun a b => (R.cand sc).PreservedRfBar a b ∨ (R.cand sc).sc a b) a a) ∧
    (∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsWeakInterleaving (R.cand sc) tr e ∧
      RunValues R tr e) ∧
    ¬ ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands fsc_cands
  have hA := (i.allowed o).1 (PTX.tsc_ptx95 o fsc_valid (fsc_raceFree _ _))
  have hT : Terminates (R.cand sc) := fsc_terminates i
  have hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a := by
    rintro a b ℓ ⟨hne, ha, hb, hw⟩
    have hc : fscT.toCand.Conflict (i.e a) (i.e b) ℓ :=
      ⟨i.e.injective.ne hne, by rw [i.lab]; exact ha, by rw [i.lab]; exact hb,
        by rw [i.lab, i.lab]; exact hw⟩
    rcases fsc_conflict hc with ⟨h2, h6⟩ | ⟨h6, h2⟩
    · exact .inl ((i.base _ a b).1 (by rw [h2, h6]; exact fsc_base _))
    · exact .inr ((i.base _ b a).1 (by rw [h2, h6]; exact fsc_base _))
  have hno : ¬ ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n),
      IsInterleaving (R.cand sc) tr e :=
    fun ⟨tr, e, h⟩ => fsc_no_interleaving ⟨tr, _, IsInterleaving.iso i h⟩
  refine ⟨R, sc, hA, hT, hrace, ?_, ptx95_value_weak R sc hA hT hrace, hno⟩
  by_contra hn
  obtain ⟨tr, e, h, -⟩ := ptx95_value R sc hA (fun a ha => hn ⟨a, ha⟩) hrace
  exact hno ⟨tr, e, h⟩

/-! ### Block programs without `fence.sc` -/

/-- The stage `r` of `stagedP n k`'s thread `l`: `l` loads the byte `r * n + l` into the register
0 and stores it to the staging byte `k * n + l`; the block synchronizes (`bar.sync 0`: an arrive
and a wait); `l` loads the staging byte `k * n + (n - 1 - l)`, another thread's, into the register
1; the block synchronizes again. Weak accesses at CTA scope. -/
def stage (n k l r : ℕ) : List Instr :=
  [.ld 0 (r * n + l) 1 .weak .cta, .st (k * n + l) 1 (.reg 0) .weak .cta, .arrive 0, .wait 0,
    .ld 1 (k * n + (n - 1 - l)) 1 .weak .cta, .arrive 0, .wait 0]

/-- The thread `l` of `stagedP n k`: its `k` stages (`stage`), then a store of the register 1 to
the output byte `k * n + n + l`. -/
def stagedT (n k l : ℕ) : List Instr :=
  (List.range k).flatMap (stage n k l) ++ [.st (k * n + n + l) 1 (.reg 1) .weak .cta]

/-- **The staged block program** of `n` threads and `k` stages, the shape of a staged matrix
product without its arithmetic (the fragment has none): `n` threads of one CTA (`stagedT`), the
input bytes `[0, k * n)`, the staging bytes `[k * n, k * n + n)` and the output bytes
`[k * n + n, k * n + 2 * n)`, all `0` at the start. -/
def stagedP (n k : ℕ) : Litmus :=
  { threads := (List.range n).map (stagedT n k), pos := fun t => (0, 0, 0, t), init := fun _ => 0,
    bytes := k * n + 2 * n }

/-- The two-round shared copy of `n` threads: `stagedP` with one stage (a copy to the staging
bytes, a barrier, a read of another thread's staging byte, a barrier, a store to the output). -/
abbrev copyP (n : ℕ) : Litmus := stagedP n 1

/-- **No instruction of `stagedP n k` is a `fence.sc`** (for every `n` and `k`). -/
theorem staged_noFenceSC (n k : ℕ) : (stagedP n k).NoFenceSC := by
  intro t ht i hi
  obtain ⟨l, -, rfl⟩ := List.mem_map.1 ht
  simp only [stagedT, List.mem_append, List.mem_flatMap, List.mem_singleton] at hi
  rcases hi with ⟨r, -, hi⟩ | rfl
  · simp only [stage, List.mem_cons, List.not_mem_nil, or_false] at hi
    rcases hi with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl
  · rfl

/-- The stages of `stagedT` close every barrier they open (`pairedFrom`; for every `n`, `k`, `l`,
list of stages and instructions after them). -/
theorem paired_stages (n k l : ℕ) (rs : List ℕ) (is : List Instr) :
    pairedFrom (rs.flatMap (stage n k l) ++ is) [] = pairedFrom is [] := by
  induction rs with
  | nil => rfl
  | cons r rs ih => rw [List.flatMap_cons, List.append_assoc, ← ih]; rfl

/-- **`stagedP n k`'s barrier operations are matched pairs** (`Litmus.Paired`; for every `n` and
`k`). -/
theorem staged_paired (n k : ℕ) : (stagedP n k).Paired := by
  intro t ht
  obtain ⟨l, -, rfl⟩ := List.mem_map.1 ht
  exact (paired_stages n k l _ _).trans rfl

/-- **PTX95's value theorem at the staged block programs** (for every `n`, `k`,
launch, run, Fence-SC order and option): `ptx95_value_of_noFenceSC` with `staged_noFenceSC`, so
`hsc` holds; `hT` (termination) and `hrace` (conflicts ordered in base causality) remain. -/
theorem staged_value (n k : ℕ) {L : Launch} (R : Run (stagedP n k) L)
    (sc : R.1.E → R.1.E → Prop) {o : PTXOptions} (hA : (R.cand sc).Allowed o)
    (hT : Terminates (R.cand sc))
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) :
    ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  ptx95_value_of_noFenceSC R sc (staged_noFenceSC n k) hA hT hrace

/-- Two sizes: the two-round shared copy of 2 threads and the staged program of 4 threads and 2
stages are in the supported domain (`Litmus.Supported`) and have no `fence.sc`
(`staged_noFenceSC`); their bounds by evaluation, `Paired` by `staged_paired`. -/
theorem staged_sizes : (copyP 2).Supported ∧ (copyP 2).NoFenceSC ∧ (stagedP 4 2).Supported ∧
    (stagedP 4 2).NoFenceSC :=
  ⟨⟨by decide, staged_paired 2 1⟩, staged_noFenceSC 2 1, ⟨by decide, staged_paired 4 2⟩,
    staged_noFenceSC 4 2⟩

/-! ### The HSA model's value theorem with barriers (B299(b)) -/

/-- **The HSA model's value theorem at the staged block programs, with its ordering premise
left** (for every `n`, `k`, launch, run and Fence-SC order): `amd_value_bar`,
which has no program premise, at the two-round shared copy and the staged block program, with
the premises `hX` (the HSA model allows the candidate), `hT` (termination) and `hrace` (conflicts
ordered by HSA-happens-before). `hrace` cannot hold when `n ≥ 2` and `k ≥ 1`: the
accesses are weak and there is no fence, so HSA-happens-before is program order, and the thread 0's
staging store and the thread `n - 1`'s load of that byte are unordered at every candidate
(GPUCoreTest/FragAMD.lean's `staged_unordered` and `staged_no_hrace`). So this theorem gives a
value only for one thread or no stage; GPUCoreTest/FragAMD.lean's `fstaged_amd_value` is the
theorem at the fenced form `fstagedP n k`, where `hrace` is proved. -/
theorem staged_amd_value (n k : ℕ) {L : Launch} (R : Run (stagedP n k) L)
    (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) (hT : Terminates (R.cand sc))
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  amd_value_bar R sc hX hT hrace

/-- A one-thread program that stores `5` to the byte 0, arrives at the barrier 0 and waits at it,
and then loads the byte 0 into the register 0, both accesses weak at CTA scope; one byte. -/
def blP : Litmus where
  threads := [[.st 0 1 (.imm [5]) .weak .cta, .arrive 0, .wait 0, .ld 0 0 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- No instruction of `blP` is a store whose source is a register. -/
theorem bl_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (blP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | a <;> rcases i with _ | _ | _ | _ | i <;> simp [Litmus.instrs, blP] at h

/-- The sequential interleaving of `blP`: its store, arrive, wait, load and exit in program order,
with no dependency. -/
abbrev blT : PTX.Interleaving :=
  ⟨5, fun i => posLabel blP (onePos blP rfl i), fun _ _ => False, fun _ _ => False⟩

/-- **The sequential candidate of `blP` is a candidate of `blP`** (`Cands`, at `oneL`): the load
reads the byte 0 from the store. -/
theorem bl_cands : Cands blP oneL blT.toCand := by
  have hst : ∀ a b : Fin 5, (blT.lab a).SameThread (blT.lab b) := by decide
  refine ⟨by decide, by decide, onePos blP rfl, fun _ => rfl,
    fun a b => ⟨fun h => ⟨rfl, h.1⟩, fun h => ⟨h.2, hst a b⟩⟩, tr_rf blT, tr_u blT,
    fun _ _ h => h.2, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      bl_noRegSt _ _ addr size r s sc h⟩⟩

/-- `blT` is valid: it has no dependency, and the arrive comes before the wait. -/
theorem bl_valid : blT.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide⟩

/-- The barrier wait of `blT`'s candidate waits only for the arrive before it: its one thread
arrives, so nothing holds it (`Cand.BarHold`). -/
theorem bl_barNeeds : ∀ a b : Fin 5, blT.toCand.BarNeeds a b → a < b := by
  have hsw : ∀ a b : Fin 5, blT.toCand.BarSW a b → a < b := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have hu : ∀ x b : Fin 5, (blT.lab b).kind = .barWait → ∃ a : Fin 5,
      (blT.lab a).kind = .barArrive ∧ (blT.lab a).tid = (blT.lab x).tid ∧
        (blT.lab a).bar = (blT.lab b).bar ∧ (blT.lab a).phase = (blT.lab b).phase := by
    decide
  rintro a b (h | ⟨hk, x, -, hx, -⟩)
  exacts [hsw a b h, (hx (hu x b hk)).elim]

/-- A candidate isomorphic to `blT`'s terminates (`terminates_of_time_bar` at the position). -/
theorem bl_terminates {X : PTX.Cand} (i : X.Iso blT.toCand) : Terminates X :=
  terminates_of_time_bar i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) bl_barNeeds
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`amd_value_bar` at two barrier programs of different sizes** (two examples, every premise
discharged): `rvP` at `lbL`, two threads, `t0` arriving and waiting and `t1` exiting without
arriving, so that its exit holds the wait, with no memory operation; and `blP` at `oneL`, one
thread that stores, arrives, waits and loads. Each candidate is that of a valid interleaving with
no dependency, so SC-consistent and allowed by the HSA model (`SCConsistent.amdConsistent`); it
terminates (`rv_terminates`, `bl_terminates`); `rvP` has no conflicting pair, and program order
orders `blP`'s (`seq_ordered`). `amd_value` applies to neither: each has a barrier arrive. -/
theorem bar_amd_values :
    (∃ (R : Run rvP lbL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e) ∧
    ∃ (R : Run blP oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands rv_cands
  obtain ⟨R', sc', ⟨i'⟩⟩ := run_of_cands bl_cands
  have hX := ((PTX.Interleaving.scConsistent_iff rv_valid).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent
  have hX' := ((PTX.Interleaving.scConsistent_iff bl_valid).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent
  refine ⟨⟨R, sc, amd_value_bar R sc (i.amdConsistent.1 hX) (rv_terminates i) fun a _ _ hc => ?_⟩,
    R', sc', amd_value_bar R' sc' (i'.amdConsistent.1 hX') (bl_terminates i') fun _ _ _ hc =>
      (seq_ordered (by decide) i' hc.1).imp (fun h => .single (Or.inl h))
        fun h => .single (Or.inl h)⟩
  exact absurd (show (rvT.toCand.lab (i.e a)).IsMem by rw [i.lab]; exact hc.2.1.1) (rv_noMem _)

/-! ### PTX95's value theorem when each conflicting pair has a weak access (R177-M2) -/

/-- **`ptx95_value_of_weak` at a run isomorphic to an interleaving's with weak accesses** (for every
run whose candidate is isomorphic to a valid interleaving's with no data race under any fence proxy
reading and causality shape, no `fence.sc`, no strong memory operation, and every two writes that
share no byte joined through a write between them in trace order that overlaps the first
(`hch`), and which terminates; every option `o`): PTX95 allows the interleaving's candidate
(`tsc_ptx95`), the run's has no data race either, each conflicting pair has a weak access, and
each coherence edge (trace order on writes) is a chain of coherence edges between overlapping
writes (`ptx95_value_of_weak`'s `hco`), by induction on the distance in trace order. `hch` holds
when there is at most one write (`chain_of_one`), and at GPUCoreTest/FragCo.lean's runs, whose
coherence is not empty. -/
theorem iso_ptx95_weak {P : Litmus} {L : Launch} {tr : PTX.Interleaving} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) (i : (R.cand sc).Iso tr.toCand) (o : PTXOptions)
    (hval : tr.Valid) (hrf : ∀ fp cs, ¬ tr.toCand.DataRace fp cs) (hT : Terminates (R.cand sc))
    (hnf : ∀ a, ¬ (tr.lab a).IsFenceSC) (hw : ∀ a, (tr.lab a).IsMem → ¬ (tr.lab a).Strong)
    (hch : ∀ w w', w < w' → (tr.lab w).IsWrite → (tr.lab w').IsWrite →
      ¬ (tr.lab w).Overlap (tr.lab w') →
        ∃ m, w < m ∧ m < w' ∧ (tr.lab m).IsWrite ∧ (tr.lab w).Overlap (tr.lab m)) :
    ∃ (tr' : PTX.Interleaving) (e : R.1.E ≃ Fin tr'.n), IsInterleaving (R.cand sc) tr' e ∧
      RunValues R tr' e := by
  have hr : ¬ (R.cand sc).DataRace o.fenceProxy o.causality := by
    rintro ⟨a, b, ℓ, ⟨hne, ha, hb, hab⟩, h1, h2, h3⟩
    exact hrf o.fenceProxy o.causality ⟨i.e a, i.e b, ℓ,
      ⟨i.e.injective.ne hne, by rw [i.lab]; exact ha, by rw [i.lab]; exact hb,
        by rw [i.lab, i.lab]; exact hab⟩,
      fun h => h1 ((i.cause _ _ a b).1 h), fun h => h2 ((i.cause _ _ b a).1 h),
      fun h => h3 ((i.ms _ a b).1 h)⟩
  have hwk : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      ¬ ((R.cand sc).lab a).Strong ∨ ¬ ((R.cand sc).lab b).Strong := fun a _ _ hc =>
    .inl fun hs => hw (i.e a)
      (by rw [show tr.lab (i.e a) = (R.cand sc).lab a from i.lab a]; exact hc.2.1.1)
      (by rw [show tr.lab (i.e a) = (R.cand sc).lab a from i.lab a]; exact hs)
  have htr : ∀ d (w w' : Fin tr.n), w'.val - w.val ≤ d → tr.toCand.co w w' →
      Relation.TransGen (fun x y => tr.toCand.co x y ∧ (tr.lab x).Overlap (tr.lab y)) w w' := by
    intro d
    induction d with
    | zero => exact fun w w' hd hc => absurd (Fin.lt_def.1 hc.1) (by omega)
    | succ d ih =>
      intro w w' hd hc
      by_cases ho : (tr.lab w).Overlap (tr.lab w')
      · exact .single ⟨hc, ho⟩
      obtain ⟨m, h1, h2, hm, hwm⟩ := hch w w' hc.1 hc.2.1 hc.2.2 ho
      have h1' := Fin.lt_def.1 h1
      have h2' := Fin.lt_def.1 h2
      exact .head ⟨⟨h1, hc.2.1, hm⟩, hwm⟩ (ih m w' (by omega) ⟨h2, hm, hc.2.2⟩)
  have hco : ∀ w w', (R.cand sc).co w w' → Relation.TransGen (fun x y => (R.cand sc).co x y ∧
      ((R.cand sc).lab x).Overlap ((R.cand sc).lab y)) w w' := fun w w' h =>
    (PTX.Cand.Iso.transGen i.e (r := fun x y => (R.cand sc).co x y ∧
      ((R.cand sc).lab x).Overlap ((R.cand sc).lab y))
      (s := fun x y => tr.toCand.co x y ∧ (tr.lab x).Overlap (tr.lab y))
      (fun a b => by
        show tr.toCand.co _ _ ∧ (tr.toCand.lab _).Overlap (tr.toCand.lab _) ↔ _
        rw [i.lab, i.lab, i.co]) w w').1 (htr _ _ _ le_rfl ((i.co w w').2 h))
  exact ptx95_value_of_weak R sc ((i.allowed o).1 (PTX.tsc_ptx95 o hval (hrf _ _))) hT
    (noFenceSC_iso i hnf) hr hwk fun _ => hco

/-- **At most one write gives `iso_ptx95_weak`'s `hch`** (for every interleaving with no two
distinct writes): two writes in trace order are distinct, so there are none. -/
theorem chain_of_one {tr : PTX.Interleaving}
    (hw1 : ∀ a b, a ≠ b → (tr.lab a).IsWrite → ¬ (tr.lab b).IsWrite) :
    ∀ w w', w < w' → (tr.lab w).IsWrite → (tr.lab w').IsWrite →
      ¬ (tr.lab w).Overlap (tr.lab w') →
        ∃ m, w < m ∧ m < w' ∧ (tr.lab m).IsWrite ∧ (tr.lab w).Overlap (tr.lab m) :=
  fun w w' h hw hw' _ => absurd hw' (hw1 w w' (ne_of_lt h) hw)

/-- **`ptx95_value_of_weak` at two one-thread sizes** (two examples at `oneL`, every option `o`):
`ldP`, a weak store and a weak load (three events), and `blP`, a weak store, a barrier arrive and
wait, and a weak load (five events); `iso_ptx95_weak` with `seq_raceFree`, every premise
discharged, `hch` by `chain_of_one` (one write each, so coherence is empty). -/
theorem weak_ptx95_values (o : PTXOptions) :
    (∃ (R : Run ldP oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e) ∧
    ∃ (R : Run blP oneL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands ld_cands
  obtain ⟨R', sc', ⟨i'⟩⟩ := run_of_cands bl_cands
  exact ⟨⟨R, sc, iso_ptx95_weak R sc i o ld_valid
      (seq_raceFree (by decide) (by decide) (by decide)) (ld_terminates i)
      (by unfold PTX.Label.IsFenceSC; decide)
      (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)
      (chain_of_one (by unfold Label.IsWrite; decide))⟩,
    R', sc', iso_ptx95_weak R' sc' i' o bl_valid
      (seq_raceFree (by decide) (by decide) (by decide)) (bl_terminates i')
      (by unfold PTX.Label.IsFenceSC; decide)
      (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)
      (chain_of_one (by unfold Label.IsWrite; decide))⟩

/-- A producer and a consumer at the barrier 0: `t0` stores `1` to the byte 0 (weak, CTA scope)
and arrives (`bar.arrive`); `t1` arrives and waits (`bar.sync`), then loads the byte 0 (weak, CTA
scope); one byte. -/
def paP : Litmus where
  threads := [[.st 0 1 (.imm [1]) .weak .cta, .arrive 0],
    [.arrive 0, .wait 0, .ld 0 0 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- The positions of `paP` (`pos2`). -/
abbrev paPos : Fin 7 ≃ InstrPos paP := pos2 paP rfl (m := 2) (k := 3) rfl rfl

/-- The interleaving of `paP` that runs `t0` first, with no dependency: `0` the store, `1` `t0`'s
arrive, `2` `t0`'s exit, `3` `t1`'s arrive, `4` the wait, `5` the load, `6` `t1`'s exit. -/
abbrev paT : PTX.Interleaving :=
  ⟨7, fun i => posLabel paP (paPos i), fun _ _ => False, fun _ _ => False⟩

/-- No instruction of `paP` is a store of a register's bytes. -/
theorem pa_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (paP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | _ | i <;> simp [Litmus.instrs, paP] at h

/-- Program order of `paT` is by position within a thread. -/
theorem pa_po : ∀ a b : Fin 7, paT.toCand.po a b ↔
    (paPos a).1.1 = (paPos b).1.1 ∧ (paPos a).1.2 < (paPos b).1.2 := by
  decide

/-- **`paT`'s candidate is a candidate of `paP`** (`Cands`, at `lbL`). -/
theorem pa_cands : Cands paP lbL paT.toCand :=
  ⟨by decide, by decide, paPos, fun _ => rfl, pa_po, tr_rf paT, tr_u paT, fun _ _ h => h.2,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      pa_noRegSt _ _ addr size r s sc h⟩⟩

/-- `paT` is valid: it has no dependency, and both arrives come before the wait. -/
theorem pa_valid : paT.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide⟩

/-- The memory operations of `paT`: the store `0` and the load `5`. -/
theorem pa_mem : ∀ a : Fin 7, (paT.toCand.lab a).IsMem ↔ a = 0 ∨ a = 5 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- The store precedes the load in causality order in `paT`'s candidate, under every fence proxy
reading and causality shape: program order to `t0`'s arrive, which synchronizes with `t1`'s wait
(`Cand.BarSW`), program order to the load; one view, the generic proxy. -/
theorem pa_cause (fp : FenceProxy) (cs : CausalityShape) {ℓ : ℕ}
    (h0 : (paT.toCand.lab 0).Byte ℓ) (h5 : (paT.toCand.lab 5).Byte ℓ) :
    paT.toCand.Cause fp cs (0 : Fin 7) (5 : Fin 7) := by
  have h01 : paT.toCand.po 0 1 := by decide
  have h45 : paT.toCand.po 4 5 := by decide
  have h14 : paT.toCand.BarSW 1 4 := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  exact .inl ⟨.tail (.tail (.single (.inl h01)) (.inr (.inr (.inl h14)))) (.inl h45),
    ⟨ℓ, h0, h5⟩, .inl ⟨rfl, .inl ⟨PTX.Label.actsIn_generic _ fp h0.1 (.inl rfl),
      PTX.Label.actsIn_generic _ fp h5.1 (.inl rfl)⟩⟩⟩

/-- `paT`'s candidate has no data race, under every fence proxy reading and causality shape: its
one conflicting pair, the store and the load, is in causality order (`pa_cause`). -/
theorem pa_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ paT.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
  rcases (pa_mem a).1 ha.1 with rfl | rfl <;> rcases (pa_mem b).1 hb.1 with rfl | rfl
  · exact hne rfl
  · exact h₁ (pa_cause fp cs ha hb)
  · exact h₂ (pa_cause fp cs hb ha)
  · exact hne rfl

/-- The barrier waits of `paT`'s candidate go forwards: both threads arrive, so nothing holds the
wait (`Cand.BarHold`), and both arrives precede it. -/
theorem pa_barNeeds : ∀ a b : Fin 7, paT.toCand.BarNeeds a b → a < b := by
  have hsw : ∀ a b : Fin 7, paT.toCand.BarSW a b → a < b := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have hu : ∀ x b : Fin 7, (paT.lab b).kind = .barWait → ∃ a : Fin 7,
      (paT.lab a).kind = .barArrive ∧ (paT.lab a).tid = (paT.lab x).tid ∧
        (paT.lab a).bar = (paT.lab b).bar ∧ (paT.lab a).phase = (paT.lab b).phase := by
    decide
  rintro a b (h | ⟨hk, x, -, hx, -⟩)
  exacts [hsw a b h, (hx (hu x b hk)).elim]

/-- A candidate isomorphic to `paT`'s terminates (`terminates_of_time_bar` at the position). -/
theorem pa_terminates {X : PTX.Cand} (i : X.Iso paT.toCand) : Terminates X :=
  terminates_of_time_bar i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) pa_barNeeds
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`ptx95_value_of_weak` across two threads** (one example, `paP` at `lbL`, every option `o`):
the weak store of `t0` and the weak load of `t1` conflict, are not morally strong, and are ordered
only through the barrier (`pa_cause`); `iso_ptx95_weak`, every premise discharged, `hch` by
`chain_of_one` (one write, so coherence is empty). -/
theorem pa_ptx95_value (o : PTXOptions) :
    ∃ (R : Run paP lbL) (sc : R.1.E → R.1.E → Prop) (tr : PTX.Interleaving)
      (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧ RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands pa_cands
  exact ⟨R, sc, iso_ptx95_weak R sc i o pa_valid pa_raceFree (pa_terminates i)
    (by unfold PTX.Label.IsFenceSC; decide)
    (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)
    (chain_of_one (by unfold Label.IsWrite; decide))⟩

end GPUCore.Frag.ValueTest
