import MojoProof.Kernels.SpecPad
import MojoProof.Kernels.SpecGemm2

/-!
# The NHWC convolution spec in the kernel's fold order

A naive NHWC convolution (the conv2d_gpu_naive_nhwc_rscf kernels) computes each output cell
`(n, ho, wo, f)` of an `[N, P, Q, F]` output from an `[N, H, W, I]` input and an `[R, S, C, F]`
filter: from a start value it folds the filter taps in the order `r`, then `s`, then the channel
`c` innermost, skipping every tap whose input row `ho * sh + r * dh - ph` or column
`wo * sw + s * dw - pw` lies off the input, and adds the product of the input cell at channel
`grp f * C + c` (the feature group of `f`) and the filter cell `(r, s, c, f)`. TorchLean's
`Tensor.conv` adds in another order (input features first, then the window) and adds `0 * w` at a
padded tap, so on floats the two differ; this module states the kernel's own order.

* `MojoProof.Sem.Spec.ConvGeo`: the extents, strides, dilations, low paddings and feature groups
  of a convolution; `ConvGeo.ok` whether a tap lies on the input, `ConvGeo.inPos` the row-major
  input position a tap reads, and the filter position of tap `k` of feature `f` is `k * F + f`.
* `Spec.convE g step b₀ x w n ho wo f`: the fold of `step` from `b₀` over the taps of output cell
  `(n, ho, wo, f)` in the kernel's order, the inputs read by row-major position (`x`, `w`).
* `Spec.convK g step b₀ zx zw X Wt`: the `[N, P, Q, F]` tensor of those folds over TorchLean
  tensors `X`, `Wt` read at their row-major positions (`Spec.flat`, the value `zx` or `zw` past the
  end, which a valid geometry never reads).
* `Spec.skipCells`: the byte fold of a step over the cells of two blocks with a predicate that
  skips steps; `Spec.skipCells_eq` its value at cells of known readings.
* `Spec.convAt l ta tb t' a b c wa wb w' g step fin init bs₀ bs`: every output cell `j` of `bs`
  decodes to `fin` of the byte fold of its taps over the input block `a` and the filter block `b`
  in `bs₀`.
* `Spec.holds_conv`: for every layout, types, codecs, blocks, widths, valid geometry
  (`ConvGeo.Valid`: positive feature groups dividing `F`, `I = G * C`), element step and final
  map, `Spec.convAt` with the input holding `X` and the filter holding `Wt` in `bs₀` gives an
  output holding `Tensor.map h (convK g gs b₀ zx zw X Wt)` in `bs`; `Kernel.Sound.conv` the same
  for a kernel sound for `Spec.convAt`.

What is proved for all programs: these theorems, for every shape, stride, dilation, padding,
feature group count, element type and codec. Each output entry is bit-exact in the kernel's fold
order, not TorchLean's: MojoProof/Kernels/SpecConvTorch.lean proves that over a commutative
semiring (the reals included) `convK` at `s + x * y` from `0` is TorchLean's `Tensor.conv`.
Nothing here is trusted. The tests are MojoProofTest/SpecConv.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

namespace Spec

/-- The geometry of an NHWC convolution with an RSCF filter: an `[N, H, W, I]` input, an
`[R, S, C, F]` filter and an `[N, P, Q, F]` output, the strides `sh`, `sw`, dilations `dh`, `dw`
and low paddings `ph`, `pw` along the rows and columns, and `G` feature groups. -/
structure ConvGeo where
  /-- The geometry of the given extents, strides, dilations, low paddings and feature groups. -/
  mk ::
  /-- The batch. -/
  N : Nat
  /-- The input's rows. -/
  H : Nat
  /-- The input's columns. -/
  W : Nat
  /-- The input's channels. -/
  I : Nat
  /-- The filter's rows. -/
  R : Nat
  /-- The filter's columns. -/
  S : Nat
  /-- The filter's channels (input channels per group). -/
  C : Nat
  /-- The output channels. -/
  F : Nat
  /-- The output's rows. -/
  P : Nat
  /-- The output's columns. -/
  Q : Nat
  /-- The row stride. -/
  sh : Nat
  /-- The column stride. -/
  sw : Nat
  /-- The row dilation. -/
  dh : Nat
  /-- The column dilation. -/
  dw : Nat
  /-- The low padding along the rows. -/
  ph : Nat
  /-- The low padding along the columns. -/
  pw : Nat
  /-- The feature groups. -/
  G : Nat

namespace ConvGeo

