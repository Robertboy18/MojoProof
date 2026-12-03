import MojoProof.Sem.Thread

/-! # The control rule's graph lemmas

Lemmas about the control rule's graph functions of `MojoProof.Sem.Thread` (`predsOf`, `reachBack`,
`depsIn`, `cycleOf`, `cutCycles`, `ctrlScan`), each for every graph; a path is
`Relation.ReflTransGen` or `Relation.TransGen` of the successor relation
`fun u v => v ∈ succ.getD u []`. From them: `ctrlScan`'s flag implies a condition
(`ctrlScan_flag`), so a block with no condition is in no cycle with several entries
(`Func.irreducible_of_ctrlDeps`), and a thread whose frames' blocks have no condition is refused no
release (`Thread.irreducibleAt_eq_none`). For the iteration theorem's plan (docs/proofs/safe.md,
aligned barriers), which this module does not prove: `predsOf` lists exactly the predecessors
(`mem_predsOf_iff`), `reachBack` marks exactly the blocks that reach a start (`reachBack_path`,
`reachBack_of_path`), a block of a cycle reaches its block and is reached from it (`cycleOf_mem`)
and every such block is marked (`mem_cycleOf`), a path of a cut graph to a block of the graph is a
path of the graph (`cutCycles_path`), and a path of the graph that enters no entry is one of the
cut graph (`path_cutCycles`). -/

namespace MojoProof.Sem

open LLVM


/-- **An invariant of a `for` loop in `Id`**: if `P` holds of the initial state `b` and every step
of `f` over an element of `l` from a state satisfying `P` gives (by `done` or `yield`) a state
satisfying `P`, then `P` holds of the final state, for every list `l`, state type and step `f`. -/
theorem forIn_id_inv {α β : Type} (P : β → Prop) (l : List α) (b : β)
    (f : α → β → Id (ForInStep β)) (h0 : P b)
    (hf : ∀ a ∈ l, ∀ b, P b → ∀ c, (f a b).run = .done c ∨ (f a b).run = .yield c → P c) :
    P (forIn l b f).run := by
  induction l generalizing b with
  | nil => simpa using h0
  | cons a l ih =>
    rw [List.forIn_cons]
    rcases hs : (f a b).run with c | c
    · have := hf a (by simp) b h0 c (.inl hs)
      simp only [Id.run_bind, hs]
      exact this
    · have := hf a (by simp) b h0 c (.inr hs)
      simp only [Id.run_bind, hs]
      exact ih c this fun a' ha' => hf a' (by simp [ha'])

/-- The entry at `x` of an array of lists after `Array.modify` at `j` by `g`: `g` of the old entry
when `j = x` and `x` is in bounds, otherwise the old entry (`[]` out of bounds). -/
theorem getD_modify (a : Array (List Nat)) (j x : Nat) (g : List Nat → List Nat) :
    (a.modify j g).getD x [] = if j = x ∧ x < a.size then g (a.getD x []) else a.getD x [] := by
  simp only [Array.getD_eq_getD_getElem?, Array.getElem?_modify]
  by_cases hj : j = x
  · subst hj
    by_cases hx : j < a.size
    · simp [hx]
    · simp [hx]
  · simp [hj]

/-- A position whose entry in `succ` has an element is in bounds. -/
theorem lt_of_mem_getD {succ : Array (List Nat)} {a t : Nat} (h : t ∈ succ.getD a []) :
    a < succ.size := by
  by_contra hn
  simp [Array.getD_eq_getD_getElem?, Array.getElem?_eq_none (Nat.le_of_not_lt hn)] at h

/-- `predsOf` as two folds, for every graph `succ`: from `Array.replicate succ.size []`, for each
position `i` in order and each `j` in `succ`'s entry at `i`, `i` consed onto the entry at `j`. -/
theorem predsOf_eq_foldl (succ : Array (List Nat)) :
    predsOf succ = (List.range' 0 succ.size).foldl (fun pr i =>
      (succ.getD i []).foldl (fun pr j => pr.modify j (i :: ·)) pr)
        (Array.replicate succ.size []) := by
  unfold predsOf
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', List.forIn_pure_yield_eq_foldl, bind_pure,
    pure_bind, Id.run_pure]
  congr 1
  simp

/-- `predsOf`'s inner fold, for every `i`, list `ys`, array `pr` and positions `x`, `q`: `q` is in
the entry at `x` after it exactly when `q` is `i`, `x` is in `ys` and in bounds, or `q` was in the
entry at `x` before. -/
theorem mem_foldl_modify (i : Nat) (ys : List Nat) (pr : Array (List Nat)) (x q : Nat) :
    q ∈ (ys.foldl (fun pr j => pr.modify j (i :: ·)) pr).getD x [] ↔
      (q = i ∧ x ∈ ys ∧ x < pr.size) ∨ q ∈ pr.getD x [] := by
  induction ys generalizing pr with
  | nil => simp
  | cons y ys ih =>
    rw [List.foldl_cons, ih, Array.size_modify, getD_modify]
    by_cases hy : y = x
    · subst hy
      by_cases hx : y < pr.size
      · simp [hx]
        tauto
      · simp [hx]
    · simp [hy]
      constructor
      · rintro (⟨h1, h2, h3⟩ | h) <;> tauto
      · rintro (⟨h1, (h2 | h2), h3⟩ | h) <;> tauto

/-- `predsOf`'s inner fold keeps the array's size, for every `i`, list `ys` and array `pr`. -/
theorem size_foldl_modify (i : Nat) (ys : List Nat) (pr : Array (List Nat)) :
    (ys.foldl (fun pr j => pr.modify j (i :: ·)) pr).size = pr.size := by
  induction ys generalizing pr with
  | nil => rfl
  | cons y ys ih => rw [List.foldl_cons, ih, Array.size_modify]

