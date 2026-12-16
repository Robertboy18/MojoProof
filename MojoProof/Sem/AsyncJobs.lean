import MojoProof.Sem.AsyncEv

/-!
# Job numbers for a thread's asynchronous copies: `Async.Run` as recorded runs

`Async` (MojoProof/Sem/Async.lean) holds copies as values, so two equal copies are one value and
a run names no job. This module numbers them, without changing Async.lean: `NAsync` is `Async`'s
state with job numbers in place of copies (job `k` is the `k`-th copy issued, `NAsync.jobCopy`), and
`NStep` is `Async.Step` on job numbers, labelled by `ALbl` (MojoProof/Sem/AsyncEv.lean): an
operation, or job `k` landing. A recorded run is valid when it is a run of `NStep` (`NRun`).

* `NAsync.abs`: the `Async` state of a numbered state, each job its copy.
* `NStep.abs`, `NRun.abs`: every numbered step is a step of `Async.Step` of its abstraction, with
  the label's operation (`ALbl.op?`); every valid recorded run `ls` is a run of `Async.Run` of
  `ls.filterMap ALbl.op?` (every numbered state with every job issued).
* `Async.Step.numbered`, `Async.Run.numbered`: conversely, every run of `Async.Run s ops t`, from
  every abstraction of a numbered state, is the abstraction of a valid recorded run `ls` with
  `ls.filterMap ALbl.op? = ops`, ending at a numbered state whose abstraction is `t`.
  `Async.Run.recorded`: from `Async.init`, with the copies landed in order
  `(ls.filterMap ALbl.land?).map (jobCopy N.issued) = t.landed` (`NRun.landed`): the same copies, in the same
  order. Every run, every list of operations.
* `NRun.wait_landed`: in every valid recorded run from `NAsync.init` that ends with `wait_group n`,
  every job of the record's `AJobs.covered n` (the jobs whose completion `asyncEvs` acquires at
  that wait) has a `.land k` label earlier in the run, where `asyncEvs` releases its completion:
  the order `land_wait_hb` needs. Every run, every `n`.
-/

namespace MojoProof.Sem

open MojoProof.Core

/-- The operation of a recorded run's label, if it is one. -/
def ALbl.op? : ALbl → Option AsyncOp
  | .op o => some o
  | .land _ => none

/-- The job a recorded run's label lands, if it is a landing. -/
def ALbl.land? : ALbl → Option Nat
  | .op _ => none
  | .land k => some k

/-- A thread's asynchronous copies with job numbers: the copies issued (job `k` at index `k`), the
jobs issued since the last commit that have not landed, the committed groups not yet waited for
(oldest first, each with its jobs not landed) and the jobs landed, in landing order. -/
structure NAsync where
  /-- Builds the state from its four lists. -/
  mk ::
  /-- The copies issued, job `k` at index `k`. -/
  issued : List AsyncCopy
  /-- The jobs issued since the last commit that have not landed. -/
  pending : List Nat
  /-- The committed groups not yet waited for, oldest first, each with its jobs not landed. -/
  groups : List (List Nat)
  /-- The jobs landed, in order. -/
  landed : List Nat

namespace NAsync

/-- The state of a thread that has issued no copy. -/
def init : NAsync := ⟨[], [], [], []⟩

/-- Job `k`'s copy among the copies issued `I` (a copy of no byte for a job not issued). -/
def jobCopy (I : List AsyncCopy) (k : Nat) : AsyncCopy := I.getD k ⟨0, 0, 0, 0⟩

/-- The `Async` state of `s`: each job its copy. -/
def abs (s : NAsync) : Async :=
  ⟨s.pending.map (jobCopy s.issued), s.groups.map (·.map (jobCopy s.issued)),
    s.landed.map (jobCopy s.issued)⟩

/-- The jobs `s` names: pending, in a group or landed. -/
def jobs (s : NAsync) : List Nat := s.pending ++ s.groups.flatten ++ s.landed

/-- Every job `s` names has been issued. -/
def Issued (s : NAsync) : Prop := ∀ k ∈ s.jobs, k < s.issued.length

end NAsync

