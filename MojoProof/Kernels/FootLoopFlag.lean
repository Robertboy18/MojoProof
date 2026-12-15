import MojoProof.Kernels.FootLoopAcc

/-!
# A round's access at either flag when no later block reads a product

docs/proofs/safe.md, "The footprint through a counted loop (plan)", its third layer at the flag
`fmul contract` on. `Kernel.lastWith_flag` gives the same entry valuation at either flag when no
block before the last records a product. A block that records a product changes only the next
entry's `fmul contract` operands (`Valuation.prods`): the registers and the memory come from
`Valuation.after`, whose registers (`regVal`) and memory (`SEff.run`) read the node values and
operands, and an operand's value (`SVal.eval`) reads no product. The node table `vals` does
depend on the products (Sym/Term.lean, `SNode.eval`: the `fbin` case reads `SVal.prods` of its
operands, the `fbinP` case `SVal.prodsWith`), so a later block whose nodes read one may differ
at the flag: the theorems here ask that no node of a block after the first read a product.

* `Sym.SNode.readsProds`: whether a node's value reads the products, a float operation on a
  register (with no product terms for it); `Sym.Summary.noProdReads`: no node of a block does.
* `Sym.SVal.eval_prods_irrel`, `Sym.SNode.eval_prods_irrel`, `Sym.vals_prods_irrel`: an
  operand's value, a node's that reads no product and the values of a table of such nodes are
  the same at two valuations that differ only in their products.
* `Sym.Valuation.lastWith_prods_irrel`: on a path whose blocks exit without `phi`s and whose
  blocks after the first read no product, the last block's entry valuation at either flag is the
  one without the flag but for its products, with the same node values.
* `Sym.Kernel.eval_lastWith_reads`: there, an operand's value, a node's that reads no product
  and the memory are those without the flag.
* `Sym.Kernel.flagAgrees_reads`: so `Sym.Kernel.FlagAgrees` holds there, and
  `Sym.Kernel.accLoop_lt_with` and `Sym.Kernel.accLoop_node_with` give `Sym.Kernel.accLoop_lt`
  and `Sym.Kernel.accLoop_node` at either flag on such a path, products recorded in any block.

