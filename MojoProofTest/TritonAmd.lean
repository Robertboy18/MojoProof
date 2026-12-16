import MojoProof.LLVM.Import
import MojoProof.Sem.Grid
import MojoProofTest.Asm

/-!
# Tests of Triton's IR for AMD's gfx942 through the importer (tests/triton, the `_gfx942` files)

tests/triton/vadd_b128_gfx942.ll and iota_b128_gfx942.ll are what Triton 3.9.0 writes for gen.py's
vector add and iota with blocks of 128 at `GPUTarget("hip", "gfx942", 64)` (`python gen.py <outdir>
hip`, no GPU): kernels of the calling convention amdgpu_kernel with `inreg` parameters, the
triple `amdgpu9.42-amd-amdhsa` (`LLVM.Target.amdgpu`), the AMDGPU backend's layout, the module
flag "amdhsa_code_object_version" and the intrinsics `llvm.amdgcn.workitem.id.x`,
`llvm.amdgcn.readfirstlane.i32` and `llvm.amdgcn.workgroup.id.x`. Tested here:

* the importer refuses each file at `llvm.amdgcn.readfirstlane.i32`'s declaration, a wave of 64
  lanes where the semantics has warps of 32 (`Func.declBad`), the reason tests/triton/REFUSALS.tsv
  lists (which `#mojo_corpus` in MojoProofTest/Triton.lean checks);
* each file with the `readfirstlane` call read as its operand (`add i32 %t, 0`) and its
  declaration dropped imports, its kernel the amdgpu_kernel definition, its layout the AMDGPU
  one parsed (index widths, the non-integral spaces 7, 8 and 9, globals in space 1, `alloca` in
  space 5), `llvm.amdgcn.workitem.id.x` read as `%tid.x` and `llvm.amdgcn.workgroup.id.x` as
  `%ctaid.x` (`Intrinsic.amdName`);
* the refusals of a module of one target holding another's: a ptx_kernel definition or an
  `llvm.nvvm.` declaration in an AMDGPU module, an amdgpu_kernel definition or an
  `llvm.amdgcn.` declaration in an NVPTX one (`Module.foreignBad`); and of a pointer of space 7,
  whose index width is not its size and which the layout marks non-integral (`Module.spaceBad`);
