import MojoProofTest.Modelled
import MojoProofTest.FloatRel

/-!
# `llvm.vector.reduce.fmax` and `llvm.vector.reduce.fmin`

The importer's table, the values of `MojoProof.Sem.floatReduce` (MojoProof/Sem/Thread.lean, by
evaluation), and runs of kernels that call the reductions.

* Recognized at every float element type and several widths: `v2f32`, `v4f32`, `v8f32`,
  `v16f32`, `v2f16`, `v8bf16` and `v2f64`, both reductions. Refused: a result of another type
  than the elements, a vector of integers, and a scalar operand.
* Values, as `width:bits`, at the oracle numbers given:
  * at each width, the maximum and the minimum of numbers, the same at the oracle numbers 0 and 1;
  * `-0.0` is less than `+0.0` (LangRef, `llvm.maxnum`);
  * with a quiet NaN element and no signaling one, the other elements' extremum at every oracle
    number;
  * with only NaN elements, a NaN, whose bits the oracle number selects;
  * at an odd oracle number with a signaling element, an element: the signaling NaN itself at the
    oracle numbers 1 and 7 (`deliver` keeps a NaN when the number it selects by is no NaN's bits);
  * LangRef's example `<sNaN, 0.0, 1.0>`: at the oracle numbers 0, 1, 3 and 5, the values `1.0`,
    a NaN, `0.0` and `1.0`, so all of NaN, 0.0 and 1.0 are values (`langref_example`);
  * `nnan` with a NaN element, and `ninf` with an infinite element or result, give poison; a
    poison element gives poison; an `undef` element faults.
* Runs (`MojoProofTest.Modelled.outcome`, one thread): each reduction at `<4 x float>` with no
  flags, with `nnan` and with `ninf` returns (`Func.floatCall` admits those two flags on it, as on
  `llvm.maxnum`); with `nsz` or `fast` the call is unsupported.
* `langref_example` is the theorem form of LangRef's example: for each of NaN, `0.0` and `1.0`
  some oracle number gives it.
-/

namespace MojoProofTest.FloatReduce

open MojoProof MojoProof.LLVM MojoProof.Sem FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.FloatRel (f32)

/-! ### The table -/

#guard [(true, "fmax"), (false, "fmin")].all fun (m, s) =>
  [(2, FloatTy.float), (4, .float), (8, .float), (16, .float), (2, .half), (8, .bfloat),
    (2, .double)].all fun (n, f) =>
    (Intrinsic.mangle (.vec n (.fp f))).any fun g =>
      Intrinsic.ofDecl s!"llvm.vector.reduce.{s}.{g}" (.fp f) [.vec n (.fp f)] ==
        some (.freduce m (.vec n (.fp f)))
#guard Intrinsic.ofDecl "llvm.vector.reduce.fmax.v4f32" (.fp .half) [.vec 4 (.fp .float)] == none
#guard Intrinsic.ofDecl "llvm.vector.reduce.fmax.v4i32" (.int 32) [.vec 4 (.int 32)] == none
#guard Intrinsic.ofDecl "llvm.vector.reduce.fmin.f32" (.fp .float) [.fp .float] == none
#guard (Intrinsic.freduce true (.vec 4 (.fp .float))).chooses

/-! ### Values -/

/-- A result of `floatReduce` as text: `w:bits` (hexadecimal) for a word, `poison`, or the
fault. -/
def show' : Except Fault Val → String
  | .ok (.bits w b) => s!"{w}:{b.toHex}"
  | .ok .poison => "poison"
  | .ok _ => "another value"
  | .error (.ub m) => s!"undefined behavior: {m}"
  | .error (.abort m) => s!"aborts: {m}"
  | .error (.unsupported m) => s!"unsupported: {m}"

/-- Both reductions of the words `xs` of float type `t` with flags `fm`, at the oracle numbers 0
and 1. -/
def both (t : FloatTy) (xs : List Val) (fm : FastMath := {}) : String :=
  " ".intercalate ([true, false].flatMap fun m =>
    [0, 1].map fun n => show' (floatReduce m t fm n xs))

/--
info: v2f32 <1, 2>: 32:40000000 32:40000000 32:3f800000 32:3f800000
v4f32 <1, -3, 2, 0.5>: 32:40000000 32:40000000 32:c0400000 32:c0400000
v8f32 <1, -3, 2, 0.5, 4, -0, 8, 0>: 32:41000000 32:41000000 32:c0400000 32:c0400000
v16f32 <0, 1, ..., 15>: 32:41700000 32:41700000 32:00000000 32:00000000
v2f16 <1, 2>: 16:4000 16:4000 16:3c00 16:3c00
v8bf16 <1, -3, 2, 0.5, 4, -0, 8, 0>: 16:4100 16:4100 16:c040 16:c040
v2f64 <1, 2>: 64:4000000000000000 64:4000000000000000 64:3ff0000000000000 64:3ff0000000000000
v2f32 <-0, +0>: 32:00000000 32:00000000 32:80000000 32:80000000
v4f32 <1, qNaN, 2, 0.5>: 32:40000000 32:40000000 32:3f000000 32:3f000000
-/
#guard_msgs in
#eval do
  IO.println s!"v2f32 <1, 2>: {both .float
    ([0x3f800000, 0x40000000].map (Witness.int 32))}"
  IO.println s!"v4f32 <1, -3, 2, 0.5>: {both .float
    ([0x3f800000, 0xc0400000, 0x40000000, 0x3f000000].map (Witness.int 32))}"
  IO.println s!"v8f32 <1, -3, 2, 0.5, 4, -0, 8, 0>: {both .float
    ([0x3f800000, 0xc0400000, 0x40000000, 0x3f000000, 0x40800000, 0x80000000, 0x41000000,
      0].map (Witness.int 32))}"
  IO.println s!"v16f32 <0, 1, ..., 15>: {both .float
    ([0, 0x3f800000, 0x40000000, 0x40400000, 0x40800000, 0x40a00000, 0x40c00000, 0x40e00000,
      0x41000000, 0x41100000, 0x41200000, 0x41300000, 0x41400000, 0x41500000, 0x41600000,
      0x41700000].map (Witness.int 32))}"
  IO.println s!"v2f16 <1, 2>: {both .half [Witness.int 16 0x3c00, Witness.int 16 0x4000]}"
  IO.println s!"v8bf16 <1, -3, 2, 0.5, 4, -0, 8, 0>: {both .bfloat
    ([0x3f80, 0xc040, 0x4000, 0x3f00, 0x4080, 0x8000, 0x4100, 0].map (Witness.int 16))}"
  IO.println s!"v2f64 <1, 2>: {both .double
    ([0x3ff0000000000000, 0x4000000000000000].map (Witness.int 64))}"
  IO.println s!"v2f32 <-0, +0>: {both .float [Witness.int 32 0x80000000, Witness.int 32 0]}"
  IO.println s!"v4f32 <1, qNaN, 2, 0.5>: {both .float
    ([0x3f800000, 0x7fc00000, 0x40000000, 0x3f000000].map (Witness.int 32))}"

