import MojoProof.Sem.OSoundCmd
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
# The headline kernel theorems over the grid with its objects

`model_osound` (MojoProof/Sem/OSoundCmd.lean) at the kernel theorems `MojoProofTest/ModelSC.lean`
lists: each `n.osound` says, under `n`'s binders and premises, the same kernel statement over
`OGrid.Step` at every choice of the elected lane (`MojoProof.Sem.Kernel.OSound`). Each covers
exactly what its theorem covers. None of these programs has an object operation
(`Program.noObj`, evaluated by the kernel in each proof), so `Kernel.Sound.osound` gives each.
-/

namespace MojoProofTest.ModelOSound

open MojoProof MojoProof.Sem

model_osound Kernels.vaddIntro_safe Kernels.qrscfNk_safe Kernels.bitonicF_safe Kernels.bitonicT_safe
  Kernels.repeat_safe CumsumSerial.Zero13.k.safe_at CumsumSerial.Data13.k.safe_at
  Kernels.cumsumClear_safe Kernels.setBuf_safe Kernels.fcrs_safe Kernels.vmul_safe
  Kernels.vsub_safe Kernels.vadd.correct NaiveKernel.correct GemvSound.kernel_sound_any
  GevmSound.kernel_sound Triton.vadd128_safe.safe Triton.vadd128_safe_at TritonOther.other32_add
  TritonOther.other16_add TritonOther.otherBf16_add

/-- info: 'MojoProof.Kernels.vaddIntro_safe.osound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernels.vaddIntro_safe.osound

end MojoProofTest.ModelOSound
