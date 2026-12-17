module

public import GPUCoreTest.PTXSpace
public import GPUCoreTest.MachineFloat

/-!
# Numeric admission of PTX candidates by their result words (audit 116 M5 to audit 118 H1)

`PTX.SpaceObs.AdmitsReplayedUpTo O ok` (GPUCore/PTXLaws.lean) and its transfers
(`PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff`) are conditional on the observer's numeric check
`ok`: with `ok := O.admissible` they hold of every observer, one that rejects every candidate
included (scratch/s117/b/verify/M5.lean), and GPUCoreTest/PTXSpace.lean's `numObs P ok` checks
the rules alone, so it admits or rejects every candidate of a program at once. This module has two
observers whose checks read the words that a candidate's events return through `GPUCore.Num`'s
rules, both `chkObs P ok` (`stuckObs P` with the check `ok`) at a check of a decoding `D`:

* `resObs P D` (audit 116 M5's definition, restored by audit 118 H1): `D`'s check at every event
  of the candidate (`ResultDecode.AdmittedBy`), so also at an event that no replay performs.
* `reachObs P D`: `D`'s check at the reached events, those reached
  at `Cand.PreservedRfBar` (`ResultDecode.ReachedAdmittedBy`; kept program order, reads-from,
  barrier needs and dependencies, the relation at which `ptxSpace` reads the started and done
  events). Some cut holds each of them, so every maximal cut does (`Replay.Reached.mem_maxCut`,
  audit 119 L3): every replay that ends in a maximal cut performs them (one that
  never stops need not, GPUCoreTest/Replay.lean's `free_run_omits_zero`).
  Every candidate that `resObs P D` admits, `reachObs P D` admits (`reachObs_of_resObs`), and not
  conversely: `reachObs pairP (memD pairP k₀)` admits `crossAt 4` (`crossAt_four_admitted`), which
  `resObs` rejects (`bad_rejected`) for the word of a read that no replay performs.
* The direction of termination: the two observers differ in admission alone, and
  `Terminates` asks a condition of every admitted maximal fair execution, so the observer that
  admits more terminates less. Termination under `reachObs` gives termination under `resObs`
  (`terminates_res_of_reach`), and non-termination under `resObs` gives non-termination under
  `reachObs` (`not_terminates_reach_of_res`), for every program, decoding, option and rules. Both
  are instances of `terminates_of_imp` and `not_terminates_of_imp`: for every observer `O` and two
  checks `ok`, `ok'` with `ok` implying `ok'`, termination of `chkOf O ok'` gives that of
  `chkOf O ok` (`chkOf O ok`: `O` admitting the replayed candidates that pass `ok`; `chkObs P ok`
  is `chkOf (stuckObs P) ok`, and GPUCoreTest/PTXSpace.lean's `numObs` is it at a check of the
  rules alone, the second pair of instances). So reached-event termination implies all-event
  termination, and all-event non-termination implies reached-event non-termination; `crossAt 4`
  refutes the converse of each: `prog (crossAt 4)` terminates under `resObs`
  (`bad_terminates`) and not under `reachObs` (`crossAt_four_not_terminates`), so at every
  option all-event termination does not give reached-event termination for every program, nor
  reached-event non-termination all-event non-termination (the example after
  `crossAt_four_not_terminates`).

Round 118 had changed `resObs` itself to the check at the reached events and
deleted `bad_rejected`, `bad_not_mem_ax` and `bad_terminates`, which that observer falsifies;
audit 118 H1 restored `resObs` and the three theorems at their audit 116 statements and gave the
check at the reached events its own name, `reachObs`. That restoration also moved `good_admitted`,
`good_mem_ax` and `pairP_not_terminates` from the check at the reached events (their round 118
statements, R38) to the check at every event, with their texts unchanged; audit 119 M4: their
R38 statements are back as `good_admitted_reach`, `good_mem_ax_reach` and
`pairP_not_terminates_reach`, each its R38 statement with `reachObs` for R38's `resObs`. Each name
without `_reach` now admits fewer candidates, so the admissions (`good_admitted`, `good_mem_ax`)
and the non-termination (`pairP_not_terminates`) are stronger than R38's, and each follows the
other way only through the direction above (`reachObs_of_resObs`, `not_terminates_reach_of_res`).

* `ResultDecode P`: for each event of a candidate of `P`, the operation key and exact result of the
  float operation whose result it returns, if any, and the word it returns. `PTX.Label` carries no
  data value, so the words are supplied, as `FloatDecode`'s are, and not checked.
* `ResultDecode.AdmittedAt D N X s`: the check at the events of `s`. `ResultDecode.AdmittedBy` is
  it at every event (`ResultDecode.admittedBy_iff_admittedAt`), `ResultDecode.ReachedAdmittedBy` at
  the reached events, and the first implies the second (`ResultDecode.AdmittedBy.reached`).
* `chkObs_admitsReplayedUpTo`: `chkObs P ok` admits every replayed candidate that passes `ok`, for
  every program and check; at `resObs` (`resObs_admitsReplayedUpTo`, the check at every event) and
  `reachObs` (`reachObs_admitsReplayedUpTo`, the check at the reached events).
  `not_terminates_of_admitted`: through the transfer, a blocked candidate that passes the check
  keeps its program's raw model from terminating under `chkObs P ok` (every program and check); at
  `resObs` (`pairP_not_terminates`, `pairR_not_terminates`) and `reachObs`
  (`crossAt_four_not_terminates`, `pairR_not_terminates_reach`; `pairP_not_terminates_reach` is
  `pairP_not_terminates` through `not_terminates_reach_of_res`). `terminates_of_none_admitted`: a
  program none of whose candidates is admitted terminates, vacuously (every program and observer);
  at `prog (readAt 4)` and at GPUCoreTest/PTXSpace.lean's `numObs`.
* `memD P k₀`: every read returns the result of the operation `k₀`, whose exact result is `0`, and
  the word of binary32 that the memory image `img` (`+0` at the address `0`, the canonical NaN
  elsewhere) holds at its address. Under `fN binary32` it admits a candidate at a set of events
  exactly when each read among them is at the address `0` (`memD_admittedAt_iff`; at every event
  `memD_admittedBy_iff`, at the reached events `memD_reachedAdmittedBy_iff`).
* `crossAt a`: the shape of `Tests.PTX95.barCross` (crossed barriers, one weak read after the first
  wait) with every event at the address `a`. At every address it is allowed at every option,
  replayed, maximal and fair, and not complete (`crossAt_allowed`, `crossAt_reached_dep`,
  `maximal_fair`, `crossAt_not_complete`), and its read waits for the wait 1, which lies on the
  barrier cycle, so no replay reaches it (`crossAt_read_not_reached`) and the check at the reached
  events reads no result of it (`crossAt_reachedAdmittedBy`). With `pairP` the program whose
  candidates are `crossAt 0` and `crossAt 4`: `resObs pairP (memD pairP k₀)` admits `crossAt 0`
  and rejects `crossAt 4`, whose unreached read returns the canonical NaN (`good_admitted`,
  `bad_rejected`, `good_mem_ax`, `bad_not_mem_ax`); `pairP`'s raw model does not terminate
  (`pairP_not_terminates`) and `prog (crossAt 4)`'s terminates, vacuously (`bad_terminates`).
  `reachObs` admits both (`good_admitted_reach`, `crossAt_four_admitted`, `good_mem_ax_reach`,
  `crossAt_four_mem_ax`), and neither `pairP`'s raw model under it (`pairP_not_terminates_reach`)
  nor `prog (crossAt 4)`'s (`crossAt_four_not_terminates`) terminates.
* `readAt a`: a four-byte read at the address `a`, the event 0, before crossed barriers as in
  `crossAt a`. It waits for no event (`readAt_read_no_source`), so it is reached, at every address
  (`readAt_read_reached`), and so every replay that ends in a maximal cut performs it: every cut of
  `Cand.PreservedRfBar` that no event extends holds it (`readAt_read_mem_maxCut`;
  `Replay.Reached.mem_maxCut` at every reached event, and `readAt_reached_iff_maxCut`,
  `Replay.reached_iff_forall_maxCut` on `Fin 7`: an event of `readAt a` is reached exactly when
  every maximal cut holds it); a replay that stops part way need not perform it, since the empty cut
  is one. With `pairR` the program whose candidates are `readAt 0` and `readAt 4`, under
  `fN binary32`, both observers admit `readAt 0` (its read returns `+0`, the exact result) and reject
  `readAt 4` (its read returns the canonical NaN): `resObs` in `readGood_admitted`,
  `readBad_rejected`, `readGood_mem_ax`, `readBad_not_mem_ax`, `pairR_not_terminates`,
  `readAt_four_no_exec`, `readAt_four_terminates`, and `reachObs` in the same names with `_reach`.
  The terminations of `prog (readAt 4)` (`readAt_four_terminates`, `readAt_four_terminates_reach`)
  are both vacuous: its one candidate is rejected (`readAt_four_rejected`), so its `Ax` has no
  execution, and `Terminates` asks nothing of a model with no execution
  (`terminates_of_none_admitted`). What they record is the rejection, not a run that completes:
  `readAt 4` blocks as `readAt 0` does. The first also follows from the second
  (`terminates_res_of_reach`).
-/

@[expose] public section

namespace GPUCore.Tests.PTXNumAdmit

open PTX GPUCore.Tests.PTX95 GPUCore.Tests.PTXSpace FloatLib.Floats.Formats.BinaryInterchange
  FloatLib.Floats.Formats.BinaryInterchange.FloatFormat

/-! ## The observer -/

/-- **A decoding of the float results of a program's candidates**, as `FloatDecode`
is of a vocabulary's float operations: for each event `e` of a candidate `X`, the operation key and
the exact result of the float operation whose result `e` returns, if any (`op`), and the word of
each format `f` that `e` returns, if any (`word`). `PTX.Label` carries no data value, so a decoding
is supplied, and nothing checks it against the candidate. -/
structure ResultDecode (P : Prog) where
  /-- The operation key and the exact result of the float operation whose result `e` returns. -/
  op : ∀ {L}, (X : P.Candidate L) → X.1.E → Option (Num.OpKey × Num.ExactVal)
  /-- The word of the format `f` that the event `e` returns, if any. -/
  word : ∀ {L}, (X : P.Candidate L) → X.1.E → (f : FloatFormat) → Option (Model f)

/-- `D.AdmittedBy N X`: every float result of `X` under `D`, of the operation key `k` and the exact
result `v`, is a word of the format that `N` gives `k` that `k`'s rule admits at `v`
(`NumRule.AdmitsOver`, overflow results included), as `Exec.AdmittedBy` asks of the float events of
a machine execution. An event with a float result and no word of that format is not admitted. It
reads every event, one that no replay performs included: `resObs` reads it, and
`reachObs` reads `ResultDecode.ReachedAdmittedBy`, which it implies
(`ResultDecode.AdmittedBy.reached`). -/
def ResultDecode.AdmittedBy {P : Prog} (D : ResultDecode P) (N : NumRules) {L : Launch}
    (X : P.Candidate L) : Prop :=
  ∀ e k v, D.op X e = some (k, v) → ∃ w, D.word X e (N k).1 = some w ∧ (N k).2.AdmitsOver v w

/-- `D.AdmittedAt N X s`: every float result under `D` of an event of `X` in the set `s`, of the
operation key `k` and the exact result `v`, is a word of the format that `N` gives `k` that `k`'s
rule admits at `v` (`NumRule.AdmitsOver`): `ResultDecode.AdmittedBy` at the events of `s` only. -/
def ResultDecode.AdmittedAt {P : Prog} (D : ResultDecode P) (N : NumRules) {L : Launch}
    (X : P.Candidate L) (s : X.1.E → Prop) : Prop :=
  ∀ e, s e → ∀ k v, D.op X e = some (k, v) →
    ∃ w, D.word X e (N k).1 = some w ∧ (N k).2.AdmitsOver v w

/-- `ResultDecode.AdmittedBy` is `ResultDecode.AdmittedAt` at every event (every program,
decoding, rules, launch and candidate). -/
theorem ResultDecode.admittedBy_iff_admittedAt {P : Prog} (D : ResultDecode P) (N : NumRules)
    {L : Launch} (X : P.Candidate L) : D.AdmittedBy N X ↔ D.AdmittedAt N X fun _ => True :=
  ⟨fun h e _ => h e, fun h e => h e trivial⟩

/-- `ResultDecode.AdmittedAt` at a set gives it at every smaller set (every program, decoding,
rules, launch, candidate and two sets). -/
theorem ResultDecode.AdmittedAt.mono {P : Prog} {D : ResultDecode P} {N : NumRules} {L : Launch}
    {X : P.Candidate L} {s t : X.1.E → Prop} (h : D.AdmittedAt N X t) (hst : ∀ e, s e → t e) :
    D.AdmittedAt N X s :=
  fun e he => h e (hst e he)

/-- **`D.ReachedAdmittedBy N X`: the numeric check at the reached events**:
`ResultDecode.AdmittedAt` at the events of `X` reached at `Cand.PreservedRfBar`
(`Replay.Reached`). The reading: an event returns a result only when a replay performs it, and
the events that a replay performs are those reached at `Cand.PreservedRfBar` (kept program order,
reads-from, barrier needs and dependencies; some cut holds them, and so every maximal cut does,
`Replay.Reached.mem_maxCut`), at which `ptxSpace` reads the started and done
events. So an event after a blocked wait, which no replay performs, returns
no result that the check reads. `reachObs` reads it; `resObs` reads `ResultDecode.AdmittedBy`. -/
def ResultDecode.ReachedAdmittedBy {P : Prog} (D : ResultDecode P) (N : NumRules) {L : Launch}
    (X : P.Candidate L) : Prop :=
  D.AdmittedAt N X (Replay.Reached X.1.PreservedRfBar)

/-- The check at every event gives the check at the reached events (every program, decoding,
rules, launch and candidate). -/
theorem ResultDecode.AdmittedBy.reached {P : Prog} {D : ResultDecode P} {N : NumRules} {L : Launch}
    {X : P.Candidate L} (h : D.AdmittedBy N X) : D.ReachedAdmittedBy N X :=
  ((D.admittedBy_iff_admittedAt N X).1 h).mono fun _ _ => trivial

/-- **`chkObs P ok`: `stuckObs P` with the numeric check `ok`** (every program and
check): it admits a candidate `X` at the rules `N` when `ok N X` holds and every event of `X` is
reached at `Cand.PreservedRfDep`. `resObs P D` is it at `D`'s check at every event
(`ResultDecode.AdmittedBy`) and `reachObs P D` at `D`'s check at the reached events
(`ResultDecode.ReachedAdmittedBy`). -/
abbrev chkObs (P : Prog) (ok : ∀ {L : Launch}, NumRules → P.Candidate L → Prop) : SpaceObs P :=
  { stuckObs P with
    admissible := fun N X => ok N X ∧ ∀ e, Replay.Reached X.1.PreservedRfDep e
    replayed_of_admissible := fun h => h.2 }

/-- **`resObs P D`: the numeric check of `D` at every event** (audit 116 M5's definition, restored
by audit 118 H1): `stuckObs P` admitting a candidate at the rules `N` when `D.AdmittedBy N` holds
of it (every float result of every event of it is admitted, an event that no replay performs
included) and every event of it is reached at `Cand.PreservedRfDep`. It is `chkObs P` at
`D.AdmittedBy`. Round 118 had made it the check at the reached events, which is
`reachObs`. -/
abbrev resObs (P : Prog) (D : ResultDecode P) : SpaceObs P :=
  { stuckObs P with
    admissible := fun N X => D.AdmittedBy N X ∧ ∀ e, Replay.Reached X.1.PreservedRfDep e
    replayed_of_admissible := fun h => h.2 }

/-- **`reachObs P D`: the numeric check of `D` at the reached events** (named by
audit 118 H1): `chkObs P` at `D.ReachedAdmittedBy`, so it admits a candidate `X` at the rules `N`
when every float result of an event of `X` reached at `Cand.PreservedRfBar` (one that every
replay ending in a maximal cut performs, `Replay.Reached.mem_maxCut`) is a word that its key's rule
admits at its exact result, and every event of `X` is reached at `Cand.PreservedRfDep`. An event
that no replay performs, as a read after a blocked wait, returns no result that it reads. -/
abbrev reachObs (P : Prog) (D : ResultDecode P) : SpaceObs P :=
  chkObs P fun N X => D.ReachedAdmittedBy N X

/-- **`chkObs P ok` admits every replayed candidate up to `ok`**
(`PTX.SpaceObs.AdmitsReplayedUpTo`; every program and check). -/
theorem chkObs_admitsReplayedUpTo (P : Prog)
    (ok : ∀ {L : Launch}, NumRules → P.Candidate L → Prop) :
    (chkObs P ok).AdmitsReplayedUpTo ok :=
  fun _ _ hr hk => ⟨hk, hr⟩

/-- **`resObs P D` admits every replayed candidate up to `D`'s numeric check at every event**
(`PTX.SpaceObs.AdmitsReplayedUpTo`), for every program `P` and decoding `D`
(`chkObs_admitsReplayedUpTo` at `D.AdmittedBy`). -/
theorem resObs_admitsReplayedUpTo (P : Prog) (D : ResultDecode P) :
    (resObs P D).AdmitsReplayedUpTo fun N X => D.AdmittedBy N X :=
  chkObs_admitsReplayedUpTo P fun N X => D.AdmittedBy N X

/-- **`reachObs P D` admits every replayed candidate up to `D`'s numeric check at the reached
events** (`PTX.SpaceObs.AdmitsReplayedUpTo`), for every program `P` and decoding `D`
(`chkObs_admitsReplayedUpTo` at `D.ReachedAdmittedBy`). -/
theorem reachObs_admitsReplayedUpTo (P : Prog) (D : ResultDecode P) :
    (reachObs P D).AdmitsReplayedUpTo fun N X => D.ReachedAdmittedBy N X :=
  chkObs_admitsReplayedUpTo P fun N X => D.ReachedAdmittedBy N X

/-- **Every candidate that `resObs P D` admits, `reachObs P D` admits** (every
program, decoding, rules, launch and candidate): the check at every event implies the check at the
reached events (`ResultDecode.AdmittedBy.reached`). The converse fails: `reachObs pairP
(memD pairP k₀)` admits `crossAt 4` (`crossAt_four_admitted`), which `resObs` rejects
(`bad_rejected`). For termination the direction is the other way (`terminates_res_of_reach`). -/
theorem reachObs_of_resObs {P : Prog} {D : ResultDecode P} {N : NumRules} {L : Launch}
    {X : P.Candidate L} (h : (resObs P D).admissible N X) : (reachObs P D).admissible N X :=
  ⟨h.1.reached, h.2⟩

/-- **`chkOf O ok`: the observer `O` admitting the replayed candidates that pass the check `ok`**
(every program, observer and check): `O` with its admission replaced by `ok N X`
and every event of `X` reached at `Cand.PreservedRfDep`, every other field kept. `chkObs P ok` is
`chkOf (stuckObs P) ok`, and GPUCoreTest/PTXSpace.lean's `numObs P ok` is
`chkOf (stuckObs P) fun N _ => ok N`. -/
abbrev chkOf {P : Prog} (O : SpaceObs P) (ok : ∀ {L : Launch}, NumRules → P.Candidate L → Prop) :
    SpaceObs P :=
  { O with
    admissible := fun N X => ok N X ∧ ∀ e, Replay.Reached X.1.PreservedRfDep e
    replayed_of_admissible := fun h => h.2 }

/-- **Termination under the observer that admits more gives termination under the one that admits
fewer** (every program, observer, two checks `ok`, `ok'` of which `ok` implies `ok'`
at the rules `N`, option and rules): every execution of `Ax` under `chkOf O ok` is one under
`chkOf O ok'`, with the same maximality, fairness and completeness (the observers differ in
admission alone), and `Terminates` asks every admitted maximal fair execution to be complete. -/
theorem terminates_of_imp {P : Prog} (O : SpaceObs P)
    {ok ok' : ∀ {L : Launch}, NumRules → P.Candidate L → Prop} {N : NumRules}
    (h : ∀ {L} (X : P.Candidate L), ok N X → ok' N X) (o : PTXOptions)
    (ht : Terminates (Ax (PTX95 P (chkOf O ok') o) N) (allSpec _ (chkOf O ok'))
      (allPM _ (chkOf O ok'))) :
    Terminates (Ax (PTX95 P (chkOf O ok) o) N) (allSpec _ (chkOf O ok)) (allPM _ (chkOf O ok)) :=
  ⟨ht.1, fun L hL X hX hM hF => ht.2 L hL X
    ⟨(show _ ∧ _ from hX).1, h X (show _ ∧ _ from hX).2.1, (show _ ∧ _ from hX).2.2⟩ hM hF⟩

/-- **Non-termination under the observer that admits fewer gives non-termination under the one
that admits more** (every program, observer, two checks of which the first implies
the second, option and rules): the contrapositive of `terminates_of_imp`. -/
theorem not_terminates_of_imp {P : Prog} (O : SpaceObs P)
    {ok ok' : ∀ {L : Launch}, NumRules → P.Candidate L → Prop} {N : NumRules}
    (h : ∀ {L} (X : P.Candidate L), ok N X → ok' N X) (o : PTXOptions)
    (hn : ¬ Terminates (Ax (PTX95 P (chkOf O ok) o) N) (allSpec _ (chkOf O ok))
      (allPM _ (chkOf O ok))) :
    ¬ Terminates (Ax (PTX95 P (chkOf O ok') o) N) (allSpec _ (chkOf O ok'))
      (allPM _ (chkOf O ok')) :=
  fun ht => hn (terminates_of_imp O h o ht)

/-- **Termination under `reachObs` gives termination under `resObs`** (every
program, decoding, option and rules): `terminates_of_imp` at `stuckObs P`, since the check at every
event implies the check at the reached events (`ResultDecode.AdmittedBy.reached`). -/
theorem terminates_res_of_reach (P : Prog) (D : ResultDecode P) (o : PTXOptions) (N : NumRules)
    (h : Terminates (Ax (PTX95 P (reachObs P D) o) N) (allSpec _ (reachObs P D))
      (allPM _ (reachObs P D))) :
    Terminates (Ax (PTX95 P (resObs P D) o) N) (allSpec _ (resObs P D)) (allPM _ (resObs P D)) :=
  terminates_of_imp (stuckObs P) (ok := fun N X => D.AdmittedBy N X)
    (ok' := fun N X => D.ReachedAdmittedBy N X) (fun _ h => h.reached) o h

/-- **Non-termination under `resObs` gives non-termination under `reachObs`** (every
program, decoding, option and rules): `not_terminates_of_imp` at `stuckObs P`. -/
theorem not_terminates_reach_of_res (P : Prog) (D : ResultDecode P) (o : PTXOptions)
    (N : NumRules)
    (h : ¬ Terminates (Ax (PTX95 P (resObs P D) o) N) (allSpec _ (resObs P D))
      (allPM _ (resObs P D))) :
    ¬ Terminates (Ax (PTX95 P (reachObs P D) o) N) (allSpec _ (reachObs P D))
      (allPM _ (reachObs P D)) :=
  not_terminates_of_imp (stuckObs P) (ok := fun N X => D.AdmittedBy N X)
    (ok' := fun N X => D.ReachedAdmittedBy N X) (fun _ h => h.reached) o h

/-- Every execution of `ptxSpace P (chkObs P ok)` is maximal (every thread blocked) and fair under
`allPM`, for every program, check and launch (at `resObs`, `maximal_fair`). -/
theorem chkObs_maximal_fair (P : Prog) (ok : ∀ {L : Launch}, NumRules → P.Candidate L → Prop)
    {L : Launch} (X : (ptxSpace P (chkObs P ok)).Exec L) :
    ExecSpace.Exec.Maximal (S := ptxSpace P (chkObs P ok)) (L := L) X ∧
      (allPM _ (chkObs P ok)).Fair X :=
  ⟨Or.inr (Or.inr fun _ h => h.2.2.2 trivial),
    And.intro (fun h => h.elim) (fun _ => ⟨fun _ _ => .inr (.inr trivial), fun _ h => h.elim,
      fun h => (Bool.false_ne_true h).elim, fun _ h => h.elim, trivial⟩)⟩

/-- Every execution of `ptxSpace P (resObs P D)` is maximal (every thread blocked) and fair under
`allPM`, for every program, decoding and launch (`chkObs_maximal_fair` at `D.AdmittedBy`). -/
theorem maximal_fair (P : Prog) (D : ResultDecode P) {L : Launch}
    (X : (ptxSpace P (resObs P D)).Exec L) :
    ExecSpace.Exec.Maximal (S := ptxSpace P (resObs P D)) (L := L) X ∧
      (allPM _ (resObs P D)).Fair X :=
  chkObs_maximal_fair P (fun N X => D.AdmittedBy N X) X

/-- **A blocked candidate that passes the check keeps its program from terminating** (every program, check, rules, option, launch and candidate): through
`PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff` at `chkObs_admitsReplayedUpTo`, an `Allowed`
candidate reached at `Cand.PreservedRfDep` that passes `ok N` and is not complete (some event of
it unreached at `Cand.PreservedRfBar`) is maximal and fair (`chkObs_maximal_fair`), so the raw
model of `chkObs P ok` at `N` does not terminate under `allSpec` and `allPM`. At `resObs` the check
is `ResultDecode.AdmittedBy`, at `reachObs` `ResultDecode.ReachedAdmittedBy`. -/
theorem not_terminates_of_admitted {P : Prog}
    (ok : ∀ {L : Launch}, NumRules → P.Candidate L → Prop) {N : NumRules} {o : PTXOptions}
    {L : Launch} (X : P.Candidate L) (ha : X.1.Allowed o)
    (hr : ∀ e, Replay.Reached X.1.PreservedRfDep e) (hk : ok N X)
    (hc : ¬ ∀ e, Replay.Reached X.1.PreservedRfBar e) :
    ¬ Terminates (Ax (PTX95 P (chkObs P ok) o) N) (allSpec _ (chkObs P ok))
      (allPM _ (chkObs P ok)) :=
  fun h => hc ((((@chkObs_admitsReplayedUpTo P ok).terminates_iff (fun _ h => h.1)).1 h).2
    L (Set.mem_univ _) X ha hr hk (chkObs_maximal_fair _ _ _).1 (chkObs_maximal_fair _ _ _).2)

/-- **A program none of whose candidates is admitted terminates, vacuously** (every
program, observer, option, rules, spec and progress model that excludes kills): every execution of
`Ax` is admitted, there is none, so `Terminates`' condition on maximal fair executions holds of no
run, whether the candidates block or not. It is what a rejection of every candidate gives, not a
run that completes. -/
theorem terminates_of_none_admitted {P : Prog} {O : SpaceObs P} {o : PTXOptions} {N : NumRules}
    {Sp : Spec (ptxSpace P O)} {PM : ProgressModel (ptxSpace P O)} (hK : PM.env.noKill)
    (h : ∀ {L} (X : P.Candidate L), ¬ O.admissible N X) :
    Terminates (Ax (PTX95 P O o) N) Sp PM :=
  ⟨hK, fun _ _ X hX _ _ => absurd (show _ ∧ _ from hX).2 (h X)⟩

/-- **An event that waits for no event is reached** (every relation and event): the set holding
it alone is a cut (`Replay.IsCut`). -/
theorem reached_of_no_source {E : Type*} {N : E → E → Prop} {e : E} (h : ∀ e', ¬ N e' e) :
    Replay.Reached N e := by
  refine ⟨{e}, ⟨Set.finite_singleton e, ?_, ?_⟩, Set.mem_singleton e⟩
  · intro e₁ e₂ h₁ h₂
    rw [Set.mem_singleton_iff] at h₂
    subst h₂
    exact absurd h₁ (h e₁)
  · intro x hx hc
    rw [Set.mem_singleton_iff] at hx
    subst hx
    obtain ⟨b, _, h'⟩ := Relation.TransGen.tail'_iff.1 hc
    exact h b h'

/-! ## The decoding by a memory image -/

/-- The memory image: the word `+0` of binary32 at the address `0`, the canonical NaN elsewhere. -/
def img (a : ℕ) : Model binary32 :=
  if a = 0 then Model.posZero binary32 else Model.canonicalNaN binary32

/-- **The decoding by `img`** (every program `P` and key `k₀`): each read returns the result of the
operation `k₀`, whose exact result is `0` (as `x - x`), and the word of binary32 that `img` holds at
its address, as a read of the initial value does; no other event returns a float result. -/
noncomputable def memD (P : Prog) (k₀ : Num.OpKey) : ResultDecode P where
  op X e := if (X.1.lab e).kind = .read then some (k₀, .real 0) else none
  word X e f := by
    classical exact if h : binary32 = f then some (h ▸ img (X.1.lab e).addr) else none

/-- `memD P k₀` reads the word of binary32 at the address of each event (every program, key,
candidate and event). -/
theorem memD_word (P : Prog) (k₀ : Num.OpKey) {L : Launch} (X : P.Candidate L) (e : X.1.E) :
    (memD P k₀).word X e binary32 = some (img (X.1.lab e).addr) := by
  simp [memD]

/-- The rule `exact` admits the word of `img` at the address `a` at the exact result `0` exactly
when `a` is `0` (every address): `+0` is finite of value `0`, the canonical NaN is not finite. -/
theorem img_admits_iff (a : ℕ) :
    (Num.NumRule.exact : Num.NumRule binary32).AdmitsOver (.real 0) (img a) ↔ a = 0 := by
  rw [MachineFloat.exact_zero_iff]
  by_cases h : a = 0
  · have hi : img a = Model.posZero binary32 := by simp [img, h]
    rw [hi]
    exact iff_of_true ⟨Model.isFinite_posZero _, Model.toReal_posZero _⟩ h
  · have hi : img a = Model.canonicalNaN binary32 := by simp [img, h]
    rw [hi]
    exact iff_of_false (fun h' => absurd h'.1 (by decide)) h

/-- **What `memD`'s check admits at a set of events** (every program, key, launch,
candidate and set): under `fN binary32`, `memD P k₀` admits a candidate at the events of `s`
exactly when each read among them is at the address `0`, where `img` holds `+0`, the exact
result. -/
theorem memD_admittedAt_iff {P : Prog} (k₀ : Num.OpKey) {L : Launch} (X : P.Candidate L)
    (s : X.1.E → Prop) :
    (memD P k₀).AdmittedAt (MachineFloat.fN binary32) X s ↔
      ∀ e, s e → (X.1.lab e).kind = .read → (X.1.lab e).addr = 0 := by
  constructor
  · intro h e hs he
    obtain ⟨w, hw, hr⟩ := h e hs k₀ (.real 0) (by simp [memD, he])
    obtain rfl := Option.some_inj.1 ((memD_word P k₀ X e).symm.trans hw)
    exact (img_admits_iff _).1 hr
  · intro h e hs k v he
    by_cases hk : (X.1.lab e).kind = .read
    · simp only [memD, hk, ↓reduceIte, Option.some.injEq, Prod.mk.injEq] at he
      obtain ⟨rfl, rfl⟩ := he
      exact ⟨_, memD_word P k₀ X e, (img_admits_iff _).2 (h e hs hk)⟩
    · simp [memD, hk] at he

/-- **What `memD`'s check admits** (every program, key, launch and candidate): under
`fN binary32`, `memD P k₀` admits a candidate exactly when each of its reads is at the address `0`,
where `img` holds `+0`, the exact result (`memD_admittedAt_iff` at every event). -/
theorem memD_admittedBy_iff {P : Prog} (k₀ : Num.OpKey) {L : Launch} (X : P.Candidate L) :
    (memD P k₀).AdmittedBy (MachineFloat.fN binary32) X ↔
      ∀ e, (X.1.lab e).kind = .read → (X.1.lab e).addr = 0 :=
  ((memD P k₀).admittedBy_iff_admittedAt _ X).trans <| (memD_admittedAt_iff k₀ X _).trans
    ⟨fun h e => h e trivial, fun h e _ => h e⟩

/-- **What `memD`'s check admits at the reached events** (every program, key,
launch and candidate): under `fN binary32`, `memD P k₀` passes `ResultDecode.ReachedAdmittedBy` at
a candidate exactly when each of its reads reached at `Cand.PreservedRfBar` is at the address `0`
(`memD_admittedAt_iff` at the reached events). -/
theorem memD_reachedAdmittedBy_iff {P : Prog} (k₀ : Num.OpKey) {L : Launch} (X : P.Candidate L) :
    (memD P k₀).ReachedAdmittedBy (MachineFloat.fN binary32) X ↔
      ∀ e, Replay.Reached X.1.PreservedRfBar e → (X.1.lab e).kind = .read →
        (X.1.lab e).addr = 0 :=
  memD_admittedAt_iff k₀ X _

/-! ## Two candidates whose read no replay performs -/

/-- The kinds of the events of `crossAt a`, those of `Tests.PTX95.barCross` (`crossKind`): the
arrives 0, 3, 4 and 6, the waits 1 and 5, and the read 2. -/
def kindAt (i : Fin 7) : Kind :=
  if i = 1 ∨ i = 5 then .barWait else if i = 2 then .read else .barArrive

/-- **Crossing barriers at the address `a`**: `Tests.PTX95.barCross`'s events (`kindAt`; the events
0-3 of the thread 0 and 4-6 of the thread 1, in one CTA, at the barriers 1, for the events 0, 1 and
6, and 0, in phase 0, the read weak) with every event at the address `a`, and its program order,
with no reads-from, coherence, Fence-SC order or dependency. -/
abbrev crossAt (a : ℕ) : Cand where
  E := Fin 7
  lab i :=
    { kind := kindAt i, sem := .weak, scope := .cta, thread := if i.val < 4 then 0 else 1,
      cta := 0, cluster := 0, gpu := 0, proxy := none, addr := a, size := 1,
      bar := if i = 0 ∨ i = 1 ∨ i = 6 then 1 else 0, phase := 0, mem := .device }
  po x y := x < y ∧ (x.val < 4 ↔ y.val < 4)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The read 2 of `crossAt a` is its only read (every address). -/
theorem kindAt_read : ∀ i : Fin 7, kindAt i = .read ↔ i = 2 := by decide

/-- `crossAt 0` has no write, no `fence.sc`, no program order between memory operations, and
program order only within a thread (`Label.SameThread`), and its threads are the events 0-3 and
4-6: the conditions of `Tests.PTX95.allowed_of_quiet` that read the labels, at the address `0`. -/
theorem crossAt_zero_quiet :
    (∀ e : Fin 7, ¬ ((crossAt 0).lab e).IsWrite) ∧ (∀ e : Fin 7, ¬ ((crossAt 0).lab e).IsFenceSC) ∧
      (∀ x y : Fin 7, ((crossAt 0).lab x).IsMem → ((crossAt 0).lab y).IsMem →
        ¬ (crossAt 0).po x y) ∧
      (∀ x y : Fin 7, (crossAt 0).po x y → ((crossAt 0).lab x).SameThread ((crossAt 0).lab y)) ∧
      ∀ x y : Fin 7, ((crossAt 0).lab x).SameThread ((crossAt 0).lab y) →
        (x.val < 4 ↔ y.val < 4) := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · unfold Label.IsWrite; decide
  · unfold Label.IsFenceSC; decide
  · unfold Label.IsMem Label.IsRead Label.IsWrite; decide
  · unfold Label.SameThread Label.tid; decide
  · unfold Label.SameThread Label.tid; decide

/-- **`crossAt a` satisfies the clauses of every option** (`Tests.PTX95.allowed_of_quiet`; every
address): it has no write, and its program order is a strict order within each thread. The label
conditions do not read the address, so `crossAt_zero_quiet` gives them at every address. -/
theorem crossAt_allowed (a : ℕ) (o : PTXOptions) : (crossAt a).Allowed o :=
  have hq := crossAt_zero_quiet
  have hs : ∀ x y : Fin 7, ((crossAt a).lab x).SameThread ((crossAt a).lab y) →
      (x.val < 4 ↔ y.val < 4) := hq.2.2.2.2
  allowed_of_quiet (crossAt a) hq.1 hq.2.1 (fun _ _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h) hq.2.2.1 hq.2.2.2.1
    ⟨fun x h => lt_irrefl x h.1, fun _ _ _ h h' => ⟨lt_trans h.1 h'.1, h.2.trans h'.2⟩,
      fun _ => Set.toFinite _, fun x y h => (lt_trichotomy x y).elim
        (fun h' => .inr (.inl ⟨h', hs x y h⟩)) fun h' => h'.elim .inl
          fun h' => .inr (.inr ⟨h', (hs x y h).symm⟩)⟩ o

/-- Every event of `crossAt a` is reached at `Cand.PreservedRfDep` (every address): its program
order goes forward in `Fin 7`, and it has no reads-from or dependency. -/
theorem crossAt_reached_dep (a : ℕ) (e : Fin 7) : Replay.Reached (crossAt a).PreservedRfDep e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1.1
    · exact h.elim
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- The barrier edges of `crossAt 0`'s cycle, the arrive 3 to the wait 5 at the barrier 0 and the
arrive 6 to the wait 1 at the barrier 1 (`Cand.BarSW`), and the waits 1 and 5 are no plain access
(`Label.Plain`). -/
theorem crossAt_zero_bar :
    (crossAt 0).BarSW (3 : Fin 7) (5 : Fin 7) ∧ (crossAt 0).BarSW (6 : Fin 7) (1 : Fin 7) ∧
      ¬ ((crossAt 0).lab 1).Plain ∧ ¬ ((crossAt 0).lab 5).Plain := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  · unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  · unfold Label.Plain; decide
  · unfold Label.Plain; decide

/-- **`crossAt a`'s barriers cannot complete** (every address): its wait 1 precedes the arrive 3
in program order, which synchronizes with the wait 5, which precedes the arrive 6, which
synchronizes with the wait 1 (`Cand.PreservedRfBar`), as in `Tests.PTX95.barCross_cycle`. The
edges do not read the address, so `crossAt_zero_bar` gives them at every address. -/
theorem crossAt_cycle (a : ℕ) :
    Relation.TransGen (crossAt a).PreservedRfBar (1 : Fin 7) (1 : Fin 7) :=
  have hb := crossAt_zero_bar
  .tail (b := (6 : Fin 7)) (.tail (b := (5 : Fin 7)) (.tail (b := (3 : Fin 7))
    (.single (.inl ⟨⟨by decide, by decide⟩, .inl hb.2.2.1⟩))
    (.inr (.inr (.inl (.inl hb.1)))))
    (.inl ⟨⟨by decide, by decide⟩, .inl hb.2.2.2⟩))
    (.inr (.inr (.inl (.inl hb.2.1))))

/-- Not every event of `crossAt a` is reached at `Cand.PreservedRfBar` (every address): its wait 1
lies on a cycle (`crossAt_cycle`). -/
theorem crossAt_not_complete (a : ℕ) :
    ¬ ∀ e : Fin 7, Replay.Reached (crossAt a).PreservedRfBar e :=
  fun h => Replay.not_reached_of_cycle (crossAt_cycle a) (h 1)

/-- The read 2 of `crossAt a` waits for the wait 1 (every address): the program-order edge is
kept, since the wait is no plain access (`crossAt_zero_bar`, whose `Label.Plain` reads no
address). -/
theorem crossAt_wait_read (a : ℕ) : (crossAt a).PreservedRfBar (1 : Fin 7) (2 : Fin 7) :=
  .inl ⟨⟨by decide, by decide⟩, .inl crossAt_zero_bar.2.2.1⟩

/-- **No replay reaches the read 2 of `crossAt a`** (every address): it waits for
the wait 1 (`crossAt_wait_read`), which lies on a cycle (`crossAt_cycle`), and reached events are
closed downwards (`Replay.Reached.of_rel`). -/
theorem crossAt_read_not_reached (a : ℕ) :
    ¬ Replay.Reached (crossAt a).PreservedRfBar (2 : Fin 7) :=
  fun h => Replay.not_reached_of_cycle (crossAt_cycle a)
    (Replay.Reached.of_rel (crossAt_wait_read a) h)

/-- **`memD`'s check at the reached events passes at `crossAt a`** (every program
with it as a candidate, key, address and launch): its one read is reached by no replay
(`crossAt_read_not_reached`), so the check reads no result of it (`memD_reachedAdmittedBy_iff`). -/
theorem crossAt_reachedAdmittedBy {P : Prog} (k₀ : Num.OpKey) (a : ℕ) {L : Launch}
    (h : P.cands L (crossAt a)) :
    (memD P k₀).ReachedAdmittedBy (MachineFloat.fN binary32) ⟨crossAt a, h⟩ :=
  (memD_reachedAdmittedBy_iff k₀ _).2 fun e he hr =>
    absurd (((kindAt_read e).1 hr) ▸ he) (crossAt_read_not_reached a)

/-! ## The pair `crossAt 0`, `crossAt 4` under the two checks -/

/-- The program whose candidates, at every launch, are `crossAt 0` and `crossAt 4`. -/
def pairP : Prog := ⟨fun _ X => X = crossAt 0 ∨ X = crossAt 4⟩

/-- **`crossAt 0` is admitted** (every key and launch): under `fN binary32`,
`resObs pairP (memD pairP k₀)` admits `crossAt 0`, every read of which returns `+0` at the exact
result `0`, through `resObs_admitsReplayedUpTo`. In R38 this name was the admission by the check
at the reached events, now `good_admitted_reach`, which this implies. -/
theorem good_admitted (k₀ : Num.OpKey) (L : Launch) :
    (resObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
      (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) :=
  resObs_admitsReplayedUpTo _ _ _ _ (crossAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl)

/-- **The wrong result is rejected** (restored by audit 118 H1; every key and
launch): under the same rules, `resObs pairP (memD pairP k₀)`, whose check reads every event,
rejects `crossAt 4`, replayed like `crossAt 0`, whose read returns the canonical NaN at the exact
result `0`. That read waits for a blocked wait, so no replay performs it
(`crossAt_read_not_reached`): `reachObs`, whose check reads the reached events only, admits
`crossAt 4` (`crossAt_four_admitted`). -/
theorem bad_rejected (k₀ : Num.OpKey) (L : Launch) :
    ¬ (resObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
      (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) :=
  fun h => absurd ((memD_admittedBy_iff k₀ _).1 h.1 2 ((kindAt_read 2).2 rfl))
    (by decide : (4 : ℕ) ≠ 0)

/-- `crossAt 0` is an execution of `Ax (PTX95 pairP (resObs pairP (memD pairP k₀)) o)` at
`fN binary32` (every key, option and launch), through `PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax`.
In R38 this name was the statement under the check at the reached events, now
`good_mem_ax_reach`. -/
theorem good_mem_ax (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨crossAt 0, .inl rfl⟩ : (ptxSpace pairP (resObs pairP (memD pairP k₀))).Exec L) ∈
      (Ax (PTX95 pairP (resObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32)).execs L :=
  (@resObs_admitsReplayedUpTo _ _).mem_ax (crossAt_allowed 0 o) (crossAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl)

/-- `crossAt 4`, allowed at every option (`crossAt_allowed`), is no execution of the same `Ax`
(restored by audit 118 H1; every key, option and launch): `resObs` rejects it
(`bad_rejected`). -/
theorem bad_not_mem_ax (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨crossAt 4, .inr rfl⟩ : (ptxSpace pairP (resObs pairP (memD pairP k₀))).Exec L) ∉
      (Ax (PTX95 pairP (resObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32)).execs L :=
  fun h => bad_rejected k₀ L (show _ ∧ _ from h).2

/-- **The transfer at `pairP`** (`PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff` at
`resObs pairP (memD pairP k₀)`; every key and option): `pairP`'s raw model at `fN binary32` does not
terminate, since `crossAt 0` passes the check, is allowed, replayed, maximal and fair, and is not
complete (`not_terminates_of_admitted` at `Tests.Handoff.ctaL`). In R38 this name was the
statement under the check at the reached events, now `pairP_not_terminates_reach`, which this implies (`not_terminates_reach_of_res`). -/
theorem pairP_not_terminates (k₀ : Num.OpKey) (o : PTXOptions) :
    ¬ Terminates (Ax (PTX95 pairP (resObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32))
      (allSpec _ (resObs pairP (memD pairP k₀))) (allPM _ (resObs pairP (memD pairP k₀))) :=
  not_terminates_of_admitted (fun N X => (memD pairP k₀).AdmittedBy N X) (L := Handoff.ctaL)
    ⟨crossAt 0, .inl rfl⟩ (crossAt_allowed 0 o) (crossAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl) (crossAt_not_complete 0)

/-- **The transfer at the wrong result, vacuous** (restored by audit 118 H1; every
key and option; `PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff` at
`resObs (prog (crossAt 4)) (memD _ k₀)`): the raw model of the program whose one candidate is
`crossAt 4` terminates at `fN binary32`, since `resObs` rejects that candidate. It is vacuous: the
model has no execution. Under `reachObs`, which admits `crossAt 4`, it does not terminate
(`crossAt_four_not_terminates`). -/
theorem bad_terminates (k₀ : Num.OpKey) (o : PTXOptions) :
    Terminates
      (Ax (PTX95 (prog (crossAt 4)) (resObs (prog (crossAt 4)) (memD _ k₀)) o)
        (MachineFloat.fN binary32))
      (allSpec _ (resObs (prog (crossAt 4)) (memD _ k₀)))
      (allPM _ (resObs (prog (crossAt 4)) (memD _ k₀))) :=
  ((@resObs_admitsReplayedUpTo _ _).terminates_iff (fun _ h => h.1)).2 ⟨trivial,
    fun _ _ X _ _ hk _ _ => by
      obtain ⟨_, rfl⟩ := X
      exact absurd ((memD_admittedBy_iff k₀ _).1 hk 2 ((kindAt_read 2).2 rfl))
        (by decide : (4 : ℕ) ≠ 0)⟩

/-- **`crossAt 4` is admitted by `reachObs`** (moved to `reachObs` by audit 118
H1; every key and launch): its one read is reached by no replay (`crossAt_read_not_reached`), so
the check at the reached events reads no result of it (`crossAt_reachedAdmittedBy`), and
`reachObs pairP (memD pairP k₀)` admits it, through `reachObs_admitsReplayedUpTo`. `resObs`
rejects it (`bad_rejected`). -/
theorem crossAt_four_admitted (k₀ : Num.OpKey) (L : Launch) :
    (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
      (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) :=
  reachObs_admitsReplayedUpTo _ _ _ _ (crossAt_reached_dep 4) (crossAt_reachedAdmittedBy k₀ 4 _)

/-- `crossAt 4` is an execution of `Ax (PTX95 pairP (reachObs pairP (memD pairP k₀)) o)` at
`fN binary32` (moved to `reachObs` by audit 118 H1; every key, option and launch),
through `PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax` at `reachObs_admitsReplayedUpTo`. Under `resObs`
it is not (`bad_not_mem_ax`). -/
theorem crossAt_four_mem_ax (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨crossAt 4, .inr rfl⟩ : (ptxSpace pairP (reachObs pairP (memD pairP k₀))).Exec L) ∈
      (Ax (PTX95 pairP (reachObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32)).execs L :=
  (@reachObs_admitsReplayedUpTo _ _).mem_ax (crossAt_allowed 4 o) (crossAt_reached_dep 4)
    (crossAt_reachedAdmittedBy k₀ 4 _)

/-- **`prog (crossAt 4)` does not terminate under `reachObs`** (moved to `reachObs`
by audit 118 H1; every key and option): its one candidate passes the check at the reached events
(`crossAt_reachedAdmittedBy`), is allowed, replayed, maximal and fair, and is not complete
(`not_terminates_of_admitted` at `Tests.Handoff.ctaL`). Under `resObs` it terminates, vacuously
(`bad_terminates`). -/
theorem crossAt_four_not_terminates (k₀ : Num.OpKey) (o : PTXOptions) :
    ¬ Terminates
      (Ax (PTX95 (prog (crossAt 4)) (reachObs (prog (crossAt 4)) (memD _ k₀)) o)
        (MachineFloat.fN binary32))
      (allSpec _ (reachObs (prog (crossAt 4)) (memD _ k₀)))
      (allPM _ (reachObs (prog (crossAt 4)) (memD _ k₀))) :=
  not_terminates_of_admitted (fun N X => (memD (prog (crossAt 4)) k₀).ReachedAdmittedBy N X)
    (L := Handoff.ctaL) ⟨crossAt 4, rfl⟩ (crossAt_allowed 4 o) (crossAt_reached_dep 4)
    (crossAt_reachedAdmittedBy k₀ 4 _) (crossAt_not_complete 4)

/-- **`crossAt 4` refutes the converse of each termination direction** (every key
and option): reached-event termination implies all-event termination (`terminates_res_of_reach`)
and all-event non-termination implies reached-event non-termination
(`not_terminates_reach_of_res`), for every program, decoding, option and rules; but at
`prog (crossAt 4)`, `memD _ k₀` and `fN binary32`, `resObs` terminates (`bad_terminates`) and
`reachObs` does not (`crossAt_four_not_terminates`), so neither converse holds at the option. -/
example (k₀ : Num.OpKey) (o : PTXOptions) :
    (¬ ∀ (P : Prog) (D : ResultDecode P) (N : NumRules),
      Terminates (Ax (PTX95 P (resObs P D) o) N) (allSpec _ (resObs P D))
        (allPM _ (resObs P D)) →
      Terminates (Ax (PTX95 P (reachObs P D) o) N) (allSpec _ (reachObs P D))
        (allPM _ (reachObs P D))) ∧
    ¬ ∀ (P : Prog) (D : ResultDecode P) (N : NumRules),
      ¬ Terminates (Ax (PTX95 P (reachObs P D) o) N) (allSpec _ (reachObs P D))
        (allPM _ (reachObs P D)) →
      ¬ Terminates (Ax (PTX95 P (resObs P D) o) N) (allSpec _ (resObs P D))
        (allPM _ (resObs P D)) :=
  ⟨fun h => crossAt_four_not_terminates k₀ o (h _ _ _ (bad_terminates k₀ o)),
    fun h => h _ _ _ (crossAt_four_not_terminates k₀ o) (bad_terminates k₀ o)⟩

/-- **`crossAt 0` is admitted by `reachObs`** (R38's `good_admitted`, with `reachObs` for R38's
`resObs`; every key and launch): `reachObs_of_resObs` at `good_admitted`. -/
theorem good_admitted_reach (k₀ : Num.OpKey) (L : Launch) :
    (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
      (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) :=
  reachObs_of_resObs (good_admitted k₀ L)

/-- `crossAt 0` is an execution of `Ax (PTX95 pairP (reachObs pairP (memD pairP k₀)) o)` at
`fN binary32` (R38's `good_mem_ax`, with `reachObs` for R38's `resObs`; every key,
option and launch), through `PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax` at
`reachObs_admitsReplayedUpTo`. -/
theorem good_mem_ax_reach (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨crossAt 0, .inl rfl⟩ : (ptxSpace pairP (reachObs pairP (memD pairP k₀))).Exec L) ∈
      (Ax (PTX95 pairP (reachObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32)).execs L :=
  (@reachObs_admitsReplayedUpTo _ _).mem_ax (crossAt_allowed 0 o) (crossAt_reached_dep 0)
    (crossAt_reachedAdmittedBy k₀ 0 _)

/-- **`pairP`'s raw model under `reachObs` does not terminate** (R38's `pairP_not_terminates`, with
`reachObs` for R38's `resObs`; every key and option): `pairP_not_terminates` through
`not_terminates_reach_of_res`. `crossAt_four_not_terminates` is the same of the other program,
`prog (crossAt 4)`. -/
theorem pairP_not_terminates_reach (k₀ : Num.OpKey) (o : PTXOptions) :
    ¬ Terminates (Ax (PTX95 pairP (reachObs pairP (memD pairP k₀)) o) (MachineFloat.fN binary32))
      (allSpec _ (reachObs pairP (memD pairP k₀))) (allPM _ (reachObs pairP (memD pairP k₀))) :=
  not_terminates_reach_of_res _ _ o _ (pairP_not_terminates k₀ o)

/-- `reachObs_of_resObs` at `crossAt 0` (`good_admitted`), and the converse failing at `crossAt 4`
(`crossAt_four_admitted`, `bad_rejected`): `reachObs pairP (memD pairP k₀)` admits strictly more
than `resObs pairP (memD pairP k₀)`. -/
example (k₀ : Num.OpKey) (L : Launch) :
    (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) ∧
      (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) ∧
      ¬ (resObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) :=
  ⟨reachObs_of_resObs (good_admitted k₀ L), crossAt_four_admitted k₀ L, bad_rejected k₀ L⟩

/-! ## A reached read before crossed barriers -/

/-- The kinds of the events of `readAt a`: the read 0, the waits 2 and 5, and the arrives 1, 3, 4
and 6. -/
def kindR (i : Fin 7) : Kind :=
  if i = 2 ∨ i = 5 then .barWait else if i = 0 then .read else .barArrive

/-- **A four-byte read before crossed barriers, at the address `a`**: the thread 0
reads four bytes at `a` (the event 0), arrives at the barrier 1 (1), waits at it (2) and arrives at
the barrier 0 (3); the thread 1 arrives at the barrier 0 (4), waits at it (5) and arrives at the
barrier 1 (6); one CTA, phase 0, the read weak, every event at the address `a`, program order
within each thread, and no reads-from, coherence, Fence-SC order or dependency. The barriers cross
as in `crossAt a` (the wait 2 needs the arrive 6, after the wait 5, which needs the arrive 3, after
the wait 2), and the read comes before them. Every label carries the address `a`, not the read's
alone, as in `crossAt a`, so that the label conditions are proved once, at `0`
(`readAt_zero_quiet`, `readAt_zero_bar`), and hold at every address: they read no address. Only
the read's address matters to the checks: `memD` gives a result to reads alone
(`memD_admittedAt_iff` reads the address of reads only), and the arrives and waits access no
memory. -/
abbrev readAt (a : ℕ) : Cand where
  E := Fin 7
  lab i :=
    { kind := kindR i, sem := .weak, scope := .cta, thread := if i.val < 4 then 0 else 1,
      cta := 0, cluster := 0, gpu := 0, proxy := none, addr := a, size := if i = 0 then 4 else 1,
      bar := if i = 1 ∨ i = 2 ∨ i = 6 then 1 else 0, phase := 0, mem := .device }
  po x y := x < y ∧ (x.val < 4 ↔ y.val < 4)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The read 0 of `readAt a` is its only read (every address). -/
theorem kindR_read : ∀ i : Fin 7, kindR i = .read ↔ i = 0 := by decide

/-- `readAt 0` has no write, no `fence.sc`, no program order between memory operations, and
program order only within a thread (`Label.SameThread`), and its threads are the events 0-3 and
4-6: the conditions of `Tests.PTX95.allowed_of_quiet` that read the labels, at the address `0`. -/
theorem readAt_zero_quiet :
    (∀ e : Fin 7, ¬ ((readAt 0).lab e).IsWrite) ∧ (∀ e : Fin 7, ¬ ((readAt 0).lab e).IsFenceSC) ∧
      (∀ x y : Fin 7, ((readAt 0).lab x).IsMem → ((readAt 0).lab y).IsMem →
        ¬ (readAt 0).po x y) ∧
      (∀ x y : Fin 7, (readAt 0).po x y → ((readAt 0).lab x).SameThread ((readAt 0).lab y)) ∧
      ∀ x y : Fin 7, ((readAt 0).lab x).SameThread ((readAt 0).lab y) →
        (x.val < 4 ↔ y.val < 4) := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · unfold Label.IsWrite; decide
  · unfold Label.IsFenceSC; decide
  · unfold Label.IsMem Label.IsRead Label.IsWrite; decide
  · unfold Label.SameThread Label.tid; decide
  · unfold Label.SameThread Label.tid; decide

/-- **`readAt a` satisfies the clauses of every option** (`Tests.PTX95.allowed_of_quiet`; every
address), as `crossAt_allowed`: the label conditions do not read the address, so
`readAt_zero_quiet` gives them at every address. -/
theorem readAt_allowed (a : ℕ) (o : PTXOptions) : (readAt a).Allowed o :=
  have hq := readAt_zero_quiet
  have hs : ∀ x y : Fin 7, ((readAt a).lab x).SameThread ((readAt a).lab y) →
      (x.val < 4 ↔ y.val < 4) := hq.2.2.2.2
  allowed_of_quiet (readAt a) hq.1 hq.2.1 (fun _ _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h) hq.2.2.1 hq.2.2.2.1
    ⟨fun x h => lt_irrefl x h.1, fun _ _ _ h h' => ⟨lt_trans h.1 h'.1, h.2.trans h'.2⟩,
      fun _ => Set.toFinite _, fun x y h => (lt_trichotomy x y).elim
        (fun h' => .inr (.inl ⟨h', hs x y h⟩)) fun h' => h'.elim .inl
          fun h' => .inr (.inr ⟨h', (hs x y h).symm⟩)⟩ o

/-- Every event of `readAt a` is reached at `Cand.PreservedRfDep` (every address): its program
order goes forward in `Fin 7`, and it has no reads-from or dependency. -/
theorem readAt_reached_dep (a : ℕ) (e : Fin 7) : Replay.Reached (readAt a).PreservedRfDep e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1.1
    · exact h.elim
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- The barrier edges of `readAt 0`'s cycle, the arrive 3 to the wait 5 at the barrier 0 and the
arrive 6 to the wait 2 at the barrier 1 (`Cand.BarSW`), and the waits 2 and 5 are no plain access
(`Label.Plain`). -/
theorem readAt_zero_bar :
    (readAt 0).BarSW (3 : Fin 7) (5 : Fin 7) ∧ (readAt 0).BarSW (6 : Fin 7) (2 : Fin 7) ∧
      ¬ ((readAt 0).lab 2).Plain ∧ ¬ ((readAt 0).lab 5).Plain := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  · unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  · unfold Label.Plain; decide
  · unfold Label.Plain; decide

/-- **`readAt a`'s barriers cannot complete** (every address): its wait 2 precedes the arrive 3 in
program order, which synchronizes with the wait 5, which precedes the arrive 6, which synchronizes
with the wait 2 (`Cand.PreservedRfBar`), as in `crossAt_cycle`. -/
theorem readAt_cycle (a : ℕ) :
    Relation.TransGen (readAt a).PreservedRfBar (2 : Fin 7) (2 : Fin 7) :=
  have hb := readAt_zero_bar
  .tail (b := (6 : Fin 7)) (.tail (b := (5 : Fin 7)) (.tail (b := (3 : Fin 7))
    (.single (.inl ⟨⟨by decide, by decide⟩, .inl hb.2.2.1⟩))
    (.inr (.inr (.inl (.inl hb.1)))))
    (.inl ⟨⟨by decide, by decide⟩, .inl hb.2.2.2⟩))
    (.inr (.inr (.inl (.inl hb.2.1))))

/-- Not every event of `readAt a` is reached at `Cand.PreservedRfBar` (every address): its wait 2
lies on a cycle (`readAt_cycle`). -/
theorem readAt_not_complete (a : ℕ) :
    ¬ ∀ e : Fin 7, Replay.Reached (readAt a).PreservedRfBar e :=
  fun h => Replay.not_reached_of_cycle (readAt_cycle a) (h 2)

/-- The read 0 of `readAt a` waits for no event (every address and event): program
order into it would come from an earlier event, it reads from none, and it is no barrier wait. -/
theorem readAt_read_no_source (a : ℕ) (e : Fin 7) : ¬ (readAt a).PreservedRfBar e (0 : Fin 7) :=
  fun h => by
    rcases h with h | ⟨_, h⟩ | h | h | h
    · exact absurd h.1.1 (Fin.not_lt_zero e)
    · exact h.elim
    · exact absurd h.wait (show ¬ kindR 0 = .barWait by decide)
    · exact h.elim
    · exact h.elim

/-- **The read 0 of `readAt a` is reached** (every address): it waits for no event
(`readAt_read_no_source`), so the set holding it alone is a cut (`reached_of_no_source`). So every
replay that ends in a maximal cut performs it (`readAt_read_mem_maxCut`;
`Replay.Reached.mem_maxCut`); a replay that stops part way need not, since the
empty set is a cut. -/
theorem readAt_read_reached (a : ℕ) : Replay.Reached (readAt a).PreservedRfBar (0 : Fin 7) :=
  reached_of_no_source (readAt_read_no_source a)

/-- **Every replay of `readAt a` that ends in a maximal cut performs its read** (every address and cut of `Cand.PreservedRfBar` that no event extends): the read waits for no event
(`readAt_read_no_source`), so every maximal cut holds it (`Replay.IsMaxCut.mem`); it is also
`Replay.Reached.mem_maxCut` at `readAt_read_reached`. -/
theorem readAt_read_mem_maxCut (a : ℕ) {s : Set (Fin 7)}
    (m : Replay.IsMaxCut (readAt a).PreservedRfBar s) : (0 : Fin 7) ∈ s :=
  m.mem fun e h => absurd h (readAt_read_no_source a e)

/-- **An event of `readAt a` is reached exactly when every maximal cut holds it** (every address and event): `Replay.reached_iff_forall_maxCut` on `Fin 7`. -/
theorem readAt_reached_iff_maxCut (a : ℕ) (e : Fin 7) :
    Replay.Reached (readAt a).PreservedRfBar e ↔
      ∀ s, Replay.IsMaxCut (readAt a).PreservedRfBar s → e ∈ s :=
  Replay.reached_iff_forall_maxCut

/-- `Replay.Reached.mem_maxCut`, `Replay.IsMaxCut.eq_reached` and `readAt_reached_iff_maxCut` at
both addresses of `pairR`: every maximal cut of `(readAt a).PreservedRfBar` holds
the read 0, which is reached, and not the wait 2, which lies on the barrier cycle
(`readAt_cycle`), and every maximal cut is the set of reached events. -/
example (a : ℕ) (ha : a = 0 ∨ a = 4) {s : Set (Fin 7)}
    (m : Replay.IsMaxCut (readAt a).PreservedRfBar s) :
    (0 : Fin 7) ∈ s ∧ (2 : Fin 7) ∉ s ∧ s = {e | Replay.Reached (readAt a).PreservedRfBar e} := by
  rcases ha with rfl | rfl <;>
  exact ⟨(readAt_read_reached _).mem_maxCut m,
    fun h => Replay.not_reached_of_cycle (readAt_cycle _) (m.cut.reached h), m.eq_reached⟩

/-- **`memD`'s check at the reached events of `readAt a`** (every program with it as
a candidate, key, address and launch): it passes exactly when `a` is `0`, since the read 0 is
reached (`readAt_read_reached`) and returns `img a`. -/
theorem readAt_reachedAdmittedBy_iff {P : Prog} (k₀ : Num.OpKey) (a : ℕ) {L : Launch}
    (h : P.cands L (readAt a)) :
    (memD P k₀).ReachedAdmittedBy (MachineFloat.fN binary32) ⟨readAt a, h⟩ ↔ a = 0 :=
  (memD_reachedAdmittedBy_iff k₀ _).trans
    ⟨fun h' => h' 0 (readAt_read_reached a) ((kindR_read 0).2 rfl), fun ha _ _ _ => ha⟩

/-- The program whose candidates, at every launch, are `readAt 0` and `readAt 4`. -/
def pairR : Prog := ⟨fun _ X => X = readAt 0 ∨ X = readAt 4⟩

/-- **The right word of a reached read is admitted** (every key and launch): under
`fN binary32`, `resObs pairR (memD pairR k₀)` admits `readAt 0`, whose one read returns `+0` at the
exact result `0`, through `resObs_admitsReplayedUpTo`; `reachObs` too (`readGood_admitted_reach`).
-/
theorem readGood_admitted (k₀ : Num.OpKey) (L : Launch) :
    (resObs pairR (memD pairR k₀)).admissible (MachineFloat.fN binary32)
      (⟨readAt 0, .inl rfl⟩ : pairR.Candidate L) :=
  resObs_admitsReplayedUpTo _ _ _ _ (readAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl)

/-- **The wrong word of a reached read is rejected by `reachObs`** (moved to
`reachObs` by audit 118 H1; every key and launch): under the same rules,
`reachObs pairR (memD pairR k₀)`, whose check reads the reached events only, rejects `readAt 4`,
replayed and blocked like `readAt 0`, whose reached read returns the canonical NaN at the exact
result `0` (`readAt_reachedAdmittedBy_iff`). -/
theorem readBad_rejected_reach (k₀ : Num.OpKey) (L : Launch) :
    ¬ (reachObs pairR (memD pairR k₀)).admissible (MachineFloat.fN binary32)
      (⟨readAt 4, .inr rfl⟩ : pairR.Candidate L) :=
  fun h => absurd ((readAt_reachedAdmittedBy_iff k₀ 4 _).1 h.1) (by decide)

/-- **The wrong word of a reached read is rejected** (every key and launch):
`resObs pairR (memD pairR k₀)` rejects `readAt 4`, since `reachObs` does
(`readBad_rejected_reach`, `reachObs_of_resObs`). -/
theorem readBad_rejected (k₀ : Num.OpKey) (L : Launch) :
    ¬ (resObs pairR (memD pairR k₀)).admissible (MachineFloat.fN binary32)
      (⟨readAt 4, .inr rfl⟩ : pairR.Candidate L) :=
  fun h => readBad_rejected_reach k₀ L (reachObs_of_resObs h)

/-- `reachObs pairR (memD pairR k₀)` admits `readAt 0` (every key and launch):
`reachObs_of_resObs` at `readGood_admitted`. -/
theorem readGood_admitted_reach (k₀ : Num.OpKey) (L : Launch) :
    (reachObs pairR (memD pairR k₀)).admissible (MachineFloat.fN binary32)
      (⟨readAt 0, .inl rfl⟩ : pairR.Candidate L) :=
  reachObs_of_resObs (readGood_admitted k₀ L)

/-- `readAt 0` is an execution of `Ax (PTX95 pairR (resObs pairR (memD pairR k₀)) o)` at
`fN binary32` (every key, option and launch), through
`PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax`. -/
theorem readGood_mem_ax (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨readAt 0, .inl rfl⟩ : (ptxSpace pairR (resObs pairR (memD pairR k₀))).Exec L) ∈
      (Ax (PTX95 pairR (resObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32)).execs L :=
  (@resObs_admitsReplayedUpTo _ _).mem_ax (readAt_allowed 0 o) (readAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl)

/-- `readAt 0` is an execution of `Ax (PTX95 pairR (reachObs pairR (memD pairR k₀)) o)` at
`fN binary32` (every key, option and launch), through
`PTX.SpaceObs.AdmitsReplayedUpTo.mem_ax` at `reachObs_admitsReplayedUpTo`. -/
theorem readGood_mem_ax_reach (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨readAt 0, .inl rfl⟩ : (ptxSpace pairR (reachObs pairR (memD pairR k₀))).Exec L) ∈
      (Ax (PTX95 pairR (reachObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32)).execs L :=
  (@reachObs_admitsReplayedUpTo _ _).mem_ax (readAt_allowed 0 o) (readAt_reached_dep 0)
    ((readAt_reachedAdmittedBy_iff k₀ 0 _).2 rfl)

/-- `readAt 4`, allowed at every option (`readAt_allowed`), is no execution of the same `Ax`
(every key, option and launch): `resObs` rejects it (`readBad_rejected`). -/
theorem readBad_not_mem_ax (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨readAt 4, .inr rfl⟩ : (ptxSpace pairR (resObs pairR (memD pairR k₀))).Exec L) ∉
      (Ax (PTX95 pairR (resObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32)).execs L :=
  fun h => readBad_rejected k₀ L (show _ ∧ _ from h).2

/-- `readAt 4` is no execution of `Ax (PTX95 pairR (reachObs pairR (memD pairR k₀)) o)` either
(every key, option and launch): `reachObs` rejects it (`readBad_rejected_reach`). -/
theorem readBad_not_mem_ax_reach (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (⟨readAt 4, .inr rfl⟩ : (ptxSpace pairR (reachObs pairR (memD pairR k₀))).Exec L) ∉
      (Ax (PTX95 pairR (reachObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32)).execs L :=
  fun h => readBad_rejected_reach k₀ L (show _ ∧ _ from h).2

/-- **The transfer at the right word** (every key and option): `pairR`'s raw model
under `resObs` at `fN binary32` does not terminate, since `readAt 0` passes the check at every
event, is allowed, replayed, maximal and fair, and is not complete (`not_terminates_of_admitted`
at `Tests.Handoff.ctaL`). -/
theorem pairR_not_terminates (k₀ : Num.OpKey) (o : PTXOptions) :
    ¬ Terminates (Ax (PTX95 pairR (resObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32))
      (allSpec _ (resObs pairR (memD pairR k₀))) (allPM _ (resObs pairR (memD pairR k₀))) :=
  not_terminates_of_admitted (fun N X => (memD pairR k₀).AdmittedBy N X) (L := Handoff.ctaL)
    ⟨readAt 0, .inl rfl⟩ (readAt_allowed 0 o) (readAt_reached_dep 0)
    ((memD_admittedBy_iff k₀ _).2 fun _ _ => rfl) (readAt_not_complete 0)

/-- **The transfer at the right word under `reachObs`** (every key and option):
`pairR`'s raw model under `reachObs` at `fN binary32` does not terminate, since `readAt 0` passes
the check at the reached events (`readAt_reachedAdmittedBy_iff`), is allowed, replayed, maximal
and fair, and is not complete (`not_terminates_of_admitted` at `Tests.Handoff.ctaL`). -/
theorem pairR_not_terminates_reach (k₀ : Num.OpKey) (o : PTXOptions) :
    ¬ Terminates (Ax (PTX95 pairR (reachObs pairR (memD pairR k₀)) o) (MachineFloat.fN binary32))
      (allSpec _ (reachObs pairR (memD pairR k₀))) (allPM _ (reachObs pairR (memD pairR k₀))) :=
  not_terminates_of_admitted (fun N X => (memD pairR k₀).ReachedAdmittedBy N X)
    (L := Handoff.ctaL) ⟨readAt 0, .inl rfl⟩ (readAt_allowed 0 o) (readAt_reached_dep 0)
    ((readAt_reachedAdmittedBy_iff k₀ 0 _).2 rfl) (readAt_not_complete 0)

/-- **`prog (readAt 4)`'s one candidate fails the check at every launch** (every key
and launch): its reached read returns the canonical NaN. -/
theorem readAt_four_rejected (k₀ : Num.OpKey) {L : Launch} (X : (prog (readAt 4)).Candidate L) :
    ¬ (memD (prog (readAt 4)) k₀).ReachedAdmittedBy (MachineFloat.fN binary32) X := by
  obtain ⟨_, rfl⟩ := X
  exact fun h => absurd ((readAt_reachedAdmittedBy_iff k₀ 4 _).1 h) (by decide)

/-- **`prog (readAt 4)`'s `Ax` under `resObs` has no execution** (every key, option
and launch): its one candidate fails the check at the reached events (`readAt_four_rejected`),
so at every event (`ResultDecode.AdmittedBy.reached`). -/
theorem readAt_four_no_exec (k₀ : Num.OpKey) (o : PTXOptions) {L : Launch}
    (X : (ptxSpace (prog (readAt 4)) (resObs (prog (readAt 4)) (memD _ k₀))).Exec L) :
    X ∉ (Ax (PTX95 (prog (readAt 4)) (resObs (prog (readAt 4)) (memD _ k₀)) o)
      (MachineFloat.fN binary32)).execs L :=
  fun h => readAt_four_rejected k₀ X (show _ ∧ _ from h).2.1.reached

/-- **`prog (readAt 4)`'s `Ax` under `reachObs` has no execution** (every key,
option and launch): its one candidate fails the check at the reached events
(`readAt_four_rejected`). -/
theorem readAt_four_no_exec_reach (k₀ : Num.OpKey) (o : PTXOptions) {L : Launch}
    (X : (ptxSpace (prog (readAt 4)) (reachObs (prog (readAt 4)) (memD _ k₀))).Exec L) :
    X ∉ (Ax (PTX95 (prog (readAt 4)) (reachObs (prog (readAt 4)) (memD _ k₀)) o)
      (MachineFloat.fN binary32)).execs L :=
  fun h => readAt_four_rejected k₀ X (show _ ∧ _ from h).2.1

/-- **The transfer at the wrong word, vacuous** (every key and option;
`PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff` at `resObs (prog (readAt 4)) (memD _ k₀)`): the
raw model of the program whose one candidate is `readAt 4` terminates at `fN binary32`, since the
check rejects that candidate (`readAt_four_rejected`). This is vacuous: the rejected candidate
leaves the program with no admitted candidate, so its `Ax` has no execution
(`readAt_four_no_exec`) and `Terminates` asks nothing of it (`terminates_of_none_admitted`). It
records the rejection, not a run that completes: `readAt 4` is allowed, replayed, maximal, fair and
not complete, as `readAt 0` is. -/
theorem readAt_four_terminates (k₀ : Num.OpKey) (o : PTXOptions) :
    Terminates
      (Ax (PTX95 (prog (readAt 4)) (resObs (prog (readAt 4)) (memD _ k₀)) o)
        (MachineFloat.fN binary32))
      (allSpec _ (resObs (prog (readAt 4)) (memD _ k₀)))
      (allPM _ (resObs (prog (readAt 4)) (memD _ k₀))) :=
  ((@resObs_admitsReplayedUpTo _ _).terminates_iff (fun _ h => h.1)).2 ⟨trivial,
    fun _ _ X _ _ hk _ _ => absurd hk.reached (readAt_four_rejected k₀ X)⟩

/-- **The transfer at the wrong word under `reachObs`, vacuous** (every key and
option; `PTX.SpaceObs.AdmitsReplayedUpTo.terminates_iff` at `reachObs_admitsReplayedUpTo`): the
raw model of `prog (readAt 4)` under `reachObs` terminates at `fN binary32`, since the check at the
reached events rejects its one candidate (`readAt_four_rejected`). This is vacuous: the program has
no admitted candidate, so its `Ax` has no execution (`readAt_four_no_exec_reach`), and
`Terminates` asks nothing of it (`terminates_of_none_admitted`). It records the rejection, not a
run that completes: `readAt 4` blocks as `readAt 0` does. `readAt_four_terminates` follows from it
(`terminates_res_of_reach`). -/
theorem readAt_four_terminates_reach (k₀ : Num.OpKey) (o : PTXOptions) :
    Terminates
      (Ax (PTX95 (prog (readAt 4)) (reachObs (prog (readAt 4)) (memD _ k₀)) o)
        (MachineFloat.fN binary32))
      (allSpec _ (reachObs (prog (readAt 4)) (memD _ k₀)))
      (allPM _ (reachObs (prog (readAt 4)) (memD _ k₀))) :=
  ((@reachObs_admitsReplayedUpTo _ _).terminates_iff (fun _ h => h.1)).2 ⟨trivial,
    fun _ _ X _ _ hk _ _ => absurd hk (readAt_four_rejected k₀ X)⟩

/-- `terminates_of_imp` and `not_terminates_of_imp` at two pairs: `resObs` and
`reachObs` at `prog (readAt 4)` (`readAt_four_terminates` from `readAt_four_terminates_reach`,
through `terminates_res_of_reach`), and GPUCoreTest/PTXSpace.lean's `numObs (prog barCross)` at
the check `(· = Handoff.N)`, which implies the check that always passes: `barCross` blocks and
passes the first at `Tests.Handoff.N` (`not_terminates_of_admitted`), so neither model
terminates. -/
example (k₀ : Num.OpKey) (o : PTXOptions) :
    Terminates
        (Ax (PTX95 (prog (readAt 4)) (resObs (prog (readAt 4)) (memD _ k₀)) o)
          (MachineFloat.fN binary32))
        (allSpec _ (resObs (prog (readAt 4)) (memD _ k₀)))
        (allPM _ (resObs (prog (readAt 4)) (memD _ k₀))) ∧
      ¬ Terminates (Ax (PTX95 (prog barCross) (numObs (prog barCross) (· = Handoff.N)) o)
          Handoff.N) (allSpec _ (numObs (prog barCross) (· = Handoff.N)))
        (allPM _ (numObs (prog barCross) (· = Handoff.N))) ∧
      ¬ Terminates (Ax (PTX95 (prog barCross) (numObs (prog barCross) fun _ => True) o)
          Handoff.N) (allSpec _ (numObs (prog barCross) fun _ => True))
        (allPM _ (numObs (prog barCross) fun _ => True)) :=
  have hn := not_terminates_of_admitted (P := prog barCross) (fun N _ => N = Handoff.N)
    (L := Handoff.ctaL) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep rfl
    barCross_not_complete
  ⟨terminates_res_of_reach _ _ o _ (readAt_four_terminates_reach k₀ o), hn,
    not_terminates_of_imp (stuckObs (prog barCross)) (ok := fun N _ => N = Handoff.N)
      (ok' := fun _ _ => True) (fun _ _ => trivial) o hn⟩

/-- `terminates_of_none_admitted` at `prog (readAt 4)` (the vacuity of `readAt_four_terminates`,
proved without the transfer) and at GPUCoreTest/PTXSpace.lean's
`numObs (prog barCross) (· ≠ Handoff.N)` at `Tests.Handoff.N`, which rejects every candidate for
the rules alone. -/
example (k₀ : Num.OpKey) (o : PTXOptions) :
    Terminates
        (Ax (PTX95 (prog (readAt 4)) (resObs (prog (readAt 4)) (memD _ k₀)) o)
          (MachineFloat.fN binary32))
        (allSpec _ (resObs (prog (readAt 4)) (memD _ k₀)))
        (allPM _ (resObs (prog (readAt 4)) (memD _ k₀))) ∧
      Terminates (Ax (PTX95 (prog barCross) (numObs (prog barCross) (· ≠ Handoff.N)) o) Handoff.N)
        (allSpec _ (numObs (prog barCross) (· ≠ Handoff.N)))
        (allPM _ (numObs (prog barCross) (· ≠ Handoff.N))) :=
  ⟨terminates_of_none_admitted trivial fun X h => readAt_four_rejected k₀ X h.1.reached,
    terminates_of_none_admitted trivial fun _ h => h.1 rfl⟩

/-- `crossAt_allowed`, `crossAt_reached_dep` and `crossAt_not_complete` at the two addresses of
`pairP`: `crossAt 0` and `crossAt 4` are both allowed at every option, replayed and not complete,
so only the numeric check of `resObs`, which reads every event, tells them apart: it admits
`crossAt 0` and rejects `crossAt 4` (`good_admitted`, `bad_rejected`). The check of `reachObs`,
which reads the reached events only, does not: it admits both (`crossAt_four_admitted`). -/
example (k₀ : Num.OpKey) (o : PTXOptions) (L : Launch) :
    (crossAt 0).Allowed o ∧ (crossAt 4).Allowed o ∧
      (∀ e, Replay.Reached (crossAt 0).PreservedRfDep e) ∧
      (∀ e, Replay.Reached (crossAt 4).PreservedRfDep e) ∧
      (¬ ∀ e : Fin 7, Replay.Reached (crossAt 0).PreservedRfBar e) ∧
      (¬ ∀ e : Fin 7, Replay.Reached (crossAt 4).PreservedRfBar e) ∧
      (resObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) ∧
      ¬ (resObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) ∧
      (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) ∧
      (reachObs pairP (memD pairP k₀)).admissible (MachineFloat.fN binary32)
        (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) :=
  ⟨crossAt_allowed 0 o, crossAt_allowed 4 o, crossAt_reached_dep 0, crossAt_reached_dep 4,
    crossAt_not_complete 0, crossAt_not_complete 4, good_admitted k₀ L, bad_rejected k₀ L,
    reachObs_of_resObs (good_admitted k₀ L), crossAt_four_admitted k₀ L⟩

/-- `maximal_fair` at the two programs `pairP` and `prog (crossAt 4)`, `crossAt_cycle` at the
addresses `0` and `4`, `img_admits_iff` at the addresses `0` and `4` (the rule `exact` admits
`img 0` at the exact result `0` and rejects `img 4`), and `memD_word` at the read `2` of each
candidate of `pairP`. -/
example (k₀ : Num.OpKey) {L : Launch}
    (X : (ptxSpace pairP (resObs pairP (memD pairP k₀))).Exec L)
    (Y : (ptxSpace (prog (crossAt 4))
      (resObs (prog (crossAt 4)) (memD (prog (crossAt 4)) k₀))).Exec L) :
    (ExecSpace.Exec.Maximal (S := ptxSpace pairP (resObs pairP (memD pairP k₀))) (L := L) X ∧
        (allPM _ (resObs pairP (memD pairP k₀))).Fair X) ∧
      (ExecSpace.Exec.Maximal
          (S := ptxSpace (prog (crossAt 4))
            (resObs (prog (crossAt 4)) (memD (prog (crossAt 4)) k₀)))
          (L := L) Y ∧
        (allPM _ (resObs (prog (crossAt 4)) (memD (prog (crossAt 4)) k₀))).Fair Y) ∧
      Relation.TransGen (crossAt 0).PreservedRfBar (1 : Fin 7) (1 : Fin 7) ∧
      Relation.TransGen (crossAt 4).PreservedRfBar (1 : Fin 7) (1 : Fin 7) ∧
      (Num.NumRule.exact : Num.NumRule binary32).AdmitsOver (.real 0) (img 0) ∧
      ¬ (Num.NumRule.exact : Num.NumRule binary32).AdmitsOver (.real 0) (img 4) ∧
      (memD pairP k₀).word (⟨crossAt 0, .inl rfl⟩ : pairP.Candidate L) (2 : Fin 7) binary32 =
        some (img 0) ∧
      (memD pairP k₀).word (⟨crossAt 4, .inr rfl⟩ : pairP.Candidate L) (2 : Fin 7) binary32 =
        some (img 4) :=
  ⟨maximal_fair _ _ X, maximal_fair _ _ Y, crossAt_cycle 0, crossAt_cycle 4,
    (img_admits_iff 0).2 rfl, fun h => absurd ((img_admits_iff 4).1 h) (by decide),
    memD_word _ _ _ _, memD_word _ _ _ _⟩

/-- The two readings of audit 117 H1 at both addresses: no replay reaches the read of `crossAt 0`
or of `crossAt 4` (`crossAt_read_not_reached`), the read of `readAt 0` and of `readAt 4` is
reached (`readAt_read_reached`), so every replay that ends in a maximal cut performs it
(`readAt_read_mem_maxCut`), and `readAt 0`
and `readAt 4` are both allowed at every option, replayed and not complete, so under each observer
only the word of their one read, which is reached, tells them apart (`readGood_admitted`,
`readBad_rejected`, `readGood_admitted_reach`, `readBad_rejected_reach`);
`reached_of_no_source` also at `0` under `<` on `ℕ`, and `ResultDecode.AdmittedAt.mono` from the
reached events of `readAt 0` to its read. -/
example (k₀ : Num.OpKey) (o : PTXOptions) {L : Launch} :
    ¬ Replay.Reached (crossAt 0).PreservedRfBar (2 : Fin 7) ∧
      ¬ Replay.Reached (crossAt 4).PreservedRfBar (2 : Fin 7) ∧
      Replay.Reached (readAt 0).PreservedRfBar (0 : Fin 7) ∧
      Replay.Reached (readAt 4).PreservedRfBar (0 : Fin 7) ∧
      (readAt 0).Allowed o ∧ (readAt 4).Allowed o ∧
      (∀ e, Replay.Reached (readAt 0).PreservedRfDep e) ∧
      (∀ e, Replay.Reached (readAt 4).PreservedRfDep e) ∧
      (¬ ∀ e : Fin 7, Replay.Reached (readAt 0).PreservedRfBar e) ∧
      (¬ ∀ e : Fin 7, Replay.Reached (readAt 4).PreservedRfBar e) ∧
      Replay.Reached (fun a b : ℕ => a < b) 0 ∧
      (memD pairR k₀).AdmittedAt (MachineFloat.fN binary32)
        (⟨readAt 0, .inl rfl⟩ : pairR.Candidate L) (· = (0 : Fin 7)) :=
  ⟨crossAt_read_not_reached 0, crossAt_read_not_reached 4, readAt_read_reached 0,
    readAt_read_reached 4, readAt_allowed 0 o, readAt_allowed 4 o, readAt_reached_dep 0,
    readAt_reached_dep 4, readAt_not_complete 0, readAt_not_complete 4,
    reached_of_no_source fun e => Nat.not_lt_zero e,
    ((readAt_reachedAdmittedBy_iff k₀ 0 _).2 rfl).mono fun _ he => he ▸ readAt_read_reached 0⟩

/-- Audit 118 M1 at both addresses of `pairR`: the empty set is a cut of
`(readAt a).PreservedRfBar` (a replay that performs nothing) without the read, so it is no maximal
cut; with the read added it is a cut (`Replay.IsCut.insert`); every cut lies in a maximal one
(`Replay.IsCut.exists_maxCut`, on `Fin 7`), and every maximal one holds the read
(`readAt_read_mem_maxCut`, `Replay.IsMaxCut.mem`). -/
example :
    ((0 : Fin 7) ∉ (∅ : Set (Fin 7)) ∧ Replay.IsCut (readAt 0).PreservedRfBar ∅ ∧
        Replay.IsCut (readAt 0).PreservedRfBar (insert (0 : Fin 7) ∅) ∧
        ¬ Replay.IsMaxCut (readAt 0).PreservedRfBar ∅ ∧
        ∃ s, Replay.IsMaxCut (readAt 0).PreservedRfBar s ∧ (0 : Fin 7) ∈ s) ∧
      ((0 : Fin 7) ∉ (∅ : Set (Fin 7)) ∧ Replay.IsCut (readAt 4).PreservedRfBar ∅ ∧
        Replay.IsCut (readAt 4).PreservedRfBar (insert (0 : Fin 7) ∅) ∧
        ¬ Replay.IsMaxCut (readAt 4).PreservedRfBar ∅ ∧
        ∃ s, Replay.IsMaxCut (readAt 4).PreservedRfBar s ∧ (0 : Fin 7) ∈ s) := by
  have h : ∀ a, (0 : Fin 7) ∉ (∅ : Set (Fin 7)) ∧ Replay.IsCut (readAt a).PreservedRfBar ∅ ∧
      Replay.IsCut (readAt a).PreservedRfBar (insert (0 : Fin 7) ∅) ∧
      ¬ Replay.IsMaxCut (readAt a).PreservedRfBar ∅ ∧
      ∃ s, Replay.IsMaxCut (readAt a).PreservedRfBar s ∧ (0 : Fin 7) ∈ s := fun a =>
    have c : Replay.IsCut (readAt a).PreservedRfBar ∅ :=
      ⟨Set.finite_empty, fun _ _ _ h => h.elim, fun _ h => h.elim⟩
    let ⟨s, _, m⟩ := c.exists_maxCut
    ⟨Set.notMem_empty _, c, c.insert fun e h => absurd h (readAt_read_no_source a e),
      fun m => Set.notMem_empty _ (readAt_read_mem_maxCut a m), s, m, readAt_read_mem_maxCut a m⟩
  exact ⟨h 0, h 4⟩

end GPUCore.Tests.PTXNumAdmit
