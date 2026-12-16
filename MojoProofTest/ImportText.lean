import MojoProofTest.StartLayout
import MojoProof.LLVM.ImportThm

/-!
# Data layouts, float literals, metadata values, function keywords, sized types and address spaces

Tests by evaluation, at build time (`#guard`), of the layout parser (`Layout.parse`), of the
importer's check on text (`importMsg`) and on hand-built modules (`checkAtNvptx`, at NVPTX's first
layout when they have none: `Module.check` refuses one with none as it is), of the start of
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
  `ldFn_empty` instantiates `Func.loadMd_empty` at a one-load function, and `index_first`
  `MD.index_get` at a node defined twice;
* layout strings (`Layout.parse`, `Layout.whyBad`): `e--i32:32`, `e-` and `e-p:16777216:64` are
  refused; the empty string and `e-p:16777208:64` pass;
* named metadata and references (`Module.mdBad`): a second `!nvvm.annotations` is refused by the
  importer's check and the start, and one entry's `reqntid` is enforced at the launch; a
  reference to no node, in a named metadata or at any depth of a node, is refused; a reference to
  a later node and a cycle pass;
* attachment places and kinds (`Func.loadMdBad`, `Inst.loadMdWhy`, `MD.readKinds`):
  `!invariant.load` and `!noundef` on a store are refused at import and at the start; on a call
  `!invariant.load` is unsupported, and so is `!noundef` on a `phi`; `!nonnull`, `!range` and
  `!custom` on a store or a load are unsupported at import and at the start, text and hand-built;
  the corpus's `!invariant.load` on loads of `i32`, `float` and `ptr` passes;
* attachments and numbered definitions (`Func.loadMdBad`, `Module.mdBad`): `!custom !99` with
  no `!99`, two `!noundef` on one load and `!0 = !"x"` are refused at import and at the start,
  text and hand-built; `!noundef !0` with a later `!0 = !{}`, `!invariant.load` with `!noundef`
  and `!0 = !{!"x"}` pass;
