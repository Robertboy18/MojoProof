import MojoProof.Kernels.SpecGemm
import MojoProof.Sem.WarpDot

/-!
# The warp's matrix-vector product (gemv) against TorchLean

A gemv kernel (gemv_kernel, gemv_kernel_vector) runs one warp per row `i` of the `M × N` matrix
`A`: lane `ln` of `2 ^ k` lanes (a warp is `k = 5`) folds, from `0`, the products
`A[i * lda + c] * x[c]` of the columns `c = 2 ^ k * j + ln` below `N`, in the order of `j`, each
factor widened (`fpext`) to the accumulator's type first; the `k` butterfly shuffle rounds at
the offsets `2 ^ (k - 1), ..., 2, 1` (`bflyOffsets k`) add the lanes' sums, each lane its own
first, and lane 0 stores the result narrowed (`fptrunc`) at `y[i]`
(tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll). The
vector variant holds `2 ^ v` accumulators per lane (a `<4 x float>` or `<8 x float>`), element
`e` of lane `ln` folding the columns `2 ^ (k + v) * j + 2 ^ v * ln + e`, and adds them in the
thread first, by the halves `2 ^ (v - 1), ..., 2, 1` (the `4 → 2 → 1` tree of `vector.extract`
and `fadd`), before the shuffle rounds. Both are one spec: `2 ^ (k + v)` virtual lanes
`q = 2 ^ v * ln + e`, virtual lane `q` folding the columns `≡ q (mod 2 ^ (k + v))`, and the rounds
at the offsets `gemvOffsets k v`, `bflyOffsets v` then `2 ^ v` times `bflyOffsets k`.

* `Spec.gemvOffsets k v`: those offsets; `Spec.gemvOffsets_perm`: they are a permutation of
  `1, 2, ..., 2 ^ (k + v - 1)`, so lane 0's tree has every virtual lane once (`leaves_bfly`);
* `Spec.laneFold`: the fold of a step over the cells `pa c` of block `a` and `pb c` of block `b`
  at the columns `c` of a list, from a start (none where a cell does not decode);
* `Spec.gemvAt l t t' a b c w w' M N lda ldc k v step comb fin init bs₀ bs`: for every `i < M`,
  cell `i * ldc` of `w'` bytes of block `c` of `bs` decodes at `t'` to `fin i` of lane 0's value
  after the rounds of `comb` at `gemvOffsets k v` from virtual lane `q`'s `laneFold` of `step`
  from `init` over the columns `stride (2 ^ (k + v)) q` of `0, ..., N - 1` at the cells
  `i * lda + c` of `a` and `c` of `b` in `bs₀` (false where it is none);
* `Spec.warpMatvec k v u x y i`: the same value on elements, for every carrier `β` with `+`,
  `*`, `0`, widening `u : α → β`, matrix `x : Tensor α [M, N]`, vector `y : Tensor α [N]` and row
  `i`: `bflyRounds (· + ·) (gemvOffsets k v)` of the folds
  `s + u (get2 x i c) * u (y.getScalar c)` from `0` over the strided columns, at lane 0.

Proved, for every layout, types, codecs, blocks, widths, sizes `M`, `N`, the matrix's row stride
`lda`, the destination's row stride `ldc` (1, or a static stride such as 2048), lane count
`2 ^ k`, vector width `2 ^ v`, step, combination, final map and blocks:

