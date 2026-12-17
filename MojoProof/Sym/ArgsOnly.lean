import MojoProof.Sem.Thread

/-!
# Intrinsics whose outcome their arguments alone give

The intrinsics that `intrinsic` (MojoProof/Sem/Thread.lean) evaluates from their arguments'
values alone (`Intrinsic.argsOnly`): the integer maximum and minimum (`minmax`, `llvm.smax` and
the three others), `llvm.vector.reduce.and` (`reduceAnd`), `llvm.vector.extract` (`extract`),
`llvm.stepvector` (`stepvector`), `llvm.ctlz` and `llvm.cttz` (`countZeros`, lane by lane),
`llvm.ctpop` (`ctpop`, lane by lane), `llvm.fabs` (`fabs`, lane by lane), the members of `Pure`
but `llvm.assume`, which has no value (`pure`, `Pure.val`), and `llvm.trap` (`trap`), whose outcome on every list of arguments is a fault: the abort on the empty
list, which its declaration takes. The block checker's node for a call of one of them
(`SNode.callAt`, MojoProof/Sym/Term.lean) evaluates `intrinsic` itself (`argsOnlyVal`), on the
values of its operands, one of which may be a constant whose value the layout alone gives
(`Value.closedLit`). The node's obligation is that it has a value, which for `trap` holds at no
valuation (`argsOnlyVal_trap`): a thread's walk through a block that calls it fails the
admission (`WalkWith`), and a block no thread's walk enters is not evaluated at all.

Proved, for every context, scope, fast-math flags and argument values:

* `intrinsic_argsOnly`: such an intrinsic reads neither the context, nor the scope's memory,
  registers, globals or oracle numbers, nor the fast-math flags: its result is a value, the one
  `argsOnlyVal` gives at any other context and scope, with the memory unchanged, or that
  value's fault;
* `intrinsic_chOnly`: the intrinsics of `Intrinsic.chOnly`, those of `argsOnly` and the choosers
  (`Intrinsic.chooses`: `llvm.maxnum`, `llvm.minnum`, the `approx` functions, `rsqrt.approx`,
  `rcp.approx`, the fp8 conversions and `nvvm.fabs`), with no fast-math flags, read the scope's
  oracle numbers alone: their result is the value `argsOnlyVal` gives at any other context and
  scope with the same oracle numbers, with the memory unchanged, or that value's fault;
  `argsOnlyVal_ch` and `ownUndef_chOnly` are its two consequences as below;
* `argsOnlyVal_eq` (the value at one context and scope is the value at every other one),
  `argsOnlyVal_trap` (`trap` has none) and `ownUndef_argsOnly` (the semantics'
  `nocreateundeforpoison` test is that the value is not defined);
* `exec_pure`: the instructions whose operands alone give their value (`Inst.pureOps`: `fneg`,
  `fcmp` and `shufflevector`) set the result to `Inst.pureVal`'s value on their operands' values,
  with no product, the memory unchanged, at every context, scope and frame (whose statement's
  metadata passes `Stmt.checkMd`); the block checker's node of one (`SNode.callAt`) evaluates
  `Inst.pureVal` on its operands' values (`SNode.eval_callAt_pure`, MojoProof/Sym/Block.lean);
* `evalV_closedLit`: a closed constant (`Value.closedLit`: an integer, float, `null`, `undef`,
  `poison` or `zeroinitializer` constant, a `splat` of one, or a vector of them) has the same
  value (`evalV`) in every two scopes with the same layout.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The intrinsics whose outcome `intrinsic` computes from the arguments' values alone (see the
module docstring): `minmax`, `reduceAnd`, `extract`, `stepvector`, `countZeros`, `ctpop`, `fabs`,
`pure` but `assume`, and `trap` (whose outcome is a fault). -/
def _root_.MojoProof.LLVM.Intrinsic.argsOnly : Intrinsic → Bool
  | .minmax .. | .reduceAnd _ | .extract .. | .stepvector _ | .countZeros .. | .ctpop _ | .fabs _
  | .trap => true
  | .pure p => p.valued
  | _ => false