/-- The NaN cases, at the oracle numbers given. -/
def nanCases : List String :=
  let q := Witness.int 32 0x7fc00000
  let s := Witness.int 32 0x7fa00000
  let ex := [s, Witness.int 32 0, Witness.int 32 0x3f800000]
  [s!"all qNaN, n = 0, 2, 2 * 0x7fc00001: {[0, 2, 2 * 0x7fc00001].map fun n =>
      show' (floatReduce true .float {} n [q, q])}",
   s!"<sNaN, 0, 1> fmax, n = 0, 1, 3, 5, 7: {[0, 1, 3, 5, 7].map fun n =>
      show' (floatReduce true .float {} n ex)}",
   s!"<sNaN, 0, 1> fmin, n = 0, 1, 3, 5: {[0, 1, 3, 5].map fun n =>
      show' (floatReduce false .float {} n ex)}",
   s!"nnan <1, qNaN>: {show' (floatReduce true .float { nnan := true } 0
      [Witness.int 32 0x3f800000, q])}",
   s!"nnan <1, 2>: {show' (floatReduce true .float { nnan := true } 0
      [Witness.int 32 0x3f800000, Witness.int 32 0x40000000])}",
   s!"ninf <1, +inf> fmin: {show' (floatReduce false .float { ninf := true } 0
      [Witness.int 32 0x3f800000, Witness.int 32 0x7f800000])}",
   s!"poison <1, poison>: {show' (floatReduce true .float {} 0
      [Witness.int 32 0x3f800000, .poison])}",
   s!"undef <1, undef>: {show' (floatReduce true .float {} 0
      [Witness.int 32 0x3f800000, .undef])}",
   s!"a half in a float reduction: {show' (floatReduce true .float {} 0
      [Witness.int 16 0x3c00])}"]

