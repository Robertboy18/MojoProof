import MojoProof.Kernels.SpecGemm

/-!
# The batched matrix product (bmm) against TorchLean

A batched or grouped matrix product kernel (the attention products mha_bmm0, mha_bmm1, the
grouped naive_grouped_matmul_kernel) runs the naive matrix product of
MojoProof/Kernels/SpecGemm.lean once per batch `z < Z` (one grid coordinate each), each operand
read and the destination written from a cell offset of its buffer that depends on `z` (the
batch's and head's slice, a group's first row). This module states that once, at every number of
batches and every offsets, as `Spec.gemmAt` at shifted views of the blocks, and proves what it
gives:

* `MojoProof.Sem.Spec.shift bs off`: the blocks `bs` with block `n`'s bytes read from byte
  `off n` on (the other fields kept); `Spec.cell_shift`: at `off n = w * o`, cell `p` of `w`
  bytes of block `n` of the view is cell `o + p` of `bs`; `Spec.shift_zero`: no offset is `bs`;
  `Spec.mat_shift`: a matrix held in the view is one held from cell `o` on;
* `Spec.bmmAt l t t' a b c w w' M N P lda ldb ldc tb step fin init Z off bs₀ bs`: for every
  batch `z < Z`, `Spec.gemmAt` at the final map `fin z` holds between the views
  `shift bs₀ (off z)` and `shift bs (off z)` (`off z n` the byte offset of block `n` at batch
  `z`); `Spec.bmmAt_gemmAt` reads one batch off it and `Spec.bmmAt_one` is the single product:
  `gemmAt` gives `bmmAt` at one batch and no offset;
* `Spec.bmm2At l ta tb t' a b c wa wb w' ...`: the same with `Spec.gemm2At`, the left factor's
  cells read at type `ta` and width `wa` and the right factor's at `tb` and `wb` (mha_bmm1 at
  `bfloat16` values: `float32` scores times `bfloat16` values); `bmmAt` is defined as `bmm2At`
  at one type and width.

Against TorchLean (whose batched product of `X : Tensor α [Z, M, N]` and `Y : Tensor α [Z, N, P]`
is `Tensor.matmulCommonBatch (batch := [Z]) X Y`, the product of the slices at every batch
coordinate; no product is defined again here):

* `Spec.holds_bmmAt`, the one statement the others are corollaries of: at a step that is
  `s + u p * u q` on encoded values from `enc' 0` and a final map giving `enc'' (h z i j s)`,
  views holding `x z` and reading `y z`'s entries give a destination view holding every tensor
  `T z` whose entry `(i, j)` is `h z i j` of TorchLean's `Tensor.matmul` of the widened slices
  (`Spec.holds_gemmAt` at each batch);
* `Spec.unstack_matmulCommonBatch`: slice `z` of TorchLean's batched product is the
  `Tensor.matmul` of the slices;
* `Spec.holds_bmm`: at a final map `h` the same everywhere and `tb` false, views holding the
  slices of `X` and `Y` give destination views holding the slices of
  `Tensor.map h (Tensor.matmulCommonBatch (batch := [Z]) (Tensor.map u X) (Tensor.map u Y))`;
  `Spec.holds_bmm2`, the same at two factor types: `Spec.bmm2At` and views holding the slices of
  `X : Tensor α [Z, M, N]` at `ta` and `Y : Tensor δ [Z, N, P]` at `tb` give the slices of
  `Tensor.map h (Tensor.matmulCommonBatch (batch := [Z]) (Tensor.map u X) (Tensor.map v Y))`;
  `holds_bmm` is its instance at one type;
  `Spec.holds_bmmT`: at `tb` true and `Y : Tensor α [Z, P, N]`, the same with each slice of the
  right factor TorchLean's transpose (the layout `Q Kᵀ`).

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. The theorems here are for every program, number of batches, offsets, shape and stride;
the tests (MojoProofTest/SpecBmm.lean) are the spec at hand memories of one shape. Nothing here
is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- **The blocks seen from offsets**, for every blocks `bs` and byte offsets `off`: block `n`
of `bs` with its bytes read from byte `off n` on (byte `i` of the view is byte `off n + i`), its
other fields kept; `none` where `bs` has no block. -/
def shift (bs : Nat → Option Block) (off : Nat → Nat) : Nat → Option Block :=
  fun n => (bs n).map fun x => { x with bytes := fun i => x.bytes (off n + i) }

