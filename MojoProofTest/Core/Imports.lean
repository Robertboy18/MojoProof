import MojoProof.Core.Chunks
import MojoProof.Core.Laminar
import MojoProof.Core.Layout.Algebra
import MojoProof.Core.Layout.Basic
import MojoProof.Core.Layout.Bits
import MojoProof.Core.Layout.Crd
import MojoProof.Core.Layout.Laws
import MojoProof.Core.Layout.Swizzle
import MojoProof.Core.Layout.TwoLevel
import MojoProof.Core.MixedRadix
import MojoProof.Core.NaN
import MojoProof.Core.OneRun
import MojoProof.Core.Race
import MojoProof.Core.RaceKey
import MojoProof.Core.Run
import MojoProof.Core.Sig
import MojoProof.Core.Sound
import MojoProof.Core.Spec.Basic
import MojoProof.Core.Spec.Comp
import MojoProof.Core.Spec.CompGraded
import MojoProof.Core.Spec.DecEq
import MojoProof.Core.Spec.Import
import MojoProof.Core.Spec.Linear
import MojoProof.Core.Transfer
import MojoProof.Core.Uses
import MojoProof.Core.View
import Lean.Elab.Command

/-!
# The core's imports

The core, the modules under `MojoProof/Core/` (in `lean_lib MojoProof`), names no front end. This
test reads the import graph from the environment, each imported module with the imports its
`.olean` file records, not from the files' text, and fails the build unless:

* every core module imports directly only modules `MojoProof.Core.*`, `Mathlib.*`, `FloatLib` and
  `FloatLib.*`, besides `Init`, which every module imports implicitly (`badImports` is empty);
* the import closure of the core modules has no module outside the core whose first component
  starts with `MojoProof` or `TorchLean` (`frontEnds` is empty);
* every `.lean` file under `MojoProof/Core/` is a module of this test's environment, so the two
  checks cover every core module (a new core module is imported here).

`badImports` and `frontEnds` are functions of a graph. The `#guard`s check that they refuse a
small graph with one more import, of a `MojoProof.*` module, of a `TorchLean.*` module, or of a
module that is neither, directly from a core module or through a `Mathlib.*` module; the check of
the environment also refuses the core's graph with one more import of `MojoProof.Sem.Trace` and
of `TorchLean.Tensor`.
-/

namespace MojoProofTest.Core.Imports

open Lean

/-- An import graph: modules, each with its direct imports. -/
abbrev Graph := List (Name × List Name)

/-- `m` is a module strictly under `p`, a module `p.*`. -/
def under (p m : Name) : Bool := p != m && p.isPrefixOf m

/-- The modules a core module may import directly: `MojoProof.Core.*`, `Mathlib.*`, `FloatLib`,
`FloatLib.*`, and `Init`, which every module imports implicitly. -/
def allowed (m : Name) : Bool :=
  under `MojoProof.Core m || under `Mathlib m || m == `FloatLib || under `FloatLib m || m == `Init

/-- The direct imports of the core modules (`MojoProof.Core.*`) of `g` that `allowed` refuses, each
with its module. -/
def badImports (g : Graph) : List (Name × Name) :=
  g.flatMap fun (m, is) =>
    if under `MojoProof.Core m then (is.filter (!allowed ·)).map (m, ·) else []

/-- The modules reachable from the list `todo` by the imports `imps`, added to `seen`, in at most
`fuel` steps; each step visits the first module of `todo`. -/
def reach (imps : NameMap (List Name)) : Nat → List Name → NameSet → NameSet
  | 0, _, seen => seen
  | _ + 1, [], seen => seen
  | fuel + 1, m :: todo, seen =>
    if seen.contains m then reach imps fuel todo seen
    else reach imps fuel (((imps.find? m).getD []) ++ todo) (seen.insert m)

/-- The import closure of the core modules of `g`: the modules reachable from them by the imports
of `g`, the core modules included. The list of modules to visit gets every core module once and
the imports of each module once, so the number of core modules plus the number of imports bounds
the steps. -/
def closure (g : Graph) : NameSet :=
  let core := (g.filter fun (m, _) => under `MojoProof.Core m).map (·.1)
  let imps := g.foldl (fun r (m, is) => r.insert m is) ({} : NameMap (List Name))
  reach imps (core.length + (g.map (·.2.length)).sum) core {}

/-- A front end's module: one outside the core (`MojoProof.Core.*`) whose first component starts
with `MojoProof` or `TorchLean`. -/
def frontEnd (m : Name) : Bool :=
  !(`MojoProof.Core).isPrefixOf m &&
    (m.getRoot.toString.startsWith "MojoProof" || m.getRoot.toString.startsWith "TorchLean")

/-- The front ends' modules in the import closure of the core modules of `g`. -/
def frontEnds (g : Graph) : List Name := Id.run do
  let mut r := []
  for m in closure g do
    if frontEnd m then r := m :: r
  return r.reverse