* module flags (`MD.flagsWhy`, `MD.flagValWhy`, `MD.flagRuleWhy`): an empty node, behavior 9, no
  string ID, a Max string, a Require integer, an Append integer, a negative Min and two flags of
  the corpus's ID are refused, at import, and the first at the start, text and hand-built, and so
  is the behavior `i32 zeroinitializer` (behavior 0); a Require pair, one or two of one ID,
  contradictory or not, is unsupported at import and at the start; the reserved `"ms-hotpatch"` at
  `i32 2`, at `i64 1` and at the behavior 7, `"frame-pointer"` at 3, `"float-abi"` at `"x"`,
  `"thread-model"` at `"x"`, and `"cfguard"` and `"cfguard-mechanism"` at the behavior 7 are
  refused, and so are `"wchar_size"` at `i32 0` and at a string; `"MaxTLSAlign"` at a string and
  at an integer, `"thread-model"` at
  `"single"` (at a run of 2 threads too) and an identifier neither checked nor the corpus's
  (`"Bogus Flag"`, at a run of 2 threads too) are unsupported; the corpus's
  `!{i32 2, !"Debug Info Version", i32 3}`, and its identifier at an `i64` behavior, at an Append
  node, at a Min of `i8 127` and at the behavior 1, a Max of `i8 zeroinitializer` and a Min of
  `i32 zeroinitializer`, `"ms-hotpatch"` at `i32 1`, `"frame-pointer"` at 2, `"float-abi"` at
  `"hard"`, `"thread-model"` at `"posix"` (and a run of 2 threads), `"cfguard"` and
  `"cfguard-mechanism"` at the behavior 2, `"uwtable"` at 2, `"exception-model"` at `"dwarf"` and
  `"long-double-type"` at `"fp128"`, `"wchar_size"` at `i32 4` and at `i8 -1` (255), and
  `"nvvm-reflect-ftz"` at the behavior 4 and `i32 0` (clang's, for CUDA) pass;
* named metadata of the prefix `llvm.` (`MD.namedWhy`): `!llvm.raw.sections` and
  `!llvm.linker.options` are unsupported at import and at the start; `!llvm.ident` of nodes of one
  string each (clang's) passes at import and at the start, and one of a node of two strings, of an
  empty node and of a string operand is refused; `!root` and `!nvvm.annotations` pass;
* `!nvvm.annotations` entries (`MD.annot`, `Func.annots`): `maxntidx` of `i32 4294967297` is the
  limit 1 (LLVM's reading), so a block of 2 threads is refused at the launch check and at the start
  and a block of 1 starts, `i32 -1` (4294967295) admits 2, `i32 zeroinitializer` is the limit 0;
  an entry with a key and no value, the key `maxnreg`, an `i64` value, an operand that is no key
  string, and an entry that is no node of a global are refused at import and at the start; the
  keys `kernel`, `reqntid*` and `maxntid*` pass at import and at the launch check; an entry whose
  global is no ptx_kernel definition (`MD.namedWhy`: `kernel` on `define i32 @h()`, which `@k`
  calls, or on a `void` function, `reqntidx` on a shared variable, `maxntidx` on a function of
  the default calling convention) is refused at import and at the start; a kernel with a `reqntid`
  key and a `maxntid` key, in one entry or two, or a key twice, is refused at import and at the
  start of every kernel (`MD.limitsWhy`, PTX ISA 9.5, 11.5.3), each key alone passes; the importer
  and the start of every kernel (`Module.limitsBad`) refuse the attributes `"nvvm.reqntid"` and
  `"nvvm.maxntid"` together, either with an entry of the other limit, or either twice, and a run
  is refused at the start, of `@k` with `"nvvm.maxntid"` at 64 then 32 at 64 threads (which the
  launch check alone admits) and of `@ok` beside `@bad` with both attributes; one attribute
  passes;
* attribute groups (`Module.groupsBad`): an ID defined twice is refused by the text parser and,
  built otherwise (a second `#0` holding both limits), by the importer's check, at the start and
  at a launch of 64 threads, which the launch check alone admits; at `#1` it passes and runs; a
  group with no attributes is refused at its line by the parser and, built otherwise, by the
  importer's check and the start; two kernels on distinct groups pass;
* many attribute groups (`Module.groupMap`, `Func.attrsIn`): 200 kernels, each on its own group,
  are imported and start, and so do they with one `"target-cpu"` on every group; the last group's
  other `"target-cpu"`, its `"target-cpu"` of no `.target` name or twice, and its `+ptx` version
  other than the others' are refused at the start; the module's target and bound (`Module.cpu`,
  `Module.ptxBound`) are those of the groups that state them, the last group's alone included;
* numbered IDs of 2^32 or more (`Lexer.idFits`, `Module.idsBad`): `#4294967296` (defined, or a
  function's group) and `#18446744073709551616`, `%4294967296`, `@4294967296`, the label
  `4294967296:` and `!4294967296` (defined, a node's operand, an attachment) are refused by the
  lexer at their line (`llvm-as` refuses the `!n` alone, and reads the others modulo 2^32); at
  4294967295 each passes, except `%4294967295`, `@4294967295` and the label `4294967295:`,
  refused at their line (`llvm-as` reads 2^32 - 1 there as no number), and so an unnamed value
  after `%4294967294`; built otherwise, a group `#4294967296`,
  defined or only a function's group, and a node `!4294967296` are refused by the importer's
  check and at the start, and so is a run of 64 threads with `#4294967296` at
  `"nvvm.maxntid"="32"`, which the launch check alone admits; at 4294967295 they pass;
* the start's fault names its class once (`unsupported: the named metadata !llvm.linker.options,
  ...`);
* metadata names (`Lexer`, `Printer.mdName`): `!ro\6ft` is `!root` (it passes, and with `!root`
  is the name defined twice), `!\31x` is `!1x`, `!llvm\2Elinker.options` is
  `!llvm.linker.options` (unsupported), `!a\zz` is the name `a\zz` (it passes, and with
  `!a\5Czz` is the name defined twice); `Printer.mdName` writes `1x`, `a b\` and `a\zz` back as
  names that lex to them;
* GEP constants (`Value.constWhy`, `gepIdxWhy`): an `i64` struct index in a hand-built node or
  initializer is refused by the importer's check and the start; `i32 0` passes;
* layout directives (`Parser.top`): an invalid `target datalayout` followed by a valid one is
  refused; of two valid ones the module keeps the last;
* decimal floats and hex integers (`Lexer.lexNumber`, `FloatLit.fits`, `Lexer.lexHexInt`):
  `float +1.0` is `float 1.0` and prints back to it, `i32 +1` is refused, the structured `.5` is
  refused by the importer's check and the start; `s0x7F` at `i8` is `-1`, `u0xFF` at `i32` is
  `255`, `s0x80` at `i32` is `-128`;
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
  `Ty.langBad`;
* the intrinsic registry (`Module.check_lookup_lifetime`): on an imported program, a declared
  `llvm.lifetime.end.p0` is not looked up to `.lifetime true`.
-/

namespace MojoProofTest.ImportText

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartAttrs (checkMsg refuses kernI i32)
open MojoProofTest.CastSpace (spaceKernel faults)
open MojoProofTest.StartDecls (importMsg)
open MojoProofTest.FootEdges (hasText)
open MojoProofTest.SymStatic (parsedFnMsg)
open MojoProofTest.StartLayout (layoutMsg nvptxLayout layoutOf globalMsg)

/-- The importer's check (`Module.check`) of hand-built module `m` with NVPTX's first layout
(`Target.nvptx`'s) put in when `m` has no `datalayout`: `"ok"` or its reason. `Module.check` of
such a module as it is refuses it at the layout check (the test after `modOf`). -/
def checkAtNvptx (m : Module) : String :=
  match { m with datalayout := m.datalayout <|> Target.nvptx.layouts.head? }.check "" with
  | .ok _ => "ok"
  | .error e => e

/-- The module of `Program.ofFunc fn` with the globals `gs`. -/
def modOf (fn : Func) (gs : Array Global := #[]) : Module :=
  { (Program.ofFunc fn).module with globals := gs }

-- A module of no `datalayout`: `checkAtNvptx` reads it at NVPTX's first layout and passes it;
-- `Module.check` of it as it is reads it at LangRef's defaults and refuses it at the layout check.
#guard checkAtNvptx (modOf (.ofTerm (.ret none))) == "ok"
#guard (match (modOf (.ofTerm (.ret none))).check "" with | .ok _ => "ok" | .error e => e) ==
  s!"unsupported: the data layout is none of the NVPTX backend's, where LangRef (\"Data Layout\") \
    says the layout \"is required to match what the ultimate code generator expects\": it gives \
    pointers of address space 6 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in \
    \"{Target.nvptx.layouts.getD 0 ""}\"; pointers of address space 101 of 64 bits aligned to 64, \
    where it has 32 bits aligned to 32 in \"{Target.nvptx.layouts.getD 1 ""}\"; i64 aligned to 32 \
    bits, where it has 64 bits in \"{Target.nvptx.layouts.getD 2 ""}\"; the module has no target \
    datalayout line, and LangRef (\"Data Layout\") says \"If you don't specify the string, the \
    default specifications will be used\""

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
#guard hasText (checkAtNvptx (modOf (kernI i32 (.bin .add {} (.int 0) (.int 0) (.int 0)))))
  "operand or result of type i0"
#guard refuses (kernI i32 (.bin .add {} (.int 0) (.int 0) (.int 0)))
  "operand or result of type i0"
#guard hasText (checkAtNvptx (modOf (.ofTerm (.ret none))
  #[⟨"g", ["internal"], 3, false, .void, some .undef, some 4⟩])) "which has no size"
#guard hasText (globalMsg #[⟨"g", ["internal"], 3, false, .void, some .undef, some 4⟩])
  "which has no size"
#guard checkAtNvptx (modOf (.ofTerm (.ret none))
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
#guard hasText (importMsg (bcastText.replace "!0 = !{}" ""))
  "carries !invariant.load !0, which no metadata node defines"
#guard importMsg bcastText == "ok"
#guard hasText (parsedFnMsg (bcastText.replace "!0 = !{}" "!0 = !{i32 0}") "base_bcast")
  "whose node is missing or not empty"
#guard parsedFnMsg bcastText "base_bcast" == "ok"
#guard hasText (checkAtNvptx { textMod bcastText with mds := #[(0, .node [.val ⟨i32, .int 0⟩])] })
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
#guard hasText (checkAtNvptx { textMod (spaceKernel "") with
  mds := #[(0, .node [.val ⟨.int 16, .cast .zext ⟨.int 8, .int 1⟩ (.int 16)⟩])] })
  "the metadata node !0 holds a zext constant"
#guard hasText
  (checkAtNvptx { textMod (spaceKernel "") with mds := #[(0, .node []), (0, .node [])] })
  "the metadata node !0 is defined twice"
#guard hasText (checkAtNvptx { textMod (spaceKernel "") with
  globals := #[⟨"g", ["internal"], 1, false, i32, some (.loc 0), some 4⟩] })
  "the initializer of global '@g' is or holds"
#guard checkAtNvptx { textMod (spaceKernel "") with mds := #[(0, .node [.val ⟨i32, .int 1⟩])] } ==
  "ok"
#guard checkAtNvptx { textMod (spaceKernel "") with
  globals := #[⟨"g", ["internal"], 1, false, i32, some (.int 0), some 4⟩] } == "ok"

-- A node's pointer to a name is at the name's address space (`Module.spaces`, which the node
-- check reads from `Module.spaceMap`): a global's declared one, 0 for a function, none for an
-- intrinsic or an undeclared name. Accepted: `ptr addrspace(3) @g` of an `addrspace(3)` global
-- and `ptr @k` of the kernel. Refused at import, named: `ptr @g`, `ptr addrspace(3) @k`,
-- `ptr @llvm.nvvm.read.ptx.sreg.tid.x` and `ptr @nope`.
#guard importMsg ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel "" ++
  "!0 = !{ptr addrspace(3) @g, ptr @k}\n") == "ok"
#guard hasText (importMsg ("@g = internal addrspace(3) global i32 undef, align 4\n" ++
  spaceKernel "" ++ "!0 = !{ptr @g}\n")) "!0 holds the global @g of address space 3"
#guard hasText (importMsg ("@g = internal addrspace(3) global i32 undef, align 4\n" ++
  spaceKernel "" ++ "!0 = !{ptr addrspace(3) @k}\n")) "!0 holds the global @k of address space 0"
#guard hasText (importMsg ("declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++ spaceKernel "" ++
  "!0 = !{ptr @llvm.nvvm.read.ptx.sreg.tid.x}\n")) "!0 holds the intrinsic"
#guard hasText (importMsg (spaceKernel "" ++ "!0 = !{ptr @nope}\n"))
  "!0 holds @nope, which no global or function"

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

/-- `Func.loadMd_empty` at `ldFn` with `!0 = !{}`: `Func.loadMdBad` passes at the index of that
one node (`MD.index`), and the theorem resolves the load's `!invariant.load !0` to the empty node.
One function. -/
theorem ldFn_empty : (MD.index [(0, .node [])]).1[0]? = some (.node []) :=
  Func.loadMd_empty (nodes := (MD.index [(0, .node [])]).1) (fn := ldFn) (by decide)
    (b := ⟨0, #[ldStmt], .ret none⟩) (by simp [ldFn]) (st := ldStmt) (by simp)
    (k := "invariant.load") (n := 0) (by simp [ldStmt]) (.inl rfl)

/-- `MD.index_get` at two definitions of node 0 (the module the reference check then refuses):
the index keeps the first, the one `List.find?` finds. One list. -/
theorem index_first : (MD.index [(0, .node []), (0, .str "x")]).1[0]? = some (.node []) := by
  rw [MD.index_get]; rfl

/-! ### Named metadata, metadata references, attachment places, GEP constants, layouts and
decimal floats -/

/-- `Func.check` of the function `@k` of hand-built module `m`: `"ok"`, the fault, or
`no function`. -/
def kMsg (m : Module) : String :=
  match m.funcs.toList.find? (·.name == "k") with
  | some F => match F.check m with
    | .ok () => "ok"
    | .error e => MojoProofTest.SymLifetime.faultStr e
  | none => "no function"

/-- `Func.checkLaunch` of `@k` of module `m` at one argument and a block of `x` by 1 by 1
threads: `"ok"`, the fault, or `no function`. -/
def launchMsg (m : Module) (x : Nat) : String :=
  match m.funcs.toList.find? (·.name == "k") with
  | some F => match F.checkLaunch m (fun | .x => x | _ => 1) 1 with
    | .ok () => "ok"
    | .error e => MojoProofTest.SymLifetime.faultStr e
  | none => "no function"

/-- The module of `spaceKernel ""` with the named metadata `named` and the nodes `mds`. -/
def mdMod (named : Array (String × List Nat)) (mds : Array (Nat × MD)) : Module :=
  { textMod (spaceKernel "") with namedMD := named, mds := mds }

/-- The node `!{ptr @k, !"reqntidx", i32 2}`: a block of 2 by 1 by 1 threads for `@k`. -/
def reqNode : MD := .node [.val ⟨.ptr 0, .glob "k"⟩, .str "reqntidx", .val ⟨.int 32, .int 2⟩]

-- PTX ISA, 11.5.3: `.reqntid` gives the block. A second `!nvvm.annotations` (which LLVM's parser
-- appends to the first) is refused by the importer and the start, named; one entry of the same
-- content is read, and its block enforced.
#guard hasText (checkAtNvptx (mdMod #[("nvvm.annotations", []), ("nvvm.annotations", [1])]
  #[(1, reqNode)])) "the named metadata !nvvm.annotations is defined twice"
#guard hasText (kMsg (mdMod #[("nvvm.annotations", []), ("nvvm.annotations", [1])]
  #[(1, reqNode)])) "the named metadata !nvvm.annotations is defined twice"
#guard checkAtNvptx (mdMod #[("nvvm.annotations", [1])] #[(1, reqNode)]) == "ok"
#guard kMsg (mdMod #[("nvvm.annotations", [1])] #[(1, reqNode)]) == "ok"
#guard hasText (launchMsg (mdMod #[("nvvm.annotations", [1])] #[(1, reqNode)]) 1) "nvvm.reqntid"
#guard launchMsg (mdMod #[("nvvm.annotations", [1])] #[(1, reqNode)]) 2 == "ok"

-- LangRef, "Named Metadata" and "Metadata Nodes" (llvm-as: "use of undefined metadata"): a
-- reference to no node is refused, at any depth, named; a later node and a cycle pass.
#guard hasText (importMsg (spaceKernel "" ++ "!root = !{!0}\n!0 = !{!1}\n"))
  "the metadata node !0 refers to !1, which no metadata node defines"
#guard importMsg (spaceKernel "" ++ "!root = !{!0}\n!0 = !{!1}\n!1 = !{}\n") == "ok"
#guard importMsg (spaceKernel "" ++ "!root = !{!0}\n!0 = !{!1}\n!1 = !{!0}\n") == "ok"
#guard hasText (checkAtNvptx (mdMod #[("root", [7])] #[])) "the named metadata !root lists !7"
#guard hasText (kMsg (mdMod #[("root", [7])] #[])) "the named metadata !root lists !7"
#guard hasText (checkAtNvptx (mdMod #[] #[(0, .node [.node [.ref 3]])])) "!0 refers to !3"
#guard hasText (kMsg (mdMod #[] #[(0, .node [.node [.ref 3]])])) "!0 refers to !3"

/-- A kernel storing `i32 0` through its buffer, the store carrying `!k !0`, `!0 = !{}`. -/
def storeMd (k : String) : String :=
  spaceKernel s!"  store i32 0, ptr addrspace(1) %0, align 4, !{k} !0\n" ++ "!0 = !{}\n"

-- LangRef, "'invariant.load' Metadata" and "'load' Instruction": `!invariant.load` and `!noundef`
-- on a store are refused at import and at the start (text and hand-built), named; on a load
-- (`bcastText`, above) they pass.
#guard hasText (importMsg (storeMd "invariant.load")) "on an instruction other than a load"
#guard hasText (importMsg (storeMd "noundef")) "on an instruction other than a load"
#guard hasText (parsedFnMsg (storeMd "invariant.load") "k") "on an instruction other than a load"
#guard hasText (checkAtNvptx (textMod (storeMd "noundef"))) "on an instruction other than a load"
#guard hasText ((Inst.call {} .void (.fn "f") []).loadMdWhy "invariant.load" "s").get!
  "unsupported: s on a call"
#guard (ldStmt.inst.loadMdWhy "invariant.load" "s").isNone

-- LangRef, "Metadata": the kinds this library reads are `!invariant.load` and `!noundef` on a
-- load (`MD.readKinds`); `!nonnull` (LLVM's verifier: "nonnull applies only to pointer types",
-- which this library would have to check), `!range` and `!custom` are unsupported on a store and
-- on a load, at import and at the start, text and hand-built, named; `!noundef` on a `phi`
-- (LangRef, "'phi' Instruction", allows it) is unsupported, named, not refused as not well formed.
#guard hasText (importMsg (storeMd "nonnull"))
  "unsupported: a statement of '@k' (block '%1') carries !nonnull !0, a metadata kind"
#guard hasText (parsedFnMsg (storeMd "nonnull") "k") "carries !nonnull !0, a metadata kind"
#guard hasText (importMsg (storeMd "custom")) "carries !custom !0, a metadata kind"
#guard hasText (parsedFnMsg (storeMd "custom") "k") "carries !custom !0, a metadata kind"
#guard hasText (checkAtNvptx (textMod (storeMd "range"))) "carries !range !0, a metadata kind"
#guard hasText (kMsg (textMod (storeMd "range"))) "carries !range !0, a metadata kind"
#guard hasText (importMsg (spaceKernel
    "  %v = load i32, ptr addrspace(1) %0, align 4, !range !0\n" ++ "!0 = !{i32 0, i32 1}\n"))
  "carries !range !0, a metadata kind"
#guard hasText ((Inst.phi (.int 32) []).loadMdWhy "noundef" "s").get! "unsupported: s on a phi"
#guard hasText ((Inst.phi (.int 32) []).loadMdWhy "invariant.load" "s").get!
  "not well formed: s on a phi"
#guard hasText ((ldStmt.inst).loadMdWhy "nonnull" "s").get! "unsupported: s, a metadata kind"
#guard hasText (importMsg (spaceKernel "  br label %2
2:
  %x = phi i32 [ 0, %1 ], !noundef !0
" ++
  "!0 = !{}
")) "carries !noundef !0 on a phi, which LangRef allows"

/-- Module `m` with each statement's attachments written twice. -/
def twiceMd (m : Module) : Module :=
  { m with funcs := m.funcs.map fun f => { f with blocks := f.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st => { st with md := st.md ++ st.md } } } }

/-- A kernel loading `i32` from its buffer, the load carrying `!noundef !0`, `!0 = !{}`. -/
def loadNoundef : String :=
  spaceKernel "  %v = load i32, ptr addrspace(1) %0, align 4, !noundef !0\n" ++ "!0 = !{}\n"

-- LLVM's parser: "use of undefined metadata"; LangRef, "Metadata": "Instructions may not have
-- multiple metadata attachments with the same identifier" (`llvm-as` accepts the text; LangRef
-- refuses it); "A metadata string is metadata, but is not a metadata node". An attachment of any
-- kind to no node, two attachments of one kind and a numbered string are refused at import and at
-- the start (text and hand-built), named; a node defined after its use, two kinds and a node
-- holding a string pass.
#guard hasText (importMsg (spaceKernel
    "  store i32 0, ptr addrspace(1) %0, align 4, !custom !99\n"))
  "carries !custom !99, which no metadata node defines"
#guard hasText (parsedFnMsg (spaceKernel
    "  store i32 0, ptr addrspace(1) %0, align 4, !custom !99\n") "k")
  "carries !custom !99, which no metadata node defines"
#guard hasText (checkAtNvptx { textMod (storeMd "custom") with mds := #[] })
  "carries !custom !0, which no metadata node defines"
#guard hasText (kMsg { textMod (storeMd "custom") with mds := #[] })
  "carries !custom !0, which no metadata node defines"
#guard importMsg (spaceKernel "  %v = load i32, ptr addrspace(1) %0, align 4, !noundef !1\n" ++
  "!0 = !{!1}\n!1 = !{}\n") == "ok"
#guard hasText (importMsg (bcastText.replace "!invariant.load !0" "!noundef !0, !noundef !0"))
  "carries two !noundef attachments"
#guard hasText (parsedFnMsg (bcastText.replace "!invariant.load !0" "!noundef !0, !noundef !0")
  "base_bcast") "carries two !noundef attachments"
#guard hasText (checkAtNvptx (twiceMd (textMod loadNoundef))) "carries two !noundef attachments"
#guard hasText (kMsg (twiceMd (textMod loadNoundef))) "carries two !noundef attachments"
#guard importMsg (bcastText.replace "!invariant.load !0" "!invariant.load !0, !noundef !0") ==
  "ok"
#guard parsedFnMsg (bcastText.replace "!invariant.load !0" "!invariant.load !0, !noundef !0")
  "base_bcast" == "ok"
#guard checkAtNvptx (textMod loadNoundef) == "ok" && kMsg (textMod loadNoundef) == "ok"
#guard importMsg (spaceKernel "" ++ "!root = !{!0}\n!0 = !\"x\"\n") != "ok"
#guard hasText (checkAtNvptx (mdMod #[("root", [0])] #[(0, .str "x")]))
  "the metadata node !0 is defined as a metadata operand that is no node"
#guard hasText (kMsg (mdMod #[("root", [0])] #[(0, .str "x")]))
  "the metadata node !0 is defined as a metadata operand that is no node"
#guard hasText (checkAtNvptx (mdMod #[] #[(0, .ref 1), (1, .node [])]))
  "is defined as a metadata operand"
#guard checkAtNvptx (mdMod #[("root", [0])] #[(0, .node [.str "x"])]) == "ok"
#guard kMsg (mdMod #[("root", [0])] #[(0, .node [.str "x"])]) == "ok"

/-- A kernel whose `!llvm.module.flags` lists the nodes `defs`, `!0` to `!(n - 1)`. -/
def flagsText (defs : List String) : String :=
  spaceKernel "" ++ s!"!llvm.module.flags = !\{{", ".intercalate
    ((List.range defs.length).map fun i => s!"!{i}")}}\n" ++
  "".intercalate ((defs.zipIdx).map fun (d, i) => s!"!{i} = !\{{d}}\n")

/-- The corpus's module flag: `!{i32 2, !"Debug Info Version", i32 3}`. -/
def debugFlag : String := "i32 2, !\"Debug Info Version\", i32 3"

-- LangRef, "Module Flags Metadata": triplets of a behavior 1 to 8, a unique string ID (but for
-- Require) and a value; Require's value a pair, Append's a node, Max's an integer. Refused at
-- import and at the start, named (each as `llvm-as` refuses it); the corpus's flag, at a 64-bit
-- behavior, an Append node and a Min of `i8 127` (its identifier passes at any behavior and
-- value, `MD.flagsRead`) pass (a Require pair is below).
#guard flagsText [debugFlag] ==
  spaceKernel "" ++ "!llvm.module.flags = !{!0}\n!0 = !{i32 2, !\"Debug Info Version\", i32 3}\n"
#guard importMsg (flagsText [debugFlag]) == "ok"
#guard parsedFnMsg (flagsText [debugFlag]) "k" == "ok"
#guard hasText (importMsg (flagsText [""])) "the module flag !0 (an operand of !llvm.module.flags) \
  is no triplet"
#guard hasText (parsedFnMsg (flagsText [""]) "k") "is no triplet"
#guard hasText (checkAtNvptx (mdMod #[("llvm.module.flags", [0])] #[(0, .node [])])) "is no triplet"
#guard hasText (kMsg (mdMod #[("llvm.module.flags", [0])] #[(0, .node [])])) "is no triplet"
#guard hasText (importMsg (flagsText ["i32 9, !\"a\", i32 0"])) "the behavior 9"
#guard hasText (importMsg (flagsText ["i32 1, i32 0, i32 0"])) "is no triplet"
#guard hasText (importMsg (flagsText ["i32 7, !\"a\", !\"b\""])) "the behavior 7 (Max)"
#guard hasText (importMsg (flagsText ["i32 3, !\"a\", i32 0"])) "the behavior 3 (Require)"
#guard hasText (importMsg (flagsText ["i32 5, !\"a\", i32 0"])) "(Append or AppendUnique)"
#guard hasText (importMsg (flagsText ["i32 8, !\"a\", i8 -1"])) "the behavior 8 (Min)"
#guard hasText (importMsg (flagsText [debugFlag, "i32 1, !\"Debug Info Version\", i32 3"]))
  "two module flags of !llvm.module.flags have the identifier !\"Debug Info Version\""
#guard importMsg (flagsText ["i64 2, !\"Debug Info Version\", i32 3"]) == "ok"
#guard importMsg (flagsText ["i32 5, !\"Debug Info Version\", !{i32 1}"]) == "ok"
#guard importMsg (flagsText ["i32 8, !\"Debug Info Version\", i8 127"]) == "ok"

-- LangRef, "Module Flags Metadata", behavior 3 (Require): "Adds a requirement that another module
-- flag be present and have a specified value after linking is performed"; `llvm-as` refuses two
-- Require flags asking the corpus's flag for 3 and 4 ("invalid requirement on flag, flag does not
-- have the required value") and one asking for a flag not present ("flag is not present"). This
-- library does not check the requirement: a Require pair, one or two, contradictory or not, is
-- unsupported at import and at the start, named.
#guard hasText (importMsg (flagsText [debugFlag, "i32 3, !\"r\", !{!\"Debug Info Version\", i32 3}",
  "i32 3, !\"r\", !{!\"Debug Info Version\", i32 4}"]))
  "unsupported: the module flag !1 (an operand of !llvm.module.flags) has the behavior 3 (Require)"
#guard hasText (parsedFnMsg (flagsText [debugFlag,
  "i32 3, !\"r\", !{!\"Debug Info Version\", i32 3}",
  "i32 3, !\"r\", !{!\"Debug Info Version\", i32 4}"]) "k")
  "has the behavior 3 (Require)"
#guard hasText (importMsg (flagsText ["i32 3, !\"r\", !{!\"x\", i32 1}"]))
  "unsupported: the module flag !0 (an operand of !llvm.module.flags) has the behavior 3 (Require)"
#guard hasText (importMsg (flagsText [debugFlag, "i32 3, !\"x\", !{!\"Debug Info Version\", i32 3}",
  "i32 3, !\"x\", !{!\"Debug Info Version\", i32 3}"])) "has the behavior 3 (Require)"

-- LangRef, "Complex Constants": `zeroinitializer` is the zero of an integer type; LLVM's verifier
-- reads a Max or Min value and the behavior as integer constants. A Max of `i8 zeroinitializer`
-- and a Min of `i32 zeroinitializer` (each the value 0 of its rule) pass; the behavior
-- `i32 zeroinitializer` is the behavior 0, refused.
#guard importMsg (flagsText ["i32 7, !\"frame-pointer\", i8 zeroinitializer",
  "i32 8, !\"ms-hotpatch\", i32 zeroinitializer"]) == "ok"
#guard parsedFnMsg (flagsText ["i32 7, !\"frame-pointer\", i8 zeroinitializer",
  "i32 8, !\"ms-hotpatch\", i32 zeroinitializer"]) "k" == "ok"
#guard hasText (importMsg (flagsText ["i32 zeroinitializer, !\"a\", i32 0"])) "the behavior 0,"

-- LangRef, "Microsoft Hotpatch Module Flag": "an i32 integer, either 0 or 1", "the Min merge
-- behavior"; "Synthesized Functions Module Flags Metadata": "frame-pointer", "Max. The value can
-- be 0, 1, or 2"; "float-abi": "soft" or "hard", the error behavior. Values outside these rules
-- are refused at import and at the start, named (`llvm-as` accepts `!"ms-hotpatch"` at `i32 2`,
-- which LangRef does not admit); a reserved identifier whose rule this library does not check
-- (`!"min_enum_size"`) is unsupported; values inside the rules pass.
#guard hasText (importMsg (flagsText ["i32 8, !\"ms-hotpatch\", i32 2"]))
  "not well formed: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"ms-hotpatch\" and a value other than an integer constant of type i32 among [0, 1]"
#guard hasText (parsedFnMsg (flagsText ["i32 8, !\"ms-hotpatch\", i32 2"]) "k")
  "!\"ms-hotpatch\" and a value other than"
#guard hasText (importMsg (flagsText ["i32 8, !\"ms-hotpatch\", i64 1"]))
  "!\"ms-hotpatch\" and a value other than"
#guard hasText (importMsg (flagsText ["i32 7, !\"ms-hotpatch\", i32 1"]))
  "!\"ms-hotpatch\" and the behavior 7, where LangRef gives this module flag the behavior 8"
#guard hasText (importMsg (flagsText ["i32 7, !\"frame-pointer\", i32 3"]))
  "!\"frame-pointer\" and a value other than an integer constant among [0, 1, 2]"
#guard hasText (importMsg (flagsText ["i32 1, !\"float-abi\", !\"x\""]))
  "!\"float-abi\" and a value other than a metadata string among [soft, hard]"
#guard hasText (importMsg (flagsText ["i32 1, !\"min_enum_size\", i32 4"]))
  "unsupported: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"min_enum_size\""

-- LangRef, "wchar_t Type Size Module Flags Metadata": "Its value is a positive integer" (no
-- behavior named): clang's `!{i32 1, !"wchar_size", i32 4}` passes at import and at the start, and
-- so does `i8 -1` (255, read unsigned), at import and at the start; `i32 0` and a string are
-- refused, named. Clang's CUDA flag `!{i32 4, !"nvvm-reflect-ftz", i32 0}`, which LangRef does not
-- name and no accepted module reads (its reader, the NVVMReflect pass's hook, is refused by name,
-- `MD.flagsRead`), passes.
#guard importMsg (flagsText ["i32 1, !\"wchar_size\", i32 4",
  "i32 4, !\"nvvm-reflect-ftz\", i32 0"]) == "ok"
#guard parsedFnMsg (flagsText ["i32 1, !\"wchar_size\", i32 4",
  "i32 4, !\"nvvm-reflect-ftz\", i32 0"]) "k" == "ok"
#guard importMsg (flagsText ["i32 1, !\"wchar_size\", i8 -1"]) == "ok"
#guard parsedFnMsg (flagsText ["i32 1, !\"wchar_size\", i8 -1"]) "k" == "ok"
#guard hasText (importMsg (flagsText ["i32 1, !\"wchar_size\", i32 0"]))
  "not well formed: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"wchar_size\" and the value 0, where LangRef"
#guard hasText (parsedFnMsg (flagsText ["i32 1, !\"wchar_size\", i32 0"]) "k")
  "!\"wchar_size\" and the value 0"
#guard hasText (importMsg (flagsText ["i32 1, !\"wchar_size\", !\"4\""]))
  "!\"wchar_size\" and a value that is no integer constant"
#guard importMsg (flagsText [debugFlag, "i32 8, !\"ms-hotpatch\", i32 1",
  "i32 7, !\"frame-pointer\", i32 2", "i32 1, !\"float-abi\", !\"hard\""]) == "ok"
#guard parsedFnMsg (flagsText [debugFlag, "i32 8, !\"ms-hotpatch\", i32 1",
  "i32 7, !\"frame-pointer\", i32 2", "i32 1, !\"float-abi\", !\"hard\""]) "k" == "ok"

-- LangRef reserves named metadata of the prefix `llvm.` ("'llvm.raw.sections' Named Metadata":
-- "In the MachO ... and in ELF ...", the verifier's rules among them; `llvm-as` accepts a
-- malformed `!llvm.raw.sections`): every such name other than `!llvm.module.flags` and
-- `!llvm.ident` (below) is unsupported at import and at the start, named; `!root` and a
-- kernel's `!nvvm.annotations` pass (above).
#guard hasText (importMsg (spaceKernel "" ++
    "!llvm.raw.sections = !{!0}\n!0 = !{!\"s\", i32 3, i32 1, !\"x\"}\n"))
  "unsupported: the named metadata !llvm.raw.sections, a name of the prefix 'llvm.'"
#guard hasText (parsedFnMsg (spaceKernel "" ++
    "!llvm.raw.sections = !{!0}\n!0 = !{!\"s\", i32 3, i32 1, !\"x\"}\n") "k")
  "the named metadata !llvm.raw.sections"
#guard hasText (checkAtNvptx (mdMod #[("llvm.linker.options", [0])] #[(0, .node [.str "x"])]))
  "unsupported: the named metadata !llvm.linker.options"
#guard hasText (kMsg (mdMod #[("llvm.linker.options", [0])] #[(0, .node [.str "x"])]))
  "unsupported: the named metadata !llvm.linker.options"

-- `!llvm.ident`, clang's record of itself, which LangRef does not name: each operand a node of
-- one metadata string, as LLVM's verifier requires, passes at import and at the start (the
-- semantics reads no named metadata but the module flags and the annotations); a node of two
-- strings, an empty node and a node of an integer are refused, named.
#guard importMsg (spaceKernel "" ++
    "!llvm.ident = !{!0, !1}\n!0 = !{!\"clang version 15.0.7\"}\n!1 = !{!\"x\"}\n") == "ok"
#guard parsedFnMsg (spaceKernel "" ++
    "!llvm.ident = !{!0, !1}\n!0 = !{!\"clang version 15.0.7\"}\n!1 = !{!\"x\"}\n") "k" == "ok"
#guard checkAtNvptx (mdMod #[("llvm.ident", [0])] #[(0, .node [.str "x"])]) == "ok"
#guard kMsg (mdMod #[("llvm.ident", [0])] #[(0, .node [.str "x"])]) == "ok"
#guard hasText (importMsg (spaceKernel "" ++ "!llvm.ident = !{!0}\n!0 = !{!\"x\", !\"y\"}\n"))
  "not well formed: the operand !0 of !llvm.ident is no node of one metadata string"
#guard hasText (kMsg (mdMod #[("llvm.ident", [0])] #[(0, .node [])]))
  "the operand !0 of !llvm.ident is no node of one metadata string"
#guard hasText (checkAtNvptx (mdMod #[("llvm.ident", [0])] #[(0, .node [.val ⟨.int 32, .int 1⟩])]))
  "the operand !0 of !llvm.ident is no node of one metadata string"
#guard checkAtNvptx (mdMod #[("llvmx", [0])] #[(0, .node [.str "x"])]) == "ok"

-- The start's fault names its class once: the reason of `Module.mdBad`, which opens with
-- "unsupported: ", is thrown without it (`Func.check`).
/--
info: "unsupported: the named metadata !llvm.linker.options, a name of the prefix 'llvm.' whose
rules (LangRef, \"Named Metadata\" and the sections after \"Module Flags Metadata\") this library
does not check"
-/
#guard_msgs (whitespace := lax) in
#eval kMsg (mdMod #[("llvm.linker.options", [0])] #[(0, .node [.str "x"])])

-- LangRef, "Thread Model Module Flags Metadata": "single", "the module runs in a known
-- single-threaded environment, so atomic operations may be lowered to their non-atomic
-- equivalents"; the semantics runs every thread of a launch, so `"single"` is unsupported at
-- import and at the start (a run of 2 threads included), named, and `"posix"` passes.
#guard hasText (importMsg (flagsText ["i32 1, !\"thread-model\", !\"single\""]))
  "unsupported: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"thread-model\" and the value !\"single\""
#guard hasText (parsedFnMsg (flagsText ["i32 1, !\"thread-model\", !\"single\""]) "k")
  "!\"thread-model\" and the value !\"single\""
#guard (faults "thread-model single at 2 threads" "!\"thread-model\" and the value !\"single\""
  (runText (flagsText ["i32 1, !\"thread-model\", !\"single\""]) 2 (fun p => [p]) 1)).isEmpty
#guard importMsg (flagsText [debugFlag, "i32 1, !\"thread-model\", !\"posix\""]) == "ok"
#guard parsedFnMsg (flagsText [debugFlag, "i32 1, !\"thread-model\", !\"posix\""]) "k" == "ok"
#guard (runText (flagsText ["i32 1, !\"thread-model\", !\"posix\""]) 2 (fun p => [p]) 1).isOk
#guard hasText (importMsg (flagsText ["i32 1, !\"thread-model\", !\"x\""]))
  "!\"thread-model\" and a value other than a metadata string among [posix, single]"

-- The module flag identifiers are a closed list (`MD.flagRuleWhy`): LangRef, "Windows Control Flow
-- Guard Metadata": "Using two different values for the same flag will raise a warning when
-- linking", the behavior 2 (Warning), so `cfguard` and `cfguard-mechanism` at 7 (Max) are refused;
-- `MaxTLSAlign` ("Global Variables": it "limits the alignment to the given value" of thread-local
-- variables) is unsupported, at a string and at an integer; an identifier neither checked nor the
-- corpus's is unsupported; each at import and at the start, named. Each checked identifier at a
-- value of its rule, and the corpus's at any behavior, pass.
#guard hasText (importMsg (flagsText ["i32 7, !\"cfguard\", i32 1"]))
  "!\"cfguard\" and the behavior 7, where LangRef gives this module flag the behavior 2"
#guard hasText (parsedFnMsg (flagsText ["i32 7, !\"cfguard\", i32 1"]) "k")
  "!\"cfguard\" and the behavior 7, where LangRef gives this module flag the behavior 2"
#guard hasText (importMsg (flagsText ["i32 7, !\"cfguard-mechanism\", i32 1"]))
  "!\"cfguard-mechanism\" and the behavior 7, where LangRef gives this module flag the behavior 2"
#guard hasText (importMsg (flagsText ["i32 1, !\"MaxTLSAlign\", !\"x\""]))
  "unsupported: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"MaxTLSAlign\", which LangRef"
#guard hasText (parsedFnMsg (flagsText ["i32 1, !\"MaxTLSAlign\", !\"x\""]) "k")
  "has the identifier !\"MaxTLSAlign\", which LangRef"
#guard hasText (importMsg (flagsText ["i32 1, !\"MaxTLSAlign\", i32 8"]))
  "has the identifier !\"MaxTLSAlign\", which LangRef"
#guard hasText (importMsg (flagsText ["i32 1, !\"Bogus Flag\", i32 1"]))
  "unsupported: the module flag !0 (an operand of !llvm.module.flags) has the identifier \
    !\"Bogus Flag\", which this library does not read"
#guard hasText (parsedFnMsg (flagsText ["i32 1, !\"Bogus Flag\", i32 1"]) "k")
  "!\"Bogus Flag\", which this library does not read"
#guard (faults "an unlisted module flag at 2 threads" "!\"Bogus Flag\", which this library"
  (runText (flagsText ["i32 1, !\"Bogus Flag\", i32 1"]) 2 (fun p => [p]) 1)).isEmpty
#guard importMsg (flagsText ["i32 2, !\"cfguard\", i32 1", "i32 2, !\"cfguard-mechanism\", i32 2",
  "i32 7, !\"uwtable\", i32 2", "i32 1, !\"exception-model\", !\"dwarf\"",
  "i32 1, !\"long-double-type\", !\"fp128\"", "i32 1, !\"Debug Info Version\", i32 3"]) == "ok"
#guard parsedFnMsg (flagsText ["i32 2, !\"cfguard\", i32 1",
  "i32 2, !\"cfguard-mechanism\", i32 2", "i32 7, !\"uwtable\", i32 2",
  "i32 1, !\"exception-model\", !\"dwarf\"", "i32 1, !\"long-double-type\", !\"fp128\"",
  "i32 1, !\"Debug Info Version\", i32 3"]) "k" == "ok"

/-- A kernel `@k` whose `!nvvm.annotations` lists the one entry `!0 = !{e}`. -/
def annText (e : String) : String :=
  spaceKernel "" ++ "!nvvm.annotations = !{!0}\n!0 = !{" ++ e ++ "}\n"

/-- `Func.checkLaunch` (`launchMsg`) of `@k` of the parsed text `s` at a block of `x` threads,
or the parser's message. -/
def textLaunchMsg (s : String) (x : Nat) : String :=
  match parse s.toUTF8 with
  | .ok m => launchMsg m x
  | .error e => e

-- PTX ISA 9.5, 11.5.2: `.maxntid` bounds the block. The importer and the start read each
-- `!nvvm.annotations` entry by one reader (`MD.annot`), its values as LLVM reads an `i32`, unsigned
-- at 32 bits (`llvm-as` gives `i32 4294967297` the limit 1 and `i32 -1` the limit 4294967295):
-- `maxntidx` of `i32 4294967297` refuses a block of 2 threads at the launch check and at the start,
-- and admits 1; `i32 -1` admits 2; `i32 zeroinitializer` is the limit 0.
#guard importMsg (annText "ptr @k, !\"maxntidx\", i32 4294967297") == "ok"
#guard parsedFnMsg (annText "ptr @k, !\"maxntidx\", i32 4294967297") "k" == "ok"
#guard hasText (textLaunchMsg (annText "ptr @k, !\"maxntidx\", i32 4294967297") 2)
  "launch of 2 threads a block on @k, beyond nvvm.maxntid 1,1,1"
#guard textLaunchMsg (annText "ptr @k, !\"maxntidx\", i32 4294967297") 1 == "ok"
#guard (faults "maxntidx of i32 4294967297 at 2 threads" "beyond nvvm.maxntid 1,1,1"
  (runText (annText "ptr @k, !\"maxntidx\", i32 4294967297") 2 (fun p => [p]) 1)).isEmpty
#guard (runText (annText "ptr @k, !\"maxntidx\", i32 4294967297") 1 (fun p => [p]) 1).isOk
#guard textLaunchMsg (annText "ptr @k, !\"maxntidx\", i32 -1") 2 == "ok"
#guard hasText (textLaunchMsg (annText "ptr @k, !\"maxntidx\", i32 zeroinitializer") 1)
  "beyond nvvm.maxntid 0,1,1"
#guard (MD.annot 0 (.node [.val ⟨.ptr 0, .glob "k"⟩, .str "maxntidx",
  .val ⟨.int 32, .int 4294967297⟩])).toOption == some ("k", [("maxntidx", 1)])
#guard (MD.annot 0 (.node [.val ⟨.ptr 0, .glob "k"⟩, .str "maxntidx",
  .val ⟨.int 32, .int (-1)⟩])).toOption == some ("k", [("maxntidx", 4294967295)])

-- An entry with a key and no value (`llvm-as` crashes on `!{ptr @k, !"reqntidx"}`), a key the
-- semantics does not read (`maxnreg`), a value of another type (`i64 32`), an operand where a key
-- is due that is no string, and an entry that is no node of a global are refused at import, at
-- the start's check and at the launch check, named; every key of `MD.annotKeys` passes.
#guard hasText (importMsg (annText "ptr @k, !\"reqntidx\""))
  "not well formed: the !nvvm.annotations entry !0 on @k has the key reqntidx and no value"
#guard hasText (parsedFnMsg (annText "ptr @k, !\"reqntidx\"") "k")
  "the !nvvm.annotations entry !0 on @k has the key reqntidx and no value"
#guard hasText (textLaunchMsg (annText "ptr @k, !\"reqntidx\"") 1)
  "the !nvvm.annotations entry !0 on @k has the key reqntidx and no value"
#guard hasText (importMsg (annText "ptr @k, !\"maxnreg\", i32 32"))
  "unsupported: the !nvvm.annotations entry !0 on @k has the key maxnreg"
#guard hasText (parsedFnMsg (annText "ptr @k, !\"maxnreg\", i32 32") "k")
  "the !nvvm.annotations entry !0 on @k has the key maxnreg"
#guard hasText (textLaunchMsg (annText "ptr @k, !\"maxnreg\", i32 32") 1)
  "the !nvvm.annotations entry !0 on @k has the key maxnreg"
#guard hasText (importMsg (annText "ptr @k, !\"reqntidx\", i64 32"))
  "has the key reqntidx and a value of another form than an integer constant of type i32"
#guard hasText (importMsg (annText "ptr @k, i32 1, i32 1"))
  "has an operand that is no metadata string where a key is due"
#guard hasText (importMsg (annText "!\"k\", !\"kernel\", i32 1"))
  "unsupported: the !nvvm.annotations entry !0 of another form"
#guard hasText (parsedFnMsg (annText "!\"k\", !\"kernel\", i32 1") "k")
  "the !nvvm.annotations entry !0 of another form"
#guard importMsg (annText "ptr @k, !\"kernel\", i32 1, !\"reqntidx\", i32 2, !\"reqntidy\", i32 1, \
  !\"reqntidz\", i32 1") == "ok"
#guard textLaunchMsg (annText "ptr @k, !\"kernel\", i32 1, !\"reqntidx\", i32 2, \
  !\"reqntidy\", i32 1, !\"reqntidz\", i32 1") 2 == "ok"
#guard importMsg (annText "ptr @k, !\"maxntidx\", i32 64, !\"maxntidy\", i32 1, \
  !\"maxntidz\", i32 1") == "ok"
#guard textLaunchMsg (annText "ptr @k, !\"maxntidx\", i32 64, !\"maxntidy\", i32 1, \
  !\"maxntidz\", i32 1") 64 == "ok"

/-- Two kernels, `@bad` and `@ok`, the `!nvvm.annotations` entries `!i = !{es[i]}`, and, if
`attrs` is not empty, the attribute group `#0 = { attrs }` on `@bad`. -/
def limitsText (es : List String) (attrs : String := "") : String :=
  "define ptx_kernel void @bad(ptr addrspace(1) %0)" ++ (if attrs.isEmpty then "" else " #0") ++
    " {\n  ret void\n}\ndefine ptx_kernel void @ok(ptr addrspace(1) %0) {\n  ret void\n}\n" ++
    (if es.isEmpty then "" else "!nvvm.annotations = !{" ++
      ", ".intercalate ((List.range es.length).map (s!"!{·}")) ++ "}\n") ++
    String.join (es.zipIdx.map fun (e, i) => s!"!{i} = !\{{e}}\n") ++
    (if attrs.isEmpty then "" else "attributes #0 = { " ++ attrs ++ " }\n")

/-- The entry `ptr @bad, !"k", i32 v`. -/
def onBad (k : String) (v : Nat) : String := s!"ptr @bad, !\"{k}\", i32 {v}"

/-- The module text `s` parses to with the attribute `a` added to the end of each of its
attribute groups: a module built otherwise, as the parser refuses a repeated string attribute in
one group (`Parser.attrs`); the error is the parser's. -/
def parseWith (s : String) (a : Attr) : Except String Module :=
  (parse (Target.nvptx.layoutLine ++ s).toUTF8).map fun m =>
    { m with attrGroups := m.attrGroups.map fun (k, ats) => (k, ats ++ [a]) }

/-- The importer's check (`Module.check`) of `parseWith s a`: `ok`, or its refusal. -/
def editedImportMsg (s : String) (a : Attr) : String :=
  match parseWith s a >>= (Module.check · "") with
  | .ok _ => "ok"
  | .error e => e

/-- `Func.check` of the function `@name` of `parseWith s a` (`parsedFnMsg` of that module). -/
def editedFnMsg (s name : String) (a : Attr) : String :=
  match parseWith s a with
  | .ok m => match m.funcs.toList.find? (·.name == name) with
    | some F => match F.check m with
      | .ok () => "ok"
      | .error e => MojoProofTest.SymLifetime.faultStr e
    | none => "no function"
  | .error e => e

-- PTX ISA 9.5, 11.5.3, `.reqntid`, Notes: "The .reqntid directive cannot be used in
-- conjunction with the .maxntid directive" (`ptxas` refuses the module). A kernel with any
-- `reqntid` key and any `maxntid` key, in two entries or in one, is refused at import and at the
-- start of every kernel of the module (`@ok` too), named (`MD.limitsWhy`); so is a key twice on
-- one kernel, at one value or two, in two entries or one (`llc` 15 reads the first value,
-- `llvm-as` 24 the last). Each key alone passes, as do `reqntidx` with `reqntidy`, `maxntidy`
-- with `maxntidz`, and `reqntidx` on `@bad` with `maxntidx` on `@ok`.
#guard hasText (importMsg (limitsText [onBad "reqntidx" 32, onBad "maxntidx" 64]))
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard hasText (parsedFnMsg (limitsText [onBad "reqntidx" 32, onBad "maxntidx" 64]) "ok")
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard hasText (parsedFnMsg (limitsText [onBad "reqntidx" 32, onBad "maxntidx" 64]) "bad")
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard hasText (importMsg (limitsText ["ptr @bad, !\"maxntidz\", i32 2, !\"reqntidy\", i32 1"]))
  "@bad has both launch limits"
#guard [(32, 64), (64, 32)].all fun (v, w) =>
  hasText (importMsg (limitsText [onBad "reqntidx" v, onBad "reqntidx" w]))
    "unsupported: the !nvvm.annotations entries on @bad give the key reqntidx twice" &&
  hasText (parsedFnMsg (limitsText [onBad "reqntidx" v, onBad "reqntidx" w]) "ok")
    "give the key reqntidx twice"
#guard hasText (importMsg (limitsText [onBad "maxntidx" 32, onBad "maxntidx" 32]))
  "give the key maxntidx twice"
#guard hasText (importMsg (limitsText ["ptr @bad, !\"maxntidy\", i32 2, !\"maxntidy\", i32 4"]))
  "give the key maxntidy twice"
#guard ["maxntidx", "maxntidy", "maxntidz", "reqntidx", "reqntidy", "reqntidz"].all fun k =>
  importMsg (limitsText [onBad k 32]) == "ok" && parsedFnMsg (limitsText [onBad k 32]) "ok" == "ok"
#guard importMsg (limitsText [onBad "reqntidx" 32, onBad "reqntidy" 2]) == "ok"
#guard importMsg (limitsText ["ptr @bad, !\"maxntidy\", i32 2, !\"maxntidz\", i32 2"]) == "ok"
#guard importMsg (limitsText [onBad "reqntidx" 32, "ptr @ok, !\"maxntidx\", i32 64"]) == "ok"

-- The same rule for the attributes `llvm-as` 24 makes of the entries (`"nvvm.reqntid"`,
-- `"nvvm.maxntid"`): the importer refuses `@bad` with both attributes, or one with an entry of the
-- other limit (the launch check refuses them at the launch of `@bad`, `Func.checkLaunch`), or with
-- either attribute twice, at one value or two, whose last value `llvm-as` 24 keeps
-- (`Func.strAttr` reads the first), in a module built otherwise (`editedImportMsg`: in one group
-- of a text the parser refuses the second); `"nvvm.reqntid"="32"` with `reqntidx 32` passes.
#guard hasText (importMsg (limitsText [] "\"nvvm.maxntid\"=\"64\" \"nvvm.reqntid\"=\"32\""))
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard hasText (importMsg (limitsText [onBad "maxntidx" 64] "\"nvvm.reqntid\"=\"32\""))
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard hasText (importMsg (limitsText [onBad "reqntidx" 32] "\"nvvm.maxntid\"=\"64\""))
  "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard [("32", "64"), ("64", "32"), ("32", "32")].all fun (v, w) =>
  hasText (editedImportMsg (limitsText [] s!"\"nvvm.maxntid\"=\"{v}\"") (.str "nvvm.maxntid" w))
    "unsupported: two \"nvvm.maxntid\" attributes of @bad"
#guard [("32", "64"), ("32", "32")].all fun (v, w) =>
  importMsg (limitsText [] s!"\"nvvm.maxntid\"=\"{v}\" \"nvvm.maxntid\"=\"{w}\"") ==
    "line 7: unsupported repeated attribute '\"nvvm.maxntid\"'"
#guard hasText (editedImportMsg (limitsText [onBad "reqntidx" 32] "\"nvvm.reqntid\"=\"32\"")
    (.str "nvvm.reqntid" "32")) "two \"nvvm.reqntid\" attributes of @bad"
#guard importMsg (limitsText [onBad "reqntidx" 32] "\"nvvm.reqntid\"=\"32\"") == "ok"
#guard importMsg (limitsText [] "\"nvvm.maxntid\"=\"64\"") == "ok"

-- The start of each kernel refuses them too, of `@bad` and of `@ok` beside it, by the importer's
-- one definition (`Module.limitsBad`, which `Module.mdBad` runs), its fault naming its class once:
-- `@bad` with both attributes, or with one and an entry of the other limit, or with either
-- attribute twice (`editedFnMsg`), at one value or two. One attribute, alone or with an entry
-- of its own limit, passes at the start of both kernels.
#guard [("\"nvvm.maxntid\"=\"64\" \"nvvm.reqntid\"=\"32\"", []),
    ("\"nvvm.reqntid\"=\"32\"", [onBad "maxntidx" 64]),
    ("\"nvvm.maxntid\"=\"64\"", [onBad "reqntidx" 32])].all fun (ats, es) =>
  ["ok", "bad"].all fun g => hasText (parsedFnMsg (limitsText es ats) g)
    "unsupported: @bad has both launch limits, reqntid and maxntid"
#guard [("maxntid", "64", "32"), ("maxntid", "32", "64"), ("reqntid", "32", "64"),
    ("reqntid", "32", "32")].all fun (k, v, w) =>
  ["ok", "bad"].all fun g =>
    hasText (editedFnMsg (limitsText [] s!"\"nvvm.{k}\"=\"{v}\"") g (.str s!"nvvm.{k}" w))
      s!"unsupported: two \"nvvm.{k}\" attributes of @bad"
/--
info: "unsupported: two \"nvvm.maxntid\" attributes of @bad, of which llvm-as 24 keeps the last
value and this library reads the first"
-/
#guard_msgs in
#eval editedFnMsg (limitsText [] "\"nvvm.maxntid\"=\"64\"") "ok" (.str "nvvm.maxntid" "32")
#guard [("\"nvvm.maxntid\"=\"64\"", []), ("\"nvvm.reqntid\"=\"32\"", []),
    ("\"nvvm.reqntid\"=\"32\"", [onBad "reqntidx" 32]),
    ("\"nvvm.maxntid\"=\"64\"", [onBad "maxntidx" 64])].all fun (ats, es) =>
  ["ok", "bad"].all fun g => parsedFnMsg (limitsText es ats) g == "ok"

/-- Program `P` with the attribute `a` added to the end of each of its attribute groups. -/
def addAttr (a : Attr) (P : Program) : Program :=
  { P with module := { P.module with
    attrGroups := P.module.attrGroups.map fun (k, ats) => (k, ats ++ [a]) } }

-- Runs (`runText`, whose `edit` adds the attribute after the importer's check): with
-- `"nvvm.maxntid"` at 64 then 32, the launch check alone admits a block of 64 threads (it reads
-- the first value, `Func.strAttr`) and the start of `@k` is refused; so is the start of `@ok`, the
-- first kernel, beside `@bad` with `"nvvm.maxntid"` and `"nvvm.reqntid"`. Each unedited text runs.
#guard (match parseWith ("define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
    attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n") (.str "nvvm.maxntid" "32") with
  | .ok m => launchMsg m 64
  | .error e => e) == "ok"
#guard (faults "two maxntid attributes at 64 threads" "attributes of @k, of which llvm-as 24 keeps"
  (runText ("define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
    attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n") 64 (fun p => [p])
    (edit := addAttr (.str "nvvm.maxntid" "32")))).isEmpty
#guard (runText ("define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
  attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n") 64 (fun p => [p])).isOk
#guard (faults "@ok beside @bad with both limits" "@bad has both launch limits, reqntid and maxntid"
  (runText ("define ptx_kernel void @ok(ptr addrspace(1) %0) {\n  ret void\n}\n\
    define ptx_kernel void @bad(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
    attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n") 32 (fun p => [p])
    (edit := addAttr (.str "nvvm.reqntid" "32")))).isEmpty
#guard (runText ("define ptx_kernel void @ok(ptr addrspace(1) %0) {\n  ret void\n}\n\
  define ptx_kernel void @bad(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
  attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n") 32 (fun p => [p])).isOk

/-- `@k` with the attribute group `#0 = { "nvvm.maxntid"="64" }`. -/
def max64 : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n  ret void\n}\n\
  attributes #0 = { \"nvvm.maxntid\"=\"64\" }\n"

/-- The attribute group `#k = { "nvvm.maxntid"="32" "nvvm.reqntid"="32" }`. -/
def both32 (k : Nat) : Nat × List Attr := (k, [.str "nvvm.maxntid" "32", .str "nvvm.reqntid" "32"])

/-- Program `P` with the attribute group `g` after its groups. -/
def addGroup (g : Nat × List Attr) (P : Program) : Program :=
  { P with module := { P.module with attrGroups := P.module.attrGroups.push g } }

/-- The module of `max64` with the attribute group `g` after its group. -/
def max64With (g : Nat × List Attr) : Module :=
  { textMod max64 with attrGroups := (textMod max64).attrGroups.push g }

-- An attribute group ID defined twice (`Module.groupsBad`, which `Module.mdBad` runs): `llvm-as`
-- 15 and 24 accept it and keep the last definition, and this library reads the first
-- (`Func.attrs`). The text parser refuses the text (`Module.twice`); built otherwise, `max64`'s
-- module with a second `#0` holding both limits at 32 is refused by the importer's check, at the
-- start of `@k` and at its launch of 64 threads, which the launch check alone admits. With the
-- second group at `#1` the module passes and the launch runs.
#guard importMsg (max64 ++ "attributes #0 = { \"nvvm.maxntid\"=\"32\" \"nvvm.reqntid\"=\"32\" }\n")
  == "'#0' defined twice"
#guard hasText (checkAtNvptx (max64With (both32 0))) "unsupported: the attribute group #0 is \
  defined twice, where LLVM's parser keeps the last definition; this library reads one"
#guard hasText (kMsg (max64With (both32 0))) "unsupported: the attribute group #0 is defined twice"
#guard launchMsg (max64With (both32 0)) 64 == "ok"
#guard (faults "a second #0 at 64 threads" "the attribute group #0 is defined twice"
  (runText max64 64 (fun p => [p]) (edit := addGroup (both32 0)))).isEmpty