/-- **A cell of a shifted view is the cell that many cells on**, for every blocks `bs`, offsets
`off`, block `n`, width `w`, cell count `o` with `off n = w * o` and cell `p`: cell `p` of `w`
bytes of block `n` of `shift bs off` is cell `o + p` of `bs`. -/
theorem cell_shift {bs : Nat → Option Block} {off : Nat → Nat} {n w o : Nat} (h : off n = w * o)
    (p : Nat) : cell (shift bs off) n w p = cell bs n w (o + p) := by
  simp only [cell, shift, Option.map_map]
  congr 1
  funext x
  simp only [Function.comp, Block.read, h, Nat.mul_add, Nat.add_assoc]

/-- **No offset is no shift**, for every blocks `bs`: `shift bs (fun _ => 0) = bs`. -/
theorem shift_zero (bs : Nat → Option Block) : shift bs (fun _ => 0) = bs := by
  funext n
  simp only [shift, Nat.zero_add]
  cases bs n <;> rfl

/-- **A matrix held in a shifted view is one held from a cell on**, for every layout `l`, type
`t`, map `enc`, block `b`, width `w`, cell count `o` with `off b = w * o`, stride `ld`, tensor
`x : Tensor α [M, N]` and blocks `bs`: `Mat l t enc b w ld x (shift bs off)` holds exactly when
cell `o + (i * ld + k)` of block `b` of `bs` decodes at `t` to `enc (Tensor.get2 x i k)` for every
`i < M`, `k < N`. -/
theorem mat_shift {α : Type} [Storage α] {l : Layout} {t : Ty} {enc : α → Val}
    {bs : Nat → Option Block} {off : Nat → Nat} {b w o ld M N : Nat} {x : Tensor α [M, N]}
    (h : off b = w * o) :
    Mat l t enc b w ld x (shift bs off) ↔ ∀ (i : Fin M) (k : Fin N),
      (cell bs b w (o + (i * ld + k))).bind (l.decode t) = some (enc (Tensor.get2 x i k)) := by
  simp only [Mat, cell_shift h]

/-- **The batched gemm spec at two factor types**, for every layout `l`, types `ta` (the left
factor), `tb` (the right factor) and `t'` (the destination), blocks `a`, `b`, `c`, widths `wa`,
`wb`, `w'`, sizes `M`, `N`, `P`, row strides `lda`, `ldb`, `ldc`, flag `tB`, step, final maps
`fin z`, start, batch count `Z`, byte offsets `off z n` and blocks `bs₀`, `bs`: for every `z < Z`,
`Spec.gemm2At ... tB step (fin z) init` holds between `shift bs₀ (off z)` and
`shift bs (off z)`. -/
def bmm2At (l : Layout) (ta tb t' : Ty) (a b c wa wb w' M N P lda ldb ldc : Nat) (tB : Bool)
    (step : Nat → Val → Val → Val → Option Val) (fin : Nat → Nat → Nat → Val → Option Val)
    (init : Val) (Z : Nat) (off : Nat → Nat → Nat) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range Z).all fun z =>
    gemm2At l ta tb t' a b c wa wb w' M N P lda ldb ldc tB step (fin z) init (shift bs₀ (off z))
      (shift bs (off z))

/-- **The batched gemm spec**, for every layout `l`, types `t` (both sources) and `t'` (the
destination), blocks `a`, `b`, `c`, widths `w`, `w'`, sizes `M`, `N`, `P`, row strides `lda`,
`ldb`, `ldc`, flag `tb`, step, final maps `fin z` (at batch `z`), start, batch count `Z`, byte
offsets `off z n` (of block `n` at batch `z`) and blocks `bs₀`, `bs`: for every `z < Z`,
`Spec.gemmAt ... tb step (fin z) init` holds between `shift bs₀ (off z)` and
`shift bs (off z)` (`Spec.bmm2At` at one type and width). -/
def bmmAt (l : Layout) (t t' : Ty) (a b c w w' M N P lda ldb ldc : Nat) (tb : Bool)
    (step : Nat → Val → Val → Val → Option Val) (fin : Nat → Nat → Nat → Val → Option Val)
    (init : Val) (Z : Nat) (off : Nat → Nat → Nat) (bs₀ bs : Nat → Option Block) : Bool :=
  bmm2At l t t t' a b c w w w' M N P lda ldb ldc tb step fin init Z off bs₀ bs