* the refusals, in a module whose triple is not NVPTX's (`Module.offTargetBad`, which
  `Module.foreignBad` runs at the importer and `Func.targetBad` at the start), of an
  `addrspacecast`, as an instruction and as a constant (the semantics casts by PTX's windows), of
  the named metadata `!nvvm.annotations`, of the attributes `"nvvm.reqntid"` and `"nvvm.maxntid"`
  (NVPTX's launch limits), and of `"target-cpu"` and `"target-features"`; an NVPTX module's
  `addrspacecast` imports, and an NVPTX module, or one with no triple, holding a cast constant is
  not refused by `Module.offTargetBad`;
* the refusals, in the vector add's module, of an `addrspacecast` constant in a metadata node, at
  any depth, and of a pointer of space 7 in one (`Module.casts` and `Module.writtenTys` read the
  metadata's typed values, `Module.mdVals`); of `"nvvm.probe"` or `"target-cpu"` written on a
  parameter, the result or a call argument of an uncalled function (`Func.placedAttrs`); the parse
  errors of a string attribute after a function's parameters, where the parser reads one
  attribute group reference only; and, at the launch check (`Func.check`, through
  `Func.targetBad`), of a function `@k` holding an `addrspacecast`, given with the module whose own
  `@k` is `ret void` and passes;
* the launch limits of an amdgpu_kernel definition read by `Module.limitsBad`, which visits every
  kernel (`Func.kernel`): both `"nvvm.reqntid"` and `"nvvm.maxntid"` on the vector add's kernel;
* the start of a kernel at another target's calling convention (`Grid.start`, through
  `Func.check` and `Module.foreignConv`): a hand-built NVPTX program whose `@k` is
  amdgpu_kernel is refused, and the ptx_kernel one and an AMDGPU amdgpu_kernel one start
  (`startOf`);
* the check of an intrinsic declaration at its call (`Func.check` at `some i`) in a module whose
  triple is not NVPTX's: a declaration whose attribute group holds `"target-cpu"="sm_80"` is
  refused (`Module.offTargetAt`), and the gfx942 files' declarations pass;
* the importer's prefix rule (`Module.foreignDecl`) at the start and at the dispatch: a hand-built
  NVPTX program whose kernel calls `llvm.amdgcn.workitem.id.x`, read as `%tid.x`, is refused at
  the start (`startOf`, by `Func.declBad`: in an NVPTX module the AMDGPU name declares no member)
  and at the call's dispatch (`stepOf`, a thread started from the nvvm program's contexts, by
  `Func.declares`), the nvvm version starts and its dispatch
  gives the thread's `%tid.x`; the gfx942 files declare no other target's intrinsic, and the
  start's check of their kernels passes the rule and refuses them after it, at
  `"amdgpu-no-workitem-id-x"`;
* the AMDGPU attributes that say a function reads no workitem or workgroup ID (`amdNoIds`,
  `Attr.noIdBad`): with one of them, a kernel of a module that declares the intrinsic it names is
  refused at the start, and with the six removed from the vector add's group `#0` the kernel is
  refused later, at `mustprogress`; the gfx942 widths (`Target.wave`);
* the memset expansion's declarations (`MemCall.ofDecl`): the iota file with an uncalled
  `llvm.memset.p7.i64` declaration, a pointer of the non-integral space 7, is refused by
  `Module.spaceBad` (the declaration is not read as a member, so the expansion keeps it), and the
  same with a call;
* the readfirstlane reason (`Func.declBad`) at the whole name `llvm.amdgcn.readfirstlane.i32`
  only: at the start of a hand-built NVPTX program, `llvm.amdgcn.readfirstlane.i64` gets the
  reason of every other undeclared intrinsic;
* the check of a declaration at its call reads the declaration's own `"target-cpu"`
  (`Func.check`, `cpuWhy`): an NVPTX declaration of `%tid.x` at `"sm_999"` is refused, at
  `"sm_80"` it passes.

This module proves nothing; its one `example` is `Program.entry_body`'s statement before
amdgpu_kernel kernels, for a definition of another calling convention.
-/

namespace MojoProofTest.TritonAmd

open MojoProof.LLVM
open MojoProofTest.Asm (importText)

/-- The text of the file `name` of tests/triton. -/
def text (name : String) : IO String :=
  IO.FS.readFile ("tests/triton/" ++ name)

/-- Text `t` with its `readfirstlane` call (of register `r`) read as `add i32 r, 0` and its
declaration dropped. -/
def noRfl (t r : String) : String :=
  (t.replace s!"tail call i32 @llvm.amdgcn.readfirstlane.i32(i32 {r})" s!"add i32 {r}, 0").replace
    "declare i32 @llvm.amdgcn.readfirstlane.i32(i32) #2\n" ""

/--
info: vadd_b128_gfx942.ll: unsupported intrinsic '@llvm.amdgcn.readfirstlane.i32' (declared, not defined): it returns its operand's value at the lowest active lane of the wave (a convergent operation; gfx942's waves are of 64 lanes), where this library runs threads in warps of 32 lanes and has no wave of 64
iota_b128_gfx942.ll: unsupported intrinsic '@llvm.amdgcn.readfirstlane.i32' (declared, not defined): it returns its operand's value at the lowest active lane of the wave (a convergent operation; gfx942's waves are of 64 lanes), where this library runs threads in warps of 32 lanes and has no wave of 64
-/
#guard_msgs in
#eval show IO Unit from do
  for f in ["vadd_b128_gfx942.ll", "iota_b128_gfx942.ll"] do
    IO.println s!"{f}: {importText (← text f)}"

/--
info: vadd_b128_gfx942.ll: kernels [add_kernel], target AMDGPU, ids [(llvm.amdgcn.workitem.id.x, true), (llvm.amdgcn.workgroup.id.x, true)]
iota_b128_gfx942.ll: kernels [iota_kernel], target AMDGPU, ids [(llvm.amdgcn.workitem.id.x, true), (llvm.amdgcn.workgroup.id.x, true)]
layout: idx [(9, 32), (8, 48), (7, 32), (6, 32), (5, 32), (4, 64), (3, 32), (2, 32), (1, 64), (0, 64)], ni [7, 8, 9], G 1, A 5, S 32
-/
#guard_msgs in
#eval show IO Unit from do
  for (f, r) in [("vadd_b128_gfx942.ll", "%7"), ("iota_b128_gfx942.ll", "%5")] do
    match importBytes (noRfl (← text f) r).toUTF8 with
    | .error e => IO.println s!"{f}: {e}"
    | .ok P =>
      let ids := [("llvm.amdgcn.workitem.id.x", Intrinsic.sreg .tid .x),
        ("llvm.amdgcn.workgroup.id.x", Intrinsic.sreg .ctaid .x)].map fun (n, i) =>
          (n, (P.intrinsics.lookup n).any (· == i))
      IO.println s!"{f}: kernels {P.kernels}, target {(P.module.target?.map (·.name)).getD "-"}, \
        ids {ids}"
  match MojoProof.Sem.Layout.parse (Target.amdgpu.layouts.headD "") with
  | .error e => IO.println e
  | .ok l => IO.println s!"layout: idx {l.ptrIdxs}, ni {l.unstable}, G {l.globalSpace}, \
      A {l.allocaSpace}, S {l.stack}"

/-- The vector add's text with its `readfirstlane` call read as its operand (`noRfl`). -/
def vadd : IO String := do pure (noRfl (← text "vadd_b128_gfx942.ll") "%7")

