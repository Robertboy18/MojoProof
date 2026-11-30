import MojoProofTest.SymTyped
import MojoProof.LLVM.Printer

/-!
# The importer's static check of `select` and `llvm.vector.extract`, `null` operands and the
lifetime marker on `poison`, in the block checker

Each kernel is LLVM text in MojoProofTest/SymTyped.lean's frame (`kText`: `@k(i32 %0)`, launched
as one thread with the argument 5). Each group of tests says what it checks; there are four kinds:

* **a launch**: the importer accepts the text, `Func.check` accepts the kernel, the block checker
  summarizes the entry block (`summarizeAt false`), every obligation holds at the launch
  (`oblMsgs`), and each register's value under the summary is the interpreter's after the
  summary's steps (`regsCheck`);
* **a static refusal, no launch**: the importer accepts the text and `Func.check` refuses the
  kernel with the reason `Func.staticBad` gives (the message is pinned), so `Grid.start` refuses
  the launch (`run`), and the block checker gives no summary;
* **a summary only**: that the checker gives a summary, and its nodes, with no launch;
* **parse and print**: that a line parses to the instruction it writes and prints back to its
  tokens (`printDiff`).

The cases:

* `selC`, the form of line 718 of the kept file of test_grouped_matmul_rowwise_scaled_fp8's
  grouped_matmul_rowwise_scaled_fp8_kernel (digest 239420d163b68024), `%37 = select contract i1
  %36, float 0.000000e+00, float %34`: parse and print (the flag `contract` kept); a launch; and
  its summary is the flagless `selN`'s (summary only).
* `selNnan`, `select nnan i1 %2, float %3, float %3`, and `selCi`, `select contract i1 %2, i32 %0,
  i32 1`: static refusals naming the flag (`nnan` on a float result; `contract` on an integer
  result).
* `selTy`: `select i8 2, float %3, double %4`, `select i8 2, float %3, float %3`,
  `select i1 %2, <2 x i32> %5, <4 x i32> %6` and `select <2 x i1> %8, <4 x i32> %6, <4 x i32> %6`:
  static refusals; `select i1 %2, float %3, float %3` (the control: the same block's other
  statements are in the fragment), `select <2 x i1> %8, <2 x i32> %5, <2 x i32> %5` and
  `select i1 %2, <4 x i32> %6, <4 x i32> %6` (an `i1` condition selects a whole vector): launches.
* `selNull`: `select i1 %2, ptr null, ptr %4` and `select i1 %2, ptr addrspace(3) %3,
  ptr addrspace(3) null`: a launch (`SVal.null`); `%5` is the pointer `null` (block 0, offset 0).
* `extAt "i64 %4" true` (an SSA index, 2 at the launch), `extAt "i64 1" true`, `extAt "i64 4"
  true` and the same three without `immarg` on the declaration's index: static refusals;
  `extAt "i64 2"`, with and without `immarg`: launches, `%5` is `<2, 3>`.
* `lifePoison`: `llvm.lifetime.start.p0(ptr poison)` and `llvm.lifetime.end.p0(ptr poison)`
  between two `add`s: a launch, with no node and no effect for the markers (`SState.lifeNoop`),
  the `alloca` flag off; with the flag on, a summary only, the same nodes.
-/

namespace MojoProofTest.SymStatic

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymTyped (kText regsCheck kinds)
open MojoProofTest.SymLifetime (prog kern faultStr)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)

/-- `Func.check` of `@k` in the program of text `s`: `ok`, or the fault. -/
def checkMsg (s : String) : String :=
  match kern s with
  | some (P, K) => match K.check P.module with
    | .ok () => "ok"
    | .error e => faultStr e
  | none => "no kernel"

/-- Every obligation of the summary of text `s` holds at the launch (`oblMsgs`). -/
def oblsOk (s : String) : Bool :=
  match oblMsgs s with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/-- Each register's value under the summary of text `s` is the interpreter's (`regsCheck`). -/
