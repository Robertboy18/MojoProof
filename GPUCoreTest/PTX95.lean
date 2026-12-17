module

public import GPUCore.PTXLaws

/-!
# The PTX 9.5 contract

LANES.md A8's tests of GPUCore/PTX95.lean, with exact messages. Each general theorem is used at
two options or on two litmus programs.

* Two-event candidates: `mixed`, weak writes of two threads to the bytes 0-3 and 2-3, a mixed-size
  data race under every option, so `PTX95` applies to its program at no option and launch;
  `ordered`, the same writes in one thread in program order, and `uniform`, weak writes of two
  threads to the bytes 0-3, both with a size certificate, so `PTX95` and `PTX95Raw` apply to their
  programs at every option and launch. `SizeCert.of_singleGranule` at `uniform` (one region of
  4-byte granules) and at `split` (writes to the bytes 0-3 and 8-15, in a region of 4-byte granules
  and one of 8-byte granules).
* Audit 117 M7 and BUGS.md B181: `applies_of_sizeCert_at` asks transitive program order at the
  one launch, so `PTX95` applies to `twoDev` at the device 0, where its candidate is `ordered`,
  though `chain`, its candidate elsewhere, has a program order that is not transitive
  (`chain_not_trans`, `twoDev_applies`); `applies_of_singleGranule` asks none (`chain_applies`,
  `uniform`, `split`). `Interleaving.po_trans` at `ordTr` and `chainTr`, two interleavings of
  two and three events. At the tip 3383bd64 `applies_of_sizeCert` applied to neither `twoDev`
  nor `prog chain` (scratch/s118/a/verify/R117-M7.lean).
* The `Provides` instances, `PTX95.survivorsRaw`, and the anti-monotonicity theorems at
  `PTXOptions.bot` below a `PTXOptions.top`; `PTXOptions.tops` has 16 members, and options with
  different fence proxy readings are unordered.
* T-SC: `seq3`, three weak writes of one thread to the bytes 0-3, 2-5 and 4-7, of which the first
  and the last do not overlap, and `strong2`, relaxed system-scope writes of two threads to the
  bytes 0-3; both interleavings are race-free and valid, so `tsc_ptx95` makes their
  candidates consistent under every option.
* Serial read-modify-writes: `cyc`, relaxed system-scope read-modify-writes of two
  threads to the bytes 0-3, the first before the second in coherence and each reading the other,
  satisfies the clauses of 247903c5 (`AllowedOld`) at `PTXOptions.bot`, and exactly at the options
  with SC per location derived and no No-Thin-Air clause (`cyc_allowedOld_iff`),
  and those of no option today, and breaks the law `rmwAtomic`; `rmw2`, the same two in trace order, the first reading
  the initial value and the second the first, is allowed at `low` and `text` (`tsc_ptx95`).
* Initial values: `cyc0`, `cyc` with no reads-from, both read-modify-writes reading
  the initial value, satisfied every option's clauses at d4f985cb and satisfies `RmwSerial` at
  none today, and breaks the law `rmwAtomic`; `stale`, one thread that writes the bytes 0-3 and
  then reads their initial value, breaks `CausalityAx` and the law `noReadStale` at every option
  and SC per location at every fence proxy reading; `fresh`, the same thread with its read reading
  the write, is allowed at `low` and `text`. `Cand.rmwSerial_after`, `Cand.rmw_init` and
  `Cand.rmwSerial_source` at `rmw2` and `rmw3`, three serial read-modify-writes in trace order.
* The other theorems of GPUCore/PTX95.lean, each at two instances: two options, two Fence-SC
  values, two field types, two memory kinds, or the candidates of two litmus programs.
* `ordAcyclic` (BUGS.md B120): `barCycle`, a thread that waits at a barrier, reads and then
  arrives at the barrier, is allowed at `low` and `text`, its read precedes itself in causality
  order, and `PTX95` provides `ordAcyclic` at neither. Round 96: the proposed condition
  `OwnArriveFirst` (a thread waits at a barrier phase only after its own arrive) does not give
  `ordAcyclic`: `barCross` (two threads whose barriers cross) keeps it, satisfies every option's
  clauses (`allowed_of_quiet`) and has a read before itself in causality order; `poCycle` (a
  program-order cycle, no barrier) keeps it too and did until audit 106 H3, which makes program
  order a strict order (`Cand.PoOrder`), so it satisfies no option's clauses now. `Interleaving.ordAcyclic` and `PTX95.provides_ordAcyclic` at
  `rmw2` and `fresh`.
* D1's laws (audit GPU-01): `PTX95.provides_chain` at both endpoint rules; the regression
  `rmw2_d1Laws` (and `fresh_d1Laws`): a raw-consistent candidate, and D1's laws at every endpoint
  rule; `PTX95.not_d1Laws` at `barCycle`; `noSameCta`, `PTX95` without its same-CTA chain, has
  D1's laws at the generic rule and at no set holding the same-CTA rule (`noSameCta_d1Laws`).
* Checked ordering certificates: no certificate has the empty witness
  (`emptyWitness_rejected`); `genCert`'s check under `PTX95.stepMeaning` passes on `seq3` and
  `fresh` for a pair in trace order, so `OrderCert.ord` orders it (`seq3_genCert_ord`,
  `fresh_genCert_ord`), and fails for the pair the other way (`seq3_genCert_not_orders`).
* The shared meaning of `ordAcyclic` (audit GPU-03): `Provides.ordAcyclic_sound` at `PTX95`
  (`PTX95.lawSound`) on the programs of `rmw2` and `fresh`, with `Contract.OrdAcyclic.asymm`.
* Scope ids across GPUs (audit GPU-06): a CTA (cluster) id names a CTA (cluster) of its GPU, so
  the CTA-scope write `gpuWr 0` of the GPU 0 includes no thread of the GPU 1 with the same CTA
  and cluster ids, an arrive and a wait of the CTA 0 on two GPUs do not synchronize, and
  `twoGpus`, the writes `gpuWr 0` and `gpuWr 1`, has a data race under every option
  (`twoGpus_race`, `twoGpus_contract_race`); on one GPU the same writes are in no data race
  (`oneGpu_not_racy`).
* Thread identity: `crossPo`, `twoGpus0` with a program-order edge across GPUs,
  is not well formed (`crossPo_not_wf`, `crossPo_not_allowed`), so the edge cannot hide
  `twoGpus0`'s race (`crossPo_not_racy`); both threads 0 of `exits`, an exit in each of the CTAs
  0 and 1, are done in `ptxSpace` (`exits_done`), and the thread 0 of the CTA 1 of `exitWrite`, a
  write there and an exit in the CTA 0, is not (`exitWrite_not_done`).
* Progress agents: `allExits`, exits of one thread indexed by `ℕ` with no last
  one, is infinite and not done (`allExits_not_done`), and `starve`, one thread running forever
  and the thread of the same number in another CTA starved, is not thread-fair under the model
  that guarantees every started thread (`starve_not_threadFair`).
* `#footprint` of a toy D1-shaped statement prints the stated clauses and readings of `PTX95`;
  `#lint_strata` and `#print axioms` of the theorems here.
-/

public section

namespace GPUCore.Tests.PTX95

open PTX

/-- Observations of the candidates of `P` with nothing blocked, launchable, killed, faulted,
awaited or on a device; every execution complete and frozen-kept; admitting the candidates every
event of which is reached (`SpaceObs.replayed_of_admissible`, audit 109 H1: before, every
candidate); one word and word class. -/
@[expose] def obs (P : Prog) : SpaceObs P where
  blocked := fun _ _ => False
  launchable := fun _ _ => False
  complete := fun _ => True
  mixedSize := fun _ => False
  frozenKept := fun _ => True
  killed := fun _ => False
  fault := fun _ _ => False
  countedSteps := fun _ => ⊤
  card_le_countedSteps := fun _ => le_top
  resClosed := fun _ => True
  prefixRunnable := fun _ _ => False
  prefixLaunchable := fun _ _ => False
  device := fun _ => False
  Word := Unit
  WordClass := Unit
  awaited := fun _ _ => False
  memKind := fun _ _ => .device
  wordClass := fun _ _ => ()
  coFrFinite := fun _ _ => True
  admissible := fun _ X => ∀ e, Replay.Reached X.1.PreservedRfBar e
  replayed_of_admissible h e := (h e).mono fun _ _ => Cand.PreservedRfDep.le

/-- The program whose one candidate, at every launch, is `X`. -/
@[expose] def prog (X : Cand) : Prog := ⟨fun _ Y => Y = X⟩

/-- A write with the qualifier `s` at system scope by the thread `t` (in the CTA `t`, cluster 0 and
GPU 0), naming no proxy, to the `n` bytes of device memory from `a`. -/
@[expose] def wr (s : Sem) (t a n : ℕ) : Label :=
  { kind := .write, sem := s, scope := .sys, thread := t, cta := t, cluster := 0, gpu := 0,
    proxy := none, addr := a, size := n, bar := 0, phase := 0, mem := .device }

/-- The candidate of two events with the labels `l` and the program order `p`, with no reads-from,
coherence, Fence-SC order or dependency. -/
@[expose] def cand2 (l : Fin 2 → Label) (p : Fin 2 → Fin 2 → Prop) : Cand where
  E := Fin 2
  lab := l
  po := p
  rf := fun _ _ _ => False
  co := fun _ _ => False
  sc := fun _ _ => False
  dep := fun _ _ => False
  sdep := fun _ _ => False

/-- Weak writes of the threads 0 and 1 to the bytes 0-3 and 2-3, unordered. -/
@[expose] def mixed : Cand := cand2 (fun i => wr .weak i.val (2 * i.val) (4 - 2 * i.val)) fun _ _ => False

/-- Weak writes of the thread 0 to the bytes 0-3 and then 2-3. -/
@[expose] def ordered : Cand := cand2 (fun i => wr .weak 0 (2 * i.val) (4 - 2 * i.val)) (· < ·)

/-- Every event of a two-event candidate with no barrier wait whose program order goes forward is
reached (`Replay.Reached` at `Cand.PreservedRfBar`), by `Cand.reached_of_order` at
the event's number. -/
theorem cand2_reached {l : Fin 2 → Label} {p : Fin 2 → Fin 2 → Prop} (hp : ∀ a b, p a b → a < b)
    (hl : ∀ i, (l i).kind ≠ .barWait) (e : Fin 2) : Replay.Reached (cand2 l p).PreservedRfBar e :=
  Cand.reached_of_order (X := cand2 l p) (fun e => e.val) hp (fun _ _ _ h => False.elim h)
    (fun _ b h => absurd h.wait (hl b)) (fun _ _ h => h.elim False.elim False.elim)
    (fun _ => Set.toFinite (α := Fin 2) _) e

/-- Every event of `mixed` is reached. -/
theorem mixed_reached (e : Fin 2) : Replay.Reached mixed.PreservedRfBar e :=
  cand2_reached (fun _ _ h => False.elim h) (fun _ => (by decide : Kind.write ≠ .barWait)) e

/-- Every event of `ordered` is reached. -/
theorem ordered_reached (e : Fin 2) : Replay.Reached ordered.PreservedRfBar e :=
  cand2_reached (fun _ _ h => h) (fun _ => (by decide : Kind.write ≠ .barWait)) e

/-- Weak writes of the threads 0 and 1 to the bytes 0-3, unordered. -/
@[expose] def uniform : Cand := cand2 (fun i => wr .weak i.val 0 4) fun _ _ => False

/-- Every event of `uniform` is reached. -/
theorem uniform_reached (e : Fin 2) : Replay.Reached uniform.PreservedRfBar e :=
  cand2_reached (fun _ _ h => False.elim h) (fun _ => (by decide : Kind.write ≠ .barWait)) e

/-! ## A mixed-size race, and two size certificates -/

