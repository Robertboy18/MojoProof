import MojoProof.Kernels.FootLaunch

/-!
# A footprint's index operands evaluated along a path

The first evaluation lemmas of the operands `Kernel.footOf` reads (MojoProof/Kernels/Foot.lean):
a node table's operands, the held integer loads, the literal stride and the global index, each
along a path whose blocks exit without `phi`s, at the entry valuation of the path's last block
(`Valuation.lastWith false`), on every valuation (not only along a run). The rest, from
`Sym.SNode.eval_icmp_ok` and `Sym.Kernel.keyOf_lastWith` on, are in
MojoProof/Kernels/FootEval.lean, which imports this module.

* `Sym.SVal.eval_take_ok`, `Sym.SVal.eval_bind_ok`, `Sym.SVal.node_lt_of_take`,
  `Sym.SNode.eval_bin_ok` and `Sym.SNode.eval_cast_ok`: an operand with a value on the first
  nodes of a table keeps it on the whole table, and a binary or cast node with a value has
  operands with values.
* `Sym.SEff.apply_congr`, `Sym.SEff.run_congr` and `Sym.SNode.eval_congr`: an effect's
  application, a run of effects and a node's evaluation, of every kind, read only their operands
  (`SEff.opnds`, `SNode.opnds`): on two tables of node values where those operands have one
  value, they have one result. `Sym.Kernel.ordered_lt` and `Sym.Kernel.vals_ordered`: in a block
  that `Kernel.ordered` accepts, each node operand of a node is before it, and a node's entry in
  the table's values is its value on the whole table, for every node kind.
* `Sym.Kernel.nodeOf_atSelf`, `Sym.Kernel.nodeOf_at` and `Sym.Kernel.nodeOf_lastWith`: an
  operand with a value has the value of the node `Kernel.nodeOf` gives, on the values of the
  nodes before it in its block.
* `Sym.Kernel.IntLoadsBelow`, `Sym.Kernel.IntLoads` (and their `prefix` lemmas),
  `Sym.Kernel.intLoadFree`, `Sym.Kernel.IntLoads.of_free`, `Sym.Kernel.loadW_below` and
  `Sym.Kernel.loadW_eval`: whether a path's held integer loads are words, a path with no integer
  load meets it, and a held integer load with a value then has a word of its width.
* `Sym.Kernel.strideLit_eval`, `Sym.Kernel.strideShl_eval`, `Sym.Kernel.strideTwo_eq` and
  `Sym.Kernel.maskCap_eq` (and `Sym.Kernel.maskLit_eq`, its case with no bound): a kernel's
  literal stride operand is its stride's word, as a shift operand its logarithm, and a mask that
  `Kernel.maskCap` accepts keeps `tid.x` below the stride or the bound.
* `Sym.Kernel.isSreg_lastWith`, `Sym.Kernel.isGidx_eval`, `Sym.Kernel.isStride32_eval`,
  `Sym.Kernel.isTid32_eval`, `Sym.Kernel.isGidx32_eval`, `Sym.Kernel.isGidxAny_eval` and
  `Sym.Kernel.indexKey_eval`: a special register's operand with a value is the launch's word; an
  operand that `isGidx` reads as the global index, when it has a value at the entry valuation of
  the path's last block, has the thread's cell (`Kernel.cellOf`, its number in a kernel without a
  literal stride) as its i64 word, at every launch of a footprint's launch test and every
  valuation of the thread; the 32-bit forms (`ctaid.x` times the stride, `tid.x`, their sum) have
  their i32 words; and so has an index that `Kernel.indexKey` reads, the sign extension of a
  truncation to `t` bits of the global index, for a cell below `2 ^ (t - 1)`.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **An operand with a value on the nodes before keeps it on the whole table**, for every