variable {α β γ : Type} {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- **One batch of the batched spec**, for every layout, types, blocks, widths, sizes, strides,
flag, step, final maps, start, batch count `Z`, offsets, blocks and batch `z < Z`: `Spec.bmmAt`
gives `Spec.gemmAt` at `fin z` between the views at `off z`. -/
theorem bmmAt_gemmAt {a b c w w' M N P lda ldb ldc Z : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Nat → Val → Option Val}
    {init : Val} {off : Nat → Nat → Nat}
    (hg : bmmAt l t t' a b c w w' M N P lda ldb ldc tb step fin init Z off bs₀ bs = true)
    (z : Fin Z) :
    gemmAt l t t' a b c w w' M N P lda ldb ldc tb step (fin z) init (shift bs₀ (off z))
      (shift bs (off z)) = true :=
  List.all_eq_true.mp hg z (List.mem_range.mpr z.isLt)

/-- **The single product is the batched spec at one batch and no offset**, for every layout,
types, blocks, widths, sizes, strides, flag, step, final maps, start and blocks:
`Spec.gemmAt ... (fin 0) init bs₀ bs` gives `Spec.bmmAt ... fin init 1 (fun _ _ => 0) bs₀ bs`. -/
theorem bmmAt_one {a b c w w' M N P lda ldb ldc : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Nat → Val → Option Val}
    {init : Val}
    (hg : gemmAt l t t' a b c w w' M N P lda ldb ldc tb step (fin 0) init bs₀ bs = true) :
    bmmAt l t t' a b c w w' M N P lda ldb ldc tb step fin init 1 (fun _ _ => 0) bs₀ bs = true := by
  simpa only [bmmAt, bmm2At, gemmAt, List.range_one, List.all_cons, List.all_nil, Bool.and_true,
    shift_zero] using hg

variable [Storage α] [Storage β] [Storage γ]

/-- **The batched spec at an exact widened step gives TorchLean's product at every batch**, for
every layout, types `t`, `t'`, maps `enc`, `enc'`, `enc''`, widening `u : α → β` into an
accumulator type with `+`, `*` and `0`, value step taking `enc' s`, `enc p`, `enc q` to
`enc' (s + u p * u q)`, final maps taking `enc' s` to `enc'' (h z i j s)` at batch `z` and
`(i, j)` (`h` any function of the batch and coordinates), blocks, widths, sizes, strides, flag
`tb`, batch count `Z`, offsets `off` and tensors `x z : Tensor α [M, N]`, `y z : Tensor α [N, P]`,
`T z : Tensor γ [M, P]` with `T z`'s entry `(i, j)` `h z i j` of TorchLean's
`Tensor.matmul (Tensor.map u (x z)) (Tensor.map u (y z))` entry `(i, j)`:
`Spec.bmmAt ... (enc' 0) Z off bs₀ bs`, the view `shift bs₀ (off z)` holding `x z` at stride
`lda` and reading `enc` of `y z`'s entry `(k, j)` at the cells `cond tb (j * ldb + k)
(k * ldb + j)` give, at every batch `z < Z`, the view `shift bs (off z)` holding `T z` at stride
`ldc` (`Spec.holds_gemmAt` at batch `z`). -/
theorem holds_bmmAt [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc Z : Nat} {tb : Bool}
    {step : Nat → Val → Val → Val → Option Val} {fin : Nat → Nat → Nat → Val → Option Val}
    {off : Nat → Nat → Nat} {u : α → β} {h : Fin Z → Fin M → Fin P → β → γ}
    {x : Fin Z → Tensor α [M, N]} {y : Fin Z → Tensor α [N, P]} {T : Fin Z → Tensor γ [M, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ (z : Fin Z) (i : Fin M) (j : Fin P) s, fin z i j (enc' s) = some (enc'' (h z i j s)))
    (hT : ∀ z i j, Tensor.get2 (T z) i j =
      h z i j (Tensor.get2 (Tensor.matmul (Tensor.map u (x z)) (Tensor.map u (y z))) i j))
    (hg : bmmAt l t t' a b c w w' M N P lda ldb ldc tb step fin (enc' 0) Z off bs₀ bs = true)
    (hx : ∀ z : Fin Z, Mat l t enc a w lda (x z) (shift bs₀ (off z)))
    (hy : ∀ (z : Fin Z) (k : Fin N) (j : Fin P),
      (cell (shift bs₀ (off z)) b w (cond tb (j * ldb + k) (k * ldb + j))).bind (l.decode t) =
        some (enc (Tensor.get2 (y z) k j))) (z : Fin Z) :
    Mat l t' enc'' c w' ldc (T z) (shift bs (off z)) :=
  holds_gemmAt (h := h z) hop (hfin z) (hT z) (bmmAt_gemmAt hg z) (hx z) (hy z)

/-- **Slice `z` of TorchLean's batched product is the product of the slices**, for every carrier
with `+`, `*` and `0`, sizes and tensors `X : Tensor α [Z, M, N]`, `Y : Tensor α [Z, N, P]`:
`Tensor.unstack (Tensor.matmulCommonBatch (batch := [Z]) X Y) z` is
`Tensor.matmul (Tensor.unstack X z) (Tensor.unstack Y z)`. -/
theorem unstack_matmulCommonBatch [Add α] [Mul α] [Zero α] {Z M N P : Nat}
    (X : Tensor α [Z, M, N]) (Y : Tensor α [Z, N, P]) (z : Fin Z) :
    Tensor.unstack (Tensor.matmulCommonBatch (batch := [Z]) X Y) z =
      Tensor.matmul (Tensor.unstack X z) (Tensor.unstack Y z) := by
  have key := congrArg (fun T => Tensor.unstack T z)
    (Tensor.matmulCommonBatch_stackLeading (count := Z) (rest := []) (m := M) (n := N) (p := P)
      (Tensor.unstack X) (Tensor.unstack Y) .leftFold)
  simp only [Tensor.stackLeading_unstack, Tensor.unstack_stackLeading] at key
  exact key

/-- **The batched spec at two factor types gives TorchLean's batched product**, for every layout,
types `ta`, `tb`, `t'`, maps `enc : α → Val`, `encB : δ → Val`, `enc'`, `enc''`, widenings
`u : α → β` and `v : δ → β` into an accumulator type with `+`, `*` and `0`, narrowing
`h : β → γ`, value step taking `enc' s`, `enc p`, `encB q` to `enc' (s + u p * v q)`, final map
taking `enc' s` to `enc'' (h s)` (at every batch and coordinate), blocks, widths `wa`, `wb`, `w'`,
sizes, strides, batch count `Z`, offsets and tensors `X : Tensor α [Z, M, N]`,
`Y : Tensor δ [Z, N, P]`: `Spec.bmm2At ... false step (fun _ _ _ => fin) (enc' 0) Z off bs₀ bs`
and the views `shift bs₀ (off z)` holding slice `z` of `X` at type `ta`, width `wa`, stride `lda`
and of `Y` at `tb`, `wb`, `ldb` give, at every batch `z < Z`, the view `shift bs (off z)` holding
slice `z` of
`Tensor.map h (Tensor.matmulCommonBatch (batch := [Z]) (Tensor.map u X) (Tensor.map v Y))` at
stride `ldc` (`Spec.gemm2At_cell` at batch `z`). -/
theorem holds_bmm2 {δ : Type} [Storage δ] [Add β] [Mul β] [Zero β] {ta tb : Ty} {encB : δ → Val}
    {a b c wa wb w' M N P lda ldb ldc Z : Nat}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {off : Nat → Nat → Nat}
    {u : α → β} {v : δ → β} {h : β → γ} {X : Tensor α [Z, M, N]} {Y : Tensor δ [Z, N, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (encB q) = some (enc' (s + u p * v q)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hg : bmm2At l ta tb t' a b c wa wb w' M N P lda ldb ldc false step (fun _ _ _ => fin) (enc' 0)
      Z off bs₀ bs = true)
    (hx : ∀ z : Fin Z, Mat l ta enc a wa lda (Tensor.unstack X z) (shift bs₀ (off z)))
    (hy : ∀ z : Fin Z, Mat l tb encB b wb ldb (Tensor.unstack Y z) (shift bs₀ (off z)))
    (z : Fin Z) :
    Mat l t' enc'' c w' ldc (Tensor.unstack (Tensor.map h (Tensor.matmulCommonBatch (batch := [Z])
      (Tensor.map u X) (Tensor.map v Y))) z) (shift bs (off z)) := by
  intro i j
  rw [Tensor.unstack_map, unstack_matmulCommonBatch, Tensor.unstack_map, Tensor.unstack_map]
  simp only [Tensor.get2_map, Tensor.get2_matmul]
  exact gemm2At_cell (g := fun _ s p q => s + u p * v q) (h := fun _ _ => h) 0 hop
    (fun _ _ => hfin) (hx z) (fun k j => hy z k j)
    (List.all_eq_true.mp hg z (List.mem_range.mpr z.isLt)) i j

/-- **The batched spec gives TorchLean's batched product**, for every layout, types, maps,
widening `u : α → β` into an accumulator type with `+`, `*` and `0`, narrowing `h : β → γ`, value
step taking `enc' s`, `enc p`, `enc q` to `enc' (s + u p * u q)`, final map taking `enc' s` to
`enc'' (h s)` (at every batch and coordinate), blocks, widths, sizes, strides, batch count `Z`,
offsets and tensors `X : Tensor α [Z, M, N]`, `Y : Tensor α [Z, N, P]`:
`Spec.bmmAt ... false step (fun _ _ _ => fin) (enc' 0) Z off bs₀ bs` and the views
`shift bs₀ (off z)` holding slice `z` of `X` at stride `lda` and of `Y` at stride `ldb` give, at
every batch `z < Z`, the view `shift bs (off z)` holding slice `z` of
`Tensor.map h (Tensor.matmulCommonBatch (batch := [Z]) (Tensor.map u X) (Tensor.map u Y))` at
stride `ldc` (`holds_bmm2` at one type, width and map). -/
theorem holds_bmm [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc Z : Nat}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {off : Nat → Nat → Nat}
    {u : α → β} {h : β → γ} {X : Tensor α [Z, M, N]} {Y : Tensor α [Z, N, P]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hg : bmmAt l t t' a b c w w' M N P lda ldb ldc false step (fun _ _ _ => fin) (enc' 0) Z off
      bs₀ bs = true)
    (hx : ∀ z : Fin Z, Mat l t enc a w lda (Tensor.unstack X z) (shift bs₀ (off z)))
    (hy : ∀ z : Fin Z, Mat l t enc b w ldb (Tensor.unstack Y z) (shift bs₀ (off z)))
    (z : Fin Z) :
    Mat l t' enc'' c w' ldc (Tensor.unstack (Tensor.map h (Tensor.matmulCommonBatch (batch := [Z])
      (Tensor.map u X) (Tensor.map u Y))) z) (shift bs (off z)) :=
  holds_bmm2 hop hfin hg hx hy z

/-- **The batched spec against transposed right factors gives TorchLean's batched product with
the transposes**, for every layout, types, maps, widening `u` into an accumulator type with `+`,
`*` and `0`, narrowing `h`, value step taking `enc' s`, `enc p`, `enc q` to
`enc' (s + u p * u q)`, final map taking `enc' s` to `enc'' (h s)`, blocks, widths, sizes,
strides, batch count `Z`, offsets and tensors `X : Tensor α [Z, M, N]`, `W : Tensor α [Z, P, N]`:
`Spec.bmmAt ... true step (fun _ _ _ => fin) (enc' 0) Z off bs₀ bs` and the views
`shift bs₀ (off z)` holding slice `z` of `X` at stride `lda` and of `W` at stride `ldb` give, at
every batch `z < Z`, the view `shift bs (off z)` holding
`Tensor.map h (Tensor.matmul (Tensor.map u xz) (Tensor.map u wzᵀ))` at stride `ldc`, `xz` and
`wz` the slices and `wzᵀ` TorchLean's `Tensor.permute wz (Shape.adjacentSwap [P, N] 0) [N, P]`
(row `i` of `xz` against row `j` of `wz`, the attention scores `Q Kᵀ`; `holds_bmmAt` at
`Spec.mat_transpose`). -/
theorem holds_bmmT [Add β] [Mul β] [Zero β] {a b c w w' M N P lda ldb ldc Z : Nat}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {off : Nat → Nat → Nat}
    {u : α → β} {h : β → γ} {X : Tensor α [Z, M, N]} {W : Tensor α [Z, P, N]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hg : bmmAt l t t' a b c w w' M N P lda ldb ldc true step (fun _ _ _ => fin) (enc' 0) Z off
      bs₀ bs = true)
    (hx : ∀ z : Fin Z, Mat l t enc a w lda (Tensor.unstack X z) (shift bs₀ (off z)))
    (hw : ∀ z : Fin Z, Mat l t enc b w ldb (Tensor.unstack W z) (shift bs₀ (off z)))
    (z : Fin Z) :
    Mat l t' enc'' c w' ldc (Tensor.map h (Tensor.matmul (Tensor.map u (Tensor.unstack X z))
      (Tensor.map u (Tensor.permute (Tensor.unstack W z) (Shape.adjacentSwap [P, N] 0) [N, P]))))
      (shift bs (off z)) :=
  holds_bmmAt (h := fun _ _ _ => h) (x := fun z => Tensor.unstack X z)
    (y := fun z => Tensor.permute (Tensor.unstack W z) (Shape.adjacentSwap [P, N] 0) [N, P])
    (T := fun z => Tensor.map h (Tensor.matmul (Tensor.map u (Tensor.unstack X z))
      (Tensor.map u (Tensor.permute (Tensor.unstack W z) (Shape.adjacentSwap [P, N] 0) [N, P]))))
    hop (fun _ _ _ => hfin) (fun _ _ _ => Tensor.get2_map ..) hg hx
    (fun z => mat_transpose (hw z)) z

end Spec

end MojoProof.Sem
