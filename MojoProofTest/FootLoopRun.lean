import MojoProof.Kernels.FootLoopRun
import MojoProofTest.FootLoopEval

/-!
# Tests of the counted loop's per-round obligations

MojoProof/Kernels/FootLoopRun.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the 2-D row loop at the literal stride 50257, the build
`off` of MojoProofTest/FootLoopJoin.lean), one kernel.

* `Kernel.loopRunOf` accepts `off` (a `#guard`), and `off_loopRunTest`: `Kernel.loopRunTest` at
  `Kernel.loopOf`'s chain `offCF.1` (the kernel decides it), the premise `ht` of
  `Kernel.safe_of_foot_loop_run`. Its premise `hR` (`Kernel.LoopRun`) has no instance here.
* `Kernel.intArgsOk` accepts `NaiveThread.argsN` at `off` (the arguments of
  MojoProofTest/FootLoopJoin.lean's run, a `#guard`), the premise `hI` of
  `Kernel.safe_of_foot_loop_run` by `Kernel.intArgsOk_sound`; a mutant: with `poison` for the
  `i32` parameter 3 it refuses.
* A mutant: the loop's exit path `(offL.h, offL.dh, offL.H) :: offL.X` has the store, so
  `Kernel.loadsOnly` refuses it.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval

namespace MojoProofTest.FootLoopRun

#guard Kernel.loopRunOf Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false

/-- `Kernel.loopRunTest` accepts `off`'s chain: one loop, a flat path in, and loads alone into the
loop and in its round (the kernel decides it). -/
theorem off_loopRunTest : Kernel.loopRunTest offCF.1 = true := by decide +kernel

#guard Kernel.intArgsOk Nightly.naiveOffNew.fn_0 NaiveThread.argsN

-- A mutant argument: `poison` for the `i32` parameter 3 is no word.
#guard !Kernel.intArgsOk Nightly.naiveOffNew.fn_0 (NaiveThread.argsN.set 3 .poison)

-- A mutant path: the exit path out of `off`'s loop stores the product, so it has more than loads.
#guard !Kernel.loadsOnly ((offL.h, offL.dh, offL.H) :: offL.X)

end MojoProofTest.FootLoopRun
