import MojoProof.Kernels.FootDec
import MojoProof.Kernels.Witness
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
  `mojo_kernel` run with the clauses (`n.covers`).
* `elabFam`: from that theorem, `n.foot` (the footprint, `Kernel.footOf` at the paths), its
  equation n.foot_eq (`Kernel.footOf P fn paths = some n.foot`, its `isSome` by `decide +kernel`)
  and the family (`Kernel.safe_of_foot_ok` at them, `Kernel.progOk` by `decide +kernel`). An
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
  `Kernel.byvalOne` refuses, no footprint, paths that are no tree, an `alloca`, a buffer both read
  and written, a path whose last block exits by a `phi`, the kernel's check, or a global
  `Kernel.globalsOk` refuses. First of all it refuses if the environment has `n.foot`, its
  equation n.foot_eq, `n` or `n.wit`, as a declaration or an alias (`freshNames`).
* The witness `n.wit`: one launch, arguments and memory at which the family's premises hold, so
  that it is not vacuous (`footWitness`). The launch is one block in a grid of one block, its
  sides the extents of the kernel's `"nvvm.reqntid"` (`reqntidOf`), else 1 by 1 by 1; each
  buffer of the footprint is a global block of zero bytes, as many as its extent at the
  arguments (`Witness.mem`, read-only unless a path writes it), and the argument of a `byval`
  buffer struct the zero value of its type with its first field a pointer to that block
  (`Witness.ptr`); a plain pointer's argument points to its buffer's block; an integer's is the
  least word below its scalar's bound that its `range` attributes accept (`leastIn`). The command
  evaluates the launch test and each conjunct of `Kernel.Foot.pre?` there, and refuses with the
  first that fails (`preWhy`); `n.wit` is then the launch test by `decide +kernel` and
  `Kernel.Foot.Pre` by `Kernel.Foot.pre?_sound` at `Witness.mem_free` and `decide +kernel` (and
  `sharedFits` at that launch, if the family has `hsh`). The family itself is not about the
  witness: it holds at every launch its footprint's launch test accepts.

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

