import MojoProof.Bridge.AMD
import MojoProof.Sem.ObjSound
import MojoProof.Sem.Confluence

/-!
# The GPUCore bridge over the grid with its objects

A step of the grid with its objects (`Sem.OGrid.Step`, MojoProof/Sem/ObjGrid.lean) either is a
step of the grid (`Sem.Grid.Step`) or runs an object operation, which changes the threads (not
their number) and the objects but not the memory (`OGrid.Step.move`). The trace of every
reachable state so has the facts `Bridge.trace_allowed` and `Bridge.trace_hsa` read
(`OGrid.start_reach_fits`), and the race freedom of `Sem.OGrid.Sound` is over that trace, so the
bridges of MojoProof/Bridge/PTX.lean and MojoProof/Bridge/AMD.lean hold at every reachable state:

* `OGrid.advance_move`, `OGrid.fire_move`, `OGrid.Step.move`: for every launch, contexts and
  choice of the elected lane, an `OGrid` step is a grid step or keeps the memory and the number
  of threads;
* `Grid.Step.shaped`: for every launch and contexts, a grid step keeps `Trace.Shaped`;
* `OGrid.reach_fits`, `OGrid.start_reach_fits`: every state reachable from a start has its
  accesses by threads of the launch in their blocks and a shaped trace;
* `ogrid_allowed`: at every reachable state whose trace the core's `racy` calls race-free, the
  candidate of `ofGrid` satisfies every clause of every `PTXOptions` (`PTX.tsc_ptx95`) and the
  candidate of the fenced AMD map `ofGridA` is `AMDConsistent` with no `Cand.HsaRace`;
* `kernel_ogrid`: for every kernel sound with its objects (`Sem.Kernel.OSound`) and admitted
  choice and oracle, at every choice of the elected lane, every reachable state has both and the
  kernel's promise holds when the grid is done;
* `orunsOf`, `oruns`, `kernelOProg`, `kernel_ogrid_consistent`: the PTX program of a kernel's runs
  over the grid with its objects (`PTX.Prog.ofTraces`, as `Bridge.kernelProg` is of its grid
  runs), and for a kernel sound with its objects every execution of it is consistent under
  `PTX95` (`PTX95.tsc`);
* `kernelOProgA`, `kernel_ogrid_amd`: the same runs read by the AMD event map, and for a kernel
  sound with its objects whose reachable atomics are aligned, `AMD` applies to that program and
  every execution of it is consistent under `AMD` (`traces_amdContract`);
* `start_aligned`, `ostart_aligned`: at a start of a program without `atomicrmw`
  (`Program.noRmw`), every grid reachable by `Grid.Step`, and with no object operation every state
  reachable over the grid with its objects, has its atomics aligned (it has none), the premise
  `hal` of `kernel_amdContract` and `kernel_ogrid_amd`.

All of these cover every program. The bulk copies of the async proxy (`AsyncEv`, the tensor
memory accelerator) are not mapped: GPUCore's PTX candidate has no `mbarrier` or async-proxy job
event, so their ordering by transaction counts has no clause to meet. MojoProofTest/BridgeObj.lean
has the instance.
-/

namespace MojoProof.Sem.OGrid

open LLVM

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **A thread's move of the grid with its objects is a grid step or keeps the memory**, for every
launch, contexts, states and thread number: the move at an mbarrier form of inline assembly
(`pass`) sets the thread and keeps the memory; every other move, `cp.async` among them, is
`Grid.advance` at the grid (`lifts_lift`). -/
theorem advance_move {x y : OGrid} {n : Nat} (h : x.advance L c n = .ok (some y)) :
    Grid.Step L c x.g y.g ∨ (y.g.mem = x.g.mem ∧ y.g.threads.size = x.g.threads.size) := by
  have hl : lift (x.g.advance c n) x.o = .ok (some y) → Grid.Step L c x.g y.g ∨
      (y.g.mem = x.g.mem ∧ y.g.threads.size = x.g.threads.size) := fun hr =>
    .inl ⟨n, .inl ((lifts_lift.1 y).1 hr).1⟩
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
    | (cases h; exact .inr ⟨rfl, Array.size_set! ..⟩)

