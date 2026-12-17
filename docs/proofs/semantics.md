# The semantics: undefined behavior, unsupported operations and the importer's refusals

This page continues the semantics section of [What is proved](../proved.md): what the semantics
makes undefined behavior or unsupported, and what the importer refuses.

A copy with no placed address, or whose type has padding bytes or padding bits (an integer whose
width, or a vector whose total bits, is not a multiple of 8, alone or in a struct or array: LangRef
copies the bytes, the semantics re-encodes the typed value), or whose type holds a vector of
elements narrower than a byte, which the semantics does not store (`Layout.encodes`), is unsupported
with the type named (`Layout.dense`, `byvalRefusal`).

A store to a stack object outside its lifetime, and every access to a returned frame's object, is
undefined behavior (`Mem.check`); a load from an `alloca` outside its lifetime, poison in LangRef,
is undefined behavior with `!noundef` and unsupported without it, whether the `alloca` is the
loading function's or a caller's still on the call stack (`deadLoad`, `Frame.outer`;
[TRUST.md](../TRUST.md) T7). The address of a pointer to no block is unsupported (`Mem.addr`: its
`ptrtoint`, its `icmp`, a `nonnull` or `align` attribute given it). A `getelementptr` of such a
pointer with no flag, or with every index zero, gives its pointer; with `inbounds` and a nonzero
index it gives poison (`gepPtr`). An `addrspacecast` of `poison` gives `poison`; between two named
spaces, or from a named space not its block's, it is unsupported (`Mem.castFrom`); else one of a
pointer at offset 0 or a byte of its block (`Block.within`) gives the pointer to `ptr` or the
block's space and `poison` to a space whose window is disjoint (`spacesApart`); every other cast,
block 0's to `ptr` too, is unsupported (`Mem.castSpace`; LangRef, "'addrspacecast .. to'
Instruction"; PTX ISA 9.5 sections 6.4.1.1 and 9.7.10.23). These windows are PTX's: a module whose
triple is not NVPTX's (the AMDGPU one) holding an `addrspacecast`, as an instruction or inside a
constant, in a global, a metadata node or a function, is unsupported at import
(`Module.offTargetBad`), and so is one at the start, or a function started that holds one
(`Module.offTargetAt`, through `Func.targetBad`), and an intrinsic declaration, at the check of
its call, that holds what `Module.offTargetAt` refuses (as `"target-cpu"` in its attribute group),
or whose module does (`Func.check`).

A `getelementptr` whose indices are all zero by their own values (before the conversion to the index
width) gives its base pointer itself, its offset as it is; an index conversion that loses its value,
and an offset product or running sum outside the index width's range, is poison under `nusw`,
`inbounds` or `nuw` whether the base has an address or not (decided before the address); a store of
a whole poison or `undef` value of a type the semantics does not store (`Layout.encodes`) is refused
as a defined value is; the start runs the module's kernel definition of the kernel's name
(`Program.entry`: the first function of that name, if it has a kernel calling convention,
`Func.kernel`, which is `ptx_kernel` or `amdgpu_kernel`, and a body), never the given function,
and refuses the launch (`.unsupported`) when the module has none, or when that definition's
convention is of another target than the module's triple (`Func.check`, by
`Module.foreignConv`: a kernel starts as `ptx_kernel` in an NVPTX module and as `amdgpu_kernel`
in an AMDGPU one, as the importer accepts them), or when a function of the module is a
declaration named with another target's intrinsic prefix: in a module whose triple is not
NVPTX's, a `llvm.nvvm.` name (`Func.check`, by `Module.foreignDecl`, the importer's rule), which
the check of a declaration at its call refuses too; in an NVPTX module, an `llvm.amdgcn.` name,
which declares no member there (`Func.declares` matches a member's AMDGPU name,
`Intrinsic.amdName`, only off NVPTX), so `Func.declBad` refuses it at the start and the check at
its call, with no comparison against another target's intrinsic prefix on the NVPTX path (the
one AMDGPU name `Func.declBad` gives its own reason, `llvm.amdgcn.readfirstlane.i32`, is compared
as a whole name) ([TRUST.md](../TRUST.md) T19); a theorem about the given function's body
takes the premise `hfn :
prog.entry fn.name = some fn`, which a concrete module meets by `mojo_entry` (`rfl`, else `rfl` at
all transparency, as at a module built by `Array.map`; MojoProof/Sym/Entry.lean).

