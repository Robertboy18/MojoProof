import MojoProofTest.FootGuard
import MojoProof.Kernels.FootIdx

/-!
# The filter transpose (fcrs to krsc) and its neighbours' refusals

The kernel of _fcrs_to_krsc (Modular's max/kernels/src/nn/conv/gpu/nvidia/cudnn_filter.mojo:41,
commit 483e1348) at width 1, as compiled for the test test_conv2d_sm100_column.mojo (`fcrsText`,
the sweep's IR file of the kernel cudnn_filter_fcrs_to_krsc_float32_1): parameters the source's
and the destination's `byval` buffer structs (`ptr %0`, `ptr %1`, element type `float`) and the
`i32` scalars channels `%2`, taps `%3` and vectors `%4`. Thread `i = ctaid.x * 256 + tid.x` (32
bits) checks `icmp uge i32 i, %4` and, when the check is false, loads (`!invariant.load`) the
source's cell at an index computed from `i` by `udiv`, `urem`, `select`, `mul` and `add` of the
scalars, and stores it at the destination's cell `zext i`. `Kernel.footOf` accepts it
(MojoProof/Kernels/FcrsFoot.lean proves it), and each test here pins one of the reasons a
neighbour is refused with an accepted one. The paths are `textPaths`'
(MojoProofTest/FootGuard.lean), from the importer and the block checker, as `mojo_kernel`
derives them; `pathsText` gives, for each path, whether `Kernel.pathAccs` reads its accesses
and the value at which its first block's exit takes a condition toward its next block
(`Kernel.taken`: true toward a branch's true target, false toward its false one).

* The kernel: two paths, the one that stores second, the check taken toward it as false (the
  store is in the branch the check takes as false); both paths' accesses are read: its store's
  index `zext i` and its unsigned check of `i` (below), and its load's index, computed from `i`
  by `udiv`, `urem` and `select` of the `noundef` scalars, a bounded read whose parameters are
  words (`Kernel.defArgs`). `Kernel.footOf` accepts it, its one scalar the count `%4`: its entry
  block's obligations, a `select`, an `icmp eq` and a `mul` of the parameters `%2` and `%3`,
  which are no counts of the footprint, are read at their words (`Kernel.oblOk` at the scalars'
  parameters with `Kernel.defArgs`; at the scalars' parameters alone, `oblsScalars`, they are
  refused). `fcrsRead`, the kernel with its load at the store's index
  `zext i`: accepted; without the attribute `noundef` on `%2` and `%3` (`fcrsUndef`) refused by
  those obligations, at values that may be `poison`.
* `flipped`, the check written as `icmp ult` with the targets swapped: the path that stores is
  first, its condition taken as true, and both paths' accesses read; accepted.

Kernels written on the same parameters (`withBody`), each storing 0 at the destination's cell
`i`, or copying a source cell there, under a check of `i` against the count `%4`:
* at the 64-bit global index `ctaid.x * ntid.x + tid.x` (`gidx`, which `Kernel.isGidx` reads)
  under `icmp slt i64 i, sext %4` (`slt`): accepted, the destination written over `4 * %4` bytes,
  the count a scalar below `2 ^ 31`; under `icmp sge` with the targets swapped (`sge`), the same
  condition as false: accepted, the same footprint (`Kernel.ltPol`). The store where the check
  says `i ≥ %4`, under `slt` with the targets swapped (`sltF`) or under `sge` (`sgeT`): refused.
* under `icmp ult i64 i, zext %4` (`ult64`): accepted, the same footprint (`Kernel.ultPol`,
  `Kernel.countParam`); under `icmp uge` with the targets swapped (`ugeF`), and under `slt` of a
  `zext` count (`sltZ`) or `ult` of a `sext` one (`ultS`): accepted, the same footprint. The store
  where the check says `i ≥ %4`, under `ult` with the targets swapped (`ultF`) or under `uge`
  (`ugeT`): refused; a count of another width than the comparison's, `%4` itself at 64 bits
  (`ultW`), or extended from its truncation to 16 bits (`ultT`): refused.
* at `ctaid.x * 256 + tid.x` in 64 bits (`strided`, the kernel's literal stride `256`,
  `Kernel.fnStride`) under `slt`, and in 32 bits extended by `zext` (`strided32`, the kernel's
  form) under `ult32` and `ugeF32`: accepted, the same footprint (`Kernel.isGidx`,
  `Kernel.isGidx32`, `Kernel.strideLit`). Thread `n`'s cell is `n / block.x * 256 + n % block.x`
  (`Kernel.cellOf`), no other thread's when `block.x ≤ 256`; the launch test asks that and
  `grid.x * 256 < 2 ^ 31` (`Kernel.idxTest`): blocks of 256 and of 128 threads pass, of 257 do
  not, and `2 ^ 23 - 1` blocks of 256 pass, `2 ^ 23` do not. Refused: the stride a `sext`
  parameter (`stridedP`), the literal 0 (`stridedZ`) or -256 (`stridedM`), the index at 256 in a
  kernel whose first literal stride is 128 (`stridedTwo`), and the global index at `ntid.x` in a
  kernel with a literal stride (`gidxLit`). At the literal `2 ^ 31 - 1` (`stridedMax`): accepted,
  one block of one thread passes, two do not; at `2 ^ 31` (`stridedBig`), where no launch passes
  the index test: refused.
* at the global index in 32 bits extended by `zext` (`gidx32`, which `Kernel.isGidx32` reads,
  the kernel's form at the stride `ntid.x`) under `icmp ult i32 i, %4` (`ult32`), the guard on
  the 32-bit index and the address at its `zext` (`Kernel.indexKey`): accepted, the same
  footprint; under `icmp uge` with the targets swapped (`ugeF32`, the kernel's check) and under
  `icmp slt` (`slt32`), and with `nuw nsw` on its `mul` and `add` (`gidx32F`): accepted, the same
  footprint. Its launch test asks for at most `2 ^ 31` threads (`Kernel.idxTest`): one grid of
  `2 ^ 21` blocks of 1024 threads passes, one block more does not, which the 64-bit index's test
  passes. At the `sext` of the 32-bit index (`gidx32S`), below `2 ^ 31`: accepted, the same
  footprint. Refused: the store at the `zext` of its `trunc` to 16 bits (`gidx32T`), and the
  32-bit index with the operands of its `mul` swapped (`gidx32N`, `ntid.x * ctaid.x`).
* at Triton's index (`triton32`: `or disjoint (shl ctaid.x 7) (and tid.x 127)`, its `sext` to 64
  bits, Kernel.isGidx32's `shl`, mask and `or`): accepted, the same footprint, at the literal
  stride 128, whose launch test asks `block.x ≤ 128`; with the mask 255 or with `add` for the
  `or`, and with the `mul` by 128 for the `shl`: accepted. Refused: the mask 63, which drops
  the bit 64 of `tid.x` at `block.x = 128` (`Kernel.maskLit`), and the `or` at the stride 96,
  no power of two (`Kernel.strideTwo`), where `ctaid.x * 96 ||| tid.x` is not the sum.
* copying the source's cell `i` (an `!invariant.load` at the global index): accepted, the source
  read and the destination written; the source's cell `i + 0` or `i / 2` (`udiv`): refused, the
  index not the global index itself (`Kernel.indexKey`).

A count that is a product of word parameters, as the filter transpose of
conv2d_transpose_filter_to_nk compares `icmp sge i64 i, mul (sext %5), (sext %6)`: at words of 32
bits below the scalars' bound `2 ^ 31` (`Kernel.countBound`), the `sext`s give the words, the
64-bit `mul` does not wrap and the comparison taken as false bounds `i` by the product
(`Kernel.cmp_lt_mul`); three such factors, as its `%2 * %3 * %4`, can wrap at 64 bits.
`Kernel.footOf` reads no product count.
-/

namespace MojoProofTest.FootFcrs

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard

/-- The filter transpose's IR, of the sweep's commit 483e1348. -/
def fcrsText : String := include_str "../tests/sweep/483e1348/\
  test_conv2d_sm100_column_cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b.nvptx.ll"

/-- The kernel's check and branch. -/
def checkLine : String := "%25 = icmp uge i32 %22, %4\n  br i1 %25, label %26, label %27"

#guard (fcrsText.splitOn checkLine).length == 2

/-- `fcrsText` with its check written as `icmp ult` and its targets swapped. -/
def flipped : String :=
  fcrsText.replace checkLine "%25 = icmp ult i32 %22, %4\n  br i1 %25, label %27, label %26"

/-- For each path of a text's paths (`textPaths`), whether `Kernel.pathAccs` reads its accesses
and the value at which its first block's exit takes a condition toward its next block
(`Kernel.taken`), `none` if it takes none; `none` if the text gives no paths. -/
def pathsText (t : String) : Option (List (Bool × Option Bool)) := do
  let (P, fn, ps) ← textPaths t
  some (ps.map fun p => ((Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome,
    match p with
    | (_, _, S) :: q => (Kernel.taken S.exit (q.head?.map (·.1))).map (·.2)
    | [] => none))

/-- The footprint's buffers and scalars `Kernel.footOf` gives a text's paths; `none` if it refuses
them or `textPaths` gives none. -/
def footText (t : String) : Option (List Kernel.FootBuf × List Kernel.FootScalar) := do
  let (P, fn, ps) ← textPaths t
  let F ← Kernel.footOf P fn ps
  some (F.bufs, F.scalars)

/-- The kernel's buffer struct type. -/
def bufTy : String := "{ ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } }"

/-- A kernel on `fcrsText`'s parameters, intrinsics and metadata with the body `b` (and
`ntid.x`'s declaration). -/
def withBody (b : String) : String :=
  let head := (fcrsText.splitOn " #0 {\n").headD "" ++ " #0 {\n"
  let tail := "\n}\n" ++ ((fcrsText.splitOn "\n}\n").getD 1 "")
  (head ++ b ++ tail).replace "attributes #0" ("declare noundef range(i32 1, 1025) i32 " ++
    "@llvm.nvvm.read.ptx.sreg.ntid.x() #1\n\nattributes #0")

/-- The launch test of the footprint `Kernel.footOf` gives a text's paths, at launch `L`; `none`
if it refuses them or `textPaths` gives none. -/
def launchText (t : String) (L : Launch) : Option Bool := do
  let (P, fn, ps) ← textPaths t
  let F ← Kernel.footOf P fn ps
  some (F.launch L)

/-- The buffers' bases: `%ob` the destination's, `%ib` the source's. -/
def bases : String :=
  s!"  %out = load {bufTy}, ptr %1, align 8\n  %ob = extractvalue {bufTy} %out, 0\n" ++
  s!"  %in = load {bufTy}, ptr %0, align 8\n  %ib = extractvalue {bufTy} %in, 0\n"

/-- `%i`, the 64-bit global index `ctaid.x * ntid.x + tid.x`. -/
def gidx : String :=
  "  %bx = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  %bx64 = zext i32 %bx to i64\n" ++
  "  %nx = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n  %nx64 = sext i32 %nx to i64\n" ++
  "  %m = mul i64 %bx64, %nx64\n  %tx = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  "  %tx64 = zext i32 %tx to i64\n  %i = add i64 %m, %tx64\n"

/-- `%i`, `ctaid.x * 256 + tid.x` in 64 bits. -/
def strided : String :=
  "  %bx = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  %bx64 = zext i32 %bx to i64\n" ++
  "  %m = mul i64 %bx64, 256\n  %tx = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  "  %tx64 = zext i32 %tx to i64\n  %i = add i64 %m, %tx64\n"

/-- `strided` with the stride the `sext` of the parameter `%4`. -/
def stridedP : String :=
  strided.replace "%m = mul i64 %bx64, 256" "%s4 = sext i32 %4 to i64\n  %m = mul i64 %bx64, %s4"

/-- `strided` at the literal stride 0. -/
def stridedZ : String := strided.replace "%m = mul i64 %bx64, 256" "%m = mul i64 %bx64, 0"

/-- `strided` at the literal stride -256. -/
def stridedM : String := strided.replace "%m = mul i64 %bx64, 256" "%m = mul i64 %bx64, -256"

/-- `strided` at the literal stride `2 ^ 31`, at which no launch passes the index test. -/
def stridedBig : String :=
  strided.replace "%m = mul i64 %bx64, 256" "%m = mul i64 %bx64, 2147483648"

/-- `strided` at the literal stride `2 ^ 31 - 1`. -/
def stridedMax : String :=
  strided.replace "%m = mul i64 %bx64, 256" "%m = mul i64 %bx64, 2147483647"

/-- `strided` after a first `mul` of the `zext` of `ctaid.x` by the literal 128. -/
def stridedTwo : String :=
  strided.replace "%m = mul i64 %bx64, 256" "%m0 = mul i64 %bx64, 128\n  %m = mul i64 %bx64, 256"

/-- `gidx` after a `mul` of the `zext` of `ctaid.x` by the literal 256. -/
def gidxLit : String :=
  gidx.replace "%m = mul i64 %bx64, %nx64" "%m0 = mul i64 %bx64, 256\n  %m = mul i64 %bx64, %nx64"

/-- `%i32`, `ctaid.x * 256 + tid.x` in 32 bits, and `%i`, its `zext` to 64 bits (the kernel's
form). -/
def strided32 : String :=
  "  %bx = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  %m = mul i32 %bx, 256\n" ++
  "  %tx = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  "  %i32 = add i32 %m, %tx\n  %i = zext i32 %i32 to i64\n"

/-- `%i32`, the global index in 32 bits, and `%i`, its `zext` to 64 bits. -/
def gidx32 : String :=
  "  %bx = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n" ++
  "  %nx = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n" ++
  "  %m = mul i32 %bx, %nx\n  %tx = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  "  %i32 = add i32 %m, %tx\n  %i = zext i32 %i32 to i64\n"

/-- `gidx32` with the address at the `sext` of `%i32`. -/
def gidx32S : String := gidx32.replace "%i = zext i32 %i32" "%i = sext i32 %i32"

/-- `%i32`, Triton's global index `or disjoint (shl ctaid.x 7) (and tid.x 127)` in 32 bits, and
`%i`, its `sext` to 64 bits (tests/triton). -/
def triton32 : String :=
  "  %bx = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  %m = shl i32 %bx, 7\n" ++
  "  %tx = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n  %t = and i32 %tx, 127\n" ++
  "  %i32 = or disjoint i32 %m, %t\n  %i = sext i32 %i32 to i64\n"

/-- `gidx32` with the address at the `zext` of the `trunc` of `%i32` to 16 bits. -/
def gidx32T : String :=
  gidx32.replace "%i = zext i32 %i32 to i64"
    "%t = trunc i32 %i32 to i16\n  %i = zext i16 %t to i64"

/-- `gidx32` with `nuw nsw` on its `mul` and its `add`. -/
def gidx32F : String :=
  (gidx32.replace "mul i32" "mul nuw nsw i32").replace "add i32" "add nuw nsw i32"

/-- `gidx32` with the operands of its `mul` swapped, `ntid.x * ctaid.x`. -/
def gidx32N : String := gidx32.replace "mul i32 %bx, %nx" "mul i32 %nx, %bx"

/-- The check `%i < sext %4`, to `st` when it holds. -/
def slt : String :=
  "  %n = sext i32 %4 to i64\n  %c = icmp slt i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i ≥ sext %4`, to `st` when it does not hold. -/
def sge : String :=
  "  %n = sext i32 %4 to i64\n  %c = icmp sge i64 %i, %n\n  br i1 %c, label %done, label %st\n"

/-- The check `%i < sext %4`, to `st` when it does not hold. -/
def sltF : String :=
  "  %n = sext i32 %4 to i64\n  %c = icmp slt i64 %i, %n\n  br i1 %c, label %done, label %st\n"

/-- The check `%i ≥ sext %4`, to `st` when it holds. -/
def sgeT : String :=
  "  %n = sext i32 %4 to i64\n  %c = icmp sge i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i < zext %4` unsigned, to `st` when it holds. -/
def ult64 : String :=
  "  %n = zext i32 %4 to i64\n  %c = icmp ult i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i ≥ zext %4` unsigned, to `st` when it does not hold. -/
def ugeF : String :=
  "  %n = zext i32 %4 to i64\n  %c = icmp uge i64 %i, %n\n  br i1 %c, label %done, label %st\n"

/-- The check `%i < zext %4` unsigned, to `st` when it does not hold. -/
def ultF : String :=
  "  %n = zext i32 %4 to i64\n  %c = icmp ult i64 %i, %n\n  br i1 %c, label %done, label %st\n"

/-- The check `%i ≥ zext %4` unsigned, to `st` when it holds. -/
def ugeT : String :=
  "  %n = zext i32 %4 to i64\n  %c = icmp uge i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i < zext %4` signed, to `st` when it holds. -/
def sltZ : String :=
  "  %n = zext i32 %4 to i64\n  %c = icmp slt i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i < sext %4` unsigned, to `st` when it holds. -/
def ultS : String :=
  "  %n = sext i32 %4 to i64\n  %c = icmp ult i64 %i, %n\n  br i1 %c, label %st, label %done\n"

/-- The check `%i < %4` unsigned at 64 bits, `%4` of 32, to `st` when it holds. -/
def ultW : String := "  %c = icmp ult i64 %i, %4\n  br i1 %c, label %st, label %done\n"

/-- The check `%i < zext (trunc %4 to i16)` unsigned, to `st` when it holds. -/
def ultT : String :=
  "  %t = trunc i32 %4 to i16\n  %n = zext i16 %t to i64\n  %c = icmp ult i64 %i, %n\n" ++
  "  br i1 %c, label %st, label %done\n"

/-- The check `%i32 < %4` unsigned, to `st` when it holds. -/
def ult32 : String := "  %c = icmp ult i32 %i32, %4\n  br i1 %c, label %st, label %done\n"

/-- The check `%i32 ≥ %4` unsigned, to `st` when it does not hold (the kernel's check). -/
def ugeF32 : String := "  %c = icmp uge i32 %i32, %4\n  br i1 %c, label %done, label %st\n"

/-- The check `%i32 < %4` signed, to `st` when it holds. -/
def slt32 : String := "  %c = icmp slt i32 %i32, %4\n  br i1 %c, label %st, label %done\n"

/-- The block `st` storing `float` 0 at the destination's cell `%i`, and the exit. -/
def store0 : String :=
  "\nst:\n  %p = getelementptr inbounds float, ptr %ob, i64 %i\n" ++
  "  store float 0.000000e+00, ptr %p, align 4\n  br label %done\n\ndone:\n  ret void"

/-- The block `st` with the statements `j` and copying the source's cell `x`
(`!invariant.load`) to the destination's cell `%i`, and the exit. -/
def copyAt (j x : String) : String :=
  s!"\nst:\n{j}  %q = getelementptr inbounds float, ptr %ib, i64 {x}\n" ++
  "  %v = load float, ptr %q, align 4, !invariant.load !1\n" ++
  "  %p = getelementptr inbounds float, ptr %ob, i64 %i\n" ++
  "  store float %v, ptr %p, align 4\n  br label %done\n\ndone:\n  ret void"

-- The kernel: the path that stores is second, its condition taken as false, both paths' accesses
-- read; accepted, its one scalar the count.
#guard match textPaths fcrsText with
  | some (_, _, ps) => ps.map (·.map (·.1)) == [[5, 26, 28], [5, 27, 28]]
  | none => false
#guard pathsText fcrsText == some [(true, some true), (true, some false)]
#guard (footText fcrsText).map (·.2.map (·.param)) == some [4]

/-- Whether every path of a text's paths passes `Kernel.pathObls` at the fuel `Kernel.footOf`
reads it at and the parameters of the scalars and of the buffers of the footprint `Kernel.footOf`
gives alone, without the `noundef` integer ones (`Kernel.defArgs`); `none` if `Kernel.footOf`
refuses the paths or `textPaths` gives none. -/
def oblsScalars (t : String) : Option Bool := do
  let (P, fn, ps) ← textPaths t
  let F ← Kernel.footOf P fn ps
  some (ps.all fun p => Kernel.pathObls P fn (p.length + 1) (F.scalars.map (·.param))
    (F.bufs.map (·.param)) [] p)

-- The kernel's entry block's obligations on `%2` and `%3` hold only at their words: at the
-- scalars' parameters alone the paths' obligations are refused, though `Kernel.footOf` accepts.
#guard oblsScalars fcrsText == some false

-- The check as `ult`, targets swapped: the condition taken as true, both paths' accesses read;
-- accepted.
#guard pathsText flipped == some [(true, some true), (true, some false)]
#guard (footText flipped).isSome

/-- The destination's buffer of the kernels written here: `4 * %4` bytes written. -/
def outBuf : Kernel.FootBuf :=
  { param := 1, extent := .mul (.word 4) (.const 4), align := 4, reads := false, writes := true,
    space := 0, inv := false }

/-- The count of the kernels written here: `%4`, below `2 ^ 31`. -/
def count : Kernel.FootScalar := { param := 4, width := 32, bound := 2 ^ 31 }

-- A store at the global index under `slt`: accepted; the same check as false (`sge`): accepted,
-- the same footprint. The store where the check says `i ≥ %4` (`sltF`, `sgeT`): refused.
#guard footText (withBody (bases ++ gidx ++ slt ++ store0)) == some ([outBuf], [count])
#guard pathsText (withBody (bases ++ gidx ++ slt ++ store0)) ==
  some [(true, some true), (true, some false)]
#guard pathsText (withBody (bases ++ gidx ++ sge ++ store0)) ==
  some [(true, some true), (true, some false)]
#guard footText (withBody (bases ++ gidx ++ sge ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ sltF ++ store0)) == none
#guard footText (withBody (bases ++ gidx ++ sgeT ++ store0)) == none
#guard footText (withBody (bases ++ gidx ++ sge ++ copyAt "" "%i")) == some
  ([{ outBuf with param := 0, reads := true, writes := false, inv := true }, outBuf], [count])

-- Under an unsigned check: accepted, the same footprint; as false (`uge`): accepted. A `zext`
-- count compared signed, a `sext` one unsigned: accepted. The store where the check says
-- `i ≥ %4` (`ultF`, `ugeT`): refused; a count of another width (`ultW`, `ultT`): refused.
#guard pathsText (withBody (bases ++ gidx ++ ult64 ++ store0)) ==
  some [(true, some true), (true, some false)]
#guard footText (withBody (bases ++ gidx ++ ult64 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ ugeF ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ sltZ ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ ultS ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ ultF ++ store0)) == none
#guard footText (withBody (bases ++ gidx ++ ugeT ++ store0)) == none
#guard footText (withBody (bases ++ gidx ++ ultW ++ store0)) == none
#guard pathsText (withBody (bases ++ gidx ++ ultT ++ store0)) ==
  some [(false, some true), (true, some false)]
#guard footText (withBody (bases ++ gidx ++ ultT ++ store0)) == none

-- At the literal stride 256, in 64 bits and in 32: accepted, the same footprint; blocks of at
-- most 256 threads, at most `2 ^ 23 - 1` of them. Refused: a stride neither the literal nor
-- `ntid.x`, the literal not positive, the index at another literal than the kernel's first, the
-- index at `ntid.x` in a kernel with a literal stride.
#guard pathsText (withBody (bases ++ strided ++ slt ++ store0)) ==
  some [(true, some true), (true, some false)]
#guard footText (withBody (bases ++ strided ++ slt ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ strided32 ++ ult32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ strided32 ++ ugeF32 ++ store0)) == some ([outBuf], [count])
#guard launchText (withBody (bases ++ strided ++ slt ++ store0)) (launch2 3 1 256 1) == some true
#guard launchText (withBody (bases ++ strided ++ slt ++ store0)) (launch2 3 1 128 1) == some true
#guard launchText (withBody (bases ++ strided ++ slt ++ store0)) (launch2 3 1 257 1) == some false
#guard launchText (withBody (bases ++ strided ++ slt ++ store0)) (launch2 (2 ^ 23 - 1) 1 256 1) ==
  some true
#guard launchText (withBody (bases ++ strided ++ slt ++ store0)) (launch2 (2 ^ 23) 1 256 1) ==
  some false
#guard launchText (withBody (bases ++ strided32 ++ ult32 ++ store0)) (launch2 3 1 257 1) ==
  some false
#guard footText (withBody (bases ++ stridedP ++ slt ++ store0)) == none
#guard footText (withBody (bases ++ stridedZ ++ slt ++ store0)) == none
#guard footText (withBody (bases ++ stridedM ++ slt ++ store0)) == none
#guard footText (withBody (bases ++ stridedTwo ++ slt ++ store0)) == none
-- At the literal stride `2 ^ 31 - 1`: accepted, one block of one thread passing the launch test;
-- at `2 ^ 31`, where no launch passes it (`grid.x * C < 2 ^ 31`): refused.
#guard footText (withBody (bases ++ stridedMax ++ slt ++ store0)) == some ([outBuf], [count])
#guard launchText (withBody (bases ++ stridedMax ++ slt ++ store0)) (launch2 1 1 1 1) == some true
#guard launchText (withBody (bases ++ stridedMax ++ slt ++ store0)) (launch2 2 1 1 1) == some false
#guard footText (withBody (bases ++ stridedBig ++ slt ++ store0)) == none
#guard footText (withBody (bases ++ gidxLit ++ slt ++ store0)) == none
#guard footText (withBody (bases ++ gidx ++ slt ++ store0)) == some ([outBuf], [count])
-- At blocks of 128 threads, which the launch test passes, thread 128 (block 1, thread 0) has the
-- cell 256, not its number: the index at a literal stride is the thread's cell, not its number.
#guard ((textPaths (withBody (bases ++ strided ++ slt ++ store0))).map fun (_, fn, _) =>
  (Kernel.fnStride fn, Kernel.cellOf fn (launch2 3 1 128 1) 128)) == some (some 256, 256)

-- The kernel with its load at the store's index: both paths' accesses read, accepted; without
-- `noundef` on the parameters `%2` and `%3`, refused by its entry block's obligations on them.
/-- `fcrsText` with its load's index the store's, `zext i`. -/
def fcrsRead : String :=
  fcrsText.replace "ptr %8, i64 %44" "ptr %8, i64 %23"

#guard (fcrsText.splitOn "ptr %8, i64 %44").length == 2
#guard pathsText fcrsRead == some [(true, some true), (true, some false)]
#guard (footText fcrsRead).isSome

/-- `fcrsRead` with no attribute on the parameters `%2` and `%3`. -/
def fcrsUndef : String :=
  fcrsRead.replace "i32 noundef %2, i32 noundef %3" "i32 %2, i32 %3"

#guard (fcrsRead.splitOn "i32 noundef %2, i32 noundef %3").length == 2
#guard pathsText fcrsUndef == some [(true, some true), (true, some false)]
#guard footText fcrsUndef == none

-- At the 32-bit index, the guard on it and the address at its `zext`: accepted, the same
-- footprint, under `ult`, `uge` as false and `slt`, with flags too; at most `2 ^ 31` threads.
-- At its `sext`: accepted. At the `zext` of its truncation to 16 bits, or with its `mul`'s
-- operands swapped: refused.
#guard pathsText (withBody (bases ++ gidx32 ++ ult32 ++ store0)) ==
  some [(true, some true), (true, some false)]
#guard footText (withBody (bases ++ gidx32 ++ ult32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx32 ++ ugeF32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx32 ++ slt32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx32F ++ ult32 ++ store0)) == some ([outBuf], [count])
#guard launchText (withBody (bases ++ gidx32 ++ ult32 ++ store0)) (launch2 (2 ^ 21) 1 1024 1) ==
  some true
#guard launchText (withBody (bases ++ gidx32 ++ ult32 ++ store0))
  (launch2 (2 ^ 21 + 1) 1 1024 1) == some false
#guard launchText (withBody (bases ++ gidx ++ slt ++ store0)) (launch2 (2 ^ 21 + 1) 1 1024 1) ==
  some true
#guard footText (withBody (bases ++ gidx32S ++ ult32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ gidx32T ++ ult32 ++ store0)) == none
#guard footText (withBody (bases ++ gidx32N ++ ult32 ++ store0)) == none

-- Triton's index: the `shl` by 7 is the stride 128, the mask 127 keeps `tid.x`, the `or` is the
-- sum; the launch test asks `block.x ≤ 128`.
#guard footText (withBody (bases ++ triton32 ++ slt32 ++ store0)) == some ([outBuf], [count])
#guard launchText (withBody (bases ++ triton32 ++ slt32 ++ store0)) (launch2 3 1 128 1) ==
  some true
#guard launchText (withBody (bases ++ triton32 ++ slt32 ++ store0)) (launch2 3 1 129 1) ==
  some false
#guard footText (withBody (bases ++ triton32.replace "and i32 %tx, 127" "and i32 %tx, 255" ++
  slt32 ++ store0)) == some ([outBuf], [count])
#guard footText (withBody (bases ++ triton32.replace "or disjoint" "add" ++ slt32 ++ store0)) ==
  some ([outBuf], [count])
#guard footText (withBody (bases ++ triton32.replace "shl i32 %bx, 7" "mul i32 %bx, 128" ++
  slt32 ++ store0)) == some ([outBuf], [count])
-- The mask 63 drops the bit 64 of `tid.x` at `block.x = 128`; at the stride 96, no power of two,
-- the `or` is not the sum.
#guard footText (withBody (bases ++ triton32.replace "and i32 %tx, 127" "and i32 %tx, 63" ++
  slt32 ++ store0)) == none
