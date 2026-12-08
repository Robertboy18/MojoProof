import MojoProofTest.StartAttrs
import MojoProofTest.CallRegistry
import MojoProofTest.SymStatic
import MojoProofTest.FootEdges

/-!
# Constants, masks, payload types, `llvm.` definitions, `atomicrmw` widths and forged entries

Tests by evaluation, at build time (`#guard`, `#guard_msgs`), of the start of hand-built
functions (`Func.check` against their own module, `checkMsg`), of the start of a function of a
parsed module that the importer's check does not see (`parsedFnMsg`), and of runs of kernel text
(`runText`, through the importer):
* a cast constant at an operand is one the cast instruction's rule admits (`Func.constBad`,
  `Value.constWhy`, by `castWhy`): `store i32 trunc (i8 1 to i32), ptr %0` is refused at the
  start, `store i8 trunc (i32 1 to i8), ptr %0` passes;
* a mask of `shufflevector` is a vector of `i32` constants, `poison` or `undef`, one per lane of
  its type, each below twice the inputs' lane count (`Value.maskBad`, shared by the start's
  `Value.constMask` and the importer's `maskWhy`): the type `<1 x i32>` with the payload `<i8 1>`
  is refused at the start, and so is the payload `<i32 0, i32 1>` at that type; the mask
  `<1 x i32> <i32 1>` of `<1 x i32> <i32 7>` and `<1 x i32> <i32 8>` passes, and the run stores
  8; `shuffleV` with a mask word of 8 bits is unsupported;
* a vector type's elements are integers, floats or pointers at every depth of a type (`Ty.noLanes`,
  LangRef "Vector Type": "elementtype may be any integer, floating-point, pointer type"):
  `ptr byval(<1 x [1 x i32]>)` and a parameter of type `<1 x [1 x i32]>` are refused at the start
  and the type is refused by the parser; `ptr byval(<1 x i32>)` and `ptr byval([1 x <1 x i32>])`
  pass;
* a defined function named in the namespace `llvm.` (`Func.reservedBad`; LangRef, "Intrinsic
  Functions": "you cannot define the body of intrinsic functions"): a kernel calling a defined
  `@llvm.lifetime.start.p0` on an `alloca` and storing to it is refused at the start of the kernel
  and at import; with the marker declared, the start passes;
* `atomicrmw xchg` of `<3 x ptr>`, whose width is three pointers, is refused at the start and at
  import (`Ty.rmwWide`); of `<2 x ptr>` the import passes and the start refuses it (it reads no
  layout, so a pointer has no width there);
* `call nnan float @f(float noundef poison)` of the defined `@f`, with and without an entry naming
  `@f` as `llvm.nvvm.rsqrt.approx.ftz.f` in the program's intrinsics: the same fault, the
  fast-math flag on a call of no float intrinsic, before the argument's `noundef` is applied; and
  `Func.floatCall` of a `maxnum` declaration with its entry, true, and false when the declaration
  has a calling convention `Func.check` refuses, though `Func.declares` accepts the entry.
-/

namespace MojoProofTest.StartConsts

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartAttrs (kern kernI checkMsg refuses i32 f32)
open MojoProofTest.CastSpace (spaceKernel faults)
open MojoProofTest.CallRegistry (markerKernel)
open MojoProofTest.SymStatic (parsedFnMsg)
open MojoProofTest.FootEdges (hasText)

/-- The kernel `define ptx_kernel void @k(ptr %0)` whose block stores `v`, of type `t`, to `%0`. -/
def kernStore (t : Ty) (v : Value) : Func :=
  { kernI (.ptr 0) (.alloca i32 none none) with
    blocks := #[⟨2, #[⟨none, .store false (.mk t v) (.mk (.ptr 0) (.loc 0)) none, []⟩],
      .ret none⟩] }

