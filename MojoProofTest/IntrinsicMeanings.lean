import MojoProofTest.Eval
import MojoProof.LLVM.Mutate

/-!
# The meanings of `ctlz`, `cttz`, `prefetch.tensormap` and `trap`, by evaluation

Every test runs a kernel through the grid evaluator (`runText`: `Grid.start`, then `Grid.run`, on
one block, with a buffer of 64 bytes as `%0`) and checks the words it stores or its fault; the
replay of the trap kernel runs it through `Kernel.replay`.

* `ctlz` and `cttz` (`countZeros`; LangRef, "'llvm.ctlz.*' Intrinsic" and "'llvm.cttz.*'
  Intrinsic") at `i32` and `i64` (`czRows`, one kernel storing the 16 results, those at `i64`
  truncated to `i32`): of 2 (30 and 1 at `i32`, LangRef's examples; 62 and 1 at `i64`); of
  `0x00f00000` at `i32` (8 and 20) and of `2 ^ 40` at `i64` (23 and 40), both with
  LangRef's flag is_zero_poison true, which changes no count of a nonzero value; of 0 with the
  flag false (the width, 32 or 64) and true (poison). A second kernel calls `llvm.ctlz.v2i16` and
  `llvm.cttz.v2i16` on `<i16 1, i16 0>`: lane by lane `15, 16` and `0, 16` with the flag false,
  `15, poison` and `0, poison` with it true. `czFailures` checks the rows of `czRows` on
  `countZeros` itself too (no grid), so another meaning can be checked against them.
* `prefetch.tensormap` (PTX ISA 9.5, section 9.7.10.16) does nothing, and the kernel goes on and
  stores 7, on a generic pointer into a live block of the constant space that every thread may
  access (`%1`, a block of address space 4 cast to the generic space) in a module whose
  `"target-cpu"` is "sm_90" with the `"target-features"` "+ptx80", "sm_90a", "sm_100a" (the
  corpus files' target) or "sm_100f"; at "sm_80" and with no `"target-cpu"` it is unsupported
  (`Func.check`, `Func.targetBad`: the instruction requires sm_90, PTX ISA 9.5 section
  9.7.10.16), and so it is at "sm_90" alone and with "+ptx78" (it requires PTX ISA version 8.0,
  and sm_90 was introduced in 7.8); at "sm_90" with "+ptx80" it is unsupported on
  null, on poison, on the buffer's generic address (a block of the global space), at the constant
  block's end (offset 64 of 64 bytes), and into the constant block when it is dead or owned by
  another thread ("this library gives prefetch.tensormap no meaning ...").
* `trap` (LangRef, "'llvm.trap' Intrinsic"; PTX ISA 9.5, section 9.7.21.4) aborts where a thread
  reaches it (`Fault.abort`): a kernel whose thread 1 traps aborts with 2 threads, and with 1
  thread it stores 5; its replay reports that thread 1 aborts (`Replay.Found.abort`, as
  `Mutate.found` writes it).
* The table of minimum targets (`Intrinsic.minTarget`, `Func.targetBad`): a kernel that commits a
  `cp.async` group and waits for none (sections 9.7.10.28.3.2 and 9.7.10.28.3.3, "Requires sm_80
  or higher") is unsupported at "sm_70" and with no `"target-cpu"`, and stores 7 at "sm_80",
  "sm_90a", "sm_100a" and "sm_100f"; a `"target-cpu"` that names no target of section 11.1.2's
  list ("sm_999", "sm_80x", "sm_90f", "compute_80", the empty string, and "sm_21", a processor of
  the backend), no processor of the pinned NVPTX backend ("sm_10", "sm_13": `nvptxCpus`) or a
  target below sm_30 ("sm_20", in a kernel that stores `%nctaid.x`, at a grid of 65536 blocks,
  which PTX ISA 9.5 section 10.7 bounds by 65535 at sm_20) is unsupported with the value and the
  rule named, in a kernel with no such call too; at "sm_30" that kernel on 3 blocks stores 3.
  Every member of `Intrinsic.gated` has a name and a minimum; `smVersion` reads the corpus files'
  targets "sm_80", "sm_90a" and "sm_100a", and gives an `a` or `f` target its number; the check
  accepts 41 of the backend's 43 processors, all but sm_20 and sm_21.
* The library's sm_70 for the barrier and the shuffles (`Req.lib`, the convergence Notes of
  sections 9.7.15.1 and 9.7.10.6 at sm_6x): a loop of 32 threads whose even lanes reach a
  `shfl.sync.bfly` at iteration 0 and whose odd lanes reach the same call at iteration 1
  (`shflLoop`) is unsupported at "sm_60"; at "sm_70" `Grid.run` releases the 32 lanes together
  once each waits at the call, each lane `i` reading lane `i xor 1`'s `%tid.x`, and lanes 0 to 15
  store `1, 0, 3, 2, ..., 15, 14`. That release is one PTX allows at sm_70: section 9.7.10.6 has
  `shfl.sync` make each thread "wait until all non-exited threads corresponding to membermask have
  executed shfl.sync with the same qualifiers and same membermask value before resuming
  execution", which the 32 lanes do, at different iterations. A barrier at "sm_60" is unsupported
  the same way, and at "sm_70" unsupported for its version (this library admits it at PTX ISA
  version 7.8 or higher only, the highest of the versions of the spellings section 9.7.15.1 lists,
  and sm_70 was introduced in 6.0); with "+ptx78" it stores 7.
* The inline-assembly rows (`AsmCall.minTarget`) and the target features: a module of two entries
  whose second holds `cp.async` inline assembly (section 9.7.10.28.3.1, "Requires sm_80 or
  higher") is unsupported at "sm_70" at the launch of the first, and stores 7 at "sm_80"; a
  `"target-features"` item `+sm_90` at "sm_80" is unsupported, and `+sm_80` there runs; two
  functions with the `+ptxNN` items 81 and 80 are unsupported, and with 81 and 81 they run.
* The PTX ISA version features, the version-only rows and the repeated target keys (`nvptxPtx`,
  `Intrinsic.minTarget`'s `%laneid` and `rsqrt.approx.ftz.f32`, `Func.dupKey`; `versionTests`): a
  `+ptx` item that names no feature of the pinned NVPTX backend (`+ptx999`, and `+ptx13`, `+ptx30`
  and `+ptx31`, versions of PTX ISA 9.5's release history the backend has no feature for), a
  negative item (`-ptx80`, `-sm_90`) and two values in one function are unsupported; `%laneid`
  (1.3) is unsupported with no target and no feature, and runs at "sm_30", at "sm_30" with
  `+ptx32`, and with no target and `+ptx32` or `+ptx62`; `rsqrt.approx.ftz.f32` (this library's
  1.4) is unsupported with no target and runs at "sm_30"; two `"target-features"` or two
  `"target-cpu"` attributes are unsupported, and one of each runs. The table has the backend's 36
  features, 3.2 to 9.5, and its reader refuses `999`, `08`, `13`, `30`, `96` and others.
* `Func.check`'s rows: the declarations above carry the attribute groups of the corpus files
  (`speculatable willreturn memory(none)` on `ctlz`, `memory(argmem: readwrite)` and a
  `readonly captures(none)` parameter on the prefetch, `cold noreturn` on `trap`), and run;
  `noreturn` on `ctlz` and `willreturn` on `trap` are unsupported, and a `ctlz` at `float`, of no
  member's signature, is refused at import.
* `nocreateundeforpoison` on `ctlz` (LangRef, "Function Attributes": a result that is undef or
  poison on arguments that are neither is undefined behavior): `ctlz` of 0 with the flag true,
  whose result is poison, faults, and of 2 with the flag true it stores 30.
-/

namespace MojoProofTest.IntrinsicMeanings

open MojoProof MojoProof.LLVM MojoProof.Sem

/-- The rows of the scalar test: `ctlz` (`true`) or `cttz` at width `w`, of `x`, with the flag
is_zero_poison (LangRef's second argument), and the result (`none`: poison). -/
def czRows : List (Bool × Nat × Nat × Bool × Option Nat) :=
  [(true, 32, 2, false, some 30), (true, 32, 0x00f00000, true, some 8),
    (true, 32, 0, false, some 32), (true, 32, 0, true, none),
    (false, 32, 2, false, some 1), (false, 32, 0x00f00000, true, some 20),
    (false, 32, 0, false, some 32), (false, 32, 0, true, none),
    (true, 64, 2, false, some 62), (true, 64, 2 ^ 40, true, some 23),
    (true, 64, 0, false, some 64), (true, 64, 0, true, none),
    (false, 64, 2, false, some 1), (false, 64, 2 ^ 40, true, some 40),
    (false, 64, 0, false, some 64), (false, 64, 0, true, none)]

/-- The name of a row of `czRows`. -/
def czName : Bool × Nat × Nat × Bool × Option Nat → String
  | (lead, w, x, z, _) => s!"{if lead then "ctlz" else "cttz"}.i{w}({x}, {z})"

/-- The text a row of `czRows` expects: its count, or `poison`. -/
def czWant : Bool × Nat × Nat × Bool × Option Nat → String
  | (_, _, _, _, some n) => toString n
  | (_, _, _, _, none) => "poison"

/-- The text of a stored result: its number, or `poison`. -/
def shown : Val → String
  | .bits _ b => toString b.toNat
  | .poison => "poison"
  | _ => "another value"

/-- The rows of `czRows` that `f`, a meaning of `ctlz` (`true`) and `cttz` on the flag and the
value, fails. -/
def czFailures (f : Bool → Val → Val → Except Fault Val) : List String :=
  czRows.filterMap fun r =>
    let (lead, w, x, z, out) := r
    match f lead (.bits 1 (BitVec.ofBool z)) (.bits w (BitVec.ofNat w x)), out with
    | .ok (.bits w' b), some n => if w' == w && b.toNat == n then none else some (czName r)
    | .ok .poison, none => none
    | _, _ => some (czName r)

/-- The corpus files' declarations of `ctlz` and `cttz`, with their attribute group `#0`, at
`i32` and `i64`, and `v2i16`. -/
def czDecls : String :=
  "declare i32 @llvm.ctlz.i32(i32, i1 immarg) #0\n\
  declare i32 @llvm.cttz.i32(i32, i1 immarg) #0\n\
  declare i64 @llvm.ctlz.i64(i64, i1 immarg) #0\n\
  declare i64 @llvm.cttz.i64(i64, i1 immarg) #0\n\
  declare <2 x i16> @llvm.ctlz.v2i16(<2 x i16>, i1 immarg) #0\n\
  declare <2 x i16> @llvm.cttz.v2i16(<2 x i16>, i1 immarg) #0\n\
  attributes #0 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- The store of the `i32` register `r` to word `j` of the buffer. -/
def storeAt (j : Nat) (r : String) : String :=
  s!"  %p{j} = getelementptr inbounds i32, ptr addrspace(1) %0, i64 {j}\n\
  store i32 {r}, ptr addrspace(1) %p{j}, align 4\n"

/-- The kernel that stores row `j` of `czRows` at word `j` of the buffer. -/
def czKernel : String :=
  let body := czRows.zipIdx.foldl (init := "") fun acc ((lead, w, x, z, _), j) =>
    let call := s!"  %v{j} = call i{w} @llvm.{if lead then "ctlz" else "cttz"}.i{w}(i{w} {x}, \
      i1 {z})\n"
    if w == 32 then acc ++ call ++ storeAt j s!"%v{j}"
    else acc ++ call ++ s!"  %t{j} = trunc i{w} %v{j} to i32\n" ++ storeAt j s!"%t{j}"
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ body ++ "  ret void\n}\n" ++ czDecls

/-- The kernel that stores the lanes of `ctlz` and `cttz` of `<i16 1, i16 0>`, flag false, then
true, zero-extended, at words 0 to 7. -/
def czVecKernel : String :=
  let body := [("ctlz", false), ("cttz", false), ("ctlz", true), ("cttz", true)].zipIdx.foldl
    (init := "") fun acc ((op, z), j) =>
      acc ++ s!"  %v{j} = call <2 x i16> @llvm.{op}.v2i16(<2 x i16> <i16 1, i16 0>, i1 {z})\n" ++
      ([0, 1].foldl (init := "") fun a l =>
        let k := 2 * j + l
        a ++ s!"  %e{k} = extractelement <2 x i16> %v{j}, i64 {l}\n\
          %w{k} = zext i16 %e{k} to i32\n" ++ storeAt k s!"%w{k}")
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ body ++ "  ret void\n}\n" ++ czDecls

/--
info: ctlz.i32(2, false) = 30
ctlz.i32(15728640, true) = 8
ctlz.i32(0, false) = 32
ctlz.i32(0, true) = poison
cttz.i32(2, false) = 1
cttz.i32(15728640, true) = 20
cttz.i32(0, false) = 32
cttz.i32(0, true) = poison
ctlz.i64(2, false) = 62
ctlz.i64(1099511627776, true) = 23
ctlz.i64(0, false) = 64
ctlz.i64(0, true) = poison
cttz.i64(2, false) = 1
cttz.i64(1099511627776, true) = 40
cttz.i64(0, false) = 64
cttz.i64(0, true) = poison
failures of the grid: []
failures of countZeros: []
vector lanes: [15, 16, 0, 16, 15, poison, 0, poison]
-/
#guard_msgs in
#eval do
  match runText czKernel 1 (fun p => [p]) 16 with
  | .error e => IO.println s!"no run: {e}"
  | .ok vs =>
    for (r, v) in czRows.zip vs do IO.println s!"{czName r} = {shown v}"
    let bad := (czRows.zip vs).filterMap fun (r, v) =>
      if shown v == czWant r then none else some (czName r)
    IO.println s!"failures of the grid: {bad}"
  IO.println s!"failures of countZeros: {czFailures countZeros}"
  match runText czVecKernel 1 (fun p => [p]) 8 with
  | .error e => IO.println s!"no vector run: {e}"
  | .ok vs => IO.println s!"vector lanes: {vs.map shown}"

/-- The `"target-cpu"` value `cpu` followed by the `"target-features"` value `feat`, for the
kernels here, which write their `cpu` argument between the quotes of `"target-cpu"="..."`. -/
def withFeat (cpu feat : String) : String := cpu ++ "\" \"target-features\"=\"" ++ feat

/-- The kernel that casts the pointer `%1` into address space 4 to the generic `%g`, sets `%q` by
the instruction `operand` (from `%g` and the buffer `%0`), calls
`llvm.nvvm.prefetch.tensormap.p0` on `%q`, then stores 7, with the corpus files' declaration, in a
module whose `"target-cpu"` is `cpu` (none: no attribute). -/
def prefetchKernel (cpu : Option String) (operand : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0, ptr addrspace(4) %1)" ++
    (if cpu.isSome then " #1" else "") ++ " {\n\
    %g = addrspacecast ptr addrspace(4) %1 to ptr\n" ++ s!"  %q = {operand}\n" ++
    "  call void @llvm.nvvm.prefetch.tensormap.p0(ptr %q)\n\
    store i32 7, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  declare void @llvm.nvvm.prefetch.tensormap.p0(ptr readonly captures(none)) #0\n\
  attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n" ++
    match cpu with
    | some c => "attributes #1 = { \"target-cpu\"=\"" ++ c ++ "\" }\n"
    | none => ""

/-- The memory before the start of `prefetchKernel`'s launch: a read-only block of 64 bytes in
address space 4 (the constant space), at address `0x400`, the block `%1` points to, live if `live`
and owned by `owner` (every thread by default). -/
def constMem (src : String) (live : Bool := true) (owner : Owner := .all) : Mem :=
  match importBytes (Target.nvptx.layoutLine ++ src).toUTF8 with
  | .ok prog => (({} : Mem).alloc prog.layout 4 64 16 live true owner 0x40 0x40).1
  | .error _ => {}

/-- Run `prefetchKernel cpu operand` on one thread (thread 0), `%1` pointing to `constMem`'s block
(block 1, live if `live`, owned by `owner`), giving the buffer's first word. -/
def prefetchRun (cpu : Option String) (operand : String) (live : Bool := true)
    (owner : Owner := .all) : Except String (List Val) :=
  let src := prefetchKernel cpu operand
  runText src 1 (fun p => [p, .ptr ⟨1, 0⟩]) 1 (m0 := constMem src live owner)

/-- The kernel whose thread 1 calls `llvm.trap` and whose other threads store 5, with the
declaration's attribute group `attrs`. -/
def trapKernel (attrs : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %c = icmp eq i32 %t, 1\n\
    br i1 %c, label %bad, label %good\n\
  bad:\n\
    call void @llvm.trap()\n\
    unreachable\n\
  good:\n\
    store i32 5, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  declare void @llvm.trap() #0\n" ++ s!"attributes #0 = \{ {attrs} }\n"

/-- The attribute group of `llvm.trap` in the corpus files. -/
def trapAttrs : String := "cold noreturn nounwind memory(inaccessiblemem: write)"

/-- The kernel that stores `ctlz.i32` of the arguments `args` (2 and the flag false unless
given) with the declaration's attribute group `attrs`. -/
def ctlzWith (attrs : String) (args : String := "i32 2, i1 false") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++
  s!"  %a = call i32 @llvm.ctlz.i32({args})\n" ++
  "  store i32 %a, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  declare i32 @llvm.ctlz.i32(i32, i1 immarg) #0\n" ++ s!"attributes #0 = \{ {attrs} }\n"

/-- The kernel tests of `prefetch.tensormap`, `trap` and the declarations' attributes, each with
the words or the fault it must give; returns the failures. -/
def kernelTests : Array String :=
  let one (p : Val) : List Val := [p]
  let zp := "nounwind nocreateundeforpoison memory(none)"
  let toGen := "getelementptr i8, ptr %g, i64 0"
  let noMeaning := "this library gives prefetch.tensormap no meaning"
  let prefetchNeeds := "@llvm.nvvm.prefetch.tensormap.p0 in @k, whose PTX instruction requires \
    sm_90 or higher (PTX ISA 9.5 section 9.7.10.16, Target ISA Notes), where "
  let prefetchVersion := "@llvm.nvvm.prefetch.tensormap.p0 in @k, whose PTX instruction requires \
    PTX ISA version 8.0 or higher (PTX ISA 9.5 section 9.7.10.16, PTX ISA Notes), where the \
    module's PTX ISA version is known to be at least 7.8 (the larger of its +ptxNN feature"
  let sm90 := some (withFeat "sm_90" "+ptx80")
  checkWords "prefetch sm_90 +ptx80 constant" [7] (prefetchRun sm90 toGen) ++
  checkFault "prefetch sm_90" prefetchVersion (prefetchRun (some "sm_90") toGen) ++
  checkFault "prefetch sm_90 +ptx78" prefetchVersion
    (prefetchRun (some (withFeat "sm_90" "+ptx78")) toGen) ++
  checkWords "prefetch sm_100a constant" [7] (prefetchRun (some "sm_100a") toGen) ++
  checkWords "prefetch sm_90a constant" [7] (prefetchRun (some "sm_90a") toGen) ++
  checkWords "prefetch sm_100f constant" [7] (prefetchRun (some "sm_100f") toGen) ++
  checkFault "prefetch sm_80" s!"{prefetchNeeds}the module's target-cpu is sm_80"
    (prefetchRun (some "sm_80") toGen) ++
  checkFault "prefetch no target" s!"{prefetchNeeds}the module has no one target-cpu"
    (prefetchRun none toGen) ++
  checkFault "prefetch null" s!"{noMeaning} on a null pointer"
    (prefetchRun sm90 "getelementptr i8, ptr null, i64 0") ++
  checkFault "prefetch poison" s!"{noMeaning} on poison"
    (prefetchRun sm90 "getelementptr i8, ptr poison, i64 0") ++
  checkFault "prefetch global buffer" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun sm90 "addrspacecast ptr addrspace(1) %0 to ptr") ++
  checkFault "prefetch past the end" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun sm90 "getelementptr i8, ptr %g, i64 64") ++
  checkFault "prefetch dead constant" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun sm90 toGen (live := false)) ++
  checkFault "prefetch thread 1's constant" s!"{noMeaning} outside a live block of the constant \
    space" (prefetchRun sm90 toGen (owner := .thread 1)) ++
  checkWords "prefetch thread 0's constant" [7]
    (prefetchRun sm90 toGen (owner := .thread 0)) ++
  checkFault "trap on thread 1 of 2" "Fault.abort \"llvm.trap: the program aborts\""
    (runText (trapKernel trapAttrs) 2 one 1) ++
  checkWords "trap on no thread of 1" [5] (runText (trapKernel trapAttrs) 1 one 1) ++
  checkFault "trap willreturn" "function attribute willreturn on @llvm.trap, a promise"
    (runText (trapKernel "cold noreturn nounwind willreturn") 2 one 1) ++
  checkFault "ctlz noreturn" "function attribute noreturn on @llvm.ctlz.i32, a promise"
    (runText (ctlzWith "nounwind noreturn") 1 one 1) ++
  checkWords "ctlz cold (control)" [30] (runText (ctlzWith "cold nounwind memory(none)") 1 one 1) ++
  checkFault "ctlz(0, true) nocreateundeforpoison" "nocreateundeforpoison result not defined"
    (runText (ctlzWith zp "i32 0, i1 true") 1 one 1) ++
  checkWords "ctlz(2, true) nocreateundeforpoison" [30]
    (runText (ctlzWith zp "i32 2, i1 true") 1 one 1) ++
  checkFault "ctlz at float" "unsupported intrinsic '@llvm.ctlz.f32'"
    (runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
        %a = call float @llvm.ctlz.f32(float 2.000000e+00, i1 false)\n\
        ret void\n\
      }\n\
      declare float @llvm.ctlz.f32(float, i1 immarg)\n" 1 one 1)

/-- The kernel at the `"target-cpu"` `cpu` (none: no attribute) that, if `async`, commits a
`cp.async` group and waits for none to be pending (`llvm.nvvm.cp.async.commit.group`, then
`llvm.nvvm.cp.async.wait.group` of 0), and then stores 7. -/
def cpAsyncKernel (cpu : Option String) (async : Bool := true) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0)" ++ (if cpu.isSome then " #1" else "") ++
    " {\n" ++ (if async then "  call void @llvm.nvvm.cp.async.commit.group()\n\
      call void @llvm.nvvm.cp.async.wait.group(i32 0)\n" else "") ++
    "  store i32 7, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  declare void @llvm.nvvm.cp.async.commit.group()\n\
  declare void @llvm.nvvm.cp.async.wait.group(i32 immarg)\n" ++
    match cpu with
    | some c => "attributes #1 = { \"target-cpu\"=\"" ++ c ++ "\" }\n"
    | none => ""

/-- The kernel at the `"target-cpu"` `cpu` whose even lanes reach a `shfl.sync.bfly` (full mask,
lane offset 1) at iteration 0 of a loop of two iterations and whose odd lanes reach the same call
at iteration 1, each lane below 16 then storing the word it reads to word `%tid.x` of the buffer.
-/
def shflLoop (cpu : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %par = and i32 %t, 1\n\
    br label %loop\n\
  loop:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %latch ]\n\
    %c = icmp eq i32 %i, %par\n\
    br i1 %c, label %sh, label %latch\n\
  sh:\n\
    %v = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %t, i32 1, i32 31)\n\
    %lo = icmp ult i32 %t, 16\n\
    br i1 %lo, label %st, label %latch\n\
  st:\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 %v, ptr addrspace(1) %p, align 4\n\
    br label %latch\n\
  latch:\n\
    %i1 = add i32 %i, 1\n\
    %d = icmp eq i32 %i1, 2\n\
    br i1 %d, label %exit, label %loop\n\
  exit:\n\
    ret void\n\
  }\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #1\n\
  attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n\
  attributes #1 = { convergent nounwind }\n"

/-- The kernel at the `"target-cpu"` `cpu` that calls the barrier, then stores 7. -/
def barKernel (cpu : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
    call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
    store i32 7, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #1\n\
  attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n\
  attributes #1 = { convergent nounwind }\n"

/-- The kernel at the `"target-cpu"` `cpu` whose thread in block 0 stores `%nctaid.x`, the number
of blocks of the grid's x dimension. -/
def nctaKernel (cpu : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %b = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n\
    %n = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()\n\
    %z = icmp eq i32 %b, 0\n\
    br i1 %z, label %s, label %r\n\
  s:\n\
    store i32 %n, ptr addrspace(1) %0, align 4\n\
    br label %r\n\
  r:\n\
    ret void\n\
  }\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()\n\
  attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n"

/-- The module at the `"target-cpu"` `cpu` of two entries: `@k` stores 7, and `@k2`, which no
launch here runs, issues the first `cp.async` form of inline assembly (`AsmCall.cpAsyncCg`). -/
def asmTwo (cpu : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
    store i32 7, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  define ptx_kernel void @k2(ptr addrspace(1) %0, i32 %d) #0 {\n\
    call void asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2;\", \"r,l,n\"(i32 %d, \
      ptr addrspace(1) %0, i32 16)\n\
    ret void\n\
  }\n\
  attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n"

/-- The module whose entry `@k`, at "sm_80" with the `"target-features"` "+ptx81", stores 7, beside
a helper `@h` with the `"target-features"` `feat`. -/
def ptxPair (feat : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
    store i32 7, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n\
  define void @h() #1 {\n\
    ret void\n\
  }\n\
  attributes #0 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81\" }\n\
  attributes #1 = { \"target-features\"=\"" ++ feat ++ "\" }\n"

/-- The tests of the table of minimum targets and of the target check, on `cpAsyncKernel`,
`nctaKernel`, `shflLoop`, `barKernel`, `asmTwo` and `ptxPair`, each with the words or the fault it
must give, all at the launch's check but the runs; returns the failures. -/
def targetTests : Array String :=
  let one (p : Val) : List Val := [p]
  let run (cpu : Option String) (async : Bool := true) := runText (cpAsyncKernel cpu async) 1 one 1
  let lib (i sec : String) := s!"{i} in @k, which this library admits at sm_70 or higher only, \
    its restriction beyond PTX's sm_30 (PTX ISA 9.5 section {sec})"
  let needs := "@llvm.nvvm.cp.async.commit.group in @k, whose PTX instruction requires sm_80 or \
    higher (PTX ISA 9.5 section 9.7.10.28.3.2, Target ISA Notes), where "
  -- the fault as `checkFault` reads it, its `repr`, which writes each quote of the message as `\"`
  let named (v : String) := s!"target-cpu \\\"{v}\\\" of @k, which names no target of the \
    .target list of PTX ISA 9.5 section 11.1.2 (this library reads the sm_ names only, not their \
    compute_ synonyms)"
  let noCpu (v : String) := s!"target-cpu \\\"{v}\\\" of @k, which names no processor of the \
    pinned NVPTX backend, Mojo 1.3.0.dev2026112705's (this library's restriction to the one \
    compiler whose output it reads)"
  let floor (v : String) := s!"target-cpu \\\"{v}\\\" of @k, a target below sm_30 (this \
    library's restriction: PTX ISA 9.5 sections 10.2 and 10.7"
  checkFault "cp.async sm_70" s!"{needs}the module's target-cpu is sm_70" (run (some "sm_70")) ++
  checkFault "cp.async no target" s!"{needs}the module has no one target-cpu" (run none) ++
  checkWords "cp.async sm_80" [7] (run (some "sm_80")) ++
  checkWords "cp.async sm_90a" [7] (run (some "sm_90a")) ++
  checkWords "cp.async sm_100a" [7] (run (some "sm_100a")) ++
  checkWords "cp.async sm_100f" [7] (run (some "sm_100f")) ++
  ["sm_999", "sm_80x", "sm_90f", "compute_80", "", "sm_21"].foldl (init := #[]) (fun acc v =>
    acc ++ checkFault s!"target {v}" (named v) (run (some v))) ++
  ["sm_10", "sm_13"].foldl (init := #[]) (fun acc v =>
    acc ++ checkFault s!"target {v}" (noCpu v) (run (some v))) ++
  checkFault "target sm_20, a grid of 65536 blocks" (floor "sm_20")
    (runText (nctaKernel "sm_20") 1 one 1 (blocks := 65536)) ++
  checkWords "target sm_30, a grid of 3 blocks" [3]
    (runText (nctaKernel "sm_30") 1 one 1 (blocks := 3)) ++
  checkFault "target sm_999, no cp.async" (named "sm_999") (run (some "sm_999") false) ++
  checkWords "no target, no cp.async" [7] (run none false) ++
  checkFault "shuffle loop sm_60" (lib "@llvm.nvvm.shfl.sync.bfly.i32" "9.7.10.6")
    (runText (shflLoop "sm_60") 32 one 16) ++
  checkWords "shuffle loop sm_70" ((List.range 16).map (· ^^^ 1))
    (runText (shflLoop "sm_70") 32 one 16) ++
  checkFault "barrier sm_60" (lib "@llvm.nvvm.barrier.cta.sync.aligned.all" "9.7.15.1")
    (runText (barKernel "sm_60") 1 one 1) ++
  checkFault "barrier sm_70" "@llvm.nvvm.barrier.cta.sync.aligned.all in @k, which this library \
    admits at PTX ISA version 7.8 or higher only, its choice (PTX ISA 9.5 section 9.7.15.1, PTX \
    ISA Notes): the highest of the versions of the spellings the section lists (bar.sync 1.0, \
    barrier 6.0, its .cta qualifier 7.8), since the spelling the code generator prints for the \
    intrinsic is not checked; where the module's PTX ISA version is known to be at least 6.0"
    (runText (barKernel "sm_70") 1 one 1) ++
  checkWords "barrier sm_70 +ptx78" [7] (runText (barKernel (withFeat "sm_70" "+ptx78")) 1 one 1) ++
  checkFault "cp.async assembly sm_70" "in @k2, whose PTX instruction requires sm_80 or higher \
    (PTX ISA 9.5 section 9.7.10.28.3.1, Target ISA Notes), where the module's target-cpu is sm_70"
    (runText (asmTwo "sm_70") 1 one 1) ++
  checkWords "cp.async assembly sm_80" [7] (runText (asmTwo "sm_80") 1 one 1) ++
  checkFault "+sm_90 at sm_80" "target-features item +sm_90 of @k, where the module's target-cpu \
    is sm_80" (run (some (withFeat "sm_80" "+ptx81,+sm_90"))) ++
  checkWords "+sm_80 at sm_80" [7] (run (some (withFeat "sm_80" "+ptx81,+sm_80"))) ++
  checkFault "+ptx81 beside +ptx80" "two different +ptxNN target features, in one function or in \
    two" (runText (ptxPair "+ptx80") 1 one 1) ++
  checkWords "+ptx81 beside +ptx81" [7] (runText (ptxPair "+ptx81") 1 one 1)

/-- The kernel that stores `%laneid + 7` to word `%tid.x` of the buffer (`lane`) or, if not
`lane`, calls `llvm.nvvm.rsqrt.approx.ftz.f` on 4 and stores 7, with the function attributes
`attrs` (none: no attribute group). -/
def verKernel (attrs : Option String) (lane : Bool := true) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0)" ++ (if attrs.isSome then " #0" else "") ++
    " {\n" ++ (if lane then "  %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %l = call i32 @llvm.nvvm.read.ptx.sreg.laneid()\n\
      %v = add i32 %l, 7\n\
      %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
      store i32 %v, ptr addrspace(1) %p, align 4\n" else
      "  %r = call float @llvm.nvvm.rsqrt.approx.ftz.f(float 4.000000e+00)\n\
      store i32 7, ptr addrspace(1) %0, align 4\n") ++
    "  ret void\n\
  }\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.laneid()\n\
  declare float @llvm.nvvm.rsqrt.approx.ftz.f(float)\n" ++
    match attrs with
    | some a => "attributes #0 = { " ++ a ++ " }\n"
    | none => ""

/-- The tests of the PTX ISA version features, the version-only rows and the repeated target keys
(`Func.targetBad`, at the launch's check), each with the words or the fault it must give; returns
the failures. On `prefetchKernel` at "sm_90": a `+ptx999` item, which names no feature of the
pinned NVPTX backend (`nvptxPtx`), is refused (with `+ptx80` the kernel runs: `kernelTests`);
`+ptx80,-ptx80` is refused at the negative item, and so is `-sm_90`; `+ptx80,+ptx81` in one
function is refused as two values. On `verKernel`, `%laneid` (section 10.3, introduced in PTX ISA
version 1.3, on all targets): with no target and no feature refused (no bound); at "sm_30" (bound
3.0, from the target alone) and at "sm_30" with `+ptx32` (bound 3.2) run on 2 threads storing 7
and 8; with no target and the feature `+ptx32` or `+ptx62` run too (the feature as the only
version evidence: an unknown target meets the rows of no target minimum); with no target and
`+ptx13`, `+ptx30` or `+ptx31` (versions of PTX ISA 9.5's release history, Table 73, but no
feature of the backend) refused at the item. Every target the check accepts was introduced in
PTX ISA 3.0 or later, and every feature the backend has is 3.2 or later, so a known bound meets
both version-only rows, and they refuse only an unknown one: `rsqrt.approx.ftz.f32` with no target
is refused for this library's 1.4, and at "sm_30" it runs. Two `"target-features"` attributes
(`+ptx80` and `-ptx80`) and two `"target-cpu"` attributes (`sm_80` and `sm_90`) in one group are
refused by the parser at the key; added to the group after the parse (`edit`) they are refused at
the launch's check; one of each runs. -/
def versionTests : Array String :=
  let one (p : Val) : List Val := [p]
  let toGen := "getelementptr i8, ptr %g, i64 0"
  let at90 (feat : String) := prefetchRun (some (withFeat "sm_90" feat)) toGen
  let cpu (v : String) := s!"\"target-cpu\"=\"{v}\""
  let feat (f : String) := s!"\"target-features\"=\"{f}\""
  let lane := "@llvm.nvvm.read.ptx.sreg.laneid in @k, whose PTX instruction requires PTX ISA \
    version 1.3 or higher (PTX ISA 9.5 section 10.3, PTX ISA Notes), where the module's PTX ISA \
    version "
  let noFeat (f : String) := s!"target-features item {f} of @k, which names no feature of the \
    pinned NVPTX backend, Mojo 1.3.0.dev2026112705's"
  -- the fault as `checkFault` reads it, its `repr`, which writes each quote of the message as `\"`
  let dup (k : String) := s!"two \\\"{k}\\\" attributes of @k (this library's restriction: \
    which one LLVM reads of a repeated string attribute is not guessed)"
  let rep (k : String) := s!"unsupported repeated attribute '\"{k}\"'"
  -- the program with attribute `a` added to every attribute group after the parse
  let add (a : Attr) (P : Program) : Program :=
    { P with module := { P.module with
        attrGroups := P.module.attrGroups.map fun (k, ats) => (k, ats ++ [a]) } }
  checkFault "prefetch sm_90 +ptx999" (noFeat "+ptx999") (at90 "+ptx999") ++
  checkFault "prefetch sm_90 +ptx80,-ptx80" "target-features item -ptx80 of @k, a negative \
    feature" (at90 "+ptx80,-ptx80") ++
  checkFault "prefetch sm_90 +ptx80,-sm_90" "target-features item -sm_90 of @k, a negative \
    feature" (at90 "+ptx80,-sm_90") ++
  checkFault "prefetch sm_90 +ptx80,+ptx81" "two different +ptxNN target features"
    (at90 "+ptx80,+ptx81") ++
  checkFault "laneid no target" s!"{lane}is not known" (runText (verKernel none) 2 one 2) ++
  checkWords "laneid sm_30" [7, 8] (runText (verKernel (some (cpu "sm_30"))) 2 one 2) ++
  checkWords "laneid sm_30 +ptx32" [7, 8]
    (runText (verKernel (some s!"{cpu "sm_30"} {feat "+ptx32"}")) 2 one 2) ++
  ["+ptx32", "+ptx62"].foldl (init := #[]) (fun acc f => acc ++
    checkWords s!"laneid no target {f}" [7, 8] (runText (verKernel (some (feat f))) 2 one 2)) ++
  ["+ptx13", "+ptx30", "+ptx31"].foldl (init := #[]) (fun acc f => acc ++
    checkFault s!"laneid no target {f}" (noFeat f) (runText (verKernel (some (feat f))) 2 one 2)) ++
  checkFault "rsqrt no target" "@llvm.nvvm.rsqrt.approx.ftz.f in @k, which this library admits at \
    PTX ISA version 1.4 or higher only, its choice (PTX ISA 9.5 section 9.7.3.16, PTX ISA Notes): \
    the version of the explicit .approx.ftz spelling"
    (runText (verKernel none false) 1 one 1) ++
  checkWords "rsqrt sm_30" [7] (runText (verKernel (some (cpu "sm_30")) false) 1 one 1) ++
  checkFault "two target-features" (rep "target-features")
    (runText (verKernel (some s!"{cpu "sm_80"} {feat "+ptx80"} {feat "-ptx80"}")) 2 one 2) ++
  checkFault "two target-cpu" (rep "target-cpu")
    (runText (verKernel (some s!"{cpu "sm_80"} {cpu "sm_90"} {feat "+ptx80"}")) 2 one 2) ++
  checkFault "target-features added" (dup "target-features")
    (runText (verKernel (some s!"{cpu "sm_80"} {feat "+ptx80"}")) 2 one 2
      (edit := add (.str "target-features" "-ptx80"))) ++
  checkFault "target-cpu added" (dup "target-cpu")
    (runText (verKernel (some s!"{cpu "sm_80"} {feat "+ptx80"}")) 2 one 2
      (edit := add (.str "target-cpu" "sm_90"))) ++
  checkWords "one target-cpu, one target-features" [7, 8]
    (runText (verKernel (some s!"{cpu "sm_80"} {feat "+ptx80"}")) 2 one 2)

-- the backend's PTX ISA version features: 36, from 3.2 to 9.5; the reader refuses others,
-- Table 73's 1.0 to 3.1 among them
#guard nvptxPtx.length == 36 && nvptxPtx.head? == some 32 && nvptxPtx.getLast? == some 95
#guard ["32", "62", "81", "85", "88", "95"].map (ptxVersion? ·.toList) =
  [some 32, some 62, some 81, some 85, some 88, some 95]
#guard ["999", "08", "13", "16", "30", "31", "96", "8x", "", "33", "51", "79"].all
  (ptxVersion? ·.toList == none)
-- the backend's 43 processors; the check accepts all but sm_20 and sm_21, each at a target that
-- PTX ISA 3.0 or later introduced
#guard (nvptxCpus.flatMap fun (n, s) => n :: s.map fun _ => n).length == 43
#guard ((nvptxCpus.flatMap fun (n, s) => s!"sm_{n}" :: s.map (s!"sm_{n}{·}")).filter fun v =>
    (smTarget v).isNone) == ["sm_20", "sm_21"]
#guard (nvptxCpus.flatMap fun (n, s) => s!"sm_{n}" :: s.map (s!"sm_{n}{·}")).all fun v =>
  (smTarget v).all (30 ≤ ·.2)

-- every member of the table has an LLVM name and a minimum target
#guard Intrinsic.gated.all fun i => i.name.isSome && i.minTarget.isSome
-- and the members' names are distinct (`Func.targetBad` searches the members it keeps by name)
#guard (Intrinsic.gated.map (·.name)).eraseDups.length == Intrinsic.gated.length
-- the corpus files' targets are recognized, an `a` or `f` target at its number
#guard ["sm_80", "sm_90a", "sm_100a", "sm_100f", "sm_90", "sm_30", "sm_101", "sm_110f"].map
  smVersion = [some 80, some 90, some 100, some 100, some 90, some 30, some 101, some 110]
-- and refused: no `.target` of PTX (sm_21 the backend's only), no processor of the backend
-- (sm_10 to sm_13), below sm_30 (sm_20)
#guard ["sm_999", "sm_80x", "sm_90f", "compute_80", "", "sm_080", "sm_", "sm_21", "sm_10", "sm_13",
  "sm_20"].all (smVersion · == none)

/-- The replay (`Kernel.replay`, out of 1000 steps and 10 phases) of `trapKernel` on 2 threads of
one block, the buffer of 64 bytes as `%0`, as `Mutate.found` reports it. -/
def trapReplay : String :=
  match importBytes (Target.nvptx.layoutLine ++ trapKernel trapAttrs).toUTF8 with
  | .error e => s!"no import: {e}"
  | .ok prog =>
    match prog.module.funcs.find? (some ·.name == prog.kernels.head?) with
    | none => "no kernel"
    | some fn =>
      let (m, c) := ({} : Mem).alloc prog.layout 1 64 16 true false .all 0x100 0x100
      Mutate.found (Kernel.replay prog fn (launch2 1 1 2 1) [.ptr ⟨c, 0⟩] m (fun _ => 0)
        (fun _ _ => 0) 1000 10 (fun _ => some ()) (fun _ => True))

/--
info: kernel failures: #[]
target failures: #[]
version failures: #[]
replay: thread 1 aborts: llvm.trap: the program aborts
-/
#guard_msgs in
#eval do
  IO.println s!"kernel failures: {kernelTests}"
  IO.println s!"target failures: {targetTests}"
  IO.println s!"version failures: {versionTests}"
  IO.println s!"replay: {trapReplay}"

end MojoProofTest.IntrinsicMeanings
