import MojoProofTest.StartLayout

/-!
# Data layouts, float literals, metadata values, function keywords, sized types and address spaces

Tests by evaluation, at build time (`#guard`), of the layout parser (`Layout.parse`), of the
importer's check on text (`importMsg`) and on hand-built modules (`modMsg`), of the start of
hand-built functions and modules (`checkMsg`, `globalMsg`, `parsedFnMsg`) and of runs of kernel
text whose program is edited before the start (`runText`):
* data layouts (`Layout.parse`, `Layout.whyBad`): `e-i8:16-i8:8`, `e-a:0:3` and `e-m:bogus` are
  refused, each named; the corpus's NVPTX layout and a repeated valid entry pass; a hand-built
  program layout whose only integer entry is `i32:32` is refused at the start, and LangRef's
  defaults and the NVPTX layout pass `whyBad`;
* float literals (`Sem.litOk`): `float 0x3FF0000000000001` (inexact) and `float 1.0e100`
  (overflow) are refused at import; `half +inf`, `bfloat -qnan`, `float 1.0`,
  `float 0x3FF0000000000000` and `double 1.0e100` are accepted; a hand-built inexact `float`
  literal is refused at the start;
* metadata values (`Module.mdBad`): `!{i32 null}` and `!{i32 0xH3C00}` are refused at import and
  at the start;
* function keywords (`Parser.linkKwsBad true`): `define unnamed_addr ptx_kernel` is refused at
  import, `() unnamed_addr` (the keyword after the parameters) is accepted, and a hand-built
  definition with the linkage `internal weak` is refused at the start;
* sized types (`Ty.sizedBad`): a hand-built `%1 = add i0 0, 0` and a hand-built shared
  `global void undef` are refused by the importer's check and by the start;
* integer types and address spaces (`Parser.intTy?`, `spaceOk`): `store i3_2 0`,
  `ptr addrspace(16777216)` and `@g = external addrspace(16777216) global i8` are refused at
  import; `i32`, `addrspace(3)` and `addrspace(16777215)` pass;
* load metadata (`Func.loadMdBad`): the corpus's kernel `bcastText` with `!0 = !{i32 0}` and with no
  `!0` is refused at import, and the first at the start, and so is a hand-built module of a
  non-empty node and a `!noundef` of a string node; `bcastText` and `!noundef !0` of `!{}` pass;
  `ldFn_empty` instantiates `Func.loadMd_empty` at a one-load function;
* layout strings (`Layout.parse`, `Layout.whyBad`): `e--i32:32`, `e-` and `e-p:16777216:64` are
  refused; the empty string and `e-p:16777208:64` pass;
* float literals (`FloatLit.fits`): `half 0x7FF0000000000000` and `bfloat 0xFFF8000000000000` are
  refused at import; `half 0xH7C00`, `float 0x7FF0000000000000` and the named specials at each
  float type pass;
* Booleans (`Parser.valueAt`): `!{i32 true}`, `store i32 true` and `icmp eq i8 false` are refused
  at import; `store i1 true` and `!{i1 false}` pass;
* hand-built modules (`Module.mdBad`, `Module.check`): a node holding `zext (i8 1 to i16)`, two
  nodes `!0` and a global initialized by a register are refused; a node of `i32 1` and a global
  of `i32 0` pass;
* counts (`Ty.langBad`, the parser): `[18446744073709551616 x i8]` and `<4294967296 x i8>` are
  refused at import, and hand-built at the start; 2^64 - 1 elements and 2^32 - 1 lanes pass
  `Ty.langBad`.
-/

namespace MojoProofTest.ImportText

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartAttrs (checkMsg refuses kernI i32)
open MojoProofTest.CastSpace (spaceKernel faults)
open MojoProofTest.StartDecls (importMsg)
open MojoProofTest.FootEdges (hasText)
open MojoProofTest.SymStatic (parsedFnMsg)
open MojoProofTest.StartLayout (layoutMsg nvptxLayout layoutOf globalMsg)

/-- The importer's check (`Module.check`) of hand-built module `m`: `"ok"` or its reason. -/
def modMsg (m : Module) : String :=
  match m.check "" with
  | .ok _ => "ok"
  | .error e => e

