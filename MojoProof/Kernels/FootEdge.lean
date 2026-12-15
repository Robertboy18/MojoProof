import MojoProof.Sym.PathTree

/-!
# Per-edge summaries

A block whose exit goes to a block with `phi`s (`Exit.phi`) leaves the `phi`s' values to
`enter`, which sets them, together, from the block's frame: its summary's register entries do
not hold them, so a path's readers (`Sym.Kernel.resolve`) find no entry for a `phi`'s register.
The summary of block `l` on its edge to block `d` holds them:

* `Sym.Summary.phiEntry` and `Sym.Summary.phiRegs`: the entries of `d`'s `phi`s for the operands
  they take from `l`, in the summary's terms (`SState.phiOp` at its nodes and register entries), the
  last `phi` first.
* `Sym.Summary.edge`: the summary with those entries before its own and the exit `Exit.cond` of
  the same condition and targets; a summary whose exit is no `Exit.phi` is its own edge.
* `Sym.Kernel.edges`: each block of a path read on its edge to the next block, when the edge's
  entries exist, the block's own summary otherwise; `Sym.Kernel.edges_dropLast` for a path that
  exits no block before its last by `Exit.phi`.
* `Sym.Summary.intoWith_edge`, the linking lemma: the valuation at the entry of the next block
  (`Valuation.intoWith false`) from the summary is the one from its edge's, when the exit goes to
  `d` and the entries evaluate (each is the operand of a `Cond.ok` the summary's obligations hold,
  `SState.phiConds`). `enter` evaluates every `phi`'s operand in the frame before it sets any
  (`Sym.Summary.phis_ok`), so the entries are read in the summary's terms, not each other's, and
  a later `phi` of a register comes first, as the later `Frame.set` wins.
* `Sym.Kernel.edgeOk` and `Sym.Kernel.edgesOk`: the test of a path's edges, each entry the operand
  of a `Cond.ok` among the block's conditions. On a path that passes it, the linking lemma for the
  whole path: `Sym.Kernel.walk_edges` (a walk along the path is one along its edges),
  `Sym.Kernel.lastWith_edges` (the same last block and entry valuations) and
  `Sym.Kernel.guard_edges` (the path's guard from its edges').
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The entry of a `phi` on the edge from block `l`**, for kernel `fn` and summary `S` of block
`l`: for a statement `st` with valid metadata (`Stmt.checkMd`) that is a `phi` of type `t` with
result register `r`, the pair of `r` and the entry `SState.phiOp` gives, at `S`'s nodes and
register entries, for the operand the `phi` takes from `l`; `none` when `st` is no such `phi`, has
no operand from `l` or the operand has no entry (`SState.phiOp`: a register, an integer constant,
`null`, a float constant with a node of `S`, or a constant its type alone gives with a node of
`S`, `SNode.constIs`). -/
def Summary.phiEntry (fn : Func) (S : Summary) (l : Nat) (st : Stmt) : Option (Nat × SVal) :=
  if st.checkMd.isOk then
    match st.res, st.inst with
    | some r, .phi t inc => match inc.find? (·.2 == l) with
      | some (v, _) =>
        ((⟨S.nodes, S.regs, [], [], false, false⟩ : SState).phiOp fn t v).map fun x => (r, x)
      | none => none
    | _, _ => none
  else none

/-- **The entries of a block's `phi`s on an edge**, for kernel `fn`, summary `S` of block `l` and
target `d`: `Summary.phiEntry` of each `phi` at the head of block `d` of `fn` (the statements
`enter` reads), the last first; `none` when `fn` has no block `d` or a `phi` has no entry. -/
def Summary.phiRegs (fn : Func) (S : Summary) (l d : Nat) : Option (List (Nat × SVal)) :=
  match fn.blocks.find? (·.label == d) with
  | some b => ((b.stmts.toList.takeWhile (·.inst matches .phi _ _)).mapM (S.phiEntry fn l)).map
      List.reverse
  | none => none

