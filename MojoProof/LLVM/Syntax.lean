/-!
# The LLVM IR subset: abstract syntax

The abstract syntax of the textual LLVM IR that `mojo build --emit llvm` writes for one GPU kernel
(`*.nvptx.ll`). It covers every construct used by the corpus in `tests/corpus` and nothing the
importer cannot check: the parser (`MojoProof.LLVM.Parser`) refuses any other construct by name.

The grammar follows the LLVM Language Reference Manual (LLVM 21+ syntax: opaque pointers, `range`
attributes, `captures(...)`). Global names are kept as written (without the `@` sigil). Local
names (parameters, results and block labels, `%x`) are interned: each function has a table of its
local names (`Func.names`, without the `%` sigil) and a local is its index in the table, so the
semantics compares numbers, not strings. The parser gives the unnamed entry block LLVM's implicit
number, so every block has a name.

This module defines data, and the operands of instructions and terminators (`Inst.operands`,
`Term.operands`, `Func.uses`); it proves nothing.
-/

namespace MojoProof.LLVM

/-- Floating-point types of the subset: IEEE binary16, bfloat16, binary32 and binary64. -/
inductive FloatTy
  /-- `half`, IEEE binary16. -/
  | half
  /-- `bfloat`, bfloat16: binary32's exponent range with a 7-bit fraction. -/
  | bfloat
  /-- `float`, IEEE binary32. -/
  | float
  /-- `double`, IEEE binary64. -/
  | double
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- First-class and aggregate types. `ptr as` is an opaque pointer in address space `as`. -/
inductive Ty
  /-- `void`, the result type of a function or call that returns no value. -/
  | void
  /-- `i<width>`, an integer of `width` bits (`i1` holds the booleans). -/
  | int (width : Nat)
  /-- A floating-point type. -/
  | fp (t : FloatTy)
  /-- `ptr addrspace(<addrSpace>)`, an opaque pointer; `ptr` alone is address space 0. -/
  | ptr (addrSpace : Nat)
  /-- `<n x elt>`, a vector of `n` elements of type `elt` (a scalar type, `Ty.scalar`). -/
  | vec (n : Nat) (elt : Ty)
  /-- `[n x elt]`, an array of `n` elements of type `elt`. -/
  | arr (n : Nat) (elt : Ty)
  /-- `{ t1, t2, ... }`, a struct with fields of the types `fields`, in order. -/
  | struct (fields : List Ty)
  /-- `label`, the type of a basic block. -/
  | label
  /-- `metadata`, the type of a metadata argument of an intrinsic call. -/
  | metadata
  deriving Repr, Inhabited, BEq, Hashable