/-- The value of intrinsic `i` on the arguments' values `vs`, by `intrinsic` with context `c`,
scope `s` and no fast-math flags; for an intrinsic of `Intrinsic.argsOnly`, the same at every
context and scope (`argsOnlyVal_eq`). A result with no value, or a wait, is a fault. -/
def argsOnlyVal (c : Ctx) (s : Scope) (i : Intrinsic) (vs : List Val) : Except Fault Val := do
  match ← intrinsic c s {} i vs with
  | some (some v, _) => pure v
  | _ => throw (.unsupported "intrinsic call without a value")

/-- **Purity of the intrinsics of `Intrinsic.argsOnly`**: for every such intrinsic, contexts `c`
and `c'`, scopes `s` and `s'`, fast-math flags and argument values, `intrinsic` at `c` and `s`
gives the value `argsOnlyVal` gives at `c'` and `s'`, with `s`'s memory unchanged, or its fault.
So it reads neither the context, nor the scope beyond the memory it returns, nor the flags. -/
theorem intrinsic_argsOnly {i : Intrinsic} (hi : i.argsOnly = true) (c c' : Ctx) (s s' : Scope)
    (fm : FastMath) (vs : List Val) :
    intrinsic c s fm i vs = (argsOnlyVal c' s' i vs).map fun v => some (some v, s.mem) := by
  cases i <;> simp only [Intrinsic.argsOnly, reduceCtorEq] at hi
  case minmax sg mx t =>
    rcases vs with _ | ⟨a, _ | ⟨b, _ | ⟨d, rest⟩⟩⟩
    · rfl
    · cases a <;> rfl
    · simp only [intrinsic, argsOnlyVal]
      cases lanes2 (fun _ => intMinMax sg mx) a b <;> rfl
    · cases a <;> rfl
  case reduceAnd t =>
    rcases vs with _ | ⟨a, _ | ⟨b, rest⟩⟩
    · rfl
    · cases a
      case vec xs =>
        simp only [intrinsic, argsOnlyVal]
        cases xs.mapM Val.bit?
        · split <;> (try split) <;> rfl
        · rfl
      all_goals rfl
    · cases a <;> rfl
  case extract r t =>
    rcases vs with _ | ⟨a, _ | ⟨b, _ | ⟨d, rest⟩⟩⟩
    · rfl
    · cases a <;> rfl
    · cases a <;> cases b
      case vec.bits xs w k =>
        simp only [intrinsic, argsOnlyVal]
        cases r
        case vec n e =>
          -- an index that is not a multiple of the result's length is refused on both sides
          by_cases hk : k.toNat % n = 0
          · simp only [hk, ↓reduceIte]
            rfl
          · simp only [hk, ↓reduceIte]
            rfl
        all_goals rfl
      all_goals rfl
    · cases a <;> cases b <;> rfl
  case stepvector t =>
    rcases vs with _ | ⟨a, rest⟩
    · simp only [intrinsic, argsOnlyVal]
      split <;> rfl
    · cases a <;> rfl
  case countZeros lead t =>
    rcases vs with _ | ⟨a, _ | ⟨b, _ | ⟨d, rest⟩⟩⟩
    · rfl
    · cases a <;> rfl
    · simp only [intrinsic, argsOnlyVal]
      cases lanes (fun _ => countZeros lead b) a <;> rfl
    · cases a <;> rfl
  case ctpop t =>
    rcases vs with _ | ⟨a, _ | ⟨b, rest⟩⟩
    · rfl
    · simp only [intrinsic, argsOnlyVal]
      cases lanes (fun _ => popCount) a <;> rfl
    · cases a <;> rfl
  case fabs t =>
    rcases vs with _ | ⟨a, _ | ⟨b, rest⟩⟩
    · rfl
    · simp only [intrinsic, argsOnlyVal]
      split
      · rename_i ft _
        cases lanes (fun _ => floatAbs ft none) a <;> rfl
      · rfl
    · cases a <;> rfl
  case pure p =>
    simp only [intrinsic, argsOnlyVal, bind, Except.bind, Pure.run_val hi]
    cases p.val vs <;> rfl
  case trap =>
    rcases vs with _ | ⟨a, _ | ⟨b, _ | ⟨d, rest⟩⟩⟩
    · rfl
    · cases a <;> rfl
    · cases a <;> cases b <;> rfl
    · cases a <;> cases b <;> rfl

