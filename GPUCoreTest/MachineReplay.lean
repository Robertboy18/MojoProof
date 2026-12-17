module

public import GPUCoreTest.MachineCut
public import GPUCoreTest.GeneratedMachine

/-!
# The machine's cuts are the shared theory's, and U's bound on generated runs

Audit 108 M6 made the machine's sources, cuts and reached events GPUCore/Replay.lean's at the
machine's prerequisite relation `Exec.PoKillRf` (GPUCore/Progress.lean). The bridge between the
machine's cuts (`MachineCut`) and the shared theory's (`Replay.IsCut`) is used here at two
executions each: `MachineCut.isCut`, `MachineCut.ofIsCut` and `Exec.prefix_closed_of_closed`,
at GPUCoreTest/MachineCut.lean's `wrRun` (a store and the read of it) and at
GPUCoreTest/GeneratedMachine.lean's generated spinner (`spin0` at `twoL`).

Audit 108 M5's fixtures at generated runs (here, since GeneratedMachine.lean is near the module
size limit): U's reached bound `Unconditional.card_reachedAgentEvents_le` with
`Exec.card_reachedAgentEvents_eq` at the spinner, every event of which is reached, and the raw
bound `Unconditional.card_agentEvents_le` at a killed run.

Audit 109 M4's fixtures: `MachineObs.CountsAll`, the statement of the counted steps' field before
audit 108 M5, holds of GeneratedMachine's `mobs` (every event counted) and MachineCut's
`chainObs` (`⊤` counted), and fails at `chainObs0`; under it the raw bound
`Unconditional.card_agentEvents_le_of_countsAll` asks no event to be reached, at the spinner and
at `chainRun`, none of whose events is reached.

Audit 114 M3: `machineSpace_meets_agents`, `CudaMemFair.meets_agents` with no premise, at
`natSem` and `chainSem`.
-/

@[expose] public section

namespace GPUCore.Tests.MachineReplay

open GPUCore

section Wr

open GPUCore.Tests.Machine GPUCore.Tests.MachineCut

/-- `MachineCut.isCut` at `cutW L` (every launch): `{W}` is a cut of the shared theory at
`(wrRun L).PoKillRf`, so `W` is reached (`Replay.IsCut.reached`). -/
example (L : Launch) : Replay.Reached (wrRun L).PoKillRf (0 : Fin 2) :=
  (cutW L).isCut.reached (show (0 : Fin 2) ∈ ({0} : Set (Fin 2)) from rfl)

/-- `MachineCut.ofIsCut` at `wrRun L` (every launch): the shared theory's cut that holds `R`
(`Replay.exists_isCut_of_reached`, `R` being reached), read as a machine cut, holds `W`, the
store `R` reads from (`MachineCut.mem_of_rf`). -/
example (L : Launch) : ∃ c : MachineCut (wrRun L), (1 : Fin 2) ∈ c.1.1 ∧ (0 : Fin 2) ∈ c.1.1 :=
  let ⟨_, hs, h1⟩ := Replay.exists_isCut_of_reached (Set.finite_singleton (1 : Fin 2))
    fun e _ => wrRun_reached L e
  ⟨.ofIsCut hs, h1 rfl, (MachineCut.ofIsCut hs).mem_of_rf (rf_W_R L) (h1 rfl)⟩

/-- `Exec.prefix_closed_of_closed` at the sources of an event of `wrRun L` (every launch and
event): they are closed downwards under `PoKillRf` (`Exec.sources_closed`), so under program
order and the kill. -/
example (L : Launch) (e : (wrRun L).E) : ∀ e₁ e₂, ((wrRun L).po e₁ e₂ ∨ (wrRun L).ev e₂ = .kill) →
    e₂ ∈ Replay.sources (wrRun L).PoKillRf e → e₁ ∈ Replay.sources (wrRun L).PoKillRf e :=
  Exec.prefix_closed_of_closed fun _ _ h h₂ => (wrRun L).sources_closed e h h₂

end Wr

section Generated

open GPUCore.Tests.Generated GPUCore.Tests.GeneratedMachine
open GPUCore.Tests.Handoff (twoL)

/-- `MachineCut.isCut` at the generated spinner (every bound `i`): the steps before `i`
(`toExecCut`) form a cut of the shared theory at `PoKillRf`. -/
example (i : ℕ) : Replay.IsCut (toExec .device0 twoL spin0 gen_spin0).PoKillRf
    (toExecCut gen_spin0 twoL i).1.1 :=
  (toExecCut gen_spin0 twoL i).isCut

/-- `MachineCut.ofIsCut` at the generated spinner (every bound `i`): the shared theory's cut of
the steps before `i` (`MachineCut.isCut` at `toExecCut`), read back as a machine cut, has the
same steps, by `rfl`. -/
example (i : ℕ) : (MachineCut.ofIsCut (toExecCut gen_spin0 twoL i).isCut).1.1 =
    {e | e.1 < i} :=
  rfl