/-- One step of a thread's numbered asynchronous copies, `Async.Step` on job numbers: a copy
issues the next job; a commit closes the pending jobs into the newest group; `wait_group n` is
enabled once the groups other than the `n` most recent are empty and drops them; a pending job or
a job of a group lands. -/
inductive NStep : NAsync → ALbl → NAsync → Prop
  /-- `cp.async`: the copy `c` is the next job, pending. -/
  | copy (s : NAsync) (c : AsyncCopy) :
      NStep s (.op (.copy c))
        { s with issued := s.issued ++ [c], pending := s.pending ++ [s.issued.length] }
  /-- `cp.async.commit_group`: the pending jobs become the newest group. -/
  | commit (s : NAsync) :
      NStep s (.op .commit) { s with pending := [], groups := s.groups ++ [s.pending] }
  /-- `cp.async.wait_group n`, once the groups other than the `n` most recent are empty. -/
  | wait (s : NAsync) (n : Nat) (h : ∀ g ∈ s.groups.take (s.groups.length - n), g = []) :
      NStep s (.op (.wait n)) { s with groups := s.groups.drop (s.groups.length - n) }
  /-- The pending job `k` lands. -/
  | landPending (I : List AsyncCopy) (u v : List Nat) (k : Nat) (gs : List (List Nat))
      (l : List Nat) : NStep ⟨I, u ++ k :: v, gs, l⟩ (.land k) ⟨I, u ++ v, gs, l ++ [k]⟩
  /-- The job `k` of a group lands. -/
  | landGroup (I : List AsyncCopy) (u : List Nat) (gs hs : List (List Nat)) (p q : List Nat)
      (k : Nat) (l : List Nat) :
      NStep ⟨I, u, gs ++ (p ++ k :: q) :: hs, l⟩ (.land k) ⟨I, u, gs ++ (p ++ q) :: hs, l ++ [k]⟩

/-- The valid recorded runs from `s`: `NRun s ls t` when the numbered state reaches `t` from `s`
by the labels `ls`, in order. -/
inductive NRun (s : NAsync) : List ALbl → NAsync → Prop
  /-- No label. -/
  | nil : NRun s [] s
  /-- The label `l` after a run of `ls`. -/
  | snoc {ls : List ALbl} {t : NAsync} {l : ALbl} {u : NAsync} :
      NRun s ls t → NStep t l u → NRun s (ls ++ [l]) u

namespace NAsync

private theorem jobCopy_append {I : List AsyncCopy} {c : AsyncCopy} {k : Nat} (hk : k < I.length) :
    jobCopy (I ++ [c]) k = jobCopy I k := by
  simp [jobCopy, List.getD_eq_getElem?_getD, List.getElem?_append_left hk]

private theorem jobCopy_new (I : List AsyncCopy) (c : AsyncCopy) : jobCopy (I ++ [c]) I.length = c := by
  simp [jobCopy, List.getD_eq_getElem?_getD]

/-- A copy's abstraction: the copy joins the pending copies (every state with every job issued). -/
theorem abs_copy {s : NAsync} (hs : s.Issued) (c : AsyncCopy) :
    ({ s with issued := s.issued ++ [c], pending := s.pending ++ [s.issued.length] } : NAsync).abs =
      { s.abs with pending := s.abs.pending ++ [c] } := by
  have e : ∀ L : List Nat, (∀ k ∈ L, k < s.issued.length) →
      L.map (jobCopy (s.issued ++ [c])) = L.map (jobCopy s.issued) :=
    fun L hL => List.map_congr_left fun k hk => jobCopy_append (hL k hk)
  have hp := e s.pending fun k hk => hs k (by simp [jobs, hk])
  have hl := e s.landed fun k hk => hs k (by simp [jobs, hk])
  have hg : s.groups.map (·.map (jobCopy (s.issued ++ [c]))) =
      s.groups.map (·.map (jobCopy s.issued)) := List.map_congr_left fun g hg =>
    e g fun k hk => hs k (by simp only [jobs, List.mem_append, List.mem_flatten]
                             exact .inl (.inr ⟨g, hg, hk⟩))
  simp only [abs, List.map_append, List.map_singleton, jobCopy_new, hp, hl, hg]

/-- A commit's abstraction (every state). -/
theorem abs_commit (s : NAsync) :
    ({ s with pending := [], groups := s.groups ++ [s.pending] } : NAsync).abs =
      { s.abs with pending := [], groups := s.abs.groups ++ [s.abs.pending] } := by
  simp [abs]

/-- A wait's abstraction (every state and `n`). -/
theorem abs_wait (s : NAsync) (n : Nat) :
    ({ s with groups := s.groups.drop (s.groups.length - n) } : NAsync).abs =
      { s.abs with groups := s.abs.groups.drop (s.abs.groups.length - n) } := by
  simp [abs, List.map_drop]

