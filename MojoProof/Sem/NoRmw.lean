import MojoProof.Sem.KernelSC
import MojoProof.Sem.Bad
import MojoProof.Sem.SkelStep

/-!
# Programs without `atomicrmw` leave no exempt pair: the memory model's SC case without premise

The race check exempts only pairs of updates (`sigExempt`: both of kind `.rmw`), and the only
accesses of kind `.rmw` are those with an operation (`Access.kind`), which only an `atomicrmw`
statement logs (`Stmt.pending`; a step logs exactly its statement's pending accesses,
`step_pending`, and a fire only barriers, `Grid.fire_trace`). This module proves that, as an
invariant of `Grid.Step` for every program, launch and contexts, and draws the consequence.

* `Stmt.noRmw`, `Func.noRmw`, `Program.noRmw`: the statement is no `atomicrmw`; no statement of
  the function, or of any function of the program's module, is one. Decidable (`Bool`), so
  `decide` or `rfl` checks a concrete program.
* `step_frames`: a step's frames are of functions of the old frames or of the context's module
  (every step, context, thread and memory), so `Grid.FnsAll p` (every thread's frames are of
  functions with `p`) is kept by every `Grid.Step` when the contexts' modules' functions have `p`
  (`Grid.Step.fnsAll`, every predicate `p`).
* `Grid.Plain g`: no access of `g`'s trace has an operation. `Grid.Step.plain`: kept by every
  step of a grid whose threads' frames are of functions without `atomicrmw`.
* `Grid.Plain.exempt`: at a plain grid, no two accesses of its core trace are exempt.
* `Grid.start_noRmw`: a start of a program with `Program.noRmw` is plain with all frames of such
  functions; `Grid.start_exempt`: every grid it reaches has no exempt pair (every program,
  kernel, launch, arguments, memory, choice and oracle).
* `Grid.ModelSC'`, `Kernel.ModelSC` and `Kernel.Sound.sc`: the model's SC case with no premise
  on exempt pairs, for every program with `Program.noRmw` and every kernel, launch, arguments,
  memory, admission, observation and relation at which the kernel is sound (`Kernel.Sound.sc`,
  from `Kernel.Sound.consistent_sc`). MojoProof/Sem/ScCmd.lean's `model_sc` states it at named
  kernel theorems.

A program with an `atomicrmw` keeps the premise: MojoProofTest/MemModel.lean has a trace of two
exempt updates at which the model allows two bytes for one read.
-/

namespace MojoProof.Sem

open MojoProof.LLVM MojoProof.Core Relation

/-- Statement `st` is no `atomicrmw`. -/
def _root_.MojoProof.LLVM.Stmt.noRmw (st : Stmt) : Bool :=
  !(st.inst matches .atomicrmw ..)

/-- No statement of function `fn` is an `atomicrmw` (`Stmt.noRmw`). -/
def _root_.MojoProof.LLVM.Func.noRmw (fn : Func) : Bool :=
  fn.blocks.all fun b => b.stmts.all Stmt.noRmw

/-- No function of program `P`'s module has an `atomicrmw` statement (`Func.noRmw`). -/
def _root_.MojoProof.LLVM.Program.noRmw (P : Program) : Bool :=
  P.module.funcs.all Func.noRmw

/-- The functions of thread state `s`'s frames: those of its thread if it runs or waits. -/
def Status.fns : Status → List Func
  | .run t | .wait t .. => t.frames.map (·.fn)
  | .done => []

/-- Every function of every thread state's frames in grid `g` has `p`. -/
def Grid.FnsAll (p : Func → Bool) (g : Grid) : Prop :=
  ∀ (n : Nat) s, g.threads[n]? = some s → ∀ fn ∈ s.fns, p fn = true

/-- No access of grid `g`'s trace has an operation (none is by an `atomicrmw`). -/
def Grid.Plain (g : Grid) : Prop := ∀ a, Event.access a ∈ g.mem.trace → a.atomic = none

