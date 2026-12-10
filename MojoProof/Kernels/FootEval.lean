import MojoProof.Kernels.FootLaunch

/-!
# A footprint's operands evaluated along a path

The evaluation lemmas of the operands `Kernel.footOf` reads (MojoProof/Kernels/Foot.lean), each
along a path whose blocks exit without `phi`s, at the entry valuation of the path's last block
(`Valuation.lastWith false`), on every valuation (not only along a run). No module of the witness
check imports it.

* `Sym.SVal.eval_take_ok`, `Sym.SNode.eval_bin_ok`, `Sym.SNode.eval_cast_ok`,
  `Sym.SNode.eval_icmp_ok` and `Sym.SNode.eval_select_ok`: an operand with a value on the first
  nodes of a table keeps it on the whole table, and a binary, cast, `icmp` or `select` node with a
  value has operands with values.
* `Sym.SEff.apply_congr`, `Sym.SEff.run_congr` and `Sym.SNode.eval_congr`: an effect's
  application, a run of effects and a node's evaluation, of every kind, read only their operands
  (`SEff.opnds`, `SNode.opnds`): on two tables of node values where those operands have one
  value, they have one result. `Sym.Kernel.ordered_lt` and `Sym.Kernel.vals_ordered`: in a block
  that `Kernel.ordered` accepts, each node operand of a node is before it, and a node's entry in
  the table's values is its value on the whole table, for every node kind.
* `Sym.Kernel.nodeOf_lastWith`, `Sym.Kernel.isGidx_eval` and `Sym.Kernel.indexKey_eval`:
  an operand with a value has the value of the
  node `Kernel.nodeOf` gives, on the values of the nodes before it in its block; an operand
  that `isGidx` reads as the global index, when it has a value at the entry valuation of the
  path's last block, has the thread's cell (`Kernel.cellOf`, its number in a kernel without a
  literal stride) as its i64 word, at every launch of a footprint's launch test and every
  valuation of the thread; and so has an index that `Kernel.indexKey` reads, the sign extension
  of a truncation to `t` bits of the global index, for a cell below `2 ^ (t - 1)`.
  `Sym.Kernel.isGidx32_eval`: the 32-bit global index has the cell as its i32 word.
* `Sym.Kernel.condAtom_eval` and `Sym.Kernel.condDef_eval`: on a valuation whose register of
  each integer scalar parameter holds a word of its width, a comparison or word of width 1 that
  `Kernel.condAtom` reads and a condition that `Kernel.condDef` reads (such operands, or a
  `select` of three), when they have one, an `i1` word: the branch on it is no undefined
  behavior (that the condition has a value is `Sym.Kernel.condDef_val`,
  MojoProof/Kernels/FootHold.lean).
* `Sym.Kernel.divSel_val`, `Sym.Kernel.sAbs_le`, `Sym.Kernel.binOkAt_intBin`,
  `Sym.Kernel.wordW_evalBelow`, `Sym.Kernel.wordW_eval_free` and `Sym.Kernel.total_eval`: a
  divisor a `select` chooses away from 0 is its literal arm or not 0, a word that `Kernel.sAbs`
  bounds is at most its bound in absolute value read as signed, and an integer operation that
  `Kernel.binOkAt` accepts gives a value on words (no division by 0, no `sdiv` of the smallest
  word by -1); on a valuation whose registers of the footprint's integer scalar parameters hold
  words of their widths, an operand `Sym.Kernel.wordWith` reads at width `w` has a word of width
  `w` as its value on the nodes before a position `J` of its block when it has one, when the
  path's held integer loads below `J` are words (`Sym.Kernel.IntLoadsBelow`) if it reads loads
  (`Sym.Kernel.wordW` reads none: `Sym.Kernel.wordW_eval_free`, on all the block's nodes); and an
  integer operation, `icmp` or cast that `Kernel.total` accepts has a value when its operands do
  (the `icmp` an `i1` word).
* `Sym.Kernel.total_step`: the step of the induction over a block's nodes, at every kind
  `Sym.Kernel.stepKind` takes (integer operations, `icmp`s, casts, special registers' calls,
  float literals and constants): such a node of a path's last block that `Kernel.total` accepts
  has a value there when its operands (`Kernel.totalOps`) have values;
  `Sym.Kernel.total_vals`, the induction: in an ordered block, every node of a list `J` of such
  nodes whose operands are nodes of `J` or have values has its value in the block's node values.
  The `getelementptr`s and `load`s `Kernel.total` accepts read memory and are not in the
  induction, nor the float operations.
* `Sem.Mem.load_struct`, `Sym.SNode.extract_load`, `Sym.SEff.apply_of_load` and
  `Sym.SEff.run_loads`: a load of a struct with a first field gives an aggregate with a first
  field, so an `extractvalue` at index 0 of such a load has a value when the load has one; a
  load's effect applies when its node evaluates, and a run of such loads succeeds (the
  obligation `Cond.mem` of a block whose effects are loads).
* `Sem.Mem.store_dataBytes` and `Sym.Kernel.encode_word_data`: a store of a word at an integer
  or float type writes data bytes, and keeps every block's data bytes (`Mem.DataBytes`).
  `Sym.Kernel.zeroAt_encode`: a zero `Kernel.zeroAt` accepts encodes at the store's type.
* `Sym.Kernel.noPhi_prefix`: a path's blocks exiting without `phi`s, so do a shorter path's.
* `Sym.Kernel.keyOf_lastWith`, `Sym.Kernel.paramWord_val`, `Sym.Kernel.countParam_eq`,
  `Sym.Kernel.countParam_val`, `Sym.Kernel.guardCount_val_lt` and `Sym.Kernel.guardCount_lt`: two
  operands of one key (`Kernel.keyOf`) have one value, a count operand's word is its parameter's
  set to the comparison's width and so at most it, and a guard that `Kernel.guardCount` reads,
  signed or unsigned, taken at the value it reads, bounds by its count every number whose word its
  operand is, below the word's sign bit, and so the thread's cell when the operand is the global
  index, when the count's registers hold a word below its sign bit (`Kernel.cmp_lt`).
  `Sym.Kernel.guardConst_lt`: a guard that `Kernel.guardConst` reads, taken at the value it reads,
  bounds the thread's cell by its literal, which is at most `2 ^ (t - 1)` for a truncation to `t`
  bits. The cell is at least the number (`Sym.Kernel.Foot.le_cell`), so each bounds the number
  too.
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
below (`SNode.eval_bin_ok`, `SNode.eval_cast_ok`, `SNode.eval_icmp_ok`, `SNode.eval_select_ok`)
is it at each operand in turn. -/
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
  | callAt _ _ xs =>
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
      x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x)) := by
    intro qs hq u r x hs hu
    obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.isSreg_eval hs
    obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith (hxq hq) hnd hu
    obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
    rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
    cases hnd'
    rfl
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
      x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x)) := by
    intro qs hq u r x hs hu
    obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.isSreg_eval hs
    obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith (hxq hq) hnd hu
    obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
    rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
    cases hnd'
    rfl
  unfold Kernel.isGidx32 at h
  rw [Bool.and_eq_true] at h
  obtain ⟨h32, h⟩ := h
  obtain ⟨hcell, hS, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  obtain ⟨-, hc31, -⟩ := Launch.sreg_lt hv n .x
  refine ⟨?_, hn31⟩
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
      obtain ⟨hs₁, hs₂⟩ := hp
      obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hpx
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
          rw [leaf (hq₂.trans hq₁) hs₂.2 hky, hs₂.1]
          rfl
      have e₂ := leaf (hq₂.trans hq₁) hs₁ hbx
      have e₅ := leaf hq₁ ht hty
      subst e₂ e₅ hy₁
      simp only [lanes2] at hxy₁
      rw [intBin_mul_ofNat fl₂ (by omega) (by omega) (by omega)] at hxy₁
      cases hxy₁
      simp only [lanes2] at hxy
      rw [intBin_add_ofNat fl₁ (by omega)] at hxy
      cases hxy
      rw [hcell]
    next => exact absurd hp Bool.false_ne_true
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
`zext` keeps (`intCast_ofNat`). On every valuation, not only along a run. -/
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

