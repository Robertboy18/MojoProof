import MojoProofTest.SymPure

/-!
# Typed cases of the block checker: `select`, `minmax`, `extract`, `stepvector`, lifetime markers

Each kernel is LLVM text, parsed and checked by the importer; the obligations are evaluated at
thread 0 of a launch of one thread from the empty memory with the argument 5
(MojoProofTest/SymGriddep.lean's `entryV`, `oblMsgs`, `run`), and the interpreter's registers
after the summary's steps from the same launch are the cross-check (`regsCheck`, a pointer by its
block and offset). Each case says its stage: the importer's verdict (an import refusal, its
message pinned, leaves no program, so no summary and no launch), the semantics' own check
(`parsedCheckMsg`: `Func.check` on the parsed module, without the importer's check), the block
checker's summary, or a launch (the obligations and the cross-check). Tests, all by evaluation:

* `selFloat`: `select i1 %2, float %4, float %3`, the form of the sweep's first gap in the kept
  file of fuzz_rms_norm's rms_norm_gpu_warp_per_row_float32_True_2 (digest d8307f083a7e9531),
  line 70, `%54 = select i1 %52, float %53, float %48`: one node `SNode.select`, the obligations
  hold, and the summary's value of each register is the interpreter's (`%5`: the bits of 6.0).
* `selPtr`: `select i1 %2, ptr %5, ptr %6` on two `addrspacecast`s of `getelementptr`s of a
  shared global, the form of the kept file of test_fused_qkv's
  matmul_kernel_naive_epilogue_fn_float32_float32_float32_True_16 (digest 24d13c5a891cdd3e),
  line 109, `%99 = select i1 %97, ptr %92, ptr %83`: the summary's value of `%7` is the
  interpreter's, the pointer of `%5`.
* `selVec`: `select <4 x i1> %7, <4 x i32> %8, <4 x i32> %9`, a vector condition (built by
  `insertelement` from two `icmp`s and `i1 false`) that is true at lanes 0 and 2 and false at
  lanes 1 and 3: one node `SNode.select`, the obligations hold, and the summary's value of each
  register is the interpreter's; `%10` is `<0, 2, 2, 6>`, lane by lane `%8` (`<0, 1, 2, 3>`)
  where the condition is true and `%9` (`<0, 2, 4, 6>`) where it is false.
* `mmText`: `smax` of two `<4 x i32>` registers and `smin` of one with `zeroinitializer` are
  `SNode.callAt` (the semantics' `intrinsic`, lane by lane), and their obligations hold;
  `smax(i32 %0, i32 3)` is `SNode.minmax`, as before.
* `extText 1`: `llvm.vector.extract.v2i32.v4i32` at index 1, not a multiple of the result's
  length 2: an import refusal (`Module.check`'s static check, `extractBad`, with the function,
  block and statement), so there is no summary and no launch; the semantics' own check refuses
  the kernel with the same reason; `extText 2` is a launch: every obligation holds and the
  registers agree (MojoProofTest/SymStatic.lean has the other indices).
* `stepText "i1"`: `llvm.stepvector.v4i1` is refused by the importer (`Intrinsic.sig` needs
  elements of at least 8 bits); `stepText "i8"` is accepted, `<0, 1, 2, 3>`.
* `lifeText "i32"`: `call void @llvm.lifetime.start.p0(i32 %1)` after `%1 = alloca i8`: an
  import refusal (the operand typing: `%1` is a `ptr` written at type `i32`), so there is no
  summary and no launch; the semantics' own check refuses the kernel (`Func.lifetimeOk`);
  `lifeText "ptr"` passes the importer, `Func.check` and the block checker with the `alloca`
  flag (a summary), and runs (a launch).
-/

namespace MojoProofTest.SymTyped

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (prog kern faultStr)
open MojoProofTest.SymGriddep (entryLabel summ launch entryV oblMsgs run)
open MojoProofTest.SymPure (stepsN)

/-- The kernel `@k(i32 %0)` with globals `globs`, body `body`, then `ret void`, and the
declarations `decls`, all of attribute group `#1`. -/
def kText (globs body decls : String) : String :=
  globs ++ "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++ decls ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- `select` of floats: `%3` is `%0` as a float (5.0), `%4` is `%3 + 1.0`, `%5` picks `%4`. -/
def selFloat : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = sitofp i32 %0 to float\n" ++
  "  %4 = fadd float %3, 1.000000e+00\n" ++
  "  %5 = select i1 %2, float %4, float %3\n") ""

/-- `select` of pointers: `%5` and `%6` are the generic pointers to elements 1 and 2 of the shared
global `@sh`, `%7` picks `%5`. -/
def selPtr : String := kText "@sh = internal addrspace(3) global [8 x i32] undef, align 4\n" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = getelementptr inbounds i32, ptr addrspace(3) @sh, i64 1\n" ++
  "  %4 = getelementptr inbounds i32, ptr addrspace(3) @sh, i64 2\n" ++
  "  %5 = addrspacecast ptr addrspace(3) %3 to ptr\n" ++
  "  %6 = addrspacecast ptr addrspace(3) %4 to ptr\n" ++
  "  %7 = select i1 %2, ptr %5, ptr %6\n") ""

