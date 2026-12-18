import MojoProof.Kernels.FootLoopOut
import MojoProofTest.FootLoopEval

/-!
# Tests of the floats of a counted loop's path in, and an integer cast to a float

MojoProof/Kernels/FootLoopOut.lean and `Kernel.floatAt`'s `sitofp` reading at one kernel, the
naive matrix product with a compute_fn epilogue (`cfn`, the kernel
matmul_kernel_naive_compute_fn_float32_float32_float32_True_16_275f9962 of tests/sweep):
before its loop it computes `%40 = sitofp i64 %39 to float` (`%39` an index word), and after the
loop it stores `fadd contract float %48, %40`, the header's accumulator `phi` `%48` (register 52)
plus that float. One example, not a count over kernels.

* `cfn_loopAccs`: `Kernel.loopAccs` keeps register 40 (the float the path into the loop
  computes, read through the `sitofp` of a word) and register 52 (the accumulator).
* `cfn_sitofp`: at the header after the path in, `Kernel.floatAt` reads register 40 as a `float`
  with the float casts flag, and refuses it without (`Kernel.floatR`: no cast read).
* `cfnX_store`: with both floats as the floats of the path's start, `Kernel.pathStoresAt`
  accepts the path out after the header; with the accumulator alone it is refused.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval

namespace MojoProofTest.FootLoopCast

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/\
  test_gemv2_matmul_kernel_naive_compute_fn_float32_float32_float32_True_16_2_67fc529785c3c306.nvptx.ll" as cfn

/-- `cfn`'s loop is read by `Kernel.loopOf` (the kernel decides it). -/
theorem cfn_ok : (Kernel.loopOf cfn.prog cfn.fn_0 true).isOk = true := by decide +kernel

/-- `cfn`'s chain and counted loop (`Kernel.loopOf`). -/
def cfnCF : LoopChain × Kernel.FootLoop :=
  okVal (Kernel.loopOf cfn.prog cfn.fn_0 true) (ok_of_isOk cfn_ok)

/-- `cfn`'s chain has one loop (the kernel decides it). -/
theorem cfn_one : cfnCF.1.loops.length = 1 := by decide +kernel

/-- `cfn`'s one loop. -/
def cfnL : LoopSeg := cfnCF.1.loops.head (by intro e; have h := cfn_one; rw [e] at h; cases h)

/-- The fuel the reader reads `cfn` at: the chain's path in and the round's blocks, and 40. -/
def fuelC : Nat := cfnCF.1.E.length + cfnL.B.length + 40

/-- The word reader at `cfn`'s scalars (`Kernel.wordR` at `Kernel.defArgs`). -/
def wrC : Nat → List Summary → SVal → Option Nat :=
  Kernel.wordR cfn.prog cfn.fn_0 fuelC (Kernel.defArgs cfn.fn_0)

/-- The floats the header carries: register 40, computed before the loop, and the accumulator,
register 52. -/
theorem cfn_loopAccs :
    Kernel.loopAccs cfn.fn_0 fuelC wrC cfnCF.1 cfnL = some [(40, .float), (52, .float)] := by
  decide +kernel

/-- The block summaries of the path into the loop on its edges, followed by a copy of the header
(`Kernel.accsAt`'s context), the latest first. -/
def inC : List Summary :=
  ((Kernel.edges cfn.fn_0 (((cfnCF.1.l, cfnCF.1.ds, cfnCF.1.S) :: cfnCF.1.E) ++
    [(cfnL.h, [], Kernel.retSum)])).map (·.2.2)).reverse

/-- **The `sitofp` read**: at the header after the path in, register 40 is a `float` to
`Kernel.floatAt` with the float casts flag, and not to `Kernel.floatR`, which reads no cast. -/
theorem cfn_sitofp :
    Kernel.floatAt cfn.fn_0 fuelC wrC true [] 8 inC .float (.reg 40) = true ∧
      Kernel.floatR cfn.fn_0 fuelC wrC 8 inC .float (.reg 40) = false := by
  decide +kernel

/-- **The stored value accepted**: with registers 40 and 52 floats of the path's start,
`Kernel.pathStoresAt` accepts the path out after the header; with register 52 alone it does
not. -/
theorem cfnX_store :
    Kernel.pathStoresAt cfn.prog cfn.fn_0 fuelC (Kernel.defArgs cfn.fn_0) true
        [(40, .float), (52, .float)] [cfnL.H] cfnL.X = true ∧
      Kernel.pathStoresAt cfn.prog cfn.fn_0 fuelC (Kernel.defArgs cfn.fn_0) true
        [(52, .float)] [cfnL.H] cfnL.X = false := by
  decide +kernel

end MojoProofTest.FootLoopCast
