import MojoProofTest.AlignedRelease
import MojoProofTest.StartDecls

/-!
# `fence`, `llvm.memset` and `llvm.memcpy`, by evaluation

Every run is `runText` (MojoProofTest/Eval.lean: `importBytes`, `Grid.start`, `Grid.run`, one
block, a buffer of 64 bytes of address space 1 as `%0`), checking the words the kernel leaves in
the buffer or its fault.

* `fence` (LangRef, "'fence' Instruction"; `exec`, MojoProof/Sem/Thread.lean) at the four
  orderings LangRef allows and at system, `"device"` and `"block"` scope changes nothing: the
  kernel stores 3, fences, stores 4 at the next word, and leaves `3, 4`. The parser refuses
  `fence monotonic` with LangRef's sentence, and the printer writes each fence back as read.
* `memset` (`Func.expandMem`, MojoProof/LLVM/ExpandMem.lean) through a pointer of space 1 with an
  `i64` length, then through the generic pointer with an `i32` length and a register byte:
  `0, 0x07070707, 0x07070707, 0`. A length of 0 through poison does nothing (LangRef: "If <len>
  is 0, it is no-op"), and the kernel stores 5.
* `memcpy` of 4 bytes from word 0 to word 2, with a register length: `0x01020304, 0,
  0x01020304, 0`; of overlapping ranges and of one range onto itself: undefined behavior (the
  `unreachable` the expansion branches to), and so is a copy whose destination's or source's end
  wraps past 2^64 (a buffer at the generic address 2^64 - 16, 2 bytes from byte 14 to byte 15, or
  from byte 15 to byte 14: ranges sharing byte 15, which the comparison of the ends alone misses),
  where a copy of 4 bytes in a buffer ending at 2^64 - 1 copies; of a
  register length of 0 between the same pointers: nothing (the expansion computes no address at a
  length of 0), and of a constant length of 0 from `ptr null` to `ptr undef` (the call left out),
  the kernel stores 5. An AMDGPU `memcpy` between pointers of space 1 imports at a constant
  length of 0 and is refused at a length of 4, by its `addrspacecast`. A `memcpy` that is its
  function's only memory intrinsic, in the entry block (`cpyOnly`), imports and copies: the
  expansion's block of `unreachable` comes after the loop, and the entry block stays first.
* An `i8` length of 130 (`memset8`, the byte `0x82`, negative as a signed `i8`) sets 130 bytes:
  the length is `zext` to the loop's `i64` counter, so byte 129 of the `alloca` holds 7.
* Refused, with the reason: a volatile `memset`, a call with a fast-math flag; a declaration with
  a promise the loop does not keep (`memory(none)`), with `noalias` on the byte operand (an
  attribute LLVM allows on pointers only), with an `i16` byte operand, or with a linkage keyword
  (`internal`) is no member `MemCall.ofDecl` reads, and stays: `Module.check` refuses the first
  two as an unsupported intrinsic, the source module's type check (`Module.sourceBad`) the `i16`
  one, called with an `i8`, and the well-formedness check the linkage (LangRef's sentence), the
  whole messages checked. A declaration `MemCall.ofDecl` reads whose destination is
  marked `writeonly` twice (`twiceDecl`), called or not, and one whose parameter has a name index
  the function's table lacks (`namelessParam`, built by hand) or whose header names the group
  number 2^32 (`bigGroup`, built by hand) are refused by the expansion, with the reasons
  `Module.check` gives (`Module.memDeclBad`).
-/

namespace MojoProofTest.MemFence

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.AlignedRelease (one)
open MojoProofTest.StartDecls (importMsg)

/-- The declarations of `memset` and `memcpy` as Mojo's compiler writes them (the sweep's files),
with the group of each. -/
def memDecls : String :=
  "declare void @llvm.memset.p1.i64(ptr addrspace(1) writeonly captures(none), i8, i64, \
    i1 immarg) #0\n\
  declare void @llvm.memset.p0.i32(ptr writeonly captures(none), i8, i32, i1 immarg) #0\n\
  declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg) #0\n\
  declare void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) noalias writeonly captures(none), \
    ptr addrspace(1) noalias readonly captures(none), i64, i1 immarg) #1\n\
  attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: write) }\n\
  attributes #1 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n"

/-- A kernel of body `body` (ending in `ret void`) with the declarations `memDecls`. -/
def kernel (body : String) : String :=
  s!"define ptx_kernel void @k(ptr addrspace(1) %0) \{\n{body}  ret void\n}\n" ++ memDecls

/-- Four fences between two stores. -/
def fenceKernel : String :=
  kernel "  store i32 3, ptr addrspace(1) %0, align 4\n\
    fence syncscope(\"device\") release\n\
    fence acquire\n\
    fence syncscope(\"block\") acq_rel\n\
    fence seq_cst\n\
    %p = getelementptr inbounds i32, ptr addrspace(1) %0, i64 1\n\
    store i32 4, ptr addrspace(1) %p, align 4\n"

/-- Zero 16 bytes, then set bytes 4 to 11 to 7 through the generic pointer. -/
def memsetKernel : String :=
  kernel "  call void @llvm.memset.p1.i64(ptr addrspace(1) %0, i8 0, i64 16, i1 false)\n\
    %g = addrspacecast ptr addrspace(1) %0 to ptr\n\
    %q = getelementptr i8, ptr %g, i64 4\n\
    %v = add i8 3, 4\n\
    call void @llvm.memset.p0.i32(ptr %q, i8 %v, i32 8, i1 false)\n"

/-- Zero 16 bytes, store `0x01020304` at word 0, then copy `n` bytes from byte `src` to byte
`dst`. -/
def memcpyKernel (dst src n : Nat) : String :=
  kernel s!"  call void @llvm.memset.p1.i64(ptr addrspace(1) %0, i8 0, i64 16, i1 false)\n\
    store i32 16909060, ptr addrspace(1) %0, align 4\n\
    %d = getelementptr i8, ptr addrspace(1) %0, i64 {dst}\n\
    %s = getelementptr i8, ptr addrspace(1) %0, i64 {src}\n\
    %n = add i64 {n}, 0\n\
    call void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) %d, ptr addrspace(1) %s, i64 %n, \
      i1 false)\n"

/-- The statement `call`, then the store of 5 at word 0. -/
def zeroKernel (call : String) : String :=
  kernel s!"  {call}\n  store i32 5, ptr addrspace(1) %0, align 4\n"

/-- A kernel that sets the 130 bytes of an `alloca` to 7 by `llvm.memset.p0.i8` with the `i8`
length 130 (`-126` as LLVM writes it), then stores byte 129, `zext` to `i32`, at word 0. -/
def memset8 : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    %a = alloca [130 x i8], align 4\n\
    call void @llvm.memset.p0.i8(ptr %a, i8 7, i8 -126, i1 false)\n\
    %q = getelementptr i8, ptr %a, i64 129\n\
    %b = load i8, ptr %q, align 1\n\
    %w = zext i8 %b to i32\n\
    store i32 %w, ptr addrspace(1) %0, align 4\n\
    ret void\n}\n\
  declare void @llvm.memset.p0.i8(ptr writeonly captures(none), i8, i8, i1 immarg) #0\n\
  attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: write) }\n"

