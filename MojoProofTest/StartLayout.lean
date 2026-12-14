import MojoProofTest.StartDecls

/-!
# One layout, LangRef's layouts, float literals at their types, linkage keywords, and the types a
module carries

Tests by evaluation, at build time (`#guard`), of the importer's check (`importMsg`), of runs of
kernel text (`runText`, through the importer, the program edited before the start where named),
of the layout parser (`Layout.parse`) and of the start of hand-built functions and modules
(`checkMsg`, `globalMsg`):
* one layout: a program whose layout gives 48-bit pointers while its module's text gives 64-bit
  ones, with an `atomicrmw xchg` of `<2 x ptr>`, is refused at the start (`Func.rmwBad` at the
  start reads no layout; the importer's reads the `Program`'s); an `atomicrmw add` of an `i32`
  under that program layout starts and runs, storing 1;
* the layouts LangRef's "Data Layout" refuses (`Layout.whyBad`, `Layout.prefOk`):
  `e-p16777216:64:64`, `e-i8:16`, `e-p5:0:8-p6:0:8` and a preferred alignment below its ABI
  alignment are refused at import, each named; the corpus's NVPTX layout is accepted; a program
  whose layout has `i8` at 16-bit alignment is refused at the start (`sharedFits`), as is one
  whose stack is aligned to 24 bits, whose native widths hold 0, or whose mangling is `q`, each
  named and refused at its specification; a second preferred alignment is refused, named;
  `alignOk` agrees with its former test;
* float literals (`FloatLit.fits`, the lexer's digit counts): `half 0xH10000` is refused at import,
  and so is `float 0xH3C00`; an `f0x` literal of a `half`'s width at `float` is refused at the
  start, and at `half` it passes; `half 0xH3C00` is accepted;
* linkage keywords (`Parser.linkKwsBad`, `Module.declLinkBad`): `declare external external` and
  `internal hidden` are refused at import, and the hand-built `internal hidden` global at the
  start; `internal` alone passes both;
* the types a module carries (`Ty.langBad`, `Module.tyBad`, `Func.stmtTyBad`, `Attr.sigBad`): a
  hand-built `<0 x i32>` shared global, a hand-built `%1 = add i0 0, 0` and a hand-built `i0`
  parameter are refused at the start, each named; `<1 x i32>` and `add i1` pass;
* the integer lookup (`Layout.intAlign`, the default `Layout.ints`): `{ i8, i1 }` at `e-i2:16`
  has its `i1` at offset 2 and size 4, and at LangRef's defaults and the NVPTX layout offset 1 and
  size 2; at widths 1, 8, 16, 32, 64 and 128 both layouts give the alignments of their list with
  an `i1:8` entry added.
-/

namespace MojoProofTest.StartLayout

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartAttrs (checkMsg refuses kernI i32)
open MojoProofTest.CastSpace (spaceKernel faults)
open MojoProofTest.StartConsts (xchgText)
open MojoProofTest.StartDecls (importMsg)
open MojoProofTest.FootEdges (hasText)

/-- The layout `Layout.parse` gives `s`, LangRef's defaults if it refuses `s`. -/
def layoutOf (s : String) : Layout :=
  match Layout.parse s with
  | .ok l => l
  | .error _ => {}

/-- The layout `parse` reason of `s`: `"ok"` or its reason. -/
def layoutMsg (s : String) : String :=
  match Layout.parse s with
  | .ok _ => "ok"
  | .error e => e

/-- NVPTX's short-pointer data layout, `Target.nvptx`'s second: the one every corpus and Triton
file writes (MojoProofTest/Asm.lean checks the Triton files). -/
def nvptxLayout : String := Target.nvptx.layouts.getD 1 ""

/-- The start's check of `fn` against its own one-function module (`Program.ofFunc`) with the
globals `gs`: `"ok"` or the fault. -/
def globalMsg (gs : Array Global) (fn : Func := Func.ofTerm (.ret none)) : String :=
  match fn.check { (Program.ofFunc fn).module with globals := gs } with
  | .ok () => "ok"
  | .error f => SymLifetime.faultStr f

-- One layout: `<2 x ptr>` under a program layout of 48-bit pointers and a module of 64-bit ones
-- (at the base the start passed and the run reached the `xchg`): refused at the start.
#guard (faults "xchg of two pointers at a 48-bit program layout" "where the check reads no layout"
  (runText (xchgText 2) 1 (fun p => [p]) 1
    (edit := fun P => { P with layout := layoutOf "e-p:48:64" }))).isEmpty
