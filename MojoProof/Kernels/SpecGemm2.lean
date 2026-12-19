import MojoProof.Kernels.SpecTorch

/-!
# The strided gemm spec at two factor types

An attention product (mha_bmm1 at `bfloat16` values) multiplies a `float32` score matrix by a
`bfloat16` value matrix. This module states the strided gemm spec with each factor read at its own
type and width, and proves what a cell of it reads. The one-type specs are its instances:
MojoProof/Kernels/SpecMatmul.lean defines `Spec.dotCells` as `dot2Cells` at one type and width,
MojoProof/Kernels/SpecGemm.lean `Spec.gemmAt` as `gemm2At` at one type and width, and reads its
cells from here:

* `MojoProof.Sem.Spec.liftDot2 dec₁ dec₂ dec₃ enc' g`: the value step of an element step
  `g : β → α → δ → β` reading the accumulator, the left and the right factor at their own types;
  `Spec.liftDot2_enc` its side condition at encoded values;
* `Spec.dot2Cells l ta tb a b wa wb pa pb step init bs₀ k`: the fold of `step` over `k` cells,
  cell `pa r` of `wa` bytes of block `a` decoded at `ta` and cell `pb r` of `wb` bytes of block `b`
  at `tb`; `Spec.dot2Cells_eq` its value at cells of known readings;
* `Spec.gemm2At l ta tb t' a b c wa wb w' M N P lda ldb ldc tB step fin init bs₀ bs`: every
  destination cell `i * ldc + j` reads the final map of the fold `dot2Cells` of row `i` and column
  `j`; `Spec.gemm2At_cell`: a cell of `gemm2At` reads the final map of the fold of its row and
  column.