/-- A kernel whose one memory intrinsic, in its entry block, is a `memcpy` of 4 bytes from word 2
to word 0, after the store of `0x01020304` at word 2. -/
def cpyOnly : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    %s = getelementptr i8, ptr addrspace(1) %0, i64 8\n\
    store i32 16909060, ptr addrspace(1) %s, align 4\n\
    call void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) %0, ptr addrspace(1) %s, i64 4, \
      i1 false)\n\
    ret void\n}\n\
  declare void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) noalias writeonly captures(none), \
    ptr addrspace(1) noalias readonly captures(none), i64, i1 immarg) #1\n\
  attributes #1 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n"

/-- A kernel of one `memset` of 4 bytes through `%0`, with the declaration `decl` of
`@llvm.memset.p1.i64` in attribute group `#0`. -/
def withDecl (decl : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    call void @llvm.memset.p1.i64(ptr addrspace(1) %0, i8 0, i64 4, i1 false)\n  ret void\n}\n" ++
  decl ++ "\nattributes #0 = { nocallback nofree nosync nounwind willreturn \
    memory(argmem: write) }\n"

/-- A kernel that stores 5 at word 0 after `call` (none when empty), with the declaration
`decl` and no other. -/
def declKernel (decl call : String) : String :=
  s!"define ptx_kernel void @k(ptr addrspace(1) %0) \{\n{call}  store i32 5, ptr addrspace(1) \
    %0, align 4\n  ret void\n}\n{decl}\n"