end NAsync

/-- **Every numbered step keeps every job issued** (every state and label). -/
theorem NStep.issued {s t : NAsync} {l : ALbl} (h : NStep s l t) (hs : s.Issued) : t.Issued := by
  cases h with
  | copy _ c =>
    intro k hk
    simp only [NAsync.jobs, List.mem_append, List.mem_singleton] at hk
    simp only [List.length_append, List.length_singleton]
    rcases hk with ((hk | rfl) | hk) | hk
    · exact Nat.lt_succ_of_lt (hs k (by simp [NAsync.jobs, hk]))
    · exact Nat.lt_succ_self _
    · exact Nat.lt_succ_of_lt (hs k (by simp [NAsync.jobs, hk]))
    · exact Nat.lt_succ_of_lt (hs k (by simp [NAsync.jobs, hk]))
  | commit _ =>
    intro k hk
    exact hs k (by simp only [NAsync.jobs, List.flatten_append, List.mem_append,
      List.flatten_singleton, List.mem_nil_iff] at hk ⊢; tauto)
  | wait _ n _ =>
    intro k hk
    refine hs k ?_
    simp only [NAsync.jobs, List.mem_append, List.mem_flatten] at hk ⊢
    rcases hk with (hk | ⟨g, hg, hk⟩) | hk
    · exact .inl (.inl hk)
    · exact .inl (.inr ⟨g, List.mem_of_mem_drop hg, hk⟩)
    · exact .inr hk
  | landPending =>
    intro k hk
    exact hs k (by simp only [NAsync.jobs, List.mem_append, List.mem_cons] at hk ⊢; tauto)
  | landGroup =>
    intro k hk
    exact hs k (by simp only [NAsync.jobs, List.flatten_append, List.flatten_cons,
      List.mem_append, List.mem_cons] at hk ⊢; tauto)

/-- **A numbered step is a step of its abstraction**, for every state with every job issued and
every label: `Async.Step` of the abstractions with the label's operation (`none` for a landing). -/
theorem NStep.abs {s t : NAsync} {l : ALbl} (h : NStep s l t) (hs : s.Issued) :
    Async.Step s.abs l.op? t.abs := by
  cases h with
  | copy _ c => rw [NAsync.abs_copy hs]; exact .copy _ c
  | commit _ => rw [NAsync.abs_commit]; exact .commit _
  | wait _ n hw =>
    rw [NAsync.abs_wait]
    refine .wait _ n fun g hg => ?_
    simp only [NAsync.abs, List.length_map, ← List.map_take, List.mem_map] at hg
    obtain ⟨g', hg', rfl⟩ := hg
    simp [hw g' hg']
  | landPending I u v k gs l =>
    simp only [NAsync.abs, List.map_append, List.map_cons, List.map_nil]
    exact .landPending _ _ _ _ _
  | landGroup I u gs hs' p q k l =>
    simp only [NAsync.abs, List.map_append, List.map_cons, List.map_nil]
    exact .landGroup _ _ _ _ _ _ _

/-- **A valid recorded run is a run of its abstraction**, for every state with every job issued
and every recorded run `ls`: `Async.Run` of the abstractions by the operations of `ls`. -/
theorem NRun.abs {s t : NAsync} {ls : List ALbl} (h : NRun s ls t) (hs : s.Issued) :
    Async.Run s.abs (ls.filterMap ALbl.op?) t.abs ∧ t.Issued := by
  induction h with
  | nil => exact ⟨.nil, hs⟩
  | @snoc ls' t' l u _ hst ih =>
    refine ⟨?_, hst.issued ih.2⟩
    have hA := hst.abs ih.2
    cases l with
    | op o =>
      have e : [ALbl.op o].filterMap ALbl.op? = [o] := rfl
      rw [List.filterMap_append, e]
      exact Async.Run.op ih.1 hA
    | land k =>
      have e : [ALbl.land k].filterMap ALbl.op? = [] := rfl
      rw [List.filterMap_append, e, List.append_nil]
      exact Async.Run.land ih.1 hA

/-- **A valid recorded run lands its landing labels' jobs, in order**, from every state. -/
theorem NRun.landed {s t : NAsync} {ls : List ALbl} (h : NRun s ls t) :
    t.landed = s.landed ++ ls.filterMap ALbl.land? := by
  induction h with
  | nil => simp
  | snoc _ hst ih =>
    cases hst <;> simp_all [List.filterMap_append, ALbl.land?]

