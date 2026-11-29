import MojoProofTest.Kernel

/-!
# The elementwise kernels' theorems have an observation at every choice, at one launch each

`Kernel.Sound.exists_obs` (MojoProof/Sem/Spec.lean) at the kernel theorems of
`vector_addition`, vector_multiply and vector_subtraction with every premise discharged
(`correct23`, `correctV23`, `correctS23`, MojoProofTest/Kernel.lean): on 2 blocks of 3 threads
(`L23`) with count 5 and the memories `mem5` and `memV`, for every oracle family and address
choice, some complete run (`Kernel.Obs`) observes blocks that meet the theorem's `Elem.Out`
(`vadd_obs`, `vmul_obs`, `vsub_obs`), each from its kernel theorem (`Kernels.vadd.correct`,
`Kernels.vmul.correct`, `Kernels.vsub.correct`). One result per kernel: the three kernel theorems
are three statements (their programs, memories and byte functions differ), and a theorem over the
three would be `Kernel.Sound.exists_obs` itself. The `example` after each general result is its
earlier anonymous form, from it.

The theorems at `L23`, the address choice 0 everywhere and the oracle family 0 (`vadd_obs23`,
`vmul_obs23`, `vsub_obs23`) are the earlier witnesses, under their earlier names: `mem5`'s and
`memV`'s 20-byte blocks from 16, 32 and 48 overlap in space 1, and a run keeps them, so no run at
these memories passes the address check, and they witness nothing with it (the witness table's
rows of these three have check `-`, which gets no credit, and no level). The
witnesses with the check are MojoProofTest/ElemSep.lean's. They cover these launches and memories
only.
-/

namespace MojoProofTest.ElemObs

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel

/-- **`correct23` has an observation at every choice**: for every oracle family `ω` and address
choice `ch`, some complete run of `vector_addition` on `L23` at `mem5` (`Kernel.Obs`) observes
blocks `Bk` that meet `Elem.Out` of `Kernels.vadd.bytes` at `ω`, `x5`, `y5` and 5, at the 6
threads (`Kernel.Sound.exists_obs` at `correct23 ω`). For this program, launch and memory only. -/
theorem vadd_obs (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vadd.bytes ω x5 y5 5) 6 Bk :=
  (correct23 ω).exists_obs rfl

-- the general result's anonymous `example` of c8bcf75, from `vadd_obs`
example (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vadd.bytes ω x5 y5 5) 6 Bk :=
  vadd_obs ω ch

/-- **`correct23` has an observation**: `L23` is valid, and some complete run of
`vector_addition` on `L23` at `mem5` under the address choice 0 and the oracle family 0
(`Kernel.Obs`) observes blocks `Bk` that meet `Elem.Out` of `Kernels.vadd.bytes` at that family,
`x5`, `y5` and 5, at the 6 threads (`vadd_obs` at them). For this program, launch, memory and choice
only. `mem5`'s blocks overlap in space 1 and a run keeps them, so no run here passes the address
check: a witness without the check, of no credit (its rows of the witness table have check `-` and
no level). -/
theorem vadd_obs23 : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) (fun _ => 0)
      (fun _ _ => 0) Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vadd.bytes (fun _ _ => 0) x5 y5 5) 6 Bk :=
  ⟨valid23, vadd_obs _ _⟩

/-- **`correctV23` has an observation at every choice**: for every oracle family `ω` and address
choice `ch`, some complete run of vector_multiply on `L23` at `memV` observes blocks `Bk` that
meet `Elem.Out` of `Kernels.vmul.bytes` at `ω`, `x5`, `x5` and 5 (`Kernel.Sound.exists_obs` at
`correctV23 ω`). For this program, launch and memory only. -/
theorem vmul_obs (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vmul.prog Kernels.vmul.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memV (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out memV 3 (fun i => 4 * i) (Kernels.vmul.bytes ω x5 x5 5) 6 Bk :=
  (correctV23 ω).exists_obs rfl

-- the general result's anonymous `example` of c8bcf75, from `vmul_obs`
example (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vmul.prog Kernels.vmul.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memV (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out memV 3 (fun i => 4 * i) (Kernels.vmul.bytes ω x5 x5 5) 6 Bk :=
  vmul_obs ω ch

/-- **`correctV23` has an observation**: `L23` is valid, and some complete run of
`vector_multiply` on `L23` at `memV` under the address choice 0 and the oracle family 0
(`Kernel.Obs`) observes blocks `Bk` that meet `Elem.Out` of `Kernels.vmul.bytes` at that family,
`x5`, `x5` and 5, at the 6 threads (`vmul_obs` at them). For this program, launch, memory and choice
only. `memV`'s blocks overlap in space 1 and a run keeps them, so no run here passes the address
check: a witness without the check, of no credit (its rows of the witness table have check `-` and
no level). -/
theorem vmul_obs23 : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vmul.prog Kernels.vmul.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memV (fun m => some m.blocks) (fun _ => 0)
      (fun _ _ => 0) Bk ∧
      Elem.Out memV 3 (fun i => 4 * i) (Kernels.vmul.bytes (fun _ _ => 0) x5 x5 5) 6 Bk :=
  ⟨valid23, vmul_obs _ _⟩

/-- **`correctS23` has an observation at every choice**: for every oracle family `ω` and address
choice `ch`, some complete run of vector_subtraction on `L23` at `mem5` observes blocks `Bk` that
meet `Elem.Out` of `Kernels.vsub.bytes` at `ω`, `x5`, `y5` and 5 (`Kernel.Sound.exists_obs` at
`correctS23 ω`). For this program, launch and memory only. -/
theorem vsub_obs (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vsub.prog Kernels.vsub.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vsub.bytes ω x5 y5 5) 6 Bk :=
  (correctS23 ω).exists_obs rfl

-- the general result's anonymous `example` of c8bcf75, from `vsub_obs`
example (ω : Nat → Nat → Nat) (ch : Nat → Nat) :
    ∃ Bk, Kernel.Obs Kernels.vsub.prog Kernels.vsub.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) ch ω Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vsub.bytes ω x5 y5 5) 6 Bk :=
  vsub_obs ω ch

/-- **`correctS23` has an observation**: `L23` is valid, and some complete run of
`vector_subtraction` on `L23` at `mem5` under the address choice 0 and the oracle family 0
(`Kernel.Obs`) observes blocks `Bk` that meet `Elem.Out` of `Kernels.vsub.bytes` at that family,
`x5`, `y5` and 5, at the 6 threads (`vsub_obs` at them). For this program, launch, memory and choice
only. `mem5`'s blocks overlap in space 1 and a run keeps them, so no run here passes the address
check: a witness without the check, of no credit (its rows of the witness table have check `-` and
no level). -/
theorem vsub_obs23 : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vsub.prog Kernels.vsub.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) mem5 (fun m => some m.blocks) (fun _ => 0)
      (fun _ _ => 0) Bk ∧
      Elem.Out mem5 3 (fun i => 4 * i) (Kernels.vsub.bytes (fun _ _ => 0) x5 y5 5) 6 Bk :=
  ⟨valid23, vsub_obs _ _⟩

end MojoProofTest.ElemObs
