import MojoProof.Kernels.SpecPartials

/-!
# The partial-sum reduction spec at a row stride, narrowed, against TorchLean

MojoProof/Kernels/SpecPartials.lean states the partial-sum reduction when the destination holds
every column of a `[K, N]` source. A launch of fewer threads than the source has columns writes
only the first `N` of `S` columns, and a kernel that sums at `float32` and stores `bfloat16`
narrows each sum before its store. This module states both: the source is `[K, S]` row-major, the
destination's first `N` cells are checked, and each fold goes through a final value map `fin`.

* `MojoProof.Sem.Spec.partialsAt l t t' src dst w w' K S N op fin init bs₀ bs`: every cell `j < N`
  of `w'` bytes of block `dst` of `bs` decodes at `t'` to `fin r`, where `r` is the fold
  `Spec.foldCells l t src w (fun k => k * S + j) op init bs₀ K` (false where a fold is none).
* `Spec.holds_partialsAt`: when `op` takes `enc' b` and `enc a` to `enc' (g b a)`, `fin` takes
  `enc' c` to `enc'' (h c)` and the source holds `x : Tensor α [K, S]` in `bs₀`, destination cell
  `j < N` reads `enc''` of `h` of TorchLean's `Tensor.foldl g b` of column `j`.
* `Spec.holds_partialsMap`: at `g = (· + ·)` from `0`, the destination holds the first `N` entries
  of `Tensor.map h (Tensor.reduceOuterAxis Tensor.sum x)`, each column added in row order.
* `Kernel.Sound.partialsMap`: the transfer, a one-line corollary of `Kernel.Sound.imp`.

What is proved for all programs: these theorems, for every layout, element types, codecs,
operation, final map, start, extents `K`, `S` and count `N`. At FloatLib's words `op` is
`Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)` and `fin` is `some` (with `h = id`)
or `Spec.lift (Val.float? .float) (Val.ofFloat .bfloat) (Model.cast ..)` (`Spec.lift_enc` is the
side condition). A sweep row's use is at one launch, arguments and memory. Nothing here is
trusted. The tests are MojoProofTest/SpecPartialsAt.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