/-- For every intrinsic of `Intrinsic.argsOnly`, contexts, scopes and argument values,
`argsOnlyVal` gives the same at both (`intrinsic_argsOnly`). -/
theorem argsOnlyVal_eq {i : Intrinsic} (hi : i.argsOnly = true) (c c' : Ctx) (s s' : Scope)
    (vs : List Val) : argsOnlyVal c s i vs = argsOnlyVal c' s' i vs := by
  conv => lhs; unfold argsOnlyVal
  rw [intrinsic_argsOnly hi c c' s s']
  cases argsOnlyVal c' s' i vs <;> rfl

/-- **`llvm.trap` has no value**: for every context, scope and argument values, `argsOnlyVal` of
`trap` is a fault (the abort on no arguments, `intrinsic`; unsupported on others). -/
theorem argsOnlyVal_trap (c : Ctx) (s : Scope) (vs : List Val) :
    ∃ e, argsOnlyVal c s .trap vs = .error e := by
  rcases vs with _ | ⟨a, rest⟩
  · exact ⟨_, rfl⟩
  · cases a <;> exact ⟨_, rfl⟩

/-- The intrinsics whose outcome `intrinsic` computes from the arguments' values and the scope's
oracle numbers (`Scope.ch`) alone, with no fast-math flags: those of `Intrinsic.argsOnly` and the
choosers (`Intrinsic.chooses`: `llvm.maxnum`, `llvm.minnum` and the other `fminmax`, the
`approx` instructions, `rsqrt.approx`, `rcp.approx`, the fp8 conversions and `nvvm.fabs`). -/
def _root_.MojoProof.LLVM.Intrinsic.chOnly (i : Intrinsic) : Bool := i.argsOnly || i.chooses

