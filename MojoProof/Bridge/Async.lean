import MojoProof.Bridge.Obj
import MojoProof.Sem.AsyncGrid
import MojoProof.Sem.Schedule

/-!
# The GPUCore bridge over the grid with its `cp.async` copies

An `AGrid` step (`Sem.AGrid.Step`, MojoProof/Sem/AsyncGrid.lean) is an `OGrid` step, an issue or
wait of a copy, a `cp.async.mbarrier.arrive`, or the landing of a copy, which logs two accesses
of the issuing thread (`AGrid.landMem`, `AGrid.bulkMem`). Every reachable state so keeps the
facts `Bridge.trace_allowed` and `Bridge.trace_hsa` read, and at every reachable state whose
trace the core's `racy` calls race-free the bridges hold. The race freedom and the runs are
premises here; MojoProof/Bridge/AsyncKernel.lean discharges both at a kernel (`Kernel.ARaceFree`,
`Program.noBulk`, `Bridge.kernel_agrid`). The reading of a landing as two accesses
of the thread at the landing's position is docs/TRUST.md T43, for the non-bulk `cp.async` copies
only: a bulk copy, which PTX performs in the async proxy, has no event in GPUCore's PTX candidate,
so `Bridge.agrid_allowed` covers the runs of `AGrid.PlainStep`s, in which no bulk copy lands.

* `Trace.shaped_plain`: two plain accesses make a shaped trace;
* `OGrid.move_fits`: a grid step, or a move that keeps the memory and the number of threads,
  keeps the bridge's trace facts;
* `AGrid.cpAt_lt`, `AGrid.fireOA_move`, `AGrid.landMem_trace`, `AGrid.bulkMem_trace`,
  `AGrid.fit_land`: the facts of each kind of step;
* `AGrid.Step.fit`, `AGrid.reach_fit`, `AGrid.start_reach_fits`: for every launch, contexts that
  number the threads in their blocks and choice of the elected lane, every state reachable from
  `AGrid.init` of a start has its accesses by threads of the launch in their blocks and a shaped
  trace (`AGrid.Fit` adds that only threads of the grid have copies in flight);
* `AGrid.landBulk_bulk`, `AGrid.PlainStep`, `AGrid.PlainStep.not_landBulk`: a step from a state
  with no bulk copy in flight, from which no bulk copy lands;
* `Bridge.agrid_allowed`: for every program, kernel, launch, arguments, memory, address choice,
  oracle, choice of the elected lane and objects, at every state reachable by `AGrid.PlainStep`s
  whose trace is not racy, the candidate of `ofGrid` satisfies every clause of every `PTXOptions` and the candidate
  of `ofGridA` is `AMDConsistent` with no HSA race.

All of these cover every program.
-/

namespace MojoProof.Sem

open LLVM

/-- **Two plain accesses make a shaped trace**, for every pair of accesses that are not of
`!invariant.load` and not of an `atomicrmw`. -/
theorem Trace.shaped_plain {a b : Access} (ha : a.invariant = false ∧ a.atomic = none)
    (hb : b.invariant = false ∧ b.atomic = none) : Trace.Shaped [.access a, .access b] := by
  refine ⟨fun x hx hi => ?_, fun p x hp ho _ => ?_⟩
  · simp only [List.mem_cons, Event.access.injEq, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl
    · simp [ha.1] at hi
    · simp [hb.1] at hi
  · rcases p with _ | _ | p
    · simp only [List.getElem?_cons_zero, Option.some.injEq, Event.access.injEq] at hp
      subst hp; simp [ha.2] at ho
    · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
        Event.access.injEq] at hp
      subst hp; simp [hb.2] at ho
    · simp at hp