/-- **A completed call of the grid with its objects is a grid step or keeps the memory**, for every
launch, contexts, choice of the elected lane, states and thread number: an object call
(`mbarrier` and the warp calls `OGrid.fire` gives a meaning, by `resumeAll`) changes the
threads, not their number, and the objects; every other call is `Grid.fire` at the grid. -/
theorem fire_move {x y : OGrid} {n : Nat} (h : x.fire L c pick n = .ok (some y)) :
    Grid.Step L c x.g y.g ∨ (y.g.mem = x.g.mem ∧ y.g.threads.size = x.g.threads.size) := by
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
    | (cases h; exact .inr ⟨rfl, rfl⟩)
    | (cases h; exact .inr ⟨rfl, resumeAll_size ‹_›⟩)
    | (rename_i v hv; cases v <;> cases h; exact .inl ⟨n, .inr hv⟩)

/-- **Every step of the grid with its objects is a grid step or keeps the memory and the number of
threads**, for every launch, contexts and choice of the elected lane (`advance_move`,
`fire_move`). -/
theorem Step.move {x y : OGrid} (h : Step L c pick x y) :
    Grid.Step L c x.g y.g ∨ (y.g.mem = x.g.mem ∧ y.g.threads.size = x.g.threads.size) := by
  obtain ⟨n, h | h⟩ := h
  exacts [advance_move h, fire_move h]

end MojoProof.Sem.OGrid

namespace MojoProof.Sem

/-- **A grid step keeps the trace shaped**, for every launch, contexts and grids: the step appends
a thread's pending accesses (`Grid.pending_shaped`) or a completed call's accesses
(`Grid.fired_shaped`). -/
theorem Grid.Step.shaped {L : Launch} {c : Nat → Ctx} {g g' : Grid} (h : Grid.Step L c g g')
    (hs : Trace.Shaped g.mem.trace.reverse) : Trace.Shaped g'.mem.trace.reverse := by
  obtain ⟨k, h | h⟩ := h
  · obtain ⟨t, s, m', -, rfl, htr, -⟩ := Grid.advance_set h
    simp only [htr, List.reverse_append]
    exact hs.append (Grid.pending_shaped c _ k)
  · obtain ⟨_, _, _, _, _, hm, _⟩ := Grid.fire_frame h
    simp only [hm, List.reverse_append]
    exact hs.append (Grid.fired_shaped L _ k)

/-- **Every state reachable in the grid with its objects keeps the trace facts of the bridge**, for
every launch, contexts that number the threads in their blocks, choice of the elected lane and
states: the accesses are by threads of the grid in their blocks (`Grid.ByThreads`), the trace is
shaped, and the number of threads is kept (`OGrid.Step.move`, `Grid.Step.byThreads`,
`Grid.Step.shaped`, `Grid.Step.size`). -/
theorem OGrid.reach_fits {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat} {x y : OGrid}
    (hc : ∀ n, (c n).who = ⟨n, n / volume L.block⟩)
    (hx : x.g.ByThreads L ∧ Trace.Shaped x.g.mem.trace.reverse)
    (h : Relation.ReflTransGen (OGrid.Step L c pick) x y) :
    (y.g.ByThreads L ∧ Trace.Shaped y.g.mem.trace.reverse) ∧
      y.g.threads.size = x.g.threads.size := by
  induction h with
  | refl => exact ⟨hx, rfl⟩
  | tail _ hs ih =>
    obtain ⟨⟨hb, hsh⟩, hsz⟩ := ih
    rcases hs.move with hg | ⟨hm, hz⟩
    · exact ⟨⟨hg.byThreads hc hb, hg.shaped hsh⟩, hg.size.trans hsz⟩
    · refine ⟨⟨fun a ha => ?_, hm ▸ hsh⟩, hz.trans hsz⟩
      rw [hm] at ha
      rw [hz]
      exact hb a ha

