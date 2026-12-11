import MojoProof.Kernels.FootIdxEval
import MojoProofTest.FootFcrs

/-!
# The read-only index bound on three kernels of the sweep

`Kernel.idxUb` (MojoProof/Kernels/FootRead.lean) at the index of each `getelementptr` an access
goes through, along each path of a kernel, with the guards `Kernel.pathAccs` reads its accesses
under (`Kernel.taken`, at the path's fuel `p.length + 1`, depth 64), on the sweep's IR files of
commit 483e1348 (`pathIdx`, `textIdx`; the paths are `textPaths`', MojoProofTest/FootGuard.lean).
Each check is by evaluation, of the one kernel or edit it names.

* `convText`, conv3d_transpose_qrscf_to_nk (bfloat16): thread `i = ctaid.x * ntid.x + tid.x`
  (64 bits) checks `icmp sge i64 i, 221184` and, when the check is false, reads the source at an
  index of `i` made by `udiv` and `urem` by the literals 576 and 192, `trunc` to 32 bits, `mul` by
  73728 and 384, `add` and `sext`, and writes the destination at `i`. Both indexes are at most
  221183 (`convBnd`): the read's is the plain intervals' sum `2 * 73728 + 191 * 384 + 383`, with
  no obligation, and the guard's bound comes before the global index's own.
* `MojoProofTest.FootFcrs.fcrsText`, _fcrs_to_krsc at width 1 (float32), with the scalars
  channels `c` (`%2`), taps `rs` (`%3`) and vectors `n` (`%4`): thread `i = ctaid.x * 256 + tid.x`
  (32 bits) checks `icmp uge i32 i, n` and reads the source at the Euclid form
  `(i / d) * d + ((i % d) % c) * rs + (i % d) / c` for `d = c * rs`, each divisor kept nonzero by
  `select (x == 0) 1 x` and each quotient and remainder set to 0 by a `select` when its divisor
  is 0, then `zext` to 64 bits. Its bound `fcrsLoad` is a term of the three scalars, at most
  `((n - 1) / d) * d + d - 1` (`⌈n / d⌉ * d - 1`) at every `1 ≤ c, rs ≤ 6` and `1 ≤ n ≤ 80`, and
  equal to it there, with its obligations (the products below `2 ^ 32`) holding: at `c = 3`,
  `rs = 9`, `n = 108`, 107. The source (cudnn_filter.mojo's fcrs_to_krsc) launches it with `n`
  the filter's element count and `c * rs` the product of its last three extents, so `d` divides
  `n` at every launch it makes and the bound is `n - 1` (checked at `n = k * c * rs`). The write
  at `zext i` is at most `n - 1`.

The first `udiv` written `sdiv` keeps both bounds (its operands below the sign bit); `sdiv` by
-576, a word at or above the sign bit, is refused.

The first `udiv` under a `select` on `icmp ult` (`Kernel.IdxBnd.join`) keeps both bounds when the
other arm is the literal 0 or the `udiv` itself; with the arm 1 the read is refused.
The `udiv` plus `ashr (xor %12, 576), 63`, exactly 0, keeps both bounds; the `ashr` by 62 and
`xor %12, -1` are refused. The first `urem` as the signed remainder
`%12 - sdiv(%12, 576) * 576` (`Kernel.sremBnd`) keeps both bounds; a product by 575, the `sdiv`
of another register and the divisor -576 are refused. The first `udiv` under a `select` of arm 1
on a known-false condition (`Kernel.idxCond`: `icmp slt` of a word below the sign bit, an `xor`
of two, an `and` with one) keeps both bounds; `icmp slt %12, 1`, an `and` of two conditions the
rule does not read and an `xor` with one are refused. The tests also evaluate `Kernel.xorHi`'s
bounds of closed terms and of a term naming an argument, and state the `xor` rule's earlier lemma
as an `example` of `Kernel.intBits_xor`.

Edits that the rules refuse, the read's bound `none` (the write's kept):
* a `udiv` by the product `c * rs` itself, not kept nonzero (a divisor that may be 0);
* conv's `mul i32 %33, 384` by `2 ^ 25` (a product of literals at or above `2 ^ 32`: it wraps);
* the remainder written `i - (i / d) * c` with the quotient the `udiv` itself, in either order
  of the product (`Kernel.remBnd` reads a product by the quotient's divisor only).

The remainder written `i - (i / d) * d` with the quotient the `udiv` itself (`Kernel.remQuotU`),
in either order of the product, keeps the `urem`'s bound (107 at `c = 3`, `rs = 9`, `n = 108`).

The remainder by another divisor, `i % c` for `i % d`, is not refused: `urem` by a nonzero `c` is
below `c` whatever the dividend, and the bound is the smaller `((n - 1) / d) * d + (c - 1) * rs`
(99 at `c = 3`, `rs = 9`, `n = 108`).

`filterText`, conv2d_transpose_filter_to_nk (bfloat16), with the scalars `%2` to `%6`: thread
`i` (64 bits) checks `icmp sge i64 i, sext %5 * sext %6`, then writes each remainder of its index
as `x - (x / d) * d` in 64 bits (`Kernel.remBnd`'s form: the quotient `zext` of
`select (d == 0) 0 (udiv (trunc x) (select (d == 0) 1 d))`, a 32-bit `udiv`), three times, by
`%6`, `%3 * %4` and `%4`, checks the first remainder against `%2 * %3 * %4` (signed) and reads
the source at `q₁ * 20480 + q₂ * 4096 + x₂ * 64 + q` (32 bits) of the quotients `q`, `q₁`, `q₂`
and the last remainder `x₂`. Its read's bound, a
term of the five scalars with obligations, is the maximum of the read's index over the threads
(`filterIndex`, in `Nat` arithmetic: no operation wraps at these arguments) at each of 36
argument lists (`%2` from 1 to 4, `%3` from 2 to 4, `%4` from 3 to 5); its writes, at the global
index under the first check taken as false, are at most `%5 * %6 - 1`. Refused, the read's bound
`none`: the first product by `sext %5` (not the divisor `%6` the `select`s test), and the first
`sub` from `%30` (not the `udiv`'s dividend).

`nswText`: a read at `zext (add nsw i8 127, 1)`, under the global index's check. The `add` wraps
signed, so the index is `poison`, not a word; its bound is the exact 128, which bounds no value
(`Kernel.IdxBnd.Holds` says nothing of an operand that is not a word).
-/

namespace MojoProofTest.FootIdx

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard
  MojoProofTest.FootFcrs

/-- conv3d_transpose_qrscf_to_nk's IR (bfloat16), of the sweep's commit 483e1348. -/
def convText : String := include_str "../tests/sweep/483e1348/\
  test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll"

/-- The bound `Kernel.idxUb` gives an access of effect `e` of the block heading `ctx`, under the
guards `gs`, at depth `d`: whether it is a store, and the bound of the index of the
`getelementptr` its pointer is (`Kernel.nodeOf`); `none` for every other effect and pointer. -/
def effIdx (P : Program) (fn : Func) (fuel d : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (e : SEff) : Option (Bool × Option Kernel.IdxBnd) :=
  let idx (st : Bool) (p : SVal) := match Kernel.nodeOf fuel ctx p with
    | some (ctx₁, .gep _ _ _ i) => some (st, Kernel.idxUb P fn fuel gs d ctx₁ i)
    | _ => none
  match e with
  | .load _ _ p => idx false p
  | .store _ _ _ p => idx true p
  | _ => none

/-- The bounds of a path's accesses (`effIdx`), for the summaries `pre` before it and the guards
`gs` taken before it, each block's under the guards before it as `Kernel.pathAccs` takes them. -/
def pathIdx (P : Program) (fn : Func) (fuel d : Nat) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      List (Bool × Option Kernel.IdxBnd)
  | _, _, [] => []
  | pre, gs, (_, _, S) :: rest =>
    S.effs.filterMap (effIdx P fn fuel d (S :: pre) gs) ++
      pathIdx P fn fuel d (S :: pre)
        (gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList)
        rest

/-- The bounds of a text's accesses through a `getelementptr`, along each of its paths in
order (`textPaths`, `pathIdx` at fuel `p.length + 1` and depth 64). -/
def textIdx (text : String) : Option (List (Bool × Option Kernel.IdxBnd)) :=
  (textPaths text).map fun (P, fn, ps) => ps.flatMap fun p => pathIdx P fn (p.length + 1) 64 [] [] p

/-- conv's bound: at most 221183, at 64 bits, with no obligation. -/
def convBnd : Kernel.IdxBnd := ⟨.const 221183, 64, false, []⟩

-- conv: the read (through the `sext` index) and the write (at the global index), both at most
-- 221183.
#guard textIdx convText == some [(false, some convBnd), (true, some convBnd)]

-- conv's product by `2 ^ 25`: the read refused, the write kept.
#guard textIdx (convText.replace "%34 = mul i32 %33, 384" "%34 = mul i32 %33, 33554432") ==
  some [(false, none), (true, some convBnd)]

-- conv's first `udiv` as `sdiv` (both operands below the sign bit, no obligation left): the same
-- bounds. By -576 (a divisor at or above the sign bit as a word): the read refused, the write
-- kept.
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" "%17 = sdiv i64 %12, 576") ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" "%17 = sdiv i64 %12, -576") ==
  some [(false, none), (true, some convBnd)]

-- conv's first `udiv` under a `select` of arm 1 on a known-false condition (`Kernel.idxCond`):
-- `icmp slt i64 %12, 0` (`%12` below the sign bit), its `xor` with `icmp slt` of the quotient and
-- the `and` of that with `icmp ne` (the floor division's sign test): the same bounds. On
-- `icmp slt i64 %12, 1`, on the `and` of two conditions it does not read, or on the `xor` with
-- one, the read refused, the write kept.
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp slt i64 %12, 0\n  %17 = select i1 %t, i64 1, i64 %q")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp slt i64 %12, 0\n  %u = icmp slt i64 %q, 0\n  %v = xor i1 %t, %u\n  " ++
  "%n = icmp ne i64 %q, 0\n  %a = and i1 %v, %n\n  %17 = select i1 %a, i64 1, i64 %q")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp slt i64 %12, 0\n  %n = icmp ne i64 %q, 0\n  %a = and i1 %n, %t\n  " ++
  "%17 = select i1 %a, i64 1, i64 %q")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp slt i64 %12, 1\n  %17 = select i1 %t, i64 1, i64 %q")) ==
  some [(false, none), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp ult i64 %12, 7\n  %n = icmp ne i64 %q, 0\n  %a = and i1 %n, %t\n  " ++
  "%17 = select i1 %a, i64 1, i64 %q")) ==
  some [(false, none), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp slt i64 %12, 0\n  %n = icmp ne i64 %q, 0\n  %v = xor i1 %t, %n\n  " ++
  "%17 = select i1 %v, i64 1, i64 %q")) ==
  some [(false, none), (true, some convBnd)]

-- conv's first `urem` as the signed remainder `%12 - sdiv(%12, 576) * 576` (`Kernel.sremBnd`,
-- at most `ite0 576 X 575`, 575): the same bounds. With the product by 575, the `sdiv` of `%11`
-- (not the difference's operand) or by -576, the read refused, the write kept.
#guard textIdx (convText.replace "%18 = urem i64 %12, 576" ("%q = sdiv i64 %12, 576\n  " ++
  "%m = mul i64 %q, 576\n  %18 = sub i64 %12, %m")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%18 = urem i64 %12, 576" ("%q = sdiv i64 %12, 576\n  " ++
  "%m = mul i64 %q, 575\n  %18 = sub i64 %12, %m")) ==
  some [(false, none), (true, some convBnd)]