/-- `mixed` has no base causality order under any fence proxy reading: it has no program order,
Fence-SC order, barrier or release. -/
theorem mixed_base (fp : FenceProxy) {a b : Fin 2} : ¬ mixed.Base fp a b := by
  have hs : ∀ x y : Fin 2, ¬ (mixed.po x y ∨ mixed.SW fp x y) := by
    rintro x y (h | ⟨⟨h, -⟩, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
    · exact h
    · cases h
    · cases h
    · rcases h with h | h | h <;> cases h
  intro h
  induction h with
  | single h => exact hs _ _ h
  | tail _ h _ => exact hs _ _ h

/-- `mixed` has no causality order under any option. -/
theorem mixed_cause (fp : FenceProxy) (cs : CausalityShape) {a b : Fin 2} :
    ¬ mixed.Cause fp cs a b := by
  rintro (h | ⟨_, -, h⟩) <;> exact mixed_base fp h.1

/-- `mixed` has a mixed-size data race under every fence proxy reading and causality shape. -/
theorem mixed_race (fp : FenceProxy) (cs : CausalityShape) : mixed.MixedRace fp cs := by
  refine ⟨(0 : Fin 2), (1 : Fin 2), 2, ⟨(by decide : (0 : Fin 2) ≠ 1), ⟨.inr (.inl rfl), by decide, by decide⟩,
    ⟨.inr (.inl rfl), by decide, by decide⟩, .inl (.inl rfl)⟩,
    ⟨⟨2, ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩⟩,
      fun h => absurd h.1 (by decide)⟩, mixed_cause fp cs, mixed_cause fp cs, ?_⟩
  rintro ⟨h | ⟨h, -⟩, -⟩
  · exact absurd h (by decide)
  · exact h rfl

/-- `PTX95` applies to the program of `mixed` at no option and launch: its one execution has a
mixed-size race of the contract (`PTX95.applies_iff`, `PTX95.mixedSizeRace_iff_of_reached`). -/
theorem mixed_not_applies (o : PTXOptions) (L : Launch) :
    ¬ (PTX95 (prog mixed) (obs _) o).Applies L :=
  fun h => PTX95.applies_iff.1 h ⟨mixed, rfl⟩
    ((PTX95.mixedSizeRace_iff_of_reached mixed_reached).2 (mixed_race o.fenceProxy o.causality))

/-- `mixed`, as an execution of its program, has a mixed-size race under every option
(`PTX95.mixedSizeRace_iff_of_reached`: its events are reached, `mixed_reached`), and so a race. -/
theorem mixed_contract_race (o : PTXOptions) (L : Launch) :
    (PTX95 (prog mixed) (obs _) o).Race (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) :=
  ((PTX95.mixedSizeRace_iff_of_reached mixed_reached).2 (mixed_race _ _)).race

/-- `PTX95.race_iff_of_reached` on `mixed`: its race under `PTX95 o` is a data race of the
candidate, whose events are reached (`mixed_reached`; audit 115 H1 deleted `PTX95.Race.dataRace`,
false when an unreached fence orders two reached events). -/
example (o : PTXOptions) (L : Launch) : mixed.DataRace o.fenceProxy o.causality :=
  (PTX95.race_iff_of_reached mixed_reached).1 (mixed_contract_race o L)

/-- `PTX95.mixedSizeRace_iff_of_reached` on `mixed`, at every option. -/
example (o : PTXOptions) (L : Launch) (h : (PTX95 (prog mixed) (obs _) o).MixedSizeRace
    (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L)) :
    mixed.MixedRace o.fenceProxy o.causality :=
  (PTX95.mixedSizeRace_iff_of_reached mixed_reached).1 h

/-- `PTX95.mixedSizeRace_iff_of_reached` on `ordered`, at the bottom option of the generic proxy
and `rfFr`. -/
example (L : Launch) (h : (PTX95 (prog ordered) (obs _) (PTXOptions.bot .generic .rfFr)).MixedSizeRace
    (⟨ordered, rfl⟩ : (ptxSpace (prog ordered) (obs _)).Exec L)) :
    ordered.MixedRace (PTXOptions.bot .generic .rfFr).fenceProxy
      (PTXOptions.bot .generic .rfFr).causality :=
  (PTX95.mixedSizeRace_iff_of_reached ordered_reached).1 h

/-- `ordered` has a size certificate: its two writes act in the generic proxy and are in program
order. -/
theorem ordered_cert : SizeCert (prog ordered) := by
  refine ⟨?_⟩
  rintro L X rfl a b ℓ ⟨hne, -⟩ -
  refine ⟨.inl rfl, .inl rfl, rfl, ?_⟩
  rcases @lt_trichotomy (Fin 2) _ a b with h | h | h
  · exact .inl (Relation.TransGen.single (.inl h))
  · exact absurd h hne
  · exact .inr (Relation.TransGen.single (.inl h))

/-- `uniform` has a size certificate: its two writes access the same bytes, so no pair overlaps
partially. -/
theorem uniform_cert : SizeCert (prog uniform) := by
  refine ⟨?_⟩
  rintro L X rfl a b ℓ - ⟨-, h⟩
  exact absurd ⟨rfl, rfl⟩ h

/-- The program order of every candidate of `prog X` is transitive when that of `X` is. -/
theorem prog_poTrans {X : Cand} (h : ∀ a b d : X.E, X.po a b → X.po b d → X.po a d) :
    ∀ L Y, (prog X).cands L Y → ∀ a b d : Y.E, Y.po a b → Y.po b d → Y.po a d := by
  rintro L Y rfl
  exact h

/-- The program order of `ordered` is transitive. -/
theorem ordered_po_trans : ∀ a b d : ordered.E, ordered.po a b → ordered.po b d → ordered.po a d :=
  fun _ _ _ h h' => lt_trans (α := Fin 2) h h'

/-- The program order of the candidates of the program of `ordered` is transitive. -/
theorem ordered_poTrans :
    ∀ L Y, (prog ordered).cands L Y → ∀ a b d : Y.E, Y.po a b → Y.po b d → Y.po a d :=
  prog_poTrans ordered_po_trans

/-- `PTX95` applies to the program of `ordered` at every option and launch
(`applies_of_sizeCert_at`, with transitive program order at the launch). -/
example (o : PTXOptions) (L : Launch) : (PTX95 (prog ordered) (obs _) o).Applies L :=
  applies_of_sizeCert_at ordered_cert L (ordered_poTrans L) o

/-- `SizeCert.not_mixedRace` at `ordered` and `uniform`: their candidates have no mixed-size race
of raw causality order, under every fence proxy reading and shape (the strength of
`applies_of_sizeCert` before audit 116 H1). -/
example (fp : FenceProxy) (cs : CausalityShape) (L : Launch) :
    ¬ ordered.MixedRace fp cs ∧ ¬ uniform.MixedRace fp cs :=
  ⟨ordered_cert.not_mixedRace fp cs L ordered rfl,
    uniform_cert.not_mixedRace fp cs L uniform rfl⟩

/-- `Cand.RfFree.restrict` at the writes of `ordered`: program order from 0 to 1 is rf-free order of
its restriction to its reached events. -/
example : (ordered.restrict (Replay.Reached ordered.PreservedRfBar)).RfFree (0 : Fin 2) (1 : Fin 2) :=
  Cand.RfFree.restrict ordered_po_trans
    (.single (.inl (show (0 : Fin 2) < 1 by decide))) (show (0 : Fin 2) ≠ 1 by decide)
    (ordered_reached 0) (ordered_reached 1)

/-- `PTX95.applies_iff` and `PTX95.not_mixedSizeRace_of_applies` at the programs of `ordered` and
`mixed` (every option, numeric rules and launch): the execution `ordered`, admitted or not, has no
mixed-size race of `PTX95`, since `PTX95` applies; `PTX95` does not apply to `mixed`, whose
execution has one. -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    ¬ (PTX95 (prog ordered) (obs _) o).MixedSizeRace
        (⟨ordered, rfl⟩ : (ptxSpace (prog ordered) (obs _)).Exec L) ∧
      (∀ X ∈ (Ax (PTX95 (prog ordered) (obs _) o) N).execs L,
        ¬ (PTX95 (prog ordered) (obs _) o).MixedSizeRace X) ∧
      ¬ ∀ X : (ptxSpace (prog mixed) (obs _)).Exec L,
        ¬ (PTX95 (prog mixed) (obs _) o).MixedSizeRace X :=
  ⟨PTX95.applies_iff.1 (applies_of_sizeCert_at ordered_cert L (ordered_poTrans L) o) _,
    (PTX95.not_mixedSizeRace_of_applies
      (applies_of_sizeCert_at ordered_cert L (ordered_poTrans L) o)).1,
    fun h => mixed_not_applies o L (PTX95.applies_iff.2 h)⟩

/-- `PTX95Raw` applies to the program of `ordered` at every option, numeric interpretation and
launch. -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (PTX95Raw (prog ordered) (obs _) o N).Applies L :=
  PTX95Raw.applies_of_raw fun X _ h => by
    obtain ⟨Y, rfl⟩ := X
    exact applies_of_sizeCert_at (O := obs _) ordered_cert L (ordered_poTrans L) o _ rfl h

/-- Weak writes of the thread 0 to the bytes 0-3 and of the thread 1 to the bytes 8-15, unordered:
a 4-byte word of the region of the bytes 0-7 and an 8-byte word of the region of the bytes 8-15. -/
@[expose] def split : Cand := cand2 (fun i => wr .weak i.val (8 * i.val) (4 + 4 * i.val)) fun _ _ => False

/-- The program of `uniform` accesses memory in single granules of 4 bytes in one region. -/
theorem uniform_singleGranule : (prog uniform).SingleGranule (fun _ => 0) (fun _ => 4) := by
  rintro L X rfl e -
  exact ⟨fun _ _ => rfl, rfl, rfl⟩

/-- The program of `split` accesses memory in single granules when the bytes `8 * r` to
`8 * r + 7` form the region `r`, whose granule is 4 bytes for `r = 0` and 8 bytes otherwise. -/
theorem split_singleGranule :
    (prog split).SingleGranule (fun ℓ => ℓ / 8) (fun r => if r = 0 then 4 else 8) := by
  rintro L X rfl ⟨_ | _ | n, he⟩ -
  · exact ⟨fun ℓ ⟨_, _, h⟩ => by dsimp only [split, cand2, wr] at h ⊢; omega, rfl,
      by simp [split, cand2, wr]⟩
  · exact ⟨fun ℓ ⟨_, h, h'⟩ => by dsimp only [split, cand2, wr] at h h' ⊢; omega,
      by simp [split, cand2, wr],
      by simp [split, cand2, wr]⟩
  · omega

/-- `uniform` has a size certificate from single granules. -/
example : SizeCert (prog uniform) := SizeCert.of_singleGranule uniform_singleGranule

/-- `applies_of_singleGranule` at `uniform` and `split`: `PTX95` applies to their programs at
every option and launch, from single granules, with no order premise. -/
example (o : PTXOptions) (L : Launch) : (PTX95 (prog uniform) (obs _) o).Applies L ∧
    (PTX95 (prog split) (obs _) o).Applies L :=
  ⟨applies_of_singleGranule uniform_singleGranule o L,
    applies_of_singleGranule split_singleGranule o L⟩

/-- `PTX95Raw` applies to the program of `uniform` at every option, numeric interpretation and
launch. -/
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (PTX95Raw (prog uniform) (obs _) o N).Applies L :=
  PTX95Raw.applies_of_raw fun X _ h => by
    obtain ⟨Y, rfl⟩ := X
    exact applies_of_singleGranule (O := obs _) uniform_singleGranule o L _ rfl h

/-! ## Applicability at one launch and with no order premise (BUGS.md B181) -/

/-- Three weak writes of the thread 0 to the bytes 0-3, each in program order before the next one
only: program order `a + 1 = b`, which is not transitive (`chain_not_trans`). -/
@[expose] def chain : Cand where
  E := Fin 3
  lab _ := wr .weak 0 0 4
  po a b := a.val + 1 = b.val
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The program order of a candidate need not be transitive**: in `chain`, 0 precedes 1 and 1
precedes 2, and 0 does not precede 2. -/
theorem chain_not_trans : ¬ ∀ a b d : chain.E, chain.po a b → chain.po b d → chain.po a d :=
  fun h => (by decide : (0 : Fin 3).val + 1 ≠ (2 : Fin 3).val)
    (h (0 : Fin 3) (1 : Fin 3) (2 : Fin 3) rfl rfl)

/-- The program of `chain` accesses memory in single granules of 4 bytes in one region. -/
theorem chain_singleGranule : (prog chain).SingleGranule (fun _ => 0) (fun _ => 4) := by
  rintro L X rfl e -
  exact ⟨fun _ _ => rfl, rfl, rfl⟩

/-- **Audit 117 M7's regression, the single-granule case**: `applies_of_sizeCert` does not apply
to the program of `chain` (its premise `ht` fails, `chain_not_trans`), and `PTX95` applies to it
at every option and launch by `applies_of_singleGranule`. -/
theorem chain_applies (o : PTXOptions) (L : Launch) :
    (¬ ∀ L X, (prog chain).cands L X → ∀ a b d : X.E, X.po a b → X.po b d → X.po a d) ∧
      (PTX95 (prog chain) (obs _) o).Applies L :=
  ⟨fun h => chain_not_trans (h L chain rfl), applies_of_singleGranule chain_singleGranule o L⟩

/-- A launch on the device `d` that sets no cluster. -/
@[expose] def onDevice (d : ℕ) : Launch :=
  { device := d, grid := Dim3.one, block := Dim3.one, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- The program whose candidate is `ordered` at the launches on the device 0 and `chain` at the
others. -/
@[expose] def twoDev : Prog :=
  ⟨fun L Y => (L.device = 0 ∧ Y = ordered) ∨ (L.device ≠ 0 ∧ Y = chain)⟩

/-- `twoDev` has a size certificate: `ordered`'s, and `chain`'s writes access the same bytes. -/
theorem twoDev_cert : SizeCert twoDev := by
  refine ⟨fun L X hX a b ℓ hc hp => ?_⟩
  rcases hX with ⟨-, rfl⟩ | ⟨-, rfl⟩
  · exact ordered_cert.ordered L _ rfl a b ℓ hc hp
  · exact (hp.2 ⟨rfl, rfl⟩).elim

/-- **Audit 117 M7's regression, the launch-local case**: the premise `ht` of
`applies_of_sizeCert` fails for `twoDev` (at the device 1 its candidate is `chain`), so that
theorem does not apply to it at any launch, and `PTX95` applies to it at the device 0, every
observations and option, by `applies_of_sizeCert_at` (at the device 0 its candidate is
`ordered`). -/
theorem twoDev_applies (O : SpaceObs twoDev) (o : PTXOptions) :
    (¬ ∀ L X, twoDev.cands L X → ∀ a b d : X.E, X.po a b → X.po b d → X.po a d) ∧
      (PTX95 twoDev O o).Applies (onDevice 0) :=
  ⟨fun h => chain_not_trans (h (onDevice 1) chain (.inr ⟨Nat.one_ne_zero, rfl⟩)),
    applies_of_sizeCert_at twoDev_cert (onDevice 0) (fun X hX => by
      rcases hX with ⟨-, rfl⟩ | ⟨h, -⟩
      · exact ordered_po_trans
      · exact absurd rfl h) o⟩

/-- The interleaving of `ordered`'s two writes, with no dependency. -/
@[expose] def ordTr : Interleaving := ⟨2, ordered.lab, fun _ _ => False, fun _ _ => False⟩

/-- The interleaving of `chain`'s three writes, with no dependency. -/
@[expose] def chainTr : Interleaving := ⟨3, chain.lab, fun _ _ => False, fun _ _ => False⟩

/-- `ordTr`'s program has a size certificate: its two writes act in the generic proxy and are in
program order. -/
theorem ordTr_cert : SizeCert (prog ordTr.toCand) := by
  refine ⟨?_⟩
  rintro L X rfl a b ℓ ⟨hne, -⟩ -
  refine ⟨.inl rfl, .inl rfl, rfl, ?_⟩
  rcases @lt_trichotomy (Fin 2) _ a b with h | h | h
  · exact .inl (Relation.TransGen.single (.inl ⟨h, rfl⟩))
  · exact absurd h hne
  · exact .inr (Relation.TransGen.single (.inl ⟨h, rfl⟩))

/-- `Interleaving.po_trans` at `ordTr` (two events) and at `chainTr` (three events, with `chain`'s
labels, whose program order is transitive while `chain`'s is not), and `applies_of_sizeCert` at
`ordered` and `ordTr`: `PTX95` applies to their programs at every option and launch, the premise
`ht` of `ordTr`'s from `Interleaving.po_trans`, and the first write of `chainTr` precedes the
third. -/
example (o : PTXOptions) (L : Launch) :
    (PTX95 (prog ordered) (obs _) o).Applies L ∧ (PTX95 (prog ordTr.toCand) (obs _) o).Applies L ∧
      chainTr.toCand.po (0 : Fin 3) (2 : Fin 3) :=
  ⟨applies_of_sizeCert ordered_cert ordered_poTrans o L,
    applies_of_sizeCert ordTr_cert (prog_poTrans ordTr.po_trans) o L,
    chainTr.po_trans (0 : Fin 3) (1 : Fin 3) (2 : Fin 3) ⟨by decide, rfl⟩ ⟨by decide, rfl⟩⟩

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata applies_of_sizeCert_at applies_of_singleGranule Interleaving.po_trans

/-! ## Laws and options -/

/-- The options of the PTX text as REDESIGN.md 4.6 reads it: SC per location separate, the generic
fence proxy, the shape `rf|fr`, Fence-SC over full causality, the original SC-order axioms and
semantic No-Thin-Air. -/
@[expose] def text : PTXOptions := ⟨.separate, .generic, .rfFr, .full, some false, .semantic⟩

/-- The least option with the generic fence proxy and the shape `rf|fr`. -/
@[expose] def low : PTXOptions := PTXOptions.bot .generic .rfFr

example : Provides (PTX95 (prog mixed) (obs _) low) .noReadFuture := inferInstance
example : Provides (PTX95 (prog ordered) (obs _) text) .noReadFuture := inferInstance
example : Provides (PTX95 (prog mixed) (obs _) low) .noReadStale := inferInstance
example : Provides (PTX95 (prog ordered) (obs _) text) .noReadStale := inferInstance
example : Provides (PTX95 (prog mixed) (obs _) low) .coOrd := inferInstance
example : Provides (PTX95 (prog ordered) (obs _) text) .coOrd := inferInstance
example : Provides (PTX95 (prog mixed) (obs _) low) .coTotalStrong := inferInstance
example : Provides (PTX95 (prog ordered) (obs _) text) .coTotalStrong := inferInstance
example : Provides (PTX95 (prog mixed) (obs _) low) (.rmwAtomic () () .device) :=
  PTX95.provides_rmwAtomic () () .device
example : Provides (PTX95 (prog ordered) (obs _) text) (.rmwAtomic () () .tmem) :=
  PTX95.provides_rmwAtomic () () .tmem
example : Provides (PTX95 (prog mixed) (obs _) low) (.edge .barPhase) := inferInstance
example : Provides (PTX95 (prog ordered) (obs _) text) (.edge .barPhase) := inferInstance
example : Provides (PTX95 (prog mixed) (obs _) low) (.fenceSC .absent) := PTX95.provides_fenceSC
example : Provides (PTX95 (prog ordered) (obs _) text) (.fenceSC .full) := PTX95.provides_fenceSC
example : Provides (PTX95 (prog mixed) (obs _) text) (.ntaSem .sem) := PTX95.provides_ntaSem rfl
example : Provides (PTX95 (prog ordered) (obs _) text.top) (.ntaSem .sem) :=
  PTX95.provides_ntaSem rfl
example : Provides (PTX95 (prog mixed) (obs _) { low with nta := .syntactic }) (.ntaSem .syn) :=
  PTX95.provides_ntaSyn rfl
example : Provides (PTX95 (prog ordered) (obs _) low.top) (.ntaSem .syn) :=
  PTX95.provides_ntaSyn rfl
example : (PTX95 (prog mixed) (obs _) low).SurvivorsRaw := PTX95.survivorsRaw
example : (PTX95 (prog ordered) (obs _) text).SurvivorsRaw := PTX95.survivorsRaw

example : low ≤ text := PTXOptions.bot_le text
example : low ≤ low.top := PTXOptions.le_top low
example : text ≤ text.top := PTXOptions.le_top text
example : text.top = ⟨.separate, .generic, .rfFr, .base, some false, .semantic⟩ := rfl
example : low.top = ⟨.separate, .generic, .rfFr, .base, some false, .syntactic⟩ := rfl
example : text.top ∈ PTXOptions.tops := PTXOptions.top_mem text
example : low.top ∈ PTXOptions.tops := PTXOptions.top_mem low
example : ∃ t ∈ PTXOptions.tops, text ≤ t := PTXOptions.exists_top text
example : ∃ t ∈ PTXOptions.tops, low ≤ t := PTXOptions.exists_top low
example : PTXOptions.tops.card = 16 := by decide

/-- `text.top` is strictly above `text` (`PTXOptions.top_maximal`). -/
example : ¬ text.top ≤ text := fun h => absurd (PTXOptions.top_maximal text text h) (by decide)

/-- `low.top` is strictly above `low`. -/
example : ¬ low.top ≤ low := fun h => absurd (PTXOptions.top_maximal low low h) (by decide)

/-- Options with different fence proxy readings are unordered. -/
example : ¬ low ≤ PTXOptions.bot .notGeneric .rfFr :=
  fun h => absurd (PTXOptions.Le.fenceProxy h) (by decide)

/-- Options with different causality shapes are unordered. -/
example : ¬ low ≤ PTXOptions.bot .generic .rfCoFr :=
  fun h => absurd (PTXOptions.Le.causality h) (by decide)

/-- `PTX95.anti` from `text.top` to `low`, on the program of `mixed`. -/
example {L : Launch} (X : (ptxSpace (prog mixed) (obs _)).Exec L) :
    (PTX95 _ _ text.top).Consistent X → (PTX95 _ _ low).Consistent X :=
  PTX95.anti ((PTXOptions.bot_le text).trans (PTXOptions.le_top text)) X

/-- `PTX95.anti` from `text` to `low`, on the program of `ordered`. -/
example {L : Launch} (X : (ptxSpace (prog ordered) (obs _)).Exec L) :
    (PTX95 _ _ text).Consistent X → (PTX95 _ _ low).Consistent X :=
  PTX95.anti (PTXOptions.bot_le text) X

/-- `PTX95.race_anti` from `text.top` to `low`, on the program of `mixed`. -/
example (L : Launch) :
    (PTX95 (prog mixed) (obs _) low).Race (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) :=
  PTX95.race_anti ((PTXOptions.bot_le text).trans (PTXOptions.le_top text)) _
    (mixed_contract_race text.top L)

/-- `PTX95.race_anti` from `text` to `low`, on the program of `mixed`. -/
example (L : Launch) :
    (PTX95 (prog mixed) (obs _) low).Race (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) :=
  PTX95.race_anti (PTXOptions.bot_le text) _ (mixed_contract_race text L)

/-- `PTX95.mixed_anti` from `text.top` to `low`, on the program of `mixed`. -/
example (L : Launch) : (PTX95 (prog mixed) (obs _) low).MixedSizeRace
    (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) :=
  PTX95.mixed_anti ((PTXOptions.bot_le text).trans (PTXOptions.le_top text)) _
    ((PTX95.mixedSizeRace_iff_of_reached mixed_reached).2 (mixed_race _ _))

/-- `PTX95.mixed_anti` from `text` to `low`, on the program of `mixed`. -/
example (L : Launch) : (PTX95 (prog mixed) (obs _) low).MixedSizeRace
    (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) :=
  PTX95.mixed_anti (PTXOptions.bot_le text) _
    ((PTX95.mixedSizeRace_iff_of_reached mixed_reached).2 (mixed_race _ _))

/-! ## T-SC -/

/-- Weak writes of the thread 0 to the bytes 0-3, 2-5 and 4-7, in this order, with no
dependency. -/
@[expose] def seq3 : Interleaving := ⟨3, fun i => wr .weak 0 (2 * i.val) 4, fun _ _ => False, fun _ _ => False⟩

/-- Relaxed system-scope writes of the threads 0 and 1 to the bytes 0-3, with no dependency. -/
@[expose] def strong2 : Interleaving := ⟨2, fun i => wr .relaxed i.val 0 4, fun _ _ => False, fun _ _ => False⟩

/-- `seq3` is valid: it has no dependency and no barrier. -/
theorem seq3_valid : seq3.Valid := ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- `strong2` is valid: it has no dependency and no barrier. -/
theorem strong2_valid : strong2.Valid := ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- Overlapping events of `seq3` in trace order are in causality order under every option. -/
theorem seq3_cause (fp : FenceProxy) (cs : CausalityShape) {a b : Fin 3} (h : a < b)
    (ho : (seq3.lab a).Overlap (seq3.lab b)) : seq3.toCand.Cause fp cs a b :=
  .inl ⟨.single (.inl ⟨h, rfl⟩), ho, .inl ⟨rfl, .inl ⟨Label.actsIn_generic _ fp (.inr (.inl rfl))
    (.inl rfl), Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl)⟩⟩⟩

/-- `seq3` has no data race under any fence proxy reading and causality shape. -/
theorem seq3_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ seq3.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
  rcases lt_trichotomy a b with h | h | h
  · exact h₁ (seq3_cause fp cs h ⟨ℓ, ha, hb⟩)
  · exact hne h
  · exact h₂ (seq3_cause fp cs h ⟨ℓ, hb, ha⟩)

/-- Any two events of `strong2` are morally strong under every fence proxy reading. -/
theorem strong2_ms (fp : FenceProxy) (a b : Fin 2) : strong2.toCand.MS fp a b := by
  have hg : ∀ x : Fin 2, (strong2.lab x).actsIn fp = some .generic :=
    fun x => Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl)
  refine ⟨.inr ⟨?_, ?_, ?_, ?_⟩, ?_, ?_, fun _ _ => ⟨rfl, rfl⟩⟩
  · show Sem.relaxed ≠ Sem.weak
    exact fun h => Sem.noConfusion h
  · show Sem.relaxed ≠ Sem.weak
    exact fun h => Sem.noConfusion h
  · show True
    trivial
  · show True
    trivial
  · show (strong2.lab a).actsIn fp ≠ none
    rw [hg a]
    exact Option.some_ne_none _
  · show (strong2.lab a).actsIn fp = (strong2.lab b).actsIn fp
    rw [hg a, hg b]

/-- `strong2` has no data race under any fence proxy reading and causality shape: its writes are
morally strong. -/
theorem strong2_raceFree (fp : FenceProxy) (cs : CausalityShape) :
    ¬ strong2.toCand.DataRace fp cs :=
  fun ⟨a, b, _, _, _, _, h⟩ => h (strong2_ms fp a b)

/-- The candidate of `seq3` satisfies the clauses of every option (`tsc_ptx95`), though its first
and last writes do not overlap and coherence relates them. -/
example (o : PTXOptions) : seq3.toCand.Allowed o :=
  tsc_ptx95 o seq3_valid (seq3_raceFree _ _)

/-- The candidate of `strong2` satisfies the clauses of every option (`tsc_ptx95`). -/
example (o : PTXOptions) : strong2.toCand.Allowed o :=
  tsc_ptx95 o strong2_valid (strong2_raceFree _ _)

/-- `PTX95.tsc` on the program of `seq3`'s candidate, at every option and launch. -/
example (o : PTXOptions) (L : Launch) :
    (PTX95 (prog seq3.toCand) (obs _) o).Consistent
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl seq3_valid (seq3_raceFree _ _)

/-- `PTX95.tsc` on the program of `strong2`'s candidate, at every option and launch. -/
example (o : PTXOptions) (L : Launch) :
    (PTX95 (prog strong2.toCand) (obs _) o).Consistent
      (⟨strong2.toCand, rfl⟩ : (ptxSpace (prog strong2.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl strong2_valid (strong2_raceFree _ _)

/-! ## Serial read-modify-writes -/

/-- A relaxed system-scope read-modify-write by the thread `t` (in the CTA `t`, cluster 0 and GPU
0), naming no proxy, on the four bytes 0-3 of device memory. -/
@[expose] def rmw (t : ℕ) : Label :=
  { kind := .rmw, sem := .relaxed, scope := .sys, thread := t, cta := t, cluster := 0, gpu := 0,
    proxy := none, addr := 0, size := 4, bar := 0, phase := 0, mem := .device }

/-- `rmw t` accesses each of the bytes 0-3. -/
theorem rmw_byte (t : ℕ) {ℓ : ℕ} (h : ℓ < 4) : (rmw t).Byte ℓ :=
  ⟨.inl (.inr rfl), Nat.zero_le _, h⟩

/-- Two events of a candidate labelled `rmw t` and `rmw t'` are morally strong under every fence
proxy reading: both are strong, at system scope, act in the generic proxy and access the same
bytes. -/
theorem rmw_ms (X : Cand) (fp : FenceProxy) {a b : X.E} {t t' : ℕ} (ha : X.lab a = rmw t)
    (hb : X.lab b = rmw t') : X.MS fp a b := by
  have hg : ∀ u, (rmw u).actsIn fp = some .generic :=
    fun u => Label.actsIn_generic _ fp (.inl (.inr rfl)) (.inl rfl)
  unfold Cand.MS
  rw [ha, hb, hg t, hg t']
  exact ⟨.inr ⟨fun h => Sem.noConfusion h, fun h => Sem.noConfusion h, trivial, trivial⟩,
    Option.some_ne_none _, rfl, fun _ _ => ⟨rfl, rfl⟩⟩

/-- Two distinct events of a candidate labelled `rmw t` and `rmw t'` are a serial pair on device
memory (`Cand.SerialPair`). -/
theorem rmw_pair (X : Cand) {a b : X.E} {t t' : ℕ} (hne : a ≠ b) (ha : X.lab a = rmw t)
    (hb : X.lab b = rmw t') : X.SerialPair .device a b := by
  unfold Cand.SerialPair
  rw [ha, hb]
  exact ⟨hne, rfl, rfl, ⟨0, rmw_byte t (by decide), rmw_byte t' (by decide)⟩, trivial, trivial, rfl⟩

/-- Audit 94 F2's candidate: the read-modify-writes `rmw 0` and `rmw 1` of the threads 0 and 1,
the first before the second in coherence, each reading every byte from the other, with no program
order, Fence-SC order or dependency. -/
@[expose] def cyc : Cand where
  E := Fin 2
  lab i := rmw i.val
  po _ _ := False
  rf w r ℓ := w ≠ r ∧ ℓ < 4
  co a b := a = 0 ∧ b = 1
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `cyc` has no base causality order under any fence proxy reading: it has no program order,
fence, barrier or release. -/
theorem cyc_base (fp : FenceProxy) {a b : Fin 2} : ¬ cyc.Base fp a b := by
  have hs : ∀ x y : Fin 2, ¬ (cyc.po x y ∨ cyc.SW fp x y) := by
    rintro x y (h | ⟨⟨h, -⟩, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
    · exact h
    · cases h
    · cases h
    · rcases h with h | h | h <;> cases h
  intro h
  induction h with
  | single h => exact hs _ _ h
  | tail _ h _ => exact hs _ _ h

/-- `cyc` has no causality order under any fence proxy reading and causality shape. -/
theorem cyc_cause (fp : FenceProxy) (cs : CausalityShape) {a b : Fin 2} :
    ¬ cyc.Cause fp cs a b := by
  rintro (h | ⟨_, -, h⟩) <;> exact cyc_base fp h.1

/-- The two events of `cyc` are morally strong under every fence proxy reading: both are strong,
at system scope, act in the generic proxy and access the same bytes. -/
theorem cyc_ms (fp : FenceProxy) (a b : Fin 2) : cyc.MS fp a b :=
  rmw_ms cyc fp rfl rfl

/-- The clause `PTX.Cand.RmwSerial` of 247903c5, before audit 94 F2's repair, verbatim: the later
of two serial read-modify-writes reads no byte of the earlier from a write before the earlier in
coherence, and nothing is said of what the earlier one reads. -/
@[expose] def RmwSerialOld (X : Cand) (k : MemKind) : Prop :=
  ∀ a b, a ≠ b → (X.lab a).kind = .rmw → (X.lab b).kind = .rmw → (X.lab a).Overlap (X.lab b) →
    (X.lab a).Includes (X.lab b) → (X.lab b).Includes (X.lab a) → (X.lab a).mem = k →
    (X.co a b ∨ X.co b a) ∧ (X.co a b → ∀ ℓ w', (X.lab a).Byte ℓ → X.rf w' b ℓ → ¬ X.co w' a)

/-- The clauses `PTX.Cand.Allowed o` of 247903c5, on `cyc`: those of today with `RmwSerialOld` in
place of `RmwSerial`. Today's `FR`, `Atomicity`, `RmwAtomicity` and `CausalityAx` also constrain a
read of the initial value (`Cand.ReadsBefore`); `cyc` reads every byte it accesses
from a write, so on `cyc` they say what those of 247903c5 said. -/
@[expose] def AllowedOld (X : Cand) (o : PTXOptions) : Prop :=
  X.WellFormed ∧ X.CoDef o.fenceProxy o.causality ∧ X.Coherence o.fenceProxy o.causality ∧
  X.Atomicity o.fenceProxy ∧ X.RmwAtomicity o.fenceProxy ∧ (∀ k, RmwSerialOld X k) ∧
  X.CausalityAx o.fenceProxy o.causality ∧ (o.scPerLoc = .separate → X.SCPerLocAx o.fenceProxy) ∧
  X.FenceSCClause o.fenceProxy o.causality o.fenceSC ∧
  (o.scOrderFix ≠ none → X.SCOrder o.fenceProxy) ∧ X.NTAClause o.nta

/-- **Audit 94 F2, before the repair.** `cyc` satisfies the clauses of 247903c5 (`AllowedOld`) at
the least option of every fence proxy reading and causality shape. Against 247903c5's
GPUCore/PTX95.lean, the same proof checks `cyc.Allowed (PTXOptions.bot fp cs)` (a worker's
report), with its steps for `Atomicity`, `RmwAtomicity` and `CausalityAx` before audit 95 F1's
repair; today those steps also dismiss a read of the initial value, which `cyc` has not. -/
theorem cyc_allowedOld (fp : FenceProxy) (cs : CausalityShape) :
    AllowedOld cyc (PTXOptions.bot fp cs) := by
  refine ⟨⟨?_, ?_, fun _ _ _ => ⟨.inr rfl, .inr rfl⟩, fun _ _ h => h.elim, fun _ _ h => h.elim,
    Cand.poOrder_of_empty (fun _ _ h => h) fun a b h => by
      have key : ∀ a b : Fin 2, (rmw a.val).tid = (rmw b.val).tid → a = b := by
        unfold rmw Label.tid; decide
      exact key a b h⟩,
    ⟨?_, ?_, ?_, ?_⟩, ?_, ?_,
    ?_, ?_, ⟨fun _ _ _ hc => (cyc_cause _ _ hc).elim, fun _ _ _ hc => (cyc_cause _ _ hc).elim⟩,
    fun h => absurd h (show SCPerLoc.derived ≠ .separate by decide), trivial, fun h => absurd rfl h,
    trivial⟩
  · rintro w r ℓ ⟨-, hℓ⟩
    exact ⟨.inr rfl, .inr rfl, ⟨.inl (.inr rfl), Nat.zero_le _, hℓ⟩, ⟨.inl (.inr rfl), Nat.zero_le _, hℓ⟩⟩
  · rintro w w' r ℓ ⟨h, -⟩ ⟨h', -⟩
    exact (by decide : ∀ w w' r : Fin 2, w ≠ r → w' ≠ r → w = w') w w' r h h'
  · rintro w ⟨rfl, h⟩
    exact absurd h (by decide)
  · rintro a b c ⟨-, rfl⟩ ⟨h, -⟩
    exact absurd h (by decide)
  · intro w w' hne _ _ _ _
    exact (by decide : ∀ w w' : Fin 2, w ≠ w' → (w = 0 ∧ w' = 1) ∨ (w' = 0 ∧ w = 1)) w w' hne
  · intro w w' _ _ _ hr
    exact absurd (cyc_ms _ w w') hr.2.2
  · intro _ _ _ _ _ hc
    exact absurd hc (cyc_cause _ _)
  · rintro r w - - - ⟨⟨ℓ, -, hne, -⟩, ℓ', -, hb, ⟨w', ⟨hne', -⟩, rfl, rfl⟩ | ⟨-, -, hn⟩⟩
    · exact (by decide : ∀ r : Fin 2, (1 : Fin 2) ≠ r → (0 : Fin 2) ≠ r → False) r hne hne'
    · exact hn w ⟨hne, hb.2.2⟩
  · rintro a w - - - - ⟨⟨ℓ, -, hb, ⟨w', -, -, h₁⟩ | ⟨-, -, hn⟩⟩, h₀, ha⟩
    · exact absurd (h₀.symm.trans h₁) (by decide)
    · exact hn w ⟨fun h => absurd (h₀.symm.trans (h.trans ha)) (by decide), hb.2.2⟩
  · intro k a b hne _ _ _ _ _ _
    refine ⟨(by decide : ∀ a b : Fin 2, a ≠ b → (a = 0 ∧ b = 1) ∨ (b = 0 ∧ a = 1)) a b hne, ?_⟩
    rintro ⟨ha, -⟩ ℓ w' - - ⟨-, ha'⟩
    exact absurd (ha.symm.trans ha') (by decide)


/-- Any two events of `cyc` overlap, at the byte 0. -/
theorem cyc_overlap (a b : Fin 2) : (cyc.lab a).Overlap (cyc.lab b) :=
  ⟨0, ⟨.inl (.inr rfl), Nat.zero_le _, Nat.zero_lt_succ _⟩, ⟨.inl (.inr rfl), Nat.zero_le _,
    Nat.zero_lt_succ _⟩⟩

/-- **Audit 95 F6.** `cyc` satisfies the clauses of 247903c5 (`AllowedOld`) exactly at the
options with SC per location derived and no No-Thin-Air clause: SC per location `separate` rejects
the cycle `rmw 0`, `rmw 1`, `rmw 0` of its communication order, each No-Thin-Air clause rejects the
same cycle of its reads-from, and `cyc` has no `fence.sc` for the Fence-SC clause or the SC-order
axioms to constrain. -/
theorem cyc_allowedOld_iff (o : PTXOptions) :
    AllowedOld cyc o ↔ o.scPerLoc = .derived ∧ o.nta = .absent := by
  obtain ⟨sp, fp, cs, fsc, sf, n⟩ := o
  have hrf : ∀ a b : Fin 2, a ≠ b → cyc.rf a b 0 := fun a b h => ⟨h, by decide⟩
  have hfence : ∀ a : Fin 2, ¬ (cyc.lab a).IsFenceSC := fun a h => nomatch h.1
  constructor
  · rintro ⟨-, -, -, -, -, -, -, hs, -, -, hn⟩
    constructor
    · cases sp
      case derived => rfl
      case separate =>
        exact (hs rfl Set.univ (fun a _ => .inl (.inr rfl))
          (fun a _ b _ _ => ⟨cyc_ms fp a b, cyc_overlap a b⟩) (0 : Fin 2) trivial
          (.tail (.single ⟨trivial, trivial, .inr (.inl ⟨0, hrf 0 1 (by decide)⟩)⟩)
            ⟨trivial, trivial, .inr (.inl ⟨0, hrf 1 0 (by decide)⟩)⟩)).elim
    · cases n
      case absent => rfl
      case syntactic =>
        exact (hn (0 : Fin 2) (.tail (.single (.inr ⟨0, hrf 0 1 (by decide)⟩))
          (.inr ⟨0, hrf 1 0 (by decide)⟩))).elim
      case semantic =>
        exact (hn (0 : Fin 2) (.tail (.single (.inr ⟨0, hrf 0 1 (by decide)⟩))
          (.inr ⟨0, hrf 1 0 (by decide)⟩))).elim
  · rintro ⟨rfl, rfl⟩
    obtain ⟨h₁, h₂, h₃, h₄, h₅, h₆, h₇, -⟩ := cyc_allowedOld fp cs
    refine ⟨h₁, h₂, h₃, h₄, h₅, h₆, h₇, fun h => (by cases h), ?_,
      fun _ => ⟨fun _ h => h, fun _ _ _ h => h.elim, fun _ _ _ hf => (hfence _ hf).elim⟩, trivial⟩
    cases fsc
    · trivial
    · exact fun f _ hf => (hfence f hf).elim
    · exact fun f _ hf => (hfence f hf).elim

/-- `cyc_allowedOld_iff` at `text`: `cyc` breaks the clauses of 247903c5 there. -/
example : ¬ AllowedOld cyc text := fun h => absurd ((cyc_allowedOld_iff text).1 h).1 (by decide)

/-- `cyc_allowedOld_iff` at `low.top`, SC per location `separate` and syntactic No-Thin-Air: `cyc`
breaks the clauses of 247903c5 there. -/
example : ¬ AllowedOld cyc low.top :=
  fun h => absurd ((cyc_allowedOld_iff low.top).1 h).2 (by decide)

/-- `cyc_allowedOld_iff` at an option with SC per location derived, no No-Thin-Air clause,
Fence-SC over causality and the original SC-order axioms: `cyc` satisfies the clauses of 247903c5
there, above `PTXOptions.bot`. -/
example : AllowedOld cyc ⟨.derived, .generic, .rfFr, .full, some false, .absent⟩ :=
  (cyc_allowedOld_iff _).2 ⟨rfl, rfl⟩

/-- **Audit 94 F2, repaired.** `cyc` breaks `RmwSerial` on device memory: `rmw 0` precedes
`rmw 1` in coherence and reads the byte 0 from `rmw 1`. -/
theorem cyc_not_serial : ¬ cyc.RmwSerial .device := fun h =>
  (((h (0 : Fin 2) (1 : Fin 2)
    ⟨(by decide : (0 : Fin 2) ≠ 1), rfl, rfl, cyc_overlap 0 1, trivial, trivial, rfl⟩).2
    ⟨rfl, rfl⟩).2 0 (1 : Fin 2)
    ⟨by decide, Nat.zero_lt_succ _⟩).1 rfl

/-- `cyc` satisfies the clauses of no option. -/
theorem cyc_not_allowed (o : PTXOptions) : ¬ cyc.Allowed o :=
  fun h => cyc_not_serial (h.2.2.2.2.2.1 .device)

/-- `cyc` breaks the surviving law `rmwAtomic` on device memory under every option. -/
theorem cyc_not_holds (o : PTXOptions) : ¬ cyc.holds o (.rmwAtomic () () .device) :=
  cyc_not_serial

/-- At the contract, `cyc` is not consistent under `low`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc) (obs _) low).Consistent (⟨cyc, rfl⟩ : (ptxSpace (prog cyc) (obs _)).Exec L) :=
  cyc_not_allowed low

/-- At the contract, `cyc` breaks the law `rmwAtomic` on device memory under `text`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc) (obs _) text).Holds (.rmwAtomic () () .device)
      (⟨cyc, rfl⟩ : (ptxSpace (prog cyc) (obs _)).Exec L) :=
  cyc_not_holds text

/-- Two serial read-modify-writes: `rmw 0` and then `rmw 1` in trace order, with no dependency.
The first reads the initial value and the second reads the first. -/
@[expose] def rmw2 : Interleaving := ⟨2, fun i => rmw i.val, fun _ _ => False, fun _ _ => False⟩

/-- `rmw2` is valid: it has no dependency and no barrier. -/
theorem rmw2_valid : rmw2.Valid := ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- `rmw2` has no data race under any fence proxy reading and causality shape: its events are
morally strong. -/
theorem rmw2_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ rmw2.toCand.DataRace fp cs :=
  fun ⟨a, b, _, _, _, _, h⟩ => h (cyc_ms fp a b)

/-- In `rmw2`, the second read-modify-write reads every byte of the first from it. -/
example (ℓ : ℕ) (h : ℓ < 4) : rmw2.toCand.rf (0 : Fin 2) (1 : Fin 2) ℓ :=
  ⟨by decide, .inr rfl, ⟨.inl (.inr rfl), Nat.zero_le _, h⟩, .inr rfl,
    ⟨.inl (.inr rfl), Nat.zero_le _, h⟩,
    fun w' h₀ h₁ => ((by decide : ∀ w' : Fin 2, 0 < w' → w' < 1 → False) w' h₀ h₁).elim⟩

/-- In `rmw2`, the first read-modify-write reads from no write: it reads the initial value. -/
example (w : Fin 2) (ℓ : ℕ) : ¬ rmw2.toCand.rf w (0 : Fin 2) ℓ := fun h => Fin.not_lt_zero w h.1

/-- The candidate of `rmw2` satisfies the clauses of `low` (`tsc_ptx95`). -/
example : rmw2.toCand.Allowed low := tsc_ptx95 low rmw2_valid (rmw2_raceFree _ _)

/-- The candidate of `rmw2` satisfies the clauses of `text` (`tsc_ptx95`). -/
example : rmw2.toCand.Allowed text := tsc_ptx95 text rmw2_valid (rmw2_raceFree _ _)

/-- The candidate of `rmw2` keeps the law `rmwAtomic` on device memory under `text`. -/
example : rmw2.toCand.holds text (.rmwAtomic () () .device) :=
  (tsc_ptx95 text rmw2_valid (rmw2_raceFree _ _)).2.2.2.2.2.1 .device

/-! ## Initial values -/

/-- Audit 95 F1's candidate: `cyc` with no reads-from, so that both read-modify-writes read the
initial value of every byte, `rmw 0` before `rmw 1` in coherence. -/
@[expose] def cyc0 : Cand := { cyc with rf := fun _ _ _ => False }

/-- Both events of `cyc0` read the initial value of each of the bytes 0-3. -/
theorem cyc0_init (a : Fin 2) {ℓ : ℕ} (h : ℓ < 4) : cyc0.ReadsInit a ℓ :=
  ⟨.inr rfl, rmw_byte _ h, fun _ h => h⟩

/-- The two events of `cyc0`, `rmw 0` and `rmw 1`, are a serial pair on device memory. -/
theorem cyc0_pair : cyc0.SerialPair .device (0 : Fin 2) (1 : Fin 2) :=
  rmw_pair cyc0 (by decide : (0 : Fin 2) ≠ 1) rfl rfl

/-- **Audit 95 F1, repaired.** `cyc0` breaks `RmwSerial` on device memory: `rmw 0` precedes
`rmw 1` in coherence, and `rmw 1` reads the byte 0 from the initial value, so from before `rmw 0`
in coherence. At d4f985cb, where `RmwSerial` spoke only of reads from a write, `cyc0` satisfied
the clauses of every option (its report). -/
theorem cyc0_not_serial : ¬ cyc0.RmwSerial .device := fun h =>
  ((h (0 : Fin 2) (1 : Fin 2) cyc0_pair).2 ⟨rfl, rfl⟩).1 0
    ⟨.inr rfl, rmw_byte 0 (ℓ := 0) (by decide), .inr (cyc0_init 1 (by decide))⟩

/-- `cyc0` satisfies the clauses of no option. -/
theorem cyc0_not_allowed (o : PTXOptions) : ¬ cyc0.Allowed o :=
  fun h => cyc0_not_serial (h.2.2.2.2.2.1 .device)

/-- `cyc0` breaks the surviving law `rmwAtomic` on device memory under every option. -/
theorem cyc0_not_holds (o : PTXOptions) : ¬ cyc0.holds o (.rmwAtomic () () .device) :=
  cyc0_not_serial

/-- At the contract, `cyc0` is not consistent under `low`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc0) (obs _) low).Consistent
      (⟨cyc0, rfl⟩ : (ptxSpace (prog cyc0) (obs _)).Exec L) :=
  cyc0_not_allowed low

/-- At the contract, `cyc0` is not consistent under `text`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc0) (obs _) text).Consistent
      (⟨cyc0, rfl⟩ : (ptxSpace (prog cyc0) (obs _)).Exec L) :=
  cyc0_not_allowed text

/-- At the contract, `cyc0` breaks the law `rmwAtomic` on device memory under `low`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc0) (obs _) low).Holds (.rmwAtomic () () .device)
      (⟨cyc0, rfl⟩ : (ptxSpace (prog cyc0) (obs _)).Exec L) :=
  cyc0_not_holds low

/-- At the contract, `cyc0` breaks the law `rmwAtomic` on device memory under `text`. -/
example (L : Launch) :
    ¬ (PTX95 (prog cyc0) (obs _) text).Holds (.rmwAtomic () () .device)
      (⟨cyc0, rfl⟩ : (ptxSpace (prog cyc0) (obs _)).Exec L) :=
  cyc0_not_holds text

/-- `Cand.rmw_init` on `cyc0`: its read-modify-writes both read the initial value of the byte 0,
so it has serial atomics on some memory kind not. -/
example : ¬ ∀ k, cyc0.RmwSerial k := fun hs =>
  Cand.rmw_init hs cyc0_pair (rmw_byte 0 (ℓ := 0) (by decide)) (rmw_byte 1 (by decide))
    ⟨cyc0_init 0 (by decide), cyc0_init 1 (by decide)⟩

/-- `Cand.SerialPair.swap` on `cyc0`: `rmw 1` and `rmw 0` are a serial pair on device memory. -/
example : cyc0.SerialPair .device (1 : Fin 2) (0 : Fin 2) := cyc0_pair.swap

/-- Three serial read-modify-writes: `rmw 0`, `rmw 1` and `rmw 2` in trace order, with no
dependency. -/
@[expose] def rmw3 : Interleaving := ⟨3, fun i => rmw i.val, fun _ _ => False, fun _ _ => False⟩

/-- `rmw3` is valid: it has no dependency and no barrier. -/
theorem rmw3_valid : rmw3.Valid := ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- `rmw3` has no data race under any fence proxy reading and causality shape: its events are
morally strong. -/
theorem rmw3_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ rmw3.toCand.DataRace fp cs :=
  fun ⟨_, _, _, _, _, _, h⟩ => h (rmw_ms _ fp rfl rfl)

/-- `rmw 0` and `rmw 2` of `rmw3` are a serial pair on device memory. -/
theorem rmw3_pair : rmw3.toCand.SerialPair .device (0 : Fin 3) (2 : Fin 3) :=
  rmw_pair _ (by decide : (0 : Fin 3) ≠ 2) rfl rfl

/-- `Cand.SerialPair.swap` on `rmw3`: `rmw 2` and `rmw 0` are a serial pair on device memory. -/
example : rmw3.toCand.SerialPair .device (2 : Fin 3) (0 : Fin 3) := rmw3_pair.swap

/-- `Cand.rmwSerial_after` on `rmw2` under `low`: `rmw 1` reads each of the bytes 0-3 from a write
that does not precede `rmw 0` in coherence. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ∃ w, rmw2.toCand.rf w (1 : Fin 2) ℓ ∧ ¬ rmw2.toCand.co w (0 : Fin 2) :=
  (Cand.rmwSerial_after ((tsc_ptx95 low rmw2_valid (rmw2_raceFree _ _)).2.2.2.2.2.1 .device)
    (rmw_pair _ (by decide : (0 : Fin 2) ≠ 1) rfl rfl) ⟨by decide, .inr rfl, .inr rfl⟩).1 ℓ
    (rmw_byte 0 h) (rmw_byte 1 h)

/-- `Cand.rmwSerial_after` on `rmw3` under `text`: `rmw 2` reads each of the bytes 0-3 from a
write that does not precede `rmw 0` in coherence. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ∃ w, rmw3.toCand.rf w (2 : Fin 3) ℓ ∧ ¬ rmw3.toCand.co w (0 : Fin 3) :=
  (Cand.rmwSerial_after ((tsc_ptx95 text rmw3_valid (rmw3_raceFree _ _)).2.2.2.2.2.1 .device)
    rmw3_pair ⟨by decide, .inr rfl, .inr rfl⟩).1 ℓ (rmw_byte 0 h) (rmw_byte 2 h)

/-- `Cand.rmw_init` on `rmw2` under `low`: its read-modify-writes do not both read the initial
value of a byte. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ¬ (rmw2.toCand.ReadsInit (0 : Fin 2) ℓ ∧ rmw2.toCand.ReadsInit (1 : Fin 2) ℓ) :=
  Cand.rmw_init (tsc_ptx95 low rmw2_valid (rmw2_raceFree _ _)).2.2.2.2.2.1
    (rmw_pair _ (by decide : (0 : Fin 2) ≠ 1) rfl rfl) (rmw_byte 0 h) (rmw_byte 1 h)

/-- `Cand.rmw_init` on `rmw3` under `text`. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ¬ (rmw3.toCand.ReadsInit (0 : Fin 3) ℓ ∧ rmw3.toCand.ReadsInit (2 : Fin 3) ℓ) :=
  Cand.rmw_init (tsc_ptx95 text rmw3_valid (rmw3_raceFree _ _)).2.2.2.2.2.1 rmw3_pair
    (rmw_byte 0 h) (rmw_byte 2 h)

/-- `Cand.rmwSerial_source` on `rmw2` under `low`: `rmw 1` reads each of the bytes 0-3 from
`rmw 0`, from a write after it in coherence, or from a write racing with it. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ∃ w, rmw2.toCand.rf w (1 : Fin 2) ℓ ∧ (w = (0 : Fin 2) ∨ rmw2.toCand.co (0 : Fin 2) w ∨
      (rmw2.toCand.Conflict w (0 : Fin 2) ℓ ∧
        rmw2.toCand.Racy low.fenceProxy low.causality w (0 : Fin 2))) :=
  Cand.rmwSerial_source (tsc_ptx95 low rmw2_valid (rmw2_raceFree _ _))
    (rmw_pair _ (by decide : (0 : Fin 2) ≠ 1) rfl rfl) ⟨by decide, .inr rfl, .inr rfl⟩
    (rmw_byte 0 h) (rmw_byte 1 h)

/-- `Cand.rmwSerial_source` on `rmw3` under `text`: `rmw 2` reads each of the bytes 0-3 from
`rmw 0`, from a write after it in coherence, or from a write racing with it. -/
example (ℓ : ℕ) (h : ℓ < 4) :
    ∃ w, rmw3.toCand.rf w (2 : Fin 3) ℓ ∧ (w = (0 : Fin 3) ∨ rmw3.toCand.co (0 : Fin 3) w ∨
      (rmw3.toCand.Conflict w (0 : Fin 3) ℓ ∧
        rmw3.toCand.Racy text.fenceProxy text.causality w (0 : Fin 3))) :=
  Cand.rmwSerial_source (tsc_ptx95 text rmw3_valid (rmw3_raceFree _ _)) rmw3_pair
    ⟨by decide, .inr rfl, .inr rfl⟩ (rmw_byte 0 h) (rmw_byte 2 h)

/-- The labels of a weak write of the thread 0 to the bytes 0-3 of device memory and then a weak
read of them, at system scope, naming no proxy. -/
@[expose] def wrRd (i : Fin 2) : Label := { wr .weak 0 0 4 with kind := if i = 0 then .write else .read }

/-- Both labels of `wrRd` are memory operations. -/
theorem wrRd_isMem : ∀ i, (wrRd i).IsMem := by
  unfold Label.IsMem Label.IsRead Label.IsWrite wrRd
  decide

/-- Both labels of `wrRd` access each of the bytes 0-3. -/
theorem wrRd_byte (i : Fin 2) {ℓ : ℕ} (h : ℓ < 4) : (wrRd i).Byte ℓ :=
  ⟨wrRd_isMem i, Nat.zero_le _, h⟩

/-- No label of `wrRd` is a barrier arrive. -/
theorem wrRd_not_arrive : ∀ i, (wrRd i).kind ≠ .barArrive := by
  unfold wrRd
  decide

/-- Audit 95 F1's one-thread candidate: the thread 0 writes the bytes 0-3 and then reads them in
program order (`wrRd`), and the read reads the initial value: no reads-from, coherence, Fence-SC
order or dependency. -/
@[expose] def stale : Cand := cand2 wrRd (· < ·)

/-- Any two events of `stale` are morally strong under every fence proxy reading: they are of one
thread, act in the generic proxy and access the same bytes. -/
theorem stale_ms (fp : FenceProxy) (a b : Fin 2) : stale.MS fp a b := by
  have hg : ∀ x : Fin 2, (stale.lab x).actsIn fp = some .generic :=
    fun x => Label.actsIn_generic _ fp (wrRd_isMem x) (.inl rfl)
  refine ⟨.inl rfl, ?_, ?_, fun _ _ => ⟨rfl, rfl⟩⟩
  · rw [hg a]
    exact Option.some_ne_none _
  · rw [hg a, hg b]

/-- In `stale`, the write precedes the read in causality order under every option: program order,
on overlapping events of the generic proxy. -/
theorem stale_cause (fp : FenceProxy) (cs : CausalityShape) :
    stale.Cause fp cs (0 : Fin 2) (1 : Fin 2) :=
  .inl ⟨.single (.inl (by decide : (0 : Fin 2) < 1)), ⟨0, wrRd_byte 0 (ℓ := 0) (by decide),
    wrRd_byte 1 (ℓ := 0) (by decide)⟩, .inl ⟨rfl, .inl ⟨Label.actsIn_generic _ fp (wrRd_isMem 0)
      (.inl rfl), Label.actsIn_generic _ fp (wrRd_isMem 1) (.inl rfl)⟩⟩⟩

/-- In `stale`, the read reads the byte 0 of the write from before it in coherence: from the
initial value. -/
theorem stale_reads : stale.ReadsBefore (1 : Fin 2) (0 : Fin 2) 0 :=
  ⟨.inl (by decide), wrRd_byte 0 (ℓ := 0) (by decide), .inr ⟨.inl (by decide),
    wrRd_byte 1 (ℓ := 0) (by decide), fun _ h => h⟩⟩

/-- **`stale` breaks `CausalityAx`** under every fence proxy reading and causality shape: the
write precedes the read in causality order, and the read reads the initial value. -/
theorem stale_not_causal (fp : FenceProxy) (cs : CausalityShape) : ¬ stale.CausalityAx fp cs :=
  fun h => h.2 (0 : Fin 2) (1 : Fin 2) 0 (stale_cause fp cs) stale_reads

/-- **`stale` breaks SC per location** under every fence proxy reading: program order from the
write to the read and from-reads back from the read to the write form a cycle. -/
theorem stale_not_scPerLoc (fp : FenceProxy) : ¬ stale.SCPerLocAx fp := fun h =>
  h Set.univ (fun a _ => wrRd_isMem a)
    (fun a _ b _ _ => ⟨stale_ms fp a b, ⟨0, wrRd_byte a (ℓ := 0) (by decide),
      wrRd_byte b (ℓ := 0) (by decide)⟩⟩)
    (0 : Fin 2) trivial (.head (b := (1 : Fin 2)) ⟨trivial, trivial, .inl (by decide : (0 : Fin 2) < 1)⟩
      (.single ⟨trivial, trivial, .inr (.inr (.inr ⟨(by decide : (1 : Fin 2) ≠ 0), 0, stale_reads⟩))⟩))

/-- `stale` satisfies the clauses of no option. -/
theorem stale_not_allowed (o : PTXOptions) : ¬ stale.Allowed o :=
  fun h => stale_not_causal _ _ h.2.2.2.2.2.2.1

/-- `stale` breaks the law `noReadStale` under every option. -/
theorem stale_not_holds (o : PTXOptions) : ¬ stale.holds o .noReadStale :=
  fun h => h (0 : Fin 2) (1 : Fin 2) 0 (stale_cause _ _) stale_reads

/-- `stale_not_scPerLoc` under the fence proxy reading of `low`. -/
example : ¬ stale.SCPerLocAx low.fenceProxy := stale_not_scPerLoc _

/-- `stale_not_scPerLoc` under the other fence proxy reading. -/
example : ¬ stale.SCPerLocAx .notGeneric := stale_not_scPerLoc _

/-- At the contract, `stale` is not consistent under `low`. -/
example (L : Launch) :
    ¬ (PTX95 (prog stale) (obs _) low).Consistent
      (⟨stale, rfl⟩ : (ptxSpace (prog stale) (obs _)).Exec L) :=
  stale_not_allowed low

/-- At the contract, `stale` breaks the law `noReadStale` under `text`. -/
example (L : Launch) :
    ¬ (PTX95 (prog stale) (obs _) text).Holds .noReadStale
      (⟨stale, rfl⟩ : (ptxSpace (prog stale) (obs _)).Exec L) :=
  stale_not_holds text

/-- The thread of `stale` in trace order, with no dependency: in its candidate the read reads the
write. -/
@[expose] def fresh : Interleaving := ⟨2, wrRd, fun _ _ => False, fun _ _ => False⟩

/-- `fresh` is valid: it has no dependency and no barrier. -/
theorem fresh_valid : fresh.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (wrRd_not_arrive a)⟩

/-- `fresh` has no data race under any fence proxy reading and causality shape: its events are
morally strong. -/
theorem fresh_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ fresh.toCand.DataRace fp cs :=
  fun ⟨a, b, _, _, _, _, h⟩ => h (stale_ms fp a b)

/-- In `fresh`, the read reads each of the bytes 0-3 from the write. -/
theorem fresh_rf {ℓ : ℕ} (h : ℓ < 4) : fresh.toCand.rf (0 : Fin 2) (1 : Fin 2) ℓ :=
  ⟨by decide, .inl (by decide), wrRd_byte 0 h, .inl (by decide), wrRd_byte 1 h,
    fun w' h₀ h₁ => ((by decide : ∀ w' : Fin 2, 0 < w' → w' < 1 → False) w' h₀ h₁).elim⟩

/-- In `fresh`, the read does not read the initial value of any of the bytes 0-3. -/
example (ℓ : ℕ) (h : ℓ < 4) : ¬ fresh.toCand.ReadsInit (1 : Fin 2) ℓ :=
  fun h' => h'.2.2 (0 : Fin 2) (fresh_rf h)

/-- The candidate of `fresh` satisfies the clauses of `low` (`tsc_ptx95`). -/
example : fresh.toCand.Allowed low := tsc_ptx95 low fresh_valid (fresh_raceFree _ _)

/-- The candidate of `fresh` satisfies the clauses of `text` (`tsc_ptx95`). -/
example : fresh.toCand.Allowed text := tsc_ptx95 text fresh_valid (fresh_raceFree _ _)

/-- `Interleaving.exists_lastWrite` on `fresh`: the read has a last write to the byte 0 before
it. -/
example : ∃ w', fresh.LastWrite w' (1 : Fin 2) 0 :=
  Interleaving.exists_lastWrite fresh (w := (0 : Fin 2)) (by decide) (.inl (by decide))
    (wrRd_byte 0 (ℓ := 0) (by decide)) (.inl (by decide)) (wrRd_byte 1 (ℓ := 0) (by decide))

/-- `Interleaving.exists_lastWrite` on `rmw3`: `rmw 2` has a last write to the byte 3 before it. -/
example : ∃ w', rmw3.LastWrite w' (2 : Fin 3) 3 :=
  Interleaving.exists_lastWrite rmw3 (w := (0 : Fin 3)) (by decide) (.inr rfl)
    (rmw_byte 0 (ℓ := 3) (by decide)) (.inr rfl) (rmw_byte 2 (ℓ := 3) (by decide))

/-- `Interleaving.readsBefore_le` on `rmw2`. -/
example {r w : Fin 2} {ℓ : ℕ} (h : rmw2.toCand.ReadsBefore r w ℓ) : r ≤ w :=
  Interleaving.readsBefore_le rmw2 h

/-- `Interleaving.readsBefore_le` on `fresh`. -/
example {r w : Fin 2} {ℓ : ℕ} (h : fresh.toCand.ReadsBefore r w ℓ) : r ≤ w :=
  Interleaving.readsBefore_le fresh h

/-- info: lint_strata: 5 declarations, no violation -/
#guard_msgs in
#lint_strata Cand.rmwSerial_after Cand.rmw_init Cand.rmwSerial_source Interleaving.readsBefore_le
  Interleaving.fr_lt

/-- info: 'GPUCore.PTX.Cand.rmwSerial_source' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Cand.rmwSerial_source

/-! ## The other theorems, each at two instances -/

example {b : FenceSCBase} (h : PTXOptions.fenceSCRank b = PTXOptions.fenceSCRank .full) :
    b = .full :=
  PTXOptions.fenceSCRank_inj h

example {b : FenceSCBase} (h : PTXOptions.fenceSCRank b = PTXOptions.fenceSCRank .absent) :
    b = .absent :=
  PTXOptions.fenceSCRank_inj h

example {a b c : SCPerLoc} (h : a = .derived ∨ a = b) (h' : b = .derived ∨ b = c) :
    a = .derived ∨ a = c :=
  PTXOptions.orEq_trans h h'

example {a b c : NTA} (h : a = .absent ∨ a = b) (h' : b = .absent ∨ b = c) :
    a = .absent ∨ a = c :=
  PTXOptions.orEq_trans h h'

example {a b : SCPerLoc} (h : a = .derived ∨ a = b) (h' : b = .derived ∨ b = a) : a = b :=
  PTXOptions.orEq_antisymm h h'

example {a b : Option Bool} (h : a = none ∨ a = b) (h' : b = none ∨ b = a) : a = b :=
  PTXOptions.orEq_antisymm h h'

/-- Nothing is above `text.top` but itself (`PTXOptions.eq_of_le`). -/
example (o' : PTXOptions) (h : text.top ≤ o') : o' = text.top :=
  PTXOptions.eq_of_le rfl rfl (by decide) (by decide) h

/-- Nothing is above `low.top` but itself. -/
example (o' : PTXOptions) (h : low.top ≤ o') : o' = low.top :=
  PTXOptions.eq_of_le rfl rfl (by decide) (by decide) h

example : MemKind.device ∈ memKinds := mem_memKinds _
example : MemKind.tmem ∈ memKinds := mem_memKinds _

/-- `PTX95.race_iff_of_reached` on `mixed`, at `text`. -/
example (L : Launch) : (PTX95 (prog mixed) (obs _) text).Race
    (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) ↔ mixed.DataRace .generic .rfFr :=
  PTX95.race_iff_of_reached mixed_reached

/-- `PTX95.race_iff_of_reached` on `ordered`, at a bottom option. -/
example (L : Launch) : (PTX95 (prog ordered) (obs _) (PTXOptions.bot .notGeneric .rfCoFr)).Race
    (⟨ordered, rfl⟩ : (ptxSpace (prog ordered) (obs _)).Exec L) ↔
      ordered.DataRace .notGeneric .rfCoFr :=
  PTX95.race_iff_of_reached ordered_reached

/-- `PTX95.mixedSizeRace_iff_of_reached` on `ordered`, at `low`. -/
example (L : Launch) : (PTX95 (prog ordered) (obs _) low).MixedSizeRace
    (⟨ordered, rfl⟩ : (ptxSpace (prog ordered) (obs _)).Exec L) ↔
      ordered.MixedRace low.fenceProxy low.causality :=
  PTX95.mixedSizeRace_iff_of_reached ordered_reached

/-- The writes of `ordered` are in base causality under every fence proxy reading
(`Cand.rfFree_base`). -/
example (fp : FenceProxy) : ordered.Base fp (0 : Fin 2) (1 : Fin 2) :=
  ordered.rfFree_base fp (.single (.inl (show (0 : Fin 2) < 1 by decide)))

/-- The first two writes of `seq3` are in base causality under every fence proxy reading. -/
example (fp : FenceProxy) : seq3.toCand.Base fp (0 : Fin 3) (1 : Fin 3) :=
  seq3.toCand.rfFree_base fp (.single (.inl ⟨by decide, rfl⟩))

/-- The writes of `ordered` are in causality order under every option (`Cand.cause_of_rfFree`). -/
example (fp : FenceProxy) (cs : CausalityShape) : ordered.Cause fp cs (0 : Fin 2) (1 : Fin 2) :=
  ordered.cause_of_rfFree fp cs ⟨2, ⟨.inr (.inl rfl), by decide, by decide⟩,
    ⟨.inr (.inl rfl), by decide, by decide⟩⟩ rfl (.inl rfl) (.inl rfl)
    (.single (.inl (show (0 : Fin 2) < 1 by decide)))

/-- The first two writes of `seq3` are in causality order under every option. -/
example (fp : FenceProxy) (cs : CausalityShape) : seq3.toCand.Cause fp cs (0 : Fin 3) (1 : Fin 3) :=
  seq3.toCand.cause_of_rfFree fp cs ⟨2, ⟨.inr (.inl rfl), by decide, by decide⟩,
    ⟨.inr (.inl rfl), by decide, by decide⟩⟩ rfl (.inl rfl) (.inl rfl)
    (.single (.inl ⟨by decide, rfl⟩))

example {a b : Fin 3} (h : seq3.toCand.Cause .generic .rfFr a b) : (seq3.toCand.lab b).IsMem :=
  seq3.toCand.cause_mem h

example {a b : Fin 2} (h : strong2.toCand.Cause .notGeneric .rfCoFr a b) :
    (strong2.toCand.lab b).IsMem :=
  strong2.toCand.cause_mem h

example : seq3.toCand.FenceSCAx .generic (seq3.toCand.Cause .generic .rfFr) :=
  seq3.toCand.fenceSCAx_cause _ _

example : strong2.toCand.FenceSCAx .notGeneric (strong2.toCand.Cause .notGeneric .rfCoFr) :=
  strong2.toCand.fenceSCAx_cause _ _

example (X : Cand) (h : X.FenceSCClause .generic .rfFr .base) :
    X.FenceSCClause .generic .rfFr .full :=
  X.fenceSCClause_anti _ _ (by decide) h

example (X : Cand) (h : X.FenceSCClause .notGeneric .rfCoFr .full) :
    X.FenceSCClause .notGeneric .rfCoFr .absent :=
  X.fenceSCClause_anti _ _ (by decide) h

example (X : Cand) (h : X.Allowed text) : X.Allowed low :=
  X.allowed_anti (PTXOptions.bot_le text) h

example (X : Cand) (h : X.Allowed low.top) : X.Allowed low :=
  X.allowed_anti (PTXOptions.le_top low) h

example {a b : Fin 3} (h : Relation.TransGen seq3.toCand.po a b) : a < b :=
  Interleaving.lt_of_transGen seq3 (fun _ _ h => h.1) h

example {a b : Fin 2} (h : Relation.TransGen strong2.toCand.co a b) : a < b :=
  Interleaving.lt_of_transGen strong2 (fun _ _ h => h.1) h

example {a b : Fin 3} (h : seq3.toCand.FR a b) : a < b := Interleaving.fr_lt seq3 h
example {a b : Fin 2} (h : strong2.toCand.FR a b) : a < b := Interleaving.fr_lt strong2 h

example {a b : Fin 3} (h : seq3.toCand.ObsOrd .generic a b) : a < b :=
  Interleaving.obsOrd_lt seq3 .generic h

example {a b : Fin 2} (h : strong2.toCand.ObsOrd .notGeneric a b) : a < b :=
  Interleaving.obsOrd_lt strong2 .notGeneric h

example {a b : Fin 3} (h : seq3.toCand.SW .generic a b) : a < b :=
  Interleaving.sw_lt seq3_valid .generic h
example {a b : Fin 2} (h : strong2.toCand.SW .notGeneric a b) : a < b :=
  Interleaving.sw_lt strong2_valid .notGeneric h

example {a b : Fin 3} (h : seq3.toCand.Base .generic a b) : a < b :=
  Interleaving.base_lt seq3_valid .generic h

example {a b : Fin 2} (h : strong2.toCand.Base .notGeneric a b) : a < b :=
  Interleaving.base_lt strong2_valid .notGeneric h

example {a b : Fin 3} (h : seq3.toCand.Cause .generic .rfFr a b) : a < b :=
  Interleaving.cause_lt seq3_valid .generic .rfFr h

example {a b : Fin 2} (h : strong2.toCand.Cause .notGeneric .rfCoFr a b) : a < b :=
  Interleaving.cause_lt strong2_valid .notGeneric .rfCoFr h

example : seq3.toCand.NoThinAir .syn := Interleaving.noThinAir seq3_valid .syn
example : strong2.toCand.NoThinAir .sem := Interleaving.noThinAir strong2_valid .sem

/-! ## Footprints, strata and axioms -/

/-- A toy statement of D1's shape over `PTX95 P O o`, for every program, observations, option and
launch: a raw-consistent execution keeps `noReadFuture`, `noReadStale` and `coOrd`. -/
@[stratum U]
theorem toy_d1 (P : Prog) (O : SpaceObs P) (o : PTXOptions) {L : Launch}
    (X : (ptxSpace P O).Exec L) (h : (PTX95 P O o).Consistent X) :
    (PTX95 P O o).Holds .noReadFuture X ∧ (PTX95 P O o).Holds .noReadStale X ∧
      (PTX95 P O o).Holds .coOrd X :=
  ⟨Provides.holds X h, Provides.holds X h, Provides.holds X h⟩

/--
info: footprint of GPUCore.Tests.PTX95.toy_d1: 18 clauses
  GPUCore.PTX.NoMixedRace: PTX-8.7.2-MIXED (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Atomicity: PTX-8.10.3-ATOMICITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CausalityAx: PTX-8.10.6-CAUSALITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Cause: R-CAUSALITY-SHAPE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CoDef: PTX-8.9.6-CO (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Coherence: PTX-8.10.1-COHERENCE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCAx: PTX-8.10.2-FENCE-SC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCOverBase: R-FENCE-SC-BASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.NTASem: PTX-8.10.4-NTA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.NTASyn: R-NTA-SYNTACTIC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.PPBase: R-SAMEADDR (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.Racy: PTX-8.7.1-RACE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.RmwAtomicity: PTX-8.10.3-RMW (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.RmwSerial: R-RMW-SERIAL, PTX-8.7.2-RMW-PARTIAL (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.SCOrder: PTX-8.9.3-SC-ORDER (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.SCPerLocAx: PTX-8.10.5-SC-PER-LOC (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint toy_d1

/-- info: lint_strata: 31 declarations, no violation -/
#guard_msgs in
#lint_strata PTX95.race_iff PTX95.mixedSizeRace_iff PTX95.provides_noReadFuture
  PTX95.provides_noReadStale PTX95.provides_coOrd PTX95.provides_coTotalStrong
  PTX95.provides_rmwAtomic PTX95.provides_barPhase PTX95.provides_fenceSC PTX95.provides_ntaSyn
  PTX95.provides_ntaSem PTX95.survivorsRaw PTX95Raw.applies_of_raw Cand.rfFree_base
  Cand.cause_of_rfFree applies_of_sizeCert Cand.cause_mem Cand.fenceSCAx_cause
  Cand.fenceSCClause_anti Cand.allowed_anti PTX95.anti PTX95.race_anti PTX95.mixed_anti
  Interleaving.sw_lt Interleaving.base_lt Interleaving.cause_lt Interleaving.noThinAir tsc_ptx95
  PTX95.tsc toy_d1 SizeCert.of_singleGranule

/-- info: 'GPUCore.PTX.tsc_ptx95' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms tsc_ptx95

/-- info: 'GPUCore.applies_of_sizeCert' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms applies_of_sizeCert

/-- info: 'GPUCore.PTX.SizeCert.of_singleGranule' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms SizeCert.of_singleGranule

/-- info: 'GPUCore.PTX95.anti' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms PTX95.anti

/-- info: 'GPUCore.PTXOptions.top_mem' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms PTXOptions.top_mem

/-- info: 'GPUCore.Tests.PTX95.mixed_not_applies' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms mixed_not_applies

/-! ## `ordAcyclic` is not a law (BUGS.md B120) -/

/-- `barCycle_allowed` at `low`: `barCycle` satisfies the clauses of `PTX95 low`. -/
example : barCycle.Allowed low := barCycle_allowed low

/-- `barCycle_allowed` at `text`. -/
example : barCycle.Allowed text := barCycle_allowed text

/-- `barCycle_cause` at the readings of `low`: the read of `barCycle` precedes itself. -/
example : barCycle.Cause low.fenceProxy low.causality (1 : Fin 3) (1 : Fin 3) :=
  barCycle_cause _ _

/-- `barCycle_cause` at the readings of `text`. -/
example : barCycle.Cause text.fenceProxy text.causality (1 : Fin 3) (1 : Fin 3) :=
  barCycle_cause _ _

/-- `PTX95.not_provides_ordAcyclic` at `low`, for the program whose one candidate is `barCycle`,
at any launch. -/
example (L : Launch) : ¬ Provides (PTX95 (prog barCycle) (obs _) low) .ordAcyclic :=
  PTX95.not_provides_ordAcyclic ⟨L, rfl⟩

/-- `PTX95.not_provides_ordAcyclic` at `text`. -/
example (L : Launch) : ¬ Provides (PTX95 (prog barCycle) (obs _) text) .ordAcyclic :=
  PTX95.not_provides_ordAcyclic ⟨L, rfl⟩

/-! ## Barrier well-formedness and `ordAcyclic` (BUGS.md B120)

the proposed repair of B120 is a condition on candidates that a thread waits at a barrier
phase only after its own arrive in that phase (`OwnArriveFirst`). `barCycle` breaks it, but it
does not give `ordAcyclic`: `barCross` has two threads whose own arrives precede their waits and
whose barriers cross, so that each waits for an arrive that the other makes after its own wait; it
satisfies the clauses of every option and has a read that precedes itself in causality order.
`poCycle` has no barrier event and a program order with a cycle; it did the same until audit 106
H3, and now satisfies no option's clauses (`poCycle_not_allowed`). What gives
`ordAcyclic` is a valid interleaving (`Interleaving.ordAcyclic`, `PTX95.provides_ordAcyclic`). -/

/-- the proposed barrier well-formedness for B120: every arrive that synchronizes with a
wait of its own thread (`Cand.BarSW`, R-BAR-PHASE) precedes the wait in program order. -/
def OwnArriveFirst (X : Cand) : Prop :=
  ∀ a b, X.BarSW a b → (X.lab a).thread = (X.lab b).thread → X.po a b

/-- **A candidate with no write, `fence.sc`, reads-from, coherence, Fence-SC order or dependency
satisfies the clauses of every option**, for every such candidate whose program order relates no
memory operation to a memory operation and relates events of one thread (`Label.SameThread`, as
`Cand.WellFormed` asks since audit 104 F3), and which is a strict order that compares any two
events of one thread (`Cand.PoOrder`; the comparison since audit 107 M1): its memory operations
are reads of the initial value that no write follows, and SC per location has no edge between
memory operations. -/
theorem allowed_of_quiet (X : Cand) (hw : ∀ e, ¬ (X.lab e).IsWrite)
    (hfs : ∀ e, ¬ (X.lab e).IsFenceSC) (hrf : ∀ w r ℓ, ¬ X.rf w r ℓ) (hco : ∀ a b, ¬ X.co a b)
    (hsc : ∀ a b, ¬ X.sc a b) (hdep : ∀ a b, ¬ X.dep a b) (hsdep : ∀ a b, ¬ X.sdep a b)
    (hpo : ∀ a b, (X.lab a).IsMem → (X.lab b).IsMem → ¬ X.po a b)
    (hpt : ∀ a b, X.po a b → (X.lab a).SameThread (X.lab b)) (hord : X.PoOrder)
    (o : PTXOptions) : X.Allowed o := by
  refine ⟨⟨fun _ _ _ h => (hrf _ _ _ h).elim, fun _ _ _ _ h => (hrf _ _ _ h).elim,
    fun _ _ h => (hco _ _ h).elim, fun _ _ h => (hsc _ _ h).elim, hpt, hord⟩,
    ⟨fun _ h => hco _ _ h, fun _ _ _ h => (hco _ _ h).elim,
    fun w _ _ h => absurd h (hw w), fun w _ h => absurd h (hw w)⟩,
    fun w _ h => absurd h (hw w), fun _ w _ h => absurd h (hw w),
    fun a _ ha => absurd (Or.inr ha) (hw a), fun _ a _ hp => absurd (Or.inr hp.2.1) (hw a),
    ⟨fun _ _ _ _ h => hrf _ _ _ h, fun w _ _ _ h => hw w h.1⟩, ?_, ?_,
    fun _ => ⟨fun _ h => hsc _ _ h, fun _ _ _ h => (hsc _ _ h).elim,
      fun f _ _ hf => absurd hf (hfs f)⟩, ?_⟩
  · intro _ s hmem _ a _ hcyc
    obtain ⟨b, ⟨hx, hy, h⟩, -⟩ := Relation.TransGen.head'_iff.mp hcyc
    rcases h with h | ⟨_, h⟩ | h | ⟨-, _, h, -⟩
    · exact hpo a b (hmem a hx) (hmem b hy) h
    · exact hrf _ _ _ h
    · exact hco _ _ h
    · exact hw b h
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (hfs f)
    | full => exact fun f _ hf => absurd hf (hfs f)
  · have nta : ∀ d, X.NoThinAir d := fun d a hcyc => by
      obtain ⟨b, h | ⟨_, h⟩, -⟩ := Relation.TransGen.head'_iff.mp hcyc
      · cases d
        · exact hdep _ _ h
        · exact hsdep _ _ h
      · exact hrf _ _ _ h
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- `allowed_of_quiet` at `barCycle` and `low`: it gives `barCycle_allowed low` again. -/
example : barCycle.Allowed low :=
  allowed_of_quiet barCycle barCycle_not_isWrite barCycle_not_fenceSC (fun _ _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (fun a b ha hb h => by
      rw [barCycle_isMem a ha, barCycle_isMem b hb] at h
      exact absurd (show (1 : Fin 3) < 1 from h) (by decide)) (fun _ _ _ => rfl)
    ⟨fun a h => @lt_irrefl (Fin 3) _ a h, fun _ _ _ h h' => @lt_trans (Fin 3) _ _ _ _ h h',
      fun _ => Set.toFinite (α := Fin 3) _, fun a b _ => (@lt_trichotomy (Fin 3) _ a b).elim
        (fun h => .inr (.inl h)) fun h => h.elim .inl fun h => .inr (.inr h)⟩ low

/-- `barCycle` breaks `OwnArriveFirst`: its arrive, the event 2, follows the wait, the event 0, of
the same thread. -/
example : ¬ OwnArriveFirst barCycle := fun h =>
  absurd (show (2 : Fin 3) < 0 from h (2 : Fin 3) (0 : Fin 3) ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩ rfl)
    (by decide)

/-- **A program-order cycle** (BUGS.md B120): a weak read of the byte 0 by the thread 0
and an `.acq_rel` fence of the same thread, each before the other in program order, with no
reads-from, coherence, Fence-SC order or dependency. -/
abbrev poCycle : Cand where
  E := Fin 2
  lab i :=
    { kind := if i = 0 then .read else .fence, sem := if i = 0 then .weak else .acqRel,
      scope := .cta, thread := 0, cta := 0, cluster := 0, gpu := 0, proxy := none, addr := 0,
      size := 1, bar := 0, phase := 0, mem := .device }
  po a b := a ≠ b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `poCycle` has no barrier event, so it keeps `OwnArriveFirst`. -/
theorem poCycle_ownArriveFirst : OwnArriveFirst poCycle := by
  unfold OwnArriveFirst Cand.BarSW Label.SameCta Label.SameCluster; decide

/-- **Audit 106 H3's regression: `poCycle` satisfies no option's clauses** (`Cand.Allowed`): its
program order relates the read to the fence and the fence to the read, so a transitive program
order would relate the read to itself (`Cand.PoOrder`). Before (round 96 to 106), `poCycle`
satisfied the clauses of every option (`poCycle_allowed`, by `allowed_of_quiet`). -/
theorem poCycle_not_allowed (o : PTXOptions) : ¬ poCycle.Allowed o := fun h =>
  h.1.poOrder.1 (0 : Fin 2)
    (h.1.poOrder.2.1 _ (1 : Fin 2) _ (show (0 : Fin 2) ≠ 1 by decide) (show (1 : Fin 2) ≠ 0 by decide))

/-- The read of `poCycle` precedes itself in causality order, for every fence proxy reading and
causality shape: it precedes the fence in program order, which precedes it. -/
theorem poCycle_cause (fp : FenceProxy) (cs : CausalityShape) :
    poCycle.Cause fp cs (0 : Fin 2) (0 : Fin 2) := by
  refine Or.inl ⟨.tail (b := (1 : Fin 2)) (.single (Or.inl (by decide))) (Or.inl (by decide)),
    ⟨0, ?_, ?_⟩, Or.inl ⟨rfl, Or.inr ⟨rfl, ⟨rfl, rfl⟩, rfl⟩⟩⟩
  all_goals (unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide)

/-- The kinds of the events of `barCross`: the thread 0 arrives at and waits at the barrier 1,
reads, and arrives at the barrier 0; the thread 1 arrives at and waits at the barrier 0, and
arrives at the barrier 1. -/
def crossKind (i : Fin 7) : Kind :=
  if i = 1 ∨ i = 5 then .barWait else if i = 2 then .read else .barArrive

/-- **Crossing barriers** (BUGS.md B120): the events 0-3 of the thread 0 and 4-6 of the
thread 1 (`crossKind`), in one CTA, at the barriers 1 (the events 0, 1 and 6) and 0 (the others),
all in phase 0; the read is weak and reads the byte 0. Program order is the order of `Fin 7`
within a thread, and there is no reads-from, coherence, Fence-SC order or dependency. The wait of
each thread synchronizes with the arrive that the other makes after its own wait. -/
abbrev barCross : Cand where
  E := Fin 7
  lab i :=
    { kind := crossKind i, sem := .weak, scope := .cta, thread := if i.val < 4 then 0 else 1,
      cta := 0, cluster := 0, gpu := 0, proxy := none, addr := 0, size := 1,
      bar := if i = 0 ∨ i = 1 ∨ i = 6 then 1 else 0, phase := 0, mem := .device }
  po a b := a < b ∧ (a.val < 4 ↔ b.val < 4)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `barCross` keeps `OwnArriveFirst`: each thread arrives at a barrier before it waits there. -/
theorem barCross_ownArriveFirst : OwnArriveFirst barCross := by
  unfold OwnArriveFirst Cand.BarSW Label.SameCta Label.SameCluster; decide

/-- Two events of `barCross` of one thread (`Label.SameThread`) are both among the first four or
both not. -/
theorem barCross_sameThread : ∀ a b : Fin 7, (barCross.lab a).SameThread (barCross.lab b) →
    (a.val < 4 ↔ b.val < 4) := by
  unfold Label.SameThread Label.tid; decide

/-- `barCross` satisfies the clauses of every option (`allowed_of_quiet`). -/
theorem barCross_allowed (o : PTXOptions) : barCross.Allowed o :=
  allowed_of_quiet barCross (by unfold Label.IsWrite; decide)
    (by unfold Label.IsFenceSC; decide) (fun _ _ _ h => h) (fun _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (by unfold Label.IsMem Label.IsRead Label.IsWrite; decide)
    (by unfold Label.SameThread Label.tid; decide)
    ⟨fun a h => lt_irrefl a h.1, fun _ _ _ h h' => ⟨lt_trans h.1 h'.1, h.2.trans h'.2⟩,
      fun _ => Set.toFinite _, fun a b h => (lt_trichotomy a b).elim
        (fun h' => .inr (.inl ⟨h', barCross_sameThread a b h⟩)) fun h' => h'.elim .inl
          fun h' => .inr (.inr ⟨h', (barCross_sameThread a b h).symm⟩)⟩ o

/-- The read of `barCross` precedes itself in causality order, for every fence proxy reading and
causality shape: it precedes the arrive 3 in program order, which synchronizes with the wait 5,
which precedes the arrive 6, which synchronizes with the wait 1, which precedes the read. -/
theorem barCross_cause (fp : FenceProxy) (cs : CausalityShape) :
    barCross.Cause fp cs (2 : Fin 7) (2 : Fin 7) := by
  have sw : ∀ a b : Fin 7, barCross.BarSW a b → barCross.po a b ∨ barCross.SW fp a b :=
    fun _ _ h => Or.inr (Or.inr (Or.inl h))
  refine Or.inl ⟨.tail (b := (1 : Fin 7)) (.tail (b := (6 : Fin 7)) (.tail (b := (5 : Fin 7))
    (.tail (b := (3 : Fin 7)) (.single (Or.inl (by decide))) (sw _ _ ?_)) (Or.inl (by decide)))
    (sw _ _ ?_)) (Or.inl (by decide)), ⟨0, ?_, ?_⟩, Or.inl ⟨rfl, Or.inr ⟨rfl, ⟨rfl, rfl⟩, rfl⟩⟩⟩
  all_goals first
    | (unfold Cand.BarSW Label.SameCta Label.SameCluster; decide)
    | (unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide)

/-- The arrive 6 of `barCross` synchronizes with its wait 1 (`Cand.BarSW`): both at the barrier 1,
in phase 0, in one CTA. -/
theorem barCross_barSW_61 : barCross.BarSW (6 : Fin 7) (1 : Fin 7) := by
  unfold Cand.BarSW Label.SameCta Label.SameCluster; decide

/-- The arrive 3 of `barCross` synchronizes with its wait 5 (`Cand.BarSW`): both at the barrier 0,
in phase 0, in one CTA. -/
theorem barCross_barSW_35 : barCross.BarSW (3 : Fin 7) (5 : Fin 7) := by
  unfold Cand.BarSW Label.SameCta Label.SameCluster; decide

/-- **`barCross`'s barriers cannot complete: its wait 1 precedes itself along
`Cand.PreservedRfBar`**: the wait 1 precedes the arrive 3 in program order, which
PTX preserves at a barrier (`Cand.Preserved`); 3 synchronizes with the wait 5 (`Cand.BarSW`), which
precedes the arrive 6, which synchronizes with 1. -/
theorem barCross_cycle :
    Relation.TransGen barCross.PreservedRfBar (1 : Fin 7) (1 : Fin 7) :=
  .tail (b := (6 : Fin 7)) (.tail (b := (5 : Fin 7)) (.tail (b := (3 : Fin 7))
    (.single (.inl ⟨by decide, .inl (by unfold Label.Plain; decide)⟩))
    (.inr (.inr (.inl (.inl barCross_barSW_35)))))
    (.inl ⟨by decide, .inl (by unfold Label.Plain; decide)⟩))
    (.inr (.inr (.inl (.inl barCross_barSW_61))))

/-- **Audit 108 H1's regression: the set of all seven events of `barCross` is no cut**
(`PTX.Cut`): its wait 1 is on a cycle (`barCross_cycle`). Before, the replay relation was program
order and reads-from only, and the full set was a cut (scratch/s109/b/verify/R108-H1.lean). -/
theorem barCross_univ_not_cut : ¬ ∃ c : Cut barCross, c.1.1 = Set.univ :=
  fun ⟨c, hc⟩ => c.2 1 (by rw [hc]; trivial) barCross_cycle

/-- **Audit 108 H1's regression: the events 0 and 1 of `barCross` are no cut**: a cut that holds
the wait 1 holds the arrive 6 that synchronizes with it (`Cut.mem_of_barSW`). Before, `{0, 1}`
was a cut, passing the wait 1 without the arrive 6. -/
theorem barCross_01_not_cut : ¬ ∃ c : Cut barCross, c.1.1 = {0, 1} := by
  rintro ⟨c, hc⟩
  have h := c.mem_of_barSW barCross_barSW_61 (by rw [hc]; simp)
  rw [hc] at h
  simp at h

/-- `Cut.mem_of_barSW` at `barCross`'s wait 5: a cut that holds it holds the arrive 3. -/
example (c : Cut barCross) (h : (5 : Fin 7) ∈ c.1.1) : (3 : Fin 7) ∈ c.1.1 :=
  c.mem_of_barSW barCross_barSW_35 h

/-- `Replay.not_reached_of_cycle` at `barCross`'s wait 1: it is reached by no cut. -/
example : ¬ Replay.Reached barCross.PreservedRfBar (1 : Fin 7) :=
  Replay.not_reached_of_cycle barCross_cycle

/-- `PTX95` provides `ordAcyclic` for the program whose one candidate is `poCycle`, at `low`, since
`poCycle` is not allowed (`poCycle_not_allowed`). Before audit 106 H3 it was, and `PTX95` did not
provide `ordAcyclic` there. -/
example : Provides (PTX95 (prog poCycle) (obs _) low) .ordAcyclic :=
  ⟨fun X h => by
    obtain ⟨_, rfl⟩ := X
    exact absurd h (poCycle_not_allowed low)⟩

/-- `PTX95` does not provide `ordAcyclic` for the program whose one candidate is `barCross`, at
`text`. -/
example (L : Launch) : ¬ Provides (PTX95 (prog barCross) (obs _) text) .ordAcyclic :=
  fun ⟨hp⟩ => hp (L := L) ⟨barCross, rfl⟩ (barCross_allowed text) (2 : Fin 7)
    (.single (barCross_cause _ _))

/-- `Interleaving.ordAcyclic` at `rmw2` and `low`. -/
example : rmw2.toCand.holds low .ordAcyclic := Interleaving.ordAcyclic rmw2_valid low

/-- `Interleaving.ordAcyclic` at `fresh` and `text`. -/
example : fresh.toCand.holds text .ordAcyclic := Interleaving.ordAcyclic fresh_valid text

/-- `PTX95.provides_ordAcyclic` at `low`, for the program whose one candidate is that of `rmw2`. -/
example : Provides (PTX95 (prog rmw2.toCand) (obs _) low) .ordAcyclic :=
  PTX95.provides_ordAcyclic fun _ _ h => ⟨rmw2, rmw2_valid, h⟩

/-- `PTX95.provides_ordAcyclic` at `text`, for the program whose one candidate is that of
`fresh`. -/
example : Provides (PTX95 (prog fresh.toCand) (obs _) text) .ordAcyclic :=
  PTX95.provides_ordAcyclic fun _ _ h => ⟨fresh, fresh_valid, h⟩

/-- info: lint_strata: 5 declarations, no violation -/
#guard_msgs in
#lint_strata barCycle_allowed barCycle_cause PTX95.not_provides_ordAcyclic
  Interleaving.ordAcyclic PTX95.provides_ordAcyclic

/-! ## D1's laws at the endpoint rules a certificate uses (audit GPU-01)

At cf290fad `chain` held of no PTX execution and `D1Laws` asked it at every endpoint rule, so no
program with a raw-consistent candidate had D1's laws under `PTX95`
(scratch/s103/b/verify/GPU-01.lean). -/

/-- `PTX95.provides_chain` at `.generic` and `low`, for every program. -/
example (P : Prog) (O : SpaceObs P) : Provides (PTX95 P O low) (.chain .generic) :=
  PTX95.provides_chain _

/-- `PTX95.provides_chain` at `.sameCta` and `text`, for every program. -/
example (P : Prog) (O : SpaceObs P) : Provides (PTX95 P O text) (.chain .sameCta) :=
  PTX95.provides_chain _

/-- GPU-01's regression: under every option, the candidate of `rmw2` is raw-consistent and
`PTX95` provides D1's laws at every endpoint rule for its program. -/
theorem rmw2_d1Laws (o : PTXOptions) (L : Launch) :
    (PTX95 (prog rmw2.toCand) (obs _) o).Consistent
        (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L) ∧
      D1Laws (PTX95 (prog rmw2.toCand) (obs _) o) Set.univ :=
  ⟨tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _), PTX95.d1Laws _ fun _ _ h => ⟨rmw2, rmw2_valid, h⟩⟩

/-- The same at `fresh`. -/
theorem fresh_d1Laws (o : PTXOptions) (L : Launch) :
    (PTX95 (prog fresh.toCand) (obs _) o).Consistent
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) ∧
      D1Laws (PTX95 (prog fresh.toCand) (obs _) o) Set.univ :=
  ⟨tsc_ptx95 o fresh_valid (fresh_raceFree _ _),
    PTX95.d1Laws _ fun _ _ h => ⟨fresh, fresh_valid, h⟩⟩

/-- `PTX95.not_d1Laws` at `text`, for the program whose one candidate is `barCycle`, at the
generic endpoint rule alone. -/
example (L : Launch) : ¬ D1Laws (PTX95 (prog barCycle) (obs _) text) {.generic} :=
  PTX95.not_d1Laws _ ⟨L, rfl⟩

/-- `PTX95` with its same-CTA chain removed: `chain .sameCta` holds of no execution, every other
law means what it means under `PTX95`. -/
@[expose] def noSameCta (P : Prog) (O : SpaceObs P) (o : PTXOptions) :
    Contract (ptxSpace P O) PTXVocab where
  __ := PTX95 P O o
  Holds l _ X := l ≠ .chain .sameCta ∧ Cand.holds X.1 o l

/-- Every law but `chain .sameCta` that `PTX95` provides, `noSameCta` provides. -/
theorem noSameCta_provides {P : Prog} {O : SpaceObs P} {o : PTXOptions} {l : Law PTXVocab}
    (hl : l ≠ .chain .sameCta) [h : Provides (PTX95 P O o) l] : Provides (noSameCta P O o) l :=
  ⟨fun X hX => ⟨hl, h.holds X hX⟩⟩

/-- `noSameCta`'s meaning of `ordAcyclic` is `PTX95`'s, the shared one. -/
theorem noSameCta_lawSound {P : Prog} {O : SpaceObs P} {o : PTXOptions} :
    LawSound (noSameCta P O o) :=
  ⟨fun X h => PTX95.lawSound.ordAcyclic X h.2⟩

/-- GPU-01's regression, the missing chain: `noSameCta` has D1's laws at the generic endpoint rule
for the program of `rmw2`, under every option, and at no set holding `.sameCta`, so a
certificate that orders a pair through the same-CTA rule cannot use it. -/
theorem noSameCta_d1Laws (o : PTXOptions) (L : Launch) :
    D1Laws (noSameCta (prog rmw2.toCand) (obs _) o) {.generic} ∧
      ¬ D1Laws (noSameCta (prog rmw2.toCand) (obs _) o) {.sameCta} := by
  have ac : Provides (PTX95 (prog rmw2.toCand) (obs _) o) .ordAcyclic :=
    PTX95.provides_ordAcyclic fun _ _ h => ⟨rmw2, rmw2_valid, h⟩
  refine ⟨⟨noSameCta_provides (by nofun), noSameCta_provides (by nofun),
    noSameCta_provides (by nofun), noSameCta_provides (h := ac) (by nofun), ?_,
    noSameCta_provides (by nofun), noSameCta_lawSound⟩, ?_⟩
  · intro ep hep
    obtain rfl : ep = .generic := hep
    exact noSameCta_provides (h := PTX95.provides_chain _) (by nofun)
  · exact D1Laws.not_of_not_holds (Set.mem_singleton _) (L := L) ⟨rmw2.toCand, rfl⟩
      (tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _)) fun h => h.1 rfl

/-- `D1Laws.mono`: `PTX95` has D1's laws at the generic endpoint rule for the program of `rmw2`,
from `rmw2_d1Laws`'s at every rule. -/
example (o : PTXOptions) (L : Launch) : D1Laws (PTX95 (prog rmw2.toCand) (obs _) o) {.generic} :=
  have := (rmw2_d1Laws o L).2
  D1Laws.mono (Set.subset_univ _)

/-! ## The endpoint rules a certificate uses, and programs of several candidates
-/

/-- A certificate that orders its one pair through a chain at the generic endpoint rule. -/
def genCert : OrderCert PTXVocab Unit := ⟨fun _ => [.chain .generic], fun _ => List.cons_ne_nil _ _⟩

/-- A certificate that orders its one pair through a chain at the same-CTA endpoint rule. -/
def ctaCert : OrderCert PTXVocab Unit := ⟨fun _ => [.chain .sameCta], fun _ => List.cons_ne_nil _ _⟩

/-- `genCert` uses the generic endpoint rule and no other. -/
theorem genCert_endpoints : genCert.endpoints = {.generic} := by
  ext ep
  simp [OrderCert.endpoints, genCert]
  exact ⟨fun h => by cases h; exact Set.mem_singleton _, fun h => by rw [Set.mem_singleton_iff.1 h]⟩

/-- **The D1 consumer at the rules a certificate uses**: `noSameCta`, which lacks
the same-CTA chain, serves `genCert`, which uses only the generic rule: on the raw-consistent
candidate of `rmw2`, under every option, the law of `genCert`'s one step holds and the order is
acyclic. -/
theorem genCert_laws (o : PTXOptions) (L : Launch) :
    (∀ p, ∀ s ∈ genCert.witness p, (noSameCta (prog rmw2.toCand) (obs _) o).Holds s.law
        (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L)) ∧
      (noSameCta (prog rmw2.toCand) (obs _) o).OrdAcyclic
        (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L) := by
  have : D1Laws (noSameCta (prog rmw2.toCand) (obs _) o) genCert.endpoints := by
    rw [genCert_endpoints]
    exact (noSameCta_d1Laws o L).1
  exact OrderCert.laws genCert (fun _ _ h => by simp [genCert] at h) _
    (tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _))

/-- **No D1 laws for a certificate that uses the missing rule**: `ctaCert` uses
the same-CTA rule, so `noSameCta` does not provide D1's laws at its endpoint rules, under every
option. -/
theorem ctaCert_not_d1Laws (o : PTXOptions) (L : Launch) :
    ¬ D1Laws (noSameCta (prog rmw2.toCand) (obs _) o) ctaCert.endpoints :=
  D1Laws.not_of_not_holds ⟨(), List.mem_singleton_self _⟩ (L := L) ⟨rmw2.toCand, rfl⟩
    (tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _)) fun h => h.1 rfl

/-- The program of the two valid interleavings `rmw2` and `fresh`, at every launch. -/
@[expose] def twoProg : Prog := Prog.ofTraces fun _ => {rmw2, fresh}

/-- **Audit 103 F6's regression with two candidates**: the candidates of `rmw2` and `fresh` are
both candidates of `twoProg` and raw-consistent under `PTX95`, and `PTX95` provides D1's laws at
every endpoint rule for `twoProg`, at every option (`PTX95.d1Laws_ofTraces`). One program of
two valid interleavings; `PTX95.d1Laws_ofTraces` covers every program of valid interleavings, and
no program with a weak candidate. -/
theorem twoProg_d1Laws (o : PTXOptions) (L : Launch) :
    (PTX95 twoProg (obs _) o).Consistent
        (⟨rmw2.toCand, Exists.intro rmw2 ⟨Set.mem_insert _ _, rmw2_valid, rfl⟩⟩ :
          (ptxSpace twoProg (obs _)).Exec L) ∧
      (PTX95 twoProg (obs _) o).Consistent
        (⟨fresh.toCand, Exists.intro fresh
            ⟨Set.mem_insert_of_mem _ (Set.mem_singleton _), fresh_valid, rfl⟩⟩ :
          (ptxSpace twoProg (obs _)).Exec L) ∧
      D1Laws (PTX95 twoProg (obs _) o) Set.univ :=
  ⟨tsc_ptx95 o rmw2_valid (rmw2_raceFree _ _), tsc_ptx95 o fresh_valid (fresh_raceFree _ _),
    PTX95.d1Laws_ofTraces _ _⟩

/-! ## Checked ordering certificates -/

/-- **The empty witness is rejected**: no certificate for the one pair of `Unit`
has the empty witness (`OrderCert.nonempty`); round 104's `⟨fun _ => []⟩` was a certificate. -/
theorem emptyWitness_rejected : ¬ ∃ c : OrderCert PTXVocab Unit, c.witness () = [] :=
  fun ⟨c, h⟩ => c.nonempty () h

/-- The same for the two pairs of `Bool`: no certificate has the empty witness at either. -/
example (p : Bool) : ¬ ∃ c : OrderCert PTXVocab Bool, c.witness p = [] :=
  fun ⟨c, h⟩ => c.nonempty p h

/-- The events 0 and 1 of `seq3` meet the generic endpoint rule under every fence proxy
reading: they overlap at the byte 2 and act in the generic proxy. -/
theorem seq3_generic (fp : FenceProxy) :
    seq3.toCand.EndpointOK fp .generic (0 : Fin 3) (1 : Fin 3) :=
  ⟨⟨2, ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩⟩, rfl,
    Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl),
    Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl)⟩

/-- **`OrderCert.ord` on `seq3`**: `genCert`'s check passes on the candidate of
`seq3` for the pair of its events 0 and 1 at the byte 2 (program order, at the generic endpoint
rule), so under every option causality order orders 0 before 1, transitively, and not 1
before 0. -/
theorem seq3_genCert_ord (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog seq3.toCand) (obs _) o).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (0 : Fin 3) (1 : Fin 3) ∧
      ¬ Relation.TransGen ((PTX95 (prog seq3.toCand) (obs _) o).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (1 : Fin 3) (0 : Fin 3) :=
  have : D1Laws (PTX95 (prog seq3.toCand) (obs _) o) genCert.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨seq3, seq3_valid, h⟩
  OrderCert.ord genCert (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
    (fun _ _ h => by simp [genCert] at h)
    (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
    (tsc_ptx95 o seq3_valid (seq3_raceFree _ _)) (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3)))
    (fun _ => .cons (b := (1 : Fin 3)) ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
      seq3.reached_of_noWait seq3_valid (by decide) _,
      .single (.inl ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
        seq3.reached_of_noWait seq3_valid (by decide) _, (by decide : (0 : Fin 3) < 1), rfl⟩),
      seq3_generic _⟩ (.nil _))
    ()

/-- **`OrderCert.ord` on `fresh`**: `genCert`'s check passes on the candidate of
`fresh` for the pair of its write and read at the byte 0, so under every option causality order
orders the write before the read, transitively, and not the read before the write. -/
theorem fresh_genCert_ord (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog fresh.toCand) (obs _) o).ord
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) (0 : ℕ))
        (0 : Fin 2) (1 : Fin 2) ∧
      ¬ Relation.TransGen ((PTX95 (prog fresh.toCand) (obs _) o).ord
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) (0 : ℕ))
        (1 : Fin 2) (0 : Fin 2) :=
  have : D1Laws (PTX95 (prog fresh.toCand) (obs _) o) genCert.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨fresh, fresh_valid, h⟩
  OrderCert.ord genCert (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
    (fun _ _ h => by simp [genCert] at h)
    (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
    (tsc_ptx95 o fresh_valid (fresh_raceFree _ _)) (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2)))
    (fun _ => .cons (b := (1 : Fin 2)) ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
      fresh.reached_of_noWait fresh_valid (by decide) _,
      .single (.inl ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
        fresh.reached_of_noWait fresh_valid (by decide) _, (by decide : (0 : Fin 2) < 1), rfl⟩),
      ⟨0, wrRd_byte 0 (ℓ := 0) (by decide),
      wrRd_byte 1 (ℓ := 0) (by decide)⟩, rfl, Label.actsIn_generic _ _ (wrRd_isMem 0) (.inl rfl),
      Label.actsIn_generic _ _ (wrRd_isMem 1) (.inl rfl)⟩ (.nil _)) ()

/-- **The check fails when the steps do not order the pair**: on the candidate
of `seq3`, under every option, `genCert`'s one chain step does not lead from the event 1 back to
0, since base causality follows trace order (`Interleaving.base_lt`). -/
theorem seq3_genCert_not_orders (o : PTXOptions) (L : Launch) :
    ¬ genCert.Orders (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
      (fun _ => ((2 : ℕ), (1 : Fin 3), (0 : Fin 3))) := by
  intro h
  rcases h () with _ | ⟨hs, hp⟩
  cases hp
  exact absurd (Interleaving.base_lt seq3_valid _ (Cand.restrict_base hs.2.2.1))
    (by decide : ¬ (1 : Fin 3) < 0)

/-- The same on `fresh`: `genCert`'s step does not lead from the read back to the write. -/
example (o : PTXOptions) (L : Launch) :
    ¬ genCert.Orders (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (1 : Fin 2), (0 : Fin 2))) := by
  intro h
  rcases h () with _ | ⟨hs, hp⟩
  cases hp
  exact absurd (Interleaving.base_lt fresh_valid _ (Cand.restrict_base hs.2.2.1))
    (by decide : ¬ (1 : Fin 2) < 0)

/-! ## Race freedom from a checked certificate -/

/-- The pairs of the certificate in trace order of the interleaving `tr`: a byte `ℓ` and two
events `a < b` of `tr` that conflict at `ℓ` (`Cand.Conflict`) and are reached (`Replay.Reached` at
`Cand.PreservedRfBar`; audit 115 H1: `PTX95.stepMeaning`'s steps lead between reached events, and
the conflicts of `ptxSpace` are of reached events). -/
@[expose] def TracePair (tr : Interleaving) : Type :=
  {q : ℕ × Fin tr.n × Fin tr.n // q.2.1 < q.2.2 ∧ tr.toCand.Conflict q.2.1 q.2.2 q.1 ∧
    Replay.Reached tr.toCand.PreservedRfBar q.2.1 ∧ Replay.Reached tr.toCand.PreservedRfBar q.2.2}

/-- The certificate in trace order of the interleaving `tr`: the witness of each of its pairs
(`TracePair`) is one chain at the generic endpoint rule. -/
def traceCert (tr : Interleaving) : OrderCert PTXVocab (TracePair tr) :=
  ⟨fun _ => [.chain .generic], fun _ => List.cons_ne_nil _ _⟩

/-- **Race freedom from `traceCert`**, for every program, observations, option,
launch and interleaving `tr` whose candidate is the execution `X`, whose events in trace order are
of one thread (`Label.SameThread`) and whose memory operations act in the generic proxy through one
view (`Label.view`; audit 104 F6: aliases, of two views, need an alias proxy fence): the
witnesses of `traceCert tr` are one step each, its check passes on `X` (each pair in program
order, at the generic endpoint rule), the law of its step holds on `X` (`PTX95.holds_chain`) and
its pairs, with their byte and events as ends, cover every conflict of `X`, so `X` has no race
under `PTX95 o` (`OrderCert.raceFree`). -/
theorem traceCert_raceFree {P : Prog} {O : SpaceObs P} (o : PTXOptions) {L : Launch}
    {tr : Interleaving} (X : (ptxSpace P O).Exec L) (hX : X.1 = tr.toCand)
    (hpo : ∀ a b : Fin tr.n, a < b → (tr.lab a).SameThread (tr.lab b))
    (hg : ∀ a : Fin tr.n, (tr.lab a).IsMem → (tr.lab a).actsIn o.fenceProxy = some .generic)
    (hv : ∀ a b : Fin tr.n, (tr.lab a).IsMem → (tr.lab b).IsMem → (tr.lab a).view = (tr.lab b).view) :
    ¬ (PTX95 P O o).Race X := by
  obtain ⟨Y, hY⟩ := X
  subst hX
  refine OrderCert.raceFree (traceCert tr) (PTX95.stepMeaning P O o) _ (fun p => p.1)
    (fun _ s hs => ?_) (fun _ => ⟨_, rfl⟩) (fun p => ?_) (fun a b ℓ hab _ => ?_)
  · rw [List.mem_singleton.1 hs]
    exact PTX95.holds_chain .generic _
  · obtain ⟨⟨ℓ, a, b⟩, hlt, ⟨-, ha, hb, -⟩, hra, hrb⟩ := p
    exact .cons ⟨hra, hrb, .single (.inl ⟨hra, hrb, hlt, hpo a b hlt⟩), ⟨ℓ, ha, hb⟩,
      hv a b ha.1 hb.1, hg a ha.1, hg b hb.1⟩ (.nil _)
  · have hab' : tr.toCand.Conflict a b ℓ := hab.1
    rcases @lt_trichotomy (Fin tr.n) _ a b with h | h | h
    · exact ⟨⟨(ℓ, a, b), h, hab', hab.2.1, hab.2.2⟩, .inl rfl⟩
    · exact absurd h hab'.1
    · exact ⟨⟨(ℓ, b, a), h, ⟨hab'.1.symm, hab'.2.2.1, hab'.2.1, hab'.2.2.2.symm⟩, hab.2.2,
        hab.2.1⟩, .inr rfl⟩

/-- **No race under `PTX95` is no data race, for a valid interleaving with no barrier wait**, for every such interleaving, observations of its program, option and launch: its
events are reached (`Interleaving.reached_of_noWait`), so its races are its data races
(`PTX95.race_iff_of_reached`), the premise `PTX95.tsc` takes. -/
theorem not_dataRace_of_noWait {tr : Interleaving} {O : SpaceObs (prog tr.toCand)} {o : PTXOptions}
    {L : Launch} (hw : tr.Valid) (hn : ∀ i, (tr.lab i).kind ≠ .barWait)
    (h : ¬ (PTX95 (prog tr.toCand) O o).Race
      (⟨tr.toCand, rfl⟩ : (ptxSpace (prog tr.toCand) O).Exec L)) :
    ¬ tr.toCand.DataRace o.fenceProxy o.causality :=
  fun hr => h ((PTX95.race_iff_of_reached (Interleaving.reached_of_noWait tr hw hn)).2 hr)

/-- `seq3` has no barrier wait. -/
theorem seq3_noWait : ∀ i, (seq3.lab i).kind ≠ .barWait := by decide

/-- `fresh` has no barrier wait. -/
theorem fresh_noWait : ∀ i, (fresh.lab i).kind ≠ .barWait := by decide

/-- **`seq3` is consistent by its certificate**: under every option, at every
launch, its candidate has no race under `PTX95` by `traceCert_raceFree` (its events are of the
thread 0 and act in the generic proxy through the view 0), so T-SC (`PTX95.tsc`) makes it consistent; the supplied
`seq3_raceFree` is not used. -/
theorem seq3_cert_consistent (o : PTXOptions) (L : Launch) :
    (PTX95 (prog seq3.toCand) (obs _) o).Consistent
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl seq3_valid <| not_dataRace_of_noWait (O := obs _) (L := L) seq3_valid seq3_noWait
    (traceCert_raceFree o _ rfl (fun _ _ _ => rfl) (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl))
      fun _ _ _ _ => rfl)

/-- **`fresh` is consistent by its certificate**: the same for the write and the
read of `fresh`, of the thread 0 at the bytes 0-3; the supplied `fresh_raceFree` is not used. -/
theorem fresh_cert_consistent (o : PTXOptions) (L : Launch) :
    (PTX95 (prog fresh.toCand) (obs _) o).Consistent
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) :=
  PTX95.tsc _ rfl fresh_valid <| not_dataRace_of_noWait (O := obs _) (L := L) fresh_valid fresh_noWait
    (traceCert_raceFree o _ rfl (fun _ _ _ => rfl) (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl))
      fun _ _ _ _ => rfl)