/-- **The premises of `Bridge.trace_allowed` at every state reachable from a start**, for every
program, kernel, launch, arguments, memory, address choice, oracle, choice of the elected lane and
objects: every access is by a thread of the launch in its block, and the trace is shaped
(`OGrid.reach_fits` at `Grid.start_ctx`, `Grid.start_size`). -/
theorem OGrid.start_reach_fits {prog : LLVM.Program} {fn : LLVM.Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g₀ : Grid}
    {c : Nat → Ctx} {pick : Nat → Nat → Nat} {o : Objs} {y : OGrid}
    (h : Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hy : Relation.ReflTransGen (OGrid.Step L c pick) ⟨g₀, o⟩ y) :
    (∀ a, Event.access a ∈ y.g.mem.trace →
      a.who.thread < volume L.grid * volume L.block ∧ a.who.cta = a.who.thread / volume L.block) ∧
      Trace.Shaped y.g.mem.trace.reverse :=
  have hf := OGrid.reach_fits (fun n => (Grid.start_ctx h n).2.1)
    ⟨Grid.start_reach_byThreads h .refl, (Grid.start_reach_shaped h .refl 0).1⟩ hy
  ⟨fun a ha => have hb := hf.1.1 a ha
    ⟨hb.1.trans_eq (hf.2.trans (Grid.start_size h)), hb.2⟩, hf.1.2⟩

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore

/-- **Every race-free state of the grid with its objects maps to allowed GPUCore candidates**, for
every program, kernel, launch, arguments, memory, address choice, oracle, choice of the elected
lane and objects: at every state reachable from the start whose trace the core's `racy` calls
race-free, the candidate of `ofGrid` satisfies every clause of every `PTXOptions`
(`trace_allowed`) and the candidate of `ofGridA` is `AMDConsistent` with no HSA race
(`trace_hsa`), both at `OGrid.start_reach_fits`. -/
theorem ogrid_allowed {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {o : Sem.Objs} {y : Sem.OGrid}
    (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hr : MojoProof.Core.racy Sem.sig (y.g.mem.trace.map (Sem.Event.toCore L)).reverse = false)
    (hy : Relation.ReflTransGen (Sem.OGrid.Step L c pick) ⟨g₀, o⟩ y) :
    (∀ opt, (ofGrid L y.g).toCand.Allowed opt) ∧
      (ofGridA L y.g).toCand.AMDConsistent ∧ ¬ (ofGridA L y.g).toCand.HsaRace :=
  have hf := Sem.OGrid.start_reach_fits h hy
  ⟨trace_allowed hf.1 hf.2 hr, trace_hsa hf.1 hf.2 hr⟩

/-- **A kernel sound with its objects has allowed GPUCore candidates at every reachable state**, for
every program, kernel, launch, arguments, memory, admission, observation and relation with
`Sem.Kernel.OSound` and every admitted address choice and oracle: the start succeeds, and at
every choice of the elected lane every reachable state has the candidates of `ogrid_allowed` (by
the race freedom of `Sem.OGrid.Sound`) and the kernel's promise when the grid is done. -/
theorem kernel_ogrid {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.OSound prog fn L args m adm obs R)
    {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ pick y, Relation.ReflTransGen (Sem.OGrid.Step L c pick) ⟨g₀, Sem.Objs.empty⟩ y →
        ((∀ opt, (ofGrid L y.g).toCand.Allowed opt) ∧
          (ofGridA L y.g).toCand.AMDConsistent ∧ ¬ (ofGridA L y.g).toCand.HsaRace) ∧
        (MojoProof.Core.Done Sem.sig (y.g, L, c) → ∃ v, obs y.g.mem = some v ∧ R v) :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun pick y hy =>
    ⟨ogrid_allowed hs ((hS pick).raceFree y hy) hy, (hS pick).post y hy⟩⟩

/-- The event maps by `f` of the runs over the grid with its objects of kernel `fn` of `prog`
launched with `L` on `args` and `m`: the interleavings `f L y.g` of the states `y` reachable by
`Sem.OGrid.Step` from the start's grid with no object, at every address choice and oracle that
`adm` admits and every choice of the elected lane. `oruns` is the case `ofGrid`;
`kernelOProgA` reads the case `ofGridA`. -/
def orunsOf (f : Sem.Launch → Sem.Grid → PTX.Interleaving) (prog : LLVM.Program)
    (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val) (m : Sem.Mem)
    (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : Set PTX.Interleaving :=
  {tr | ∃ ch ω g₀ c pick y, adm ch ω ∧ Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
    Relation.ReflTransGen (Sem.OGrid.Step L c pick) ⟨g₀, Sem.Objs.empty⟩ y ∧ tr = f L y.g}

/-- The event maps of the runs over the grid with its objects of kernel `fn` of `prog` launched
with `L` on `args` and `m`: the event maps (`ofGrid`) of the grids of the states reachable by
`Sem.OGrid.Step` from the start's grid with no object, at every address choice and oracle that
`adm` admits and every choice of the elected lane (`orunsOf ofGrid`). -/
def oruns (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : Set PTX.Interleaving :=
  orunsOf ofGrid prog fn L args m adm

/-- The PTX program of kernel `fn` of `prog` launched with `L` on `args` and `m` under `adm`, over
the grid with its objects: its candidates at every GPUCore launch are those of the valid event
maps of its runs (`oruns`, `PTX.Prog.ofTraces`). The GPUCore launch is not read: MojoProof's
launch `L` fixes the grid. -/
def kernelOProg (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => oruns prog fn L args m adm

/-- **The PTX program of a kernel sound with its objects is consistent under `PTX95`**, for every
program, kernel, launch, arguments, memory, admission, observation and relation such that the
kernel is sound with its objects (`Sem.Kernel.OSound`), every observations `O` of its PTX program
over the grid with its objects (`kernelOProg`), option `o`, GPUCore launch and execution `X` of
the program in `ptxSpace`: `X` satisfies the clauses of `PTX95 o` (`PTX95.tsc` at
`trace_noRace`). Every candidate of `kernelOProg` is the event map of a state reachable at an
admitted address choice, oracle and choice of the elected lane, and that state's trace is race
free (`Sem.OGrid.Sound`). -/
theorem kernel_ogrid_consistent {β : Type} {prog : LLVM.Program} {fn : LLVM.Func}
    {L : Sem.Launch} {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.OSound prog fn L args m adm obs R)
    {O : PTX.SpaceObs (kernelOProg prog fn L args m adm)} {o : PTXOptions} {K : Launch}
    (X : (PTX.ptxSpace (kernelOProg prog fn L args m adm) O).Exec K) :
    (PTX95 (kernelOProg prog fn L args m adm) O o).Consistent X := by
  obtain ⟨tr, ⟨ch, ω, g₀, c, pick, y, ha, hs, hy, rfl⟩, hv, hX⟩ := X.2
  obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
  have e := hs.symm.trans hs'
  simp only [Except.ok.injEq, Prod.mk.injEq] at e
  obtain ⟨rfl, rfl⟩ := e
  refine PTX95.tsc X hX hv ?_
  rw [hX]
  have hf := Sem.OGrid.start_reach_fits hs hy
  exact trace_noRace hf.1 hf.2 ((hS pick).raceFree y hy) _ _

/-- The PTX program of kernel `fn` of `prog` launched with `L` on `args` and `m` under `adm`, over
the grid with its objects, read by the AMD event map: its candidates at every GPUCore launch are
those of the valid AMD event maps (`ofGridA`) of its runs (`orunsOf`, `PTX.Prog.ofTraces`). The
GPUCore launch is not read. -/
def kernelOProgA (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => orunsOf ofGridA prog fn L args m adm

/-- **`AMD` applies to a kernel sound with its objects whose atomics are aligned, and its
executions are consistent**, for every program, kernel, launch, arguments, memory, admission,
observation and relation such that the kernel is sound with its objects (`Sem.Kernel.OSound`) and
every state reachable over the grid with its objects at every admitted run and choice of the
elected lane has its `atomicrmw` accesses aligned in their blocks (`hal`, `AtomicsAligned`), every
observations `O` of its AMD-read PTX program over the grid with its objects (`kernelOProgA`) and
GPUCore launch `K`: `AMD` applies at `K` (`AMDWellDefined`) and every execution of the program in
`ptxSpace` satisfies `AMD`'s clauses (`traces_amdContract` at the race freedom of
`Sem.OGrid.Sound` and the trace facts of `OGrid.start_reach_fits`), as `kernel_amdContract` over
the grid's steps. -/
theorem kernel_ogrid_amd {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.OSound prog fn L args m adm obs R)
    (hal : ∀ ch ω g₀ c pick y, adm ch ω → Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) →
      Relation.ReflTransGen (Sem.OGrid.Step L c pick) ⟨g₀, Sem.Objs.empty⟩ y →
        AtomicsAligned y.g.mem.trace.reverse)
    {O : PTX.SpaceObs (kernelOProgA prog fn L args m adm)} {K : Launch} :
    (AMD (kernelOProgA prog fn L args m adm) O).Applies K ∧
      ∀ X : (PTX.ptxSpace (kernelOProgA prog fn L args m adm) O).Exec K,
        (AMD (kernelOProgA prog fn L args m adm) O).Consistent X :=
  traces_amdContract fun _ htr => by
    obtain ⟨ch, ω, g₀, c, pick, y, ha, hs, hy, e⟩ := htr
    obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Except.ok.inj (hs.symm.trans hs'))
    have hf := Sem.OGrid.start_reach_fits hs hy
    exact ⟨y.g, e, hf.1, hf.2, (hS pick).raceFree y hy, hal ch ω g₀ c pick y ha hs hy⟩

/-- **Every grid a start of a program without `atomicrmw` reaches has its atomics aligned**, for
every program with `LLVM.Program.noRmw`, kernel, launch, arguments, memory, address choice and
oracle: its trace has no `atomicrmw` access (`Sem.Grid.reach_plain` at `Sem.Grid.start_noRmw`). -/
theorem start_aligned {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ g : Sem.Grid}
    {c : ℕ → Sem.Ctx} (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hP : prog.noRmw = true) (hg : Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g) :
    AtomicsAligned g.mem.trace.reverse := fun a ha hs => by
  have h₀ := Sem.Grid.start_noRmw h hP
  have := (Sem.Grid.reach_plain (fun n => (Sem.Grid.start_ctx h n).1 ▸ hP) hg h₀.1 h₀.2).2 a
    (List.mem_reverse.1 ha)
  simp [this] at hs

/-- **Every state a start of a program without object operation or `atomicrmw` reaches over the
grid with its objects has its atomics aligned**, for every program with `LLVM.Program.noObj` and
`LLVM.Program.noRmw`, kernel, launch, arguments, memory, address choice, oracle and choice of the
elected lane (`start_aligned` at `Sem.OGrid.reach_plain`). -/
theorem ostart_aligned {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {y : Sem.OGrid}
    (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c)) (hP : prog.noObj = true)
    (hR : prog.noRmw = true)
    (hy : Relation.ReflTransGen (Sem.OGrid.Step L c pick) ⟨g₀, Sem.Objs.empty⟩ y) :
    AtomicsAligned y.g.mem.trace.reverse :=
  have ⟨hc, hg, hac⟩ := Sem.Grid.start_noObj h hP
  start_aligned h hR ((Sem.OGrid.reach_plain hc hg hac Sem.Objs.empty_idle).1 hy).1

end MojoProof.Bridge