#guard checkAtNvptx (max64With (both32 1)) == "ok"
#guard kMsg (max64With (both32 1)) == "ok"
#guard (runText max64 64 (fun p => [p]) (edit := addGroup (both32 1))).isOk

-- A group with no attributes, used or not: LLVM's parser refuses it ("attribute group has no
-- attributes", `llvm-as` 15 and 24), and so does this library's, at its line; built otherwise, the
-- importer's check and the start refuse it (`Module.groupsBad`), a kernel naming it or not. Two
-- kernels on distinct groups, with one limit each, pass at import and at the start of each.
#guard importMsg (max64 ++ "attributes #1 = { }\n") ==
  "line 5: not well formed: attribute group has no attributes (#1)"
#guard importMsg ("attributes #1 = { }\n" ++ max64) ==
  "line 1: not well formed: attribute group has no attributes (#1)"
#guard hasText (checkAtNvptx (max64With (1, [])))
  "not well formed: attribute group has no attributes (#1)"
#guard hasText (kMsg (max64With (1, []))) "attribute group has no attributes (#1)"
#guard hasText (kMsg { textMod max64 with attrGroups := #[(0, [])] })
  "unsupported: not well formed: attribute group has no attributes (#0)"
#guard hasText (StartAttrs.groupMsg []) "attribute group has no attributes (#0)"
#guard importMsg ("define ptx_kernel void @a() #0 {\n  ret void\n}\n\
  define ptx_kernel void @b() #1 {\n  ret void\n}\nattributes #0 = { \"nvvm.maxntid\"=\"64\" }\n\
  attributes #1 = { \"nvvm.reqntid\"=\"32\" }\n") == "ok"
