import MojoProof.Sem.ObjGrid
import MojoProofTest.Eval

/-!
# ObjGrid: grid runs through mbarrier objects, named and cluster barriers and `elect.sync`

`MojoProof.Sem.OGrid.run` (MojoProof/Sem/ObjGrid.lean) on one kernel per instruction class, each
with a faulting twin, all at the target sm_100a with `+ptx88`, the choice of the elected lane
the lowest lane of the mask (`Elect.low`) unless stated:

* mbarrier: thread 0 initializes an object of count 2, both threads arrive and wait in Mojo's
  try-wait loop, then each stores its number plus one; with count 3 the run deadlocks, with count
  0 the `mbarrier.init` is undefined behavior, with no `mbarrier.init` the arrive is refused;
* one try-wait (`mbarTryWaitTest`): False before the arrive of an object of count 1, True after;
* the named barrier: warp 0 syncs and warp 1 arrives at barrier 1 with count 64; with count 96
  the run deadlocks, at barrier 16 it is undefined behavior;
* the cluster barrier: two blocks of one cluster arrive and wait; a wait with no arrive is
  refused;
* `elect.sync`: of two lanes, lane 0 is elected and only it gets True; with the other choice, lane
  1, only lane 1 gets True; both also with LLVM's own declaration (`nosync`, `willreturn`, which
  the call check accepts, B8821); with a partial mask it is refused.

Each is one example: the run of that kernel, decided by evaluation. Last, `Program.noObj` holds
of a kernel that only stores and fails for each of the kernels above.
-/

namespace MojoProofTest.ObjGrid

open MojoProof MojoProof.Sem MojoProof.LLVM

/-- The kernel `@k` at sm_100a with the shared word `@mb`, body `body` (after `%t`, the thread
number, is read) and declarations `decls`. -/
def kern (body decls : String) : String :=
  "@mb = internal addrspace(3) global i64 undef, align 8\n\
  define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++ body ++
  "}\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++ decls ++
  "attributes #0 = { convergent nounwind }\n\
  attributes #9 = { \"target-cpu\"=\"sm_100a\" \"target-features\"=\"+ptx88,+sm_100a\" }\n"

/-- The inline-assembly callee of form `a`, as LLVM text. -/
def asmOf (a : AsmCall) : String :=
  s!"asm sideeffect \"{a.text.1.replace "\n" "\\0A"}\", \"{a.text.2}\""

/-- Thread `%t` stores `%t + 1` to its word and returns. -/
def storeRet : String :=
  "  %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    %v = add i32 %t, 1\n\
    store i32 %v, ptr addrspace(1) %p, align 4\n\
    ret void\n"

/-- The declarations of the mbarrier kernels. -/
def mbarDecls : String :=
  "declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32) #0\n\
  declare void @llvm.nvvm.fence.mbarrier_init.release.cluster() #0\n\
  declare i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3)) #0\n\
  declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #0\n"

/-- Thread 0 initializes `@mb` with count `n` (no `mbarrier.init` when `init` is false), every
thread arrives and waits on phase 0 in the try-wait loop, then stores. -/
def mbarK (n : Nat) (init := true) : String :=
  kern ("  %z = icmp eq i32 %t, 0\n\
    br i1 %z, label %init, label %go\n\
  init:\n" ++
    (if init then
        s!"  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @mb, i32 {n}, i32 0)\n"
      else "") ++
    "  call void @llvm.nvvm.fence.mbarrier_init.release.cluster()\n\
    br label %go\n\
  go:\n\
    call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
    %s = call i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) @mb)\n\
    %a = ptrtoint ptr addrspace(3) @mb to i32\n" ++
    s!"  call void {asmOf .mbarTryWait}(i32 %a, i32 0)\n" ++ storeRet) mbarDecls

