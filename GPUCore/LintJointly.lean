module

public meta import GPUCore.LintWalk

/-!
# GPUCore.LintJointly: the premises of one statement read together

The last step of rule R6's walk (GPUCore/LintWalk.lean), in a module of its own since round 163
so that GPUCore/LintWalk.lean stays under 2,500 lines (the names are unchanged):

* `aboutWitnesses` and `aboutWitnessesAlone`: `aboutWitnessesOf` where no local is an input yet,
  and with `16` steps and `false` when it throws;
* `premisesJointly`: whether the premises of one statement that mention a witness may hold
  together at one choice of the witnesses (one `jointGoals` search; `false` when a step throws);
* `aboutWitnessesAll`: whether each premise is about the witnesses alone
  (`aboutWitnessesAlone`) and they may hold together (`premisesJointly`).

GPUCore/Lint.lean's rules R3 and R6 call `aboutWitnessesAll` and `premisesJointly`.
-/

public meta section

namespace GPUCore

open Lean Meta

/-- `aboutWitnessesOf ws #[] guarded fuel p`: whether `p` is about the witnesses `ws` alone, read
where no local is an input of the walk yet (rules R3 and R6; its type is the one
round 126 gave it, audit 127 H6 added the inputs to `aboutWitnessesOf`). -/
def aboutWitnesses (ws : Array FVarId) (guarded : Bool) (fuel : Nat) (p : Expr) : MetaM Bool :=
  aboutWitnessesOf ws #[] guarded fuel p

/-- `aboutWitnesses ws false 16 p`, and `false` when it throws (rules R3 and R6). -/
def aboutWitnessesAlone (ws : Array FVarId) (p : Expr) : MetaM Bool :=
  try aboutWitnesses ws false 16 p catch _ => return false

/-- Whether the propositions `ps`, premises of one statement (each the type of one of its
binders), **may hold together** at one choice of the witnesses `ws` (rules R3 and R6): those that mention a witness, instantiated, are the goals of one `jointGoals` search (in a new
metavariable depth, inside `withoutModifyingState`, so nothing it assigns survives), each witness
one value shared by all of them, as the conjuncts of one premise are (`jointMayBuild`), with
`16` steps for each of them (each premise read alone had `16`); `true` when fewer than two mention
a witness (one alone is read by `aboutWitnessesAlone`), `false` when a step throws (fail closed).
So two binders `(_a : TwoJ 0 w X) (_b : TwoJ 0 (Nat.succ w) X)`, `w := ToyExec.write X`
(GPUCoreTest/LintJoint.lean's `TwoJ`, one constructor at `0 1`), which need `w = 1` and
`w = 0`, do not hold together, though each holds alone at its own `X`; until round 144 R6 read each
binder alone, so the statement that takes them was evidence of a hang (vacuously, for no `X`
satisfies both). -/
def premisesJointly (ws : Array FVarId) (ps : Array Expr) : MetaM Bool := do
  let gen := fun (e : Expr) => ws.any e.containsFVar
  let qs ← ps.filterMapM fun p => do
    let p ← instantiateMVars p
    return if gen p then some p else none
  if qs.size < 2 then return true
  try
    withoutModifyingState <| withNewMCtxDepth <|
      jointGoals gen (16 * qs.size) #[] #[] qs.toList
  catch _ => return false  -- `false` rejects

/-- Whether each of the propositions `ps`, premises of one statement, is about the witnesses `ws`
alone (`aboutWitnessesAlone`) and they may hold together at one choice of them
(`premisesJointly`; rules R3 and R6, audit 143 H1: until round 144 each premise was read alone). -/
def aboutWitnessesAll (ws : Array FVarId) (ps : Array Expr) : MetaM Bool := do
  unless ← ps.allM (aboutWitnessesAlone ws) do return false
  premisesJointly ws ps

end GPUCore
