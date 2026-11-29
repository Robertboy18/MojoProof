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
size (`Ty.noSize`); and the data layout is one the semantics implements
(`MojoProof.Sem.Layout.parse`). The result is a `Program`: the module,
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
of known size", "alloca": the type "may be any sized type"). Errors name the offending callee,
the assembly's template and constraints, for a recognized form the check that fails, the
branching block and the entry block, the entry block with a `phi`, and the instruction and type
with no size, each with its function. -/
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
      for s in b.stmts do
        if let some (n, t) := s.inst.accessTy then
          if t.noSize then
            throw s!"{n} of type {Printer.ty t}, which has no size, in '@{f.name}'"
  let kernels := m.funcs.toList.filter (·.cconv == some "ptx_kernel") |>.map (·.name)
  return { module := m, sha256 := sha, layout, intrinsics, kernels }

/-- Import the kernel text `bytes`: digest, parse, check. -/
def importBytes (bytes : ByteArray) : Except String Program := do
  (← parse bytes).check (SHA256.hex bytes)

/-- Import a kernel file. -/
def importFile (path : System.FilePath) : IO (Except String Program) :=
  return importBytes (← IO.FS.readBinFile path)

end MojoProof.LLVM
