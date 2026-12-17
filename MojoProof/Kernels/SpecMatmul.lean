import MojoProof.Kernels.SpecTorch
import MojoProof.Sem.Matmul

/-!
# The matmul and gemv spec against TorchLean

A matrix product kernel stores in cell `i * P + j` of its destination the left fold, over the
inner index `k = 0, 1, ..., N - 1`, of one step taking the accumulator and the factors
`A[i * N + k]` and `B[k * P + j]` of two row-major sources. This module states that as a
decidable spec of the blocks a run starts with (the sources, `bs₀`) and ends with (the
destination, `bs`), with the step a parameter, and proves what it gives at every shape:

* `MojoProof.Sem.Spec.dotCells l t a b w pa pb step init bs₀ k`: the value fold of `step` from
  `init` over `k` steps, step `r` reading cell `pa r` of block `a` and cell `pb r` of block `b`
  (`w` bytes, decoded at `t`) and giving `step r acc u v` (`none` where a cell reads none or the
  step gives none);
* `Spec.matmulAt l t t' a b c w w' M N P pb step init bs₀ bs`: every cell `q < M * P` of `w'`
  bytes of block `c` in `bs` reads at `t'` the fold `dotCells` over `N` steps at
  `pa r = q / P * N + r` and `pb r (q % P)`; `Spec.matmul` is it at `pb k j = k * P + j` (an
  `N × P` row-major right factor; the matrix-vector product is it at `P = 1`) and `Spec.matmulT`
  at `pb k j = j * N + k` (a `P × N` row-major right factor read transposed, the layout `x Wᵀ` of
  a linear layer);
* `Spec.lift3 dec enc g`: the value step of an element step `g : Nat → α → α → α → α` (step
  index, accumulator, factors), `Spec.lift3_enc` its side condition at encoded values;
* `Spec.dotCells_eq`, `Spec.matmul_cell`: when the step takes `enc' s`, `enc a`, `enc b` to
  `enc' (g r s a b)` and the sources read `enc (X i k)` at cell `i * N + k` and `enc (Y k j)` at
  cell `pb k j`, cell `i * P + j` reads `enc'` of
  `(List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b`, for every element types,
  codecs, step, start, sizes and blocks.

Against TorchLean (whose `Tensor.matmul A B` entry `(i, j)` is
`(List.finRange n).foldl (fun s k => s + get2 A i k * get2 B k j) 0`, `Tensor.get2_matmul`; no
product is defined again here):

* `Spec.holds_matmul`: at a step that is `s + a * b` on encoded values from `enc' 0`, for every
  type with `+`, `*` and `0`, sources holding `x : Tensor α [M, N]` and `y : Tensor α [N, P]` in
  `bs₀` give a destination holding TorchLean's `Tensor.matmul x y` in `bs`; `Spec.holds_matvec`:
  at `P = 1` and `v : Tensor α [N]`, TorchLean's `Tensor.matmul x v`; `Spec.holds_matmulT`: at
  `Spec.matmulT` and `z : Tensor α [P, N]`, TorchLean's `Tensor.matmul x zᵀ`, `zᵀ` its
  `Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]` (`Spec.holds_get2T`). Over `ℝ` (or any
  semiring) this is the exact product, the Mathlib matrix product under TorchLean's
  `Tensor.matrixEquiv_matmul`; over FloatLib's `Model fmt`, whose `+`, `*` and `0` are `Model.add`,
  `Model.mul` and `+0`, it is the bit-exact fold with the contraction off: every product
  rounded, then every add.
