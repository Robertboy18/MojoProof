import MojoProof.Bridge.BulkInv

/-!
# The jobs of the bulk log

B8400, clause (c) of the reachable-state invariant of MojoProof/Bridge/BulkInv.lean: each logged
landing names the job that was issued, and the copies in flight are the log's issued jobs with no
landing, so `AGrid.jobAt` reads its job in range on every logged run.

* `Sem.AGrid.flight` (MojoProof/Bridge/AsyncBulk.lean): the jobs and copies of a thread's issues
  with no landing in the log, oldest first; `AGrid.jobAt` reads its jobs.
* `Sem.AGrid.InvJ`, for the contexts `c`: the log's issued jobs are `0, 1, ...` in order (`ids`),
  no job lands twice (`once`), each issue carries its thread's `who` (`who`), each landing of job
  `j` and copy `b` has a logged issue of that job and copy, by some thread `m`, at a position at
  most the landing's, and the trace's read at the landing's position and write at the next carry
  `m`'s `who` (`job`), and each thread's copies in flight are the copies of its `flight` (`fl`):
  so `(y.bulk n).length` is the number of jobs of thread `n` in flight in the log.
* `Sem.AGrid.LBStep.invJ`: **for every launch, contexts, choice of the elected lane and logged
  step** from a state meeting `Inv` and `InvJ`, the next state meets `InvJ`: a step that is no
  bulk landing appends issues numbered after the log's (`issueItems_ids`), whose copies are the
  ones it puts in flight at each thread (`own_issueItems`), and no landing; a bulk landing at
  index `i` lands the job at index `i` of its thread's `flight` (`flight_get`), which leaves the
  `flight` with that index erased (`erase_filter`), as the copies in flight.
* `Sem.AGrid.init_invJ`, `Sem.AGrid.init_jobAt`: so every state of every logged run from
  `AGrid.init` with the empty log meets `InvJ`, and each copy in flight at index `i` of thread `n`
  is the copy of a logged issue of job `jobAt ms n i` by `n`, a job with no landing yet.

Not here: the growth of the mbarrier phases and the order of each logged wait after the
complete-tx it observes (MojoProof/Bridge/BulkPhase.lean), and with them `Ok (cs.take i) cs[i]`
at the candidates of every logged state (MojoProof/Bridge/BulkOk.lean).
-/

namespace MojoProof.Sem

open Relation

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- The job of an issue; none for any other item. -/
def AItem.issued? : AItem → Option Nat
  | .issue _ j .. => some j
  | _ => none

/-- The job of a landing; none for any other item. -/
def AItem.landed? : AItem → Option Nat
  | .land _ j .. => some j
  | _ => none

/-- The number of issues is the number of issued jobs, for every log. -/
theorem nIssued_eq (ms : List AItem) : nIssued ms = (ms.filterMap AItem.issued?).length := by
  unfold nIssued
  induction ms with
  | nil => rfl
  | cons a ms ih => cases a <;> simp [List.filterMap_cons, AItem.issued?, ih]

/-- `filterMap` of a function that always gives `some` is `map`. -/
theorem fm_some {α β : Type} {f : α → Option β} {g : α → β} (h : ∀ a, f a = some (g a)) :
    ∀ l : List α, l.filterMap f = l.map g
  | [] => rfl
  | a :: l => by simp [h]