/-- `Exec.prefix_closed_of_closed` at the generated spinner's cut of its steps before `i` (every
bound `i`): closed downwards under `PoKillRf` (`Replay.IsCut.closed`), it is closed under
program order and the kill. -/
example (i : ℕ) : ∀ e₁ e₂, ((toExec .device0 twoL spin0 gen_spin0).po e₁ e₂ ∨
    (toExec .device0 twoL spin0 gen_spin0).ev e₂ = .kill) →
      e₂ ∈ (toExecCut gen_spin0 twoL i).1.1 → e₁ ∈ (toExecCut gen_spin0 twoL i).1.1 :=
  Exec.prefix_closed_of_closed (toExecCut gen_spin0 twoL i).isCut.closed

/-- `Unconditional.card_reachedAgentEvents_le` and `Exec.card_reachedAgentEvents_eq` at the
spinner (every bound `n`): every event of `toExec .device0 twoL spin0` is reached
(`toExec_reached`), so its reached agent events are all its agent events, infinitely many, and no
bound `n` holds of them. -/
example (n : ℕ) :
    ¬ Unconditional (msem .device0) { spinSpec with blockingOnly := True, bound := fun _ => n } :=
  fun h => by
    have hc := h.card_reachedAgentEvents_le trivial twoL_mem_spinSpec
      trivial (X := toExec .device0 twoL spin0 gen_spin0) ⟨spin0, gen_spin0, rfl⟩
    rw [(toExec .device0 twoL spin0 gen_spin0).card_reachedAgentEvents_eq
      (toExec_reached gen_spin0 twoL)] at hc
    have : Infinite (toExec .device0 twoL spin0 gen_spin0).E :=
      (toExec_infinite_events gen_spin0 twoL).2 fun i => by simp [spin0]
    have ht : (mspace .device0).countedSteps (toExec .device0 twoL spin0 gen_spin0) = ⊤ :=
      ENat.card_eq_top_of_infinite
    exact ENat.natCast_ne_top n
      (top_le_iff.1 (ht.symm.trans_le ((toExec_card_agentEvents gen_spin0 twoL).symm.trans_le hc)))
/-- `Unconditional.card_agentEvents_le` at a killed run (one example): every event
of `spin0` cut after its first step and killed is reached (`killExec_reached`), so the raw bound
holds of it, and its step, an event of thread `0`, counts against the bound `0`. -/
example :
    ¬ Unconditional (msemK .device0) { spinSpec with blockingOnly := True, bound := fun _ => 0 } :=
  fun h => by
    have hc := h.card_agentEvents_le trivial twoL_mem_spinSpec
      trivial (X := killExec .device0 twoL spin0 1 (genBelow_of_gen gen_spin0 1))
      ⟨spin0, .inr ⟨1, genBelow_of_gen gen_spin0 1, rfl⟩⟩
      (killExec_reached _ _ _ _ (genBelow_of_gen gen_spin0 1))
    have hp : 0 < ENat.card {e // ((killExec .device0 twoL spin0 1
        (genBelow_of_gen gen_spin0 1)).ev e).agent?.isSome} :=
      (ENat.card_pos_iff_nonempty _).2 ⟨⟨some ⟨0, Nat.one_pos, by simp [spin0]⟩, by
        show (evAt .device0 spin0 0).agent?.isSome = true
        rw [agent_evAt]
        rfl⟩⟩
    exact absurd (lt_of_lt_of_le hp hc) (by simp)

/-- **`mobs` counts every agent event** (every program): its counted steps are the
number of all its events (`MachineObs.CountsAll`). -/
theorem mobs_countsAll (p : Prog) : (mobs p).CountsAll :=
  fun _ => ENat.card_le_card_of_injective Subtype.val_injective

/-- `Unconditional.card_agentEvents_le_of_countsAll` at the spinner (every bound
`n`): under `mobs`, which counts every agent event (`mobs_countsAll`), the raw bound needs no
reached event, and the spinner's infinitely many agent events exceed every bound `n`. -/
example (n : ℕ) :
    ¬ Unconditional (msem .device0) { spinSpec with blockingOnly := True, bound := fun _ => n } :=
  fun h => by
    have hc := h.card_agentEvents_le_of_countsAll trivial twoL_mem_spinSpec trivial
      (X := toExec .device0 twoL spin0 gen_spin0) ⟨spin0, gen_spin0, rfl⟩ (mobs_countsAll _)
    have : Infinite (toExec .device0 twoL spin0 gen_spin0).E :=
      (toExec_infinite_events gen_spin0 twoL).2 fun i => by simp [spin0]
    have ht : (mspace .device0).countedSteps (toExec .device0 twoL spin0 gen_spin0) = ⊤ :=
      ENat.card_eq_top_of_infinite
    exact ENat.natCast_ne_top n
      (top_le_iff.1 (ht.symm.trans_le ((toExec_card_agentEvents gen_spin0 twoL).symm.trans_le hc)))
end Generated

section Chain

open GPUCore.Tests.Machine GPUCore.Tests.MachineCut

/-- **`chainObs` counts every agent event**: it charges `⊤` steps of every
execution (`MachineObs.CountsAll`). -/
theorem chainObs_countsAll : chainObs.CountsAll := fun _ => le_top