/-- **`PTX95.tsc_of_reached` at `seq3` and `fresh`**, under every option and at
every launch: their events are reached (`Interleaving.reached_of_noWait`) and `traceCert_raceFree`
gives no race under `PTX95`. -/
example (o : PTXOptions) (L : Launch) :
    (PTX95 (prog seq3.toCand) (obs _) o).Consistent
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) ∧
      (PTX95 (prog fresh.toCand) (obs _) o).Consistent
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) :=
  ⟨PTX95.tsc_of_reached _ rfl seq3_valid (seq3.reached_of_noWait seq3_valid seq3_noWait)
      (traceCert_raceFree o _ rfl (fun _ _ _ => rfl)
        (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl),
    PTX95.tsc_of_reached _ rfl fresh_valid (fresh.reached_of_noWait fresh_valid fresh_noWait)
      (traceCert_raceFree o _ rfl (fun _ _ _ => rfl)
        (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl)⟩

/-- **T-SC from `traceCert`** (`PTX95.tsc_of_cert`), for every program,
observations, option, launch and valid interleaving `tr` with no barrier wait whose candidate is
the execution `X`, whose events in trace order are of one thread and whose memory operations act
in the generic proxy through one view: `traceCert tr`'s premises of `OrderCert.raceFree` hold
(as in `traceCert_raceFree`) and every event is reached (`Interleaving.reached_of_noWait`), so `X`
is consistent. -/
theorem traceCert_consistent {P : Prog} {O : SpaceObs P} (o : PTXOptions) {L : Launch}
    {tr : Interleaving} (X : (ptxSpace P O).Exec L) (hX : X.1 = tr.toCand) (hw : tr.Valid)
    (hn : ∀ i, (tr.lab i).kind ≠ .barWait)
    (hpo : ∀ a b : Fin tr.n, a < b → (tr.lab a).SameThread (tr.lab b))
    (hg : ∀ a : Fin tr.n, (tr.lab a).IsMem → (tr.lab a).actsIn o.fenceProxy = some .generic)
    (hv : ∀ a b : Fin tr.n, (tr.lab a).IsMem → (tr.lab b).IsMem →
      (tr.lab a).view = (tr.lab b).view) :
    (PTX95 P O o).Consistent X := by
  obtain ⟨Y, hY⟩ := X
  subst hX
  refine PTX95.tsc_of_cert (traceCert tr) (PTX95.stepMeaning P O o) _ rfl hw
    (Interleaving.reached_of_noWait tr hw hn) (fun p => p.1)
    (fun _ s hs => ?_) (fun _ => ⟨_, rfl⟩) (fun p => ?_) (fun a b ℓ hab _ => ?_)
  · rw [List.mem_singleton.1 hs]
    exact PTX95.holds_chain .generic _
  · obtain ⟨⟨ℓ, a, b⟩, hlt, ⟨-, ha, hb, -⟩, hra, hrb⟩ := p
    exact .cons ⟨hra, hrb, .single (.inl ⟨hra, hrb, hlt, hpo a b hlt⟩), ⟨ℓ, ha, hb⟩,
      hv a b ha.1 hb.1, hg a ha.1, hg b hb.1⟩ (.nil _)
  · have hab' : tr.toCand.Conflict a b ℓ := hab.1
    rcases @lt_trichotomy (Fin tr.n) _ a b with h | h | h
    · exact ⟨⟨(ℓ, a, b), h, hab', hab.2.1, hab.2.2⟩, .inl rfl⟩
    · exact absurd h hab'.1
    · exact ⟨⟨(ℓ, b, a), h, ⟨hab'.1.symm, hab'.2.2.1, hab'.2.1, hab'.2.2.2.symm⟩, hab.2.2,
        hab.2.1⟩, .inr rfl⟩

/-- `traceCert_consistent` at `seq3` and `fresh`, under every option and at every launch. -/
example (o : PTXOptions) (L : Launch) :
    (PTX95 (prog seq3.toCand) (obs _) o).Consistent
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) ∧
      (PTX95 (prog fresh.toCand) (obs _) o).Consistent
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) :=
  ⟨traceCert_consistent o _ rfl seq3_valid seq3_noWait (fun _ _ _ => rfl)
      (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl,
    traceCert_consistent o _ rfl fresh_valid fresh_noWait (fun _ _ _ => rfl)
      (fun _ hm => Label.actsIn_generic _ _ hm (.inl rfl)) fun _ _ _ _ => rfl⟩

/-- The certificate with no pair (`Pair := Empty`), whose check passes vacuously on every
execution. -/
def noPairCert : OrderCert PTXVocab Empty := ⟨fun p => p.elim, fun p => p.elim⟩

/-- **A certificate of no pair does not cover a racy candidate**: under every
option, `noPairCert`'s check passes on the candidate of `mixed`, but its pairs do not cover the
conflicts of `mixed`, which has a race (`mixed_contract_race`), so `OrderCert.raceFree` does not
apply; round 105's `OrderCert.ord` asked no cover. -/
theorem noPairCert_mixed (o : PTXOptions) (L : Launch) :
    noPairCert.Orders (PTX95.stepMeaning (prog mixed) (obs _) o)
        (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) (fun p => p.elim) ∧
      ¬ (PTX95 (prog mixed) (obs _) o).Covers
        (⟨mixed, rfl⟩ : (ptxSpace (prog mixed) (obs _)).Exec L) (fun p : Empty => p.elim) :=
  ⟨fun p => p.elim, fun h => by
    obtain ⟨a, b, ℓ, hab, -, -, he⟩ := mixed_contract_race o L
    obtain ⟨p, -⟩ := h a b ℓ hab he
    exact p.elim⟩

/-- Three weak writes of the thread 0, of 4 bytes each, at the addresses 0, 1 and 2. -/
@[expose] def stair : Interleaving :=
  ⟨3, fun i => wr .weak 0 i.val 4, fun _ _ => False, fun _ _ => False⟩

/-- `stair` is a valid interleaving: it has no dependency, reads-from or barrier synchronization. -/
theorem stair_valid : stair.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- No event of `stair` is a barrier wait. -/
theorem stair_noWait : ∀ i, (stair.lab i).kind ≠ .barWait := by decide

/-- `PTX95 o` with the order "the second event's address is the first's plus one" at every
location and no exemption: an acyclic order that is not transitive. -/
def nextAddr (P : Prog) (O : SpaceObs P) (o : PTXOptions) : Contract (ptxSpace P O) PTXVocab where
  __ := PTX95 P O o
  ord X _ a b := (X.1.lab b).addr = (X.1.lab a).addr + 1
  exempt _ _ _ := False

/-- Every step stands for `nextAddr`'s order. -/
def nextAddrMeaning (P : Prog) (O : SpaceObs P) (o : PTXOptions) : StepMeaning (nextAddr P O o) where
  rel X _ ℓ a b := (nextAddr P O o).ord X ℓ a b
  sound _ _ _ _ _ _ h := h

/-- A certificate whose one pair has a witness of two chain steps at the generic endpoint rule. -/
def twoStep : OrderCert PTXVocab Unit :=
  ⟨fun _ => [.chain .generic, .chain .generic], fun _ => List.cons_ne_nil _ _⟩

/-- **A two-step witness of a race is rejected**: under `nextAddr`, at every option
and launch, `twoStep`'s check passes on the candidate of `stair` for the writes 0 and 2 at the
byte 2 (0, then 1, then 2), but the two writes conflict there and `nextAddr` orders them neither way,
so the candidate has a race; `twoStep` is not direct (`OrderCert.Direct`), so
`OrderCert.raceFree` does not apply. -/
theorem twoStep_stair (o : PTXOptions) (L : Launch) :
    twoStep.Orders (nextAddrMeaning (prog stair.toCand) (obs _) o)
        (⟨stair.toCand, rfl⟩ : (ptxSpace (prog stair.toCand) (obs _)).Exec L)
        (fun _ => ((2 : ℕ), (0 : Fin 3), (2 : Fin 3))) ∧
      (nextAddr (prog stair.toCand) (obs _) o).Race
        (⟨stair.toCand, rfl⟩ : (ptxSpace (prog stair.toCand) (obs _)).Exec L) ∧
      ¬ twoStep.Direct := by
  have hc : stair.toCand.Conflict (0 : Fin 3) (2 : Fin 3) 2 :=
    ⟨(by decide : (0 : Fin 3) ≠ 2), ⟨.inr (.inl rfl), by decide, by decide⟩,
      ⟨.inr (.inl rfl), by decide, by decide⟩, .inl (.inl rfl)⟩
  refine ⟨fun _ => .cons (b := (1 : Fin 3)) rfl (.cons (b := (2 : Fin 3)) rfl (.nil _)),
    ⟨(0 : Fin 3), (2 : Fin 3), (2 : ℕ), ⟨hc, stair.reached_of_noWait stair_valid stair_noWait _,
      stair.reached_of_noWait stair_valid stair_noWait _⟩,
      fun h => absurd (show (2 : ℕ) = 0 + 1 from h) (by decide),
      fun h => absurd (show (0 : ℕ) = 2 + 1 from h) (by decide), fun h => h⟩, fun h => ?_⟩
  obtain ⟨s, hs⟩ := h ()
  exact absurd (congrArg List.length hs) (by simp [twoStep])

/-- No direct certificate whose check passes covers the race of `stair` under `nextAddr`, at every
option and launch (`OrderCert.raceFree`, since the law of every chain step holds on every
execution, `PTX95.holds_chain`). -/
example (o : PTXOptions) (L : Launch) {Pair : Type} (c : OrderCert PTXVocab Pair)
    (ends : Pair → ℕ × Fin 3 × Fin 3) (hc : ∀ p, ∀ s ∈ c.witness p, ∃ ep, s = .chain ep)
    (hd : c.Direct)
    (ho : c.Orders (nextAddrMeaning (prog stair.toCand) (obs _) o)
      (⟨stair.toCand, rfl⟩ : (ptxSpace (prog stair.toCand) (obs _)).Exec L) ends) :
    ¬ (nextAddr (prog stair.toCand) (obs _) o).Covers
      (⟨stair.toCand, rfl⟩ : (ptxSpace (prog stair.toCand) (obs _)).Exec L) ends := fun h =>
  OrderCert.raceFree c _ _ ends (fun p s hs => by
      obtain ⟨ep, rfl⟩ := hc p s hs
      exact PTX95.holds_chain (P := prog stair.toCand) (O := obs _) (o := o) ep _) hd ho h
    (twoStep_stair o L).2.1

/-- info: lint_strata: 14 declarations, no violation -/
#guard_msgs in
#lint_strata Cand.ppBase_iff PTX95.provides_chain PTX95.d1Laws_iff PTX95.d1Laws
  PTX95.not_d1Laws D1Laws.mono D1Laws.not_of_not_holds rmw2_d1Laws noSameCta_d1Laws
  OrderCert.laws PTX95.d1Laws_ofTraces OrderCert.ord OrderCert.raceFree PTX95.holds_chain

/-! ## The shared meaning of `ordAcyclic` (audit GPU-03) -/

/-- `Provides.ordAcyclic_sound` at `PTX95` (`PTX95.lawSound`) on the program of `rmw2`, at every
option: causality order of its consistent candidate is acyclic at every location. -/
example (o : PTXOptions) (L : Launch) : (PTX95 (prog rmw2.toCand) (obs _) o).OrdAcyclic
    (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L) :=
  Provides.ordAcyclic_sound (h := (rmw2_d1Laws o L).2.ac) _ (rmw2_d1Laws o L).1

/-- The same on the program of `fresh`, and so `Contract.OrdAcyclic.asymm`: no two events of its
candidate are ordered both ways. -/
example (o : PTXOptions) (L : Launch) {ℓ a b}
    (hab : (PTX95 (prog fresh.toCand) (obs _) o).ord
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) ℓ a b) :
    ¬ (PTX95 (prog fresh.toCand) (obs _) o).ord
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) ℓ b a :=
  (Provides.ordAcyclic_sound (h := (fresh_d1Laws o L).2.ac) _ (fresh_d1Laws o L).1).asymm hab