/-- Two items of a list whose images under `f` have no duplicate are one when `f` gives both the
same value. -/
theorem fm_inj {α β : Type} {f : α → Option β} :
    ∀ {l : List α} {a b : α} {j : β}, (l.filterMap f).Nodup → a ∈ l → b ∈ l → f a = some j →
      f b = some j → a = b
  | x :: l, a, b, j, hn, ha, hb, hfa, hfb => by
    cases hx : f x with
    | none =>
      simp only [List.filterMap_cons, hx] at hn
      have ha' : a ∈ l := by
        rcases List.mem_cons.1 ha with e | h
        · subst e; rw [hx] at hfa; cases hfa
        · exact h
      have hb' : b ∈ l := by
        rcases List.mem_cons.1 hb with e | h
        · subst e; rw [hx] at hfb; cases hfb
        · exact h
      exact fm_inj hn ha' hb' hfa hfb
    | some y =>
      simp only [List.filterMap_cons, hx] at hn
      obtain ⟨hy, hn⟩ := List.nodup_cons.1 hn
      rcases List.mem_cons.1 ha with ea | ha' <;> rcases List.mem_cons.1 hb with eb | hb'
      · rw [ea, eb]
      · subst ea
        rw [hx] at hfa
        cases hfa
        exact absurd (List.mem_filterMap.2 ⟨b, hb', hfb⟩) hy
      · subst eb
        rw [hx] at hfb
        cases hfb
        exact absurd (List.mem_filterMap.2 ⟨a, ha', hfa⟩) hy
      · exact fm_inj hn ha' hb' hfa hfb

/-- An item `own n` reads is an issue of thread `n`. -/
theorem own_eq {n : Nat} {it : AItem} {j : Nat} {b : BulkJob} (h : it.own n = some (j, b)) :
    ∃ p w, it = .issue p j n w b := by
  cases it with
  | issue p j' n' w b' =>
    simp only [AItem.own] at h
    split at h
    · cases h; subst_vars; exact ⟨p, w, rfl⟩
    · cases h
  | _ => cases h

/-- Each issue a step logs carries its thread's `who`, for every contexts, states and log. -/
theorem issueItems_who {y z : AGrid} {ms : List AItem} {it : AItem}
    (h : it ∈ issueItems c y z ms) : ∃ j n b, it = .issue y.og.g.mem.trace.length j n (c n).who b := by
  unfold issueItems at h
  simp only [List.mem_map] at h
  obtain ⟨⟨⟨n, b⟩, i⟩, -, rfl⟩ := h
  exact ⟨_, _, _, rfl⟩

/-- **The jobs a step issues are numbered after the log's**, for every contexts, states and
log. -/
theorem issueItems_ids (y z : AGrid) (ms : List AItem) :
    (issueItems c y z ms).filterMap AItem.issued? =
      (List.range (issueItems c y z ms).length).map (nIssued ms + ·) := by
  simp only [issueItems, List.filterMap_map, List.length_map, List.length_zipIdx]
  rw [fm_some (g := fun p => nIssued ms + p.2) (fun ⟨⟨_, _⟩, _⟩ => rfl),
    show (fun p : (Nat × BulkJob) × Nat => nIssued ms + p.2) = (nIssued ms + ·) ∘ Prod.snd from rfl,
    ← List.map_map, List.zipIdx_map_snd]
  simp only [List.range_eq_range']

/-- `flatMap` over `range s` of a list at `m` alone. -/
theorem flat_ite {β : Type} (D : Nat → List β) (m : Nat) :
    ∀ s, (List.range s).flatMap (fun n => if n = m then D n else []) = if m < s then D m else []
  | 0 => by simp
  | s + 1 => by
    rw [List.range_succ, List.flatMap_append, flat_ite D m s]
    by_cases h : m < s
    · simp [h, show s ≠ m by omega, show m < s + 1 by omega]
    · by_cases e : s = m
      · subst e; simp
      · simp [h, e, show ¬ m < s + 1 by omega]

/-- **The copies a step issues at thread `m` are the ones it puts in flight there**, for every
contexts, states and log: those past `y`'s at a thread of `z`'s grid, none past it. -/
theorem own_issueItems (y z : AGrid) (ms : List AItem) (m : Nat) :
    ((issueItems c y z ms).filterMap (AItem.own m)).map Prod.snd =
      if m < z.og.g.threads.size then (z.bulk m).drop (y.bulk m).length else [] := by
  simp only [issueItems, List.filterMap_map, List.map_filterMap]
  have h1 : ∀ l : List ((Nat × BulkJob) × Nat), l.filterMap (fun a =>
      Option.map Prod.snd ((AItem.own m ∘ fun x => match x with
        | ((n, b), i) => AItem.issue y.og.g.mem.trace.length (nIssued ms + i) n (c n).who b) a)) =
      (l.map Prod.fst).filterMap fun p => if p.1 = m then some p.2 else none := by
    intro l
    rw [List.filterMap_map]
    congr 1
    funext x
    obtain ⟨⟨n, b⟩, i⟩ := x
    simp only [Function.comp, AItem.own]
    split <;> rfl
  rw [h1, List.zipIdx_map_fst, List.filterMap_flatMap]
  have h2 : ∀ n, ((z.bulk n).drop (y.bulk n).length |>.map (n, ·)).filterMap
      (fun p : Nat × BulkJob => if p.1 = m then some p.2 else none) =
      if n = m then (z.bulk n).drop (y.bulk n).length else [] := by
    intro n
    rw [List.filterMap_map]
    by_cases e : n = m
    · simp [e, Function.comp]
    · simp [e, Function.comp]
  simp only [h2]
  exact flat_ite _ m _

/-- `filterMap` of a function whose values the other's are is a sublist of the other's. -/
theorem fm_sub {α β : Type} {f g : α → Option β} (h : ∀ a b, f a = some b → g a = some b) :
    ∀ l : List α, (l.filterMap f).Sublist (l.filterMap g)
  | [] => .slnil
  | a :: l => by
    rw [List.filterMap_cons, List.filterMap_cons]
    cases hf : f a with
    | none =>
      cases hg : g a with
      | none => exact fm_sub h l
      | some _ => exact (fm_sub h l).cons _
    | some b =>
      rw [h a b hf]
      exact (fm_sub h l).cons_cons _

/-- The jobs of thread `n`'s copies in flight are issued jobs. -/
theorem flight_sub (ms : List AItem) (n : Nat) :
    ((flight ms n).map Prod.fst).Sublist (ms.filterMap AItem.issued?) := by
  unfold flight
  refine ((List.filter_sublist).map _).trans ?_
  rw [List.map_filterMap]
  refine fm_sub (fun it j h => ?_) ms
  obtain ⟨⟨k, b⟩, ho, rfl⟩ := Option.map_eq_some_iff.1 h
  obtain ⟨p, w, rfl⟩ := own_eq ho
  rfl

/-- The element at index `i` of a list whose second components are `B`, where `B` has `b` at
`i`: its first component at `i` and `b`. -/
theorem flight_get {l : List (Nat × BulkJob)} {B : List BulkJob} {i : Nat} {b : BulkJob}
    (hl : l.map Prod.snd = B) (hb : B[i]? = some b) :
    l[i]? = some ((l.map Prod.fst).getD i 0, b) := by
  subst hl
  rw [List.getElem?_map] at hb
  cases e : l[i]? with
  | none => rw [e] at hb; cases hb
  | some p =>
    rw [e] at hb
    cases hb
    rw [List.getD_eq_getElem?_getD, List.getElem?_map, e]
    rfl

/-- Filtering out the job at index `i` of a list with no duplicate job erases index `i`. -/
theorem erase_filter : ∀ {l : List (Nat × BulkJob)} {i j : Nat} {b : BulkJob},
    (l.map Prod.fst).Nodup → l[i]? = some (j, b) →
      (l.filter fun p => p.1 != j).map Prod.snd = (l.map Prod.snd).eraseIdx i
  | [], _, _, _, _, h => by cases h
  | (j', b') :: t, 0, j, b, hn, h => by
    simp only [List.getElem?_cons_zero, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    have hn' := List.nodup_cons.1 hn
    have : t.filter (fun p => p.1 != j') = t := List.filter_eq_self.2 fun p hp => by
      have : p.1 ≠ j' := fun e => hn'.1 (List.mem_map.2 ⟨p, hp, e⟩)
      simpa using this
    simp [this]
  | (j', b') :: t, i + 1, j, b, hn, h => by
    simp only [List.getElem?_cons_succ] at h
    have hn' := List.nodup_cons.1 hn
    have hj : j' ≠ j := fun e => hn'.1 (e ▸ List.mem_map.2 ⟨_, List.mem_of_getElem? h, rfl⟩)
    simp [hj, erase_filter hn'.2 h]

/-- The landings of `ms` followed by one more landing of job `j`. -/
theorem landed_snoc (ms : List AItem) (q j k ph : Nat) (b : BulkJob) :
    landed (ms ++ [.land q j b ph]) k = (landed ms k || j == k) := by
  simp [landed, List.any_append]

/-- **A bulk landing of job `j` leaves each thread's `flight` with job `j` filtered out**, for
every log. -/
theorem flight_snoc (ms : List AItem) (q j ph m : Nat) (b : BulkJob) :
    flight (ms ++ [.land q j b ph]) m = (flight ms m).filter fun p => p.1 != j := by
  unfold flight
  rw [List.filterMap_append, show [AItem.land q j b ph].filterMap (AItem.own m) = [] from rfl,
    List.append_nil, List.filter_filter]
  apply List.filter_congr
  intro p _
  rw [landed_snoc]
  by_cases e : p.1 = j
  · rw [e]; simp
  · have e' : j ≠ p.1 := Ne.symm e
    rw [beq_false_of_ne e', bne_iff_ne.2 e]
    cases landed ms p.1 <;> rfl

/-- The landings of `ms` followed by items with no landing. -/
theorem landed_keep {ms I : List AItem} (hI : ∀ it ∈ I, it.landed? = none) (k : Nat) :
    landed (ms ++ I) k = landed ms k := by
  unfold landed
  rw [List.any_append]
  have hz : ∀ f : AItem → Bool, (∀ it ∈ I, f it = false) → I.any f = false :=
    fun f h => List.any_eq_false.2 fun it hit => by simp [h it hit]
  rw [hz _ (fun it hit => ?_), Bool.or_false]
  have := hI it hit
  cases it <;> simp_all [AItem.landed?]

/-- A landed job of `ms` is the job of a landing of `ms`. -/
theorem landed_mem {ms : List AItem} {k : Nat} (h : landed ms k = true) :
    ∃ q b ph, AItem.land q k b ph ∈ ms := by
  obtain ⟨it, hit, he⟩ := List.any_eq_true.1 h
  cases it with
  | land q j b ph => simp only [beq_iff_eq] at he; subst he; exact ⟨q, b, ph, hit⟩
  | _ => simp at he

/-- The job clauses of the reachable-state invariant of a logged state `x`, for contexts `c`:
the issued jobs are `0, 1, ...` in log order, no job lands twice, each issue carries its thread's
`who`, each landing of job `j` and copy `b` has a logged issue of `j` and `b` by a thread `m` at
a position at most the landing's, with `m`'s `who` on the trace's read at the landing's position
and write at the next, and the copies in flight at each thread are those of its `flight`. -/
structure InvJ (c : Nat → Ctx) (x : AGrid × List AItem) : Prop where
  /-- `InvJ` from its clauses. -/
  mk ::
  /-- The issued jobs are `0, 1, ...`, in log order. -/
  ids : x.2.filterMap AItem.issued? = List.range (nIssued x.2)
  /-- No job lands twice. -/
  once : (x.2.filterMap AItem.landed?).Nodup
  /-- Each issue carries its thread's `who`. -/
  who : ∀ p j m w b, AItem.issue p j m w b ∈ x.2 → w = (c m).who
  /-- Each landing's job and copy are a logged issue's, before it, on its accesses. -/
  job : ∀ q j b ph, AItem.land q j b ph ∈ x.2 → ∃ p m, AItem.issue p j m (c m).who b ∈ x.2 ∧
    p ≤ q ∧ x.1.og.g.mem.trace.reverse[q]? =
      some (.access ⟨(c m).who, b.src, b.size, false, none, false⟩) ∧
    x.1.og.g.mem.trace.reverse[q + 1]? =
      some (.access ⟨(c m).who, b.dst, b.size, true, none, false⟩)
  /-- Each thread's copies in flight are those of its `flight`. -/
  fl : ∀ n, (flight x.2 n).map Prod.snd = x.1.bulk n

/-- A landed job of a log meeting `InvJ` is an issued job, below the number of issues. -/
theorem InvJ.landed_lt {x : AGrid × List AItem} (hj : InvJ c x) {k : Nat}
    (h : landed x.2 k = true) : k < nIssued x.2 := by
  obtain ⟨q, b, ph, hl⟩ := landed_mem h
  obtain ⟨p, m, hi, -⟩ := hj.job q k b ph hl
  have : k ∈ x.2.filterMap AItem.issued? := List.mem_filterMap.2 ⟨_, hi, rfl⟩
  rw [hj.ids] at this
  exact List.mem_range.1 this

/-- **Every logged step from a state meeting `Inv` and `InvJ` keeps `InvJ`**, for every launch,
contexts, choice of the elected lane and logged states: a step that is no bulk landing logs issues
of fresh jobs (`issueItems_ids`) of the copies it puts in flight (`own_issueItems`) and no
landing; a bulk landing lands the job of its thread's `flight` at its index (`flight_get`), which
the `flight` and the copies in flight both lose (`flight_snoc`, `erase_filter`). -/
theorem LBStep.invJ {x x' : AGrid × List AItem} (h : LBStep L c pick x x') (hx : Inv x)
    (hj : InvJ c x) : InvJ c x' := by
  cases h with
  | @keep y z ms hs hn =>
    obtain ⟨E, hE⟩ := hs.trace
    obtain ⟨hsz, hg⟩ := hs.bulk_grow hn
    have hIl : ∀ it ∈ issueItems c y z ms, it.landed? = none := fun it hit => by
      obtain ⟨_, _, _, rfl⟩ := issueItems_who hit; rfl
    have hWl : ∀ it ∈ waitItems c y z, it.landed? = none := fun it hit => by
      obtain ⟨_, _, _, rfl⟩ := waitItems_wait hit; rfl
    have hWi : (waitItems c y z).filterMap AItem.issued? = [] :=
      List.filterMap_eq_nil_iff.2 fun it hit => by obtain ⟨_, _, _, rfl⟩ := waitItems_wait hit; rfl
    have hWo : ∀ m, (waitItems c y z).filterMap (AItem.own m) = [] := fun m =>
      List.filterMap_eq_nil_iff.2 fun it hit => by obtain ⟨_, _, _, rfl⟩ := waitItems_wait hit; rfl
    have hlk : ∀ k, landed (ms ++ issueItems c y z ms ++ waitItems c y z) k = landed ms k :=
      fun k => by rw [landed_keep hWl, landed_keep hIl]
    have hids0 : ms.filterMap AItem.issued? = List.range (nIssued ms) := hj.ids
    have hids : (ms ++ issueItems c y z ms ++ waitItems c y z).filterMap AItem.issued? =
        List.range (nIssued ms + (issueItems c y z ms).length) := by
      rw [List.filterMap_append, List.filterMap_append, hWi, issueItems_ids, hids0,
        List.append_nil, List.range_add]
    have sub : ∀ {it}, it ∈ ms → it ∈ ms ++ issueItems c y z ms ++ waitItems c y z :=
      fun hit => List.mem_append_left _ (List.mem_append_left _ hit)
    refine ⟨?_, ?_, fun p j m w b hit => ?_, fun q j b ph hit => ?_, fun m => ?_⟩
    · dsimp only
      rw [hids, nIssued_eq (ms ++ issueItems c y z ms ++ waitItems c y z), hids,
        List.length_range]
    · dsimp only
      rw [List.filterMap_append, List.filterMap_append,
        List.filterMap_eq_nil_iff.2 hIl, List.filterMap_eq_nil_iff.2 hWl]
      simpa using hj.once
    · rcases List.mem_append.1 hit with hit | hit
      · rcases List.mem_append.1 hit with hit | hit
        · exact hj.who p j m w b hit
        · obtain ⟨_, _, _, he⟩ := issueItems_who hit; cases he; rfl
      · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
    · rcases List.mem_append.1 hit with hit | hit
      · rcases List.mem_append.1 hit with hit | hit
        · obtain ⟨p, m, hi, hp, h1, h2⟩ := hj.job q j b ph hit
          dsimp only
          rw [hE]
          exact ⟨p, m, sub hi, hp, acc_grow h1 h2⟩
        · obtain ⟨_, _, _, he⟩ := issueItems_who hit; cases he
      · obtain ⟨_, _, _, he⟩ := waitItems_wait hit; cases he
    · dsimp only
      obtain ⟨F, hF, hFn⟩ := hg m
      have hnew : ((issueItems c y z ms).filterMap (AItem.own m)).filter
          (fun p => !landed ms p.1) = (issueItems c y z ms).filterMap (AItem.own m) := by
        refine List.filter_eq_self.2 fun ⟨k, b⟩ hp => ?_
        obtain ⟨it, hit, ho⟩ := List.mem_filterMap.1 hp
        obtain ⟨p, w, rfl⟩ := own_eq ho
        have hk : k ∈ (issueItems c y z ms).filterMap AItem.issued? :=
          List.mem_filterMap.2 ⟨_, hit, rfl⟩
        rw [issueItems_ids] at hk
        obtain ⟨i, -, rfl⟩ := List.mem_map.1 hk
        cases e : landed ms (nIssued ms + i)
        · rfl
        · have := hj.landed_lt e; dsimp only at this; omega
      unfold flight
      rw [List.filterMap_append, List.filterMap_append, hWo, List.append_nil, List.filter_append,
        List.map_append]
      simp only [hlk]
      rw [hnew, own_issueItems, hF]
      have hfl := hj.fl m
      unfold flight at hfl
      rw [hfl]
      split
      · rw [List.drop_left]
      · rename_i hm
        have : F = [] := by
          by_contra e; have := hFn e; rw [← hsz] at this; exact hm this
        simp [this]
  | @bulk y z ms n i b hb hl =>
    obtain ⟨b', og, hb', hm, rfl⟩ := landBulk_eq hl
    rw [hb] at hb'
    cases hb'
    obtain ⟨hth, htr⟩ := bulkMem_trace hm
    have hfl' : ∀ m, (flight ms m).map Prod.snd = y.bulk m := hj.fl
    have hids0 : ms.filterMap AItem.issued? = List.range (nIssued ms) := hj.ids
    have hnodup : (ms.filterMap AItem.issued?).Nodup := by rw [hids0]; exact List.nodup_range
    have hg : (flight ms n)[i]? = some (jobAt ms n i, b) := flight_get (hfl' n) hb
    have hfj : (jobAt ms n i, b) ∈ flight ms n := List.mem_of_getElem? hg
    obtain ⟨hfm, hfl⟩ := List.mem_filter.1 hfj
    obtain ⟨it, hit, ho⟩ := List.mem_filterMap.1 hfm
    obtain ⟨p, w, rfl⟩ := own_eq ho
    have hw := hj.who _ _ _ _ _ hit
    subst hw
    have sub : ∀ {it}, it ∈ ms → it ∈ ms ++ [AItem.land y.og.g.mem.trace.length (jobAt ms n i) b
        (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)] :=
      fun hit => List.mem_append_left _ hit
    have hnl : landed ms (jobAt ms n i) = false := by simpa using hfl
    refine ⟨?_, ?_, fun p' j m w b₀ hit' => ?_, fun q j b₀ ph hit' => ?_, fun m => ?_⟩
    · dsimp only
      rw [nIssued_eq, List.filterMap_append, show [AItem.land y.og.g.mem.trace.length
        (jobAt ms n i) b (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)].filterMap
        AItem.issued? = [] from rfl, List.append_nil, hj.ids, List.length_range, nIssued_eq]
    · dsimp only
      rw [List.filterMap_append]
      refine List.nodup_append.2 ⟨hj.once, List.nodup_singleton _, fun a ha b₁ hb₁ => ?_⟩
      simp only [AItem.landed?, List.filterMap_cons, List.filterMap_nil, List.mem_singleton] at hb₁
      subst hb₁
      rintro rfl
      obtain ⟨it', hit', he⟩ := List.mem_filterMap.1 ha
      cases it' with
      | land q j b₂ ph =>
        cases he
        have : landed ms (jobAt ms n i) = true := List.any_eq_true.2 ⟨_, hit', by simp⟩
        rw [hnl] at this; cases this
      | _ => cases he
    · rcases List.mem_append.1 hit' with hit' | hit'
      · exact hj.who p' j m w b₀ hit'
      · simp at hit'
    · rcases List.mem_append.1 hit' with hit' | hit'
      · obtain ⟨p', m, hi, hp, h1, h2⟩ := hj.job q j b₀ ph hit'
        dsimp only
        rw [htr]
        exact ⟨p', m, sub hi, hp, acc_grow (E := [_, _]) h1 h2⟩
      · rw [List.mem_singleton] at hit'
        cases hit'
        refine ⟨p, n, sub hit, hx.pos _ hit, ?_, ?_⟩ <;> simp [htr]
    · dsimp only
      rw [flight_snoc]
      have hnd : ((flight ms m).map Prod.fst).Nodup := hnodup.sublist (flight_sub ms m)
      by_cases e : m = n
      · subst e
        simp only [ite_true]
        rw [erase_filter hnd hg, hfl']
      · simp only [e, ite_false]
        rw [← hfl' m]
        congr 1
        refine List.filter_eq_self.2 fun ⟨k, b₀⟩ hp => ?_
        obtain ⟨hfm', -⟩ := List.mem_filter.1 hp
        obtain ⟨it', hit', ho'⟩ := List.mem_filterMap.1 hfm'
        obtain ⟨p', w', rfl⟩ := own_eq ho'
        cases ek : (k == jobAt ms n i)
        · simpa using ek
        · simp only [beq_iff_eq] at ek
          subst ek
          have := fm_inj (f := AItem.issued?) hnodup hit' hit rfl rfl
          cases this
          exact absurd rfl e

/-- **Every state of every logged run from `AGrid.init` with the empty log meets `InvJ`**, for
every launch, contexts, choice of the elected lane, grid and objects (`LBStep.invJ`,
`init_inv`). -/
theorem init_invJ {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') : InvJ c x' := by
  induction h with
  | refl =>
    exact ⟨rfl, List.nodup_nil, fun _ _ _ _ _ h => absurd h List.not_mem_nil,
      fun _ _ _ _ h => absurd h List.not_mem_nil, fun _ => rfl⟩
  | tail hab hs ih => exact hs.invJ (init_inv hab) ih

/-- **Each copy in flight on a logged run is the copy of a logged issue of the job `jobAt` reads,
by its thread, with no landing yet**, for every launch, contexts, choice of the elected lane,
grid, objects and state of every logged run from `AGrid.init` with the empty log, thread `n` and
index `i`: so `jobAt` is never read out of range there. -/
theorem init_jobAt {x : OGrid} {x' : AGrid × List AItem}
    (h : ReflTransGen (LBStep L c pick) (init x, []) x') {n i : Nat} {b : BulkJob}
    (hb : (x'.1.bulk n)[i]? = some b) :
    (∃ p, AItem.issue p (jobAt x'.2 n i) n (c n).who b ∈ x'.2) ∧
      landed x'.2 (jobAt x'.2 n i) = false := by
  have hj := init_invJ h
  have hg : (flight x'.2 n)[i]? = some (jobAt x'.2 n i, b) := flight_get (hj.fl n) hb
  obtain ⟨hfm, hfl⟩ := List.mem_filter.1 (List.mem_of_getElem? hg)
  obtain ⟨it, hit, ho⟩ := List.mem_filterMap.1 hfm
  obtain ⟨p, w, rfl⟩ := own_eq ho
  have hw := hj.who _ _ _ _ _ hit
  subst hw
  exact ⟨⟨p, hit⟩, by simpa using hfl⟩

end AGrid

end MojoProof.Sem
