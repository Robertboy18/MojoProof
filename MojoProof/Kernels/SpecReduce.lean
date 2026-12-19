import FloatLib.Floats.Formats.BinaryInterchange.Model.Instances
import MojoProof.Float.ExpSum
import TorchLean.Tensor.Reduce.Order

/-!
# Row reductions in any order against TorchLean

A kernel that reduces a row (or any fiber of a tensor along some axes) adds or takes the maximum
of its entries in an order fixed by its loops, warp shuffles and shared-memory rounds. TorchLean
names such an order as data, `TorchLean.Tensor.ReduceOrder` (a left fold, pairwise, blocked,
strided lanes, halving, split, reversed, or any given tree, `ofTree`), and its ordered reduction
`Tensor.reduce op x dims keepdim h order` folds each fiber along that order's tree. At FloatLib's
words, whose `+` is `Model.add`, that is the kernel's sum bit for bit once the kernel's order is
written as a `ReduceOrder` (TorchLean's `reduce_sum_apply_eq_fold`); no op is defined again here.
This module bounds the result against TorchLean's real reductions, for every order, shape and
axes.

* `rowOf x dims keepdim o`: the entries of the fiber of `x` that output coordinate `o` of a
  reduction over `dims` reads, numbered in row-major order (TorchLean's `Shape.reduceSource`).
* `fold_sum_error`, in every IEEE format, for every order covering `n` entries (TorchLean's
  `ReduceOrder.Covers`: every entry and the start value once) and words `v`: if the order's sum
  from `+0` is finite, every entry is finite and the sum is within
  `((1 + u) ^ order.depthBound n - 1) · Σ |v i|` of `Σ v i`, with `u` FloatLib's unit roundoff and
  `depthBound` TorchLean's closed-form depth bound (`sum_error` along the order's tree,
  `ReduceOrder.depth_tree_le`).
* `reduce_sum_error`: the same for every entry of TorchLean's ordered sum
  `Tensor.reduce .sum x dims keepdim (order := order)` of a tensor of words, against TorchLean's
  sum of the real values `Tensor.reduce .sum (Tensor.map Model.toReal x) dims keepdim` (the
  left fold over the reals), with the bound TorchLean's sum of the absolute values. The kernel's
  order differs from TorchLean's left fold, so this is a bound, not an equality.
* `outer_sum_error`: the same for every entry of TorchLean's `Tensor.reduceOuterAxis Tensor.sum`
  of a tensor of words over its outer axis of `n` entries (each column added in index order, a
  partial-sum kernel's order), with the bound `(1 + u) ^ n - 1` (TorchLean's left fold,
  `ReduceOrder.fold_leftFold`).
* `tree_sum_error`: the same along any tree over the fiber's indices without a start value (a
  warp's butterfly, a block's halving rounds), with the tree's depth for the order's bound.
* `reduce_max_eq`, in every format, for every tree over the fiber's indices (each once), the order
  of any max reduction without a start value: on finite entries the tree's maximum by FloatLib's
  `Model.maximumNumber` (LLVM's `maxnum`) is finite and its real value is TorchLean's maximum
  `Tensor.reduce .max (Tensor.map Model.toReal x) dims keepdim` over the reals, exactly, in every
  order (`max_exact`). As a word the maximum is order-free up to NaNs
  (`MojoProof.Sem.number?_eval_extremum`).

What is proved for all programs: every theorem here, for every format, shape, axes, order and
tensor. That a kernel's run computes TorchLean's ordered reduction in a given order is a premise
of a use. scripts/sweep_ml.py's `partials` rows (the partial-sum kernels proved Sound at one launch
against `Tensor.reduceOuterAxis Tensor.sum` by scripts/sweep_sound.py) use `outer_sum_error` at
their launch; nothing else uses these yet. Nothing is claimed when a sum is infinite
or a NaN. Nothing here is trusted. The instances are in MojoProofTest/SpecReduce.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange
open TorchLean TorchLean.Tensor

variable {fmt : FloatFormat}

/-- The entries of the fiber of `x` that output coordinate `o` of a reduction over the axes `dims`
reads, numbered `0, …, n - 1` in row-major order of `x`: TorchLean's `Shape.reduceSource` at the
row-major coordinate `Shape.Coord.unlinearize i`. -/
def rowOf {α : Type} [Storage α] {s : Shape} (x : Tensor α s) (dims : List (Fin s.rank))
    (keepdim : Bool) (o : (s.reduce dims keepdim).Coord) :
    Fin (Shape.size (s.selectAxes dims)) → α :=
  fun i => x (s.reduceSource dims keepdim o (Shape.Coord.unlinearize i))

