import MojoProof.Bridge.AMD
import MojoProofTest.ElemSep

/-!
# The PTX bridge at `vector_addition`, and the event map on one small trace

* `vadd_ptx95`: for every valid launch whose grid and block have side 1 in `y` and `z`, alignment
  that 4 divides, caller's memory of `Map2.Pre`, address choice and oracle, the start of
  `vector_addition` succeeds and every grid reachable from it maps (`Bridge.ofGrid`) to an
  interleaving whose candidate execution GPUCore's T-SC theorem for `PTX95` allows at every
  option. It is `Bridge.kernel_allowed` at `Kernels.vadd.correct`; it covers this one kernel at
  every launch and input that meet `vadd.correct`'s premises.
* `vadd_consistent`: at the same premises, every execution of `vector_addition`'s PTX program
  (`Bridge.kernelProg` at `vadd.correct`'s admission, the oracle `ω`) satisfies `PTX95`'s clauses
  (`Bridge.kernel_consistent`).
* `vadd_amd`: every execution of that PTX program satisfies the clauses of GPUCore's `AMD`
  (`Bridge.kernel_amd`; no premise, MojoProof/Bridge/AMD.lean says why that is weak).
* `sepRun_allowed`: the instance at `L23` and `memS` (MojoProofTest/ElemSep.lean), at the
  separating choice and `ω₀`.
* `ofTrace_n`: the event map on a trace of an access by thread 0, a barrier of block 0 and an
  access by thread 1, at 2 threads a block, has 6 events (an access, 2 arrives, 2 waits, an
  access), by evaluation: the map is not empty on a trace with events.
-/

namespace MojoProofTest.BridgePTX

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel
open MojoProofTest.ElemSep FloatLib.Floats.Formats.BinaryInterchange

/-- **`vector_addition`'s runs are allowed by `tsc_ptx95`**, at every launch and input that meet
`Kernels.vadd.correct`'s premises, every address choice `ch` and the oracle `ω`
(`Bridge.kernel_allowed` at `vadd.correct`). -/
theorem vadd_ptx95 {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ g, Relation.ReflTransGen (Grid.Step L c) g₀ g →
        ∀ o, (Bridge.ofGrid L g).toCand.Allowed o :=
  (Bridge.kernel_allowed (Kernels.vadd.correct hL hg hb hal hP) rfl).imp fun _ =>
    .imp fun _ h => ⟨h.1, fun g hg => (h.2 g hg).1⟩

/-- **`vector_addition`'s PTX program is consistent under `PTX95`**, at every launch and input that
meet `Kernels.vadd.correct`'s premises, every observations, option, GPUCore launch and execution
(`Bridge.kernel_consistent` at `vadd.correct`). -/
theorem vadd_consistent {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {o : GPUCore.PTXOptions} {K : GPUCore.Launch}
    (X : (GPUCore.PTX.ptxSpace (Bridge.kernelProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω)) O).Exec K) :
    (GPUCore.PTX95 _ O o).Consistent X :=
  Bridge.kernel_consistent (Kernels.vadd.correct hL hg hb hal hP) X

/-- **`vector_addition`'s PTX program is consistent under `AMD`**, at every launch, arguments,
memory, oracle, observations, GPUCore launch and execution (`Bridge.kernel_amd`). -/
theorem vadd_amd {L : Launch} {xa xb xo xn : Nat} {m : Mem} {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {K : GPUCore.Launch}
    (X : (GPUCore.PTX.ptxSpace (Bridge.kernelProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω)) O).Exec K) :
    (GPUCore.AMD _ O).Consistent X :=
  Bridge.kernel_amd X

/-- **The instance at `L23` and `memS`**: under the separating choice and `ω₀`, the start of
`vector_addition` on `L23` at `memS` with count 5 succeeds and every reachable grid maps to an
interleaving `tsc_ptx95` allows (`vadd_ptx95` at `valid23` and `preS`). For this launch, memory,
choice and oracle only. -/
theorem sepRun_allowed :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23
        (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memS Kernel.SepChoice ω₀ = .ok (g₀, c) ∧
      ∀ g, Relation.ReflTransGen (Grid.Step L23 c) g₀ g →
        ∀ o, (Bridge.ofGrid L23 g).toCand.Allowed o :=
  vadd_ptx95 valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preS _

/-- A 4-byte write by thread `t` of block `t / 2` at block 1, offset `4 t`. -/
def wr (t : Nat) : Access := ⟨⟨t, t / 2⟩, ⟨1, 4 * t⟩, 4, true, none, false⟩

/-- **The event map on a small trace has 6 events**: thread 0's write, block 0's barrier at 2
threads a block (2 arrives, 2 waits) and thread 1's write, by evaluation. -/
theorem ofTrace_n : (Bridge.ofTrace 2 [.access (wr 0), .barrier 0, .access (wr 1)]).n = 6 := by
  decide

end MojoProofTest.BridgePTX
