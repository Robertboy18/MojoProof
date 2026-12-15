import MojoProof.Sym.Family
import MojoProofTest.FootFits
import MojoProofTest.Family
import MojoProofTest.ImportSpec

/-!
# A refused command adds nothing

Each command here fails after it added a declaration, and the environment from before it is
restored (`MojoProof.Sym.rollback`), so that none of its declarations is one of this module
(checked on the environment after each); one accepted run of each command declares its names.

* `mojo_foot` at a kernel whose footprint `Kernel.footOf` refuses: the command first adds
  `mojo_kernel`'s declarations (the summaries, the paths, `covers` and the kernel theorem) and
  then fails, naming the paths it added. The kernel is MojoProofTest/FootFits.lean's `over`, in a
  program whose functions are mapped by `Array.map`, so that no `covers` theorem of another module
  is at it and the command adds its own.
* `sym_summary_family` with its equation's name taken: the summary `clashF` is added, then the
  equation `clashF_eq` fails. Accepted: `accF` and `accF_eq`, the naive family's block 0 from
  position 1 (MojoProofTest/NaiveFamRun.lean's `entryF` is from position 0).
* `sym_segs` with its second segment's name taken: the first segment is added, then
  `clashS_1` fails. Accepted: `accS_0`, the segment of `cut` (gemv's function with block 10 cut
  after its first call) from that call's position: the call alone, so that it is no segment of
  MojoProofTest/GemvLoopTail.lean's (from position 1).
* `import_spec` with a name it declares taken (`Taken`: `readOut_sum`; `Collide`: the importer's
  own, `sumImp`, whose `eq` case closes; `CollideOpen`: the importer's own, whose `eq` case is
  open; `Rooted`: the importer's `_root_.Existing.sumImp`, resolved from the root, whose `eq` case
  is open): the command checks every name it declares first, as Lean resolves it, and fails at the
  taken one with that error alone, no warning, and the constant declared before it keeps its type
  and value; with one name for two roles (`AsReader`: the importer named `readIn`, whose `eq`
  case is open): the command fails naming both roles; with the importer named like a declaration
  the source type's inductive adds (`AuxName`: `SumOp.casesOn`, whose `eq` case is open): the
  importer under its own name does not elaborate, and the command fails at it, no warning; and with
  a reading that does not elaborate (`Unread`: a name that is not declared): the inductive type,
  `denote`, `translate` and the readings are added before the error. Accepted: `Kept`, with the
  importer. The importer dropped with its warning is no error (`Open`, as
  MojoProofTest/ImportSpec.lean's): the other declarations stay, the importer is not declared.

The refusals of `mojo_kernel`, `mojo_safe` and `mojo_add_parts` after declarations are checked the
same way in MojoProofTest/TritonFoot.lean and MojoProofTest/SafeRoute.lean.
-/

namespace MojoProofTest.Rollback

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootFits
  MojoProofTest.SymLane

/-- `over`'s program with its functions mapped by `Array.map` (each to itself). -/
def overMap : Program :=
  { over.prog with module := { over.prog.module with funcs := over.prog.module.funcs.map id } }

/-- error: mojo_foot: Kernel.footOf gives no footprint of the paths
MojoProofTest.Rollback.overMapFam.paths of over.fn_0, nor of them read on their edges
(Kernel.edges) -/
#guard_msgs (whitespace := lax) in
mojo_foot overMapFam := overMap over.fn_0

-- The refusal adds nothing: no declaration of this module is under `overMapFam`, the paths the
-- message names among them.
open Lean in
run_cmd do
  let ks := (← getEnv).constants.map₂.toList.filterMap fun (n, _) =>
    if (`MojoProofTest.Rollback.overMapFam).isPrefixOf n then some n else none
  unless ks.isEmpty do throwError "kept after the refusal: {ks}"

/-- The name `sym_summary_family clashF` gives its equation, taken. -/
def clashF_eq : String := "the equation of clashF, taken"

/-- error: (kernel) constant has already been declared 'MojoProofTest.Rollback.clashF_eq' -/
#guard_msgs in
sym_summary_family clashF (sA sB sC) := MojoProofTest.NaiveFam.prog MojoProofTest.NaiveFam.fn
  MojoProofTest.SymPhi.naive.fn_0.b_0.label 0 contract

/-- The naive family's block 0 from position 1. -/
sym_summary_family accF (sA sB sC) := MojoProofTest.NaiveFam.prog MojoProofTest.NaiveFam.fn
  MojoProofTest.SymPhi.naive.fn_0.b_0.label 1 contract

/-- The name `sym_segs clashS` gives its second segment, taken. -/
def clashS_1 : String := "the second segment of clashS, taken"

/-- error: (kernel) constant has already been declared 'MojoProofTest.Rollback.clashS_1' -/
#guard_msgs in
sym_segs clashS := gemv.prog gemv.fn_0 gemv.fn_0.b_10.label 1 [2, 6, 10, 14, 18]

/-- gemv's function with block 10 cut after its first call (its statements 0 to 2). -/
def cut : Func :=
  { gemv.fn_0 with
    blocks := gemv.fn_0.blocks.set! 10
      ({ gemv.fn_0.b_10 with stmts := gemv.fn_0.b_10.stmts.extract 0 3 }) }

/-- The segment of `cut`'s block 10 from its call at position 2: the call alone. -/
sym_segs accS := gemv.prog cut gemv.fn_0.b_10.label 2 [2]

section Spec
variable (g : MojoProof.Core.RealGrades Fin fun _ => Unit) (mono : ∀ σ E A, Monotone (g σ E A))

namespace Taken
/-- The name `import_spec` gives the unfolding of `readOut` at `.sum`, taken. -/
def readOut_sum : String := "the unfolding of readOut at sum, taken"

/-- error: `MojoProofTest.Rollback.Taken.readOut_sum` has already been declared -/
#guard_msgs in
/-- The sum's importer, with the name of `readOut`'s unfolding taken. -/
import_spec sumImp g mono : SumOp (n : ℕ) using MojoProofTest.ImportSpec.sum_rev where
  /-- The sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end Taken

namespace Unread
/-- error: Unknown identifier `noSuchName`
---
error: Unknown identifier `noSuchName`

Note: It is not possible to treat `noSuchName` as an implicitly bound variable here because
the `autoImplicit` option is set to `false`.
---
warning: declaration uses `sorry`
-/
#guard_msgs in
/-- The sum's importer, with an input reading that does not elaborate. -/
import_spec sumImp g mono : SumOp (n : ℕ) using MojoProofTest.ImportSpec.sum_rev where
  /-- The sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev + noSuchName
    at fun _ => y
end Unread

namespace Kept
/-- The sum's importer, accepted: its `eq` case by `MojoProofTest.ImportSpec.sum_rev`. -/
import_spec sumImp g mono : SumOp (n : ℕ) using MojoProofTest.ImportSpec.sum_rev where
  /-- The sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end Kept

namespace Open
/-- warning: import_spec: `sumImp` is not declared, its `eq` has an open case:
import_fact: no theorem of this file closes the goal
  2 * ∑ i, v i = (Core.Spec.sumReal g mono).f n (fun i => v (Fin.rev i)) o✝
-/
#guard_msgs in
/-- Twice the sum's importer, dropped: no theorem closes its `eq` case. -/
import_spec sumImp g mono : SumOp (n : ℕ) where
  /-- Twice the sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := 2 * ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end Open

namespace Collide
/-- The importer's own name, taken. -/
def sumImp : String := "the importer, taken"

/-- error: `MojoProofTest.Rollback.Collide.sumImp` has already been declared -/
#guard_msgs in
/-- The sum's importer, with its own name taken: its `eq` case closes, the command fails. -/
import_spec sumImp g mono : SumOp (n : ℕ) using MojoProofTest.ImportSpec.sum_rev where
  /-- The sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end Collide

namespace CollideOpen
/-- The importer's own name, taken, before an importer whose `eq` is open. -/
def sumImp : String := "the importer, taken before an open eq"

/-- error: `MojoProofTest.Rollback.CollideOpen.sumImp` has already been declared -/
#guard_msgs in
/-- Twice the sum's importer, with its own name taken: its `eq` case is open (as `Open`'s), and
the command fails at the name, with no warning. -/
import_spec sumImp g mono : SumOp (n : ℕ) where
  /-- Twice the sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := 2 * ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end CollideOpen

namespace AsReader
/-- error: import_spec: the input reader and the importer are both named
`MojoProofTest.Rollback.AsReader.readIn` -/
#guard_msgs (whitespace := lax) in
/-- Twice the sum's importer, named like the input reader: its `eq` case is open (as `Open`'s),
and the command fails at the one name for two roles, with no warning. -/
import_spec readIn g mono : SumOp (n : ℕ) where
  /-- Twice the sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := 2 * ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end AsReader

/-- The name an importer written `_root_.Existing.sumImp` declares, in any namespace, taken. -/
def _root_.Existing.sumImp : String := "the rooted importer, taken"

namespace Rooted
/-- error: `Existing.sumImp` has already been declared -/
#guard_msgs in
/-- Twice the sum's importer, under a `_root_.` name taken: its `eq` case is open, and the
command fails at the name it resolves to, with no warning. -/
import_spec _root_.Existing.sumImp g mono : SumOp (n : ℕ) where
  /-- Twice the sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := 2 * ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end Rooted

namespace AuxName
/-- error: `MojoProofTest.Rollback.AuxName.SumOp.casesOn` has already been declared -/
#guard_msgs in
/-- Twice the sum's importer, named like the source type's `casesOn`, which the inductive
declares (so the name is free before the command): its `eq` case is open, and the importer under
its own name does not elaborate, so the command fails, with no warning. -/
import_spec SumOp.casesOn g mono : SumOp (n : ℕ) where
  /-- Twice the sum of a real vector. -/
  | sum (v : Fin n → ℝ) → (y : ℝ) := 2 * ∑ i, v i
    ↦ MojoProof.Core.Spec.sumReal g mono
    from fun i => v i.rev
    at fun _ => y
end AuxName
end Spec

-- The names taken before the refused commands keep their values.
#guard CollideOpen.sumImp == "the importer, taken before an open eq"
#guard Existing.sumImp == "the rooted importer, taken"

-- The refusals add nothing: no declaration of this module is under a refused command's names
-- but the names taken before it; the accepted runs' names are declared, and the dropped importer
-- leaves its other declarations.
open Lean in
run_cmd do
  let env ← getEnv
  let r (n : Name) : Name := `MojoProofTest.Rollback ++ n
  let kept := env.constants.map₂.toList.filterMap fun (n, _) =>
    if [r `clashF, r `clashS_0, r `Taken, r `Unread, r `Collide, r `CollideOpen, r `AsReader,
        r `Rooted, r `AuxName].any
        (·.isPrefixOf n) && n != r `Taken.readOut_sum && n != r `Collide.sumImp &&
        n != r `CollideOpen.sumImp then some n else none
  unless kept.isEmpty do throwError "kept after a refusal: {kept}"
  for n in [`accF, `accF_eq, `accS_0, `Kept.sumImp, `Kept.readIn, `Kept.readIn_sum, `Open.readIn,
      `Open.readIn_sum, `Open.readOut_sum] do
    unless env.contains (r n) do throwError "{n} is not declared"
  if env.contains (r `Open.sumImp) then throwError "Open.sumImp is declared"
  unless (env.find? (r `CollideOpen.sumImp)).any (·.type == .const ``String []) do
    throwError "CollideOpen.sumImp is not the string declared before the command"
  unless (env.find? `Existing.sumImp).any (·.type == .const ``String []) do
    throwError "Existing.sumImp is not the string declared before the command"

end MojoProofTest.Rollback
