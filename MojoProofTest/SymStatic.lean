import MojoProofTest.SymTyped
import MojoProof.LLVM.Printer

/-!
# The importer's static check of `select` and `llvm.vector.extract`, `null` operands and the
lifetime marker on `poison`, in the block checker

Each kernel is LLVM text in MojoProofTest/SymTyped.lean's frame (`kText`: `@k(i32 %0)`, launched
as one thread with the argument 5). Each group of tests says what it checks; there are five
kinds, each named by the stage it checks:

* **a launch**: the importer accepts the text, `Func.check` accepts the kernel, the block checker
  summarizes the entry block (`summarizeAt false`), every obligation holds at the launch
  (`oblMsgs`), and each register's value under the summary is the interpreter's after the
  summary's steps (`regsCheck`);
* **an import refusal**: the importer (`MojoProofTest.SymLifetime.prog`: the parse, then
  `Module.check` with the empty digest) refuses the text with the reason `Inst.staticBad` gives and
  the function, block and statement (the message is pinned), so there is no program: no launch and
  no summary (`kern` gives none, asserted);
* **the semantics' own check**: the module the text parses to, without the importer's check, has
  its kernel refused by `Func.check` with the same reason (`parsedCheckMsg`, pinned), the check a
  launch makes of a `Program` built otherwise;
* **a summary only**: that the checker gives a summary, and its nodes, with no launch;
* **parse and print**: that a line parses to the instruction it writes and prints back to its
  tokens (`printDiff`).

The cases:

* `selC`, the form of line 718 of the kept file of test_grouped_matmul_rowwise_scaled_fp8's
  grouped_matmul_rowwise_scaled_fp8_kernel (digest 239420d163b68024), `%37 = select contract i1
  %36, float 0.000000e+00, float %34`: parse and print (the flag `contract` kept); a launch; and
  its summary is the flagless `selN`'s (summary only).
* `selNnan`, `select nnan i1 %2, float %3, float %3`, and `selCi`, `select contract i1 %2, i32 %0,
  i32 1`: import refusals naming the flag (`nnan` on a float result; `contract` on an integer
  result), and the semantics' own check.
* `selTy`: `select i8 2, float %3, double %4`, `select i8 2, float %3, float %3`,
  `select i1 %2, <2 x i32> %5, <4 x i32> %6` and `select <2 x i1> %8, <4 x i32> %6, <4 x i32> %6`:
  import refusals, and the semantics' own check; `select i1 %2, float %3, float %3` (the control:
  the same block's other statements are in the fragment), `select <2 x i1> %8, <2 x i32> %5,
  <2 x i32> %5` and `select i1 %2, <4 x i32> %6, <4 x i32> %6` (an `i1` condition selects a whole
  vector): launches.
* `selAgg`: `select contract i1 %2` on two `[2 x float]` constants and on two
  `{ float, float }` constants (`Ty.floating`: LangRef's floating-point types for the flags take
  arrays and homogeneous literal structs of floating-point scalars): the importer accepts them,
  the launch runs, and the block checker gives no summary (`SState.op` takes no aggregate
  constant: the library's restriction); `select contract` on `{ float, i32 }`: an import refusal.
* `selProd "contract "`: `select i1 %2, float %4, float %3` where `%4` is an `fmul contract`,
  then `fsub contract` of the result: the importer accepts it and the launch runs, and the block
  checker gives no summary (`SState.noProd`: the semantics forwards `%4`'s operands to the
  result, `selectProd`, and the node does not carry them); `selProd ""` (a plain `fmul`): a
  launch, `%5` is 25.0. `selParam "float"`, a `select` of the float parameter (a register at the
  block entry): no summary; `selParam "i32"`: a summary (both summary only).
* `selNull`: `select i1 %2, ptr null, ptr %4` and `select i1 %2, ptr addrspace(3) %3,
  ptr addrspace(3) null`: a launch (`SVal.null`); `%5` is the pointer `null` (block 0, offset 0).
* `extAt "i64 %4" true` (an SSA index, 2 at the launch), `extAt "i64 1" true`, `extAt "i64 4"
  true` and the same three without `immarg` on the declaration's index: import refusals (the
  SSA index as an argument at an immediate position, `Intrinsic.imm`), and the semantics' own
  check; `extAt "i64 2"`, with and without `immarg`: launches, `%5` is `<2, 3>`;
  `extAt "i64 0"` and `extAt "i64 zeroinitializer"` (LangRef, "Complex Constants": a scalar
  `zeroinitializer` is the zero of its type), with `immarg`: launches, `%5` is `<0, 1>`.
* `lifePoison`: `llvm.lifetime.start.p0(ptr poison)` and `llvm.lifetime.end.p0(ptr poison)`
  between two `add`s: a launch, with no node and no effect for the markers (`SState.lifeNoop`),
  the `alloca` flag off; with the flag on, a summary only, the same nodes.
* `retH "i32" "ret void"` (a `ret void` in the helper `@h` of result type `i32`, which the kernel
  calls, ignoring the result) and `retH "void" "ret i32 0"`: import refusals (`Term.retBad` in the
  static check; the operand typing refuses the second first), and the semantics' own check of
  `@h` (`parsedFnMsg`, `Func.check` as at a call); `retH "i32" "ret i32 0"` and `retH "void" "ret
  void"`: the importer and `Func.check` accept them and the run completes.
