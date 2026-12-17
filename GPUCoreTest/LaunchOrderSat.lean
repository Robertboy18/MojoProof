module

public import GPUCoreTest.ProgressModels

/-!
# The premises of `launchOrder_separates` hold together

Rule R3's certificate (GPUCore/Lint.lean `premisesCertified`) for the separation
`GPUCore.launchOrder_separates` (GPUCore/ProgressModels.lean), the companion of the denied clause
`LaunchOrderGuaranteed` (CUDA-5.9.3.1-NO-LAUNCH-ORDER): `launchOrder_separates_premises` states
the existential closure of its premises (`premiseClosure`: its binders that are no propositions,
then its premises, in order) and proves it at the toy machine of GPUCoreTest/ProgressModels.lean,
Stream.0 with the run `s0Hang` and thread `0`. A separation counts as a companion only with such
a theorem in the environment, in any module (round 115 read only the modules that
import the separation's and the current one); this module is imported by
GPUCoreTest/Release.lean, whose `#lint_release` reads GPUCore/ProgressModels.lean.
-/

@[expose] public section

namespace GPUCore.Tests.LaunchOrderSat

open GPUCore.Tests.ProgressModels

/-- **The premises of `launchOrder_separates` hold together** (one example; rule R3's
certificate): some execution space, semantics, specification, observations,
launch, execution and agent meet every premise of `launchOrder_separates`, in its order: the
launch is admitted, the execution is one of it, maximal, fair under `cudaStated O`, neither
complete nor killed, and the agent is guaranteed by launch order and is neither infinite nor done
nor blocked. The instance is Stream.0 on the toy machine, the run `s0Hang` and thread `0`, at
which `launchOrder_separates` gives the hang under `cudaStated toyObs` and the unfairness under
`launchOrder toyObs`. -/
theorem launchOrder_separates_premises :
    ∃ (S : ExecSpace.{0}) (Sem : Semantics S) (Sp : Spec S) (O : CudaObs S) (L : S.Launch)
      (X : S.Exec L) (a : S.Agent), L ∈ Sp.admits ∧ X ∈ Sem.execs L ∧
      (X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) ∧
      LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
      (¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) :=
  ⟨toy, toySem, toySpec .stream0, toyObs, Prog.stream0, Run.s0Hang, 0, rfl,
    show (Run.row .s0Hang).prog = .stream0 from rfl, by toy_decide, by toy_decide, by decide⟩

end GPUCore.Tests.LaunchOrderSat
