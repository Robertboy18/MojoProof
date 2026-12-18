import MojoProof.Bridge.BulkJobs

/-!
# The phases of the bulk log

B8400, clause (a) of the reachable-state invariant of MojoProof/Bridge/BulkInv.lean: the phases
of the mbarrier objects only grow, and each logged wait comes before every logged landing whose
complete-tx is on its object in a phase at most the one it saw completed.

* `Sem.Objs.Grows`, `Sem.Objs.Next`: objects that keep each mbarrier object of others at the same
  or a later phase, and that also put in front of their objects' log events whose completed waits
  on mbarrier objects are on objects of their thread's CTA (`Objs.WaitsIn`).
* `Sem.Objs.mbarOp_grows`, `Sem.Objs.grows_init`: an mbarrier operation appends to its object's
  operations (`MbarState.run_append`) a step of the model (`MbarState.step_phase`), and an
  `mbarrier.init` makes an object where there was none.
* `Sem.OGrid.advance_next`, `Sem.OGrid.fire_next`, `Sem.AGrid.Step.next`: **for every launch,
  contexts and choice of the elected lane**, every step of the grid with its objects and every
  `AGrid.Step` (`cp.async`, a completed `cp.async.mbarrier.arrive`, a landing and its arrive-ons,
  a bulk landing and its complete-tx) is `Objs.Next` of the objects.
* `Sem.AGrid.cpOps_cta`, `Sem.AGrid.Step.cta`: each bulk copy in flight at thread `n` is on an
  object of `n`'s CTA.
* `Sem.AGrid.InvW`, `Sem.AGrid.LBStep.invW`, `Sem.AGrid.init_invW`: for contexts that number the
  threads in their blocks, every state of every logged run from `AGrid.init` with the empty log
  has each logged wait on an object of its thread's CTA at a phase past the one it saw completed
  (`seen`), each logged landing after a logged wait on its object at a phase past the wait's
  (`after`), and each bulk copy in flight and each logged issue on an object of its thread's CTA
  (`cta`, `icta`).

Not here: `Ok (cs.take i) cs[i]` at the candidates of every logged state
(MojoProof/Bridge/BulkOk.lean).
-/

namespace MojoProof.Sem

open Relation

namespace Objs

