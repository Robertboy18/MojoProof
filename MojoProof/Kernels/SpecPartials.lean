import MojoProof.Kernels.SpecFold
import MojoProof.Kernels.SpecMatmul

/-!
# The partial-sum reduction spec against TorchLean's sum over the outer axis

A blockwise reduction (blockwise_scaled_fp8's partials_reduce) holds a `[K, N]` source of `K`
partial results of `N` columns each, row-major, and stores in destination cell `j` the left fold of
an operation over column `j`, in the kernel's order: rows `0, 1, ..., K - 1`, cells `j`, `N + j`,
..., `(K - 1) * N + j`. This module states that as a decidable spec of the blocks a run starts
with (the source, `bs₀`) and ends with (the destination, `bs`), and proves it gives TorchLean's
fold of each column, for every element types, codecs, operation, start and extents `K`, `N`:

* `MojoProof.Sem.Spec.foldCells_eq`: the value fold `Spec.foldCells`
  (MojoProof/Kernels/SpecFold.lean) over cells whose readings are `enc (X r)` is `enc'` of
  `Fin.foldl` of `g` over `X`, for every position map;
* `Spec.partials l t t' src dst w w' K N op init bs₀ bs`: every cell `j < N` of `w'` bytes of
  block `dst` of `bs` decodes at `t'` to `Spec.foldCells` at the positions `k * N + j`, `k < K`;
* `Spec.holds_partials`: when `op` takes `enc' b` and `enc a` to `enc' (g b a)` and the source holds
  `x : Tensor α [K, N]` in `bs₀`, destination cell `j` reads `enc'` of TorchLean's
  `Tensor.foldl g b` of column `j` (`Tensor.ofFn` of `Tensor.get2 x · j`);
* `Spec.holds_partialsSum`: at `g = (· + ·)` from `0`, the destination holds TorchLean's sum over
  the outer axis, `Tensor.reduceOuterAxis Tensor.sum x` (`Tensor.reduceOuterAxis_apply`,
  `Tensor.sum_eq_foldl`), each column added in row order.

The transfer: `Kernel.Sound.partials` and `Kernel.Sound.partialsSum`, one-line corollaries of
`Kernel.Sound.imp`, for every program, kernel, launch, arguments, memory, admission and `bs₀`. At
FloatLib's words, `op = Spec.lift2 (Val.float? f) (Val.ofFloat f) (· + ·)`
(MojoProof/Kernels/SpecElem.lean; `Spec.lift2_enc` is the side condition), each column's fold is
FloatLib's rounded addition in row order. The test (MojoProofTest/SpecPartials.lean) is the spec
at one memory and its row-order mutant. Nothing here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

variable {α β : Type} [Storage α] {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {bs₀ bs : Nat → Option Block}

omit [Storage α] in
/-- **The value fold over cells of known readings**, for every layout, type, maps `enc`, `enc'`,
block `src`, width `w`, position map `pos`, operation `g` whose value operation `op` takes
`enc' b`, `enc a` to `enc' (g b a)`, bound `K`, entries `X : Fin K → α` with cell `pos r` reading
`enc (X r)` in `bs₀` for every `r < K`, start `b` and count `k ≤ K`: the fold of cells
`pos 0, ..., pos (k - 1)` is `enc'` of `Fin.foldl k` of `g` from `b` over `X`. -/
theorem foldCells_eq {src w K : Nat} {pos : Nat → Nat} {op : Val → Val → Option Val}
    {g : β → α → β} {X : Fin K → α}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hX : ∀ r (hr : r < K), (cell bs₀ src w (pos r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (b : β) :
    ∀ (k : Nat) (hk : k ≤ K), foldCells l t src w pos op (enc' b) bs₀ k =
      some (enc' (Fin.foldl k (fun c (r : Fin k) => g c (X (Fin.castLE hk r))) b))
  | 0, _ => by rw [foldCells, Fin.foldl_zero]
  | k + 1, hk => by
    rw [foldCells, foldCells_eq hop hX b k (Nat.le_of_succ_le hk), Option.bind_some, hX k hk,
      Option.bind_some, hop, Fin.foldl_succ_last]
    rfl

/-- **The partial-sum reduction spec**, for every layout `l`, types `t`, `t'`, blocks `src`,
`dst`, widths `w`, `w'`, extents `K` (rows, the partials) and `N` (columns), operation `op`, start
`init` and blocks `bs₀`, `bs`: every cell `j < N` of `w'` bytes of block `dst` of `bs` decodes at
`t'` to the fold `foldCells l t src w (fun k => k * N + j) op init bs₀ K`, column `j` of the
row-major `[K, N]` source in row order (false where a fold is none). -/
def partials (l : Layout) (t t' : Ty) (src dst w w' K N : Nat) (op : Val → Val → Option Val)
    (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range N).all fun j =>
    match foldCells l t src w (fun k => k * N + j) op init bs₀ K with
    | some r => decide ((cell bs dst w' j).bind (l.decode t') = some r)
    | none => false

/-- **The partial-sum spec gives TorchLean's fold of each column**, for every layout, types `t`,
`t'`, maps `enc`, `enc'`, blocks `src`, `dst`, widths `w`, `w'`, extents `K`, `N`, tensor
`x : Tensor α [K, N]`, operation `g` whose value operation `op` takes `enc' b`, `enc a` to
`enc' (g b a)`, start `b` and column `j`: `Spec.partials ... K N op (enc' b) bs₀ bs` and a source
holding `x` in `bs₀` give a destination whose cell `j` reads `enc'` of `Tensor.foldl g b` of
column `j` of `x` in `bs`. -/
theorem holds_partials {src dst w w' K N : Nat} {x : Tensor α [K, N]} {g : β → α → β}
    {op : Val → Val → Option Val} {b : β} (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hg : partials l t t' src dst w w' K N op (enc' b) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [K, N]) x bs₀) (j : Fin N) :
    (cell bs dst w' j).bind (l.decode t') =
      some (enc' (Tensor.foldl g b (Tensor.ofFn fun k : Fin K => Tensor.get2 x k j))) := by
  have hj := List.all_eq_true.1 hg j (List.mem_range.2 j.isLt)
  rw [foldCells_eq hop (X := fun k => Tensor.get2 x k j) (fun r hr => holds_get2 hx ⟨r, hr⟩ j) b
    K (Nat.le_refl _)] at hj
  rw [Tensor.foldl_ofFn, ← Fin.foldl_eq_foldl_finRange]
  exact of_decide_eq_true hj

/-- **The partial-sum spec at `+` from zero gives TorchLean's sum over the outer axis**, for
every layout, types, maps `enc`, `enc'` (one element type with `Add` and `Zero`), value operation
`op` taking `enc' b`, `enc a` to `enc' (b + a)`, blocks, widths, extents `K`, `N` and tensor
`x : Tensor α [K, N]`: the destination holds the `N` entries of
`Tensor.reduceOuterAxis Tensor.sum x`, each column's sum in row order. -/
theorem holds_partialsSum [Add α] [Zero α] {enc' : α → Val} {src dst w w' K N : Nat}
    {x : Tensor α [K, N]} {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (hg : partials l t t' src dst w w' K N op (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [K, N]) x bs₀) :
    Holds l t' enc' dst w' N (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x) bs := by
  rintro ⟨j, ⟨⟩⟩ _
  rw [equivFin_one, Tensor.reduceOuterAxis_apply, Tensor.sum_eq_foldl]
  exact holds_partials hop hg hx j

end Spec

variable {α β : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch}
  {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the partial-sum spec is sound for TorchLean's fold of each column**, for
every program, kernel, launch, arguments, memory, admission, layout `l`, types `t`, `t'`, maps
`enc`, `enc'`, operation `g` with value operation `op` taking `enc' b`, `enc a` to `enc' (g b a)`,
blocks, widths, start `b`, extents `K`, `N` and blocks `bs₀`: `Kernel.Sound` at
`Spec.partials l t t' src dst w w' K N op (enc' b) bs₀` gives it at "whenever the source holds
`x : Tensor α [K, N]` in `bs₀`, every destination cell `j` reads `enc'` of `Tensor.foldl g b` of
column `j`" (`Spec.holds_partials`). -/
theorem Kernel.Sound.partials {src dst w w' K N : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty) (enc : α → Val) (enc' : β → Val) {g : β → α → β}
    {op : Val → Val → Option Val} (b : β)
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.partials l t t' src dst w w' K N op (enc' b) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [K, N],
      Spec.Holds l t enc src w (Shape.size [K, N]) x bs₀ → ∀ j : Fin N,
        (Spec.cell bs dst w' j).bind (l.decode t') =
          some (enc' (Tensor.foldl g b (Tensor.ofFn fun k : Fin K => Tensor.get2 x k j)))) :=
  h.imp fun _ hb _ hx j => Spec.holds_partials hop hb hx j

/-- **A kernel sound for the partial-sum spec at `+` from zero is sound for TorchLean's sum over
the outer axis**, for every program, kernel, launch, arguments, memory, admission, layout, types,
maps `enc`, `enc'` (one element type with `Add` and `Zero`), value operation `op` taking `enc' b`,
`enc a` to `enc' (b + a)`, blocks, widths, extents `K`, `N` and blocks `bs₀`: whenever the source
holds `x : Tensor α [K, N]` in `bs₀`, the destination holds `Tensor.reduceOuterAxis Tensor.sum x`
(`Spec.holds_partialsSum`). -/
theorem Kernel.Sound.partialsSum {src dst w w' K N : Nat} {bs₀ : Nat → Option Block}
    [Add α] [Zero α] (l : Layout) (t t' : Ty) (enc enc' : α → Val) {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.partials l t t' src dst w w' K N op (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [K, N],
      Spec.Holds l t enc src w (Shape.size [K, N]) x bs₀ →
        Spec.Holds l t' enc' dst w' N (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x) bs) :=
  h.imp fun _ hb _ hx => Spec.holds_partialsSum hop hb hx

end MojoProof.Sem