#guard ["a", "b"].all fun g => parsedFnMsg ("define ptx_kernel void @a() #0 {\n  ret void\n}\n\
  define ptx_kernel void @b() #1 {\n  ret void\n}\nattributes #0 = { \"nvvm.maxntid\"=\"64\" }\n\
  attributes #1 = { \"nvvm.reqntid\"=\"32\" }\n") g == "ok"

/-- `max64` with the attribute group `#k = { "nvvm.maxntid"="64" }` after its group, at line 5. -/
def max64At (k : String) : String :=
  max64 ++ "attributes #" ++ k ++ " = { \"nvvm.maxntid\"=\"64\" }\n"

/-- The module of `max64` whose functions name the group `k`, with the group `#k = {
"nvvm.maxntid"="64" }` after its group when `defd`. -/
def groupAt (k : Nat) (defd : Bool) : Module :=
  let m := if defd then max64With (k, [.str "nvvm.maxntid" "64"]) else textMod max64
  { m with funcs := m.funcs.map fun f => { f with group := some k } }

/-- The module of `max64` with the metadata node `!k = !{}`, listed by the named metadata `!foo`
when `listed`. -/
def nodeAt (k : Nat) (listed : Bool) : Module :=
  { textMod max64 with mds := #[(k, .node [])], namedMD := if listed then #[("foo", [k])] else #[] }

/-- The importer's check's refusal of a group number of 2^32 or more (`Module.idsBad`). -/
def groupTooLarge : String := "unsupported: the attribute group number #4294967296 does not fit \
  32 bits, where llvm-as 15 and 24 read it modulo 2^32, as another group"

/-- The lexer's and the parser's refusal of a local `%4294967295` or a label `4294967295:`
(`Lexer.sigName`). -/
def noNum : String := "unsupported: '%4294967295', which llvm-as reads as no number"

-- Numbered IDs of 2^32 or more (`Lexer.idFits`): `llvm-as` 15.0.7 and 24.0.0git read such a
-- `%n`, `@n`, `n:` or `#n` as the number modulo 2^32 (both accept `max64At "4294967296"`, reading
-- `#4294967296` as `#0`, and read `@4294967296` as `@0`, `%4294967296` as `%0` and a label
-- `4294967296:` as `0:`), and refuse such a `!n` ("expected 32-bit integer (too large)"). This
-- library's lexer refuses each at its line. Each passes at 4294967295, except `%4294967295`,
-- `@4294967295` and a label `4294967295:` (`Lexer.sigName`), refused at their line: both
-- `llvm-as` refuse a reference to `%4294967295` ("use of undefined value '%4294967295'") and read
-- a block's `4294967295:` and an instruction's `%4294967295 = ...` as the next unnamed one;
-- 24.0.0git reads a defined `@4294967295` as the next unnamed global, 15.0.7 refuses it. So the
-- parser refuses an unnamed value after `%4294967294`.
#guard importMsg (max64At "4294967296") == "line 5: invalid value number 4294967296 (too large)"
#guard importMsg (max64At "18446744073709551616") ==
  "line 5: invalid value number 18446744073709551616 (too large)"
#guard importMsg (max64At "4294967295") == "ok"
#guard importMsg "define ptx_kernel void @k(ptr addrspace(1) %0) #4294967296 {\n  ret void\n}\n" ==
  "line 1: invalid value number 4294967296 (too large)"
#guard importMsg ("define ptx_kernel void @k(ptr addrspace(1) %0) #4294967295 {\n  ret void\n}\n\
  attributes #4294967295 = { \"nvvm.maxntid\"=\"64\" }\n") == "ok"
#guard importMsg "define ptx_kernel void @k(ptr addrspace(1) %4294967296) {\n  ret void\n}\n" ==
  "line 1: invalid value number 4294967296 (too large)"
#guard importMsg "define ptx_kernel void @k(ptr addrspace(1) %4294967295) {\nentry:\n\
  ret void\n}\n" == "line 1: " ++ noNum