/-- The command `c`, under `unseal Array.anyM.loop in` when that definition is irreducible here
(the kernel's `decide`s of the commands unfold it). -/
def unsealCmd (c : TSyntax `command) : CommandElabM (TSyntax `command) := do
  if (← getReducibilityStatus ``Array.anyM.loop) matches .irreducible then
    `(command| unseal Array.anyM.loop in $c:command)
  else pure c

/-- The entry's check of the paths of `fn` (the elaborated `fne`) of program `P` (`Pe`), for the
command `cmd` (the prefix of its messages) at `ref`, as the name of a theorem: an earlier
`covers` theorem whose statement is `coversEntry P fn paths = true` (with `contract`,
`coversEntryWith true P fn paths = true`), else `n.covers`, added by `mojo_kernel n := P fn`
with the clauses `cls` (and `contract`), run synchronously; its first error refuses, with
`mojo_kernel`'s message. -/
def coversFor (cmd : String) (ref : Syntax) (n : Name) (Pstx fnstx : Lean.Term) (Pe fne : Expr)
    (cls : String) (contract : Bool) (fnText : String) : CommandElabM Name := do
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
  if let some c := earlier then return c
  let text := s!"mojo_kernel {n} := {Pstx.raw.prettyPrint} {fnstx.raw.prettyPrint}{cls}\
    {if contract then " contract" else ""}"
  let kstx ← match Parser.runParserCategory (← getEnv) `command text with
    | .ok s => pure (synthAt ref s)
    | .error e => throwError "{cmd}: the clauses do not parse: {e} ({text})"
  let msgs0 := (← get).messages
  -- synchronously, so that an error of a theorem's proof is among the messages here
  withScope (fun sc => { sc with opts := Elab.async.set sc.opts false }) (elabCommand kstx)
  let errs := ((← get).messages.toList.drop msgs0.toList.length).filter (·.severity == .error)
  if let some e := errs.head? then
    modify fun s => { s with messages := msgs0 }
    throwError "{cmd}: mojo_kernel{cls}{if contract then " contract" else ""}: \
      {← e.data.toString} ({fnText})"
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

/-- The least `w`-bit word below `bound` that every `range` attribute of `attrs` admits, read as
`withAttrs` reads one (`x` is in `range(t lo, hi)` when `(x - lo) mod 2 ^ w < (hi - lo) mod 2 ^ w`);
`none` if there is none. It tries 0 and each range's low end mod `2 ^ w`: each range admits one
interval of words or two, each starting at 0 or at its low end, and so does the bound, so the
least word of their intersection, if any, is one of these. -/
def leastIn (w bound : Nat) (attrs : List Attr) : Option Nat :=
  let ok (x : Nat) : Bool := decide (x < bound) && attrs.all fun
    | .range _ lo hi => decide (((x : Int) - lo) % (2 ^ w : Int) < (hi - lo) % (2 ^ w : Int))
    | _ => true
  let lows := attrs.filterMap fun | .range _ lo _ => some (lo % (2 ^ w : Int)).toNat | _ => none
  (0 :: lows).foldl (fun acc x => if ok x && acc.all (x < ·) then some x else acc) none

/-- **The witness arguments and buffers of footprint `F`** of kernel `fn` at layout `l`: the
arguments, the buffers (each `(1, xs)`, `xs` zero bytes as many as its extent at the arguments,
`Kernel.Extent.eval`) and their read-only flags (unless a path writes the buffer), in `F.bufs`'s
order, so that the `j`-th buffer is block `j + 1` of `Witness.mem l bufs ro`. The argument of a
`byval` buffer struct (`Param.buffer`) is the zero value of its type (`Layout.zero`) with its
first field `Witness.ptr` of its buffer's block (block 0 if no buffer of `F` is its); of a plain
pointer (`Param.pointer`), that pointer; of an integer, the least word below its scalar's bound
(`2 ^ w` if it is no scalar of `F`) that its `range` attributes accept (`leastIn`). An error names
the first parameter with none. -/
def footWitness (F : Kernel.Foot) (l : Layout) (fn : Func) :
    Except String (List Val × List (Nat × List Nat) × List Bool) := do
  let blk (i : Nat) : Nat := ((F.bufs.findIdx? (·.param == i)).map (· + 1)).getD 0
  let args ← fn.params.zipIdx.mapM fun (p, i) => do
    if p.buffer then
      match p.byval?.bind l.zero with
      | some (.agg (_ :: xs)) => pure (Val.agg (Witness.ptr (blk i) :: xs))
      | _ => throw s!"parameter a{i}'s byval type has no zero value"
    else if p.pointer then pure (Witness.ptr (blk i))
    else if let .int w := p.ty then
      let bound := ((F.scalars.find? (·.param == i)).map (·.bound)).getD (2 ^ w)
      match leastIn w bound p.attrs with
      | some x => pure (Witness.int w x)
      | none => throw s!"no {w}-bit word of parameter a{i} is below its bound {bound} and in \
          its range attributes ({Printer.attrs (p.attrs.filter (· matches .range ..))})"
    else throw s!"parameter a{i} is none of a byval buffer struct, a pointer and an integer"
  let bufs := F.bufs.map fun e => (1, List.replicate (Kernel.Extent.eval args e.extent) 0)
  return (args, bufs, F.bufs.map (!·.writes))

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
      s!"the scalar of parameter a{e.param} (Kernel.FootScalar.ok?)"].findSome? id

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
`coversN`, its `isSome` by `decide +kernel`), or aliases of an earlier such theorem (the least
name) and its footprint; and the family `fam` (a name in the current namespace), `Kernel.Safe`
at every launch `L` of the footprint's launch test (`hL`), arguments `args` and memory `m` of its
caller's side (`hP`, `Kernel.Foot.Pre`) and admission `adm`, with `hsh` (`sharedFits` at `L`)
unless `sharedFits` holds by `rfl` at every launch, by `Kernel.safe_of_foot_ok` with
`Kernel.progOk` by `decide +kernel`, or an alias of an earlier theorem of its statement (the
least name). The family's docstring is `doc?` when given. Gives the names of the footprint, its
equation and the family, and whether the family has no `hsh`. Refuses, adding nothing, if the
environment has `n.foot`, `n.foot_eq` or `fam`, as a declaration or an alias (`freshNames`). -/
def elabFam (cmd : String) (n fam : Name) (Pstx fnstx : Lean.Term) (fnText : String)
    (coversN : Name) (pathsT : Lean.Term) (doc? : Option String := none) :
    CommandElabM (Name × Name × Name × Bool) := do
  let ns ← getCurrNamespace
  let base := ns ++ n
  let short (c : Name) : Name := c.replacePrefix ns .anonymous
  let pathsText := pathsTextOf pathsT
  -- the names it adds are fresh: an alias would otherwise sit next to a declaration of its name
  freshNames (cmd.splitOn " ").head! ns [base ++ `foot, base ++ `foot_eq, ns ++ fam]
  -- the least name of an earlier theorem whose type is `want` (`==`), if any
  let earlierThm (want : Expr) : CommandElabM (Option Name) := do
    pure <| (← getEnv).constants.fold (init := none) fun acc c ci => match ci with
      | .thmInfo t => if t.type == want && acc.all (c.cmp · == .lt) then some c else acc
      | _ => acc
  -- `n.foot` and `n.foot_eq`: an earlier `Kernel.footOf P fn paths = some c` reused by aliases
  -- (`c` and that theorem), else added
  let footE ← liftTermElabM do
    let e ← Term.elabTerm (← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT)) none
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
      modifyEnv fun env => addAlias (addAlias env (base ++ `foot) f) (base ++ `foot_eq) c
      pure (f, c)
    | none => do
      elabCommand (← `(command|
        def $(mkIdent (n ++ `foot)) : $(mkCIdent ``Kernel.Foot) :=
          ($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT).getD ⟨[], [], fun _ => false⟩))
      addDocStringCore (base ++ `foot) s!"**The footprint of `{fnText}`**, computed by \
        `Kernel.footOf` from the paths `{pathsText}` (`{n}.foot_eq`; the empty footprint if it \
        gave none), by `{cmd}`."
      elabCommand (← unsealCmd (← `(command|
        theorem $(mkIdent (n ++ `foot_eq)) : $(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT =
            some $(mkCIdent (base ++ `foot)) :=
          Eq.symm ($(mkCIdent ``Option.getD_of_ne_none)
            (x := $(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT)
            ($(mkCIdent ``Option.ne_none_iff_isSome).2 (by decide +kernel))
            ⟨[], [], fun _ => false⟩))))
      addDocStringCore (base ++ `foot_eq) s!"**`Kernel.footOf` accepts the paths \
        `{pathsText}` of `{fnText}`**, and `{n}.foot` is what it gives (its `isSome` evaluated \
        by the kernel)."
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
    | some c => do modifyEnv (addAlias · (ns ++ fam) c); pure c
    | none => do
      let pf ← if shFree then `(fun $ihL $ihP => $(mkCIdent ``Kernel.safe_of_foot_ok)
          (hfn := rfl) $(mkCIdent footEqN) $(mkCIdent coversN) (by decide +kernel) $ihL $ihP)
        else `(fun $ihL $ihP $ihsh => $(mkCIdent ``Kernel.safe_of_foot_ok) (hfn := rfl)
          (hsh := $ihsh) $(mkCIdent footEqN) $(mkCIdent coversN) (by decide +kernel) $ihL $ihP)
      elabCommand (← unsealCmd (← `(command| theorem $(mkIdent fam) : $famTy := $pf)))
      let sh := if shFree then "the shared memory placeable at every launch (`sharedFits` by \
        `rfl`, so no premise `hsh`)" else "the shared memory placeable at `L` (`hsh`, \
        `sharedFits` at `L`'s dynamic size)"
      addDocStringCore (ns ++ fam) <| doc?.getD s!"**`{fnText}` is safe at every launch of its \
        footprint**: for every launch `L` that `{short footN}`'s launch test accepts (`hL`), \
        arguments `args` and memory `m` that meet `{short footN}`'s caller's side (`hP`, \
        `Kernel.Foot.Pre`), and admission `adm`, with {sh}, the kernel is `Kernel.Safe` at `L` \
        for the observation of the blocks: `Kernel.safe_of_foot_ok` at `{short footEqN}` and \
        `{coversN}`, its test of the program (`Kernel.progOk`) evaluated by the kernel and \
        `hfn` by `rfl` (`{cmd}`). It covers this one kernel, at every launch, arguments and \
        memory of its footprint; it says nothing of the bytes the kernel stores."
      pure (ns ++ fam)
  pure (footN, footEqN, famN, shFree)

