module

public import GPUCore.Evidence
public meta import GPUCore.Evidence
public meta import Lean.Elab.Command

/-!
# Clauses and their footprint

REDESIGN.md section 2: "The footprint walks proofs, not statements." Vendor corollaries discharge
neutral laws through `Provides` instances, so a primitive clause may occur only inside a proof.

* `@[clause e₁ … eₙ]` makes a declaration a clause of the evidence registry, with the registry
  entries `e₁ … eₙ`: constants of type `Entry` whose values reduce to closed `Entry` terms (string
  literals, list literals and the constructors of `GPUCore.Evidence`). The attribute reads each
  entry when it is applied, from the module's private view, so an entry's body need not be
  exposed in its own module (an imported entry's must be), and rejects a kind or direction outside
  the registry's lists.
* A premise of a derived entry (`Evidence.derived`) is the full name of another constant of type
  `Entry`. `@[clause]` resolves the premises of every derived entry it reads, transitively, and
  stores the ancestors it reaches (`clauseAncestors`): an entry with no premise, a premise that
  names no `Entry` constant, and a cyclic derivation are errors. The linter's rules R1-R5 read
  the ancestors as they read the clause's own entries (GPUCore/Lint.lean), and a clause one of
  whose ancestors is of kind `"num"` is numeric, so its operation keys are read.
* `@[liveness_only]` marks a declaration that only the liveness stratum L may reach, such as a
  progress model or a liveness-UB predicate (linter rule R1).
* `@[clause]`, `@[liveness_only]` and the linter's attributes may be attached only in the module
  that declares the declaration (`requireLocal`): a module's footprints are computed when it is
  written, so a mark added later, in an importing module, would be missed by every footprint
  computed before it.
* `footprint c` is the set of clauses, liveness-only declarations and sentinels (`sentinels`)
  that `c` reaches: it walks `c`'s type and value and, recursively, those of every constant they
  mention, the constructors of every inductive type included, as `Lean.collectAxioms` does.
  The walk finds footprints per recursive component (Tarjan's algorithm, `Footprint.visit`):
  the constants of a component, such as mutual inductive types and their constructors, reach
  each other, so they get one footprint, the union of what each of them reaches; none is read,
  cached or exported before its component is finished.
  Proof bodies are walked, so a clause used only inside an instance's proof is found. A sentinel
  is recorded where a walked type or value mentions it, not where the walk reaches it as a
  constructor of its inductive type, and not in the types of recursors, matchers and the other
  auxiliary declarations of case analysis.
* The footprint of every declaration a module exports is computed when the module is written
  (`footprintExt`), as `Lean.collectAxioms` precomputes axioms, so the walk sees proof bodies that
  a `module` hides from the modules importing it. So is the list of its released theorems
  (`releasedTheoremExt`: every exported theorem, each with the declaration Lean generated it for
  when Lean marks it so, `leanParent?`, and the declaration it is spelled as abstracted out of,
  `abstractedParent?`), which `#lint_release` reads.
* `#footprint c₁ … cₙ` prints, for each `cᵢ`, each clause of its footprint with its
  identifiers, kinds, tier set and statuses, the ancestors of its derived entries
  (`clauseAncestors`) and its operation keys (`clauseKeys?`), and each liveness-only declaration
  it reaches.

The tiers of a clause are the constructors of its entries' evidence; they form a set, not a
ranking (REDESIGN.md section 2).
-/

public meta section

namespace GPUCore

open Lean Meta Elab Command

/-- The kinds of a registry entry (REDESIGN.md section 2). `"prog"` is a progress or
availability premise (a progress model's guarantee, HOST-CFP); `"env"` is any other environment
premise of a library contract, such as ENV-DOMAIN0 (REDESIGN.md 3.1). -/
def entryKinds : List String := ["mem", "prog", "num", "frag", "isa", "tool", "env", "res"]

/-- The directions of a registry entry against its source (REDESIGN.md section 2). -/
def entryDirs : List String := ["equal", "stricter", "weaker", "reading"]

/-- The clauses of the registry: each declaration tagged `@[clause …]`, with its entries, those of
the imported modules and of the current one. -/
initialize clauseExt : SimplePersistentEnvExtension (Name × Array Entry) (NameMap (Array Entry)) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m p => m.insert p.1 p.2
    addImportedFn := fun as => as.foldl (fun m a => a.foldl (fun m p => m.insert p.1 p.2) m) {} }

/-- The declarations tagged `@[liveness_only]`. -/
initialize livenessOnlyExt : TagDeclarationExtension ← mkTagDeclarationExtension

/-- The ancestors of each clause's derived entries: the `Entry` constants their premises name,
transitively, with their entries. -/
initialize ancestorExt :
    SimplePersistentEnvExtension (Name × Array (Name × Entry)) (NameMap (Array (Name × Entry))) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m p => m.insert p.1 p.2
    addImportedFn := fun as => as.foldl (fun m a => a.foldl (fun m p => m.insert p.1 p.2) m) {} }

/-- The clauses that hold each registry entry: for the full name of each `Entry` constant that a
`@[clause]` attribute names, the clauses that name it. Rule R1 reads it, to reject a derivation
from the entry of a liveness-only clause. -/
initialize holderExt : SimplePersistentEnvExtension (Name × Name) (NameMap (Array Name)) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m p => m.insert p.1 (((m.find? p.1).getD #[]).push p.2)
    addImportedFn := fun as => as.foldl (fun m a => a.foldl
      (fun m p => m.insert p.1 (((m.find? p.1).getD #[]).push p.2)) m) {} }

/-- The clauses that hold the registry entry `a`, the full name of an `Entry` constant
(`holderExt`). -/
def entryHolders (env : Environment) (a : Name) : Array Name :=
  ((holderExt.getState env).find? a).getD #[]

/-- The operation keys of each numeric clause (a clause with an entry of kind `"num"`, or with a
derived entry one of whose ancestors is of kind `"num"`), read when it is tagged (`readKeys`): a
description of each key it mentions, with those of the key's required fields (`opKeyFields`) that
are empty or not string literals. -/
initialize opKeyExt : SimplePersistentEnvExtension (Name × Array (String × Array String))
    (NameMap (Array (String × Array String))) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m p => m.insert p.1 p.2
    addImportedFn := fun as => as.foldl (fun m a => a.foldl (fun m p => m.insert p.1 p.2) m) {} }

/-- The operation keys of the numeric clause `c` (`opKeyExt`), or `none` when `c` is not a numeric
clause. -/
def clauseKeys? (env : Environment) (c : Name) : Option (Array (String × Array String)) :=
  (opKeyExt.getState env).find? c

/-- The ancestors of the derived entries of the clause `c`, each `Entry` constant with its entry;
empty when `c` has no derived entry or is not a clause. -/
def clauseAncestors (env : Environment) (c : Name) : Array (Name × Entry) :=
  ((ancestorExt.getState env).find? c).getD #[]

/-- The constants a lint rule watches for through the footprint (rules R1 and R7): the
memory-fairness law of GPUCore/Contract.lean and `NoLivenessUB` of GPUCore/Progress.lean. The
names are not resolved here, since both files import this one. -/
def sentinels : List Name := [`GPUCore.Law.memFair, `GPUCore.NoLivenessUB]

/-- The name of the module that declares `n`: an imported module, or the current one. -/
def moduleOf (env : Environment) (n : Name) : Name :=
  match env.getModuleIdxFor? n with
  | some i => env.allImportedModuleNames[i.toNat]?.getD env.mainModule
  | none => env.mainModule

/-- An error unless `decl` is declared in the current module: the attribute `attr` may not be
attached to a declaration of another module, whose footprints that module has already computed. -/
def requireLocal (attr : String) (decl : Name) : CoreM Unit := do
  let env ← getEnv
  if env.getModuleIdxFor? decl |>.isSome then
    throwError "{attr}: {decl} is declared in the module {moduleOf env decl}; the attribute may \
      only be attached in the module that declares it"

/-- The registry entries of the clause `c`, or `none` when `c` is not a clause. -/
def clauseEntries? (env : Environment) (c : Name) : Option (Array Entry) :=
  (clauseExt.getState env).find? c

/-- Whether `c` is a clause or a liveness-only declaration: the constants a footprint records. -/
def isMarked (env : Environment) (c : Name) : Bool :=
  (clauseExt.getState env).contains c || livenessOnlyExt.isTagged env c

section Decode

/-- `e` in weak head normal form, every definition unfolded. -/
def whnfAll (e : Expr) : MetaM Expr := withTransparency .all <| whnf e

/-- The string literal `e` reduces to, or an error. -/
def decodeString (e : Expr) : MetaM String := do
  match ← whnfAll e with
  | .lit (.strVal s) => return s
  | e' => throwError "clause: {e'} is not a string literal"

/-- The list literal `e` reduces to, each element decoded by `f`, or an error. -/
partial def decodeList {α : Type} (f : Expr → MetaM α) (e : Expr) : MetaM (List α) := do
  let e' ← whnfAll e
  match e'.getAppFnArgs with
  | (``List.nil, #[_]) => return []
  | (``List.cons, #[_, h, t]) => return (← f h) :: (← decodeList f t)
  | _ => throwError "clause: {e'} is not a list literal"

/-- The `Doc` that `e` reduces to, or an error. -/
def decodeDoc (e : Expr) : MetaM Doc := do
  match (← whnfAll e).getAppFnArgs with
  | (``Doc.mk, #[k, v, d]) =>
    return { key := ← decodeString k, version := ← decodeString v, digest := ← decodeString d }
  | _ => throwError "clause: {e} is not a closed `Doc`"

/-- The `Quote` that `e` reduces to, or an error. -/
def decodeQuote (e : Expr) : MetaM Quote := do
  match (← whnfAll e).getAppFnArgs with
  | (``Quote.mk, #[d, s, t]) =>
    return { doc := ← decodeDoc d, sec := ← decodeString s, text := ← decodeString t }
  | _ => throwError "clause: {e} is not a closed `Quote`"

/-- The `Experiment` that `e` reduces to, or an error. -/
def decodeExperiment (e : Expr) : MetaM Experiment := do
  match (← whnfAll e).getAppFnArgs with
  | (``Experiment.mk, #[a, b, c, d, f, g, h, i, j, k]) =>
    return { device := ← decodeString a, uuid := ← decodeString b, arch := ← decodeString c,
             toolkit := ← decodeString d, driver := ← decodeString f, compiler := ← decodeString g,
             date := ← decodeString h, sampling := ← decodeString i, source := ← decodeString j,
             dataHash := ← decodeString k }
  | _ => throwError "clause: {e} is not a closed `Experiment`"

/-- The `Evidence` that `e` reduces to, or an error. -/
def decodeEvidence (e : Expr) : MetaM Evidence := do
  match (← whnfAll e).getAppFnArgs with
  | (``Evidence.stated, #[q]) => return .stated (← decodeQuote q)
  | (``Evidence.example, #[q, n]) => return .example (← decodeQuote q) (← decodeString n)
  | (``Evidence.reading, #[b, g]) => return .reading (← decodeList decodeQuote b) (← decodeString g)
  | (``Evidence.measured, #[x]) => return .measured (← decodeExperiment x)
  | (``Evidence.denied, #[q]) => return .denied (← decodeQuote q)
  | (``Evidence.derived, #[p, r]) =>
    return .derived (← decodeList decodeString p) (← decodeString r)
  | _ => throwError "clause: {e} is not a closed `Evidence`"

/-- The `Status` that `e` reduces to, or an error. -/
def decodeStatus (e : Expr) : MetaM Status := do
  match (← whnfAll e).getAppFnArgs with
  | (``Status.active, #[]) => return .active
  | (``Status.stale, #[d]) => return .stale (← decodeString d)
  | (``Status.challenged, #[c]) => return .challenged (← decodeString c)
  | (``Status.contradicted, #[w]) => return .contradicted (← decodeString w)
  | (``Status.retracted, #[w]) => return .retracted (← decodeString w)
  | _ => throwError "clause: {e} is not a closed `Status`"

/-- The `Entry` that `e` reduces to, or an error. -/
def decodeEntry (e : Expr) : MetaM Entry := do
  match (← whnfAll e).getAppFnArgs with
  | (``Entry.mk, #[i, k, v, s, d]) =>
    return { id := ← decodeString i, kind := ← decodeString k, ev := ← decodeEvidence v,
             status := ← decodeStatus s, dir := ← decodeString d }
  | _ => throwError "clause: {e} is not a closed `Entry`"

end Decode

/-- The registry entry that the constant `n` holds, read by `decodeEntry`: an error when `n` is
not of type `Entry`, or when its kind or direction is outside `entryKinds` or `entryDirs`. -/
def readEntry (n : Name) : MetaM Entry := do
  let c ← mkConstWithLevelParams n
  unless ← isDefEq (← inferType c) (mkConst ``Entry) do
    throwError "clause: {n} is not of type `GPUCore.Entry`"
  let e ← decodeEntry c
  unless entryKinds.contains e.kind do
    throwError "clause: the entry {n} has the kind \"{e.kind}\", not one of {entryKinds}"
  unless entryDirs.contains e.dir do
    throwError "clause: the entry {n} has the direction \"{e.dir}\", not one of {entryDirs}"
  return e

/-- The fields of an operation key (`GPUCore.Num.OpKey`, REDESIGN.md 7.2) that every numeric clause
must give (rule R4): the ISA, the operation, the shape and types, and the target. The SASS opcode,
the SKU and the tool are optional in the key, and the mode state always has a value. -/
def opKeyFields : List String := ["isa", "op", "kind", "target"]

/-- The applications of `f` to `n` arguments in `e`, outermost first. -/
partial def appsOf (f : Name) (n : Nat) (e : Expr) (acc : Array Expr) : Array Expr :=
  let acc := if e.isAppOfArity f n then acc.push e else acc
  match e with
  | .app g a => appsOf f n a (appsOf f n g acc)
  | .lam _ t b _ | .forallE _ t b _ => appsOf f n b (appsOf f n t acc)
  | .letE _ t v b _ => appsOf f n b (appsOf f n v (appsOf f n t acc))
  | .mdata _ b => appsOf f n b acc
  | .proj _ _ b => appsOf f n b acc
  | _ => acc

/-- The operation keys that `e` mentions: each constant of type `GPUCore.Num.OpKey` and each
`OpKey` literal, with those of its fields `opKeyFields` that do not reduce to a nonempty string
literal (so an imported key's body must be exposed). Nothing when `GPUCore.Num.OpKey` is not in the
environment. -/
def readKeys (e : Expr) : MetaM (Array (String × Array String)) := do
  let env ← getEnv
  unless env.contains `GPUCore.Num.OpKey do return #[]
  let consts := e.getUsedConstants.filter fun c =>
    (env.find? c).any fun ci => ci.levelParams.isEmpty && ci.type == mkConst `GPUCore.Num.OpKey
  let lits ← (appsOf `GPUCore.Num.OpKey.mk 8 e #[]).mapM fun k => do
    return (toString (← ppExpr k), k)
  (consts.map (fun c => (toString c, mkConst c)) ++ lits).mapM fun (d, k) => do
    let missing ← opKeyFields.toArray.filterM fun f => do
      if k.hasLooseBVars then return true
      try
        return (← decodeString (mkApp (mkConst (`GPUCore.Num.OpKey ++ f.toName)) k)).isEmpty
      catch _ => return true
    return (d, missing)

/-- Add to `acc` the ancestors of the entry `e`, held by the constant `n`: when `e` is derived,
every `Entry` constant its premises name, read by `readEntry`, and their ancestors. `path` is the
chain of derived entries from the clause's entry to `n`. An error when a derived entry has no
premise, when a premise names no constant of type `Entry`, or when the derivation is cyclic. -/
partial def ancestors (path : List Name) (n : Name) (e : Entry) (acc : Array (Name × Entry)) :
    MetaM (Array (Name × Entry)) := do
  let .derived ps _ := e.ev | return acc
  if ps.isEmpty then throwError "clause: the derived entry {n} has no premise"
  let mut acc := acc
  for p in ps do
    let m := p.toName
    if (n :: path).contains m then
      throwError "clause: the derivation of {(n :: path).getLast!} is cyclic: \
        {" → ".intercalate (((n :: path).reverse ++ [m]).map toString)}"
    unless (← getEnv).contains m do
      throwError "clause: the premise \"{p}\" of the derived entry {n} names no registry entry"
    let pe ← readEntry m
    unless acc.any (·.1 == m) do acc := acc.push (m, pe)
    acc ← ancestors (n :: path) m pe acc
  return acc

/-- `@[clause e₁ … eₙ]`: the declaration is a clause of the evidence registry, with the entries
held by the constants `e₁ … eₙ` (`readEntry`) and the ancestors of their derived entries
(`ancestors`). The clause is numeric, and its operation keys are read (`opKeyExt`), when one of
its entries or one of their ancestors is of kind `"num"`. -/
syntax (name := clause) "clause" (ppSpace ident)+ : attr

/-- `@[liveness_only]`: only the liveness stratum L may reach the declaration (rule R1). -/
syntax (name := liveness_only) "liveness_only" : attr

initialize registerBuiltinAttribute {
  name := `clause
  descr := "a clause of the evidence registry, with its registry entries"
  add := fun decl stx kind => do
    unless kind == AttributeKind.global do throwError "clause: the attribute must be global"
    requireLocal "clause" decl
    if (clauseEntries? (← getEnv) decl).isSome then throwError "clause: {decl} is already a clause"
    let read ← stx[1].getArgs.mapM fun id => do
      let n ← realizeGlobalConstNoOverloadWithInfo id
      withoutExporting <| MetaM.run' do
        let e ← readEntry n
        return (n, e, ← ancestors [] n e #[])
    let anc := read.foldl (fun acc (_, _, as) =>
      as.foldl (fun acc a => if acc.any (·.1 == a.1) then acc else acc.push a) acc) #[]
    modifyEnv (clauseExt.addEntry · (decl, read.map (·.2.1)))
    for (n, _) in read do modifyEnv (holderExt.addEntry · (n, decl))
    unless anc.isEmpty do modifyEnv (ancestorExt.addEntry · (decl, anc))
    if read.any (·.2.1.kind == "num") || anc.any (·.2.kind == "num") then
      let keys ← withoutExporting <| MetaM.run' do
        let ci ← getConstInfo decl
        let ks := (← readKeys ci.type) ++ (← ci.value?.elim (pure #[]) readKeys)
        return ks.foldl (fun acc k => if acc.any (·.1 == k.1) then acc else acc.push k) #[]
      modifyEnv (opKeyExt.addEntry · (decl, keys)) }

initialize registerBuiltinAttribute {
  name := `liveness_only
  descr := "a declaration that only the liveness stratum may reach"
  add := fun decl _ kind => do
    unless kind == AttributeKind.global do throwError "liveness_only: the attribute must be global"
    requireLocal "liveness_only" decl
    modifyEnv (livenessOnlyExt.tag · decl) }

namespace Footprint

/-- A constant on the walk's stack, whose recursive component is not finished: its depth-first
index, its low link (the least index of a constant on the stack that it reaches through constants
on the stack), its position on the stack, and the part of its footprint found so far: the
constant itself if `isMarked` accepts it, the sentinels its walked expressions mention, and the
footprints of the imported and finalized constants they mention. -/
structure Node where
  /-- The depth-first index. -/
  index : Nat
  /-- The low link. -/
  low : Nat
  /-- The position on the stack. -/
  pos : Nat
  /-- The part of the footprint found so far. -/
  part : NameSet

/-- The walk's state, Tarjan's algorithm on the graph whose edges go from a constant to each
constant its walked type and value mention and, for an inductive type, to its constructors: the
finalized footprints, and the constants whose recursive components are not finished. Only a
finalized footprint is read as a constant's footprint, so a constant reached again while its
component is being walked never contributes a partial one. -/
structure State where
  /-- The footprint of each constant whose recursive component is finished, sorted. -/
  done : NameMap (Array Name) := {}
  /-- The node of each constant on the stack. -/
  active : Std.HashMap Name Node := {}
  /-- The constants on the stack, in the order the walk reached them. -/
  stack : Array Name := #[]
  /-- The next depth-first index. -/
  next : Nat := 0

/-- The walk's monad: the environment, whose kernel declarations it reads, and the state. -/
abbrev M := ReaderT Environment (StateM State)

/-- `s` with the names `ns` added. -/
def insertAll (s : NameSet) (ns : Array Name) : NameSet := ns.foldl (·.insert ·) s

/-- Whether `c` is a recursor, a matcher or another auxiliary declaration of case analysis
(`casesOn`, `recOn`, `brecOn`, `below`, `noConfusion`, a sparse `casesOn` or a constructor
elimination), whose type names the constructors of the type it analyses. -/
def isCaseAux (env : Environment) (c : Name) : Bool :=
  isAuxRecursor env c || isSparseCasesOn env c || isNoConfusion env c ||
    Meta.isMatcherCore env c || (env.find? c matches some (.recInfo _))

/-- Add the names `ns` to the part of the footprint of `c`, a constant on the stack. -/
def addPart (c : Name) (ns : Array Name) : M Unit :=
  modify fun s =>
    { s with active := s.active.modify c fun v => { v with part := insertAll v.part ns } }

/-- Lower the low link of `c`, a constant on the stack, to `i` when `i` is less. -/
def lower (c : Name) (i : Nat) : M Unit :=
  modify fun s => { s with active := s.active.modify c fun v => { v with low := min v.low i } }

/-- Finish the visit of `c`: when `c` is the root of its recursive component (its low link is its
index), pop the component off the stack and finalize each of its constants with the union of their
parts, since each of them reaches every other. -/
def finish (c : Name) : M Unit := do
  let s ← get
  let some v := s.active.get? c | return
  unless v.low == v.index do return
  let members := s.stack.extract v.pos s.stack.size
  let fp := members.foldl (fun acc m => acc ∪ ((s.active.get? m).map (·.part)).getD {})
    ({} : NameSet)
  let fp := fp.toArray.qsort Name.lt
  set { s with
    done := members.foldl (·.insert · fp) s.done
    active := members.foldl (·.erase ·) s.active
    stack := s.stack.extract 0 v.pos }

mutual

/-- The edge of the walk from `c`, a constant on the stack, to the constant `d` (Tarjan's
algorithm): an imported `d` (whose footprint `find?` gives) or a finalized one adds its footprint
to `c`'s part; a `d` on the stack is in `c`'s recursive component, and lowers `c`'s low link to
its index; any other `d` is visited, and then adds its footprint to `c`'s part if its component is
finished, or else lowers `c`'s low link to its own. -/
partial def edge (find? : Environment → Name → Option (Array Name)) (c d : Name) : M Unit := do
  if let some fs := find? (← read) d then return ← addPart c fs
  if let some fs := (← get).done.find? d then return ← addPart c fs
  if let some v := (← get).active.get? d then return ← lower c v.index
  visit find? d
  if let some fs := (← get).done.find? d then addPart c fs
  else if let some v := (← get).active.get? d then lower c v.low

/-- Walk the type or value `e` of `c`, a constant on the stack: an edge to every constant `e`
mentions (`edge`), and each sentinel among them added to `c`'s part unless `c` is an auxiliary
declaration of case analysis. -/
partial def walkExpr (find? : Environment → Name → Option (Array Name)) (c : Name) (e : Expr) :
    M Unit := do
  let aux := isCaseAux (← read) c
  e.getUsedConstants.forM fun d => do
    if !aux && sentinels.contains d then addPart c #[d]
    edge find? c d

/-- Visit the constant `c`, neither imported, finalized nor on the stack
(`Lean.CollectAxioms.collect`, recording the constants `isMarked` accepts in place of axioms, and
the sentinels its expressions mention): push it with the next index, its part holding `c` when
`isMarked` accepts it; walk its type and value (`walkExpr`) and, for an inductive type, the edges
to its constructors, which mention it, so that they share its component; then `finish` it. -/
partial def visit (find? : Environment → Name → Option (Array Name)) (c : Name) : M Unit := do
  let env ← read
  let part : NameSet := if isMarked env c then ({} : NameSet).insert c else {}
  modify fun s =>
    let v : Node := { index := s.next, low := s.next, pos := s.stack.size, part := part }
    { s with active := s.active.insert c v, stack := s.stack.push c, next := s.next + 1 }
  let walk := walkExpr find? c
  match env.checked.get.find? c with
  | some (.axiomInfo v) => walk v.type
  | some (.defnInfo v) => walk v.type *> walk v.value
  | some (.thmInfo v) => walk v.type *> walk v.value
  | some (.opaqueInfo v) => walk v.type *> walk v.value
  | some (.quotInfo _) => pure ()
  | some (.ctorInfo v) => walk v.type
  | some (.recInfo v) => walk v.type
  | some (.inductInfo v) => walk v.type *> v.ctors.forM (edge find? c)
  | none => pure ()
  finish c

end

/-- The footprint of `c`, from a state whose stack is empty: precomputed when `c` is imported,
finalized when the walk reached it before, and otherwise visited (`visit`), which finalizes it,
since no constant is left on the stack below it. -/
def footprintOf (find? : Environment → Name → Option (Array Name)) (c : Name) :
    M (Array Name) := do
  if let some fs := find? (← read) c then return fs
  unless (← get).done.contains c do visit find? c
  return ((← get).done.find? c).getD #[]

end Footprint

/-- The precomputed footprints of the imported modules, one sorted array per module. -/
structure FootprintState where
  /-- Each imported module's entries, sorted by name. -/
  imported : Array (Array (Name × Array Name)) := #[]
  deriving Inhabited

/-- The precomputed footprint of the imported constant `c`. -/
def FootprintState.find? (s : FootprintState) (env : Environment) (c : Name) :
    Option (Array Name) := do
  let idx ← env.getModuleIdxFor? c
  let entries ← s.imported[idx.toNat]?
  let entry ← entries.binSearch (c, #[]) (fun a b => Name.quickLt a.1 b.1)
  return entry.2

/-- The footprint of every declaration a module exports, computed when the module is written. -/
initialize footprintExt :
    PersistentEnvExtension (Name × Array Name) (Name × Array Name) FootprintState ←
  registerPersistentEnvExtension {
    mkInitial := pure {}
    addImportedFn := fun es => pure { imported := es }
    addEntryFn := fun s _ => s
    exportEntriesFnEx := fun env s =>
      let exported := env.setExporting true
      let names := env.checked.get.constants.foldStage2
        (fun ns n _ => if (exported.find? n).isSome then ns.push n else ns) #[]
      let entries := (names.mapM fun n => return (n, ← Footprint.footprintOf s.find? n)).run
        (env.setExporting false) |>.run' {}
      .uniform (entries.qsort fun a b => Name.quickLt a.1 b.1)
    asyncMode := .mainOnly }

/-- Whether the last component of `n` is spelled as Lean spells the declarations it abstracts out
of another one (`Name.isInternalDetail` on that component): it starts with `_`, as the `_proof_N`
theorems of `mkAuxTheorem` and `mkAuxLemma` do (Lean/Meta/Closure.lean,
Lean/Meta/Tactic/AuxLemma.lean: the proofs that `abstractNestedProofs`, `omega`, `grind`, `simp`
and instance wrapping abstract), or it is `proof_N`, `match_N`, `eq_N` or `omega_N`. The spelling
alone shows nothing, since a user may name a theorem `proof_1`: `abstractedParent?`
asks for it together with the fact that the declaration it would be abstracted out of mentions
it, which is a dependency and not a mark of generation either. -/
def abstractedSpelling : Name → Bool
  | .str _ s => (Name.str .anonymous s).isInternalDetail
  | _ => false

/-- Whether the type or the value of the constant `p` of the kernel environment mentions `n`. -/
def mentions (env : Environment) (p n : Name) : Bool :=
  match env.checked.get.find? p with
  | some ci =>
    ci.type.getUsedConstants.contains n ||
      (ci.value? (allowOpaque := true)).any (·.getUsedConstants.contains n)
  | none => false

/-- The declaration `p` that Lean generated the declaration `n` of the current module for, when
Lean marks `n` so by something other than the spelling of its name, and `none`
otherwise. `n` is `p.s`, and:

* `n` is a reserved name (`isReservedName`): a theorem that one of the predicates Lean registers
  with `registerReservedNamePredicate` reserves for the existing declaration `p` and realizes on
  demand (the equation lemmas `p.eq_N`, `p.eq_def` and `p.eq_unfold` of a definition, those of a
  matcher `p`, a constructor's `hinj`, congruence theorems, functional induction and cases
  principles). The predicates check `p` in the environment, and Lean's front end refuses a user
  declaration with a reserved name (`checkNotAlreadyDeclared`);
* `n` is a projection (`Environment.getProjectionFnInfo?`, Lean's projection extension), which is
  a theorem for a field of a structure in `Prop`; `p` is the structure;
* `p` is a constructor of the current module and `s` is `inj`, `injEq` or `sizeOf_spec`, or `p` is
  the auxiliary recursor `T.brecOn` (`isAuxRecursor`) of the current module and `s` is `eq`, and
  `n` has no declaration ranges (`declRangeExt`): the theorems that Lean generates with an
  inductive type, in its module, under these names (Lean/Meta/Injective.lean
  `mkInjectiveTheorems`, Lean/Meta/SizeOf.lean `mkSizeOfSpecTheorem`,
  Lean/Meta/Constructions/BRecOn.lean `mkBRecOnFromRec`), by `addDecl`, with no declaration
  ranges and no other mark. Lean takes these names when it declares the type, so a source theorem
  can have one only where Lean generated none (`genInjectivity` or `genSizeOfSpec` false, an
  inductive predicate, a constructor without fields), and then it has the declaration ranges
  that the front end gives every source declaration.

What this rests on: a theorem written in source is `none`, since the front end refuses reserved
names, only the structure command registers projections, and a source theorem has declaration
ranges. A command that calls `addDecl` or `addProjectionFnInfo` can take any of these names without
ranges (a metaprogram, as `#add_theorem` in GPUCoreTest/ReleaseToys.lean is): no mark that Lean
leaves on its generated theorems is out of a command's reach, so `lintRelease` waives the theorem
only when `p` is checked itself (it is not private and has a stratum or `@[stated_text]`) and
reaches every clause that the theorem reaches. A proof that Lean abstracts out of `p`
(`p._proof_N`) is not `p`'s here: its only marks are its spelling and that `p`
mentions it, which a source theorem `p.proof_1` followed by a source definition `p` that uses it has
too, and a command can add it by `addDecl` with no declaration ranges, as `mkAuxLemma` does
(`auxLemmasExt`, the cache of Lean/Meta/Tactic/AuxLemma.lean, is local and is not stored in the
module). `abstractedParent?` names its `p`, and `lintRelease` waives it only when `p` is checked
itself.

Left out, each for its reason: macro scopes (`Name.hasMacroScopes`) mark a name a macro made
hygienic, and the macro may be the user's; an internal name (`Name.isInternal`) or an internal
detail (`Name.isInternalDetail`) alone is a spelling; and recursors, matchers, `casesOn`,
`noConfusion` and the other auxiliary declarations of case analysis are definitions, never
released theorems (`isReleasedTheorem`). -/
def leanParent? (env : Environment) (n : Name) : Option Name :=
  match n with
  | .str p s =>
    let here (c : Name) := (env.getModuleIdxFor? c).isNone && (env.checked.get.find? c).isSome
    if isReservedName env n || (env.getProjectionFnInfo? n).isSome then some p
    else if declRangeExt.contains env n then none
    else if here p && env.isConstructor p && ["inj", "injEq", "sizeOf_spec"].contains s then some p
    else if here p && isAuxRecursor env p && (p matches .str _ "brecOn") && s == "eq" then some p
    else none
  | _ => none

/-- The declaration `p` that the declaration `n` of the current module is spelled as abstracted
out of, and `none` otherwise: `n` is `p.s`, spelled as an abstraction (`abstractedSpelling`:
`p._proof_N`, `p.proof_N`, `p.match_N`, ...), `p` is a declaration of the current module, and
`p`'s type or value mentions `n` (`mentions`). This is a dependency, not a mark of generation: a source theorem `p.proof_1` that a source definition `p` uses has it, and so
does a theorem a command adds by `addDecl`. `lintRelease` waives such a theorem only when `p` is
not private and has a stratum or `@[stated_text]`, so that the rules run on `p` over a footprint
that holds the theorem's clauses, as it does a theorem `leanParent?` names a `p` for. -/
def abstractedParent? (env : Environment) (n : Name) : Option Name :=
  match n with
  | .str p _ =>
    if abstractedSpelling n && (env.getModuleIdxFor? p).isNone &&
        (env.checked.get.find? p).isSome && mentions env p n then some p
    else none
  | _ => none

/-- The released theorems of each module, recorded when the module is written: every theorem it
exports, with or without declaration ranges (so that a theorem a generator adds by `addDecl` is
one), each with the declaration Lean generated it for (`leanParent?`) and the declaration it is
spelled as abstracted out of (`abstractedParent?`), each `.anonymous` when there is none. An
importing module cannot tell these apart itself, since a module exports its theorems as axioms
and hides the values both read. -/
initialize releasedTheoremExt :
    PersistentEnvExtension (Name × Name × Name) (Name × Name × Name)
      (Array (Array (Name × Name × Name))) ←
  registerPersistentEnvExtension {
    mkInitial := pure #[]
    addImportedFn := fun es => pure es
    addEntryFn := fun s _ => s
    exportEntriesFnEx := fun env _ =>
      let exported := env.setExporting true
      let names := env.checked.get.constants.foldStage2 (fun ns n ci =>
        if ci matches .thmInfo _ && (exported.find? n).isSome then
          ns.push (n, (leanParent? env n).getD .anonymous,
            (abstractedParent? env n).getD .anonymous) else ns) #[]
      .uniform (names.qsort fun a b => Name.quickLt a.1 b.1)
    asyncMode := .mainOnly }

/-- The entry of `releasedTheoremExt` for the imported declaration `n`, or `none`. -/
def releasedEntry? (env : Environment) (n : Name) : Option (Name × Name × Name) := do
  let i ← env.getModuleIdxFor? n
  let entries ← (releasedTheoremExt.getState (asyncMode := .mainOnly) env)[i.toNat]?
  entries.binSearch (n, .anonymous, .anonymous) (fun a b => Name.quickLt a.1 b.1)

/-- Whether `n` is a released theorem: for an imported declaration, one that its module recorded
in `releasedTheoremExt`; for a declaration of the current module, a theorem that the module
exports (it is not private). Every exported theorem is one, with or without declaration ranges,
whatever its name, the theorems Lean generates included. -/
def isReleasedTheorem (env : Environment) (n : Name) : Bool :=
  if (env.getModuleIdxFor? n).isSome then (releasedEntry? env n).isSome
  else ((env.setExporting false).find? n matches some (.thmInfo _)) &&
    ((env.setExporting true).find? n).isSome

/-- The declaration Lean generated the released theorem `n` for (`leanParent?`): for an imported
theorem, as its module recorded it in `releasedTheoremExt`; for one of the current module,
computed here. `none` for every other declaration. -/
def generatedFor? (env : Environment) (n : Name) : Option Name :=
  if (env.getModuleIdxFor? n).isSome then
    match releasedEntry? env n with
    | some (_, p, _) => if p.isAnonymous then none else some p
    | none => none
  else if isReleasedTheorem env n then leanParent? env n else none

/-- The declaration the released theorem `n` is spelled as abstracted out of
(`abstractedParent?`): for an imported theorem, as its module recorded it in
`releasedTheoremExt`; for one of the current module, computed here. `none` for every other
declaration. -/
def abstractedFor? (env : Environment) (n : Name) : Option Name :=
  if (env.getModuleIdxFor? n).isSome then
    match releasedEntry? env n with
    | some (_, _, p) => if p.isAnonymous then none else some p
    | none => none
  else if isReleasedTheorem env n then abstractedParent? env n else none

/-- The footprint of the constant `c`: the clauses, liveness-only declarations and sentinels its
type and value reach, through every constant they mention, sorted by name. -/
def footprint {m : Type → Type} [Monad m] [MonadEnv m] (c : Name) : m (Array Name) := do
  let env ← getEnv
  let s := footprintExt.getState (asyncMode := .mainOnly) env
  return (Footprint.footprintOf s.find? c).run (env.setExporting false) |>.run' {}

/-- The footprints of the constants `cs`, walked in their order in one state, so that a later
constant reuses what the walk of an earlier one finalized (`Footprint.footprintOf`). -/
def footprints {m : Type → Type} [Monad m] [MonadEnv m] (cs : Array Name) :
    m (Array (Array Name)) := do
  let env ← getEnv
  let s := footprintExt.getState (asyncMode := .mainOnly) env
  return (cs.mapM (Footprint.footprintOf s.find?)).run (env.setExporting false) |>.run' {}

/-- The footprint of the expression `e`: the sentinels it mentions, and the footprint of every
constant it mentions, sorted by name. -/
def footprintExpr {m : Type → Type} [Monad m] [MonadEnv m] (e : Expr) : m (Array Name) := do
  let env ← getEnv
  let s := footprintExt.getState (asyncMode := .mainOnly) env
  let found := (e.getUsedConstants.foldlM (init := ({} : NameSet)) fun acc d => do
      let acc := if sentinels.contains d then acc.insert d else acc
      return Footprint.insertAll acc (← Footprint.footprintOf s.find? d)
    : Footprint.M NameSet).run (env.setExporting false) |>.run' {}
  return found.toArray.qsort Name.lt

/-- The name of the tier of the evidence `e`: its constructor. -/
def tierName : Evidence → String
  | .stated _ => "stated"
  | .example _ _ => "example"
  | .reading _ _ => "reading"
  | .measured _ => "measured"
  | .denied _ => "denied"
  | .derived _ _ => "derived"

/-- The name of the status `s`: its constructor. -/
def statusName : Status → String
  | .active => "active"
  | .stale _ => "stale"
  | .challenged _ => "challenged"
  | .contradicted _ => "contradicted"
  | .retracted _ => "retracted"

/-- The distinct values of `xs`, in the order of `order` and then of their first occurrence. -/
def ordered (order : List String) (xs : List String) : List String :=
  let xs := xs.eraseDups
  order.filter xs.contains ++ xs.filter (!order.contains ·)

/-- `{a, b, c}`. -/
def braces (xs : List String) : String := "{" ++ ", ".intercalate xs ++ "}"

/-- The line `#footprint` prints for the clause `c` with the entries `es`: its name, its distinct
identifiers, its distinct kinds, its tier set and its status set. -/
def clauseLine (c : Name) (es : Array Entry) : String :=
  let es := es.toList
  s!"  {c}: {", ".intercalate (es.map (·.id)).eraseDups} \
    ({", ".intercalate (ordered entryKinds (es.map (·.kind)))}), \
    tiers {braces (ordered ["stated", "example", "reading", "measured", "denied", "derived"]
      (es.map (tierName ·.ev)))}, \
    status {braces (ordered ["active", "stale", "challenged", "contradicted", "retracted"]
      (es.map (statusName ·.status)))}"

/-- The lines `#footprint` prints under the line of the clause `c`: one for each
ancestor of its derived entries (`clauseAncestors`), with the `Entry` constant, its identifier,
kind, tier and status, the entries the rules R1, R3 and R4 read beside the clause's own; and, when
`c` is a numeric clause (`clauseKeys?`), one for each operation key it names, with the required
fields the key lacks, or one line saying that it names none. -/
def derivedLines (env : Environment) (c : Name) : List String :=
  let anc := (clauseAncestors env c).toList.map fun (a, e) =>
    s!"    derived from {a}: {e.id} ({e.kind}), tier {tierName e.ev}, status {statusName e.status}"
  let keys := match clauseKeys? env c with
    | none => []
    | some ks =>
      if ks.isEmpty then ["    operation keys: none"] else
      ks.toList.map fun (k, missing) =>
        s!"    operation key {k}" ++
          if missing.isEmpty then "" else s!", lacking {", ".intercalate missing.toList}"
  anc ++ keys

/-- The text `#footprint c` prints: the number of clauses in `c`'s footprint and a line for each
(`clauseLine`), each followed by the ancestors of its derived entries and its operation keys
(`derivedLines`), then the liveness-only declarations it reaches, if any. -/
def footprintText (env : Environment) (c : Name) (fp : Array Name) : String :=
  let clauses := fp.filterMap fun n => (clauseEntries? env n).map (n, ·)
  let live := fp.filter fun n => (clauseEntries? env n).isNone && livenessOnlyExt.isTagged env n
  let head := s!"footprint of {c}: {clauses.size} clause{if clauses.size == 1 then "" else "s"}"
  let lines := clauses.toList.flatMap fun (n, es) => clauseLine n es :: derivedLines env n
  let tail := if live.isEmpty then [] else
    [s!"  liveness-only: {", ".intercalate (live.toList.map toString)}"]
  "\n".intercalate (head :: lines ++ tail)

/-- `#footprint c₁ … cₙ` prints the footprint of each constant `cᵢ` (`footprintText`), walked in
their order in one state (`footprints`). -/
syntax (name := footprintCmd) "#footprint" (ppSpace ident)+ : command

/-- Elaborate `#footprint c₁ … cₙ`: an information message for each constant. -/
@[command_elab footprintCmd] def elabFootprint : CommandElab := fun stx => do
  let cs ← stx[1].getArgs.mapM fun id => liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let fps ← footprints cs
  for (c, fp) in cs.zip fps do
    logInfo (footprintText (← getEnv) c fp)

end GPUCore