#guard importMsg "define ptx_kernel void @k(ptr addrspace(1) %4294967294) {\nentry:\n\
  ret void\n}\n" == "ok"
#guard importMsg "define ptx_kernel void @k(ptr addrspace(1) %4294967294) {\n  ret void\n}\n" ==
  "line 2: unsupported: an unnamed value numbered 4294967295, after '%4294967294', which llvm-as \
  reads as no number"
#guard importMsg "@4294967296 = addrspace(1) global i32 0, align 4\n" ==
  "line 1: invalid value number 4294967296 (too large)"
#guard importMsg "@4294967295 = addrspace(1) global i32 0, align 4\n" ==
  "line 1: unsupported: '@4294967295', which llvm-as reads as no number"
#guard importMsg "@4294967294 = addrspace(1) global i32 0, align 4\n" == "ok"
#guard importMsg "define ptx_kernel void @k() {\n  br label %4294967296\n4294967296:\n\
  ret void\n}\n" ==
  "line 2: invalid value number 4294967296 (too large)"
#guard importMsg "define ptx_kernel void @k() {\n  br label %4294967295\n4294967295:\n\
  ret void\n}\n" == "line 2: " ++ noNum
#guard importMsg "define ptx_kernel void @k() {\n4294967295:\n  ret void\n}\n" ==
  "line 2: " ++ noNum
