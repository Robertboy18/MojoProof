import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The family of the filter transpose from FCRS to KRSC at width 1

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at one sweep kernel, in one line: the kernel
`_fcrs_to_krsc` of Modular's max/kernels/src/nn/conv/gpu/nvidia/cudnn_filter.mojo at commit
483e1348 (its definition at lines 41-71, at `width = 1`; its launch at lines 186-203, `grid_dim =
ceildiv(total, 256)` blocks of 256 threads), as compiled for the test test_conv2d_sm100_column
at `float32` (IR file
tests/sweep/483e1348/test_conv2d_sm100_column_cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b.nvptx.ll,
SHA-256 `954583a129f9c8bb043766a3804fd15e479d443a514c7f06d98b6396f5f05a4c`). Its parameters are
the source's and the destination's `byval` buffer structs (`ptr %0`, `ptr %1`, of `float`s) and
the `i32 noundef` scalars channels `%2`, taps `%3` and vectors `%4`: thread `t = ctaid.x * 256 +
tid.x` (32 bits) returns when `t ≥ %4` (unsigned) and otherwise loads (`!invariant.load`) the
source's cell at the `zext` of `f * (%2 * %3) + c * %3 + tap` in 32 bits (`f`, `tap` and `c` from
`t` by `udiv` and `urem` by the row `%2 * %3` and by `%2`, each divisor a `select` away from 0)
and stores it at the destination's cell `zext t`.

`Kernel.footOf` reads the load's index as a bounded read whose operands are the `noundef`
integer parameters' words (`Kernel.defArgs`, `Kernel.accOf`), and the entry block's obligations,
the `mul` of `%2` and `%3` and the `icmp eq` and `select` of them, at those words too (the checks
of conditions, obligations and stores read the scalars' parameters with `Kernel.defArgs`).

* `fcrs`: the program (`mojo_import`).
* `fcrs_safe`: `Kernel.Safe` for the observation of the blocks at every launch of its
  footprint's launch test (`hL`), every arguments and memory of its caller's side (`hP`,
  `Kernel.Foot.Pre`) and every admission, by `mojo_foot`, which adds its paths and their check
  (`mojo_kernel`, `fcrs_safe.covers`), the footprint `fcrs_safe.foot`, its equation
  `fcrs_safe.foot_eq` and its witness `fcrs_safe.wit`. It says nothing of the values stored.

It covers this one specialization's IR (width 1, `float32`) at every launch meeting its premises;
another width or element type is another IR file. It imports MojoProof/Kernels/Vadd.lean so that
vector_addition's intrinsic declarations are named, not redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv2d_sm100_column_cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b.nvptx.ll"
  as fcrs

mojo_foot fcrs_safe := Kernels.fcrs.prog Kernels.fcrs.fn_0

end MojoProof.Kernels
