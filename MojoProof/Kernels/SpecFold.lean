import MojoProof.Kernels.SpecTorch

/-!
# The fixed-order reduction spec against TorchLean's fold

A serial reduction stores in one destination cell the left fold of an operation over the cells
of a source in a fixed order: `0, 1, ..., n - 1`, or reversed, `n - 1, ..., 1, 0`. This module
states that as a decidable spec of the blocks a run starts with (the source, `bs₀`) and ends with
(the destination, `bs`), and proves it gives TorchLean's left fold, for every element types,
codecs, operation and start (and every shape in index order, every length in reverse):

* `MojoProof.Sem.Spec.foldCells l t src w pos op init bs₀ k`: the value fold of `op` from `init`
  over the cells `pos 0, ..., pos (k - 1)` of `w` bytes of block `src`, each read at `t` (`none`
  where a cell reads none or `op` gives none);
* `Spec.foldAt l t t' src dst w w' pos n op init bs₀ bs`: cell 0 of `w'` bytes of block `dst` in
  `bs` reads at `t'` the value `foldCells ... pos ... n`; `Spec.fold` is it at `pos = id`,
  `Spec.foldRev` at `pos k = n - 1 - k`;
* `Spec.foldCells_holds`: when `op` takes `enc' b` and `enc a` to `enc' (g b a)`, the source
  holds the whole of `x : Tensor α s` (`Spec.Holds` at `n = Shape.size s`) and `pos` stays below
  `Shape.size s`, the fold is `enc'` of `Fin.foldl k` of `g` over `x`'s row-major entries
  (`Tensor.getFlat`) at `pos 0, ..., pos (k - 1)`;
