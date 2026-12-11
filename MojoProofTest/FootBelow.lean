import MojoProofTest.PreDec

/-!
# Tests of the footprint's bounds

Instances of the field `Kernel.Foot.below` (MojoProof/Kernels/FootPre.lean) and its test
`Kernel.belowAt` in `Kernel.Foot.pre?` (MojoProof/Kernels/FootDec.lean), at vector_addition's
footprint `vaddF` and the witness step's arguments and memory of MojoProofTest/PreDec.lean:

* `vaddB c`: `vaddF` with one bound, the count (word argument 3) at most `c`.
* `below1024`: `vaddB 1024` passes `pre?` at count 1,024, so its field `below` holds
  (`below1024_sound`); `below1023`: `vaddB 1023` fails it at the same arguments and memory (a
  mutant bound, one below the count).
* `below_iff`: for every `c`, `vaddB c` passes `pre?` at count 1,024 exactly when `1024 ≤ c`.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels
open MojoProofTest.Foot MojoProofTest.PreDec

namespace MojoProofTest.FootBelow

/-- `vaddF` with one bound: the count (word argument 3) at most `c`. -/
def vaddB (c : Nat) : Kernel.Foot := { vaddF with below := [(.word 3, c)] }

/-- **A bound at its value passes**: `vaddB 1024` (the count at most 1,024) passes `pre?` at
count 1,024, with the inputs read-only and the output writable. By evaluation. -/
theorem below1024 : (vaddB 1024).pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (wmem 1024 [true, true, false]) = true := by decide +kernel

/-- **`vaddB 1024`'s bound at count 1,024**, by `Kernel.Foot.pre?_sound` at `below1024`: the
field `below`, the count's value 1,024 at most 1,024. -/
theorem below1024_sound :
    ∀ T c, (T, c) ∈ (vaddB 1024).below → T.eval (wargs 1024) ≤ c :=
  (Kernel.Foot.pre?_sound (Witness.mem_free _ _) below1024).below

/-- **A bound one below the count fails**: `vaddB 1023` fails `pre?` at count 1,024 and the same
memory, which `vaddF` passes (`pre1024`). By evaluation. -/
theorem below1023 : (vaddB 1023).pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (wmem 1024 [true, true, false]) = false := by decide +kernel

/-- **The bound passes exactly when it holds**: for every `c`, `vaddB c` passes `pre?` at count
1,024 with the inputs read-only and the output writable exactly when `1024 ≤ c`: the test is
`vaddF`'s (`pre1024`) and `Kernel.belowAt` at the one bound. -/
theorem below_iff (c : Nat) :
    (vaddB c).pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
      (wmem 1024 [true, true, false]) = decide (1024 ≤ c) := by
  have h : (vaddB c).pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
      (wmem 1024 [true, true, false]) =
      (vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
        (wmem 1024 [true, true, false]) && Kernel.belowAt (wargs 1024) [(.word 3, c)]) := by
    have hb : vaddF.below = [] := rfl
    simp only [vaddB, Kernel.Foot.pre?, Kernel.Foot.factors, hb, Kernel.belowAt_nil, Bool.and_true]
    rfl
  have he : (Kernel.Extent.word 3).eval (wargs 1024) = 1024 := by decide +kernel
  rw [h, pre1024]
  simp only [Kernel.belowAt, List.all_cons, List.all_nil, he, Bool.true_and, Bool.and_true]

end MojoProofTest.FootBelow