/-- `D1Laws.ordAcyclic` at `PTX95` on the program of `rmw2`: D1's laws alone give
the acyclic order, at every option. -/
example (o : PTXOptions) (L : Launch) : (PTX95 (prog rmw2.toCand) (obs _) o).OrdAcyclic
    (⟨rmw2.toCand, rfl⟩ : (ptxSpace (prog rmw2.toCand) (obs _)).Exec L) :=
  have := (rmw2_d1Laws o L).2
  D1Laws.ordAcyclic (E := Set.univ) _ (rmw2_d1Laws o L).1

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata Provides.ordAcyclic_sound Contract.OrdAcyclic.asymm LawSound.raw PTX95.lawSound
  rmw2_d1Laws D1Laws.ordAcyclic

/-! ## Scope ids across GPUs (audit GPU-06) -/

/-- A relaxed CTA-scope write of the thread `i` on the GPU `i`, in the CTA 0 and the cluster 0 of
its GPU, naming no proxy, to the bytes 0-3 of device memory. -/
@[expose] def gpuWr (i : ℕ) : Label :=
  { kind := .write, sem := .relaxed, scope := .cta, thread := i, cta := 0, cluster := 0, gpu := i,
    proxy := none, addr := 0, size := 4, bar := 0, phase := 0, mem := .device }