#guard (checkWords "atomicrmw add of an i32 at a 48-bit program layout" [1] (runText (spaceKernel
    "  store i32 0, ptr addrspace(1) %0, align 4\n\
      %r = atomicrmw add ptr addrspace(1) %0, i32 1 seq_cst, align 4\n") 1 (fun p => [p]) 1
    (edit := fun P => { P with layout := layoutOf "e-p:48:64" }))).isEmpty

-- LangRef, "Data Layout": "The value of <as> must be in the range [1,2^24)"; "For i8, the <abi>
-- value must equal 8"; a pointer of no bits (this library's restriction: whole bytes); <pref>
-- "must be greater than or equal to <abi>". Each refused at import, named; the corpus's layout
-- and LangRef's defaults pass.
#guard hasText (importMsg ("target datalayout = \"e-p16777216:64:64\"\n" ++ spaceKernel ""))
  "address space not below 2^24"
#guard hasText (importMsg ("target datalayout = \"e-i8:16\"\n" ++ spaceKernel ""))
  "i8 alignment other than 8"
#guard hasText (importMsg ("target datalayout = \"e-p5:0:8-p6:0:8\"\n" ++ spaceKernel ""))
  "pointer size that is 0, not below 2^24 or no multiple of 8"
#guard hasText (layoutMsg "e-i32:32:16") "a preferred alignment below its ABI alignment"
#guard hasText (layoutMsg "e-i32:24") "no power of two times 8"
#guard layoutMsg nvptxLayout == "ok"
#guard importMsg (s!"target datalayout = \"{nvptxLayout}\"\n" ++ spaceKernel "") == "ok"
#guard (default : Layout).whyBad == none
-- A program whose layout `parse` would refuse, hand-built: refused at the start.
#guard (faults "i8 at 16-bit alignment in the program's layout" "i8 alignment other than 8"
  (runText (spaceKernel "") 1 (fun p => [p]) 1
    (edit := fun P => { P with layout := { P.layout with ints := [(8, 16)] } }))).isEmpty

-- LangRef, "Data Layout": `S<size>` "Specifies the natural alignment of the stack in bits" (an
-- alignment, or 0: unspecified); `n<size1>:<size2>...` "a set of native integer widths for the
-- target CPU in bits" (no range: LLVM's parser takes a width in [1,2^24), as every size);
-- `m:<mangling>` one of the styles e, l, m, o, x, w and a. The NVPTX layout with a stack aligned
-- to 24 bits, a native width 0 or the mangling `q`, hand-built: refused by the layout check and
-- at the start, each named; the text with that specification refused at it with the check's
-- reason, as `S0` and `m:` are by the parser's own; the stack 0, 8 and 32768, a native width
-- 2^24 - 1 and each style pass.
/-- `Target.nvptxLayout` with its stack aligned to 24 bits, no power of two times 8. -/
def stack24 : Layout := { Target.nvptxLayout with stack := 24 }
/-- `Target.nvptxLayout` with the native integer widths `[0]`. -/
def native0 : Layout := { Target.nvptxLayout with natives := [0] }
/-- `Target.nvptxLayout` with the mangling `q`, none of LangRef's styles. -/
def mangleQ : Layout := { Target.nvptxLayout with mangling := "q" }
#guard hasText (stack24.whyBad.getD "") "stack alignment other than 0 (unspecified)"
#guard hasText (native0.whyBad.getD "") "native integer width not in [1,2^24)"
#guard hasText (mangleQ.whyBad.getD "") "mangling style none of LangRef's"
#guard [stack24, native0, mangleQ].all fun l => !sharedFits l [] 0
#guard Target.nvptxLayout.whyBad == none && sharedFits Target.nvptxLayout [] 0
#guard [("S24", stack24), ("n0", native0), ("m:q", mangleQ)].all fun (s, l) =>
  some (layoutMsg ("e-" ++ s)) == l.whyBad.map (· ++ s!", in datalayout specification '{s}'")
