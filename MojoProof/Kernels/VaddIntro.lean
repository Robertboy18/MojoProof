import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd
import MojoProof.Sym.KernelCmd

/-!
# gpu-intro's vector_addition safe at every launch of its footprint's launch test

`Kernel.safe_of_foot_ok` (MojoProof/Kernels/FootDec.lean: `Kernel.safe_of_foot_ro` with its
premises on the program decided by one test, `Kernel.progOk`) at one program: the
vector_addition kernel of max/examples/gpu-intro (IR file
tests/sweep/483e1348/vector_addition_vector_addition_vector_addition6A6A_4343bce2f2bfb847.nvptx.ll,
SHA-256 `6fd12f5270853dbefabc0df2c20399074517774419d7a3119e43d046f68849e6`). Its three parameters
are buffers `byval({ptr, ...})` with no count: thread `i` (the global index) adds the floats at
cell `i` of `a` and `b` into cell `i` of `out` when `i < 1000`, the literal its entry block
compares the index with (`icmp slt i64 %17, 1000`), before the index's truncation to `i32` and
sign extension.

* `vaddIntro`: the program (`mojo_import`), and its paths, entry check, arguments, start and
  soundness theorems (`mojo_kernel`, as for `Kernels.vadd`). The module imports
  MojoProof/Kernels/Vadd.lean, so that the commands name gpu-functions' vector_addition's
  definitions of the same value (`Kernels.vadd`'s three intrinsics and the summary `vadd.b3` of
  its last block) instead of adding them again.
* `vaddIntroF`: its footprint, computed by `Kernel.footOf` from those paths (`vaddIntroF_of`);
  `vaddIntroF_eq`: its value, by evaluation: three buffers of extent the literal 1000 times 4
  bytes (`Kernel.guardConst`), the inputs read and the output written, no scalar, and the launch
  test one-dimensional and valid.
* `vaddIntro_safe`: `Kernel.Safe` for the observation of the blocks at every launch of
  `vaddIntroF.launch`, every arguments and memory of `vaddIntroF.Pre` and every admission, by
  `mojo_foot` (MojoProof/Kernels/FootCmd.lean), which reuses `vaddIntroF` and `vaddIntroF_of`
  (`vaddIntro_safe.foot` and `vaddIntro_safe.foot_eq` are their aliases). Its witness
  `vaddIntro_safe.wit` (`mojo_foot`): `vaddIntroF`'s launch test and `vaddIntroF.Pre` by
  `decide +kernel` at one thread (`launch2 1 1 1 1`: the kernel has no `"nvvm.reqntid"`) on three
  buffers of 4,000 zero bytes, the inputs read-only (`Witness.mem`), so the family is not vacuous.

One program (this IR), every launch; its premises are the footprint's only. A caller of
`vaddIntroF.Pre` is in MojoProofTest/VaddIntro.lean.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/vector_addition_vector_addition_vector_addition6A6A_4343bce2f2bfb847.nvptx.ll" as vaddIntro

mojo_kernel vaddIntro := Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0
  reads a := a0, b := a1
  writes out := a2

/-- **gpu-intro's vector_addition's footprint**, computed by `Kernel.footOf` from its paths
`Kernels.vaddIntro.paths` (`vaddIntroF_of`; the empty footprint if it gave none). -/
def vaddIntroF : Kernel.Foot :=
  (Kernel.footOf Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0 Kernels.vaddIntro.paths).getD
    ⟨[], [], fun _ => false⟩

/-- **`Kernel.footOf` accepts gpu-intro's vector_addition's paths**, and `vaddIntroF` is what it
gives. -/
theorem vaddIntroF_of :
    Kernel.footOf Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0 Kernels.vaddIntro.paths =
      some vaddIntroF := rfl

/-- **The computed footprint's value**: `a` (parameter 0) and `b` (parameter 1) read and `out`
(parameter 2) written, each of extent the literal 1000 times 4 bytes, at alignment 4; no scalar;
every access through a generic pointer (address space 0); the inputs loaded with
`!invariant.load` and the output not; the one-dimensional launch shape and `Launch.valid` (the
kernel has no launch limit, so its launch check passes on every block). By evaluation. -/
theorem vaddIntroF_eq :
    vaddIntroF.bufs = [⟨0, .mul (.const 1000) (.const 4), 4, true, false, 0, true⟩,
      ⟨1, .mul (.const 1000) (.const 4), 4, true, false, 0, true⟩,
      ⟨2, .mul (.const 1000) (.const 4), 4, false, true, 0, false⟩] ∧
    vaddIntroF.scalars = [] ∧ vaddIntroF.launch = fun L => Kernel.oneD L && L.valid := by
  refine ⟨by decide +kernel, by decide +kernel, funext fun L => ?_⟩
  have hk : Kernels.vaddIntro.fn_0.checkLaunch Kernels.vaddIntro.prog.module L.block 3 =
      .ok () := rfl
  show (Kernel.oneD L && L.valid &&
      (Kernels.vaddIntro.fn_0.checkLaunch Kernels.vaddIntro.prog.module L.block 3).toBool) =
    (Kernel.oneD L && L.valid)
  rw [hk]
  exact Bool.and_true _

/-- **gpu-intro's vector_addition is safe at every launch of `vaddIntroF`'s launch test**
(`Kernel.Safe`), for every launch `L` of `vaddIntroF.launch` (`hL`), arguments and memory of
`vaddIntroF.Pre` (`hP`) and admission `adm`, for the observation of the blocks: at every admitted
address choice and oracle the launch starts, and its grid does not fault, race, break an
`!invariant.load` promise or deadlock, terminates, and observes one value of the blocks for every
schedule. `mojo_foot`: `Kernel.safe_of_foot_ok` at `vaddIntroF_of` (the command's footprint
equation `vaddIntro_safe.foot_eq` is its alias, and `vaddIntro_safe.foot` of `vaddIntroF`), the
entry check (`Kernels.vaddIntro.covers`), and `Kernel.progOk` by evaluation: the tree check, no
`alloca`s, no buffer both read and written (the inputs are read, the output written), no last
block exiting by a `phi`, the kernel's check and its module's globals (none); `hfn` by `rfl`,
and no premise `hsh`: each block of the shared memory is placeable at every launch (`sharedFits`
by `rfl`: with no globals the one block, the dynamic one, has size 0, `dynSize`). It says nothing
of the output's bytes. One program: the IR 4343bce2 of max/examples/gpu-intro/vector_addition.mojo
(SHA-256 `6fd12f52…`), every launch of `vaddIntroF.launch`, every memory the other threads may
leave (`Kernel.Foot.Keeps`), with no premise proved for this kernel by hand. -/
mojo_foot vaddIntro_safe := Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0

/-- `vaddIntro_safe`'s statement before `mojo_foot`, by `vaddIntro_safe`. -/
example {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : vaddIntroF.launch L = true)
    (hP : vaddIntroF.Pre Kernels.vaddIntro.fn_0 Kernels.vaddIntro.prog.layout args m) :
    Kernel.Safe Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0 L args m adm
      (fun m => some m.blocks) :=
  vaddIntro_safe hL hP

end MojoProof.Kernels