/-- **The intrinsics of `Intrinsic.chOnly`**: for every such intrinsic, contexts `c` and `c'`,
scopes `s` and `s'` with the same oracle numbers (`Scope.ch`) and argument values, `intrinsic` at
`c` and `s` with no fast-math flags gives the value `argsOnlyVal` gives at `c'` and `s'`, with
`s`'s memory unchanged, or its fault. So it reads neither the context, nor the scope's memory,
registers or globals. -/
theorem intrinsic_chOnly {i : Intrinsic} (hi : i.chOnly = true) (c c' : Ctx) {s s' : Scope}
    (hch : s.ch = s'.ch) (vs : List Val) :
    intrinsic c s {} i vs = (argsOnlyVal c' s' i vs).map fun v => some (some v, s.mem) := by
  have throw_eq : ∀ {α : Type} (e : Fault), (throw e : Except Fault α) = .error e := fun _ => rfl
  cases ha : i.argsOnly
  · simp only [Intrinsic.chOnly, ha, Bool.false_or] at hi
    cases i <;> simp only [Intrinsic.chooses, Bool.false_eq_true] at hi
    all_goals rcases vs with _ | ⟨a, _ | ⟨b, _ | ⟨d, rest⟩⟩⟩
    all_goals first
      | rfl
      | (simp only [intrinsic, argsOnlyVal, hch, bind, Except.bind, pure, Except.pure, Except.map,
          throw_eq]
         repeat' split
         all_goals first | rfl | simp_all)
  · exact intrinsic_argsOnly ha c c' s s' {} vs

/-- For every intrinsic of `Intrinsic.chOnly`, contexts and scopes with the same oracle numbers
and argument values, `argsOnlyVal` gives the same at both (`intrinsic_chOnly`). -/
theorem argsOnlyVal_ch {i : Intrinsic} (hi : i.chOnly = true) (c c' : Ctx) {s s' : Scope}
    (hch : s.ch = s'.ch) (vs : List Val) : argsOnlyVal c s i vs = argsOnlyVal c' s' i vs := by
  conv => lhs; unfold argsOnlyVal
  rw [intrinsic_chOnly hi c c' hch]
  cases argsOnlyVal c' s' i vs <;> rfl

/-- For every intrinsic of `Intrinsic.chOnly`, context, scope and argument values on which
`argsOnlyVal` gives `v`, the semantics' test of an own `undef` or `poison` result (`ownUndef`,
of a `nocreateundeforpoison` call) is that `v` is not defined. -/
theorem ownUndef_chOnly {i : Intrinsic} (hi : i.chOnly = true) {c : Ctx} {s : Scope}
    {vs : List Val} {v : Val} (h : argsOnlyVal c s i vs = .ok v) :
    ownUndef c s i vs = !v.defined := by
  simp only [ownUndef, intrinsic_chOnly hi c c rfl, h]
  rfl

/-- For every intrinsic of `Intrinsic.argsOnly`, context, scope and argument values on which
`argsOnlyVal` gives `v`, the semantics' test of an own `undef` or `poison` result (`ownUndef`,
of a `nocreateundeforpoison` call) is that `v` is not defined. -/
theorem ownUndef_argsOnly {i : Intrinsic} (hi : i.argsOnly = true) {c : Ctx} {s : Scope}
    {vs : List Val} {v : Val} (h : argsOnlyVal c s i vs = .ok v) :
    ownUndef c s i vs = !v.defined :=
  ownUndef_chOnly (by simp only [Intrinsic.chOnly, hi, Bool.true_or]) h

/-- A constant whose value its type and the layout alone give: an integer, float, `null`,
`undef`, `poison` or `zeroinitializer` constant. -/
def _root_.MojoProof.LLVM.Value.atom : Value → Bool
  | .int _ | .float _ | .null | .undef | .poison | .zero => true
  | _ => false

/-- A closed constant: an atom (`Value.atom`), a `splat` of one or a vector of them; it names no
register, global, address or cast, so its value depends on the layout alone
(`evalV_closedLit`). -/
def _root_.MojoProof.LLVM.Value.closedLit : Value → Bool
  | .splat (.mk _ e) => e.atom
  | .vec es => es.all fun | .mk _ e => e.atom
  | e => e.atom

/-- For every two scopes with the same layout, type and atom (`Value.atom`), `evalV` gives the
same. -/
theorem evalV_atom {s s' : Scope} (hl : s.layout = s'.layout) (t : Ty) {v : Value}
    (h : v.atom = true) : evalV s t v = evalV s' t v := by
  cases v <;> simp only [Value.atom, reduceCtorEq] at h <;> simp only [evalV, hl]

/-- For every two scopes with the same layout, `evalTVs` gives the same on typed atoms. -/
theorem evalTVs_atom {s s' : Scope} (hl : s.layout = s'.layout) :
    ∀ {es : List TValue}, (es.all fun | .mk _ e => e.atom) = true → evalTVs s es = evalTVs s' es
  | [], _ => by simp only [evalTVs]
  | .mk t e :: es, h => by
    simp only [List.all_cons, Bool.and_eq_true] at h
    simp only [evalTVs, evalTV, evalV_atom hl t h.1, evalTVs_atom hl h.2]

/-- **Closed constants**: for every two scopes with the same layout, type and closed constant
(`Value.closedLit`), `evalV` gives the same. -/
theorem evalV_closedLit {s s' : Scope} (hl : s.layout = s'.layout) (t : Ty) {v : Value}
    (h : v.closedLit = true) : evalV s t v = evalV s' t v := by
  cases v with
  | splat e =>
    obtain ⟨te, e⟩ := e
    simp only [Value.closedLit] at h
    cases t <;> simp only [evalV, evalTV, evalV_atom hl te h]
  | vec es =>
    simp only [Value.closedLit] at h
    simp only [evalV, evalTVs_atom hl h]
  | _ => exact evalV_atom hl t h

/-- The instructions whose value `exec` computes from their operands' values alone, with the
operands in the order it evaluates them: `fneg` (one), `fcmp` (two, at the written type) and
`shufflevector` (the two vectors and the mask); `none` for every other instruction. -/
def _root_.MojoProof.LLVM.Inst.pureOps : Inst → Option (List TValue)
  | .fneg _ a => some [a]
  | .fcmp _ _ t a b => some [⟨t, a⟩, ⟨t, b⟩]
  | .shufflevector a b m => some [a, b, m]
  | _ => none

/-- The value of instruction `i` of `Inst.pureOps` on its operands' values `ws`, as `exec`
computes it (`fnegV`, `fcmpV`, `shuffleV`); a fault for another instruction or another number of
values. -/
def _root_.MojoProof.LLVM.Inst.pureVal : Inst → List Val → Except Fault Val
  | .fneg fm (.mk t _), [x] => fnegV fm t x
  | .fcmp fm p t _ _, [x, y] => fcmpV fm p t x y
  | .shufflevector (.mk t _) _ _, [x, y, z] => shuffleV t x y z
  | _, _ => throw (.unsupported "no instruction whose operands alone give its value")

/-- **The instructions whose operands alone give their value** (`Inst.pureOps`): for every
context, scope, step count and frame, a statement whose metadata `checkMd` accepts with such an
instruction, whose operands evaluate (`evalTV`) to `ws`, on which `Inst.pureVal` gives `v`, sets
its register to `v` with no `fmul contract` operands and moves to the next statement, on the same
memory. -/
theorem exec_pure {c : Ctx} {s : Scope} {k : Nat} {f : Frame} {st : Stmt} {ops : List TValue}
    {ws : List Val} {v : Val} (hmd : st.checkMd = .ok ()) (ho : st.inst.pureOps = some ops)
    (hv : ops.mapM (evalTV s) = .ok ws) (hr : st.inst.pureVal ws = .ok v) :
    exec c s k f st = .ok (.next { f.set st.res (some v) none with pc := f.pc + 1 } s.mem) := by
  have cons : ∀ (a : TValue) (l : List TValue) (us : List Val),
      List.mapM (evalTV s) (a :: l) = Except.ok us →
      ∃ x xs, evalTV s a = .ok x ∧ List.mapM (evalTV s) l = .ok xs ∧ us = x :: xs := by
    intro a l us h
    rw [List.mapM_cons] at h
    obtain ⟨x, hx, h⟩ := Except.bind_eq_ok.1 h
    obtain ⟨xs, hxs, h⟩ := Except.bind_eq_ok.1 h
    exact ⟨x, xs, hx, hxs, (Except.ok.inj h).symm⟩
  have nil : ∀ us : List Val, List.mapM (evalTV s) [] = Except.ok us → us = [] :=
    fun _ h => (Except.ok.inj h).symm
  obtain ⟨res, i, md⟩ := st
  cases i <;> simp only [Inst.pureOps, reduceCtorEq, Option.some.injEq] at ho <;> subst ho
  · rename_i fm a
    obtain ⟨t, a⟩ := a
    obtain ⟨x, xs, hx, h1, hw⟩ := cons _ _ _ hv
    rw [nil _ h1] at hw
    subst hw
    simp only [Inst.pureVal] at hr
    simp only [evalTV] at hx
    simp only [exec, hmd, hx, hr, bind, Except.bind, pure, Except.pure]
  · rename_i fm p t a b
    obtain ⟨x, xs, hx, h1, hw⟩ := cons _ _ _ hv
    obtain ⟨y, ys, hy, h2, hw2⟩ := cons _ _ _ h1
    rw [nil _ h2] at hw2
    subst hw2 hw
    simp only [Inst.pureVal] at hr
    simp only [evalTV] at hx hy
    simp only [exec, hmd, hx, hy, hr, bind, Except.bind, pure, Except.pure]
  · rename_i a b m
    obtain ⟨t, a⟩ := a
    obtain ⟨x, xs, hx, h1, hw⟩ := cons _ _ _ hv
    obtain ⟨y, ys, hy, h2, hw2⟩ := cons _ _ _ h1
    obtain ⟨z, zs, hz, h3, hw3⟩ := cons _ _ _ h2
    rw [nil _ h3] at hw3
    subst hw3 hw2 hw
    simp only [Inst.pureVal] at hr
    simp only [evalTV] at hx
    simp only [exec, hmd, hx, hy, hz, hr, bind, Except.bind, pure, Except.pure]

end MojoProof.Sym
