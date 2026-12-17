import MojoProofTest.SymPure

/-!
# The instructions whose operands alone give their value

The block checker on `fneg`, `fcmp` and `shufflevector` (`Inst.pureOps`, `SState.pureStep`,
`exec_pure`, `SState.pureStep_sound`): each is an `SNode.callAt` node whose value is
`Inst.pureVal`'s on its operands' values, an operand of the table or a closed constant
(`SState.argOp`), at the forms of the sweep's files: `fcmp oeq float %x, -inf`, a splat
`shufflevector` with an `undef` second vector and a `zeroinitializer` mask, `fneg`, and a vector
`fcmp` against `zeroinitializer`.

* Accepted: a block of all four, whose summary's register values are the interpreter's at a
  launch, every obligation holding there.
* Faulting: `fneg float undef` is taken, and its node's obligation fails at the launch; the
  interpreter stops at that statement (`use of undef`).
* Refused: an operand that is neither a node of the table nor a closed constant (a constant
  expression `bitcast (i32 1 to float)`), and `atomicrmw`, which has no case.
-/

namespace MojoProofTest.PureInst

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (kern)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)
open MojoProofTest.SymPure (nodeKind regsCheck)

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`. -/
def text (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n"

/-- On `%0` (5 at the launch): `%3 = -5.0`, `-5.0 == -inf` is false, `-5.0 < 5.0` is true, the
splat of `-5.0` into four lanes, and the four lanes `> 0` false. -/
def four : String := text (
  "  %2 = sitofp i32 %0 to float\n" ++
  "  %3 = fneg float %2\n" ++
  "  %4 = fcmp oeq float %3, 0xFFF0000000000000\n" ++
  "  %5 = fcmp olt float %3, %2\n" ++
  "  %6 = insertelement <4 x float> undef, float %3, i32 0\n" ++
  "  %7 = shufflevector <4 x float> %6, <4 x float> undef, <4 x i32> zeroinitializer\n" ++
  "  %8 = fcmp ogt <4 x float> %7, zeroinitializer\n")

/-- `fneg` of `undef`, which the semantics refuses to read. -/
def negUndef : String := text "  %2 = fneg float undef\n"

/-- `fneg` of a constant expression, which is neither a node of the table nor a closed
constant. -/
def negExpr : String := text "  %2 = fneg float bitcast (i32 1 to float)\n"

/-- An `atomicrmw`, for which the checker has no case. -/
def rmw : String := text "  %2 = atomicrmw add ptr null, i32 1 monotonic, align 4\n"

#guard [four, negUndef, negExpr, rmw].all fun s => (MojoProofTest.SymLifetime.prog s) matches .ok _

/--
info: some (["other", "other", "callAt", "callAt", "callAt", "constAt", "insEltAt", "callAt", "callAt"],
  0, 7)
-/
#guard_msgs (whitespace := lax) in
#eval (summ four).map fun S => (S.nodes.map nodeKind, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern four, entryLabel four, summ four with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs four with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i32 1084227584", "i32 1084227584"),
 (3, "i32 3231711232", "i32 3231711232"),
 (4, "i1 0", "i1 0"),
 (5, "i1 1", "i1 1"),
 (6, "<i32 3231711232, undef, undef, undef>", "<i32 3231711232, undef, undef, undef>"),
 (7,
  "<i32 3231711232, i32 3231711232, i32 3231711232, i32 3231711232>",
  "<i32 3231711232, i32 3231711232, i32 3231711232, i32 3231711232>"),
 (8, "<i1 0, i1 0, i1 0, i1 0>", "<i1 0, i1 0, i1 0, i1 0>")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck four

-- the summary's value of each register is the interpreter's
#guard match regsCheck four with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

/-- info: "done at step 7" -/
#guard_msgs in
#eval run four

-- `fneg float undef`: taken, its obligation fails at the launch, and the interpreter stops there
#guard (summ negUndef).isSome
#guard match oblMsgs negUndef with
  | .ok ms => !ms.all (· == "ok")
  | .error _ => true

/-- info: "step 0: unsupported: use of undef" -/
#guard_msgs in
#eval run negUndef

-- refused: a constant expression operand, and `atomicrmw`
#guard (summ negExpr).isNone
#guard (summ rmw).isNone

end MojoProofTest.PureInst