/-- **A grid step, or a move that keeps the memory and the number of threads, keeps the bridge's
trace facts**, for every launch, contexts that number the threads in their blocks and grids:
the accesses are by threads of the grid in their blocks (`Grid.ByThreads`) and the trace is
shaped, and the number of threads is kept. -/
theorem OGrid.move_fits {L : Launch} {c : Nat → Ctx} {g g' : Grid}
    (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩)
    (hm : Grid.Step L c g g' ∨ (g'.mem = g.mem ∧ g'.threads.size = g.threads.size))
    (hg : g.ByThreads L ∧ Trace.Shaped g.mem.trace.reverse) :
    (g'.ByThreads L ∧ Trace.Shaped g'.mem.trace.reverse) ∧ g'.threads.size = g.threads.size := by
  rcases hm with hs | ⟨hm, hz⟩
  · exact ⟨⟨hs.byThreads hc hg.1, hs.shaped hg.2⟩, hs.size⟩
  · refine ⟨⟨fun a ha => ?_, hm ▸ hg.2⟩, hz⟩
    rw [hm] at ha
    rw [hz]
    exact hg.1 a ha

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- The facts of `AGrid` state `y` the bridge reads, at launch `L`: its trace's accesses are by
threads of the grid in their blocks, the trace is shaped, and only threads of the grid have
`cp.async` jobs (`ptrs`) or bulk copies in flight. -/
def Fit (L : Launch) (y : AGrid) : Prop :=
  (y.og.g.ByThreads L ∧ Trace.Shaped y.og.g.mem.trace.reverse) ∧
    (∀ n, y.ptrs n ≠ [] → n < y.og.g.threads.size) ∧
    ∀ n, y.bulk n ≠ [] → n < y.og.g.threads.size

/-- A thread at a `cp.async` statement is a thread of the grid, for every contexts, state, thread
number and statement. -/
theorem cpAt_lt {y : AGrid} {n : Nat} {r : Thread × Frame × CpCall} (h : y.cpAt c n = some r) :
    n < y.og.g.threads.size := by
  by_contra hn
  have e : y.og.g.threads[n]? = none := by simp; omega
  simp [cpAt, e] at h

/-- **A completed call of `AGrid` is a grid step or keeps the memory and the number of threads**,
for every launch, contexts, choice of the elected lane, state, thread number and result: a
`cp.async.mbarrier.arrive` sets the thread and the objects; every other call is `OGrid.fire`'s
(`OGrid.fire_move`). -/
theorem fireOA_move {y : AGrid} {n : Nat} {x : OGrid} {a : Nat → List CpArr}
    (h : y.fireOA L c pick n = .ok (some (x, a))) :
    Grid.Step L c y.og.g x.g ∨ (x.g.mem = y.og.g.mem ∧ x.g.threads.size = y.og.g.threads.size) := by
  have ho : (y.og.fire L c pick n).map (Option.map (·, y.arr)) = .ok (some (x, a)) →
      Grid.Step L c y.og.g x.g ∨
        (x.g.mem = y.og.g.mem ∧ x.g.threads.size = y.og.g.threads.size) := fun h => by
    cases hr : y.og.fire L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | r
      · simp [hr, Except.map] at h
      · simp [hr, Except.map] at h
        obtain ⟨rfl, -⟩ := h
        exact OGrid.fire_move hr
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
          | (cases h; exact .inr ⟨rfl, Array.size_set! ..⟩))
  · exact ho h

/-- **A `cp.async` job's landing logs two accesses of its thread**, for every contexts, state,
thread number, job, numbered copies and result: the thread has jobs (`ptrs`), the threads are
kept, and the trace gains a read and then a write, plain accesses of the thread (`Mem.write`
logs nothing, `Mem.write_trace`). -/
theorem landMem_trace {y : AGrid} {n j : Nat} {s : NAsync} {x : OGrid} {later : List CpArr}
    (h : y.landMem c n j s = .ok (x, later)) :
    y.ptrs n ≠ [] ∧ x.g.threads = y.og.g.threads ∧ ∃ p q k k',
      x.g.mem.trace = .access ⟨(c n).who, p, k', true, none, false⟩ ::
        .access ⟨(c n).who, q, k, false, none, false⟩ :: y.og.g.mem.trace := by
  unfold landMem at h
  dsimp only at h
  rcases hpq : (y.ptrs n)[j]? with _ | ⟨p, q⟩
  · simp only [hpq] at h; cases h
  have hne : y.ptrs n ≠ [] := fun e => by simp [e] at hpq
  simp only [hpq] at h
  repeat' (first
    | (simp only [bind, Except.bind, pure, Except.pure] at h)
    | split at h)
  all_goals first
    | (cases h; done)
    | (cases h; exact ⟨hne, rfl, _, _, _, _, by
        simp only [Mem.log]; rw [Mem.write_trace ‹Mem.write _ _ _ _ _ _ _ = .ok _›]; rfl⟩)

