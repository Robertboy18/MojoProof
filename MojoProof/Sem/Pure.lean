import MojoProof.Sem.Eval
import MojoProof.Sem.Float

/-!
# Values of the pure intrinsics

The values of the intrinsics of `Pure` (MojoProof/LLVM/Intrinsic.lean), functions of their
arguments alone: no memory, no other thread, no float choice. `Pure.run` is what a call of one
gives (MojoProof/Sem/Thread.lean, `intrinsic`): `llvm.assume` no value, or undefined behavior when
its condition is not true; every other member its value `Pure.val`, which holds no pointer
(`Val.flat`). Each value follows the text quoted in its docstring: LLVM's Language Reference for
the `llvm.*` members, the PTX ISA 9.5 for `llvm.nvvm.prmt`; floats only through FloatLib
(`Model.classify`, `Model.copySign`).

On every member, using `undef` is unsupported and a poison operand gives poison (LangRef,
"Poison Values": "Most instructions return 'poison' when one of their arguments is 'poison'"),
lane by lane where the operation is.

Proved: `Pure.run_flat`, a value `run` gives is `Val.flat` (words, poison or `undef` lanes, at most
two levels of vectors and aggregates, no pointer), and `Pure.run_val`, on every member but
`assume`, `run` is `val`'s value.
-/

namespace MojoProof.Sem

open FloatLib.Floats.Formats.BinaryInterchange LLVM

/-- A word, poison or `undef`: a scalar that is no pointer. -/
def Val.leaf : Val → Bool
  | .bits .. | .poison | .undef => true
  | _ => false

/-- A scalar of `Val.leaf`, a vector of them, or an aggregate of them and of vectors of them: a
value with no pointer, of the shapes `Pure.val` gives. -/
def Val.flat : Val → Bool
  | .vec xs => xs.all Val.leaf
  | .agg xs => xs.all fun
    | .vec ys => ys.all Val.leaf
    | y => y.leaf
  | x => x.leaf

/-- The words of width `w` of values `xs`, or `none` if one is poison; using `undef`, or a value
that is no such word, is unsupported. -/
def wordsOf (w : Nat) : List Val → Except Fault (Option (List (BitVec w)))
  | [] => pure (some [])
  | x :: xs => do
    let r ← wordsOf w xs
    match x with
    | .bits w' b =>
      if h : w' = w then pure (r.map (b.cast h :: ·))
      else throw (.unsupported "a pure intrinsic's operand of the wrong width")
    | .poison => pure none
    | .undef => throw (.unsupported "use of undef")
    | _ => throw (.unsupported "a pure intrinsic's operand that is no word")

/-- `prmt.b32 d, a, b, c` in its generic form on the words `a`, `b`, `c` (PTX ISA 9.5, section
9.7.10.7, Description: "In the generic form (no mode specified), the permute control consists of
four 4-bit selection values. The bytes in the two source registers are numbered from 0 to 7:
{b, a} = {{b7, b6, b5, b4}, {b3, b2, b1, b0}}. For each byte in the target register, a 4-bit
selection value is defined. The 3 lsbs of the selection value specify which of the 8 source bytes
should be moved into the target position. The msb defines if the byte value should be copied, or
if the sign (msb of the byte) should be replicated over all 8 bits of the target position (sign
extend of the byte value); msb=0 means copy the literal value; msb=1 means replicate the sign";
Semantics: "tmp64 = (b<<32) | a; ... ctl[0] = (c >> 0) & 0xf; ... tmp[07:00] = ReadByte( mode,
ctl[0], tmp64 )"), the selection of target byte `i` being `c`'s bits `4i` to `4i + 3`. -/
def prmtWord (a b c : Nat) : Nat :=
  let t := b * 2 ^ 32 + a
  (List.range 4).foldl (fun acc i =>
    let sel := c / 16 ^ i % 16
    let y := t / 256 ^ (sel % 8) % 256
    let y := if sel / 8 = 1 then (if y / 128 = 1 then 255 else 0) else y
    acc + y * 256 ^ i) 0