-- A cast constant `castWhy` refuses, `trunc (i8 1 to i32)` (LangRef, "'trunc .. to'
-- Instruction": "The bit size of the value must be larger than the bit size of the destination
-- type"), as a stored value: refused at the start; `trunc (i32 1 to i8)` passes.
#guard refuses (kernStore i32 (.cast .trunc (.mk (.int 8) (.int 1)) i32))
  "unsupported: a cast constant: trunc of an operand written at type i8 to type i32"
#guard checkMsg (kernStore (.int 8) (.cast .trunc (.mk i32 (.int 1)) (.int 8))) == "ok"

/-- The kernel of `kernI i32` running `shufflevector <1 x i32> <i32 7>, <1 x i32> <i32 8>,
<tm> <mask>`. -/
def kernShuf (tm : Ty) (mask : Value) : Func :=
  kernI i32 (.shufflevector (.mk (.vec 1 i32) (.vec [.mk i32 (.int 7)]))
    (.mk (.vec 1 i32) (.vec [.mk i32 (.int 8)])) (.mk tm mask))

-- The mask type `<1 x i32>` with the payload `<i8 1>`, and with the payload `<i32 0, i32 1>` of
-- two elements: refused at the start; the mask `<1 x i32> <i32 1>` passes.
#guard [kernShuf (.vec 1 i32) (.vec [.mk (.int 8) (.int 1)]),
    kernShuf (.vec 1 i32) (.vec [.mk i32 (.int 0), .mk i32 (.int 1)])].all
  (refuses · "unsupported: shufflevector with a mask that is no constant vector of i32")
#guard checkMsg (kernShuf (.vec 1 i32) (.vec [.mk i32 (.int 1)])) == "ok"

-- The shuffle of `<i32 7>` and `<i32 8>` by the mask `<i32 1>`, run: lane 1 of the two inputs,
-- 8. A mask word of 8 bits is unsupported by `shuffleV` itself.
#guard (checkWords "shuffle" [8] (runText (spaceKernel
    "  %v = shufflevector <1 x i32> <i32 7>, <1 x i32> <i32 8>, <1 x i32> <i32 1>\n\
      %e = extractelement <1 x i32> %v, i32 0\n\
      store i32 %e, ptr addrspace(1) %0, align 4\n") 1 (fun p => [p]) 1)).isEmpty
#guard shuffleV (.vec 1 i32) (.vec [.bits 32 7]) (.vec [.bits 32 8]) (.vec [.bits 8 1]) matches
  .error (.unsupported "shufflevector mask element of a width other than 32")
#guard match shuffleV (.vec 1 i32) (.vec [.bits 32 7]) (.vec [.bits 32 8]) (.vec [.bits 32 1]) with
  | .ok (.vec [v]) => v.word? == some 8
  | _ => false

-- A type attribute's payload and a parameter's type holding a vector of arrays: refused at the
-- start, and the type by the parser; vectors of `i32` at any depth pass.
#guard refuses (kern [⟨.ptr 0, [.ty "byval" (.vec 1 (.arr 1 i32))], some 0⟩])
  "unsupported: @k has its parameter at position 0 (from 0) with a type attribute whose type \
    holds a vector of no elements or of elements that are no integers, floats or pointers"
#guard refuses (kern [⟨.vec 1 (.arr 1 i32), [], some 0⟩])
  "unsupported: @k has its parameter at position 0 (from 0) of a type holding a vector of no \
    elements or of elements that are no integers, floats or pointers"
#guard hasText (parsedFnMsg "define ptx_kernel void @k(<1 x [1 x i32]> %0) {\n  ret void\n}\n"
  "k")
  "unsupported vector type"
#guard [kern [⟨.ptr 0, [.ty "byval" (.vec 1 i32)], some 0⟩],
  kern [⟨.ptr 0, [.ty "byval" (.arr 1 (.vec 1 i32))], some 0⟩]].all (checkMsg · == "ok")

/-- A kernel calling `@llvm.lifetime.start.p0` on an `alloca` and storing to it, with `decls`
after it. -/
def markerCall (decls : String) : String :=
  spaceKernel "  %a = alloca i32, align 4\n\
    call void @llvm.lifetime.start.p0(ptr %a)\n\
    store i32 1, ptr %a, align 4\n" ++ decls

/-- The marker defined, with one block returning. -/
def definedMarker : String :=
  markerCall "define void @llvm.lifetime.start.p0(ptr %p) {\n  ret void\n}\n"