* `redImm "<2 x i1> zeroinitializer"`, the vector constant at the parameter of
  `llvm.vector.reduce.and.v2i1` declared `immarg`: the importer and `Func.check` of the kernel
  accept it, the run faults at the call (`Value.immargOk` at the written type) and the block
  checker gives no summary; without `immarg`, a launch.
-/

namespace MojoProofTest.SymStatic

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymTyped (kText regsCheck kinds parsedCheckMsg)
open MojoProofTest.SymLifetime (prog kern faultStr)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)

/-- `Func.check` of `@k` in the program of text `s`: `ok`, or the fault; `no kernel` when the
importer refuses the text. -/
def checkMsg (s : String) : String :=
  match kern s with
  | some (P, K) => match K.check P.module with
    | .ok () => "ok"
    | .error e => faultStr e
  | none => "no kernel"

/-- The importer's verdict on text `s` (MojoProofTest/SymLifetime.lean's `prog`: the parse, then
`Module.check`): `ok`, or its refusal. -/
def importMsg (s : String) : String :=
  match prog s with
  | .ok _ => "ok"
  | .error e => e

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

/-! ### `select` with a refused flag: import refusals naming the flag -/

/-- `%4 = select` with the flags `f` and the arms `arms` (`%3` is `%0` as a float). -/
def selFlags (f arms : String) : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  s!"  %4 = select {f} i1 %2, {arms}\n") ""

/-- `nnan` on a float result. -/
def selNnan : String := selFlags "nnan" "float %3, float %3"

/-- `contract` on an integer result. -/
def selCi : String := selFlags "contract" "i32 %0, i32 1"

-- an import refusal: `nnan` on a float result, at statement 2 of `@k`'s entry block `%1`
/--
info: "unsupported: select with the fast-math flags nnan on a floating-point result: only contract,
  on a floating-point result, is admitted in '@k' (block '%1', statement 2)"
-/
#guard_msgs (whitespace := lax) in
#eval importMsg selNnan

-- an import refusal: `contract` on an integer result
/--
info: "unsupported: select with the fast-math flags contract on a non-floating-point result: only
  contract, on a floating-point result, is admitted in '@k' (block '%1', statement 2)"
-/
#guard_msgs (whitespace := lax) in
#eval importMsg selCi

-- no program, so no launch and no summary
#guard (kern selNnan).isNone && (kern selCi).isNone
#guard (summ selNnan).isNone && (summ selCi).isNone

