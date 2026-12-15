import MojoProof.LLVM.Import
import MojoProof.Sem.Thread
import MojoProofTest.FloatRel

/-!
# Tests of `rcp.approx.ftz.f32` and the 8-bit float conversions

The intrinsic table (`Intrinsic.ofDecl`) reads `llvm.nvvm.rcp.approx.ftz.f` and the four 8-bit
conversions at their LLVM signatures, and no other signature. `CvtAsm.ofText?` reads the two
inline-PTX templates of the breadth sweep's float8 kernels, with and without `sideeffect`, and not
the `.relu` form or another constraint string.

The meanings, evaluated on words: E4M3 `0x38` (1), `0x7E` (448), `0x01` (`2 ^ -9`) and `0x80`
(`-0`) convert to the binary16 words of the same values, an E5M2 infinity to the binary16
infinity, and the E4M3 NaN to a NaN (`f8ToHalf`); binary32 1, 448, 1000 (above 448), the two
infinities and a NaN convert to E4M3 `0x38`, `0x7E`, `0x7E`, `0x7E`, `0xFE` and a NaN, and 1 and
`+∞` to E5M2 `0x3C` and `0x7B` (`toF8`, `.satfinite`); `cvtToF8` packs its first operand in the
high byte and `cvtFromF8` puts the low byte in lane 0. `rcpOk` follows PTX's table of special
inputs, accepts the three words nearest `1 / 3` within `rcpErr` and not the two beyond, accepts
the zero of the operand's sign for `2 ^ 127` (whose reciprocal is below the normal range) and not
the other zero, and the fallback of `rcp` at 3 is FloatLib's rounding of `1 / 3`.

The importer, on modules written here with the lines the sweep's kernels write (a kernel of the
naive float8 matmul's shape, at target sm_90a): the calls of both templates and of
`rcp.approx.ftz.f` are accepted, the expansion calls the two intrinsics and declares them, and
the rows of the target check (`Intrinsic.minTarget`, which the start of a launch checks) are
sm_89 and PTX ISA 8.1 for the conversions and PTX ISA 1.4 for `rcp.approx`; a module that already
has a function of an intrinsic's name of another signature is refused by the expansion, and a
template of the family with other constraints stays refused as inline assembly.
-/

namespace MojoProofTest.FloatCvt

open MojoProof.LLVM MojoProof.Sem
open FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.FloatRel (f32)

/-! The table and the templates. -/

#guard Intrinsic.ofDecl "llvm.nvvm.rcp.approx.ftz.f" (.fp .float) [.fp .float] == some .rcpApprox
#guard Intrinsic.ofDecl "llvm.nvvm.rcp.approx.ftz.f" (.fp .double) [.fp .double] == none
#guard Intrinsic.ofDecl "llvm.nvvm.e4m3x2.to.f16x2.rn" (.vec 2 (.fp .half)) [.int 16] ==
  some (.f8x2ToF16x2 .e4m3)
#guard Intrinsic.ofDecl "llvm.nvvm.e5m2x2.to.f16x2.rn" (.vec 2 (.fp .half)) [.int 16] ==
  some (.f8x2ToF16x2 .e5m2)
#guard Intrinsic.ofDecl "llvm.nvvm.e4m3x2.to.f16x2.rn" (.int 32) [.int 16] == none
#guard Intrinsic.ofDecl "llvm.nvvm.ff.to.e4m3x2.rn" (.int 16) [.fp .float, .fp .float] ==
  some (.ffToF8x2 .e4m3)
#guard Intrinsic.ofDecl "llvm.nvvm.ff.to.e5m2x2.rn" (.int 16) [.fp .float, .fp .float] ==
  some (.ffToF8x2 .e5m2)
#guard Intrinsic.ofDecl "llvm.nvvm.ff.to.e4m3x2.rn.relu" (.int 16) [.fp .float, .fp .float] ==
  none

#guard CvtAsm.ofText? "cvt.rn.f16x2.e4m3x2 $0, $1;" "=r,h" == some (.toF16x2 .e4m3)
#guard CvtAsm.ofText? "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;" "=h,f,f" == some (.ofF32 .e4m3)
#guard CvtAsm.ofText? "cvt.rn.f16x2.e5m2x2 $0, $1;" "=r,h" == some (.toF16x2 .e5m2)
#guard CvtAsm.ofText? "cvt.rn.relu.f16x2.e4m3x2 $0, $1;" "=r,h" == none
#guard CvtAsm.ofText? "cvt.rn.f16x2.e4m3x2 $0, $1;" "=r,r" == none
#guard CvtAsm.all.all fun a => CvtAsm.ofText? a.text.1 a.text.2 == some a

/-! The conversions on words. -/

/-- The E4M3 word of bits `n`. -/
def e4 (n : Nat) : Model F8.e4m3.fmt := Model.ofNatBits n
/-- The E5M2 word of bits `n`. -/
def e5 (n : Nat) : Model F8.e5m2.fmt := Model.ofNatBits n

