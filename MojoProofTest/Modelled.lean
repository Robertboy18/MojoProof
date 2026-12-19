import MojoProofTest.Eval
import MojoProofTest.StartDecls

/-!
# Which constructs the semantics gives a meaning to

The importer reads more than the semantics runs: `MojoProof.Sem.exec`, `MojoProof.Sem.step`,
`MojoProof.Sem.intrinsic` and `MojoProof.Sem.Grid.fire` stop a run with `Fault.unsupported` at
a construct they give no meaning to. This module runs one small kernel per opcode keyword of the
importer and per intrinsic family (`MojoProof.LLVM.Intrinsic`) through the grid evaluator
(`Grid.start`, then `Grid.run`), on one block of one thread with a buffer of 64 bytes (and, for a
kernel of two parameters, a pointer into a block of the constant space, `constArg`), and prints
what the run does; a kernel calling an intrinsic that has a minimum target is at the target
sm_90 with the feature `+ptx81` (`kernelAt90`), and the release fence of `PtxFence`'s row, at
sm_90 with `+ptx86`:

* `returns`: every thread returned, so the semantics executed each instruction of the kernel's
  straight-line body (the `br` and `switch` kernels branch on constants);
* `undefined behavior: msg`, `aborts: msg` or `unsupported: msg`: the run's fault;
* `not started: msg`: the import or the launch's start failed.

The `#guard_msgs` block pins the table, so a change of the semantics that changes an outcome
fails this module's build. `scripts/roadmap_llvm.py` reads the table from this file: a construct
card is L1 only if its row says `returns`; any other row makes it L0, parsed but not modelled. A
row covers the form its kernel runs (shown in `cases`), not every form of the construct: a
`returns` row is a witness that the semantics runs that form, and other forms may still be
unsupported (an `atomicrmw sub`, or one with another ordering than `seq_cst`).

After the table, `mbarrier.init`'s layout operand (PTX ISA 9.5 section 9.7.15.16.12: no
`.layout` qualifier is `.layout::v0`): the importer refuses the layout 1 (`Intrinsic.layoutBad`),
with and without `immarg` on the declaration's parameter, and reads the layout 0; a program built
with the layout 1 is refused at the call's dispatch, and the layout 0 runs to the grid's refusal of
every mbarrier operation, the whole messages checked.

The check after the table fails the build unless every constructor of `Intrinsic` has a row.
-/

namespace MojoProofTest.Modelled

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartDecls (importMsg)

/-- The kernel `@k` of one buffer argument `%0` (64 bytes in space 1) whose entry block is the
instruction lines `body` (each ends in a newline) followed by `ret void`, then the module text
`decls` (declarations, attributes and other functions). -/
def kernel (body : String) (decls : String := "") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ body ++ "  ret void\n}\n" ++ decls

/-- The kernel calling the intrinsic declared by `decl` with the call line `call`. -/
def calls (call decl : String) : String := kernel ("  " ++ call ++ "\n") (decl ++ "\n")

/-- `kernel body decls` with the `"target-cpu"` `sm_90` and the `"target-features"` `+ptx81`
(attribute group `#9`), a target and a PTX ISA version that meet every row of
`Intrinsic.minTarget`'s table (`Func.targetBad`): the grid dependency control instructions and
`prefetch.tensormap` require sm_90, the others less, and the 8-bit conversions PTX ISA version
8.1, the others less. -/
def kernelAt90 (body : String) (decls : String := "") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n" ++ body ++ "  ret void\n}\n" ++ decls ++
    "\nattributes #9 = { \"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx81\" }\n"

/-- `calls` in a kernel whose `"target-cpu"` is `sm_90` (`kernelAt90`). -/
def callsAt90 (call decl : String) : String := kernelAt90 ("  " ++ call ++ "\n") (decl ++ "\n")

