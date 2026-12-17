import MojoProof.Sem.Op

/-!
# Operands and value instructions

Evaluation of operands (registers, globals, constants and constant expressions) and the
instructions that compute a value without changing memory: `getelementptr`, the casts, `icmp`,
`fcmp`, `select` and the aggregate and vector instructions. Vector operations apply the scalar
ones of `MojoProof.Sem.Op` lane by lane; lane `i` gets the oracle number `ch i` of the step.

* `getelementptr` (`gep`): indices are sign-extended or truncated to the index width of the base's
  address space, which is its pointer size (`Layout.parse` refuses other layouts); the offset is
  the sum of index times allocation size (struct fields: the field offset), wrapped to the index
  width. Under `nusw` (implied by `inbounds`) the result is poison if a truncation changes an
  index's signed value, or a term, a partial sum or the address plus a partial sum leaves the
  signed (sums: unsigned address) range; under `nuw` if a truncation changes an index's unsigned
  value, or, with each index read as an unsigned number of the index width (a narrower index
  sign-extended first, so `-1` is `2 ^ width - 1`), a term, a partial sum or the address plus a
  partial sum reaches `2 ^ width` (so an index into a zero-sized type never makes it poison);
  under `inbounds` with a nonzero index, if the base offset or the offset after a partial sum lies
  outside `[0, size]` of the base's block (LangRef, "getelementptr": `trunc nsw`/`trunc nuw`,
  `mul nsw`/`mul nuw`, `add nsw`/`add nuw`). A base with no address (a pointer to no block, or
  into a block of another non-generic space: `Mem.addr`) needs none when there is no flag or every
  index is zero (LangRef: a GEP with all-zero indices is inbounds "even if the base pointer does
  not point to an allocated object"), and gives the same result as a base with one; with
  `inbounds`, a nonzero index and the base outside its block (a pointer to no block is outside
  any), poison; otherwise unsupported.
* A cast in a constant expression is one LangRef admits there (`CastOp.const`; LangRef, "Constant
  Expressions"); the others are unsupported. So evaluating an operand reads no oracle number.
* Pointer comparisons and `ptrtoint` read addresses (`Mem.addr`); `addrspacecast` keeps the block
  and offset, except that a cast of a null-based pointer is unsupported (LangRef does not fix its
  address). `fptoui`, `fptosi` and `inttoptr` are unsupported.
* A float literal is read as LangRef's "Simple Constants" says: a decimal literal is its exact
  rational value rounded once to the operand's type, to nearest with ties to even (FloatLib's
  `Model.ofRat`), and is refused if the rounding overflows to infinity or a nonzero value
  underflows to zero (`-0.0` is `-0`); a `0x` literal is the bits of a `double` and must convert
  exactly to the operand's type; `0xH` and `0xR` are the bits of a `half` and a `bfloat`. A
  decimal literal's digits are read by `digits` (MojoProof/LLVM/Syntax.lean, the parser's one
  decimal reader), a structural parse of the characters `0`-`9` (no `_`) that the kernel
  reduces, so `decide +kernel` can evaluate a decimal literal.

The module defines functions; it proves that `digits` reads every string of the characters
`0`-`9` as core's `String.toNat?` does (`digits_toList`), so `floatLit`'s decimal case on such
digits has the value of its `String.toNat?` reading (`floatLit_dec`); and, for every layout,
lane count `n`, lane width `w` and `n * w`-bit word, that `bitcast` to `<n x iw>` gives the
word's slices, low first (`castV_split`), and `bitcast` of them back gives the word
(`castV_join`; at `<2 x i32>` and `i64`, `castV_halves`). `fill`, the `poison` or `undef` value
of a type, is by structural recursion, so the kernel reduces it too; `fillAll_eq`: its struct
case is `fill` on each field.
-/

namespace MojoProof.Sem

open FloatLib.Floats.Formats.BinaryInterchange LLVM

/-- The element type of a vector type; any other type itself. -/
def _root_.MojoProof.LLVM.Ty.elt : Ty → Ty
  | .vec _ t => t
  | t => t

mutual
  /-- The value of type `t` all of whose scalars are `x` (`poison` or `undef`). By structural
  recursion on `t`, with `fillAll` on the fields of a struct, so the kernel evaluates it
  (well-founded recursion would not unfold under `decide +kernel`). -/
  def fill (x : Val) : Ty → Val
    | .vec n _ => .vec (List.replicate n x)
    | .arr n t => .agg (List.replicate n (fill x t))
    | .struct fs => .agg (fillAll x fs)
    | _ => x
  termination_by structural t => t

  /-- `fill x` at each of the types `fs`. By structural recursion on `fs`. -/
  def fillAll (x : Val) : List Ty → List Val
    | [] => []
    | t :: ts => fill x t :: fillAll x ts
  termination_by structural fs => fs
end

/-- `fillAll x` is `fill x` mapped over the types, for every value and list of types. -/
theorem fillAll_eq (x : Val) : ∀ fs : List Ty, fillAll x fs = fs.map (fill x)
  | [] => rfl
  | t :: ts => congrArg (fill x t :: ·) (fillAll_eq x ts)