#guard textIdx (convText.replace "%18 = urem i64 %12, 576" ("%q = sdiv i64 %11, 576\n  " ++
  "%m = mul i64 %q, 576\n  %18 = sub i64 %12, %m")) ==
  some [(false, none), (true, some convBnd)]
#guard textIdx (convText.replace "%18 = urem i64 %12, 576" ("%q = sdiv i64 %12, -576\n  " ++
  "%m = mul i64 %q, -576\n  %18 = sub i64 %12, %m")) ==
  some [(false, none), (true, some convBnd)]

-- conv's first `udiv` under a `select` on `icmp ult i64 %12, 7` (a condition the rules do not
-- read): with the arm 0, or the `udiv` in both arms, the same bounds; with the arm 1 (neither
-- the literal 0 nor the other arm's term) the read refused, the write kept.
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp ult i64 %12, 7\n  %17 = select i1 %t, i64 0, i64 %q")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp ult i64 %12, 7\n  %17 = select i1 %t, i64 %q, i64 %q")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%t = icmp ult i64 %12, 7\n  %17 = select i1 %t, i64 1, i64 %q")) ==
  some [(false, none), (true, some convBnd)]

-- conv's first `udiv` plus `ashr (xor %12, 576), 63` (the `xor` of `%12`, at most 221183, and
-- 576 at most their sum 221759, `Kernel.xorHi`, below the sign bit, so the `ashr` exactly 0): the
-- same bounds. With the `ashr` by 62, or with `xor %12, -1` (at most `2 ^ 64 - 1`, so the `ashr`'s
-- obligation fails), the read refused, the write kept.
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%x = xor i64 %12, 576\n  %s = ashr i64 %x, 63\n  %17 = add i64 %q, %s")) ==
  some [(false, some convBnd), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%x = xor i64 %12, 576\n  %s = ashr i64 %x, 62\n  %17 = add i64 %q, %s")) ==
  some [(false, none), (true, some convBnd)]
#guard textIdx (convText.replace "%17 = udiv i64 %12, 576" ("%q = udiv i64 %12, 576\n  " ++
  "%x = xor i64 %12, -1\n  %s = ashr i64 %x, 63\n  %17 = add i64 %q, %s")) ==
  some [(false, none), (true, some convBnd)]