/-- `mojo_foot n := P fn`: the family of `fn`'s footprint as the theorem `n`, `Kernel.Safe` at
every launch its footprint's launch test accepts and every arguments and memory of its caller's
side, with `n.foot`, `n.foot_eq` and the witness `n.wit`: the launch test and `Kernel.Foot.Pre` at
one launch (one block, of the sides of the kernel's `"nvvm.reqntid"`, else of one thread, in a
grid of one block), arguments and memory (zero-filled global buffers, each integer the least word
its bound and `range` attributes accept) that the command finds (the module docstring). A doc
comment before it is the family's docstring, in place of the one the command writes. -/
syntax (name := mojoFoot) (docComment)? "mojo_foot " ident " := " term:max term:max : command

/-- Elaborates `mojo_foot`; `unsafe` because it evaluates the function, `Kernel.footOf`,
`Kernel.progOk`'s tests (to refuse with a reason) and the program (to find the witness). -/
@[command_elab mojoFoot] unsafe def elabMojoFoot : CommandElab := fun stx => do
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
    throwError "mojo_foot: Kernel.footOf refuses {fnText}: a parameter is marked byval twice \
      or is no pointer marked byval (Kernel.byvalOne)"
  let footT ← `($(mkCIdent ``Kernel.footOf) $Pstx $fnstx $pathsT)
  unless ← evalB (← `(Option.isSome $footT)) do
    throwError "mojo_foot: Kernel.footOf gives no footprint of the paths {pathsText} of \
      {fnText}"
  let F ← `(Option.getD $footT ⟨[], [], fun _ => false⟩)
  let tests : List (TSyntax `term × String) := [
    (← `($(mkCIdent ``pathTree) $pathsT), "the paths are no tree (pathTree)"),
    (← `($(mkCIdent ``noAlloca) $pathsT), "a path has an alloca (noAlloca)"),
    (← `(List.all ($F).bufs fun e => !(e.reads && e.writes)),
      "a buffer of the footprint is both read and written"),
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
  let (args, bufs, ro) ← match footWitness Fv Pv.layout fn with
    | .ok w => pure w
    | .error e => throwError "mojo_foot: no witness of the footprint of {fnText}: {e}"
  let Lv : Launch := { grid := fun _ => 1, block := fun | .x => bx | .y => by' | .z => bz }
  unless Fv.launch Lv do
    throwError "mojo_foot: the footprint's launch test refuses the witness launch of {fnText}, \
      one block of {bx} by {by'} by {bz} threads ({reqText})"
  if let some why := preWhy Fv fn Pv.layout args (Witness.mem Pv.layout bufs ro) then
    throwError "mojo_foot: the caller's side of the footprint of {fnText} fails at the witness: \
      {why} (Kernel.Foot.pre?)"
  unless sharedFits Pv.layout Pv.module.globals.toList 0 do
    throwError "mojo_foot: the shared memory of {fnText} is not placeable at the witness launch \
      (sharedFits)"
  let (footN, _, _, shFree) ← elabFam s!"mojo_foot {n}" n n Pstx fnstx fnText coversN pathsT doc?
  -- `n.wit`: the terms of the witness, its statement, and its proof by the kernel
  let Lt ← if bz == 1 then `($(mkCIdent ``launch2) 1 1 $(quote bx) $(quote by'))
    else `(({ grid := fun _ => 1
              block := fun | .x => $(quote bx) | .y => $(quote by') | .z => $(quote bz) } :
        $(mkCIdent ``Launch)))
  let argTs ← args.toArray.mapM witTerm
  let bufTs ← bufs.toArray.mapM fun (w, xs) =>
    `(($(quote w), List.replicate $(quote xs.length) 0))
  let roTs := ro.toArray.map fun b => (quote b : Lean.Term)
  let memT ← `($(mkCIdent ``Witness.mem) ($Pstx).layout [$bufTs,*] [$roTs,*])
  let launchT ← `($(mkCIdent ``Kernel.Foot.launch) $(mkCIdent footN) $Lt = true)
  let preT ← `($(mkCIdent ``Kernel.Foot.Pre) $(mkCIdent footN) $fnstx ($Pstx).layout
    [$argTs,*] $memT)
  let prePf ← `($(mkCIdent ``Kernel.Foot.pre?_sound) ($(mkCIdent ``Witness.mem_free) _ _)
    (by decide +kernel))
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
  | some c => modifyEnv (addAlias · (ns ++ n ++ `wit) c)
  | none =>
    elabCommand (← unsealCmd (← `(command| theorem $(mkIdent (n ++ `wit)) : $witT := $witPf)))
    let bufText := if bufs.isEmpty then "no buffer" else ", ".intercalate
      ((bufs.zip ro).map fun ((_, xs), r) =>
        s!"{xs.length} zero bytes" ++ if r then " (read-only)" else "")
    let reqDoc := if req.isSome then "the kernel's nvvm.reqntid" else
      "the kernel has no nvvm.reqntid"
    let shDoc := if shFree then "" else
      ", and the shared memory placeable there (`sharedFits`) by `decide +kernel`"
    addDocStringCore (ns ++ n ++ `wit) s!"**The premises of `{n}` hold at one launch, arguments \
      and memory**, so it is not vacuous: one block of {bx} by {by'} by {bz} \
      threads in a grid of one block ({reqDoc}), the arguments written in the statement, and the \
      buffers {bufText} (`Witness.mem`): `{short footN}`'s launch test there by \
      `decide +kernel`, and its caller's side (`Kernel.Foot.Pre`) by `Kernel.Foot.pre?_sound` \
      at `Witness.mem_free` and `Kernel.Foot.pre?` by `decide +kernel`{shDoc} \
      (`mojo_foot {n}`, which chose them). It covers this one kernel at this one launch."

end MojoProof.Sym