/-- **A step's frames are of functions it had or of the module**, for every context `c`, thread
`t` and memory `m`: every frame of the thread after a step that continues is of a function of one
of `t`'s frames (a statement and a block entry keep the frame's function, a return pops one) or
of a function of `c`'s module (a call pushes one). -/
theorem step_frames {c : Ctx} {t t' : Thread} {m m' : Mem} (h : step c t m = .ok (.next t' m')) :
    ∀ f ∈ t'.frames, f.fn ∈ t.frames.map (·.fn) ∨ f.fn ∈ c.prog.module.funcs := by
  obtain ⟨fs, k⟩ := t
  cases fs with
  | nil => cases h
  | cons f rest =>
  have top : f.fn ∈ (f :: rest).map (·.fn) := List.mem_map_of_mem List.mem_cons_self
  have low : ∀ g ∈ rest, g.fn ∈ (f :: rest).map (·.fn) :=
    fun g hg => List.mem_map_of_mem (List.mem_cons_of_mem _ hg)
  unfold step at h
  dsimp only at h
  generalize hB : f.fn.blocks.find? (·.label == f.label) = B at h
  cases B with
  | none => cases h
  | some b =>
  dsimp only at h
  by_cases hpc : f.pc < b.stmts.size
  · rw [dite_eq_left hpc] at h
    generalize hE : exec c (c.scope m f k) k f b.stmts[f.pc] = E at h
    cases E with
    | error => cases h
    | ok E =>
    cases E with
    | next f' m₁ =>
      cases h
      intro g hg
      rcases List.mem_cons.1 hg with rfl | hg
      · exact .inl ((exec_fn hE).1 ▸ top)
      · exact .inl (low g hg)
    | wait => cases h
    | call g args =>
      obtain ⟨_, _, _, _, _, hgf, _⟩ := exec_call hE
      repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
      all_goals cases h
      all_goals
        intro g' hg'
        rcases List.mem_cons.1 hg' with rfl | hg'
        · exact .inr (Array.mem_of_find?_eq_some hgf)
        · rcases List.mem_cons.1 hg' with rfl | hg'
          · exact .inl top
          · exact .inl (low g' hg')
  · rw [dite_eq_right hpc] at h
    repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
    all_goals cases h
    all_goals intro g hg
    all_goals first
      | (rcases List.mem_cons.1 hg with rfl | hg
         · simp only [Frame.branched, Frame.switched]
           exact .inl ((enter_fn ‹_›).1 ▸ top)
         · exact .inl (low g hg))
      | (rcases List.mem_cons.1 hg with rfl | hg
         · simp only [Frame.set_fn]
           exact .inl (low _ List.mem_cons_self)
         · exact .inl (low g (List.mem_cons_of_mem _ hg)))

/-- Resuming a thread keeps its frames' functions. -/
theorem Thread.resume_fns (t : Thread) (v : Option Val) :
    (t.resume v).frames.map (·.fn) = t.frames.map (·.fn) := by
  obtain ⟨_ | ⟨f, rest⟩, k⟩ := t
  · rfl
  · simp [Thread.resume, Frame.set_fn]

