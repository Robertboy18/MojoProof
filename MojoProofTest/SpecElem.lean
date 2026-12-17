import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.FootFams
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Vsub
import MojoProofTest.PreDec
import MojoProofTest.SafeRoute
import MojoProofTest.SweepSafe

/-!
# Tests of the elementwise family spec against TorchLean (MojoProof/Kernels/SpecElem.lean)

At one block of 4 threads on 4 `float32` cells (source `a` the bits 0 to 3, source `b` four
`1.0`s, the output zeros; the inputs read-only), at the separating choice and the oracle 0:

* `vaddElem`, `vsubElem`, `vmulElem`: vector_addition, vector_subtraction and
  vector_multiply are sound for `Spec.map2` at FloatLib's `+`, `-` and `*` of the words
  (`Spec.lift2 (Val.float? .float) (Val.ofFloat .float)`) of the source cells at the launch's
  memory, by `Kernel.sound_at_runSpec` with the run's spec decided by the kernel;
* `vaddTorch`, `vsubTorch`, `vmulTorch`: the same restated against TorchLean, each a one-line
  use of `Kernel.Sound.zipWith`: whenever the sources hold `x` and `y` at the launch's memory,
  the output the run ends with holds TorchLean's `x + y`, `x - y` (the tensors' `Add` and
  `Sub`) and `Tensor.zipWith (· * ·) x y`;
* `vaddInput`: the premise is met at the launch's memory (`Spec.holds_exists`).

Each is a test at one launch, not a family theorem. The modules of the kernels' earlier safety
theorems are imported (MojoProof/Kernels/FootFams.lean, MojoProofTest/SweepSafe.lean,
MojoProofTest/SafeRoute.lean), so the `mojo_safe` commands here reuse their footprints, families
and tables instead of proving them again.
-/

namespace MojoProofTest.SpecElem

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange MojoProofTest.PreDec

/-- The memory of the tests: source `a` the `float32` bits 0 to 3, source `b` four `1.0`s
(bits `0x3f800000`), the output four zeros; the inputs read-only. -/
def elemMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, List.range 4), (4, List.replicate 4 1065353216), (4, List.replicate 4 0)]
    [true, true, false]

mojo_safe vaddE := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 1 1 4 1) (wargs 4) elemMem
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

mojo_safe vsubE := Kernels.vsub.prog Kernels.vsub.fn_0
  at (launch2 1 1 4 1) (wargs 4) elemMem
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

mojo_safe vmulE := Kernels.vmul.prog Kernels.vmul.fn_0
  at (launch2 1 1 4 1) (wargs 4) elemMem
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

set_option maxHeartbeats 0 in
/-- `vector_addition` stores FloatLib's `+` of the source words at each of the 4 cells. -/
theorem vaddElem : Kernel.Sound Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 1 1 4 1) (wargs 4)
    elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.map2 Kernels.vadd.prog.layout (.fp .float) 1 2 3 4 4
      (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) elemMem.blocks bs = true) :=
  Kernel.sound_at_runSpec vaddE.safe_at 512 4 _ (by decide +kernel)

set_option maxHeartbeats 0 in
/-- `vector_subtraction` stores FloatLib's `-` of the source words at each of the 4 cells. -/
theorem vsubElem : Kernel.Sound Kernels.vsub.prog Kernels.vsub.fn_0 (launch2 1 1 4 1) (wargs 4)
    elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.map2 Kernels.vsub.prog.layout (.fp .float) 1 2 3 4 4
      (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· - ·)) elemMem.blocks bs = true) :=
  Kernel.sound_at_runSpec vsubE.safe_at 512 4 _ (by decide +kernel)

set_option maxHeartbeats 0 in
/-- `vector_multiply` stores FloatLib's `*` of the source words at each of the 4 cells. -/
theorem vmulElem : Kernel.Sound Kernels.vmul.prog Kernels.vmul.fn_0 (launch2 1 1 4 1) (wargs 4)
    elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks)
    (fun bs => Spec.map2 Kernels.vmul.prog.layout (.fp .float) 1 2 3 4 4
      (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· * ·)) elemMem.blocks bs = true) :=
  Kernel.sound_at_runSpec vmulE.safe_at 512 4 _ (by decide +kernel)

/-- `vector_addition` at this launch is sound for TorchLean's `x + y` of the `float32` tensors
its sources hold. -/
theorem vaddTorch : Kernel.Sound Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 1 1 4 1)
    (wargs 4) elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0)
    (fun m => some m.blocks) (fun bs => ∀ x y : Tensor (Model FloatTy.float.fmt) [4],
      Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 4 x elemMem.blocks →
      Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 4 y elemMem.blocks →
      Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 4 (x + y) bs) :=
  vaddElem.zipWith _ _ _ _ (Val.float?_ofFloat _)

/-- `vector_subtraction` at this launch is sound for TorchLean's `x - y`. -/
theorem vsubTorch : Kernel.Sound Kernels.vsub.prog Kernels.vsub.fn_0 (launch2 1 1 4 1)
    (wargs 4) elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0)
    (fun m => some m.blocks) (fun bs => ∀ x y : Tensor (Model FloatTy.float.fmt) [4],
      Spec.Holds Kernels.vsub.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 4 x elemMem.blocks →
      Spec.Holds Kernels.vsub.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 4 y elemMem.blocks →
      Spec.Holds Kernels.vsub.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 4 (x - y) bs) :=
  vsubElem.zipWith _ _ _ _ (Val.float?_ofFloat _)

/-- `vector_multiply` at this launch is sound for TorchLean's `Tensor.zipWith (· * ·) x y`. -/
theorem vmulTorch : Kernel.Sound Kernels.vmul.prog Kernels.vmul.fn_0 (launch2 1 1 4 1)
    (wargs 4) elemMem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0)
    (fun m => some m.blocks) (fun bs => ∀ x y : Tensor (Model FloatTy.float.fmt) [4],
      Spec.Holds Kernels.vmul.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 4 x elemMem.blocks →
      Spec.Holds Kernels.vmul.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 4 y elemMem.blocks →
      Spec.Holds Kernels.vmul.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 4
        (Tensor.zipWith (· * ·) x y) bs) :=
  vmulElem.zipWith _ _ _ _ (Val.float?_ofFloat _)

/-- The premise of `vaddTorch` is met at the launch's memory: source `a` holds a `float32`
tensor of 4 entries (`Spec.holds_exists`, the cells decoded by the kernel). -/
theorem vaddInput : ∃ x : Tensor (Model FloatTy.float.fmt) [4],
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4 4 x elemMem.blocks :=
  Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)

/-- info: 'MojoProofTest.SpecElem.vaddTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vaddTorch

end MojoProofTest.SpecElem
