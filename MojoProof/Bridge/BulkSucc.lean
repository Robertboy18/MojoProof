import MojoProof.Bridge.AsyncBulk

/-!
# The logged bulk steps' successor list, and a closure check

`AGrid.LBStep` (MojoProof/Bridge/AsyncBulk.lean) is a relation; a property of every state of every
logged run from a start is a property of a set no evaluation enumerates. This module gives the
steps from a state as a list a program computes, and a check over it whose success proves the
property at every reachable state:

* `AGrid.plainFrom`: the states of the `AGrid.Step`s from `y` that are no bulk landing, each thread
  of the grid (`n` below the number of threads) by its advance, the completion of its collective
  call and the landing of each of its `cp.async` jobs (`j` below the number of its jobs'
  pointers). `AGrid.mem_plainFrom` (**soundness**): each listed state is a step's;
  `AGrid.step_mem_plainFrom` (**completeness**): at a state with `AGrid.Fit` (only threads of the
  grid have jobs or copies in flight), every step's state that no bulk landing reaches is listed.
* `AGrid.lsuccs`: the logged successors of `(y, ms)`: each state of `plainFrom` with the log
  `LBStep.keep` adds (its issues and waits), and each bulk landing of a thread of the grid (`i`
  below the number of its copies in flight) with the log `LBStep.bulk` adds. `AGrid.lsuccs_step`
  (soundness): each listed state is a step's; `AGrid.lbstep_mem_lsuccs` (completeness): at a state
  with `Fit`, every logged step is listed. The list over-approximates `LBStep` at one point: a
  state that both a plain step and a bulk landing reach is listed with `keep`'s log too, which
  `LBStep.keep` excludes; its side condition compares two states of `AGrid`, which hold functions
  (`Mem.blocks`, the per-thread fields) and so have no decidable equality. Over-approximation is
  what a closure check needs.
* `Closes succ P k x`: `P` holds at `x` and at every state of every path from `x` along `succ`,
  and every such path stops within `k` steps: a tree search with no state equality (none is
  decidable here), so its cost is the number of paths, not of states. `Closes.sound`: for every
  relation `R` that keeps an invariant `I` and whose steps from a state with `I` are listed by
  `succ`, `Closes succ P k x` at a state with `I` gives `P` at every state `R`-reachable from it.
* `AGrid.lcloses_sound`: `Closes` at `lsuccs` from the start of a launch gives `P` at every state of
  every logged run from it (`Fit` holds there: `AGrid.Step.fit` from `AGrid.init`, at contexts
  that number the threads in their blocks, as `Grid.start_ctx` gives); `AGrid.startCloses` is
  the check at a launch's start, false when the start faults, and `AGrid.startCloses_sound` gives
  the start and `P` at every logged state reachable from it, the shape of the per-state part of
  `Kernel.ABulkOrdF` at one address choice, oracle and choice of the elected lane.
-/

namespace MojoProof.Sem

open Relation

/-- The states of a step result: its state when it gives one, else none. -/
def okSome {α : Type} : Except Fault (Option α) → List α
  | .ok (some z) => [z]
  | _ => []

/-- A state is listed by `okSome` exactly when the result gives it, for every result and state. -/
theorem mem_okSome {α : Type} {r : Except Fault (Option α)} {z : α} :
    z ∈ okSome r ↔ r = .ok (some z) := by
  rcases r with e | _ | z'
  · simp [okSome]
  · simp [okSome]
  · simp [okSome, eq_comm]

/-- The closure check of the successor list `succ` and the test `P` to depth `k`: `P` holds at `x`
and at each state of each path from `x` along `succ`, and each such path stops within `k`
steps. -/
def Closes {α : Type} (succ : α → List α) (P : α → Bool) : Nat → α → Bool
  | 0, x => P x && (succ x).isEmpty
  | k + 1, x => P x && (succ x).all (Closes succ P k)