/-- A small import graph that passes both checks, a test fixture: two core modules, one importing
the other, Mathlib and FloatLib. -/
def small : Graph :=
  [(`MojoProof.Core.A, [`Init, `MojoProof.Core.B, `Mathlib.Logic.Relation, `FloatLib]),
   (`MojoProof.Core.B, [`Init, `FloatLib.Numerics.Reduction.Tree]),
   (`Mathlib.Logic.Relation, [`Init, `Mathlib.Order.Basic]),
   (`Mathlib.Order.Basic, [`Init]), (`FloatLib, [`Init]),
   (`FloatLib.Numerics.Reduction.Tree, [`Init]), (`Init, [])]

/-- `small` with the module `m` imported by the module `byM`, a test fixture. -/
def plus (byM m : Name) : Graph :=
  small.map fun (n, is) => if n == byM then (n, is ++ [m]) else (n, is)

#guard badImports small == [] && frontEnds small == []
#guard (closure small).contains `Mathlib.Order.Basic && !(closure small).contains `Lean
-- a core module importing a front end's module: both checks refuse it
#guard badImports (plus `MojoProof.Core.B `MojoProof.Sem.Trace) ==
  [(`MojoProof.Core.B, `MojoProof.Sem.Trace)]
#guard frontEnds (plus `MojoProof.Core.B `MojoProof.Sem.Trace) == [`MojoProof.Sem.Trace]
#guard badImports (plus `MojoProof.Core.A `TorchLean.Tensor) ==
  [(`MojoProof.Core.A, `TorchLean.Tensor)]
#guard frontEnds (plus `MojoProof.Core.A `TorchLean.Tensor) == [`TorchLean.Tensor]
#guard frontEnds (plus `MojoProof.Core.A `MojoProofTest.Bad) == [`MojoProofTest.Bad]
-- through an allowed module: only the closure's check refuses it
#guard badImports (plus `Mathlib.Order.Basic `TorchLean.Spec) == [] &&
  frontEnds (plus `Mathlib.Order.Basic `TorchLean.Spec) == [`TorchLean.Spec]
#guard frontEnds (plus `FloatLib `MojoProofKernels.Vadd) == [`MojoProofKernels.Vadd]
-- a module that is neither a front end's nor allowed: only the direct check refuses it
#guard badImports (plus `MojoProof.Core.A `Lean.Elab.Command) ==
    [(`MojoProof.Core.A, `Lean.Elab.Command)] &&
  frontEnds (plus `MojoProof.Core.A `Lean.Elab.Command) == []
#guard badImports (plus `MojoProof.Core.A `FloatLibExtra) == [(`MojoProof.Core.A, `FloatLibExtra)]
#guard badImports (plus `MojoProof.Core.A `Mathlib) == [(`MojoProof.Core.A, `Mathlib)]

/-- The import graph of `env`: every imported module with the imports its `.olean` file records.
-/
def envGraph (env : Environment) : Graph :=
  (List.range env.header.moduleNames.size).map fun i =>
    (env.header.moduleNames[i]!, (env.header.moduleData[i]!.imports.map (·.module)).toList)

/-- The modules of the `.lean` files under `root/MojoProof/Core`. -/
def coreFiles (root : System.FilePath) : IO (List Name) := do
  let n := root.components.length
  let files ← System.FilePath.walkDir (root / "MojoProof" / "Core")
  return (files.toList.filter (·.extension == some "lean")).map fun p =>
    ((p.withExtension "").components.drop n).foldl (fun m s => .str m s) .anonymous

open Elab Command in
/-- Throws unless the import graph of this environment passes `badImports` and `frontEnds` and
every `.lean` file under `MojoProof/Core/` (next to this file's `MojoProofTest/`) is one of its
modules;
then logs the core modules checked and the two mutants of the graph refused. -/
def checkCore : CommandElabM Unit := do
  let env ← getEnv
  let g := envGraph env
  let bad := badImports g
  unless bad.isEmpty do
    throwError
      "core modules import outside MojoProof.Core.*, Mathlib.* and FloatLib: {toString bad}"
  let fe := frontEnds g
  unless fe.isEmpty do
    throwError "the core's import closure has a front end's modules: {toString fe}"
  let here := System.FilePath.mk (← getFileName)
  let root := ((here.parent.bind (·.parent)).bind (·.parent)).getD ⟨"."⟩
  let missing := (← coreFiles root).filter (!env.header.moduleNames.contains ·)
  unless missing.isEmpty do
    throwError "core modules this test does not import: {toString missing}"
  let core := (g.filter fun (m, _) => under `MojoProof.Core m).map (·.1)
  logInfo m!"core modules: {toString core}"
  for m in [`MojoProof.Sem.Trace, `TorchLean.Tensor] do
    let g' := g.map fun (n, is) => if n == `MojoProof.Core.OneRun then (n, is ++ [m]) else (n, is)
    if badImports g' == [(`MojoProof.Core.OneRun, m)] && frontEnds g' == [m] then
      logInfo m!"refused: MojoProof.Core.OneRun importing {m}"

/--
info: core modules: [MojoProof.Core.Sig, MojoProof.Core.Race, MojoProof.Core.Chunks,
  MojoProof.Core.Laminar, MojoProof.Core.Layout.Basic, MojoProof.Core.Layout.Algebra,
  MojoProof.Core.Layout.Crd, MojoProof.Core.Layout.Laws, MojoProof.Core.Layout.Bits,
  MojoProof.Core.Layout.Swizzle, MojoProof.Core.Layout.TwoLevel, MojoProof.Core.MixedRadix,
  MojoProof.Core.NaN, MojoProof.Core.OneRun, MojoProof.Core.RaceKey, MojoProof.Core.Run,
  MojoProof.Core.Sound, MojoProof.Core.Spec.Basic, MojoProof.Core.Spec.Comp,
  MojoProof.Core.Spec.CompGraded, MojoProof.Core.Spec.DecEq, MojoProof.Core.Spec.Import,
  MojoProof.Core.Spec.Linear, MojoProof.Core.Transfer, MojoProof.Core.Uses, MojoProof.Core.View]
---
info: refused: MojoProof.Core.OneRun importing MojoProof.Sem.Trace
---
info: refused: MojoProof.Core.OneRun importing TorchLean.Tensor
-/
#guard_msgs (whitespace := lax) in
#eval checkCore

end MojoProofTest.Core.Imports