#guard importMsg "define ptx_kernel void @k() {\n  br label %4294967294\n4294967294:\n\
  ret void\n}\n" == "ok"
#guard importMsg "define ptx_kernel void @k() {\nentry:\n  %4294967295 = add i32 1, 1\n\
  ret void\n}\n" == "line 3: " ++ noNum
#guard importMsg "define ptx_kernel void @k() {\nentry:\n  %4294967294 = add i32 1, 1\n\
  add i32 1, 1\n  ret void\n}\n" == "line 4: unsupported: an unnamed value numbered 4294967295, \
  after '%4294967294', which llvm-as reads as no number"
#guard importMsg "define ptx_kernel void @k() {\nentry:\n  %4294967294 = add i32 1, 1\n\
  ret void\n}\n" == "ok"
#guard importMsg "!foo = !{!4294967296}\n!4294967296 = !{}\n" ==
  "line 1: expected 32-bit integer (too large): !4294967296"
#guard importMsg "!foo = !{!4294967295}\n!4294967295 = !{}\n" == "ok"
#guard importMsg "!foo = !{!0}\n!0 = !{!4294967296}\n" ==
  "line 2: expected 32-bit integer (too large): !4294967296"
#guard importMsg "!foo = !{!0}\n!0 = !{!4294967295}\n!4294967295 = !{}\n" == "ok"
#guard importMsg ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n  %2 = load i32, \
  ptr addrspace(1) %0, align 4, !invariant.load !4294967296\n  ret void\n}\n!4294967296 = !{}\n") ==
  "line 2: expected 32-bit integer (too large): !4294967296"
