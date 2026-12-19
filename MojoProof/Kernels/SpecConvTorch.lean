import MojoProof.Kernels.SpecConv
import MojoProof.Kernels.SpecGemv

/-!
# The NHWC convolution spec against TorchLean's `conv`

MojoProof/Kernels/SpecConv.lean states a naive NHWC convolution in the kernel's own fold order,
`Spec.convE`: over the filter taps `k < R * S * C` (filter row, column, then the channel
innermost), skipping the taps off the input. TorchLean's `Tensor.conv` (XLA's
`ConvGeneralDilated`) folds over the window's input features first and then its spatial cells, and
adds `0 * w` at a padded tap. This module proves the two equal over every commutative semiring, the
reals included, for every geometry.

* `MojoProof.Sem.Spec.nhwc N H W I R S C F`: the dimension numbers of an `[N, H, W, I]` input and
  an `[R, S, C, F]` filter (the input's batch, feature and spatial positions are its axes 0, 3, 1,
  2; the filter's output feature, input feature and spatial positions its axes 3, 2, 0, 1).
* `Spec.idx_of`, `Spec.get_flat`, `Spec.flat_input`, `Spec.flat_kernel`: a tensor entry at a
  coordinate built from positions (`Shape.Coord.ofPositions`), or at `ConvDims.kernelCoord`, is
  `Spec.flat` at its row-major position.
* `Spec.tap_digits`, `Spec.win_digits`: the filter row, column and channel of tap
  `(r * S + s) * C + c`, and the indices of window cell `(c * R + r) * S + s` in `[C, R, S]`.
* `Spec.convInput_nhwc`: TorchLean's `convInput` at a window cell is the input entry of the
  matching tap (`ConvGeo.inPos`) where the tap lies on the input (`ConvGeo.ok`), else `0`.
* `Spec.foldl_ite_eq`, `Spec.sum_range_mul`: the kernel's fold as a finite sum (TorchLean's by
  `Spec.foldl_add_sum` of MojoProof/Kernels/SpecGemv.lean), and a sum over `A * B` as a double sum.
* `Spec.conv_nhwc`: for every commutative semiring, geometry, input, filter, high padding, valid
  dimension numbers and output coordinate, the entry of `Tensor.conv` at stride `![sh, sw]`, low
  padding `![ph, pw]`, input dilation 1, dilation `![dh, dw]`, `G` feature groups and one batch
  group is `Spec.convE` at the step `s + x * y` from `0`.
* `Spec.convK_conv`: where the output shape of `Tensor.conv` is `[N, P, Q, F]`, `Spec.convK` at
  that step is `Tensor.conv` at every coordinate.

What is proved for all programs: these theorems, for every shape, stride, dilation, low and high
padding, feature group count and commutative semiring. On floats the two folds add in different
orders, so they are not equal there; the kernel's own order is `Spec.convE`.
Nothing here is trusted. The tests are MojoProofTest/SpecConv.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- The dimension numbers of an NHWC input `[N, H, W, I]` and an RSCF filter `[R, S, C, F]`:
the input's batch, feature and two spatial positions are its axes 0, 3, 1 and 2; the filter's
output feature, input feature and two spatial positions are its axes 3, 2, 0 and 1. -/
def nhwc (N H W I R S C F : Nat) : Shape.ConvDims [N, H, W, I] [R, S, C, F] 2 where
  input := (⟨![0, 3, 1, 2], ![0, 2, 3, 1], fun i => by fin_cases i <;> rfl,
    fun i => by fin_cases i <;> rfl⟩ : Fin 4 ≃ Fin 4).trans (finCongr rfl)
  kernel := (⟨![3, 2, 0, 1], ![2, 3, 1, 0], fun i => by fin_cases i <;> rfl,
    fun i => by fin_cases i <;> rfl⟩ : Fin 4 ≃ Fin 4).trans (finCongr rfl)

