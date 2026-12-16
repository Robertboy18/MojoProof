import MojoProof.Sem.NoRmw
import MojoProof.Sym.SigKernel

/-!
# `model_sc`: a kernel theorem's memory model corollary, generated

`model_sc n₁ n₂ …` adds, for each theorem `nᵢ` whose statement is, under any binders, a kernel
theorem (`MojoProof.Sem.Kernel.Sound`, or a definition that unfolds to one, such as
`Kernel.Safe`), or a kernel theorem at the core machine `sig` (`MojoProof.Core.Kernel.Sound sig`),
the theorem `nᵢ.sc`: under the same binders, `Kernel.ModelSC` of the same program,
kernel, launch, arguments, memory and admission. Its proof is `Kernel.Sound.sc` at `nᵢ` (at `sig`: `Kernel.Sound.sc_sig`, whose
admission is the core's at the pair of the choice and the oracle), with
`Program.noRmw` of the program by `rfl` (the kernel evaluates it): at every admitted choice and
oracle, every result the memory model allows at every grid the launch reaches is the sequentially
consistent one. Each corollary covers exactly what its theorem covers.

The command refuses, adding nothing, a name whose statement is no kernel theorem, and a program
with an `atomicrmw` statement (`Program.noRmw` evaluates to `false`): for that program the
exempt-pair premise stays (`MojoProof.Sem.Kernel.Sound.consistent_sc`).
-/

namespace MojoProof.Sem

open Lean Elab Command Meta MojoProof.LLVM

/-- **A kernel sound at the core machine `sig`, of a program without `atomicrmw`, runs in the
model's SC case** (`Kernel.ModelSC`), for every program `prog` with `Program.noRmw`, kernel `fn`,
launch `L`, arguments `args`, memory `m`, admission `adm` of pairs of an address choice and an
oracle family, observation `obs` of the blocks and relation `R`: `Kernel.Sound.of_sig` at the
observation of a memory's blocks, then `Kernel.Sound.sc`. -/
theorem Kernel.Sound.sc_sig {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) × (Nat → Nat → Nat) → Prop}
    {obs : (Nat → Option Block) → Option β} {R : β → Prop}
    (h : MojoProof.Core.Kernel.Sound sig (prog, fn) L args m adm obs R) (hP : prog.noRmw = true) :
    Kernel.ModelSC prog fn L args m (fun ch ω => adm (ch, ω)) :=
  (Kernel.Sound.of_sig (obs := fun x : Mem => obs x.blocks) (fun _ _ e => congrArg obs e) h).sc hP

/-- `model_sc n₁ n₂ …`: for each kernel theorem `nᵢ`, the theorem `nᵢ.sc`, its memory model
corollary `Kernel.ModelSC` under the same binders, by `Kernel.Sound.sc` (the module docstring). -/
syntax (name := modelSc) "model_sc " ident+ : command

/-- The statement `e` unfolded until its head is `Kernel.Sound` or `MojoProof.Core.Kernel.Sound` with
its nine arguments. -/
partial def soundOf (e : Expr) : MetaM (Option Expr) := do
  let e ← whnfR e
  if e.isAppOfArity ``Kernel.Sound 9 || e.isAppOfArity ``MojoProof.Core.Kernel.Sound 9 then
    return some e
  match ← unfoldDefinition? e with
  | some e' => soundOf e'
  | none => return none

/-- Elaborates `model_sc`: each corollary is added by the kernel's check of its proof. -/
@[command_elab modelSc] def elabModelSc : CommandElab := fun stx => do
  for id in stx[1].getArgs do
    let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
    let info ← getConstInfo n
    let us := info.levelParams.map mkLevelParam
    let (ty, pf) ← liftTermElabM <| forallTelescope info.type fun xs body => do
      let some s ← soundOf body
        | throwError "model_sc: the statement of {n} is no kernel theorem (Kernel.Sound)"
      let a := s.getAppArgs
      let hP := mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Bool) (mkConst ``Bool.true)
      let pf ← if s.isAppOf ``Kernel.Sound then
          pure <| mkAppN (mkConst ``Kernel.Sound.sc) (a ++ #[mkAppN (mkConst n us) xs, hP])
        else do
          let P := a[2]!
          unless P.isAppOfArity ``Prod.mk 4 do
            throwError "model_sc: the program of {n} is no pair of a program and a kernel"
          pure <| mkAppN (mkConst ``Kernel.Sound.sc_sig)
            #[a[1]!, P.getArg! 2, P.getArg! 3, a[3]!, a[4]!, a[5]!, a[6]!, a[7]!, a[8]!,
              mkAppN (mkConst n us) xs, hP]
      let goal ← Core.betaReduce (← inferType pf)
      pure (← mkForallFVars xs goal, ← mkLambdaFVars xs pf)
    let name := n ++ `sc
    try
      liftCoreM <| addDecl <| .thmDecl
        { name, levelParams := info.levelParams, type := ty, value := pf }
    catch e =>
      throwError "model_sc: {n}'s program has an atomicrmw statement (Program.noRmw), or the \
        corollary does not check: {e.toMessageData}"
    addDocStringCore name s!"**The memory model's SC case of `{n}`**: under `{n}`'s binders and \
      premises, at every address choice and oracle its admission admits, every result the memory \
      model allows at every grid the launch reaches is the sequentially consistent one \
      (`Kernel.ModelSC`, by `Kernel.Sound.sc`; the program has no `atomicrmw`). It covers \
      exactly what `{n}` covers."
    addDeclarationRangesFromSyntax name id

end MojoProof.Sem
