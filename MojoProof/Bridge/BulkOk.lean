import MojoProof.Bridge.BulkPhase

/-!
# Every candidate of a logged run is kept

B8400 step 3 (docs/TRUST.md, T44): on every logged run from `AGrid.init` with the empty log, at
contexts that number the threads in their blocks, each candidate event of the logged state
(`Bridge.cands`) is `Bridge.Ok` after those before it, so `Bridge.build` keeps them all and the
async interleaving of the state (`Bridge.ofBulk`) is `ofEvs` of its candidates.

* `Sem.AGrid.Gap`, `Sem.AGrid.LBStep.gap`, `Sem.AGrid.init_gap`: each logged item after a logged
  landing at trace position `q` is at position `q + 2` or later (past the landing's read and
  write).
* `Sem.AGrid.init_cta`: each logged issue's copy is on an object of its thread's CTA (`InvW.icta`,
  `InvJ.who`). `Sem.AGrid.init_land_wait`: a logged wait on a landing's object, of its thread's
  CTA, that saw the landing's phase or a later one completed, is at position `q + 2` or later
  (`init_wait_after`, `init_gap`): no such wait comes before the landing's complete-tx in the
  candidates.
* `Bridge.ok_of_pw`: for every list of events meeting `rel` on each ordered pair, `AccAsync` at
  each access of a job and with an issue of each job of an access or complete-tx in it, each event
  is `Ok` after those before it.
* `Bridge.cands_pairwise`: a relation holds on each ordered pair of the candidates when it holds
  between the items' events (`insOf`) and the tagged events' (`ownOf`) in the orders `cands` puts
  them in.
* `Bridge.init_pw`, `Bridge.init_ok`: **for every launch, contexts that number the threads in
  their blocks, choice of the elected lane, grid, objects, state of every logged run from
  `AGrid.init` with the empty log and block size**, the candidates meet `rel` on each ordered pair
  and each is `Ok` after those before it, so `build` of them is them (`Bridge.build_eq_of_ok`) and
  `ofBulk` is `ofEvs` of them.
* `Bridge.kernel_agrid_bulk` (moved from MojoProof/Bridge/AsyncBulk.lean and strengthened): a
  kernel with `Sem.Kernel.ABulkRaceFree` has only allowed async interleavings at every reachable
  state, and each is `ofEvs` of the logged state's candidates.
* `Sem.Kernel.abulkOrd_of_cands`: `Sem.Kernel.ABulkOrd` holds when the race check holds on `ofEvs`
  of the candidates of every logged state, with no `build`.
-/

namespace MojoProof.Sem

open Relation

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- Each item of the log `ms` after a landing at trace position `q` is at position `q + 2` or
later. -/
def Gap (ms : List AItem) : Prop :=
  ms.Pairwise fun a b => ∀ q j bb ph, a = .land q j bb ph → q + 2 ≤ b.pos

/-- An item at the trace length of a state meeting `Inv` or later is at least two past each
landing logged there. -/
theorem gap_past {y : AGrid} {ms : List AItem} (hx : Inv (y, ms)) {a : AItem} (ha : a ∈ ms)
    {it : AItem} (hit : y.og.g.mem.trace.length ≤ it.pos) :
    ∀ q j bb ph, a = .land q j bb ph → q + 2 ≤ it.pos := by
  rintro q j bb ph rfl
  obtain ⟨w, -, hw⟩ := hx.land q j bb ph ha
  obtain ⟨hlt, -⟩ := List.getElem?_eq_some_iff.1 hw
  simp only [List.length_reverse] at hlt
  omega

/-- **Every logged step from a state meeting `Inv` and `Gap` keeps `Gap`**, for every launch,
contexts, choice of the elected lane and logged states: the items a step logs are at the trace
length before the step or later (`issueItems_issue`, `waitItems_wait`, `Step.trace`), past the
read and the write of each logged landing (`Inv.land`). -/
theorem LBStep.gap {x x' : AGrid × List AItem} (h : LBStep L c pick x x') (hx : Inv x)
    (hg : Gap x.2) : Gap x'.2 := by
  cases h with
  | @keep y z ms hs hn =>
    obtain ⟨E, hE⟩ := hs.trace
    simp only [Gap] at hg ⊢
    rw [List.append_assoc]
    refine List.pairwise_append.2 ⟨hg,
      List.pairwise_of_forall_mem_list fun a ha _ _ q j bb ph e => ?_,
      fun a ha b hb => gap_past hx ha ?_⟩
    · subst e
      rcases List.mem_append.1 ha with ha | ha
      · obtain ⟨_, _, _, _, he⟩ := issueItems_issue ha; cases he
      · obtain ⟨_, _, _, he⟩ := waitItems_wait ha; cases he
    · rcases List.mem_append.1 hb with hb | hb
      · obtain ⟨_, _, _, _, rfl⟩ := issueItems_issue hb; exact Nat.le_refl _
      · obtain ⟨_, _, _, rfl⟩ := waitItems_wait hb
        simp only [AItem.pos, hE, List.length_append]; omega
  | @bulk y z ms n i b hb hl =>
    simp only [Gap] at hg ⊢
    refine List.pairwise_append.2 ⟨hg, List.pairwise_singleton _ _, fun a ha it hit =>
      gap_past hx ha ?_⟩
    rw [List.mem_singleton] at hit; subst hit; exact Nat.le_refl _