#guard footText (withBody (bases ++ triton32.replace "shl i32 %bx, 7" "mul i32 %bx, 96" ++
  slt32 ++ store0)) == none
#guard footText (withBody (bases ++ (triton32.replace "shl i32 %bx, 7" "mul i32 %bx, 96").replace
  "or disjoint" "add" ++ slt32 ++ store0)) == some ([outBuf], [count])

/-- The source's buffer of the kernels written here read at an index of bound term `hi` and
obligations `obl` (`Kernel.idxCnt`; its count reads neither the bound's width nor exactness). -/
def inBuf (hi : Kernel.Extent) (obl : List (Kernel.Extent × Nat)) : Kernel.FootBuf :=
  { outBuf with
    param := 0, extent := .mul (Kernel.idxCnt ⟨hi, 64, false, obl⟩) (.const 4), reads := true,
    writes := false, inv := true }

/-- The obligations of the copies at a bounded index: `%4 < 2 ^ 31` and `%4 < 2 ^ 64`. -/
def countObl : List (Kernel.Extent × Nat) := [(.word 4, 31), (.word 4, 64)]

/-- The copy's statements `j` and its read of the source's cell `x`, the source then read and
written, not invariant. -/
def copyIn (j x : String) : String :=
  ((copyAt j x).replace "float, ptr %ib" "float, ptr %ob").replace ", !invariant.load !1" ""

-- Copying the source's cell `i`: accepted, the source read at the guard's count. Its cell `i + 0`
-- or `i / 2`, under `slt` or `sge`: accepted, the source read at the index's bound (`%4 - 1 + 0`,
-- `(%4 - 1) / 2`). A buffer read at `i / 2` and written at `i`: refused; read and written at `i`:
-- accepted.
#guard footText (withBody (bases ++ gidx ++ slt ++ copyAt "" "%i")) == some
  ([{ outBuf with param := 0, reads := true, writes := false, inv := true }, outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ slt ++ copyAt "  %j = add i64 %i, 0\n" "%j")) ==
  let hi : Kernel.Extent := .add (.sub (.word 4) (.const 1)) (.const 0)
  some ([inBuf hi (countObl ++ [(hi, 64)]), outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ slt ++ copyAt "  %j = udiv i64 %i, 2\n" "%j")) ==
  some ([inBuf (.div (.sub (.word 4) (.const 1)) (.const 2)) countObl, outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ sge ++ copyAt "  %j = udiv i64 %i, 2\n" "%j")) ==
  some ([inBuf (.div (.sub (.word 4) (.const 1)) (.const 2)) countObl, outBuf], [count])
