import MojoProof.Sem.Float
import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Runtime
import FloatLib.Numerics.Enclosure.Elementary.Runtime

/-!
# The approximate functions `ex2`, `lg2` and `sqrt` of binary32 under `.ftz`

PTX ISA 9.5 documents `ex2.approx.ftz.f32` (section 9.7.3.21), `lg2.approx.ftz.f32` (9.7.3.20)
and `sqrt.approx.ftz.f32` (9.7.3.15) by an error bound, a table of special inputs, and the rule
that `.ftz` "flushes subnormal inputs and results to sign-preserving zero". None names one result
word, so the semantics gives each a relation, `approxOk f x w` (`w` is a result PTX allows for the
operand `x`), and takes the word from the step's oracle as `rsqrt` does (`MojoProof.Sem.rsqrt`):
`approx f x n` is the word of bits `n` when it meets the relation, else `approxFallback f x`.
Every word the relation allows is a value (`approx_toNatBits`).

* `ex2`: "The maximum ulp error is 2 ulp from correctly rounded result across the full range of
  inputs." The relation (`ex2Window`) takes the correctly rounded result `r` of `2 ^ a`, FloatLib's
  nearest-even rounding of the real that the exact comparator `ex2Cmp a` orders (`ex2Cmp_eq` in
  MojoProof/Sem/ApproxReal.lean: `2 ^ a`; FloatLib's
  `FloatLib.Floats.Formats.BinaryInterchange.Model.ComparisonRounding.round_roundsTo`), and
  allows the words at most two places from `r` in the order of binary32 words (`ord`, with both
  zeros at one place), each flushed when subnormal. The fallback is `r` flushed, which meets it
  (`approxOk_approx_ex2`), so the values are exactly the words the relation allows.
* `lg2`: "The maximum absolute error is 2-22 when the input operand is in the range (0.5, 2). For
  positive finite inputs outside of this interval, maximum relative error is 2-22." The relation
  bounds the word against `log₂ a` through the comparator `lg2Cmp a`, which decides from
  FloatLib's enclosures of `log a` and `log 2` (`FloatLib.Numerics.Enclosure.log`) and answers
  `.eq` when they leave the comparison open (`lg2Cmp_sound` in MojoProof/Sem/ApproxReal.lean: a
  `.lt` or `.gt` is the exact ordering). Each bound is checked with `between`, which passes an
  open comparison, so the relation admits every word PTX's bounds allow (`between_of_mem`) and
  also the words whose bounds miss `log₂ a` by less than the enclosures' width (below `2 ^ -50`
  at the operands the tests measure). The fallback is the nearest-even rounding of `lg2Mid a`,
  the enclosures' midpoint quotient, flushed.
* `sqrt`: "The maximum relative error over the entire positive finite floating-point range is
  2-23." The relation is a comparison of rationals (`sqrtNear_iff`), and the fallback FloatLib's
  correctly rounded `Model.sqrt`.

For `lg2` and `sqrt` no theorem here shows that the fallback meets the relation (the nearest-even
rounding is within relative error `2 ^ -24` of the value it rounds in the normal range, which
both bounds allow, but that is not proved here), so their values are the words the relation
allows and the fallback.

`ex2Cmp a q` is exact: it compares `2 ^ num a` with `q ^ den a`, so its cost grows with the
operand's denominator and is out of reach for an operand with a long fraction (`2 ^ -100` has
denominator `2 ^ 100`). `lg2Cmp a q` costs two series of degree `lg2Deg` in rationals of the
operand's size and products of `q` with them, a cost polynomial in the bit lengths of `a` and
`q`, for every operand and bound. `Kernel.admitsRun` (MojoProof/Kernels/SafeRun.lean) evaluates
both when a run reaches the call; the block checker refuses the call (MojoProof/Sym/Rules.lean).

The theorems about the comparators in the reals (`ex2Cmp_eq`, `lg2Cmp_sound`, `between_iff`,
`between_of_mem`) are in
MojoProof/Sem/ApproxReal.lean, which imports `Real.logb` and FloatLib's directed roundings; the
semantics (MojoProof/Sem/Thread.lean) imports this module only.

That the intrinsic or inline-assembly call is the PTX instruction and that the hardware meets the
documented bounds is trusted (docs/TRUST.md, T32).
-/

namespace MojoProof.Sem

open FloatLib FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange LLVM

/-! ## Exact comparators -/

/-- The exact comparator of `2 ^ a` (`ex2Cmp_eq`): `2 ^ a` is positive, and for `q > 0` it
compares with `q` as `2 ^ num a` with `q ^ den a`. -/
def ex2Cmp (a q : ℚ) : _root_.Ordering :=
  if q ≤ 0 then .gt else cmp ((2 : ℚ) ^ a.num) (q ^ a.den)

