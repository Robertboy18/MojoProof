import MojoProofTest.NaiveKernel
import MojoProofTest.NaiveWalk

/-!
# The naive matmul kernel's theorem on a separated memory, with the address check

The naive matmul kernel `naive` (MojoProofTest/SymPhi.lean) at MojoProofTest/NaiveWalk.lean's
launch `launch2 1 1 2 3` (one block of 2 × 3 threads, thread 0 in bounds), arguments
`Mat.args z 1 2 3 1 1 4` (`m = n = 1`, `K = 4`) and memory `memW` (`Mat.mem` of the `1 × 768`
rows `xW` and `yW` with block `i + 1` at `4 (2 ^ 32 + 120000 i)` in both spaces), at the
separating address choice `Kernel.SepChoice` and the oracle `ω₀`.

* `naive_sep`: the launch is valid, and some complete run of `naive` there is observed with
  blocks `Bk` that meet `Elem.Out` of the naive bytes (`NaiveKernel.correct` at `preW`, then
  `Kernel.Sound.exists_obs`) and pass the address check (`Kernel.Apart` at the program's pointer
  widths: `Kernel.Sound.obs` at `naiveW.apart`, the walks through `naiveT.table` of fuel 18). A
  theorem with no binder and no premise, for this launch, memory, choice and oracle only.
-/

namespace MojoProofTest.NaiveWalkSep

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymPhi
  MojoProofTest.NaiveThread MojoProofTest.NaiveSpec MojoProofTest.NaiveSound
  MojoProofTest.NaiveWalk MojoProofTest.Precond MojoProofTest.Kernel

/-- **The naive matmul kernel's theorem at a run whose blocks pass the address check**: the launch
`launch2 1 1 2 3` is valid (`launch2_valid`), and some complete run of `naive` on it at the
arguments `Mat.args z 1 2 3 1 1 4`, the memory `NaiveWalk.memW`, the separating choice and the
oracle 0 is observed with blocks `Bk` that meet `Elem.Out` of the naive bytes at `K = 4`
(`NaiveKernel.correct` at `preW`, `Kernel.Sound.exists_obs`) and are `Kernel.Apart` at the
program's pointer widths (`Kernel.Sound.obs` at `naiveW.apart`). For this launch, memory, choice
and oracle only. -/
theorem naive_sep : (launch2 1 1 2 3).Valid ∧
    ∃ Bk, Kernel.Obs naive.prog naive.fn_0 (launch2 1 1 2 3) (Mat.args z 1 2 3 1 1 4)
      NaiveWalk.memW (fun m => some m.blocks) Kernel.SepChoice ω₀ Bk ∧
      Elem.Out NaiveWalk.memW 1 (cell (launch2 1 1 2 3)) (bytes ω₀ (launch2 1 1 2 3) 4 xW yW)
        (volume (launch2 1 1 2 3).grid * volume (launch2 1 1 2 3).block) Bk ∧
      Kernel.Apart (fun a => (naive.prog.layout.ptr a).1) Bk :=
  ⟨launch2_valid (by decide),
    ((NaiveKernel.correct (launch2_valid (by decide)) ⟨rfl, rfl⟩ preW).exists_obs
      (ch := Kernel.SepChoice) (ω := ω₀) rfl).imp fun _ h =>
    ⟨h.1, h.2, MojoProof.Sym.Kernel.Sound.obs naiveW.apart ⟨rfl, rfl⟩ h.1⟩⟩

end MojoProofTest.NaiveWalkSep