/-- The declaration of `@llvm.memcpy.p0.p0.i64` with its group `#1`, as Mojo's compiler writes
it. -/
def cpyDecl : String :=
  "declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly captures(none), \
    ptr noalias readonly captures(none), i64, i1 immarg) #1\n\
  attributes #1 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }"

/-- A `memset` declaration whose destination is marked `writeonly` twice, which `MemCall.ofDecl`
reads (each attribute alone is one `MemCall.attrsOk` admits). -/
def twiceDecl : String :=
  "declare void @llvm.memset.p0.i64(ptr writeonly writeonly, i8, i64, i1 immarg)"

/-- The import of `withDecl`'s module with the declaration of a plain `memset` (`MemCall.ofDecl`
reads it) whose destination parameter is given the name index 0 and whose name table is emptied,
a module the parser does not make: `"ok"` or the importer's message (`importBytes`'s steps after
the parse, `Module.expand` then `Module.check`). -/
def namelessParam : String :=
  match parse (Target.nvptx.layoutLine ++ withDecl "declare void @llvm.memset.p1.i64(ptr \
      addrspace(1) writeonly captures(none), i8, i64, i1 immarg) #0").toUTF8 with
  | .error e => e
  | .ok m =>
    let funcs := m.funcs.map fun f => if f.name != "llvm.memset.p1.i64" then f else
      { f with names := #[], params := match f.params with
        | p :: ps => { p with name := some 0 } :: ps
        | [] => [] }
    match ({ m with funcs } : Module).expand >>= (·.check "") with
    | .ok _ => "ok"
    | .error e => e

/-- The import of the module of `declKernel` with the plain declaration of `@llvm.memset.p0.i64`
(`MemCall.ofDecl` reads it) and no call, its header given the attribute group number `2 ^ 32`, a
module the parser does not make: `"ok"` or the importer's message. -/
def bigGroup : String :=
  match parse (Target.nvptx.layoutLine ++ declKernel "declare void @llvm.memset.p0.i64(ptr, i8, \
      i64, i1 immarg)" "").toUTF8 with
  | .error e => e
  | .ok m =>
    let funcs := m.funcs.map fun f => if f.name != "llvm.memset.p0.i64" then f else
      { f with group := some (2 ^ 32) }
    match ({ m with funcs } : Module).expand >>= (·.check "") with
    | .ok _ => "ok"
    | .error e => e

