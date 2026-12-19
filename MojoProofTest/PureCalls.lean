import MojoProofTest.SymPure
import MojoProof.Kernels.Witness

/-!
# The pure intrinsics of `Pure`

The importer's table (`Intrinsic.ofDecl`) for the members of `Pure`, their values (`Pure.run`, by
evaluation), the target row of `prmt`, the block checker on calls of them (`Intrinsic.argsOnly`),
and the interpreter on `llvm.assume`.

* Recognized by name and signature, at the shapes of the sweep's files: `llvm.nvvm.prmt`,
  `llvm.vector.insert.v16i16.v8i16`, `llvm.vector.reduce.or.v8i1`, `llvm.is.fpclass.f32`,
  `llvm.vector.interleave2.v8i32`, `llvm.vector.deinterleave2.v8f32`,
  `llvm.vector.splice.right.v4f32`, `llvm.copysign.f32`, `llvm.assume`, and outside `Pure`
  `llvm.fma` (`Intrinsic.fma`) at `f32`, `f16`, `bf16`, `f64` and `v2f32`; refused: `llvm.fma.i32`,
  the float choosers not in the table (`llvm.floor.f32`; `llvm.vector.reduce.fmax` is read,
  MojoProofTest/FloatReduce.lean),
  `llvm.nvvm.wgmma.fence.sync.aligned`, an `or` reduction of floats, an interleave of halves of
  the wrong length, an insert of a subvector longer than its vector, and `deinterleave9`.
* Values: `prmt` in the generic form (byte selection and sign replication), `insert` (and poison
  past the end), the four reductions, `is.fpclass` on the ten classes' tests, interleave and
  deinterleave at k = 2 and 3 (LangRef's examples), both splices (LangRef's example, and poison
  past N), `copysign` (a NaN keeps its payload), `assume` (UB on false and poison); poison gives
  poison and `undef` a fault.
* The row: `prmt` requires sm_20 and PTX ISA 2.0; no other member has a row.
* The block checker: calls of `prmt`, `copysign`, `is.fpclass`, `reduce.or`, `interleave2`,
  `splice.right`, `deinterleave2` and `insert` are `SNode.callAt` nodes whose values are the
  interpreter's; a block that calls `assume` is refused, and the interpreter runs it.
-/

namespace MojoProofTest.PureCalls

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (kern)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)
open MojoProofTest.SymPure (nodeKind regsCheck)
open MojoProof.Sem.Witness (int)

/-! ### The table -/

#guard Intrinsic.ofDecl "llvm.nvvm.prmt" (.int 32) [.int 32, .int 32, .int 32] ==
  some (.pure .prmt)
#guard Intrinsic.ofDecl "llvm.vector.insert.v16i16.v8i16" (.vec 16 (.int 16))
  [.vec 16 (.int 16), .vec 8 (.int 16), .int 64] ==
  some (.pure (.insert (.vec 16 (.int 16)) (.vec 8 (.int 16))))
#guard Intrinsic.ofDecl "llvm.vector.reduce.or.v8i1" (.int 1) [.vec 8 (.int 1)] ==
  some (.pure (.reduce .or (.vec 8 (.int 1))))
#guard Intrinsic.ofDecl "llvm.vector.reduce.add.v4i32" (.int 32) [.vec 4 (.int 32)] ==
  some (.pure (.reduce .add (.vec 4 (.int 32))))
#guard Intrinsic.ofDecl "llvm.is.fpclass.f32" (.int 1) [.fp .float, .int 32] ==
  some (.pure (.isFpclass (.fp .float)))
#guard Intrinsic.ofDecl "llvm.vector.interleave2.v8i32" (.vec 8 (.int 32))
  [.vec 4 (.int 32), .vec 4 (.int 32)] == some (.pure (.interleave 2 (.vec 8 (.int 32))))
#guard Intrinsic.ofDecl "llvm.vector.deinterleave2.v8f32"
  (.struct [.vec 4 (.fp .float), .vec 4 (.fp .float)]) [.vec 8 (.fp .float)] ==
  some (.pure (.deinterleave 2 (.vec 8 (.fp .float))))
#guard Intrinsic.ofDecl "llvm.vector.splice.right.v4f32" (.vec 4 (.fp .float))
  [.vec 4 (.fp .float), .vec 4 (.fp .float), .int 32] ==
  some (.pure (.splice true (.vec 4 (.fp .float))))
#guard Intrinsic.ofDecl "llvm.copysign.f32" (.fp .float) [.fp .float, .fp .float] ==
  some (.pure (.copysign (.fp .float)))