/-- **The closure check gives its test at every reachable state**, for every type, relation `R`,
invariant `I` that `R` keeps, successor list `succ` that lists every `R`-step from a state with
`I`, test `P`, depth `k` and states: when `Closes succ P k x` and `I x`, `P` holds at every state
`R`-reachable from `x`. -/
theorem Closes.sound {α : Type} {R : α → α → Prop} {I : α → Prop} {succ : α → List α}
    {P : α → Bool} (hI : ∀ x y, I x → R x y → I y) (hs : ∀ x y, I x → R x y → y ∈ succ x) :
    ∀ {k : Nat} {x y : α}, I x → Closes succ P k x = true → ReflTransGen R x y → P y = true := by
  intro k
  induction k with
  | zero =>
    intro x y hx h hr
    simp only [Closes, Bool.and_eq_true, List.isEmpty_iff] at h
    rcases ReflTransGen.cases_head hr with rfl | ⟨w, hw, -⟩
    · exact h.1
    · have hm := hs x w hx hw
      rw [h.2] at hm
      cases hm
  | succ k ih =>
    intro x y hx h hr
    simp only [Closes, Bool.and_eq_true, List.all_eq_true] at h
    rcases ReflTransGen.cases_head hr with rfl | ⟨w, hw, hr'⟩
    · exact h.1
    · exact ih (hI x w hx hw) (h.2 w (hs x w hx hw)) hr'

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- The states of the `Step`s from `y` that are no bulk landing, for launch `L`, contexts `c` and
the choice `pick` of the elected lane: for each thread `n` of the grid, its advance, the
completion of its collective call and the landing of each job `j` below the number of its jobs'
pointers. -/
def plainFrom (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (y : AGrid) : List AGrid :=
  (List.range y.og.g.threads.size).flatMap fun n =>
    okSome (y.advance L c n) ++ okSome (y.fire L c pick n) ++
      (List.range (y.ptrs n).length).flatMap fun j => okSome (y.land c n j)

/-- **Each state `plainFrom` lists is a step's**, for every launch, contexts, choice and
states. -/
theorem mem_plainFrom {y z : AGrid} (h : z ∈ plainFrom L c pick y) : Step L c pick y z := by
  simp only [plainFrom, List.mem_flatMap, List.mem_append, List.mem_range, mem_okSome] at h
  obtain ⟨n, -, (h | h) | ⟨j, -, h⟩⟩ := h
  · exact ⟨n, .inl h⟩
  · exact ⟨n, .inr (.inl h)⟩
  · exact ⟨n, .inr (.inr (.inl ⟨j, h⟩))⟩

/-- A number that is not a thread of the grid has no advance, for every launch, contexts, state,
number and result. -/
theorem advance_lt {y z : AGrid} {n : Nat} (h : y.advance L c n = .ok (some z)) :
    n < y.og.g.threads.size := by
  by_contra hn
  have e : y.og.g.threads[n]? = none := by simp; omega
  have hc : y.cpAt c n = none := by simp [cpAt, e]
  have hg : y.og.g.advance c n = .ok none := by
    unfold Grid.advance
    split
    · rename_i t ht
      rw [e] at ht
      cases ht
    · rfl
  have ho : y.og.advance L c n = .ok none := by
    unfold OGrid.advance
    simp only [e, hg]
    rfl
  simp [advance, hc, ho, Except.map] at h

/-- A number that is not a thread of the grid completes no collective call, for every launch,
contexts, choice, state, number and result. -/
theorem fire_lt {y z : AGrid} {n : Nat} (h : y.fire L c pick n = .ok (some z)) :
    n < y.og.g.threads.size := by
  by_contra hn
  have e : y.og.g.threads[n]? = none := by simp; omega
  have ho : y.og.fire L c pick n = .ok none := by
    unfold OGrid.fire
    simp only [e]
    rfl
  have hf : y.fireOA L c pick n = .ok none := by
    unfold fireOA
    simp only [e, ho]
    rfl
  simp [fire, hf, Except.map] at h

/-- A job lands only at an index of its thread's jobs' pointers, for every contexts, state,
thread, job and result. -/
theorem land_lt {y z : AGrid} {n j : Nat} (h : y.land c n j = .ok (some z)) :
    j < (y.ptrs n).length := by
  by_contra hj
  have e : (y.ptrs n)[j]? = none := by simp; omega
  unfold land at h
  split at h
  · cases h
  · simp [landMem, e, Except.map] at h

/-- A bulk copy lands only at an index of its thread's copies in flight, for every contexts,
state, thread, index and result. -/
theorem landBulk_lt {y z : AGrid} {n i : Nat} (h : y.landBulk c n i = .ok (some z)) :
    i < (y.bulk n).length := by
  by_contra hi
  have e : (y.bulk n)[i]? = none := by simp; omega
  simp [landBulk, e, pure, Except.pure] at h

/-- **At a state with `Fit`, every step's state no bulk landing reaches is listed by
`plainFrom`**, for every launch, contexts, choice and states: the advance and the completion are
of a thread of the grid (`advance_lt`, `fire_lt`), and a job's landing is of a thread with jobs,
a thread of the grid by `Fit`, at an index of its jobs' pointers (`land_lt`). -/
theorem step_mem_plainFrom {y z : AGrid} (hy : y.Fit L) (h : Step L c pick y z)
    (hn : ∀ n i, y.landBulk c n i ≠ .ok (some z)) : z ∈ plainFrom L c pick y := by
  simp only [plainFrom, List.mem_flatMap, List.mem_append, List.mem_range, mem_okSome]
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · exact ⟨n, advance_lt h, .inl (.inl h)⟩
  · exact ⟨n, fire_lt h, .inl (.inr h)⟩
  · have hj := land_lt h
    exact ⟨n, hy.2.1 n (List.ne_nil_of_length_pos (by omega)), .inr ⟨j, hj, h⟩⟩
  · exact absurd h (hn n i)

/-- The logged landing of thread `n`'s bulk copy at index `i` from `(y, ms)`, as `LBStep.bulk`
logs it; none when no copy is there or it does not land. -/
def bulkSucc (c : Nat → Ctx) (y : AGrid) (ms : List AItem) (n i : Nat) :
    List (AGrid × List AItem) :=
  match (y.bulk n)[i]? with
  | some b => (okSome (y.landBulk c n i)).map fun z =>
      (z, ms ++ [.land y.og.g.mem.trace.length (jobAt ms n i) b
        (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)])
  | none => []

/-- The logged successors of `x`, for launch `L`, contexts `c` and the choice `pick` of the
elected lane: each state of `plainFrom` with the log of `LBStep.keep`, and each bulk landing of
a thread of the grid with the log of `LBStep.bulk` (`bulkSucc`). -/
def lsuccs (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (x : AGrid × List AItem) :
    List (AGrid × List AItem) :=
  ((plainFrom L c pick x.1).map fun z =>
      (z, x.2 ++ issueItems c x.1 z x.2 ++ waitItems c x.1 z)) ++
    (List.range x.1.og.g.threads.size).flatMap fun n =>
      (List.range (x.1.bulk n).length).flatMap fun i => bulkSucc c x.1 x.2 n i

/-- **Each state `lsuccs` lists is a step's**, for every launch, contexts, choice and logged
states. -/
theorem lsuccs_step {x x' : AGrid × List AItem} (h : x' ∈ lsuccs L c pick x) :
    Step L c pick x.1 x'.1 := by
  simp only [lsuccs, List.mem_append, List.mem_map, List.mem_flatMap, List.mem_range] at h
  rcases h with ⟨z, hz, rfl⟩ | ⟨n, -, i, -, h⟩
  · exact mem_plainFrom hz
  · unfold bulkSucc at h
    split at h
    · simp only [List.mem_map, mem_okSome] at h
      obtain ⟨z, hz, rfl⟩ := h
      exact ⟨n, .inr (.inr (.inr ⟨i, hz⟩))⟩
    · cases h

/-- **At a state with `Fit`, every logged step is listed by `lsuccs`**, for every launch,
contexts, choice and logged states: a `keep` step's state is listed by `plainFrom`
(`step_mem_plainFrom`) with its log, and a `bulk` step is a landing of a thread of the grid
(`Fit`) at an index of its copies in flight (`landBulk_lt`). -/
theorem lbstep_mem_lsuccs {x x' : AGrid × List AItem} (hy : x.1.Fit L)
    (h : LBStep L c pick x x') : x' ∈ lsuccs L c pick x := by
  simp only [lsuccs, List.mem_append, List.mem_map, List.mem_flatMap, List.mem_range]
  cases h with
  | keep hs hn => exact .inl ⟨_, step_mem_plainFrom hy hs hn, rfl⟩
  | @bulk y z ms n i b hb hl =>
    have hi := landBulk_lt hl
    refine .inr ⟨n, hy.2.2 n (List.ne_nil_of_length_pos (Nat.lt_of_le_of_lt (Nat.zero_le _) hi)),
      i, hi, ?_⟩
    simp only [bulkSucc, hb, List.mem_map, mem_okSome]
    exact ⟨z, hl, rfl⟩

/-- **The closure check at `lsuccs` gives its test at every logged state reachable from a start**,
for every program, kernel, launch, arguments, memory, address choice, oracle, grid, contexts with
`Grid.start` giving them, choice of the elected lane, objects, test `P`, depth `k` and logged
state: when `Closes (lsuccs L c pick) P k` holds at `AGrid.init ⟨g, o⟩` with the empty log, `P`
holds at every state of every logged run from there (`Closes.sound` with the invariant `Fit`,
kept by `Step.fit` at the contexts `Grid.start_ctx` gives, true at `init`). -/
theorem lcloses_sound {prog : LLVM.Program} {fn : LLVM.Func} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {o : Objs} {P : AGrid × List AItem → Bool}
    {k : Nat} (hs : Grid.start prog fn L args m ch ω = .ok (g, c))
    (h : Closes (lsuccs L c pick) P k (init ⟨g, o⟩, []) = true) {x : AGrid × List AItem}
    (hx : ReflTransGen (LBStep L c pick) (init ⟨g, o⟩, []) x) : P x = true :=
  have hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩ := fun n => (Grid.start_ctx hs n).2.1
  Closes.sound (I := fun x => x.1.Fit L) (fun _ _ hy hs' => (hs'.step.fit hc hy).1)
    (fun _ _ hy hs' => lbstep_mem_lsuccs hy hs')
    ⟨⟨Grid.start_reach_byThreads hs .refl, (Grid.start_reach_shaped hs .refl 0).1⟩,
      fun _ e => absurd rfl e, fun _ e => absurd rfl e⟩ h hx

/-- The closure check of test `P` to depth `k` at the logged runs from the start of kernel `fn` of
`prog` launched with `L` on arguments `args` and memory `m`, at address choice `ch`, oracle `ω`
and choice `pick` of the elected lane: `Closes` at `lsuccs` from `AGrid.init` of the started grid
with no objects and the empty log; false when the start faults. -/
def startCloses (prog : LLVM.Program) (fn : LLVM.Func) (L : Launch) (args : List Val) (m : Mem)
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) (pick : Nat → Nat → Nat) (P : AGrid × List AItem → Bool)
    (k : Nat) : Bool :=
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => Closes (lsuccs L c pick) P k (init ⟨g, Objs.empty⟩, [])
  | .error _ => false

/-- **A passing check at a start gives the start and its test at every logged state reachable
from it**, for every program, kernel, launch, arguments, memory, address choice, oracle, choice
of the elected lane, test and depth (`lcloses_sound`). -/
theorem startCloses_sound {prog : LLVM.Program} {fn : LLVM.Func} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {P : AGrid × List AItem → Bool} {k : Nat}
    (h : startCloses prog fn L args m ch ω pick P k = true) :
    ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c) ∧
      ∀ x, ReflTransGen (LBStep L c pick) (init ⟨g, Objs.empty⟩, []) x → P x = true := by
  unfold startCloses at h
  split at h
  · rename_i g c hs
    exact ⟨g, c, hs, fun x hx => lcloses_sound hs h hx⟩
  · cases h

end AGrid

end MojoProof.Sem