/-- The reduction `o` of words (`RedOp`; LangRef, "'llvm.vector.reduce.add.*' Intrinsic": "do an
integer ADD reduction of a vector", and so for `mul`, `or` and `xor`): wrapping sums and
products, as LLVM's integers are. -/
def _root_.MojoProof.LLVM.RedOp.fold {w : Nat} : RedOp → List (BitVec w) → BitVec w
  | .or, xs => xs.foldl (· ||| ·) 0
  | .xor, xs => xs.foldl (· ^^^ ·) 0
  | .add, xs => xs.foldl (· + ·) 0
  | .mul, xs => xs.foldl (· * ·) 1

/-- The bit of LLVM's `is.fpclass` test for a class ("'llvm.is.fpclass' Intrinsic": "each bit in
which specifies floating-point class: 0 Signaling NaN, 1 Quiet NaN, 2 Negative infinity,
3 Negative normal, 4 Negative subnormal, 5 Negative zero, 6 Positive zero, 7 Positive subnormal,
8 Positive normal, 9 Positive infinity"). -/
def classBit : FloatLib.Numerics.IEEEClass → Nat
  | .signalingNaN => 0 | .quietNaN => 1 | .negativeInfinity => 2 | .negativeNormal => 3
  | .negativeSubnormal => 4 | .negativeZero => 5 | .positiveZero => 6
  | .positiveSubnormal => 7 | .positiveNormal => 8 | .positiveInfinity => 9

/-- `is.fpclass` of a float scalar `x` of type `t` with test `m`: whether the bit of its class
(FloatLib's `Model.classify`, which reads the class without quieting a NaN) is set in `m`. -/
def fpclass (t : FloatTy) (m : Nat) : Val → Except Fault Val
  | .poison => pure .poison
  | .undef => throw (.unsupported "use of undef")
  | x => match x.float? t with
    | some a => pure (.ofBool (m.testBit (classBit (Model.classify a))))
    | none => throw (.unsupported "is.fpclass of a float operand of the wrong type")

/-- `copysign` of float scalars of type `t`: FloatLib's `Model.copySign` ("'llvm.copysign.*'
Intrinsic": "return a value with the magnitude of the first operand and the sign of the second
operand", "The returned value is completely identical to the first operand except for the sign
bit; in particular, if the input is a NaN, then the quiet/signaling bit and payload are perfectly
preserved"). -/
def copySignV (t : FloatTy) : Val → Val → Except Fault Val :=
  strict2 fun x y => match x.float? t, y.float? t with
    | some a, some b => pure (.ofFloat t (Model.copySign a b))
    | _, _ => throw (.unsupported "copysign of a float operand of the wrong type")

/-- The value of a member of `Pure` on the argument values (a fault for a member or argument list
the semantics gives no value):

* `prmt` (`prmtWord`);
* `vector.insert` ("'llvm.vector.insert' Intrinsic": "The elements of vec starting at idx are
  overwritten with subvec. Elements idx through (idx + num_elements(subvec) - 1) must be valid vec
  indices. If this condition cannot be determined statically but is false at runtime, then the
  result vector is a poison value"; an index that is not a multiple of the subvector's length,
  which "idx must be a constant multiple of subvec's known minimum vector length" excludes, is
  unsupported);
* the reductions (`RedOp.fold`), poison if an element is;
* `is.fpclass` (`fpclass`) lane by lane;
* `interleave<k>` ("'llvm.vector.interleave2/3/4/5/6/7/8' Intrinsic": "constructs a vector by
  interleaving all the input vectors"; "<6 x i32> llvm.vector.interleave3.v6i32(<2 x i32> <i32 0,
  i32 3>, <2 x i32> <i32 1, i32 4>, <2 x i32> <i32 2, i32 5>) ; ==> <6 x i32> <i32 0, i32 1, i32
  2, i32 3, i32 4, i32 5>"): element `j * k + i` is element `j` of operand `i`;
* `deinterleave<k>` ("deinterleave adjacent lanes into 2 through to 8 separate vectors"; "{<2 x
  i64>, <2 x i64>} llvm.vector.deinterleave2.v4i64(<4 x i64> <i64 0, i64 1, i64 2, i64 3>); ==>
  {<2 x i64> <i64 0, i64 2>, <2 x i64> <i64 1, i64 3>}"): element `j` of result `i` is element
  `j * k + i`;
* `vector.splice.left` and `.right` ("construct a vector by concatenating two vectors together,
  shifting the elements left by offset, and extracting the lower half", and right by offset
  extracting the upper half; "llvm.vector.splice.right(<A,B,C,D>, <E,F,G,H>, 1); ==>
  <A,B,C,D,E,F,G,H> ==> <_,A,B,C,D,E,F,G> ==> <D,E,F,G>"; "if offset > N then the result is a
  poison value"); a poison offset gives a poison vector;
* `copysign` (`copySignV`) lane by lane.

`assume` has no value (`Pure.run`). -/
def _root_.MojoProof.LLVM.Pure.value : Pure → List Val → Except Fault Val
  | .prmt, [a, b, c] => do
    match ← wordsOf 32 [a, b, c] with
    | some [a, b, c] => pure (.bits 32 (BitVec.ofNat 32 (prmtWord a.toNat b.toNat c.toNat)))
    | _ => pure .poison
  | .insert _ _, [.vec xs, .vec ys, .bits _ k] =>
    if ys.length = 0 ∨ k.toNat % ys.length ≠ 0 then
      throw (.unsupported "vector.insert at an index that is no multiple of the subvector's length")
    else if k.toNat + ys.length ≤ xs.length then
      pure (.vec (xs.take k.toNat ++ ys ++ xs.drop (k.toNat + ys.length)))
    else pure (.vec (List.replicate xs.length .poison))
  | .reduce o (.vec _ (.int w)), [.vec xs] => do
    match ← wordsOf w xs with
    | some ws => pure (.bits w (o.fold ws))
    | none => pure .poison
  | .isFpclass t, [x, .bits _ m] => match t.elt with
    | .fp ft => lanes (fun _ => fpclass ft m.toNat) x
    | _ => throw (.unsupported "is.fpclass of a non-float")
  | .interleave k _, xs => do
    let vs ← xs.mapM fun
      | .vec ys => pure ys
      | _ => throw (.unsupported "vector.interleave of a non-vector")
    let n := (vs.headD []).length
    if vs.length = k ∧ vs.all (·.length = n) then
      pure (.vec ((List.range n).flatMap fun j => vs.map (·.getD j .poison)))
    else throw (.unsupported "vector.interleave of vectors of different lengths")
  | .deinterleave k _, [.vec xs] =>
    if 0 < k ∧ xs.length % k = 0 then
      pure (.agg ((List.range k).map fun i =>
        .vec ((List.range (xs.length / k)).map fun j => xs.getD (j * k + i) .poison)))
    else throw (.unsupported "vector.deinterleave of a vector of a length no multiple of k")
  | .splice r _, [.vec xs, .vec ys, off] =>
    if xs.length = ys.length then
      match off with
      | .bits _ o =>
        let n := xs.length
        if n < o.toNat then pure (.vec (List.replicate n .poison))
        else pure (.vec (((xs ++ ys).drop (if r then n - o.toNat else o.toNat)).take n))
      | .poison => pure (.vec (List.replicate xs.length .poison))
      | _ => throw (.unsupported "vector.splice with an offset that is no word")
    else throw (.unsupported "vector.splice of vectors of different lengths")
  | .copysign t, [x, y] => match t.elt with
    | .fp ft => lanes2 (fun _ => copySignV ft) x y
    | _ => throw (.unsupported "copysign of a non-float")
  | _, _ => throw (.unsupported "pure intrinsic call with ill-typed arguments")

/-- The value of a member of `Pure`, `Pure.value`, checked to be `Val.flat` (it always is on the
argument values the importer's types allow; a pointer element is unsupported). -/
def _root_.MojoProof.LLVM.Pure.val (p : Pure) (xs : List Val) : Except Fault Val := do
  let v ← p.value xs
  if v.flat then pure v else throw (.unsupported "a pure intrinsic's value with a pointer")

/-- `llvm.assume` of the condition `c` ("'llvm.assume' Intrinsic", Semantics: "The intrinsic
allows the optimizer to assume that the provided condition is always true whenever the control
flow reaches the intrinsic call. ... If the condition is violated during execution, the behavior
is undefined"): a true `i1` completes, a false one or poison is undefined behavior; using `undef`
is unsupported. -/
def assumeOk : List Val → Except Fault Unit
  | [.bits 1 b] => if b = 1 then pure () else throw (.ub "llvm.assume of a false condition")
  | [.poison] => throw (.ub "llvm.assume of poison")
  | [.undef] => throw (.unsupported "use of undef")
  | _ => throw (.unsupported "llvm.assume with ill-typed arguments")

/-- Whether a call of a member of `Pure` has a value: every member but `assume`. -/
def _root_.MojoProof.LLVM.Pure.valued : Pure → Bool
  | .assume => false
  | _ => true

/-- What a call of a member of `Pure` gives on the argument values: for `assume` no value
(`assumeOk`), for every other member its value `Pure.val`. -/
def _root_.MojoProof.LLVM.Pure.run : Pure → List Val → Except Fault (Option Val)
  | .assume, xs => (assumeOk xs).map fun _ => none
  | p, xs => (p.val xs).map some

/-- **On every member but `assume`, `run` is `val`'s value**, on every argument list. -/
theorem _root_.MojoProof.LLVM.Pure.run_val {p : Pure} (h : p.valued = true)
    (xs : List Val) : p.run xs = (p.val xs).map some := by
  cases p <;> first | rfl | simp [Pure.valued] at h

/-- A value `Pure.val` gives is `Val.flat`, for every member and argument list. -/
theorem _root_.MojoProof.LLVM.Pure.val_flat {p : Pure} {xs : List Val} {v : Val}
    (h : p.val xs = .ok v) : v.flat = true := by
  unfold Pure.val at h
  cases e : p.value xs with
  | error => simp [e, bind, Except.bind] at h
  | ok u =>
    simp only [e, bind, Except.bind] at h
    split at h
    · rename_i hf
      simp only [pure, Except.pure, Except.ok.injEq] at h
      exact h ▸ hf
    · simp [throw, throwThe, MonadExceptOf.throw] at h

/-- **A value `Pure.run` gives is `Val.flat`**: it names no pointer, for every member and
argument list. -/
theorem _root_.MojoProof.LLVM.Pure.run_flat {p : Pure} {xs : List Val} {v : Val}
    (h : p.run xs = .ok (some v)) : v.flat = true := by
  cases hp : p.valued
  · cases p <;> simp [Pure.valued] at hp
    simp only [Pure.run] at h
    cases e : assumeOk xs <;> simp [e, Except.map] at h
  · rw [Pure.run_val hp] at h
    cases e : p.val xs with
    | error => simp [e, Except.map] at h
    | ok w =>
      simp only [e, Except.map, Except.ok.injEq, Option.some.injEq] at h
      exact h ▸ Pure.val_flat e

end MojoProof.Sem
