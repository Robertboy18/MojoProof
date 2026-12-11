import MojoProof.Sem.Spec
import MojoProof.Sym.OblLemmas
import MojoProofTest.Close
import MojoProofTest.SymLifetime

/-!
# The start's attribute checks on hand-built kernels

A kernel built by hand, not by the importer, reaches the start's check (`Func.check`, which
`Grid.start` runs first) with whatever attributes it holds. The start refuses every attribute the
importer refuses at its place and type, by the importer's definitions (`Attr.valueBad`,
`Attr.placeBad`, `Attr.payloadBad`, `Attr.rangeOk`, `Attr.fnBad`, `Attr.sigBad`,
`Func.entryBad`): `nonnull` on a `void` result (`define ptx_kernel nonnull void @k()` with `ret
void`, which no value of the result reaches), `nonnull` on an `i32` parameter, `range(i32 0, 2)`
on a `float` result and `sret(i32)` on a result (of a device function, `devRet`), `noundef` in the
kernel's attribute group, the bounds `range(i8 -128, 128)` (one word of width 8) and `range(i8 0,
300)` (a bound that is no `i8` constant), a kernel returning `i32` (a kernel is a PTX `.entry`,
which has no return parameter), `byref(i32)` on an `i32` parameter, `sret(i32)` on a parameter of
a device function returning `i32`, `memory(bogus)` in the kernel's group, `captures(bogus)` on a
pointer parameter, and `align 3` on a pointer parameter
(with the null pointer and with a pointer to a block at address 0) and on a device function's
pointer result, each refused before any allocation and before any argument is read. Their
neighbours start: `nonnull` on a pointer parameter, `range(i32 0, 2)` on an `i32` parameter,
`range(i8 0, 0)` (the empty range) and `range(i8 -1, 1)` (a wrapping one) on an `i8` parameter,
and `align 4` on a pointer parameter; or pass the check: `range(i32 0, 2)` and `noundef` on a
device function's `i32` result (a `void` kernel calling one runs its `ret` through `withAttrs`:
MojoProofTest/Eval.lean, `retAttrTests`), the device function returning `i32`, and `noinline` in
the group; or pass the shared checks and reach the start's own refusal of an attribute it gives no
meaning: `byref(i32)` and `sret(i32)` on a pointer parameter of a `void` kernel, `memory(argmem:
read)` in the group, `captures(none)` on a defined kernel's parameter, and the pair `noinline`,
`alwaysinline` in the group, which the importer refuses as a pair (`Attr.pairBad`) and the start
by `alwaysinline` (every pair LangRef forbids holds `alwaysinline` or `optnone`, which the start
refuses). `withAttrs` refuses `range(i8 -128, 128)` itself, wherever it is reached; with
`keepsWord` before it required `Attr.rangeOk`, `MojoProof.Sym.withAttrs_ofNat` would be false
(`range(i8 -200, 50)` at the word 0). Statements about these kernels, launches and memories.

The start also refuses, each naming its rule: an operand type outside its opcode's class
(`Inst.classBad`: `add nsw float`, `fadd contract i32`, `fneg i32`, `icmp eq float`, `fcmp oeq
i32`) and a cast LangRef does not allow (`zext i32 to i16`); a result of type `label`, with
`noundef` or without, and a parameter of type `label` (`Attr.sigBad`: LangRef, "Function Type");
a `load`, `store` or `alloca` of type `label` (`Func.stmtTyBad`); a call of a function the module
neither defines nor declares, in a block no branch reaches too (`Func.callsBad`); and `byval` on
an `i32` parameter and on a pointer of address space 1 (`Param.byvalBad`). Their neighbours pass
the check: `add nsw i32`, `fadd contract float`, `fadd <2 x float>`, `icmp eq ptr`, `zext i32 to
i64`, `load i32`, `alloca i32`, the call with `@absent` defined, and `byval(i8)` on a `ptr`.

It refuses an operand of another class at a position LangRef fixes (`Inst.operandBad`): a `load`'s
and a `store`'s address of type `i32`, an `alloca`'s count of type `float`, a `getelementptr`'s
base of type `i64` and its index of type `float`, an `extractvalue` and an `insertvalue` of an
`i32`, an `extractelement` and an `insertelement` of an `i32` and at a `float` index, a
`shufflevector` of `i32`s, an `atomicrmw` on an `i32` address, `atomicrmw fadd` of an `i32` and a
`phi` of type `void`; and a `switch` on a `float` (`Term.classBad`). Their neighbours pass (the
`phi` in a block the entry block branches to, the `switch` to a block that returns).

It refuses a parameter read at another type than its own (`Func.paramUseBad`: `float %0` read by
`add i32`), a parameter of type `<0 x i32>` (`Attr.sigBad`, `Ty.noLanes`: LangRef, "Vector Type")
and a `ptr` marked `byval(void)` (`Param.byvalBad`: the payload has no size). Their neighbours
pass: `add i32` of an `i32` parameter, a `<1 x i32>` parameter and `ptr byval(i32)`.

It refuses a `switch` of the entry block to itself and a `phi` in the entry block
(`Func.entryBlockBad`: LangRef, "Functions"), whose neighbours, a `switch` to a block that returns
and a `phi` in a block the entry block branches to, pass; an `atomicrmw add` of an `i1` and of an
`i24` (`Ty.rmwWide`), whose neighbours of an `i32` and of an `i64` pass; a `shufflevector` with
the mask `<1 x i8> <i8 1>`, one with a parameter as its mask, one of a `<2 x i32>` and a `<2 x
float>`, and an `insertelement` of an `i64` into a `<1 x i32>` (`Inst.operandBad`), whose
neighbours pass; and a parameter as the element of the vector constant `<1 x i32> <i32 %0>`,
of type `float` or `i32` (`Func.constBad`: a register inside a constant), and `ptr byval(<0 x
i32>)` (`Attr.sigBad`), whose neighbours, the constant `<1 x i32> <i32 7>` and `ptr byval([0 x
i32])`, pass.
-/

namespace MojoProofTest.StartAttrs

open MojoProof.LLVM MojoProof.Sem

/-- The kernel `define ptx_kernel <ra> void @k(<ps>) { ret void }`. -/
def kern (ps : List Param) (ra : List Attr := []) : Func :=
  { Func.ofTerm (.ret none) with params := ps, retAttrs := ra }

/-- The kernel `define ptx_kernel <ra> <t> @k() { ret <t> <v> }`. -/
def kernRet (t : Ty) (v : Value) (ra : List Attr) : Func :=
  { Func.ofTerm (.ret (some ⟨t, v⟩)) with ret := t, retAttrs := ra }

/-- The device function `define <ra> <t> @k(<ps>) { ret <t> <v> }`, of no calling convention. -/
def devRet (t : Ty) (v : Value) (ra : List Attr) (ps : List Param := []) : Func :=
  { Func.ofTerm (.ret (some ⟨t, v⟩)) with cconv := none, ret := t, retAttrs := ra, params := ps }

/-- The kernel's check against its own one-function module (`Program.ofFunc`). -/
def checkMsg (fn : Func) : String :=
  match fn.check (Program.ofFunc fn).module with
  | .ok () => "ok"
  | .error f => SymLifetime.faultStr f

/-- The check of `kern []` naming attribute group 0, in its module with group 0 holding `as`. -/
def groupMsg (as : List Attr) : String :=
  let fn := { kern [] with group := some 0 }
  match fn.check { (Program.ofFunc fn).module with attrGroups := #[(0, as)] } with
  | .ok () => "ok"
  | .error f => SymLifetime.faultStr f

/-- The launch `.one` of `fn` alone on the arguments `args` from `Close.mem none` (block 1, a live
block of 4 undefined bytes in space 1 that every thread may access): "ok" if it starts. -/
def startMsg (fn : Func) (args : List Val) : String :=
  let r := Grid.start (Program.ofFunc fn) fn .one args (Close.mem none) (fun _ => 0) (fun _ _ => 0)
  match r with
  | .ok _ => "ok"
  | .error f => SymLifetime.faultStr f

-- The kernel `define ptx_kernel nonnull void @k()` with `ret void`: refused by the check and so
-- by the start.
/--
info: ["unsupported: nonnull on a value of type void, an attribute of pointers (LangRef, \"Parameter
    Attributes\")",
  "unsupported: nonnull on a value of type void, an attribute of pointers (LangRef, \"Parameter
    Attributes\")"]
-/
#guard_msgs (whitespace := lax) in
#eval [checkMsg (kern [] [.flag "nonnull"]), startMsg (kern [] [.flag "nonnull"]) []]

-- One kernel per class: an attribute of pointers on an `i32` parameter, a `range` on a `float`
-- result, `sret` on a result (placement) and `noundef` in the kernel's attribute group.
/--
info: ["unsupported: nonnull on a value of type i32, an attribute of pointers (LangRef, \"Parameter
    Attributes\")",
  "unsupported: range(i32 0, 2) on a value of type float, where LangRef (\"Parameter Attributes\",
    range) says \"This attribute may only be applied to parameters or return values with integer
    or vector of integer types\"",
  "unsupported: sret(i32), an attribute LangRef (\"Parameter Attributes\", \"Function Attributes\")
    allows only on a parameter or a call's argument, not on a function's result",
  "unsupported: noundef, an attribute LangRef (\"Parameter Attributes\", \"Function Attributes\")
    allows only on a parameter, a function's result or a call's argument, not on a function"]
-/
#guard_msgs (whitespace := lax) in
#eval [checkMsg (kern [⟨.int 32, [.flag "nonnull"], none⟩]),
  checkMsg (devRet (.fp .float) .undef [.range (.int 32) 0 2]),
  checkMsg (devRet (.ptr 0) .null [.ty "sret" (.int 32)]), groupMsg [.flag "noundef"]]

-- The neighbours: `nonnull` on a pointer parameter and `range(i32 0, 2)` on an `i32` parameter
-- start; `range(i32 0, 2)` on a device function's `i32` result passes the check (a `void` kernel
-- calling such a function runs its `ret` through `withAttrs`: MojoProofTest/Eval.lean,
-- `retAttrTests`); `noundef` on a parameter starts and on a result passes the check.
#guard startMsg (kern [⟨.ptr 1, [.flag "nonnull"], none⟩]) [.ptr ⟨1, 0⟩] == "ok"
#guard startMsg (kern [⟨.int 32, [.range (.int 32) 0 2], none⟩]) [.bits 32 1] == "ok"
#guard checkMsg (devRet (.int 32) (.int 1) [.range (.int 32) 0 2]) == "ok"
#guard checkMsg (devRet (.int 32) (.int 1) [.flag "noundef"]) == "ok"
#guard startMsg (kern [⟨.int 32, [.flag "noundef"], none⟩]) [.bits 32 1] == "ok"
#guard groupMsg [.flag "nounwind"] == "ok"

-- A kernel returning `i32`: refused by the check and so by the start (a kernel is a PTX `.entry`,
-- which has no return parameter); the device function of the same body passes the check.
/--
info: ["unsupported: '@k', a ptx_kernel whose result is of type i32, not void, where a kernel is a
    PTX .entry, which has no return parameter (PTX ISA 9.5, sections 11.3.1 and 11.3.2: only a
    .func has one)",
  "unsupported: '@k', a ptx_kernel whose result is of type i32, not void, where a kernel is a
    PTX .entry, which has no return parameter (PTX ISA 9.5, sections 11.3.1 and 11.3.2: only a
    .func has one)",
  "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [checkMsg (kernRet (.int 32) (.int 1) []), startMsg (kernRet (.int 32) (.int 1) []) [],
  checkMsg (devRet (.int 32) (.int 1) [])]

-- `byref(i32)` on an `i32` parameter and `sret(i32)` on a parameter of a function returning `i32`:
-- refused by the shared checks (`Attr.ptrBad`, `Attr.sigBad`); on a `ptr` parameter of a `void`
-- kernel both pass them and reach the start's own refusal of the attribute, which it gives no
-- meaning.
/--
info: ["unsupported: byref(i32) on a value of type i32, an attribute of one pointer (LangRef,
    \"Parameter Attributes\": of byref, \"the pointer is dereferenceable up to the storage size of
    the type\"; of sret, \"the pointer parameter specifies the address of a structure\")",
  "unsupported: @k has its parameter at position 0 (from 0) marked sret with a result of type i32,
    where LangRef (\"Parameter Attributes\", sret) says \"A function that accepts an sret argument
    must return void\"",
  "unsupported: parameter attribute byref", "unsupported: parameter attribute sret"]
-/
#guard_msgs (whitespace := lax) in
#eval [checkMsg (kern [⟨.int 32, [.ty "byref" (.int 32)], none⟩]),
  checkMsg (devRet (.int 32) (.int 0) [] [⟨.ptr 0, [.ty "sret" (.int 32)], none⟩]),
  checkMsg (kern [⟨.ptr 0, [.ty "byref" (.int 32)], none⟩]),
  checkMsg (kern [⟨.ptr 0, [.ty "sret" (.int 32)], none⟩])]

-- The payloads: `memory(bogus)` in the kernel's group and `captures(bogus)` on a pointer
-- parameter: refused by the shared checks (`Attr.fnBad`, `Attr.valueBad`). `noinline` alone passes
-- the check; `noinline` with `alwaysinline` in the group (the importer's `Attr.pairBad`),
-- `memory(argmem: read)` passes them and reaches the start's own refusal of the attribute on a
-- defined function (here `alwaysinline`: every pair LangRef forbids holds `alwaysinline` or
-- `optnone`, which the start refuses); `captures(none)` on a parameter no operand reads starts
-- (Triton's scratch pointers), and on one the function returns is refused.
/--
info: ["unsupported: memory(bogus), where LangRef (\"Function Attributes\", memory) allows \"the
    possible access kinds (none, read, write, or readwrite) for the possible memory location kinds
    (argmem, inaccessiblemem, errnomem, target_mem0, target_mem1, as well as a default)\", at least
    one item, the default first, and the default and each location at most once (this library's
    restriction)",
  "unsupported: captures(bogus), where LangRef (\"Parameter Attributes\", captures) allows \"a list
    of captured pointer components, which may be none, or a combination of: address,
    address_is_null, provenance, read_provenance\", each alone or after one ret: (this library's
    restriction)",
  "unsupported: function attribute alwaysinline",
  "ok", "unsupported: function attribute memory", "ok",
  "unsupported: parameter attribute captures"]
-/
#guard_msgs (whitespace := lax) in
#eval [groupMsg [.args "memory" [["bogus"]]],
  checkMsg (kern [⟨.ptr 1, [.args "captures" [["bogus"]]], none⟩]),
  groupMsg [.flag "noinline", .flag "alwaysinline"],
  groupMsg [.flag "noinline"],
  groupMsg [.args "memory" [["argmem", "read"]]],
  checkMsg (kern [⟨.ptr 1, [.args "captures" [["none"]]], none⟩]),
  checkMsg (devRet (.ptr 1) (.loc 0) [] [⟨.ptr 1, [.args "captures" [["none"]]], some 0⟩])]

-- The alignment: `align 3` on a pointer parameter refused at the start, before any argument is
-- read, with the null pointer and with a pointer to block 1 (address 0); `align 3` on a device
-- function's pointer result refused by the check; `align 4` starts.
/--
info: ["unsupported: align 3, an alignment that is not a power of two at most 2 ^ 32 (this
    library's reading of \"Parameter Attributes\", align, as of the alignments of load, store and
    alloca, \"The maximum possible alignment is 1 << 32\")",
  "unsupported: align 3, an alignment that is not a power of two at most 2 ^ 32 (this
    library's reading of \"Parameter Attributes\", align, as of the alignments of load, store and
    alloca, \"The maximum possible alignment is 1 << 32\")",
  "unsupported: align 3, an alignment that is not a power of two at most 2 ^ 32 (this
    library's reading of \"Parameter Attributes\", align, as of the alignments of load, store and
    alloca, \"The maximum possible alignment is 1 << 32\")",
  "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [startMsg (kern [⟨.ptr 1, [.int "align" 3], none⟩]) [.ptr ⟨0, 0⟩],
  startMsg (kern [⟨.ptr 1, [.int "align" 3], none⟩]) [.ptr ⟨1, 0⟩],
  checkMsg (devRet (.ptr 0) .null [.int "align" 3]),
  startMsg (kern [⟨.ptr 1, [.int "align" 4], none⟩]) [.ptr ⟨1, 0⟩]]

-- The bounds: `range(i8 -128, 128)` (`i8 -128` and `i8 128` are one word) and `range(i8 0, 300)`
-- (300 is no `i8` constant) are refused at the start, before any allocation; `range(i8 0, 0)`
-- and the wrapping `range(i8 -1, 1)` start.
/--
info: ["unsupported: range(i8 -128, 128), whose bounds are not two i8 constants that differ as words
    of width 8 or are both 0, where LangRef (\"Parameter Attributes\", range) says \"Both a and b
    are constants\" and \"The empty range is represented using 0,0. Otherwise, a and b are not
    allowed to be equal\"",
  "unsupported: range(i8 0, 300), whose bounds are not two i8 constants that differ as words of
    width 8 or are both 0, where LangRef (\"Parameter Attributes\", range) says \"Both a and b are
    constants\" and \"The empty range is represented using 0,0. Otherwise, a and b are not allowed
    to be equal\"",
  "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [startMsg (kern [⟨.int 8, [.range (.int 8) (-128) 128], none⟩]) [.bits 8 0],
  startMsg (kern [⟨.int 8, [.range (.int 8) 0 300], none⟩]) [.bits 8 0],
  startMsg (kern [⟨.int 8, [.range (.int 8) 0 0], none⟩]) [.bits 8 5],
  startMsg (kern [⟨.int 8, [.range (.int 8) (-1) 1], none⟩]) [.bits 8 0]]

/-- `withAttrs` itself refuses `range(i8 -128, 128)` on the word 0 (`Attr.rangeOk`), where it
gave `poison` before. -/
theorem withAttrs_oneWord :
    (withAttrs {} {} (.int 8) [.range (.int 8) (-128) 128] (.bits 8 0)).toBool = false := rfl

/-- The twin: `withAttrs` keeps the word 0 under the wrapping `range(i8 -1, 1)`. -/
theorem withAttrs_wrap :
    withAttrs {} {} (.int 8) [.range (.int 8) (-1) 1] (.bits 8 0) = .ok (.bits 8 0) := rfl

/-- The empty range `range(i32 0, 0)` holds no value (LangRef, `range`: "The empty range is
represented using 0,0", and "If the value is not in the specified range, it is converted to
poison"): `withAttrs` gives `poison` for a word under it, and for `undef` and `poison` too; under
the non-empty `range(i32 0, 2)` it keeps `undef`. -/
theorem withAttrs_empty :
    withAttrs {} {} (.int 32) [.range (.int 32) 0 0] .undef = .ok .poison ∧
    withAttrs {} {} (.int 32) [.range (.int 32) 0 0] (.bits 32 5) = .ok .poison ∧
    withAttrs {} {} (.int 32) [.range (.int 32) 0 0] .poison = .ok .poison ∧
    withAttrs {} {} (.int 32) [.range (.int 32) 0 2] .undef = .ok .undef := ⟨rfl, rfl, rfl, rfl⟩

/-- `MojoProof.Sym.withAttrs_ofNat` with `keepsWord`'s `range` case before `Attr.rangeOk` joined
it is false: `range(i8 -200, 50)` passes that test at width 8 and `[0, 1)` (`-200 ≤ 0`, `1 ≤ 50`,
and `50 + 200 < 2 ^ 8`), and `withAttrs` refuses it on the word 0, since `-200` is no `i8`
constant. -/
example : ¬ ∀ (w k lo hi : Nat) (attrs : List Attr), k < 2 ^ w → lo ≤ k ∧ k < hi →
    (∀ a ∈ attrs, (match a with
      | .flag s => decide (s = "noundef")
      | .range (.int w') l h => decide (w' = w ∧ l ≤ lo ∧ (hi : Int) ≤ h ∧ h - l < 2 ^ w)
      | _ => false) = true) →
    withAttrs {} {} (.int w) attrs (.bits w (BitVec.ofNat w k)) =
      .ok (.bits w (BitVec.ofNat w k)) := by
  intro h
  have hw := h 8 0 0 1 [.range (.int 8) (-200) 50] (by decide) (by decide) (by decide)
  have hb : (withAttrs {} {} (.int 8) [.range (.int 8) (-200) 50]
      (.bits 8 (BitVec.ofNat 8 0))).toBool = false := rfl
  rw [hw] at hb
  simp [Except.toBool] at hb

/-! ### Operand classes, written types, callees and `byval` at the start -/

/-- Whether the check of `fn` against its own module (`checkMsg`) names `s`. -/
def refuses (fn : Func) (s : String) : Bool := ((checkMsg fn).splitOn s).length != 1

/-- The kernel `define ptx_kernel void @k(t %0)` whose block runs `%1 = i` then `ret void`. -/
def kernI (t : Ty) (i : Inst) : Func :=
  { kern [⟨t, [], some 0⟩] with
    names := #["0", "1", "entry"], blocks := #[⟨2, #[⟨some 1, i, []⟩], .ret none⟩] }

/-- `float`. -/
abbrev f32 : Ty := .fp .float

-- The class of the operand type by the opcode (`Inst.classBad`) and a cast's types (`castWhy`):
-- `add nsw float`, `fadd contract i32`, `fneg i32`, `zext i32 to i16`, `icmp eq float` and
-- `fcmp oeq i32` are refused, each naming its rule; `add nsw i32`, `fadd contract float`,
-- `fadd <2 x float>`, `icmp eq ptr` and `zext i32 to i64` pass.
#guard refuses (kernI f32 (.bin .add { nsw := true } f32 (.loc 0) (.loc 0)))
  "unsupported: integer operation on operands that are no integer or vector of integers"
#guard [kernI (.int 32) (.fbin .fadd { contract := true } (.int 32) (.loc 0) (.loc 0)),
    kernI (.int 32) (.fneg {} (.mk (.int 32) (.loc 0)))].all
  (refuses · "unsupported: floating-point operation on operands that are no floating-point type")
#guard refuses (kernI (.int 32) (.cast .zext (.mk (.int 32) (.loc 0)) (.int 16)))
  "unsupported: zext of an operand written at type i32 to type i16, which LangRef does not allow"
#guard refuses (kernI f32 (.icmp .eq f32 (.loc 0) (.loc 0)))
  "unsupported: icmp of operands that are no integer, pointer or vector of either"
#guard refuses (kernI (.int 32) (.fcmp {} .oeq (.int 32) (.loc 0) (.loc 0)))
  "unsupported: fcmp of operands that are no floating-point type or vector of one"
#guard [kernI (.int 32) (.bin .add { nsw := true } (.int 32) (.loc 0) (.loc 0)),
  kernI f32 (.fbin .fadd { contract := true } f32 (.loc 0) (.loc 0)),
  kernI (.vec 2 f32) (.fbin .fadd {} (.vec 2 f32) (.loc 0) (.loc 0)),
  kernI (.ptr 0) (.icmp .eq (.ptr 0) (.loc 0) (.loc 0)),
  kernI (.int 32) (.cast .zext (.mk (.int 32) (.loc 0)) (.int 64))].all (checkMsg · == "ok")

/-- The device function `define <ra> label @bad() { unreachable }`. -/
def badLabel (ra : List Attr) : Func :=
  { Func.ofTerm .unreachable with cconv := none, ret := .label, retAttrs := ra, name := "bad" }

-- A result of type `label`, with `noundef` or without, and a formal of type `label` are refused
-- (`Attr.sigBad`); the `void` kernel and the `i32` device function pass. A `load`, a `store` and
-- an `alloca` of type `label` are refused (`Func.stmtTyBad`); their `i32` neighbours pass.
#guard [badLabel [.flag "noundef"], badLabel []].all
  (refuses · "unsupported: @bad has its result of type label, which is not void and has no size")
#guard refuses (kern [⟨.label, [], some 0⟩])
  "unsupported: @k has its parameter at position 0 (from 0) of type label, which has no size"
#guard checkMsg (kern []) == "ok" && checkMsg (devRet (.int 32) (.int 0) []) == "ok"
#guard refuses (kernI (.ptr 0) (.load false .label (.mk (.ptr 0) (.loc 0)) none))
  "unsupported: load of type label, which has no size in @k"
#guard refuses (kernI (.ptr 0) (.alloca .label none none))
  "unsupported: alloca of type label, which has no size in @k"
#guard refuses { kernI (.ptr 0) (.alloca (.int 32) none none) with
    blocks := #[⟨2, #[⟨none, .store false (.mk .label .undef) (.mk (.ptr 0) (.loc 0)) none, []⟩],
      .ret none⟩] }
  "unsupported: store of type label, which has no size in @k"
#guard [kernI (.ptr 0) (.load false (.int 32) (.mk (.ptr 0) (.loc 0)) none),
  kernI (.ptr 0) (.alloca (.int 32) none none)].all (checkMsg · == "ok")

/-- The kernel `@k` whose entry block returns and whose second block, which no branch reaches,
calls `@absent` with no arguments and returns. -/
def absentK : Func :=
  { kern [] with
    names := #["entry", "1"], blocks := #[⟨0, #[], .ret none⟩,
      ⟨1, #[⟨none, .call {} .void (.fn "absent") [], []⟩], .ret none⟩] }

/-- The device function `define void @absent() { ret void }`. -/
def absentDef : Func := { Func.ofTerm (.ret none) with cconv := none, name := "absent" }

-- A call of a function the module neither defines nor declares is refused at the start, in a
-- block no branch reaches too (`Func.callsBad`); with `@absent` defined, the start passes.
#guard refuses absentK
  "unsupported: a call of @absent, which the module neither defines nor declares in @k"
#guard (absentK.check { (Program.ofFunc absentK).module with funcs := #[absentK, absentDef] }
  matches .ok ())

-- `byval` on an `i32` parameter is refused at the start (not well formed: LangRef, "Parameter
-- Attributes", byval: "This attribute is only valid on LLVM pointer arguments"), and on a
-- pointer of address space 1 (this library's restriction); on a `ptr` it passes.
#guard refuses (kern [⟨.int 32, [.ty "byval" (.int 8)], some 0⟩])
  "unsupported: not well formed: a parameter of @k is of type i32 and marked byval, where LangRef"
#guard refuses (kern [⟨.ptr 1, [.ty "byval" (.int 8)], some 0⟩])
  "unsupported: a parameter of @k is of type ptr addrspace(1) and marked byval"
#guard checkMsg (kern [⟨.ptr 0, [.ty "byval" (.int 8)], some 0⟩]) == "ok"

/-- The kernel `define ptx_kernel void @k(t %0)` whose entry block is `switch t %0` with no case
to the block `%next`, which returns. -/
def kernSw (t : Ty) : Func :=
  { kern [⟨t, [], some 0⟩] with
    names := #["0", "1", "entry", "next"],
    blocks := #[⟨2, #[], .switch t (.loc 0) 3 []⟩, ⟨3, #[], .ret none⟩] }

/-- The kernel `define ptx_kernel void @k(i32 %0)` whose one block, the entry block, is `switch
i32 %0` to itself, with no case. -/
def kernSwSelf : Func :=
  { kern [⟨.int 32, [], some 0⟩] with
    names := #["0", "1", "entry"], blocks := #[⟨2, #[], .switch (.int 32) (.loc 0) 2 []⟩] }

/-- The kernel `define ptx_kernel void @k(i32 %0)` whose entry block branches to the block
`%next`, which runs `%1 = phi i32 [ %0, %entry ]` and returns. -/
def kernPhi : Func :=
  { kern [⟨.int 32, [], some 0⟩] with
    names := #["0", "1", "entry", "next"],
    blocks := #[⟨2, #[], .br 3⟩, ⟨3, #[⟨some 1, .phi (.int 32) [(.loc 0, 2)], []⟩], .ret none⟩] }

/-- `i32`. -/
abbrev i32 : Ty := .int 32

-- An operand at a position LangRef fixes, written at a type of another class, is refused at the
-- start with its rule (`Inst.operandBad`): a `load`'s and a `store`'s address of type `i32`, an
-- `alloca`'s count of type `float`, a `getelementptr`'s base of type `i64` and its index of type
-- `float`, an `extractvalue` and an `insertvalue` of an `i32`, an `extractelement` and an
-- `insertelement` of an `i32` and at a `float` index, a `shufflevector` of `i32`s, an `atomicrmw`
-- on an `i32` address, `atomicrmw fadd` of an `i32`, and a `phi` of type `void`; and a `switch` on
-- a `float` (`Term.classBad`).
#guard refuses (kernI i32 (.load false i32 (.mk i32 (.loc 0)) none))
  "unsupported: load from an address that is no pointer"
#guard refuses { kernI i32 (.alloca i32 none none) with
    blocks := #[⟨2, #[⟨none, .store false (.mk i32 (.int 7)) (.mk i32 (.loc 0)) none, []⟩],
      .ret none⟩] }
  "unsupported: store to an address that is no pointer"
#guard refuses (kernI f32 (.alloca (.int 8) (some (.mk f32 (.loc 0))) none))
  "unsupported: alloca with a count that is no integer"
#guard refuses
    (kernI (.int 64) (.gep {} (.int 8) (.mk (.int 64) (.loc 0)) [.mk (.int 64) (.int 1)]))
  "unsupported: getelementptr of a base that is no pointer or vector of pointers"
#guard refuses (kernI (.ptr 0) (.gep {} (.int 8) (.mk (.ptr 0) (.loc 0)) [.mk f32 (.loc 0)]))
  "unsupported: getelementptr with an index that is no integer or vector of integers"
#guard [kernI i32 (.extractvalue (.mk i32 (.loc 0)) [0]),
    kernI i32 (.insertvalue (.mk i32 (.loc 0)) (.mk i32 (.int 1)) [0])].all
  (refuses · "unsupported: extractvalue or insertvalue of an aggregate that is no struct or array")
#guard [kernI i32 (.extractelement (.mk i32 (.loc 0)) (.mk i32 (.int 0))),
    kernI i32 (.insertelement (.mk i32 (.loc 0)) (.mk i32 (.int 1)) (.mk i32 (.int 0)))].all
  (refuses · "unsupported: extractelement or insertelement of a value that is no vector")
#guard [kernI (.vec 2 i32) (.extractelement (.mk (.vec 2 i32) (.loc 0)) (.mk f32 .undef)),
    kernI (.vec 2 i32) (.insertelement (.mk (.vec 2 i32) (.loc 0)) (.mk i32 (.int 1))
      (.mk f32 .undef))].all
  (refuses · "unsupported: extractelement or insertelement at an index that is no integer")
#guard refuses (kernI i32 (.shufflevector (.mk i32 (.loc 0)) (.mk i32 (.loc 0))
    (.mk (.vec 2 i32) .zero)))
  "unsupported: shufflevector of an operand that is no vector"
#guard refuses (kernI i32 (.atomicrmw false .add (.mk i32 (.loc 0)) (.mk i32 (.int 1)) none
    .monotonic none))
  "unsupported: atomicrmw on an address that is no pointer"
#guard refuses (kernI (.ptr 0) (.atomicrmw false .fadd (.mk (.ptr 0) (.loc 0)) (.mk i32 (.int 1))
    none .monotonic none))
  "unsupported: atomicrmw of an operand whose type its operation does not take"
#guard refuses (kernI i32 (.phi .void [(.loc 0, 2)]))
  "unsupported: phi of a type that is not first-class"
#guard refuses (kernSw f32) "unsupported: switch on a value that is no integer"

-- Their neighbours pass: the `load` and `store` above on a `ptr` address, an `alloca` counted by
-- an `i32`, a `getelementptr` on a `ptr` at an `i64` index, an `extractvalue` of `{ i32, i32 }`,
-- an `extractelement` of `<2 x i32>` at an `i32` index, `atomicrmw add` of an `i32` and
-- `atomicrmw fadd` of a `float` on a `ptr`, a `phi` of type `i32` in a block the entry block
-- branches to, and a `switch` on an `i32` to a block that returns.
#guard [kernI (.ptr 0) (.load false i32 (.mk (.ptr 0) (.loc 0)) none),
  { kernI (.ptr 0) (.alloca i32 none none) with
    blocks := #[⟨2, #[⟨none, .store false (.mk i32 (.int 7)) (.mk (.ptr 0) (.loc 0)) none, []⟩],
      .ret none⟩] },
  kernI i32 (.alloca (.int 8) (some (.mk i32 (.loc 0))) none),
  kernI (.ptr 0) (.gep {} (.int 8) (.mk (.ptr 0) (.loc 0)) [.mk (.int 64) (.int 1)]),
  kernI (.struct [i32, i32]) (.extractvalue (.mk (.struct [i32, i32]) (.loc 0)) [0]),
  kernI (.vec 2 i32) (.extractelement (.mk (.vec 2 i32) (.loc 0)) (.mk i32 (.int 0))),
  kernI (.ptr 0) (.atomicrmw false .add (.mk (.ptr 0) (.loc 0)) (.mk i32 (.int 1)) none
    .monotonic none),
  kernI (.ptr 0) (.atomicrmw false .fadd (.mk (.ptr 0) (.loc 0)) (.mk f32 .undef) none
    .monotonic none),
  kernPhi, kernSw i32].all (checkMsg · == "ok")

-- The entry block's rules (`Func.entryBlockBad`, the importer's definition; LangRef, "Functions":
-- the entry block "is not allowed to have predecessor basic blocks", and "it also cannot have any
-- PHI nodes"): a `switch` of the entry block to itself is refused at the start, and so is a `phi`
-- in the entry block (whose one incoming block is the entry block itself).
#guard refuses kernSwSelf
  "unsupported: branch from '%entry' to the entry block '%entry' in '@k'"
#guard refuses (kernI i32 (.phi i32 [(.loc 0, 2)]))
  "unsupported: phi in the entry block '%entry' of '@k'"

-- An `atomicrmw` whose operand's bit width is no power of two of at least 8 is refused at the
-- start (`Ty.rmwWide`: LangRef, "'atomicrmw' Instruction"): `atomicrmw add` of an `i1` and of an
-- `i24`; of an `i32` and of an `i64` it passes.
#guard [1, 24].all fun w => refuses (kernI (.ptr 0) (.atomicrmw false .add (.mk (.ptr 0) (.loc 0))
    (.mk (.int w) (.int 1)) none .monotonic none))
  "unsupported: atomicrmw of an operand whose bit width is no power of two of at least 8"
#guard [32, 64].all fun w => checkMsg (kernI (.ptr 0) (.atomicrmw false .add
    (.mk (.ptr 0) (.loc 0)) (.mk (.int w) (.int 1)) none .monotonic none)) == "ok"

-- The vector operands' types (`Inst.operandBad`, the importer's rules by `Ty.eltIs`, `Ty.same`
-- and `Ty.maskTy`): a `shufflevector` of `<1 x i32> <i32 7>` and `<1 x i32> <i32 8>` with the
-- mask `<1 x i8> <i8 1>` is refused at the start, and so are one with the parameter `<1 x i32>
-- %0` as its mask (no constant), one of a `<2 x i32>` and a `<2 x float>`, and an `insertelement`
-- of an `i64` into a `<1 x i32>`. Their neighbours pass: the mask `<1 x i32> <i32 1>`, two
-- `<2 x i32>`s with the mask `zeroinitializer`, and an `insertelement` of an `i32`.
#guard refuses (kernI i32 (.shufflevector (.mk (.vec 1 i32) (.vec [.mk i32 (.int 7)]))
    (.mk (.vec 1 i32) (.vec [.mk i32 (.int 8)])) (.mk (.vec 1 (.int 8)) (.vec [.mk (.int 8)
    (.int 1)]))))
  "unsupported: shufflevector with a mask that is no constant vector of i32"
#guard refuses (kernI (.vec 1 i32) (.shufflevector (.mk (.vec 1 i32) (.loc 0))
    (.mk (.vec 1 i32) (.loc 0)) (.mk (.vec 1 i32) (.loc 0))))
  "unsupported: shufflevector with a mask that is no constant vector of i32"
#guard refuses (kernI (.vec 2 i32) (.shufflevector (.mk (.vec 2 i32) (.loc 0))
    (.mk (.vec 2 f32) .undef) (.mk (.vec 2 i32) .zero)))
  "unsupported: shufflevector of two vectors of different types"
#guard refuses (kernI (.vec 1 i32) (.insertelement (.mk (.vec 1 i32) (.loc 0))
    (.mk (.int 64) (.int 1)) (.mk i32 (.int 0))))
  "unsupported: insertelement of a value of another type than the vector's elements"
#guard [kernI i32 (.shufflevector (.mk (.vec 1 i32) (.vec [.mk i32 (.int 7)]))
    (.mk (.vec 1 i32) (.vec [.mk i32 (.int 8)])) (.mk (.vec 1 i32) (.vec [.mk i32 (.int 1)]))),
  kernI (.vec 2 i32) (.shufflevector (.mk (.vec 2 i32) (.loc 0)) (.mk (.vec 2 i32) .undef)
    (.mk (.vec 2 i32) .zero)),
  kernI (.vec 1 i32) (.insertelement (.mk (.vec 1 i32) (.loc 0)) (.mk i32 (.int 1))
    (.mk i32 (.int 0)))].all (checkMsg · == "ok")

-- A parameter read at another type than its own is refused at the start (`Func.paramUseBad`):
-- `float %0` read by `add i32 %0, %0`, whose class check sees `i32`; so are a parameter of type
-- `<0 x i32>` (`Attr.sigBad`, `Ty.noLanes`) and a `ptr` marked `byval(void)` (`Param.byvalBad`).
-- Their neighbours pass: `i32 %0` read by `add i32`, a `<1 x i32>` parameter and `ptr
-- byval(i32)`.
#guard refuses (kernI f32 (.bin .add {} i32 (.loc 0) (.loc 0)))
  "unsupported: an operand %0 written at type i32, where parameter 0 (from 0), which defines it"
#guard refuses (kern [⟨.vec 0 i32, [], some 0⟩])
  "unsupported: @k has its parameter at position 0 (from 0) of a type holding a vector of no"
#guard refuses (kern [⟨.ptr 0, [.ty "byval" .void], some 0⟩])
  "unsupported: not well formed: a parameter of @k is marked byval(void), a type with no size"
#guard [kernI i32 (.bin .add {} i32 (.loc 0) (.loc 0)), kern [⟨.vec 1 i32, [], some 0⟩],
  kern [⟨.ptr 0, [.ty "byval" i32], some 0⟩]].all (checkMsg · == "ok")

-- A register inside a constant is refused at the start (`Func.constBad`, `Value.constWhy`;
-- LangRef, "Complex Constants": "Complex constants are a (potentially recursive) combination of
-- simple constants and smaller complex constants"), whatever its type: `float %0` and `i32 %0` as
-- the element `i32 %0` of `<1 x i32> <i32 %0>`, the vector of an `extractelement`; a type
-- attribute's type holding a vector of no elements is refused too (`ptr byval(<0 x i32>)`:
-- `Attr.sigBad`, `Ty.noLanes`). Their neighbours pass: `<1 x i32> <i32 7>`, and `ptr byval([0 x
-- i32])` (an array of no elements, which LangRef allows).
#guard [f32, i32].all fun t => refuses (kernI t (.extractelement
    (.mk (.vec 1 i32) (.vec [.mk i32 (.loc 0)])) (.mk i32 (.int 0))))
  "unsupported: a constant holding the local %0, where LangRef (\"Complex Constants\")"
#guard refuses (kern [⟨.ptr 0, [.ty "byval" (.vec 0 i32)], some 0⟩])
  "unsupported: @k has its parameter at position 0 (from 0) with a type attribute whose type \
    holds a vector of no elements"
#guard [kernI i32 (.extractelement (.mk (.vec 1 i32) (.vec [.mk i32 (.int 7)])) (.mk i32 (.int 0))),
  kern [⟨.ptr 0, [.ty "byval" (.arr 0 i32)], some 0⟩]].all (checkMsg · == "ok")

end MojoProofTest.StartAttrs
