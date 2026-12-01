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
  `"target-cpu"` is "sm_90" or "sm_100a" (the corpus files' target); at "sm_80" and with no
  `"target-cpu"` it is unsupported (`Func.check`, `Func.targetBad`), and at "sm_90" so it is on
  null, on poison, on the buffer's generic address (a block of the global space), at the constant
  block's end (offset 64 of 64 bytes), and into the constant block when it is dead or owned by
  another thread ("this library gives prefetch.tensormap no meaning ...").
* `trap` (LangRef, "'llvm.trap' Intrinsic"; PTX ISA 9.5, section 9.7.21.4) aborts where a thread
  reaches it (`Fault.abort`): a kernel whose thread 1 traps aborts with 2 threads, and with 1
  thread it stores 5; its replay reports that thread 1 aborts (`Replay.Found.abort`, as
  `Mutate.found` writes it).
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
  match importBytes src.toUTF8 with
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
  checkWords "prefetch sm_90 constant" [7] (prefetchRun (some "sm_90") toGen) ++
  checkWords "prefetch sm_100a constant" [7] (prefetchRun (some "sm_100a") toGen) ++
  checkFault "prefetch sm_80" "@llvm.nvvm.prefetch.tensormap.p0 in @k, whose module's target-cpu \
    is not sm_90 or higher" (prefetchRun (some "sm_80") toGen) ++
  checkFault "prefetch no target" "@llvm.nvvm.prefetch.tensormap.p0 in @k, whose module's \
    target-cpu is not sm_90 or higher" (prefetchRun none toGen) ++
  checkFault "prefetch null" s!"{noMeaning} on a null pointer"
    (prefetchRun (some "sm_90") "getelementptr i8, ptr null, i64 0") ++
  checkFault "prefetch poison" s!"{noMeaning} on poison"
    (prefetchRun (some "sm_90") "getelementptr i8, ptr poison, i64 0") ++
  checkFault "prefetch global buffer" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun (some "sm_90") "addrspacecast ptr addrspace(1) %0 to ptr") ++
  checkFault "prefetch past the end" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun (some "sm_90") "getelementptr i8, ptr %g, i64 64") ++
  checkFault "prefetch dead constant" s!"{noMeaning} outside a live block of the constant space"
    (prefetchRun (some "sm_90") toGen (live := false)) ++
  checkFault "prefetch thread 1's constant" s!"{noMeaning} outside a live block of the constant \
    space" (prefetchRun (some "sm_90") toGen (owner := .thread 1)) ++
  checkWords "prefetch thread 0's constant" [7]
    (prefetchRun (some "sm_90") toGen (owner := .thread 0)) ++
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

/-- The replay (`Kernel.replay`, out of 1000 steps and 10 phases) of `trapKernel` on 2 threads of
one block, the buffer of 64 bytes as `%0`, as `Mutate.found` reports it. -/
def trapReplay : String :=
  match importBytes (trapKernel trapAttrs).toUTF8 with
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
replay: thread 1 aborts: llvm.trap: the program aborts
-/
#guard_msgs in
#eval do
  IO.println s!"kernel failures: {kernelTests}"
  IO.println s!"replay: {trapReplay}"

end MojoProofTest.IntrinsicMeanings
