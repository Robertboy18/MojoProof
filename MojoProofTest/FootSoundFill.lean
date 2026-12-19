import MojoProof.Kernels.FootSoundFill
import MojoProofTest.SpecTorch

/-!
# Instances of MojoProof/Kernels/FootSoundFill.lean

* `setBufFill`, by `mojo_fill` at set_buf's `mojo_foot` theorem `Kernels.setBuf_safe`
  (MojoProof/Kernels/SetBufFoot.lean): set_buf is `Kernel.Sound` for `Spec.fill` of the word 0
  (`leBytes 4 0`) at every cell below the launch's thread count, at every launch of its
  footprint's launch test, every arguments and every memory of its caller's side, the
  destination the block of parameter 0's buffer.
* `setBufFull`: the same against TorchLean's `Tensor.full` at `+0.0` (`Kernel.Sound.full`,
  `zero_bytes` of MojoProofTest/SpecTorch.lean), at every shape.
* `setBufZeros`, by `mojo_full`: the same against `Tensor.full` of the 32-bit integer 0, the
  buffer's cells read as `i32` (`Val.bits 32`), at every shape.
* the mutants: the paths' test `Kernel.lastConst` that `mojo_fill` decides, at the bytes of the
  word 1, and `Kernel.Foot.oneOut` at a width of 8 bytes, are refused (`decide`'s errors).

One kernel, every launch, arguments and memory of its footprint. MojoProofTest/SpecTorch.lean's
`setBufTorch` is the one-launch form of `setBufFull`.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym TorchLean
open FloatLib.Floats.Formats.BinaryInterchange

/-- set_buf is sound for the fill spec of the word 0 at every launch of its footprint's launch
test (`Kernels.setBuf_safe.foot.launch`), every arguments whose buffer names block `o` and every
memory of `Kernels.setBuf_safe.foot.Pre`: every 4-byte cell of block `o` below the launch's
thread count holds `leBytes 4 0` (`mojo_fill`). -/
mojo_fill setBufFill := setBuf_safe Kernels.setBuf.prog Kernels.setBuf.fn_0 0 4 (leBytes 4 0)

/-- set_buf is sound for TorchLean's `full` at `+0.0` at every launch of its footprint's launch
test, every arguments whose buffer names block `o`, every memory of its caller's side and every
shape `s`: block `o` holds the first `N` entries of `Tensor.full s 0`, `N` the launch's thread
count, its 4-byte cells read as `float32` (`setBufFill`, `Kernel.Sound.full`). -/
theorem setBufFull {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : Kernels.setBuf_safe.foot.launch L = true)
    (hP : Kernels.setBuf_safe.foot.Pre Kernels.setBuf.fn_0 Kernels.setBuf.prog.layout args m)
    {o : Nat} (hq : Kernel.argBlock Kernels.setBuf.fn_0 args 0 = some o) (s : Shape) :
    Kernel.Sound Kernels.setBuf.prog Kernels.setBuf.fn_0 L args m adm (fun m => some m.blocks)
      (Spec.Holds Kernels.setBuf.prog.layout (.fp .float) (Val.ofFloat .float) o 4
        (volume L.grid * volume L.block)
        (Tensor.full s (Model.ofNatBits 0 : Model FloatTy.float.fmt))) :=
  (setBufFill hL hP hq).full _ _ _ _ s zero_bytes

/-- info: 'MojoProof.Kernels.setBufFull' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms setBufFull

/-- set_buf is sound for TorchLean's `full` at the 32-bit integer 0 at every launch of its
footprint's launch test, every arguments whose buffer names block `o`, every memory of its
caller's side and every shape: block `o` holds the first `N` entries of `Tensor.full sh 0`, its
4-byte cells read as `i32` (`mojo_full`). -/
mojo_full setBufZeros := setBuf_safe Kernels.setBuf.prog Kernels.setBuf.fn_0 0 4 (leBytes 4 0)
  (.int 32) (Val.bits 32) (0 : BitVec 32)

/-- info: 'MojoProof.Kernels.setBufZeros' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms setBufZeros

/-- error: Tactic `decide` proved that the proposition
  setBuf.prog.layout.decode (Ty.int 32) (leBytes 4 0) = some (Val.bits 32 1)
is false -/
#guard_msgs (whitespace := lax) in
/-- The mutant element 1 of `mojo_full`: the bytes of the word 0 do not decode to it. -/
example : Kernels.setBuf.prog.layout.decode (.int 32) (leBytes 4 0) = some (Val.bits 32 1) := by
  decide +kernel

/-- error: Tactic `decide` proved that the proposition
  setBuf_safe.paths.all (Kernel.lastConst setBuf.prog.layout setBuf.fn_0 (leBytes 4 1)) = true
is false -/
#guard_msgs (whitespace := lax) in
/-- The mutant at the bytes of the word 1, which set_buf does not store: the paths' test that
`mojo_fill` decides is refused. -/
example : setBuf_safe.paths.all
    (Kernel.lastConst Kernels.setBuf.prog.layout Kernels.setBuf.fn_0 (leBytes 4 1)) = true := by
  decide +kernel

/-- error: Tactic `decide` proved that the proposition
  Kernel.Foot.oneOut setBuf_safe.foot 0 8 = true
is false -/
#guard_msgs (whitespace := lax) in
/-- The mutant footprint test at 8-byte cells: set_buf's buffer has 4-byte words. -/
example : Kernel.Foot.oneOut Kernels.setBuf_safe.foot 0 8 = true := by decide +kernel

end MojoProof.Kernels
