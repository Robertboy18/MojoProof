import MojoProof.LLVM.Parser
import MojoProof.LLVM.Printer
import MojoProof.LLVM.Intrinsic
import MojoProof.LLVM.Asm
import MojoProof.Util.SHA256
import MojoProof.Sem.Layout
import MojoProof.Sem.Eval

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
`select` or `llvm.vector.extract` call and no `ret` of any function, called or not, is one
`Inst.staticBad` or `Term.retBad` refuses (`Func.staticBadAt`); and the data layout is one the
semantics implements (`MojoProof.Sem.Layout.parse`). The result is a `Program`: the module, its
digest, its data layout, the recognized intrinsic of every declaration, and the kernel entry points.

This module is executable code with no theorems.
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

/-- The type of a type attribute (`byval(T)`, `sret(T)`, `elementtype(T)`, ...) or of a `range`. -/
def Attr.sizedTy? : Attr → Option Ty
  | .ty _ t | .range t _ _ => some t
  | _ => none

/-- Why attribute `a` cannot be on a parameter, a return value or a call's argument of type `t`,
if it is a `range` LangRef ("Parameter Attributes", range) refuses there: one whose type is not
`t`, an integer, nor the element type of `t`, a vector of integers ("The type must match the
scalar type of the parameter or return value"; "This attribute may only be applied to parameters
or return values with integer or vector of integer types"), one with a bound that is no constant
of its type, signed or unsigned ("Both a and b are constants"), or one whose bounds are equal and
not `0, 0` ("The empty range is represented using 0,0. Otherwise, a and b are not allowed to be
equal"). `none` for every other attribute. -/
def Attr.rangeBad (t : Ty) : Attr → Option String
  | .range rt lo hi =>
    let fits (w : Nat) (x : Int) : Bool := -(2 ^ (w - 1) : Int) ≤ x && x < 2 ^ w
    let r := s!"range({Printer.ty rt} {lo}, {hi})"
    match rt, t with
    | .int w, .int w' | .int w, .vec _ (.int w') =>
      if w ≠ w' then some s!"{r} on a value of type {Printer.ty t}, where LangRef \
        (\"Parameter Attributes\", range) says \"The type must match the scalar type of the \
        parameter or return value\""
      else if !(fits w lo && fits w hi) then some s!"{r}, a bound of which is no \
        {Printer.ty rt} constant, where LangRef (\"Parameter Attributes\", range) says \"Both a \
        and b are constants\""
      else if lo = hi ∧ lo ≠ 0 then some s!"{r}, whose bounds are equal and not 0, 0, where \
        LangRef (\"Parameter Attributes\", range) says \"The empty range is represented using \
        0,0. Otherwise, a and b are not allowed to be equal\""
      else none
    | _, _ => some s!"{r} on a value of type {Printer.ty t}, where LangRef (\"Parameter \
      Attributes\", range) says \"This attribute may only be applied to parameters or return \
      values with integer or vector of integer types\""
  | _ => none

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
    | .zext, .int a, .int b | .sext, .int a, .int b => sn == tn && a < b
    | .fptrunc, .fp a, .fp b => sn == tn && b.fmt.bitWidth < a.fmt.bitWidth
    | .fpext, .fp a, .fp b => sn == tn && a.fmt.bitWidth < b.fmt.bitWidth
    | .fptoui, .fp _, .int _ | .fptosi, .fp _, .int _ | .uitofp, .int _, .fp _
    | .sitofp, .int _, .fp _ | .ptrtoint, .ptr _, .int _ | .inttoptr, .int _, .ptr _ => sn == tn
    | .addrspacecast, .ptr a, .ptr b => sn == tn && a != b
    | .bitcast, .ptr a, .ptr b => a == b && (sn == tn || (sn.getD 1 == 1 && tn.getD 1 == 1))
    | .bitcast, .ptr _, _ | .bitcast, _, .ptr _ => false
    | .bitcast, _, _ => s.plainBits.isSome && s.plainBits == t.plainBits
    | _, _, _ => false
  if ok then none
  else some s!"{Printer.castOp op} of an operand written at type {Printer.ty s} to type \
    {Printer.ty t}, which LangRef does not allow"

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
  type; a floating-point literal at no floating-point type; `null` at no pointer type; a global at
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
    | .float l => if t matches .fp _ then none
      else some s!"the floating-point constant {Printer.floatLit l} written at type \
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

/-- Why a call of `@g` with result type `ret` and arguments `args` is not at the signature of
`m`'s first function named `g` (the one a call reaches): a result type not `Ty.same` as the
function's, another number of arguments than its parameters, or an argument written at another
type than its parameter's. `none` when `m` has no function of that name (`Module.check` refuses
that call) or the call is at the signature. For an intrinsic this is LangRef's rule ("'call'
Instruction", Semantics: "If the callee refers to an intrinsic function, the signature of the
call must match the signature of the callee."); for any other callee it is this library's
restriction, since LangRef makes such a mismatch target-specific ("Otherwise, if the signature
of the call does not match the signature of the called function, the behavior is
target-specific"), not ill-formed. -/
def callTypeBad (m : Module) (ret : Ty) (g : String) (args : List (TValue × List Attr)) :
    Option String :=
  match m.funcs.toList.find? (·.name == g) with
  | none => none
  | some d =>
    if !ret.same d.ret then
      some s!"a call of @{Printer.name g} whose result is written at type {Printer.ty ret}, \
        declared {Printer.ty d.ret}"
    else if args.length != d.params.length then
      some s!"a call of @{Printer.name g} with {nounCount args.length "argument"}, declared \
        with {nounCount d.params.length "parameter"}"
    else (args.zip d.params).zipIdx.findSome? fun (((tv, _), p), j) => match tv with
      | .mk t _ => if t.same p.ty then none
        else some s!"argument {j} of a call of @{Printer.name g} written at type {Printer.ty t}, \
          declared {Printer.ty p.ty}"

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
            some s!"not well formed: two switch cases of value {k} at i{w} {at_ b "terminator"}"
          else none
      | .switch t _ _ _ => some s!"not well formed: a switch on a condition of type \
          {Printer.ty t}, which is no integer type (LangRef, \"'switch' Instruction\", Arguments: \
          an integer comparison value) {at_ b "terminator"}"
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
        why.map fun e => s!"not well formed: {e} {at_ b s!"statement {i}"}"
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

/-- Why `mask`, the mask of a `shufflevector` whose first operand is written at type `ta`, is not
a mask LangRef admits, or `none` (LangRef, "'shufflevector' Instruction", Arguments: "The third
argument is a shuffle mask vector constant whose element type is i32. The mask vector elements
must be constant integers or poison values"; Semantics: "Non-negative elements in the mask
represent an index into the concatenated pair of input vectors", and the legacy `undef` element
it still accepts): `zeroinitializer`, `poison` or `undef`, or a vector constant whose elements
are each `i32 k` with `0 ≤ k` below twice the lane count of `ta` (the two inputs; `k` written as a
number or as `zeroinitializer`, `Value.intConst`: LangRef, "Complex Constants", makes
`zeroinitializer` the zero of its type), `i32 poison` or `i32 undef`, or `splat` of one such
element (LangRef, "Complex Constants": `splat (i32 11)` is the vector whose elements are all
`i32 11`). Anything else is refused by name: a local (a register or parameter, whose value
is not a constant), another constant, or an element out of range. The reason names the mask
(`Printer.value` with the function's names `ns`). -/
def maskWhy (ns : Array String) (ta : Ty) (mask : Value) : Option String :=
  let n := match ta with | .vec n _ => n | _ => 0
  let elt : TValue → Option String
    | .mk (.int 32) .poison | .mk (.int 32) .undef => none
    | .mk t v => match t, v.intConst with
      | .int 32, some k => if 0 ≤ k && k < 2 * n then none
        else some s!"with the mask element {k}, no lane of the two inputs' {2 * n}"
      | _, _ => some s!"with the mask element {Printer.tvalue ns (.mk t v)}, no i32 constant, \
          poison or undef"
  match mask with
  | .zero | .poison | .undef => none
  | .vec es => es.findSome? elt
  | .splat e => elt e
  | .loc _ => some s!"with the mask {Printer.value ns mask}, a register, no constant"
  | v => some s!"with the mask {Printer.value ns v}, no vector of i32 constants, poison or undef"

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
            (callTypeBad m ret g args).map fun e => s!"{at_ s!"statement {i}"}: {e}"
          | .insertvalue (.mk t _) (.mk te _) idx => match t.atIndices idx with
            | some fe => if fe.same te then none
              else some s!"{at_ s!"statement {i}"}: insertvalue of a value written at type \
                {Printer.ty te} into a member of type {Printer.ty fe}"
            | none => some s!"{at_ s!"statement {i}"}: insertvalue at indices \
                {", ".intercalate (idx.map toString)}, not within the type {Printer.ty t}"
          | .insertelement (.mk t _) (.mk te _) (.mk ti _) => (match t with
            | .vec _ e => if !te.same e then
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
            else if !(tm matches .vec _ (.int 32)) then
              some s!"{at_ s!"statement {i}"}: shufflevector with a mask written at type \
                {Printer.ty tm}, no vector of i32"
            else (maskWhy ns ta mv).map fun e => s!"{at_ s!"statement {i}"}: shufflevector {e}"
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
or `Term.retBad` gives a terminator at the function's result type (the reason `Func.staticBad`
gives), with the function, the block and the statement's number in it (from 0) or the
terminator; `none` if no statement and no terminator gives one. -/
def Func.staticBadAt (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b =>
    let at_ := fun (w : String) => s!"in '@{fn.name}' (block '%{fn.names.getD b.label ""}', {w})"
    (b.stmts.toList.zipIdx.findSome? fun (s, i) =>
      s.inst.staticBad.map fun r => s!"unsupported: {r} {at_ s!"statement {i}"}").orElse fun _ =>
    (b.term.retBad fn.ret).map fun r => s!"unsupported: {r} {at_ "terminator"}"

/-- Check closure of a parsed module and build the program: no function with blocks and no global
variable is named in the namespace `llvm.` (LangRef, "Intrinsic Functions": "This prefix is
reserved in LLVM for intrinsic names; thus, function names may not begin with this prefix.
Intrinsic functions must always be external functions: you cannot define the body of intrinsic
functions"; "Intrinsic Global Variables": "This section and all globals that start with "llvm."
are reserved for use by LLVM", whose variables, such as `@llvm.used`, this library gives no
meaning; one check, the first such name in the order of the definitions and then the globals; the
reason names the function or the global), so a call to an intrinsic's name runs the intrinsic;
every called function is
defined or a recognized intrinsic, every inline assembly call is of a form `AsmCall.ofText?`
recognizes and passes `AsmCall.checkCall`, no terminator (`br`, conditional `br`, `switch`) has its
function's entry block, the first block, as a target (LLVM's verifier: the entry block has no
predecessors), no entry block has a `phi` (LangRef, "Functions": "The first basic block in a
function is special in two ways: it is immediately executed on entrance to the function, and it is
not allowed to have predecessor basic blocks (i.e., there can not be any branches to the entry block
of a function). Because the block can have no predecessors, it also cannot have any PHI nodes."),
and no `load`, `store` or `alloca` is of a type with no size (`Ty.noSize`; LangRef, "store": "Only
values of first class types of known size ... can be stored", "load": the type "must be a first
class type of known size", "alloca": the type "may be any sized type"), nor is any type of
`Inst.sizedTys` or `Term.sizedTys` (which hold the types written inside constant operands,
`TValue.tys`), a parameter's type or the type of its `byval(T)`-like attribute, a global's type, or
a type written inside a global's initializer (`Value.tys`) (LangRef, "Array Type": the element type
is "any type with a size", so `[0 x void]` has none; "Void Type": `void` "has no size"). Metadata
operands are not checked. Errors name the offending callee, the assembly's template and constraints,
for a recognized form the check that fails, the branching block and the entry block, the entry block
with a `phi`, and the instruction, operand or result (a type inside a constant operand is the
operand's, with its block and statement number), terminator operand (with its block), parameter,
global or global's initializer and the type with no size, each with its function. Then, for each
function: no parameter marked `byval` is of another type than a pointer (LangRef, "Parameter
Attributes", `byval`: "This attribute is only valid on LLVM pointer arguments"), none of another
pointer type than `ptr`, the generic space (this library's restriction: the launch makes the hidden
copy there), and none is marked `byval` twice (outside the subset), the reason naming the parameter
and the function; no parameter and no result has a `range` `Attr.rangeBad` refuses (an integer
type that is not the value's or its elements', a value that is no integer nor vector of integers,
a bound that is no constant of its type, or equal bounds other than `0, 0`: LangRef, "Parameter
Attributes", `range`) or an `elementtype` (the same section: "The attribute may only be applied to
pointer typed arguments or return values of intrinsic calls. It cannot be applied to non-intrinsic
calls, and cannot be applied to parameters on function declarations"); and its result is marked
neither `byval` (LangRef, the same section: "This is not a valid attribute for return values") nor
`immarg` (the same section: "This indicates the parameter is required to be an immediate
value"); after the
checks above of it: every branch and `switch` destination is a block, every
`switch`'s condition is of an integer type, no `switch` has two cases of one value at its width,
and every `phi` comes before its block's first
other statement and has one pair per edge into its block, with one value per predecessor
(`Func.cfgBad`); every local an operand names is defined, by a parameter or a statement, and
dominating (`Func.dominance`; a use in a block the entry does not reach is not checked), no `store`
or `void` call has a result name, and every other statement's written types give its result a type
(`Func.defBad`, whose reason names the function, block, statement or terminator and the local or
instruction); every operand is of the type it is written at, a global declared and at its address
space, every call at its callee's signature, every `insertvalue` at the member its indices reach,
every `insertelement`, `extractelement` and `shufflevector` at its operand rules (a
`shufflevector`'s mask a constant in range, `maskWhy`), every cast at a cast LangRef admits
(`castWhy`), and every `ret` with a value at the function's result type (`Func.typeBad`, whose
reason names the function, block, statement or terminator, operand and both types); every call of a
recognized intrinsic passes a constant (`Value.immargOk` at its written type) at each position the
intrinsic takes an immediate (`Intrinsic.imm`), whatever its declaration's attributes, and at each
position its declaration marks `immarg` (LangRef, "Parameter Attributes": "This indicates the
parameter is required to be an immediate value"), in every block, reachable or not (the reason
names the position, the intrinsic, the function, block and statement, the operand, and which rule
makes the position immediate); no call, of any callee, has an argument written with `immarg` at
the call site, and no defined function has a parameter marked `immarg` (LangRef, "Parameter
Attributes", `immarg`: "This is only valid on intrinsic declarations and cannot be applied to a
call site or arbitrary function"; a declaration that is no recognized intrinsic is refused before,
whatever its attributes); no call argument has a `range` `Attr.rangeBad` refuses at its type, or
an `elementtype` unless it is a pointer and the callee a recognized intrinsic (LangRef, "Parameter
Attributes", `range` and `elementtype`); no call argument marked `byval` is of a type other than
a pointer (LangRef, "Parameter Attributes", `byval`: "only valid on LLVM pointer arguments"), and
each one so marked is marked once and its callee is a function of the module whose parameter at that
position carries the same single `byval` attribute (this library's restriction: an inline-asm
callee, a second `byval`, or a `byval` the callee's parameter does not repeat is refused as
unsupported), and no unmarked call argument is passed to a callee's parameter marked `byval`
(LangRef, "Parameter Attributes": "ABI attributes must be specified both at the function
declaration/definition and call-site, otherwise the behavior may be undefined"); no attribute
group holds a `byval`, `byref`, `sret`, `elementtype`, `range` or `immarg` attribute (parameter
attributes, where a group gives the function attributes, LangRef "Function Attributes", of the
functions that name it); and no statement is one `Inst.staticBad` refuses and no `ret` one `Term.retBad` refuses
(`Func.staticBadAt`, whose reason names the function, block and statement or terminator): the
static check of `select`,
`llvm.vector.extract` and `ret`, on every function, called or not (`Func.check` repeats it at a
launch and at each call, for a `Program` built otherwise). Last, for each global after its size
checks: its initializer is of its written type at every depth, each global or function it names
declared and at its address space, no intrinsic named as a value, and each cast constant one
`castWhy` admits (`Value.typeBad` with `Module.spaces`; the reason names the global). -/
def Module.check (m : Module) (sha : String) : Except String Program := do
  let layout ← Sem.Layout.parse (m.datalayout.getD "")
  let defs := m.funcs.toList.filter (fun f => !f.blocks.isEmpty) |>.map (·.name)
  let named := defs.map (·, true) ++ m.globals.toList.map (·.name, false)
  match named.find? (·.1.startsWith "llvm.") with
  | some (n, true) =>
    throw s!"not well formed: a definition of '@{n}', a name in the namespace 'llvm.', which \
      LangRef reserves for intrinsics, whose bodies cannot be defined"
  | some (n, false) =>
    throw s!"unsupported: the global variable '@{n}', a name in the namespace 'llvm.', which \
      LangRef reserves for LLVM's own variables (\"Intrinsic Global Variables\": all globals that \
      start with 'llvm.' are reserved for use by LLVM); this library gives none of them a meaning"
  | none => pure ()
  -- a group's attributes are the function attributes of the functions that name it: a parameter
  -- attribute with a type (`byval`, `byref`, `sret`, `elementtype`), a `range` or `immarg` in one
  -- is refused
  for (k, as) in m.attrGroups do
    if let some a := as.find? fun a => a matches .ty _ _ | .range .. | .flag "immarg" then
      throw s!"unsupported: the attribute group #{k} holds {Printer.attrs [a]}, a parameter \
        attribute (LangRef, \"Parameter Attributes\"), where this library reads a group as \
        attributes of the functions that name it (\"Function Attributes\": \"Function attributes \
        are set to communicate additional information about a function\")"
  -- each intrinsic declaration with its member and the positions the declaration marks `immarg`
  -- that the recognizer's table (`Intrinsic.imm`) does not list, read while the declaration is in
  -- hand: the call's immediate positions are the union of the two
  let imms ← m.funcs.toList.filter (·.blocks.isEmpty) |>.mapM fun f =>
    match Intrinsic.ofDecl f.name f.ret (f.params.map (·.ty)) with
    | some i => pure (f.name, i, (f.params.zipIdx.filter fun (p, j) =>
        p.attrs.contains (.flag "immarg") && !i.imm.contains j).map (·.2))
    | none => throw s!"unsupported intrinsic '@{f.name}' (declared, not defined)"
  for f in m.funcs do
    if !f.blocks.isEmpty then
      if let some j := f.params.findIdx? (·.attrs.contains (.flag "immarg")) then
        throw s!"not well formed: parameter {j} (from 0) of the defined function '@{f.name}' is \
          marked immarg, where LangRef (\"Parameter Attributes\", immarg) says \"This is only \
          valid on intrinsic declarations and cannot be applied to a call site or arbitrary \
          function\""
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
    if let some e := f.blocks[0]? then
      for b in f.blocks do
        if b.term.dests.contains e.label then
          throw s!"branch from '%{f.names.getD b.label ""}' to the entry block \
            '%{f.names.getD e.label ""}' in '@{f.name}'"
      if e.stmts.any (· matches ⟨_, .phi _ _, _⟩) then
        throw s!"phi in the entry block '%{f.names.getD e.label ""}' of '@{f.name}'"
    for b in f.blocks do
      let bn := s!"'%{f.names.getD b.label ""}'"
      let mut i := 0
      for s in b.stmts do
        if let some (n, t) := s.inst.accessTy then
          if t.noSize then
            throw s!"{n} of type {Printer.ty t}, which has no size, in '@{f.name}'"
        for t in s.inst.sizedTys do
          if t.noSize then
            throw s!"operand or result of type {Printer.ty t}, which has no size, in '@{f.name}' \
              (block {bn}, statement {i})"
        i := i + 1
      for t in b.term.sizedTys do
        if t.noSize then
          throw s!"terminator operand of type {Printer.ty t}, which has no size, in '@{f.name}' \
            (block {bn})"
    for p in f.params do
      for t in p.ty :: p.attrs.filterMap Attr.sizedTy? do
        if t.noSize then
          throw s!"parameter of type {Printer.ty t}, which has no size, in '@{f.name}'"
    for (p, j) in f.params.zipIdx do
      let byvals := p.attrs.filter (· matches .ty "byval" _)
      if !byvals.isEmpty && !(p.ty matches .ptr _) then
        throw s!"not well formed: parameter {j} (from 0) of '@{f.name}' is of type \
          {Printer.ty p.ty} and marked byval, where LangRef (\"Parameter Attributes\", byval) \
          says \"This attribute is only valid on LLVM pointer arguments\""
      if !byvals.isEmpty && !(p.ty matches .ptr 0) then
        throw s!"unsupported: parameter {j} (from 0) of '@{f.name}' is of type \
          {Printer.ty p.ty} and marked byval: this library's restriction, the launch and the \
          semantics make the hidden copy in the generic space, of type ptr"
      if byvals.length > 1 then
        throw s!"unsupported: parameter {j} (from 0) of '@{f.name}' is marked byval \
          {byvals.length} times"
      if let some e := p.attrs.findSome? (Attr.rangeBad p.ty) then
        throw s!"not well formed: parameter {j} (from 0) of '@{f.name}' is marked {e}"
      if p.attrs.any (· matches .ty "elementtype" _) then
        throw s!"not well formed: parameter {j} (from 0) of '@{f.name}' is marked elementtype, \
          where LangRef (\"Parameter Attributes\", elementtype) says \"The attribute may only be \
          applied to pointer typed arguments or return values of intrinsic calls. It cannot be \
          applied to non-intrinsic calls, and cannot be applied to parameters on function \
          declarations\""
    if f.retAttrs.any (· matches .ty "byval" _) then
      throw s!"not well formed: the result of '@{f.name}' is marked byval, where LangRef \
        (\"Parameter Attributes\", byval) says \"This is not a valid attribute for return values\""
    if let some e := f.retAttrs.findSome? (Attr.rangeBad f.ret) then
      throw s!"not well formed: the result of '@{f.name}' is marked {e}"
    if f.retAttrs.contains (.flag "immarg") then
      throw s!"not well formed: the result of '@{f.name}' is marked immarg, a parameter's \
        attribute, where LangRef (\"Parameter Attributes\", immarg) says \"This indicates the \
        parameter is required to be an immediate value\""
    if f.retAttrs.any (· matches .ty "elementtype" _) then
      throw s!"not well formed: the result of '@{f.name}' is marked elementtype, where LangRef \
        (\"Parameter Attributes\", elementtype) says \"The attribute may only be applied to \
        pointer typed arguments or return values of intrinsic calls\", which a function's \
        result is not"
    if let some e := f.defBad layout then throw e
    if let some e := f.typeBad m layout then throw e
    for b in f.blocks do
      let mut k := 0
      for s in b.stmts do
        if let .call _ _ c args := s.inst then
          let loc := s!"in '@{f.name}' (block '%{f.names.getD b.label ""}', statement {k})"
          if let some j := args.findIdx? (·.2.contains (.flag "immarg")) then
            throw s!"not well formed: argument {j} (from 0) of the call {loc} is written with \
              immarg at the call site, where LangRef (\"Parameter Attributes\", immarg) says \
              \"This is only valid on intrinsic declarations and cannot be applied to a call \
              site or arbitrary function\""
          for ((⟨t, _⟩, as), j) in args.zipIdx do
            if let some e := as.findSome? (Attr.rangeBad t) then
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
              let fbv := match c with
                | .fn n => ((m.funcs.toList.find? (·.name == n)).bind (·.params[j]?)).map
                    (·.attrs.filter (· matches .ty "byval" _))
                | _ => none
              if bv.length > 1 then
                throw s!"unsupported: argument {j} (from 0) of the call {loc} is marked byval \
                  {bv.length} times"
              unless fbv == some bv do
                throw s!"unsupported: argument {j} (from 0) of the call {loc} is marked \
                  {Printer.attrs bv}, and the callee's parameter {j} is not marked so"
            if bv.isEmpty then
              if let .fn n := c then
                if let some p := (m.funcs.toList.find? (·.name == n)).bind (·.params[j]?) then
                  let pb := p.attrs.filter (· matches .ty "byval" _)
                  unless pb.isEmpty do
                    throw s!"unsupported: argument {j} (from 0) of the call {loc} is not marked \
                      byval, and the callee's parameter {j} is marked {Printer.attrs pb}, where \
                      LangRef (\"Parameter Attributes\") says \"ABI attributes must be specified \
                      both at the function declaration/definition and call-site, otherwise the \
                      behavior may be undefined\""
          if let .fn n := c then
            if let some (i, ds) := imms.lookup n then
              for j in i.imm ++ ds do
                if let some (⟨t, a⟩, _) := args[j]? then
                  unless a.immargOk t do
                    throw <| s!"not well formed: argument {j} (from 0) of the call of '@{n}' \
                      {loc} is {Printer.value f.names a} at type {Printer.ty t}, not a \
                      constant, " ++
                      if i.imm.contains j then "where the intrinsic takes a constant whatever \
                        its declaration says (LangRef's Arguments of the intrinsic, or the PTX \
                        ISA's for cp.async.wait.group; a constant integer, not undef or poison)"
                      else "where the declaration marks the parameter immarg (LangRef, \
                        \"Parameter Attributes\": \"This indicates the parameter is required \
                        to be an immediate value. This must be a trivial immediate integer or \
                        floating-point constant. Undef or constant expressions are not valid.\")"
        k := k + 1
    if let some e := f.staticBadAt then throw e
  for g in m.globals do
    if g.ty.noSize then
      throw s!"global '@{g.name}' of type {Printer.ty g.ty}, which has no size"
    for t in (g.init.map Value.tys).getD [] do
      if t.noSize then
        throw s!"initializer of global '@{g.name}' holds type {Printer.ty t}, which has no size"
    if let some e := g.init.bind fun v => v.typeBad (fun _ => none) m.spaces #[] g.ty then
      throw s!"type mismatch in the initializer of global '@{g.name}': {e}"
  let kernels := m.funcs.toList.filter (·.cconv == some "ptx_kernel") |>.map (·.name)
  let intrinsics := imms.map fun (n, i, _) => (n, i)
  return { module := m, sha256 := sha, layout, intrinsics, kernels }

/-- The `ptx_kernel` definition of `prog`'s module named `name`: the module's first function of
that name (the one a call to `@name` reaches), if it has the `ptx_kernel` calling convention and a
block (PTX ISA 9.5, sections 11.3.1-2: a kernel entry is an `.entry`, not a `.func`). -/
def Program.entry (prog : Program) (name : String) : Option Func :=
  (prog.module.funcs.toList.find? (·.name == name)).filter fun f =>
    f.cconv == some "ptx_kernel" && !f.blocks.isEmpty

/-- Import the kernel text `bytes`: digest, parse, check. -/
def importBytes (bytes : ByteArray) : Except String Program := do
  (← parse bytes).check (SHA256.hex bytes)

/-- Import a kernel file. -/
def importFile (path : System.FilePath) : IO (Except String Program) :=
  return importBytes (← IO.FS.readBinFile path)

end MojoProof.LLVM