valuation `V`, table `ns`, number `j` and operand `a`: if `a` has value `w` on the values of the
first `j` nodes of `ns`, it has `w` on the values of all of them (a node operand `i` with a value
there is below `j`, and its entry is the same, `SVal.eval_node_take`'s converse). -/
theorem SVal.eval_take_ok {V : Valuation} {ns : List SNode} {j : Nat} {a : SVal} {w : Val}
    (h : a.eval V (vals V (ns.take j)) = .ok w) : a.eval V (vals V ns) = .ok w := by
  cases a with
  | node i =>
    simp only [SVal.eval] at h ⊢
    rw [vals_getElem?] at h ⊢
    by_cases hij : i < j
    · rw [List.getElem?_take_of_lt hij, List.take_take, Nat.min_eq_left (Nat.le_of_lt hij)] at h
      exact h
    · rw [List.getElem?_eq_none (by rw [List.length_take]; omega)] at h
      cases h
  | _ => exact h

/-- **An operand a computation with a value binds has a value**, for every valuation `V`, table
`ns`, number `j`, operand `a`, continuation `f` and result `r`: if `a`'s value on the values of
the first `j` nodes of `ns`, bound to `f` (`Except`'s bind), is `r`, then `a` has a value `x` on
the values of the whole table (`SVal.eval_take_ok`) and `f x` is `r`. Each node kind's lemma
(`SNode.eval_bin_ok` and `SNode.eval_cast_ok` below, `SNode.eval_icmp_ok` and
`SNode.eval_select_ok` in MojoProof/Kernels/FootEval.lean) is it at each operand in turn. -/
theorem SVal.eval_bind_ok {α : Type} {V : Valuation} {ns : List SNode} {j : Nat} {a : SVal}
    {f : Val → Except Fault α} {r : α} (h : (a.eval V (vals V (ns.take j)) >>= f) = .ok r) :
    ∃ x, a.eval V (vals V ns) = .ok x ∧ f x = .ok r := by
  cases ha : a.eval V (vals V (ns.take j)) with
  | error e => rw [ha] at h; cases h
  | ok x => rw [ha] at h; exact ⟨x, SVal.eval_take_ok ha, h⟩

/-- **A node with a value on the nodes before a position is before it**, for every valuation
`V`, table `ns` and numbers `j`, `i`: if the operand `.node i` has a value on the values of the
first `j` nodes of `ns`, then `i < j` (those values have no entry `i` from `j` on). -/
theorem SVal.node_lt_of_take {V : Valuation} {ns : List SNode} {j i : Nat} {w : Val}
    (h : (SVal.node i).eval V (vals V (ns.take j)) = .ok w) : i < j := by
  simp only [SVal.eval] at h
  rw [vals_getElem?] at h
  refine Nat.lt_of_not_le fun hij => ?_
  rw [List.getElem?_eq_none (by rw [List.length_take]; omega)] at h
  cases h

/-- **An effect's application reads only its operands**, for every valuation `V`, node values
`vs` and `vs'`, memory `m` and effect `e`: if each operand of `e` (`SEff.opnds`) has one value
on `vs` and `vs'`, `e` applies alike on both. -/
theorem SEff.apply_congr {V : Valuation} {vs vs' : List (Except Fault Val)} {m : Mem} {e : SEff}
    (h : ∀ x ∈ e.opnds, x.eval V vs = x.eval V vs') : e.apply V vs m = e.apply V vs' m := by
  cases e with
  | load lbl pc p => simp only [SEff.apply, h p (by simp [SEff.opnds])]
  | store lbl pc v p =>
    simp only [SEff.apply, h v (by simp [SEff.opnds]), h p (by simp [SEff.opnds])]
  | alloca lbl pc n cnt =>
    cases cnt with
    | none => rfl
    | some x => simp only [SEff.apply, SEff.count, h x (by simp [SEff.opnds])]
  | live lbl pc p start => simp only [SEff.apply, h p (by simp [SEff.opnds])]

/-- **A run of effects reads only their operands**, for every valuation `V`, node values `vs`
and `vs'` and effects `es`: if each operand of each effect (`SEff.opnds`) has one value on `vs`
and `vs'`, the effects run alike on both (`SEff.apply_congr`, effect by effect). -/
theorem SEff.run_congr {V : Valuation} {vs vs' : List (Except Fault Val)} {es : List SEff}
    (h : ∀ x ∈ es.flatMap SEff.opnds, x.eval V vs = x.eval V vs') :
    SEff.run V vs es = SEff.run V vs' es := by
  suffices ∀ (es : List SEff) (m : Mem),
      (∀ x ∈ es.flatMap SEff.opnds, x.eval V vs = x.eval V vs') →
      es.foldlM (SEff.apply V vs) m = es.foldlM (SEff.apply V vs') m from this es V.mem h
  intro es
  induction es with
  | nil => intro _ _; rfl
  | cons e es ih =>
    intro m h
    have h1 : ∀ x ∈ e.opnds, x.eval V vs = x.eval V vs' := fun x hx =>
      h x (by rw [List.flatMap_cons]; exact List.mem_append_left _ hx)
    have h2 : ∀ m', es.foldlM (SEff.apply V vs) m' = es.foldlM (SEff.apply V vs') m' :=
      fun m' => ih m' fun x hx => h x (by rw [List.flatMap_cons]; exact List.mem_append_right _ hx)
    simp only [List.foldlM_cons, SEff.apply_congr (m := m) h1, h2]

/-- **A node's evaluation reads only its operands**, for every valuation `V`, node values `vs`
and `vs'` and node `nd`, of every kind: if each operand of `nd` (`SNode.opnds`: a `select`'s
three, an `fbinP`'s `fmul contract` operand terms, the effects' operands of a node after a
`store` or an `alloca`, a `callAt`'s operand arguments) has one value on `vs` and `vs'`, `nd`
has one value on both. So `SNode.opnds` lists every operand `SNode.eval` reads. -/
theorem SNode.eval_congr {V : Valuation} {vs vs' : List (Except Fault Val)} {nd : SNode}
    (h : ∀ x ∈ nd.opnds, x.eval V vs = x.eval V vs') : nd.eval V vs = nd.eval V vs' := by
  have hr : ∀ {ys : List SVal} {es : List SEff}, (∀ x ∈ ys ++ es.flatMap SEff.opnds,
      x.eval V vs = x.eval V vs') → SEff.run V vs es = SEff.run V vs' es :=
    fun hy => SEff.run_congr fun x hx => hy x (List.mem_append_right _ hx)
  cases nd with
  | bin _ _ _ a b | icmp _ _ a b | gep _ _ a b | fbin _ _ _ _ a b | minmax _ _ a b
  | insert _ a b | eltAt _ _ a b =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]),
      h b (by simp [SNode.opnds])]
  | cast _ _ a | extract _ a | load _ _ a | castAt _ _ _ a | arg a =>
    simp only [SNode.eval, h a (by simp [SNode.opnds])]
  | select _ c a b =>
    simp only [SNode.eval, h c (by simp [SNode.opnds]), h a (by simp [SNode.opnds]),
      h b (by simp [SNode.opnds])]
  | selectR _ c a b =>
    simp only [SNode.eval, SNode.evalMore, h c (by simp [SNode.opnds]),
      h a (by simp [SNode.opnds]), h b (by simp [SNode.opnds])]
  | insEltAt _ _ a e i =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]),
      h e (by simp [SNode.opnds]), h i (by simp [SNode.opnds])]
  | fbinP _ _ _ _ a b pa pb =>
    have hp : ∀ (x : SVal) (o : Option (SVal × SVal)),
        (∀ y ∈ o.toList.flatMap (fun q => [q.1, q.2]), y.eval V vs = y.eval V vs') →
        x.prodsWith V vs o = x.prodsWith V vs' o := by
      intro x o ho
      cases o with
      | none => rfl
      | some q =>
        obtain ⟨q₁, q₂⟩ := q
        simp only [SVal.prodsWith, prodVal, ho q₁ (by simp), ho q₂ (by simp)]
    simp only [SNode.eval, h a (by simp [SNode.opnds]), h b (by simp [SNode.opnds]),
      hp a pa fun y hy => h y (List.mem_append_left _ (List.mem_append_right _ hy)),
      hp b pb fun y hy => h y (List.mem_append_right _ hy)]
  | call _ _ | flit _ _ | globalAt _ _ _ | constAt _ _ _ | fresh _ => rfl
  | loadAfter _ _ p es =>
    simp only [SNode.eval, h p (by simp [SNode.opnds]), hr (ys := [p]) (es := es) h]
  | gepN _ _ a is =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]),
      mapM_congr fun x hx => h x (List.mem_cons_of_mem _ hx)]
  | icmpAfter _ _ a b es | gepAfter _ _ a b es =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]),
      h b (by simp [SNode.opnds]), hr (ys := [a, b]) (es := es) h]
  | castAfter _ _ _ a es =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]), hr (ys := [a]) (es := es) h]
  | gepNAfter _ _ a is es =>
    simp only [SNode.eval, SNode.evalMore, h a (by simp [SNode.opnds]),
      mapM_congr fun x hx => h x (List.mem_append_left _ (List.mem_cons_of_mem _ hx)),
      hr (ys := a :: is) (es := es) h]
  | callAt _ _ _ xs =>
    have hz : ∀ args : List (TValue × List Attr),
        (xs.zip args).mapM (SVal.argEval V vs) = (xs.zip args).mapM (SVal.argEval V vs') :=
      fun _ => mapM_congr fun q hq => by
        obtain ⟨o, t⟩ := q
        cases o with
        | none => rfl
        | some x => exact h x (List.mem_filterMap.mpr ⟨some x, (List.of_mem_zip hq).1, rfl⟩)
    simp only [SNode.eval, SNode.evalMore, hz]

/-- **In a block whose nodes read only nodes before them, the operands a node reads are before
it**: for every summary `S` that `Kernel.ordered` accepts, node `nd` at `j` of its table and
node operand `.node k` of `nd` (`SNode.opnds`), `k < j`. -/
theorem Kernel.ordered_lt {S : Summary} (h : Kernel.ordered S = true) {j : Nat} {nd : SNode}
    (hj : S.nodes[j]? = some nd) {k : Nat} (hk : SVal.node k ∈ nd.opnds) : k < j := by
  unfold Kernel.ordered at h
  have h1 := List.all_eq_true.mp h j (List.mem_range.mpr (List.getElem?_eq_some_iff.mp hj).1)
  rw [hj] at h1
  simpa using List.all_eq_true.mp h1 _ hk

/-- **In an ordered block, a node's entry is its value on the whole table**: for every
valuation `V`, summary `S` that `Kernel.ordered` accepts and node `nd` at `j` of its table, of
every kind, entry `j` of the table's values (`vals`) is `nd`'s value on all of them, not only on
those before it (each node operand of `nd` is before `j`, `Kernel.ordered_lt`, where both tables
agree; `SNode.eval_congr`). -/
theorem Kernel.vals_ordered {V : Valuation} {S : Summary} (h : Kernel.ordered S = true) {j : Nat}
    {nd : SNode} (hj : S.nodes[j]? = some nd) :
    (vals V S.nodes)[j]? = some (nd.eval V (vals V S.nodes)) := by
  refine vals_getElem?_eval hj (SNode.eval_congr fun x hx => ?_)
  cases x with
  | node k =>
    have hkj := Kernel.ordered_lt h hj hx
    simp only [SVal.eval]
    rw [vals_getElem?, vals_getElem?, List.getElem?_take_of_lt hkj, List.take_take,
      Nat.min_eq_left (Nat.le_of_lt hkj)]
  | _ => rfl

/-- **A binary node with a value has operands with values**, for every valuation `V`, table `ns`,
number `j`, operation, flags, width `w` and operands `a`, `b`: if the node `SNode.bin op fl w a b`
has value `r` on the values of the first `j` nodes of `ns`, then `a` and `b` have values `x` and
`y` on the values of the whole table (`SVal.eval_bind_ok` at each), and the operation on them,
lane by lane, gives `r`. -/
theorem SNode.eval_bin_ok {V : Valuation} {ns : List SNode} {j : Nat} {op : BinOp}
    {fl : IntFlags} {w : Nat} {a b : SVal} {r : Val}
    (h : (SNode.bin op fl w a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x y, a.eval V (vals V ns) = .ok x ∧ b.eval V (vals V ns) = .ok y ∧
      lanes2 (fun _ => intBin w op fl) x y = .ok r :=
  let ⟨x, hx, h⟩ := SVal.eval_bind_ok h; let ⟨y, hy, h⟩ := SVal.eval_bind_ok h; ⟨x, y, hx, hy, h⟩

/-- **A cast node with a value has an operand with a value**, for every valuation `V`, table `ns`,
number `j`, cast, width `w` and operand `a`: if the node `SNode.cast op w a` has value `r` on the
values of the first `j` nodes of `ns`, then `a` has a value `x` on the values of the whole table,
and the cast on it, lane by lane, gives `r` (`SVal.eval_bind_ok`). -/
theorem SNode.eval_cast_ok {V : Valuation} {ns : List SNode} {j : Nat} {op : CastOp}
    {w : Nat} {a : SVal} {r : Val}
    (h : (SNode.cast op w a).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x, a.eval V (vals V ns) = .ok x ∧ lanes (fun _ => intCast op w) x = .ok r :=
  SVal.eval_bind_ok h

/-- **The node an operand is along a path gives its value**, for every valuation `V`, label `l`,
conditions, summary `S`, fuel, path `ps` whose blocks exit without `phi`s (no `Exit.phi`, the
premise of `Kernel.resolve_lastWith`) and operand `v` of the path's last block that
`Kernel.nodeOf` reads as node `nd` of the block heading `ctx`: if `v` has value `w` at the entry
valuation and node values of the path's last block (`Valuation.lastWith false`, `vals`), then
`ctx` is the context of the last block of a prefix `qs` of `ps`, and `nd` has value `w` at that
block's entry valuation on the values of the nodes before it in that block's table, for some
position `j` of it, node `j` of that block's table (`Kernel.resolve_lastWith`, `vals_getElem?`),
and `v` is `.node j` itself when `qs` is `ps` (a register is followed back to a block before,
`Kernel.resolve_short`). -/
theorem Kernel.nodeOf_atSelf {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd))
    {w : Val} (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ qs j, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      (V.lastWith false l S qs).2.2.nodes[j]? = some nd ∧ (qs = ps → v = .node j) ∧
      nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok w := by
  unfold Kernel.nodeOf at h
  split at h
  next S' pre' j hres =>
    have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
    simp only [hres] at hr
    obtain ⟨qs, hq, hc, he⟩ := hr
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨a, ha, he2⟩ := h
    simp only [Prod.mk.injEq] at he2
    obtain ⟨rfl, rfl⟩ := he2
    rw [hpre] at hc
    obtain ⟨rfl, rfl⟩ := List.cons.inj hc
    refine ⟨qs, j, hq, hpre, ha, fun e => ?_, ?_⟩
    · subst e
      rcases Kernel.resolve_short fuel hres with ⟨-, h1⟩ | hl
      · exact h1.symm
      · rw [hpre] at hl
        exact absurd hl (Nat.lt_irrefl _)
    rw [hw] at he
    simp only [SVal.eval, vals_getElem?, ha, Option.map_some, Option.getD_some] at he
    revert he
    cases a.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
      ((V.lastWith false l S qs).2.2.nodes.take j)) with
    | error e => intro he; cases he
    | ok u => intro he; cases he; rfl
  next => cases h

/-- **The node an operand is along a path gives its value**, `Kernel.nodeOf_atSelf` without what
`v` is: under its premises, `ctx` is the context of the last block of a prefix `qs` of `ps`, and
`nd` is node `j` of that block's table, for some `j`, with value `w` at that block's entry
valuation on the values of the nodes before it. -/
theorem Kernel.nodeOf_at {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd))
    {w : Val} (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ qs j, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      (V.lastWith false l S qs).2.2.nodes[j]? = some nd ∧
      nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok w := by
  obtain ⟨qs, j, hq, hc, hj, -, hv⟩ := Kernel.nodeOf_atSelf hx h hw
  exact ⟨qs, j, hq, hc, hj, hv⟩

/-- **The node an operand is along a path gives its value**, `Kernel.nodeOf_at` without the
node's position in its table: under its premises, `ctx` is the context of the last block of a
prefix `qs` of `ps`, and `nd` has value `w` at that block's entry valuation on the values of the
nodes before some position `j` of its table. -/
theorem Kernel.nodeOf_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd))
    {w : Val} (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ qs j, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok w := by
  obtain ⟨qs, j, hq, hc, -, hv⟩ := Kernel.nodeOf_at hx h hw
  exact ⟨qs, j, hq, hc, hv⟩

/-- **Whether the held integer loads of a path's blocks below a node are words**, for kernel
`fn`, valuation `V`, path `(l, _, S) :: ps` and node position `J`: for each prefix `qs` of `ps`,
each `load` node `j` of the last block of `(l, _, S) :: qs`, below `J` when `qs` is `ps` (every
node of a block before the last), whose load its block's effects hold (`Summary.effs`) and whose
statement in `fn` loads an integer of width `w` has a word of width `w` as its entry in that
block's node values (some defined word of the load's width, not a given one), and so does each
such load after effects `es` of the block (`SNode.loadAfter`) that are the first of the block's
effects and store only loaded words (`Kernel.storesLoaded`). On an arbitrary valuation it need
not hold (a load may read `poison` bytes). -/
def Kernel.IntLoadsBelow (fn : Func) (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) (J : Nat) : Prop :=
  ∀ qs, qs <+: ps →
    (∀ (j : Nat) lbl pc p, (qs = ps → j < J) →
      (V.lastWith false l S qs).2.2.nodes[j]? = some (SNode.load lbl pc p) →
      SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs →
      ∀ dst vol w o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩ →
        ∃ b : BitVec w, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (Except.ok (Val.bits w b))) ∧
    ∀ (j : Nat) lbl pc p es, (qs = ps → j < J) →
      (V.lastWith false l S qs).2.2.nodes[j]? = some (SNode.loadAfter lbl pc p es) →
      SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs →
      es <+: (V.lastWith false l S qs).2.2.effs →
      Kernel.storesLoaded fn (V.lastWith false l S qs).2.2 es = true →
      ∀ dst vol w o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩ →
        ∃ b : BitVec w, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (Except.ok (Val.bits w b))

/-- **Whether the held integer loads of a path's blocks are words**, for kernel `fn`, valuation
`V` and path `(l, _, S) :: ps`: `Kernel.IntLoadsBelow` at the node count of the path's last
block, so each held integer load of each prefix's last block, after effects of the block that
store only loaded words or not, has a word of its width as its entry in that block's node values.
The premise of the value lemmas of `Kernel.wordWith` (held loads read), `Kernel.condAtom` and
`Kernel.condDef`; along a run whose blocks before keep the buffers' bytes data it holds
(`Kernel.Foot.load_ints`), on an arbitrary valuation not (a load may read `poison` bytes). -/
def Kernel.IntLoads (fn : Func) (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) : Prop :=
  Kernel.IntLoadsBelow fn V l S ps (V.lastWith false l S ps).2.2.nodes.length

/-- **Held integer loads below a node are words at a prefix too**, for every kernel `fn`,
valuation `V`, label `l`, summary `S`, path `ps`, node positions `J` and `J'` and prefix `qs` of
`ps` with `J' ≤ J` when `qs` is `ps`: `Kernel.IntLoadsBelow` at `ps` and `J` gives it at `qs`
and `J'` (a prefix of `qs` is one of `ps`, `ps` itself only when `qs` is, by length). -/
theorem Kernel.IntLoadsBelow.prefix {fn : Func} {V : Valuation} {l : Nat} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)} {J J' : Nat}
    (h : Kernel.IntLoadsBelow fn V l S ps J) (hq : qs <+: ps) (hJ : qs = ps → J' ≤ J) :
    Kernel.IntLoadsBelow fn V l S qs J' := by
  intro qs' hq'
  have hb : ∀ j, (qs' = qs → j < J') → qs' = ps → j < J := fun j hj e => by
    subst e
    obtain rfl := hq.eq_of_length (Nat.le_antisymm hq.length_le hq'.length_le)
    exact Nat.lt_of_lt_of_le (hj rfl) (hJ rfl)
  obtain ⟨h1, h2⟩ := h qs' (hq'.trans hq)
  exact ⟨fun j lbl pc p hj => h1 j lbl pc p (hb j hj),
    fun j lbl pc p es hj => h2 j lbl pc p es (hb j hj)⟩

/-- **Held integer loads are words at a prefix too**, for every kernel `fn`, valuation `V`, label
`l`, summary `S`, path `ps` and prefix `qs` of it: `Kernel.IntLoads` at `ps` gives it at `qs`
(`Kernel.IntLoadsBelow.prefix` at the node counts). -/
theorem Kernel.IntLoads.prefix {fn : Func} {V : Valuation} {l : Nat} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)} (h : Kernel.IntLoads fn V l S ps)
    (hq : qs <+: ps) : Kernel.IntLoads fn V l S qs :=
  Kernel.IntLoadsBelow.prefix h hq fun e => by subst e; exact Nat.le_refl _

/-- **Whether no load of a block loads an integer**, for kernel `fn` and summary `S`: each
`load` node of `S`'s table, after effects of the block or not, has a statement in `fn` that is
no load of an integer (`.int w`). -/
def Kernel.intLoadFree (fn : Func) (S : Summary) : Bool :=
  S.nodes.all fun
    | .load lbl pc _ => !(fn.stmtAt lbl pc matches some ⟨_, .load _ (.int _) _ _, _⟩)
    | .loadAfter lbl pc _ _ => !(fn.stmtAt lbl pc matches some ⟨_, .load _ (.int _) _ _, _⟩)
    | _ => true

/-- **A path with no integer load meets `Kernel.IntLoads`**, for every kernel `fn`, valuation
`V` and path `(l, _, S) :: ps` each of whose blocks' summaries `Kernel.intLoadFree` accepts: no
load node of a prefix's last block has an integer load's statement (that block's summary is one
of the path's, `Valuation.lastWith_ctx`), at every memory. -/
theorem Kernel.IntLoads.of_free {fn : Func} {V : Valuation} {l : Nat} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) :
    Kernel.IntLoads fn V l S ps := by
  intro qs hq
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l [] S qs
  have hm : (V.lastWith false l S qs).2.2 ∈ ((l, ([] : List Cond), S) :: qs).map (·.2.2) := by
    rw [← List.mem_reverse, hpre]; exact List.mem_cons_self
  have hf : Kernel.intLoadFree fn (V.lastWith false l S qs).2.2 = true := by
    simp only [List.map_cons, List.mem_cons] at hm
    rcases hm with he | he
    · rw [he]; exact hS
    · obtain ⟨b, hb, hbe⟩ := List.mem_map.1 he
      rw [← hbe]; exact List.all_eq_true.1 hps b (hq.subset hb)
  unfold Kernel.intLoadFree at hf
  refine ⟨fun j lbl pc p _ hj _ dst vol w o al md hst => ?_,
    fun j lbl pc p es _ hj _ _ _ dst vol w o al md hst => ?_⟩
  · have := List.all_eq_true.1 hf _ (List.mem_of_getElem? hj)
    simp [hst] at this
  · have := List.all_eq_true.1 hf _ (List.mem_of_getElem? hj)
    simp [hst] at this

/-- **A held integer load below a node has a word of its width when it has a value**, for every
kernel `fn`, fuel, valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s,
node position `J` below which the path's held integer loads are words
(`Kernel.IntLoadsBelow`), and operand `v` of its last block that `Kernel.loadW` reads at width
`w`: if `v` has a value on the entry valuation and the values of the first `J` nodes of the
path's last block, it is a word of width `w`: the load's node, after effects of its block or
not, is one of a prefix's last block (`Kernel.nodeOf_atSelf`), below `J` when that block is the
last (`v` is then the node, `SVal.node_lt_of_take`), its load held by that block's effects
(`Valuation.lastWith_ctx`). -/
theorem Kernel.loadW_below {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {J : Nat}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoadsBelow fn V l S ps J) {v : SVal} {w : Nat} {x : Val}
    (h : Kernel.loadW fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w)
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 ((V.lastWith false l S ps).2.2.nodes.take J)) = .ok x) :
    ∃ b : BitVec w, x = .bits w b := by
  unfold Kernel.loadW at h
  split at h
  · rename_i c lbl pc p hnd
    split at h
    · rename_i hh
      split at h
      · rename_i hst
        cases h
        obtain ⟨qs, j, hq, rfl, hj, hs, hv⟩ := Kernel.nodeOf_atSelf hx hnd (SVal.eval_take_ok hw)
        have hjJ : qs = ps → j < J := fun e => by
          rw [hs e] at hw; exact SVal.node_lt_of_take hw
        obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
        rw [hpre] at hh
        simp only [List.head?_cons, Option.any_some] at hh
        have he : SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs := by simpa using hh
        obtain ⟨b, hb⟩ := (hld qs hq).1 j lbl pc p hjJ hj he _ _ _ _ _ _ hst
        rw [vals_getElem?, hj] at hb
        simp only [Option.map_some, Option.some.injEq] at hb
        rw [hv] at hb
        cases hb
        exact ⟨b, rfl⟩
      · cases h
    · cases h
  · rename_i c lbl pc p es hnd
    split at h
    · rename_i hh
      split at h
      · rename_i hst
        cases h
        obtain ⟨qs, j, hq, rfl, hj, hs, hv⟩ := Kernel.nodeOf_atSelf hx hnd (SVal.eval_take_ok hw)
        have hjJ : qs = ps → j < J := fun e => by
          rw [hs e] at hw; exact SVal.node_lt_of_take hw
        obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
        rw [hpre] at hh
        simp only [List.head?_cons, Option.any_some, Bool.and_eq_true] at hh
        obtain ⟨⟨he, hes⟩, hsl⟩ := hh
        have he' : SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs := by simpa using he
        have hes' : es <+: (V.lastWith false l S qs).2.2.effs := List.isPrefixOf_iff_prefix.1 hes
        obtain ⟨b, hb⟩ := (hld qs hq).2 j lbl pc p es hjJ hj he' hes' hsl _ _ _ _ _ _ hst
        rw [vals_getElem?, hj] at hb
        simp only [Option.map_some, Option.some.injEq] at hb
        rw [hv] at hb
        cases hb
        exact ⟨b, rfl⟩
      · cases h
    · cases h
  · cases h

/-- **A held integer load has a word of its width when it has a value**: `Kernel.loadW_below` at
the last block's node count, with the path's held integer loads words (`Kernel.IntLoads`) and
`v`'s value at the entry valuation and node values of the path's last block. -/
theorem Kernel.loadW_eval {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoads fn V l S ps) {v : SVal} {w : Nat} {x : Val}
    (h : Kernel.loadW fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w)
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x) :
    ∃ b : BitVec w, x = .bits w b :=
  Kernel.loadW_below hx hld h (by rwa [List.take_length])

/-- **A kernel's literal stride operand is its stride's word**, for every kernel `fn`, width `w`
and operand `s` that `Kernel.strideLit fn w s` reads: the kernel has a literal stride `C`
(`Kernel.fnStride`) and `s` evaluates to the word of `C` at width `w` at every valuation and
node values (`BitVec.ofInt_natCast`). -/
theorem Kernel.strideLit_eval {fn : Func} {w : Nat} {s : SVal}
    (h : Kernel.strideLit fn w s = true) :
    ∃ C, Kernel.fnStride fn = some C ∧
      ∀ V vs, s.eval V vs = .ok (.bits w (BitVec.ofNat w C)) := by
  unfold Kernel.strideLit at h
  split at h
  next C hC =>
    rw [beq_iff_eq] at h
    subst h
    exact ⟨C, hC, fun V vs => by simp only [SVal.eval, BitVec.ofInt_natCast]; rfl⟩
  next => exact absurd h Bool.false_ne_true

/-- **A kernel's literal stride as a shift operand is the stride's logarithm**, for every kernel
`fn`, width `w` and operand `s` that `Kernel.strideShl fn w s` reads: the kernel's literal stride
is `2 ^ k` (`Kernel.fnStride`) for some `k < w`, and `s` evaluates to the word of `k` at width `w`
at every valuation and node values. -/
theorem Kernel.strideShl_eval {fn : Func} {w : Nat} {s : SVal}
    (h : Kernel.strideShl fn w s = true) :
    ∃ k, Kernel.fnStride fn = some (2 ^ k) ∧ k < w ∧
      ∀ V vs, s.eval V vs = .ok (.bits w (BitVec.ofNat w k)) := by
  unfold Kernel.strideShl at h
  split at h
  next C w' k hC =>
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
    obtain ⟨⟨⟨rfl, h0⟩, hk⟩, rfl⟩ := h
    have e : BitVec.ofInt w' k = BitVec.ofNat w' k.toNat := by
      rw [← BitVec.ofInt_natCast, Int.toNat_of_nonneg h0]
    exact ⟨k.toNat, hC, hk, fun V vs => by simp only [SVal.eval, e]; rfl⟩
  next => exact absurd h Bool.false_ne_true

/-- **A literal stride that is a power of two**, for every kernel `fn` that `Kernel.strideTwo`
accepts: its literal stride (`Kernel.fnStride`) is `2 ^ j` for some `j`. -/
theorem Kernel.strideTwo_eq {fn : Func} (h : Kernel.strideTwo fn = true) :
    ∃ j, Kernel.fnStride fn = some (2 ^ j) := by
  unfold Kernel.strideTwo at h
  split at h
  next C hC => exact ⟨Nat.log2 C, hC.trans (congrArg some (beq_iff_eq.1 h))⟩
  next => exact absurd h Bool.false_ne_true

/-- **A mask that keeps `tid.x` below a bound**, for every kernel `fn`, bound `cap` and integer
`m` that `Kernel.maskCap fn cap m` accepts: the kernel's literal stride `C` (`Kernel.fnStride`),
or `cap` if that is less, is at most `2 ^ j` for some `j ≤ 32`, and `m` is `2 ^ j - 1`. -/
theorem Kernel.maskCap_eq {fn : Func} {cap : Option Nat} {m : Int}
    (h : Kernel.maskCap fn cap m = true) :
    ∃ C j, Kernel.fnStride fn = some C ∧ min C (cap.getD C) ≤ 2 ^ j ∧ j ≤ 32 ∧
      m = ((2 ^ j - 1 : Nat) : Int) := by
  unfold Kernel.maskCap at h
  split at h
  next C hC =>
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
    obtain ⟨⟨⟨h0, hCm⟩, hp⟩, hj⟩ := h
    refine ⟨C, Nat.log2 (m.toNat + 1), hC, by rw [← hp]; exact hCm, hj, ?_⟩
    rw [← hp, Nat.add_sub_cancel, Int.toNat_of_nonneg h0]
  next => exact absurd h Bool.false_ne_true

/-- **A mask that keeps `tid.x`**, for every kernel `fn` and integer `m` that `Kernel.maskLit fn m`
accepts: the kernel's literal stride `C` (`Kernel.fnStride`) is at most `2 ^ j` for some
`j ≤ 32`, and `m` is `2 ^ j - 1` (`Kernel.maskCap_eq` with no bound). -/
theorem Kernel.maskLit_eq {fn : Func} {m : Int} (h : Kernel.maskLit fn m = true) :
    ∃ C j, Kernel.fnStride fn = some C ∧ C ≤ 2 ^ j ∧ j ≤ 32 ∧ m = ((2 ^ j - 1 : Nat) : Int) := by
  simpa using Kernel.maskCap_eq (cap := none) h

-- `Kernel.maskLit_eq`'s 88080d92 statement, of the module-aware mask that is now `Kernel.maskCap`
-- at the bound on the block that the launch check asks (`Kernel.blockCap`)
example {md : Module} {fn : Func} {m : Int}
    (h : Kernel.maskCap fn (Kernel.blockCap md fn) m = true) :
    ∃ C j, Kernel.fnStride fn = some C ∧ min C ((Kernel.blockCap md fn).getD C) ≤ 2 ^ j ∧
      j ≤ 32 ∧ m = ((2 ^ j - 1 : Nat) : Int) :=
  Kernel.maskCap_eq h

/-- **A special register's operand with a value is the launch's word**, for every program `P`,
kernel `fn`, valid launch `L`, thread number `n`, fuel, valuation `V` of `P`, `fn` and thread
`n`'s environment, path `(l, ds, S) :: qs` whose blocks exit without `phi`s and operand `u` of its
last block that `Kernel.isSreg` reads as register `r`: if `u` has a value at the entry valuation
and node values of the path's last block, it is the i32 word of `r`'s `x` component
(`Kernel.isSreg_eval`, `Kernel.nodeOf_lastWith`). On every valuation, not only along a run. -/
theorem Kernel.isSreg_lastWith {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e) {u : SVal} {r : SReg}
    {x : Val} (hs : Kernel.isSreg P fn fuel (((l, ds, S) :: qs).map (·.2.2)).reverse u r = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hu : u.eval (V.lastWith false l S qs).1
      (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x) :
    x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x)) := by
  obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.isSreg_eval hs
  obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith hx hnd hu
  obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
  rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
  cases hnd'
  rfl

/-- **The global index along a path is the thread's cell**, for every program `P`, kernel `fn`,
list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch
test (`F.launch L`), thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.isGidx` reads as the global index: at every valuation `V` of `P`, `fn` and thread `n`'s
environment, if `v` has a value at the entry valuation and node values of the path's last block
(`Valuation.lastWith false`, `vals`), it is the i64 word of thread `n`'s cell
(`Kernel.cellOf`, `n` for a kernel without a literal stride). The nodes `isGidx` reads are
followed by `Kernel.nodeOf_lastWith`, each with a value since the one above has one
(`SNode.eval_bin_ok`, `SNode.eval_cast_ok`), the special registers' calls evaluate to their
words (`Kernel.isSreg_eval`), the casts keep them (`Launch.index_ops`), the stride is `ntid.x`
or the literal one (`Kernel.strideLit_eval`), and the `mul` and `add`, with any flags, give the
cell (`intBin_mul_ofNat`, `intBin_add_ofNat`, `Kernel.Foot.cell_word`). On every valuation, not
only along a run. -/
theorem Kernel.isGidx_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n)) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have leaf : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ {u : SVal} {r : SReg} {x : Val},
      Kernel.isSreg P fn fuel (((l, ds, S) :: qs).map (·.2.2)).reverse u r = true →
      u.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x →
      x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x)) := fun hq _ _ _ hs hu =>
    Kernel.isSreg_lastWith hv (hxq hq) hs hP hfn hE hu
  obtain ⟨htt, hcc, hkk, -, -⟩ := Launch.index_ops hv n .x {} {}
  obtain ⟨hcell, hS, h42, -⟩ := Kernel.Foot.cell_word hF hL hn
  obtain ⟨-, hc31, -⟩ := Launch.sreg_lt hv n .x
  unfold Kernel.isGidx at h
  split at h
  next c₁ fl₁ p t h1 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hp, ht⟩ := h
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨x, y, hpx, hty, hxy⟩ := SNode.eval_bin_ok hv₁
    subst hc₁
    split at hp
    next c₂ fl₂ b k h2 =>
      rw [Bool.and_eq_true] at hp
      obtain ⟨hb', hk'⟩ := hp
      obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hpx
      obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
      subst hc₂
      -- the stride: the literal one, or the `sext` of `ntid.x`
      have hy₁ : y₁ = .bits 64
          (BitVec.ofNat 64 ((Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x))) := by
        rcases Bool.or_eq_true_iff.1 hk' with hk' | hk'
        · obtain ⟨C, hC, hkv⟩ := Kernel.strideLit_eval hk'
          rw [hkv] at hky
          cases hky
          rw [hC]
          rfl
        · rw [Bool.and_eq_true, beq_iff_eq] at hk'
          obtain ⟨hs, hk'⟩ := hk'
          split at hk'
          next c₄ k' h4 =>
            obtain ⟨q₄, j₄, hq₄, hc₄, hv₄⟩ := Kernel.nodeOf_lastWith (hxq (hq₂.trans hq₁)) h4 hky
            obtain ⟨y₂, hk'y, hy₂⟩ := SNode.eval_cast_ok hv₄
            subst hc₄
            have e₃ := leaf (hq₄.trans (hq₂.trans hq₁)) hk' hk'y
            subst e₃
            simp only [lanes] at hy₂
            rw [hkk] at hy₂
            cases hy₂
            rw [hs]
            rfl
          next => exact absurd hk' Bool.false_ne_true
      split at hb'
      next c₃ b'' h3 =>
        obtain ⟨q₃, j₃, hq₃, hc₃, hv₃⟩ := Kernel.nodeOf_lastWith (hxq (hq₂.trans hq₁)) h3 hbx
        obtain ⟨x₂, hb'x, hx₂⟩ := SNode.eval_cast_ok hv₃
        subst hc₃
        have e₂ := leaf (hq₃.trans (hq₂.trans hq₁)) hb' hb'x
        split at ht
        next c₅ t' h5 =>
          obtain ⟨q₅, j₅, hq₅, hc₅, hv₅⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h5 hty
          obtain ⟨z, ht'z, hz⟩ := SNode.eval_cast_ok hv₅
          subst hc₅
          have e₅ := leaf (hq₅.trans hq₁) ht ht'z
          subst e₂ e₅ hy₁
          simp only [lanes] at hx₂ hz
          rw [hcc] at hx₂
          rw [htt] at hz
          cases hx₂
          cases hz
          simp only [lanes2] at hxy₁
          rw [intBin_mul_ofNat fl₂ (by omega) (by omega) (by omega)] at hxy₁
          cases hxy₁
          simp only [lanes2] at hxy
          rw [intBin_add_ofNat fl₁ (by omega)] at hxy
          cases hxy
          rw [hcell]
        next => exact absurd ht Bool.false_ne_true
      next => exact absurd hb' Bool.false_ne_true
    next => exact absurd hp Bool.false_ne_true
  next => exact absurd h Bool.false_ne_true

-- `Kernel.isGidx_eval`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w)
    (hst : Kernel.fnStride fn = none) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hst) n
  have h' := Kernel.isGidx_eval hF hL hn hx h hP hfn hE hw
  rwa [hc] at h'

/-- **`ctaid.x` times the stride along a path, in 32 bits**, for every program `P`, kernel `fn`
that multiplies `ctaid.x` in 32 bits (`Kernel.fn32`), list of paths, footprint `F` that
`Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread number `n` below the
launch's thread count, fuel, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and operand
`p` of its last block that `Kernel.isStride32` reads: at every valuation `V` of `P`, `fn` and
thread `n`'s environment, if `p` has a value at the entry valuation and node values of the path's
last block, it is the i32 word of `ctaid.x * S`, `S` the literal stride or else `ntid.x`. The
`mul` by `ntid.x` or the literal (`Kernel.strideLit_eval`), or the `shl` by the literal's
logarithm (`Kernel.strideShl_eval`), with any flags (`intBin_mul_ofNat`, `intBin_shl_ofNat`: the
product is below the cell, below `2 ^ 31`, `Kernel.Foot.cell_word`). On every valuation, not only
along a run. -/
theorem Kernel.isStride32_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (h32 : Kernel.fn32 fn = true) {fuel : Nat}
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {p : SVal}
    (h : Kernel.isStride32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse p = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : p.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ctaid .x *
      (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x))) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  obtain ⟨hcell, hS, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  obtain ⟨-, hc31, -⟩ := Launch.sreg_lt hv n .x
  unfold Kernel.isStride32 at h
  split at h
  next c₂ fl₂ b k h2 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hs₁, hs₂⟩ := h
    obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith hx h2 hw
    obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
    subst hc₂
    have hy₁ : y₁ = .bits 32
        (BitVec.ofNat 32 ((Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x))) := by
      rcases Bool.or_eq_true_iff.1 hs₂ with hs₂ | hs₂
      · obtain ⟨C, hC, hkv⟩ := Kernel.strideLit_eval hs₂
        rw [hkv] at hky
        cases hky
        rw [hC]
        rfl
      · rw [Bool.and_eq_true, beq_iff_eq] at hs₂
        rw [Kernel.isSreg_lastWith hv (hxq hq₂) hs₂.2 hP hfn hE hky, hs₂.1]
        rfl
    have e₂ := Kernel.isSreg_lastWith hv (hxq hq₂) hs₁ hP hfn hE hbx
    subst e₂ hy₁
    simp only [lanes2] at hxy₁
    rw [intBin_mul_ofNat fl₂ (by omega) (by omega) (by omega)] at hxy₁
    cases hxy₁
    rfl
  next c₂ fl₂ b k h2 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hs₁, hs₂⟩ := h
    obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith hx h2 hw
    obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
    subst hc₂
    obtain ⟨j, hC, hj, hkv⟩ := Kernel.strideShl_eval hs₂
    rw [hkv] at hky
    cases hky
    have e₂ := Kernel.isSreg_lastWith hv (hxq hq₂) hs₁ hP hfn hE hbx
    subst e₂
    simp only [hC, Option.getD_some] at hcell ⊢
    simp only [lanes2] at hxy₁
    rw [intBin_shl_ofNat (a := (L.env n).sreg .ctaid .x) fl₂ hj (by omega)] at hxy₁
    cases hxy₁
    rfl
  next => exact absurd h Bool.false_ne_true

/-- **`tid.x` along a path, in 32 bits**, for every program `P`, kernel `fn`, list of paths,
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread number
`n` below the launch's thread count, fuel, path `(l, ds, S) :: ps` whose blocks exit without
`phi`s and operand `t` of its last block that `Kernel.isTid32` reads: at every valuation `V` of
`P`, `fn` and thread `n`'s environment, if `t` has a value at the entry valuation and node values
of the path's last block, it is the i32 word of `tid.x`: the register itself
(`Kernel.isSreg_lastWith`), or its `and` with a mask `2 ^ j - 1` at least the literal stride `C`
less one, or the bound on the block its launch check asks less one if that is less
(`Kernel.maskCap_eq` at `Kernel.blockCap`), which keeps `tid.x`, below both (`Kernel.Foot.tid_cap`,
`intBin_and_mask`). On every valuation, not only along a run. -/
theorem Kernel.isTid32_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {t : SVal}
    (h : Kernel.isTid32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse t = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : t.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg .tid .x)) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  unfold Kernel.isTid32 at h
  rcases Bool.or_eq_true_iff.1 h with h | h
  · exact Kernel.isSreg_lastWith hv hx h hP hfn hE hw
  · split at h
    next c t' m h2 =>
      rw [Bool.and_eq_true] at h
      obtain ⟨hs, hm⟩ := h
      obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith hx h2 hw
      obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
      subst hc₂
      have hx₂ : ∀ b ∈ (l, ds, S) :: q₂, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq₂.subset h))
      have e := Kernel.isSreg_lastWith hv hx₂ hs hP hfn hE hbx
      obtain ⟨C, j, hC, hCj, hj, rfl⟩ := Kernel.maskCap_eq hm
      have htC := Kernel.Foot.tid_cap hF hL hn hC
      simp only [SVal.eval, BitVec.ofInt_natCast] at hky
      cases hky
      subst e
      simp only [lanes2] at hxy₁
      rw [intBin_and_mask (t := (L.env n).sreg .tid .x) _ (by omega) hj] at hxy₁
      cases hxy₁
      rfl
    next => exact absurd h Bool.false_ne_true

