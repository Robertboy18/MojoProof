import MojoProof.Kernels.SpecTorch

/-!
# The elementwise family spec against TorchLean's pointwise ops

The sweep's elementwise kernels (binary `fadd`, `fsub`, `fmul`, `fdiv`, `maxnum`, `minnum`,
unary ops and casts) store at every cell `j` of a destination the operation of the cells `j` of
their sources. This module states that as a decidable spec of the blocks a run starts with (the
sources, `bs₀`, at a `Kernel.Sound` theorem the launch's memory) and the blocks it ends with (the
destination, `bs`), so an in-place kernel (the destination one of its sources, naive_reduce's
`a[i] += b[i]`) is one, and proves it gives TorchLean's pointwise ops, for every shape, element
types, codecs and operation:

* `MojoProof.Sem.Spec.map l t t' src dst w w' n op bs₀ bs` (unary, the source read at `t` in
  cells of `w` bytes of `bs₀`, the destination at `t'` in cells of `w'` bytes of `bs`, so a cast
  is one) and `Spec.map2 l t a b dst w n op bs₀ bs` (binary): every destination cell `j < n` of
  `bs` decodes to the value `op` gives the decoded source cells `j` of `bs₀`;
* `Spec.lift dec enc' g` and `Spec.lift2 dec enc' g`, the value operations of an operation `g`
  on the elements, read by `dec` and written by `enc'`: at the FloatLib words of a float type,
  `dec = Val.float? f` and `enc' = Val.ofFloat f`, and `g` is FloatLib's operation (`+`, `-`,
  `*`, `/` of `Model`, the formats' nearest-even rounding), so each cell is the FloatLib
  operation of the input words; at `w`-bit integers `dec = Val.bits? w` and `enc' = Val.bits w`
  (`Val.bits?_bits`); `lift_enc` and `lift2_enc` read them at encoded elements; `Spec.liftAcc
  dec₁ dec₂ enc' g` (`lift2` is it at `dec₁ = dec₂`) reads its two operands at two types, the
  value operation of a widening fold step (`Kernel.Sound.foldl`, MojoProof/Kernels/SpecFold.lean),
  `liftAcc_enc` its side condition;