What is not here: a path a later block of which reads a product (as the contracted builds'
rounds' last blocks do, which `Kernel.flagAgrees_noProds` covers), and a block exiting with `phi`s
before the last. On such a path, when an earlier block records the product, `Kernel.FlagAgrees`
can be false (a fused `fadd contract`, MojoProofTest/FootLoopFlag.lean), so a reader there needs
the agreement of its own operands, not of every operand.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Whether node `nd`'s value reads the `fmul contract` operands of a valuation**
(`Valuation.prods`): a float operation (`SNode.fbin`) with an operand that is a register, whose
operands `SVal.prods` reads, or a float operation with product terms (`SNode.fbinP`) with such an
operand and no term for it (`SVal.prodsWith` at `none`), or a `select` whose arms may carry them
(`SNode.selectR`) with an arm that is a register. No other node's value reads them
(`SNode.eval`, `SNode.evalMore`; `SNode.eval_prods_irrel`). -/
def SNode.readsProds : SNode → Bool
  | .fbin _ _ _ _ (.reg _) _ => true
  | .fbin _ _ _ _ _ (.reg _) => true
  | .fbinP _ _ _ _ (.reg _) _ none _ => true
  | .fbinP _ _ _ _ _ (.reg _) _ none => true
  | .selectR _ _ (.reg _) _ => true
  | .selectR _ _ _ (.reg _) => true
  | _ => false

/-- Whether no node of summary `S` reads the `fmul contract` operands (`SNode.readsProds`). -/
def Summary.noProdReads (S : Summary) : Bool := S.nodes.all fun nd => !nd.readsProds

/-- **An operand's value reads no `fmul contract` operand**: for every valuation `V`, products
`p`, node values `vs` and operand `v`, `v`'s value at `V` with its products replaced by `p` is
its value at `V`. -/
theorem SVal.eval_prods_irrel (V : Valuation) (p : Nat → Option (Val × Val))
    (vs : List (Except Fault Val)) (v : SVal) : v.eval { V with prods := p } vs = v.eval V vs := by
  cases v <;> rfl

/-- **A node that reads no product has the same value at either set of products**: for every
valuation `V`, products `p`, node values `vs` and node `nd` that `SNode.readsProds` refuses,
`nd`'s value at `V` with its products replaced by `p` is its value at `V`. -/
theorem SNode.eval_prods_irrel (V : Valuation) (p : Nat → Option (Val × Val))
    (vs : List (Except Fault Val)) {nd : SNode} (h : nd.readsProds = false) :
    nd.eval { V with prods := p } vs = nd.eval V vs := by
  cases nd with
  | fbin op fm ft n a b =>
    have ha : a.prods { V with prods := p } = a.prods V := by
      cases a <;> first | rfl | (simp [SNode.readsProds] at h)
    have hb : b.prods { V with prods := p } = b.prods V := by
      cases a <;> cases b <;> first | rfl | (simp [SNode.readsProds] at h)
    simp only [SNode.eval, SVal.eval_prods_irrel, ha, hb]
  | fbinP op fm ft n a b pa pb =>
    have ha : a.prodsWith { V with prods := p } vs pa = a.prodsWith V vs pa := by
      cases pa with
      | none => cases a <;> first | rfl | (simp [SNode.readsProds] at h)
      | some pq => simp only [SVal.prodsWith, prodVal, SVal.eval_prods_irrel]
    have hb : b.prodsWith { V with prods := p } vs pb = b.prodsWith V vs pb := by
      cases pb with
      | none => cases a <;> cases b <;> cases pa <;> first | rfl | (simp [SNode.readsProds] at h)
      | some pq => simp only [SVal.prodsWith, prodVal, SVal.eval_prods_irrel]
    simp only [SNode.eval, SVal.eval_prods_irrel, ha, hb]
  | selectR t c a b =>
    have ha : a.prods { V with prods := p } = a.prods V := by
      cases a <;> first | rfl | (simp [SNode.readsProds] at h)
    have hb : b.prods { V with prods := p } = b.prods V := by
      cases a <;> cases b <;> first | rfl | (simp [SNode.readsProds] at h)
    simp only [SNode.eval, SNode.evalMore, SVal.eval_prods_irrel, ha, hb]
  | _ => rfl

/-- **A table of nodes that read no product has the same values at either set of products**:
for every valuation `V`, products `p` and table `ns` no node of which `SNode.readsProds` accepts,
`vals` at `V` with its products replaced by `p` is `vals V ns`. -/
theorem vals_prods_irrel (V : Valuation) (p : Nat → Option (Val × Val)) {ns : List SNode}
    (h : ∀ nd ∈ ns, nd.readsProds = false) : vals { V with prods := p } ns = vals V ns := by
  unfold vals
  suffices ∀ acc, ns.foldl (fun vs nd => vs ++ [nd.eval { V with prods := p } vs]) acc =
      ns.foldl (fun vs nd => vs ++ [nd.eval V vs]) acc from this []
  induction ns with
  | nil => intro acc; rfl
  | cons nd ns ih =>
    intro acc
    simp only [List.foldl_cons]
    rw [SNode.eval_prods_irrel V p acc (h nd List.mem_cons_self)]
    exact ih (fun x hx => h x (List.mem_cons_of_mem _ hx)) _

/-- `Summary.noProdReads` as a statement about every node. -/
theorem Summary.noProdReads_nodes {S : Summary} (h : S.noProdReads = true) :
    ∀ nd ∈ S.nodes, nd.readsProds = false := by
  intro nd hnd
  simpa using List.all_eq_true.1 h nd hnd

/-- **The entry after a block at either flag, from either set of products**: for every flag
`c`, valuation `V`, products `p`, label `l` and summary `S` that exits without `phi`s and no
node of which reads a product, the next block's entry from `V` with its products replaced by `p`
(`Valuation.intoWith c`) is the one from `V` without the flag but for its products, which are
`prodsWith c`'s. -/
theorem Valuation.intoWith_prods_irrel (c : Bool) (V : Valuation) (p : Nat → Option (Val × Val))
    {l : Nat} {S : Summary} (hx : ∀ x d e, S.exit ≠ .phi x d e)
    (h : ∀ nd ∈ S.nodes, nd.readsProds = false) :
    { V with prods := p }.intoWith c l S =
      { V.intoWith false l S with prods := prodsWith c { V with prods := p } S } := by
  have key : ∀ (c' : Bool) (W : Valuation), W.intoWith c' l S = W.afterWith c' S := by
    intro c' W
    unfold Valuation.intoWith
    split
    · rename_i hp _
      exact absurd hp (hx _ _ _)
    · rfl
  rw [key, key]
  simp only [Valuation.afterWith, Valuation.after, vals_prods_irrel V p h]
  rfl

/-- **The entry after a block at either flag**: for every flag `c`, valuation `V`, label `l` and
summary `S` that exits without `phi`s, the next block's entry from `V` (`Valuation.intoWith c`)
is the one without the flag but for its products, which are `prodsWith c`'s. -/
theorem Valuation.intoWith_flag_prods (c : Bool) (V : Valuation) {l : Nat} {S : Summary}
    (hx : ∀ x d e, S.exit ≠ .phi x d e) :
    V.intoWith c l S = { V.intoWith false l S with prods := prodsWith c V S } := by
  unfold Valuation.intoWith
  split
  · rename_i hp _
    exact absurd hp (hx _ _ _)
  · rfl

/-- The entries along a path from two sets of products, for `Valuation.lastWith_prods_irrel`:
every block of the path reads no product, so the last block's entry from `V` with its products
replaced by `p`, at either flag, is the one from `V` without the flag but for its products, with
the same node values. -/
theorem Valuation.lastWith_prods_from (c : Bool) :
    ∀ (V : Valuation) (p : Nat → Option (Val × Val)) {l : Nat} {ds : List Cond} {S : Summary}
      {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, b.2.2.noProdReads = true) →
      ∃ q, { V with prods := p }.lastWith c l S ps =
          ({ (V.lastWith false l S ps).1 with prods := q }, (V.lastWith false l S ps).2) ∧
        vals ({ V with prods := p }.lastWith c l S ps).1
            ({ V with prods := p }.lastWith c l S ps).2.2.nodes =
          vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes
  | V, p, _, _, S, [], _, hr =>
    ⟨p, rfl, vals_prods_irrel V p (Summary.noProdReads_nodes (hr _ List.mem_cons_self))⟩
  | V, p, l, ds, S, (l', ds', S') :: ps, hx, hr => by
    simp only [Valuation.lastWith]
    rw [Valuation.intoWith_prods_irrel c V p (hx _ List.mem_cons_self)
      (Summary.noProdReads_nodes (hr _ List.mem_cons_self))]
    exact Valuation.lastWith_prods_from c (V.intoWith false l S) _ (l := l') (ds := ds')
      (fun b hb => hx b (List.mem_cons_of_mem _ hb)) (fun b hb => hr b (List.mem_cons_of_mem _ hb))

/-- **The last block's entry at either flag when no later block reads a product**: for every
flag `c`, valuation `V` and path `(l, ds, S) :: ps` whose blocks exit without `phi`s (`hx`) and
whose blocks after the first read no `fmul contract` product (`hr`, `Summary.noProdReads`; the
first block may read and record products), the last block's entry valuation with the flag is
the one without it but for its products, and the node values there are the same. -/
theorem Valuation.lastWith_prods_irrel (c : Bool) (V : Valuation) {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hr : ∀ b ∈ ps, b.2.2.noProdReads = true) :
    ∃ q, V.lastWith c l S ps =
        ({ (V.lastWith false l S ps).1 with prods := q }, (V.lastWith false l S ps).2) ∧
      vals (V.lastWith c l S ps).1 (V.lastWith c l S ps).2.2.nodes =
        vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes := by
  cases ps with
  | nil => exact ⟨V.prods, rfl, rfl⟩
  | cons b ps =>
    obtain ⟨l', ds', S'⟩ := b
    simp only [Valuation.lastWith]
    rw [Valuation.intoWith_flag_prods c V (hx _ List.mem_cons_self)]
    exact Valuation.lastWith_prods_from c (V.intoWith false l S) _ (l := l') (ds := ds')
      (fun b hb => hx b (List.mem_cons_of_mem _ hb)) hr

/-- **Operands, nodes and memory at either flag when no later block reads a product**: for
every flag `c`, valuation `V` and path `(l, ds, S) :: ps` whose blocks exit without `phi`s and
whose blocks after the first read no product, at the last block of every prefix `qs` of the path:
every operand has the same value at its entry valuation and node values with the flag as without
it, so does every node that reads no product, and the entry memory is the same. -/
theorem Kernel.eval_lastWith_reads (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hr : ∀ b ∈ ps, b.2.2.noProdReads = true) {qs : List (Nat × List Cond × Summary)}
    (hq : qs <+: ps) :
    (∀ v : SVal, v.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)) ∧
    (∀ nd : SNode, nd.readsProds = false → nd.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
      nd.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)) ∧
    (V.lastWith c l S qs).1.mem = (V.lastWith false l S qs).1.mem := by
  obtain ⟨q, h1, h2⟩ := Valuation.lastWith_prods_irrel c V (ps := qs)
    (fun b hb => hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h)))
    (fun b hb => hr b (hq.subset hb))
  rw [h2, h1]
  exact ⟨fun v => SVal.eval_prods_irrel _ q _ v, fun nd hnd => SNode.eval_prods_irrel _ q _ hnd,
    rfl⟩

/-- **The flag agrees when no later block reads a product**: for every flag `c`, valuation
`V` and path `(l, ds, S) :: ps` whose blocks exit without `phi`s and whose blocks after the first
read no product (every block may record one), `Kernel.FlagAgrees c V l S ps`
(`Kernel.eval_lastWith_reads`; a `getelementptr` node reads no product), so that
`Kernel.accLoop_lt_with` and `Kernel.accLoop_node_with` apply there. -/
theorem Kernel.flagAgrees_reads (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hr : ∀ b ∈ ps, b.2.2.noProdReads = true) : Kernel.FlagAgrees c V l S ps := fun _ hq =>
  have h := Kernel.eval_lastWith_reads c hx hr hq (V := V)
  ⟨h.1, fun _ _ _ _ => h.2.1 _ rfl, h.2.2⟩

end MojoProof.Sym