/-- **An `icmp` node with a value has operands with values**, for every valuation `V`, table
`ns`, number `j`, predicate, width `w` and operands `a`, `b`: if the node `SNode.icmp p w a b` has
value `r` on the values of the first `j` nodes of `ns`, then `a` and `b` have values `x` and `y`
on the values of the whole table (`SVal.eval_bind_ok` at each), and `icmpV` on them gives `r`. -/
theorem SNode.eval_icmp_ok {V : Valuation} {ns : List SNode} {j : Nat} {p : ICmp} {w : Nat}
    {a b : SVal} {r : Val}
    (h : (SNode.icmp p w a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x y, a.eval V (vals V ns) = .ok x ∧ b.eval V (vals V ns) = .ok y ∧
      icmpV V.ctx.prog.layout V.mem p (.int w) x y = .ok r :=
  let ⟨x, hx, h⟩ := SVal.eval_bind_ok h; let ⟨y, hy, h⟩ := SVal.eval_bind_ok h; ⟨x, y, hx, hy, h⟩

/-- **A `select` node with a value has operands with values**, for every valuation `V`, table
`ns`, number `j`, type and operands: if `SNode.select t c a b` has value `r` on the values of the
first `j` nodes of `ns`, then `c`, `a` and `b` have values on the values of the whole table
(`SVal.eval_bind_ok` at each), and `selectV` on them gives `r`. -/
theorem SNode.eval_select_ok {V : Valuation} {ns : List SNode} {j : Nat} {t : Ty}
    {c a b : SVal} {r : Val} (h : (SNode.select t c a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ cv x y, c.eval V (vals V ns) = .ok cv ∧ a.eval V (vals V ns) = .ok x ∧
      b.eval V (vals V ns) = .ok y ∧ selectV t cv x y = .ok r :=
  let ⟨cv, hc, h⟩ := SVal.eval_bind_ok h; let ⟨x, hx, h⟩ := SVal.eval_bind_ok h
  let ⟨y, hy, h⟩ := SVal.eval_bind_ok h; ⟨cv, x, y, hc, hx, hy, h⟩

/-- **Two operands of one key have one value**, along a path whose blocks exit without `phi`s:
for operands `x` and `y` of the last blocks of two prefixes `(l, ds, S) :: ps₁` and
`(l, ds, S) :: ps₂` of the path that `Kernel.keyOf` gives one key, `x`'s value at the entry
valuation and node values of its prefix's last block (`Valuation.lastWith false`) and `y`'s at its
prefix's are both errors or one value (`Except.toOption`): a key `.inl r` is the register `r` of
the path's start (`Kernel.resolve_lastWith`), and a key `.inr (k, v)` is the operand `v` of the
block with `k` blocks before it, one block of the path. On every valuation. -/
theorem Kernel.keyOf_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {x y : SVal} {k : Nat ⊕ (Nat × SVal)}
    (hkx : Kernel.keyOf fuel (((l, ds, S) :: ps₁).map (·.2.2)).reverse x = some k)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) :
    (x.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes)).toOption =
    (y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes)).toOption := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have hr₁ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₁) x
  have hr₂ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₂) y
  unfold Kernel.keyOf at hkx hky
  split at hkx
  · rename_i r₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · rename_i r₂ hres₂
      simp only [hres₂] at hr₂
      cases hkx
      cases hky
      rw [hr₁, hr₂]
    · cases hkx
      cases hky
    · cases hky
  · rename_i ctx₁ v₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · cases hkx
      cases hky
    · rename_i ctx₂ v₂ hres₂
      simp only [hres₂] at hr₂
      obtain ⟨qs₁, hq₁, hc₁, he₁⟩ := hr₁
      obtain ⟨qs₂, hq₂, hc₂, he₂⟩ := hr₂
      cases hkx
      simp only [Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at hky
      obtain ⟨hlen, rfl⟩ := hky
      have hl : qs₂.length = qs₁.length := by
        rw [← hc₁, ← hc₂] at hlen
        simpa using hlen
      have hqs : qs₁ = qs₂ :=
        (List.prefix_of_prefix_length_le (hq₁.trans h₁) (hq₂.trans h₂) hl.ge).eq_of_length hl.symm
      subst hqs
      rw [he₁, he₂]
    · cases hky
  · cases hkx

/-- **A divisor chosen away from 0 is not 0 unless its literal arm is**, along a path
`(l, ds, S) :: ps` whose blocks exit without `phi`s, for every operand `b` of its last block that
`Kernel.divSel` reads with literal arm `k`: if `b`'s value at the entry valuation and node values
of the path's last block is a word `bb` of width `w`, then `bb` is not 0, or `k` is a literal
`.int kw kc` only when `bb` is `kc`'s word. The `select`'s false arm has the value of the
`icmp`'s operand (`Kernel.keyOf_lastWith`), picked when the `icmp eq` with 0 is false; its true
arm is `k`. On every valuation. -/
theorem Kernel.divSel_val {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {b k : SVal}
    (hd : Kernel.divSel fuel (((l, ds, S) :: ps).map (·.2.2)).reverse b = some k)
    {w : Nat} {bb : BitVec w}
    (hb : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w bb)) :
    bb ≠ 0 ∨ ∀ kw kc, k = .int kw kc → bb = BitVec.ofInt w kc := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.divSel at hd
  split at hd
  · rename_i c₁ t c k' x hn₁
    split at hd
    · rename_i c₂ w' y kz hn₂
      split at hd
      · rename_i hk
        obtain ⟨hks, hkey⟩ := hk
        cases hd
        obtain ⟨qs, j, hq, rfl, hv⟩ := Kernel.nodeOf_lastWith hx hn₁ hb
        obtain ⟨cv, xk, xx, hcv, hxk, hxx, hsel⟩ := SNode.eval_select_ok hv
        obtain ⟨qs', j', hq', rfl, hv'⟩ := Kernel.nodeOf_lastWith (hxq hq) hn₂ hcv
        obtain ⟨yv, zv, hyv, hzv, hcmp⟩ := SNode.eval_icmp_ok hv'
        obtain ⟨kx, hkx⟩ := Option.isSome_iff_exists.1 hks
        have hxy := Kernel.keyOf_lastWith (V := V) hx (hq'.trans hq) hq (hkey.trans hkx) hkx
        rw [hyv, hxx] at hxy
        simp only [Except.toOption, Option.some.injEq] at hxy
        subst hxy
        simp only [SVal.eval] at hzv
        cases hzv
        cases yv with
        | bits wy a =>
          simp only [icmpV, lanes2, strict2] at hcmp
          split at hcmp
          · rename_i hw
            subst hw
            cases hcmp
            simp only [selectV, selectV.pick, Val.ofBool, BitVec.cast_eq, ICmp.holds] at hsel
            by_cases hz : (a == BitVec.ofInt kz 0) = true
            · simp only [hz, ↓reduceIte] at hsel
              right
              intro kw kc hkk
              subst hkk
              simp only [SVal.eval] at hxk
              cases hxk
              simp only [pure, Except.pure, Except.ok.injEq] at hsel
              cases hsel
              rfl
            · simp only [hz, Bool.false_eq_true, ↓reduceIte] at hsel
              left
              simp only [pure, Except.pure, Except.ok.injEq] at hsel
              cases hsel
              simpa using hz
          · cases hcmp
        | poison =>
          simp only [icmpV, lanes2, strict2] at hcmp
          cases hcmp
          simp only [selectV, selectV.pick, pure, Except.pure, Except.ok.injEq] at hsel
          cases t <;> simp [fill] at hsel
        | _ => simp [icmpV, lanes2, strict2] at hcmp
      · cases hd
    · cases hd
  · cases hd

/-- **`Kernel.sAbs` bounds a signed word's magnitude**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, width `w`, depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and
operand `v` of its last block that `Kernel.sAbs` bounds by `B`: if `v`'s value at the entry
valuation and node values of the path's last block is a word `r` of width `w`, then `r` read as
signed is at most `B` in absolute value. A constant's word is its own; the global index is thread
`n`'s cell (`Kernel.isGidx_eval`), below `2 ^ 42` (`Kernel.Foot.cell_word`); a `select`'s word is
one of its arms' (`Kernel.selectV_bits`); an `add`'s, an `sdiv`'s and an `ashr`'s by
`Kernel.intBits_add_natAbs`, `Kernel.intBits_sdiv_natAbs` and `Kernel.intBits_ashr_natAbs`. On
every valuation, not only along a run. -/
theorem Kernel.sAbs_le {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Nat} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      ∀ {v : SVal} {B : Nat} {r : BitVec w},
      Kernel.sAbs P fn fuel w d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some B →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w r) →
      r.toInt.natAbs ≤ B := by
  intro d
  induction d with
  | zero => intro l ds S ps hx v B r h; simp [Kernel.sAbs] at h
  | succ d ih =>
    intro l ds S ps hx v B r h hv
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    unfold Kernel.sAbs at h
    split at h
    · cases h
      simp only [SVal.eval] at hv
      cases hv
      exact Nat.le_refl _
    · split at h
      · rename_i hg
        simp only [Bool.and_eq_true, beq_iff_eq] at hg
        obtain ⟨rfl, hg⟩ := hg
        cases h
        have hc := Kernel.isGidx_eval hF hL hn hx hg hP hfn hE hv
        obtain ⟨-, -, h42, -⟩ := Kernel.Foot.cell_word hF hL hn
        cases hc
        have hm : 2 * (BitVec.ofNat 64 (Kernel.cellOf fn L n)).toNat < 2 ^ 64 := by
          rw [BitVec.toNat_ofNat]; omega
        simp only [BitVec.toInt_eq_toNat_cond, BitVec.toNat_ofNat]
        omega
      · split at h
        · rename_i c₁ t cnd x y hnd
          split at h
          · rename_i A B' hA hB
            cases h
            obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
            obtain ⟨cv, xv, yv, -, hxv, hyv, hsel⟩ := SNode.eval_select_ok hv'
            obtain ⟨m, z, -, hpick⟩ := Kernel.selectV_bits hsel
            split at hpick
            · subst hpick
              exact Nat.le_trans (ih (hxq hq) hA hxv) (Nat.le_max_left _ _)
            · subst hpick
              exact Nat.le_trans (ih (hxq hq) hB hyv) (Nat.le_max_right _ _)
          · cases h
        · rename_i c₁ fl w' x y hnd
          split at h
          · rename_i A B' hA hB
            split at h
            · rename_i hlt
              cases h
              obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
              obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
              obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
              obtain ⟨rfl, hle⟩ := Kernel.intBits_add_natAbs hi
              have hA' := ih (hxq hq) hA hax
              have hB' := ih (hxq hq) hB hbx
              exact Nat.le_trans (hle (by omega)) (by omega)
            · cases h
          · cases h
        · rename_i c₁ fl w' x y hnd
          obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
          obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
          obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
          obtain ⟨rfl, hle⟩ := Kernel.intBits_sdiv_natAbs hi
          exact Nat.le_trans hle (ih (hxq hq) h hax)
        · rename_i c₁ fl w' x kw k hnd
          cases h
          obtain ⟨qs, j, hq, -, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
          obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
          obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
          simp only [SVal.eval] at hbx
          cases hbx
          obtain ⟨rfl, hle⟩ := Kernel.intBits_ashr_natAbs hi
          exact hle
        · cases h
/-- **An integer operation `Kernel.binOkAt` accepts gives a value**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of
its launch test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`,
`fn` and thread `n`'s environment, path `(l, ds, S) :: ps` whose blocks exit without `phi`s,
operation `op`, flags `fl`, width `w` and operands `a`, `b` of its last block that
`Kernel.binOkAt` accepts at the path, with words `ba`, `bb` of width `w` as their values at the
path's last block: `intBin` gives a value, a word of width `w` when none of the flags `nuw`,
`nsw`, `exact` and `disjoint` is set. When `Kernel.binOk` accepts `b`, `Kernel.binOk_intBin`;
when `b` is a divisor chosen away from 0, `Kernel.divSel_val` makes it its literal arm, which
`Kernel.binOk` accepts, or a word that is not 0, and the dividend of an `sdiv` or `srem` is then
below `2 ^ (w - 1)` in absolute value read as signed (`Kernel.sAbs_le`), not the smallest word
(`Kernel.intBin_div`). -/
theorem Kernel.binOkAt_intBin {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {op : BinOp} {fl : IntFlags}
    {w : Nat} {a b : SVal}
    (hok : Kernel.binOkAt P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse op w a b = true)
    {ba bb : BitVec w}
    (ha : a.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w ba))
    (hb : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w bb)) :
    ∃ v, intBin w op fl (.bits w ba) (.bits w bb) = .ok v ∧
      (fl.nuw = false → fl.nsw = false → fl.exact = false → fl.disjoint = false →
        ∃ r, v = .bits w r) := by
  unfold Kernel.binOkAt at hok
  rw [Bool.or_eq_true] at hok
  rcases hok with hok | hok
  · refine Kernel.binOk_intBin hok fun k c hbk => ?_
    subst hbk
    simp only [SVal.eval] at hb
    cases hb
    rfl
  · split at hok
    · rename_i k hd
      rw [Bool.and_eq_true] at hok
      obtain ⟨hk, hop⟩ := hok
      rcases Kernel.divSel_val hx hd hb with h0 | hy
      · cases op
        case udiv => exact Kernel.intBin_div (.inl rfl) h0 (by simp)
        case urem => exact Kernel.intBin_div (.inr (.inl rfl)) h0 (by simp)
        case sdiv | srem =>
          simp only at hop
          split at hop
          · rename_i B hB
            have hle := Kernel.sAbs_le hF hL hn hP hfn hE 8 hx hB ha
            have hlt := of_decide_eq_true hop
            refine Kernel.intBin_div (by simp) h0 fun _ h => ?_
            subst h
            rcases Nat.eq_zero_or_pos w with rfl | hw
            · exact h0 (Subsingleton.elim _ _)
            · rw [BitVec.toInt_intMin_of_pos hw, Int.natAbs_neg, Int.natAbs_pow] at hle
              exact absurd hle (Nat.not_le.2 hlt)
          · cases hop
        all_goals simp at hop
      · exact Kernel.binOk_intBin hk hy
    · cases hok

/-- **A defined word of width `w` below a node has a word of width `w` as its value**, for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of its launch test, thread number `n` below the launch's thread count, fuel, valuation
`V` of `P`, `fn` and thread `n`'s environment whose register of each integer parameter of width
`w` in `sc` holds a word of width `w` (the installed arguments: `Kernel.Foot.Pre.scalar_regs`),
depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s, node position `J`, whether
loads are read (`ld`; when it holds, the path's held integer loads below `J` are words,
`Kernel.IntLoadsBelow`) and operand `v` of its last block that `Kernel.wordWith` reads at width
`w`: if `v` has a value on the entry valuation and the values of the first `J` nodes of the
path's last block, it is a word of width `w`: a constant's, the global index's
(`Kernel.isGidx_eval`; in 32 bits, `Kernel.isGidx32_eval`), a special register's
(`Kernel.isSreg_eval`), a parameter's register's (`Kernel.resolve_lastWith`), an integer cast's of a
word (`intCast`), an integer operation's with no flag on two such words (`Kernel.binOkAt_intBin`),
(width 1) an `icmp`'s of two such words (`icmpV`), or a `select`'s on an `i1` word and two such
words (`SNode.eval_select_ok`, `selectV`: the arm bit 0 picks), each node's operands read at the
node's own position (`Kernel.nodeOf_atSelf`), or a held integer load's (`Kernel.loadW_below`). On
every valuation with that premise, not only along a run. -/
theorem Kernel.wordW_evalBelow {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
      {J : Nat},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ld = true → Kernel.IntLoadsBelow fn V l S ps J) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 ((V.lastWith false l S ps).2.2.nodes.take J)) = .ok x →
      ∃ b : BitVec w, x = .bits w b := by
  have hint : ∀ {V' : Valuation} {vs : List (Except Fault Val)} {k : Nat} {i : Int} {x : Val},
      (SVal.int k i).eval V' vs = .ok x → x = .bits k (BitVec.ofInt k i) := by
    intro V' vs k i x hx
    simp only [SVal.eval] at hx
    cases hx
    rfl
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  intro d
  induction d with
  | zero =>
    intro l ds S ps J hx hld v w x h hw
    cases v with
    | int k i =>
      simp only [Kernel.wordWith, Option.some.injEq] at h
      subst h
      exact ⟨_, hint hw⟩
    | _ => simp [Kernel.wordWith] at h
  | succ d ih =>
    intro l ds S ps J hx hld v w x h hw
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    have hldq : ∀ {qs : List (Nat × List Cond × Summary)} {j : Nat}, qs <+: ps →
        (qs = ps → v = .node j) → ld = true → Kernel.IntLoadsBelow fn V l S qs j :=
      fun hq hs h' => (hld h').prefix hq fun e => by
        rw [hs e] at hw; exact Nat.le_of_lt (SVal.node_lt_of_take hw)
    have ht : ∀ {α : Type} (xs : List α) (j : Nat), (xs.take j).take j = xs.take j :=
      fun xs j => by rw [List.take_take, Nat.min_self]
    have hw' := SVal.eval_take_ok hw
    have sreg : ∀ {r : SReg},
        Kernel.isSreg P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v r = true →
        ∃ b : BitVec 32, x = .bits 32 b := by
      intro r hs
      obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.isSreg_eval hs
      obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith hx hnd hw'
      obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
      rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
      cases hnd'
      exact ⟨_, rfl⟩
    unfold Kernel.wordWith at h
    split at h
    · cases h
      exact ⟨_, hint hw⟩
    · split at h
      · rename_i hg
        cases h
        exact ⟨_, Kernel.isGidx_eval hF hL hn hx hg hP hfn hE hw'⟩
      split at h
      · rename_i hg
        cases h
        exact ⟨_, (Kernel.isGidx32_eval hF hL hn hx hg hP hfn hE hw').1⟩
      · split at h
        · rename_i hs
          cases h
          simp only [Bool.or_eq_true] at hs
          rcases hs with (hs | hs) | hs <;> exact sreg hs
        · split at h
          · rename_i r hres
            split at h
            · rename_i q hq
              split at h
              · rename_i hc
                split at h
                · rename_i hpq
                  cases h
                  have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
                  simp only [hres] at hr
                  rw [hw'] at hr
                  obtain ⟨b, hb⟩ := hsc r q w hq hc (by simp [hpq])
                  rw [hb] at hr
                  obtain rfl := Option.some.inj hr
                  exact ⟨b, rfl⟩
                · cases h
              · cases h
            · cases h
          · split at h
            · rename_i ctx₁ op w' a hnd
              split at h
              · rename_i hop
                obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                obtain ⟨y, hay, hyx⟩ := SNode.eval_cast_ok
                  (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                subst hc
                cases ha :
                    Kernel.wordWith P fn fuel sc ld d
                      (((l, ds, S) :: qs).map (·.2.2)).reverse a with
                | none => rw [ha] at h; cases h
                | some wa =>
                  rw [ha] at h
                  simp only [Option.map_some, Option.some.injEq] at h
                  subst h
                  obtain ⟨b', rfl⟩ := ih (hxq hq) (hldq hq hs) ha hay
                  simp only [lanes] at hyx
                  rcases hop with rfl | rfl | rfl <;> simp only [intCast] at hyx <;> cases hyx <;>
                    exact ⟨_, rfl⟩
              · cases h
            · rename_i ctx₁ op fl w' a b hnd
              split at h
              · rename_i hc
                obtain ⟨h1, h2, h3, h4, ha, hb, hok⟩ := hc
                cases h
                obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
                  (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                subst hc
                obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                simp only [lanes2] at hxy
                obtain ⟨v', hv1, hv2⟩ :=
                  Kernel.binOkAt_intBin (fl := fl) hF hL hn hP hfn hE (hxq hq) hok
                    (SVal.eval_take_ok hax) (SVal.eval_take_ok hbx)
                rw [hv1] at hxy
                cases hxy
                exact hv2 h1 h2 h3 h4
              · cases h
            · rename_i ctx₁ p w' a b hnd
              split at h
              · rename_i hc
                obtain ⟨ha, hb⟩ := hc
                cases h
                obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_icmp_ok
                  (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                subst hc
                obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                simp only [icmpV, lanes2, strict2] at hxy
                split at hxy
                · cases hxy
                  exact ⟨_, rfl⟩
                · cases hxy
              · cases h
            · rename_i ctx₁ t c a b hnd
              split at h
              · rename_i wa ha
                split at h
                · rename_i hcb
                  obtain ⟨hcw, hb⟩ := hcb
                  cases h
                  obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                  obtain ⟨xc, xa, xb, hcx, hax, hbx, hxy⟩ := SNode.eval_select_ok
                    (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                  subst hc
                  obtain ⟨bc, rfl⟩ := ih (hxq hq) (hldq hq hs) hcw hcx
                  obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                  obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                  change Except.ok (if bc.getLsbD 0 then _ else _) = _ at hxy
                  cases hxy
                  split <;> exact ⟨_, rfl⟩
                · cases h
              · cases h
            · split at h
              · rename_i hl
                exact Kernel.loadW_below hx (hld hl) h hw
              · cases h

-- `Kernel.wordW_eval` at 86946cd7, with the path's held integer loads words (`Kernel.IntLoads`)
-- and `v`'s value on all the nodes of the path's last block: `Kernel.wordW_evalBelow` at the last
-- block's node count (`List.take_length`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ld = true → Kernel.IntLoads fn V l S ps) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b :=
  fun d {_ _ _ _} hx hld {_ _ _} h hw =>
    Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE d hx hld h (by rwa [List.take_length])

/-- **An operand `Kernel.condAtom` accepts is an `i1` word when it has a value**, for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of its launch test, thread number `n` below the launch's thread count, fuel, valuation
`V` of `P`, `fn` and thread `n`'s environment whose register of each integer parameter of width
`w` in `sc` holds a word of width `w` (`Kernel.Foot.Pre.scalar_regs`),
path `(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `c` of its last block that
`Kernel.condAtom` reads: if `c` has a value at the entry valuation and node values of the path's
last block, it is an `i1` word, neither `poison` nor `undef`: the `icmp`'s of two words of its
width (`Kernel.wordW_evalBelow` at the last block's node count, `icmpV`), or a word of width 1
that `Kernel.wordWith` reads (the constant's among them; `Kernel.wordW_evalBelow`), when the
path's held integer loads are words (`Kernel.IntLoads`). -/
theorem Kernel.condAtom_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal} {w : Val}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b := by
  simp only [Kernel.condAtom, Bool.or_eq_true, beq_iff_eq] at h
  rcases h with h | h
  · split at h
    · rename_i ctx₁ p k a b hnd
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
      obtain ⟨x, y, hax, hby, hxy⟩ := SNode.eval_icmp_ok hv
      subst hc
      have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))
      obtain ⟨b₁, rfl⟩ := Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hxq
        (fun _ => hld.prefix hq) h.1 (by rwa [List.take_length])
      obtain ⟨b₂, rfl⟩ := Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hxq
        (fun _ => hld.prefix hq) h.2 (by rwa [List.take_length])
      simp only [icmpV, lanes2, strict2] at hxy
      split at hxy
      · cases hxy
        exact ⟨_, rfl⟩
      · cases hxy
    · cases h
  · exact Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hx (fun _ => hld) h
      (by rwa [List.take_length])

/-- **A condition `Kernel.condDef` accepts is an `i1` word when it has a value**, under the
premises of `Kernel.condAtom_eval`, for every condition `c` of the path's last block that
`Kernel.condDef` reads as defined: if `c` has a value at the entry valuation and node values of the
path's last block, it is an `i1` word, neither `poison` nor `undef`: one `Kernel.condAtom` reads
(`Kernel.condAtom_eval`), or a `select` of three of them, whose condition, an `i1` word, picks one
of its arms, each an `i1` word (`selectV`), so the branch on it (`exec`'s `condBr`) is no
undefined behavior and no unsupported construct. -/
theorem Kernel.condDef_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal} {w : Val}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b := by
  simp only [Kernel.condDef, Bool.or_eq_true] at h
  rcases h with h | h
  · exact Kernel.condAtom_eval hF hL hn hsc hP hfn hE hx hld h hw
  · split at h
    · rename_i ctx₁ t x a b hnd
      simp only [Bool.and_eq_true] at h
      obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
      subst hc
      have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))
      simp only [SNode.eval] at hv
      cases hcx : x.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
      | error e => rw [hcx] at hv; cases hv
      | ok xv =>
        cases ha : a.eval (V.lastWith false l S qs).1
            (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
        | error e => rw [hcx, ha] at hv; cases hv
        | ok av =>
          cases hb : b.eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
          | error e => rw [hcx, ha, hb] at hv; cases hv
          | ok bv =>
            rw [hcx, ha, hb] at hv
            obtain ⟨y, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.1.1 (SVal.eval_take_ok hcx)
            obtain ⟨ya, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.1.2 (SVal.eval_take_ok ha)
            obtain ⟨yb, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.2 (SVal.eval_take_ok hb)
            have hs : (Except.ok (if y.getLsbD 0 then Val.bits 1 ya else .bits 1 yb) :
                Except Fault Val) = .ok w := hv
            cases hl : y.getLsbD 0
            · simp only [hl, Bool.false_eq_true, ↓reduceIte, Except.ok.injEq] at hs
              exact ⟨yb, hs.symm⟩
            · simp only [hl, ↓reduceIte, Except.ok.injEq] at hs
              exact ⟨ya, hs.symm⟩
    · cases h

section

variable {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)

include hF hL hn hsc hP hfn hE

/-- **`Kernel.wordW_evalBelow` with no load read**, for every program, kernel and footprint of
`Kernel.wordW_evalBelow`'s premises, at `ld` false (`Kernel.wordW`, which reads no load), with no
premise on the loads, on all the nodes of the path's last block: an operand `Kernel.wordW` reads
at width `w` is a word of width `w` when it has a value there. The form for a caller that reads
no load. -/
theorem Kernel.wordW_eval_free :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordW P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b := by
  intro d l ds S ps hx v w x h hw
  exact Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE d hx (fun h => absurd h Bool.false_ne_true)
    h (by rwa [List.take_length])

/-- **`Kernel.condAtom_eval` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condAtom_eval`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condAtom` accepts is an `i1` word when it has a
value. The form for a caller without integer loads. -/
theorem Kernel.condAtom_eval_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal} {w : Val}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b :=
  Kernel.condAtom_eval hF hL hn hsc hP hfn hE hx (Kernel.IntLoads.of_free hS hps) h hw