/-- **Every step of `Async` from a numbered state's abstraction is the abstraction of a numbered
step**, for every state with every job issued, operation or landing `o` and target `b`: a label
with operation `o` and a numbered state with every job issued whose abstraction is `b`. A landing
copy is found at its position, so the job is the one at that position. -/
theorem Async.Step.numbered {a b : Async} {o : Option AsyncOp} (h : Async.Step a o b) {N : NAsync}
    (hN : N.abs = a) (hI : N.Issued) :
    ∃ l N', NStep N l N' ∧ l.op? = o ∧ N'.abs = b ∧ N'.Issued := by
  cases h with
  | copy _ c =>
    subst hN
    exact ⟨_, _, .copy N c, rfl, NAsync.abs_copy hI c, (NStep.copy N c).issued hI⟩
  | commit _ =>
    subst hN
    exact ⟨_, _, .commit N, rfl, NAsync.abs_commit N, (NStep.commit N).issued hI⟩
  | wait _ n hw =>
    subst hN
    have hw' : ∀ g ∈ N.groups.take (N.groups.length - n), g = [] := by
      intro g hg
      have := hw (g.map (NAsync.jobCopy N.issued)) (by
        simp only [NAsync.abs, List.length_map, ← List.map_take]
        exact List.mem_map_of_mem hg)
      simpa using this
    exact ⟨_, _, .wait N n hw', rfl, NAsync.abs_wait N n, (NStep.wait N n hw').issued hI⟩
  | landPending u v c gs l =>
    obtain ⟨I, P, G, Ld⟩ := N
    simp only [NAsync.abs, Async.mk.injEq] at hN
    obtain ⟨hP, hG, hL⟩ := hN
    obtain ⟨u', w, rfl, rfl, hw⟩ := List.map_eq_append_iff.1 hP
    obtain ⟨k, v', rfl, rfl, rfl⟩ := List.map_eq_cons_iff.1 hw
    refine ⟨_, _, .landPending I u' v' k G Ld, rfl, ?_, (NStep.landPending I u' v' k G Ld).issued hI⟩
    subst hG hL
    simp [NAsync.abs]
  | landGroup u gs hs p q c l =>
    obtain ⟨I, P, G, Ld⟩ := N
    simp only [NAsync.abs, Async.mk.injEq] at hN
    obtain ⟨hP, hG, hL⟩ := hN
    obtain ⟨gs', w, rfl, rfl, hw⟩ := List.map_eq_append_iff.1 hG
    obtain ⟨g, hs', rfl, hg, rfl⟩ := List.map_eq_cons_iff.1 hw
    obtain ⟨p', w', rfl, rfl, hw'⟩ := List.map_eq_append_iff.1 hg
    obtain ⟨k, q', rfl, rfl, rfl⟩ := List.map_eq_cons_iff.1 hw'
    refine ⟨_, _, .landGroup I P gs' hs' p' q' k Ld, rfl, ?_,
      (NStep.landGroup I P gs' hs' p' q' k Ld).issued hI⟩
    subst hP hL
    simp [NAsync.abs]

/-- **Every run of `Async` from a numbered state's abstraction is the abstraction of a valid
recorded run**, for every state with every job issued, operations `ops` and target `t`: a
recorded run `ls` whose operations are `ops`, to a numbered state with every job issued whose
abstraction is `t`. -/
theorem Async.Run.numbered {a t : Async} {ops : List AsyncOp} (h : Async.Run a ops t)
    {N : NAsync} (hN : N.abs = a) (hI : N.Issued) :
    ∃ ls N', NRun N ls N' ∧ ls.filterMap ALbl.op? = ops ∧ N'.abs = t ∧ N'.Issued := by
  induction h with
  | nil => exact ⟨[], N, .nil, rfl, hN, hI⟩
  | land _ hs ih =>
    obtain ⟨ls, M, hM, hops, hA, hMI⟩ := ih
    obtain ⟨l, M', hl, hlo, hA', hI'⟩ := hs.numbered hA hMI
    refine ⟨ls ++ [l], M', .snoc hM hl, ?_, hA', hI'⟩
    cases l <;> simp_all [List.filterMap_append, ALbl.op?]
  | op _ hs ih =>
    obtain ⟨ls, M, hM, hops, hA, hMI⟩ := ih
    obtain ⟨l, M', hl, hlo, hA', hI'⟩ := hs.numbered hA hMI
    refine ⟨ls ++ [l], M', .snoc hM hl, ?_, hA', hI'⟩
    cases l <;> simp_all [List.filterMap_append, ALbl.op?]

