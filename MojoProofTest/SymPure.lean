import MojoProofTest.SymGriddep
import MojoProof.Sym.Walk

/-!
# Intrinsics whose outcome their arguments alone give, in the block checker

A call of `llvm.vector.reduce.and`, `llvm.vector.extract`, `llvm.stepvector`, `llvm.ctlz`,
`llvm.cttz` or `llvm.trap` (an intrinsic of `Intrinsic.argsOnly`, MojoProof/Sym/ArgsOnly.lean)
whose arguments are operands or closed constants (`Value.closedLit`: `splat (i1 true)`,
`zeroinitializer`), with no fast-math flags and no call-site attributes, is in the block
checker's fragment (`SState.argsOps`): its node `SNode.callAt` evaluates the semantics' own
`intrinsic` on the arguments' values, and the case of `SState.stmt_sound` is
`SState.callAt_sound` (MojoProof/Sym/Block.lean). The kernels are LLVM text (one `i32`
parameter, so the entry block is `%1`; the declarations and their attribute groups as the corpus
writes them, `llvm.vector.reduce.and` with `nocreateundeforpoison`), parsed and checked by the
importer; the obligations are evaluated at thread 0 of a launch of one thread from the empty
memory with the argument 5 (`entryV`), and the interpreter's registers after the summary's steps
from the same launch are the cross-check (`regsCheck`). Tests, all by evaluation:

* `pure4`: `reduce.and` of `splat (i1 true)`, of `zeroinitializer` and of a mask computed by
  `insertelement` from `icmp eq i32 %0, 5`, `stepvector` of `<4 x i32>`, and `extract` of
  `<2 x i32>` from it at index 2: the block checker gives the summary of block `%1` with five
  `SNode.callAt` nodes and no effect, its obligations hold at the launch, the checker accepts it
  with its own obligations (`coversAt false`), and each register the summary sets has under the
  summary the value the interpreter gives it (`true`, `false`, `true`, `<0, 1, 2, 3>`, `<2, 3>`).
* `pureAttr`: `reduce.and` with the call-site attribute `noundef` on its argument: the block
  checker refuses the block (`SState.argsOps` takes no call-site attribute), which the
  interpreter runs.
* `cz5`: `ctlz` of `%0` (5) with the flag `false`, `cttz` of it with `true`, `cttz` of 0 with
  `false`, `ctlz` of 0 with `true` and `ctlz` of `<2 x i32> splat (i32 1)`: five `SNode.callAt`
  nodes, the obligations hold, and the values are the interpreter's (29, 0, 32, `poison`,
  `<31, 31>`).
* `trapK`: `%2 = icmp eq i32 %0, 7`, a branch on it to block `%3`, which calls `llvm.trap` and
  branches to `%4`, and `%4`, `ret void`. The block checker accepts the table of the three
  blocks' summaries (`coversTable`); `%3`'s one node is the call's, whose obligation (that it has
  a value) is the abort. At the argument 5 the thread's walk is `%1`, `%4` and the walks pass
  the admission (`Kernel.check`, so `Kernel.sound_eval` applies at that launch); at 7 it is `%1`,
  `%3`, `%4`, the admission fails at the trap's obligation, and the interpreter's run aborts.

The helpers are MojoProofTest/SymLifetime.lean's (`prog`, `kern`, `faultStr`, `condMsg`,
`runMsg`) and MojoProofTest/SymGriddep.lean's (`entryLabel`, `summ`, `launch`, `entryV`,
`oblMsgs`, `run`: the entry block, the summary with the `alloca` flag off, the launch with the
argument 5). Each test is of one program; the obligations are of one context, thread and memory,
and the walks of one launch.
-/

