import MojoProof.Kernels.SpecBmm
import MojoProof.Kernels.SpecLaneTree

/-!
# The strided gemm spec in any reduction order

`Spec.gemm2At` (MojoProof/Kernels/SpecGemm2.lean) reads a destination cell as the index-order fold
of one step over its row and column. mha_bmm0's vector inner loop adds its products in the
lane-tree order (MojoProof/Kernels/SpecLaneTree.lean), not in index order. This module states the
gemm spec at a reduction tree over the products, a product of the cells at each leaf and an
addition at each node, so that one statement covers the index-order fold of a product and an add
(the tree `foldTree id N`) and the lane-tree order (`laneTree k N`).

* `MojoProof.Sem.Spec.treeCells l ta tb a b wa wb pa pb mul add init bs₀ T`: the tree `T`
  evaluated over the cells: at leaf `some r` the product `mul` of cell `pa r` of `a` (read at `ta`)
  and cell `pb r` of `b` (read at `tb`), at leaf `none` the start `init`, at a node `add`.
  `Spec.treeCells_eq`: at cells, products and additions of known readings it is the encoded
  `ReductionTree.eval` of the elements.
* `Spec.gemmTreeAt … T bs₀ bs`: every destination cell `i * ldc + j` reads the final map of
  `treeCells` at row `i` and column `j`. `Spec.gemmTreeAt_cell`: when every leaf index of `T` is
  below `N`, a cell reads the final map of `T`'s evaluation at the products of its row and column,
  bit for bit at FloatLib's rounded operations.
* `Spec.bmmTreeAt … Z off T bs₀ bs`: the batched form, `gemmTreeAt` at every batch `z < Z` between
  the views `Spec.shift bs₀ (off z)` and `Spec.shift bs (off z)` (MojoProof/Kernels/SpecBmm.lean);
  `Spec.bmmTreeAt_gemm`: it gives `gemmTreeAt` at each batch, whose cells `gemmTreeAt_cell` reads.
* `MojoProof.Float.lt_of_mem_laneTree`: every leaf index of `laneTree k K` is below `K`.
* `Spec.gemmTreeAt_matmul`: over every semiring with storage (the reals among them), at the
  lane-tree order a cell reads entry `(i, j)` of TorchLean's `Tensor.matmul`
  (`Float.eval_laneTree_matmul`).

What is proved for all programs: every theorem here, for every layout, types, widths, sizes,
strides, tree, operations and final map. No sweep row reads these yet. Nothing here is trusted.
The tests are MojoProofTest/SpecGemmTree.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics

/-- The leaves of a left fold as a tree, for every index map `g` and count `n`: the start leaf
`none`, then `some (g 0), …, some (g (n - 1))`. -/
theorem leaves_foldTree (g : Nat → Nat) (n : Nat) :
    (foldTree g n).leaves = none :: (List.range n).map (some ∘ g) := by
  unfold foldTree
  induction n with
  | zero => rfl
  | succ n ih =>
    rw [List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil,
      ReductionTree.leaves, ih, List.map_append]
    rfl

/-- **Every leaf index of the lane-tree order is below its count**, for every `k`, `K` and `r`:
`some r` a leaf of `laneTree k K` gives `r < K`. -/
theorem lt_of_mem_laneTree {k K r : Nat} (h : some r ∈ (laneTree k K).leaves) : r < K := by
  have hK := Nat.div_add_mod' K (2 ^ k)
  rw [laneTree, ReductionTree.leaves, List.mem_append, leaves_graft] at h
  rcases h with h | h
  · rw [leaves_foldTree] at h
    simp only [List.mem_cons, reduceCtorEq, false_or, List.mem_map, List.mem_range,
      Function.comp, Option.some.injEq] at h
    obtain ⟨c, hc, rfl⟩ := h
    have := Nat.mod_lt K (Nat.two_pow_pos k)
    omega
  · obtain ⟨l, hl, h⟩ := List.mem_flatMap.1 h
    have hl' := List.mem_range.1 ((leaves_halve k).mem_iff.1 hl)
    rw [leaves_foldTree] at h
    simp only [List.mem_cons, reduceCtorEq, false_or, List.mem_map, List.mem_range,
      Function.comp, Option.some.injEq] at h
    obtain ⟨c, hc, rfl⟩ := h
    have hm : (c + 1) * 2 ^ k ≤ K / 2 ^ k * 2 ^ k := Nat.mul_le_mul_right _ hc
    rw [Nat.succ_mul] at hm
    omega

end MojoProof.Float

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean FloatLib.Numerics

namespace Spec