/-- The degree of the series of FloatLib's logarithm enclosures that `lg2Cmp` and `lg2Mid` use
(`FloatLib.Numerics.Enclosure.log`): each of its two series in `t = (x - 1) / (x + 1)`, with
`x` in `[1, 2]` after FloatLib's reduction, has the remainder bound `|t| ^ 41 / (1 - |t|)`, below
`2 ^ -63` for `|t| ≤ 1 / 3`. -/
def lg2Deg : Nat := 40

/-- The comparator of `log₂ a` for `a > 0` (`lg2Cmp_sound`), bounded: with FloatLib's
enclosures `I` of `log a` and `J` of `log 2` at degree `lg2Deg`, `.lt` when `I`'s upper end is
below both `q · J.lo` and `q · J.hi` (so `log a < q · log 2`), `.gt` when both are below `I`'s
lower end, and `.eq` otherwise, also when the enclosures leave the comparison open. -/
def lg2Cmp (a q : ℚ) : _root_.Ordering :=
  let I := FloatLib.Numerics.Enclosure.log a lg2Deg
  let J := FloatLib.Numerics.Enclosure.log 2 lg2Deg
  if I.hi < q * J.lo && I.hi < q * J.hi then .lt
  else if q * J.lo < I.lo && q * J.hi < I.lo then .gt else .eq

/-- The quotient of the midpoints of FloatLib's enclosures of `log a` and of `log 2` at degree
`lg2Deg`, a rational near `log₂ a` for `a > 0`, which `approxFallback` rounds. -/
def lg2Mid (a : ℚ) : ℚ :=
  let I := FloatLib.Numerics.Enclosure.log a lg2Deg
  let J := FloatLib.Numerics.Enclosure.log 2 lg2Deg
  (I.lo + I.hi) / (J.lo + J.hi)

/-- Whether the real number that the comparator `c` orders lies in `[lo, hi]` (`between_iff`), or,
for a comparator that answers `.eq` when undecided, whether the comparator leaves that open
(`between_of_mem`). -/
def between (c : ℚ → _root_.Ordering) (lo hi : ℚ) : Bool := c lo != .lt && c hi != .gt

/-! ## The order of binary32 words, and flushing -/

/-- A word with a subnormal value flushed to the zero of its sign (`.ftz`); every other word
itself. -/
def ftz (w : Model .binary32) : Model .binary32 :=
  if w.isSubnormal then (if w.signBit then Model.negZero _ else Model.posZero _) else w

/-- The place of a binary32 word in the order of the words that are not NaNs: its bits for a
positive sign, minus its bits without the sign for a negative one, so `±0` are both at `0`, `+∞`
is at `0x7f800000`, and neighbouring finite words are one place apart (one ulp). -/
def ord (w : Model .binary32) : Int :=
  if w.signBit then -((w.toNatBits % 2 ^ 31 : Nat) : Int) else (w.toNatBits : Int)

/-- The word at place `o` (`ord`), with `o` clamped to the places of `-∞` and `+∞`, and `+0` at
place `0`. -/
def ofOrd (o : Int) : Model .binary32 :=
  let o := max (-0x7f800000) (min o 0x7f800000)
  if 0 ≤ o then Model.ofNatBits o.toNat else Model.ofNatBits (2 ^ 31 + (-o).toNat)

/-- The words within two ulp of the word `r`: those at most two places from `r` (`ord`), each
flushed (`ftz`); listed from two places below `r` to two above. -/
def ex2Window (r : Model .binary32) : List (Model .binary32) :=
  [-2, -1, 0, 1, 2].map fun d => ftz (ofOrd (ord r + d))

/-! ## The relations -/

/-- The absolute error bound `2 ^ -22` of `lg2.approx.f32` on `(1/2, 2)`, which is also its
relative error bound outside that interval (PTX ISA 9.5, section 9.7.3.20). -/
def lg2Err : ℚ := 1 / 2 ^ 22

/-- The relative error bound `2 ^ -23` of `sqrt.approx.f32` (PTX ISA 9.5, section 9.7.3.15). -/
def sqrtErr : ℚ := 1 / 2 ^ 23

/-- `b` is within relative error `sqrtErr` of `√a`, in rationals (`sqrtNear_iff`): `0 ≤ b` and
`(1 - sqrtErr)² a ≤ b² ≤ (1 + sqrtErr)² a`. -/
def sqrtNear (a b : ℚ) : Bool :=
  0 ≤ b && (1 - sqrtErr) ^ 2 * a ≤ b * b && b * b ≤ (1 + sqrtErr) ^ 2 * a