What is proved for all programs: these theorems, for every layout, types, widths, sizes, strides,
step and final map. MojoProof/Kernels/SpecBmm.lean states the batched spec with them. Nothing
here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- The value step of an element step `g` (accumulator, left factor, right factor), for every
readings `dec₁` (the accumulator), `dec₂` (the left factor), `dec₃` (the right factor) and
writing `enc'`: at every step index, `g` of the three elements read, written by `enc'` (`none`
where one reads none). -/
def liftDot2 {α δ β : Type} (dec₁ : Val → Option β) (dec₂ : Val → Option α)
    (dec₃ : Val → Option δ) (enc' : β → Val) (g : β → α → δ → β) (_ : Nat) (s u v : Val) :
    Option Val :=
  (dec₁ s).bind fun x => (dec₂ u).bind fun y => (dec₃ v).map fun z => enc' (g x y z)

/-- `liftDot2` at encoded elements is the encoded result, for every readings `dec₁`, `dec₂`,
`dec₃` that read `enc' s` back as `s`, `enc x` as `x` and `encB y` as `y`, element step, index
and elements. -/
theorem liftDot2_enc {α δ β : Type} {dec₁ : Val → Option β} {dec₂ : Val → Option α}
    {dec₃ : Val → Option δ} {enc : α → Val} {encB : δ → Val} {enc' : β → Val}
    {g : β → α → δ → β} (h₁ : ∀ s, dec₁ (enc' s) = some s) (h₂ : ∀ a, dec₂ (enc a) = some a)
    (h₃ : ∀ d, dec₃ (encB d) = some d) (r : Nat) (s : β) (x : α) (y : δ) :
    liftDot2 dec₁ dec₂ dec₃ enc' g r (enc' s) (enc x) (encB y) = some (enc' (g s x y)) := by
  rw [liftDot2, h₁, Option.bind_some, h₂, Option.bind_some, h₃, Option.map_some]

/-- **The fold of a step over the cells of two factors of two types**, for every layout `l`,
types `ta`, `tb`, blocks `a`, `b`, widths `wa`, `wb`, position maps `pa`, `pb`, step, start and
blocks `bs₀`: after `k + 1` steps, step `k` of the fold after `k`, cell `pa k` of `wa` bytes of
`a` decoded at `ta` and cell `pb k` of `wb` bytes of `b` decoded at `tb` (`none` where a cell is
absent or reads none). -/
def dot2Cells (l : Layout) (ta tb : Ty) (a b wa wb : Nat) (pa pb : Nat → Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ : Nat → Option Block) :
    Nat → Option Val
  | 0 => some init
  | k + 1 => (dot2Cells l ta tb a b wa wb pa pb step init bs₀ k).bind fun acc =>
      ((cell bs₀ a wa (pa k)).bind (l.decode ta)).bind fun u =>
        ((cell bs₀ b wb (pb k)).bind (l.decode tb)).bind (step k acc u)

variable {α δ β γ : Type} {l : Layout} {ta tb t' : Ty} {enc : α → Val} {encB : δ → Val}
  {enc' : β → Val} {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- **The two-type fold over cells of known readings**, for every layout, types `ta`, `tb`, maps
`enc`, `encB`, `enc'`, blocks, widths, position maps, element step `g` whose value step takes
`enc' s`, `enc x`, `encB y` to `enc' (g r s x y)`, bound `K`, entries `X : Fin K → α`,
`Y : Fin K → δ` with cell `pa r` reading `enc (X r)` and cell `pb r` reading `encB (Y r)` in
`bs₀` for every `r < K`, start `b₀` and count `k ≤ K`: the fold is `enc'` of `Fin.foldl k` of
`g` from `b₀`. -/
theorem dot2Cells_eq {a b wa wb : Nat} {pa pb : Nat → Nat}
    {step : Nat → Val → Val → Val → Option Val} {g : Nat → β → α → δ → β} {K : Nat}
    {X : Fin K → α} {Y : Fin K → δ}
    (hop : ∀ r s x y, step r (enc' s) (enc x) (encB y) = some (enc' (g r s x y)))
    (hX : ∀ r (hr : r < K), (cell bs₀ a wa (pa r)).bind (l.decode ta) = some (enc (X ⟨r, hr⟩)))
    (hY : ∀ r (hr : r < K), (cell bs₀ b wb (pb r)).bind (l.decode tb) = some (encB (Y ⟨r, hr⟩)))
    (b₀ : β) :
    ∀ (k : Nat) (hk : k ≤ K), dot2Cells l ta tb a b wa wb pa pb step (enc' b₀) bs₀ k =
      some (enc' (Fin.foldl k (fun s (r : Fin k) =>
        g r s (X (Fin.castLE hk r)) (Y (Fin.castLE hk r))) b₀))
  | 0, _ => by rw [dot2Cells, Fin.foldl_zero]
  | k + 1, hk => by
    rw [dot2Cells, dot2Cells_eq hop hX hY b₀ k (Nat.le_of_succ_le hk), Option.bind_some,
      hX k hk, Option.bind_some, hY k hk, Option.bind_some, hop, Fin.foldl_succ_last]
    rfl

/-- **The strided gemm spec at coordinates and two factor types**, for every layout `l`, types
`ta` (the left factor), `tb` (the right factor) and `t'` (the destination), blocks `a`, `b`, `c`,
widths `wa`, `wb`, `w'`, sizes `M`, `N`, `P`, row strides `lda`, `ldb`, `ldc`, flag `tB`, step,
final map `fin`, start and blocks `bs₀`, `bs`: for every `i < M` and `j < P`, cell
`i * ldc + j` of `w'` bytes of block `c` of `bs` decodes at `t'` to `fin i j` of the fold
`Spec.dot2Cells` over `N` steps at the cells `i * lda + r` of `a` (read at `ta`, `wa` bytes) and,
of `b` (read at `tb`, `wb` bytes), `j * ldb + r` when `tB` and `r * ldb + j` when not, false
where that is none. -/
def gemm2At (l : Layout) (ta tb t' : Ty) (a b c wa wb w' M N P lda ldb ldc : Nat) (tB : Bool)
    (step : Nat → Val → Val → Val → Option Val) (fin : Nat → Nat → Val → Option Val) (init : Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range M).all fun i => (List.range P).all fun j =>
    match (dot2Cells l ta tb a b wa wb (fun r => i * lda + r)
        (fun r => cond tB (j * ldb + r) (r * ldb + j)) step init bs₀ N).bind (fin i j) with
    | some v => decide ((cell bs c w' (i * ldc + j)).bind (l.decode t') = some v)
    | none => false

/-- **A cell of the two-type gemm spec is the final map of the fold of its row and column**, for
every layout, types `ta`, `tb`, `t'`, maps `enc`, `encB`, `enc'`, `enc''`, blocks `a`, `b`, `c`,
widths, sizes `M`, `N`, `P`, strides `lda`, `ldb`, `ldc`, flag `tB`, element step `g` whose value
step takes `enc' s`, `enc x`, `encB y` to `enc' (g r s x y)`, final map `fin` taking, at every
`i < M` and `j < P`, `enc' s` to `enc'' (h i j s)`, start `b₀`, factors `X : Fin M → Fin N → α`
read at the cells `i * lda + k` of `a` and `Y : Fin N → Fin P → δ` at the cells
`cond tB (j * ldb + k) (k * ldb + j)` of `b` in `bs₀`, and indices `i`, `j`: `Spec.gemm2At`
gives a destination cell `i * ldc + j` reading
`enc'' (h i j ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀))` in `bs`. -/
theorem gemm2At_cell {a b c wa wb w' M N P lda ldb ldc : Nat} {tB : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Val → Option Val}
    {g : Nat → β → α → δ → β} {h : Fin M → Fin P → β → γ} {X : Fin M → Fin N → α}
    {Y : Fin N → Fin P → δ}
    (b₀ : β) (hop : ∀ r s x y, step r (enc' s) (enc x) (encB y) = some (enc' (g r s x y)))
    (hfin : ∀ (i : Fin M) (j : Fin P) s, fin i j (enc' s) = some (enc'' (h i j s)))
    (hX : ∀ (i : Fin M) (k : Fin N),
      (cell bs₀ a wa (i * lda + k)).bind (l.decode ta) = some (enc (X i k)))
    (hY : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b wb (cond tB (j * ldb + k) (k * ldb + j))).bind (l.decode tb) =
        some (encB (Y k j)))
    (hg : gemm2At l ta tb t' a b c wa wb w' M N P lda ldb ldc tB step fin (enc' b₀) bs₀ bs = true)
    (i : Fin M) (j : Fin P) :
    (cell bs c w' (i * ldc + j)).bind (l.decode t') = some (enc'' (h i j
      ((List.finRange N).foldl (fun s (k : Fin N) => g k s (X i k) (Y k j)) b₀))) := by
  have hc := List.all_eq_true.1 (List.all_eq_true.1 hg i (List.mem_range.2 i.isLt)) j
    (List.mem_range.2 j.isLt)
  rw [dot2Cells_eq (pa := fun r => (i : Nat) * lda + r)
    (pb := fun r => cond tB ((j : Nat) * ldb + r) (r * ldb + j)) (K := N) (X := X i)
    (Y := fun k => Y k j) hop (fun r hr => hX i ⟨r, hr⟩) (fun r hr => hY ⟨r, hr⟩ j) b₀ N
    (Nat.le_refl _), Option.bind_some, hfin] at hc
  rw [← Fin.foldl_eq_finRange_foldl]
  exact of_decide_eq_true hc

end Spec

end MojoProof.Sem