/-- **A bulk copy's landing logs two accesses of its thread**, for every contexts, state, thread
number, copy and result: the threads are kept, and the trace gains the read of the source and
then the write of the destination, plain accesses of the thread. -/
theorem bulkMem_trace {y : AGrid} {n : Nat} {b : BulkJob} {x : OGrid}
    (h : y.bulkMem c n b = .ok x) :
    x.g.threads = y.og.g.threads ∧
      x.g.mem.trace = .access ⟨(c n).who, b.dst, b.size, true, none, false⟩ ::
        .access ⟨(c n).who, b.src, b.size, false, none, false⟩ :: y.og.g.mem.trace := by
  unfold bulkMem at h
  dsimp only at h
  repeat' (first
    | (simp only [bind, Except.bind, pure, Except.pure] at h)
    | split at h)
  all_goals first
    | (cases h; done)
    | (cases h; exact ⟨rfl, by
        simp only [Mem.log]; rw [Mem.write_trace ‹Mem.write _ _ _ _ _ _ _ = .ok _›]; rfl⟩)

/-- **A landing keeps the bridge's trace facts**, for every launch, contexts that number the
threads in their blocks, grids, thread of the grid and accesses: a grid whose threads are kept and
whose trace gains a plain read and then a plain write of that thread. -/
theorem fit_land {g g' : Grid} {n : Nat} {p q : Ptr} {k k' : Nat}
    (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) (hn : n < g.threads.size)
    (hg : g.ByThreads L ∧ Trace.Shaped g.mem.trace.reverse) (ht : g'.threads = g.threads)
    (htr : g'.mem.trace = .access ⟨(c n).who, p, k', true, none, false⟩ ::
        .access ⟨(c n).who, q, k, false, none, false⟩ :: g.mem.trace) :
    g'.ByThreads L ∧ Trace.Shaped g'.mem.trace.reverse := by
  refine ⟨fun a ha => ?_, ?_⟩
  · rw [ht]
    rw [htr] at ha
    simp only [List.mem_cons, Event.access.injEq] at ha
    rcases ha with rfl | rfl | ha
    · rw [hc]; exact ⟨hn, rfl⟩
    · rw [hc]; exact ⟨hn, rfl⟩
    · exact hg.1 a ha
  · rw [htr, List.reverse_cons, List.reverse_cons, List.append_assoc]
    exact hg.2.append (Trace.shaped_plain ⟨rfl, rfl⟩ ⟨rfl, rfl⟩)

/-- **Every `AGrid` step keeps `AGrid.Fit` and the number of threads**, for every launch, contexts
that number the threads in their blocks, choice of the elected lane and states (`OGrid.move_fits`
at `OGrid.advance_move` and `fireOA_move`, `fit_land` at `landMem_trace` and
`bulkMem_trace`). -/
theorem Step.fit (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {y z : AGrid}
    (h : Step L c pick y z) (hy : y.Fit L) :
    z.Fit L ∧ z.og.g.threads.size = y.og.g.threads.size := by
  obtain ⟨hf, hp, hb⟩ := hy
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
        have hm := OGrid.move_fits hc (OGrid.advance_move hr) hf
        exact ⟨⟨hm.1, fun m hm' => hm.2 ▸ hp m hm', fun m hm' => hm.2 ▸ hb m hm'⟩, hm.2⟩
    | some r =>
      obtain ⟨t, f, op⟩ := r
      have hn := cpAt_lt hcp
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
          have hz : (y.pass n t s ps bs).og.g.threads.size = y.og.g.threads.size :=
            Array.size_set! ..
          have hm := OGrid.move_fits (g := y.og.g) (g' := (y.pass n t s ps bs).og.g) hc
            (.inr ⟨rfl, hz⟩) hf
          refine ⟨⟨hm.1, fun m hm' => ?_, fun m hm' => ?_⟩, hz⟩ <;> rw [hz]
          · by_cases e : m = n
            · exact e ▸ hn
            · exact hp m (by simpa [pass, e] using hm')
          · by_cases e : m = n
            · exact e ▸ hn
            · exact hb m (by simpa [pass, e] using hm')
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | ⟨x, a⟩
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      have hm := OGrid.move_fits hc (fireOA_move hr) hf
      exact ⟨⟨hm.1, fun m hm' => hm.2 ▸ hp m hm', fun m hm' => hm.2 ▸ hb m hm'⟩, hm.2⟩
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
        obtain ⟨hne, ht, p, q, k, k', htr⟩ := landMem_trace hr
        have hz : x.g.threads.size = y.og.g.threads.size := by rw [ht]
        exact ⟨⟨fit_land hc (hp n hne) hf ht htr, fun m hm' => hz ▸ hp m hm',
          fun m hm' => hz ▸ hb m hm'⟩, hz⟩
  · unfold landBulk at h
    cases hbi : (y.bulk n)[i]? with
    | none => simp [hbi, pure, Except.pure] at h
    | some b =>
      have hne : y.bulk n ≠ [] := fun e => by simp [e] at hbi
      simp only [hbi] at h
      cases hr : y.bulkMem c n b with
      | error e => simp [hr, Except.map] at h
      | ok x =>
        simp [hr, Except.map] at h
        subst h
        obtain ⟨ht, htr⟩ := bulkMem_trace hr
        have hz : x.g.threads.size = y.og.g.threads.size := by rw [ht]
        refine ⟨⟨fit_land hc (hb n hne) hf ht htr, fun m hm' => hz ▸ hp m hm',
          fun m hm' => ?_⟩, hz⟩
        rw [hz]
        by_cases e : m = n
        · exact e ▸ hb n hne
        · exact hb m (by simpa [e] using hm')

/-- **Every state reachable in `AGrid` keeps `AGrid.Fit` and the number of threads**, for every
launch, contexts that number the threads in their blocks, choice of the elected lane and states
(`Step.fit`). -/
theorem reach_fit (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩) {y z : AGrid} (hy : y.Fit L)
    (h : Relation.ReflTransGen (Step L c pick) y z) :
    z.Fit L ∧ z.og.g.threads.size = y.og.g.threads.size := by
  induction h with
  | refl => exact ⟨hy, rfl⟩
  | tail _ hs ih =>
    have := hs.fit hc ih.1
    exact ⟨this.1, this.2.trans ih.2⟩

/-- **The premises of `Bridge.trace_allowed` at every `AGrid` state reachable from a start**, for
every program, kernel, launch, arguments, memory, address choice, oracle, choice of the elected
lane and objects: every access is by a thread of the launch in its block, and the trace is shaped
(`reach_fit` from `AGrid.init`, which has no copy in flight). -/
theorem start_reach_fits {prog : LLVM.Program} {fn : LLVM.Func} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g₀ : Grid} {o : Objs} {z : AGrid}
    (h : Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hz : Relation.ReflTransGen (Step L c pick) (init ⟨g₀, o⟩) z) :
    (∀ a, Event.access a ∈ z.og.g.mem.trace →
      a.who.thread < volume L.grid * volume L.block ∧ a.who.cta = a.who.thread / volume L.block) ∧
      Trace.Shaped z.og.g.mem.trace.reverse :=
  have hf := reach_fit (fun n => (Grid.start_ctx h n).2.1)
    ⟨⟨Grid.start_reach_byThreads h .refl, (Grid.start_reach_shaped h .refl 0).1⟩,
      fun _ e => absurd rfl e, fun _ e => absurd rfl e⟩ hz
  ⟨fun a ha => have hb := hf.1.1.1 a ha
    ⟨hb.1.trans_eq (hf.2.trans (Grid.start_size h)), hb.2⟩, hf.1.1.2⟩

/-- **A bulk copy lands only while one is in flight**, for every contexts, state, thread, index
and result: `landBulk` returns a state only at a copy of `y.bulk n`. -/
theorem landBulk_bulk {y z : AGrid} {n i : Nat} (h : y.landBulk c n i = .ok (some z)) :
    y.bulk n ≠ [] := by
  intro e
  simp [landBulk, e, pure, Except.pure] at h

/-- **A step with no bulk copy in flight**, for launch `L`, contexts `c` and the choice `pick` of
the elected lane: an `AGrid.Step` from a state in which no thread has a bulk copy in flight, so no
bulk copy lands (`PlainStep.not_landBulk`). The runs of these steps are those docs/TRUST.md T43
reads: a bulk copy's landing, which PTX performs in the async proxy, has no event in GPUCore's PTX
candidate. -/
def PlainStep (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (y z : AGrid) : Prop :=
  Step L c pick y z ∧ ∀ n, y.bulk n = []

/-- **No bulk copy lands from the source of a `PlainStep`**, for every launch, contexts, choice of
the elected lane and states (`landBulk_bulk`). -/
theorem PlainStep.not_landBulk {y z : AGrid} (h : PlainStep L c pick y z) (n i : Nat)
    (z' : AGrid) : y.landBulk c n i ≠ .ok (some z') :=
  fun e => landBulk_bulk e (h.2 n)

end AGrid

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore

/-- **Every race-free state of the grid with its non-bulk copies maps to allowed GPUCore
candidates**, for every program, kernel, launch, arguments, memory, address choice, oracle, choice
of the elected lane and objects: at every `AGrid` state reachable from `AGrid.init` of the start
by `AGrid.PlainStep`s (no bulk copy in flight before any step, so none lands) whose trace the
core's `racy` calls race-free, the candidate of `ofGrid` satisfies every clause of every
`PTXOptions` (`trace_allowed`) and the candidate of `ofGridA` is `AMDConsistent` with no HSA race
(`trace_hsa`), both at `AGrid.start_reach_fits`. The `cp.async` landings are read as in
docs/TRUST.md T43; a bulk copy's landing has no reading here. -/
theorem agrid_allowed {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {o : Sem.Objs} {z : Sem.AGrid}
    (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hz : Relation.ReflTransGen (Sem.AGrid.PlainStep L c pick) (Sem.AGrid.init ⟨g₀, o⟩) z)
    (hr : MojoProof.Core.racy Sem.sig (z.og.g.mem.trace.map (Sem.Event.toCore L)).reverse = false) :
    (∀ opt, (ofGrid L z.og.g).toCand.Allowed opt) ∧
      (ofGridA L z.og.g).toCand.AMDConsistent ∧ ¬ (ofGridA L z.og.g).toCand.HsaRace :=
  have hf := Sem.AGrid.start_reach_fits h
    (Relation.ReflTransGen.mono (fun _ _ (hs : Sem.AGrid.PlainStep L c pick _ _) => hs.1) _ _ hz)
  ⟨trace_allowed hf.1 hf.2 hr, trace_hsa hf.1 hf.2 hr⟩

end MojoProof.Bridge