* `Spec.dotLoop_ofFn`, `Spec.matmul_error`: at every position map `pb` of the right factor
  (`Spec.holds_get2` gives its reading at `Spec.matmul`, `Spec.holds_get2T` at `Spec.matmulT`) and
  the step `Spec.dotStepVal f c o` (FloatLib's
  `dotStep c` at the oracle numbers `o k` of step `k`: with `c` set, each add may be fused with
  its product as the oracle chooses, the relation of `contract`, MojoProof/Sem/FloatRel.lean)
  from `+0`, cell `i * P + j` reads the loop word `dotLoop c o (+0) (matmulPairs x y i j)`, and
  when that word is finite it is within `dotBound f.fmt N T` of entry `(i, j)` of TorchLean's
  real `Tensor.matmul` of the real values (`matmul_cell_error`, MojoProof/Sem/Matmul.lean, from
  FloatLib's rounding bounds; nothing is re-proved here), `T` the sum of the absolute products.

The transfers, each a corollary of `Kernel.Sound.imp` for every program, kernel, launch,
arguments, memory, admission and `bs₀`: `Kernel.Sound.matmul` (a kernel sound for `Spec.matmul`
at an exact step is sound for "whenever the sources hold `x` and `y` in `bs₀`, the destination
holds `Tensor.matmul x y`"), `Kernel.Sound.matmulT` (the same at `Spec.matmulT` for
`Tensor.matmul x zᵀ`), `Kernel.Sound.matvec` (the same at `P = 1` for a vector) and
`Kernel.Sound.matmulError` (at `Spec.dotStepVal`, every cell reads the loop word, within
`dotBound` of the real product when finite).

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. The theorems here are for every program and shape; the tests
(MojoProofTest/SpecMatmul.lean) are the spec at hand memories of one `[2, 3]` by `[3, 2]` shape.
Nothing here is trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean FloatLib FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange

namespace Spec

/-- **The value fold of a two-source dot product**, for every layout `l`, type `t`, blocks `a`,
`b`, width `w`, position maps `pa`, `pb`, step `step`, start `init`, blocks `bs₀` and count `k`:
from `init`, step `r < k` reads cell `pa r` of block `a` and cell `pb r` of block `b` of `w` bytes
of `bs₀`, each decoded at `t`, and gives `step r acc u v` (`none` where a cell reads none or a
step gives none). -/
def dotCells (l : Layout) (t : Ty) (a b w : Nat) (pa pb : Nat → Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ : Nat → Option Block) :
    Nat → Option Val
  | 0 => some init
  | k + 1 => (dotCells l t a b w pa pb step init bs₀ k).bind fun acc =>
      ((cell bs₀ a w (pa k)).bind (l.decode t)).bind fun u =>
        ((cell bs₀ b w (pb k)).bind (l.decode t)).bind (step k acc u)

/-- **The matmul spec at a position map of the right factor**, for every layout `l`, types `t`,
`t'`, blocks `a`, `b`, `c`, widths `w`, `w'`, sizes `M`, `N`, `P`, map `pb`, step, start and blocks
`bs₀`, `bs`: every cell `q < M * P` of `w'` bytes of block `c` of `bs` decodes at `t'` to the fold
`dotCells` over `N` steps at the row-major positions `q / P * N + r` of the `M × N` source `a` and
`pb r (q % P)` of the source `b` (false where that fold is none). -/
def matmulAt (l : Layout) (t t' : Ty) (a b c w w' M N P : Nat) (pb : Nat → Nat → Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) :
    Bool :=
  (List.range (M * P)).all fun q =>
    match dotCells l t a b w (fun r => q / P * N + r) (fun r => pb r (q % P)) step init bs₀ N with
    | some v => decide ((cell bs c w' q).bind (l.decode t') = some v)
    | none => false

/-- **The matmul spec**, `matmulAt` with the right factor an `N × P` row-major matrix (entry
`(k, j)` at `k * P + j`), for every layout, types, blocks, widths, sizes, step, start and blocks.
The matrix-vector product (gemv) is it at `P = 1`. -/
def matmul (l : Layout) (t t' : Ty) (a b c w w' M N P : Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) :
    Bool :=
  matmulAt l t t' a b c w w' M N P (fun k j => k * P + j) step init bs₀ bs

/-- **The matmul spec against a transposed right factor**, `matmulAt` with the right factor read
from a `P × N` row-major matrix (entry `(k, j)` at `j * N + k`, row `j` against row `i` of `a`),
for every layout, types, blocks, widths, sizes, step, start and blocks. -/
def matmulT (l : Layout) (t t' : Ty) (a b c w w' M N P : Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) :
    Bool :=
  matmulAt l t t' a b c w w' M N P (fun k j => j * N + k) step init bs₀ bs

/-- The value step of an element step `g` (step index, accumulator, two factors), for every
reading `dec` and writing `enc`: `g k` of the three elements `dec` reads, written by `enc`. -/
def lift3 {α : Type} (dec : Val → Option α) (enc : α → Val) (g : Nat → α → α → α → α) (k : Nat)
    (s u v : Val) : Option Val :=
  (dec s).bind fun x => (dec u).bind fun y => (dec v).map fun z => enc (g k x y z)

/-- `lift3` at encoded elements is the encoded result, for every reading `dec` that reads
`enc a` back as `a`, every element step, index and elements. -/
theorem lift3_enc {α : Type} {dec : Val → Option α} {enc : α → Val} {g : Nat → α → α → α → α}
    (hd : ∀ a, dec (enc a) = some a) (k : Nat) (x y z : α) :
    lift3 dec enc g k (enc x) (enc y) (enc z) = some (enc (g k x y z)) := by
  rw [lift3, hd, Option.bind_some, hd, Option.bind_some, hd, Option.map_some]

/-- The value step of a float matmul loop, for every float type `f`, `contract` flag `c` and
oracle sequence `o`: step `k` is FloatLib's `dotStep c` of the accumulator and the factors at the
oracle numbers `o k` (`Spec.lift3` at `Val.float? f`, `Val.ofFloat f`). -/
def dotStepVal (f : FloatTy) (c : Bool) (o : Nat → Nat × Nat) :
    Nat → Val → Val → Val → Option Val :=
  lift3 (Val.float? f) (Val.ofFloat f) fun k s a b => dotStep c s (a, b) (o k)

variable {α β : Type} [Storage α] {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {bs₀ bs : Nat → Option Block}

omit [Storage α] in
/-- **The value fold is the fold of the read factors**, for every layout, type, maps `enc`,
`enc'`, blocks `a`, `b`, width `w`, position maps `pa`, `pb`, element step `g` whose value step
`step` takes `enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`, bound `K`, factors `X`, `Y` read at
`pa r`, `pb r` for every `r < K`, start `b₀` and count `k ≤ K`: `dotCells` over `k` steps is
`enc'` of `Fin.foldl k` of `g` from `b₀` over the factors. -/
theorem dotCells_eq {a b w : Nat} {pa pb : Nat → Nat} {step : Nat → Val → Val → Val → Option Val}
    {g : Nat → β → α → α → β} {K : Nat} {X Y : Fin K → α}
    (hop : ∀ r s x y, step r (enc' s) (enc x) (enc y) = some (enc' (g r s x y)))
    (hX : ∀ r (hr : r < K), (cell bs₀ a w (pa r)).bind (l.decode t) = some (enc (X ⟨r, hr⟩)))
    (hY : ∀ r (hr : r < K), (cell bs₀ b w (pb r)).bind (l.decode t) = some (enc (Y ⟨r, hr⟩)))
    (b₀ : β) :
    ∀ (k : Nat) (hk : k ≤ K), dotCells l t a b w pa pb step (enc' b₀) bs₀ k =
      some (enc' (Fin.foldl k (fun s (r : Fin k) =>
        g r s (X (Fin.castLE hk r)) (Y (Fin.castLE hk r))) b₀))
  | 0, _ => by rw [dotCells, Fin.foldl_zero]
  | k + 1, hk => by
    rw [dotCells, dotCells_eq hop hX hY b₀ k (Nat.le_of_succ_le hk), Option.bind_some,
      hX k hk, Option.bind_some, hY k hk, Option.bind_some, hop, Fin.foldl_succ_last]
    rfl

omit [Storage α] in
/-- **A cell of the matmul spec is the fold of its row and column**, for every layout, types `t`,
`t'`, maps `enc`, `enc'`, blocks `a`, `b`, `c`, widths `w`, `w'`, sizes `M`, `N`, `P`, position map
`pb`, element step `g` whose value step takes `enc' s`, `enc x`, `enc y` to `enc' (g r s x y)`,
start `b₀`, factors `X : Fin M → Fin N → α` read at the cells `i * N + k` of `a` and
`Y : Fin N → Fin P → α` at the cells `pb k j` of `b` in `bs₀`, and indices `i`, `j`:
`Spec.matmulAt` gives a destination cell `i * P + j` reading
`enc' ((List.finRange N).foldl (fun s k => g k s (X i k) (Y k j)) b₀)` in `bs`. -/
theorem matmul_cell {a b c w w' M N P : Nat} {pb : Nat → Nat → Nat}
    {step : Nat → Val → Val → Val → Option Val}
    {g : Nat → β → α → α → β} {X : Fin M → Fin N → α} {Y : Fin N → Fin P → α} (b₀ : β)
    (hop : ∀ r s x y, step r (enc' s) (enc x) (enc y) = some (enc' (g r s x y)))
    (hX : ∀ (i : Fin M) (k : Fin N),
      (cell bs₀ a w (i * N + k)).bind (l.decode t) = some (enc (X i k)))
    (hY : ∀ (k : Fin N) (j : Fin P),
      (cell bs₀ b w (pb k j)).bind (l.decode t) = some (enc (Y k j)))
    (hg : matmulAt l t t' a b c w w' M N P pb step (enc' b₀) bs₀ bs = true) (i : Fin M)
    (j : Fin P) :
    (cell bs c w' (i * P + j)).bind (l.decode t') =
      some (enc' ((List.finRange N).foldl (fun s (k : Fin N) => g k s (X i k) (Y k j)) b₀)) := by
  have hP : 0 < P := Nat.lt_of_le_of_lt (Nat.zero_le _) j.isLt
  have hq : (i : Nat) * P + j < M * P := by
    have : ((i : Nat) + 1) * P ≤ M * P := Nat.mul_le_mul_right _ i.isLt
    rw [Nat.add_mul, Nat.one_mul] at this
    omega
  have hd : ((i : Nat) * P + j) / P = i := by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hP, Nat.div_eq_of_lt j.isLt, Nat.zero_add]
  have hm : ((i : Nat) * P + j) % P = j := by
    rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt j.isLt]
  have h := List.all_eq_true.1 hg _ (List.mem_range.2 hq)
  simp only [hd, hm] at h
  rw [dotCells_eq (K := N) (X := X i) (Y := fun k => Y k j) hop (fun r hr => hX i ⟨r, hr⟩)
    (fun r hr => hY ⟨r, hr⟩ j) b₀ N (Nat.le_refl _)] at h
  rw [← Fin.foldl_eq_finRange_foldl]
  exact of_decide_eq_true h

/-- Entry `(i, k)` of an `M × N` shape is at row-major position `i * N + k`, for all sizes and
indices. -/
theorem equivFin_two {M N : Nat} (i : Fin M) (k : Fin N) :
    (Shape.Coord.equivFin [M, N] (i, k, PUnit.unit) : Nat) = i * N + k := by
  have h1 := Shape.Coord.linearize_cons_val (n := M) (s := [N]) i (k, PUnit.unit)
  have h2 := Shape.Coord.val_linearize_vector (n := N) k
  rw [Shape.Coord.equivFin_apply]
  erw [h1, h2]
  simp [Shape.size, Nat.mul_comm, Nat.add_comm]

/-- Entry `k` of a length-`N` shape is at row-major position `k`, for every length and index. -/
theorem equivFin_one {N : Nat} (k : Fin N) :
    (Shape.Coord.equivFin [N] (k, PUnit.unit) : Nat) = k := by
  rw [Shape.Coord.equivFin_apply, Shape.Coord.val_linearize_vector]

/-- The sources' reading for `matmul_cell` from `Holds` of a matrix, for every layout, type, map,
block, width, sizes, tensor `x : Tensor α [M, N]` and blocks: cell `i * N + k` reads
`enc (get2 x i k)`. -/
theorem holds_get2 {a w M N : Nat} {x : Tensor α [M, N]}
    (hx : Holds l t enc a w (Shape.size [M, N]) x bs₀) (i : Fin M) (k : Fin N) :
    (cell bs₀ a w (i * N + k)).bind (l.decode t) = some (enc (Tensor.get2 x i k)) := by
  have h := hx (i, k, PUnit.unit) (Fin.isLt _)
  rwa [equivFin_two, ← Tensor.get2_eq_apply] at h

/-- The right factor's reading for `matmul_cell` at `Spec.matmulT` from `Holds` of a `P × N`
matrix, for every layout, type, map, block, width, sizes, tensor `z : Tensor α [P, N]` and blocks:
cell `j * N + k` reads entry `(k, j)` of TorchLean's transpose
`Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]` (`Tensor.get2_permute_adjacentSwap`). -/
theorem holds_get2T {b w P N : Nat} {z : Tensor α [P, N]}
    (hz : Holds l t enc b w (Shape.size [P, N]) z bs₀) (k : Fin N) (j : Fin P) :
    (cell bs₀ b w (j * N + k)).bind (l.decode t) =
      some (enc (Tensor.get2 (Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]) k j)) := by
  rw [Tensor.get2_permute_adjacentSwap]
  exact holds_get2 hz j k

/-- **The matmul spec at an exact step gives TorchLean's `Tensor.matmul`**, for every layout,
types `t`, `t'`, maps `enc`, `enc'` of one element type with `+`, `*` and `0`, value step taking
`enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N`, `P` and tensors
`x : Tensor α [M, N]`, `y : Tensor α [N, P]`: `Spec.matmul ... (enc' 0) bs₀ bs` and sources
holding `x` and `y` in `bs₀` give a destination holding `Tensor.matmul x y` in `bs`. Over `ℝ` the
exact product; over FloatLib's `Model fmt` the fold rounding every product and every add. -/
theorem holds_matmul [Add α] [Mul α] [Zero α] {enc' : α → Val} {a b c w w' M N P : Nat}
    {step : Nat → Val → Val → Val → Option Val} {x : Tensor α [M, N]} {y : Tensor α [N, P]}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (hg : matmul l t t' a b c w w' M N P step (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc a w (Shape.size [M, N]) x bs₀)
    (hy : Holds l t enc b w (Shape.size [N, P]) y bs₀) :
    Holds l t' enc' c w' (Shape.size [M, P]) (Tensor.matmul x y : Tensor α [M, P]) bs := by
  rintro ⟨i, j, ⟨⟩⟩ -
  rw [equivFin_two, ← Tensor.get2_eq_apply, Tensor.get2_matmul]
  exact matmul_cell (g := fun _ s u v => s + u * v) 0 hop (holds_get2 hx) (holds_get2 hy) hg i j

/-- **The matmul spec against a transposed right factor gives TorchLean's `Tensor.matmul` with
its transpose**, for every layout, types, maps of one element type with `+`, `*` and `0`, value
step taking `enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N`, `P`
and tensors `x : Tensor α [M, N]`, `z : Tensor α [P, N]`: `Spec.matmulT ... (enc' 0) bs₀ bs` and
sources holding `x` and `z` in `bs₀` give a destination holding `Tensor.matmul x zᵀ` in `bs`,
`zᵀ` TorchLean's `Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]` (row `i` of `x` against
row `j` of `z`, as a linear layer `x Wᵀ`). -/
theorem holds_matmulT [Add α] [Mul α] [Zero α] {enc' : α → Val} {a b c w w' M N P : Nat}
    {step : Nat → Val → Val → Val → Option Val} {x : Tensor α [M, N]} {z : Tensor α [P, N]}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (hg : matmulT l t t' a b c w w' M N P step (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc a w (Shape.size [M, N]) x bs₀)
    (hz : Holds l t enc b w (Shape.size [P, N]) z bs₀) :
    Holds l t' enc' c w' (Shape.size [M, P])
      (Tensor.matmul x (Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]) :
        Tensor α [M, P]) bs := by
  rintro ⟨i, j, ⟨⟩⟩ -
  rw [equivFin_two, ← Tensor.get2_eq_apply, Tensor.get2_matmul]
  exact matmul_cell (g := fun _ s u v => s + u * v) 0 hop (holds_get2 hx) (holds_get2T hz) hg i j

/-- **The matmul spec at `P = 1` and an exact step gives TorchLean's matrix-vector
`Tensor.matmul`**, for every layout, types, maps of one element type with `+`, `*` and `0`, value
step taking `enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N` and
tensors `x : Tensor α [M, N]`, `v : Tensor α [N]`: `Spec.matmul ... M N 1 ... (enc' 0) bs₀ bs`
and sources holding `x` and `v` in `bs₀` give a destination holding `Tensor.matmul x v` (gemv)
in `bs`. -/
theorem holds_matvec [Add α] [Mul α] [Zero α] {enc' : α → Val} {a b c w w' M N : Nat}
    {step : Nat → Val → Val → Val → Option Val} {x : Tensor α [M, N]} {v : Tensor α [N]}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (hg : matmul l t t' a b c w w' M N 1 step (enc' 0) bs₀ bs = true)
    (hx : Holds l t enc a w (Shape.size [M, N]) x bs₀)
    (hv : Holds l t enc b w (Shape.size [N]) v bs₀) :
    Holds l t' enc' c w' (Shape.size [M]) (Tensor.matmul x v : Tensor α [M]) bs := by
  rintro ⟨i, ⟨⟩⟩ -
  have hY : ∀ (k : Fin N) (j : Fin 1), (cell bs₀ b w (k * 1 + j)).bind (l.decode t) =
      some (enc (v.getScalar k)) := fun k j => by
    have h := hv (k, PUnit.unit) (Fin.isLt _)
    rw [equivFin_one] at h
    rw [Fin.fin_one_eq_zero j, Fin.val_zero, Nat.mul_one, Nat.add_zero, h]
    rfl
  have h := matmul_cell (g := fun _ s u v => s + u * v) (Y := fun k _ => v.getScalar k) 0 hop
    (holds_get2 hx) hY hg i 0
  rw [Fin.val_zero, Nat.mul_one, Nat.add_zero] at h
  rw [equivFin_one, Tensor.matmul_matrixVector_apply]
  exact h

/-- The loop `dotLoop` over the pairs `List.ofFn F` is the left fold of `dotStep` over the
indices, for every format, flag `c`, oracle sequence `o`, length `n`, pairs `F` and start
`acc`: step `k` is `dotStep c` at pair `F k` and oracle numbers `o k`. -/
theorem dotLoop_ofFn {fmt : FloatFormat} (c : Bool) :
    ∀ {n : Nat} (o : Nat → Nat × Nat) (acc : Model fmt) (F : Fin n → Model fmt × Model fmt),
      dotLoop c o acc (List.ofFn F) =
        (List.finRange n).foldl (fun s k => dotStep c s (F k) (o k)) acc
  | 0, _, _, _ => rfl
  | n + 1, o, acc, F => by
    rw [List.ofFn_succ, dotLoop, dotLoop_ofFn c (n := n), List.finRange_succ, List.foldl_cons,
      List.foldl_map]
    rfl

/-- **The float matmul spec with the contraction on or off is within `dotBound` of TorchLean's
real product**, for every layout, float type `f` of an IEEE format, destination type `t'`,
`contract` flag `c`, oracle sequence `o` (each add fused with its product or not, as `o`
chooses), blocks, widths, sizes, position map `pb` and tensors `x : Tensor (Model f.fmt) [M, N]`
the source `a` holds in `bs₀` and `y : Tensor (Model f.fmt) [N, P]` whose entry `(k, j)` cell
`pb k j` of `b` reads there (`holds_get2` at `Spec.matmul`, `holds_get2T` at `Spec.matmulT`):
`Spec.matmulAt` at `dotStepVal f c o` from `+0` gives, at every `i`, `j`, a destination cell
`i * P + j` reading the loop word
`r = dotLoop c o (+0) (matmulPairs x y i j)`, and when `r` is finite,
`|r - get2 (Tensor.matmul x' y') i j| ≤ dotBound f.fmt N T` with `x'`, `y'` the real values
(`Tensor.map Model.toReal`) and `T` the sum of the absolute real products (`matmul_cell_error`). -/
theorem matmul_error {f : FloatTy} (hfmt : f.fmt.isIEEE = true) (c : Bool) (o : Nat → Nat × Nat)
    {a b d w w' M N P : Nat} {pb : Nat → Nat → Nat} {x : Tensor (Model f.fmt) [M, N]}
    {y : Tensor (Model f.fmt) [N, P]}
    (hg : matmulAt l (.fp f) t' a b d w w' M N P pb (dotStepVal f c o)
      (Val.ofFloat f (Model.zero f.fmt false)) bs₀ bs = true)
    (hx : Holds l (.fp f) (Val.ofFloat f) a w (Shape.size [M, N]) x bs₀)
    (hy : ∀ (k : Fin N) (j : Fin P), (cell bs₀ b w (pb k j)).bind (l.decode (.fp f)) =
      some (Val.ofFloat f (Tensor.get2 y k j))) (i : Fin M) (j : Fin P) :
    (cell bs d w' (i * P + j)).bind (l.decode t') =
        some (Val.ofFloat f (dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j))) ∧
      ((dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j)).isFinite = true →
        |(dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j)).toReal -
            Tensor.get2 (Tensor.matmul (Tensor.map Model.toReal x)
              (Tensor.map Model.toReal y) : Tensor ℝ [M, P]) i j| ≤
          dotBound f.fmt N
            ((matmulPairs x y i j).map fun ab => |ab.1.toReal * ab.2.toReal|).sum) := by
  refine ⟨?_, matmul_cell_error hfmt c o x y i j⟩
  rw [matmulPairs, dotLoop_ofFn]
  exact matmul_cell (g := fun k s u v => dotStep c s (u, v) (o k)) _
    (lift3_enc (Val.float?_ofFloat f)) (holds_get2 hx) hy hg i j

end Spec

variable {α : Type} [Storage α] {prog : Program} {fn : Func} {L : Launch}
  {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the matmul spec at an exact step is sound for TorchLean's
`Tensor.matmul`**, for every program, kernel, launch, arguments, memory, admission, layout `l`,
types `t`, `t'`, maps `enc`, `enc'` of one element type with `+`, `*` and `0`, value step `step`
taking `enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N`, `P` and
blocks `bs₀`: `Kernel.Sound` at `Spec.matmul l t t' a b c w w' M N P step (enc' 0) bs₀` gives it at
"whenever the sources hold `x : Tensor α [M, N]` and `y : Tensor α [N, P]` in `bs₀`, the
destination holds `Tensor.matmul x y`" (`Spec.holds_matmul`). -/
theorem Kernel.Sound.matmul [Add α] [Mul α] [Zero α] {a b c w w' M N P : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc enc' : α → Val)
    {step : Nat → Val → Val → Val → Option Val}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.matmul l t t' a b c w w' M N P step (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => ∀ (x : Tensor α [M, N]) (y : Tensor α [N, P]),
        Spec.Holds l t enc a w (Shape.size [M, N]) x bs₀ →
        Spec.Holds l t enc b w (Shape.size [N, P]) y bs₀ →
        Spec.Holds l t' enc' c w' (Shape.size [M, P]) (Tensor.matmul x y : Tensor α [M, P]) bs) :=
  h.imp fun _ hb _ _ hx hy => Spec.holds_matmul hop hb hx hy

/-- **A kernel sound for the matmul spec against a transposed right factor is sound for
TorchLean's `Tensor.matmul` with its transpose**, for every program, kernel, launch, arguments,
memory, admission, layout, types, maps of one element type with `+`, `*` and `0`, value step
taking `enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N`, `P` and
blocks `bs₀`: `Kernel.Sound` at `Spec.matmulT ... (enc' 0) bs₀` gives it at "whenever the sources
hold `x : Tensor α [M, N]` and `z : Tensor α [P, N]` in `bs₀`, the destination holds
`Tensor.matmul x zᵀ`" (`Spec.holds_matmulT`). -/
theorem Kernel.Sound.matmulT [Add α] [Mul α] [Zero α] {a b c w w' M N P : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc enc' : α → Val)
    {step : Nat → Val → Val → Val → Option Val}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.matmulT l t t' a b c w w' M N P step (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => ∀ (x : Tensor α [M, N]) (z : Tensor α [P, N]),
        Spec.Holds l t enc a w (Shape.size [M, N]) x bs₀ →
        Spec.Holds l t enc b w (Shape.size [P, N]) z bs₀ →
        Spec.Holds l t' enc' c w' (Shape.size [M, P])
          (Tensor.matmul x (Tensor.permute z (Shape.adjacentSwap [P, N] 0) [N, P]) :
            Tensor α [M, P]) bs) :=
  h.imp fun _ hb _ _ hx hz => Spec.holds_matmulT hop hb hx hz

/-- **A kernel sound for the matmul spec at `P = 1` and an exact step is sound for TorchLean's
matrix-vector `Tensor.matmul`** (gemv), for every program, kernel, launch, arguments, memory,
admission, layout, types, maps of one element type with `+`, `*` and `0`, value step taking
`enc' s`, `enc x`, `enc y` to `enc' (s + x * y)`, blocks, widths, sizes `M`, `N` and blocks
`bs₀`: the destination holds `Tensor.matmul x v` whenever the sources hold `x : Tensor α [M, N]`
and `v : Tensor α [N]` in `bs₀` (`Spec.holds_matvec`). -/
theorem Kernel.Sound.matvec [Add α] [Mul α] [Zero α] {a b c w w' M N : Nat}
    {bs₀ : Nat → Option Block} (l : Layout) (t t' : Ty) (enc enc' : α → Val)
    {step : Nat → Val → Val → Val → Option Val}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (enc v) = some (enc' (s + u * v)))
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.matmul l t t' a b c w w' M N 1 step (enc' 0) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => ∀ (x : Tensor α [M, N]) (v : Tensor α [N]),
        Spec.Holds l t enc a w (Shape.size [M, N]) x bs₀ →
        Spec.Holds l t enc b w (Shape.size [N]) v bs₀ →
        Spec.Holds l t' enc' c w' (Shape.size [M]) (Tensor.matmul x v : Tensor α [M]) bs) :=
  h.imp fun _ hb _ _ hx hv => Spec.holds_matvec hop hb hx hv

/-- **A kernel sound for the float matmul spec is within `dotBound` of TorchLean's real
product**, for every program, kernel, launch, arguments, memory, admission, layout, float type
`f` of an IEEE format, destination type `t'`, `contract` flag `c`, oracle sequence `o`, blocks,
widths, sizes and blocks `bs₀`: `Kernel.Sound` at `Spec.matmul` with the step `dotStepVal f c o`
from `+0` gives it at "whenever the sources hold `x`, `y` in `bs₀`, every destination cell
`i * P + j` reads the loop word `r` over `matmulPairs x y i j`, and `r`, when finite, is within
`dotBound f.fmt N T` of entry `(i, j)` of TorchLean's real `Tensor.matmul`"
(`Spec.matmul_error`). -/
theorem Kernel.Sound.matmulError {a b d w w' M N P : Nat} {bs₀ : Nat → Option Block}
    (l : Layout) {f : FloatTy} (t' : Ty) (hfmt : f.fmt.isIEEE = true) (c : Bool)
    (o : Nat → Nat × Nat)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.matmul l (.fp f) t' a b d w w' M N P (Spec.dotStepVal f c o)
        (Val.ofFloat f (Model.zero f.fmt false)) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => ∀ (x : Tensor (Model f.fmt) [M, N]) (y : Tensor (Model f.fmt) [N, P]),
        Spec.Holds l (.fp f) (Val.ofFloat f) a w (Shape.size [M, N]) x bs₀ →
        Spec.Holds l (.fp f) (Val.ofFloat f) b w (Shape.size [N, P]) y bs₀ →
        ∀ (i : Fin M) (j : Fin P),
          (Spec.cell bs d w' (i * P + j)).bind (l.decode t') =
              some (Val.ofFloat f (dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j))) ∧
            ((dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j)).isFinite = true →
              |(dotLoop c o (Model.zero f.fmt false) (matmulPairs x y i j)).toReal -
                  Tensor.get2 (Tensor.matmul (Tensor.map Model.toReal x)
                    (Tensor.map Model.toReal y) : Tensor ℝ [M, P]) i j| ≤
                dotBound f.fmt N
                  ((matmulPairs x y i j).map fun ab => |ab.1.toReal * ab.2.toReal|).sum)) :=
  h.imp fun _ hb _ _ hx hy i j => Spec.matmul_error hfmt c o hb hx (Spec.holds_get2 hy) i j

end MojoProof.Sem