#guard Intrinsic.ofDecl "llvm.assume" .void [.int 1] == some (.pure .assume)
#guard [Ty.fp .float, .fp .half, .fp .bfloat, .fp .double, .vec 2 (.fp .float)].all fun t =>
  (Intrinsic.mangle t).any fun m => Intrinsic.ofDecl ("llvm.fma." ++ m) t [t, t, t] == some (.fma t)
#guard Intrinsic.ofDecl "llvm.fma.v2f32" (.vec 2 (.fp .float))
  [.vec 2 (.fp .float), .vec 2 (.fp .float), .vec 2 (.fp .float)] == some (.fma (.vec 2 (.fp .float)))
-- still refused
#guard Intrinsic.ofDecl "llvm.fma.i32" (.int 32) [.int 32, .int 32, .int 32] == none
#guard Intrinsic.ofDecl "llvm.floor.f32" (.fp .float) [.fp .float] == none
#guard Intrinsic.ofDecl "llvm.nvvm.wgmma.fence.sync.aligned" .void [] == none
#guard Intrinsic.ofDecl "llvm.vector.reduce.or.v4f32" (.fp .float) [.vec 4 (.fp .float)] == none
#guard Intrinsic.ofDecl "llvm.vector.interleave2.v8i32" (.vec 8 (.int 32))
  [.vec 2 (.int 32), .vec 2 (.int 32)] == none
#guard Intrinsic.ofDecl "llvm.vector.insert.v4i32.v8i32" (.vec 4 (.int 32))
  [.vec 4 (.int 32), .vec 8 (.int 32), .int 64] == none
#guard Intrinsic.ofDecl "llvm.vector.deinterleave9.v9i32"
  (.struct (List.replicate 9 (.vec 1 (.int 32)))) [.vec 9 (.int 32)] == none
-- the constant positions, the effects and no float choice
#guard (Intrinsic.pure (.insert (.vec 4 (.int 32)) (.vec 2 (.int 32)))).imm == [2]
#guard (Intrinsic.pure (.isFpclass (.fp .float))).imm == [1]
#guard (Intrinsic.pure .prmt).effects.pure && !(Intrinsic.pure .prmt).chooses
#guard (Intrinsic.pure .prmt).argsOnly && !(Intrinsic.pure .assume).argsOnly

/-! ### The values -/

/-- A vector of words of `n` bits. -/
def wv (n : Nat) (xs : List Nat) : Val := .vec (xs.map (int n))

/-- The words of a scalar or vector result (`none` for a lane that is no word, as `1000000`),
or `none` for a fault. -/
def wordsOf : Except Fault (Option Val) → Option (List Nat)
  | .ok (some (.bits _ b)) => some [b.toNat]
  | .ok (some (.vec xs)) => some (xs.map fun | .bits _ b => b.toNat | _ => 1000000)
  | _ => none

/-- The words of each vector of an aggregate result. -/
def aggOf : Except Fault (Option Val) → Option (List (List Nat))
  | .ok (some (.agg ys)) => some (ys.map fun
    | .vec xs => xs.map fun | .bits _ b => b.toNat | _ => 1000000
    | _ => [])
  | _ => none

-- `prmt`: bytes {b, a} = 07 06 05 04 03 02 01 00, selections 5 4 1 0, then the sign of byte 0
#guard wordsOf (Pure.prmt.run [int 32 0x03020100, int 32 0x07060504, int 32 0x5410]) ==
  some [0x05040100]
#guard wordsOf (Pure.prmt.run [int 32 0x80, int 32 0, int 32 0x8]) == some [0x808080ff]
#guard wordsOf (Pure.prmt.run [int 32 0x7f, int 32 0, int 32 0x8]) == some [0x7f7f7f00]
#guard Pure.prmt.run [.poison, int 32 0, int 32 0] matches .ok (some .poison)
#guard Pure.prmt.run [.undef, int 32 0, int 32 0] matches .error _
-- `insert` at index 2, and past the end poison
#guard wordsOf ((Pure.insert (.vec 4 (.int 32)) (.vec 2 (.int 32))).run
  [wv 32 [1, 2, 3, 4], wv 32 [8, 9], int 64 2]) == some [1, 2, 8, 9]
#guard wordsOf ((Pure.insert (.vec 4 (.int 32)) (.vec 2 (.int 32))).run
  [wv 32 [1, 2, 3, 4], wv 32 [8, 9], int 64 4]) == some [1000000, 1000000, 1000000, 1000000]
#guard (Pure.insert (.vec 4 (.int 32)) (.vec 2 (.int 32))).run
  [wv 32 [1, 2, 3, 4], wv 32 [8, 9], int 64 1] matches .error _
