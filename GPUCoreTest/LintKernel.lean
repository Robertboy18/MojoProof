module

public import GPUCoreTest.Lint

/-!
# Evidence that the kernel does not accept as a safe declaration, and local
  instances of `instancesInstantiate`

Regressions of `kernelAcceptsSafe` and `trustedEvidence` of GPUCore/LintLimits.lean, and of their
callers `provablyEmpty`, `provablyInhabited` (GPUCore/LintWalk.lean), `decideProp?` and
`instancesInstantiate` (GPUCore/Lint.lean). `collectAxioms` reads the body of an `unsafe` or a
`partial` definition as it reads a safe one's, and the self-recursive `loop : Unit → False`,
`fun u => loop u`, names no axiom, so until round 133 evidence built from `loop ()` was trusted: at
the base 890d9633, `provablyEmpty ℕ` was `true` at an `unsafe` instance `IsEmpty ℕ`, at a simproc
whose proof of `Nonempty ℕ = False` is `False.elim (loop ())` and at a `partial` instance
`IsEmpty ℕ`; `provablyInhabited Empty` was `true` at an `unsafe` instance `Nonempty Empty`;
`decideProp? (0 = 1)` was `some true` at an `unsafe` instance `Decidable (0 = 1)` by `isTrue`; and
`instancesInstantiate (∀ _ : Empty, False)` was `true` at the `unsafe` instance `Nonempty Empty`
(scratch/s133/b/verify/h2.lean, logs/s133/b/verify-base3.log). Now the kernel's check of a safe
definition whose value is the evidence rejects each, and each is `false` (or `none`: the fourth
case asserts that `decideProp?` gives exactly `none`, neither `some true` nor `some false`, as
audit 133 M3 asked; at the base 81ad6b35 it was `none`, scratch/s134/b/verify/h3.lean).

Each piece of bad evidence is added to a copy of the environment that is then dropped
(`withoutModifyingEnv`), so this module declares no `unsafe` or `partial` constant: `loop` is a
kernel definition of safety `unsafe` (a `defnDecl`, which the kernel adds before checking its
value, so the value may name it) or `partial` (a one-element `mutualDefnDecl`, checked in partial
mode, as is the `partial` instance built from it). The added declarations' messages (an
instance's reducibility) are dropped with them. The controls are as at the base:
`provablyEmpty Empty`, `provablyInhabited ℕ`, `instancesInstantiate (ℕ → True)`, `provablyEmpty
PEmpty` at a universe parameter, `provablyEmpty α` at a local `α : Type` with a local instance
`IsEmpty α` (the kernel checks the evidence with the locals abstracted) are `true`, and
`decideProp? (0 = 1)` is `some false`.

The elaborator does not give `Unit → False` by the command `partial def` (no instance of the
type), so it is no route to such evidence: the command below, elaborated in a dropped copy of the
environment, logs an error and adds no constant whose last component is its name (so a private
name counts too). `@[implemented_by] opaque` (likewise) and
`@[implemented_by] def` (no termination proof) log errors too, so no module with them builds,
though Lean's error recovery adds their constants. That check is a pytest test, not moved here, which writes the two commands to a temporary file and elaborates it with
`lake env lean`, since another such test refuses the attribute in every committed
Lean source outside comments, quotations included (B210; until round 134 the check was
scratch/s133/m/verify/implby.lean in the campaign root, which no test runs).

Audit 133 H3: until round 134 `instancesInstantiate` checked the axioms of the constants that the
instance it found names, and not its locals, so at the base 81ad6b35 a local instance
`let inst : Nonempty Empty := sorryAx _`, one whose value is a fresh axiom `vAx : Nonempty Empty`
(added to a dropped copy of the environment), and a local `[Nonempty Empty]` without a value each
made `instancesInstantiate (Empty → False)` `true`, and with it `premisesCertified` of a theorem
`vEF : Empty → False` (scratch/s134/b/verify/h3.lean, logs/s134/b/verify-base2.log); so did the
statement under a `let` or an annotation, which it read as no binder. Now the instance is trusted
evidence (`trustedEvidence`, which checks the value of each `let` it names and the kernel's check
of a safe definition, `kernelAcceptsSafe`) and has no local without a value (`localsHaveValues`),
and a `let` and an annotation are read through, so the third `#eval` gives `false` for each; its
controls: with no local, `{n : ℕ // n * n = 4} → True` is not instantiated (no global instance),
and at a local instance with the honest value `⟨⟨2, rfl⟩⟩` it is, at the base and now.

