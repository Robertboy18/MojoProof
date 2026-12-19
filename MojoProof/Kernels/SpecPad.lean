import MojoProof.Kernels.SpecTorch

/-!
# The pad spec against TorchLean's `pad`

A padded copy writes a source tensor into a larger destination: the destination's cell at an
index that the padding's low, high and interior counts map back into the source holds that
source cell, and every other cell (the padding) keeps what the destination held before the run.
This module states that as a byte spec, `Spec.padAt`, for every shape and every padding, and
proves it against TorchLean's `Tensor.pad` (MojoProof/Kernels/SpecTorch.lean reads the bytes as
tensors).

* `MojoProof.Sem.Spec.digit P j k` is index `k` of the row-major position `j` of shape `P`, and
  `Spec.lin s f` the row-major position of the indices `f` in shape `s`. For every shape and
  coordinate `c`, `Spec.digit_equivFin` and `Spec.lin_index` say they agree with TorchLean's
  `Shape.Coord.equivFin` and `Shape.Coord.index`.
* `Spec.padAt src dst w n s low high interior bs₀ bs`: every destination cell `j < n` of `w` bytes
  in `bs` exists; when the indices of `j` in the padded shape `s.pad low high interior` are each
  `low d + (interior d + 1) * i` with `i` below the source's extent (`Spec.padIn`), it holds the
  source's cell at the row-major position of those `i` in `bs₀` (`Spec.padSrc`); otherwise it
  holds the destination's own cell `j` in `bs₀`. At a `Kernel.Sound` theorem `bs₀` is the
  launch's memory's blocks.
* `Spec.holds_pad`: for every layout, type, codec, blocks, width, count `n`, shape `s`, padding
  `low high interior`, tensor `x` and value `v`, `Spec.padAt` with a source holding `x` in `bs₀`
  and a destination holding `Tensor.full (s.pad low high interior) v` in `bs₀` gives a destination
  holding the first `n` entries of TorchLean's `Tensor.pad x low high interior v` in `bs`.
* `Kernel.Sound.pad`: a kernel sound for `Spec.padAt` is sound for that TorchLean relation, at
  every program, kernel, launch, arguments, memory and admission.

What is proved for all programs: `Spec.holds_pad` and `Kernel.Sound.pad`, for every shape, rank,
padding, element type and codec. A sweep row's use is at one launch, arguments and memory. The
padding cells are the destination's cells before the run: a kernel that does not write them is
TorchLean's pad when the destination held `v` there, which the premise on the destination states.
Nothing here is trusted. The tests are MojoProofTest/SpecPad.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **Index `k` of row-major position `j` in shape `P`**: the outermost index is `j` divided by
the size of the inner axes; an inner index is that of the remainder in the inner shape. `0` past
the last axis. -/
def digit : List Nat → Nat → Nat → Nat
  | [], _, _ => 0
  | _ :: P, j, 0 => j / Shape.size P
  | _ :: P, j, k + 1 => digit P (j % Shape.size P) k

/-- **The row-major position of the indices `f` in shape `s`**: `f 0` times the size of the inner
axes, plus the position of the remaining indices in the inner shape. -/
def lin : List Nat → (Nat → Nat) → Nat
  | [], _ => 0
  | _ :: s, f => f 0 * Shape.size s + lin s fun k => f (k + 1)

/-- **`digit` reads TorchLean's coordinates**, for every shape `P`, coordinate `c` and axis
number `k`: index `k` of `c`'s row-major position (`Shape.Coord.equivFin`) is `c`'s index along
axis `k` (`Shape.Coord.index`, `0` past the last axis). -/
theorem digit_equivFin : ∀ {P : Shape} (c : Shape.Coord P) (k : Nat),
    digit P (Shape.Coord.equivFin P c) k = Shape.Coord.index c k
  | [], _, _ => rfl
  | _ :: P, (i, c), k => by
    have hv : ((Shape.Coord.equivFin (_ :: P) (i, c) : Fin _) : Nat) =
        (Shape.Coord.equivFin P c : Nat) + Shape.size P * i.val :=
      Shape.Coord.linearize_cons_val i c
    have hr := (Shape.Coord.equivFin P c).isLt
    cases k with
    | zero =>
      simp only [digit, hv, Shape.Coord.index_zero]
      rw [Nat.add_mul_div_left _ _ (by omega), Nat.div_eq_of_lt hr, Nat.zero_add]
    | succ k =>
      simp only [digit, hv, Shape.Coord.index_cons_succ]
      rw [Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hr]
      exact digit_equivFin c k