/-- **`Kernel.condDef_eval` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condDef_eval`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condDef` accepts is an `i1` word when it has a
value. The form for a caller without integer loads. -/
theorem Kernel.condDef_eval_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal} {w : Val}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b :=
  Kernel.condDef_eval hF hL hn hsc hP hfn hE hx (Kernel.IntLoads.of_free hS hps) h hw

end

/-- **An integer node `Kernel.total` accepts evaluates on words of its width**, for every
valuation `V`, node values `vs`, width `w` and operands `a`, `b` whose values are words `x`, `y`
of width `w` (`Kernel.wordW_eval_free` gives it of each operand `Kernel.wordW` reads at `w` that
has a value): an integer operation with any flags whose divisor or shift amount `b` `Kernel.binOk`
accepts has a value (so the obligation `.ok` of the node holds: no division by 0); an `icmp` of
them has an `i1` word as its value (a branch on it is defined); and a `trunc`, `zext` or `sext`
of `a` to `w'` bits has a word of width `w'`. That the operands have values is not here: each is
a constant, a register of the block's entry valuation, or an earlier node (`Kernel.ordered`),
whose own obligation `.ok` the block's summary holds. -/
theorem Kernel.total_eval {V : Valuation} {vs : List (Except Fault Val)} {w : Nat} {a b : SVal}
    {x y : BitVec w} (ha : a.eval V vs = .ok (.bits w x)) (hb : b.eval V vs = .ok (.bits w y)) :
    (∀ op fl, Kernel.binOk op w b = true → ∃ v, (SNode.bin op fl w a b).eval V vs = .ok v) ∧
    (∀ p, ∃ c, (SNode.icmp p w a b).eval V vs = .ok (.bits 1 c)) ∧
    (∀ op w', op = .trunc ∨ op = .zext ∨ op = .sext →
      ∃ c, (SNode.cast op w' a).eval V vs = .ok (.bits w' c)) := by
  refine ⟨fun op fl hok => ?_, fun p => ?_, fun op w' hop => ?_⟩
  · have hy : ∀ k c, b = .int k c → y = BitVec.ofInt w c := by
      intro k c hbk
      subst hbk
      simp only [SVal.eval] at hb
      cases hb
      rfl
    obtain ⟨v, hv, -⟩ := Kernel.binOk_intBin (fl := fl) (a := x) hok hy
    exact ⟨v, by simp only [SNode.eval, ha, hb, lanes2]; exact hv⟩
  · simp [SNode.eval, ha, hb, bind, Except.bind, icmpV, lanes2, strict2, Val.ofBool, pure,
      Except.pure]
  · simp only [SNode.eval, ha, lanes]
    rcases hop with rfl | rfl | rfl <;> exact ⟨_, rfl⟩