#guard importMsg ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n  %2 = load i32, \
  ptr addrspace(1) %0, align 4, !invariant.load !4294967295\n  ret void\n}\n!4294967295 = !{}\n") ==
  "ok"

-- Built otherwise (`Module.idsBad`, which `Module.mdBad` runs): `max64`'s module with a group
-- `#4294967296` after its group, with `@k` naming it or not, or with `@k` naming it undefined, is
-- refused by the importer's check and at the start of `@k`, and so is a run of 64 threads with
-- the group at `"nvvm.maxntid"="32"`, which LLVM would read as a second `#0` (whose last
-- definition it keeps) and the launch check alone admits; so is a node `!4294967296`, listed or
-- not. At 4294967295 each passes.
#guard checkAtNvptx (max64With (2 ^ 32, [.str "nvvm.maxntid" "64"])) == groupTooLarge
#guard hasText (kMsg (max64With (2 ^ 32, [.str "nvvm.maxntid" "64"]))) groupTooLarge
#guard [true, false].all fun d => checkAtNvptx (groupAt (2 ^ 32) d) == groupTooLarge &&
  hasText (kMsg (groupAt (2 ^ 32) d)) groupTooLarge
#guard launchMsg (max64With (2 ^ 32, [.str "nvvm.maxntid" "32"])) 64 == "ok"
#guard (faults "a #4294967296 at 64 threads" "the attribute group number #4294967296 does not fit"
  (runText max64 64 (fun p => [p]) (edit := addGroup (2 ^ 32, [.str "nvvm.maxntid" "32"])))).isEmpty
#guard [true, false].all fun l =>
  checkAtNvptx (nodeAt (2 ^ 32) l) == "not well formed: the metadata node number !4294967296 does \
    not fit 32 bits (llvm-as 15 and 24: \"expected 32-bit integer (too large)\")" &&
  hasText (kMsg (nodeAt (2 ^ 32) l)) "the metadata node number !4294967296 does not fit 32 bits"
#guard checkAtNvptx (max64With (2 ^ 32 - 1, [.str "nvvm.maxntid" "64"])) == "ok"
#guard checkAtNvptx (groupAt (2 ^ 32 - 1) true) == "ok" && kMsg (groupAt (2 ^ 32 - 1) true) == "ok"
#guard [true, false].all fun l => checkAtNvptx (nodeAt (2 ^ 32 - 1) l) == "ok" &&
  kMsg (nodeAt (2 ^ 32 - 1) l) == "ok"
#guard (runText max64 64 (fun p => [p])
  (edit := addGroup (2 ^ 32 - 1, [.str "nvvm.maxntid" "64"]))).isOk

/-- A function that names no attribute group has no function attributes, in every module
(`Func.attrs_groupMap`). -/
theorem attrs_noGroup (md : Module) (fn : Func) (h : fn.group = none) : fn.attrs md = [] := by
  simp [Func.attrs_groupMap, h]

/-- The kernel `@k` storing the result of its call to `define i32 @h()`, a function of the
default calling convention, with the `!nvvm.annotations` entry `!0 = !{e}`. -/
def callerText (e : String) : String :=
  "define i32 @h() {\n  ret i32 7\n}\n" ++
    spaceKernel "  %v = call i32 @h()\n  store i32 %v, ptr addrspace(1) %0, align 4\n" ++
    "!nvvm.annotations = !{!0}\n!0 = !{" ++ e ++ "}\n"

/-- The words of the refusal of an `!nvvm.annotations` entry `!0` on `@g`, no `ptx_kernel`
definition (`MD.namedWhy`). -/
def notKernel (g : String) : String :=
  s!"the !nvvm.annotations entry !0 on @{g}, which is no ptx_kernel definition of this module"

-- PTX ISA 9.5, 11.3.1-2 and 11.5.2-3: a kernel is an `.entry`, which has no return parameter
-- (a `.func` has one), and `.maxntid` and `.reqntid` are a kernel's directives. `llvm-as` 24
-- gives `define i32 @h()` annotated `kernel` the `ptx_kernel` calling convention and keeps `@k`'s
-- call to it and the use of its `i32` result (its verifier says nothing), and drops `reqntidx` on
-- a variable. An entry whose global is no `ptx_kernel` definition is refused, named, at import
-- and at the start (`Func.check` of the caller, and of the callee): `kernel` on `@h`, `kernel` on
-- a `void` function, `reqntidx` on a shared variable and `maxntidx` on a function of the default
-- calling convention; the same keys on `@k` pass (above), and so does `callerText` with `kernel`
-- on `@k`.
#guard importMsg (callerText "ptr @k, !\"kernel\", i32 1") == "ok"
#guard parsedFnMsg (callerText "ptr @k, !\"kernel\", i32 1") "h" == "ok"
#guard hasText (importMsg (callerText "ptr @h, !\"kernel\", i32 1"))
  ("unsupported: " ++ notKernel "h")
#guard hasText (parsedFnMsg (callerText "ptr @h, !\"kernel\", i32 1") "k") (notKernel "h")
#guard hasText (parsedFnMsg (callerText "ptr @h, !\"kernel\", i32 1") "h") (notKernel "h")
#guard hasText (importMsg ("define void @h() {\n  ret void\n}\n" ++
  annText "ptr @h, !\"kernel\", i32 1")) ("unsupported: " ++ notKernel "h")
#guard hasText (parsedFnMsg ("define void @h() {\n  ret void\n}\n" ++
  annText "ptr @h, !\"kernel\", i32 1") "k") (notKernel "h")
#guard hasText (importMsg ("@s = addrspace(3) global i32 undef, align 4\n" ++
  annText "ptr addrspace(3) @s, !\"reqntidx\", i32 1")) ("unsupported: " ++ notKernel "s")
#guard hasText (parsedFnMsg ("@s = addrspace(3) global i32 undef, align 4\n" ++
  annText "ptr addrspace(3) @s, !\"reqntidx\", i32 1") "k") (notKernel "s")
#guard hasText (importMsg ("define void @d() {\n  ret void\n}\n" ++
  annText "ptr @d, !\"maxntidx\", i32 64")) ("unsupported: " ++ notKernel "d")
#guard hasText (parsedFnMsg ("define void @d() {\n  ret void\n}\n" ++
  annText "ptr @d, !\"maxntidx\", i32 64") "k") (notKernel "d")