/-- An AMDGPU kernel that copies `len` bytes (the `i64` operand's text) from byte 8 of `%0` to
byte 0 by `llvm.memcpy.p1.p1.i64`: `"ok"` or the importer's message. -/
def amdCpy (len : String) : String :=
  match importBytes (Target.amdgpu.layoutLine ++ "target triple = \"amdgpu9.42-amd-amdhsa\"\n\
      define amdgpu_kernel void @k(ptr addrspace(1) %0) {\n\
      %s = getelementptr i8, ptr addrspace(1) %0, i64 8\n\
      call void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) %0, ptr addrspace(1) %s, i64 " ++ len ++
      ", i1 false)\n  ret void\n}\n\
      declare void @llvm.memcpy.p1.p1.i64(ptr addrspace(1) noalias writeonly captures(none), \
      ptr addrspace(1) noalias readonly captures(none), i64, i1 immarg)\n").toUTF8 with
  | .ok _ => "ok"
  | .error e => e

/-- The failures of the tests of the module docstring. -/
def failures : Array String :=
  checkWords "fence" [3, 4] (runText fenceKernel 1 one 2) ++
  checkWords "memset" [0, 0x07070707, 0x07070707, 0] (runText memsetKernel 1 one 4) ++
  checkWords "memset of 0 through poison" [5] (runText (zeroKernel
    "call void @llvm.memset.p0.i64(ptr poison, i8 0, i64 0, i1 false)") 1 one 1) ++
  checkWords "memcpy" [0x01020304, 0, 0x01020304, 0] (runText (memcpyKernel 8 0 4) 1 one 4) ++
  checkFault "memcpy overlapping" "unreachable" (runText (memcpyKernel 2 0 4) 1 one 4) ++
  checkFault "memcpy onto itself" "unreachable" (runText (memcpyKernel 0 0 4) 1 one 4) ++
  checkWords "memcpy of 0 onto itself" [0x01020304] (runText (memcpyKernel 0 0 0) 1 one 1) ++
  checkWords "memcpy of 0 from null to undef" [5] (runText (declKernel cpyDecl
    "  call void @llvm.memcpy.p0.p0.i64(ptr undef, ptr null, i64 0, i1 false)\n") 1 one 1) ++
  checkWords "memcpy alone in the entry block" [0x01020304] (runText cpyOnly 1 one 1) ++
  -- a buffer whose generic address is `2 ^ 64 - 16` (`runText`'s `addr` times the alignment 16):
  -- the copy of 2 bytes from byte 14 to byte 15, whose destination's end wraps to 1, then the one
  -- from byte 15 to byte 14, whose source's end wraps; the ranges share byte 15
  checkFault "memcpy whose destination's end wraps" "unreachable"
    (runText (memcpyKernel 15 14 2) 1 one 1 (addr := 2 ^ 60 - 1)) ++
  checkFault "memcpy whose source's end wraps" "unreachable"
    (runText (memcpyKernel 14 15 2) 1 one 1 (addr := 2 ^ 60 - 1)) ++
  -- and the copy of disjoint ranges of a buffer at `2 ^ 64 - 64`, which ends at `2 ^ 64 - 1`
  checkWords "memcpy at the top of the address space" [0x01020304, 0, 0x01020304, 0]
    (runText (memcpyKernel 8 0 4) 1 one 4 (addr := 2 ^ 60 - 4)) ++
  checkWords "memset of an i8 length of 130" [7] (runText memset8 1 one 1) ++
  (if (importMsg (kernel
      "  call void @llvm.memset.p0.i64(ptr null, i8 0, i64 4, i1 true)\n")).endsWith
      "whose volatile flag is not i1 false (the semantics gives a volatile memset or memcpy no \
        meaning)"
    then #[] else #["volatile memset: not refused"]) ++
  (if ((importMsg (kernel
      "  call fast void @llvm.memset.p0.i64(ptr null, i8 0, i64 4, i1 false)\n")).splitOn
      "Fast-math flags are only valid for calls that return supported floating-point types").length
      > 1 then #[] else #["memset with fast-math flags: not refused"]) ++
  (if ((importMsg ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      call void @llvm.memset.p0.i64(ptr null, i8 0, i64 0, i1 false)\n  ret void\n}\n\
      declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg) #0\n\
      attributes #0 = { nounwind memory(none) }\n")).splitOn
      "unsupported intrinsic '@llvm.memset.p0.i64' (declared, not defined)").length > 1
    then #[] else #["memset memory(none): not refused as no member"])

#guard failures == #[]

-- A declaration with `noalias` on the byte operand, one with an `i16` byte operand and one with
-- the linkage `internal` stay in the module: the first is refused as an intrinsic the module
-- check does not read, the second by the source module's type check (the call passes an `i8`),
-- the third by the well-formedness check (the whole messages)
#guard importMsg (withDecl "declare void @llvm.memset.p1.i64(ptr addrspace(1) writeonly \
  captures(none), i8 noalias, i64, i1 immarg) #0") ==
  "unsupported intrinsic '@llvm.memset.p1.i64' (declared, not defined)"
#guard importMsg (withDecl "declare void @llvm.memset.p1.i64(ptr addrspace(1) writeonly \
  captures(none), i16, i64, i1 immarg) #0") ==
  "type mismatch in '@k' (block '%1', statement 0): argument 1 of a call of \
  @llvm.memset.p1.i64 written at type i8, declared i16"
#guard importMsg (withDecl "declare internal void @llvm.memset.p1.i64(ptr addrspace(1) writeonly \
  captures(none), i8, i64, i1 immarg) #0") == "not well formed: the declaration of \
  '@llvm.memset.p1.i64' has the linkage internal, where LangRef (\"Linkage Types\") says \"It is \
  illegal for a global variable or function declaration to have any linkage type other than \
  external or extern_weak\""
-- the same declaration with neither imports
#guard importMsg (withDecl "declare void @llvm.memset.p1.i64(ptr addrspace(1) writeonly \
  captures(none), i8, i64, i1 immarg) #0") == "ok"

-- A declaration `MemCall.ofDecl` reads that `Module.check` would refuse by its signature (the
-- destination marked `writeonly` twice) is refused before it is left out, called or not, with the
-- declaration and the attribute named (`Module.memDeclBad`)
#guard [declKernel twiceDecl "", declKernel twiceDecl
    "  call void @llvm.memset.p0.i64(ptr null, i8 0, i64 0, i1 false)\n"].all fun k =>
  let e := importMsg k
  e.startsWith "not well formed: '@llvm.memset.p0.i64' has its parameter at position 0 (from 0) \
    marked" && (e.splitOn "writeonly writeonly").length == 2 &&
  (e.splitOn "at most one of readnone, readonly, writeonly on one parameter").length == 2
