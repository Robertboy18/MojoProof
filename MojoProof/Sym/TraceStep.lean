import MojoProof.Sym.Rel

/-! # A terminator's step and the frame's decisions

`step` at a block's terminator other than a `ret` puts the decision of the edge it takes
(`Term.dec`) before the frame's trace (`Frame.trace`), whatever the terminator and its operands
(`step_term_trace`): the one-step case of reading a frame's trace as the decisions of the edges
its path took, newest first (docs/proofs/safe.md's `dec`). -/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A terminator's step records its edge's decision.** For every context `c`, thread `t` whose
top frame `f` is at its block `b`'s terminator (`f.pc` not below `b.stmts.size`), other than a
`ret`, and memory `m`: if `step` gives `.next t₂ m₂`, then `t₂`'s frames are `f' :: rest`, `f'` in
`f`'s function, and `f'.trace` is `b.term.dec f.label f'.label ++ f.trace`, the decision of the
edge from `f`'s block to `f'`'s (`Term.dec`: `[(f.label, f'.label)]` for a conditional branch
with two distinct targets and for a `switch`, `[]` for a `br` and for a conditional branch whose
targets are one block). -/
theorem step_term_trace {c : Ctx} {t t₂ : Thread} {m m₂ : Mem} {f : Frame} {rest : List Frame}
    {b : LLVM.Block} (hf : t.frames = f :: rest) (hb : f.fn.blocks.find? (·.label == f.label) = some b)
    (hpc : b.stmts.size ≤ f.pc) (hr : ∀ rv, b.term ≠ Term.ret rv)
    (hs : step c t m = .ok (.next t₂ m₂)) :
    ∃ f', t₂.frames = f' :: rest ∧ f'.fn = f.fn ∧
      f'.trace = b.term.dec f.label f'.label ++ f.trace := by
  obtain ⟨fs, k⟩ := t
  dsimp only at hf
  subst hf
  unfold step at hs
  have hlt : ¬ f.pc < b.stmts.size := Nat.not_lt.2 hpc
  simp only [hb, hlt, ↓reduceDIte] at hs
  generalize hT : b.term = T at hs hr
  cases T with
  | br d =>
    dsimp only at hs
    cases he : enter (c.scope m f k) f d with
    | error e => rw [he] at hs; cases hs
    | ok v =>
      rw [he] at hs
      simp only [bind, Except.bind, pure, Except.pure, Except.ok.injEq, Step.next.injEq] at hs
      obtain ⟨rfl, -⟩ := hs
      exact ⟨v, rfl, (enter_fields he).1, by simp only [Term.dec, List.nil_append, enter_trace he]⟩
  | condBr cv d e =>
    dsimp only at hs
    cases hv : evalV (c.scope m f k) (.int 1) cv with
    | error e => rw [hv] at hs; cases hs
    | ok x =>
      rw [hv] at hs
      cases x with
      | bits w x =>
        cases he : enter (c.scope m f k) f (if x.getLsbD 0 then d else e) with
        | error e => simp only [he, bind, Except.bind] at hs; cases hs
        | ok v =>
          simp only [he, bind, Except.bind, pure, Except.pure, Except.ok.injEq,
            Step.next.injEq] at hs
          obtain ⟨rfl, -⟩ := hs
          refine ⟨f.branched d e v, rfl, (enter_fields he).1, ?_⟩
          simp only [Frame.branched, Frame.decided, Term.dec]
      | _ => simp only [bind, Except.bind] at hs; cases hs
  | switch ty sv d cases =>
    dsimp only at hs
    cases hv : evalV (c.scope m f k) ty sv with
    | error e => rw [hv] at hs; cases hs
    | ok x =>
      rw [hv] at hs
      cases x with
      | bits w x =>
        cases he : enter (c.scope m f k) f
            ((cases.find? fun (k, _) => BitVec.ofInt w k == x).map (·.2) |>.getD d) with
        | error e => simp only [he, bind, Except.bind] at hs; cases hs
        | ok v =>
          simp only [he, bind, Except.bind, pure, Except.pure, Except.ok.injEq,
            Step.next.injEq] at hs
          obtain ⟨rfl, -⟩ := hs
          refine ⟨f.switched v, rfl, (enter_fields he).1, ?_⟩
          rw [Frame.switched_eq]
          rfl
      | _ => simp only [bind, Except.bind] at hs; cases hs
  | unreachable => dsimp only at hs; cases hs
  | ret rv => exact absurd rfl (hr rv)

end MojoProof.Sym
