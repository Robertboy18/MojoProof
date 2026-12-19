import MojoProof.Kernels.SpecPad

/-!
# The filter to NK transpose against TorchLean's permute, reshape and pad

The conv2d transpose kernel `_transpose_filter_to_nk` (Mojo's
max/kernels/src/nn/conv/gpu/im2col_matmul_2d.mojo) writes an `F × Kp` matrix: row `f`, column
`k < R * S * C` holds the filter's entry at filter `f`, tap `(r, s)` and channel `c`, where
`k = (r * S + s) * C + c`, read from an RSCF or FCRS filter; columns `k ≥ R * S * C` (the padding
up to `Kp`) hold zero. That is TorchLean's `Tensor.permute` of the filter into `[F, R, S, C]`,
reshaped to `[F, R * S * C]` and padded after its last column with `Kp - R * S * C` zeros. This
module states the byte spec for every rank and permutation and proves it against those ops.

* `MojoProof.Sem.Spec.permAt s out inv p`: the row-major position in shape `s` of the source
  coordinate that position `p` of the permuted shape `out` reads, where input axis `i` is output
  axis `inv[i]` (the inverse permutation as a list). `Spec.permAt_equivFin`: at every `σ` whose
  inverse is `inv`, it is the position of TorchLean's `Tensor.permute` coordinate.
* `Spec.holds_permuteAt`: for every shape `s`, permutation `σ` and tensor `x`, `Spec.pull` at
  `Spec.permAt` gives a destination holding TorchLean's `Tensor.permute x σ out` (any rank).
* `Spec.pullOr src dst w n idx z bs₀ bs`: every destination cell `j < n` exists and holds the
  source's cell `p` of `bs₀` when `idx j = some p`, the bytes `z` when `idx j = none`.
  `Spec.holds_pullOr` reads it as tensors: at every partial coordinate map that `idx` follows,
  and bytes `z` decoding to `enc v`, it gives a destination holding the tensor whose entries are
  the source's or `v`.
* `Spec.padRows K Kp g`: row `j / Kp`, column `j % Kp` of a `Kp`-column matrix reads `g` at
  row-major position `(j / Kp) * K + j % Kp` of a `K`-column one when the column is below `K`,
  else nothing. `Spec.holds_padRows`: for every `[F, K]` tensor `y` whose entries `g` reads from
  `x`, `Spec.pullOr` at `Spec.padRows K Kp g` gives TorchLean's `Tensor.pad y` with `Kp - K`
  columns of `v` after the last.
* `Spec.holds_permutePad`: the two together, for every shape `s`, permutation `σ`, output shape
  `out` of `F * K` entries, `K ≤ Kp` and tensor `x` whose first `m` entries the source holds,
  every position read below `m`: the destination holds TorchLean's
  `Tensor.pad (Tensor.reshape (Tensor.permute x σ out) [F, K]) …` with `Kp - K` columns of `v`.
  The RSCF filter (`s = [R, S, C, F]`, `inv = [1, 2, 3, 0]`) and the FCRS filter
  (`s = [F, C, R, S]`, `inv = [0, 3, 1, 2]`) into `out = [F, R, S, C]` are its instances.
* `Kernel.Sound.permutePad`: a kernel sound for that `Spec.pullOr` is sound for the TorchLean
  relation, at every program, kernel, launch, arguments, memory and admission.

What is proved for all programs: every theorem here, for every shape, rank, permutation, padding
width, element type and codec. A sweep row's use is at one launch, arguments and memory. Nothing
here is trusted. The tests are MojoProofTest/SpecFilterNK.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **The source position a permuted position reads**, for every source shape `s`, permuted shape
`out`, inverse permutation `inv` (input axis `i` is output axis `inv[i]`) and position `p` of
`out`: the row-major position in `s` of the indices `digit out p (inv[i])` along each input axis
`i`. -/
def permAt (s out inv : List Nat) (p : Nat) : Nat :=
  lin s fun i => digit out p (inv.getD i 0)