* `Spec.holds_map`: a source holding `x` in `bs₀` (`Spec.Holds`, MojoProof/Kernels/SpecTorch.lean)
  gives a destination holding TorchLean's `Tensor.map g x` in `bs`; `Spec.holds_map2`: sources
  holding `x` and `y` in `bs₀` give a destination holding TorchLean's `Tensor.zipWith g x y` in
  `bs` (so `x + y`, `x - y` at the
  `Add` and `Sub` of `Model`: TorchLean's tensor `+` and `-` are `zipWith` of the scalar ones).

The transfer: `Kernel.Sound.unary` and `Kernel.Sound.zipWith`, one-line corollaries of
`Kernel.Sound.imp`: a kernel sound for the spec at `lift dec enc' g` (`lift2`) and blocks `bs₀`
is sound for "whenever the sources hold `x` (and `y`) in `bs₀`, the destination the run ends
with holds TorchLean's `Tensor.map g x` (`Tensor.zipWith g x y`)", at every program, kernel,
launch, arguments, memory, admission and `bs₀` (the memory's blocks at the uses: the inputs as
the run found them).
TorchLean has `Tensor.map` and `Tensor.zipWith`; no op is defined again here.

What a use proves: the `Kernel.Sound` theorem it is applied to, at its launch, arguments and
memory. A sweep row's theorem is at one launch and oracle, so its TorchLean form is too: at the
sweep's oracle `fun _ _ => 0` a NaN result is FloatLib's own (`deliver` keeps it), so the cells
are FloatLib's operation exactly. Nothing here is trusted. The tests are
MojoProofTest/SpecElem.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM TorchLean

/-- The `w`-bit word a value holds, for every width `w`: `b` for a word `Val.bits w b` of that
width, none for any other value. The reading of the integer elements `Val.bits w` writes. -/
def Val.bits? (w : Nat) : Val → Option (BitVec w)
  | .bits v b => if h : v = w then some (b.cast h) else none
  | _ => none

/-- A `w`-bit word reads back as itself, for every width `w` and word `b`. -/
@[simp] theorem Val.bits?_bits (w : Nat) (b : BitVec w) : Val.bits? w (Val.bits w b) = some b := by
  simp [Val.bits?]

namespace Spec

/-- **The unary pointwise spec**, for every layout `l`, source type `t`, destination type `t'`,
source block `src`, destination block `dst`, widths `w`, `w'`, count `n`, value operation `op`
and blocks `bs₀`, `bs`: every destination cell `j < n` of `bs` (of `w'` bytes, read at `t'`)
decodes to `op` of source cell `j` of `bs₀` (of `w` bytes, read at `t`). -/
def map (l : Layout) (t t' : Ty) (src dst w w' n : Nat) (op : Val → Option Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => match ((cell bs₀ src w j).bind (l.decode t)).bind op with
    | some r => decide ((cell bs dst w' j).bind (l.decode t') = some r)
    | none => false

/-- **The binary pointwise spec**, for every layout `l`, type `t`, source blocks `a`, `b`,
destination block `dst`, width `w`, count `n`, value operation `op` and blocks `bs₀`, `bs`:
every destination cell `j < n` of `bs` decodes to `op` of the source cells `j` of `a` and `b`
of `bs₀`, all cells `w` bytes read at `t`. -/
def map2 (l : Layout) (t : Ty) (a b dst w n : Nat) (op : Val → Val → Option Val)
    (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j =>
    match ((cell bs₀ a w j).bind (l.decode t)).bind fun u =>
        ((cell bs₀ b w j).bind (l.decode t)).bind (op u) with
    | some r => decide ((cell bs dst w j).bind (l.decode t) = some r)
    | none => false

/-- The value operation of an element operation `g : α → β`, for every reading `dec` of values
as elements and writing `enc'` of results: `g` of the element `dec` reads, written by `enc'`
(`none` where `dec` reads none). -/
def lift {α β : Type} (dec : Val → Option α) (enc' : β → Val) (g : α → β) (u : Val) :
    Option Val :=
  (dec u).map fun x => enc' (g x)

/-- The value operation of a binary operation `g : β → α → γ` of two element types, for every
readings `dec₁` (the first operand, as a fold's accumulator) and `dec₂` (the second) and writing
`enc'`: `g` of the two elements read, written by `enc'` (`none` where either reads none). A
widening accumulation (cumsum_serial_total's `float` sum of `half` cells, each `fpext`ed) is one,
at `dec₁ = Val.float? .float`, `dec₂ = Val.float? .half`. -/
def liftAcc {α β γ : Type} (dec₁ : Val → Option β) (dec₂ : Val → Option α) (enc' : γ → Val)
    (g : β → α → γ) (u v : Val) : Option Val :=
  (dec₁ u).bind fun x => (dec₂ v).map fun y => enc' (g x y)

/-- The value operation of a binary element operation `g : α → α → γ`, for every reading `dec`
and writing `enc'`: `g` of the two elements `dec` reads, written by `enc'` (`liftAcc` at one
reading). -/
def lift2 {α γ : Type} (dec : Val → Option α) (enc' : γ → Val) (g : α → α → γ) (u v : Val) :
    Option Val :=
  liftAcc dec dec enc' g u v

/-- `lift` at an encoded element is the encoded result, for every reading `dec` that reads
`enc a` back as `a`. -/
theorem lift_enc {α β : Type} {dec : Val → Option α} {enc : α → Val} {enc' : β → Val}
    {g : α → β} (hd : ∀ a, dec (enc a) = some a) (a : α) :
    lift dec enc' g (enc a) = some (enc' (g a)) := by
  rw [lift, hd, Option.map_some]

/-- `liftAcc` at encoded elements is the encoded result, for every readings `dec₁`, `dec₂` that
read `enc₁ b` back as `b` and `enc₂ a` as `a`. -/
theorem liftAcc_enc {α β γ : Type} {dec₁ : Val → Option β} {dec₂ : Val → Option α}
    {enc₁ : β → Val} {enc₂ : α → Val} {enc' : γ → Val} {g : β → α → γ}
    (h₁ : ∀ b, dec₁ (enc₁ b) = some b) (h₂ : ∀ a, dec₂ (enc₂ a) = some a) (b : β) (a : α) :
    liftAcc dec₁ dec₂ enc' g (enc₁ b) (enc₂ a) = some (enc' (g b a)) := by
  rw [liftAcc, h₁, Option.bind_some, h₂, Option.map_some]

/-- `lift2` at encoded elements is the encoded result, for every reading `dec` that reads
`enc a` back as `a`. -/
theorem lift2_enc {α γ : Type} {dec : Val → Option α} {enc : α → Val} {enc' : γ → Val}
    {g : α → α → γ} (hd : ∀ a, dec (enc a) = some a) (a b : α) :
    lift2 dec enc' g (enc a) (enc b) = some (enc' (g a b)) :=
  liftAcc_enc hd hd a b

variable {α β γ : Type} [Storage α] [Storage β] [Storage γ] {l : Layout} {t t' : Ty}
  {enc : α → Val} {enc' : β → Val} {bs₀ bs : Nat → Option Block}

/-- **The unary pointwise spec gives TorchLean's `Tensor.map`**, for every layout, types `t`,
`t'`, maps `enc`, `enc'`, blocks `src`, `dst`, widths `w`, `w'`, count `n`, shape `s`, tensor
`x` and element operation `g` whose value operation `op` takes `enc a` to `enc' (g a)`:
`Spec.map ... op bs₀ bs` and a source holding `x`'s first `n` entries in `bs₀` give a
destination holding the first `n` of `Tensor.map g x` in `bs`. -/
theorem holds_map {src dst w w' n : Nat} {s : Shape} {x : Tensor α s} {g : α → β}
    {op : Val → Option Val} (hop : ∀ a, op (enc a) = some (enc' (g a)))
    (hg : map l t t' src dst w w' n op bs₀ bs = true) (hx : Holds l t enc src w n x bs₀) :
    Holds l t' enc' dst w' n (Tensor.map g x) bs := by
  intro i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  rw [hx i hi, Option.bind_some, hop] at hj
  rw [Tensor.map_apply]
  exact of_decide_eq_true hj

/-- **The binary pointwise spec gives TorchLean's `Tensor.zipWith`**, for every layout, type
`t`, maps `enc`, `enc'` (one type), blocks `a`, `b`, `dst`, width `w`, count `n`, shape `s`,
tensors `x`, `y` and element operation `g` whose value operation `op` takes `enc u`, `enc v` to
`enc' (g u v)`: `Spec.map2 ... op bs₀ bs` and sources holding `x`'s and `y`'s first `n` entries
in `bs₀` give a destination holding the first `n` of `Tensor.zipWith g x y` in `bs`. -/
theorem holds_map2 {a b dst w n : Nat} {s : Shape} {x y : Tensor α s} {g : α → α → β}
    {op : Val → Val → Option Val} (hop : ∀ u v, op (enc u) (enc v) = some (enc' (g u v)))
    (hg : map2 l t a b dst w n op bs₀ bs = true) (hx : Holds l t enc a w n x bs₀)
    (hy : Holds l t enc b w n y bs₀) : Holds l t enc' dst w n (Tensor.zipWith g x y) bs := by
  intro i hi
  have hj := List.all_eq_true.1 hg _ (List.mem_range.2 hi)
  rw [hx i hi, Option.bind_some, hy i hi, Option.bind_some, hop] at hj
  rw [Tensor.zipWith_apply]
  exact of_decide_eq_true hj

end Spec

variable {α β : Type} [Storage α] [Storage β] {prog : Program} {fn : Func} {L : Launch}
  {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **A kernel sound for the unary pointwise spec is sound for TorchLean's `Tensor.map`**, for
every program, kernel, launch, arguments, memory, admission, layout `l`, types `t`, `t'`, maps
`enc`, `enc'`, reading `dec` with `dec (enc a) = some a`, blocks, widths, count `n`, element
operation `g`, shape `s` and blocks `bs₀`: `Kernel.Sound` at
`Spec.map l t t' src dst w w' n (lift dec enc' g) bs₀` gives it at "whenever the source holds
`x`'s first `n` entries in `bs₀`, the destination holds the first `n` of `Tensor.map g x`"
(`Spec.holds_map`). -/
theorem Kernel.Sound.unary {src dst w w' n : Nat} {s : Shape} {bs₀ : Nat → Option Block}
    (l : Layout) (t t' : Ty)
    (enc : α → Val) (enc' : β → Val) {dec : Val → Option α} {g : α → β}
    (hd : ∀ a, dec (enc a) = some a)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.map l t t' src dst w w' n (Spec.lift dec enc' g) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x : Tensor α s,
      Spec.Holds l t enc src w n x bs₀ → Spec.Holds l t' enc' dst w' n (Tensor.map g x) bs) :=
  h.imp fun _ hb _ => Spec.holds_map (Spec.lift_enc hd) hb

/-- **A kernel sound for the binary pointwise spec is sound for TorchLean's
`Tensor.zipWith`**, for every program, kernel, launch, arguments, memory, admission, layout `l`,
type `t`, maps `enc`, `enc'`, reading `dec` with `dec (enc a) = some a`, blocks, width, count
`n`, element operation `g`, shape `s` and blocks `bs₀`: `Kernel.Sound` at
`Spec.map2 l t a b dst w n (lift2 dec enc' g) bs₀` gives it at "whenever the sources hold `x`'s
and `y`'s first `n` entries in `bs₀`, the destination holds the first `n` of
`Tensor.zipWith g x y`"
(`Spec.holds_map2`). -/
theorem Kernel.Sound.zipWith {a b dst w n : Nat} {s : Shape} {bs₀ : Nat → Option Block}
    (l : Layout) (t : Ty)
    (enc : α → Val) (enc' : β → Val) {dec : Val → Option α} {g : α → α → β}
    (hd : ∀ a, dec (enc a) = some a)
    (h : Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun bs => Spec.map2 l t a b dst w n (Spec.lift2 dec enc' g) bs₀ bs = true)) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun bs => ∀ x y : Tensor α s,
      Spec.Holds l t enc a w n x bs₀ → Spec.Holds l t enc b w n y bs₀ →
        Spec.Holds l t enc' dst w n (Tensor.zipWith g x y) bs) :=
  h.imp fun _ hb _ _ hx hy => Spec.holds_map2 (Spec.lift2_enc hd) hb hx hy

end MojoProof.Sem
