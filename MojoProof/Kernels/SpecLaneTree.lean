import MojoProof.Float.Halve
import MojoProof.Kernels.SpecConvTorch
import TorchLean.Tensor.Reduce.Sum

/-!
# The lane-tree dot product order (B8842)

The vector inner loop of mha_bmm0 (Mojo's max/kernels/src/nn/attention/gpu/mha.mojo; its IR,
e.g. the sweep's fuzz_mha_causal_mha_bmm0_bfloat16_float32_False_30abd867.nvptx.ll at `k = 3`)
adds `K` products in a fixed order that is not the left fold: `2 ^ k` lane
accumulators start at `+0` (`zeroinitializer`) and lane `l` adds the products `c * 2 ^ k + l` of
the `K / 2 ^ k` whole chunks `c` in order (the `phi <8 x float>` loop); a scalar accumulator starts
at `+0` and adds the remaining products `K / 2 ^ k * 2 ^ k, …, K - 1` in order; the lanes are then
halved (`llvm.vector.extract` of the two halves and a vector `fadd`, lane `l` plus lane
`l + 2 ^ (k - 1)`, down to one lane), and the result is the scalar accumulator plus the halved
lanes. This module states that order once as a FloatLib `ReductionTree` and proves what it sums.

* `MojoProof.Float.foldTree g n`: the left fold from the start leaf `none` adding the leaves
  `some (g 0), …, some (g (n - 1))` in order. `eval_foldTree`: in every commutative monoid, with
  the start leaf at zero, it sums `g 0, …, g (n - 1)`.
* `laneTree k K`: the order above, the halving being cell 0 of `halveStep` rounds over the
  strides `2 ^ (k - 1), …, 1` (MojoProof/Float/Halve.lean), each cell a lane's fold.
* `eval_laneTree_rounds`: for every carrier, combining operation and values, its evaluation is the
  remainder's fold combined with cell 0 of the halving `rounds` of the lanes' folds, the kernel's
  steps in order. With FloatLib's `Model.add`, the start leaf at `+0` and the products as the other
  leaves, that is the value the kernel computes (bit for bit: the tree fixes every addition).
* `eval_laneTree`: in every commutative monoid (the reals among them), with the start leaf at zero,
  it is the sum of all `K` products, every product once. `laneVal K g`: the leaf values of a
  function `g` of the indices below `K`; `eval_laneTree_fin`: the order sums `g`.
* `eval_laneTree_sum`, `eval_laneTree_matmul`: over every commutative monoid (semiring) with
  storage, the reals among them, the order is TorchLean's `Tensor.sum` of a vector and entry
  `(i, j)` of TorchLean's `Tensor.matmul` (the scores `Q Kᵀ` of mha_bmm0 over the reals).

What is proved for all programs: every theorem here, for every `k`, `K`, carrier and values. That a
kernel's run performs this order is not proved here; no Spec, family or sweep row uses it yet.
Nothing here is trusted. The tests are MojoProofTest/SpecLaneTree.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics MojoProof.Sem

/-- **A left fold as a tree**, for every index map `g` and count `n`: the fold from the start leaf
`none` that adds the leaves `some (g 0), …, some (g (n - 1))` in order, each on the right. -/
def foldTree (g : Nat → Nat) (n : Nat) : ReductionTree (Option Nat) :=
  (List.range n).foldl (fun acc c => .node acc (.leaf (some (g c)))) (.leaf none)

/-- **A left fold sums its leaves**, for every commutative monoid `M`, values `f` with the start
leaf `none` at zero, index map `g` and count `n`: `foldTree g n` evaluates by `+` to
`Σ_{c<n} f (some (g c))`. -/
theorem eval_foldTree {M : Type} [AddCommMonoid M] (f : Option Nat → M) (hf : f none = 0)
    (g : Nat → Nat) (n : Nat) :
    (foldTree g n).eval (· + ·) f = ∑ c ∈ Finset.range n, f (some (g c)) := by
  unfold foldTree
  induction n with
  | zero => simp [ReductionTree.eval, hf]
  | succ n ih =>
    rw [List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil, ReductionTree.eval,
      ih, Finset.sum_range_succ]
    rfl

/-- **The lane-tree order of `K` products over `2 ^ k` lanes**, for every `k` and `K`: the
remainder's fold (`foldTree` of the products `K / 2 ^ k * 2 ^ k + c`, `c < K % 2 ^ k`) combined
with cell 0 of the halving rounds over the `2 ^ k` lanes, lane `l` the fold of the products
`c * 2 ^ k + l` of the `K / 2 ^ k` whole chunks `c`. Leaf `some i` is product `i`, leaf `none` a
start value. -/
def laneTree (k K : Nat) : ReductionTree (Option Nat) :=
  .node (foldTree (K / 2 ^ k * 2 ^ k + ·) (K % 2 ^ k))
    (graft (roundsTree halveStep (bflyOffsets k) 0) fun l => foldTree (· * 2 ^ k + l) (K / 2 ^ k))

/-- **The lane-tree order is the kernel's steps**, for every carrier, combining operation `combine`,
values `f`, `k` and `K`: evaluating `laneTree k K` is `combine` of the remainder's fold and cell 0
after the halving `rounds` (strides `2 ^ (k - 1), …, 1`) of the values the lanes' folds give
(`eval_graft`, `eval_roundsTree`). -/
theorem eval_laneTree_rounds {β : Type} (combine : β → β → β) (f : Option Nat → β) (k K : Nat) :
    (laneTree k K).eval combine f =
      combine ((foldTree (K / 2 ^ k * 2 ^ k + ·) (K % 2 ^ k)).eval combine f)
        (rounds combine halveStep (bflyOffsets k)
          (fun l => (foldTree (· * 2 ^ k + l) (K / 2 ^ k)).eval combine f) 0) := by
  rw [laneTree, ReductionTree.eval, eval_graft, eval_roundsTree]

/-- **Over a commutative monoid the lane-tree order is the sum**, for every commutative monoid
`M` (the reals among them), values `f` with the start leaf `none` at zero, `k` and `K`: evaluating
`laneTree k K` by `+` is `Σ_{i<K} f (some i)`, every product once (`eval_foldTree`,
`leaves_halve`, `Spec.sum_range_mul`). -/
theorem eval_laneTree {M : Type} [AddCommMonoid M] (f : Option Nat → M) (hf : f none = 0)
    (k K : Nat) :
    (laneTree k K).eval (· + ·) f = ∑ i ∈ Finset.range K, f (some i) := by
  have hr : ∀ (g : Nat → M) (n : Nat), ((List.range n).map g).sum = ∑ i ∈ Finset.range n, g i :=
    fun _ _ => rfl
  rw [laneTree, ReductionTree.eval, eval_graft,
    ReductionTree.eval_add_eq_sum (roundsTree halveStep (bflyOffsets k) 0),
    ((leaves_halve k).map _).sum_eq, hr]
  simp only [eval_foldTree f hf]
  rw [Finset.sum_comm, ← Spec.sum_range_mul (fun i => f (some i)), add_comm,
    ← Finset.sum_range_add (fun i => f (some i)), Nat.div_add_mod' K (2 ^ k)]

/-- The lane-tree order's leaf values from a function of the indices below `K`: `0` at a start
leaf and at an index `≥ K`, `g i` at `some i`, `i < K`. -/
def laneVal {M : Type} [Zero M] (K : Nat) (g : Fin K → M) : Option Nat → M :=
  fun o => o.elim 0 fun i => if h : i < K then g ⟨i, h⟩ else 0

/-- **The lane-tree order of a function of `K` indices is its sum**, for every commutative monoid
`M`, `k`, `K` and `g : Fin K → M`: evaluating `laneTree k K` by `+` at `laneVal K g` is
`Σ_{i : Fin K} g i` (`eval_laneTree`). -/
theorem eval_laneTree_fin {M : Type} [AddCommMonoid M] (k K : Nat) (g : Fin K → M) :
    (laneTree k K).eval (· + ·) (laneVal K g) = ∑ i : Fin K, g i := by
  rw [eval_laneTree _ rfl, Finset.sum_range]
  exact Finset.sum_congr rfl fun i _ => dite_eq_left i.isLt

open TorchLean in
/-- **Over a commutative monoid the lane-tree order is TorchLean's `Tensor.sum`**, for every
commutative monoid with storage (the reals among them), `k`, `K` and vector `v : Tensor α [K]`:
the lane-tree evaluation of `v`'s entries is `Tensor.sum v` (`eval_laneTree_fin`,
`Tensor.sum_vector`). -/
theorem eval_laneTree_sum {α : Type} [Storage α] [AddCommMonoid α] (k K : Nat)
    (v : Tensor α [K]) :
    (laneTree k K).eval (· + ·) (laneVal K (Tensor.getScalar v)) = Tensor.sum v := by
  rw [eval_laneTree_fin, Tensor.sum_vector]

open TorchLean in
/-- **Over a semiring the lane-tree order is TorchLean's matrix product**, for every semiring
with storage (the reals among them), `k`, sizes `m`, `n`, `p`, matrices `A : Tensor R [m, n]`,
`B : Tensor R [n, p]` and entry `(i, j)`: the lane-tree evaluation of the `n` products
`A i q * B q j` is entry `(i, j)` of `Tensor.matmul A B` (`eval_laneTree_fin`,
`Tensor.get2_matmul_eq_sum`): mha_bmm0's scores `Q Kᵀ` in its order are TorchLean's over the
reals. -/
theorem eval_laneTree_matmul {R : Type} [Storage R] [Semiring R] (k : Nat) {m n p : Nat}
    (A : Tensor R [m, n]) (B : Tensor R [n, p]) (i : Fin m) (j : Fin p) :
    (laneTree k n).eval (· + ·) (laneVal n fun q => Tensor.get2 A i q * Tensor.get2 B q j) =
      Tensor.get2 (Tensor.matmul A B) i j := by
  rw [eval_laneTree_fin, Tensor.get2_matmul_eq_sum]

end MojoProof.Float
