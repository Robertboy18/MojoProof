import MojoProofTest.SymPure

/-!
# The choosers in the block checker

The block checker on the calls of the intrinsics that read their step's oracle numbers
(`Intrinsic.chooses`: `llvm.maxnum`, `llvm.minnum`, the approximations, `rsqrt.approx`,
`rcp.approx`, the fp8 conversions and `nvvm.fabs`; `Intrinsic.chOnly`, `intrinsic_chOnly`,
`exec_chOnly`, `SState.callAt_sound`): each is an `SNode.callAt` node at its statement, whose value
is `intrinsic`'s on its operands' values at that statement's oracle numbers
(`Valuation.scopeAt`). The launch's payload choices are `chooser`, which differ from step to step,
so a node read at another step's numbers would show in the cross-check.

* Accepted: `maxnum` of `sitofp %0` and 2.0, `minnum` of it and a NaN, `maxnum` of two NaNs
  (whose payload is the oracle's), `maxnum` at `<2 x float>` on a closed `splat`, `minnum` at
  `bfloat` on two constants, `ex2.approx` and `rsqrt.approx` (whose words are the oracle's): the
  summary's register values are the interpreter's at the launch, every obligation holding there.
* Faulting: `maxnum` of `float undef` is taken, and its node's obligation fails at the launch;
  the interpreter stops at that statement.
* Refused: `maxnum` with the fast-math flag `nnan` (`SState.argsOps` takes no flags).
-/

namespace MojoProofTest.Choose

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (kern prog)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)
open MojoProofTest.SymPure (nodeKind regsCheck)

/-- The payload choices of the launch: choice `j` is `j`, one number for each step and index. -/
def chooser : Nat → Nat → Nat := fun _ j => j

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`, with the declarations of the
choosers it calls and the corpus's attribute groups for them. -/
def text (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "declare float @llvm.maxnum.f32(float, float) #1\n" ++
  "declare float @llvm.minnum.f32(float, float) #1\n" ++
  "declare <2 x float> @llvm.maxnum.v2f32(<2 x float>, <2 x float>) #1\n" ++
  "declare bfloat @llvm.minnum.bf16(bfloat, bfloat) #1\n" ++
  "declare float @llvm.nvvm.ex2.approx.ftz.f32(float) #2\n" ++
  "declare float @llvm.nvvm.rsqrt.approx.ftz.f(float) #2\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable " ++
  "willreturn memory(none) }\n" ++
  "attributes #2 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- On `%0` (5 at the launch): `%3 = max(5.0, 2.0)`, `%4 = min(5.0, NaN) = 5.0`, `%5` the max of
two NaNs, `%7` the lane maxima of `<5.0, 0.0>` and `<1.0, 1.0>`, `%8 = min(1.0, 2.0)` at
`bfloat`, `%9` the approximate `2 ^ 5.0` and `%10` the approximate `1 / sqrt(5.0)`. -/
def seven : String := text (
  "  %2 = sitofp i32 %0 to float\n" ++
  "  %3 = call float @llvm.maxnum.f32(float %2, float 2.0)\n" ++
  "  %4 = call float @llvm.minnum.f32(float %2, float 0x7FF8000000000000)\n" ++
  "  %5 = call float @llvm.maxnum.f32(float 0x7FF8000000000000, float 0x7FF8000000000000)\n" ++
  "  %6 = insertelement <2 x float> zeroinitializer, float %3, i32 0\n" ++
  "  %7 = call <2 x float> @llvm.maxnum.v2f32(<2 x float> %6, <2 x float> splat (float 1.0))\n" ++
  "  %8 = call bfloat @llvm.minnum.bf16(bfloat 0xR3F80, bfloat 0xR4000)\n" ++
  "  %9 = call float @llvm.nvvm.ex2.approx.ftz.f32(float %2)\n" ++
  "  %10 = call float @llvm.nvvm.rsqrt.approx.ftz.f(float %3)\n")

/-- `maxnum` of `undef`, which the semantics refuses to read. -/
def maxUndef : String := text "  %2 = call float @llvm.maxnum.f32(float undef, float 1.0)\n"

/-- `maxnum` with the fast-math flag `nnan`, which the checker does not take. -/
def maxNnan : String := text (
  "  %2 = sitofp i32 %0 to float\n" ++
  "  %3 = call nnan float @llvm.maxnum.f32(float %2, float 1.0)\n")

#guard [seven, maxUndef, maxNnan].all fun s => (prog s) matches .ok _

/--
info: some
  ["other", "other", "other", "other", "other", "callAt", "callAt", "callAt", "constAt", "insEltAt",
    "callAt", "callAt", "callAt", "callAt"]
-/
#guard_msgs (whitespace := lax) in
#eval (summ seven).map fun S => S.nodes.map nodeKind

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern seven, entryLabel seven, summ seven with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs seven chooser with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i32 1084227584", "i32 1084227584"),
 (3, "i32 1084227584", "i32 1084227584"),
 (4, "i32 1084227584", "i32 1084227584"),
 (5, "i32 2143289344", "i32 2143289344"),
 (6, "<i32 1084227584, i32 0>", "<i32 1084227584, i32 0>"),
 (7, "<i32 1084227584, i32 1065353216>", "<i32 1084227584, i32 1065353216>"),
 (8, "i16 16256", "i16 16256"),
 (9, "i32 1107296256", "i32 1107296256"),
 (10, "i32 1055193390", "i32 1055193390")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck seven chooser

-- the summary's value of each register is the interpreter's, at the payload choices `chooser`
#guard match regsCheck seven chooser with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

/-- info: "done at step 9" -/
#guard_msgs in
#eval run seven chooser

-- `maxnum` of `undef`: taken, its obligation fails at the launch, and the interpreter stops there
#guard (summ maxUndef).isSome
#guard match oblMsgs maxUndef chooser with
  | .ok ms => !ms.all (· == "ok")
  | .error _ => true

/-- info: "step 0: unsupported: use of undef" -/
#guard_msgs in
#eval run maxUndef chooser

-- refused: a fast-math flag
#guard (summ maxNnan).isNone

end MojoProofTest.Choose