def regsAgree (s : String) : Bool :=
  match regsCheck s with
  | .ok l => !l.isEmpty && l.all fun (_, a, b) => a == b
  | .error _ => false

/-- A launch (the module docstring): `Func.check` accepts, the summary exists, every obligation
holds and every register agrees. -/
def launchOk (s : String) : Bool :=
  checkMsg s == "ok" && (summ s).isSome && oblsOk s && regsAgree s

/-- The value of register `r` under the summary of text `s` and in the interpreter's frame
(`regsCheck`). -/
def regAt (s : String) (r : Nat) : Option (String × String) :=
  match regsCheck s with
  | .ok l => l.lookup r
  | .error _ => none

/-! ### `select contract` on a float result: the kept file's line -/

/-- The kept file's form: `%4` is `0.0` if `%0 = 5`, else `%0` as a float, with the flag `f`
(`contract ` or none). -/
def selWith (f : String) : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  s!"  %4 = select {f}i1 %2, float 0.000000e+00, float %3\n") ""

/-- With `contract`. -/
def selC : String := selWith "contract "

/-- Without flags. -/
def selN : String := selWith ""

-- parse and print: the line parses to a `select` with the flag `contract` alone, and the module
-- prints back to the text's tokens
#guard match parse selC.toUTF8 with
  | .ok m => printDiff selC.toUTF8 m == none &&
    (m.funcs.find? (·.name == "k") |>.bind (·.blocks[0]?) |>.bind (·.stmts[2]?)).any fun st =>
      match st.inst with
      | .select fm _ _ _ => fm == { contract := true }
      | _ => false
  | .error _ => false

-- the printed line
/-- info: some "%4 = select contract i1 %2, float 0.000000e+00, float %3" -/
#guard_msgs in
#eval (kern selC).bind fun (_, K) =>
  (K.blocks[0]?.bind (·.stmts[2]?)).map (Printer.stmt K.names)

-- a launch: `Func.check` accepts, every obligation holds, and the registers agree; `%4` is the
-- bits of 0.0
#guard launchOk selC
#guard (regAt selC 4) == some ("i32 0", "i32 0")

-- summary only: the summary is the flagless form's, node for node
#guard (summ selC).isSome && (summ selC).map (·.nodes) == (summ selN).map (·.nodes)
#guard launchOk selN

/-! ### `select` with a refused flag: static refusals naming the flag -/

/-- `%4 = select` with the flags `f` and the arms `arms` (`%3` is `%0` as a float). -/
def selFlags (f arms : String) : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  s!"  %4 = select {f} i1 %2, {arms}\n") ""

/-- `nnan` on a float result. -/
def selNnan : String := selFlags "nnan" "float %3, float %3"

/-- `contract` on an integer result. -/
def selCi : String := selFlags "contract" "i32 %0, i32 1"

-- the importer accepts both texts
#guard (prog selNnan) matches .ok _
#guard (prog selCi) matches .ok _

-- a static refusal, no launch: `nnan` on a float result
/--
info: "unsupported: select with the fast-math flags nnan on a floating-point result: only contract,
  on a floating-point result, is admitted in @k"
-/
#guard_msgs (whitespace := lax) in
#eval checkMsg selNnan

-- a static refusal, no launch: `contract` on an integer result
/--
info: "unsupported: select with the fast-math flags contract on a non-floating-point result: only
  contract, on a floating-point result, is admitted in @k"
-/
#guard_msgs (whitespace := lax) in
#eval checkMsg selCi

-- the launch is refused, and the block checker gives no summary
#guard (run selNnan).startsWith "Grid.start: unsupported: select with the \
  fast-math flags nnan"
#guard (run selCi).startsWith "Grid.start: unsupported: select with the \
  fast-math flags contract"
#guard (summ selNnan).isNone && (summ selCi).isNone

