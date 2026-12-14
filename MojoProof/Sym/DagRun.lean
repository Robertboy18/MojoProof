import MojoProof.Sym.Dag
import MojoProof.Sym.DagIcmp
import MojoProof.Sym.Path
import MojoProof.Sym.TraceRun
import MojoProof.Sym.OblLemmas
import MojoProof.Sym.WaitAt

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
(`FrameSteps.regs_keep`), its parameters among them at a function the single-definition
check accepts (`FrameSteps.regs_param`); at a function both checks accept, a register a
statement that already ran defines holds its value to the run's end (`FrameSteps.regs_def`).

The blocks one at a time: a run splits at each edge it takes (`FrameSteps.leave`) and enters each
block after its first after the block's `phi`s (`FrameSteps.entered`), where the block checker
starts, and a run from below a cut (`Func.cutAt`) to a label at or past it enters the cut's label
(`FrameSteps.cut`; split there, `FrameSteps.cut_split`); a conditional branch on a register enters
the side its value picks and keeps the value unless that side defines the register (`step_condBr`),
so a block whose one predecessor so branches on a register the block does not define is entered with
a word there whose bit 0 picks the block (`FrameSteps.guard`), and, when the register's definition
ran before, entered on the true side after a run to its entry (`FrameSteps.guard_def`); a run that
leaves its first block runs each of its later statements (`FrameSteps.exec_at`; by a run of one
frame, `FrameSteps.exec_at_run`), so from a frame before the register's definition (at the
function's entry) the word is the one the definition's `exec` gave (`FrameSteps.guard_exec`; at an
`icmp`, the comparison of its operands' values, `exec_icmp_res`); and a check of each block and of
each edge makes the blocks of every run a path the path checker accepts (`coversPathAt_blocks`,
`FrameSteps.coversPath`). Facts of words for a guard's value: `or` of words with no set bit in
common is their `|||` (`intBin_or_of_and`, LangRef's `disjoint`), as `a <<< k` and a word below
`2 ^ k` are (`shiftLeft_and_lt`); `shl` without `nuw` and `nsw` by an amount below the width is
the shift (`intBin_shl_lt`; poison at the width or more, as LangRef says); `or` of a word with a
multiple of `2 ^ k` in its zero bits is their sum (`intBin_or_low`), `or` of a word below `2 ^ K`
with the ones from bit `k` to `K - 1` keeps its bits below `k` (`intBin_or_ones`); an `icmp slt`
with bit 0 set orders the words' numbers (`icmpV_slt_lt`).
What `frameSteps?` (MojoProof/Sym/TraceRun.lean) gives ends at a `ret` (`frameSteps?_ret`).
A run of one frame is steps that continue the thread (`FrameSteps.steps`). A run along blocks that
write no block (`Func.noWriteAt`: no `store`, no `atomicrmw` and no call of a lifetime marker,
`Stmt.noWrite`) keeps every block, bytes included (`FrameSteps.noWrite`, by `exec_noWrite` at each
statement). A run from below a cut to past it ran each statement of the cut's block after its `phi`s
(`FrameSteps.past`; at a state the run reaches with the step that ran it, `FrameSteps.past_at`): its
end holds that `exec`'s result and, at each register no later statement or block defines
(`Func.definesAt_past`), its scope's value. At each edge a run takes, the block's `phi`s get their
operands' values at the edge's step's scope (`FrameSteps.phis`, by `enter_phis`; with the edge's
step, `FrameSteps.phis_edge`). Two runs of one frame, the second from the block the first ends at,
are one (`FrameSteps.append`).

What is not proved here: anything about a run across a call, a `ret` to a caller or a
collective's wait, none of which is a step of `FrameSteps`; that each block's conditions hold at
its entry along a run; and safety.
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

/-- A statement's step is its `exec` at the step's scope above the same frames, or (a call) gives
the memory back and pushes a frame on a frame above the same frames. -/
private theorem step_stmt_cases {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f : Frame}
    {rest : List Frame} {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) :
    (∃ f', exec c (c.scope m f t.k) t.k f b.stmts[f.pc] = .ok (.next f' m₂) ∧
      t₂.frames = f' :: rest) ∨ m₂ = m ∧ ∃ g g', t₂.frames = g :: g' :: rest := by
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
      obtain ⟨rfl, rfl⟩ := hs
      exact .inl ⟨_, rfl, rfl⟩
    | wait i xs d =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      cases hs
    | call g xs =>
      simp only [bind, Except.bind, pure, Except.pure] at hs
      repeat' split at hs
      all_goals first
        | (cases hs; done)
        | (simp only [Except.ok.injEq, Step.next.injEq] at hs
           obtain ⟨rfl, rfl⟩ := hs
           exact .inr ⟨rfl, _, _, rfl⟩)

/-- **A statement's step above the same frames is its `exec` at the step's scope**: for every
context `c`, thread `t` whose top frame `f` above `rest` is at a statement of its block `b` and
memory `m`, if `step` gives `.next t₂ m₂` with `t₂`'s frames `f' :: rest`, then `exec` of that
statement at the step's scope `c.scope m f t.k` and step count `t.k` continues with `f'` on some
memory. -/
theorem step_stmt_exec_at {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f f' : Frame}
    {rest : List Frame} {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) (ht : t₂.frames = f' :: rest) :
    ∃ m', exec c (c.scope m f t.k) t.k f b.stmts[f.pc] = .ok (.next f' m') := by
  rcases step_stmt_cases hf hb hpc hs with ⟨f₁, he, h₁⟩ | ⟨-, g, g', h₁⟩
  · obtain rfl := (List.cons.inj (ht.symm.trans h₁)).1
    exact ⟨_, he⟩
  · exact absurd (List.cons.inj (ht.symm.trans h₁)).2 fun e => List.cons_ne_self _ _ e.symm

/-- **A statement's step above the same frames is its `exec`**: for every context `c`, thread
`t` whose top frame `f` above `rest` is at a statement of its block `b` and memory `m`, if `step`
gives `.next t₂ m₂` with `t₂`'s frames `f' :: rest`, then `exec` of that statement continues with
`f'` at some scope, step count and memory. -/
theorem step_stmt_exec {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f f' : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₂ m₂)) (ht : t₂.frames = f' :: rest) :
    ∃ s k m', exec c s k f b.stmts[f.pc] = .ok (.next f' m') := by
  obtain ⟨m', he⟩ := step_stmt_exec_at hf hb hpc hs ht
  exact ⟨_, _, m', he⟩

/-- **A terminator's step above the same frames enters a block at the step's scope**: for every
context `c`, thread `t` whose top frame `f` above `rest` is past the statements of its block `b`
and memory `m`, if `step` gives `.next t₁ m₁` with `t₁`'s frames `f₁ :: rest`, then `f₁` has the
registers, the label and the position of a frame `enter` gives from `f` at the step's scope
`c.scope m f t.k` and some label. -/
theorem step_term_enter_at {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f f₁ : Frame}
    {rest : List Frame} {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
    (hs : step c t m = .ok (.next t₁ m₁)) (h₁ : t₁.frames = f₁ :: rest) :
    ∃ d v, enter (c.scope m f t.k) f d = .ok v ∧ f₁.regs = v.regs ∧ f₁.label = v.label ∧
      f₁.pc = v.pc := by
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
       refine ⟨_, _, ‹_›, ?_, ?_, ?_⟩ <;> rfl)
    | exact absurd (List.cons.inj h₁).2.symm (List.cons_ne_self _ _)

/-- **A terminator's step above the same frames enters a block**: for every context `c`, thread
`t` whose top frame `f` above `rest` is past the statements of its block `b` and memory `m`, if
`step` gives `.next t₁ m₁` with `t₁`'s frames `f₁ :: rest`, then `f₁` has the registers, the
label and the position of a frame `enter` gives from `f` at some scope and label. -/
theorem step_term_enter {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f f₁ : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
    (hs : step c t m = .ok (.next t₁ m₁)) (h₁ : t₁.frames = f₁ :: rest) :
    ∃ s d v, enter s f d = .ok v ∧ f₁.regs = v.regs ∧ f₁.label = v.label ∧ f₁.pc = v.pc := by
  obtain ⟨d, v, he, hr⟩ := step_term_enter_at hf hb hpc hs h₁
  exact ⟨_, d, v, he, hr⟩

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
    · obtain ⟨m', he⟩ := step_stmt_exec_at hf hb hpc hs h₁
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
    obtain ⟨d, v, he, hreg, hlab, -⟩ := step_term_enter_at hf hb hpc hs h₁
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
      obtain ⟨d, fv, he, -, hlab, hpc₁⟩ := step_term_enter_at hf hb hpc hs h₁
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

/-- **The `phi`s' operands of a successful `phi` evaluation evaluate to its values**, for every
scope `s`, label `l` and statements `sts` whose operands for the edge from `l` are `ops`
(`phiOpsL`): if `phiVal` at each gives `xs` (`List.mapM`), `ops` evaluate to `xs` (`evalOps`), the
converse of `mapM_phiVal`. -/
theorem evalOps_of_mapM {s : Scope} {l : Nat} :
    ∀ {sts : List Stmt} {ops : List (Option Nat × Ty × Value)} {xs : List Val},
    phiOpsL l sts = some ops → sts.mapM (phiVal s l) = .ok xs → evalOps s ops = .ok xs
  | [], ops, xs, h, hx => by
    simp only [phiOpsL, Option.some.injEq] at h
    subst h
    simp only [List.mapM_nil, pure, Except.pure, Except.ok.injEq] at hx
    subst hx
    rfl
  | st :: sts, ops, xs, h, hx => by
    unfold phiOpsL at h
    split at h
    · rename_i t inc hmd hinst
      split at h
      · rename_i v w ops' hf hrest
        simp only [Option.some.injEq] at h
        subst h
        have hst : phiVal s l st = evalV s t v := by
          simp only [phiVal, Stmt.checkMd, hmd, hinst, hf]
          rfl
        rw [List.mapM_cons, hst] at hx
        cases hv : evalV s t v with
        | error e => rw [hv] at hx; cases hx
        | ok x =>
          rw [hv] at hx
          cases hm : sts.mapM (phiVal s l) with
          | error e => simp only [hm, bind, Except.bind] at hx; cases hx
          | ok xs' =>
            simp only [hm, bind, Except.bind, pure, Except.pure, Except.ok.injEq] at hx
            subst hx
            exact evalOps_cons hv (evalOps_of_mapM hrest hm)
      · cases h
    · cases h

/-- **Entering a block sets its `phi`s to their operands' values**: for every scope `s`, frame
`f` and label `d` whose block's `phi`s have operands `ops` for the edge from `f`'s block
(`phiOps`), if `enter` gives `f'`, the operands evaluate at `s` to values `xs` and `f'`'s registers
are `f`'s with the `phi`s' registers set to `xs` (`setRegs`; `enter_of_phiOps` gives the
converse). -/
theorem enter_phis {s : Scope} {f f' : Frame} {d : Nat} {ops : List (Option Nat × Ty × Value)}
    (he : enter s f d = .ok f') (hops : phiOps f.fn f.label d = some ops) :
    ∃ xs, evalOps s ops = .ok xs ∧ f'.regs = setRegs (ops.map (·.1)) xs f.regs := by
  unfold phiOps at hops
  split at hops
  · rename_i b hb
    rw [enter_of_find hb] at he
    cases hm : (b.stmts.toList.takeWhile isPhi).mapM (phiVal s f.label) with
    | error e => rw [hm] at he; cases he
    | ok vals =>
      rw [hm] at he
      simp only [bind, Except.bind, pure, Except.pure, Except.ok.injEq] at he
      subst he
      have hx := evalOps_of_mapM hops hm
      refine ⟨vals, hx, ?_⟩
      rw [(mapM_phiVal hops hx).2]
      exact foldl_set_regs _ _ f
  · cases hops

/-- **A run of one frame takes each edge's step and sets the `phi`s it enters**, for every context
`c` and run `FrameSteps c t m w t' m'` of one frame from frames `f :: rest`: at every split
`w = w₀ ++ u :: v :: w'` where the `phi`s of block `v` of `f`'s function have operands `ops` for
the edge from `u` (`phiOps`), the steps from `t` on `m` reach a thread `t₀` on `m₀` whose frames
are `g :: rest`, `g` in `f`'s function at block `u` (its block `b`) past `b`'s statements, whose
step gives `t₁` on `m₁` with frames `f₁ :: rest`, `f₁` in `f`'s function at block `v` and position
`phiCount f.fn v` (`FrameSteps.leave`); `f₁` holds `g` with the `phi`s' registers set to the
operands' values at that step's scope (`step_term_enter_at`, `enter_phis`). -/
theorem FrameSteps.phis_edge {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {w₀ : List Nat} {u v : Nat} {w' : List Nat}
    {ops : List (Option Nat × Ty × Value)} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hw : w = w₀ ++ u :: v :: w') (hops : phiOps f.fn u v = some ops) :
    ∃ t₀ m₀ g b t₁ m₁ f₁, Steps c t m t₀ m₀ ∧ t₀.frames = g :: rest ∧ g.fn = f.fn ∧ g.label = u ∧
      g.fn.blocks.find? (·.label == g.label) = some b ∧ b.stmts.size ≤ g.pc ∧
      step c t₀ m₀ = .ok (.next t₁ m₁) ∧
      FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧
      f₁.label = v ∧ f₁.pc = phiCount f.fn v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
      ∃ xs, evalOps (c.scope m₀ g t₀.k) ops = .ok xs ∧
        f₁.regs = setRegs (ops.map (·.1)) xs g.regs := by
  obtain ⟨t₀, m₀, g, b, t₁, m₁, f₁, hS, h₀, hg, hgl, hgb, hgp, hst, h₁, hP, hfn, hl, hp, hR⟩ :=
    h.leave hf hw
  obtain ⟨d, fv, he, hreg, hlab, -⟩ := step_term_enter_at h₀ hgb hgp hst h₁
  obtain ⟨-, hvd, -⟩ := enter_fields he
  obtain ⟨xs, hx, hr⟩ := enter_phis he (by rw [hg, hgl, ← hvd, ← hlab, hl]; exact hops)
  exact ⟨t₀, m₀, g, b, t₁, m₁, f₁, hS, h₀, hg, hgl, hgb, hgp, hst, hP, h₁, hfn, hl, hp, hR, xs, hx,
    hreg.trans hr⟩

/-- **A run of one frame sets each block's `phi`s at the edge into it**, for every context `c`
and run `FrameSteps c t m w t' m'` of one frame from frames `f :: rest`: at every split
`w = w₀ ++ u :: v :: w'` where the `phi`s of block `v` of `f`'s function have operands `ops` for
the edge from `u` (`phiOps`), the run splits at the edge (`FrameSteps.leave`) and the frame at
`v`'s entry holds the frame `g` before the edge's step with the `phi`s' registers set to the
operands' values at that step's scope (`FrameSteps.phis_edge`, without the edge's step). -/
theorem FrameSteps.phis {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {w₀ : List Nat} {u v : Nat} {w' : List Nat}
    {ops : List (Option Nat × Ty × Value)} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hw : w = w₀ ++ u :: v :: w') (hops : phiOps f.fn u v = some ops) :
    ∃ t₀ m₀ g t₁ m₁ f₁, Steps c t m t₀ m₀ ∧ t₀.frames = g :: rest ∧ g.fn = f.fn ∧ g.label = u ∧
      FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧
      f₁.label = v ∧ f₁.pc = phiCount f.fn v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
      ∃ xs, evalOps (c.scope m₀ g t₀.k) ops = .ok xs ∧
        f₁.regs = setRegs (ops.map (·.1)) xs g.regs := by
  obtain ⟨t₀, m₀, g, -, t₁, m₁, f₁, hS, h₀, hg, hgl, -, -, -, hP, hr⟩ := h.phis_edge hf hw hops
  exact ⟨t₀, m₀, g, t₁, m₁, f₁, hS, h₀, hg, hgl, hP, hr⟩

/-- **A run of one frame across a cut splits at the cut's label**, for every context `c`, run
`FrameSteps c t m w t' m'` of one frame from a thread `t` whose frames are `f :: rest`, rank `rk`
and label `d` at which the cut check accepts `f`'s function (`Func.cutAt`), with
`rk f.label < rk d`: if `w` has a label `v` with `rk d ≤ rk v`, the steps from `t` on `m` are a
run of one frame along `w₁`, which takes a block after its first, to a thread `t₁` on `m₁` whose
frames are `f₁ :: rest`, `f₁` in `f`'s function at block `d` and position `phiCount f.fn d`, then
a run of one frame along `d :: w'` to `t'` on `m'`, with `w = w₁ ++ w'`, `w₁` ending at `d`, and
`v` either `d` or a label of `w'` (`Func.split_of_cutAt` along the run's edges, `FrameSteps.leave`
at the edge into `d`). -/
theorem FrameSteps.cut_split {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {rk : Nat → Nat} {d v : Nat} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d)
    (hv : v ∈ w) (hle : rk d ≤ rk v) :
    ∃ w₁ t₁ m₁ f₁ w', Steps c t m t₁ m₁ ∧ FrameSteps c t m w₁ t₁ m₁ ∧ w₁.tail ≠ [] ∧
      w = w₁ ++ w' ∧ w₁.getLast? = some d ∧
      t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = d ∧ f₁.pc = phiCount f.fn d ∧
      FrameSteps c t₁ m₁ (d :: w') t' m' ∧ (v = d ∨ v ∈ w') := by
  obtain ⟨-, -, -, hw, -, -⟩ := steps_trace h hf
  obtain ⟨l₀, w', rfl, h0, hv'⟩ := Func.split_of_cutAt hc (h.isChain hf) hw hlt hv hle
  obtain ⟨w₁, a, rfl⟩ := (List.eq_nil_or_concat l₀).resolve_left h0
  obtain ⟨t₀, m₀, g, b, t₁, m₁, f₁, hS, -, -, -, -, -, hst, h₁, hP, hfn, hl, hp, hR⟩ :=
    h.leave hf (w₀ := w₁) (u := a) (v := d) (w' := w') (by simp)
  exact ⟨w₁ ++ [a, d], t₁, m₁, f₁, w', hS.trans_step hst (.refl _ _), hP,
    by cases w₁ <;> simp, by simp, by simp, h₁, hfn, hl, hp, hR, hv'⟩

/-- **A run of one frame across a cut enters the cut's label**, for every context `c`, run
`FrameSteps c t m w t' m'` of one frame from a thread `t` whose frames are `f :: rest`, rank `rk`
and label `d` at which the cut check accepts `f`'s function (`Func.cutAt`), with
`rk f.label < rk d`: if `w` has a label `v` with `rk d ≤ rk v`, the steps from `t` on `m` are a
run of one frame along `w₁`, which takes a block after its first, to a thread `t₁` on `m₁` whose
frames are `f₁ :: rest`, `f₁` in `f`'s function at block `d` and position `phiCount f.fn d`, then
a run of one frame along `d :: w'` to `t'` on `m'`, with `v` either `d` or a label of `w'`
(`Func.split_of_cutAt` along the run's edges, `FrameSteps.leave` at the edge into `d`). -/
theorem FrameSteps.cut {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {rk : Nat → Nat} {d v : Nat} (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d)
    (hv : v ∈ w) (hle : rk d ≤ rk v) :
    ∃ w₁ t₁ m₁ f₁ w', Steps c t m t₁ m₁ ∧ FrameSteps c t m w₁ t₁ m₁ ∧ w₁.tail ≠ [] ∧
      t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = d ∧ f₁.pc = phiCount f.fn d ∧
      FrameSteps c t₁ m₁ (d :: w') t' m' ∧ (v = d ∨ v ∈ w') := by
  obtain ⟨w₁, t₁, m₁, f₁, w', h₁, h₂, h₃, -, -, h₄⟩ := h.cut_split hf hc hlt hv hle
  exact ⟨w₁, t₁, m₁, f₁, w', h₁, h₂, h₃, h₄⟩

/-- **A run of one frame keeps its function's parameters**, for every context `c` and run
`FrameSteps c t m w t' m'` of one frame from a thread `t` whose frames are `f :: rest`, with `f`'s
function accepted by the single-definition check (`Func.ssa`): the run ends at frames
`f' :: rest` with `f'` holding `f`'s value at each parameter's name `r`, which no statement has as
its result (`Func.not_param_of_ssa`, `FrameSteps.regs_keep`). -/
theorem FrameSteps.regs_param {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f : Frame}
    {rest : List Frame} {r : Nat} (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hs : f.fn.ssa = true) (hp : r ∈ f.fn.params.filterMap (·.name)) :
    ∃ f', t'.frames = f' :: rest ∧ f'.regs r = f.regs r := by
  obtain ⟨p, hp, hr⟩ := List.mem_filterMap.1 hp
  have hn : r ∉ f.fn.blocks.toList.flatMap LLVM.Block.results := Func.not_param_of_ssa hs hp hr
  have hb : ∀ {u : Nat} {b : LLVM.Block}, f.fn.blocks.find? (·.label == u) = some b →
      r ∉ b.results := fun hb hm =>
    hn (List.mem_flatMap.2 ⟨_, Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb), hm⟩)
  refine h.regs_keep hf (fun b hb' i hi _ e => hb hb' ?_) (fun u _ => ?_)
  · exact List.mem_filterMap.2 ⟨_, Array.getElem_mem_toList hi, e⟩
  · cases hu : f.fn.blocks.find? (·.label == u) with
    | none => unfold Func.definesAt; rw [hu]; rfl
    | some b => rw [Func.definesAt_eq hu]; exact decide_eq_false (hb hu)

/-- **Two runs of one frame, the second from the block the first ends at, are one run**, for every
context `c`: a run `FrameSteps c t m w₁ t₁ m₁` whose last label is `d`, then a run
`FrameSteps c t₁ m₁ (d :: w₂) t₂ m₂`, is a run of one frame along `w₁ ++ w₂` from `t` on `m` to
`t₂` on `m₂` (by induction on the first; its lists are never empty, `steps_trace`). -/
theorem FrameSteps.append {c : Ctx} {t t₁ t₂ : Thread} {m m₁ m₂ : Mem} {w₁ w₂ : List Nat}
    {d : Nat} (h : FrameSteps c t m w₁ t₁ m₁) :
    w₁.getLast? = some d → FrameSteps c t₁ m₁ (d :: w₂) t₂ m₂ →
      FrameSteps c t m (w₁ ++ w₂) t₂ m₂ := by
  induction h with
  | @refl t f rest m hf =>
    intro hd h'
    rw [List.getLast?_singleton, Option.some.injEq] at hd
    subst hd
    rw [List.singleton_append]
    exact h'
  | stmt hf hb hpc hs hn _ ih =>
    intro hd h'
    exact .stmt hf hb hpc hs hn (ih hd h')
  | @term t t₃ t₄ m m₃ m₄ f rest b w hf hb hpc hr hs hrun ih =>
    intro hd h'
    obtain ⟨f₃, h₃, -⟩ := step_term_trace hf hb hpc hr hs
    obtain ⟨-, -, -, hw, -, -⟩ := steps_trace hrun h₃
    cases w with
    | nil => simp at hw
    | cons a w =>
      rw [List.getLast?_cons_cons] at hd
      rw [List.cons_append]
      exact .term hf hb hpc hr hs (ih hd h')

/-- **A run of one frame that leaves its first block runs each of its later statements, by a run
of one frame**, for every context `c` and run `FrameSteps c t m w t' m'` of one frame along the
blocks `w` from a thread `t` whose frames are `f :: rest`, `f`'s first block `b`: if the run takes
a block after its first (`w.tail ≠ []`), then for each statement `i` of `b` at or after `f.pc`, the
steps from `t` on `m` are a run of one frame along `[f.label]` to a thread `t₂` on `m₂` whose
frames are `f₂ :: rest`, `f₂` in `f`'s function at `f`'s block and position `i`, whose step gives
`t₃` on `m₃` with frames `f₃ :: rest`, `f₃` in `f`'s function at `f`'s block and position `i + 1`:
`exec` of statement `i` at the step's scope `c.scope m₂ f₂ t₂.k` continues with `f₃`
(`step_stmt_exec_at`). The steps from `t₃` are a run of one frame along `w` to `t'` on `m'`, and
`f₂` holds `f`'s value at each register that no statement of `b` from `f.pc` to before `i` has as
its result (`exec_regs`). -/
theorem FrameSteps.exec_at_run {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame} {b : LLVM.Block} {i : Nat}, t.frames = f :: rest →
      f.fn.blocks.find? (·.label == f.label) = some b → w.tail ≠ [] → f.pc ≤ i →
      (hi : i < b.stmts.size) →
        ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ FrameSteps c t m [f.label] t₂ m₂ ∧
          t₂.frames = f₂ :: rest ∧ f₂.fn = f.fn ∧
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
    · obtain ⟨m'', he⟩ := step_stmt_exec_at hf hb hpc hs h₁
      rcases Nat.eq_or_lt_of_le hle with rfl | hlt
      · exact ⟨t, m, f₀, t₁, m₁, f₁, .refl _ _, .refl m hf, hf, rfl, rfl, rfl, hs, h₁, hfn, hl,
          hp, ⟨m'', he⟩, hrun, fun _ _ => rfl⟩
      · have hb₁ : f₁.fn.blocks.find? (·.label == f₁.label) = some b₀ := by
          rw [hfn, hl]; exact hb
        obtain ⟨t₄, m₄, f₂, t₃, m₃, f₃, hS, hF, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, hfn₃, hl₃, hp₃, he₂,
          hR, hK⟩ := ih h₁ hb₁ hw (by omega) hi
        rw [hfn] at hfn₂ hfn₃
        rw [hl] at hl₂ hl₃ hF
        refine ⟨t₄, m₄, f₂, t₃, m₃, f₃, .cons hs hS, .stmt hf hb hpc hs hn hF, h₂, hfn₂, hl₂, hp₂,
          hs₂, h₃, hfn₃, hl₃, hp₃, he₂, hR, fun r hr => ?_⟩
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

/-- **A run of one frame that leaves its first block runs each of its later statements**, for
every context `c` and run `FrameSteps c t m w t' m'` of one frame along the blocks `w` from a
thread `t` whose frames are `f :: rest`, `f`'s first block `b`: if the run takes a block after its
first (`w.tail ≠ []`), then for each statement `i` of `b` at or after `f.pc`, the steps from `t` on
`m` reach a thread `t₂` on `m₂` whose frames are `f₂ :: rest`, `f₂` in `f`'s function at `f`'s
block and position `i`, whose step gives `t₃` on `m₃` with frames `f₃ :: rest`, `f₃` in `f`'s
function at `f`'s block and position `i + 1`: `exec` of statement `i` at the step's scope
`c.scope m₂ f₂ t₂.k` continues with `f₃` (`step_stmt_exec_at`). The steps from `t₃` are a run of one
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
  intro f rest b i hf hb hw hle hi
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, -, hr⟩ := h.exec_at_run hf hb hw hle hi
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, hr⟩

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

/-! The words of vadd_b1024.ll's guards: its offsets' `or`s and the `icmp slt` against `n`. -/

/-- **`or` of two words with no set bit in common is their `|||`**, for every width `w`, flags
`fl` and words `a`, `b` with `a &&& b = 0`: LangRef's `or` makes `disjoint` poison only "if both
inputs have a one in the same bit position", and no other flag of `or` makes it poison
(`intBits`). -/
theorem intBin_or_of_and {w : Nat} (fl : IntFlags) {a b : BitVec w} (h : a &&& b = 0) :
    intBin w .or fl (.bits w a) (.bits w b) = .ok (.bits w (a ||| b)) := by
  simp only [intBin, and_self, dite_true, BitVec.cast_eq, intBits, h, bne_self_eq_false,
    Bool.and_false, Bool.false_eq_true, ↓reduceIte]
  rfl

/-- **A word shifted left by `k` and a word below `2 ^ k` have no set bit in common**, for every
width `w`, `k` and words `a`, `b` with `b < 2 ^ k`: `a <<< k`'s bits below `k` are zero, and so
are `b`'s from `k`. -/
theorem shiftLeft_and_lt {w k : Nat} (a : BitVec w) {b : BitVec w} (hb : b.toNat < 2 ^ k) :
    a <<< k &&& b = 0 := by
  apply BitVec.eq_of_getLsbD_eq
  intro i _
  by_cases hik : i < k
  · simp [hik]
  · have h0 : b.getLsbD i = false := by
      rw [← BitVec.testBit_toNat]
      exact Nat.testBit_lt_two_pow (lt_of_lt_of_le hb (Nat.pow_le_pow_right (by omega) (by omega)))
    simp [h0]

/-- **`shl` without `nuw` and `nsw` by `k < w` is the shift**, for every width `w`, flags with
neither, and words `a`, `b` with `b`'s number `k < w`: the word `a <<< k`, bits shifted out lost,
not poison. -/
theorem intBin_shl_lt {w k : Nat} {fl : IntFlags} (hu : fl.nuw = false) (hs : fl.nsw = false)
    (a : BitVec w) {b : BitVec w} (hb : b.toNat = k) (hk : k < w) :
    intBin w .shl fl (.bits w a) (.bits w b) = .ok (.bits w (a <<< k)) := by
  subst hb
  simp only [intBin, and_self, dite_true, BitVec.cast_eq, intBits, hu, hs, Bool.false_and,
    Bool.or_false, show decide (b.toNat ≥ w) = false from decide_eq_false (by omega),
    Bool.false_eq_true, ↓reduceIte]
  rfl

/-- **`or` of a word with a multiple of `2 ^ k` in its zero bits is their sum**, for every width
`w`, flags, `c`, `t < 2 ^ k` and `b` a multiple of `2 ^ k` below `2 ^ K`, with
`c 2^K + t + b < 2 ^ w`: the bits of `c 2^K + t` from `k` to below `K` are zero, those of `b`
are there alone, so `disjoint` does not make it poison. At vadd_b1024.ll's entry block:
`%12` to `%17` (`c` the block index, `K = 10`, `t = tid.x % 128`, `k = 7`, `b = 128 j`) and `%18`
(`c = 0`, `K = 31`, `t = tid.x`, `k = 10`, `b` the shifted block index; MojoProofTest/Dag.lean). -/
theorem intBin_or_low {w c t b k K : Nat} (fl : IntFlags) (ht : t < 2 ^ k) (hb : 2 ^ k ∣ b)
    (hbK : b < 2 ^ K) (h : c * 2 ^ K + t + b < 2 ^ w) :
    intBin w .or fl (.bits w (BitVec.ofNat w (c * 2 ^ K + t))) (.bits w (BitVec.ofNat w b)) =
      .ok (.bits w (BitVec.ofNat w (c * 2 ^ K + t + b))) := by
  have hand : (c * 2 ^ K + t) &&& b = 0 := by
    obtain ⟨d, rfl⟩ := hb
    apply Nat.eq_of_testBit_eq
    intro i
    simp only [Nat.testBit_and, Nat.zero_testBit, Bool.and_eq_false_iff]
    by_cases hi : i < k
    · right
      rw [Nat.mul_comm, Nat.testBit_mul_two_pow]
      simp; omega
    by_cases hK : K ≤ i
    · right
      exact Nat.testBit_lt_two_pow (lt_of_lt_of_le hbK (Nat.pow_le_pow_right (by omega) hK))
    · left
      have htK : t < 2 ^ K := lt_of_lt_of_le ht (Nat.pow_le_pow_right (by omega) (by omega))
      rw [Nat.mul_comm c, Nat.testBit_two_pow_mul_add c htK i, ite_eq_left (by omega)]
      exact Nat.testBit_lt_two_pow (lt_of_lt_of_le ht (Nat.pow_le_pow_right (by omega) (by omega)))
  have h1 : BitVec.ofNat w (c * 2 ^ K + t) &&& BitVec.ofNat w b = 0 := by
    apply BitVec.eq_of_toNat_eq
    simp [Nat.mod_eq_of_lt (by omega : c * 2 ^ K + t < 2 ^ w),
      Nat.mod_eq_of_lt (by omega : b < 2 ^ w), hand]
  rw [intBin_or_of_and fl h1, ← BitVec.add_eq_or_of_and_eq_zero _ _ h1, BitVec.ofNat_add_ofNat]

/-- **`or` of a word below `2 ^ K` above a multiple of `2 ^ K` with the ones from bit `k` to bit
`K - 1`** is the word of the multiple plus the ones plus the word's bits below `k`, for every
width `w`, flags `fl` without `disjoint`, `c`, `k ≤ K` and `t < 2 ^ K`: the `or` sets bits `k` to
`K - 1` whatever `t`'s are there, keeps `t`'s below `k` and `c`'s from `K`, and without
`disjoint` an overlap is not poison; no bound on `w` (both sides are read modulo `2 ^ w`). At
vadd_b1024.ll's `%19`, `or` of `%18` with 896 (`c` the block index, `K = 10`, `k = 7`,
`t = tid.x`): the offset `ctaid.x * 2^10 + tid.x % 128 + 896` for every `tid.x` below 1024
(MojoProofTest/Dag.lean). -/
theorem intBin_or_ones {w c t k K : Nat} (fl : IntFlags) (hfl : fl.disjoint = false)
    (hk : k ≤ K) (ht : t < 2 ^ K) :
    intBin w .or fl (.bits w (BitVec.ofNat w (c * 2 ^ K + t)))
        (.bits w (BitVec.ofNat w (2 ^ K - 2 ^ k))) =
      .ok (.bits w (BitVec.ofNat w (c * 2 ^ K + t % 2 ^ k + (2 ^ K - 2 ^ k)))) := by
  have hy : 2 ^ K - 2 ^ k = 2 ^ k * (2 ^ (K - k) - 1) := by
    rw [Nat.mul_sub_one, ← Nat.pow_add, Nat.add_sub_cancel' hk]
  have hm : t % 2 ^ k < 2 ^ k := Nat.mod_lt _ (Nat.two_pow_pos k)
  have hkK : 2 ^ k ≤ 2 ^ K := Nat.pow_le_pow_right (by omega) hk
  have hlow : 2 ^ k * (2 ^ (K - k) - 1) + t % 2 ^ k < 2 ^ K := by rw [← hy]; omega
  have e : c * 2 ^ K + t % 2 ^ k + (2 ^ K - 2 ^ k) =
      2 ^ K * c + (2 ^ k * (2 ^ (K - k) - 1) + t % 2 ^ k) := by
    rw [← hy, Nat.mul_comm (2 ^ K) c]; omega
  have hor : (c * 2 ^ K + t) ||| (2 ^ K - 2 ^ k) = c * 2 ^ K + t % 2 ^ k + (2 ^ K - 2 ^ k) := by
    rw [e, Nat.mul_comm c]
    apply Nat.eq_of_testBit_eq
    intro i
    rw [Nat.testBit_or, Nat.testBit_two_pow_mul_add c ht i, Nat.testBit_two_pow_mul_add c hlow i,
      Nat.testBit_two_pow_mul_add _ hm i, hy, Nat.testBit_two_pow_mul,
      Nat.testBit_two_pow_sub_one, Nat.testBit_mod_two_pow]
    by_cases h1 : i < k
    · have h2 : i < K := by omega
      simp [h1, h2]
    · by_cases h2 : i < K
      · have h3 : i - k < K - k := by omega
        have h4 : k ≤ i := by omega
        simp [h1, h2, h3, h4]
      · have h3 : ¬ i - k < K - k := by omega
        simp [h2, h3]
  have h2 : BitVec.ofNat w (c * 2 ^ K + t) ||| BitVec.ofNat w (2 ^ K - 2 ^ k) =
      BitVec.ofNat w (c * 2 ^ K + t % 2 ^ k + (2 ^ K - 2 ^ k)) := by
    rw [← BitVec.ofNat_or, hor]
  simp only [intBin, and_self, dite_true, BitVec.cast_eq, intBits, hfl, Bool.false_and, h2,
    Bool.false_eq_true, ↓reduceIte]
  rfl

/-- **An `icmp slt` with bit 0 set is the order of the words' numbers**, for every layout,
memory, width `w` and `a`, `b` with `2 a`, `2 b` below `2 ^ w` (so both are non-negative as
signed words): if `icmpV .slt` of the words of `a` and `b` is a word `r` with bit 0 set, then
`a < b` (`icmp_bits`, `ICmp.slt_ofNat`). At vadd_b1024.ll's guards `%20` to `%27`, the offset
against the argument `n` (`vadd1024_guard_lt`, MojoProofTest/Dag.lean). -/
theorem icmpV_slt_lt {l : Layout} {m : Mem} {w a b : Nat} {r : Val} (ha : 2 * a < 2 ^ w)
    (hb : 2 * b < 2 ^ w)
    (h : icmpV l m .slt (.int w) (.bits w (BitVec.ofNat w a)) (.bits w (BitVec.ofNat w b)) =
      .ok r)
    (hr : ∃ (z : Nat) (bv : BitVec z), r = .bits z bv ∧ bv.getLsbD 0 = true) : a < b := by
  rw [icmp_bits, ICmp.slt_ofNat ha hb] at h
  obtain ⟨z, bv, rfl, hbit⟩ := hr
  by_contra hn
  rw [decide_eq_false hn] at h
  cases h
  exact absurd hbit (by decide)

/-- **A thread at a `ret`**: its top frame `f` is past the statements of its block (the first
block of `f`'s function with `f`'s label, as `step` finds it), and that block's terminator is a
`ret`: the next step of the thread is the return. -/
def AtRet (t : Thread) : Prop :=
  ∃ f rest b rv, t.frames = f :: rest ∧ f.fn.blocks.find? (·.label == f.label) = some b ∧
    b.stmts.size ≤ f.pc ∧ b.term = .ret rv

/-- **What `frameSteps?` gives ends at a `ret`**: for every context, fuel, threads `t`, `t'`,
memories and labels `w`, if `frameSteps?` gives `w`, `t'` and `m'`, then `t'` is at a `ret`
(`AtRet`): `frameSteps?` gives a result only there. With `frameSteps?_sound` (the run), the
two facts of a result. -/
theorem frameSteps?_ret {c : Ctx} : ∀ {fuel : Nat} {t t' : Thread} {m m' : Mem} {w : List Nat},
    frameSteps? c fuel t m = some (w, t', m') → AtRet t'
  | 0, _, _, _, _, _, h => by cases h
  | fuel + 1, t, t', m, m', w, h => by
    unfold frameSteps? at h
    split at h
    · cases h
    next f rest hf =>
      split at h
      · cases h
      next b hb =>
        split at h
        · split at h
          · split at h
            · exact frameSteps?_ret h
            · cases h
          · cases h
        next hpc =>
          split at h
          next rv hT =>
            cases h
            exact ⟨f, rest, b, rv, hf, hb, Nat.not_lt.1 hpc, hT⟩
          · split at h
            · cases h₁ : frameSteps? c fuel _ _ with
              | none => rw [h₁] at h; cases h
              | some r =>
                obtain ⟨w₁, t₂, m₂⟩ := r
                rw [h₁] at h
                cases h
                exact frameSteps?_ret h₁
            · cases h

/-- **A run of one frame is steps**: for every context `c`, every run `FrameSteps c t m w t' m'`
of one frame is steps that continue the thread (`Steps c t m t' m'`), one for each statement and
terminator it runs. -/
theorem FrameSteps.steps {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') : Steps c t m t' m' := by
  induction h with
  | refl => exact .refl _ _
  | stmt _ _ _ hs _ _ ih => exact .cons hs ih
  | term _ _ _ _ hs _ ih => exact .cons hs ih

/-- **A statement that writes no block**, at intrinsics `is` (a program's `Program.intrinsics`):
one that is no `store`, no `atomicrmw` and no call of a function that `is` names a lifetime
marker (`Intrinsic.lifetime`), the statements of which `exec` changes a block. An `alloca` adds a
block and changes none; a call of a defined function runs in another frame. -/
def _root_.MojoProof.LLVM.Stmt.noWrite (is : List (String × Intrinsic)) (st : Stmt) : Bool :=
  match st.inst with
  | .store .. | .atomicrmw .. => false
  | .call _ _ (.fn g) _ => !(is.lookup g matches some (.lifetime _))
  | _ => true

/-- **A block that writes no block**: every statement of the first block of function `fn`
labelled `u` writes no block at intrinsics `is` (`Stmt.noWrite`); true when no block is. -/
def _root_.MojoProof.LLVM.Func.noWriteAt (fn : Func) (is : List (String × Intrinsic)) (u : Nat) :
    Bool :=
  (fn.blocks.find? (·.label == u)).all fun b => b.stmts.all (Stmt.noWrite is)

/-- An intrinsic other than a lifetime marker that completes keeps the memory, for every context,
scope, flags and arguments: `intrinsic` gives the scope's memory back. -/
theorem intrinsic_mem {c : Ctx} {s : Scope} {fm : FastMath} {i : Intrinsic}
    {args : List Val} {v : Option Val} {m' : Mem} (hi : ∀ b, i ≠ .lifetime b)
    (h : intrinsic c s fm i args = .ok (some (v, m'))) : m' = s.mem := by
  unfold intrinsic at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals first
    | (cases h; done)
    | (cases h; rfl)
    | exact absurd rfl (hi _)

/-- **A statement that writes no block keeps every block**: for every context, scope, step count,
frame and statement that writes no block at the program's intrinsics (`Stmt.noWrite`), a
statement that continues keeps every block `x` of the scope's memory at its number `cb`, bytes
included (an `alloca` by `Mem.alloc_some_blocks`, an intrinsic by `intrinsic_mem`; a load only
adds a trace event). -/
theorem exec_noWrite {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    (hk : st.noWrite c.prog.intrinsics = true) (h : exec c s k f st = .ok (.next f' m'))
    {cb : Nat} {x : Sem.Block} (hx : s.mem.blocks cb = some x) : m'.blocks cb = some x := by
  have hst : ∀ {vol v p al}, st.inst ≠ .store vol v p al := fun e => by
    simp [Stmt.noWrite, e] at hk
  have hat : ∀ {vol op p v sc ord al}, st.inst ≠ .atomicrmw vol op p v sc ord al := fun e => by
    simp [Stmt.noWrite, e] at hk
  have hca : ∀ {fm ret g args i}, st.inst = .call fm ret (.fn g) args →
      c.prog.intrinsics.lookup g = some i → ∀ b, i ≠ .lifetime b := fun e hg b hb => by
    subst hb
    simp [Stmt.noWrite, e, hg] at hk
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first
    | with_reducible exact hx
    | exact hx
    | exact absurd ‹st.inst = _› hst
    | exact absurd ‹st.inst = _› hat
    | (obtain rfl := intrinsic_mem (hca ‹_› ‹_›) ‹intrinsic _ _ _ _ _ = _›
       exact hx)
    | exact Mem.alloc_some_blocks (Option.not_isSome_iff_eq_none.mp ‹_›) hx
    | cases ‹throw _ = Except.ok _›

/-- A statement's step gives the memory back (a call) or the one the statement's `exec` gives. -/
private theorem step_stmt_mem {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f : Frame}
    {rest : List Frame} {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : f.pc < b.stmts.size)
    (hs : step c t m = .ok (.next t₁ m₁)) :
    m₁ = m ∨ ∃ f', exec c (c.scope m f t.k) t.k f b.stmts[f.pc] = .ok (.next f' m₁) := by
  rcases step_stmt_cases hf hb hpc hs with ⟨f', he, -⟩ | ⟨h, -⟩
  exacts [.inr ⟨f', he⟩, .inl h]

/-- A terminator's step other than a `ret` gives the memory back. -/
private theorem step_term_mem {c : Ctx} {t t₁ : Thread} {m m₁ : Mem} {f : Frame}
    {rest : List Frame} {b : LLVM.Block} (hf : t.frames = f :: rest)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hpc : b.stmts.size ≤ f.pc)
    (hr : ∀ rv, b.term ≠ .ret rv) (hs : step c t m = .ok (.next t₁ m₁)) : m₁ = m := by
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at hs
  have hpc' : ¬ f.pc < b.stmts.size := Nat.not_lt.2 hpc
  simp only [hb, hpc', ↓reduceDIte] at hs
  simp only [bind, Except.bind, pure, Except.pure] at hs
  repeat' split at hs
  all_goals cases hs
  all_goals first | rfl | exact absurd ‹b.term = .ret _› (hr _)

/-- **A run of one frame along blocks that write no block keeps every block**: for every context
`c` and run `FrameSteps c t m w t' m'` from a thread whose frames are `f :: rest`, if every label
of `w` is that of no block of `f`'s function or of one whose statements write no block at the
program's intrinsics (`Func.noWriteAt`: no `store`, no `atomicrmw`, no call of a lifetime
marker), every block `x` of `m` at its number `cb` is block `cb` of `m'`, bytes included. Each
statement's step by `exec_noWrite` (the run's statements are its blocks'), each terminator's
keeps the memory. -/
theorem FrameSteps.noWrite {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') :
    ∀ {f : Frame} {rest : List Frame}, t.frames = f :: rest →
      (∀ u ∈ w, f.fn.noWriteAt c.prog.intrinsics u = true) →
      ∀ {cb : Nat} {x : Sem.Block}, m.blocks cb = some x → m'.blocks cb = some x := by
  induction h with
  | refl m hf =>
    intro _ _ _ _ _ _ hx
    exact hx
  | @stmt t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hs hn hw ih =>
    intro f rest h' hk cb x hx
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    rcases step_stmt_trace hf hb hpc hs with ⟨f₁, h₁, hfn, hl, -, -⟩ | ⟨g, h₁, -⟩
    · obtain ⟨-, -, -, hw₁, -, -⟩ := steps_trace hw h₁
      have hx₁ : m₁.blocks cb = some x := by
        rcases step_stmt_mem hf hb hpc hs with rfl | ⟨f', he⟩
        · exact hx
        · have hu := hk _ (List.mem_of_mem_head? (hl ▸ hw₁))
          simp only [Func.noWriteAt, hb, Option.all_some, Array.all_eq_true] at hu
          exact exec_noWrite (hu _ hpc) he hx
      exact ih h₁ (by rw [hfn]; exact hk) hx₁
    · rw [h₁, hf] at hn
      simp only [List.length_cons] at hn
      omega
  | @term t t₁ t₂ m m₁ m₂ f₀ rest₀ b w hf hb hpc hr hs hw ih =>
    intro f rest h' hk cb x hx
    rw [hf] at h'
    obtain ⟨rfl, rfl⟩ := List.cons.inj h'
    obtain ⟨f₁, h₁, hfn, -⟩ := step_term_trace hf hb hpc hr hs
    have e : m₁ = m := step_term_mem hf hb hpc hr hs
    exact ih h₁ (by rw [hfn]; exact fun u hu => hk u (List.mem_cons_of_mem _ hu))
      (by rw [e]; exact hx)

/-- **No label past a label defines a register when no block past it does**: for every function
`fn`, rank `rk`, label `d` and register `r`, if no block of `fn` whose label has rank above `d`'s
defines `r` (`Func.definesAt`), no such label does (a label without a block defines nothing). -/
theorem Func.definesAt_past {fn : Func} {rk : Nat → Nat} {d r : Nat}
    (h : ∀ b ∈ fn.blocks.toList, rk d < rk b.label → fn.definesAt b.label r = false) :
    ∀ u, rk d < rk u → fn.definesAt u r = false := by
  intro u hu
  cases hb : fn.blocks.find? (·.label == u) with
  | none => unfold Func.definesAt; rw [hb]; rfl
  | some b =>
    have hbl := beq_iff_eq.1 (Array.find?_some (p := fun x : LLVM.Block => x.label == u) hb)
    rw [← hbl] at hu ⊢
    exact h b (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb)) hu

/-- **A run of one frame past a statement ran it, at a state the run reaches**, for every context
`c`, run `FrameSteps c t m w t' m'` of one frame from frames `f :: rest` to `f' :: rest'`, rank
`rk` at which the order check accepts `f`'s function (`Func.forwardBy`), label `d` at which its
cut check does (`Func.cutAt`) with `rk f.label < rk d`, and statement `i` of `d`'s block `b` at or
after its `phi`s: if `w` has a label of rank above `d`'s, `w = w₁ ++ w₂` with `w₁` ending at `d`,
and the steps from `t` on `m` are a run of one frame along `w₁` to a thread `t₂` on `m₂` whose
frames are `g :: rest`, `g` in `f`'s function at block `d` and position `i`, whose step gives `t₃`
on `m₃` with frames `g' :: rest`: `exec` of statement `i` at the step's scope `c.scope m₂ g t₂.k`
and step count `t₂.k` continues with `g'` (`FrameSteps.cut_split`, `FrameSteps.exec_at_run`,
`FrameSteps.append`), and the steps from `t₃` are a run of one frame along `d :: w₂` to `t'` on
`m'`. `f'` holds `g`'s value at each register `r` other than the statement's result that no later
statement of `b` and no label of rank above `d`'s defines (`FrameSteps.regs_keep`, `exec_regs`),
and, when the single-definition check accepts the function (`Func.ssa`), `g'`'s value at the
statement's result (`FrameSteps.regs_def`). -/
theorem FrameSteps.past_at {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f f' : Frame}
    {rest rest' : List Frame} {rk : Nat → Nat} {d v i : Nat} {b : LLVM.Block}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hr : f.fn.forwardBy rk = true) (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d)
    (hv : v ∈ w) (hle : rk d < rk v) (hb : f.fn.blocks.find? (·.label == d) = some b)
    (hi : i < b.stmts.size) (hp : phiCount f.fn d ≤ i) :
    ∃ w₁ w₂ t₂ m₂ g t₃ m₃ g' m'', w = w₁ ++ w₂ ∧ w₁.getLast? = some d ∧
      FrameSteps c t m w₁ t₂ m₂ ∧ Steps c t m t₂ m₂ ∧ t₂.frames = g :: rest ∧ g.fn = f.fn ∧
      g.label = d ∧ g.pc = i ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = g' :: rest ∧
      exec c (c.scope m₂ g t₂.k) t₂.k g b.stmts[i] = .ok (.next g' m'') ∧
      FrameSteps c t₃ m₃ (d :: w₂) t' m' ∧
      (∀ r, b.stmts[i].res ≠ some r →
        (∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some r) →
        (∀ u, rk d < rk u → f.fn.definesAt u r = false) → f'.regs r = g.regs r) ∧
      (f.fn.ssa = true → ∀ r, b.stmts[i].res = some r → f'.regs r = g'.regs r) := by
  obtain ⟨w₁, t₁, m₁, f₁, w', hS₁, hP₁, -, hw, hd, h₁, hfn₁, hl₁, hp₁, hR, hv'⟩ :=
    h.cut_split hf hc hlt hv (Nat.le_of_lt hle)
  have hv'' : v ∈ w' := hv'.resolve_left fun e => by rw [e] at hle; exact Nat.lt_irrefl _ hle
  have hb₁ : f₁.fn.blocks.find? (·.label == f₁.label) = some b := by rw [hfn₁, hl₁]; exact hb
  obtain ⟨t₂, m₂, g₂, t₃, m₃, g₃, hS₂, hP₂, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, hfn₃, hl₃, hp₃,
    ⟨m'', he⟩, hR₃, -⟩ :=
    hR.exec_at_run h₁ hb₁ (by simpa using List.ne_nil_of_mem hv'') (by rw [hp₁]; exact hp) hi
  have hb₃ : g₃.fn.blocks.find? (·.label == g₃.label) = some b := by
    rw [hfn₃, hl₃]; exact hb₁
  rw [hl₁] at hP₂
  refine ⟨w₁, w', t₂, m₂, g₂, t₃, m₃, g₃, m'', hw, hd, by simpa using hP₁.append hd hP₂,
    hS₁.trans hS₂, h₂, hfn₂.trans hfn₁, hl₂.trans hl₁, hp₂, hs₂, h₃, he, hR₃,
    fun r hne hk hu => ?_, fun hs r hres => ?_⟩
  · have hpw := Func.pairwise_of_isChain (by rw [hfn₁]; exact hr) (hR.isChain h₁)
    obtain ⟨f'', h'', hk'⟩ := hR₃.regs_keep h₃ (r := r)
      (fun b' hb' j hj hpj => by
        rw [hb₃] at hb'
        obtain rfl := Option.some.inj hb'
        exact hk j hj (by omega))
      (fun u hu' => by
        rw [hfn₃, hfn₁]
        exact hu u (List.rel_of_pairwise_cons hpw hu'))
    rw [ht'] at h''
    obtain ⟨rfl, -⟩ := List.cons.inj h''
    exact hk'.trans (exec_regs he hne)
  · exact hR₃.regs_def h₃ ht' (by rw [hfn₃, hfn₁]; exact hr) (by rw [hfn₃, hfn₁]; exact hs) hb₃
      hi (by omega) hres

/-- **A run of one frame past a statement ran it**, for every context `c`, run
`FrameSteps c t m w t' m'` of one frame from frames `f :: rest` to `f' :: rest'`, rank `rk` at
which the order check accepts `f`'s function (`Func.forwardBy`), label `d` at which its cut check
does (`Func.cutAt`) with `rk f.label < rk d`, and statement `i` of `d`'s block `b` at or after its
`phi`s: if `w` has a label of rank above `d`'s, `exec` of statement `i` ran, at a scope with the
registers of a frame `g`, and continued with frame `g'`. `f'` holds `g`'s value at each register
`r` other than the statement's result that no later statement of `b` and no label of rank above
`d`'s defines (`FrameSteps.regs_keep`, `exec_regs`), and, when the single-definition check accepts
the function (`Func.ssa`), `g'`'s value at the statement's result (`FrameSteps.regs_def`). -/
theorem FrameSteps.past {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f f' : Frame}
    {rest rest' : List Frame} {rk : Nat → Nat} {d v i : Nat} {b : LLVM.Block}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hr : f.fn.forwardBy rk = true) (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d)
    (hv : v ∈ w) (hle : rk d < rk v) (hb : f.fn.blocks.find? (·.label == d) = some b)
    (hi : i < b.stmts.size) (hp : phiCount f.fn d ≤ i) :
    ∃ s k g g' m'', exec c s k g b.stmts[i] = .ok (.next g' m'') ∧ s.regs = g.regs ∧
      (∀ r, b.stmts[i].res ≠ some r →
        (∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some r) →
        (∀ u, rk d < rk u → f.fn.definesAt u r = false) → f'.regs r = g.regs r) ∧
      (f.fn.ssa = true → ∀ r, b.stmts[i].res = some r → f'.regs r = g'.regs r) := by
  obtain ⟨w₁, w₂, t₂, m₂, g, t₃, m₃, g', m'', -, -, -, -, -, -, -, -, -, -, he, -, hK, hD⟩ :=
    h.past_at hf ht' hr hc hlt hv hle hb hi hp
  exact ⟨_, _, g, g', m'', he, rfl, hK, hD⟩

end MojoProof.Sym