mutual
  /-- No scalar of the value is `poison` or `undef` (LangRef's `noundef`). -/
  def Val.defined : Val → Bool
    | .poison | .undef => false
    | .vec xs | .agg xs => Val.allDefined xs
    | _ => true

  /-- No scalar of the values is `poison` or `undef`. -/
  def Val.allDefined : List Val → Bool
    | [] => true
    | x :: xs => x.defined && Val.allDefined xs
end

/-- Lane `i` of a vector; a scalar is its own lane. -/
def Val.lane (v : Val) (i : Nat) : Val :=
  match v with
  | .vec xs => xs.getD i .poison
  | v => v

/-- `f` on the lanes of a vector (with the lane number), on a scalar directly. -/
def lanes (f : Nat → Val → Except Fault Val) : Val → Except Fault Val
  | .vec xs => .vec <$> xs.zipIdx.mapM fun (x, i) => f i x
  | x => f 0 x

/-- `f` on the pairs of lanes of two vectors of one length, on scalars directly. -/
def lanes2 (f : Nat → Val → Val → Except Fault Val) : Val → Val → Except Fault Val
  | .vec xs, .vec ys =>
    if xs.length = ys.length then .vec <$> (xs.zip ys).zipIdx.mapM fun ((x, y), i) => f i x y
    else throw (.unsupported "vector operands of different lengths")
  | x, y => f 0 x y

/-- `f` on two scalars with LLVM's propagation: using `undef` is unsupported, and otherwise a
`poison` operand gives poison. -/
def strict2 (f : Val → Val → Except Fault Val) : Val → Val → Except Fault Val
  | .undef, _ | _, .undef => throw (.unsupported "use of undef")
  | .poison, _ | _, .poison => pure .poison
  | x, y => f x y

/-- `f` on the FloatLib values of two scalars of float type `t`, propagating as `strict2`. -/
def floats2 (t : FloatTy) (f : Model t.fmt → Model t.fmt → Val) : Val → Val → Except Fault Val :=
  strict2 fun x y => match x.float? t, y.float? t with
    | some a, some b => pure (f a b)
    | _, _ => throw (.unsupported "float operand of the wrong type")

/-- The value of float literal `lit` at float type `t`, as LLVM's assembler reads it (LangRef,
"Simple Constants"): a decimal literal `[-]i.f[e<exp>]` is the rational `i.f · 10 ^ exp` rounded
once to `t` (`near`: FloatLib's `Model.ofRat`, nearest with ties to even), and faults if the
rounding overflows to infinity or a nonzero literal underflows to zero; a `0x` literal (LLVM's
legacy form, sixteen hexadecimal digits) is the bits of a `double` and faults unless it converts
exactly to `t` (`exactIn`); `0xH` and `0xR` are the bits of a `half` and a `bfloat`; an `f0x`
literal is the bits of a value of `t` itself, and faults unless its digits are `t`'s width
divided by four; a named special (`+inf`, `-qnan`) is read as the `0x` literal of its `double`
bits (`FloatLit.lowered`), exact at every float type. -/
def floatLit (t : FloatTy) (lit : FloatLit) : Except Fault Val :=
  match lit.lowered with
  | .hex "H" b => if t = .half then pure (.bits 16 (BitVec.ofNat 16 b)) else wrong
  | .hex "R" b => if t = .bfloat then pure (.bits 16 (BitVec.ofNat 16 b)) else wrong
  | .hex "" b => exactIn (Model.ofNatBits b)
  | .bits n b =>
    if 4 * n = t.fmt.bitWidth then pure (.bits t.fmt.bitWidth (BitVec.ofNat _ b))
    else throw (.unsupported "f0x float literal with another width than its type")
  | .dec neg i f e =>
    match digits (i.toList ++ f.toList) with
    | some d => near neg ((d : Rat) * (10 : Rat) ^ (e - f.length))
    | none => throw (.unsupported "malformed float literal")
  | _ => wrong
where
  /-- The fault for a literal of another float type. -/
  wrong : Except Fault Val := throw (.unsupported "float literal of another type")
  /-- The binary64 value `x` at type `t` if converting it to `t` and back gives `x`'s bits, else
  a fault. -/
  exactIn (x : Model FloatFormat.binary64) : Except Fault Val :=
    let y := Model.cast .binary64 t.fmt x
    if (Model.cast t.fmt .binary64 y).toNatBits = x.toNatBits then pure (.ofFloat t y)
    else throw (.unsupported "float literal not exact in its type")
  /-- The rational `q` rounded once to `t` by FloatLib's `Model.ofRat t.fmt q` (to nearest, ties
  to even; FloatLib's `Model.toReal_ofRat_eq_roundAt` gives its real value when it is finite),
  then negated if `neg` (so `-0.0` is `-0`); a fault if the rounding is infinite (overflow) or
  `q` is nonzero and the rounding is zero (underflow). -/
  near (neg : Bool) (q : Rat) : Except Fault Val :=
    let x := Model.ofRat t.fmt q
    if x.isInfinite then throw (.unsupported "decimal float literal overflows its type")
    else if q ≠ 0 ∧ x.isZero then throw (.unsupported "decimal float literal underflows to zero")
    else pure (.ofFloat t (if neg then Model.neg x else x))

/-- Whether float literal `lit` is a value of float type `t` (LangRef, "Simple Constants"): it has
a form LangRef gives `t` (`FloatLit.fits`), and the evaluator reads a value of `t` from it
(`floatLit`, through FloatLib's conversions): a decimal literal that neither overflows nor
underflows at `t` ("String conversions that underflow to 0 or overflow to infinity are not
permitted"), and a legacy `0x` literal, "the equivalent double value bitcast to an integer type",
whose `double` value converts to `t` exactly, so `float 0x3FF0000000000001` and `float 1.0e100`
are refused and `half +inf`, `float 0x3FF0000000000000` and `double 1.0e100` pass. The importer
and the start refuse a literal at a float type by this one definition (`Value.typeBad`, through
`Func.typeBad`, `Func.constTypeBad` and `Module.mdBad`), so no literal the semantics runs faults
when it is evaluated. A decimal literal of value 0, or whose value `q` is in `t`'s normal range,
`2 ^ (1 - bias) ≤ q < 2 ^ bias` (`FloatFormat.exponentBias`, an IEEE format's largest exponent),
passes without the rounding: rounding is monotone, so `q` below `2 ^ bias`, itself finite at `t`,
rounds to a finite value, and `q` at least the smallest normal number rounds to a nonzero one.
That test is natural-number arithmetic, which `rfl` and `decide` evaluate, where FloatLib's
rounding of a rational is not; other literals are read by `floatLit`. -/
def litOk (t : FloatTy) (lit : FloatLit) : Bool :=
  let b := t.fmt.exponentBias
  -- a nonzero `d · 10 ^ (-m)` in `[2 ^ (1 - b), 2 ^ b)`
  let inRange := fun (d m : Nat) => d < 2 ^ b * 10 ^ m && 10 ^ m ≤ d * 2 ^ (b - 1)
  let normal := match lit with
    | .dec _ i f e => match digits (i.toList ++ f.toList), e with
      | some 0, _ => true
      | some d, .ofNat p =>
        if f.toList.length ≤ p then d * 10 ^ (p - f.toList.length) < 2 ^ b
        else inRange d (f.toList.length - p)
      | some d, .negSucc p => inRange d (f.toList.length + p + 1)
      | none, _ => false
    | _ => false
  lit.fits t && (normal || floatLit t lit matches .ok _)

/-- For every string `s` of the characters `0`-`9`, `digits` of its characters is core's
`String.toNat? s`: both are `none` on the empty string, and otherwise core reads the digits with
its `_` filter, which removes nothing (core's `String.isNat_of_isDigit` and
`String.toNat?_eq_some_ofDigitChars`). On strings with a `_` they differ: `digits` refuses
`1_000`, which core reads as 1000. -/
theorem digits_toList (s : String) (h : s.toList.all Char.isDigit) :
    digits s.toList = s.toNat? := by
  have hd : ∀ c ∈ s.toList, c.isDigit := by simpa using h
  by_cases he : s = ""
  · subst he
    rw [String.toNat?_eq_none (Bool.eq_false_iff.2 fun h' => (String.isNat_iff.1 h').1 rfl)]
    rfl
  · rw [String.toNat?_eq_some_ofDigitChars (String.isNat_of_isDigit he hd), digits,
      ite_eq_left ⟨fun h' => he (String.toList_eq_nil_iff.1 h'), h⟩]
    congr
    refine (List.filter_eq_self.2 fun c hc => ?_).symm
    have := hd c hc
    rw [bne_iff_ne]
    rintro rfl
    exact absurd this (by decide)

/-- For every float type, sign, exponent and digit strings `i` and `f` of the characters
`0`-`9`, `floatLit`'s decimal case is its reading with core's `String.toNat?` on the digits
before and after the point. -/
theorem floatLit_dec (t : FloatTy) (neg : Bool) (i f : String) (e : Int)
    (h : (i ++ f).toList.all Char.isDigit) :
    floatLit t (.dec neg i f e) = match (i ++ f).toNat? with
      | some d => floatLit.near t neg ((d : Rat) * (10 : Rat) ^ (e - f.length))
      | none => throw (.unsupported "malformed float literal") := by
  rw [← digits_toList _ h, String.toList_append]
  rfl

/-- The steps of the indices `is` of a GEP with source type `src`, each index given as its value
`i` at the index width and, for an `i32` index, its own value `n` (unsigned; `none` for another
width): each index with the byte offset it adds and whether it selects a struct field. The first
index steps over `src`, each later one into the current type: array and vector elements by `i`
times the allocation size, struct fields by field `n` at its offset, converted to the index width
by `cv` (LangRef, "getelementptr": "If the currently indexed type is a struct type, the struct
offset corresponding to the index is sign-extended or truncated to the pointer index type.
Otherwise, the index itself is sign-extended or truncated"). A struct index of another width
than `i32`, or not below the field count, is refused, never truncated (LangRef, "getelementptr",
Arguments: "When indexing into a (optionally packed) structure, only i32 integer constants are
allowed"); the importer, and `Func.check` for every function that runs, refuse one that is not
an `i32` constant below the field count or a vector of `i32` with one such constant in every lane
(`gepStructOk`, after LangRef's "when using a vector of indices they must all be the same i32
integer constant"), so in a run each struct index here is its field's number as written. A vector
index never reaches these steps: `gepPtr` refuses it as unsupported ("GEP index that is not an
integer scalar"), so a run of a struct step at such a vector faults with a pointer base, and with
a `poison` base gives a vector of poison pointers (`gep`). -/
def gepSteps (l : Layout) (cv : Int → Int) (src : Ty) :
    List (Int × Option Nat) → Except Fault (List (Int × Int × Bool))
  | [] => pure []
  | (i, _) :: is => do return (i, i * l.size src, false) :: (← into src is)
where
  /-- The steps of the later indices into type `t`: array and vector elements by allocation size,
  struct fields by field offset; a fault for a struct index out of range or not of type `i32`, or
  an index into a scalar type. -/
  into : Ty → List (Int × Option Nat) → Except Fault (List (Int × Int × Bool))
    | _, [] => pure []
    | .arr _ e, (i, _) :: is | .vec _ e, (i, _) :: is => do
      return (i, i * l.size e, false) :: (← into e is)
    | .struct fs, (_, some n) :: is =>
      if h : n < fs.length then do
        return (n, cv (l.fieldOffset 0 fs n), true) :: (← into (fs[n]'h) is)
      else throw (.unsupported "struct index out of range")
    | .struct _, (_, none) :: _ => throw (.unsupported "struct index not of type i32")
    | _, _ :: _ => throw (.unsupported "index into a scalar type")

/-- `getelementptr` with flags `fl` and source type `src` on pointer `p` of address space `a`, with
index values `idx` (scalars only). A struct index selects its field by its own value, and the
field's offset is converted to the index width (`gepSteps`); every other index is converted, and
`nusw` and `nuw` check that conversion (LangRef: "If the type of an index is larger than the
pointer index type, the truncation to the pointer index type preserves the signed value"), which
a struct index does not undergo. With every index's own value zero the result is `p` itself
(LangRef, "getelementptr": "a getelementptr with all-zero indices is always considered to be
inbounds, even if the base pointer does not point to an allocated object", and it adds no
offset), its offset as it is; otherwise the offset is `p`'s plus the indices', reduced into the
signed range of the index width (`Int.bmod`), the pointer arithmetic of LangRef at that width (a
struct index whose value the conversion would make 0, `i32 256` at an 8-bit index width, still
selects its field and adds its offset). The checks of `nusw` (and `inbounds`, which implies it)
and `nuw` that read no address are made whether `p` has an address or not, and give poison: a
conversion that loses its index's value, a product of an index and its type's size or a running
sum of the offsets outside the index width's signed (`nusw`) or unsigned (`nuw`) range. When `p`
has no address (`Mem.addr`), the checks that read one are not made: with no flag, or every index
zero, the result is the one a base with an address gets; with `inbounds`, a nonzero index and `p`
outside its block (a pointer to no block is outside any), poison; otherwise the address's fault,
which is unsupported. -/
def gepPtr (l : Layout) (m : Mem) (fl : GepFlags) (src : Ty) (a : Nat) (p : Ptr)
    (idx : List Val) : Except Fault Val := do
  let iw := (l.ptr a).1
  -- each index: its value at the index width and its own unsigned value, and whether the former
  -- is lossless in the signed and in the unsigned sense
  let some ix := idx.mapM (fun
      | .bits w b =>
        let i := if w ≤ iw then b.toInt else Int.bmod b.toInt (2 ^ iw)
        some (some ((i, if w = 32 then some b.toNat else none), i == b.toInt,
          decide (b.toNat < 2 ^ iw)))
      | .poison => some none
      | _ => none)
    | throw (.unsupported "GEP index that is not an integer scalar")
  let some ix := ix.mapM id | return .poison
  let steps ← gepSteps l (Int.bmod · (2 ^ iw)) src (ix.map (·.1))
  let terms := steps.map (·.2.1)
  let sums := (terms.scanl (· + ·) 0).tail
  let outside := match m.block p with
    | some b => (p.off :: sums.map (p.off + ·)).any fun o => o < 0 || o > b.size
    | none => true
  -- every index's own value is zero (a lossless conversion to 0)
  let zero := ix.all fun x => x.1.1 == 0 && x.2.1
  -- the result without the address's checks: `p` itself for all-zero indices
  let q : Val := if zero then .ptr p
    else .ptr ⟨p.block, Int.bmod (p.off + sums.getLastD 0) (2 ^ iw)⟩
  -- the converted indices (not a struct's) that lose their value
  let lossS := (ix.zip steps).any fun (x, st) => !st.2.2 && !x.2.1
  let lossU := (ix.zip steps).any fun (x, st) => !st.2.2 && !x.2.2
  -- the unsigned reading (`nuw`): each index's value at the index width as an unsigned number
  -- and each struct offset so converted (the steps succeed, as the signed ones do: a struct
  -- index selects the same field in both)
  let usteps : Except Fault (List (Int × Int × Bool)) :=
    gepSteps l (· % 2 ^ iw) src (ix.map fun x => (x.1.1 % 2 ^ iw, x.1.2))
  let uterms : List Int := match usteps with
    | .ok us => us.map (·.2.1)
    | .error _ => [2 ^ iw]
  let usums := (uterms.scanl (· + ·) 0).tail
  -- the checks that read no address: conversions, products and running sums of the offsets
  let badS₀ := lossS || (terms ++ sums).any (outS iw)
  let badU₀ := lossU || (uterms ++ usums).any (· ≥ 2 ^ iw)
  match m.addr l a p with
  | .error e =>
    -- the checks that read no address are made with or without an address
    if (fl.nusw || fl.inbounds) && badS₀ || fl.nuw && badU₀ then return .poison
    -- no address: without flags, or with every index zero, no check needs one (LangRef: a GEP
    -- with all-zero indices is inbounds "even if the base pointer does not point to an allocated
    -- object"); a nonzero `inbounds` step from outside a block is poison; else unsupported
    if !(fl.inbounds || fl.nusw || fl.nuw) || zero then
      return q
    if fl.inbounds && steps.any (·.1 != 0) && outside then return .poison
    throw e
  | .ok x =>
    let ad : Int := x
    let badS := badS₀ || sums.any fun s => ad + s < 0 || ad + s ≥ 2 ^ iw
    let badU := badU₀ || usums.any fun s => ad + s ≥ 2 ^ iw
    if (fl.nusw || fl.inbounds) && badS || fl.nuw && badU ||
        fl.inbounds && steps.any (·.1 != 0) && outside then
      return .poison
    return q

/-- `getelementptr` on a base value: a pointer by `gepPtr`; poison gives poison, and when an
index is a vector of `n` lanes a vector of `n` poison pointers (LangRef, "'getelementptr'
Instruction", "Vector of pointers": the result is then a vector of pointers, of the type
`Inst.resTy` gives it; the importer refuses vector arguments of different lane counts, `gepTy`).
A vector index with a pointer base is unsupported (`gepPtr`), and so is a vector base. The poison
base walks no types: an index after the walk reaches a type that is no array, vector or struct
(`getelementptr { i8 }, ptr poison, i32 0, <1 x i32> zeroinitializer, i32 0`, whose last index is
into the `i8`) would give a vector of one poison pointer here, a lane `insertelement` can
overwrite; such indices never reach a run, since the importer refuses them (`gepStop`, LangRef,
"getelementptr": subsequent types indexed into are arrays, vectors and structs) and `Func.check`
refuses a function with one (`Func.gepsOk`). -/
def gep (l : Layout) (m : Mem) (fl : GepFlags) (src : Ty) (a : Nat) (idx : List Val) :
    Val → Except Fault Val
  | .ptr p => gepPtr l m fl src a p idx
  | .poison => pure (match idx.find? (· matches .vec _) with
    | some (.vec xs) => .vec (List.replicate xs.length .poison)
    | _ => .poison)
  | .undef => throw (.unsupported "use of undef")
  | _ => throw (.unsupported "vector or non-pointer GEP base")

/-- Offset `o` is an address of block `b` that the semantics places: offset 0, the block's own
address (docs/TRUST.md T11 places each block, at its space's address and at a generic one), or an
offset of one of its bytes, `0 ≤ o < b.size`. One past the end of a nonempty block and every other
offset are not: the placement fixes no window for them. -/
def Block.within (b : Block) (o : Int) : Bool := o == 0 || 0 ≤ o && o < b.size

/-- The windows of address spaces `s` and `d` are disjoint: two different spaces among the global
(1), shared (3), constant (4) and local (5) ones. PTX ISA 9.5, section 6.4.1.1 (Generic
Addressing): "The state spaces .const, Kernel Function Parameters (.param), .local and .shared are
modeled as windows within the generic address space", "A generic address maps to global memory
unless it falls within the window for const, local, or shared memory", and "The Kernel Function
Parameters (.param) window is contained within the .global window", so the parameter space is
among none of the four. -/
def spacesApart (s d : Nat) : Bool := s != d && [1, 3, 4, 5].contains s && [1, 3, 4, 5].contains d

/-- `addrspacecast` to a pointer of address space `d` of pointer `p` (to a block other than 0) in
memory `m`, when `p` names a block `b` at an offset the semantics places (`Block.within`): the
pointer when `d` is the generic space 0 or `b`'s space; `poison` when the windows of `b`'s space
and `d` are disjoint (`spacesApart`); unsupported otherwise (a block of the generic space or of the
parameter space cast to another space). Unsupported too when `p` is at another offset of its block
or names no block. LangRef ("'addrspacecast .. to' Instruction", Semantics): "Which address space
casts are supported depends on the target. Unsupported address space casts return poison", and "if
the address space conversion produces a dereferenceable result then both result and operand refer
to the same memory location"; PTX ISA 9.5, section 9.7.10.23 (`cvta`, Description): "When
converting a generic address into a const, Kernel Function Parameters (.param), global, local, or
shared address, the resulting address is undefined in cases where the generic address does not
fall within the address window of the specified state space", and section 6.4.1.1 (Generic
Addressing) for the windows. A block's placed address is in the window of its own space, so a
cast to a space whose window is disjoint from it is the undefined address, `poison`. The semantics
does not place the generic space's blocks (an `alloca` of space 0, a kernel parameter's `byval`
copy) in any space's window, nor an address at another offset than `Block.within`'s, nor one of no
block, so it does not decide which window such an address is in: unsupported, this library's
restriction. The source space is read by `Mem.castFrom`, before this. These windows are PTX's: a
module whose triple is not NVPTX's is refused at import and at the start when it holds an
`addrspacecast` (`LLVM.Module.offTargetBad`), so this rule is applied to NVPTX modules only. -/
def Mem.castSpace (m : Mem) (d : Nat) (p : Ptr) : Except Fault Val :=
  match m.block p with
  | some b =>
    if b.within p.off then
      if d = 0 ∨ b.space = d then pure (.ptr p)
      else if spacesApart b.space d then pure .poison
      else throw (.unsupported s!"addrspacecast to space {d} of a pointer to a block of space \
        {b.space}, whose window the semantics does not separate from space {d}'s")
    else throw (.unsupported "addrspacecast of a pointer outside its block, an address the \
      semantics places in no window")
  | none => throw (.unsupported "addrspacecast of a pointer to no block")

/-- `addrspacecast` of pointer `p` (to a block other than 0) in memory `m`, written at a pointer
of address space `a`, to a pointer of address space `d`, decided first on the written pair: a
source `a` and a destination `d` that are two different named spaces (`a ≠ 0`, `d ≠ 0`, `a ≠ d`) is
unsupported, this library's restriction: LangRef ("'addrspacecast .. to' Instruction",
Semantics) says "Which address space casts are supported depends on the target", PTX's `cvta`
converts between the generic space and one named space only (PTX ISA 9.5, section 9.7.10.23,
Description: "Convert a const, Kernel Function Parameters (.param), global, local, or shared
address to a generic address, or vice-versa"), and the NVVM IR specification (section 12.2.2)
allows no cast between two named spaces; so an unsupported verdict claims nothing a target could
contradict. Then a named source `a ≠ 0` whose pointer names no block of space `a` (the type's
space and the block's disagree, so the window the address is in is not established: PTX ISA 9.5,
section 6.4.1.1, Generic Addressing) is unsupported. Otherwise (`a = 0`, or `d = 0`, or `a = d`)
the block and offset rules of `Mem.castSpace`. -/
def Mem.castFrom (m : Mem) (a d : Nat) (p : Ptr) : Except Fault Val :=
  if a ≠ 0 ∧ d ≠ 0 ∧ a ≠ d then throw (.unsupported s!"addrspacecast from space {a} to space \
    {d}, two named spaces (this library's restriction)")
  else if a ≠ 0 ∧ (m.block p).map Block.space ≠ some a then throw (.unsupported s!"addrspacecast \
    of a pointer written in space {a} that names no block of space {a}")
  else m.castSpace d p

/-- A cast `op` of `x` from type `s` to type `t`; lane `i` of a float cast gets oracle number
`ch i`. An `addrspacecast` from a pointer (or vector of pointers) of space `a` to one of space
`d` takes each pointer lane by `Mem.castFrom` (unsupported between two named spaces or from a
named space its block is not of; else `Mem.castSpace`: the pointer, `poison`, or unsupported, by
its block's space and its offset); a lane pointer of block 0 (null-based) is unsupported, `poison`
gives `poison`, and a cast from or to a type that is no pointer is ill-typed. -/
def castV (l : Layout) (m : Mem) (op : CastOp) (s : Ty) (x : Val) (t : Ty) (ch : Nat → Nat) :
    Except Fault Val :=
  match op, s.elt, t.elt with
  | .trunc, _, e | .zext, _, e | .sext, _, e => lanes (fun _ => intCast op (l.scalarBits e)) x
  | .zextNneg, _, e => lanes (fun _ v => intCast .zext (l.scalarBits e) v.nneg) x
  | .uitofpNneg, _, .fp b => lanes (fun _ v => intToFloat false b v.nneg) x
  | .fptrunc, .fp a, .fp b | .fpext, .fp a, .fp b => lanes (fun i v => floatCast a b v (ch i)) x
  | .sitofp, _, .fp b | .uitofp, _, .fp b => lanes (fun _ => intToFloat (op == .sitofp) b) x
  | .bitcast, _, _ => bitcast l s t x
  | .ptrtoint, .ptr a, e => lanes (fun _ v => match v with
      | .ptr p => do
        let w := l.scalarBits e
        return .bits w (BitVec.ofNat w (← m.addr l a p))
      | .poison => pure .poison
      | .undef => throw (.unsupported "use of undef")
      | _ => throw (.unsupported "ptrtoint of a non-pointer")) x
  | .addrspacecast, .ptr a, .ptr d => lanes (fun _ v => match v with
      | .ptr p =>
        if p.block = 0 then throw (.unsupported "addrspacecast of a null-based pointer")
        else m.castFrom a d p
      | .poison => pure .poison
      | .undef => throw (.unsupported "use of undef")
      | _ => throw (.unsupported "addrspacecast of a non-pointer")) x
  | _, _, _ => throw (.unsupported "cast (fptoui, fptosi, inttoptr, or ill-typed)")

/-- `Mem.castSpace` keeps pointer `p` to block `b` at an offset `Block.within` places when the
destination is the generic space or `b`'s space. -/
theorem Mem.castSpace_eq {m : Mem} {d : Nat} {p : Ptr} {b : Block} (hb : m.block p = some b)
    (hw : b.within p.off = true) (h : d = 0 ∨ b.space = d) : m.castSpace d p = .ok (.ptr p) := by
  simp only [Mem.castSpace, hb]
  rw [ite_eq_left hw, ite_eq_left h]
  rfl

/-- **`addrspacecast` keeps a pointer in its block's space and to the generic space**: for every
layout, memory `m`, source type `s` whose element type is `ptr addrspace(a)`, choices and pointer
`p` to a block `b` other than 0, at an offset `Block.within` places (offset 0, or one of `b`'s
bytes), when `a` is 0 or `b`'s space, the cast to `ptr addrspace(d)` gives `p` when `d` is 0 or
`b`'s space (`Mem.castFrom`, `Mem.castSpace_eq`). -/
theorem castV_cast_ptr {l : Layout} {m : Mem} {s : Ty} {a d : Nat} {p : Ptr} {ch : Nat → Nat}
    {b : Block} (h0 : p.block ≠ 0) (hb : m.block p = some b) (hw : b.within p.off = true)
    (h : d = 0 ∨ b.space = d) (hsrc : s.elt = .ptr a) (ha : a = 0 ∨ b.space = a) :
    castV l m .addrspacecast s (.ptr p) (.ptr d) ch = .ok (.ptr p) := by
  unfold castV
  rw [hsrc]
  show (if p.block = 0 then (throw (.unsupported "addrspacecast of a null-based pointer") :
    Except Fault Val) else m.castFrom a d p) = _
  rw [ite_eq_right h0]
  have h1 : ¬(a ≠ 0 ∧ d ≠ 0 ∧ a ≠ d) := by omega
  have h2 : ¬(a ≠ 0 ∧ (m.block p).map Block.space ≠ some a) := by
    rw [hb]; rcases ha with ha | ha
    · exact fun h => h.1 ha
    · exact fun h => h.2 (congrArg some ha)
  simp only [Mem.castFrom]
  rw [ite_eq_right h1, ite_eq_right h2]
  exact Mem.castSpace_eq hb hw h

/-- **`addrspacecast` keeps a pointer at offset 0 of a block of space `e`**: for every layout,
memory `m`, source type `s` whose element type is `ptr addrspace(a)`, choices and pointer `p` to
a block other than 0 at offset 0, whose block in `m` is of space `e`, when `a` is 0 or `e`, the
cast to `ptr addrspace(d)` gives `p` when `d` is 0 or `e` (`castV_cast_ptr` at offset 0). -/
theorem castV_cast_base {l : Layout} {m : Mem} {s : Ty} {a d e : Nat} {p : Ptr} {ch : Nat → Nat}
    (h0 : p.block ≠ 0) (hp : p.off = 0) (hs : (m.block p).map Block.space = some e)
    (h : d = 0 ∨ e = d) (hsrc : s.elt = .ptr a) (ha : a = 0 ∨ e = a) :
    castV l m .addrspacecast s (.ptr p) (.ptr d) ch = .ok (.ptr p) := by
  cases hb : m.block p with
  | none => rw [hb] at hs; cases hs
  | some b =>
    rw [hb] at hs
    obtain rfl : b.space = e := Option.some.inj hs
    exact castV_cast_ptr h0 hb (by simp [Block.within, hp]) h hsrc ha

/-- **The source space is read: `castV_cast_ptr`'s form before it was is false.** A pointer to a
block of the global space (1) at offset 0, written at `ptr addrspace(4)` (the constant space),
cast to `ptr addrspace(1)`: two different named spaces, unsupported, not the pointer. -/
example : ∃ (l : Layout) (m : Mem) (s : Ty) (d : Nat) (p : Ptr) (ch : Nat → Nat) (b : Block),
    p.block ≠ 0 ∧ m.block p = some b ∧ b.within p.off = true ∧ (d = 0 ∨ b.space = d) ∧
    castV l m .addrspacecast s (.ptr p) (.ptr d) ch ≠ .ok (.ptr p) := by
  let b : Block := ⟨1, 0, true, false, .all, fun _ => .undef, 0, 0⟩
  refine ⟨{}, { blocks := fun n => if n = 1 then some b else none }, .ptr 4, 1, ⟨1, 0⟩,
    fun _ => 0, b, by decide, rfl, rfl, .inr rfl, ?_⟩
  show (if (1 : Nat) = 0 then (throw (.unsupported "addrspacecast of a null-based pointer") :
    Except Fault Val) else Mem.castFrom { blocks := fun n => if n = 1 then some b else none } 4 1
      ⟨1, 0⟩) ≠ _
  rw [ite_eq_right (by decide)]
  simp only [Mem.castFrom]
  rw [ite_eq_left (by decide)]
  intro h
  cases h

/-- **`addrspacecast` of a null-based pointer is unsupported**: for every layout, memory, source
type `s` whose element type is a pointer type, space `d`, choices and pointer `p` to block 0, the
cast to `ptr addrspace(d)` faults. -/
theorem castV_cast_null {l : Layout} {m : Mem} {s : Ty} {a d : Nat} {p : Ptr} {ch : Nat → Nat}
    (h0 : p.block = 0) (hsrc : s.elt = .ptr a) : castV l m .addrspacecast s (.ptr p) (.ptr d) ch =
      .error (.unsupported "addrspacecast of a null-based pointer") := by
  unfold castV
  rw [hsrc]
  show (if p.block = 0 then (throw (.unsupported "addrspacecast of a null-based pointer") :
    Except Fault Val) else m.castFrom a d p) = _
  rw [ite_eq_left h0]
  rfl

/-- **`castV_cast_null`'s form before the source type was read is false**: written at `i64`, a
type that is no pointer, the cast of a null-based pointer is ill-typed, another fault. -/
example : castV {} {} .addrspacecast (.int 64) (.ptr ⟨0, 0⟩) (.ptr 1) (fun _ => 0) ≠
    .error (.unsupported "addrspacecast of a null-based pointer") := by
  show (throw (.unsupported "cast (fptoui, fptosi, inttoptr, or ill-typed)") : Except Fault Val) ≠ _
  intro h
  injection h with h
  injection h with h
  exact absurd h (by decide)

/-- **`bitcast` of a word to a vector gives its slices, low first**: for every layout `l`, memory
`m`, oracle numbers `ch`, lane count `n`, lane width `w` and `n * w`-bit word `x`, the `bitcast`
from `i(n * w)` to `<n x iw>` gives the vector whose lane `i` is bits `i * w` to `i * w + w - 1`
of `x` (`x.extractLsb' (i * w) w`). At `n = 2` and `w = 32`: `bitcast i64` to `<2 x i32>` gives
the low half, then the high half. -/
theorem castV_split (l : Layout) (m : Mem) (ch : Nat → Nat) {n w : Nat} (x : BitVec (n * w)) :
    castV l m .bitcast (.int (n * w)) (.bits (n * w) x) (.vec n (.int w)) ch =
      .ok (.vec ((List.range n).map fun i => .bits w (x.extractLsb' (i * w) w))) := by
  have hb : toBitList l (.int (n * w)) (.bits (n * w) x) =
      .ok ((List.range (n * w)).map fun i => some (x.getLsbD i)) := by
    show toBitList.scalarBitList (n * w) (.bits (n * w) x) = _
    simp [toBitList.scalarBitList]
    rfl
  show bitcast l (.int (n * w)) (.vec n (.int w)) (.bits (n * w) x) = _
  simp only [bitcast, hb, bind, Except.bind, List.length_map, List.length_range, Layout.scalarBits,
    ite_true, ofBitList]
  congr 2
  refine List.map_congr_left fun i hi => ?_
  rw [List.mem_range] at hi
  have hle : i * w + w ≤ n * w := by rw [← Nat.succ_mul]; exact Nat.mul_le_mul_right _ hi
  rw [← ofBitList.scalar_slice]
  congr 1
  refine List.ext_getElem (by simp; omega) fun j h1 h2 => ?_
  simp

/-- **`bitcast` of a word's slices back to a word gives the word**: for every layout `l`, memory
`m`, oracle numbers `ch`, lane count `n`, lane width `w` and `n * w`-bit word `x`, the `bitcast`
from `<n x iw>` to `i(n * w)` of the vector of `x`'s slices (`castV_split`'s value) is `x`; so
the round trip through the vector is the identity on every word. Every vector of `n` words of `w`
bits is the vector of slices of one word, so this is the `bitcast`'s value on every such
vector. -/
theorem castV_join (l : Layout) (m : Mem) (ch : Nat → Nat) {n w : Nat} (x : BitVec (n * w)) :
    castV l m .bitcast (.vec n (.int w))
      (.vec ((List.range n).map fun i => .bits w (x.extractLsb' (i * w) w))) (.int (n * w)) ch =
      .ok (.bits (n * w) x) := by
  have hf : ∀ k, ((List.range k).map fun i => (List.range w).map fun j =>
      some (x.getLsbD (i * w + j))).flatten =
      (List.range (k * w)).map fun i => some (x.getLsbD i) := by
    intro k
    induction k with
    | zero => simp
    | succ k ih =>
      rw [List.range_succ, List.map_append, List.flatten_append, ih, Nat.succ_mul, List.range_add,
        List.map_append]
      simp
  have hb : toBitList l (.vec n (.int w))
      (.vec ((List.range n).map fun i => .bits w (x.extractLsb' (i * w) w))) =
      .ok ((List.range (n * w)).map fun i => some (x.getLsbD i)) := by
    show (do
      let parts ← ((List.range n).map fun i => Val.bits w (x.extractLsb' (i * w) w)).mapM
        fun v => toBitList.scalarBitList w v
      return parts.flatten) = _
    rw [List.mapM_map]
    have hp : ∀ i, toBitList.scalarBitList w (.bits w (x.extractLsb' (i * w) w)) =
        pure ((List.range w).map fun j => some (x.getLsbD (i * w + j))) := fun i => by
      simp only [toBitList.scalarBitList, ite_true]
      congr 1
      refine List.map_congr_left fun j hj => ?_
      rw [List.mem_range] at hj
      simp [hj]
    simp only [Function.comp_def, hp, List.mapM_pure, pure_bind, hf]
    rfl
  have hs := ofBitList.scalar_slice (n * w) x 0
  simp only [Nat.zero_add, BitVec.extractLsb'_eq_self] at hs
  show bitcast l (.vec n (.int w)) (.int (n * w)) _ = _
  simp only [bitcast, hb, bind, Except.bind, List.length_map, List.length_range, Layout.scalarBits,
    ite_true]
  exact congrArg Except.ok hs

/-- **`bitcast <2 x i32>` to `i64` puts lane 0 low**: for every layout, memory, oracle numbers
and 32-bit words `a` and `b`, the `bitcast` of the vector `[a, b]` to `i64` is `b ++ a`, the word
with low half `a` and high half `b` (`castV_join` at `n = 2`, `w = 32`). -/
theorem castV_halves (l : Layout) (m : Mem) (ch : Nat → Nat) (a b : BitVec 32) :
    castV l m .bitcast (.vec 2 (.int 32)) (.vec [.bits 32 a, .bits 32 b]) (.int 64) ch =
      .ok (.bits 64 (b ++ a)) := by
  have e0 : (b ++ a).extractLsb' (0 * 32) 32 = a := BitVec.extractLsb'_append_eq_right
  have e1 : (b ++ a).extractLsb' (1 * 32) 32 = b := BitVec.extractLsb'_append_eq_left
  have := castV_join l m ch (n := 2) (w := 32) (b ++ a)
  rwa [show List.range 2 = [0, 1] from rfl, List.map_cons, List.map_cons, List.map_nil, e0,
    e1] at this

/-- `icmp p` on operands of type `t` (integers, or pointers compared by address). -/
def icmpV (l : Layout) (m : Mem) (p : ICmp) (t : Ty) : Val → Val → Except Fault Val :=
  lanes2 fun _ => strict2 fun x y => match x, y, t.elt with
    | .bits w a, .bits w' b, _ =>
      if h : w' = w then pure (.ofBool (p.holds a (b.cast h)))
      else throw (.unsupported "icmp operands of different widths")
    | .ptr u, .ptr v, .ptr a => do
      let w := (l.ptr a).1
      return .ofBool (p.holds (BitVec.ofNat w (← m.addr l a u)) (BitVec.ofNat w (← m.addr l a v)))
    | _, _, _ => throw (.unsupported "icmp of ill-typed operands")

/-- `fcmp p` with flags `fm` on operands of type `t`: FloatLib's IEEE comparison (`nnan` / `ninf`
with a NaN / infinite operand give poison; `FastMath.check` refuses the other flags but
`contract`). -/
def fcmpV (fm : FastMath) (p : FCmp) (t : Ty) (x y : Val) : Except Fault Val := do
  fm.check
  match t.elt with
  | .fp ft => lanes2 (fun _ => floats2 ft fun a b =>
    if fm.poisons [a, b] then .poison else .ofBool (p.holds (Model.compare a b))) x y
  | _ => throw (.unsupported "fcmp of non-float operands")

/-- `fneg` with flags `fm` of operands of type `t`: the sign flipped (FloatLib's `neg`), poison as
`withFlags` says. -/
def fnegV (fm : FastMath) (t : Ty) (x : Val) : Except Fault Val := do
  fm.check
  match t.elt with
  | .fp ft => lanes (fun _ x => match x with
    | .undef => throw (.unsupported "use of undef")
    | .poison => pure .poison
    | x => match x.float? ft with
      | some a => pure (match withFlags fm [a] (Model.neg a) with
        | some r => .ofFloat ft r
        | none => .poison)
      | none => throw (.unsupported "float operand of the wrong type")) x
  | _ => throw (.unsupported "fneg of a non-float operand")

/-- `select` of `a` and `b` (of type `t`) on condition `c`, lane by lane for a vector
condition; a poison condition gives poison. -/
def selectV (t : Ty) (c a b : Val) : Except Fault Val :=
  match c, a, b with
  | .vec cs, .vec xs, .vec ys =>
    if cs.length = xs.length ∧ xs.length = ys.length then
      .vec <$> (cs.zip (xs.zip ys)).mapM fun (c, a, b) => pick c a b t.elt
    else throw (.unsupported "select of vectors of different lengths")
  | c, a, b => pick c a b t
where
  /-- One lane of `select` at type `ty`: `a` if bit 0 of `c` is set, else `b`; poison for a poison
  condition; a fault for `undef` or a non-boolean. -/
  pick (c a b : Val) (ty : Ty) : Except Fault Val :=
    match c with
    | .bits _ x => pure (if x.getLsbD 0 then a else b)
    | .poison => pure (fill .poison ty)
    | .undef => throw (.unsupported "use of undef")
    | _ => throw (.unsupported "select on a non-boolean")

/-- `extractvalue` at indices `is`. -/
def extractV : Val → List Nat → Except Fault Val
  | v, [] => pure v
  | .agg xs, i :: is => match xs[i]? with
    | some x => extractV x is
    | none => throw (.unsupported "extractvalue index out of range")
  | _, _ :: _ => throw (.unsupported "extractvalue of a non-aggregate")

/-- `insertvalue` of `e` at indices `is`. -/
def insertV : Val → Val → List Nat → Except Fault Val
  | _, e, [] => pure e
  | .agg xs, e, i :: is => match xs[i]? with
    | some x => do return .agg (xs.set i (← insertV x e is))
    | none => throw (.unsupported "insertvalue index out of range")
  | _, _, _ :: _ => throw (.unsupported "insertvalue into a non-aggregate")

/-- `extractelement` of vector `v` (of type `t`) at `i`: poison if `i` is poison or out of
range. -/
def extractE (t : Ty) : Val → Val → Except Fault Val
  | .vec xs, .bits _ i => pure (xs[i.toNat]?.getD (fill .poison t.elt))
  | .vec _, .poison => pure (fill .poison t.elt)
  | _, _ => throw (.unsupported "extractelement of ill-typed operands")

/-- `insertelement` of `e` into vector `v` (of type `t`) at `i`: a poison vector if `i` is
poison or out of range. -/
def insertE (t : Ty) : Val → Val → Val → Except Fault Val
  | .vec xs, e, .bits _ i =>
    pure (if i.toNat < xs.length then .vec (xs.set i.toNat e) else fill .poison t)
  | .vec _, _, .poison => pure (fill .poison t)
  | _, _, _ => throw (.unsupported "insertelement of ill-typed operands")

/-- `shufflevector` of `a` and `b` (of type `t`) with mask `ms`: lane `j` is lane `ms[j]` of
`a` followed by `b`; a poison or `undef` mask element gives a poison lane (LangRef). The importer
and the start accept only a constant mask of `i32` elements, each below twice the lane count of
`a`, `poison` or `undef` (`Value.maskBad`, after LangRef's "shuffle mask vector constant whose
element type is i32"), so for an imported program every element names a lane; an element past
the lanes, of a `Program` built otherwise, gives a poison lane here, and an element of another
width than 32 is unsupported (no mask LangRef admits). -/
def shuffleV (t : Ty) : Val → Val → Val → Except Fault Val
  | .vec xs, .vec ys, .vec ms =>
    .vec <$> ms.mapM fun
      | .bits w k => if w = 32 then pure ((xs ++ ys)[k.toNat]?.getD (fill .poison t.elt))
        else throw (.unsupported "shufflevector mask element of a width other than 32")
      | .poison | .undef => pure (fill .poison t.elt)
      | _ => throw (.unsupported "shufflevector mask element")
  | _, _, _ => throw (.unsupported "shufflevector of ill-typed operands")

/-- What evaluating an operand reads: the layout, the memory (for addresses), the addresses of
the globals, the registers, and the step's oracle numbers. -/
structure Scope where
  /-- Builds a scope from its five fields. -/
  mk ::
  /-- The program's data layout. -/
  layout : Layout
  /-- The memory. -/
  mem : Mem
  /-- The pointer of each global, by name. -/
  globals : String → Option Ptr
  /-- The registers. -/
  regs : Nat → Option Val
  /-- The step's oracle numbers, read by float operations only (float casts included). -/
  ch : Nat → Nat

mutual
  /-- The value of operand `v` at type `t`. -/
  def evalV (s : Scope) (t : Ty) : Value → Except Fault Val
    | .loc n => match s.regs n with
      | some v => pure v
      | none => throw (.unsupported s!"local {n} has no value")
    | .glob n => match s.globals n with
      | some p => pure (.ptr p)
      | none => throw (.unsupported s!"global @{n} has no block")
    | .int i => match t with
      | .int w => pure (.bits w (BitVec.ofInt w i))
      | _ => throw (.unsupported "integer constant of a non-integer type")
    | .float lit => match t with
      | .fp ft => floatLit ft lit
      | _ => throw (.unsupported "float constant of a non-float type")
    | .null => pure (.ptr ⟨0, 0⟩)
    | .undef => pure (fill .undef t)
    | .poison => pure (fill .poison t)
    | .zero => match s.layout.zero t with
      | some v => pure v
      | none => throw (.unsupported "zeroinitializer of this type")
    | .vec es => .vec <$> evalTVs s es
    | .arr es | .struct es => .agg <$> evalTVs s es
    | .splat e => match t with
      | .vec n _ => do return .vec (List.replicate n (← evalTV s e))
      | _ => throw (.unsupported "splat of a non-vector type")
    | .gep fl src b idx => match b with
      | .mk (.ptr a) _ => do gep s.layout s.mem fl src a (← evalTVs s idx) (← evalTV s b)
      | _ => throw (.unsupported "GEP base of a non-pointer type")
    | .cast op v ty => match v with
      | .mk st _ =>
        if op.const then do castV s.layout s.mem op st (← evalTV s v) ty s.ch
        else throw (.unsupported "constant expression cast LangRef does not allow")

  /-- The value of a typed operand. -/
  def evalTV (s : Scope) : TValue → Except Fault Val
    | .mk t v => evalV s t v

  /-- The values of typed operands. -/
  def evalTVs (s : Scope) : List TValue → Except Fault (List Val)
    | [] => pure []
    | e :: es => do return (← evalTV s e) :: (← evalTVs s es)
end

end MojoProof.Sem