/-- **`lin` reads only the indices below the rank**, for every shape `s` and index functions `f`,
`g` that agree at every axis number below `s`'s length. -/
theorem lin_congr : ∀ {s : List Nat} {f g : Nat → Nat}, (∀ k < s.length, f k = g k) →
    lin s f = lin s g
  | [], _, _, _ => rfl
  | _ :: s, f, g, h => by
    simp only [lin]
    rw [h 0 (by simp), lin_congr (s := s) fun k hk => h (k + 1) (by simp; omega)]

/-- **`lin` is TorchLean's row-major position**, for every shape `s` and coordinate `c`: the
position of `c`'s indices (`Shape.Coord.index`) is `Shape.Coord.equivFin s c`. -/
theorem lin_index : ∀ {s : Shape} (c : Shape.Coord s),
    lin s (Shape.Coord.index c) = Shape.Coord.equivFin s c
  | [], c => by
    have := (Shape.Coord.equivFin [] c).isLt
    simp only [Shape.size_nil] at this
    simp only [lin]
    omega
  | _ :: s, (i, c) => by
    have hv : ((Shape.Coord.equivFin (_ :: s) (i, c) : Fin _) : Nat) =
        (Shape.Coord.equivFin s c : Nat) + Shape.size s * i.val :=
      Shape.Coord.linearize_cons_val i c
    simp only [lin, Shape.Coord.index_zero, Shape.Coord.index_cons_succ]
    rw [lin_index c, hv, Nat.mul_comm, Nat.add_comm]

/-- A function on the axes of a rank-`r` shape as a function on axis numbers, `0` past the
last axis. -/
def axisFn {r : Nat} (f : Fin r → Nat) (k : Nat) : Nat :=
  if h : k < r then f ⟨k, h⟩ else 0

/-- **The indices `f` of a padded shape lie on the source**, for every source shape `S` and low
and interior counts `lo`, `it` by axis number: along every axis `k` of `S`, `f k` is
`lo k + (it k + 1) * i` for an `i` below `S`'s extent. -/
def padIn (S : List Nat) (lo it f : Nat → Nat) : Bool :=
  (List.range S.length).all fun k => decide (lo k ≤ f k) &&
    (f k - lo k) % (it k + 1) == 0 && decide ((f k - lo k) / (it k + 1) < S.getD k 0)

/-- The source indices of the padded indices `f`: `(f k - lo k) / (it k + 1)` along axis `k`. -/
def padSrc (lo it f : Nat → Nat) (k : Nat) : Nat :=
  (f k - lo k) / (it k + 1)

/-- **The pad spec from the launch's blocks**, for every source block `src`, destination block
`dst`, cell width `w`, count `n`, shape `s`, padding `low`, `high`, `interior` and blocks `bs₀`,
`bs`: every destination cell `j < n` of `bs` exists; it holds the source's cell at the row-major
position of the source indices (`padSrc`) of `j`'s indices in `s.pad low high interior` in `bs₀`
when those lie on the source (`padIn`), else the destination's cell `j` of `bs₀`. -/
def padAt (src dst w n : Nat) (s : Shape) (low high interior : Fin s.rank → Nat)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => (cell bs dst w j).isSome &&
    cell bs dst w j ==
      if padIn s (axisFn low) (axisFn interior) (digit (s.pad low high interior) j) then
        cell bs₀ src w (lin s (padSrc (axisFn low) (axisFn interior)
          (digit (s.pad low high interior) j)))
      else cell bs₀ dst w j

variable {α : Type} [Storage α] {l : Layout} {t : Ty} {enc : α → Val}
  {bs : Nat → Option Block}

