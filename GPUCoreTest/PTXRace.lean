module

public import GPUCoreTest.PTXSpace

/-!
# Races of reached events

The races of `PTX95` over `PTX.ptxSpace` (`Contract.Race`, which `Ax`, `Hw` and
`Unconditional.raceFree` read) are those of reached events (`Replay.Reached` at
`Cand.PreservedRfBar`, `PTX95.race_iff`), while the clauses read the candidate's raw races. The
fixture `quiet b` has two threads of CTA 0 that each run an event of the kind `quietKind b` and
then weakly write the byte 0: a barrier wait (`b = true`; thread 0 waits at barrier 0 and thread 1
at barrier 1, which nobody arrives at) or a weak fence (`b = false`).

* `quiet true` is audit 114 H1's two-barrier program (scratch/s115/a/verify/R114-H1.lean): its
  writes are unreached (`quiet_writes_unreached`), so it has a raw data race (`quiet_dataRace`)
  and no race under `PTX95` (`quiet_not_race`), and `Unconditional.raceFree` holds of it under
  `Tests.PTXSpace.stuckObs` (`quiet_raceFree_u`; `quiet_raceFree` has the three conjuncts it had
  before audit 115 H3). At the base ffa7069d `PTX95` found the race and `Unconditional` failed.
* `quiet false` has the same race of two reached writes (`quiet_reached`): `PTX95` still finds it
  (`quiet_race`) and `Unconditional` fails for `Ax` and for `Hw`, separately
  (`quiet_not_unconditional_ax`, `quiet_not_unconditional_hw`).
* Audit 115 H1: `PTX95`'s order is causality order among reached events (`Cand.RCause`).
  `fenceRace true`, two reached writes of two threads that raw causality orders only through an
  unreached `fence.sc` (after a wait that nobody arrives at), races under `PTX95` (`fence_race`)
  and has no raw data race (`fenceRace_not_dataRace`); `fenceRace false`, whose events are all
  reached, has no race (`fence_raceFree`). At the base 4f1d8bad `PTX95` found no race in
  `fenceRace true` (scratch/s116/a/verify/R115-H1.lean).
* Audit 116 H2: `PTX95`'s order relates reached events only. `relAcq`, the review's program, has
  a reached release store 0, an unreached acquire load 2 that reads from it (after a wait nobody
  arrives at) and reached stores 3 and 4; the restriction to reached events orders `0 → 2 → 4`
  (`relAcq_restrict_cause`), and no path of `PTX95`'s order ends or starts at the load
  (`relAcq_not_ord`). At the base a6d7ecbf the path `0 → 2 → 4` was one of `PTX95`'s order
  (scratch/s117/a/verify/R116-H2.lean).
* Audit 117 M1: what causality order of a restriction ends at is `Cand.restrict_cause_or`, for
  every set; at the edge `0 → 2` of `relAcq`'s restriction it is the acquire load
  (`relAcq_restrict_or`). At the tip 3383bd64 `Cand.RCause.reached_or` classified no edge that
  ends at an unreached event (scratch/s118/a/verify/R117-M1.lean).
* Audit 116 H1: `PTX95`'s applicability excludes the contract's own mixed-size races
  (`PTX95.applies_iff`). `wide true`, `fenceRace true` with the write 4 two bytes wide, has a
  mixed-size race of the contract (`wide_race`) and no raw one (`wide_not_raw`); `PTX95` and
  `PTX95Raw` do not apply to it (`wide_not_applies`): `PTX95Raw`'s applicability reads the
  contract's mixed-size race on the raw executions, not `Cand.MixedRace` (  `SizeCert.not_mixedRace` excludes those). At the base a6d7ecbf `PTX95` did
  (scratch/s117/a/verify/R116-H1.lean). The statements of BUGS.md B177 are false at it
  (`wide_b177`). The control `wide false`, whose events are reached, is applicable
  (`wide_applies`), and so is the equal-width `fenceRace true` (`fenceRace_applies`).
* Audit 115 H3: `Unconditional` reads no observation of mixed-size races. `mixObs` observes one
  in every candidate, and `Unconditional.raceFree` still holds of `quiet true` under it
  (`quiet_raceFree_mix`, `quiet_raceFree_mix_hw`); at the base 4f1d8bad it failed
  (scratch/s116/a/verify/R115-H3.lean). U excludes the mixed-size races of `PTX95`
  (`Contract.MixedSizeRace`) as races (`Unconditional.not_of_race`), for `Ax` and `Hw`.
* Audit 116 M1: the old strength of U, with the observation, is `UnconditionalMixed`. Under
  `mixObs` U holds of `quiet true` (`quiet_unconditional_mix`, `quiet_unconditional_mix_hw`) and
  `UnconditionalMixed` fails (`quiet_not_unconditionalMixed`, `quiet_not_unconditionalMixed_hw`),
  so the observer law of `Unconditional.mixed` fails there (`mix_law_fails`); under `stuckObs` the
  law holds and U gives `UnconditionalMixed` (`quiet_unconditionalMixed`,
  `quiet_unconditionalMixed_hw`), which reaches `PTX95Raw`'s hardware admission by
  `UnconditionalMixed.hw` (`unconditionalMixed_hw_raw`).
-/

@[expose] public section

namespace GPUCore.Tests.PTXRace

open PTX GPUCore.Tests.PTX95 GPUCore.Tests.PTXSpace

/-- The kind of the first event of each thread of `quiet b`: a barrier wait or a fence. -/
abbrev quietKind (b : Bool) : Kind := if b then .barWait else .fence

/-- Events 0 and 1 of thread 0, 2 and 3 of thread 1, all of CTA 0: an event of the kind
`quietKind b` at barrier 0 (event 0) or 1 (event 2), then a weak one-byte write of byte 0
(events 1 and 3). No arrive, no exit, no reads-from, coherence, Fence-SC order or dependency. -/
abbrev quiet (b : Bool) : Cand where
  E := Fin 4
  lab i :=
    { kind := if i.val % 2 = 0 then quietKind b else .write, sem := .weak, scope := .cta,
      thread := if i.val < 2 then 0 else 1, cta := 0, cluster := 0, gpu := 0, proxy := none,
      addr := 0, size := 1, bar := if i.val < 2 then 0 else 1, phase := 0, mem := .device }
  po a b := a < b ∧ (a.val < 2 ↔ b.val < 2)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem quiet_sameThread (b : Bool) : ∀ x y : Fin 4, ((quiet b).lab x).SameThread ((quiet b).lab y) →
    (x.val < 2 ↔ y.val < 2) := by
  unfold Label.SameThread Label.tid; cases b <;> decide

theorem quiet_poOrder (b : Bool) : (quiet b).PoOrder :=
  ⟨fun a h => lt_irrefl a h.1, fun _ _ _ h h' => ⟨lt_trans h.1 h'.1, h.2.trans h'.2⟩,
    fun _ => Set.toFinite _, fun x y h => (lt_trichotomy x y).elim
      (fun h' => .inr (.inl ⟨h', quiet_sameThread b x y h⟩)) fun h' => h'.elim .inl
        fun h' => .inr (.inr ⟨h', (quiet_sameThread b x y h).symm⟩)⟩

theorem quiet_not_read (b : Bool) : ∀ e : Fin 4, ¬ ((quiet b).lab e).IsRead := by
  unfold Label.IsRead; cases b <;> decide
theorem quiet_not_fsc (b : Bool) : ∀ e : Fin 4, ¬ ((quiet b).lab e).IsFenceSC := by
  unfold Label.IsFenceSC; cases b <;> decide
theorem quiet_not_rmw (b : Bool) : ∀ e : Fin 4, ((quiet b).lab e).kind ≠ .rmw := by
  cases b <;> decide
theorem quiet_not_arrive (b : Bool) : ∀ e : Fin 4, ((quiet b).lab e).kind ≠ .barArrive := by
  cases b <;> decide
theorem quiet_not_exit (b : Bool) : ∀ e : Fin 4, ((quiet b).lab e).kind ≠ .exit := by
  cases b <;> decide