/-- The module of `Program.ofFunc fn` with the globals `gs`. -/
def modOf (fn : Func) (gs : Array Global := #[]) : Module :=
  { (Program.ofFunc fn).module with globals := gs }

-- LangRef, "Data Layout": "For i8, the <abi> value must equal 8"; `a:<abi>:<pref>`, whose
-- alignments are powers of two times 8; `m:<mangling>` among `e`, `l`, `m`, `o`, `x`, `w`, `a`.
#guard hasText (layoutMsg "e-i8:16-i8:8") "i8 alignment other than 8"
#guard layoutMsg "e-a:0:3" != "ok"
#guard layoutMsg "e-m:bogus" != "ok"
#guard layoutMsg nvptxLayout == "ok"
#guard layoutMsg "e-i64:64-i64:64" == "ok"
#guard (layoutOf nvptxLayout).whyBad == none
#guard (default : Layout).whyBad == none
-- The integer lookup gives i8 the alignment of `i32:32`: refused at the start, named.
#guard (faults "a program layout whose only integer entry is i32:32" "i8 alignment other than 8"
  (runText (spaceKernel "") 1 (fun p => [p]) 1
    (edit := fun P => { P with layout := { P.layout with ints := [(32, 32)] } }))).isEmpty

-- LangRef, "Simple Constants": "String conversions that underflow to 0 or overflow to infinity
-- are not permitted"; a value written as `double` bits at `float` is that value, exactly.
#guard hasText (importMsg (spaceKernel
  "  store float 0x3FF0000000000001, ptr addrspace(1) %0, align 4\n")) "no value of type float"
#guard hasText (importMsg (spaceKernel "  store float 1.0e100, ptr addrspace(1) %0, align 4\n"))
  "no value of type float"
#guard importMsg (spaceKernel "  store half +inf, ptr addrspace(1) %0, align 2\n") == "ok"
#guard importMsg (spaceKernel "  store bfloat -qnan, ptr addrspace(1) %0, align 2\n") == "ok"
#guard importMsg (spaceKernel "  store float 1.0, ptr addrspace(1) %0, align 4\n") == "ok"
#guard importMsg (spaceKernel
  "  store float 0x3FF0000000000000, ptr addrspace(1) %0, align 4\n") == "ok"
#guard importMsg (spaceKernel "  store double 1.0e100, ptr addrspace(1) %0, align 8\n") == "ok"
#guard refuses (kernI i32 (.fbin .fadd {} (.fp .float) (.float (.hex "" 0x3FF0000000000001))
  (.float (.hex "" 0x3FF0000000000000)))) "which is no value of type float"
#guard checkMsg (kernI i32 (.fbin .fadd {} (.fp .float) (.float (.hex "" 0x3FF0000000000000))
  (.float (.hex "" 0x3FF0000000000000)))) == "ok"

-- LangRef, "Simple Constants": "The identifier ‘null’ is recognized as a null pointer constant
-- and must be of pointer type"; "Floating-point constants must have a floating-point type".
#guard hasText (importMsg (spaceKernel "" ++ "!0 = !{i32 null}\n")) "the metadata node !0"
#guard hasText (importMsg (spaceKernel "" ++ "!0 = !{i32 0xH3C00}\n")) "the metadata node !0"
#guard importMsg (spaceKernel "" ++ "!0 = !{i32 0}\n") == "ok"
#guard hasText (parsedFnMsg (spaceKernel "" ++ "!0 = !{i32 null}\n") "k") "the metadata node !0"
#guard hasText (parsedFnMsg (spaceKernel "" ++ "!0 = !{i32 0xH3C00}\n") "k")
  "the metadata node !0"
#guard parsedFnMsg (spaceKernel "" ++ "!0 = !{i32 0}\n") "k" == "ok"

-- LangRef, "Functions": `define [linkage] [PreemptionSpecifier] [visibility] [DLLStorageClass]
-- [cconv] ... ([argument list]) [(unnamed_addr|local_unnamed_addr)]`.
#guard hasText (importMsg "define unnamed_addr ptx_kernel void @k() {\n  ret void\n}\n")
  "the keyword unnamed_addr"
#guard importMsg "define ptx_kernel void @k() unnamed_addr {\n  ret void\n}\n" == "ok"
#guard importMsg "define ptx_kernel void @k() local_unnamed_addr {\n  ret void\n}\n" == "ok"
#guard refuses { Func.ofTerm (.ret none) with linkage := ["internal", "weak"] } "the keyword weak"
#guard checkMsg { Func.ofTerm (.ret none) with linkage := ["internal"] } == "ok"

-- LangRef, "Integer Type" (1 to 2^23 bits) and "Void Type" (no size), hand-built: refused by
-- the importer's check and by the start, each named.
#guard hasText (modMsg (modOf (kernI i32 (.bin .add {} (.int 0) (.int 0) (.int 0)))))
  "operand or result of type i0"
#guard refuses (kernI i32 (.bin .add {} (.int 0) (.int 0) (.int 0)))
  "operand or result of type i0"
#guard hasText (modMsg (modOf (.ofTerm (.ret none))
  #[⟨"g", ["internal"], 3, false, .void, some .undef, some 4⟩])) "which has no size"
