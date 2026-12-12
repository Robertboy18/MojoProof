import MojoProof.Sym.Block
import MojoProof.Sem.Spec

/-!
# Lifetime markers in the block checker

With the checker's `alloca` flag on (`summarizeAt true`), a call of `llvm.lifetime.start.p0` or
`llvm.lifetime.end.p0` on a pointer, of a declaration as `SState.lifeAt` takes it (here its one
parameter's attribute is `captures(none)`), is the effect `SEff.live`: the semantics' rule
(`intrinsic`'s `.lifetime` case), which makes the pointer's block live with undefined bytes
(`start`) or dead (`Mem.setLive`) when the thread owns it. The accesses after it read and write
the memory the effects make, so an access to a dead block is a fault of the summary's obligations.
The kernels are LLVM text (`ltText`: an `alloca` of an `i32`, the body, `ret void`, and the two
markers' declarations as the corpus writes them), parsed and checked by the importer; the
obligations are evaluated at thread 0 of a launch of one thread from the empty memory (`entryV`),
and the interpreter's steps from the same launch are the cross-check (`runMsg`). Tests, all by
evaluation:

* `ltOk` (`alloca`, `lifetime.start`, `store`, `load`, `lifetime.end`): accepted, with the
  effects in order, every obligation holding at the launch, and the interpreter's steps reaching
  the end; without the flag the block is refused.
* `ltGep` (`lifetime.start` on a `getelementptr` of the `alloca`): ill-formed IR (LangRef,
  "llvm.lifetime.start"), refused by `Func.check` (`Func.lifetimeOk`), so `Grid.start` refuses
  the launch. The block checker gives a summary, whose marker's effect is the semantics' on the
  pointer's block.
* `ltAfter` (a `load` after `lifetime.end`): the load's node faults at the launch (an access to
  a dead block), and the interpreter's load step faults.
* `ltBefore` (a `store` before `lifetime.start`: the `alloca` starts dead, `lifetimeStarted`):
  the effects fault at the launch at the store, and so does the load's node, whose value is on
  the memory of the effects before it, the store's among them; the interpreter's store step
  faults.

Each test is of one program; the obligations are of one context, thread and memory.
-/

namespace MojoProofTest.SymLifetime

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- The declarations of the two lifetime markers, with the attributes the corpus gives them. -/
def decls : String :=
  "declare void @llvm.lifetime.start.p0(ptr captures(none)) #0\n" ++
  "declare void @llvm.lifetime.end.p0(ptr captures(none)) #0\n" ++
  "attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n"

/-- The kernel `@k` whose one block is `%1 = alloca i32, align 4`, then `body`, then `ret void`,
with the markers' declarations. -/
def ltText (body : String) : String :=
  "define ptx_kernel void @k() {\n  %1 = alloca i32, align 4\n" ++ body ++ "  ret void\n}\n" ++
    decls

/-- The marker's lifetime around a `store` and a `load` of the `alloca`. -/
def ltOk : String := ltText ("  call void @llvm.lifetime.start.p0(ptr %1)\n" ++
  "  store i32 7, ptr %1, align 4\n  %2 = load i32, ptr %1, align 4\n" ++
  "  call void @llvm.lifetime.end.p0(ptr %1)\n")

/-- `lifetime.start` on a `getelementptr` of the `alloca`, then a `store` to the `alloca`. -/
def ltGep : String := ltText ("  %2 = getelementptr i8, ptr %1, i64 1\n" ++
  "  call void @llvm.lifetime.start.p0(ptr %2)\n  store i32 7, ptr %1, align 4\n")

/-- A `load` of the `alloca` after its `lifetime.end`. -/
def ltAfter : String := ltText ("  call void @llvm.lifetime.start.p0(ptr %1)\n" ++
  "  store i32 7, ptr %1, align 4\n  call void @llvm.lifetime.end.p0(ptr %1)\n" ++
  "  %2 = load i32, ptr %1, align 4\n")

/-- A `store` to the `alloca` before its `lifetime.start`. -/
def ltBefore : String := ltText ("  store i32 7, ptr %1, align 4\n" ++
  "  call void @llvm.lifetime.start.p0(ptr %1)\n  %2 = load i32, ptr %1, align 4\n" ++
  "  call void @llvm.lifetime.end.p0(ptr %1)\n")

/-- The program the importer makes of text `s` (`parse`, then `Module.check` with the empty
digest). -/
def prog (s : String) : Except String Program :=
  parse (Target.nvptx.layoutLine ++ s).toUTF8 >>= (·.check "")

-- The importer accepts the four texts.
#guard [ltOk, ltGep, ltAfter, ltBefore].all fun s => (prog s) matches .ok _

/-- The kernel `@k` of the program of text `s`. -/
def kern (s : String) : Option (Program × Func) := do
  let P ← (prog s).toOption
  let K ← P.entry "k"
  pure (P, K)

/-- The block checker's summary of `@k`'s block `%0` from its first statement, with the `alloca`
flag `alloca` and the exit function `SState.exitAt`. -/
def summ (alloca : Bool) (s : String) : Option Summary := do
  let (P, K) ← kern s
  summarizeAt alloca P K 0 0 fun σ tm => σ.exitAt K 0 tm

/-- A fault's kind and message. -/
def faultStr : Fault → String
  | .ub m => s!"ub: {m}"
  | .abort m => s!"abort: {m}"
  | .unsupported m => s!"unsupported: {m}"

/-- An effect's kind: a marker by the lifetime it starts or ends. -/
def effKind : SEff → String
  | .load .. => "load"
  | .store .. => "store"
  | .alloca .. => "alloca"
  | .live _ _ _ true => "lifetime.start"
  | .live _ _ _ false => "lifetime.end"

/-- Thread 0 of the launch of `@k` as one thread (`Launch.one`, no arguments) from the empty
memory, with the skeleton choices the identity and every payload choice 0: its context, thread
and the memory, or the launch's fault. -/
def launch (s : String) : Except String (Ctx × Thread × Mem) := do
  let some (P, K) := kern s | throw "no kernel"
  match Grid.start P K Launch.one [] {} (fun i => i) (fun _ _ => 0) with
  | .error e => throw s!"Grid.start: {faultStr e}"
  | .ok r =>
    let g : Grid := r.1
    match g.threads[0]? with
    | some (Status.run t) => pure (r.2 0, t, g.mem)
    | _ => throw "no running thread"

/-- The entry valuation of thread 0's frame at the launch (`launch`). -/
def entryV (s : String) : Except String Valuation := do
  let (c, t, m) ← launch s
  let f :: _ := t.frames | throw "no frame"
  pure (Valuation.entry c t.k m f)

/-- Obligation `d` at valuation `V` with the node values `vs`: `ok`, or the fault. -/
def condMsg (V : Valuation) (vs : List (Except Fault Val)) : Cond → String
  | .ok x => match x.eval V vs with
    | .ok _ => "ok"
    | .error e => faultStr e
  | .bool x => match x.eval V vs with
    | .ok (.bits _ _) => "ok"
    | .ok _ => "not a word"
    | .error e => faultStr e
  | .mem es => match SEff.run V vs es with
    | .ok _ => "ok"
    | .error e => faultStr e

/-- The summary's obligations of text `s` at the launch (`entryV`), each by its kind (`mem` for
the effects, `node` for a node's value, `bool` for a branch condition) and `condMsg`. -/
def oblMsgs (s : String) : Except String (List (String × String)) := do
  let some S := summ true s | throw "no summary"
  let V ← entryV s
  pure (S.obls.map fun d =>
    ((match d with | .ok _ => "node" | .bool _ => "bool" | .mem _ => "mem"),
      condMsg V (vals V S.nodes) d))

/-- Thread `t`'s steps in context `c` from memory `m`, at most `fuel` of them: the step count at
the end (`.done`) or at the fault, with the fault. -/
def runMsg (c : Ctx) : Nat → Thread → Mem → String
  | 0, _, _ => "out of fuel"
  | n + 1, t, m => match step c t m with
    | .ok (.next t' m') => runMsg c n t' m'
    | .ok (.done _) => s!"done at step {t.k}"
    | .ok (.wait ..) => s!"waits at step {t.k}"
    | .error e => s!"step {t.k}: {faultStr e}"

/-- The interpreter's run of thread 0 from the launch (`launch`), at most 20 steps. -/
def run (s : String) : String :=
  match launch s with
  | .ok (c, t, m) => runMsg c 20 t m
  | .error e => e

/-! ### Accepted: `alloca`, `lifetime.start`, `store`, `load`, `lifetime.end` -/

/-- info: some ["alloca", "lifetime.start", "store", "load", "lifetime.end"] -/
#guard_msgs in
#eval (summ true ltOk).map (·.effs.map effKind)

-- the checker accepts the block with its summary's own obligations (`coversAt true`)
#guard match kern ltOk, summ true ltOk with
  | some (P, K), some S => coversAt true P K 0 0 (fun σ tm => σ.exitAt K 0 tm) S.obls S
  | _, _ => false

/-- info: Except.ok [("mem", "ok"), ("node", "ok"), ("node", "ok")] -/
#guard_msgs in
#eval oblMsgs ltOk

/-- info: "done at step 5" -/
#guard_msgs in
#eval run ltOk

-- without the `alloca` flag the block is refused (at its `alloca`)
#guard (summ false ltOk).isNone

/-! ### Refused: a marker on a `getelementptr` of the `alloca` -/

/--
info: some (Except.error (MojoProof.Sem.Fault.unsupported
  "lifetime marker in @k not on a ptr that an alloca defines or poison"))
-/
#guard_msgs (whitespace := lax) in
#eval (kern ltGep).map fun (P, K) => K.check P.module

/--
info: "Grid.start: unsupported: lifetime marker in @k not on a ptr that an alloca defines or poison"
-/
#guard_msgs in
#eval run ltGep

/-- info: some ["alloca", "lifetime.start", "store"] -/
#guard_msgs in
#eval (summ true ltGep).map (·.effs.map effKind)

/-! ### Refused: a `load` after `lifetime.end` -/

/-- info: some ["alloca", "lifetime.start", "store", "lifetime.end", "load"] -/
#guard_msgs in
#eval (summ true ltAfter).map (·.effs.map effKind)

/-- info: Except.ok [("mem", "ok"), ("node", "ub: access to a dead block"), ("node", "ok")] -/
#guard_msgs in
#eval oblMsgs ltAfter

/-- info: "step 4: unsupported: load from an alloca outside its lifetime (poison in LLVM)" -/
#guard_msgs in
#eval run ltAfter

/-! ### Refused: a `store` before `lifetime.start` -/

/-- info: some ["alloca", "store", "lifetime.start", "load", "lifetime.end"] -/
#guard_msgs in
#eval (summ true ltBefore).map (·.effs.map effKind)

/--
info: Except.ok [("mem", "ub: access to a dead block"), ("node", "ub: access to a dead block"),
  ("node", "ok")]
-/
#guard_msgs (whitespace := lax) in
#eval oblMsgs ltBefore

/-- info: "step 1: ub: access to a dead block" -/
#guard_msgs in
#eval run ltBefore

end MojoProofTest.SymLifetime