/--
info: unsupported: '@add_kernel' has the calling convention ptx_kernel, one of another target than the module's, AMDGPU, whose definitions may have [amdgpu_kernel]
unsupported: the declaration of '@llvm.nvvm.read.ptx.sreg.tid.x', an intrinsic of the NVPTX target, in a module of the AMDGPU target
unsupported: the module has a pointer of address space 7, which the data layout marks non-integral (ni:), where LangRef ("Non-Integral Pointer Types") lets the representation of such pointers change in a target-specific way and this library reads every pointer as its address
unsupported: '@k' has the calling convention amdgpu_kernel, one of another target than the module's, NVPTX, whose definitions may have [ptx_kernel, ptx_device]
unsupported: the declaration of '@llvm.amdgcn.workitem.id.x', an intrinsic of the AMDGPU target, in a module of the NVPTX target
-/
#guard_msgs in
#eval show IO Unit from do
  let v ← vadd
  IO.println (importText (v.replace "define amdgpu_kernel" "define ptx_kernel"))
  IO.println (importText (v.replace "llvm.amdgcn.workitem.id.x" "llvm.nvvm.read.ptx.sreg.tid.x"))
  IO.println (importText (v.replace "ptr addrspace(1) inreg nofree readnone captures(none) %5"
    "ptr addrspace(7) inreg nofree readnone captures(none) %5"))
  let nv := Target.nvptx.layoutLine ++ "target triple = \"nvptx64-nvidia-cuda\"\n\n"
  IO.println (importText (nv ++ "define amdgpu_kernel void @k() {\n  ret void\n}\n"))
  IO.println (importText (nv ++ "declare i32 @llvm.amdgcn.workitem.id.x()\n\n" ++
    "define ptx_kernel void @k() {\n  %t = call i32 @llvm.amdgcn.workitem.id.x()\n  ret void\n}\n"))

/-- A global of space 1 whose initializer is the constant `addrspacecast (ptr addrspace(1) null to
ptr)`. -/
def castGlob : Global :=
  { name := "g", linkage := [], addrSpace := 1, isConst := true, ty := .ptr 0,
    init := some (.cast .addrspacecast ⟨.ptr 1, .null⟩ (.ptr 0)), align := none }

/-- The vector add's text with `s` added to its attribute group `#0`. -/
def withAttr (v s : String) : String :=
  v.replace "\"uniform-work-group-size\" }" s!"\"uniform-work-group-size\" {s} }"

/--
info: unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
unsupported: the named metadata !nvvm.annotations in a module whose triple is not NVPTX's: this library reads the nvvm. metadata (the NVVM annotations) as NVPTX's only
unsupported: the function attribute "nvvm.reqntid" of attribute group #0 in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
unsupported: the function attribute "nvvm.maxntid" of attribute group #0 in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
unsupported: the function attribute "target-cpu" of attribute group #0 in a module whose triple is not NVPTX's: this library reads target-cpu and target-features as NVPTX's (PTX targets and features) only
unsupported: the function attribute "target-features" of attribute group #0 in a module whose triple is not NVPTX's: this library reads target-cpu and target-features as NVPTX's (PTX targets and features) only
accepted
-/
#guard_msgs in
#eval show IO Unit from do
  let v ← vadd
  let st := "store <1 x float> %36, ptr addrspace(1) %33, align 4"
  IO.println (importText (v.replace st
    "%c = addrspacecast ptr addrspace(1) %33 to ptr\n  store <1 x float> %36, ptr %c, align 4"))
  IO.println (importText (v.replace st
    "store <1 x float> %36, ptr addrspacecast (ptr addrspace(1) null to ptr), align 4"))
  IO.println (importText (v ++
    "\n!nvvm.annotations = !{!2}\n!2 = !{ptr @add_kernel, !\"maxntidx\", i32 128}\n"))
  IO.println (importText (withAttr v "\"nvvm.reqntid\"=\"128\""))
  IO.println (importText (withAttr v "\"nvvm.maxntid\"=\"128\""))
  IO.println (importText (withAttr v "\"target-cpu\"=\"gfx942\""))
  IO.println (importText (withAttr v "\"target-features\"=\"+wavefrontsize64\""))
  let nv := Target.nvptx.layoutLine ++ "target triple = \"nvptx64-nvidia-cuda\"\n\n"
  IO.println (importText (nv ++ "define ptx_kernel void @k(ptr addrspace(1) %p) {\n" ++
    "  %q = addrspacecast ptr addrspace(1) %p to ptr\n  ret void\n}\n"))