#guard hasText (layoutMsg "e-S0") "a written datalayout stack alignment 0"
#guard layoutMsg "e-m:" == "unsupported datalayout specification 'm:'"
#guard [{ Target.nvptxLayout with natives := [16777215] }, { Target.nvptxLayout with stack := 8 },
  { Target.nvptxLayout with stack := 32768 }].all fun l => l.whyBad == none
#guard Layout.manglings.all fun m =>
  ({ Target.nvptxLayout with mangling := m } : Layout).whyBad == none
#guard [("stack 24", stack24, "stack alignment other than 0"),
  ("native width 0", native0, "native integer width"),
  ("mangling q", mangleQ, "mangling style")].all fun (n, l, why) =>
    (faults s!"{n} in the program's layout" why (runText (spaceKernel "") 1 (fun p => [p]) 1
      (edit := fun P => { P with layout := l }))).isEmpty

-- LangRef, "Data Layout": a specification's `<abi>` and optional `<pref>`; a second `<pref>`
-- in an `i`, `f`, `v` or `a` specification is refused, named.
#guard ["e-i32:32:32:32", "e-f32:32:32:32", "e-v64:64:64:64", "e-a:0:8:16"].all fun s =>
  hasText (layoutMsg s) "a second datalayout preferred alignment"

-- `Layout.alignOk`'s compared values give what its former test gave (`8 ≤ b && b < 65536 && b
-- &&& (b - 1) == 0`, MojoProof/Sem/Layout.lean at b0f9f7cf) at every width to 2^16 (above it the
-- former test's `b < 65536` refuses, and no compared value exceeds 32768); `prefOk`'s two `Nat`s
-- give what its former list `[q]` gave.
#guard (List.range 65537).all fun b =>
  Layout.alignOk b == (8 ≤ b && b < 65536 && b &&& (b - 1) == 0)
example (b q : Nat) :
    (match [q] with | [] => true | p :: _ => Layout.alignOk p && b ≤ p) = Layout.prefOk b q := rfl

-- LangRef, "Simple Constants": "half uses 0xH followed by 4 hexadecimal digits"; `0xH` is a
-- `half`'s; an `f0x` literal has "exactly as many hexadecimal digits as is necessary for the size
-- of the floating-point number".
#guard hasText (importMsg (spaceKernel "  store half 0xH10000, ptr addrspace(1) %0, align 2\n"))
  "hexadecimal float literal 0xH of 5 digits"
#guard hasText (importMsg (spaceKernel "  store float 0xH3C00, ptr addrspace(1) %0, align 4\n"))
  "no value of its type"
#guard importMsg (spaceKernel "  store half 0xH3C00, ptr addrspace(1) %0, align 2\n") == "ok"
#guard refuses (kernI i32 (.fbin .fadd {} (.fp .float) (.float (.bits 4 0x3c00))
  (.float (.bits 4 0x3c00)))) "which is no value of type float"
#guard checkMsg (kernI i32 (.fbin .fadd {} (.fp .half) (.float (.bits 4 0x3c00))
  (.float (.bits 4 0x3c00)))) == "ok"

-- LangRef, "Global Variables" and "Functions": one keyword of each kind, in order; "Visibility
-- Styles": "A symbol with internal or private linkage must have default visibility".
#guard hasText (importMsg ("declare external external i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  spaceKernel "")) "two of one kind or out of order"
#guard hasText (importMsg ("@g = internal hidden addrspace(3) global i32 undef, align 4\n" ++
  spaceKernel "")) "must have default visibility"
#guard importMsg ("@g = internal addrspace(3) global i32 undef, align 4\n" ++ spaceKernel "") ==
  "ok"
#guard hasText (globalMsg #[⟨"g", ["internal", "hidden"], 3, false, i32, some .undef, some 4⟩])
  "must have default visibility"
#guard globalMsg #[⟨"g", ["internal"], 3, false, i32, some .undef, some 4⟩] == "ok"

-- LangRef, "Vector Type": "Vectors of size zero are not allowed"; "Integer Type": "Any bit width
-- from 1 bit to 2^23 (about 8 million) can be specified". Refused at the start, each named.
#guard hasText (globalMsg #[⟨"g", ["internal"], 3, false, .vec 0 i32, some .undef, some 4⟩])
  "which is or holds a vector type"
#guard globalMsg #[⟨"g", ["internal"], 3, false, .vec 1 i32, some .undef, some 4⟩] == "ok"
#guard refuses (kernI i32 (.bin .add {} (.int 0) (.int 0) (.int 0)))
  "operand or result of type i0"
#guard refuses (kernI (.int 0) (.bin .add {} i32 (.int 0) (.int 0)))
  "or an integer type of no bits"
#guard checkMsg (kernI i32 (.bin .add {} (.int 1) (.int 0) (.int 0))) == "ok"

-- LangRef, "Data Layout": the default integer list has no `i1` entry ("i8:8:8", "i16:16:16",
-- "i32:32:32", "i64:32:64"), and a width with no entry takes "the smallest integer type that is
-- larger". So `{ i8, i1 }` at `e-i2:16` puts its `i1` at the 2-byte alignment of `i2:16`: offset
-- 2, size 4; at LangRef's defaults and the NVPTX layout `i1` takes `i8`'s: offset 1, size 2.
#guard (layoutOf "e-i2:16").fieldOffset 0 [.int 8, .int 1] 1 == 2
#guard (layoutOf "e-i2:16").size (.struct [.int 8, .int 1]) == 4
#guard (layoutOf "").fieldOffset 0 [.int 8, .int 1] 1 == 1
#guard (layoutOf "").size (.struct [.int 8, .int 1]) == 2
#guard (layoutOf nvptxLayout).fieldOffset 0 [.int 8, .int 1] 1 == 1
#guard (layoutOf nvptxLayout).size (.struct [.int 8, .int 1]) == 2
-- The lookups at widths 1, 8, 16, 32, 64 and 128 are those of the list with an `i1:8` entry,
-- at LangRef's defaults and at the NVPTX layout.
#guard [1, 8, 16, 32, 64, 128].map (default : Layout).intAlign == [8, 8, 16, 32, 32, 32]
#guard [1, 8, 16, 32, 64, 128].map (layoutOf nvptxLayout).intAlign == [8, 8, 16, 32, 64, 128]
#guard [{}, layoutOf nvptxLayout].all fun (l : Layout) => [1, 8, 16, 32, 64, 128].all fun w =>
  l.intAlign w == { l with ints := (1, 8) :: l.ints }.intAlign w

-- The old default (`Layout.ints` with a seeded `(1, 8)` entry, MojoProof/Sem/Layout.lean at
-- c0d39af3) and the new one give every width the same integer alignment (`Layout.intAlign`), so
-- the statements that read the default layout's `ints` (they moved in the statement dump) read
-- the same integer alignments: a width below 2 takes 8 in both, a wider one never meets `(1, 8)`.
example (w : Nat) : ({} : Layout).intAlign w =
    ({ ({} : Layout) with ints := (1, 8) :: ({} : Layout).ints } : Layout).intAlign w := by
  rcases Nat.lt_or_ge w 2 with h | h
  · obtain rfl | rfl : w = 0 ∨ w = 1 := by omega
    all_goals rfl
  · simp [Layout.intAlign, List.filter, show ¬ (1 ≥ w) by omega]

end MojoProofTest.StartLayout