Audit 134 M1: until round 135 `instancesInstantiate` read any head but a binder, an annotation and
a `let` as no binder, so at the base 840a7ecd it was `true` at a statement `Empty → False` hidden
behind an `abbrev`, a plain `def`, an `@[irreducible] def`, a chain of two definitions and a `let`
of the alias, and `premisesCertified` certified a theorem stating each (`hid_abbrev`, `hid_def`,
`hid_irr`, `hid_chain`, `hid_let` below; scratch/s135/b/verify/m1.lean,
logs/s135/b/verify-base.log). Now a head that is no binder is put in `whnf` at transparency `.all`
(which unfolds each of them) and read as a binder when it is one, so the fourth `#eval` gives
`false` for each, and for a theorem whose statement is a constant the environment holds as an axiom
(`HAx`, added to a dropped copy of the environment), whose value no transparency shows (fail
closed). Its controls: `hid_nat`, a binder `ℕ` behind a definition, which instance search
instantiates, and `hid_true`, with no binder.

Audit 135 M1: until round 136 `instancesInstantiate` read every head that is no binder after
`whnf` at `.all` as binding nothing, so at the base 77c1b1fd it was `true` at a statement whose
reduced head is stuck at a bound variable, and `premisesCertified` certified it: `Bool.rec`
(`head_brec`), a `match` (`head_match`), `Bool.casesOn` (`head_cases`), `Nat.rec` (`head_nrec`)
and the projection `s.P` of a structure variable (`head_proj`, whose field `PropBox.h` makes `P`
`Empty → False`), each stating `Empty → False` or `PEmpty → False` at every value of its binder
(scratch/s136/b/verify/m1.lean, logs/s136/b/verify-base2.log). Now only a sort or an application
of an inductive type is read as binding nothing, and every other head (a stuck recursor or
`match`, a projection, a free variable, a metavariable, an `opaque` constant) fails closed, so the
fifth `#eval` gives `false` at each theorem, and `instancesInstantiate` is `false` at a free
variable applied (`P true`, `P : Bool → Prop`), at a metavariable and at the `opaque` proposition
`OpaqueP`. Its controls: `head_eq` (`∀ n : ℕ, n = n`, an `Eq` after a binder), `hid_true` (the
inductive `True`) and the sort `Prop`, at which `instancesInstantiate` is `true`. -/

namespace GPUCore.Tests.LintKernel

