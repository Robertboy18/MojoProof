import MojoProof.Sem.ScCmd
import MojoProof.Kernels.VaddIntro
import MojoProof.Kernels.QrscfFoot
import MojoProof.Kernels.BitonicFoot
import MojoProof.Kernels.RepeatFoot
import MojoProof.Kernels.CumsumFoot
import MojoProof.Kernels.SetBufFoot
import MojoProof.Kernels.FcrsFoot
import MojoProof.Kernels.FootFams
import MojoProofTest.CumsumSerial
import MojoProofTest.NaiveKernel
import MojoProofTest.GemvSound
import MojoProofTest.GevmSound
import MojoProofTest.TritonOther

/-!
# The headline kernel theorems on the memory model

`model_sc` (MojoProof/Sem/ScCmd.lean) at the kernel theorems of the corpus's kernels: each `n.sc`
says, under `n`'s binders and premises, that at every admitted choice and oracle every result
the memory model allows at every grid the launch reaches is the sequentially consistent one
(`MojoProof.Sem.Kernel.ModelSC`). Each covers exactly what its theorem covers: a footprint
family's every launch, arguments and memory of its caller's side, or one launch. None of these
programs has an `atomicrmw` statement (`Program.noRmw`, evaluated by the kernel in each proof),
so none keeps the exempt-pair premise.

* Modular's five functions at their tests' launches and their footprint families:
  gpu-intro's vector_addition (`Kernels.vaddIntro_safe`), conv3d's QRSCF filter transpose
  (`Kernels.qrscfNk_safe`), argsort's bitonic global step in both directions
  (`Kernels.bitonicF_safe`, `Kernels.bitonicT_safe`), repeat_interleave's emit kernel
  (`Kernels.repeat_safe`) and `_cumsum_serial_kernel` at its test's 13-element launch, zero and
  data inputs (`CumsumSerial.Zero13.k.safe_at`, `CumsumSerial.Data13.k.safe_at`); also cumsum's
  mask clearing, set_buf, fcrs's filter transpose, vmul and vsub's footprint families.
* The kernel theorems against a specification: vector addition (`Kernels.vadd.correct`), the
  naive matmul at the GEMM test's strides (`NaiveKernel.correct`), gemv (`GemvSound.kernel_sound_any`)
  and gevm (`GevmSound.kernel_sound`).
* Triton's: the vector add with blocks of 128 at every launch of its admission and at one
  (`Triton.vadd128_safe.safe`, `Triton.vadd128_safe_at`), and the adds with `other` against
  TorchLean's `x + y` at binary32, binary16 and bfloat16 (`TritonOther.other32_add`,
  `TritonOther.other16_add`, `TritonOther.otherBf16_add`).
-/

namespace MojoProofTest.ModelSC

open MojoProof MojoProof.Sem

model_sc Kernels.vaddIntro_safe Kernels.qrscfNk_safe Kernels.bitonicF_safe Kernels.bitonicT_safe
  Kernels.repeat_safe CumsumSerial.Zero13.k.safe_at CumsumSerial.Data13.k.safe_at
  Kernels.cumsumClear_safe Kernels.setBuf_safe Kernels.fcrs_safe Kernels.vmul_safe
  Kernels.vsub_safe Kernels.vadd.correct NaiveKernel.correct GemvSound.kernel_sound_any
  GevmSound.kernel_sound Triton.vadd128_safe.safe Triton.vadd128_safe_at TritonOther.other32_add
  TritonOther.other16_add TritonOther.otherBf16_add

/-- info: 'MojoProof.Kernels.vaddIntro_safe.sc' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernels.vaddIntro_safe.sc

end MojoProofTest.ModelSC
