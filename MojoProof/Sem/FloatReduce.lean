import MojoProof.Sem.Float
import FloatLib.Floats.Formats.BinaryInterchange.Reduction.Tree.Extrema

/-!
# The float max and min reductions

`llvm.vector.reduce.fmax` and `llvm.vector.reduce.fmin` at every float vector type. LangRef
("'llvm.vector.reduce.fmax.*' Intrinsic"):

> The 'llvm.vector.reduce.fmax.*' intrinsics do a floating-point MAX reduction of a vector,
> returning the result as a scalar. The return type matches the element-type of the vector input.
> This instruction has the same comparison and nsz semantics as the 'llvm.maxnum.*' intrinsic.
> The reduction is performed in a non-deterministic order. This is only observable if one of the
> inputs is a signaling NaN. For example, if a reduction is performed over <sNaN, 0.0, 1.0>, then
> all of NaN, 0.0 and 1.0 are possible results, depending on which order is picked.

`llvm.vector.reduce.fmin` reads the same with MIN and `llvm.minnum`.

The order matters only through NaNs, so this module does both of the following.

* As a number the reduction is order-free (`number?_eval_extremum`). Every schedule over a
  permutation of the elements gives the same number, or a NaN for every schedule. This holds when
  each node agrees as a number with IEEE 754-2019 `maximumNumber` / `minimumNumber` (`extremum`).
* As a word it is a relation over orders. Which NaN comes out depends on the order. With a
  signaling NaN element, so does whether a NaN comes out at all. So `reduceMaxnum` gives the word
  for an oracle number `n`, and `exists_reduceMaxnum` proves that the words over all `n` include
  the result of every schedule:
  * with no signaling element, every schedule whose nodes agree with `extremum` as numbers;
  * with a signaling element, every schedule whose nodes return an operand or a NaN.

