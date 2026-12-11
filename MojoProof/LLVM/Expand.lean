import MojoProof.LLVM.Asm

/-!
# Expand: Triton's predicated inline-PTX loads and stores as branches

Triton's NVIDIA backend writes every `tl.load` and `tl.store` as a call of inline assembly, a PTX
`ld.global` or `st.global` under a guard predicate (`PredAsm`, MojoProof/LLVM/Asm.lean):

    %v = call i32 asm sideeffect "mov.u32 $0, 0x0;\0A\09@$2 ld.global.b32 { $0 }, [ $1 + 0 ];",
      "=r,l,b"(ptr addrspace(1) %p, i1 %c)
    call void asm sideeffect "@$2 st.global.b32 [ $1 + 0 ], { $0 };", "r,l,b"(i32 %x,
      ptr addrspace(1) %p, i1 %c)

The importer gives each such call its meaning by writing it as LLVM IR the semantics already
reads (`Func.expandAsm`), a branch on the predicate around one plain access:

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
resulting behavior is undefined"). The block that held the call ends at the branch, and its
remaining statements and terminator move to the join block; a `phi` of the function that named
the split block as a predecessor names the last piece instead.

That this is what the template does is trusted, template by template (docs/TRUST.md, T25): the
reading of PTX ISA 9.5 §9.3 (an instruction under a guard predicate `@p` executes only when `p`
is true), §9.7.10.8 (`ld`, weak by default) and §9.7.10.11 (`st`). Every other inline assembly is
left as it is, for `Module.check` to accept (`AsmCall`) or refuse.

The expansion names its blocks and registers `asm.k.do`, `asm.k.join`, `asm.k.v` and `asm.k.o.i`
(`k` the call's number in its function), and refuses a function that already has one of these
names. A predicated call whose result type, arguments, flags or metadata are not the form's is
refused with the reason. This module is executable code with no theorems.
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
  /-- The join blocks of expanded loads. -/
  joins : Array Nat := #[]
  /-- The number of calls expanded so far. -/
  count : Nat := 0

/-- The expansion monad. -/
abbrev ExpandM := StateT ExpandSt (Except String)

/-- A fresh local named `asm.k.what` for the call numbered `k`; an error if the function already
has that name. -/
def ExpandSt.fresh (k : Nat) (what : String) : ExpandM Nat := do
  let s ← get
  let n := s!"asm.{k}.{what}"
  if s.names.contains n then
    throw s!"unsupported: a predicated inline-PTX access in a function that already names a \
      local %{n}"
  set { s with names := s.names.push n }
  return s.names.size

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

/-- Expand statement `st`, a call of member `a` with flags `fm`, result type `ret` and arguments
`args`, in the piece `cur` whose statements so far are `acc`: the pieces it ends are pushed, and
the result is the label and statements of the piece after it. -/
def ExpandSt.one (cur : Nat) (acc : Array Stmt) (st : Stmt) (a : PredAsm) (fm : FastMath)
    (ret : Ty) (args : List (TValue × List Attr)) : ExpandM (Nat × Array Stmt) := do
  let (n, w, k) := a.dims
  let t := PredAsm.valTy n w
  let why := s!"unsupported: the predicated inline PTX \"{a.text.1}\""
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

/-- Function `fn` with each call of a predicated inline-PTX load or store (`PredAsm`) written as
a branch around a plain access (the module docstring), and each `phi` that named a split block as
a predecessor naming its last piece; `fn` itself when it has none. An error names a call whose
form is not its member's, or a made name the function already has. -/
def Func.expandAsm (fn : Func) : Except String Func := do
  unless fn.blocks.any (·.stmts.any (·.predAsm?.isSome)) do return fn
  let go : ExpandM Unit := do
    for b in fn.blocks do
      let mut cur := b.label
      let mut acc : Array Stmt := #[]
      for st in b.stmts do
        match st.predAsm? with
        | none => acc := acc.push st
        | some (a, fm, r, args) =>
          let (c', acc') ← ExpandSt.one cur acc st a fm r args
          cur := c'; acc := acc'
      let tail : Block := { label := cur, stmts := acc, term := b.term }
      modify fun s => { s with blocks := s.blocks.push tail,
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

/-- Module `m` with every function expanded (`Func.expandAsm`). -/
def Module.expandAsm (m : Module) : Except String Module := do
  return { m with funcs := ← m.funcs.mapM Func.expandAsm }

end MojoProof.LLVM