-- the semantics' own check: `Func.check` refuses the parsed module's kernel with the reasons
/--
info: ["unsupported: select with the fast-math flags nnan on a floating-point result: only contract,
  on a floating-point result, is admitted in @k",
  "unsupported: select with the fast-math flags contract on a non-floating-point result: only
  contract, on a floating-point result, is admitted in @k"]
-/
#guard_msgs (whitespace := lax) in
#eval [selNnan, selCi].map parsedCheckMsg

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

/-- The four refused `select`s: arms of different types, a condition of another type, arms of
another number of lanes than the condition. -/
def selTyBad : List String :=
  ["select i8 2, float %3, double %4", "select i8 2, float %3, float %3",
   "select i1 %2, <2 x i32> %5, <4 x i32> %6", "select <2 x i1> %8, <4 x i32> %6, <4 x i32> %6"]

-- import refusals, at statement 7 of `@k`'s entry block `%1`
/--
info: ["unsupported: select with arms of different types in '@k' (block '%1', statement 7)",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in '@k' (block
  '%1', statement 7)",
  "unsupported: select with arms of different types in '@k' (block '%1', statement 7)",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in '@k' (block
  '%1', statement 7)"]
-/
#guard_msgs (whitespace := lax) in
#eval selTyBad.map (importMsg ∘ selTy)

-- no program, so no launch and no summary
#guard selTyBad.all fun sel => (kern (selTy sel)).isNone && (summ (selTy sel)).isNone

-- the semantics' own check: `Func.check` refuses the parsed module's kernel with the reasons
/--
info: ["unsupported: select with arms of different types in @k",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in @k",
  "unsupported: select with arms of different types in @k",
  "unsupported: select whose condition is not i1, or <n x i1> with arms of n lanes in @k"]
-/
#guard_msgs (whitespace := lax) in
#eval selTyBad.map (parsedCheckMsg ∘ selTy)

-- launches: the control (the block's other statements are in the fragment), a vector condition
-- on arms of its lanes, an `i1` condition on whole vectors
#guard launchOk (selTy "select i1 %2, float %3, float %3")
#guard launchOk (selTy "select <2 x i1> %8, <2 x i32> %5, <2 x i32> %5")
#guard launchOk (selTy "select i1 %2, <4 x i32> %6, <4 x i32> %6")
#guard (regAt (selTy "select i1 %2, <4 x i32> %6, <4 x i32> %6") 9).map (·.1) ==
  some "<i32 0, i32 1, i32 2, i32 3>"
#guard (regAt (selTy "select <2 x i1> %8, <2 x i32> %5, <2 x i32> %5") 9).map (·.1) ==
  some "<i32 0, i32 1>"

/-! ### `select contract` on arrays and structs of floats -/

/-- `%3` and `%4` are `select contract` on the `[2 x float]` constants `[1.0, 2.0]` and
`zeroinitializer`, and on two `{ float, float }` zeros; `%2` is true at the launch. -/
def selAgg : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = select contract i1 %2, [2 x float] [float 1.000000e+00, float 2.000000e+00], " ++
  "[2 x float] zeroinitializer\n" ++
  "  %4 = select contract i1 %2, { float, float } zeroinitializer, " ++
  "{ float, float } zeroinitializer\n") ""

-- the importer accepts the text and `Func.check` the kernel; the launch runs to the end
#guard importMsg selAgg == "ok" && checkMsg selAgg == "ok"
/-- info: "done at step 3" -/
#guard_msgs in
#eval run selAgg

-- the block checker gives no summary: `SState.op` takes no aggregate constant (the library's
-- restriction, not LLVM's)
#guard (summ selAgg).isNone

-- an import refusal: `contract` on a struct of a float and an `i32`, which is no floating-point
-- type
/--
info: "unsupported: select with the fast-math flags contract on a non-floating-point result: only
  contract, on a floating-point result, is admitted in '@k' (block '%1', statement 1)"
-/
#guard_msgs (whitespace := lax) in
#eval importMsg (kText "" ("  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = select contract i1 %2, { float, i32 } zeroinitializer, " ++
  "{ float, i32 } zeroinitializer\n") "")

/-! ### A float `select` whose arm may carry `fmul contract` operands -/

/-- `%4` is `%3 * %3` (`fmul` with the flags `f`; `%3` is `%0` as a float, 5.0), `%5` picks `%4`
over `%3` (`%2` is true at the launch), `%6` is `%5 - 1.0` (`fsub contract`). -/
def selProd (f : String) : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  s!"  %4 = fmul {f}float %3, %3\n" ++
  "  %5 = select i1 %2, float %4, float %3\n" ++
  "  %6 = fsub contract float %5, 1.000000e+00\n") ""