#guard hasText (globalMsg #[⟨"g", ["internal"], 3, false, .void, some .undef, some 4⟩])
  "which has no size"
#guard modMsg (modOf (.ofTerm (.ret none))
  #[⟨"g", ["internal"], 3, false, i32, some .undef, some 4⟩]) == "ok"

-- LangRef, "Integer Type": `iN`, N decimal digits; "Data Layout": "The value of <as> must be in
-- the range [1,2^24)".
#guard importMsg (spaceKernel "  store i3_2 0, ptr addrspace(1) %0, align 1\n") != "ok"
#guard hasText (importMsg (spaceKernel
  "  store ptr addrspace(16777216) null, ptr addrspace(1) %0, align 8\n")) "not below 2^24"
#guard hasText (importMsg ("@g = external addrspace(16777216) global i8\n" ++ spaceKernel ""))
  "not below 2^24"
#guard importMsg (spaceKernel "  store i32 0, ptr addrspace(1) %0, align 4\n") == "ok"
#guard importMsg ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel "") ==
  "ok"
#guard !hasText (importMsg (spaceKernel
  "  store ptr addrspace(16777215) null, ptr addrspace(1) %0, align 8\n")) "not below 2^24"

/-- The module `parse` gives text `s` (the default module if it refuses `s`). -/
def textMod (s : String) : Module :=
  match parse s.toUTF8 with
  | .ok m => m
  | .error _ => default

/-- The corpus's kernel base_bcast (tests/foot/base_bcast.nvptx.ll), whose one load carries
`!invariant.load !0`, `!0 = !{}`. -/
def bcastText : String := include_str "../tests/foot/base_bcast.nvptx.ll"

-- LangRef, "'load' Instruction": `!invariant.load` and `!noundef` "must reference a single
-- metadata name <empty_node> corresponding to a metadata node with no entries". Refused at import
-- (`Func.loadMdBad` in `Module.check`) and at the start (`Func.check`), each named; the corpus's
-- text passes both.
#guard bcastText.replace "!0 = !{}" "!0 = !{i32 0}" != bcastText
#guard hasText (importMsg (bcastText.replace "!0 = !{}" "!0 = !{i32 0}"))
  "whose node is missing or not empty"
#guard hasText (importMsg (bcastText.replace "!0 = !{}" "")) "whose node is missing or not empty"
#guard importMsg bcastText == "ok"
#guard hasText (parsedFnMsg (bcastText.replace "!0 = !{}" "!0 = !{i32 0}") "base_bcast")
  "whose node is missing or not empty"
#guard parsedFnMsg bcastText "base_bcast" == "ok"
#guard hasText (modMsg { textMod bcastText with mds := #[(0, .node [.val ⟨i32, .int 0⟩])] })
  "whose node is missing or not empty"
#guard hasText (importMsg (spaceKernel
    "  %v = load i32, ptr addrspace(1) %0, align 4, !noundef !0\n" ++ "!0 = !{!\"x\"}\n"))
  "carries !noundef !0"
#guard importMsg (spaceKernel
  "  %v = load i32, ptr addrspace(1) %0, align 4, !noundef !0\n" ++ "!0 = !{}\n") == "ok"

-- LangRef, "Data Layout": "Each specification starts with a letter"; LLVM's parser takes a
-- pointer size below 2^24. Refused, named; the empty string is LangRef's defaults.
#guard hasText (layoutMsg "e--i32:32") "Each specification starts with a letter"
#guard hasText (layoutMsg "e-") "Each specification starts with a letter"
#guard hasText (layoutMsg "e-p:16777216:64") "pointer size that is 0, not below 2^24"
#guard hasText (importMsg ("target datalayout = \"e--i32:32\"\n" ++ spaceKernel ""))
  "Each specification starts with a letter"
#guard layoutMsg "" == "ok"
#guard layoutMsg "e-p:16777208:64" == "ok"

-- LangRef, "Simple Constants": the legacy `0x` form is a `float`'s or a `double`'s; a `half` is
-- written `0xH`, a `bfloat` `0xR`. Refused, named; the named specials and each type's own form
-- pass.
#guard hasText (importMsg (spaceKernel
  "  store half 0x7FF0000000000000, ptr addrspace(1) %0, align 2\n")) "no value of its type"
#guard hasText (importMsg (spaceKernel
  "  store bfloat 0xFFF8000000000000, ptr addrspace(1) %0, align 2\n")) "no value of its type"
#guard importMsg (spaceKernel "  store half 0xH7C00, ptr addrspace(1) %0, align 2\n") == "ok"
#guard importMsg (spaceKernel
  "  store float 0x7FF0000000000000, ptr addrspace(1) %0, align 4\n") == "ok"