/-- The kernel calling `llvm.nvvm.prefetch.tensormap.p0` on the generic address of its second
argument, a pointer into the constant space (address space 4), with the `"target-cpu"` `sm_90`
and the `+ptx80` that `prefetch.tensormap` requires (`Func.targetBad`). -/
def prefetchAt90 : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0, ptr addrspace(4) %1) #9 {\n\
    %g = addrspacecast ptr addrspace(4) %1 to ptr\n\
    call void @llvm.nvvm.prefetch.tensormap.p0(ptr %g)\n\
    ret void\n\
  }\n\
  declare void @llvm.nvvm.prefetch.tensormap.p0(ptr readonly captures(none))\n\
  attributes #9 = { \"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx80\" }\n"

/-- One binary operation `op` on two `i32` constants. -/
def bin (op : String) : String := kernel s!"  %a = {op} i32 7, 2\n"

/-- One float operation `op` on two `float` constants. -/
def fbin (op : String) : String :=
  kernel s!"  %a = {op} float 1.000000e+00, 2.000000e+00\n"

/-- Each opcode keyword of the importer (`MojoProof.LLVM.Parser`) and each intrinsic family
(`Intrinsic.fam`), with its test kernel. -/
def cases : List (String × String) :=
  (["add", "sub", "mul", "udiv", "sdiv", "urem", "srem", "shl", "lshr", "ashr", "and", "or",
    "xor"].map fun op => (op, bin op)) ++
  (["fadd", "fsub", "fmul", "fdiv", "frem"].map fun op => (op, fbin op)) ++
  [("fneg", kernel "  %a = fneg float 1.000000e+00\n"),
   ("fcmp", kernel "  %a = fcmp olt float 1.000000e+00, 2.000000e+00\n"),
   ("icmp", kernel "  %a = icmp slt i32 1, 2\n"),
   ("trunc", kernel "  %a = trunc i64 7 to i32\n"),
   ("zext", kernel "  %a = zext i32 7 to i64\n"),
   ("sext", kernel "  %a = sext i32 -7 to i64\n"),
   ("fptrunc", kernel "  %a = fptrunc float 1.000000e+00 to bfloat\n"),
   ("fpext", kernel "  %a = fptrunc float 1.000000e+00 to bfloat\n\
      %b = fpext bfloat %a to float\n"),
   ("fptoui", kernel "  %a = fptoui float 2.000000e+00 to i32\n"),
   ("fptosi", kernel "  %a = fptosi float 2.000000e+00 to i32\n"),
   ("uitofp", kernel "  %a = uitofp i64 7 to float\n"),
   ("sitofp", kernel "  %a = sitofp i64 7 to float\n"),
   ("ptrtoint", kernel "  %g = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %a = ptrtoint ptr %g to i64\n"),
   ("inttoptr", kernel "  %a = inttoptr i64 256 to ptr\n"),
   ("bitcast", kernel "  %a = bitcast i32 1065353216 to float\n"),
   ("addrspacecast", kernel "  %g = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %h = addrspacecast ptr %g to ptr addrspace(1)\n"),
   ("select", kernel "  %a = select i1 true, i32 1, i32 2\n"),
   ("alloca", kernel "  %a = alloca { float, float, float }, i64 1, align 4\n"),
   ("store", kernel "  store i32 7, ptr addrspace(1) %0, align 4\n"),
   ("load", kernel "  store i32 7, ptr addrspace(1) %0, align 4\n\
      %a = load i32, ptr addrspace(1) %0, align 4\n"),
   ("getelementptr", kernel "  %a = getelementptr inbounds i32, ptr addrspace(1) %0, i64 1\n"),
   ("atomicrmw", kernel "  store i32 0, ptr addrspace(1) %0, align 4\n\
      %a = atomicrmw add ptr addrspace(1) %0, i32 1 seq_cst, align 4\n"),
   ("insertvalue", kernel "  %a = insertvalue { float, float } zeroinitializer, \
      float 1.000000e+00, 1\n"),
   ("extractvalue", kernel "  %a = extractvalue { i32, i32 } { i32 1, i32 2 }, 1\n"),
   ("insertelement", kernel "  %a = insertelement <4 x float> zeroinitializer, \
      float 1.000000e+00, i64 0\n"),
   ("extractelement", kernel "  %a = extractelement <4 x float> zeroinitializer, i64 1\n"),
   ("shufflevector", kernel "  %a = shufflevector <2 x float> zeroinitializer, \
      <2 x float> zeroinitializer, <4 x i32> <i32 0, i32 1, i32 2, i32 3>\n"),
   ("phi", kernel "  br label %2\n\
    2:\n\
      %a = phi i32 [ 0, %1 ]\n"),
   ("call", kernel "  call void @g()\n" "define internal void @g() {\n  ret void\n}\n"),
   ("br", kernel "  %c = icmp eq i32 0, 0\n\
      br i1 %c, label %2, label %3\n\
    2:\n\
      br label %3\n\
    3:\n"),
   ("switch", kernel "  switch i32 1, label %2 [\n    i32 0, label %3\n  ]\n\
    2:\n\
      br label %3\n\
    3:\n"),
   ("ret", kernel ""),
   ("unreachable", "define ptx_kernel void @k(ptr addrspace(1) %0) {\n  unreachable\n}\n"),
   ("Intrinsic.sreg", calls "%a = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()"
      "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()"),
   ("Intrinsic.laneid", callsAt90 "%a = call i32 @llvm.nvvm.read.ptx.sreg.laneid()"
      "declare i32 @llvm.nvvm.read.ptx.sreg.laneid()"),
   ("Intrinsic.barrier", callsAt90 "call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)"
      "declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #0\n\
      attributes #0 = { convergent }"),
   ("Intrinsic.bar", callsAt90
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 1, i32 32)"
      "declare void @llvm.nvvm.barrier.cta.sync.aligned.count(i32, i32) #0\n\
      attributes #0 = { convergent nocallback nounwind }"),
   ("Intrinsic.shfl", callsAt90
      "%a = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 0, i32 1, i32 31)"
      "declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #0\n\
      attributes #0 = { convergent }"),
   ("Intrinsic.redux", callsAt90 "%a = call i32 @llvm.nvvm.redux.sync.add(i32 1, i32 -1)"
      "declare i32 @llvm.nvvm.redux.sync.add(i32, i32) #0\n\
      attributes #0 = { convergent }"),
   ("Intrinsic.warp", callsAt90 "%a = call i32 @llvm.nvvm.vote.ballot.sync(i32 -1, i1 true)"
      "declare i32 @llvm.nvvm.vote.ballot.sync(i32, i1) #0\n\
      attributes #0 = { convergent }"),
   ("Intrinsic.minmax", calls "%a = call i64 @llvm.smax.i64(i64 1, i64 2)"
      "declare i64 @llvm.smax.i64(i64, i64)"),
   ("Intrinsic.fminmax", calls
      "%a = call float @llvm.maxnum.f32(float 1.000000e+00, float 2.000000e+00)"
      "declare float @llvm.maxnum.f32(float, float)"),
   ("Intrinsic.fma", calls
      "%a = call float @llvm.fma.f32(float 2.000000e+00, float 3.000000e+00, float 1.000000e+00)"
      "declare float @llvm.fma.f32(float, float, float)"),
   ("Intrinsic.freduce", calls
      "%a = call float @llvm.vector.reduce.fmax.v2f32(<2 x float> <float 1.000000e+00, \
      float 2.000000e+00>)"
      "declare float @llvm.vector.reduce.fmax.v2f32(<2 x float>)"),
   ("Intrinsic.rsqrtApprox", callsAt90
      "%a = call float @llvm.nvvm.rsqrt.approx.ftz.f(float 4.000000e+00)"
      "declare float @llvm.nvvm.rsqrt.approx.ftz.f(float)"),
   ("Intrinsic.rcpApprox", callsAt90
      "%a = call float @llvm.nvvm.rcp.approx.ftz.f(float 4.000000e+00)"
      "declare float @llvm.nvvm.rcp.approx.ftz.f(float)"),
   ("Intrinsic.approx", callsAt90
      "%a = call float @llvm.nvvm.ex2.approx.ftz.f32(float 5.000000e-01)"
      "declare float @llvm.nvvm.ex2.approx.ftz.f32(float)"),
   ("Intrinsic.f8x2ToF16x2", callsAt90
      "%a = call <2 x half> @llvm.nvvm.e4m3x2.to.f16x2.rn(i16 14462)"
      "declare <2 x half> @llvm.nvvm.e4m3x2.to.f16x2.rn(i16)"),
   ("Intrinsic.ffToF8x2", callsAt90
      "%a = call i16 @llvm.nvvm.ff.to.e4m3x2.rn(float 1.000000e+00, float 4.480000e+02)"
      "declare i16 @llvm.nvvm.ff.to.e4m3x2.rn(float, float)"),
   ("Intrinsic.lifetime", kernel "  %p = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %p)\n\
      call void @llvm.lifetime.end.p0(ptr %p)\n"
      "declare void @llvm.lifetime.start.p0(ptr captures(none))\n\
      declare void @llvm.lifetime.end.p0(ptr captures(none))\n"),
   ("Intrinsic.reduceAnd", calls
      "%a = call i1 @llvm.vector.reduce.and.v2i1(<2 x i1> <i1 true, i1 false>)"
      "declare i1 @llvm.vector.reduce.and.v2i1(<2 x i1>)"),
   ("Intrinsic.extract", calls "%a = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(\
      <4 x i32> <i32 1, i32 2, i32 3, i32 4>, i64 2)"
      "declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg)"),
   ("Intrinsic.stepvector", calls "%a = call <2 x i64> @llvm.stepvector.v2i64()"
      "declare <2 x i64> @llvm.stepvector.v2i64()"),
   ("Intrinsic.griddepWait", callsAt90 "call void @llvm.nvvm.griddepcontrol.wait()"
      "declare void @llvm.nvvm.griddepcontrol.wait()"),
   ("Intrinsic.griddepLaunch", callsAt90
      "call void @llvm.nvvm.griddepcontrol.launch.dependents()"
      "declare void @llvm.nvvm.griddepcontrol.launch.dependents()"),
   ("Intrinsic.cpAsyncCommit", callsAt90 "call void @llvm.nvvm.cp.async.commit.group()"
      "declare void @llvm.nvvm.cp.async.commit.group()"),
   ("Intrinsic.cpAsyncWait", callsAt90 "call void @llvm.nvvm.cp.async.wait.group(i32 0)\n  \
      call void @llvm.nvvm.cp.async.wait.all()"
      "declare void @llvm.nvvm.cp.async.wait.group(i32 immarg)\n\
      declare void @llvm.nvvm.cp.async.wait.all()"),
   ("Intrinsic.ldmatrix", kernelAt90
      "  %a = call { i32, i32, i32, i32 } @llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.b16.p3(\
      ptr addrspace(3) @s)\n"
      "@s = internal addrspace(3) global [64 x i8] undef, align 16\n\
      declare { i32, i32, i32, i32 } @llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.b16.p3(\
      ptr addrspace(3) readonly captures(none)) #0\n\
      attributes #0 = { convergent nocallback nounwind memory(argmem: read) }\n"),
   ("Intrinsic.mma", callsAt90 "%a = call { float, float, float, float } \
      @llvm.nvvm.mma.m16n8k16.row.col.bf16(i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, \
      float 0.000000e+00, float 0.000000e+00, float 0.000000e+00, float 0.000000e+00)"
      "declare { float, float, float, float } @llvm.nvvm.mma.m16n8k16.row.col.bf16(i32, i32, \
      i32, i32, i32, i32, float, float, float, float) #0\n\
      attributes #0 = { nocallback nounwind memory(none) }"),
   ("Intrinsic.countZeros", calls "%a = call i32 @llvm.ctlz.i32(i32 2, i1 false)"
      "declare i32 @llvm.ctlz.i32(i32, i1 immarg)"),
   ("Intrinsic.ctpop", calls "%a = call i32 @llvm.ctpop.i32(i32 7)"
      "declare i32 @llvm.ctpop.i32(i32)"),
   ("Intrinsic.fabs", calls "%a = call <2 x float> @llvm.fabs.v2f32(\
      <2 x float> <float -1.000000e+00, float 2.000000e+00>)"
      "declare <2 x float> @llvm.fabs.v2f32(<2 x float>)"),
   ("Intrinsic.nvvmFabs", callsAt90 "%a = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(\
      <2 x bfloat> <bfloat 0xRBF80, bfloat 0xR4000>)"
      "declare <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat>)"),
   ("Intrinsic.prefetchTensormap", prefetchAt90),
   ("Intrinsic.mbarrier", kernelAt90
      "  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @s, i32 1, i32 0)\n"
      "@s = internal addrspace(3) global [8 x i8] undef, align 8\n\
      declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32 immarg range(i32 0, 2)) \
      #0\n\
      attributes #0 = { convergent nocallback nofree nosync nounwind willreturn }\n"),
   ("Intrinsic.bulk", callsAt90 "call void @llvm.nvvm.fence.proxy.async.shared_cta()"
      "declare void @llvm.nvvm.fence.proxy.async.shared_cta() #0\n\
      attributes #0 = { nocallback nounwind }"),
   ("Intrinsic.ptxFence",
      "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n  \
      call void @llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster()\n  ret void\n}\n\
      declare void @llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster()\n\
      attributes #9 = { \"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx86\" }\n"),
   ("Intrinsic.trap", calls "call void @llvm.trap()" "declare void @llvm.trap() #0\n\
      attributes #0 = { cold noreturn nounwind memory(inaccessiblemem: write) }"),
   ("Intrinsic.pure", calls "%a = call float @llvm.copysign.f32(float 1.000000e+00, \
      float -2.000000e+00)"
      "declare float @llvm.copysign.f32(float, float)")]