/-- **Every run of `Async` from the initial state is a valid recorded run with the same
operations, landing the same copies in the same order**, for every operations `ops` and target
`t`: a recorded run `ls` from `NAsync.init` with `ls.filterMap ALbl.op? = ops`, to a numbered
state `N` whose abstraction is `t`, whose landing labels' jobs' copies are `t.landed`, in order. -/
theorem Async.Run.recorded {ops : List AsyncOp} {t : Async} (h : Async.Run Async.init ops t) :
    ∃ ls N, NRun NAsync.init ls N ∧ ls.filterMap ALbl.op? = ops ∧ N.abs = t ∧
      (ls.filterMap ALbl.land?).map (NAsync.jobCopy N.issued) = t.landed := by
  obtain ⟨ls, N, hN, hops, hA, -⟩ := h.numbered (N := NAsync.init) rfl (by simp [NAsync.Issued,
    NAsync.jobs, NAsync.init])
  refine ⟨ls, N, hN, hops, hA, ?_⟩
  rw [← hA]
  simp [NAsync.abs, hN.landed, NAsync.init]

/-! ### The record of `AsyncEv.lean` along a valid recorded run -/

/-- The record of `AsyncEv.lean` after the labels `ls` from `s` (`AJobs.step`'s record does not
depend on the thread). -/
def AJobs.after (s : AJobs) (ls : List ALbl) : AJobs :=
  ls.foldl (fun r l => (r.step 0 l).1) s

/-- A record and a numbered state agree: the same copies issued, every pending job of the record
pending or landed, and the groups pairwise, every job of a record's group in the state's group or
landed. -/
def AJobs.Agree (r : AJobs) (s : NAsync) : Prop :=
  r.issued = s.issued ∧ (∀ k ∈ r.pending, k ∈ s.pending ∨ k ∈ s.landed) ∧
    List.Forall₂ (fun G g => ∀ k ∈ G, k ∈ g ∨ k ∈ s.landed) r.groups s.groups

private theorem forall₂_land {R R' : List Nat → List Nat → Prop} {b b' : List Nat}
    (hb : ∀ a, R a b → R' a b') (hR : ∀ a c, R a c → R' a c) :
    ∀ {A : List (List Nat)} (gs : List (List Nat)) {hs : List (List Nat)},
      List.Forall₂ R A (gs ++ b :: hs) → List.Forall₂ R' A (gs ++ b' :: hs)
  | _, [], _, .cons h t => .cons (hb _ h) (t.imp hR)
  | _, _ :: gs, _, .cons h t => .cons (hR _ _ h) (forall₂_land hb hR gs t)

private theorem landed_more {L : List Nat} {k : Nat} {G g : List Nat}
    (h : ∀ x ∈ G, x ∈ g ∨ x ∈ L) : ∀ x ∈ G, x ∈ g ∨ x ∈ L ++ [k] :=
  fun x hx => (h x hx).imp_right (List.mem_append_left _)

/-- **Every numbered step keeps the agreement with the record**, for every record, state and
label: the record steps by `AJobs.step` (of every thread). -/
theorem NStep.agree {r : AJobs} {s t : NAsync} {l : ALbl} (h : NStep s l t) (hr : r.Agree s) :
    (r.step 0 l).1.Agree t := by
  obtain ⟨hi, hp, hg⟩ := hr
  cases h with
  | copy _ c =>
    refine ⟨by simp [AJobs.step, hi], ?_, hg⟩
    intro k hk
    simp only [AJobs.step, List.mem_append, List.mem_singleton] at hk ⊢
    rcases hk with hk | rfl
    · exact (hp k hk).imp_left .inl
    · exact .inl (.inr (by rw [hi]))
  | commit _ =>
    refine ⟨hi, by simp [AJobs.step], ?_⟩
    exact List.rel_append hg (.cons (fun k hk => hp k hk) .nil)
  | wait _ n _ =>
    refine ⟨hi, hp, ?_⟩
    simp only [AJobs.step]
    rw [hg.length_eq]
    exact List.forall₂_drop _ hg
  | landPending I u v k gs ld =>
    refine ⟨hi, fun k' hk' => ?_, hg.imp fun _ _ h => landed_more h⟩
    rcases hp k' hk' with h | h
    · simp only [List.mem_append, List.mem_cons] at h ⊢
      rcases h with h | rfl | h
      · exact .inl (.inl h)
      · exact .inr (by simp)
      · exact .inl (.inr h)
    · exact .inr (List.mem_append_left _ h)
  | landGroup I u gs hs p q k ld =>
    refine ⟨hi, fun k' hk' => (hp k' hk').imp_right (List.mem_append_left _), ?_⟩
    refine forall₂_land (fun G h k' hk' => ?_) (fun _ _ h => landed_more h) gs hg
    rcases h k' hk' with h | h
    · simp only [List.mem_append, List.mem_cons] at h ⊢
      rcases h with h | rfl | h
      · exact .inl (.inl h)
      · exact .inr (by simp)
      · exact .inl (.inr h)
    · exact .inr (List.mem_append_left _ h)