An access whose offset is outside its block but whose reduced address is inside it is refused
([TRUST.md](../TRUST.md) T7). An access in address space 0 at generic address 0 is undefined
behavior (`Mem.check`; [TRUST.md](../TRUST.md) T7), and a kernel theorem's buffers are blocks other
than 0 at generic addresses other than 0 (`Mem.Buffer`). Allocas, shared blocks and byval copies are
placed at generic addresses other than 0 (`place`). An `alloca` that no address of its space and the
generic space can hold is undefined behavior (`Layout.allocaFits`, checked before the allocation),
and a shared block that none can hold refuses the start (`sharedCheck`); the check is exact
(`placeable_of_placed`: when the fallback address is not placed, no aligned address is).

An alignment of 0, or none, is the type's ABI alignment (`Layout.alignOf`). A type with no size
(`Ty.noSize`: `void`, `label`, `metadata`, function types, and the vectors, arrays and structs
holding one) as an instruction's operand or result, a terminator's operand, a GEP's source type, a
parameter's type or type attribute (`byval`, `sret`, ...) or a global's type, a `phi` in the entry
block, and an alignment that is not a power of two at most `2 ^ 32` (0 allowed on an instruction or
global: the ABI alignment), are refused at import (`Module.check`, the parser).

A lifetime marker takes one operand written at type `ptr`, poison or a value an `alloca` of the
function defines (`Func.lifetimeOk`, `lifetimeArg`); every struct index of a `getelementptr` is an
`i32` constant (a number or `zeroinitializer`: `Value.intConst`) below the struct's field count (the
importer, `Func.check` by `Func.gepsOk` and the evaluator's `gepSteps` refuse any other and never
truncate one) and selects its field by its value; a `select` has arms of one first-class type, a
condition `i1` or `<n x i1>` with arms of `n` lanes, and no fast-math flag but `contract` on a
floating-point result (`Ty.floating`: LangRef's floating-point types, scalars and vectors of them,
arrays of them nested to any depth and homogeneous literal structs of them), whose value is the
flagless one; its result keeps its chosen arm's `fmul contract` operands, lane by lane for a vector
condition (`selectProd`, [TRUST.md](../TRUST.md) T9; the semantics contracts nothing else, and every
result about a program assumes that the code generator performs no other contraction, T9: neither
along another path from an `fmul contract` result to an `fadd` or `fsub contract`, such as a `phi`,
memory, an aggregate or vector element instruction or a call, nor with a multiply a rewrite creates,
such as an `fdiv` by a constant of exact reciprocal); and a call of `llvm.vector.extract` has an
`i64` constant index (`Value.intConst`: a number or `zeroinitializer`), a multiple of the result's
length with the result inside the source.

The importer refuses a module with any other `select` or `llvm.vector.extract` call, an operand
not of the class its position takes, or a `switch` on a non-integer (`Inst.operandBad`,
`Term.classBad`), or a `ret void` in a non-`void` function or a `ret` with a value in a `void` one
(`Term.retBad`), in any function, called or not, naming the function, block and statement or
terminator (`Module.check` by `Func.staticBadAt`), and the semantics at a launch and at each call
(`Func.check` by `Func.staticBad`, reachable or not). The parser numbers unnamed values by LLVM's
counter and refuses a number below it, and an `extractvalue` or `insertvalue` with no index.

Before the typing, the importer refuses a function with a local that no parameter or statement
defines, a use whose definition does not dominate it in a block the entry reaches (a `phi`'s
incoming value at the end of its predecessor; `Func.dominance`), a result name on a `store` or a
`void` call, or a statement other than a `store` whose written types give its result no type, such
as a `getelementptr` whose vector arguments have different lane counts (`Func.defBad`, `gepTy`), so
every local it types is defined and dominating.

