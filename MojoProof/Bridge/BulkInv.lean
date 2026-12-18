import MojoProof.Bridge.AsyncBulk

/-!
# The reachable-state invariant of the bulk log

B8400: the facts every state of every logged run (`Sem.AGrid.LBStep`, MojoProof/Bridge/AsyncBulk.lean)
keeps, gathered as one structure `Sem.AGrid.Inv`, proved preserved by every logged step. These are
the first clauses of the invariant that `Bridge.build_eq_of_ok` needs at the candidates of a
logged state (`Bridge.cands`); the clauses not here are listed at the end.

* `Sem.AGrid.Step.trace`: every `AGrid.Step` puts events in front of the trace (a grid step its
  events, `Grid.Step.trace`; a `cp.async` statement, an mbarrier move and a completed
  `cp.async.mbarrier.arrive` none; a landing its read and its write, `AGrid.landMem_trace`,
  `AGrid.landBulk_trace`), so the trace only grows and its oldest-first positions keep their
  events.
* `Sem.AGrid.issueItems_issue`, `Sem.AGrid.waitItems_wait`: a step's logged issues are at the
  trace length before it, its logged waits at the trace length after it.
* `Sem.AGrid.Inv`: every item of the log is at a position of the trace or at its end (`pos`),
  each logged landing at position `q` has the trace's read of its copy's source at `q` and the
  write of its destination at `q + 1`, oldest first, both of one thread (`land`), and the log is
  in trace order (`sorted`).
* `Sem.AGrid.LBStep.inv`, `Sem.AGrid.lbreach_inv`: **for every launch, contexts, choice of the
  elected lane and logged run**, a logged step and so every logged run from a state meeting `Inv`
  keeps it; `Sem.AGrid.Inv.nil`: every state with the empty log meets it, so every state of every
  logged run from `AGrid.init` with the empty log does (`Sem.AGrid.init_inv`).

* `Sem.AGrid.Step.bulk_grow`: a step that is no bulk landing keeps the number of threads and only
  adds copies in flight, at threads of the grid; `Sem.AGrid.mem_issueItems`: each is logged as an
  issue of its thread.