/-- The objects `o'` keep each mbarrier object of `o`, at the same or a later phase. -/
def Grows (o o' : Objs) : Prop :=
  ∀ k a s, o.mbar k a = some s → ∃ s', o'.mbar k a = some s' ∧ s.phase ≤ s'.phase

/-- `Grows` composes. -/
theorem Grows.trans {o o' o'' : Objs} (h : Grows o o') (h' : Grows o' o'') : Grows o o'' :=
  fun k a s hs => by
    obtain ⟨s', hs', hp⟩ := h k a s hs
    obtain ⟨s'', hs'', hp'⟩ := h' k a s' hs'
    exact ⟨s'', hs'', Nat.le_trans hp hp'⟩

/-- Objects with the histories of `o` keep its mbarrier objects. -/
theorem grows_of_hist {o o' : Objs} (h : o'.hist = o.hist) : Grows o o' :=
  fun k a s hs => ⟨s, by unfold mbar at hs ⊢; rw [h]; exact hs, Nat.le_refl _⟩

/-- **An mbarrier operation that succeeds is a step of the model of its object, appended to its
operations**, for every objects, object, operation and result: with the object's state before it
as the result's phase. -/
theorem mbarOp_ok {o : Objs} {k a : Nat} {op : MbarState.MbarOp} {p : Objs × Nat}
    (h : o.mbarOp k a op = .ok p) :
    ∃ n ops s t, o.hist k a = some (n, ops) ∧ o.mbar k a = some s ∧ MbarState.step op s = some t ∧
      p = ({ o with hist := fun k' a' => if k' = k ∧ a' = a then some (n, ops ++ [op])
                                          else o.hist k' a' }, s.phase) := by
  unfold mbarOp at h
  cases hh : o.hist k a with
  | none => simp [hh, throw, throwThe, MonadExceptOf.throw] at h
  | some q =>
    obtain ⟨n, ops⟩ := q
    cases hm : o.mbar k a with
    | none => simp [hh, hm, throw, throwThe, MonadExceptOf.throw] at h
    | some s =>
      cases hs : MbarState.step op s with
      | none => simp [hh, hm, hs, throw, throwThe, MonadExceptOf.throw] at h
      | some t =>
        simp only [hh, hm, hs, pure, Except.pure, Except.ok.injEq] at h
        exact ⟨n, ops, s, t, rfl, rfl, hs, h.symm⟩

/-- **An mbarrier operation keeps every mbarrier object at the same or a later phase**, for every
objects, object, operation and result: its object's state is the model's step from the one
before (`MbarState.run_append`, `MbarState.step_phase`), the other objects are kept. -/
theorem mbarOp_grows {o : Objs} {k a : Nat} {op : MbarState.MbarOp} {p : Objs × Nat}
    (h : o.mbarOp k a op = .ok p) : Grows o p.1 := by
  obtain ⟨n, ops, s, t, hh, hm, hs, rfl⟩ := mbarOp_ok h
  intro k' a' s' hs'
  by_cases e : k' = k ∧ a' = a
  · obtain ⟨rfl, rfl⟩ := e
    rw [hm] at hs'
    cases hs'
    obtain ⟨_, _, s₀, hh', hi, hr⟩ := mbar_run hm
    rw [hh] at hh'
    cases hh'
    refine ⟨t, ?_, ?_⟩
    · simp [mbar, hi, MbarState.run_append, hr, MbarState.run, hs]
    · rcases MbarState.step_phase hs with ⟨e, -⟩ | ⟨e, -⟩ <;> omega
  · refine ⟨s', ?_, Nat.le_refl _⟩
    unfold mbar
    dsimp only
    rw [ite_eq_right_of_eq_false _ _ (eq_false e)]
    exact hs'

/-- An mbarrier operation keeps the objects' log. -/
theorem mbarOp_log {o : Objs} {k a : Nat} {op : MbarState.MbarOp} {p : Objs × Nat}
    (h : o.mbarOp k a op = .ok p) : p.1.log = o.log := by
  obtain ⟨_, _, _, _, -, -, -, rfl⟩ := mbarOp_ok h
  rfl

/-- **An `mbarrier.init` where there is no object keeps every mbarrier object**, for every
objects, object and count. -/
theorem grows_init {o : Objs} {k a cn : Nat} (h : ¬ (o.hist k a).isSome = true) :
    Grows o { o with hist := fun k' a' => if k' = k ∧ a' = a then some (cn, [])
                                          else o.hist k' a' } := by
  intro k' a' s hs
  refine ⟨s, ?_, Nat.le_refl _⟩
  have e : ¬ (k' = k ∧ a' = a) := by
    rintro ⟨rfl, rfl⟩
    obtain ⟨_, _, _, hh, -⟩ := mbar_run hs
    simp [hh] at h
  unfold mbar
  dsimp only
  rw [ite_eq_right_of_eq_false _ _ (eq_false e)]
  exact hs

/-- Each completed wait of the events `E` on an mbarrier object is on an object of its thread's
CTA, at block size `S`. -/
def WaitsIn (S : Nat) (E : List GridEv) : Prop :=
  ∀ e ∈ E, e.arrive = false → ∀ k a, e.obj = .mbar k a → k = e.who / S

/-- No events have no wait. -/
theorem waitsIn_nil (S : Nat) : WaitsIn S [] := fun _ h => absurd h List.not_mem_nil

/-- An event meeting `WaitsIn`'s clause followed by events meeting `WaitsIn`. -/
theorem waitsIn_cons {S : Nat} {e : GridEv} {E : List GridEv}
    (h : e.arrive = false → ∀ k a, e.obj = .mbar k a → k = e.who / S) (hE : WaitsIn S E) :
    WaitsIn S (e :: E) := by
  intro e' he'
  rcases List.mem_cons.1 he' with rfl | he'
  exacts [h, hE e' he']

/-- `WaitsIn` of two lists of events is `WaitsIn` of both. -/
theorem waitsIn_append {S : Nat} {E F : List GridEv} (hE : WaitsIn S E) (hF : WaitsIn S F) :
    WaitsIn S (E ++ F) := fun e he => (List.mem_append.1 he).elim (hE e) (hF e)

/-- The objects `o'` follow `o` at block size `S`: they keep each mbarrier object of `o` at the
same or a later phase, and their log is events meeting `WaitsIn` in front of `o`'s. -/
def Next (S : Nat) (o o' : Objs) : Prop :=
  Grows o o' ∧ ∃ E, o'.log = E ++ o.log ∧ WaitsIn S E

/-- `Next` composes. -/
theorem Next.trans {S : Nat} {o o' o'' : Objs} (h : Next S o o') (h' : Next S o' o'') :
    Next S o o'' := by
  obtain ⟨hg, E, hE, hw⟩ := h
  obtain ⟨hg', E', hE', hw'⟩ := h'
  exact ⟨hg.trans hg', E' ++ E, by rw [hE', hE, List.append_assoc], waitsIn_append hw' hw⟩

/-- Objects with the histories of `o` and its log behind events `E` meeting `WaitsIn` follow
it. -/
theorem next_of {S : Nat} {o o' : Objs} (E : List GridEv) (hh : o'.hist = o.hist)
    (hl : o'.log = E ++ o.log) (hE : WaitsIn S E) : Next S o o' :=
  ⟨grows_of_hist hh, E, hl, hE⟩

/-- Objects with the histories of an mbarrier operation's result on `o` and `o`'s log behind
events `E` meeting `WaitsIn` follow `o`. -/
theorem next_op {S : Nat} {o o' : Objs} {k a : Nat} {op : MbarState.MbarOp} {p : Objs × Nat}
    (hp : o.mbarOp k a op = .ok p) (E : List GridEv) (hh : o'.hist = p.1.hist)
    (hl : o'.log = E ++ p.1.log) (hE : WaitsIn S E) : Next S o o' :=
  ⟨(mbarOp_grows hp).trans (grows_of_hist hh), E, by rw [hl, mbarOp_log hp], hE⟩

/-- An `mbarrier.init` where there is no object follows the objects. -/
theorem next_init {S : Nat} {o : Objs} {k a cn : Nat} (h : ¬ (o.hist k a).isSome = true) :
    Next S o { o with hist := fun k' a' => if k' = k ∧ a' = a then some (cn, [])
                                           else o.hist k' a' } :=
  ⟨grows_init h, [], rfl, waitsIn_nil S⟩

end Objs

namespace OGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **A thread's move of the grid with its objects is `Objs.Next` of the objects**, for every
launch, contexts, states and thread number: a try-wait logs a completed wait on an object of its
thread's CTA and keeps the objects, an `mbarrier.arrive.expect_tx` is an mbarrier operation and
logs an arrival, every other move keeps the objects. -/
theorem advance_next {x y : OGrid} {n : Nat} (h : x.advance L c n = .ok (some y)) :
    Objs.Next (volume L.block) x.o y.o := by
  have hl : lift (x.g.advance c n) x.o = .ok (some y) → Objs.Next (volume L.block) x.o y.o :=
    fun hr => by
      rw [((lifts_lift.1 y).1 hr).2]
      exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _)
  unfold advance at h
  dsimp only at h
  rcases hn : x.g.threads[n]? with _ | s
  · simp only [hn] at h; exact hl h
  rcases s with t | _ | _
  rotate_left
  · simp only [hn] at h; exact hl h
  · simp only [hn] at h; exact hl h
  simp only [hn] at h
  rcases ha : t.asmAt with _ | ⟨a, tvs⟩
  · simp only [ha] at h; exact hl h
  simp only [ha] at h
  rcases hf : t.frames.head? with _ | f
  · simp only [hf] at h; exact hl h
  simp only [hf] at h
  cases a
  all_goals try (exact hl h)
  all_goals
    simp only [bind, Except.bind, pure, Except.pure] at h
    repeat' (split at h)
  all_goals first
    | (cases h; done)
    | (cases h; exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _))
    | (cases h; exact Objs.next_of [_] rfl rfl (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _)))
    | (cases h; exact Objs.next_op ‹_› [_] rfl rfl (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _)))
    | (cases h; split
       · exact Objs.next_of [_] rfl rfl (Objs.waitsIn_cons
          (by intro hf k a ho; try dsimp only at hf ho
              first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _))
       · exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _))

/-- **A completed call of the grid with its objects is `Objs.Next` of the objects**, for every
launch, contexts, choice of the elected lane, states and thread number: an `mbarrier.init` makes
an object where there is none, an `mbarrier.arrive` is an mbarrier operation and logs an arrival,
a barrier logs arrivals and completed waits on barriers, every other call keeps the objects. -/
theorem fire_next {x y : OGrid} {n : Nat} (h : x.fire L c pick n = .ok (some y)) :
    Objs.Next (volume L.block) x.o y.o := by
  unfold fire at h
  dsimp only at h
  rcases hn : x.g.threads[n]? with _ | s
  · simp [hn, pure, Except.pure] at h
  rcases s with t | ⟨t, i, args, fn⟩ | _
  · simp [hn, pure, Except.pure] at h
  rotate_left
  · simp [hn, pure, Except.pure] at h
  simp only [hn] at h
  repeat' (first
    | (simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw,
        ↓reduceIte, Bool.false_eq_true, reduceCtorEq] at h)
    | split at h)
  all_goals first
    | (cases h; done)
    | (cases h; exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _))
    | (cases h; exact Objs.next_init ‹_›)
    | (cases h; exact Objs.next_of [_] rfl rfl (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _)))
    | (cases h; exact Objs.next_of [_, _] rfl rfl (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _))))
    | (cases h; exact Objs.next_op ‹_› [_] rfl rfl (Objs.waitsIn_cons
        (by intro hf k a ho; try dsimp only at hf ho
            first | (cases hf; done) | (cases ho; done) | (cases ho; rfl)) (Objs.waitsIn_nil _)))
    | (rename_i v hv; cases v <;> cases h; exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _))