-- The marker defined: the start of the kernel and the import refuse the module, naming it; the
-- marker declared: the start passes.
#guard hasText (parsedFnMsg definedMarker "k")
  "unsupported: not well formed: a definition of '@llvm.lifetime.start.p0', a name in the \
    namespace 'llvm.'"
#guard (faults "the marker defined" "a definition of '@llvm.lifetime.start.p0'"
  (runText definedMarker 1 (fun p => [p]) 1)).isEmpty
#guard parsedFnMsg (markerKernel "  %a = alloca i32, align 4\n\
    call void @llvm.lifetime.start.p0(ptr %a)\n\
    store i32 1, ptr %a, align 4\n") "k" == "ok"

/-- `atomicrmw xchg` on the kernel's `ptr %0` of the vector `<n x ptr> zeroinitializer`, at the
alignment of `n` 8-byte pointers rounded up to a power of two. -/
def xchgPtrs (n : Nat) : Func :=
  kernI (.ptr 0) (.atomicrmw false .xchg (.mk (.ptr 0) (.loc 0)) (.mk (.vec n (.ptr 0)) .zero)
    none .seqCst (some (8 * n.nextPowerOfTwo)))

/-- The text of `xchgPtrs n` on the buffer. -/
def xchgText (n : Nat) : String :=
  spaceKernel s!"  %r = atomicrmw xchg ptr addrspace(1) %0, <{n} x ptr> zeroinitializer \
    seq_cst, align {8 * n.nextPowerOfTwo}\n"

-- Three pointers (LangRef, "'atomicrmw' Instruction": "the type of <value> must be a type whose
-- bit width is a power of two greater than or equal to eight"; three 64-bit pointers are 192
-- bits): refused at the start and at import. Two: refused at the start too, which reads no
-- layout and so no pointer's width (execution runs an `atomicrmw` of integers only).
#guard refuses (xchgPtrs 3)
  "unsupported: atomicrmw of an operand whose bit width is no power of two of at least 8"
#guard (faults "xchg of three pointers" "atomicrmw of an operand whose bit width is no power of two"
  (runText (xchgText 3) 1 (fun p => [p]) 1)).isEmpty
#guard refuses (xchgPtrs 2) "where the check reads no layout"
#guard (faults "xchg of two pointers" "atomicrmw of an operand whose bit width is no power of two"
  (runText (xchgText 2) 1 (fun p => [p]) 1)).isEmpty

/-- The defined function `@f`, returning `2.0`, and a kernel storing the result of
`call nnan float @f(float noundef poison)` to the buffer. -/
def callPoison : String :=
  "define float @f(float %x) {\n  ret float 2.000000e+00\n}\n" ++ spaceKernel
    "  %r = call nnan float @f(float noundef poison)\n\
      store float %r, ptr addrspace(1) %0, align 4\n"

-- With the forged entry and without it: the same fault.
#guard (faults "nnan, forged entry" "fast-math flags on a call other than nnan/ninf on a float \
    intrinsic" (runText callPoison 1 (fun p => [p]) 1
    (edit := fun P => { P with intrinsics := ("f", .rsqrtApprox) :: P.intrinsics }))).isEmpty
#guard (faults "nnan, no entry" "fast-math flags on a call other than nnan/ninf on a float \
    intrinsic" (runText callPoison 1 (fun p => [p]) 1)).isEmpty

-- An entry is read for a declaration only after `Func.check` accepts it (`Func.floatCall`):
-- `declare float @llvm.maxnum.f32(float, float)` with its entry is a float intrinsic's callee;
-- with the calling convention `ptx_device`, which `Func.convBad` refuses on a declaration, it is
-- not, though `Func.declares` accepts the entry.
#guard match parse "declare float @llvm.maxnum.f32(float, float)\n".toUTF8 with
  | .ok m => m.funcs.toList.head?.any fun d =>
    let i := Intrinsic.fminmax true (.fp .float)
    let r := [("llvm.maxnum.f32", i)]
    let d' := { d with cconv := some "ptx_device" }
    d.floatCall m r d.name && d'.declares i && !d'.floatCall m r d'.name
  | .error _ => false

end MojoProofTest.StartConsts