#guard footText (withBody (bases ++ gidx ++ slt ++ copyIn "  %j = udiv i64 %i, 2\n" "%j")) == none
#guard footText (withBody (bases ++ gidx ++ slt ++ copyIn "" "%i")) ==
  some ([{ outBuf with reads := true }], [count])

/-- A product of two counts of 32 bits extended to 64 bounds an index: at words `a`, `b` below the
scalars' bound, `sext` to 64 bits gives their words, their `mul` (any flags) the word of `a * b`,
and `icmp sge` of an index `m < 2 ^ 63` and the product taken as false gives `m < a * b`. -/
theorem sext_product_lt {m a b : Nat} (fl : IntFlags) (hm : m < 2 ^ 63)
    (ha : a < Kernel.countBound 32 none) (hb : b < Kernel.countBound 32 none) :
    intCast .sext 64 (.bits 32 (BitVec.ofNat 32 a)) = .ok (.bits 64 (BitVec.ofNat 64 a)) ∧
      intCast .sext 64 (.bits 32 (BitVec.ofNat 32 b)) = .ok (.bits 64 (BitVec.ofNat 64 b)) ∧
      intBin 64 .mul fl (.bits 64 (BitVec.ofNat 64 a)) (.bits 64 (BitVec.ofNat 64 b)) =
        .ok (.bits 64 (BitVec.ofNat 64 (a * b))) ∧
      (ICmp.sge.holds (BitVec.ofNat 64 m) (BitVec.ofNat 64 (a * b)) = false → m < a * b) := by
  have ha' : a < 2147483648 := by simpa [Kernel.countBound] using ha
  have hb' : b < 2147483648 := by simpa [Kernel.countBound] using hb
  exact ⟨intCast_sext_ofNat 64 (by norm_num; omega), intCast_sext_ofNat 64 (by norm_num; omega),
    Kernel.cmp_lt_mul (p := .sge) (pol := false) (W := 64) fl (.inl rfl) hm ha' hb'
      (by norm_num)⟩

-- Three factors at their bound wrap at 64 bits: the product's word is not the product.
#guard (BitVec.ofNat 64 ((2 ^ 31 - 1) * (2 ^ 31 - 1) * (2 ^ 31 - 1))).toNat !=
  (2 ^ 31 - 1) * (2 ^ 31 - 1) * (2 ^ 31 - 1)

end MojoProofTest.FootFcrs