end OGrid

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **A completed call of `AGrid` is `Objs.Next` of the objects**, for every launch, contexts,
choice of the elected lane, state, thread number and result: a `cp.async.mbarrier.arrive` is one
or two mbarrier operations and an arrival, every other call is `OGrid.fire`'s
(`OGrid.fire_next`). -/
theorem fireOA_next {y : AGrid} {n : Nat} {x : OGrid} {a : Nat → List CpArr}
    (h : y.fireOA L c pick n = .ok (some (x, a))) :
    Objs.Next (volume L.block) y.og.o x.o := by
  have ho : (y.og.fire L c pick n).map (Option.map (·, y.arr)) = .ok (some (x, a)) →
      Objs.Next (volume L.block) y.og.o x.o := fun h => by
    cases hr : y.og.fire L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | r
      · simp [hr, Except.map] at h
      · simp [hr, Except.map] at h
        obtain ⟨rfl, -⟩ := h
        exact OGrid.fire_next hr
  unfold fireOA at h
  dsimp only at h
  split at h
  · rename_i _ t mb p fn' _
    cases mb
    all_goals simp only [↓reduceIte, Bool.false_eq_true] at h
    all_goals first
      | exact ho h
      | (repeat' (first
          | (simp only [bind, Except.bind, pure, Except.pure, reduceCtorEq] at h)
          | split at h)
         all_goals first
          | (cases h; done)
          | (cases h; exact Objs.next_op ‹_› [] rfl rfl (Objs.waitsIn_nil _))
          | (cases h; refine Objs.Next.trans (Objs.next_op ‹_› [] rfl rfl (Objs.waitsIn_nil _))
              (Objs.next_op ‹_› [_] rfl rfl (Objs.waitsIn_cons
                (by intro hf k a ho; try dsimp only at hf ho
                    first | (cases hf; done) | (cases ho; done) | (cases ho; rfl))
                (Objs.waitsIn_nil _)))))
  · exact ho h