-- and so is one with a parameter whose name the function's table lacks (`Func.namesBad`)
#guard namelessParam == "not well formed: the local %0 defined in @llvm.memset.p1.i64 has no \
  name in the function's table, which the printer writes %\"\" and the lexer refuses"
-- and so is one whose header names an attribute group number of 2^32 or more (`Func.groupBad`)
#guard bigGroup == "unsupported: the attribute group number #4294967296 does not fit 32 bits, \
  where llvm-as 15 and 24 read it modulo 2^32, as another group"

-- An AMDGPU `memcpy` of a constant length 0 is left out and imports; at another length the
-- expansion's `addrspacecast` to the generic space is refused off NVPTX (`Module.offTargetAt`)
#guard amdCpy "0" == "ok"
#guard amdCpy "4" == "unsupported: an addrspacecast in a module whose triple is not NVPTX's: \
  the semantics converts an address between address spaces by PTX's windows only (PTX ISA 9.5 \
  section 6.4.1.1)"

-- `fence monotonic` is refused at its line with LangRef's sentence.
#guard match parse (kernel "  fence monotonic\n").toUTF8 with
  | .error e => (e.splitOn "a fence of ordering monotonic").length > 1
  | .ok _ => false

-- The printer writes each fence back as the parser read it.
#guard match parse fenceKernel.toUTF8 with
  | .ok m => ["fence syncscope(\"device\") release", "fence acquire",
      "fence syncscope(\"block\") acq_rel", "fence seq_cst"].all fun f =>
        ((print m).splitOn f).length == 2
  | .error _ => false

end MojoProofTest.MemFence
