import MojoProofTest.Modelled

/-!
# The PTX fences of `PtxFence`

`tcgen05.fence::before_thread_sync`, `tcgen05.fence::after_thread_sync` (PTX ISA 9.5,
§9.7.18.11.1) and `fence.release.sync_restrict::shared::cta.cluster` (§9.7.15.4), each a step that
does nothing (docs/TRUST.md, T47 and T48).

* The importer's table: each NVVM name with the signature `void ()` is its member of `PtxFence`
  (`Intrinsic.ofDecl`); a fence with a parameter or a result is refused. The inline templates are
  `CvtAsm.fence`'s, read as those intrinsics (`CvtAsm.intrinsic`).
* The target rows (`Intrinsic.minTarget`): the two `tcgen05` fences need sm_100a or sm_101a from
  PTX ISA 8.6, sm_110a from 9.0, and the sm_10x and sm_11x family targets from 8.8; the release
  fence needs sm_90 and PTX ISA 8.6.
* Runs on one thread (`MojoProofTest.Modelled.outcome`): each fence as inline PTX, the way Mojo
  writes it, and as its intrinsic, returns at a target that has it; a target without it is
  refused at the start with the row's message; a template with a clobber (`~{memory}`) is not
  read as the fence and is refused. At sm_100f with `+ptx86` the `tcgen05` fence returns: the
  module's PTX ISA version is at least 8.8, the version that introduced sm_100f.
-/

namespace MojoProofTest.PtxFence

open MojoProof MojoProof.LLVM MojoProof.Sem

/-! ### The table -/

#guard PtxFence.all.all fun f =>
  (Intrinsic.ptxFence f).name.any fun n => Intrinsic.ofDecl n .void [] == some (.ptxFence f)
#guard Intrinsic.ofDecl "llvm.nvvm.tcgen05.fence.after.thread.sync" .void [.int 32] == none
#guard Intrinsic.ofDecl "llvm.nvvm.tcgen05.fence.after.thread.sync" (.int 32) [] == none
#guard PtxFence.all.all fun f => (CvtAsm.fence f).intrinsic == .ptxFence f
#guard PtxFence.all.all fun f => CvtAsm.all.contains (.fence f)

/--
info: MojoProof.LLVM.PtxFence.tcBefore: llvm.nvvm.tcgen05.fence.before.thread.sync, sm_100, PTX ISA 86, §9.7.18.11.1, only [(sm_100a, 86), (sm_101a, 86), (sm_110a, 90), (sm_100f, 88), (sm_103f, 88), (sm_107f, 88), (sm_103a, 88), (sm_107a, 88), (sm_101f, 88), (sm_110f, 90)]
MojoProof.LLVM.PtxFence.tcAfter: llvm.nvvm.tcgen05.fence.after.thread.sync, sm_100, PTX ISA 86, §9.7.18.11.1, only [(sm_100a, 86), (sm_101a, 86), (sm_110a, 90), (sm_100f, 88), (sm_103f, 88), (sm_107f, 88), (sm_103a, 88), (sm_107a, 88), (sm_101f, 88), (sm_110f, 90)]
MojoProof.LLVM.PtxFence.releaseCta: llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster, sm_90, PTX ISA 86, §9.7.15.4, only []
-/
#guard_msgs in
#eval do
  for f in PtxFence.all do
    match (Intrinsic.ptxFence f).minTarget with
    | some r => IO.println s!"{reprStr f}: {(Intrinsic.ptxFence f).name.getD ""}, sm_{r.sm}, \
        PTX ISA {r.ptx}, §{r.sec}, only {r.only}"
    | none => IO.println s!"{reprStr f}: no row"

/-! ### Runs -/

/-- Kernel `@k` of one buffer argument whose entry block is the lines `body`, then `ret void`, then
`decls`, at the `"target-cpu"` `cpu` and the `"target-features"` `feat`. -/
def at' (cpu feat body : String) (decls : String := "") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n" ++ body ++ "  ret void\n}\n" ++ decls ++
    s!"\nattributes #9 = \{ \"target-cpu\"=\"{cpu}\" \"target-features\"=\"{feat}\" }\n"

/-- The inline call of template `t` with constraint string `c`. -/
def asmLine (t c : String) : String := s!"  call void asm sideeffect \"{t}\", \"{c}\"()\n"

/-- The call of the fence's intrinsic and its declaration. -/
def callOf (f : PtxFence) : String × String :=
  let n := (Intrinsic.ptxFence f).name.getD ""
  (s!"  call void @{n}()\n", s!"declare void @{n}()\n")