/-- **`chainObs0` does not count every agent event**: it counts `0` steps of
`chainRun`, which has infinitely many agent events (`chain_counted_zero`), so
`Unconditional.card_agentEvents_le_of_countsAll` does not apply to it. -/
theorem not_chainObs0_countsAll : ¬ chainObs0.CountsAll := fun h => by
  obtain ⟨h0, htop, -, -⟩ := chain_counted_zero GPUCore.Tests.Handoff.twoL
  have h1 := h (chainRun GPUCore.Tests.Handoff.twoL)
  rw [h0, htop] at h1
  simp at h1

/-- `Unconditional.card_agentEvents_le_of_countsAll` at `chainObs` and `chainRun` (every launch, semantics and specification): none of `chainRun L`'s events is reached
(`chain_not_reached`), yet under `chainObs`, which counts them all (`chainObs_countsAll`), the raw
bound holds, so no specification that admits `L`, every wait blocking, with `chainRun L` among its
executions, is unconditional. -/
example (L : Launch) (Sem : Semantics (machineSpace chainSem () chainObs))
    (Sp : Spec (machineSpace chainSem () chainObs)) (h : Unconditional Sem Sp)
    (hb : Sp.blockingOnly) (hL : L ∈ Sp.admits) (hX : chainRun L ∈ Sem.execs L) : False := by
  have h1 := h.card_agentEvents_le_of_countsAll hb hL trivial hX chainObs_countsAll
  have := chain_agentEvents_infinite L
  rw [ENat.card_eq_top_of_infinite] at h1
  exact absurd h1 (by simp)

end Chain

section Started

open GPUCore.Tests.Machine GPUCore.Tests.MachineCut

/-- `machineSpace_reachedStarted` at two machine spaces, `natSem` under `natObs` and `chainSem`
under `chainObs` (R111-M1): the agent of a reached event of an execution has started in it, at
every launch, execution, event and agent. -/
example {L : Launch} (X : Exec natSem () L) (Y : Exec chainSem () L) (e : X.E) (e' : Y.E)
    (a a' : _) (hr : (machineSpace natSem () natObs).evReached (X := X) e)
    (ha : (machineSpace natSem () natObs).evAgent (X := X) e = some a)
    (hr' : (machineSpace chainSem () chainObs).evReached (X := Y) e')
    (ha' : (machineSpace chainSem () chainObs).evAgent (X := Y) e' = some a') :
    (machineSpace natSem () natObs).started X a ∧
      (machineSpace chainSem () chainObs).started Y a' :=
  ⟨machineSpace_reachedStarted _ _ _ e a hr ha, machineSpace_reachedStarted _ _ _ e' a' hr' ha'⟩

/-- `machineSpace_meets_agents` at `natSem` under `natObs` (every CUDA
observations, memory kind, launch, execution and awaited word): no `ExecSpace.ReachedStarted`
premise. -/
example (C : CudaObs (machineSpace natSem () natObs)) {k : MemKind} {L : Launch}
    {X : Exec natSem () L} {x : (machineSpace natSem () natObs).Word}
    (hx : (machineSpace natSem () natObs).awaited X x)
    (h : CudaMemFair C k ((machineSpace natSem () natObs).wordClass X x)) :
    C.crossProxy ((machineSpace natSem () natObs).wordClass X x) ∨ ∃ a b,
      (machineSpace natSem () natObs).started X a ∧ (machineSpace natSem () natObs).started X b ∧
      (machineSpace natSem () natObs).device a ∧ (machineSpace natSem () natObs).device b ∧
      ExecSpace.Exec.StoresAt (S := machineSpace natSem () natObs) X x a ∧
      ExecSpace.Exec.AwaitsAt (S := machineSpace natSem () natObs) X x b ∧
      (machineSpace natSem () natObs).sameBlock L a b :=
  machineSpace_meets_agents C hx h

/-- `machineSpace_meets_agents` at `chainSem` under `chainObs`. -/
example (C : CudaObs (machineSpace chainSem () chainObs)) {k : MemKind} {L : Launch}
    {X : Exec chainSem () L} {x : (machineSpace chainSem () chainObs).Word}
    (hx : (machineSpace chainSem () chainObs).awaited X x)
    (h : CudaMemFair C k ((machineSpace chainSem () chainObs).wordClass X x)) :
    C.crossProxy ((machineSpace chainSem () chainObs).wordClass X x) ∨ ∃ a b,
      (machineSpace chainSem () chainObs).started X a ∧
      (machineSpace chainSem () chainObs).started X b ∧
      (machineSpace chainSem () chainObs).device a ∧
      (machineSpace chainSem () chainObs).device b ∧
      ExecSpace.Exec.StoresAt (S := machineSpace chainSem () chainObs) X x a ∧
      ExecSpace.Exec.AwaitsAt (S := machineSpace chainSem () chainObs) X x b ∧
      (machineSpace chainSem () chainObs).sameBlock L a b :=
  machineSpace_meets_agents C hx h

end Started

end GPUCore.Tests.MachineReplay
