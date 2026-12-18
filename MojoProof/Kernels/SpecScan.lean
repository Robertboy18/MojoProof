import MojoProof.Kernels.SpecPartials

/-!
# The serial scan spec against TorchLean's cumulative sum

A serial scan (cumsum_serial) walks a source in a fixed order, folding an operation into an
accumulator, and after each step stores the accumulator, or a narrowing of it, in the destination:
the store after the step for an inclusive scan, before it for an exclusive one. This module states
that as a decidable spec of the blocks a run starts with (the source, `bs₀`) and ends with (the
destination, `bs`), and proves it gives TorchLean's `Tensor.cumsum`, for every element types,
codecs, operation, start, narrowing and length:

* `MojoProof.Sem.Spec.scanAt l t t' src dst w w' pos n off op fin init bs₀ bs`: for every
  `k < n`, cell `pos k` of `w'` bytes of block `dst` of `bs` decodes at `t'` to `fin` of the value
  fold `Spec.foldCells` (MojoProof/Kernels/SpecFold.lean) of `op` from `init` over the source cells
  `pos 0, ..., pos (k + off - 1)`: `off = 1` inclusive, `off = 0` exclusive; `pos = id` in index
  order, `pos k = n - 1 - k` reversed; `fin` the store's narrowing (`some` for none);
* `Spec.holds_scanAt`: when `op` takes `enc' b` and `enc a` to `enc' (g b a)`, `fin` takes
  `enc' b` to `enc'' (h b)`, `off ≤ 1` and source cell `pos r` reads `enc (X r)` for every `r < n`,
  destination cell `pos k` reads `enc''` of `h` of `Fin.foldl (k + off)` of `g` from `b` over `X`
  (every position map, both offsets: all four scans);
* `Spec.cumsum_one`: an entry of TorchLean's `Tensor.cumsum` of a one-axis tensor is the
  `Fin.foldl` of `+` from `0` over its prefix;
* `Spec.holds_cumsumMap`: the inclusive scan in index order at `g b a = b + u a` from `0` with a
  narrowing `h` gives a destination holding `Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` for
  a source holding `x : Tensor α [n]` (PyTorch's `cumsum` in a wider accumulator type, then cast
  back); `Spec.holds_cumsum` its instance at `u = h = id`, `Tensor.cumsum x 0`;
