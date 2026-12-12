import MojoProofTest.StartConsts

/-!
# A stored pointer's space, `atomicrmw` widths at the layout, constants at their types, zero-lane
types, declarations and reserved globals

Tests by evaluation, at build time (`#guard`), of runs of kernel text (`runText`, through the
importer), of the importer's check (`importMsg`), of the start of a function of a parsed module
that the importer's check does not see (`parsedFnMsg`), and of the start of hand-built functions
(`checkMsg`):
* a pointer stored at one address space reloads only at that space (`Layout.ptrBytes`,
  `Layout.ptrOf`, `Layout.ptrOf_ptrBytes`): `ptr addrspace(3) @g` stored to a slot and loaded as a
  generic `ptr`, then cast back to space 3, is unsupported at the load; loaded as
  `ptr addrspace(3)`, it is `@g`, and the word stored through it reads back;
* an `atomicrmw`'s width at the program's layout (`Func.rmwBad`): `xchg` of `<2 x ptr>` at
  `target datalayout = "e-p:48:64"` (96 bits) is refused at the start, and at import by its
  layout (`Target.layoutBad`: 48-bit pointers); at NVPTX's layout the import passes, and at
  `e-p:64:64` the start, which reads no layout, refuses it;
* a constant against its type at the start (`Func.constTypeBad`, the importer's `Value.typeBad`):
  the shuffle input `<1 x i32> <i32 7, i32 99>` is refused; `<1 x i32> <i32 7>` passes;
* a zero-lane vector type on a statement (`Func.stmtTyBad`, `Ty.noLanes`): the shuffle mask
  `<0 x i32>` is refused at the start;
* declarations against the registry at the start (`Func.declBad`): `declare i32
  @llvm.lifetime.start.p0(ptr)` and `declare i64 @llvm.ctlz.i32(i32, i1)` are refused; the
  well-typed lifetime marker passes and the slot it starts is live; the marker declared with a
  `byval(i32)` parameter is refused at the start and at import, called with `byval` or without
  it; declared without it and called with it, it is refused at the start by the call check's
  comparison of ABI attributes (`Func.callBad`);
* a global in the namespace `llvm.` (`Module.reservedBad`): `@llvm.used` is refused at the start;
* a declaration's linkage (`Module.declLinkBad`): `@g = internal addrspace(3) global i32` is refused
  at import and at the start; `@g = external addrspace(3) global [0 x i8]` passes both.
-/

namespace MojoProofTest.StartDecls

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartAttrs (checkMsg refuses kernI i32)
open MojoProofTest.CastSpace (spaceKernel faults)
open MojoProofTest.CallRegistry (markerKernel)
open MojoProofTest.SymStatic (parsedFnMsg)
open MojoProofTest.StartConsts (kernShuf xchgText)
open MojoProofTest.FootEdges (hasText)

/-- The importer's result on text `s`: `"ok"` or its reason. -/
def importMsg (s : String) : String :=
  match importBytes (Target.nvptx.layoutLine ++ s).toUTF8 with
  | .ok _ => "ok"
  | .error e => e

/-- A kernel storing `ptr addrspace(3) @g` to a slot, reading the slot back into `%q`, a pointer
of space 3, by the statements `load`, storing `5` through `%q`, then storing the word `@g` holds
to the buffer. -/
def spaceSlot (load : String) : String :=
  "@g = addrspace(3) global i32 undef, align 4\n" ++ spaceKernel
    ("  %s = alloca ptr addrspace(3), align 8\n\
      store ptr addrspace(3) @g, ptr %s, align 8\n" ++ load ++ "\
      store i32 5, ptr addrspace(3) %q, align 4\n\
      %w = load i32, ptr addrspace(3) @g, align 4\n\
      store i32 %w, ptr addrspace(1) %0, align 4\n")

-- Loaded as a generic pointer and cast to space 3: unsupported at the load (at 5f55a269 the run
-- stored 5 to `@g`). Loaded at space 3: the pointer `@g`.
#guard (faults "space 3 loaded as generic" "load of bytes that hold no value of the type"
  (runText (spaceSlot "  %p = load ptr, ptr %s, align 8\n\
    %q = addrspacecast ptr %p to ptr addrspace(3)\n") 1 (fun p => [p]) 1)).isEmpty
#guard (checkWords "space 3 loaded at space 3" [5] (runText
  (spaceSlot "  %q = load ptr addrspace(3), ptr %s, align 8\n") 1 (fun p => [p]) 1)).isEmpty

/-- `xchgText n` under `target datalayout = "<dl>"`. -/
def xchgAt (dl : String) (n : Nat) : String :=
  s!"target datalayout = \"{dl}\"\n" ++ xchgText n

-- `<2 x ptr>` at 48-bit pointers (LangRef, "'atomicrmw' Instruction": "the type of <value> must
-- be a type whose bit width is a power of two greater than or equal to eight"; 96 bits): refused
-- at the start, and at import by its layout, whose pointers the NVPTX backend has not
-- (`Target.layoutBad`); at NVPTX's layout, of 64-bit pointers (128 bits), the import passes.
#guard hasText (importMsg (xchgAt "e-p:48:64" 2)) "pointers of address space 0 of 48 bits"
#guard hasText (parsedFnMsg (xchgAt "e-p:48:64" 2) "k") "atomicrmw of an operand whose bit width"
#guard importMsg (xchgAt (MojoProof.LLVM.Target.nvptx.layouts.headD "") 2) == "ok"
#guard hasText (parsedFnMsg (xchgAt "e-p:64:64" 2) "k") "where the check reads no layout"

-- The shuffle input `<1 x i32> <i32 7, i32 99>` (LangRef, "Complex Constants": "the number and
-- types of elements must match those specified by the type"): refused at the start; the input
-- `<1 x i32> <i32 7>` passes.
#guard refuses (kernI i32 (.shufflevector (.mk (.vec 1 i32) (.vec [.mk i32 (.int 7),
    .mk i32 (.int 99)])) (.mk (.vec 1 i32) (.vec [.mk i32 (.int 8)]))
    (.mk (.vec 1 i32) (.vec [.mk i32 (.int 1)])))) "a vector constant of 2 elements"