/-- GPU-06: the CTA 0 of the GPU 0 is not the CTA 0 of the GPU 1, at CTA scope. -/
example : ¬ (gpuWr 0).Includes (gpuWr 1) :=
  fun h => absurd (show (gpuWr 0).SameCta (gpuWr 1) from h).1.1 (by decide)

/-- GPU-06: nor is the cluster 0 of the GPU 0 the cluster 0 of the GPU 1, at cluster scope. -/
example : ¬ ({ gpuWr 0 with scope := .cluster } : Label).Includes (gpuWr 1) :=
  fun h => absurd (show (gpuWr 0).SameCluster (gpuWr 1) from h).1 (by decide)

/-- A CTA-scope label includes another thread of its CTA on its GPU. -/
example : (gpuWr 0).Includes { gpuWr 0 with thread := 2 } := ⟨⟨rfl, rfl⟩, rfl⟩

/-- A barrier arrive and wait of the CTA 0 on two GPUs do not synchronize (`Cand.BarSW`). -/
example : ¬ (cand2 (fun i => { gpuWr i.val with kind := if i = 0 then .barArrive else .barWait })
    fun _ _ => False).BarSW (0 : Fin 2) (1 : Fin 2) :=
  fun h => absurd h.2.2.2.2.1.1 (by decide)