-- with `fmul contract`: the importer accepts the text and the launch runs, but the block checker
-- gives no summary (`SState.noProd`: `exec` forwards `%4`'s operands to `%5`, `selectProd`, which
-- the node `SNode.select` does not carry)
#guard importMsg (selProd "contract ") == "ok" && run (selProd "contract ") == "done at step 5"
#guard (summ (selProd "contract ")).isNone

-- with a plain `fmul`, no arm has operands: a launch, every obligation holds and the registers
-- agree; `%5` is 25.0 and `%6` is 24.0
#guard launchOk (selProd "")
#guard (regAt (selProd "") 5).map (·.1) == some "i32 1103626240" &&
  (regAt (selProd "") 6).map (·.1) == some "i32 1103101952"

/-- `%4` picks the parameter `%1`, a register at the block entry, over `2.0` at type `t` (`%1`
is written at type `t`, `float` or `i32`). -/
def selParam (t : String) : String :=
  s!"define ptx_kernel void @k(i32 %0, {t} %1) \{\n  %3 = icmp eq i32 %0, 5\n" ++
  s!"  %4 = select i1 %3, {t} %1, {t} {if t == "float" then "2.000000e+00" else "2"}\n" ++
  "  ret void\n}\n"

-- a summary only: at `float`, the block checker gives none (`SState.noProd`: the operands of a
-- register at the block entry are the valuation's, which the block does not know); at `i32`
-- (no floating-point type, so no operands) it gives one
#guard importMsg (selParam "float") == "ok" && (summ (selParam "float")).isNone
#guard (summ (selParam "i32")).isSome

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

-- import refusals: an SSA index (an argument at an immediate position, `Intrinsic.imm`), index 1
-- (not a multiple of 2) and index 4 (the result past the source's 4 lanes), at statement 3 of
-- `@k`'s entry block `%1`, each with and without `immarg`
/--
info: ["not well formed: argument 1 (from 0) of the call of '@llvm.vector.extract.v2i32.v4i32'
  in '@k' (block '%1', statement 3) is %4 at type i64, not a constant, where the intrinsic takes a
  constant whatever its declaration says (LangRef's Arguments of the intrinsic, or the PTX ISA's
  for cp.async.wait.group; a constant integer, not undef or poison)",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in '@k' (block '%1', statement 3)",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 4, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in '@k' (block '%1', statement 3)"]
-/
#guard_msgs (whitespace := lax) in
#eval ["i64 %4", "i64 1", "i64 4"].map fun i => importMsg (extAt i true)

#guard ["i64 %4", "i64 1", "i64 4"].all fun i =>
  importMsg (extAt i false) == importMsg (extAt i true)

-- no program, so no launch and no summary
#guard ["i64 %4", "i64 1", "i64 4"].all fun i => [true, false].all fun imm =>
  (kern (extAt i imm)).isNone && (summ (extAt i imm)).isNone

-- the semantics' own check: `Func.check` refuses the parsed module's kernel with the reasons
/--
info: ["unsupported: @llvm.vector.extract.v2i32.v4i32 at an index that is not an integer constant
  in @k",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in @k",
  "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 4, not a multiple of the result's 2 lanes
  with the result inside the source's 4 lanes in @k"]
-/
#guard_msgs (whitespace := lax) in
#eval ["i64 %4", "i64 1", "i64 4"].map fun i => parsedCheckMsg (extAt i true)

#guard ["i64 %4", "i64 1", "i64 4"].all fun i =>
  parsedCheckMsg (extAt i false) == parsedCheckMsg (extAt i true)

-- launches: index 2, with and without `immarg`; `%5` is `<2, 3>`
#guard launchOk (extAt "i64 2" true) && launchOk (extAt "i64 2" false)
#guard (regAt (extAt "i64 2" true) 5) == some ("<i32 2, i32 3>", "<i32 2, i32 3>")
#guard (regAt (extAt "i64 2" false) 5) == some ("<i32 2, i32 3>", "<i32 2, i32 3>")

-- launches: index 0 written as `i64 0` and as `i64 zeroinitializer`, with `immarg` (the
-- importer, `Func.check`'s `immarg` check and the block checker's take both); `%5` is `<0, 1>`
#guard launchOk (extAt "i64 0" true) && launchOk (extAt "i64 zeroinitializer" true)
#guard (regAt (extAt "i64 0" true) 5) == some ("<i32 0, i32 1>", "<i32 0, i32 1>")
#guard (regAt (extAt "i64 zeroinitializer" true) 5) == some ("<i32 0, i32 1>", "<i32 0, i32 1>")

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

/-! ### `ret` at the function's result type -/

/-- `Func.check` of the function `@name` of the module text `s` parses to, without the importer's
check (a `Program` built otherwise): `ok`, or the fault; `no function` if there is none. -/
def parsedFnMsg (s name : String) : String :=
  match parse s.toUTF8 with
  | .ok m => match m.funcs.toList.find? (·.name == name) with
    | some F => match F.check m with
      | .ok () => "ok"
      | .error e => faultStr e
    | none => "no function"
  | .error e => e

/-- The kernel calls `@h`, of result type `ty`, and ignores the result; `@h`'s one block is
`body`. -/
def retH (ty body : String) : String :=
  kText "" s!"  call {ty} @h()\n" s!"define {ty} @h() #0 \{\n  {body}\n}\n"

-- import refusals: `ret void` in `@h` of result type `i32` (the static check, `Term.retBad`), and
-- `ret i32 0` in `@h` of result type `void` (the operand typing, `Func.typeBad`, refuses it
-- first, at its `ret` type check); no program, so no launch and no summary
/--
info: ["unsupported: ret void in a function whose result type is not void in '@h' (block '%0',
  terminator)",
  "type mismatch in '@h' (block '%0', terminator): ret written at type i32, the function's result
  type void"]
-/
#guard_msgs (whitespace := lax) in
#eval [retH "i32" "ret void", retH "void" "ret i32 0"].map importMsg

#guard [retH "i32" "ret void", retH "void" "ret i32 0"].all fun s =>
  (kern s).isNone && (summ s).isNone

-- the semantics' own check: `Func.check` of `@h` in the parsed module, as at a call, refuses both
/--
info: ["unsupported: ret void in a function whose result type is not void in @h",
  "unsupported: ret with a value in a void function in @h"]
-/
#guard_msgs (whitespace := lax) in
#eval [retH "i32" "ret void", retH "void" "ret i32 0"].map (parsedFnMsg · "h")

-- the controls, `ret i32 0` in `@h` of result type `i32` and `ret void` in a `void` `@h`: the
-- importer and `Func.check` accept them, and the run completes
#guard [retH "i32" "ret i32 0", retH "void" "ret void"].all fun s =>
  importMsg s == "ok" && parsedFnMsg s "h" == "ok" && checkMsg s == "ok" &&
    (run s).startsWith "done"

/-! ### An `immarg` argument of a vector type -/

/-- `llvm.vector.reduce.and` of `<2 x i1>` on the argument `arg`, its one parameter declared
`immarg` (LangRef's declaration has none). -/
def redImm (arg : String) : String :=
  kText "" s!"  %2 = call i1 @llvm.vector.reduce.and.v2i1({arg})\n"
    "declare i1 @llvm.vector.reduce.and.v2i1(<2 x i1> immarg) #1\n"

-- `<2 x i1> zeroinitializer` is a vector constant, no immediate (`Value.immargOk` at its written
-- type): the importer accepts the text (it does not read `immarg`) and `Func.check` the kernel;
-- the run faults at the call (`exec`'s `immarg` check) and the block checker gives no summary
-- (`SState.argsOps`, the same check)
#guard importMsg (redImm "<2 x i1> zeroinitializer") == "ok"
#guard checkMsg (redImm "<2 x i1> zeroinitializer") == "ok"
/-- info: "step 0: unsupported: immarg argument that is not a constant" -/
#guard_msgs in
#eval run (redImm "<2 x i1> zeroinitializer")
#guard (summ (redImm "<2 x i1> zeroinitializer")).isNone

-- the same declaration without `immarg`: a launch, `%2` is false
#guard launchOk (kText "" "  %2 = call i1 @llvm.vector.reduce.and.v2i1(<2 x i1> zeroinitializer)\n"
  "declare i1 @llvm.vector.reduce.and.v2i1(<2 x i1>) #1\n")

end MojoProofTest.SymStatic
