import MojoProof.LLVM.Import
import MojoProofTest.Eval
import MojoProofTest.Redux

/-!
# The named barriers, the cluster barrier and `elect.sync`: the importer's reading

Two kernels of the breadth sweep that the importer refused at a barrier declaration (sweep.tsv,
round 17): sm100_conv2d_k1x5_fprop (`llvm.nvvm.barrier.cta.arrive.aligned.count`) and
grouped_matmul_sm100 (`llvm.nvvm.barrier.cluster.arrive.aligned`), both in tests/sweep/483e1348/,
which also declare `llvm.nvvm.barrier.cta.sync.aligned.count` and `llvm.nvvm.elect.sync`, and the
second `llvm.nvvm.barrier.cluster.wait.aligned`. For each, every declaration whose name holds
`barrier` (not `mbarrier`) or `elect` is read as its intrinsic (`Intrinsic.ofDecl`): the block
barrier, a member of `MojoProof.LLVM.Bar`, or `WarpOp.elect`; and the importer's refusal names no
barrier and no `elect.sync` intrinsic: the first kernel now stops at a construct of another class
(inline `tcgen05.ld` assembly, past the `tcgen05` fences of `MojoProof.LLVM.PtxFence`), the
second, past `llvm.assume` (MojoProof/Sem/Pure.lean), at an inline assembly block of `elect.sync`,
whose refusal names it. A run that reaches a barrier of
`Bar` or `elect.sync` stops with the grid's fault (`MojoProof.Sem.Grid.fire`,
`MojoProof.Sem.barFault`, `MojoProof.Sem.warpRes`; MojoProofTest/Modelled.lean runs one of `Bar`).

After the sweep files, the grid's faults at each form, on one block of 64 threads (two warps) at
the target sm_90 with `+ptx81`, the whole messages checked: the block barrier
(`barrier.cta.sync.aligned.all`) runs to the end; at `barrier.cta.sync.aligned.count` and
`.sync.count` the thread count of the block is unsupported, as are 32 and 96, and 48 (not a
multiple of the warp size), a barrier number of 16 and a `poison` count are undefined behavior;
at `barrier.cta.arrive.aligned.count` the count 64 is unsupported and the count 0 undefined
behavior; both cluster barriers on a cluster of one block, and `elect.sync` with the full member
mask, are unsupported.
-/

namespace MojoProofTest.Barrier

open MojoProof MojoProof.LLVM

/-- The sweep files of this test, in tests/sweep/483e1348/. -/
def files : List String :=
  ["test_conv2d_sm100_sm100_conv2d_k1x5_fprop_bfloat16_5b822579.nvptx.ll",
   "test_grouped_matmul_sm100_token_tile_grouped_matmul_sm100_bfloat16_bfloat16_bfloat16_em4096_2ca4479e.nvptx.ll"]

/-- What the importer reads of the barriers in sweep file `f`: each declaration whose name holds
`barrier` (but not `mbarrier`, MojoProofTest/Mbarrier.lean) or `elect`, with the intrinsic
`Intrinsic.ofDecl` gives it, and whether the importer's refusal of the file, if any, names a
barrier or `elect.sync`. -/
def report (f : String) : IO Unit := do
  let bytes ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
  match parse bytes with
  | .error e => IO.println s!"{f}: parse error {e}"
  | .ok m =>
    IO.println f
    for d in m.funcs.toList.filter fun d =>
        d.blocks.isEmpty && !Redux.has d.name "mbarrier" &&
          (Redux.has d.name "barrier" || Redux.has d.name "elect") do
      let i := Intrinsic.ofDecl d.name d.ret (d.params.map (·.ty))
      IO.println s!"  {d.name}: {repr i}"
    match importBytes bytes with
    | .ok _ => IO.println "  imported"
    | .error e =>
      let named := Redux.has e "barrier" || Redux.has e "elect"
      IO.println s!"  refusal names a barrier or elect.sync: {named}"

/--
info: test_conv2d_sm100_sm100_conv2d_k1x5_fprop_bfloat16_5b822579.nvptx.ll
  llvm.nvvm.barrier.cta.sync.aligned.all: some (MojoProof.LLVM.Intrinsic.barrier)
  llvm.nvvm.barrier.cta.arrive.aligned.count: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.arrive true))
  llvm.nvvm.elect.sync: some (MojoProof.LLVM.Intrinsic.warp (MojoProof.LLVM.WarpOp.elect))
  llvm.nvvm.barrier.cta.sync.aligned.count: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.sync true))
  refusal names a barrier or elect.sync: false
test_grouped_matmul_sm100_token_tile_grouped_matmul_sm100_bfloat16_bfloat16_bfloat16_em4096_2ca4479e.nvptx.ll
  llvm.nvvm.barrier.cluster.arrive.aligned: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.clusterArrive false true))
  llvm.nvvm.barrier.cluster.wait.aligned: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.clusterWait true))
  llvm.nvvm.barrier.cta.arrive.aligned.count: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.arrive true))
  llvm.nvvm.barrier.cta.sync.aligned.count: some (MojoProof.LLVM.Intrinsic.bar (MojoProof.LLVM.Bar.sync true))
  llvm.nvvm.elect.sync: some (MojoProof.LLVM.Intrinsic.warp (MojoProof.LLVM.WarpOp.elect))
  refusal names a barrier or elect.sync: true
