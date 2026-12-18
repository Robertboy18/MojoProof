import MojoProof.LLVM.Import
import MojoProof.Kernels.FootFloatArg

/-!
# Tests of the float scalar parameters (`Kernel.floatParams`)

On a kernel written here with a `float` parameter `%0` added to a constant and stored through the
pointer parameter `%1` (the shape of 1e8c5738's `fadd contract float %48, %6`):
`Kernel.floatParams` gives `%0` at `float`, and at `double` for a `double` parameter; the same
kernel with `%0` an `i32` gives none. The importer refuses the kernel with `%0` marked
`byval(float)`, so `Kernel.floatParamAt`'s `byval` test is not reached there.
-/

namespace MojoProofTest.FootFloatArg

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- A kernel whose first parameter `%0` is of type `ty` with attributes `attrs`, added to 1.0
(`fadd contract`) and stored through `%1`, at type `ty`. -/
def kernel (ty : String) (attrs : String := "") : String :=
  "target datalayout = \"e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-\
i128:128-i256:256-v16:16-v32:32-n16:32:64\"
target triple = \"nvptx64-nvidia-cuda\"

define dso_local ptx_kernel void @k(" ++ ty ++ attrs ++ " %0, ptr addrspace(1) %1) {
  %3 = fadd contract " ++ ty ++ " %0, 1.000000e+00
  store " ++ ty ++ " %3, ptr addrspace(1) %1, align 4
  ret void
}
"

/-- The float scalar parameters of the imported kernel `k`, or `none` when the import or the
lookup fails. -/
def floats (s : String) : Option (List (Nat × FloatTy)) :=
  match importBytes s.toUTF8 with
  | .ok p => (p.module.funcs.find? (·.name == "k")).map Kernel.floatParams
  | .error _ => none

#guard floats (kernel "float") == some [(0, .float)]
#guard floats (kernel "double") == some [(0, .double)]

/-! Mutants: an integer parameter; a `byval` one, which the importer refuses. -/

#guard floats ((kernel "float").replace "fadd contract float %0, 1.000000e+00"
  "add i32 %0, 1" |>.replace "@k(float" "@k(i32" |>.replace "store float" "store i32") ==
  some []
#guard floats (kernel "float" " byval(float)") == none

end MojoProofTest.FootFloatArg
