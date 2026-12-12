import MojoProof.Sym.Dag
import MojoProof.Sym.Path
import MojoProof.Sym.TraceRun

/-!
# DagRun: the blocks a frame takes follow its function's edges

The link from `step` (MojoProof/Sem/Thread.lean) to the block graph of MojoProof/Sym/Dag.lean:
a step that continues with the frames below the top unchanged either runs a statement of the top
frame's block or enters a destination of its terminator (`step_edge`), so along a run of one frame
(`FrameSteps`, MojoProof/Sym/TraceRun.lean: no call, no return) the labels of the blocks it takes
follow edges (`FrameSteps.isChain`), and at a function the order check accepts at some rank, the
run takes each block at most once (`FrameSteps.nodup`).

The register invariant: a statement sets its result alone (`exec_regs`) and entering a block sets
the results of its `phi`s alone (`enter_regs`), so a run keeps every register it does not define
(`FrameSteps.regs_keep`); at a function both checks accept, a register a statement that already ran
defines holds its value to the run's end (`FrameSteps.regs_def`).

The blocks one at a time: a run splits at each edge it takes (`FrameSteps.leave`) and enters each
block after its first after the block's `phi`s (`FrameSteps.entered`), where the block checker
starts; a conditional branch on a register enters the side its value picks and keeps the value
unless that side defines the register (`step_condBr`), so a block whose one predecessor so branches
on a register the block does not define is entered with a word there whose bit 0 picks the block
(`FrameSteps.guard`), and, when the register's definition ran before, entered on the true side
after a run to its entry (`FrameSteps.guard_def`); a run that leaves its first block runs each
of its later statements (`FrameSteps.exec_at`), so from a frame before the register's definition
(at the function's entry) the word is the one the definition's `exec` gave (`FrameSteps.guard_exec`;
at an `icmp`, the comparison of its operands' values, `exec_icmp_res`); and a check of each block
and of each edge makes the blocks of every run a path the path checker accepts
(`coversPathAt_blocks`, `FrameSteps.coversPath`).

What is not proved here: anything about a run across a call, a `ret` to a caller or a
collective's wait, none of which is a step of `FrameSteps`; the value a statement or a `phi`
gives its result; that each block's conditions hold at its entry along a run; and safety.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A step above the same frames enters a block it branches to or stays**, for every context
`c`, threads `t` and `t'`, memories `m` and `m'`, frames `f` and `f'` and frames `rest`: if `t`'s
frames are `f :: rest`, `step` gives `.next t' m'` and `t'`'s frames are `f' :: rest`, then `f'`
runs `f`'s function, and either `f'`'s label is the destination of an edge from `f`'s
(`Func.Edge`: the terminator ran) or it is `f`'s label and `f`'s position is before the end of
its block's statements (a statement ran). -/
theorem step_edge {c : Ctx} {t t' : Thread} {m m' : Mem} {f f' : Frame} {rest : List Frame}
    (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest)
    (h : step c t m = .ok (.next t' m')) :
    f'.fn = f.fn ∧ (f.fn.Edge f.label f'.label ∨ f'.label = f.label ∧
      ∃ b, f.fn.blocks.find? (·.label == f.label) = some b ∧ f.pc < b.stmts.size) := by
  have br : ∀ {b : LLVM.Block} {s : Scope} {d : Nat} {v : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok v →
      d ∈ b.term.dests → v.fn = f.fn ∧ (f.fn.Edge f.label v.label ∨ v.label = f.label ∧
        ∃ b, f.fn.blocks.find? (·.label == f.label) = some b ∧ f.pc < b.stmts.size) :=
    fun hb hv hd => by
      obtain ⟨h1, h2, -⟩ := enter_fields hv
      refine ⟨h1, .inl ?_⟩
      unfold Func.Edge Func.succs
      rw [hb, h2]
      exact hd
  have brB : ∀ {b : LLVM.Block} {s : Scope} {d d₁ d₂ : Nat} {v : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok v →
      d ∈ b.term.dests → (f.branched d₁ d₂ v).fn = f.fn ∧
        (f.fn.Edge f.label (f.branched d₁ d₂ v).label ∨ (f.branched d₁ d₂ v).label = f.label ∧
          ∃ b, f.fn.blocks.find? (·.label == f.label) = some b ∧ f.pc < b.stmts.size) :=
    fun hb hv hd => (br hb hv hd :)
  have brS : ∀ {b : LLVM.Block} {s : Scope} {d : Nat} {v : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok v →
      d ∈ b.term.dests → (f.switched v).fn = f.fn ∧
        (f.fn.Edge f.label (f.switched v).label ∨ (f.switched v).label = f.label ∧
          ∃ b, f.fn.blocks.find? (·.label == f.label) = some b ∧ f.pc < b.stmts.size) :=
    fun hb hv hd => (br hb hv hd :)
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals cases h
  all_goals first
    | (obtain ⟨rfl, -⟩ := List.cons.inj ht'
       first
         | exact ⟨(exec_fn ‹_›).1, .inr ⟨(exec_pos ‹_›).1, _, ‹_›, ‹_›⟩⟩
         | (refine br ‹_› ‹_› ?_
            simp only [Term.dests, ‹_ = Term.br _›, List.mem_singleton])
         | (refine brB ‹_› ‹_› ?_
            simp only [Term.dests, ‹_ = Term.condBr _ _ _›]
            split <;> simp)
         | (refine brS ‹_› ‹_› ?_
            simp only [Term.dests, ‹_ = Term.switch _ _ _ _›]
            exact switch_dest))
    | exact absurd (List.cons.inj ht').2 (List.cons_ne_self _ _)
    | exact absurd (List.cons.inj ht').2.symm (List.cons_ne_self _ _)

/-- **A frame's blocks follow edges**, for every context `c` and run `FrameSteps c t m w t' m'` of
one frame along the blocks `w` from a thread `t` whose frames are `f :: rest`: each label of `w`
has an edge of `f`'s function to the next (`List.IsChain f.fn.Edge`). -/
theorem FrameSteps.isChain {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest → w.IsChain f.fn.Edge := by
  induction h with
  | refl m hf =>
    intro f rest h'
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    exact .singleton _
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hs hn _ ih =>
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, -, -, -⟩ | ⟨g, h₁, -⟩
    · have key := ih h₁
      rw [hfn] at key
      intro f rest h'
      rw [hf] at h'
      obtain ⟨rfl, rfl⟩ := List.cons.inj h'
      exact key
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hr hs hw ih =>
    obtain ⟨f₁, h₁, -, -⟩ := step_term_trace hf hb hpc hr hs
    obtain ⟨hfn, he⟩ := step_edge hf h₁ hs
    have he : f₀.fn.Edge f₀.label f₁.label := by
      rcases he with he | ⟨-, b', hb', hlt⟩
      · exact he
      · rw [hb] at hb'
        cases hb'
        exact absurd hlt (Nat.not_lt.2 hpc)
    obtain ⟨-, -, -, hw₁, -, -⟩ := steps_trace hw h₁
    have key := ih h₁
    rw [hfn] at key
    have key' : (f₀.label :: w).IsChain f₀.fn.Edge := by
      cases w with
      | nil => cases hw₁
      | cons u w' =>
        obtain rfl := Option.some.inj hw₁
        exact List.isChain_cons_cons.2 ⟨he, key⟩
    intro f rest h'
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    exact key'

/-- **A frame takes each block at most once**, for every context `c`, run `FrameSteps c t m w t'
m'` of one frame along the blocks `w` from a thread `t` whose frames are `f :: rest`, and rank
`rk` at which the order check accepts `f`'s function (`Func.forwardBy`): `w` has no label twice
(`FrameSteps.isChain`, `Func.nodup_of_isChain`). -/
theorem FrameSteps.nodup {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {rk : Nat → Nat} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hr : f.fn.forwardBy rk = true) : w.Nodup :=
  Func.nodup_of_isChain hr (h.isChain hf)

end MojoProof.Sym

namespace MojoProof.LLVM

/-- `Func.definesAt`'s value at a label whose first block is `b`: whether `b` defines `r`. -/
theorem Func.definesAt_eq {fn : Func} {u r : Nat} {b : LLVM.Block}
    (hb : fn.blocks.find? (·.label == u) = some b) : fn.definesAt u r = decide (r ∈ b.results) := by
  unfold Func.definesAt
  rw [hb]
  rfl

end MojoProof.LLVM

namespace MojoProof.Sem

open LLVM

/-- **Setting a register keeps every other**, for every frame `f`, value and operands: when `r`
is not `some s`, `f.set r v prod` holds `f`'s value at `s`. -/
theorem Frame.set_regs_ne (f : Frame) (r : Option Nat) (v : Option Val)
    (prod : Option (Val × Val)) {s : Nat} (h : r ≠ some s) :
    (f.set r v prod).regs s = f.regs s := by
  match r, v with
  | some r, some v =>
    show (if s = r then some v else f.regs s) = f.regs s
    exact ite_eq_right fun e => h (by rw [e])
  | none, _ => rfl
  | some _, none => rfl

/-- **A statement keeps every register but its result**: for every context, scope, step count,
frame `f` and statement `st` whose `exec` continues with frame `f'`, `f'` holds `f`'s value at
every register `r` other than `st`'s result. -/
theorem exec_regs {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    (h : exec c s k f st = .ok (.next f' m')) {r : Nat} (hr : st.res ≠ some r) :
    f'.regs r = f.regs r := by
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first | rfl | exact Frame.set_regs_ne _ _ _ _ hr

/-- **Entering a block keeps every register it does not define**: for every scope, frame `f` and
label `d`, if `enter` gives frame `f'` and `f`'s function's block `d` does not define `r`
(`Func.definesAt`), `f'` holds `f`'s value at `r` (`enter` sets the results of the block's leading
`phi`s alone). -/
theorem enter_regs {s : Scope} {f f' : Frame} {d r : Nat} (he : enter s f d = .ok f')
    (hd : f.fn.definesAt d r = false) : f'.regs r = f.regs r := by
  unfold enter at he
  simp only [bind, Except.bind, pure, Except.pure] at he
  split at he
  · rename_i b hb
    split at he
    · cases he
    cases he
    rw [Func.definesAt_eq hb] at hd
    have hr := of_decide_eq_false hd
    refine foldl_inv (P := fun g : Frame => g.regs r = f.regs r)
      (Q := fun p : Stmt × Val => p.1.res ≠ some r) ?_ _ f ?_ rfl
    · rintro g ⟨st, v⟩ hq hg
      exact (Frame.set_regs_ne g _ _ _ hq).trans hg
    · rintro ⟨st, v⟩ hm e
      exact hr (List.mem_filterMap.2
        ⟨st, (List.takeWhile_sublist _).subset (List.of_mem_zip hm).1, e⟩)
  · cases he

/-- **An `icmp` sets its result to the comparison of its operands' values**: for every context,
scope `s`, step count, frame `f` and statement `st` that is `icmp p t a b` with result `x`, if
`exec` continues with frame `f'`, then `a` and `b` evaluate at `s` to values whose `icmpV` is
`f'`'s value at `x`. -/
theorem exec_icmp_res {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    {p : ICmp} {t : Ty} {a b : Value} {x : Nat} (h : exec c s k f st = .ok (.next f' m'))
    (hi : st.inst = .icmp p t a b) (hx : st.res = some x) :
    ∃ va vb r, evalV s t a = .ok va ∧ evalV s t b = .ok vb ∧
      icmpV c.prog.layout s.mem p t va vb = .ok r ∧ f'.regs x = some r := by
  unfold exec at h
  cases hmd : st.checkMd with
  | error er => simp [hmd, bind, Except.bind] at h
  | ok u =>
    cases ha : evalV s t a with
    | error er => simp [hmd, hi, ha, bind, Except.bind] at h
    | ok va =>
      cases hb : evalV s t b with
      | error er => simp [hmd, hi, ha, hb, bind, Except.bind] at h
      | ok vb =>
        cases hr : icmpV c.prog.layout s.mem p t va vb with
        | error er => simp [hmd, hi, ha, hb, hr, bind, Except.bind] at h
        | ok r =>
          simp only [hmd, hi, ha, hb, hr, bind, Except.bind, pure, Except.pure, Except.ok.injEq,
            Eff.next.injEq] at h
          obtain ⟨rfl, -⟩ := h
          refine ⟨va, vb, r, ?_, ?_, ?_, ?_⟩
          all_goals first | rfl | assumption | simp [Frame.set, hx]

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A statement's step above the same frames is its `exec`**: for every context `c`, thread
`t` whose top frame `f` above `rest` is at a statement of its block `b` and memory `m`, if `step`
gives `.next t₂ m₂` with `t₂`'s frames `f' :: rest`, then `exec` of that statement at the step's
scope `c.scope m f t.k` and step count `t.k` continues with `f'` on some memory. -/
theorem step_stmt_exec {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f f' : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) (ht : t₂.frames = f' :: rest) :
    ∃ m', exec c (c.scope m f t.k) t.k f b.stmts[f.pc] = .ok (.next f' m') := by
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
    | next f₁ m' =>
      simp only [bind, Except.bind, pure, Except.pure, Except.ok.injEq, Step.next.injEq] at hs
      obtain ⟨rfl, -⟩ := hs
      obtain ⟨rfl, -⟩ := List.cons.inj ht
      exact ⟨_, rfl⟩
    | wait i xs d =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      cases hs
    | call g xs =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      repeat' split at hs
      all_goals first
        | (cases hs; done)
        | (simp only [Except.ok.injEq, Step.next.injEq] at hs
           obtain ⟨rfl, -⟩ := hs
           exact absurd (List.cons.inj ht).2 (List.cons_ne_self _ _))

/-- `step_stmt_exec`'s old statement, at some scope and step count. -/
example {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f f' : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) (ht : t₂.frames = f' :: rest) :
    ∃ s k m', exec c s k f b.stmts[f.pc] = .ok (.next f' m') := by
  obtain ⟨m', he⟩ := step_stmt_exec hf hb hpc hs ht
  exact ⟨_, _, m', he⟩

/-- **A terminator's step above the same frames enters a block**: for every context `c`, thread
`t` whose top frame `f` above `rest` is past the statements of its block `b` and memory `m`, if
`step` gives `.next t₁ m₁` with `t₁`'s frames `f₁ :: rest`, then `f₁` has the registers, the
label and the position of a frame `enter` gives from `f` at some scope and label. -/
theorem step_term_enter {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f f₁ : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
    (hs : step c t m = .ok (.next t₁ m₁)) (h₁ : t₁.frames = f₁ :: rest) :
    ∃ s d v, enter s f d = .ok v ∧ f₁.regs = v.regs ∧ f₁.label = v.label ∧ f₁.pc = v.pc := by
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at hs
  have hpc' : ¬ f.pc < b.stmts.size := Nat.not_lt.2 hpc
  simp only [hb, hpc', ↓reduceDIte] at hs
  simp only [bind, Except.bind, pure, Except.pure] at hs
  repeat' split at hs
  all_goals cases hs
  all_goals first
    | (obtain ⟨rfl, -⟩ := List.cons.inj h₁
       refine ⟨_, _, _, ‹_›, ?_, ?_, ?_⟩ <;> rfl)
    | exact absurd (List.cons.inj h₁).2.symm (List.cons_ne_self _ _)

/-- **A run of one frame keeps every register it does not define**, for every context `c`, run
`FrameSteps c t m w t' m'` along the blocks `w` and register `r`: from a thread `t` whose frames
are `f :: rest`, if no statement of `f`'s block at or after `f.pc` has result `r` and no block of
`w` after the first defines `r` (`Func.definesAt`), the run ends at frames `f' :: rest` with `f'`
holding `f`'s value at `r` (`exec_regs` at each statement, `enter_regs` at each edge). -/
theorem FrameSteps.regs_keep {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {r : Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest →
      (∀ b, f.fn.blocks.find? (·.label == f.label) = some b →
        ∀ i (hi : i < b.stmts.size), f.pc ≤ i → b.stmts[i].res ≠ some r) →
      (∀ u ∈ w.tail, f.fn.definesAt u r = false) →
      ∃ f', t'.frames = f' :: rest ∧ f'.regs r = f.regs r := by
  induction h with
  | refl m hf =>
    intro f rest h' _ _
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    exact ⟨_, hf, rfl⟩
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hs hn _ ih =>
    intro f rest h' h1 h2
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, hl, hp, -⟩ | ⟨g, h₁, -⟩
    · obtain ⟨m', he⟩ := step_stmt_exec hf hb hpc hs h₁
      have hk : f₁.regs r = f₀.regs r := exec_regs he (h1 b hb f₀.pc hpc (Nat.le_refl _))
      have h1' : ∀ b', f₁.fn.blocks.find? (·.label == f₁.label) = some b' →
          ∀ i (hi : i < b'.stmts.size), f₁.pc ≤ i → b'.stmts[i].res ≠ some r := by
        intro b' hb' i hi hle
        rw [hfn, hl] at hb'
        exact h1 b' hb' i hi (by omega)
      have h2' : ∀ u ∈ w.tail, f₁.fn.definesAt u r = false := by
        rw [hfn]
        exact h2
      obtain ⟨f', h'', hr⟩ := ih h₁ h1' h2'
      exact ⟨f', h'', hr.trans hk⟩
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hr hs hw ih =>
    intro f rest h' _ h2
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    obtain ⟨f₁, h₁, hfn, -⟩ := step_term_trace hf hb hpc hr hs
    obtain ⟨-, -, -, hw₁, -, -⟩ := steps_trace hw h₁
    have hd : f₀.fn.definesAt f₁.label r = false := h2 _ (List.mem_of_mem_head? hw₁)
    obtain ⟨s, d, v, he, hreg, hlab, -⟩ := step_term_enter hf hb hpc hs h₁
    have hk : f₁.regs r = f₀.regs r := by
      rw [hreg]
      obtain ⟨-, hvd, -⟩ := enter_fields he
      exact enter_regs he (by rw [← hvd, ← hlab]; exact hd)
    have h1' : ∀ b', f₁.fn.blocks.find? (·.label == f₁.label) = some b' →
        ∀ i (hi : i < b'.stmts.size), f₁.pc ≤ i → b'.stmts[i].res ≠ some r := by
      intro b' hb' i hi _ e
      rw [hfn] at hb'
      rw [Func.definesAt_eq hb'] at hd
      exact of_decide_eq_false hd
        (List.mem_filterMap.2 ⟨_, Array.getElem_mem_toList hi, e⟩)
    have h2' : ∀ u ∈ w.tail, f₁.fn.definesAt u r = false := by
      intro u hu
      rw [hfn]
      exact h2 u (List.mem_of_mem_tail hu)
    obtain ⟨f', h'', hr'⟩ := ih h₁ h1' h2'
    exact ⟨f', h'', hr'.trans hk⟩

/-- Two positions of a list of statements whose results are distinct (`List.Nodup` of the
`some` results) with result `r` are one. -/
private theorem idx_eq_of_res : ∀ {l : List Stmt} {r i j : Nat},
    (l.filterMap (·.res)).Nodup → (hi : i < l.length) → (hj : j < l.length) →
      l[i].res = some r → l[j].res = some r → i = j
  | [], _, _, _, _, hi, _, _, _ => absurd hi (Nat.not_lt_zero _)
  | _ :: _, _, 0, 0, _, _, _, _, _ => rfl
  | x :: l, r, 0, j + 1, hn, _, hj, h1, h2 => by
    simp only [List.getElem_cons_zero, List.getElem_cons_succ] at h1 h2
    simp only [List.filterMap_cons, h1] at hn
    exact absurd (List.mem_filterMap.2 ⟨_, List.getElem_mem (Nat.lt_of_succ_lt_succ hj), h2⟩)
      (List.nodup_cons.1 hn).1
  | x :: l, r, i + 1, 0, hn, hi, _, h1, h2 => by
    simp only [List.getElem_cons_zero, List.getElem_cons_succ] at h1 h2
    simp only [List.filterMap_cons, h2] at hn
    exact absurd (List.mem_filterMap.2 ⟨_, List.getElem_mem (Nat.lt_of_succ_lt_succ hi), h1⟩)
      (List.nodup_cons.1 hn).1
  | x :: l, r, i + 1, j + 1, hn, hi, hj, h1, h2 => by
    simp only [List.getElem_cons_succ] at h1 h2
    have hn' : (l.filterMap (·.res)).Nodup := hn.sublist ((List.sublist_cons_self x l).filterMap _)
    exact congrArg (· + 1)
      (idx_eq_of_res hn' (Nat.lt_of_succ_lt_succ hi) (Nat.lt_of_succ_lt_succ hj) h1 h2)

/-- **The register invariant of a run of one frame**, for every context `c`, run `FrameSteps c t
m w t' m'` of one frame from frames `f :: rest` to `f' :: rest'`, rank `rk` at which the order
check accepts `f`'s function (`Func.forwardBy`) and register `r` that the single-definition check
lets it define once (`Func.ssa`): if statement `i` of `f`'s block, before `f.pc` (it ran), has
result `r`, then `f'` holds `f`'s value at `r`. Its block has no later statement with result `r`
(`Func.nodup_results`) and no later block of `w` defines `r` (`Func.definesAt_le_one` along `w`,
which follows edges, `FrameSteps.isChain`), so `FrameSteps.regs_keep` applies. -/
theorem FrameSteps.regs_def {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest rest' : List Frame} {rk : Nat → Nat} {b : LLVM.Block} {i r : Nat}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hr : f.fn.forwardBy rk = true) (hs : f.fn.ssa = true)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : i < f.pc) (hres : b.stmts[i].res = some r) : f'.regs r = f.regs r := by
  have hn : b.results.Nodup :=
    Func.nodup_results hs (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb))
  have hdef : f.fn.definesAt f.label r = true := by
    rw [Func.definesAt_eq hb]
    exact decide_eq_true (List.mem_filterMap.2 ⟨_, Array.getElem_mem_toList hi, hres⟩)
  have h1 : ∀ b', f.fn.blocks.find? (·.label == f.label) = some b' →
      ∀ j (hj : j < b'.stmts.size), f.pc ≤ j → b'.stmts[j].res ≠ some r := by
    intro b' hb' j hj hle e
    rw [hb] at hb'
    obtain rfl := Option.some.inj hb'
    have := idx_eq_of_res (l := b.stmts.toList) hn (by simpa using hi) (by simpa using hj)
      (by simpa using hres) (by simpa using e)
    omega
  have h2 : ∀ u ∈ w.tail, f.fn.definesAt u r = false := by
    intro u hu
    obtain ⟨-, -, -, hw, -, -⟩ := steps_trace h hf
    have hle := Func.definesAt_le_one hr hs (h.isChain hf) r
    cases w with
    | nil => cases hw
    | cons a w =>
      obtain rfl := Option.some.inj hw
      cases hu' : f.fn.definesAt u r with
      | false => rfl
      | true =>
        have hm : u ∈ w.filter (f.fn.definesAt · r) := List.mem_filter.2 ⟨hu, hu'⟩
        rw [List.filter_cons_of_pos (p := (f.fn.definesAt · r)) hdef, List.length_cons] at hle
        have := List.length_pos_of_mem hm
        omega
  obtain ⟨f'', h'', hk⟩ := h.regs_keep hf h1 h2
  rw [ht'] at h''
  obtain ⟨rfl, -⟩ := List.cons.inj h''
  exact hk

/-- **A run of one frame splits at each edge it takes**, for every context `c` and run
`FrameSteps c t m w t' m'` of one frame along the blocks `w` from a thread `t` whose frames are
`f :: rest`: for every split `w = w₀ ++ u :: v :: w'`, the steps from `t` on `m` reach a thread
`t₀` on a memory `m₀` whose frames are `g :: rest`, with `g` in `f`'s function at block `u` (its
first block `b`) past `b`'s statements, whose step (the terminator's) gives `t₁` on `m₁` with
frames `f₁ :: rest`, `f₁` in `f`'s function at block `v` and position `phiCount f.fn v`; the steps
from `t` to `t₁` are a run of one frame along `w₀ ++ [u, v]`, and those from `t₁` one along
`v :: w'` to `t'` on `m'`. -/
theorem FrameSteps.leave {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest →
      ∀ {w₀ : List Nat} {u v : Nat} {w' : List Nat}, w = w₀ ++ u :: v :: w' →
        ∃ t₀ m₀ g b t₁ m₁ f₁, Steps c t m t₀ m₀ ∧ t₀.frames = g :: rest ∧ g.fn = f.fn ∧
          g.label = u ∧ g.fn.blocks.find? (·.label == g.label) = some b ∧ b.stmts.size ≤ g.pc ∧
          step c t₀ m₀ = .ok (.next t₁ m₁) ∧ t₁.frames = f₁ :: rest ∧
          FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧ f₁.fn = f.fn ∧ f₁.label = v ∧
          f₁.pc = phiCount f.fn v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' := by
  induction h with
  | refl m hf =>
    intro f rest _ w₀ u v w' hw
    exact absurd (congrArg List.length hw)
      (by simp only [List.length_cons, List.length_nil, List.length_append]; omega)
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hs hn _ ih =>
    intro f rest h' w₀ u v w' hw
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, -, -, -⟩ | ⟨g, h₁, -⟩
    · obtain ⟨t₃, m₃, g, b', t₄, m₄, f₄, hS, h₃, hg, hgl, hgb, hgp, hs₃, h₄, hP, hfn₄, hl₄, hp₄,
        hR⟩ := ih h₁ hw
      rw [hfn] at hg hfn₄ hp₄
      exact ⟨t₃, m₃, g, b', t₄, m₄, f₄, .cons hs hS, h₃, hg, hgl, hgb, hgp, hs₃, h₄,
        .stmt hf hb hpc hs hn hP, hfn₄, hl₄, hp₄, hR⟩
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hr hs hrun ih =>
    intro f rest h' w₀ u v w' hw
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    obtain ⟨f₁, h₁, hfn, -⟩ := step_term_trace hf hb hpc hr hs
    cases w₀ with
    | nil =>
      rw [List.nil_append] at hw
      obtain ⟨rfl, rfl⟩ := List.cons.inj hw
      obtain ⟨-, -, -, hw₁, -, -⟩ := steps_trace hrun h₁
      obtain ⟨s, d, fv, he, -, hlab, hpc₁⟩ := step_term_enter hf hb hpc hs h₁
      obtain ⟨-, hvd, hvp, -⟩ := enter_fields he
      have hv : f₁.label = v := (Option.some.inj hw₁).symm
      refine ⟨t, m, f₀, b, t₁, m₁, f₁, .refl _ _, hf, rfl, rfl, hb, hpc, hs, h₁, ?_, hfn, hv, ?_,
        hrun⟩
      · rw [List.nil_append, ← hv]
        exact .term hf hb hpc hr hs (.refl m₁ h₁)
      · rw [hpc₁, hvp, ← hvd, ← hlab, hv]
    | cons y w₀ =>
      rw [List.cons_append] at hw
      obtain ⟨hy, hw⟩ := List.cons.inj hw
      obtain ⟨t₃, m₃, g, b', t₄, m₄, f₄, hS, h₃, hg, hgl, hgb, hgp, hs₃, h₄, hP, hfn₄, hl₄, hp₄,
        hR⟩ := ih h₁ hw
      rw [hfn] at hg hfn₄ hp₄
      refine ⟨t₃, m₃, g, b', t₄, m₄, f₄, .cons hs hS, h₃, hg, hgl, hgb, hgp, hs₃, h₄, ?_, hfn₄,
        hl₄, hp₄, hR⟩
      rw [List.cons_append, ← hy]
      exact .term hf hb hpc hr hs hP

/-- **A run of one frame enters each of its later blocks after the block's `phi`s**, for every
context `c` and run `FrameSteps c t m w t' m'` of one frame along the blocks `w` from a thread `t`
whose frames are `f :: rest`: for every split `w = w₀ ++ u :: w'` with `w₀` not empty, the steps
from `t` on `m` reach a thread `t₁` on a memory `m₁` whose frames are `f₁ :: rest`, with `f₁` in
`f`'s function at block `u` and position `phiCount f.fn u` (where `enter` puts it), from which the
run is one of one frame along `u :: w'` to `t'` on `m'`. -/
theorem FrameSteps.entered {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest →
      ∀ {w₀ : List Nat} {u : Nat} {w' : List Nat}, w = w₀ ++ u :: w' → w₀ ≠ [] →
        ∃ t₁ m₁ f₁, Steps c t m t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧
          f₁.label = u ∧ f₁.pc = phiCount f.fn u ∧ FrameSteps c t₁ m₁ (u :: w') t' m' := by
  intro f rest hf w₀ u w' hw h0
  obtain ⟨w₁, a, rfl⟩ := (List.eq_nil_or_concat w₀).resolve_left h0
  obtain ⟨t₀, m₀, g, b, t₁, m₁, f₁, hS, -, -, -, -, -, hst, h₁, -, hfn, hl, hp, hR⟩ :=
    h.leave hf (w₀ := w₁) (u := a) (v := u) (w' := w') (by rw [hw]; simp)
  exact ⟨t₁, m₁, f₁, hS.trans_step hst (.refl _ _), h₁, hfn, hl, hp, hR⟩

/-- **A run of one frame that leaves its first block runs each of its later statements**, for
every context `c` and run `FrameSteps c t m w t' m'` of one frame along the blocks `w` from a
thread `t` whose frames are `f :: rest`, `f`'s first block `b`: if the run takes a block after its
first (`w.tail ≠ []`), then for each statement `i` of `b` at or after `f.pc`, the steps from `t` on
`m` reach a thread `t₂` on `m₂` whose frames are `f₂ :: rest`, `f₂` in `f`'s function at `f`'s
block and position `i`, whose step gives `t₃` on `m₃` with frames `f₃ :: rest`, `f₃` in `f`'s
function at `f`'s block and position `i + 1`: `exec` of statement `i` at the step's scope
`c.scope m₂ f₂ t₂.k` continues with `f₃` (`step_stmt_exec`). The steps from `t₃` are a run of one
frame along `w` to `t'` on `m'`, and `f₂` holds `f`'s value at each register that no statement of
`b` from `f.pc` to before `i` has as its result (`exec_regs`). -/
theorem FrameSteps.exec_at {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame} {b : LLVM.Block} {i : Nat}, t.frames = f :: rest →
      f.fn.blocks.find? (·.label == f.label) = some b → w.tail ≠ [] → f.pc ≤ i →
      (hi : i < b.stmts.size) →
        ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.fn = f.fn ∧
          f₂.label = f.label ∧ f₂.pc = i ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧
          t₃.frames = f₃ :: rest ∧ f₃.fn = f.fn ∧ f₃.label = f.label ∧ f₃.pc = i + 1 ∧
          (∃ m'', exec c (c.scope m₂ f₂ t₂.k) t₂.k f₂ b.stmts[i] = .ok (.next f₃ m'')) ∧
          FrameSteps c t₃ m₃ w t' m' ∧
          ∀ r, (∀ j (hj : j < b.stmts.size), f.pc ≤ j → j < i → b.stmts[j].res ≠ some r) →
            f₂.regs r = f.regs r := by
  induction h with
  | refl m hf =>
    intro f rest b i _ _ hw
    exact absurd rfl hw
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b₀ w hf hb hpc hs hn hrun ih =>
    intro f rest b i h' hb' hw hle hi
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rw [hb] at hb'
    obtain rfl := Option.some.inj hb'
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, hl, hp, -⟩ | ⟨g, h₁, -⟩
    · obtain ⟨m'', he⟩ := step_stmt_exec hf hb hpc hs h₁
      rcases Nat.eq_or_lt_of_le hle with rfl | hlt
      · exact ⟨t, m, f₀, t₁, m₁, f₁, .refl _ _, hf, rfl, rfl, rfl, hs, h₁, hfn, hl, hp,
          ⟨m'', he⟩, hrun, fun _ _ => rfl⟩
      · have hb₁ : f₁.fn.blocks.find? (·.label == f₁.label) = some b₀ := by
          rw [hfn, hl]; exact hb
        obtain ⟨t₄, m₄, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, hfn₃, hl₃, hp₃, he₂,
          hR, hK⟩ := ih h₁ hb₁ hw (by omega) hi
        rw [hfn] at hfn₂ hfn₃
        rw [hl] at hl₂ hl₃
        refine ⟨t₄, m₄, f₂, t₃, m₃, f₃, .cons hs hS, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, hfn₃, hl₃,
          hp₃, he₂, hR, fun r hr => ?_⟩
        rw [hK r fun j hj h1 h2 => hr j hj (by omega) h2]
        exact exec_regs he (hr f₀.pc hpc (Nat.le_refl _) hlt)
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b₀ w hf hb hpc hr hs hrun ih =>
    intro f rest b i h' hb' hw hle hi
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rw [hb] at hb'
    obtain rfl := Option.some.inj hb'
    omega

/-- **A conditional branch on a register enters the side its value picks**, for every context
`c`, thread `t` whose top frame `f` above `rest` is past the statements of its block `b`, whose
terminator is `br i1 %x, label %d, label %e`, and memory `m`: if `step` gives `.next t₁ m₁` with
`t₁`'s frames `f₁ :: rest`, then `f` holds a word at `x`, `f₁`'s label is `d` when bit 0 of that
word is 1 and `e` when it is 0, and `f₁` holds `f`'s value at `x` when `f₁`'s block does not
define `x` (`Func.definesAt`, `enter_regs`). -/
theorem step_condBr {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f f₁ : Frame} {rest : List Frame}
    {b : LLVM.Block} {x d e : Nat} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
    (hT : b.term = .condBr (.loc x) d e) (hs : step c t m = .ok (.next t₁ m₁))
    (h₁ : t₁.frames = f₁ :: rest) :
    ∃ (w : Nat) (v : BitVec w), f.regs x = some (.bits w v) ∧
      f₁.label = (if v.getLsbD 0 then d else e) ∧
      (f.fn.definesAt f₁.label x = false → f₁.regs x = f.regs x) := by
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at hs
  have hpc' : ¬ f.pc < b.stmts.size := Nat.not_lt.2 hpc
  simp only [hb, hpc', ↓reduceDIte, hT] at hs
  have hx : ∀ y, evalV (c.scope m f k) (.int 1) (.loc x) = .ok y → f.regs x = some y := by
    intro y hev
    cases hr : f.regs x with
    | none => simp [evalV, Ctx.scope, hr] at hev
    | some z =>
      simp only [evalV, Ctx.scope, hr, pure, Except.pure, Except.ok.injEq] at hev
      rw [hev]
  cases hev : evalV (c.scope m f k) (.int 1) (.loc x) with
  | error er => rw [hev] at hs; cases hs
  | ok y =>
    rw [hev] at hs
    have hy := hx y hev
    cases y with
    | bits w v =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      generalize hd' : (if v.getLsbD 0 then d else e) = d' at hs
      split at hs
      · cases hs
      · rename_i f' he
        simp only [Except.ok.injEq, Step.next.injEq] at hs
        obtain ⟨rfl, -⟩ := hs
        obtain ⟨rfl, -⟩ := List.cons.inj h₁
        obtain ⟨-, hl, -⟩ := enter_fields he
        refine ⟨w, v, hy, hl.trans hd'.symm, fun hd => ?_⟩
        have hk : f'.regs x = f.regs x := enter_regs he (by rw [← hl]; exact hd)
        exact hk
    | _ => cases hs

/-- **The path checker by blocks**, for both values of each flag, every program `P`, function
`fn`, and conditions `ds` and summary `S` of each label: if every edge of `fn` from `u` to `v`
enters `v` after its `phi`s from `u`'s summary (`Exit.pc` is `phiCount`), then every list of
labels `u :: w` each with an edge to the next, whose blocks the block checker accepts from their
`phiCount` with `SState.exitAt` (`coversAt`), is with each label's conditions and summary a path
that the path checker accepts from `u`'s `phiCount` (`coversPathAt`): one check of each block
and of each edge for all the paths. -/
theorem coversPathAt_blocks {alloca contract : Bool} {P : Program} {fn : Func}
    {ds : Nat → List Cond} {S : Nat → Summary}
    (he : ∀ u v, fn.Edge u v → (S u).exit.pc fn v = phiCount fn v) :
    ∀ {u : Nat} {w : List Nat}, (u :: w).IsChain fn.Edge →
      (∀ v ∈ u :: w, coversAt alloca P fn v (phiCount fn v) (fun σ tm => σ.exitAt fn v tm)
        (ds v) (S v) contract = true) →
      coversPathAt alloca contract P fn (phiCount fn u) ((u :: w).map fun v => (v, ds v, S v)) =
        true
  | u, [], _, hc => by
    simp only [List.map_cons, List.map_nil, coversPathAt]
    exact hc u (List.mem_cons_self ..)
  | u, v :: w, hl, hc => by
    obtain ⟨huv, hl'⟩ := List.isChain_cons_cons.1 hl
    have ih := coversPathAt_blocks he hl' fun x hx => hc x (List.mem_cons_of_mem _ hx)
    simp only [List.map_cons] at ih ⊢
    simp only [coversPathAt, hc u (List.mem_cons_self ..), Bool.true_or, Bool.true_and,
      he u v huv]
    exact ih

/-- **The blocks of a run of one frame are a path the path checker accepts**, for every context
`c`, run `FrameSteps c t m w t' m'` of one frame along the blocks `w` from a thread whose frames
are `f :: rest`, both values of each flag, program `P`, and conditions `ds` and summary `S` of
each label: if every edge of `f`'s function enters its destination after its `phi`s from its
source's summary (`Exit.pc` is `phiCount`) and the block checker accepts each block of `w` from
its `phiCount` with `SState.exitAt`, then `w` with each label's conditions and summary is a path
that the path checker accepts from the `phiCount` of `f`'s block (`coversPathAt_blocks` along
`FrameSteps.isChain`). -/
theorem FrameSteps.coversPath {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f : Frame} {rest : List Frame} {alloca contract : Bool} {P : Program}
    {ds : Nat → List Cond} {S : Nat → Summary} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest)
    (he : ∀ u v, f.fn.Edge u v → (S u).exit.pc f.fn v = phiCount f.fn v)
    (hc : ∀ u ∈ w, coversAt alloca P f.fn u (phiCount f.fn u) (fun σ tm => σ.exitAt f.fn u tm)
      (ds u) (S u) contract = true) :
    coversPathAt alloca contract P f.fn (phiCount f.fn f.label)
      (w.map fun u => (u, ds u, S u)) = true := by
  obtain ⟨-, -, -, hw, -, -⟩ := steps_trace h hf
  cases w with
  | nil => cases hw
  | cons u w =>
    obtain rfl := Option.some.inj hw
    exact coversPathAt_blocks he (h.isChain hf) hc

/-- A list of labels each with an edge `E` to the next, and a label `v` after its first, is
`w₀ ++ u :: v :: w'` with an edge `E u v`. -/
private theorem split_of_mem_tail {E : Nat → Nat → Prop} :
    ∀ {w : List Nat} {v : Nat}, w.IsChain E → v ∈ w.tail →
      ∃ w₀ u w', w = w₀ ++ u :: v :: w' ∧ E u v
  | [], _, _, hv => by cases hv
  | [_], _, _, hv => by cases hv
  | a :: b :: w, v, hc, hv => by
    obtain ⟨hab, hc'⟩ := List.isChain_cons_cons.1 hc
    rcases List.mem_cons.1 hv with rfl | hv'
    · exact ⟨[], a, w, rfl, hab⟩
    · obtain ⟨w₀, u, w', hw, he⟩ := split_of_mem_tail hc' hv'
      exact ⟨a :: w₀, u, w', by rw [hw]; rfl, he⟩

/-- **A block with one predecessor ending in a conditional branch is entered on the branch's
side**, for every context `c` and run `FrameSteps c t m w t' m'` of one frame along the blocks
`w` from a thread `t` whose frames are `f :: rest`: if the first block `b` labelled `u` of `f`'s
function ends in `br i1 %x, label %d, label %e`, every edge of the function into `v` is from `u`
(`Func.Edge`), the block labelled `v` does not define `x` (`Func.definesAt`), and the run takes `v`
after its first block, then `w` is `w₀ ++ u :: v :: w'`, the steps from `t` reach, by a run of one
frame along `w₀ ++ [u, v]`, a thread `t₁` on `m₁` whose frames are `f₁ :: rest`, with `f₁` in
`f`'s function at block `v` and position `phiCount f.fn v` (the position the block checker starts
from), the steps from `t₁` are a run of one frame along `v :: w'` to `t'` on `m'`, and at `f₁`'s
entry valuation `x` holds a word whose bit 0 picks `v`: `v` is `d` when the bit is 1 and `e` when
it is 0 (`FrameSteps.leave`, `step_condBr`). With `FrameSteps.regs_def` on the run to `t₁`, the
word is the one `x`'s definition gave, when it ran before `t`. -/
theorem FrameSteps.guard {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f : Frame} {rest : List Frame} {b : LLVM.Block} {u v x d e : Nat}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hu : f.fn.blocks.find? (·.label == u) = some b) (hT : b.term = .condBr (.loc x) d e)
    (hp : ∀ a, f.fn.Edge a v → a = u) (hd : f.fn.definesAt v x = false) (hv : v ∈ w.tail) :
    ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧
      t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = v ∧ f₁.pc = phiCount f.fn v ∧
      FrameSteps c t₁ m₁ (v :: w') t' m' ∧
      ∃ (n : Nat) (bv : BitVec n), (Valuation.entry c t₁.k m₁ f₁).regs x = some (.bits n bv) ∧
        v = (if bv.getLsbD 0 then d else e) := by
  obtain ⟨w₀, a, w', hw, hav⟩ := split_of_mem_tail (h.isChain hf) hv
  obtain rfl := hp a hav
  obtain ⟨t₀, m₀, g, b₀, t₁, m₁, f₁, -, hg, hgfn, hgl, hgb, hgp, hst, h₁, hP, hfn₁, hl₁, hp₁, hR⟩ :=
    h.leave hf hw
  have hb₀ : g.fn.blocks.find? (·.label == g.label) = some b := by rw [hgfn, hgl]; exact hu
  rw [hgb] at hb₀
  obtain rfl := Option.some.inj hb₀
  obtain ⟨n, bv, hx, hlab, hkeep⟩ := step_condBr hg hgb hgp hT hst h₁
  have hgx : f₁.regs x = g.regs x := hkeep (by rw [hgfn, hl₁]; exact hd)
  exact ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, n, bv, hgx.trans hx,
    by rw [← hl₁]; exact hlab⟩

/-- **A block whose one predecessor branches on a register that ran is entered on the branch's
true side with the register's word, bit 0 set**, for every context `c`, run `FrameSteps c t m w
t' m'` of one frame along the blocks `w` from a thread `t` whose frames are `f :: rest`, and rank
`rk` at which the order check accepts `f`'s function (`Func.forwardBy`), which the
single-definition check accepts (`Func.ssa`): if statement `i` of `f`'s block, before `f.pc` (it
ran), has result `x`, the first block `b'` labelled `u` of `f`'s function ends in `br i1 %x, label
%v, label %e` with `e` another label, every edge of the function into `v` is from `u`
(`Func.Edge`), and the run takes `v` after its first block, then `w` is `w₀ ++ u :: v :: w'`, the
steps from `t` reach, by a run of one frame along `w₀ ++ [u, v]`, a thread `t₁` on `m₁` whose
frames are `f₁ :: rest`, with `f₁` in `f`'s function at block `v` and position `phiCount f.fn v`
(where the block checker starts), the steps from `t₁` are a run of one frame along `v :: w'` to
`t'` on `m'`, `f₁` holds `f`'s value at `x`, and that value is a word whose bit 0 is 1. The block
`v` does not define `x` (it is not `f`'s block, which does and which the run does not take twice,
`FrameSteps.nodup`), so `FrameSteps.guard` applies, and `FrameSteps.regs_def` on the run to `t₁`
gives the value. -/
theorem FrameSteps.guard_def {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f : Frame} {rest : List Frame} {rk : Nat → Nat} {b b' : LLVM.Block} {i u v x e : Nat}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hr : f.fn.forwardBy rk = true) (hs : f.fn.ssa = true)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : i < f.pc) (hres : b.stmts[i].res = some x)
    (hu : f.fn.blocks.find? (·.label == u) = some b') (hT : b'.term = .condBr (.loc x) v e)
    (hne : v ≠ e) (hp : ∀ a, f.fn.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧
      t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = v ∧ f₁.pc = phiCount f.fn v ∧
      FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = f.regs x ∧
      ∃ (n : Nat) (bv : BitVec n), f.regs x = some (.bits n bv) ∧ bv.getLsbD 0 = true := by
  have hdef : f.fn.definesAt f.label x = true := by
    rw [Func.definesAt_eq hb]
    exact decide_eq_true (List.mem_filterMap.2 ⟨_, Array.getElem_mem_toList hi, hres⟩)
  have hd : f.fn.definesAt v x = false := by
    cases hv' : f.fn.definesAt v x with
    | false => rfl
    | true =>
      obtain rfl := Func.eq_of_definesAt hs hv' hdef
      obtain ⟨-, -, -, hw₁, -, -⟩ := steps_trace h hf
      have hnd := h.nodup hf hr
      cases w with
      | nil => cases hw₁
      | cons a wt =>
        obtain rfl := Option.some.inj hw₁
        exact absurd hv (List.nodup_cons.1 hnd).1
  obtain ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, n, bv, hx, hlab⟩ :=
    h.guard hf hu hT hp hd hv
  have hk : f₁.regs x = f.regs x := hP.regs_def hf h₁ hr hs hb hi hpc hres
  refine ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, hk, n, bv,
    by rw [← hk]; exact hx, ?_⟩
  cases hbit : bv.getLsbD 0 with
  | true => rfl
  | false =>
    simp only [hbit, Bool.false_eq_true, ↓reduceIte] at hlab
    exact absurd hlab hne

/-- **A block whose one predecessor branches on a register the run defines is entered with the
word the definition's `exec` gave, bit 0 set**, for every context `c`, run `FrameSteps c t m w t'
m'` of one frame along the blocks `w` from a thread `t` whose frames are `f :: rest`, and rank
`rk` at which the order check accepts `f`'s function (`Func.forwardBy`), which the
single-definition check accepts (`Func.ssa`): if statement `i` of `f`'s block, at or after `f.pc`
(it has not run: at a frame at its function's entry, every statement of the entry block), has
result `x`, the first block `b'` labelled `u` of `f`'s function ends in `br i1 %x, label %v, label
%e` with `e` another label, every edge of the function into `v` is from `u` (`Func.Edge`), and the
run takes `v` after its first block, then the steps from `t` reach a thread `t₂` on `m₂` at
statement `i` (frame `f₂` at `f`'s block), whose step gives `t₃` on `m₃` with frames `f₃ :: rest`,
`exec` of the statement at the step's scope continuing with `f₃`, `f₂` holding `f`'s value at each
register that no statement of `b` from `f.pc` to before `i` has as its result; `w` is
`w₀ ++ u :: v :: w'`, the steps from `t₃` reach, by a run of one frame along `w₀ ++ [u, v]`, a
thread `t₁` on `m₁` whose frames are `f₁ :: rest`, with `f₁` in `f`'s function at block `v` and
position `phiCount f.fn v`, the steps from `t₁` are a run of one frame along `v :: w'` to `t'` on
`m'`, `f₁` holds `f₃`'s value at `x`, and that value is a word whose bit 0 is 1
(`FrameSteps.exec_at`, then `FrameSteps.guard_def` from `t₃`). At an `icmp`, `exec_icmp_res`
reads the word as the comparison of the operands' values at `f₂`'s registers. -/
theorem FrameSteps.guard_exec {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f : Frame} {rest : List Frame} {rk : Nat → Nat} {b b' : LLVM.Block} {i u v x e : Nat}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hr : f.fn.forwardBy rk = true) (hs : f.fn.ssa = true)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : f.pc ≤ i) (hres : b.stmts[i].res = some x)
    (hu : f.fn.blocks.find? (·.label == u) = some b') (hT : b'.term = .condBr (.loc x) v e)
    (hne : v ≠ e) (hp : ∀ a, f.fn.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.fn = f.fn ∧
      f₂.label = f.label ∧ f₂.pc = i ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧
      t₃.frames = f₃ :: rest ∧
      (∃ m'', exec c (c.scope m₂ f₂ t₂.k) t₂.k f₂ b.stmts[i] = .ok (.next f₃ m'')) ∧
      (∀ r, (∀ j (hj : j < b.stmts.size), f.pc ≤ j → j < i → b.stmts[j].res ≠ some r) →
        f₂.regs r = f.regs r) ∧
      ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧
        t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = v ∧ f₁.pc = phiCount f.fn v ∧
        FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = f₃.regs x ∧
        ∃ (n : Nat) (bv : BitVec n), f₃.regs x = some (.bits n bv) ∧ bv.getLsbD 0 = true := by
  have hw : w.tail ≠ [] := by
    intro h0
    rw [h0] at hv
    cases hv
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, hfn₃, hl₃, hp₃, he, hR, hK⟩ :=
    h.exec_at hf hb hw hpc hi
  have hb₃ : f₃.fn.blocks.find? (·.label == f₃.label) = some b := by rw [hfn₃, hl₃]; exact hb
  obtain ⟨w₀, w', t₁, m₁, f₁, hw', hP, h₁, hfn₁, hl₁, hp₁, hR', hk, hx⟩ :=
    hR.guard_def h₃ (by rw [hfn₃]; exact hr) (by rw [hfn₃]; exact hs) hb₃ hi (by omega) hres
      (by rw [hfn₃]; exact hu) hT hne (by rw [hfn₃]; exact hp) hv
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, he, hK, w₀, w', t₁, m₁, f₁, hw',
    hP, h₁, hfn₁.trans hfn₃, hl₁, by rw [hp₁, hfn₃], hR', hk, hx⟩

end MojoProof.Sym