/-- **`permAt` is TorchLean's permute coordinate map**, for every shape `s`, permutation `σ` of
its axes with inverse `inv` (`hσ`), shape `out = s.permute σ` and coordinate `o` of `out`:
`permAt` at `o`'s row-major position is the position of the coordinate of `x` that
`Tensor.permute x σ out` reads at `o` (`Tensor.permute_apply`). -/
theorem permAt_equivFin {s out : Shape} {σ : Equiv.Perm (Fin s.rank)} {inv : List Nat}
    (hout : out = s.permute σ) (hσ : ∀ i : Fin s.rank, (σ.symm i).val = inv.getD i 0)
    (o : Shape.Coord out) :
    permAt s out inv (Shape.Coord.equivFin out o) =
      Shape.Coord.equivFin s (Shape.Coord.ofFun fun j =>
        Fin.cast (s.extent_permute_symm σ j)
          (Shape.Coord.get (Shape.Coord.reindexEq hout o)
            ((σ.symm j).cast (s.rank_permute σ).symm))) := by
  refine Eq.trans ?_ (lin_index _)
  refine lin_congr fun k hk => ?_
  have hk' : k < s.rank := hk.trans_eq s.rank_eq_length.symm
  rw [digit_equivFin, Shape.Coord.index_ofFun, dite_eq_left hk', Fin.val_cast,
    Shape.Coord.val_get, Shape.Coord.index_reindexEq, Fin.val_cast, hσ ⟨k, hk'⟩]

variable {α : Type} [Storage α] {l : Layout} {t : Ty} {enc : α → Val}
  {bs : Nat → Option Block}

/-- **The gather spec at `permAt` is TorchLean's permute**, for every layout, type, map `enc`,
source, destination, width `w`, count `n`, shape `s`, permutation `σ` with inverse `inv`, shape
`out = s.permute σ`, tensor `x` and blocks `bs₀`, `bs`: `Spec.pull src dst w n (permAt s out inv)
bs₀ bs` and a source holding all of `x` in `bs₀` give a destination holding the first `n` entries
of `Tensor.permute x σ out` in `bs` (`holds_pull`, `permAt_equivFin`). -/
theorem holds_permuteAt {src dst w n : Nat} {s out : Shape} {σ : Equiv.Perm (Fin s.rank)}
    {inv : List Nat} {x : Tensor α s} {bs₀ : Nat → Option Block} (hout : out = s.permute σ)
    (hσ : ∀ i : Fin s.rank, (σ.symm i).val = inv.getD i 0)
    (hg : pull src dst w n (permAt s out inv) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size s) x bs₀) :
    Holds l t enc dst w n (Tensor.permute x σ out hout) bs := by
  unfold Tensor.permute
  exact holds_pull (fun o _ => ⟨permAt_equivFin hout hσ o, (Shape.Coord.equivFin s _).isLt⟩) hg hx

/-- **The gather-or-fill spec from the launch's blocks**, for every source block `src`,
destination block `dst`, cell width `w`, count `n`, partial index `idx`, bytes `z` and blocks
`bs₀`, `bs`: every destination cell `j < n` of `bs` exists; it holds the source's cell `p` of
`bs₀` when `idx j = some p`, and `z` when `idx j = none`. -/
def pullOr (src dst w n : Nat) (idx : Nat → Option Nat) (z : List MemByte)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => (cell bs dst w j).isSome &&
    cell bs dst w j == (idx j).elim (some z) (cell bs₀ src w)