/-- **Along every valid recorded run the record agrees with the numbered state**, from every
agreeing record and state. -/
theorem NRun.agree {r : AJobs} {s t : NAsync} {ls : List ALbl} (h : NRun s ls t)
    (hr : r.Agree s) : (r.after ls).Agree t := by
  induction h with
  | nil => exact hr
  | snoc _ hst ih =>
    simpa [AJobs.after, List.foldl_append] using hst.agree ih

private theorem forall₂_mem {R : List Nat → List Nat → Prop} :
    ∀ {A B : List (List Nat)}, List.Forall₂ R A B → ∀ a ∈ A, ∃ b ∈ B, R a b
  | _, _, .nil, _, h => absurd h List.not_mem_nil
  | _, _, .cons hab t, a, h => by
    rcases List.mem_cons.1 h with rfl | h
    · exact ⟨_, List.mem_cons_self, hab⟩
    · obtain ⟨b, hb, hr⟩ := forall₂_mem t a h
      exact ⟨b, List.mem_cons_of_mem _ hb, hr⟩

/-- **At an enabled `wait_group n`, every job the record covers has landed**, for every record
agreeing with the state and every `n`: the groups `NStep.wait` drops are empty, so each job of the
record's matching groups is landed. -/
theorem NStep.wait_covered {r : AJobs} {s t : NAsync} {n : Nat} (h : NStep s (.op (.wait n)) t)
    (hr : r.Agree s) : ∀ k ∈ r.covered n, k ∈ s.landed := by
  obtain ⟨-, -, hg⟩ := hr
  cases h with
  | wait _ _ hw =>
    intro k hk
    simp only [AJobs.covered, List.mem_flatten] at hk
    obtain ⟨G, hG, hk⟩ := hk
    rw [hg.length_eq] at hG
    obtain ⟨g, hg', hGg⟩ := forall₂_mem (List.forall₂_take _ hg) G hG
    rcases hGg k hk with h | h
    · simp [hw g hg'] at h
    · exact h

/-- **Every job a valid recorded run's final `wait_group n` waits for landed earlier in the run**,
for every recorded run `ls` from `NAsync.init` followed by `wait_group n` and every `n`: each job
`k` of the record's `AJobs.covered n` (whose completion `asyncEvs` acquires at the wait) has a
landing label `.land k` in `ls` (where `asyncEvs` releases it). -/
theorem NRun.wait_landed {ls : List ALbl} {n : Nat} {N : NAsync}
    (h : NRun NAsync.init (ls ++ [.op (.wait n)]) N) :
    ∀ k ∈ (AJobs.after ⟨[], [], []⟩ ls).covered n, ALbl.land k ∈ ls := by
  generalize hL : ls ++ [ALbl.op (.wait n)] = L at h
  cases h with
  | nil => simp at hL
  | snoc hM hst =>
    obtain ⟨rfl, hl⟩ := List.append_inj' hL rfl
    simp only [List.cons.injEq, and_true] at hl
    subst hl
    intro k hk
    have hA := hM.agree (r := ⟨[], [], []⟩) ⟨rfl, by simp, .nil⟩
    have hk' := hst.wait_covered hA k hk
    rw [hM.landed] at hk'
    simp only [NAsync.init, List.nil_append, List.mem_filterMap] at hk'
    obtain ⟨l, hl, hlk⟩ := hk'
    cases l with
    | op => cases hlk
    | land j => cases hlk; exact hl

end MojoProof.Sem
