import MojoProof.LLVM.Asm
import MojoProof.LLVM.ImportMd
import MojoProof.LLVM.Printer
import MojoProof.LLVM.Target
import MojoProof.Sem.Value

/-!
# Expand: Triton's predicated inline-PTX loads and stores as branches, and Mojo's 8-bit float
conversions and approximate functions as intrinsic calls

Triton's NVIDIA backend writes `tl.load` and `tl.store` as calls of inline assembly, among them
a PTX `ld.global` or `st.global` under a guard predicate. The importer expands only the calls
whose template and constraint string, compared whole, are those of a member of `PredAsm.all`
(MojoProof/LLVM/Asm.lean), the forms Triton 3.9.0 was seen to write on tests/triton, such as:

    %v = call i32 asm sideeffect "mov.u32 $0, 0x0;\0A\09@$2 ld.global.b32 { $0 }, [ $1 + 0 ];",
      "=r,l,b"(ptr addrspace(1) %p, i1 %c)
    call void asm sideeffect "@$2 st.global.b32 [ $1 + 0 ], { $0 };", "r,l,b"(i32 %x,
      ptr addrspace(1) %p, i1 %c)

Triton writes other forms too (lanes of `.b8`, loads with no predicate, a load whose `other` is a
nonzero constant in its template), which no member matches: they are left as calls, and
`Module.check` refuses them. The importer gives each member's call its meaning by writing it as
LLVM IR the semantics already reads (`Func.expandAsm`), a branch on the predicate around one plain
access:

    br i1 %c, label %asm.0.do, label %asm.0.join
  asm.0.do:
    %asm.0.v = load i32, ptr addrspace(1) %p, align 4
    br label %asm.0.join
  asm.0.join:
    %v = phi i32 [ 0, %pre ], [ %asm.0.v, %asm.0.do ]