/-- **The kinds of node whose value `Kernel.total_step` gives from its operands' values**: an
integer operation, an `icmp`, a cast, a call (`Kernel.total` accepts one of a special register,
`Kernel.isSreg`), a float literal and a constant (`SNode.constAt`). The other kinds that
`Kernel.total` accepts are not: a `getelementptr`'s value is its base's and index's
(`Kernel.Foot.Pre.gep_node`), a `load` and an `extractvalue` of a `load` read memory (the block's
`.mem` obligation does not check a load's access: `Kernel.Foot.ElemAt.load`,
`Kernel.copyLoad_start`), and a float operation's value is `Kernel.floatV_val`'s
(MojoProof/Kernels/FootHold.lean), on its loads' words. -/
def Kernel.stepKind : SNode → Bool
  | .bin .. | .icmp .. | .cast .. | .call .. | .flit .. | .constAt .. => true
  | _ => false

/-- **The step of the induction over a block's nodes**: under the premises of
`Kernel.wordW_evalBelow` (a footprint `F` of the paths, a launch `L` it accepts, a thread number `n`
below the thread count, a valuation `V` of the program, the kernel and thread `n`'s environment
whose register of each integer scalar parameter holds a word of its width), for every path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and node `j` of its last block's table of a
kind `Kernel.stepKind` takes that `Kernel.total` accepts: if each operand of the node
(`Kernel.totalOps`) has a value at the last block's entry valuation and node values
(`Valuation.lastWith false`, `vals`), the node has one there. An integer operation, `icmp` or
cast: `Kernel.wordW_eval_free` makes each operand a word of its width, `Kernel.binOkAt_intBin` and
`Kernel.total_eval` evaluate the node; a special register's call has its register's word
(`Kernel.isSreg_eval`, at the valid launch `Kernel.Foot.launch_valid` gives); a float literal,
the literal's value; a constant, `zeroinitializer` of a type `Kernel.zeroTy` accepts
(`Kernel.zeroTy_zero`), `undef` or `poison` filled at its type. -/
theorem Kernel.total_step {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd) (hk : Kernel.stepKind nd = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, nd.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v := by
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
  have hnd : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) =
      some ((((l, ds, S) :: ps).map (·.2.2)).reverse, nd) := by
    rw [hpre]
    cases fuel <;> simp [Kernel.nodeOf, Kernel.resolve, hj]
  have hw : ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordW P fn fuel sc 8 (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b :=
    fun h1 h2 => Kernel.wordW_eval_free hF hL hn hsc hP hfn hE 8 hx h1 h2
  obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S ps
  unfold Kernel.total at ht
  rw [hnd] at ht
  cases nd with
  | bin op fl w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at ht
    obtain ⟨⟨ha, hb⟩, hok⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨xb, hxb⟩ := hops b (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨bb, rfl⟩ := hw hb hxb
    obtain ⟨v, hv, -⟩ := Kernel.binOkAt_intBin (fl := fl) hF hL hn hP hfn hE hx hok hxa hxb
    exact ⟨v, by simp only [SNode.eval, hxa, hxb, lanes2]; exact hv⟩
  | icmp p w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at ht
    obtain ⟨ha, hb⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨xb, hxb⟩ := hops b (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨bb, rfl⟩ := hw hb hxb
    obtain ⟨c, hc⟩ := (Kernel.total_eval hxa hxb).2.1 p
    exact ⟨_, hc⟩
  | cast op w a =>
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, Option.isSome_iff_exists] at ht
    obtain ⟨hop, w₀, ha⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨c, hc⟩ := (Kernel.total_eval hxa hxa).2.2 op w (by simpa only [or_assoc] using hop)
    exact ⟨_, hc⟩
  | call lbl pc =>
    obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
    simp only [Bool.or_eq_true] at ht
    obtain ⟨r, hs⟩ : ∃ r, Kernel.isSreg P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse
        (.node j) r = true := by
      rcases ht with (h | h) | h <;> exact ⟨_, h⟩
    obtain ⟨c', lbl', pc', hn', hev⟩ := Kernel.isSreg_eval hs
    rw [hnd] at hn'
    cases hn'
    exact ⟨_, hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)⟩
  | flit ft lit =>
    simp only [SNode.eval]
    cases h : floatLit ft lit with
    | ok v => exact ⟨v, rfl⟩
    | error e => simp [h] at ht
  | constAt lbl pc i =>
    have hf : (V.lastWith false l S ps).1.fn = fn := k2.trans hfn
    simp only [Kernel.constAt] at ht
    simp only [SNode.eval, SNode.evalMore, Valuation.stmt, hf]
    rcases hst : fn.stmtAt lbl pc with _ | st
    · simp [hst] at ht
    · rcases hop : st.inst.operands[i]? with _ | ⟨t, x⟩
      · simp [hst, hop] at ht
      · cases x
        all_goals simp only [hst, hop] at ht ⊢
        all_goals first
          | exact absurd ht Bool.false_ne_true
          | exact ⟨_, rfl⟩
          | obtain ⟨v, hv⟩ := Option.isSome_iff_exists.1 (Kernel.zeroTy_zero
                (V.lastWith false l S ps).1.ctx.prog.layout ht)
            rw [hv]; exact ⟨v, rfl⟩
  | _ => simp [Kernel.stepKind] at hk

-- `Kernel.total_step` at 885abe4a: the integer operations, `icmp`s and casts.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, nd.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v :=
  Kernel.total_step hF hL hn hsc hP hfn hE hx hj (by
    rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl) ht hops

/-- **The induction over a block's nodes**: under the premises of `Kernel.total_step`, for every
path `(l, ds, S) :: ps` whose blocks exit without `phi`s and whose last block's nodes read only
nodes before them (`Kernel.ordered`), and every list `J` of node numbers of its last block, each
of a kind `Kernel.stepKind` takes, accepted by `Kernel.total`, and each of whose operands
(`Kernel.totalOps`) is a node of `J` or has a value at the last block's entry valuation and node
values: every node of `J` has its value in the block's node values (`vals`). By strong induction
on the node's number: a node operand is before the node (`Kernel.ordered_lt`, through
`Kernel.totalOps_sublist`), `Kernel.total_step` gives the node's value, and it is the node's entry
(`Kernel.vals_ordered`). `J` needs only the nodes the operands reach, not every node before. -/
theorem Kernel.total_vals {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true) {J : List Nat}
    (hJ : ∀ k ∈ J, ∃ nd, (V.lastWith false l S ps).2.2.nodes[k]? = some nd ∧
      Kernel.stepKind nd = true ∧
      Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node k) = true ∧
      ∀ y ∈ Kernel.totalOps nd, (∃ k' ∈ J, y = .node k') ∨ ∃ v, y.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∀ k ∈ J, ∃ v, (vals (V.lastWith false l S ps).1
      (V.lastWith false l S ps).2.2.nodes)[k]? = some (.ok v) := by
  intro k
  induction k using Nat.strong_induction_on with
  | _ k ih =>
    intro hk
    obtain ⟨nd, hj, hs, ht, hops⟩ := hJ k hk
    obtain ⟨v, hv⟩ := Kernel.total_step hF hL hn hsc hP hfn hE hx hj hs ht fun y hy => by
      rcases hops y hy with ⟨k', hk', rfl⟩ | h
      · obtain ⟨v, hv⟩ :=
          ih k' (Kernel.ordered_lt hord hj ((Kernel.totalOps_sublist nd).subset hy)) hk'
        exact ⟨v, SVal.eval_node hv⟩
      · exact h
    exact ⟨v, (Kernel.vals_ordered hord hj).trans (congrArg some hv)⟩