/-- **Every grid step keeps `Grid.FnsAll p`**, for every predicate `p`, launch `L` and contexts
`c` whose modules' functions all have `p`. -/
theorem Grid.Step.fnsAll {p : Func → Bool} {L : Launch} {c : Nat → Ctx}
    (hc : ∀ n, ∀ fn ∈ (c n).prog.module.funcs, p fn = true) {g g' : Grid}
    (h : Grid.Step L c g g') (hg : g.FnsAll p) : g'.FnsAll p := by
  obtain ⟨n, h | h⟩ := h
  · unfold Grid.advance at h
    split at h
    · rename_i t ht
      simp only [bind, Except.bind] at h
      split at h
      · cases h
      · rename_i r hr
        split at h <;> cases h
        · refine set!_inv (P := fun _ (s : Status) => ∀ fn ∈ s.fns, p fn = true) hg ?_
          intro fn hfn
          obtain ⟨f, hf, rfl⟩ := List.mem_map.1 hfn
          rcases step_frames hr f hf with h' | h'
          · exact hg n _ ht _ h'
          · exact hc n _ h'
        · exact set!_inv (P := fun _ (s : Status) => ∀ fn ∈ s.fns, p fn = true) hg
            (by simpa only [Status.fns] using hg n _ ht)
        · exact set!_inv (P := fun _ (s : Status) => ∀ fn ∈ s.fns, p fn = true) hg
            (by simp [Status.fns])
    · cases h
  · unfold Grid.fire at h
    repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
    all_goals cases h
    all_goals first
      | cases ‹throw _ = Except.ok _›
      | exact resumeAll_inv (P := fun _ s => ∀ fn ∈ s.fns, p fn = true) ‹_›
          (fun _ t _ _ _ r h _ => by simpa only [Status.fns, Thread.resume_fns] using h) hg

/-- A statement that is no `atomicrmw` logs no access with an operation, in every context and
scope. -/
theorem Stmt.pending_plain {c : Ctx} {s : Scope} {st : Stmt} (h : st.noRmw = true) :
    ∀ a, Event.access a ∈ st.pending c s → a.atomic = none := by
  intro a ha
  unfold LLVM.Stmt.pending at ha
  dsimp only at ha
  split at ha
  · split at ha
    · simp only [List.mem_singleton, Event.access.injEq] at ha
      subst ha; rfl
    · simp at ha
  · split at ha
    · simp only [List.mem_singleton, Event.access.injEq] at ha
      subst ha; rfl
    · simp at ha
  · simp_all [LLVM.Stmt.noRmw]
  · simp at ha

/-- **Every grid step keeps `Grid.Plain`** at a grid whose threads' frames are of functions with
no `atomicrmw` (`Grid.FnsAll Func.noRmw`), for every launch `L` and contexts `c`: a step logs its
statement's pending accesses, and a fire only a barrier. -/
theorem Grid.Step.plain {L : Launch} {c : Nat → Ctx} {g g' : Grid} (h : Grid.Step L c g g')
    (hf : g.FnsAll Func.noRmw) (hg : g.Plain) : g'.Plain := by
  obtain ⟨n, h | h⟩ := h
  · obtain ⟨t, ht, htr⟩ := Grid.advance_pending h
    intro a ha
    rw [htr, List.mem_append] at ha
    rcases ha with ha | ha
    · obtain ⟨_ | ⟨f, rest⟩, k⟩ := t
      · simp [Thread.pending] at ha
      · have hfn : f.fn.noRmw = true := hf n _ ht _ (List.mem_map_of_mem List.mem_cons_self)
        simp only [Thread.pending] at ha
        split at ha
        · rename_i b hb
          split at ha
          · rename_i st hst
            refine Stmt.pending_plain ?_ a ha
            simp only [LLVM.Func.noRmw, Array.all_eq_true_iff_forall_mem] at hfn
            exact hfn b (Array.mem_of_find?_eq_some hb) st (Array.mem_of_getElem? hst)
          · simp at ha
        · simp at ha
    · exact hg a ha
  · obtain ⟨_, i, _, _, _, htr⟩ := Grid.fire_trace h
    intro a ha
    rw [htr, List.mem_append] at ha
    rcases ha with ha | ha
    · split at ha <;> simp at ha
    · exact hg a ha

/-- Both invariants along every trace of `Grid.Step`, for contexts whose modules have no
`atomicrmw`. -/
theorem Grid.reach_plain {L : Launch} {c : Nat → Ctx}
    (hc : ∀ n, (c n).prog.noRmw = true) {g₀ g : Grid} (h : ReflTransGen (Grid.Step L c) g₀ g)
    (hf : g₀.FnsAll Func.noRmw) (hg : g₀.Plain) : g.FnsAll Func.noRmw ∧ g.Plain := by
  have hc' : ∀ n, ∀ fn ∈ (c n).prog.module.funcs, fn.noRmw = true := fun n fn hfn => by
    have := hc n
    simp only [LLVM.Program.noRmw, Array.all_eq_true_iff_forall_mem] at this
    exact this fn hfn
  induction h with
  | refl => exact ⟨hf, hg⟩
  | tail _ hs ih => exact ⟨hs.fnsAll hc' ih.1, hs.plain ih.1 ih.2⟩

/-- **A plain grid's trace has no exempt pair**, at every launch `L`: the exemption needs two
updates (`sigExempt`), and an access without an operation is no update (`Access.kind`). -/
theorem Grid.Plain.exempt {L : Launch} {g : Grid} (hg : g.Plain) :
    ∀ (i j : Nat) (a b : sig.Access),
      (g.mem.trace.map (Event.toCore L)).reverse[i]? = some (MojoProof.Core.Event.access a) →
      (g.mem.trace.map (Event.toCore L)).reverse[j]? = some (MojoProof.Core.Event.access b) →
      sig.exempt a b = false := by
  intro i _ a _ hi _
  obtain ⟨e, he, hea⟩ := List.mem_map.1 (List.mem_reverse.1 (List.mem_of_getElem? hi))
  cases e with
  | barrier => simp [Event.toCore] at hea
  | access x =>
    simp only [Event.toCore, MojoProof.Core.Event.access.injEq] at hea
    subst hea
    have hx := hg x he
    have hk : ∀ op, x.kind ≠ .rmw op := by
      intro op
      simp only [Access.kind, hx]
      split_ifs <;> simp
    show sigExempt _ _ = false
    unfold sigExempt
    split
    · exact absurd ‹_› (hk _)
    · rfl

/-- **A start of a program without `atomicrmw` meets both invariants**, for every kernel, launch,
arguments, memory, choice and oracle: its trace is empty (`Grid.start_trace`) and its threads run
the kernel, a function of the module (`Grid.start_run`). -/
theorem Grid.start_noRmw {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch ω = .ok (g, c)) (hP : prog.noRmw = true) :
    g.FnsAll Func.noRmw ∧ g.Plain := by
  refine ⟨fun j s hs => ?_, fun a ha => by simp [Grid.start_trace h] at ha⟩
  obtain ⟨-, f', as, t, he, ht, rfl⟩ := Grid.start_run h j s hs
  have hf' : f'.noRmw = true := by
    simp only [Program.noRmw] at hP
    exact Array.all_eq_true'.1 hP _ (Array.mem_of_find?_eq_some (Program.entry_find he).1)
  intro fn hfn
  unfold Thread.start at ht
  split at ht
  · cases ht
    simp only [Status.fns, List.map_cons, List.map_nil, List.mem_singleton] at hfn
    exact hfn ▸ hf'
  · cases ht

/-- **No grid a start of a program without `atomicrmw` reaches has an exempt pair**, for every
program with `Program.noRmw`, kernel, launch, arguments, memory, choice and oracle. -/
theorem Grid.start_exempt {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g g' : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch ω = .ok (g, c)) (hP : prog.noRmw = true)
    (hg : ReflTransGen (Grid.Step L c) g g') :
    ∀ (i j : Nat) (a b : sig.Access),
      (g'.mem.trace.map (Event.toCore L)).reverse[i]? = some (MojoProof.Core.Event.access a) →
      (g'.mem.trace.map (Event.toCore L)).reverse[j]? = some (MojoProof.Core.Event.access b) →
      sig.exempt a b = false :=
  have h₀ := Grid.start_noRmw h hP
  (Grid.reach_plain (fun n => (Grid.start_ctx h n).1 ▸ hP) hg h₀.1 h₀.2).2.exempt

/-- The memory model allows only the sequentially consistent result at every grid that `g`
reaches under launch `L` and contexts `c`: every assignment `rd` of the bytes read that the model
allows (`Consistent`), from every initial bytes `m₀` and written bytes `wr`, is the sequentially
consistent one (`SC`). `Grid.ModelSC` with no premise on exempt pairs. -/
def Grid.ModelSC' (L : Launch) (c : Nat → Ctx) (g : Grid) : Prop :=
  ∀ g', ReflTransGen (Grid.Step L c) g g' →
    ∀ (m₀ : sig.Loc → sig.Byte) (wr rd : Nat → sig.Loc → sig.Byte),
      Consistent sig (g'.mem.trace.map (Event.toCore L)).reverse m₀ wr rd →
      SC sig (g'.mem.trace.map (Event.toCore L)).reverse m₀ wr rd

/-- At every address choice `ch` and oracle `ω` that `adm` admits, the launch of kernel `fn` of
program `prog` at launch `L`, arguments `args` and memory `m` starts at a grid `g` with contexts
`c` at which every result the memory model allows, at every grid `g` reaches, is the
sequentially consistent one (`Grid.ModelSC'`). -/
def Kernel.ModelSC (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch ω, adm ch ω →
    ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c) ∧ Grid.ModelSC' L c g

/-- **A sound kernel of a program without `atomicrmw` runs in the model's SC case**, with no
premise on exempt pairs (`Kernel.ModelSC`): for every program `prog` with `Program.noRmw`, kernel
`fn`, launch `L`, arguments `args`, memory `m`, admission `adm`, observation `obs` and relation
`R` at which the kernel is sound, at every address choice and oracle that `adm` admits, every
result the memory model allows at every grid the launch reaches is the sequentially consistent
one. From `Kernel.Sound.consistent_sc` and `Grid.start_exempt`. -/
theorem Kernel.Sound.sc {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.Sound prog fn L args m adm obs R)
    (hP : prog.noRmw = true) : Kernel.ModelSC prog fn L args m adm := fun _ _ ha => by
  obtain ⟨g, c, hs, hM⟩ := h.consistent_sc ha
  exact ⟨g, c, hs, fun g' hg => hM g' hg (Grid.start_exempt hs hP hg)⟩

end MojoProof.Sem