/-- The memory before the start of kernel text `src` and its arguments after the buffer: for a
kernel of two parameters, a live read-only block of 64 bytes of address space 4 (the constant
space) at address `0x400` that every thread may access (block 1), and a pointer to it; for any
other kernel, the empty memory and no argument. -/
def constArg (src : String) : Mem × List Val :=
  match importBytes (Target.nvptx.layoutLine ++ src).toUTF8 with
  | .ok prog =>
    if prog.module.funcs.any (fun f => some f.name == prog.kernels.head? &&
        f.params.length == 2) then
      ((({} : Mem).alloc prog.layout 4 64 16 true true .all 0x40 0x40).1, [.ptr ⟨1, 0⟩])
    else ({}, [])
  | .error _ => ({}, [])

/-- What the grid evaluator does with kernel text `src` on one block of one thread with the
buffer as its argument (`startText`) and `constArg`'s memory and second argument, at most 10
phases of 1000 steps per thread. -/
def outcome (src : String) : String :=
  let (m0, more) := constArg src
  match startText src 1 (fun b => b :: more) (m0 := m0) with
  | .error e => s!"not started: {e}"
  | .ok (_, L, _, g, ctx) =>
    match g.run L ctx 1000 10 with
    | .ok _ => "returns"
    | .error (.ub m) => s!"undefined behavior: {m}"
    | .error (.abort m) => s!"aborts: {m}"
    | .error (.unsupported m) => s!"unsupported: {m}"