/-! ### `select`'s operand types -/

/-- The block: `%2` an `i1`, `%3` a float, `%4` a double, `%5` a `<2 x i32>` (`<0, 1>`), `%6` a
`<4 x i32>` (`<0, 1, 2, 3>`), `%8` the `<2 x i1>` `<%2, false>`, then `%9 = sel`. -/
def selTy (sel : String) : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  "  %4 = fpext float %3 to double\n" ++
  "  %5 = call <2 x i32> @llvm.stepvector.v2i32()\n" ++
  "  %6 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  "  %7 = insertelement <2 x i1> poison, i1 %2, i64 0\n" ++
  "  %8 = insertelement <2 x i1> %7, i1 false, i64 1\n" ++
  s!"  %9 = {sel}\n")
  ("declare <2 x i32> @llvm.stepvector.v2i32() #1\n" ++
   "declare <4 x i32> @llvm.stepvector.v4i32() #1\n")

-- static refusals, no launch: arms of different types, a condition of another type, arms of
-- another number of lanes than the condition
/--
info: ["unsupported: select with arms of different types in @k",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in @k",
  "unsupported: select with arms of different types in @k",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in @k"]
-/
#guard_msgs (whitespace := lax) in
#eval ["select i8 2, float %3, double %4", "select i8 2, float %3, float %3",
  "select i1 %2, <2 x i32> %5, <4 x i32> %6", "select <2 x i1> %8, <4 x i32> %6, <4 x i32> %6"].map
  (checkMsg ∘ selTy)

-- the four: the importer accepts the texts, the launch is refused and the block checker gives no
-- summary
#guard ["select i8 2, float %3, double %4", "select i8 2, float %3, float %3",
  "select i1 %2, <2 x i32> %5, <4 x i32> %6",
  "select <2 x i1> %8, <4 x i32> %6, <4 x i32> %6"].all fun sel =>
    (prog (selTy sel)) matches .ok _ &&
    (run (selTy sel)).startsWith "Grid.start: unsupported: select" && (summ (selTy sel)).isNone

-- launches: the control (the block's other statements are in the fragment), a vector condition
-- on arms of its lanes, an `i1` condition on whole vectors
#guard launchOk (selTy "select i1 %2, float %3, float %3")
#guard launchOk (selTy "select <2 x i1> %8, <2 x i32> %5, <2 x i32> %5")
#guard launchOk (selTy "select i1 %2, <4 x i32> %6, <4 x i32> %6")
#guard (regAt (selTy "select i1 %2, <4 x i32> %6, <4 x i32> %6") 9).map (·.1) ==
  some "<i32 0, i32 1, i32 2, i32 3>"
#guard (regAt (selTy "select <2 x i1> %8, <2 x i32> %5, <2 x i32> %5") 9).map (·.1) ==
  some "<i32 0, i32 1>"

/-! ### The pointer constant `null` -/

/-- `%5` picks `null` over the generic pointer `%4` to element 1 of the shared global `@sh`; `%6`
picks the shared pointer `%3` over `ptr addrspace(3) null`. -/
def selNull : String := kText "@sh = internal addrspace(3) global [8 x i32] undef, align 4\n" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = getelementptr inbounds i32, ptr addrspace(3) @sh, i64 1\n" ++
  "  %4 = addrspacecast ptr addrspace(3) %3 to ptr\n" ++
  "  %5 = select i1 %2, ptr null, ptr %4\n" ++
  "  %6 = select i1 %2, ptr addrspace(3) %3, ptr addrspace(3) null\n") ""

-- a launch: every obligation holds and the registers agree; `%5` is `null`, `%6` is `%3`
#guard launchOk selNull
#guard (regAt selNull 5) == some ("ptr 0+0", "ptr 0+0")
#guard (regAt selNull 6).map (·.1) == (regAt selNull 3).map (·.1)
#guard (kinds selNull).map (·.count "select") == some 2

