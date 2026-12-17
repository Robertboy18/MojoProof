import MojoProof.Kernels.SpecFam
import MojoProof.Import.TorchLean
import TorchLean.Tensor.Movement.SpecialForms

/-!
# The family specs against TorchLean's ops

MojoProof/Kernels/SpecFam.lean states the sweep's family specs (`Spec.pull`, `Spec.krsc`,
`Spec.select`, `Spec.fill`) as index functions on the bytes of blocks: the destination's in the
blocks `bs` a run ends with, the sources' in blocks `bs₀` (at a use, the launch's memory's: the
sources as the run found them, the reading of MojoProof/Kernels/SpecElem.lean and SpecFold.lean);
`Spec.gather` and `Spec.indexSelect` are `Spec.pull` and `Spec.select` at `bs₀ = bs`. This module
reads those bytes as TorchLean tensors and proves each spec gives its TorchLean op, for every
shape, element type, codec and blocks, so a `Kernel.Sound` theorem at a family spec gives
`Kernel.Sound` at the TorchLean op.

* `MojoProof.Sem.Spec.Holds l t enc b w n x bs`, the bytes to tensor values: for every coordinate
  `i` of tensor `x` whose row-major position (TorchLean's `Shape.Coord.equivFin`) is below `n`,
  cell `equivFin i` of `w` bytes of block `b` (`Spec.cell`) decodes at type `t` (`Layout.decode`)
  to `enc (x i)`. At `n = Shape.size s` it is the whole tensor. The FloatLib values of every float
  type (`Val.ofFloat`, `Layout.Codec.float`) and the integers of every width (`Val.bits`,
  `Layout.Codec.int`) are the codecs the sweep's rows read. `Spec.block_holds` is the link to
  `Block.Holds` (MojoProof/Sem/Buffer.lean) at the row-major offsets `rowMajor`: at a type whose
  stored and allocation sizes are `w`, `Spec.Holds` of the whole tensor gives `Block.Holds`.
* `Spec.holds_pull`: for every coordinate map `π` from the output's shape to the input's whose
  row-major positions the index `idx` follows, `Spec.pull` at `idx` takes a source holding `x` in
  `bs₀` to a destination holding TorchLean's `Tensor.pull π x` in `bs`. Its instances:
  - `Spec.holds_pull_id`: at the identity index, the destination holds the source's tensor (the
    copy; TorchLean has no tensor op for the identity, the tensor itself is its value);
  - `Spec.holds_permute`: at `Spec.krsc C RS`, the destination holds TorchLean's `Tensor.permute`
    of an `[F, C, RS]` source swapping axes 1 and 2 (`MojoProof.Import.permute_swap12_apply`), the
    FCRS to KRSC filter transpose and the conv3d QRSCF to NK transpose;
* `Spec.holds_select`: `Spec.select` takes an `[O, D, I]` source holding `x` and an index block
  whose `J` cells read unsigned (`Spec.Indices`) are the entries of `ind : Tensor (Fin D) [J]`,
  both in `bs₀`, to a destination holding TorchLean's index selection along axis 1 in `bs`,
  `Tensor.gather` at `Tensor.selectIndices 1 ind` (`Tensor.gather_select_apply`; `Spec.selectAxis1
  x ind` names that tensor);
* the same at `bs₀ = bs` (`Spec.gather`, `Spec.indexSelect`), one-line corollaries:
  `Spec.holds_gather`, `Spec.holds_copy`, `Spec.holds_krsc`, `Spec.holds_indexSelect`;
* `Spec.holds_fill`: `Spec.fill` at bytes `v` that decode to `enc a` gives a destination holding
  TorchLean's `Tensor.full s a`, at every shape `s` (the fill reads no source block: its value is
  the bytes `v`).
* Non-vacuity, for every layout, type, block, width, count, shape and element type with an
  element: `Spec.holds_exists`: when the reading `enc` is onto the defined values its type decodes
  (`Layout.Onto`; `Layout.onto_float` for FloatLib's `Val.ofFloat` of every float type,
  `Layout.onto_int` for `Val.bits` of every width) and the first `n` cells of `w` bytes of block
  `b` all decode to defined values (`Spec.decodes`, a `Bool` the kernel decides at a row's
  memory), some tensor `x` satisfies `Spec.Holds l t enc b w n x bs`; `Spec.exists_holds_iff`:
  at a codec and `n ≤ Shape.size s` that condition is also necessary, so a premise reading more
  cells than decode is unsatisfiable and `Spec.decodes` is refused there;
  `Spec.indices_exists`: index cells that read below `D` (`Spec.indexes`) hold some
  `ind : Tensor (Fin D) [J]`. These apply to the input side (the source before or after the run)
  and the output side (the destination's cells) alike.

The transfer, for every program, kernel, launch, arguments, memory and admission:
`Kernel.Sound.imp` (soundness for `R` gives soundness for every `R'` that `R` implies), and its
instances `Kernel.Sound.ident`, `Kernel.Sound.transpose`, `Kernel.Sound.select` and
`Kernel.Sound.full`, each a one-line corollary of its family's theorem: a kernel sound for the
family spec at blocks `bs₀` is sound for the relation "whenever the source holds `x` (and the
index block holds `ind`) in `bs₀`, the destination the run ends with holds the TorchLean op of
`x`"; at `bs₀` the launch's memory's blocks, the source is read as the run found it, so a kernel
that overwrites its source is held to the values it read. `Kernel.Sound.copy`,
`Kernel.Sound.permute` and `Kernel.Sound.indexSelect` are the same at `Spec.gather` and
`Spec.indexSelect`, the source read in the blocks the run ends with.

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory, restated against TorchLean; a sweep row's theorem is at one launch, so its TorchLean
form is too. Nothing here is trusted. The tests are MojoProofTest/SpecTorch.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