#guard (f8ToHalf .e4m3 (e4 0x38) 0).toNatBits == 0x3c00
#guard (f8ToHalf .e4m3 (e4 0x7e) 0).toNatBits == 0x5f00
#guard (f8ToHalf .e4m3 (e4 0x01) 0).toNatBits == 0x1800
#guard (f8ToHalf .e4m3 (e4 0x80) 0).toNatBits == 0x8000
#guard (f8ToHalf .e4m3 (e4 0x7f) 0).isNaN
#guard (f8ToHalf .e5m2 (e5 0x7c) 0).toNatBits == 0x7c00
#guard (toF8 .e4m3 (f32 0x3f800000) 0).toNatBits == 0x38
#guard (toF8 .e4m3 (f32 0x43e00000) 0).toNatBits == 0x7e
#guard (toF8 .e4m3 (f32 0x447a0000) 0).toNatBits == 0x7e
#guard (toF8 .e4m3 (f32 0x7f800000) 0).toNatBits == 0x7e
#guard (toF8 .e4m3 (f32 0xff800000) 0).toNatBits == 0xfe
#guard (toF8 .e4m3 (f32 0x7fc00000) 0).isNaN
#guard (toF8 .e5m2 (f32 0x3f800000) 0).toNatBits == 0x3c
#guard (toF8 .e5m2 (f32 0x7f800000) 0).toNatBits == 0x7b

/-- The bits of a 16-bit word result, or `none`. -/
def word? : Except Fault Val → Option Nat
  | .ok (.bits 16 b) => some b.toNat
  | _ => none

/-- The bits of the lanes of a vector result of 16-bit words, or `none`. -/
def lanes? : Except Fault Val → Option (List Nat)
  | .ok (.vec xs) => xs.mapM fun | .bits 16 b => some b.toNat | _ => none
  | _ => none

-- `a` in the high byte: 1 (`0x38`) and 448 (`0x7E`).
#guard word? (cvtToF8 .e4m3 (fun _ => 0) (.bits 32 0x3f800000) (.bits 32 0x43e00000)) ==
  some 0x387e
-- The low byte in lane 0: 448, then 1.
#guard lanes? (cvtFromF8 .e4m3 (fun _ => 0) (.bits 16 0x387e)) == some [0x5f00, 0x3c00]

/-! `rcp.approx.ftz.f32`. -/

#guard rcpOk (f32 0x00000000) (f32 0x7f800000)
#guard rcpOk (f32 0x80000000) (f32 0xff800000)
#guard rcpOk (f32 0x00000001) (f32 0x7f800000)
#guard rcpOk (f32 0x7f800000) (f32 0x00000000)
#guard rcpOk (f32 0xff800000) (f32 0x80000000)
#guard rcpOk (f32 0x7fc00000) (f32 0x7fc00001)
#guard rcpOk (f32 0x40000000) (f32 0x3f000000)
#guard [0x3eaaaaaa, 0x3eaaaaab, 0x3eaaaaac].all fun n => rcpOk (f32 0x40400000) (f32 n)
#guard [0x3eaaaaa9, 0x3eaaaaad].all fun n => !rcpOk (f32 0x40400000) (f32 n)
#guard rcpOk (f32 0x7f000000) (f32 0x00000000)
#guard rcpOk (f32 0xff000000) (f32 0x80000000)
#guard !rcpOk (f32 0x7f000000) (f32 0x80000000)
#guard (rcp (f32 0x40400000) 0).toNatBits == 0x3eaaaaab
#guard (rcp (f32 0x40400000) 0x3eaaaaac).toNatBits == 0x3eaaaaac

/-! The importer. -/

/-- A kernel with the sweep's three calls at target `cpu`, with `extra` lines appended. -/
def kernel (cpu : String) (extra : String := "") : String :=
  "target datalayout = \"e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-\
i128:128-i256:256-v16:16-v32:32-n16:32:64\"
target triple = \"nvptx64-nvidia-cuda\"

define dso_local ptx_kernel void @k(float %0, ptr addrspace(1) %1) #0 {
  %3 = call i16 asm \"cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;\", \"=h,f,f\"(float 0.000000e+00, \
float %0)
  %4 = call i32 asm \"cvt.rn.f16x2.e4m3x2 $0, $1;\", \"=r,h\"(i16 %3)
  %5 = call float @llvm.nvvm.rcp.approx.ftz.f(float %0)
  store i32 %4, ptr addrspace(1) %1, align 4
  ret void
}

declare float @llvm.nvvm.rcp.approx.ftz.f(float) #1
" ++ extra ++ "
attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" \"target-features\"=\"+ptx85,+" ++ cpu ++ "\" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
"

/-- The importer's error, or `none`. -/
def refusal (s : String) : Option String :=
  match importBytes s.toUTF8 with
  | .ok _ => none
  | .error e => some e

/-- The names of the functions of the imported module, or `[]`. -/
def funcNames (s : String) : List String :=
  match importBytes s.toUTF8 with
  | .ok p => p.module.funcs.toList.map (·.name)
  | .error _ => []

#guard refusal (kernel "sm_90a") == none
#guard ["llvm.nvvm.ff.to.e4m3x2.rn", "llvm.nvvm.e4m3x2.to.f16x2.rn"].all
  (funcNames (kernel "sm_90a")).contains
#guard [Intrinsic.f8x2ToF16x2 .e4m3, .ffToF8x2 .e5m2].all fun i =>
  (i.minTarget.map fun r => (r.sm, r.ptx)) == some (89, 81)
#guard (Intrinsic.rcpApprox.minTarget.map fun r => (r.sm, r.ptx)) == some (0, 14)
#guard (refusal (kernel "sm_90a" "declare i32 @llvm.nvvm.e4m3x2.to.f16x2.rn(i16)\n")).any
  (·.startsWith "unsupported: the inline PTX \"cvt.rn.f16x2.e4m3x2 $0, $1;\" in a module whose")
#guard (refusal ((kernel "sm_90a").replace "\"=r,h\"" "\"=r,r\"")).any
  (·.startsWith "unsupported inline asm")

end MojoProofTest.FloatCvt