/-- `select` on a vector condition: `%7` is `<true, false, true, false>` (`%2` is true, `%3`
false), `%8` is `<0, 1, 2, 3>` (`stepvector`), `%9` is `%8 + %8`, `%10` picks lane by lane. -/
def selVec : String := kText "" (
  "  %2 = icmp eq i32 %0, 5\n" ++
  "  %3 = icmp ne i32 %0, 5\n" ++
  "  %4 = insertelement <4 x i1> poison, i1 %2, i64 0\n" ++
  "  %5 = insertelement <4 x i1> %4, i1 %3, i64 1\n" ++
  "  %6 = insertelement <4 x i1> %5, i1 %2, i64 2\n" ++
  "  %7 = insertelement <4 x i1> %6, i1 false, i64 3\n" ++
  "  %8 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  "  %9 = add <4 x i32> %8, %8\n" ++
  "  %10 = select <4 x i1> %7, <4 x i32> %8, <4 x i32> %9\n")
  "declare <4 x i32> @llvm.stepvector.v4i32() #1\n"

/-- Maxima and minima: `%3` is `smax` of the vector `%2` (`stepvector`) with itself, `%4` is
`smin` of `%3` and `zeroinitializer`, `%5` is `smax(i32 %0, i32 3)`. -/
def mmText : String := kText "" (
  "  %2 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  "  %3 = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %2, <4 x i32> %2)\n" ++
  "  %4 = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %3, <4 x i32> zeroinitializer)\n" ++
  "  %5 = call i32 @llvm.smax.i32(i32 %0, i32 3)\n")
  ("declare <4 x i32> @llvm.stepvector.v4i32() #1\n" ++
   "declare <4 x i32> @llvm.smax.v4i32(<4 x i32>, <4 x i32>) #1\n" ++
   "declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>) #1\n" ++
   "declare i32 @llvm.smax.i32(i32, i32) #1\n")

/-- `extract` of `<2 x i32>` from the vector `%2` (`stepvector`) at index `i`. -/
def extText (i : Nat) : String := kText "" (
  "  %2 = call <4 x i32> @llvm.stepvector.v4i32()\n" ++
  s!"  %3 = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %2, i64 {i})\n")
  ("declare <4 x i32> @llvm.stepvector.v4i32() #1\n" ++
   "declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg) #1\n")

/-- `stepvector` of `<4 x e>`. -/
def stepText (e : String) : String :=
  kText "" (s!"  %2 = call <4 x {e}> @llvm.stepvector.v4{e}()\n")
    (s!"declare <4 x {e}> @llvm.stepvector.v4{e}() #1\n")

/-- The kernel `@k()` whose one block is `%1 = alloca i8`, then `lifetime.start` on `%1` written
at type `t`, then `ret void`, with the markers' declarations. -/
def lifeText (t : String) : String :=
  "define ptx_kernel void @k() {\n  %1 = alloca i8, align 1\n" ++
  s!"  call void @llvm.lifetime.start.p0({t} %1)\n  ret void\n}\n" ++ SymLifetime.decls

