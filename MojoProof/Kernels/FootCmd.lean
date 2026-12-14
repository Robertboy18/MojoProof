import MojoProof.Kernels.FootDec
import MojoProof.Kernels.Witness
import MojoProof.Kernels.WitnessPre
import MojoProof.LLVM.Mutate
import MojoProof.Sym.KernelCmd

/-!
# The family of a kernel's footprint: `mojo_foot`

`mojo_foot n := P fn` adds, for a kernel `fn` of a program `P` that `Kernel.footOf` accepts,
**`Kernel.Safe` at every launch of the footprint's launch test**, every arguments and memory of
its caller's side and every admission, with no launch, arguments or memory given (MojoProof/
Kernels/FootDec.lean, `Kernel.safe_of_foot_ok`). The route of `mojo_safe … at`
(MojoProof/Kernels/SafeCmd.lean) adds its family `n.fam` by the same code (`elabFam`).

* `clausesFor`: a function's parameter clauses, as `mojo_kernel`'s text; `coversFor`: the entry's
  check of its paths, an earlier `covers` theorem of the same program and kernel, else
  `mojo_kernel` run with the clauses up to `n.sound_of` (`n.covers`; not its step 5, `n.args`,
  `n.starts` and `n.sound`, whose start at every word of each scalar a `range` attribute
  refuses).
* `elabFam`: from that theorem, `n.foot` (the footprint, `Kernel.footOf` at the paths), its
  equation n.foot_eq (`Kernel.footOf P fn paths = some n.foot`, its `isSome` by `decide +kernel`)
  and the family (`Kernel.safe_of_foot_ok` at them, `Kernel.progOk` by `decide +kernel`); with
  its flag `edges`, the paths read on their edges (`Kernel.footOf P fn (paths.map (Kernel.edges
  fn))`) and `Kernel.safe_of_edges_ok`, `Kernel.edgesOk` also by `decide +kernel`. An
  earlier theorem `Kernel.footOf P fn paths = some c` (the least name) is reused: `n.foot` and its
  equation are then aliases of `c` and that theorem; likewise the family, of an earlier theorem
  of its statement (the least name). It refuses first if the environment has one of the three
  names, as a declaration or an alias (`freshNames`).
* `mojo_foot n := P fn`: the family is `n` itself. Its premises: `hL`, `n.foot`'s launch test at
  the launch `L`; `hP`, `n.foot`'s caller's side (`Kernel.Foot.Pre`) at the arguments and memory;
  and `hsh`, the shared memory placeable at `L` (`sharedFits`), only when `sharedFits` does not
  hold by `rfl` at every launch (a program with a shared global whose size the launch's dynamic
  size gives). Before adding anything after `coversFor`'s declarations it evaluates
  `Kernel.footOf` and each test of `Kernel.progOk`, and refuses with the reason: a parameter
  `Kernel.byvalOne` refuses, no footprint (of the paths, nor of them read on their edges, the
  route it takes when `Kernel.footOf` refuses the paths and `Kernel.edgesOk` passes them, as at
  a `phi` exit before the last block), paths that are no tree, an `alloca`, a path whose last
  block exits by a `phi`, the kernel's check, or a global
  `Kernel.globalsOk` refuses. First of all it refuses if the environment has `n.foot`, its
  equation n.foot_eq, `n` or `n.wit`, as a declaration or an alias (`freshNames`).
* The witness `n.wit`: one launch, arguments and memory at which the family's premises hold, so
  that it is not vacuous (`footWitness`). The launch is one block in a grid of one block, its
  sides the extents of the kernel's `"nvvm.reqntid"` (`reqntidOf`), else 1 by 1 by 1, which the
  command first checks against the footprint's launch test; each buffer of the footprint is a
  global block of zero bytes, as many as its extent at the arguments and as a plain pointer's
  `dereferenceable` attributes ask, at an address a multiple of 16, of the buffer's alignment and
  of a plain pointer's `align` attributes (`Witness.mem`, read-only unless a path writes it), and
  the argument of a `byval` buffer struct the zero value of its type with its first field a
  pointer to that block (`Witness.ptr`); a plain pointer's argument points to its buffer's block,
  or, when no buffer of the footprint is its, to a read-only global block of its own after the
  buffers' (one zero byte, or as many as its `dereferenceable` attributes ask, at an address a
  multiple of 16 and of its `align` attributes); an integer's is the least word below its
  scalar's bound that its `range` attributes accept, above 0 at a map's extent
  (`Kernel.Foot.witWord`, `footWitness`). The command evaluates the launch test and each conjunct
  of `Kernel.Foot.pre?` there (at `dataView`, the same metadata with bytes read in constant time),
  and refuses with the first that fails (`preWhy`); `n.wit` is then the
  launch test by `decide +kernel` and `Kernel.Foot.Pre` by `mojo_pre`: `Kernel.Foot.pre?_sound` at
  `Witness.mem_free`, `Kernel.Foot.pre?_of_data` at `Witness.mem_data` (MojoProof/Kernels/
  WitnessPre.lean: `pre?` with its two reads of every byte replaced by tests of the blocks'
  sizes) and `decide +kernel` of the rest (and `sharedFits` at that launch, if the family has
  `hsh`). The family itself is not about the witness: it holds at every launch its footprint's
  launch test accepts.
* The witness's limits, each checked before anything is built (`footWitness`): its blocks total
  at most 2 ^ 20 bytes, and building a `byval` argument's zero value takes at most 2 ^ 16 values
  (`zeroNodes`, a construction budget, not the zero value's size: it counts the element of an
  array of no element, which `Layout.zero` builds and the zero value does not hold); else the
  command refuses, naming the limit. Before the route, `decide +kernel` of
  `pre?` read every byte: at vector_addition's footprint (`Kernels.vaddF`, the file of
  MojoProof/Kernels/Vadd.lean) on three buffers of `n` zero floats (MojoProofTest/PreDec.lean's
  `wargs n` and `wmem n`), 6.9 s and 0.9 GB over the imports at `n = 1024` (three blocks of
  2 ^ 12 bytes), 34 s and 3.9 GB at `n = 4096` (2 ^ 14 bytes each), and at `n = 16384`
  (2 ^ 16 bytes each) killed at 16 GB after 101 s (the limit before the route was 2 ^ 16 bytes
  in all). With the route, at
  tests/sweep/483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll
  (MojoProof/Kernels/QrscfFoot.lean), the launch test at one block of one thread and `pre?` at
  the witness's two blocks of 442,368 bytes, decided by `decide +kernel` after
  `Kernel.Foot.pre?_of_data`, took 0.7 s and 0.1 GB over the imports, and the same at blocks 16
  and 256 times as large; the whole command there, its paths' check included, builds that module
  in 8.4 s. The bytes are still built once, in compiled code, for `preWhy` (2 ^ 20 bytes are
  about a million values), and above 2 ^ 16 bytes each block is one cell of its size
  (`(k, [0])`), whose size the kernel computes without counting a list.