/-- **The summary of block `l` on its edge to block `d`**, for kernel `fn`: for an exit
`Exit.phi c d₁ d₂`, the summary with the entries of `d`'s `phi`s (`Summary.phiRegs`) before its
own register entries and the exit `Exit.cond c d₁ d₂` (`none` when the entries do not exist); a
summary with another exit is its own edge. -/
def Summary.edge (fn : Func) (l d : Nat) (S : Summary) : Option Summary :=
  match S.exit with
  | .phi c d₁ d₂ => (S.phiRegs fn l d).map fun E =>
      { S with regs := E ++ S.regs, exit := .cond c d₁ d₂ }
  | _ => some S

/-- **A block's summary on its edge to the rest of a path**, for kernel `fn`, label `l`, summary
`S` and the blocks after it: its summary on the edge to the next block's label (`Summary.edge`)
when that exists, `S` otherwise and at the path's last block. -/
def Kernel.edgeAt (fn : Func) (l : Nat) (S : Summary) :
    List (Nat × List Cond × Summary) → Summary
  | (d, _, _) :: _ => (S.edge fn l d).getD S
  | [] => S

/-- **A path read on its edges**, for kernel `fn`: each block's summary replaced by its summary
on the edge to the next block (`Kernel.edgeAt`); the last block is kept. -/
def Kernel.edges (fn : Func) :
    List (Nat × List Cond × Summary) → List (Nat × List Cond × Summary)
  | [] => []
  | (l, ds, S) :: rest => (l, ds, Kernel.edgeAt fn l S rest) :: Kernel.edges fn rest