/-- An integer, floating-point or pointer type: the element types of a vector (LangRef, "Vector
Type"). -/
def Ty.scalar : Ty → Bool
  | .int _ | .fp _ | .ptr _ => true
  | _ => false

mutual
  /-- Type `t` is a vector type LangRef does not allow, or an array or struct holding one at any
  depth: a vector of no elements, `<0 x T>`, or a vector whose element type is no integer,
  floating-point or pointer type (`Ty.scalar`), such as `<1 x [1 x i32]>` or `<1 x <1 x i32>>`
  (LangRef, "Vector Type": "The number of elements is a constant integer value larger than 0;
  elementtype may be any integer, floating-point, pointer type, or a sized target extension type
  that has the CanBeVectorElement property. Vectors of size zero are not allowed"; the parser
  reads no target extension type). The parser refuses each such vector type as it reads it, by
  this definition; `Attr.sigBad` refuses one as a result, parameter or argument type and as the
  type of their type attributes, at import, at the start and at a call. -/
  def Ty.noLanes : Ty → Bool
    | .vec n t => n == 0 || !t.scalar
    | .arr _ t => t.noLanes
    | .struct fs => Ty.anyNoLanes fs
    | .int _ | .fp _ | .ptr _ | .void | .label | .metadata => false

  /-- One of the types `ts` is or holds a vector type LangRef does not allow (`Ty.noLanes`). -/
  def Ty.anyNoLanes : List Ty → Bool
    | [] => false
    | t :: ts => t.noLanes || Ty.anyNoLanes ts
end

/-- A floating-point literal as written: decimal, LLVM's hexadecimal forms, or a named special
value. -/
inductive FloatLit
  /-- `[-]int.frac[e[+-]exp]`: the sign, the digits before and after the point, and the exponent
  (0 when none is written). -/
  | dec (neg : Bool) (int frac : String) (exp : Int)
  /-- `0x<pfx><digits>`: the prefix (`""` for a value written as `double` bits, `"H"` for `half`,
  `"R"` for `bfloat`) and the bits the hexadecimal digits give. The lexer also reads the prefixes
  `"K"`, `"L"` and `"M"` (`x86_fp80`, `fp128`, `ppc_fp128`), which the printer prints and the
  semantics does not evaluate (`floatLit`, MojoProof/Sem/Eval.lean). -/
  | hex (pfx : String) (bits : Nat)
  /-- `f0x<digits>`: the bits of a value of the type the literal is used at, as many hexadecimal
  digits as the type has bits divided by four (LangRef, "Simple Constants"); the number of digits
  written and the bits they give. The parser checks the count against the type (`Parser.litFits`,
  MojoProof/LLVM/Parser.lean). -/
  | bits (digits : Nat) (bits : Nat)
  /-- `+inf`, `-inf`, `+qnan`, `-qnan` (LangRef, "Simple Constants": "Positive or negative
  infinity", "Positive or negative preferred quiet NaN, i.e., the quiet bit is set, and all other
  payload bits are 0. The sign is required."): the sign (`neg` for `-`) and whether it is the
  quiet NaN (`nan`) or infinity. A value of every float type, kept as written so the printer
  writes the spelling back. -/
  | special (neg nan : Bool)
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Integer arithmetic and bitwise binary operators. -/
inductive BinOp
  /-- `add`, addition modulo `2^w` for width `w`. -/
  | add
  /-- `sub`, subtraction modulo `2^w`. -/
  | sub
  /-- `mul`, multiplication modulo `2^w`. -/
  | mul
  /-- `udiv`, unsigned division. -/
  | udiv
  /-- `sdiv`, signed division, rounded toward zero. -/
  | sdiv
  /-- `urem`, unsigned remainder. -/
  | urem
  /-- `srem`, signed remainder, with the sign of the dividend. -/
  | srem
  /-- `shl`, shift left. -/
  | shl
  /-- `lshr`, logical shift right (zeros shifted in). -/
  | lshr
  /-- `ashr`, arithmetic shift right (copies of the sign bit shifted in). -/
  | ashr
  /-- `and`, bitwise and. -/
  | and
  /-- `or`, bitwise or. -/
  | or
  /-- `xor`, bitwise exclusive or. -/
  | xor
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Poison-generating flags of integer binary operators (`nuw`, `nsw`, `exact`, `disjoint`). -/
structure IntFlags where
  /-- The flags `nuw`, `nsw`, `exact` and `disjoint`, each set when written. -/
  mk ::
  /-- `nuw` (no unsigned wrap): the result is poison if the operation wraps as unsigned. -/
  nuw : Bool := false
  /-- `nsw` (no signed wrap): the result is poison if the operation wraps as signed. -/
  nsw : Bool := false
  /-- `exact` (on divisions and right shifts): the result is poison if the remainder is not zero
  or a set bit is shifted out. -/
  exact : Bool := false
  /-- `disjoint` (on `or`): the result is poison if the operands have a set bit in common. -/
  disjoint : Bool := false
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Floating-point binary operators. -/
inductive FBinOp
  /-- `fadd`, addition. -/
  | fadd
  /-- `fsub`, subtraction. -/
  | fsub
  /-- `fmul`, multiplication. -/
  | fmul
  /-- `fdiv`, division. -/
  | fdiv
  /-- `frem`, the remainder of the division truncated toward zero, as C's `fmod`. -/
  | frem
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Fast-math flags (LangRef, "Fast-Math Flags"); `fast` is all seven. -/
structure FastMath where
  /-- The seven flags, each set when written (or by `fast`). -/
  mk ::
  /-- `nnan`: the result is poison if an operand or the result is a NaN. -/
  nnan : Bool := false
  /-- `ninf`: the result is poison if an operand or the result is an infinity. -/
  ninf : Bool := false
  /-- `nsz`: the sign of a zero operand or result may be ignored. -/
  nsz : Bool := false
  /-- `arcp`: a division may be computed as a multiplication by the reciprocal. -/
  arcp : Bool := false
  /-- `contract`: the operation may be fused with another one, such as a multiply and an add into
  a fused multiply-add. -/
  contract : Bool := false
  /-- `afn`: a math function may be computed by an approximation. -/
  afn : Bool := false
  /-- `reassoc`: the operation may be reassociated with others. -/
  reassoc : Bool := false
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Integer comparison predicates. -/
inductive ICmp
  /-- `eq`, equal. -/
  | eq
  /-- `ne`, not equal. -/
  | ne
  /-- `ugt`, unsigned greater than. -/
  | ugt
  /-- `uge`, unsigned greater than or equal. -/
  | uge
  /-- `ult`, unsigned less than. -/
  | ult
  /-- `ule`, unsigned less than or equal. -/
  | ule
  /-- `sgt`, signed greater than. -/
  | sgt
  /-- `sge`, signed greater than or equal. -/
  | sge
  /-- `slt`, signed less than. -/
  | slt
  /-- `sle`, signed less than or equal. -/
  | sle
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Floating-point comparison predicates. -/
inductive FCmp
  /-- `false`, always false. -/
  | false
  /-- `oeq`, ordered (neither operand is a NaN) and equal. -/
  | oeq
  /-- `ogt`, ordered and greater than. -/
  | ogt
  /-- `oge`, ordered and greater than or equal. -/
  | oge
  /-- `olt`, ordered and less than. -/
  | olt
  /-- `ole`, ordered and less than or equal. -/
  | ole
  /-- `one`, ordered and not equal. -/
  | one
  /-- `ord`, ordered: neither operand is a NaN. -/
  | ord
  /-- `ueq`, unordered (an operand is a NaN) or equal. -/
  | ueq
  /-- `ugt`, unordered or greater than. -/
  | ugt
  /-- `uge`, unordered or greater than or equal. -/
  | uge
  /-- `ult`, unordered or less than. -/
  | ult
  /-- `ule`, unordered or less than or equal. -/
  | ule
  /-- `une`, unordered or not equal. -/
  | une
  /-- `uno`, unordered: an operand is a NaN. -/
  | uno
  /-- `true`, always true. -/
  | true
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Conversion operators. -/
inductive CastOp
  /-- `trunc`, an integer cut to a narrower width (or a vector of them). -/
  | trunc
  /-- `zext`, an integer extended with zeros. -/
  | zext
  /-- `zext nneg`, `zext` of an operand promised non-negative: poison when its sign bit is set
  (LangRef, "'zext .. to' Instruction": "If the nneg flag is set, and the zext argument is
  negative, the result is a poison value"). -/
  | zextNneg
  /-- `sext`, an integer extended with copies of its sign bit. -/
  | sext
  /-- `fptrunc`, a float rounded to a narrower format. -/
  | fptrunc
  /-- `fpext`, a float extended to a wider format (exact). -/
  | fpext
  /-- `fptoui`, a float to an unsigned integer, rounded toward zero (poison when out of range). -/
  | fptoui
  /-- `fptosi`, a float to a signed integer, rounded toward zero (poison when out of range). -/
  | fptosi
  /-- `uitofp`, an unsigned integer to a float, rounded. -/
  | uitofp
  /-- `uitofp nneg`, `uitofp` of an operand promised non-negative: poison when its sign bit is
  set (LangRef, "'uitofp .. to' Instruction": "If the nneg flag is set, and the uitofp argument is
  negative, the result is a poison value"). -/
  | uitofpNneg
  /-- `sitofp`, a signed integer to a float, rounded. -/
  | sitofp
  /-- `ptrtoint`, a pointer's address as an integer. -/
  | ptrtoint
  /-- `inttoptr`, an integer as a pointer. -/
  | inttoptr
  /-- `bitcast`, the same bits at another type of the same size. -/
  | bitcast
  /-- `addrspacecast`, a pointer converted to another address space. -/
  | addrspacecast
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- The casts with the `nneg` flag (`zext nneg`, `uitofp nneg`), whose result is poison on an
operand with its sign bit set. -/
def CastOp.nneg : CastOp → Bool
  | .zextNneg | .uitofpNneg => true
  | _ => false

/-- The casts LangRef admits in a constant expression ("Constant Expressions": `trunc`, `ptrtoint`,
`inttoptr`, `bitcast`, `addrspacecast`, and `ptrtoaddr`, which is not in the subset). None reads
an oracle number, so neither does an operand (`evalV_regs`). -/
def CastOp.const : CastOp → Bool
  | .trunc | .ptrtoint | .inttoptr | .bitcast | .addrspacecast => true
  | _ => false

/-- `getelementptr` flags: `inbounds`, `nusw`, `nuw`. -/
structure GepFlags where
  /-- The flags `inbounds`, `nusw` and `nuw`, each set when written. -/
  mk ::
  /-- `inbounds`: the result is poison unless every address it computes stays within the object
  the base points into (LangRef, "getelementptr"). -/
  inbounds : Bool := false
  /-- `nusw`: the result is poison if an offset computation wraps as signed. -/
  nusw : Bool := false
  /-- `nuw`: the result is poison if an offset computation wraps as unsigned. -/
  nuw : Bool := false
  deriving DecidableEq, Repr, Inhabited, Hashable

mutual
  /-- Operands: locals (by index in the function's `names`), globals by name, constants and
  constant expressions. Integer constants carry their value only; their width is the operand's
  type. `true`/`false` are `int 1`/`int 0`. -/
  inductive Value
    /-- A local, `%names[i]` of the function. -/
    | loc (i : Nat)
    /-- A global, `@name`. -/
    | glob (name : String)
    /-- An integer constant; its width is the operand's type. -/
    | int (v : Int)
    /-- A floating-point constant, as written. -/
    | float (lit : FloatLit)
    /-- `null`, the null pointer. -/
    | null
    /-- `undef`. -/
    | undef
    /-- `poison`. -/
    | poison
    /-- `zeroinitializer`, the zero value of the operand's type. -/
    | zero
    /-- A vector constant `<t v, ...>`. -/
    | vec (elts : List TValue)
    /-- An array constant `[t v, ...]`. -/
    | arr (elts : List TValue)
    /-- A struct constant `{ t v, ... }`. -/
    | struct (elts : List TValue)
    /-- `splat (t v)`, a vector constant with every element `elt`. -/
    | splat (elt : TValue)
    /-- A `getelementptr` constant expression: its flags, source element type, base and indices. -/
    | gep (flags : GepFlags) (src : Ty) (base : TValue) (idx : List TValue)
    /-- A cast constant expression `op (v to ty)`. -/
    | cast (op : CastOp) (v : TValue) (to : Ty)
    deriving Repr, Inhabited, BEq, Hashable

  /-- A typed operand `ty value`. -/
  inductive TValue
    /-- The operand `v` at type `ty`. -/
    | mk (ty : Ty) (v : Value)
    deriving Repr, Inhabited, BEq, Hashable
end

/-- Parameter, return and function attributes. `flag` is a bare keyword (`noundef`), `int` a
keyword with a number (`align 16`), `ty` a keyword with a type (`byval(T)`), `range` the
`range(T lo, hi)` attribute, `args` a keyword with parenthesized keywords (`captures(none)`,
`memory(argmem: readwrite)` as `[["argmem", "readwrite"]]`), `str` a string attribute `"k"="v"`. -/
inductive Attr
  /-- A bare keyword, such as `noundef`. -/
  | flag (name : String)
  /-- A keyword with a number, such as `align 16`. -/
  | int (name : String) (n : Nat)
  /-- A keyword with a type, such as `byval(T)`. -/
  | ty (name : String) (t : Ty)
  /-- `range(t lo, hi)`: the value is in `[lo, hi)`, wrapping around when `hi < lo`. -/
  | range (t : Ty) (lo hi : Int)
  /-- A keyword with parenthesized keyword lists, such as `captures(none)`. -/
  | args (name : String) (items : List (List String))
  /-- A string attribute `"key"="val"`. -/
  | str (key val : String)
  deriving Repr, Inhabited, BEq, Hashable

/-- Atomic read-modify-write operations: what `atomicrmw` stores, from the old value at the
address and the operand. -/
inductive RmwOp
  /-- `xchg`: store the operand. -/
  | xchg
  /-- `add`: store the old value plus the operand. -/
  | add
  /-- `sub`: store the old value minus the operand. -/
  | sub
  /-- `and`: store the bitwise and. -/
  | and
  /-- `nand`: store the complement of the bitwise and. -/
  | nand
  /-- `or`: store the bitwise or. -/
  | or
  /-- `xor`: store the bitwise exclusive or. -/
  | xor
  /-- `max`: store the signed maximum. -/
  | max
  /-- `min`: store the signed minimum. -/
  | min
  /-- `umax`: store the unsigned maximum. -/
  | umax
  /-- `umin`: store the unsigned minimum. -/
  | umin
  /-- `fadd`: store the floating-point sum. -/
  | fadd
  /-- `fsub`: store the floating-point difference. -/
  | fsub
  /-- `fmax`: store the floating-point maximum. -/
  | fmax
  /-- `fmin`: store the floating-point minimum. -/
  | fmin
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Atomic memory orderings. -/
inductive Ordering
  /-- `monotonic`: the atomic writes to each address have one total order. -/
  | monotonic
  /-- `acquire`. -/
  | acquire
  /-- `release`. -/
  | release
  /-- `acq_rel`, both `acquire` and `release`. -/
  | acqRel
  /-- `seq_cst`, sequentially consistent. -/
  | seqCst
  /-- `unordered`, of an atomic load or store only (LangRef, "Atomic Memory Ordering
  Constraints": "The set of values that can be read is governed by the happens-before partial
  order. A value cannot be read unless some operation wrote it ... This ordering cannot be
  specified for read-modify-write operations"); the parser refuses it on `atomicrmw` and `fence`. -/
  | unordered
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- Why ordering `o` is not valid on an atomic load (`load` set) or an atomic store (`load`
unset), or `none`: `release` and `acq_rel` on a load (LangRef, "'load' Instruction", Arguments:
"The release and acq_rel orderings are not valid on load instructions"), `acquire` and `acq_rel`
on a store ("'store' Instruction", Arguments: "The acquire and acq_rel orderings are not valid on
store instructions"). Every other ordering gives `none`. The parser (as it reads `load atomic` and
`store atomic`), the importer (`Inst.staticBad`, by `Module.sourceBad` before any expansion and
by `Module.check`) and the start (`Func.staticBad`) decide by this one definition. -/
def Ordering.accessBad (load : Bool) (o : Ordering) : Option String :=
  if load then
    if o matches .release | .acqRel then
      some "load atomic of ordering release or acq_rel, where LangRef (\"'load' Instruction\") \
        says \"The release and acq_rel orderings are not valid on load instructions\""
    else none
  else if o matches .acquire | .acqRel then
    some "store atomic of ordering acquire or acq_rel, where LangRef (\"'store' Instruction\") \
      says \"The acquire and acq_rel orderings are not valid on store instructions\""
  else none

/-- The callee of a `call`: a function by name, or inline assembly with its side-effect flag,
template and constraint string. -/
inductive Callee
  /-- The function `@name`. -/
  | fn (name : String)
  /-- `asm [sideeffect] "template", "constraints"`, inline assembly. -/
  | asm (sideEffect : Bool) (template constraints : String)
  deriving Repr, Inhabited, BEq, Hashable

/-- Non-terminator instructions. Alignments are byte counts; `none` means not written. -/
inductive Inst
  /-- `op flags t a, b`, an integer binary operation. -/
  | bin (op : BinOp) (flags : IntFlags) (t : Ty) (a b : Value)
  /-- `op fm t a, b`, a floating-point binary operation with fast-math flags `fm`. -/
  | fbin (op : FBinOp) (fm : FastMath) (t : Ty) (a b : Value)
  /-- `fneg fm a`, floating-point negation. -/
  | fneg (fm : FastMath) (a : TValue)
  /-- `icmp p t a, b`, an integer or pointer comparison. -/
  | icmp (p : ICmp) (t : Ty) (a b : Value)
  /-- `fcmp fm p t a, b`, a floating-point comparison. -/
  | fcmp (fm : FastMath) (p : FCmp) (t : Ty) (a b : Value)
  /-- `op a to ty`, a conversion. -/
  | cast (op : CastOp) (a : TValue) (to : Ty)
  /-- `select fm c, a, b`: `a` if `c` is true, else `b`, with fast-math flags `fm` (LangRef,
  "'select' Instruction": on a floating-point result, applied to the result only). -/
  | select (fm : FastMath) (c a b : TValue)
  /-- `phi t [v, %l], ...`: the `v` of the pair whose block `l` control came from. -/
  | phi (t : Ty) (incoming : List (Value × Nat))
  /-- `alloca t[, count][, align n]`: stack memory for `count` (default one) values of type `t`. -/
  | alloca (t : Ty) (count : Option TValue) (align : Option Nat)
  /-- `load [volatile] t, p[, align n]`: the value of type `t` at address `p`. -/
  | load (volatile : Bool) (t : Ty) (p : TValue) (align : Option Nat)
  /-- `store [volatile] v, p[, align n]`: write `v` at address `p`. -/
  | store (volatile : Bool) (v p : TValue) (align : Option Nat)
  /-- `getelementptr flags src, base, idx...`: the address of an element of type `src` from
  `base`, by the indices `idx`. -/
  | gep (flags : GepFlags) (src : Ty) (base : TValue) (idx : List TValue)
  /-- `extractvalue agg, i...`: the member of a struct or array at the indices. -/
  | extractvalue (agg : TValue) (idx : List Nat)
  /-- `insertvalue agg, elt, i...`: `agg` with the member at the indices set to `elt`. -/
  | insertvalue (agg elt : TValue) (idx : List Nat)
  /-- `extractelement v, idx`: element `idx` of the vector `v`. -/
  | extractelement (v idx : TValue)
  /-- `insertelement v, elt, idx`: the vector `v` with element `idx` set to `elt`. -/
  | insertelement (v elt idx : TValue)
  /-- `shufflevector a, b, mask`: the elements of `a` and `b` that the constant `mask` selects. -/
  | shufflevector (a b mask : TValue)
  /-- `call fm ret callee(args)`, each argument with its attributes. -/
  | call (fm : FastMath) (ret : Ty) (callee : Callee) (args : List (TValue × List Attr))
  /-- `atomicrmw [volatile] op p, v [syncscope("scope")] ord[, align n]`: atomically, read the
  old value at `p`, store the result of `op` on it and `v`, and give the old value. -/
  | atomicrmw (volatile : Bool) (op : RmwOp) (p v : TValue) (scope : Option String)
      (ord : Ordering) (align : Option Nat)
  /-- `fence [syncscope("scope")] ord`: LangRef, "'fence' Instruction", Semantics: "Fence
  instructions take an ordering argument which defines what synchronizes-with edges they add.
  They can only be given acquire, release, acq_rel, and seq_cst orderings." -/
  | fence (scope : Option String) (ord : Ordering)
  /-- `load atomic [volatile] t, p [syncscope("scope")] ord, align n`: LangRef, "'load'
  Instruction", Arguments: "If the load is marked as atomic, it takes an extra ordering and
  optional syncscope("<target-scope>") argument. The release and acq_rel orderings are not valid
  on load instructions. Atomic loads produce defined results when they may see multiple atomic
  stores." The importer writes it as the plain load of `t` at `p`, `align n`
  (`Module.expandAtomic`); the semantics runs no statement of this form. -/
  | loadAtomic (volatile : Bool) (t : Ty) (p : TValue) (scope : Option String) (ord : Ordering)
      (align : Nat)
  /-- `store atomic [volatile] v, p [syncscope("scope")] ord, align n`: LangRef, "'store'
  Instruction", Arguments: "If the store is marked as atomic, it takes an extra ordering, an
  optional syncscope("<target-scope>"), and an optional elementwise argument. The acquire and
  acq_rel orderings are not valid on store instructions." The importer writes it as the plain
  store of `v` at `p`, `align n` (`Module.expandAtomic`); the semantics runs no statement of this
  form. -/
  | storeAtomic (volatile : Bool) (v p : TValue) (scope : Option String) (ord : Ordering)
      (align : Nat)
  deriving Repr, Inhabited, BEq, Hashable

/-- An instruction with its optional result name and its metadata attachments
(`!invariant.load !1` is `("invariant.load", 1)`). -/
structure Stmt where
  /-- The instruction with its result name and metadata attachments. -/
  mk ::
  /-- The result's local index (`%r = ...`); `none` when the instruction has no result. -/
  res : Option Nat
  /-- The instruction. -/
  inst : Inst
  /-- The metadata attachments, each a name and a node number. -/
  md : List (String × Nat) := []
  deriving Repr, Inhabited, BEq, Hashable

/-- Terminators; destinations are block labels (local indices). -/
inductive Term
  /-- `ret void` (`none`) or `ret t v`. -/
  | ret (v : Option TValue)
  /-- `br label %dest`. -/
  | br (dest : Nat)
  /-- `br i1 c, label %t, label %f`: to `t` if `c` is true, else to `f`. -/
  | condBr (c : Value) (t f : Nat)
  /-- `switch t v, label %dflt [t k, label %l ...]`: to the block of the case equal to `v`, else
  to `dflt`. -/
  | switch (t : Ty) (v : Value) (dflt : Nat) (cases : List (Int × Nat))
  /-- `unreachable`: reaching it is undefined behavior. -/
  | unreachable
  deriving Repr, Inhabited, BEq, Hashable

/-- A basic block: its label (a local index), its instructions and its terminator. -/
structure Block where
  /-- The block from its label, instructions and terminator. -/
  mk ::
  /-- The block's label, a local index. -/
  label : Nat
  /-- The block's instructions, in order. -/
  stmts : Array Stmt
  /-- The block's terminator. -/
  term : Term
  deriving Repr, Inhabited, BEq, Hashable

/-- A function parameter: type, attributes and name, a local index (declarations may omit the
name). -/
structure Param where
  /-- The parameter from its type, attributes and name. -/
  mk ::
  /-- The parameter's type. -/
  ty : Ty
  /-- The parameter's attributes, as written. -/
  attrs : List Attr
  /-- The parameter's name, a local index (`none` when not written). -/
  name : Option Nat
  deriving Repr, Inhabited, BEq, Hashable

/-- A function definition (`blocks ≠ []`) or declaration (`blocks = []`). `linkage` holds the
linkage and visibility keywords as written (`internal`, `dso_local`), `cconv` the calling
convention (`ptx_kernel`), `group` the attribute group `#n`, `names` the local names (local `i`
is `%names[i]`). -/
structure Func where
  /-- The function from its header, local names and blocks. -/
  mk ::
  /-- The linkage and visibility keywords, as written. -/
  linkage : List String
  /-- The calling convention, such as `ptx_kernel`. -/
  cconv : Option String
  /-- The return value's attributes. -/
  retAttrs : List Attr
  /-- The return type. -/
  ret : Ty
  /-- The function's name, without the `@` sigil. -/
  name : String
  /-- The parameters, in order. -/
  params : List Param
  /-- The attribute group `#n`, if one is written. -/
  group : Option Nat
  /-- The local names, without the `%` sigil: local `i` is `%names[i]`. -/
  names : Array String
  /-- The blocks, the entry block first; empty for a declaration. -/
  blocks : Array Block
  deriving Repr, Inhabited, BEq, Hashable

/-- Whether function `f`'s calling convention is a kernel one: `ptx_kernel` (NVPTX: a PTX
`.entry`, PTX ISA 9.5, section 11.3.1) or `amdgpu_kernel` (AMDGPU: a kernel the runtime launches,
LLVM's AMDGPUUsage, "AMDGPU Calling Conventions", not on this machine), in a module of either
target. The importer accepts each only in a module of its target (`LLVM.Target.convs`,
`LLVM.Module.foreignBad`), and so does the start of a defined function (`Func.check`, by
`LLVM.Module.foreignConv`). -/
def Func.kernel (f : Func) : Bool :=
  f.cconv == some "ptx_kernel" || f.cconv == some "amdgpu_kernel"

/-- A global variable: linkage keywords, address space, `constant` (otherwise `global`), type,
initializer (absent for `external`) and alignment. -/
structure Global where
  /-- The global from its name, header, type, initializer and alignment. -/
  mk ::
  /-- The global's name, without the `@` sigil. -/
  name : String
  /-- The linkage keywords, as written. -/
  linkage : List String
  /-- The address space (`addrspace(n)`; 0 when not written). -/
  addrSpace : Nat
  /-- `constant` (true) or `global` (false). -/
  isConst : Bool
  /-- The type of the value. -/
  ty : Ty
  /-- The initializer; `none` for an `external` global. -/
  init : Option Value
  /-- The alignment in bytes, if written. -/
  align : Option Nat
  deriving Repr, Inhabited, BEq, Hashable

/-- Metadata operands: a node reference `!n`, a string `!"s"`, a typed constant, or a node
`!{...}`. -/
inductive MD
  /-- `!n`, a reference to numbered node `n`. -/
  | ref (n : Nat)
  /-- `!"s"`, a metadata string. -/
  | str (s : String)
  /-- `t v`, a typed constant. -/
  | val (v : TValue)
  /-- `!{...}`, a node of operands. -/
  | node (ops : List MD)
  deriving Repr, Inhabited, BEq, Hashable

/-- A module: header fields, globals, functions, attribute groups, named metadata
(`!llvm.module.flags = !{!0}`) and numbered metadata nodes. -/
structure Module where
  /-- The module from its header, globals, functions, attribute groups and metadata. -/
  mk ::
  /-- `source_filename = "..."`, if written. -/
  sourceFilename : Option String
  /-- `target datalayout = "..."`, if written. -/
  datalayout : Option String
  /-- `target triple = "..."`, if written. -/
  triple : Option String
  /-- The global variables, in order. -/
  globals : Array Global
  /-- The function definitions and declarations, in order. -/
  funcs : Array Func
  /-- The attribute groups `attributes #n = { ... }`, by number. -/
  attrGroups : Array (Nat × List Attr)
  /-- The named metadata `!name = !{!n, ...}`, each a name and its node numbers. -/
  namedMD : Array (String × List Nat)
  /-- The numbered metadata nodes `!n = ...`. -/
  mds : Array (Nat × MD)
  deriving Repr, Inhabited, BEq, Hashable

mutual
  /-- Operand `v` mentions a local that satisfies `p`, itself or inside a constant expression. -/
  def Value.mentions (p : Nat → Bool) : Value → Bool
    | .loc i => p i
    | .vec es | .arr es | .struct es => TValue.anyMentions p es
    | .splat e | .cast _ e _ => e.mentions p
    | .gep _ _ b idx => b.mentions p || TValue.anyMentions p idx
    | .glob _ | .int _ | .float _ | .null | .undef | .poison | .zero => false

  /-- Typed operand `v` mentions a local that satisfies `p`. -/
  def TValue.mentions (p : Nat → Bool) : TValue → Bool
    | .mk _ v => v.mentions p

  /-- Some operand of `es` mentions a local that satisfies `p`. -/
  def TValue.anyMentions (p : Nat → Bool) : List TValue → Bool
    | [] => false
    | e :: es => e.mentions p || TValue.anyMentions p es
end

mutual
  /-- The locals operand `v`, written at type `t`, reads, each with the type it is written at, in
  order: `v` itself at `t` when it is a local, else those of each element of a vector, array or
  structure constant, of a `splat`'s element, of a cast constant's operand and of a
  `getelementptr` constant's base and indices, each at the type it is written at (the locals
  `Value.mentions` reaches). -/
  def Value.locs (t : Ty) : Value → List (Ty × Nat)
    | .loc i => [(t, i)]
    | .vec es | .arr es | .struct es => TValue.allLocs es
    | .splat e | .cast _ e _ => e.locs
    | .gep _ _ b idx => b.locs ++ TValue.allLocs idx
    | .glob _ | .int _ | .float _ | .null | .undef | .poison | .zero => []

  /-- The locals typed operand `v` reads, each with the type it is written at (`Value.locs`). -/
  def TValue.locs : TValue → List (Ty × Nat)
    | .mk t v => v.locs t

  /-- The locals the operands `es` read, each with the type it is written at, in order. -/
  def TValue.allLocs : List TValue → List (Ty × Nat)
    | [] => []
    | e :: es => e.locs ++ TValue.allLocs es
end

/-- The operands of an instruction, typed: a `phi`'s incoming values, a call's arguments, an
`alloca`'s count. -/
def Inst.operands : Inst → List TValue
  | .bin _ _ t a b | .fbin _ _ t a b | .icmp _ t a b | .fcmp _ _ t a b => [⟨t, a⟩, ⟨t, b⟩]
  | .fneg _ a | .cast _ a _ | .load _ _ a _ | .loadAtomic _ _ a _ _ _ | .extractvalue a _ => [a]
  | .select _ a b c | .insertelement a b c | .shufflevector a b c => [a, b, c]
  | .phi t inc => inc.map (⟨t, ·.1⟩)
  | .alloca _ cnt _ => cnt.toList
  | .store _ a b _ | .storeAtomic _ a b _ _ _ | .extractelement a b | .insertvalue a b _
  | .atomicrmw _ _ a b _ _ _ => [a, b]
  | .gep _ _ b idx => b :: idx
  | .call _ _ _ args => args.map (·.1)
  | .fence _ _ => []

/-- The operands of a terminator. -/
def Term.operands : Term → List TValue
  | .ret v => v.toList
  | .condBr c _ _ => [⟨.int 1, c⟩]
  | .switch t v _ _ => [⟨t, v⟩]
  | .br _ | .unreachable => []

/-- The value of an integer constant operand: `k` for `k`, and 0 for `zeroinitializer` (LangRef,
"Complex Constants": `zeroinitializer` is the zero of its type, scalar types included); `none`
for any other operand. -/
def Value.intConst : Value → Option Int
  | .int k => some k
  | .zero => some 0
  | _ => none

/-- Operand `a`, written at type `t`, is an argument LangRef admits at an `immarg` parameter
("Parameter Attributes", `immarg`: "This must be a trivial immediate integer or floating-point
constant. Undef or constant expressions are not valid."): an integer constant or
`zeroinitializer` at an integer type, or a floating-point literal or `zeroinitializer` at a
floating-point type ("Complex Constants" makes `zeroinitializer` the zero of its type, scalar
types included). Nothing at a vector, aggregate or pointer type is one: `<2 x i1>
zeroinitializer` is a vector constant, not an immediate integer. -/
def Value.immargOk (a : Value) (t : Ty) : Bool :=
  match t, a with
  | .int _, .int _ | .int _, .zero | .fp _, .float _ | .fp _, .zero => true
  | _, _ => false

/-- The value of a vector operand that is one `i32` constant `k` in every lane: `k` for a vector
constant whose elements are all `i32 k` (`Value.intConst`), for `splat (i32 k)`, and 0 for
`zeroinitializer`; `none` for any other operand (an empty vector included). -/
def Value.splatConst : Value → Option Int
  | .zero => some 0
  | .splat (.mk (.int 32) c) => c.intConst
  | .vec (.mk (.int 32) c :: es) => c.intConst.filter fun k =>
    es.all fun | .mk (.int 32) v => v.intConst == some k | _ => false
  | _ => none

/-- The type at which the indices `idx` of a `getelementptr` with source type `src` stop being an
index LangRef admits, or `none` if every index is one. The first index steps over `src`, each later
one into the current type (an array's or vector's element, a struct's field) (LangRef,
"getelementptr", Arguments: "The first index always indexes the pointer value given as the second
argument, the second index indexes a value of the type pointed to (not necessarily the value
directly pointed to, since the first index can be non-zero), etc. The first type indexed into must
be a pointer value, subsequent types can be arrays, vectors, and structs. Note that subsequent
types being indexed into can never be pointers"). At every struct step the index is an `i32`
constant ("When indexing into a (optionally packed) structure, only i32 integer constants are
allowed (when using a vector of indices they must all be the same i32 integer constant)"), written
at `i32` (`Value.intConst`: as a number or as `zeroinitializer`) or at a vector of `i32` with that
constant in every lane (`Value.splatConst`), from 0 to below both the field count and `2 ^ 32` (so
its value at `i32` is the field's number, with no truncation); otherwise the walk stops at the
struct. An index into a type that is no array, vector or struct (a scalar, a pointer or a vector's
element) stops the walk at that type; there is no step after a stop. -/
def gepStop (src : Ty) : List TValue → Option Ty
  | [] => none
  | _ :: idx => go src idx
where
  /-- The later indices `idx` into type `t`. -/
  go : Ty → List TValue → Option Ty
    | _, [] => none
    | .arr _ e, _ :: idx | .vec _ e, _ :: idx => go e idx
    | .struct fs, .mk t v :: idx =>
      match (match t with
        | .int 32 => v.intConst
        | .vec _ (.int 32) => v.splatConst
        | _ => none) with
      | some k => if 0 ≤ k && k.toNat < 2 ^ 32 then
          match fs[k.toNat]? with
          | some f => go f idx
          | none => some (.struct fs)
        else some (.struct fs)
      | none => some (.struct fs)
    | t, _ :: _ => some t

/-- The indices `idx` of a `getelementptr` with source type `src` are ones LangRef admits, as
`gepStop` walks them: every struct indexed by an `i32` constant below its field count (or a vector
of one such constant), and nothing indexed after the walk reaches a type that is no array, vector
or struct. The semantics' "index into a scalar type" (`Eval.gepSteps`) is therefore never reached
from an imported function. -/
def gepStructOk (src : Ty) (idx : List TValue) : Bool := (gepStop src idx).isNone

/-- Why the indices `idx` of a `getelementptr` with source type `src` are not ones LangRef admits,
where `gepStop` stops their walk, or `none`: at a struct, an index that is no `i32` constant below
its field count (or vector of one such constant); elsewhere, an index into a type that is no
array, vector or struct. The parser (`Parser.gepIdx`, the instruction and the constant expression)
and the constant check (`Value.constWhy`: metadata nodes, global initializers and operands, at
import and at the start) refuse such indices with these reasons. -/
def gepIdxWhy (src : Ty) (idx : List TValue) : Option String :=
  (gepStop src idx).map fun
    | .struct _ => "unsupported getelementptr struct index other than an i32 constant below the \
      struct's field count (or a vector of one such constant)"
    | _ => "getelementptr index into a type that is no array, vector or struct"

mutual
  /-- Every constant-expression `getelementptr` inside operand `v` passes `gepStructOk`. -/
  def Value.gepsOk : Value → Bool
    | .vec es | .arr es | .struct es => TValue.allGepsOk es
    | .splat e | .cast _ e _ => e.gepsOk
    | .gep _ src b idx => gepStructOk src idx && b.gepsOk && TValue.allGepsOk idx
    | .loc _ | .glob _ | .int _ | .float _ | .null | .undef | .poison | .zero => true

  /-- Every constant-expression `getelementptr` inside typed operand `v` passes
  `gepStructOk`. -/
  def TValue.gepsOk : TValue → Bool
    | .mk _ v => v.gepsOk

  /-- Every constant-expression `getelementptr` inside the operands `es` passes
  `gepStructOk`. -/
  def TValue.allGepsOk : List TValue → Bool
    | [] => true
    | e :: es => e.gepsOk && TValue.allGepsOk es
end

/-- Instruction `i` is no `getelementptr` or one whose indices pass `gepStructOk`. -/
def Inst.gepOk : Inst → Bool
  | .gep _ src _ idx => gepStructOk src idx
  | _ => true

/-- Every `getelementptr` of function `fn` passes `gepStructOk`: each instruction (`Inst.gepOk`)
and each constant expression inside an operand of an instruction or terminator
(`TValue.allGepsOk`). The importer refuses every other one (`Parser.gepIdx`), and the semantics
checks this of every function it runs (`Func.check`). -/
def Func.gepsOk (fn : Func) : Bool :=
  fn.blocks.toList.all fun b =>
    b.stmts.toList.all (fun st => st.inst.gepOk && TValue.allGepsOk st.inst.operands) &&
      TValue.allGepsOk b.term.operands

/-- The names of the fast-math flags `fm` sets, in LangRef's order ("Fast-Math Flags"): `nnan`,
`ninf`, `nsz`, `arcp`, `contract`, `afn`, `reassoc` (`fast` sets all seven). -/
def FastMath.names (fm : FastMath) : List String :=
  [(fm.nnan, "nnan"), (fm.ninf, "ninf"), (fm.nsz, "nsz"), (fm.arcp, "arcp"),
    (fm.contract, "contract"), (fm.afn, "afn"), (fm.reassoc, "reassoc")].filterMap
    fun (b, n) => if b then some n else none

mutual
  /-- Types `a` and `b` are one type, constructor by constructor, by structural recursion on `a`
  (the derived `BEq Ty` does not reduce in the kernel; `selectBad` compares two arms' types). -/
  def Ty.same : Ty → Ty → Bool
    | .void, .void | .label, .label | .metadata, .metadata => true
    | .int w, .int w' => w == w'
    | .fp t, .fp t' => t == t'
    | .ptr a, .ptr a' => a == a'
    | .vec n e, .vec n' e' | .arr n e, .arr n' e' => n == n' && e.same e'
    | .struct fs, .struct gs => Ty.sameAll fs gs
    | _, _ => false
  termination_by structural a => a

  /-- Lists of types `as` and `bs` are of one length and `Ty.same` at each position. -/
  def Ty.sameAll : List Ty → List Ty → Bool
    | [], [] => true
    | a :: as, b :: bs => a.same b && Ty.sameAll as bs
    | _, _ => false
  termination_by structural as => as
end

/-- Type `t` is a floating-point type in LangRef's sense for the fast-math flags of `phi`,
`select` and `call` ("Fast-Math Flags": "Floating-point scalar or vector types", "Array types
(nested to any depth) of floating-point scalar or vector types", "Homogeneous literal struct
types of floating-point scalar or vector types"): a floating-point scalar type or a vector of
one, an array whose element is no struct and is a type `Ty.floating` accepts (so arrays of
floating-point scalars or vectors nested to any depth), or a struct of one field or more, each
`Ty.same` as the first, which is a floating-point scalar type or a vector of one. The empty
struct, an array of structs and a struct of arrays are not one. Every struct type here is a
literal one: the parser reads no named and no packed struct type. -/
def Ty.floating : Ty → Bool
  | .fp _ | .vec _ (.fp _) => true
  | .arr _ e => e.floating && !(e matches .struct _)
  | .struct (f :: fs) => (f matches .fp _ | .vec _ (.fp _)) && fs.all (·.same f)
  | _ => false

/-- Why the fast-math flags `fm` cannot be on a `phi`, `select` or `call` (the word `w`) whose
result is of type `t`, or `none`: some flag is set and `t` is no floating-point type `Ty.floating`
accepts (LangRef, "'call' Instruction", Arguments: "Fast-math flags are only valid for calls that
return supported floating-point types", and so for "phis" and "selects"). The reason names each
flag (`FastMath.names`). The importer refuses such a call and such a `select` (`Inst.staticBad`,
`selectBad`), and so do the start of every function the semantics runs (`Func.check`, by
`Func.staticBad`) and the interpreter's call, by this one definition; the parser reads no flags
on a `phi`. -/
def FastMath.resultBad (fm : FastMath) (w : String) (t : Ty) : Option String :=
  if fm.names.isEmpty || t.floating then none
  else some s!"{w} with the fast-math flags {" ".intercalate fm.names} on a non-floating-point \
    result"

/-- The keyword of integer binary operator `b` and the poison-generating flags LangRef's syntax
admits on it, as the `IntFlags` with each such flag set: `nuw` and `nsw` on `add`, `sub`, `mul`
and `shl` (LangRef, "'add' Instruction", Syntax: "<result> = add nuw nsw <ty> <op1>, <op2>", and
so for `sub`, `mul` and `shl`); `exact` on `udiv`, `sdiv`, `lshr` and `ashr` ("<result> = udiv
exact <ty> <op1>, <op2>", and so for the others); `disjoint` on `or` ("'or' Instruction": "<result>
= or disjoint <ty> <op1>, <op2>"); none on `urem`, `srem`, `and` and `xor`, whose syntax has no
flag. -/
def BinOp.flags : BinOp → String × IntFlags
  | .add => ("add", { nuw := true, nsw := true })
  | .sub => ("sub", { nuw := true, nsw := true })
  | .mul => ("mul", { nuw := true, nsw := true })
  | .shl => ("shl", { nuw := true, nsw := true })
  | .udiv => ("udiv", { exact := true })
  | .sdiv => ("sdiv", { exact := true })
  | .lshr => ("lshr", { exact := true })
  | .ashr => ("ashr", { exact := true })
  | .or => ("or", { disjoint := true })
  | .urem => ("urem", {})
  | .srem => ("srem", {})
  | .and => ("and", {})
  | .xor => ("xor", {})

/-- The names of the flags `f` sets, in the order `nuw`, `nsw`, `exact`, `disjoint`. -/
def IntFlags.names (f : IntFlags) : List String :=
  [(f.nuw, "nuw"), (f.nsw, "nsw"), (f.exact, "exact"), (f.disjoint, "disjoint")].filterMap
    fun (b, n) => if b then some n else none

/-- Why integer binary operator `b` cannot carry the flags `f`, or `none`: a flag `f` sets that
`BinOp.flags` does not list for `b` (LangRef, each operator's "Syntax"; the parser reads the four
flags after every integer operator). The reason names the operator and each refused flag. -/
def BinOp.flagsBad (b : BinOp) (f : IntFlags) : Option String :=
  let (k, ok) := b.flags
  let bad := (f.names.filter fun n => !ok.names.contains n)
  if bad.isEmpty then none
  else some s!"{k} with the flags {" ".intercalate bad}, where LangRef's syntax of {k} admits \
    {if ok.names.isEmpty then "no flag" else " and ".intercalate ok.names}"

/-- Why a `select` with fast-math flags `fm`, condition type `ct` and arms written at types `t`
and `t'` is outside what this library runs, or `none` if it is inside. LangRef ("'select'
Instruction", Arguments and Semantics) requires two arms of one first-class type and a condition
`i1`, which selects a whole arm (a whole vector for vector arms), or `<n x i1>`, which selects
lane by lane between vectors of `n` lanes: here `Ty.same t t'`, `t` is not `void`, `label` or
`metadata`, and `ct` is `i1`, or `<n x i1>` with `t` of `n` lanes. LangRef admits fast-math flags
on a `select` with a floating-point result (`Ty.floating`: scalars and vectors, arrays of them
nested to any depth, homogeneous literal structs of them) and applies them to the result only:
here none, or `contract` alone on such a result (the value is the flagless one; the result's
`fmul contract` operands are its chosen arm's, `exec`); every other flag is refused, and the
reason names each refused one (`FastMath.names`). -/
def selectBad (fm : FastMath) (ct t t' : Ty) : Option String :=
  if !t.same t' then some "select with arms of different types"
  else if t matches .void | .label | .metadata then
    some "select of arms of a type that is not first-class"
  else if !(match ct, t with
      | .int 1, _ => true
      | .vec n (.int 1), .vec n' _ => n == n'
      | _, _ => false) then
    some "select whose condition is not i1, or <n x i1> with arms of n lanes"
  else match fm.resultBad "select" t with
    | some r => some s!"{r}: only contract, on a floating-point result, is admitted"
    | none =>
      let bad := fm.names.filter (· != "contract")
      if bad.isEmpty then none
      else some s!"select with the fast-math flags {" ".intercalate bad} on a floating-point \
        result: only contract, on a floating-point result, is admitted"

/-- Why a call of function `@g` with result type `ret` and arguments `args` is a call of
`llvm.vector.extract` (a name with the prefix `llvm.vector.extract.`, the intrinsic's names,
whatever the declaration's attributes) outside what LangRef admits, or `none` if it is inside or
a call of another function. LangRef ("'llvm.vector.extract' Intrinsic", Arguments) requires the
index to be a constant multiple of the result's length and the result's lanes from the index to
be lanes of the source: here a result `<n x _>` with `0 < n`, a source `<n' x _>` and an `i64`
index that is an integer constant `k` (`Value.intConst`) with `0 ≤ k`, `k` a multiple of `n` and
`k + n ≤ n'`. Read from the call's written types, which the importer requires to be the
declaration's (`Func.typeBad`, in `Module.check`); the semantics reads the declaration's
(`intrinsic`), and keeps its own checks of the index. -/
def extractBad (g : String) (ret : Ty) (args : List (TValue × List Attr)) : Option String :=
  if !"llvm.vector.extract.".toList.isPrefixOf g.toList then none
  else match ret, args with
    | .vec n _, [(.mk (.vec n' _) _, _), (.mk (.int 64) idx, _)] => match idx.intConst with
      | some k =>
        if 0 < n && 0 ≤ k && k.toNat % n == 0 && k.toNat + n ≤ n' then none
        else some s!"@{g} at index {k}, not a multiple of the result's {n} lanes with the \
          result inside the source's {n'} lanes"
      | none => some s!"@{g} at an index that is not an integer constant"
    | _, _ => some s!"@{g} not of a vector at an i64 index"

/-- Why the written operand type of instruction `i` is not of the class its opcode requires, or
`none`: an integer binary operator (`add`, `sub`, `mul`, the divisions and remainders, the shifts,
`and`, `or`, `xor`) of a type that is no integer or vector of integers (LangRef, "'add'
Instruction" and its siblings, Arguments: "The two arguments to the 'add' instruction must be
integer or vector of integer values"); a floating-point binary operator (`fadd`, `fsub`, `fmul`,
`fdiv`, `frem`) or `fneg` of a type that is no floating-point type or vector of one ("'fadd'
Instruction": "must be floating-point or vector of floating-point values"; "'fneg' Instruction":
"The argument to the 'fneg' instruction must be a floating-point or vector of floating-point
values"); an `icmp` of a type that is no integer, pointer, or vector of integers or of pointers
("'icmp' Instruction": "The remaining two arguments must be integer or pointer or integer vector
typed"; the vector of pointers is this library's reading, LLVM's verifier's, which admits a
pointer vector); an `fcmp` of a type that is no floating-point type or vector of one ("'fcmp'
Instruction": "Each of val1 and val2 arguments must be either a floating-point type or a vector of
floating-point type"). Every other instruction gives `none` here: a cast's classes are its own
rule (`castWhy`, MojoProof/LLVM/Import.lean), a `select`'s condition `selectBad`'s. -/
def Inst.classBad : Inst → Option String
  | .bin _ _ t _ _ => if t matches .int _ | .vec _ (.int _) then none
    else some "integer operation on operands that are no integer or vector of integers, where \
      LangRef (\"'add' Instruction\" and its siblings) says they \"must be integer or vector of \
      integer values\""
  | .fbin _ _ t _ _ | .fneg _ (.mk t _) => if t matches .fp _ | .vec _ (.fp _) then none
    else some "floating-point operation on operands that are no floating-point type or vector \
      of one, where LangRef (\"'fadd' Instruction\", \"'fneg' Instruction\" and the siblings) \
      says they \"must be floating-point or vector of floating-point values\""
  | .icmp _ t _ _ => if t matches .int _ | .ptr _ | .vec _ (.int _) | .vec _ (.ptr _) then none
    else some "icmp of operands that are no integer, pointer or vector of either, where LangRef \
      (\"'icmp' Instruction\") says \"The remaining two arguments must be integer or pointer or \
      integer vector typed\""
  | .fcmp _ _ t _ _ => if t matches .fp _ | .vec _ (.fp _) then none
    else some "fcmp of operands that are no floating-point type or vector of one, where LangRef \
      (\"'fcmp' Instruction\") says \"Each of val1 and val2 arguments must be either a \
      floating-point type or a vector of floating-point type\""
  | _ => none

/-- Whether type `t` is of the class LangRef requires of the operand of an `atomicrmw` of
operation `o` ("'atomicrmw' Instruction", Arguments): an integer or vector of integers for `add`,
`sub`, `and`, `nand`, `or`, `xor`, `max`, `min`, `umax` and `umin` ("this must be an integer type
or a fixed vector of integer type"), a floating-point type or vector of one for `fadd`, `fsub`,
`fmax` and `fmin` ("this must be a floating-point or fixed vector of floating-point type"), and an
integer, floating-point or pointer type or vector of one for `xchg` ("this must be an integer
type, a floating-point type, a pointer type, or a fixed vector of any of these types"). -/
def RmwOp.admits : RmwOp → Ty → Bool
  | .xchg, t => (t matches .int _ | .fp _ | .ptr _ | .vec _ (.int _) | .vec _ (.fp _)
      | .vec _ (.ptr _))
  | .fadd, t | .fsub, t | .fmax, t | .fmin, t => (t matches .fp _ | .vec _ (.fp _))
  | _, t => t matches .int _ | .vec _ (.int _)

/-- Whether the bit width of type `t`, the operand type of an `atomicrmw`, is a power of two of at
least 8 where the type alone fixes it (LangRef, "'atomicrmw' Instruction", Arguments: "For all of
these operations, the type of <value> must be a type whose bit width is a power of two greater
than or equal to eight"): an integer by its width, a floating-point type by its format's (16 for
`half` and `bfloat`, 32 for `float`, 64 for `double`: each passes), a vector of either by its lane
count times its element's width, a pointer of space `a` by `pw a`, its size in bits at the
module's data layout, and a vector of `n` of them by `n * pw a` (so `<2 x ptr>` is 128 bits and
passes at 64-bit pointers, and is 96 bits and refused at `p:48:64`). A type of another class gives
`true`: `RmwOp.admits` refuses it first. The importer gives `pw` from the layout it parses, the
`Program`'s; the start reads no layout and gives `pw` as 0, refusing every pointer operand
(`Func.rmwBad`). -/
def Ty.rmwWide (pw : Nat → Nat) (t : Ty) : Bool :=
  let ok := fun (b : Nat) => 8 ≤ b && b &&& (b - 1) == 0
  match t with
  | .int w => ok w
  | .vec n (.int w) => ok (n * w)
  | .vec n (.fp f) => ok (n * match f with | .half | .bfloat => 16 | .float => 32 | .double => 64)
  | .ptr a => ok (pw a)
  | .vec n (.ptr a) => ok (n * pw a)
  | _ => true

/-- Why an `atomicrmw` of function `fn` has an operand whose bit width is no power of two of at
least 8 (`Ty.rmwWide`, pointers of space `a` being `pw a` bits), or `none` (LangRef,
"'atomicrmw' Instruction", Arguments: "the type of <value> must be a type whose bit width is a
power of two greater than or equal to eight"). The importer (`Module.check`, `pw` the pointer
sizes of the layout it parses, the one the `Program` carries and execution reads) and the start
(`Func.check`, `pw` being 0: the start reads no layout, so every pointer or pointer-vector operand
is refused there, this library's restriction, as execution runs an `atomicrmw` of integers only,
`Stmt.checkAtomic`) refuse by this one definition. -/
def Func.rmwBad (pw : Nat → Nat) (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b => b.stmts.toList.findSome? fun s =>
    match s.inst with
    | .atomicrmw _ _ _ (.mk t _) _ _ _ => if t.rmwWide pw then none
      else some "atomicrmw of an operand whose bit width is no power of two of at least 8, \
        where LangRef (\"'atomicrmw' Instruction\") says \"the type of <value> must be a type \
        whose bit width is a power of two greater than or equal to eight\" (or of pointers, \
        where the check reads no layout: the start's)"
    | _ => none

/-- Whether `t` is a vector type whose element type is `e` (`Ty.same`): what LangRef requires of
an `insertelement`'s inserted value ("'insertelement' Instruction", Arguments: "The second operand
must be of the same type as the vector's element type"). -/
def Ty.eltIs (t e : Ty) : Bool :=
  match t with
  | .vec _ e' => e.same e'
  | _ => false

/-- Whether `t` is a vector type of `i32` elements, the type LangRef gives a `shufflevector`'s mask
("'shufflevector' Instruction", Arguments: "The third argument is a shuffle mask vector constant
whose element type is i32"). -/
def Ty.maskTy (t : Ty) : Bool := t matches .vec _ (.int 32)

/-- Why `mask`, the mask of a `shufflevector` whose two inputs have `n` lanes each, written at a
vector of `m` lanes, is no mask LangRef admits, or `none` (LangRef, "'shufflevector'
Instruction", Arguments: "The third argument is a shuffle mask vector constant whose element type
is i32. The mask vector elements must be constant integers or poison values"; Semantics:
"Non-negative elements in the mask represent an index into the concatenated pair of input
vectors", and the legacy `undef` element it still accepts). Admitted: `zeroinitializer`, `poison`
or `undef`; a vector constant of `m` elements, each `i32 k` with `0 ≤ k` below `2 * n` (the two
inputs; `k` written as a number or as `zeroinitializer`, `Value.intConst`: LangRef, "Complex
Constants", makes `zeroinitializer` the zero of its type), `i32 poison` or `i32 undef`; or a
`splat` of one such element (LangRef, "Complex Constants": `splat (i32 11)` is the vector whose
elements are all `i32 11`). Each element is read whole: one written at another type than `i32`,
a register, or a constant expression is refused, whatever it holds. Anything else is refused by
name: a local (a register or parameter, whose value is not a constant), another constant, a
vector constant of another number of elements than `m`, or an element out of range. The reason
names the mask by `pv` and an element by `pe` (the importer's printer with the function's names;
the start reads only whether there is a reason). -/
def Value.maskBad (pv : Value → String) (pe : TValue → String) (n m : Nat) (mask : Value) :
    Option String :=
  let elt : TValue → Option String
    | .mk (.int 32) .poison | .mk (.int 32) .undef => none
    | .mk t v => match t, v.intConst with
      | .int 32, some k => if 0 ≤ k && k < 2 * n then none
        else some s!"with the mask element {k}, no lane of the two inputs' {2 * n}"
      | _, _ => some s!"with the mask element {pe (.mk t v)}, no i32 constant, poison or undef"
  match mask with
  | .zero | .poison | .undef => none
  | .vec es => if es.length != m then
      some s!"with a mask of {es.length} elements written at a vector of {m} lanes"
    else es.findSome? elt
  | .splat e => elt e
  | .loc _ => some s!"with the mask {pv mask}, a register, no constant"
  | v => some s!"with the mask {pv v}, no vector of i32 constants, poison or undef"

/-- Whether `mask`, the mask of a `shufflevector` whose first input is written at type `ta`,
written at type `tm`, is one LangRef admits: `ta` a vector of `n` lanes, `tm` a vector of `m`
lanes of `i32` (`Ty.maskTy`), and `mask` one `Value.maskBad` admits at `n` and `m` (each element
an `i32` constant below `2 * n`, `poison` or `undef`, as many as `m`); the importer's rule
(`maskWhy`, MojoProof/LLVM/Import.lean) is the same `Value.maskBad`. -/
def Value.constMask (ta tm : Ty) (mask : Value) : Bool :=
  match ta, tm with
  | .vec n _, .vec m (.int 32) => (mask.maskBad (fun _ => "") (fun _ => "") n m).isNone
  | _, _ => false

/-- Why an operand of instruction `i` at a position whose class LangRef fixes is written at a type
of another class, or `none` (LangRef, each instruction's Syntax and Arguments): the address of a
`load`, a `store` (plain or atomic, by one rule) or an `atomicrmw` that is no pointer ("'load'
Instruction", Syntax: "load [volatile] <ty>, ptr <pointer>" and "load atomic [volatile] <ty>, ptr
<pointer>"; "'store' Instruction", Syntax: "store [volatile] <ty> <value>, ptr <pointer>" and
"store atomic [volatile] <ty> <value>, ptr <pointer>"; "'atomicrmw' Instruction": "The type of the
<pointer> operand must be a pointer to the type of <value>"); an `atomicrmw`'s operand of a class
its operation does not take (`RmwOp.admits`; its width, at the layout, is `Func.rmwBad`'s); an
`alloca`'s count that is no integer ("'alloca' Instruction": "If
“NumElements” is specified, it is the number of elements allocated"); a `getelementptr`'s base
that is no pointer or vector of pointers ("'getelementptr' Instruction": "The second argument is
always a pointer or a vector of pointers"), or an index that is no integer or vector of integers
("When indexing into a (optionally packed) structure, only i32 integer constants are allowed
... When indexing into an array, pointer or vector, integers of any width are allowed"); the
aggregate of an `extractvalue` or an `insertvalue` that is no struct or array ("The first operand
of an 'extractvalue' instruction is a value of struct or array type", and of an 'insertvalue'
the same); the vector of an `extractelement` or an `insertelement` that is no vector, or its
index that is no integer ("The first operand of an 'extractelement' instruction is a value of
vector type", "The index may be a variable of any integer type", and of an 'insertelement' the
same), and an `insertelement`'s inserted value not of the vector's element type (`Ty.eltIs`); a
`shufflevector`'s first two operands, either no vector or the two of different types ("The first
two operands of a 'shufflevector' instruction are vectors with the same type"), and its mask not
written at a vector of `i32` or no mask LangRef admits (`Value.constMask`: each element an `i32`
constant below twice the inputs' lane count, `poison` or `undef`, one per lane); and a `phi` of
type `void`,
`label` or `metadata` ("'phi' Instruction": "Only values of first class type may be used as the
value arguments to the PHI node", the three types `selectBad` reads as no first-class value).
A `select`'s condition and arms are `selectBad`'s; every other instruction gives `none` here (a
call's callee is a name or inline assembly, no typed operand). -/
def Inst.operandBad : Inst → Option String
  | .load _ _ (.mk p _) _ | .loadAtomic _ _ (.mk p _) _ _ _ => if p matches .ptr _ then none
    else some "load from an address that is no pointer, where LangRef's syntax of load reads \
      \"ptr <pointer>\""
  | .store _ _ (.mk p _) _ | .storeAtomic _ _ (.mk p _) _ _ _ => if p matches .ptr _ then none
    else some "store to an address that is no pointer, where LangRef's syntax of store reads \
      \"ptr <pointer>\""
  | .atomicrmw _ o (.mk p _) (.mk t _) _ _ _ => if !(p matches .ptr _) then
      some "atomicrmw on an address that is no pointer, where LangRef (\"'atomicrmw' \
        Instruction\") says \"The type of the <pointer> operand must be a pointer\""
    else if o.admits t then none
    else some "atomicrmw of an operand whose type its operation does not take, where LangRef \
      (\"'atomicrmw' Instruction\") gives each operation's types"
  | .alloca _ (some (.mk t _)) _ => if t matches .int _ then none
    else some "alloca with a count that is no integer, where LangRef (\"'alloca' Instruction\") \
      reads it as \"the number of elements allocated\""
  | .gep _ _ (.mk b _) ix =>
    if !(b matches .ptr _ | .vec _ (.ptr _)) then
      some "getelementptr of a base that is no pointer or vector of pointers, where LangRef \
        (\"'getelementptr' Instruction\") says \"The second argument is always a pointer or a \
        vector of pointers\""
    else if ix.all fun | .mk t _ => t matches .int _ | .vec _ (.int _) then none
    else some "getelementptr with an index that is no integer or vector of integers, where \
      LangRef (\"'getelementptr' Instruction\") admits integers"
  | .extractvalue (.mk t _) _ | .insertvalue (.mk t _) _ _ =>
    if t matches .struct _ | .arr _ _ then none
    else some "extractvalue or insertvalue of an aggregate that is no struct or array, where \
      LangRef (\"'extractvalue' Instruction\") says \"The first operand of an 'extractvalue' \
      instruction is a value of struct or array type\""
  | .extractelement (.mk t _) (.mk ti _) =>
    if !(t matches .vec _ _) then
      some "extractelement or insertelement of a value that is no vector, where LangRef \
        (\"'extractelement' Instruction\") says \"The first operand of an 'extractelement' \
        instruction is a value of vector type\""
    else if ti matches .int _ then none
    else some "extractelement or insertelement at an index that is no integer, where LangRef \
      (\"'extractelement' Instruction\") says \"The index may be a variable of any integer \
      type\""
  | .insertelement (.mk t _) (.mk te _) (.mk ti _) =>
    if !(t matches .vec _ _) then
      some "extractelement or insertelement of a value that is no vector, where LangRef \
        (\"'extractelement' Instruction\") says \"The first operand of an 'extractelement' \
        instruction is a value of vector type\""
    else if !(ti matches .int _) then
      some "extractelement or insertelement at an index that is no integer, where LangRef \
        (\"'extractelement' Instruction\") says \"The index may be a variable of any integer \
        type\""
    else if t.eltIs te then none
    else some "insertelement of a value of another type than the vector's elements, where \
      LangRef (\"'insertelement' Instruction\") says \"The second operand must be of the same \
      type as the vector's element type\""
  | .shufflevector (.mk a _) (.mk b _) (.mk tm mv) =>
    if !((a matches .vec _ _) && (b matches .vec _ _)) then
      some "shufflevector of an operand that is no vector, where LangRef (\"'shufflevector' \
        Instruction\") says \"The first two operands of a 'shufflevector' instruction are \
        vectors with the same type\""
    else if !b.same a then
      some "shufflevector of two vectors of different types, where LangRef (\"'shufflevector' \
        Instruction\") says \"The first two operands of a 'shufflevector' instruction are \
        vectors with the same type\""
    else if mv.constMask a tm then none
    else some "shufflevector with a mask that is no constant vector of i32 lanes of the two \
      inputs, poison or undef, one per lane of its type, where LangRef (\"'shufflevector' \
      Instruction\") says \"The third argument is a shuffle mask vector constant whose element \
      type is i32\""
  | .phi t _ => if t matches .void | .label | .metadata then
      some "phi of a type that is not first-class, where LangRef (\"'phi' Instruction\") says \
        \"Only values of first class type may be used as the value arguments to the PHI node\""
    else none
  | _ => none

/-- Why instruction `i` is outside what this library runs by its written types, flags and
constants alone, or `none`: first the class of its operand type by its opcode (`Inst.classBad`),
then the class of each operand at a position LangRef fixes (`Inst.operandBad`: an address, an
`atomicrmw`'s operand and its width, a count, a base, an index, an aggregate, a vector, an inserted
element, a `shufflevector`'s mask, a `phi`'s type), then an atomic load's or store's ordering
by `Ordering.accessBad`, an integer binary operator
by `BinOp.flagsBad` (a flag its syntax has no place for), a `select` by `selectBad` (its flags,
condition type and arm types), a call by `FastMath.resultBad` (fast-math flags on a result that is
no floating-point type, with LangRef's sentence) and then a direct one by `extractBad`; every other
instruction gives `none` (the parser
reads no flags on a cast, an `icmp` or a `phi`, and the `getelementptr` flags it reads,
`inbounds`, `nusw` and `nuw`, LangRef admits together: "The getelementptr instruction may have a
number of attributes that impose additional rules", and "If inbounds is present on a
getelementptr instruction, the nusw attribute will be automatically set as well"). -/
def Inst.staticBad (i : Inst) : Option String :=
  i.classBad.orElse fun _ => i.operandBad.orElse fun _ => match i with
  | .loadAtomic _ _ _ _ o _ => o.accessBad true
  | .storeAtomic _ _ _ _ o _ => o.accessBad false
  | .bin b f _ _ _ => b.flagsBad f
  | .select fm (.mk ct _) (.mk t _) (.mk t' _) => selectBad fm ct t t'
  | .call fm ret c args => ((fm.resultBad "call" ret).map fun r => s!"{r}, where LangRef \
      (\"'call' Instruction\") says \"Fast-math flags are only valid for calls that return \
      supported floating-point types\"").orElse fun _ => match c with
    | .fn g => extractBad g ret args
    | _ => none
  | _ => none

/-- Why terminator `tm` of a function of result type `r` is a `ret` LangRef does not allow
there, or `none` ("'ret' Instruction", Arguments: "A function is not well formed if it has a
non-void return type and contains a 'ret' instruction with no return value or a return value with
a type that does not match its type, or if it has a void return type and contains a 'ret'
instruction with a return value."): a `ret void` in a function whose result type is not `void`,
or a `ret` with a value in a function whose result type is `void`. A value's type against a
non-void result type is the importer's typing (`Func.typeBad`); every other terminator gives
`none`. -/
def Term.retBad (r : Ty) : Term → Option String
  | .ret none => if r matches .void then none
    else some "ret void in a function whose result type is not void"
  | .ret (some _) => if r matches .void then some "ret with a value in a void function" else none
  | _ => none

/-- Why terminator `tm`'s operand is written at a type of a class LangRef does not allow there,
or `none`: a `switch` on a type that is no integer ("'switch' Instruction", Arguments: "The
'switch' instruction uses three parameters: an integer comparison value 'value', a default
'label' destination, and an array of pairs of comparison value constants and 'label's"). The
parser reads a `br`'s condition at `i1` alone, and a `ret`'s value against the function's result
type is `Term.retBad`'s and the importer's typing's (`Func.typeBad`); every other terminator
gives `none`. -/
def Term.classBad : Term → Option String
  | .switch t .. => if t matches .int _ then none
    else some "switch on a value that is no integer, where LangRef (\"'switch' Instruction\") \
      says it takes \"an integer comparison value\""
  | _ => none

/-- The first reason a block of function `fn` gives, in block order, reachable or not: in a
block, the first reason `Inst.staticBad` gives one of its statements, then the reason
`Term.classBad` gives its terminator, then the one `Term.retBad` gives it at the function's result
type; `none` if no block gives one. The importer checks this of every function of the module,
called or not (`Module.check`, with the statement's or terminator's place), and the semantics of
every function it runs (`Func.check`, at a launch and at each call), so a function it runs has no
instruction whose operand type is not of its opcode's class (`Inst.classBad`) or whose operand at
a position LangRef fixes is of another class (`Inst.operandBad`), no `select` and no
`llvm.vector.extract` call that `selectBad` or `extractBad` refuses, no `switch` on a type that
is no integer, and no `ret` that `Term.retBad` refuses. -/
def Func.staticBad (fn : Func) : Option String :=
  fn.blocks.toList.findSome? fun b =>
    (b.stmts.toList.findSome? (·.inst.staticBad)).orElse fun _ =>
      b.term.classBad.orElse fun _ => b.term.retBad fn.ret

/-- Function `fn` uses local `r`: an operand of one of its instructions or terminators mentions
it. -/
def Func.uses (fn : Func) (r : Nat) : Bool :=
  fn.blocks.any fun b => b.stmts.any (TValue.anyMentions (· == r) ·.inst.operands) ||
    TValue.anyMentions (· == r) b.term.operands

/-- The natural number that the characters `cs` spell in decimal: `cs` is nonempty and every
character is one of `0`-`9`; otherwise `none`. LLVM's number syntax has no digit separator, so `_`
is refused (core's `String.toNat?` skips a `_` between two digits, and would read `i3_2` as
`i32`). The parser reads an integer type's width (`Parser.ty`) and a numbered local's, global's
or function's name (`Parser.define`, `Parser.defineGlob`), and the layout parser every number of
a `target datalayout` specification (`Sem.Layout.parse`), by this one reader, and the evaluator a
decimal float literal's digits (`Sem.floatLit`). Every function it calls is structural, so the
kernel reduces it; `Sem.digits_toList` proves it equal to `String.toNat?` on every string of the
characters `0`-`9`. -/
def _root_.MojoProof.Sem.digits (cs : List Char) : Option Nat :=
  if cs ≠ [] ∧ cs.all Char.isDigit then some (Nat.ofDigitChars 10 cs 0) else none

/-- Whether `a` is an address space LLVM admits: below 2^24 (LangRef, "Data Layout": "The value
of <as> must be in the range [1,2^24)", space 0 being the default one; LLVM's
`LLParser::parseOptionalAddrSpace` refuses an `addrspace(n)` that is no 24-bit integer). The
parser refuses a pointer type's and a global's `addrspace(n)` by it (`Parser.ty`,
`Parser.global`), the layout parser a layout's spaces (`Sem.Layout.whyBad`), and the importer and
the start a hand-built pointer type (`Ty.langBad`) and global (`Module.tyBad`). -/
def spaceOk (a : Nat) : Bool := a < 16777216

mutual
  /-- Type `t` is or holds, at any depth (a vector's element, an array's element, a struct's
  field), a type LangRef does not allow: a vector type `Ty.noLanes` refuses (LangRef, "Vector
  Type": "Vectors of size zero are not allowed"; the elements are integers, floating-point
  values or pointers), an array or a struct with an element or a field of type `void`, `label` or
  `metadata` (LangRef, "Array Type": "elementtype may be any type with a size"; "Structure Type":
  "The elements of a structure may be any type that has a size"; an aggregate element holding one
  is refused at its own depth), an integer type of no bits or of more than 2^23 bits (LangRef,
  "Integer Type": "Any bit width from 1 bit to 2^23 (about 8 million) can be specified"), a pointer
  type of an address space `spaceOk` refuses, a vector of 2^32 lanes or more or an array of 2^64
  elements or more (LLVM's `LLParser::parseArrayVectorType`: a vector's count is a 32-bit
  `unsigned`, "size too large for vector", and an array's a 64-bit one). The parser refuses each
  such type as it reads it; the importer and the start refuse a statement's written types
  (`Func.stmtTyBad`), a function's
  result and parameter types (`Attr.sigBad`) and a global's type (`Module.tyBad`) by this one
  definition. -/
  def Ty.langBad : Ty → Bool
    | .int w => w == 0 || 8388608 < w
    | .vec n t => n == 0 || 4294967296 ≤ n || !t.scalar || t.langBad
    | .arr n t => 18446744073709551616 ≤ n || t matches .void | .label | .metadata || t.langBad
    | .struct fs => fs.any (· matches .void | .label | .metadata) || Ty.anyLangBad fs
    | .ptr a => !spaceOk a
    | .fp _ | .void | .label | .metadata => false

  /-- One of the types `ts` is or holds a type LangRef does not allow (`Ty.langBad`). -/
  def Ty.anyLangBad : List Ty → Bool
    | [] => false
    | t :: ts => t.langBad || Ty.anyLangBad ts
end

/-- The `double` bits of the named special `.special neg nan` (`FloatLit.special`): infinity
`0x7FF0000000000000` or the preferred quiet NaN `0x7FF8000000000000`, with the sign bit for `-`
(LangRef, "Simple Constants", the legacy hexadecimal form of these `double` values). The
evaluator reads a special at type `t` as that `double` value converted to `t`, which is exact at
every float type: infinity is infinity and the preferred quiet NaN is the preferred quiet NaN in
each (`MojoProof.Sem.floatLit`). -/
def FloatLit.specialBits (neg nan : Bool) : Nat :=
  (if neg then 0x8000000000000000 else 0) + if nan then 0x7FF8000000000000 else 0x7FF0000000000000

/-- Float literal `lit` as the evaluator reads it: a named special (`FloatLit.special`) as the
legacy `0x` literal of its `double` bits (`FloatLit.specialBits`), any other literal as it is. The
spelling is kept in the syntax, so the printer writes `+inf` back, and the value is read by one
rule (`MojoProof.Sem.floatLit`). -/
def FloatLit.lowered : FloatLit → FloatLit
  | .special neg nan => .hex "" (FloatLit.specialBits neg nan)
  | lit => lit

/-- Whether float literal `lit` has the form of a value of float type `t` as LangRef's "Simple
Constants" writes one: a decimal literal with at least one digit before the point at any type
("The decimal point is required, as is one or more leading digits before the decimal point", so
the structured `FloatLit.dec false "" "5" 0`, which the printer would write as `.5e+00`, is
refused; a sign is optional, and the lexer reads `+1.0` as `1.0`); `0xH` digits at `half` and
`0xR` digits at
`bfloat`, of 16 bits ("half uses 0xH followed by 4 hexadecimal digits", "bfloat uses 0xR followed
by 4 hexadecimal digits"); plain `0x` digits, of 64 bits, at `float` and `double` ("float and
double use 0x followed by 16 hexadecimal digits representing the equivalent double value bitcast
to an integer type"), so `half 0x7FF0000000000000` and `bfloat 0xFFF8000000000000` are refused;
the named specials `+inf`, `-inf`, `+qnan`, `-qnan` (`FloatLit.special`) at every float type,
where LangRef gives them; `f0x` digits as many as `t`'s width divided by four, giving fewer bits
than the width ("The number must have exactly as many hexadecimal digits as is necessary for
the size of the floating-point number"). The prefixes `0xK`, `0xL` and `0xM` name `x86_fp80`,
`fp128` and
`ppc_fp128`, types the parser does not read, and fit none; `0xH` and `0xR` at plain `0x` are
refused too, a `half`'s bits at `float`. This is the form only: whether the value is one of `t`
(a decimal literal that neither overflows nor underflows at `t`, a `0x` literal exact at `t`:
"String conversions that underflow to 0 or overflow to infinity are not permitted") is the
evaluator's reading, `Sem.floatLit`, which the importer and the start read with this one
definition (`Sem.litOk`, by `Value.typeBad`). The lexer counts the digits of each prefix; the
parser refuses a literal of another form by this (`Parser.litFits`). -/
def FloatLit.fits (t : FloatTy) : FloatLit → Bool
  | .dec _ i _ _ => !i.toList.isEmpty
  | .hex "H" b => t matches .half && b < 65536
  | .hex "R" b => t matches .bfloat && b < 65536
  | .hex "" b => (t matches .float | .double) && b < 18446744073709551616
  | .hex _ _ => false
  | .special .. => true
  | .bits n b =>
    let w := match t with | .half | .bfloat => 16 | .float => 32 | .double => 64
    4 * n == w && b < 2 ^ w

end MojoProof.LLVM