/-- **Soundness for a relation gives soundness for every weaker one**, for every program `prog`,
kernel `fn`, launch `L`, arguments `args`, memory `m`, admission `adm`, observation `obs` and
relations `R`, `R'` with `R y → R' y` for every `y`: `Kernel.Sound` at `R` gives it at `R'`. -/
theorem Kernel.Sound.imp {β : Type} {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {obs : Mem → Option β}
    {R R' : β → Prop} (h : Kernel.Sound prog fn L args m adm obs R) (hR : ∀ y, R y → R' y) :
    Kernel.Sound prog fn L args m adm obs R' := fun ch ω ha => by
  obtain ⟨g, c, hs, hS⟩ := h ch ω ha
  exact ⟨g, c, hs, { hS with
    post := fun g' hr hd => by
      obtain ⟨y, hy, hRy⟩ := hS.post g' hr hd
      exact ⟨y, hy, hR y hRy⟩ }⟩

namespace Layout

open FloatLib.Floats.Formats.BinaryInterchange

/-- **Every defined value that type `t`'s bytes decode to is some `enc a`**, for every layout
`l`, type `t` and map `enc`: whenever bytes decode at `t` to a value `v` with no poison or
`undef` scalar (`Val.defined`), `v = enc a` for some `a`. With `Layout.Codec` it makes
`Spec.Holds` satisfiable exactly when the cells decode (`Spec.exists_holds_iff`). -/
def Onto {α : Type} (l : Layout) (t : Ty) (enc : α → Val) : Prop :=
  ∀ bytes v, l.decode t bytes = some v → v.defined = true → ∃ a, enc a = v

/-- **Every defined value bytes decode to at float type `f` is a FloatLib value**, for every
layout and float type: `Onto` at `Val.ofFloat f`, through FloatLib's `Model.ofBits` and
`Model.toBits_ofBits`. -/
theorem onto_float (l : Layout) (f : FloatTy) : l.Onto (.fp f) (Val.ofFloat f) := by
  intro bytes v hd hv
  simp only [decode, scalarOf] at hd
  split_ifs at hd
  · cases hd; simp [Val.defined] at hv
  · cases hd; simp [Val.defined] at hv
  · obtain ⟨k, -, hk⟩ := Option.map_eq_some_iff.1 hd
    split_ifs at hk
    · subst hk
      exact ⟨Model.ofBits (BitVec.ofNat _ k), by rw [Val.ofFloat, Model.toBits_ofBits]⟩
    · subst hk; simp [Val.defined] at hv

/-- **Every defined value bytes decode to at `iN` is an integer of width `N`**, for every layout
and width `w`: `Onto` at `Val.bits w`. -/
theorem onto_int (l : Layout) (w : Nat) : l.Onto (.int w) (Val.bits w) := by
  intro bytes v hd hv
  simp only [decode, scalarOf] at hd
  split_ifs at hd
  · cases hd; simp [Val.defined] at hv
  · cases hd; simp [Val.defined] at hv
  · obtain ⟨k, -, hk⟩ := Option.map_eq_some_iff.1 hd
    split_ifs at hk
    · exact ⟨_, hk⟩
    · subst hk; simp [Val.defined] at hv

end Layout

namespace Spec

variable {α : Type} [Storage α] {l : Layout} {t : Ty} {enc : α → Val}
  {bs : Nat → Option Block}

/-- **Block `b` holds tensor `x`'s first `n` entries**, for every layout `l`, type `t`, map `enc`
of the elements to values, block `b`, cell width `w`, count `n`, shape `s` and tensor `x`: for
every coordinate `i` of `s` whose row-major position `Shape.Coord.equivFin s i` is below `n`, cell
`equivFin s i` of `w` bytes of block `b` (`cell`) exists and decodes at `t` to `enc (x i)`. -/
def Holds (l : Layout) (t : Ty) (enc : α → Val) (b w n : Nat) {s : Shape} (x : Tensor α s)
    (bs : Nat → Option Block) : Prop :=
  ∀ i : Shape.Coord s, (Shape.Coord.equivFin s i : Nat) < n →
    (cell bs b w (Shape.Coord.equivFin s i)).bind (l.decode t) = some (enc (x i))

/-- **`Holds` of a whole tensor gives `Block.Holds` at the row-major offsets**, for every layout
`l`, type `t` whose stored and allocation sizes are `w` bytes, map `enc`, block `b`, shape `s`
and tensor `x`: if block `b` is `blk`, its cells lie in it, and it holds all `Shape.size s`
entries of `x` (`Holds`), then `blk` holds `x` at `rowMajor l t 0` (`Block.Holds`,
MojoProof/Sem/Buffer.lean). -/
theorem block_holds {s : Shape} {x : Tensor α s} {b w : Nat} (hs : l.stored t = w)
    (hz : l.size t = w) {blk : Block} (hb : bs b = some blk)
    (hin : ∀ i : Shape.Coord s, rowMajor l t 0 i + w ≤ blk.size)
    (h : Holds l t enc b w (Shape.size s) x bs) : blk.Holds l t enc (rowMajor l t 0) x := by
  have ho : ∀ i : Shape.Coord s, rowMajor l t 0 i = w * (Shape.Coord.equivFin s i : Nat) :=
    fun i => by rw [rowMajor, hz, Nat.zero_add, Nat.mul_comm]; rfl
  intro i
  have := h i (Shape.Coord.equivFin s i).isLt
  rw [cell, hb, Option.map_some, Option.bind_some, ← ho] at this
  exact ⟨hs ▸ hin i, hs ▸ this⟩

/-- **The gather spec gives TorchLean's pullback**, for every layout, type, map `enc`, source
`src`, destination `dst`, width `w`, counts `n` and `m`, index `idx`, shapes `s`, `s'`, tensor
`x` of shape `s'`, coordinate map `π` from `s` to `s'` and blocks `bs₀`, `bs`: if at every output
coordinate `i` whose row-major position is below `n` the index takes that position to `π i`'s
(below `m`), then `Spec.pull src dst w n idx bs₀ bs` and a source holding `x`'s first `m`
entries in `bs₀` give a destination holding the first `n` of TorchLean's `Tensor.pull π x` in
`bs`. -/
theorem holds_pull {src dst w n m : Nat} {idx : Nat → Nat} {s s' : Shape} {x : Tensor α s'}
    {π : Shape.Coord s → Shape.Coord s'} {bs₀ : Nat → Option Block}
    (hπ : ∀ i : Shape.Coord s, (Shape.Coord.equivFin s i : Nat) < n →
      idx (Shape.Coord.equivFin s i) = Shape.Coord.equivFin s' (π i) ∧
        (Shape.Coord.equivFin s' (π i) : Nat) < m)
    (hg : pull src dst w n idx bs₀ bs = true) (hx : Holds l t enc src w m x bs₀) :
    Holds l t enc dst w n (Tensor.pull π x) bs := by
  intro i hi
  obtain ⟨h1, h2⟩ := hπ i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  simp only [Bool.and_eq_true, beq_iff_eq] at hj
  rw [hj.2, h1, Tensor.pull_apply]
  exact hx (π i) h2

/-- **`holds_pull` on one set of blocks**, for every layout, type, map, source, destination,
width, counts `n`, `m`, index `idx`, shapes, tensor `x` and coordinate map `π` with `hπ` as there:
`Spec.gather src dst w n idx` and a source holding `x`'s first `m` entries give a destination
holding the first `n` of `Tensor.pull π x`, all in `bs` (`holds_pull` at `bs₀ = bs`). -/
theorem holds_gather {src dst w n m : Nat} {idx : Nat → Nat} {s s' : Shape} {x : Tensor α s'}
    {π : Shape.Coord s → Shape.Coord s'}
    (hπ : ∀ i : Shape.Coord s, (Shape.Coord.equivFin s i : Nat) < n →
      idx (Shape.Coord.equivFin s i) = Shape.Coord.equivFin s' (π i) ∧
        (Shape.Coord.equivFin s' (π i) : Nat) < m)
    (hg : gather src dst w n idx bs = true) (hx : Holds l t enc src w m x bs) :
    Holds l t enc dst w n (Tensor.pull π x) bs :=
  holds_pull hπ hg hx

/-- **The gather spec at the identity is the copy**, for every layout, type, map, source,
destination, width, count `n`, shape, tensor `x` and blocks `bs₀`, `bs`: `Spec.pull src dst w n id
bs₀ bs` and a source holding `x`'s first `n` entries in `bs₀` give a destination holding them in
`bs` (`holds_pull` at `π = id`). -/
theorem holds_pull_id {src dst w n : Nat} {s : Shape} {x : Tensor α s} {bs₀ : Nat → Option Block}
    (hg : pull src dst w n id bs₀ bs = true) (hx : Holds l t enc src w n x bs₀) :
    Holds l t enc dst w n x bs := by
  have h := holds_pull (π := id) (fun i hi => ⟨rfl, hi⟩) hg hx
  rwa [show Tensor.pull id x = x from Tensor.ext fun i => Tensor.pull_apply _ _ _] at h

/-- **The gather spec at the identity is the copy, on one set of blocks**, for every layout,
type, map, source, destination, width, count `n`, shape and tensor `x`: `Spec.gather src dst w n
id` and a source holding `x`'s first `n` entries give a destination holding them, all in `bs`
(`holds_pull_id` at `bs₀ = bs`). -/
theorem holds_copy {src dst w n : Nat} {s : Shape} {x : Tensor α s}
    (hg : gather src dst w n id bs = true) (hx : Holds l t enc src w n x bs) :
    Holds l t enc dst w n x bs :=
  holds_pull_id hg hx

/-- **The FCRS to KRSC index stays below `F * (C * RS)`**, for every channel count `C`, tap
count `RS`, filter count `F` and position `t < F * (C * RS)`. -/
theorem krsc_lt {F C RS t : Nat} (h : t < F * (C * RS)) : krsc C RS t < F * (C * RS) := by
  have hp : 0 < C * RS := Nat.pos_of_ne_zero fun h0 => by rw [h0, Nat.mul_zero] at h; omega
  have hC : 0 < C := Nat.pos_of_ne_zero fun h0 => by rw [h0, Nat.zero_mul] at hp; omega
  have hr := Nat.mod_lt t hp
  have ha := Nat.mod_lt (t % (C * RS)) hC
  have hb : t % (C * RS) / C < RS := Nat.div_lt_of_lt_mul hr
  have h1 : (t % (C * RS) % C + 1) * RS ≤ C * RS := Nat.mul_le_mul_right _ ha
  have hq : t / (C * RS) < F := Nat.div_lt_of_lt_mul (by rwa [Nat.mul_comm] at h)
  have h2 : (t / (C * RS) + 1) * (C * RS) ≤ F * (C * RS) := Nat.mul_le_mul_right _ hq
  simp only [krsc, Nat.add_mul, Nat.one_mul] at h1 h2 ⊢
  omega

/-- **The row-major position of a rank-3 coordinate**, for every extents `A`, `B`, `E` and
coordinate `(a, b, e)`: TorchLean's `Shape.Coord.equivFin` puts it at `(a * B + b) * E + e`. -/
theorem lin3 {A B E : Nat} (a : Fin A) (b : Fin B) (e : Fin E) (u : Shape.Coord []) :
    (Shape.Coord.equivFin [A, B, E] (a, b, e, u) : Nat) = (a.val * B + b.val) * E + e.val := by
  have h0 : (Shape.Coord.linearize u : Nat) = 0 := Nat.lt_one_iff.1 (Shape.Coord.linearize u).isLt
  erw [Shape.Coord.equivFin_apply, Shape.Coord.linearize_cons_val, Shape.Coord.linearize_cons_val,
    Shape.Coord.linearize_cons_val, h0]
  simp only [Shape.size_cons, Shape.size_nil]
  ring

/-- The coordinate of an `[F, C, RS]` tensor that output coordinate `o` of the `[F, RS, C]`
transpose reads: `o`'s filter, channel and tap, its indices along axes 0, 2 and 1. -/
def swap12 {F C RS : Nat} (o : Shape.Coord [F, RS, C]) : Shape.Coord [F, C, RS] :=
  (o.1, o.2.2.1, o.2.1, ())

/-- **The gather spec at `Spec.krsc` is TorchLean's permute of axes 1 and 2**, for every layout,
type, map `enc`, source, destination, width `w`, counts `n` and `m`, extents `F`, `C`, `RS`,
`[F, C, RS]` tensor `x` and blocks `bs₀`, `bs`: if the index takes the first `n` positions below
`m`, `Spec.pull src dst w n (Spec.krsc C RS) bs₀ bs` and a source holding `x`'s first `m` entries
in `bs₀` give a destination holding the first `n` of TorchLean's `Tensor.permute x` swapping axes
1 and 2, the `[F, RS, C]` transpose, in `bs` (`holds_pull` at `swap12`, `krsc_eq`,
`permute_swap12_apply`). -/
theorem holds_permute {src dst w n m F C RS : Nat} {x : Tensor α [F, C, RS]}
    {bs₀ : Nat → Option Block}
    (hm : ∀ j < n, krsc C RS j < m) (hg : pull src dst w n (krsc C RS) bs₀ bs = true)
    (hx : Holds l t enc src w m x bs₀) :
    Holds l t enc dst w n (Tensor.permute x (Equiv.swap (⟨1, by simp [Shape.rank]⟩ :
      Fin (Shape.rank [F, C, RS])) ⟨2, by simp [Shape.rank]⟩) [F, RS, C] (by tensor_shape)) bs := by
  have hp : Tensor.permute x (Equiv.swap (⟨1, by simp [Shape.rank]⟩ :
      Fin (Shape.rank [F, C, RS])) ⟨2, by simp [Shape.rank]⟩) [F, RS, C] (by tensor_shape) =
      Tensor.pull swap12 x :=
    Tensor.ext fun o => by
      rw [Tensor.pull_apply]
      exact MojoProof.Import.permute_swap12_apply F C RS x o (swap12 o) rfl rfl rfl
  rw [hp]
  refine holds_pull (fun o ho => ?_) hg hx
  have he : krsc C RS (Shape.Coord.equivFin [F, RS, C] o) =
      Shape.Coord.equivFin [F, C, RS] (swap12 o) := by
    obtain ⟨f, tap, c, u⟩ := o
    show krsc C RS (Shape.Coord.equivFin [F, RS, C] (f, tap, c, u) : Nat) =
      (Shape.Coord.equivFin [F, C, RS] (f, c, tap, ()) : Nat)
    erw [lin3, lin3, show (f.val * RS + tap.val) * C + c.val =
      f.val * (C * RS) + (tap.val * C + c.val) by ring, krsc_eq C RS f.val tap.val c.val tap.isLt c.isLt]
    ring
  exact ⟨he, he ▸ hm _ ho⟩

/-- **`holds_permute` on one set of blocks**, for every layout, type, map, source, destination,
width, counts `n`, `m` with the index taking the first `n` positions below `m`, extents `F`, `C`,
`RS` and `[F, C, RS]` tensor `x`: `Spec.gather src dst w n (Spec.krsc C RS)` and a source holding
`x`'s first `m` entries give a destination holding the first `n` of `Tensor.permute x` swapping
axes 1 and 2, all in `bs` (`holds_permute` at `bs₀ = bs`). -/
theorem holds_krsc {src dst w n m F C RS : Nat} {x : Tensor α [F, C, RS]}
    (hm : ∀ j < n, krsc C RS j < m) (hg : gather src dst w n (krsc C RS) bs = true)
    (hx : Holds l t enc src w m x bs) :
    Holds l t enc dst w n (Tensor.permute x (Equiv.swap (⟨1, by simp [Shape.rank]⟩ :
      Fin (Shape.rank [F, C, RS])) ⟨2, by simp [Shape.rank]⟩) [F, RS, C] (by tensor_shape)) bs :=
  holds_permute hm hg hx

/-- **The index block holds the indices `ind`**, for every block `ib`, count `J`, extent `D` and
`ind : Tensor (Fin D) [J]`: cell `j` of 4 bytes of block `ib`, read unsigned little-endian
(`ofLeBytes`, `Spec.indexSelect`'s reading), is `ind`'s entry `j`, for every `j < J`. -/
def Indices (ib : Nat) {D J : Nat} (ind : Tensor (Fin D) [J]) (bs : Nat → Option Block) : Prop :=
  ∀ j : Fin J, (cell bs ib 4 j).bind ofLeBytes = some (ind (j, ())).val

/-- **The index-select spec is TorchLean's index selection along axis 1**, for every layout,
type, map `enc`, source `src`, destination `dst`, index block `ib`, extents `O`, `D`, `J`, `I`,
count `n`, `[O, D, I]` tensor `x`, indices `ind : Tensor (Fin D) [J]` and blocks `bs₀`, `bs`:
`Spec.select src dst ib D J I n bs₀ bs`, a source holding `x` in `bs₀`, and an index block
holding `ind` in `bs₀` (`Indices`) give a destination holding the first `n` entries of
TorchLean's `Tensor.gather` at `Tensor.selectIndices 1 ind` in `bs`, the `[O, J, I]` tensor whose
entry `(o, j, i)` is `x`'s at `(o, ind j, i)` (`Tensor.gather_select_apply`). -/
theorem holds_select {src dst ib O D J I n : Nat} {x : Tensor α [O, D, I]}
    {ind : Tensor (Fin D) [J]} {bs₀ : Nat → Option Block}
    (hg : select src dst ib D J I n bs₀ bs = true)
    (hx : Holds l t enc src 4 (Shape.size [O, D, I]) x bs₀) (hi : Indices ib ind bs₀) :
    Holds l t enc dst 4 n (Tensor.gather x (Shape.selectDims [O, D, I] ⟨1, by simp [Shape.rank]⟩)
      (Shape.selectBatch [O, D, I] ⟨1, by simp [Shape.rank]⟩ J)
      (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind)
      ([O, D, I].set 1 J)
      (.select [O, D, I] ⟨1, by simp [Shape.rank]⟩ J) (by tensor_shape)) bs := by
  intro c hc
  obtain ⟨o, j, i, u⟩ := c
  have hsel := Tensor.gather_select_apply (s := [O, D, I]) ⟨1, by simp [Shape.rank]⟩ x ind
    (by tensor_shape) (o, j, i, u)
  erw [hsel]
  have hI : 0 < I := Nat.lt_of_le_of_lt (Nat.zero_le _) i.isLt
  have hJ : 0 < J := Nat.lt_of_le_of_lt (Nat.zero_le _) j.isLt
  have ht : (Shape.Coord.equivFin [O, J, I] (o, j, i, u) : Nat) =
      i.val + I * (j.val + J * o.val) := by
    erw [lin3]
    ring
  have hs : (Shape.Coord.equivFin [O, D, I] (o, ind (j, ()), i, ()) : Nat) =
      ((o.val * D + (ind (j, ())).val) * I + i.val) := by
    erw [lin3]
  have e1 : (i.val + I * (j.val + J * o.val)) % I = i.val := by
    rw [Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt i.isLt]
  have e2 : (i.val + I * (j.val + J * o.val)) / I = j.val + J * o.val := by
    rw [Nat.add_mul_div_left _ _ hI, Nat.div_eq_of_lt i.isLt, Nat.zero_add]
  have e3 : (j.val + J * o.val) % J = j.val := by
    rw [Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt j.isLt]
  have e4 : (i.val + I * (j.val + J * o.val)) / (J * I) = o.val := by
    rw [Nat.mul_comm J I, ← Nat.div_div_eq_div_mul, e2, Nat.add_mul_div_left _ _ hJ,
      Nat.div_eq_of_lt j.isLt, Nat.zero_add]
  have hc' : i.val + I * (j.val + J * o.val) < n := by
    have := hc
    erw [ht] at this
    exact this
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hc')
  rw [e2, e3, hi j] at hj
  simp only [Bool.and_eq_true, beq_iff_eq] at hj
  rw [e4, e1] at hj
  erw [ht]
  rw [hj.2, ← hs, hx _ (Shape.Coord.equivFin [O, D, I] (o, ind (j, ()), i, ())).isLt]
  congr 3

/-- **`holds_select` on one set of blocks**, for every layout, type, map, blocks `src`, `dst`,
`ib`, extents `O`, `D`, `J`, `I`, count `n`, `[O, D, I]` tensor `x` and indices `ind`:
`Spec.indexSelect src dst ib D J I n`, a source holding `x` and an index block holding `ind`
give a destination holding the first `n` entries of TorchLean's index selection along axis 1,
all in `bs` (`holds_select` at `bs₀ = bs`). -/
theorem holds_indexSelect {src dst ib O D J I n : Nat} {x : Tensor α [O, D, I]}
    {ind : Tensor (Fin D) [J]} (hg : indexSelect src dst ib D J I n bs = true)
    (hx : Holds l t enc src 4 (Shape.size [O, D, I]) x bs) (hi : Indices ib ind bs) :
    Holds l t enc dst 4 n (Tensor.gather x (Shape.selectDims [O, D, I] ⟨1, by simp [Shape.rank]⟩)
      (Shape.selectBatch [O, D, I] ⟨1, by simp [Shape.rank]⟩ J)
      (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind)
      ([O, D, I].set 1 J)
      (.select [O, D, I] ⟨1, by simp [Shape.rank]⟩ J) (by tensor_shape)) bs :=
  holds_select hg hx hi

/-- TorchLean's index selection along axis 1 of an `[O, D, I]` tensor `x` at the indices
`ind : Tensor (Fin D) [J]`, for every element type and extents: `Tensor.gather` at
`Tensor.selectIndices 1 ind`, the `[O, J, I]` tensor whose entry `(o, j, i)` is `x`'s at
`(o, ind j, i)` (`holds_select`'s destination, written out there). -/
def selectAxis1 {O D J I : Nat} (x : Tensor α [O, D, I]) (ind : Tensor (Fin D) [J]) :
    Tensor α ([O, D, I].set 1 J) :=
  Tensor.gather x (Shape.selectDims [O, D, I] ⟨1, by simp [Shape.rank]⟩)
    (Shape.selectBatch [O, D, I] ⟨1, by simp [Shape.rank]⟩ J)
    (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind) ([O, D, I].set 1 J)
    (.select [O, D, I] ⟨1, by simp [Shape.rank]⟩ J) (by tensor_shape)

/-- **The fill spec is TorchLean's `full`**, for every layout, type, map `enc`, destination,
width `w`, count `n`, bytes `v`, element `a` with `v` decoding at `t` to `enc a`, and shape `s`:
`Spec.fill dst w n v` gives a destination holding the first `n` entries of TorchLean's
`Tensor.full s a`. -/
theorem holds_fill {dst w n : Nat} {v : List MemByte} {a : α} {s : Shape}
    (hg : fill dst w n v bs = true) (hv : l.decode t v = some (enc a)) :
    Holds l t enc dst w n (Tensor.full s a) bs := by
  intro i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  rw [beq_iff_eq] at hj
  rw [hj, Option.bind_some, hv, Tensor.full_apply]

/-- **The first `n` cells of block `b` decode**, for every layout `l`, type `t`, block `b`, width
`w`, count `n` and blocks `bs`: every cell `j < n` of `w` bytes exists and decodes at `t` to a
value with no poison or `undef` scalar. The decidable side condition of `holds_exists`. -/
def decodes (l : Layout) (t : Ty) (b w n : Nat) (bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => ((cell bs b w j).bind (l.decode t)).any Val.defined

/-- **`Holds` is satisfiable whenever the cells decode**, for every layout `l`, type `t`, map
`enc` onto the defined decoded values (`Layout.Onto`), block `b`, width `w`, count `n`, blocks
`bs` and shape `s`, at a nonempty element type: if the first `n` cells of `b` decode
(`decodes`), some tensor `x` of shape `s` has `Holds l t enc b w n x bs`. -/
theorem holds_exists [Nonempty α] {b w n : Nat} {s : Shape} (ho : l.Onto t enc)
    (hd : decodes l t b w n bs = true) : ∃ x : Tensor α s, Holds l t enc b w n x bs := by
  classical
  have hj : ∀ j < n, ∃ a, (cell bs b w j).bind (l.decode t) = some (enc a) := by
    intro j hj
    have h := List.all_eq_true.1 hd j (List.mem_range.2 hj)
    cases hc : cell bs b w j with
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
  refine ⟨Tensor.ofCoordFn fun i => if h : (Shape.Coord.equivFin s i : Nat) < n then
    Classical.choose (hj _ h) else Classical.arbitrary α, fun i hi => ?_⟩
  simp only [Tensor.get_ofCoordFn, hi, ↓reduceDIte]
  exact Classical.choose_spec (hj _ hi)

/-- **`Holds` gives `decodes`**, for every layout, type `t`, codec `enc` (`Layout.Codec`, whose
values are defined), block, width, count `n` at most the size of shape `s`, and tensor `x`: if
`b` holds `x`'s first `n` entries, its first `n` cells decode. -/
theorem decodes_of_holds {b w n : Nat} {s : Shape} {x : Tensor α s} (hc : l.Codec t enc)
    (hn : n ≤ Shape.size s) (h : Holds l t enc b w n x bs) : decodes l t b w n bs = true := by
  refine List.all_eq_true.2 fun j hj => ?_
  have hj' := List.mem_range.1 hj
  have := h ((Shape.Coord.equivFin s).symm ⟨j, by omega⟩) (by simpa using hj')
  simp only [Equiv.apply_symm_apply] at this
  rw [this]
  exact hc.defined _

/-- **The `Spec.Holds` premise is satisfiable exactly when the cells decode**, for every layout
`l`, type `t`, codec `enc` onto the defined decoded values (`Layout.Codec`, `Layout.Onto`: the
FloatLib values `Val.ofFloat f` and the integers `Val.bits w`), block `b`, width `w`, blocks `bs`,
shape `s` and count `n ≤ Shape.size s`, at a nonempty element type: some tensor of shape `s` has
`Holds l t enc b w n x bs` iff `decodes l t b w n bs`. So a `Kernel.Sound` relation whose premise
is `Holds` of a source is not vacuous at every block whose cells decode, and is vacuous at a
block whose cells do not. -/
theorem exists_holds_iff [Nonempty α] {b w n : Nat} {s : Shape} (hc : l.Codec t enc)
    (ho : l.Onto t enc) (hn : n ≤ Shape.size s) :
    (∃ x : Tensor α s, Holds l t enc b w n x bs) ↔ decodes l t b w n bs = true :=
  ⟨fun ⟨_, h⟩ => decodes_of_holds hc hn h, holds_exists ho⟩

/-- **The first `J` cells of index block `ib` are indices below `D`**, for every block, extent
`D`, count `J` and blocks `bs`: every cell `j < J` of 4 bytes exists and reads unsigned
(`ofLeBytes`) below `D`. The decidable side condition of `indices_exists`. -/
def indexes (ib D J : Nat) (bs : Nat → Option Block) : Bool :=
  (List.range J).all fun j => ((cell bs ib 4 j).bind ofLeBytes).any (· < D)

/-- **`Indices` is satisfiable whenever the cells are indices**, for every index block `ib`,
extent `D`, count `J` and blocks `bs`: if `indexes ib D J bs`, some `ind : Tensor (Fin D) [J]`
has `Indices ib ind bs`. -/
theorem indices_exists {ib D J : Nat} (h : indexes ib D J bs = true) :
    ∃ ind : Tensor (Fin D) [J], Indices ib ind bs := by
  have hj : ∀ j : Fin J, ∃ k, k < D ∧ (cell bs ib 4 j).bind ofLeBytes = some k := by
    intro j
    have h := List.all_eq_true.1 h j (List.mem_range.2 j.isLt)
    cases hc : (cell bs ib 4 j).bind ofLeBytes with
    | none => rw [hc] at h; simp at h
    | some k => rw [hc] at h; exact ⟨k, by simpa using h, rfl⟩
  refine ⟨Tensor.ofCoordFn fun c => ⟨Classical.choose (hj c.1), (Classical.choose_spec (hj c.1)).1⟩,
    fun j => ?_⟩
  rw [Tensor.get_ofCoordFn]
  exact (Classical.choose_spec (hj j)).2

end Spec

variable {α : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch} {args : List Val}
  {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A copy sound for the identity gather is sound for the copy of every tensor**, for every
program, kernel, launch, arguments, memory, admission, layout `l`, type `t`, map `enc`, source,
destination, width and count `n`: `Kernel.Sound` at `Spec.gather src dst w n id` gives it at
"whenever the source holds `x`'s first `n` entries, the destination holds them", for every shape
(`Spec.holds_copy`). -/
theorem Kernel.Sound.copy {src dst w n : Nat} {s : Shape} (l : Layout) (t : Ty) (enc : α → Val)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.gather src dst w n id bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w n x bs → Spec.Holds l t enc dst w n x bs) :=
  h.imp fun _ hb _ => Spec.holds_copy hb

/-- **A transpose sound for the `Spec.krsc` gather is sound for TorchLean's permute**, for every
program, kernel, launch, arguments, memory, admission, layout `l`, type `t`, map `enc`, source,
destination, width, counts `n` and `m` with the index taking the first `n` positions below `m`,
and extents `F`, `C`, `RS`: `Kernel.Sound` at `Spec.gather src dst w n (Spec.krsc C RS)` gives it
at "whenever the source holds the first `m` entries of an `[F, C, RS]` tensor `x`, the
destination holds the first `n` of `Tensor.permute x` swapping axes 1 and 2"
(`Spec.holds_krsc`). -/
theorem Kernel.Sound.permute {src dst w n m' F C RS : Nat} (l : Layout) (t : Ty) (enc : α → Val)
    (hm : ∀ j < n, Spec.krsc C RS j < m')
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.gather src dst w n (Spec.krsc C RS) bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [F, C, RS],
      Spec.Holds l t enc src w m' x bs → Spec.Holds l t enc dst w n (Tensor.permute x
        (Equiv.swap (⟨1, by simp [Shape.rank]⟩ : Fin (Shape.rank [F, C, RS]))
          ⟨2, by simp [Shape.rank]⟩) [F, RS, C] (by tensor_shape)) bs) :=
  h.imp fun _ hb _ => Spec.holds_krsc hm hb

/-- **A kernel sound for the index-select spec is sound for TorchLean's index selection**, for
every program, kernel, launch, arguments, memory, admission, layout `l`, type `t`, map `enc`,
blocks `src`, `dst`, `ib`, extents `O`, `D`, `J`, `I` and count `n`: `Kernel.Sound` at
`Spec.indexSelect src dst ib D J I n` gives it at "whenever the source holds an `[O, D, I]`
tensor `x` and the index block the indices `ind`, the destination holds the first `n` entries
of `Tensor.gather` at `Tensor.selectIndices 1 ind`" (`Spec.holds_indexSelect`). -/
theorem Kernel.Sound.indexSelect {src dst ib O D J I n : Nat} (l : Layout) (t : Ty)
    (enc : α → Val)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.indexSelect src dst ib D J I n bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs =>
      ∀ (x : Tensor α [O, D, I]) (ind : Tensor (Fin D) [J]),
        Spec.Holds l t enc src 4 (Shape.size [O, D, I]) x bs → Spec.Indices ib ind bs →
        Spec.Holds l t enc dst 4 n (Tensor.gather x
          (Shape.selectDims [O, D, I] ⟨1, by simp [Shape.rank]⟩)
          (Shape.selectBatch [O, D, I] ⟨1, by simp [Shape.rank]⟩ J)
          (Tensor.selectIndices ⟨1, by simp [Shape.rank]⟩ ind)
          ([O, D, I].set 1 J)
          (.select [O, D, I] ⟨1, by simp [Shape.rank]⟩ J) (by tensor_shape)) bs) :=
  h.imp fun _ hb _ _ hx hi => Spec.holds_indexSelect hb hx hi

/-- **A copy sound for the identity gather from the launch's blocks is sound for the copy of
every tensor**, for every program, kernel, launch, arguments, memory, admission, layout `l`, type
`t`, map `enc`, source, destination, width, count `n`, shape and blocks `bs₀`: `Kernel.Sound` at
`Spec.pull src dst w n id bs₀` gives it at "whenever the source holds `x`'s first `n` entries in
`bs₀`, the destination the run ends with holds them" (`Spec.holds_pull_id`). -/
theorem Kernel.Sound.ident {src dst w n : Nat} {s : Shape} {bs₀ : Nat → Option Block}
    (l : Layout) (t : Ty) (enc : α → Val)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.pull src dst w n id bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w n x bs₀ → Spec.Holds l t enc dst w n x bs) :=
  h.imp fun _ hb _ => Spec.holds_pull_id hb

/-- **A transpose sound for the `Spec.krsc` gather from the launch's blocks is sound for
TorchLean's permute**, for every program, kernel, launch, arguments, memory, admission, layout
`l`, type `t`, map `enc`, source, destination, width, counts `n` and `m'` with the index taking
the first `n` positions below `m'`, extents `F`, `C`, `RS` and blocks `bs₀`: `Kernel.Sound` at
`Spec.pull src dst w n (Spec.krsc C RS) bs₀` gives it at "whenever the source holds the first
`m'` entries of an `[F, C, RS]` tensor `x` in `bs₀`, the destination the run ends with holds the
first `n` of `Tensor.permute x` swapping axes 1 and 2" (`Spec.holds_permute`). -/
theorem Kernel.Sound.transpose {src dst w n m' F C RS : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t : Ty) (enc : α → Val) (hm : ∀ j < n, Spec.krsc C RS j < m')
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.pull src dst w n (Spec.krsc C RS) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α [F, C, RS],
      Spec.Holds l t enc src w m' x bs₀ → Spec.Holds l t enc dst w n (Tensor.permute x
        (Equiv.swap (⟨1, by simp [Shape.rank]⟩ : Fin (Shape.rank [F, C, RS]))
          ⟨2, by simp [Shape.rank]⟩) [F, RS, C] (by tensor_shape)) bs) :=
  h.imp fun _ hb _ => Spec.holds_permute hm hb

/-- **A kernel sound for the index-select spec from the launch's blocks is sound for
TorchLean's index selection**, for every program, kernel, launch, arguments, memory, admission,
layout `l`, type `t`, map `enc`, blocks `src`, `dst`, `ib`, extents `O`, `D`, `J`, `I`, count `n`
and blocks `bs₀`: `Kernel.Sound` at `Spec.select src dst ib D J I n bs₀` gives it at "whenever the
source holds an `[O, D, I]` tensor `x` and the index block the indices `ind` in `bs₀`, the
destination the run ends with holds the first `n` entries of `Spec.selectAxis1 x ind`,
`Tensor.gather` at `Tensor.selectIndices 1 ind`" (`Spec.holds_select`). -/
theorem Kernel.Sound.select {src dst ib O D J I n : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) (t : Ty) (enc : α → Val)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.select src dst ib D J I n bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs =>
      ∀ (x : Tensor α [O, D, I]) (ind : Tensor (Fin D) [J]),
        Spec.Holds l t enc src 4 (Shape.size [O, D, I]) x bs₀ → Spec.Indices ib ind bs₀ →
        Spec.Holds l t enc dst 4 n (Spec.selectAxis1 x ind) bs) :=
  h.imp fun _ hb _ _ hx hi => Spec.holds_select hb hx hi

/-- **A kernel sound for the fill spec is sound for TorchLean's `full`**, for every program,
kernel, launch, arguments, memory, admission, layout `l`, type `t`, map `enc`, destination,
width, count `n`, bytes `v`, element `a` that `v` decodes to and shape `s`: `Kernel.Sound` at
`Spec.fill dst w n v` gives it at "the destination holds the first `n` entries of
`Tensor.full s a`" (`Spec.holds_fill`). -/
theorem Kernel.Sound.full {dst w n : Nat} {v : List MemByte} (l : Layout) (t : Ty) (enc : α → Val)
    (a : α) (s : Shape) (hv : l.decode t v = some (enc a))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.fill dst w n v bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (Spec.Holds l t enc dst w n (Tensor.full s a)) :=
  h.imp fun _ hb => Spec.holds_fill hb hv

end MojoProof.Sem