/-- A fold of steps each of which the objects follow is followed by the objects, for every block
size, steps, list and objects. -/
theorem foldlM_next {ε α : Type} {S : Nat} {f : Objs → α → Except ε Objs}
    (hf : ∀ o r o', f o r = .ok o' → Objs.Next S o o') :
    ∀ (rs : List α) (o o' : Objs), rs.foldlM f o = .ok o' → Objs.Next S o o'
  | [], o, o', h => by
    simp only [List.foldlM_nil, pure, Except.pure, Except.ok.injEq] at h
    subst h
    exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _)
  | r :: rs, o, o', h => by
    rw [List.foldlM_cons] at h
    cases hr : f o r with
    | error e => rw [hr] at h; cases h
    | ok o₁ =>
      rw [hr] at h
      exact (hf o r o₁ hr).trans (foldlM_next hf rs o₁ o' h)

/-- **A `cp.async` job's landing is `Objs.Next` of the objects**, for every contexts, state,
thread number, job, numbered copies and result: its arrive-ons (`foldlM_next`). -/
theorem landMem_next {y : AGrid} {n j : Nat} {s : NAsync} {x : OGrid} {later : List CpArr}
    (S : Nat) (h : y.landMem c n j s = .ok (x, later)) : Objs.Next S y.og.o x.o := by
  unfold landMem at h
  dsimp only at h
  rcases hpq : (y.ptrs n)[j]? with _ | ⟨p, q⟩
  · simp only [hpq] at h; cases h
  simp only [hpq] at h
  repeat' (first
    | (simp only [bind, Except.bind, pure, Except.pure] at h)
    | split at h)
  all_goals first
    | (cases h; done)
    | (cases h
       refine foldlM_next ?_ _ _ _ ‹_›
       intro o r o' h
       try simp only [bind, Except.bind, pure, Except.pure] at h
       split at h <;> first
         | (cases h; done)
         | (cases h; exact Objs.next_op ‹_› [_] rfl rfl (Objs.waitsIn_cons (by intro hf; cases hf)
             (Objs.waitsIn_nil _))))

/-- **A bulk copy's landing is `Objs.Next` of the objects**, for every contexts, state, thread
number, copy and result: its complete-tx is an mbarrier operation. -/
theorem bulkMem_next {y : AGrid} {n : Nat} {b : BulkJob} {x : OGrid} (S : Nat)
    (h : y.bulkMem c n b = .ok x) : Objs.Next S y.og.o x.o := by
  unfold bulkMem at h
  dsimp only at h
  repeat' (first
    | (simp only [bind, Except.bind, pure, Except.pure] at h)
    | split at h)
  all_goals first
    | (cases h; done)
    | (cases h; exact Objs.next_op ‹_› [] rfl rfl (Objs.waitsIn_nil _))