-- the reductions
#guard wordsOf ((Pure.reduce .or (.vec 4 (.int 32))).run [wv 32 [1, 2, 4, 8]]) == some [15]
#guard wordsOf ((Pure.reduce .xor (.vec 4 (.int 32))).run [wv 32 [1, 3, 4, 8]]) == some [14]
#guard wordsOf ((Pure.reduce .add (.vec 2 (.int 8))).run [wv 8 [200, 100]]) == some [44]
#guard wordsOf ((Pure.reduce .mul (.vec 3 (.int 32))).run [wv 32 [2, 3, 7]]) == some [42]
#guard wordsOf ((Pure.reduce .or (.vec 2 (.int 1))).run [wv 1 [0, 1]]) == some [1]
#guard (Pure.reduce .or (.vec 2 (.int 1))).run [.vec [int 1 0, .poison]] matches .ok (some .poison)
-- `is.fpclass`: NaN (0x3), quiet NaN (0x2), signaling NaN (0x1), +normal (0x100), -0 (0x20),
-- +inf (0x200), -subnormal (0x10)
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x7fc00000, int 32 0x3]) == some [1]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x7fc00000, int 32 0x1]) == some [0]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x7f800001, int 32 0x1]) == some [1]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x3f800000, int 32 0x100]) == some [1]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x3f800000, int 32 0x3]) == some [0]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x80000000, int 32 0x20]) == some [1]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x7f800000, int 32 0x200]) == some [1]
#guard wordsOf ((Pure.isFpclass (.fp .float)).run [int 32 0x80000001, int 32 0x10]) == some [1]
#guard wordsOf ((Pure.isFpclass (.vec 2 (.fp .half))).run [wv 16 [0x7c00, 0x3c00], int 32 0x204])
  == some [1, 0]
-- interleave and deinterleave, LangRef's examples at k = 2 and 3
#guard wordsOf ((Pure.interleave 2 (.vec 4 (.int 64))).run [wv 64 [0, 2], wv 64 [1, 3]]) ==
  some [0, 1, 2, 3]
#guard wordsOf ((Pure.interleave 3 (.vec 6 (.int 32))).run [wv 32 [0, 3], wv 32 [1, 4],
  wv 32 [2, 5]]) == some [0, 1, 2, 3, 4, 5]
#guard aggOf ((Pure.deinterleave 2 (.vec 4 (.int 64))).run [wv 64 [0, 1, 2, 3]]) ==
  some [[0, 2], [1, 3]]
#guard aggOf ((Pure.deinterleave 3 (.vec 6 (.int 32))).run [wv 32 [0, 1, 2, 3, 4, 5]]) ==
  some [[0, 3], [1, 4], [2, 5]]
-- the splices: LangRef's examples (A..H as 1..8), and poison past N
#guard wordsOf ((Pure.splice true (.vec 4 (.int 32))).run [wv 32 [1, 2, 3, 4], wv 32 [5, 6, 7, 8],
  int 32 1]) == some [4, 5, 6, 7]
#guard wordsOf ((Pure.splice false (.vec 4 (.int 32))).run [wv 32 [1, 2, 3, 4], wv 32 [5, 6, 7, 8],
  int 32 1]) == some [2, 3, 4, 5]
#guard wordsOf ((Pure.splice true (.vec 4 (.int 32))).run [wv 32 [1, 2, 3, 4], wv 32 [5, 6, 7, 8],
  int 32 5]) == some [1000000, 1000000, 1000000, 1000000]
-- `copysign`: the sign of the second, and a NaN keeps its payload
#guard wordsOf ((Pure.copysign (.fp .float)).run [int 32 0x3fc00000, int 32 0xc0000000]) ==
  some [0xbfc00000]
#guard wordsOf ((Pure.copysign (.fp .float)).run [int 32 0x7fc00001, int 32 0x80000000]) ==
  some [0xffc00001]
#guard wordsOf ((Pure.copysign (.vec 2 (.fp .bfloat))).run [wv 16 [0xbf80, 0x3f80],
  wv 16 [0, 0x8000]]) == some [0x3f80, 0xbf80]
-- `assume`: a true condition completes with no value, false and poison are UB
#guard Pure.assume.run [int 1 1] matches .ok none
#guard Pure.assume.run [int 1 0] matches .error (.ub _)
#guard Pure.assume.run [.poison] matches .error (.ub _)
#guard Pure.assume.run [.undef] matches .error (.unsupported _)

/-! ### The row -/

#guard ((Intrinsic.pure .prmt).minTarget.map fun r => (r.sm, r.ptx)) == some (20, 20)
#guard (Intrinsic.pure (.copysign (.fp .float))).minTarget.isNone

