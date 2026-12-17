import MojoProof.Sym.Term

/-!
# The block checker: symbolic execution of a block and the check of its summary

`covers P fn lbl p0 ds S`, a Boolean function the kernel evaluates (`decide +kernel`), checks
that `S` is the summary of block `lbl` of function `fn` of program `P` from position `p0`, and
that its obligations come first in the conditions `ds`.

`summarize P fn lbl p0` runs block `lbl` of `fn` symbolically from position `p0` (the position
after the block's `phi`s) from a table that holds one node per distinct float constant operand
of the block (`SState.start`, `litNodes`: `SNode.flit`, whose value is Sem's `floatLit` of the
literal): each statement that defines a value appends one node to the node table (`SNode`,
MojoProof/Sym/Term.lean) whose operands are the registers' entries in the table (`SState.op`: an
earlier node, an entry register, an integer constant or a float constant's node), sets its
register to the new node, and adds the obligation that the node evaluates without a fault
(`SState.def`); a `load` and a `store` also add their memory effect; the terminator gives the
exit (`Exit`: a branch, with the obligation that a conditional branch's condition evaluates to a
word, or `ret void`; `SState.exitAt`).
The summary (`Summary`) is the table, the registers' entries, the effects, the obligations, the
exit and the number of statements run (`Summary.len`, from `p0` to the terminator); its size is
linear in the block's (one node per float constant and per statement, operands by index).
`covers` holds when `summarize` gives the summary `S` and the obligations of `S` are the first
conditions of `ds` (`List.isPrefixOf`: a check by position, linear).

The fragment: `bin` (an operand that is a cast constant expression of a global,
`Value.globCast`, such as `ptrtoint (ptr addrspace(3) @g to i64)`, before an `alloca`: its node
`SNode.constAt`, which the start state holds, `stmtConsts`, valued at the entry memory, whose
blocks' addresses the block's stores keep; `SState.opAt`), scalar integer `icmp`,
`trunc` / `zext` / `sext`, the other casts that `castV`
evaluates (`castOk`: not `fptoui`, `fptosi` or `inttoptr`; node `SNode.castAt`,
at the statement's operator and types), `extractvalue`, `insertvalue` (`SNode.insert`),
`extractelement` and `insertelement` (`SNode.eltAt`, `SNode.insEltAt`; an `insertvalue` or
`insertelement` into a `zeroinitializer`, `undef` or `poison`, two nodes: `SNode.constAt` for the
constant, then the insertion into it), `getelementptr` with one index (on a global, two nodes:
`SNode.globalAt` for the global's pointer, then the `getelementptr` on it) and with any other
number of indices on a base that is not a global (`SNode.gepN`),
`load`, `store` (on a global, the `SNode.globalAt` node of the pointer operand, then the `load` or
`store` on it; of a `zeroinitializer`, `undef` or `poison` through a pointer that is not a global,
the `SNode.constAt` node of the stored operand, then the `store` of that node), `fbin` but `fmul
contract` (in the fragment of `coversC`, whose float nodes carry their operands' products:
`SNode.fbinOf`), `select` at every first-class type (node `SNode.select`, at the type of the first
operand, as `exec` evaluates both; not one that `selectBad` refuses, which `Func.check` refuses:
flags but `contract` on a floating-point result, a condition that is not `i1` or `<n x i1>` with
arms of `n` lanes, arms of different types; at a floating-point type, `Ty.floating`, not one with
an arm that is an `fmul contract` node, whose `fmul contract` operands `exec` forwards to the
result, `selectProd`, while the node has none; with an arm that is a register at the block entry,
which may carry some, `SState.noProd`, the node `SNode.selectR`, whose value is a fault unless
`selectProd` gives the result none from the arms' operands at the valuation, `SState.armOk`),
calls of a special register or of the lane number
(a declaration that `P.intrinsics` names `sreg r d` or `laneid`, with no arguments and no
fast-math flags, whose check before a call passes (`Func.callPreBad`: the written result type is
the declared one) and whose attributes `Func.check` accepts: node `SNode.call`), calls of grid
dependency control (`griddepWait`
or `griddepLaunch`, the same conditions: no node and no effect, as the semantics' call does
nothing), and calls of a scalar integer maximum or minimum (a declaration that `P.intrinsics` names
`minmax signed max (.int w)`, with two arguments that `SState.op` takes, no fast-math flags and no
parameter, return or call-site attributes, whose attributes `Func.check` accepts: node
`SNode.minmax`), and the other calls of an intrinsic whose value its arguments alone give
(`Intrinsic.argsOnly`: `minmax`, `llvm.vector.reduce.and`, `llvm.vector.extract`, `llvm.stepvector`,
`llvm.ctlz`, `llvm.cttz`, and `llvm.trap`, whose node has no value, so its obligation never holds;
and the choosers of `Intrinsic.chOnly`, `llvm.maxnum`, `llvm.minnum`, the approximations, the fp8
conversions and `nvvm.fabs`, which read their statement's oracle numbers;
`SState.argsOps`: a declaration that `P.intrinsics` names, with as many parameters as arguments and
no parameter attribute but `immarg`, whose check before a call passes (`Func.callPreBad`: the
written types are the signature, and the arguments at the positions that take a constant,
`Func.immPos`, are scalar integer or float constants at their written types, `Value.immargOk`), no
fast-math flags and no return or call-site attributes, whose attributes `Func.check` accepts, each
argument an operand or a closed constant,
`Value.closedLit`: node `SNode.callAt`, which evaluates Sem's `intrinsic`; a vector maximum or
minimum, or one on a closed constant, is such a call), `fneg`, `fcmp` and `shufflevector`
(`Inst.pureOps`, `SState.pureStep`: each operand one `SState.op` takes or a closed constant; node
`SNode.callAt` at the statement, which evaluates `Inst.pureVal`, `exec`'s value of it), with
operands that are registers, integer constants, float constants or the pointer constant `null`
(`SVal.null`). The nodes of `getelementptr`,
`icmp`, `ptrtoint`, `addrspacecast` and the calls of a special register or the lane number read
the entry memory's blocks' addresses, sizes and spaces, which the block's stores keep
(`SEff.run_shape`), so the checker takes them after a `store` too; it takes a `load` after a
`store` as `SNode.loadAfter` (on a global, on the global's `SNode.globalAt` node), which carries
the effects before it (the memory it reads; their operands are nodes of the table before it,
`SEff.before`); terminators `br`, `br i1` and `ret void`.
A branch to blocks that start with `phi`s is `Exit.phi`: for each target, each `phi`'s incoming
operand from this block must be a register, an integer constant, a float constant, or a constant
its type alone gives (`zeroinitializer` at a type `Kernel.zeroTy` accepts, `undef`, `poison`; its node
`SNode.constAt` of the `phi`'s operand, which the start state holds, `edgeConsts`), and its
obligation is that the operand evaluates (`SState.phiConds`, `SState.phiOp`; a float constant's
obligation is that its node evaluates, which `decide` checks only when the kernel reduces
`floatLit` of the literal).
Anything else (other calls among them) makes `summarize` fail. `summarize` and `covers` are
`summarizeWith` and `coversWith` with the exit function `SState.exitAt`; `coversTo P fn lbl p0 d₀`
is `coversWith` with `SState.exitTo`, whose `br i1` into blocks with `phi`s has the obligations of
its edge into block `d₀` only, so a `phi` operand of the other edge that is outside the fragment or
faults does not refuse the block. `summarizeAt alloca` and `coversAt alloca` are these with the
checker's `alloca` flag (`SState.alloca`) set to `alloca`; `summarizeWith` and `coversWith` are
their instances with the flag off. With it on, the fragment has `alloca` too (a pointer node
`SNode.fresh` to the block at the number `exec` gives it, the effect `SEff.alloca` that makes the
block, and `SState.count` of the count operand) and the lifetime markers (a call of a declaration
that `P.intrinsics` names `lifetime start`, `llvm.lifetime.start.p0` or `llvm.lifetime.end.p0`, with
one argument, no fast-math flags and no call-site attributes, written at type `ptr` (`lifetimeArg`,
the semantics' test of `Func.lifetimeOk`), whose one parameter is not a vector and has attributes
that are all `Attr.args` (such as `captures(none)`) and whose attributes `Func.check` accepts, which
`SState.lifeAt` gives, as the segment checker's markers (MojoProof/Sym/Segment.lean,
`summarizeLife`) do: the effect `SEff.live`, the semantics' `Mem.setLive` of the argument's block,
which makes its bytes undefined when it starts the block's lifetime, so the loads after it read the
memory the effects make, `stored`). A lifetime marker on `poison` (`SState.lifeNoop`), flag on or
off, has no node and no effect, as the semantics' marker does nothing on it. After an `alloca` or
a marker (`SEff.allocates`) the nodes of `getelementptr`, `icmp`, `ptrtoint` and `addrspacecast`
read the memory the effects before them make
(`SNode.gepAfter`, `SNode.gepNAfter`, `SNode.icmpAfter`, `SNode.castAfter`), as the entry memory has
no block where the `alloca` made one. A load or a store on a block outside its lifetime faults
(`Mem.check`: an access to a dead block is undefined behavior), a store in the effects' run and a
load in its node's evaluation, so the block's obligations do not hold.

This module holds the checker's definitions, which the kernel evaluates; MojoProof/Sym/Block.lean
proves them sound (`Block.sound`, `Block.sound_to`), and MojoProof/Sym/Path.lean along paths
(`Block.sound_pathAt_ptrs`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The value of register `r` given the values `vs` of the nodes and the registers' entries
`regs`: that of its entry, or its value at the block entry. -/
def regVal (V : Valuation) (vs : List (Except Fault Val)) (regs : List (Nat × SVal)) (r : Nat) :
    Option Val :=
  match regs.lookup r with
  | some x => (x.eval V vs).toOption
  | none => V.regs r

/-- The `fmul contract` operands of register `r` given the registers' entries `regs`: none for a
register the block sets, its entry operands otherwise. -/
def regProd (V : Valuation) (regs : List (Nat × SVal)) (r : Nat) : Option (Val × Val) :=
  match regs.lookup r with
  | some _ => none
  | none => V.prods r

/-- The `fmul contract` operands of register `r` given the values `vs` of the nodes, the table
`ns` and the registers' entries `regs`: the values of its entry's `fmul contract` operand terms
(`SVal.factors`, `prodVal`) for a register the block sets, its entry operands otherwise. -/
def regProdIn (V : Valuation) (vs : List (Except Fault Val)) (ns : List SNode)
    (regs : List (Nat × SVal)) (r : Nat) : Option (Val × Val) :=
  match regs.lookup r with
  | some x => (x.factors ns).bind (prodVal V vs)
  | none => V.prods r

/-- The state of symbolic execution: the node table (in order), the registers the block has set
with their entries (latest first), the memory effects (in order), the obligations, whether a
`store` or an `alloca` has run, and whether the checker takes `alloca`. -/
structure SState where
  /-- The state from its node table, register entries, memory effects, obligations, whether a
  `store` or an `alloca` has run, and whether the checker takes `alloca`. -/
  mk ::
  /-- The node table, in order. -/
  nodes : List SNode
  /-- The registers set, latest first, with their entries. -/
  regs : List (Nat × SVal)
  /-- The memory effects, in order. -/
  effs : List SEff
  /-- The obligations. -/
  obls : List Cond
  /-- A `store` or an `alloca` has run. -/
  stored : Bool
  /-- The checker takes `alloca` (`SState.stmt`, `SEff.alloca`, `SNode.fresh`). Off at
  `SState.init` and `SState.start`, so the summaries of `summarizeWith` and the segments allocate
  nothing and their frames keep the entry's `allocas`. -/
  alloca : Bool := false

/-- The state at the block entry. -/
def SState.init : SState := ⟨[], [], [], [], false, false⟩

/-- The entry of register `r`: its node, or the register at the block entry. -/
def SState.get (σ : SState) (r : Nat) : SVal := (σ.regs.lookup r).getD (.reg r)

/-- Entry `x` carries no `fmul contract` operands in state `σ`, whatever the valuation: it is
no register at the block entry (whose operands, `Valuation.prods`, the block does not know) and
no `fmul contract` node (`SVal.factors`). -/
def SState.noProd (σ : SState) : SVal → Bool
  | .reg _ => false
  | x => (x.factors σ.nodes).isNone

/-- Entry `x` is a register at the block entry or carries no `fmul contract` operands
(`SState.noProd`): the arms `SNode.selectR` takes, whose `fmul contract` operands are those of
the valuation (`SVal.prods`). -/
def SState.armOk (σ : SState) (x : SVal) : Bool :=
  x matches .reg _ || σ.noProd x

/-- The entry of operand `a` of type `t`: a register's, an integer constant, the pointer
constant `null` at a pointer type (`ptr null`, `ptr addrspace(N) null`: `SVal.null`), or for a
float constant `lit` of float type `ft` the first node `SNode.flit ft lit` of the table (`none`
when the table has none; `summarizeWith` starts from a table that holds one per float constant
operand of the block, `SState.start`). -/
def SState.op (σ : SState) : Ty → Value → Option SVal
  | _, .loc r => some (σ.get r)
  | .int w, .int i => some (.int w i)
  | .ptr _, .null => some .null
  | .fp ft, .float lit => (σ.nodes.findIdx? (· == .flit ft lit)).map .node
  | _, _ => none

/-- The entry of an `alloca`'s count operand: `none` for no count, else `SState.op` of it (`none`
outside the fragment). -/
def SState.count (σ : SState) : Option TValue → Option (Option SVal)
  | none => some none
  | some (.mk ct cv) => (σ.op ct cv).map some

/-- Node `nd` appended to the table, register `res` (if any) set to it, with the obligation that
it evaluates. -/
def SState.def (σ : SState) (res : Option Nat) (nd : SNode) : SState :=
  { σ with nodes := σ.nodes ++ [nd],
           regs := (match res with
             | some r => (r, .node σ.nodes.length) :: σ.regs
             | none => σ.regs),
           obls := .ok (.node σ.nodes.length) :: σ.obls }

/-- The node of float operator `op` with flags `fm` on floats `ft`, `n` steps after the block
entry, on operands `a` and `b` whose `fmul contract` operand terms are `pa` and `pb`
(`SVal.factors`): `SNode.fbin` when both are `none`, else `SNode.fbinP`. -/
def SNode.fbinOf (op : FBinOp) (fm : FastMath) (ft : FloatTy) (n : Nat) (a b : SVal) :
    Option (SVal × SVal) → Option (SVal × SVal) → SNode
  | none, none => .fbin op fm ft n a b
  | pa, pb => .fbinP op fm ft n a b pa pb

/-- The casts `castV` evaluates, by operator `op`, source type `s` and target type `t` (each a
vector's element type when a vector): `trunc`, `zext`, `sext` and `bitcast` at every type,
`addrspacecast` from a pointer type to a pointer type, `fptrunc` and `fpext` from a float type
to a float type, `sitofp` and `uitofp` to a float type, `zext nneg` at every type, `uitofp nneg`
to a float type, and `ptrtoint` from a pointer type. Not
`fptoui`, `fptosi`, `inttoptr`, nor another operator at other types: there `castV` faults with its
unsupported-cast message on every operand, and with that message nowhere else (`castOk_iff`,
MojoProof/Sym/Exec.lean, for every layout, memory and choice). -/
def castOk (op : CastOp) (s t : Ty) : Bool :=
  match op, s.elt, t.elt with
  | .trunc, _, _ | .zext, _, _ | .sext, _, _ => true
  | .fptrunc, .fp _, .fp _ | .fpext, .fp _, .fp _ => true
  | .sitofp, _, .fp _ | .uitofp, _, .fp _ => true
  | .zextNneg, _, _ | .uitofpNneg, _, .fp _ => true
  | .bitcast, _, _ => true
  | .ptrtoint, .ptr _, _ => true
  | .addrspacecast, .ptr _, .ptr _ => true
  | _, _, _ => false

/-- The entry of typed operand `a` (`SState.op` at its type). -/
def SState.tvOp (σ : SState) : TValue → Option SVal
  | .mk t v => σ.op t v

/-- The marker kind (`start`: whether it is `llvm.lifetime.start`) of a call, with fast-math flags
`fm`, of function `g` on the arguments `args`, by the conditions both paths of the lifetime rule
check (`SState.lifeAt`, `SState.lifeNoop`): the call has no fast-math flags and no call-site
attributes, and `g` is a declaration (no blocks) of `P` that `P.intrinsics` names `lifetime
start`, with as many parameters as arguments, each of a type that is not a vector and with
attributes that are all `Attr.args` (such as `captures(none)`), whose check before a call of
result type `ty` passes (`Func.callPreBad`) and whose attributes `Func.check` accepts. `none`
otherwise. -/
def lifeDecl (P : Program) (fm : FastMath) (ty : Ty) (g : String)
    (args : List (TValue × List Attr)) : Option Bool :=
  match P.module.funcs.find? (·.name == g), P.intrinsics.lookup g with
  | some fn, some (.lifetime start) =>
    if (fm == {}) && fn.blocks.isEmpty && fn.params.length == args.length &&
        fn.params.all (fun p => p.attrs.all (· matches .args ..) && !(p.ty matches .vec ..)) &&
        args.all (·.2.isEmpty) && (fn.callPreBad fm ty args).isNone &&
        (fn.check P.module (some (.lifetime start))).isOk then
      some start
    else none
  | _, _ => none

/-- What `lifeDecl` checks when it gives a marker kind: the declaration it finds and each of its
conditions. -/
theorem lifeDecl_some {P : Program} {fm : FastMath} {ty : Ty} {g : String}
    {args : List (TValue × List Attr)} {start : Bool} (h : lifeDecl P fm ty g args = some start) :
    ∃ fn, P.module.funcs.find? (·.name == g) = some fn ∧
      P.intrinsics.lookup g = some (.lifetime start) ∧ (fm == {}) = true ∧
      fn.blocks.isEmpty = true ∧ (fn.params.length == args.length) = true ∧
      fn.params.all (fun p => p.attrs.all (· matches .args ..) && !(p.ty matches .vec ..)) = true ∧
      args.all (·.2.isEmpty) = true ∧ fn.callPreBad fm ty args = none ∧
      (fn.check P.module (some (.lifetime start))).isOk = true := by
  unfold lifeDecl at h
  split at h
  · rename_i fn start' hfn hg
    split at h
    · rename_i hc
      cases h
      simp only [Bool.and_eq_true] at hc
      obtain ⟨⟨⟨⟨⟨⟨hfm, hd⟩, hl⟩, hpa⟩, has⟩, hp⟩, hck⟩ := hc
      exact ⟨fn, hfn, hg, hfm, hd, hl, hpa, has, Option.isNone_iff_eq_none.1 hp, hck⟩
    · cases h
  · cases h

/-- The lifetime marker statement `st` makes from state `σ`, with its pointer's term: `st`'s
metadata passes `checkMd`, and it calls a declaration of `P` that `lifeDecl` names a marker
(no fast-math flags, no call-site attributes, the declaration's parameters and attributes) on one
argument with an entry (`SState.tvOp`), which the semantics admits (`lifetimeArg`, of
`Func.lifetimeOk`: written at type `ptr`; every register, as `exec` checks the owner); `start`
is whether it is `llvm.lifetime.start`. `none` otherwise. -/
def SState.lifeAt (P : Program) (σ : SState) (st : Stmt) : Option (Bool × SVal) :=
  if st.checkMd.isOk then
    match st.inst with
    | .call fm ty (.fn g) args =>
      match lifeDecl P fm ty g args with
      | some start =>
        if args.all (lifetimeArg (fun _ => true) ·.1) then
          match args.mapM fun a => σ.tvOp a.1 with
          | some [x] => some (start, x)
          | _ => none
        else none
      | none => none
    | _ => none
  else none

/-- The arguments `args` are one `poison` written at type `ptr` (address space 0), with any
attributes. -/
def poisonArg : List (TValue × List Attr) → Bool
  | [(.mk (.ptr 0) .poison, _)] => true
  | _ => false

/-- Arguments `poisonArg` accepts are one `poison` at type `ptr`, with some attributes. -/
theorem poisonArg_eq {args : List (TValue × List Attr)} (h : poisonArg args = true) :
    ∃ as, args = [(.mk (.ptr 0) .poison, as)] := by
  unfold poisonArg at h
  split at h
  · exact ⟨_, rfl⟩
  · cases h

/-- Statement `st` is a lifetime marker on `poison`, which does nothing (LangRef,
"'llvm.lifetime.start' Intrinsic" and "'llvm.lifetime.end' Intrinsic", Semantics: "If ptr is a
poison value, the intrinsic has no effect"; `intrinsic`'s case): `st`'s metadata passes
`checkMd`, and it calls a declaration of `P` that `lifeDecl` names a marker (the conditions of
`SState.lifeAt` on the call and the declaration, one predicate for both) on one argument `ptr
poison` (`poisonArg`), which `SState.op` does not take. -/
def SState.lifeNoop (P : Program) (st : Stmt) : Bool :=
  st.checkMd.isOk && match st.inst with
    | .call fm ty (.fn g) args => (lifeDecl P fm ty g args).isSome && poisonArg args
    | _ => false

/-- The operand of a call's argument for `SNode.callAt`: `some x` for the operand `x` that
`SState.op` gives it, else `none` for a closed constant (`Value.closedLit`), whose value the
layout alone gives; outside the fragment (`none`) otherwise. -/
def SState.argOp (σ : SState) : TValue × List Attr → Option (Option SVal)
  | (.mk t a, _) => match σ.op t a with
    | some x => some (some x)
    | none => if a.closedLit then some none else none

/-- The operands (`SState.argOp`) of a call, with fast-math flags `fm`, of function `g` on the
arguments `args`, for its node `SNode.callAt`: when `P.intrinsics` names `g` an intrinsic whose
value its arguments and its step's oracle numbers alone give (`Intrinsic.chOnly`), `g` has no blocks and no return
attributes, the call has no fast-math flags and no call-site attributes, `g` has as many
parameters as the call has arguments, each with no attribute but `immarg`, the call of result
type `ty` passes `g`'s check before a call (`Func.callPreBad`, as `exec` checks: its written types
`g`'s signature, and at each position where `g` takes a constant, `Func.immAt`, an argument
`Value.immargOk` accepts at its written type, an integer constant or `zeroinitializer` at an
integer type, a float literal or `zeroinitializer` at a floating-point type), and `Func.check`
accepts `g`'s attributes; `none` otherwise. -/
def SState.argsOps (σ : SState) (P : Program) (fm : FastMath) (ty : Ty) (g : String)
    (args : List (TValue × List Attr)) : Option (List (Option SVal)) :=
  match P.module.funcs.find? (·.name == g), P.intrinsics.lookup g with
  | some fn, some i =>
    if i.chOnly && (fm == {}) && fn.blocks.isEmpty && fn.retAttrs.isEmpty &&
        fn.params.length == args.length &&
        fn.params.all (·.attrs.all (· == .flag "immarg")) && args.all (·.2.isEmpty) &&
        (fn.callPreBad fm ty args).isNone && (fn.check P.module (some i)).isOk then
      args.mapM σ.argOp
    else none
  | _, _ => none

/-- Statement `st` at position `pc` of block `lbl` when its instruction's operands alone give its
value (`Inst.pureOps`: `fneg`, `fcmp`, `shufflevector`), the block's statement `n`: the node
`SNode.callAt lbl pc n xs`, with
an operand per operand of the instruction (`SState.argOp`: one `SState.op` takes, or a closed
constant); `none` for another instruction or another operand. -/
def SState.pureStep (σ : SState) (lbl pc n : Nat) (st : Stmt) : Option SState := do
  let ops ← st.inst.pureOps
  let xs ← (ops.map (·, [])).mapM σ.argOp
  pure (σ.def st.res (.callAt lbl pc n xs))

/-- The entry of operand `a` of type `t`, operand `i` (`Inst.operands`) of the statement at
position `pc` of block `lbl`: `SState.op`'s, else, for a cast constant expression of a global
(`Value.globCast`) before an `alloca` of the block (a lifetime marker before it is taken: it
makes no block), the node `SNode.constAt lbl pc i` of the table, whose value is the expression's
at the entry memory (the start state holds one per such operand of the block, `stmtConsts`). -/
def SState.opAt (σ : SState) (lbl pc i : Nat) (t : Ty) (a : Value) : Option SVal :=
  (σ.op t a).or (if a.globCast && σ.effs.all (fun e => !(e matches .alloca ..)) then
    (σ.nodes.findIdx? (· == .constAt lbl pc i)).map .node else none)

/-- Statement `st` at position `pc` of block `lbl`, `n` statements after the entry, from state
`σ`; `none` outside the fragment. With `contract` (`coversC`), `fmul contract` is in the
fragment too; a float operator's node is `SNode.fbinOf` of its operands' `fmul contract` operand
terms, which is `SNode.fbin` when no node of the table is an `fmul contract` (always so without
`contract`). An `alloca` and a lifetime marker (`SEff.live`) are in the fragment when the
state's `alloca` is set; after one (`SEff.allocates`), the statements that read the blocks'
addresses, sizes or spaces (`icmp`, `getelementptr`, `ptrtoint`, `addrspacecast`) have nodes
that read the memory the effects before them make (`SNode.icmpAfter`, `SNode.castAfter`,
`SNode.gepAfter`, `SNode.gepNAfter`), not the entry memory, which has no block where the
`alloca` made one. -/
def SState.stmt (P : Program) (lbl pc n : Nat) (σ : SState) (st : Stmt)
    (contract : Bool := false) : Option SState :=
  if st.checkMd.isOk then
    match st.inst with
    | .bin op fl t a b => do
      let x ← σ.opAt lbl pc 0 t a
      let y ← σ.opAt lbl pc 1 t b
      pure (σ.def st.res (.bin op fl (P.layout.scalarBits t.elt) x y))
    | .icmp p (.int w) a b => if SEff.allocates σ.effs then
        -- after an `alloca`: on the memory the effects before it make
        if σ.effs.all (·.before σ.nodes.length) then do
          let x ← σ.op (.int w) a
          let y ← σ.op (.int w) b
          pure (σ.def st.res (.icmpAfter p w x y σ.effs))
        else none
      else do
      let x ← σ.op (.int w) a
      let y ← σ.op (.int w) b
      pure (σ.def st.res (.icmp p w x y))
    | .cast op (.mk s a) t => if op = .trunc ∨ op = .zext ∨ op = .sext then do
        let x ← σ.op s a
        pure (σ.def st.res (.cast op (P.layout.scalarBits t.elt) x))
      else if castOk op s t = false then none
      else if (op == .ptrtoint || op == .addrspacecast) && SEff.allocates σ.effs then
        -- after an `alloca`: on the memory the effects before it make
        if σ.effs.all (·.before σ.nodes.length) then do
          let x ← σ.op s a
          pure (σ.def st.res (.castAfter lbl pc n x σ.effs))
        else none
      else do
        let x ← σ.op s a
        pure (σ.def st.res (.castAt lbl pc n x))
    | .extractvalue (.mk t a) is => do
      let x ← σ.op t a
      pure (σ.def st.res (.extract is x))
    | .insertvalue (.mk t a) (.mk te e) is =>
      -- into a constant its type gives: the node of the constant, then the `insertvalue` into it
      if tyConst a then do
        let y ← σ.op te e
        pure ((σ.def none (.constAt lbl pc 0)).def st.res (.insert is (.node σ.nodes.length) y))
      else do
        let x ← σ.op t a
        let y ← σ.op te e
        pure (σ.def st.res (.insert is x y))
    | .extractelement (.mk t v) (.mk ti i) => do
      let x ← σ.op t v
      let y ← σ.op ti i
      pure (σ.def st.res (.eltAt lbl pc x y))
    | .insertelement (.mk t v) (.mk te e) (.mk ti i) =>
      -- into a constant its type gives: the node of the constant, then the `insertelement` into it
      if tyConst v then do
        let y ← σ.op te e
        let z ← σ.op ti i
        pure ((σ.def none (.constAt lbl pc 0)).def st.res
          (.insEltAt lbl pc (.node σ.nodes.length) y z))
      else do
        let x ← σ.op t v
        let y ← σ.op te e
        let z ← σ.op ti i
        pure (σ.def st.res (.insEltAt lbl pc x y z))
    | .gep _ _ (.mk (.ptr as) b) [.mk ti i] => if SEff.allocates σ.effs then
        -- after an `alloca`: on the memory the effects before it make
        if σ.effs.all (·.before σ.nodes.length) then match b with
          | .glob _ => do
            let xi ← σ.op ti i
            pure ((σ.def none (.globalAt lbl pc 0)).def st.res
              (.gepAfter lbl pc (.node σ.nodes.length) xi σ.effs))
          | _ => do
            let xi ← σ.op ti i
            let xb ← σ.op (.ptr as) b
            pure (σ.def st.res (.gepAfter lbl pc xb xi σ.effs))
        else none
      else match b with
      -- on a global: the node of its pointer, then the `getelementptr` on that node
      | .glob _ => do
        let xi ← σ.op ti i
        pure ((σ.def none (.globalAt lbl pc 0)).def st.res
          (.gep lbl pc (.node σ.nodes.length) xi))
      | _ => do
        let xi ← σ.op ti i
        let xb ← σ.op (.ptr as) b
        pure (σ.def st.res (.gep lbl pc xb xi))
    | .gep _ _ (.mk (.ptr as) b) idx => if SEff.allocates σ.effs then
        -- after an `alloca`: on the memory the effects before it make
        if σ.effs.all (·.before σ.nodes.length) then do
          let ys ← idx.mapM fun | .mk t v => σ.op t v
          let xb ← σ.op (.ptr as) b
          pure (σ.def st.res (.gepNAfter lbl pc xb ys σ.effs))
        else none
      else do
      -- other than one index, on a base that is not a global (`SState.op` gives none at one)
      let ys ← idx.mapM fun | .mk t v => σ.op t v
      let xb ← σ.op (.ptr as) b
      pure (σ.def st.res (.gepN lbl pc xb ys))
    | .load _ _ (.mk (.ptr as) p) _ => if σ.stored then
        -- after a store: the `load` from the memory the effects before it make (on a global, on
        -- the node of its pointer)
        if σ.effs.all (·.before σ.nodes.length) then match p with
          | .glob _ => pure { (σ.def none (.globalAt lbl pc 0)).def st.res
              (.loadAfter lbl pc (.node σ.nodes.length) σ.effs) with
                effs := σ.effs ++ [.load lbl pc (.node σ.nodes.length)] }
          | _ => do
            let x ← σ.op (.ptr as) p
            pure { σ.def st.res (.loadAfter lbl pc x σ.effs) with
              effs := σ.effs ++ [.load lbl pc x] }
        else none
      else match p with
      -- on a global: the node of its pointer, then the `load` on that node
      | .glob _ => pure { (σ.def none (.globalAt lbl pc 0)).def st.res
          (.load lbl pc (.node σ.nodes.length)) with
            effs := σ.effs ++ [.load lbl pc (.node σ.nodes.length)] }
      | _ => do
        let x ← σ.op (.ptr as) p
        pure { σ.def st.res (.load lbl pc x) with effs := σ.effs ++ [.load lbl pc x] }
    | .store _ (.mk t v) (.mk (.ptr as) p) _ => match p with
      -- on a global: the node of its pointer, then the `store` on that node
      | .glob _ => do
        let x ← σ.op t v
        pure { σ.def none (.globalAt lbl pc 1) with
          effs := σ.effs ++ [.store lbl pc x (.node σ.nodes.length)], stored := true }
      -- a `zeroinitializer`, `undef` or `poison`: the node of its value, then the `store` of
      -- that node
      | _ => if tyConst v then do
          let y ← σ.op (.ptr as) p
          pure { σ.def none (.constAt lbl pc 0) with
            effs := σ.effs ++ [.store lbl pc (.node σ.nodes.length) y], stored := true }
        else do
          let x ← σ.op t v
          let y ← σ.op (.ptr as) p
          pure { σ with effs := σ.effs ++ [.store lbl pc x y], stored := true }
    | .fbin op fm t a b => match t.elt with
      | .fp ft => if !contract && op == .fmul && fm.contract then none else do
        let x ← σ.op t a
        let y ← σ.op t b
        pure (σ.def st.res (.fbinOf op fm ft n x y (x.factors σ.nodes) (y.factors σ.nodes)))
      | _ => none
    | .call fm ty (.fn g) [] => match P.module.funcs.find? (·.name == g) with
      | some fn => match P.intrinsics.lookup g with
        | some (.sreg r d) =>
          if (fm == {}) && fn.blocks.isEmpty && (fn.callPreBad fm ty []).isNone &&
              (fn.check P.module (some (.sreg r d))).isOk then
            some (σ.def st.res (.call lbl pc))
          else none
        | some .laneid =>
          if (fm == {}) && fn.blocks.isEmpty && (fn.callPreBad fm ty []).isNone &&
              (fn.check P.module (some .laneid)).isOk then
            some (σ.def st.res (.call lbl pc))
          else none
        | some .griddepWait =>
          -- grid dependency control, which does nothing in the semantics (`intrinsic`: a launch
          -- is an isolated grid, TRUST T19): no node and no effect
          if (fm == {}) && fn.blocks.isEmpty && (fn.callPreBad fm ty []).isNone &&
              (fn.check P.module (some .griddepWait)).isOk then
            some σ
          else none
        | some .griddepLaunch =>
          if (fm == {}) && fn.blocks.isEmpty && (fn.callPreBad fm ty []).isNone &&
              (fn.check P.module (some .griddepLaunch)).isOk
          then some σ
          else none
        -- another intrinsic with no arguments (`llvm.stepvector`, `llvm.trap`): `SNode.callAt`
        | _ => do
          let xs ← σ.argsOps P fm ty g []
          pure (σ.def st.res (.callAt lbl pc n xs))
      | none => none
    -- `select` at the first operand's type `t`, as `exec` evaluates both operands; not one
    -- `selectBad` refuses (its flags, its condition's type, its arms' types), which `Func.check`
    -- refuses too; at a floating-point type (`Ty.floating`), not one with an arm that may carry
    -- `fmul contract` operands (`SState.noProd`), which `exec` forwards (`selectProd`) and the
    -- node does not
    | .select fm (.mk ct c) (.mk t a) (.mk t' b) => if (selectBad fm ct t t').isSome then none
      else do
        let x ← σ.op ct c
        let y ← σ.op t a
        let z ← σ.op t b
        if t.floating && !(σ.noProd y && σ.noProd z) then
          -- an arm that is a register at the block entry: `SNode.selectR`, whose value checks
          -- that the result carries no `fmul contract` operands; not an `fmul contract` node's
          if σ.armOk y && σ.armOk z then pure (σ.def st.res (.selectR t x y z)) else none
        else pure (σ.def st.res (.select t x y z))
    | .call fm ty (.fn g) [(.mk ta a, []), (.mk tb b, [])] =>
      match P.module.funcs.find? (·.name == g), P.intrinsics.lookup g, σ.op ta a, σ.op tb b with
      -- a scalar integer maximum or minimum on two operands `SState.op` takes: `SNode.minmax`
      | some fn, some (.minmax sg mx (.int w)), some x, some y =>
        if (fm == {}) && fn.blocks.isEmpty && fn.retAttrs.isEmpty && fn.params.length == 2 &&
            fn.params.all (·.attrs.isEmpty) &&
            (fn.callPreBad fm ty [(.mk ta a, []), (.mk tb b, [])]).isNone &&
            (fn.check P.module (some (.minmax sg mx (.int w)))).isOk then
          pure (σ.def st.res (.minmax sg mx x y))
        else do
          let xs ← σ.argsOps P fm ty g [(.mk ta a, []), (.mk tb b, [])]
          pure (σ.def st.res (.callAt lbl pc n xs))
      -- another intrinsic with two arguments (`llvm.vector.extract`, `llvm.ctlz`, `llvm.cttz`, a
      -- vector maximum or minimum, one on a closed constant): `SNode.callAt`
      | _, _, _, _ => do
        let xs ← σ.argsOps P fm ty g [(.mk ta a, []), (.mk tb b, [])]
        pure (σ.def st.res (.callAt lbl pc n xs))
    -- a lifetime marker (`SState.lifeAt`), with the `alloca` flag: the effect that makes its
    -- block live or dead; the loads after it read the memory the effects make (`stored`), and the
    -- `getelementptr`s, `icmp`s and `ptrtoint`s after it read it too (`SEff.allocates`); a
    -- lifetime marker on `poison` (`SState.lifeNoop`), with or without the flag: no node and no
    -- effect; a call of another intrinsic whose value its arguments alone give
    -- (`llvm.vector.reduce.and`): `SNode.callAt`
    | .call fm ty (.fn g) args => match σ.lifeAt P st with
      | some (start, x) => if σ.alloca then
          pure { σ with effs := σ.effs ++ [.live lbl pc x start], stored := true }
        else none
      | none => if SState.lifeNoop P st then some σ else do
        let xs ← σ.argsOps P fm ty g args
        pure (σ.def st.res (.callAt lbl pc n xs))
    | .alloca _ cnt _ => if σ.alloca then do
        -- the pointer to the new block, then the effect that makes it
        let c ← σ.count cnt
        pure { σ.def st.res (.fresh n) with effs := σ.effs ++ [.alloca lbl pc n c], stored := true }
      else none
    -- an instruction whose operands alone give its value (`fneg`, `fcmp`, `shufflevector`):
    -- `SNode.callAt` (`SState.pureStep`)
    | _ => σ.pureStep lbl pc n st
  else none

/-- Statements `sts` from position `p0 + n` of block `lbl`, `n` statements after the entry, with
`fmul contract` in the fragment when `contract` (`SState.stmt`). -/
def SState.run (contract : Bool) (P : Program) (lbl p0 : Nat) :
    List Stmt → Nat → SState → Option SState
  | [], _, σ => some σ
  | st :: sts, n, σ => match σ.stmt P lbl (p0 + n) n st contract with
    | some σ' => SState.run contract P lbl p0 sts (n + 1) σ'
    | none => none

/-- Where a block ends. -/
inductive Exit where
  /-- A branch to block `d`. -/
  | br (d : Nat)
  /-- A branch on condition `c`: to `d` if its bit is set, else to `e`. -/
  | cond (c : SVal) (d e : Nat)
  /-- `ret void`. -/
  | ret
  /-- A branch on condition `c` into blocks that start with `phi`s: to `d` if its bit is set,
  else to `e`; the step sets the target's `phi`s (`enter`). A `br` has `c = .int 1 1` and
  `d = e`. -/
  | phi (c : SVal) (d e : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- Block `d` of `fn` exists and starts without a `phi`. -/
def entersAt (fn : Func) (d : Nat) : Bool :=
  match fn.blocks.find? (·.label == d) with
  | some b => (b.stmts.toList.takeWhile (·.inst matches .phi _ _)).isEmpty
  | none => false

/-- The number of `phi`s at the head of block `d` of `fn` (0 when `fn` has no block `d`): the
position at which `enter` enters `d`. -/
def phiCount (fn : Func) (d : Nat) : Nat :=
  match fn.blocks.find? (·.label == d) with
  | some b => (b.stmts.toList.takeWhile (·.inst matches .phi _ _)).length
  | none => 0

/-- The float constant node of typed operand `a`: `SNode.flit ft lit` for the float constant
`lit` at float type `ft`, else `none`. -/
def SNode.litOf : TValue → Option SNode
  | .mk (.fp ft) (.float lit) => some (.flit ft lit)
  | _ => none

/-- The typed operands for block `lbl` of the `phi`s at the head of block `d` of `fn` (empty
when `fn` has no block `d`): the operands `SState.phiConds` takes for the edge `lbl → d`. -/
def edgeOps (fn : Func) (lbl d : Nat) : List TValue :=
  match fn.blocks.find? (·.label == d) with
  | some b => (b.stmts.toList.takeWhile (·.inst matches .phi _ _)).flatMap fun st =>
    match st.inst with
    | .phi t inc => match inc.find? (·.2 == lbl) with
      | some (v, _) => [⟨t, v⟩]
      | none => []
    | _ => []
  | none => []

/-- The blocks terminator `tm` branches to: `d` for `br d`, `d` and `e` for `br i1 c, d, e`,
none for the others. -/
def termDests : Term → List Nat
  | .br d => [d]
  | .condBr _ d e => [d, e]
  | _ => []

/-- The float constant nodes of block `b` (label `lbl`) of `fn` from position `p0`: one
`SNode.flit` per distinct float constant among the operands of its statements from `p0` and the
operands for `lbl` of the `phi`s of the blocks its terminator branches to, in order of first
occurrence. -/
def litNodes (fn : Func) (lbl p0 : Nat) (b : LLVM.Block) : List SNode :=
  (((b.stmts.toList.drop p0).flatMap (·.inst.operands) ++
      (termDests b.term).flatMap (edgeOps fn lbl)).filterMap SNode.litOf).eraseDups

/-- The constant nodes of the edges of terminator `tm` of block `lbl` of `fn`: for each block `d`
the terminator branches to and each `phi` at the head of `d`, at position `pc`, whose operand for
`lbl` (the first, as `enter` takes it) is a constant its type alone gives (`tyConst`:
`zeroinitializer`, `undef` or `poison`), the node `SNode.constAt d pc i` of that operand, `i` its
index among the `phi`'s operands (`Inst.operands`), without repeats. `SState.phiOp` finds them. -/
def edgeConsts (fn : Func) (lbl : Nat) (tm : Term) : List SNode :=
  ((termDests tm).flatMap fun d => match fn.blocks.find? (·.label == d) with
    | some b => (b.stmts.toList.takeWhile (·.inst matches .phi _ _)).zipIdx.filterMap
        fun (st, pc) => match st.inst with
          | .phi _ inc => match inc.findIdx? (·.2 == lbl) with
            | some i => match inc[i]? with
              | some (v, _) => if tyConst v then some (.constAt d pc i) else none
              | none => none
            | none => none
          | _ => none
    | none => []).eraseDups

/-- The constant nodes of the statements of block `b` (label `lbl`) from position `p0`: for each
operand `i` (`Inst.operands`) of the statement at position `pc` that is a cast constant expression
of a global (`Value.globCast`), the node `SNode.constAt lbl pc i`, in order. `SState.opAt` finds
them. -/
def stmtConsts (lbl p0 : Nat) (b : LLVM.Block) : List SNode :=
  (b.stmts.toList.zipIdx.drop p0).flatMap fun (st, pc) =>
    st.inst.operands.zipIdx.filterMap fun
      | (.mk _ w, i) => if w.globCast then some (.constAt lbl pc i) else none

/-- The state at the entry of block `b` (label `lbl`) of `fn` from position `p0`: `SState.init`
with the table of the block's float constants (`litNodes`), which `SState.op` refers to, then the
constant nodes of its edges (`edgeConsts`), which `SState.phiOp` refers to, and of its statements
(`stmtConsts`), which `SState.opAt` refers to. -/
def SState.start (fn : Func) (lbl p0 : Nat) (b : LLVM.Block) : SState :=
  { SState.init with
    nodes := litNodes fn lbl p0 b ++ edgeConsts fn lbl b.term ++ stmtConsts lbl p0 b }

/-- Two constants that their type alone gives (`tyConst`) are the same one. -/
def tyConstEq : Value → Value → Bool
  | .zero, .zero | .undef, .undef | .poison, .poison => true
  | _, _ => false

/-- **Whether `zeroinitializer` of a type is a value `Layout.zero` gives**, read without
recursion: an integer, float or pointer type, or a vector or an array of one
(`Kernel.zeroTy_zero`); `false` for every other type. -/
def Kernel.zeroTy : Ty → Bool
  | .int _ | .fp _ | .ptr _ => true
  | .vec _ t | .arr _ t => match t with
    | .int _ | .fp _ | .ptr _ => true
    | _ => false
  | _ => false

/-- Node `nd` is a constant's node `SNode.constAt l pc i` whose operand in `fn` (operand `i` of
the statement at position `pc` of block `l`, `Inst.operands`) is the constant `v` at type `t`, one
its type alone gives (`tyConst`), a `zeroinitializer` only at a type `Kernel.zeroTy` accepts. -/
def SNode.constIs (fn : Func) (t : Ty) (v : Value) : SNode → Bool
  | .constAt l pc i => match (fn.stmtAt l pc).bind (·.inst.operands[i]?) with
    | some (.mk t' w) => decide (t' = t) && tyConstEq w v && (!(v matches .zero) || Kernel.zeroTy t)
    | none => false
  | _ => false

/-- The entry of a `phi`'s operand `v` of type `t` on an edge of function `fn`: `SState.op`'s, else
for a constant its type alone gives the first node of the table that `SNode.constIs` names it by
(`SState.start` puts one per such operand of the block's edges, `edgeConsts`). -/
def SState.phiOp (fn : Func) (σ : SState) (t : Ty) (v : Value) : Option SVal :=
  (σ.op t v).or ((σ.nodes.findIdx? (SNode.constIs fn t v)).map .node)

/-- The exit of terminator `tm` from state `σ`, with its obligations. -/
def SState.exit (fn : Func) (σ : SState) : Term → Option (Exit × List Cond)
  | .br d => if entersAt fn d then some (.br d, []) else none
  | .condBr cv d e => match σ.op (.int 1) cv with
    | some x => if entersAt fn d && entersAt fn e then some (.cond x d e, [.bool x]) else none
    | none => none
  | .ret none => some (.ret, [])
  | _ => none

/-- The obligations of the edge from block `lbl` into block `d` of `fn`, from state `σ`: for
each `phi` at the head of `d`, its metadata passes `checkMd` and its operand for `lbl` has an
entry (`SState.op`: a register, an integer constant or a float constant's node) that evaluates
(`Cond.ok`), or a constant its type alone gives with a node of the table (`SState.phiOp`). `none`
when `fn` has no block `d` or a `phi` has no such operand. -/
def SState.phiConds (fn : Func) (σ : SState) (lbl d : Nat) : Option (List Cond) :=
  match fn.blocks.find? (·.label == d) with
  | some b => (b.stmts.toList.takeWhile (·.inst matches .phi _ _)).mapM fun st =>
    if st.checkMd.isOk then
      match st.inst with
      | .phi t inc => match inc.find? (·.2 == lbl) with
        | some (v, _) => (σ.phiOp fn t v).map .ok
        | none => none
      | _ => none
    else none
  | none => none

/-- The exit of terminator `tm` of block `lbl` into blocks with `phi`s, from state `σ`, with
its obligations: `br` gives `.phi (.int 1 1) d d` and the edge's obligations
(`SState.phiConds`); `br i1` gives `.phi x d e`, the obligation that `x` is a word and both
edges' obligations. -/
def SState.phiExit (fn : Func) (lbl : Nat) (σ : SState) : Term → Option (Exit × List Cond)
  | .br d => (σ.phiConds fn lbl d).map fun cs => (.phi (.int 1 1) d d, cs)
  | .condBr cv d e => match σ.op (.int 1) cv, σ.phiConds fn lbl d, σ.phiConds fn lbl e with
    | some x, some cd, some ce => some (.phi x d e, .bool x :: cd ++ ce)
    | _, _, _ => none
  | _ => none

/-- The exit of terminator `tm` of block `lbl` from state `σ`, with its obligations:
`SState.exit`'s, else `SState.phiExit`'s. -/
def SState.exitAt (fn : Func) (lbl : Nat) (σ : SState) (tm : Term) :
    Option (Exit × List Cond) :=
  (σ.exit fn tm).or (σ.phiExit fn lbl tm)

/-- `SState.phiExit` for the edge into block `d₀` only: `br i1` gives `.phi x d e`, the
obligation that `x` is a word and the obligations of the edge into `d₀` (`SState.phiConds`), not
those of the other edge; other terminators give `SState.phiExit`'s. Sound when the exit goes to
`d₀` (`Exit.dest`; `SState.exitTo_sound`), so a `phi` operand of the untaken edge that is outside
the fragment (an `undef`, say) does not refuse the block. -/
def SState.phiExitTo (fn : Func) (lbl d₀ : Nat) (σ : SState) (tm : Term) :
    Option (Exit × List Cond) :=
  match tm with
  | .condBr cv d e => match σ.op (.int 1) cv, σ.phiConds fn lbl d₀ with
    | some x, some c₀ => some (.phi x d e, .bool x :: c₀)
    | _, _ => none
  | _ => σ.phiExit fn lbl tm

/-- `SState.exitAt` for the edge into block `d₀` only: `SState.exit`'s, else
`SState.phiExitTo`'s. -/
def SState.exitTo (fn : Func) (lbl d₀ : Nat) (σ : SState) (tm : Term) :
    Option (Exit × List Cond) :=
  (σ.exit fn tm).or (σ.phiExitTo fn lbl d₀ tm)

/-- A block summary: the node table (in order), the registers the block sets with their entries
(latest first), its memory effects, its obligations, its exit, and the number of statements it
runs. -/
structure Summary where
  /-- The summary from its node table, register entries, memory effects, obligations, exit and
  number of statements. -/
  mk ::
  /-- The node table, in order. -/
  nodes : List SNode
  /-- The registers set, latest first, with their entries. -/
  regs : List (Nat × SVal)
  /-- The memory effects, in order. -/
  effs : List SEff
  /-- The obligations. -/
  obls : List Cond
  /-- The exit. -/
  exit : Exit
  /-- The number of statements run, from the entry position to the terminator. -/
  len : Nat
  deriving DecidableEq, Repr, Inhabited

/-- The summary of block `lbl` of `fn` from position `p0`, run from the state with the block's
float constants (`SState.start`) and the checker's `alloca` flag (`SState.alloca`) set to
`alloca`, with the exit and its obligations from exit function `ex` at the final state and the
terminator, with `fmul contract` in the fragment when `contract` (`SState.stmt`). With the flag on
the checker takes `alloca` (a pointer node `SNode.fresh` and an effect `SEff.alloca`, with or
without a count), and after one these statements read the memory the effects before them make,
not the entry memory: `icmp` on integers (`SNode.icmpAfter`), `ptrtoint` and `addrspacecast`
(`SNode.castAfter`), `getelementptr` with one index, on a register or a global
(`SNode.gepAfter`), or with any other number of indices (`SNode.gepNAfter`), and `load`
(`SNode.loadAfter`, as after a `store`). It
refuses each of them when an operand of an effect before it refers to a node at or after the
statement's (`SEff.before`). With the flag off it refuses `alloca`. -/
def summarizeAt (alloca : Bool) (P : Program) (fn : Func) (lbl p0 : Nat)
    (ex : SState → Term → Option (Exit × List Cond)) (contract : Bool := false) :
    Option Summary :=
  match fn.blocks.find? (·.label == lbl) with
  | some b => match SState.run contract P lbl p0 (b.stmts.toList.drop p0) 0
      { SState.start fn lbl p0 b with alloca } with
    | some σ => match ex σ b.term with
      | some (x, cs) => some ⟨σ.nodes, σ.regs, σ.effs, cs ++ .mem σ.effs :: σ.obls, x,
          (b.stmts.toList.drop p0).length⟩
      | none => none
    | none => none
  | none => none

/-- The summary of block `lbl` of `fn` from position `p0` with the `alloca` flag off, as
`SState.start` leaves it (`summarizeAt false`). -/
def summarizeWith (P : Program) (fn : Func) (lbl p0 : Nat)
    (ex : SState → Term → Option (Exit × List Cond)) (contract : Bool := false) :
    Option Summary :=
  summarizeAt false P fn lbl p0 ex contract

/-- The summary of block `lbl` of `fn` from position `p0` (`summarizeWith`, the exit from
`SState.exitAt`). -/
def summarize (P : Program) (fn : Func) (lbl p0 : Nat) : Option Summary :=
  summarizeWith P fn lbl p0 fun σ tm => σ.exitAt fn lbl tm

/-- **The block checker with the `alloca` flag**: `summarizeAt alloca` gives summary `S` (with
`fmul contract` in the fragment when `contract`), and the obligations of `S` are the first
conditions of `ds` (`Block.soundAt`). -/
def coversAt (alloca : Bool) (P : Program) (fn : Func) (lbl p0 : Nat)
    (ex : SState → Term → Option (Exit × List Cond)) (ds : List Cond) (S : Summary)
    (contract : Bool := false) : Bool :=
  match summarizeAt alloca P fn lbl p0 ex contract with
  | some S' => decide (S' = S) && S.obls.isPrefixOf ds
  | none => false

/-- The block checker with exit function `ex`: `coversAt` with the `alloca` flag off, so
`summarizeWith` gives summary `S` and the obligations of `S` are the first conditions of
`ds`. -/
def coversWith (P : Program) (fn : Func) (lbl p0 : Nat)
    (ex : SState → Term → Option (Exit × List Cond)) (ds : List Cond) (S : Summary)
    (contract : Bool := false) : Bool :=
  coversAt false P fn lbl p0 ex ds S contract

/-- **The block checker.** `summarize` gives summary `S`, and the obligations of `S` are the
first conditions of `ds` (`coversWith`, the exit from `SState.exitAt`). -/
def covers (P : Program) (fn : Func) (lbl p0 : Nat) (ds : List Cond) (S : Summary) : Bool :=
  coversWith P fn lbl p0 (fun σ tm => σ.exitAt fn lbl tm) ds S

/-- **The block checker for one edge**: `covers` with the obligations of the edge into block `d₀`
only (`coversWith`, the exit from `SState.exitTo`), for a block whose exit goes to `d₀`
(`Block.sound_to`). -/
def coversTo (P : Program) (fn : Func) (lbl p0 d₀ : Nat) (ds : List Cond) (S : Summary) : Bool :=
  coversWith P fn lbl p0 (fun σ tm => σ.exitTo fn lbl d₀ tm) ds S

/-- The summary of block `lbl` of `fn` from position `p0` with `fmul contract` in the fragment
(`summarizeWith` with `contract`, the exit from `SState.exitAt`). -/
def summarizeC (P : Program) (fn : Func) (lbl p0 : Nat) : Option Summary :=
  summarizeWith P fn lbl p0 (fun σ tm => σ.exitAt fn lbl tm) true

/-- **The block checker with `fmul contract`**: `summarizeC` gives summary `S`, and the
obligations of `S` are the first conditions of `ds` (`coversWith` with `contract`; sound by
`Block.soundC`, whose frame products are `regProdIn`'s). -/
def coversC (P : Program) (fn : Func) (lbl p0 : Nat) (ds : List Cond) (S : Summary) : Bool :=
  coversWith P fn lbl p0 (fun σ tm => σ.exitAt fn lbl tm) ds S true

end MojoProof.Sym
