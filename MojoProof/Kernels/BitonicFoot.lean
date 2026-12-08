import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The families of argsort's bitonic step

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at two sweep kernels, one line each: the kernel
`bitonic_global_step` of Modular's max/kernels/src/nn/argsort.mojo at commit 483e1348, as
compiled for its test (the IR's source file name, test_argsort.mojo), at its two compare
directions (IR files
tests/sweep/483e1348/test_argsort_bitonic_global_step_False_a4065c82.nvptx.ll, SHA-256
`4dbdecba55e4e5f94357f6ab63eb78a4e7a040e6ba9d3ca1cca93078bee86b2c`, and
tests/sweep/483e1348/test_argsort_bitonic_global_step_True_06300ccc.nvptx.ll, SHA-256
`68ecc49ab7d0e1b78bde8fde51d3bc10e62707df9fc3b15ac13f3391ed05eca0`). Its parameters are two
buffers `byval({ ptr, { { i64 }, { {} } } })` of 64-bit words and three `i32` scalars, the count
`%2` (`n`), `%3` (`j`) and `%4` (`k`): thread `i` (the global index) with partner `p = i ^ j`,
when `p > i` and `p < n`, compares the input's words at `i` and `p` and, by the direction and
`i & k`, swaps them and the indices' words at `i` and `p`. `Kernel.footOf`
(MojoProof/Kernels/Foot.lean) reads each access at the partner by `Kernel.xorCnt` (the partner
parameter 3, the count parameter 2), and the swap's loads of the indices after its stores to the
input (`SNode.loadAfter`) as defined words of their width by `Kernel.loadW`, since those stores
store loaded words (`Kernel.storesLoaded`): some word each, not the words stored (the loads read
the indices' block, the stores write the input's). Its IR limits a block to 256 threads
(`"nvvm.maxntid"="256"`).

* `bitonicF`, `bitonicT`: the programs (`mojo_import`), `False` and `True`.
* `bitonicF_safe`, `bitonicT_safe`: `Kernel.Safe` for the observation of the blocks at every
  launch of the footprint's launch test (`hL`), every arguments and memory of its caller's side
  (`hP`, `Kernel.Foot.Pre`) and every admission, by `mojo_foot`, which adds the paths and their
  check (`mojo_kernel`, `.covers`), the footprint `.foot`, its equation `.foot_eq` and its
  witness `.wit`. The footprint: both buffers read and written at the cell and at the partner
  (parameter 3); the scalars parameters 2, 4 and 3. It says nothing of the words stored.

One program per file, every launch; the premises are the footprint's only. It imports
MojoProof/Kernels/Vadd.lean so that vector_addition's intrinsic declarations and exit block
summary are named, not redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_argsort_bitonic_global_step_False_a4065c82.nvptx.ll" as bitonicF

mojo_foot bitonicF_safe := Kernels.bitonicF.prog Kernels.bitonicF.fn_0

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_argsort_bitonic_global_step_True_06300ccc.nvptx.ll" as bitonicT

mojo_foot bitonicT_safe := Kernels.bitonicT.prog Kernels.bitonicT.fn_0

end MojoProof.Kernels