/-- **The index of a coordinate built from positions**, for every shape `s`, equivalence `e` of
positions and axes, index function `f`, position `p` and axis number `a` with `e p = a`: the index
of `Shape.Coord.ofPositions e f` along axis `a` is `f p`. -/
theorem idx_of {s : Shape} {n : Nat} (e : Fin n ≃ Fin s.rank)
    (f : (p : Fin n) → Fin (s.extent (e p))) (p : Fin n) {a : Nat} (h : (e p).val = a) :
    Shape.Coord.index (Shape.Coord.ofPositions e f) a = (f p).val :=
  h ▸ Shape.Coord.index_ofPositions e f p

/-- **A tensor entry is `flat` at its row-major position**, for every shape `s`, tensor `x`,
default `z` and coordinate `c`: `x c` is `flat x z` at `lin s` of `c`'s indices. -/
theorem get_flat {α : Type} [Storage α] {s : Shape} (x : Tensor α s) (z : α) (c : Shape.Coord s) :
    x c = flat x z (lin s (Shape.Coord.index c)) := by
  rw [lin_index, flat, dite_eq_left (Shape.Coord.equivFin s c).isLt, Fin.eta,
    Equiv.symm_apply_apply]

/-- **The input entry at an input coordinate of `nhwc`**, for every extents, tensor
`X : [N, H, W, I]`, default `z` and indices `ix` by position below the extents of their axes: the
entry at `Shape.Coord.ofPositions` of `ix` is `flat X z` at `((ix 0 * H + ix 2) * W + ix 3) * I +
ix 1` (batch, the two spatial positions, then the feature). -/
theorem flat_input {α : Type} [Storage α] {N H W I R S C F : Nat} (X : Tensor α [N, H, W, I])
    (z : α) (ix : Fin 4 → Nat)
    (h : ∀ p, ix p < Shape.extent [N, H, W, I] ((nhwc N H W I R S C F).input p)) :
    X (Shape.Coord.ofPositions (nhwc N H W I R S C F).input fun p => ⟨ix p, h p⟩) =
      flat X z (((ix 0 * H + ix 2) * W + ix 3) * I + ix 1) := by
  rw [get_flat X z]
  congr 1
  have h0 := idx_of (nhwc N H W I R S C F).input (fun p => ⟨ix p, h p⟩) 0 (a := 0) rfl
  have h1 := idx_of (nhwc N H W I R S C F).input (fun p => ⟨ix p, h p⟩) 2 (a := 1) rfl
  have h2 := idx_of (nhwc N H W I R S C F).input (fun p => ⟨ix p, h p⟩) 3 (a := 2) rfl
  have h3 := idx_of (nhwc N H W I R S C F).input (fun p => ⟨ix p, h p⟩) 1 (a := 3) rfl
  simp only [lin, Shape.size_cons, Shape.size_nil, h0, h1, h2, h3]
  ring