/-- One thread: an object of count 1, a try-wait on phase 0 before and after its arrive, the two
results stored to words 0 and 1. -/
def testK : String :=
  kern ("  %a = ptrtoint ptr addrspace(3) @mb to i32\n\
    call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @mb, i32 1, i32 0)\n" ++
    s!"  %r0 = call i1 {asmOf .mbarTryWaitTest}(i32 %a, i32 0)\n" ++
    "  %s = call i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) @mb)\n" ++
    s!"  %r1 = call i1 {asmOf .mbarTryWaitTest}(i32 %a, i32 0)\n" ++
    "  %w0 = zext i1 %r0 to i32\n\
    %w1 = zext i1 %r1 to i32\n\
    store i32 %w0, ptr addrspace(1) %0, align 4\n\
    %p1 = getelementptr i32, ptr addrspace(1) %0, i32 1\n\
    store i32 %w1, ptr addrspace(1) %p1, align 4\n\
    ret void\n") mbarDecls

/-- Warp 0 syncs and warp 1 arrives at barrier `id` with count `n`; threads 0 to 3 then store. -/
def namedK (id n : Nat) : String :=
  kern (s!"  %w = icmp ult i32 %t, 32\n\
    br i1 %w, label %s, label %a\n\
  s:\n\
    call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 {id}, i32 {n})\n\
    br label %e\n\
  a:\n\
    call void @llvm.nvvm.barrier.cta.arrive.aligned.count(i32 {id}, i32 {n})\n\
    br label %e\n\
  e:\n\
    %f = icmp ult i32 %t, 4\n\
    br i1 %f, label %st, label %r\n\
  r:\n\
    ret void\n\
  st:\n" ++ storeRet)
    "declare void @llvm.nvvm.barrier.cta.sync.aligned.count(i32, i32) #0\n\
    declare void @llvm.nvvm.barrier.cta.arrive.aligned.count(i32, i32) #0\n"

/-- Each thread arrives at the cluster barrier (not when `arrive` is false) and waits, then
stores 1 to the word of its block, `%ctaid.x`. -/
def clusterK (arrive := true) : String :=
  kern ("  %b = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n" ++
    (if arrive then "  call void @llvm.nvvm.barrier.cluster.arrive.aligned()\n" else "") ++
    "  call void @llvm.nvvm.barrier.cluster.wait.aligned()\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %b\n\
    store i32 1, ptr addrspace(1) %p, align 4\n\
    ret void\n")
    "declare i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n\
    declare void @llvm.nvvm.barrier.cluster.arrive.aligned() #0\n\
    declare void @llvm.nvvm.barrier.cluster.wait.aligned() #0\n"

/-- `llvm.nvvm.elect.sync` as LLVM declares it (IntrinsicsNVVM.td; as at
tests/foot/bulk_g2s.nvptx.ll), with `nosync` and `willreturn`, the promises the call check keeps
(`Intrinsic.keeps`, MojoProof/Sem/ElectStep.lean, B8821). -/
def electDecl : String :=
  "declare {i32, i1} @llvm.nvvm.elect.sync(i32) #2\n\
  attributes #2 = { convergent nocallback nofree nosync nounwind willreturn \
    memory(inaccessiblemem: readwrite) }\n"

/-- Each lane takes part in `elect.sync` with mask `m` and stores ten times the elected lane plus
its own predicate; the declaration is LLVM's (`electDecl`) when `llvm`. -/
def electK (m : Int) (llvm := false) : String :=
  kern (s!"  %e = call \{i32, i1} @llvm.nvvm.elect.sync(i32 {m})\n\
    %l = extractvalue \{i32, i1} %e, 0\n\
    %q = extractvalue \{i32, i1} %e, 1\n\
    %qw = zext i1 %q to i32\n\
    %l10 = mul i32 %l, 10\n\
    %v = add i32 %l10, %qw\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 %v, ptr addrspace(1) %p, align 4\n\
    ret void\n")
    (if llvm then electDecl else "declare {i32, i1} @llvm.nvvm.elect.sync(i32) #0\n")