/-! ### `llvm.vector.extract`'s index -/

/-- `extract` of `<2 x i32>` from `%2` (`stepvector`, `<0, 1, 2, 3>`) at the index operand
`idx`, with `immarg` on the declaration's index when `imm`; `%4` is 2 at the launch. -/
def extAt (idx : String) (imm : Bool) : String := kText "" (
  "  %2 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  "  %3 = sub i32 %0, 3\n" ++
  "  %4 = zext i32 %3 to i64\n" ++
  s!"  %5 = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %2, {idx})\n")
  ("declare <4 x i32> @llvm.stepvector.v4i32() #1\n" ++
   s!"declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, \
     i64{if imm then " immarg" else ""}) #1\n")

-- static refusals, no launch: an SSA index, index 1 (not a multiple of 2) and index 4 (the
-- result past the source's 4 lanes), each with and without `immarg`
/--
info: ["unsupported: @llvm.vector.extract.v2i32.v4i32 at an index that is not an integer constant
  in @k",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in @k",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 4, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in @k"]
-/
#guard_msgs (whitespace := lax) in
#eval ["i64 %4", "i64 1", "i64 4"].map fun i => checkMsg (extAt i true)

#guard ["i64 %4", "i64 1", "i64 4"].all fun i =>
  checkMsg (extAt i false) == checkMsg (extAt i true)

-- the importer accepts the six texts without `immarg`, and the launch is refused
#guard ["i64 %4", "i64 1", "i64 4"].all fun i =>
  (prog (extAt i false)) matches .ok _ &&
  (run (extAt i false)).startsWith "Grid.start: unsupported: @llvm.vector.extract.v2i32.v4i32 at"

-- launches: index 2, with and without `immarg`; `%5` is `<2, 3>`
#guard launchOk (extAt "i64 2" true) && launchOk (extAt "i64 2" false)
#guard (regAt (extAt "i64 2" true) 5) == some ("<i32 2, i32 3>", "<i32 2, i32 3>")
#guard (regAt (extAt "i64 2" false) 5) == some ("<i32 2, i32 3>", "<i32 2, i32 3>")

/-! ### The lifetime marker on `poison` -/

/-- `%2 = %0 + 1`, `lifetime.start` on `poison`, `%3 = %2 + 1`, `lifetime.end` on `poison`. -/
def lifePoison : String := kText "" (
  "  %2 = add i32 %0, 1\n" ++
  "  call void @llvm.lifetime.start.p0(ptr poison)\n" ++
  "  %3 = add i32 %2, 1\n" ++
  "  call void @llvm.lifetime.end.p0(ptr poison)\n")
  ("declare void @llvm.lifetime.start.p0(ptr captures(none)) #2\n" ++
   "declare void @llvm.lifetime.end.p0(ptr captures(none)) #2\n" ++
   "attributes #2 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n")

-- a launch, the `alloca` flag off: two nodes (the `add`s), no effect, four statements; every
-- obligation holds and the registers agree (`%2` is 6, `%3` is 7); the run completes
#guard launchOk lifePoison
/-- info: some (2, 0, 4) -/
#guard_msgs in
#eval (summ lifePoison).map fun S => (S.nodes.length, S.effs.length, S.len)
#guard (regAt lifePoison 2) == some ("i32 6", "i32 6") &&
  (regAt lifePoison 3) == some ("i32 7", "i32 7")
/-- info: "done at step 4" -/
#guard_msgs in
#eval run lifePoison

-- summary only, the `alloca` flag on: the same nodes and no effect
#guard match kern lifePoison, entryLabel lifePoison with
  | some (P, K), some l =>
    ((summarizeAt true P K l 0 fun σ tm => σ.exitAt K l tm).map fun S =>
      (S.nodes, S.effs.length)) == (summ lifePoison).map fun S => (S.nodes, 0)
  | _, _ => false

end MojoProofTest.SymStatic