#guard checkMsg (kernShuf (.vec 1 i32) (.vec [.mk i32 (.int 1)])) == "ok"

-- The empty mask `<0 x i32>` (LangRef, "Vector Type": "Vectors of size zero are not allowed"):
-- refused at the start.
#guard refuses (kernShuf (.vec 0 i32) (.vec [])) "a vector type LangRef (\"Vector Type\")"

/-- A kernel calling `@llvm.lifetime.start.p0` on a slot declared `<ret> (ptr)`, storing `4` to
the slot and the slot's word to the buffer. -/
def markerAs (ret : String) (call : String) : String :=
  spaceKernel ("  %a = alloca i32, align 4\n" ++ call ++ "\
      store i32 4, ptr %a, align 4\n\
      %w = load i32, ptr %a, align 4\n\
      store i32 %w, ptr addrspace(1) %0, align 4\n") ++
    s!"declare {ret} @llvm.lifetime.start.p0(ptr)\n"

-- Declared `i32 (ptr)`: refused at the start, and at import. Declared `void (ptr)`: the start
-- passes and the slot is live after the marker.
#guard hasText (parsedFnMsg (markerAs "i32" "  %t = call i32 @llvm.lifetime.start.p0(ptr %a)\n")
  "k") "unsupported intrinsic '@llvm.lifetime.start.p0'"
#guard hasText (importMsg (markerAs "i32" "  %t = call i32 @llvm.lifetime.start.p0(ptr %a)\n"))
  "unsupported intrinsic '@llvm.lifetime.start.p0'"
#guard parsedFnMsg (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr %a)\n") "k" == "ok"
#guard (checkWords "a started slot" [4] (runText
  (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr %a)\n") 1 (fun p => [p]) 1)).isEmpty

-- The marker declared with a `byval(i32)` parameter (LangRef, "Parameter Attributes", byval: "a
-- hidden copy of the pointee is made between the caller and the callee"), called with `byval` or
-- without it: refused at the start and at import by the declaration (`Func.declBad`; at the base
-- the start passed the call with `byval`). Declared without it and called with it (LangRef: "ABI
-- attributes must be specified both at the function declaration/definition and call-site"):
-- refused at the start by the call check's comparison over a declaration (`Func.callBad`).
#guard hasText (parsedFnMsg (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr byval(i32) \
  %a)\n" |>.replace "start.p0(ptr)" "start.p0(ptr byval(i32))") "k")
  "the declaration of '@llvm.lifetime.start.p0' has a parameter marked byval"
#guard hasText (importMsg (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr byval(i32) \
  %a)\n" |>.replace "start.p0(ptr)" "start.p0(ptr byval(i32))"))
  "the declaration of '@llvm.lifetime.start.p0' has a parameter marked byval"
#guard hasText (parsedFnMsg (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr %a)\n"
  |>.replace "start.p0(ptr)" "start.p0(ptr byval(i32))") "k") "has a parameter marked byval"
#guard hasText (parsedFnMsg
  (markerAs "void" "  call void @llvm.lifetime.start.p0(ptr byval(i32) %a)\n") "k")
  "has its argument 0 (from 0) with the ABI attributes byval(i32), and parameter 0 of \
    '@llvm.lifetime.start.p0' with none"

-- `ctlz` of an `i32` declared at `i64`: refused at the start.
#guard hasText (parsedFnMsg (spaceKernel "  %r = call i64 @llvm.ctlz.i32(i32 1, i1 false)\n" ++
  "declare i64 @llvm.ctlz.i32(i32, i1)\n") "k") "unsupported intrinsic '@llvm.ctlz.i32'"

-- `@llvm.used` (LangRef, "Intrinsic Global Variables"): refused at the start, and at import.
#guard hasText (parsedFnMsg ("@llvm.used = internal addrspace(3) global i32 undef, align 4\n" ++
  spaceKernel "") "k") "the global variable '@llvm.used'"
#guard hasText (importMsg ("@llvm.used = internal addrspace(3) global i32 undef, align 4\n" ++
  spaceKernel "")) "the global variable '@llvm.used'"

-- A declaration of `internal` linkage (LangRef, "Linkage Types": "It is illegal for a global
-- variable or function declaration to have any linkage type other than external or
-- extern_weak"): refused at import and at the start; an `external` one passes both.
#guard hasText (importMsg ("@g = internal addrspace(3) global i32, align 4\n" ++ spaceKernel ""))
  "has the linkage internal"
#guard hasText (parsedFnMsg ("@g = internal addrspace(3) global i32, align 4\n" ++ spaceKernel "")
  "k") "has the linkage internal"
#guard importMsg ("@g = external addrspace(3) global [0 x i8]\n" ++ spaceKernel "") == "ok"
#guard parsedFnMsg ("@g = external addrspace(3) global [0 x i8]\n" ++ spaceKernel "") "k" == "ok"

end MojoProofTest.StartDecls
