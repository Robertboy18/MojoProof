import MojoProof.Kernels.SpecMatmul
import MojoProof.Kernels.SpecElem

/-!
# The strided, widened matrix product (gemm) against TorchLean

A naive matrix product kernel (matmul_kernel_naive) runs one thread per destination entry
`(i, j)`: it folds, over the inner index `k = 0, 1, ..., N - 1`, the accumulator `s` and the
factors `A[i * lda + k]` and `B[k * ldb + j]` (or `B[j * ldb + k]` for a transposed right factor)
of two row-strided sources, each factor widened (`fpext`) to the accumulator's type first, and
stores the fold narrowed (`fptrunc`) at `C[i * ldc + j]`. The row strides `lda`, `ldb`, `ldc` are
the layouts' (a runtime stride or a static one), not the sizes. This module states that as a
decidable spec of the blocks a run starts with (the sources, `bs₀`) and ends with (the
destination, `bs`), with the step and the final map parameters, and proves what it gives at
every shape and stride:

* `MojoProof.Sem.Spec.Mat l t enc b w ld x bs`: block `b` holds the matrix
  `x : Tensor α [M, N]` at row stride `ld`: cell `i * ld + k` of `w` bytes decodes at `t` to
  `enc (Tensor.get2 x i k)` (TorchLean's entry `(i, k)`) for every `i < M`, `k < N`;
  `Spec.decodesMat` its decidable side condition and `Spec.mat_exists` (some matrix is held
  wherever the cells decode, at a map onto the decoded values);
* `Spec.gemmAt l t t' a b c w w' M N P lda ldb ldc tb step fin init bs₀ bs`: for every
  `i < M`, `j < P`, cell `i * ldc + j` of `w'` bytes of block `c` of `bs` decodes at `t'` to
  `fin i j` (the final map at the destination's coordinates) of the fold `Spec.dotCells` over `N`
  steps from `init` at the cells `i * lda + r` of block `a` and `j * ldb + r` (`tb` true) or
  `r * ldb + j` (`tb` false) of block `b` of `bs₀` (false where it is none); `c` is any block
  (the kernel's third buffer, or one an epilogue captures); `Spec.gemm` is `gemmAt` at a final
  map `fin` the same at every coordinate;
* `Spec.zipCell`: the final map reading a third block at the destination's coordinates (a bias
  or residual at row stride `ld`, `ld = 0` a row broadcast down the columns);
* `Spec.liftDot dec₁ dec₂ enc' g`: the value step of an element step `g : β → α → α → β`
  (accumulator, two factors) whose accumulator is read by `dec₁` and factors by `dec₂`,
  `Spec.liftDot_enc` its side condition at encoded values;
* `Spec.gemmAt_cell`: when the step takes `enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`, `fin i j`
  takes `enc' s` to `enc'' (h i j s)` and the sources read `enc (X i k)` and `enc (Y k j)`, cell
  `i * ldc + j` reads `enc'' (h i j ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀))`;
  `Spec.gemm_cell` its corollary at an `h` the same at every coordinate: when the step takes `enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`, `fin`
  takes `enc' s` to `enc'' (h s)` and the sources read `enc (X i k)` and `enc (Y k j)`, cell
  `i * ldc + j` reads `enc'' (h ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀))`,
  for every element types, codecs, step, final map, start, sizes, strides and blocks.

Against TorchLean (whose `Tensor.matmul A B` entry `(i, j)` is
`(List.finRange n).foldl (fun s k => s + get2 A i k * get2 B k j) 0`, `Tensor.get2_matmul`, and
`Tensor.map` its pointwise map; no product is defined again here):

* `Spec.holds_gemmAt`, the one statement the others are corollaries of: at a step that is
  `s + u p * u q` on encoded values from `enc' 0` and a final map giving `enc'' (h i j s)` at
  `(i, j)` (`h : Fin M → Fin P → β → γ` any function), sources holding `x` and cells
  `cond tb (j * ldb + k) (k * ldb + j)` reading `y`'s entry `(k, j)` give a destination holding
  every tensor `T` whose entry `(i, j)` is `h i j` of TorchLean's
  `Tensor.matmul (Tensor.map u x) (Tensor.map u y)` entry `(i, j)`;
  `Spec.mat_transpose`: a `P × N` block `z` read at `j * ldb + k` reads TorchLean's transpose;
* `Spec.holds_gemmZip`: at `h i j s = g s (Tensor.get2 R i j)`, the destination holds TorchLean's
  `Tensor.zipWith g (Tensor.matmul (Tensor.map u x) (Tensor.map u y)) R`, the elementwise
  operation of the product with a third tensor `R`: a bias or residual block (`Spec.zipCell_enc`:
  `zipCell` at a block holding `R`) or the tensor `Tensor.ofCoordFn` of values of the coordinates
  (`Spec.lift_coord`: a kernel's factor computed from its indices, such as `sitofp`);
* `Spec.holds_gemm`: at a step that is `s + u p * u q` on encoded values from `enc' 0` (`u` the
  factors' widening into an accumulator type with `+`, `*`, `0`) and a final map giving
  `enc'' (h s)` (`h` the narrowing), sources holding `x : Tensor α [M, N]` at stride `lda` and
  `y : Tensor α [N, P]` at stride `ldb` (`tb` false) give a destination holding
  `Tensor.map h (Tensor.matmul (Tensor.map u x) (Tensor.map u y))` at stride `ldc`;
  `Spec.holds_gemmT`: at `tb` true and `z : Tensor α [P, N]` at stride `ldb`, the same with the
  right factor TorchLean's transpose `Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]`
  (the layout `x Wᵀ`). Over FloatLib's `Model fmt` this is the bit-exact fold with every product
  and every add rounded in the accumulator's format (the contraction off, or a contracted
  kernel at the oracle that fuses nothing), each factor cast first (`Model.cast`) and the sum
  cast at the end; at one type `u` and `h` are `id`.

A kernel sound for `Spec.gemm` is sound for TorchLean's product by `Kernel.Sound.imp` at
`Spec.holds_gemm` or `Spec.holds_gemmT`, and one sound for `Spec.gemmAt` at a `zipCell` or a
coordinate factor by `Kernel.Sound.imp` at `Spec.holds_gemmZip` (no transfer is stated for each:
scripts/sweep_sound.py's matmul family writes that `imp`).

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. The theorems here are for every program, shape and stride; the tests
(MojoProofTest/SpecGemm.lean) are the spec at hand memories of one shape. Nothing here is
trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean FloatLib FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange

namespace Spec

/-- **Block `b` holds the matrix `x` at row stride `ld`**, for every layout `l`, type `t`, map
`enc`, block `b`, width `w`, stride `ld`, sizes `M`, `N`, tensor `x : Tensor α [M, N]` and blocks
`bs`: for every `i < M` and `k < N`, cell `i * ld + k` of `w` bytes of block `b` exists and
decodes at `t` to `enc` of TorchLean's entry `Tensor.get2 x i k`. -/
def Mat {α : Type} [Storage α] (l : Layout) (t : Ty) (enc : α → Val) (b w ld : Nat) {M N : Nat}
    (x : Tensor α [M, N]) (bs : Nat → Option Block) : Prop :=
  ∀ (i : Fin M) (k : Fin N),
    (cell bs b w (i * ld + k)).bind (l.decode t) = some (enc (Tensor.get2 x i k))

/-- **The cells of an `M × N` matrix at row stride `ld` decode**, for every layout `l`, type
`t`, block `b`, width `w`, stride, sizes and blocks `bs`: every cell `i * ld + k` (`i < M`,
`k < N`) of `w` bytes exists and decodes at `t` to a value with no poison or `undef` scalar. The
decidable side condition of `mat_exists`. -/
def decodesMat (l : Layout) (t : Ty) (b w ld M N : Nat) (bs : Nat → Option Block) : Bool :=
  (List.range M).all fun i => (List.range N).all fun k =>
    ((cell bs b w (i * ld + k)).bind (l.decode t)).any Val.defined

/-- **`Mat` is satisfiable whenever the cells decode**, for every layout `l`, type `t`, map `enc`
onto the defined decoded values (`Layout.Onto`), block `b`, width `w`, stride `ld`, sizes `M`,
`N` and blocks `bs`, at a nonempty element type: if the cells `i * ld + k` decode
(`decodesMat`), some `x : Tensor α [M, N]` has `Mat l t enc b w ld x bs`. -/
theorem mat_exists {α : Type} [Storage α] [Nonempty α] {l : Layout} {t : Ty} {enc : α → Val}
    {b w ld M N : Nat} {bs : Nat → Option Block} (ho : l.Onto t enc)
    (hd : decodesMat l t b w ld M N bs = true) :
    ∃ x : Tensor α [M, N], Mat l t enc b w ld x bs := by
  classical
  have hj : ∀ (i : Fin M) (k : Fin N),
      ∃ a, (cell bs b w (i * ld + k)).bind (l.decode t) = some (enc a) := by
    intro i k
    have h := List.all_eq_true.1 (List.all_eq_true.1 hd i (List.mem_range.2 i.isLt)) k
      (List.mem_range.2 k.isLt)
    cases hc : cell bs b w (i * ld + k) with
    | none => rw [hc] at h; simp at h
    | some y =>
      rw [hc, Option.bind_some] at h
      rw [Option.bind_some]
      cases hv : l.decode t y with
      | none => rw [hv] at h; simp at h
      | some v =>
        rw [hv] at h
        obtain ⟨a, rfl⟩ := ho y v hv h
        exact ⟨a, rfl⟩
  refine ⟨Tensor.ofCoordFn fun c => Classical.choose (hj c.1 c.2.1), fun i k => ?_⟩
  rw [Tensor.get2_eq_apply, Tensor.get_ofCoordFn]
  exact Classical.choose_spec (hj i k)

/-- **The strided gemm spec with a final map at each destination coordinate**, for every layout
`l`, types `t` (both sources) and `t'` (the destination), blocks `a`, `b`, `c`, widths `w`, `w'`,
sizes `M`, `N`, `P`, row strides `lda`, `ldb`, `ldc`, flag `tb`, step, final map `fin` (given the
destination's row `i` and column `j`), start and blocks `bs₀`, `bs`: for every `i < M` and
`j < P`, cell `i * ldc + j` of `w'` bytes of block `c` of `bs` decodes at `t'` to `fin i j` of the
fold `dotCells` over `N` steps at the cells `i * lda + r` of `a` and, of `b`, `j * ldb + r` when
`tb` (a `P × N` right factor read transposed) and `r * ldb + j` when not (an `N × P` one), false
where that is none. The block `c` is any block: the kernel's third buffer, or a buffer an
epilogue captures. -/
def gemmAt (l : Layout) (t t' : Ty) (a b c w w' M N P lda ldb ldc : Nat) (tb : Bool)
    (step : Nat → Val → Val → Val → Option Val) (fin : Nat → Nat → Val → Option Val) (init : Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range M).all fun i => (List.range P).all fun j =>
    match (dotCells l t a b w (fun r => i * lda + r) (fun r => cond tb (j * ldb + r) (r * ldb + j))
        step init bs₀ N).bind (fin i j) with
    | some v => decide ((cell bs c w' (i * ldc + j)).bind (l.decode t') = some v)
    | none => false

/-- **The strided gemm spec**, for every layout `l`, types `t` (both sources) and `t'` (the
destination), blocks `a`, `b`, `c`, widths `w`, `w'`, sizes `M`, `N`, `P`, row strides `lda`,
`ldb`, `ldc`, flag `tb`, step, final map `fin`, start and blocks `bs₀`, `bs`: `gemmAt` at the
final map `fin` at every coordinate. -/
def gemm (l : Layout) (t t' : Ty) (a b c w w' M N P lda ldb ldc : Nat) (tb : Bool)
    (step : Nat → Val → Val → Val → Option Val) (fin : Val → Option Val) (init : Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  gemmAt l t t' a b c w w' M N P lda ldb ldc tb step (fun _ _ => fin) init bs₀ bs

/-- **The final map reading a third block at the destination's coordinate**, for every layout
`l`, type `t`, block `r`, width `w`, row stride `ld`, blocks `bs₀`, readings `dec₁` (the fold),
`dec₂` (the third block's cell), writing `enc'` and element operation `g`: at row `i` and column
`j`, `g` of the fold and of cell `i * ld + j` of `w` bytes of block `r` of `bs₀` decoded at `t`
(a bias or residual the kernel adds at the destination's index), written by `enc'`. -/
def zipCell {β δ γ : Type} (l : Layout) (t : Ty) (r w ld : Nat) (bs₀ : Nat → Option Block)
    (dec₁ : Val → Option β) (dec₂ : Val → Option δ) (enc' : γ → Val) (g : β → δ → γ)
    (i j : Nat) (v : Val) : Option Val :=
  ((cell bs₀ r w (i * ld + j)).bind (l.decode t)).bind (liftAcc dec₁ dec₂ enc' g v)

/-- The value step of an element step `g` (accumulator, two factors), for every readings `dec₁`
(the accumulator) and `dec₂` (the factors) and writing `enc'`: at every step index, `g` of the
three elements read, written by `enc'` (`none` where one reads none). -/
def liftDot {α β : Type} (dec₁ : Val → Option β) (dec₂ : Val → Option α) (enc' : β → Val)
    (g : β → α → α → β) (_ : Nat) (s u v : Val) : Option Val :=
  (dec₁ s).bind fun x => (dec₂ u).bind fun y => (dec₂ v).map fun z => enc' (g x y z)

/-- `liftDot` at encoded elements is the encoded result, for every readings `dec₁`, `dec₂` that
read `enc' s` back as `s` and `enc x` as `x`, element step, index and elements. -/
theorem liftDot_enc {α β : Type} {dec₁ : Val → Option β} {dec₂ : Val → Option α}
    {enc : α → Val} {enc' : β → Val} {g : β → α → α → β} (h₁ : ∀ s, dec₁ (enc' s) = some s)
    (h₂ : ∀ a, dec₂ (enc a) = some a) (r : Nat) (s : β) (x y : α) :
    liftDot dec₁ dec₂ enc' g r (enc' s) (enc x) (enc y) = some (enc' (g s x y)) := by
  rw [liftDot, h₁, Option.bind_some, h₂, Option.bind_some, h₂, Option.map_some]

variable {α β γ : Type} {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- **A cell of the gemm spec at coordinates is the final map at that cell of the fold of its
row and column**, for every layout, types `t`, `t'`, maps `enc`, `enc'`, `enc''`, blocks `a`, `b`,
`c`, widths, sizes `M`, `N`, `P`, strides `lda`, `ldb`, `ldc`, flag `tb`, element step `g` whose
value step takes `enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`, final map `fin` taking, at every
`i < M` and `j < P`, `enc' s` to `enc'' (h i j s)` (`h` any function of the coordinates), start
`b₀`, factors `X : Fin M → Fin N → α` read at the cells `i * lda + k` of `a` and
`Y : Fin N → Fin P → α` at the cells `cond tb (j * ldb + k) (k * ldb + j)` of `b` in `bs₀`, and
indices `i`, `j`: `Spec.gemmAt` gives a destination cell `i * ldc + j` reading
`enc'' (h i j ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀))` in `bs`. -/
theorem gemmAt_cell {a b c w w' M N P lda ldb ldc : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Val → Option Val}
    {g : Nat → β → α → α → β} {h : Fin M → Fin P → β → γ} {X : Fin M → Fin N → α}
    {Y : Fin N → Fin P → α}
    (b₀ : β) (hop : ∀ r s x y, step r (enc' s) (enc x) (enc y) = some (enc' (g r s x y)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc' s) = some (enc'' (h i j s)))
    (hX : ∀ (i : Fin M) (k : Fin N),
      (cell bs₀ a w (i * lda + k)).bind (l.decode t) = some (enc (X i k)))
    (hY : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b w (cond tb (j * ldb + k) (k * ldb + j))).bind (l.decode t) = some (enc (Y k j)))
    (hg : gemmAt l t t' a b c w w' M N P lda ldb ldc tb step fin (enc' b₀) bs₀ bs = true)
    (i : Fin M) (j : Fin P) :
    (cell bs c w' (i * ldc + j)).bind (l.decode t') = some (enc'' (h i j
      ((List.finRange N).foldl (fun s (k : Fin N) => g k s (X i k) (Y k j)) b₀))) := by
  have hc := List.all_eq_true.1 (List.all_eq_true.1 hg i (List.mem_range.2 i.isLt)) j
    (List.mem_range.2 j.isLt)
  rw [dotCells_eq (pa := fun r => (i : Nat) * lda + r)
    (pb := fun r => cond tb ((j : Nat) * ldb + r) (r * ldb + j)) (K := N) (X := X i)
    (Y := fun k => Y k j) hop (fun r hr => hX i ⟨r, hr⟩) (fun r hr => hY ⟨r, hr⟩ j) b₀ N
    (Nat.le_refl _), Option.bind_some, hfin] at hc
  rw [← Fin.foldl_eq_finRange_foldl]
  exact of_decide_eq_true hc

/-- **A cell of the gemm spec is the final map of the fold of its row and column**, for every
layout, types `t`, `t'`, maps `enc`, `enc'`, `enc''`, blocks `a`, `b`, `c`, widths, sizes `M`,
`N`, `P`, strides `lda`, `ldb`, `ldc`, flag `tb`, element step `g` whose value step takes
`enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`, final map `fin` taking `enc' s` to
`enc'' (h s)`, start `b₀`, factors `X : Fin M → Fin N → α` read at the cells `i * lda + k` of `a`
and `Y : Fin N → Fin P → α` at the cells `cond tb (j * ldb + k) (k * ldb + j)` of `b` in `bs₀`,
and indices `i`, `j`: `Spec.gemm` gives a destination cell `i * ldc + j` reading
`enc'' (h ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀))` in `bs`
(`gemmAt_cell` at a final map the same at every coordinate). -/
theorem gemm_cell {a b c w w' M N P lda ldb ldc : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val}
    {g : Nat → β → α → α → β} {h : β → γ} {X : Fin M → Fin N → α} {Y : Fin N → Fin P → α}
    (b₀ : β) (hop : ∀ r s x y, step r (enc' s) (enc x) (enc y) = some (enc' (g r s x y)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hX : ∀ (i : Fin M) (k : Fin N),
      (cell bs₀ a w (i * lda + k)).bind (l.decode t) = some (enc (X i k)))
    (hY : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b w (cond tb (j * ldb + k) (k * ldb + j))).bind (l.decode t) = some (enc (Y k j)))
    (hg : gemm l t t' a b c w w' M N P lda ldb ldc tb step fin (enc' b₀) bs₀ bs = true)
    (i : Fin M) (j : Fin P) :
    (cell bs c w' (i * ldc + j)).bind (l.decode t') =
      some (enc'' (h ((List.finRange N).foldl (fun s (k : Fin N) => g k s (X i k) (Y k j)) b₀))) :=
  gemmAt_cell (h := fun _ _ => h) b₀ hop (fun _ _ => hfin) hX hY hg i j

/-- **`zipCell` at an encoded fold is the operation with the third block's entry**, for every
layout `l`, type `t`, map `enc₂`, block `r`, width `w`, stride `ld`, sizes `M`, `P`, tensor
`R : Tensor δ [M, P]` held at stride `ld` in `bs₀`, readings `dec₁`, `dec₂` that read `enc' s`
back as `s` and `enc₂ z` as `z`, writing `enc''`, operation `g`, indices `i < M`, `j < P` and
fold `s`: `zipCell ... i j (enc' s)` is `enc'' (g s (Tensor.get2 R i j))`. -/
theorem zipCell_enc {δ : Type} [Storage δ] {enc₂ : δ → Val} {r w ld M P : Nat}
    {R : Tensor δ [M, P]} {dec₁ : Val → Option β} {dec₂ : Val → Option δ} {g : β → δ → γ}
    (hR : Mat l t enc₂ r w ld R bs₀) (h₁ : ∀ s, dec₁ (enc' s) = some s)
    (h₂ : ∀ z, dec₂ (enc₂ z) = some z) (i : Fin M) (j : Fin P) (s : β) :
    zipCell l t r w ld bs₀ dec₁ dec₂ enc'' g i j (enc' s) =
      some (enc'' (g s (Tensor.get2 R i j))) := by
  rw [zipCell, hR i j, Option.bind_some, liftAcc_enc h₁ h₂]

/-- **A final map by a value of the destination's coordinates reads TorchLean's tensor of those
values**, for every reading `dec` that reads `enc' s` back as `s`, writing `enc''`, operation
`g : β → δ → γ`, values `F : Nat → Nat → δ` of the coordinates (a kernel's `sitofp` of index
arithmetic), sizes `M`, `P`, indices `i < M`, `j < P` and fold `s`: `lift dec enc'' (g · (F i j))`
at `enc' s` is `enc'' (g s e)`, `e` entry `(i, j)` of the tensor `Tensor.ofCoordFn` of `F`. -/
theorem lift_coord {δ : Type} [Storage δ] {dec : Val → Option β} {M P : Nat}
    (hd : ∀ s, dec (enc' s) = some s) (g : β → δ → γ) (F : Nat → Nat → δ) (i : Fin M) (j : Fin P)
    (s : β) :
    lift dec enc'' (fun s => g s (F i j)) (enc' s) = some (enc'' (g s (Tensor.get2
      (Tensor.ofCoordFn (s := [M, P]) fun c => F c.1 c.2.1) i j))) := by
  rw [lift_enc hd, Tensor.get2_eq_apply, Tensor.get_ofCoordFn]

variable [Storage α] [Storage β] [Storage γ]

/-- **The right factor read transposed holds TorchLean's transpose**, for every layout `l`, type
`t`, map `enc`, block `b`, width `w`, stride `ldb`, sizes `P`, `N`, tensor `z : Tensor α [P, N]`
held at stride `ldb` in `bs₀`, and indices `k < N`, `j < P`: cell `j * ldb + k` (`cond true`)
reads `enc` of entry `(k, j)` of `Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]`. -/
theorem mat_transpose {b w ldb P N : Nat} {z : Tensor α [P, N]} (hz : Mat l t enc b w ldb z bs₀)
    (k : Fin N) (j : Fin P) :
    (cell bs₀ b w (cond true (j * ldb + k) (k * ldb + j))).bind (l.decode t) =
      some (enc (Tensor.get2 (Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]) k j)) := by
  rw [Tensor.get2_permute_adjacentSwap]
  exact hz j k

/-- **The gemm spec at coordinates and an exact widened step gives every tensor whose entries are
the final map of TorchLean's `Tensor.matmul`**, for every layout, types `t`, `t'`, maps `enc`,
`enc'`, `enc''`, widening `u : α → β` into an accumulator type with `+`, `*` and `0`, final map
`h : Fin M → Fin P → β → γ` (any function of the destination's coordinates and the sum), value
step taking `enc' s`, `enc p`, `enc q` to `enc' (s + u p * u q)`, final map `fin` taking, at every
`i < M`, `j < P`, `enc' s` to `enc'' (h i j s)`, blocks (the destination `c` any block), widths,
sizes `M`, `N`, `P`, strides `lda`, `ldb`, `ldc`, flag `tb`, tensors `x : Tensor α [M, N]`,
`y : Tensor α [N, P]` and `T : Tensor γ [M, P]` whose entry `(i, j)` is `h i j` of entry `(i, j)`
of `Tensor.matmul (Tensor.map u x) (Tensor.map u y)`: `Spec.gemmAt ... tb step fin (enc' 0) bs₀
bs`, a source holding `x` at stride `lda` and cells `cond tb (j * ldb + k) (k * ldb + j)` reading
`y`'s entry `(k, j)` in `bs₀` give a destination holding `T` at stride `ldc` in `bs`. -/
theorem holds_gemmAt [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Val → Option Val} {u : α → β}
    {h : Fin M → Fin P → β → γ} {x : Tensor α [M, N]} {y : Tensor α [N, P]} {T : Tensor γ [M, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc' s) = some (enc'' (h i j s)))
    (hT : ∀ i j, Tensor.get2 T i j =
      h i j (Tensor.get2 (Tensor.matmul (Tensor.map u x) (Tensor.map u y)) i j))
    (hg : gemmAt l t t' a b c w w' M N P lda ldb ldc tb step fin (enc' 0) bs₀ bs = true)
    (hx : Mat l t enc a w lda x bs₀)
    (hy : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b w (cond tb (j * ldb + k) (k * ldb + j))).bind (l.decode t) =
        some (enc (Tensor.get2 y k j))) :
    Mat l t' enc'' c w' ldc T bs := by
  intro i j
  rw [hT]
  simp only [Tensor.get2_map, Tensor.get2_matmul]
  exact gemmAt_cell (g := fun _ s p q => s + u p * u q) 0 hop hfin hx hy hg i j

/-- **The gemm spec at an exact widened step gives TorchLean's `Tensor.matmul`**, for every
layout, types `t`, `t'`, maps `enc`, `enc'`, `enc''`, widening `u : α → β` into an accumulator
type with `+`, `*` and `0`, narrowing `h : β → γ`, value step taking `enc' s`, `enc p`, `enc q` to
`enc' (s + u p * u q)`, final map taking `enc' s` to `enc'' (h s)`, blocks, widths, sizes `M`,
`N`, `P`, strides `lda`, `ldb`, `ldc` and tensors `x : Tensor α [M, N]`, `y : Tensor α [N, P]`:
`Spec.gemm ... false step fin (enc' 0) bs₀ bs` and sources holding `x` at stride `lda` and `y` at
stride `ldb` in `bs₀` give a destination holding
`Tensor.map h (Tensor.matmul (Tensor.map u x) (Tensor.map u y))` at stride `ldc` in `bs`
(`holds_gemmAt` at `h` the same at every coordinate). -/
theorem holds_gemm [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc : Nat}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {u : α → β} {h : β → γ}
    {x : Tensor α [M, N]} {y : Tensor α [N, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hg : gemm l t t' a b c w w' M N P lda ldb ldc false step fin (enc' 0) bs₀ bs = true)
    (hx : Mat l t enc a w lda x bs₀) (hy : Mat l t enc b w ldb y bs₀) :
    Mat l t' enc'' c w' ldc (Tensor.map h (Tensor.matmul (Tensor.map u x) (Tensor.map u y))) bs :=
  holds_gemmAt (h := fun _ _ => h) hop (fun _ _ => hfin) (fun _ _ => Tensor.get2_map ..) hg hx hy

/-- **The gemm spec against a transposed right factor gives TorchLean's `Tensor.matmul` with its
transpose**, for every layout, types, maps, widening `u` into an accumulator type with `+`, `*`
and `0`, narrowing `h`, value step taking `enc' s`, `enc p`, `enc q` to `enc' (s + u p * u q)`,
final map taking `enc' s` to `enc'' (h s)`, blocks, widths, sizes `M`, `N`, `P`, strides and
tensors `x : Tensor α [M, N]`, `z : Tensor α [P, N]`: `Spec.gemm ... true step fin (enc' 0) bs₀
bs` and sources holding `x` at stride `lda` and `z` at stride `ldb` in `bs₀` give a destination
holding `Tensor.map h (Tensor.matmul (Tensor.map u x) (Tensor.map u zᵀ))` at stride `ldc`, `zᵀ`
TorchLean's `Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]` (row `i` of `x` against row
`j` of `z`, as a linear layer `x Wᵀ`; `holds_gemmAt` at `mat_transpose`). -/
theorem holds_gemmT [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc : Nat}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {u : α → β} {h : β → γ}
    {x : Tensor α [M, N]} {z : Tensor α [P, N]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hg : gemm l t t' a b c w w' M N P lda ldb ldc true step fin (enc' 0) bs₀ bs = true)
    (hx : Mat l t enc a w lda x bs₀) (hz : Mat l t enc b w ldb z bs₀) :
    Mat l t' enc'' c w' ldc (Tensor.map h (Tensor.matmul (Tensor.map u x)
      (Tensor.map u (Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P])))) bs :=
  holds_gemmAt (h := fun _ _ => h) hop (fun _ _ => hfin) (fun _ _ => Tensor.get2_map ..) hg hx
    (mat_transpose hz)

/-- **The gemm spec with an operation by a third tensor gives TorchLean's `Tensor.zipWith` of the
matrix product with that tensor**, for every layout, types, maps, widening `u` into an accumulator
type with `+`, `*` and `0`, element operation `g : β → δ → γ`, tensor `R : Tensor δ [M, P]` (a
bias or residual block held at the destination's coordinates, `zipCell_enc`, or a tensor of
values of the coordinates, `lift_coord`), value step taking `enc' s`, `enc p`, `enc q` to
`enc' (s + u p * u q)`, final map `fin` taking, at every `i < M`, `j < P`, `enc' s` to
`enc'' (g s (Tensor.get2 R i j))`, blocks, widths, sizes, strides, flag `tb` and tensors `x`, `y`
(cells `cond tb (j * ldb + k) (k * ldb + j)` reading `y`'s entry `(k, j)`; `mat_transpose` at
`tb` true): `Spec.gemmAt ... tb step fin (enc' 0) bs₀ bs` gives a destination holding
`Tensor.zipWith g (Tensor.matmul (Tensor.map u x) (Tensor.map u y)) R` at stride `ldc`
(`holds_gemmAt` at `h i j s = g s (Tensor.get2 R i j)`). -/
theorem holds_gemmZip {δ : Type} [Storage δ] [Add β] [Mul β] [Zero β]
    {a b c w w' M N P lda ldb ldc : Nat} {tb : Bool} {step : Nat → Val → Val → Val → Option Val}
    {fin : Nat → Nat → Val → Option Val} {u : α → β} {g : β → δ → γ} {x : Tensor α [M, N]}
    {y : Tensor α [N, P]} {R : Tensor δ [M, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc' s) = some (enc'' (g s (Tensor.get2 R i j))))
    (hg : gemmAt l t t' a b c w w' M N P lda ldb ldc tb step fin (enc' 0) bs₀ bs = true)
    (hx : Mat l t enc a w lda x bs₀)
    (hy : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b w (cond tb (j * ldb + k) (k * ldb + j))).bind (l.decode t) =
        some (enc (Tensor.get2 y k j))) :
    Mat l t' enc'' c w' ldc (Tensor.zipWith g (Tensor.matmul (Tensor.map u x) (Tensor.map u y)) R)
      bs :=
  holds_gemmAt hop hfin (fun _ _ => Tensor.get2_zipWith ..) hg hx hy

end Spec

end MojoProof.Sem
