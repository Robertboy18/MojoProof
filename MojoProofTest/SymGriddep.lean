import MojoProofTest.SymLifetime

/-!
# Grid dependency control in the block checker

A call of `llvm.nvvm.griddepcontrol.wait` or `llvm.nvvm.griddepcontrol.launch.dependents` with no
arguments and no fast-math flags, of a declaration without blocks whose attributes `Func.check`
accepts, is in the block checker's fragment (`SState.stmt`): it adds no node and no effect, as
the semantics' call does nothing (`intrinsic`'s case, MojoProof/Sem/Thread.lean: a launch is an
isolated grid), and the case of `SState.stmt_sound` is by `exec_griddep`
(MojoProof/Sym/Exec.lean). The instructions need sm_90 or higher (PTX ISA 9.5 section
9.7.15.14, Target ISA Notes): `Func.check` refuses a defined function of a module that calls one
when the module's target-cpu is lower or not known (`Func.targetBad`), and with it `Grid.start`
refuses the launch. The kernels are LLVM text (`gdText`: one `i32` parameter, so its entry block
is `%1`, both calls around an `add`, `ret void`, the declarations as the corpus writes them),
parsed and checked by the importer; the obligations are evaluated at thread 0 of a launch of one
thread from the empty memory with the argument 5 (`entryV`), and the interpreter's steps from the
same launch are the cross-check (`run`). Tests, all by evaluation:

* `gd90` (target-cpu sm_90a): the block checker gives the summary of block `%1` with one node
  (the `add`) and no effect, its two obligations hold at the launch, the checker accepts it with
  its own obligations (`coversAt false`), and the interpreter's steps reach the end.
* `gd80` (target-cpu sm_80): `Func.check` refuses the kernel with its message, and so does
  `Grid.start`; the block checker still gives the summary, since it checks the declarations
  (`Func.check` of a declaration does not read the target), not the kernel, which the launch
  checks.

The importer's program (`prog`), the kernel (`kern`), the messages (`faultStr`, `condMsg`) and
the step count (`runMsg`) are MojoProofTest/SymLifetime.lean's. Each test is of one program; the
obligations are of one context, thread and memory.
-/

namespace MojoProofTest.SymGriddep

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (prog kern faultStr condMsg runMsg)

/-- The kernel `@k(i32 %0)` at target-cpu `cpu`: `griddepcontrol.wait`, `%2 = add i32 %0, 1`,
`griddepcontrol.launch.dependents`, `ret void`, with the two declarations and the corpus's
attribute group for them. -/
def gdText (cpu : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++
  "  call void @llvm.nvvm.griddepcontrol.wait()\n  %2 = add i32 %0, 1\n" ++
  "  call void @llvm.nvvm.griddepcontrol.launch.dependents()\n  ret void\n}\n" ++
  "declare void @llvm.nvvm.griddepcontrol.wait() #1\n" ++
  "declare void @llvm.nvvm.griddepcontrol.launch.dependents() #1\n" ++
  s!"attributes #0 = \{ \"target-cpu\"=\"{cpu}\" }\nattributes #1 = \{ nounwind }\n"

/-- The kernel at `sm_90a`. -/
def gd90 : String := gdText "sm_90a"

/-- The kernel at `sm_80`. -/
def gd80 : String := gdText "sm_80"

-- The importer accepts both texts.
#guard [gd90, gd80].all fun s => (prog s) matches .ok _

/-- The label of `@k`'s entry block. -/
def entryLabel (s : String) : Option Nat := do
  let (_, K) ← kern s
  let b ← K.blocks[0]?
  pure b.label

-- the entry block of a kernel with one parameter is `%1`
#guard entryLabel gd90 == some 1

/-- The block checker's summary of `@k`'s entry block from its first statement, with the
`alloca` flag off and the exit function `SState.exitAt`. -/
def summ (s : String) : Option Summary := do
  let (P, K) ← kern s
  let l ← entryLabel s
  summarizeAt false P K l 0 fun σ tm => σ.exitAt K l tm

/-- Thread 0 of the launch of `@k` as one thread (`Launch.one`) with the argument 5 from the
empty memory, with the skeleton choices the identity and the payload choices `oracle` (every
one 0 by default): its context, thread and the memory, or the launch's fault. -/
def launch (s : String) (oracle : Nat → Nat → Nat := fun _ _ => 0) :
    Except String (Ctx × Thread × Mem) := do
  let some (P, K) := kern s | throw "no kernel"
  match Grid.start P K Launch.one [.bits 32 5] {} (fun i => i) oracle with
  | .error e => throw s!"Grid.start: {faultStr e}"
  | .ok r =>
    let g : Grid := r.1
    match g.threads[0]? with
    | some (Status.run t) => pure (r.2 0, t, g.mem)
    | _ => throw "no running thread"

/-- The entry valuation of thread 0's frame at the launch (`launch`). -/
def entryV (s : String) (oracle : Nat → Nat → Nat := fun _ _ => 0) :
    Except String Valuation := do
  let (c, t, m) ← launch s oracle
  let f :: _ := t.frames | throw "no frame"
  pure (Valuation.entry c t.k m f)

/-- The summary's obligations of text `s` at the launch (`entryV`), each by `condMsg`. -/
def oblMsgs (s : String) (oracle : Nat → Nat → Nat := fun _ _ => 0) :
    Except String (List String) := do
  let some S := summ s | throw "no summary"
  let V ← entryV s oracle
  pure (S.obls.map (condMsg V (vals V S.nodes)))

/-- The interpreter's run of thread 0 from the launch (`launch`), at most 20 steps. -/
def run (s : String) (oracle : Nat → Nat → Nat := fun _ _ => 0) : String :=
  match launch s oracle with
  | .ok (c, t, m) => runMsg c 20 t m
  | .error e => e

/-! ### Accepted: sm_90a -/

/-- info: some (1, 0, 3) -/
#guard_msgs in
#eval (summ gd90).map fun S => (S.nodes.length, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern gd90, entryLabel gd90, summ gd90 with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

/-- info: Except.ok ["ok", "ok"] -/
#guard_msgs in
#eval oblMsgs gd90

/-- info: "done at step 3" -/
#guard_msgs in
#eval run gd90

/-! ### Refused at the launch: sm_80 -/

/--
info: some (Except.error (MojoProof.Sem.Fault.unsupported
  "@llvm.nvvm.griddepcontrol.wait in @k, whose PTX instruction requires sm_90 or higher (PTX ISA
  9.5 section 9.7.15.14, Target ISA Notes), where the module's target-cpu is sm_80"))
-/
#guard_msgs (whitespace := lax) in
#eval (kern gd80).map fun (P, K) => K.check P.module

/--
info: "Grid.start: unsupported: @llvm.nvvm.griddepcontrol.wait in @k, whose PTX instruction
  requires sm_90 or higher (PTX ISA 9.5 section 9.7.15.14, Target ISA Notes), where the module's
  target-cpu is sm_80"
-/
#guard_msgs (whitespace := lax) in
#eval run gd80

-- the block checker checks the declarations, not the kernel: it gives the summary at `sm_80` too
#guard (summ gd80).isSome

end MojoProofTest.SymGriddep