theorem quiet_not_sw (b : Bool) (fp : FenceProxy) (x y : Fin 4) : ¬ (quiet b).SW fp x y := by
  rintro (⟨-, -, h⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
  · exact h
  · exact quiet_not_arrive b x h
  · rcases h with h | h | h <;> cases h

theorem quiet_base_po (b : Bool) (fp : FenceProxy) {x y : Fin 4} (h : (quiet b).Base fp x y) :
    (quiet b).po x y := by
  induction h with
  | single h => exact h.resolve_right (quiet_not_sw b fp _ _)
  | tail _ h ih =>
    have h := h.resolve_right (quiet_not_sw b fp _ _)
    exact ⟨lt_trans ih.1 h.1, ih.2.trans h.2⟩

theorem quiet_not_readsBefore (b : Bool) (r w : Fin 4) (ℓ : ℕ) : ¬ (quiet b).ReadsBefore r w ℓ := by
  rintro ⟨-, -, ⟨_, h, -⟩ | ⟨h, -⟩⟩
  · exact h
  · exact quiet_not_read b r h

theorem quiet_cause_po (b : Bool) (fp : FenceProxy) (cs : CausalityShape) {x y : Fin 4}
    (h : (quiet b).Cause fp cs x y) : (quiet b).po x y := by
  rcases h with h | ⟨z, hs, -⟩
  · exact quiet_base_po b fp h.1
  · rcases hs with h | ⟨-, ℓ, h⟩ | ⟨-, h⟩
    · cases h with
      | single h => exact absurd h.2 fun ⟨_, h⟩ => h
      | tail _ h => exact absurd h.2 fun ⟨_, h⟩ => h
    · exact (quiet_not_readsBefore b _ _ _ h).elim
    · exact h.elim

theorem quiet_po_writes (b : Bool) : ∀ w w' : Fin 4, ((quiet b).lab w).IsWrite →
    ((quiet b).lab w').IsWrite → ¬ (quiet b).po w w' := by
  unfold Label.IsWrite; cases b <;> decide

theorem quiet_not_sameThread_writes (b : Bool) : ∀ w w' : Fin 4, w ≠ w' →
    ((quiet b).lab w).IsWrite → ((quiet b).lab w').IsWrite →
    ¬ ((quiet b).lab w).SameThread ((quiet b).lab w') := by
  unfold Label.IsWrite Label.SameThread Label.tid; cases b <;> decide

/-- `quiet b` satisfies the clauses of every option: its only order is program order within a
thread, its writes are weak and of two threads, and it has no read, Fence-SC fence,
read-modify-write, reads-from, coherence, Fence-SC order or dependency. -/
theorem quiet_allowed (b : Bool) (o : PTXOptions) : (quiet b).Allowed o := by
  have hc : ∀ {x y : Fin 4}, (quiet b).Cause o.fenceProxy o.causality x y → (quiet b).po x y :=
    quiet_cause_po b o.fenceProxy o.causality
  have hstep : ∀ x y : Fin 4, (quiet b).po x y ∨ (quiet b).Com x y → x < y := by
    rintro x y (h | ⟨_, h⟩ | h | ⟨-, _, h⟩)
    · exact h.1
    · exact h.elim
    · exact h.elim
    · exact (quiet_not_readsBefore b _ _ _ h).elim
  refine ⟨⟨fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ h => h.elim, by unfold Label.SameThread Label.tid; cases b <;> decide, quiet_poOrder b⟩,
    ⟨fun _ h => h, fun _ _ _ h => h.elim, ?_, fun _ _ _ _ _ _ h => h⟩,
    fun w w' hw hw' _ h => absurd (hc h) (quiet_po_writes b w w' hw hw'),
    fun r _ hr => absurd hr (quiet_not_read b r), fun a _ ha => absurd ha (quiet_not_rmw b a),
    fun _ _ a hp => absurd hp.2.2.1 (quiet_not_rmw b a),
    ⟨fun _ _ _ _ h => h, fun _ _ _ _ h => quiet_not_readsBefore b _ _ _ h⟩, ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => h.elim, fun f _ _ hf => absurd hf (quiet_not_fsc b f)⟩,
    ?_⟩
  · intro w w' hne hw hw' _ h
    rcases h with ⟨hst | ⟨hs, -⟩, -⟩ | h | h
    · exact (quiet_not_sameThread_writes b w w' hne hw hw' hst).elim
    · exact (hs rfl).elim
    · exact (quiet_po_writes b w w' hw hw' (hc h)).elim
    · exact (quiet_po_writes b w' w hw' hw (hc h)).elim
  · intro _ s _ _ a _ hcyc
    have key : ∀ x y, Relation.TransGen
        (fun x y => x ∈ s ∧ y ∈ s ∧ ((quiet b).po x y ∨ (quiet b).Com x y)) x y → x < y := by
      intro x y h
      induction h with
      | single h => exact hstep _ _ h.2.2
      | tail _ h ih => exact lt_trans ih (hstep _ _ h.2.2)
    exact lt_irrefl a (key a a hcyc)
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (quiet_not_fsc b f)
    | full => exact fun f _ hf => absurd hf (quiet_not_fsc b f)
  · have nta : ∀ d, (quiet b).NoThinAir d := fun d a hcyc => by
      obtain ⟨_, h, -⟩ := Relation.TransGen.head'_iff.mp hcyc
      rcases h with h | ⟨_, h⟩
      · cases d <;> exact h
      · exact h
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- Every event of `quiet b` is reached at `Cand.PreservedRfDep`, so `stuckObs` admits it. -/
theorem quiet_reached_dep (b : Bool) (e : Fin 4) : Replay.Reached (quiet b).PreservedRfDep e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1.1
    · exact h.elim
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- `quiet false` has no barrier wait. -/
theorem quiet_false_not_wait : ∀ e : Fin 4, ((quiet false).lab e).kind ≠ .barWait := by decide

/-- Every event of `quiet false` is reached at `Cand.PreservedRfBar`: it has no barrier wait, and
its program order goes forward (`Cand.reached_of_order`). -/
theorem quiet_reached (e : Fin 4) : Replay.Reached (quiet false).PreservedRfBar e :=
  Cand.reached_of_order (X := quiet false) (fun e => e.val) (fun _ _ h => h.1)
    (fun _ _ _ h => False.elim h) (fun _ y h => absurd h.wait (quiet_false_not_wait y))
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- The wait 0 of `quiet true` is held by itself (`Cand.BarHold`): thread 0 never arrives at
barrier 0 and has no exit. -/
theorem quiet_hold0 : (quiet true).BarHold 0 0 :=
  ⟨by decide, 0, ⟨⟨rfl, rfl⟩, rfl⟩, fun ⟨a, ha, _⟩ => quiet_not_arrive true a ha,
    .inr ⟨rfl, fun y _ => quiet_not_exit true y⟩⟩

/-- The wait 2 of `quiet true` is held by itself. -/
theorem quiet_hold2 : (quiet true).BarHold 2 2 :=
  ⟨by decide, 2, ⟨⟨rfl, rfl⟩, rfl⟩, fun ⟨a, ha, _⟩ => quiet_not_arrive true a ha,
    .inr ⟨rfl, fun y _ => quiet_not_exit true y⟩⟩

/-- Neither write of `quiet true` is reached at `Cand.PreservedRfBar`: each follows its thread's
held wait in kept program order (`Cand.Preserved`: a wait is no plain access). -/
theorem quiet_writes_unreached : ¬ Replay.Reached (quiet true).PreservedRfBar (1 : Fin 4) ∧
    ¬ Replay.Reached (quiet true).PreservedRfBar (3 : Fin 4) :=
  ⟨fun h => Replay.not_reached_of_cycle (.single (.inr (.inr (.inl (.inr quiet_hold0)))))
      (Replay.Reached.of_rel (.inl ⟨⟨by decide, by decide⟩,
        .inl (by unfold Label.Plain; decide)⟩) h),
    fun h => Replay.not_reached_of_cycle (.single (.inr (.inr (.inl (.inr quiet_hold2)))))
      (Replay.Reached.of_rel (.inl ⟨⟨by decide, by decide⟩,
        .inl (by unfold Label.Plain; decide)⟩) h)⟩

/-- The two writes of `quiet b` race under every fence proxy reading and causality shape
(`Cand.DataRace`, the raw race, of reached and unreached events alike). -/
theorem quiet_dataRace (b : Bool) (fp : FenceProxy) (cs : CausalityShape) :
    (quiet b).DataRace fp cs := by
  refine ⟨1, 3, 0, by
      unfold Cand.Conflict Label.Byte Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide,
    fun h => by cases b <;> exact absurd (quiet_cause_po _ fp cs h) (by decide),
    fun h => by cases b <;> exact absurd (quiet_cause_po _ fp cs h) (by decide), ?_⟩
  rintro ⟨h | ⟨h, -⟩, -⟩
  · cases b <;> exact absurd h (by decide)
  · exact h rfl

/-- The events of `quiet true` that are reached at `Cand.PreservedRfBar` are its waits at most:
an event reached is no write. -/
theorem quiet_reached_not_write {e : Fin 4} (h : Replay.Reached (quiet true).PreservedRfBar e) :
    ¬ ((quiet true).lab e).IsWrite := by
  intro hw
  have hwr : ∀ e : Fin 4, ((quiet true).lab e).IsWrite → e = 1 ∨ e = 3 := by
    unfold Label.IsWrite; decide
  rcases hwr e hw with rfl | rfl
  · exact quiet_writes_unreached.1 h
  · exact quiet_writes_unreached.2 h

/-- **Audit 114 H1's regression: `PTX95` finds no race in the two-barrier program** (every
observations, option and launch): a race needs a write among its reached events
(`PTX95.race_iff`), and no write of `quiet true` is reached (`quiet_writes_unreached`), though its
writes race raw (`quiet_dataRace`). At the base ffa7069d `PTX95.race_iff` read `Cand.DataRace`,
and this failed (scratch/s115/a/verify/R114-H1.lean). -/
theorem quiet_not_race (O : SpaceObs (prog (quiet true))) (o : PTXOptions) (L : Launch) :
    ¬ (PTX95 (prog (quiet true)) O o).Race
      (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) O).Exec L) := by
  rintro ⟨x, y, ℓ, ⟨⟨-, -, -, hw⟩, hx, hy⟩, -⟩
  exact hw.elim (quiet_reached_not_write hx) (quiet_reached_not_write hy)

/-- `PTX95.race_iff` at `quiet true` under `stuckObs` and `low`: no two reached events of it
conflict and race among reached events (`Cand.RRacy`). -/
example (L : Launch) : ¬ ∃ x y ℓ, ((quiet true).Conflict x y ℓ ∧
    Replay.Reached (quiet true).PreservedRfBar x ∧ Replay.Reached (quiet true).PreservedRfBar y) ∧
      (quiet true).RRacy low.fenceProxy low.causality x y :=
  fun h => quiet_not_race (stuckObs _) low L ((PTX95.race_iff _).2 h)

/-- **The three conjuncts that `Unconditional.raceFree` had before audit 115 H3 hold of the
two-barrier program under `stuckObs`** (every option and numeric rules): every
execution of `Ax` at every launch is `quiet true` itself, and it has no race (`quiet_not_race`), no
mixed-size race as `stuckObs` observes (none) and keeps its frozen reads. At the base this failed
for `Ax` and `Hw` (R114-H1.lean's `tb_not_unconditional`). `quiet_raceFree_u` has the two
conjuncts of `Unconditional.raceFree`. -/
theorem quiet_raceFree (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (stuckObs (prog (quiet true)))).admits,
      ∀ X ∈ (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).execs L,
        ¬ (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).Race X ∧
          ¬ (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).mixedSize X ∧
          (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).frozenKept X := by
  rintro L - ⟨X, rfl⟩ -
  exact ⟨quiet_not_race _ o L, fun h => h, trivial⟩

/-- `quiet_raceFree` at `Hw` (every option and numeric rules): its executions are `quiet true`
too. -/
theorem quiet_raceFree_hw (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (stuckObs (prog (quiet true)))).admits,
      ∀ X ∈ (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).execs L,
        ¬ (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).Race X ∧
          ¬ (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).mixedSize X ∧
          (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).frozenKept X := by
  rintro L - ⟨X, rfl⟩ -
  exact ⟨quiet_not_race _ o L, fun h => h, trivial⟩

/-- **`Unconditional.raceFree` holds of the two-barrier program under `stuckObs`** (every option
and numeric rules): every execution of `Ax` at every launch is
`quiet true`, with no race (`quiet_not_race`), and keeps its frozen reads. -/
theorem quiet_raceFree_u (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (stuckObs (prog (quiet true)))).admits,
      ∀ X ∈ (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).execs L,
        ¬ (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).Race X ∧
          (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).frozenKept X :=
  fun L hL X hX => (quiet_raceFree o N L hL X hX).imp_right And.right

/-- `quiet_raceFree_u` at `Hw` (every option and numeric rules). -/
theorem quiet_raceFree_u_hw (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (stuckObs (prog (quiet true)))).admits,
      ∀ X ∈ (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).execs L,
        ¬ (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).Race X ∧
          (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).frozenKept X :=
  fun L hL X hX => (quiet_raceFree_hw o N L hL X hX).imp_right And.right

/-- **A reached race is still a race** (audit 114 H1's second regression; every observations,
option and launch): the writes of `quiet false` are reached (`quiet_reached`) and race
(`quiet_dataRace`), so `PTX95` finds the race (`PTX95.race_iff_of_reached`). -/
theorem quiet_race (O : SpaceObs (prog (quiet false))) (o : PTXOptions) (L : Launch) :
    (PTX95 (prog (quiet false)) O o).Race
      (⟨quiet false, rfl⟩ : (ptxSpace (prog (quiet false)) O).Exec L) :=
  (PTX95.race_iff_of_reached quiet_reached).2 (quiet_dataRace false _ _)

/-- `quiet false` is an execution of `Ax` under `stuckObs` at every launch, option and numeric
rules (`quiet_allowed`, `quiet_reached_dep`). -/
theorem quiet_mem_ax (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨quiet false, rfl⟩ : (ptxSpace (prog (quiet false)) (stuckObs (prog (quiet false)))).Exec L) ∈
      (Ax (PTX95 (prog (quiet false)) (stuckObs (prog (quiet false))) o) N).execs L :=
  (⟨quiet_allowed false o, quiet_reached_dep false⟩ : _ ∧ _)

/-- **`Unconditional` rejects the reached race, for `Ax`** (every option and numeric rules), at
`allSpec`, which admits every launch: `quiet false` is an execution (`quiet_mem_ax`) with a race
(`quiet_race`). -/
theorem quiet_not_unconditional_ax (o : PTXOptions) (N : NumRules) :
    ¬ Unconditional (Ax (PTX95 (prog (quiet false)) (stuckObs (prog (quiet false))) o) N)
        (allSpec _ (stuckObs (prog (quiet false)))) := fun h =>
  (h.raceFree Handoff.ctaL (Set.mem_univ _) _ (quiet_mem_ax o N _)).1 (quiet_race _ o _)

/-- **`Unconditional` rejects the reached race, for `Hw`** (every option and numeric rules): the
execution of `quiet_mem_ax` is one of `Hw` (`Ax_sub_Hw`, the surviving laws holding raw). -/
theorem quiet_not_unconditional_hw (o : PTXOptions) (N : NumRules) :
    ¬ Unconditional (Hw (PTX95 (prog (quiet false)) (stuckObs (prog (quiet false))) o) N)
        (allSpec _ (stuckObs (prog (quiet false)))) := fun h =>
  (h.raceFree Handoff.ctaL (Set.mem_univ _) _
    (Ax_sub_Hw PTX95.survivorsRaw (quiet_mem_ax o N _))).1 (quiet_race _ o _)

/-- **The termination transfer at `quiet false`, for `Ax`** (`SpaceObs.AdmitsReplayed.terminates_iff`
at `stuckObs`; every option and numeric rules): the one candidate `quiet false` has every event
reached at `Cand.PreservedRfBar` (`quiet_reached`), so it is complete under `stuckObs`, and `allPM`
excludes kills. -/
theorem quiet_terminates (o : PTXOptions) (N : NumRules) :
    Terminates (Ax (PTX95 (prog (quiet false)) (stuckObs (prog (quiet false))) o) N)
      (allSpec _ (stuckObs (prog (quiet false)))) (allPM _ (stuckObs (prog (quiet false)))) :=
  (@stuckObs_admitsReplayed _).terminates_iff.2 ⟨trivial, fun _ _ X _ _ _ _ => by
    obtain ⟨Y, rfl⟩ := X
    exact quiet_reached⟩

/-- **The termination transfer at `quiet true`, for `Hw`**
(`SpaceObs.AdmitsReplayed.complete_of_terminates_hw` at `stuckObs`; every option and numeric
rules): `quiet true` is `Allowed` and replayed at `Cand.PreservedRfDep` (`quiet_allowed`,
`quiet_reached_dep`), maximal and fair under `allPM` (every thread blocked), and its write 1 is
unreached (`quiet_writes_unreached`), so the hardware model does not terminate. -/
example (o : PTXOptions) (N : NumRules) :
    ¬ Terminates (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N)
      (allSpec _ (stuckObs (prog (quiet true)))) (allPM _ (stuckObs (prog (quiet true)))) :=
  fun h => quiet_writes_unreached.1 ((@stuckObs_admitsReplayed _).complete_of_terminates_hw h
    Handoff.ctaL (Set.mem_univ _) ⟨quiet true, rfl⟩ (quiet_allowed true o) (quiet_reached_dep true)
    (Or.inr (Or.inr fun _ h => h.2.2.2 trivial))
    (And.intro (fun h => h.elim) (fun _ => ⟨fun _ _ => .inr (.inr trivial), fun _ h => h.elim,
      fun h => absurd h (by decide), fun _ h => h.elim, trivial⟩)) 1)

/-- `quiet_race` at `Tests.PTX95.obs`, whose admission asks every event reached at
`Cand.PreservedRfBar`. -/
example (L : Launch) : (PTX95 (prog (quiet false)) (obs _) text).Race
    (⟨quiet false, rfl⟩ : (ptxSpace (prog (quiet false)) (obs _)).Exec L) :=
  quiet_race _ text L

/-- `quiet_not_race` at `Tests.PTX95.obs` and `text`. -/
example (L : Launch) : ¬ (PTX95 (prog (quiet true)) (obs _) text).Race
    (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (obs _)).Exec L) :=
  quiet_not_race _ text L

/-- The raw race survives: a raw data race need not be a race under `PTX95`, `quiet true` has a
raw data race and no race under `PTX95`. -/
example (L : Launch) : (quiet true).DataRace low.fenceProxy low.causality ∧
    ¬ (PTX95 (prog (quiet true)) (stuckObs _) low).Race
      (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (stuckObs _)).Exec L) :=
  ⟨quiet_dataRace true _ _, quiet_not_race _ low L⟩