/-- **Every `AGrid` step is `Objs.Next` of the objects**, for every launch, contexts, choice of
the elected lane and states (`OGrid.advance_next`, `fireOA_next`, `landMem_next`,
`bulkMem_next`; a `cp.async` statement keeps the objects). -/
theorem Step.next {y z : AGrid} (h : Step L c pick y z) :
    Objs.Next (volume L.block) y.og.o z.og.o := by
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
        exact OGrid.advance_next hr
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
          exact Objs.next_of [] rfl rfl (Objs.waitsIn_nil _)
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | ⟨x, a⟩
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      exact fireOA_next hr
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
        exact landMem_next _ hr
  · obtain ⟨b, og, -, hm, rfl⟩ := landBulk_eq h
    exact bulkMem_next _ hm

/-- **Each bulk copy a `cp.async` statement issues is on an object of its thread's CTA**, for
every launch, contexts, memory, thread, thread state, frame, statement and result. -/
theorem cpOps_cta {m : Mem} {n : Nat} {t : Thread} {f : Frame} {op : CpCall}
    {r : List AsyncOp × List (Ptr × Ptr) × List BulkJob} (h : cpOps L c m n t f op = .ok r) :
    ∀ b ∈ r.2.2, b.cta = n / volume L.block := by
  cases op with
  | intr i _ =>
    unfold cpOps at h
    repeat' (first
      | (simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw,
          reduceCtorEq] at h)
      | split at h)
    all_goals first
      | (cases h; done)
      | (cases h; intro b hb; simp at hb; done)
      | (cases h; intro b hb; rw [List.mem_singleton] at hb; subst hb; rfl)
  | asm _ tvs =>
    unfold cpOps at h
    repeat' (first
      | (simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw,
          reduceCtorEq] at h)
      | split at h)
    all_goals first
      | (cases h; done)
      | (cases h; intro b hb; simp at hb; done)