/--
info: none
an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
the function attribute "nvvm.maxntid" of attribute group #0 in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
the named metadata !nvvm.annotations in a module whose triple is not NVPTX's: this library reads the nvvm. metadata (the NVVM annotations) as NVPTX's only
none
none
unsupported: @add_kernel has both launch limits, reqntid and maxntid (its !nvvm.annotations keys [], its attributes [nvvm.reqntid, nvvm.maxntid]), where PTX ISA 9.5 (section 11.5.3, .reqntid) says "The .reqntid directive cannot be used in conjunction with the .maxntid directive"
-/
#guard_msgs in
#eval show IO Unit from do
  match importBytes (← vadd).toUTF8 with
  | .error e => IO.println e
  | .ok P =>
    let md := P.module
    match md.funcs.find? (·.name == "add_kernel") with
    | none => IO.println "no add_kernel"
    | some fn =>
      let add (ys : List Attr) := md.attrGroups.map fun (g, xs) =>
        (g, if g == 0 then xs ++ ys else xs)
      let lim := { md with attrGroups := add [.str "nvvm.maxntid" "128"] }
      for m in [md, { md with globals := md.globals.push castGlob }, lim,
          { md with namedMD := md.namedMD.push ("nvvm.annotations", []) }] do
        IO.println ((fn.targetBad m).getD "none")
      let gs := md.globals.push castGlob
      let nvMd : Module := { md with triple := some "nvptx64-nvidia-cuda", globals := gs }
      IO.println (nvMd.offTargetBad.getD "none")
      let noMd : Module := { md with triple := none, globals := gs }
      IO.println (noMd.offTargetBad.getD "none")
      let both : List Attr := [.str "nvvm.reqntid" "128", .str "nvvm.maxntid" "128"]
      let two := { md with attrGroups := add both }
      IO.println ((two.limitsBad {}).getD "none")

/-- The text of an AMDGPU module, its layout and triple, with the definitions `defs` after. -/
def amdText (defs : String) : String :=
  Target.amdgpu.layoutLine ++ "target triple = \"amdgpu9.42-amd-amdhsa\"\n\n" ++ defs

/-- The vector add's text with the definitions `defs` after it. -/
def vaddWith (defs : String) : IO String := do pure ((← vadd) ++ "\n" ++ defs)

-- The refusals of what the vector add's module holds outside its functions' statements: an
-- `addrspacecast` constant in a metadata node, at the top and inside a node, a pointer of space
-- 7 in one, and both (the task's node); `"nvvm.probe"` and `"target-cpu"` written on a parameter
-- of an uncalled function, on its result, and on an argument of a call it makes
/--
info: unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
unsupported: the module has a pointer of address space 7, which the data layout marks non-integral (ni:), where LangRef ("Non-Integral Pointer Types") lets the representation of such pointers change in a target-specific way and this library reads every pointer as its address
unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
unsupported: the parameter attribute "nvvm.probe" of parameter 0 of @helper in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
unsupported: the result attribute "nvvm.probe" of the result of @helper in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
unsupported: the argument attribute "nvvm.probe" of an argument of a call in @helper in a module whose triple is not NVPTX's: this library reads the nvvm. attributes (the launch limits) as NVPTX's only
unsupported: the parameter attribute "target-cpu" of parameter 0 of @helper in a module whose triple is not NVPTX's: this library reads target-cpu and target-features as NVPTX's (PTX targets and features) only
accepted
-/
#guard_msgs in
#eval show IO Unit from do
  let note (n : String) : IO String := vaddWith s!"!note = !\{!900}\n!900 = !\{{n}}\n"
  IO.println (importText (← note "ptr addrspacecast (ptr addrspace(1) null to ptr)"))
  IO.println (importText (← note "!{ptr addrspacecast (ptr addrspace(1) null to ptr)}"))
  IO.println (importText (← note "ptr addrspace(7) null"))
  IO.println (importText
    (← note "ptr addrspacecast (ptr addrspace(1) null to ptr), ptr addrspace(7) null"))
  let helper (a r c : String) : IO String := vaddWith (s!"define {r}void @helper(ptr {a}%p) " ++
    "{\n  call void @g(ptr " ++ c ++ "%p)\n  ret void\n}\n\n" ++
    "define void @g(ptr %p) {\n  ret void\n}\n")
  IO.println (importText (← helper "\"nvvm.probe\" " "" ""))
  IO.println (importText (← helper "" "\"nvvm.probe\" " ""))
  IO.println (importText (← helper "" "" "\"nvvm.probe\" "))
  IO.println (importText (← helper "\"target-cpu\"=\"gfx942\" " "" ""))
  IO.println (importText (← helper "" "" ""))

-- A function's attributes after its parameters are read as one attribute group reference
-- (`#0`) only: a string attribute written there, in a definition or a declaration, is a parse
-- error, so the attribute groups and the places above are every attribute the importer keeps
/--
info: line 73: expected '{', found '"nvvm.probe"'
line 73: unsupported top-level entity '"nvvm.probe"'
-/
#guard_msgs in
#eval show IO Unit from do
  IO.println (importText
    (← vaddWith "define void @helper(ptr %p) \"nvvm.probe\" {\n  ret void\n}\n"))
  IO.println (importText (← vaddWith "declare void @helper(ptr) \"nvvm.probe\"\n"))

-- The check of a function at its launch (`Func.check`, `Func.targetBad`) reads the body it is
-- given: in the module of the AMDGPU kernel `@k`, whose body is `ret void`, a function `@k` whose
-- body holds an `addrspacecast` is refused, and the module's own `@k` passes
/--
info: unsupported: an addrspacecast in a module whose triple is not NVPTX's: the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 section 6.4.1.1)
ok
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  let k := "define amdgpu_kernel void @k() {\n"
  let cast := "  %q = addrspacecast ptr addrspace(1) null to ptr\n"
  match importBytes (amdText (k ++ "  ret void\n}\n")).toUTF8,
      parse (amdText (k ++ cast ++ "  ret void\n}\n")).toUTF8 with
  | .ok P, .ok m =>
    for fn in m.funcs.toList ++ P.module.funcs.toList do
      IO.println (match fn.check P.module with
        | .ok () => "ok"
        | .error (.unsupported e) => s!"unsupported: {e}"
        | .error _ => "another fault")
  | .error e, _ | _, .error e => IO.println e

/-- The start (`Grid.start`) of program `P`'s kernel `@k` on one thread, with no argument, on the
empty memory, with address choices and oracle 0: "starts", or the reason of its unsupported
fault. -/
def startOf (P : Program) : String :=
  match MojoProof.Sem.Grid.start P { (default : Func) with name := "k" }
      { grid := fun _ => 1, block := fun _ => 1 } [] {} (fun _ => 0) (fun _ _ => 0) with
  | .ok _ => "starts"
  | .error (.unsupported e) => s!"unsupported: {e}"
  | .error _ => "another fault"

-- A kernel starts only at its own target's calling convention (`Func.check`, by
-- `Module.foreignConv`): a program built by hand from the NVPTX module whose `@k` is
-- amdgpu_kernel (parsed, since the importer refuses it) is refused at the start; the same
-- module with ptx_kernel, imported, starts; the AMDGPU module with amdgpu_kernel starts
/--
info: unsupported: '@k' has the calling convention amdgpu_kernel, one of another target than the module's, NVPTX, whose definitions may have [ptx_kernel, ptx_device]
starts
starts
-/
#guard_msgs in
#eval show IO Unit from do
  let nv := Target.nvptx.layoutLine ++ "target triple = \"nvptx64-nvidia-cuda\"\n\n"
  let k (c : String) := s!"define {c} void @k() " ++ "{\n  ret void\n}\n"
  match parse (nv ++ k "amdgpu_kernel").toUTF8, importBytes (nv ++ k "ptx_kernel").toUTF8,
      importBytes (amdText (k "amdgpu_kernel")).toUTF8 with
  | .ok m, .ok P, .ok Q =>
    IO.println (startOf { P with module := m })
    IO.println (startOf P)
    IO.println (startOf Q)
  | _, _, _ => IO.println "no module"