/-- The writes `gpuWr 0` and `gpuWr 1`, unordered. -/
@[expose] def twoGpus : Cand := cand2 (fun i => gpuWr i.val) fun _ _ => False

/-- `twoGpus` has no base causality order under any fence proxy reading: it has no program order,
Fence-SC order, barrier or release. -/
theorem twoGpus_base (fp : FenceProxy) {a b : Fin 2} : ¬ twoGpus.Base fp a b := by
  have hs : ∀ x y : Fin 2, ¬ (twoGpus.po x y ∨ twoGpus.SW fp x y) := by
    rintro x y (h | ⟨⟨h, -⟩, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
    · exact h
    · cases h
    · cases h
    · rcases h with h | h | h <;> cases h
  intro h
  induction h with
  | single h => exact hs _ _ h
  | tail _ h _ => exact hs _ _ h

/-- GPU-06's regression: `twoGpus` has a data race under every fence proxy reading and causality
shape. Its writes conflict at the byte 0, are related by no causality order, and are not morally
strong, since neither's CTA scope includes the other's thread: the CTA 0 of the GPU 0 is not the
CTA 0 of the GPU 1. -/
theorem twoGpus_race (fp : FenceProxy) (cs : CausalityShape) : twoGpus.DataRace fp cs := by
  have hc : ∀ a b : Fin 2, ¬ twoGpus.Cause fp cs a b := by
    rintro a b (h | ⟨_, -, h⟩) <;> exact twoGpus_base fp h.1
  refine ⟨(0 : Fin 2), (1 : Fin 2), 0, ⟨(by decide : (0 : Fin 2) ≠ 1),
    ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩,
    .inl (.inl rfl)⟩, hc _ _, hc _ _, ?_⟩
  rintro ⟨h | ⟨-, -, h, -⟩, -⟩
  · exact absurd h (by decide)
  · exact absurd (show (gpuWr 0).SameCta (gpuWr 1) from h).1.1 (by decide)

/-- Every event of `twoGpus` is reached. -/
theorem twoGpus_reached (e : Fin 2) : Replay.Reached twoGpus.PreservedRfBar e :=
  cand2_reached (fun _ _ h => False.elim h) (fun _ => (by decide : Kind.write ≠ .barWait)) e

/-- So `PTX95` finds a race on `twoGpus`, as an execution of its program, at every option (its
events are reached, `PTX95.race_iff_of_reached`). -/
theorem twoGpus_contract_race (o : PTXOptions) (L : Launch) :
    (PTX95 (prog twoGpus) (obs _) o).Race
      (⟨twoGpus, rfl⟩ : (ptxSpace (prog twoGpus) (obs _)).Exec L) :=
  (PTX95.race_iff_of_reached twoGpus_reached).2 (twoGpus_race _ _)

/-- `PTX95.race_iff_of_reached` on `twoGpus`, whose events are reached. -/
example (o : PTXOptions) (L : Launch) : twoGpus.DataRace o.fenceProxy o.causality :=
  (PTX95.race_iff_of_reached twoGpus_reached).1 (twoGpus_contract_race o L)

/-- The same writes on the GPU 0, unordered. -/
@[expose] def oneGpu : Cand := cand2 (fun i => { gpuWr i.val with gpu := 0 }) fun _ _ => False

/-- The writes of `oneGpu` are morally strong under every fence proxy reading, so they are in no
data race (`Cand.Racy`): the CTA 0 of one GPU still includes its own threads. -/
theorem oneGpu_not_racy (fp : FenceProxy) (cs : CausalityShape) :
    ¬ oneGpu.Racy fp cs (0 : Fin 2) (1 : Fin 2) := by
  refine fun h => h.2.2 ⟨Or.inr ⟨?_, ?_, ⟨⟨rfl, rfl⟩, rfl⟩, ⟨⟨rfl, rfl⟩, rfl⟩⟩, ?_, rfl,
    fun _ _ => ⟨rfl, rfl⟩⟩
  · show Sem.relaxed ≠ Sem.weak; decide
  · show Sem.relaxed ≠ Sem.weak; decide
  · cases fp <;> simp [oneGpu, cand2, gpuWr, Label.actsIn]

/-! ## Thread numbers across GPUs -/

/-- The writes of `twoGpus` with the thread number 0 on both, still on the GPUs 0 and 1. -/
@[expose] def twoGpus0 : Cand := cand2 (fun i => { gpuWr i.val with thread := 0 }) fun _ _ => False

/-- Audit 103 F5: one thread number on two GPUs is two threads (`Label.SameThread`). -/
example : ¬ (twoGpus0.lab (0 : Fin 2)).SameThread (twoGpus0.lab (1 : Fin 2)) := by decide

/-- Audit 103 F5's regression: `twoGpus0` has a data race under every fence proxy reading and
causality shape, as `twoGpus` does. Round 103's moral strength took the bare thread number 0 of
both writes for one thread, so the pair was in no data race. -/
theorem twoGpus0_race (fp : FenceProxy) (cs : CausalityShape) : twoGpus0.DataRace fp cs := by
  have hs : ∀ x y : Fin 2, ¬ (twoGpus0.po x y ∨ twoGpus0.SW fp x y) := by
    rintro x y (h | ⟨⟨h, -⟩, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
    · exact h
    · cases h
    · cases h
    · rcases h with h | h | h <;> cases h
  have hb : ∀ a b : Fin 2, ¬ twoGpus0.Base fp a b := by
    intro a b h
    induction h with
    | single h => exact hs _ _ h
    | tail _ h _ => exact hs _ _ h
  have hc : ∀ a b : Fin 2, ¬ twoGpus0.Cause fp cs a b := by
    rintro a b (h | ⟨_, -, h⟩) <;> exact hb _ _ h.1
  refine ⟨(0 : Fin 2), (1 : Fin 2), 0, ⟨(by decide : (0 : Fin 2) ≠ 1),
    ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩,
    .inl (.inl rfl)⟩, hc _ _, hc _ _, ?_⟩
  rintro ⟨h | ⟨-, -, h, -⟩, -⟩
  · exact absurd h (by decide)
  · exact absurd (show (gpuWr 0).SameCta (gpuWr 1) from h).1.1 (by decide)

/-- Audit 103 F5: in the candidate of an interleaving, events of the thread number 0 on two GPUs
are not in program order, which is trace order within one `Label.SameThread`. -/
example : ¬ ({ n := 2, lab := twoGpus0.lab, dep := fun _ _ => False, sdep := fun _ _ => False } :
    Interleaving).toCand.po (0 : Fin 2) (1 : Fin 2) :=
  fun h => absurd h.2 (by decide)

/-! ## Thread identity in program order and progress -/

/-- `twoGpus0` with a program-order edge from the GPU 0's write to the GPU 1's (audit 104 F3's
`crossPo`). -/
@[expose] def crossPo : Cand := cand2 twoGpus0.lab fun a b => a = 0 ∧ b = 1

/-- **Audit 104 F3's regression: `crossPo` is not well formed** (`Cand.WellFormed`): its program
order crosses GPUs. Before, `WellFormed` asked nothing of program order. -/
theorem crossPo_not_wf : ¬ crossPo.WellFormed := fun h =>
  absurd (h.2.2.2.2.1 (0 : Fin 2) (1 : Fin 2) ⟨rfl, rfl⟩) (by decide)

/-- `crossPo` satisfies no option's clauses (`Cand.Allowed`), so no program has it as a consistent
candidate. -/
theorem crossPo_not_allowed (o : PTXOptions) : ¬ crossPo.Allowed o := fun h => crossPo_not_wf h.1

/-- The cross-GPU edge orders the two writes in causality order, so `crossPo` has them in no data
race; since `crossPo` is ill formed (`crossPo_not_allowed`), the race of the two writes stays that
of `twoGpus0` (`twoGpus0_race`). -/
theorem crossPo_not_racy (fp : FenceProxy) (cs : CausalityShape) :
    ¬ crossPo.Racy fp cs (0 : Fin 2) (1 : Fin 2) := by
  refine fun h => h.1 (Or.inl ⟨.single (Or.inl ⟨rfl, rfl⟩), ⟨0, ?_, ?_⟩, Or.inl ?_⟩)
  · exact ⟨Or.inr (Or.inl rfl), by decide, by decide⟩
  · exact ⟨Or.inr (Or.inl rfl), by decide, by decide⟩
  · cases fp <;> exact ⟨rfl, .inl ⟨rfl, rfl⟩⟩

/-- `ordered`, whose program order relates two writes of one thread, keeps program order's thread
boundary (the fifth conjunct of `Cand.WellFormed`). -/
example : ∀ a b, ordered.po a b → (ordered.lab a).SameThread (ordered.lab b) := fun _ _ _ => rfl

/-- The exit of thread 0 in the CTA `c`. -/
@[expose] def exitLab (c : ℕ) : Label :=
  { kind := .exit, sem := .weak, scope := .cta, thread := 0, cta := c, cluster := 0, gpu := 0,
    proxy := none, addr := 0, size := 0, bar := 0, phase := 0, mem := .device }

/-- Audit 104 F3's interleaving: the exits of thread 0 in the CTAs 0 and 1. -/
@[expose] def exits : Interleaving :=
  { n := 2, lab := fun i => exitLab i.val, dep := fun _ _ => False, sdep := fun _ _ => False }

/-- `exits` is valid (`Interleaving.Valid`): it has no dependency and no barrier event. -/
theorem exits_valid : exits.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => by cases h.1⟩

/-- The two exits are not in program order: they are of two threads. -/
theorem exits_no_po (a b : Fin 2) (h : exits.toCand.po a b) : a = b := by
  obtain ⟨-, h⟩ := h
  fin_cases a <;> fin_cases b <;> first | rfl | exact absurd h (by decide)

/-- **Audit 104 F3's regression: both threads 0 are done in `ptxSpace`** at every launch: the
qualified thread 0 of the CTA `c`, for `c` 0 and 1, has one event, its exit (the
agents are qualified threads), and both events are reached (`Interleaving.reached` at
`exits_valid`, with no wait to hold). Before audit 104 F3, `done` asked one exit to follow in program order every event of the
thread number, and the exits of the two CTAs are not in program order (`exits_no_po`). -/
theorem exits_done (L : Launch) (c : Fin 2) :
    (ptxSpace (prog exits.toCand) (obs _)).done
      (⟨exits.toCand, rfl⟩ : (ptxSpace (prog exits.toCand) (obs _)).Exec L) (0, 0, c.val, 0) :=
  ⟨c, exits.reached exits_valid (fun _ _ h => by cases h.1) c, rfl, rfl,
    fun _ _ he => .inl (Fin.ext (congrArg (fun a => a.2.2.1) he))⟩

/-- An exit of thread 0 in the CTA 0 and a write of thread 0 in the CTA 1. -/
@[expose] def exitWrite : Interleaving :=
  { n := 2, lab := fun i => if i = 0 then exitLab 0 else { exitLab 1 with kind := .write },
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- The thread 0 of the CTA 1 is not done in `exitWrite`'s candidate: its one event is a write,
and the CTA 0's exit is of another qualified thread. -/
theorem exitWrite_not_done (L : Launch) :
    ¬ (ptxSpace (prog exitWrite.toCand) (obs _)).done
      (⟨exitWrite.toCand, rfl⟩ : (ptxSpace (prog exitWrite.toCand) (obs _)).Exec L) (0, 0, 1, 0) := by
  have h0 : (exitWrite.lab (0 : Fin 2)).tid ≠ (0, 0, 1, 0) := by decide
  have h1 : (exitWrite.lab (1 : Fin 2)).kind ≠ .exit := by decide
  rintro ⟨⟨_ | _ | n, hn⟩, -, hx, hk, -⟩
  · exact h0 hx
  · exact h1 hk
  · exact absurd (show n + 2 < 2 from hn) (by omega)

/-! ## Progress agents are qualified threads with a last exit -/

/-- Exits of the thread 0 of the CTA 0, indexed by `ℕ`, in program order `<`, with no other
relation. -/
@[expose] def allExits : Cand where
  E := ℕ
  lab _ := exitLab 0
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `allExits` satisfies the clauses of every option (`allowed_of_quiet`): it has no write, no
`fence.sc`, no memory operation and one thread. -/
theorem allExits_allowed (o : PTXOptions) : allExits.Allowed o :=
  allowed_of_quiet allExits (fun _ => by show ¬ (exitLab 0).IsWrite; unfold Label.IsWrite; decide)
    (fun _ => by show ¬ (exitLab 0).IsFenceSC; unfold Label.IsFenceSC; decide)
    (fun _ _ _ h => h) (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (fun _ _ h => absurd h (by
      show ¬ (exitLab 0).IsMem; unfold Label.IsMem Label.IsRead Label.IsWrite; decide))
    (fun _ _ _ => rfl)
    ⟨fun a h => @lt_irrefl ℕ _ a h, fun _ _ _ h h' => @lt_trans ℕ _ _ _ _ h h',
      fun b => Set.finite_lt_nat (b : ℕ), fun a b _ => (@lt_trichotomy ℕ _ a b).elim
        (fun h => .inr (.inl h)) fun h => h.elim .inl fun h => .inr (.inr h)⟩ o

/-- Every event of `allExits` is reached (`PTX.Cand.reached_of_order`
along the numbers of the events, which program order increases; it has no reads-from, barrier
event or dependency). -/
theorem allExits_reached (e : allExits.E) : Replay.Reached allExits.PreservedRfBar e :=
  allExits.reached_of_order (fun n => (n : ℕ)) (fun _ _ h => h) (fun _ _ _ h => h.elim)
    (fun _ _ h => by cases h.wait) (fun _ _ h => h.elim False.elim False.elim)
    (fun n => Set.finite_Iic n) e

/-- **Audit 105 H3's regression: infinitely many exits with no last one are not done**, at every
launch: the thread 0 of the CTA 0 of `allExits`, which satisfies every option's clauses
(`allExits_allowed`), is infinite in `ptxSpace` and not done, since no exit follows the exit after
it; every event is reached (`allExits_reached`). Before, each exit was the exit that
its own event asked, so the thread was both done and infinite. -/
theorem allExits_not_done (L : Launch) :
    (ptxSpace (prog allExits) (obs _)).infinite
        (⟨allExits, rfl⟩ : (ptxSpace (prog allExits) (obs _)).Exec L) (0, 0, 0, 0) ∧
      ¬ (ptxSpace (prog allExits) (obs _)).done
        (⟨allExits, rfl⟩ : (ptxSpace (prog allExits) (obs _)).Exec L) (0, 0, 0, 0) := by
  refine ⟨(ptxSpace_infinite_iff_of_reached
    (X := (⟨allExits, rfl⟩ : (ptxSpace (prog allExits) (obs _)).Exec L)) allExits_reached _).2
    (Infinite.of_injective
      (fun n : ℕ => (⟨n, rfl⟩ : {e : ℕ // (allExits.lab e).tid = (0, 0, 0, 0)}))
      fun _ _ h => congrArg Subtype.val h), ?_⟩
  rintro ⟨x, -, -, -, h⟩
  change ℕ at x
  rcases h (x + 1 : ℕ) (allExits_reached _) rfl with h | h
  · exact absurd (show x + 1 = x from h) (by omega)
  · exact absurd (show x + 1 < x from h) (by omega)

/-- A weak fence of the thread 0 of the CTA `c`. -/
@[expose] def fenceLab (c : ℕ) : Label := { exitLab c with kind := .fence }

/-- Fences of the thread 0 of the CTA 0, indexed by `ℕ`, in program order, and one fence of the
thread 0 of the CTA 1, with no other relation. -/
@[expose] def starve : Cand where
  E := ℕ ⊕ Unit
  lab e := match e with
    | .inl _ => fenceLab 0
    | .inr _ => fenceLab 1
  po a b := match a, b with
    | .inl m, .inl n => m < n
    | _, _ => False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- Every label of `starve` is a fence of the thread 0 of the CTA 0 or 1. -/
theorem starve_lab (e : starve.E) : starve.lab e = fenceLab 0 ∨ starve.lab e = fenceLab 1 := by
  rcases e with _ | _
  exacts [.inl rfl, .inr rfl]

/-- `starve`'s program order is a strict order with finitely many predecessors of each event
that compares any two events of one thread (`Cand.PoOrder`): the order of the numbers on the
fences of the CTA 0, and nothing else. -/
theorem starve_poOrder : starve.PoOrder := by
  refine ⟨fun a h => ?_, fun a b c h h' => ?_, fun b => ?_, fun a b hs => ?_⟩
  · rcases a with a | _
    · exact lt_irrefl a h
    · exact h
  · rcases a with a | _ <;> rcases b with b | _ <;> rcases c with c | _
    all_goals first | exact h.elim | exact h'.elim | exact lt_trans (α := ℕ) h h'
  · rcases b with b | _
    · refine ((Set.finite_lt_nat b).image Sum.inl).subset fun a ha => ?_
      rcases a with a | _
      · exact ⟨a, ha, rfl⟩
      · exact (ha : False).elim
    · exact Set.finite_empty.subset fun a ha => by rcases a with _ | _ <;> exact (ha : False).elim
  · rcases a with m | ⟨⟩ <;> rcases b with n | ⟨⟩
    · rcases lt_trichotomy m n with h | h | h
      exacts [.inr (.inl h), .inl (congrArg Sum.inl h), .inr (.inr h)]
    · exact absurd hs (by show ¬ (fenceLab 0).SameThread (fenceLab 1); decide)
    · exact absurd hs (by show ¬ (fenceLab 1).SameThread (fenceLab 0); decide)
    · exact .inl rfl

/-- The time of an event of `starve`: the fence `n` of the CTA 0 at `n`, the fence of the CTA 1
at 0. -/
def starveTime : starve.E → ℕ
  | .inl n => n
  | .inr _ => 0

/-- Every event of `starve` is reached (`PTX.Cand.reached_of_order` along `starveTime`, which program order increases; it has no
reads-from, barrier event or dependency). -/
theorem starve_reached (e : starve.E) : Replay.Reached starve.PreservedRfBar e := by
  refine starve.reached_of_order starveTime (fun e₁ e₂ h => ?_) (fun _ _ _ h => (h : False).elim)
    (fun _ a h => absurd h.wait ?_) (fun _ _ h => h.elim False.elim False.elim) (fun n => ?_) e
  · rcases e₁ with m | _ <;> rcases e₂ with k | _
    · exact h
    all_goals exact (h : False).elim
  · rcases starve_lab a with h' | h' <;> rw [h'] <;> decide
  · refine (((Set.finite_Iic n).image Sum.inl).union (Set.finite_singleton (Sum.inr ()))).subset ?_
    rintro (m | ⟨⟩) hm
    · exact Set.mem_union_left _ (Set.mem_image_of_mem Sum.inl (show m ≤ n from hm))
    · exact Set.mem_union_right _ (Set.mem_singleton _)

/-- `starve` satisfies the clauses of every option (`allowed_of_quiet`). -/
theorem starve_allowed (o : PTXOptions) : starve.Allowed o :=
  allowed_of_quiet starve
    (fun e => by rcases starve_lab e with h | h <;> rw [h] <;> (unfold Label.IsWrite; decide))
    (fun e => by rcases starve_lab e with h | h <;> rw [h] <;> (unfold Label.IsFenceSC; decide))
    (fun _ _ _ h => h) (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h) (fun _ _ h => h)
    (fun a _ ha => absurd ha (by
      rcases starve_lab a with h | h <;> rw [h] <;>
        (unfold Label.IsMem Label.IsRead Label.IsWrite; decide)))
    (fun a b h => by
      rcases a with _ | _ <;> rcases b with _ | _
      · rfl
      all_goals exact h.elim)
    starve_poOrder o

/-- The progress model, on every space, that guarantees every started agent that is not done, with
no kick and no memory fairness. -/
def startedPM (S : ExecSpace) : ProgressModel S where
  guaranteed _ started incomplete a := a ∈ started ∧ a ∈ incomplete
  kick _ _ := False
  minimal := false
  memFair _ _ := False
  env := ⟨True, fun _ => True⟩
  admission := .kick

/-- **Audit 105 H4's regression: a starved thread of a second CTA is seen**, at every launch:
under `startedPM`, `starve` (which satisfies every option's clauses, `starve_allowed`) is not
thread-fair in `ptxSpace`, since the thread 0 of the CTA 1 has started and is neither infinite,
done nor blocked, while the thread 0 of the CTA 0 is infinite; every event is reached
(`starve_reached`). Before, both were the agent `0`, which the CTA 0's thread made
infinite, and `ThreadFair` held. -/
theorem starve_not_threadFair (L : Launch) :
    (ptxSpace (prog starve) (obs _)).infinite
        (⟨starve, rfl⟩ : (ptxSpace (prog starve) (obs _)).Exec L) (0, 0, 0, 0) ∧
      ¬ (startedPM (ptxSpace (prog starve) (obs _))).ThreadFair
        (⟨starve, rfl⟩ : (ptxSpace (prog starve) (obs _)).Exec L) := by
  have h1 : ∀ e : starve.E, (starve.lab e).tid = (0, 0, 1, 0) → e = .inr () := fun e h => by
    rcases e with n | ⟨⟩
    · exact absurd h (by show ¬ (fenceLab 0).tid = (0, 0, 1, 0); decide)
    · rfl
  have hk : (starve.lab (.inr ())).kind ≠ .exit := by decide
  refine ⟨Infinite.of_injective (fun n : ℕ => (⟨.inl n, starve_reached _, rfl⟩ :
      {e : starve.E // Replay.Reached starve.PreservedRfBar e ∧ (starve.lab e).tid = (0, 0, 0, 0)}))
    fun _ _ h => Sum.inl_injective (congrArg Subtype.val h), fun hf => ?_⟩
  have hnd : ¬ (ptxSpace (prog starve) (obs _)).done
      (⟨starve, rfl⟩ : (ptxSpace (prog starve) (obs _)).Exec L) (0, 0, 1, 0) := by
    rintro ⟨x, -, hx, hxk, -⟩
    obtain rfl := h1 x hx
    exact hk hxk
  rcases hf (0, 0, 1, 0) ⟨⟨.inr (), starve_reached _, rfl⟩, hnd⟩ with hi | hd | hb
  · have : Infinite {e : starve.E // Replay.Reached starve.PreservedRfBar e ∧ (starve.lab e).tid = (0, 0, 1, 0)} := hi
    have : Subsingleton {e : starve.E // Replay.Reached starve.PreservedRfBar e ∧ (starve.lab e).tid = (0, 0, 1, 0)} :=
      ⟨fun a b => Subtype.ext ((h1 _ a.2.2).trans (h1 _ b.2.2).symm)⟩
    exact not_finite {e : starve.E // Replay.Reached starve.PreservedRfBar e ∧ (starve.lab e).tid = (0, 0, 1, 0)}
  · exact hnd hd
  · exact (hb : False)

/-- Two weak fences of the thread 0 of the CTA 0, with no relation: neither
precedes the other in program order. -/
@[expose] def unorderedFences : Cand := cand2 (fun _ => fenceLab 0) fun _ _ => False

/-- **Audit 107 M1's regression: `unorderedFences` is not well formed** (`Cand.WellFormed`): its
two events are of one thread, and program order compares neither with the other (`Cand.PoOrder`,
its fourth conjunct). Before, `PoOrder` asked no comparison, and `allowed_of_quiet` gave
`unorderedFences.Allowed o` at every option. -/
theorem unorderedFences_not_wf : ¬ unorderedFences.WellFormed := fun h => by
  rcases h.poOrder.2.2.2 (0 : Fin 2) (1 : Fin 2) rfl with h | h | h
  · exact absurd h (by decide : (0 : Fin 2) ≠ 1)
  · exact h
  · exact h

/-- `unorderedFences` satisfies no option's clauses (`Cand.Allowed`), so no program has it as a
consistent candidate. -/
theorem unorderedFences_not_allowed (o : PTXOptions) : ¬ unorderedFences.Allowed o :=
  fun h => unorderedFences_not_wf h.1

/-- info: 'GPUCore.PTX95.provides_ordAcyclic' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms PTX95.provides_ordAcyclic

/-- info: 'GPUCore.PTX95.not_provides_ordAcyclic' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms PTX95.not_provides_ordAcyclic

end GPUCore.Tests.PTX95