/-- **Every step keeps each bulk copy in flight on an object of its thread's CTA**, for every
launch, contexts, choice of the elected lane and states (`cpOps_cta`; a bulk landing erases a
copy, every other step keeps them). -/
theorem Step.cta {y z : AGrid} (h : Step L c pick y z)
    (hy : ∀ m b, b ∈ y.bulk m → b.cta = m / volume L.block) :
    ∀ m b, b ∈ z.bulk m → b.cta = m / volume L.block := by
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
        exact hy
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
          intro m b hb
          by_cases e : m = n
          · subst e
            simp only [pass, ite_true] at hb
            rcases List.mem_append.1 hb with hb | hb
            · exact hy _ b hb
            · exact cpOps_cta hr b hb
          · simp only [pass, e, ite_false] at hb
            exact hy m b hb
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | ⟨x, a⟩
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      exact hy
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
        exact hy
  · obtain ⟨b, og, -, -, rfl⟩ := landBulk_eq h
    intro m b' hb'
    by_cases e : m = n
    · subst e
      simp only [ite_true] at hb'
      exact hy _ b' (List.mem_of_mem_eraseIdx hb')
    · simp only [e, ite_false] at hb'
      exact hy m b' hb'

/-- **Each wait a step logs is on an object of its thread's CTA, at a phase past the one it saw
completed**, for every launch, contexts that number the threads in their blocks and states whose
objects follow by `Objs.Next`. -/
theorem waitItems_seen (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {y z : AGrid}
    (hz : Objs.Next (volume L.block) y.og.o z.og.o) {p : Nat} {w : Who} {mb ph : Nat}
    (h : AItem.wait p w mb ph ∈ waitItems c y z) :
    ∃ s, z.og.o.mbar w.cta mb = some s ∧ ph < s.phase := by
  obtain ⟨-, E, hE, hw⟩ := hz
  unfold waitItems at h
  rw [hE, List.length_append, Nat.add_sub_cancel, List.take_left] at h
  obtain ⟨e, he, hm⟩ := List.mem_filterMap.1 h
  rw [List.mem_reverse] at he
  split at hm
  · obtain ⟨s, hs, hif⟩ := Option.bind_eq_some_iff.1 hm
    split at hif
    · cases hif
      rw [hc, ← hw e he ‹e.arrive = false› _ _ ‹e.obj = _›]
      exact ⟨s, hs, by omega⟩
    · cases hif
  · cases hm

/-- The wait clauses of the reachable-state invariant of a logged state `x`, at launch `L`: each
logged wait's object, of its thread's CTA, is at a phase past the one it saw completed; each
logged landing after a logged wait on its object has its object at a phase past the wait's; each
bulk copy in flight and each logged issue is on an object of its thread's CTA. -/
structure InvW (L : Launch) (x : AGrid × List AItem) : Prop where
  /-- `InvW` from its clauses. -/
  mk ::
  /-- Each logged wait's object is at a phase past the one it saw completed. -/
  seen : ∀ p w mb ph, AItem.wait p w mb ph ∈ x.2 →
    ∃ s, x.1.og.o.mbar w.cta mb = some s ∧ ph < s.phase
  /-- Each logged landing after a logged wait on its object is at a phase past the wait's. -/
  after : ∀ (i k p : Nat) (w : Who) (mb ph q j : Nat) (b : BulkJob) (ph' : Nat), i < k →
    x.2[i]? = some (.wait p w mb ph) → x.2[k]? = some (.land q j b ph') → b.cta = w.cta →
    b.mbar = mb → ph < ph'
  /-- Each bulk copy in flight is on an object of its thread's CTA. -/
  cta : ∀ m b, b ∈ x.1.bulk m → b.cta = m / volume L.block
  /-- Each logged issue is on an object of its thread's CTA. -/
  icta : ∀ p j m w b, AItem.issue p j m w b ∈ x.2 → b.cta = m / volume L.block

/-- A logged issue of a step is of a copy in flight after it, for every contexts, states and
log. -/
theorem issueItems_bulk {y z : AGrid} {ms : List AItem} {p j m : Nat} {w : Who} {b : BulkJob}
    (h : AItem.issue p j m w b ∈ issueItems c y z ms) : b ∈ z.bulk m := by
  have hm : b ∈ ((issueItems c y z ms).filterMap (AItem.own m)).map Prod.snd :=
    List.mem_map.2 ⟨(j, b), List.mem_filterMap.2 ⟨_, h, by simp [AItem.own]⟩, rfl⟩
  rw [own_issueItems] at hm
  split at hm
  · exact List.mem_of_mem_drop hm
  · simp at hm

/-- **Every logged step keeps `InvW`**, for every launch, contexts that number the threads in
their blocks, choice of the elected lane and logged states: a step's objects follow
(`Step.next`), so a logged wait's object stays at a phase past the one it saw
(`waitItems_seen`), and a bulk landing's phase is its object's, past each logged wait's on it;
a step keeps the copies in flight on objects of their threads' CTAs (`Step.cta`). -/
theorem LBStep.invW (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {x x' : AGrid × List AItem}
    (h : LBStep L c pick x x') (hw : InvW L x) : InvW L x' := by
  have hseen : ∀ {y z : AGrid}, Objs.Grows y.og.o z.og.o →
      ∀ {ms : List AItem}, (∀ p w mb ph, AItem.wait p w mb ph ∈ ms →
        ∃ s, y.og.o.mbar w.cta mb = some s ∧ ph < s.phase) →
      ∀ p w mb ph, AItem.wait p w mb ph ∈ ms →
        ∃ s, z.og.o.mbar w.cta mb = some s ∧ ph < s.phase := by
    intro y z hg ms hs p w mb ph hm
    obtain ⟨s, h1, h2⟩ := hs p w mb ph hm
    obtain ⟨s', h1', h2'⟩ := hg _ _ s h1
    exact ⟨s', h1', by omega⟩
  cases h with
  | @keep y z ms hs hn =>
    have hz := hs.next
    have hl : ∀ it ∈ issueItems c y z ms ++ waitItems c y z, ∀ q j b ph, it ≠ .land q j b ph :=
      fun it hit q j b ph e => by
        subst e
        rcases List.mem_append.1 hit with hit | hit
        · obtain ⟨_, _, _, he⟩ := issueItems_who hit; cases he
        · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
    refine ⟨fun p w mb ph hm => ?_, fun i k p w mb ph q j b ph' hik hi hk => ?_,
      hs.cta hw.cta, fun p j m w b hm => ?_⟩
    · rw [List.append_assoc] at hm
      rcases List.mem_append.1 hm with hm | hm
      · exact hseen hz.1 hw.seen p w mb ph hm
      · rcases List.mem_append.1 hm with hm | hm
        · obtain ⟨_, _, _, he⟩ := issueItems_who hm; cases he
        · exact waitItems_seen hc hz hm
    · dsimp only at hi hk
      rw [List.append_assoc] at hi hk
      by_cases hkm : k < ms.length
      · rw [List.getElem?_append_left hkm] at hk
        rw [List.getElem?_append_left (by omega)] at hi
        exact hw.after i k p w mb ph q j b ph' hik hi hk
      · rw [List.getElem?_append_right (by omega)] at hk
        exact absurd rfl (hl _ (List.mem_of_getElem? hk) q j b ph')
    · rw [List.append_assoc] at hm
      rcases List.mem_append.1 hm with hm | hm
      · exact hw.icta p j m w b hm
      · rcases List.mem_append.1 hm with hm | hm
        · exact hs.cta hw.cta m b (issueItems_bulk hm)
        · obtain ⟨_, _, _, he⟩ := waitItems_wait hm; cases he
  | @bulk y z ms n i b hb hlb =>
    have hst : Step L c pick y z := ⟨_, .inr (.inr (.inr ⟨_, hlb⟩))⟩
    have hz := hst.next
    refine ⟨fun p w mb ph hm => ?_, fun i' k p w mb ph q j b' ph' hik hi hk => ?_,
      hst.cta hw.cta, fun p j m w b' hm => ?_⟩
    · rcases List.mem_append.1 hm with hm | hm
      · exact hseen hz.1 hw.seen p w mb ph hm
      · simp at hm
    · dsimp only at hi hk
      by_cases hkm : k < ms.length
      · rw [List.getElem?_append_left hkm] at hk
        rw [List.getElem?_append_left (by omega)] at hi
        exact hw.after i' k p w mb ph q j b' ph' hik hi hk
      · rw [List.getElem?_append_right (by omega)] at hk
        have hk0 : k - ms.length = 0 := by
          obtain ⟨hlt, -⟩ := List.getElem?_eq_some_iff.1 hk
          simp only [List.length_singleton] at hlt
          omega
        rw [hk0, List.getElem?_cons_zero, Option.some.injEq, AItem.land.injEq] at hk
        obtain ⟨-, -, rfl, rfl⟩ := hk
        intro hcta hmb
        rw [List.getElem?_append_left (by omega)] at hi
        obtain ⟨s, h1, h2⟩ := hw.seen p w mb ph (List.mem_of_getElem? hi)
        rw [hcta, hmb, h1]
        exact h2
    · rcases List.mem_append.1 hm with hm | hm
      · exact hw.icta p j m w b' hm
      · simp at hm

/-- **Every state of every logged run from `AGrid.init` with the empty log meets `InvW`**, for
every launch, contexts that number the threads in their blocks, choice of the elected lane, grid
and objects (`LBStep.invW`). -/
theorem init_invW (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {x : OGrid}
    {x' : AGrid × List AItem} (h : ReflTransGen (LBStep L c pick) (init x, []) x') :
    InvW L x' := by
  induction h with
  | refl =>
    exact ⟨fun _ _ _ _ h => absurd h List.not_mem_nil,
      fun _ _ _ _ _ _ _ _ _ _ _ h => (by simp at h),
      fun _ _ h => absurd h List.not_mem_nil, fun _ _ _ _ _ h => absurd h List.not_mem_nil⟩
  | tail _ hs ih => exact hs.invW hc ih

/-- **On every logged run, a logged wait comes before every logged landing whose complete-tx is
on its object in the phase it saw completed or an earlier one**, for every launch, contexts that
number the threads in their blocks, choice of the elected lane, grid, objects and state of every
logged run from `AGrid.init` with the empty log: a landing at index `k` of the log and a wait at
index `i` on its object, of its thread's CTA, that saw phase `ph` completed, with the landing's
phase at most `ph`, have `k < i` (`init_invW`). -/
theorem init_wait_after (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {x : OGrid}
    {x' : AGrid × List AItem} (h : ReflTransGen (LBStep L c pick) (init x, []) x')
    {i k p q j ph ph' mb : Nat} {w : Who} {b : BulkJob}
    (hi : x'.2[i]? = some (.wait p w mb ph)) (hk : x'.2[k]? = some (.land q j b ph'))
    (hcta : b.cta = w.cta) (hmb : b.mbar = mb) (hle : ph' ≤ ph) : k < i := by
  by_contra e
  have hik : i < k := by
    rcases Nat.lt_or_ge i k with h' | h'
    · exact h'
    · have : i = k := by omega
      subst this
      rw [hi] at hk
      cases hk
  have := (init_invW hc h).after i k p w mb ph q j b ph' hik hi hk hcta hmb
  omega

end AGrid

end MojoProof.Sem