/--
info: add: returns
sub: returns
mul: returns
udiv: returns
sdiv: returns
urem: returns
srem: returns
shl: returns
lshr: returns
ashr: returns
and: returns
or: returns
xor: returns
fadd: returns
fsub: returns
fmul: returns
fdiv: returns
frem: unsupported: frem
fneg: returns
fcmp: returns
icmp: returns
trunc: returns
zext: returns
sext: returns
fptrunc: returns
fpext: returns
fptoui: unsupported: cast (fptoui, fptosi, inttoptr, or ill-typed)
fptosi: unsupported: cast (fptoui, fptosi, inttoptr, or ill-typed)
uitofp: returns
sitofp: returns
ptrtoint: returns
inttoptr: unsupported: cast (fptoui, fptosi, inttoptr, or ill-typed)
bitcast: returns
addrspacecast: returns
select: returns
alloca: returns
store: returns
load: returns
getelementptr: returns
atomicrmw: returns
insertvalue: returns
extractvalue: returns
insertelement: returns
extractelement: returns
shufflevector: returns
phi: returns
call: returns
br: returns
switch: returns
ret: returns
unreachable: undefined behavior: unreachable
Intrinsic.sreg: returns
Intrinsic.laneid: returns
Intrinsic.barrier: returns
Intrinsic.bar: unsupported: barrier with thread count 32 in a block whose thread count is 1 (the
grid does not name the warps that take part)
Intrinsic.shfl: returns
Intrinsic.redux: returns
Intrinsic.warp: returns
Intrinsic.minmax: returns
Intrinsic.fminmax: returns
Intrinsic.fma: returns
Intrinsic.freduce: returns
Intrinsic.rsqrtApprox: returns
Intrinsic.rcpApprox: returns
Intrinsic.approx: returns
Intrinsic.f8x2ToF16x2: returns
Intrinsic.ffToF8x2: returns
Intrinsic.lifetime: returns
Intrinsic.reduceAnd: returns
Intrinsic.extract: returns
Intrinsic.stepvector: returns
Intrinsic.griddepWait: returns
Intrinsic.griddepLaunch: returns
Intrinsic.cpAsyncCommit: returns
Intrinsic.cpAsyncWait: returns
Intrinsic.ldmatrix: unsupported: ldmatrix in a grid
Intrinsic.mma: unsupported: mma in a warp cut by its block of threads
Intrinsic.countZeros: returns
Intrinsic.ctpop: returns
Intrinsic.fabs: returns
Intrinsic.nvvmFabs: returns
Intrinsic.prefetchTensormap: returns
Intrinsic.mbarrier: unsupported: mbarrier operation in a grid (the grid holds no mbarrier object)
Intrinsic.bulk: returns
Intrinsic.ptxFence: returns
Intrinsic.trap: aborts: llvm.trap: the program aborts
Intrinsic.pure: returns
-/
#guard_msgs in
#eval do
  for (k, src) in cases do IO.println s!"{k}: {outcome src}"

