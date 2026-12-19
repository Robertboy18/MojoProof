import MojoProof.LLVM.Expand
import MojoProof.LLVM.ImportMd

/-!
# Expand: `llvm.memset` and `llvm.memcpy` as byte loops

LangRef gives the two intrinsics by their bytes: "The 'llvm.memset.*' intrinsics fill "len"
bytes of memory starting at the destination location" ("'llvm.memset.*' Intrinsics", Semantics),
and "The 'llvm.memcpy.*' intrinsics copy a block of memory from the source location to the
destination location, which must either be equal or non-overlapping. It copies "len" bytes of
memory over" ("'llvm.memcpy' Intrinsic", Semantics); for both, "If <len> is 0, it is no-op modulo
the behavior of attributes attached to the arguments". The importer writes each call as a loop
of one-byte accesses that the semantics already reads (`Func.expandMem`), at every address space
and every length width up to 64 bits, with a constant or a register length:

    call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 %n, i1 false)

becomes

    br label %mem.0.head
  mem.0.head:
    %mem.0.i = phi i64 [ 0, %pre ], [ %mem.0.next, %mem.0.body ]
    %mem.0.go = icmp ult i64 %mem.0.i, %n
    br i1 %mem.0.go, label %mem.0.body, label %mem.0.join
  mem.0.body:
    %mem.0.p = getelementptr i8, ptr %d, i64 %mem.0.i
    store i8 %v, ptr %mem.0.p, align 1
    %mem.0.next = add i64 %mem.0.i, 1
    br label %mem.0.head
  mem.0.join:

