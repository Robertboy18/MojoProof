import MojoProof.LLVM.Printer

/-!
# Import: sizes and attributes

The importer's checks of types with no size and of attributes, moved verbatim from
MojoProof/LLVM/Import.lean, which imports this module: `Ty.noSize` and `Ty.sizedBad`, the types
of type attributes (`Attr.sizedTy?`), the checks of `range`, pointer and type attributes
(`Attr.rangeBad`, `Attr.ptrBad`, `Attr.tyBad`), the places an attribute may be written
(`AttrPlace`, `Attr.places`, `Attr.placeBad`), the payloads of `memory` and `captures`
(`Attr.payloadBad`), and the function attributes and their pairs (`Attr.fnBad`, `Attr.pairBad`).

This module defines functions only; it proves nothing.
-/

namespace MojoProof.LLVM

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

end MojoProof.LLVM
