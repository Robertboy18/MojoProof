import MojoProof.Kernels
import MojoProof.Sym.Info
import MojoProof.Sym.Segment

/-!
# Constants on edges, cast constant expressions of globals and selects of entry registers

Three rules of the block checker (`SState.stmt`, `SState.exitAt`, MojoProof/Sym/Checker.lean):

* a `phi`'s operand on an edge that is a constant its type alone gives (`zeroinitializer` at a
  type `Kernel.zeroTy` accepts, `undef`, `poison`) is the node `SNode.constAt` of that operand, which
  the start state holds (`edgeConsts`, `SState.phiOp`);
* an integer operator's operand that is a cast constant expression of a global
  (`Value.globCast`, such as `ptrtoint (ptr addrspace(3) @g to i64)`) is the node
  `SNode.constAt` of that operand, valued at the entry memory (`stmtConsts`, `SState.opAt`);
* a `select` at a floating-point type with an arm that is a register at the block entry is the
  node `SNode.selectR`, whose value is a fault where the arms carry `fmul contract` operands the
  `select` would forward (`SState.armOk`); an arm that is an `fmul contract` node stays refused.

Tests, the first two on blocks the sweep refused at the rule's terminator or statement
(roadmap/kernels/sweep.tsv at 63a597e6), the last on hand-built blocks:

* Block `%83` of conv3d_gpu_naive_ndhwc_qrscf (its edge into `%97` gives `phi <4 x float>` and
  `phi <8 x float>` operands `zeroinitializer`) and block `%57` of gemv_kernel_vector (into
  `%62`) are in the fragment; the twin with the operand written as a vector of four `0.0`s, a
  constant its type alone does not give, is refused at the terminator.
* In block `%139` of multistage_gemm_kernel (epilogue owners, float16), the segment checker's
  first refusal is past statement 116, `%245 = sub i64 %244, ptrtoint (ptr addrspace(3)
  @extern_ptr_syml_4 to i64)`.
* `select_entry` and `select_fmul` (by `decide +kernel`): `vector_addition`'s block `%30` with the
  single statement `%27 = select i1 true, float %25, float %25` (arms that are registers at the
  block entry) is in the fragment; with `%27 = fmul contract float %25, %25` before it and the
  `select` on `%27`, at the flag `contract`, it is refused at the `select`.
-/

namespace MojoProofTest.SymFragment

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- The first function of the program a text imports with the name `k`, with the program. -/
def kernelOf (text k : String) : Option (Program × Func) := do
  let .ok P := importBytes text.toUTF8 | none
  let fn ← P.module.funcs.find? (·.name == k)
  some (P, fn)

/-- The block of `fn` printed `%name`. -/
def blockNamed (fn : Func) (name : String) : Option LLVM.Block :=
  fn.blocks.find? fun b => fn.names.getD b.label "" == name

/-- Where the checker with the `alloca` flag and `fmul contract` (as the sweep runs it) refuses
block `%name` of kernel `k` of a text from after its `phi`s (`refusalAt`): `some none` when the
block is in the fragment. -/
def refusedAt (text k name : String) : Option (Option Nat) := do
  let (P, fn) ← kernelOf text k
  let b ← blockNamed fn name
  some (refusalAt true true P fn b (phiCount fn b.label))

/-- conv3d_gpu_naive_ndhwc_qrscf's IR. -/
def conv3dText : String :=
  include_str "../tests/sweep/483e1348/test_conv_gpu_conv3d_gpu_naive_ndhwc_qrscf_float32_float32_float32_5f5d7b54.nvptx.ll"

/-- Its kernel. -/
def conv3dK : String := "conv3d_gpu_naive_ndhwc_qrscf_float32_float32_float32_5f5d7b54"

/-- gemv_kernel_vector's IR. -/
def gemvText : String :=
  include_str "../tests/sweep/483e1348/test_gemv2_gemv_kernel_vector_float32_float32_float32_True_4_88b90fa0.nvptx.ll"

/-- Its kernel. -/
def gemvK : String := "gemv_kernel_vector_float32_float32_float32_True_4_88b90fa0"

/-- The edge's `phi` of conv3d's block `%97` whose operand from `%83` is a `zeroinitializer`. -/
def conv3dPhi : String := "%99 = phi <4 x float> [ zeroinitializer, %83 ]"