/-- **A sum in any order within its depth bound.** In every IEEE format, for every TorchLean order
`order` that covers `n` entries and words `v`: if `order.fold n (· + ·) 0 v`, the order's sum from
`+0` by FloatLib's `Model.add`, is finite, every `v i` is finite and the sum is within
`((1 + u) ^ order.depthBound n - 1) · Σ_i |v i|` of `Σ_i v i`, with `u` FloatLib's unit roundoff
`Model.unitRoundoffAt fmt` (`sum_error` along `order.tree n`, `ReduceOrder.depth_tree_le`). -/
theorem fold_sum_error (hfmt : fmt.isIEEE = true) (order : ReduceOrder) {n : Nat}
    (hc : order.Covers n) (v : Fin n → Model fmt)
    (h : (order.fold n (· + ·) 0 v).isFinite = true) :
    (∀ i, (v i).isFinite = true) ∧
      |(order.fold n (· + ·) 0 v).toReal - ∑ i, (v i).toReal| ≤
        ((1 + Model.unitRoundoffAt fmt) ^ order.depthBound n - 1) * ∑ i, |(v i).toReal| := by
  obtain ⟨hf, e⟩ := sum_error hfmt (order.tree n) (fun o => o.elim 0 v) hc h
  have hs : ∀ g : Option (Fin n) → ℝ,
      ((none :: (List.finRange n).map some).map g).sum = g none + ∑ i, g (some i) := by
    intro g
    rw [List.map_cons, List.sum_cons, List.map_map, Fin.sum_univ_def]
    rfl
  have hz : (0 : Model fmt).toReal = 0 := Model.toReal_posZero fmt
  rw [hs, hs] at e
  simp only [Option.elim, hz, abs_zero, zero_add] at e
  refine ⟨fun i => hf (some i) (List.mem_cons_of_mem _
    (List.mem_map_of_mem (List.mem_finRange i))), e.trans ?_⟩
  refine mul_le_mul_of_nonneg_right ?_ (Finset.sum_nonneg fun _ _ => abs_nonneg _)
  exact sub_le_sub_right (pow_le_pow_right₀ (by linarith [Model.unitRoundoffAt_pos fmt])
    (order.depth_tree_le n)) 1