What the theorems rest on (`Mutate.refuseForeign`): the program and the function `mojo_foot` is
given, and every earlier theorem it reuses by its type instead of proving (the `covers` theorem,
the footprint's equation, the family and the witness), are refused when a constant they name
depends, through `Lean.collectAxioms`, on axioms beyond `propext`, `Classical.choice` and
`Quot.sound`, the message naming the first other one (`sorryAx` for a constant proved with a
placeholder); a refused earlier theorem is not reused, and no other is looked for. The footprint,
its equation, the family and the witness it adds are elaborated once each, with the caller's
program and function in them, and each is added only after its statement and its value pass the
same check (`addAudited`): what it adds is what it checked, so a caller's term that elaborates
otherwise inside a statement (a tactic that reads the environment or the local context) is
checked as it is there. `mojo_kernel`, which it runs for the `covers` theorem, adds that theorem
itself; the command checks it the same way after it is added.

Nothing here is trusted: the equation, the family and the witness are checked by the kernel; the
evaluations only choose the witness and the message of a refusal.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem
open Lean Elab Command Meta

/-- The parameter clauses of a function with parameters `ps`, as `mojo_kernel`'s clause text:
`reads` for each `byval` buffer struct (`Param.buffer`; outside `map2` and `mat`, `mojo_kernel`
treats `reads` and `writes` alike), `scalars` for each integer that is not `byval`
(`Param.scalar`), `pointers` for each plain pointer (`Param.pointer`), parameter `i` named `p<i>`
in each; an error naming the first parameter that is none of them. -/
def clausesFor (ps : List Param) : Except String String := do
  let mut rd := #[]
  let mut sc := #[]
  let mut pt := #[]
  for (p, i) in ps.zipIdx do
    let c := s!"p{i} := a{i}"
    if p.buffer then rd := rd.push c
    else if p.scalar then sc := sc.push c
    else if p.pointer then pt := pt.push c
    else throw s!"parameter a{i} is not a byval buffer struct, an integer or a pointer"
  let grp (k : String) (cs : Array String) : String :=
    if cs.isEmpty then "" else s!" {k} " ++ ", ".intercalate cs.toList
  return grp "reads" rd ++ grp "scalars" sc ++ grp "pointers" pt

/-- Syntax `stx` with every position replaced by the synthetic position of `ref`. -/
partial def synthAt (ref : Syntax) : Syntax → Syntax
  | .node _ k xs => .node .none k (xs.map (synthAt ref))
  | .atom _ v => .atom (SourceInfo.fromRef ref) v
  | .ident _ r v p => .ident (SourceInfo.fromRef ref) r v p
  | .missing => .missing

/-- Runs `k` with `Array.anyM.loop` semireducible when it is irreducible here (the kernel's
`decide`s of the commands unfold it), as `unseal Array.anyM.loop in` does for a command: in a
section of its own (`attribute [local semireducible]`), ended when `k` ends, by an error too. -/
def withUnseal {α : Type} (k : CommandElabM α) : CommandElabM α := do
  unless (← getReducibilityStatus ``Array.anyM.loop) matches .irreducible do return ← k
  elabCommand (← `(command| section))
  try
    elabCommand (← `(command| attribute [local semireducible] Array.anyM.loop))
    k
  finally
    elabCommand (← `(command| end))

/-- **A command's declaration is the term it audits.** Elaborates the statement `type` and the
value `value`, syntax holding the caller's terms, once (an error refusing,
`Term.withoutErrToSorry`, under `withUnseal`), refuses a hole, and refuses unless the statement
and the value pass `Mutate.refuseForeign` (for the command `cmd`, `post` ending the message);
only then adds them, as the theorem `name` (with `isDef`, the definition, compiled), with the
declaration range of `ref`. Nothing is added when it refuses, and what it adds is what it
audited, wherever a caller's term sits and whatever it elaborates to there (a tactic that reads
the local context or the environment runs once, here). -/
def addAudited (cmd : String) (ref : Syntax) (name : Name) (type value : Lean.Term)
    (post : MessageData := .nil) (isDef : Bool := false) : CommandElabM Unit := withUnseal do
  let (t, v) ← liftTermElabM <| Term.withDeclName name <| Term.withoutErrToSorry do
    let t ← Term.elabType type
    Term.synthesizeSyntheticMVarsNoPostponing
    let t ← instantiateMVars t
    let v ← Term.elabTermEnsuringType value t
    Term.synthesizeSyntheticMVarsNoPostponing
    let v ← instantiateMVars v
    if t.hasMVar || v.hasMVar then throwError "{cmd}: {name} leaves a hole{post}"
    Mutate.refuseForeign cmd m!"the statement of {name}" t post
    Mutate.refuseForeign cmd m!"the {if isDef then "value" else "proof"} of {name}" v post
    pure (t, v)
  if isDef then
    let hints := ReducibilityHints.regular (getMaxHeight (← getEnv) v + 1)
    liftCoreM <| addAndCompile <| .defnDecl
      { name, levelParams := [], type := t, value := v, hints, safety := .safe }
  else liftCoreM <| addDecl <| .thmDecl { name, levelParams := [], type := t, value := v }
  addDeclarationRangesFromSyntax name ref

/-- The entry's check of the paths of `fn` (the elaborated `fne`) of program `P` (`Pe`), for the
command `cmd` (the prefix of its messages) at `ref`, as the name of a theorem: an earlier
`covers` theorem whose statement is `coversEntry P fn paths = true` (with `contract`,
`coversEntryWith true P fn paths = true`), else `n.covers`, added by `mojo_kernel n := P fn`
with the clauses `cls` (and `contract`), run synchronously and without its step 5
(`elabMojoKernel` at `args := false`: no `n.args`, `n.starts` or `n.sound`, so a `range`
attribute on a scalar, which refuses `n.starts`'s start at every word of the scalar, does not
refuse the footprint); its first error refuses, with `mojo_kernel`'s message. The earlier
theorem refuses the command if it rests on axioms beyond `propext`, `Classical.choice` and
`Quot.sound` (`Mutate.refuseForeign`, the axioms named): it is not reused, and no other is
looked for. `mojo_kernel` elaborates the program and the function again, from their text: the
theorem it adds is refused unless its statement is the entry's check of `Pe` and `fne`
themselves, and every declaration the run adds (`n.covers`, the definitions its statement names,
such as `n.paths` and the summaries, the auxiliary declarations of their elaboration, and
`n.sound_of`, of the program and the function elaborated again) is refused, the first in the
order of the names, the way the earlier theorem is (`Mutate.refuseForeign`, naming the
declaration and the axioms); a refusal, and an error of `mojo_kernel`'s, restores the
environment from before `mojo_kernel` (nothing it added stays). `unsafe` because `mojo_kernel`
evaluates the program. -/
unsafe def coversFor (cmd : String) (ref : Syntax) (n : Name) (Pstx fnstx : Lean.Term)
    (Pe fne : Expr) (cls : String) (contract : Bool) (fnText : String) : CommandElabM Name := do
  let base := (← getCurrNamespace) ++ n
  let isCovers (t : Expr) : Bool := match t.eq? with
    | some (_, lhs, rhs) => rhs.isConstOf ``Bool.true &&
        (if contract then lhs.isAppOfArity ``coversEntryWith 4 &&
          (lhs.getArg! 0).isConstOf ``Bool.true else lhs.isAppOfArity ``coversEntry 3) &&
        lhs.appFn!.appFn!.appArg! == Pe && lhs.appFn!.appArg! == fne
    | none => false
  let earlier := (← getEnv).constants.fold (init := none) fun acc c ci =>
    if acc.isSome then acc else match c, ci with
      | .str _ "covers", .thmInfo t => if isCovers t.type then some c else none
      | _, _ => none
  if let some c := earlier then
    liftCoreM <| Mutate.refuseForeign cmd m!"the earlier theorem {c}" (mkConst c)
      m!", which it would reuse ({fnText})"
    return c
  let text := s!"mojo_kernel {n} := {Pstx.raw.prettyPrint} {fnstx.raw.prettyPrint}{cls}\
    {if contract then " contract" else ""}"
  let kstx ← match Parser.runParserCategory (← getEnv) `command text with
    | .ok s => pure (synthAt ref s)
    | .error e => throwError "{cmd}: the clauses do not parse: {e} ({text})"
  -- synchronously (`rollback`), so that an error of a theorem's proof is among the messages here;
  -- an error of `mojo_kernel`'s, and a refusal below, restore the environment from before it
  rollback do
    let msgs0 := (← get).messages
    let env0 ← getEnv
    try elabMojoKernel kstx (args := false) catch e => logException e
    let errs := ((← get).messages.toList.drop msgs0.toList.length).filter (·.severity == .error)
    if let some e := errs.head? then
      modify fun s => { s with messages := msgs0 }
      throwError "{cmd}: mojo_kernel{cls}{if contract then " contract" else ""}: \
        {← e.data.toString} ({fnText})"
    -- `mojo_kernel` elaborates the caller's program and function again, from their text: the
    -- theorem it added is to be of `Pe` and `fne`, and is checked as the earlier ones are; on a
    -- refusal nothing `mojo_kernel` added stays
    let ok := match (← getEnv).find? (base ++ `covers) with
      | some (.thmInfo t) => isCovers t.type
      | _ => false
    unless ok do
      throwError "{cmd}: mojo_kernel added no theorem {base ++ `covers} of the entry's check of \
        the program and the function the command elaborated ({fnText})"
    -- every declaration the run added, `n.covers` and the definitions its statement names
    -- included, in the order of their names
    let added := ((← getEnv).constants.foldStage2 (fun acc c _ =>
      if env0.contains c then acc else acc.push c) #[]).qsort (·.toString < ·.toString)
    for c in added do
      liftCoreM <| Mutate.refuseForeign cmd m!"{c}" (mkConst c)
        m!", which mojo_kernel added ({fnText})"
    pure (base ++ `covers)

/-- Refuses, for the command `cmd` (the prefix of the message), the first of the names `cs` that
the environment has, as a declaration or as an alias (`getAliases`), each named without the
namespace `ns`: the names a command is to add, as declarations or as aliases, are fresh. -/
def freshNames (cmd : String) (ns : Name) (cs : List Name) : CommandElabM Unit := do
  let env ← getEnv
  if let some c := cs.find? fun c => env.contains c || !(getAliases env c false).isEmpty then
    throwError "{cmd}: {c.replacePrefix ns .anonymous} is already declared"

/-- The paths of the theorem `coversN` (`coversEntry P fn paths = true`), as a term: the
constant when they are one, else delaborated. -/
def pathsOf (cmd : String) (coversN : Name) : CommandElabM Lean.Term := liftTermElabM do
  let t ← inferType (mkConst coversN)
  let some (_, lhs, _) := t.eq? | throwError "{cmd}: {coversN} is not an equation"
  match lhs.appArg! with
  | .const c _ => pure (mkCIdent c)
  | e => PrettyPrinter.delab e

/-- The text of the paths term `t` in messages and docstrings: an identifier's name without its
macro scopes (`mojo_kernel`'s paths constant is hygienic), else `t` printed, trimmed. -/
def pathsTextOf (t : Lean.Term) : String := match t.raw with
  | .ident _ _ v _ => toString v.eraseMacroScopes
  | s => s.prettyPrint.pretty.trimAscii.toString

/-- A fault as text. -/
def faultText : Fault → String
  | .ub e => s!"undefined behavior: {e}"
  | .abort e => s!"aborts: {e}"
  | .unsupported e => s!"unsupported: {e}"

/-- The extents, x, y and z, of the launch limit `"nvvm.reqntid"` of kernel `fn` of module `md`
(its string attribute or its `!nvvm.annotations` form, read as `Func.checkLaunch` reads them,
`Func.ntidLimit`); `none` if it has none or they do not read: the block sides of `mojo_foot`'s
witness launch, 1 by 1 by 1 when `none`. -/
def reqntidOf (md : LLVM.Module) (fn : Func) : Option (Nat × Nat × Nat) :=
  match (do fn.ntidLimit md "nvvm.reqntid" (annotDims (← fn.annots md) "reqntid") :
      Except Fault (Option (Nat × Nat × Nat))) with
  | .ok d => d
  | .error _ => none

mutual
  /-- The construction budget of the zero value of type `t` (`Layout.zero`): the number of values
  `Layout.zero` builds for it, each element of a vector or an array and each field of a struct
  counted with the values in it, and the element of a vector or an array of no element counted
  once, since `Layout.zero` builds the element's zero value before it repeats it, no times for no
  element. It is at least the size of the zero value, which `witTerm` writes, and not that size:
  `[0 x [1000000000 x i8]]`'s zero value is the empty array, and its budget is `1000000002`, the
  empty array and the array of `1000000000` values it is built from. By structural recursion on
  `t`. -/
  def zeroNodes : Ty → Nat
    | .vec n t => 1 + max n 1 * zeroNodes t
    | .arr n t => 1 + max n 1 * zeroNodes t
    | .struct fs => 1 + zeroNodesAll fs
    | _ => 1
  termination_by structural t => t

  /-- `zeroNodes` summed over the types `ts`. By structural recursion on `ts`. -/
  def zeroNodesAll : List Ty → Nat
    | [] => 0
    | t :: ts => zeroNodes t + zeroNodesAll ts
  termination_by structural ts => ts
end

/-- **The witness arguments and buffers of footprint `F`** of kernel `fn` at layout `l`: the
arguments, the buffers, their read-only flags and their slot counts (`Witness.mem l bufs ro al`).
Each buffer of `k` bytes is `(1, xs)`, `xs` the list of `k` zero bytes, when the blocks total at
most 2 ^ 16 bytes, else `(k, [0])`, one cell of `k` bytes holding 0: the same `k` zero bytes, whose
size the kernel computes as `k * 1` instead of counting a list of `k` cells (`List.length` of
`List.replicate 442368 0` alone took 38 s and 6 GB in the kernel). First the buffers of `F`, in
`F.bufs`'s order, so that the `j`-th is block `j + 1`: as many bytes as its extent at the arguments
(`Kernel.Extent.eval`) and, for a plain pointer's, as its `dereferenceable(n)` and
`dereferenceable_or_null(n)` attributes ask; read-only unless a path writes it; its slot count the
least common multiple of 16, its alignment and, for a plain pointer's, its `align n` attributes,
divided by 16. Then one block per plain pointer parameter no buffer of `F` is of, in parameter
order: as many bytes as its `dereferenceable` attributes ask, at least one; read-only; its slot
count from 16 and its `align` attributes. The argument of a `byval` buffer struct (`Param.buffer`)
is the zero value of its type (`Layout.zero`) with its first field `Witness.ptr` of its buffer's
block (block 0 if no buffer of `F` is its), refused before it is built when building it takes more
than 2 ^ 16 values (`zeroNodes`, a construction budget, not the zero value's size: an array of
`[1000000000 x i8]` would otherwise be built); of a
plain pointer (`Param.pointer`), `Witness.ptr` of its block; of an integer, the least word below its
scalar's bound (`2 ^ w` if it is no scalar of `F`, as at a word of `F`, `Kernel.Foot.words`, whose
argument may be any word of its width) that its `range` attributes accept, above 0 when a map of
`F` has its word as extent (`Kernel.Foot.witWord`; `.word i` is the only extent
`Kernel.footMaps` gives a map, and `Kernel.footOf` takes a map only when its parameter has that
word, `Kernel.Foot.mapWit`): a map's block holds the word 0 in each cell, which is below the map's
extent (`Kernel.mapOk`) exactly when that extent is above 0. At a map of another extent the cells
may not be below it, and `preWhy` names the map. An error names the first parameter with none, or,
before any byte is built, the bytes when they total more than 2 ^ 20: the kernel's check of
`n.wit` reads no byte but the maps' blocks' cells (`Kernel.Foot.pre?_of_data`, `Kernel.mapsOk`;
none at a footprint with no map), but the command builds each once, in compiled code, for `preWhy`
(the measured costs are the module docstring's, "The witness's limits": at 884,736 bytes the whole
command builds MojoProof/Kernels/QrscfFoot.lean in 8.4 s). The blocks are global (space 1), so a
plain pointer of another space than 0 and 1 fails the start's argument check at its block
(`preWhy`). -/
def footWitness (F : Kernel.Foot) (l : Layout) (fn : Func) :
    Except String (List Val × List (Nat × List Nat) × List Bool × List Nat) := do
  -- the plain pointers no buffer of `F` is of, each with a block after the buffers'
  let spare := (fn.params.zipIdx.filter fun (p, i) =>
    p.pointer && !F.bufs.any (·.param == i)).map (·.2)
  let blk (i : Nat) : Nat := match F.bufs.findIdx? (·.param == i) with
    | some j => j + 1
    | none => ((spare.findIdx? (· == i)).map (F.bufs.length + · + 1)).getD 0
  -- the `align n` and the `dereferenceable` sizes of parameter `i`, if a plain pointer
  let ptrAttrs (i : Nat) : List Attr :=
    ((fn.params[i]?.filter Param.pointer).map (·.attrs)).getD []
  let aligns (i : Nat) : List Nat := (ptrAttrs i).filterMap fun
    | .int "align" n => some n
    | _ => none
  let deref (i : Nat) : Nat := (ptrAttrs i).foldl (init := 0) fun acc a => match a with
    | .int "dereferenceable" n | .int "dereferenceable_or_null" n => max acc n
    | _ => acc
  let slots (ns : List Nat) : Nat := ns.foldl Nat.lcm 16 / 16
  let args ← fn.params.zipIdx.mapM fun (p, i) => do
    if p.buffer then
      -- the values building the zero value takes, before it is built
      if let some t := p.byval? then
        if 2 ^ 16 < zeroNodes t then
          throw s!"parameter a{i}'s byval type {Printer.ty t} takes {zeroNodes t} values to build \
            its zero value (zeroNodes: Layout.zero builds an array's element before it repeats \
            it, even no times), more than the witness's construction budget of 2 ^ 16, checked \
            before it is built"
      match p.byval?.bind l.zero with
      | some (.agg (_ :: xs)) => pure (Val.agg (Witness.ptr (blk i) :: xs))
      | _ => throw s!"parameter a{i}'s byval type has no zero value"
    else if p.pointer then pure (Witness.ptr (blk i))
    else if let .int w := p.ty then
      match F.witWord w i p.attrs with
      | some x => pure (Witness.int w x)
      | none =>
        let bound := ((F.scalars.find? (·.param == i)).map (·.bound)).getD (2 ^ w)
        throw s!"no {w}-bit word of parameter a{i} is below its bound {bound}\
          {if F.maps.any (·.2 == .word i) then ", above 0 (a map's extent)" else ""} and in its \
          range attributes ({Printer.attrs (p.attrs.filter (· matches .range ..))})"
    else throw s!"parameter a{i} is none of a byval buffer struct, a pointer and an integer"
  let sizes := F.bufs.map (fun e => max (Kernel.Extent.eval args e.extent) (deref e.param)) ++
    spare.map fun i => max 1 (deref i)
  if 2 ^ 20 < sizes.sum then
    throw s!"its blocks at the witness's arguments hold {sizes.sum} bytes ({sizes}), more than the \
      witness's limit of 2 ^ 20 bytes, checked before any byte is built"
  -- at most 2 ^ 16 bytes, a cell of one byte each (`n.wit`'s statements before the route); above,
  -- one cell of a block's size each, so the kernel computes the sizes without counting bytes
  let cells := if sizes.sum ≤ 2 ^ 16 then sizes.map fun k => (1, List.replicate k 0)
    else sizes.map fun k => (k, [0])
  return (args, cells,
    F.bufs.map (!·.writes) ++ spare.map fun _ => true,
    F.bufs.map (fun e => slots (e.align :: aligns e.param)) ++ spare.map fun i => slots (aligns i))

/-- The first conjunct of `Kernel.Foot.pre? F fn l args m` that fails, as text (with the fault
of a check that faults); `none` if `pre?` passes. -/
def preWhy (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Option String :=
  let fault (what : String) : Except Fault Unit → Option String
    | .ok () => none
    | .error e => some s!"{what} faults: {faultText e}"
  let test (b : Bool) (why : String) : Option String := if b then none else some why
  [fault "the start's check of the memory (Mem.checkClosed)" (m.checkClosed args),
    test (args.length == fn.params.length) "the number of arguments",
    fault "the start's argument check (Func.checkArgs)" (fn.checkArgs l m args),
    test (Kernel.byvalOk l fn args) "a byval argument does not encode to bytes that decode back \
      to it (Kernel.byvalOk)",
    test (Kernel.attrsOk l fn args m) "a parameter with no byval names no block of the memory \
      or its attributes do not give its argument back (Kernel.attrsOk)",
    test (fn.byvalPlaced l args) "the byval copies are not placeable (Func.byvalPlaced)",
    (F.bufs.find? (!·.ok? fn l args m)).map fun e =>
      s!"the buffer of parameter a{e.param} (Kernel.FootBuf.ok?)",
    test (decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup)
      "two buffers of the footprint name one block",
    (F.scalars.find? (!·.ok? args)).map fun e =>
      s!"the scalar of parameter a{e.param} (Kernel.FootScalar.ok?)",
    test (Kernel.intsAt fn args F.factors) "a product factor's integer parameter with no byval \
      has an argument that is no word of its width (Kernel.intsAt)",
    (F.maps.find? fun e => !Kernel.mapOk l fn args m e.1 e.2).map fun e =>
      s!"the map of parameter a{e.1}: its argument names no block, or an i32 cell of its block \
        holds a word not below the map's extent (Kernel.mapOk)",
    (F.words.find? fun qw => !Kernel.wordsAt args [qw]).map fun qw =>
      s!"the word of parameter a{qw.1}: its argument is no word of {qw.2} bits (Kernel.wordsAt)"]
    |>.findSome? id

/-- Memory `m` with each block's bytes read as the data byte 0 below its size and undefined from
it on, every other field kept: a memory of data bytes below its blocks' sizes (`Mem.DataBelow`)
whose bytes are read in constant time each, where the compiled `ByteTree.bytesOf` of
`Witness.mem` reads its list from the head (`List.getD`), so that `Mem.checkClosed`'s read of
every byte would take time quadratic in a block's size. `mojo_foot` evaluates `preWhy` at it to
choose the witness and the message of a refusal; `n.wit` is checked at `Witness.mem` itself. -/
def dataView (m : Mem) : Mem :=
  { m with blocks := fun c => (m.blocks c).map fun b =>
      { b with bytes := fun i => if i < b.size then .byte 0 else .undef } }

/-- The term of a value of `footWitness`: `Witness.int` of a word, `Witness.ptr` of a pointer at
offset 0, `Val.agg` and `Val.vec` of their elements' terms, else `valTerm`'s. -/
partial def witTerm : Val → CommandElabM Lean.Term
  | .bits w b => `($(mkCIdent ``Witness.int) $(quote w) $(quote b.toNat))
  | .ptr ⟨b, .ofNat 0⟩ => `($(mkCIdent ``Witness.ptr) $(quote b))
  | .vec xs => do `($(mkCIdent ``Val.vec) [$(← xs.toArray.mapM witTerm),*])
  | .agg xs => do `($(mkCIdent ``Val.agg) [$(← xs.toArray.mapM witTerm),*])
  | v => valTerm v

/-- The family of `fn`'s footprint, for the command text `cmd` (in the docstrings): `n.foot` and
`n.foot_eq` (`Kernel.footOf P fn paths = some n.foot`, the paths `pathsT` of the theorem
`coversN`, with `edges` read on their edges, `Kernel.edges`; its `isSome` by `decide +kernel`),
or aliases of an earlier such theorem (the least
name) and its footprint; and the family `fam` (a name in the current namespace), `Kernel.Safe`
at every launch `L` of the footprint's launch test (`hL`), arguments `args` and memory `m` of its
caller's side (`hP`, `Kernel.Foot.Pre`) and admission `adm`, with `hsh` (`sharedFits` at `L`)
unless `sharedFits` holds by `rfl` at every launch, by `Kernel.safe_of_foot_ok` with
`Kernel.progOk` by `decide +kernel` (with `edges`, `Kernel.safe_of_edges_ok`, `Kernel.edgesOk`
also by `decide +kernel`), or an alias of an earlier theorem of its statement (the
least name). An earlier theorem on axioms beyond `propext`, `Classical.choice` and `Quot.sound`
refuses (`Mutate.refuseForeign`, the axioms named), adding nothing after the equation; what it
adds, it adds only after the same check of its statement and its value (`addAudited`). The
family's docstring is `doc?` when given. Gives the names of the footprint, its
equation and the family, and whether the family has no `hsh`. Refuses, adding nothing, if the
environment has `n.foot`, `n.foot_eq` or `fam`, as a declaration or an alias (`freshNames`). -/
def elabFam (cmd : String) (n fam : Name) (Pstx fnstx : Lean.Term) (fnText : String)
    (coversN : Name) (pathsT : Lean.Term) (doc? : Option String := none)
    (edges : Bool := false) :
    CommandElabM (Name × Name × Name × Bool) := do
  let ns ← getCurrNamespace
  -- the paths `Kernel.footOf` reads: with `edges`, each read on its edges (`Kernel.edges`)
  let footP ← if edges then `(List.map ($(mkCIdent ``Kernel.edges) $fnstx) $pathsT)
    else pure pathsT
  let base := ns ++ n
  let short (c : Name) : Name := c.replacePrefix ns .anonymous
  let pathsText := pathsTextOf pathsT
  let edgeText := if edges then " read on their edges (`Kernel.edges`)" else ""
  -- the names it adds are fresh: an alias would otherwise sit next to a declaration of its name
  let cmdName := (cmd.splitOn " ").head!
  freshNames cmdName ns [base ++ `foot, base ++ `foot_eq, ns ++ fam]
  -- the least name of an earlier theorem whose type is `want` (`==`), if any
  let earlierThm (want : Expr) : CommandElabM (Option Name) := do
    pure <| (← getEnv).constants.fold (init := none) fun acc c ci => match ci with
      | .thmInfo t => if t.type == want && acc.all (c.cmp · == .lt) then some c else acc
      | _ => acc
  -- `n.foot` and `n.foot_eq`: an earlier `Kernel.footOf P fn paths = some c` reused by aliases
  -- (`c` and that theorem), else added
  let footE ← liftTermElabM do
    let e ← Term.elabTerm (← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $footP)) none
    Term.synthesizeSyntheticMVarsNoPostponing
    instantiateMVars e
  let footOld := (← getEnv).constants.fold (init := none) fun acc c ci => match ci with
    | .thmInfo t => match t.type.eq? with
      | some (_, lhs, .app (.app (.const ``Option.some _) _) (.const f _)) =>
        if lhs == footE && acc.all (fun (c', _) => c.cmp c' == .lt) then some (c, f) else acc
      | _ => acc
    | _ => acc
  let (footN, footEqN) ← match footOld with
    | some (c, f) => do
      liftCoreM <| Mutate.refuseForeign cmdName m!"the earlier theorem {c}" (mkConst c)
        m!", which it would reuse ({fnText})"
      modifyEnv fun env => addAlias (addAlias env (base ++ `foot) f) (base ++ `foot_eq) c
      pure (f, c)
    | none => do
      addAudited cmdName (← getRef) (base ++ `foot) (← `($(mkCIdent ``Kernel.Foot)))
        (← `(($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $footP).getD
          { bufs := [], scalars := [], launch := fun _ => false, maps := [] }))
        m!" ({fnText})" (isDef := true)
      addDocStringCore (base ++ `foot) s!"**The footprint of `{fnText}`**, computed by \
        `Kernel.footOf` from the paths `{pathsText}`{edgeText} (`{n}.foot_eq`; the empty \
        footprint if it gave none), by `{cmd}`."
      addAudited cmdName (← getRef) (base ++ `foot_eq)
        (← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $footP = some $(mkCIdent (base ++ `foot))))
        (← `(Eq.symm ($(mkCIdent ``Option.getD_of_ne_none)
          (x := $(mkCIdent ``Kernel.footOf) $Pstx $fnstx $footP)
          ($(mkCIdent ``Option.ne_none_iff_isSome).2 (by decide +kernel))
          { bufs := [], scalars := [], launch := fun _ => false, maps := [] }))) m!" ({fnText})"
      addDocStringCore (base ++ `foot_eq) s!"**`Kernel.footOf` accepts the paths \
        `{pathsText}`{edgeText} of `{fnText}`**, and `{n}.foot` is what it gives (its `isSome` \
        evaluated by the kernel)."
      pure (base ++ `foot, base ++ `foot_eq)
  let (iL, iargs, im, iadm) := (mkIdent `L, mkIdent `args, mkIdent `m, mkIdent `adm)
  let (ihL, ihP, ihsh) := (mkIdent `hL, mkIdent `hP, mkIdent `hsh)
  -- the shared memory's placement at every launch by `rfl` (no global without an initializer
  -- whose size the launch's dynamic size gives): the family then has no `hsh`
  let shT ← `($(mkCIdent ``sharedFits) ($Pstx).layout ($Pstx).module.globals.toList
    ($(mkCIdent ``Launch.dynShared) $iL) = true)
  let shFree ← liftTermElabM do
    let t ← Term.elabType (← `(∀ ($iL : $(mkCIdent ``Launch)), $shT))
    Term.synthesizeSyntheticMVarsNoPostponing
    forallTelescope (← instantiateMVars t) fun _ b => match b.eq? with
      | some (_, l, r) => withTransparency .default (isDefEq l r)
      | none => pure false
  let safeT ← `($(mkCIdent ``Kernel.Safe) $Pstx $fnstx $iL $iargs $im $iadm
    (fun $im => some ($im).blocks))
  let hLT ← `($(mkCIdent ``Kernel.Foot.launch) $(mkCIdent footN) $iL = true)
  let hPT ← `($(mkCIdent ``Kernel.Foot.Pre) $(mkCIdent footN) $fnstx ($Pstx).layout $iargs $im)
  let famTy ← if shFree then `(∀ {$iL : $(mkCIdent ``Launch)} {$iargs : List $(mkCIdent ``Val)}
        {$im : $(mkCIdent ``Mem)} {$iadm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
        ($ihL : $hLT) ($ihP : $hPT), $safeT)
    else `(∀ {$iL : $(mkCIdent ``Launch)} {$iargs : List $(mkCIdent ``Val)}
        {$im : $(mkCIdent ``Mem)} {$iadm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
        ($ihL : $hLT) ($ihP : $hPT) ($ihsh : $shT), $safeT)
  let famE ← liftTermElabM do
    let t ← Term.elabType famTy
    Term.synthesizeSyntheticMVarsNoPostponing
    instantiateMVars t
  -- the family: an earlier theorem of its statement reused by an alias, else added
  let famN ← match ← earlierThm famE with
    | some c => do
      liftCoreM <| Mutate.refuseForeign cmdName m!"the earlier theorem {c}" (mkConst c)
        m!", which it would reuse ({fnText})"
      modifyEnv (addAlias · (ns ++ fam) c); pure c
    | none => do
      -- the entry check first, in a `have`: an argument's tactic would run after the decisions
      let pf ← match shFree, edges with
        | true, false => `(fun $ihL $ihP => $(mkCIdent ``Kernel.safe_of_foot_ok)
          (hfn := hfn) $(mkCIdent footEqN) $(mkCIdent coversN) (by decide +kernel)
          $ihL $ihP)
        | false, false => `(fun $ihL $ihP $ihsh => $(mkCIdent ``Kernel.safe_of_foot_ok)
          (hfn := hfn) (hsh := $ihsh) $(mkCIdent footEqN) $(mkCIdent coversN)
          (by decide +kernel) $ihL $ihP)
        | true, true => `(fun $ihL $ihP => $(mkCIdent ``Kernel.safe_of_edges_ok)
          (hfn := hfn) $(mkCIdent footEqN) $(mkCIdent coversN) (by decide +kernel)
          (by decide +kernel) $ihL $ihP)
        | false, true => `(fun $ihL $ihP $ihsh => $(mkCIdent ``Kernel.safe_of_edges_ok)
          (hfn := hfn) (hsh := $ihsh) $(mkCIdent footEqN) $(mkCIdent coversN)
          (by decide +kernel) (by decide +kernel) $ihL $ihP)
      let pf ← `(have hfn : ($Pstx).entry ($fnstx).name = some $fnstx := (by mojo_entry);
        $pf)
      addAudited cmdName (← getRef) (ns ++ fam) famTy pf m!" ({fnText})"
      let thmText := if edges then "Kernel.safe_of_edges_ok" else "Kernel.safe_of_foot_ok"
      let edgeTest := if edges then " and of its edges (`Kernel.edgesOk`)" else ""
      let sh := if shFree then "the shared memory placeable at every launch (`sharedFits` by \
        `rfl`, so no premise `hsh`)" else "the shared memory placeable at `L` (`hsh`, \
        `sharedFits` at `L`'s dynamic size)"
      addDocStringCore (ns ++ fam) <| doc?.getD s!"**`{fnText}` is safe at every launch of its \
        footprint**: for every launch `L` that `{short footN}`'s launch test accepts (`hL`), \
        arguments `args` and memory `m` that meet `{short footN}`'s caller's side (`hP`, \
        `Kernel.Foot.Pre`), and admission `adm`, with {sh}, the kernel is `Kernel.Safe` at `L` \
        for the observation of the blocks: `{thmText}` at `{short footEqN}` and \
        `{coversN}`, its test of the program (`Kernel.progOk`){edgeTest} evaluated by the \
        kernel and `hfn` by `mojo_entry` (`{cmd}`). It covers this one kernel, at every launch, \
        arguments and memory of its footprint; it says nothing of the bytes the kernel stores."
      pure (ns ++ fam)
  pure (footN, footEqN, famN, shFree)

/-- **`mojo_pre`**: proves `F.Pre fn l args (Witness.mem l bufs ro al)`, the caller's side
(`Kernel.Foot.Pre`) of a footprint `F` at a memory `Witness.mem` builds, as `mojo_foot` proves its
witness: `Kernel.Foot.pre?_sound` at `Witness.mem_free`, and `Kernel.Foot.pre?` by
`Kernel.Foot.pre?_of_data` (which reads no byte of the memory but the maps' cells) and
`decide +kernel`. Where `Kernel.Foot.pre?` refuses the arguments and memory (`preWhy` gives the
reason), the tactic fails with `decide`'s error "Tactic `decide` proved that the proposition ... is
false", the proposition `Kernel.Foot.pre?`'s checks at the arguments and memory. -/
macro "mojo_pre" : tactic => `(tactic| exact Kernel.Foot.pre?_sound (Witness.mem_free _ _)
  ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
    (Witness.mem_zero _ _)).trans (by decide +kernel)))

/-- `mojo_foot n := P fn`: the family of `fn`'s footprint as the theorem `n`, `Kernel.Safe` at
every launch its footprint's launch test accepts and every arguments and memory of its caller's
side, with `n.foot`, `n.foot_eq` and the witness `n.wit`: the launch test and `Kernel.Foot.Pre` at
one launch (one block, of the sides of the kernel's `"nvvm.reqntid"`, else of one thread, in a
grid of one block), arguments and memory (zero-filled global buffers, each integer the least word
its bound and `range` attributes accept, above 0 at a map's extent) that the command finds (the
module docstring). A doc comment before it is the family's docstring, in place of the one the
command writes. -/
syntax (name := mojoFoot) (docComment)? "mojo_foot " ident " := " term:max term:max : command

/-- Elaborates `mojo_foot`; `unsafe` because it evaluates the function, `Kernel.footOf`,
`Kernel.progOk`'s tests (to refuse with a reason) and the program (to find the witness). A refusal
restores the environment from before the command (`rollback`): it adds nothing. -/
@[command_elab mojoFoot] unsafe def elabMojoFoot : CommandElab := fun stx => rollback do
  let doc? ← if stx[0].isNone then pure none else
    some <$> getDocStringText ⟨stx[0][0]⟩
  let n := stx[2].getId
  let Pstx : Lean.Term := ⟨stx[4]⟩
  let fnstx : Lean.Term := ⟨stx[5]⟩
  let fnText := toString fnstx.raw.prettyPrint
  let ns0 ← getCurrNamespace
  freshNames "mojo_foot" ns0 [ns0 ++ n ++ `foot, ns0 ++ n ++ `foot_eq, ns0 ++ n, ns0 ++ n ++ `wit]
  let (fn, Pe, fne) ← liftTermElabM do
    let Pe ← Term.elabTermEnsuringType Pstx (mkConst ``Program)
    let fne ← Term.elabTermEnsuringType fnstx (mkConst ``Func)
    Term.synthesizeSyntheticMVarsNoPostponing
    let Pe ← instantiateMVars Pe
    let fne ← instantiateMVars fne
    pure (← evalExpr Func (mkConst ``Func) fne, Pe, fne)
  -- the program and the function, the caller's terms in each theorem: on no other axioms
  for (t, e) in [(Pstx, Pe), (fnstx, fne)] do
    liftCoreM <| Mutate.refuseForeign "mojo_foot" m!"{t.raw.prettyPrint}" e
  let cls ← match clausesFor fn.params with
    | .ok c => pure c
    | .error e => throwError "mojo_foot: {e} ({fnText})"
  let coversN ← coversFor "mojo_foot" stx n Pstx fnstx Pe fne cls false fnText
  let pathsT ← pathsOf "mojo_foot" coversN
  let pathsText := pathsTextOf pathsT
  let evalB (t : Lean.Term) : CommandElabM Bool := liftTermElabM do
    let e ← Term.elabTermEnsuringType t (mkConst ``Bool)
    Term.synthesizeSyntheticMVarsNoPostponing
    evalExpr Bool (mkConst ``Bool) (← instantiateMVars e)
  unless ← evalB (← `(List.all ($fnstx).params $(mkCIdent ``Kernel.byvalOne))) do
    throwError "mojo_foot: Kernel.footOf refuses {fnText}: a parameter is marked byval twice, \
      is no pointer marked byval, or is a byval pointer of a nonzero address space \
      (Kernel.byvalOne)"
  -- the paths themselves, else (when `Kernel.footOf` refuses them) read on their edges
  -- (`Kernel.edges`), if each passes the edges' test (`Kernel.edgesOk`)
  let footT0 ← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT)
  let edges ← if (← evalB (← `(Option.isSome $footT0))) then pure false else do
    let footE ← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx
      (List.map ($(mkCIdent ``Kernel.edges) $fnstx) $pathsT))
    unless ← evalB (← `(Option.isSome $footE)) do
      throwError "mojo_foot: Kernel.footOf gives no footprint of the paths {pathsText} of \
        {fnText}, nor of them read on their edges (Kernel.edges)"
    unless ← evalB (← `(List.all $pathsT ($(mkCIdent ``Kernel.edgesOk) $fnstx))) do
      throwError "mojo_foot: Kernel.footOf gives no footprint of the paths {pathsText} of \
        {fnText}, and on their edges a phi's entry is no operand of a Cond.ok among its block's \
        conditions (Kernel.edgesOk)"
    pure true
  let footT ← if edges then `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx
      (List.map ($(mkCIdent ``Kernel.edges) $fnstx) $pathsT)) else pure footT0
  let F ← `(Option.getD $footT { bufs := [], scalars := [], launch := fun _ => false, maps := [] })
  let tests : List (TSyntax `term × String) := [
    (← `($(mkCIdent ``Kernel.treeOk) $pathsT),
      "the paths are no tree (pathTree, of the paths or of Kernel.withTrue's)"),
    (← `($(mkCIdent ``noAlloca) $pathsT), "a path has an alloca (noAlloca)"),
    (← `(List.all $pathsT fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)),
      "a path's last block exits by a phi"),
    (← `(Except.toBool (($fnstx).check ($Pstx).module)), "the kernel's check fails (Func.check)"),
    (← `($(mkCIdent ``Kernel.globalsOk) ($Pstx).module.globals.toList),
      "a global of the module is not shared, or is initialized other than by undef, or is \
      constant (Kernel.globalsOk)")]
  for (t, why) in tests do
    unless ← evalB t do
      throwError "mojo_foot: Kernel.progOk fails at {fnText}: {why}"
  -- the witness, evaluated: the launch test and each conjunct of `pre?` at it
  let Fv ← liftTermElabM do
    let e ← Term.elabTermEnsuringType F (mkConst ``Kernel.Foot)
    Term.synthesizeSyntheticMVarsNoPostponing
    evalExpr Kernel.Foot (mkConst ``Kernel.Foot) (← instantiateMVars e)
  let Pv ← liftTermElabM (evalExpr Program (mkConst ``Program) Pe)
  let req := reqntidOf Pv.module fn
  let (bx, by', bz) := req.getD (1, 1, 1)
  let reqText := if req.isSome then "nvvm.reqntid" else "no nvvm.reqntid"
  let Lv : Launch := { grid := fun _ => 1, block := fun | .x => bx | .y => by' | .z => bz }
  unless Fv.launch Lv do
    throwError "mojo_foot: the footprint's launch test refuses the witness launch of {fnText}, \
      one block of {bx} by {by'} by {bz} threads ({reqText})"
  let (args, bufs, ro, al) ← match footWitness Fv Pv.layout fn with
    | .ok w => pure w
    | .error e => throwError "mojo_foot: no witness of the footprint of {fnText}: {e}"
  if let some why := preWhy Fv fn Pv.layout args (dataView (Witness.mem Pv.layout bufs ro al)) then
    throwError "mojo_foot: the caller's side of the footprint of {fnText} fails at the witness: \
      {why} (Kernel.Foot.pre?)"
  unless sharedFits Pv.layout Pv.module.globals.toList 0 do
    throwError "mojo_foot: the shared memory of {fnText} is not placeable at the witness launch \
      (sharedFits)"
  let (footN, _, _, shFree) ←
    elabFam s!"mojo_foot {n}" n n Pstx fnstx fnText coversN pathsT doc? edges
  -- `n.wit`: the terms of the witness, its statement, and its proof by the kernel
  let Lt ← if bz == 1 then `($(mkCIdent ``launch2) 1 1 $(quote bx) $(quote by'))
    else `(({ grid := fun _ => 1
              block := fun | .x => $(quote bx) | .y => $(quote by') | .z => $(quote bz) } :
        $(mkCIdent ``Launch)))
  let argTs ← args.toArray.mapM witTerm
  let bufTs ← bufs.toArray.mapM fun (w, xs) =>
    `(($(quote w), List.replicate $(quote xs.length) 0))
  let roTs := ro.toArray.map fun b => (quote b : Lean.Term)
  -- the slot counts only when one is not 1 (else `Witness.mem`'s default, `[]`)
  let alTs := al.toArray.map fun k => (quote k : Lean.Term)
  let memT ← if al.all (· == 1) then
      `($(mkCIdent ``Witness.mem) ($Pstx).layout [$bufTs,*] [$roTs,*])
    else `($(mkCIdent ``Witness.mem) ($Pstx).layout [$bufTs,*] [$roTs,*] [$alTs,*])
  let launchT ← `($(mkCIdent ``Kernel.Foot.launch) $(mkCIdent footN) $Lt = true)
  let preT ← `($(mkCIdent ``Kernel.Foot.Pre) $(mkCIdent footN) $fnstx ($Pstx).layout
    [$argTs,*] $memT)
  -- the caller's side by `mojo_pre`, so the kernel reads no byte of the memory but the maps' cells
  let prePf ← `(by mojo_pre)
  let (witT, witPf) ← if shFree then pure (← `($launchT ∧ $preT), ← `(⟨by decide +kernel, $prePf⟩))
    else pure (← `($launchT ∧ $preT ∧ $(mkCIdent ``sharedFits) ($Pstx).layout
        ($Pstx).module.globals.toList ($(mkCIdent ``Launch.dynShared) $Lt) = true),
      ← `(⟨by decide +kernel, $prePf, by decide +kernel⟩))
  let ns ← getCurrNamespace
  let short (c : Name) : Name := c.replacePrefix ns .anonymous
  let witE ← liftTermElabM do
    let t ← Term.elabType witT
    Term.synthesizeSyntheticMVarsNoPostponing
    instantiateMVars t
  let witOld := (← getEnv).constants.fold (init := none) fun acc c ci => match ci with
    | .thmInfo t => if t.type == witE && acc.all (c.cmp · == .lt) then some c else acc
    | _ => acc
  match witOld with
  | some c =>
    liftCoreM <| Mutate.refuseForeign "mojo_foot" m!"the earlier theorem {c}" (mkConst c)
      m!", which it would reuse ({fnText})"
    modifyEnv (addAlias · (ns ++ n ++ `wit) c)
  | none =>
    addAudited "mojo_foot" (← getRef) (ns ++ n ++ `wit) witT witPf m!" ({fnText})"
    let bufText := if bufs.isEmpty then "no buffer" else ", ".intercalate
      (((bufs.zip ro).zip al).zipIdx.map fun ((((w, xs), r), k), j) =>
        s!"{w * xs.length} zero bytes" ++ (if r then " (read-only)" else "") ++
          (if k == 1 then "" else s!" at an address a multiple of {16 * k}") ++
          if Fv.bufs.length ≤ j then " for a pointer of no buffer" else "")
    let reqDoc := if req.isSome then "the kernel's nvvm.reqntid" else
      "the kernel has no nvvm.reqntid"
    let shDoc := if shFree then "" else
      ", and the shared memory placeable there (`sharedFits`) by `decide +kernel`"
    addDocStringCore (ns ++ n ++ `wit) s!"**The premises of `{n}` hold at one launch, arguments \
      and memory**, so it is not vacuous: one block of {bx} by {by'} by {bz} \
      threads in a grid of one block ({reqDoc}), the arguments written in the statement, and the \
      buffers {bufText} (`Witness.mem`): `{short footN}`'s launch test there by \
      `decide +kernel`, and its caller's side (`Kernel.Foot.Pre`) by `Kernel.Foot.pre?_sound` \
      at `Witness.mem_free` and `Kernel.Foot.pre?` by `Kernel.Foot.pre?_of_data` (which reads \
      no byte of the memory but the maps' cells) and `decide +kernel`{shDoc} \
      (`mojo_foot {n}`, which chose them). It covers this one kernel at this one launch."

end MojoProof.Sym