/-! ## An unreached fence orders no reached events -/

/-- Events 0, 1 and 2 of thread 0, 3 and 4 of thread 1, all of CTA 0: a weak one-byte write of
byte 0 (event 0), an event of the kind `quietKind b` at barrier 0 (1), a `fence.sc` (2); a
`fence.sc` (3) and a weak one-byte write of byte 0 (4). Fence-SC order 2 before 3, coherence 0
before 4; no arrive, exit, reads-from or dependency. `fenceRace true` is audit 115 H1's program
(scratch/s116/a/verify/R115-H1.lean): the wait 1 is held by itself, so it and the fence 2 are
unreached, and raw causality orders 0 before 4 through them. -/
abbrev fenceRace (b : Bool) : Cand where
  E := Fin 5
  lab i :=
    { kind := if i.val = 0 ∨ i.val = 4 then .write else if i.val = 1 then quietKind b else .fence,
      sem := if i.val = 2 ∨ i.val = 3 then .sc else .weak, scope := .cta,
      thread := if i.val < 3 then 0 else 1, cta := 0, cluster := 0, gpu := 0, proxy := none,
      addr := 0, size := 1, bar := 0, phase := 0, mem := .device }
  po a b := a < b ∧ (a.val < 3 ↔ b.val < 3)
  rf _ _ _ := False
  co a b := a.val = 0 ∧ b.val = 4
  sc a b := a.val = 2 ∧ b.val = 3
  dep _ _ := False
  sdep _ _ := False

/-- No event of `fenceRace b` is a read. -/
theorem fenceRace_not_read (b : Bool) : ∀ e : Fin 5, ¬ ((fenceRace b).lab e).IsRead := by
  unfold Label.IsRead; cases b <;> decide

/-- The memory operations of `fenceRace b` are its two writes. -/
theorem fenceRace_mem (b : Bool) : ∀ e : Fin 5, ((fenceRace b).lab e).IsMem → e = 0 ∨ e = 4 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide

/-- A `Cand.PreservedRfBar` edge of `fenceRace b` into an event that is no barrier wait is one of
program order. -/
theorem fenceRace_edge (b : Bool) (x y : Fin 5) (h : (fenceRace b).PreservedRfBar x y)
    (hy : ((fenceRace b).lab y).kind ≠ .barWait) : x < y ∧ (x.val < 3 ↔ y.val < 3) := by
  rcases h with h | ⟨_, h⟩ | h | h | h
  · exact h.1
  · exact h.elim
  · exact absurd h.wait hy
  · exact h.elim
  · exact h.elim