/-- info: ([false, false, false, false, false, false, false, false, false], [true, true, true, true, true, true]) -/
#guard_msgs in
open Lean Meta Simp in
#eval show MetaM (List Bool × List Bool) from do
  let nat := mkConst ``Nat
  let empty := mkConst ``Empty
  let unitFalse ← mkArrow (mkConst ``Unit) (mkConst ``False)
  let quiet (x : MetaM Unit) : MetaM Unit := do
    let msgs := (← getThe Core.State).messages
    x
    modifyThe Core.State fun s => { s with messages := msgs }
  let add (d : DefinitionVal) : MetaM Unit := quiet <| withOptions (Elab.async.set · false) <|
    addDecl (if d.safety == .partial then .mutualDefnDecl [d] else .defnDecl d)
  let loop (n : Name) (safety : DefinitionSafety) : MetaM Unit :=
    add { name := n, levelParams := [], type := unitFalse, hints := .opaque, safety,
          value := mkLambda `u .default (mkConst ``Unit) (mkApp (mkConst n) (.bvar 0)) }
  let elim (n : Name) (α : Expr) : MetaM Expr :=
    mkAppOptM ``False.elim #[some α, some (mkApp (mkConst n) (mkConst ``Unit.unit))]
  let inst (n : Name) (ty v : Expr) (safety : DefinitionSafety) (prio : Nat) : MetaM Unit := do
    add { name := n, levelParams := [], type := ty, value := v, hints := .abbrev, safety }
    quiet <| addInstance n .global prio
  let isEmptyNat := mkApp (mkConst ``IsEmpty [Level.one]) nat
  let emptyNat (n : Name) : MetaM Expr := do
    mkAppOptM ``IsEmpty.mk #[some nat, some (mkLambda `x .default nat (← elim n (mkConst ``False)))]
  let neEmpty := mkApp (mkConst ``Nonempty [Level.one]) empty
  let neEmptyOf (n : Name) : MetaM Expr := do
    mkAppOptM ``Nonempty.intro #[some empty, some (← elim n empty)]
  let zeroOne ← mkEq (mkNatLit 0) (mkNatLit 1)
  let bad := [
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      inst `instU isEmptyNat (← emptyNat `loopU) .unsafe 1000
      provablyEmpty nat,
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      let ne := mkApp (mkConst ``Nonempty [Level.one]) nat
      let pf ← elim `loopU (← mkEq ne (mkConst ``False))
      let keys ← withSimpGlobalConfig <| DiscrTree.mkPath ne
      let proc : Simproc := fun _ => return .done { expr := mkConst ``False, proof? := some pf }
      modifyEnv fun env =>
        simprocExtension.modifyState env fun s => s.addCore keys `loopSimproc true (.inl proc)
      provablyEmpty nat,
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      inst `instNe neEmpty (← neEmptyOf `loopU) .unsafe 1000
      provablyInhabited empty,
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      inst `instDec (mkApp (mkConst ``Decidable) zeroOne)
        (mkApp2 (mkConst ``Decidable.isTrue) zeroOne (← elim `loopU zeroOne)) .unsafe 10000
      return (← decideProp? zeroOne).isSome,
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      inst `instNe neEmpty (← neEmptyOf `loopU) .unsafe 1000
      instancesInstantiate (← mkArrow empty (mkConst ``False)),
    ← withoutModifyingEnv do
      loop `loopP .partial
      inst `instP isEmptyNat (← emptyNat `loopP) .partial 1000
      provablyEmpty nat,
    ← withoutModifyingEnv do
      loop `loopP .partial
      inst `instPNe neEmpty (← neEmptyOf `loopP) .partial 1000
      provablyInhabited empty,
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      kernelAcceptsSafe (← elim `loopU (mkConst ``False)),
    ← withoutModifyingEnv do
      loop `loopU .unsafe
      withLetDecl `h isEmptyNat (← emptyNat `loopU) fun h => trustedEvidence h]
  let pempty := mkConst ``PEmpty [.succ (.param `u)]
  let good := [← provablyEmpty empty, ← provablyInhabited nat,
    (← decideProp? zeroOne) == some false,
    ← instancesInstantiate (← mkArrow nat (mkConst ``True)), ← provablyEmpty pempty,
    ← withLocalDeclD `α (mkSort Level.one) fun α =>
      withLocalDecl `i .instImplicit (mkApp (mkConst ``IsEmpty [Level.one]) α) fun _ =>
        provablyEmpty α]
  return (bad, good)

/-- info: [(true, false)] -/
#guard_msgs in
open Lean Elab Command in
#eval show CommandElabM (List (Bool × Bool)) from do
  let run (n : Name) (cmds : Array Syntax) : CommandElabM (Bool × Bool) := withoutModifyingEnv do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    for c in cmds do elabCommand c
    let errors := (← get).messages.hasErrors
    modify fun s => { s with messages := saved }
    return (errors, (← getEnv).constants.map₂.toList.any fun (c, _) => c.components.getLast? == some n)
  return [
    ← run `loopP #[← `(partial def $(mkIdent `loopP) (u : Unit) : False := $(mkIdent `loopP) u)]]

/-- info: ([false, false, false, false, false, false, false, false, false], [true]) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool × List Bool) from do
  let empty := mkConst ``Empty
  let neEmpty := mkApp (mkConst ``Nonempty [Level.one]) empty
  let emptyFalse ← mkArrow empty (mkConst ``False)
  let decl (d : Declaration) : MetaM Unit := withOptions (Elab.async.set · false) <| addDecl d
  let addEF : MetaM Unit := decl <| .thmDecl
    { name := `vEF, levelParams := [], type := emptyFalse,
      value := mkLambda `e .default empty
        (mkApp2 (mkConst ``Empty.elim [Level.zero]) (mkConst ``False) (.bvar 0)) }
  let nat := mkConst ``Nat
  let pred ← withLocalDeclD `m nat fun m => do mkLambdaFVars #[m] (← mkEq (← mkMul m m) (mkNatLit 4))
  let sub ← mkAppM ``Subtype #[pred]
  let subTrue ← mkArrow sub (mkConst ``True)
  let honest ← mkAppOptM ``Nonempty.intro #[some sub,
    some (← mkAppOptM ``Subtype.mk #[some nat, some pred, some (mkNatLit 2),
      some (← mkEqRefl (mkNatLit 4))])]
  let both : MetaM (List Bool) := do
    return [← instancesInstantiate emptyFalse, ← premisesCertified `vEF]
  let bad := (← withoutModifyingEnv do
      addEF
      withLetDecl `inst neEmpty (mkApp2 (mkConst ``sorryAx [Level.one]) neEmpty (toExpr false))
        fun _ => both) ++
    (← withoutModifyingEnv do
      addEF
      decl <| .axiomDecl { name := `vAx, levelParams := [], type := neEmpty, isUnsafe := false }
      withLetDecl `inst neEmpty (mkConst `vAx) fun _ => both) ++
    (← withoutModifyingEnv do
      addEF
      withLocalDecl `inst .instImplicit neEmpty fun _ => both) ++
    [← instancesInstantiate subTrue,
      ← instancesInstantiate (.letE `n nat (mkNatLit 0) emptyFalse false),
      ← instancesInstantiate (.mdata {} emptyFalse)]
  let good := [← withLetDecl `inst (mkApp (mkConst ``Nonempty [Level.one]) sub) honest fun _ =>
    instancesInstantiate subTrue]
  return (bad, good)

/-- `Empty → False` behind an `abbrev`. -/
abbrev HidA : Prop := Empty → False

/-- `Empty → False` behind a plain definition. -/
def HidD : Prop := Empty → False

/-- `Empty → False` behind an `@[irreducible]` definition. -/
@[irreducible] def HidI : Prop := Empty → False

/-- The first link of a chain of two definitions of `Empty → False`. -/
def HidC1 : Prop := Empty → False

/-- The second link of a chain of two definitions of `Empty → False`. -/
def HidC2 : Prop := HidC1

/-- `ℕ → True` behind a plain definition (a control of audit 134 M1: instance search instantiates
its binder). -/
def HidN : Prop := ℕ → True

/-- A statement whose binder `Empty` hides behind an `abbrev`. -/
theorem hid_abbrev : HidA := fun e => e.elim

/-- A statement whose binder `Empty` hides behind a plain definition. -/
theorem hid_def : HidD := fun e => e.elim

/-- A statement whose binder `Empty` hides behind an `@[irreducible]` definition. -/
theorem hid_irr : HidI := by unfold HidI; exact fun e => e.elim

/-- A statement whose binder `Empty` hides behind a chain of two definitions. -/
theorem hid_chain : HidC2 := fun e => e.elim

/-- A statement whose binder `Empty` hides behind a `let` of a definition. -/
theorem hid_let : let H := HidD; H := fun e => e.elim

/-- A statement whose binder `ℕ` hides behind a definition (a control of audit 134 M1). -/
theorem hid_nat : HidN := fun _ => trivial

/-- A statement with no binder (a control of audit 134 M1). -/
theorem hid_true : True := trivial

/-- info: ([false, false, false, false, false, false, false, false, false, false, false, false], [true, true, true, true]) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool × List Bool) from do
  let both (n : Name) : MetaM (List Bool) := do
    let t := (← getConstInfo n).type
    return [← withoutModifyingState (instancesInstantiate t), ← premisesCertified n]
  let decl (d : Declaration) : MetaM Unit := withOptions (Elab.async.set · false) <| addDecl d
  let prop := mkSort Level.zero
  let bad := (← [``hid_abbrev, ``hid_def, ``hid_irr, ``hid_chain, ``hid_let].mapM both).flatten ++
    (← withoutModifyingEnv do
      decl <| .axiomDecl { name := `HAx, levelParams := [], type := prop, isUnsafe := false }
      let hAx := mkConst `HAx
      decl <| .axiomDecl { name := `pAx, levelParams := [], type := hAx, isUnsafe := false }
      decl <| .thmDecl { name := `tAx, levelParams := [], type := hAx, value := mkConst `pAx }
      both `tAx)
  let good := (← [``hid_nat, ``hid_true].mapM both).flatten
  return (bad, good)

/-- A structure whose proposition `P` is `Empty → False`, by its field `h`. -/
structure PropBox where
  /-- The proposition. -/
  P : Prop
  /-- `P` is `Empty → False`. -/
  h : P = (Empty → False)

/-- `PropBox` has a value, so instance search instantiates a binder over it. -/
instance : Nonempty PropBox := ⟨⟨Empty → False, rfl⟩⟩

/-- An `opaque` proposition. -/
opaque OpaqueP : Prop

/-- `Empty → False` or `PEmpty → False` by `Bool.rec` at a bound variable. -/
theorem head_brec :
    ∀ b : Bool, Bool.rec (motive := fun _ => Prop) (Empty → False) (PEmpty → False) b
  | false => fun e => e.elim
  | true => fun e => e.elim

/-- `Empty → False` or `PEmpty → False` by a `match` on a bound variable. -/
theorem head_match : ∀ b : Bool, (match b with | true => Empty → False | false => PEmpty → False)
  | false => fun e => e.elim
  | true => fun e => e.elim

/-- `Empty → False` or `PEmpty → False` by `Bool.casesOn` at a bound variable. -/
theorem head_cases :
    ∀ b : Bool, Bool.casesOn (motive := fun _ => Prop) b (Empty → False) (PEmpty → False)
  | false => fun e => e.elim
  | true => fun e => e.elim

/-- `Empty → False` by `Nat.rec` at a bound variable. -/
theorem head_nrec :
    ∀ n : ℕ, Nat.rec (motive := fun _ => Prop) (Empty → False) (fun _ _ => Empty → False) n
  | 0 => fun e => e.elim
  | _ + 1 => fun e => e.elim

/-- `Empty → False` as the projection `s.P` of a structure variable. -/
theorem head_proj : ∀ s : PropBox, s.P := fun s => s.h ▸ fun e => e.elim

/-- An `Eq` after a binder (a control of audit 135 M1). -/
theorem head_eq : ∀ n : ℕ, n = n := fun _ => rfl

/--
info: ([false, false, false, false, false, false, false, false, false, false, false, false, false],
  [true, true, true, true, true])
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool × List Bool) from do
  let both (n : Name) : MetaM (List Bool) := do
    let t := (← getConstInfo n).type
    return [← withoutModifyingState (instancesInstantiate t), ← premisesCertified n]
  let prop := mkSort Level.zero
  let heads := [``head_brec, ``head_match, ``head_cases, ``head_nrec, ``head_proj]
  let bad := (← heads.mapM both).flatten ++
    [← withLocalDeclD `P (← mkArrow (mkConst ``Bool) prop) fun P =>
        withoutModifyingState (instancesInstantiate (mkApp P (mkConst ``Bool.true))),
      ← withoutModifyingState do instancesInstantiate (← mkFreshExprMVar (some prop)),
      ← withoutModifyingState (instancesInstantiate (mkConst ``OpaqueP))]
  let good := (← [``head_eq, ``hid_true].mapM both).flatten ++
    [← withoutModifyingState (instancesInstantiate prop)]
  return (bad, good)

end GPUCore.Tests.LintKernel
