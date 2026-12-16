import MojoProof.Sem.KernelSC
import MojoProofTest.Triton

/-!
# The memory model's SC case at a corpus kernel

`MojoProof.Sem.Kernel.Sound.consistent_sc` at the Triton vector add with blocks of 128
(`MojoProofTest.Triton.vadd128_safe`, whose `vadd128_safe.safe` is `Kernel.Safe`, so
`Grid.RaceFree`, at every launch, arguments and memory whose pointers name only its own blocks
and at every choice and oracle its admission `Kernel.Admits` of the checked paths admits):

* `vadd128_model_sc`: at every such launch, arguments, memory, choice and oracle, the launch
  starts at a grid of `MojoProof.Sem.Grid.ModelSC`: at every grid it reaches whose trace has no
  pair of accesses the race check exempts, the memory model allows only the sequentially
  consistent result. The premise on exempt pairs is left to each reached grid (the kernel has no
  `atomicrmw`, but no theorem says its traces then have no update).
* `vadd128_model_sc_at`: the same at the one launch of `vadd128_admits` (one block of 128
  threads, the count 4), where the admission holds, so the statement is not vacuous.
-/

namespace MojoProofTest.MemModelGrid

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProofTest.Triton

/-- **The vector add's runs are the model's SC case** (this kernel, every launch, arguments and
memory whose pointers name only its own blocks, every admitted choice and oracle). -/
theorem vadd128_model_sc (L : Launch) (args : List Val) (m : Mem) (hm : Mem.BytesIn m.Known m)
    {ch : Nat → Nat} {ω : Nat → Nat → Nat}
    (ha : Kernel.Admits false vadd128.prog vadd128.fn_0 L args m vadd128_safe.paths ch ω) :
    ∃ g c, Grid.start vadd128.prog vadd128.fn_0 L args m ch ω = .ok (g, c) ∧
      Grid.ModelSC L c g :=
  Kernel.Sound.consistent_sc (vadd128_safe.safe L args m hm) ha

/-- **At one launch**: one block of 128 threads, the arguments `vadd128_args` (the count 4), the
memory `vadd128_mem`, the choice `Kernel.SepChoice` and the oracle 0. -/
theorem vadd128_model_sc_at :
    ∃ g c, Grid.start vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args vadd128_mem
      Kernel.SepChoice (fun _ _ => 0) = .ok (g, c) ∧ Grid.ModelSC (launch2 1 1 128 1) c g :=
  vadd128_model_sc _ _ _ (Witness.mem_bytesIn _ _) vadd128_admits

end MojoProofTest.MemModelGrid