#guard (["half +inf", "bfloat -qnan", "float +qnan", "double -inf"].all fun w =>
  importMsg (spaceKernel s!"  store {w}, ptr addrspace(1) %0, align 8\n") == "ok")

-- LangRef, "Simple Constants": "The two strings 'true' and 'false' are both valid constants of
-- the i1 type". Refused at another type, named, in a metadata node and an operand.
#guard hasText (importMsg (spaceKernel "" ++ "!0 = !{i32 true}\n")) "at a type other than i1"
#guard hasText (importMsg (spaceKernel "  store i32 true, ptr addrspace(1) %0, align 4\n"))
  "at a type other than i1"
#guard hasText (importMsg (spaceKernel "  %c = icmp eq i8 false, 0\n")) "at a type other than i1"
#guard importMsg (spaceKernel "  store i1 true, ptr addrspace(1) %0, align 1\n") == "ok"
#guard importMsg (spaceKernel "" ++ "!0 = !{i1 false}\n") == "ok"

-- LangRef, "Metadata": a node's constants are constants; one node per number; a global's
-- initializer is a constant (`<InitializerConstant>`). Hand-built: refused by the importer's
-- check, named.
#guard hasText (modMsg { textMod (spaceKernel "") with
  mds := #[(0, .node [.val ⟨.int 16, .cast .zext ⟨.int 8, .int 1⟩ (.int 16)⟩])] })
  "the metadata node !0 holds a zext constant"
#guard hasText (modMsg { textMod (spaceKernel "") with mds := #[(0, .node []), (0, .node [])] })
  "the metadata node !0 is defined twice"
#guard hasText (modMsg { textMod (spaceKernel "") with
  globals := #[⟨"g", ["internal"], 1, false, i32, some (.loc 0), some 4⟩] })
  "the initializer of global '@g' is or holds"
#guard modMsg { textMod (spaceKernel "") with mds := #[(0, .node [.val ⟨i32, .int 1⟩])] } == "ok"
#guard modMsg { textMod (spaceKernel "") with
  globals := #[⟨"g", ["internal"], 1, false, i32, some (.int 0), some 4⟩] } == "ok"

-- LLVM's assembler (`LLParser::parseArrayVectorType`): an array's count is a 64-bit integer, a
-- vector's a 32-bit one ("size too large for vector"). Refused, named, at import; hand-built,
-- at the start; one element or lane fewer passes `Ty.langBad`.
#guard hasText (importMsg ("@g = internal global [18446744073709551616 x i8] undef\n" ++
  spaceKernel "")) "not below 2^64"
#guard hasText (importMsg ("@g = internal global <4294967296 x i8> undef\n" ++ spaceKernel ""))
  "not below 2^32"
#guard hasText (globalMsg #[⟨"g", ["internal"], 3, false, .arr (2 ^ 64) (.int 8), some .undef,
  some 4⟩]) "which is or holds"
#guard hasText (globalMsg #[⟨"g", ["internal"], 3, false, .vec (2 ^ 32) (.int 8), some .undef,
  some 4⟩]) "which is or holds"
#guard !(Ty.arr (2 ^ 64 - 1) (.int 8)).langBad && !(Ty.vec (2 ^ 32 - 1) (.int 8)).langBad
#guard (Ty.arr (2 ^ 64) (.int 8)).langBad && (Ty.vec (2 ^ 32) (.int 8)).langBad

/-- A load of `i32` from `%0` into `%1` carrying `!invariant.load !0`. -/
def ldStmt : Stmt :=
  { res := some 1, inst := .load false (.int 32) ⟨.ptr 0, .loc 0⟩ none,
    md := [("invariant.load", 0)] }

/-- A function of one block: `ldStmt`, then `ret void`. -/
def ldFn : Func := { (default : Func) with blocks := #[⟨0, #[ldStmt], .ret none⟩] }

/-- `Func.loadMd_empty` at `ldFn` with `!0 = !{}`: `Func.loadMdBad` passes, and the theorem
resolves the load's `!invariant.load !0` to the empty node. One function. -/
theorem ldFn_empty : ∃ n', [((0 : Nat), MD.node [])].find? (·.1 == 0) = some (n', .node []) :=
  Func.loadMd_empty (mds := #[(0, .node [])]) (fn := ldFn) (by decide)
    (b := ⟨0, #[ldStmt], .ret none⟩) (by simp [ldFn]) (st := ldStmt) (by simp)
    (k := "invariant.load") (n := 0) (by simp [ldStmt]) (.inl rfl)

end MojoProofTest.ImportText