-- `Kernel.xorHi` of closed terms: the sum when it is the less (5 and 2), else `2 ^ k - 1` for the
-- least `k ≥ 1` with both below `2 ^ k` (5 and 3, 221183 and 576, 0 and 0); of a term naming an
-- argument, the sum.
#guard (Kernel.xorHi (.const 5) (.const 2)).eval [] == 7
#guard (Kernel.xorHi (.const 5) (.const 3)).eval [] == 7
#guard (Kernel.xorHi (.const 6) (.const 3)).eval [] == 7
#guard (Kernel.xorHi (.const 221183) (.const 576)).eval [] == 221759
#guard (Kernel.xorHi (.const 0) (.const 0)).eval [] == 0
#guard (Kernel.xorHi (.const 255) (.const 256)).eval [] == 511
#guard Kernel.xorHi (.sub (.word 2) (.const 1)) (.const 0) matches
  .add (.sub (.word 2) (.const 1)) (.const 0)

/-- The `xor` rule's earlier lemma, a corollary of `Kernel.intBits_xor`: an `xor` whose result is
a word, of operands below `2 ^ k`, is below `2 ^ k`. -/
example {w k : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat} {r : BitVec w'}
    (h : intBits .xor fl a b = .ok (.bits w' r)) (ha : a.toNat < 2 ^ k)
    (hb : b.toNat < 2 ^ k) : w' = w ∧ r.toNat < 2 ^ k := by
  obtain ⟨hw, hr⟩ := Kernel.intBits_xor h
  exact ⟨hw, hr ▸ Nat.xor_lt_two_pow ha hb⟩

/-- The read's bound of a text (its first read's), `none` if it has none. -/
def readOf (text : String) : Option Kernel.IdxBnd :=
  (textIdx text).bind fun bs => (bs.find? (·.1 == false)).bind (·.2)

/-- Whether a text's first read through a `getelementptr` has its bound refused. -/
def readRefused (text : String) : Bool :=
  (textIdx text).any fun bs => (bs.find? (·.1 == false)).any (·.2.isNone)

/-- The filter transpose's read bound. -/
def fcrsLoad : Option Kernel.IdxBnd := readOf fcrsText

/-- The kernel's arguments at channels `c`, taps `rs` and vectors `n` (the buffers' structs,
which the bound does not read, as `poison`). -/
def fcrsArgs (c rs n : Nat) : List Val :=
  [.poison, .poison, .bits 32 (BitVec.ofNat 32 c), .bits 32 (BitVec.ofNat 32 rs),
    .bits 32 (BitVec.ofNat 32 n)]

/-- A bound's value at the arguments, when its obligations hold there. -/
def valAt (B : Option Kernel.IdxBnd) (args : List Val) : Option Nat := do
  let B ← B
  guard (B.obl.all fun o => decide (o.1.eval args < 2 ^ o.2))
  some (B.hi.eval args)

-- The read: at 64 bits, not exact, with obligations; 107 at `c = 3`, `rs = 9`, `n = 108`.
#guard fcrsLoad.any fun B => B.width == 64 && !B.exact && !B.obl.isEmpty
#guard valAt fcrsLoad (fcrsArgs 3 9 108) == some 107

-- The Euclid form's bound `((n - 1) / d) * d + d - 1` at every `1 ≤ c, rs ≤ 6`, `1 ≤ n ≤ 80`.
#guard (List.range 6).all fun c => (List.range 6).all fun rs => (List.range 80).all fun n =>
  let d := (c + 1) * (rs + 1)
  valAt fcrsLoad (fcrsArgs (c + 1) (rs + 1) (n + 1)) == some ((n / d) * d + d - 1)

-- At the launcher's arguments, `n` a multiple of `c * rs`: `n - 1`.
#guard (List.range 6).all fun c => (List.range 6).all fun rs => (List.range 5).all fun k =>
  let n := (k + 1) * (c + 1) * (rs + 1)
  valAt fcrsLoad (fcrsArgs (c + 1) (rs + 1) n) == some (n - 1)

-- The write at `zext i`: at most `n - 1`.
#guard (textIdx fcrsText).any fun bs =>
  bs.drop 1 == [(true, some ⟨.sub (.word 4) (.const 1), 64, false, []⟩)]

-- A divisor that may be 0: refused.
#guard readRefused (fcrsText.replace "%28 = udiv i32 %22, %18" "%28 = udiv i32 %22, %10")

-- The remainder by another divisor: the smaller bound.
#guard valAt (readOf (fcrsText.replace "%30 = urem i32 %22, %18" "%30 = urem i32 %22, %14"))
  (fcrsArgs 3 9 108) == some 99

-- The remainder as `i - (i / d) * d`, the product in either order: the `urem`'s bound.
#guard ["%28, %18", "%18, %28"].all fun m =>
  valAt (readOf (fcrsText.replace "%30 = urem i32 %22, %18"
    s!"%sx = mul i32 {m}\n  %30 = sub i32 %22, %sx")) (fcrsArgs 3 9 108) == some 107

-- The remainder as `i - (i / d) * c`, the product in either order: refused.
#guard ["%28, %14", "%14, %28"].all fun m =>
  readRefused (fcrsText.replace "%30 = urem i32 %22, %18"
    s!"%sx = mul i32 {m}\n  %30 = sub i32 %22, %sx")

/-- conv2d_transpose_filter_to_nk's IR (bfloat16), of the sweep's commit 483e1348. -/
def filterText : String := include_str "../tests/sweep/483e1348/\
  test_conv2d_im2col_graph_capture_conv2d_transpose_filter_to_nk_bfloat16_False_32fd60cf.nvptx.ll"

-- Each access bounded, each write at most `%5 * %6 - 1`.
#guard (textIdx filterText).any fun bs =>
  bs.any (·.1 == false) && bs.all fun (st, B) =>
    if st then B.any (·.hi == .sub (.mul (.word 5) (.word 6)) (.const 1)) else B.isSome

/-- The filter kernel's arguments at the scalars `%2` to `%6` (the buffers' structs as
`poison`). -/
def filterArgs (s₂ s₃ s₄ s₅ s₆ : Nat) : List Val :=
  [.poison, .poison] ++ [s₂, s₃, s₄, s₅, s₆].map fun n => .bits 32 (BitVec.ofNat 32 n)

