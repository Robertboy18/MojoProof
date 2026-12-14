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
* the launch limits of an amdgpu_kernel definition read by `Module.limitsBad`, which visits every
  kernel (`Func.kernel`): both `"nvvm.reqntid"` and `"nvvm.maxntid"` on the vector add's kernel.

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

/-- `Program.entry_body`'s statement before `amdgpu_kernel` kernels: the kernel definition named
`n` of a convention other than `amdgpu_kernel` is a `ptx_kernel` one with a block. -/
example {prog : Program} {n : String} {f : Func} (h : prog.entry n = some f)
    (ha : f.cconv ≠ some "amdgpu_kernel") : f.cconv = some "ptx_kernel" ∧ 0 < f.blocks.size := by
  refine ⟨?_, (Program.entry_body h).2⟩
  have hk := (Program.entry_body h).1
  simp only [Func.kernel, Bool.or_eq_true, beq_iff_eq] at hk
  exact hk.resolve_right ha

end MojoProofTest.TritonAmd