/-- The kernel at sm_90 that initializes the mbarrier object `@s` with the count 1 and the
layout operand `l`, the declaration's third parameter with the attributes `imm`. -/
def mbarInit (l : Nat) (imm : String := " immarg range(i32 0, 2)") : String :=
  kernelAt90
    s!"  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @s, i32 1, i32 {l})\n"
    ("@s = internal addrspace(3) global [8 x i8] undef, align 8\n" ++
      s!"declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32{imm}) #0\n" ++
      "attributes #0 = { convergent nocallback nofree nosync nounwind willreturn }\n")

/-- Program `P` with each call's third operand, the constant `0`, made the constant `l` (a
program the importer refuses for `l ≠ 0`). -/
def setLayout (l : Nat) (P : Program) : Program :=
  { P with module := { P.module with funcs := P.module.funcs.map fun f =>
    { f with blocks := f.blocks.map fun b => { b with stmts := b.stmts.map fun st =>
      match st.inst with
      | .call fm r (.fn g) [a, c, (⟨t, .int 0⟩, at3)] =>
        { st with inst := .call fm r (.fn g) [a, c, (⟨t, .int l⟩, at3)] }
      | _ => st } } } }

-- `mbarrier.init`'s layout operand: the importer refuses the layout 1, with the declaration's
-- parameter `immarg range(i32 0, 2)` and without attributes, and reads the layout 0; the
-- dispatch refuses a program built with the layout 1 at the call, and the layout 0 runs to the
-- grid's refusal of every mbarrier operation (the row of `Intrinsic.mbarrier` above)
#guard importMsg (mbarInit 1) == "unsupported: the call of '@llvm.nvvm.mbarrier.init.p3' in \
  '@k' (block '%1', statement 0) gives mbarrier.init a layout operand other than the constant 0 \
  (.layout::v0, the only mbarrier layout this library models; PTX ISA 9.5 section \
  9.7.15.16.12)"