/-- Whether tap `r` of output index `o` lies on an input axis of extent `e` at stride `st`,
dilation `d` and low padding `p`: `p ≤ o * st + r * d` and `o * st + r * d - p < e`. -/
def tapIn (o st d p r e : Nat) : Bool :=
  decide (p ≤ o * st + r * d) && decide (o * st + r * d - p < e)

/-- The feature group of output channel `f`, `f / (F / G)`. -/
def grp (g : ConvGeo) (f : Nat) : Nat :=
  f / (g.F / g.G)

/-- Whether tap `k` (filter row `k / (S * C)`, column `k / C % S`) of output row `ho` and column
`wo` lies on the input. -/
def ok (g : ConvGeo) (ho wo k : Nat) : Bool :=
  tapIn ho g.sh g.dh g.ph (k / (g.S * g.C)) g.H && tapIn wo g.sw g.dw g.pw (k / g.C % g.S) g.W

/-- The row-major input position tap `k` of output cell `(n, ho, wo, f)` reads: row
`ho * sh + r * dh - ph`, column `wo * sw + s * dw - pw`, channel `grp f * C + k % C`. -/
def inPos (g : ConvGeo) (n ho wo f k : Nat) : Nat :=
  ((n * g.H + (ho * g.sh + k / (g.S * g.C) * g.dh - g.ph)) * g.W +
    (wo * g.sw + k / g.C % g.S * g.dw - g.pw)) * g.I + (g.grp f * g.C + k % g.C)

/-- A geometry whose feature groups are positive, divide the output channels and split the input
channels into the filter's: `0 < G`, `G ∣ F` and `I = G * C`. -/
def Valid (g : ConvGeo) : Prop :=
  0 < g.G ∧ g.G ∣ g.F ∧ g.I = g.G * g.C

/-- `ConvGeo.Valid` is decided by its three tests. -/
instance (g : ConvGeo) : Decidable g.Valid := by
  unfold Valid
  infer_instance

end ConvGeo

/-- **The kernel-order fold of a convolution's output cell**, for every geometry `g`, element step
`step`, start `b₀`, inputs `x`, `w` read by row-major position and output cell `(n, ho, wo, f)`:
from `b₀`, over the taps `k < R * S * C` in order (filter row, column, then channel innermost),
`step s (x (inPos n ho wo f k)) (w (k * F + f))` where the tap lies on the input (`ConvGeo.ok`),
and `s` unchanged where it does not. -/
def convE {α δ β : Type} (g : ConvGeo) (step : β → α → δ → β) (b₀ : β) (x : Nat → α)
    (w : Nat → δ) (n ho wo f : Nat) : β :=
  (List.range (g.R * g.S * g.C)).foldl (fun s k =>
    if g.ok ho wo k then step s (x (g.inPos n ho wo f k)) (w (k * g.F + f)) else s) b₀

variable {α δ β γ : Type} [Storage α] [Storage δ] [Storage β] [Storage γ]

/-- The entry of a tensor at row-major position `p`, or `z` past its end. -/
def flat {s : Shape} (x : Tensor α s) (z : α) (p : Nat) : α :=
  if h : p < Shape.size s then x ((Shape.Coord.equivFin s).symm ⟨p, h⟩) else z

/-- **The kernel-order convolution of TorchLean tensors**, for every geometry `g`, element step,
start `b₀`, defaults `zx`, `zw`, input `X` and filter `Wt`: the `[N, P, Q, F]` tensor whose entry
at `(n, ho, wo, f)` is `convE` of `X` and `Wt` read at their row-major positions. -/
def convK (g : ConvGeo) (step : β → α → δ → β) (b₀ : β) (zx : α) (zw : δ)
    (X : Tensor α [g.N, g.H, g.W, g.I]) (Wt : Tensor δ [g.R, g.S, g.C, g.F]) :
    Tensor β [g.N, g.P, g.Q, g.F] :=
  Tensor.ofCoordFn fun o => convE g step b₀ (Spec.flat X zx) (Spec.flat Wt zw)
    (Shape.Coord.index o 0) (Shape.Coord.index o 1) (Shape.Coord.index o 2)
    (Shape.Coord.index o 3)