-- LangRef, "Named Metadata": "\"\xx\" type escapes are still valid, which allows any character to
-- be part of a name": `!ro\6ft` lexes to the name `root` (and so passes, and is `!root` defined
-- twice with it), `!\31x` to `1x`, `!llvm\2Elinker.options` to `llvm.linker.options`
-- (unsupported, as `!llvm.linker.options` is); a `\` before no two hex digits and no `\` is the
-- byte `\`, as LLVM's lexer keeps it, so `!a\zz` is the name `a\zz` (and `!a\5Czz` too); the
-- printer writes each name back so that it lexes to itself (`Printer.mdName`).
#guard (parse (spaceKernel "" ++ "!ro\\6ft = !{!0}\n!0 = !{}\n").toUTF8).toOption.map
  (·.namedMD.toList.map (·.1)) == some ["root"]
#guard importMsg (spaceKernel "" ++ "!ro\\6ft = !{!0}\n!0 = !{}\n") == "ok"
#guard parsedFnMsg (spaceKernel "" ++ "!ro\\6ft = !{!0}\n!0 = !{}\n") "k" == "ok"
#guard importMsg (spaceKernel "" ++ "!root = !{!0}\n!ro\\6ft = !{!0}\n!0 = !{}\n") != "ok"
#guard (parse (spaceKernel "" ++ "!\\31x = !{!0}\n!0 = !{}\n").toUTF8).toOption.map
  (·.namedMD.toList.map (·.1)) == some ["1x"]
#guard hasText (importMsg (spaceKernel "" ++
    "!llvm\\2Elinker.options = !{!0}\n!0 = !{!\"x\"}\n"))
  "unsupported: the named metadata !llvm.linker.options"
#guard (parse (spaceKernel "" ++ "!a\\zz = !{!0}\n!0 = !{}\n").toUTF8).toOption.map
  (·.namedMD.toList.map (·.1)) == some ["a\\zz"]
#guard importMsg (spaceKernel "" ++ "!a\\zz = !{!0}\n!0 = !{}\n") == "ok"
#guard parsedFnMsg (spaceKernel "" ++ "!a\\zz = !{!0}\n!0 = !{}\n") "k" == "ok"
#guard importMsg (spaceKernel "" ++ "!a\\zz = !{!0}\n!a\\5Czz = !{!0}\n!0 = !{}\n") != "ok"
#guard Printer.mdName "root" == "root"
#guard Printer.mdName "1x" == "\\31x"
#guard Printer.mdName "a b\\" == "a\\20b\\5C"
#guard (parse (spaceKernel "" ++ "!" ++ Printer.mdName "a b\\" ++ " = !{!0}\n!0 = !{}\n").toUTF8
  ).toOption.map (·.namedMD.toList.map (·.1)) == some ["a b\\"]
#guard Printer.mdName "a\\zz" == "a\\5Czz"
#guard (parse (spaceKernel "" ++ "!" ++ Printer.mdName "a\\zz" ++ " = !{!0}\n!0 = !{}\n").toUTF8
  ).toOption.map (·.namedMD.toList.map (·.1)) == some ["a\\zz"]

/-- `ptr getelementptr ({ i32 }, ptr null, i32 0, <t> 0)`: a GEP constant whose struct index is
written at type `t`. -/
def gepAt (t : Ty) : TValue :=
  ⟨.ptr 0, .gep {} (.struct [.int 32]) ⟨.ptr 0, .null⟩ [⟨.int 32, .int 0⟩, ⟨t, .int 0⟩]⟩

/-- The module of `spaceKernel ""` with the global `@g` initialized by `v`. -/
def initMod (v : TValue) : Module :=
  { textMod (spaceKernel "") with
    globals := #[⟨"g", ["internal"], 1, false, v.1, some v.2, some 8⟩] }

-- LangRef, "getelementptr": "When indexing into a (optionally packed) structure, only i32
-- integer constants are allowed". An `i64` struct index in a node or an initializer is refused at
-- import and at the start, named; `i32 0` passes.
#guard hasText (checkAtNvptx (mdMod #[] #[(0, .node [.val (gepAt (.int 64))])]))
  "a getelementptr constant: unsupported getelementptr struct index"
#guard hasText (kMsg (mdMod #[] #[(0, .node [.val (gepAt (.int 64))])]))
  "a getelementptr constant: unsupported getelementptr struct index"
#guard hasText (checkAtNvptx (initMod (gepAt (.int 64)))) "the initializer of global '@g'"
#guard hasText (kMsg (initMod (gepAt (.int 64)))) "a getelementptr constant"
#guard checkAtNvptx (mdMod #[] #[(0, .node [.val (gepAt (.int 32))])]) == "ok"
#guard kMsg (mdMod #[] #[(0, .node [.val (gepAt (.int 32))])]) == "ok"
#guard checkAtNvptx (initMod (gepAt (.int 32))) == "ok"
#guard kMsg (initMod (gepAt (.int 32))) == "ok"

-- Every `target datalayout` is checked as read (LLVM 15's `llvm-as` refuses an invalid one
-- followed by a valid one); of two valid ones the last is the module's.
#guard hasText (importMsg ("target datalayout = \"e--i32:32\"\ntarget datalayout = \"e\"\n" ++
  spaceKernel "")) "Each specification starts with a letter"
#guard importMsg (s!"target datalayout = \"e\"\ntarget datalayout = \"{nvptxLayout}\"\n" ++
  spaceKernel "") == "ok"
#guard (textMod (s!"target datalayout = \"e\"\ntarget datalayout = \"{nvptxLayout}\"\n" ++
  spaceKernel "")).datalayout == some nvptxLayout

/-- A kernel storing the `float` spelled `sp` through its buffer. -/
def storeF (sp : String) : String :=
  spaceKernel s!"  store float {sp}, ptr addrspace(1) %0, align 4\n"

-- LangRef, "Simple Constants": a decimal float's sign is optional, and "The decimal point is
-- required, as is one or more leading digits before the decimal point". `+1.0` is `1.0`, and
-- prints and reads back as itself; `+1` (no float) is refused, as LLVM's lexer refuses it; the
-- structured `.5` is refused at import and at the start.
#guard importMsg (storeF "+1.0") == "ok"
#guard textMod (storeF "+1.0") == textMod (storeF "1.0")
#guard match parse (print (textMod (storeF "+1.0"))).toUTF8 with
  | .ok m' => m' == textMod (storeF "1.0")
  | .error _ => false
#guard hasText (importMsg (spaceKernel "  store i32 +1, ptr addrspace(1) %0, align 4\n"))
  "a '+' before an integer"
#guard !(FloatLit.dec false "" "5" 0).fits .float && (FloatLit.dec false "0" "5" 0).fits .float
#guard hasText
  (checkAtNvptx (mdMod #[] #[(0, .node [.val ⟨.fp .float, .float (.dec false "" "5" 0)⟩])]))
  "the metadata node !0"
#guard kMsg (mdMod #[] #[(0, .node [.val ⟨.fp .float, .float (.dec false "" "5" 0)⟩])]) != "ok"
#guard checkAtNvptx (mdMod #[] #[(0, .node [.val ⟨.fp .float, .float (.dec false "0" "5" 0)⟩])]) ==
  "ok"

/-- A kernel storing the `<t>` spelled `sp` through its buffer. -/
def storeI (t sp : String) : String :=
  spaceKernel s!"  store {t} {sp}, ptr addrspace(1) %0, align 4\n"

-- LangRef, "Simple Constants", `u0x…` and `s0x…`, as `llvm-as` reads them (the digits at their
-- active bits, signed for `s0x`): `i8 s0x7F` is `-1`, `i32 u0xFF` is `255`, `i32 s0x80` is
-- `-128`, `i32 s0x0` is `0`.
#guard textMod (storeI "i8" "s0x7F") == textMod (storeI "i8" "-1")
#guard textMod (storeI "i32" "u0xFF") == textMod (storeI "i32" "255")
#guard textMod (storeI "i32" "s0x80") == textMod (storeI "i32" "-128")
#guard textMod (storeI "i32" "s0x0") == textMod (storeI "i32" "0")
#guard importMsg (storeI "i32" "u0xFF") == "ok"

/-- On an imported program, the registry looks no declared `llvm.lifetime.end.p0` up to
`.lifetime true`: the end marker is not read as the start marker. -/
example {m : Module} {sha : String} {P : Program} (h : m.check sha = .ok P) {f : Func}
    (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty) (hn : f.name = "llvm.lifetime.end.p0") :
    P.intrinsics.lookup f.name ≠ some (.lifetime true) := fun hl => by
  have he := (Module.check_lookup_lifetime h hf hb).1 hl
  rw [hn] at he
  exact absurd he (by decide)

/-! ## Many kernels, each on its own attribute group

The start reads the functions' target attributes (`Module.cpuMixed`, `Func.targetBad`) in one map
of the module's attribute groups (`Module.groupMap`, `Func.attrsIn`), built once a check: at 200
kernels, each on its own group, the verdicts are those of each kernel's own group. -/

/-- `n` kernels `@k<i>`, kernel `i` on its own attribute group `#i` holding
`"nvvm.maxntid"="64"` and then the text `extra i`. -/
def manyGroups (n : Nat) (extra : Nat → String := fun _ => "") : String :=
  String.join ((List.range n).map fun i =>
    s!"define ptx_kernel void @k{i}(ptr addrspace(1) %0) #{i} \{\n  ret void\n}\n") ++
  String.join ((List.range n).map fun i =>
    s!"attributes #{i} = \{ \"nvvm.maxntid\"=\"64\"{extra i} }\n")

/-- The string attribute `"key"="v"` after a space. -/
def strAt (key v : String) : String := s!" \"{key}\"=\"{v}\""

/-- The target and the PTX ISA version bound (`Module.cpu`, `Module.ptxBound`) of the module that
`textMod` reads from the text `s`. -/
def targetOf (s : String) : Option String × Option Nat :=
  let m := textMod s
  (m.cpu, m.ptxBound)

#guard importMsg (manyGroups 200) == "ok"
#guard parsedFnMsg (manyGroups 200) "k0" == "ok" && parsedFnMsg (manyGroups 200) "k199" == "ok"
-- one target on every kernel: started; the last kernel's group naming another: refused
#guard parsedFnMsg (manyGroups 200 fun _ => strAt "target-cpu" "sm_80") "k0" == "ok"
#guard hasText (parsedFnMsg (manyGroups 200 fun i =>
    strAt "target-cpu" (if i == 199 then "sm_90" else "sm_80")) "k0")
  "functions with different target-cpu values"
-- the last kernel's group: a target of no `.target` name, two "target-cpu"; two +ptx versions
#guard hasText (parsedFnMsg (manyGroups 200 fun i =>
    if i == 199 then strAt "target-cpu" "gfx90a" else "") "k0")
  "target-cpu \"gfx90a\" of @k199, which names no target"
#guard hasText (editedFnMsg (manyGroups 200 fun i =>
    if i == 199 then strAt "target-cpu" "sm_80" else "") "k0" (.str "target-cpu" "sm_80"))
  "two \"target-cpu\" attributes of @k199"
#guard hasText (parsedFnMsg (manyGroups 200 fun i =>
    strAt "target-features" (if i == 199 then "+ptx81" else "+ptx80")) "k0")
  "two different +ptxNN target features"
-- the module's target and bound: none with none stated; one target on every group, with the
-- version that introduced it or a larger +ptx; a target on the last group alone; two targets
#guard targetOf (manyGroups 200) == (none, none)
#guard targetOf (manyGroups 200 fun _ => strAt "target-cpu" "sm_80") == (some "sm_80", some 70)
#guard targetOf (manyGroups 200 fun _ => strAt "target-cpu" "sm_80" ++
    strAt "target-features" "+ptx81") == (some "sm_80", some 81)
#guard targetOf (manyGroups 200 fun i => if i == 199 then strAt "target-cpu" "sm_90" else "") ==
  (some "sm_90", some 78)
#guard targetOf (manyGroups 200 fun i =>
    strAt "target-cpu" (if i == 199 then "sm_90" else "sm_80")) == (none, none)

end MojoProofTest.ImportText