/-- The run of kernel `src` on `blocks` blocks of `threads` threads in clusters of `cluster`
blocks along x, through `OGrid.run` with the elected lane `pick` (by default the lowest lane of
the mask): the first `n` words of the buffer, or the fault. -/
def orun (src : String) (threads : Nat) (n : Nat := 2) (blocks := 1) (cluster := 1)
    (pick : Nat → Nat → Nat := fun _ m => Elect.low m) : String :=
  match startText src threads (fun b => [b]) blocks
      (cluster := fun d => if d = .x then cluster else 1) with
  | .error e => s!"not started: {e}"
  | .ok (l, L, c, g, ctx) =>
    match (OGrid.mk g Objs.empty).run L ctx pick 1000 50 with
    | .error (.ub m) => s!"undefined behavior: {m}"
    | .error (.unsupported m) => s!"unsupported: {m}"
    | .error e => err e
    | .ok x =>
      match x.g.mem.load l default 1 (.arr n (.int 32)) ⟨c, 0⟩ (some 4) with
      | .ok (.agg vs) => s!"returns {vs.map fun v => (v.word?.map toString).getD "undef"}"
      | _ => "returns, the buffer unreadable"

/-- info: returns [1, 2] -/
#guard_msgs in
#eval IO.println <| orun (mbarK 2) 2

/-- info: undefined behavior: deadlock: no thread runs and no collective call completes -/
#guard_msgs in
#eval IO.println <| orun (mbarK 3) 2

/-- info: undefined behavior: mbarrier.init count outside 1 to 2^20 - 1 (PTX ISA 9.5 section 9.7.15.16.12) -/
#guard_msgs in
#eval IO.println <| orun (mbarK 0) 2

/-- info: unsupported: mbarrier operation on an address no mbarrier.init of the block of threads made an object at -/
#guard_msgs in
#eval IO.println <| orun (mbarK 2 (init := false)) 2

/-- info: returns [0, 1] -/
#guard_msgs in
#eval IO.println <| orun testK 1

/-- info: returns [1, 2, 3, 4] -/
#guard_msgs in
#eval IO.println <| orun (namedK 1 64) 64 4

/-- info: undefined behavior: deadlock: no thread runs and no collective call completes -/
#guard_msgs in
#eval IO.println <| orun (namedK 1 96) 64 4

/-- info: undefined behavior: barrier number outside 0-15 -/
#guard_msgs in
#eval IO.println <| orun (namedK 16 64) 64 4

/-- info: returns [1, 1] -/
#guard_msgs in
#eval IO.println <| orun clusterK 1 (blocks := 2) (cluster := 2)

/-- info: unsupported: barrier.cluster.wait with no barrier.cluster.arrive before it -/
#guard_msgs in
#eval IO.println <| orun (clusterK (arrive := false)) 1 (blocks := 2) (cluster := 2)

/-- info: returns [1, 0] -/
#guard_msgs in
#eval IO.println <| orun (electK (-1)) 2

/-- info: returns [10, 11] -/
#guard_msgs in
#eval IO.println <| orun (electK (-1) (llvm := true)) 2 (pick := fun _ _ => 1)

/-- info: returns [1, 0] -/
#guard_msgs in
#eval IO.println <| orun (electK (-1) (llvm := true)) 2

/-- info: unsupported: elect.sync with a partial member mask -/
#guard_msgs in
#eval IO.println <| orun (electK 3) 2

/-- `Program.noObj` of kernel `src`'s program (the hypothesis of `OGrid.start_reach`), or the
start fault. -/
def noObjOf (src : String) : String :=
  match startText src 1 (fun b => [b]) 1 with
  | .error e => s!"not started: {e}"
  | .ok (_, _, _, _, ctx) => toString (ctx 0).prog.noObj

/-- info: true -/
#guard_msgs in
#eval IO.println <| noObjOf (kern storeRet "")

/-- info: [false, false, false, false, false] -/
#guard_msgs in
#eval IO.println <| [mbarK 2, testK, namedK 1 64, clusterK, electK (-1)].map noObjOf

end MojoProofTest.ObjGrid
