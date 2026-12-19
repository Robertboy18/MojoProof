import MojoProofTest.Modelled

/-!
# The async proxy: the importer's reading and what the semantics gives each member

Two kernels of the breadth sweep that the importer refused at a declaration of the async proxy
(kept files of round 16), in tests/sweep/483e1348/: grouped_quantize_dynamic_scaled_fp4_async_kernel
(the proxy fence on `.shared::cta`, the importer's reason at 319 kept files) and
quantize_dynamic_scaled_fp4fp8_kernel (the bulk prefetch to L2, at 64). For each, every declaration of the async proxy is read as its
member of `MojoProof.LLVM.Bulk` (`Intrinsic.ofDecl`), and the importer's refusal, if any, names no
operation of the async proxy: the kernels now stop at a construct of another class.

Then every member's name and signature read back as that member (`Bulk.all`), and small kernels
run through the grid evaluator (`MojoProofTest.Modelled.outcome`): the proxy fence at each state
space, the bulk async-group's commit and both waits do nothing; the bulk prefetch does nothing on
the 64-byte buffer and on its last 16 bytes, is undefined behavior at a size that is not a multiple
of 16, and is unsupported past the buffer's end and at an address not aligned to 16 bytes; the
bulk copy to `.shared::cta` and the tensor store are unsupported: at the tensor store's
declaration as LLVM writes it (a `readonly` source) the start refuses the promise (it checks a
declaration's promises against `Intrinsic.effects`, and a copy reads and writes through its
arguments); the copy to `.shared::cta`'s, with a `writeonly` destination and a `readonly` source,
the start accepts (`Intrinsic.keepsAt`, proved of AGrid's steps in MojoProof/Sem/BulkStep.lean,
TRUST T46); there, and at declarations with no promises, the call faults, since this grid has no
copy in flight. Last, a grid of 4 threads stores, fences, prefetches, commits, waits and loads
(`storeFenceLoad`), and the members' target rows are checked at the launch (`targets`).
-/

namespace MojoProofTest.AsyncProxy

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProofTest.Modelled

/-- The sweep files of this test, in tests/sweep/483e1348/. -/
def files : List String :=
  ["test_grouped_nvfp4_quantization_pdl_grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e.nvptx.ll",
   "test_scaled_nvfp4_quantization_async_quantize_dynamic_scaled_fp4fp8_uint8_float8_e4m3fn_bfloat16_sf16_53c55f17cd606583.nvptx.ll"]

/-- Whether `name` is the name of an intrinsic of the async proxy's families: a proxy fence or a
`cp.async.bulk` operation. -/
def asyncName (name : String) : Bool :=
  "llvm.nvvm.fence.proxy.async".isPrefixOf name || "llvm.nvvm.cp.async.bulk".isPrefixOf name

/-- What the importer reads of the async proxy in sweep file `f`: each declaration of it
(`asyncName`), with the member `Intrinsic.ofDecl` gives it, and whether the importer's refusal of
the file, if any, names an operation of the async proxy. -/
def report (f : String) : IO Unit := do
  let bytes ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
  match parse bytes with
  | .error e => IO.println s!"{f}: parse error {e}"
  | .ok m =>
    IO.println f
    for d in m.funcs.toList.filter fun d => d.blocks.isEmpty && asyncName d.name do
      let i := Intrinsic.ofDecl d.name d.ret (d.params.map (·.ty))
      IO.println s!"  {d.name}: {repr i}"
    match importBytes bytes with
    | .ok _ => IO.println "  imported"
    | .error e => IO.println s!"  refusal names the async proxy: \
        {decide ((e.splitOn "proxy.async").length > 1 || (e.splitOn "cp.async.bulk").length > 1)}"

/--
info: test_grouped_nvfp4_quantization_pdl_grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e.nvptx.ll
  llvm.nvvm.fence.proxy.async.shared_cta: some (MojoProof.LLVM.Intrinsic.bulk (MojoProof.LLVM.Bulk.fence (MojoProof.LLVM.ProxySpace.sharedCta)))
  llvm.nvvm.cp.async.bulk.tensor.s2g.tile.4d: some (MojoProof.LLVM.Intrinsic.bulk (MojoProof.LLVM.Bulk.tileStore 4))
  llvm.nvvm.cp.async.bulk.commit.group: some (MojoProof.LLVM.Intrinsic.bulk (MojoProof.LLVM.Bulk.commit))
  llvm.nvvm.cp.async.bulk.wait.group.read: some (MojoProof.LLVM.Intrinsic.bulk (MojoProof.LLVM.Bulk.wait true))
  refusal names the async proxy: false
test_scaled_nvfp4_quantization_async_quantize_dynamic_scaled_fp4fp8_uint8_float8_e4m3fn_bfloat16_sf16_53c55f17cd606583.nvptx.ll
  llvm.nvvm.cp.async.bulk.prefetch.L2: some (MojoProof.LLVM.Intrinsic.bulk (MojoProof.LLVM.Bulk.prefetch))
  refusal names the async proxy: false
-/
#guard_msgs in
#eval do
  for f in files do report f

/-- Every member's LLVM name and signature are read back as that member: `Intrinsic.ofDecl` finds
it among the candidates of its own declaration. -/
def readsBack (o : Bulk) : Bool :=
  match (Intrinsic.bulk o).name, (Intrinsic.bulk o).sig with
  | some n, some (r, ps) => Intrinsic.ofDecl n r ps == some (.bulk o)
  | _, _ => false

/-- info: (27, true) -/
#guard_msgs in
#eval (Bulk.all.length, Bulk.all.all readsBack)

/-- A kernel at the target `sm_100a` with `+ptx88` (the target of the sweep's files, which meets
every row of the async proxy) whose entry block is `body`, then `decls`. -/
def at100 (body decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n" ++ body ++ "  ret void\n}\n" ++ decls ++
    "\nattributes #9 = { \"target-cpu\"=\"sm_100a\" \"target-features\"=\"+ptx88,+sm_100a\" }\n"

/-- The bulk prefetch of `size` bytes from byte `off` of the buffer. -/
def prefetchAt (off size : Nat) : String :=
  at100 s!"  %p = getelementptr inbounds i8, ptr addrspace(1) %0, i64 {off}\n\
    call void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) %p, i32 {size}, i64 0, \
    i1 false)\n"
    "declare void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) readonly captures(none), \
    i32, i64, i1 immarg) #0\n\
    attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }"

/-- The test kernels, each with what it runs. -/
def cases : List (String × String) :=
  [("fence", at100 "  call void @llvm.nvvm.fence.proxy.async()\n\
      call void @llvm.nvvm.fence.proxy.async.global()\n\
      call void @llvm.nvvm.fence.proxy.async.shared_cta()\n\
      call void @llvm.nvvm.fence.proxy.async.shared_cluster()\n"
      "declare void @llvm.nvvm.fence.proxy.async() #0\n\
      declare void @llvm.nvvm.fence.proxy.async.global() #0\n\
      declare void @llvm.nvvm.fence.proxy.async.shared_cta() #0\n\
      declare void @llvm.nvvm.fence.proxy.async.shared_cluster() #0\n\
      attributes #0 = { nocallback nounwind }"),
   ("commit and waits", at100 "  call void @llvm.nvvm.cp.async.bulk.commit.group()\n\
      call void @llvm.nvvm.cp.async.bulk.wait.group.read(i32 0)\n\
      call void @llvm.nvvm.cp.async.bulk.wait.group(i32 1)\n"
      "declare void @llvm.nvvm.cp.async.bulk.commit.group() #0\n\
      declare void @llvm.nvvm.cp.async.bulk.wait.group.read(i32 immarg) #0\n\
      declare void @llvm.nvvm.cp.async.bulk.wait.group(i32 immarg) #0\n\
      attributes #0 = { nounwind }"),
   ("prefetch 64 at 0", prefetchAt 0 64),
   ("prefetch 16 at 48", prefetchAt 48 16),
   ("prefetch 8 at 0", prefetchAt 0 8),
   ("prefetch 32 at 48", prefetchAt 48 32),
   ("prefetch 16 at 4", prefetchAt 4 16),
   ("copy to shared::cta", at100 "  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(\
      ptr addrspace(3) @s, ptr addrspace(3) @b, ptr addrspace(1) %0, i32 16, i32 0, i32 0, i64 0, \
      i1 false, i1 false, i32 0)\n"
      "@s = internal addrspace(3) global [16 x i8] undef, align 16\n\
      @b = internal addrspace(3) global [8 x i8] undef, align 8\n\
      declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) writeonly, \
      ptr addrspace(3), ptr addrspace(1) readonly, i32, i32, i32, i64, i1 immarg, i1 immarg, \
      i32 immarg range(i32 0, 6)) #0\n\
      attributes #0 = { convergent nocallback nounwind }"),
   ("tensor store", at100 "  %g = addrspacecast ptr addrspace(1) %0 to ptr\n\
      call void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.2d(ptr addrspace(3) @s, ptr %g, i32 0, \
      i32 0, i64 0, i1 false)\n"
      "@s = internal addrspace(3) global [16 x i8] undef, align 16\n\
      declare void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.2d(ptr addrspace(3) readonly, \
      ptr readonly, i32, i32, i64, i1 immarg) #0\n\
      attributes #0 = { convergent nocallback nounwind }"),
   ("copy to shared::cta, no promises",
    at100 "  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(\
      ptr addrspace(3) @s, ptr addrspace(3) @b, ptr addrspace(1) %0, i32 16, i32 0, i32 0, i64 0, \
      i1 false, i1 false, i32 0)\n"
      "@s = internal addrspace(3) global [16 x i8] undef, align 16\n\
      @b = internal addrspace(3) global [8 x i8] undef, align 8\n\
      declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3), \
      ptr addrspace(3), ptr addrspace(1), i32, i32, i32, i64, i1 immarg, i1 immarg, \
      i32 immarg) #0\n\
      attributes #0 = { convergent nocallback nounwind }"),
   ("tensor store, no promises", at100 "  %g = addrspacecast ptr addrspace(1) %0 to ptr\n\
      call void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.2d(ptr addrspace(3) @s, ptr %g, i32 0, \
      i32 0, i64 0, i1 false)\n"
      "@s = internal addrspace(3) global [16 x i8] undef, align 16\n\
      declare void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.2d(ptr addrspace(3), \
      ptr, i32, i32, i64, i1 immarg) #0\n\
      attributes #0 = { convergent nocallback nounwind }")]

/--
info: fence: returns
commit and waits: returns
prefetch 64 at 0: returns
prefetch 16 at 48: returns
prefetch 8 at 0: undefined behavior: cp.async.bulk.prefetch of a size that is not a multiple of 16
prefetch 32 at 48: unsupported: this library gives cp.async.bulk.prefetch no meaning outside a live block of the global space (address space 1) that the thread may access, or at an address not aligned to 16 bytes
prefetch 16 at 4: unsupported: this library gives cp.async.bulk.prefetch no meaning outside a live block of the global space (address space 1) that the thread may access, or at an address not aligned to 16 bytes
copy to shared::cta: unsupported: this library gives the copies of the async proxy (cp.async.bulk, cp.async.bulk.tensor) no meaning: each completes asynchronously, at a complete-tx on an mbarrier object or at a bulk async-group's wait, and the semantics has no copy in flight
tensor store: unsupported: parameter attribute readonly on @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.2d: a promise of the bulk copy that no theorem of its steps states
copy to shared::cta, no promises: unsupported: this library gives the copies of the async proxy (cp.async.bulk, cp.async.bulk.tensor) no meaning: each completes asynchronously, at a complete-tx on an mbarrier object or at a bulk async-group's wait, and the semantics has no copy in flight
tensor store, no promises: unsupported: this library gives the copies of the async proxy (cp.async.bulk, cp.async.bulk.tensor) no meaning: each completes asynchronously, at a complete-tx on an mbarrier object or at a bulk async-group's wait, and the semantics has no copy in flight
-/
#guard_msgs in
#eval do
  for (k, src) in cases do IO.println s!"{k}: {outcome src}"

/-- Each of 4 threads stores `7 + tid` at word `tid` of the buffer, runs the proxy fence on
`.global`, the bulk prefetch of the whole 64-byte buffer, the bulk async-group's commit and its
wait, then loads its word and stores it plus 1. -/
def storeFenceLoad : String :=
  at100 "  %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %v = add i32 %t, 7\n\
      %e = zext i32 %t to i64\n\
      %p = getelementptr inbounds i32, ptr addrspace(1) %0, i64 %e\n\
      store i32 %v, ptr addrspace(1) %p, align 4\n\
      call void @llvm.nvvm.fence.proxy.async.global()\n\
      call void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) %0, i32 64, i64 0, \
      i1 false)\n\
      call void @llvm.nvvm.cp.async.bulk.commit.group()\n\
      call void @llvm.nvvm.cp.async.bulk.wait.group(i32 0)\n\
      %w = load i32, ptr addrspace(1) %p, align 4\n\
      %x = add i32 %w, 1\n\
      store i32 %x, ptr addrspace(1) %p, align 4\n"
    "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      declare void @llvm.nvvm.fence.proxy.async.global() #0\n\
      declare void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1), i32, i64, \
      i1 immarg) #0\n\
      declare void @llvm.nvvm.cp.async.bulk.commit.group() #0\n\
      declare void @llvm.nvvm.cp.async.bulk.wait.group(i32 immarg) #0\n\
      attributes #0 = { nounwind }"

/-- On one block of 4 threads (`runText`: no data race in the run's trace), the buffer's first 4
words after the run are `8, 9, 10, 11`: the members that do nothing leave each thread's store
for its load, and the prefetch's range of the other threads' words takes part in no race. -/
def storeFenceLoadFails : Array String :=
  checkWords "store, fence, prefetch, load" [8, 9, 10, 11]
    (runText storeFenceLoad 4 (fun b => [b]) 4)

/-- info: #[] -/
#guard_msgs in
#eval storeFenceLoadFails

/-- Kernel `@k` at the function attributes `attrs`, with `body` and the declarations `decls`. -/
def atAttrs (attrs body decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n" ++ body ++ "  ret void\n}\n" ++ decls ++
    "\nattributes #9 = { " ++ attrs ++ " }\n"

/-- The proxy fence on `.global` at `attrs`. -/
def fenceAt (attrs : String) : String :=
  atAttrs attrs "  call void @llvm.nvvm.fence.proxy.async.global()\n"
    "declare void @llvm.nvvm.fence.proxy.async.global() #0\nattributes #0 = { nounwind }"

/-- The bulk copy into `.shared::cta`, declared with no promises, at `attrs`. -/
def copyAt (attrs : String) : String :=
  atAttrs attrs "  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(\
      ptr addrspace(3) @s, ptr addrspace(3) @b, ptr addrspace(1) %0, i32 16, i32 0, i32 0, i64 0, \
      i1 false, i1 false, i32 0)\n"
    "@s = internal addrspace(3) global [16 x i8] undef, align 16\n\
      @b = internal addrspace(3) global [8 x i8] undef, align 8\n\
      declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3), \
      ptr addrspace(3), ptr addrspace(1), i32, i32, i32, i64, i1 immarg, i1 immarg, \
      i32 immarg range(i32 0, 6)) #0\n\
      attributes #0 = { nounwind }"

/-- The members' rows of the table of minimums (`Bulk.minTarget`), checked at the launch
(`Func.targetBad`, which finds a declaration's member in the groups of `Intrinsic.gatedBy` that
hold its name's key): the proxy fence at "sm_90" (PTX ISA version bound 7.8) and at "sm_80" with
"+ptx80" is refused; at "sm_90" with "+ptx80" it runs; the bulk copy into `.shared::cta` at
"sm_90" with "+ptx80" is refused for its PTX ISA version 8.6, before its call is reached. -/
def targets : List (String × String) :=
  [("fence sm_90", fenceAt "\"target-cpu\"=\"sm_90\""),
   ("fence sm_80 +ptx80", fenceAt "\"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx80\""),
   ("fence sm_90 +ptx80", fenceAt "\"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx80\""),
   ("copy sm_90 +ptx80", copyAt "\"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx80\"")]

/-- info: fence sm_90: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.fence.proxy.async.global in @k, whose PTX instruction requires PTX ISA version 8.0 or higher (PTX ISA 9.5 section 9.7.15.4, PTX ISA Notes), where the module's PTX ISA version is known to be at least 7.8 (the larger of its +ptxNN feature and the version that introduced its target, PTX ISA 9.5 section 11.1.2)"
fence sm_80 +ptx80: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.fence.proxy.async.global in @k, whose PTX instruction requires sm_90 or higher (PTX ISA 9.5 section 9.7.15.4, Target ISA Notes), where the module's target-cpu is sm_80"
fence sm_90 +ptx80: returns
copy sm_90 +ptx80: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.cp.async.bulk.global.to.shared.cta in @k, whose PTX instruction requires PTX ISA version 8.6 or higher (PTX ISA 9.5 section 9.7.10.28.4.1, PTX ISA Notes), where the module's PTX ISA version is known to be at least 8.0 (the larger of its +ptxNN feature and the version that introduced its target, PTX ISA 9.5 section 11.1.2)"
-/
#guard_msgs in
#eval do
  for (k, src) in targets do IO.println s!"{k}: {outcome src}"

end MojoProofTest.AsyncProxy