/--
info: all qNaN, n = 0, 2, 2 * 0x7fc00001: [32:7fc00000, 32:7fc00000, 32:7fc00001]
<sNaN, 0, 1> fmax, n = 0, 1, 3, 5, 7: [32:3f800000, 32:7fa00000, 32:00000000, 32:3f800000, 32:7fa00000]
<sNaN, 0, 1> fmin, n = 0, 1, 3, 5: [32:00000000, 32:7fa00000, 32:00000000, 32:3f800000]
nnan <1, qNaN>: poison
nnan <1, 2>: 32:40000000
ninf <1, +inf> fmin: poison
poison <1, poison>: poison
undef <1, undef>: unsupported: use of undef
a half in a float reduction: unsupported: float operand of the wrong type
-/
#guard_msgs in
#eval do
  for l in nanCases do IO.println l

/-! ### Runs -/

/-- The kernel calling `llvm.vector.reduce.<r>.v4f32` of `<1, -3, 2, 0.5>` with the flags
`flags` (each followed by a space). -/
def redKernel (r flags : String) : String :=
  Modelled.calls
    s!"%a = call {flags}float @llvm.vector.reduce.{r}.v4f32(<4 x float> <float 1.000000e+00, \
      float -3.000000e+00, float 2.000000e+00, float 5.000000e-01>)"
    s!"declare float @llvm.vector.reduce.{r}.v4f32(<4 x float>)"

/--
info: fmax : returns
fmax nnan : returns
fmax ninf : returns
fmax nsz : unsupported: fast-math flags on a call other than nnan/ninf on a float intrinsic
fmax fast : unsupported: fast-math flags on a call other than nnan/ninf on a float intrinsic
fmin : returns
fmin nnan : returns
fmin ninf : returns
fmin nsz : unsupported: fast-math flags on a call other than nnan/ninf on a float intrinsic
fmin fast : unsupported: fast-math flags on a call other than nnan/ninf on a float intrinsic
-/
#guard_msgs in
#eval do
  for r in ["fmax", "fmin"] do
    for f in ["", "nnan ", "ninf ", "nsz ", "fast "] do
      IO.println s!"{r} {f}: {Modelled.outcome (redKernel r f)}"

/-! ### LangRef's example -/

/-- **LangRef's example**: "if a reduction is performed over <sNaN, 0.0, 1.0>, then all of NaN,
0.0 and 1.0 are possible results". `reduceMaxnum` of the signaling NaN `0x7fa00000`, `+0.0` and
`1.0` is a NaN at oracle number 1, `+0.0` at 3 and `1.0` at 0. -/
theorem langref_example :
    (reduceMaxnum true (f32 0x7fa00000) [f32 0, f32 0x3f800000] 1).isNaN = true ∧
      reduceMaxnum true (f32 0x7fa00000) [f32 0, f32 0x3f800000] 3 = f32 0 ∧
      reduceMaxnum true (f32 0x7fa00000) [f32 0, f32 0x3f800000] 0 = f32 0x3f800000 := by
  decide +kernel

end MojoProofTest.FloatReduce