/-- **The byte fold of a step with skipped steps**, for every layout `l`, types `ta`, `tb`, blocks
`a`, `b`, widths `wa`, `wb`, predicate `ok`, position maps `pa`, `pb`, step, start and blocks
`bs₀`: after `k + 1` steps, where `ok k`, step `k` of the fold after `k`, cell `pa k` of `a` read
at `ta` and cell `pb k` of `b` at `tb` (`none` where a cell is absent or reads none); where not,
the fold after `k`. -/
def skipCells (l : Layout) (ta tb : Ty) (a b wa wb : Nat) (ok : Nat → Bool) (pa pb : Nat → Nat)
    (step : Nat → Val → Val → Val → Option Val) (init : Val) (bs₀ : Nat → Option Block) :
    Nat → Option Val
  | 0 => some init
  | k + 1 => (skipCells l ta tb a b wa wb ok pa pb step init bs₀ k).bind fun acc =>
      if ok k then
        ((cell bs₀ a wa (pa k)).bind (l.decode ta)).bind fun u =>
          ((cell bs₀ b wb (pb k)).bind (l.decode tb)).bind (step k acc u)
      else some acc

variable {l : Layout} {ta tb t' : Ty} {enc : α → Val} {encB : δ → Val} {enc' : β → Val}
  {enc'' : γ → Val} {bs₀ bs : Nat → Option Block}

omit [Storage α] [Storage δ] [Storage β] [Storage γ] in
/-- **The skipping fold over cells of known readings**, for every layout, types, maps `enc`,
`encB`, `enc'`, blocks, widths, predicate `ok`, position maps, element step `gs` whose value step
takes `enc' s`, `enc u`, `encB v` to `enc' (gs s u v)`, bound `K`, readings `x`, `y` with cell
`pa r` reading `enc (x (pa r))` and cell `pb r` reading `encB (y (pb r))` in `bs₀` at every
`r < K` where `ok r`, start `b₀` and count `k ≤ K`: the fold is `enc'` of the left fold over
`List.range k` of `gs` where `ok`, the accumulator kept elsewhere. -/
theorem skipCells_eq {a b wa wb : Nat} {ok : Nat → Bool} {pa pb : Nat → Nat}
    {step : Nat → Val → Val → Val → Option Val} {gs : β → α → δ → β} {K : Nat}
    {x : Nat → α} {y : Nat → δ}
    (hop : ∀ r s u v, step r (enc' s) (enc u) (encB v) = some (enc' (gs s u v)))
    (hX : ∀ r < K, ok r = true →
      (cell bs₀ a wa (pa r)).bind (l.decode ta) = some (enc (x (pa r))))
    (hY : ∀ r < K, ok r = true →
      (cell bs₀ b wb (pb r)).bind (l.decode tb) = some (encB (y (pb r))))
    (b₀ : β) :
    ∀ k ≤ K, skipCells l ta tb a b wa wb ok pa pb step (enc' b₀) bs₀ k =
      some (enc' ((List.range k).foldl (fun s r =>
        if ok r then gs s (x (pa r)) (y (pb r)) else s) b₀))
  | 0, _ => by rw [skipCells, List.range_zero, List.foldl_nil]
  | k + 1, hk => by
    rw [skipCells, skipCells_eq hop hX hY b₀ k (Nat.le_of_succ_le hk), Option.bind_some,
      List.range_succ, List.foldl_append, List.foldl_cons, List.foldl_nil]
    by_cases ho : ok k = true
    · simp only [ho, ↓reduceIte, hX k hk ho, Option.bind_some, hY k hk ho, hop]
    · simp only [ho, Bool.false_eq_true, ↓reduceIte]

/-- **The NHWC convolution spec in the kernel's fold order**, for every layout `l`, types `ta`
(the input), `tb` (the filter), `t'` (the output), blocks `a`, `b`, `c`, widths `wa`, `wb`, `w'`,
geometry `g`, step, final map `fin`, start and blocks `bs₀`, `bs`: every output cell `j` of the
`[N, P, Q, F]` output, of row-major indices `(n, ho, wo, f)` (`Spec.digit`), decodes at `t'` in
`bs` to `fin` of `Spec.skipCells` over the `R * S * C` taps, skipping those off the input
(`ConvGeo.ok`), reading the input cell `inPos n ho wo f k` of `a` and the filter cell `k * F + f`
of `b` in `bs₀`; false where that is none. -/
def convAt (l : Layout) (ta tb t' : Ty) (a b c wa wb w' : Nat) (g : ConvGeo)
    (step : Nat → Val → Val → Val → Option Val) (fin : Val → Option Val) (init : Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range (Shape.size [g.N, g.P, g.Q, g.F])).all fun j =>
    match (skipCells l ta tb a b wa wb
        (g.ok (digit [g.N, g.P, g.Q, g.F] j 1) (digit [g.N, g.P, g.Q, g.F] j 2))
        (g.inPos (digit [g.N, g.P, g.Q, g.F] j 0) (digit [g.N, g.P, g.Q, g.F] j 1)
          (digit [g.N, g.P, g.Q, g.F] j 2) (digit [g.N, g.P, g.Q, g.F] j 3))
        (fun k => k * g.F + digit [g.N, g.P, g.Q, g.F] j 3) step init bs₀
        (g.R * g.S * g.C)).bind fin with
    | some v => decide ((cell bs c w' j).bind (l.decode t') = some v)
    | none => false