/-- **The filter entry at a kernel coordinate of `nhwc`**, for every extents, filter
`Wt : [R, S, C, F]`, default `z`, output feature `f` and window cell `κ` (indices channel, row,
column): the entry at `ConvDims.kernelCoord f κ` is `flat Wt z` at `k * F + f` for the tap
`k = (κ 1 * S + κ 2) * C + κ 0`. -/
theorem flat_kernel {α : Type} [Storage α] {N H W I R S C F : Nat} (Wt : Tensor α [R, S, C, F])
    (z : α) (f : Fin (Shape.extent [R, S, C, F] ((nhwc N H W I R S C F).kernel ⟨0, by omega⟩)))
    (κ : Shape.Coord (Shape.convWindow [R, S, C, F] (nhwc N H W I R S C F))) :
    Wt ((nhwc N H W I R S C F).kernelCoord f κ) =
      flat Wt z (((Shape.Coord.index κ 1 * S + Shape.Coord.index κ 2) * C +
        Shape.Coord.index κ 0) * F + f.val) := by
  rw [get_flat Wt z]
  congr 1
  have h0 : Shape.Coord.index ((nhwc N H W I R S C F).kernelCoord f κ) 0 =
      Shape.Coord.index κ 1 := idx_of (nhwc N H W I R S C F).kernel _ ⟨2, by omega⟩ rfl
  have h1 : Shape.Coord.index ((nhwc N H W I R S C F).kernelCoord f κ) 1 =
      Shape.Coord.index κ 2 := idx_of (nhwc N H W I R S C F).kernel _ ⟨3, by omega⟩ rfl
  have h2 : Shape.Coord.index ((nhwc N H W I R S C F).kernelCoord f κ) 2 =
      Shape.Coord.index κ 0 := idx_of (nhwc N H W I R S C F).kernel _ ⟨1, by omega⟩ rfl
  have h3 : Shape.Coord.index ((nhwc N H W I R S C F).kernelCoord f κ) 3 =
      f.val := idx_of (nhwc N H W I R S C F).kernel _ ⟨0, by omega⟩ rfl
  simp only [lin, Shape.size_cons, Shape.size_nil, h0, h1, h2, h3]
  ring

/-- **The row, column and channel of a tap**, for every `r`, `s < S` and `c < C`: tap
`k = (r * S + s) * C + c` has `k / (S * C) = r`, `k / C % S = s` and `k % C = c`. -/
theorem tap_digits {r s c S C : Nat} (hs : s < S) (hc : c < C) :
    ((r * S + s) * C + c) / (S * C) = r ∧ ((r * S + s) * C + c) / C % S = s ∧
      ((r * S + s) * C + c) % C = c := by
  have hC : 0 < C := by omega
  have hS : 0 < S := by omega
  have h1 : ((r * S + s) * C + c) / C = r * S + s := by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hC, Nat.div_eq_of_lt hc, Nat.zero_add]
  refine ⟨?_, ?_, ?_⟩
  · rw [Nat.mul_comm S C, ← Nat.div_div_eq_div_mul, h1, Nat.add_comm,
      Nat.add_mul_div_right _ _ hS, Nat.div_eq_of_lt hs, Nat.zero_add]
  · rw [h1, Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hs]
  · rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hc]

/-- **The indices of a window cell**, for every `c`, `r < R` and `s < S`: the row-major position
`(c * R + r) * S + s` has indices `c`, `r`, `s` in `[C, R, S]` (`Spec.digit`). -/
theorem win_digits {c r s C R S : Nat} (hr : r < R) (hs : s < S) :
    digit [C, R, S] ((c * R + r) * S + s) 0 = c ∧ digit [C, R, S] ((c * R + r) * S + s) 1 = r ∧
      digit [C, R, S] ((c * R + r) * S + s) 2 = s := by
  have hS : 0 < S := by omega
  have hRS : 0 < R * S := Nat.mul_pos (by omega) hS
  have hl : r * S + s < R * S := mul_add_lt hr hs
  have he : (c * R + r) * S + s = (r * S + s) + c * (R * S) := by ring
  have hd : ((c * R + r) * S + s) / (R * S) = c := by
    rw [he, Nat.add_mul_div_right _ _ hRS, Nat.div_eq_of_lt hl, Nat.zero_add]
  have hm : ((c * R + r) * S + s) % (R * S) = r * S + s := by
    rw [he, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hl]
  have h1 : (r * S + s) / S = r := by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hS, Nat.div_eq_of_lt hs, Nat.zero_add]
  have h2 : (r * S + s) % S = s := by
    rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hs]
  simp only [digit, Shape.size_cons, Shape.size_nil, Nat.mul_one, Nat.div_one, hd, hm, h1, h2,
    and_self]

