module

public import GPUCoreTest.PTXReplay
public import GPUCore.PTXSpace

/-!
# Same-block hand-offs of one atomic object, and round 109's replay relation

Tests of GPUCore/PTXSpace.lean; each general theorem at two instances.

* Audit 111 H1: `ptxSpace`'s store and read of a word access exactly the word's bytes
  (`PTX.SpaceObs.wordByte`), so a hand-off is a store and a read of one atomic object
  (`PTX.ptxSpace_blockHandoff_bytes`). Rejected: `dj` (a four-byte store at 0 and a four-byte read
  at 4, of the word of bytes 0..7, scratch/s113/m/verify/R111-H1.lean's example), `lb` at the
  word of bytes 0 and 1 (a one-byte write of byte 0 and a one-byte read of byte 1), and `pw`
  (partial width: a four-byte store at 0 and a two-byte read at 0 of the word of bytes 0..3).
  Accepted: `fw`, a four-byte store and a four-byte read at 0 of that word.
* Audit 110 M3: round 109's relation `PTX.Cand.PreservedRfSW` reaches every event of the valid
  interleavings `bw` (whose wait its own exit holds at the tip's relation, which reaches none of
  its events) and `bar2` (`PTX.Interleaving.reached_preservedRfSW`), and of `lb` at its rank
  (`PTX.Cand.PreservedRfSW.reached_of_reached`).
* Audit 110 H2: admission reads `PTX.Cand.PreservedRfDep`, the causal waits without the barrier
  needs, so under `stuckObs` the crossed barriers `barCross` are an execution that hangs, at
  `Tests.Handoff.ctaL`, whose threads it covers (`barCross_covers_ctaL`), for `Ax`
  (`barCross_hangs`, `barCross_cert`) and for `Hw` (`barCross_hangs_hw`, `barCross_cert_hw`), and
  scratch/s113/m/verify/R110-H2.lean's `barCross_terminates_iff`, which reduced `Terminates` to
  `noKill` for every observer, no longer holds, for `Ax` (`barCross_not_terminates`) and for `Hw`
  (`barCross_not_terminates_hw`), proved separately; their conjunction
  `barCross_terminates_iff_fails`, deleted by audit 114 H2 b, is restored as a corollary
 .
* Audit 114 H2 c and d: `stuckObs P` admits every replayed candidate
  (`stuckObs_admitsReplayed`, `PTX.SpaceObs.AdmitsReplayed`), `Tests.PTX95.obs (prog barCross)`
  does not (`obs_not_admitsReplayed'`), and the termination transfers
  (`PTX.SpaceObs.AdmitsReplayed.terminates_iff`, `complete_of_terminates_hw`) at `barCross`;
  admission excludes the cycles of `PTX.Cand.PreservedRfDep` (`selfDep`, `lbAcq`) and not causality
  cycles (`barCross`).
* Audit 115 M5: `numObs P ok` admits every replayed candidate up to the numeric check `ok`
  (`numObs_admitsReplayedUpTo`, `PTX.SpaceObs.AdmitsReplayedUpTo`), and at `· ≠ Handoff.N` lacks
  `PTX.SpaceObs.AdmitsReplayed` (`numObs_not_admitsReplayed`); the general transfers at `barCross`
  and `lb`, and at `stuckObs` through `PTX.SpaceObs.AdmitsReplayed.upTo`.
* Audit 114 M2: `Tests.PTX95.obs` and `Tests.Handoff.obs` replay at `PTX.Cand.PreservedRfBar`
  (`obs_replaysBar`, `handoff_obs_replaysBar`, `PTX.SpaceObs.ReplaysBar`), `stuckObs` does not
  (`stuckObs_not_replaysBar`), and bd1594a7's readings under it at two instances each.
* Audit 114 M3: `uniform_not_storesWord`, a write of other bytes does not store the word `true`
  of `wordObs` (`PTX.Cand.StoresWord`), though the reading before the fix held.
* Audit 110 M1: `PTX.Cand.arrive_or_exit_of_coversThreads` at `bar2` and `ex1`; `one_regression`,
  the verify step's one-thread candidate `one` (scratch/s114/a/verify/R110-M1.lean) at
  `Tests.Handoff.ctaL`: its wait is reached, and the CTA's second thread, a participant of the
  launch (`Launch.threads`), neither arrives nor exits, so `one` does not cover the launch
  (`PTX.Cand.CoversThreads`) and the theorem's conclusion fails without that premise.
-/

public section

namespace GPUCore.Tests.PTXSpace

open PTX GPUCore.Tests.PTX95 GPUCore.Tests.PTXOrder GPUCore.Tests.PTXReplay

/-! ## Audit 111 H1: one atomic object -/

/-- Two threads of CTA 0: thread 0 writes the four bytes from 0, and thread 1 reads `n` bytes from
`a`; relaxed, GPU scope, device memory; no program order, reads-from, coherence or dependency. -/
abbrev two (a n : ℕ) : Cand where
  E := Fin 2
  lab i :=
    { kind := if i.val = 0 then .write else .read, sem := .relaxed, scope := .gpu,
      thread := i.val, cta := 0, cluster := 0, gpu := 0, proxy := none,
      addr := if i.val = 0 then 0 else a, size := if i.val = 0 then 4 else n, bar := 0,
      phase := 0, mem := .device }
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The finding's example: a four-byte store at 0 and a four-byte read at 4. -/
abbrev dj : Cand := two 4 4

/-- Partial width: a four-byte store at 0 and a two-byte read at 0. -/
abbrev pw : Cand := two 0 2

/-- Full width: a four-byte store and a four-byte read at 0. -/
abbrev fw : Cand := two 0 4

/-- No event of `two a n` is a barrier arrive or a barrier wait. -/
theorem two_not_bar (a n : ℕ) (e : Fin 2) :
    ((two a n).lab e).kind ≠ .barArrive ∧ ((two a n).lab e).kind ≠ .barWait := by
  show (if e.val = 0 then Kind.write else Kind.read) ≠ _ ∧
    (if e.val = 0 then Kind.write else Kind.read) ≠ _
  split <;> decide

/-- Every event of `two a n` is reached: `Cand.PreservedRfBar` has no edge in it. -/
theorem two_reached (a n : ℕ) (e : Fin 2) : Replay.Reached (two a n).PreservedRfBar e :=
  Replay.reached_of_time (fun _ => 0) (fun _ b h => by
    rcases h with h | ⟨_, h⟩ | h | h | h
    · exact h.1.elim
    · exact h.elim
    · exact absurd h.wait (two_not_bar a n b).2
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- The observations of `prog X` with every thread a device thread and the bytes below `m` one
word. -/
abbrev wobsN (X : Cand) (m : ℕ) : SpaceObs (prog X) :=
  { obs (prog X) with device := fun _ => True, wordByte := fun _ ℓ => ℓ < m }

/-- No event of `dj` accesses exactly the bytes `0..7`. -/
theorem dj_not_word : ∀ e : Fin 2, ¬ ∀ ℓ, ℓ < 8 ↔ (dj.lab e).Byte ℓ := by
  intro e h
  have h0 := (h 0).1 (by decide)
  have h7 := (h 7).1 (by decide)
  revert h0 h7
  unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite
  fin_cases e <;> decide

/-- **Audit 111 H1's regression on the finding's example** (every launch): the store at 0 and
the read at 4 of the word of bytes `0..7` are no `BlockHandoff`; before, they were one
(scratch/s113/m/verify/R111-H1.lean, `dj_handoff_disjoint`). -/
theorem dj_not_handoff (L : Launch) :
    ¬ ExecSpace.Exec.BlockHandoff (S := ptxSpace (prog dj) (wobsN dj 8)) (L := L)
      (⟨dj, rfl⟩ : (ptxSpace (prog dj) (wobsN dj 8)).Exec L) () :=
  fun ⟨s, _, _, _, _, _, _, _, _, _, hs, _⟩ => dj_not_word s hs.2.2.2

/-- No event of `lb` accesses exactly the bytes 0 and 1: each accesses one byte (`lb_byte`). -/
theorem lb_not_word : ∀ e : Fin 4, ¬ ∀ ℓ, ℓ < 2 ↔ (lb.lab e).Byte ℓ := fun _ h =>
  absurd ((lb_byte ((h 0).1 (by decide))).trans (lb_byte ((h 1).1 (by decide))).symm)
    (by decide)

/-- `dobs` with the bytes 0 and 1 one word. -/
abbrev lbObs : SpaceObs (prog lb) := { dobs with wordByte := fun _ ℓ => ℓ < 2 }

/-- **Audit 111 H1's regression on `lb`** (every launch): thread `(0,0,0,0)`'s write of byte 0
and its read of byte 1 are no `BlockHandoff` of the word of bytes 0 and 1; before, they were one
(scratch/s113/m/verify/R111-H1.lean, `lb_handoff_disjoint`). -/
theorem lb_not_handoff (L : Launch) :
    ¬ ExecSpace.Exec.BlockHandoff (S := ptxSpace (prog lb) lbObs) (L := L)
      (⟨lb, rfl⟩ : (ptxSpace (prog lb) lbObs).Exec L) () :=
  fun ⟨s, _, _, _, _, _, _, _, _, _, hs, _⟩ => lb_not_word s hs.2.2.2

/-- The one read of `pw` does not access exactly the bytes `0..3`: it reads two. -/
theorem pw_read_not_word : ∀ e : Fin 2, (pw.lab e).IsRead → ¬ ∀ ℓ, ℓ < 4 ↔ (pw.lab e).Byte ℓ := by
  intro e hr h
  have h3 := (h 3).1 (by decide)
  revert hr h3
  unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite
  fin_cases e <;> decide

/-- **Audit 111 H1's partial-width rejection** (every launch): a four-byte store at 0 and a
two-byte read at 0 of the word of bytes `0..3` are no `BlockHandoff`. -/
theorem pw_not_handoff (L : Launch) :
    ¬ ExecSpace.Exec.BlockHandoff (S := ptxSpace (prog pw) (wobsN pw 4)) (L := L)
      (⟨pw, rfl⟩ : (ptxSpace (prog pw) (wobsN pw 4)).Exec L) () :=
  fun ⟨_, w, _, _, _, _, _, _, _, _, _, hw, _⟩ => pw_read_not_word w hw.1 hw.2.2.2

/-- Both events of `fw` access exactly the bytes `0..3`. -/
theorem fw_word : ∀ e : Fin 2, ∀ ℓ, ℓ < 4 ↔ (fw.lab e).Byte ℓ := by
  intro e ℓ
  unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite
  fin_cases e <;> simp

/-- **The full-width hand-off qualifies** (every launch): the four-byte store and the four-byte
read at 0 of the word of bytes `0..3`, by threads `(0,0,0,0)` and `(0,0,0,1)` of one CTA, are a
`BlockHandoff`. -/
theorem fw_handoff (L : Launch) :
    ExecSpace.Exec.BlockHandoff (S := ptxSpace (prog fw) (wobsN fw 4)) (L := L)
      (⟨fw, rfl⟩ : (ptxSpace (prog fw) (wobsN fw 4)).Exec L) () := by
  have hw : (fw.lab 0).IsWrite ∧ (fw.lab 0).DeviceAtomic := by
    unfold Label.DeviceAtomic Label.Strong Label.IsWrite; decide
  have hr : (fw.lab 1).IsRead ∧ (fw.lab 1).DeviceAtomic := by
    unfold Label.DeviceAtomic Label.Strong Label.IsRead; decide
  exact ⟨(0 : Fin 2), (1 : Fin 2), ((0, 0, 0, 0) : ℕ × ℕ × ℕ × ℕ),
    ((0, 0, 0, 1) : ℕ × ℕ × ℕ × ℕ), two_reached 0 4 0, two_reached 0 4 1, rfl, rfl, trivial,
    trivial, ⟨hw.1, hw.2, ⟨0, show 0 < 4 by decide⟩, fw_word 0⟩,
    ⟨hr.1, hr.2, ⟨0, show 0 < 4 by decide⟩, fw_word 1⟩, rfl⟩

/-- `ptxSpace_blockHandoff_bytes` at `fw_handoff`: the hand-off's store and read access the same
bytes. -/
example (L : Launch) : ∃ s w : Fin 2, (fw.lab s).IsWrite ∧ (fw.lab w).IsRead ∧
    ∀ ℓ, (fw.lab s).Byte ℓ ↔ (fw.lab w).Byte ℓ :=
  let ⟨s, w, _, _, hs, hw, _, _, _, h⟩ := ptxSpace_blockHandoff_bytes (fw_handoff L)
  ⟨s, w, hs, hw, h⟩

/-- `ptxSpace_blockHandoff_bytes` at `dj`, contrapositively: its write and its read access
different bytes, so no observations make them a hand-off, whatever the word's bytes. -/
example (O : SpaceObs (prog dj)) (L : Launch) (x : O.Word) :
    ¬ ExecSpace.Exec.BlockHandoff (S := ptxSpace (prog dj) O) (L := L)
      (⟨dj, rfl⟩ : (ptxSpace (prog dj) O).Exec L) x := fun h => by
  obtain ⟨s, w, -, -, hs, hw, -, -, -, h⟩ := ptxSpace_blockHandoff_bytes h
  have key : ∀ s w : Fin 2, (dj.lab s).IsWrite → (dj.lab w).IsRead →
      ((dj.lab s).Byte 0 ↔ (dj.lab w).Byte 0) → False := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  exact key s w hs hw (h 0)

/-! ## Audit 110 M3: round 109's replay relation -/

/-- **`Interleaving.reached_preservedRfSW` at `bw`**: every event of `bw` is reached at shift
109's relation, and none at the tip's (`bw_not_reached`). -/
example : (∀ e, Replay.Reached bw.toCand.PreservedRfSW e) ∧
    ∀ e, ¬ Replay.Reached bw.toCand.PreservedRfBar e :=
  ⟨bw.reached_preservedRfSW bw_valid, bw_not_reached⟩

/-- `Interleaving.reached_preservedRfSW` at `bar2`, whose two threads both arrive. -/
example (e : Fin 6) : Replay.Reached bar2.toCand.PreservedRfSW e :=
  bar2.reached_preservedRfSW bar2_valid e

/-- `Cand.PreservedRfSW.reached_of_order` at `bw`'s trace order. -/
example (e : Fin 2) : Replay.Reached bw.toCand.PreservedRfSW e :=
  Cand.PreservedRfSW.reached_of_order (X := bw.toCand) (fun e => e.val) (fun _ _ h => h.1)
    (fun _ _ _ h => h.1) (fun a b h => bw_valid.2.2 a b h) (fun _ => Set.toFinite _) e

/-- `Cand.PreservedRfSW.reached_of_order` at `two 4 4`, which has no edge. -/
example (e : Fin 2) : Replay.Reached (two 4 4).PreservedRfSW e :=
  Cand.PreservedRfSW.reached_of_order (X := two 4 4) (fun _ => 0) (fun _ _ h => h.elim)
    (fun _ _ _ h => h.elim) (fun a _ h => absurd h.1 (two_not_bar 4 4 a).1)
    (fun _ => Set.toFinite _) e

/-- `Cand.PreservedRfSW.reached_of_reached` at `lb` (`lb_reached`) and at `bar2`
(`bar2_reached`). -/
example : (∀ e, Replay.Reached lb.PreservedRfSW e) ∧
    ∀ e, Replay.Reached bar2.toCand.PreservedRfSW e :=
  ⟨fun e => Cand.PreservedRfSW.reached_of_reached (lb_reached e),
    fun e => Cand.PreservedRfSW.reached_of_reached (bar2_reached e)⟩

/-! ## Audit 110 H2: crossed barriers block -/

/-- `Tests.PTX95.obs` with audit 110 H2's admission: it admits the candidates every event of which
is reached at `Cand.PreservedRfDep`, calls a candidate complete when every event is reached at
`Cand.PreservedRfBar`, and every thread blocked. -/
abbrev stuckObs (P : Prog) : SpaceObs P :=
  { obs P with
    admissible := fun _ X => ∀ e, Replay.Reached X.1.PreservedRfDep e
    replayed_of_admissible := fun h => h
    complete := fun X => ∀ e, Replay.Reached X.1.PreservedRfBar e
    blocked := fun _ _ => True }

/-- The spec admitting every launch, with postcondition `True`, not every wait blocking, and the
step bound `0`. -/
abbrev allSpec (P : Prog) (O : SpaceObs P) : Spec (ptxSpace P O) :=
  { admits := Set.univ, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- The progress model guaranteeing every thread, with no kick, no minimal progress, no fair
memory, no kill and no other environment premise. -/
abbrev allPM (P : Prog) (O : SpaceObs P) : ProgressModel (ptxSpace P O) :=
  { guaranteed := fun _ _ _ _ => True, kick := fun _ _ => False, minimal := false,
    memFair := fun _ _ => False, env := { noKill := True, Holds := fun _ => True },
    admission := .kick }

/-- Every event of `barCross` is reached at `Cand.PreservedRfDep`: its program order goes forward
in `Fin 7`, and it has no reads-from or dependency. -/
theorem barCross_reached_dep (e : Fin 7) : Replay.Reached barCross.PreservedRfDep e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1.1
    · exact h.elim
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- Not every event of `barCross` is reached at `Cand.PreservedRfBar`: its wait 1 lies on a cycle
with the crossed arrives (`Tests.PTX95.barCross_cycle`). -/
theorem barCross_not_complete : ¬ ∀ e : Fin 7, Replay.Reached barCross.PreservedRfBar e :=
  fun h => Replay.not_reached_of_cycle barCross_cycle (h 1)

/-- **`barCross` covers the threads of `Tests.Handoff.ctaL`** (`Cand.CoversThreads`): the launch's one CTA has the two threads `(0,0,0,0)` and `(0,0,0,1)`, those
of `barCross` (events 0 and 4), so the hang below is at a launch whose participants are the
candidate's. `barCross` does not cover `Tests.Handoff.twoL`'s, whose second thread is in CTA 1
(scratch/s115/a/verify/R114-H2.lean's `a_twoL`), the launch of the hang before. -/
theorem barCross_covers_ctaL : barCross.CoversThreads Handoff.ctaL.threads := by
  rintro _ ⟨i, hi, rfl⟩
  have hi : i < 2 := hi
  interval_cases i
  · exact ⟨0, by decide⟩
  · exact ⟨4, by decide⟩

/-- `barCross` is maximal under `stuckObs` (every thread blocked) and fair under `allPM`, at every
launch. -/
theorem barCross_maximal_fair (L : Launch) :
    ExecSpace.Exec.Maximal (S := ptxSpace (prog barCross) (stuckObs (prog barCross))) (L := L)
      ⟨barCross, rfl⟩ ∧
      (allPM _ (stuckObs (prog barCross))).Fair
        (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (stuckObs (prog barCross))).Exec L) :=
  ⟨Or.inr (Or.inr fun _ h => h.2.2.2 trivial),
    And.intro (fun h => h.elim) (fun _ => ⟨fun _ _ => .inr (.inr trivial), fun _ h => h.elim,
      fun h => absurd h (by decide), fun _ h => h.elim, trivial⟩)⟩

/-- `barCross` is an execution of `Ax (PTX95 (prog barCross) stuckObs o) N` at every option,
numeric rules and launch (`Tests.PTX95.barCross_allowed`, `barCross_reached_dep`). -/
theorem barCross_mem_ax (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (stuckObs (prog barCross))).Exec L) ∈
      (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N).execs L :=
  (⟨barCross_allowed o, barCross_reached_dep⟩ : _ ∧ _)

/-- **The hang certificate of `barCross` at `Tests.Handoff.ctaL`** (every numeric
rules): under `stuckObs`, `allSpec` and `allPM` the one execution `barCross` of the raw models at
the launch whose one CTA holds its two threads (`barCross_covers_ctaL`) is maximal, fair, not
complete (`barCross_not_complete`) and not killed. -/
def barCross_cert (N : NumRules) :
    HangCert (fun o => Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) where
  L := Handoff.ctaL
  admits := Set.mem_univ _
  X := ⟨barCross, rfl⟩
  execs o _ := barCross_mem_ax o N _
  maximal := (barCross_maximal_fair _).1
  fair := (barCross_maximal_fair _).2
  not_complete := barCross_not_complete
  not_killed := id

/-- The same certificate for the hardware models (every numeric rules): the execution is one of
`Hw` (`Ax_sub_Hw`, `PTX95.survivorsRaw`). -/
def barCross_cert_hw (N : NumRules) :
    HangCert (fun o => Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) :=
  { barCross_cert N with
    execs := fun o ho => Ax_sub_Hw PTX95.survivorsRaw ((barCross_cert N).execs o ho) }

/-- **Audit 110 H2's regression: crossed barriers hang** (every option and numeric rules), at
`Tests.Handoff.ctaL` (before, at `Tests.Handoff.twoL`, whose threads `barCross`
does not cover): under `stuckObs` the candidate `barCross` is an execution of
`Ax (PTX95 (prog barCross) stuckObs o) N` (`barCross_mem_ax`), maximal and fair under `allPM`
(every thread blocked), not killed, and not complete (`barCross_not_complete`). Before audit 110
H2, no observer admitted it, so `Ax` and `Hw` had no execution
(scratch/s113/m/verify/R110-H2.lean's `barCross_execs_empty`). -/
theorem barCross_hangs (o : PTXOptions) (N : NumRules) :
    Hangs (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) :=
  ⟨Handoff.ctaL, Set.mem_univ _, ⟨barCross, rfl⟩, barCross_mem_ax o N _,
    (barCross_maximal_fair _).1, (barCross_maximal_fair _).2, barCross_not_complete, id⟩

/-- **Crossed barriers hang on hardware** (every option and numeric rules), at
`Tests.Handoff.ctaL`: the execution of `barCross_hangs` is one of `Hw` (`Hangs.hw`,
`PTX95.survivorsRaw`). -/
theorem barCross_hangs_hw (o : PTXOptions) (N : NumRules) :
    Hangs (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) :=
  (barCross_hangs o N).hw PTX95.survivorsRaw

/-- `HangCert.hangs` at `barCross_cert` and `barCross_cert_hw`: the hang at every top. -/
example (N : NumRules) : ∀ o ∈ PTXOptions.tops,
    Hangs (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
        (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) ∧
      Hangs (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
        (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) :=
  fun _ ho => ⟨(barCross_cert N).hangs ho, (barCross_cert_hw N).hangs ho⟩

/-- **Audit 110 H2's negative fixture for `Ax`: `barCross_terminates_iff` no longer holds**
(every option and numeric rules): under `stuckObs`, `allSpec` and `allPM`, which
excludes kills, the raw model does not terminate (`barCross_hangs`, `Hangs.not_terminates`), so
`Terminates` is not `noKill`. At the tip of round 113 it was, for every observer, contract, numeric
rules, spec and progress model (scratch/s113/m/verify/R110-H2.lean). Before audit 114 H2 this and
`barCross_not_terminates_hw` were one negated conjunction, proved from this half alone. -/
theorem barCross_not_terminates (o : PTXOptions) (N : NumRules) :
    ¬ (Terminates (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
          (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) ↔
        (allPM _ (stuckObs (prog barCross))).env.noKill) :=
  fun h => (barCross_hangs o N).not_terminates (h.2 trivial)

/-- **Audit 110 H2's negative fixture for `Hw`** (every option and numeric
rules): the hardware model does not terminate either (`barCross_hangs_hw`), so its `Terminates` is
not `noKill`. -/
theorem barCross_not_terminates_hw (o : PTXOptions) (N : NumRules) :
    ¬ (Terminates (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
          (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) ↔
        (allPM _ (stuckObs (prog barCross))).env.noKill) :=
  fun h => (barCross_hangs_hw o N).not_terminates (h.2 trivial)

/-- **Audit 110 H2's negative fixture, for `Ax` and `Hw` together** (every option and numeric
rules), at its statement before audit 114 H2 b, restored by audit 115 M4 as a corollary of
`barCross_not_terminates`: the conjunction of the two equivalences fails since its `Ax` half does. -/
theorem barCross_terminates_iff_fails (o : PTXOptions) (N : NumRules) :
    ¬ ((Terminates (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
          (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) ↔
        (allPM _ (stuckObs (prog barCross))).env.noKill) ∧
      (Terminates (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
          (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) ↔
        (allPM _ (stuckObs (prog barCross))).env.noKill)) :=
  fun h => barCross_not_terminates o N h.1

/-! ## Audit 114 H2 c: observers that admit every replayed candidate -/

/-- **`stuckObs P` admits every replayed candidate** (`SpaceObs.AdmitsReplayed`), for every
program `P`: its admission is replay at `Cand.PreservedRfDep`. -/
theorem stuckObs_admitsReplayed (P : Prog) : (stuckObs P).AdmitsReplayed :=
  fun _ _ h => h

/-- **`Tests.PTX95.obs (prog barCross)` does not** (at every numeric rules and launch): it admits
only candidates every event of which is reached at `Cand.PreservedRfBar`, and `barCross`, replayed
at `Cand.PreservedRfDep` (`barCross_reached_dep`), is not (`barCross_not_complete`). So its raw
model terminates vacuously (R114-H2.lean's `c_obs_terminates`), and the transfer
`SpaceObs.AdmitsReplayed.terminates_iff` does not apply to it. -/
theorem obs_not_admitsReplayed (N : NumRules) (L : Launch) :
    ¬ ∀ X : (prog barCross).Candidate L,
      (∀ e, Replay.Reached X.1.PreservedRfDep e) → (obs (prog barCross)).admissible N X :=
  fun h => barCross_not_complete (h ⟨barCross, rfl⟩ barCross_reached_dep)

/-- `Tests.PTX95.obs (prog barCross)` lacks `SpaceObs.AdmitsReplayed`
(`obs_not_admitsReplayed` at `Tests.Handoff.N` and `ctaL`). -/
theorem obs_not_admitsReplayed' : ¬ (obs (prog barCross)).AdmitsReplayed :=
  fun h => obs_not_admitsReplayed Handoff.N Handoff.ctaL fun X => h Handoff.N X

/-- `SpaceObs.AdmitsReplayed.mem_ax_iff` at `stuckObs (prog barCross)`: `barCross` is an execution
of `Ax` at every option (`barCross_allowed`, `barCross_reached_dep`). -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (stuckObs (prog barCross))).Exec L) ∈
      (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N).execs L :=
  (@stuckObs_admitsReplayed _).mem_ax_iff.2 ⟨barCross_allowed o, barCross_reached_dep⟩

/-- `SpaceObs.AdmitsReplayed.mem_ax_iff` at `stuckObs (prog lb)`: `lb` is an execution of `Ax` at
every option (`lb_allowed`) whose events are reached (`lb_reached`). -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨lb, rfl⟩ : (ptxSpace (prog lb) (stuckObs (prog lb))).Exec L) ∈
      (Ax (PTX95 (prog lb) (stuckObs (prog lb)) o) N).execs L :=
  (@stuckObs_admitsReplayed _).mem_ax_iff.2
    ⟨lb_allowed o, fun e => (lb_reached e).mono fun _ _ => Cand.PreservedRfDep.le⟩

/-- **The termination transfer at `barCross`, for `Ax`** (`SpaceObs.AdmitsReplayed.terminates_iff`
at `stuckObs`; every option and numeric rules): termination would make the blocked `barCross`
complete at `Tests.Handoff.ctaL`, and it is not. -/
example (o : PTXOptions) (N : NumRules) :
    ¬ Terminates (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) := fun h =>
  barCross_not_complete (((@stuckObs_admitsReplayed _).terminates_iff.1 h).2 Handoff.ctaL
    (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep
    (barCross_maximal_fair _).1 (barCross_maximal_fair _).2)

/-- **The termination transfer at `barCross`, for `Hw`**
(`SpaceObs.AdmitsReplayed.complete_of_terminates_hw` at `stuckObs`; every option and numeric
rules). -/
example (o : PTXOptions) (N : NumRules) :
    ¬ Terminates (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) := fun h =>
  barCross_not_complete ((@stuckObs_admitsReplayed _).complete_of_terminates_hw h Handoff.ctaL
    (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep
    (barCross_maximal_fair _).1 (barCross_maximal_fair _).2)

/-! ## Audit 115 M5: observers that admit replayed candidates up to a numeric check -/

/-- `stuckObs P` with the numeric check `ok` on the rules: it admits a candidate at `N` when `ok N`
holds and every event of it is reached at `Cand.PreservedRfDep`. -/
abbrev numObs (P : Prog) (ok : NumRules → Prop) : SpaceObs P :=
  { stuckObs P with
    admissible := fun N X => ok N ∧ ∀ e, Replay.Reached X.1.PreservedRfDep e
    replayed_of_admissible := fun h => h.2 }

/-- **`numObs P ok` admits every replayed candidate up to the check `ok`**
(`SpaceObs.AdmitsReplayedUpTo`), for every program `P` and check `ok`. -/
theorem numObs_admitsReplayedUpTo (P : Prog) (ok : NumRules → Prop) :
    (numObs P ok).AdmitsReplayedUpTo fun N _ => ok N :=
  fun _ _ hr hk => ⟨hk, hr⟩

/-- **`numObs (prog barCross) (· ≠ Handoff.N)` lacks `SpaceObs.AdmitsReplayed`**: it rejects the
replayed `barCross` at `Tests.Handoff.N`. So `SpaceObs.AdmitsReplayedUpTo` covers observers that
`SpaceObs.AdmitsReplayed` does not. -/
theorem numObs_not_admitsReplayed :
    ¬ (numObs (prog barCross) (· ≠ Handoff.N)).AdmitsReplayed :=
  fun h => (h (L := Handoff.ctaL) Handoff.N ⟨barCross, rfl⟩ barCross_reached_dep).1 rfl

/-- `barCross` is maximal under `numObs` (every thread blocked) and fair under `allPM`, at every
check and launch. -/
theorem barCross_maximal_fair_num (ok : NumRules → Prop) (L : Launch) :
    ExecSpace.Exec.Maximal (S := ptxSpace (prog barCross) (numObs (prog barCross) ok)) (L := L)
      ⟨barCross, rfl⟩ ∧
      (allPM _ (numObs (prog barCross) ok)).Fair
        (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (numObs (prog barCross) ok)).Exec L) :=
  ⟨Or.inr (Or.inr fun _ h => h.2.2.2 trivial),
    And.intro (fun h => h.elim) (fun _ => ⟨fun _ _ => .inr (.inr trivial), fun _ h => h.elim,
      fun h => (Bool.false_ne_true h).elim, fun _ h => h.elim, trivial⟩)⟩

/-- `SpaceObs.AdmitsReplayedUpTo.mem_ax` at `numObs (prog barCross) ok`: `barCross` is an
execution of `Ax` at every option and rules that pass the check. -/
example (ok : NumRules → Prop) (o : PTXOptions) (N : NumRules) (hN : ok N) (L : Launch) :
    (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (numObs (prog barCross) ok)).Exec L) ∈
      (Ax (PTX95 (prog barCross) (numObs (prog barCross) ok) o) N).execs L :=
  (@numObs_admitsReplayedUpTo _ ok).mem_ax (barCross_allowed o) barCross_reached_dep hN

/-- `SpaceObs.AdmitsReplayedUpTo.mem_ax` at `numObs (prog lb) ok`: `lb` is an execution of `Ax`
at every option and rules that pass the check. -/
example (ok : NumRules → Prop) (o : PTXOptions) (N : NumRules) (hN : ok N) (L : Launch) :
    (⟨lb, rfl⟩ : (ptxSpace (prog lb) (numObs (prog lb) ok)).Exec L) ∈
      (Ax (PTX95 (prog lb) (numObs (prog lb) ok) o) N).execs L :=
  (@numObs_admitsReplayedUpTo _ ok).mem_ax (lb_allowed o)
    (fun e => (lb_reached e).mono fun _ _ => Cand.PreservedRfDep.le) hN

/-- **The termination transfer at `barCross` under a numeric check, for `Ax`**
(`SpaceObs.AdmitsReplayedUpTo.terminates_iff` at `numObs`; every check, option and rules that pass
it): termination would make the blocked `barCross` complete at `Tests.Handoff.ctaL`, and it is
not. -/
example (ok : NumRules → Prop) (o : PTXOptions) (N : NumRules) (hN : ok N) :
    ¬ Terminates (Ax (PTX95 (prog barCross) (numObs (prog barCross) ok) o) N)
      (allSpec _ (numObs (prog barCross) ok)) (allPM _ (numObs (prog barCross) ok)) := fun h =>
  barCross_not_complete ((((@numObs_admitsReplayedUpTo _ ok).terminates_iff
    (fun _ h => h.1)).1 h).2 Handoff.ctaL (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o)
    barCross_reached_dep hN (barCross_maximal_fair_num ok _).1 (barCross_maximal_fair_num ok _).2)

/-- **The same at `Tests.Handoff.N` under the check `· = Handoff.N`**, which
`numObs (prog barCross) (· ≠ Handoff.N)` fails (`numObs_not_admitsReplayed`), through
`SpaceObs.AdmitsReplayedUpTo.complete_of_terminates`. -/
example (o : PTXOptions) :
    ¬ Terminates (Ax (PTX95 (prog barCross) (numObs (prog barCross) (· = Handoff.N)) o)
        Handoff.N) (allSpec _ (numObs (prog barCross) (· = Handoff.N)))
      (allPM _ (numObs (prog barCross) (· = Handoff.N))) := fun h =>
  barCross_not_complete ((@numObs_admitsReplayedUpTo _ _).complete_of_terminates h Handoff.ctaL
    (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep rfl
    (barCross_maximal_fair_num _ _).1 (barCross_maximal_fair_num _ _).2)

/-- **The termination transfer at `barCross` under a numeric check, for `Hw`**
(`SpaceObs.AdmitsReplayedUpTo.complete_of_terminates_hw` at `numObs`; every check, option and
rules that pass it). -/
example (ok : NumRules → Prop) (o : PTXOptions) (N : NumRules) (hN : ok N) :
    ¬ Terminates (Hw (PTX95 (prog barCross) (numObs (prog barCross) ok) o) N)
      (allSpec _ (numObs (prog barCross) ok)) (allPM _ (numObs (prog barCross) ok)) := fun h =>
  barCross_not_complete ((@numObs_admitsReplayedUpTo _ ok).complete_of_terminates_hw h Handoff.ctaL
    (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep hN
    (barCross_maximal_fair_num ok _).1 (barCross_maximal_fair_num ok _).2)

/-- `SpaceObs.AdmitsReplayedUpTo.complete_of_terminates_hw` at `stuckObs (prog barCross)` through
`SpaceObs.AdmitsReplayed.upTo`, at the check that always passes. -/
example (o : PTXOptions) (N : NumRules) :
    ¬ Terminates (Hw (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N)
      (allSpec _ (stuckObs (prog barCross))) (allPM _ (stuckObs (prog barCross))) := fun h =>
  barCross_not_complete ((@SpaceObs.AdmitsReplayed.upTo _ _
    (@stuckObs_admitsReplayed _)).complete_of_terminates_hw h Handoff.ctaL
    (Set.mem_univ _) ⟨barCross, rfl⟩ (barCross_allowed o) barCross_reached_dep trivial
    (barCross_maximal_fair _).1 (barCross_maximal_fair _).2)

/-! ## Audit 114 H2 d: the cycles admission excludes -/

/-- **`stuckObs` admits a causality cycle** (every option, numeric rules and launch): `barCross` is
an execution of `Ax` (`barCross_mem_ax`) whose read 2 precedes itself in causality order
(`Tests.PTX95.barCross_cause`), and whose wait 1 lies on a cycle of `Cand.PreservedRfBar`
(`Tests.PTX95.barCross_cycle`). So admission does not exclude these cycles. -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨barCross, rfl⟩ : (ptxSpace (prog barCross) (stuckObs (prog barCross))).Exec L) ∈
        (Ax (PTX95 (prog barCross) (stuckObs (prog barCross)) o) N).execs L ∧
      barCross.Cause o.fenceProxy o.causality 2 2 ∧
      Relation.TransGen barCross.PreservedRfBar (1 : Fin 7) (1 : Fin 7) :=
  ⟨barCross_mem_ax o N L, barCross_cause _ _, barCross_cycle⟩

/-- One event that depends on itself (`Cand.dep`): a cycle of `Cand.PreservedRfDep`. -/
abbrev selfDep : Cand where
  E := Fin 1
  lab _ :=
    { kind := .read, sem := .weak, scope := .cta, thread := 0, cta := 0, cluster := 0, gpu := 0,
      proxy := none, addr := 0, size := 1, bar := 0, phase := 0, mem := .device }
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := True
  sdep _ _ := False

/-- `PTX.ptxSpace_not_admissible_of_cycle` at `selfDep` (every observations, numeric rules and
launch): its event depends on itself. -/
example (O : SpaceObs (prog selfDep)) (N : NumRules) (L : Launch)
    (X : (ptxSpace (prog selfDep) O).Exec L) : ¬ (ptxSpace (prog selfDep) O).admissible N X := by
  obtain ⟨Y, rfl⟩ := X
  exact ptxSpace_not_admissible_of_cycle (X := ⟨selfDep, rfl⟩) (e := (0 : Fin 1))
    (.single (.inr (.inr (.inl trivial))))

/-- `PTX.ptxSpace_not_admissible_of_cycle` at `Tests.PTXReplay.lbAcq` (every observations, numeric
rules and launch), whose read 0 precedes itself in `Cand.PreservedRfDep` (`lbAcq_cycle_dep`). -/
example (O : SpaceObs (prog lbAcq)) (N : NumRules) (L : Launch)
    (X : (ptxSpace (prog lbAcq) O).Exec L) : ¬ (ptxSpace (prog lbAcq) O).admissible N X := by
  obtain ⟨Y, rfl⟩ := X
  exact ptxSpace_not_admissible_of_cycle (X := ⟨lbAcq, rfl⟩) lbAcq_cycle_dep

/-! ## Audit 114 M2: the readings of bd1594a7 under `SpaceObs.ReplaysBar` -/

/-- `Tests.PTX95.obs P` replays at `Cand.PreservedRfBar`, for every program. -/
theorem obs_replaysBar (P : Prog) : (obs P).ReplaysBar := fun h => h

/-- `Tests.Handoff.obs` replays at `Cand.PreservedRfBar`: every candidate of the hand-off is
(`Tests.Handoff.exec_reached`). -/
theorem handoff_obs_replaysBar : Handoff.obs.ReplaysBar := fun {_ _ X} _ => Handoff.exec_reached X

/-- **`stuckObs (prog barCross)` does not replay at `Cand.PreservedRfBar`**: it
admits `barCross` (`barCross_reached_dep`), whose wait 1 is unreached there
(`barCross_not_complete`). So bd1594a7's `ptxSpace_reached_of_admissible`, which held of every
observer, fails of it. -/
theorem stuckObs_not_replaysBar : ¬ (stuckObs (prog barCross)).ReplaysBar := fun h => by
  unfold SpaceObs.ReplaysBar at h
  exact barCross_not_complete (@h Handoff.ctaL Handoff.N ⟨barCross, rfl⟩ barCross_reached_dep)

/-- **bd1594a7's `HangCert.reached` fails of `stuckObs`**: the execution of `barCross_cert` has an
event unreached at `Cand.PreservedRfBar` (`barCross_not_complete`), so `ReplaysBar` is needed in
`HangCert.reached_of_replaysBar`. -/
example (N : NumRules) : ¬ ∀ e, Replay.Reached (barCross_cert N).X.1.PreservedRfBar e :=
  barCross_not_complete

/-- `PTX.ptxSpace_reached_of_admissible_of_replaysBar` at `Tests.PTX95.obs (prog lb)` and at
`Tests.Handoff.obs`. -/
example (L : Launch) (N : NumRules) (X : (ptxSpace (prog lb) (obs (prog lb))).Exec L)
    (h : (ptxSpace (prog lb) (obs (prog lb))).admissible N X)
    (Y : (ptxSpace Handoff.handoff Handoff.obs).Exec L)
    (h' : (ptxSpace Handoff.handoff Handoff.obs).admissible N Y) :
    (∀ e, Replay.Reached X.1.PreservedRfBar e) ∧ ∀ e, Replay.Reached Y.1.PreservedRfBar e :=
  ⟨ptxSpace_reached_of_admissible_of_replaysBar (obs_replaysBar _) h,
    ptxSpace_reached_of_admissible_of_replaysBar handoff_obs_replaysBar h'⟩

/-- `PTX.SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar` at `Tests.PTX95.obs (prog lb)`
and at `Tests.Handoff.obs`. -/
example (L : Launch) (N : NumRules) (X : (ptxSpace (prog lb) (obs (prog lb))).Exec L)
    (h : (ptxSpace (prog lb) (obs (prog lb))).admissible N X)
    (Y : (ptxSpace Handoff.handoff Handoff.obs).Exec L)
    (h' : (ptxSpace Handoff.handoff Handoff.obs).admissible N Y) :
    ENat.card X.1.E ≤ (obs (prog lb)).countedSteps X ∧
      ENat.card Y.1.E ≤ Handoff.obs.countedSteps Y :=
  ⟨SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar (obs_replaysBar _) h,
    SpaceObs.card_le_countedSteps_of_admissible_of_replaysBar handoff_obs_replaysBar h'⟩

/-- `HangCert.reached_of_replaysBar` at `Tests.Handoff.twoCta_hangs_across_clusters`'s certificate,
under `Tests.Handoff.obs`, and at every certificate of `Tests.PTX95.obs (prog lb)`. -/
example {Sp : Spec (ptxSpace (prog lb) (obs (prog lb)))}
    {PM : ProgressModel (ptxSpace (prog lb) (obs (prog lb)))} (N : NumRules)
    (c : HangCert (fun o => Ax (PTX95 (prog lb) (obs (prog lb)) o) N) Sp PM) :
    (∀ e, Replay.Reached Handoff.twoCta_hangs_across_clusters.some.X.1.PreservedRfBar e) ∧
      ∀ e, Replay.Reached c.X.1.PreservedRfBar e :=
  ⟨Handoff.twoCta_hangs_across_clusters.some.reached_of_replaysBar handoff_obs_replaysBar,
    c.reached_of_replaysBar (obs_replaysBar _)⟩

/-- `HangCert.reached_hw_of_replaysBar` at every certificate of the hardware models under
`Tests.PTX95.obs (prog lb)` and under `Tests.Handoff.obs`. -/
example {Sp : Spec (ptxSpace (prog lb) (obs (prog lb)))}
    {PM : ProgressModel (ptxSpace (prog lb) (obs (prog lb)))} (N : NumRules)
    (c : HangCert (fun o => Hw (PTX95 (prog lb) (obs (prog lb)) o) N) Sp PM)
    {Sp' : Spec (ptxSpace Handoff.handoff Handoff.obs)}
    {PM' : ProgressModel (ptxSpace Handoff.handoff Handoff.obs)}
    (c' : HangCert (fun o => Hw (PTX95 Handoff.handoff Handoff.obs o) N) Sp' PM') :
    (∀ e, Replay.Reached c.X.1.PreservedRfBar e) ∧ ∀ e, Replay.Reached c'.X.1.PreservedRfBar e :=
  ⟨c.reached_hw_of_replaysBar (obs_replaysBar _), c'.reached_hw_of_replaysBar handoff_obs_replaysBar⟩

/-- `Cand.PreservedRfDep.le` at `barCross` and at `lb`: reached at `Cand.PreservedRfBar` gives
reached at `Cand.PreservedRfDep` (`lb_reached`, and `barCross`'s arrive 0). -/
example : (∀ e, Replay.Reached lb.PreservedRfDep e) ∧
    (Replay.Reached barCross.PreservedRfBar (0 : Fin 7) →
      Replay.Reached barCross.PreservedRfDep (0 : Fin 7)) :=
  ⟨fun e => (lb_reached e).mono fun _ _ => Cand.PreservedRfDep.le,
    fun h => h.mono fun _ _ => Cand.PreservedRfDep.le⟩

section Participants

/-- `Cand.arrive_or_exit_of_coversThreads` at `bar2`'s wait 2 and at `ex1`'s wait 2, each with the
participant universe of one thread of its CTA, which the candidate covers: `bar2`'s
thread `(0,0,0,1)` arrives, and `ex1`'s thread `(0,0,0,1)` arrives or has a reached exit. -/
example : ((∃ a, (bar2.toCand.lab a).kind = .barArrive ∧ (bar2.toCand.lab a).tid = (0, 0, 0, 1) ∧
      (bar2.toCand.lab a).bar = (bar2.toCand.lab (2 : Fin 6)).bar ∧
      (bar2.toCand.lab a).phase = (bar2.toCand.lab (2 : Fin 6)).phase) ∨
    ∃ y, (bar2.toCand.lab y).kind = .exit ∧ (bar2.toCand.lab y).tid = (0, 0, 0, 1) ∧
      Replay.Reached bar2.toCand.PreservedRfBar y) ∧
    ((∃ a, (ex1.toCand.lab a).kind = .barArrive ∧ (ex1.toCand.lab a).tid = (0, 0, 0, 1) ∧
      (ex1.toCand.lab a).bar = (ex1.toCand.lab (2 : Fin 4)).bar ∧
      (ex1.toCand.lab a).phase = (ex1.toCand.lab (2 : Fin 4)).phase) ∨
    ∃ y, (ex1.toCand.lab y).kind = .exit ∧ (ex1.toCand.lab y).tid = (0, 0, 0, 1) ∧
      Replay.Reached ex1.toCand.PreservedRfBar y) :=
  ⟨Cand.arrive_or_exit_of_coversThreads (X := bar2.toCand) (T := {(0, 0, 0, 1)})
      (fun _ ht => ⟨(1 : Fin 6), ht.symm⟩) (e := (2 : Fin 6)) rfl (bar2_reached 2) rfl rfl,
    Cand.arrive_or_exit_of_coversThreads (X := ex1.toCand) (T := {(0, 0, 0, 1)})
      (fun _ ht => ⟨(0 : Fin 4), ht.symm⟩) (e := (2 : Fin 4)) rfl (ex1_reached 2) rfl rfl⟩

/-- Thread 0 of CTA 0 (GPU 0, cluster 0): an arrive at barrier 0 in phase 0 (event 0), the wait
there (event 1) and the exit (event 2), in program order (scratch/s114/a/verify/R110-M1.lean). -/
abbrev one : Cand where
  E := Fin 3
  lab i :=
    { kind := if i.val = 0 then .barArrive else if i.val = 1 then .barWait else .exit,
      sem := .weak, scope := .cta, thread := 0, cta := 0, cluster := 0, gpu := 0, proxy := none,
      addr := 0, size := 0, bar := 0, phase := 0, mem := .device }
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `one` holds a wait (`Cand.BarHold`): its one thread arrives. -/
theorem one_not_barHold : ∀ a b : Fin 3, ¬ one.BarHold a b :=
  fun _ _ ⟨_, _, _, hun, _⟩ => hun ⟨0, rfl, rfl, rfl, rfl⟩

/-- The arrive 0 is the only event of `one` that synchronizes with a wait, the wait 1. -/
theorem one_barSW : ∀ a b : Fin 3, one.BarSW a b → a.val < b.val := by
  have key : ∀ a b : Fin 3, (one.lab a).kind = .barArrive → (one.lab b).kind = .barWait →
      a.val < b.val := by decide
  exact fun a b h => key a b h.1 h.2.1

/-- **Every event of `one` is reached** (`Cand.reached_of_order` at the event's index). -/
theorem one_reached (e : Fin 3) : Replay.Reached one.PreservedRfBar e :=
  one.reached_of_order (fun e => e.val) (fun _ _ h => h) (fun _ _ _ h => h.elim)
    (fun a b h => h.elim (one_barSW a b) fun h => (one_not_barHold a b h).elim)
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- No event of `one` is of the thread `Handoff.ctaL.qualified 1`, the second thread of the launch
`Tests.Handoff.ctaL`'s one CTA. -/
theorem one_no_second : ∀ e : Fin 3, (one.lab e).tid ≠ Handoff.ctaL.qualified 1 := fun e he => by
  rw [show Handoff.ctaL.qualified 1 = (0, 0, 0, 1) from rfl] at he
  have := congrArg (·.2.2.2) he
  exact absurd this (by simp [Label.tid])

/-- **Audit 110 M1's regression** (the verify step's one-thread candidate, at the launch
`Tests.Handoff.ctaL`): the wait 1 of `one` is reached; the thread `ctaL.qualified 1` is a
participant of the launch (`Launch.threads`) of the wait's GPU, cluster and CTA; it has no arrive at
the wait's barrier and phase and no exit; so `one` does not cover the launch's threads
(`Cand.CoversThreads`), and the conclusion of `Cand.arrive_or_exit_of_coversThreads` fails at it
without that premise. Before audit 110 M1 no theorem read the launch's participants. -/
theorem one_regression :
    Replay.Reached one.PreservedRfBar (1 : Fin 3) ∧ (one.lab 1).kind = .barWait ∧
      Handoff.ctaL.qualified 1 ∈ Handoff.ctaL.threads ∧
      ((Handoff.ctaL.qualified 1).1, (Handoff.ctaL.qualified 1).2.1,
        (Handoff.ctaL.qualified 1).2.2.1) = ((one.lab 1).gpu, (one.lab 1).cluster, (one.lab 1).cta) ∧
      ¬ ((∃ a, (one.lab a).kind = .barArrive ∧ (one.lab a).tid = Handoff.ctaL.qualified 1 ∧
          (one.lab a).bar = (one.lab 1).bar ∧ (one.lab a).phase = (one.lab 1).phase) ∨
        ∃ y, (one.lab y).kind = .exit ∧ (one.lab y).tid = Handoff.ctaL.qualified 1 ∧
          Replay.Reached one.PreservedRfBar y) ∧
      ¬ one.CoversThreads Handoff.ctaL.threads :=
  ⟨one_reached 1, rfl, ⟨1, by unfold Launch.InGrid; decide, rfl⟩, rfl,
    fun h => h.elim (fun ⟨a, _, ha, _⟩ => one_no_second a ha) fun ⟨y, _, hy, _⟩ => one_no_second y hy,
    fun h => let ⟨e, he⟩ := h _ ⟨1, by unfold Launch.InGrid; decide, rfl⟩; one_no_second e he⟩

end Participants

section Word

/-- `Tests.PTX95.obs` with two words: `false`, of byte 0, and `true`, of byte 4. -/
abbrev wordObs (P : Prog) : SpaceObs P :=
  { obs P with
    Word := Bool
    awaited := fun _ _ => False
    memKind := fun _ _ => .device
    wordClass := fun _ _ => ()
    coFrFinite := fun _ _ => True
    wordByte := fun x ℓ => ℓ = if x then 4 else 0 }

/-- Every event of `Tests.PTX95.uniform` is reached at `Cand.PreservedRfBar`: it has no edge. -/
theorem uniform_reached (e : Fin 2) : Replay.Reached uniform.PreservedRfBar e :=
  have hk : ∀ e : Fin 2, (uniform.lab e).kind ≠ .barWait := by decide
  Replay.reached_of_time (fun _ => 0) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h | h
    · exact h.1.elim
    · exact h.elim
    · exact absurd (Cand.BarNeeds.wait h) (hk _)
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- **Audit 114 M3's regression: a write of another word does not store the word** (every
thread): no event of `uniform` accesses byte 4, the byte of the word `true` of `wordObs`, so no
thread meets `Cand.StoresWord` at it, the store reading of `PTX.ptxSpace_blockFaithful`. -/
theorem uniform_not_storesWord (a : ℕ × ℕ × ℕ × ℕ) :
    ¬ uniform.StoresWord (wordObs (prog uniform)) true a := fun ⟨s, _, _, _, _, _, h⟩ => by
  have hb : ∀ s : Fin 2, ¬ (uniform.lab s).Byte 4 := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  exact hb s ((h 4).1 rfl)

/-- The reading of `PTX.ptxSpace_blockFaithful` before audit 114 M3 (a reached write of the
thread, of any bytes) holds of the thread 0 of `uniform` at the word `true`, of which
`uniform_not_storesWord` shows that it does not store it (scratch/s115/a/verify/R114-M3.lean). -/
example : (∃ s : Fin 2, Replay.Reached uniform.PreservedRfBar s ∧ (uniform.lab s).tid = (0, 0, 0, 0) ∧
      (uniform.lab s).IsWrite) ∧ ¬ uniform.StoresWord (wordObs (prog uniform)) true (0, 0, 0, 0) :=
  ⟨⟨0, uniform_reached 0, rfl, .inl rfl⟩, uniform_not_storesWord _⟩

/-- `uniform_not_storesWord`'s reading at the word `false` of `wordObs`: thread 0 writes byte 0 to 3
weakly, so no reading of its write is device-scope atomic. -/
example : ¬ uniform.StoresWord (wordObs (prog uniform)) false (0, 0, 0, 0) :=
  fun ⟨s, _, _, _, hd, _⟩ => by
    have hw : ∀ s : Fin 2, ¬ (uniform.lab s).DeviceAtomic := by
      unfold Label.DeviceAtomic Label.Strong; decide
    exact hw s hd

end Word

end GPUCore.Tests.PTXSpace