/-- `a * B + b < A * B` for `a < A` and `b < B`. -/
theorem mul_add_lt {a b A B : Nat} (ha : a < A) (hb : b < B) : a * B + b < A * B := by
  have := Nat.mul_le_mul_right B (Nat.succ_le_of_lt ha)
  rw [Nat.succ_mul] at this
  omega

/-- **A tap on the input of a valid geometry reads an input cell**, for every valid geometry `g`
(`ConvGeo.Valid`), batch index `n < N`, output row `ho`, column `wo`, channel `f < F` and tap
`k < R * S * C` on the input (`ConvGeo.ok`): `inPos n ho wo f k < N * H * W * I`. -/
theorem ConvGeo.inPos_lt {g : ConvGeo} (hv : g.Valid) {n ho wo f k : Nat} (hn : n < g.N)
    (hf : f < g.F) (hk : k < g.R * g.S * g.C) (hok : g.ok ho wo k = true) :
    g.inPos n ho wo f k < Shape.size [g.N, g.H, g.W, g.I] := by
  obtain ⟨hG, ⟨m, hm⟩, hI⟩ := hv
  simp only [ConvGeo.ok, ConvGeo.tapIn, Bool.and_eq_true, decide_eq_true_eq] at hok
  have hC : 0 < g.C := Nat.pos_of_ne_zero fun h => by simp [h] at hk
  have hm0 : 0 < m := Nat.pos_of_ne_zero fun h => by simp [h] at hm; omega
  have hq : g.grp f < g.G := by
    simp only [ConvGeo.grp, hm, Nat.mul_div_cancel_left _ hG]
    exact (Nat.div_lt_iff_lt_mul hm0).2 (by rw [← hm]; exact hf)
  have hc : g.grp f * g.C + k % g.C < g.I := by
    rw [hI]; exact mul_add_lt hq (Nat.mod_lt _ hC)
  simp only [Shape.size_cons, Shape.size_nil, Nat.mul_one, ← Nat.mul_assoc]
  exact mul_add_lt (mul_add_lt (mul_add_lt hn hok.1.2) hok.2.2) hc