It then types every operand (`Func.typeBad`): a register at its definition's type (a parameter's, or
`Inst.resTy` of its defining statement), a constant at its written type at every depth (a constant
`getelementptr` at `gepTy`'s type, a global at its declared address space, and a name that no global
or function of the module declares refused: `Module.spaces`), every call of a named function at its
callee's signature (argument count, argument and result types), an `insertvalue`'s value at the
member its indices reach, the indices within the aggregate (`Ty.atIndices`), an `insertelement`'s
element at the vector's element type and its index at an integer type, an `extractelement`'s index
at an integer type, a `shufflevector`'s second vector at the first's type and its mask at a vector
of `i32`, and a `ret` at the function's result type, each refusal naming the function, block,
statement or terminator, operand and both types; each global's initializer is a constant with no
local or refused constant expression, typed at the global's written type (`Module.initBad`, in
`Module.check` and at the start); `true` and `false` are only `i1`s (`Parser.valueAt`, a `switch`
case too, where `zeroinitializer` is 0); a metadata node number (below 2^32) and a named metadata
are each defined once, each numbered definition is a node, every reference, from a named metadata,
inside a node at any depth or from an attachment, names a defined node (a later one or a cycle
included), no statement has two attachments of one kind, each `!llvm.module.flags` operand is a
module flag, not of behavior 3 (Require), of an identifier and value `MD.flagRuleWhy` admits
(`MD.flagsWhy`), each `!nvvm.annotations` entry is one `MD.annot` reads, on a kernel definition
of the module (`Func.kernel`; `kernel` makes no function a kernel), no kernel, of either
convention, has both limits or a key or limit attribute twice (`Module.limitsBad`), a module whose
triple is not NVPTX's has no `nvvm.` named metadata and no `nvvm.` attribute, NVPTX's annotations
and launch limits, in an attribute group or on a result, parameter or call argument of any
function (`Module.offTargetBad`, `Func.placedAttrs`; at the start, in the module and in the
function started, through `Func.targetBad`), no attribute group is empty, repeated or numbered
2^32 or more (`Module.groupsBad`, `Module.idsBad`), no numbered global or function name is one the
lexer refuses or reads as another, or below the one before it (`Module.globNumsBad`; the
importer's check alone, `Module.namesBad`, refuses a local name so too, counting each unnamed result
(`Parser.hasResult`), and an empty name, one with a NUL (`Lexer.nameBad`), a local the name table
lacks, and a name two globals or functions, or two of a function's locals, share), no named
metadata has the empty name, and no other has the prefix `llvm.` (`MD.namedWhy`), and no node holds a refused constant, a
`getelementptr` struct index that is no `i32` constant below the struct's field count included
(`Module.mdBad`, `gepIdxWhy`); only `!invariant.load` and `!noundef` are read, on a load
(`MD.readKinds`, `Inst.loadMdWhy`: another kind, `!invariant.load` on a call and `!noundef` on a
`phi` are unsupported) and name an empty node (`Func.loadMdBad`, the start too;
`Func.loadMd_empty`); a vector has fewer than 2^32 lanes and an array fewer than 2^64 elements
(`Ty.langBad`); a float literal is read at its type (`Sem.litOk`, the start too; LangRef, "Simple
Constants"): a decimal one, with an optional sign and at least one digit before the point
(`FloatLit.fits`), rounds to nearest, ties to even, and is refused only if it overflows to infinity
or a nonzero value rounds to zero; a legacy `0x` one (a `double`'s bits) is allowed only at `float`
and `double` and must convert exactly; the named specials (`+inf`, `-qnan`) are kept as written
(`FloatLit.special`) at every float type. An integer may be written `u0x…` or `s0x…`, read at its
digits' active bits, signed for `s0x` (`i8 s0x7F` is `-1`), then at the operand's type as a decimal
one.

The importer refuses a function with blocks named in the namespace `llvm.`, which LangRef reserves
for intrinsics, and every global variable in it, defined or external, which LangRef reserves for
LLVM's own variables, a declaration of a linkage other than `external` or `extern_weak`, repeated or
misordered linkage, visibility and function keywords, `internal` or `private` with a visibility but
`default` (the start too: `Module.reservedBad`, `Module.declLinkBad`, `Parser.linkKwsBad`), and a
data layout LangRef's "Data Layout" or LLVM's parser refuses (`Layout.whyBad`, every field, the
start too: a float size no floating-point type has, an alignment or mangling style outside
LangRef's, a native width outside [1,2^24), where LangRef gives no bound and LLVM 24's `llvm-as`
says "size must be a non-zero 24-bit integer"),
or with an empty specification, a written pointer address space 0 (`p0:…`; `A0`, `P0` and `G0`
pass) or a written stack alignment 0 (`S0`; an omitted `S` is unspecified; `Layout.parse`),
in every `target datalayout` line, each checked at its line, the last one the module's
(`Parser.top`, as LLVM 15's `llvm-as`); an integer width with no entry, `i1` included, takes the
next larger entry's alignment, else the largest
entry's (`i128` takes `i64`'s at LangRef's defaults; `Layout.intAlign`); a layout
that differs from each of its target's layouts (`Module.target?`: NVPTX's or AMDGPU's, by the
triple) at a field LangRef's "Data Layout" defines (`Target.layoutBad`, the native widths in
order, at every module; a module with no layout line is read at LangRef's defaults and refused); a call that passes anything but a constant at an
intrinsic's immediate position (the flag of `ctlz` and `cttz`, the index of `vector.extract`, the
operand of
`cp.async.wait.group`: `Intrinsic.immMembers` at the declaration's types; and each parameter its
declaration marks `immarg`), in every block, a call with an argument written `immarg` at the call
site, and a defined function with a parameter marked `immarg`, which LangRef allows on intrinsic
declarations only (`Module.check`); a branch or `switch` to no block, two `switch` cases of one
value at the condition's width, a `phi` after its block's first other statement (in every block), a
`phi` pair of no block or of a block that does not branch to it, a predecessor with no pair or with
pairs not one per edge, and two pairs of one predecessor whose values differ at the `phi`'s type
(`Ty.sameConst`: integers by value at the width, floats by their bits, `null` and `zeroinitializer`
as the zero, written lists element by element and a uniform constant (`zeroinitializer`, `undef`,
`poison`, `splat`) by its one element, without expanding any constant, a uniform float element
decoded once when it decodes (`Ty.normConst`), so in time linear in the written size plus one
decoding of each written constant (one that does not decode, such as a decimal that overflows its
type, is compared as written, and each of the `n` comparisons tries to decode it again), and for a
uniform integer constant of `n` elements also `n` reductions of its element at the element width
(`Ty.sameConst`); at a type of no elements zero, `undef` and `poison` are three values; `undef`,
`poison`, registers and constant expressions otherwise as written) (`Func.cfgBad`; the dominance is
computed only after it passes); a `shufflevector` mask that is not a constant vector or `splat` of
`i32` elements below twice the lane count, `poison` or `undef`, one per lane (`Value.maskBad`); a
`getelementptr` index of no integer or vector-of-integers type, at a struct step anything but an
`i32` constant or a vector of one such constant, and any index after the walk reaches a type that is
no array, vector or struct, in an instruction or a constant expression (`gepTy`, `gepStop`); a cast,
instruction or constant, that LangRef does not allow between its types, `bitcast` between `ptr` and
`<1 x ptr>` of one address space being allowed (`castWhy`) and running both ways on every pointer,
null and `poison` included (`bitcast`, `Val.lane0`); and an intrinsic used as a value
(`Module.spaces`).

Unnamed results, parameters and blocks import through `mojo_import`: the printer prints every name,
and the token check puts in the names the text leaves out and the spellings the printer changes
where the parser reports them, and leaves out there the tokens the parser does not keep (a call's
`tail` marker and attribute group `#n`, `unnamed_addr`; `parseTokens`, `St.spell`, `St.drop`), the
only three normalizations.
Numbered names are read by value (`%00` is `%0`) and refused from 2^32 (`Lexer.idFits`) and at
2^32 - 1 (`Lexer.sigName`); a name or label of a minus sign and digits (`%-0`, `-0:`) is the
name of those characters, as LLVM's lexer reads it, never the
number of its digits; a quoted label (`"1_2":`) is a named block, refused when empty, with a NUL or
all digits (`Lexer.quotedBad`); a colon not written right after a name is refused. In a quoted string and a metadata name, `\\` is `\`, `\` and two
hexadecimal digits is that byte, and any other `\` is the byte `\` (LLVM's `UnEscapeLexed`;
`lexString`, `mdNameOf`); a metadata name that is not UTF-8 (`!\FF`) is refused.
An error's line counts the LFs before it, quotes included: for a string or quoted name that is
not UTF-8, its closing quote's; for an unterminated one, the end of the file's (`lexString`); for
a metadata name that is not UTF-8, its `!`'s; for a quoted name that `quotedBad`
refuses, its sigil's, and for a quoted label (`"\00":`), its opening quote's; inside an
unterminated `/*` comment, the opening's (`Lexer.lean:365`).

A valueless string parameter attribute (`"nvvm.grid_constant"`) parses and prints back; the
semantics refuses it in a run. `getelementptr` sign-extends or truncates each array or vector index
to the index width, and converts a struct field's byte offset, its index selecting the field; `nuw`
then reads it unsigned there, and a truncation losing its unsigned value or a product or running sum
past the unsigned range is poison (`gepPtr`). `volatile` accesses, string attributes other than
those of `strAttrs`, and a launch with another number of arguments than the kernel's parameters or a
block beyond its `nvvm.maxntid` (the product of its sides) or `nvvm.reqntid` (each side), given as
string attributes or as `i32` `!nvvm.annotations` entries (`MD.annot`), are unsupported
(`Func.checkLaunch`).
`griddepcontrol.wait` and `griddepcontrol.launch_dependents` do nothing: a launch is one grid with
no prerequisite or dependent grid in flight.

This library takes one target and one PTX ISA version per module (PTX allows several `.target`
architectures), and reads `"target-cpu"` and `"target-features"` as NVPTX's: in a module whose
triple is not NVPTX's either attribute is unsupported (`Module.offTargetBad`; the gfx942 files
write neither). A module whose functions give different `"target-cpu"` values, or different `+ptxNN`
items of `"target-features"`, is unsupported (`Module.cpuMixed`, `Func.ptxs`); so is one in which a
function's attribute group gives `"target-cpu"` or `"target-features"` twice, one with a `+ptx` item
that names no feature of the pinned NVPTX backend (Mojo 1.3.0.dev2026112705's, whose `+ptx` features
are the 36 versions 3.2 to 9.5 it lists, `nvptxPtx`; `+ptx13` and `+ptx999` are refused) or with a
negative `-ptx` or `-sm_` item (each this library's restriction, `Func.targetBad`); so is one in
which a function's `"target-cpu"` names no target of PTX's `.target` list (PTX ISA 9.5 section
11.1.2; `sm_999`, `sm_21` and `compute_80` are refused: `smVersion`, `ptxTargets`), no processor of
the pinned backend (`sm_10` to `sm_13`, `nvptxCpus`) or a target below `sm_30` (`sm_20`: this
library's restriction, since PTX ISA 9.5 sections 10.2 and 10.7 limit the block and the grid there
below `Launch.Valid`'s launches), one in which a function's `+sm_NN` feature names another target
than the module's (`Func.feats`), and one in which a function calls an intrinsic, or holds an
inline-assembly form, whose row the module does not meet (`Intrinsic.minTarget`,
`AsmCall.minTarget`: a least target and a least PTX ISA version from each instruction's Target ISA
Notes and PTX ISA Notes: the barrier sm_30 and 7.8 (this library's choice: the highest of the
versions section 9.7.15.1 gives its three spellings, since which one the code generator prints is
not checked), the shuffles sm_30 and 6.0, `ldmatrix` sm_75 and 6.5, the `cp.async` group calls and
the two `cp.async` assembly forms sm_80 and 7.0, `mma` sm_75 to sm_90 and 6.5 to 7.8 by shape and
type, grid dependency control sm_90 and 7.8, `prefetch.tensormap` sm_90 and 8.0, the mbarrier
family and its assembly forms sm_80 to sm_90 and 7.8 to 8.0 (7.8 for an instruction on `.shared`,
this library's choice for the `::cta` spelling; [TRUST.md](../TRUST.md) T27), the async proxy
(`Bulk`) sm_90 and 8.0, 8.6 for the bulk copy into `.shared::cta`, and on every target
`%laneid` 1.3 and `rsqrt.approx.ftz.f32` 1.4 (this library's choice for the explicit spelling); and
this library's sm_70 for the barrier and the shuffles, sections 9.7.15.1 and 9.7.10.6 requiring
convergence below it (the shuffles' release at one site is PTX's sm_70 meaning of `shfl.sync`; the
barrier and `mma` are `.aligned` at every target, and their release by threads that took other
decisions at a condition of the site, and, whatever the decisions, in a cycle with several entries
of the reachable blocks (this library's restriction), is refused, unsupported,
[TRUST.md](../TRUST.md) T23); an `a` or `f` target meets every minimum up to its number).
`bar.warp.sync` and the votes take the full member mask only, a partial one unsupported, and
`bar.warp.sync` is unsupported too in a warp its block of threads cuts short (a block of 48
threads: the second warp has lanes 0-15), where section 9.7.15.2 has each lane wait until every
lane of the mask has executed it and the warp has no thread at some of them (`Grid.fire`); the
votes there read section 9.7.15.10's "non-exited threads" as the lanes the warp has. A binary32
`redux.sync` minimum or maximum is unsupported where section 9.7.15.13 gives the canonical NaN (a
NaN operand under `.NaN`, all operands NaNs without it), a value it gives no binary32 encoding of
(`reduxOf`, `reduxVal`).

The module's target is `Module.cpu`, the one value that the defined functions which state a
`"target-cpu"` give (a helper with none is taken to be compiled for it), unknown when none states
one, which meets only the rows of a version alone; its PTX ISA version bound is `Module.ptxBound`,
the larger of its `+ptxNN` value and the version that introduced its target (section 11.1.2's PTX
ISA Notes), either alone when the other is unknown (`Func.check`, `Func.targetBad`;
[TRUST.md](../TRUST.md) T19, T21 and T22; the release, T23). `llvm.ctlz` and `llvm.cttz` at every
integer and integer vector type count lane by lane: the width at 0 when the flag is_zero_poison is
false, `poison` when it is true (`countZeros`; LangRef, "'llvm.ctlz.*' Intrinsic"). `llvm.ctpop`
at every integer and integer vector type counts the bits set lane by lane (`popCount`; LangRef,
"'llvm.ctpop.*' Intrinsic"); `llvm.fabs` at every float and float vector type clears each lane's
sign bit and nothing else, a NaN's payload included (`floatAbs`; LangRef, "'llvm.fabs.*'
Intrinsic"); NVVM's `llvm.nvvm.fabs`, at its six types, is the same but gives any NaN for a NaN
(the oracle's, `deliver`; [TRUST.md](../TRUST.md) T35).

`llvm.nvvm.prefetch.tensormap.p0` does nothing at a pointer into a live block of the constant space
(address space 4, the `.const` window) that the thread may access, at an offset inside the block
(PTX ISA 9.5 sections 9.7.10.16, 6.4.1 and 6.4.1.1), and is unsupported at every other operand:
null, `poison`, another space's block, a kernel parameter's `byval` copy ([TRUST.md](../TRUST.md)
T19). `llvm.trap` aborts the program (`Fault.abort`, section 9.7.21.4), an outcome of its own that
the replay reports as an abort (`Replay.Found.abort`). An intrinsic declaration may be `cold`, and
`noreturn` only on `llvm.trap`.

The mbarrier family (`Mbar`: `mbarrier.init`, `mbarrier.arrive`, `mbarrier.arrive.expect_tx`,
`cp.async.mbarrier.arrive` with and without `.noinc`, `fence.mbarrier_init`; PTX ISA 9.5 section
9.7.15.16) is read by the importer, and a thread stops at each of its calls for the grid, which
refuses it (`Grid.fire`: the grid holds no mbarrier object), so no run passes an `mbarrier.init`;
an `mbarrier.init` whose layout operand is not the constant 0 is refused: the operand is an
immediate position (`Intrinsic.imm`), so a register there, even one set to 0 by `add i32 0, 0`, is
refused by the importer, at the start (`Func.callsBad`) and at the call (`Func.callPreBad`), in a
hand-built program too, and a constant other than 0 by the importer (`Intrinsic.layoutBad`,
whether or not the declaration marks the operand `immarg`) and at the dispatch, section
9.7.15.16.12 giving `.layout::v0` as the layout with no qualifier and this
library modelling that layout only;
`fence.mbarrier_init`, whose effect applies only to the thread's prior inits, does nothing. One
object's phases, pending and expected arrivals, tx-count and the parity rule of the waits are
`MbarState` (MojoProof/Sem/Mbarrier.lean), with `MbarState.wait_after_arrivals`: a parity wait that
reports a phase complete comes after all the arrivals the phase had pending ([TRUST.md](../TRUST.md)
T27).

The grid with its synchronization objects (`OGrid`, MojoProof/Sem/ObjGrid.lean) runs what `Grid.fire`
refuses here, and leaves `Grid.fire`, `Grid.advance` and their theorems as they are: a grid and its
objects (`Objs`), the mbarrier objects of each CTA by shared address, each held as its
`mbarrier.init` count and its operations since, so that its state is `MbarState.run` of them from
`MbarState.init` by definition (`Objs.mbar_run`, `Objs.mbar_valid`: every object of every run is a
valid run of the model), the named barriers of each CTA and the cluster barrier of each cluster as
`CountBar`s, and a log of the arrivals and completed waits with their thread, object and phase,
which no step reads. `OGrid.advance` runs Mojo's inline-assembly try-wait loops (a thread whose
phase is incomplete takes no step), the single try-wait (its `i1` result is `parityDone`) and the
predicated `mbarrier.arrive.expect_tx`; `OGrid.fire` runs `mbarrier.init`, the arrives (not
`cp.async.mbarrier.arrive`, which `AGrid` runs with the copies, below), the `.aligned`
named barriers with a thread count (one arrival of 32 per warp at one site), the cluster barrier
(one arrival per thread toward its cluster's thread count) and `elect.sync` at the full mask, whose
elected lane is a parameter of the step relation (`OGrid.Step`), so a theorem about every step
holds for every choice. Every other step is the grid's. An mbarrier count out of Table 43's range
and the barrier's cases of `barFault` are undefined behavior; an operation on an address no
`mbarrier.init` made, a second `mbarrier.init`, a named barrier that is not `.aligned`, a block
barrier at a number with named-barrier arrivals pending, and a returned thread in a cluster at
its barrier are unsupported. `OGrid.run_reach`: every state the evaluator returns is reachable by
steps. Tested on one kernel per class with a faulting twin each (MojoProofTest/ObjGrid.lean;
[TRUST.md](../TRUST.md) T39). No copy is in flight in these runs (`MbarState.MbarOp.completeTx` is never
taken), and no theorem about a kernel of the corpus rests on them yet.

`AGrid` (MojoProof/Sem/AsyncGrid.lean) adds each thread's `cp.async` copies to `OGrid`: the
inline-assembly `cp.async.cg.shared.global` forms issue numbered jobs (`NAsync`), the group
intrinsics commit and wait as `NStep`s (a `wait_group` takes no step until its groups have
landed), a job lands at a step of its own, writing its bytes, and `cp.async.mbarrier.arrive`
makes its arrive-on when the thread's jobs in flight at its issue have landed; the bulk copy to
`.shared::cta` lands at a step of its own with the complete-tx of its size on its mbarrier
object. `AGrid.reach_jobs`:
in every reachable state each thread's copies are a valid recorded run, an `Async.Run` from
`Async.init`. Tested on one kernel per class with a faulting twin each
(MojoProofTest/AsyncGrid.lean; [TRUST.md](../TRUST.md) T40).

`Kernel.OSound` (MojoProof/Sem/ObjSound.lean) is `Kernel.Sound` over `OGrid.Step`, at every
choice of the elected lane; `Kernel.Sound.osound` and `Kernel.OSound.sound`: for every program
with `Program.noObj` the two are the same statement (from `OGrid.reach_plain` and the `Lifts`
of `advance` and `fire`); `model_osound` (MojoProof/Sem/OSoundCmd.lean) restates the 21
headline theorems of MojoProofTest/ModelSC.lean so (MojoProofTest/ModelOSound.lean).

The async proxy (`Bulk`: the proxy fence fence.proxy.async at each state space it may name, the
bulk copies `cp.async.bulk` between global and shared memory, the bulk prefetch to L2, the tensor
copies in tile mode, and the bulk async-group's commit and wait; PTX ISA 9.5 sections 9.7.15.4 and
9.7.10.28.4 to 9.7.10.28.6) is read by the importer. The copies are unsupported (each completes
asynchronously, at a complete-tx on an mbarrier object or at a bulk async-group's wait, and the
semantics has no copy in flight), and a thread that reaches the inline assembly of a `cp.async`
faults, so in a run without a fault no asynchronous copy is pending: the proxy fence, which takes
"effect within a single thread" (section 9.7.15.4), the commit and the wait do nothing. The bulk
prefetch does nothing at a pointer into a live block of the global space that the thread may
access, with its `size` bytes inside the block and its address a multiple of 16; a size that is
not a multiple of 16 is undefined behavior, and every other operand is unsupported. The prefetch
records no access, so it takes part in no race ([TRUST.md](../TRUST.md) T34). Proved of these steps
is what is proved of every intrinsic's: the prefetch reads the memory only at the owner, shape,
liveness and address of its block (`intrinsic_agree`, MojoProof/Sem/Frame.lean), and each step gives
one fault, or one result on related memories, on two memories with one skeleton (`intrinsic_skel`,
MojoProof/Sem/SkelExec.lean). That each step is PTX's is trusted (T34), and tested: on one block of
4 threads, each thread stores `7 + tid` at its word, fences the async proxy on the global space,
prefetches the whole 64-byte buffer, commits, waits for 0 groups, loads its word and stores it plus
1: the words are 8 to 11 and the trace has no race (MojoProofTest/AsyncProxy.lean). The copies stay
refused.

The importer writes each `llvm.memset` and `llvm.memcpy` call as a loop of one-byte accesses
(`Func.expandMem`, MojoProof/LLVM/ExpandMem.lean; [TRUST.md](../TRUST.md) T31). The counter and the
index are `i64`, a narrower length `zext` to `i64` before the loop, so an `i8` length of 200 sets
200 bytes; a call of a constant length of 0 (`i64 0` or `zeroinitializer`) is left out, and a
`memcpy` branches on its length first, so at a register length of 0 it computes neither address
(`ptr undef` there is never cast); its branch on an overlap goes to a block of `unreachable` placed
after the loop, so the entry block stays first when the `memcpy` is in it, and is taken exactly when
the two ranges of generic addresses share a byte or one of them reaches 2^64 (its end, modulo 2^64,
below its start), in any blocks. In a module whose triple is not NVPTX's, where
`Module.check` refuses every `addrspacecast`, a `memcpy` with a pointer of a space other than 0 is
refused unless its length is a constant 0. Only a declaration that `MemCall.ofDecl` reads is left
out of the module: no linkage keyword, parameter attributes the loop keeps (`MemCall.attrsOk`;
`captures(none)`, `nocapture` and `noalias` on the pointers only), the only function of its name,
and pointers of spaces `Sem.Layout.spaceWhy` names none of at the module's layout; another, such as
one with `noalias` on the byte operand, the linkage `internal` or a pointer of the AMDGPU buffer
space 7 (`declare void @llvm.memset.p7.i64(ptr addrspace(7), i8, i64, i1 immarg)`, called or not),
stays, and `Module.check` refuses it with its own reason (`Module.spaceBad`, `Module.namesBad`, or
as an intrinsic it does not read). One it reads is left out only when `Module.check` would not
refuse it by its local names, its attribute group's number (`Func.groupBad`, as `Module.idsBad`
reads it) or its signature (`Module.memDeclBad`, MojoProof/LLVM/Import.lean, whose docstring lists
every rule of `Module.check` with what it decides of such a declaration): `ptr writeonly writeonly`
passes `MemCall.attrsOk`, which reads each attribute alone, and the expansion refuses the module at
it, called or not.

Before any rewrite, the importer checks the parsed module itself (`Module.sourceBad`,
MojoProof/LLVM/Import.lean): every function refers only to attribute groups the module defines
(`Module.groupRefBad`; LangRef, "Attribute Groups", reads a reference as the group of that ID and
gives an undefined one no meaning), and every function with blocks passes `Func.tyBadAt` (the
written types: a type with no size, such as `[1 x void]` as a `getelementptr` constant's source
type, LangRef "Array Type": "elementtype may be any type with a size"), `Func.defBad`,
`Func.typeBad` and `Func.staticBadAt` (an access's address of no pointer type, an atomic load's or
store's ordering LangRef does not allow), the checks `Module.check` runs after the expansion, so a
call the expansion leaves out or rewrites (a `memcpy` or `memset` of constant length 0, an
inline-assembly form) or an ordering it drops cannot hide a written type with no size, a use of an
undefined value or an operand whose type is not its parameter's (LangRef, "'call'
Instruction", Arguments: "The argument types must match the types implied by this signature"):
`i32 %x` passed as `ptr %x` to a `memcpy` of length `i64 0` is refused with the operand named
(MojoProofTest/ImportRules.lean). The one group an expansion adds, `Module.expandRedux`'s, is
numbered one above every group the module defines or a function refers to (`Module.freshGroup`).
LangRef's "Allocated Objects" bounds an object at index width w by the largest signed integer of
that width, 2^(w-1) - 1 bytes (32,767 at w = 16), and every block the semantics places keeps it
(`Sem.placed`); a caller's block is not placed and `Grid.start` does not bound it. The byte loop's
offsets are reduced at the index width (`Sem.gepPtr`), so in a block of fewer than 2^w bytes an
offset the reduction changes is negative and faults; in a caller's block of at least 2^w bytes the
offset wraps from 2^w - 1 to 0 with no fault (a 2-byte `memset` from offset 65,535 of a
65,536-byte block at w = 16, MojoProofTest/ImportRules.lean; [TRUST.md](../TRUST.md) T31).

Atomic loads and stores are written as the plain access of the same type, operands and alignment
(`Module.expandAtomic`, MojoProof/LLVM/ExpandAtomic.lean, the last step of `Module.expand`;
[TRUST.md](../TRUST.md) T33). A `volatile` one, one with a metadata attachment, one of a type
LangRef does not allow and one at an address space other than 0, 1 and 3 (PTX ISA 9.5, `ld` and
`st`: the scoped accesses are on `.global`, `.shared` or generic addresses) are refused there; an
address of no pointer type and an ordering LangRef does not allow on each are refused before any
expansion and by `Module.check` (`Inst.staticBad`), and in text by the parser, which also refuses
`unordered` on an `atomicrmw` or a `fence`, a missing alignment and `elementwise`. The
semantics gives an atomic access no synchronizes-with edge for its ordering or scope, so two atomic
stores of different threads to one cell with no barrier between them are a race
(MojoProofTest/Atomic.lean).