/-- For a positive rational `a`: `sqrtNear a b` holds exactly when `b` is within relative error
`sqrtErr` of `√a`, in the reals. -/
theorem sqrtNear_iff {a b : ℚ} (ha : 0 < a) :
    sqrtNear a b = true ↔ |(b : ℝ) - √(a : ℝ)| ≤ sqrtErr * √(a : ℝ) := by
  have ha' : (0 : ℝ) < a := by exact_mod_cast ha
  have s0 : 0 < √(a : ℝ) := Real.sqrt_pos.2 ha'
  have sq : √(a : ℝ) ^ 2 = a := Real.sq_sqrt ha'.le
  have e1 : (0 : ℝ) ≤ 1 - sqrtErr := by norm_num [sqrtErr]
  have lo : ((1 - (sqrtErr : ℝ)) * √(a : ℝ)) ^ 2 = (1 - sqrtErr) ^ 2 * a := by rw [mul_pow, sq]
  have hi : ((1 + (sqrtErr : ℝ)) * √(a : ℝ)) ^ 2 = (1 + sqrtErr) ^ 2 * a := by rw [mul_pow, sq]
  have p0 : (0 : ℝ) ≤ (1 - sqrtErr) * √(a : ℝ) := mul_nonneg e1 s0.le
  have p1 : (0 : ℝ) ≤ (1 + sqrtErr) * √(a : ℝ) := mul_nonneg (by norm_num [sqrtErr]) s0.le
  simp only [sqrtNear, Bool.and_eq_true, decide_eq_true_eq, ← Rat.cast_le (K := ℝ)]
  push_cast
  rw [abs_le, ← pow_two, ← lo, ← hi]
  constructor
  · rintro ⟨⟨hb, h1⟩, h2⟩
    have l1 := (pow_le_pow_iff_left₀ p0 hb two_ne_zero).1 h1
    have l2 := (pow_le_pow_iff_left₀ hb p1 two_ne_zero).1 h2
    constructor <;> nlinarith
  · rintro ⟨h1, h2⟩
    have l1 : (1 - (sqrtErr : ℝ)) * √(a : ℝ) ≤ b := by nlinarith
    have hb : (0 : ℝ) ≤ b := le_trans p0 l1
    exact ⟨⟨hb, pow_le_pow_left₀ p0 l1 2⟩, pow_le_pow_left₀ hb (by nlinarith) 2⟩