/-- **A path whose blocks before the last exit without `phi`s is its own edges**, for every
kernel: each such block's summary is its own edge (`Summary.edge`), and the last block is kept. -/
theorem Kernel.edges_dropLast (fn : Func) : ∀ {p : List (Nat × List Cond × Summary)},
    (∀ b ∈ p.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) → Kernel.edges fn p = p
  | [], _ => rfl
  | [(_, _, _)], _ => rfl
  | (l, ds, S) :: (l', ds', S') :: rest, h => by
    have hS : S.edge fn l l' = some S := by
      unfold Summary.edge
      cases hx : S.exit with
      | phi x d₁ d₂ => exact absurd hx (h _ (List.Mem.head _) x d₁ d₂)
      | _ => rfl
    show (l, ds, (S.edge fn l l').getD S) :: Kernel.edges fn ((l', ds', S') :: rest) = _
    rw [hS, Option.getD_some,
      Kernel.edges_dropLast fn fun b hb => h b (List.mem_cons_of_mem _ hb)]

/-- **An operand's entry that evaluates gives the operand's value**, for every valuation `V`,
summary `S` and scope `s` whose registers are those after `S` (`regVal`): when `SState.op` gives
the entry `x` of operand `a` of type `t` at `S`'s nodes and register entries, and `x` evaluates
to `v` on `S`'s node values, `evalV` gives `v` (a register's entry by `regVal`, a constant's
value, a float constant's node by `vals_flit`). -/
theorem Summary.op_evalV {V : Valuation} {S : Summary} {s : Scope}
    (hs : s.regs = regVal V (vals V S.nodes) S.regs) {t : Ty} {a : Value} {x : SVal}
    (h : (⟨S.nodes, S.regs, [], [], false, false⟩ : SState).op t a = some x) {v : Val}
    (hv : x.eval V (vals V S.nodes) = .ok v) : evalV s t a = .ok v := by
  unfold SState.op at h
  split at h
  · rename_i r
    cases h
    simp only [evalV, hs, regVal]
    simp only [SState.get] at hv
    cases hl : S.regs.lookup r with
    | some y =>
      simp only [hl, Option.getD_some] at hv
      simp only [hv, Except.toOption, pure, Except.pure]
    | none =>
      simp only [hl, Option.getD_none, SVal.eval] at hv
      dsimp only
      split at hv
      · rename_i u hu
        simp only [pure, Except.pure, Except.ok.injEq] at hv
        subst hv
        simp only [hu, pure, Except.pure]
      · cases hv
  · cases h
    simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hv
    subst hv
    rfl
  · cases h
    simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hv
    subst hv
    rfl
  · obtain ⟨j, rfl, hj⟩ := SState.op_flit h
    simp only [SVal.eval, vals_flit V (ns := S.nodes) hj, Option.getD_some] at hv
    exact hv
  · cases h

/-- **`enter`'s `phi` values and the registers it sets, from the entries**, for every valuation
`V`, summary `S`, label `l`, register entries `base` and function `g` that, on each statement
with an entry (`Summary.phiEntry`) that evaluates to `y`, gives `y` and whose result register is
the entry's: on statements `phis` whose entries `E0` exist and evaluate, `g`'s `mapM` gives
values `ys`, and a fold that sets each statement's result to its value with no `fmul contract`
operands (`Frame.set`, as `enter`'s), from a frame whose registers and `fmul contract` operands
are `regVal` and `regProd` of entries `A ++ base`, gives those of `E0.reverse ++ (A ++ base)`:
the later statement's entry first. -/
theorem Summary.phis_ok {fn : Func} {V : Valuation} {S : Summary} {l : Nat}
    {base : List (Nat × SVal)} {g : Stmt → Except Fault Val}
    (hg : ∀ st e, S.phiEntry fn l st = some e → ∀ y, e.2.eval V (vals V S.nodes) = .ok y →
      g st = .ok y ∧ st.res = some e.1) :
    ∀ (phis : List Stmt) (E0 : List (Nat × SVal)), phis.mapM (S.phiEntry fn l) = some E0 →
      (∀ p ∈ E0, ∃ v, p.2.eval V (vals V S.nodes) = .ok v) → ∀ {r : Except Fault (List Val)},
      phis.mapM g = r → ∃ ys, r = .ok ys ∧
        ∀ (F : Frame → Stmt × Val → Frame),
          (∀ f st v, F f (st, v) = f.set st.res (some v) none) →
        ∀ (f : Frame) (A : List (Nat × SVal)), f.regs = regVal V (vals V S.nodes) (A ++ base) →
          f.prods = regProd V (A ++ base) →
          ((phis.zip ys).foldl F f).regs = regVal V (vals V S.nodes) (E0.reverse ++ (A ++ base)) ∧
          ((phis.zip ys).foldl F f).prods = regProd V (E0.reverse ++ (A ++ base))
  | [], E0, h, _, _, hm => by
    rw [List.mapM_nil] at h
    obtain rfl : [] = E0 := Option.some.inj h
    exact ⟨[], hm.symm, fun F _ f A hr hp => ⟨hr, hp⟩⟩
  | st :: phis, E0, h, hok, _, hm => by
    rw [List.mapM_cons] at h
    obtain ⟨e, he, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨E1, hE1, h⟩ := Option.bind_eq_some_iff.1 h
    obtain rfl : e :: E1 = E0 := Option.some.inj h
    obtain ⟨y, hy⟩ := hok e (List.Mem.head _)
    obtain ⟨hgy, hres⟩ := hg st e he y hy
    obtain ⟨ys, hys, hF⟩ := Summary.phis_ok hg phis E1 hE1
      (fun p hp => hok p (List.mem_cons_of_mem _ hp)) rfl
    refine ⟨y :: ys, by rw [← hm, List.mapM_cons, hgy, hys]; rfl, fun F hFs f A hr hp => ?_⟩
    obtain ⟨r0, x0⟩ := e
    have h1 : (F f (st, y)).regs = regVal V (vals V S.nodes) ((r0, x0) :: A ++ base) := by
      rw [hFs, hres]
      funext r
      by_cases hre : r = r0
      · subst hre
        simp only [Frame.set, regVal, List.cons_append, List.lookup, beq_self_eq_true, ↓reduceIte]
        simp only at hy
        simp only [hy, Except.toOption]
      · simp only [Frame.set, regVal, List.cons_append, List.lookup, hre, ↓reduceIte, hr]
        have : (r == r0) = false := by simpa using hre
        simp only [this]
    have h2 : (F f (st, y)).prods = regProd V ((r0, x0) :: A ++ base) := by
      rw [hFs, hres]
      funext r
      by_cases hre : r = r0
      · subst hre
        simp only [Frame.set, regProd, List.cons_append, List.lookup, beq_self_eq_true,
          ↓reduceIte]
      · simp only [Frame.set, regProd, List.cons_append, List.lookup, hre, ↓reduceIte, hp]
        have : (r == r0) = false := by simpa using hre
        simp only [this]
    obtain ⟨k1, k2⟩ := hF F hFs (F f (st, y)) ((r0, x0) :: A) h1 h2
    simp only [List.zip_cons_cons, List.foldl_cons, List.reverse_cons, List.append_assoc,
      List.cons_append] at k1 k2 ⊢
    exact ⟨k1, k2⟩

/-- **`enter` on an edge whose entries evaluate sets the entries' registers**, for every
valuation `V`, summary `S`, target `d`, scope `s` and frame `f` whose registers are `s`'s and,
with its `fmul contract` operands, those after `S` (`regVal`, `regProd`): when the entries `E`
of `d`'s `phi`s on the edge from `f`'s block exist (`Summary.phiRegs`) and each evaluates on
`S`'s node values, `enter` succeeds with a frame whose registers and `fmul contract` operands
are those of the entries `E ++ S.regs` (`Summary.phis_ok`). -/
theorem Summary.enter_edge {V : Valuation} {S : Summary} {d : Nat} {E : List (Nat × SVal)}
    {s : Scope} {f : Frame} (hs : s.regs = f.regs) (hl : s.layout = V.ctx.prog.layout)
    (hfn : f.fn = V.fn)
    (hr : f.regs = regVal V (vals V S.nodes) S.regs) (hp : f.prods = regProd V S.regs)
    (hE : S.phiRegs f.fn f.label d = some E)
    (hok : ∀ p ∈ E, ∃ v, p.2.eval V (vals V S.nodes) = .ok v) :
    ∃ f', enter s f d = .ok f' ∧ f'.regs = regVal V (vals V S.nodes) (E ++ S.regs) ∧
      f'.prods = regProd V (E ++ S.regs) := by
  unfold Summary.phiRegs at hE
  unfold enter
  cases hb : f.fn.blocks.find? (·.label == d) with
  | none => rw [hb] at hE; cases hE
  | some b =>
    rw [hb] at hE
    dsimp only at hE ⊢
    obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.1 hE
    generalize hm : (List.mapM _ _ : Except Fault (List Val)) = r
    have key := Summary.phis_ok (base := S.regs) ?_ _ E0 hE0
      (fun p hp => hok p (List.mem_reverse.2 hp)) hm
    · obtain ⟨ys, rfl, hF⟩ := key
      simp only [bind, Except.bind, pure, Except.pure]
      exact ⟨_, rfl, hF _ (fun _ _ _ => rfl) f [] hr hp⟩
    · intro st e he y hy
      unfold Summary.phiEntry at he
      split at he
      · rename_i hmd
        split at he
        · rename_i r t inc hres hinst
          split at he
          · rename_i v l' hf
            obtain ⟨x, hx, rfl⟩ := Option.map_eq_some_iff.1 he
            refine ⟨?_, hres⟩
            rcases SState.phiOp_cases hx with hx | ⟨j, nd, rfl, hj, hnd⟩
            · simp only [isOk_unit hmd, hinst, hf, Summary.op_evalV (hs.trans hr) hx hy, bind,
                Except.bind]
            · -- a constant its type alone gives: its node's value (`SNode.constIs_eval`)
              rw [hfn] at hnd
              have hy' : nd.eval V (vals V (S.nodes.take j)) = .ok y := by
                simpa only [SVal.eval, vals_getElem?, hj, Option.map_some, Option.getD_some]
                  using hy
              simp only [isOk_unit hmd, hinst, hf, (SNode.constIs_eval hnd hl).1 hy', bind,
                Except.bind]
          · cases he
        · cases he
      · cases he

/-- **The linking lemma: a block's exit into blocks with `phi`s enters what its edge's summary
says**, for every kernel `fn`, valuation `V` of it, labels `l` and `d`, and summaries `S` and
`S'` with `S'` the summary of `S` on its edge to `d` (`Summary.edge`): when `S`'s exit goes to `d`
(`Exit.dest`) and each entry of `d`'s `phi`s on the edge (`Summary.phiRegs`) evaluates on `S`'s
node values, the valuation at the entry of the next block from `S` (`Valuation.intoWith false`,
whose registers are those `enter` sets) is the one from `S'` (`Valuation.afterWith false`, whose
registers are those of `S'`'s entries): `Summary.enter_edge`. A summary whose exit is no
`Exit.phi` is its own edge. -/
theorem Summary.intoWith_edge {fn : Func} {V : Valuation} {l d : Nat} {S S' : Summary}
    (he : S.edge fn l d = some S') (hfn : V.fn = fn)
    (hd : S.exit.dest V (vals V S.nodes) = some d)
    (hok : ∀ E, S.phiRegs fn l d = some E → ∀ p ∈ E, ∃ v, p.2.eval V (vals V S.nodes) = .ok v) :
    V.intoWith false l S = V.intoWith false l S' := by
  unfold Summary.edge at he
  split at he
  · rename_i c d₁ d₂ hx
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.1 he
    subst hfn
    obtain ⟨f', hf', hr, hp⟩ := Summary.enter_edge
      (s := V.ctx.scope (V.afterWith false S).mem (V.frameAtWith false l S) (V.k + S.len))
      (f := V.frameAtWith false l S) rfl rfl rfl rfl rfl hE (hok E hE)
    have e1 : V.intoWith false l S =
        { V.afterWith false S with regs := f'.regs, prods := f'.prods } := by
      unfold Valuation.intoWith
      rw [hd]
      simp only [hx, hf']
    rw [e1, hr, hp]
    rfl
  · cases he
    rfl

/-- **The test of a block's edge**, for kernel `fn`, label `l`, conditions `ds`, summary `S` and
the blocks after it: when `S`'s exit is an `Exit.phi` and a block follows, the entries of the
next block's `phi`s on the edge (`Summary.phiRegs`) exist and each is the operand of a `Cond.ok`
among `ds` (the summarizer puts `SState.phiConds`' among a block's obligations, which the path's
conditions hold); `true` for another exit and at the last block. -/
def Kernel.edgeOk (fn : Func) (l : Nat) (ds : List Cond) (S : Summary) :
    List (Nat × List Cond × Summary) → Bool
  | (d, _, _) :: _ => !(S.exit matches .phi ..) ||
      (S.phiRegs fn l d).any fun E => E.all fun p => decide (Cond.ok p.2 ∈ ds)
  | [] => true

/-- **The test of a path's edges**, for kernel `fn`: `Kernel.edgeOk` at each block and the
blocks after it. -/
def Kernel.edgesOk (fn : Func) : List (Nat × List Cond × Summary) → Bool
  | [] => true
  | (l, ds, S) :: rest => Kernel.edgeOk fn l ds S rest && Kernel.edgesOk fn rest

/-- `Kernel.edgesOk` of a path with a first block, unfolded once. -/
theorem Kernel.edgesOk_cons (fn : Func) (l : Nat) (ds : List Cond) (S : Summary)
    (rest : List (Nat × List Cond × Summary)) :
    Kernel.edgesOk fn ((l, ds, S) :: rest) = (Kernel.edgeOk fn l ds S rest && Kernel.edgesOk fn rest) :=
  rfl

/-- **A path whose blocks before the last exit without `phi`s passes the edges' test**, for
every kernel: `Kernel.edgeOk` is `true` at a block with another exit and at the last block. -/
theorem Kernel.edgesOk_dropLast (fn : Func) : ∀ {p : List (Nat × List Cond × Summary)},
    (∀ b ∈ p.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) → Kernel.edgesOk fn p = true
  | [], _ => rfl
  | [(_, _, _)], _ => rfl
  | (l, ds, S) :: (l', ds', S') :: rest, h => by
    rw [Kernel.edgesOk_cons,
      Kernel.edgesOk_dropLast fn fun b hb => h b (List.mem_cons_of_mem _ hb), Bool.and_true]
    simp only [Kernel.edgeOk]
    cases hx : S.exit with
    | phi x d₁ d₂ => exact absurd hx (h _ (List.Mem.head _) x d₁ d₂)
    | _ => rfl

/-- **A summary on an edge keeps the summary's nodes, effects, length and exit's target**, for
every kernel, labels and summaries `S` and `S'` with `S'` the summary of `S` on an edge
(`Summary.edge`): only the register entries and the exit may change, and an `Exit.phi` and the
`Exit.cond` of the same condition and targets have the same `Exit.dest`. -/
theorem Summary.edge_fields {fn : Func} {l d : Nat} {S S' : Summary}
    (h : S.edge fn l d = some S') :
    S'.nodes = S.nodes ∧ S'.effs = S.effs ∧ S'.len = S.len ∧
      ∀ V vs, S'.exit.dest V vs = S.exit.dest V vs := by
  unfold Summary.edge at h
  split at h
  · rename_i c d₁ d₂ hx
    obtain ⟨E, -, rfl⟩ := Option.map_eq_some_iff.1 h
    exact ⟨rfl, rfl, rfl, fun V vs => by rw [hx]; rfl⟩
  · cases h
    exact ⟨rfl, rfl, rfl, fun _ _ => rfl⟩

/-- **A block's summary on its edge to the rest of a path keeps its nodes, effects, length and
exit's target**, for every kernel, label, summary and blocks after it (`Kernel.edgeAt`,
`Summary.edge_fields`). -/
theorem Kernel.edgeAt_fields (fn : Func) (l : Nat) (S : Summary) :
    ∀ rest : List (Nat × List Cond × Summary), (Kernel.edgeAt fn l S rest).nodes = S.nodes ∧
      (Kernel.edgeAt fn l S rest).effs = S.effs ∧ (Kernel.edgeAt fn l S rest).len = S.len ∧
      ∀ V vs, (Kernel.edgeAt fn l S rest).exit.dest V vs = S.exit.dest V vs
  | [] => ⟨rfl, rfl, rfl, fun _ _ => rfl⟩
  | (d, _, _) :: _ => by
    show ((S.edge fn l d).getD S).nodes = S.nodes ∧ ((S.edge fn l d).getD S).effs = S.effs ∧
      ((S.edge fn l d).getD S).len = S.len ∧
      ∀ V vs, ((S.edge fn l d).getD S).exit.dest V vs = S.exit.dest V vs
    cases h : S.edge fn l d with
    | none => exact ⟨rfl, rfl, rfl, fun _ _ => rfl⟩
    | some S' => exact Summary.edge_fields h

/-- **The linking lemma at a block of a path**: for every kernel `fn`, valuation `V` of it, block
`(l, ds, S)` and next block `(d, ds', S')` whose edge passes its test (`Kernel.edgeOk`), when
`ds` hold at `V` and `S`'s exit goes to `d`, the valuation at the next block's entry from the
block's summary on the edge (`Kernel.edgeAt`) is the one from `S`: `Summary.intoWith_edge`, each
entry the operand of a `Cond.ok` of `ds`. -/
theorem Kernel.intoWith_edgeAt {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {d : Nat} {ds' : List Cond} {S' : Summary}
    {rest : List (Nat × List Cond × Summary)}
    (he : Kernel.edgeOk fn l ds S ((d, ds', S') :: rest) = true) (hfn : V.fn = fn)
    (hds : ∀ c ∈ ds, c.Holds V (vals V S.nodes))
    (hd : S.exit.dest V (vals V S.nodes) = some d) :
    V.intoWith false l (Kernel.edgeAt fn l S ((d, ds', S') :: rest)) = V.intoWith false l S := by
  show V.intoWith false l ((S.edge fn l d).getD S) = _
  cases hx : S.exit with
  | phi c d₁ d₂ =>
    simp only [Kernel.edgeOk, hx, Bool.not_true, Bool.false_or] at he
    cases hE : S.phiRegs fn l d with
    | none => simp [hE] at he
    | some E =>
      simp only [hE, Option.any_some, List.all_eq_true, decide_eq_true_eq] at he
      have hS : S.edge fn l d = some { S with regs := E ++ S.regs, exit := .cond c d₁ d₂ } := by
        simp only [Summary.edge, hx, hE, Option.map_some]
      rw [hS, Option.getD_some]
      refine (Summary.intoWith_edge hS hfn hd fun E' hE' p hp => ?_).symm
      rw [hE] at hE'
      cases hE'
      exact hds _ (he p hp)
  | _ => simp only [Summary.edge, hx, Option.getD_some]

/-- **The linking lemma for a whole path: a walk along a path is a walk along its edges**, for
every kernel `fn`, valuation `V` of it and path `p` whose edges pass their test
(`Kernel.edgesOk`): if `V` walks `p` (`WalkWith false`), it walks `Kernel.edges fn p`, at each
block the same entry valuation (`Kernel.intoWith_edgeAt`), conditions and node values
(`Kernel.edgeAt_fields`), and exits to the same block (`Kernel.edgeAt_fields`). -/
theorem Kernel.walk_edges {fn : Func} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)}, V.fn = fn →
      Kernel.edgesOk fn p = true → WalkWith false V p → WalkWith false V (Kernel.edges fn p)
  | _, [], _, _, _ => trivial
  | _, [(_, _, _)], _, _, h => h
  | V, (l, ds, S) :: (l', ds', S') :: q, hfn, he, ⟨hds, hd, hw⟩ => by
    rw [Kernel.edgesOk_cons, Bool.and_eq_true] at he
    refine ⟨?_, ?_, ?_⟩
    · rw [(Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).1]
      exact hds
    · rw [(Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).2.2.2,
        (Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).1]
      exact hd
    · rw [Kernel.intoWith_edgeAt he.1 hfn hds hd]
      exact Kernel.walk_edges (by rw [(Valuation.intoWith_k false V l S).2.1, hfn]) he.2 hw

/-- **A path's guard from its edges' guard**, for every kernel `fn`, valuation `V` of it and path
`p` whose edges pass their test (`Kernel.edgesOk`): if `Kernel.edges fn p` meets `PathGuard false`
from `V`, `p` does: at each block the same conditions and node values, an exit to the same
destination (`Exit.dest`, `Kernel.edgeAt_fields`) and, where the conditions hold and the exit goes
to the next block, the same next entry valuation (`Kernel.intoWith_edgeAt`). -/
theorem Kernel.guard_edges {fn : Func} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)}, V.fn = fn →
      Kernel.edgesOk fn p = true → PathGuard false V (Kernel.edges fn p) → PathGuard false V p
  | _, [], _, _, _ => trivial
  | _, [(_, _, _)], _, _, h => h
  | V, (l, ds, S) :: (l', ds', S') :: q, hfn, he, ⟨hds, hg⟩ => by
    rw [Kernel.edgesOk_cons, Bool.and_eq_true] at he
    rw [(Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).1] at hds
    refine ⟨hds, fun hd => ?_⟩
    have hg' := hg (by
      rw [(Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).2.2.2,
        (Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).1]
      exact hd)
    rw [Kernel.intoWith_edgeAt he.1 hfn hds hd] at hg'
    exact Kernel.guard_edges (by rw [(Valuation.intoWith_k false V l S).2.1, hfn]) he.2 hg'

/-- **A walk's last block, and each block before it, on the path's edges**, for every kernel
`fn`, valuation `V` of it and path `(l, ds, S) :: q` whose edges pass their test
(`Kernel.edgesOk`) and that `V` walks (`WalkWith false`): along its edges (`Kernel.edges`) the
last block is the same, with the same entry valuation (`Valuation.lastWith false`), and for each
prefix `qs` of `q` some prefix of the edges' rest ends at a block with the same entry valuation,
nodes and effects (`Kernel.intoWith_edgeAt`, `Kernel.edgeAt_fields`). -/
theorem Kernel.lastWith_edges {fn : Func} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {q : List (Nat × List Cond × Summary)}, V.fn = fn →
      Kernel.edgesOk fn ((l, ds, S) :: q) = true → WalkWith false V ((l, ds, S) :: q) →
      V.lastWith false l (Kernel.edgeAt fn l S q) (Kernel.edges fn q) = V.lastWith false l S q ∧
      ∀ qs, qs <+: q → ∃ qs', qs' <+: Kernel.edges fn q ∧
        (V.lastWith false l (Kernel.edgeAt fn l S q) qs').1 = (V.lastWith false l S qs).1 ∧
        (V.lastWith false l (Kernel.edgeAt fn l S q) qs').2.2.nodes =
          (V.lastWith false l S qs).2.2.nodes ∧
        (V.lastWith false l (Kernel.edgeAt fn l S q) qs').2.2.effs =
          (V.lastWith false l S qs).2.2.effs
  | _, _, _, _, [], _, _, _ => ⟨rfl, fun qs hqs => by
      obtain rfl := List.prefix_nil.1 hqs
      exact ⟨[], List.nil_prefix, rfl, rfl, rfl⟩⟩
  | V, l, ds, S, (l', ds', S') :: q, hfn, he, ⟨hds, hd, hw⟩ => by
    rw [Kernel.edgesOk_cons, Bool.and_eq_true] at he
    have hi := Kernel.intoWith_edgeAt he.1 hfn hds hd
    obtain ⟨h1, h2⟩ := Kernel.lastWith_edges
      (by rw [(Valuation.intoWith_k false V l S).2.1, hfn]) he.2 hw
    refine ⟨?_, fun qs hqs => ?_⟩
    · simp only [Kernel.edges, Valuation.lastWith, hi]
      exact h1
    · rcases List.prefix_cons_iff.1 hqs with rfl | ⟨qs₀, rfl, hqs₀⟩
      · exact ⟨[], List.nil_prefix, rfl, (Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).1,
          (Kernel.edgeAt_fields fn l S ((l', ds', S') :: q)).2.1⟩
      · obtain ⟨qs', hqs', e1, e2, e3⟩ := h2 qs₀ hqs₀
        refine ⟨(l', ds', Kernel.edgeAt fn l' S' q) :: qs', List.cons_prefix_cons.2 ⟨rfl, hqs'⟩, ?_⟩
        simp only [Valuation.lastWith, hi]
        exact ⟨e1, e2, e3⟩

/-- **A path read on its edges has the same last block**, for every kernel (`Kernel.edges` keeps
the last block). -/
theorem Kernel.edges_getLast? (fn : Func) : ∀ p : List (Nat × List Cond × Summary),
    (Kernel.edges fn p).getLast? = p.getLast?
  | [] => rfl
  | [(_, _, _)] => rfl
  | (l, ds, S) :: (l', ds', S') :: rest => by
    show ((l, ds, Kernel.edgeAt fn l S ((l', ds', S') :: rest)) ::
      (l', ds', Kernel.edgeAt fn l' S' rest) :: Kernel.edges fn rest).getLast? = _
    rw [List.getLast?_cons_cons, List.getLast?_cons_cons]
    exact Kernel.edges_getLast? fn ((l', ds', S') :: rest)

/-- **A path read on its edges has the same effects**, for every kernel and test `h` of a
block's effects: `h` holds of every block of `Kernel.edges fn p` iff of every block of `p`
(`Kernel.edgeAt_fields`). -/
theorem Kernel.edges_all_effs (fn : Func) (h : List SEff → Bool) :
    ∀ p : List (Nat × List Cond × Summary),
      ((Kernel.edges fn p).all fun x => h x.2.2.effs) = p.all fun x => h x.2.2.effs
  | [] => rfl
  | (l, ds, S) :: rest => by
    show (h (Kernel.edgeAt fn l S rest).effs && (Kernel.edges fn rest).all _) =
      (h S.effs && rest.all _)
    rw [(Kernel.edgeAt_fields fn l S rest).2.1, Kernel.edges_all_effs fn h rest]

end MojoProof.Sym