/-- **The 32-bit global index along a path is the thread's cell**, for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its
launch test (`F.launch L`), thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.isGidx32` reads as the global index computed in 32 bits: thread `n`'s cell
(`Kernel.cellOf`) is below `2 ^ 31` (the kernel multiplies `ctaid.x` in 32 bits, so the launch
test bounds it, `Kernel.Foot.cell_word`), and at every valuation `V` of `P`, `fn` and thread
`n`'s environment, if `v` has a value at the entry valuation and node values of the path's last
block, it is the i32 word of the cell. The nodes `isGidx32` reads are followed by
`Kernel.nodeOf_lastWith`, the special registers' calls evaluate to their words
(`Kernel.isSreg_eval`), the stride is `ntid.x` or the literal one (`Kernel.strideLit_eval`), and
the `mul` and `add`, with any flags, give the cell (`intBin_mul_ofNat`, `intBin_add_ofNat`: every
value is below `2 ^ 31`, `Launch.sreg_lt`). On every valuation, not only along a run. -/
theorem Kernel.isGidx32_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isGidx32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 32 (BitVec.ofNat 32 (Kernel.cellOf fn L n)) ∧ Kernel.cellOf fn L n < 2 ^ 31 := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.isGidx32 at h
  rw [Bool.and_eq_true] at h
  obtain ⟨h32, h⟩ := h
  obtain ⟨hcell, -, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  refine ⟨?_, hn31⟩
  split at h
  next c₁ op fl₁ p t h1 =>
    simp only [Bool.and_eq_true] at h
    obtain ⟨⟨hop, hp⟩, ht⟩ := h
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨x, y, hpx, hty, hxy⟩ := SNode.eval_bin_ok hv₁
    subst hc₁
    have e₂ := Kernel.isStride32_eval hF hL hn h32 (hxq hq₁) hp hP hfn hE hpx
    have e₅ := Kernel.isTid32_eval hF hL hn (hxq hq₁) ht hP hfn hE hty
    subst e₂ e₅
    simp only [lanes2] at hxy
    rcases Bool.or_eq_true_iff.1 hop with hop | hop
    · rw [beq_iff_eq] at hop
      subst hop
      rw [intBin_add_ofNat fl₁ (by omega)] at hxy
      cases hxy
      rw [hcell]
    · rw [Bool.and_eq_true, beq_iff_eq] at hop
      obtain ⟨rfl, h2⟩ := hop
      obtain ⟨j, hC⟩ := Kernel.strideTwo_eq h2
      have htC := Kernel.Foot.tid_lt hF hL hn hC
      simp only [hC, Option.getD_some] at hxy hcell
      rw [intBin_or_ofNat (w := 32) (a := (L.env n).sreg .ctaid .x * 2 ^ j)
        (b := (L.env n).sreg .tid .x) fl₁ (Dvd.intro_left _ rfl) htC (by omega)] at hxy
      cases hxy
      rw [hcell]
  next => exact absurd h Bool.false_ne_true

/-- **The global index along a path, in 64 or in 32 bits, is the thread's cell below the sign
bit of its width**, under the premises of `Kernel.isGidx_eval`, for an operand `v` that
`Kernel.isGidxAny` reads: if `v` has a value at the entry valuation and node values of the path's
last block, it is the word of thread `n`'s cell (`Kernel.cellOf`) of a width `W` with the cell
below `2 ^ (W - 1)`: `W = 64` (`Kernel.isGidx_eval`, the cell below `2 ^ 42` by
`Kernel.Foot.cell_word`) or `W = 32` (`Kernel.isGidx32_eval`). -/
theorem Kernel.isGidxAny_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ W, Kernel.cellOf fn L n < 2 ^ (W - 1) ∧
      w = .bits W (BitVec.ofNat W (Kernel.cellOf fn L n)) := by
  unfold Kernel.isGidxAny at h
  rcases Bool.or_eq_true_iff.1 h with h | h
  · refine ⟨64, ?_, Kernel.isGidx_eval hF hL hn hx h hP hfn hE hw⟩
    have := (Kernel.Foot.cell_word hF hL hn).2.2.1
    omega
  · obtain ⟨h1, h2⟩ := Kernel.isGidx32_eval hF hL hn hx h hP hfn hE hw
    exact ⟨32, h2, h1⟩

/-- **An index `footOf` reads along a path is the thread's cell**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of
its launch test, thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.indexKey` reads with key `k` and truncation width `tw`, with `n` below `2 ^ (t - 1)`
when `tw = some t` (`Kernel.cellOf`, `n` for a kernel without a literal stride): at every valuation
`V` of `P`, `fn` and thread `n`'s environment, if `v` has a value at the entry valuation and node
values of the path's last block, it is the i64 word of the cell. The global index itself is
`Kernel.isGidx_eval`; the sign extension to 64 bits of its truncation to `t` bits is followed by
`Kernel.nodeOf_lastWith` and `SNode.eval_cast_ok` to the global index, whose word below the sign bit
of `t` bits the two casts give back (`Kernel.intCast_sext_trunc`; `Kernel.countBound_lt` gives the
bound below a footprint's count); the zero extension to 64 bits of the 32-bit global index is
followed to that index, the i32 word of the cell below `2 ^ 31` (`Kernel.isGidx32_eval`), which the
`zext` keeps (`intCast_ofNat`), and so does its `sext` (`intCast_sext_ofNat`). On every valuation,
not only along a run. -/
theorem Kernel.indexKey_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hb : ∀ t, tw = some t → Kernel.cellOf fn L n < 2 ^ (t - 1))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n)) := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  by_cases hg0 : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true
  · exact Kernel.isGidx_eval hF hL hn hx hg0 hP hfn hE hw
  unfold Kernel.indexKey at h
  simp only [hg0, Bool.false_eq_true, ↓reduceIte] at h
  split at h
  next ctx₁ a h1 =>
    split at h
    next ctx₂ t x h2 =>
      split at h
      next hg =>
        obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 h
        simp only [Prod.mk.injEq] at hk
        obtain ⟨-, rfl⟩ := hk
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
        subst hc₁
        obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hay
        obtain ⟨z, hxz, hzy⟩ := SNode.eval_cast_ok hv₂
        subst hc₂
        have hz := Kernel.isGidx_eval hF hL hn (hxq (hq₂.trans hq₁)) hg hP hfn hE hxz
        subst hz
        have h1' : intCast .trunc t (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n))) =
            .ok (.bits t ((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t)) := rfl
        have hs := Kernel.intCast_sext_trunc (v := 64) (w := t)
          (b := BitVec.ofNat 64 (Kernel.cellOf fn L n)) (by
          rw [BitVec.toNat_ofNat]
          exact lt_of_le_of_lt (Nat.mod_le _ _) (hb t rfl))
        rw [h1'] at hs
        have hs' : intCast .sext 64
            (.bits t ((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t)) =
            .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n))) := hs
        simp only [lanes] at hzy
        rw [h1'] at hzy
        cases hzy
        simp only [lanes] at hyw
        rw [hs'] at hyw
        cases hyw
        rfl
      next => cases h
    next =>
      split at h
      next hg =>
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
        subst hc₁
        obtain ⟨rfl, hn31⟩ := Kernel.isGidx32_eval hF hL hn (hxq hq₁) hg hP hfn hE hay
        simp only [lanes] at hyw
        rw [intCast_sext_ofNat (w := 32) (k := Kernel.cellOf fn L n) 64 (by omega)] at hyw
        cases hyw
        rfl
      next => cases h
  next ctx₁ a h1 =>
    split at h
    next hg =>
      obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
      obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
      subst hc₁
      obtain ⟨rfl, hn31⟩ := Kernel.isGidx32_eval hF hL hn (hxq hq₁) hg hP hfn hE hay
      simp only [lanes] at hyw
      rw [intCast_ofNat (w := 32) (k := Kernel.cellOf fn L n) (.inr rfl) 64 (by omega)] at hyw
      cases hyw
      rfl
    next => cases h
  next => cases h

-- `Kernel.indexKey_eval`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hb : ∀ t, tw = some t → n < 2 ^ (t - 1))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w)
    (hst : Kernel.fnStride fn = none) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hst) n
  have h' := Kernel.indexKey_eval hF hL hn hx h (by rw [hc]; exact hb) hP hfn hE hw
  rwa [hc] at h'

end MojoProof.Sym