* `Spec.holds_gemv` (bit-exact in the kernel's order): at a step that is `s + u p * u q` on
  encoded values, a combination that is `s + s'` and a final map giving `enc'' (h i s)` at row
  `i`, a source holding `x` at row stride `lda` and one holding `y` give a destination whose cell
  `i * ldc` reads `enc'' (h i (warpMatvec k v u x y i))`. Over FloatLib's `Model fmt` this is the
  kernel's word: every product and add rounded in the accumulator's format, in its lanes' order
  and its tree's (the contraction off, or a contracted kernel at the oracle that fuses nothing);
* `Spec.warpMatvec_matvec` (over the reals): in every commutative additive monoid with `*`
  (`ℝ`), `warpMatvec k v u x y i` is entry `i` of TorchLean's matrix-vector product
  `Tensor.contract (Tensor.map u x) (Tensor.map u y) _ _ [M] .matvec`, for every `k` and `v`
  (`bfly_stride`: the order is immaterial over exact arithmetic);
* `Spec.bflyRounds_map`: the rounds commute with a map taking one combination to the other.

A kernel sound for `Spec.gemvAt` is sound for that cell by `Kernel.Sound.imp` at
`Spec.holds_gemv` (scripts/sweep_sound.py's gemv family writes that `imp`). What a use proves:
the `Kernel.Sound` theorem it is applied to, at its launch, arguments and memory. Nothing here is
trusted.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean FloatLib.Numerics

namespace Spec

/-- The offsets of a gemv's rounds for `2 ^ k` lanes of `2 ^ v` accumulators each, first to last:
the in-thread halves `bflyOffsets v` (`2 ^ (v - 1), ..., 1`), then the shuffle rounds
`bflyOffsets k` over the lanes, each times `2 ^ v` (virtual lane `2 ^ v * ln + e`). At `v = 0`
these are `bflyOffsets k`. -/
def gemvOffsets (k v : Nat) : List Nat :=
  bflyOffsets v ++ (bflyOffsets k).map (2 ^ v * ·)

/-- For every `k` and `v`, the offsets `gemvOffsets k v` are a permutation of the powers of two
below `2 ^ (k + v)`, `(List.range (k + v)).map (2 ^ ·)`. -/
theorem gemvOffsets_perm (k v : Nat) :
    (gemvOffsets k v).Perm ((List.range (k + v)).map (2 ^ ·)) := by
  rw [Nat.add_comm, List.range_add, List.map_append, List.map_map, gemvOffsets, bflyOffsets,
    bflyOffsets, List.map_reverse, List.map_map]
  refine (List.reverse_perm _).append ?_
  have h : ((2 ^ v * ·) ∘ (2 ^ ·)) = ((2 ^ ·) ∘ (v + ·)) :=
    funext fun j => by simp only [Function.comp, Nat.pow_add]
  rw [h]
  exact List.reverse_perm _

/-- The fold over the columns `cs` of a step, for every layout `l`, type `t`, blocks `a`, `b`,
width `w`, position maps `pa`, `pb`, step (given the column, the accumulator and the two cells'
values), blocks `bs₀` and start: column `c` reads cell `pa c` of block `a` and cell `pb c` of
block `b`, decoded at `t`; none where a cell does not decode or the step is none. -/
def laneFold (l : Layout) (t : Ty) (a b w : Nat) (pa pb : Nat → Nat)
    (step : Nat → Val → Val → Val → Option Val) (bs₀ : Nat → Option Block) (init : Option Val)
    (cs : List Nat) : Option Val :=
  cs.foldl (fun acc c => acc.bind fun s =>
    ((cell bs₀ a w (pa c)).bind (l.decode t)).bind fun p =>
      ((cell bs₀ b w (pb c)).bind (l.decode t)).bind (step c s p)) init

/-- **The warp's gemv spec**, for every layout `l`, types `t` (both sources) and `t'` (the
destination), blocks `a` (the matrix), `b` (the vector), `c` (the destination), widths `w`, `w'`,
sizes `M`, `N`, row strides `lda` (the matrix) and `ldc` (the destination), lane count `2 ^ k`,
vector width `2 ^ v`, step, combination `comb` of two lanes' values (its own first), final map
`fin` (given the row), start and blocks `bs₀`, `bs`: for every `i < M`, cell `i * ldc` of `w'`
bytes of block `c` of `bs` decodes at `t'` to
`fin i` of lane 0's value after the rounds of `comb` at `gemvOffsets k v` from virtual lane `q`'s
`laneFold` from `init` over the columns `stride (2 ^ (k + v)) q` of `0, ..., N - 1` (cell
`i * lda + c` of `a`, cell `c` of `b`), false where that is none. -/
def gemvAt (l : Layout) (t t' : Ty) (a b c w w' M N lda ldc k v : Nat)
    (step : Nat → Val → Val → Val → Option Val) (comb : Val → Val → Option Val)
    (fin : Nat → Val → Option Val) (init : Val) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range M).all fun i =>
    match (bflyRounds (fun x y => x.bind fun p => y.bind (comb p)) (gemvOffsets k v)
        (fun q => laneFold l t a b w (fun c => i * lda + c) id step bs₀ (some init)
          ((stride (2 ^ (k + v)) q (List.finRange N)).map Fin.val)) 0).bind (fin i) with
    | some r => decide ((cell bs c w' (i * ldc)).bind (l.decode t') = some r)
    | none => false

/-- The warp's matrix-vector value of row `i` on elements, for every carrier `β` with `+`, `*` and
`0`, lane count `2 ^ k`, vector width `2 ^ v`, widening `u : α → β`, matrix `x : Tensor α [M, N]`
and vector `y : Tensor α [N]`: lane 0's value after the rounds of `+` at `gemvOffsets k v` from
virtual lane `q`'s fold of `s + u (get2 x i c) * u (y.getScalar c)` from `0` over the columns
`stride (2 ^ (k + v)) q` of `0, ..., N - 1`, in order. -/
def warpMatvec {α β : Type} [Storage α] [Add β] [Mul β] [Zero β] {M N : Nat} (k v : Nat)
    (u : α → β) (x : Tensor α [M, N]) (y : Tensor α [N]) (i : Fin M) : β :=
  bflyRounds (· + ·) (gemvOffsets k v) (fun q => (stride (2 ^ (k + v)) q (List.finRange N)).foldl
    (fun s c => s + u (Tensor.get2 x i c) * u (y.getScalar c)) 0) 0

/-- **The rounds commute with a map of the values**, for every carriers, combinations `c`, `c'`
and map `f` with `c' (f x) (f y) = f (c x y)`, offsets, values and lane: the rounds of `c'` from
the values' images are the image of the rounds of `c`. -/
theorem bflyRounds_map {β γ : Type} (f : β → γ) {c : β → β → β} {c' : γ → γ → γ}
    (hf : ∀ x y, c' (f x) (f y) = f (c x y)) (ms : List Nat) (w : Nat → β) (q : Nat) :
    bflyRounds c' ms (fun j => f (w j)) q = f (bflyRounds c ms w q) := by
  rw [← eval_bflyTree, ← eval_bflyTree]
  generalize bflyTree ms q = T
  induction T with
  | leaf x => rfl
  | node a b ha hb => simp only [ReductionTree.eval, ha, hb, hf]

variable {α β γ : Type} {l : Layout} {t t' : Ty} {enc : α → Val} {enc' : β → Val}
  {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

/-- `laneFold` at encoded elements is the encoded fold, for every layout, type, maps `enc`,
`enc'`, blocks, width, position maps, element step `g` whose value step takes `enc' s`, `enc p`,
`enc q` at column `c` to `enc' (g c s p q)`, factors `X`, `Y : Fin N → α` read at the cells
`pa c` of `a` and `pb c` of `b`, columns `cs : List (Fin N)` and start `s`. -/
theorem laneFold_eq {a b w N : Nat} {pa pb : Nat → Nat} {step : Nat → Val → Val → Val → Option Val}
    {g : Nat → β → α → α → β} {X Y : Fin N → α}
    (hop : ∀ c s p q, step c (enc' s) (enc p) (enc q) = some (enc' (g c s p q)))
    (hX : ∀ c : Fin N, (cell bs₀ a w (pa c)).bind (l.decode t) = some (enc (X c)))
    (hY : ∀ c : Fin N, (cell bs₀ b w (pb c)).bind (l.decode t) = some (enc (Y c))) :
    ∀ (cs : List (Fin N)) (s : β), laneFold l t a b w pa pb step bs₀ (some (enc' s))
      (cs.map Fin.val) = some (enc' (cs.foldl (fun s (c : Fin N) => g c s (X c) (Y c)) s))
  | [], _ => rfl
  | c :: cs, s => by
    rw [List.map_cons, laneFold, List.foldl_cons, Option.bind_some, hX, Option.bind_some, hY,
      Option.bind_some, hop, ← laneFold, laneFold_eq hop hX hY cs, List.foldl_cons]

variable [Storage α]

/-- **The warp's gemv spec is the kernel's order, bit-exact**, for every layout, types `t`, `t'`,
maps `enc`, `enc'`, `enc''`, widening `u : α → β` into an accumulator type with `+`, `*`, `0`,
map `h : Fin M → β → γ` at each row, value step taking `enc' s`, `enc p`, `enc q` to
`enc' (s + u p * u q)`, combination taking `enc' s`, `enc' s'` to `enc' (s + s')`, final map
taking `enc' s` at row `i` to `enc'' (h i s)`, blocks, widths, sizes `M`, `N`, strides `lda`,
`ldc`, lane count `2 ^ k`, vector width `2 ^ v` and tensors `x : Tensor α [M, N]`,
`y : Tensor α [N]`:
`Spec.gemvAt ... (enc' 0) bs₀ bs`, a source holding `x` at row stride `lda` (`Mat`) and one
holding `y` (`Holds`) in `bs₀` give, for every `i < M`, a destination cell `i * ldc` reading
`enc'' (h i (warpMatvec k v u x y i))` in `bs`. -/
theorem holds_gemv [Add β] [Mul β] [Zero β] {a b c w w' M N lda ldc k v : Nat}
    {step : Nat → Val → Val → Val → Option Val} {comb : Val → Val → Option Val}
    {fin : Nat → Val → Option Val} {u : α → β} {h : Fin M → β → γ} {x : Tensor α [M, N]}
    {y : Tensor α [N]}
    (hop : ∀ r s p q, step r (enc' s) (enc p) (enc q) = some (enc' (s + u p * u q)))
    (hcomb : ∀ s s', comb (enc' s) (enc' s') = some (enc' (s + s')))
    (hfin : ∀ (i : Fin M) s, fin i (enc' s) = some (enc'' (h i s)))
    (hg : gemvAt l t t' a b c w w' M N lda ldc k v step comb fin (enc' 0) bs₀ bs = true)
    (hx : Mat l t enc a w lda x bs₀) (hy : Holds l t enc b w (Shape.size [N]) y bs₀) :
    ∀ i : Fin M, (cell bs c w' (i.val * ldc)).bind (l.decode t') =
      some (enc'' (h i (warpMatvec k v u x y i))) := by
  intro i
  have hY : ∀ c : Fin N, (cell bs₀ b w (id c)).bind (l.decode t) = some (enc (y.getScalar c)) :=
    fun c => by
      have h := hy (c, PUnit.unit) (Fin.isLt _)
      rw [equivFin_one] at h
      rw [id, h]
      rfl
  have hl : ∀ q, laneFold l t a b w (fun c => i * lda + c) id step bs₀ (some (enc' 0))
      ((stride (2 ^ (k + v)) q (List.finRange N)).map Fin.val) =
      some (enc' ((stride (2 ^ (k + v)) q (List.finRange N)).foldl
        (fun s c => s + u (Tensor.get2 x i c) * u (y.getScalar c)) 0)) :=
    fun q => laneFold_eq (g := fun _ s p q => s + u p * u q) (fun _ => hop _) (hx i) hY _ 0
  have hr := List.all_eq_true.1 hg i (List.mem_range.2 i.isLt)
  simp only [hl] at hr
  rw [bflyRounds_map (fun s => some (enc' s)) (c := (· + ·))
    (fun s s' => by rw [Option.bind_some, Option.bind_some, hcomb]), Option.bind_some,
    hfin] at hr
  exact of_decide_eq_true hr

/-- A left fold adding `g` is the start plus the sum, in every additive monoid. -/
theorem foldl_add_sum {δ : Type} [AddMonoid β] (g : δ → β) :
    ∀ (xs : List δ) (s : β), xs.foldl (fun s c => s + g c) s = s + (xs.map g).sum
  | [], s => by rw [List.foldl_nil, List.map_nil, List.sum_nil, add_zero]
  | c :: cs, s => by
    rw [List.foldl_cons, foldl_add_sum g cs, List.map_cons, List.sum_cons, add_assoc]

/-- **The warp's matrix-vector value is TorchLean's matrix-vector entry over exact arithmetic**:
in every commutative additive monoid with `*` (`ℝ`), for every lane count `2 ^ k`, vector width
`2 ^ v`, widening `u`, matrix `x : Tensor α [M, N]`, vector `y : Tensor α [N]` and row `i`,
`warpMatvec k v u x y i` is entry `i` of
`Tensor.contract (Tensor.map u x) (Tensor.map u y) _ _ [M] .matvec` (`bfly_stride` at lane 0,
whose tree has every virtual lane once, `gemvOffsets_perm`). -/
theorem warpMatvec_matvec [Storage β] [AddCommMonoid β] [Mul β] {M N : Nat} (k v : Nat) (u : α → β)
    (x : Tensor α [M, N]) (y : Tensor α [N]) (i : Fin M) :
    warpMatvec k v u x y i =
      (Tensor.contract (Tensor.map u x) (Tensor.map u y) _ _ [M] .matvec).getScalar i := by
  have hp := leaves_bfly (gemvOffsets_perm k v) (l := 0) (Nat.two_pow_pos _)
  rw [warpMatvec, Tensor.getScalar_contract_matvec]
  simp only [Tensor.get2_map, Tensor.getScalar_map, foldl_add_sum, zero_add]
  exact bfly_stride hp _ _

end Spec

end MojoProof.Sem