/-- The semantics' own check: `Func.check` of the first function `@k` of the module text `s`
parses to, without the importer's `Module.check`: `ok`, or the fault; the parse's refusal, or
`no kernel`. -/
def parsedCheckMsg (s : String) : String :=
  match parse s.toUTF8 with
  | .ok m => match m.funcs.toList.find? (·.name == "k") with
    | some K => match K.check m with
      | .ok () => "ok"
      | .error e => faultStr e
    | none => "no kernel"
  | .error e => e

/-- A scalar value: a word as `i<w> <n>`, a pointer by its block and offset. -/
def scalarStr : Val → String
  | .bits w b => s!"i{w} {b.toNat}"
  | .ptr p => s!"ptr {p.block}+{p.off}"
  | .poison => "poison"
  | .undef => "undef"
  | .vec _ | .agg _ => "aggregate"

/-- A value: a vector by lane (`scalarStr`), else `scalarStr`. -/
def valStr : Val → String
  | .vec xs => "<" ++ ", ".intercalate (xs.map scalarStr) ++ ">"
  | v => scalarStr v

/-- A node's constructor, for the nodes of these kernels. -/
def nodeKind : SNode → String
  | .icmp .. => "icmp"
  | .cast .. => "cast"
  | .fbin .. => "fbin"
  | .flit .. => "flit"
  | .select .. => "select"
  | .minmax .. => "minmax"
  | .globalAt .. => "globalAt"
  | .gep .. => "gep"
  | .callAt .. => "callAt"
  | _ => "other"

/-- **The cross-check**: each register the summary of text `s` sets, in the order of the block,
with its value under the summary and its value in the interpreter's frame after the summary's
`len` steps from the launch, each by `valStr` (a fault by `faultStr`). -/
def regsCheck (s : String) : Except String (List (Nat × String × String)) := do
  let some S := summ s | throw "no summary"
  let V ← entryV s
  let (c, t, m) ← launch s
  let some t' := stepsN c S.len t m | throw "the run stops"
  let f :: _ := t'.frames | throw "no frame"
  pure (S.regs.reverse.map fun (r, x) =>
    (r, (match x.eval V (vals V S.nodes) with | .ok v => valStr v | .error e => faultStr e),
      (f.regs r).elim "none" valStr))

/-- The summary's nodes by kind. -/
def kinds (s : String) : Option (List String) := (summ s).map (·.nodes.map nodeKind)

-- The importer accepts every text but `stepvector` of `<4 x i1>`, `extText 1` and
-- `lifeText "i32"`.
#guard [selFloat, selPtr, selVec, mmText, extText 2, stepText "i8", lifeText "ptr"].all fun s =>
  (prog s) matches .ok _

/-! ### `select` of floats and of pointers -/

-- one `select` node, the block's last
#guard (kinds selFloat).map (fun l => (l.count "select", l.getLast?)) == some (1, some "select")

-- every obligation holds at the launch
#guard match oblMsgs selFloat with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "i1 1", "i1 1"), (3, "i32 1084227584", "i32 1084227584"),
  (4, "i32 1086324736", "i32 1086324736"), (5, "i32 1086324736", "i32 1086324736")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck selFloat

-- one `select` node, the block's last
#guard (kinds selPtr).map (fun l => (l.count "select", l.getLast?)) == some (1, some "select")

-- every obligation holds at the launch
#guard match oblMsgs selPtr with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

-- the summary's value of each register is the interpreter's, `%7` the pointer of `%5`
#guard match regsCheck selPtr with
  | .ok l => l.all (fun (_, a, b) => a == b) &&
    (l.lookup 7).map (·.1) == (l.lookup 5).map (·.1) &&
    (l.lookup 7).map (·.1) != (l.lookup 6).map (·.1)
  | .error _ => false

/-! ### `select` on a vector condition -/

-- one `select` node, the block's last
#guard (kinds selVec).map (fun l => (l.count "select", l.getLast?)) == some (1, some "select")

-- every obligation holds at the launch
#guard match oblMsgs selVec with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