* `Sem.AGrid.InvF`, for the contexts `c`: no copy is in flight past the grid's threads (`bnd`),
  each copy in flight is logged as an issue of its thread (`fly`), and each logged landing's read
  and write carry the `who` of a logged issue of its copy (`tid`: the issuing thread on the
  landing's accesses); `Sem.AGrid.LBStep.invF`, `Sem.AGrid.init_invF`: every logged step keeps
  it, so every state of every logged run from `AGrid.init` with the empty log meets it.
* `Sem.AGrid.IssuedBefore`, `Sem.AGrid.LBStep.issuedBefore`, `Sem.AGrid.init_issuedBefore`: each
  logged landing's copy is logged as an issue of a thread at a position at most the landing's, in
  every state of every logged run from `AGrid.init` with the empty log.

Elsewhere: the rest of the invariant of B8400's step 1, the correspondence of `AGrid.jobAt` with
the copies in flight (`tid` names an issue of the same copy, not of the same job;
MojoProof/Bridge/BulkJobs.lean), and the growth of the mbarrier phases and the order of each
logged wait after the landings whose complete-tx it observes (MojoProof/Bridge/BulkPhase.lean).
Not here: with them, `Ok (cs.take i) cs[i]` at every candidate, so that `Bridge.build` keeps every
candidate of every logged state (MojoProof/Bridge/BulkOk.lean).
-/

namespace MojoProof.Sem

open Relation

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **A bulk copy's landing puts its read and its write in front of the trace**, for every
contexts, state, thread, index and result: the copy landed is the one at index `i`, and the trace
gains the read of its source and then the write of its destination, accesses of thread `n`
(`bulkMem_trace`). -/
theorem landBulk_trace {y z : AGrid} {n i : Nat} (h : y.landBulk c n i = .ok (some z)) :
    ∃ b, (y.bulk n)[i]? = some b ∧ z.og.g.mem.trace =
      .access ⟨(c n).who, b.dst, b.size, true, none, false⟩ ::
        .access ⟨(c n).who, b.src, b.size, false, none, false⟩ :: y.og.g.mem.trace := by
  unfold landBulk at h
  cases hb : (y.bulk n)[i]? with
  | none => simp [hb, pure, Except.pure] at h
  | some b =>
    simp only [hb] at h
    cases hr : y.bulkMem c n b with
    | error e => simp [hr, Except.map] at h
    | ok x =>
      simp [hr, Except.map] at h
      subst h
      exact ⟨b, rfl, (bulkMem_trace hr).2⟩

/-- **Every step puts events in front of the trace**, for every launch, contexts, choice of the
elected lane and states: a grid step its events (`Grid.Step.trace`), a `cp.async` statement, an
mbarrier move and a completed `cp.async.mbarrier.arrive` none, a landing its read and its write. -/
theorem Step.trace {y z : AGrid} (h : Step L c pick y z) :
    ∃ E, z.og.g.mem.trace = E ++ y.og.g.mem.trace := by
  have hm : ∀ {g g' : Grid},
      (Grid.Step L c g g' ∨ (g'.mem = g.mem ∧ g'.threads.size = g.threads.size)) →
      ∃ E, g'.mem.trace = E ++ g.mem.trace := fun
    | .inl hs => hs.trace
    | .inr ⟨e, _⟩ => ⟨[], by rw [e]; rfl⟩
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · unfold advance at h
    cases hcp : y.cpAt c n with
    | none =>
      simp only [hcp] at h
      cases hr : y.og.advance L c n with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        rcases r with _ | r
        · simp [hr, Except.map] at h
        simp [hr, Except.map] at h
        subst h
        exact hm (OGrid.advance_move hr)
    | some r =>
      obtain ⟨t, f, op⟩ := r
      simp only [hcp] at h
      cases hr : cpOps L c y.og.g.mem n t f op with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨os, ps, bs⟩ := r
        cases hs : (y.cp n).applyAll os with
        | none => simp [hr, hs, Except.map] at h
        | some s =>
          simp [hr, hs, Except.map] at h
          subst h
          exact ⟨[], rfl⟩
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | ⟨x, a⟩
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      exact hm (fireOA_move hr)
  · unfold land at h
    cases hs : (y.cp n).landJob j with
    | none => simp [hs, pure, Except.pure] at h
    | some s =>
      simp only [hs] at h
      cases hr : y.landMem c n j s with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨x, later⟩ := r
        simp [hr, Except.map] at h
        subst h
        obtain ⟨-, -, p, q, k, k', htr⟩ := landMem_trace hr
        exact ⟨[_, _], htr⟩
  · obtain ⟨b, -, htr⟩ := landBulk_trace h
    exact ⟨[_, _], htr⟩

/-- Each issue a step logs is at the trace length before the step, for every contexts, states and
log. -/
theorem issueItems_issue {y z : AGrid} {ms : List AItem} {it : AItem}
    (h : it ∈ issueItems c y z ms) : ∃ j n w b, it = .issue y.og.g.mem.trace.length j n w b := by
  unfold issueItems at h
  simp only [List.mem_map] at h
  obtain ⟨⟨⟨n, b⟩, i⟩, -, rfl⟩ := h
  exact ⟨_, _, _, _, rfl⟩

/-- Each wait a step logs is at the trace length after the step, for every contexts and
states. -/
theorem waitItems_wait {y z : AGrid} {it : AItem} (h : it ∈ waitItems c y z) :
    ∃ w mb ph, it = .wait z.og.g.mem.trace.length w mb ph := by
  unfold waitItems at h
  obtain ⟨e, -, he⟩ := List.mem_filterMap.1 h
  split at he
  · obtain ⟨s, -, hs⟩ := Option.bind_eq_some_iff.1 he
    split at hs
    · cases hs; exact ⟨_, _, _, rfl⟩
    · cases hs
  · cases he

/-- The reachable-state invariant of a logged state `x` (its first clauses): every item of the
log is at a position of the trace or at its end, each logged landing at position `q` of copy `b`
has, oldest first, the trace's read of `b`'s source at `q` and the write of its destination at
`q + 1`, both accesses of one thread, and the log is in trace order. -/
structure Inv (x : AGrid × List AItem) : Prop where
  /-- `Inv` from its clauses. -/
  mk ::
  /-- Every item is at a position of the trace or at its end. -/
  pos : ∀ it ∈ x.2, it.pos ≤ x.1.og.g.mem.trace.length
  /-- A landing's read and write are the trace's events at its position and the next. -/
  land : ∀ q j b ph, AItem.land q j b ph ∈ x.2 → ∃ w,
    x.1.og.g.mem.trace.reverse[q]? = some (.access ⟨w, b.src, b.size, false, none, false⟩) ∧
      x.1.og.g.mem.trace.reverse[q + 1]? = some (.access ⟨w, b.dst, b.size, true, none, false⟩)
  /-- The log is in trace order: each item's position is at most every later item's. -/
  sorted : x.2.Pairwise fun a b => a.pos ≤ b.pos

/-- A list of items all at one position is in trace order. -/
theorem pw_const {l : List AItem} {T : Nat} (h : ∀ it ∈ l, it.pos = T) :
    l.Pairwise fun a b => a.pos ≤ b.pos := by
  induction l with
  | nil => exact .nil
  | cons a l ih =>
    exact .cons (fun b hb => by rw [h a (by simp), h b (by simp [hb])])
      (ih fun b hb => h b (by simp [hb]))

/-- A log in trace order with its items at most `T`, then items at `T`, then items at `T' ≥ T`,
is in trace order. -/
theorem sorted_keep {ms I W : List AItem} {T T' : Nat}
    (hs : ms.Pairwise fun a b => a.pos ≤ b.pos) (hp : ∀ it ∈ ms, it.pos ≤ T)
    (hI : ∀ it ∈ I, it.pos = T) (hW : ∀ it ∈ W, it.pos = T') (hT : T ≤ T') :
    (ms ++ I ++ W).Pairwise fun a b => a.pos ≤ b.pos := by
  rw [List.pairwise_append, List.pairwise_append]
  refine ⟨⟨hs, pw_const hI, fun a ha b hb => by rw [hI b hb]; exact hp a ha⟩, pw_const hW,
    fun a ha b hb => ?_⟩
  rw [hW b hb]
  rcases List.mem_append.1 ha with ha | ha
  · exact (hp a ha).trans hT
  · rw [hI a ha]; exact hT

/-- Events put in front of a trace keep its oldest-first positions. -/
theorem rev_get {U E : List Event} {q : Nat} (hq : q < U.length) :
    (E ++ U).reverse[q]? = U.reverse[q]? := by
  rw [List.reverse_append, List.getElem?_append_left (by simpa using hq)]

/-- The landing clause after events put in front of the trace. -/
theorem land_grow {U E : List Event} {q : Nat} {b : BulkJob}
    (h : ∃ w, U.reverse[q]? = some (.access ⟨w, b.src, b.size, false, none, false⟩) ∧
      U.reverse[q + 1]? = some (.access ⟨w, b.dst, b.size, true, none, false⟩)) :
    ∃ w, (E ++ U).reverse[q]? = some (.access ⟨w, b.src, b.size, false, none, false⟩) ∧
      (E ++ U).reverse[q + 1]? = some (.access ⟨w, b.dst, b.size, true, none, false⟩) := by
  obtain ⟨w, h1, h2⟩ := h
  obtain ⟨hlt, -⟩ := List.getElem?_eq_some_iff.1 h2
  rw [List.length_reverse] at hlt
  exact ⟨w, by rw [rev_get (by omega)]; exact h1, by rw [rev_get hlt]; exact h2⟩

/-- **Every logged step keeps `Inv`**, for every launch, contexts, choice of the elected lane and
logged states: the trace only grows (`Step.trace`), a step's issues and waits are logged at its
trace length before and after it, and a landing is logged at the position of the read and write
it puts in front of the trace (`landBulk_trace`). -/
theorem LBStep.inv {x x' : AGrid × List AItem} (h : LBStep L c pick x x') (hx : Inv x) :
    Inv x' := by
  cases h with
  | keep hs hn =>
    obtain ⟨E, hE⟩ := hs.trace
    refine ⟨fun it hit => ?_, fun q j b ph hit => ?_, sorted_keep hx.sorted hx.pos
      (fun it hit => by obtain ⟨_, _, _, _, rfl⟩ := issueItems_issue hit; rfl)
      (fun it hit => by obtain ⟨_, _, _, rfl⟩ := waitItems_wait hit; rfl)
      (by simp only [hE, List.length_append]; omega)⟩
    · simp only [List.mem_append] at hit
      rcases hit with (hit | hit) | hit
      · have := hx.pos it hit; dsimp only at this; simp only [hE, List.length_append]; omega
      · obtain ⟨_, _, _, _, rfl⟩ := issueItems_issue hit
        simp only [AItem.pos, hE, List.length_append]; omega
      · obtain ⟨_, _, _, rfl⟩ := waitItems_wait hit
        exact Nat.le_refl _
    · simp only [List.mem_append] at hit
      rcases hit with (hit | hit) | hit
      · rw [hE]; exact land_grow (hx.land q j b ph hit)
      · obtain ⟨_, _, _, _, he⟩ := issueItems_issue hit; cases he
      · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
  | @bulk y z ms n i b hb hl =>
    obtain ⟨b', hb', htr⟩ := landBulk_trace hl
    rw [hb] at hb'
    cases hb'
    refine ⟨fun it hit => ?_, fun q j b₀ ph hit => ?_, ?_⟩
    · rcases List.mem_append.1 hit with hit | hit
      · have := hx.pos it hit; dsimp only at this; simp only [htr, List.length_cons]; omega
      · rw [List.mem_singleton] at hit; subst hit
        simp only [AItem.pos, htr, List.length_cons]; omega
    · rcases List.mem_append.1 hit with hit | hit
      · rw [htr]; exact land_grow (E := [_, _]) (hx.land q j b₀ ph hit)
      · rw [List.mem_singleton] at hit
        cases hit
        refine ⟨(c n).who, ?_, ?_⟩ <;> simp [htr, List.getElem?_append_right]
    · rw [List.pairwise_append]
      exact ⟨hx.sorted, List.pairwise_singleton _ _, fun a ha b hb => by
        rw [List.mem_singleton] at hb; subst hb; exact hx.pos a ha⟩

/-- **Every logged run keeps `Inv`**, for every launch, contexts, choice of the elected lane and
logged run from a state meeting it (`LBStep.inv`). -/
theorem lbreach_inv {x x' : AGrid × List AItem} (hx : Inv x)
    (h : ReflTransGen (LBStep L c pick) x x') : Inv x' := by
  induction h with
  | refl => exact hx
  | tail _ hs ih => exact hs.inv ih

/-- Every state with the empty log meets `Inv`. -/
theorem Inv.nil (y : AGrid) : Inv (y, []) :=
  ⟨fun _ h => absurd h List.not_mem_nil, fun _ _ _ _ h => absurd h List.not_mem_nil, .nil⟩

/-- **Every state of every logged run from `AGrid.init` with the empty log meets `Inv`**, for
every launch, contexts, choice of the elected lane, grid and objects. -/
theorem init_inv {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') : Inv x' :=
  lbreach_inv (Inv.nil _) h

/-- A bulk landing's state: the copy at index `i` lands through `bulkMem`, and it leaves the
copies in flight. -/
theorem landBulk_eq {y z : AGrid} {n i : Nat} (h : y.landBulk c n i = .ok (some z)) :
    ∃ b og, (y.bulk n)[i]? = some b ∧ y.bulkMem c n b = .ok og ∧
      z = { y with og := og, bulk := fun m => if m = n then (y.bulk n).eraseIdx i else y.bulk m } := by
  unfold landBulk at h
  cases hb : (y.bulk n)[i]? with
  | none => simp [hb, pure, Except.pure] at h
  | some b =>
    simp only [hb] at h
    cases hr : y.bulkMem c n b with
    | error e => simp [hr, Except.map] at h
    | ok x =>
      simp [hr, Except.map] at h
      subst h
      exact ⟨b, x, rfl, hr, rfl⟩

/-- **Every step that is no bulk landing keeps the number of threads and only adds copies in
flight, at threads of the grid**, for every launch, contexts, choice of the elected lane and
states (a `cp.async` statement its thread's bulk copies, `AGrid.pass`). -/
theorem Step.bulk_grow {y z : AGrid} (h : Step L c pick y z)
    (hn : ∀ n i, y.landBulk c n i ≠ .ok (some z)) :
    z.og.g.threads.size = y.og.g.threads.size ∧
      ∀ m, ∃ E, z.bulk m = y.bulk m ++ E ∧ (E ≠ [] → m < y.og.g.threads.size) := by
  have hm : ∀ {g g' : Grid},
      (Grid.Step L c g g' ∨ (g'.mem = g.mem ∧ g'.threads.size = g.threads.size)) →
      g'.threads.size = g.threads.size := fun
    | .inl hs => hs.size
    | .inr ⟨_, e⟩ => e
  have keep : ∀ m, ∃ E, y.bulk m = y.bulk m ++ E ∧ (E ≠ [] → m < y.og.g.threads.size) :=
    fun _ => ⟨[], by simp, fun h => absurd rfl h⟩
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · unfold advance at h
    cases hcp : y.cpAt c n with
    | none =>
      simp only [hcp] at h
      cases hr : y.og.advance L c n with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        rcases r with _ | r
        · simp [hr, Except.map] at h
        simp [hr, Except.map] at h
        subst h
        exact ⟨hm (OGrid.advance_move hr), keep⟩
    | some r =>
      obtain ⟨t, f, op⟩ := r
      simp only [hcp] at h
      cases hr : cpOps L c y.og.g.mem n t f op with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨os, ps, bs⟩ := r
        cases hs : (y.cp n).applyAll os with
        | none => simp [hr, hs, Except.map] at h
        | some s =>
          simp [hr, hs, Except.map] at h
          subst h
          refine ⟨by simp [pass], fun m => ⟨if m = n then bs else [], ?_, fun hE => ?_⟩⟩
          · by_cases e : m = n
            · subst e; simp [pass]
            · simp [pass, e]
          · by_cases e : m = n
            · subst e; exact cpAt_lt hcp
            · simp [e] at hE
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | ⟨x, a⟩
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      exact ⟨hm (fireOA_move hr), keep⟩
  · unfold land at h
    cases hs : (y.cp n).landJob j with
    | none => simp [hs, pure, Except.pure] at h
    | some s =>
      simp only [hs] at h
      cases hr : y.landMem c n j s with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨x, later⟩ := r
        simp [hr, Except.map] at h
        subst h
        obtain ⟨-, ht, -⟩ := landMem_trace hr
        exact ⟨by simp [ht], keep⟩
  · exact absurd h (hn n i)

/-- A copy a step puts in flight at a thread of the grid is logged as an issue of that thread. -/
theorem mem_issueItems {y z : AGrid} {ms : List AItem} {m : Nat} {b : BulkJob}
    (hm : m < z.og.g.threads.size) (hb : b ∈ (z.bulk m).drop (y.bulk m).length) :
    ∃ p j, AItem.issue p j m (c m).who b ∈ issueItems c y z ms := by
  dsimp only [issueItems]
  have hnew : (m, b) ∈ (List.range z.og.g.threads.size).flatMap fun n =>
      ((z.bulk n).drop (y.bulk n).length).map (n, ·) :=
    List.mem_flatMap.2 ⟨m, List.mem_range.2 hm, List.mem_map.2 ⟨b, hb, rfl⟩⟩
  obtain ⟨i, hi⟩ := List.mem_iff_getElem?.1 hnew
  exact ⟨_, _, List.mem_map.2 ⟨((m, b), i), List.mem_zipIdx_iff_getElem?.2 hi, rfl⟩⟩

/-- A copy's read and write at oldest-first positions `q` and `q + 1` stay there after events
put in front of the trace. -/
theorem acc_grow {U E : List Event} {q : Nat} {w : Who} {b : BulkJob}
    (h1 : U.reverse[q]? = some (.access ⟨w, b.src, b.size, false, none, false⟩))
    (h2 : U.reverse[q + 1]? = some (.access ⟨w, b.dst, b.size, true, none, false⟩)) :
    (E ++ U).reverse[q]? = some (.access ⟨w, b.src, b.size, false, none, false⟩) ∧
      (E ++ U).reverse[q + 1]? = some (.access ⟨w, b.dst, b.size, true, none, false⟩) := by
  obtain ⟨hlt, -⟩ := List.getElem?_eq_some_iff.1 h2
  rw [List.length_reverse] at hlt
  exact ⟨by rw [rev_get (by omega)]; exact h1, by rw [rev_get hlt]; exact h2⟩

/-- The in-flight clauses of the reachable-state invariant of a logged state `x`, for contexts
`c`: no thread past the grid's has a bulk copy in flight, each copy in flight is logged as an
issue of its thread, and each logged landing's copy is logged as an issue of a thread whose
`who` its read and write carry (the issuing thread on the landing's accesses). -/
structure InvF (c : Nat → Ctx) (x : AGrid × List AItem) : Prop where
  /-- `InvF` from its clauses. -/
  mk ::
  /-- No copy is in flight at a thread past the grid's. -/
  bnd : ∀ m, x.1.og.g.threads.size ≤ m → x.1.bulk m = []
  /-- Each copy in flight is logged as an issue of its thread. -/
  fly : ∀ m b, b ∈ x.1.bulk m → ∃ p j, AItem.issue p j m (c m).who b ∈ x.2
  /-- Each landing's read and write carry the `who` of a logged issue of its copy. -/
  tid : ∀ q j b ph, AItem.land q j b ph ∈ x.2 → ∃ p j' m, AItem.issue p j' m (c m).who b ∈ x.2 ∧
    x.1.og.g.mem.trace.reverse[q]? =
      some (.access ⟨(c m).who, b.src, b.size, false, none, false⟩) ∧
    x.1.og.g.mem.trace.reverse[q + 1]? =
      some (.access ⟨(c m).who, b.dst, b.size, true, none, false⟩)

/-- **Every logged step keeps `InvF`**, for every launch, contexts, choice of the elected lane and
logged states: a step that is no bulk landing only adds copies in flight, each logged as an issue
(`Step.bulk_grow`, `mem_issueItems`); a bulk landing takes its copy from those in flight, so its
issue is logged, and puts its read and write, accesses of the issuing thread, in front of the
trace (`landBulk_eq`, `bulkMem_trace`). -/
theorem LBStep.invF {x x' : AGrid × List AItem} (h : LBStep L c pick x x') (hx : InvF c x) :
    InvF c x' := by
  cases h with
  | @keep y z ms hs hn =>
    obtain ⟨E, hE⟩ := hs.trace
    obtain ⟨hsz, hg⟩ := hs.bulk_grow hn
    have sub : ∀ {it}, it ∈ ms → it ∈ ms ++ issueItems c y z ms ++ waitItems c y z :=
      fun hit => List.mem_append_left _ (List.mem_append_left _ hit)
    refine ⟨fun m hm => ?_, fun m b hb => ?_, fun q j b ph hit => ?_⟩
    · obtain ⟨F, hF, hFn⟩ := hg m
      have hm' : y.og.g.threads.size ≤ m := by dsimp only at hm; omega
      have hF0 : F = [] := by
        by_contra e; have := hFn e; omega
      have hy := hx.bnd m hm'
      dsimp only at hy ⊢
      simp [hF, hF0, hy]
    · obtain ⟨F, hF, hFn⟩ := hg m
      dsimp only at hb
      rw [hF] at hb
      rcases List.mem_append.1 hb with hb | hb
      · obtain ⟨p, j, hi⟩ := hx.fly m b hb
        exact ⟨p, j, sub hi⟩
      · have hne : F ≠ [] := List.ne_nil_of_mem hb
        have hd : b ∈ (z.bulk m).drop (y.bulk m).length := by rw [hF, List.drop_left]; exact hb
        obtain ⟨p, j, hi⟩ := mem_issueItems (ms := ms) (by have := hFn hne; omega) hd
        exact ⟨p, j, List.mem_append_left _ (List.mem_append_right _ hi)⟩
    · dsimp only at hit
      rcases List.mem_append.1 hit with hit | hit
      · rcases List.mem_append.1 hit with hit | hit
        · obtain ⟨p, j', m, hi, h1, h2⟩ := hx.tid q j b ph hit
          dsimp only
          rw [hE]
          exact ⟨p, j', m, sub hi, acc_grow h1 h2⟩
        · obtain ⟨_, _, _, _, he⟩ := issueItems_issue hit; cases he
      · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
  | @bulk y z ms n i b hb hl =>
    obtain ⟨b', og, hb', hm, rfl⟩ := landBulk_eq hl
    rw [hb] at hb'
    cases hb'
    obtain ⟨hth, htr⟩ := bulkMem_trace hm
    have sub : ∀ {it}, it ∈ ms → it ∈ ms ++ [AItem.land y.og.g.mem.trace.length (jobAt ms n i) b
        (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)] :=
      fun hit => List.mem_append_left _ hit
    refine ⟨fun m hm' => ?_, fun m b₀ hb₀ => ?_, fun q j b₀ ph hit => ?_⟩
    · dsimp only at hm' ⊢
      rw [hth] at hm'
      have hy := hx.bnd m hm'
      dsimp only at hy
      by_cases e : m = n
      · subst e; simp [hy]
      · simp [e, hy]
    · dsimp only at hb₀
      have : b₀ ∈ y.bulk m := by
        split at hb₀
        · subst_vars; exact List.mem_of_mem_eraseIdx hb₀
        · exact hb₀
      obtain ⟨p, j, hi⟩ := hx.fly m b₀ this
      exact ⟨p, j, sub hi⟩
    · rcases List.mem_append.1 hit with hit | hit
      · obtain ⟨p, j', m, hi, h1, h2⟩ := hx.tid q j b₀ ph hit
        dsimp only
        rw [htr]
        exact ⟨p, j', m, sub hi, acc_grow (E := [_, _]) h1 h2⟩
      · rw [List.mem_singleton] at hit
        cases hit
        obtain ⟨hlt, he⟩ := List.getElem?_eq_some_iff.1 hb
        obtain ⟨p, j', hi⟩ := hx.fly n b (by rw [← he]; exact List.getElem_mem hlt)
        refine ⟨p, j', n, sub hi, ?_, ?_⟩ <;> simp [htr, List.getElem?_append_right]

/-- **Every state of every logged run from `AGrid.init` with the empty log meets `InvF`**, for
every launch, contexts, choice of the elected lane, grid and objects (`LBStep.invF`). -/
theorem init_invF {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') : InvF c x' := by
  have h0 : InvF c (init x, []) :=
    ⟨fun _ _ => rfl, fun _ _ hb => absurd hb List.not_mem_nil,
      fun _ _ _ _ h => absurd h List.not_mem_nil⟩
  induction h with
  | refl => exact h0
  | tail _ hs ih => exact hs.invF ih

/-- Each logged landing of a logged state `x` has its copy logged as an issue of a thread, for
contexts `c`, at a position at most the landing's. -/
def IssuedBefore (c : Nat → Ctx) (x : AGrid × List AItem) : Prop :=
  ∀ q j b ph, AItem.land q j b ph ∈ x.2 → ∃ p j' m, AItem.issue p j' m (c m).who b ∈ x.2 ∧ p ≤ q

/-- **Every logged step from a state meeting `Inv` and `InvF` keeps `IssuedBefore`**, for every
launch, contexts, choice of the elected lane and logged states: a bulk landing's copy is in flight,
so its issue is logged (`InvF.fly`) at a position of the trace (`Inv.pos`), at most the landing's. -/
theorem LBStep.issuedBefore {x x' : AGrid × List AItem} (h : LBStep L c pick x x') (hx : Inv x)
    (hf : InvF c x) (hb : IssuedBefore c x) : IssuedBefore c x' := by
  cases h with
  | @keep y z ms hs hn =>
    intro q j b ph hit
    rcases List.mem_append.1 hit with hit | hit
    · rcases List.mem_append.1 hit with hit | hit
      · obtain ⟨p, j', m, hi, hp⟩ := hb q j b ph hit
        exact ⟨p, j', m, List.mem_append_left _ (List.mem_append_left _ hi), hp⟩
      · obtain ⟨_, _, _, _, he⟩ := issueItems_issue hit; cases he
    · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
  | @bulk y z ms n i b hb' hl =>
    intro q j b₀ ph hit
    rcases List.mem_append.1 hit with hit | hit
    · obtain ⟨p, j', m, hi, hp⟩ := hb q j b₀ ph hit
      exact ⟨p, j', m, List.mem_append_left _ hi, hp⟩
    · rw [List.mem_singleton] at hit
      cases hit
      obtain ⟨hlt, he⟩ := List.getElem?_eq_some_iff.1 hb'
      obtain ⟨p, j', hi⟩ := hf.fly n b (by rw [← he]; exact List.getElem_mem hlt)
      exact ⟨p, j', n, List.mem_append_left _ hi, hx.pos _ hi⟩

/-- **Every state of every logged run from `AGrid.init` with the empty log meets
`IssuedBefore`**, for every launch, contexts, choice of the elected lane, grid and objects: each
landing's copy was issued, by a thread, no later than it landed. -/
theorem init_issuedBefore {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') : IssuedBefore c x' := by
  induction h with
  | refl => intro _ _ _ _ h; exact absurd h List.not_mem_nil
  | tail hab hs ih => exact hs.issuedBefore (init_inv hab) (init_invF hab) ih

end AGrid

end MojoProof.Sem