The first case covers LangRef's schedules. By LangRef's NaN rules ("Behavior of Floating-Point
NaN values": "Signaling NaN outputs can only occur if they are provided as an input value"), no
node of such a schedule sees a signaling NaN. A node then returns `maxnum`'s IEEE result, or a NaN
in place of a NaN result. The second case covers `llvm.maxnum`'s signaling-NaN rule: a NaN, or
the result for a quiet NaN.

`exists_reduceMaxnum_extremum` is the instance in which every node is the IEEE operation. The
values of `reduceMaxnum` go beyond LangRef in one way: a NaN result may be any NaN, a signaling
one included (`deliver`, TRUST T7).

The theorems cover every format, every vector length and every schedule (any binary tree whose
leaves are a permutation of the elements). `Sem.intrinsic` applies `reduceMaxnum` to the thread's
oracle number. `nnan` and `ninf` poison as for every float operation (`withFlags`). The semantics
refuses `nsz`, and with it `fast` (`FastMath.check`), as for `llvm.maxnum`.
-/

namespace MojoProof.Sem

open FloatLib FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange

variable {fmt : FloatFormat}

/-- The IEEE 754-2019 operation of `llvm.maxnum` (`max`) or `llvm.minnum` on two operands that
are not signaling NaNs: `maximumNumber` or `minimumNumber`. -/
def extremum (max : Bool) (x y : Model fmt) : Model fmt :=
  if max then Model.maximumNumber x y else Model.minimumNumber x y

/-- `extremum` returns one of its operands or a NaN, for every pair of operands. -/
theorem extremum_eq_or (max : Bool) (x y : Model fmt) :
    extremum max x y = x ∨ extremum max x y = y ∨ (extremum max x y).isNaN = true := by
  cases hx : x.isNaN <;> cases hy : y.isNaN <;> cases max <;> simp only [extremum] <;>
    simp only [Bool.false_eq_true, ↓reduceIte]
  · rw [Model.minimumNumber_eq_minimum_of_not_isNaN x y hx hy,
      Model.minimum_eq_ite_totalOrder x y hx hy]
    split <;> simp
  · rw [Model.maximumNumber_eq_maximum_of_not_isNaN x y hx hy,
      Model.maximum_eq_ite_totalOrder x y hx hy]
    split <;> simp
  · simp [Model.minimumNumber_of_isNaN_right x y hx hy]
  · simp [Model.maximumNumber_of_isNaN_right x y hx hy]
  · simp [Model.minimumNumber_of_isNaN_left x y hx hy]
  · simp [Model.maximumNumber_of_isNaN_left x y hx hy]
  · simp [Model.minimumNumber_of_isNaN_both x y hx hy, Model.isNaN_bothNaNNumber hx hy]
  · simp [Model.maximumNumber_of_isNaN_both x y hx hy, Model.isNaN_bothNaNNumber hx hy]

/-- `llvm.vector.reduce.fmax` (`max`) or `llvm.vector.reduce.fmin` of the elements `x :: xs`,
given the oracle number `n`.

* When some element is a signaling NaN and `n` is odd, the value is the element at index
  `n / 2 % (xs.length + 1)`. A NaN element is replaced by the NaN that `n / 2 / (xs.length + 1)`
  selects (`deliver`).
* Otherwise the value is the IEEE reduction in element order, `xs.foldl (extremum max) x`. A NaN
  result is replaced by the NaN that `n / 2` selects.

`exists_reduceMaxnum` proves that these values include every schedule's result. -/
def reduceMaxnum (max : Bool) (x : Model fmt) (xs : List (Model fmt)) (n : Nat) : Model fmt :=
  if (x :: xs).any (·.isSignaling) && n % 2 == 1 then
    deliver ((x :: xs).getD (n / 2 % (xs.length + 1)) x) (n / 2 / (xs.length + 1))
  else deliver (xs.foldl (extremum max) x) (n / 2)

/-- As a number, `extremum` merges its operands as numbers, by `totalOrder`. -/
private theorem number?_extremum (max : Bool) (x y : Model fmt) :
    Model.number? (extremum max x y) =
      Option.merge (fun a b => if max then (if Model.totalOrder b a then a else b)
        else (if Model.totalOrder a b then a else b)) (Model.number? x) (Model.number? y) := by
  cases max
  · exact Model.number?_minimumNumber x y
  · exact Model.number?_maximumNumber x y

/-- A schedule whose nodes agree with `extremum` as numbers gives, as a number, the result of the
same schedule with `extremum` at every node. -/
private theorem number?_eval_eq (max : Bool) {t : Numerics.ReductionTree (Model fmt)}
    {op : Model fmt → Model fmt → Model fmt}
    (hop : t.AllNodes op id
      (fun a b => Model.number? (op a b) = Model.number? (extremum max a b))) :
    Model.number? (t.eval op id) = Model.number? (t.eval (extremum max) id) := by
  induction t with
  | leaf _ => rfl
  | node a b iha ihb =>
    obtain ⟨ha, hb, h⟩ := hop
    simp only [Numerics.ReductionTree.eval] at h ⊢
    rw [h, number?_extremum, number?_extremum, iha ha, ihb hb]

/-- **The max and min reductions are order-free as numbers.** Every schedule `t` over a
permutation of the elements `x :: xs` whose nodes agree with `extremum max` as numbers gives the
same number as the IEEE reduction in element order, or a NaN when that one is a NaN. This holds
for every format and every length. -/
theorem number?_eval_extremum {t : Numerics.ReductionTree (Model fmt)} {x : Model fmt}
    {xs : List (Model fmt)} (hp : t.leaves.Perm (x :: xs)) (max : Bool)
    {op : Model fmt → Model fmt → Model fmt}
    (hop : t.AllNodes op id
      (fun a b => Model.number? (op a b) = Model.number? (extremum max a b))) :
    Model.number? (t.eval op id) = Model.number? (xs.foldl (extremum max) x) := by
  rw [number?_eval_eq max hop]
  have hl : t.leaves.Perm (Numerics.ReductionTree.leftChain x xs).leaves := by
    rw [Numerics.ReductionTree.leaves_leftChain]; exact hp
  cases max
  · have e : extremum (fmt := fmt) false = fun a b => Model.minimumNumber a b := by
      funext a b; simp [extremum]
    rw [e, Model.ReductionTree.number?_eval_minimumNumber_of_perm hl id,
      Numerics.ReductionTree.eval_leftChain]
    rfl
  · have e : extremum (fmt := fmt) true = fun a b => Model.maximumNumber a b := by
      funext a b; simp [extremum]
    rw [e, Model.ReductionTree.number?_eval_maximumNumber_of_perm hl id,
      Numerics.ReductionTree.eval_leftChain]
    rfl

/-- Every word equal as a number to the IEEE reduction in element order is a value of
`reduceMaxnum`, at an even oracle number. -/
private theorem exists_reduceMaxnum_of_number? (max : Bool) {x : Model fmt}
    {xs : List (Model fmt)} {r : Model fmt}
    (h : Model.number? r = Model.number? (xs.foldl (extremum max) x)) :
    ∃ n, reduceMaxnum max x xs n = r := by
  -- at the oracle number `2 * k`, the IEEE reduction in element order with the NaN `k` selects
  have even (k : Nat) : reduceMaxnum max x xs (2 * k) = deliver (xs.foldl (extremum max) x) k := by
    unfold reduceMaxnum
    rw [ite_eq_right (by simp), Nat.mul_div_cancel_left _ (by decide)]
  cases hf : (xs.foldl (extremum max) x).isNaN
  · rw [Model.number?_of_isNaN_eq_false hf] at h
    cases hr : r.isNaN
    · rw [Model.number?_of_isNaN_eq_false hr] at h
      exact ⟨2 * 0, by rw [even, deliver_of_isNaN_eq_false hf, Option.some.inj h]⟩
    · rw [Model.number?_of_isNaN hr] at h
      cases h
  · rw [Model.number?_of_isNaN hf] at h
    cases hr : r.isNaN
    · rw [Model.number?_of_isNaN_eq_false hr] at h
      cases h
    · obtain ⟨k, hk⟩ := exists_deliver hf hr
      exact ⟨2 * k, by rw [even, hk]⟩

/-- With a signaling element, every element and every NaN is a value of `reduceMaxnum`, at an
odd oracle number. -/
private theorem exists_reduceMaxnum_of_signaling (max : Bool) {x : Model fmt}
    {xs : List (Model fmt)} (hs : (x :: xs).any (·.isSignaling) = true) {r : Model fmt}
    (hr : r ∈ x :: xs ∨ r.isNaN = true) : ∃ n, reduceMaxnum max x xs n = r := by
  -- at the oracle number `2 * (i + (xs.length + 1) * k) + 1`, element `i` with the NaN `k` selects
  have odd {i : Nat} (hi : i < xs.length + 1) (k : Nat) :
      reduceMaxnum max x xs (2 * (i + (xs.length + 1) * k) + 1) =
        deliver ((x :: xs).getD i x) k := by
    have h2 : (2 * (i + (xs.length + 1) * k) + 1) / 2 = i + (xs.length + 1) * k := by omega
    unfold reduceMaxnum
    rw [ite_eq_left (by simp only [hs, Bool.true_and, beq_iff_eq]; omega), h2,
      Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hi, Nat.add_mul_div_left _ _ (by omega),
      Nat.div_eq_of_lt hi, Nat.zero_add]
  have nan : r.isNaN = true → ∃ n, reduceMaxnum max x xs n = r := by
    intro hn
    obtain ⟨s, hsm, hss⟩ := List.any_eq_true.mp hs
    obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp hsm
    obtain ⟨k, hk⟩ := exists_deliver (Model.isNaN_of_isSignaling hss) hn
    exact ⟨_, by rw [odd hi k, List.getD_eq_getElem _ _ hi, hk]⟩
  rcases hr with hm | hn
  · cases hn : r.isNaN
    · obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp hm
      exact ⟨_, by rw [odd hi 0, List.getD_eq_getElem _ _ hi,
        deliver_of_isNaN_eq_false hn]⟩
    · exact nan hn
  · exact nan hn

/-- A schedule whose nodes return an operand or a NaN returns one of its leaves or a NaN. -/
private theorem eval_mem_or_isNaN {t : Numerics.ReductionTree (Model fmt)}
    {op : Model fmt → Model fmt → Model fmt}
    (h : t.AllNodes op id (fun a b => op a b = a ∨ op a b = b ∨ (op a b).isNaN = true)) :
    t.eval op id ∈ t.leaves ∨ (t.eval op id).isNaN = true := by
  induction t with
  | leaf x => exact .inl (List.mem_singleton_self x)
  | node a b iha ihb =>
    obtain ⟨ha, hb, hn⟩ := h
    simp only [Numerics.ReductionTree.eval, Numerics.ReductionTree.leaves, List.mem_append]
      at hn ⊢
    rcases hn with e | e | e
    · rw [e]
      rcases iha ha with m | m
      · exact .inl (.inl m)
      · exact .inr m
    · rw [e]
      rcases ihb hb with m | m
      · exact .inl (.inr m)
      · exact .inr m
    · exact .inr e

/-- **Every schedule's result is a value of `reduceMaxnum`.** Let `t` be a schedule (a binary
tree) whose leaves are a permutation of the elements `x :: xs`, with the operation `op` at its
nodes.