variable {α β γ : Type} [Storage α] [Storage γ] {l : Layout} {t t' : Ty} {enc : α → Val}
  {enc' : β → Val} {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- **The partial-sum reduction spec at row stride `S`, narrowed by `fin`**, for every layout
`l`, types `t`, `t'`, blocks `src`, `dst`, widths `w`, `w'`, extents `K` (rows) and `S` (the row
stride), count `N`, operation `op`, final map `fin`, start `init` and blocks `bs₀`, `bs`: every
cell `j < N` of `w'` bytes of block `dst` of `bs` decodes at `t'` to `fin` of the fold
`foldCells l t src w (fun k => k * S + j) op init bs₀ K` (false where a fold is none). -/
def partialsAt (l : Layout) (t t' : Ty) (src dst w w' K S N : Nat) (op : Val → Val → Option Val)
    (fin : Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range N).all fun j =>
    match foldCells l t src w (fun k => k * S + j) op init bs₀ K with
    | some r => decide ((cell bs dst w' j).bind (l.decode t') = fin r)
    | none => false

omit [Storage γ] in
/-- **The strided partial-sum spec gives `h` of TorchLean's fold of each column**, for every
layout, types `t`, `t'`, maps `enc`, `enc'`, `enc''`, blocks, widths, extents `K`, `S`, count
`N`, tensor `x : Tensor α [K, S]`, operation `g` whose value operation `op` takes `enc' b`,
`enc a` to `enc' (g b a)`, map `h` whose value map `fin` takes `enc' c` to `enc'' (h c)`, start
`b` and column `j < N`: `Spec.partialsAt ... K S N op fin (enc' b) bs₀ bs` and a source holding
`x` in `bs₀` give a destination whose cell `j` reads `enc''` of `h` of `Tensor.foldl g b` of
column `j` of `x` in `bs`. -/
theorem holds_partialsAt {src dst w w' K S N : Nat} {x : Tensor α [K, S]} {g : β → α → β}
    {op : Val → Val → Option Val} {fin : Val → Option Val} {h : β → γ} {b : β}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hfin : ∀ c, fin (enc' c) = some (enc'' (h c)))
    (hg : partialsAt l t t' src dst w w' K S N op fin (enc' b) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [K, S]) x bs₀) (j : Fin S) (hj : j.val < N) :
    (cell bs dst w' j).bind (l.decode t') =
      some (enc'' (h (Tensor.foldl g b (Tensor.ofFn fun k : Fin K => Tensor.get2 x k j)))) := by
  have hc := List.all_eq_true.1 hg j (List.mem_range.2 hj)
  rw [foldCells_eq hop (X := fun k => Tensor.get2 x k j) (fun r hr => holds_get2 hx ⟨r, hr⟩ j) b
    K (Nat.le_refl _)] at hc
  rw [Tensor.foldl_ofFn, ← Fin.foldl_eq_foldl_finRange, ← hfin]
  exact of_decide_eq_true hc

/-- **The strided partial-sum spec at `+` from zero gives `h` of TorchLean's sum over the outer
axis**, for every layout, types, maps `enc`, `enc'` (one element type with `Add` and `Zero`) and
`enc''`, value operation `op` taking `enc' b`, `enc a` to `enc' (b + a)`, map `h` whose value map
`fin` takes `enc' c` to `enc'' (h c)`, blocks, widths, extents `K`, `S`, count `N` and tensor
`x : Tensor α [K, S]`: the destination holds the first `N` entries of
`Tensor.map h (Tensor.reduceOuterAxis Tensor.sum x)`, each column's sum in row order. -/
theorem holds_partialsMap [Add α] [Zero α] {enc' : α → Val} {src dst w w' K S N : Nat}
    {x : Tensor α [K, S]} {op : Val → Val → Option Val} {fin : Val → Option Val} {h : α → γ}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (hfin : ∀ c, fin (enc' c) = some (enc'' (h c)))
    (hg : partialsAt l t t' src dst w w' K S N op fin (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [K, S]) x bs₀) :
    Holds l t' enc'' dst w' N (Tensor.map h (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x))
      bs := by
  rintro ⟨j, ⟨⟩⟩ hj
  rw [equivFin_one] at hj
  rw [Tensor.map_apply, equivFin_one, Tensor.reduceOuterAxis_apply, Tensor.sum_eq_foldl]
  exact holds_partialsAt hop hfin hg hx j hj

end Spec

variable {α γ : Type} [Storage α] [Storage γ] {prog : Program} {fn : Func} {L : Launch}
  {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the strided partial-sum spec at `+` from zero is sound for `h` of
TorchLean's sum over the outer axis**, for every program, kernel, launch, arguments, memory,
admission, layout, types, maps `enc`, `enc'` (one element type with `Add` and `Zero`) and
`enc''`, value operation `op` taking `enc' b`, `enc a` to `enc' (b + a)`, map `h` whose value map
`fin` takes `enc' c` to `enc'' (h c)`, blocks, widths, extents `K`, `S`, count `N` and blocks
`bs₀`: whenever the source holds `x : Tensor α [K, S]` in `bs₀`, the destination holds the first
`N` entries of `Tensor.map h (Tensor.reduceOuterAxis Tensor.sum x)` (`Spec.holds_partialsMap`). -/
theorem Kernel.Sound.partialsMap {src dst w w' K S N : Nat} {bs₀ : Nat → Option Block}
    [Add α] [Zero α] (l : Layout) (t t' : Ty) (enc enc' : α → Val) (enc'' : γ → Val) (h : α → γ)
    {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (hfin : ∀ c, fin (enc' c) = some (enc'' (h c)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.partialsAt l t t' src dst w w' K S N op fin (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [K, S],
      Spec.Holds l t enc src w (Shape.size [K, S]) x bs₀ →
        Spec.Holds l t' enc'' dst w' N
          (Tensor.map h (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x)) bs) :=
  hs.imp fun _ hb _ hx => Spec.holds_partialsMap hop hfin hb hx

end MojoProof.Sem
