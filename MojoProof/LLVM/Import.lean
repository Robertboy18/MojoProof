import MojoProof.LLVM.Parser
import MojoProof.LLVM.ImportMd
import MojoProof.LLVM.Printer
import MojoProof.LLVM.Intrinsic
import MojoProof.LLVM.Asm
import MojoProof.LLVM.Expand
import MojoProof.LLVM.Target
import MojoProof.Util.SHA256
import MojoProof.Sem.Layout
import MojoProof.Sem.Eval
import Std.Data.TreeSet
import Std.Data.TreeMap

/-!
# Import: parse and check a kernel file

`importFile` reads a kernel file, records its SHA-256, parses it (refusing every construct outside
the subset by name, `MojoProof.LLVM.Parser`) and checks closure: no function with blocks is named
in the namespace `llvm.`, which LangRef reserves for intrinsics; every called function is defined
in the module or is a declaration that `Intrinsic.ofDecl` recognizes as a supported intrinsic, and
every call of inline assembly is of a form `AsmCall.ofText?` recognizes, with the operands
`AsmCall.checkCall` accepts (MojoProof/LLVM/Asm.lean: the two `cp.async` copies of the multistage
GEMM kernels, which the semantics refuses to execute); no terminator branches to its function's
entry block (the first block, which LLVM's verifier allows no predecessors) and no entry block
starts with a `phi` (LangRef, "Functions"); no `load`, `store` or `alloca` is of a type with no
size (`Ty.noSize`), nor any operand, result, `getelementptr` source type, parameter, parameter type
attribute or global (`Inst.sizedTys`, `Term.sizedTys`), nor any type written inside a constant
operand or a global's initializer (`TValue.tys`); no parameter marked `byval` is of a type other
than a pointer (LangRef: "only valid on LLVM pointer arguments") or marked `byval` twice, no
function's result is marked `byval` (LangRef: "not a valid attribute for return values"), and no
call argument is marked `byval` unless it is a pointer marked once, as the callee's parameter is
(the last part this library's restriction); every
branch and `switch` names blocks, no `switch` has two cases of one value at its width, every `phi`
precedes its block's other statements and has one pair per edge into its block, of one value per
predecessor (`Func.cfgBad`); every local an operand names is defined and its definition dominates
the use (where the entry reaches it), no `store` or `void` call has a result name, and every other
statement's result has a type (`Func.defBad`, `Func.dominance`); every operand of every function is
of the type it is written at, at every depth of a constant, a global at its address space and
declared, every call is at its callee's signature (LangRef's rule for intrinsics, this library's
restriction for other callees, `callTypeBad`), every `insertvalue` at the member its indices reach,
every `insertelement`, `extractelement` and `shufflevector` at its operand rules, and every `ret`
with a value at its function's result type (`Func.typeBad`); every global's initializer is of the
global's written type, its globals declared and at their address spaces (`Value.typeBad`); no
statement and no terminator of any function, called or not, is one `Inst.staticBad`,
`Term.classBad` or `Term.retBad` refuses (`Func.staticBadAt`: each operand's class, a `select`,
an `llvm.vector.extract` call, a `switch`'s type and a `ret`); and the data layout is one the
semantics implements (`MojoProof.Sem.Layout.parse`). The result is a `Program`: the module, its
digest, its data layout, the recognized intrinsic of every declaration, and the kernel entry points.

This module is executable code with one theorem: `Intrinsic.candidates_imm`, that the members of
`Intrinsic.candidates` with a constant position are those of `Intrinsic.immMembers`, the list
`Func.immPos` reads.
-/

namespace MojoProof.LLVM

/-- An imported kernel file. -/
structure Program where
  /-- The program from its module, digest, data layout, intrinsics and kernel names. -/
  mk ::
  /-- The parsed module. -/
  module : Module
  /-- SHA-256 of the file's bytes. -/
  sha256 : String
  /-- The module's data layout. -/
  layout : Sem.Layout
  /-- Every declared function with the supported intrinsic it denotes. -/
  intrinsics : List (String × Intrinsic)
  /-- The names of the `ptx_kernel` definitions. -/
  kernels : List String

mutual
  /-- Type `t` has no size: `void`, `label`, `metadata` (LangRef, "Void Type": it "does not
  represent any value and has no size"), or a vector, array or struct holding one. -/
  def Ty.noSize : Ty → Bool
    | .void | .label | .metadata => true
    | .vec _ t | .arr _ t => t.noSize
    | .struct fs => Ty.anyNoSize fs
    | .int _ | .fp _ | .ptr _ => false

  /-- One of the types `ts` has no size (`Ty.noSize`). -/
  def Ty.anyNoSize : List Ty → Bool
    | [] => false
    | t :: ts => t.noSize || Ty.anyNoSize ts
end

/-- Why type `t`, written where LangRef requires a type with a size (a statement's operand,
result or accessed type, a terminator's operand, a global's type or initializer), is not one, or
`none`: it has no size (`Ty.noSize`: `void`, `label`, `metadata`, or an aggregate holding one;
LangRef, "Void Type": it "does not represent any value and has no size"), or it is or holds a
type LangRef does not allow (`Ty.langBad`: a vector of no elements or of elements no scalar,
"Vector Type": "Vectors of size zero are not allowed"; an integer type of no bits or of more than
2^23, "Integer Type"; a pointer type of an address space `spaceOk` refuses, "Data Layout": "The
value of <as> must be in the range [1,2^24)"); a vector of 2^32 lanes or more or an array of 2^64
elements or more, LLVM's assembler's limits). The reason is a phrase after the type. The
importer (`Module.check`) and the start of every function the semantics runs (`Func.check`)
decide by this one definition, through `Stmt.tyBad`, `Term.tyBad` and `Module.tyBad`; parameters
are `Attr.sigBad`'s. -/
def Ty.sizedBad (t : Ty) : Option String :=
  if t.noSize then some "which has no size"
  else if t.langBad then some "which is or holds a vector type LangRef (\"Vector Type\") does not \
    allow (\"Vectors of size zero are not allowed\"; the elements are integers, floating-point \
    values or pointers), a pointer type of an address space not below 2^24 (\"Data Layout\": \
    \"The value of <as> must be in the range [1,2^24)\"), \
    an integer type of no bits or of more than 2^23 (\"Integer Type\"), or a vector of 2^32 \
    lanes or more or an array of 2^64 elements or more (LLVM's assembler's limits)"
  else none

/-- The type of a type attribute (`byval(T)`, `sret(T)`, `elementtype(T)`, ...) or of a `range`. -/
def Attr.sizedTy? : Attr → Option Ty
  | .ty _ t | .range t _ _ => some t
  | _ => none

/-- `range(i<w> lo, hi)` is one LangRef admits at width `w` ("Parameter Attributes", range):
both `lo` and `hi` are constants of type `i<w>` ("Both a and b are constants"), signed or
unsigned (`-2 ^ (w - 1) ≤ x < 2 ^ w`, as an integer constant may be written, "Integer
constants"), and they are different words of width `w` unless both are `0` ("The empty range is
represented using 0,0. Otherwise, a and b are not allowed to be equal"; the equality is of the
typed values, so `i8 -128` and `i8 128` are equal). The importer's `Attr.rangeBad` and the
semantics' `withAttrs` decide a `range` by this one test. -/
def Attr.rangeOk (w : Nat) (lo hi : Int) : Bool :=
  let fits (x : Int) : Bool := -(2 ^ (w - 1) : Int) ≤ x && x < 2 ^ w
  fits lo && fits hi && (lo % 2 ^ w != hi % 2 ^ w || lo == 0 && hi == 0)

/-- Why attribute `a` cannot be on a parameter, a return value or a call's argument of type `t`,
if it is a `range` LangRef ("Parameter Attributes", range) refuses there: one whose type is not
`t`, an integer, nor the element type of `t`, a vector of integers ("The type must match the
scalar type of the parameter or return value"; "This attribute may only be applied to parameters
or return values with integer or vector of integer types"), or one whose bounds `Attr.rangeOk`
refuses at its width (a bound that is no constant of its type, or bounds that are one word and not
`0, 0`). `none` for every other attribute. -/
def Attr.rangeBad (t : Ty) : Attr → Option String
  | .range rt lo hi =>
    let r := s!"range({Printer.ty rt} {lo}, {hi})"
    match rt, t with
    | .int w, .int w' | .int w, .vec _ (.int w') =>
      if w ≠ w' then some s!"{r} on a value of type {Printer.ty t}, where LangRef \
        (\"Parameter Attributes\", range) says \"The type must match the scalar type of the \
        parameter or return value\""
      else if !Attr.rangeOk w lo hi then some s!"{r}, whose bounds are not two {Printer.ty rt} \
        constants that differ as words of width {w} or are both 0, where LangRef (\"Parameter \
        Attributes\", range) says \"Both a and b are constants\" and \"The empty range is \
        represented using 0,0. Otherwise, a and b are not allowed to be equal\""
      else none
    | _, _ => some s!"{r} on a value of type {Printer.ty t}, where LangRef (\"Parameter \
      Attributes\", range) says \"This attribute may only be applied to parameters or return \
      values with integer or vector of integer types\""
  | _ => none

/-- The reason LangRef ("Parameter Attributes") refuses attribute `a` on a parameter, result or
call argument of type `t`, if `a` is an attribute of pointers and `t` is neither `ptr` nor a vector
of `ptr`: `align n` ("This indicates that the pointer value or vector of pointers has the
specified alignment"), `nonnull`, `dereferenceable(n)` and `dereferenceable_or_null(n)` ("This
attribute may only be applied to pointer-typed parameters"), `noalias` ("memory locations
accessed via pointer values based on the argument or return value"), `captures(...)` and its
older spelling `nocapture` ("the ways in which the callee may capture the pointer"), `readnone`,
`readonly` and `writeonly` ("that pointer argument", "this pointer argument"), `nofree` on a
parameter or an argument ("callee does not free the pointer argument"). `byref(<ty>)` and
`sret(<ty>)` are refused at every type but `ptr`, a vector of `ptr` included: of `byref`, "This
implies the pointer is dereferenceable up to the storage size of the type" and "The pointer may
have any address space"; of `sret`, "This indicates that the pointer parameter specifies the
address of a structure that is the return value of the function in the source program". `none`
for every other attribute, and for every other attribute at `ptr` or a vector of `ptr`. -/
def Attr.ptrBad (t : Ty) (a : Attr) : Option String :=
  if a matches .ty "byref" _ | .ty "sret" _ then
    if t matches .ptr _ then none else
      some s!"{Printer.attrs [a]} on a value of type {Printer.ty t}, an attribute of one \
        pointer (LangRef, \"Parameter Attributes\": of byref, \"the pointer is dereferenceable \
        up to the storage size of the type\"; of sret, \"the pointer parameter specifies the \
        address of a structure\")"
  else if t matches .ptr _ | .vec _ (.ptr _) then none else
  match a with
  | .int "align" _ | .flag "nonnull" | .int "dereferenceable" _
  | .int "dereferenceable_or_null" _ | .flag "noalias" | .args "captures" _ | .flag "nocapture"
  | .flag "readnone" | .flag "readonly" | .flag "writeonly" | .flag "nofree" =>
    some s!"{Printer.attrs [a]} on a value of type {Printer.ty t}, an attribute of pointers \
      (LangRef, \"Parameter Attributes\")"
  | _ => none

/-- Why attribute `a` cannot be on a parameter, a result or a call's argument of type `t` by the
kind of value it is for, beyond `Attr.rangeBad` and `Attr.ptrBad`: `zeroext` or `signext` on a
value that is no integer (LangRef, "Parameter Attributes": "If an integer argument to a function
is not marked signext/zeroext/noext, the kind of extension used is target-specific"; this
library's reading, LLVM's verifier's: "Attribute 'zeroext' applied to incompatible type!", an
integer scalar only, a vector of integers refused too), and `noundef` on a `void` result, which
has no value (LangRef, noundef: "If the value representation contains any undefined or poison
bits"; the verifier's reading, the same message). `none` for every other attribute: of those
`Attr.places` reads, `inreg` and the string attributes are for values of every type, `immarg`'s
constant is the call's check (`Value.immargOk`), `returned`'s type is `Attr.sigBad`'s rule, and
`elementtype`'s pointer the importer's call check. -/
def Attr.tyBad (t : Ty) (a : Attr) : Option String :=
  match a, t with
  | .flag "zeroext", .int _ | .flag "signext", .int _ => none
  | .flag "zeroext", _ | .flag "signext", _ =>
    some s!"{Printer.attrs [a]} on a value of type {Printer.ty t}, an attribute of integers \
      (this library's reading, LLVM's verifier's: \"Attribute '{Printer.attrs [a]}' applied \
      to incompatible type!\")"
  | .flag "noundef", .void =>
    some s!"noundef on a value of type void, which has no value (LangRef, \"Parameter \
      Attributes\", noundef: \"If the value representation contains any undefined or poison \
      bits\")"
  | _, _ => none

/-- The places an attribute is written at: in the attribute group a function names (a function
attribute, LangRef "Function Attributes"), on a parameter of a function's declaration or
definition, on a function's result, or on an argument at a call site (parameter attributes,
"Parameter Attributes": "The return type and each parameter of a function type may have a set of
parameter attributes associated with them"; "Parameter attributes can be placed both on function
declarations/definitions, and at call-sites"). -/
inductive AttrPlace
  /-- A function attribute, in the attribute group the function names. -/
  | fn
  /-- On a parameter of a function's declaration or definition. -/
  | param
  /-- On a function's result. -/
  | ret
  /-- On an argument at a call site. -/
  | arg
  deriving DecidableEq, Repr

/-- The places of `AttrPlace` that LangRef ("Parameter Attributes", "Function Attributes") allows
attribute `a` at, one row per attribute the parser reads (`attr?`), each with LangRef's sentence
in a comment; a row that is this library's restriction or reading says so. An attribute the
parser does not read has no row (the parser refuses it). -/
def Attr.places : Attr → List AttrPlace
  -- "the parameter or return value should be zero-extended" (`zeroext`), "sign-extended"
  -- (`signext`); "this parameter or return value should be treated in a special
  -- target-dependent fashion" (`inreg`)
  | .flag "zeroext" | .flag "signext" | .flag "inreg" => [.param, .ret, .arg]
  -- `noundef`: "This attribute applies to parameters and return values"; `nonnull`: "the
  -- parameter or return pointer is not null"; `noalias`: "based on the argument or return value"
  | .flag "noundef" | .flag "nonnull" | .flag "noalias" => [.param, .ret, .arg]
  -- `dereferenceable(<n>)`: "the parameter or return pointer is dereferenceable";
  -- `dereferenceable_or_null(<n>)`: "the parameter or return value isn't both non-null and
  -- non-dereferenceable"
  | .int "dereferenceable" _ | .int "dereferenceable_or_null" _ => [.param, .ret, .arg]
  -- `align <n>`: "If the pointer value does not have the specified alignment, poison value is
  -- returned or passed instead"
  | .int "align" _ => [.param, .ret, .arg]
  -- `range(<ty> <a>, <b>)`: "the possible range of the parameter or return value"
  | .range .. => [.param, .ret, .arg]
  -- `readnone`, `readonly`, `writeonly`: "that pointer argument", "this pointer argument" (as
  -- function attributes this LangRef has `memory(...)` instead)
  | .flag "readnone" | .flag "readonly" | .flag "writeonly" => [.param, .arg]
  -- `byval(<ty>)`, `byref(<ty>)`: "This is not a valid attribute for return values"; `sret(<ty>)`:
  -- "A return value may not be sret"; `returned`: "This is not a valid attribute for return
  -- values"; `captures(...)`: "This is not a valid attribute for return values"
  | .ty "byval" _ | .ty "byref" _ | .ty "sret" _ | .flag "returned" | .args "captures" _ =>
    [.param, .arg]
  -- `nocapture`, the older spelling of `captures(none)`, which this LangRef does not list: this
  -- library reads it at `captures`' places
  | .flag "nocapture" => [.param, .arg]
  -- `nofree`: on a parameter, "This is not a valid attribute for return values"; "This function
  -- attribute indicates that the function does not free any memory"
  | .flag "nofree" => [.fn, .param, .arg]
  -- `immarg`: "This is only valid on intrinsic declarations and cannot be applied to a call site
  -- or arbitrary function"
  | .flag "immarg" => [.param]
  -- `elementtype(<ty>)`: "The attribute may only be applied to pointer typed arguments or return
  -- values of intrinsic calls. It cannot be applied to non-intrinsic calls, and cannot be applied
  -- to parameters on function declarations" (the parser reads no call's return attribute)
  | .ty "elementtype" _ => [.arg]
  -- the function attributes ("Function Attributes"), each "This attribute indicates that this
  -- function ..." or "This function attribute indicates ..."
  | .flag "convergent" | .flag "norecurse" | .flag "noinline" | .flag "alwaysinline"
  | .flag "nocallback" | .flag "nocreateundeforpoison" | .flag "nosync" | .flag "nounwind"
  | .flag "speculatable" | .flag "willreturn" | .flag "mustprogress" | .flag "noreturn"
  | .flag "cold" | .flag "hot" | .flag "optnone" | .flag "minsize" | .flag "optsize"
  | .args "memory" _ => [.fn]
  -- strings: "Function attributes are simple keywords or strings"; "Parameter attributes are
  -- either simple keywords or strings that follow the specified type"
  | .str .. => [.fn, .param, .ret, .arg]
  | _ => []

/-- The name of place `p`, for a reason. -/
def AttrPlace.name : AttrPlace → String
  | .fn => "a function" | .param => "a parameter" | .ret => "a function's result"
  | .arg => "a call's argument"

/-- Why attribute `a` cannot be at place `p`, if `Attr.places` does not list `p` for it: the
reason names the attribute, the place and the places LangRef allows it at (or says the parser
does not read it, for an attribute of no row). `readnone`, `readonly` and `writeonly` on a
function are LLVM 15's and earlier spellings of what LLVM 16 and this LangRef write
`memory(none)`, `memory(read)` and `memory(write)`: well formed in a file of those versions, and
the reason says so ("a pre-LLVM-16 spelling") and names the attribute this library reads instead.
`none` at every place the table lists. -/
def Attr.placeBad (p : AttrPlace) (a : Attr) : Option String :=
  if a.places.contains p then none
  else match (a.places.map (·.name)).reverse with
    | [] => some s!"{Printer.attr a}, an attribute the parser does not read, on {p.name}"
    | n :: ns =>
      let ps := if ns.isEmpty then n else s!"{", ".intercalate ns.reverse} or {n}"
      let old := match p, a with
        | .fn, .flag "readnone" => some "memory(none)"
        | .fn, .flag "readonly" => some "memory(read)"
        | .fn, .flag "writeonly" => some "memory(write)"
        | _, _ => none
      let tail := (old.map fun m => s!" (on a function, a pre-LLVM-16 spelling of {m}, which \
        this library reads instead)").getD ""
      some s!"{Printer.attr a}, an attribute LangRef (\"Parameter Attributes\", \"Function \
        Attributes\") allows only on {ps}, not on {p.name}{tail}"

/-- The items of `memory(...)` are ones LangRef lists ("Function Attributes", `memory(...)`: "It
allows specifying the possible access kinds (none, read, write, or readwrite) for the possible
memory location kinds (argmem, inaccessiblemem, errnomem, target_mem0, target_mem1, as well as a
default)"; "The default access kind (specified without a location prefix)"): each item an access
kind alone, the default, or a location kind and an access kind, as `argmem: read`; at least one
item; the default only first; and the default and each location kind at most once. The last two
are this library's restriction to the form of LangRef's examples, which LLVM's parser accepts
(LangRef says no "must" of them; its examples, such as `memory(read, argmem: readwrite)`, give the
default first and each kind once), so `memory(argmem: read, write)` and `memory(argmem: read,
argmem: write)` are refused. -/
def Attr.memoryOk (xs : List (List String)) : Bool :=
  let kinds := ["none", "read", "write", "readwrite"]
  let locs := ["argmem", "inaccessiblemem", "errnomem", "target_mem0", "target_mem1"]
  let heads := xs.map fun | [_] => "" | x => x.headD ""
  !xs.isEmpty && heads.eraseDups.length == heads.length && (xs.drop 1).all (·.length != 1) &&
    xs.all fun
      | [k] => kinds.contains k
      | [l, k] => locs.contains l && kinds.contains k
      | _ => false

/-- The items of `captures(...)` are ones LangRef lists ("Parameter Attributes", `captures(...)`:
"The arguments of captures are a list of captured pointer components, which may be none, or a
combination of: address, address_is_null, provenance, read_provenance"; "Currently only the return
value (ret) and other (default) locations are supported", as in `captures(ret: address,
provenance)` and `captures(address_is_null, ret: address, provenance)`, where the components after
`ret:` are the return value's): `none` alone, or at least one item, each a component, or `ret` and
a component, with `ret` at most once. The last is this library's restriction to the form of
LangRef's examples, which LLVM's parser accepts (LangRef says no "must" of it), so
`captures(ret: address, ret: provenance)` is refused. -/
def Attr.capturesOk (xs : List (List String)) : Bool :=
  let comps := ["address", "address_is_null", "provenance", "read_provenance"]
  xs == [["none"]] || !xs.isEmpty && (xs.filter (·.headD "" == "ret")).length ≤ 1 && xs.all fun
    | [c] | ["ret", c] => comps.contains c
    | _ => false

/-- Why the payload of attribute `a` is not one this library admits, at every place: an `align n`
whose `n` is no power of two at most `2 ^ 32` (`Attr.alignOk`, the parser's test), a `memory(...)`
whose items `Attr.memoryOk` refuses, or a `captures(...)` whose items `Attr.capturesOk` refuses.
`none` for every other attribute. -/
def Attr.payloadBad : Attr → Option String
  | .int "align" n => if Attr.alignOk n then none else
    some s!"align {n}, an alignment that is not a power of two at most 2 ^ 32 (this library's \
      reading of \"Parameter Attributes\", align, as of the alignments of load, store and \
      alloca, \"The maximum possible alignment is 1 << 32\")"
  | a@(.args "memory" xs) => if Attr.memoryOk xs then none else
    some s!"{Printer.attr a}, where LangRef (\"Function Attributes\", memory) allows \"the \
      possible access kinds (none, read, write, or readwrite) for the possible memory location \
      kinds (argmem, inaccessiblemem, errnomem, target_mem0, target_mem1, as well as a \
      default)\", at least one item, the default first, and the default and each location at most \
      once (this library's restriction)"
  | a@(.args "captures" xs) => if Attr.capturesOk xs then none else
    some s!"{Printer.attr a}, where LangRef (\"Parameter Attributes\", captures) allows \"a list \
      of captured pointer components, which may be none, or a combination of: address, \
      address_is_null, provenance, read_provenance\", each alone or after one ret: (this \
      library's restriction)"
  | _ => none

/-- Why attribute `a` cannot be at place `p` (a parameter, a result or a call's argument) on a
value of type `t`: the first of `Attr.placeBad` (the place), `Attr.payloadBad` (an alignment, a
`memory` or a `captures` payload), `Attr.rangeBad` (a `range`'s type and bounds),
`Attr.ptrBad` (an attribute of pointers on a value that is no pointer, `void` included, and
`byref` or `sret` on one that is not `ptr`) and `Attr.tyBad` (`zeroext` or `signext` on a value
that is no integer, `noundef` on `void`). The importer refuses every such attribute, and so does
the start (`Func.check`), by this one definition. -/
def Attr.valueBad (p : AttrPlace) (t : Ty) (a : Attr) : Option String :=
  (a.placeBad p).orElse fun _ => a.payloadBad.orElse fun _ =>
    (Attr.rangeBad t a).orElse fun _ => (Attr.ptrBad t a).orElse fun _ => Attr.tyBad t a

/-- Why attribute `a` cannot be a function attribute: the first of `Attr.placeBad` at a function
and `Attr.payloadBad` (a `memory(...)` payload). The importer refuses every such attribute of an
attribute group, and so does the start (`Func.check`) of a function's, by this one definition. -/
def Attr.fnBad (a : Attr) : Option String :=
  (a.placeBad .fn).orElse fun _ => a.payloadBad

/-- Why the function attributes `as` of one function cannot be together: a pair of them LangRef
forbids together ("Function Attributes"), the reason naming the pair and LangRef's sentence:
`noinline` and `alwaysinline` (of `noinline`, "This attribute may not be used together with the
alwaysinline attribute"), `minsize` and `optnone` (of `minsize`, "This attribute is incompatible
with the optdebug and optnone attributes"; of `optnone`, "This attribute is incompatible with the
minsize, optsize, and optdebug attributes"), and `optsize` and `optnone` (of `optsize`, "This
attribute is incompatible with the optdebug and optnone attributes"). These are the pairs among
the attributes the parser reads: the other such sentences of the section name attributes it does
not read (`optdebug`; `allockind`'s kinds, "mutually exclusive"). The importer refuses a function
whose attributes hold such a pair; the start (`Func.check`) does not run this check, as it refuses
`alwaysinline` and `optnone`, one of which each pair holds, on every function. -/
def Attr.pairBad (as : List Attr) : Option String :=
  [("noinline", "alwaysinline", "noinline: \"This attribute may not be used together with the \
      alwaysinline attribute\""),
    ("minsize", "optnone", "minsize: \"This attribute is incompatible with the optdebug and \
      optnone attributes\""),
    ("optsize", "optnone", "optsize: \"This attribute is incompatible with the optdebug and \
      optnone attributes\"")].findSome? fun (x, y, why) =>
    if as.contains (.flag x) && as.contains (.flag y) then
      some s!"{x} together with {y}, where LangRef (\"Function Attributes\", {why})"
    else none

/-- Why `f`, if a kernel entry, cannot be one: it has the `ptx_kernel` calling convention and a
result type other than `void`. A kernel is a PTX `.entry` (PTX ISA 9.5, section 11.3.1, whose
syntax is `.entry kernel-name ( param-list ) kernel-body`: "Defines a kernel entry point name,
parameters, and body for the kernel function", input parameters only), and only a `.func`
(section 11.3.2, `.func (ret-param) fname (param-list) function-body`: "Defines a function,
including input and return parameters") has a return parameter. The importer refuses such a
definition, and so does the start (`Func.check`) of a defined function, by this one definition. -/
def Func.entryBad (f : Func) : Option String :=
  if !(f.ret matches .void) && f.cconv == some "ptx_kernel" then
    some s!"'@{f.name}', a ptx_kernel whose result is of type {Printer.ty f.ret}, not void, where \
      a kernel is a PTX .entry, which has no return parameter (PTX ISA 9.5, sections 11.3.1 and \
      11.3.2: only a .func has one)"
  else none

mutual
  /-- The types written inside operand `v`, at every depth: each element's type of a vector, array
  or struct constant and of a `splat` (LangRef, "Complex Constants"), a constant `getelementptr`'s
  source type and its base's and indices' types, and a cast constant's operand type and target
  type (LangRef, "Constant Expressions"), each followed by the types inside it. None for a local,
  a global, a number, `null`, `undef`, `poison` or `zeroinitializer`. -/
  def Value.tys : Value → List Ty
    | .vec es | .arr es | .struct es => TValue.listTys es
    | .splat e => e.tys
    | .gep _ src b idx => src :: b.tys ++ TValue.listTys idx
    | .cast _ e t => e.tys ++ [t]
    | .loc _ | .glob _ | .int _ | .float _ | .null | .undef | .poison | .zero => []

  /-- Typed operand `v`'s type, then the types inside its value (`Value.tys`). -/
  def TValue.tys : TValue → List Ty
    | .mk t v => t :: v.tys

  /-- The types of the typed operands `es`, each followed by the types inside it (`TValue.tys`). -/
  def TValue.listTys : List TValue → List Ty
    | [] => []
    | e :: es => e.tys ++ TValue.listTys es
end

/-- The types of instruction `i` that LangRef requires to have a size: the type an arithmetic or
comparison instruction or a `phi` names (its operands'), a cast's target type, an `alloca`'s and a
`load`'s type, a `getelementptr`'s source type (LangRef, "getelementptr": the "first argument is
always a type used as the basis for the calculations"; "Array Type": the element type is "any type
with a size"), a call argument's type attribute (`Attr.sizedTy?`), and then every operand's type
with the types written inside it when it is a constant (`TValue.tys` of `Inst.operands`: a
constant `getelementptr`'s source type, an aggregate constant's elements' types, a cast
constant's types, at every depth). A call's return type is not one (it may be `void`). -/
def Inst.sizedTys (i : Inst) : List Ty :=
  (match i with
    | .bin _ _ t _ _ | .fbin _ _ t _ _ | .icmp _ t _ _ | .fcmp _ _ t _ _ | .phi t _
    | .cast _ _ t | .alloca t _ _ | .load _ t _ _ | .gep _ t _ _ => [t]
    | .call _ _ _ args => args.flatMap (·.2.filterMap Attr.sizedTy?)
    | _ => []) ++ i.operands.flatMap TValue.tys

/-- The types of terminator `t`'s operands, each with the types written inside it when it is a
constant (`TValue.tys` of `Term.operands`): a returned value's, a conditional branch's `i1`
condition's and a `switch`'s. -/
def Term.sizedTys (t : Term) : List Ty :=
  t.operands.flatMap TValue.tys

/-- The type of the memory a `load`, `store` or `alloca` accesses, with the instruction's name;
`none` for every other instruction. -/
def Inst.accessTy : Inst → Option (String × Ty)
  | .load _ t _ _ => some ("load", t)
  | .store _ (.mk t _) _ _ => some ("store", t)
  | .alloca t _ _ => some ("alloca", t)
  | _ => none

/-- The callees of a function body. -/
def Func.callees (f : Func) : List Callee :=
  f.blocks.toList.flatMap fun b => b.stmts.toList.filterMap fun s =>
    match s.inst with
    | .call _ _ c _ => some c
    | _ => none

/-- `n` and the noun `w`, plural (`w` with `s`) unless `n` is 1: `1 element`, `2 elements`. -/
def nounCount (n : Nat) (w : String) : String := s!"{n} {w}{if n == 1 then "" else "s"}"

/-- `", of type T"` for a vector or array constant of elements `es`, `T` being `k` of the first
element's written type (`k` builds the constant's type from an element type), or nothing for no
element. -/
def ownTy (k : Ty → Ty) : List TValue → String
  | .mk te _ :: _ => s!", of type {Printer.ty (k te)},"
  | [] => ""

/-- The type the indices `idx` reach in aggregate type `t`, one index at a time (LangRef,
"'extractvalue' Instruction" and "'insertvalue' Instruction", Arguments: the indices name a member
"in a similar manner as indices in a 'getelementptr' instruction", and "Not only struct indices
but also array indices must be in bounds"): field `i` of a struct of more than `i` fields, the
element type of an array of more than `i` elements; `none` at an index past a struct's fields or
an array's elements, or at a type that is neither. `extractvalue` (`Inst.resTy`) and
`insertvalue` (`Func.typeBad`) read their indices here. -/
def Ty.atIndices (t : Ty) (idx : List Nat) : Option Ty :=
  idx.foldlM (init := t) fun t i => match t with
    | .arr n e => if i < n then some e else none
    | .struct fs => fs[i]?
    | _ => none

/-- The lane counts of the vector types among a `getelementptr`'s base type `bt` and its indices'
types `idx`, in order (`gepTy`). -/
def gepLanes (bt : Ty) (idx : List TValue) : List Nat :=
  (bt :: idx.map fun (.mk t _) => t).filterMap fun
    | .vec n _ => some n
    | _ => none

/-- The type of a `getelementptr` whose base is written at type `bt`, with indices `idx` (LangRef,
"'getelementptr' Instruction", "Vector of pointers": "The getelementptr returns a vector of
pointers, instead of a single address, when one or more of its arguments is a vector", in the
base's address space): `<n x ptr addrspace(a)>` when the base or an index is a vector of `n`
lanes, else `bt`; `none` for a base that is no pointer or vector of pointers, and when two of the
vector arguments (`gepLanes`) have different lane counts ("all vector arguments should have the
same number of elements"), and when an index is written at a type that is no integer or vector of
integers ("The type of each index argument depends on the type it is indexing into ... integers
of any width are allowed", and "only i32 integer constants" into a struct, `gepStructOk`). The
instruction (`Inst.resTy`) and the constant expression (`Value.typeBad`) both read it. -/
def gepTy (bt : Ty) (idx : List TValue) : Option Ty :=
  if !idx.all fun (.mk t _) => t matches .int _ | .vec _ (.int _) then none else
  match bt, gepLanes bt idx with
  | .ptr _, [] => some bt
  | .ptr a, n :: ns | .vec _ (.ptr a), n :: ns =>
    if ns.all (· == n) then some (.vec n (.ptr a)) else none
  | _, _ => none

/-- Why `gepTy bt idx` is `none`, for the importer's messages: an index written at a type that is
no integer or vector of integers, two vector arguments of different lane counts, or a base that
is no pointer or vector of pointers. -/
def gepWhy (bt : Ty) (idx : List TValue) : String :=
  match idx.find? fun (.mk t _) => !(t matches .int _ | .vec _ (.int _)) with
  | some (.mk t _) => s!"with an index written at type {Printer.ty t}, no integer or vector of \
      integers"
  | none =>
    if bt matches .ptr _ | .vec _ (.ptr _) then
      let ls := ", ".intercalate ((gepLanes bt idx).map toString)
      s!"whose vector arguments have different lane counts ({ls})"
    else s!"whose base is written at type {Printer.ty bt}, no pointer or vector of pointers"

/-- The size in bits of a type that is neither a pointer nor an aggregate: an integer's width, a
float's format width, and a vector's lane count times its element's; `none` for any other type. -/
def Ty.plainBits : Ty → Option Nat
  | .int w => some w
  | .fp t => some t.fmt.bitWidth
  | .vec n (.int w) => some (n * w)
  | .vec n (.fp t) => some (n * t.fmt.bitWidth)
  | _ => none

/-- Why a cast `op` of an operand written at type `s` to type `t` is not one LangRef admits, or
`none` (LangRef, each conversion's "Arguments"): both scalars or both vectors of one lane count,
and `trunc` from an integer to a narrower one ("The bit size of the value must be larger than the
bit size of the destination type"), `zext` and `sext` to a wider one, `fptrunc` from a float to a
narrower format and `fpext` to a wider one, `fptoui` and `fptosi` from a float to an integer,
`uitofp` and `sitofp` from an integer to a float, `ptrtoint` from a pointer to an integer,
`inttoptr` from an integer to a pointer, `addrspacecast` from a pointer to a pointer of another
address space; `bitcast` between pointers of one address space ("Pointer (or vector of pointers)
types may only be converted to other pointer (or vector of pointers) types with the same address
space"), both scalars, both vectors of one lane count, or a pointer and a vector of one pointer
(`ptr` and `<1 x ptr>`, of one size: "If the source type is a pointer, the destination type must
also be a pointer ... of the same size"), or between types that are neither pointers nor
aggregates of one size in bits (`Ty.plainBits`: "The bit sizes of value and the destination type,
ty2, must be identical"). The cast instruction (`Func.typeBad`) and the cast constant
(`Value.typeBad`) both read it, so `bitcast (i8 1 to i32)` is refused. -/
def castWhy (op : CastOp) (s t : Ty) : Option String :=
  let lanes : Ty → Ty × Option Nat := fun | .vec n e => (e, some n) | t => (t, none)
  let (se, sn) := lanes s
  let (te, tn) := lanes t
  let ok := match op, se, te with
    | .trunc, .int a, .int b => sn == tn && b < a
    | .zext, .int a, .int b | .zextNneg, .int a, .int b | .sext, .int a, .int b =>
      sn == tn && a < b
    | .fptrunc, .fp a, .fp b => sn == tn && b.fmt.bitWidth < a.fmt.bitWidth
    | .fpext, .fp a, .fp b => sn == tn && a.fmt.bitWidth < b.fmt.bitWidth
    | .fptoui, .fp _, .int _ | .fptosi, .fp _, .int _ | .uitofp, .int _, .fp _
    | .sitofp, .int _, .fp _ | .uitofpNneg, .int _, .fp _ | .ptrtoint, .ptr _, .int _
    | .inttoptr, .int _, .ptr _ => sn == tn
    | .addrspacecast, .ptr a, .ptr b => sn == tn && a != b
    | .bitcast, .ptr a, .ptr b => a == b && (sn == tn || (sn.getD 1 == 1 && tn.getD 1 == 1))
    | .bitcast, .ptr _, _ | .bitcast, _, .ptr _ => false
    | .bitcast, _, _ => s.plainBits.isSome && s.plainBits == t.plainBits
    | _, _, _ => false
  if ok then none
  else some s!"{Printer.castOp op} of an operand written at type {Printer.ty s} to type \
    {Printer.ty t}, which LangRef does not allow"

/-- Why statement `s`'s written types alone are outside LangRef, or `none`: a `load`, `store` or
`alloca` of a type with no size (`Inst.accessTy`, `Ty.noSize`; LangRef, "'load' Instruction":
the type "must be a first class type of known size", "'store' Instruction": "Only values of
first class types of known size ... can be stored", "'alloca' Instruction": the type "may be any
sized type"), the reason naming the instruction; then a type of `Inst.sizedTys` that
`Ty.sizedBad` refuses: one with no size, or one that is or holds a type LangRef does not allow,
so `%r = add i0 0, 0`. A statement's result type is one of its written types or a vector of a
written type's lane count (a `shufflevector`'s, its mask's), so this covers it. The importer
(`Module.check`, with the statement's place) and the start (`Func.stmtTyBad`) refuse a statement
by this one definition. -/
def Stmt.tyBad (s : Stmt) : Option String :=
  (match s.inst.accessTy with
    | some (n, t) => if t.noSize then some s!"{n} of type {Printer.ty t}, which has no size"
      else none
    | none => none).orElse fun _ => s.inst.sizedTys.findSome? fun (t : Ty) =>
      t.sizedBad.map fun r => s!"operand or result of type {Printer.ty t}, {r}"

/-- Why terminator `t`'s operand types are outside LangRef, or `none`: a type of
`Term.sizedTys` that `Ty.sizedBad` refuses. The importer (`Module.check`, with the terminator's
place) and the start (`Func.stmtTyBad`) refuse a terminator by this one definition. -/
def Term.tyBad (t : Term) : Option String :=
  t.sizedTys.findSome? fun (ty : Ty) =>
    ty.sizedBad.map fun r => s!"terminator operand of type {Printer.ty ty}, {r}"

/-- The first statement of function `fn`, in block order, reachable or not, whose written types
alone are outside LangRef (`Stmt.tyBad`), or which is a cast `castWhy` refuses (a `zext` to a type
no wider, an `fptoui` of an integer, ...: the cast instruction's Arguments); then a terminator
whose operand types are (`Term.tyBad`). The parser refuses each type `Ty.langBad` refuses as it
reads it; the importer refuses the first and the last with their place (`Module.check`, by
`Stmt.tyBad` and `Term.tyBad`) and casts by `castWhy` (`Func.typeBad`); the start of every
function the semantics runs (`Func.check`) refuses all three by this, so a hand-built function
the semantics runs has none of them. -/
def Func.stmtTyBad (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b => (b.stmts.toList.findSome? fun s =>
    s.tyBad.orElse fun _ => match s.inst with
      | .cast op (.mk t _) t' => castWhy op t t'
      | _ => none).orElse fun _ => b.term.tyBad

mutual
  /-- Why operand `v`, a member of a constant when `inner` is set (an element of a vector, array or
  structure constant, a `splat`'s element, a constant expression's operand), is outside LangRef's
  constants, at every depth, or `none`: a local there (LangRef, "Complex Constants": "Complex
  constants are a (potentially recursive) combination of simple constants and smaller complex
  constants"; "Constant Expressions": "Constant expressions are used to allow expressions
  involving other constants to be used as constants"); a cast constant of an operation that
  section does not list (`CastOp.const`: `trunc`, `ptrtoint`, `inttoptr`, `bitcast`,
  `addrspacecast`); or a cast constant `castWhy` refuses between its operand's written type and
  its target type, the cast instruction's rule (`trunc (i8 1 to i32)`, to a wider type). A local
  that is the operand itself, inside no constant, passes. The parser refuses a local in a
  constant and a cast constant of another operation, and `Value.typeBad` a cast constant
  `castWhy` refuses; the start (`Func.check`, by `Func.constBad`) refuses all three by this. The
  reason names a local by the function's names `ns`. -/
  def Value.constWhy (ns : Array String) (inner : Bool) : Value → Option String
    | .loc r => if inner then
        some s!"a constant holding the local {Printer.value ns (.loc r)}, where LangRef \
          (\"Complex Constants\") says \"Complex constants are a (potentially recursive) \
          combination of simple constants and smaller complex constants\""
      else none
    | .vec es | .arr es | .struct es => TValue.allConstWhy ns es
    | .splat e => e.constWhy ns
    | .cast op (.mk s w) t => if !op.const then
        some s!"a {Printer.castOp op} constant, an operation LangRef (\"Constant Expressions\") \
          lists for no constant expression"
      else match castWhy op s t with
        | some e => some s!"a cast constant: {e}"
        | none => w.constWhy ns true
    | .gep _ src b idx => ((gepIdxWhy src idx).map (s!"a getelementptr constant: {·}")).orElse
        fun _ => (b.constWhy ns).orElse fun _ => TValue.allConstWhy ns idx
    | .glob _ | .int _ | .float _ | .null | .undef | .poison | .zero => none

  /-- Why typed operand `v`, a member of a constant, is outside LangRef's constants
  (`Value.constWhy`), or `none`. -/
  def TValue.constWhy (ns : Array String) : TValue → Option String
    | .mk _ v => v.constWhy ns true

  /-- Why one of the typed operands `es`, members of a constant, is outside LangRef's constants
  (`Value.constWhy`), the first, or `none`. -/
  def TValue.allConstWhy (ns : Array String) : List TValue → Option String
    | [] => none
    | e :: es => (e.constWhy ns).orElse fun _ => TValue.allConstWhy ns es
end

/-- Why an operand of function `fn`, of a statement or a terminator, the first in block order,
reachable or not, is or holds a constant outside LangRef's constants (`Value.constWhy` at every
depth: a local inside a constant, a cast constant of an operation "Constant Expressions" does not
list, or one `castWhy` refuses), or `none`. The start of every function the semantics runs
(`Func.check`) refuses such a function by this, so a hand-built function the semantics runs reads
a register only as an operand itself, and evaluates only cast constants the cast instruction's
rule admits. -/
def Func.constBad (fn : Func) : Option String :=
  let bad := fun (vs : List TValue) => vs.findSome? fun | .mk _ v => v.constWhy fn.names false
  fn.blocks.toList.findSome? fun b =>
    (b.stmts.toList.findSome? fun s => bad s.inst.operands).orElse fun _ => bad b.term.operands

/-- Why function `fn` is a definition LangRef forbids by its name, or `none`: a defined function
(one with blocks) whose name is in the namespace `llvm.` (LangRef, "Intrinsic Functions":
"Intrinsic function names must all start with an "llvm." prefix. This prefix is reserved in
LLVM for intrinsic names; thus, function names may not begin with this prefix. Intrinsic
functions must always be external functions: you cannot define the body of intrinsic
functions."). A declaration so named passes: it is an intrinsic's. The importer
(`Module.check`, on every function of the module) and the start of every function the semantics
runs (`Func.check`) refuse such a definition by this one definition. The name is compared by its
characters (`List.isPrefixOf`), which the kernel evaluates. -/
def Func.reservedBad (fn : Func) : Option String :=
  if !fn.blocks.isEmpty && "llvm.".toList.isPrefixOf fn.name.toList then
    some s!"not well formed: a definition of '@{fn.name}', a name in the namespace 'llvm.', \
      which LangRef reserves for intrinsics, whose bodies cannot be defined"
  else none

/-- Why module `md` holds a name LangRef reserves, or `none`: a defined function in the namespace
`llvm.` (`Func.reservedBad`), then a global variable in it (LangRef, "Intrinsic Global
Variables": "This section and all globals that start with "llvm." are reserved for use by
LLVM"; this library gives none of them a meaning, so `@llvm.used` is refused, not given
storage). The importer
(`Module.check`) and the start of every function the semantics runs (`Func.check`) refuse such a
module by this one definition; names are compared by their characters (`List.isPrefixOf`). -/
def Module.reservedBad (md : Module) : Option String :=
  (md.funcs.toList.findSome? Func.reservedBad).orElse fun _ =>
    (md.globals.toList.find? fun g => "llvm.".toList.isPrefixOf g.name.toList).map fun g =>
      s!"unsupported: the global variable '@{g.name}', a name in the namespace 'llvm.', which \
        LangRef reserves for LLVM's own variables (\"Intrinsic Global Variables\": all globals \
        that start with 'llvm.' are reserved for use by LLVM); this library gives none of them \
        a meaning"

/-- Why module `md`'s explicit `target triple` names no target this library reads, or `none`: a
triple whose architecture, the text before the first `-` (all of it when there is none), is none
of the architectures of `Target.all` (`Module.target?`), whose one entry is NVPTX's `nvptx64`,
the backend with 64-bit addresses (`nvptx64-nvidia-cuda` is the one Mojo writes; Triton's files
write none, and a module with no triple passes, read as the table's first target). LangRef,
"Target Triple": the triple "is passed along to the backend so that it generates code for the
proper architecture", and its first identifier is the architecture
("ARCHITECTURE-VENDOR-OPERATING_SYSTEM"). The semantics reads every module as NVPTX's (its
special registers, address spaces, `llvm.nvvm.*` intrinsics and inline PTX), so another
architecture is refused, and so is the 32-bit `nvptx`, whose pointers and PTX `.address_size` are
32 bits while every inline-PTX address register this library accepts for a pointer is 64 bits.
`Module.check` runs this one check on every module. -/
def Module.tripleBad (md : Module) : Option String :=
  md.triple.bind fun t =>
    if md.target?.isSome then none else
      some s!"unsupported: the target triple \"{t}\", whose architecture is none of \
        {", ".intercalate (Target.all.flatMap (·.arches))}, the architectures of the backends \
        this library reads (LangRef, \"Target Triple\": the triple \"is passed along to the \
        backend so that it generates code for the proper architecture\")"

/-- The linkage types LangRef lists ("Linkage Types") other than `external` and `extern_weak`. -/
def linkTypes : List String :=
  ["private", "internal", "available_externally", "linkonce", "weak", "common", "appending",
   "linkonce_odr", "weak_odr"]

/-- Why global `g` has linkage, preemption or visibility keywords LangRef does not allow
(`Parser.linkKwsBad false`: one the global grammar does not place before the type or this library
does not read, two of one kind, out of order, or `internal` or `private` with a visibility other
than the default), or, if a declaration (no initializer), a linkage type other than `external` or
`extern_weak` (`linkTypes`), or `none` (`Module.declLinkBad`). -/
def Global.linkBad (g : Global) : Option String :=
  ((Parser.linkKwsBad false g.linkage).map fun r => s!"not well formed: the global variable \
    '@{g.name}' has {r}").orElse fun _ =>
  if g.init.isSome then none else (g.linkage.find? linkTypes.contains).map
    fun k => s!"not well formed: the global variable '@{g.name}', declared with no initializer, \
      has the linkage {k}, where LangRef (\"Linkage Types\") says \"It is illegal for a global \
      variable or function declaration to have any linkage type other than external or \
      extern_weak\""

/-- Why function `f` has linkage, preemption or visibility keywords LangRef does not allow
(`Parser.linkKwsBad true`: one the function grammar does not place before the calling convention,
such as `unnamed_addr`, or this library does not read, two of one kind, out of order, or
`internal` or `private` with a visibility other than the default), or, if a declaration (no
blocks), a linkage type other than `external` or `extern_weak` (`linkTypes`), or `none`
(`Module.declLinkBad`). -/
def Func.linkBad (f : Func) : Option String :=
  ((Parser.linkKwsBad true f.linkage).map fun r => s!"not well formed: the function \
    '@{f.name}' has {r}").orElse fun _ =>
  if !f.blocks.isEmpty then none else (f.linkage.find? linkTypes.contains).map
    fun k => s!"not well formed: the declaration of '@{f.name}' has the linkage {k}, where \
      LangRef (\"Linkage Types\") says \"It is illegal for a global variable or function \
      declaration to have any linkage type other than external or extern_weak\""

/-- Why a global variable or function of module `md` has linkage, preemption or visibility
keywords LangRef does not allow (`Parser.linkKwsBad`: one the grammar does not place there or
this library does not read, such as `unnamed_addr` before a function's calling convention or the
linkage `weak`, two of one kind, out of order, or `internal` or `private` with `hidden` or
`protected`; "Visibility Styles": "A symbol with internal or private linkage must have default
visibility"), or a declaration of it, a global variable with no
initializer or a function with no blocks, has a linkage type other than `external` or
`extern_weak`, the first, globals first, or `none` (LangRef, "Linkage Types": "It is illegal for
a global variable or function declaration to have any linkage type other than external or
extern_weak"; `Global.linkBad`, `Func.linkBad`). So `@g = internal addrspace(3) global i32` is
refused, not read as the dynamic shared block, and so is `@g = internal hidden addrspace(3) global
i32 undef`. The importer (`Module.check`) and the start of every function the semantics runs
(`Func.check`) refuse such a module by this one definition. -/
def Module.declLinkBad (md : Module) : Option String :=
  (md.globals.toList.findSome? Global.linkBad).orElse fun _ =>
    md.funcs.toList.findSome? Func.linkBad

/-- Why a global variable of module `md`, the first, is outside LangRef's types, or `none`: its
address space is one `spaceOk` refuses (LangRef, "Data Layout": "The value of <as> must be in
the range [1,2^24)"); its type is one `Ty.sizedBad` refuses (it has no size, LangRef "Global
Variables": "Global variables define regions of memory allocated at compilation time", and a
`void` one would be given a block of no bytes; or it is or holds a type LangRef does not allow:
a vector of no elements or of elements no scalar, an integer of no bits or of more than 2^23, a
pointer of an address space `spaceOk` refuses); or a type written in its initializer is
(`Value.tys`). So `@g = internal addrspace(3) global <0 x i32> undef` and a hand-built shared
`void` global are refused, not given a block of no bytes. A function's result and parameter
types are `Attr.sigBad`'s, a statement's and a terminator's written types `Stmt.tyBad`'s and
`Term.tyBad`'s, by the same `Ty.sizedBad`; an initializer's value is its type's (`Value.typeBad`,
at import). The importer (`Module.check`) and the start of every function the semantics runs
(`Func.check`) refuse such a module by this one definition. -/
def Module.tyBad (md : Module) : Option String :=
  md.globals.toList.findSome? fun g =>
    (if spaceOk g.addrSpace then none else some s!"global '@{g.name}' in address space \
      {g.addrSpace}, not below 2^24, where LangRef (\"Data Layout\") says \"The value of <as> \
      must be in the range [1,2^24)\"").orElse fun _ =>
    (g.ty.sizedBad.map fun r => s!"global '@{g.name}' of type {Printer.ty g.ty}, {r}").orElse
      fun _ => ((g.init.map Value.tys).getD []).findSome? fun (t : Ty) => t.sizedBad.map fun r =>
        s!"initializer of global '@{g.name}' holds type {Printer.ty t}, {r}"

/-- Why a local that names one of the parameters of function `fn` is read at a type that is not
the parameter's (`Ty.same`), the first in block order, statements before the terminator, or
`none`. Each operand's locals are read at every depth of a constant, each at the type it is
written at (`TValue.allLocs`: an operand itself, and an element of a vector, array or structure
constant, a `splat`'s element, a cast constant's operand, a `getelementptr` constant's base or
index, such as `i32 %0` in the vector constant `<1 x i32> <i32 %0>`). A local's type is its
definition's: the importer's typing reads every local so, at every depth of a constant too
(`Func.typeBad`, which refuses such an operand at import, with its place), and the semantics
reads a register's value whatever type its operand is written at, so the start of every function
(`Func.check`) refuses such a function by this, for a `Program` built otherwise (a `float`
parameter read by `add i32`; one inside a constant, such as an `i32` vector element, the start
refuses before this, by `Func.constBad`). The locals a statement defines
are the importer's typing's alone: this reads no data layout, which an `alloca`'s result type
needs. -/
def Func.paramUseBad (fn : Func) : Option String :=
  let bad : Ty × Nat → Option String := fun (t, r) =>
    (fn.params.zipIdx.find? fun (p, _) => p.name == some r).bind fun (p, j) =>
      if t.same p.ty then none
      else some s!"an operand %{fn.names.getD r ""} written at type {Printer.ty t}, where \
        parameter {j} (from 0), which defines it, is of type {Printer.ty p.ty}"
  fn.blocks.toList.findSome? fun b =>
    (b.stmts.toList.findSome? fun s => (TValue.allLocs s.inst.operands).findSome? bad).orElse
      fun _ => (TValue.allLocs b.term.operands).findSome? bad

/-- The attributes among `as`, the attributes of one parameter, argument or result, that this
library reads as ABI attributes, in their order: `zeroext`, `signext`, `inreg`, `byval(T)`,
`byref(T)` and `sret(T)`, and `align n` when `byval` or `byref` is among `as`. These are the ones a
call compares both ways with its callee's parameter (`Func.callBad`). The set is this library's
fragment, its choice among the attributes `Attr.places` reads, not a rule LangRef states as such:
LangRef ("Parameter Attributes") names "ABI attributes that affect how values are passed to/from
functions, like zeroext, inreg, byval, or sret" by example only, and says "Optimization
attributes do not have to match between call-site and function"; of the attributes read here,
`signext` is `zeroext`'s twin ("should be sign-extended to the extent required by the target's
ABI"), `byref` "is intended for representing ABI constraints", and `align` with `byval` gives "the
alignment of the stack slot to form" (with `byref`, "similar to byval"). Every other attribute
`Attr.places` reads is outside the fragment, so a call and its callee may differ in it: `nonnull`,
`noalias`, `dereferenceable`, `dereferenceable_or_null`, `align` without `byval` or `byref`,
`range`, `readnone`, `readonly`, `writeonly`, `captures`, `nocapture`, `nofree`, `returned` ("a
hint to the optimizer and code generator"), `immarg` (on a declaration's parameter only) and the
string attributes; and, by this library's choice, `noundef`, of which LangRef says "If memory
sanitizer is enabled, noundef becomes an ABI attribute" (a mode this library does not model), and
`elementtype`, which "may only be applied to pointer typed arguments or return values of intrinsic
calls" and "cannot be applied to parameters on function declarations", so it has no parameter to
match. -/
def Attr.abi (as : List Attr) : List Attr :=
  let copy := as.any (· matches .ty "byval" _ | .ty "byref" _)
  as.filter fun
    | .flag "zeroext" | .flag "signext" | .flag "inreg" | .ty "byval" _ | .ty "byref" _
    | .ty "sret" _ => true
    | .int "align" _ => copy
    | _ => false

/-- Why a function (`decl`: a declaration) or a call of result type `ret` cannot have the result
attributes `rs` and parameters or arguments of the types and attributes `ps` together, the reason
a phrase after the function or the call ("its `w` at position `j` (from 0) ...", `w` the word
for one of `ps`, "parameter" or "argument", or "its result ..."), the first of:
* `ret` is not `void` and has no size (`Ty.noSize`: `label`, `metadata`, or a vector, array or
  struct holding one), where LangRef ("Function Type") says "The return type of a function type
  is a void type or first class type — except for label and metadata types";
* one of a type with no size (`Ty.noSize`): `void`, which LangRef ("'call' Instruction") rules
  out ("All arguments must be of first class type"), or `label`, `metadata` or an aggregate
  holding one of the three (this library's restriction: no parameter of these has a value it
  reads);
* `ret`, then one of `ps`, a type that is or holds, at any depth, a vector of no elements or of
  an element type that is no integer, floating-point or pointer type, or an integer type of no
  bits or of more than 2^23 (`Ty.langBad`; LangRef, "Vector Type": "elementtype may be any
  integer, floating-point, pointer type", "Vectors of size zero are not allowed"; "Integer Type":
  "Any bit width from 1 bit to 2^23 (about 8 million) can be specified"), or a vector of 2^32
  lanes or more or an array of 2^64 elements or more (LLVM's assembler's limits);
* the result, then one of `ps`, with a type attribute or a `range` whose type is or holds such a
  type (`Attr.sizedTy?`, `Ty.langBad`, the same sentences: `ptr byval(<0 x i32>)` and `ptr
  byval(<1 x [1 x i32]>)`, while `ptr byval([0 x i32])`, `ptr byval(<1 x i32>)` and `ptr
  byval([1 x <1 x i32>])` pass);
* one marked `immarg` when `decl` is not set, on a defined function's parameter or at a call
  site (LangRef, "Parameter Attributes", immarg: "This is only valid on intrinsic declarations
  and cannot be applied to a call site or arbitrary function");
* one marked `immarg` with another attribute than `range` (this library's reading, LLVM's
  verifier's: "Attribute 'immarg' is incompatible with other attributes except the 'range'
  attribute"; LangRef's immarg entry states no such rule);
* one marked `sret` when `ret` is not `void` (LangRef, "Parameter Attributes", `sret(<ty>)`: "A
  function that accepts an sret argument must return void");
* a second one marked `sret`, or one marked `sret` past the first two positions (this library's
  reading, which LLVM's verifier enforces: "Cannot have multiple 'sret' parameters!", "Attribute
  'sret' is not on first or second parameter!"; the `sret` entry states neither);
* one marked with two of `byval`, `byref`, `sret` and `inreg` (LangRef, `inalloca`, calls
  "inreg, nest, sret, or byval" "attributes that affect argument storage"; LLVM's verifier:
  "Attributes 'byval', 'inalloca', 'preallocated', 'inreg', 'nest', 'byref', and 'sret' are
  incompatible!"), two of `zeroext` and `signext`, two of `readnone`, `readonly` and `writeonly`,
  or both `sret` and `returned` (this library's reading, the verifier's: "Attributes 'zeroext and
  signext' are incompatible!", "Attributes 'readnone and readonly' are incompatible!", "Attributes
  'sret and returned' are incompatible!"; the section's other sentences of the kind, of `inalloca`,
  `nest`, `swiftself`, `swiftasync`, `swifterror` ("only one") and `writable` ("cannot be combined
  with readnone"), name attributes the parser does not read);
* a result marked with two of one of those groups (the same rules: of the attributes a result
  may have, `zeroext` and `signext`);
* a second one marked `returned` (LangRef, `returned`: "can only be applied to one parameter");
* one marked `returned` whose type and `ret` are not valid operands of `bitcast` (LangRef,
  `returned`: "The parameter and the function return type must be valid operands for the bitcast
  instruction", read by `castWhy .bitcast`, the cast's own rule: `void` never, pointers of one
  address space, or types of one size in bits that are no pointers or aggregates).
The importer refuses such a function and such a call, and so do the start (`Func.check`) of every
function and the interpreter's call (`Func.callBad`), by this one definition. -/
def Attr.sigBad (decl : Bool) (w : String) (ret : Ty) (rs : List Attr)
    (ps : List (Ty × List Attr)) : Option String :=
  let key : Attr → String := fun | .flag k | .ty k _ => k | _ => ""
  let pos (j : Nat) : String := s!"its {w} at position {j} (from 0)"
  let marked (k : String) := (ps.zipIdx.filter fun ((_, as), _) => as.any (key · == k)).map (·.2)
  let srets := marked "sret"
  let rets := marked "returned"
  let held := fun (as : List Attr) => (as.filterMap Attr.sizedTy?).any Ty.langBad
  let groups := [["byval", "byref", "sret", "inreg"], ["zeroext", "signext"],
    ["readnone", "readonly", "writeonly"], ["sret", "returned"]]
  let groupBad (as : List Attr) : Option (List Attr × List String) := groups.findSome? fun g =>
    let xs := as.filter (g.contains <| key ·)
    if xs.length < 2 then none else some (xs, g)
  (if ret.noSize && !(ret matches .void) then
    some s!"its result of type {Printer.ty ret}, which is not void and has no size, where LangRef \
      (\"Function Type\") says \"The return type of a function type is a void type or first \
      class type — except for label and metadata types\" (and \"Array Type\", \"Vector Type\", \
      \"Structure Type\": an element or a field has a size)"
  else none)
  |>.orElse fun _ => (ps.zipIdx.findSome? fun ((t, _), j) => if t.noSize then
    some s!"{pos j} of type {Printer.ty t}, which has no size, where LangRef (\"'call' \
      Instruction\") says \"All arguments must be of first class type\" (void is none; a label \
      or metadata one, or an aggregate holding one, this library's restriction)"
    else none)
  |>.orElse fun _ => (((if ret.langBad then some "its result" else none).orElse fun _ =>
      (ps.zipIdx.find? (·.1.1.langBad)).map (pos ·.2)).map fun w => s!"{w} of a type holding a \
    vector of no elements or of elements that are no integers, floats or pointers, where LangRef \
    (\"Vector Type\") says \"elementtype may be any integer, floating-point, pointer type\" and \
    \"Vectors of size zero are not allowed\", or an integer type of no bits or of more than 2^23 \
    (\"Integer Type\"), or a vector of 2^32 lanes or more or an array of 2^64 elements or more \
    (LLVM's assembler's limits)")
  |>.orElse fun _ => (((if held rs then some "its result" else none).orElse fun _ =>
      (ps.zipIdx.find? (held ·.1.2)).map (pos ·.2)).map fun w => s!"{w} with a type attribute \
    whose type holds a vector of no elements or of elements that are no integers, floats or \
    pointers, where LangRef (\"Vector Type\") says \"elementtype may be any integer, \
    floating-point, pointer type\" and \"Vectors of size zero are not allowed\"")
  |>.orElse fun _ => (if decl then none else (marked "immarg").head?.map fun j =>
    s!"{pos j} marked immarg, where LangRef (\"Parameter Attributes\", immarg) says \"This is \
      only valid on intrinsic declarations and cannot be applied to a call site or arbitrary \
      function\"")
  |>.orElse fun _ => (ps.zipIdx.findSome? fun ((_, as), j) =>
    if as.any (key · == "immarg") && as.any (fun a => !(key a == "immarg" || a matches .range ..))
    then some s!"{pos j} marked {Printer.attrs as}, where this library admits immarg with no \
      other attribute but range (its reading, LLVM's verifier's: \"Attribute 'immarg' is \
      incompatible with other attributes except the 'range' attribute\")"
    else none)
  |>.orElse fun _ => (if ret matches .void then none else srets.head?.map fun j =>
    s!"{pos j} marked sret with a result of type {Printer.ty ret}, where LangRef \
      (\"Parameter Attributes\", sret) says \"A function that accepts an sret argument must \
      return void\"")
  |>.orElse fun _ => ((srets.drop 1).head?.map fun j =>
    s!"{pos j} marked sret after position {srets.headD 0}, where this library admits one sret \
      parameter (its reading, LLVM's verifier's: \"Cannot have multiple 'sret' parameters!\")")
  |>.orElse fun _ => ((srets.find? (1 < ·)).map fun j =>
    s!"{pos j} marked sret, past the first two, where this library admits sret on the first or \
      the second parameter only (its reading, LLVM's verifier's: \"Attribute 'sret' is not on \
      first or second parameter!\")")
  |>.orElse fun _ => (ps.zipIdx.findSome? fun ((_, as), j) => (groupBad as).map fun (xs, g) =>
    s!"{pos j} marked {Printer.attrs xs}, where this library admits at most one of \
      {", ".intercalate g} on one parameter (its reading, LLVM's verifier's: \"Attributes ... \
      are incompatible!\"; LangRef, \"Parameter Attributes\", inalloca, calls \"inreg, nest, \
      sret, or byval\" \"attributes that affect argument storage\")")
  |>.orElse fun _ => ((groupBad rs).map fun (xs, g) =>
    s!"its result marked {Printer.attrs xs}, where this library admits at most one of \
      {", ".intercalate g} on one result (its reading, LLVM's verifier's: \"Attributes \
      'zeroext and signext' are incompatible!\")")
  |>.orElse fun _ => ((rets.drop 1).head?.map fun j =>
    s!"{pos j} marked returned after position {rets.headD 0}, where LangRef \
      (\"Parameter Attributes\", returned) says it \"can only be applied to one parameter\"")
  |>.orElse fun _ => (rets.head?.bind fun j =>
    ((ps[j]?).bind fun (t, _) => castWhy .bitcast t ret).map fun e =>
    s!"{pos j} marked returned with a result of type {Printer.ty ret} ({e}), where LangRef \
      (\"Parameter Attributes\", returned) says \"The parameter and the function return type \
      must be valid operands for the bitcast instruction\"")

/-- Why function `f` cannot be called by a call this library reads, or be declared as an intrinsic:
its calling convention is not the default one, C (none written, or `ccc`), the reason a phrase after
the function's name, naming the convention. The parser reads no call's own convention (it refuses
one), so every call is of the default (LangRef, "'call' Instruction": "If none is specified, the
call defaults to using C calling conventions"), and "The calling convention of the call must match
the calling convention of the target function, or else the behavior is undefined"; a `ptx_kernel` is
a PTX `.entry`, a kernel entry point (PTX ISA 9.5, section 11.3.1), not a `.func` a call returns
from (section 11.3.2). The importer refuses an intrinsic declaration and a call of a function of the
module with such a convention, and so do the start (`Func.check`) of a declaration and the
interpreter's call (`Func.callBad`), by this one definition. -/
def Func.convBad (f : Func) : Option String :=
  match f.cconv with
  | none | some "ccc" => none
  | some c => some s!"has the calling convention {c}, where every call this library reads is of \
      the default one, ccc, and LangRef (\"'call' Instruction\") says \"The calling \
      convention of the call must match the calling convention of the target function, or else \
      the behavior is undefined\""

/-- Why a direct call of `g` with result type `ret` and the arguments `args` (each a typed operand
with its call-site attributes) does not match `g`, the reason a phrase after "the call": `g`'s
calling convention is not the call's, the default (`Func.convBad`); the arguments with the result
type are ones `Attr.sigBad` refuses (the signature rules, at the call site: a call-site `sret`
needs a `void` call); an argument's ABI attributes (`Attr.abi`) are not those of `g`'s parameter
at its position, compared both ways, so an attribute on one side only and one typed attribute at
two types are refused (LangRef, "Parameter Attributes": "ABI attributes must be specified both at
the function declaration/definition and call-site, otherwise the behavior may be undefined"); or
`g`'s result has an ABI attribute, which no call this library reads has (the parser reads no
call's result attributes, of which LangRef, "'call' Instruction", says "Only 'zeroext',
'signext', 'noext', and 'inreg' attributes are valid here"). The importer refuses such a call of
every function of the module, defined or declared, and so does the interpreter's call (`exec`),
by this one definition. -/
def Func.callBad (g : Func) (ret : Ty) (args : List (TValue × List Attr)) : Option String :=
  let txt (xs : List Attr) := if xs.isEmpty then "none" else Printer.attrs xs
  (g.convBad.map fun e => s!"calls '@{g.name}', which {e}")
  |>.orElse fun _ => ((Attr.sigBad false "argument" ret [] (args.map fun (⟨t, _⟩, as) =>
    (t, as))).map fun e => s!"has {e}")
  |>.orElse fun _ => (args.zipIdx.findSome? fun ((_, as), j) =>
    let a := Attr.abi as
    let b := Attr.abi (((g.params[j]?).map (·.attrs)).getD [])
    if a.all b.contains && b.all a.contains then none else
    some s!"has its argument {j} (from 0) with the ABI attributes {txt a}, and parameter {j} of \
      '@{g.name}' with {txt b}, where LangRef (\"Parameter Attributes\") says \"ABI attributes \
      must be specified both at the function declaration/definition and call-site, otherwise \
      the behavior may be undefined\"")
  |>.orElse fun _ =>
    let b := Attr.abi g.retAttrs
    if b.isEmpty then none else
    some s!"calls '@{g.name}', whose result has the ABI attributes {Printer.attrs b}, which no \
      call this library reads has (the parser reads no call's result attributes), where LangRef \
      (\"Parameter Attributes\") says \"ABI attributes must be specified both at the function \
      declaration/definition and call-site, otherwise the behavior may be undefined\""

/-- The type of the result of instruction `i`, read from its written types and the data layout
`l` (LangRef, each instruction's "Syntax" and "Semantics"): the type an arithmetic instruction, a
`phi` or a `load` names; the operand's type for `fneg`, `select` (its first arm), `insertvalue`,
`insertelement` and `atomicrmw` (its value operand); `i1`, or `<n x i1>` at a vector of `n`
lanes, for `icmp` and `fcmp`; a cast's target type; a pointer of the layout's `alloca` address
space for `alloca`; for `getelementptr`, `gepTy` of the base's type and the indices; for
`extractvalue`, the type its indices reach in the aggregate's type (`Ty.atIndices`); a vector's
element type for `extractelement`; `<m x e>` for a `shufflevector` of vectors of `e` with a mask
of `m` lanes; a call's result type. `none` where the written types give none (an index past a
struct's fields or an array's elements, a non-vector operand of `extractelement` or
`shufflevector`, a `getelementptr` base that is no pointer or vector of pointers) and for
`store`; the importer refuses a statement other than a `store` that gives `none`
(`Func.defBad`). -/
def Inst.resTy (l : Sem.Layout) : Inst → Option Ty
  | .bin _ _ t _ _ | .fbin _ _ t _ _ | .phi t _ | .load _ t _ _ => some t
  | .fneg _ (.mk t _) | .select _ _ (.mk t _) _ | .insertvalue (.mk t _) _ _
  | .insertelement (.mk t _) _ _ | .atomicrmw _ _ _ (.mk t _) _ _ _ => some t
  | .icmp _ t _ _ | .fcmp _ _ t _ _ => some (match t with
    | .vec n _ => .vec n (.int 1)
    | _ => .int 1)
  | .cast _ _ ty => some ty
  | .alloca .. => some (.ptr l.allocaSpace)
  | .gep _ _ (.mk bt _) idx => gepTy bt idx
  | .extractvalue (.mk t _) idx => t.atIndices idx
  | .extractelement (.mk (.vec _ e) _) _ => some e
  | .shufflevector (.mk (.vec _ e) _) _ (.mk (.vec m _) _) => some (.vec m e)
  | .call _ ret _ _ => some ret
  | _ => none

mutual
  /-- Why operand `v`, written at type `t`, is not of type `t`, or `none` if it is (LangRef, "Simple
  Constants", "Complex Constants", "Constant Expressions", and each instruction's operand types): a
  local `%r` whose type `rt r` (its definition's) is not `Ty.same` as `t` (a local of no known type,
  `rt r = none`, passes: that branch is unreachable for a function the importer accepts, since
  `Func.defBad` refuses first a local no parameter or statement defines, a use its definition does
  not dominate (where the entry reaches it) and a defining statement of no type, so every local
  typed here is defined and dominating, at its definition's type); an integer constant at no integer
  type; a floating-point literal at no floating-point type, or one that is no value of its
  floating-point type (`Sem.litOk`: a `0xH` literal at `float`, an `f0x` literal of a `half`'s
  width at `float`, a `0x` literal not exact at `float`, a decimal one that overflows or
  underflows at its type); `null` at no pointer type; a global at
  no pointer type, or at `ptr addrspace(k)` when `gs` gives it another address space (a global's
  declared one, 0 for a function: `Module.spaces`), or one `gs` does not know (no global or function
  of the module declares it, or an intrinsic `@llvm.*`, whose address is not a value); a vector,
  array or struct constant at another kind of type, or of another number of elements or fields than
  `t`, or with an element or field written at another type than `t`'s, or one that is not of its own
  written type (at every depth); a `splat` at no vector type, or of another type than the vector's
  element, or whose value is not of it; a `getelementptr` constant whose base is no pointer or
  vector of pointers or whose vector arguments have different lane counts or with an index of no
  integer or vector of integers type (`gepTy` is `none`), or whose type `gepTy` (the instruction's,
  `Inst.resTy`) is not `Ty.same` as `t`, or with a base or an index not of its written type; a cast
  constant whose target type is not `t`, that is no cast LangRef admits between its operand's
  written type and its target type (`castWhy`, the cast instruction's rule), or whose operand is not
  of its written type. `undef`, `poison` and `zeroinitializer` are of every type. The reason names
  the operand (`Printer.value` with the function's names `ns`) or the constant's kind, and both
  types. -/
  def Value.typeBad (rt : Nat → Option Ty) (gs : String → Option Nat)
      (ns : Array String) (t : Ty) : Value → Option String
    | .loc r => match rt r with
      | some t' => if t'.same t then none
        else some s!"{Printer.value ns (.loc r)} of type {Printer.ty t'} written at type \
          {Printer.ty t}"
      | none => none
    | .int k => if t matches .int _ then none
      else some s!"the integer constant {k} written at type {Printer.ty t}"
    | .float l => match t with
      | .fp f => if Sem.litOk f l then none
        else some s!"the floating-point constant {Printer.floatLit l}, which is no value of type \
          {Printer.ty t} (Sem.litOk: its form and its value; LangRef, \"Simple Constants\")"
      | _ => some s!"the floating-point constant {Printer.floatLit l} written at type \
        {Printer.ty t}"
    | .null => if t matches .ptr _ then none
      else some s!"null written at type {Printer.ty t}"
    | .glob g => match t with
      | .ptr k => match gs g with
        | some k' => if k == k' then none
          else some s!"the global {Printer.value ns (.glob g)} of address space {k'} written at \
            type {Printer.ty t}"
        | none => some (if g.startsWith "llvm." then
            s!"the intrinsic {Printer.value ns (.glob g)} as a value, whose address LangRef \
              forbids taking (an intrinsic is only a call's callee)"
          else s!"{Printer.value ns (.glob g)}, which no global or function of the module \
            declares")
      | _ => some s!"the global {Printer.value ns (.glob g)} written at type {Printer.ty t}"
    | .undef | .poison | .zero => none
    | .vec es => match t with
      | .vec n e => if es.length != n then
          some s!"a vector constant of {nounCount es.length "element"}{ownTy (.vec es.length) es} \
            written at type {Printer.ty t}"
        else TValue.allTypeBad rt gs ns e es
      | _ => some s!"a vector constant written at type {Printer.ty t}"
    | .arr es => match t with
      | .arr n e => if es.length != n then
          some s!"an array constant of {nounCount es.length "element"}{ownTy (.arr es.length) es} \
            written at type {Printer.ty t}"
        else TValue.allTypeBad rt gs ns e es
      | _ => some s!"an array constant written at type {Printer.ty t}"
    | .struct es => match t with
      | .struct fs => if es.length != fs.length then
          some s!"a struct constant of {nounCount es.length "field"}, of type \
            {Printer.ty (.struct (es.map fun (.mk te _) => te))}, written at type {Printer.ty t}"
        else TValue.fieldsTypeBad rt gs ns fs es
      | _ => some s!"a struct constant written at type {Printer.ty t}"
    | .splat (.mk te v) => match t with
      | .vec _ el => if !te.same el then
          some s!"a splat of type {Printer.ty te} written at type {Printer.ty t}"
        else v.typeBad rt gs ns te
      | _ => some s!"a splat constant written at type {Printer.ty t}"
    | .gep _ _ (.mk bt bv) idx => match gepTy bt idx with
      | some d => if d.same t then
          (bv.typeBad rt gs ns bt).orElse fun _ => TValue.anyTypeBad rt gs ns idx
        else some s!"a getelementptr constant of type {Printer.ty d} written at type \
          {Printer.ty t}"
      | none => some s!"a getelementptr constant {gepWhy bt idx}"
    | .cast op (.mk s w) ty => if !ty.same t then
        some s!"a cast constant to type {Printer.ty ty} written at type {Printer.ty t}"
      else match castWhy op s ty with
        | some e => some s!"a cast constant: {e}"
        | none => w.typeBad rt gs ns s

  /-- Why typed operand `v` is not of its written type (`Value.typeBad`), or `none`. -/
  def TValue.typeBad (rt : Nat → Option Ty) (gs : String → Option Nat)
      (ns : Array String) : TValue → Option String
    | .mk t v => v.typeBad rt gs ns t

  /-- Why one of the elements `es` of a vector or array constant of element type `e` is written
  at another type than `e` or is not of its written type (`Value.typeBad`), or `none`. -/
  def TValue.allTypeBad (rt : Nat → Option Ty) (gs : String → Option Nat)
      (ns : Array String) (e : Ty) : List TValue → Option String
    | [] => none
    | .mk te v :: es => if !te.same e then
        some s!"an element written at type {Printer.ty te} in a constant of elements of type \
          {Printer.ty e}"
      else (v.typeBad rt gs ns te).orElse fun _ => TValue.allTypeBad rt gs ns e es

  /-- Why one of the fields `es` of a struct constant of field types `fs` (as many as `es`) is
  written at another type than its field's or is not of its written type (`Value.typeBad`), or
  `none`. -/
  def TValue.fieldsTypeBad (rt : Nat → Option Ty) (gs : String → Option Nat)
      (ns : Array String) : List Ty → List TValue → Option String
    | f :: fs, .mk te v :: es => if !te.same f then
        some s!"a field written at type {Printer.ty te} in a struct constant whose field is of \
          type {Printer.ty f}"
      else (v.typeBad rt gs ns te).orElse fun _ => TValue.fieldsTypeBad rt gs ns fs es
    | _, _ => none

  /-- Why one of the typed operands `es` is not of its written type (`TValue.typeBad`), or
  `none`. -/
  def TValue.anyTypeBad (rt : Nat → Option Ty) (gs : String → Option Nat)
      (ns : Array String) : List TValue → Option String
    | [] => none
    | e :: es => (e.typeBad rt gs ns).orElse fun _ => TValue.anyTypeBad rt gs ns es
end

/-- Why a call of function `d` with result type `ret` and arguments `args` is not at `d`'s
signature: a result type not `Ty.same` as `d`'s, another number of arguments than its parameters,
or an argument written at another type than its parameter's (`callTypeBad`'s rule, for the
function a call reaches). The importer refuses such a call (`callTypeBad`) and so does the start
of the calling function (`Func.callsBad`), by this one definition. -/
def Func.callTypeBad (d : Func) (ret : Ty) (args : List (TValue × List Attr)) : Option String :=
  if !ret.same d.ret then
    some s!"a call of @{Printer.name d.name} whose result is written at type {Printer.ty ret}, \
      declared {Printer.ty d.ret}"
  else if args.length != d.params.length then
    some s!"a call of @{Printer.name d.name} with {nounCount args.length "argument"}, declared \
      with {nounCount d.params.length "parameter"}"
  else (args.zip d.params).zipIdx.findSome? fun (((tv, _), p), j) => match tv with
    | .mk t _ => if t.same p.ty then none
      else some s!"argument {j} of a call of @{Printer.name d.name} written at type \
        {Printer.ty t}, declared {Printer.ty p.ty}"

/-- Why a call of `@g` with result type `ret` and arguments `args` is not at the signature of
`m`'s first function named `g` (the one a call reaches), `Func.callTypeBad` of that function: a
result type not `Ty.same` as the function's, another number of arguments than its parameters, or
an argument written at another type than its parameter's. `none` when `m` has no function of that
name (`Module.check` refuses that call) or the call is at the signature. For an intrinsic this is
LangRef's rule ("'call' Instruction", Semantics: "If the callee refers to an intrinsic function,
the signature of the call must match the signature of the callee."); for any other callee it is
this library's restriction, since LangRef makes such a mismatch target-specific ("Otherwise, if
the signature of the call does not match the signature of the called function, the behavior is
target-specific"), not ill-formed. -/
def callTypeBad (m : Module) (ret : Ty) (g : String) (args : List (TValue × List Attr)) :
    Option String :=
  match m.funcs.toList.find? (·.name == g) with
  | none => none
  | some d => d.callTypeBad ret args

/-- The family members that take a constant at some position, at the result type `ret` and the
parameter types `params` of a declaration: `cp.async.wait.group`, `vector.extract` at `ret` and
the first of `params`, and `ctlz` and `cttz` at `ret` (`Intrinsic.candidates_imm`: the members
of `Intrinsic.candidates` with an `Intrinsic.imm` position, in order). `Func.immPos` reads them. -/
def Intrinsic.immMembers (ret : Ty) (params : List Ty) : List Intrinsic :=
  [.cpAsyncWait, .extract ret (params.headD .void)] ++
    [true, false].map (Intrinsic.countZeros · ret)

/-- The members a declaration `ret @name(params)` could be (`Intrinsic.candidates`) that take a
constant at some position (`Intrinsic.imm` not empty) are `Intrinsic.immMembers ret params`, in
order: for every name and signature. -/
theorem Intrinsic.candidates_imm (name : String) (ret : Ty) (params : List Ty) :
    (Intrinsic.candidates name ret params).filter (!·.imm.isEmpty) =
      Intrinsic.immMembers ret params := by
  unfold Intrinsic.candidates Intrinsic.immMembers
  cases Mma.ofName? name <;> rfl

/-- Whether family member `i` is the one function `d` declares: `i`'s LLVM name is `d`'s and
its signature is `d`'s result and parameter types (`Ty.same`, which the kernel evaluates), as
`Intrinsic.ofDecl` requires of the member it finds. `Func.check` refuses a declaration read as a
member it does not declare (a `Program` built otherwise than by the importer). The signature is
compared first: the kernel compares two types faster than two names. -/
def Func.declares (d : Func) (i : Intrinsic) : Bool :=
  match i.sig with
    | some (r, ps) => r.same d.ret && Ty.sameAll ps (d.params.map (·.ty)) && i.name == some d.name
    | none => false

/-- Why function `f`, a declaration (no blocks), is none this library reads, or `none` (also for
every definition): a calling convention other than the default (`Func.convBad`); a parameter
marked `byval`, whose callee reads "a hidden copy of the pointee" (LangRef, "Parameter
Attributes", byval) while every intrinsic here reads the pointer the caller passes, so `declare
void @llvm.lifetime.start.p0(ptr byval(i32))` called with `ptr byval(i32) %a` would start a copy,
no `alloca`; or a name and signature that are no supported intrinsic's (no member of
`Intrinsic.candidates`, the members `Intrinsic.ofDecl` searches, that `f` declares,
`Func.declares`: LLVM name and signature exactly the declaration's; LangRef gives each
intrinsic's signature in its Syntax, such as "declare void @llvm.lifetime.start(ptr
captures(none) <ptr>)"), so `declare i32 @llvm.lifetime.start.p0(ptr)` and `declare i64
@llvm.ctlz.i32(i32, i1)` are refused. The importer (`Module.check`) and the
start of every function the semantics runs (`Func.check`, over every declaration of the module,
before a call or a lifetime marker is read) refuse by this one definition, which the kernel
evaluates (`Ty.same`). -/
def Func.declBad (f : Func) : Option String :=
  if !f.blocks.isEmpty then none
  else match f.convBad with
    | some e => some s!"unsupported: the declaration of '@{f.name}' {e}"
    | none =>
      if f.params.any (·.attrs.any (· matches .ty "byval" _)) then
        some s!"unsupported: the declaration of '@{f.name}' has a parameter marked byval, for \
          which LangRef (\"Parameter Attributes\", byval) says \"a hidden copy of the pointee is \
          made between the caller and the callee\", while this library's intrinsics read the \
          caller's pointer"
      else if (Intrinsic.candidates f.name f.ret (f.params.map (·.ty))).any f.declares then none
      else some s!"unsupported intrinsic '@{f.name}' (declared, not defined)"

/-- The argument positions (from 0) at which a call of function `d` must pass a constant: those
`Intrinsic.imm` gives the first family member of `d`'s name among the members that take a
constant somewhere at the result type `d` declares or at its first parameter's type
(`Intrinsic.immMembers`, the list of `Intrinsic.candidates_imm`), whatever `d`'s attributes (the
second argument of `llvm.ctlz` and `llvm.cttz`: LangRef, "'llvm.ctlz.*' Intrinsic", Arguments:
"The second argument is a constant flag"; the index of `llvm.vector.extract`; the operand of
`cp.async.wait.group`), then the other positions of the parameters `d` marks `immarg` (LangRef,
"Parameter Attributes", immarg: "This indicates the parameter is required to be an immediate
value"), in parameter order. A declaration `i64 @llvm.ctlz.i32(i32, i1)`, whose result is not
the type its name mangles, has its name's flag position all the same, by the member at its first
parameter's type. The importer (`Module.check`), the start of the calling function
(`Func.callsBad`, in `Func.check`) and the interpreter's call (`Func.callPreBad`, in `exec`,
before it dispatches to the callee) read the positions here. The lists are those of
`Intrinsic.immMembers` rather than the filter of all the candidates: the same members, and an
evaluation, `whnf` included, that compares names and parses none. The two types are the only ones
a member's name there mangles (`cp.async.wait.group` none, `vector.extract` its result and first
parameter, `ctlz` and `cttz` their result, which is their first parameter's type), so a member at
another parameter's type is never one `d` declares (`Func.declares`), and the importer refuses a
declaration that declares none (`Intrinsic.ofDecl`). -/
def Func.immPos (d : Func) : List Nat :=
  let ps := d.params.map (·.ty)
  let is := (([d.ret, ps.headD .void].flatMap fun t => Intrinsic.immMembers t ps).find? fun i =>
    i.name == some d.name).toList.flatMap Intrinsic.imm
  is ++ (d.params.zipIdx.filter fun (p, j) =>
    p.attrs.contains (.flag "immarg") && !is.contains j).map (·.2)

/-- The first position of `Func.immPos d` at which a call of `d` on the arguments `args` passes
an operand `Value.immargOk` refuses at its written type (a register, `undef`, `poison` or a
constant expression; a scalar integer or floating-point constant, or `zeroinitializer` at such a
type, is accepted), or `none`. A position past the arguments is not this check's (the call's
argument count is `Func.callTypeBad`'s). When `Value.immargOk` accepts every argument it is `none`
without `Func.immPos` (the same result, and an evaluation, `whnf` included, that never recognizes
the callee). -/
def Func.immAt (d : Func) (args : List (TValue × List Attr)) : Option Nat :=
  if args.all fun (⟨t, a⟩, _) => a.immargOk t then none else
  d.immPos.find? fun j => match args[j]? with
    | some (⟨t, a⟩, _) => !a.immargOk t
    | none => false

/-- Why a call of function `d` with fast-math flags `fm`, written result type `ret` and arguments
`args` is refused by its written form alone, the reason a phrase: flags on a result that is
no floating-point type (`FastMath.resultBad`, with LangRef's sentence, "'call' Instruction":
"Fast-math flags are only valid for calls that return supported floating-point types"); written
types that are not `d`'s signature (`Func.callTypeBad`); an operand that is no constant at a
position of `Func.immPos d` (`Func.immAt`); or arguments whose attributes `d` refuses
(`Func.callBad`: the calling convention, the ABI attributes compared both ways, the signature
rules at a call site). The importer refuses such a call by the same four definitions
(`Inst.staticBad`, `callTypeBad`, the immediate check and `callBad` of `Module.check`), the start
of the calling function by them too (`Func.staticBad` and `Func.callsBad`, in `Func.check`), and
the interpreter's call (`exec`) by this one, once it finds `d`: before it evaluates the arguments,
before any other check of the call and before it dispatches to the callee, a declaration or a
defined function. -/
def Func.callPreBad (d : Func) (fm : FastMath) (ret : Ty) (args : List (TValue × List Attr)) :
    Option String :=
  ((fm.resultBad "call" ret).map fun r => s!"{r}, where LangRef (\"'call' Instruction\") says \
    \"Fast-math flags are only valid for calls that return supported floating-point types\"")
  |>.orElse fun _ => (d.callTypeBad ret args)
  |>.orElse fun _ => ((d.immAt args).map fun j => s!"a call of @{Printer.name d.name} whose \
    argument {j} (from 0) is not a constant, where @{Printer.name d.name} takes one there \
    (Func.immPos: the intrinsic's Arguments in LangRef, or the declaration's immarg)")
  |>.orElse fun _ => (d.callBad ret args).map (s!"a call that {·}")

/-- Why parameter `p` of a function breaks a rule of `byval`, the class of the reason (`"not well
formed"` or `"unsupported"`) with a phrase after "parameter j (from 0) of '@f'", or `none`:
marked `byval` and not of a pointer type (not well formed: LangRef, "Parameter Attributes",
byval: "This attribute is only valid on LLVM pointer arguments"); marked `byval` and a pointer of
another address space than 0 (unsupported, this library's restriction: the launch and the
semantics make the hidden copy in the generic space, of type `ptr`); marked `byval` more than once
(unsupported); marked `byval(T)` with a type `T` of no size (not well formed: "The type’s
allocation size must be known at compile time"; `Ty.noSize`). The importer (`Module.check`) and
the start of every function (`Func.check`) refuse such a parameter by this one definition (the
importer's size check of each parameter type attribute, `Ty.noSize`, refuses the last first). -/
def Param.byvalBad (p : Param) : Option (String × String) :=
  let n := (p.attrs.filter (· matches .ty "byval" _)).length
  if n == 0 then none
  else if !(p.ty matches .ptr _) then
    some ("not well formed", s!"is of type {Printer.ty p.ty} and marked byval, where LangRef \
      (\"Parameter Attributes\", byval) says \"This attribute is only valid on LLVM pointer \
      arguments\"")
  else if !(p.ty matches .ptr 0) then
    some ("unsupported", s!"is of type {Printer.ty p.ty} and marked byval: this library's \
      restriction, the launch and the semantics make the hidden copy in the generic space, of \
      type ptr")
  else if 1 < n then some ("unsupported", s!"is marked byval {n} times")
  else match p.attrs.findSome? fun | .ty "byval" t => some t | _ => none with
    | some t => if t.noSize then
        some ("not well formed", s!"is marked byval({Printer.ty t}), a type with no size, where \
          LangRef (\"Parameter Attributes\", byval) says \"The type’s allocation size must be \
          known at compile time\"")
      else none
    | none => none

/-- Why statement `s` (with the data layout `l`) defines a local LangRef does not allow, or
`none`: a result name on an instruction that has no result (a `store`, or a call of result type
`void`; LangRef, "'store' Instruction" and "'call' Instruction": neither returns a value), or a
statement other than a `store` whose written types give no result type (`Inst.resTy`): an
`extractvalue` at indices not within its aggregate's type (`Ty.atIndices`), an `extractelement`
of an operand that is no vector, a `shufflevector` whose first operand or mask is no vector, a
`getelementptr` whose base is no pointer or vector of pointers or whose vector arguments have
different lane counts (`gepTy`, `gepWhy`). The reason names the
instruction and the type. -/
def Stmt.defBad (l : Sem.Layout) (s : Stmt) : Option String :=
  match s.res, s.inst with
  | some _, .store .. => some "a result name on a store, which has no result"
  | some _, .call _ .void _ _ => some "a result name on a call of result type void, which has no \
      result"
  | _, i => if (i.resTy l).isSome then none else match i with
    | .extractvalue (.mk t _) idx => some s!"extractvalue at indices \
        {", ".intercalate (idx.map toString)}, not within the type {Printer.ty t}"
    | .extractelement (.mk t _) _ => some s!"extractelement of an operand of type {Printer.ty t}, \
        no vector"
    | .shufflevector (.mk t _) _ (.mk mt _) => some s!"shufflevector of an operand of type \
        {Printer.ty t} with a mask of type {Printer.ty mt}, not both vectors"
    | .gep _ _ (.mk bt _) idx => some s!"getelementptr {gepWhy bt idx}"
    | _ => none

/-- The labels terminator `t` branches to, in order (a `switch`'s default first), with repeats. -/
def Term.dests : Term → List Nat
  | .br d => [d]
  | .condBr _ d e => [d, e]
  | .switch _ _ d cs => d :: cs.map (·.2)
  | .ret _ | .unreachable => []

/-- Whether instruction `i` is a `phi`. -/
def Inst.isPhi : Inst → Bool
  | .phi _ _ => true
  | _ => false

/-- Why the entry block of function `fn`, its first block, breaks LangRef's rules of it, or `none`
(LangRef, "Functions": "The first basic block in a function is special in two ways: it is
immediately executed on entrance to the function, and it is not allowed to have predecessor basic
blocks (i.e., there can not be any branches to the entry block of a function). Because the block
can have no predecessors, it also cannot have any PHI nodes."): the first block, in block order,
whose terminator has the entry block as a target (`Term.dests`), then a `phi` in the entry block
(`Inst.isPhi`). The reason names the branching block and the entry block, or the entry block, and
the function. The importer (`Module.check`) and the start of every function (`Func.check`) refuse
such a function by this one definition; a function of no blocks gives `none`. -/
def Func.entryBlockBad (fn : Func) : Option String :=
  fn.blocks.toList.head?.bind fun e =>
    ((fn.blocks.toList.find? (·.term.dests.contains e.label)).map fun b =>
      s!"branch from '%{fn.names.getD b.label ""}' to the entry block \
        '%{fn.names.getD e.label ""}' in '@{fn.name}'").orElse fun _ =>
    if e.stmts.toList.any (·.inst.isPhi) then
      some s!"phi in the entry block '%{fn.names.getD e.label ""}' of '@{fn.name}'"
    else none

/-- The block of each local name of function `fn`: `some i` for the label of block `i` (its
position in `fn.blocks`), `none` for a name that labels no block; one array over the names, which
the CFG check (`Func.cfgBad`), the dominance (`Func.dominance`) and the locals' check
(`Func.defBad`) share. -/
def Func.blockOf (fn : Func) : Array (Option Nat) :=
  fn.blocks.zipIdx.foldl (init := Array.replicate fn.names.size none) fun a (b, i) =>
    a.setIfInBounds b.label (some i)

/-- The least number where the sorted lists `a` and `b` first differ, if they do. -/
def firstDiff : List Nat → List Nat → Option Nat
  | x :: xs, y :: ys => if x == y then firstDiff xs ys else some (min x y)
  | x :: _, [] | [], x :: _ => some x
  | [], [] => none

/-- The elements of constant `v` as written, as values: those of a vector, array or struct
constant (`<t a, ...>`, `[t a, ...]`, `{ t a, ... }`); `none` for any other operand. -/
def Value.elems : Value → Option (List Value)
  | .vec es | .arr es | .struct es => some (es.map fun | .mk _ v => v)
  | _ => none

/-- The one element value of a uniform constant `v` of an aggregate or vector type: `zero` for
`zeroinitializer` (LangRef, "Complex Constants": it "can be used to zero initialize a value to zero
of any type, including scalar and aggregate types", so each element is the zero of its type),
`undef` for `undef` and `poison` for `poison` (each element of an `undef` aggregate is `undef`, of
a `poison` one `poison`: "Undefined Values", "Poison Values"), and `c` for `splat (c)` ("Complex
Constants": the vector whose elements are all `c`); `none` for any other operand. -/
def Value.uniform : Value → Option Value
  | .zero => some .zero
  | .undef => some .undef
  | .poison => some .poison
  | .splat (.mk _ c) => some c
  | _ => none

/-- The bits of floating-point constant `v` at float type `t`: 0 for `zeroinitializer`, the
literal's bits as `Sem.floatLit` reads it (so `1.0` and `0x3FF0000000000000` are one value and
`-0.0` is not `0.0`); `none` for any other operand or a literal `Sem.floatLit` refuses. -/
def Value.fpBits (t : FloatTy) : Value → Option Nat
  | .zero => some 0
  | .float l => match Sem.floatLit t l with
    | .ok (.bits _ b) => some b.toNat
    | _ => none
  | _ => none

/-- Constant `u`, written at type `t`, with a float literal or `zeroinitializer` at a float type
replaced by its bits (`Value.fpBits`) written as an `f0x` literal of the type's width, which
`Sem.floatLit` reads back at no cost; any other operand as it is. `Ty.sameConst` at `t` gives the
same answer on it as on `u`: both decode to the same bits, and when the other operand does not
decode, neither is written as it is. The comparison of a uniform constant with each of `n` written
elements (`Ty.sameEachAs`) reads it so: a uniform float element that decodes is decoded once, not
once per element; one that does not (a literal `Sem.floatLit` refuses, such as a decimal that
overflows its type) is given back as written, and each of the `n` comparisons tries to decode it
again (an integer element is reduced at its width at each comparison, `Ty.sameConst`). -/
def Ty.normConst : Ty → Value → Value
  | .fp t, u => match u.fpBits t with
    | some b => .float (.bits (t.fmt.bitWidth / 4) b)
    | none => u
  | _, u => u

mutual
  /-- Operands `a` and `b`, both written at type `t`, are one LLVM value, as LLVM's verifier
  compares a `phi`'s values (one uniqued constant or one register): integer constants by their
  `BitVec` at the type's width (`Value.intConst`, so `i32 0` and `i32 zeroinitializer`, and `i8 -1`
  and `i8 255`, are one value), float constants by their bits (`Value.fpBits`), `null` and
  `zeroinitializer` at a pointer type. A vector, array or struct constant is compared without
  expanding it. At a type of no elements (`[0 x T]`, `{}`) there are three values: zero
  (`zeroinitializer` and the empty list `[]` or `{}`), `undef` and `poison` (LangRef, "Complex
  Constants", "Undefined Values" and "Poison Values"; that LLVM makes the empty list the zero
  aggregate is from these texts only: no LLVM source is at hand). At a type of `n > 0` elements, two
  written lists are compared element by element; a written list and a uniform constant
  (`Value.uniform`: `zeroinitializer`, `undef`, `poison`, `splat (c)`) by comparing each written
  element with the uniform one, the list having `n` elements (or one per field); and two uniform
  constants of a vector or array by their one element value at the element type (so
  `zeroinitializer` and `splat (i32 0)` are one value, and `undef` and `poison` are not), of a
  struct as written. The uniform float element of a vector or array is decoded once when it
  decodes (`Ty.normConst`), so the time is then linear in the written size of `a` and `b` and of
  `t`, whatever `n` is, plus the decoding of each written constant once (`Sem.floatLit` of a
  decimal literal, whose cost grows with the literal's digits and exponent); when it does not
  decode (a literal `Sem.floatLit` refuses, such as a decimal that overflows its type), it is
  compared as written, and each of the `n` comparisons tries `Value.fpBits` on it again, so the
  time is also linear in `n` times the cost of that failed decoding; a uniform integer element is
  not decoded once: each of the `n` comparisons reduces it and the written element at the width `w`
  of the element type (`BitVec.ofInt w`), a cost that grows with `w`, so the time is also linear
  in `n` times that cost. A struct's uniform constant is compared with each field at the field's
  type, so it is decoded once per field (LangRef's `splat` is a vector's; `zeroinitializer`
  decodes at no cost).
  Anything else is compared as written: `undef` is only `undef` and `poison` only `poison` (two
  constants), a register only itself, and constant expressions by their written operands (so one
  LLVM folds to another constant is refused). A vector mixing `undef` and `poison` elements, which
  LLVM folds to `undef`, is not `undef` here. -/
  def Ty.sameConst : Ty → Value → Value → Bool
    | .int w, a, b => match a.intConst, b.intConst with
      | some x, some y => BitVec.ofInt w x == BitVec.ofInt w y
      | _, _ => a == b
    | .fp t, a, b => match a.fpBits t, b.fpBits t with
      | some x, some y => x == y
      | _, _ => a == b
    | .ptr _, a, b => (a matches .null | .zero) && (b matches .null | .zero) || a == b
    | .vec n e, a, b | .arr n e, a, b =>
      if n = 0 then
        (a.elems == some [] || a == .zero) && (b.elems == some [] || b == .zero) || a == b
      else match a.elems, b.elems with
        | some xs, some ys => Ty.sameEach e xs ys
        | some xs, none => b.uniform.any fun u =>
          xs.length == n && Ty.sameEachAs e (e.normConst u) xs
        | none, some ys => a.uniform.any fun u =>
          ys.length == n && Ty.sameEachAs e (e.normConst u) ys
        | none, none => match a.uniform, b.uniform with
          | some u, some v => e.sameConst u v
          | _, _ => a == b
    | .struct fs, a, b =>
      if fs.isEmpty then
        (a.elems == some [] || a == .zero) && (b.elems == some [] || b == .zero) || a == b
      else match a.elems, b.elems with
        | some xs, some ys => Ty.sameFields fs xs ys
        | some xs, none => b.uniform.any fun u => Ty.sameFieldsAs u fs xs
        | none, some ys => a.uniform.any fun u => Ty.sameFieldsAs u fs ys
        | none, none => a == b
    | _, a, b => a == b
  termination_by t => (sizeOf t, 0, 0)

  /-- The values `xs` and `ys`, each element written at type `e`, are pairwise one value
  (`Ty.sameConst`), and as many. -/
  def Ty.sameEach (e : Ty) : List Value → List Value → Bool
    | x :: xs, y :: ys => e.sameConst x y && Ty.sameEach e xs ys
    | [], [] => true
    | _, _ => false
  termination_by xs => (sizeOf e, 1, xs.length)

  /-- Each of the values `xs`, written at type `e`, is one value with `u` (`Ty.sameConst`). -/
  def Ty.sameEachAs (e : Ty) (u : Value) : List Value → Bool
    | x :: xs => e.sameConst u x && Ty.sameEachAs e u xs
    | [] => true
  termination_by xs => (sizeOf e, 1, xs.length)

  /-- The values `xs` and `ys` of the fields of types `fs` are pairwise one value
  (`Ty.sameConst`), and as many as the fields. -/
  def Ty.sameFields : List Ty → List Value → List Value → Bool
    | f :: fs, x :: xs, y :: ys => f.sameConst x y && Ty.sameFields fs xs ys
    | [], [], [] => true
    | _, _, _ => false
  termination_by fs => (sizeOf fs, 0, 0)

  /-- The values `xs` of the fields of types `fs` are each one value with `u` at its field's type
  (`Ty.sameConst`), and as many as the fields. -/
  def Ty.sameFieldsAs (u : Value) : List Ty → List Value → Bool
    | f :: fs, x :: xs => f.sameConst u x && Ty.sameFieldsAs u fs xs
    | [], [] => true
    | _, _ => false
  termination_by fs => (sizeOf fs, 0, 0)
end

/-- The first reason, in block order, that the branches and `phi`s of function `fn` (with its label
lookup `blockOf`, `Func.blockOf`) do not form a control-flow graph LLVM admits, or `none`: a branch
or `switch` destination that is no block of `fn` (LangRef, "'br' Instruction" and "'switch'
Instruction": the destinations are basic blocks); and for each `phi` of a block `j`, a pair whose
label is no block, or pairs that are not one per edge into `j` (LangRef, "'phi' Instruction",
Arguments: "a list of pairs as arguments, with one pair for each predecessor basic block of the
current block"): a label with more or fewer pairs than the edges from that block to `j`
(`Term.dests` with repeats, so a `switch` with two edges to `j` needs two pairs, as LLVM's verifier
counts them: no pair for a block that does not branch to `j`, and a pair for every predecessor), or
two pairs of one label with different values (one edge's value would depend on which pair a reader
takes; the values are compared at the `phi`'s type by `Ty.sameConst`, so `i32 0` and `i32
zeroinitializer` are one value). A `switch` whose condition's type is not an integer type is
refused, whatever its cases (LangRef, "'switch' Instruction", Arguments: "The 'switch' instruction
uses three parameters: an integer comparison value 'value', a default 'label' destination, and an
array of pairs of comparison value constants and 'label's"); two `switch` cases of one value at the
condition's width are refused (Arguments: "The table is not allowed to contain duplicate constant
entries"; the values are compared as `BitVec`s of the width, so `i8 -1` and `i8 255` are one
entry), and so is a `phi` after the first statement of its block that is no `phi` (LangRef, "'phi'
Instruction", Arguments: "PHI instructions must be first in a basic block"), in every block,
reachable or not. The time and memory are linear in the names, blocks, edges and statements and the
written size of the `phi`s' operands (`Ty.sameConst` expands no constant), plus the sorting of each
`switch`'s case values, of each `phi`'s pairs and of the edges into its block. The reason names
the function, the block, the statement (its number from 0) or the terminator, and the label, the
case value or the condition's type. -/
def Func.cfgBad (fn : Func) (blockOf : Array (Option Nat)) : Option String :=
  let lab := fun (l : Nat) => s!"'%{fn.names.getD l ""}'"
  let at_ := fun (b : Block) (w : String) => s!"in '@{fn.name}' (block {lab b.label}, {w})"
  -- the edges into each block, by block, as the predecessors' positions with repeats
  let preds : Array (List Nat) := Id.run do
    let mut a := Array.replicate fn.blocks.size []
    for (b, i) in fn.blocks.zipIdx do
      for d in b.term.dests do
        if let some j := (blockOf[d]?).join then a := a.modify j (i :: ·)
    return a
  fn.blocks.toList.zipIdx.findSome? fun (b, bi) =>
    (b.term.dests.find? (fun d => (blockOf[d]?).join.isNone)).map (fun d =>
      s!"not well formed: a branch to {lab d}, which is no block, {at_ b "terminator"}") <|>
    (match b.term with
      | .switch (.int w) _ _ cs =>
        let ks := (cs.map fun (k, _) => (BitVec.ofInt w k).toNat).mergeSort
        (ks.zip (ks.drop 1)).findSome? fun (k, k') =>
          if k == k' then
            some s!"not well formed: two switch cases of value {k} at i{w}, {at_ b "terminator"}"
          else none
      | .switch t _ _ _ => some s!"not well formed: a switch on a condition of type \
          {Printer.ty t}, which is no integer type (LangRef, \"'switch' Instruction\", Arguments: \
          an integer comparison value), {at_ b "terminator"}"
      | _ => none) <|>
    let firstOther := b.stmts.toList.findIdx? fun st => !(st.inst matches .phi _ _)
    b.stmts.toList.zipIdx.findSome? fun (st, i) => match st.inst with
      | .phi t inc =>
        let why := (if firstOther.any (· < i) then some "a phi after a statement that is no phi"
            else none) <|>
          (inc.find? fun (_, l) => (blockOf[l]?).join.isNone).map (fun (_, l) =>
            s!"a phi pair for {lab l}, which is no block") <|>
          (let ps := (inc.filterMap fun (_, l) => (blockOf[l]?).join).mergeSort
           let es := (preds.getD bi []).mergeSort
           (firstDiff ps es).map fun p =>
             let l := lab ((fn.blocks[p]?.map (·.label)).getD 0)
             match ps.count p, es.count p with
             | _, 0 => s!"a phi pair for {l}, which does not branch to this block"
             | 0, _ => s!"no phi pair for the predecessor {l}"
             | c, e => s!"{nounCount c "phi pair"} for {l}, which branches to this block \
                 {nounCount e "time"}") <|>
          (let byLab := inc.mergeSort fun a b => a.2 ≤ b.2
           (byLab.zip (byLab.drop 1)).findSome? fun ((v, l), (v', l')) =>
             if l == l' && !t.sameConst v v' then
               some s!"two phi pairs for {lab l} with different values"
             else none)
        why.map fun e => s!"not well formed: {e}, {at_ b s!"statement {i}"}"
      | _ => none

/-- The blocks of function `fn` reachable from its entry, and a test of dominance between them, by
position in `fn.blocks` (the entry is block 0; a block's successors are the blocks its terminator
names, `Term.dests`, found by the label lookup `blockOf`, `Func.blockOf`; the importer has refused a
destination that is no block first, `Func.cfgBad`): `reach[b]` when some path of branches leads from
the entry to `b`, and `dom a b`, for reachable `a` and `b`, when every such path to `b` passes `a`
(`a` dominates `b`; every block dominates itself). Reachability and the postorder are one
depth-first walk from the entry; each reachable block's immediate dominator is the iteration of
Cooper, Harvey and Kennedy ("A Simple, Fast Dominance Algorithm"): the entry's is itself, and each
pass, in reverse postorder, sets every other reachable block's to the meet in the current tree
(walking up from the two blocks by postorder number) of its reachable predecessors that have one,
until a pass changes nothing; then `a` dominates `b` when `a` is an ancestor of `b` in that tree, by
the entry and exit numbers of one depth-first walk of it. Each walk and each meet is bounded by the
block and edge counts, and the memory is linear in the names (the lookup `blockOf`), blocks and
edges. -/
def Func.dominance (fn : Func) (blockOf : Array (Option Nat)) :
    Array Bool × (Nat → Nat → Bool) := Id.run do
  let nb := fn.blocks.size
  let succ : Array (List Nat) :=
    fn.blocks.map fun b => b.term.dests.filterMap fun d => (blockOf[d]?).join
  let edges := succ.foldl (fun n l => n + l.length) 0
  -- the depth-first walk from the entry: `reach` and the postorder `post`
  let mut reach := (Array.replicate nb false).setIfInBounds 0 true
  let mut post : Array Nat := #[]
  let mut stack : List (Nat × List Nat) := if nb == 0 then [] else [(0, succ.getD 0 [])]
  for _ in [0:nb + edges + 1] do
    match stack with
    | [] => break
    | (v, []) :: rest =>
      post := post.push v
      stack := rest
    | (v, w :: ws) :: rest =>
      if reach.getD w false then
        stack := (v, ws) :: rest
      else
        reach := reach.setIfInBounds w true
        stack := (w, succ.getD w []) :: (v, ws) :: rest
  let po : Array Nat :=
    post.zipIdx.foldl (init := Array.replicate nb 0) fun a (v, i) => a.setIfInBounds v i
  let mut preds : Array (List Nat) := Array.replicate nb []
  for i in post do
    for j in succ.getD i [] do
      preds := preds.modify j (i :: ·)
  -- immediate dominators, `nb` for none yet
  let mut idom := (Array.replicate nb nb).setIfInBounds 0 0
  for _ in [0:nb + 3] do
    let mut changed := false
    for b in post.reverse do
      if b != 0 then
        let mut meet := nb
        for p in preds.getD b [] do
          if idom.getD p nb != nb then
            if meet == nb then
              meet := p
            else
              let mut x := p
              let mut y := meet
              for _ in [0:2 * nb + 2] do
                if x == y then break
                if po.getD x 0 < po.getD y 0 then x := idom.getD x 0 else y := idom.getD y 0
              meet := x
        if meet != idom.getD b nb then
          idom := idom.setIfInBounds b meet
          changed := true
    if !changed then break
  -- entry and exit numbers of the dominator tree
  let mut kids : Array (List Nat) := Array.replicate nb []
  for b in post do
    if b != 0 then kids := kids.modify (idom.getD b 0) (b :: ·)
  let mut enter := Array.replicate nb 0
  let mut leave := Array.replicate nb 0
  let mut clock := 1
  let mut st : List (Nat × List Nat) := if nb == 0 then [] else [(0, kids.getD 0 [])]
  for _ in [0:2 * nb + 1] do
    match st with
    | [] => break
    | (v, []) :: rest =>
      leave := leave.setIfInBounds v clock
      clock := clock + 1
      st := rest
    | (v, w :: ws) :: rest =>
      enter := enter.setIfInBounds w clock
      clock := clock + 1
      st := (w, kids.getD w []) :: (v, ws) :: rest
  let r := reach
  let e := enter
  let x := leave
  return (r, fun a b => r.getD a false && r.getD b false && e.getD a 0 ≤ e.getD b 0 &&
    x.getD b 0 ≤ x.getD a 0)

/-- The first reason, in block order, that function `fn` (data layout `l`) is not well formed in its
control flow or its locals, or `none`: first a branch, `switch` or `phi` `Func.cfgBad` refuses
(with the label lookup `Func.blockOf` that the dominance shares; the dominance is computed only
when `Func.cfgBad` passes, so it never walks a graph with a branch to no block), then a statement
`Stmt.defBad` refuses; an operand of a statement (`Inst.operands`) or of a terminator
(`Term.operands`), at any depth of a constant, that names a local no parameter and no statement
result defines (LangRef, "Identifiers": a local value is a parameter or an instruction's result; a
block label is not a value); or a use of a local its definition does not dominate (LangRef,
"Well-Formedness": "the definition of a variable must dominate all of its uses", whose example `%x =
add i32 1, %x` is refused). Dominance is `Func.dominance`'s, in one walk: an operand of statement
`j` of a block `b` reachable from the entry, or of its terminator, needs a parameter, a result of a
statement before `j` in `b` (or before the terminator), or one of a block that dominates `b` and is
not `b`; a `phi`'s incoming value from a block `p` reachable from the entry needs a parameter or a
result of `p` or of a block that dominates `p` (the use is at the end of `p`, as LLVM's verifier
reads it). A use in a block the entry does not reach (or of a `phi` from such a block) is not
refused: LLVM's verifier counts every unreachable use as dominated, so `%x = add i32 1, %x` is
refused only where it can run. The importer runs it before the operand typing (`Func.typeBad`), so
every local that typing reads has its definition's type. The reason names the function, the block,
the statement (its number in the block, from 0) or the terminator, and the local or the instruction,
and for a `phi` the incoming block. -/
def Func.defBad (l : Sem.Layout) (fn : Func) : Option String :=
  -- where each local is defined: `none` nowhere, `some none` a parameter, `some (some (b, j))`
  -- statement `j` of block `b`
  let site : Array (Option (Option (Nat × Nat))) := Id.run do
    let mut a := Array.replicate fn.names.size none
    for p in fn.params do
      if let some r := p.name then a := a.setIfInBounds r (some none)
    for (b, i) in fn.blocks.zipIdx do
      for (s, j) in b.stmts.zipIdx do
        if let some r := s.res then a := a.setIfInBounds r (some (some (i, j)))
    return a
  let blockOf := fn.blockOf
  if let some e := fn.cfgBad blockOf then some e else
  let (reach, dom) := fn.dominance blockOf
  let undef : Nat → Bool := fun r => (site[r]?.join).isNone
  -- a use of the defined local `r` at statement `j` of block `b` its definition does not
  -- dominate (`j` the statement count for the terminator, and past it for a `phi`'s edge)
  let late (b j : Nat) (r : Nat) : Bool := match site[r]?.join with
    | some (some (b', j')) => if b' == b then j ≤ j' else !(dom b' b)
    | _ => false
  let first (p : Nat → Bool) (vs : List TValue) (why : String) : Option String :=
    if TValue.anyMentions p vs then
      let r := (List.range fn.names.size).find? fun r => p r && TValue.anyMentions (· == r) vs
      some s!"{Printer.value fn.names (.loc (r.getD 0))}, {why}"
    else none
  let ghost (vs : List TValue) := first undef vs "which no parameter or statement defines"
  let lateIn (b j : Nat) (vs : List TValue) : Option String :=
    if reach.getD b false then
      first (late b j) vs "whose definition does not dominate this use"
    else none
  let lateEdge (t : Ty) (inc : List (Value × Nat)) : Option String :=
    inc.findSome? fun (v, lab) => match (blockOf[lab]?).join with
      | some p =>
        if reach.getD p false then
          first (late p (fn.blocks[p]?.map (·.stmts.size + 1) |>.getD 0)) [⟨t, v⟩]
            s!"whose definition does not dominate the incoming block '%{fn.names.getD lab ""}'"
        else none
      | none => none
  fn.blocks.toList.zipIdx.findSome? fun (b, bi) =>
    let at_ := fun (w : String) =>
      s!"in '@{fn.name}' (block '%{fn.names.getD b.label ""}', {w})"
    (b.stmts.toList.zipIdx.findSome? fun (s, i) =>
      (((s.defBad l).orElse fun _ => ghost s.inst.operands).orElse fun _ => match s.inst with
        | .phi t inc => lateEdge t inc
        | i' => lateIn bi i i'.operands).map fun e =>
        s!"not well formed: {e} {at_ s!"statement {i}"}").orElse fun _ =>
    ((ghost b.term.operands).orElse fun _ => lateIn bi b.stmts.size b.term.operands).map fun e =>
      s!"not well formed: {e} {at_ "terminator"}"

/-- The address space of the global or function `@g` of module `m`, for the operand typing
(`Value.typeBad`): a global's declared one (`addrspace(k)`, 0 when not written; LangRef, "Global
Variables"), and a function's the program address space (LangRef, "Data Layout", `P`), 0 for every
layout `Sem.Layout.parse` accepts; `none` for a name no global or function of `m` declares, and for
an intrinsic `@llvm.*` (LangRef, "Intrinsic Functions": "Intrinsic functions may only be used in
call or invoke instructions: it is illegal to take the address of an intrinsic function"; a call's
callee is no operand). A function name is a pointer of address space 0 here, in a function's
operands and in a global's initializer alike. -/
def Module.spaces (m : Module) (g : String) : Option Nat :=
  match m.globals.find? (·.name == g) with
  | some d => some d.addrSpace
  | none => if m.funcs.any (·.name == g) && !g.startsWith "llvm." then some 0 else none

/-- `Module.spaces` of every name at once, built once for the many lookups of `Module.mdBad`: the
first global of each name gives its declared address space, and the name of a function that no
global has, other than an intrinsic's `llvm.*`, address space 0. -/
def Module.spaceMap (m : Module) : Std.TreeMap String Nat :=
  m.funcs.foldl (init := m.globals.foldl (init := {}) fun t d =>
      if t.contains d.name then t else t.insert d.name d.addrSpace) fun t f =>
    if t.contains f.name || f.name.startsWith "llvm." then t else t.insert f.name 0

/-- The test of `Program.entry` for every name of `m`'s functions, built once for the
`!nvvm.annotations` entries of `Module.mdBad`: whether the first function of that name has the
`ptx_kernel` calling convention and a block. -/
def Module.kernelMap (m : Module) : Std.TreeMap String Bool :=
  m.funcs.foldl (init := {}) fun t f => if t.contains f.name then t else
    t.insert f.name (f.cconv == some "ptx_kernel" && !f.blocks.isEmpty)

/-- Why an operand of function `fn`, of a statement or a terminator, the first in block order,
reachable or not, holds a constant not of its written type at some depth, or `none`: the
importer's recursive check of a constant against its type (`Value.typeBad`, with the address
spaces `gs` of the module's globals, `Module.spaces`), run with no local's type known, so a local
passes here (`Func.paramUseBad` and `Func.typeBad` read locals). Refused: a vector or array
constant of another element count or element type than its type's (`<1 x i32> <i32 7, i32 99>`),
a struct constant of other fields, a `splat` of another element type, a `getelementptr` or cast
constant of another type or with an operand not of its written type, a constant of another class
(LangRef, "Complex Constants": "Vector constants must have vector type, and the number and types
of elements must match those specified by the type"; "Constant Expressions"), and a
global at another space or no global of the module. The importer refuses these by `Value.typeBad`
(`Func.typeBad`, with the locals' types); the start (`Func.check`) refuses them by this, with
`Module.spaces`, so a hand-built function the semantics runs reads each constant at its type. -/
def Func.constTypeBad (gs : String → Option Nat) (fn : Func) : Option String :=
  let bad := fun (vs : List TValue) => vs.findSome? fun
    | .mk t v => v.typeBad (fun _ => none) gs fn.names t
  fn.blocks.toList.findSome? fun b =>
    (b.stmts.toList.findSome? fun s => bad s.inst.operands).orElse fun _ => bad b.term.operands

/-- Why the metadata or attribute groups of module `m`, or an attachment of a function of `fns`,
is not well formed or not supported, or `none`, the first in this order, by one index of `m`'s
numbered nodes (`MD.index`): a group or node number of 2^32 or more, defined or a function's group
(`Module.idsBad`); a numbered global or function name that the printed text would not read back
as it (`Module.globNumsBad`: 2^32 or more, 2^32 - 1, a leading zero, or not above the one before
it in the printer's order); a node number defined twice (LLVM's parser refuses a redefinition,
as the text parser does by `Module.twice`); a named metadata name defined twice (`firstDup`;
LLVM's parser appends the later operands to the first's; this library refuses it, as the text
parser does, so the start reads a kernel's whole `!nvvm.annotations`); a numbered definition that
is no node (a string, a typed value or a reference: LLVM's parser reads `!n = !{...}` only,
"expected '{' here"; LangRef, "Metadata Nodes (MDNode)", and "A metadata string is metadata, but
is not a metadata node"), so every reference that resolves names a node; a node number that a named
metadata lists or that a node refers to at any depth (`MD.leaves`) and no node defines (LLVM's
parser: "use of undefined metadata"; LangRef, "Named Metadata": "a collection of metadata
nodes"; a reference to a later node and a cycle pass); the first at any depth of a node, a typed
value that is no constant of its written type: a type written in it that `Ty.sizedBad` refuses
(`TValue.tys`), a local in it (metadata nodes are outside every function), a constant LangRef's
constants do not hold (`TValue.constWhy`: a cast constant of an operation "Constant Expressions"
does not list, such as `zext (i8 1 to i16)`), or a value `Value.typeBad` refuses at its type, the
constant check of an instruction's operand (with the address spaces of `m`'s globals,
`Module.spaces`), so `!0 = !{i32 null}` and `!0 = !{i32 0xH3C00}` are refused (LangRef, "Simple
Constants": "The identifier ‘null’ is recognized as a null pointer constant and must be of
pointer type"; "Floating-point constants must have a floating-point type"); a named metadata of
the empty name (`MD.namedWhy`: printed `! = !{…}`, which no parser reads back); operands of
`!llvm.module.flags` that are no module flags or are module flags this library does not check
(`MD.flagsWhy`: a Require flag, an identifier outside the closed list `MD.flagRuleWhy` admits, a
reserved identifier's value rule), an `!nvvm.annotations` entry `MD.annot` does not read (a key
outside `MD.annotKeys`, a missing value, a value other than an `i32` constant) or whose global is
no `ptx_kernel` definition of `m` (the test of `Program.entry`: the first function of that name has
the `ptx_kernel` calling convention and a block), and any other named metadata of the prefix
`llvm.` (`MD.namedWhy`); then an attribute group ID defined twice or a group with no attributes
(`Module.groupsBad`); then a `ptx_kernel` definition of `m`, any of them, whose launch limits
`Module.limitsBad` refuses, of its `!nvvm.annotations` keys with its string attributes (a key
twice, the attribute `"nvvm.maxntid"` or `"nvvm.reqntid"` twice, or `reqntid` with `maxntid` in
the keys, the attributes or both: `MD.limitsWhy`, PTX ISA 9.5, section 11.5.3), whichever kernel
runs; last, an attachment of a function of `fns` that `Func.loadMdBad` refuses (every kind but
`!invariant.load` and `!noundef` on a load). The importer (`Module.check`, with all of `m`'s
functions) and the start of every defined function (`Func.check`, with that function:
the start reads metadata, a kernel's `!nvvm.annotations` entries, `Func.annots`, and the nodes
of `!invariant.load` and `!noundef`) refuse such a module by this one definition. It reads
the address spaces of names and the kernel test from maps built once (`Module.spaceMap`,
`Module.kernelMap`). -/
def Module.mdBad (m : Module) (fns : List Func) : Option String :=
  let (nodes, twice) := MD.index m.mds.toList
  let spaces := m.spaceMap
  let kernels := m.kernelMap
  m.idsBad <|> m.globNumsBad <|>
  (twice.map fun k => s!"not well formed: the metadata node !{k} is defined twice") <|>
  ((firstDup (m.namedMD.toList.map (·.1))).map fun r => s!"unsupported: the named metadata !{r} \
    is defined twice, whose operands LLVM's parser appends to the first definition's; this \
    library reads one definition") <|>
  (m.mds.toList.findSome? fun (k, d) => if d matches .node _ then none else
    some s!"not well formed: the metadata node !{k} is defined as a metadata operand that is no \
      node, where a numbered metadata definition is a node (LangRef, \"Metadata Nodes \
      (MDNode)\"; \"A metadata string is metadata, but is not a metadata node\")") <|>
  (m.namedMD.toList.findSome? fun (r, ns) => (ns.find? (!nodes.contains ·)).map fun n =>
    s!"not well formed: the named metadata !{r} lists !{n}, which no metadata node defines") <|>
  (m.mds.toList.findSome? fun (k, d) => d.leaves.findSome? fun
    | .ref n => if nodes.contains n then none else
      some s!"not well formed: the metadata node !{k} refers to !{n}, which no metadata node \
        defines"
    | .val (.mk t v) =>
      let sized := (TValue.mk t v).tys.findSome? fun (u : Ty) =>
        u.sizedBad.map fun r => s!"a value of type {Printer.ty u}, {r}"
      let named := if (TValue.allLocs [.mk t v]).isEmpty then none
        else some "a local name, where a metadata node is outside every function"
      let typed := v.typeBad (fun _ => none) (spaces[·]?) #[] t
      (((sized.orElse fun _ => named).orElse fun _ => (TValue.mk t v).constWhy #[]).orElse
        fun _ => typed).map fun e => s!"not well formed: the metadata node !{k} holds {e}"
    | _ => none) <|>
  (m.namedMD.toList.findSome? fun (r, ns) => MD.namedWhy nodes (kernels.getD · false) r ns) <|>
  m.groupsBad <|>
  m.limitsBad nodes <|>
  fns.findSome? (·.loadMdBad nodes)

/-- Why `mask`, the mask of a `shufflevector` whose first operand is written at type `ta`, written
at type `tm`, is not a mask LangRef admits, or `none`: the start's rule, `Value.maskBad` at the
lane counts of `ta` and `tm` (0 for a type that is no vector), each element an `i32` constant
below twice the lane count of `ta`, `i32 poison` or `i32 undef`, one per lane of `tm`. The reason
names the mask and the element (`Printer.value` and `Printer.tvalue` with the function's names
`ns`). -/
def maskWhy (ns : Array String) (ta tm : Ty) (mask : Value) : Option String :=
  let lanes : Ty → Nat := fun | .vec n _ => n | _ => 0
  mask.maskBad (Printer.value ns) (Printer.tvalue ns) (lanes ta) (lanes tm)

/-- The first reason, in block order, that an operand of function `fn` of module `m` (data
layout `l`) is not of the type it is written at, or `none`. Each local's type is its
definition's: a parameter's type, or the result type `Inst.resTy` gives its defining statement
(the importer runs `Func.defBad` first, which refuses a local of no such type). Each global's
address space is its declaration's (`addrspace(k)`, 0 when not written; LangRef, "Global
Variables"), and a function's is the program address space (LangRef, "Data Layout", `P`), 0 for
every layout `Sem.Layout.parse` accepts. Checked: every operand of every statement (`Inst.operands`:
a `phi`'s incoming values at the `phi`'s type included) and of every terminator (`Term.operands`) by
`TValue.typeBad`, at every depth of a constant; every call of a named function by `callTypeBad`
(declarations and definitions alike); an `insertvalue`'s inserted value at the type its indices
reach in the aggregate's type (`Ty.atIndices`; LangRef, "'insertvalue' Instruction", Arguments: "The
second operand is a first-class value to insert. The following operands are constant indices
indicating the position at which to insert the value in a similar manner as indices in a
'extractvalue' instruction. The value to insert must have the same type as the value identified by
the indices."), indices within that type; an `insertelement` into a vector, its element written
at the vector's element type and its index at an integer type ("The second operand must be of
scalar type" and "must equal the element type of the first operand"; "The index may be a variable
of any integer type"), and an `extractelement`'s index at an integer type (likewise); a
`shufflevector`'s second vector at the first's type and its mask at a vector of `i32` ("The first
two operands of a 'shufflevector' instruction are vectors with the same type. The third argument is
a shuffle mask vector constant whose element type is i32"), the mask a constant `maskWhy` admits;
a cast instruction at a cast LangRef admits between its operand's type and its target type
(`castWhy`, which the cast constant reads too); and a `ret`'s value at the function's result
type. The
reason names the function, the block, the statement (its number in the block, from 0) or the
terminator, the operand (its number in `Inst.operands` or `Term.operands`, from 0) when it is one,
and both types. -/
def Func.typeBad (m : Module) (l : Sem.Layout) (fn : Func) : Option String :=
  let rts : Array (Option Ty) := Id.run do
    let mut a := Array.replicate fn.names.size none
    for p in fn.params do
      if let some r := p.name then a := a.set! r (some p.ty)
    for b in fn.blocks do
      for s in b.stmts do
        if let some r := s.res then a := a.set! r (s.inst.resTy l)
    return a
  let rt : Nat → Option Ty := fun r => rts[r]?.join
  let gs := m.spaces
  let ns := fn.names
  fn.blocks.toList.findSome? fun b =>
    let at_ := fun (w : String) =>
      s!"type mismatch in '@{fn.name}' (block '%{ns.getD b.label ""}', {w})"
    (b.stmts.toList.zipIdx.findSome? fun (s, i) =>
      ((s.inst.operands.zipIdx.findSome? fun (v, j) =>
        (v.typeBad rt gs ns).map fun e => s!"{at_ s!"statement {i}, operand {j}"}: {e}").orElse
        fun _ => match s.inst with
          | .call _ ret (.fn g) args =>
            (LLVM.callTypeBad m ret g args).map fun e => s!"{at_ s!"statement {i}"}: {e}"
          | .insertvalue (.mk t _) (.mk te _) idx => match t.atIndices idx with
            | some fe => if fe.same te then none
              else some s!"{at_ s!"statement {i}"}: insertvalue of a value written at type \
                {Printer.ty te} into a member of type {Printer.ty fe}"
            | none => some s!"{at_ s!"statement {i}"}: insertvalue at indices \
                {", ".intercalate (idx.map toString)}, not within the type {Printer.ty t}"
          | .insertelement (.mk t _) (.mk te _) (.mk ti _) => (match t with
            | .vec _ _ => if !t.eltIs te then
                some s!"insertelement of a value written at type {Printer.ty te} into a vector \
                  of type {Printer.ty t}"
              else if !(ti matches .int _) then
                some s!"insertelement at an index written at type {Printer.ty ti}, no integer"
              else none
            | _ => some s!"insertelement into an operand of type {Printer.ty t}, no vector").map
            fun e => s!"{at_ s!"statement {i}"}: {e}"
          | .extractelement _ (.mk ti _) => if ti matches .int _ then none
            else some s!"{at_ s!"statement {i}"}: extractelement at an index written at type \
              {Printer.ty ti}, no integer"
          | .shufflevector (.mk ta _) (.mk tb _) (.mk tm mv) =>
            if !tb.same ta then
              some s!"{at_ s!"statement {i}"}: shufflevector of a second vector written at type \
                {Printer.ty tb}, the first written at type {Printer.ty ta}"
            else if !tm.maskTy then
              some s!"{at_ s!"statement {i}"}: shufflevector with a mask written at type \
                {Printer.ty tm}, no vector of i32"
            else (maskWhy ns ta tm mv).map fun e =>
              s!"{at_ s!"statement {i}"}: shufflevector {e}"
          | .cast op (.mk ts _) t =>
            (castWhy op ts t).map fun e => s!"{at_ s!"statement {i}"}: {e}"
          | _ => none)).orElse fun _ =>
    ((b.term.operands.zipIdx.findSome? fun (v, j) =>
      (v.typeBad rt gs ns).map fun e => s!"{at_ s!"terminator, operand {j}"}: {e}").orElse fun _ =>
    match b.term with
    | .ret (some (.mk t _)) => if t.same fn.ret then none
      else some s!"{at_ "terminator"}: ret written at type {Printer.ty t}, the function's \
        result type {Printer.ty fn.ret}"
    | _ => none)

/-- The first reason, in block order, that `Inst.staticBad` gives a statement of function `fn`
or `Term.classBad` or `Term.retBad` (at the function's result type) gives a terminator (the reason
`Func.staticBad` gives), with the function, the block and the statement's number in it (from 0)
or the terminator; `none` if no statement and no terminator gives one. -/
def Func.staticBadAt (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b =>
    let at_ := fun (w : String) => s!"in '@{fn.name}' (block '%{fn.names.getD b.label ""}', {w})"
    (b.stmts.toList.zipIdx.findSome? fun (s, i) =>
      s.inst.staticBad.map fun r => s!"unsupported: {r} {at_ s!"statement {i}"}").orElse fun _ =>
    (b.term.classBad.orElse fun _ => b.term.retBad fn.ret).map fun r =>
      s!"unsupported: {r} {at_ "terminator"}"

/-- Why a global initializer of module `m` is no constant of its global's type, the first in
order, or `none` (LangRef, "Global Variables": an initializer is an `<InitializerConstant>`): it
is no constant (`Value.constWhy`: a local, a cast constant of an operation "Constant Expressions"
does not list, or a `getelementptr` constant whose indices `gepIdxWhy` refuses, at every depth),
or it is no value of its written type at every depth, a global or function it names undeclared
or at another address space, an intrinsic named as a value, or a cast constant `castWhy` refuses
(`Value.typeBad` with `Module.spaces`). The reason names the global. The importer
(`Module.check`) and the start of every function the semantics runs (`Func.check`) refuse such a
module by this one definition, so `@h = internal global half 1` is refused at both. -/
def Module.initBad (m : Module) : Option String :=
  m.globals.toList.findSome? fun g =>
    ((g.init.bind (·.constWhy #[] true)).map fun e =>
      s!"not well formed: the initializer of global '@{g.name}' is or holds {e}") <|>
    (g.init.bind fun v => v.typeBad (fun _ => none) m.spaces #[] g.ty).map fun e =>
      s!"type mismatch in the initializer of global '@{g.name}': {e}"

/-- Check closure of a parsed module and build the program: no function with blocks and no global
variable is named in the namespace `llvm.` (LangRef, "Intrinsic Functions": "This prefix is
reserved in LLVM for intrinsic names; thus, function names may not begin with this prefix.
Intrinsic functions must always be external functions: you cannot define the body of intrinsic
functions"; "Intrinsic Global Variables": "This section and all globals that start with "llvm."
are reserved for use by LLVM", whose variables, such as `@llvm.used`, this library gives no
meaning; the first such definition by `Func.reservedBad`, the start's rule too, then the first
such global; the reason names the function or the global), so a call to an intrinsic's name
runs the intrinsic; every called function is defined or a recognized intrinsic, every inline
assembly call is of a form `AsmCall.ofText?`
recognizes and passes `AsmCall.checkCall` (no fast-math flags, no argument with an attribute, ABI
or other: an inline-asm operand has no parameter to match, and the form's operands), no
terminator (`br`, conditional `br`, `switch`) has its
function's entry block, the first block, as a target (LLVM's verifier: the entry block has no
predecessors), no entry block has a `phi` (LangRef, "Functions": "The first basic block in a
function is special in two ways: it is immediately executed on entrance to the function, and it is
not allowed to have predecessor basic blocks (i.e., there can not be any branches to the entry block
of a function). Because the block can have no predecessors, it also cannot have any PHI nodes.";
`Func.entryBlockBad`, which the start runs too),
and no statement or terminator has a written
type `Stmt.tyBad` or `Term.tyBad` refuses (the start's rule, `Func.stmtTyBad`: a `load`, `store`
or `alloca` of a type with no size, or a type of `Inst.sizedTys` or `Term.sizedTys`, which hold
the types written inside constant operands, `TValue.tys`, that `Ty.sizedBad` refuses: one with no
size or one LangRef does not allow, so `%r = add i0 0, 0`), nor is the type of a parameter's
`byval(T)`-like attribute one with no size (LangRef, "Array Type": the element type is "any
type with a size", so `[0 x void]` has none; "Void Type": `void` "has no size"); before the
functions, no global has an address space, a type or a type in its initializer `Module.tyBad`
refuses, no attribute group or metadata node number, defined or a function's group, is 2^32 or
more (`Module.idsBad`), no numbered global or function name is one the printed text would not
read back as it (`Module.globNumsBad`), no metadata node number and no named metadata name is
defined twice, every numbered definition is a node, every node number a named metadata lists or a
node refers to is defined, no numbered metadata node holds a typed value that is no constant of its
type, no named metadata has the empty name (printed `! = !{…}`, which no parser reads back),
every operand of `!llvm.module.flags` is a module flag LangRef admits and this library checks,
no other named metadata has the prefix `llvm.`, no attribute group ID is defined twice and no group
has no attributes (`Module.groupsBad`), no `ptx_kernel` definition has launch limits
`Module.limitsBad` refuses (its `!nvvm.annotations` keys with its string attributes: a key twice,
the attribute `"nvvm.maxntid"` or `"nvvm.reqntid"` twice, or `reqntid` with `maxntid`, PTX ISA 9.5,
section 11.5.3), and no statement carries two attachments of one kind, an attachment whose node is
not defined, an attachment of a kind other than `!invariant.load` and `!noundef`, or one of these on
an instruction other than a load or whose node is not empty (`Module.mdBad` with every function, by
one index of the nodes, the start's rules too). Errors name the offending callee, the assembly's
template and constraints, for a recognized form the check that fails, the branching block and the
entry block, the entry block with a `phi`, and the instruction, operand or result (a type inside a
constant operand is the
operand's, with its block and statement number), terminator operand (with its block), parameter,
global or global's initializer and the type with no size, each with its function. Then, for each
function: no parameter marked `byval` is of another type than a pointer (LangRef, "Parameter
Attributes", `byval`: "This attribute is only valid on LLVM pointer arguments"), none of another
pointer type than `ptr`, the generic space (this library's restriction: the launch makes the hidden
copy there), and none is marked `byval` twice (outside the subset), the reason naming the parameter
and the function; no parameter and no result has an attribute `Attr.valueBad` refuses at its
place and type: one the placement table `Attr.places` does not allow there (LangRef, "Parameter
Attributes", "Function Attributes": a function attribute on a value, `elementtype` on a
parameter, `byval`, `byref`, `sret`, `returned`, `captures`, `readonly` or `immarg` on a result,
...), a payload `Attr.payloadBad` refuses (an `align` that is no power of two at most `2 ^ 32`, a
`captures(...)` of other items than LangRef's components), a `range` `Attr.rangeBad` refuses (an
integer type that is not the value's or its elements', a value that is no integer nor vector of
integers, or bounds `Attr.rangeOk` refuses: a bound that is no constant of its type, or bounds that
are one word of the type's width other than `0, 0`: LangRef, "Parameter Attributes", `range`), or an
attribute of pointers at a type that is neither `ptr` nor a vector of `ptr`, `void` included
(`Attr.ptrBad`: `align`, `nonnull`, `dereferenceable`, `dereferenceable_or_null`, `noalias`,
`captures`, `nocapture`, `readnone`, `readonly`, `writeonly`; and `byref` or `sret` at a type that
is not `ptr`), or `zeroext` or `signext` at a type that is no integer, or `noundef` on a `void`
result (`Attr.tyBad`); no function has a signature `Attr.sigBad` refuses, its parameters with its
result type and result attributes (a defined function's parameter marked `immarg`, which LangRef
admits on intrinsic declarations only, an `immarg` parameter with another attribute than `range`,
an `sret` parameter of a function whose result is not `void`, two `sret` parameters or one past the
second position, two of `byval`, `byref`, `sret` and `inreg` on one parameter and the other pairs
LLVM's verifier refuses, on a parameter or on the result, two `returned` parameters, or a `returned`
one whose type and the result type are not valid `bitcast` operands; a declaration that is no
recognized intrinsic is refused before, whatever its attributes); no intrinsic declaration has a
calling convention other than the
default (`Func.convBad`: every call the parser reads is of the default; both by `Func.declBad`);
no name LangRef reserves (`Module.reservedBad`), no explicit `target triple` of an architecture
no entry of `Target.all` has (`Module.tripleBad`), a data layout, the module's or else LangRef's
defaults (`Module.layoutText`), equal in every field LangRef defines to one of its target's
layouts (`Module.layoutBad`, by `Target.layoutBad`), no name the lexer refuses (empty, or with a
NUL), no global or function name twice, no local its function's name table lacks, no numbered
local name that the printed text would not read back as it (an unnamed parameter or result
taking the next number) and no local name twice (`Module.namesBad`, a check the start does not
repeat), no symbol with linkage keywords
LangRef does not allow and no declaration of a linkage other than `external` or `extern_weak`
(`Module.declLinkBad`), and no global of a type LangRef does not allow (`Module.tyBad`), first; no
`atomicrmw` of a bit width at the layout no power of two of at least 8 (`Func.rmwBad` with the
pointer sizes of the layout parsed here, the `Program`'s), last; no definition
with the
`ptx_kernel` calling convention has a result other than `void` (`Func.entryBad`: a kernel is a PTX
`.entry`, which has no return parameter); after the checks above of it: every branch and `switch`
destination is a block, every `switch`'s condition is
of an integer type, no `switch` has two cases of one value at
its width, and every `phi` comes before its block's first other statement and has one pair per edge
into its block, with one value per predecessor (`Func.cfgBad`); every local an operand names is
defined, by a parameter or a statement, and dominating (`Func.dominance`; a use in a block the entry
does not reach is not checked), no `store` or `void` call has a result name, and every other
statement's written types give its result a type (`Func.defBad`, whose reason names the function,
block, statement or terminator and the local or instruction); every operand is of the type it is
written at, a global declared and at its address space, every call at its callee's signature, every
`insertvalue` at the member its indices reach, every `insertelement`, `extractelement` and
`shufflevector` at its operand rules (a `shufflevector`'s mask a constant in range, `maskWhy`),
every cast at a cast LangRef admits (`castWhy`), and every `ret` with a value at the function's
result type (`Func.typeBad`, whose reason names the function, block, statement or terminator,
operand and both types); every call of a recognized intrinsic passes a constant (`Value.immargOk` at
its written type) at each position the intrinsic takes an immediate (`Intrinsic.imm`), whatever its
declaration's attributes, and at each position its declaration marks `immarg` (LangRef, "Parameter
Attributes": "This indicates the parameter is required to be an immediate value"), in every block,
reachable or not (the reason names the position, the intrinsic, the function, block and statement,
the operand, and which rule makes the position immediate); no call argument has an attribute
`Attr.valueBad` refuses at a call's argument and its type (`immarg` among them, by `Attr.places`),
or an `elementtype` unless it is a pointer and the callee a recognized intrinsic (LangRef,
"Parameter Attributes", `elementtype`); no call argument marked `byval` is of a type other than a
pointer (LangRef, "Parameter Attributes", `byval`: "only valid on LLVM pointer arguments"), and each
one so marked is marked once (a second `byval` is refused as unsupported); every call of a
function of the module, defined or declared,
matches it (`Func.callBad`: the callee of the default calling convention, the arguments with the
call's result type ones `Attr.sigBad` accepts at a call site, no `immarg` among them, each
argument's ABI attributes those of the
callee's parameter at its position, both ways, and no ABI attribute on the callee's result; LangRef,
"Parameter Attributes": "ABI attributes must be specified both at the function
declaration/definition and call-site, otherwise the behavior may be undefined"); no attribute group
holds an attribute `Attr.fnBad` refuses (`Attr.placeBad`, one `Attr.places` does not allow on a
function: a group gives the function attributes, LangRef "Function Attributes", of the functions
that name it, so `noundef`, `byval` or `range` in one is refused, and `readnone`, `readonly` or
`writeonly`, the spellings before LLVM 16 of `memory(...)`, is refused as unsupported, not as not
well formed; or `Attr.payloadBad`, a
`memory(...)` of other items than LangRef's locations and access kinds) or a pair of attributes
LangRef forbids together (`Attr.pairBad`: `noinline` with `alwaysinline`, `optnone` with `minsize`
or `optsize`; a group is the whole set of function attributes of a function that names it, the
parser reading no other); and no statement is one `Inst.staticBad` refuses and no
terminator one `Term.classBad` or `Term.retBad` refuses (`Func.staticBadAt`, whose reason names the
function, block and statement or terminator): the static check of each operand's class, `select`,
`llvm.vector.extract`, `switch` and `ret`, on every function, called or not (`Func.check` repeats
it at a launch and at each call, for a `Program` built otherwise). Last, each global's
initializer is a constant of its type (`Module.initBad`, the start's rule too). -/
def Module.check (m : Module) (sha : String) : Except String Program := do
  let layout ← Sem.Layout.parse m.layoutText
  let defs := m.funcs.toList.filter (fun f => !f.blocks.isEmpty) |>.map (·.name)
  if let some e := m.reservedBad.orElse fun _ => m.tripleBad.orElse fun _ =>
      m.layoutBad layout then
    throw e
  if let some e := m.namesBad then throw e
  if let some e := m.declLinkBad then throw e
  if let some e := m.tyBad then throw e
  if let some e := m.mdBad m.funcs.toList then throw e
  -- a group's attributes are the function attributes of the functions that name it: one that
  -- `Attr.places` does not allow on a function is refused, as unsupported when it is a
  -- pre-LLVM-16 spelling of `memory(...)` (well formed in a file of those versions)
  for (k, as) in m.attrGroups do
    if let some (a, e) := as.findSome? fun a => (Attr.fnBad a).map (a, ·) then
      let verdict := if a matches .flag "readnone" | .flag "readonly" | .flag "writeonly" then
        "unsupported" else "not well formed"
      throw s!"{verdict}: the attribute group #{k} holds {e}, where this library reads a \
        group as attributes of the functions that name it (\"Function Attributes\": \"Function \
        attributes are set to communicate additional information about a function\")"
    if let some e := Attr.pairBad as then
      throw s!"not well formed: the attribute group #{k} holds {e}, and a group is the whole set \
        of function attributes of each function that names it"
  -- each intrinsic declaration with its member (a call's immediate positions are
  -- `Func.immPos` of its callee: the member's `Intrinsic.imm` and the declaration's `immarg`)
  let imms ← m.funcs.toList.filter (·.blocks.isEmpty) |>.mapM fun f => do
    if let some e := f.declBad then throw e
    match Intrinsic.ofDecl f.name f.ret (f.params.map (·.ty)) with
    | some i => pure (f.name, i)
    | none => throw s!"unsupported intrinsic '@{f.name}' (declared, not defined)"
  for f in m.funcs do
    for c in f.callees do
      match c with
      | .fn n =>
        unless defs.contains n || imms.any (·.1 == n) do
          throw s!"call to undeclared function '@{n}' in '@{f.name}'"
      | .asm se t k =>
        if (AsmCall.ofText? se t k).isNone then
          throw s!"unsupported inline asm \"{t}\", \"{k}\" in '@{f.name}'"
    for b in f.blocks do
      for s in b.stmts do
        if let .call fm r (.asm se t k) args := s.inst then
          if let some a := AsmCall.ofText? se t k then
            if let .error e := a.checkCall fm r args then
              throw s!"unsupported inline asm \"{t}\", \"{k}\" in '@{f.name}': {e}"
    if let some e := f.entryBlockBad then throw e
    for b in f.blocks do
      let bn := s!"'%{f.names.getD b.label ""}'"
      let mut i := 0
      for s in b.stmts do
        if let some e := s.tyBad then
          throw s!"{e}, in '@{f.name}' (block {bn}, statement {i})"
        i := i + 1
      if let some e := b.term.tyBad then
        throw s!"{e}, in '@{f.name}' (block {bn})"
    for p in f.params do
      for t in p.attrs.filterMap Attr.sizedTy? do
        if t.noSize then
          throw s!"parameter of type {Printer.ty t}, which has no size, in '@{f.name}'"
    for (p, j) in f.params.zipIdx do
      if let some (k, e) := p.byvalBad then
        throw s!"{k}: parameter {j} (from 0) of '@{f.name}' {e}"
      if let some e := p.attrs.findSome? (Attr.valueBad .param p.ty) then
        throw s!"not well formed: parameter {j} (from 0) of '@{f.name}' is marked {e}"
    if let some e := f.retAttrs.findSome? (Attr.valueBad .ret f.ret) then
      throw s!"not well formed: the result of '@{f.name}' is marked {e}"
    if let some e := Attr.sigBad f.blocks.isEmpty "parameter" f.ret f.retAttrs
        (f.params.map fun p => (p.ty, p.attrs)) then
      throw s!"not well formed: '@{f.name}' has {e}"
    if !f.blocks.isEmpty then
      if let some e := f.entryBad then throw s!"not well formed: the definition of {e}"
    if let some e := f.defBad layout then throw e
    if let some e := f.typeBad m layout then throw e
    for b in f.blocks do
      let mut k := 0
      for s in b.stmts do
        if let .call _ r c args := s.inst then
          let loc := s!"in '@{f.name}' (block '%{f.names.getD b.label ""}', statement {k})"
          for ((⟨t, _⟩, as), j) in args.zipIdx do
            if let some e := as.findSome? (Attr.valueBad .arg t) then
              throw s!"not well formed: argument {j} (from 0) of the call {loc} is marked {e}"
            if as.any (· matches .ty "elementtype" _) then
              let intr := match c with | .fn n => imms.any (·.1 == n) | _ => false
              unless intr && (t matches .ptr _) do
                throw s!"not well formed: argument {j} (from 0) of the call {loc} is of type \
                  {Printer.ty t} and marked elementtype, where LangRef (\"Parameter \
                  Attributes\", elementtype) says \"The attribute may only be applied to pointer \
                  typed arguments or return values of intrinsic calls. It cannot be applied to \
                  non-intrinsic calls\""
            let bv := as.filter (· matches .ty "byval" _)
            unless bv.isEmpty do
              unless t matches .ptr _ do
                throw s!"not well formed: argument {j} (from 0) of the call {loc} is of type \
                  {Printer.ty t} and marked byval, where LangRef (\"Parameter Attributes\", \
                  byval) says \"This attribute is only valid on LLVM pointer arguments\""
              if bv.length > 1 then
                throw s!"unsupported: argument {j} (from 0) of the call {loc} is marked byval \
                  {bv.length} times"
          if let .fn n := c then
            if let some g := m.funcs.toList.find? (·.name == n) then
              if let some e := g.callBad r args then
                throw s!"not well formed: the call {loc} {e}"
          -- the immediate positions of the callee (`Func.immPos`), the first with an operand that
          -- is no constant (`Func.immAt`), the interpreter's and the start's check too
          if let .fn n := c then
            if let some g := m.funcs.toList.find? (·.name == n) then
              if let some j := g.immAt args then
                if let some (⟨t, a⟩, _) := args[j]? then
                    throw <| s!"not well formed: argument {j} (from 0) of the call of '@{n}' \
                      {loc} is {Printer.value f.names a} at type {Printer.ty t}, not a \
                      constant, " ++
                      if (imms.lookup n).any (·.imm.contains j) then "where the intrinsic \
                        takes a constant whatever its declaration says (LangRef's Arguments of \
                        the intrinsic, or the PTX ISA's for cp.async.wait.group; a constant \
                        integer, not undef or poison)"
                      else "where the declaration marks the parameter immarg (LangRef, \
                        \"Parameter Attributes\": \"This indicates the parameter is required \
                        to be an immediate value. This must be a trivial immediate integer or \
                        floating-point constant. Undef or constant expressions are not valid.\")"
        k := k + 1
    if let some e := f.staticBadAt then throw e
    if let some e := f.rmwBad fun a => (layout.ptr a).1 then
      throw s!"unsupported: {e} in '@{f.name}'"
  if let some e := m.initBad then throw e
  let kernels := m.funcs.toList.filter (·.cconv == some "ptx_kernel") |>.map (·.name)
  return { module := m, sha256 := sha, layout, intrinsics := imms, kernels }

/-- An `Except` `mapM` that succeeds pairs its input and output lists: each output is `f` of an
input, and each input's `f` is an output. -/
private theorem mapM_ok {α β ε : Type} {f : α → Except ε β} :
    ∀ {l : List α} {ys : List β}, l.mapM f = .ok ys →
      (∀ y ∈ ys, ∃ x ∈ l, f x = .ok y) ∧ (∀ x ∈ l, ∃ y ∈ ys, f x = .ok y)
  | [], ys, h => by
    simp only [List.mapM_nil, pure, Except.pure, Except.ok.injEq] at h; subst h; simp
  | a :: l, ys, h => by
    simp only [List.mapM_cons, bind, Except.bind, pure, Except.pure] at h
    split at h
    · cases h
    · rename_i b hb
      split at h
      · cases h
      · rename_i bs hbs
        simp only [Except.ok.injEq] at h; subst h
        obtain ⟨ih1, ih2⟩ := mapM_ok hbs
        constructor
        · intro y hy
          rcases List.mem_cons.mp hy with rfl | hy
          · exact ⟨a, List.mem_cons_self, hb⟩
          · obtain ⟨x, hx, hfx⟩ := ih1 y hy
            exact ⟨x, List.mem_cons_of_mem _ hx, hfx⟩
        · intro x hx
          rcases List.mem_cons.mp hx with rfl | hx
          · exact ⟨b, List.mem_cons_self, hb⟩
          · obtain ⟨y, hy, hfy⟩ := ih2 x hx
            exact ⟨y, List.mem_cons_of_mem _ hy, hfy⟩

/-- `Module.check`'s intrinsic registry: each entry is a declaration (a function with no blocks)
of the module, under its name, with the member `Intrinsic.ofDecl` reads from its name and
signature; and each declaration of the module has an entry under its name. -/
theorem Module.check_intrinsics {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) :
    (∀ p ∈ P.intrinsics, ∃ f ∈ m.funcs.toList, f.blocks.isEmpty ∧ f.name = p.1 ∧
      Intrinsic.ofDecl f.name f.ret (f.params.map (·.ty)) = some p.2) ∧
    (∀ f ∈ m.funcs.toList, f.blocks.isEmpty → ∃ i, (f.name, i) ∈ P.intrinsics) := by
  unfold Module.check at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals (try (cases h; done))
  all_goals (try contradiction)
  simp only [Except.ok.injEq] at h; subst h
  obtain ⟨h1, h2⟩ := mapM_ok ‹_›
  constructor
  · intro p hp
    obtain ⟨f, hf, hfp⟩ := h1 p hp
    obtain ⟨hf', hb⟩ := List.mem_filter.mp hf
    repeat' split at hfp
    all_goals (try contradiction)
    simp only [Except.ok.injEq] at hfp; subst hfp; exact ⟨f, hf', hb, rfl, ‹_›⟩
  · intro f hf hb
    obtain ⟨p, hp, hfp⟩ := h2 f (List.mem_filter.mpr ⟨hf, hb⟩)
    repeat' split at hfp
    all_goals (try contradiction)
    simp only [Except.ok.injEq] at hfp; subst hfp; exact ⟨_, hp⟩

/-- An association list whose entries under `k` all hold `v`, and that has one, looks `k` up to
`v`. -/
private theorem lookup_const {α : Type} {k : String} {v : α} :
    ∀ {l : List (String × α)}, (∀ p ∈ l, p.1 = k → p.2 = v) → (∃ w, (k, w) ∈ l) →
      l.lookup k = some v
  | [], _, ⟨_, hw⟩ => by cases hw
  | (a, b) :: l, h, ⟨w, hw⟩ => by
    by_cases hk : a = k
    · subst hk
      simp only [List.lookup_cons, beq_self_eq_true]
      exact congrArg some (h _ List.mem_cons_self rfl)
    · have hk' : (k == a) = false := beq_false_of_ne (Ne.symm hk)
      simp only [List.lookup_cons, hk']
      refine lookup_const (fun p hp => h p (List.mem_cons_of_mem _ hp)) ⟨w, ?_⟩
      rcases List.mem_cons.mp hw with hw | hw
      · cases hw; exact absurd rfl hk
      · exact hw

/-- On an imported program, the registry looks `llvm.lifetime.start.p0` up to `lifetime true`
when the module declares it (`Module.check_intrinsics`, `Intrinsic.ofDecl_lifetimeStart`). -/
theorem Module.check_lifetimeStart {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {f : Func} (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty)
    (hn : f.name = "llvm.lifetime.start.p0") :
    P.intrinsics.lookup "llvm.lifetime.start.p0" = some (.lifetime true) := by
  obtain ⟨h1, h2⟩ := Module.check_intrinsics h
  obtain ⟨i, hi⟩ := h2 f hf hb
  refine lookup_const (fun p hp hk => ?_) ⟨i, hn ▸ hi⟩
  obtain ⟨g, -, -, hg, hgp⟩ := h1 p hp
  rw [hg, hk] at hgp
  exact Intrinsic.ofDecl_lifetimeStart hgp

/-- On an imported program, the registry looks a name up to `lifetime true` only when the name is
`llvm.lifetime.start.p0`: each entry is a declaration's, whose member `Intrinsic.ofDecl` takes by
the declaration's name (`Module.check_intrinsics`, `Intrinsic.name_lifetimeStart`). -/
theorem Module.check_lookup_name {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {g : String} (hl : P.intrinsics.lookup g = some (.lifetime true)) :
    g = "llvm.lifetime.start.p0" := by
  obtain ⟨l₁, l₂, hl, -⟩ := List.lookup_eq_some_iff.1 hl
  obtain ⟨f, -, -, hg, hgp⟩ :=
    (Module.check_intrinsics h).1 _ (hl ▸ List.mem_append_right l₁ List.mem_cons_self)
  have hc := List.find?_some hgp
  simp only [Bool.and_eq_true, beq_iff_eq] at hc
  rw [Intrinsic.name_lifetimeStart.mpr rfl, hg] at hc
  exact (Option.some.inj hc.1).symm

/-- On an imported program, the registry looks a declaration's name up to `lifetime true` exactly
when the name is `llvm.lifetime.start.p0` (`Module.check_lookup_name`,
`Module.check_lifetimeStart`). -/
theorem Module.check_lookup_lifetime {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) {f : Func} (hf : f ∈ m.funcs.toList) (hb : f.blocks.isEmpty) :
    P.intrinsics.lookup f.name = some (.lifetime true) ↔ f.name = "llvm.lifetime.start.p0" :=
  ⟨Module.check_lookup_name h, fun hn => hn ▸ Module.check_lifetimeStart h hf hb hn⟩

/-- An imported module holds no name LangRef reserves (`Module.reservedBad`, the importer's first
rule after the data layout): no defined function in the namespace `llvm.`, no global in it. -/
theorem Module.check_reservedBad {m : Module} {sha : String} {P : Program}
    (h : m.check sha = .ok P) : m.reservedBad = none := by
  unfold Module.check at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i hn
      cases hr : m.reservedBad with
      | none => rfl
      | some e => exact absurd (by rw [hr]; rfl) (hn e)

/-- The `ptx_kernel` definition of `prog`'s module named `name`: the module's first function of
that name (the one a call to `@name` reaches), if it has the `ptx_kernel` calling convention and a
block (PTX ISA 9.5, sections 11.3.1-2: a kernel entry is an `.entry`, not a `.func`). -/
def Program.entry (prog : Program) (name : String) : Option Func :=
  (prog.module.funcs.toList.find? (·.name == name)).filter fun f =>
    f.cconv == some "ptx_kernel" && !f.blocks.isEmpty

/-- Import the kernel text `bytes`: digest, parse, expand Triton's predicated inline-PTX loads
and stores (`Module.expandAsm`), check. -/
def importBytes (bytes : ByteArray) : Except String Program := do
  (← (← parse bytes).expandAsm).check (SHA256.hex bytes)

/-- Import a kernel file. -/
def importFile (path : System.FilePath) : IO (Except String Program) :=
  return importBytes (← IO.FS.readBinFile path)

end MojoProof.LLVM