and a `memcpy`'s body loads the source byte (`%mem.0.s`, `%mem.0.b = load i8 ...`) and stores it at
the destination byte (`%mem.0.p`). Before its loop a `memcpy` branches on its length: a length of
0 goes to the join (`%mem.0.nz`, then `br i1 %mem.0.nz, label %mem.0.chk, label %mem.0.join`), and
another to a block `%mem.0.chk` that computes the two ranges' generic addresses (`addrspacecast` to
`ptr` for another space, `ptrtoint` to `i64`), `x` the destination's and `y` the source's, and
their ends `x + n` and `y + n` modulo `2 ^ 64` (`n` the length, 1 to `2 ^ 64 - 1`), and branches to
a block of `unreachable`, placed after the loop so that the entry block stays first, when an end
is below its start (`%mem.0.w1`, `%mem.0.w2`: the sum wrapped, so the range reaches `2 ^ 64`) or
each range starts below the other's end (`%mem.0.c1`, `%mem.0.c2`, `%mem.0.both`; with no end
wrapped, exactly the two ranges sharing a byte as ranges of integers). So any two ranges that
share a byte reach `unreachable`, whichever blocks they are in and whether or not the semantics
places those (`Sem.placed`), and so does a range that ends at `2 ^ 64` or past it. An overlap
LangRef makes undefined behavior; equal ranges LangRef allows ("must either be equal or
non-overlapping"), and a range that reaches `2 ^ 64` it does not name; the expansion makes both
cases undefined behavior too, a refusal of this library's and not undefined behavior of the source
(the declaration need not mark its pointers `noalias`: `MemCall.attrsOk` admits none), so a
theorem that no run has undefined behavior holds of the call as LangRef reads it. A constant
length of 0 (`i64 0`, or `zeroinitializer`) leaves the call out, with no block made, and a
register length of 0 runs no iteration and computes no address (a `memset` computes its
destination's in the loop's body only, a `memcpy` its two in `%mem.0.chk` only), so no pointer is
read or cast and the call is a no-op, as LangRef says, whatever its pointers: `ptr undef` and `ptr
poison` included. In a module whose triple is not NVPTX's the check refuses any
`addrspacecast` (`Module.offTargetAt`), so there a `memcpy` with a pointer of a space other than 0
is refused unless its length is a constant 0.

Its limits, each making a run fault where LangRef's call may not, never the other way: a source byte
that holds part of a stored pointer is loaded as an `i8`, which the semantics refuses (unsupported:
LLVM's byte copy keeps the pointer, the loop would not); the counter and the index are `i64`, with a
narrower length `zext` to `i64` before the loop (`%mem.0.n`), and `getelementptr` truncates the
index to the pointer's index width and reads the result as a signed number (LangRef,
"'getelementptr' Instruction", Semantics: "The indices are first converted to offsets in the
pointer's index type", "the index itself is sign-extended or truncated"; `Sem.gepPtr`, by
`Int.bmod`), so at an index width of `k` bits (32 for a
space of 32-bit pointers, such as space 3 at `p3:32:32`; 64 for the others) the indices `2 ^ 32`
and `2 ^ 32 + 1` are 0 and 1 at `k = 32`, and `2 ^ (k - 1)` is `-2 ^ (k - 1)`. No access lands on an
offset the truncation wrapped: `Sem.gepPtr` reduces the pointer's offset by `Int.bmod` at the
index width too, so the first iteration whose offset reaches `2 ^ (k - 1)`, at an index of at most
`2 ^ (k - 1)`, has a negative offset, out of bounds, and its access faults, in any block. A block
the semantics places (`Sem.placed`: the dynamic shared block, the shared globals, the allocas and
the byval copies at their space-0 addresses) has fewer than `2 ^ (k - 1)` bytes, so there the loop's
access at the first byte past the block's end faults first, as LangRef's call is undefined behavior
there too; the blocks of the memory a run starts from (`Grid.start`'s argument) are not placed, and
in one of `2 ^ (k - 1)` bytes or more the wrapped access faults where LangRef's call may not. A
poison length is a branch on poison (undefined behavior). Two distinct blocks whose generic address
ranges share a byte make the copy between them reach `unreachable`, as an overlap.

An expansion is made only for a call of a declaration that `MemCall.ofDecl` reads: with no linkage
keyword, the name and signature of a member (`MemCall.name`, `MemCall.params`), with the function
attributes LLVM gives these intrinsics and the parameter attributes the loop keeps
(`MemCall.attrsOk`: `nocallback`, `nofree`, `nosync`, `nounwind`, `willreturn`, a `memory(argmem:
...)` that allows the accesses; `captures(none)`, `nocapture` and `noalias` on the pointers,
`writeonly` on the destination, `readonly` on the source, `immarg` on the flag). The call must name
no result, flags, metadata or argument attributes, pass operands of the declared types, a volatile
flag `i1 false` (the semantics gives a volatile `memset` or `memcpy` no meaning) and a length of
at most 64 bits; another call of such a declaration is refused with the reason. Every such declaration is then left
out of the module, as no call names it, once none of them is one `Module.check` would refuse by its
names or its signature (`Module.memDeclBad`: `ptr writeonly writeonly`, say; the first such is the
expansion's error, whether a call names it or not), so that leaving it out hides no reason the
check would give (`Module.expandMem` and `Module.expand`, in MojoProof/LLVM/Import.lean, which
holds those checks); any other declaration of a memory
intrinsic stays, for `Module.check` to refuse, and so does one that is not the only function of its
name or has a pointer of a space `Sem.Layout.spaceWhy` names at the module's layout (the AMDGPU
buffer spaces 7, 8 and 9), called or not, so that `Module.check` refuses it as it refuses that
pointer anywhere. That the loop is what the call means is trusted (docs/TRUST.md, T31).

The expansion names its blocks and registers `mem.k.*` (`k` the call's number in its function)
and refuses a function that already has one of these names. This module is executable code with
no theorems.
-/

namespace MojoProof.LLVM

/-- A memory intrinsic the importer writes as a byte loop. -/
inductive MemCall
  /-- `llvm.memset.p<a>.i<w>`: fill bytes through a pointer of address space `a`, for a length of
  `w` bits. -/
  | set (a w : Nat)
  /-- `llvm.memcpy.p<a>.p<s>.i<w>`: copy bytes to a pointer of space `a` from one of space `s`,
  for a length of `w` bits. -/
  | cpy (a s w : Nat)
  deriving BEq, Repr

/-- LLVM's name of the member, with the mangling of its pointer and length types (LangRef: "This
is an overloaded intrinsic. You can use llvm.memset on any integer bit width and for different
address spaces"). -/
def MemCall.name : MemCall → String
  | .set a w => s!"llvm.memset.p{a}.i{w}"
  | .cpy a s w => s!"llvm.memcpy.p{a}.p{s}.i{w}"

/-- The member's parameter types, LangRef's Syntax: "declare void @llvm.memset.p0.i32(ptr
<dest>, i8 <val>, i32 <len>, i1 <isvolatile>)" and "declare void @llvm.memcpy.p0.p0.i32(ptr
<dest>, ptr <src>, i32 <len>, i1 <isvolatile>)", at the member's spaces and length width. -/
def MemCall.params : MemCall → List Ty
  | .set a w => [.ptr a, .int 8, .int w, .int 1]
  | .cpy a s w => [.ptr a, .ptr s, .int w, .int 1]

/-- A function attribute of the declaration that `MemCall.attrsOk` admits. -/
def MemCall.fnAttrOk (c : MemCall) : Attr → Bool
  | .flag "nocallback" | .flag "nofree" | .flag "nosync" | .flag "nounwind" => true
  | .flag "willreturn" => true
  | .args "memory" [["argmem", k]] => k == "readwrite" || k == "write" && (c matches .set ..)
  | _ => false

/-- An attribute of the declaration's parameter `j` (from 0) that `MemCall.attrsOk` admits. -/
def MemCall.paramAttrOk (c : MemCall) (j : Nat) : Attr → Bool
  | .args "captures" [["none"]] | .flag "nocapture" | .flag "noalias" =>
    j == 0 || j == 1 && (c matches .cpy ..)
  | .flag "writeonly" => j == 0
  | .flag "readonly" => j == 1 && (c matches .cpy ..)
  | .flag "immarg" => j == 3
  | _ => false

/-- The declaration's attributes promise only what the byte loop keeps: function attributes
`nocallback`, `nofree`, `nosync`, `nounwind` and `willreturn` (the loop calls nothing, frees
nothing, synchronizes with nothing, and ends), and `memory(argmem: k)` with `k` allowing the
member's accesses (`write` for `memset`, `readwrite` for both); parameter attributes
`captures(none)` and `nocapture` (the loop keeps no pointer) and `noalias` (`memset` accesses
through one pointer; a `memcpy` whose ranges overlap is undefined behavior), each on a pointer
parameter only, `writeonly` on the destination (the loop never reads it), `readonly` on a `memcpy`'s
source (never written through) and `immarg` on the volatile flag. -/
def MemCall.attrsOk (c : MemCall) (fnAttrs : List Attr) (ps : List Param) : Bool :=
  fnAttrs.all (c.fnAttrOk ·) && ps.zipIdx.all fun (p, j) => p.attrs.all (c.paramAttrOk j ·)

/-- The member a declaration `d` of module `md` is: a declaration (no blocks) with no linkage
keyword (LLVM writes the intrinsics' declarations with none; a declaration of another linkage is not
left out, and `Module.check` refuses it), of the default calling convention returning `void`, whose
parameter types are a member's (`MemCall.params`) and whose name is that member's (`MemCall.name`),
with attributes `MemCall.attrsOk` admits, the only function of `md` of its name, and whose pointer
parameters' address spaces (the destination's, and a `memcpy`'s source's) are ones
`Sem.Layout.spaceWhy` names none of at the module's layout (`Module.layoutText`, which parses);
`none` for every other function. A
declaration this refuses stays in the module (`Module.expandMem` leaves out only those it reads),
so `Module.check` refuses it with its own reason: a pointer of a space whose index width is not its
size or which the layout marks non-integral (`Module.spaceBad`), a name declared twice
(`Module.namesBad`), a layout that does not parse, as for a declaration no call names. One this
reads may still break a rule of `Module.check` that reads its names or its signature (each
attribute is checked here alone, so `ptr writeonly writeonly` passes): `Module.expandMem` refuses
the module then (`Module.memDeclBad`). -/
def MemCall.ofDecl (md : Module) (d : Func) : Option MemCall := do
  guard (d.blocks.isEmpty && d.linkage.isEmpty && d.cconv.isNone && d.ret == .void &&
    d.retAttrs.isEmpty)
  let c ← match d.params.map Param.ty with
    | [.ptr a, .int 8, .int w, .int 1] => some (MemCall.set a w)
    | [.ptr a, .ptr s, .int w, .int 1] => some (MemCall.cpy a s w)
    | _ => none
  guard (c.name == d.name && c.attrsOk (d.attrs md) d.params)
  guard ((md.funcs.filter (·.name == d.name)).size == 1)
  let .ok l := Sem.Layout.parse md.layoutText | none
  let spaces := match c with
    | .set a _ => [a]
    | .cpy a s _ => [a, s]
  guard (spaces.all (l.spaceWhy · |>.isNone))
  return c

/-- The member a call statement `st` calls, with the call's flags, result type and arguments: a
direct call of a function of `md` whose first declaration of the callee's name `MemCall.ofDecl`
reads; `none` for every other statement. -/
def Stmt.memCall? (md : Module) (st : Stmt) :
    Option (MemCall × FastMath × Ty × List (TValue × List Attr)) :=
  match st.inst with
  | .call fm r (.fn g) args => do
    let d ← md.funcs.find? (·.name == g)
    return (← MemCall.ofDecl md d, fm, r, args)
  | _ => none

/-- Expand statement `st`, a call of member `c` with flags `fm`, result type `ret` and arguments
`args`, in the piece `cur` whose statements so far are `acc` (the module docstring): the pieces it
ends are pushed, and the result is the label and statements of the piece after it. Refused before
anything is pushed: flags, metadata, a result name or type, argument attributes, operands not of
the member's types, a volatile flag other than `i1 false`, and a length wider than 64 bits. A
constant length of 0 (`.int 0` or `.zero`) pushes nothing and gives `cur` and `acc`, the call left
out. -/
def ExpandSt.mem (cur : Nat) (acc : Array Stmt) (st : Stmt) (c : MemCall) (fm : FastMath)
    (ret : Ty) (args : List (TValue × List Attr)) : ExpandM (Nat × Array Stmt) := do
  let why := s!"unsupported: a call of @{c.name}"
  unless fm == {} do throw s!"{why} with fast-math flags"
  unless st.md.isEmpty do throw s!"{why} with metadata attachments"
  unless ret == .void && st.res.isNone do throw s!"{why} with a result"
  unless args.all (·.2.isEmpty) do throw s!"{why} with an argument with attributes"
  let ops := args.map (·.1)
  unless ops.length == 4 && (ops.zip c.params).all fun (o, t) => o.1.same t do
    throw s!"{why} with operands of other types than its declaration's"
  let (d, x, n, vol) ← match ops with
    | [d, x, n, vol] => pure (d, x, n, vol)
    | _ => throw s!"{why} with another number of operands than four"
  unless vol.2 == .int 0 || vol.2 == .zero do
    throw s!"{why} whose volatile flag is not i1 false (the semantics gives a volatile memset \
      or memcpy no meaning)"
  let lenTy := n.1
  let w := match lenTy with | .int w => w | _ => 0
  unless w ≤ 64 do throw s!"{why} with a length wider than 64 bits"
  -- a constant length of 0: the call is left out (LangRef: "If <len> is 0, it is no-op"), so
  -- neither pointer is read or cast
  if n.2 matches .int 0 | .zero then return (cur, acc)
  let k := (← get).count
  modify fun s => { s with count := s.count + 1 }
  let fresh := ExpandSt.freshAs "mem" "a memset or memcpy call" k
  let stmt (r : Nat) (i : Inst) : Stmt := { res := some r, inst := i }
  let headL ← fresh "head"
  let bodyL ← fresh "body"
  let joinL ← fresh "join"
  let i ← fresh "i"
  let go ← fresh "go"
  let p ← fresh "p"
  let next ← fresh "next"
  let i64 := Ty.int 64
  -- the length at `i64` (`zext` when narrower, so a length of `2 ^ (w - 1)` or more stays positive)
  let (nS, nV) ← if w == 64 then pure (#[], n.2) else do
    let r ← fresh "n"
    pure (#[stmt r (.cast .zext n i64)], Value.loc r)
  -- the destination byte `%mem.k.p` of the iteration `%mem.k.i`, an `i64` counter
  let dGep := stmt p (.gep {} (.int 8) d [⟨i64, .loc i⟩])
  -- the body's accesses, the statements and terminator that end the piece before the loop, the
  -- blocks between it and the loop's head, the head's predecessor on entry, and the blocks after
  -- the loop (a `memcpy`'s block of `unreachable`: the piece before stays first)
  let (access, pre, preTerm, mid, entryL, ubs) ← match c with
    | .set .. => pure (#[dGep, { res := none, inst := .store false x ⟨d.1, .loc p⟩ (some 1) }],
        nS, Term.br headL, #[], cur, #[])
    | .cpy a s _ => do
      let sp ← fresh "s"
      let b ← fresh "b"
      let ubL ← fresh "ub"
      let chkL ← fresh "chk"
      -- the generic address of operand `v` of space `sp`, from registers named `what`
      let addr (v : TValue) (sp : Nat) (what : String) : ExpandM (Array Stmt × Value) := do
        let r ← fresh what
        if sp == 0 then return (#[stmt r (.cast .ptrtoint v (.int 64))], .loc r)
        let g ← fresh s!"{what}.g"
        return (#[stmt g (.cast .addrspacecast v (.ptr 0)),
          stmt r (.cast .ptrtoint ⟨.ptr 0, .loc g⟩ (.int 64))], .loc r)
      let (dS, dA) ← addr d a "da"
      let (sS, sA) ← addr x s "sa"
      let de ← fresh "de"
      let se ← fresh "se"
      let c1 ← fresh "c1"
      let c2 ← fresh "c2"
      let both ← fresh "both"
      let w1 ← fresh "w1"
      let w2 ← fresh "w2"
      let wr ← fresh "w"
      let ov ← fresh "ov"
      let nz ← fresh "nz"
      -- a length of 0 branches to the join before either address is computed (LangRef: "If
      -- <len> is 0, it is no-op"), so `ptr undef` or `ptr poison` there is never cast; at a
      -- length `n` of 1 to `2 ^ 64 - 1` an end `x + n` wraps exactly when it is below `x`, and
      -- without a wrap `c1 && c2` is the overlap of the two ranges as integers
      let check := dS ++ sS ++ #[stmt de (.bin .add {} i64 dA nV),
        stmt se (.bin .add {} i64 sA nV), stmt c1 (.icmp .ult i64 dA (.loc se)),
        stmt c2 (.icmp .ult i64 sA (.loc de)),
        stmt both (.bin .and {} (.int 1) (.loc c1) (.loc c2)),
        stmt w1 (.icmp .ult i64 (.loc de) dA), stmt w2 (.icmp .ult i64 (.loc se) sA),
        stmt wr (.bin .or {} (.int 1) (.loc w1) (.loc w2)),
        stmt ov (.bin .or {} (.int 1) (.loc both) (.loc wr))]
      pure (#[stmt sp (.gep {} (.int 8) x [⟨i64, .loc i⟩]),
          stmt b (.load false (.int 8) ⟨x.1, .loc sp⟩ (some 1)), dGep,
          { res := none, inst := .store false ⟨.int 8, .loc b⟩ ⟨d.1, .loc p⟩ (some 1) }],
        nS.push (stmt nz (.icmp .ne i64 nV (.int 0))), Term.condBr (.loc nz) chkL joinL,
        #[{ label := chkL, stmts := check, term := .condBr (.loc ov) ubL headL : Block }], chkL,
        #[{ label := ubL, stmts := #[], term := .unreachable : Block }])
  let head : Block := {
    label := headL
    stmts := #[stmt i (.phi i64 [(.int 0, entryL), (.loc next, bodyL)]),
      stmt go (.icmp .ult i64 (.loc i) nV)]
    term := .condBr (.loc go) bodyL joinL }
  let body : Block := {
    label := bodyL
    stmts := access.push (stmt next (.bin .add {} i64 (.loc i) (.int 1)))
    term := .br headL }
  let before : Block := { label := cur, stmts := acc ++ pre, term := preTerm }
  modify fun s => { s with
    blocks := (((s.blocks.push before) ++ mid).push head).push body ++ ubs,
    joins := s.joins.push headL }
  return (joinL, #[])

/-- Function `fn` of module `md` with each call of a declaration `MemCall.ofDecl` reads written as
a byte loop (`ExpandSt.mem`, the module docstring; `Func.expandBy`); `fn` itself when it has none.
An error names a call whose form the expansion refuses, or a made name the function already
has. -/
def Func.expandMem (md : Module) (fn : Func) : Except String Func := do
  unless fn.blocks.any (·.stmts.any (·.memCall? md |>.isSome)) do return fn
  fn.expandBy fun st => (st.memCall? md).map fun (c, fm, r, args) cur acc =>
    ExpandSt.mem cur acc st c fm r args

end MojoProof.LLVM
