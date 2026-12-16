import MojoProof.Sem.Thread

/-!
# Intrinsics whose outcome their arguments alone give

The intrinsics that `intrinsic` (MojoProof/Sem/Thread.lean) evaluates from their arguments'
values alone (`Intrinsic.argsOnly`): the integer maximum and minimum (`minmax`, `llvm.smax` and
the three others), `llvm.vector.reduce.and` (`reduceAnd`), `llvm.vector.extract` (`extract`),
`llvm.stepvector` (`stepvector`), `llvm.ctlz` and `llvm.cttz` (`countZeros`, lane by lane),
`llvm.ctpop` (`ctpop`, lane by lane), `llvm.fabs` (`fabs`, lane by lane), and
`llvm.trap` (`trap`), whose outcome on every list of arguments is a fault: the abort on the empty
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
* `argsOnlyVal_eq` (the value at one context and scope is the value at every other one),
  `argsOnlyVal_trap` (`trap` has none) and `ownUndef_argsOnly` (the semantics'
  `nocreateundeforpoison` test is that the value is not defined);
* `evalV_closedLit`: a closed constant (`Value.closedLit`: an integer, float, `null`, `undef`,
  `poison` or `zeroinitializer` constant, a `splat` of one, or a vector of them) has the same
  value (`evalV`) in every two scopes with the same layout.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The intrinsics whose outcome `intrinsic` computes from the arguments' values alone (see the
module docstring): `minmax`, `reduceAnd`, `extract`, `stepvector`, `countZeros`, `ctpop`, `fabs`
and `trap` (whose outcome is a fault). -/
def _root_.MojoProof.LLVM.Intrinsic.argsOnly : Intrinsic → Bool
  | .minmax .. | .reduceAnd _ | .extract .. | .stepvector _ | .countZeros .. | .ctpop _ | .fabs _
  | .trap => true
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

/-- For every intrinsic of `Intrinsic.argsOnly`, context, scope and argument values on which
`argsOnlyVal` gives `v`, the semantics' test of an own `undef` or `poison` result (`ownUndef`,
of a `nocreateundeforpoison` call) is that `v` is not defined. -/
theorem ownUndef_argsOnly {i : Intrinsic} (hi : i.argsOnly = true) {c : Ctx} {s : Scope}
    {vs : List Val} {v : Val} (h : argsOnlyVal c s i vs = .ok v) :
    ownUndef c s i vs = !v.defined := by
  simp only [ownUndef, intrinsic_argsOnly hi c c s s, h]
  rfl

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

end MojoProof.Sym