/-- **The convolution spec gives the kernel-order convolution of the tensors held**, for every
layout, types `ta`, `tb`, `t'`, maps `enc`, `encB`, `enc'`, `enc''`, blocks `a`, `b`, `c`, widths,
valid geometry `g` (`ConvGeo.Valid`), element step `gs` whose value step takes `enc' s`,
`enc u`, `encB v` to `enc' (gs s u v)`, final map `fin` taking `enc' s` to `enc'' (h s)`, start
`b₀`, defaults `zx`, `zw`, input `X` and filter `Wt`: `Spec.convAt` with the input block holding
all of `X` and the filter block all of `Wt` in `bs₀` gives an output block holding
`Tensor.map h (convK g gs b₀ zx zw X Wt)` in `bs`. -/
theorem holds_conv {a b c wa wb w' : Nat} {g : ConvGeo}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {gs : β → α → δ → β}
    {h : β → γ} {X : Tensor α [g.N, g.H, g.W, g.I]} {Wt : Tensor δ [g.R, g.S, g.C, g.F]}
    (b₀ : β) (zx : α) (zw : δ) (hv : g.Valid)
    (hop : ∀ r s u v, step r (enc' s) (enc u) (encB v) = some (enc' (gs s u v)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hc : convAt l ta tb t' a b c wa wb w' g step fin (enc' b₀) bs₀ bs = true)
    (hx : Holds l ta enc a wa (Shape.size [g.N, g.H, g.W, g.I]) X bs₀)
    (hw : Holds l tb encB b wb (Shape.size [g.R, g.S, g.C, g.F]) Wt bs₀) :
    Holds l t' enc'' c w' (Shape.size [g.N, g.P, g.Q, g.F])
      (Tensor.map h (convK g gs b₀ zx zw X Wt)) bs := by
  intro o _
  have hd : ∀ k, digit [g.N, g.P, g.Q, g.F] (Shape.Coord.equivFin [g.N, g.P, g.Q, g.F] o) k =
      Shape.Coord.index o k := digit_equivFin o
  have hj := List.all_eq_true.1 hc _ (List.mem_range.2 (Shape.Coord.equivFin [g.N, g.P, g.Q, g.F] o).isLt)
  obtain ⟨n, ho', wo, f, u⟩ := o
  have hn : Shape.Coord.index (s := [g.N, g.P, g.Q, g.F]) (n, ho', wo, f, u) 0 = n.val := rfl
  have hf : Shape.Coord.index (s := [g.N, g.P, g.Q, g.F]) (n, ho', wo, f, u) 3 = f.val := rfl
  have hread : ∀ {ε : Type} [Storage ε] {s : Shape} {t : Ty} {e : ε → Val} {blk wd : Nat}
      (Y : Tensor ε s) (z : ε), Holds l t e blk wd (Shape.size s) Y bs₀ → ∀ p < Shape.size s,
      (cell bs₀ blk wd p).bind (l.decode t) = some (e (Spec.flat Y z p)) := by
    intro ε _ s t e blk wd Y z hY p hp
    have := hY ((Shape.Coord.equivFin s).symm ⟨p, hp⟩) (by rw [Equiv.apply_symm_apply]; exact hp)
    rw [Equiv.apply_symm_apply] at this
    rw [this, Spec.flat]
    simp only [hp, ↓reduceDIte]
  rw [hd, hd, hd, hd, hn, hf] at hj
  rw [skipCells_eq (x := Spec.flat X zx) (y := Spec.flat Wt zw) (K := g.R * g.S * g.C) hop
    (fun r hr hok => hread X zx hx _ (ConvGeo.inPos_lt hv n.isLt f.isLt hr hok))
    (fun r hr _ => hread Wt zw hw _ (by
      simp only [Shape.size_cons, Shape.size_nil, Nat.mul_one, ← Nat.mul_assoc]
      exact mul_add_lt hr f.isLt))
    b₀ _ (Nat.le_refl _), Option.bind_some, hfin] at hj
  rw [Tensor.map_apply, convK, Tensor.get_ofCoordFn]
  exact of_decide_eq_true hj

end Spec

variable {α δ β γ : Type} [Storage α] [Storage δ] [Storage β] [Storage γ] {prog : Program}
  {fn : Func} {L : Launch} {args : List Val} {m : Mem}
  {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the convolution spec is sound for the kernel-order convolution of the
tensors held**, for every program, kernel, launch, arguments, memory, admission, layout, types,
maps, blocks, widths, valid geometry `g`, step, final map, start `b₀`, defaults `zx`, `zw` and
blocks `bs₀`: `Kernel.Sound` at `Spec.convAt ... bs₀` gives it at "whenever the input block holds
`X` and the filter block `Wt` in `bs₀`, the output block the run ends with holds
`Tensor.map h (Spec.convK g gs b₀ zx zw X Wt)`" (`Spec.holds_conv`). -/
theorem Kernel.Sound.conv {a b c wa wb w' : Nat} {g : Spec.ConvGeo}
    {step : Nat → Val → Val → Val → Option Val} {fin : Val → Option Val} {gs : β → α → δ → β}
    {h : β → γ} {bs₀ : Nat → Option Block} (l : Layout) (ta tb t' : Ty) (enc : α → Val)
    (encB : δ → Val) (enc' : β → Val) (enc'' : γ → Val) (b₀ : β) (zx : α) (zw : δ)
    (hv : g.Valid) (hop : ∀ r s u v, step r (enc' s) (enc u) (encB v) = some (enc' (gs s u v)))
    (hfin : ∀ s, fin (enc' s) = some (enc'' (h s)))
    (hk : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.convAt l ta tb t' a b c wa wb w' g step fin (enc' b₀) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => ∀ (X : Tensor α [g.N, g.H, g.W, g.I]) (Wt : Tensor δ [g.R, g.S, g.C, g.F]),
        Spec.Holds l ta enc a wa (Shape.size [g.N, g.H, g.W, g.I]) X bs₀ →
        Spec.Holds l tb encB b wb (Shape.size [g.R, g.S, g.C, g.F]) Wt bs₀ →
        Spec.Holds l t' enc'' c w' (Shape.size [g.N, g.P, g.Q, g.F])
          (Tensor.map h (Spec.convK g gs b₀ zx zw X Wt)) bs) :=
  hk.imp fun _ hb _ _ hx hw => Spec.holds_conv b₀ zx zw hv hop hfin hb hx hw

end MojoProof.Sem
