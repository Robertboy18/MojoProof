import MojoProof.Sem.Float

/-!
# Data layout

Sizes, alignments and field offsets of types under a module's `target datalayout` string, read as
LangRef's "Data Layout" section specifies (`Layout.parse` refuses the specifications it does not
implement): pointer specifications `p[n]:size:abi[:pref[:idx]]`, integer `iN:abi`, float `fN:abi` (at a floating-point type's size) and vector `vN:abi` alignments
(in bits) and the alloca address space `An`, over LangRef's defaults. It keeps the fields the
semantics does not read too (the preferred alignments, the pointers' index widths, `S`, `n`, `m`,
`a`'s preferred alignment, `G` and `ni`), for the layout check (`whyBad`) and the target check.
The semantics reads a pointer's offsets at its size (`ptr`); the importer refuses a module that
writes a pointer type of an address space whose index width is not its size, or which `ni` marks
(`LLVM.Module.spaceBad`). A type absent from the integer
specifications takes the alignment of the next larger listed integer (the largest if none is
larger); vectors and floats absent from theirs take natural alignment, the store size rounded up
to a power of two (LLVM's `DataLayout::getAlignment`, read as TRUST T8 records). Struct fields sit
at offsets rounded up to their alignments; a struct's size is rounded up to its alignment, the
largest of its fields'.

This module defines functions only; it proves nothing.
-/

namespace MojoProof.Sem

open LLVM

/-- A data layout, in bits: every field LangRef's "Data Layout" defines that `parse` does not fix
(those it refuses but at one value are listed there). The semantics reads the first five: per
address space the pointer size (also its index width) and ABI alignment; the ABI alignments of
integer, float and vector types by size; the address space of `alloca`. It reads none of the rest
(the preferred alignments, the aggregates' preferred alignment, the stack alignment, the native
integer widths, the mangling, the pointers' index widths, the unstable address spaces and the
globals' address space): the layout check reads them (`whyBad`) and the target check
compares them (`LLVM.Target.diff`), so a module is read only at a layout its code generator
writes. Each field's default is LangRef's. -/
structure Layout where
  /-- Builds a layout from its fields. -/
  mk ::
  /-- Per address space: the space, the pointer size and its ABI alignment. The semantics reads
  the size as the index width too; the importer refuses a pointer type of a space where they
  differ (`ptrIdxs`). -/
  ptrs : List (Nat × Nat × Nat) := [(0, 64, 64)]
  /-- The ABI alignment of integer types, by width. The default is LangRef's list ("Data
  Layout": `i8:8:8`, `i16:16:16`, `i32:32:32`, `i64:32:64`), which has no `i1` entry: `i1` takes
  the alignment of the next larger listed width (`intAlign`). -/
  ints : List (Nat × Nat) := [(8, 8), (16, 16), (32, 32), (64, 32)]
  /-- The ABI alignment of float types, by width. -/
  floats : List (Nat × Nat) := [(16, 16), (32, 32), (64, 64), (128, 128)]
  /-- The ABI alignment of vector types, by size. -/
  vecs : List (Nat × Nat) := [(64, 64), (128, 128)]
  /-- The address space of `alloca`. -/
  allocaSpace : Nat := 0
  /-- Per address space, the preferred alignment of its pointers (LangRef: `<pref>`, "a more
  optimal alignment that should be used when possible, primarily for alloca and the alignment of
  global variables"; an unlisted space takes space 0's, `ptrPref`). Not read by the semantics. -/
  ptrPrefs : List (Nat × Nat) := [(0, 64)]
  /-- The preferred alignment of integer types, by width, at the widths of `ints` (LangRef's
  defaults: `i64:32:64` prefers 64). Not read by the semantics. -/
  intPrefs : List (Nat × Nat) := [(8, 8), (16, 16), (32, 32), (64, 64)]
  /-- The preferred alignment of float types, by width, at the widths of `floats`. Not read by the
  semantics. -/
  floatPrefs : List (Nat × Nat) := [(16, 16), (32, 32), (64, 64), (128, 128)]
  /-- The preferred alignment of vector types, by size, at the sizes of `vecs`. Not read by the
  semantics. -/
  vecPrefs : List (Nat × Nat) := [(64, 64), (128, 128)]
  /-- The preferred alignment of aggregates (LangRef: `a:0:64`, "aggregates are 64-bit aligned";
  8, one byte, at `a:0`, whose omitted `<pref>` is its `<abi>` 0, "one byte alignment"). Not read
  by the semantics, which aligns an aggregate by its fields (`align`). -/
  aggPref : Nat := 64
  /-- The natural alignment of the stack (LangRef: `S<size>`): 0 when `S` is omitted, LangRef's
  default `S0` ("natural stack alignment is unspecified"); a written `S0` is refused (`parse`).
  Not read by the semantics, which places no `alloca` by it. -/
  stack : Nat := 0
  /-- The native integer widths (LangRef: `n<size1>:<size2>...`, "a set of native integer
  widths for the target CPU"; none by default), in the order read. Not read by the semantics. -/
  natives : List Nat := []
  /-- The mangling style (LangRef: `m:<mangling>`, one of `manglings`; `""`, no mangling, by
  default). Not read by the semantics, which never reads the assembler's names. -/
  mangling : String := ""
  /-- Per address space, the index width of its pointers (LangRef: `<idx>`, "the size of the
  index that used for address calculations such as getelementptr. It must be less than or equal
  to the pointer size. If not specified, the default index size is equal to the pointer size"), at
  the spaces of `ptrs`. Not read by the semantics: the importer refuses a pointer type of a space
  whose index width is not its size (`LLVM.Module.spaceBad`). -/
  ptrIdxs : List (Nat × Nat) := [(0, 64)]
  /-- The address spaces `ni:<as0>:<as1>...` marks unstable (LangRef: "This marks pointer types
  with the specified address spaces as unstable. The 0 address space cannot be specified as
  non-integral"), in the order read. Not read by the semantics: the importer refuses a pointer
  type of such a space (`LLVM.Module.spaceBad`). -/
  unstable : List Nat := []
  /-- The address space of globals (LangRef: `G<address space>`, "the address space to be used by
  default when creating global variables"; "variable declarations without an address space are
  always created in address space 0, this property only affects the default value to be used when
  creating globals without additional contextual information (e.g., in LLVM passes)"). Not read
  by the semantics: a global written without `addrspace` is in space 0. -/
  globalSpace : Nat := 0
  deriving Repr, Inhabited, BEq

namespace Layout

/-- `xs` with the entry for key `k` replaced by `(k, v)`. -/
def set {β : Type} (xs : List (Nat × β)) (k : Nat) (v : β) : List (Nat × β) :=
  (k, v) :: xs.filter (·.1 != k)

/-- Whether `b` is an alignment LangRef's "Data Layout" admits: "every alignment specification is
provided in bits and must be in the range [1,2^16). The value must be a power of two times the
width of a byte (i.e., align = 8 * 2^N)": one of the 13 values `8 * 2 ^ n`, `n < 13` (8 to 32768),
each compared, so that the elaborator's `rfl` decides it at a layout with free variables (it folds
no `&&&` of such a term, as at a program family's layout). -/
def alignOk (b : Nat) : Bool := (List.range 13).any (8 * 2 ^ · == b)

/-- The ABI alignment in bits of `iw`: its entry, else the next larger listed width's, else the
largest listed width's. -/
def intAlign (l : Layout) (w : Nat) : Nat :=
  let larger := l.ints.filter (·.1 ≥ w)
  let pick := fun (xs : List (Nat × Nat)) (better : Nat → Nat → Bool) =>
    xs.foldl (fun acc x => match acc with
      | none => some x
      | some y => if better x.1 y.1 then some x else some y) none
  match pick larger (· < ·), pick l.ints (· > ·) with
  | some (_, a), _ => a
  | none, some (_, a) => a
  | none, none => w

/-- Whether preferred alignment `p` after ABI alignment `abi` is one LangRef's "Data Layout"
admits: `alignOk`, and "greater than or equal to <abi>". `whyBad` reads it at each preferred
alignment of a layout. -/
def prefOk (abi p : Nat) : Bool := alignOk p && abi ≤ p

/-- The mangling styles LangRef's "Data Layout" lists for `m:<mangling>`: `e` (ELF), `l` (GOFF),
`m` (Mips), `o` (Mach-O), `x` (Windows x86 COFF), `w` (Windows COFF), `a` (XCOFF). -/
def manglings : List String := ["e", "l", "m", "o", "x", "w", "a"]

/-- Why layout `l` is not one LangRef's "Data Layout" admits, or `none`, the first in this order:
an address space of a pointer entry or of `alloca` that `spaceOk` refuses ("The value of <as>
must be in the range [1,2^24)", space 0 being the default one); a pointer size that is 0, not
below 2^24 or no multiple of 8 (LangRef: "All sizes are in bits"; LLVM's `DataLayout` parser,
`parsePointerSpec` by `parseSize`, refuses a pointer size of 0 or of 2^24 bits and up; this
library's restriction: a pointer is stored as whole bytes, `Layout.ptrBytes`); a size of `floats`
or `floatPrefs` not one of 16, 32, 64, 80 and 128, the sizes of LangRef's "Floating-Point Types"
(`half`, `bfloat`; `float`; `double`; `x86_fp80`; `fp128`, `ppc_fp128`), so `(24, 32)` is refused
and `(32, 32)` passes (LangRef, "Data Layout", of `f<size>`: "Only values of <size> that are
supported by the target will work"); a size of `ints`, `vecs`, `intPrefs` or `vecPrefs` not in
[1,2^24) ("The value of <size> must be in the range [1,2^24)"); no integer entry, or an effective
`i8` ABI alignment other than 8: the alignment the semantics looks up for `i8` (`intAlign`,
LangRef's rule: "If no match is found, and the type sought is an integer type, then the smallest
integer type that is larger than the bitwidth of the sought type is used"), so a layout whose only
integer entry is `i32:32` is refused ("For i8, the <abi> value must equal 8, that is, i8 must be
naturally aligned"; with no integer entry the lookup would give a width's own bits, no alignment
LangRef's defaults give); an ABI alignment `alignOk` refuses; a preferred table (`ptrPrefs`,
`intPrefs`, `floatPrefs`, `vecPrefs`) whose keys are not those of its ABI table (`ptrs`' spaces,
`ints`, `floats`, `vecs`), one way or the other, as `parse` sets both at each specification
(LangRef: each specification gives a type's `<abi>` and its `<pref>`, which "If omitted [...] will
be equal to <abi>"); a preferred alignment, of an entry against its ABI table's entry at that key
(the first) or `aggPref` against 0, that `prefOk` refuses (LangRef: <pref> "must be greater than or
equal to <abi>"); a `stack` other than 0 that `alignOk` refuses (LangRef: `S<size>` "Specifies the
natural alignment of the stack in bits", and "S0 - natural stack alignment is unspecified", what
an omitted `S` gives); a native width of `natives` not in [1,2^24) (LangRef: `n<size1>:...` "a set
of native integer widths for the target CPU in bits", with no range; LLVM's `DataLayout` parser,
by `parseSize`, refuses a width of 0 or of 2^24 bits and up, as every size); a `mangling` neither
`""` (an omitted `m`) nor one of `manglings`; an index width table whose spaces are not those of
`ptrs`, one way or the other (`parse` sets both at each pointer specification), or an index width
of 0 or above its pointer size (LangRef: `<idx>` "must be less than or equal to the pointer size";
LLVM's parser refuses a width of 0); an unstable space or a globals' space that `spaceOk` refuses,
or an unstable space 0 (LangRef: "The 0 address space cannot be specified as non-integral").
With an integer entry
every integer lookup gives an entry's alignment, which the `alignOk` test checks, and float and
vector lookups give an entry's or a power of two bytes (`align`). Every field of `Layout` is read;
what the record cannot show, a written `S0` or `m:` (the record's 0 and `""` are an omitted `S` and
`m`), `parse` refuses itself. `parse` refuses a text whose layout this refuses, after each
specification it reads, and the start refuses a program whose layout it refuses (`sharedFits`), so
the importer and the start read one predicate. -/
def whyBad (l : Layout) : Option String :=
  let size := fun (w : Nat) => 1 ≤ w && w < 16777216
  let keys := fun (xs : List (Nat × Nat)) => xs.map (·.1)
  -- each ABI table, pointers by space, with its preferred table
  let tabs : List (List (Nat × Nat) × List (Nat × Nat)) :=
    [(l.ptrs.map fun (a, _, b) => (a, b), l.ptrPrefs), (l.ints, l.intPrefs),
     (l.floats, l.floatPrefs), (l.vecs, l.vecPrefs)]
  if !(spaceOk l.allocaSpace && l.ptrs.all fun (a, _, _) => spaceOk a) then
    some "a datalayout address space not below 2^24, where LangRef (\"Data Layout\") says \
      \"The value of <as> must be in the range [1,2^24)\""
  else if !l.ptrs.all fun (_, sz, _) => size sz && sz % 8 == 0 then
    some "a datalayout pointer size that is 0, not below 2^24 or no multiple of 8 bits (LLVM's \
      DataLayout parser takes a nonzero size below 2^24; this library stores a pointer as whole \
      bytes)"
  else if !(l.floats ++ l.floatPrefs).all fun (w, _) => [16, 32, 64, 80, 128].contains w then
    some "a datalayout float size that is no floating-point type's (16, 32, 64, 80 or 128 bits), \
      where LangRef (\"Data Layout\") says of f<size> \"Only values of <size> that are supported \
      by the target will work\" and its floating-point types are half and bfloat (16 bits), float \
      (32), double (64), x86_fp80 (80), fp128 and ppc_fp128 (128)"
  else if !((l.ints ++ l.vecs ++ l.intPrefs ++ l.vecPrefs).all fun (w, _) => size w) then
    some "a datalayout type size not in [1,2^24), where LangRef (\"Data Layout\") says \"The \
      value of <size> must be in the range [1,2^24)\""
  else if l.ints.isEmpty || l.intAlign 8 != 8 then
    some "a datalayout i8 alignment other than 8 (the alignment the integer lookup gives i8, or \
      no integer entry), where LangRef (\"Data Layout\") says \"For i8, the <abi> value must \
      equal 8, that is, i8 must be naturally aligned\""
  else if !((l.ptrs.map (·.2.2)) ++ (l.ints ++ l.floats ++ l.vecs).map (·.2)).all alignOk then
    some "a datalayout alignment that is no power of two times 8 in [8,2^16), where LangRef \
      (\"Data Layout\") says every alignment \"must be in the range [1,2^16). The value must be \
      a power of two times the width of a byte\""
  else if !tabs.all fun (a, p) => (keys a).all (keys p).contains && (keys p).all (keys a).contains
  then
    some "a datalayout preferred alignment table whose types are not its ABI table's, where \
      LangRef (\"Data Layout\") gives each specification a type's <abi> and its <pref>, which \
      \"If omitted [...] will be equal to <abi>\""
  else if !((0, l.aggPref) :: tabs.flatMap fun (a, p) =>
      p.map fun (k, q) => (((a.find? (·.1 == k)).map (·.2)).getD 0, q)).all fun (b, q) =>
        prefOk b q then
    some "a preferred alignment below its ABI alignment or no power of two times 8 in [8,2^16), \
      where LangRef (\"Data Layout\") says <pref> \"must be greater than or equal to <abi>\""
  else if !(l.stack == 0 || alignOk l.stack) then
    some "a datalayout stack alignment other than 0 (unspecified) that is no power of two times 8 \
      in [8,2^16), where LangRef (\"Data Layout\") says S<size> \"Specifies the natural alignment \
      of the stack in bits\" and every alignment \"must be in the range [1,2^16). The value must \
      be a power of two times the width of a byte\""
  else if !l.natives.all size then
    some "a datalayout native integer width not in [1,2^24), where LangRef (\"Data Layout\") \
      gives n<size1>:<size2>... \"a set of native integer widths for the target CPU in bits\" \
      with no range, and LLVM's DataLayout parser refuses a width of 0 or of 2^24 bits and up, as \
      every size"
  else if !(l.mangling == "" || manglings.contains l.mangling) then
    some "a datalayout mangling style none of LangRef's (\"Data Layout\": m:<mangling> \
      \"specifies that llvm names are mangled in the output\", by the style options e, l, m, o, \
      x, w and a)"
  else if !((keys l.ptrIdxs).all (l.ptrs.map (·.1)).contains &&
      (l.ptrs.map (·.1)).all (keys l.ptrIdxs).contains) then
    some "a datalayout index width table whose address spaces are not its pointers', where \
      LangRef (\"Data Layout\") gives each pointer specification a size and an <idx>, which \
      \"If not specified, the default index size is equal to the pointer size\""
  else if !l.ptrIdxs.all fun (a, i) => 1 ≤ i && l.ptrs.any fun (b, sz, _) => a == b && i ≤ sz then
    some "a datalayout index width of 0 or above its pointer size, where LangRef (\"Data \
      Layout\") says of <idx> \"It must be less than or equal to the pointer size\" (LLVM's \
      DataLayout parser refuses a width of 0)"
  else if !(l.unstable.all fun a => a != 0 && spaceOk a) || !spaceOk l.globalSpace then
    some "a datalayout unstable address space 0 or not below 2^24, or a globals' address space \
      not below 2^24, where LangRef (\"Data Layout\") says \"The 0 address space cannot be \
      specified as non-integral\" and \"The value of <as> must be in the range [1,2^24)\""
  else none

/-- The layout a `target datalayout` string describes (LangRef's defaults for the rest), or the
first specification the semantics does not implement, or the first rule of LangRef's it breaks.
An empty string is LangRef's defaults; an empty specification inside a nonempty string (`e--i32:32`,
`e-`) is refused (LangRef: "Each specification starts with a letter"). Each specification is
checked as it is read, before a later one replaces its entry: its numbers
are decimal digits (`digits`, no sign and no `_`), and after each one the whole layout so far is
checked (`whyBad`, which refuses a preferred alignment `prefOk` refuses), so `e-i8:16-i8:8` is
refused at its `i8:16` and `f24:32:16` at its size, `whyBad`'s first failing test. A repeated
valid entry is read as LangRef's defaults are, the later replacing the earlier ("LLVM starts
with a default set of specifications which are then (possibly) overridden by the specifications
in the datalayout keyword"); native widths are appended to those read before, in the order
written (this library's policy, which `LLVM.Target.diff` reads: LangRef calls them a set). Read,
every field kept: `e`; `p[n]:size:abi[:pref[:idx]]` (`n` omitted for space 0: a written `p0` is
refused, LangRef: "The address space, <as>, is optional, and if not
specified, denotes the default address space 0. The value of <as> must be in the range
[1,2^24)"), `i`, `f` (at a floating-point type's size only, `whyBad`'s rule) and `v` with their ABI
and preferred alignments (an omitted `<pref>` is the `<abi>`, LangRef: "If omitted, the preceding :
should also be omitted and <pref> will be equal to <abi>"; a second `<pref>` is refused, named);
`A`; `S<size>` (a written `S0` is refused, the stack's 0 being the unspecified alignment an omitted
`S` gives); `n<size>:...`; `m:<mangling>` (a written `m:` is refused, the mangling's `""` being an
omitted `m`); `a:0[:<pref>]` (aggregate ABI alignment zero); each value `whyBad`'s rule.
A pointer's `<idx>` is kept (`ptrIdxs`, the size when omitted), and so are `ni:<as>:...`
(`unstable`, appended in the order written; an empty list is refused) and `G<as>` (`globalSpace`,
which places no global: LangRef, "variable declarations without an address space are always
created in address space 0"); the importer refuses a pointer type of a space whose index width
is not its size or which `ni` marks (`LLVM.Module.spaceBad`). Read at its one admitted value, the
default: `P0`.
Refused (this library's restrictions where LangRef allows them): big-endian `E`; pointer flags or
names (`p<flags>`, `p(<name>)`); an aggregate ABI alignment other than 0; a program address space
other than 0; function pointer alignment `F`; element-aligned vectors `ve`; anything else. -/
def parse (s : String) : Except String Layout := do
  let mut l : Layout := {}
  let num := fun (r : String) => digits r.toList
  for spec in s.splitOn "-" do
    let bad := s!"unsupported datalayout specification '{spec}'"
    let extra := s!"a second datalayout preferred alignment, where LangRef (\"Data Layout\") \
      gives a specification one <abi> and an optional <pref>, in datalayout specification '{spec}'"
    let raw := (String.ofList (spec.toList.drop 1)).splitOn ":"
    if spec.isEmpty && !s.isEmpty then
      throw "an empty datalayout specification, where LangRef (\"Data Layout\") says \"Each \
        specification starts with a letter\""
    if spec.isEmpty || spec == "e" then continue
    match spec.toList.headD ' ', raw.mapM num, raw with
    | 'p', _, a :: rest =>
      if !a.isEmpty && num a == some 0 then
        throw s!"a written datalayout address space 0, where LangRef (\"Data Layout\") says \
          \"The address space, <as>, is optional, and if not specified, denotes the default \
          address space 0. The value of <as> must be in the range [1,2^24)\", in datalayout \
          specification '{spec}'"
      let space := if a.isEmpty then some 0 else num a
      match space, rest.mapM num with
      | some a, some (sz :: abi :: more) =>
        unless more.length ≤ 2 do throw bad
        l := { l with ptrs := set l.ptrs a (sz, abi),
                      ptrPrefs := set l.ptrPrefs a (more.headD abi),
                      ptrIdxs := set l.ptrIdxs a (more.getD 1 sz) }
      | _, _ => throw bad
    | 'i', some (w :: abi :: more), _ =>
      unless more.length ≤ 1 do throw extra
      l := { l with ints := set l.ints w abi, intPrefs := set l.intPrefs w (more.headD abi) }
    | 'f', some (w :: abi :: more), _ =>
      unless more.length ≤ 1 do throw extra
      l := { l with floats := set l.floats w abi,
                    floatPrefs := set l.floatPrefs w (more.headD abi) }
    | 'v', some (w :: abi :: more), _ =>
      unless more.length ≤ 1 do throw extra
      l := { l with vecs := set l.vecs w abi, vecPrefs := set l.vecPrefs w (more.headD abi) }
    | 'A', some [a], _ => l := { l with allocaSpace := a }
    | 'S', some [a], _ =>
      if a == 0 then
        throw s!"a written datalayout stack alignment 0, where LangRef (\"Data Layout\") says of \
          S<size> \"If omitted, the natural stack alignment defaults to 'unspecified'\" (LLVM's \
          parser refuses a written zero alignment), in datalayout specification '{spec}'"
      l := { l with stack := a }
    | 'n', some ws, _ => l := { l with natives := l.natives ++ ws }
    | 'P', some [0], _ => pure ()
    | 'G', some [a], _ => l := { l with globalSpace := a }
    | 'n', _, "i" :: as =>
      match as.mapM num with
      | some (a :: more) => l := { l with unstable := l.unstable ++ a :: more }
      | _ => throw bad
    | 'm', _, ["", c] =>
      if c.isEmpty then throw bad
      l := { l with mangling := c }
    | 'a', _, "" :: "0" :: more =>
      match more.mapM num with
      | some ps =>
        unless more.length ≤ 1 do throw extra
        l := { l with aggPref := ps.headD 8 }
      | none => throw bad
    | _, _, _ => throw bad
    if let some r := l.whyBad then throw s!"{r}, in datalayout specification '{spec}'"
  match l.whyBad with
  | some r => throw r
  | none => return l

/-- Pointer size and ABI alignment of address space `a` (unlisted spaces use space 0's). -/
def ptr (l : Layout) (a : Nat) : Nat × Nat :=
  match l.ptrs.find? (·.1 == a), l.ptrs.find? (·.1 == 0) with
  | some (_, s), _ => s
  | none, some (_, s) => s
  | none, none => (64, 64)

/-- The preferred alignment of address space `a`'s pointers (unlisted spaces use space 0's, as
`ptr` does). Read only by the target check. -/
def ptrPref (l : Layout) (a : Nat) : Nat :=
  ((l.ptrPrefs.find? (·.1 == a)).orElse fun _ => l.ptrPrefs.find? (·.1 == 0)).map (·.2) |>.getD 64

/-- The index width of address space `a`'s pointers (unlisted spaces use space 0's, as `ptr`
does). Not read by the semantics: the importer reads it (`LLVM.Module.spaceBad`) and so does the
target check. -/
def ptrIdx (l : Layout) (a : Nat) : Nat :=
  ((l.ptrIdxs.find? (·.1 == a)).orElse fun _ => l.ptrIdxs.find? (·.1 == 0)).map (·.2) |>.getD 64

/-- Why a pointer of address space `a` is one the semantics does not read faithfully at layout
`l`, or `none`: its index width (`ptrIdx`) is not its size (`ptr`), where the semantics computes
its offsets at its size (LangRef, "Data Layout": `<idx>` "is the size of the index that used for
address calculations such as getelementptr", and "The index size also specifies the width of
addresses in this address space"); or `l` marks the space unstable (`ni`; LangRef,
"Non-Integral Pointer Types": their representation may change in a target-specific way, so a
`ptrtoint` or an integer read of their bytes is not the address the semantics gives). The
reason is a phrase after the pointer type. -/
def spaceWhy (l : Layout) (a : Nat) : Option String :=
  if l.unstable.contains a then
    some s!"of address space {a}, which the data layout marks non-integral (ni:), where LangRef \
      (\"Non-Integral Pointer Types\") lets the representation of such pointers change in a \
      target-specific way and this library reads every pointer as its address"
  else if l.ptrIdx a != (l.ptr a).1 then
    some s!"of address space {a}, whose index width {l.ptrIdx a} is not its size \
      {(l.ptr a).1} in the data layout, where LangRef (\"Data Layout\") says the index size \
      \"also specifies the width of addresses in this address space\" and this library \
      computes a pointer's offsets at its size"
  else none

/-- `n` rounded up to a multiple of `a` (unchanged for `a = 0`). -/
def roundUp (n a : Nat) : Nat := if a = 0 then n else (n + a - 1) / a * a

/-- The size in bits of a scalar type (integers, floats, pointers); `0` for other types. -/
def scalarBits (l : Layout) : Ty → Nat
  | .int w => w
  | .fp t => t.fmt.bitWidth
  | .ptr a => (l.ptr a).1
  | _ => 0

mutual
  /-- The ABI alignment of a type, in bytes (at least 1). -/
  def align (l : Layout) : Ty → Nat
    | .int w => max 1 (l.intAlign w / 8)
    | .fp t =>
      match l.floats.find? (·.1 == t.fmt.bitWidth) with
      | some (_, a) => max 1 (a / 8)
      | none => (t.fmt.bitWidth / 8).nextPowerOfTwo
    | .ptr a => max 1 ((l.ptr a).2 / 8)
    | .vec n t =>
      match l.vecs.find? (·.1 == n * l.scalarBits t) with
      | some (_, a) => max 1 (a / 8)
      | none => ((n * l.scalarBits t + 7) / 8).nextPowerOfTwo
    | .arr _ t => l.align t
    | .struct fs => l.alignAll fs
    | _ => 1

  /-- The largest alignment of a list of types (1 for none). -/
  def alignAll (l : Layout) : List Ty → Nat
    | [] => 1
    | t :: ts => max (l.align t) (l.alignAll ts)
end

/-- The store size of a scalar or vector type in bytes: its bits rounded up to bytes. -/
def storeSize (l : Layout) : Ty → Nat
  | .vec n t => (n * l.scalarBits t + 7) / 8
  | t => (l.scalarBits t + 7) / 8

mutual
  /-- The allocation size of a type in bytes: the distance between consecutive array elements. -/
  def size (l : Layout) : Ty → Nat
    | .arr n t => n * l.size t
    | .struct fs => roundUp (l.fieldsEnd 0 fs) (l.alignAll fs)
    | .void | .label | .metadata => 0
    | t => roundUp (l.storeSize t) (l.align t)

  /-- The end offset of fields `fs` laid out from offset `off`. -/
  def fieldsEnd (l : Layout) (off : Nat) : List Ty → Nat
    | [] => off
    | t :: ts => l.fieldsEnd (roundUp off (l.align t) + l.size t) ts
end

mutual
  /-- Type `t` has no padding in layout `l`: every bit of every byte of its allocation size is a
  bit of its values, so a value of `t` determines all its bytes. Integers whose width is a
  multiple of 8, floating-point types and pointers, each with its store size its allocation size;
  vectors whose elements' bits together are a multiple of 8, with their store size their
  allocation size; arrays of no element or of elements with none; structs whose fields have none
  and lie back to back up to the struct's allocation size; and the types of no value (`void`,
  `label`, `metadata`), which have no byte. An integer whose width is not a multiple of 8 has
  padding bits in its last byte (LangRef, "'load' Instruction": a load of a non-byte-sized scalar
  reads the next larger multiple of the byte size and makes the byte's value bits poison if a
  padding bit is nonzero). A vector's elements are packed without padding (LangRef, "Vector
  Type", "Memory Layout": as a bitcast to an integer of all their bits), so `<8 x i1>` fills its
  byte; a vector whose bits are not a multiple of 8, `<3 x i1>`, has padding, at a position
  LangRef leaves unspecified. A `byval` copy of a value of a type with padding would lose padding
  bits the caller's copy holds (`launchArgs`). -/
  def dense (l : Layout) : Ty → Bool
    | .int w => w % 8 == 0 && l.storeSize (.int w) == l.size (.int w)
    | .vec n t => n * l.scalarBits t % 8 == 0 && l.storeSize (.vec n t) == l.size (.vec n t)
    | .arr n t => n == 0 || l.dense t
    | .struct fs => l.denseFrom 0 fs && l.fieldsEnd 0 fs == l.size (.struct fs)
    | .void | .label | .metadata => true
    | t => l.storeSize t == l.size t

  /-- Fields `fs` laid out from offset `off` have no padding: each starts where the one before
  ends (its alignment adds nothing) and has none. -/
  def denseFrom (l : Layout) (off : Nat) : List Ty → Bool
    | [] => true
    | t :: ts => roundUp off (l.align t) == off && l.dense t && l.denseFrom (off + l.size t) ts
end

/-- The offset of field `i` of fields `fs` laid out from offset `off`. -/
def fieldOffset (l : Layout) (off : Nat) : List Ty → Nat → Nat
  | [], _ => off
  | t :: _, 0 => roundUp off (l.align t)
  | t :: ts, i + 1 => l.fieldOffset (roundUp off (l.align t) + l.size t) ts i

end Layout

end MojoProof.Sem