/-- **The gather-or-fill spec gives the tensor it follows**, for every layout, type, map `enc`,
source, destination, width `w`, counts `n`, `m`, partial index `idx`, shapes `s`, `s'`, tensors
`x` of `s'` and `y` of `s`, bytes `z` decoding to `enc v` and blocks `bs₀`, `bs`: if at every
coordinate `i` of `y` whose position is below `n`, either `idx` gives nothing there and `y i = v`,
or `idx` gives the position (below `m`) of a coordinate `q` with `y i = x q`, then `Spec.pullOr`
and a source holding `x`'s first `m` entries in `bs₀` give a destination holding `y`'s first `n`
in `bs`. -/
theorem holds_pullOr {src dst w n m : Nat} {idx : Nat → Option Nat} {s s' : Shape}
    {x : Tensor α s'} {y : Tensor α s} {z : List MemByte} {v : α} {bs₀ : Nat → Option Block}
    (hz : l.decode t z = some (enc v))
    (hπ : ∀ i : Shape.Coord s, (Shape.Coord.equivFin s i : Nat) < n →
      (idx (Shape.Coord.equivFin s i) = none ∧ y i = v) ∨
        ∃ q : Shape.Coord s',
          idx (Shape.Coord.equivFin s i) = some (Shape.Coord.equivFin s' q : Nat) ∧
          (Shape.Coord.equivFin s' q : Nat) < m ∧ y i = x q)
    (hg : pullOr src dst w n idx z bs₀ bs = true) (hx : Holds l t enc src w m x bs₀) :
    Holds l t enc dst w n y bs := by
  intro i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  simp only [Bool.and_eq_true, beq_iff_eq] at hj
  rw [hj.2]
  rcases hπ i hi with ⟨h1, h2⟩ | ⟨q, h1, h2, h3⟩
  · rw [h1, h2]
    exact hz
  · rw [h1, h3]
    exact hx q h2

/-- **A `Kp`-column matrix read from a `K`-column one, padded after**, for every column counts `K`,
`Kp`, source index `g` and position `j`: row `j / Kp`, column `j % Kp` reads `g` at the row-major
position `(j / Kp) * K + j % Kp` of the `K`-column matrix when the column is below `K`, and
nothing (the padding) otherwise. -/
def padRows (K Kp : Nat) (g : Nat → Nat) (j : Nat) : Option Nat :=
  if j % Kp < K then some (g (j / Kp * K + j % Kp)) else none

/-- **A coordinate of a two-axis shape**, for every shape `P = [A, B]` and coordinate `i`: its
row-major position is `index i 0 * B + index i 1`, and its indices are below `A` and `B`. -/
theorem equivFin_pair {P : Shape} {A B : Nat} (hP : P = [A, B]) (i : Shape.Coord P) :
    (Shape.Coord.equivFin P i : Nat) = Shape.Coord.index i 0 * B + Shape.Coord.index i 1 ∧
      Shape.Coord.index i 0 < A ∧ Shape.Coord.index i 1 < B := by
  subst hP
  obtain ⟨a, b, u⟩ := i
  have h0 : (Shape.Coord.linearize u : Nat) = 0 := Nat.lt_one_iff.1 (Shape.Coord.linearize u).isLt
  refine ⟨?_, a.isLt, b.isLt⟩
  rw [show Shape.Coord.index (s := [A, B]) (a, b, u) 0 = a.val from rfl,
    show Shape.Coord.index (s := [A, B]) (a, b, u) 1 = b.val from rfl]
  erw [Shape.Coord.equivFin_apply, Shape.Coord.linearize_cons_val, Shape.Coord.linearize_cons_val,
    h0]
  simp only [Shape.size_cons, Shape.size_nil]
  ring

/-- The padding of `holds_padRows`: `Kp - K` entries after the last column of a two-axis shape,
none elsewhere. -/
def padCols {F : Nat} (K Kp : Nat) (d : Fin (Shape.rank [F, K])) : Nat :=
  if d.val = 1 then Kp - K else 0

/-- **The padded rows spec is TorchLean's pad after the last column**, for every layout, type,
map `enc`, source, destination, width `w`, counts `n`, `m`, extents `F`, `K ≤ Kp`, source shape
`s'`, index `g`, tensors `x` of `s'` and `y` of `[F, K]` such that `g` takes each position of `y`
to that of a coordinate of `x` holding the same entry, bytes `z` decoding to `enc v`, and blocks
`bs₀`, `bs`: if every position the first `n` cells read is below `m`, `Spec.pullOr src dst w n
(padRows K Kp g) z bs₀ bs` and a source holding `x`'s first `m` entries in `bs₀` give a
destination holding the first `n` entries of TorchLean's `Tensor.pad y` with `Kp - K` columns of
`v` after the last (`padCols`) in `bs`. -/
theorem holds_padRows {src dst w n m F K Kp : Nat} {s' : Shape} {g : Nat → Nat} {x : Tensor α s'}
    {y : Tensor α [F, K]} {z : List MemByte} {v : α} {bs₀ : Nat → Option Block} (hK : K ≤ Kp)
    (hm : ∀ j < n, (padRows K Kp g j).getD 0 < m) (hz : l.decode t z = some (enc v))
    (hy : ∀ c : Shape.Coord [F, K], ∃ q : Shape.Coord s',
      g (Shape.Coord.equivFin [F, K] c) = Shape.Coord.equivFin s' q ∧ y c = x q)
    (hg : pullOr src dst w n (padRows K Kp g) z bs₀ bs = true)
    (hx : Holds l t enc src w m x bs₀) :
    Holds l t enc dst w n (Tensor.pad y (fun _ => 0) (padCols K Kp) (fun _ => 0) v) bs := by
  refine holds_pullOr hz (fun i hi => ?_) hg hx
  have hP : Shape.pad [F, K] (fun _ => 0) (padCols K Kp) (fun _ => 0) = [F, Kp] := by
    simp [Shape.pad, padCols, List.ofFn_succ, Shape.extent]
    omega
  obtain ⟨he, ha, hb⟩ := equivFin_pair hP i
  have hmod : (Shape.Coord.index i 0 * Kp + Shape.Coord.index i 1) % Kp =
      Shape.Coord.index i 1 := by
    rw [Nat.mul_comm, Nat.mul_add_mod, Nat.mod_eq_of_lt hb]
  have hd : (Shape.Coord.index i 0 * Kp + Shape.Coord.index i 1) / Kp = Shape.Coord.index i 0 := by
    rw [Nat.mul_comm, Nat.mul_add_div (by omega), Nat.div_eq_of_lt hb, Nat.add_zero]
  have hin : padIn [F, K] (axisFn fun _ : Fin (Shape.rank [F, K]) => 0)
      (axisFn fun _ : Fin (Shape.rank [F, K]) => 0) (Shape.Coord.index i) = true ↔
      Shape.Coord.index i 1 < K := by
    simp [padIn, axisFn, List.range_succ, Shape.rank, Nat.mod_one]
    exact fun _ => ha
  rw [Tensor.pad_apply]
  by_cases hk : Shape.Coord.index i 1 < K
  · have hc := (padIn_iff i).1 (hin.2 hk)
    rw [dite_eq_left hc]
    let c : Shape.Coord [F, K] := Shape.Coord.ofFun fun d =>
      ⟨((Shape.Coord.get i (d.cast (Shape.rank_pad [F, K] (fun _ => 0) (padCols K Kp)
        (fun _ => 0)).symm)).val - 0) / (0 + 1), (hc d).2.2⟩
    obtain ⟨q, hq, hyq⟩ := hy c
    have hcpos : (Shape.Coord.equivFin [F, K] c : Nat) =
        Shape.Coord.index i 0 * K + Shape.Coord.index i 1 := by
      have hc2 := (equivFin_pair rfl c).1
      have hidx : ∀ k < 2, Shape.Coord.index c k = Shape.Coord.index i k := fun k hk2 => by
        rw [Shape.Coord.index_ofFun, dite_eq_left (by simpa [Shape.rank] using hk2)]
        simp only [Nat.sub_zero, Nat.zero_add, Nat.div_one, Shape.Coord.val_get]
        rfl
      rw [hc2, hidx 0 (by omega), hidx 1 (by omega)]
    right
    have hpos : padRows K Kp g (Shape.Coord.equivFin
        (Shape.pad [F, K] (fun _ => 0) (padCols K Kp) (fun _ => 0)) i) =
          some (Shape.Coord.equivFin s' q : Nat) := by
      rw [he, padRows, ite_eq_left (by rw [hmod]; exact hk), hmod, hd, ← hcpos, hq]
    have hlt := hm _ hi
    rw [hpos] at hlt
    exact ⟨q, hpos, hlt, hyq⟩
  · left
    have hc : ¬ _ := fun h => hk (hin.1 ((padIn_iff i).2 h))
    rw [dite_eq_right hc, he, padRows, ite_eq_right (by rw [hmod]; exact hk)]
    exact ⟨rfl, rfl⟩

/-- **The gather-or-fill spec at `padRows` of `permAt` is TorchLean's permute, reshape and pad**,
for every layout, type, map `enc`, source, destination, width `w`, counts `n`, `m`, shape `s`,
permutation `σ` with inverse `inv`, shape `out = s.permute σ` of `F * K` entries, `K ≤ Kp`, tensor
`x`, bytes `z` decoding to `enc v` and blocks `bs₀`, `bs`: if every position the first `n` cells
read is below `m`, `Spec.pullOr src dst w n (padRows K Kp (permAt s out inv)) z bs₀ bs` and a
source holding `x`'s first `m` entries in `bs₀` give a destination holding
the first `n` entries of `Tensor.pad (Tensor.reshape (Tensor.permute x σ out) [F, K])` with
`Kp - K` columns of `v` after the last in `bs` (`holds_padRows`, `permAt_equivFin`). -/
theorem holds_permutePad {src dst w n m F K Kp : Nat} {s out : Shape} {σ : Equiv.Perm (Fin s.rank)}
    {inv : List Nat} {x : Tensor α s} {z : List MemByte} {v : α} {bs₀ : Nat → Option Block}
    (hout : out = s.permute σ) (hσ : ∀ i : Fin s.rank, (σ.symm i).val = inv.getD i 0)
    (hs : Shape.size out = Shape.size [F, K]) (hK : K ≤ Kp)
    (hm : ∀ j < n, (padRows K Kp (permAt s out inv) j).getD 0 < m)
    (hz : l.decode t z = some (enc v))
    (hg : pullOr src dst w n (padRows K Kp (permAt s out inv)) z bs₀ bs = true)
    (hx : Holds l t enc src w m x bs₀) :
    Holds l t enc dst w n (Tensor.pad (Tensor.reshape (Tensor.permute x σ out hout) [F, K] hs)
      (fun _ => 0) (padCols K Kp) (fun _ => 0) v) bs := by
  refine holds_padRows hK hm hz (fun c => ⟨Shape.Coord.ofFun fun j =>
    Fin.cast (s.extent_permute_symm σ j) (Shape.Coord.get (Shape.Coord.reindexEq hout
      (Shape.Coord.unlinearize (Fin.cast hs.symm (Shape.Coord.linearize c))))
        ((σ.symm j).cast (s.rank_permute σ).symm)), ?_, ?_⟩) hg hx
  · have ho : (Shape.Coord.equivFin out (Shape.Coord.unlinearize
        (Fin.cast hs.symm (Shape.Coord.linearize c))) : Nat) = Shape.Coord.equivFin [F, K] c := by
      rw [Shape.Coord.equivFin_apply, Shape.Coord.linearize_unlinearize]
      rfl
    rw [← ho, permAt_equivFin hout hσ]
  · rw [Tensor.reshape_apply, Tensor.permute_apply]

end Spec

variable {α : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch} {args : List Val}
  {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the permute-and-pad spec is sound for TorchLean's permute, reshape and
pad**, for every program, kernel, launch, arguments, memory, admission, layout `l`, type `t`, map
`enc`, source, destination, width, counts `n`, `m'`, shape `s`, permutation `σ` with inverse
`inv`, shape `out = s.permute σ` of `F * K` entries, `K ≤ Kp`, every position the first `n` cells
read below `m'`, bytes `z` decoding to `enc v` and blocks `bs₀`: `Kernel.Sound` at
`Spec.pullOr src dst w n (Spec.padRows K Kp (Spec.permAt s out inv)) z bs₀` gives it at
"whenever the source holds the first `m'` entries of a tensor `x` of shape `s` in `bs₀`, the
destination the run ends with holds the first `n` entries of `Tensor.pad (Tensor.reshape
(Tensor.permute x σ out) [F, K])` with `Kp - K` columns of `v` after the last"
(`Spec.holds_permutePad`). -/
theorem Kernel.Sound.permutePad {src dst w n m' F K Kp : Nat} {s out : Shape}
    {σ : Equiv.Perm (Fin s.rank)} {inv : List Nat} {z : List MemByte} {v : α}
    {bs₀ : Nat → Option Block} (l : Layout) (t : Ty) (enc : α → Val) (hout : out = s.permute σ)
    (hσ : ∀ i : Fin s.rank, (σ.symm i).val = inv.getD i 0)
    (hs : Shape.size out = Shape.size [F, K]) (hK : K ≤ Kp)
    (hm : ∀ j < n, (Spec.padRows K Kp (Spec.permAt s out inv) j).getD 0 < m')
    (hz : l.decode t z = some (enc v))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.pullOr src dst w n (Spec.padRows K Kp (Spec.permAt s out inv)) z bs₀ bs =
        true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w m' x bs₀ →
      Spec.Holds l t enc dst w n
        (Tensor.pad (Tensor.reshape (Tensor.permute x σ out hout) [F, K] hs)
          (fun _ => 0) (Spec.padCols K Kp) (fun _ => 0) v) bs) :=
  h.imp fun _ hb _ hx => Spec.holds_permutePad hout hσ hs hK hm hz hb hx

end MojoProof.Sem
