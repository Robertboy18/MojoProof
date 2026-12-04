import MojoProof.Sym.TraceStep
import MojoProof.Sem.Slots

/-!
# A frame's trace along its run: the decisions of the blocks it took

`Frame.trace` (MojoProof/Sem/Thread.lean) holds a frame's decisions, newest first. Along a run of
one frame, with no call and no return, it is the decisions of the edges between the blocks the
frame took (`Term.dec` of each block's terminator), newest first, before the trace the run
started with. That is step 7 of docs/proofs/safe.md's plan for the theorem on the control graph
("The trace as `dec`"), for every program:

* `Frame.set_trace` and `exec_trace`: setting a register, and every statement that continues,
  keep the frame's trace.
* `step_stmt_trace`: a step at a statement either continues in the frame, at its block, at the
  next position and with its trace, or calls, and the callee's frame starts with no decision
  above the caller's frame, which keeps its trace. With `step_term_trace`
  (MojoProof/Sym/TraceStep.lean) for the terminators, every kind of step is covered but `ret`.
* `pathDec fn w`: the decisions of the edges of a list `w` of labels, newest first.
* `FrameSteps c t m w t' m'`: steps of one frame (no call, no return) with `w` the labels of the
  blocks it took, in order; `steps_trace`: its last frame is in the first's function, above the
  same frames, and its trace is `pathDec fn w` before the first's.
* `frameSteps?` runs a frame's steps to its `ret` (not taken) and gives the blocks it took;
  `frameSteps?_sound`: what it gives is a `FrameSteps`.

The instance, on the counting loop of MojoProofTest/SymLoop.lean at two trip counts, is in
MojoProofTest/TraceRun.lean.
-/

namespace MojoProof.Sem

open LLVM

/-- **Setting a register keeps the frame's trace**, for every frame, register, value and
operands. -/
theorem Frame.set_trace (f : Frame) (r : Option Nat) (v : Option Val) (prod : Option (Val × Val)) :
    (f.set r v prod).trace = f.trace := by
  unfold Frame.set
  split <;> rfl

/-- **A statement that continues keeps the frame's trace**: for every context, scope, step count,
frame `f` and statement whose `exec` continues with frame `f'`, `f'.trace = f.trace`; only a
terminator's step records a decision (`Sym.step_term_trace`). -/
theorem exec_trace {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    (h : exec c s k f st = .ok (.next f' m')) : f'.trace = f.trace := by
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first | rfl | exact Frame.set_trace ..

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A statement's step keeps the frame's block and trace, or calls.** For every context `c`,
thread `t` whose top frame `f` above `rest` is at a statement of its block `b` (`f.pc` below
`b.stmts.size`) and memory `m`: if `step` gives `.next t₂ m₂`, then either `t₂`'s frames are
`f' :: rest` with `f'` in `f`'s function, at `f`'s block, at the next position and with `f`'s
trace, or the statement called a function: `t₂`'s frames are the callee's frame, whose trace is
empty, above `f` with the call's position recorded (`Frame.calls`) and its trace kept, above
`rest`. -/
theorem step_stmt_trace {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) :
    (∃ f', t₂.frames = f' :: rest ∧ f'.fn = f.fn ∧ f'.label = f.label ∧ f'.pc = f.pc + 1 ∧
      f'.trace = f.trace) ∨
    ∃ g, t₂.frames = g :: { f with calls := (f.label, f.pc) :: f.calls } :: rest ∧
      g.trace = [] := by
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at hs
  simp only [hb, hpc, ↓reduceDIte] at hs
  cases he : exec c (c.scope m f k) k f b.stmts[f.pc] with
  | error e => rw [he] at hs; cases hs
  | ok r =>
    rw [he] at hs
    cases r with
    | next f' m' =>
      simp only [bind, Except.bind, pure, Except.pure, Except.ok.injEq, Step.next.injEq] at hs
      obtain ⟨rfl, -⟩ := hs
      exact .inl ⟨f', rfl, (exec_fn he).1, (exec_pos he).1, (exec_pos he).2, exec_trace he⟩
    | wait i xs d =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      cases hs
    | call g xs =>
      refine .inr ?_
      simp only [bind, Except.bind, pure, Except.pure] at hs
      repeat' split at hs
      all_goals first
        | (cases hs; done)
        | (simp only [Except.ok.injEq, Step.next.injEq] at hs
           obtain ⟨rfl, -⟩ := hs
           exact ⟨_, rfl, rfl⟩)

/-- **The decisions of a path of blocks**, newest first, for every function `fn` and list `w` of
labels: for each edge `(u, v)` of `w` (two consecutive labels), the decision `Term.dec u v` of
the terminator of `fn`'s block `u` (the first with its label, as `step` finds it; none if no
block has it), the last edge's first. A `br` and a conditional branch whose two targets are one
block decide nothing. -/
def pathDec (fn : Func) : List Nat → List (Nat × Nat)
  | u :: v :: w => pathDec fn (v :: w) ++
      ((fn.blocks.find? (·.label == u)).map fun b => b.term.dec u v).getD []
  | _ => []

/-- **Steps of one frame along the blocks `w`**: steps in context `c` from thread `t` on memory
`m` to `t'` on `m'`, each of which continues the thread with its top frame, neither a call nor a
return, with `w` the labels of the blocks the top frame took, in order (a block once for each
time it is entered): a statement's step that keeps the number of frames keeps the list, and a
terminator's step other than a `ret` puts its block's label in front of the list of the run from
the block it entered. -/
inductive FrameSteps (c : Ctx) : Thread → Mem → List Nat → Thread → Mem → Prop
  /-- No step: the top frame's block alone. -/
  | refl {t : Thread} {f : Frame} {rest : List Frame} (m : Mem) (hf : t.frames = f :: rest) :
      FrameSteps c t m [f.label] t m
  /-- A statement's step that keeps the number of frames (no call), then the run. -/
  | stmt {t t₁ t₂ : Thread} {m m₁ m₂ : Mem} {f : Frame} {rest : List Frame} {b : LLVM.Block}
      {w : List Nat} (hf : t.frames = f :: rest)
      (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
      (hs : step c t m = .ok (.next t₁ m₁)) (hn : t₁.frames.length = t.frames.length)
      (h : FrameSteps c t₁ m₁ w t₂ m₂) : FrameSteps c t m w t₂ m₂
  /-- A terminator's step other than a `ret`, then the run from the block it entered. -/
  | term {t t₁ t₂ : Thread} {m m₁ m₂ : Mem} {f : Frame} {rest : List Frame} {b : LLVM.Block}
      {w : List Nat} (hf : t.frames = f :: rest)
      (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
      (hr : ∀ rv, b.term ≠ .ret rv) (hs : step c t m = .ok (.next t₁ m₁))
      (h : FrameSteps c t₁ m₁ w t₂ m₂) : FrameSteps c t m (f.label :: w) t₂ m₂

/-- **A frame's trace along its run**: for every context `c`, steps `FrameSteps c t m w t' m'`
of one frame along the blocks `w` and thread `t` with top frame `f` above `rest`, `t'`'s frames
are `f' :: rest`, `f'` in `f`'s function, `w` goes from `f`'s block to `f'`'s, and `f'.trace` is
the decisions of `w`'s edges (`pathDec`), newest first, before `f.trace`: by induction on the
steps, `step_stmt_trace` at each statement (one that keeps the number of frames is no call) and
`step_term_trace` at each terminator. -/
theorem steps_trace {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest →
      ∃ f', t'.frames = f' :: rest ∧ f'.fn = f.fn ∧ w.head? = some f.label ∧
        w.getLast? = some f'.label ∧ f'.trace = pathDec f.fn w ++ f.trace := by
  induction h with
  | refl m hf =>
    intro f rest h'
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    exact ⟨_, hf, rfl, rfl, rfl, by simp only [pathDec, List.nil_append]⟩
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hs hn _ ih =>
    intro f rest h'
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, hl, -, htr⟩ | ⟨g, h₁, -⟩
    · obtain ⟨f', h', hfn', hw, hl', htr'⟩ := ih h₁
      exact ⟨f', h', hfn'.trans hfn, hl ▸ hw, hl', by rw [htr', hfn, htr]⟩
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hr hs _ ih =>
    intro f rest h'
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    obtain ⟨f₁, h₁, hfn, htr⟩ := step_term_trace hf hb hpc hr hs
    obtain ⟨f', h', hfn', hw, hl', htr'⟩ := ih h₁
    obtain ⟨w', rfl⟩ : ∃ w', w = f₁.label :: w' := by
      cases w with
      | nil => cases hw
      | cons u w' =>
        obtain rfl := Option.some.inj hw
        exact ⟨w', rfl⟩
    refine ⟨f', h', hfn'.trans hfn, rfl, ?_, ?_⟩
    · rw [List.getLast?_cons_cons]
      exact hl'
    · rw [htr', htr, hfn]
      simp only [pathDec, hb, Option.map_some, Option.getD_some, List.append_assoc]

/-- **A frame's steps to its `ret`**, evaluated: from thread `t` on memory `m` in context `c`, at
most `fuel` steps, each of which continues the thread with its top frame (a statement's that
keeps the number of frames, or a terminator's), until the top frame is at a `ret` (not taken):
the labels of the blocks the frame took, in order, and the thread and memory at the `ret`; none
if a step faults, waits, calls or returns, or the fuel runs out. -/
def frameSteps? (c : Ctx) : Nat → Thread → Mem → Option (List Nat × Thread × Mem)
  | 0, _, _ => none
  | fuel + 1, t, m => match t.frames with
    | [] => none
    | f :: _ => match f.fn.blocks.find? (·.label == f.label) with
      | none => none
      | some b =>
        if f.pc < b.stmts.size then
          match step c t m with
          | .ok (.next t₁ m₁) =>
            if t₁.frames.length = t.frames.length then frameSteps? c fuel t₁ m₁ else none
          | _ => none
        else match b.term with
          | .ret _ => some ([f.label], t, m)
          | _ => match step c t m with
            | .ok (.next t₁ m₁) => (frameSteps? c fuel t₁ m₁).map fun r => (f.label :: r.1, r.2)
            | _ => none

/-- **What `frameSteps?` gives is a run of one frame**: for every context, fuel, threads `t`,
`t'`, memories and labels `w`, if `frameSteps?` gives `w`, `t'` and `m'`, then
`FrameSteps c t m w t' m'`. -/
theorem frameSteps?_sound {c : Ctx} : ∀ {fuel : Nat} {t t' : Thread} {m m' : Mem} {w : List Nat},
    frameSteps? c fuel t m = some (w, t', m') → FrameSteps c t m w t' m'
  | 0, _, _, _, _, _, h => by cases h
  | fuel + 1, t, t', m, m', w, h => by
    unfold frameSteps? at h
    cases hf : t.frames with
    | nil => simp only [hf] at h; cases h
    | cons f rest =>
      simp only [hf] at h
      cases hb : f.fn.blocks.find? (·.label == f.label) with
      | none => simp only [hb] at h; cases h
      | some b =>
        simp only [hb] at h
        by_cases hpc : f.pc < b.stmts.size
        · simp only [hpc, ↓reduceIte] at h
          cases hs : step c t m with
          | error e => simp only [hs] at h; cases h
          | ok r =>
            cases r with
            | next t₁ m₁ =>
              simp only [hs] at h
              split at h
              · exact .stmt hf hb hpc hs (by rwa [hf]) (frameSteps?_sound h)
              · cases h
            | wait i xs d => simp only [hs] at h; cases h
            | done m₁ => simp only [hs] at h; cases h
        · simp only [hpc, ↓reduceIte] at h
          have hpc' : b.stmts.size ≤ f.pc := Nat.not_lt.1 hpc
          by_cases hr : ∃ rv, b.term = .ret rv
          · obtain ⟨rv, hT⟩ := hr
            simp only [hT, Option.some.injEq, Prod.mk.injEq] at h
            obtain ⟨rfl, rfl, rfl⟩ := h
            exact .refl _ hf
          have hr' : ∀ rv, b.term ≠ .ret rv := fun rv he => hr ⟨rv, he⟩
          have h' : (match step c t m with
              | .ok (.next t₁ m₁) => (frameSteps? c fuel t₁ m₁).map fun r => (f.label :: r.1, r.2)
              | _ => none) = some (w, t', m') := by
            revert h
            cases hT : b.term <;> first | exact id | exact absurd hT (hr' _)
          cases hs : step c t m with
          | error e => simp only [hs] at h'; cases h'
          | ok r =>
            cases r with
            | next t₁ m₁ =>
              simp only [hs] at h'
              cases h₁ : frameSteps? c fuel t₁ m₁ with
              | none => simp only [h₁, Option.map_none] at h'; cases h'
              | some r =>
                obtain ⟨w₁, t₂, m₂⟩ := r
                simp only [h₁, Option.map_some, Option.some.injEq, Prod.mk.injEq] at h'
                obtain ⟨rfl, rfl, rfl⟩ := h'
                exact .term hf hb hpc' hr' hs (frameSteps?_sound h₁)
            | wait i xs d => simp only [hs] at h'; cases h'
            | done m₁ => simp only [hs] at h'; cases h'

end MojoProof.Sym