/-- `predsOf`'s outer fold over the positions `l`, for every graph `succ`, array `pr` and
positions `x`, `q`: `q` is in the entry at `x` after it exactly when `q` is in `l`, `x` is in
`succ`'s entry at `q` and in bounds, or `q` was in the entry at `x` before. -/
theorem mem_foldl_preds (succ : Array (List Nat)) (l : List Nat) (pr : Array (List Nat))
    (x q : Nat) :
    q ∈ (l.foldl (fun pr i => (succ.getD i []).foldl (fun pr j => pr.modify j (i :: ·)) pr)
      pr).getD x [] ↔ (q ∈ l ∧ x ∈ succ.getD q [] ∧ x < pr.size) ∨ q ∈ pr.getD x [] := by
  induction l generalizing pr with
  | nil => simp
  | cons i l ih =>
    rw [List.foldl_cons, ih, size_foldl_modify, mem_foldl_modify, List.mem_cons]
    constructor
    · rintro (⟨h1, h2, h3⟩ | ⟨rfl, h2, h3⟩ | h)
      · exact .inl ⟨.inr h1, h2, h3⟩
      · exact .inl ⟨.inl rfl, h2, h3⟩
      · exact .inr h
    · rintro (⟨rfl | h1, h2, h3⟩ | h)
      · exact .inr (.inl ⟨rfl, h2, h3⟩)
      · exact .inl ⟨h1, h2, h3⟩
      · exact .inr (.inr h)