/-- **TorchLean's convolution input at a window cell is the tap's input entry or `0`**, for every
valid geometry `g` (`ConvGeo.Valid`), input `X`, high padding, output coordinate `o` of
`Shape.conv` at stride `![sh, sw]`, low padding `![ph, pw]`, input dilation 1, dilation
`![dh, dw]` and one batch group, window cell `κ` and default `zx`: `Tensor.convInput` at `G`
feature groups is `flat X zx (inPos n ho wo f k)` where tap `k = (κ 1 * S + κ 2) * C + κ 0` of
`(ho, wo)` lies on the input (`ConvGeo.ok`), and `0` where it does not; `(n, ho, wo, f)` are
`o`'s indices. -/
theorem convInput_nhwc {α : Type} [Storage α] [Zero α] (g : ConvGeo) (hv : g.Valid)
    (X : Tensor α [g.N, g.H, g.W, g.I]) (padHigh : Fin 2 → Nat)
    (o : Shape.Coord (Shape.conv [g.N, g.H, g.W, g.I] [g.R, g.S, g.C, g.F]
      (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh (fun _ => 1)
      ![g.dh, g.dw] 1))
    (κ : Shape.Coord (Shape.convWindow [g.R, g.S, g.C, g.F] (nhwc g.N g.H g.W g.I g.R g.S g.C g.F)))
    (zx : α) :
    Tensor.convInput X (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh
        (fun _ => 1) ![g.dh, g.dw] g.G 1 o κ =
      if g.ok (Shape.Coord.index o 1) (Shape.Coord.index o 2)
          ((Shape.Coord.index κ 1 * g.S + Shape.Coord.index κ 2) * g.C + Shape.Coord.index κ 0)
      then
        flat X zx (g.inPos (Shape.Coord.index o 0) (Shape.Coord.index o 1)
          (Shape.Coord.index o 2) (Shape.Coord.index o 3)
          ((Shape.Coord.index κ 1 * g.S + Shape.Coord.index κ 2) * g.C + Shape.Coord.index κ 0))
      else 0 := by
  obtain ⟨hG, ⟨m, hm⟩, hI⟩ := hv
  have hn : Shape.Coord.index o 0 < g.N / 1 := by
    have := Shape.index_conv_lt (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) o 0
    exact this
  have hf : Shape.Coord.index o 3 < g.F := by
    have := Shape.index_conv_lt (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) o 1
    exact this
  have hc : Shape.Coord.index κ 0 < g.C := by
    have := Shape.Coord.index_lt_ofFn _ κ 0
    exact this
  have hs : Shape.Coord.index κ 2 < g.S := by
    have := Shape.Coord.index_lt_ofFn _ κ 2
    exact this
  rw [Nat.div_one] at hn
  obtain ⟨t1, t2, t3⟩ := tap_digits (r := Shape.Coord.index κ 1) hs hc
  have hm0 : 0 < m := Nat.pos_of_ne_zero fun h => by simp [h] at hm; omega
  have hFG : g.F / g.G = m := by rw [hm, Nat.mul_div_cancel_left _ hG]
  have hq : Shape.Coord.index o 3 / (g.F / g.G) < g.G := by
    rw [hFG]
    exact (Nat.div_lt_iff_lt_mul hm0).2 (by rw [← hm]; exact hf)
  have hch : Shape.Coord.index o 3 / (g.F / g.G) * g.C + Shape.Coord.index κ 0 < g.I := by
    rw [hI]; exact mul_add_lt hq hc
  have h0 : Shape.Coord.index o 3 / (g.F / 1) * (g.N / 1) + Shape.Coord.index o 0 =
      Shape.Coord.index o 0 := by
    rw [Nat.div_one, Nat.div_one, Nat.div_eq_of_lt hf, Nat.zero_mul, Nat.zero_add]
  by_cases hok : g.ok (Shape.Coord.index o 1) (Shape.Coord.index o 2)
      ((Shape.Coord.index κ 1 * g.S + Shape.Coord.index κ 2) * g.C + Shape.Coord.index κ 0) = true
  · rw [ite_eq_left hok]
    simp only [ConvGeo.ok, ConvGeo.tapIn, t1, t2, Bool.and_eq_true, decide_eq_true_eq] at hok
    unfold Tensor.convInput Tensor.convSource
    split_ifs with hcond
    · dsimp only
      rw [flat_input X zx]
      congr 1
      change (((Shape.Coord.index o 3 / (g.F / 1) * (g.N / 1) + Shape.Coord.index o 0) * g.H +
          (Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh - g.ph) / 1) * g.W +
          (Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw - g.pw) / 1) * g.I +
          (Shape.Coord.index o 3 / (g.F / g.G) * g.C + Shape.Coord.index κ 0) = _
      rw [h0, Nat.div_one, Nat.div_one]
      simp only [ConvGeo.inPos, ConvGeo.grp, t1, t2, t3]
    · exfalso
      apply hcond
      rintro ⟨_ | _ | _ | _ | p, hp⟩
      · exact ⟨rfl, show _ < g.N by
          change Shape.Coord.index o 3 / (g.F / 1) * (g.N / 1) + Shape.Coord.index o 0 < g.N
          rw [h0]; exact hn⟩
      · exact ⟨rfl, show _ < g.I from hch⟩
      · refine ⟨?_, ?_⟩
        · change (decide (g.ph ≤ Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh) &&
            decide ((Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh - g.ph) % 1 = 0))
              = true
          simp only [Nat.mod_one, Bool.and_eq_true, decide_eq_true_eq, and_true]
          exact hok.1.1
        · change (Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh - g.ph) / 1 < g.H
          rw [Nat.div_one]; exact hok.1.2
      · refine ⟨?_, ?_⟩
        · change (decide (g.pw ≤ Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw) &&
            decide ((Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw - g.pw) % 1 = 0))
              = true
          simp only [Nat.mod_one, Bool.and_eq_true, decide_eq_true_eq, and_true]
          exact hok.2.1
        · change (Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw - g.pw) / 1 < g.W
          rw [Nat.div_one]; exact hok.2.2
      · omega
  · rw [ite_eq_right hok]
    unfold Tensor.convInput Tensor.convSource
    split_ifs with hcond
    · exfalso
      apply hok
      have a2 := hcond ⟨2, by omega⟩
      have a3 := hcond ⟨3, by omega⟩
      change (decide (g.ph ≤ Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh) &&
          decide ((Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh - g.ph) % 1 = 0))
            = true ∧
          (Shape.Coord.index o 1 * g.sh + Shape.Coord.index κ 1 * g.dh - g.ph) / 1 < g.H at a2
      change (decide (g.pw ≤ Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw) &&
          decide ((Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw - g.pw) % 1 = 0))
            = true ∧
          (Shape.Coord.index o 2 * g.sw + Shape.Coord.index κ 2 * g.dw - g.pw) / 1 < g.W at a3
      simp only [ConvGeo.ok, ConvGeo.tapIn, t1, t2, Bool.and_eq_true, decide_eq_true_eq,
        Nat.div_one] at a2 a3 ⊢
      exact ⟨⟨a2.1.1, a2.2⟩, a3.1.1, a3.2⟩
    · rfl

/-- **A fold of additions with skipped steps is a sum**, for every additive commutative monoid,
predicate `p`, map `h` and count `n`: the left fold over `List.range n` from `0` adding `h k`
where `p k` and keeping the accumulator elsewhere is the sum over `k < n` of `h k` where `p k` and
`0` elsewhere. -/
theorem foldl_ite_eq {β : Type} [AddCommMonoid β] (p : Nat → Bool) (h : Nat → β) : ∀ n : Nat,
    (List.range n).foldl (fun s k => if p k then s + h k else s) 0 =
      ∑ k ∈ Finset.range n, if p k then h k else 0
  | 0 => by simp
  | n + 1 => by
    rw [List.range_succ, List.foldl_append, foldl_ite_eq p h n, List.foldl_cons, List.foldl_nil,
      Finset.sum_range_succ]
    by_cases hp : p n = true <;> simp [hp]

/-- **A sum below `A * B` as a double sum**, for every additive commutative monoid, map `f` and
counts `A`, `B`: the sum of `f j` over `j < A * B` is the sum over `a < A` and `b < B` of
`f (a * B + b)`. -/
theorem sum_range_mul {β : Type} [AddCommMonoid β] (f : Nat → β) (B : Nat) : ∀ A : Nat,
    ∑ j ∈ Finset.range (A * B), f j = ∑ a ∈ Finset.range A, ∑ b ∈ Finset.range B, f (a * B + b)
  | 0 => by simp
  | A + 1 => by
    rw [Nat.succ_mul, Finset.sum_range_add, sum_range_mul f B A, Finset.sum_range_succ]

/-- **The kernel-order convolution is TorchLean's convolution over a commutative semiring**, for
every commutative semiring `α` (the reals included), geometry `g`, input `X : [N, H, W, I]`,
filter `Wt : [R, S, C, F]`, high padding `padHigh`, proof `valid` that the `nhwc` geometry at
stride `![sh, sw]`, input dilation 1, dilation `![dh, dw]`, `G` feature groups and one batch group
is valid, output coordinate `o` of `Shape.conv` at low padding `![ph, pw]`, and defaults `zx`,
`zw`: the entry of `Tensor.conv` at `o` (TorchLean's left fold over the input features, then the
window, adding `0 * w` at padded taps) is `Spec.convE` at the step `s + x * y` from `0` over `X`
and `Wt` read by row-major position, at `o`'s indices `(n, ho, wo, f)` (the kernel's fold over the
taps, row, column, then channel, skipping the taps off the input). `ConvGeo.Valid` follows from
`valid`; `g.P`, `g.Q` and `padHigh` enter only through the output shape. -/
theorem conv_nhwc {α : Type} [Storage α] [CommSemiring α] (g : ConvGeo)
    (X : Tensor α [g.N, g.H, g.W, g.I]) (Wt : Tensor α [g.R, g.S, g.C, g.F])
    (padHigh : Fin 2 → Nat)
    (valid : (nhwc g.N g.H g.W g.I g.R g.S g.C g.F).Valid ![g.sh, g.sw] (fun _ => 1)
      ![g.dh, g.dw] g.G 1)
    (o : Shape.Coord (Shape.conv [g.N, g.H, g.W, g.I] [g.R, g.S, g.C, g.F]
      (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh (fun _ => 1)
      ![g.dh, g.dw] 1))
    (zx zw : α) :
    (Tensor.conv X Wt (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh
        (fun _ => 1) ![g.dh, g.dw] g.G 1 valid) o =
      convE g (fun s x y => s + x * y) 0 (flat X zx) (flat Wt zw) (Shape.Coord.index o 0)
        (Shape.Coord.index o 1) (Shape.Coord.index o 2) (Shape.Coord.index o 3) := by
  have hv : g.Valid := ⟨valid.groups_pos, valid.groups_dvd, valid.features.symm⟩
  let V : Nat → α := fun k =>
    if g.ok (Shape.Coord.index o 1) (Shape.Coord.index o 2) k then
      flat X zx (g.inPos (Shape.Coord.index o 0) (Shape.Coord.index o 1) (Shape.Coord.index o 2)
        (Shape.Coord.index o 3) k) * flat Wt zw (k * g.F + Shape.Coord.index o 3)
    else 0
  let wt : Nat → Nat := fun j =>
    (digit [g.C, g.R, g.S] j 1 * g.S + digit [g.C, g.R, g.S] j 2) * g.C + digit [g.C, g.R, g.S] j 0
  have hsz : Shape.size (Shape.convWindow [g.R, g.S, g.C, g.F]
      (nhwc g.N g.H g.W g.I g.R g.S g.C g.F)) = g.C * g.R * g.S := by
    show g.C * (g.R * (g.S * 1)) = _
    rw [Nat.mul_one, Nat.mul_assoc]
  rw [Tensor.conv_apply, foldl_add_sum, zero_add, ← Fin.sum_univ_def]
  rw [Finset.sum_congr rfl (g := fun i => V (wt i.val)) fun i _ => ?_]
  · rw [Fin.sum_univ_eq_sum_range (fun j => V (wt j)), hsz, sum_range_mul _ g.S (g.C * g.R),
      sum_range_mul _ g.R g.C]
    simp only [convE]
    rw [foldl_ite_eq, sum_range_mul _ g.C (g.R * g.S), sum_range_mul _ g.S g.R]
    refine Finset.sum_comm.trans (Finset.sum_congr rfl fun r hr =>
      Finset.sum_comm.trans (Finset.sum_congr rfl fun s hs => Finset.sum_congr rfl fun c _ => ?_))
    simp only [Finset.mem_range] at hr hs
    obtain ⟨d0, d1, d2⟩ := win_digits (C := g.C) (c := c) hr hs
    simp only [wt, d0, d1, d2]
    rfl
  · rw [convInput_nhwc g hv, flat_kernel Wt zw, ite_mul, zero_mul]
    have hd : ∀ m, Shape.Coord.index (Shape.Coord.unlinearize i) m =
        digit [g.C, g.R, g.S] i m := fun m => by
      rw [← digit_equivFin (Shape.Coord.unlinearize i) m, Shape.Coord.equivFin_apply,
        Shape.Coord.linearize_unlinearize]
      rfl
    simp only [hd]
    rfl

/-- **`Spec.convK` is TorchLean's convolution where the output shapes agree**, for every
commutative semiring `α`, geometry `g`, input `X`, filter `Wt`, high padding, valid `nhwc`
geometry (as in `Spec.conv_nhwc`), proof `hs` that the output shape of `Tensor.conv` is
`[N, P, Q, F]`, output coordinate `o` and defaults `zx`, `zw`: `Spec.convK` at the step
`s + x * y` from `0` at `o` transported along `hs` is the entry of `Tensor.conv` at `o`. -/
theorem convK_conv {α : Type} [Storage α] [CommSemiring α] (g : ConvGeo)
    (X : Tensor α [g.N, g.H, g.W, g.I]) (Wt : Tensor α [g.R, g.S, g.C, g.F])
    (padHigh : Fin 2 → Nat)
    (valid : (nhwc g.N g.H g.W g.I g.R g.S g.C g.F).Valid ![g.sh, g.sw] (fun _ => 1)
      ![g.dh, g.dw] g.G 1)
    (hs : Shape.conv [g.N, g.H, g.W, g.I] [g.R, g.S, g.C, g.F]
      (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh (fun _ => 1)
      ![g.dh, g.dw] 1 = [g.N, g.P, g.Q, g.F])
    (o : Shape.Coord (Shape.conv [g.N, g.H, g.W, g.I] [g.R, g.S, g.C, g.F]
      (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw] padHigh (fun _ => 1)
      ![g.dh, g.dw] 1))
    (zx zw : α) :
    convK g (fun s x y => s + x * y) 0 zx zw X Wt (cast (congrArg Shape.Coord hs) o) =
      (Tensor.conv X Wt (nhwc g.N g.H g.W g.I g.R g.S g.C g.F) ![g.sh, g.sw] ![g.ph, g.pw]
        padHigh (fun _ => 1) ![g.dh, g.dw] g.G 1 valid) o := by
  rw [convK, Tensor.get_ofCoordFn, Shape.Coord.index_cast hs, Shape.Coord.index_cast hs,
    Shape.Coord.index_cast hs, Shape.Coord.index_cast hs, conv_nhwc]

end Spec

end MojoProof.Sem