* With no signaling element, its nodes must agree with `extremum max` as numbers. Every schedule
  of LangRef's `llvm.vector.reduce.fmax` / `fmin` does.
* With a signaling element, its nodes must return an operand or a NaN, as `llvm.maxnum` does.

Then some oracle number `n` makes `reduceMaxnum max x xs n` the schedule's result. This holds
for every format and every length. -/
theorem exists_reduceMaxnum {t : Numerics.ReductionTree (Model fmt)} {x : Model fmt}
    {xs : List (Model fmt)} (hp : t.leaves.Perm (x :: xs)) (max : Bool)
    {op : Model fmt → Model fmt → Model fmt}
    (hop : (x :: xs).any (·.isSignaling) = false →
      t.AllNodes op id (fun a b => Model.number? (op a b) = Model.number? (extremum max a b)))
    (hsel : (x :: xs).any (·.isSignaling) = true →
      t.AllNodes op id (fun a b => op a b = a ∨ op a b = b ∨ (op a b).isNaN = true)) :
    ∃ n, reduceMaxnum max x xs n = t.eval op id := by
  cases hs : (x :: xs).any (·.isSignaling)
  · exact exists_reduceMaxnum_of_number? max (number?_eval_extremum hp max (hop hs))
  · exact exists_reduceMaxnum_of_signaling max hs
      ((eval_mem_or_isNaN (hsel hs)).imp_left fun m => hp.subset m)

/-- The IEEE reduction by `maximumNumber` (`max`) or `minimumNumber`, in every order over a
permutation of the elements, is a value of `reduceMaxnum`. This holds with or without signaling
elements, for every format and every length. -/
theorem exists_reduceMaxnum_extremum {t : Numerics.ReductionTree (Model fmt)} {x : Model fmt}
    {xs : List (Model fmt)} (hp : t.leaves.Perm (x :: xs)) (max : Bool) :
    ∃ n, reduceMaxnum max x xs n = t.eval (extremum max) id :=
  exists_reduceMaxnum hp max (fun _ => .of_forall _ _ _ fun _ _ => rfl)
    (fun _ => .of_forall _ _ _ (extremum_eq_or max))

end MojoProof.Sem