-- The check of an intrinsic declaration at its call (`Func.check` at `some i`) runs the
-- off-target check (`Module.offTargetAt`): in an AMDGPU module whose declaration
-- `@llvm.amdgcn.workitem.id.x` names the group `#0 = { "target-cpu"="sm_80" }`, its check as
-- `%tid.x` is refused; each declaration of the two gfx942 files (read by `noRfl`, imported)
-- passes its check as the member the program gives its name
/--
info: llvm.amdgcn.workitem.id.x: unsupported: the function attribute "target-cpu" of attribute group #0 in a module whose triple is not NVPTX's: this library reads target-cpu and target-features as NVPTX's (PTX targets and features) only
vadd_b128_gfx942.ll llvm.amdgcn.workitem.id.x: ok
vadd_b128_gfx942.ll llvm.amdgcn.workgroup.id.x: ok
iota_b128_gfx942.ll llvm.amdgcn.workitem.id.x: ok
iota_b128_gfx942.ll llvm.amdgcn.workgroup.id.x: ok
-/
#guard_msgs in
#eval show IO Unit from do
  let res (r : Except MojoProof.Sem.Fault Unit) : String := match r with
    | .ok () => "ok"
    | .error (.unsupported e) => s!"unsupported: {e}"
    | .error _ => "another fault"
  let t := amdText ("declare i32 @llvm.amdgcn.workitem.id.x() #0\n\n" ++
    "define amdgpu_kernel void @k() {\n  %t = call i32 @llvm.amdgcn.workitem.id.x()\n" ++
    "  ret void\n}\n\nattributes #0 = { \"target-cpu\"=\"sm_80\" }\n")
  match parse t.toUTF8 with
  | .error e => IO.println e
  | .ok m =>
    for fn in m.funcs.toList.filter (·.blocks.isEmpty) do
      IO.println s!"{fn.name}: {res (fn.check m (some (.sreg .tid .x)))}"
  for (f, r) in [("vadd_b128_gfx942.ll", "%7"), ("iota_b128_gfx942.ll", "%5")] do
    match importBytes (noRfl (← text f) r).toUTF8 with
    | .error e => IO.println s!"{f}: {e}"
    | .ok P =>
      for fn in P.module.funcs.toList.filter (·.blocks.isEmpty) do
        IO.println s!"{f} {fn.name}: {res (fn.check P.module (P.intrinsics.lookup fn.name))}"