/-! ### The block checker -/

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`, with the declarations of the
members called, with the corpus's attribute groups for them. -/
def pureText (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "declare i32 @llvm.nvvm.prmt(i32, i32, i32) #1\n" ++
  "declare float @llvm.copysign.f32(float, float) #1\n" ++
  "declare i1 @llvm.is.fpclass.f32(float, i32 immarg) #1\n" ++
  "declare i32 @llvm.vector.reduce.or.v4i32(<4 x i32>) #1\n" ++
  "declare <4 x i32> @llvm.vector.interleave2.v4i32(<2 x i32>, <2 x i32>) #1\n" ++
  "declare <4 x i32> @llvm.vector.splice.right.v4i32(<4 x i32>, <4 x i32>, i32) #1\n" ++
  "declare { <2 x i32>, <2 x i32> } @llvm.vector.deinterleave2.v4i32(<4 x i32>) #1\n" ++
  "declare <4 x i32> @llvm.vector.insert.v4i32.v2i32(<4 x i32>, <2 x i32>, i64 immarg) #1\n" ++
  "declare void @llvm.assume(i1 noundef) #2\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n" ++
  "attributes #2 = { nocallback nofree nosync nounwind willreturn \
    memory(inaccessiblemem: write) }\n"

/-- Calls of eight members on `%0` (5 at the launch) and constants: `prmt` of 5 and 0x07060504
with the selections 0, 1, 4, 5 gives 0x05040005 (84148229), `copysign` of 5.0 and -1.0 gives -5.0
(0xc0a00000), whose class is no NaN (0), the `or` reduction 15, the interleave `<1, 3, 2, 4>`, the
splice right by 1 with zeros `<4, 0, 0, 0>`, the insert at 2 `<4, 0, 9, 9>`. -/
def pure8 : String := pureText (
  "  %2 = call i32 @llvm.nvvm.prmt(i32 %0, i32 117835012, i32 21520)\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  "  %4 = call float @llvm.copysign.f32(float %3, float -1.000000e+00)\n" ++
  "  %5 = call i1 @llvm.is.fpclass.f32(float %4, i32 3)\n" ++
  "  %6 = call i32 @llvm.vector.reduce.or.v4i32(<4 x i32> <i32 1, i32 2, i32 4, i32 8>)\n" ++
  "  %7 = call <4 x i32> @llvm.vector.interleave2.v4i32(<2 x i32> <i32 1, i32 2>, " ++
    "<2 x i32> <i32 3, i32 4>)\n" ++
  "  %8 = call <4 x i32> @llvm.vector.splice.right.v4i32(<4 x i32> %7, <4 x i32> " ++
    "zeroinitializer, i32 1)\n" ++
  "  %9 = call { <2 x i32>, <2 x i32> } @llvm.vector.deinterleave2.v4i32(<4 x i32> %7)\n" ++
  "  %10 = call <4 x i32> @llvm.vector.insert.v4i32.v2i32(<4 x i32> %8, <2 x i32> " ++
    "<i32 9, i32 9>, i64 2)\n")

/-- `llvm.assume` of `%0 == c`. -/
def assumeEq (c : Nat) : String := pureText (
  s!"  %2 = icmp eq i32 %0, {c}\n" ++
  "  call void @llvm.assume(i1 %2)\n")

#guard [pure8, assumeEq 5].all fun s => (MojoProofTest.SymLifetime.prog s) matches .ok _

/-- info: some (["other", "callAt", "other", "callAt", "callAt", "callAt", "callAt", "callAt", "callAt",
  "callAt"], 0, 9) -/
#guard_msgs (whitespace := lax) in
#eval (summ pure8).map fun S => (S.nodes.map nodeKind, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern pure8, entryLabel pure8, summ pure8 with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs pure8 with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i32 84148229", "i32 84148229"),
 (3, "i32 1084227584", "i32 1084227584"),
 (4, "i32 3231711232", "i32 3231711232"),
 (5, "i1 0", "i1 0"),
 (6, "i32 15", "i32 15"),
 (7, "<i32 1, i32 3, i32 2, i32 4>", "<i32 1, i32 3, i32 2, i32 4>"),
 (8, "<i32 4, i32 0, i32 0, i32 0>", "<i32 4, i32 0, i32 0, i32 0>"),
 (9, "aggregate", "aggregate"),
 (10, "<i32 4, i32 0, i32 9, i32 9>", "<i32 4, i32 0, i32 9, i32 9>")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck pure8

-- the summary's value of each register is the interpreter's
#guard match regsCheck pure8 with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

/-- info: "done at step 9" -/
#guard_msgs in
#eval run pure8

-- `assume` has no value: the block checker refuses the block; the interpreter runs it, and an
-- assumption that does not hold is undefined behavior
#guard (summ (assumeEq 5)).isNone

/-- info: "done at step 2" -/
#guard_msgs in
#eval run (assumeEq 5)

/-- info: "step 1: ub: llvm.assume of a false condition" -/
#guard_msgs in
#eval run (assumeEq 6)

end MojoProofTest.PureCalls