namespace MojoProofTest.SymPure

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (prog kern faultStr condMsg runMsg)
open MojoProofTest.SymGriddep (entryLabel summ launch entryV oblMsgs run)

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`, with the three declarations and
the corpus's attribute groups for them. -/
def pureText (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>) #1\n" ++
  "declare <4 x i32> @llvm.stepvector.v4i32() #2\n" ++
  "declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg) #3\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable " ++
  "willreturn memory(none) }\n" ++
  "attributes #2 = { nocallback nofree nosync nounwind willreturn memory(none) }\n" ++
  "attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- The kernel with the five calls: `%7`, `%8` and `%9` are `reduce.and` of `splat (i1 true)`,
`zeroinitializer` and the mask `%6` (`%2 = icmp eq i32 %0, 5` in lane 0, `true` in the others),
`%10` is `stepvector`, `%11` is `extract` of `%10` at index 2. -/
def pure4 : String := pureText (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = insertelement <4 x i1> poison, i1 %2, i64 0\n" ++
  "  %4 = insertelement <4 x i1> %3, i1 true, i64 1\n" ++
  "  %5 = insertelement <4 x i1> %4, i1 true, i64 2\n" ++
  "  %6 = insertelement <4 x i1> %5, i1 true, i64 3\n" ++
  "  %7 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> splat (i1 true))\n" ++
  "  %8 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> zeroinitializer)\n" ++
  "  %9 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %6)\n" ++
  "  %10 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  "  %11 = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %10, i64 2)\n")

/-- The kernel with `reduce.and` of `splat (i1 true)` with the call-site attribute `noundef`. -/
def pureAttr : String :=
  pureText "  %2 = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> noundef splat (i1 true))\n"

-- The importer accepts both texts.
#guard [pure4, pureAttr].all fun s => (prog s) matches .ok _

-- the entry block of a kernel with one parameter is `%1`
#guard entryLabel pure4 == some 1

/-- A word as `i<w> <n>`; another scalar as its kind. -/
def scalarStr : Val → String
  | .bits w b => s!"i{w} {b.toNat}"
  | .ptr _ => "ptr"
  | .poison => "poison"
  | .undef => "undef"
  | .vec _ | .agg _ => "aggregate"

/-- A value: a vector by lane (`scalarStr`), else `scalarStr`. -/
def valStr : Val → String
  | .vec xs => "<" ++ ", ".intercalate (xs.map scalarStr) ++ ">"
  | v => scalarStr v

/-- A value or a fault (`valStr`, `faultStr`). -/
def exStr : Except Fault Val → String
  | .ok v => valStr v
  | .error e => faultStr e

/-- A node's constructor, for the nodes of these kernels. -/
def nodeKind : SNode → String
  | .icmp .. => "icmp"
  | .constAt .. => "constAt"
  | .insEltAt .. => "insEltAt"
  | .callAt .. => "callAt"
  | _ => "other"

/-- Thread `t` after `n` steps in context `c` from memory `m`, each of which continues it. -/
def stepsN (c : Ctx) : Nat → Thread → Mem → Option Thread
  | 0, t, _ => some t
  | n + 1, t, m => match step c t m with
    | .ok (.next t' m') => stepsN c n t' m'
    | _ => none

/-- **The cross-check**: each register the summary of text `s` sets, in the order of the block,
with its value under the summary (`SVal.eval` of its entry on the node values at the launch) and
its value in the interpreter's frame after the summary's `len` steps from the launch
(`stepsN`), each by `valStr`, both at the payload choices `oracle` (0 by default). -/
def regsCheck (s : String) (oracle : Nat → Nat → Nat := fun _ _ => 0) :
    Except String (List (Nat × String × String)) := do
  let some S := summ s | throw "no summary"
  let V ← entryV s oracle
  let (c, t, m) ← launch s oracle
  let some t' := stepsN c S.len t m | throw "the run stops"
  let f :: _ := t'.frames | throw "no frame"
  pure (S.regs.reverse.map fun (r, x) =>
    (r, exStr (x.eval V (vals V S.nodes)), (f.regs r).elim "none" valStr))

/-! ### Accepted: five calls -/

/--
info: some (["icmp", "constAt", "insEltAt", "insEltAt", "insEltAt", "insEltAt", "callAt", "callAt", "callAt", "callAt",
    "callAt"],
  0, 10)
-/
#guard_msgs (whitespace := lax) in
#eval (summ pure4).map fun S => (S.nodes.map nodeKind, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern pure4, entryLabel pure4, summ pure4 with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs pure4 with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i1 1", "i1 1"), (3, "<i1 1, poison, poison, poison>", "<i1 1, poison, poison, poison>"),
  (4, "<i1 1, i1 1, poison, poison>", "<i1 1, i1 1, poison, poison>"),
  (5, "<i1 1, i1 1, i1 1, poison>", "<i1 1, i1 1, i1 1, poison>"),
  (6, "<i1 1, i1 1, i1 1, i1 1>", "<i1 1, i1 1, i1 1, i1 1>"), (7, "i1 1", "i1 1"), (8, "i1 0", "i1 0"),
  (9, "i1 1", "i1 1"), (10, "<i32 0, i32 1, i32 2, i32 3>", "<i32 0, i32 1, i32 2, i32 3>"),
  (11, "<i32 2, i32 3>", "<i32 2, i32 3>")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck pure4

-- the summary's value of each register is the interpreter's
#guard match regsCheck pure4 with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

/-- info: "done at step 10" -/
#guard_msgs in
#eval run pure4

/-! ### Refused: a call-site attribute -/

-- `SState.argsOps` gives `none`: the argument has a call-site attribute
#guard (summ pureAttr).isNone

/-- info: "done at step 1" -/
#guard_msgs in
#eval run pureAttr

/-! ### Accepted: `ctlz` and `cttz` -/

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`, with the declarations of `ctlz` and
`cttz` at `i32` and of `ctlz` at `<2 x i32>` and the corpus's attribute group for them. -/
def czText (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "declare i32 @llvm.ctlz.i32(i32, i1 immarg) #1\n" ++
  "declare i32 @llvm.cttz.i32(i32, i1 immarg) #1\n" ++
  "declare <2 x i32> @llvm.ctlz.v2i32(<2 x i32>, i1 immarg) #1\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- The kernel with the five calls: `%2` is `ctlz` of `%0` with the flag `false`, `%3` `cttz` of
it with `true`, `%4` `cttz` of 0 with `false`, `%5` `ctlz` of 0 with `true` (`poison`), `%6`
`ctlz` of `<2 x i32> splat (i32 1)`. -/
def cz5 : String := czText (
  "  %2 = call i32 @llvm.ctlz.i32(i32 %0, i1 false)\n" ++
  "  %3 = call i32 @llvm.cttz.i32(i32 %0, i1 true)\n" ++
  "  %4 = call i32 @llvm.cttz.i32(i32 0, i1 false)\n" ++
  "  %5 = call i32 @llvm.ctlz.i32(i32 0, i1 true)\n" ++
  "  %6 = call <2 x i32> @llvm.ctlz.v2i32(<2 x i32> splat (i32 1), i1 false)\n")

/-- info: some (["callAt", "callAt", "callAt", "callAt", "callAt"], 0, 5) -/
#guard_msgs in
#eval (summ cz5).map fun S => (S.nodes.map nodeKind, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern cz5, entryLabel cz5, summ cz5 with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs cz5 with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i32 29", "i32 29"), (3, "i32 0", "i32 0"), (4, "i32 32", "i32 32"),
  (5, "poison", "poison"), (6, "<i32 31, i32 31>", "<i32 31, i32 31>")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck cz5

/-- info: "done at step 5" -/
#guard_msgs in
#eval run cz5

/-! ### A trap: accepted where no thread reaches it -/

/-- The kernel whose block `%3` calls `llvm.trap`, reached when `%0` is 7, with the declaration
and attribute group the corpus gives it. -/
def trapK : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n  %2 = icmp eq i32 %0, 7\n" ++
  "  br i1 %2, label %3, label %4\n\n3:\n  call void @llvm.trap()\n  br label %4\n\n" ++
  "4:\n  ret void\n}\n" ++
  "declare void @llvm.trap() #1\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { cold noreturn nounwind memory(inaccessiblemem: write) }\n"

/-- The table of the block checker's summaries of every block of `@k` of text `s`, each from after
its `phi`s, with the `alloca` flag off. -/
def sums (s : String) : Option (List (Nat × Summary)) := do
  let (P, K) ← kern s
  K.blocks.toList.mapM fun b => do
    let S ← summarizeAt false P K b.label (phiCount K b.label) fun σ tm => σ.exitAt K b.label tm
    pure (b.label, S)

/-- The walks of the threads of the launch of `@k` of text `s` as one thread with the argument
`a` from the empty memory (`Kernel.walks`, fuel 8, the choices of `launch`), by their labels, and
whether they pass the admission (`Kernel.check`). -/
def walkAt (s : String) (a : Nat) : Except String (List (List Nat) × Bool) := do
  let some (P, K) := kern s | throw "no kernel"
  let some T := sums s | throw "no table"
  match Grid.start P K Launch.one [.bits 32 a] {} (fun i => i) (fun _ _ => 0) with
  | .error e => throw s!"Grid.start: {faultStr e}"
  | .ok (g, c) =>
    let ps := Kernel.walks false P K Launch.one [.bits 32 a] {} T 8 (fun i => i) (fun _ _ => 0)
    pure (ps.map (·.map (·.1)), Kernel.check false g c ps)

/-- The interpreter's run of thread 0 of the launch with the argument `a`, at most 20 steps. -/
def runAt (s : String) (a : Nat) : String :=
  match kern s with
  | none => "no kernel"
  | some (P, K) =>
    match Grid.start P K Launch.one [.bits 32 a] {} (fun i => i) (fun _ _ => 0) with
    | .error e => s!"Grid.start: {faultStr e}"
    | .ok (g, c) => match g.threads[0]? with
      | some (Status.run t) => runMsg (c 0) 20 t g.mem
      | _ => "no running thread"

-- The importer accepts the text.
#guard (prog trapK) matches .ok _

-- the block checker accepts the table of the three blocks
#guard match kern trapK, sums trapK with
  | some (P, K), some T => T.map (·.1) == [1, 3, 4] && coversTable false P K T
  | _, _ => false

/-- info: some (["callAt"], ["ok", "abort: llvm.trap: the program aborts"]) -/
#guard_msgs in
#eval do
  let T ← sums trapK
  let S ← sumAt T 3
  let V ← (entryV trapK).toOption
  pure (S.nodes.map nodeKind, S.obls.map (condMsg V (vals V S.nodes)))

/-- info: Except.ok ([[1, 4]], true) -/
#guard_msgs in
#eval walkAt trapK 5

/-- info: Except.ok ([[1, 3, 4]], false) -/
#guard_msgs in
#eval walkAt trapK 7

/-- info: "done at step 2" -/
#guard_msgs in
#eval runAt trapK 5

/-- info: "step 2: abort: llvm.trap: the program aborts" -/
#guard_msgs in
#eval runAt trapK 7

end MojoProofTest.SymPure