* `Spec.holds_fold`: so the index-order spec's destination cell 0 reads
  `enc' (Tensor.foldl g b x)` (`Tensor.foldl_eq_fin_foldl`); `Spec.holds_foldRev`: for
  `x : Tensor α [n]` the reversed spec's reads `enc' (Tensor.foldl g b (Tensor.flip x [0]))`,
  TorchLean's reversal along the one axis (`Spec.getFlat_flip`: its entry `i` is `x`'s `n - 1 - i`).

The transfer: `Kernel.Sound.foldl` and `Kernel.Sound.foldlRev`, one-line corollaries of
`Kernel.Sound.imp`: a kernel sound for `Spec.fold` (`Spec.foldRev`) at an operation `op` and
blocks `bs₀` is sound for "whenever the source holds `x` in `bs₀`, the destination's cell 0 reads
`enc' (Tensor.foldl g b x)`" (of `Tensor.flip x [0]`), at every program, kernel, launch,
arguments, memory, admission and `bs₀`; `Kernel.Sound.sum` and `Kernel.Sound.sumRev` their
instances at `g = (· + ·)`, `b = 0`: TorchLean's `Tensor.sum x` and `Tensor.sum (Tensor.flip x
[0])` (`Tensor.sum_eq_foldl`, the left fold in row-major order). At FloatLib's words,
`op = Spec.lift2 (Val.float? f) (Val.ofFloat f) (· + ·)` (MojoProof/Kernels/SpecElem.lean;
`Spec.lift2_enc` is the side condition), the fold is FloatLib's rounded addition in that fixed
order. TorchLean has `Tensor.foldl`, `Tensor.sum` and `Tensor.flip`; no op is defined again here.

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. The theorems here are for every program; the sweep's `sum` and `sumrev` rows
(cumsum_serial_total at `float32`, `float64`, `int32` and `int64`, without and with reversal,
scripts/sweep_sound.py) each use `Kernel.Sound.sum` or `Kernel.Sound.sumRev` at one launch of one
thread, one memory (a source of 4 cells: for a float `2^p` and three `1.0`s, whose rounded sum
tells index order from reverse or pairwise order; for an integer, `BitVec N`'s `+` by
`Val.bits? N`, 1 to 4) and the arguments' layout structs. The test
(MojoProofTest/SpecFold.lean) is the specs at one memory. Nothing here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **The value fold of a source's cells at positions `pos`**, for every layout `l`, type `t`,
block `src`, width `w`, position map `pos`, operation `op`, start `init`, blocks `bs₀` and count
`k`: `op` folded from `init` over cells `pos 0, ..., pos (k - 1)` of `w` bytes of block `src` of
`bs₀`, each decoded at `t`, in that order. -/
def foldCells (l : Layout) (t : Ty) (src w : Nat) (pos : Nat → Nat)
    (op : Val → Val → Option Val) (init : Val) (bs₀ : Nat → Option Block) : Nat → Option Val
  | 0 => some init
  | k + 1 => (foldCells l t src w pos op init bs₀ k).bind fun acc =>
      ((cell bs₀ src w (pos k)).bind (l.decode t)).bind (op acc)

/-- **The reduction spec at positions `pos`**, for every layout `l`, types `t`, `t'`, blocks
`src`, `dst`, widths `w`, `w'`, position map `pos`, count `n`, operation `op`, start `init` and
blocks `bs₀`, `bs`: cell 0 of `w'` bytes of block `dst` of `bs` decodes at `t'` to the fold
`foldCells l t src w pos op init bs₀ n` (false where that fold is none). -/
def foldAt (l : Layout) (t t' : Ty) (src dst w w' : Nat) (pos : Nat → Nat) (n : Nat)
    (op : Val → Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  match foldCells l t src w pos op init bs₀ n with
  | some r => decide ((cell bs dst w' 0).bind (l.decode t') = some r)
  | none => false

/-- **The fixed-order reduction spec**, `foldAt` in index order (cells `0, 1, ..., n - 1`), for
every layout, types, blocks, widths, count, operation, start and blocks. -/
def fold (l : Layout) (t t' : Ty) (src dst w w' n : Nat) (op : Val → Val → Option Val)
    (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  foldAt l t t' src dst w w' id n op init bs₀ bs

/-- **The reversed-order reduction spec**, `foldAt` in reverse index order (cells `n - 1, ...,
1, 0`), for every layout, types, blocks, widths, count, operation, start and blocks. -/
def foldRev (l : Layout) (t t' : Ty) (src dst w w' n : Nat) (op : Val → Val → Option Val)
    (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  foldAt l t t' src dst w w' (fun k => n - 1 - k) n op init bs₀ bs

variable {α β : Type} [Storage α] {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {bs₀ bs : Nat → Option Block}

/-- **The value fold is FloatLib's (or any) fold of the held entries**, for every layout, type,
maps `enc`, `enc'`, block `src`, width `w`, shape `s`, tensor `x`, operation `g` whose value
operation `op` takes `enc' b`, `enc a` to `enc' (g b a)`, start `b`, bound `K` and position map
`pos` taking every `i < K` below `Shape.size s`, and count `k ≤ K`: when the source holds all of
`x` in `bs₀`, the fold of its cells `pos 0, ..., pos (k - 1)` is `enc'` of `Fin.foldl k` of `g`
from `b` over `x`'s row-major entries at those positions. -/
theorem foldCells_holds {src w K : Nat} {s : Shape} {x : Tensor α s} {g : β → α → β}
    {op : Val → Val → Option Val} {pos : Nat → Nat}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hx : Holds l t enc src w (Shape.size s) x bs₀) (b : β)
    (hp : ∀ i : Fin K, pos i < Shape.size s) :
    ∀ (k : Nat) (hk : k ≤ K), foldCells l t src w pos op (enc' b) bs₀ k =
      some (enc' (Fin.foldl k (fun c (i : Fin k) =>
        g c (x.getFlat ⟨pos i, hp (Fin.castLE hk i)⟩)) b))
  | 0, _ => by rw [foldCells, Fin.foldl_zero]
  | k + 1, hk => by
    have hk' : pos k < Shape.size s := hp ⟨k, hk⟩
    have hc := hx (Shape.Coord.unlinearize ⟨pos k, hk'⟩)
      (by rw [Shape.Coord.equivFin_apply, Shape.Coord.linearize_unlinearize]; exact hk')
    rw [Shape.Coord.equivFin_apply, Shape.Coord.linearize_unlinearize] at hc
    rw [foldCells, foldCells_holds hop hx b hp k (Nat.le_of_succ_le hk), Option.bind_some, hc,
      Option.bind_some, hop, Fin.foldl_succ_last,
      Tensor.getFlat_eq_get x ⟨pos (Fin.last k), hk'⟩]
    rfl

/-- **The fixed-order reduction spec gives TorchLean's `Tensor.foldl`**, for every layout, types
`t`, `t'`, maps `enc`, `enc'`, blocks `src`, `dst`, widths `w`, `w'`, shape `s`, tensor `x`,
operation `g` whose value operation `op` takes `enc' b`, `enc a` to `enc' (g b a)` and start
`b`: `Spec.fold ... (Shape.size s) op (enc' b) bs₀ bs` and a source holding `x` in `bs₀` give a
destination whose cell 0 reads `enc' (Tensor.foldl g b x)` in `bs`. -/
theorem holds_fold {src dst w w' : Nat} {s : Shape} {x : Tensor α s} {g : β → α → β}
    {op : Val → Val → Option Val} {b : β} (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hg : fold l t t' src dst w w' (Shape.size s) op (enc' b) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size s) x bs₀) :
    (cell bs dst w' 0).bind (l.decode t') = some (enc' (Tensor.foldl g b x)) := by
  rw [fold, foldAt, foldCells_holds hop hx b (K := Shape.size s) (fun i => i.isLt) _
    (Nat.le_refl _)] at hg
  rw [Tensor.foldl_eq_fin_foldl]
  exact of_decide_eq_true hg

/-- Entry `i` of a one-axis tensor reversed (TorchLean's `Tensor.flip` along axis 0), for every
element type, length `n`, tensor `x` and position `i`: `x`'s entry `n - 1 - i`. -/
theorem getFlat_flip {n : Nat} (x : Tensor α [n]) (i : Fin (Shape.size [n])) :
    (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]).getFlat i =
      x.getFlat ⟨Shape.size [n] - 1 - i, by omega⟩ := by
  have hv : ∀ j : Fin (Shape.size [n]),
      (Shape.Coord.get (Shape.Coord.unlinearize j) ⟨0, Nat.zero_lt_one⟩).val = j.val := fun j => by
    show (j : Nat) / 1 = j
    exact Nat.div_one _
  rw [Tensor.getFlat_eq_get, Tensor.getFlat_eq_get]
  show Tensor.flip x _ _ = x _
  rw [Tensor.flip_apply]
  congr 1
  apply Shape.Coord.ext
  intro ⟨d, hd⟩
  have : d = 0 := by simp [Shape.rank] at hd; omega
  subst this
  rw [Shape.Coord.get_ofFun]
  simp only [List.mem_singleton, ite_true]
  apply Fin.ext
  rw [Fin.val_rev, hv, hv]
  have he : Shape.extent [n] ⟨0, Nat.zero_lt_one⟩ = n := rfl
  have hs : Shape.size [n] = n := by simp [Shape.size]
  simp only [he, hs]
  omega

/-- **The reversed-order reduction spec gives TorchLean's `Tensor.foldl` of the reversed
tensor**, for every layout, types `t`, `t'`, maps `enc`, `enc'`, blocks `src`, `dst`, widths
`w`, `w'`, length `n`, tensor `x : Tensor α [n]`, operation `g` whose value operation `op` takes
`enc' b`, `enc a` to `enc' (g b a)` and start `b`: `Spec.foldRev ... (Shape.size [n]) op (enc' b)
bs₀ bs` and a source holding `x` in `bs₀` give a destination whose cell 0 reads
`enc' (Tensor.foldl g b (Tensor.flip x [0]))` in `bs`. -/
theorem holds_foldRev {src dst w w' n : Nat} {x : Tensor α [n]} {g : β → α → β}
    {op : Val → Val → Option Val} {b : β} (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hg : foldRev l t t' src dst w w' (Shape.size [n]) op (enc' b) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    (cell bs dst w' 0).bind (l.decode t') =
      some (enc' (Tensor.foldl g b (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]))) := by
  rw [foldRev, foldAt, foldCells_holds hop hx b (K := Shape.size [n]) (fun i => by omega) _
    (Nat.le_refl _)] at hg
  rw [Tensor.foldl_eq_fin_foldl]
  simp only [getFlat_flip]
  exact of_decide_eq_true hg

end Spec

variable {α β : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch}
  {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the reduction spec is sound for TorchLean's `Tensor.foldl`**, for every
program, kernel, launch, arguments, memory, admission, layout `l`, types `t`, `t'`, maps `enc`,
`enc'`, operation `g` with value operation `op` taking `enc' b`, `enc a` to `enc' (g b a)`,
blocks, widths, start `b`, shape `s` and blocks `bs₀`: `Kernel.Sound` at
`Spec.fold l t t' src dst w w' (Shape.size s) op (enc' b) bs₀` gives it at "whenever the source
holds `x` in `bs₀`, the destination's cell 0 reads `enc' (Tensor.foldl g b x)`"
(`Spec.holds_fold`). -/
theorem Kernel.Sound.foldl {src dst w w' : Nat} {s : Shape} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty) (enc : α → Val) (enc' : β → Val) {g : β → α → β}
    {op : Val → Val → Option Val} (b : β)
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.fold l t t' src dst w w' (Shape.size s) op (enc' b) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w (Shape.size s) x bs₀ →
        (Spec.cell bs dst w' 0).bind (l.decode t') = some (enc' (Tensor.foldl g b x))) :=
  h.imp fun _ hb _ hx => Spec.holds_fold hop hb hx

/-- **A kernel sound for the reduction spec at `+` from zero is sound for TorchLean's
`Tensor.sum`**, for every program, kernel, launch, arguments, memory, admission, layout, types,
maps `enc`, `enc'` (one element type with `Add` and `Zero`), value operation `op` taking `enc' b`,
`enc a` to `enc' (b + a)`, blocks, widths, shape `s` and blocks `bs₀`: the destination's cell 0
reads `enc' (Tensor.sum x)`, TorchLean's sum in row-major order (`Tensor.sum_eq_foldl`). -/
theorem Kernel.Sound.sum {src dst w w' : Nat} {s : Shape} {bs₀ : Nat → Option Block}
    [Add α] [Zero α] (l : Layout) (t t' : Ty) (enc enc' : α → Val) {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.fold l t t' src dst w w' (Shape.size s) op (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w (Shape.size s) x bs₀ →
        (Spec.cell bs dst w' 0).bind (l.decode t') = some (enc' (Tensor.sum x))) :=
  (h.foldl l t t' enc enc' 0 hop).imp fun _ hb x hx => by rw [Tensor.sum_eq_foldl]; exact hb x hx

/-- **A kernel sound for the reversed-order reduction spec is sound for TorchLean's
`Tensor.foldl` of the reversed source**, for every program, kernel, launch, arguments, memory,
admission, layout `l`, types `t`, `t'`, maps `enc`, `enc'`, operation `g` with value operation
`op` taking `enc' b`, `enc a` to `enc' (g b a)`, blocks, widths, start `b`, length `n` and blocks
`bs₀`: `Kernel.Sound` at `Spec.foldRev l t t' src dst w w' (Shape.size [n]) op (enc' b) bs₀`
gives it at "whenever the source holds `x : Tensor α [n]` in `bs₀`, the destination's cell 0
reads `enc' (Tensor.foldl g b (Tensor.flip x [0]))`" (`Spec.holds_foldRev`). -/
theorem Kernel.Sound.foldlRev {src dst w w' n : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty) (enc : α → Val) (enc' : β → Val) {g : β → α → β}
    {op : Val → Val → Option Val} (b : β)
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.foldRev l t t' src dst w w' (Shape.size [n]) op (enc' b) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        (Spec.cell bs dst w' 0).bind (l.decode t') =
          some (enc' (Tensor.foldl g b (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])))) :=
  h.imp fun _ hb _ hx => Spec.holds_foldRev hop hb hx

/-- **A kernel sound for the reversed-order reduction spec at `+` from zero is sound for
TorchLean's `Tensor.sum` of the reversed source**, for every program, kernel, launch, arguments,
memory, admission, layout, types, maps `enc`, `enc'` (one element type with `Add` and `Zero`),
value operation `op` taking `enc' b`, `enc a` to `enc' (b + a)`, blocks, widths, length `n` and
blocks `bs₀`: the destination's cell 0 reads `enc' (Tensor.sum (Tensor.flip x [0]))`, the left
fold from the last entry to the first (`Tensor.sum_eq_foldl`). -/
theorem Kernel.Sound.sumRev {src dst w w' n : Nat} {bs₀ : Nat → Option Block}
    [Add α] [Zero α] (l : Layout) (t t' : Ty) (enc enc' : α → Val) {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.foldRev l t t' src dst w w' (Shape.size [n]) op (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        (Spec.cell bs dst w' 0).bind (l.decode t') =
          some (enc' (Tensor.sum (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])))) :=
  (h.foldlRev l t t' enc enc' 0 hop).imp fun _ hb x hx => by
    rw [Tensor.sum_eq_foldl]; exact hb x hx

end MojoProof.Sem