/-- The `lg2.approx.ftz.f32` contract at the positive normal operand `a`, on a word `w` with
rational value `b`, for the comparator `c` of `log₂ a`, each bound checked by `between c`: for
`1/2 < a < 2`, either `w` is a normal word within `lg2Err` of `log₂ a`, or `w` is `+0` and
`log₂ a` is within `lg2Err` of a real in `[0, 2 ^ -126]`, or `-0` and within `lg2Err` of one in
`[-2 ^ -126, 0]` (a result within the bound below the normal range, flushed to the zero of its
sign; the ends `±2 ^ -126` are admitted too, more words than PTX's open ends); for other `a`, `w`
is a normal word within relative error `lg2Err` of `log₂ a`: `log₂ a` lies between
`b / (1 + lg2Err)` and `b / (1 - lg2Err)`. For a comparator that answers `.eq` when undecided
(`lg2Cmp`) each bound passes when the comparison is open. -/
def lg2Near (c : ℚ → _root_.Ordering) (a b : ℚ) (w : Model .binary32) : Bool :=
  let m : ℚ := 1 / 2 ^ 126
  if w.isSubnormal then false
  else if 1 / 2 < a && a < 2 then
    if w.isZero then
      if w.signBit then between c (-(lg2Err + m)) lg2Err
      else between c (-lg2Err) (lg2Err + m)
    else between c (b - lg2Err) (b + lg2Err)
  else !w.isZero && between c (min (b / (1 + lg2Err)) (b / (1 - lg2Err)))
    (max (b / (1 + lg2Err)) (b / (1 - lg2Err)))

/-- Word `w` meets the contract of the approximate function `f` on operand `x` (PTX ISA 9.5,
sections 9.7.3.21, 9.7.3.20 and 9.7.3.15, each table of special inputs, and `.ftz`: a subnormal
`x` counts as the zero of its sign). A NaN `x` gives a NaN for each.
* `ex2`: `-∞` gives `+0`, `±0` give `+1`, `+∞` gives `+∞`, and a finite normal `x = a` a word of
  `ex2Window` of the nearest-even rounding of `2 ^ a` (`ex2Cmp`).
* `lg2`: `±0` give `-∞`, a negative nonzero `x` (`-∞` included) a NaN, `+∞` gives `+∞`, and a
  positive normal `x = a` a word with rational value `b` that `lg2Near` accepts.
* `sqrt`: `-0` gives `-0`, `+0` gives `+0`, a negative nonzero `x` a NaN, `+∞` gives `+∞`, and a
  positive normal `x = a` a word that is not subnormal with rational value `b` within relative
  error `sqrtErr` of `√a` (`sqrtNear`). -/
def approxOk (f : Approx) (x w : Model .binary32) : Bool :=
  if x.isNaN then w.isNaN
  else match f with
  | .ex2 =>
    if x.isInfinite then w == if x.signBit then Model.posZero .binary32 else Model.posInf .binary32
    else if x.isZero || x.isSubnormal then w == Model.posOne .binary32
    else match x.toRat? with
      | some a => (ex2Window (Model.ComparisonRounding.round .binary32 (ex2Cmp a))).any
          (·.toNatBits == w.toNatBits)
      | none => w.isNaN
  | .lg2 =>
    if x.isZero || x.isSubnormal then w == Model.negInf .binary32
    else if x.signBit then w.isNaN
    else if x.isInfinite then w == Model.posInf .binary32
    else match x.toRat?, w.toRat? with
      | some a, some b => lg2Near (lg2Cmp a) a b w
      | _, _ => false
  | .sqrt =>
    if x.isZero || x.isSubnormal then
      w == if x.signBit then Model.negZero .binary32 else Model.posZero .binary32
    else if x.signBit then w.isNaN
    else if x.isInfinite then w == Model.posInf .binary32
    else match x.toRat?, w.toRat? with
      | some a, some b => !w.isSubnormal && sqrtNear a b
      | _, _ => false

/-- The word `approx` returns when the oracle's word does not meet the contract: the NaN `x`
itself for a NaN; for `ex2`, the table's word at an infinite, zero or subnormal `x`, and the
middle word of `ex2Window`, the nearest-even rounding of `2 ^ a` flushed, at a finite normal
`x = a` (which meets the contract, `approxOk_approx_ex2`); for `lg2`, `-∞` at a zero or subnormal
`x`, the canonical NaN at a negative one, `+∞` at `+∞`, and the nearest-even rounding of
`lg2Mid a`, flushed, at a positive normal `x = a`; for `sqrt`, FloatLib's correctly rounded
`Model.sqrt` of `x` flushed (`ftz`), itself flushed. -/
def approxFallback (f : Approx) (x : Model .binary32) : Model .binary32 :=
  if x.isNaN then x
  else match f with
  | .ex2 =>
    if x.isInfinite then (if x.signBit then Model.posZero .binary32 else Model.posInf .binary32)
    else if x.isZero || x.isSubnormal then Model.posOne .binary32
    else match x.toRat? with
      | some a => ftz (ofOrd (ord (Model.ComparisonRounding.round .binary32 (ex2Cmp a))))
      | none => Model.canonicalNaN .binary32
  | .lg2 =>
    if x.isZero || x.isSubnormal then Model.negInf .binary32
    else if x.signBit then Model.canonicalNaN .binary32
    else if x.isInfinite then Model.posInf .binary32
    else match x.toRat? with
      | some a => ftz (Model.ComparisonRounding.round .binary32 (cmp (lg2Mid a)))
      | none => x
  | .sqrt => ftz (Model.sqrt (ftz x))

/-- The approximate function `f` of `x` with oracle number `n`: the word `n` if it meets the
contract (`approxOk`), else `approxFallback f x`. Every word that meets the contract is a value
(`approx_toNatBits`); for `ex2` the values are exactly those words (`approxOk_approx_ex2`). -/
def approx (f : Approx) (x : Model .binary32) (n : Nat) : Model .binary32 :=
  let w := Model.ofNatBits n
  if approxOk f x w then w else approxFallback f x

/-- For every binary32 word `w` that meets the contract of `f` on `x`, `approx` gives `w` under the
oracle number of its bits. -/
theorem approx_toNatBits {f : Approx} {x w : Model .binary32} (h : approxOk f x w = true) :
    approx f x w.toNatBits = w := by
  simp [approx, h]

/-- For every `x` and oracle number `n`, `ex2.approx.ftz.f32` of `x` meets its contract: a word of
the oracle that meets it is returned as it is, and the fallback meets it, the NaN `x` being a NaN,
the table's words being the table's, and the flushed rounding being `ex2Window`'s middle word. -/
theorem approxOk_approx_ex2 (x : Model .binary32) (n : Nat) :
    approxOk .ex2 x (approx .ex2 x n) = true := by
  unfold approx
  dsimp only
  split_ifs with h
  · exact h
  · have hc : (Model.canonicalNaN FloatFormat.binary32).isNaN = true := Model.isNaN_canonicalNaN rfl
    rcases hq : x.toRat? with _ | a <;> simp only [approxOk, approxFallback, hq] <;>
      split_ifs <;> simp_all [ex2Window]

end MojoProof.Sem
