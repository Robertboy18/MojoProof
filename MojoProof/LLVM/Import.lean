import MojoProof.LLVM.Parser
import MojoProof.LLVM.Printer
import MojoProof.LLVM.Intrinsic
import MojoProof.LLVM.Asm
import MojoProof.Util.SHA256
import MojoProof.Sem.Layout

/-!
# Import: parse and check a kernel file

`importFile` reads a kernel file, records its SHA-256, parses it (refusing every construct outside
the subset by name, `MojoProof.LLVM.Parser`) and checks closure: every called function is defined
in the module or is a declaration that `Intrinsic.ofDecl` recognizes as a supported intrinsic, and
every call of inline assembly is of a form `AsmCall.ofText?` recognizes, with the operands
`AsmCall.checkCall` accepts (MojoProof/LLVM/Asm.lean: the two `cp.async` copies of the multistage
GEMM kernels, which the semantics refuses to execute); no terminator branches to its function's
entry block (the first block, which LLVM's verifier allows no predecessors) and no entry block
starts with a `phi` (LangRef, "Functions"); no `load`, `store` or `alloca` is of a type with no
size (`Ty.noSize`), nor any operand, result, `getelementptr` source type, parameter, parameter type
attribute or global (`Inst.sizedTys`, `Term.sizedTys`), nor any type written inside a constant
operand or a global's initializer (`TValue.tys`); and the data layout is one the semantics
implements (`MojoProof.Sem.Layout.parse`). The result is a `Program`: the module,
its digest, its data layout, the recognized intrinsic of every declaration, and the kernel entry
points.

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

/-- Check closure of a parsed module and build the program: every called function is defined or
a recognized intrinsic, every inline assembly call is of a form `AsmCall.ofText?` recognizes and
passes `AsmCall.checkCall`, no terminator (`br`, conditional `br`, `switch`) has its function's
entry block, the first block, as a target (LLVM's verifier: the entry block has no predecessors),
no entry block has a `phi` (LangRef, "Functions": "The first basic block in a function is special
in two ways: it is immediately executed on entrance to the function, and it is not allowed to have
predecessor basic blocks (i.e., there can not be any branches to the entry block of a function).
Because the block can have no predecessors, it also cannot have any PHI nodes."), and no `load`,
`store` or `alloca` is of a type with no size (`Ty.noSize`; LangRef, "store": "Only values of
first class types of known size ... can be stored", "load": the type "must be a first class type
of known size", "alloca": the type "may be any sized type"), nor is any type of `Inst.sizedTys`
or `Term.sizedTys` (which hold the types written inside constant operands, `TValue.tys`), a
parameter's type or the type of its `byval(T)`-like attribute, a global's type, or a type written
inside a global's initializer (`Value.tys`) (LangRef, "Array Type": the element type is "any type
with a size", so `[0 x void]` has none; "Void Type": `void` "has no size"). Metadata operands are
not checked. Errors name the offending callee, the assembly's template and constraints, for a
recognized form the check that fails, the branching block and the entry block, the entry block
with a `phi`, and the instruction, operand or result (a type inside a constant operand is the
operand's, with its block and statement number), terminator operand (with its block), parameter,
global or global's initializer and the type with no size, each with its function. -/
def Module.check (m : Module) (sha : String) : Except String Program := do
  let layout ← Sem.Layout.parse (m.datalayout.getD "")
  let defs := m.funcs.toList.filter (fun f => !f.blocks.isEmpty) |>.map (·.name)
  let intrinsics ← m.funcs.toList.filter (·.blocks.isEmpty) |>.mapM fun f =>
    match Intrinsic.ofDecl f.name f.ret (f.params.map (·.ty)) with
    | some i => pure (f.name, i)
    | none => throw s!"unsupported intrinsic '@{f.name}' (declared, not defined)"
  let dests : Term → List Nat := fun
    | .br d => [d] | .condBr _ d e => [d, e] | .switch _ _ d cs => d :: cs.map (·.2)
    | .ret _ | .unreachable => []
  for f in m.funcs do
    for c in f.callees do
      match c with
      | .fn n =>
        unless defs.contains n || intrinsics.any (·.1 == n) do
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
        if (dests b.term).contains e.label then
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
  for g in m.globals do
    if g.ty.noSize then
      throw s!"global '@{g.name}' of type {Printer.ty g.ty}, which has no size"
    for t in (g.init.map Value.tys).getD [] do
      if t.noSize then
        throw s!"initializer of global '@{g.name}' holds type {Printer.ty t}, which has no size"
  let kernels := m.funcs.toList.filter (·.cconv == some "ptx_kernel") |>.map (·.name)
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