/-- **`predsOf` lists exactly the predecessors**, for every graph `succ` (successors by position)
and positions `p`, `x`: `p` is in `predsOf succ`'s entry at `x` if and only if `x` is in `succ`'s
entry at `p` and is a position of `succ` (a successor out of bounds has no entry). -/
theorem mem_predsOf_iff (succ : Array (List Nat)) (p x : Nat) :
    p ∈ (predsOf succ).getD x [] ↔ x ∈ succ.getD p [] ∧ x < succ.size := by
  rw [predsOf_eq_foldl, mem_foldl_preds, Array.size_replicate]
  simp only [List.mem_range'_1, Nat.zero_add, Nat.zero_le, true_and]
  constructor
  · rintro (⟨-, h⟩ | h)
    · exact h
    · simp only [Array.getD_eq_getD_getElem?, Array.getElem?_replicate] at h
      split at h <;> simp at h
  · intro h
    exact .inl ⟨lt_of_mem_getD h.1, h⟩

/-- A position of `a.setIfInBounds i true` reads `true` only if it is `i` or read `true` in `a`. -/
theorem getD_setIfInBounds_true {a : Array Bool} {i x : Nat}
    (h : (a.setIfInBounds i true).getD x false = true) : i = x ∨ a.getD x false = true := by
  simp only [Array.getD_eq_getD_getElem?, Array.getElem?_setIfInBounds] at h ⊢
  split at h
  · exact .inl ‹_›
  · exact .inr h

/-- A position reads `true` after setting each position of `l` to `true` (`setIfInBounds`, in order)
only if it is in `l` or read `true` before. -/
theorem foldl_setIfInBounds_true {l : List Nat} {a : Array Bool} {x : Nat}
    (h : (l.foldl (fun a i => a.setIfInBounds i true) a).getD x false = true) :
    x ∈ l ∨ a.getD x false = true := by
  induction l generalizing a with
  | nil => exact .inr h
  | cons i l ih =>
    rcases ih h with h | h
    · exact .inl (List.mem_cons_of_mem _ h)
    · rcases getD_setIfInBounds_true h with rfl | h
      · exact .inl List.mem_cons_self
      · exact .inr h

/-- **What `reachBack` marks reaches a start**, for every predecessor array `preds`, bound `nb`,
start list `starts` and avoided block `avoid`: if block `x` is marked, then `x` is related to some
start `s` other than `avoid` by `Relation.ReflTransGen` of the relation `u ~ v` (`u` is not
`avoid` and is in `preds`'s entry at `v`); when `preds` is `predsOf succ`, a path from `x` to `s`
along `succ` (`mem_predsOf_iff`). -/
theorem reachBack_path {preds : Array (List Nat)} {nb : Nat} {starts : List Nat}
    {avoid : Option Nat} {x : Nat} (h : (reachBack preds nb starts avoid).getD x false = true) :
    ∃ s ∈ starts, some s ≠ avoid ∧
      Relation.ReflTransGen (fun u v => some u ≠ avoid ∧ u ∈ preds.getD v []) x s := by
  unfold reachBack at h
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', Id.run_bind, Id.run_pure] at h
  let Q (y : Nat) : Prop := ∃ s ∈ starts, some s ≠ avoid ∧
      Relation.ReflTransGen (fun u v => some u ≠ avoid ∧ u ∈ preds.getD v []) y s
  let P (st : Array Bool × List Nat) : Prop :=
    (∀ y, st.1.getD y false = true → Q y) ∧ ∀ y ∈ st.2, Q y
  have hs : ∀ y ∈ starts.filter (some · != avoid), Q y := by
    intro y hy
    simp only [List.mem_filter, bne_iff_ne, ne_eq] at hy
    exact ⟨y, hy.1, hy.2, .refl⟩
  refine (forIn_id_inv P _ _ _ ⟨fun y hy => ?_, hs⟩ ?_).1 x h
  · rcases foldl_setIfInBounds_true hy with hy | hy
    · exact hs y hy
    · simp only [Array.getD_eq_getD_getElem?, Array.getElem?_replicate] at hy
      split at hy <;> simp at hy
  · rintro - - ⟨seen, todo⟩ ⟨hseen, htodo⟩ c hc
    cases todo with
    | nil =>
      simp only [Id.run_pure, ForInStep.done.injEq, reduceCtorEq, or_false] at hc
      subst hc
      exact ⟨hseen, htodo⟩
    | cons y rest =>
      simp only [Id.run_bind, Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      have hy := htodo y List.mem_cons_self
      refine forIn_id_inv P _ _ _ ⟨hseen, fun z hz => htodo z (List.mem_cons_of_mem _ hz)⟩ ?_
      rintro p hp ⟨seen, todo⟩ ⟨hseen, htodo⟩ c hc
      have hq : some p ≠ avoid → Q p := by
        intro hpa
        obtain ⟨s, hs, hsa, hr⟩ := hy
        exact ⟨s, hs, hsa, .head ⟨hpa, hp⟩ hr⟩
      split at hc
      · rename_i hcond
        simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
        subst hc
        simp only [Bool.and_eq_true, bne_iff_ne, ne_eq, Bool.not_eq_true'] at hcond
        refine ⟨fun z hz => ?_, ?_⟩
        · rcases getD_setIfInBounds_true hz with rfl | hz
          · exact hq hcond.1
          · exact hseen z hz
        · rintro z (_ | ⟨_, hz⟩)
          · exact hq hcond.1
          · exact htodo z hz
      · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
        subst hc
        exact ⟨hseen, htodo⟩

/-- **A cycle through `b0` leaves every set at an edge**, for every graph `succ` and predicate
`e`: if `b0` reaches itself in one or more edges (`Relation.TransGen` of the successor relation),
there is an edge `a -> t` of `succ` from `b0` or a block where `e` holds, to `b0` or a block where
`e` does not hold. -/
theorem cycle_edge {succ : Array (List Nat)} {b0 : Nat} (e : Nat → Bool)
    (h : Relation.TransGen (fun u v => v ∈ succ.getD u []) b0 b0) :
    ∃ a, a < succ.size ∧ (a == b0 || e a) = true ∧
      ∃ t, t ∈ succ.getD a [] ∧ (t == b0 || !e t) = true := by
  suffices ∀ x, Relation.TransGen (fun u v => v ∈ succ.getD u []) x b0 →
      (x == b0 || e x) = true → ∃ a, a < succ.size ∧ (a == b0 || e a) = true ∧
        ∃ t, t ∈ succ.getD a [] ∧ (t == b0 || !e t) = true from this b0 h (by simp)
  intro x hx
  induction hx using Relation.TransGen.head_induction_on with
  | single hxy => exact fun hx => ⟨_, lt_of_mem_getD hxy, hx, b0, hxy, by simp⟩
  | head hxy _ ih =>
    rename_i y _
    intro hx
    by_cases hy : (y == b0 || !e y) = true
    · exact ⟨_, lt_of_mem_getD hxy, hx, y, hxy, hy⟩
    · apply ih
      cases hb : e y <;> simp_all

/-- `forIn_id_inv` with the first step's premise apart: if the first step of `f` over `a` from `b`
gives a state satisfying `P`, and every step over an element of `l` keeps `P`, then `P` holds of
the final state of the loop over `a :: l`, whether or not `P` holds of `b`. -/
theorem forIn_id_inv_cons {α β : Type} (P : β → Prop) (a : α) (l : List α) (b : β)
    (f : α → β → Id (ForInStep β))
    (h1 : ∀ c, (f a b).run = .done c ∨ (f a b).run = .yield c → P c)
    (hf : ∀ a ∈ l, ∀ b, P b → ∀ c, (f a b).run = .done c ∨ (f a b).run = .yield c → P c) :
    P (forIn (a :: l) b f).run := by
  rw [List.forIn_cons]
  rcases hs : (f a b).run with c | c
  · simp only [Id.run_bind, hs]
    exact h1 c (.inl hs)
  · simp only [Id.run_bind, hs]
    exact forIn_id_inv P l c f (h1 c (.inr hs)) hf

/-- Every position of `Array.replicate n false` reads `false`. -/
theorem getD_replicate_false {n x : Nat} : (Array.replicate n false).getD x false = false := by
  simp only [Array.getD_eq_getD_getElem?, Array.getElem?_replicate]
  split <;> rfl

/-- `depsIn`'s inner loop over a nonempty list from an array of `false`s ends with a nonempty output
list: its first element is unmarked and is added. -/
theorem depsIn_inner {l : List Nat} (hl : l ≠ []) {n : Nat} (todo out : List Nat) :
    (forIn l (Array.replicate n false, todo, out)
      fun a (st : Array Bool × List Nat × List Nat) =>
        if (!st.1.getD a false) = true then
          pure (ForInStep.yield (st.1.setIfInBounds a true, a :: st.2.1, a :: st.2.2))
        else pure (ForInStep.yield (st.1, st.2.1, st.2.2)) : Id _).run.2.2 ≠ [] := by
  obtain ⟨a, l, rfl⟩ := List.exists_cons_of_ne_nil hl
  refine forIn_id_inv_cons (fun (st : Array Bool × List Nat × List Nat) => st.2.2 ≠ [])
    _ _ _ _ ?_ ?_
  · intro c hc
    simp only [getD_replicate_false, Bool.not_false, ↓reduceIte, Id.run_pure, reduceCtorEq,
      false_or, ForInStep.yield.injEq] at hc
    subst hc
    simp
  · intro a _ st hst c hc
    split at hc
    · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      simp
    · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      exact hst

/-- **A block in a cycle has a control dependence**, for every graph `succ` and block `b0`: if `b0`
reaches itself in one or more edges (`Relation.TransGen` of the successor relation
`fun u v => v ∈ succ.getD u []`), then `depsIn succ b0` is not empty (the cycle has an edge from
`b0` or a block from which an exit is reachable without `b0`, to `b0` or a block from which none
is, `cycle_edge`, and `depsIn`'s first pass adds its source). -/
theorem depsIn_ne_nil {succ : Array (List Nat)} {b0 : Nat}
    (h : Relation.TransGen (fun u v => v ∈ succ.getD u []) b0 b0) : depsIn succ b0 ≠ [] := by
  unfold depsIn
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', Id.run_bind, Id.run_pure]
  rw [show [:succ.size + 2].size = succ.size + 1 + 1 by simp, List.range'_succ]
  refine forIn_id_inv_cons (fun (st : Array Bool × List Nat × List Nat) => st.2.2 ≠ [])
    _ _ _ _ ?_ ?_
  · intro c hc
    simp only [Id.run_bind, Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
    subst hc
    refine depsIn_inner ?_ _ _
    refine (fun ⟨a, ha⟩ => List.ne_nil_of_mem ha : (∃ a, a ∈ _) → _ ≠ []) ?_
    simp only [List.mem_filter, List.mem_range, Bool.and_eq_true, List.any_eq_true]
    exact cycle_edge _ h
  · rintro - - ⟨seen, todo, out⟩ hst c hc
    cases todo with
    | nil =>
      simp only [Id.run_pure, ForInStep.done.injEq, reduceCtorEq, or_false] at hc
      subst hc
      exact hst
    | cons y rest =>
      simp only [Id.run_bind, Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      refine forIn_id_inv (fun (st : Array Bool × List Nat × List Nat) => st.2.2 ≠ []) _ _ _ hst ?_
      intro a _ st hst c hc
      split at hc
      · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
        subst hc
        simp
      · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
        subst hc
        exact hst

/-- **A block with a cycle entry is in a cycle**, for every graph `succ` and block `b`: if
`cycleOf succ b` has an entry, then `b` reaches itself in one or more edges of `succ`
(`Relation.TransGen` of the successor relation). -/
theorem cycleOf_transGen {succ : Array (List Nat)} {b : Nat} (h : (cycleOf succ b).2 ≠ []) :
    Relation.TransGen (fun u v => v ∈ succ.getD u []) b b := by
  dsimp only [cycleOf] at h
  split at h
  · rename_i hany
    simp only [List.any_eq_true, Bool.and_eq_true] at hany
    obtain ⟨s, hs, -, hb⟩ := hany
    obtain ⟨_, hb', -, hr⟩ := reachBack_path hb
    rw [List.mem_singleton] at hb'
    subst hb'
    exact Relation.TransGen.head' hs (Relation.ReflTransGen.mono
      (fun u v (huv : some u ≠ none ∧ _) => ((mem_predsOf_iff _ _ _).1 huv.2).1) _ _ hr)
  · exact absurd rfl h

/-- **A block of the cycle of `b` reaches `b` and is reached from it**, for every graph `succ`
and blocks `b`, `i`: if `cycleOf succ b` marks `i`, then `b` reaches `i` and `i` reaches `b` along
`succ` (`Relation.ReflTransGen` of the successor relation). -/
theorem cycleOf_mem {succ : Array (List Nat)} {b i : Nat}
    (h : (cycleOf succ b).1.getD i false = true) :
    Relation.ReflTransGen (fun u v => v ∈ succ.getD u []) b i ∧
      Relation.ReflTransGen (fun u v => v ∈ succ.getD u []) i b := by
  dsimp only [cycleOf] at h
  split at h
  · simp only [Array.getD_eq_getD_getElem?, Array.getElem?_map, List.getElem?_toArray] at h
    cases hr : (List.range succ.size)[i]? with
    | none => simp [hr] at h
    | some j =>
      have hj : j = i := by
        rw [List.getElem?_eq_some_iff] at hr
        obtain ⟨_, rfl⟩ := hr
        simp
      subst hj
      simp only [hr, Option.map_some, Option.getD_some, Bool.and_eq_true,
        ← Array.getD_eq_getD_getElem?] at h
      obtain ⟨_, hs, -, r1⟩ := reachBack_path h.1
      obtain ⟨_, hs', -, r2⟩ := reachBack_path h.2
      rw [List.mem_singleton] at hs hs'
      subst hs hs'
      refine ⟨?_, Relation.ReflTransGen.mono
        (fun u v (huv : some u ≠ none ∧ _) => ((mem_predsOf_iff _ _ _).1 huv.2).1) _ _ r2⟩
      exact Relation.ReflTransGen.mono
        (fun u v (huv : some v ≠ none ∧ v ∈ succ.getD u []) => huv.2) _ _
        (Relation.ReflTransGen.swap _ _ r1)
  · simp at h

/-- **An indexed invariant of a `for` loop over `List.range' s n` in `Id`**: if `P s` holds of the
initial state, every step of `f` at an index `i < s + n` from a state satisfying `P i` gives a state
satisfying `Q` when it ends the loop (`done`) and one satisfying `P (i + 1)` when it continues
(`yield`), and `P (s + n)` implies `Q`, then `Q` holds of the final state, for every start `s`,
length `n`, state type and step `f`. -/
theorem forIn_range'_inv {β : Type} (P : Nat → β → Prop) (Q : β → Prop) (n s : Nat) (b : β)
    (f : Nat → β → Id (ForInStep β)) (h0 : P s b) (hend : ∀ b, P (s + n) b → Q b)
    (hf : ∀ i b, i < s + n → P i b →
      (∀ c, (f i b).run = .done c → Q c) ∧ (∀ c, (f i b).run = .yield c → P (i + 1) c)) :
    Q (forIn (List.range' s n) b f).run := by
  induction n generalizing s b with
  | zero => simpa using hend b h0
  | succ n ih =>
    rw [List.range'_succ, List.forIn_cons]
    have hs := hf s b (by omega) h0
    rcases hc : (f s b).run with c | c
    · simp only [Id.run_bind, hc]
      exact hs.1 c hc
    · simp only [Id.run_bind, hc]
      have he : ∀ b, P (s + 1 + n) b → Q b := fun b hb =>
        hend b (by rwa [show s + (n + 1) = s + 1 + n by omega])
      exact ih (s + 1) c (hs.2 c hc) he fun i b hi hb => hf i b (by omega) hb

/-- **A `for` loop in `Id` whose every step continues and meets its element's goal**: if every step
of `f` over an element `a` of `l` from a state satisfying `P` continues (`yield`) to a state
satisfying `P` and `G a` that keeps every `G a'` of the state before, and `P` holds of the initial
state, then the final state satisfies `P` and `G a` for every `a` in `l`, for every list `l`, state
type, step `f` and goals `G`. -/
theorem forIn_yield_all {α β : Type} (l : List α) (b : β) (f : α → β → Id (ForInStep β))
    (P : β → Prop) (G : α → β → Prop)
    (hf : ∀ a ∈ l, ∀ b, P b → ∃ c, (f a b).run = .yield c ∧ P c ∧ G a c ∧ ∀ a', G a' b → G a' c)
    (h0 : P b) : P (forIn l b f).run ∧ ∀ a ∈ l, G a (forIn l b f).run := by
  suffices P (forIn l b f).run ∧ (∀ a ∈ l, G a (forIn l b f).run) ∧
      ∀ a', G a' b → G a' (forIn l b f).run from ⟨this.1, this.2.1⟩
  induction l generalizing b with
  | nil => simpa using h0
  | cons a l ih =>
    rw [List.forIn_cons]
    obtain ⟨c, hc, hP, hG, hmono⟩ := hf a List.mem_cons_self b h0
    simp only [Id.run_bind, hc]
    obtain ⟨h1, h2, h3⟩ := ih c (fun a' ha' => hf a' (List.mem_cons_of_mem _ ha')) hP
    refine ⟨h1, ?_, fun a' ha' => h3 a' (hmono a' ha')⟩
    rintro a' (_ | ⟨_, ha'⟩)
    · exact h3 a hG
    · exact h2 a' ha'

/-- A position read `true` in `a` reads `true` in `a.setIfInBounds i true`, for every `i`. -/
theorem getD_setIfInBounds_mono {a : Array Bool} {i x : Nat} (h : a.getD x false = true) :
    (a.setIfInBounds i true).getD x false = true := by
  simp only [Array.getD_eq_getD_getElem?, Array.getElem?_setIfInBounds] at h ⊢
  split
  · subst_vars
    have hx : x < a.size := by
      by_contra hn
      simp [Array.getElem?_eq_none (Nat.le_of_not_lt hn)] at h
    simp [hx]
  · exact h

/-- Position `i` of `a.setIfInBounds i true` reads `true` when `i` is in bounds. -/
theorem getD_setIfInBounds_self {a : Array Bool} {i : Nat} (h : i < a.size) :
    (a.setIfInBounds i true).getD i false = true := by
  simp [Array.getD_eq_getD_getElem?, h]

/-- An in-bounds position that is in `l` or read `true` before reads `true` after setting each
position of `l` to `true` (`setIfInBounds`, in order); the converse of
`foldl_setIfInBounds_true`. -/
theorem foldl_setIfInBounds_mem {l : List Nat} {a : Array Bool} {x : Nat} (hx : x < a.size)
    (h : x ∈ l ∨ a.getD x false = true) :
    (l.foldl (fun a i => a.setIfInBounds i true) a).getD x false = true := by
  induction l generalizing a with
  | nil => simpa using h
  | cons i l ih =>
    refine ih (by simpa using hx) ?_
    rcases h with (_ | ⟨_, h⟩) | h
    · exact .inr (getD_setIfInBounds_self hx)
    · exact .inl h
    · exact .inr (getD_setIfInBounds_mono h)

/-- Setting each position of `l` to `true` (`setIfInBounds`, in order) keeps the array's size. -/
theorem size_foldl_setIfInBounds (l : List Nat) (a : Array Bool) :
    (l.foldl (fun a i => a.setIfInBounds i true) a).size = a.size := by
  induction l generalizing a with
  | nil => rfl
  | cons i l ih => simp [ih]

/-- A list of distinct naturals, each below `nb`, has at most `nb` elements. -/
theorem length_le_of_nodup_lt {N : List Nat} {nb : Nat} (hN : N.Nodup) (hlt : ∀ z ∈ N, z < nb) :
    N.length ≤ nb := by
  have := (List.subperm_of_subset hN (fun z hz => List.mem_range.2 (hlt z hz) :
    N ⊆ List.range nb)).length_le
  simpa using this

/-- **`reachBack` marks every block that reaches a start**, for every predecessor array `preds`
whose entries are below `nb`, bound `nb`, start list `starts` and avoided block `avoid`: if `x` is
related to a start `s` below `nb` other than `avoid` by `Relation.ReflTransGen` of the relation
`u ~ v` (`u` is not `avoid` and is in `preds`'s entry at `v`), then `reachBack` marks `x`; the
converse of `reachBack_path`. The loop's `nb + starts.length + 1` rounds suffice: a round that
continues takes a block off the work list, and a block is put on it only when first marked. -/
theorem reachBack_of_path {preds : Array (List Nat)} {nb : Nat} {starts : List Nat}
    {avoid : Option Nat} (hp : ∀ v, ∀ u ∈ preds.getD v [], u < nb) {x s : Nat}
    (hs : s ∈ starts) (hsa : some s ≠ avoid) (hsn : s < nb)
    (h : Relation.ReflTransGen (fun u v => some u ≠ avoid ∧ u ∈ preds.getD v []) x s) :
    (reachBack preds nb starts avoid).getD x false = true := by
  unfold reachBack
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', Id.run_bind, Id.run_pure]
  generalize hS : starts.filter (some · != avoid) = S
  have hsS : s ∈ S := by
    rw [← hS]; simp only [List.mem_filter, bne_iff_ne, ne_eq]; exact ⟨hs, hsa⟩
  let Q (st : Array Bool × List Nat) : Prop :=
    (∀ y, st.1.getD y false = true → ∀ p ∈ preds.getD y [], some p ≠ avoid →
      st.1.getD p false = true) ∧ ∀ y ∈ S, y < nb → st.1.getD y false = true
  let P (i : Nat) (st : Array Bool × List Nat) : Prop :=
    st.1.size = nb ∧
    (∀ y, st.1.getD y false = true → y ∈ st.2 ∨ ∀ p ∈ preds.getD y [], some p ≠ avoid →
      st.1.getD p false = true) ∧
    (∀ y ∈ S, y < nb → st.1.getD y false = true) ∧
    ∃ N : List Nat, N.Nodup ∧ (∀ z ∈ N, z < nb ∧ st.1.getD z false = true) ∧
      st.2.length + i = S.length + N.length
  have main : ∀ st : Array Bool × List Nat, Q st → st.1.getD x false = true := by
    rintro st ⟨hcl, hst⟩
    induction h using Relation.ReflTransGen.head_induction_on with
    | refl => exact hst s hsS hsn
    | head hxy _ ih =>
      exact hcl _ ih _ hxy.2 hxy.1
  refine main _ (forIn_range'_inv P Q _ _ _ _ ?_ ?_ ?_)
  · refine ⟨by simp [size_foldl_setIfInBounds], fun y hy => .inl ?_,
      fun y hy hyn => foldl_setIfInBounds_mem (by simpa using hyn) (.inl hy), [], by simp, by simp,
      by simp⟩
    rcases foldl_setIfInBounds_true hy with hy | hy
    · exact hy
    · rw [getD_replicate_false] at hy
      cases hy
  · rintro ⟨seen, todo⟩ ⟨-, -, -, N, hN, hNlt, hlen⟩
    have := length_le_of_nodup_lt hN fun z hz => (hNlt z hz).1
    simp at hlen
    omega
  · rintro i ⟨seen, todo⟩ hi ⟨hsize, hcl, hst, N, hN, hNlt, hlen⟩
    cases todo with
    | nil =>
      refine ⟨fun c hc => ?_, fun c hc => ?_⟩
      · simp only [Id.run_pure, ForInStep.done.injEq] at hc
        subst hc
        refine ⟨fun y hy => ?_, hst⟩
        rcases hcl y hy with hy | hy
        · simp at hy
        · exact hy
      · simp at hc
    | cons x0 rest =>
      refine ⟨fun c hc => by simp at hc, fun c hc => ?_⟩
      simp only [Id.run_bind, Id.run_pure, ForInStep.yield.injEq] at hc
      subst hc
      let P' (st : Array Bool × List Nat) : Prop :=
        st.1.size = nb ∧
        (∀ y, st.1.getD y false = true → y ∈ st.2 ∨ y = x0 ∨ ∀ p ∈ preds.getD y [],
          some p ≠ avoid → st.1.getD p false = true) ∧
        (∀ y ∈ S, y < nb → st.1.getD y false = true) ∧
        ∃ N : List Nat, N.Nodup ∧ (∀ z ∈ N, z < nb ∧ st.1.getD z false = true) ∧
          st.2.length + (i + 1) = S.length + N.length
      let G (p : Nat) (st : Array Bool × List Nat) : Prop :=
        some p ≠ avoid → st.1.getD p false = true
      refine (fun st (H : P' st ∧ ∀ a ∈ preds.getD x0 [], G a st) =>
        (?_ : P (i + 1) (st.1, st.2))) _ (forIn_yield_all _ _ _ P' G ?_ ?_)
      · obtain ⟨⟨hsize', hcl', hst', N', hN', hNlt', hlen'⟩, hall⟩ := H
        refine ⟨hsize', fun y hy => ?_, hst', N', hN', hNlt', hlen'⟩
        rcases hcl' y hy with h | rfl | h
        · exact .inl h
        · exact .inr hall
        · exact .inr h
      · rintro p hpm ⟨seen', todo'⟩ ⟨hsz, hcl, hst, N, hN, hNlt, hlen⟩
        have hpn : p < nb := hp x0 p hpm
        dsimp only
        split
        · rename_i hcond
          simp only [Bool.and_eq_true, bne_iff_ne, ne_eq, Bool.not_eq_true'] at hcond
          refine ⟨_, rfl, ⟨by simp [hsz], fun y hy => ?_,
            fun y hy hyn => getD_setIfInBounds_mono (hst y hy hyn), p :: N,
            List.nodup_cons.2 ⟨fun hpN => ?_, hN⟩, ?_, ?_⟩,
            fun _ => getD_setIfInBounds_self (by rw [hsz]; exact hpn),
            fun a' ha' h => getD_setIfInBounds_mono (ha' h)⟩
          · rcases getD_setIfInBounds_true hy with rfl | hy
            · exact .inl List.mem_cons_self
            · rcases hcl y hy with h | h | h
              · exact .inl (List.mem_cons_of_mem _ h)
              · exact .inr (.inl h)
              · exact .inr (.inr fun q hq hqa => getD_setIfInBounds_mono (h q hq hqa))
          · rw [(hNlt p hpN).2] at hcond
            exact absurd hcond.2 (by simp)
          · rintro z (_ | ⟨_, hz⟩)
            · exact ⟨hpn, getD_setIfInBounds_self (by rw [hsz]; exact hpn)⟩
            · exact ⟨(hNlt z hz).1, getD_setIfInBounds_mono (hNlt z hz).2⟩
          · dsimp only at hlen ⊢
            simp only [List.length_cons]
            omega
        · rename_i hcond
          refine ⟨_, rfl, ⟨hsz, hcl, hst, N, hN, hNlt, hlen⟩, fun hpa => ?_, fun a' h => h⟩
          cases hq : seen'.getD p false
          · simp_all
          · rfl
      · refine ⟨hsize, fun y hy => ?_, hst, N, hN, hNlt, by simp at hlen ⊢; omega⟩
        rcases hcl y hy with h | h
        · rcases List.mem_cons.1 h with h | h
          · exact .inr (.inl h)
          · exact .inl h
        · exact .inr (.inr h)

/-- **`cycleOf` marks every block of the cycle**, for every graph `succ` whose edges are in
bounds, block `b` in bounds and block `i`: if `cycleOf succ b` has an entry and `b` reaches `i` and `i`
reaches `b` along `succ` (`Relation.ReflTransGen` of the successor relation), then
`cycleOf succ b` marks `i`; the converse of `cycleOf_mem`. -/
theorem mem_cycleOf {succ : Array (List Nat)} {b i : Nat}
    (hs : ∀ u, ∀ v ∈ succ.getD u [], v < succ.size) (hb : b < succ.size)
    (hc : (cycleOf succ b).2 ≠ [])
    (h1 : Relation.ReflTransGen (fun u v => v ∈ succ.getD u []) b i)
    (h2 : Relation.ReflTransGen (fun u v => v ∈ succ.getD u []) i b) :
    (cycleOf succ b).1.getD i false = true := by
  have hi : i < succ.size := by
    rcases Relation.ReflTransGen.cases_tail h1 with rfl | ⟨c, -, hci⟩
    · exact hb
    · exact hs c i hci
  have hf : (reachBack succ succ.size [b] none).getD i false = true :=
    reachBack_of_path hs (List.mem_singleton_self b) (by simp) hb
      (Relation.ReflTransGen.mono (fun u v (huv : u ∈ succ.getD v []) => ⟨by simp, huv⟩) _ _
        (Relation.ReflTransGen.swap _ _ h1))
  have hbw : (reachBack (predsOf succ) succ.size [b] none).getD i false = true :=
    reachBack_of_path (fun v u hu => lt_of_mem_getD ((mem_predsOf_iff _ _ _).1 hu).1)
      (List.mem_singleton_self b) (by simp) hb
      (Relation.ReflTransGen.mono (fun u v (huv : v ∈ succ.getD u []) =>
        ⟨by simp, (mem_predsOf_iff _ _ _).2 ⟨huv, hs u v huv⟩⟩) _ _ h2)
  dsimp only [cycleOf] at hc ⊢
  cases hA : (succ.getD b []).any (fun i => (reachBack succ succ.size [b] none).getD i false &&
      (reachBack (predsOf succ) succ.size [b] none).getD i false) with
  | false =>
    simp only [hA, Bool.false_eq_true, ↓reduceIte] at hc
    exact absurd rfl hc
  | true =>
    simp only [↓reduceIte, Array.getD_eq_getD_getElem?, Array.getElem?_map,
      List.getElem?_toArray]
    cases hr : (List.range succ.size)[i]? with
    | none => simp [hi] at hr
    | some j =>
      have hj : j = i := by
        rw [List.getElem?_eq_some_iff] at hr
        obtain ⟨_, rfl⟩ := hr
        simp
      subst hj
      simp only [Option.map_some, Option.getD_some, Bool.and_eq_true,
        ← Array.getD_eq_getD_getElem?]
      exact ⟨hf, hbw⟩

/-- **An edge of the cut graph is an old edge or into the new block**, for every graph `succ` and
blocks `b`, `i`, `d`: if `d` is in `cutCycles succ b`'s entry at `i`, then `d` is in `succ`'s entry
at `i` or is `succ.size`, the new block. -/
theorem mem_cutCycles {succ : Array (List Nat)} {b i d : Nat}
    (h : d ∈ (cutCycles succ b).getD i []) : d ∈ succ.getD i [] ∨ d = succ.size := by
  unfold cutCycles at h
  generalize cycleOf succ b = c at h
  obtain ⟨inC, ent⟩ := c
  dsimp only at h
  split at h
  · exact .inl h
  · simp only [Array.getD_eq_getD_getElem?, Array.getElem?_push, Array.getElem?_mapIdx,
      Array.size_mapIdx] at h ⊢
    split at h
    · simp at h
    · cases hs : succ[i]? with
      | none => simp [hs] at h
      | some ds =>
        simp only [hs, Option.map_some, Option.getD_some] at h
        split at h
        · obtain ⟨d', hd', rfl⟩ := List.mem_map.1 h
          split
          · exact .inr rfl
          · exact .inl hd'
        · exact .inl h

/-- **An edge into a block that is no entry survives the cut**, for every graph `succ` and blocks
`b`, `i`, `d`: if `d` is in `succ`'s entry at `i` and is not an entry of the cycle of `b`
(`cycleOf`), then `d` is in `cutCycles succ b`'s entry at `i`. -/
theorem mem_cutCycles_of_mem {succ : Array (List Nat)} {b i d : Nat} (h : d ∈ succ.getD i [])
    (hd : d ∉ (cycleOf succ b).2) : d ∈ (cutCycles succ b).getD i [] := by
  unfold cutCycles
  generalize cycleOf succ b = c at hd
  obtain ⟨inC, ent⟩ := c
  dsimp only at hd ⊢
  split
  · exact h
  · have hi : i < succ.size := lt_of_mem_getD h
    simp only [Array.getD_eq_getD_getElem?, Array.getElem?_push, Array.getElem?_mapIdx,
      Array.size_mapIdx, Nat.ne_of_lt hi, ↓reduceIte] at h ⊢
    cases hs : succ[i]? with
    | none => simp [hs] at h
    | some ds =>
      simp only [hs, Option.map_some, Option.getD_some] at h ⊢
      split
      · exact List.mem_map.2 ⟨d, h, by simp [hd]⟩
      · exact h

/-- The new block of a cut graph has no successor, for every graph `succ` and block `b`: the
entry of `cutCycles succ b` at `succ.size` is empty. -/
theorem getD_cutCycles_size (succ : Array (List Nat)) (b : Nat) :
    (cutCycles succ b).getD succ.size [] = [] := by
  unfold cutCycles
  generalize cycleOf succ b = c
  obtain ⟨inC, ent⟩ := c
  dsimp only
  split
  · simp [Array.getD_eq_getD_getElem?]
  · simp only [Array.getD_eq_getD_getElem?, Array.getElem?_push, Array.size_mapIdx]
    simp

/-- **A path of the cut graph to an old block is a path of the graph**, for every graph `succ`
and blocks `b`, `x`, `y`: if `x` reaches `y` along `cutCycles succ b` and `y` is not the new block
`succ.size`, then `x` reaches `y` along `succ` (the new block has no successor, so no such path
passes it). -/
theorem cutCycles_path {succ : Array (List Nat)} {b x y : Nat}
    (h : Relation.ReflTransGen (fun u v => v ∈ (cutCycles succ b).getD u []) x y)
    (hy : y ≠ succ.size) : Relation.ReflTransGen (fun u v => v ∈ succ.getD u []) x y := by
  induction h using Relation.ReflTransGen.head_induction_on with
  | refl => exact .refl
  | head hxz hzy ih =>
    rcases mem_cutCycles hxz with hxz | rfl
    · exact .head hxz ih
    · rcases Relation.ReflTransGen.cases_head hzy with rfl | ⟨c, hc, -⟩
      · exact absurd rfl hy
      · rw [getD_cutCycles_size] at hc
        simp at hc

/-- **A path that enters no entry is a path of the cut graph**, for every graph `succ` and blocks
`b`, `x`, `y`: if `x` reaches `y` along the edges of `succ` into blocks that are not entries of
the cycle of `b` (`cycleOf`), then `x` reaches `y` along `cutCycles succ b`. -/
theorem path_cutCycles {succ : Array (List Nat)} {b x y : Nat}
    (h : Relation.ReflTransGen (fun u v => v ∈ succ.getD u [] ∧ v ∉ (cycleOf succ b).2) x y) :
    Relation.ReflTransGen (fun u v => v ∈ (cutCycles succ b).getD u []) x y :=
  Relation.ReflTransGen.mono (fun _ _ (huv : _ ∈ succ.getD _ [] ∧ _ ∉ (cycleOf succ b).2) =>
    mem_cutCycles_of_mem huv.1 huv.2) _ _ h

/-- Every block that `depsIn succ b0` lists is a position of `succ`, for every graph `succ` and
block `b0`. -/
theorem depsIn_lt {succ : Array (List Nat)} {b0 a : Nat} (h : a ∈ depsIn succ b0) :
    a < succ.size := by
  unfold depsIn at h
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', Id.run_bind, Id.run_pure] at h
  refine forIn_id_inv (fun (st : Array Bool × List Nat × List Nat) => ∀ a ∈ st.2.2, a < succ.size)
    _ _ _ (by simp) ?_ a h
  rintro - - ⟨seen, todo, out⟩ hst c hc
  cases todo with
  | nil =>
    simp only [Id.run_pure, ForInStep.done.injEq, reduceCtorEq, or_false] at hc
    subst hc
    exact hst
  | cons y rest =>
    simp only [Id.run_bind, Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
    subst hc
    refine forIn_id_inv (fun (st : Array Bool × List Nat × List Nat) => ∀ a ∈ st.2.2, a < succ.size)
      _ _ _ hst ?_
    intro a ha st hst c hc
    split at hc
    · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      simp only [List.mem_filter, List.mem_range] at ha
      rintro z (_ | ⟨_, hz⟩)
      · exact ha.1
      · exact hst z hz
    · simp only [Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
      subst hc
      exact hst

/-- `forIn_id_inv` followed by a consequence: if `P` implies `Q`, holds of `b` and every step of `f`
keeps it, then `Q` holds of the final state. -/
theorem forIn_id_inv_imp {α β : Type} (P Q : β → Prop) (hPQ : ∀ b, P b → Q b) (l : List α) (b : β)
    (f : α → β → Id (ForInStep β)) (h0 : P b)
    (hf : ∀ a ∈ l, ∀ b, P b → ∀ c, (f a b).run = .done c ∨ (f a b).run = .yield c → P c) :
    Q (forIn l b f).run :=
  hPQ _ (forIn_id_inv P l b f h0 hf)

/-- A `for` loop whose every step appends its element to the list when the list does not contain
it keeps every element of its initial list `ds0`. -/
theorem forIn_mem_of_append_new {l ds0 : List Nat} (f : Nat → List Nat → Id (ForInStep (List Nat)))
    (hf : ∀ a ds, (f a ds).run = .yield (if ds.contains a then ds else ds ++ [a])) :
    ∀ a ∈ ds0, a ∈ (forIn l ds0 f).run := by
  intro a ha
  refine forIn_id_inv (fun ds => a ∈ ds) l ds0 f ha ?_
  intro x _ ds hds c hc
  rw [hf] at hc
  simp only [reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
  subst hc
  split
  · exact hds
  · exact List.mem_append_left _ hds

/-- **`ctrlScan`'s flag implies a condition**, for every label bound `n`, graph `cfg` and label `l`:
if the block labelled `l` is in a cycle with more than one entry at some round
(`(ctrlScan n cfg l).2 = true`), its conditions (`(ctrlScan n cfg l).1`) are not empty. The
first round that sets the flag finds a cycle entry in the reachable graph, so the block is in a
cycle of that graph (`cycleOf_transGen`) and has a control dependence there (`depsIn_ne_nil`), a
block of `cfg` (`depsIn_lt`) that every later round keeps. -/
theorem ctrlScan_flag (n : Nat) (cfg : Array (Nat × List Nat)) (l : Nat)
    (h : (ctrlScan n cfg l).2 = true) : (ctrlScan n cfg l).1 ≠ [] := by
  unfold ctrlScan at h ⊢
  dsimp only at h ⊢
  split at h
  · simp at h
  · rename_i b0 hb0
    simp only [Std.Legacy.Range.forIn_eq_forIn_range', Id.run_bind, Id.run_pure] at h ⊢
    generalize hS : Array.mapIdx _ _ = S at h ⊢
    have hSz : S.size = cfg.size := by rw [← hS]; simp
    revert h
    refine forIn_id_inv_imp (fun (st : Array (List Nat) × List Nat × Bool) =>
        (∀ a ∈ depsIn S b0, a ∈ st.2.1) ∧ ((st.1 = S ∧ st.2.2 = false) ∨ (cycleOf S b0).2 ≠ []))
      (fun st => st.2.2 = true →
        List.filterMap (fun a => Option.map (fun x => x.1) cfg[a]?) st.2.1 ≠ [])
      ?_ _ _ _ ⟨fun a ha => ha, .inl ⟨rfl, rfl⟩⟩ ?_
    · rintro ⟨g, ds, multi⟩ ⟨hds, hg⟩ hm
      dsimp only at hm hds hg
      subst hm
      have hc : (cycleOf S b0).2 ≠ [] := by simpa using hg
      obtain ⟨a, ha⟩ := List.exists_mem_of_ne_nil _ (depsIn_ne_nil (cycleOf_transGen hc))
      have hlt : a < cfg.size := hSz ▸ depsIn_lt ha
      refine List.ne_nil_of_mem (a := cfg[a].1) ?_
      rw [List.mem_filterMap]
      exact ⟨a, hds a ha, by simp [hlt]⟩
    · rintro - - ⟨g, ds, multi⟩ ⟨hds, hg⟩ c hc
      dsimp only at hds hg
      split at hc
      · simp only [Id.run_pure, ForInStep.done.injEq, reduceCtorEq, or_false] at hc
        subst hc
        exact ⟨hds, hg⟩
      · rename_i hne
        have hg' : (cycleOf S b0).2 ≠ [] := by
          rcases hg with ⟨rfl, -⟩ | hg
          · simpa using hne
          · exact hg
        split at hc <;>
        · simp only [Id.run_bind, Id.run_pure, reduceCtorEq, false_or, ForInStep.yield.injEq] at hc
          subst hc
          refine ⟨fun a ha => forIn_mem_of_append_new _ ?_ a (hds a ha), .inr hg'⟩
          intro x ds
          split <;> simp_all

/-- **A block with no condition is in no cycle with several entries**, for every function `fn`
and label `l`: if `fn.ctrlDeps l = []`, then `fn.irreducible l = false` (`ctrlScan_flag`). -/
theorem _root_.MojoProof.LLVM.Func.irreducible_of_ctrlDeps {fn : Func} {l : Nat}
    (h : fn.ctrlDeps l = []) : fn.irreducible l = false := by
  cases hi : fn.irreducible l
  · rfl
  · unfold Func.irreducible at hi
    unfold Func.ctrlDeps ctrlDepsOf at h
    exact absurd h (ctrlScan_flag _ _ _ hi)

/-- **A thread whose frames' blocks have no condition is in no cycle with several entries**: for
every thread `t`, if `f.fn.ctrlDeps f.label = []` for every frame `f` of `t`, then
`t.irreducibleAt = none`, so the release of an aligned collective (`Grid.fire`, `mmaRes`) is not
refused at `t` for a cycle with several entries. It excludes that refusal only: the release can
still be refused, or be undefined behavior, at `t` for its other reasons (another site or
collective, other decisions or call numbers, `Thread.decisions`, a returned participant). -/
theorem Thread.irreducibleAt_eq_none {t : Thread}
    (h : ∀ f ∈ t.frames, f.fn.ctrlDeps f.label = []) : t.irreducibleAt = none := by
  unfold Thread.irreducibleAt
  rw [List.findSome?_eq_none_iff]
  intro f hf
  simp only [Func.irreducible_of_ctrlDeps (h f hf), Bool.false_eq_true, ↓reduceIte]

end MojoProof.Sem