#guard importMsg (mbarInit 1 "") == importMsg (mbarInit 1)
#guard importMsg (mbarInit 0) == "ok"
#guard importMsg (mbarInit 0 "") == "ok"
#guard (match runText (mbarInit 0) 1 (fun p => [p]) 1 (edit := setLayout 1) with
  | .error e => e
  | .ok _ => "runs") == err (.unsupported "mbarrier.init with a layout operand other than the \
    word 0 (.layout::v0, the only mbarrier layout this library models; PTX ISA 9.5 section \
    9.7.15.16.12)")
#guard (match runText (mbarInit 0) 1 (fun p => [p]) 1 (edit := setLayout 0) with
  | .error e => e
  | .ok _ => "runs") == err (.unsupported
    "mbarrier operation in a grid (the grid holds no mbarrier object)")

/-- `mbarInit`'s kernel with the layout operand the register `%r`, set by `%r = add i32 0, 0`
just before the call, and the declaration's third parameter with the attributes `imm`. -/
def mbarInitReg (imm : String := " immarg range(i32 0, 2)") : String :=
  (mbarInit 0 imm).replace "  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @s, i32 1, i32 0)"
    "  %r = add i32 0, 0\n  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @s, i32 1, i32 %r)"

-- `mbarrier.init`'s layout operand is an immediate position (`Intrinsic.imm`): the importer
-- refuses the register `%r = add i32 0, 0` there, with the declaration's parameter `immarg` and
-- without it; a program built by hand from the parsed module of the declaration without `immarg`
-- (in place of the imported `mbarInit 0`'s) is refused at the start (`Func.callsBad`)
#guard importMsg mbarInitReg == "not well formed: argument 2 (from 0) of the call of \
  '@llvm.nvvm.mbarrier.init.p3' in '@k' (block '%1', statement 1) is %r at type i32, not a \
  constant, where the intrinsic takes a constant whatever its declaration says (LLVM's NVPTX \
  Usage, llvm.nvvm.mbarrier.init: \"%layout is an immediate argument that accepts only 0 \
  (layout::v0) or 1 (layout::v1)\", the .layout qualifier of the PTX ISA's mbarrier.init, section \
  9.7.15.16.12; a constant integer, not undef or poison)"
#guard importMsg (mbarInitReg "") == importMsg mbarInitReg
#guard (match parse (Target.nvptx.layoutLine ++ mbarInitReg "").toUTF8 with
  | .error e => e
  | .ok m => match runText (mbarInit 0) 1 (fun p => [p]) 1 (edit := fun P =>
      { P with module := m }) with
    | .error e => e
    | .ok _ => "runs") == err (.unsupported "a call of @llvm.nvvm.mbarrier.init.p3 whose \
    argument 2 (from 0) is not a constant, where @llvm.nvvm.mbarrier.init.p3 takes one there \
    (Func.immPos) in @k")

-- every constructor of `Intrinsic` has a row
run_meta do
  let .inductInfo i ← Lean.getConstInfo ``Intrinsic | Lean.throwError "Intrinsic: no inductive"
  for c in i.ctors do
    unless cases.any (·.1 == s!"Intrinsic.{c.getString!}") do
      Lean.throwError "no row for {c}"

end MojoProofTest.Modelled