#guard (conv3dText.splitOn conv3dPhi).length == 2

-- conv3d's block `%83`, which branches into `%97`, is in the fragment.
#guard refusedAt conv3dText conv3dK "83" == some none

-- gemv_kernel_vector's block `%57`, which branches into `%62`, is in the fragment.
#guard refusedAt gemvText gemvK "57" == some none

-- The twin: the operand written as a vector of four `0.0`s, a constant whose type alone does not
-- give it (no `tyConst`), which the rule does not take: the block is refused at its terminator.
#guard match kernelOf conv3dText conv3dK, refusedAt (conv3dText.replace conv3dPhi
    "%99 = phi <4 x float> [ <float 0.000000e+00, float 0.000000e+00, float 0.000000e+00, \
    float 0.000000e+00>, %83 ]") conv3dK "83" with
  | some (_, fn), some (some j) => (blockNamed fn "83").any (·.stmts.size == j)
  | _, _ => false

/-- multistage_gemm_kernel's IR (epilogue owners, float16). -/
def gemmText : String :=
  include_str "../tests/sweep/483e1348/test_multistage_gemm_epilogue_owners_multistage_gemm_kernel_float16_float16_float16_True_5fe65f2b.nvptx.ll"

/-- Its kernel. -/
def gemmK : String := "multistage_gemm_kernel_float16_float16_float16_True_5fe65f2b"

/-- The `sub` of a `ptrtoint` constant expression the sweep refused. -/
def gemmSub : String := "%245 = sub i64 %244, ptrtoint (ptr addrspace(3) @extern_ptr_syml_4 to i64)"

#guard (gemmText.splitOn gemmSub).length == 2

/-- Where the segment checker (with the `alloca` flag) first refuses block `%name` of kernel `k`
of a text, from the start of the segment that holds statement `i`: the first statement there
`refusalAt` refuses (a collective call ends the segment, `pieceStops`). -/
def segRefusal (text k name : String) (i : Nat) : Option (Option Nat) := do
  let (P, fn) ← kernelOf text k
  let b ← blockNamed fn name
  let p := ((pieceStops P b true).filter (· < i)).getLast?.map (· + 1)
  some (refusalAt true false P fn b (p.getD (phiCount fn b.label)))

-- The statement of the `sub` is statement 116 of block `%139`, and the checker passes it.
#guard match kernelOf gemmText gemmK with
  | some (_, fn) => match blockNamed fn "139" with
    | some b => (b.stmts[116]?.map fun st => st.inst matches .bin .sub ..) == some true
    | none => false
  | none => false
#guard match segRefusal gemmText gemmK "139" 116 with
  | some none => true
  | some (some j) => 116 < j
  | none => false

/-- Block `%30` of `vector_addition` (`Kernels.vadd.fn_0.b_2`) with the statements `sts`, then its
branch to `%31`. -/
def selBlock (sts : Array Stmt) : LLVM.Block := { Kernels.vadd.fn_0.b_2 with stmts := sts }

/-- `%27 = select i1 true, float %x, float %x` for the register numbered `x` (number 28 is
printed `%27`). -/
def selSt (x : Nat) : Stmt :=
  ⟨some 28, .select {} (.mk (.int 1) (.int 1)) (.mk (.fp .float) (.loc x))
    (.mk (.fp .float) (.loc x)), []⟩

/-- **A `select` of floats on registers at the block entry is in the fragment** (`SNode.selectR`):
`%27 = select i1 true, float %25, float %25` (`%25` is number 26). -/
theorem select_entry :
    refusal Kernels.vadd.prog Kernels.vadd.fn_0 (selBlock #[selSt 26]) 0 = none := by
  decide +kernel

/-- **A `select` on an `fmul contract` is refused**: with `%27 = fmul contract float %25, %25`
first (at the flag `contract`) and the `select` on `%27`, the checker refuses statement 1. -/
theorem select_fmul :
    refusalAt false true Kernels.vadd.prog Kernels.vadd.fn_0
      (selBlock #[⟨some 28, .fbin .fmul { contract := true } (.fp .float) (.loc 26) (.loc 26), []⟩,
        { selSt 28 with res := some 29 }]) 0 = some 1 := by
  decide +kernel

end MojoProofTest.SymFragment