/-- The filter kernel's read index at thread `i` and the scalars `%2` to `%6`, in `Nat`
arithmetic (`none` when the thread does not read): the quotient by `%6` and the remainders by
`%6`, `%3 * %4` and `%4`, each quotient 0 for a divisor 0. -/
def filterIndex (s₂ s₃ s₄ s₅ s₆ i : Nat) : Option Nat :=
  let quot (x d : Nat) := if d = 0 then 0 else x / d
  if i ≥ s₅ * s₆ then none else
  let x := i - quot i s₆ * s₆
  if x ≥ s₂ * s₃ * s₄ then none else
  let x₁ := x - quot x (s₃ * s₄) * (s₃ * s₄)
  some (quot x (s₃ * s₄) * 20480 + quot x₁ s₄ * 4096 + (x₁ - quot x₁ s₄ * s₄) * 64 + quot i s₆)

-- The read's bound: the maximum of its index over the threads, at 36 argument lists.
#guard (List.range 4).all fun a => (List.range 3).all fun b => (List.range 3).all fun c =>
  let (s₂, s₃, s₄, s₅) := (a + 1, b + 2, c + 3, a + 5)
  let s₆ := 7 * s₂ * s₃ * s₄ / 2
  let mx := ((List.range (s₅ * s₆)).filterMap (filterIndex s₂ s₃ s₄ s₅ s₆)).foldl max 0
  valAt (readOf filterText) (filterArgs s₂ s₃ s₄ s₅ s₆) == some mx

-- The first product by `sext %5`, or the first `sub` from `%30`: the read refused.
#guard readRefused (filterText.replace "%47 = mul i64 %45, %35" "%47 = mul i64 %45, %34")
#guard readRefused (filterText.replace "%48 = sub i64 %31, %47" "%48 = sub i64 %30, %47")

/-- A read at `zext (add nsw i8 127, 1)` (`poison`: the `add` wraps signed), the global index
checked against `sext %4`. -/
def nswText : String :=
  withBody (bases ++ gidx ++ sge ++
    copyAt "  %a8 = add nsw i8 127, 1\n  %a = zext i8 %a8 to i64\n" "%a")

#guard readOf nswText == some ⟨.const 128, 64, true, []⟩

end MojoProofTest.FootIdx