/-- **TorchLean's ordered sum of words against its real sum.** In every IEEE format, for every
shape `s`, axes `dims`, `keepdim`, order `order` covering the fibers, tensor of words `x` and
output coordinate `o`: if entry `o` of TorchLean's sum of `x` over `dims` in the order `order`
(each fiber folded by FloatLib's `Model.add` from `+0` along the order's tree, the kernel's sum bit
for bit when `order` is the kernel's order) is finite, its real value is within
`((1 + u) ^ order.depthBound n - 1) · A` of entry `o` of TorchLean's sum of the real values,
`Tensor.reduce .sum (Tensor.map Model.toReal x)`, where `A` is entry `o` of TorchLean's sum of the
absolute values, `n` the fiber's size and `u` FloatLib's unit roundoff (`fold_sum_error`). -/
theorem reduce_sum_error (hfmt : fmt.isIEEE = true) {s : Shape} (order : ReduceOrder)
    (x : Tensor (Model fmt) s) (dims : List (Fin s.rank)) (keepdim : Bool)
    (o : (s.reduce dims keepdim).Coord) (hc : order.Covers (Shape.size (s.selectAxes dims)))
    (h : ((reduce .sum x dims keepdim (order := order)) o).isFinite = true) :
    |((reduce .sum x dims keepdim (order := order)) o).toReal -
        (reduce .sum (Tensor.map Model.toReal x) dims keepdim) o| ≤
      ((1 + Model.unitRoundoffAt fmt) ^ order.depthBound (Shape.size (s.selectAxes dims)) - 1) *
        (reduce .sum (Tensor.map (fun a => |Model.toReal a|) x) dims keepdim) o := by
  rw [reduce_sum_apply_eq_fold] at h ⊢
  have e := (fold_sum_error hfmt order hc _ h).2
  simp only [Fin.sum_univ_def, List.sum_eq_foldl, List.foldl_map] at e
  simp only [reduce_sum_apply, Tensor.map_apply]
  exact e

/-- **A sum along any tree is within its depth of TorchLean's real sum.** In every IEEE format,
for every shape `s`, axes `dims`, `keepdim`, output coordinate `o`, tensor of words `x` and tree
`t` whose leaves are the fiber's indices, each once (a kernel's order without a start value, as a
warp's butterfly or a block's halving rounds): if the tree's sum by FloatLib's `Model.add` of the
fiber's words is finite, its real value is within `((1 + u) ^ t.depth - 1) · A` of entry `o` of
TorchLean's sum of the real values, `Tensor.reduce .sum (Tensor.map Model.toReal x)`, where `A`
is entry `o` of TorchLean's sum of the absolute values and `u` FloatLib's unit roundoff
(`sum_error`). -/
theorem tree_sum_error (hfmt : fmt.isIEEE = true) {s : Shape} (x : Tensor (Model fmt) s)
    (dims : List (Fin s.rank)) (keepdim : Bool) (o : (s.reduce dims keepdim).Coord)
    (t : ReductionTree (Fin (Shape.size (s.selectAxes dims))))
    (hp : t.leaves.Perm (List.finRange _))
    (h : (t.eval (fun a b => Model.add a b) (rowOf x dims keepdim o)).isFinite = true) :
    |(t.eval (fun a b => Model.add a b) (rowOf x dims keepdim o)).toReal -
        (reduce .sum (Tensor.map Model.toReal x) dims keepdim) o| ≤
      ((1 + Model.unitRoundoffAt fmt) ^ t.depth - 1) *
        (reduce .sum (Tensor.map (fun a => |Model.toReal a|) x) dims keepdim) o := by
  obtain ⟨-, e⟩ := sum_error hfmt t _ hp h
  simp only [List.sum_eq_foldl, List.foldl_map] at e
  simp only [reduce_sum_apply, Tensor.map_apply]
  exact e