/-- The NVPTX module whose ptx_kernel `@k` sets `%t` by a call of the declaration `@g`, an
`i32` with no parameters. -/
def nvCall (g : String) : String :=
  Target.nvptx.layoutLine ++ "target triple = \"nvptx64-nvidia-cuda\"\n\n" ++
    s!"declare i32 @{g}()\n\n" ++ "define ptx_kernel void @k() {\n" ++
    s!"  %t = call i32 @{g}()\n" ++ "  ret void\n}\n"

/-- The first step (`Sem.step`) of thread 3 of a block of 4 at the kernel `@k` of program `Q`,
in the contexts and memory of the start of program `P`'s `@k` on that block: the word of the
register its first statement sets, or the reason of its unsupported fault. -/
def stepOf (P Q : Program) : String :=
  let L : MojoProof.Sem.Launch := { grid := fun _ => 1, block := fun | .x => 4 | _ => 1 }
  match MojoProof.Sem.Grid.start P { (default : Func) with name := "k" } L [] {} (fun _ => 0)
      (fun _ _ => 0), Q.module.funcs.find? (·.name == "k") with
  | .ok (g, ctx), some k =>
    match MojoProof.Sem.Thread.start k [] >>= fun t =>
        MojoProof.Sem.step { ctx 3 with prog := Q } t g.mem with
    | .ok (.next t _) =>
      let r := (k.blocks[0]?.bind (·.stmts[0]?)).bind (·.res)
      match (t.frames.head?.bind fun f => r.bind f.regs).bind (·.word?) with
      | some w => s!"%t = {w}"
      | none => "no word"
    | .ok _ => "another step"
    | .error (.unsupported e) => s!"unsupported: {e}"
    | .error _ => "another fault"
  | .error _, _ => "no start"
  | _, none => "no @k"

-- The importer's prefix rule (`Module.foreignDecl`) at the start and at the dispatch: the program
-- `B` built by hand from the NVPTX module whose `@k` calls `@llvm.amdgcn.workitem.id.x` (parsed,
-- since the importer refuses it, with that name read as `%tid.x`) is refused at the start
-- (`Grid.start`, through `Func.check` and `Func.declBad`: in an NVPTX module the AMDGPU name
-- declares no member), at the dispatch of the call (`Sem.step`, through `Func.check` at the
-- declaration and its member, `Func.declares`) and by the check of the declaration at that
-- member; the same module with `@llvm.nvvm.read.ptx.sreg.tid.x`,
-- imported, starts, and its dispatch at thread 3 sets `%t` to its `%tid.x`, 3; the two gfx942
-- files (read by `noRfl`, imported) declare no intrinsic of another target, and the start's check
-- of each kernel passes the rule and refuses the kernel later, at its attribute
-- `"amdgpu-no-workitem-id-x"` (`Attr.noIdBad`: the module declares `llvm.amdgcn.workitem.id.x`)
/--
info: unsupported: unsupported intrinsic '@llvm.amdgcn.workitem.id.x' (declared, not defined)
unsupported: declaration @llvm.amdgcn.workitem.id.x read as an intrinsic whose LLVM name or signature is not its own (Func.declares)
unsupported: declaration @llvm.amdgcn.workitem.id.x read as an intrinsic whose LLVM name or signature is not its own (Func.declares)
starts
%t = 3
vadd_b128_gfx942.ll: no foreign declaration
vadd_b128_gfx942.ll add_kernel: unsupported: function attribute amdgpu-no-workitem-id-x in a module that declares @llvm.amdgcn.workitem.id.x: a call of @llvm.amdgcn.workitem.id.x under it is undefined behavior, where this library reads the ID (AMDGPUUsage, docs revision 373d1cb2, section "LLVM IR Attributes", the row of "amdgpu-no-workitem-id-x": "Indicates the function does not depend on the value of the llvm.amdgcn.workitem.id.x intrinsic. If a function is marked with this attribute, or reached through a call site marked with this attribute, and that intrinsic is called, the behavior of the program is undefined.") (@add_kernel)
iota_b128_gfx942.ll: no foreign declaration
iota_b128_gfx942.ll iota_kernel: unsupported: function attribute amdgpu-no-workitem-id-x in a module that declares @llvm.amdgcn.workitem.id.x: a call of @llvm.amdgcn.workitem.id.x under it is undefined behavior, where this library reads the ID (AMDGPUUsage, docs revision 373d1cb2, section "LLVM IR Attributes", the row of "amdgpu-no-workitem-id-x": "Indicates the function does not depend on the value of the llvm.amdgcn.workitem.id.x intrinsic. If a function is marked with this attribute, or reached through a call site marked with this attribute, and that intrinsic is called, the behavior of the program is undefined.") (@iota_kernel)
-/
#guard_msgs in
#eval show IO Unit from do
  let res (r : Except MojoProof.Sem.Fault Unit) : String := match r with
    | .ok () => "ok"
    | .error (.unsupported e) => s!"unsupported: {e}"
    | .error _ => "another fault"
  let amd := "llvm.amdgcn.workitem.id.x"
  match parse (nvCall amd).toUTF8, importBytes (nvCall "llvm.nvvm.read.ptx.sreg.tid.x").toUTF8 with
  | .ok m, .ok P =>
    let B : Program := { P with module := m, intrinsics := [(amd, .sreg .tid .x)] }
    IO.println (startOf B)
    IO.println (stepOf P B)
    for fn in m.funcs.toList.filter (·.blocks.isEmpty) do
      IO.println (res (fn.check m (some (.sreg .tid .x))))
    IO.println (startOf P)
    IO.println (stepOf P P)
  | _, _ => IO.println "no module"
  for (f, r) in [("vadd_b128_gfx942.ll", "%7"), ("iota_b128_gfx942.ll", "%5")] do
    match importBytes (noRfl (← text f) r).toUTF8 with
    | .error e => IO.println s!"{f}: {e}"
    | .ok P =>
      let r := (P.module.funcs.toList.findSome? P.module.foreignDecl).getD "no foreign declaration"
      IO.println s!"{f}: {r}"
      for fn in P.module.funcs.toList.filter (!·.blocks.isEmpty) do
        IO.println s!"{f} {fn.name}: {res (fn.check P.module)}"

