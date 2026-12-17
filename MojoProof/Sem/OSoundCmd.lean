import MojoProof.Sem.ObjSound
import MojoProof.Sem.ScCmd

/-!
# `model_osound`: a kernel theorem restated over the grid with its objects, generated

`model_osound n₁ n₂ …` adds, for each theorem `nᵢ` whose statement is, under any binders, a
kernel theorem (`MojoProof.Sem.Kernel.Sound`, or a definition that unfolds to one, such as
`Kernel.Safe`), or a kernel theorem at the core machine `sig` (`MojoProof.Core.Kernel.Sound sig`),
the theorem `nᵢ.osound`: under the same binders, `Kernel.OSound` (MojoProof/Sem/ObjSound.lean)
of the same program, kernel, launch, arguments, memory, admission, observation and relation (at
`sig`: the admission at the pair of the choice and the oracle, the observation of the memory's
blocks). Its proof is `Kernel.Sound.osound` at `nᵢ` (at `sig`: `Kernel.Sound.osound_sig`), with
`Program.noObj` of the program by `rfl` (the kernel evaluates it). Each covers exactly what its
theorem covers.

The command refuses, adding nothing, a name whose statement is no kernel theorem, and a program
with an object operation (`Program.noObj` evaluates to `false`).
-/

namespace MojoProof.Sem

open Lean Elab Command Meta MojoProof.LLVM

/-- **A kernel sound at the core machine `sig`, of a program without object operations, is
sound over `OGrid`**, for every program with `Program.noObj`, kernel, launch, arguments, memory,
admission of pairs of an address choice and an oracle family, observation of the blocks and
relation: `Kernel.Sound.of_sig` at the observation of a memory's blocks, then
`Kernel.Sound.osound`. -/
theorem Kernel.Sound.osound_sig {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) × (Nat → Nat → Nat) → Prop}
    {obs : (Nat → Option Block) → Option β} {R : β → Prop}
    (h : MojoProof.Core.Kernel.Sound sig (prog, fn) L args m adm obs R)
    (hP : prog.noObj = true) :
    Kernel.OSound prog fn L args m (fun ch ω => adm (ch, ω)) (fun x => obs x.blocks) R :=
  (Kernel.Sound.of_sig (obs := fun x : Mem => obs x.blocks) (fun _ _ e => congrArg obs e) h).osound
    hP

/-- `model_osound n₁ n₂ …`: for each kernel theorem `nᵢ`, the theorem `nᵢ.osound`, its statement
over `OGrid` (`Kernel.OSound`) under the same binders (the module docstring). -/
syntax (name := modelOSound) "model_osound " ident+ : command

/-- Elaborates `model_osound`: each restatement is added by the kernel's check of its proof. -/
@[command_elab modelOSound] def elabModelOSound : CommandElab := fun stx => do
  for id in stx[1].getArgs do
    let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
    let info ← getConstInfo n
    let us := info.levelParams.map mkLevelParam
    let (ty, pf) ← liftTermElabM <| forallTelescope info.type fun xs body => do
      let some s ← soundOf body
        | throwError "model_osound: the statement of {n} is no kernel theorem (Kernel.Sound)"
      let a := s.getAppArgs
      let hP := mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Bool) (mkConst ``Bool.true)
      let pf ← if s.isAppOf ``Kernel.Sound then
          pure <| mkAppN (mkConst ``Kernel.Sound.osound) (a ++ #[mkAppN (mkConst n us) xs, hP])
        else do
          let P := a[2]!
          unless P.isAppOfArity ``Prod.mk 4 do
            throwError "model_osound: the program of {n} is no pair of a program and a kernel"
          pure <| mkAppN (mkConst ``Kernel.Sound.osound_sig)
            #[a[1]!, P.getArg! 2, P.getArg! 3, a[3]!, a[4]!, a[5]!, a[6]!, a[7]!, a[8]!,
              mkAppN (mkConst n us) xs, hP]
      let goal ← Core.betaReduce (← inferType pf)
      pure (← mkForallFVars xs goal, ← mkLambdaFVars xs pf)
    let name := n ++ `osound
    try
      liftCoreM <| addDecl <| .thmDecl
        { name, levelParams := info.levelParams, type := ty, value := pf }
    catch e =>
      throwError "model_osound: {n}'s program has an object operation (Program.noObj), or the \
        restatement does not check: {e.toMessageData}"
    addDocStringCore name s!"**`{n}` over the grid with its objects**: under `{n}`'s binders and \
      premises, the same kernel statement over `OGrid.Step` at every choice of the elected lane \
      (`Kernel.OSound`, by `Kernel.Sound.osound`; the program has no object operation). It covers \
      exactly what `{n}` covers."
    addDeclarationRangesFromSyntax name id

end MojoProof.Sem