-/
#guard_msgs in
#eval do
  for f in files do report f

open MojoProof.Sem

/-- Kernel `@k` of one buffer argument at sm_90 with `+ptx81`, whose body is the line `call`,
declaring the intrinsic by `decl`, which is `convergent`. -/
def barKernel (call decl : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n  " ++ call ++ "\n  ret void\n}\n" ++
    decl ++ " #0\nattributes #0 = { convergent nocallback nounwind }\n" ++
    "attributes #9 = { \"target-cpu\"=\"sm_90\" \"target-features\"=\"+ptx81\" }\n"

/-- What the grid evaluator does with kernel text `src` on one block of 64 threads with the
buffer as its argument, at most 10 phases of 1000 steps per thread. -/
def outcome (src : String) : String :=
  match startText src 64 (fun b => [b]) with
  | .error e => s!"not started: {e}"
  | .ok (_, L, _, g, ctx) =>
    match g.run L ctx 1000 10 with
    | .ok _ => "returns"
    | .error (.ub m) => s!"undefined behavior: {m}"
    | .error (.abort m) => s!"aborts: {m}"
    | .error (.unsupported m) => s!"unsupported: {m}"

/-- The count form's declaration, `.aligned` when `a`. -/
def countDecl (kind : String) (a : Bool) : String :=
  s!"declare void @llvm.nvvm.barrier.cta.{kind}{if a then ".aligned" else ""}.count(i32, i32)"

/-- The forms run, each with its call line and declaration. -/
def forms : List (String × String × String) :=
  [("sync.aligned.all 0", "call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)",
      "declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32)"),
   ("sync.aligned.count 0, 64",
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 0, i32 64)", countDecl "sync" true),
   ("sync.count 3, 64", "call void @llvm.nvvm.barrier.cta.sync.count(i32 3, i32 64)",
      countDecl "sync" false),
   ("sync.aligned.count 0, 32",
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 0, i32 32)", countDecl "sync" true),
   ("sync.aligned.count 0, 96",
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 0, i32 96)", countDecl "sync" true),
   ("sync.count 0, 48", "call void @llvm.nvvm.barrier.cta.sync.count(i32 0, i32 48)",
      countDecl "sync" false),
   ("sync.aligned.count 16, 64",
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 16, i32 64)", countDecl "sync" true),
   ("sync.aligned.count 0, poison",
      "call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 0, i32 poison)",
      countDecl "sync" true),
   ("arrive.aligned.count 1, 64",
      "call void @llvm.nvvm.barrier.cta.arrive.aligned.count(i32 1, i32 64)",
      countDecl "arrive" true),
   ("arrive.count 1, 0", "call void @llvm.nvvm.barrier.cta.arrive.count(i32 1, i32 0)",
      countDecl "arrive" false),
   ("cluster.arrive.aligned", "call void @llvm.nvvm.barrier.cluster.arrive.aligned()",
      "declare void @llvm.nvvm.barrier.cluster.arrive.aligned()"),
   ("cluster.wait.aligned", "call void @llvm.nvvm.barrier.cluster.wait.aligned()",
      "declare void @llvm.nvvm.barrier.cluster.wait.aligned()"),
   ("elect.sync -1", "%e = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)",
      "declare { i32, i1 } @llvm.nvvm.elect.sync(i32)")]

/--
info: sync.aligned.all 0: returns
sync.aligned.count 0, 64: unsupported: barrier.cta.sync with a thread count in a grid (the grid
holds no barrier's arrival count, which an arrive at the same barrier also counts)
sync.count 3, 64: unsupported: barrier.cta.sync with a thread count in a grid (the grid holds no
barrier's arrival count, which an arrive at the same barrier also counts)
sync.aligned.count 0, 32: unsupported: barrier with thread count 32 in a block whose thread count
is 64 (the grid does not name the warps that take part)
sync.aligned.count 0, 96: unsupported: barrier with thread count 96 in a block whose thread count
is 64 (the grid does not name the warps that take part)
sync.count 0, 48: undefined behavior: barrier thread count not a multiple of the warp size
sync.aligned.count 16, 64: undefined behavior: barrier number outside 0-15
sync.aligned.count 0, poison: undefined behavior: barrier thread count not defined
arrive.aligned.count 1, 64: unsupported: barrier.cta.arrive in a grid (the grid holds no
barrier's arrival count)
arrive.count 1, 0: undefined behavior: barrier.cta.arrive with thread count 0
cluster.arrive.aligned: unsupported: cluster barrier in a grid (the grid holds no cluster's
arrivals)
cluster.wait.aligned: unsupported: cluster barrier in a grid (the grid holds no cluster's
arrivals)
elect.sync -1: unsupported: elect.sync in a grid (this library does not choose the elected lane)
-/
#guard_msgs in
#eval do
  for (k, call, decl) in forms do IO.println s!"{k}: {outcome (barKernel call decl)}"

end MojoProofTest.Barrier