/-- **`padIn` is the condition of TorchLean's `pad`**, for every shape `s`, padding `low`, `high`,
`interior` and coordinate `i` of `s.pad low high interior`: `padIn` at `i`'s indices holds iff
along every axis `d` the index is at least `low d`, its distance from `low d` a multiple of
`interior d + 1`, and the quotient below `s`'s extent. -/
theorem padIn_iff {s : Shape} {low high interior : Fin s.rank → Nat}
    (i : Shape.Coord (s.pad low high interior)) :
    padIn s (axisFn low) (axisFn interior) (Shape.Coord.index i) = true ↔
      ∀ d, low d ≤ (Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val ∧
        ((Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val - low d) %
          (interior d + 1) = 0 ∧
        ((Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val - low d) /
          (interior d + 1) < s.extent d := by
  have hg : ∀ d : Fin s.rank,
      (Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val =
        Shape.Coord.index i d.val := fun d => by rw [Shape.Coord.val_get]; rfl
  have he : ∀ d : Fin s.rank, s.getD d.val 0 = s.extent d := fun d =>
    List.getD_eq_getElem _ _ (d.isLt.trans_eq s.rank_eq_length)
  have hl : ∀ (f : Fin s.rank → Nat) (d : Fin s.rank), axisFn f d.val = f d :=
    fun f d => by simp [axisFn, d.isLt]
  simp only [padIn, List.all_eq_true, List.mem_range, Bool.and_eq_true, decide_eq_true_eq,
    beq_iff_eq]
  constructor
  · intro h d
    have := h d.val d.isLt
    rw [hl, hl, he] at this
    rw [hg]
    exact ⟨this.1.1, this.1.2, this.2⟩
  · intro h k hk
    have := h ⟨k, hk⟩
    rw [hg] at this
    rw [show k = (⟨k, hk⟩ : Fin s.rank).val from rfl, hl, hl, he ⟨k, hk⟩]
    exact ⟨⟨this.1, this.2.1⟩, this.2.2⟩

/-- **The pad spec gives TorchLean's `pad`**, for every layout, type, map `enc`, source `src`,
destination `dst`, width `w`, count `n`, shape `s`, padding `low`, `high`, `interior`, tensor `x`,
value `v` and blocks `bs₀`, `bs`: `Spec.padAt` and, in `bs₀`, a source holding all of `x` and a
destination holding the first `n` entries of `Tensor.full (s.pad low high interior) v` give a
destination holding the first `n` entries of TorchLean's `Tensor.pad x low high interior v` in
`bs`. -/
theorem holds_pad {src dst w n : Nat} {s : Shape} {low high interior : Fin s.rank → Nat}
    {x : Tensor α s} {v : α} {bs₀ : Nat → Option Block}
    (hg : padAt src dst w n s low high interior bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size s) x bs₀)
    (hy : Holds l t enc dst w n (Tensor.full (s.pad low high interior) v) bs₀) :
    Holds l t enc dst w n (Tensor.pad x low high interior v) bs := by
  intro i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  simp only [Bool.and_eq_true, beq_iff_eq] at hj
  have hd : digit (s.pad low high interior) (Shape.Coord.equivFin (s.pad low high interior) i) =
      Shape.Coord.index i :=
    funext (digit_equivFin i)
  rw [hj.2, hd, Tensor.pad_apply]
  by_cases hc : ∀ d, low d ≤ (Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val ∧
      ((Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val - low d) %
        (interior d + 1) = 0 ∧
      ((Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val - low d) /
        (interior d + 1) < s.extent d
  · rw [dite_eq_left hc, ite_eq_left ((padIn_iff i).2 hc)]
    let c : Shape.Coord s := Shape.Coord.ofFun fun d =>
      ⟨((Shape.Coord.get i (d.cast (s.rank_pad low high interior).symm)).val - low d) /
        (interior d + 1), (hc d).2.2⟩
    have hp : lin s (padSrc (axisFn low) (axisFn interior) (Shape.Coord.index i)) =
        Shape.Coord.equivFin s c := by
      rw [← lin_index c]
      refine lin_congr fun k hk => ?_
      have hk' : k < s.rank := hk.trans_eq s.rank_eq_length.symm
      rw [Shape.Coord.index_ofFun]
      simp only [padSrc, axisFn, dite_eq_left hk']
      rw [Shape.Coord.val_get]
      rfl
    rw [hp]
    exact hx c (Shape.Coord.equivFin s c).isLt
  · rw [dite_eq_right hc, ite_eq_right fun h => hc ((padIn_iff i).1 h)]
    have := hy i hi
    rwa [Tensor.full_apply] at this

end Spec

variable {α : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch} {args : List Val}
  {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the pad spec from the launch's blocks is sound for TorchLean's `pad`**,
for every program, kernel, launch, arguments, memory, admission, layout `l`, type `t`, map `enc`,
source, destination, width, count `n`, shape `s`, padding `low`, `high`, `interior` and blocks
`bs₀`: `Kernel.Sound` at `Spec.padAt src dst w n s low high interior bs₀` gives it at "whenever
the source holds a tensor `x` of shape `s` and the destination `Tensor.full` of `v` in `bs₀`, the
destination the run ends with holds the first `n` entries of `Tensor.pad x low high interior v`"
(`Spec.holds_pad`). -/
theorem Kernel.Sound.pad {src dst w n : Nat} {s : Shape} {low high interior : Fin s.rank → Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t : Ty) (enc : α → Val)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.padAt src dst w n s low high interior bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ (x : Tensor α s) (v : α),
      Spec.Holds l t enc src w (Shape.size s) x bs₀ →
      Spec.Holds l t enc dst w n (Tensor.full (s.pad low high interior) v) bs₀ →
      Spec.Holds l t enc dst w n (Tensor.pad x low high interior v) bs) :=
  h.imp fun _ hb _ _ hx hy => Spec.holds_pad hb hx hy

end MojoProof.Sem