-- the summary's value of each register is the interpreter's; the condition is false at lanes 1
-- and 3, where `%10` takes `%9`'s lane
#guard match regsCheck selVec with
  | .ok l => l.all (fun (_, a, b) => a == b) &&
    (l.lookup 7).map (·.1) == some "<i1 1, i1 0, i1 1, i1 0>" &&
    (l.lookup 10).map (·.1) == some "<i32 0, i32 2, i32 2, i32 6>"
  | .error _ => false

/-! ### Maxima and minima: vectors and a closed constant are `SNode.callAt` -/

/-- info: some ["callAt", "callAt", "callAt", "minmax"] -/
#guard_msgs in
#eval kinds mmText

-- every obligation holds at the launch
#guard match oblMsgs mmText with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "<i32 0, i32 1, i32 2, i32 3>", "<i32 0, i32 1, i32 2, i32 3>"),
  (3, "<i32 0, i32 1, i32 2, i32 3>", "<i32 0, i32 1, i32 2, i32 3>"),
  (4, "<i32 0, i32 0, i32 0, i32 0>", "<i32 0, i32 0, i32 0, i32 0>"), (5, "i32 5", "i32 5")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck mmText

/-- info: "done at step 4" -/
#guard_msgs in
#eval run mmText

/-! ### `vector.extract` at an index that is not a multiple of the result's length -/

-- an import refusal: `Module.check`'s static check (`extractBad`) names the function, the
-- block and the statement
/--
info: Except.error "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of
  the result's 2 lanes with the result inside the source's 4 lanes in '@k' (block '%1',
  statement 1)"
-/
#guard_msgs (whitespace := lax) in
#eval (prog (extText 1)).map fun _ => ()

-- so no program: no summary and no launch
#guard (summ (extText 1)).isNone && run (extText 1) == "no kernel"

-- the semantics' own check refuses the kernel with the same reason
/--
info: "unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of the result's 2
  lanes with the result inside the source's 4 lanes in @k"
-/
#guard_msgs (whitespace := lax) in
#eval parsedCheckMsg (extText 1)

-- every obligation holds at the launch
#guard match oblMsgs (extText 2) with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

/--
info: Except.ok [(2, "<i32 0, i32 1, i32 2, i32 3>", "<i32 0, i32 1, i32 2, i32 3>"),
  (3, "<i32 2, i32 3>", "<i32 2, i32 3>")]
-/
#guard_msgs (whitespace := lax) in
#eval regsCheck (extText 2)

/-! ### `stepvector` of elements narrower than 8 bits -/

/-- info: Except.error "unsupported intrinsic '@llvm.stepvector.v4i1' (declared, not defined)" -/
#guard_msgs in
#eval (prog (stepText "i1")).map fun _ => ()

/-- info: Except.ok [(2, "<i8 0, i8 1, i8 2, i8 3>", "<i8 0, i8 1, i8 2, i8 3>")] -/
#guard_msgs in
#eval regsCheck (stepText "i8")

/-! ### A lifetime marker's operand written at a type other than `ptr` -/

-- an import refusal: the operand typing (`%1` is the `alloca`'s `ptr`)
/--
info: Except.error "type mismatch in '@k' (block '%0', statement 1, operand 0): %1 of type ptr
  written at type i32"
-/
#guard_msgs (whitespace := lax) in
#eval (prog (lifeText "i32")).map fun _ => ()

-- so no program: no summary (with the `alloca` flag) and no launch
#guard (SymLifetime.summ true (lifeText "i32")).isNone &&
  SymLifetime.run (lifeText "i32") == "no kernel"

-- the semantics' own check refuses the kernel (`Func.lifetimeOk`)
/-- info: "unsupported: lifetime marker in @k not on a ptr that an alloca defines or poison" -/
#guard_msgs in
#eval parsedCheckMsg (lifeText "i32")

-- at type `ptr` both pass
#guard match kern (lifeText "ptr") with
  | some (P, K) => (K.check P.module matches .ok ())
  | none => false
#guard (SymLifetime.summ true (lifeText "ptr")).isSome

/-- info: "done at step 2" -/
#guard_msgs in
#eval SymLifetime.run (lifeText "ptr")

end MojoProofTest.SymTyped