-- `Kernel.total_step_vals` at 885abe4a (deleted, `Kernel.total_vals` at `J = [j]`): node `j`, an
-- integer one, with its value when its operands have theirs.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? =
      some (.ok v) :=
  Kernel.total_vals hF hL hn hsc hP hfn hE hx hord (J := [j]) (fun k hk' => by
    rw [List.mem_singleton] at hk'
    subst hk'
    refine ⟨nd, hj, ?_, ht, fun y hy => .inr (hops y hy)⟩
    rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl) j
    List.mem_cons_self

-- `Kernel.total_step_vals` at fea1c6ff (`Kernel.refs` renamed `Kernel.totalOps`): every node
-- before `j` with a value, and the operands that are no node with values.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true)
    (hprev : ∀ k < j, ∃ v, (vals (V.lastWith false l S ps).1
      (V.lastWith false l S ps).2.2.nodes)[k]? = some (.ok v))
    (hreg : ∀ y ∈ Kernel.totalOps nd, (∀ k, y ≠ .node k) → ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? =
      some (.ok v) :=
  Kernel.total_vals hF hL hn hsc hP hfn hE hx hord (J := [j]) (fun k hk' => by
    rw [List.mem_singleton] at hk'
    subst hk'
    refine ⟨nd, hj, ?_, ht, fun y hy => .inr ?_⟩
    · rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl
    cases y with
    | node k =>
      obtain ⟨v, hv⟩ :=
        hprev k (Kernel.ordered_lt hord hj ((Kernel.totalOps_sublist nd).subset hy))
      exact ⟨v, SVal.eval_node hv⟩
    | _ => exact hreg _ hy (by simp)) j List.mem_cons_self

/-- **A load of a struct with a first field gives an aggregate with a first field**, for every
layout, memory, thread, address space, pair of a first field's type and the rest, pointer and
alignment: a `Mem.load` at `.struct (t :: ts)` that succeeds gives `.agg (x :: xs)`
(`Layout.decode`'s struct case, `Layout.decodeFields`). -/
theorem _root_.MojoProof.Sem.Mem.load_struct {l : Layout} {m : Mem} {w : Who} {a : Nat} {t : Ty}
    {ts : List Ty} {p : Ptr} {al : Option Nat} {u : Val}
    (h : m.load l w a (.struct (t :: ts)) p al = .ok u) : ∃ x xs, u = .agg (x :: xs) := by
  unfold Mem.load at h
  cases hc : m.check l w a p (l.stored (.struct (t :: ts))) al with
  | error e => simp [hc, bind, Except.bind] at h
  | ok bo =>
    obtain ⟨b, o⟩ := bo
    cases hd : l.decode (.struct (t :: ts)) (b.read o (l.stored (.struct (t :: ts)))) with
    | none => simp [hc, hd, bind, Except.bind, throw, throwThe, MonadExceptOf.throw] at h
    | some v =>
      simp only [hc, hd, bind, Except.bind, pure, Except.pure, Except.ok.injEq] at h
      subst h
      simp only [Layout.decode, Option.map_eq_some_iff] at hd
      obtain ⟨ys, hys, rfl⟩ := hd
      simp only [Layout.decodeFields] at hys
      obtain ⟨x, -, hx⟩ := Option.bind_eq_some_iff.1 hys
      obtain ⟨xs, -, hxs⟩ := Option.bind_eq_some_iff.1 hx
      cases hxs
      exact ⟨x, xs, rfl⟩

/-- **The value lemma of an `extractvalue` at index 0 of a struct load**, for every valuation,
node values, operands `a` and `p`, and statement `pc` of block `lbl` that loads a struct with a
first field (the `extractvalue`s `Kernel.total` accepts): when the load node of that statement
through `p` evaluates to `v` and `a` evaluates to `v` too, `v` is an aggregate with a first field
and `SNode.extract [0] a` evaluates to that field (`Mem.load_struct`). -/
theorem SNode.extract_load {V : Valuation} {vs : List (Except Fault Val)} {a p : SVal}
    {lbl pc : Nat} {d : Option Nat} {vol : Bool} {t : Ty} {ts : List Ty} {sp : Nat} {o : Value}
    {al : Option Nat} {md : List (String × Nat)} {v : Val}
    (hs : V.stmt lbl pc = some ⟨d, .load vol (.struct (t :: ts)) ⟨.ptr sp, o⟩ al, md⟩)
    (hl : (SNode.load lbl pc p).eval V vs = .ok v) (ha : a.eval V vs = .ok v) :
    ∃ x xs, v = .agg (x :: xs) ∧ (SNode.extract [0] a).eval V vs = .ok x := by
  simp only [SNode.eval, hs] at hl
  cases hp : p.eval V vs with
  | error e => simp [hp, bind, Except.bind] at hl
  | ok y =>
    cases hq : y.addr? with
    | error e => simp [hp, hq, bind, Except.bind] at hl
    | ok q =>
      cases hm : V.mem.load V.ctx.prog.layout V.ctx.who sp (.struct (t :: ts)) q
          (some (V.ctx.prog.layout.alignOf al (.struct (t :: ts)))) with
      | error e => simp [hp, hq, hm, bind, Except.bind] at hl
      | ok u =>
        have hu : u = v := by
          simp only [hp, hq, hm, bind, Except.bind, Bool.cond_eq_ite] at hl
          split at hl
          · cases hl
          · simpa [pure, Except.pure] using hl
        subst hu
        obtain ⟨x, xs, rfl⟩ := Mem.load_struct hm
        exact ⟨x, xs, rfl, by simp [SNode.eval, ha, bind, Except.bind, extractV, pure, Except.pure]⟩

/-- **A load's effect applies when its node evaluates**, for every valuation, node values,
statement, pointer operand `p` and memory: when the load node of statement `pc` of block `lbl`
through `p` has a value, the load effect (the access it logs, `SEff.apply`) succeeds on every
memory (`SEff.apply_load`: the pointer evaluates to a pointer). -/
theorem SEff.apply_of_load {V : Valuation} {vs : List (Except Fault Val)} {lbl pc : Nat}
    {p : SVal} {v : Val} (h : (SNode.load lbl pc p).eval V vs = .ok v) (m : Mem) :
    ∃ m', (SEff.load lbl pc p).apply V vs m = .ok m' := by
  simp only [SNode.eval] at h
  split at h
  · rename_i heq
    cases hp : p.eval V vs with
    | error e => simp [hp, bind, Except.bind] at h
    | ok y =>
      cases y with
      | ptr q => exact ⟨_, SEff.apply_load heq hp⟩
      | _ => simp [hp, bind, Except.bind, Val.addr?, throw, throwThe, MonadExceptOf.throw] at h
  · cases h

/-- **A run of loads whose nodes evaluate succeeds**, for every valuation, node values, list of
effects and memory: when each effect is a load whose node has a value, applying them in turn
from `m` (`SEff.run` from `V.mem`, the obligation `Cond.mem` of a block whose effects are
loads) succeeds (`SEff.apply_of_load`, by induction on the list). -/
theorem SEff.run_loads {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ e ∈ es, ∃ lbl pc p v, e = .load lbl pc p ∧
      (SNode.load lbl pc p).eval V vs = .ok v) →
      ∀ m, ∃ m', es.foldlM (SEff.apply V vs) m = .ok m'
  | [], _, m => ⟨m, rfl⟩
  | e :: es, h, m => by
    obtain ⟨lbl, pc, p, v, rfl, hv⟩ := h e List.mem_cons_self
    obtain ⟨m₁, h₁⟩ := SEff.apply_of_load hv m
    obtain ⟨m', h'⟩ := SEff.run_loads (fun e he => h e (List.mem_cons_of_mem _ he)) m₁
    exact ⟨m', by simp [List.foldlM_cons, h₁, bind, Except.bind, h']⟩

/-- **A store of data bytes keeps every block's data bytes**, for every layout `l`, memories `m`
and `m'`, thread `w`, address space `a`, type `t`, value `v`, pointer `p`, alignment and atomic
operation: if every byte of `l.encode t v` is a byte of data (`.byte`) and `m.store` gives `m'`,
then for every block `c` and size whose first `size` bytes are data in `m` (`Mem.DataBytes`), they
are data in `m'` (the stored bytes and the others, unchanged). -/
theorem _root_.MojoProof.Sem.Mem.store_dataBytes {l : Layout} {m m' : Mem} {w : Who} {a : Nat}
    {t : Ty} {v : Val} {p : Ptr} {al : Option Nat} {op : Option RmwOp}
    (hd : ∀ bs, l.encode t v = some bs → ∀ b ∈ bs, ∃ x, b = .byte x)
    (h : m.store l w a t v p al op = .ok m') {c size : Nat} (hm : m.DataBytes c size) :
    m'.DataBytes c size := by
  simp only [Mem.store] at h
  cases he : l.encode t v with
  | none => simp [he] at h
  | some bs =>
    simp only [he, bind, Except.bind] at h
    cases hw : m.write l w a p bs al with
    | error e => simp [hw] at h
    | ok m₁ =>
      simp only [hw, pure, Except.pure, Except.ok.injEq] at h
      subst h
      simp only [Mem.write, bind, Except.bind] at hw
      cases hc : m.check l w a p bs.length al with
      | error e => simp [hc] at hw
      | ok bo =>
        obtain ⟨b, o⟩ := bo
        simp only [hc] at hw
        split at hw
        · cases hw
        · simp only [pure, Except.pure, Except.ok.injEq] at hw
          subst hw
          obtain ⟨hb, -⟩ := Mem.check_inv hc
          obtain ⟨blk, hblk, hdat⟩ := hm
          simp only [Mem.DataBytes, Mem.log, Mem.set]
          by_cases hcp : c = p.block
          · subst hcp
            rw [hb] at hblk
            cases hblk
            refine ⟨b.put o bs, by simp, fun i hi => ?_⟩
            simp only [Block.put]
            by_cases hio : o ≤ i ∧ i < o + bs.length
            · have hmem : bs.getD (i - o) .poison ∈ bs := by
                rw [List.getD_eq_getElem _ _ (by obtain ⟨h1, h2⟩ := hio; omega)]
                exact List.getElem_mem _
              obtain ⟨x, hx⟩ := hd bs he _ hmem
              simp only [hio, and_self, ↓reduceIte, hx]
            · simp only [hio, ↓reduceIte]
              exact hdat i hi
          · exact ⟨blk, by simp [hcp, hblk], hdat⟩

/-- **A word stored at an integer or float type is stored as data bytes**, for every layout `l`,
type `t` an integer or float type, value `v` a word (`.bits`) and bytes `bs` that
`l.encode t v` gives: each byte of `bs` is a byte of data (`leBytes`). So a store of such a
value keeps the data bytes (`Mem.store_dataBytes`). -/
theorem Kernel.encode_word_data {l : Layout} {t : Ty} {v : Val} {bs : List MemByte}
    (ht : (∃ k, t = .int k) ∨ ∃ f, t = .fp f) (hv : ∃ k b, v = .bits k b)
    (h : l.encode t v = some bs) : ∀ x ∈ bs, ∃ y, x = .byte y := by
  obtain ⟨k, b, rfl⟩ := hv
  rcases ht with ⟨k', rfl⟩ | ⟨f, rfl⟩
  · simp only [Layout.encode] at h
    split at h
    · cases h
      intro x hx
      simp only [leBytes, List.mem_map, List.mem_range] at hx
      obtain ⟨i, -, rfl⟩ := hx
      exact ⟨_, rfl⟩
    · cases h
  · simp only [Layout.encode] at h
    split at h
    · cases h
      intro x hx
      simp only [leBytes, List.mem_map, List.mem_range] at hx
      obtain ⟨i, -, rfl⟩ := hx
      exact ⟨_, rfl⟩
    · cases h

/-- **Copies of a value that encodes encode**, for every layout `l`, type `t`, value `z` that
`l.encode t` encodes, stride `st` and count `n`: `l.encodeAll t` encodes `n` copies of `z`. -/
theorem _root_.MojoProof.Sem.Layout.encodeAll_replicate {l : Layout} {t : Ty} {z : Val}
    (h : (l.encode t z).isSome = true) (st : Nat) :
    ∀ n, (l.encodeAll t (List.replicate n z) st).isSome = true
  | 0 => by simp [Layout.encodeAll]
  | n + 1 => by
    obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 h
    obtain ⟨bs, hbs⟩ := Option.isSome_iff_exists.1
      (MojoProof.Sem.Layout.encodeAll_replicate h st n)
    simp [List.replicate_succ, Layout.encodeAll, hb, hbs]

/-- **The zero of a type the layout stores encodes at it**, for every layout `l` and type `t`
that `Kernel.zeroTy` accepts (an integer, float or pointer type, or a vector or an array of one)
and `l` stores (`Layout.encodes`): `l.zero t` gives a value that `l.encode t` encodes. -/
theorem Kernel.zero_encode (l : Layout) {t : Ty} (hz : Kernel.zeroTy t = true)
    (he : l.encodes t = true) : ((l.zero t).bind (l.encode t)).isSome = true := by
  have hs : ∀ s : Ty, s.scalar = true →
      ∃ z, l.zero s = some z ∧ (l.encode s z).isSome = true := by
    intro s hs
    match s, hs with
    | .int w, _ => exact ⟨.bits w 0, by simp [Layout.zero], by simp [Layout.encode]⟩
    | .fp f, _ => exact ⟨.bits f.fmt.bitWidth 0, by simp [Layout.zero], by simp [Layout.encode]⟩
    | .ptr _, _ => exact ⟨.ptr ⟨0, 0⟩, by simp [Layout.zero], by simp [Layout.encode]⟩
  match t, hz with
  | .int _, _ | .fp _, _ | .ptr _, _ => simp [Layout.zero, Layout.encode]
  | .vec n s, h =>
    have hsc : s.scalar = true := by cases s <;> simp_all [Kernel.zeroTy, Ty.scalar]
    obtain ⟨z, hz', hze⟩ := hs s hsc
    simp only [Layout.encodes, Bool.and_eq_true, beq_iff_eq] at he
    simp [Layout.zero, hz', Layout.encode, he, Layout.encodeAll_replicate hze]
  | .arr n s, h =>
    have hsc : s.scalar = true := by cases s <;> simp_all [Kernel.zeroTy, Ty.scalar]
    obtain ⟨z, hz', hze⟩ := hs s hsc
    simp [Layout.zero, hz', Layout.encode, Layout.encodeAll_replicate hze]

/-- **A zero `Kernel.zeroAt` accepts encodes at the store's type**, for every program `P`, kernel
`fn`, type `t` and operand `i` of statement `pc` of block `lbl` that `Kernel.zeroAt P fn t`
accepts: the operand is `zeroinitializer` of `t`, and the value `Layout.zero` gives `t` at `P`'s
layout encodes at `t` (`Kernel.zero_encode`). -/
theorem Kernel.zeroAt_encode {P : Program} {fn : Func} {t : Ty} {lbl pc i : Nat}
    (h : Kernel.zeroAt P fn t lbl pc i = true) :
    ∃ st, fn.stmtAt lbl pc = some st ∧ st.inst.operands[i]? = some ⟨t, .zero⟩ ∧
      ((P.layout.zero t).bind (P.layout.encode t)).isSome = true := by
  unfold Kernel.zeroAt at h
  rcases hst : fn.stmtAt lbl pc with _ | st
  · simp [hst] at h
  · rcases hop : st.inst.operands[i]? with _ | ⟨t', x⟩
    · simp [hst, hop] at h
    · cases x
      all_goals simp only [hst, hop, Bool.and_eq_true, decide_eq_true_eq] at h
      all_goals first
        | exact absurd h Bool.false_ne_true
        | obtain ⟨⟨rfl, hz⟩, he⟩ := h
          exact ⟨st, rfl, hop, Kernel.zero_encode _ hz he⟩

-- The deleted `Kernel.slt_sext_lt` had this statement: `Kernel.cmp_lt` at `slt` taken as true,
-- the count's word its sign extension (`Kernel.countParam_val`'s `sext` case).
example {w n : Nat} (cv : BitVec w) (hn : n < 2 ^ 63) (hc : cv.toNat < 2 ^ (w - 1))
    (h : (BitVec.ofNat 64 n).slt (cv.signExtend 64) = true) : n < cv.toNat := by
  have hm : cv.msb = false := by
    rw [BitVec.msb_eq_false_iff_two_mul_lt]
    cases w with
    | zero => simp at hc; omega
    | succ w =>
      rw [Nat.add_sub_cancel] at hc
      rw [Nat.pow_succ]
      omega
  refine Kernel.cmp_lt (p := .slt) (pol := true) (.inl rfl) hn ?_ h
  rw [BitVec.signExtend_eq_setWidth_of_msb_false hm, BitVec.toNat_setWidth]
  exact Nat.mod_le _ _

/-- **`Val.ofBool` is injective**: for every booleans `a` and `b`, `Val.ofBool a = Val.ofBool b`
gives `a = b`. -/
theorem Kernel.ofBool_inj {a b : Bool} (h : Val.ofBool a = Val.ofBool b) : a = b := by
  cases a <;> cases b <;> simp_all [Val.ofBool]

/-- **A parameter's word along a path**, for every kernel `fn`, fuel, valuation `V` and path
`(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `v` of its last block that
`Kernel.paramWord` reads as the word parameter `q` of width `w`, if in `V` the registers naming
`q` (`Kernel.paramOf`) hold the word `cv` of `w` bits and `v` has value `u` at the entry
valuation and node values of the last block, `u` is that word (`Kernel.resolve_lastWith`). -/
theorem Kernel.paramWord_val {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {q w : Nat}
    (h : Kernel.paramWord fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    {u : Val} (hu : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    u = .bits w cv := by
  unfold Kernel.paramWord at h
  split at h
  · rename_i r hres
    have hm := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
    simp only [hres] at hm
    rw [hu] at hm
    obtain ⟨q', hq', hqw⟩ := Option.bind_eq_some_iff.1 h
    split at hqw
    · rename_i a₀ a₁ w' hpq
      simp only [Option.some.injEq, Prod.mk.injEq] at hqw
      obtain ⟨rfl, rfl⟩ := hqw
      have hreg := hr r hq'
      simp only [Except.toOption] at hm
      rw [hreg] at hm
      cases hm
      rfl
    · cases hqw
  · cases h

/-- **A count operand's word is its parameter's**, for every kernel `fn`, fuel, valuation `V`
and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `b` of its last block
that `Kernel.countParam` reads at width `w₀` as the word parameter `q` of width `w`, if in `V` the
registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits below `2 ^ (w - 1)` and `b`
has value `u` at the entry valuation and node values of the last block, `u` is `cv` set to `w₀`
bits (`BitVec.setWidth`): `cv` itself (`w = w₀`), or its `zext` or `sext` to `w₀` bits, which
`cv` below the sign bit makes its `setWidth` (`Kernel.paramWord_val`, `SNode.eval_cast_ok`). -/
theorem Kernel.countParam_eq {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {w₀ : Nat} {b : SVal}
    {q w : Nat}
    (h : Kernel.countParam fn fuel w₀ (((l, ds, S) :: ps).map (·.2.2)).reverse b = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) {u : Val}
    (hu : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    u = .bits w₀ (cv.setWidth w₀) := by
  unfold Kernel.countParam at h
  split at h
  · rename_i ctx₂ op w₁ n hnd
    split_ifs at h with hc
    obtain ⟨hop, rfl⟩ := hc
    obtain ⟨qs, j, hq, hc₂, hv⟩ := Kernel.nodeOf_lastWith hx hnd hu
    obtain ⟨x, hnx, hcast⟩ := SNode.eval_cast_ok hv
    subst hc₂
    have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b' hb' =>
      hx b' (by
        rcases List.mem_cons.1 hb' with h' | h'
        · exact h' ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h'))
    have hxv := Kernel.paramWord_val hxq h hr hnx
    subst hxv
    simp only [lanes, intCast] at hcast
    rcases hop with rfl | rfl
    · have hm : cv.msb = false := by
        rw [BitVec.msb_eq_false_iff_two_mul_lt]
        cases w with
        | zero => simp at hb; omega
        | succ w =>
          rw [Nat.add_sub_cancel] at hb
          rw [Nat.pow_succ]
          omega
      simp only [pure, Except.pure, Except.ok.injEq] at hcast
      subst hcast
      rw [BitVec.signExtend_eq_setWidth_of_msb_false hm]
    · simp only [pure, Except.pure, Except.ok.injEq] at hcast
      subst hcast
      rfl
  · obtain ⟨hpw, hw⟩ := Option.filter_eq_some_iff.1 h
    simp only [decide_eq_true_eq] at hw
    subst hw
    rw [BitVec.setWidth_eq]
    exact Kernel.paramWord_val hx hpw hr hu

/-- **A count operand's word is at most its parameter's**, for every kernel, fuel, valuation and
path as in `Kernel.countParam_eq`: the operand's value is a word of `w₀` bits whose unsigned value
is at most `cv`'s (its `setWidth`, `Kernel.countParam_eq`). -/
theorem Kernel.countParam_val {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {w₀ : Nat} {b : SVal}
    {q w : Nat}
    (h : Kernel.countParam fn fuel w₀ (((l, ds, S) :: ps).map (·.2.2)).reverse b = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) {u : Val}
    (hu : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    ∃ b' : BitVec w₀, u = .bits w₀ b' ∧ b'.toNat ≤ cv.toNat :=
  ⟨_, Kernel.countParam_eq hx h hr hb hu, by rw [BitVec.toNat_setWidth]; exact Nat.mod_le _ _⟩

/-- **The blocks of a shorter path exit without `phi`s**, for every block `(l, ds, S)` and lists
of blocks `ps` and `qs`: if the blocks of `(l, ds, S) :: ps` exit without `phi`s and `qs` is a
prefix of `ps`, so do those of `(l, ds, S) :: qs`. -/
theorem Kernel.noPhi_prefix {l : Nat} {ds : List Cond} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) (hq : qs <+: ps) :
    ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
  hx b (by
    rcases List.mem_cons.1 hb with h | h
    · exact h ▸ List.mem_cons_self
    · exact List.mem_cons_of_mem _ (hq.subset h))

/-- **A guard bounds the value its operand has by its count**, for every kernel `fn`, fuel,
valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and number `m`: for an
operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` of key `k` (`Kernel.keyOf`) whose
every value at the entry valuation and node values of that block is the word of `m` of some width
`W` with `m` below `2 ^ (W - 1)`, and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardCount` reads as a comparison saying
an operand of key `k` is below the word parameter `q` of width `w` (as in `Kernel.guardCount_lt`):
if `c` is `pol` there, and in `V` the registers naming `q` (`Kernel.paramOf`) hold a word `cv` of
`w` bits below `2 ^ (w - 1)`, then `m` is below `cv`'s value. The operand compared has `y`'s value
(`Kernel.keyOf_lastWith`) and the count's word is at most the register's
(`Kernel.countParam_val`), so either reading gives `m` below it (`Kernel.cmp_lt`). -/
theorem Kernel.guardCount_val_lt {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {m : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, m < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W m))
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : m < cv.toNat := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := Kernel.noPhi_prefix hx
  unfold Kernel.guardCount at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ pr w₀ x b hnd
    split at hg
    · rename_i hkx
      obtain ⟨hpol, hkx⟩ := hkx
      obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith (hxq h₁) hnd hc
      obtain ⟨xv, bv, hxv, hbv, hcmp⟩ := SNode.eval_icmp_ok hv₁
      subst hc₁
      have hkey := Kernel.keyOf_lastWith (V := V) hx (hq₁.trans h₁) h₂ hkx hky
      rw [hxv] at hkey
      have hyv : y.eval (V.lastWith false l S ps₂).1
          (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) =
            .ok xv := by
        revert hkey
        cases y.eval (V.lastWith false l S ps₂).1
          (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) with
        | error e => intro h; cases h
        | ok u => intro h; cases h; rfl
      obtain ⟨W, hW, hxn⟩ := hy xv hyv
      subst hxn
      obtain ⟨b', rfl, hb'⟩ := Kernel.countParam_val (hxq (hq₁.trans h₁)) hg hr hb hbv
      simp only [icmpV, lanes2, strict2] at hcmp
      split at hcmp
      · rename_i hWw
        subst hWw
        simp only [pure, Except.pure, Except.ok.injEq, BitVec.cast_eq] at hcmp
        exact Kernel.cmp_lt (by simpa only [Bool.or_eq_true] using hpol) hW hb'
          (Kernel.ofBool_inj hcmp)
      · cases hcmp
    · cases hg
  · cases hg

/-- **A guard bounds the thread's cell by its count**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `y` of the
last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.isGidxAny` reads as the global index, in 64
or in 32 bits, of key `k` (`Kernel.keyOf`), and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardCount` reads as a comparison saying
an operand of key `k` is below the word parameter `q` of width `w`, signed (`Kernel.ltPol`:
`icmp slt` taken as true, `icmp sge` as false) or unsigned (`Kernel.ultPol`: `icmp ult` taken as
true, `icmp uge` as false), at the comparison's width through `q` itself, its `sext` or its `zext`
(`Kernel.countParam`): if `c` is `pol` (`Val.ofBool pol`) at the entry valuation and node values of
that block, and in `V` the registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits
below `2 ^ (w - 1)` (the start frame's, `Kernel.Foot.Pre.scalar_regs`), then thread `n`'s cell
(`Kernel.cellOf`, `n` for a kernel without a literal stride) is below `cv`'s value. The operand
compared has `y`'s value (`Kernel.keyOf_lastWith`), the cell's word of 64 or 32 bits below its sign
bit (`Kernel.isGidxAny_eval`), so `Kernel.guardCount_val_lt` gives the cell below the count. -/
theorem Kernel.guardCount_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : Kernel.cellOf fn L n < cv.toNat :=
  Kernel.guardCount_val_lt hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu) hg
    hc hr hb

-- `Kernel.guardCount_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : n < cv.toNat :=
  lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n)
    (Kernel.guardCount_lt hF hL hn hx h₁ h₂ hP hfn hE (Bool.or_eq_true_iff.2 (.inl hy)) hky hg hc hr
      hb)

-- The deleted `Kernel.slt_int_lt` had this statement: `Kernel.cmp_lt` at `slt` taken as true,
-- the literal's word below its sign bit.
example {n : Nat} {i : Int} (hn : n < 2 ^ 63) (h0 : 0 ≤ i) (hi : i.toNat < 2 ^ 63)
    (h : (BitVec.ofNat 64 n).slt (BitVec.ofInt 64 i) = true) : n < i.toNat :=
  Kernel.cmp_lt (p := .slt) (pol := true) (.inl rfl) hn (by rw [BitVec.toNat_ofInt]; omega) h

/-- **A literal guard bounds the thread's cell by the literal**, for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch
test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread
`n`'s environment, and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `y`
of the last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.isGidxAny` reads as the global
index, in 64 or in 32 bits, of key `k` (`Kernel.keyOf`), and a condition `c` of the last block of
a prefix `(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardConst` reads, at truncation
width `tw`, as a comparison, signed or unsigned, saying an operand of key `k` is below the literal
`b` of a width `w` (`Kernel.ltPol`, `Kernel.ultPol`), with `0 ≤ b < Kernel.countBound w tw`: if `c`
is `pol` (`Val.ofBool pol`) at the entry valuation and node values of that block, then thread `n`'s
cell (`Kernel.cellOf`, `n` for a kernel without a literal stride) is below `b`, and
`b ≤ 2 ^ (t - 1)` for a truncation to `t` bits. The operand compared has the cell's word
(`Kernel.keyOf_lastWith`, `Kernel.isGidxAny_eval`), of 64 or 32 bits below its sign bit, so the
comparison has a value at the index's width `w` only, where the literal's word is the literal and
either reading gives the cell below it (`Kernel.cmp_lt`). -/
theorem Kernel.guardConst_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {tw : Option Nat} {b : Nat}
    (hg : Kernel.guardConst fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some b)
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol)) :
    Kernel.cellOf fn L n < b ∧ ∀ t, tw = some t → b ≤ 2 ^ (t - 1) := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.guardConst at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ pr w₀ x w i hnd
    split_ifs at hg with hk
    cases hg
    obtain ⟨hpol, hkx, hi0, hib⟩ := hk
    obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith (hxq h₁) hnd hc
    obtain ⟨xv, bv, hxv, hbv, hcmp⟩ := SNode.eval_icmp_ok hv₁
    subst hc₁
    have hkey := Kernel.keyOf_lastWith (V := V) hx (hq₁.trans h₁) h₂ hkx hky
    rw [hxv] at hkey
    have hyv : y.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) =
          .ok xv := by
      revert hkey
      cases y.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) with
      | error e => intro h; cases h
      | ok u => intro h; cases h; rfl
    obtain ⟨W, hW, hxn⟩ := Kernel.isGidxAny_eval hF hL hn (hxq h₂) hy hP hfn hE hyv
    subst hxn
    simp only [SVal.eval] at hbv
    cases hbv
    simp only [icmpV, lanes2, strict2] at hcmp
    split at hcmp
    · rename_i hWw
      subst hWw
      simp only [pure, Except.pure, Except.ok.injEq, BitVec.cast_eq] at hcmp
      exact ⟨Kernel.cmp_lt (by simpa only [Bool.or_eq_true] using hpol) hW
        (by
          obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le hi0
          rw [BitVec.ofInt_natCast, BitVec.toNat_ofNat, Int.toNat_natCast]
          exact Nat.mod_le _ _) (Kernel.ofBool_inj hcmp),
        (Kernel.countBound_lt hib).2⟩
    · cases hcmp
  · cases hg

-- `Kernel.guardConst_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {tw : Option Nat} {b : Nat}
    (hg : Kernel.guardConst fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some b)
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol)) :
    n < b ∧ ∀ t, tw = some t → b ≤ 2 ^ (t - 1) :=
  (Kernel.guardConst_lt hF hL hn hx h₁ h₂ hP hfn hE (Bool.or_eq_true_iff.2 (.inl hy)) hky hg
      hc).imp_left
    (lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n))

end MojoProof.Sym