-- The check of a declaration at its call reads the declaration's own `"target-cpu"`: in an NVPTX
-- module, `@llvm.nvvm.read.ptx.sreg.tid.x` whose group gives `"target-cpu"="sm_999"` (no target
-- of PTX's list) is refused by its check as `%tid.x`, and the same declaration at `"sm_80"` passes
/--
info: unsupported: target-cpu "sm_999" of @llvm.nvvm.read.ptx.sreg.tid.x, which names no target of the .target list of PTX ISA 9.5 section 11.1.2 (this library reads the sm_ names only, not their compute_ synonyms)
ok
-/
#guard_msgs in
#eval show IO Unit from do
  let res (r : Except MojoProof.Sem.Fault Unit) : String := match r with
    | .ok () => "ok"
    | .error (.unsupported e) => s!"unsupported: {e}"
    | .error _ => "another fault"
  for cpu in ["sm_999", "sm_80"] do
    match parse (Target.nvptx.layoutLine ++ "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x() #0\n" ++
        s!"attributes #0 = \{ nounwind \"target-cpu\"=\"{cpu}\" }\n").toUTF8 with
    | .error e => IO.println e
    | .ok m =>
      for fn in m.funcs.toList do
        IO.println (res (fn.check m (some (.sreg .tid .x))))

-- The ID attributes (`Attr.noIdBad`): the six of `amdNoIds`, x first; the vector add with the
-- six attributes removed from its group `#0` (read by `noRfl`) is refused at the start later, at
-- `mustprogress`; a function with `"amdgpu-no-workgroup-id-y"` passes the rule in a module that
-- declares only `llvm.amdgcn.workitem.id.x`, and is refused in one that declares
-- `llvm.amdgcn.workgroup.id.y`; the widths of the two targets
/--
info: [(amdgpu-no-workitem-id-x, llvm.amdgcn.workitem.id.x), (amdgpu-no-workgroup-id-x, llvm.amdgcn.workgroup.id.x), (amdgpu-no-workitem-id-y, llvm.amdgcn.workitem.id.y), (amdgpu-no-workgroup-id-y, llvm.amdgcn.workgroup.id.y), (amdgpu-no-workitem-id-z, llvm.amdgcn.workitem.id.z), (amdgpu-no-workgroup-id-z, llvm.amdgcn.workgroup.id.z)]
add_kernel: unsupported: function attribute mustprogress
none
function attribute amdgpu-no-workgroup-id-y in a module that declares @llvm.amdgcn.workgroup.id.y: a call of @llvm.amdgcn.workgroup.id.y under it is undefined behavior, where this library reads the ID (AMDGPUUsage, docs revision 373d1cb2, section "LLVM IR Attributes", the row of "amdgpu-no-workitem-id-x": "Indicates the function does not depend on the value of the llvm.amdgcn.workitem.id.x intrinsic. If a function is marked with this attribute, or reached through a call site marked with this attribute, and that intrinsic is called, the behavior of the program is undefined."; the row of "amdgpu-no-workgroup-id-y": "The same as amdgpu-no-workitem-id-x, except for the llvm.amdgcn.workgroup.id.y intrinsic.")
waves 32 64
-/
#guard_msgs in
#eval show IO Unit from do
  IO.println s!"{MojoProof.Sem.amdNoIds}"
  let v ← vadd
  let ids := ["x", "y", "z"].flatMap fun d =>
    ["workitem", "workgroup"].map fun k => s!" \"amdgpu-no-{k}-id-{d}\""
  match importBytes (ids.foldl (fun t a => t.replace a "") v).toUTF8 with
  | .error e => IO.println e
  | .ok P =>
    for fn in P.module.funcs.toList.filter (!·.blocks.isEmpty) do
      let r := match fn.check P.module with
        | .ok () => "ok"
        | .error (.unsupported e) => s!"unsupported: {e}"
        | .error _ => "another fault"
      IO.println s!"{fn.name}: {r}"
  let a : List Attr := [.str "amdgpu-no-workgroup-id-y" ""]
  IO.println ((Attr.noIdBad ["llvm.amdgcn.workitem.id.x", "k"] a).getD "none")
  IO.println ((Attr.noIdBad ["llvm.amdgcn.workgroup.id.y", "k"] a).getD "none")
  IO.println s!"waves {Target.nvptx.wave} {Target.amdgpu.wave}"

/-- The iota file with its `readfirstlane` call read as its operand (`noRfl`) and the declaration
`declare void @llvm.memset.p7.i64(ptr addrspace(7), i8, i64, i1 immarg)` added, with a call of
it on `ptr addrspace(7) null` before the kernel's `ret` when `call` holds. -/
def iotaMemset (call : Bool) : IO String := do
  let t := noRfl (← text "iota_b128_gfx942.ll") "%5"
  let t := if call then t.replace "  ret void\n}" ("  call void @llvm.memset.p7.i64(ptr " ++
    "addrspace(7) null, i8 0, i64 4, i1 false)\n  ret void\n}") else t
  pure (t ++ "\ndeclare void @llvm.memset.p7.i64(ptr addrspace(7), i8, i64, i1 immarg)\n")

-- A memset declaration of a pointer of space 7 (non-integral at the AMDGPU layout) is no member
-- `MemCall.ofDecl` reads, so `Module.expandMem` keeps it and the importer refuses its pointer
-- (`Module.spaceBad`), uncalled and called; the iota file without it imports
/--
info: accepted
members read: 0
unsupported: the module has a pointer of address space 7, which the data layout marks non-integral (ni:), where LangRef ("Non-Integral Pointer Types") lets the representation of such pointers change in a target-specific way and this library reads every pointer as its address
unsupported: the module has a pointer of address space 7, which the data layout marks non-integral (ni:), where LangRef ("Non-Integral Pointer Types") lets the representation of such pointers change in a target-specific way and this library reads every pointer as its address
-/
#guard_msgs in
#eval show IO Unit from do
  IO.println (importText (noRfl (← text "iota_b128_gfx942.ll") "%5"))
  match parse (← iotaMemset false).toUTF8 with
  | .error e => IO.println e
  | .ok m => IO.println s!"members read: {(m.funcs.toList.filterMap (MemCall.ofDecl m)).length}"
  IO.println (importText (← iotaMemset false))
  IO.println (importText (← iotaMemset true))

-- The readfirstlane reason is the whole name's (`Func.declBad`): at the start of a program built
-- by hand from an NVPTX module, `llvm.amdgcn.readfirstlane.i64` is refused as every other
-- intrinsic no member declares, and `llvm.amdgcn.readfirstlane.i32` with the wave's reason
/--
info: unsupported: unsupported intrinsic '@llvm.amdgcn.readfirstlane.i64' (declared, not defined)
unsupported: unsupported intrinsic '@llvm.amdgcn.readfirstlane.i32' (declared, not defined): it returns its operand's value at the lowest active lane of the wave (a convergent operation; gfx942's waves are of 64 lanes), where this library runs threads in warps of 32 lanes and has no wave of 64
-/
#guard_msgs in
#eval show IO Unit from do
  for g in ["llvm.amdgcn.readfirstlane.i64", "llvm.amdgcn.readfirstlane.i32"] do
    match parse (nvCall g).toUTF8, importBytes (nvCall "llvm.nvvm.read.ptx.sreg.tid.x").toUTF8 with
    | .ok m, .ok P => IO.println (startOf { P with module := m, intrinsics := [] })
    | _, _ => IO.println "no module"

/-- `Program.entry_body`'s statement before `amdgpu_kernel` kernels: the kernel definition named
`n` of a convention other than `amdgpu_kernel` is a `ptx_kernel` one with a block. -/
example {prog : Program} {n : String} {f : Func} (h : prog.entry n = some f)
    (ha : f.cconv ≠ some "amdgpu_kernel") : f.cconv = some "ptx_kernel" ∧ 0 < f.blocks.size := by
  refine ⟨?_, (Program.entry_body h).2⟩
  have hk := (Program.entry_body h).1
  simp only [Func.kernel, Bool.or_eq_true, beq_iff_eq] at hk
  exact hk.resolve_right ha

end MojoProofTest.TritonAmd