/--
info: after, inline, sm_100a +ptx88: returns
before, inline, sm_100a +ptx86: returns
after, inline, sm_100f +ptx88: returns
after, inline, sm_100f +ptx86: returns
after, inline, sm_90a +ptx88: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.tcgen05.fence.after.thread.sync in @k, whose PTX instruction requires sm_100 or higher (PTX ISA 9.5 section 9.7.18.11.1, Target ISA Notes), where the module's target-cpu is sm_90a"
after, inline, sm_100 +ptx88: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.tcgen05.fence.after.thread.sync in @k, whose PTX instruction requires one of the targets sm_100a from PTX ISA version 8.6, sm_101a from PTX ISA version 8.6, sm_110a from PTX ISA version 9.0, sm_100f from PTX ISA version 8.8, sm_103f from PTX ISA version 8.8, sm_107f from PTX ISA version 8.8, sm_103a from PTX ISA version 8.8, sm_107a from PTX ISA version 8.8, sm_101f from PTX ISA version 8.8, sm_110f from PTX ISA version 9.0 (PTX ISA 9.5 section 9.7.18.11.1, Target ISA Notes), where the module's target-cpu is sm_100 and the module's PTX ISA version is known to be at least 8.8 (the larger of its +ptxNN feature and the version that introduced its target, PTX ISA 9.5 section 11.1.2)"
after, inline with ~{memory}, sm_100a +ptx88: not started: unsupported inline asm "tcgen05.fence::after_thread_sync;", "~{memory}" in '@k'
after, intrinsic, sm_100a +ptx88: returns
release, inline, sm_90 +ptx86: returns
release, inline, sm_100a +ptx88: returns
release, inline, sm_90 +ptx81: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster in @k, whose PTX instruction requires PTX ISA version 8.6 or higher (PTX ISA 9.5 section 9.7.15.4, PTX ISA Notes), where the module's PTX ISA version is known to be at least 8.1 (the larger of its +ptxNN feature and the version that introduced its target, PTX ISA 9.5 section 11.1.2)"
release, inline, sm_80 +ptx86: not started: MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster in @k, whose PTX instruction requires sm_90 or higher (PTX ISA 9.5 section 9.7.15.4, Target ISA Notes), where the module's target-cpu is sm_80"
release, intrinsic, sm_90 +ptx86: returns
all three, inline, sm_100a +ptx88: returns
-/
#guard_msgs in
#eval do
  let tc := (CvtAsm.fence .tcAfter).text.1
  let tb := (CvtAsm.fence .tcBefore).text.1
  let rel := (CvtAsm.fence .releaseCta).text.1
  let rows : List (String × String) :=
    [("after, inline, sm_100a +ptx88", at' "sm_100a" "+ptx88" (asmLine tc "")),
     ("before, inline, sm_100a +ptx86", at' "sm_100a" "+ptx86" (asmLine tb "")),
     ("after, inline, sm_100f +ptx88", at' "sm_100f" "+ptx88" (asmLine tc "")),
     ("after, inline, sm_100f +ptx86", at' "sm_100f" "+ptx86" (asmLine tc "")),
     ("after, inline, sm_90a +ptx88", at' "sm_90a" "+ptx88" (asmLine tc "")),
     ("after, inline, sm_100 +ptx88", at' "sm_100" "+ptx88" (asmLine tc "")),
     ("after, inline with ~{memory}, sm_100a +ptx88",
       at' "sm_100a" "+ptx88" (asmLine tc "~{memory}")),
     ("after, intrinsic, sm_100a +ptx88",
       at' "sm_100a" "+ptx88" (callOf .tcAfter).1 (callOf .tcAfter).2),
     ("release, inline, sm_90 +ptx86", at' "sm_90" "+ptx86" (asmLine rel "")),
     ("release, inline, sm_100a +ptx88", at' "sm_100a" "+ptx88" (asmLine rel "")),
     ("release, inline, sm_90 +ptx81", at' "sm_90" "+ptx81" (asmLine rel "")),
     ("release, inline, sm_80 +ptx86", at' "sm_80" "+ptx86" (asmLine rel "")),
     ("release, intrinsic, sm_90 +ptx86",
       at' "sm_90" "+ptx86" (callOf .releaseCta).1 (callOf .releaseCta).2),
     ("all three, inline, sm_100a +ptx88",
       at' "sm_100a" "+ptx88" (asmLine tb "" ++ asmLine rel "" ++ asmLine tc ""))]
  for (k, src) in rows do
    IO.println s!"{k}: {Modelled.outcome src}"

end MojoProofTest.PtxFence