/-- **A reduction tree over the products of two factors' cells**, for every layout `l`, types
`ta`, `tb`, blocks `a`, `b`, widths `wa`, `wb`, position maps `pa`, `pb`, product `mul`, addition
`add`, start `init`, blocks `bs₀` and tree: at leaf `some r` the product of cell `pa r` of `wa`
bytes of `a` decoded at `ta` and cell `pb r` of `wb` bytes of `b` decoded at `tb`, at leaf `none`
`init`, at a node `add` of its two sides (`none` where a cell is absent or reads none). -/
def treeCells (l : Layout) (ta tb : Ty) (a b wa wb : Nat) (pa pb : Nat → Nat)
    (mul add : Val → Val → Option Val) (init : Val) (bs₀ : Nat → Option Block) :
    ReductionTree (Option Nat) → Option Val
  | .leaf none => some init
  | .leaf (some r) => ((cell bs₀ a wa (pa r)).bind (l.decode ta)).bind fun u =>
      ((cell bs₀ b wb (pb r)).bind (l.decode tb)).bind (mul u)
  | .node x y => (treeCells l ta tb a b wa wb pa pb mul add init bs₀ x).bind fun u =>
      (treeCells l ta tb a b wa wb pa pb mul add init bs₀ y).bind (add u)

variable {α δ β γ : Type} {l : Layout} {ta tb t' : Ty} {enc : α → Val} {encB : δ → Val}
  {enc' : β → Val} {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- **The tree over cells of known readings**, for every layout, types `ta`, `tb`, maps `enc`,
`encB`, `enc'`, blocks, widths, position maps, product `mul` taking `enc x`, `encB y` to
`enc' (m x y)`, addition `add` taking `enc' s`, `enc' t` to `enc' (p s t)`, start `b₀`, bound `N`,
entries `X : Fin N → α`, `Y : Fin N → δ` with cell `pa r` reading `enc (X r)` and cell `pb r`
reading `encB (Y r)` in `bs₀` for every `r < N`, and tree `T` whose leaf indices are below `N`:
the tree is `enc'` of `T.eval p` at `b₀` for `none` and `m (X r) (Y r)` for `some r`. -/
theorem treeCells_eq {a b wa wb N : Nat} {pa pb : Nat → Nat} {mul add : Val → Val → Option Val}
    {m : α → δ → β} {p : β → β → β} {X : Fin N → α} {Y : Fin N → δ}
    (hmul : ∀ x y, mul (enc x) (encB y) = some (enc' (m x y)))
    (hadd : ∀ s t, add (enc' s) (enc' t) = some (enc' (p s t)))
    (hX : ∀ r (hr : r < N), (cell bs₀ a wa (pa r)).bind (l.decode ta) = some (enc (X ⟨r, hr⟩)))
    (hY : ∀ r (hr : r < N), (cell bs₀ b wb (pb r)).bind (l.decode tb) = some (encB (Y ⟨r, hr⟩)))
    (b₀ : β) :
    ∀ (T : ReductionTree (Option Nat)), (∀ r, some r ∈ T.leaves → r < N) →
      treeCells l ta tb a b wa wb pa pb mul add (enc' b₀) bs₀ T =
        some (enc' (T.eval p fun o => o.elim b₀ fun r =>
          if hr : r < N then m (X ⟨r, hr⟩) (Y ⟨r, hr⟩) else b₀))
  | .leaf none, _ => rfl
  | .leaf (some r), hT => by
    have hr := hT r (List.mem_singleton_self _)
    rw [treeCells, hX r hr, Option.bind_some, hY r hr, Option.bind_some, hmul]
    simp only [ReductionTree.eval, Option.elim, dite_eq_left hr]
  | .node x y, hT => by
    rw [treeCells, treeCells_eq hmul hadd hX hY b₀ x fun r h => hT r (List.mem_append_left _ h),
      Option.bind_some, treeCells_eq hmul hadd hX hY b₀ y
        fun r h => hT r (List.mem_append_right _ h), Option.bind_some, hadd]
    rfl

/-- **The strided gemm spec at a reduction tree and two factor types**, for every layout `l`,
types `ta`, `tb`, `t'`, blocks `a`, `b`, `c`, widths `wa`, `wb`, `w'`, sizes `M`, `P`, row
strides `lda`, `ldb`, `ldc`, flag `tB`, product, addition, final map `fin`, start, tree `T` and
blocks `bs₀`, `bs`: for every `i < M` and `j < P`, cell `i * ldc + j` of `w'` bytes of block `c`
of `bs` decodes at `t'` to `fin i j` of `Spec.treeCells` at the cells `i * lda + r` of `a` and, of
`b`, `j * ldb + r` when `tB` and `r * ldb + j` when not, false where that is none. -/
def gemmTreeAt (l : Layout) (ta tb t' : Ty) (a b c wa wb w' M P lda ldb ldc : Nat) (tB : Bool)
    (mul add : Val → Val → Option Val) (fin : Nat → Nat → Val → Option Val) (init : Val)
    (T : ReductionTree (Option Nat)) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range M).all fun i => (List.range P).all fun j =>
    match (treeCells l ta tb a b wa wb (fun r => i * lda + r)
        (fun r => cond tB (j * ldb + r) (r * ldb + j)) mul add init bs₀ T).bind (fin i j) with
    | some v => decide ((cell bs c w' (i * ldc + j)).bind (l.decode t') = some v)
    | none => false

/-- **A cell of the tree gemm spec is the final map of the tree at its row and column**, for every
layout, types, maps `enc`, `encB`, `enc'`, `enc''`, blocks, widths, sizes `M`, `N`, `P`, strides,
flag `tB`, product `mul` taking `enc x`, `encB y` to `enc' (m x y)`, addition `add` taking
`enc' s`, `enc' t` to `enc' (p s t)`, final map `fin` taking, at every `i < M` and `j < P`,
`enc' s` to `enc'' (h i j s)`, start `b₀`, tree `T` whose leaf indices are below `N`, factors
`X : Fin M → Fin N → α` and `Y : Fin N → Fin P → δ` read at their cells in `bs₀`, and indices
`i`, `j`: `Spec.gemmTreeAt` gives a destination cell `i * ldc + j` reading `enc'' (h i j e)` in
`bs`, `e` the evaluation of `T` by `p` at `b₀` for the start leaf and `m (X i r) (Y r j)` for leaf
`some r`. With FloatLib's rounded `Model.mul` and `Model.add` it is the kernel's value bit for
bit. -/
theorem gemmTreeAt_cell {a b c wa wb w' M N P lda ldb ldc : Nat} {tB : Bool}
    {mul add : Val → Val → Option Val} {fin : Nat → Nat → Val → Option Val}
    {m : α → δ → β} {p : β → β → β} {h : Fin M → Fin P → β → γ} {X : Fin M → Fin N → α}
    {Y : Fin N → Fin P → δ} {T : ReductionTree (Option Nat)} (b₀ : β)
    (hmul : ∀ x y, mul (enc x) (encB y) = some (enc' (m x y)))
    (hadd : ∀ s t, add (enc' s) (enc' t) = some (enc' (p s t)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc' s) = some (enc'' (h i j s)))
    (hT : ∀ r, some r ∈ T.leaves → r < N)
    (hX : ∀ (i : Fin M) (k : Fin N),
      (cell bs₀ a wa (i * lda + k)).bind (l.decode ta) = some (enc (X i k)))
    (hY : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b wb (cond tB (j * ldb + k) (k * ldb + j))).bind (l.decode tb) =
        some (encB (Y k j)))
    (hg : gemmTreeAt l ta tb t' a b c wa wb w' M P lda ldb ldc tB mul add fin (enc' b₀) T bs₀ bs =
      true)
    (i : Fin M) (j : Fin P) :
    (cell bs c w' (i * ldc + j)).bind (l.decode t') = some (enc'' (h i j
      (T.eval p fun o => o.elim b₀ fun r =>
        if hr : r < N then m (X i ⟨r, hr⟩) (Y ⟨r, hr⟩ j) else b₀))) := by
  have hc := List.all_eq_true.1 (List.all_eq_true.1 hg i (List.mem_range.2 i.isLt)) j
    (List.mem_range.2 j.isLt)
  rw [treeCells_eq (pa := fun r => (i : Nat) * lda + r)
    (pb := fun r => cond tB ((j : Nat) * ldb + r) (r * ldb + j)) (X := X i)
    (Y := fun k => Y k j) hmul hadd (fun r hr => hX i ⟨r, hr⟩) (fun r hr => hY ⟨r, hr⟩ j) b₀ T hT,
    Option.bind_some, hfin] at hc
  exact of_decide_eq_true hc

/-- **At the lane-tree order over a semiring the tree gemm spec is TorchLean's matrix product**,
for every semiring `R` with storage (the reals among them), layout, types, map `enc`, final map
`enc''` of `h`, blocks, widths, sizes, strides, flag, product `mul` and addition `add` taking
encoded entries to the encoded product and sum, `fin` as in `gemmTreeAt_cell`, `k`, matrices
`A : Tensor R [M, N]` and `B : Tensor R [N, P]` read at their cells in `bs₀`, and indices `i`, `j`:
`Spec.gemmTreeAt` at `laneTree k N` from `enc 0` gives a cell `i * ldc + j` reading
`enc'' (h i j (Tensor.get2 (Tensor.matmul A B) i j))` (`gemmTreeAt_cell`,
`Float.lt_of_mem_laneTree`, `Float.eval_laneTree_matmul`). -/
theorem gemmTreeAt_matmul {R : Type} [Storage R] [Semiring R] {enc : R → Val}
    {a b c wa wb w' M N P lda ldb ldc k : Nat} {tB : Bool} {mul add : Val → Val → Option Val}
    {fin : Nat → Nat → Val → Option Val} {h : Fin M → Fin P → R → γ} {A : Tensor R [M, N]}
    {B : Tensor R [N, P]}
    (hmul : ∀ x y, mul (enc x) (enc y) = some (enc (x * y)))
    (hadd : ∀ s t, add (enc s) (enc t) = some (enc (s + t)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc s) = some (enc'' (h i j s)))
    (hX : ∀ (i : Fin M) (q : Fin N),
      (cell bs₀ a wa (i * lda + q)).bind (l.decode ta) = some (enc (Tensor.get2 A i q)))
    (hY : ∀ (q : Fin N) (j : Fin P),
      (cell bs₀ b wb (cond tB (j * ldb + q) (q * ldb + j))).bind (l.decode tb) =
        some (enc (Tensor.get2 B q j)))
    (hg : gemmTreeAt l ta tb t' a b c wa wb w' M P lda ldb ldc tB mul add fin (enc 0)
      (Float.laneTree k N) bs₀ bs = true)
    (i : Fin M) (j : Fin P) :
    (cell bs c w' (i * ldc + j)).bind (l.decode t') =
      some (enc'' (h i j (Tensor.get2 (Tensor.matmul A B) i j))) := by
  rw [gemmTreeAt_cell (m := (· * ·)) (p := (· + ·)) (X := fun i q => Tensor.get2 A i q)
    (Y := fun q j => Tensor.get2 B q j) 0 hmul hadd hfin (fun _ => Float.lt_of_mem_laneTree) hX hY
    hg i j]
  exact congrArg (fun e => some (enc'' (h i j e))) (Float.eval_laneTree_matmul k A B i j)

/-- **The batched gemm spec at a reduction tree**, for every layout, types, blocks, widths, sizes
`M`, `P`, strides, flag `tB`, product, addition, final maps `fin z` (at batch `z`), start, tree
`T`, batch count `Z`, byte offsets `off z n` (of block `n` at batch `z`) and blocks `bs₀`, `bs`:
for every `z < Z`, `Spec.gemmTreeAt … (fin z) init T` holds between `shift bs₀ (off z)` and
`shift bs (off z)`. -/
def bmmTreeAt (l : Layout) (ta tb t' : Ty) (a b c wa wb w' M P lda ldb ldc : Nat) (tB : Bool)
    (mul add : Val → Val → Option Val) (fin : Nat → Nat → Nat → Val → Option Val) (init : Val)
    (T : ReductionTree (Option Nat)) (Z : Nat) (off : Nat → Nat → Nat)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range Z).all fun z =>
    gemmTreeAt l ta tb t' a b c wa wb w' M P lda ldb ldc tB mul add (fin z) init T
      (shift bs₀ (off z)) (shift bs (off z))

/-- **The batched tree spec at each batch**, for every arguments of `Spec.bmmTreeAt` and batch
`z < Z`: it gives `Spec.gemmTreeAt` at `fin z` between `shift bs₀ (off z)` and
`shift bs (off z)`, whose cells `Spec.gemmTreeAt_cell` and `Spec.gemmTreeAt_matmul` read. -/
theorem bmmTreeAt_gemm {a b c wa wb w' M P lda ldb ldc Z : Nat} {tB : Bool}
    {mul add : Val → Val → Option Val} {fin : Nat → Nat → Nat → Val → Option Val} {init : Val}
    {T : ReductionTree (Option Nat)} {off : Nat → Nat → Nat}
    (hg : bmmTreeAt l ta tb t' a b c wa wb w' M P lda ldb ldc tB mul add fin init T Z off bs₀ bs =
      true) {z : Nat} (hz : z < Z) :
    gemmTreeAt l ta tb t' a b c wa wb w' M P lda ldb ldc tB mul add (fin z) init T
      (shift bs₀ (off z)) (shift bs (off z)) = true :=
  List.all_eq_true.1 hg z (List.mem_range.2 hz)

end Spec

end MojoProof.Sem