/-- **Every state of every logged run from `AGrid.init` with the empty log meets `Gap`**, for
every launch, contexts, choice of the elected lane, grid and objects (`LBStep.gap`,
`init_inv`). -/
theorem init_gap {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') : Gap x'.2 := by
  induction h with
  | refl => exact List.Pairwise.nil
  | tail hab hs ih => exact hs.gap (init_inv hab) ih

/-- **On every logged run each logged issue's copy is on an object of its thread's CTA**, for
every launch, contexts that number the threads in their blocks, choice of the elected lane, grid,
objects and state of every logged run from `AGrid.init` with the empty log (`InvW.icta`,
`InvJ.who`). -/
theorem init_cta (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {x : OGrid}
    {x' : AGrid × List AItem} (h : ReflTransGen (LBStep L c pick) (init x, []) x')
    {p j m : Nat} {w : Who} {b : BulkJob} (hi : AItem.issue p j m w b ∈ x'.2) : b.cta = w.cta := by
  rw [(init_invW hc h).icta p j m w b hi, (init_invJ h).who p j m w b hi, hc m]

/-- **On every logged run a logged wait on a logged landing's object, of its thread's CTA, that
saw the landing's phase or a later one completed is two or more positions past the landing**, for
every launch, contexts that number the threads in their blocks, choice of the elected lane, grid,
objects and state of every logged run from `AGrid.init` with the empty log: the wait is logged
after the landing (`init_wait_after`), so past its read and its write (`init_gap`). -/
theorem init_land_wait (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {x : OGrid}
    {x' : AGrid × List AItem} (h : ReflTransGen (LBStep L c pick) (init x, []) x')
    {pw q j ph ph' mb : Nat} {w : Who} {b : BulkJob} (hw : AItem.wait pw w mb ph ∈ x'.2)
    (hl : AItem.land q j b ph' ∈ x'.2) (hcta : b.cta = w.cta) (hmb : b.mbar = mb)
    (hle : ph' ≤ ph) : q + 2 ≤ pw := by
  obtain ⟨i, hi⟩ := List.mem_iff_getElem?.1 hw
  obtain ⟨k, hk⟩ := List.mem_iff_getElem?.1 hl
  have hki := init_wait_after hc h hi hk hcta hmb hle
  obtain ⟨hi', hi''⟩ := List.getElem?_eq_some_iff.1 hi
  obtain ⟨hk', hk''⟩ := List.getElem?_eq_some_iff.1 hk
  have := List.pairwise_iff_getElem.1 (init_gap h) k i hk' hi' hki q j b ph' hk''
  rwa [hi''] at this

end AGrid

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore Relation
open PTX (AEv Label)
open Sem.AGrid (AItem)

/-! ## `Ok` from the pairs -/

/-- `rel` from its five clauses, stated as propositions. -/
theorem rel_of {a b : AEv}
    (h1 : ∀ j mb, a.tx? = some (j, mb) → b.acc? ≠ some j)
    (h2 : ∀ j mb j' mb', a.issued? = some (j, mb) → b.tx? = some (j', mb') → j' = j → mb' = mb)
    (h3 : ∀ j mb, b.issued? = some (j, mb) → a.job? ≠ some j)
    (h4 : ∀ j mb, a.issued? = some (j, mb) → b.job? = some j → b.label.tid = a.label.tid)
    (h5 : ¬ Sync b.label a.label) : rel a b = true := by
  cases a <;> cases b <;>
    simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?, ← imp_iff_not_or]

/-- **Each event of a list is `Ok` after those before it**, for every list of events meeting `rel`
on each ordered pair, whose accesses of a job are memory accesses through the async proxy, and
which has an issue of the job of each of its accesses and complete-txs: the issue is before the
event, as `rel`'s third clause refuses it after. -/
theorem ok_of_pw {cs : List AEv} (hp : cs.Pairwise fun a b => rel a b = true)
    (ha : ∀ e ∈ cs, e.acc?.isSome = true →
      (e.label.kind = .read ∨ e.label.kind = .write ∨ e.label.kind = .rmw) ∧
        e.label.proxy = some .async)
    (hj : ∀ e ∈ cs, ∀ j, e.job? = some j → ∃ a ∈ cs, a.issued?.map Prod.fst = some j) :
    ∀ i (hi : i < cs.length), Ok (cs.take i) cs[i] := by
  intro i hi
  have hp' := List.pairwise_iff_getElem.1 hp
  refine ⟨fun a ha' => ?_, ha _ (List.getElem_mem hi), ?_⟩
  · obtain ⟨k, hk, rfl⟩ := List.mem_take_iff_getElem.1 ha'
    exact hp' k i (lt_of_lt_of_le hk (Nat.min_le_right _ _)) hi
      (lt_of_lt_of_le hk (Nat.min_le_left _ _))
  · rcases hji : cs[i].job? with _ | j
    · rfl
    · obtain ⟨a, ha', hai⟩ := hj _ (List.getElem_mem hi) j hji
      obtain ⟨k, hk, rfl⟩ := List.getElem_of_mem ha'
      obtain ⟨⟨j', mb⟩, hk', hj'⟩ := Option.map_eq_some_iff.1 hai
      simp only at hj'
      subst hj'
      simp only [Option.all_some, List.any_eq_true, beq_iff_eq]
      rcases lt_trichotomy k i with hki | rfl | hki
      · exact ⟨cs[k], List.mem_take_iff_getElem.2 ⟨k, by omega, rfl⟩, by simp [hk']⟩
      · exfalso
        generalize cs[k] = e at hk' hji
        cases e <;> simp [AEv.issued?, AEv.job?, AEv.acc?, AEv.tx?] at hk' hji
      · have := hp' i k hi hk hki
        simp [rel, hk', hji] at this

/-! ## The pairs of the candidates -/

/-- **A relation holds on each ordered pair of the candidates** of the trace `U` at block size `S`
under the log `ms` when it holds from each item's event to each item's event, from an item's
event to each event of a tagged event at the item's position or later, from an event of a tagged
event to each event of an item past its position, on each ordered pair of the events of the
tagged events of one position, and from each event of a tagged event to each of a tagged event at
a later position. -/
theorem cands_pairwise {R : AEv → AEv → Prop} {S : ℕ} {U : List Sem.Event} {ms : List AItem}
    (hii : ∀ it ∈ ms, ∀ it' ∈ ms, ∀ a ∈ insOf it, ∀ b ∈ insOf it', R a b)
    (hio : ∀ it ∈ ms, ∀ p < U.length, it.pos ≤ p → ∀ t ∈ evOf (bound U) S p U[p]?,
      ∀ a ∈ insOf it, ∀ b ∈ ownOf ms t, R a b)
    (hoi : ∀ p < U.length, ∀ t ∈ evOf (bound U) S p U[p]?, ∀ it ∈ ms, p < it.pos →
      ∀ a ∈ ownOf ms t, ∀ b ∈ insOf it, R a b)
    (hoo : ∀ p < U.length, ((evOf (bound U) S p U[p]?).flatMap (ownOf ms)).Pairwise R)
    (hoo' : ∀ p p', p < p' → p' < U.length → ∀ t ∈ evOf (bound U) S p U[p]?,
      ∀ t' ∈ evOf (bound U) S p' U[p']?, ∀ a ∈ ownOf ms t, ∀ b ∈ ownOf ms t', R a b) :
    (cands S U ms).Pairwise R := by
  have hA : ∀ {p : ℕ} {a : AEv}, a ∈ (ms.filter (·.pos = p)).flatMap insOf →
      ∃ it ∈ ms, it.pos = p ∧ a ∈ insOf it := fun h => by
    obtain ⟨it, hit, ha⟩ := List.mem_flatMap.1 h
    obtain ⟨hit, he⟩ := List.mem_filter.1 hit
    exact ⟨it, hit, of_decide_eq_true he, ha⟩
  have hT : ∀ {a : AEv}, a ∈ (ms.filter (U.length ≤ ·.pos)).flatMap insOf →
      ∃ it ∈ ms, U.length ≤ it.pos ∧ a ∈ insOf it := fun h => by
    obtain ⟨it, hit, ha⟩ := List.mem_flatMap.1 h
    obtain ⟨hit, he⟩ := List.mem_filter.1 hit
    exact ⟨it, hit, of_decide_eq_true he, ha⟩
  unfold cands
  refine List.pairwise_append.2 ⟨List.pairwise_flatMap.2 ⟨fun p hp => ?_, ?_⟩, ?_, ?_⟩
  · have hp := List.mem_range.1 hp
    refine List.pairwise_append.2 ⟨List.pairwise_of_forall_mem_list fun a ha b hb => ?_,
      hoo p hp, fun a ha b hb => ?_⟩
    · obtain ⟨it, hit, -, ha⟩ := hA ha
      obtain ⟨it', hit', -, hb⟩ := hA hb
      exact hii it hit it' hit' a ha b hb
    · obtain ⟨it, hit, hpos, ha⟩ := hA ha
      obtain ⟨t, ht, hb⟩ := List.mem_flatMap.1 hb
      exact hio it hit p hp hpos.le t ht a ha b hb
  · refine List.pairwise_lt_range.imp_of_mem fun {p p'} hp1 hp2 hpp a ha b hb => ?_
    have hp' := List.mem_range.1 hp2
    have hp := List.mem_range.1 hp1
    rcases List.mem_append.1 ha with ha | ha <;> rcases List.mem_append.1 hb with hb | hb
    · obtain ⟨it, hit, -, ha⟩ := hA ha
      obtain ⟨it', hit', -, hb⟩ := hA hb
      exact hii it hit it' hit' a ha b hb
    · obtain ⟨it, hit, hpos, ha⟩ := hA ha
      obtain ⟨t', ht', hb⟩ := List.mem_flatMap.1 hb
      exact hio it hit p' hp' (by omega) t' ht' a ha b hb
    · obtain ⟨t, ht, ha⟩ := List.mem_flatMap.1 ha
      obtain ⟨it', hit', hpos, hb⟩ := hA hb
      exact hoi p hp t ht it' hit' (by omega) a ha b hb
    · obtain ⟨t, ht, ha⟩ := List.mem_flatMap.1 ha
      obtain ⟨t', ht', hb⟩ := List.mem_flatMap.1 hb
      exact hoo' p p' hpp hp' t ht t' ht' a ha b hb
  · exact List.pairwise_of_forall_mem_list fun a ha b hb => by
      obtain ⟨it, hit, -, ha⟩ := hT ha
      obtain ⟨it', hit', -, hb⟩ := hT hb
      exact hii it hit it' hit' a ha b hb
  · intro a ha b hb
    obtain ⟨p, hp, ha⟩ := List.mem_flatMap.1 ha
    have hp := List.mem_range.1 hp
    obtain ⟨it', hit', hpos, hb⟩ := hT hb
    rcases List.mem_append.1 ha with ha | ha
    · obtain ⟨it, hit, -, ha⟩ := hA ha
      exact hii it hit it' hit' a ha b hb
    · obtain ⟨t, ht, ha⟩ := List.mem_flatMap.1 ha
      exact hoi p hp t ht it' hit' (by omega) a ha b hb

/-- Each candidate is an item's event or an event of a tagged event of a trace position. -/
theorem cands_cases {S : ℕ} {U : List Sem.Event} {ms : List AItem} {e : AEv}
    (h : e ∈ cands S U ms) : (∃ it ∈ ms, e ∈ insOf it) ∨
      ∃ p < U.length, ∃ t ∈ evOf (bound U) S p U[p]?, e ∈ ownOf ms t := by
  unfold cands at h
  rcases List.mem_append.1 h with h | h
  · obtain ⟨p, hp, h⟩ := List.mem_flatMap.1 h
    rcases List.mem_append.1 h with h | h
    · obtain ⟨it, hit, h⟩ := List.mem_flatMap.1 h
      exact .inl ⟨it, (List.mem_filter.1 hit).1, h⟩
    · obtain ⟨t, ht, h⟩ := List.mem_flatMap.1 h
      exact .inr ⟨p, List.mem_range.1 hp, t, ht, h⟩
  · obtain ⟨it, hit, h⟩ := List.mem_flatMap.1 h
    exact .inl ⟨it, (List.mem_filter.1 hit).1, h⟩

/-- Each event of each logged item is a candidate. -/
theorem mem_cands_ins {S : ℕ} {U : List Sem.Event} {ms : List AItem} {it : AItem} {e : AEv}
    (hit : it ∈ ms) (he : e ∈ insOf it) : e ∈ cands S U ms := by
  unfold cands
  rcases Nat.lt_or_ge it.pos U.length with h | h
  · exact List.mem_append_left _ (List.mem_flatMap.2 ⟨it.pos, List.mem_range.2 h,
      List.mem_append_left _ (List.mem_flatMap.2 ⟨it, List.mem_filter.2 ⟨hit, by simp⟩, he⟩)⟩)
  · exact List.mem_append_right _
      (List.mem_flatMap.2 ⟨it, List.mem_filter.2 ⟨hit, by simp [h]⟩, he⟩)

/-! ## The events of the items and of the tagged events -/

/-- An item's event is no access or complete-tx and no arrive. -/
theorem insOf_ev {it : AItem} {e : AEv} (he : e ∈ insOf it) :
    e.acc? = none ∧ e.tx? = none ∧ e.job? = none ∧ e.label.kind ≠ .barArrive := by
  cases it <;> simp [insOf] at he <;> subst he <;>
    simp [AEv.acc?, AEv.tx?, AEv.job?, AEv.label, barLabel]

/-- An item's issue is a logged issue's, on its copy's mbarrier, labelled with its thread. -/
theorem insOf_issued {it : AItem} {e : AEv} {j mb : ℕ} (he : e ∈ insOf it)
    (hi : e.issued? = some (j, mb)) :
    ∃ p n w b, it = .issue p j n w b ∧ mb = b.mbar + 1 ∧ e.label.tid = (0, 0, w.cta, w.thread) := by
  cases it <;> simp [insOf] at he <;> subst he <;> simp [AEv.issued?] at hi
  obtain ⟨rfl, rfl⟩ := hi
  exact ⟨_, _, _, _, rfl, rfl, rfl⟩

/-- An item's wait is a logged wait's, at its object's barrier and the phase it saw. -/
theorem insOf_wait {it : AItem} {e : AEv} (he : e ∈ insOf it) (hk : e.label.kind = .barWait) :
    ∃ pw w mb ph, it = .wait pw w mb ph ∧
      e.label = { barLabel .barWait w.thread w.cta ph with bar := mb + 1 } := by
  cases it <;> simp [insOf] at he <;> subst he
  · simp [AEv.label, barLabel] at hk
  · exact ⟨_, _, _, _, rfl, rfl⟩

/-- `landAt` finds a logged landing whose read or write is at the position. -/
theorem landAt_some {ms : List AItem} {p q j ph : ℕ} {b : Sem.BulkJob}
    (h : landAt ms p = some (q, j, b, ph)) : AItem.land q j b ph ∈ ms ∧ (q = p ∨ q + 1 = p) := by
  obtain ⟨it, hit, he⟩ := List.exists_of_findSome?_eq_some h
  cases it with
  | land q' j' b' ph' =>
    simp only at he
    split at he
    · cases he; exact ⟨hit, ‹_›⟩
    · cases he
  | issue => simp at he
  | wait => simp at he

/-- The events of a tagged event: itself as a generic event when no landing reads or writes at
its position; else an access of the landing's job, and for the write the job's complete-tx. -/
theorem ownOf_cases {ms : List AItem} {t : Tag} {e : AEv} (he : e ∈ ownOf ms t) :
    (landAt ms t.1 = none ∧ e = .gen t.2.2) ∨
    ∃ q j b ph, landAt ms t.1 = some (q, j, b, ph) ∧
      (e = .acc j { t.2.2 with proxy := some .async } ∨
        (q + 1 = t.1 ∧ e = .completeTx j (b.mbar + 1) b.size { t.2.2 with phase := ph })) := by
  unfold ownOf at he
  rcases hl : landAt ms t.1 with _ | ⟨q, j, b, ph⟩ <;> rw [hl] at he <;> dsimp only at he
  · exact .inl ⟨rfl, List.mem_singleton.1 he⟩
  · refine .inr ⟨q, j, b, ph, rfl, ?_⟩
    have hq := (landAt_some hl).2
    split at he
    · exact .inl (List.mem_singleton.1 he)
    · rcases List.mem_cons.1 he with h | h
      · exact .inl h
      · exact .inr ⟨by omega, List.mem_singleton.1 h⟩

/-- A tagged event's event is no issue. -/
theorem own_issued {ms : List AItem} {t : Tag} {e : AEv} (he : e ∈ ownOf ms t) :
    e.issued? = none := by
  rcases ownOf_cases he with ⟨-, rfl⟩ | ⟨_, _, _, _, -, rfl | ⟨-, rfl⟩⟩ <;> rfl

/-- A tagged event's event of a job is of the landing `landAt` finds at its position, with the
tagged event's thread. -/
theorem own_job {ms : List AItem} {t : Tag} {e : AEv} {j : ℕ} (he : e ∈ ownOf ms t)
    (hj : e.job? = some j) :
    ∃ q b ph, landAt ms t.1 = some (q, j, b, ph) ∧ e.label.tid = t.2.2.tid := by
  rcases ownOf_cases he with ⟨-, rfl⟩ | ⟨q, j', b, ph, hl, rfl | ⟨-, rfl⟩⟩
  · simp [AEv.job?, AEv.acc?, AEv.tx?] at hj
  · simp [AEv.job?, AEv.acc?] at hj; subst hj; exact ⟨q, b, ph, hl, rfl⟩
  · simp [AEv.job?, AEv.acc?, AEv.tx?] at hj; subst hj; exact ⟨q, b, ph, hl, rfl⟩

/-- The tagged event of an access that is no `atomicrmw` is its memory event. -/
theorem tag_acc {B S p : ℕ} {U : List Sem.Event} {a : Sem.Access}
    (hU : U[p]? = some (.access a)) (ha : a.atomic = none) {t : Tag}
    (ht : t ∈ evOf B S p U[p]?) : t = (p, 0, accLabel B a) := by
  rw [hU] at ht
  simpa [evOf, ha] using ht

/-- No event of a tagged event is an arrive after an event of a tagged event of `evOf` it
synchronizes with, for events meeting `W`: a complete-tx is at an mbarrier's barrier, the waits
of `evOf` at barrier 0. -/
theorem own_sync {B S p : ℕ} {o : Option Sem.Event} {ms : List AItem} {t t' : Tag} {a b : AEv}
    (ht : t ∈ evOf B S p o) (ha : a ∈ ownOf ms t) (hb : b ∈ ownOf ms t') (hW : W a b) :
    ¬ Sync b.label a.label := by
  intro hs
  rcases ownOf_cases hb with ⟨-, rfl⟩ | ⟨q, j, b₁, ph, -, rfl | ⟨-, rfl⟩⟩
  · exact hW _ (.inl rfl) hs
  · exact hW _ (.inr ⟨j, rfl⟩) hs
  · have h1 := (ownOf_wait ha hs.2.1).2.1
    have h2 := hs.2.2.1
    rw [h1, (evOf_lab ht).1] at h2
    simp [AEv.label] at h2

/-- Two events of tagged events meeting `W` meet `rel` when no complete-tx of a job is followed
by an access of it. -/
theorem rel_own {B S p : ℕ} {o : Option Sem.Event} {ms : List AItem} {t t' : Tag} {a b : AEv}
    (ht : t ∈ evOf B S p o) (ha : a ∈ ownOf ms t) (hb : b ∈ ownOf ms t') (hW : W a b)
    (h1 : ∀ j mb, a.tx? = some (j, mb) → b.acc? ≠ some j) : rel a b = true :=
  rel_of h1 (fun _ _ _ _ h => by simp [own_issued ha] at h)
    (fun _ _ h => by simp [own_issued hb] at h)
    (fun _ _ h => by simp [own_issued ha] at h) (own_sync ht ha hb hW)

/-- An event followed by an item's event meets `rel` when it is of no job the item issues. -/
theorem rel_ins {a b : AEv} {it : AItem} (hb : b ∈ insOf it)
    (h3 : ∀ j mb, b.issued? = some (j, mb) → a.job? ≠ some j) : rel a b = true := by
  obtain ⟨hba, hbt, hbj, hbk⟩ := insOf_ev hb
  exact rel_of (fun _ _ _ => by simp [hba]) (fun _ _ _ _ _ h => by simp [hbt] at h) h3
    (fun _ _ _ h => by simp [hbj] at h) (fun hs => hbk hs.1)

/-! ## The candidates of a logged state -/

variable {L : Sem.Launch} {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {x' : Sem.AGrid × List AItem}

/-- A landing `landAt` finds at a position of a state meeting `InvJ` has the trace's access
there, an access of the thread of a logged issue of its job and copy at its position or before. -/
theorem land_acc (hJ : Sem.AGrid.InvJ c x') {p q j ph : ℕ} {b : Sem.BulkJob}
    (hl : landAt x'.2 p = some (q, j, b, ph)) :
    ∃ m pi acc, x'.1.og.g.mem.trace.reverse[p]? = some (.access acc) ∧ acc.atomic = none ∧
      acc.who = (c m).who ∧ AItem.issue pi j m (c m).who b ∈ x'.2 ∧ pi ≤ q ∧
      (q = p ∨ q + 1 = p) ∧ AItem.land q j b ph ∈ x'.2 := by
  obtain ⟨hm, hq⟩ := landAt_some hl
  obtain ⟨pi, m, hi, hpq, hr, hw⟩ := hJ.job q j b ph hm
  rcases hq with rfl | rfl
  · exact ⟨m, pi, _, hr, rfl, rfl, hi, hpq, .inl rfl, hm⟩
  · exact ⟨m, pi, _, hw, rfl, rfl, hi, hpq, .inr rfl, hm⟩

/-- A log meeting `InvJ` has one issue of each job. -/
theorem issue_uniq (hJ : Sem.AGrid.InvJ c x') {p p' j n n' : ℕ} {w w' : Sem.Who}
    {b b' : Sem.BulkJob} (h1 : AItem.issue p j n w b ∈ x'.2)
    (h2 : AItem.issue p' j n' w' b' ∈ x'.2) :
    AItem.issue p j n w b = .issue p' j n' w' b' :=
  Sem.AGrid.fm_inj (f := AItem.issued?) (by rw [hJ.ids]; exact List.nodup_range) h1 h2 rfl rfl

/-- A log meeting `InvJ` has one landing of each job. -/
theorem land_uniq (hJ : Sem.AGrid.InvJ c x') {q q' j ph ph' : ℕ} {b b' : Sem.BulkJob}
    (h1 : AItem.land q j b ph ∈ x'.2) (h2 : AItem.land q' j b' ph' ∈ x'.2) :
    AItem.land q j b ph = .land q' j b' ph' :=
  Sem.AGrid.fm_inj (f := AItem.landed?) hJ.once h1 h2 rfl rfl

/-- On a state meeting `InvJ`, an event of a tagged event followed by an event of an item past its
position meet `rel`: the item's issue of a job is at the job's landing or before. -/
theorem rel_own_ins (hJ : Sem.AGrid.InvJ c x') {B S p : ℕ} {t : Tag}
    (ht : t ∈ evOf B S p x'.1.og.g.mem.trace.reverse[p]?) {it : AItem} (hit : it ∈ x'.2)
    (hp : p < it.pos) {a b : AEv} (ha : a ∈ ownOf x'.2 t) (hb : b ∈ insOf it) :
    rel a b = true := by
  refine rel_ins hb fun j mb hbi hj => ?_
  obtain ⟨pi, n, w, bb, rfl, -, -⟩ := insOf_issued hb hbi
  obtain ⟨q, b', ph, hl, -⟩ := own_job ha hj
  rw [evOf_fst ht] at hl
  obtain ⟨m, pi', _, _, _, _, hi, hpq, hq, _⟩ := land_acc hJ hl
  cases issue_uniq hJ hit hi
  simp only [AItem.pos] at hp
  omega

/-- On a logged run, at contexts that number the threads in their blocks, an event of an item
followed by an event of a tagged event at the item's position or later meet `rel` when they meet
`W`: an issue and an access or complete-tx of its job are of one logged issue (`issue_uniq`), and
a wait the complete-tx would arrive after is two positions past its landing
(`Sem.AGrid.init_land_wait`). -/
theorem rel_ins_own (hc : ∀ n, (c n).who = ⟨n, n / Sem.volume L.block⟩) {x : Sem.OGrid}
    (h : ReflTransGen (Sem.AGrid.LBStep L c pick) (Sem.AGrid.init x, []) x') {B S p : ℕ}
    {it : AItem} (hit : it ∈ x'.2) (hp : it.pos ≤ p) {t : Tag}
    (ht : t ∈ evOf B S p x'.1.og.g.mem.trace.reverse[p]?) {a b : AEv} (ha : a ∈ insOf it)
    (hb : b ∈ ownOf x'.2 t) (hW : W a b) : rel a b = true := by
  have hJ := Sem.AGrid.init_invJ h
  obtain ⟨-, hat, -, -⟩ := insOf_ev ha
  refine rel_of (fun _ _ h => by simp [hat] at h) (fun j mb j' mb' hai hbt hjj => ?_)
    (fun _ _ h => by simp [own_issued hb] at h) (fun j mb hai hbj => ?_) (fun hs => ?_)
  · obtain ⟨pi, n, w, bb, rfl, rfl, -⟩ := insOf_issued ha hai
    rcases ownOf_cases hb with ⟨-, rfl⟩ | ⟨q, j₁, b₁, ph, hl, rfl | ⟨-, rfl⟩⟩
    · simp [AEv.tx?] at hbt
    · simp [AEv.tx?] at hbt
    · simp [AEv.tx?] at hbt
      obtain ⟨rfl, rfl⟩ := hbt
      subst hjj
      rw [evOf_fst ht] at hl
      obtain ⟨m, pi', _, _, _, _, hi, _⟩ := land_acc hJ hl
      cases issue_uniq hJ hit hi
      rfl
  · obtain ⟨pi, n, w, bb, rfl, rfl, htid⟩ := insOf_issued ha hai
    obtain ⟨q, b₁, ph, hl, hbt⟩ := own_job hb hbj
    rw [evOf_fst ht] at hl
    obtain ⟨m, pi', acc, hU, hat', hw, hi, _⟩ := land_acc hJ hl
    cases issue_uniq hJ hit hi
    obtain rfl := tag_acc hU hat' ht
    rw [hbt, htid]
    simp [accLabel, PTX.Label.tid, hw]
  · rcases ownOf_cases hb with ⟨-, rfl⟩ | ⟨q, j, b₁, ph, hl, rfl | ⟨hq, rfl⟩⟩
    · exact hW _ (.inl rfl) hs
    · exact hW _ (.inr ⟨j, rfl⟩) hs
    · obtain ⟨pw, w, mb, phw, rfl, hal⟩ := insOf_wait ha hs.2.1
      rw [evOf_fst ht] at hl hq
      obtain ⟨m, pi', acc, hU, hat', hw, hi, _, _, hm⟩ := land_acc hJ hl
      have hct := Sem.AGrid.init_cta hc h hi
      obtain rfl := tag_acc hU hat' ht
      obtain ⟨-, -, hbar, hph, -, hcta⟩ := hs
      rw [hal] at hbar hph hcta
      simp [AEv.label, barLabel, accLabel, hw] at hbar hph hcta
      have := Sem.AGrid.init_land_wait hc h hit hm (hct.trans hcta) hbar hph.le
      simp only [AItem.pos] at hp
      omega

/-- On a state meeting `InvJ`, the events of the tagged events of one position meet `rel` on each
ordered pair meeting `W`: a position a landing reads or writes at is an access, with one tagged
event, whose complete-tx is its last event. -/
theorem own_pos (hJ : Sem.AGrid.InvJ c x') {B S : ℕ} (p : ℕ) :
    ((evOf B S p x'.1.og.g.mem.trace.reverse[p]?).flatMap (ownOf x'.2)).Pairwise
      fun a b => W a b → rel a b = true := by
  have htx : ((evOf B S p x'.1.og.g.mem.trace.reverse[p]?).flatMap (ownOf x'.2)).Pairwise
      fun a _ => a.tx? = none := by
    rcases hl : landAt x'.2 p with _ | ⟨q, j, b, ph⟩
    · refine List.pairwise_of_forall_mem_list fun a ha _ _ => ?_
      obtain ⟨t, ht, ha⟩ := List.mem_flatMap.1 ha
      rcases ownOf_cases ha with ⟨-, rfl⟩ | ⟨_, _, _, _, hl', -⟩
      · rfl
      · rw [evOf_fst ht, hl] at hl'; cases hl'
    · obtain ⟨_, _, acc, hU, hat, -⟩ := land_acc hJ hl
      have hev : evOf B S p (some (.access acc)) = [(p, 0, accLabel B acc)] := by
        simp [evOf, hat]
      rw [hU, hev, List.flatMap_singleton]
      simp only [ownOf, hl]
      split
      · exact List.pairwise_singleton _ _
      · exact List.pairwise_pair.2 rfl
  refine htx.imp_of_mem fun ha hb hat hW => ?_
  obtain ⟨t, ht, ha⟩ := List.mem_flatMap.1 ha
  obtain ⟨t', -, hb⟩ := List.mem_flatMap.1 hb
  exact rel_own ht ha hb hW fun _ _ h => by simp [hat] at h

/-- On a state meeting `InvJ`, an event of a tagged event followed by an event of a tagged event
at a later position meet `rel` when they meet `W`: a job's access is at its one landing's
position or the next (`land_uniq`), its complete-tx at the next. -/
theorem rel_own_own (hJ : Sem.AGrid.InvJ c x') {B S p p' : ℕ} (hpp : p < p') {t t' : Tag}
    (ht : t ∈ evOf B S p x'.1.og.g.mem.trace.reverse[p]?)
    (ht' : t' ∈ evOf B S p' x'.1.og.g.mem.trace.reverse[p']?) {a b : AEv}
    (ha : a ∈ ownOf x'.2 t) (hb : b ∈ ownOf x'.2 t') (hW : W a b) : rel a b = true := by
  refine rel_own ht ha hb hW fun j mb hat hba => ?_
  rcases ownOf_cases ha with ⟨-, rfl⟩ | ⟨q, j₁, b₁, ph, hl, rfl | ⟨hq, rfl⟩⟩
  · simp [AEv.tx?] at hat
  · simp [AEv.tx?] at hat
  · simp [AEv.tx?] at hat
    obtain ⟨rfl, -⟩ := hat
    obtain ⟨q', b₂, ph', hl', -⟩ := own_job (j := j₁) hb (by simp [AEv.job?, hba])
    rw [evOf_fst ht] at hl hq
    rw [evOf_fst ht'] at hl'
    obtain ⟨_, _, _, _, _, _, _, _, _, hm⟩ := land_acc hJ hl
    obtain ⟨_, _, _, _, _, _, _, _, hq', hm'⟩ := land_acc hJ hl'
    cases land_uniq hJ hm hm'
    omega

/-- **The candidates of every logged state meet `rel` on each ordered pair**, for every launch,
contexts that number the threads in their blocks, choice of the elected lane, grid, objects, state
of every logged run from `AGrid.init` with the empty log and block size (`cands_pw`,
`cands_pairwise`). -/
theorem init_pw (hc : ∀ n, (c n).who = ⟨n, n / Sem.volume L.block⟩) {x : Sem.OGrid}
    (h : ReflTransGen (Sem.AGrid.LBStep L c pick) (Sem.AGrid.init x, []) x') (S : ℕ) :
    (cands S x'.1.og.g.mem.trace.reverse x'.2).Pairwise fun a b => rel a b = true := by
  have hJ := Sem.AGrid.init_invJ h
  refine ((cands_pw _ _ _).and (cands_pairwise (R := fun a b => W a b → rel a b = true)
    ?_ ?_ ?_ ?_ ?_)).imp fun hab => hab.2 hab.1
  · intro it _ it' _ a ha b hb _
    exact rel_ins hb fun _ _ _ hj => by simp [(insOf_ev ha).2.2.1] at hj
  · intro it hit p _ hp t ht a ha b hb hW
    exact rel_ins_own hc h hit hp ht ha hb hW
  · intro p _ t ht it hit hp a ha b hb _
    exact rel_own_ins hJ ht hit hp ha hb
  · intro p _
    exact own_pos hJ p
  · intro p p' hpp _ t ht t' ht' a ha b hb hW
    exact rel_own_own hJ hpp ht ht' ha hb hW

/-- **Every candidate of every logged state is `Ok` after the candidates before it**, for every
launch, contexts that number the threads in their blocks, choice of the elected lane, grid,
objects, state of every logged run from `AGrid.init` with the empty log and block size
(`init_pw`, `ok_of_pw`): a landing's accesses are memory accesses (`accKind_cases`) through the
async proxy, and its job's logged issue is a candidate. -/
theorem init_ok (hc : ∀ n, (c n).who = ⟨n, n / Sem.volume L.block⟩) {x : Sem.OGrid}
    (h : ReflTransGen (Sem.AGrid.LBStep L c pick) (Sem.AGrid.init x, []) x') (S : ℕ) :
    ∀ i (hi : i < (cands S x'.1.og.g.mem.trace.reverse x'.2).length),
      Ok ((cands S x'.1.og.g.mem.trace.reverse x'.2).take i)
        (cands S x'.1.og.g.mem.trace.reverse x'.2)[i] := by
  have hJ := Sem.AGrid.init_invJ h
  refine ok_of_pw (init_pw hc h S) (fun e he hacc => ?_) (fun e he j hj => ?_)
  · rcases cands_cases he with ⟨it, -, he⟩ | ⟨p, -, t, ht, he⟩
    · simp [(insOf_ev he).1] at hacc
    · rcases ownOf_cases he with ⟨-, rfl⟩ | ⟨q, j, b, ph, hl, rfl | ⟨-, rfl⟩⟩
      · simp [AEv.acc?] at hacc
      · rw [evOf_fst ht] at hl
        obtain ⟨_, _, acc, hU, hat, -⟩ := land_acc hJ hl
        obtain rfl := tag_acc hU hat ht
        refine ⟨?_, rfl⟩
        simpa [AEv.label, accLabel] using accKind_cases acc
      · simp [AEv.acc?] at hacc
  · rcases cands_cases he with ⟨it, -, he⟩ | ⟨p, -, t, ht, he⟩
    · simp [(insOf_ev he).2.2.1] at hj
    · obtain ⟨q, b, ph, hl, -⟩ := own_job he hj
      rw [evOf_fst ht] at hl
      obtain ⟨m, pi, _, _, _, _, hi, _⟩ := land_acc hJ hl
      exact ⟨.issue j (b.mbar + 1) (barLabel .fence (c m).who.thread (c m).who.cta 0),
        mem_cands_ins hi (List.mem_singleton_self _), rfl⟩

/-- **A kernel with no racing writes through the async proxy has only allowed executions, bulk
copies included** (B8400's third layer), for every program, kernel, launch, arguments, memory and
admission with `Sem.Kernel.ABulkRaceFree`, and every admitted address choice and oracle: the
start succeeds, and at every choice of the elected lane every state reachable by `AGrid.Step` is
reached by a logged run (`Sem.AGrid.LBStep`) whose async interleaving is `ofEvs` of its
candidates, every one kept (`init_ok`, `build_eq_of_ok`, at the start's contexts,
`Sem.Grid.start_ctx`), and is
`AInterleaving.Allowed` at every option, with the labels of the grid's PTX interleaving, in order,
as its trace events (`gproj`). -/
theorem kernel_agrid_bulk {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ABulkRaceFree prog fn L args m adm) {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ}
    (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ pick z, ReflTransGen (Sem.AGrid.Step L c pick) (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z →
        ∃ ms, ReflTransGen (Sem.AGrid.LBStep L c pick)
            (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩, []) (z, ms) ∧
          ofBulk L (z, ms) = ofEvs (cands (Sem.volume L.block) z.og.g.mem.trace.reverse ms) ∧
          ∀ o, (ofBulk L (z, ms)).Allowed o ∧
            (List.ofFn (ofBulk L (z, ms)).ev).filterMap gproj = List.ofFn (ofGrid L z.og.g).lab :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun pick _ hz =>
    let ⟨ms, hm⟩ := Sem.AGrid.reach_lbstep hz []
    ⟨ms, hm, by
      unfold ofBulk; rw [build_eq_of_ok (init_ok (fun n => (Sem.Grid.start_ctx hs n).2.1) hm _)],
      fun o => (agrid_bulk_aallowed hm o (hS pick _ hm o)).2⟩⟩

end MojoProof.Bridge

namespace MojoProof.Sem

open LLVM Relation

/-- **A kernel all of whose logged states' candidates pass the proxy-aware race check passes it**
(`Kernel.ABulkOrd`), for every program, kernel, launch, arguments, memory and admission: at the
start's contexts the async interleaving of each logged state is `ofEvs` of its candidates
(`Bridge.init_ok`, `Bridge.build_eq_of_ok`, `Grid.start_ctx`), so the check reads the candidates
with no `build`. -/
theorem Kernel.abulkOrd_of_cands {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
      ∀ pick x, ReflTransGen (AGrid.LBStep L c pick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
        Bridge.WWOrd (Bridge.ofEvs
          (Bridge.cands (volume L.block) x.1.og.g.mem.trace.reverse x.2)).toTrace) :
    Kernel.ABulkOrd prog fn L args m adm :=
  fun ch ω ha =>
    let ⟨g, c, hs, hS⟩ := h ch ω ha
    ⟨g, c, hs, fun pick x hx => by
      rw [Bridge.ofBulk, Bridge.build_eq_of_ok (Bridge.init_ok (fun n => (Grid.start_ctx hs n).2.1)
        hx _)]
      exact hS pick x hx⟩

end MojoProof.Sem