/-- The events of a set of events of `fenceRace b`, none a barrier wait, that holds with each
event its program-order predecessors, are reached. -/
theorem fenceRace_reached_of (b : Bool) (s : Fin 5 → Prop)
    (hs : ∀ a c : Fin 5, s c →
      ((fenceRace b).lab c).kind ≠ .barWait ∧ (a < c → (a.val < 3 ↔ c.val < 3) → s a))
    {e : Fin 5} (he : s e) : Replay.Reached (fenceRace b).PreservedRfBar e := by
  refine ⟨{e | s e}, ⟨Set.toFinite _, fun a c h hc => ?_, fun e he h => ?_⟩, he⟩
  · obtain ⟨hw, hs'⟩ := hs a c hc
    obtain ⟨hac, hside⟩ := fenceRace_edge b a c h hw
    exact hs' hac hside
  · have key : ∀ x y, Relation.TransGen (fenceRace b).PreservedRfBar x y → s y → x < y := by
      intro x y h
      induction h with
      | single h => exact fun hy => (fenceRace_edge b _ _ h (hs x _ hy).1).1
      | tail _ h ih =>
        intro hy
        obtain ⟨hw, hs'⟩ := hs _ _ hy
        obtain ⟨hab, hside⟩ := fenceRace_edge b _ _ h hw
        exact lt_trans (ih (hs' hab hside)) hab
    exact lt_irrefl e (key e e h he)

/-- The write 0 of `fenceRace b` is reached. -/
theorem fenceRace_reached0 (b : Bool) : Replay.Reached (fenceRace b).PreservedRfBar 0 :=
  fenceRace_reached_of b (fun e => e = 0) (by cases b <;> decide) rfl

/-- The write 4 of `fenceRace b` is reached. -/
theorem fenceRace_reached4 (b : Bool) : Replay.Reached (fenceRace b).PreservedRfBar 4 :=
  fenceRace_reached_of b (fun e => e = 3 ∨ e = 4) (by cases b <;> decide) (.inr rfl)

/-- No event of `fenceRace false` is a barrier wait. -/
theorem fenceRace_no_wait : ∀ c : Fin 5, ((fenceRace false).lab c).kind ≠ .barWait := by decide

/-- Every event of `fenceRace false` is reached: every edge goes forwards (`Cand.reached_of_order`),
since it has no barrier wait. -/
theorem fenceRace_reached (e : Fin 5) : Replay.Reached (fenceRace false).PreservedRfBar e :=
  Cand.reached_of_order (X := fenceRace false) (fun e => e.val) (fun _ _ h => h.1) (fun _ _ _ h => h.elim)
    (fun _ c h => absurd h.wait (fenceRace_no_wait c))
    (fun _ _ h => h.elim (fun h => h.elim) fun h => h.elim) (fun _ => Set.toFinite _) e

/-- No event of `fenceRace true` is an arrive or an exit. -/
theorem fenceRace_not_arrive_exit :
    ∀ e : Fin 5, ((fenceRace true).lab e).kind ≠ .barArrive ∧ ((fenceRace true).lab e).kind ≠ .exit := by
  decide

/-- **The fence 2 of `fenceRace true` is not reached**: the wait 1 before it in kept program order
holds itself (`Cand.BarHold`: its thread neither arrives nor exits). -/
theorem fenceRace_unreached2 : ¬ Replay.Reached (fenceRace true).PreservedRfBar 2 := fun h =>
  Replay.not_reached_of_cycle (e := (1 : Fin 5))
    (.single (.inr (.inr (.inl (.inr ⟨by decide, 0, ⟨⟨rfl, rfl⟩, rfl⟩,
      fun ⟨a, ha, _⟩ => (fenceRace_not_arrive_exit a).1 ha,
      .inr ⟨rfl, fun y _ => (fenceRace_not_arrive_exit y).2⟩⟩)))))
    (Replay.Reached.of_rel (e₂ := (2 : Fin 5))
      (.inl ⟨⟨by decide, by decide⟩, .inl (by unfold Label.Plain; decide)⟩) h)

/-- **Raw causality orders the writes of `fenceRace b`** (every fence proxy reading and shape):
program order to the fence 2, the Fence-SC order to the fence 3, program order to the write 4. -/
theorem fenceRace_cause (b : Bool) (fp : FenceProxy) (cs : CausalityShape) :
    (fenceRace b).Cause fp cs 0 4 := by
  cases b <;>
  exact .inl ⟨.head (b := (2 : Fin 5)) (.inl ⟨by decide, by decide⟩)
      (.head (b := (3 : Fin 5))
        (.inr (.inl ⟨⟨by decide, by decide⟩, ⟨by decide, by decide⟩, rfl, rfl⟩))
        (.single (.inl ⟨by decide, by decide⟩))),
    ⟨0, ⟨by unfold Label.IsMem Label.IsRead Label.IsWrite; decide, by decide, by decide⟩,
      ⟨by unfold Label.IsMem Label.IsRead Label.IsWrite; decide, by decide, by decide⟩⟩,
    .inl ⟨rfl, .inl ⟨by cases fp <;> rfl, by cases fp <;> rfl⟩⟩⟩

/-- `fenceRace b` has no raw data race (every fence proxy reading and shape): its only conflict is
ordered (`fenceRace_cause`). -/
theorem fenceRace_not_dataRace (b : Bool) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (fenceRace b).DataRace fp cs := by
  rintro ⟨x, y, ℓ, ⟨hne, hx, hy, -⟩, h₁, h₂, -⟩
  rcases fenceRace_mem b x hx.1 with rfl | rfl <;> rcases fenceRace_mem b y hy.1 with rfl | rfl
  · exact hne rfl
  · exact h₁ (fenceRace_cause b fp cs)
  · exact h₂ (fenceRace_cause b fp cs)
  · exact hne rfl

/-- Along a relation whose every edge into an event of `p` comes from an event of `p` of lower
rank `t`, a path into `p` starts in `p` at a lower rank. -/
theorem rank_of {α : Type} {r : α → α → Prop} {p : α → Prop} {t : α → ℕ}
    (h : ∀ x y, r x y → p y → p x ∧ t x < t y) {a b : α} (hab : Relation.TransGen r a b)
    (hb : p b) : p a ∧ t a < t b := by
  induction hab with
  | single hxy => exact h _ _ hxy hb
  | tail _ hyz ih =>
    obtain ⟨hp, ht⟩ := h _ _ hyz hb
    obtain ⟨hp', ht'⟩ := ih hp
    exact ⟨hp', ht'.trans ht⟩

/-- Among the reached events of `fenceRace true`, an edge of base causality into the thread 1
comes from the thread 1, forwards: the Fence-SC edge from the fence 2 is gone, the fence being
unreached (`fenceRace_unreached2`). -/
theorem fenceRace_edge34 (fp : FenceProxy) : ∀ x y : Fin 5,
    ((fenceRace true).restrict (Replay.Reached (fenceRace true).PreservedRfBar)).po x y ∨
      ((fenceRace true).restrict (Replay.Reached (fenceRace true).PreservedRfBar)).SW fp x y →
    (y = (3 : Fin 5) ∨ y = (4 : Fin 5)) → (x = (3 : Fin 5) ∨ x = (4 : Fin 5)) ∧ x < y := by
  rintro x y (⟨-, -, hlt, hside⟩ | ⟨-, -, hx, -, hsc, -⟩ | ⟨-, hw, -⟩ | ⟨w, r, -, ⟨hr, -⟩, -⟩) hy
  · refine ⟨?_, hlt⟩
    revert hlt hside
    rcases hy with rfl | rfl <;> revert x <;> decide
  · obtain rfl : x = (2 : Fin 5) := Fin.ext hsc
    exact absurd hx fenceRace_unreached2
  · rcases hy with rfl | rfl <;> exact absurd hw (by decide)
  · exact absurd hr (fenceRace_not_read true r)

/-- Among the reached events of `fenceRace true`, no edge of base causality ends at the write 0. -/
theorem fenceRace_edge0 (fp : FenceProxy) : ∀ x : Fin 5,
    ¬ (((fenceRace true).restrict (Replay.Reached (fenceRace true).PreservedRfBar)).po x
        (0 : Fin 5) ∨
      ((fenceRace true).restrict (Replay.Reached (fenceRace true).PreservedRfBar)).SW fp x
        (0 : Fin 5)) := by
  rintro x (⟨-, -, hlt, -⟩ | ⟨-, -, -, -, -, hsc⟩ | ⟨-, hw, -⟩ | ⟨w, r, -, ⟨hr, -⟩, -⟩)
  · exact Nat.not_lt_zero _ hlt
  · exact absurd hsc (by decide)
  · exact absurd hw (by decide)
  · exact absurd hr (fenceRace_not_read true r)

/-- **The writes of `fenceRace true` are related neither way by causality order among reached
events, and are not morally strong** (every fence proxy reading and shape; `Cand.RRacy`), though
raw causality orders them (`fenceRace_cause`). -/
theorem fenceRace_rRacy (fp : FenceProxy) (cs : CausalityShape) :
    (fenceRace true).RRacy fp cs 0 4 := by
  have hb : ∀ z, ¬ ((fenceRace true).restrict
      (Replay.Reached (fenceRace true).PreservedRfBar)).Base fp z (0 : Fin 5) := fun z h => by
    cases h with
    | single h => exact fenceRace_edge0 fp _ h
    | tail _ h => exact fenceRace_edge0 fp _ h
  refine ⟨?_, ?_, fun h => h.1.elim (fun h => absurd h (by decide)) fun h =>
    absurd h.1 (by unfold Label.Strong; decide)⟩
  · rintro ⟨-, -, h | ⟨z, hs, h⟩⟩
    · exact absurd (rank_of (p := fun e : Fin 5 => e = 3 ∨ e = 4) (t := Fin.val)
        (fenceRace_edge34 fp) h.1 (.inr rfl)).1 (by decide)
    · obtain ⟨-, hlt⟩ := rank_of (p := fun e : Fin 5 => e = 3 ∨ e = 4) (t := Fin.val)
        (fenceRace_edge34 fp) h.1 (.inr rfl)
      rcases hs with ho | ⟨-, ℓ, -, -, ⟨w', ⟨⟩, -⟩ | ⟨hr, -⟩⟩ | ⟨-, -, -, -, hz⟩
      · cases ho with
        | single h => obtain ⟨-, -, ⟨⟩⟩ := h
        | tail _ h => obtain ⟨-, -, ⟨⟩⟩ := h
      · exact fenceRace_not_read true 0 hr
      · obtain rfl : z = (4 : Fin 5) := Fin.ext hz
        exact lt_irrefl _ hlt
  · rintro ⟨-, -, h | ⟨z, -, h⟩⟩
    · exact hb _ h.1
    · exact hb _ h.1

/-- The writes of `fenceRace true` conflict at the byte 0. -/
theorem fenceRace_conflict : (fenceRace true).Conflict 0 4 0 := by
  unfold Cand.Conflict Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide

/-- **Audit 115 H1's regression: an unreached fence hides no race** (every observations, option
and launch): the writes of `fenceRace true` are reached, conflict at the byte 0 and race among
reached events (`fenceRace_rRacy`), so `PTX95` finds the race (`PTX95.race_iff`), though the
candidate has no raw data race (`fenceRace_not_dataRace`). At the base 4f1d8bad `PTX95`'s order
was raw causality order and found no race (scratch/s116/a/verify/R115-H1.lean). -/
theorem fence_race (O : SpaceObs (prog (fenceRace true))) (o : PTXOptions) (L : Launch) :
    (PTX95 (prog (fenceRace true)) O o).Race
      (⟨fenceRace true, rfl⟩ : (ptxSpace (prog (fenceRace true)) O).Exec L) :=
  (PTX95.race_iff _).2 ⟨0, 4, 0, ⟨fenceRace_conflict, fenceRace_reached0 true,
    fenceRace_reached4 true⟩, fenceRace_rRacy _ _⟩

/-- **A race-free program whose events are reached stays race-free** (audit 115 H1's second
regression; every observations, option and launch): every event of `fenceRace false`, whose
event 1 is a weak fence, is reached (`fenceRace_reached`), so its races under `PTX95` are its raw
data races (`PTX95.race_iff_of_reached`), and it has none (`fenceRace_not_dataRace`). -/
theorem fence_raceFree (O : SpaceObs (prog (fenceRace false))) (o : PTXOptions) (L : Launch) :
    ¬ (PTX95 (prog (fenceRace false)) O o).Race
      (⟨fenceRace false, rfl⟩ : (ptxSpace (prog (fenceRace false)) O).Exec L) := by
  intro h
  exact fenceRace_not_dataRace false _ _ ((PTX95.race_iff_of_reached fenceRace_reached).1 h)

/-- `fence_race` at `Tests.PTX95.obs` and `text`, and `fence_raceFree` at `stuckObs` and `low`. -/
example (L : Launch) : (PTX95 (prog (fenceRace true)) (obs _) text).Race
      (⟨fenceRace true, rfl⟩ : (ptxSpace (prog (fenceRace true)) (obs _)).Exec L) ∧
    ¬ (PTX95 (prog (fenceRace false)) (stuckObs _) low).Race
      (⟨fenceRace false, rfl⟩ : (ptxSpace (prog (fenceRace false)) (stuckObs _)).Exec L) :=
  ⟨fence_race _ text L, fence_raceFree _ low L⟩

/-! ## Audit 116 H2: no path of the order through an unreached load -/

/-- The thread of the event `i` of `relAcq`: 0 for 0, 1 for 1 and 2, 2 for 3 and 4. -/
abbrev relAcqTh (i : Fin 5) : ℕ := if i.val = 0 then 0 else if i.val < 3 then 1 else 2

/-- **Audit 116 H2's program** (scratch/s117/a/verify/R116-H2.lean): a release store `w` of the
byte 0 (0) on thread 0; a wait at barrier 0 that nobody of thread 1 arrives at (1) and an acquire
load `r` of the byte 0 (2) on thread 1; weak stores `z` (3) and `b` (4) of the byte 0 on thread 2;
one CTA, scope `.cta`, one byte, one view; `rf w r` and coherence `w` before `z`. -/
abbrev relAcq : Cand where
  E := Fin 5
  lab i :=
    { kind := if i.val = 1 then .barWait else if i.val = 2 then .read else .write,
      sem := if i.val = 0 then .release else if i.val = 2 then .acquire else .weak,
      scope := .cta, thread := relAcqTh i, cta := 0, cluster := 0, gpu := 0, proxy := none,
      addr := 0, size := 1, bar := 0, phase := 0, mem := .device }
  po a b := a < b ∧ relAcqTh a = relAcqTh b
  rf a b ℓ := a.val = 0 ∧ b.val = 2 ∧ ℓ = 0
  co a b := a.val = 0 ∧ b.val = 3
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- An edge of `Cand.PreservedRfBar` of `relAcq` into an event other than the wait 1 and the load
2 is one of program order. -/
theorem relAcq_edge (x y : Fin 5) (h : relAcq.PreservedRfBar x y) (hy : y.val ≠ 1)
    (hy' : y.val ≠ 2) : x < y ∧ relAcqTh x = relAcqTh y := by
  rcases h with h | ⟨_, h⟩ | h | h | h
  · exact h.1
  · exact absurd h.2.1 hy'
  · exact absurd ((by decide : ∀ y : Fin 5, (relAcq.lab y).kind = .barWait → y.val = 1) y
      h.wait) hy
  · exact h.elim
  · exact h.elim

/-- The events of a set closed under program order backwards that holds neither 1 nor 2 are
reached. -/
theorem relAcq_reached_of (s : Fin 5 → Prop)
    (hs : ∀ a c : Fin 5, s c → c.val ≠ 1 ∧ c.val ≠ 2 ∧ (a < c → relAcqTh a = relAcqTh c → s a))
    {e : Fin 5} (he : s e) : Replay.Reached relAcq.PreservedRfBar e := by
  refine ⟨{e | s e}, ⟨Set.toFinite _, fun a c h hc => ?_, fun e he h => ?_⟩, he⟩
  · obtain ⟨h1, h2, hs'⟩ := hs a c hc
    obtain ⟨hac, hside⟩ := relAcq_edge a c h h1 h2
    exact hs' hac hside
  · have key : ∀ x y, Relation.TransGen relAcq.PreservedRfBar x y → s y → x < y := by
      intro x y h
      induction h with
      | single h => exact fun hy => (relAcq_edge _ _ h (hs x _ hy).1 (hs x _ hy).2.1).1
      | tail _ h ih =>
        intro hy
        obtain ⟨h1, h2, hs'⟩ := hs _ _ hy
        obtain ⟨hab, hside⟩ := relAcq_edge _ _ h h1 h2
        exact lt_trans (ih (hs' hab hside)) hab
    exact lt_irrefl e (key e e h he)

/-- The stores 0, 3 and 4 of `relAcq` are reached. -/
theorem relAcq_reached : Replay.Reached relAcq.PreservedRfBar 0 ∧
    Replay.Reached relAcq.PreservedRfBar 3 ∧ Replay.Reached relAcq.PreservedRfBar 4 :=
  ⟨relAcq_reached_of (fun e => e = 0) (by decide) rfl,
    relAcq_reached_of (fun e => e = 3 ∨ e = 4) (by decide) (.inl rfl),
    relAcq_reached_of (fun e => e = 3 ∨ e = 4) (by decide) (.inr rfl)⟩

/-- **The acquire load 2 of `relAcq` is unreached**: it follows the wait 1, which holds itself
(thread 1 neither arrives nor exits). -/
theorem relAcq_unreached2 : ¬ Replay.Reached relAcq.PreservedRfBar 2 := fun h =>
  Replay.not_reached_of_cycle (e := (1 : Fin 5))
    (.single (.inr (.inr (.inl (.inr ⟨by decide, 1, ⟨⟨rfl, rfl⟩, rfl⟩,
      fun ⟨a, ha, _⟩ => (by decide : ∀ e : Fin 5, (relAcq.lab e).kind ≠ .barArrive) a ha,
      .inr ⟨rfl, fun y _ => (by decide : ∀ e : Fin 5, (relAcq.lab e).kind ≠ .exit) y⟩⟩)))))
    (Replay.Reached.of_rel (e₂ := (2 : Fin 5))
      (.inl ⟨⟨by decide, by decide⟩, .inl (by unfold Label.Plain; decide)⟩) h)

/-- The store 0 and the load 2 of `relAcq` are morally strong in its restriction to its reached
events, under every fence proxy reading. -/
theorem relAcq_ms02 (fp : FenceProxy) :
    (relAcq.restrict (Replay.Reached relAcq.PreservedRfBar)).MS fp (0 : Fin 5) (2 : Fin 5) :=
  ⟨.inr ⟨by unfold Label.Strong; decide, by unfold Label.Strong; decide, ⟨⟨rfl, rfl⟩, rfl⟩,
    ⟨⟨rfl, rfl⟩, rfl⟩⟩, by cases fp <;> decide, by cases fp <;> rfl, fun _ _ => ⟨rfl, rfl⟩⟩

/-- Every two memory events of `relAcq` overlap. -/
theorem relAcq_overlap (a b : Fin 5) (ha : a.val ≠ 1) (hb : b.val ≠ 1) :
    (relAcq.lab a).Overlap (relAcq.lab b) := by
  refine ⟨0, ?_, ?_⟩ <;> unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite
  · revert ha; revert a; decide
  · revert hb; revert b; decide

/-- **The restriction to reached events still orders the store 0 before the unreached load 2
and the load before the store 4** (every fence proxy reading and shape): the release and acquire
patterns end at their own events and observation order is through reads-from, which the
restriction keeps; from-reads leads from the load to the store 3, then program order to 4. These
were the edges `w → r → b` of `PTX95`'s order at the base a6d7ecbf
(scratch/s117/a/verify/R116-H2.lean's `h2_gap`). -/
theorem relAcq_restrict_cause (fp : FenceProxy) (cs : CausalityShape) :
    (relAcq.restrict (Replay.Reached relAcq.PreservedRfBar)).Cause fp cs (0 : Fin 5) (2 : Fin 5) ∧
      (relAcq.restrict (Replay.Reached relAcq.PreservedRfBar)).Cause fp cs (2 : Fin 5)
        (4 : Fin 5) :=
  ⟨.inl ⟨.single (.inr (.inr (.inr ⟨(0 : Fin 5), (2 : Fin 5),
      ⟨by unfold Label.IsWrite; decide, by unfold Label.Strong; decide,
        by unfold Label.Releasing; decide, .inl rfl⟩,
      ⟨by unfold Label.IsRead; decide, by unfold Label.Strong; decide,
        by unfold Label.Acquiring; decide, .inl rfl⟩,
      .single ⟨relAcq_ms02 fp, 0, rfl, rfl, rfl⟩, relAcq_ms02 fp⟩))),
    relAcq_overlap 0 2 (by decide) (by decide),
    .inl ⟨rfl, .inl ⟨by cases fp <;> rfl, by cases fp <;> rfl⟩⟩⟩,
  .inr ⟨(3 : Fin 5), .inr (.inl ⟨(by decide : (2 : Fin 5) ≠ 3), 0, by unfold Label.IsWrite; decide,
      by unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide,
      .inl ⟨(0 : Fin 5), ⟨rfl, rfl, rfl⟩, relAcq_reached.1, relAcq_reached.2.1, rfl, rfl⟩⟩),
    .single (.inl ⟨relAcq_reached.2.1, relAcq_reached.2.2, by decide, by decide⟩),
    relAcq_overlap 3 4 (by decide) (by decide),
    .inl ⟨rfl, .inl ⟨by cases fp <;> rfl, by cases fp <;> rfl⟩⟩⟩⟩

/-- **Audit 116 H2's regression: no path of `PTX95`'s order passes through the unreached load**
(every observations, option, launch and location): no path ends at the load 2 and none starts
there (`PTX95.ord_path_mem_reached`, `relAcq_unreached2`), so the edges `0 → 2` and `2 → 4` of
the restriction's causality order (`relAcq_restrict_cause`) are no edges of it
(`Cand.RCause.reached`). At the base a6d7ecbf both were, and made a path from the store 0 to the
store 4 through the load (scratch/s117/a/verify/R116-H2.lean). -/
theorem relAcq_not_ord (O : SpaceObs (prog relAcq)) (o : PTXOptions) (L : Launch) (ℓ : ℕ) :
    (∀ a, ¬ Relation.TransGen ((PTX95 (prog relAcq) O o).ord
      (⟨relAcq, rfl⟩ : (ptxSpace (prog relAcq) O).Exec L) ℓ) a (2 : Fin 5)) ∧
    (∀ b, ¬ Relation.TransGen ((PTX95 (prog relAcq) O o).ord
      (⟨relAcq, rfl⟩ : (ptxSpace (prog relAcq) O).Exec L) ℓ) (2 : Fin 5) b) ∧
    ¬ relAcq.RCause o.fenceProxy o.causality 0 2 ∧ ¬ relAcq.RCause o.fenceProxy o.causality 2 4 :=
  ⟨fun _ h => relAcq_unreached2 (PTX95.ord_path_mem_reached h h.to_reflTransGen),
    fun _ h => relAcq_unreached2 (PTX95.ord_path_mem_reached h .refl),
    fun h => relAcq_unreached2 h.reached.2, fun h => relAcq_unreached2 h.reached.1⟩

/-- **Audit 117 M1's regression: the restriction's edge `0 → 2` ends at an acquire** (every fence
proxy reading and shape): `Cand.restrict_cause_or` at the edge `0 → 2` of the restriction of
`relAcq` to its reached events (`relAcq_restrict_cause`) gives its third disjunct alone, since the
load 2 is unreached (`relAcq_unreached2`) and no barrier wait. Since audit 116 H2,
`Cand.RCause.reached_or` classifies no such edge (the edge is none of `Cand.RCause`,
`relAcq_not_ord`). -/
theorem relAcq_restrict_or (fp : FenceProxy) (cs : CausalityShape) :
    ¬ Replay.Reached relAcq.PreservedRfBar (2 : Fin 5) ∧
      (relAcq.lab (2 : Fin 5)).kind ≠ .barWait ∧ (relAcq.lab (2 : Fin 5)).Acquiring :=
  have hk : (relAcq.lab (2 : Fin 5)).kind ≠ .barWait := by decide
  ⟨relAcq_unreached2, hk,
    ((Cand.restrict_cause_or (relAcq_restrict_cause fp cs).1).resolve_left
      relAcq_unreached2).resolve_left hk⟩

/-- `Cand.rcause_iff_of_reached_ends` at the reached stores 0 and 4 of `relAcq` and at those of
`fenceRace true`: between reached events causality order among reached events is that of the
restriction, under every fence proxy reading and shape. -/
example (fp : FenceProxy) (cs : CausalityShape) :
    (relAcq.RCause fp cs 0 4 ↔
      (relAcq.restrict (Replay.Reached relAcq.PreservedRfBar)).Cause fp cs (0 : Fin 5)
        (4 : Fin 5)) ∧
    ((fenceRace true).RCause fp cs 0 4 ↔
      ((fenceRace true).restrict (Replay.Reached (fenceRace true).PreservedRfBar)).Cause fp cs
        (0 : Fin 5) (4 : Fin 5)) :=
  ⟨Cand.rcause_iff_of_reached_ends relAcq_reached.1 relAcq_reached.2.2,
    Cand.rcause_iff_of_reached_ends (fenceRace_reached0 true) (fenceRace_reached4 true)⟩

/-- `PTX95.ord_path_reached` at `relAcq` and at `fenceRace false`: every edge of every path of
`PTX95`'s order has reached ends, at every observations, option, launch and location. -/
example (O : SpaceObs (prog relAcq)) (O' : SpaceObs (prog (fenceRace false))) (o : PTXOptions)
    (L : Launch) (ℓ : ℕ) (a b : Fin 5) :
    (Relation.TransGen ((PTX95 (prog relAcq) O o).ord
        (⟨relAcq, rfl⟩ : (ptxSpace (prog relAcq) O).Exec L) ℓ) a b →
      Relation.TransGen (fun x y => (PTX95 (prog relAcq) O o).ord
        (⟨relAcq, rfl⟩ : (ptxSpace (prog relAcq) O).Exec L) ℓ x y ∧
        Replay.Reached relAcq.PreservedRfBar x ∧ Replay.Reached relAcq.PreservedRfBar y) a b) ∧
    (Relation.TransGen ((PTX95 (prog (fenceRace false)) O' o).ord
        (⟨fenceRace false, rfl⟩ : (ptxSpace (prog (fenceRace false)) O').Exec L) ℓ) a b →
      Relation.TransGen (fun x y => (PTX95 (prog (fenceRace false)) O' o).ord
        (⟨fenceRace false, rfl⟩ : (ptxSpace (prog (fenceRace false)) O').Exec L) ℓ x y ∧
        Replay.Reached (fenceRace false).PreservedRfBar x ∧
        Replay.Reached (fenceRace false).PreservedRfBar y) a b) :=
  ⟨PTX95.ord_path_reached, PTX95.ord_path_reached⟩

/-! ## Audit 116 H1: applicability judges by the contract's order -/

/-- The labels of `wide b`: those of `fenceRace b` with the write 4 two bytes wide (bytes 0 and
1): a weak one-byte write of byte 0 (event 0), an event of the kind `quietKind b` at barrier 0 (1)
and a `fence.sc` (2) on thread 0; a `fence.sc` (3) and the weak two-byte write (4) on thread 1. -/
abbrev wideLab (b : Bool) (i : Fin 5) : Label :=
  { kind := if i.val = 0 ∨ i.val = 4 then .write else if i.val = 1 then quietKind b else .fence,
    sem := if i.val = 2 ∨ i.val = 3 then .sc else .weak, scope := .cta,
    thread := if i.val < 3 then 0 else 1, cta := 0, cluster := 0, gpu := 0, proxy := none,
    addr := 0, size := if i.val = 4 then 2 else 1, bar := 0, phase := 0, mem := .device }

/-- The interleaving of the labels of `wide b` in index order, with no dependency. -/
abbrev wideTr (b : Bool) : Interleaving := ⟨5, wideLab b, fun _ _ => False, fun _ _ => False⟩

/-- **Audit 116 H1's widened program** (`b = true`) and its control (`b = false`): the candidate
of `wideTr b` (`Interleaving.toCand`). In `wide true` the wait 1 holds itself, so it and the
fence 2 are unreached; raw causality orders the writes 0 and 4 through the fence 2, nothing orders
them among reached events, and they overlap partially. In `wide false` the event 1 is a weak
fence and every event is reached. -/
abbrev wide (b : Bool) : Cand := (wideTr b).toCand

/-- No event of `wide b` is a read. -/
theorem wide_not_read (b : Bool) : ∀ e : Fin 5, ¬ (wideLab b e).IsRead := by
  unfold Label.IsRead; cases b <;> decide

/-- No event of `wide b` is an arrive or an exit. -/
theorem wide_not_arrive_exit (b : Bool) :
    ∀ e : Fin 5, (wideLab b e).kind ≠ .barArrive ∧ (wideLab b e).kind ≠ .exit := by
  cases b <;> decide

/-- The memory operations of `wide b` are its two writes. -/
theorem wide_mem (b : Bool) : ∀ e : Fin 5, (wideLab b e).IsMem → e = 0 ∨ e = 4 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide

/-- `wideTr b` is valid: no dependency and no arrive. -/
theorem wide_valid (b : Bool) : (wideTr b).Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (wide_not_arrive_exit b a).1⟩

/-- The writes of `wide b` overlap at byte 0. -/
theorem wide_overlap04 (b : Bool) : (wideLab b 0).Overlap (wideLab b 4) :=
  ⟨0, by unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide,
    by unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide⟩

/-- The writes of `wide b` conflict at byte 0 and overlap partially. -/
theorem wide_conflict (b : Bool) : (wide b).Conflict 0 4 0 ∧ (wide b).PartialOverlap 0 4 :=
  ⟨by unfold Cand.Conflict Label.Byte Label.IsMem Label.IsRead Label.IsWrite; cases b <;> decide,
    wide_overlap04 b, by unfold Label.SameBytes; cases b <;> decide⟩

/-- **Raw causality orders the writes of `wide b`** (every fence proxy reading and shape): program
order to the fence 2, the Fence-SC order to the fence 3, program order to the write 4. -/
theorem wide_cause (b : Bool) (fp : FenceProxy) (cs : CausalityShape) : (wide b).Cause fp cs 0 4 := by
  cases b <;>
  exact .inl ⟨.head (b := (2 : Fin 5)) (.inl ⟨by decide, by decide⟩)
      (.head (b := (3 : Fin 5))
        (.inr (.inl ⟨by unfold Label.IsFenceSC; decide, by unfold Label.IsFenceSC; decide,
          by decide, by unfold Label.IsFenceSC; decide, by unfold Label.IsFenceSC; decide⟩))
        (.single (.inl ⟨by decide, by decide⟩))),
    wide_overlap04 _, .inl ⟨rfl, .inl ⟨by cases fp <;> rfl, by cases fp <;> rfl⟩⟩⟩

/-- `wide b` has no raw data race and no raw mixed-size race (every fence proxy reading and
shape): its only conflict is ordered by raw causality (`wide_cause`). -/
theorem wide_not_raw (b : Bool) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (wide b).DataRace fp cs ∧ ¬ (wide b).MixedRace fp cs := by
  have key : ∀ x y : Fin 5, ∀ ℓ, (wide b).Conflict x y ℓ → ¬ (wide b).Cause fp cs x y →
      ¬ (wide b).Cause fp cs y x → False := by
    rintro x y ℓ ⟨hne, hx, hy, -⟩ h₁ h₂
    rcases wide_mem b x hx.1 with rfl | rfl <;> rcases wide_mem b y hy.1 with rfl | rfl
    · exact hne rfl
    · exact h₁ (wide_cause b fp cs)
    · exact h₂ (wide_cause b fp cs)
    · exact hne rfl
  exact ⟨fun ⟨x, y, ℓ, hc, h₁, h₂, _⟩ => key x y ℓ hc h₁ h₂,
    fun ⟨x, y, ℓ, hc, _, h₁, h₂, _⟩ => key x y ℓ hc h₁ h₂⟩

/-- Every event of `wide b` is reached at the causal waits (`Cand.PreservedRfDep`): they go
forwards. -/
theorem wide_reached_dep (b : Bool) (e : Fin 5) : Replay.Reached (wide b).PreservedRfDep e :=
  Replay.reached_of_time (fun e => e.val) (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1.1
    · exact h.1
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- A `Cand.PreservedRfBar` edge of `wide true` into an event that is no barrier wait goes
forwards within a thread. -/
theorem wide_edge (x y : Fin 5) (h : (wide true).PreservedRfBar x y)
    (hy : (wideLab true y).kind ≠ .barWait) : x < y ∧ (wideLab true x).SameThread (wideLab true y) := by
  rcases h with h | ⟨_, h⟩ | h | h | h
  · exact h.1
  · exact absurd h.2.2.2.1 (wide_not_read true y)
  · exact absurd h.wait hy
  · exact h.elim
  · exact h.elim

/-- The events of a set of events of `wide true`, none a barrier wait, that holds with each event
the earlier events of its thread, are reached. -/
theorem wide_reached_of (s : Fin 5 → Prop)
    (hs : ∀ a c : Fin 5, s c →
      (wideLab true c).kind ≠ .barWait ∧ (a < c → (wideLab true a).SameThread (wideLab true c) → s a))
    {e : Fin 5} (he : s e) : Replay.Reached (wide true).PreservedRfBar e := by
  refine ⟨{e | s e}, ⟨Set.toFinite _, fun a c h hc => ?_, fun e he h => ?_⟩, he⟩
  · obtain ⟨hw, hs'⟩ := hs a c hc
    obtain ⟨hac, hside⟩ := wide_edge a c h hw
    exact hs' hac hside
  · have key : ∀ x y, Relation.TransGen (wide true).PreservedRfBar x y → s y → x < y := by
      intro x y h
      induction h with
      | single h => exact fun hy => (wide_edge _ _ h (hs x _ hy).1).1
      | tail _ h ih =>
        intro hy
        obtain ⟨hw, hs'⟩ := hs _ _ hy
        obtain ⟨hab, hside⟩ := wide_edge _ _ h hw
        exact lt_trans (ih (hs' hab hside)) hab
    exact lt_irrefl e (key e e h he)

/-- The writes 0 and 4 of `wide true` are reached. -/
theorem wide_reached04 : Replay.Reached (wide true).PreservedRfBar 0 ∧
    Replay.Reached (wide true).PreservedRfBar 4 :=
  ⟨wide_reached_of (fun e => e = 0) (by decide) rfl,
    wide_reached_of (fun e => e = 3 ∨ e = 4) (by decide) (.inr rfl)⟩

/-- The wait 1 of `wide true` holds itself (`Cand.BarHold`): no event arrives at its barrier and its
thread does not exit. -/
theorem wide_hold1 : (wide true).BarHold 1 1 :=
  ⟨by decide, 0, ⟨⟨rfl, rfl⟩, rfl⟩, fun ⟨a, ha, _⟩ => (wide_not_arrive_exit true a).1 ha,
    .inr ⟨rfl, fun y _ => (wide_not_arrive_exit true y).2⟩⟩

/-- **The fence 2 of `wide true` is not reached**: the wait 1 before it in kept program order holds
itself (`wide_hold1`). -/
theorem wide_unreached2 : ¬ Replay.Reached (wide true).PreservedRfBar 2 := fun h =>
  Replay.not_reached_of_cycle (e := (1 : Fin 5)) (.single (.inr (.inr (.inl (.inr wide_hold1)))))
    (Replay.Reached.of_rel (e₂ := (2 : Fin 5))
      (.inl ⟨⟨by decide, by decide⟩, .inl (by unfold Label.Plain; decide)⟩) h)

/-- Among the reached events of `wide true`, an edge of base causality into the thread 1 comes
from the thread 1, forwards (the fence 2 is unreached, `wide_unreached2`). -/
theorem wide_edge34 (fp : FenceProxy) : ∀ x y : Fin 5,
    ((wide true).restrict (Replay.Reached (wide true).PreservedRfBar)).po x y ∨
      ((wide true).restrict (Replay.Reached (wide true).PreservedRfBar)).SW fp x y →
    (y = (3 : Fin 5) ∨ y = (4 : Fin 5)) → (x = (3 : Fin 5) ∨ x = (4 : Fin 5)) ∧ x < y := by
  rintro x y (⟨-, -, hlt, hside⟩ | ⟨hfx, hfy, hx, -, hlt, -⟩ | ⟨-, hw, -⟩ | ⟨w, r, -, ⟨hr, -⟩, -⟩) hy
  · refine ⟨?_, hlt⟩
    revert hlt hside
    rcases hy with rfl | rfl <;> revert x <;> decide
  · exfalso
    have hx2 : x = 2 := by
      clear hx
      revert hfx hfy hlt
      unfold Label.IsFenceSC
      rcases hy with rfl | rfl <;> revert x <;> decide
    subst hx2
    exact wide_unreached2 hx
  · rcases hy with rfl | rfl <;> exact absurd hw (by decide)
  · exact absurd hr (wide_not_read true r)

/-- Among the reached events of `wide true`, no edge of base causality ends at the write 0. -/
theorem wide_edge0 (fp : FenceProxy) : ∀ x : Fin 5,
    ¬ (((wide true).restrict (Replay.Reached (wide true).PreservedRfBar)).po x (0 : Fin 5) ∨
      ((wide true).restrict (Replay.Reached (wide true).PreservedRfBar)).SW fp x (0 : Fin 5)) := by
  rintro x (⟨-, -, hlt, -⟩ | ⟨-, hf, -⟩ | ⟨-, hw, -⟩ | ⟨w, r, -, ⟨hr, -⟩, -⟩)
  · exact Nat.not_lt_zero _ hlt
  · exact absurd hf (by unfold Label.IsFenceSC; decide)
  · exact absurd hw (by decide)
  · exact absurd hr (wide_not_read true r)

/-- **The writes of `wide true` are related neither way by causality order among reached events,
and are not morally strong** (every fence proxy reading and shape; `Cand.RRacy`), though raw
causality orders them (`wide_cause`). -/
theorem wide_rRacy (fp : FenceProxy) (cs : CausalityShape) : (wide true).RRacy fp cs 0 4 := by
  have hb : ∀ z, ¬ ((wide true).restrict
      (Replay.Reached (wide true).PreservedRfBar)).Base fp z (0 : Fin 5) := fun z h => by
    cases h with
    | single h => exact wide_edge0 fp _ h
    | tail _ h => exact wide_edge0 fp _ h
  refine ⟨?_, ?_, fun h => h.1.elim (fun h => absurd h (by decide)) fun h =>
    absurd h.1 (by unfold Label.Strong; decide)⟩
  · rintro ⟨-, -, h | ⟨z, hs, h⟩⟩
    · exact absurd (rank_of (p := fun e : Fin 5 => e = 3 ∨ e = 4) (t := Fin.val)
        (wide_edge34 fp) h.1 (.inr rfl)).1 (by decide)
    · obtain ⟨hz, hlt⟩ := rank_of (p := fun e : Fin 5 => e = 3 ∨ e = 4) (t := Fin.val)
        (wide_edge34 fp) h.1 (.inr rfl)
      rcases hs with ho | ⟨-, ℓ, -, -, ⟨w', hrf, -⟩ | ⟨hr, -⟩⟩ | ⟨-, -, -, -, -, hwz⟩
      · cases ho with
        | single h => obtain ⟨-, ℓ, h⟩ := h; exact wide_not_read true _ h.2.2.2.1
        | tail _ h => obtain ⟨-, ℓ, h⟩ := h; exact wide_not_read true _ h.2.2.2.1
      · exact wide_not_read true _ hrf.2.2.2.1
      · exact wide_not_read true 0 hr
      · revert hwz hlt
        unfold Label.IsWrite
        rcases hz with rfl | rfl <;> decide
  · rintro ⟨-, -, h | ⟨z, -, h⟩⟩
    · exact hb _ h.1
    · exact hb _ h.1

/-- `wide true` is an execution of `Ax` under `stuckObs` at every option, numeric rules and launch:
its interleaving is valid with no raw data race (`tsc_ptx95`), and its causal waits go forwards. -/
theorem wide_mem_ax (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨wide true, rfl⟩ : (ptxSpace (prog (wide true)) (stuckObs _)).Exec L) ∈
      (Ax (PTX95 (prog (wide true)) (stuckObs _) o) N).execs L :=
  (⟨tsc_ptx95 o (wide_valid true) ((wide_not_raw true _ _).1), wide_reached_dep true⟩ : _ ∧ _)

/-- The writes of `wide true` are a mixed-size race of `PTX95` (every observations, option and
launch; `PTX95.mixedSizeRace_iff`). -/
theorem wide_race (O : SpaceObs (prog (wide true))) (o : PTXOptions) (L : Launch) :
    (PTX95 (prog (wide true)) O o).MixedSizeRace
      (⟨wide true, rfl⟩ : (ptxSpace (prog (wide true)) O).Exec L) :=
  (PTX95.mixedSizeRace_iff _).2 ⟨0, 4, 0, ⟨(wide_conflict true).1, wide_reached04.1,
    wide_reached04.2⟩, (wide_conflict true).2, (wide_rRacy o.fenceProxy o.causality).1,
    (wide_rRacy o.fenceProxy o.causality).2.1, (wide_rRacy o.fenceProxy o.causality).2.2⟩

/-- **Audit 116 H1's regression: `PTX95` does not apply to the widened program** (every option,
numeric rules and launch), and neither does `PTX95Raw`: the one execution, admitted by `Ax` under
`stuckObs` (`wide_mem_ax`), has a mixed-size race of the contract (`wide_race`), which
applicability now excludes (`PTX95.applies_iff`). At the base a6d7ecbf `PTX95` applied, raw
causality ordering the writes through the unreached fence 2, while `PTX95Raw` did not
(scratch/s117/a/verify/R116-H1.lean's `h1_gap`). `PTX95Raw` does not read `Cand.MixedRace` of
the raw executions either: `wide true` has none (`wide_not_raw`) and `PTX95Raw` does not apply
(scratch/s118/a/verify/R117-L1.lean). -/
theorem wide_not_applies (o : PTXOptions) (N : NumRules) (L : Launch) :
    ¬ (PTX95 (prog (wide true)) (stuckObs _) o).Applies L ∧
      ¬ (PTX95Raw (prog (wide true)) (stuckObs _) o N).Applies L :=
  ⟨fun h => PTX95.applies_iff.1 h _ (wide_race _ o L),
    fun h => h _ (wide_mem_ax o N L) (wide_race _ o L)⟩

/-- **BUGS.md B177** (every observations, option and launch): the statement of
`PTX95.mixedSizeRace_iff` at 4f1d8bad, with raw `Cand.Cause`, is false at `wide true`, and so is
the deleted `PTX95.MixedSizeRace.mixedRace` (a mixed-size race of the contract is one of
`Cand.MixedRace`): the contract's race (`wide_race`) is no raw one (`wide_not_raw`). Neither is
restored; `PTX95.applies_iff` relates applicability to the contract's own races. -/
theorem wide_b177 (O : SpaceObs (prog (wide true))) (o : PTXOptions) (L : Launch) :
    ¬ ((PTX95 (prog (wide true)) O o).MixedSizeRace
        (⟨wide true, rfl⟩ : (ptxSpace (prog (wide true)) O).Exec L) ↔
      ∃ a b ℓ, ((wide true).Conflict a b ℓ ∧ Replay.Reached (wide true).PreservedRfBar a ∧
        Replay.Reached (wide true).PreservedRfBar b) ∧ (wide true).PartialOverlap a b ∧
        ¬ (wide true).Cause o.fenceProxy o.causality a b ∧
        ¬ (wide true).Cause o.fenceProxy o.causality b a ∧ ¬ (wide true).MS o.fenceProxy a b) ∧
    ¬ ((PTX95 (prog (wide true)) O o).MixedSizeRace
        (⟨wide true, rfl⟩ : (ptxSpace (prog (wide true)) O).Exec L) →
      (wide true).MixedRace o.fenceProxy o.causality) := by
  refine ⟨fun h => ?_, fun h => (wide_not_raw true _ _).2 (h (wide_race O o L))⟩
  obtain ⟨a, b, ℓ, ⟨hc, -, -⟩, hp, h₁, h₂, h₃⟩ := h.1 (wide_race O o L)
  exact (wide_not_raw true _ _).2 ⟨a, b, ℓ, hc, hp, h₁, h₂, h₃⟩

/-- `wide false` has no barrier wait. -/
theorem wide_no_wait : ∀ c : Fin 5, (wideLab false c).kind ≠ .barWait := by decide

/-- Every event of `wide false` is reached: every edge goes forwards (`Cand.reached_of_order`),
since it has no barrier wait (`wide_no_wait`). -/
theorem wide_reached (e : Fin 5) : Replay.Reached (wide false).PreservedRfBar e :=
  Cand.reached_of_order (X := wide false) (fun e => e.val) (fun _ _ h => h.1)
    (fun _ _ _ h => h.1) (fun _ c h => absurd h.wait (wide_no_wait c))
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- **The race-free control: `PTX95` applies to the program of `wide false`** (every observations,
option and launch): its events are reached (`wide_reached`), so causality among reached events is
raw causality (`Cand.rcause_iff_of_reached`), which orders its partially overlapping writes
(`wide_cause`). -/
theorem wide_applies (O : SpaceObs (prog (wide false))) (o : PTXOptions) (L : Launch) :
    (PTX95 (prog (wide false)) O o).Applies L := by
  rintro X rfl ⟨x, y, ℓ, ⟨⟨hne, hx, hy, -⟩, -, -⟩, -, h₁, h₂, -⟩
  rcases wide_mem false x hx.1 with rfl | rfl <;> rcases wide_mem false y hy.1 with rfl | rfl
  · exact hne rfl
  · exact h₁ ((Cand.rcause_iff_of_reached wide_reached).2 (wide_cause false _ _))
  · exact h₂ ((Cand.rcause_iff_of_reached wide_reached).2 (wide_cause false _ _))
  · exact hne rfl

/-- **The equal-width program: `PTX95` applies to the program of `fenceRace true`** (every
observations, option and launch), at the base a6d7ecbf and now: its writes access the same bytes,
so no conflicting pair overlaps partially. Its race is a data race of the contract
(`fence_race`), unchanged: audit 116 H1 changes the mixed-size races applicability excludes, and
the equal-width tests of audit 115 H1 are about races. -/
theorem fenceRace_applies (O : SpaceObs (prog (fenceRace true))) (o : PTXOptions) (L : Launch) :
    (PTX95 (prog (fenceRace true)) O o).Applies L := by
  rintro X rfl ⟨x, y, ℓ, ⟨⟨hne, hx, hy, -⟩, -, -⟩, ⟨-, hs⟩, -⟩
  rcases fenceRace_mem true x hx.1 with rfl | rfl <;>
    rcases fenceRace_mem true y hy.1 with rfl | rfl
  · exact hne rfl
  · exact hs (by unfold Label.SameBytes; decide)
  · exact hs (by unfold Label.SameBytes; decide)
  · exact hne rfl

/-- `PTX95.not_mixedSizeRace_of_applies` and `PTX95Raw.not_mixedSizeRace_of_applies` at the
programs of `wide false` and `fenceRace true` (every observations, option, numeric rules and
launch): no raw or hardware execution has a mixed-size race of `PTX95` or of `PTX95Raw`, the raw
reading applying by `applies_raw_of_forall`. -/
example (O : SpaceObs (prog (wide false))) (O' : SpaceObs (prog (fenceRace true)))
    (o : PTXOptions) (N : NumRules) (L : Launch) :
    (∀ X ∈ (Hw (PTX95 (prog (wide false)) O o) N).execs L,
      ¬ (PTX95 (prog (wide false)) O o).MixedSizeRace X) ∧
    (∀ X ∈ (Ax (PTX95 (prog (fenceRace true)) O' o) N).execs L,
      ¬ (PTX95 (prog (fenceRace true)) O' o).MixedSizeRace X) ∧
    (∀ X ∈ (Hw (PTX95Raw (prog (wide false)) O o N) N).execs L,
      ¬ (PTX95Raw (prog (wide false)) O o N).MixedSizeRace X) ∧
    ∀ X ∈ (Ax (PTX95Raw (prog (fenceRace true)) O' o N) N).execs L,
      ¬ (PTX95Raw (prog (fenceRace true)) O' o N).MixedSizeRace X :=
  ⟨(PTX95.not_mixedSizeRace_of_applies (wide_applies O o L)).2,
    (PTX95.not_mixedSizeRace_of_applies (fenceRace_applies O' o L)).1,
    (PTX95Raw.not_mixedSizeRace_of_applies
      (applies_raw_of_forall (PTX95.applies_iff.1 (wide_applies O o L)))).2,
    (PTX95Raw.not_mixedSizeRace_of_applies
      (applies_raw_of_forall (PTX95.applies_iff.1 (fenceRace_applies O' o L)))).1⟩

/-- `Cand.RfFree.restrict` at `wide false`: the path of program order `0 → 1 → 2` through the weak
fence 1 is rf-free order of the restriction to reached events. -/
example : ((wide false).restrict (Replay.Reached (wide false).PreservedRfBar)).RfFree
    (0 : Fin 5) (2 : Fin 5) :=
  Cand.RfFree.restrict (X := wide false) (fun _ _ _ h h' => ⟨lt_trans h.1 h'.1, Eq.trans h.2 h'.2⟩)
    (.tail (b := (1 : Fin 5)) (.single (.inl ⟨by decide, by decide⟩)) (.inl ⟨by decide, by decide⟩))
    (by decide) (wide_reached 0) (wide_reached 2)

/-- info: lint_strata: 8 declarations, no violation -/
#guard_msgs in
#lint_strata PTX95.applies_iff PTX95.not_mixedSizeRace_of_applies
  PTX95Raw.not_mixedSizeRace_of_applies Cand.RfFree.restrict SizeCert.not_mixedRace
  applies_of_sizeCert wide_not_applies wide_applies

/-! ## U reads no observation of mixed-size races -/

/-- `stuckObs` observing a mixed-size race in every candidate (`SpaceObs.mixedSize` always
`True`): same admission, completion and blocking. -/
abbrev mixObs (P : Prog) : SpaceObs P := { stuckObs P with mixedSize := fun _ => True }

/-- **`Unconditional.raceFree` holds of the two-barrier program under `mixObs`** (every option and numeric rules): `quiet true`, every execution of `Ax`, has no race
(`quiet_not_race`) and keeps its frozen reads, though `mixObs` observes a mixed-size race in it.
At the base 4f1d8bad `Unconditional` failed for `Ax` and `Hw` (scratch/s116/a/verify/R115-H3.lean's
`h3_gap`): its conjunct `¬ S.mixedSize X` read the observation. -/
theorem quiet_raceFree_mix (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (mixObs (prog (quiet true)))).admits,
      ∀ X ∈ (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).execs L,
        ¬ (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).Race X ∧
          (ptxSpace (prog (quiet true)) (mixObs (prog (quiet true)))).frozenKept X := by
  rintro L - ⟨X, rfl⟩ -
  exact ⟨quiet_not_race _ o L, trivial⟩

/-- `quiet_raceFree_mix` at `Hw` (every option and numeric rules). -/
theorem quiet_raceFree_mix_hw (o : PTXOptions) (N : NumRules) :
    ∀ L ∈ (allSpec _ (mixObs (prog (quiet true)))).admits,
      ∀ X ∈ (Hw (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).execs L,
        ¬ (Hw (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).Race X ∧
          (ptxSpace (prog (quiet true)) (mixObs (prog (quiet true)))).frozenKept X := by
  rintro L - ⟨X, rfl⟩ -
  exact ⟨quiet_not_race _ o L, trivial⟩

/-- **U excludes the mixed-size races of `PTX95`, for `Ax`** (`Unconditional.not_of_race` at
`Contract.MixedSizeRace`, a race by `Contract.MixedSizeRace.race`; every program,
observations, option, numeric rules and spec), which are those of reached events
(`PTX95.mixedSizeRace_iff`). -/
theorem not_mixedSizeRace_ax {P : Prog} {O : SpaceObs P} (o : PTXOptions) (N : NumRules)
    {Sp : Spec (ptxSpace P O)} (h : Unconditional (Ax (PTX95 P O o) N) Sp) :
    ∀ L ∈ Sp.admits, ∀ X ∈ (Ax (PTX95 P O o) N).execs L, ¬ (PTX95 P O o).MixedSizeRace X :=
  h.not_of_race fun _ h => h.race

/-- **The same for `Hw`** (every program, observations, option, numeric rules and
spec). -/
theorem not_mixedSizeRace_hw {P : Prog} {O : SpaceObs P} (o : PTXOptions) (N : NumRules)
    {Sp : Spec (ptxSpace P O)} (h : Unconditional (Hw (PTX95 P O o) N) Sp) :
    ∀ L ∈ Sp.admits, ∀ X ∈ (Hw (PTX95 P O o) N).execs L, ¬ (PTX95 P O o).MixedSizeRace X :=
  h.not_of_race fun _ h => h.race

/-! ## The old strength of U, versioned -/

/-- `quiet true` is an execution of `Ax` under `mixObs` at every launch, option and numeric
rules (`quiet_allowed`, `quiet_reached_dep`). -/
theorem quiet_mix_mem_ax (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (mixObs (prog (quiet true)))).Exec L) ∈
      (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).execs L :=
  (⟨quiet_allowed true o, quiet_reached_dep true⟩ : _ ∧ _)

/-- **U holds of the two-barrier program under `mixObs`, for `Ax`** (every option
and numeric rules): no fault, no race (`quiet_raceFree_mix`), the postcondition `True` and no
blocking-only premise, at `allSpec`. -/
theorem quiet_unconditional_mix (o : PTXOptions) (N : NumRules) :
    Unconditional (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N)
      (allSpec _ (mixObs (prog (quiet true)))) :=
  ⟨fun _ _ _ _ ⟨_, h⟩ => h, quiet_raceFree_mix o N, fun _ _ _ _ _ => trivial, fun h => h.elim⟩

/-- `quiet_unconditional_mix` at `Hw` (every option and numeric rules). -/
theorem quiet_unconditional_mix_hw (o : PTXOptions) (N : NumRules) :
    Unconditional (Hw (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N)
      (allSpec _ (mixObs (prog (quiet true)))) :=
  ⟨fun _ _ _ _ ⟨_, h⟩ => h, quiet_raceFree_mix_hw o N, fun _ _ _ _ _ => trivial,
    fun h => h.elim⟩

/-- **The old strength fails there, for `Ax`** (every option and numeric rules):
`mixObs` observes a mixed-size race in `quiet true`, an execution (`quiet_mix_mem_ax`), so
`UnconditionalMixed` fails where `Unconditional` holds (`quiet_unconditional_mix`). -/
theorem quiet_not_unconditionalMixed (o : PTXOptions) (N : NumRules) :
    ¬ UnconditionalMixed (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N)
        (allSpec _ (mixObs (prog (quiet true)))) := fun h =>
  h.2 Handoff.ctaL (Set.mem_univ _) _ (quiet_mix_mem_ax o N _) trivial

/-- **The same for `Hw`** (every option and numeric rules): the execution of
`quiet_mix_mem_ax` is one of `Hw` (`Ax_sub_Hw`). -/
theorem quiet_not_unconditionalMixed_hw (o : PTXOptions) (N : NumRules) :
    ¬ UnconditionalMixed (Hw (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N)
        (allSpec _ (mixObs (prog (quiet true)))) := fun h =>
  h.2 Handoff.ctaL (Set.mem_univ _) _ (Ax_sub_Hw PTX95.survivorsRaw (quiet_mix_mem_ax o N _))
    trivial

/-- **The observer law of `Unconditional.mixed` fails under `mixObs`** (every
option and numeric rules): with it, `quiet_unconditional_mix` would give the old strength, which
`quiet_not_unconditionalMixed` refutes. -/
theorem mix_law_fails (o : PTXOptions) (N : NumRules) :
    ¬ ∀ {L} (X : (ptxSpace (prog (quiet true)) (mixObs (prog (quiet true)))).Exec L),
      (ptxSpace (prog (quiet true)) (mixObs (prog (quiet true)))).mixedSize X →
        (Ax (PTX95 (prog (quiet true)) (mixObs (prog (quiet true))) o) N).Race X := fun h =>
  quiet_not_unconditionalMixed o N ((quiet_unconditional_mix o N).mixed h)

/-- **`Unconditional.mixed` at `stuckObs`, for `Ax`** (every option and numeric
rules): `stuckObs` observes no mixed-size race, so the observer law holds, and U of `quiet true`
(`quiet_raceFree_u`) gives the old strength. -/
theorem quiet_unconditionalMixed (o : PTXOptions) (N : NumRules) :
    UnconditionalMixed (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N)
      (allSpec _ (stuckObs (prog (quiet true)))) :=
  Unconditional.mixed
    ⟨fun _ _ _ _ ⟨_, h⟩ => h, quiet_raceFree_u o N, fun _ _ _ _ _ => trivial, fun h => h.elim⟩
    fun _ h => h.elim

/-- **`Unconditional.mixed` at `stuckObs`, for `Hw`** (every option and numeric
rules), from `quiet_raceFree_u_hw`. -/
theorem quiet_unconditionalMixed_hw (o : PTXOptions) (N : NumRules) :
    UnconditionalMixed (Hw (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N)
      (allSpec _ (stuckObs (prog (quiet true)))) :=
  Unconditional.mixed
    ⟨fun _ _ _ _ ⟨_, h⟩ => h, quiet_raceFree_u_hw o N, fun _ _ _ _ _ => trivial,
      fun h => h.elim⟩
    fun _ h => h.elim

/-- `UnconditionalMixed.raceFree` at `quiet_unconditionalMixed`: the three conjuncts of the old
field of U at the one execution of `quiet true`, at every launch, option and numeric rules. -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    ¬ (Ax (PTX95 (prog (quiet true)) (stuckObs (prog (quiet true))) o) N).Race
        (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).Exec L) ∧
      ¬ (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).mixedSize
        (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).Exec L) ∧
      (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).frozenKept
        (⟨quiet true, rfl⟩ : (ptxSpace (prog (quiet true)) (stuckObs (prog (quiet true)))).Exec L) :=
  (quiet_unconditionalMixed o N).raceFree L (Set.mem_univ _) _
    (⟨quiet_allowed true o, quiet_reached_dep true⟩ : _ ∧ _)

/-- **`UnconditionalMixed.hw` on the R-MIXED-RAW route** (every program,
observations, option, numeric rules and spec): `PTX95Raw` applies at every admitted launch by
`Unconditional.applies_raw`, so the old strength of the raw model reaches its hardware
admission. -/
theorem unconditionalMixed_hw_raw {P : Prog} {O : SpaceObs P} (o : PTXOptions) (N : NumRules)
    {Sp : Spec (ptxSpace P O)} (h : UnconditionalMixed (Ax (PTX95 P O o) N) Sp) :
    UnconditionalMixed (Hw (PTX95Raw P O o N) N) Sp :=
  UnconditionalMixed.hw (C := PTX95Raw P O o N) h h.1.applies_raw

/-- `unconditionalMixed_hw_raw` at `quiet true` under `stuckObs` (`quiet_unconditionalMixed`). -/
example (o : PTXOptions) (N : NumRules) :
    UnconditionalMixed (Hw (PTX95Raw (prog (quiet true)) (stuckObs (prog (quiet true))) o N) N)
      (allSpec _ (stuckObs (prog (quiet true)))) :=
  unconditionalMixed_hw_raw o N (quiet_unconditionalMixed o N)

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata UnconditionalMixed.hw

end GPUCore.Tests.PTXRace