* `Spec.holds_cumsumMapRev`: the reversed inclusive scan gives
  `Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0)) [0]`
  (PyTorch's `x.flip(0).cumsum(0).flip(0)`);
* `Spec.holds_cumsumMapExcl`: the exclusive scan in index order stores `h 0` in cell 0 and, in
  cell `i + 1`, entry `i` of the inclusive form; `Spec.holds_cumsumMapExclRev`: the exclusive
  reversed scan stores `h 0` in cell `n - 1` and, in cell `i`, entry `i + 1` of the reversed
  inclusive form;
* `Spec.holds_get1`, `Spec.flip_one`: a one-axis tensor's entry read from a source holding it, and
  TorchLean's `Tensor.flip` of a one-axis tensor at `i` (entry `i.rev`).

The transfers: `Kernel.Sound.cumsumMap`, `Kernel.Sound.cumsumMapRev`,
`Kernel.Sound.cumsumMapExcl`, `Kernel.Sound.cumsumMapExclRev` and `Kernel.Sound.cumsum`, one-line
corollaries of `Kernel.Sound.imp`, for every program, kernel, launch, arguments, memory, admission
and `bs₀`. At FloatLib's words, with
`op = Spec.liftAcc (Val.float? .float) (Val.float? .half) (Val.ofFloat .float)
(fun s a => s + Model.cast _ _ a)` and
`fin = Spec.lift (Val.float? .float) (Val.ofFloat .half) (Model.cast _ _)`
(MojoProof/Kernels/SpecElem.lean; `Spec.liftAcc_enc`, `Spec.lift_enc` the side conditions),
each prefix is FloatLib's rounded addition in index order, rounded to the stored
format. TorchLean has `Tensor.cumsum` and `Tensor.map`; no op is defined again here.

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. The theorems here are for every program. The test (MojoProofTest/SpecScan.lean) is the
spec at one memory and its order and offset mutants. Nothing here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **The serial scan spec**, for every layout `l`, types `t`, `t'`, blocks `src`, `dst`, widths
`w`, `w'`, position map `pos`, count `n`, offset `off`, operation `op`, narrowing `fin`, start
`init` and blocks `bs₀`, `bs`: for every `k < n`, cell `pos k` of `w'` bytes of block `dst` of
`bs` decodes at `t'` to `fin` of `foldCells l t src w pos op init bs₀ (k + off)`, the fold over
the source cells `pos 0, ..., pos (k + off - 1)` (false where it is none). -/
def scanAt (l : Layout) (t t' : Ty) (src dst w w' : Nat) (pos : Nat → Nat) (n off : Nat)
    (op : Val → Val → Option Val) (fin : Val → Option Val) (init : Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun k =>
    match (foldCells l t src w pos op init bs₀ (k + off)).bind fin with
    | some r => decide ((cell bs dst w' (pos k)).bind (l.decode t') = some r)
    | none => false

variable {α β γ : Type} [Storage α] [Storage β] [Storage γ] {l : Layout} {t t' : Ty}
  {enc : α → Val} {enc' : β → Val} {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

omit [Storage α] [Storage β] [Storage γ] in
/-- **The scan spec gives the fold of each prefix**, for every layout, types `t`, `t'`, maps
`enc`, `enc'`, `enc''`, blocks `src`, `dst`, widths `w`, `w'`, position map `pos`, count `n`,
offset `off ≤ 1`, operation `g` whose value operation `op` takes `enc' b`, `enc a` to
`enc' (g b a)`, narrowing `h` whose value narrowing `fin` takes `enc' b` to `enc'' (h b)`, start
`b`, entries `X : Fin n → α` with source cell `pos r` reading `enc (X r)` in `bs₀` for every
`r < n`, and `k < n`: `Spec.scanAt ... pos n off op fin (enc' b) bs₀ bs` gives a destination
whose cell `pos k` reads `enc''` of `h` of `Fin.foldl (k + off)` of `g` from `b` over `X`. -/
theorem holds_scanAt {src dst w w' n off : Nat} {pos : Nat → Nat} {X : Fin n → α}
    {g : β → α → β} {h : β → γ} {op : Val → Val → Option Val} {fin : Val → Option Val} {b : β}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (g b a)))
    (hfin : ∀ b, fin (enc' b) = some (enc'' (h b)))
    (hg : scanAt l t t' src dst w w' pos n off op fin (enc' b) bs₀ bs = true)
    (hX : ∀ r (hr : r < n), (cell bs₀ src w (pos r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (hoff : off ≤ 1) (k : Fin n) :
    (cell bs dst w' (pos k)).bind (l.decode t') =
      some (enc'' (h (Fin.foldl (k + off) (fun c (r : Fin (k + off)) =>
        g c (X (Fin.castLE (by omega) r))) b))) := by
  have hj := List.all_eq_true.1 hg k (List.mem_range.2 k.isLt)
  rw [foldCells_eq hop hX b (k + off) (by omega), Option.bind_some, hfin] at hj
  exact of_decide_eq_true hj

/-- The source's reading for `holds_scanAt` from `Holds` of a one-axis tensor, for every layout,
type, map, block, width, length `n`, tensor `x : Tensor α [n]` and index `i`: cell `i` reads
`enc (x (i, ()))`. -/
theorem holds_get1 {a w n : Nat} {x : Tensor α [n]}
    (hx : Holds l t enc a w (Shape.size [n]) x bs₀) (i : Fin n) :
    (cell bs₀ a w i).bind (l.decode t) = some (enc (x (i, PUnit.unit))) := by
  have h := hx (i, PUnit.unit) (Fin.isLt _)
  rwa [equivFin_one] at h

/-- An entry of TorchLean's reversal of a one-axis tensor along its axis, for every element type,
length `n`, tensor `x : Tensor α [n]` and index `i`: entry `i.rev` (`n - 1 - i`) of `x`. -/
theorem flip_one {n : Nat} (x : Tensor α [n]) (i : Fin n) :
    (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (i, PUnit.unit) = x (i.rev, PUnit.unit) := by
  rw [Tensor.flip_apply]
  congr 1

/-- An entry of TorchLean's cumulative sum of a one-axis tensor, for every element type with `+`
and `0`, length `n`, tensor `x : Tensor β [n]` and index `i`: the `Fin.foldl (i + 1)` of `+` from
`0` over `x`'s entries `0, ..., i`. -/
theorem cumsum_one [Add β] [Zero β] {n : Nat} (x : Tensor β [n]) (i : Fin n) :
    (Tensor.cumsum x ⟨0, Nat.zero_lt_one⟩) (i, PUnit.unit) =
      Fin.foldl (i + 1) (fun c (r : Fin (i + 1)) => c + x (Fin.castLE i.isLt r, PUnit.unit)) 0 := by
  rw [Tensor.cumsum_apply, Tensor.foldl_ofFn, ← Fin.foldl_eq_foldl_finRange]
  rfl

/-- **The inclusive scan in index order gives TorchLean's cumulative sum in an accumulator type,
narrowed**, for every layout, types `t`, `t'`, maps `enc`, `encA`, `enc''`, source element type
`α`, accumulator type `β` with `+` and `0`, widening `u : α → β`, narrowing `h : β → γ`, value
operation `op` taking `encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b`
to `enc'' (h b)`, blocks, widths, length `n` and tensor `x : Tensor α [n]`:
`Spec.scanAt ... id n 1 op fin (encA 0) bs₀ bs` and a source holding `x` in `bs₀` give a
destination holding `Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` in `bs`. -/
theorem holds_cumsumMap [Add β] [Zero β] {encA : β → Val} {src dst w w' n : Nat}
    {x : Tensor α [n]} {u : α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hg : scanAt l t t' src dst w w' id n 1 op fin (encA 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    Holds l t' enc'' dst w' n
      (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)) bs := by
  rintro ⟨i, ⟨⟩⟩ _
  rw [equivFin_one, Tensor.map_apply, cumsum_one]
  simpa only [Tensor.map_apply, id_eq] using
    holds_scanAt (pos := id) (X := fun r => x (r, PUnit.unit)) (g := fun b a => b + u a)
      hop hfin hg (fun r hr => holds_get1 hx ⟨r, hr⟩) (Nat.le_refl 1) i

/-- **The reversed inclusive scan gives TorchLean's cumulative sum of the reversal, reversed**,
for every layout, types `t`, `t'`, maps `enc`, `encA`, `enc''`, source element type `α`,
accumulator type `β` with `+` and `0`, widening `u`, narrowing `h`, value operation `op` taking
`encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`,
blocks, widths, length `n` and tensor `x : Tensor α [n]`: `Spec.scanAt` at the position map
`k ↦ n - 1 - k`, offset 1, from `encA 0`, and a source holding `x` in `bs₀` give a destination
holding `Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0)) [0]` in
`bs` (PyTorch's `x.flip(0).cumsum(0).flip(0)`, each entry the fold of its suffix from the last
entry down). -/
theorem holds_cumsumMapRev [Add β] [Zero β] {encA : β → Val} {src dst w w' n : Nat}
    {x : Tensor α [n]} {u : α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hg : scanAt l t t' src dst w w' (fun k => n - 1 - k) n 1 op fin (encA 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    Holds l t' enc'' dst w' n
      (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u
        (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩))
        [⟨0, Nat.zero_lt_one⟩]) bs := by
  rintro ⟨i, ⟨⟩⟩ _
  have hX : ∀ r (hr : r < n), (cell bs₀ src w (n - 1 - r)).bind (l.decode t) =
      some (enc ((Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (⟨r, hr⟩, PUnit.unit))) := fun r hr => by
    have := holds_get1 hx (⟨r, hr⟩ : Fin n).rev
    rwa [flip_one, show n - 1 - r = ((⟨r, hr⟩ : Fin n).rev : Nat) by
      show n - 1 - r = n - (r + 1); omega]
  have hk := holds_scanAt (pos := fun k => n - 1 - k)
    (X := fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit))
    (g := fun b a => b + u a) hop hfin hg hX (Nat.le_refl 1) i.rev
  have hp : n - 1 - (i.rev : Nat) = i := by rw [Fin.val_rev]; omega
  beta_reduce at hk
  rw [hp] at hk
  rw [equivFin_one, flip_one, Tensor.map_apply, cumsum_one]
  simp only [Tensor.map_apply]
  exact hk

/-- **The exclusive scan in index order gives TorchLean's cumulative sum, one cell on**, for every
layout, types `t`, `t'`, maps `enc`, `encA`, `enc''`, source element type `α`, accumulator type
`β` with `+` and `0`, widening `u`, narrowing `h`, value operation `op` taking `encA b`, `enc a`
to `encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks, widths,
length `n` and tensor `x : Tensor α [n]`: `Spec.scanAt` in index order at offset 0 from `encA 0`
and a source holding `x` in `bs₀` give a destination whose cell 0 reads `enc'' (h 0)` (when
`0 < n`) and whose cell `i + 1` reads `enc''` of entry `i` of
`Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` for every `i` with `i + 1 < n` (the exclusive
scan: each cell the fold of the entries before it). -/
theorem holds_cumsumMapExcl [Add β] [Zero β] {encA : β → Val} {src dst w w' n : Nat}
    {x : Tensor α [n]} {u : α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hg : scanAt l t t' src dst w w' id n 0 op fin (encA 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    (0 < n → (cell bs dst w' 0).bind (l.decode t') = some (enc'' (h 0))) ∧
      ∀ i : Fin n, (i : Nat) + 1 < n → (cell bs dst w' (i + 1)).bind (l.decode t') =
        some (enc'' (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)
          (i, PUnit.unit))) := by
  have hk := fun k => holds_scanAt (pos := id) (X := fun r => x (r, PUnit.unit))
    (g := fun b a => b + u a) hop hfin hg (fun r hr => holds_get1 hx ⟨r, hr⟩) (Nat.zero_le 1) k
  refine ⟨fun hn => hk ⟨0, hn⟩, fun i hi => ?_⟩
  rw [Tensor.map_apply, cumsum_one]
  simp only [Tensor.map_apply]
  exact hk ⟨i + 1, hi⟩

/-- **The exclusive reversed scan gives TorchLean's reversed cumulative sum, one cell on**, for
every layout, types `t`, `t'`, maps `enc`, `encA`, `enc''`, source element type `α`,
accumulator type `β` with `+` and `0`, widening `u`, narrowing `h`, value operation `op` taking
`encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`,
blocks, widths, length `n` and tensor `x : Tensor α [n]`: `Spec.scanAt` at the position map
`k ↦ n - 1 - k`, offset 0, from `encA 0`, and a source holding `x` in `bs₀` give a destination
whose cell `n - 1` reads `enc'' (h 0)` (when `0 < n`) and whose cell `i` reads `enc''` of entry
`i + 1` of `Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0)) [0]`
for every `i` with `i + 1 < n` (each cell the fold of the entries after it, from the last
down). -/
theorem holds_cumsumMapExclRev [Add β] [Zero β] {encA : β → Val} {src dst w w' n : Nat}
    {x : Tensor α [n]} {u : α → β} {h : β → γ} {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hg : scanAt l t t' src dst w w' (fun k => n - 1 - k) n 0 op fin (encA 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    (0 < n → (cell bs dst w' (n - 1)).bind (l.decode t') = some (enc'' (h 0))) ∧
      ∀ i (hi : i + 1 < n), (cell bs dst w' i).bind (l.decode t') =
        some (enc'' (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u
          (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩)) [⟨0, Nat.zero_lt_one⟩]
            (⟨i + 1, hi⟩, PUnit.unit))) := by
  have hX : ∀ r (hr : r < n), (cell bs₀ src w (n - 1 - r)).bind (l.decode t) =
      some (enc ((Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (⟨r, hr⟩, PUnit.unit))) := fun r hr => by
    have := holds_get1 hx (⟨r, hr⟩ : Fin n).rev
    rwa [flip_one, show n - 1 - r = ((⟨r, hr⟩ : Fin n).rev : Nat) by
      show n - 1 - r = n - (r + 1); omega]
  have hk := fun k => holds_scanAt (pos := fun k => n - 1 - k)
    (X := fun r => (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]) (r, PUnit.unit))
    (g := fun b a => b + u a) hop hfin hg hX (Nat.zero_le 1) k
  refine ⟨fun hn => hk ⟨0, hn⟩, fun i hi => ?_⟩
  have hlt : ((⟨i + 1, hi⟩ : Fin n).rev : Nat) + 1 < n := by
    show n - (i + 1 + 1) + 1 < n; omega
  have hk' := hk ⟨_, hlt⟩
  have hp : n - 1 - ((⟨_, hlt⟩ : Fin n) : Nat) = i := by
    show n - 1 - (n - (i + 1 + 1) + 1) = i; omega
  beta_reduce at hk'
  rw [hp] at hk'
  rw [flip_one, Tensor.map_apply, cumsum_one]
  simp only [Tensor.map_apply]
  exact hk'

/-- **The inclusive scan in index order at `+` from zero gives TorchLean's `Tensor.cumsum`**, for
every layout, types `t`, `t'`, maps `enc`, `enc'` of one element type with `+` and `0`, value
operation `op` taking `enc' b`, `enc a` to `enc' (b + a)`, blocks, widths, length `n` and tensor
`x : Tensor α [n]`: the destination holds `Tensor.cumsum x 0` (`holds_cumsumMap` at
`u = h = id`). -/
theorem holds_cumsum [Add α] [Zero α] {enc' : α → Val} {src dst w w' n : Nat}
    {x : Tensor α [n]} {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (hg : scanAt l t t' src dst w w' id n 1 op some (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc src w (Shape.size [n]) x bs₀) :
    Holds l t' enc' dst w' n (Tensor.cumsum x ⟨0, Nat.zero_lt_one⟩) bs := by
  simpa only [Tensor.map_id] using
    holds_cumsumMap (u := id) (h := id) hop (fun _ => rfl) hg hx

end Spec

variable {α β γ : Type} [Storage α] [Storage β] [Storage γ] {prog : Program} {fn : Func}
  {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the inclusive scan spec is sound for TorchLean's cumulative sum in an
accumulator type, narrowed**, for every program, kernel, launch, arguments, memory, admission,
layout `l`, types `t`, `t'`, maps `enc`, `encA`, `enc''`, widening `u`, narrowing `h`, value
operation `op` taking `encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking
`encA b` to `enc'' (h b)`, blocks, widths, length `n` and blocks `bs₀`: `Kernel.Sound` at
`Spec.scanAt l t t' src dst w w' id n 1 op fin (encA 0) bs₀` gives it at "whenever the source
holds `x : Tensor α [n]` in `bs₀`, the destination holds
`Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)`" (`Spec.holds_cumsumMap`). -/
theorem Kernel.Sound.cumsumMap [Add β] [Zero β] {src dst w w' n : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty) (enc : α → Val) (encA : β → Val) (enc'' : γ → Val) (u : α → β)
    (h : β → γ) {op : Val → Val → Option Val} {fin : Val → Option Val}
    (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.scanAt l t t' src dst w w' id n 1 op fin (encA 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        Spec.Holds l t' enc'' dst w' n
          (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)) bs) :=
  hs.imp fun _ hb _ hx => Spec.holds_cumsumMap hop hfin hb hx

/-- **A kernel sound for the reversed inclusive scan spec is sound for TorchLean's cumulative sum
of the reversal, reversed**, for every program, kernel, launch, arguments, memory, admission,
layout, types, maps `enc`, `encA`, `enc''`, widening `u`, narrowing `h`, value operation `op`
taking `encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b` to
`enc'' (h b)`, blocks, widths, length `n` and blocks `bs₀`: whenever the source holds
`x : Tensor α [n]` in `bs₀`, the destination holds
`Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0)) [0]`
(`Spec.holds_cumsumMapRev`). -/
theorem Kernel.Sound.cumsumMapRev [Add β] [Zero β] {src dst w w' n : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc : α → Val) (encA : β → Val)
    (enc'' : γ → Val) (u : α → β) (h : β → γ) {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.scanAt l t t' src dst w w' (fun k => n - 1 - k) n 1 op fin (encA 0) bs₀ bs
        = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        Spec.Holds l t' enc'' dst w' n
          (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x
            [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩)) [⟨0, Nat.zero_lt_one⟩]) bs) :=
  hs.imp fun _ hb _ hx => Spec.holds_cumsumMapRev hop hfin hb hx

/-- **A kernel sound for the exclusive scan spec is sound for TorchLean's cumulative sum, one
cell on**, for every program, kernel, launch, arguments, memory, admission, layout, types, maps
`enc`, `encA`, `enc''`, widening `u`, narrowing `h`, value operation `op` taking `encA b`,
`enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b` to `enc'' (h b)`, blocks,
widths, length `n` and blocks `bs₀`: whenever the source holds `x : Tensor α [n]` in `bs₀`, the
destination's cell 0 reads `enc'' (h 0)` and its cell `i + 1` entry `i` of
`Tensor.map h (Tensor.cumsum (Tensor.map u x) 0)` (`Spec.holds_cumsumMapExcl`). -/
theorem Kernel.Sound.cumsumMapExcl [Add β] [Zero β] {src dst w w' n : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc : α → Val) (encA : β → Val)
    (enc'' : γ → Val) (u : α → β) (h : β → γ) {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.scanAt l t t' src dst w w' id n 0 op fin (encA 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        (0 < n → (Spec.cell bs dst w' 0).bind (l.decode t') = some (enc'' (h 0))) ∧
          ∀ i : Fin n, (i : Nat) + 1 < n → (Spec.cell bs dst w' (i + 1)).bind (l.decode t') =
            some (enc'' (Tensor.map h (Tensor.cumsum (Tensor.map u x) ⟨0, Nat.zero_lt_one⟩)
              (i, PUnit.unit)))) :=
  hs.imp fun _ hb _ hx => Spec.holds_cumsumMapExcl hop hfin hb hx

/-- **A kernel sound for the exclusive reversed scan spec is sound for TorchLean's reversed
cumulative sum, one cell on**, for every program, kernel, launch, arguments, memory, admission,
layout, types, maps `enc`, `encA`, `enc''`, widening `u`, narrowing `h`, value operation `op`
taking `encA b`, `enc a` to `encA (b + u a)`, value narrowing `fin` taking `encA b` to
`enc'' (h b)`, blocks, widths, length `n` and blocks `bs₀`: whenever the source holds
`x : Tensor α [n]` in `bs₀`, the destination's cell `n - 1` reads `enc'' (h 0)` and its cell `i`
entry `i + 1` of `Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u (Tensor.flip x [0])) 0))
[0]` (`Spec.holds_cumsumMapExclRev`). -/
theorem Kernel.Sound.cumsumMapExclRev [Add β] [Zero β] {src dst w w' n : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc : α → Val) (encA : β → Val)
    (enc'' : γ → Val) (u : α → β) (h : β → γ) {op : Val → Val → Option Val}
    {fin : Val → Option Val} (hop : ∀ b a, op (encA b) (enc a) = some (encA (b + u a)))
    (hfin : ∀ b, fin (encA b) = some (enc'' (h b)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.scanAt l t t' src dst w w' (fun k => n - 1 - k) n 0 op fin (encA 0) bs₀ bs
        = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        (0 < n → (Spec.cell bs dst w' (n - 1)).bind (l.decode t') = some (enc'' (h 0))) ∧
          ∀ i (hi : i + 1 < n), (Spec.cell bs dst w' i).bind (l.decode t') =
            some (enc'' (Tensor.flip (Tensor.map h (Tensor.cumsum (Tensor.map u
              (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩))
                [⟨0, Nat.zero_lt_one⟩] (⟨i + 1, hi⟩, PUnit.unit)))) :=
  hs.imp fun _ hb _ hx => Spec.holds_cumsumMapExclRev hop hfin hb hx

/-- **A kernel sound for the inclusive scan spec at `+` from zero is sound for TorchLean's
`Tensor.cumsum`**, for every program, kernel, launch, arguments, memory, admission, layout, types,
maps `enc`, `enc'` (one element type with `Add` and `Zero`), value operation `op` taking `enc' b`,
`enc a` to `enc' (b + a)`, blocks, widths, length `n` and blocks `bs₀`: whenever the source holds
`x : Tensor α [n]` in `bs₀`, the destination holds `Tensor.cumsum x 0` (`Kernel.Sound.cumsumMap`
at `u = h = id`). -/
theorem Kernel.Sound.cumsum [Add α] [Zero α] {src dst w w' n : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty) (enc enc' : α → Val) {op : Val → Val → Option Val}
    (hop : ∀ b a, op (enc' b) (enc a) = some (enc' (b + a)))
    (hs : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.scanAt l t t' src dst w w' id n 1 op some (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [n],
      Spec.Holds l t enc src w (Shape.size [n]) x bs₀ →
        Spec.Holds l t' enc' dst w' n (Tensor.cumsum x ⟨0, Nat.zero_lt_one⟩) bs) :=
  (hs.cumsumMap l t t' enc enc' enc' id id hop fun _ => rfl).imp fun _ hb x hx => by
    simpa only [Tensor.map_id] using hb x hx

end MojoProof.Sem