/-- **TorchLean's sum over the outer axis of words against its real sum.** In every IEEE format,
for every `n`, inner shape `inner`, tensor of words `x : Tensor (Model fmt) (n :: inner)` and
coordinate `c` of `inner`: if entry `c` of TorchLean's `Tensor.reduceOuterAxis Tensor.sum x` (the
`n` words along the outer axis through `c` added from `+0` in index order by FloatLib's
`Model.add`, a partial-sum kernel's order) is finite, its real value is within
`((1 + u) ^ n - 1) · A` of entry `c` of
`Tensor.reduceOuterAxis Tensor.sum (Tensor.map Model.toReal x)`, where `A` is entry `c` of the
same sum of the absolute values and `u` FloatLib's unit roundoff
(`fold_sum_error` at TorchLean's left fold, `ReduceOrder.fold_leftFold`). -/
theorem outer_sum_error (hfmt : fmt.isIEEE = true) {n : Nat} {inner : Shape}
    (x : Tensor (Model fmt) (n :: inner)) (c : inner.Coord)
    (h : (reduceOuterAxis (fun y => Tensor.sum y) x c).isFinite = true) :
    |(reduceOuterAxis (fun y => Tensor.sum y) x c).toReal -
        reduceOuterAxis (fun y => Tensor.sum y) (Tensor.map Model.toReal x) c| ≤
      ((1 + Model.unitRoundoffAt fmt) ^ n - 1) *
        reduceOuterAxis (fun y => Tensor.sum y) (Tensor.map (fun a => |Model.toReal a|) x) c := by
  have e := fold_sum_error hfmt .leftFold (ReduceOrder.covers_leftFold n) fun i => x (i, c)
  simp only [ReduceOrder.fold_leftFold, Fin.sum_univ_def, List.sum_eq_foldl, List.foldl_map] at e
  simp only [reduceOuterAxis_apply, Tensor.sum_eq_foldl, foldl_ofFn, Tensor.map_apply] at h ⊢
  exact (e h).2

/-- Over the reals, the left fold of `max` from `a` is at least `a` and every entry, and is `a`
or an entry. -/
private theorem foldl_max (a : ℝ) (l : List ℝ) :
    a ≤ l.foldl max a ∧ (∀ y ∈ l, y ≤ l.foldl max a) ∧ (l.foldl max a = a ∨ l.foldl max a ∈ l) := by
  induction l generalizing a with
  | nil => exact ⟨le_rfl, by simp, .inl rfl⟩
  | cons y l ih =>
    obtain ⟨h1, h2, h3⟩ := ih (max a y)
    simp only [List.foldl_cons, List.mem_cons, forall_eq_or_imp]
    refine ⟨(le_max_left a y).trans h1, ⟨(le_max_right a y).trans h1, h2⟩, ?_⟩
    rcases h3 with e | e
    · rw [e]
      exact (max_choice a y).imp id .inl
    · exact .inr (.inr e)

/-- Over the reals, an entry of TorchLean's maximum over nonempty axes is one of the fiber's
entries and at least every one. -/
private theorem reduce_max_real {s : Shape} (x : Tensor ℝ s) (dims : List (Fin s.rank))
    (keepdim : Bool) (hd : ∀ d ∈ dims, 0 < s.extent d) (o : (s.reduce dims keepdim).Coord) :
    (∃ k, (reduce .max x dims keepdim (fun _ => hd)) o = rowOf x dims keepdim o k) ∧
      ∀ i, rowOf x dims keepdim o i ≤ (reduce .max x dims keepdim (fun _ => hd)) o := by
  have hn := Shape.size_selectAxes_pos hd
  rw [reduce_max_apply]
  simp only [Context.maximum_real]
  rw [← List.foldl_map (g := max)]
  obtain ⟨h1, h2, h3⟩ := foldl_max (rowOf x dims keepdim o ⟨0, hn⟩)
    ((List.finRange (Shape.size (s.selectAxes dims) - 1)).map
      fun i : Fin (Shape.size (s.selectAxes dims) - 1) =>
        rowOf x dims keepdim o ⟨i + 1, Nat.add_lt_of_lt_sub i.2⟩)
  refine ⟨?_, fun i => ?_⟩
  · rcases h3 with e | e
    · exact ⟨_, e⟩
    · obtain ⟨j, -, e⟩ := List.mem_map.1 e
      exact ⟨_, e.symm⟩
  · rcases i with ⟨i, hi⟩
    cases i with
    | zero => exact h1
    | succ j =>
      exact h2 _ (List.mem_map.2 ⟨⟨j, by omega⟩, List.mem_finRange _, rfl⟩)

/-- **A maximum in any order is TorchLean's real maximum.** In every format, for every shape `s`,
nonempty axes `dims`, `keepdim`, output coordinate `o`, tensor of words `x` finite on the fiber
and tree `t` whose leaves are the fiber's indices, each once (the order of any max reduction
without a start value: a loop, a warp's shuffles, a block's halving rounds): the tree's maximum
by FloatLib's `Model.maximumNumber` of the fiber's words is finite and its real value is entry
`o` of TorchLean's maximum of the real values, `Tensor.reduce .max (Tensor.map Model.toReal x)`,
in every order exactly (`max_exact`). -/
theorem reduce_max_eq {s : Shape} (x : Tensor (Model fmt) s) (dims : List (Fin s.rank))
    (keepdim : Bool) (hd : ∀ d ∈ dims, 0 < s.extent d) (o : (s.reduce dims keepdim).Coord)
    (t : ReductionTree (Fin (Shape.size (s.selectAxes dims))))
    (hp : t.leaves.Perm (List.finRange _))
    (hx : ∀ i, (rowOf x dims keepdim o i).isFinite = true) :
    (t.eval (fun a b => Model.maximumNumber a b) (rowOf x dims keepdim o)).isFinite = true ∧
      (t.eval (fun a b => Model.maximumNumber a b) (rowOf x dims keepdim o)).toReal =
        (reduce .max (Tensor.map Model.toReal x) dims keepdim (fun _ => hd)) o := by
  obtain ⟨hf, ⟨k, -, hk⟩, hle⟩ := max_exact t (rowOf x dims keepdim o) fun j _ => hx j
  obtain ⟨⟨k', hk'⟩, hle'⟩ := reduce_max_real (Tensor.map Model.toReal x) dims keepdim hd o
  have hr : ∀ i, rowOf (Tensor.map Model.toReal x) dims keepdim o i =
      (rowOf x dims keepdim o i).toReal := fun i => Tensor.map_apply _ _ _
  refine ⟨hf, le_antisymm ?_ ?_⟩
  · rw [hk, ← hr]
    exact hle' k
  · rw [hk', hr]
    exact hle k' (hp.mem_iff.2 (List.mem_finRange k'))

end MojoProof.Float