A load's value when the predicate is false is the template's: zero, or the `other` operands (an
aggregate of them built by `insertvalue` from `zeroinitializer` when there are several lanes); a
store's false branch does nothing. The access is one `load` or `store` of all the lanes (an
`iW`, or the struct `{ iW, ... }` of the call) with the alignment of the access size, so an
address not aligned to it is undefined behavior as in PTX ISA 9.5 §6.4.1 ("The address must be
naturally aligned to a multiple of the access size. If an address is not properly aligned, the
resulting behavior is undefined"). The PTX access is the lanes' `n * w / 8` bytes back to back;
the expansion refuses a module whose data layout gives the access's type another size or a lane
another offset (`PredAsm.packed`: under `i32:64` the struct `{ i32, i32 }` is 16 bytes with its
second field at 8). The access's alignment is the explicit `align` of the access size, so the
type's ABI alignment under the layout is not read; the pointer's ABI alignment (the second
component of `Layout.ptr`) is not read either, as the access moves no pointer. Every template's
address is a 64-bit register (constraint `l`; LangRef, "Constraint Codes", NVPTX: "l or N: A
64-bit integer register"), and the module's check refuses an explicit `target triple` other
than the 64-bit NVPTX one (`Module.tripleBad`; a module with no triple, as Triton writes, passes)
and a layout none of NVPTX's (`Target.layoutBad`), whose pointers of address space 1 are 64 bits.
A load or store of an `iW` accesses its `w / 8` bytes at every layout
(LangRef, "'load' Instruction": "the number of bytes read does not exceed the minimum number of
bytes needed to hold all bits of the type"; `Layout.stored`, its store size), so only the
structs depend on the layout. The block that held the call ends at the branch, and its remaining
statements and terminator move to the join block; a `phi` of the function that named the split
block as a predecessor names the last piece instead.

That this is what the template does is trusted, template by template (docs/TRUST.md, T25): the
reading of PTX ISA 9.5 §9.3 (an instruction under a guard predicate `@p` executes only when `p`
is true), §9.7.10.8 (`ld`, weak by default) and §9.7.10.11 (`st`). Every other inline assembly is
left as it is, for `Module.check` to accept (`AsmCall`) or refuse.

The expansion names its blocks and registers `asm.k.do`, `asm.k.join`, `asm.k.v` and `asm.k.o.i`
(`k` the call's number in its function), and refuses a function that already has one of these
names. A predicated call whose result type, arguments, flags or metadata are not the form's is
refused with the reason, as is a store's call that names a result (LangRef, "Void Type": "The
void type does not represent any value and has no size"; the parser refuses one in text, a
module built otherwise reaches this check) and a member whose template writes an output before a
later instruction of it reads an input LLVM may assign the same register (`Asm.clobber?`: LangRef,
"Inline Assembler Expressions", "Output constraints"; six of the 20 members).

Before that expansion, each call of an inline-PTX warp reduction (`ReduxAsm`,
MojoProof/LLVM/Asm.lean: `redux.sync.<op>.<type> $0, $1, $2;`) is written as the call of the NVVM
intrinsic of its operation, `llvm.nvvm.redux.sync.<op>`, with the same result and operands, and the
intrinsic is declared when the module does not declare it (`Module.expandRedux`; docs/TRUST.md,
T28).

# The 8-bit float conversions as NVVM intrinsic calls

Mojo's `float8` casts write PTX's 8-bit conversions as inline assembly, such as

    %r = call i32 asm "cvt.rn.f16x2.e4m3x2 $0, $1;", "=r,h"(i16 %x)
    %s = call i16 asm "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;", "=h,f,f"(float %a, float %b)

The importer writes each call of a member of `CvtAsm.all` as a call of the NVVM intrinsic of the
same instruction (`Func.expandCvt`), which NVPTX selects to that instruction, followed for the
conversion to halves by a `bitcast` of its `<2 x half>` result to the `i32` the template's
32-bit register holds (the low lane in the low 16 bits, as PTX's `d[15:0]`):

    %cvt.0.v = call <2 x half> @llvm.nvvm.e4m3x2.to.f16x2.rn(i16 %x)
    %r = bitcast <2 x half> %cvt.0.v to i32
    %s = call i16 @llvm.nvvm.ff.to.e4m3x2.rn(float %a, float %b)

and adds the intrinsic's declaration to the module when it has none (`Module.expandCvt`). Mojo's
`math` writes the approximate functions of binary32 the same way, and the importer reads them the
same way, the result type being the intrinsic's (no `bitcast`):

    %e = call float asm "ex2.approx.ftz.f32 $0, $1;", "=f,f"(float %x)
    %e = call float @llvm.nvvm.ex2.approx.ftz.f32(float %x)

The three fences of `PtxFence` (`CvtAsm.fence`) are read the same way, a call with no result:

    call void asm sideeffect "tcgen05.fence::after_thread_sync;", ""()
    call void @llvm.nvvm.tcgen05.fence.after.thread.sync()

That the template is the intrinsic is trusted, form by form (docs/TRUST.md, T30 for the
conversions, T32 for the approximate functions, `CvtAsm.approx`, T47 and T48 for the fences). A
call with
fast-math flags, metadata, argument attributes or types other than the form's is refused with
the reason, as is a module whose function of the intrinsic's name is not its declaration, and a
function that already names a local `cvt.k.v`. This module is executable code with no theorems.
-/

namespace MojoProof.LLVM

/-- The state of the expansion of one function: its local names, the blocks made so far, for
each split block its last piece, the join blocks of loads (whose first statement is the made
`phi`), and the number of calls expanded. -/
structure ExpandSt where
  /-- The state from its names, blocks, last pieces, joins and count. -/
  mk ::
  /-- The function's local names, the made ones appended. -/
  names : Array String
  /-- The blocks made so far, in order. -/
  blocks : Array Block := #[]
  /-- Each split block's label with the label of its last piece. -/
  last : Array (Nat × Nat) := #[]
  /-- The blocks whose first statement is a made `phi`: the join blocks of expanded loads, and the
  loop heads of expanded `memset` and `memcpy` calls (MojoProof/LLVM/ExpandMem.lean). -/
  joins : Array Nat := #[]
  /-- The number of calls expanded so far. -/
  count : Nat := 0

/-- The expansion monad. -/
abbrev ExpandM := StateT ExpandSt (Except String)

/-- A fresh local named `pre.k.what` for the call numbered `k` of an expansion of calls `why`
names; an error if the function already has that name. -/
def ExpandSt.freshAs (pre why : String) (k : Nat) (what : String) : ExpandM Nat := do
  let s ← get
  let n := s!"{pre}.{k}.{what}"
  if s.names.contains n then
    throw s!"unsupported: {why} in a function that already names a local %{n}"
  set { s with names := s.names.push n }
  return s.names.size

/-- A fresh local named `asm.k.what` for the call numbered `k` (`ExpandSt.freshAs`); an error if
the function already has that name. -/
def ExpandSt.fresh (k : Nat) (what : String) : ExpandM Nat :=
  ExpandSt.freshAs "asm" "a predicated inline-PTX access" k what

/-- The `insertvalue` chain that builds the struct of type `t` from the lanes `vs`, from
`zeroinitializer`, as statements defining fresh registers `asm.k.o.i`, with the last register. -/
def ExpandSt.agg (k : Nat) (t : Ty) (vs : List TValue) : ExpandM (Array Stmt × Value) := do
  let mut out : Array Stmt := #[]
  let mut cur : Value := .zero
  for (v, i) in vs.zipIdx do
    let r ← ExpandSt.fresh k s!"o.{i}"
    out := out.push { res := some r, inst := .insertvalue ⟨t, cur⟩ v [i] }
    cur := .loc r
  return (out, cur)

/-- Layout `l` lays the type of `n` lanes of `w` bits (`valTy`) out as the PTX access does: `n * w
/ 8` bytes in memory (`Layout.stored`), and for a struct its field `k` at offset `k * w / 8`
(`Layout.fieldOffset`). -/
def PredAsm.packed (l : Sem.Layout) (n w : Nat) : Bool :=
  l.stored (valTy n w) == n * w / 8 && match valTy n w with
    | .struct fs => (List.range n).all fun k => l.fieldOffset 0 fs k == k * w / 8
    | _ => true

/-- Expand statement `st`, a call of member `a` with flags `fm`, result type `ret` and arguments
`args`, in the piece `cur` whose statements so far are `acc`, in a module of layout `l`: the
pieces it ends are pushed, and the result is the label and statements of the piece after it.
Refused before anything is pushed: a template that writes an output before it reads an input
that may share its register (`Asm.clobber?`), a layout that does not pack the lanes
(`PredAsm.packed`), flags, metadata, argument attributes, operands, and a result type or a result
name other than the member's. -/
def ExpandSt.one (l : Sem.Layout) (cur : Nat) (acc : Array Stmt) (st : Stmt) (a : PredAsm)
    (fm : FastMath) (ret : Ty) (args : List (TValue × List Attr)) : ExpandM (Nat × Array Stmt) := do
  let (n, w, k) := a.dims
  let t := PredAsm.valTy n w
  let why := s!"unsupported: the predicated inline PTX \"{a.text.1}\""
  -- the template as the call writes it (`\0A\09` between instructions), so the reason is one line
  let shown := s!"unsupported: the predicated inline PTX {Printer.quote a.text.1}"
  if let some (o, i) := Asm.clobber? a.text.1 a.text.2 then
    throw s!"{shown}, whose output ${o} is written before its input ${i} is read, and LLVM may \
      assign the two the same register (LangRef, \"Inline Assembler Expressions\", \"Output \
      constraints\")"
  unless PredAsm.packed l n w do
    throw s!"{shown} at a data layout that does not lay its {n} lanes of i{w} out back to back \
      in {n * w / 8} bytes"
  unless fm == {} do throw s!"{why} with fast-math flags"
  unless st.md.isEmpty do throw s!"{why} with metadata attachments"
  unless args.all (·.2.isEmpty) do throw s!"{why} with an argument with attributes"
  let vals := (args.take k).map (·.1)
  let (p, c) ← match args.drop k with
    | [(p@(.mk (.ptr 1) _), _), (.mk (.int 1) c, _)] => pure (p, c)
    | _ => throw s!"{why} with operands other than {k} of type i{w}, a ptr addrspace(1) and an i1"
  unless vals.all (·.1 == .int w) do throw s!"{why} with a value operand of a type other than i{w}"
  let n0 := (← get).count
  modify fun s => { s with count := s.count + 1 }
  let doL ← ExpandSt.fresh n0 "do"
  let joinL ← ExpandSt.fresh n0 "join"
  let size := n * w / 8
  match a with
  | .ld .. =>
    unless ret == t do throw s!"{why} with a result type other than its {n} lanes of i{w}"
    let some res := st.res | throw s!"{why} with no result"
    let (pre, other) ← match a with
      | .ld _ _ .zero => pure (#[], if n == 1 then Value.int 0 else .zero)
      | _ => match vals with
        | [.mk _ x] => pure (#[], x)
        | _ => ExpandSt.agg n0 t vals
    let v ← ExpandSt.fresh n0 "v"
    let head : Block := { label := cur, stmts := acc ++ pre, term := .condBr c doL joinL }
    let ld : Stmt := { res := some v, inst := .load false t p (some size) }
    let body : Block := { label := doL, stmts := #[ld], term := .br joinL }
    modify fun s => { s with blocks := (s.blocks.push head).push body,
                             joins := s.joins.push joinL }
    return (joinL, #[{ res := some res, inst := .phi t [(other, cur), (.loc v, doL)] }])
  | .st .. =>
    unless ret == .void do throw s!"{why} with a result"
    if st.res.isSome then
      throw s!"{shown} with a result name, though its result type is void (LangRef, \"Void \
        Type\")"
    let (body, x) ← match vals with
      | [.mk _ x] => pure (#[], x)
      | _ => ExpandSt.agg n0 t vals
    let head : Block := { label := cur, stmts := acc, term := .condBr c doL joinL }
    let sto : Stmt := { res := none, inst := .store false ⟨t, x⟩ p (some size) }
    let blk : Block := { label := doL, stmts := body.push sto, term := .br joinL }
    modify fun s => { s with blocks := (s.blocks.push head).push blk }
    return (joinL, #[])

/-- The member of the predicated family statement `st` calls, with the call's flags, result type
and arguments, or `none`. -/
def Stmt.predAsm? (st : Stmt) :
    Option (PredAsm × FastMath × Ty × List (TValue × List Attr)) :=
  match st.inst with
  | .call fm r (.asm se t c) args => (PredAsm.ofText? se t c).map (·, fm, r, args)
  | _ => none

/-- Function `fn` with each statement for which `one?` gives an expansion written as the blocks
that expansion pushes (from the label of the piece the statement is in and that piece's
statements before it, giving the label and statements of the piece after it), and each `phi`
that named a split block as a predecessor naming its last piece (but the made `phi`s, at the
head of the blocks of `ExpandSt.joins`). The expansions of `Func.expandAsm` and
`Func.expandMem` (MojoProof/LLVM/ExpandMem.lean). -/
def Func.expandBy (fn : Func)
    (one? : Stmt → Option (Nat → Array Stmt → ExpandM (Nat × Array Stmt))) :
    Except String Func := do
  let go : ExpandM Unit := do
    for b in fn.blocks do
      let mut cur := b.label
      let mut acc : Array Stmt := #[]
      for st in b.stmts do
        match one? st with
        | none => acc := acc.push st
        | some one =>
          let (c', acc') ← one cur acc
          cur := c'; acc := acc'
      let tail : Block := { label := cur, stmts := acc, term := b.term }
      modify fun s => { s with
        blocks := s.blocks.push tail,
        last := if cur == b.label then s.last else s.last.push (b.label, cur) }
  let ((), s) ← go.run { names := fn.names }
  let rn (l : Nat) : Nat := ((s.last.find? (·.1 == l)).map (·.2)).getD l
  let fix (st : Stmt) : Stmt := match st.inst with
    | .phi t inc => { st with inst := .phi t (inc.map fun (v, l) => (v, rn l)) }
    | _ => st
  let fixBlock (b : Block) : Block :=
    let made := s.joins.contains b.label
    { b with stmts := b.stmts.mapIdx fun i st => if i == 0 && made then st else fix st }
  return { fn with names := s.names, blocks := s.blocks.map fixBlock }

/-- The warp reduction statement `st` calls as inline PTX (`ReduxAsm`), with the call's flags,
result type and arguments, or `none`. -/
def Stmt.reduxAsm? (st : Stmt) :
    Option (ReduxAsm × FastMath × Ty × List (TValue × List Attr)) :=
  match st.inst with
  | .call fm r (.asm se t c) args => (ReduxAsm.ofText? se t c).map (·, fm, r, args)
  | _ => none

/-- Statement `st`, a call of the inline-PTX reduction `a` with flags `fm`, result type `ret` and
arguments `args`, as the call of its NVVM intrinsic (`Redux.llvmName`) with the same result and
arguments. Refused: flags, metadata, argument attributes, a result type other than the
operation's, operands other than one of the operation's type and an `i32` mask, and a mask
that is not an integer constant under constraint `i` (LangRef, "Constraint Codes": "i: An
integer constant (of target-specific width). Allows either a simple immediate, or a relocatable
value"). -/
def ReduxAsm.call (a : ReduxAsm) (st : Stmt) (fm : FastMath) (ret : Ty)
    (args : List (TValue × List Attr)) : Except String Stmt := do
  let t := a.op.ty
  let why := s!"unsupported: the inline PTX \"{a.text.1}\""
  unless fm == {} do throw s!"{why} with fast-math flags"
  unless st.md.isEmpty do throw s!"{why} with metadata attachments"
  unless ret == t do throw s!"{why} with a result type other than {Printer.ty t}"
  match args with
  | [(x, []), (k@(.mk (.int 32) mv), [])] =>
    let .mk u _ := x
    unless u == t do throw s!"{why} with an operand of a type other than {Printer.ty t}"
    if a.mask == "i" && !(mv matches .int _) then
      throw s!"{why} with a member mask that is no integer constant, under constraint i"
    return { st with inst := .call fm ret (.fn a.op.llvmName) [(x, []), (k, [])] }
  | _ => throw s!"{why} with operands other than a {Printer.ty t} and an i32 mask, without \
      attributes"

/-- Function `fn` with each call of an inline-PTX warp reduction (`ReduxAsm`) written as the call
of its NVVM intrinsic (`ReduxAsm.call`), with the reductions it calls; `fn` itself and none when it
has none. -/
def Func.expandRedux (fn : Func) : Except String (Func × List Redux) := do
  unless fn.blocks.any (·.stmts.any (·.reduxAsm?.isSome)) do return (fn, [])
  let mut used : List Redux := []
  let mut bs : Array Block := #[]
  for b in fn.blocks do
    let mut out : Array Stmt := #[]
    for st in b.stmts do
      match st.reduxAsm? with
      | none => out := out.push st
      | some (a, fm, r, args) =>
        out := out.push (← a.call st fm r args)
        unless used.contains a.op do used := used ++ [a.op]
    bs := bs.push { b with stmts := out }
  return ({ fn with blocks := bs }, used)

/-- The first attribute of function `f` of module `m` that the declaration an expansion adds for
its calls does not have, when the expansion reuses `f` instead: a result attribute, a parameter
attribute, or a function attribute (`Func.attrs`) not in `fnAttrs`, the added declaration's;
`none` when `f` has no other. The call the expansion writes would read such an attribute (a
`noundef` result makes a poison one undefined behavior, say), which the inline PTX does not have,
so `Module.expandRedux` and `Module.expandCvt` refuse to reuse `f` then. -/
def Func.extraAttr (m : Module) (fnAttrs : List Attr) (f : Func) : Option Attr :=
  f.retAttrs.head? <|> (f.params.flatMap (·.attrs)).head? <|>
    (f.attrs m).find? (!fnAttrs.contains ·)

/-- Module `m` with every inline-PTX warp reduction read as the call of its NVVM intrinsic
(`Func.expandRedux`), and for each intrinsic so called that `m` has no function of that name, its
declaration `declare <t> @llvm.nvvm.redux.sync.<op>(<t>, i32)` appended, in one new attribute group
(`Module.freshGroup`: numbered past every group `m` defines or a header refers to) of the one
attribute `convergent`, the property LLVM gives the intrinsics
(llvm/include/llvm/IR/IntrinsicsNVVM.td, "REDUX.SYNC": `IntrProperties = [IntrConvergent,
IntrInaccessibleMemOnly, IntrNoCallback]`) that `Func.check` asks of a collective; `m` itself when
no function calls one. A function of `m` with the intrinsic's name is not replaced: `Module.check`
reads it as any declaration. Refused when such a function has an attribute but `convergent`
(`Func.extraAttr`), which the call written for the inline PTX would read. -/
def Module.expandRedux (m : Module) : Except String Module := do
  unless m.funcs.any (·.blocks.any (·.stmts.any (·.reduxAsm?.isSome))) do return m
  let rs ← m.funcs.mapM Func.expandRedux
  let used := rs.foldl (fun acc (_, us) => acc ++ us.filter (!acc.contains ·)) []
  let missing := used.filter fun o => !m.funcs.any (·.name == o.llvmName)
  for o in used do
    if let some f := m.funcs.find? (·.name == o.llvmName) then
      if let some x := f.extraAttr m [.flag "convergent"] then
        throw s!"unsupported: an inline-PTX warp reduction in a module whose @{o.llvmName} has \
          the attribute {Printer.attr x}, which the call written for the inline PTX would read, \
          where the declaration the expansion adds has none but convergent"
  let g := m.freshGroup
  let decl (o : Redux) : Func :=
    { linkage := [], cconv := none, retAttrs := [], ret := o.ty, name := o.llvmName,
      params := [⟨o.ty, [], none⟩, ⟨.int 32, [], none⟩], group := some g, names := #[],
      blocks := #[] }
  return { m with
    funcs := rs.map (·.1) ++ (missing.map decl).toArray
    attrGroups := if missing.isEmpty then m.attrGroups
      else m.attrGroups.push (g, [.flag "convergent"]) }

/-- The member of the family of inline PTX read as intrinsics (`CvtAsm`: the 8-bit conversions
and the approximate functions) statement `st` calls, with the call's flags, result type and
arguments, or `none`. -/
def Stmt.cvtAsm? (st : Stmt) : Option (CvtAsm × FastMath × Ty × List (TValue × List Attr)) :=
  match st.inst with
  | .call fm r (.asm _ t c) args => (CvtAsm.ofText? t c).map (·, fm, r, args)
  | _ => none

/-- Function `fn` with each call of a member of `CvtAsm` written as a call of its NVVM
intrinsic (`CvtAsm.intrinsic`), followed, when the intrinsic's result type is not the call's,
by a `bitcast` of it, named `cvt.k.v`, to the call's result (the module docstring); `fn` itself
when it has none. An error names a call with fast-math flags, metadata, an argument with
attributes, or a result or operand type other than the form's (`CvtAsm.sig`), or a made name the
function already has. -/
def Func.expandCvt (fn : Func) : Except String Func := do
  unless fn.blocks.any (·.stmts.any (·.cvtAsm?.isSome)) do return fn
  let mut names := fn.names
  let mut k := 0
  let mut blocks : Array Block := #[]
  for b in fn.blocks do
    let mut out : Array Stmt := #[]
    for st in b.stmts do
      match st.cvtAsm? with
      | none => out := out.push st
      | some (a, fm, r, args) =>
        let why := s!"unsupported: the inline PTX {Printer.quote a.text.1}"
        unless fm == {} do throw s!"{why} with fast-math flags"
        unless st.md.isEmpty do throw s!"{why} with metadata attachments"
        unless args.all (·.2.isEmpty) do throw s!"{why} with an argument with attributes"
        let (ret, ps) := a.sig
        unless r == ret && args.map (·.1.1) == ps do
          throw s!"{why} with a result or operand type other than its {Printer.ty ret} from \
            {", ".intercalate (ps.map Printer.ty)}"
        let some g := a.intrinsic.name | throw s!"{why}: its intrinsic has no name"
        let some (iret, _) := a.intrinsic.sig | throw s!"{why}: its intrinsic has no signature"
        let call := Inst.call {} iret (.fn g) args
        match st.res with
        | some res =>
          if iret == ret then out := out.push { st with inst := call }
          else
            let n := s!"cvt.{k}.v"
            if names.contains n then
              throw s!"unsupported: an 8-bit float conversion in a function that already names \
                a local %{n}"
            let v := names.size
            names := names.push n
            k := k + 1
            out := (out.push { res := some v, inst := call }).push
              { res := some res, inst := .cast .bitcast ⟨iret, .loc v⟩ ret }
        | none => out := out.push { st with inst := call }
    blocks := blocks.push { b with stmts := out }
  return { fn with names, blocks }

/-- Module `m` with every function's calls of a member of `CvtAsm` written as intrinsic calls
(`Func.expandCvt`), and a declaration of each intrinsic so called that `m` does not declare
(no attributes, LLVM's signature, `Intrinsic.sig`); `m` itself when no function has such a call.
An error names a function of the intrinsic's name that is not a declaration of that signature, or
one with an attribute (`Func.extraAttr`), which the call written for the inline PTX would read. -/
def Module.expandCvt (m : Module) : Except String Module := do
  let used := CvtAsm.all.filter fun a =>
    m.funcs.any (·.blocks.any (·.stmts.any fun st => (st.cvtAsm?.map (·.1)) == some a))
  if used.isEmpty then return m
  let mut funcs ← m.funcs.mapM Func.expandCvt
  for a in used do
    let some g := a.intrinsic.name | throw "unsupported: an inline PTX form with no intrinsic"
    let some (ret, ps) := a.intrinsic.sig |
      throw "unsupported: an inline PTX form with no intrinsic signature"
    match funcs.find? (·.name == g) with
    | some f =>
      unless f.blocks.isEmpty && f.ret == ret && f.params.map (·.ty) == ps do
        throw s!"unsupported: the inline PTX {Printer.quote a.text.1} in a module whose @{g} is \
          not the declaration of the intrinsic's signature"
      if let some x := f.extraAttr m [] then
        throw s!"unsupported: the inline PTX {Printer.quote a.text.1} in a module whose @{g} has \
          the attribute {Printer.attr x}, which the call written for the inline PTX would read, \
          where the declaration the expansion adds has none"
    | none =>
      let d : Func := { linkage := [], cconv := none, retAttrs := [], ret, name := g,
                        params := ps.map fun t => ⟨t, [], none⟩, group := none, names := #[],
                        blocks := #[] }
      funcs := funcs.push d
  return { m with funcs }

/-- Function `fn` with each call of a predicated inline-PTX load or store (`PredAsm`) written as
a branch around a plain access (the module docstring), and each `phi` that named a split block as
a predecessor naming its last piece (`Func.expandBy`); `fn` itself when it has none. An error
names a call whose form is not its member's (the checks of `ExpandSt.one`, at layout `lay`), or a
made name the function already has. -/
def Func.expandAsm (lay : Sem.Layout) (fn : Func) : Except String Func := do
  unless fn.blocks.any (·.stmts.any (·.predAsm?.isSome)) do return fn
  fn.expandBy fun st => st.predAsm?.map fun (a, fm, r, args) cur acc =>
    ExpandSt.one lay cur acc st a fm r args

/-- Module `m` with every function expanded (`Func.expandAsm`) at the layout it is read at
(`Module.layoutText`, `Sem.Layout.parse`, whose error `Module.check` would give too), after its
inline-PTX warp reductions are read as intrinsic calls (`Module.expandRedux`), then its 8-bit
float conversions written as intrinsic calls (`Module.expandCvt`); `m` itself when no function has
a predicated call, a reduction or a conversion. A module with no layout line is read at LangRef's
defaults, which `Module.check` refuses (`Module.layoutBad`). A module with a predicated call, a
reduction or a conversion template whose triple names a target other than NVPTX
(`Module.target?`) is refused, the call being inline PTX; `Module.check` refuses every module
whose explicit triple names no target (`Module.tripleBad`). -/
def Module.expandAsm (m : Module) : Except String Module := do
  if let some t := m.target? then
    if t.name != Target.nvptx.name && m.funcs.any (·.blocks.any (·.stmts.any fun st =>
        st.predAsm?.isSome || st.reduxAsm?.isSome || st.cvtAsm?.isSome)) then
      throw s!"unsupported: an inline PTX template call in a module of the {t.name} target, \
        where this library reads inline assembly as PTX only"
  let m ← m.expandRedux
  let m ← if m.funcs.any (·.blocks.any (·.stmts.any (·.predAsm?.isSome))) then do
      let l ← Sem.Layout.parse m.layoutText
      pure { m with funcs := ← m.funcs.mapM (Func.expandAsm l) }
    else pure m
  m.expandCvt

end MojoProof.LLVM
